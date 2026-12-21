<?php

namespace Tests\Feature\Services;

use App\Services\GeoJsonTransitService;
use Illuminate\Support\Facades\DB;
use InvalidArgumentException;
use Tests\TestCase;

class GeoJsonTransitServiceTest extends TestCase
{
    private GeoJsonTransitService $service;

    protected function setUp(): void
    {
        parent::setUp();
        DB::connection('pgsql')->beginTransaction();
        $this->service = app(GeoJsonTransitService::class);
    }

    protected function tearDown(): void
    {
        while (DB::connection('pgsql')->transactionLevel() > 0) {
            DB::connection('pgsql')->rollBack();
        }

        parent::tearDown();
    }

    public function test_idempotent_routes_import_and_export_round_trip(): void
    {
        $routesPath = dirname(base_path()) . '/backend/data/san_salvador_routes.geojson';
        $this->assertFileExists($routesPath);

        $rawJson = (string) file_get_contents($routesPath);
        $db = DB::connection('transit');
        $db->beginTransaction();

        try {
            $firstSummary = $this->service->importRoutes($rawJson);
            $this->assertSame([
                'routes' => 3,
                'variants' => 6,
                'stops' => 15,
                'variant_stops' => 32,
            ], $firstSummary);

            $countsAfterFirst = [
                'routes' => $db->table('routes')->count(),
                'variants' => $db->table('route_variants')->count(),
                'stops' => $db->table('stops')->count(),
                'variant_stops' => $db->table('route_variant_stops')->count(),
            ];

            // Second import must be completely idempotent (no duplicate rows).
            $secondSummary = $this->service->importRoutes($rawJson);
            $this->assertSame($firstSummary, $secondSummary);

            $countsAfterSecond = [
                'routes' => $db->table('routes')->count(),
                'variants' => $db->table('route_variants')->count(),
                'stops' => $db->table('stops')->count(),
                'variant_stops' => $db->table('route_variant_stops')->count(),
            ];
            $this->assertSame($countsAfterFirst, $countsAfterSecond);

            // Export all routes and verify exact FeatureCollection format.
            $exported = $this->service->exportRoutes();
            $this->assertSame('FeatureCollection', $exported['type']);
            $this->assertGreaterThanOrEqual(6, count($exported['features']));

            $route42Outbound = collect($exported['features'])->first(
                static fn (array $f): bool => $f['properties']['route_code'] === '42'
                    && $f['properties']['direction'] === 'outbound'
            );
            $this->assertNotNull($route42Outbound);
            $this->assertSame('Feature', $route42Outbound['type']);
            $this->assertSame('#1D4ED8', $route42Outbound['properties']['color_hex']);
            $this->assertSame('LineString', $route42Outbound['geometry']['type']);
            $this->assertCount(6, $route42Outbound['properties']['stops']);
            $this->assertSame(1, $route42Outbound['properties']['stops'][0]['sequence_order']);
            $this->assertSame('Plaza Gerardo Barrios', $route42Outbound['properties']['stops'][0]['name']);
            $this->assertEqualsWithDelta(-89.1912, $route42Outbound['properties']['stops'][0]['coordinates'][0], 0.000001);
            $this->assertEqualsWithDelta(13.6978, $route42Outbound['properties']['stops'][0]['coordinates'][1], 0.000001);

            // Export filtered by a single route ID.
            $route42Id = (int) $db->table('routes')->where('code', '42')->value('id');
            $exportedSingle = $this->service->exportRoutes($route42Id);
            $this->assertCount(2, $exportedSingle['features']);
            $this->assertSame(['42', '42'], array_column(array_column($exportedSingle['features'], 'properties'), 'route_code'));

            // Re-importing exported payload succeeds idempotently.
            $roundTripSummary = $this->service->importRoutes(json_encode($exported, JSON_THROW_ON_ERROR));
            $this->assertGreaterThanOrEqual(3, $roundTripSummary['routes']);
            $this->assertSame($countsAfterSecond, [
                'routes' => $db->table('routes')->count(),
                'variants' => $db->table('route_variants')->count(),
                'stops' => $db->table('stops')->count(),
                'variant_stops' => $db->table('route_variant_stops')->count(),
            ]);
        } finally {
            $db->rollBack();
        }
    }

    public function test_idempotent_pois_import_and_export_round_trip(): void
    {
        $poisPath = dirname(base_path()) . '/backend/data/san_salvador_pois.geojson';
        $this->assertFileExists($poisPath);

        $rawJson = (string) file_get_contents($poisPath);
        $db = DB::connection('transit');
        $db->beginTransaction();

        try {
            $firstSummary = $this->service->importPois($rawJson);
            $this->assertSame(['pois' => 10], $firstSummary);

            $countAfterFirst = $db->table('points_of_interest')->count();

            $secondSummary = $this->service->importPois($rawJson);
            $this->assertSame(['pois' => 10], $secondSummary);
            $this->assertSame($countAfterFirst, $db->table('points_of_interest')->count());

            $exported = $this->service->exportPois();
            $this->assertSame('FeatureCollection', $exported['type']);
            $this->assertGreaterThanOrEqual(10, count($exported['features']));

            $catedral = collect($exported['features'])->first(
                static fn (array $f): bool => $f['properties']['name'] === 'Catedral Metropolitana'
            );
            $this->assertNotNull($catedral);
            $this->assertSame('landmark', $catedral['properties']['category']);
            $this->assertSame('Point', $catedral['geometry']['type']);
            $this->assertEqualsWithDelta(-89.1914, $catedral['geometry']['coordinates'][0], 0.000001);
            $this->assertEqualsWithDelta(13.6982, $catedral['geometry']['coordinates'][1], 0.000001);

            // Round-trip re-import remains idempotent.
            $this->service->importPois(json_encode($exported, JSON_THROW_ON_ERROR));
            $this->assertSame($countAfterFirst, $db->table('points_of_interest')->count());
        } finally {
            $db->rollBack();
        }
    }

    public function test_import_routes_inserts_and_updates_custom_route_with_pruned_stops(): void
    {
        $db = DB::connection('transit');
        $db->beginTransaction();

        try {
            $initial = json_encode([
                'type' => 'FeatureCollection',
                'features' => [
                    [
                        'type' => 'Feature',
                        'properties' => [
                            'route_code' => 'T-777',
                            'route_name' => 'Ruta Temporal 777',
                            'description' => 'Descripción inicial',
                            'color_hex' => '#2563EB',
                            'direction' => 'outbound',
                            'label' => 'Hacia Prueba',
                            'stops' => [
                                [
                                    'sequence_order' => 1,
                                    'name' => 'Parada Temporal 777-1',
                                    'reference_note' => 'Ref 1',
                                    'coordinates' => [-89.20, 13.69],
                                ],
                                [
                                    'sequence_order' => 2,
                                    'name' => 'Parada Temporal 777-2',
                                    'reference_note' => 'Ref 2',
                                    'coordinates' => [-89.21, 13.70],
                                ],
                            ],
                        ],
                        'geometry' => [
                            'type' => 'LineString',
                            'coordinates' => [[-89.20, 13.69], [-89.21, 13.70]],
                        ],
                    ],
                ],
            ], JSON_THROW_ON_ERROR);

            $summary1 = $this->service->importRoutes($initial);
            $this->assertSame(['routes' => 1, 'variants' => 1, 'stops' => 2, 'variant_stops' => 2], $summary1);

            $updated = json_encode([
                'type' => 'FeatureCollection',
                'features' => [
                    [
                        'type' => 'Feature',
                        'properties' => [
                            'route_code' => 'T-777',
                            'route_name' => 'Ruta Temporal 777 Actualizada',
                            'description' => 'Descripción nueva',
                            'color_hex' => '#16A34A',
                            'direction' => 'outbound',
                            'label' => 'Hacia Prueba v2',
                            'stops' => [
                                [
                                    'sequence_order' => 1,
                                    'name' => 'Parada Temporal 777-1',
                                    'reference_note' => 'Ref 1 actualizada',
                                    'coordinates' => [-89.201, 13.691],
                                ],
                            ],
                        ],
                        'geometry' => [
                            'type' => 'LineString',
                            'coordinates' => [[-89.201, 13.691], [-89.215, 13.705]],
                        ],
                    ],
                ],
            ], JSON_THROW_ON_ERROR);

            $summary2 = $this->service->importRoutes($updated);
            $this->assertSame(['routes' => 1, 'variants' => 1, 'stops' => 1, 'variant_stops' => 1], $summary2);

            $route = $db->table('routes')->where('code', 'T-777')->first();
            $this->assertNotNull($route);
            $this->assertSame('Ruta Temporal 777 Actualizada', $route->name);
            $this->assertSame('#16A34A', trim((string) $route->color_hex));

            $exported = $this->service->exportRoutes((int) $route->id);
            $this->assertCount(1, $exported['features']);
            $this->assertCount(1, $exported['features'][0]['properties']['stops']);
            $this->assertSame('Ref 1 actualizada', $exported['features'][0]['properties']['stops'][0]['reference_note']);
        } finally {
            $db->rollBack();
        }
    }

    public function test_import_routes_rejects_invalid_feature_collection(): void
    {
        $this->expectException(InvalidArgumentException::class);
        $this->service->importRoutes('{"type":"Feature","properties":{}}');
    }

    public function test_import_pois_rejects_non_point_geometry(): void
    {
        $invalid = json_encode([
            'type' => 'FeatureCollection',
            'features' => [
                [
                    'type' => 'Feature',
                    'properties' => ['name' => 'Bad POI', 'category' => 'plaza'],
                    'geometry' => [
                        'type' => 'LineString',
                        'coordinates' => [[-89.19, 13.69], [-89.20, 13.70]],
                    ],
                ],
            ],
        ], JSON_THROW_ON_ERROR);

        $this->expectException(InvalidArgumentException::class);
        $this->service->importPois($invalid);
    }
}
