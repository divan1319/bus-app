-- +goose Up
CREATE TABLE IF NOT EXISTS routes (
    id BIGSERIAL PRIMARY KEY,
    code VARCHAR(32) NOT NULL UNIQUE,
    name VARCHAR(255) NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    color_hex CHAR(7) NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS route_variants (
    id BIGSERIAL PRIMARY KEY,
    route_id BIGINT NOT NULL REFERENCES routes(id) ON DELETE CASCADE,
    direction VARCHAR(16) NOT NULL CHECK (direction IN ('outbound', 'inbound', 'loop')),
    label VARCHAR(255) NOT NULL,
    geom GEOMETRY(LineString, 4326) NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    UNIQUE (route_id, direction)
);

CREATE TABLE IF NOT EXISTS stops (
    id BIGSERIAL PRIMARY KEY,
    name VARCHAR(255) NOT NULL UNIQUE,
    reference_note VARCHAR(500) NOT NULL DEFAULT '',
    geom GEOMETRY(Point, 4326) NOT NULL
);

CREATE TABLE IF NOT EXISTS route_variant_stops (
    route_variant_id BIGINT NOT NULL REFERENCES route_variants(id) ON DELETE CASCADE,
    sequence_order INT NOT NULL CHECK (sequence_order > 0),
    stop_id BIGINT NOT NULL REFERENCES stops(id) ON DELETE CASCADE,
    PRIMARY KEY (route_variant_id, sequence_order)
);

CREATE TABLE IF NOT EXISTS points_of_interest (
    id BIGSERIAL PRIMARY KEY,
    name VARCHAR(255) NOT NULL UNIQUE,
    category VARCHAR(64) NOT NULL,
    geom GEOMETRY(Point, 4326) NOT NULL
);

-- Spatial indexes using geography for accurate distance calculations in meters.
CREATE INDEX IF NOT EXISTS idx_route_variants_geom_geog
    ON route_variants USING GIST ((geom::geography));

CREATE INDEX IF NOT EXISTS idx_stops_geom_geog
    ON stops USING GIST ((geom::geography));

CREATE INDEX IF NOT EXISTS idx_points_of_interest_geom_geog
    ON points_of_interest USING GIST ((geom::geography));

-- Geometry index to speed up linear referencing / geometry ops.
CREATE INDEX IF NOT EXISTS idx_route_variants_geom
    ON route_variants USING GIST (geom);

-- Trigram indexes for partial text search without an external geocoder.
CREATE INDEX IF NOT EXISTS idx_stops_name_trgm
    ON stops USING GIN (name gin_trgm_ops);

CREATE INDEX IF NOT EXISTS idx_points_of_interest_name_trgm
    ON points_of_interest USING GIN (name gin_trgm_ops);

-- Lookup index for reverse joins from stops to variants.
CREATE INDEX IF NOT EXISTS idx_route_variant_stops_stop_id
    ON route_variant_stops (stop_id);

-- +goose Down
DROP TABLE IF EXISTS points_of_interest;
DROP TABLE IF EXISTS route_variant_stops;
DROP TABLE IF EXISTS stops;
DROP TABLE IF EXISTS route_variants;
DROP TABLE IF EXISTS routes;
