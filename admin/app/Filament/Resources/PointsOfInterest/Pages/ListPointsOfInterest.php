<?php

namespace App\Filament\Resources\PointsOfInterest\Pages;

use App\Filament\Resources\PointsOfInterest\PointOfInterestResource;
use Filament\Actions\CreateAction;
use Filament\Resources\Pages\ListRecords;

class ListPointsOfInterest extends ListRecords
{
    protected static string $resource = PointOfInterestResource::class;

    protected function getHeaderActions(): array
    {
        return [
            CreateAction::make()
                ->label('Nuevo punto de interés'),
        ];
    }
}
