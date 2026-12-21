<?php

namespace App\Filament\Resources\PointsOfInterest;

use App\Filament\Forms\Components\PointMapPicker;
use App\Filament\Resources\PointsOfInterest\Pages\CreatePointOfInterest;
use App\Filament\Resources\PointsOfInterest\Pages\EditPointOfInterest;
use App\Filament\Resources\PointsOfInterest\Pages\ListPointsOfInterest;
use App\Models\PointOfInterest;
use BackedEnum;
use Closure;
use Filament\Actions\BulkActionGroup;
use Filament\Actions\DeleteAction;
use Filament\Actions\DeleteBulkAction;
use Filament\Actions\EditAction;
use Filament\Forms\Components\Select;
use Filament\Forms\Components\TextInput;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Enums\FontFamily;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use UnitEnum;

class PointOfInterestResource extends Resource
{
    protected static ?string $model = PointOfInterest::class;

    protected static ?string $slug = 'points-of-interest';

    protected static string | UnitEnum | null $navigationGroup = 'Transporte';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedFlag;

    protected static ?int $navigationSort = 4;

    protected static ?string $modelLabel = 'Punto de Interés';

    protected static ?string $pluralModelLabel = 'Puntos de Interés';

    protected static ?string $navigationLabel = 'Puntos de Interés';

    protected static ?string $recordTitleAttribute = 'name';

    /**
     * @return Builder<PointOfInterest>
     */
    public static function getEloquentQuery(): Builder
    {
        return parent::getEloquentQuery()
            ->withCoordinates();
    }

    public static function form(Schema $schema): Schema
    {
        return $schema
            ->components([
                Section::make('Información del Punto de Interés')
                    ->description('Nombre y clasificación del lugar de referencia para búsquedas de destino.')
                    ->columns(2)
                    ->schema([
                        TextInput::make('name')
                            ->label('Nombre')
                            ->placeholder('Ej. Hospital Nacional Rosales')
                            ->required()
                            ->maxLength(255)
                            ->unique(
                                table: 'transit.points_of_interest',
                                column: 'name',
                                ignoreRecord: true,
                            )
                            ->validationMessages([
                                'required' => 'El nombre del punto de interés es obligatorio.',
                                'max' => 'El nombre no puede exceder los 255 caracteres.',
                                'unique' => 'Ya existe un punto de interés registrado con este nombre.',
                            ]),

                        Select::make('category')
                            ->label('Categoría')
                            ->placeholder('Seleccione una categoría')
                            ->options(static fn (): array => (array) config('transit.poi_categories', []))
                            ->required()
                            ->searchable()
                            ->validationMessages([
                                'required' => 'Debe seleccionar una categoría.',
                            ]),
                    ]),

                Section::make('Ubicación en Mapa')
                    ->description('Haga clic en el mapa, arrastre el marcador o ingrese las coordenadas exactas.')
                    ->schema([
                        PointMapPicker::make('coordinates')
                            ->label('Coordenadas del punto de interés')
                            ->defaultCenter(
                                (float) config('transit.default_lat', 13.6929),
                                (float) config('transit.default_lng', -89.2182),
                            )
                            ->defaultZoom((int) config('transit.default_zoom', 13))
                            ->height('360px')
                            ->required()
                            ->rule(static function (): Closure {
                                return static function (string $attribute, mixed $value, Closure $fail): void {
                                    if (! is_array($value)) {
                                        $fail('Debe seleccionar una ubicación válida en el mapa.');

                                        return;
                                    }

                                    $lat = $value['lat'] ?? null;
                                    $lng = $value['lng'] ?? null;

                                    if (
                                        $lat === null ||
                                        $lat === '' ||
                                        $lng === null ||
                                        $lng === '' ||
                                        is_bool($lat) ||
                                        is_bool($lng) ||
                                        ! is_numeric($lat) ||
                                        ! is_numeric($lng)
                                    ) {
                                        $fail('Debe ingresar una latitud y una longitud numéricas válidas.');

                                        return;
                                    }

                                    $latFloat = (float) $lat;
                                    $lngFloat = (float) $lng;

                                    if (! is_finite($latFloat) || $latFloat < -90.0 || $latFloat > 90.0) {
                                        $fail('La latitud debe estar entre -90 y 90 grados.');

                                        return;
                                    }

                                    if (! is_finite($lngFloat) || $lngFloat < -180.0 || $lngFloat > 180.0) {
                                        $fail('La longitud debe estar entre -180 y 180 grados.');
                                    }
                                };
                            })
                            ->validationMessages([
                                'required' => 'Debe seleccionar la ubicación del punto de interés en el mapa.',
                            ]),
                    ]),
            ]);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->columns([
                TextColumn::make('name')
                    ->label('Nombre')
                    ->searchable()
                    ->sortable(),

                TextColumn::make('category')
                    ->label('Categoría')
                    ->badge()
                    ->formatStateUsing(static fn (?string $state): string => (string) config("transit.poi_categories.{$state}", (string) $state))
                    ->color(static fn (?string $state): string => match ($state) {
                        'hospital' => 'danger',
                        'park', 'plaza' => 'success',
                        'university', 'school' => 'info',
                        'terminal', 'landmark' => 'primary',
                        'mall', 'market', 'stadium' => 'warning',
                        default => 'gray',
                    })
                    ->sortable(),

                TextColumn::make('coordinates')
                    ->label('Coordenadas')
                    ->fontFamily(FontFamily::Mono)
                    ->state(static fn (PointOfInterest $record): string => ($record->lat !== null && $record->lng !== null)
                        ? sprintf('%.6f, %.6f', (float) $record->lat, (float) $record->lng)
                        : '—'),
            ])
            ->defaultSort('name')
            ->filters([
                SelectFilter::make('category')
                    ->label('Categoría')
                    ->placeholder('Todas las categorías')
                    ->options(static fn (): array => (array) config('transit.poi_categories', []))
                    ->searchable(),
            ])
            ->recordActions([
                EditAction::make()
                    ->label('Editar'),

                DeleteAction::make()
                    ->label('Eliminar'),
            ])
            ->toolbarActions([
                BulkActionGroup::make([
                    DeleteBulkAction::make()
                        ->label('Eliminar seleccionados'),
                ]),
            ]);
    }

    public static function getPages(): array
    {
        return [
            'index' => ListPointsOfInterest::route('/'),
            'create' => CreatePointOfInterest::route('/create'),
            'edit' => EditPointOfInterest::route('/{record}/edit'),
        ];
    }
}
