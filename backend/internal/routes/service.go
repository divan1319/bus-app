package routes

import (
	"context"
	"fmt"
)

// Service provides business operations for the routes catalog.
type Service struct {
	repo Repository
}

// NewService creates a new routes Service.
func NewService(repo Repository) *Service {
	return &Service{repo: repo}
}

// ListActiveRoutes returns all active routes with their active variants.
func (s *Service) ListActiveRoutes(ctx context.Context) ([]Route, error) {
	return s.repo.ListActiveRoutes(ctx)
}

// GetVariantDetail returns a single active route variant with GeoJSON geometry and stops.
func (s *Service) GetVariantDetail(ctx context.Context, variantID int64) (*VariantDetail, error) {
	if variantID <= 0 {
		return nil, fmt.Errorf("variantId must be a positive integer")
	}
	return s.repo.GetVariantDetail(ctx, variantID)
}
