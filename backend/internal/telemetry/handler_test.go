package telemetry_test

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/bus-app/backend/internal/httpapi"
	"github.com/bus-app/backend/internal/telemetry"
	"github.com/bus-app/backend/internal/telemetry/pipeline"
)

type stubRateLimiter struct {
	allowed    bool
	retryAfter int
}

func (s stubRateLimiter) CheckRateLimit(_ context.Context, _ string, _ time.Duration) (bool, int, error) {
	return s.allowed, s.retryAfter, nil
}

type stubCorridor struct {
	dist   float64
	exists bool
}

func (s stubCorridor) DistanceToVariantMeters(_ context.Context, _ int64, _, _ float64) (float64, bool, error) {
	return s.dist, s.exists, nil
}

type stubStore struct{}

func (stubStore) SavePing(_ context.Context, _ pipeline.Ping, _ time.Duration) error { return nil }

type stubDeleter struct {
	deleted []string
}

func (s *stubDeleter) DeleteSession(_ context.Context, sessionID string) error {
	s.deleted = append(s.deleted, sessionID)
	return nil
}

func newTestRouterWithStages(rl pipeline.RateLimiter, corr pipeline.CorridorChecker, del *stubDeleter, extra ...pipeline.Stage) http.Handler {
	stages := []pipeline.Stage{
		pipeline.NewValidateStage(),
		pipeline.NewRateLimitStage(rl, 10*time.Second),
		pipeline.NewCorridorStage(corr, 100),
	}
	stages = append(stages, extra...)
	stages = append(stages, pipeline.NewStoreStage(stubStore{}, 120*time.Second))
	pipe := pipeline.New(stages...)
	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	h := telemetry.NewHandler(pipe, del, 120, logger)
	return httpapi.NewRouter(httpapi.RouterDeps{
		Logger:                 logger,
		TelemetryPing:          h.HandlePing,
		DeleteTelemetrySession: h.HandleDeleteSession,
	})
}

func newTestRouter(rl pipeline.RateLimiter, corr pipeline.CorridorChecker, del *stubDeleter) http.Handler {
	return newTestRouterWithStages(rl, corr, del)
}

type stubImmobileStage struct{}

func (stubImmobileStage) Process(_ context.Context, _ *pipeline.Ping) error {
	return &pipeline.ImmobileError{StationarySeconds: 185, DistanceMeters: 4.2}
}

func TestHandlePingContract(t *testing.T) {
	const validBody = `{"session_id":"550e8400-e29b-41d4-a716-446655440000","variant_id":1,"lat":13.6985,"lng":-89.2240,"speed":8.4,"heading":275.0}`

	t.Run("200 accepted", func(t *testing.T) {
		r := newTestRouter(stubRateLimiter{allowed: true}, stubCorridor{dist: 20, exists: true}, &stubDeleter{})
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPost, "/api/v1/telemetry/ping", bytes.NewBufferString(validBody))
		r.ServeHTTP(rec, req)

		if rec.Code != http.StatusOK {
			t.Fatalf("expected 200, got %d: %s", rec.Code, rec.Body.String())
		}
		var resp telemetry.PingAcceptedResponse
		if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
			t.Fatalf("decode response: %v", err)
		}
		if resp.Status != "accepted" || resp.VariantID != 1 || resp.TTLSeconds != 120 || resp.ServerTS == "" {
			t.Fatalf("unexpected 200 payload: %+v", resp)
		}
	})

	t.Run("422 off_route", func(t *testing.T) {
		r := newTestRouter(stubRateLimiter{allowed: true}, stubCorridor{dist: 185.44, exists: true}, &stubDeleter{})
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPost, "/api/v1/telemetry/ping", bytes.NewBufferString(validBody))
		r.ServeHTTP(rec, req)

		if rec.Code != http.StatusUnprocessableEntity {
			t.Fatalf("expected 422, got %d: %s", rec.Code, rec.Body.String())
		}
		var resp telemetry.OffRouteResponse
		if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
			t.Fatalf("decode response: %v", err)
		}
		if resp.Status != "off_route" || resp.DistanceMeters != 185.4 || resp.Error.Code != httpapi.ErrCodeOffRoute {
			t.Fatalf("unexpected 422 payload: %+v", resp)
		}
	})

	t.Run("422 immobile", func(t *testing.T) {
		r := newTestRouterWithStages(stubRateLimiter{allowed: true}, stubCorridor{dist: 10, exists: true}, &stubDeleter{}, stubImmobileStage{})
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPost, "/api/v1/telemetry/ping", bytes.NewBufferString(validBody))
		r.ServeHTTP(rec, req)

		if rec.Code != http.StatusUnprocessableEntity {
			t.Fatalf("expected 422, got %d: %s", rec.Code, rec.Body.String())
		}
		var resp telemetry.ImmobileResponse
		if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
			t.Fatalf("decode response: %v", err)
		}
		if resp.Status != "immobile" || resp.StationarySeconds != 185 || resp.Error.Code != httpapi.ErrCodeImmobile || resp.Error.Message != "Session paused due to prolonged immobility" {
			t.Fatalf("unexpected 422 immobile payload: %+v", resp)
		}
	})

	t.Run("429 rate_limited with Retry-After header", func(t *testing.T) {
		r := newTestRouter(stubRateLimiter{allowed: false, retryAfter: 6}, stubCorridor{dist: 10, exists: true}, &stubDeleter{})
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPost, "/api/v1/telemetry/ping", bytes.NewBufferString(validBody))
		r.ServeHTTP(rec, req)

		if rec.Code != http.StatusTooManyRequests {
			t.Fatalf("expected 429, got %d: %s", rec.Code, rec.Body.String())
		}
		if got := rec.Header().Get("Retry-After"); got != "6" {
			t.Fatalf("expected Retry-After=6, got %q", got)
		}
		var resp telemetry.RateLimitedResponse
		if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
			t.Fatalf("decode response: %v", err)
		}
		if resp.Status != "rate_limited" || resp.RetryAfterSeconds != 6 || resp.Error.Code != httpapi.ErrCodeRateLimited {
			t.Fatalf("unexpected 429 payload: %+v", resp)
		}
	})

	t.Run("404 variant not found", func(t *testing.T) {
		r := newTestRouter(stubRateLimiter{allowed: true}, stubCorridor{exists: false}, &stubDeleter{})
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPost, "/api/v1/telemetry/ping", bytes.NewBufferString(validBody))
		r.ServeHTTP(rec, req)

		if rec.Code != http.StatusNotFound {
			t.Fatalf("expected 404, got %d: %s", rec.Code, rec.Body.String())
		}
	})

	t.Run("400 missing required numeric field", func(t *testing.T) {
		r := newTestRouter(stubRateLimiter{allowed: true}, stubCorridor{exists: true}, &stubDeleter{})
		rec := httptest.NewRecorder()
		body := `{"session_id":"550e8400-e29b-41d4-a716-446655440000","variant_id":1,"lat":13.6985}`
		req := httptest.NewRequest(http.MethodPost, "/api/v1/telemetry/ping", bytes.NewBufferString(body))
		r.ServeHTTP(rec, req)

		if rec.Code != http.StatusBadRequest {
			t.Fatalf("expected 400, got %d: %s", rec.Code, rec.Body.String())
		}
	})

	t.Run("400 invalid RFC3339 ts", func(t *testing.T) {
		r := newTestRouter(stubRateLimiter{allowed: true}, stubCorridor{exists: true}, &stubDeleter{})
		rec := httptest.NewRecorder()
		body := `{"session_id":"550e8400-e29b-41d4-a716-446655440000","variant_id":1,"lat":13.6985,"lng":-89.2240,"speed":8.4,"heading":275.0,"ts":"not-a-date"}`
		req := httptest.NewRequest(http.MethodPost, "/api/v1/telemetry/ping", bytes.NewBufferString(body))
		r.ServeHTTP(rec, req)

		if rec.Code != http.StatusBadRequest {
			t.Fatalf("expected 400, got %d: %s", rec.Code, rec.Body.String())
		}
	})
}

func TestHandleDeleteSessionContract(t *testing.T) {
	del := &stubDeleter{}
	r := newTestRouter(stubRateLimiter{allowed: true}, stubCorridor{exists: true}, del)

	t.Run("invalid UUID returns 400", func(t *testing.T) {
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodDelete, "/api/v1/telemetry/session/bad-id", nil)
		r.ServeHTTP(rec, req)
		if rec.Code != http.StatusBadRequest {
			t.Fatalf("expected 400, got %d", rec.Code)
		}
	})

	t.Run("valid UUID returns 204 and normalizes case", func(t *testing.T) {
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodDelete, "/api/v1/telemetry/session/550E8400-E29B-41D4-A716-446655440000", nil)
		r.ServeHTTP(rec, req)
		if rec.Code != http.StatusNoContent {
			t.Fatalf("expected 204, got %d", rec.Code)
		}
		if len(del.deleted) != 1 || del.deleted[0] != "550e8400-e29b-41d4-a716-446655440000" {
			t.Fatalf("unexpected deleted list: %v", del.deleted)
		}
	})
}
