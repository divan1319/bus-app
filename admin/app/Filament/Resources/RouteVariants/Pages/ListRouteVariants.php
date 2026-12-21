<?php

namespace App\Filament\Resources\RouteVariants\Pages;

use App\Filament\Resources\RouteVariants\RouteVariantResource;
use Filament\Actions\CreateAction;
use Filament\Resources\Pages\ListRecords;

class ListRouteVariants extends ListRecords
{
    protected static string $resource = RouteVariantResource::class;

    protected function getHeaderActions(): array
    {
        return [
            CreateAction::make()
                ->label('Nueva variante'),
        ];
    }
}
