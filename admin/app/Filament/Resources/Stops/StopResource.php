<?php

namespace App\Filament\Resources\Stops;

use App\Filament\Forms\Components\PointMapPicker;
use App\Filament\Resources\Stops\Pages\CreateStop;
use App\Filament\Resources\Stops\Pages\EditStop;
use App\Filament\Resources\Stops\Pages\ListStops;
use App\Models\Stop;
use BackedEnum;
use Closure;
use Filament\Actions\BulkActionGroup;
use Filament\Actions\DeleteAction;
use Filament\Actions\DeleteBulkAction;
use Filament\Actions\EditAction;
use Filament\Forms\Components\TextInput;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Enums\FontFamily;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use UnitEnum;

class StopResource extends Resource
{
    protected static ?string $model = Stop::class;

    protected static string | UnitEnum | null $navigationGroup = 'Transporte';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedMapPin;

    protected static ?int $navigationSort = 3;

    protected static ?string $modelLabel = 'Parada';

    protected static ?string $pluralModelLabel = 'Paradas';

    protected static ?string $navigationLabel = 'Paradas';

    protected static ?string $recordTitleAttribute = 'name';

    /**
     * @return Builder<Stop>
     */
    public static function getEloquentQuery(): Builder
    {
        return parent::getEloquentQuery()
            ->withCoordinates()
            ->withCount('routeVariants');
    }

    public static function form(Schema $schema): Schema
    {
        return $schema
            ->components([
                Section::make('Información de la Parada')
                    ->description('Nombre oficial y punto de referencia cercano para orientar a los pasajeros.')
                    ->columns(2)
                    ->schema([
                        TextInput::make('name')
                            ->label('Nombre')
                            ->placeholder('Ej. Plaza Salvador del Mundo')
                            ->required()
                            ->maxLength(255)
                            ->unique(
                                table: 'transit.stops',
                                column: 'name',
                                ignoreRecord: true,
                            )
                            ->validationMessages([
                                'required' => 'El nombre de la parada es obligatorio.',
                                'max' => 'El nombre no puede exceder los 255 caracteres.',
                                'unique' => 'Ya existe una parada registrada con este nombre.',
                            ]),

                        TextInput::make('reference_note')
                            ->label('Referencia')
                            ->placeholder('Ej. Frente a fuente luminosa, acera sur')
                            ->maxLength(500)
                            ->nullable()
                            ->validationMessages([
                                'max' => 'La referencia no puede exceder los 500 caracteres.',
                            ]),
                    ]),

                Section::make('Ubicación en Mapa')
                    ->description('Haga clic en el mapa, arrastre el marcador o ingrese las coordenadas exactas.')
                    ->schema([
                        PointMapPicker::make('coordinates')
                            ->label('Coordenadas de la parada')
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
                                'required' => 'Debe seleccionar la ubicación de la parada en el mapa.',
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

                TextColumn::make('reference_note')
                    ->label('Referencia')
                    ->searchable()
                    ->placeholder('Sin referencia')
                    ->limit(60),

                TextColumn::make('coordinates')
                    ->label('Coordenadas')
                    ->fontFamily(FontFamily::Mono)
                    ->state(static fn (Stop $record): string => ($record->lat !== null && $record->lng !== null)
                        ? sprintf('%.6f, %.6f', (float) $record->lat, (float) $record->lng)
                        : '—'),

                TextColumn::make('route_variants_count')
                    ->label('Variantes')
                    ->badge()
                    ->color('info')
                    ->sortable(),
            ])
            ->defaultSort('name')
            ->recordActions([
                EditAction::make()
                    ->label('Editar'),

                DeleteAction::make()
                    ->label('Eliminar'),
            ])
            ->toolbarActions([
                BulkActionGroup::make([
                    DeleteBulkAction::make()
                        ->label('Eliminar seleccionadas'),
                ]),
            ]);
    }

    public static function getPages(): array
    {
        return [
            'index' => ListStops::route('/'),
            'create' => CreateStop::route('/create'),
            'edit' => EditStop::route('/{record}/edit'),
        ];
    }
}
