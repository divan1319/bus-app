<?php

namespace App\Services;

use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Throwable;

class DataQualityService
{
    /**
     * Run read-only PostGIS diagnostics against the transit (public) schema.
     *
     * @return array{
     *     routes_without_variants: list<array{id: int, code: string, name: string, color_hex: string}>,
     *     variants_without_stops: list<array{id: int, route_id: int, route_code: string, route_name: string, direction: string, label: string, color_hex: string}>,
     *     short_or_sparse_variants: list<array{id: int, route_id: int, route_code: string, route_name: string, direction: string, label: string, color_hex: string, point_count: int, length_meters: float}>,
     *     orphan_stops: list<array{id: int, name: string, reference_note: string}>,
     *     misaligned_stops: list<array{variant_id: int, route_code: string, direction: string, variant_label: string, stop_id: int, stop_name: string, sequence_order: int, distance_meters: float}>,
     *     summary: array{
     *         routes_without_variants: int,
     *         variants_without_stops: int,
     *         short_or_sparse_variants: int,
     *         orphan_stops: int,
     *         misaligned_stops: int,
     *         total_issues: int,
     *         status: string
     *     }
     * }
     */
    public function analyze(): array
    {
        $db = DB::connection('transit');

        $routesWithoutVariants = array_map(
            static fn (object $row): array => [
                'id' => (int) $row->id,
                'code' => (string) $row->code,
                'name' => (string) $row->name,
                'color_hex' => trim((string) $row->color_hex),
            ],
            $db->select(<<<'SQL'
                SELECT r.id, r.code, r.name, TRIM(r.color_hex) AS color_hex
                FROM routes r
                WHERE r.is_active = TRUE
                  AND NOT EXISTS (
                      SELECT 1
                      FROM route_variants rv
                      WHERE rv.route_id = r.id
                        AND rv.is_active = TRUE
                  )
                ORDER BY r.code ASC, r.id ASC
            SQL),
        );

        $variantsWithoutStops = array_map(
            static fn (object $row): array => [
                'id' => (int) $row->id,
                'route_id' => (int) $row->route_id,
                'route_code' => (string) $row->route_code,
                'route_name' => (string) $row->route_name,
                'direction' => (string) $row->direction,
                'label' => (string) $row->label,
                'color_hex' => trim((string) $row->color_hex),
            ],
            $db->select(<<<'SQL'
                SELECT
                    rv.id,
                    rv.route_id,
                    r.code AS route_code,
                    r.name AS route_name,
                    rv.direction,
                    rv.label,
                    TRIM(r.color_hex) AS color_hex
                FROM route_variants rv
                INNER JOIN routes r ON r.id = rv.route_id
                WHERE rv.is_active = TRUE
                  AND NOT EXISTS (
                      SELECT 1
                      FROM route_variant_stops rvs
                      WHERE rvs.route_variant_id = rv.id
                  )
                ORDER BY r.code ASC, rv.direction ASC, rv.id ASC
            SQL),
        );

        $shortOrSparseVariants = array_map(
            static fn (object $row): array => [
                'id' => (int) $row->id,
                'route_id' => (int) $row->route_id,
                'route_code' => (string) $row->route_code,
                'route_name' => (string) $row->route_name,
                'direction' => (string) $row->direction,
                'label' => (string) $row->label,
                'color_hex' => trim((string) $row->color_hex),
                'point_count' => (int) $row->point_count,
                'length_meters' => round((float) $row->length_meters, 1),
            ],
            $db->select(<<<'SQL'
                SELECT
                    rv.id,
                    rv.route_id,
                    r.code AS route_code,
                    r.name AS route_name,
                    rv.direction,
                    rv.label,
                    TRIM(r.color_hex) AS color_hex,
                    ST_NPoints(rv.geom) AS point_count,
                    ST_Length(rv.geom::geography) AS length_meters
                FROM route_variants rv
                INNER JOIN routes r ON r.id = rv.route_id
                WHERE rv.is_active = TRUE
                  AND (
                      ST_NPoints(rv.geom) < 3
                      OR ST_Length(rv.geom::geography) < 200
                  )
                ORDER BY r.code ASC, rv.direction ASC, rv.id ASC
            SQL),
        );

        $orphanStops = array_map(
            static fn (object $row): array => [
                'id' => (int) $row->id,
                'name' => (string) $row->name,
                'reference_note' => (string) $row->reference_note,
            ],
            $db->select(<<<'SQL'
                SELECT s.id, s.name, s.reference_note
                FROM stops s
                WHERE NOT EXISTS (
                    SELECT 1
                    FROM route_variant_stops rvs
                    WHERE rvs.stop_id = s.id
                )
                ORDER BY s.name ASC, s.id ASC
            SQL),
        );

        $misalignedStops = array_map(
            static fn (object $row): array => [
                'variant_id' => (int) $row->variant_id,
                'route_code' => (string) $row->route_code,
                'direction' => (string) $row->direction,
                'variant_label' => (string) $row->variant_label,
                'stop_id' => (int) $row->stop_id,
                'stop_name' => (string) $row->stop_name,
                'sequence_order' => (int) $row->sequence_order,
                'distance_meters' => round((float) $row->distance_meters, 1),
            ],
            $db->select(<<<'SQL'
                SELECT
                    rv.id AS variant_id,
                    r.code AS route_code,
                    rv.direction,
                    rv.label AS variant_label,
                    s.id AS stop_id,
                    s.name AS stop_name,
                    rvs.sequence_order,
                    ST_Distance(rv.geom::geography, s.geom::geography) AS distance_meters
                FROM route_variant_stops rvs
                INNER JOIN route_variants rv ON rv.id = rvs.route_variant_id
                INNER JOIN routes r ON r.id = rv.route_id
                INNER JOIN stops s ON s.id = rvs.stop_id
                WHERE ST_Distance(rv.geom::geography, s.geom::geography) > 100
                ORDER BY distance_meters DESC, r.code ASC, s.name ASC
            SQL),
        );

        $counts = [
            'routes_without_variants' => count($routesWithoutVariants),
            'variants_without_stops' => count($variantsWithoutStops),
            'short_or_sparse_variants' => count($shortOrSparseVariants),
            'orphan_stops' => count($orphanStops),
            'misaligned_stops' => count($misalignedStops),
        ];

        $totalIssues = array_sum($counts);

        return [
            'routes_without_variants' => $routesWithoutVariants,
            'variants_without_stops' => $variantsWithoutStops,
            'short_or_sparse_variants' => $shortOrSparseVariants,
            'orphan_stops' => $orphanStops,
            'misaligned_stops' => $misalignedStops,
            'summary' => [
                ...$counts,
                'total_issues' => $totalIssues,
                'status' => $totalIssues === 0 ? 'ok' : 'warnings',
            ],
        ];
    }

    /**
     * Test directional route search live against the Go API.
     *
     * @return array{
     *     available: bool,
     *     error: ?string,
     *     results: list<array<string, mixed>>,
     *     transfers: list<array<string, mixed>>
     * }
     */
    public function testRouteSearch(
        float $origLat,
        float $origLng,
        float $destLat,
        float $destLng,
        int $radiusMeters = 600,
    ): array {
        $baseUrl = rtrim((string) config('transit.go_api_url', 'http://127.0.0.1:8080'), '/');

        try {
            $response = Http::timeout(3)
                ->acceptJson()
                ->get("{$baseUrl}/api/v1/search/routes", [
                    'origLat' => $origLat,
                    'origLng' => $origLng,
                    'destLat' => $destLat,
                    'destLng' => $destLng,
                    'radiusMeters' => max(100, min(5000, $radiusMeters)),
                    'includeTransfers' => 'true',
                ]);

            if (! $response->successful()) {
                $bodyError = $response->json('error.message') ?? $response->json('error');

                return [
                    'available' => false,
                    'error' => is_string($bodyError) && $bodyError !== ''
                        ? $bodyError
                        : sprintf('La API Go respondió con estado HTTP %d.', $response->status()),
                    'results' => [],
                    'transfers' => [],
                ];
            }

            $payload = $response->json();

            if (! is_array($payload)) {
                return [
                    'available' => false,
                    'error' => 'Respuesta JSON inválida desde la API Go.',
                    'results' => [],
                    'transfers' => [],
                ];
            }

            $results = is_array($payload['results'] ?? null) ? array_values($payload['results']) : [];
            $transfers = is_array($payload['transfers'] ?? null) ? array_values($payload['transfers']) : [];

            return [
                'available' => true,
                'error' => null,
                'results' => $results,
                'transfers' => $transfers,
            ];
        } catch (Throwable $e) {
            return [
                'available' => false,
                'error' => 'No se pudo conectar con la API Go: ' . $e->getMessage(),
                'results' => [],
                'transfers' => [],
            ];
        }
    }
}
