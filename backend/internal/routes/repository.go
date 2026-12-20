package routes

import (
	"context"
	"errors"
	"fmt"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// ErrNotFound is returned when a requested route variant does not exist.
var ErrNotFound = errors.New("route variant not found")

// Repository defines read operations for transit routes and variants.
type Repository interface {
	ListActiveRoutes(ctx context.Context) ([]Route, error)
	GetVariantDetail(ctx context.Context, variantID int64) (*VariantDetail, error)
}

// PostgresRepository implements Repository backed by PostgreSQL/PostGIS.
type PostgresRepository struct {
	pool *pgxpool.Pool
}

// NewPostgresRepository creates a PostgresRepository.
func NewPostgresRepository(pool *pgxpool.Pool) *PostgresRepository {
	return &PostgresRepository{pool: pool}
}

// ListActiveRoutes returns all active routes with their active variants (without geometry).
func (r *PostgresRepository) ListActiveRoutes(ctx context.Context) ([]Route, error) {
	rows, err := r.pool.Query(ctx, `
		SELECT
			rt.id,
			rt.code,
			rt.name,
			rt.description,
			TRIM(rt.color_hex),
			rt.is_active,
			rv.id,
			rv.direction,
			rv.label,
			rv.is_active
		FROM routes rt
		INNER JOIN route_variants rv
			ON rv.route_id = rt.id AND rv.is_active = TRUE
		WHERE rt.is_active = TRUE
		ORDER BY rt.code ASC,
			CASE rv.direction
				WHEN 'outbound' THEN 1
				WHEN 'inbound' THEN 2
				ELSE 3
			END ASC,
			rv.id ASC
	`)
	if err != nil {
		return nil, fmt.Errorf("query active routes: %w", err)
	}
	defer rows.Close()

	result := make([]Route, 0)
	indexByID := make(map[int64]int)

	for rows.Next() {
		var (
			rt Route
			v  VariantSummary
		)
		if err := rows.Scan(
			&rt.ID,
			&rt.Code,
			&rt.Name,
			&rt.Description,
			&rt.ColorHex,
			&rt.IsActive,
			&v.ID,
			&v.Direction,
			&v.Label,
			&v.IsActive,
		); err != nil {
			return nil, fmt.Errorf("scan route row: %w", err)
		}
		v.RouteID = rt.ID

		idx, exists := indexByID[rt.ID]
		if !exists {
			rt.Variants = []VariantSummary{v}
			indexByID[rt.ID] = len(result)
			result = append(result, rt)
		} else {
			result[idx].Variants = append(result[idx].Variants, v)
		}
	}

	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate route rows: %w", err)
	}

	return result, nil
}

// GetVariantDetail fetches variant metadata, PostGIS GeoJSON geometry, and ordered stops.
func (r *PostgresRepository) GetVariantDetail(ctx context.Context, variantID int64) (*VariantDetail, error) {
	var detail VariantDetail
	err := r.pool.QueryRow(ctx, `
		SELECT
			rv.id,
			rv.route_id,
			rt.code,
			rt.name,
			TRIM(rt.color_hex),
			rv.direction,
			rv.label,
			rv.is_active,
			ST_AsGeoJSON(rv.geom)::jsonb
		FROM route_variants rv
		INNER JOIN routes rt ON rt.id = rv.route_id
		WHERE rv.id = $1 AND rv.is_active = TRUE AND rt.is_active = TRUE
	`, variantID).Scan(
		&detail.ID,
		&detail.RouteID,
		&detail.RouteCode,
		&detail.RouteName,
		&detail.ColorHex,
		&detail.Direction,
		&detail.Label,
		&detail.IsActive,
		&detail.Geometry,
	)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, ErrNotFound
		}
		return nil, fmt.Errorf("query variant detail %d: %w", variantID, err)
	}

	stopRows, err := r.pool.Query(ctx, `
		SELECT
			s.id,
			rvs.sequence_order,
			s.name,
			s.reference_note,
			ST_Y(s.geom) AS lat,
			ST_X(s.geom) AS lng
		FROM route_variant_stops rvs
		INNER JOIN stops s ON s.id = rvs.stop_id
		WHERE rvs.route_variant_id = $1
		ORDER BY rvs.sequence_order ASC
	`, variantID)
	if err != nil {
		return nil, fmt.Errorf("query variant stops %d: %w", variantID, err)
	}
	defer stopRows.Close()

	stops := make([]Stop, 0)
	for stopRows.Next() {
		var s Stop
		if err := stopRows.Scan(
			&s.ID,
			&s.SequenceOrder,
			&s.Name,
			&s.ReferenceNote,
			&s.Lat,
			&s.Lng,
		); err != nil {
			return nil, fmt.Errorf("scan stop row: %w", err)
		}
		stops = append(stops, s)
	}
	if err := stopRows.Err(); err != nil {
		return nil, fmt.Errorf("iterate stop rows: %w", err)
	}

	detail.Stops = stops
	return &detail, nil
}
