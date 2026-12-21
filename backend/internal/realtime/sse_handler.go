package realtime

import (
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"strconv"
	"time"

	"github.com/bus-app/backend/internal/httpapi"
)

const defaultKeepaliveInterval = 15 * time.Second

// SSEHandler streams live bus positions for a route variant over Server-Sent Events.
type SSEHandler struct {
	hub               *Hub
	checker           VariantChecker
	keepaliveInterval time.Duration
	logger            *slog.Logger
}

// NewSSEHandler creates an SSEHandler backed by hub and variant existence checker.
func NewSSEHandler(hub *Hub, checker VariantChecker, keepaliveInterval time.Duration, logger *slog.Logger) *SSEHandler {
	if keepaliveInterval <= 0 {
		keepaliveInterval = defaultKeepaliveInterval
	}
	if logger == nil {
		logger = slog.Default()
	}
	return &SSEHandler{
		hub:               hub,
		checker:           checker,
		keepaliveInterval: keepaliveInterval,
		logger:            logger,
	}
}

// HandleSnapshot handles GET /api/v1/routes/{variantId}/buses.
func (h *SSEHandler) HandleSnapshot(w http.ResponseWriter, r *http.Request) {
	rawID := r.PathValue("variantId")
	variantID, err := strconv.ParseInt(rawID, 10, 64)
	if err != nil || variantID <= 0 {
		httpapi.WriteError(w, http.StatusBadRequest, httpapi.ErrCodeValidation, "variantId must be a positive integer")
		return
	}

	exists, err := h.checker.VariantExists(r.Context(), variantID)
	if err != nil {
		h.logger.Error("check variant existence for snapshot failed", "variant_id", variantID, "error", err)
		httpapi.WriteError(w, http.StatusInternalServerError, httpapi.ErrCodeInternal, "failed to verify route variant")
		return
	}
	if !exists {
		httpapi.WriteError(w, http.StatusNotFound, httpapi.ErrCodeNotFound, "route variant not found")
		return
	}

	payload, err := h.hub.Snapshot(r.Context(), variantID)
	if err != nil {
		h.logger.Error("load variant snapshot failed", "variant_id", variantID, "error", err)
		httpapi.WriteError(w, http.StatusInternalServerError, httpapi.ErrCodeInternal, "failed to load active buses")
		return
	}

	httpapi.WriteJSON(w, http.StatusOK, payload)
}

// HandleStream handles GET /api/v1/routes/{variantId}/stream.
func (h *SSEHandler) HandleStream(w http.ResponseWriter, r *http.Request) {
	rawID := r.PathValue("variantId")
	variantID, err := strconv.ParseInt(rawID, 10, 64)
	if err != nil || variantID <= 0 {
		httpapi.WriteError(w, http.StatusBadRequest, httpapi.ErrCodeValidation, "variantId must be a positive integer")
		return
	}

	exists, err := h.checker.VariantExists(r.Context(), variantID)
	if err != nil {
		h.logger.Error("check variant existence for stream failed", "variant_id", variantID, "error", err)
		httpapi.WriteError(w, http.StatusInternalServerError, httpapi.ErrCodeInternal, "failed to verify route variant")
		return
	}
	if !exists {
		httpapi.WriteError(w, http.StatusNotFound, httpapi.ErrCodeNotFound, "route variant not found")
		return
	}

	flusher, ok := w.(http.Flusher)
	if !ok {
		httpapi.WriteError(w, http.StatusInternalServerError, httpapi.ErrCodeInternal, "streaming unsupported")
		return
	}

	ch, initial, unsubscribe, err := h.hub.Subscribe(r.Context(), variantID)
	if err != nil {
		if errors.Is(err, ErrHubClosed) {
			httpapi.WriteError(w, http.StatusServiceUnavailable, httpapi.ErrCodeInternal, "stream service shutting down")
			return
		}
		h.logger.Error("subscribe to variant stream failed", "variant_id", variantID, "error", err)
		httpapi.WriteError(w, http.StatusInternalServerError, httpapi.ErrCodeInternal, "failed to subscribe to stream")
		return
	}
	defer unsubscribe()

	headers := w.Header()
	headers.Set("Content-Type", "text/event-stream")
	headers.Set("Cache-Control", "no-cache")
	headers.Set("Connection", "keep-alive")
	headers.Set("X-Accel-Buffering", "no")
	w.WriteHeader(http.StatusOK)

	if err := writeSSEEvent(w, initial); err != nil {
		return
	}
	flusher.Flush()

	keepalive := time.NewTicker(h.keepaliveInterval)
	defer keepalive.Stop()

	for {
		select {
		case <-r.Context().Done():
			return

		case evt, ok := <-ch:
			if !ok {
				return
			}
			if err := writeSSEEvent(w, evt); err != nil {
				return
			}
			flusher.Flush()

		case <-keepalive.C:
			if _, err := fmt.Fprint(w, ": keepalive\n\n"); err != nil {
				return
			}
			flusher.Flush()
		}
	}
}

func writeSSEEvent(w http.ResponseWriter, evt StreamEvent) error {
	data, err := json.Marshal(evt.Payload)
	if err != nil {
		return err
	}
	_, err = fmt.Fprintf(w, "event: %s\ndata: %s\n\n", evt.Type, data)
	return err
}
