<?php

namespace App\Services;

use App\Models\RouteVariant;
use Illuminate\Support\Facades\DB;
use InvalidArgumentException;

class RouteVariantStopSyncService
{
    /**
     * Replace ordered stop assignments for a route variant atomically (sequence_order = 1..N).
     *
     * Accepts either a list of stop IDs (int|string) or Filament Repeater items ([['stop_id' => int], ...]).
     *
     * @param  array<int|string, int|string|array{stop_id?: int|string|null}|null>  $orderedStopIds
     */
    public function sync(RouteVariant $variant, array $orderedStopIds): void
    {
        $variantId = $variant->getKey();

        if (! $variant->exists || $variantId === null) {
            throw new InvalidArgumentException('La variante de ruta debe guardarse antes de asignar paradas.');
        }

        $rows = [];
        $sequence = 1;

        foreach ($orderedStopIds as $item) {
            $rawStopId = is_array($item) ? ($item['stop_id'] ?? null) : $item;

            if ($rawStopId === null || $rawStopId === '') {
                continue;
            }

            if (is_bool($rawStopId) || ! is_numeric($rawStopId) || (int) $rawStopId <= 0 || (string) (int) $rawStopId !== trim((string) $rawStopId)) {
                throw new InvalidArgumentException('Cada parada asignada debe tener un identificador numérico válido.');
            }

            $rows[] = [
                'route_variant_id' => (int) $variantId,
                'sequence_order' => $sequence,
                'stop_id' => (int) $rawStopId,
            ];

            $sequence++;
        }

        DB::connection('transit')->transaction(static function () use ($variantId, $rows): void {
            DB::connection('transit')
                ->table('route_variant_stops')
                ->where('route_variant_id', (int) $variantId)
                ->delete();

            if ($rows !== []) {
                DB::connection('transit')
                    ->table('route_variant_stops')
                    ->insert($rows);
            }
        });
    }

    /**
     * Return ordered stop assignments formatted for Filament Repeater state.
     *
     * @return list<array{stop_id: int}>
     */
    public function getOrderedAssignments(RouteVariant $variant): array
    {
        if (! $variant->exists || $variant->getKey() === null) {
            return [];
        }

        $stopIds = DB::connection('transit')
            ->table('route_variant_stops')
            ->where('route_variant_id', (int) $variant->getKey())
            ->orderBy('sequence_order')
            ->pluck('stop_id')
            ->all();

        return array_values(array_map(
            static fn (mixed $stopId): array => ['stop_id' => (int) $stopId],
            $stopIds,
        ));
    }
}
