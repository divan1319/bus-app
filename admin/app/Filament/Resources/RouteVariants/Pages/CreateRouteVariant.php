<?php

namespace App\Filament\Resources\RouteVariants\Pages;

use App\Filament\Resources\RouteVariants\RouteVariantResource;
use App\Models\RouteVariant;
use App\Services\PostgisGeometryService;
use App\Services\RouteVariantStopSyncService;
use Filament\Resources\Pages\CreateRecord;

class CreateRouteVariant extends CreateRecord
{
    protected static string $resource = RouteVariantResource::class;

    protected static ?string $title = 'Crear Variante de Ruta';

    /**
     * @var array<int|string, mixed>
     */
    protected array $pendingStopAssignments = [];

    /**
     * @param  array<string, mixed>  $data
     * @return array<string, mixed>
     */
    protected function mutateFormDataBeforeCreate(array $data): array
    {
        $this->pendingStopAssignments = is_array($data['stop_assignments'] ?? null)
            ? $data['stop_assignments']
            : [];

        $data['geom'] = app(PostgisGeometryService::class)
            ->lineStringGeoJsonToEwkb($data['geom_geojson'] ?? '');

        unset($data['geom_geojson'], $data['stop_assignments']);

        return $data;
    }

    protected function afterCreate(): void
    {
        /** @var RouteVariant $record */
        $record = $this->record;

        app(RouteVariantStopSyncService::class)->sync($record, $this->pendingStopAssignments);
    }
}
