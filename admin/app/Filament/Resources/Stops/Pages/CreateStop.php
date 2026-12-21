<?php

namespace App\Filament\Resources\Stops\Pages;

use App\Filament\Resources\Stops\StopResource;
use App\Services\PostgisGeometryService;
use Filament\Resources\Pages\CreateRecord;

class CreateStop extends CreateRecord
{
    protected static string $resource = StopResource::class;

    protected static ?string $title = 'Crear Parada';

    /**
     * @param  array<string, mixed>  $data
     * @return array<string, mixed>
     */
    protected function mutateFormDataBeforeCreate(array $data): array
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
