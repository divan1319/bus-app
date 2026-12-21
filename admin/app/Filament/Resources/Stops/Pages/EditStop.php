<?php

namespace App\Filament\Resources\Stops\Pages;

use App\Filament\Resources\Stops\StopResource;
use App\Models\Stop;
use App\Services\PostgisGeometryService;
use Filament\Actions\DeleteAction;
use Filament\Resources\Pages\EditRecord;

class EditStop extends EditRecord
{
    protected static string $resource = StopResource::class;

    protected static ?string $title = 'Editar Parada';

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
        /** @var Stop $record */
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
