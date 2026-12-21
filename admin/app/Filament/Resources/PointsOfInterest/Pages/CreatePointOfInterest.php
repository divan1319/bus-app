<?php

namespace App\Filament\Resources\PointsOfInterest\Pages;

use App\Filament\Resources\PointsOfInterest\PointOfInterestResource;
use App\Services\PostgisGeometryService;
use Filament\Resources\Pages\CreateRecord;

class CreatePointOfInterest extends CreateRecord
{
    protected static string $resource = PointOfInterestResource::class;

    protected static ?string $title = 'Crear Punto de Interés';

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
