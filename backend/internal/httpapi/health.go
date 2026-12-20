package httpapi

import (
	"context"
	"net/http"
	"time"
)

// HealthCheckFunc verifies the health of a backing dependency.
type HealthCheckFunc func(ctx context.Context) error

// HealthResponse is returned by GET /health.
type HealthResponse struct {
	Status    string            `json:"status"`
	Checks    map[string]string `json:"checks"`
	Timestamp string            `json:"timestamp"`
}

// NewHealthHandler returns an http.Handler for GET /health.
// It responds 200 when all checks pass and 503 if any check fails.
func NewHealthHandler(pgCheck, redisCheck HealthCheckFunc) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx := r.Context()
		checks := make(map[string]string, 2)
		allOK := true

		if pgCheck != nil {
			if err := pgCheck(ctx); err != nil {
				checks["postgres"] = "error"
				allOK = false
			} else {
				checks["postgres"] = "ok"
			}
		} else {
			checks["postgres"] = "ok"
		}

		if redisCheck != nil {
			if err := redisCheck(ctx); err != nil {
				checks["redis"] = "error"
				allOK = false
			} else {
				checks["redis"] = "ok"
			}
		} else {
			checks["redis"] = "ok"
		}

		status := http.StatusOK
		overall := "ok"
		if !allOK {
			status = http.StatusServiceUnavailable
			overall = "degraded"
		}

		WriteJSON(w, status, HealthResponse{
			Status:    overall,
			Checks:    checks,
			Timestamp: time.Now().UTC().Format(time.RFC3339),
		})
	})
}
