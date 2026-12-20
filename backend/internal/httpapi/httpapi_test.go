package httpapi

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

func TestHealthHandler(t *testing.T) {
	t.Run("all ok returns 200", func(t *testing.T) {
		h := NewHealthHandler(
			func(context.Context) error { return nil },
			func(context.Context) error { return nil },
		)
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodGet, "/health", nil)
		h.ServeHTTP(rec, req)

		if rec.Code != http.StatusOK {
			t.Fatalf("expected 200, got %d", rec.Code)
		}
		var resp HealthResponse
		if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
			t.Fatalf("decode response: %v", err)
		}
		if resp.Status != "ok" || resp.Checks["postgres"] != "ok" || resp.Checks["redis"] != "ok" {
			t.Fatalf("unexpected health body: %+v", resp)
		}
		if _, err := time.Parse(time.RFC3339, resp.Timestamp); err != nil {
			t.Fatalf("timestamp not RFC3339: %q", resp.Timestamp)
		}
	})

	t.Run("unhealthy dependency returns 503", func(t *testing.T) {
		h := NewHealthHandler(
			func(context.Context) error { return nil },
			func(context.Context) error { return errors.New("connection refused") },
		)
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodGet, "/health", nil)
		h.ServeHTTP(rec, req)

		if rec.Code != http.StatusServiceUnavailable {
			t.Fatalf("expected 503, got %d", rec.Code)
		}
		var resp HealthResponse
		if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
			t.Fatalf("decode response: %v", err)
		}
		if resp.Status != "degraded" || resp.Checks["postgres"] != "ok" || resp.Checks["redis"] != "error" {
			t.Fatalf("unexpected health body: %+v", resp)
		}
	})
}

func TestRouterTimeoutSkipsSSEStream(t *testing.T) {
	logger := slog.New(slog.NewJSONHandler(io.Discard, nil))
	flushed := false

	router := NewRouter(RouterDeps{
		Logger:             logger,
		CORSAllowedOrigins: []string{"*"},
		RequestTimeout:     25 * time.Millisecond,
		RouteStream: func(w http.ResponseWriter, r *http.Request) {
			f, ok := w.(http.Flusher)
			if !ok {
				t.Error("expected ResponseWriter to implement http.Flusher on /stream")
				w.WriteHeader(http.StatusInternalServerError)
				return
			}
			w.Header().Set("Content-Type", "text/event-stream")
			time.Sleep(50 * time.Millisecond)
			_, _ = w.Write([]byte("event: snapshot\ndata: []\n\n"))
			f.Flush()
			flushed = true
		},
		ListRoutes: func(w http.ResponseWriter, r *http.Request) {
			time.Sleep(60 * time.Millisecond)
			WriteJSON(w, http.StatusOK, map[string]string{"ok": "true"})
		},
	})

	// SSE stream should bypass timeout and preserve Flusher.
	streamRec := httptest.NewRecorder()
	streamReq := httptest.NewRequest(http.MethodGet, "/api/v1/routes/1/stream", nil)
	router.ServeHTTP(streamRec, streamReq)
	if streamRec.Code != http.StatusOK {
		t.Fatalf("expected 200 on stream, got %d (%s)", streamRec.Code, streamRec.Body.String())
	}
	if !flushed {
		t.Fatalf("expected stream handler to flush")
	}

	// Regular endpoint should time out at 25ms.
	stdRec := httptest.NewRecorder()
	stdReq := httptest.NewRequest(http.MethodGet, "/api/v1/routes", nil)
	router.ServeHTTP(stdRec, stdReq)
	if stdRec.Code != http.StatusServiceUnavailable {
		t.Fatalf("expected 503 timeout on regular route, got %d", stdRec.Code)
	}
}

func TestRecoveryAndCORS(t *testing.T) {
	logger := slog.New(slog.NewJSONHandler(io.Discard, nil))
	router := NewRouter(RouterDeps{
		Logger:             logger,
		CORSAllowedOrigins: []string{"*"},
		ListRoutes: func(w http.ResponseWriter, r *http.Request) {
			panic("boom")
		},
	})

	// OPTIONS preflight
	optRec := httptest.NewRecorder()
	optReq := httptest.NewRequest(http.MethodOptions, "/api/v1/routes", nil)
	optReq.Header.Set("Origin", "http://localhost:3000")
	router.ServeHTTP(optRec, optReq)
	if optRec.Code != http.StatusNoContent {
		t.Fatalf("expected 204 for OPTIONS, got %d", optRec.Code)
	}
	if got := optRec.Header().Get("Access-Control-Allow-Origin"); got != "*" {
		t.Fatalf("expected ACAO *, got %q", got)
	}

	// Panic recovery returns JSON error envelope
	rec := httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodGet, "/api/v1/routes", nil)
	router.ServeHTTP(rec, req)
	if rec.Code != http.StatusInternalServerError {
		t.Fatalf("expected 500, got %d", rec.Code)
	}
	var errResp ErrorResponse
	if err := json.Unmarshal(rec.Body.Bytes(), &errResp); err != nil {
		t.Fatalf("decode error envelope: %v", err)
	}
	if errResp.Error.Code != ErrCodeInternal {
		t.Fatalf("expected code %q, got %q", ErrCodeInternal, errResp.Error.Code)
	}
}
