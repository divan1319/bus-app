<?php

namespace Tests\Feature\Filament;

use App\Filament\Resources\PointsOfInterest\Pages\CreatePointOfInterest;
use App\Filament\Resources\PointsOfInterest\Pages\EditPointOfInterest;
use App\Filament\Resources\PointsOfInterest\Pages\ListPointsOfInterest;
use App\Filament\Resources\PointsOfInterest\PointOfInterestResource;
use App\Filament\Resources\Routes\Pages\CreateRoute;
use App\Filament\Resources\Routes\Pages\EditRoute;
use App\Filament\Resources\Routes\Pages\ListRoutes;
use App\Filament\Resources\Routes\RelationManagers\VariantsRelationManager;
use App\Filament\Resources\Routes\RouteResource;
use App\Filament\Resources\RouteVariants\Pages\CreateRouteVariant;
use App\Filament\Resources\RouteVariants\Pages\EditRouteVariant;
use App\Filament\Resources\RouteVariants\Pages\ListRouteVariants;
use App\Filament\Resources\RouteVariants\RouteVariantResource;
use App\Filament\Resources\Stops\Pages\CreateStop;
use App\Filament\Resources\Stops\Pages\EditStop;
use App\Filament\Resources\Stops\Pages\ListStops;
use App\Filament\Resources\Stops\StopResource;
use App\Filament\Resources\Users\Pages\CreateUser;
use App\Filament\Resources\Users\Pages\EditUser;
use App\Filament\Resources\Users\Pages\ListUsers;
use App\Filament\Resources\Users\UserResource;
use App\Models\PointOfInterest;
use App\Models\Route;
use App\Models\RouteVariant;
use App\Models\Stop;
use App\Models\User;
use App\Services\GeoJsonTransitService;
use Filament\Actions\DeleteAction;
use Filament\Actions\DeleteBulkAction;
use Filament\Facades\Filament;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Livewire\Livewire;
use Tests\TestCase;

class ResourcesTest extends TestCase
{
    private User $admin;

    protected function setUp(): void
    {
        parent::setUp();

        DB::connection('pgsql')->beginTransaction();
        DB::connection('transit')->beginTransaction();

        Filament::setCurrentPanel(Filament::getPanel('admin'));

        $this->admin = User::query()->where('email', 'admin@busapp.org')->first()
            ?? User::query()->create([
                'name' => 'Administrador Prueba',
                'email' => 'admin-test@busapp.org',
                'password' => 'password123',
            ]);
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

    public function test_unauthenticated_users_are_redirected_to_admin_login_for_all_resources(): void
    {
        $urls = [
            '/admin/routes' => RouteResource::getUrl('index'),
            '/admin/route-variants' => RouteVariantResource::getUrl('index'),
            '/admin/stops' => StopResource::getUrl('index'),
            '/admin/points-of-interest' => PointOfInterestResource::getUrl('index'),
            '/admin/users' => UserResource::getUrl('index'),
        ];

        foreach ($urls as $expectedPath => $url) {
            $this->assertSame($expectedPath, parse_url($url, PHP_URL_PATH));
            $this->get($url)->assertRedirect('/admin/login');
        }
    }

    public function test_route_resource_lists_seeded_routes_and_filters_by_active(): void
    {
        $this->actingAs($this->admin);

        $seededRoutes = Route::query()->orderBy('code')->get();
        $this->assertGreaterThanOrEqual(3, $seededRoutes->count());

        $inactiveRoute = Route::query()->create([
            'code' => 'TEST-INACT',
            'name' => 'Ruta Inactiva Prueba',
            'description' => 'Temporal',
            'color_hex' => '#64748B',
            'is_active' => false,
        ]);

        Livewire::test(ListRoutes::class)
            ->assertOk()
            ->assertCanSeeTableRecords($seededRoutes)
            ->assertCanSeeTableRecords([$inactiveRoute])
            ->filterTable('is_active', true)
            ->assertCanSeeTableRecords($seededRoutes->where('is_active', true))
            ->assertCanNotSeeTableRecords([$inactiveRoute])
            ->filterTable('is_active', false)
            ->assertCanSeeTableRecords([$inactiveRoute])
            ->assertCanNotSeeTableRecords($seededRoutes->where('is_active', true));
    }

    public function test_route_resource_create_edit_duplicate_validation_export_and_relation_manager(): void
    {
        $this->actingAs($this->admin);

        // Create a new route.
        Livewire::test(CreateRoute::class)
            ->assertOk()
            ->fillForm([
                'code' => 'R-999',
                'name' => 'Ruta 999 Prueba',
                'color_hex' => '#dc2626',
                'is_active' => true,
                'description' => 'Recorrido de prueba',
            ])
            ->call('create')
            ->assertHasNoFormErrors();

        $created = Route::query()->where('code', 'R-999')->first();
        $this->assertNotNull($created);
        $this->assertSame('#DC2626', $created->color_hex);
        $this->assertSame('Ruta 999 Prueba', $created->name);

        // Duplicate code validation fails on create.
        Livewire::test(CreateRoute::class)
            ->fillForm([
                'code' => 'R-999',
                'name' => 'Otra Ruta Duplicada',
                'color_hex' => '#1D4ED8',
                'is_active' => true,
            ])
            ->call('create')
            ->assertHasFormErrors(['code' => 'unique']);

        // Edit the created route keeping the same code (ignores current record).
        Livewire::test(EditRoute::class, ['record' => $created->getRouteKey()])
            ->assertOk()
            ->fillForm([
                'code' => 'R-999',
                'name' => 'Ruta 999 Editada',
                'color_hex' => '#16A34A',
                'is_active' => false,
                'description' => 'Actualizada',
            ])
            ->call('save')
            ->assertHasNoFormErrors();

        $created->refresh();
        $this->assertSame('Ruta 999 Editada', $created->name);
        $this->assertSame('#16A34A', $created->color_hex);
        $this->assertFalse($created->is_active);

        // Test export_geojson table action on a seeded route and validate exported GeoJSON content.
        $seededRoute = Route::query()->whereHas('variants')->with('variants')->orderBy('id')->firstOrFail();
        $expectedFilename = 'ruta-' . (preg_replace('/[^A-Za-z0-9._-]+/', '-', trim((string) $seededRoute->code)) ?: (string) $seededRoute->getKey()) . '.geojson';
        $expectedCollection = app(GeoJsonTransitService::class)->exportRoutes((int) $seededRoute->id);
        $this->assertSame('FeatureCollection', $expectedCollection['type']);
        $this->assertCount($seededRoute->variants->count(), $expectedCollection['features']);
        $expectedPayload = json_encode(
            $expectedCollection,
            JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR,
        );

        Livewire::test(ListRoutes::class)
            ->callTableAction('export_geojson', $seededRoute)
            ->assertFileDownloaded($expectedFilename, $expectedPayload, 'application/geo+json; charset=utf-8');

        // Test VariantsRelationManager on EditRoute (including quick edit link to RouteVariantResource).
        $firstVariant = $seededRoute->variants->firstOrFail();

        Livewire::test(VariantsRelationManager::class, [
            'ownerRecord' => $seededRoute,
            'pageClass' => EditRoute::class,
        ])
            ->assertOk()
            ->assertCanSeeTableRecords($seededRoute->variants)
            ->assertTableActionHasUrl(
                'edit_variant',
                RouteVariantResource::getUrl('edit', ['record' => $firstVariant]),
                $firstVariant,
            );
    }

    public function test_authenticated_admin_can_render_all_resource_index_create_and_edit_pages(): void
    {
        $this->actingAs($this->admin);

        $route = Route::query()->firstOrFail();
        $variant = RouteVariant::query()->firstOrFail();
        $stop = Stop::query()->firstOrFail();
        $poi = PointOfInterest::query()->firstOrFail();

        $urls = [
            RouteResource::getUrl('index'),
            RouteResource::getUrl('create'),
            RouteResource::getUrl('edit', ['record' => $route]),
            RouteVariantResource::getUrl('index'),
            RouteVariantResource::getUrl('create'),
            RouteVariantResource::getUrl('edit', ['record' => $variant]),
            StopResource::getUrl('index'),
            StopResource::getUrl('create'),
            StopResource::getUrl('edit', ['record' => $stop]),
            PointOfInterestResource::getUrl('index'),
            PointOfInterestResource::getUrl('create'),
            PointOfInterestResource::getUrl('edit', ['record' => $poi]),
            UserResource::getUrl('index'),
            UserResource::getUrl('create'),
            UserResource::getUrl('edit', ['record' => $this->admin]),
        ];

        foreach ($urls as $url) {
            $this->get($url)->assertOk();
        }
    }

    public function test_route_variant_resource_lists_creates_edits_reorders_stops_and_validates(): void
    {
        $this->actingAs($this->admin);

        $seededVariants = RouteVariant::query()->with('route')->withGeoJson()->withCount('orderedStops')->get();
        $this->assertGreaterThanOrEqual(6, $seededVariants->count());

        Livewire::test(ListRouteVariants::class)
            ->assertOk()
            ->assertCanSeeTableRecords($seededVariants)
            ->filterTable('direction', 'outbound')
            ->assertCanSeeTableRecords($seededVariants->where('direction', 'outbound'))
            ->assertCanNotSeeTableRecords($seededVariants->where('direction', 'inbound'));

        $route = Route::query()->create([
            'code' => 'RV-TEST',
            'name' => 'Ruta Variantes Prueba',
            'description' => '',
            'color_hex' => '#2563EB',
            'is_active' => true,
        ]);

        $stops = Stop::query()->orderBy('id')->take(3)->get();
        $this->assertCount(3, $stops);

        $validGeoJson = json_encode([
            'type' => 'LineString',
            'coordinates' => [
                [-89.2182, 13.6929],
                [-89.2050, 13.6975],
                [-89.1912, 13.7010],
            ],
        ], JSON_THROW_ON_ERROR);

        // Create variant with GeoJSON LineString and ordered stops [0, 1, 2].
        Livewire::test(CreateRouteVariant::class)
            ->assertOk()
            ->fillForm([
                'route_id' => $route->id,
                'direction' => 'outbound',
                'label' => 'Centro → Escalón',
                'is_active' => true,
                'geom_geojson' => $validGeoJson,
                'stop_assignments' => [
                    ['stop_id' => $stops[0]->id],
                    ['stop_id' => $stops[1]->id],
                    ['stop_id' => $stops[2]->id],
                ],
            ])
            ->call('create')
            ->assertHasNoFormErrors();

        $variant = RouteVariant::query()
            ->withGeoJson()
            ->where('route_id', $route->id)
            ->where('direction', 'outbound')
            ->first();

        $this->assertNotNull($variant);
        $this->assertSame(3, (int) $variant->point_count);
        $this->assertGreaterThan(0, (float) $variant->length_meters);

        $initialSequence = DB::connection('transit')
            ->table('route_variant_stops')
            ->where('route_variant_id', $variant->id)
            ->orderBy('sequence_order')
            ->get(['sequence_order', 'stop_id'])
            ->map(static fn (object $r): array => [(int) $r->sequence_order, (int) $r->stop_id])
            ->all();

        $this->assertSame([
            [1, $stops[0]->id],
            [2, $stops[1]->id],
            [3, $stops[2]->id],
        ], $initialSequence);

        // Duplicate (route_id, direction) validation fails on create.
        Livewire::test(CreateRouteVariant::class)
            ->fillForm([
                'route_id' => $route->id,
                'direction' => 'outbound',
                'label' => 'Duplicada',
                'is_active' => true,
                'geom_geojson' => $validGeoJson,
            ])
            ->call('create')
            ->assertHasFormErrors(['direction' => 'unique']);

        // Invalid GeoJSON rejection (< 2 vertices and wrong geometry type).
        Livewire::test(CreateRouteVariant::class)
            ->fillForm([
                'route_id' => $route->id,
                'direction' => 'inbound',
                'label' => 'GeoJSON Inválido',
                'is_active' => true,
                'geom_geojson' => '{"type":"Point","coordinates":[-89.2,13.69]}',
            ])
            ->call('create')
            ->assertHasFormErrors(['geom_geojson']);

        Livewire::test(CreateRouteVariant::class)
            ->fillForm([
                'route_id' => $route->id,
                'direction' => 'inbound',
                'label' => 'Un solo vértice',
                'is_active' => true,
                'geom_geojson' => '{"type":"LineString","coordinates":[[-89.2,13.69]]}',
            ])
            ->call('create')
            ->assertHasFormErrors(['geom_geojson']);

        // Edit variant and reorder stops to [2, 0, 1] without PK collision on (route_variant_id, sequence_order).
        $updatedGeoJson = json_encode([
            'type' => 'LineString',
            'coordinates' => [
                [-89.1912, 13.7010],
                [-89.2050, 13.6975],
                [-89.2182, 13.6929],
                [-89.2250, 13.6900],
            ],
        ], JSON_THROW_ON_ERROR);

        Livewire::test(EditRouteVariant::class, ['record' => $variant->getRouteKey()])
            ->assertOk()
            ->fillForm([
                'route_id' => $route->id,
                'direction' => 'outbound',
                'label' => 'Centro → Escalón (Editada)',
                'is_active' => true,
                'geom_geojson' => $updatedGeoJson,
                'stop_assignments' => [
                    ['stop_id' => $stops[2]->id],
                    ['stop_id' => $stops[0]->id],
                    ['stop_id' => $stops[1]->id],
                ],
            ])
            ->call('save')
            ->assertHasNoFormErrors();

        $reloaded = RouteVariant::query()->withGeoJson()->findOrFail($variant->id);
        $this->assertSame('Centro → Escalón (Editada)', $reloaded->label);
        $this->assertSame(4, (int) $reloaded->point_count);

        $reorderedSequence = DB::connection('transit')
            ->table('route_variant_stops')
            ->where('route_variant_id', $variant->id)
            ->orderBy('sequence_order')
            ->get(['sequence_order', 'stop_id'])
            ->map(static fn (object $r): array => [(int) $r->sequence_order, (int) $r->stop_id])
            ->all();

        $this->assertSame([
            [1, $stops[2]->id],
            [2, $stops[0]->id],
            [3, $stops[1]->id],
        ], $reorderedSequence);
    }

    public function test_stop_resource_lists_creates_and_edits_postgis_coordinates(): void
    {
        $this->actingAs($this->admin);

        $seededStops = Stop::query()->withCoordinates()->orderBy('name')->take(10)->get();
        $this->assertGreaterThanOrEqual(10, $seededStops->count());

        Livewire::test(ListStops::class)
            ->assertOk()
            ->assertCanSeeTableRecords($seededStops);

        // Invalid coordinates rejected.
        Livewire::test(CreateStop::class)
            ->fillForm([
                'name' => 'Parada Coordenadas Inválidas',
                'reference_note' => '',
                'coordinates' => ['lat' => 95.5, 'lng' => -89.2],
            ])
            ->call('create')
            ->assertHasFormErrors(['coordinates']);

        // Create stop with valid coordinates.
        Livewire::test(CreateStop::class)
            ->assertOk()
            ->fillForm([
                'name' => 'Parada Prueba PostGIS',
                'reference_note' => 'Esquina noroeste',
                'coordinates' => ['lat' => 13.701234, 'lng' => -89.224567],
            ])
            ->call('create')
            ->assertHasNoFormErrors();

        $stop = Stop::query()->withCoordinates()->where('name', 'Parada Prueba PostGIS')->first();
        $this->assertNotNull($stop);
        $this->assertSame('Esquina noroeste', $stop->reference_note);
        $this->assertEqualsWithDelta(13.701234, (float) $stop->lat, 0.000001);
        $this->assertEqualsWithDelta(-89.224567, (float) $stop->lng, 0.000001);

        // Duplicate stop name rejected.
        Livewire::test(CreateStop::class)
            ->fillForm([
                'name' => 'Parada Prueba PostGIS',
                'reference_note' => 'Duplicada',
                'coordinates' => ['lat' => 13.701234, 'lng' => -89.224567],
            ])
            ->call('create')
            ->assertHasFormErrors(['name' => 'unique']);

        // Edit stop updating coordinates and verify PostGIS ST_Y / ST_X updated accurately.
        Livewire::test(EditStop::class, ['record' => $stop->getRouteKey()])
            ->assertOk()
            ->assertFormSet([
                'name' => 'Parada Prueba PostGIS',
                'coordinates' => [
                    'lat' => 13.701234,
                    'lng' => -89.224567,
                ],
            ])
            ->fillForm([
                'name' => 'Parada Prueba PostGIS Editada',
                'reference_note' => 'Frente a plaza',
                'coordinates' => ['lat' => 13.685500, 'lng' => -89.241100],
            ])
            ->call('save')
            ->assertHasNoFormErrors();

        $row = DB::connection('transit')->selectOne(
            'SELECT name, reference_note, ST_Y(geom) AS lat, ST_X(geom) AS lng, ST_SRID(geom) AS srid FROM stops WHERE id = ?',
            [$stop->id],
        );

        $this->assertNotNull($row);
        $this->assertSame('Parada Prueba PostGIS Editada', $row->name);
        $this->assertSame('Frente a plaza', $row->reference_note);
        $this->assertSame(4326, (int) $row->srid);
        $this->assertEqualsWithDelta(13.685500, (float) $row->lat, 0.000001);
        $this->assertEqualsWithDelta(-89.241100, (float) $row->lng, 0.000001);
    }

    public function test_point_of_interest_resource_lists_filters_creates_and_edits(): void
    {
        $this->actingAs($this->admin);

        $seededPois = PointOfInterest::query()->withCoordinates()->orderBy('name')->get();
        $this->assertGreaterThanOrEqual(10, $seededPois->count());

        $sampleCategory = (string) $seededPois->first()->category;

        Livewire::test(ListPointsOfInterest::class)
            ->assertOk()
            ->assertCanSeeTableRecords($seededPois)
            ->filterTable('category', $sampleCategory)
            ->assertCanSeeTableRecords($seededPois->where('category', $sampleCategory))
            ->assertCanNotSeeTableRecords($seededPois->where('category', '!=', $sampleCategory));

        // Create POI.
        Livewire::test(CreatePointOfInterest::class)
            ->assertOk()
            ->fillForm([
                'name' => 'Hospital Prueba San Salvador',
                'category' => 'hospital',
                'coordinates' => ['lat' => 13.698765, 'lng' => -89.209876],
            ])
            ->call('create')
            ->assertHasNoFormErrors();

        $poi = PointOfInterest::query()->withCoordinates()->where('name', 'Hospital Prueba San Salvador')->first();
        $this->assertNotNull($poi);
        $this->assertSame('hospital', $poi->category);
        $this->assertEqualsWithDelta(13.698765, (float) $poi->lat, 0.000001);
        $this->assertEqualsWithDelta(-89.209876, (float) $poi->lng, 0.000001);

        // Duplicate POI name rejected.
        Livewire::test(CreatePointOfInterest::class)
            ->fillForm([
                'name' => 'Hospital Prueba San Salvador',
                'category' => 'hospital',
                'coordinates' => ['lat' => 13.698765, 'lng' => -89.209876],
            ])
            ->call('create')
            ->assertHasFormErrors(['name' => 'unique']);

        // Edit POI.
        Livewire::test(EditPointOfInterest::class, ['record' => $poi->getRouteKey()])
            ->assertOk()
            ->fillForm([
                'name' => 'Hospital Prueba Actualizado',
                'category' => 'park',
                'coordinates' => ['lat' => 13.711111, 'lng' => -89.211111],
            ])
            ->call('save')
            ->assertHasNoFormErrors();

        $row = DB::connection('transit')->selectOne(
            'SELECT name, category, ST_Y(geom) AS lat, ST_X(geom) AS lng, ST_SRID(geom) AS srid FROM points_of_interest WHERE id = ?',
            [$poi->id],
        );

        $this->assertNotNull($row);
        $this->assertSame('Hospital Prueba Actualizado', $row->name);
        $this->assertSame('park', $row->category);
        $this->assertSame(4326, (int) $row->srid);
        $this->assertEqualsWithDelta(13.711111, (float) $row->lat, 0.000001);
        $this->assertEqualsWithDelta(-89.211111, (float) $row->lng, 0.000001);
    }

    public function test_user_resource_crud_preserves_password_and_blocks_self_delete(): void
    {
        $this->actingAs($this->admin);

        Livewire::test(ListUsers::class)
            ->assertOk()
            ->assertCanSeeTableRecords([$this->admin]);

        // Create another admin.
        Livewire::test(CreateUser::class)
            ->assertOk()
            ->fillForm([
                'name' => 'Operador Secundario',
                'email' => 'operador.prueba@busapp.org',
                'password' => 'ClaveSegura123',
            ])
            ->call('create')
            ->assertHasNoFormErrors();

        $otherAdmin = User::query()->where('email', 'operador.prueba@busapp.org')->first();
        $this->assertNotNull($otherAdmin);
        $this->assertTrue(Hash::check('ClaveSegura123', $otherAdmin->password));
        $originalPasswordHash = $otherAdmin->password;

        // Edit admin WITHOUT changing password: password hash must remain untouched.
        Livewire::test(EditUser::class, ['record' => $otherAdmin->getRouteKey()])
            ->assertOk()
            ->fillForm([
                'name' => 'Operador Secundario Editado',
                'email' => 'operador.prueba@busapp.org',
                'password' => '',
            ])
            ->call('save')
            ->assertHasNoFormErrors();

        $otherAdmin->refresh();
        $this->assertSame('Operador Secundario Editado', $otherAdmin->name);
        $this->assertSame($originalPasswordHash, $otherAdmin->password);

        // Self-delete MUST be hidden and blocked, while deleting another admin is allowed.
        $this->assertFalse(UserResource::canDelete($this->admin));
        $this->assertTrue(UserResource::canDelete($otherAdmin));

        Livewire::test(EditUser::class, ['record' => $this->admin->getRouteKey()])
            ->assertOk()
            ->assertActionHidden(DeleteAction::class);

        Livewire::test(ListUsers::class)
            ->assertTableActionHidden(DeleteAction::class, $this->admin)
            ->assertTableActionVisible(DeleteAction::class, $otherAdmin);

        // Attempting bulk delete including current admin must cancel and preserve current admin.
        Livewire::test(ListUsers::class)
            ->callTableBulkAction(DeleteBulkAction::class, [$this->admin, $otherAdmin]);

        $this->assertTrue(User::query()->whereKey($this->admin->id)->exists());
        $this->assertTrue(User::query()->whereKey($otherAdmin->id)->exists());

        // Deleting the other admin succeeds cleanly.
        Livewire::test(ListUsers::class)
            ->callTableAction(DeleteAction::class, $otherAdmin);

        $this->assertFalse(User::query()->whereKey($otherAdmin->id)->exists());
        $this->assertTrue(User::query()->whereKey($this->admin->id)->exists());
    }
}
