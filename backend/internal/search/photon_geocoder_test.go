package search_test

import (
	"context"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/bus-app/backend/internal/search"
)

type memPhotonCache struct {
	data map[string]string
	ttl  time.Duration
}

func newMemPhotonCache() *memPhotonCache {
	return &memPhotonCache{data: make(map[string]string)}
}

func (c *memPhotonCache) Get(_ context.Context, key string) (string, bool, error) {
	v, ok := c.data[key]
	return v, ok, nil
}

func (c *memPhotonCache) Set(_ context.Context, key, value string, ttl time.Duration) error {
	c.data[key] = value
	c.ttl = ttl
	return nil
}

type stubPlacesRepo struct {
	places []search.Place
}

func (s stubPlacesRepo) SearchPlaces(_ context.Context, _ string, _ int) ([]search.Place, error) {
	return s.places, nil
}

type stubRouteFinder struct{}

func (stubRouteFinder) FindRoutes(_ context.Context, _ search.RouteSearchQuery) ([]search.RouteSearchResult, error) {
	return []search.RouteSearchResult{}, nil
}

type stubExternalGeocoder struct {
	places []search.Place
	err    error
	calls  int
}

func (s *stubExternalGeocoder) SearchPlaces(_ context.Context, _ string, _ int) ([]search.Place, error) {
	s.calls++
	return s.places, s.err
}

func TestCachedPhotonGeocoder(t *testing.T) {
	var hits atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		hits.Add(1)
		q := r.URL.Query()
		if q.Get("lang") != "es" || q.Get("lat") != "13.692900" || q.Get("lon") != "-89.218200" {
			t.Errorf("unexpected photon query params: %s", r.URL.RawQuery)
		}
		w.Header().Set("Content-Type", "application/json")
		_, _ = io.WriteString(w, `{
			"features": [
				{
					"geometry": {"type": "Point", "coordinates": [-89.2116, 13.7056]},
					"properties": {"name": "Metrocentro", "osm_value": "mall"}
				},
				{
					"geometry": {"type": "Point", "coordinates": [-89.2200, 13.7000]},
					"properties": {"street": "Alameda Roosevelt", "osm_key": "highway"}
				}
			]
		}`)
	}))
	defer srv.Close()

	cache := newMemPhotonCache()
	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	geo := search.NewCachedPhotonGeocoder(search.PhotonConfig{
		BaseURL:  srv.URL,
		CacheTTL: 30 * time.Minute,
		BiasLat:  13.6929,
		BiasLng:  -89.2182,
		Logger:   logger,
	}, cache)

	// First call hits HTTP and populates cache.
	places, err := geo.SearchPlaces(context.Background(), "Metrocentro", 10)
	if err != nil {
		t.Fatalf("SearchPlaces failed: %v", err)
	}
	if hits.Load() != 1 {
		t.Fatalf("expected 1 upstream call, got %d", hits.Load())
	}
	if len(places) != 2 {
		t.Fatalf("expected 2 places, got %d", len(places))
	}
	if places[0].ID != 0 || places[0].Source != "photon" || places[0].Name != "Metrocentro" || places[0].Category != "mall" {
		t.Fatalf("unexpected first place: %+v", places[0])
	}
	if places[0].Lat != 13.7056 || places[0].Lng != -89.2116 {
		t.Fatalf("unexpected coords (check lng/lat order): %+v", places[0])
	}
	if places[1].Name != "Alameda Roosevelt" || places[1].Category != "highway" {
		t.Fatalf("unexpected fallback place: %+v", places[1])
	}
	if cache.ttl != 30*time.Minute {
		t.Fatalf("expected cache TTL 30m, got %v", cache.ttl)
	}

	// Second call with different casing/whitespace hits Redis cache.
	places2, err := geo.SearchPlaces(context.Background(), "  metrocentro  ", 1)
	if err != nil {
		t.Fatalf("cached SearchPlaces failed: %v", err)
	}
	if hits.Load() != 1 {
		t.Fatalf("expected cache hit (still 1 upstream call), got %d", hits.Load())
	}
	if len(places2) != 1 || places2[0].Name != "Metrocentro" {
		t.Fatalf("unexpected clipped cached result: %+v", places2)
	}

	// Upstream failure degrades silently to empty slice.
	badSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusBadGateway)
	}))
	defer badSrv.Close()
	badGeo := search.NewCachedPhotonGeocoder(search.PhotonConfig{
		BaseURL: badSrv.URL,
		Logger:  logger,
	}, newMemPhotonCache())
	fallback, err := badGeo.SearchPlaces(context.Background(), "anything", 10)
	if err != nil {
		t.Fatalf("expected graceful fallback with nil error, got %v", err)
	}
	if len(fallback) != 0 {
		t.Fatalf("expected empty fallback slice, got %+v", fallback)
	}
}

func TestPhotonCacheKeyNormalized(t *testing.T) {
	k1 := search.PhotonCacheKey("  MetroCentro ")
	k2 := search.PhotonCacheKey("metrocentro")
	if k1 != k2 {
		t.Fatalf("expected normalized keys to match: %q != %q", k1, k2)
	}
	if !strings.HasPrefix(k1, "geocode:photon:") {
		t.Fatalf("expected geocode:photon: prefix, got %q", k1)
	}
}

func TestServiceSearchPlacesMergesAndDeduplicates(t *testing.T) {
	t.Run("local results come first and deduplicate photon by lowercase name", func(t *testing.T) {
		ext := &stubExternalGeocoder{
			places: []search.Place{
				{ID: 0, Source: "photon", Name: "hospital rosales", Category: "hospital", Lat: 13.7, Lng: -89.2},
				{ID: 0, Source: "photon", Name: "Metrocentro", Category: "mall", Lat: 13.7056, Lng: -89.2116},
			},
		}
		svc := search.NewService(stubPlacesRepo{
			places: []search.Place{
				{ID: 1, Source: "stop", Name: "Hospital Rosales", Category: "stop", Lat: 13.6992, Lng: -89.2054},
			},
		}, stubRouteFinder{}).WithExternalGeocoder(ext)

		out, err := svc.SearchPlaces(context.Background(), "hosp")
		if err != nil {
			t.Fatalf("SearchPlaces failed: %v", err)
		}
		if len(out) != 2 {
			t.Fatalf("expected 2 deduplicated places, got %+v", out)
		}
		if out[0].Source != "stop" || out[1].Source != "photon" || out[1].Name != "Metrocentro" {
			t.Fatalf("unexpected merged order: %+v", out)
		}
	})

	t.Run("skips photon when local already returns 10", func(t *testing.T) {
		locals := make([]search.Place, 10)
		for i := range locals {
			locals[i] = search.Place{ID: int64(i + 1), Source: "stop", Name: "Stop"}
		}
		ext := &stubExternalGeocoder{}
		svc := search.NewService(stubPlacesRepo{places: locals}, stubRouteFinder{}).WithExternalGeocoder(ext)

		out, err := svc.SearchPlaces(context.Background(), "stop")
		if err != nil {
			t.Fatalf("SearchPlaces failed: %v", err)
		}
		if len(out) != 10 || ext.calls != 0 {
			t.Fatalf("expected photon skipped when local==10, len=%d calls=%d", len(out), ext.calls)
		}
	})

	t.Run("falls back to local on external geocoder error", func(t *testing.T) {
		ext := &stubExternalGeocoder{err: errors.New("boom")}
		svc := search.NewService(stubPlacesRepo{
			places: []search.Place{{ID: 1, Source: "poi", Name: "Parque Cuscatlán"}},
		}, stubRouteFinder{}).WithExternalGeocoder(ext)

		out, err := svc.SearchPlaces(context.Background(), "parque")
		if err != nil {
			t.Fatalf("expected local fallback, got err=%v", err)
		}
		if len(out) != 1 || out[0].Name != "Parque Cuscatlán" {
			t.Fatalf("unexpected fallback result: %+v", out)
		}
	})
}
