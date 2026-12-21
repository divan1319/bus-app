<?php

namespace Tests\Feature;

use App\Filament\Pages\DataQualityPage;
use App\Models\Route;
use App\Models\RouteVariant;
use App\Models\Stop;
use App\Models\User;
use App\Services\DataQualityService;
use App\Services\PostgisGeometryService;
use Filament\Facades\Filament;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Livewire\Livewire;
use Tests\TestCase;

class DataQualityTest extends TestCase
{
    private User $admin;

    protected function setUp(): void
    {
        parent::setUp();

        DB::connection('pgsql')->beginTransaction();
        DB::connection('transit')->beginTransaction();

        Filament::setCurrentPanel(Filament::getPanel('admin'));

        $this->admin = User::query()->where('email', 'admin@busapp.org')->firstOrFail();
    }

    protected function tearDown(): void
    {
        while (DB::connection('transit')->transactionLevel() > 0) {
            DB::connection('transit')->rollBack();
        }

        while (DB::connection('pgsql')->transactionLevel() > 0) {
            DB::connection('pgsql')->rollBack();
        }

        parent::tearDown();
    }

    public function test_analyze_detects_all_five_data_quality_issues_inside_rolled_back_transaction(): void
    {
        $geom = app(PostgisGeometryService::class);

        // 1. Active route without any active variants.
        $emptyRoute = Route::query()->create([
            'code' => 'DQ-EMPTY',
            'name' => 'Ruta Sin Variantes DQ',
            'description' => '',
            'color_hex' => '#DC2626',
            'is_active' => true,
        ]);

        // 2 & 3. Route with active variant that has no stops and a short/sparse 2-point LineString (< 200 m).
        $shortRoute = Route::query()->create([
            'code' => 'DQ-SHORT',
            'name' => 'Ruta Corta DQ',
            'description' => '',
            'color_hex' => '#D97706',
            'is_active' => true,
        ]);

        $shortVariant = RouteVariant::query()->create([
            'route_id' => $shortRoute->id,
            'direction' => 'outbound',
            'label' => 'Trazo Corto DQ',
            'geom' => $geom->lineStringGeoJsonToEwkb([
                'type' => 'LineString',
                'coordinates' => [
                    [-89.2000, 13.7000],
                    [-89.2005, 13.7000], // ~54 m, only 2 vertices
                ],
            ]),
            'is_active' => true,
        ]);

        // 4. Orphan stop (not assigned to any variant).
        $orphanStop = Stop::query()->create([
            'name' => 'Parada Huérfana DQ',
            'reference_note' => 'Sin asignar',
            'geom' => $geom->pointToEwkb(13.7100, -89.2100),
        ]);

        // 5. Misaligned stop assigned to a valid variant (> 100 m away).
        $misalignedRoute = Route::query()->create([
            'code' => 'DQ-MIS',
            'name' => 'Ruta Desalineada DQ',
            'description' => '',
            'color_hex' => '#1D4ED8',
            'is_active' => true,
        ]);

        $misalignedVariant = RouteVariant::query()->create([
            'route_id' => $misalignedRoute->id,
            'direction' => 'outbound',
            'label' => 'Trazo Con Parada Lejana',
            'geom' => $geom->lineStringGeoJsonToEwkb([
                'type' => 'LineString',
                'coordinates' => [
                    [-89.2000, 13.7000],
                    [-89.2025, 13.7000],
                    [-89.2050, 13.7000],
                ],
            ]),
            'is_active' => true,
        ]);

        $farStop = Stop::query()->create([
            'name' => 'Parada Muy Lejana DQ',
            'reference_note' => 'A ~500m',
            'geom' => $geom->pointToEwkb(13.7050, -89.2025), // ~555 m north
        ]);

        DB::connection('transit')->table('route_variant_stops')->insert([
            'route_variant_id' => $misalignedVariant->id,
            'sequence_order' => 1,
            'stop_id' => $farStop->id,
        ]);

        $report = app(DataQualityService::class)->analyze();

        $this->assertSame('warnings', $report['summary']['status']);
        $this->assertGreaterThanOrEqual(5, $report['summary']['total_issues']);

        $this->assertNotNull(collect($report['routes_without_variants'])->firstWhere('id', $emptyRoute->id));
        $this->assertNotNull(collect($report['variants_without_stops'])->firstWhere('id', $shortVariant->id));
        $this->assertNotNull(collect($report['short_or_sparse_variants'])->firstWhere('id', $shortVariant->id));
        $this->assertNotNull(collect($report['orphan_stops'])->firstWhere('id', $orphanStop->id));

        $misalignedEntry = collect($report['misaligned_stops'])
            ->first(static fn (array $r): bool => $r['variant_id'] === $misalignedVariant->id && $r['stop_id'] === $farStop->id);

        $this->assertNotNull($misalignedEntry);
        $this->assertGreaterThan(100.0, $misalignedEntry['distance_meters']);

        // Confirm DataQualityPage renders the diagnostics cleanly.
        $this->actingAs($this->admin);
        Livewire::test(DataQualityPage::class)
            ->assertOk()
            ->assertSee('Resumen de Integridad Geográfica')
            ->assertSee('DQ-EMPTY')
            ->assertSee('Trazo Corto DQ')
            ->assertSee('Parada Huérfana DQ')
            ->assertSee('Parada Muy Lejana DQ');
    }

    public function test_route_search_tester_handles_direct_and_transfers(): void
    {
        $this->actingAs($this->admin);

        Http::fake([
            '*/api/v1/search/routes*' => Http::response([
                'results' => [
                    [
                        'variant_id' => 1,
                        'route_id' => 1,
                        'route_code' => '42',
                        'route_name' => 'Ruta 42',
                        'color_hex' => '#1D4ED8',
                        'direction' => 'outbound',
                        'label' => 'Centro → Escalón',
                        'origin_walk_meters' => 120.5,
                        'destination_walk_meters' => 85.0,
                        'total_walk_meters' => 205.5,
                    ],
                ],
                'transfers' => [
                    [
                        'first_leg' => [
                            'route_code' => '42',
                            'label' => 'Centro → Salvador del Mundo',
                            'color_hex' => '#1D4ED8',
                        ],
                        'second_leg' => [
                            'route_code' => '101D',
                            'label' => 'Salvador del Mundo → Santa Tecla',
                            'color_hex' => '#16A34A',
                        ],
                        'transfer_walk_meters' => 95.0,
                        'total_walk_meters' => 310.0,
                    ],
                ],
            ], 200),
        ]);

        Livewire::test(DataQualityPage::class)
            ->assertOk()
            ->call('runRouteSearch')
            ->assertSee('Rutas directas (1)')
            ->assertSee('Centro → Escalón')
            ->assertSee('206 m')
            ->assertSee('Opciones con transbordo (1)')
            ->assertSee('101D')
            ->assertSee('310 m');
    }

    public function test_route_search_tester_handles_api_offline(): void
    {
        $this->actingAs($this->admin);

        Http::fake([
            '*/api/v1/search/routes*' => Http::response(['error' => 'service unavailable'], 503),
        ]);

        $offline = app(DataQualityService::class)->testRouteSearch(13.6978, -89.1912, 13.7010, -89.2240, 600);
        $this->assertFalse($offline['available']);
        $this->assertNotEmpty($offline['error']);
        $this->assertSame([], $offline['results']);
        $this->assertSame([], $offline['transfers']);
    }
}
