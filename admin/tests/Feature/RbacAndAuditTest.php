<?php

namespace Tests\Feature;

use App\Enums\AdminRole;
use App\Filament\Pages\DataQualityPage;
use App\Filament\Pages\GeoJsonSyncPage;
use App\Filament\Resources\AuditLogs\AuditLogResource;
use App\Filament\Resources\AuditLogs\Pages\ListAuditLogs;
use App\Filament\Resources\PointsOfInterest\PointOfInterestResource;
use App\Filament\Resources\Routes\RouteResource;
use App\Filament\Resources\RouteVariants\RouteVariantResource;
use App\Filament\Resources\Stops\StopResource;
use App\Filament\Resources\Users\Pages\EditUser;
use App\Filament\Resources\Users\Pages\ListUsers;
use App\Filament\Resources\Users\UserResource;
use App\Models\AuditLog;
use App\Models\PointOfInterest;
use App\Models\Route;
use App\Models\RouteVariant;
use App\Models\Stop;
use App\Models\User;
use App\Policies\UserPolicy;
use App\Services\GeoJsonTransitService;
use App\Services\PostgisGeometryService;
use Filament\Facades\Filament;
use Illuminate\Support\Facades\DB;
use Livewire\Livewire;
use Tests\TestCase;

class RbacAndAuditTest extends TestCase
{
    private User $superAdmin;

    private User $operator;

    private User $viewer;

    protected function setUp(): void
    {
        parent::setUp();

        DB::connection('pgsql')->beginTransaction();
        DB::connection('transit')->beginTransaction();

        Filament::setCurrentPanel(Filament::getPanel('admin'));

        $this->superAdmin = User::query()->where('email', 'admin@busapp.org')->firstOrFail();

        $this->operator = User::factory()->operator()->create([
            'name' => 'Operador Test',
            'email' => 'operador.rbac@busapp.org',
        ]);

        $this->viewer = User::factory()->viewer()->create([
            'name' => 'Visor Test',
            'email' => 'visor.rbac@busapp.org',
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

    public function test_role_permissions_across_resources_and_pages(): void
    {
        $route = Route::query()->firstOrFail();
        $variant = RouteVariant::query()->firstOrFail();
        $stop = Stop::query()->firstOrFail();
        $poi = PointOfInterest::query()->firstOrFail();

        // Super Admin: full access (except immutable AuditLog writes and self-delete).
        $this->actingAs($this->superAdmin);
        $this->assertTrue($this->superAdmin->isSuperAdmin());
        $this->assertTrue(RouteResource::canCreate());
        $this->assertTrue(RouteResource::canEdit($route));
        $this->assertTrue(RouteResource::canDelete($route));
        $this->assertTrue(UserResource::canViewAny());
        $this->assertTrue(AuditLogResource::canViewAny());
        $this->assertTrue(GeoJsonSyncPage::canAccess());
        $this->assertTrue(DataQualityPage::canAccess());
        $this->get('/admin/users')->assertOk();
        $this->get('/admin/audit-logs')->assertOk();
        $this->get('/admin/geo-json-sync-page')->assertOk();
        $this->get('/admin/data-quality')->assertOk();

        // Operator: manages transit, can access GeoJsonSyncPage for export ONLY, denied users & audit logs.
        $this->flushSession();
        $this->actingAs($this->operator);
        $this->assertTrue(RouteResource::canCreate());
        $this->assertTrue(RouteResource::canEdit($route));
        $this->assertTrue(RouteResource::canDelete($route));
        $this->assertTrue(RouteVariantResource::canCreate());
        $this->assertTrue(StopResource::canEdit($stop));
        $this->assertTrue(PointOfInterestResource::canDelete($poi));
        $this->assertFalse(UserResource::canViewAny());
        $this->assertFalse(AuditLogResource::canViewAny());
        $this->assertTrue(GeoJsonSyncPage::canAccess());
        $this->assertTrue(DataQualityPage::canAccess());

        $this->get('/admin/users')->assertForbidden();
        $this->get('/admin/audit-logs')->assertForbidden();
        $this->get('/admin/data-quality')->assertOk();
        $this->get('/admin/geo-json-sync-page')
            ->assertOk()
            ->assertSee('Importación restringida a Super Admin');

        // Operator can export GeoJSON but importing is forbidden (403).
        Livewire::test(GeoJsonSyncPage::class)
            ->call('exportPois')
            ->assertFileDownloaded('san_salvador_pois.geojson');

        Livewire::test(GeoJsonSyncPage::class)
            ->call('importGeoJson')
            ->assertForbidden();

        // Viewer: strictly read-only across transit, denied GeoJsonSyncPage, users, and audit logs.
        $this->flushSession();
        $this->actingAs($this->viewer);
        $this->assertTrue(RouteResource::canViewAny());
        $this->assertFalse(RouteResource::canCreate());
        $this->assertFalse(RouteResource::canEdit($route));
        $this->assertFalse(RouteResource::canDelete($route));
        $this->assertFalse(RouteVariantResource::canCreate());
        $this->assertFalse(StopResource::canCreate());
        $this->assertFalse(PointOfInterestResource::canCreate());
        $this->assertFalse(UserResource::canViewAny());
        $this->assertFalse(AuditLogResource::canViewAny());
        $this->assertFalse(GeoJsonSyncPage::canAccess());
        $this->assertTrue(DataQualityPage::canAccess());

        $this->get('/admin/routes')->assertOk();
        $this->get('/admin/data-quality')->assertOk();
        $this->get('/admin/routes/create')->assertForbidden();
        $this->get('/admin/geo-json-sync-page')->assertForbidden();
        $this->get('/admin/users')->assertForbidden();
        $this->get('/admin/audit-logs')->assertForbidden();
    }

    public function test_prevents_demoting_or_deleting_the_last_super_admin(): void
    {
        $this->actingAs($this->superAdmin);

        // Ensure superAdmin is the only super_admin inside this transaction.
        $superAdminCount = User::query()->where('role', AdminRole::SuperAdmin->value)->count();
        $this->assertSame(1, $superAdminCount);

        $this->assertTrue(UserPolicy::isLastSuperAdmin($this->superAdmin));
        $this->assertFalse(UserResource::canDelete($this->superAdmin));

        // Even another user policy check denies deleting the last super admin.
        $this->assertFalse(app(UserPolicy::class)->delete($this->superAdmin, $this->superAdmin));

        // Demoting the last super admin via EditUser form fails validation.
        Livewire::test(EditUser::class, ['record' => $this->superAdmin->getRouteKey()])
            ->fillForm([
                'name' => $this->superAdmin->name,
                'email' => $this->superAdmin->email,
                'role' => AdminRole::Operator->value,
                'password' => '',
            ])
            ->call('save')
            ->assertHasFormErrors(['role']);

        $this->superAdmin->refresh();
        $this->assertSame(AdminRole::SuperAdmin, $this->superAdmin->role);

        // Role filter on ListUsers works cleanly.
        Livewire::test(ListUsers::class)
            ->assertOk()
            ->filterTable('role', AdminRole::Viewer->value)
            ->assertCanSeeTableRecords([$this->viewer])
            ->assertCanNotSeeTableRecords([$this->superAdmin, $this->operator]);

        // Once a second super_admin exists, demoting/deleting the second is permitted.
        $secondSuper = User::factory()->superAdmin()->create([
            'name' => 'Segundo Super Admin',
            'email' => 'segundo.super@busapp.org',
        ]);

        $this->assertFalse(UserPolicy::isLastSuperAdmin($this->superAdmin));
        $this->assertTrue(UserResource::canDelete($secondSuper));
    }

    public function test_audit_logs_capture_crud_without_secrets_or_binary_geom_and_ignore_noop_updates(): void
    {
        $this->actingAs($this->superAdmin);

        $geomService = app(PostgisGeometryService::class);

        // 1. Route CRUD.
        $route = Route::query()->create([
            'code' => 'AUD-01',
            'name' => 'Ruta Auditoría',
            'description' => 'Inicial',
            'color_hex' => '#1D4ED8',
            'is_active' => true,
        ]);

        $routeCreatedLog = AuditLog::query()
            ->where('action', 'created')
            ->where('entity_type', 'route')
            ->where('entity_id', (string) $route->id)
            ->latest('id')
            ->first();

        $this->assertNotNull($routeCreatedLog);
        $this->assertSame($this->superAdmin->id, $routeCreatedLog->user_id);

        // No-op update should NOT create a new audit log.
        $countBeforeNoOp = AuditLog::query()->count();
        $route->update(['name' => 'Ruta Auditoría']);
        $this->assertSame($countBeforeNoOp, AuditLog::query()->count());

        // Real update creates diff.
        $route->update(['name' => 'Ruta Auditoría Editada']);
        $routeUpdatedLog = AuditLog::query()
            ->where('action', 'updated')
            ->where('entity_type', 'route')
            ->where('entity_id', (string) $route->id)
            ->latest('id')
            ->first();

        $this->assertNotNull($routeUpdatedLog);
        $this->assertSame('Ruta Auditoría', $routeUpdatedLog->changes['before']['name'] ?? null);
        $this->assertSame('Ruta Auditoría Editada', $routeUpdatedLog->changes['after']['name'] ?? null);

        // 2. Stop with EWKB geom must store geom_updated: true and NEVER raw hex.
        $stop = Stop::query()->create([
            'name' => 'Parada Auditoría',
            'reference_note' => 'Ref 1',
            'geom' => $geomService->pointToEwkb(13.6978, -89.1912),
        ]);

        $stopLog = AuditLog::query()
            ->where('action', 'created')
            ->where('entity_type', 'stop')
            ->where('entity_id', (string) $stop->id)
            ->latest('id')
            ->first();

        $this->assertNotNull($stopLog);
        $this->assertTrue($stopLog->changes['geom_updated'] ?? false);
        $this->assertArrayNotHasKey('geom', $stopLog->changes['after'] ?? []);
        $this->assertStringNotContainsString('0101000020E6100000', json_encode($stopLog->changes));

        $stop->update(['geom' => $geomService->pointToEwkb(13.7001, -89.2002)]);
        $stopUpdateLog = AuditLog::query()
            ->where('action', 'updated')
            ->where('entity_type', 'stop')
            ->where('entity_id', (string) $stop->id)
            ->latest('id')
            ->first();

        $this->assertNotNull($stopUpdateLog);
        $this->assertTrue($stopUpdateLog->changes['geom_updated'] ?? false);
        $this->assertStringNotContainsString('0101000020E6100000', json_encode($stopUpdateLog->changes));

        // 3. User create & password update must NEVER leak password or remember_token.
        $newUser = User::query()->create([
            'name' => 'Usuario Secreto',
            'email' => 'secreto.audit@busapp.org',
            'role' => AdminRole::Viewer,
            'password' => 'SuperSecret999!',
        ]);

        $userCreateLog = AuditLog::query()
            ->where('action', 'created')
            ->where('entity_type', 'user')
            ->where('entity_id', (string) $newUser->id)
            ->latest('id')
            ->first();

        $this->assertNotNull($userCreateLog);
        $encodedUserCreate = json_encode($userCreateLog->changes);
        $this->assertStringNotContainsString('SuperSecret999!', $encodedUserCreate);
        $this->assertStringNotContainsString('"password"', $encodedUserCreate);
        $this->assertStringNotContainsString('remember_token', $encodedUserCreate);

        $newUser->update(['password' => 'AnotherSecret888!']);
        $userUpdateLog = AuditLog::query()
            ->where('action', 'updated')
            ->where('entity_type', 'user')
            ->where('entity_id', (string) $newUser->id)
            ->latest('id')
            ->first();

        $this->assertNotNull($userUpdateLog);
        $this->assertTrue($userUpdateLog->changes['password_updated'] ?? false);
        $this->assertStringNotContainsString('AnotherSecret888!', json_encode($userUpdateLog->changes));

        // 4. Delete logs cleanly.
        $route->delete();
        $this->assertTrue(
            AuditLog::query()
                ->where('action', 'deleted')
                ->where('entity_type', 'route')
                ->where('entity_id', (string) $route->id)
                ->exists()
        );
    }

    public function test_geojson_import_creates_audit_log_with_summary_counts(): void
    {
        $this->actingAs($this->superAdmin);

        $poisJson = json_encode([
            'type' => 'FeatureCollection',
            'features' => [
                [
                    'type' => 'Feature',
                    'properties' => [
                        'name' => 'POI Audit Temporal',
                        'category' => 'plaza',
                    ],
                    'geometry' => [
                        'type' => 'Point',
                        'coordinates' => [-89.205, 13.695],
                    ],
                ],
            ],
        ], JSON_THROW_ON_ERROR);

        $service = app(GeoJsonTransitService::class);
        $summary = $service->importPois($poisJson);

        $this->assertSame(['pois' => 1], $summary);

        $log = AuditLog::query()
            ->where('action', 'geojson_imported')
            ->where('entity_type', 'geojson')
            ->where('entity_id', 'pois')
            ->latest('id')
            ->first();

        $this->assertNotNull($log);
        $this->assertSame($this->superAdmin->id, $log->user_id);
        $this->assertSame(['pois' => 1], $log->changes);
    }

    public function test_audit_log_resource_is_strictly_read_only(): void
    {
        $this->actingAs($this->superAdmin);

        $log = AuditLog::query()->create([
            'user_id' => $this->superAdmin->id,
            'action' => 'created',
            'entity_type' => 'route',
            'entity_id' => '999',
            'entity_label' => 'R-999 · Demo Audit',
            'changes' => ['after' => ['code' => 'R-999']],
            'created_at' => now(),
        ]);

        $this->assertFalse(AuditLogResource::canCreate());
        $this->assertFalse(AuditLogResource::canEdit($log));
        $this->assertFalse(AuditLogResource::canDelete($log));
        $this->assertFalse(AuditLogResource::canDeleteAny());

        Livewire::test(ListAuditLogs::class)
            ->assertOk()
            ->assertCanSeeTableRecords([$log])
            ->assertSee('R-999 · Demo Audit')
            ->assertSee('Creación')
            ->filterTable('action', 'created')
            ->assertCanSeeTableRecords([$log])
            ->filterTable('entity_type', 'route')
            ->assertCanSeeTableRecords([$log]);
    }
}
