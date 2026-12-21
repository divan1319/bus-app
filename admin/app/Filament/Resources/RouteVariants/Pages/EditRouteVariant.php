<?php

namespace App\Filament\Resources\RouteVariants\Pages;

use App\Filament\Resources\RouteVariants\RouteVariantResource;
use App\Models\RouteVariant;
use App\Services\PostgisGeometryService;
use App\Services\RouteVariantStopSyncService;
use Filament\Actions\DeleteAction;
use Filament\Resources\Pages\EditRecord;

class EditRouteVariant extends EditRecord
{
    protected static string $resource = RouteVariantResource::class;

    protected static ?string $title = 'Editar Variante de Ruta';

    /**
     * @var array<int|string, mixed>
     */
    protected array $pendingStopAssignments = [];

    protected function getHeaderActions(): array
    {
        return [
            DeleteAction::make()
                ->label('Eliminar'),
        ];
    }

    /**
     * @param  array<string, mixed>  $data
     * @return array<string, mixed>
     */
    protected function mutateFormDataBeforeFill(array $data): array
    {
        /** @var RouteVariant $record */
        $record = $this->getRecord();

        $data['geom_geojson'] = $record->getGeoJsonString();
        $data['stop_assignments'] = app(RouteVariantStopSyncService::class)->getOrderedAssignments($record);

        return $data;
    }

    /**
     * @param  array<string, mixed>  $data
     * @return array<string, mixed>
     */
    protected function mutateFormDataBeforeSave(array $data): array
    {
        $this->pendingStopAssignments = is_array($data['stop_assignments'] ?? null)
            ? $data['stop_assignments']
            : [];

        $data['geom'] = app(PostgisGeometryService::class)
            ->lineStringGeoJsonToEwkb($data['geom_geojson'] ?? '');

        unset($data['geom_geojson'], $data['stop_assignments']);

        return $data;
    }

    protected function afterSave(): void
    {
        /** @var RouteVariant $record */
        $record = $this->record;

        app(RouteVariantStopSyncService::class)->sync($record, $this->pendingStopAssignments);
    }
}
