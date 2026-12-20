package telemetry

import (
	"context"
	"errors"
	"fmt"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// CorridorRepository queries PostGIS to validate ping proximity to route variants.
type CorridorRepository struct {
	pool *pgxpool.Pool
}

// NewCorridorRepository creates a CorridorRepository backed by pgxpool.
func NewCorridorRepository(pool *pgxpool.Pool) *CorridorRepository {
	return &CorridorRepository{pool: pool}
}

// DistanceToVariantMeters returns the shortest geodesic distance in meters from
// (lat, lng) to the active route variant's LineString geometry.
// Note: PostGIS ST_MakePoint takes (lng, lat) order.
func (r *CorridorRepository) DistanceToVariantMeters(ctx context.Context, variantID int64, lat, lng float64) (float64, bool, error) {
	const query = `
		SELECT ST_Distance(
			rv.geom::geography,
			ST_SetSRID(ST_MakePoint($2, $3), 4326)::geography
		) AS distance_meters
		FROM route_variants rv
		INNER JOIN routes r ON r.id = rv.route_id
		WHERE rv.id = $1
		  AND rv.is_active = TRUE
		  AND r.is_active = TRUE
	`

	var dist float64
	err := r.pool.QueryRow(ctx, query, variantID, lng, lat).Scan(&dist)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return 0, false, nil
		}
		return 0, false, fmt.Errorf("query corridor distance for variant %d: %w", variantID, err)
	}
	return dist, true, nil
}

// VariantExists reports whether variantID refers to an active variant of an active route.
func (r *CorridorRepository) VariantExists(ctx context.Context, variantID int64) (bool, error) {
	const query = `
		SELECT EXISTS (
			SELECT 1
			FROM route_variants rv
			INNER JOIN routes r ON r.id = rv.route_id
			WHERE rv.id = $1
			  AND rv.is_active = TRUE
			  AND r.is_active = TRUE
		)
	`
	var exists bool
	if err := r.pool.QueryRow(ctx, query, variantID).Scan(&exists); err != nil {
		return false, fmt.Errorf("check variant existence %d: %w", variantID, err)
	}
	return exists, nil
}
