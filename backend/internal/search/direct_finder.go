package search

import (
	"context"
	"fmt"
	"math"

	"github.com/jackc/pgx/v5/pgxpool"
)

// DirectRouteFinder finds single-seat (direct) active route variants passing
// near both origin and destination in the correct direction of travel.
type DirectRouteFinder struct {
	pool *pgxpool.Pool
}

// NewDirectRouteFinder creates a PostGIS-backed DirectRouteFinder.
func NewDirectRouteFinder(pool *pgxpool.Pool) *DirectRouteFinder {
	return &DirectRouteFinder{pool: pool}
}

// FindRoutes queries PostGIS using geography ST_DWithin for both endpoints and
// linear referencing ST_LineLocatePoint to enforce origin-before-destination order.
func (f *DirectRouteFinder) FindRoutes(ctx context.Context, query RouteSearchQuery) ([]RouteSearchResult, error) {
	// PostGIS ST_MakePoint expects (lng, lat) order.
	rows, err := f.pool.Query(ctx, `
		WITH params AS (
			SELECT
				ST_SetSRID(ST_MakePoint($1, $2), 4326) AS orig_geom,
				ST_SetSRID(ST_MakePoint($3, $4), 4326) AS dest_geom,
				$5::double precision AS radius_meters
		)
		SELECT
			rv.id AS variant_id,
			rv.route_id,
			rt.code AS route_code,
			rt.name AS route_name,
			TRIM(rt.color_hex) AS color_hex,
			rv.direction,
			rv.label,
			ST_Distance(rv.geom::geography, p.orig_geom::geography) AS origin_walk_meters,
			ST_Distance(rv.geom::geography, p.dest_geom::geography) AS destination_walk_meters,
			ST_Distance(rv.geom::geography, p.orig_geom::geography) + ST_Distance(rv.geom::geography, p.dest_geom::geography) AS total_walk_meters,
			ST_LineLocatePoint(rv.geom, p.orig_geom) AS origin_fraction,
			ST_LineLocatePoint(rv.geom, p.dest_geom) AS destination_fraction
		FROM route_variants rv
		INNER JOIN routes rt ON rt.id = rv.route_id
		CROSS JOIN params p
		WHERE
			rv.is_active = TRUE
			AND rt.is_active = TRUE
			AND ST_DWithin(rv.geom::geography, p.orig_geom::geography, p.radius_meters)
			AND ST_DWithin(rv.geom::geography, p.dest_geom::geography, p.radius_meters)
			AND ST_LineLocatePoint(rv.geom, p.orig_geom) < ST_LineLocatePoint(rv.geom, p.dest_geom)
		ORDER BY total_walk_meters ASC, rv.id ASC
	`, query.OrigLng, query.OrigLat, query.DestLng, query.DestLat, query.RadiusMeters)
	if err != nil {
		return nil, fmt.Errorf("find direct routes: %w", err)
	}
	defer rows.Close()

	results := make([]RouteSearchResult, 0)
	for rows.Next() {
		var r RouteSearchResult
		if err := rows.Scan(
			&r.VariantID,
			&r.RouteID,
			&r.RouteCode,
			&r.RouteName,
			&r.ColorHex,
			&r.Direction,
			&r.Label,
			&r.OriginWalkMeters,
			&r.DestinationWalkMeters,
			&r.TotalWalkMeters,
			&r.OriginFraction,
			&r.DestinationFraction,
		); err != nil {
			return nil, fmt.Errorf("scan route search result: %w", err)
		}
		r.OriginWalkMeters = roundTo(r.OriginWalkMeters, 1)
		r.DestinationWalkMeters = roundTo(r.DestinationWalkMeters, 1)
		r.TotalWalkMeters = roundTo(r.TotalWalkMeters, 1)
		r.OriginFraction = roundTo(r.OriginFraction, 4)
		r.DestinationFraction = roundTo(r.DestinationFraction, 4)
		results = append(results, r)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate route search results: %w", err)
	}

	return results, nil
}

func roundTo(val float64, decimals int) float64 {
	pow := math.Pow(10, float64(decimals))
	return math.Round(val*pow) / pow
}
