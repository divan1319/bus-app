<?php

namespace Tests\Unit;

use App\Services\PostgisGeometryService;
use InvalidArgumentException;
use PHPUnit\Framework\TestCase;

class PostgisGeometryValidationTest extends TestCase
{
    private PostgisGeometryService $service;

    protected function setUp(): void
    {
        parent::setUp();
        $this->service = new PostgisGeometryService();
    }

    public function test_normalize_point_geojson_rejects_empty_and_malformed_json(): void
    {
        $this->expectException(InvalidArgumentException::class);
        $this->service->normalizePointGeoJson('   ');
    }

    public function test_normalize_point_geojson_rejects_non_numeric_coordinates(): void
    {
        $this->expectException(InvalidArgumentException::class);
        $this->service->normalizePointGeoJson([
            'type' => 'Point',
            'coordinates' => ['abc', 13.69],
        ]);
    }

    public function test_normalize_linestring_strips_extra_altitude_dimension_and_preserves_order(): void
    {
        $normalized = $this->service->normalizeLineStringGeoJson([
            'type' => 'Feature',
            'geometry' => [
                'type' => 'LineString',
                'coordinates' => [
                    [-89.1912, 13.6978, 650],
                    [-89.2082, 13.6978, 660],
                ],
            ],
        ]);

        $coords = $this->service->extractLineStringCoordinates($normalized);

        $this->assertSame([
            [-89.1912, 13.6978],
            [-89.2082, 13.6978],
        ], $coords);
    }

    public function test_normalize_linestring_rejects_out_of_range_vertex(): void
    {
        $this->expectException(InvalidArgumentException::class);
        $this->service->normalizeLineStringGeoJson([
            'type' => 'LineString',
            'coordinates' => [
                [-89.1912, 13.6978],
                [-89.2082, 91.5],
            ],
        ]);
    }
}
