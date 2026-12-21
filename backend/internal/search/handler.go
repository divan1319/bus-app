package search

import (
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"strconv"

	"github.com/bus-app/backend/internal/httpapi"
)

// Handler exposes HTTP endpoints for places and directional route search.
type Handler struct {
	service *Service
	logger  *slog.Logger
}

// NewHandler creates a new search HTTP Handler.
func NewHandler(service *Service, logger *slog.Logger) *Handler {
	if logger == nil {
		logger = slog.Default()
	}
	return &Handler{service: service, logger: logger}
}

// SearchPlaces handles GET /api/v1/search/places?q=...
func (h *Handler) SearchPlaces(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query().Get("q")
	places, err := h.service.SearchPlaces(r.Context(), q)
	if err != nil {
		if errors.Is(err, ErrInvalidInput) {
			httpapi.WriteError(w, http.StatusBadRequest, httpapi.ErrCodeValidation, err.Error())
			return
		}
		h.logger.Error("search places failed", "query", q, "error", err)
		httpapi.WriteError(w, http.StatusInternalServerError, httpapi.ErrCodeInternal, "failed to search places")
		return
	}
	httpapi.WriteJSON(w, http.StatusOK, toSearchPlacesResponse(places))
}

// SearchRoutes handles GET /api/v1/search/routes?origLat=&origLng=&destLat=&destLng=&radiusMeters=600&includeTransfers=true
func (h *Handler) SearchRoutes(w http.ResponseWriter, r *http.Request) {
	qp := r.URL.Query()

	origLat, err := parseRequiredFloat(qp.Get("origLat"), "origLat")
	if err != nil {
		httpapi.WriteError(w, http.StatusBadRequest, httpapi.ErrCodeValidation, err.Error())
		return
	}
	origLng, err := parseRequiredFloat(qp.Get("origLng"), "origLng")
	if err != nil {
		httpapi.WriteError(w, http.StatusBadRequest, httpapi.ErrCodeValidation, err.Error())
		return
	}
	destLat, err := parseRequiredFloat(qp.Get("destLat"), "destLat")
	if err != nil {
		httpapi.WriteError(w, http.StatusBadRequest, httpapi.ErrCodeValidation, err.Error())
		return
	}
	destLng, err := parseRequiredFloat(qp.Get("destLng"), "destLng")
	if err != nil {
		httpapi.WriteError(w, http.StatusBadRequest, httpapi.ErrCodeValidation, err.Error())
		return
	}

	radius := DefaultRadiusMeters
	if rawRadius := qp.Get("radiusMeters"); rawRadius != "" {
		parsed, err := strconv.ParseFloat(rawRadius, 64)
		if err != nil || parsed <= 0 {
			httpapi.WriteError(w, http.StatusBadRequest, httpapi.ErrCodeValidation, "radiusMeters must be a positive number")
			return
		}
		radius = parsed
	}

	includeTransfers := true
	if rawInclude := qp.Get("includeTransfers"); rawInclude != "" {
		parsed, err := strconv.ParseBool(rawInclude)
		if err != nil {
			httpapi.WriteError(w, http.StatusBadRequest, httpapi.ErrCodeValidation, "includeTransfers must be a boolean")
			return
		}
		includeTransfers = parsed
	}

	results, transfers, err := h.service.SearchRoutesWithTransfers(r.Context(), RouteSearchQuery{
		OrigLat:          origLat,
		OrigLng:          origLng,
		DestLat:          destLat,
		DestLng:          destLng,
		RadiusMeters:     radius,
		IncludeTransfers: includeTransfers,
	})
	if err != nil {
		if errors.Is(err, ErrInvalidInput) {
			httpapi.WriteError(w, http.StatusBadRequest, httpapi.ErrCodeValidation, err.Error())
			return
		}
		h.logger.Error("search routes failed", "error", err)
		httpapi.WriteError(w, http.StatusInternalServerError, httpapi.ErrCodeInternal, "failed to search routes")
		return
	}

	httpapi.WriteJSON(w, http.StatusOK, toSearchRoutesResponse(results, transfers))
}

func parseRequiredFloat(raw, name string) (float64, error) {
	if raw == "" {
		return 0, fmt.Errorf("query parameter '%s' is required", name)
	}
	v, err := strconv.ParseFloat(raw, 64)
	if err != nil {
		return 0, fmt.Errorf("query parameter '%s' must be a valid number", name)
	}
	return v, nil
}
