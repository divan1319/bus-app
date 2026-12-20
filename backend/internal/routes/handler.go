package routes

import (
	"errors"
	"log/slog"
	"net/http"
	"strconv"

	"github.com/bus-app/backend/internal/httpapi"
)

// Handler exposes HTTP endpoints for the routes catalog.
type Handler struct {
	service *Service
	logger  *slog.Logger
}

// NewHandler creates a new routes HTTP Handler.
func NewHandler(service *Service, logger *slog.Logger) *Handler {
	if logger == nil {
		logger = slog.Default()
	}
	return &Handler{service: service, logger: logger}
}

// ListRoutes handles GET /api/v1/routes.
func (h *Handler) ListRoutes(w http.ResponseWriter, r *http.Request) {
	items, err := h.service.ListActiveRoutes(r.Context())
	if err != nil {
		h.logger.Error("list active routes failed", "error", err)
		httpapi.WriteError(w, http.StatusInternalServerError, httpapi.ErrCodeInternal, "failed to load routes")
		return
	}
	httpapi.WriteJSON(w, http.StatusOK, toListRoutesResponse(items))
}

// GetVariantDetail handles GET /api/v1/routes/{variantId}.
func (h *Handler) GetVariantDetail(w http.ResponseWriter, r *http.Request) {
	rawID := r.PathValue("variantId")
	variantID, err := strconv.ParseInt(rawID, 10, 64)
	if err != nil || variantID <= 0 {
		httpapi.WriteError(w, http.StatusBadRequest, httpapi.ErrCodeValidation, "variantId must be a positive integer")
		return
	}

	detail, err := h.service.GetVariantDetail(r.Context(), variantID)
	if err != nil {
		if errors.Is(err, ErrNotFound) {
			httpapi.WriteError(w, http.StatusNotFound, httpapi.ErrCodeNotFound, "route variant not found")
			return
		}
		h.logger.Error("get variant detail failed", "variant_id", variantID, "error", err)
		httpapi.WriteError(w, http.StatusInternalServerError, httpapi.ErrCodeInternal, "failed to load route variant")
		return
	}

	httpapi.WriteJSON(w, http.StatusOK, toVariantDetailDTO(detail))
}
