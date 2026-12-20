package search

import (
	"context"
	"errors"
	"fmt"
	"strings"
)

const (
	DefaultPlacesLimit  = 10
	DefaultRadiusMeters = 600.0
	MaxRadiusMeters     = 5000.0
)

// ErrInvalidInput indicates a client-side validation error.
var ErrInvalidInput = errors.New("invalid search input")

// Service orchestrates place lookup and route search strategies.
type Service struct {
	placesRepo PlacesRepository
	finder     RouteFinder
}

// NewService creates a new search Service.
func NewService(placesRepo PlacesRepository, finder RouteFinder) *Service {
	return &Service{
		placesRepo: placesRepo,
		finder:     finder,
	}
}

// SearchPlaces returns up to 10 matching stops and POIs for q.
func (s *Service) SearchPlaces(ctx context.Context, q string) ([]Place, error) {
	q = strings.TrimSpace(q)
	if q == "" {
		return nil, fmt.Errorf("%w: query parameter 'q' is required", ErrInvalidInput)
	}
	if len(q) > 120 {
		return nil, fmt.Errorf("%w: query parameter 'q' must be at most 120 characters", ErrInvalidInput)
	}
	return s.placesRepo.SearchPlaces(ctx, q, DefaultPlacesLimit)
}

// SearchRoutes validates coordinates and radius and delegates to the configured RouteFinder.
func (s *Service) SearchRoutes(ctx context.Context, query RouteSearchQuery) ([]RouteSearchResult, error) {
	if !isValidLat(query.OrigLat) || !isValidLng(query.OrigLng) {
		return nil, fmt.Errorf("%w: invalid origin coordinates", ErrInvalidInput)
	}
	if !isValidLat(query.DestLat) || !isValidLng(query.DestLng) {
		return nil, fmt.Errorf("%w: invalid destination coordinates", ErrInvalidInput)
	}
	if query.RadiusMeters == 0 {
		query.RadiusMeters = DefaultRadiusMeters
	}
	if query.RadiusMeters < 0 || query.RadiusMeters > MaxRadiusMeters {
		return nil, fmt.Errorf("%w: radiusMeters must be between 1 and %v", ErrInvalidInput, MaxRadiusMeters)
	}
	return s.finder.FindRoutes(ctx, query)
}

func isValidLat(lat float64) bool {
	return lat >= -90 && lat <= 90
}

func isValidLng(lng float64) bool {
	return lng >= -180 && lng <= 180
}
