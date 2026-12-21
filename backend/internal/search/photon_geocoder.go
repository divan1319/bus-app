package search

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"

	goredis "github.com/redis/go-redis/v9"
)

const (
	defaultPhotonTimeout  = 2500 * time.Millisecond
	defaultPhotonCacheTTL = 3600 * time.Second
)

// ExternalGeocoder resolves place names via a third-party geocoding API.
type ExternalGeocoder interface {
	SearchPlaces(ctx context.Context, query string, limit int) ([]Place, error)
}

// PhotonCache caches serialized Photon geocoding responses keyed by query hash.
type PhotonCache interface {
	Get(ctx context.Context, key string) (string, bool, error)
	Set(ctx context.Context, key, value string, ttl time.Duration) error
}

// RedisPhotonCache adapts a go-redis client to PhotonCache.
type RedisPhotonCache struct {
	client *goredis.Client
}

// NewRedisPhotonCache wraps client as a PhotonCache.
func NewRedisPhotonCache(client *goredis.Client) *RedisPhotonCache {
	return &RedisPhotonCache{client: client}
}

func (c *RedisPhotonCache) Get(ctx context.Context, key string) (string, bool, error) {
	val, err := c.client.Get(ctx, key).Result()
	if err != nil {
		if errors.Is(err, goredis.Nil) {
			return "", false, nil
		}
		return "", false, err
	}
	return val, true, nil
}

func (c *RedisPhotonCache) Set(ctx context.Context, key, value string, ttl time.Duration) error {
	return c.client.Set(ctx, key, value, ttl).Err()
}

// PhotonConfig configures CachedPhotonGeocoder.
type PhotonConfig struct {
	BaseURL    string
	CacheTTL   time.Duration
	BiasLat    float64
	BiasLng    float64
	HTTPClient *http.Client
	Logger     *slog.Logger
}

// CachedPhotonGeocoder proxies Photon geocoding requests with Redis caching,
// San Salvador coordinate bias, strict timeout, and graceful silent fallback.
type CachedPhotonGeocoder struct {
	baseURL    string
	cache      PhotonCache
	cacheTTL   time.Duration
	biasLat    float64
	biasLng    float64
	httpClient *http.Client
	logger     *slog.Logger
}

// NewCachedPhotonGeocoder creates a CachedPhotonGeocoder for the given base URL and cache.
func NewCachedPhotonGeocoder(cfg PhotonConfig, cache PhotonCache) *CachedPhotonGeocoder {
	baseURL := strings.TrimRight(strings.TrimSpace(cfg.BaseURL), "/")
	cacheTTL := cfg.CacheTTL
	if cacheTTL <= 0 {
		cacheTTL = defaultPhotonCacheTTL
	}
	client := cfg.HTTPClient
	if client == nil {
		client = &http.Client{Timeout: defaultPhotonTimeout}
	}
	logger := cfg.Logger
	if logger == nil {
		logger = slog.Default()
	}
	return &CachedPhotonGeocoder{
		baseURL:    baseURL,
		cache:      cache,
		cacheTTL:   cacheTTL,
		biasLat:    cfg.BiasLat,
		biasLng:    cfg.BiasLng,
		httpClient: client,
		logger:     logger,
	}
}

// PhotonCacheKey returns the Redis key geocode:photon:{sha256_hex} for a query.
func PhotonCacheKey(query string) string {
	normalized := strings.ToLower(strings.TrimSpace(query))
	sum := sha256.Sum256([]byte(normalized))
	return "geocode:photon:" + hex.EncodeToString(sum[:])
}

type photonResponse struct {
	Features []photonFeature `json:"features"`
}

type photonFeature struct {
	Geometry struct {
		Type        string    `json:"type"`
		Coordinates []float64 `json:"coordinates"` // [lng, lat]
	} `json:"geometry"`
	Properties struct {
		Name     string `json:"name"`
		Street   string `json:"street"`
		OSMKey   string `json:"osm_key"`
		OSMValue string `json:"osm_value"`
		Type     string `json:"type"`
	} `json:"properties"`
}

// SearchPlaces checks Redis first and falls back to Photon HTTP on cache miss.
// Any upstream or cache error is logged and degrades gracefully to an empty slice.
func (g *CachedPhotonGeocoder) SearchPlaces(ctx context.Context, query string, limit int) ([]Place, error) {
	if g.baseURL == "" || limit <= 0 {
		return []Place{}, nil
	}
	trimmed := strings.TrimSpace(query)
	if trimmed == "" {
		return []Place{}, nil
	}

	cacheKey := PhotonCacheKey(trimmed)
	if g.cache != nil {
		cached, hit, err := g.cache.Get(ctx, cacheKey)
		if err != nil {
			g.logger.Warn("photon cache get failed", "error", err)
		} else if hit {
			var places []Place
			if err := json.Unmarshal([]byte(cached), &places); err == nil {
				return clipPlaces(places, limit), nil
			}
			g.logger.Warn("photon cache unmarshal failed", "key", cacheKey, "error", err)
		}
	}

	reqURL, err := g.buildURL(trimmed, DefaultPlacesLimit)
	if err != nil {
		g.logger.Warn("photon build url failed", "error", err)
		return []Place{}, nil
	}

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, reqURL, nil)
	if err != nil {
		g.logger.Warn("photon create request failed", "error", err)
		return []Place{}, nil
	}

	resp, err := g.httpClient.Do(req)
	if err != nil {
		g.logger.Warn("photon request failed", "error", err)
		return []Place{}, nil
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		g.logger.Warn("photon returned non-200 status", "status", resp.StatusCode)
		return []Place{}, nil
	}

	var payload photonResponse
	if err := json.NewDecoder(resp.Body).Decode(&payload); err != nil {
		g.logger.Warn("photon decode response failed", "error", err)
		return []Place{}, nil
	}

	places := make([]Place, 0, len(payload.Features))
	for _, f := range payload.Features {
		if len(f.Geometry.Coordinates) < 2 {
			continue
		}
		name := strings.TrimSpace(f.Properties.Name)
		if name == "" {
			name = strings.TrimSpace(f.Properties.Street)
		}
		if name == "" {
			continue
		}
		category := strings.TrimSpace(f.Properties.OSMValue)
		if category == "" {
			category = strings.TrimSpace(f.Properties.OSMKey)
		}
		if category == "" {
			category = strings.TrimSpace(f.Properties.Type)
		}
		if category == "" {
			category = "place"
		}
		lng := f.Geometry.Coordinates[0]
		lat := f.Geometry.Coordinates[1]
		if !isValidLat(lat) || !isValidLng(lng) {
			continue
		}
		places = append(places, Place{
			ID:       0,
			Source:   "photon",
			Name:     name,
			Category: category,
			Lat:      lat,
			Lng:      lng,
		})
	}

	if g.cache != nil {
		if raw, err := json.Marshal(places); err == nil {
			if err := g.cache.Set(ctx, cacheKey, string(raw), g.cacheTTL); err != nil {
				g.logger.Warn("photon cache set failed", "error", err)
			}
		}
	}

	return clipPlaces(places, limit), nil
}

func (g *CachedPhotonGeocoder) buildURL(query string, limit int) (string, error) {
	u, err := url.Parse(g.baseURL + "/api")
	if err != nil {
		return "", fmt.Errorf("parse photon base url: %w", err)
	}
	qp := u.Query()
	qp.Set("q", query)
	qp.Set("lat", strconv.FormatFloat(g.biasLat, 'f', 6, 64))
	qp.Set("lon", strconv.FormatFloat(g.biasLng, 'f', 6, 64))
	qp.Set("limit", strconv.Itoa(limit))
	qp.Set("lang", "es")
	u.RawQuery = qp.Encode()
	return u.String(), nil
}

func clipPlaces(places []Place, limit int) []Place {
	if len(places) <= limit {
		return places
	}
	return places[:limit]
}
