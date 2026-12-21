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
	placesRepo       PlacesRepository
	finder           RouteFinder
	transferFinder   TransferRouteFinder
	externalGeocoder ExternalGeocoder
}

// NewService creates a new search Service.
func NewService(placesRepo PlacesRepository, finder RouteFinder) *Service {
	return &Service{
		placesRepo: placesRepo,
		finder:     finder,
	}
}

// WithTransferFinder configures an optional 1-transfer route finder.
func (s *Service) WithTransferFinder(tf TransferRouteFinder) *Service {
	s.transferFinder = tf
	return s
}

// WithExternalGeocoder configures an optional external geocoder fallback.
func (s *Service) WithExternalGeocoder(g ExternalGeocoder) *Service {
	s.externalGeocoder = g
	return s
}

// SearchPlaces returns up to 10 matching stops and POIs for q. Local PostGIS
// results always appear first; when an external geocoder is configured and
// fewer than 10 local matches exist, deduplicated external matches are appended.
func (s *Service) SearchPlaces(ctx context.Context, q string) ([]Place, error) {
	q = strings.TrimSpace(q)
	if q == "" {
		return nil, fmt.Errorf("%w: query parameter 'q' is required", ErrInvalidInput)
	}
	if len(q) > 120 {
		return nil, fmt.Errorf("%w: query parameter 'q' must be at most 120 characters", ErrInvalidInput)
	}

	local, err := s.placesRepo.SearchPlaces(ctx, q, DefaultPlacesLimit)
	if err != nil {
		return nil, err
	}
	if s.externalGeocoder == nil || len(local) >= DefaultPlacesLimit {
		return local, nil
	}

	seen := make(map[string]struct{}, len(local))
	for _, p := range local {
		seen[strings.ToLower(strings.TrimSpace(p.Name))] = struct{}{}
	}

	ext, err := s.externalGeocoder.SearchPlaces(ctx, q, DefaultPlacesLimit)
	if err != nil {
		// Graceful fallback: return local results on external geocoder failure.
		return local, nil
	}

	out := make([]Place, len(local), DefaultPlacesLimit)
	copy(out, local)
	for _, p := range ext {
		if len(out) >= DefaultPlacesLimit {
			break
		}
		key := strings.ToLower(strings.TrimSpace(p.Name))
		if key == "" {
			continue
		}
		if _, exists := seen[key]; exists {
			continue
		}
		seen[key] = struct{}{}
		out = append(out, p)
	}
	return out, nil
}

// SearchRoutes validates coordinates and radius and delegates to the configured RouteFinder.
func (s *Service) SearchRoutes(ctx context.Context, query RouteSearchQuery) ([]RouteSearchResult, error) {
	query.IncludeTransfers = false
	direct, _, err := s.SearchRoutesWithTransfers(ctx, query)
	return direct, err
}

// SearchRoutesWithTransfers validates coordinates and radius, returns direct route
// matches, and optionally includes 1-transfer itineraries when configured.
func (s *Service) SearchRoutesWithTransfers(ctx context.Context, query RouteSearchQuery) ([]RouteSearchResult, []TransferRouteResult, error) {
	if !isValidLat(query.OrigLat) || !isValidLng(query.OrigLng) {
		return nil, nil, fmt.Errorf("%w: invalid origin coordinates", ErrInvalidInput)
	}
	if !isValidLat(query.DestLat) || !isValidLng(query.DestLng) {
		return nil, nil, fmt.Errorf("%w: invalid destination coordinates", ErrInvalidInput)
	}
	if query.RadiusMeters == 0 {
		query.RadiusMeters = DefaultRadiusMeters
	}
	if query.RadiusMeters < 0 || query.RadiusMeters > MaxRadiusMeters {
		return nil, nil, fmt.Errorf("%w: radiusMeters must be between 1 and %v", ErrInvalidInput, MaxRadiusMeters)
	}

	direct, err := s.finder.FindRoutes(ctx, query)
	if err != nil {
		return nil, nil, err
	}

	transfers := []TransferRouteResult{}
	if query.IncludeTransfers && s.transferFinder != nil {
		transfers, err = s.transferFinder.FindTransfers(ctx, query)
		if err != nil {
			return nil, nil, err
		}
	}

	return direct, transfers, nil
}

func isValidLat(lat float64) bool {
	return lat >= -90 && lat <= 90
}

func isValidLng(lng float64) bool {
	return lng >= -180 && lng <= 180
}
