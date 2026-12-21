<?php

namespace App\Filament\Resources\RouteVariants;

use App\Filament\Forms\Components\LineStringMapPicker;
use App\Filament\Resources\RouteVariants\Pages\CreateRouteVariant;
use App\Filament\Resources\RouteVariants\Pages\EditRouteVariant;
use App\Filament\Resources\RouteVariants\Pages\ListRouteVariants;
use App\Models\Route;
use App\Models\RouteVariant;
use App\Models\Stop;
use App\Services\PostgisGeometryService;
use BackedEnum;
use Closure;
use Filament\Actions\BulkActionGroup;
use Filament\Actions\DeleteAction;
use Filament\Actions\DeleteBulkAction;
use Filament\Actions\EditAction;
use Filament\Forms\Components\Repeater;
use Filament\Forms\Components\Select;
use Filament\Forms\Components\TextInput;
use Filament\Forms\Components\Toggle;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Components\Utilities\Get;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\IconColumn;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Filters\TernaryFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rules\Unique;
use InvalidArgumentException;
use UnitEnum;

class RouteVariantResource extends Resource
{
    protected static ?string $model = RouteVariant::class;

    protected static string | UnitEnum | null $navigationGroup = 'Transporte';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedArrowsRightLeft;

    protected static ?int $navigationSort = 2;

    protected static ?string $modelLabel = 'Variante de Ruta';

    protected static ?string $pluralModelLabel = 'Variantes de Ruta';

    protected static ?string $navigationLabel = 'Variantes de Ruta';

    protected static ?string $recordTitleAttribute = 'label';

    /**
     * @return Builder<RouteVariant>
     */
    public static function getEloquentQuery(): Builder
    {
        return parent::getEloquentQuery()
            ->with('route')
            ->withGeoJson()
            ->withCount('orderedStops');
    }

    public static function form(Schema $schema): Schema
    {
        return $schema
            ->components([
                Section::make('Información de la Variante')
                    ->description('Asocie la variante a una ruta, defina su sentido y su etiqueta descriptiva.')
                    ->columns(2)
                    ->schema([
                        Select::make('route_id')
                            ->label('Ruta')
                            ->placeholder('Seleccione una ruta')
                            ->relationship(name: 'route', titleAttribute: 'name')
                            ->getOptionLabelFromRecordUsing(static fn (Route $record): string => "{$record->code} — {$record->name}")
                            ->searchable(['code', 'name'])
                            ->preload()
                            ->live()
                            ->required()
                            ->validationMessages([
                                'required' => 'Debe seleccionar una ruta.',
                            ]),

                        Select::make('direction')
                            ->label('Sentido')
                            ->placeholder('Seleccione un sentido')
                            ->options(static fn (): array => (array) config('transit.directions', []))
                            ->required()
                            ->unique(
                                table: 'transit.route_variants',
                                column: 'direction',
                                ignoreRecord: true,
                                modifyRuleUsing: static function (Unique $rule, Get $get): Unique {
                                    $routeId = $get('route_id');

                                    return filled($routeId)
                                        ? $rule->where('route_id', (int) $routeId)
                                        : $rule->where('route_id', -1);
                                },
                            )
                            ->validationMessages([
                                'required' => 'Debe seleccionar un sentido.',
                                'unique' => 'Ya existe una variante con este sentido para la ruta seleccionada.',
                            ]),

                        TextInput::make('label')
                            ->label('Etiqueta del recorrido')
                            ->placeholder('Ej. Santa Tecla → Centro Histórico')
                            ->required()
                            ->maxLength(255)
                            ->validationMessages([
                                'required' => 'La etiqueta del recorrido es obligatoria.',
                                'max' => 'La etiqueta no puede exceder los 255 caracteres.',
                            ]),

                        Toggle::make('is_active')
                            ->label('Variante activa')
                            ->helperText('Las variantes inactivas se ocultan de la app y del monitor en vivo.')
                            ->default(true)
                            ->inline(false),
                    ]),

                Section::make('Trazo en Mapa')
                    ->description('Dibuje los vértices del recorrido sobre el mapa o pegue un GeoJSON LineString válido.')
                    ->schema([
                        LineStringMapPicker::make('geom_geojson')
                            ->label('Trayectoria de la variante (GeoJSON LineString)')
                            ->defaultCenter(
                                (float) config('transit.default_lat', 13.6929),
                                (float) config('transit.default_lng', -89.2182),
                            )
                            ->defaultZoom((int) config('transit.default_zoom', 13))
                            ->height('440px')
                            ->routeColor(static function (Get $get, ?RouteVariant $record): string {
                                $routeId = $get('route_id');

                                if ($record?->route !== null && filled($routeId) && (int) $record->route_id === (int) $routeId) {
                                    return trim((string) $record->route->color_hex) ?: '#1D4ED8';
                                }

                                if (filled($routeId)) {
                                    $color = Route::query()
                                        ->whereKey((int) $routeId)
                                        ->value('color_hex');

                                    if (is_string($color) && trim($color) !== '') {
                                        return trim($color);
                                    }
                                }

                                return '#1D4ED8';
                            })
                            ->referenceStops(static function (?RouteVariant $record): array {
                                if (! $record instanceof RouteVariant || ! $record->exists || $record->getKey() === null) {
                                    return [];
                                }

                                $rows = DB::connection('transit')->select(
                                    <<<'SQL'
                                    SELECT
                                        s.name,
                                        ST_Y(s.geom) AS lat,
                                        ST_X(s.geom) AS lng,
                                        rvs.sequence_order
                                    FROM route_variant_stops rvs
                                    INNER JOIN stops s ON s.id = rvs.stop_id
                                    WHERE rvs.route_variant_id = ?
                                    ORDER BY rvs.sequence_order ASC
                                    SQL,
                                    [(int) $record->getKey()],
                                );

                                return array_map(
                                    static fn (object $row): array => [
                                        'name' => (string) $row->name,
                                        'lat' => (float) $row->lat,
                                        'lng' => (float) $row->lng,
                                        'sequence_order' => (int) $row->sequence_order,
                                    ],
                                    $rows,
                                );
                            })
                            ->required()
                            ->rule(static function (): Closure {
                                return static function (string $attribute, mixed $value, Closure $fail): void {
                                    if (! is_string($value) && ! is_array($value)) {
                                        $fail('La trayectoria debe ser un GeoJSON LineString válido.');

                                        return;
                                    }

                                    try {
                                        app(PostgisGeometryService::class)->normalizeLineStringGeoJson($value);
                                    } catch (InvalidArgumentException $exception) {
                                        $fail($exception->getMessage());
                                    }
                                };
                            })
                            ->validationMessages([
                                'required' => 'Debe trazar o ingresar una trayectoria GeoJSON LineString válida.',
                            ]),
                    ]),

                Section::make('Secuencia de Paradas')
                    ->description('Arrastre los elementos para definir el orden exacto de las paradas del recorrido.')
                    ->schema([
                        Repeater::make('stop_assignments')
                            ->label('Paradas en orden de recorrido')
                            ->reorderable()
                            ->defaultItems(0)
                            ->addActionLabel('Agregar parada')
                            ->schema([
                                Select::make('stop_id')
                                    ->label('Parada')
                                    ->placeholder('Buscar o seleccionar una parada...')
                                    ->options(static fn (): array => Stop::query()->orderBy('name')->pluck('name', 'id')->all())
                                    ->searchable()
                                    ->preload()
                                    ->required()
                                    ->validationMessages([
                                        'required' => 'Debe seleccionar una parada.',
                                    ])
                                    ->createOptionModalHeading('Crear nueva parada')
                                    ->createOptionForm([
                                        TextInput::make('name')
                                            ->label('Nombre de la parada')
                                            ->placeholder('Ej. Plaza Salvador del Mundo')
                                            ->required()
                                            ->maxLength(255)
                                            ->unique(table: 'transit.stops', column: 'name')
                                            ->validationMessages([
                                                'required' => 'El nombre de la parada es obligatorio.',
                                                'unique' => 'Ya existe una parada registrada con este nombre.',
                                                'max' => 'El nombre no puede exceder los 255 caracteres.',
                                            ]),

                                        TextInput::make('reference_note')
                                            ->label('Referencia')
                                            ->placeholder('Ej. Acera norte, frente a monumento')
                                            ->maxLength(500)
                                            ->nullable(),

                                        TextInput::make('lat')
                                            ->label('Latitud')
                                            ->numeric()
                                            ->required()
                                            ->minValue(-90)
                                            ->maxValue(90)
                                            ->default((float) config('transit.default_lat', 13.6929))
                                            ->validationMessages([
                                                'required' => 'La latitud es obligatoria.',
                                                'numeric' => 'La latitud debe ser un número válido.',
                                                'min' => 'La latitud debe estar entre -90 y 90.',
                                                'max' => 'La latitud debe estar entre -90 y 90.',
                                            ]),

                                        TextInput::make('lng')
                                            ->label('Longitud')
                                            ->numeric()
                                            ->required()
                                            ->minValue(-180)
                                            ->maxValue(180)
                                            ->default((float) config('transit.default_lng', -89.2182))
                                            ->validationMessages([
                                                'required' => 'La longitud es obligatoria.',
                                                'numeric' => 'La longitud debe ser un número válido.',
                                                'min' => 'La longitud debe estar entre -180 y 180.',
                                                'max' => 'La longitud debe estar entre -180 y 180.',
                                            ]),
                                    ])
                                    ->createOptionUsing(static function (array $data): int {
                                        $stop = Stop::query()->create([
                                            'name' => trim((string) $data['name']),
                                            'reference_note' => (string) ($data['reference_note'] ?? ''),
                                            'geom' => app(PostgisGeometryService::class)->pointToEwkb(
                                                (float) $data['lat'],
                                                (float) $data['lng'],
                                            ),
                                        ]);

                                        return (int) $stop->getKey();
                                    }),
                            ]),
                    ]),
            ]);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->columns([
                TextColumn::make('route.code')
                    ->label('Ruta')
                    ->badge()
                    ->searchable()
                    ->sortable(),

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

                TextColumn::make('length_meters')
                    ->label('Longitud')
                    ->state(static fn (RouteVariant $record): string => number_format(((float) ($record->length_meters ?? 0)) / 1000, 2) . ' km')
                    ->sortable(query: static fn (Builder $query, string $direction): Builder => $query->orderByRaw(
                        'ST_Length(route_variants.geom::geography) ' . ($direction === 'desc' ? 'DESC' : 'ASC')
                    )),

                TextColumn::make('point_count')
                    ->label('Vértices')
                    ->numeric()
                    ->alignEnd()
                    ->sortable(query: static fn (Builder $query, string $direction): Builder => $query->orderByRaw(
                        'ST_NPoints(route_variants.geom) ' . ($direction === 'desc' ? 'DESC' : 'ASC')
                    )),

                TextColumn::make('ordered_stops_count')
                    ->label('Paradas')
                    ->badge()
                    ->color('gray')
                    ->alignEnd(),

                IconColumn::make('is_active')
                    ->label('Activa')
                    ->boolean()
                    ->sortable(),
            ])
            ->defaultSort('id')
            ->filters([
                SelectFilter::make('route_id')
                    ->label('Ruta')
                    ->placeholder('Todas las rutas')
                    ->relationship('route', 'name')
                    ->getOptionLabelFromRecordUsing(static fn (Route $record): string => "{$record->code} — {$record->name}")
                    ->searchable()
                    ->preload(),

                SelectFilter::make('direction')
                    ->label('Sentido')
                    ->placeholder('Todos los sentidos')
                    ->options(static fn (): array => (array) config('transit.directions', [])),

                TernaryFilter::make('is_active')
                    ->label('Estado')
                    ->placeholder('Todas')
                    ->trueLabel('Activas')
                    ->falseLabel('Inactivas'),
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
                        ->label('Eliminar seleccionadas'),
                ]),
            ]);
    }

    public static function getPages(): array
    {
        return [
            'index' => ListRouteVariants::route('/'),
            'create' => CreateRouteVariant::route('/create'),
            'edit' => EditRouteVariant::route('/{record}/edit'),
        ];
    }
}
