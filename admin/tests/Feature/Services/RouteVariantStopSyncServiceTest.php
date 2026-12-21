<?php

namespace Tests\Feature\Services;

use App\Models\Route;
use App\Models\RouteVariant;
use App\Models\Stop;
use App\Services\PostgisGeometryService;
use App\Services\RouteVariantStopSyncService;
use Illuminate\Support\Facades\DB;
use InvalidArgumentException;
use Tests\TestCase;

class RouteVariantStopSyncServiceTest extends TestCase
{
    private PostgisGeometryService $geometry;

    private RouteVariantStopSyncService $syncService;

    protected function setUp(): void
    {
        parent::setUp();
        DB::connection('pgsql')->beginTransaction();
        $this->geometry = app(PostgisGeometryService::class);
        $this->syncService = app(RouteVariantStopSyncService::class);
    }

    protected function tearDown(): void
    {
        while (DB::connection('pgsql')->transactionLevel() > 0) {
            DB::connection('pgsql')->rollBack();
        }

        parent::tearDown();
    }

    public function test_sync_replaces_ordered_stops_and_returns_repeater_assignments(): void
    {
        $db = DB::connection('transit');
        $db->beginTransaction();

        try {
            $route = Route::query()->create([
                'code' => 'SYNC-1',
                'name' => 'Ruta Prueba Sync',
                'description' => 'Prueba de secuencia de paradas',
                'color_hex' => '#0F766E',
                'is_active' => true,
            ]);

            $variant = RouteVariant::query()->create([
                'route_id' => $route->id,
                'direction' => 'loop',
                'label' => 'Circuito Sync',
                'geom' => $this->geometry->lineStringGeoJsonToEwkb([
                    'type' => 'LineString',
                    'coordinates' => [[-89.19, 13.69], [-89.20, 13.70]],
                ]),
                'is_active' => true,
            ]);

            $stopA = Stop::query()->create([
                'name' => 'Parada Sync A',
                'reference_note' => 'Ref A',
                'geom' => $this->geometry->pointToEwkb(13.691, -89.191),
            ]);
            $stopB = Stop::query()->create([
                'name' => 'Parada Sync B',
                'reference_note' => 'Ref B',
                'geom' => $this->geometry->pointToEwkb(13.695, -89.195),
            ]);
            $stopC = Stop::query()->create([
                'name' => 'Parada Sync C',
                'reference_note' => 'Ref C',
                'geom' => $this->geometry->pointToEwkb(13.699, -89.199),
            ]);

            // Initial sync with raw IDs (including loop returning to stopA at sequence 4).
            $this->syncService->sync($variant, [$stopB->id, $stopA->id, $stopC->id, $stopA->id]);

            $this->assertSame([
                ['stop_id' => $stopB->id],
                ['stop_id' => $stopA->id],
                ['stop_id' => $stopC->id],
                ['stop_id' => $stopA->id],
            ], $this->syncService->getOrderedAssignments($variant));

            $ordered = $variant->orderedStops()->get();
            $this->assertCount(4, $ordered);
            $this->assertSame([1, 2, 3, 4], $ordered->pluck('pivot.sequence_order')->map(fn ($v) => (int) $v)->all());
            $this->assertSame([$stopB->id, $stopA->id, $stopC->id, $stopA->id], $ordered->pluck('id')->map(fn ($v) => (int) $v)->all());

            // Re-sync using Filament Repeater array shape with fewer stops.
            $this->syncService->sync($variant, [
                ['stop_id' => $stopC->id],
                ['stop_id' => $stopB->id],
            ]);

            $this->assertSame([
                ['stop_id' => $stopC->id],
                ['stop_id' => $stopB->id],
            ], $this->syncService->getOrderedAssignments($variant));

            // Clearing stops with empty array works cleanly.
            $this->syncService->sync($variant, []);
            $this->assertSame([], $this->syncService->getOrderedAssignments($variant));
        } finally {
            $db->rollBack();
        }
    }

    public function test_sync_rejects_unsaved_variant(): void
    {
        $this->expectException(InvalidArgumentException::class);

        $this->syncService->sync(new RouteVariant(), [1, 2]);
    }

    public function test_sync_rejects_invalid_stop_id(): void
    {
        $db = DB::connection('transit');
        $db->beginTransaction();

        try {
            $route = Route::query()->create([
                'code' => 'SYNC-ERR',
                'name' => 'Ruta Error Sync',
                'description' => '',
                'color_hex' => '#1D4ED8',
                'is_active' => true,
            ]);

            $variant = RouteVariant::query()->create([
                'route_id' => $route->id,
                'direction' => 'outbound',
                'label' => 'Ida',
                'geom' => $this->geometry->lineStringGeoJsonToEwkb([
                    'type' => 'LineString',
                    'coordinates' => [[-89.19, 13.69], [-89.20, 13.70]],
                ]),
                'is_active' => true,
            ]);

            $this->expectException(InvalidArgumentException::class);
            $this->syncService->sync($variant, [-5]);
        } finally {
            $db->rollBack();
        }
    }
}
