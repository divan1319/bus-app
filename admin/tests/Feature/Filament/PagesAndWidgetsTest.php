<?php

namespace Tests\Feature\Filament;

use App\Filament\Forms\Components\LineStringMapPicker;
use App\Filament\Forms\Components\PointMapPicker;
use App\Filament\Pages\GeoJsonSyncPage;
use App\Filament\Pages\LiveMonitorPage;
use App\Filament\Widgets\ActiveBusesTableWidget;
use App\Filament\Widgets\TransitStatsOverview;
use App\Models\RouteVariant;
use App\Models\User;
use App\Services\TelemetryMonitorService;
use Filament\Facades\Filament;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Livewire\Livewire;
use Mockery;
use Tests\TestCase;

class PagesAndWidgetsTest extends TestCase
{
    private User $adminUser;

    protected function setUp(): void
    {
        parent::setUp();

        Filament::setCurrentPanel(Filament::getPanel('admin'));

        $this->adminUser = User::query()
            ->where('email', 'admin@busapp.org')
            ->firstOrFail();
    }

    public function test_unauthenticated_users_are_redirected_from_admin_pages(): void
    {
        $this->get('/admin')->assertRedirect('/admin/login');
        $this->get('/admin/geo-json-sync-page')->assertRedirect('/admin/login');
        $this->get('/admin/live-monitor-page')->assertRedirect('/admin/login');
    }

    public function test_map_picker_fields_support_fluent_and_closure_configuration(): void
    {
        $pointDefault = PointMapPicker::make('coordinates');
        $this->assertEqualsWithDelta((float) config('transit.default_lat'), $pointDefault->getDefaultLat(), 0.0001);
        $this->assertEqualsWithDelta((float) config('transit.default_lng'), $pointDefault->getDefaultLng(), 0.0001);
        $this->assertSame((int) config('transit.default_zoom'), $pointDefault->getDefaultZoom());
        $this->assertSame('360px', $pointDefault->getHeight());
        $this->assertSame((string) config('transit.tile_url'), $pointDefault->getTileUrl());
        $this->assertStringContainsString('OpenStreetMap', $pointDefault->getTileAttribution());

        $pointCustom = PointMapPicker::make('custom_coords')
            ->defaultCenter(fn (): float => 13.7012, fn (): float => -89.2244)
            ->defaultZoom(fn (): int => 16)
            ->height(fn (): string => '420px');

        $this->assertEqualsWithDelta(13.7012, $pointCustom->getDefaultLat(), 0.0001);
        $this->assertEqualsWithDelta(-89.2244, $pointCustom->getDefaultLng(), 0.0001);
        $this->assertSame(16, $pointCustom->getDefaultZoom());
        $this->assertSame('420px', $pointCustom->getHeight());

        $lineDefault = LineStringMapPicker::make('geom_geojson');
        $this->assertSame('440px', $lineDefault->getHeight());
        $this->assertSame('#1D4ED8', $lineDefault->getRouteColor());
        $this->assertSame([], $lineDefault->getReferenceStops());

        $lineCustom = LineStringMapPicker::make('custom_geom')
            ->defaultCenter(13.68, -89.20)
            ->defaultZoom(14)
            ->height('500px')
            ->routeColor(fn (): string => ' #16a34a ')
            ->referenceStops(fn (): array => [
                ['name' => 'Plaza Barrios', 'lat' => 13.6978, 'lng' => -89.1912, 'sequence_order' => 1],
                ['name' => 'Sin secuencia', 'lat' => '13.7001', 'lng' => '-89.2100'],
                ['name' => 'Inválida'],
            ]);

        $this->assertEqualsWithDelta(13.68, $lineCustom->getDefaultLat(), 0.0001);
        $this->assertEqualsWithDelta(-89.20, $lineCustom->getDefaultLng(), 0.0001);
        $this->assertSame(14, $lineCustom->getDefaultZoom());
        $this->assertSame('500px', $lineCustom->getHeight());
        $this->assertSame('#16A34A', $lineCustom->getRouteColor());
        $this->assertSame([
            ['name' => 'Plaza Barrios', 'lat' => 13.6978, 'lng' => -89.1912, 'sequence_order' => 1],
            ['name' => 'Sin secuencia', 'lat' => 13.7001, 'lng' => -89.21, 'sequence_order' => null],
        ], $lineCustom->getReferenceStops());

        // Invalid color gracefully falls back to default blue.
        $lineInvalidColor = LineStringMapPicker::make('bad_color')->routeColor('not-a-hex');
        $this->assertSame('#1D4ED8', $lineInvalidColor->getRouteColor());
    }

    public function test_map_picker_blade_views_render_cleanly_inside_filament_schema(): void
    {
        $this->actingAs($this->adminUser);

        Livewire::test(TestMapFieldsLivewireComponent::class)
            ->assertOk()
            ->assertSee('Centrar en San Salvador')
            ->assertSee('Pegar GeoJSON (Point)')
            ->assertSee('Latitud (-90 a 90)')
            ->assertSee('Longitud (-180 a 180)')
            ->assertSee('Deshacer último punto')
            ->assertSee('Invertir sentido')
            ->assertSee('Limpiar trazo')
            ->assertSee('Ajustar vista')
            ->assertSee('Editar / Pegar GeoJSON (LineString)')
            ->assertSee('wire:ignore', false)
            ->assertSee('window.busAppPointMapPicker', false)
            ->assertSee('window.busAppLineStringMapPicker', false);
    }

    public function test_dashboard_and_widgets_render_transit_stats_and_live_buses(): void
    {
        $this->actingAs($this->adminUser);

        $this->get('/admin')
            ->assertOk()
            ->assertSee('Rutas activas')
            ->assertSee('Buses en Vivo');

        $mockTelemetry = Mockery::mock(TelemetryMonitorService::class);
        $mockTelemetry->shouldReceive('getSnapshot')->andReturn([
            'redis_available' => true,
            'error' => null,
            'total_active_buses' => 1,
            'active_variants' => 1,
            'buses' => [
                [
                    'session_id' => 'f47ac10b-58cc-4372-a567-0e02b2c3d479',
                    'session_short' => 'f47ac10b',
                    'variant_id' => 1,
                    'route_code' => '42',
                    'route_name' => 'Ruta 42 Centro - Escalón',
                    'direction' => 'outbound',
                    'label' => 'Hacia Escalón',
                    'color_hex' => '#1D4ED8',
                    'lat' => 13.6982,
                    'lng' => -89.2015,
                    'speed_mps' => 10.0,
                    'speed_kmh' => 36.0,
                    'heading' => 275.0,
                    'updated_at' => now()->subSeconds(4)->toIso8601String(),
                    'age_seconds' => 4,
                    'ttl_seconds' => 85,
                ],
            ],
        ]);
        $this->app->instance(TelemetryMonitorService::class, $mockTelemetry);

        Livewire::test(TransitStatsOverview::class)
            ->assertOk()
            ->assertSee('Rutas activas')
            ->assertSee('Variantes activas')
            ->assertSee('Paradas')
            ->assertSee('Puntos de Interés')
            ->assertSee('Buses en vivo')
            ->assertSee('Redis conectado');

        Livewire::test(ActiveBusesTableWidget::class)
            ->assertOk()
            ->assertSee('f47ac10b')
            ->assertDontSee('f47ac10b-58cc-4372-a567-0e02b2c3d479')
            ->assertSee('42')
            ->assertSee('Ida')
            ->assertSee('36.0 km/h')
            ->assertSee('275°')
            ->assertSee('hace 4s')
            ->assertSee('85s')
            ->assertSee('Abrir Monitor en Vivo');
    }

    public function test_dashboard_widgets_handle_empty_and_redis_offline_states_gracefully(): void
    {
        $this->actingAs($this->adminUser);

        // Empty live telemetry state.
        $emptyTelemetry = Mockery::mock(TelemetryMonitorService::class);
        $emptyTelemetry->shouldReceive('getSnapshot')->andReturn([
            'redis_available' => true,
            'error' => null,
            'total_active_buses' => 0,
            'active_variants' => 0,
            'buses' => [],
        ]);
        $this->app->instance(TelemetryMonitorService::class, $emptyTelemetry);

        Livewire::test(ActiveBusesTableWidget::class)
            ->assertOk()
            ->assertSee('No hay buses transmitiendo telemetría en este momento.');

        // Redis offline fallback state.
        $offlineTelemetry = Mockery::mock(TelemetryMonitorService::class);
        $offlineTelemetry->shouldReceive('getSnapshot')->andReturn([
            'redis_available' => false,
            'error' => 'Connection refused',
            'total_active_buses' => 0,
            'active_variants' => 0,
            'buses' => [],
        ]);
        $this->app->instance(TelemetryMonitorService::class, $offlineTelemetry);

        Livewire::test(TransitStatsOverview::class)
            ->assertOk()
            ->assertSee('Redis no disponible');

        Livewire::test(ActiveBusesTableWidget::class)
            ->assertOk()
            ->assertSee('Redis de telemetría no está disponible');
    }

    public function test_geo_json_sync_page_imports_pois_routes_file_upload_and_handles_invalid_payloads(): void
    {
        $this->actingAs($this->adminUser);

        $this->get('/admin/geo-json-sync-page')
            ->assertOk()
            ->assertSee('Importar GeoJSON')
            ->assertSee('Exportar GeoJSON');

        $poisPath = dirname(base_path()) . '/backend/data/san_salvador_pois.geojson';
        $routesPath = dirname(base_path()) . '/backend/data/san_salvador_routes.geojson';
        $this->assertFileExists($poisPath);
        $this->assertFileExists($routesPath);

        $db = DB::connection('transit');
        $pgsql = DB::connection('pgsql');
        $db->beginTransaction();
        $pgsql->beginTransaction();

        try {
            // 1. Import POIs via pasted GeoJSON.
            Livewire::test(GeoJsonSyncPage::class)
                ->fillForm([
                    'import_type' => 'pois',
                    'geojson_text' => (string) file_get_contents($poisPath),
                ])
                ->call('importGeoJson')
                ->assertNotified('Importación completada')
                ->assertSee('10 puntos de interés');

            // 2. Import Routes via pasted GeoJSON.
            Livewire::test(GeoJsonSyncPage::class)
                ->fillForm([
                    'import_type' => 'routes',
                    'geojson_text' => (string) file_get_contents($routesPath),
                ])
                ->call('importGeoJson')
                ->assertNotified('Importación completada')
                ->assertSee('3 rutas, 6 variantes, 15 paradas y 32 asignaciones de paradas');

            // 3. Import custom POI via uploaded .geojson file.
            $customPoiGeoJson = json_encode([
                'type' => 'FeatureCollection',
                'features' => [
                    [
                        'type' => 'Feature',
                        'properties' => [
                            'name' => 'POI Test Upload Temporal',
                            'category' => 'plaza',
                        ],
                        'geometry' => [
                            'type' => 'Point',
                            'coordinates' => [-89.205, 13.695],
                        ],
                    ],
                ],
            ], JSON_THROW_ON_ERROR);

            $uploadedFile = UploadedFile::fake()->createWithContent('test_poi.geojson', $customPoiGeoJson);

            Livewire::test(GeoJsonSyncPage::class)
                ->fillForm([
                    'import_type' => 'pois',
                    'geojson_file' => $uploadedFile,
                ])
                ->call('importGeoJson')
                ->assertNotified('Importación completada')
                ->assertSee('1 puntos de interés');

            $this->assertTrue(
                $db->table('points_of_interest')->where('name', 'POI Test Upload Temporal')->exists()
            );

            // 4. Invalid GeoJSON produces friendly error notification.
            Livewire::test(GeoJsonSyncPage::class)
                ->fillForm([
                    'import_type' => 'routes',
                    'geojson_text' => '{"type":"Feature","properties":{}}',
                ])
                ->call('importGeoJson')
                ->assertNotified('Error al importar GeoJSON');

            // 5. Empty payload produces validation notification.
            Livewire::test(GeoJsonSyncPage::class)
                ->fillForm([
                    'import_type' => 'pois',
                    'geojson_text' => '   ',
                ])
                ->call('importGeoJson')
                ->assertNotified('Contenido GeoJSON requerido');
        } finally {
            $db->rollBack();
            $pgsql->rollBack();
        }
    }

    public function test_geo_json_sync_page_exports_routes_and_pois_as_geojson_downloads(): void
    {
        $this->actingAs($this->adminUser);

        Livewire::test(GeoJsonSyncPage::class)
            ->call('exportRoutes')
            ->assertFileDownloaded('san_salvador_routes.geojson')
            ->assertFileDownloaded(
                'san_salvador_routes.geojson',
                content: null,
            );

        $routesDownload = Livewire::test(GeoJsonSyncPage::class)->call('exportRoutes');
        $routesPayload = $routesDownload->effects['download']['content'] ?? null;
        $this->assertIsString($routesPayload);
        $routesDecoded = json_decode(base64_decode($routesPayload, true) ?: '', true, 512, JSON_THROW_ON_ERROR);
        $this->assertSame('FeatureCollection', $routesDecoded['type']);
        $this->assertGreaterThanOrEqual(6, count($routesDecoded['features']));

        $poisDownload = Livewire::test(GeoJsonSyncPage::class)->call('exportPois');
        $poisDownload->assertFileDownloaded('san_salvador_pois.geojson');
        $poisPayload = $poisDownload->effects['download']['content'] ?? null;
        $this->assertIsString($poisPayload);
        $poisDecoded = json_decode(base64_decode($poisPayload, true) ?: '', true, 512, JSON_THROW_ON_ERROR);
        $this->assertSame('FeatureCollection', $poisDecoded['type']);
        $this->assertGreaterThanOrEqual(10, count($poisDecoded['features']));
    }

    public function test_live_monitor_page_displays_active_buses_filters_by_variant_and_dispatches_updates(): void
    {
        $this->actingAs($this->adminUser);

        $firstVariant = RouteVariant::query()->with('route')->where('is_active', true)->firstOrFail();
        $variantId = (int) $firstVariant->id;

        $this->get('/admin/live-monitor-page')
            ->assertOk()
            ->assertSee('Monitor de Telemetría en Vivo')
            ->assertSee('Todas las variantes')
            ->assertSee('PostgreSQL:')
            ->assertSee('Redis:');

        $busPayload = [
            'session_id' => '9a1b2c3d-1111-2222-3333-444455556666',
            'session_short' => '9a1b2c3d',
            'variant_id' => $variantId,
            'route_code' => $firstVariant->route?->code ?? '42',
            'route_name' => $firstVariant->route?->name ?? 'Ruta 42',
            'direction' => $firstVariant->direction,
            'label' => $firstVariant->label,
            'color_hex' => $firstVariant->route?->color_hex ?: '#1D4ED8',
            'lat' => 13.6982,
            'lng' => -89.2015,
            'speed_mps' => 8.5,
            'speed_kmh' => 30.6,
            'heading' => 180.0,
            'updated_at' => now()->subSeconds(5)->toIso8601String(),
            'age_seconds' => 5,
            'ttl_seconds' => 88,
        ];

        $virtualBusPayload = [
            ...$busPayload,
            'bus_id' => 'cluster-9a1b2c3d',
            'bus_short' => 'c-9a1b2c',
            'session_id' => 'cluster-9a1b2c3d',
            'session_short' => 'c-9a1b2c',
            'report_count' => 3,
            'confidence' => 'high',
            'max_age_seconds' => 7,
            'min_ttl_seconds' => 80,
            'max_ttl_seconds' => 88,
        ];

        $mockTelemetry = Mockery::mock(TelemetryMonitorService::class);
        $mockTelemetry->shouldReceive('checkHealth')->andReturn([
            'postgres' => true,
            'redis' => true,
            'go_api' => true,
        ]);
        $mockTelemetry->shouldReceive('getSnapshot')
            ->with(null)
            ->andReturn([
                'redis_available' => true,
                'error' => null,
                'total_active_buses' => 1,
                'total_virtual_buses' => 1,
                'active_variants' => 1,
                'buses' => [$busPayload],
                'virtual_buses' => [$virtualBusPayload],
            ]);
        $mockTelemetry->shouldReceive('getSnapshot')
            ->with($variantId)
            ->andReturn([
                'redis_available' => true,
                'error' => null,
                'total_active_buses' => 1,
                'total_virtual_buses' => 1,
                'active_variants' => 1,
                'buses' => [$busPayload],
                'virtual_buses' => [$virtualBusPayload],
            ]);
        $this->app->instance(TelemetryMonitorService::class, $mockTelemetry);

        Livewire::test(LiveMonitorPage::class)
            ->assertOk()
            ->assertSee('PostgreSQL: Conectado')
            ->assertSee('Redis: Conectado')
            ->assertSee('API Go: Activa')
            ->assertSee('c-9a1b2c')
            ->assertSee('Alta')
            ->assertSee('30.6 km/h')
            ->assertSee('180°')
            ->assertSee('hace 5s')
            ->assertSee('88s')
            ->call('refreshSnapshot')
            ->assertDispatched('live-buses-updated')
            ->call('refreshNow')
            ->assertDispatched('live-buses-updated')
            ->set('viewMode', 'raw')
            ->assertSee('9a1b2c3d')
            ->assertDispatched('live-buses-updated', viewMode: 'raw')
            ->set('viewMode', 'clustered')
            ->assertSee('c-9a1b2c')
            ->assertDispatched('live-buses-updated', viewMode: 'clustered')
            ->set('selectedVariantId', (string) $variantId)
            ->assertDispatched('live-buses-updated', selectedVariantId: $variantId);
    }

    public function test_live_monitor_page_handles_redis_offline_gracefully(): void
    {
        $this->actingAs($this->adminUser);

        $offlineTelemetry = Mockery::mock(TelemetryMonitorService::class);
        $offlineTelemetry->shouldReceive('checkHealth')->andReturn([
            'postgres' => true,
            'redis' => false,
            'go_api' => false,
        ]);
        $offlineTelemetry->shouldReceive('getSnapshot')->andReturn([
            'redis_available' => false,
            'error' => 'Redis connection refused',
            'total_active_buses' => 0,
            'total_virtual_buses' => 0,
            'active_variants' => 0,
            'buses' => [],
            'virtual_buses' => [],
        ]);
        $this->app->instance(TelemetryMonitorService::class, $offlineTelemetry);

        Livewire::test(LiveMonitorPage::class)
            ->assertOk()
            ->assertSee('PostgreSQL: Conectado')
            ->assertSee('Redis: Sin conexión')
            ->assertSee('API Go: Sin conexión')
            ->assertSee('Redis de telemetría no disponible')
            ->assertSee('Redis connection refused');
    }
}

class TestMapFieldsLivewireComponent extends \Livewire\Component implements \Filament\Schemas\Contracts\HasSchemas
{
    use \Filament\Schemas\Concerns\InteractsWithSchemas;

    /**
     * @var array<string, mixed> | null
     */
    public ?array $data = [];

    public function mount(): void
    {
        $this->form->fill([
            'coordinates' => ['lat' => 13.6978, 'lng' => -89.1912],
            'geom_geojson' => json_encode([
                'type' => 'LineString',
                'coordinates' => [[-89.1912, 13.6978], [-89.2182, 13.6929]],
            ], JSON_THROW_ON_ERROR),
        ]);
    }

    public function form(\Filament\Schemas\Schema $schema): \Filament\Schemas\Schema
    {
        return $schema
            ->components([
                PointMapPicker::make('coordinates')
                    ->label('Ubicación'),
                LineStringMapPicker::make('geom_geojson')
                    ->label('Trazo')
                    ->routeColor('#1D4ED8')
                    ->referenceStops([
                        ['name' => 'Plaza Barrios', 'lat' => 13.6978, 'lng' => -89.1912, 'sequence_order' => 1],
                    ]),
            ])
            ->statePath('data');
    }

    public function render(): string
    {
        return <<<'BLADE'
            <div>
                {{ $this->form }}
            </div>
        BLADE;
    }
}
