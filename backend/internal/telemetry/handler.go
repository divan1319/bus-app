package telemetry

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"math"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/bus-app/backend/internal/httpapi"
	"github.com/bus-app/backend/internal/telemetry/pipeline"
)

const maxPingBodyBytes = 64 << 10

// SessionDeleter removes an active telemetry session idempotently.
type SessionDeleter interface {
	DeleteSession(ctx context.Context, sessionID string) error
}

// Handler exposes HTTP endpoints for telemetry ingestion and session deletion.
type Handler struct {
	pipeline   *pipeline.Pipeline
	deleter    SessionDeleter
	ttlSeconds int
	logger     *slog.Logger
	now        func() time.Time
}

// NewHandler creates a telemetry HTTP Handler.
func NewHandler(pipe *pipeline.Pipeline, deleter SessionDeleter, ttlSeconds int, logger *slog.Logger) *Handler {
	if logger == nil {
		logger = slog.Default()
	}
	if ttlSeconds <= 0 {
		ttlSeconds = 120
	}
	return &Handler{
		pipeline:   pipe,
		deleter:    deleter,
		ttlSeconds: ttlSeconds,
		logger:     logger,
		now:        time.Now,
	}
}

// HandlePing handles POST /api/v1/telemetry/ping.
func (h *Handler) HandlePing(w http.ResponseWriter, r *http.Request) {
	r.Body = http.MaxBytesReader(w, r.Body, maxPingBodyBytes)
	defer r.Body.Close()

	var req PingRequest
	dec := json.NewDecoder(r.Body)
	if err := dec.Decode(&req); err != nil {
		if errors.Is(err, io.EOF) {
			httpapi.WriteError(w, http.StatusBadRequest, httpapi.ErrCodeValidation, "request body is required")
			return
		}
		httpapi.WriteError(w, http.StatusBadRequest, httpapi.ErrCodeValidation, "invalid JSON payload")
		return
	}

	if req.Lat == nil || req.Lng == nil || req.Speed == nil || req.Heading == nil {
		httpapi.WriteError(w, http.StatusBadRequest, httpapi.ErrCodeValidation, "lat, lng, speed, and heading are required")
		return
	}

	var ts time.Time
	if rawTS := strings.TrimSpace(req.TS); rawTS != "" {
		parsed, err := time.Parse(time.RFC3339Nano, rawTS)
		if err != nil {
			httpapi.WriteError(w, http.StatusBadRequest, httpapi.ErrCodeValidation, "ts must be a valid RFC3339 timestamp")
			return
		}
		ts = parsed.UTC()
	}

	p := pipeline.Ping{
		SessionID: req.SessionID,
		VariantID: req.VariantID,
		Lat:       *req.Lat,
		Lng:       *req.Lng,
		Speed:     *req.Speed,
		Heading:   *req.Heading,
		TS:        ts,
	}

	if err := h.pipeline.Run(r.Context(), &p); err != nil {
		h.writePipelineError(w, &p, err)
		return
	}

	httpapi.WriteJSON(w, http.StatusOK, PingAcceptedResponse{
		Status:     "accepted",
		SessionID:  p.SessionID,
		VariantID:  p.VariantID,
		TTLSeconds: h.ttlSeconds,
		ServerTS:   h.now().UTC().Format(time.RFC3339),
	})
}

func (h *Handler) writePipelineError(w http.ResponseWriter, p *pipeline.Ping, err error) {
	var valErr *pipeline.ValidationError
	if errors.As(err, &valErr) || errors.Is(err, pipeline.ErrValidation) {
		httpapi.WriteError(w, http.StatusBadRequest, httpapi.ErrCodeValidation, err.Error())
		return
	}

	var rlErr *pipeline.RateLimitedError
	if errors.As(err, &rlErr) {
		retry := rlErr.RetryAfterSeconds
		if retry < 1 {
			retry = 1
		}
		w.Header().Set("Retry-After", strconv.Itoa(retry))
		httpapi.WriteJSON(w, http.StatusTooManyRequests, RateLimitedResponse{
			Status:            "rate_limited",
			RetryAfterSeconds: retry,
			Error: httpapi.ErrorBody{
				Code:    httpapi.ErrCodeRateLimited,
				Message: "Too many pings for this session",
			},
		})
		return
	}

	if errors.Is(err, pipeline.ErrVariantNotFound) {
		httpapi.WriteError(w, http.StatusNotFound, httpapi.ErrCodeNotFound, "route variant not found")
		return
	}

	var offErr *pipeline.OffRouteError
	if errors.As(err, &offErr) {
		rounded := math.Round(offErr.DistanceMeters*10) / 10
		httpapi.WriteJSON(w, http.StatusUnprocessableEntity, OffRouteResponse{
			Status:         "off_route",
			DistanceMeters: rounded,
			Error: httpapi.ErrorBody{
				Code:    httpapi.ErrCodeOffRoute,
				Message: "Location is outside the route corridor",
			},
		})
		return
	}

	var immErr *pipeline.ImmobileError
	if errors.As(err, &immErr) {
		httpapi.WriteJSON(w, http.StatusUnprocessableEntity, ImmobileResponse{
			Status:            "immobile",
			StationarySeconds: immErr.StationarySeconds,
			Error: httpapi.ErrorBody{
				Code:    httpapi.ErrCodeImmobile,
				Message: "Session paused due to prolonged immobility",
			},
		})
		return
	}

	h.logger.Error("telemetry ping failed",
		"session_id", p.SessionID,
		"variant_id", p.VariantID,
		"error", err,
	)
	httpapi.WriteError(w, http.StatusInternalServerError, httpapi.ErrCodeInternal, "failed to process telemetry ping")
}

// HandleDeleteSession handles DELETE /api/v1/telemetry/session/{sessionId}.
func (h *Handler) HandleDeleteSession(w http.ResponseWriter, r *http.Request) {
	rawID := r.PathValue("sessionId")
	sessionID, err := ParseUUID(rawID)
	if err != nil {
		httpapi.WriteError(w, http.StatusBadRequest, httpapi.ErrCodeValidation, "sessionId must be a valid non-nil UUID")
		return
	}

	if err := h.deleter.DeleteSession(r.Context(), sessionID); err != nil {
		h.logger.Error("delete telemetry session failed", "session_id", sessionID, "error", err)
		httpapi.WriteError(w, http.StatusInternalServerError, httpapi.ErrCodeInternal, "failed to delete session")
		return
	}

	w.WriteHeader(http.StatusNoContent)
}
