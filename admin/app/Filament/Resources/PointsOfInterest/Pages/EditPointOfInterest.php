<?php

namespace App\Filament\Resources\PointsOfInterest\Pages;

use App\Filament\Resources\PointsOfInterest\PointOfInterestResource;
use App\Models\PointOfInterest;
use App\Services\PostgisGeometryService;
use Filament\Actions\DeleteAction;
use Filament\Resources\Pages\EditRecord;

class EditPointOfInterest extends EditRecord
{
    protected static string $resource = PointOfInterestResource::class;

    protected static ?string $title = 'Editar Punto de Interés';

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
        /** @var PointOfInterest $record */
        $record = $this->getRecord();

        $data['coordinates'] = $record->getCoordinates();

        return $data;
    }

    /**
     * @param  array<string, mixed>  $data
     * @return array<string, mixed>
     */
    protected function mutateFormDataBeforeSave(array $data): array
    {
        $coordinates = is_array($data['coordinates'] ?? null) ? $data['coordinates'] : [];

        $data['geom'] = app(PostgisGeometryService::class)->pointToEwkb(
            (float) ($coordinates['lat'] ?? 0),
            (float) ($coordinates['lng'] ?? 0),
        );

        unset($data['coordinates']);

        return $data;
    }
}
