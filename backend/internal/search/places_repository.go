package search

import (
	"context"
	"fmt"

	"github.com/jackc/pgx/v5/pgxpool"
)

// PlacesRepository defines text search across stops and points of interest.
type PlacesRepository interface {
	SearchPlaces(ctx context.Context, query string, limit int) ([]Place, error)
}

// PostgresPlacesRepository implements PlacesRepository using PostgreSQL ILIKE and pg_trgm similarity.
type PostgresPlacesRepository struct {
	pool *pgxpool.Pool
}

// NewPostgresPlacesRepository creates a PostgresPlacesRepository.
func NewPostgresPlacesRepository(pool *pgxpool.Pool) *PostgresPlacesRepository {
	return &PostgresPlacesRepository{pool: pool}
}

// SearchPlaces searches stops and points_of_interest by partial substring and trigram similarity.
func (r *PostgresPlacesRepository) SearchPlaces(ctx context.Context, query string, limit int) ([]Place, error) {
	if limit <= 0 || limit > 10 {
		limit = 10
	}

	rows, err := r.pool.Query(ctx, `
		SELECT id, source, name, category, lat, lng
		FROM (
			SELECT
				s.id,
				'stop' AS source,
				s.name,
				'stop' AS category,
				ST_Y(s.geom) AS lat,
				ST_X(s.geom) AS lng,
				GREATEST(
					similarity(s.name, $1),
					CASE WHEN s.name ILIKE '%' || $1 || '%' THEN 0.5 ELSE 0.0 END
				) AS score,
				CASE WHEN s.name ILIKE '%' || $1 || '%' THEN 0 ELSE 1 END AS match_rank
			FROM stops s
			WHERE s.name ILIKE '%' || $1 || '%' OR similarity(s.name, $1) >= 0.25

			UNION ALL

			SELECT
				p.id,
				'poi' AS source,
				p.name,
				p.category,
				ST_Y(p.geom) AS lat,
				ST_X(p.geom) AS lng,
				GREATEST(
					similarity(p.name, $1),
					CASE WHEN p.name ILIKE '%' || $1 || '%' THEN 0.5 ELSE 0.0 END
				) AS score,
				CASE WHEN p.name ILIKE '%' || $1 || '%' THEN 0 ELSE 1 END AS match_rank
			FROM points_of_interest p
			WHERE p.name ILIKE '%' || $1 || '%' OR similarity(p.name, $1) >= 0.25
		) combined
		ORDER BY match_rank ASC, score DESC, name ASC
		LIMIT $2
	`, query, limit)
	if err != nil {
		return nil, fmt.Errorf("search places %q: %w", query, err)
	}
	defer rows.Close()

	places := make([]Place, 0, limit)
	for rows.Next() {
		var p Place
		if err := rows.Scan(&p.ID, &p.Source, &p.Name, &p.Category, &p.Lat, &p.Lng); err != nil {
			return nil, fmt.Errorf("scan place row: %w", err)
		}
		places = append(places, p)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate place rows: %w", err)
	}

	return places, nil
}
