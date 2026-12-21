package search

import (
	"context"
	"fmt"

	"github.com/jackc/pgx/v5/pgxpool"
)

const (
	defaultTransferMaxWalkMeters = 350.0
	maxTransferResults           = 5
)

// TransferRouteFinder finds 1-transfer itineraries across distinct routes.
type TransferRouteFinder interface {
	FindTransfers(ctx context.Context, query RouteSearchQuery) ([]TransferRouteResult, error)
}

// PostGISTransferFinder queries PostGIS to find directional 1-transfer trips.
type PostGISTransferFinder struct {
	pool                  *pgxpool.Pool
	transferMaxWalkMeters float64
}

// NewPostGISTransferFinder creates a PostGISTransferFinder.
func NewPostGISTransferFinder(pool *pgxpool.Pool, transferMaxWalkMeters float64) *PostGISTransferFinder {
	if transferMaxWalkMeters <= 0 {
		transferMaxWalkMeters = defaultTransferMaxWalkMeters
	}
	return &PostGISTransferFinder{
		pool:                  pool,
		transferMaxWalkMeters: transferMaxWalkMeters,
	}
}

// FindTransfers returns up to 5 directional 1-transfer itineraries across distinct
// route_ids where a stop on leg1 (after origin) is within transferMaxWalkMeters of
// leg2's corridor (before destination), ordered by total_walk_meters ASC.
func (f *PostGISTransferFinder) FindTransfers(ctx context.Context, query RouteSearchQuery) ([]TransferRouteResult, error) {
	// PostGIS ST_MakePoint expects (lng, lat) order.
	rows, err := f.pool.Query(ctx, `
		WITH params AS (
			SELECT
				ST_SetSRID(ST_MakePoint($1, $2), 4326) AS orig_geom,
				ST_SetSRID(ST_MakePoint($3, $4), 4326) AS dest_geom,
				$5::double precision AS radius_meters,
				$6::double precision AS transfer_max_walk_meters
		),
		leg1 AS (
			SELECT
				rv.id AS variant_id,
				rv.route_id,
				rt.code AS route_code,
				rt.name AS route_name,
				TRIM(rt.color_hex) AS color_hex,
				rv.direction,
				rv.label,
				rv.geom,
				ST_Distance(rv.geom::geography, p.orig_geom::geography) AS origin_walk_meters,
				ST_LineLocatePoint(rv.geom, p.orig_geom) AS origin_fraction
			FROM route_variants rv
			INNER JOIN routes rt ON rt.id = rv.route_id
			CROSS JOIN params p
			WHERE
				rv.is_active = TRUE
				AND rt.is_active = TRUE
				AND ST_DWithin(rv.geom::geography, p.orig_geom::geography, p.radius_meters)
		),
		leg2 AS (
			SELECT
				rv.id AS variant_id,
				rv.route_id,
				rt.code AS route_code,
				rt.name AS route_name,
				TRIM(rt.color_hex) AS color_hex,
				rv.direction,
				rv.label,
				rv.geom,
				ST_Distance(rv.geom::geography, p.dest_geom::geography) AS destination_walk_meters,
				ST_LineLocatePoint(rv.geom, p.dest_geom) AS destination_fraction
			FROM route_variants rv
			INNER JOIN routes rt ON rt.id = rv.route_id
			CROSS JOIN params p
			WHERE
				rv.is_active = TRUE
				AND rt.is_active = TRUE
				AND ST_DWithin(rv.geom::geography, p.dest_geom::geography, p.radius_meters)
		),
		candidates AS (
			SELECT DISTINCT ON (l1.variant_id, l2.variant_id)
				l1.variant_id AS l1_variant_id,
				l1.route_id AS l1_route_id,
				l1.route_code AS l1_route_code,
				l1.route_name AS l1_route_name,
				l1.color_hex AS l1_color_hex,
				l1.direction AS l1_direction,
				l1.label AS l1_label,
				l1.origin_walk_meters AS origin_walk_meters,
				l1.origin_fraction AS l1_origin_fraction,
				ST_LineLocatePoint(l1.geom, s1.geom) AS l1_dest_fraction,

				l2.variant_id AS l2_variant_id,
				l2.route_id AS l2_route_id,
				l2.route_code AS l2_route_code,
				l2.route_name AS l2_route_name,
				l2.color_hex AS l2_color_hex,
				l2.direction AS l2_direction,
				l2.label AS l2_label,
				l2.destination_walk_meters AS destination_walk_meters,
				ST_LineLocatePoint(l2.geom, s1.geom) AS l2_origin_fraction,
				l2.destination_fraction AS l2_dest_fraction,

				s1.name AS transfer_name,
				ST_Y(s1.geom) AS transfer_lat,
				ST_X(s1.geom) AS transfer_lng,
				ST_Distance(s1.geom::geography, l2.geom::geography) AS transfer_walk_meters,
				l1.origin_walk_meters + ST_Distance(s1.geom::geography, l2.geom::geography) + l2.destination_walk_meters AS total_walk_meters
			FROM leg1 l1
			INNER JOIN route_variant_stops rvs1 ON rvs1.route_variant_id = l1.variant_id
			INNER JOIN stops s1 ON s1.id = rvs1.stop_id
			INNER JOIN leg2 l2 ON l2.route_id <> l1.route_id
			CROSS JOIN params p
			WHERE
				ST_DWithin(s1.geom::geography, l2.geom::geography, p.transfer_max_walk_meters)
				AND l1.origin_fraction < ST_LineLocatePoint(l1.geom, s1.geom)
				AND ST_LineLocatePoint(l2.geom, s1.geom) < l2.destination_fraction
			ORDER BY
				l1.variant_id ASC,
				l2.variant_id ASC,
				transfer_walk_meters ASC,
				s1.id ASC
		)
		SELECT
			l1_variant_id, l1_route_id, l1_route_code, l1_route_name, l1_color_hex, l1_direction, l1_label,
			origin_walk_meters, l1_origin_fraction, l1_dest_fraction,
			l2_variant_id, l2_route_id, l2_route_code, l2_route_name, l2_color_hex, l2_direction, l2_label,
			destination_walk_meters, l2_origin_fraction, l2_dest_fraction,
			transfer_name, transfer_lat, transfer_lng, transfer_walk_meters, total_walk_meters
		FROM candidates
		ORDER BY total_walk_meters ASC, l1_variant_id ASC, l2_variant_id ASC
		LIMIT $7
	`, query.OrigLng, query.OrigLat, query.DestLng, query.DestLat, query.RadiusMeters, f.transferMaxWalkMeters, maxTransferResults)
	if err != nil {
		return nil, fmt.Errorf("find transfer routes: %w", err)
	}
	defer rows.Close()

	results := make([]TransferRouteResult, 0)
	for rows.Next() {
		var tr TransferRouteResult
		if err := rows.Scan(
			&tr.FirstLeg.VariantID,
			&tr.FirstLeg.RouteID,
			&tr.FirstLeg.RouteCode,
			&tr.FirstLeg.RouteName,
			&tr.FirstLeg.ColorHex,
			&tr.FirstLeg.Direction,
			&tr.FirstLeg.Label,
			&tr.OriginWalkMeters,
			&tr.FirstLeg.OriginFraction,
			&tr.FirstLeg.DestinationFraction,

			&tr.SecondLeg.VariantID,
			&tr.SecondLeg.RouteID,
			&tr.SecondLeg.RouteCode,
			&tr.SecondLeg.RouteName,
			&tr.SecondLeg.ColorHex,
			&tr.SecondLeg.Direction,
			&tr.SecondLeg.Label,
			&tr.DestinationWalkMeters,
			&tr.SecondLeg.OriginFraction,
			&tr.SecondLeg.DestinationFraction,

			&tr.TransferPoint.Name,
			&tr.TransferPoint.Lat,
			&tr.TransferPoint.Lng,
			&tr.TransferWalkMeters,
			&tr.TotalWalkMeters,
		); err != nil {
			return nil, fmt.Errorf("scan transfer route result: %w", err)
		}

		tr.OriginWalkMeters = roundTo(tr.OriginWalkMeters, 1)
		tr.TransferWalkMeters = roundTo(tr.TransferWalkMeters, 1)
		tr.DestinationWalkMeters = roundTo(tr.DestinationWalkMeters, 1)
		tr.TotalWalkMeters = roundTo(tr.OriginWalkMeters+tr.TransferWalkMeters+tr.DestinationWalkMeters, 1)

		tr.FirstLeg.OriginWalkMeters = tr.OriginWalkMeters
		tr.FirstLeg.DestinationWalkMeters = 0
		tr.FirstLeg.TotalWalkMeters = tr.OriginWalkMeters
		tr.FirstLeg.OriginFraction = roundTo(tr.FirstLeg.OriginFraction, 4)
		tr.FirstLeg.DestinationFraction = roundTo(tr.FirstLeg.DestinationFraction, 4)

		tr.SecondLeg.OriginWalkMeters = tr.TransferWalkMeters
		tr.SecondLeg.DestinationWalkMeters = tr.DestinationWalkMeters
		tr.SecondLeg.TotalWalkMeters = roundTo(tr.TransferWalkMeters+tr.DestinationWalkMeters, 1)
		tr.SecondLeg.OriginFraction = roundTo(tr.SecondLeg.OriginFraction, 4)
		tr.SecondLeg.DestinationFraction = roundTo(tr.SecondLeg.DestinationFraction, 4)

		results = append(results, tr)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate transfer route results: %w", err)
	}

	return results, nil
}
