<?php

namespace App\Filament\Resources\Routes\RelationManagers;

use App\Filament\Resources\RouteVariants\RouteVariantResource;
use App\Models\RouteVariant;
use Filament\Actions\Action;
use Filament\Resources\RelationManagers\RelationManager;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\IconColumn;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;

class VariantsRelationManager extends RelationManager
{
    protected static string $relationship = 'variants';

    protected static ?string $title = 'Variantes de Ruta';

    public function table(Table $table): Table
    {
        return $table
            ->modelLabel('Variante de Ruta')
            ->pluralModelLabel('Variantes de Ruta')
            ->recordTitleAttribute('label')
            ->modifyQueryUsing(static fn (Builder $query): Builder => $query->withCount('orderedStops'))
            ->columns([
                TextColumn::make('direction')
                    ->label('Sentido')
                    ->badge()
                    ->formatStateUsing(static fn (?string $state): string => (string) config("transit.directions.{$state}", (string) $state))
                    ->color(static fn (?string $state): string => match ($state) {
                        'outbound' => 'info',
                        'inbound' => 'warning',
                        'loop' => 'success',
                        default => 'gray',
                    })
                    ->sortable(),

                TextColumn::make('label')
                    ->label('Etiqueta')
                    ->searchable()
                    ->sortable(),

                TextColumn::make('ordered_stops_count')
                    ->label('Paradas')
                    ->badge()
                    ->color('gray'),

                IconColumn::make('is_active')
                    ->label('Activa')
                    ->boolean()
                    ->sortable(),
            ])
            ->headerActions([
                Action::make('create_variant')
                    ->label('Nueva variante')
                    ->icon(Heroicon::OutlinedPlus)
                    ->url(static fn (): string => RouteVariantResource::getUrl('create')),
            ])
            ->recordActions([
                Action::make('edit_variant')
                    ->label('Editar variante')
                    ->icon(Heroicon::OutlinedPencilSquare)
                    ->url(static fn (RouteVariant $record): string => RouteVariantResource::getUrl('edit', ['record' => $record])),
            ]);
    }
}
