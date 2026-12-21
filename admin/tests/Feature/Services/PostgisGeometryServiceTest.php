<?php

namespace Tests\Feature\Services;

use App\Models\PointOfInterest;
use App\Models\Route;
use App\Models\RouteVariant;
use App\Models\Stop;
use App\Services\PostgisGeometryService;
use Illuminate\Support\Facades\DB;
use InvalidArgumentException;
use Tests\TestCase;

class PostgisGeometryServiceTest extends TestCase
{
    private PostgisGeometryService $service;

    protected function setUp(): void
    {
        parent::setUp();
        DB::connection('pgsql')->beginTransaction();
        $this->service = app(PostgisGeometryService::class);
    }

    protected function tearDown(): void
    {
        while (DB::connection('pgsql')->transactionLevel() > 0) {
            DB::connection('pgsql')->rollBack();
        }

        parent::tearDown();
    }

    public function test_point_to_ewkb_preserves_srid_4326_and_lng_lat_order(): void
    {
        $ewkb = $this->service->pointToEwkb(13.6978, -89.1912);

        $row = DB::connection('transit')->selectOne(
            'SELECT ST_SRID(?::geometry) AS srid, ST_Y(?::geometry) AS lat, ST_X(?::geometry) AS lng, ST_GeometryType(?::geometry) AS geom_type',
            [$ewkb, $ewkb, $ewkb, $ewkb]
        );

        $this->assertSame(4326, (int) $row->srid);
        $this->assertSame('ST_Point', $row->geom_type);
        $this->assertEqualsWithDelta(13.6978, (float) $row->lat, 0.000001);
        $this->assertEqualsWithDelta(-89.1912, (float) $row->lng, 0.000001);
    }

    public function test_point_to_ewkb_rejects_out_of_bounds_coordinates(): void
    {
        $this->expectException(InvalidArgumentException::class);
        $this->service->pointToEwkb(95.0, -89.2);
    }

    public function test_point_to_ewkb_rejects_invalid_longitude(): void
    {
        $this->expectException(InvalidArgumentException::class);
        $this->service->pointToEwkb(13.7, -181.5);
    }

    public function test_normalize_point_geojson_supports_string_array_and_feature(): void
    {
        $fromJson = $this->service->normalizePointGeoJson('{"type":"Point","coordinates":[-89.2244,13.7013]}');
        $this->assertSame(['lat' => 13.7013, 'lng' => -89.2244], $fromJson);

        $fromArray = $this->service->normalizePointGeoJson([
            'type' => 'Point',
            'coordinates' => [-89.1912, 13.6978],
        ]);
        $this->assertSame(['lat' => 13.6978, 'lng' => -89.1912], $fromArray);

        $fromFeature = $this->service->normalizePointGeoJson([
            'type' => 'Feature',
            'properties' => ['name' => 'Plaza'],
            'geometry' => [
                'type' => 'Point',
                'coordinates' => [-89.2082, 13.6972],
            ],
        ]);
        $this->assertSame(['lat' => 13.6972, 'lng' => -89.2082], $fromFeature);
    }

    public function test_normalize_point_geojson_rejects_non_point_geometry(): void
    {
        $this->expectException(InvalidArgumentException::class);
        $this->service->normalizePointGeoJson([
            'type' => 'LineString',
            'coordinates' => [[-89.19, 13.69], [-89.20, 13.70]],
        ]);
    }

    public function test_linestring_geojson_to_ewkb_and_extract_coordinates(): void
    {
        $geoJson = [
            'type' => 'LineString',
            'coordinates' => [
                [-89.1912, 13.6978],
                [-89.2082, 13.6978],
                [-89.2244, 13.7013],
            ],
        ];

        $normalized = $this->service->normalizeLineStringGeoJson($geoJson);
        $coords = $this->service->extractLineStringCoordinates($normalized);

        $this->assertSame([
            [-89.1912, 13.6978],
            [-89.2082, 13.6978],
            [-89.2244, 13.7013],
        ], $coords);

        $ewkb = $this->service->lineStringGeoJsonToEwkb($normalized);
        $row = DB::connection('transit')->selectOne(
            'SELECT ST_SRID(?::geometry) AS srid, ST_GeometryType(?::geometry) AS geom_type, ST_NPoints(?::geometry) AS npoints, ST_Length((?::geometry)::geography) AS meters',
            [$ewkb, $ewkb, $ewkb, $ewkb]
        );

        $this->assertSame(4326, (int) $row->srid);
        $this->assertSame('ST_LineString', $row->geom_type);
        $this->assertSame(3, (int) $row->npoints);
        $this->assertGreaterThan(3000.0, (float) $row->meters);
    }

    public function test_normalize_linestring_rejects_single_point(): void
    {
        $this->expectException(InvalidArgumentException::class);
        $this->service->normalizeLineStringGeoJson([
            'type' => 'LineString',
            'coordinates' => [[-89.1912, 13.6978]],
        ]);
    }

    public function test_models_postgis_scopes_and_helpers_inside_rolled_back_transaction(): void
    {
        $db = DB::connection('transit');
        $db->beginTransaction();

        try {
            $route = Route::query()->create([
                'code' => 'T-999',
                'name' => 'Ruta Temporal PostGIS',
                'description' => null,
                'color_hex' => '#1d4ed8',
                'is_active' => true,
            ]);

            $this->assertSame('', $route->description);
            $this->assertSame('#1D4ED8', $route->color_hex);

            $variant = RouteVariant::query()->create([
                'route_id' => $route->id,
                'direction' => 'loop',
                'label' => 'Circuito Prueba',
                'geom' => $this->service->lineStringGeoJsonToEwkb([
                    'type' => 'LineString',
                    'coordinates' => [[-89.1912, 13.6978], [-89.2054, 13.6992]],
                ]),
                'is_active' => true,
            ]);

            $loadedVariant = RouteVariant::query()->withGeoJson()->findOrFail($variant->id);
            $this->assertSame(2, (int) $loadedVariant->point_count);
            $this->assertGreaterThan(1000.0, (float) $loadedVariant->length_meters);
            $this->assertNotNull($loadedVariant->getGeoJsonString());
            $this->assertArrayNotHasKey('geom', $loadedVariant->toArray());

            $bareVariant = RouteVariant::query()->findOrFail($variant->id);
            $this->assertSame($loadedVariant->getGeoJsonString(), $bareVariant->getGeoJsonString());

            $stop = Stop::query()->create([
                'name' => 'Parada Temporal Prueba',
                'reference_note' => null,
                'geom' => $this->service->pointToEwkb(13.6978, -89.1912),
            ]);

            $loadedStop = Stop::query()->withCoordinates()->findOrFail($stop->id);
            $this->assertEqualsWithDelta(13.6978, (float) $loadedStop->lat, 0.000001);
            $this->assertEqualsWithDelta(-89.1912, (float) $loadedStop->lng, 0.000001);
            $this->assertSame('', $loadedStop->reference_note);
            $this->assertArrayNotHasKey('geom', $loadedStop->toArray());

            $bareStop = Stop::query()->findOrFail($stop->id);
            $stopCoords = $bareStop->getCoordinates();
            $this->assertEqualsWithDelta(13.6978, $stopCoords['lat'], 0.000001);
            $this->assertEqualsWithDelta(-89.1912, $stopCoords['lng'], 0.000001);

            $poi = PointOfInterest::query()->create([
                'name' => 'POI Temporal Prueba',
                'category' => 'plaza',
                'geom' => $this->service->pointToEwkb(13.7013, -89.2244),
            ]);

            $loadedPoi = PointOfInterest::query()->withCoordinates()->findOrFail($poi->id);
            $this->assertEqualsWithDelta(13.7013, (float) $loadedPoi->lat, 0.000001);
            $this->assertEqualsWithDelta(-89.2244, (float) $loadedPoi->lng, 0.000001);
            $this->assertArrayNotHasKey('geom', $loadedPoi->toArray());
        } finally {
            $db->rollBack();
        }
    }
}
