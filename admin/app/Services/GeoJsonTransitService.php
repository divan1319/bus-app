<?php

namespace App\Services;

use App\Models\RouteVariant;
use Illuminate\Support\Facades\DB;
use InvalidArgumentException;
use JsonException;

class GeoJsonTransitService
{
    public function __construct(
        private readonly PostgisGeometryService $geometry,
        private readonly ?AuditLogger $auditLogger = null,
    ) {}

    /**
     * Idempotently import routes, variants, stops, and variant stop sequences from a GeoJSON FeatureCollection
     * matching backend/data/san_salvador_routes.geojson.
     *
     * @return array{routes: int, variants: int, stops: int, variant_stops: int}
     */
    public function importRoutes(string $json): array
    {
        $collection = $this->decodeFeatureCollection($json, 'rutas');

        $summary = DB::connection('transit')->transaction(function () use ($collection): array {
            $db = DB::connection('transit');

            $routeIds = [];
            $variantIds = [];
            $stopIds = [];
            $variantStopsCount = 0;

            foreach ($collection['features'] as $index => $feature) {
                $featureNumber = $index + 1;

                if (! is_array($feature) || ($feature['type'] ?? null) !== 'Feature') {
                    throw new InvalidArgumentException("El elemento #{$featureNumber} no es un GeoJSON Feature válido.");
                }

                $props = $feature['properties'] ?? null;

                if (! is_array($props)) {
                    throw new InvalidArgumentException("El Feature #{$featureNumber} no contiene el objeto properties.");
                }

                $routeCode = trim((string) ($props['route_code'] ?? ''));
                $routeName = trim((string) ($props['route_name'] ?? ''));
                $description = (string) ($props['description'] ?? '');
                $colorHex = strtoupper(trim((string) ($props['color_hex'] ?? '')));
                $direction = trim((string) ($props['direction'] ?? ''));
                $label = trim((string) ($props['label'] ?? ''));

                if ($routeCode === '' || mb_strlen($routeCode) > 32) {
                    throw new InvalidArgumentException("El Feature #{$featureNumber} tiene un route_code inválido.");
                }

                if ($routeName === '') {
                    throw new InvalidArgumentException("El Feature #{$featureNumber} ({$routeCode}) requiere route_name.");
                }

                if (! preg_match('/^#[0-9A-F]{6}$/', $colorHex)) {
                    throw new InvalidArgumentException("El Feature #{$featureNumber} ({$routeCode}) tiene un color_hex inválido (se esperaba #RRGGBB).");
                }

                if (! in_array($direction, RouteVariant::DIRECTIONS, true)) {
                    throw new InvalidArgumentException("El Feature #{$featureNumber} ({$routeCode}) tiene una dirección inválida [{$direction}].");
                }

                if ($label === '') {
                    throw new InvalidArgumentException("El Feature #{$featureNumber} ({$routeCode}/{$direction}) requiere label.");
                }

                if (! isset($feature['geometry']) || ! is_array($feature['geometry'])) {
                    throw new InvalidArgumentException("El Feature #{$featureNumber} ({$routeCode}/{$direction}) requiere geometry LineString.");
                }

                $variantEwkb = $this->geometry->lineStringGeoJsonToEwkb($feature['geometry']);

                $routeRow = $db->selectOne(
                    <<<'SQL'
                    INSERT INTO routes (code, name, description, color_hex, is_active, created_at, updated_at)
                    VALUES (?, ?, ?, ?, TRUE, NOW(), NOW())
                    ON CONFLICT (code) DO UPDATE SET
                        name = EXCLUDED.name,
                        description = EXCLUDED.description,
                        color_hex = EXCLUDED.color_hex,
                        is_active = TRUE,
                        updated_at = NOW()
                    RETURNING id
                    SQL,
                    [$routeCode, $routeName, $description, $colorHex]
                );

                $routeId = (int) $routeRow->id;
                $routeIds[$routeId] = true;

                $variantRow = $db->selectOne(
                    <<<'SQL'
                    INSERT INTO route_variants (route_id, direction, label, geom, is_active)
                    VALUES (?, ?, ?, ?::geometry, TRUE)
                    ON CONFLICT (route_id, direction) DO UPDATE SET
                        label = EXCLUDED.label,
                        geom = EXCLUDED.geom,
                        is_active = TRUE
                    RETURNING id
                    SQL,
                    [$routeId, $direction, $label, $variantEwkb]
                );

                $variantId = (int) $variantRow->id;
                $variantIds[$variantId] = true;

                $stops = $props['stops'] ?? [];

                if (! is_array($stops)) {
                    throw new InvalidArgumentException("El campo stops del Feature #{$featureNumber} ({$routeCode}/{$direction}) debe ser una lista.");
                }

                $assignments = [];
                $seenSequences = [];

                foreach ($stops as $stopIndex => $stopSpec) {
                    $stopPosition = $stopIndex + 1;

                    if (! is_array($stopSpec)) {
                        throw new InvalidArgumentException("La parada #{$stopPosition} del Feature #{$featureNumber} no es válida.");
                    }

                    $stopName = trim((string) ($stopSpec['name'] ?? ''));
                    $referenceNote = (string) ($stopSpec['reference_note'] ?? '');
                    $sequenceOrder = $stopSpec['sequence_order'] ?? null;
                    $coords = $stopSpec['coordinates'] ?? null;

                    if ($stopName === '') {
                        throw new InvalidArgumentException("La parada #{$stopPosition} del Feature #{$featureNumber} requiere name.");
                    }

                    if (! is_int($sequenceOrder) && ! (is_numeric($sequenceOrder) && (string) (int) $sequenceOrder === trim((string) $sequenceOrder))) {
                        throw new InvalidArgumentException("La parada \"{$stopName}\" requiere un sequence_order entero mayor que 0.");
                    }

                    $sequenceOrder = (int) $sequenceOrder;

                    if ($sequenceOrder <= 0) {
                        throw new InvalidArgumentException("La parada \"{$stopName}\" debe tener sequence_order > 0.");
                    }

                    if (isset($seenSequences[$sequenceOrder])) {
                        throw new InvalidArgumentException("El sequence_order {$sequenceOrder} está duplicado en {$routeCode}/{$direction}.");
                    }

                    $seenSequences[$sequenceOrder] = true;

                    if (! is_array($coords) || count($coords) < 2) {
                        throw new InvalidArgumentException("La parada \"{$stopName}\" requiere coordinates [lng, lat].");
                    }

                    $point = $this->geometry->normalizePointGeoJson([
                        'type' => 'Point',
                        'coordinates' => $coords,
                    ]);

                    $stopEwkb = $this->geometry->pointToEwkb($point['lat'], $point['lng']);

                    $stopRow = $db->selectOne(
                        <<<'SQL'
                        INSERT INTO stops (name, reference_note, geom)
                        VALUES (?, ?, ?::geometry)
                        ON CONFLICT (name) DO UPDATE SET
                            reference_note = EXCLUDED.reference_note,
                            geom = EXCLUDED.geom
                        RETURNING id
                        SQL,
                        [$stopName, $referenceNote, $stopEwkb]
                    );

                    $stopId = (int) $stopRow->id;
                    $stopIds[$stopId] = true;

                    $assignments[] = [
                        'route_variant_id' => $variantId,
                        'sequence_order' => $sequenceOrder,
                        'stop_id' => $stopId,
                    ];
                }

                usort(
                    $assignments,
                    static fn (array $a, array $b): int => $a['sequence_order'] <=> $b['sequence_order']
                );

                $db->table('route_variant_stops')
                    ->where('route_variant_id', $variantId)
                    ->delete();

                if ($assignments !== []) {
                    $db->table('route_variant_stops')->insert($assignments);
                    $variantStopsCount += count($assignments);
                }
            }

            return [
                'routes' => count($routeIds),
                'variants' => count($variantIds),
                'stops' => count($stopIds),
                'variant_stops' => $variantStopsCount,
            ];
        });

        ($this->auditLogger ?? app(AuditLogger::class))->record(
            action: 'geojson_imported',
            entityType: 'geojson',
            entityId: 'routes',
            entityLabel: 'Importación GeoJSON de rutas',
            changes: $summary,
        );

        return $summary;
    }

    /**
     * Idempotently import POIs from a GeoJSON FeatureCollection matching backend/data/san_salvador_pois.geojson.
     *
     * @return array{pois: int}
     */
    public function importPois(string $json): array
    {
        $collection = $this->decodeFeatureCollection($json, 'puntos de interés');

        $summary = DB::connection('transit')->transaction(function () use ($collection): array {
            $db = DB::connection('transit');
            $poiIds = [];

            foreach ($collection['features'] as $index => $feature) {
                $featureNumber = $index + 1;

                if (! is_array($feature) || ($feature['type'] ?? null) !== 'Feature') {
                    throw new InvalidArgumentException("El elemento #{$featureNumber} no es un GeoJSON Feature válido.");
                }

                $props = $feature['properties'] ?? null;

                if (! is_array($props)) {
                    throw new InvalidArgumentException("El POI #{$featureNumber} no contiene el objeto properties.");
                }

                $name = trim((string) ($props['name'] ?? ''));
                $category = trim((string) ($props['category'] ?? ''));

                if ($name === '') {
                    throw new InvalidArgumentException("El POI #{$featureNumber} requiere name.");
                }

                if ($category === '' || mb_strlen($category) > 64) {
                    throw new InvalidArgumentException("El POI \"{$name}\" requiere una categoría válida.");
                }

                if (! isset($feature['geometry']) || ! is_array($feature['geometry'])) {
                    throw new InvalidArgumentException("El POI \"{$name}\" requiere geometry Point.");
                }

                $point = $this->geometry->normalizePointGeoJson($feature['geometry']);
                $ewkb = $this->geometry->pointToEwkb($point['lat'], $point['lng']);

                $row = $db->selectOne(
                    <<<'SQL'
                    INSERT INTO points_of_interest (name, category, geom)
                    VALUES (?, ?, ?::geometry)
                    ON CONFLICT (name) DO UPDATE SET
                        category = EXCLUDED.category,
                        geom = EXCLUDED.geom
                    RETURNING id
                    SQL,
                    [$name, $category, $ewkb]
                );

                $poiIds[(int) $row->id] = true;
            }

            return [
                'pois' => count($poiIds),
            ];
        });

        ($this->auditLogger ?? app(AuditLogger::class))->record(
            action: 'geojson_imported',
            entityType: 'geojson',
            entityId: 'pois',
            entityLabel: 'Importación GeoJSON de puntos de interés',
            changes: $summary,
        );

        return $summary;
    }

    /**
     * Export routes, variants, and ordered stops in the exact FeatureCollection format of san_salvador_routes.geojson.
     *
     * @return array{type: string, features: list<array<string, mixed>>}
     */
    public function exportRoutes(?int $routeId = null): array
    {
        $db = DB::connection('transit');

        $sql = <<<'SQL'
            SELECT
                rv.id AS variant_id,
                r.code AS route_code,
                r.name AS route_name,
                r.description AS description,
                TRIM(r.color_hex) AS color_hex,
                rv.direction AS direction,
                rv.label AS label,
                ST_AsGeoJSON(rv.geom) AS geom_geojson
            FROM route_variants rv
            INNER JOIN routes r ON r.id = rv.route_id
        SQL;

        $bindings = [];

        if ($routeId !== null) {
            $sql .= ' WHERE r.id = ?';
            $bindings[] = $routeId;
        }

        $sql .= <<<'SQL'
            ORDER BY
                r.id ASC,
                CASE rv.direction
                    WHEN 'outbound' THEN 1
                    WHEN 'inbound' THEN 2
                    ELSE 3
                END ASC,
                rv.id ASC
        SQL;

        $variants = $db->select($sql, $bindings);

        if ($variants === []) {
            return [
                'type' => 'FeatureCollection',
                'features' => [],
            ];
        }

        $variantIds = array_map(static fn (object $row): int => (int) $row->variant_id, $variants);
        $placeholders = implode(', ', array_fill(0, count($variantIds), '?'));

        $stopRows = $db->select(
            <<<SQL
            SELECT
                rvs.route_variant_id,
                rvs.sequence_order,
                s.name,
                s.reference_note,
                ST_X(s.geom) AS lng,
                ST_Y(s.geom) AS lat
            FROM route_variant_stops rvs
            INNER JOIN stops s ON s.id = rvs.stop_id
            WHERE rvs.route_variant_id IN ({$placeholders})
            ORDER BY rvs.route_variant_id ASC, rvs.sequence_order ASC
            SQL,
            $variantIds
        );

        $stopsByVariant = [];

        foreach ($stopRows as $stopRow) {
            $vid = (int) $stopRow->route_variant_id;
            $stopsByVariant[$vid][] = [
                'sequence_order' => (int) $stopRow->sequence_order,
                'name' => (string) $stopRow->name,
                'reference_note' => (string) $stopRow->reference_note,
                'coordinates' => [(float) $stopRow->lng, (float) $stopRow->lat],
            ];
        }

        $features = [];

        foreach ($variants as $variant) {
            $vid = (int) $variant->variant_id;
            $geometry = json_decode((string) $variant->geom_geojson, true, 512, JSON_THROW_ON_ERROR);

            $features[] = [
                'type' => 'Feature',
                'properties' => [
                    'route_code' => (string) $variant->route_code,
                    'route_name' => (string) $variant->route_name,
                    'description' => (string) $variant->description,
                    'color_hex' => trim((string) $variant->color_hex),
                    'direction' => (string) $variant->direction,
                    'label' => (string) $variant->label,
                    'stops' => $stopsByVariant[$vid] ?? [],
                ],
                'geometry' => $geometry,
            ];
        }

        return [
            'type' => 'FeatureCollection',
            'features' => $features,
        ];
    }

    /**
     * Export POIs in the exact FeatureCollection format of san_salvador_pois.geojson.
     *
     * @return array{type: string, features: list<array<string, mixed>>}
     */
    public function exportPois(): array
    {
        $rows = DB::connection('transit')->select(
            <<<'SQL'
            SELECT
                name,
                category,
                ST_X(geom) AS lng,
                ST_Y(geom) AS lat
            FROM points_of_interest
            ORDER BY id ASC
            SQL
        );

        $features = [];

        foreach ($rows as $row) {
            $features[] = [
                'type' => 'Feature',
                'properties' => [
                    'name' => (string) $row->name,
                    'category' => (string) $row->category,
                ],
                'geometry' => [
                    'type' => 'Point',
                    'coordinates' => [(float) $row->lng, (float) $row->lat],
                ],
            ];
        }

        return [
            'type' => 'FeatureCollection',
            'features' => $features,
        ];
    }

    /**
     * @return array{type: string, features: array<int, mixed>}
     */
    private function decodeFeatureCollection(string $json, string $context): array
    {
        $trimmed = trim($json);

        if ($trimmed === '') {
            throw new InvalidArgumentException("El archivo GeoJSON de {$context} está vacío.");
        }

        try {
            $decoded = json_decode($trimmed, true, 512, JSON_THROW_ON_ERROR);
        } catch (JsonException $e) {
            throw new InvalidArgumentException("El archivo GeoJSON de {$context} no es un JSON válido.", 0, $e);
        }

        if (! is_array($decoded) || ($decoded['type'] ?? null) !== 'FeatureCollection') {
            throw new InvalidArgumentException("El GeoJSON de {$context} debe tener type \"FeatureCollection\".");
        }

        if (! isset($decoded['features']) || ! is_array($decoded['features'])) {
            throw new InvalidArgumentException("El GeoJSON de {$context} debe contener un arreglo features.");
        }

        return $decoded;
    }
}
