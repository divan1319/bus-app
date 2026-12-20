package pipeline

import (
	"context"
	"fmt"
)

// CorridorChecker calculates distance from a coordinate to an active route variant.
type CorridorChecker interface {
	DistanceToVariantMeters(ctx context.Context, variantID int64, lat, lng float64) (distanceMeters float64, exists bool, err error)
}

// CorridorStage ensures pings lie within maxMeters of the target route variant.
type CorridorStage struct {
	checker   CorridorChecker
	maxMeters float64
}

// NewCorridorStage creates a CorridorStage rejecting distances greater than maxMeters.
func NewCorridorStage(checker CorridorChecker, maxMeters float64) *CorridorStage {
	return &CorridorStage{
		checker:   checker,
		maxMeters: maxMeters,
	}
}

// Process verifies the variant exists and the ping is within the route corridor.
func (s *CorridorStage) Process(ctx context.Context, ping *Ping) error {
	dist, exists, err := s.checker.DistanceToVariantMeters(ctx, ping.VariantID, ping.Lat, ping.Lng)
	if err != nil {
		return fmt.Errorf("corridor check: %w", err)
	}
	if !exists {
		return ErrVariantNotFound
	}
	if dist > s.maxMeters {
		return &OffRouteError{DistanceMeters: dist}
	}
	return nil
}
