package main

import (
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"log/slog"
	"os"

	"github.com/bus-app/backend/internal/config"
	"github.com/bus-app/backend/internal/platform/postgres"
	"github.com/bus-app/backend/migrations"
	"github.com/jackc/pgx/v5"
)

type routeFeatureCollection struct {
	Type     string         `json:"type"`
	Features []routeFeature `json:"features"`
}

type routeFeature struct {
	Type       string          `json:"type"`
	Properties routeProperties `json:"properties"`
	Geometry   json.RawMessage `json:"geometry"`
}

type routeProperties struct {
	RouteCode   string     `json:"route_code"`
	RouteName   string     `json:"route_name"`
	Description string     `json:"description"`
	ColorHex    string     `json:"color_hex"`
	Direction   string     `json:"direction"`
	Label       string     `json:"label"`
	Stops       []stopSpec `json:"stops"`
}

type stopSpec struct {
	SequenceOrder int        `json:"sequence_order"`
	Name          string     `json:"name"`
	ReferenceNote string     `json:"reference_note"`
	Coordinates   [2]float64 `json:"coordinates"` // [lng, lat]
}

type poiFeatureCollection struct {
	Type     string       `json:"type"`
	Features []poiFeature `json:"features"`
}

type poiFeature struct {
	Type       string        `json:"type"`
	Properties poiProperties `json:"properties"`
	Geometry   poiGeometry   `json:"geometry"`
}

type poiProperties struct {
	Name     string `json:"name"`
	Category string `json:"category"`
}

type poiGeometry struct {
	Type        string     `json:"type"`
	Coordinates [2]float64 `json:"coordinates"` // [lng, lat]
}

type rowCounts struct {
	Routes            int64
	RouteVariants     int64
	Stops             int64
	RouteVariantStops int64
	POIs              int64
}

func main() {
	routesPath := flag.String("routes", "data/san_salvador_routes.geojson", "path to routes GeoJSON file")
	poisPath := flag.String("pois", "data/san_salvador_pois.geojson", "path to POIs GeoJSON file")
	flag.Parse()

	logger := slog.New(slog.NewJSONHandler(os.Stdout, &slog.HandlerOptions{Level: slog.LevelInfo}))

	cfg, err := config.Load()
	if err != nil {
		logger.Error("failed to load config", "error", err)
		os.Exit(1)
	}

	ctx := context.Background()

	if err := postgres.RunMigrations(ctx, cfg.DatabaseURL, migrations.FS); err != nil {
		logger.Error("failed to run migrations", "error", err)
		os.Exit(1)
	}
	logger.Info("migrations applied")

	routesFC, err := loadRoutes(*routesPath)
	if err != nil {
		logger.Error("failed to load routes geojson", "path", *routesPath, "error", err)
		os.Exit(1)
	}
	poisFC, err := loadPOIs(*poisPath)
	if err != nil {
		logger.Error("failed to load pois geojson", "path", *poisPath, "error", err)
		os.Exit(1)
	}

	pool, err := postgres.NewPool(ctx, cfg.DatabaseURL)
	if err != nil {
		logger.Error("failed to connect to postgres", "error", err)
		os.Exit(1)
	}
	defer pool.Close()

	tx, err := pool.Begin(ctx)
	if err != nil {
		logger.Error("failed to begin transaction", "error", err)
		os.Exit(1)
	}
	defer tx.Rollback(ctx)

	if err := seedRoutes(ctx, tx, routesFC); err != nil {
		logger.Error("failed to seed routes", "error", err)
		os.Exit(1)
	}
	if err := seedPOIs(ctx, tx, poisFC); err != nil {
		logger.Error("failed to seed pois", "error", err)
		os.Exit(1)
	}

	counts, err := queryCounts(ctx, tx)
	if err != nil {
		logger.Error("failed to query row counts", "error", err)
		os.Exit(1)
	}

	if err := tx.Commit(ctx); err != nil {
		logger.Error("failed to commit transaction", "error", err)
		os.Exit(1)
	}

	logger.Info("seed completed",
		"routes", counts.Routes,
		"route_variants", counts.RouteVariants,
		"stops", counts.Stops,
		"route_variant_stops", counts.RouteVariantStops,
		"points_of_interest", counts.POIs,
	)
}

func loadRoutes(path string) (routeFeatureCollection, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return routeFeatureCollection{}, err
	}
	var fc routeFeatureCollection
	if err := json.Unmarshal(raw, &fc); err != nil {
		return routeFeatureCollection{}, err
	}
	if fc.Type != "FeatureCollection" {
		return routeFeatureCollection{}, fmt.Errorf("expected FeatureCollection, got %q", fc.Type)
	}
	return fc, nil
}

func loadPOIs(path string) (poiFeatureCollection, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return poiFeatureCollection{}, err
	}
	var fc poiFeatureCollection
	if err := json.Unmarshal(raw, &fc); err != nil {
		return poiFeatureCollection{}, err
	}
	if fc.Type != "FeatureCollection" {
		return poiFeatureCollection{}, fmt.Errorf("expected FeatureCollection, got %q", fc.Type)
	}
	return fc, nil
}

func seedRoutes(ctx context.Context, tx pgx.Tx, fc routeFeatureCollection) error {
	for _, f := range fc.Features {
		p := f.Properties
		if p.RouteCode == "" || p.Direction == "" {
			return fmt.Errorf("route feature missing route_code or direction")
		}

		var routeID int64
		err := tx.QueryRow(ctx, `
			INSERT INTO routes (code, name, description, color_hex, is_active, updated_at)
			VALUES ($1, $2, $3, $4, TRUE, NOW())
			ON CONFLICT (code) DO UPDATE SET
				name = EXCLUDED.name,
				description = EXCLUDED.description,
				color_hex = EXCLUDED.color_hex,
				is_active = TRUE,
				updated_at = NOW()
			RETURNING id
		`, p.RouteCode, p.RouteName, p.Description, p.ColorHex).Scan(&routeID)
		if err != nil {
			return fmt.Errorf("upsert route %s: %w", p.RouteCode, err)
		}

		var variantID int64
		err = tx.QueryRow(ctx, `
			INSERT INTO route_variants (route_id, direction, label, geom, is_active)
			VALUES ($1, $2, $3, ST_SetSRID(ST_GeomFromGeoJSON($4), 4326), TRUE)
			ON CONFLICT (route_id, direction) DO UPDATE SET
				label = EXCLUDED.label,
				geom = EXCLUDED.geom,
				is_active = TRUE
			RETURNING id
		`, routeID, p.Direction, p.Label, string(f.Geometry)).Scan(&variantID)
		if err != nil {
			return fmt.Errorf("upsert variant %s/%s: %w", p.RouteCode, p.Direction, err)
		}

		maxSeq := 0
		for _, s := range p.Stops {
			var stopID int64
			// PostGIS ST_MakePoint takes (lng, lat).
			err := tx.QueryRow(ctx, `
				INSERT INTO stops (name, reference_note, geom)
				VALUES ($1, $2, ST_SetSRID(ST_MakePoint($3, $4), 4326))
				ON CONFLICT (name) DO UPDATE SET
					reference_note = EXCLUDED.reference_note,
					geom = EXCLUDED.geom
				RETURNING id
			`, s.Name, s.ReferenceNote, s.Coordinates[0], s.Coordinates[1]).Scan(&stopID)
			if err != nil {
				return fmt.Errorf("upsert stop %q: %w", s.Name, err)
			}

			_, err = tx.Exec(ctx, `
				INSERT INTO route_variant_stops (route_variant_id, sequence_order, stop_id)
				VALUES ($1, $2, $3)
				ON CONFLICT (route_variant_id, sequence_order) DO UPDATE SET
					stop_id = EXCLUDED.stop_id
			`, variantID, s.SequenceOrder, stopID)
			if err != nil {
				return fmt.Errorf("upsert variant stop %s/%s #%d: %w", p.RouteCode, p.Direction, s.SequenceOrder, err)
			}

			if s.SequenceOrder > maxSeq {
				maxSeq = s.SequenceOrder
			}
		}

		// Remove stale sequence entries if the seed list shrank.
		if _, err := tx.Exec(ctx, `
			DELETE FROM route_variant_stops
			WHERE route_variant_id = $1 AND sequence_order > $2
		`, variantID, maxSeq); err != nil {
			return fmt.Errorf("prune variant stops %s/%s: %w", p.RouteCode, p.Direction, err)
		}
	}
	return nil
}

func seedPOIs(ctx context.Context, tx pgx.Tx, fc poiFeatureCollection) error {
	for _, f := range fc.Features {
		if f.Geometry.Type != "Point" {
			return fmt.Errorf("poi %q expected Point geometry, got %q", f.Properties.Name, f.Geometry.Type)
		}
		_, err := tx.Exec(ctx, `
			INSERT INTO points_of_interest (name, category, geom)
			VALUES ($1, $2, ST_SetSRID(ST_MakePoint($3, $4), 4326))
			ON CONFLICT (name) DO UPDATE SET
				category = EXCLUDED.category,
				geom = EXCLUDED.geom
		`, f.Properties.Name, f.Properties.Category, f.Geometry.Coordinates[0], f.Geometry.Coordinates[1])
		if err != nil {
			return fmt.Errorf("upsert poi %q: %w", f.Properties.Name, err)
		}
	}
	return nil
}

func queryCounts(ctx context.Context, tx pgx.Tx) (rowCounts, error) {
	var c rowCounts
	if err := tx.QueryRow(ctx, `SELECT COUNT(*) FROM routes`).Scan(&c.Routes); err != nil {
		return c, err
	}
	if err := tx.QueryRow(ctx, `SELECT COUNT(*) FROM route_variants`).Scan(&c.RouteVariants); err != nil {
		return c, err
	}
	if err := tx.QueryRow(ctx, `SELECT COUNT(*) FROM stops`).Scan(&c.Stops); err != nil {
		return c, err
	}
	if err := tx.QueryRow(ctx, `SELECT COUNT(*) FROM route_variant_stops`).Scan(&c.RouteVariantStops); err != nil {
		return c, err
	}
	if err := tx.QueryRow(ctx, `SELECT COUNT(*) FROM points_of_interest`).Scan(&c.POIs); err != nil {
		return c, err
	}
	return c, nil
}
