package main

import (
	"bytes"
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"log/slog"
	"math"
	"net/http"
	"os"
	"os/signal"
	"strings"
	"syscall"
	"time"

	"github.com/bus-app/backend/internal/telemetry"
)

const earthRadiusMeters = 6371000.0

type routeDetailResp struct {
	ID       int64       `json:"id"`
	Geometry lineString  `json:"geometry"`
}

type lineString struct {
	Type        string       `json:"type"`
	Coordinates [][2]float64 `json:"coordinates"` // [lng, lat]
}

type point struct {
	lat float64
	lng float64
}

type segment struct {
	start      point
	end        point
	length     float64
	cumStart   float64
	cumEnd     float64
	bearingDeg float64
}

type simBus struct {
	sessionID string
	distance  float64
	offset    float64
	paused    bool
}

type pingPayload struct {
	SessionID string  `json:"session_id"`
	VariantID int64   `json:"variant_id"`
	Lat       float64 `json:"lat"`
	Lng       float64 `json:"lng"`
	Speed     float64 `json:"speed"`
	Heading   float64 `json:"heading"`
	TS        string  `json:"ts"`
}

func main() {
	apiURL := flag.String("api-url", "http://localhost:8080", "Base URL of the bus-app API server")
	variantID := flag.Int64("variant-id", 1, "Route variant ID to simulate")
	interval := flag.Duration("interval", 10*time.Second, "Ping interval per bus")
	busesCount := flag.Int("buses", 1, "Number of simulated buses")
	speedMPS := flag.Float64("speed-mps", 8.5, "Bus speed in meters per second")
	leaveToExpire := flag.Bool("leave-to-expire", false, "Skip DELETE session cleanup on exit so Redis TTL expiry can be observed")
	clusterTogether := flag.Bool("cluster-together", false, "Keep all simulated buses within spread-meters of each other moving synchronously")
	spreadMeters := flag.Float64("spread-meters", 15.0, "Maximum spacing in meters between buses when --cluster-together is enabled")
	immobile := flag.Bool("immobile", false, "Keep simulated buses stationary at start point to trigger 422 immobile")
	flag.Parse()

	logger := slog.New(slog.NewJSONHandler(os.Stdout, nil))

	if *variantID <= 0 || *busesCount <= 0 || *interval <= 0 || *speedMPS < 0 || *spreadMeters < 0 {
		logger.Error("invalid simulator flags",
			"variant_id", *variantID,
			"buses", *busesCount,
			"interval", interval.String(),
			"speed_mps", *speedMPS,
			"spread_meters", *spreadMeters,
		)
		os.Exit(1)
	}

	baseURL := strings.TrimRight(*apiURL, "/")
	client := &http.Client{Timeout: 10 * time.Second}

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()

	pts, err := fetchRoutePoints(ctx, client, baseURL, *variantID)
	if err != nil {
		logger.Error("failed to fetch route geometry", "error", err)
		os.Exit(1)
	}
	segments, totalLen := buildSegments(pts)
	if len(segments) == 0 || totalLen <= 0 {
		logger.Error("route geometry has zero length", "variant_id", *variantID)
		os.Exit(1)
	}

	buses := make([]simBus, *busesCount)
	baseDistance := 0.0
	for i := 0; i < *busesCount; i++ {
		id, err := telemetry.NewUUIDv4()
		if err != nil {
			logger.Error("failed to generate session uuid", "error", err)
			os.Exit(1)
		}
		dist := float64(i) * totalLen / float64(*busesCount)
		offset := 0.0
		if *clusterTogether {
			dist = 0
			if *busesCount > 1 {
				offset = (float64(i)/float64(*busesCount-1) - 0.5) * (*spreadMeters)
			}
		} else if *immobile {
			dist = 0
		}
		buses[i] = simBus{
			sessionID: id,
			distance:  dist,
			offset:    offset,
		}
	}

	effectiveSpeed := *speedMPS
	if *immobile {
		effectiveSpeed = 0
	}

	logger.Info("simulator started",
		"api_url", baseURL,
		"variant_id", *variantID,
		"buses", *busesCount,
		"interval", interval.String(),
		"speed_mps", effectiveSpeed,
		"route_length_meters", math.Round(totalLen*10)/10,
		"leave_to_expire", *leaveToExpire,
		"cluster_together", *clusterTogether,
		"spread_meters", *spreadMeters,
		"immobile", *immobile,
	)

	sendAll := func() {
		for i := range buses {
			if buses[i].paused {
				continue
			}
			d := buses[i].distance
			if *clusterTogether {
				d = baseDistance + buses[i].offset
			}
			lat, lng, heading := interpolate(segments, totalLen, d)
			payload := pingPayload{
				SessionID: buses[i].sessionID,
				VariantID: *variantID,
				Lat:       lat,
				Lng:       lng,
				Speed:     effectiveSpeed,
				Heading:   heading,
				TS:        time.Now().UTC().Format(time.RFC3339),
			}
			status, body, err := postPing(ctx, client, baseURL, payload)
			if err != nil {
				if ctx.Err() != nil {
					return
				}
				logger.Warn("ping request failed", "session_id", buses[i].sessionID, "error", err)
			} else if status == http.StatusUnprocessableEntity && strings.Contains(body, `"immobile"`) {
				buses[i].paused = true
				logger.Warn("session paused due to immobility",
					"session_id", buses[i].sessionID,
					"status", status,
					"response", strings.TrimSpace(body),
				)
			} else {
				logger.Info("ping sent",
					"session_id", buses[i].sessionID,
					"status", status,
					"lat", round6(lat),
					"lng", round6(lng),
					"heading", math.Round(heading*10)/10,
					"response", strings.TrimSpace(body),
				)
			}
			if !*immobile && !*clusterTogether {
				buses[i].distance = math.Mod(buses[i].distance+effectiveSpeed*interval.Seconds(), totalLen)
			}
		}
		if !*immobile && *clusterTogether {
			baseDistance = math.Mod(baseDistance+effectiveSpeed*interval.Seconds(), totalLen)
		}
	}

	sendAll()

	ticker := time.NewTicker(*interval)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			logger.Info("simulator stopping")
			if *leaveToExpire {
				logger.Info("leaving sessions active to expire via Redis TTL")
				return
			}
			cleanupCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer cancel()
			for _, b := range buses {
				if b.paused {
					continue
				}
				if err := deleteSession(cleanupCtx, client, baseURL, b.sessionID); err != nil {
					logger.Warn("failed to delete session on exit", "session_id", b.sessionID, "error", err)
				} else {
					logger.Info("session deleted", "session_id", b.sessionID)
				}
			}
			return

		case <-ticker.C:
			sendAll()
		}
	}
}

func fetchRoutePoints(ctx context.Context, client *http.Client, baseURL string, variantID int64) ([]point, error) {
	url := fmt.Sprintf("%s/api/v1/routes/%d", baseURL, variantID)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return nil, err
	}
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		body, _ := io.ReadAll(resp.Body)
		return nil, fmt.Errorf("GET %s returned %d: %s", url, resp.StatusCode, strings.TrimSpace(string(body)))
	}
	var detail routeDetailResp
	if err := json.NewDecoder(resp.Body).Decode(&detail); err != nil {
		return nil, fmt.Errorf("decode route detail: %w", err)
	}
	if detail.Geometry.Type != "LineString" || len(detail.Geometry.Coordinates) < 2 {
		return nil, fmt.Errorf("expected LineString with at least 2 points, got %q (%d)", detail.Geometry.Type, len(detail.Geometry.Coordinates))
	}
	pts := make([]point, len(detail.Geometry.Coordinates))
	for i, c := range detail.Geometry.Coordinates {
		pts[i] = point{lng: c[0], lat: c[1]}
	}
	return pts, nil
}

func postPing(ctx context.Context, client *http.Client, baseURL string, payload pingPayload) (int, string, error) {
	raw, err := json.Marshal(payload)
	if err != nil {
		return 0, "", err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, baseURL+"/api/v1/telemetry/ping", bytes.NewReader(raw))
	if err != nil {
		return 0, "", err
	}
	req.Header.Set("Content-Type", "application/json")
	resp, err := client.Do(req)
	if err != nil {
		return 0, "", err
	}
	defer resp.Body.Close()
	body, _ := io.ReadAll(resp.Body)
	return resp.StatusCode, string(body), nil
}

func deleteSession(ctx context.Context, client *http.Client, baseURL, sessionID string) error {
	url := fmt.Sprintf("%s/api/v1/telemetry/session/%s", baseURL, sessionID)
	req, err := http.NewRequestWithContext(ctx, http.MethodDelete, url, nil)
	if err != nil {
		return err
	}
	resp, err := client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusNoContent {
		body, _ := io.ReadAll(resp.Body)
		return fmt.Errorf("DELETE %s returned %d: %s", url, resp.StatusCode, strings.TrimSpace(string(body)))
	}
	return nil
}

func buildSegments(pts []point) ([]segment, float64) {
	segs := make([]segment, 0, len(pts)-1)
	cum := 0.0
	for i := 0; i < len(pts)-1; i++ {
		d := haversineMeters(pts[i], pts[i+1])
		if d == 0 {
			continue
		}
		segs = append(segs, segment{
			start:      pts[i],
			end:        pts[i+1],
			length:     d,
			cumStart:   cum,
			cumEnd:     cum + d,
			bearingDeg: bearingDegrees(pts[i], pts[i+1]),
		})
		cum += d
	}
	return segs, cum
}

func interpolate(segs []segment, totalLen, dist float64) (lat, lng, heading float64) {
	if totalLen <= 0 || len(segs) == 0 {
		return 0, 0, 0
	}
	d := math.Mod(dist, totalLen)
	if d < 0 {
		d += totalLen
	}
	for _, s := range segs {
		if d <= s.cumEnd {
			frac := (d - s.cumStart) / s.length
			lat = s.start.lat + frac*(s.end.lat-s.start.lat)
			lng = s.start.lng + frac*(s.end.lng-s.start.lng)
			return lat, lng, s.bearingDeg
		}
	}
	last := segs[len(segs)-1]
	return last.end.lat, last.end.lng, last.bearingDeg
}

func haversineMeters(a, b point) float64 {
	lat1 := a.lat * math.Pi / 180
	lat2 := b.lat * math.Pi / 180
	dLat := (b.lat - a.lat) * math.Pi / 180
	dLng := (b.lng - a.lng) * math.Pi / 180

	sinLat := math.Sin(dLat / 2)
	sinLng := math.Sin(dLng / 2)
	h := sinLat*sinLat + math.Cos(lat1)*math.Cos(lat2)*sinLng*sinLng
	c := 2 * math.Atan2(math.Sqrt(h), math.Sqrt(1-h))
	return earthRadiusMeters * c
}

func bearingDegrees(a, b point) float64 {
	lat1 := a.lat * math.Pi / 180
	lat2 := b.lat * math.Pi / 180
	dLng := (b.lng - a.lng) * math.Pi / 180

	y := math.Sin(dLng) * math.Cos(lat2)
	x := math.Cos(lat1)*math.Sin(lat2) - math.Sin(lat1)*math.Cos(lat2)*math.Cos(dLng)
	deg := math.Atan2(y, x) * 180 / math.Pi
	return math.Mod(deg+360, 360)
}

func round6(v float64) float64 {
	return math.Round(v*1e6) / 1e6
}
