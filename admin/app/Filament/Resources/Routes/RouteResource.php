<?php

namespace App\Filament\Resources\Routes;

use App\Filament\Resources\Routes\Pages\CreateRoute;
use App\Filament\Resources\Routes\Pages\EditRoute;
use App\Filament\Resources\Routes\Pages\ListRoutes;
use App\Filament\Resources\Routes\RelationManagers\VariantsRelationManager;
use App\Models\Route;
use App\Services\GeoJsonTransitService;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Actions\BulkActionGroup;
use Filament\Actions\DeleteAction;
use Filament\Actions\DeleteBulkAction;
use Filament\Actions\EditAction;
use Filament\Forms\Components\ColorPicker;
use Filament\Forms\Components\Textarea;
use Filament\Forms\Components\TextInput;
use Filament\Forms\Components\Toggle;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\ColorColumn;
use Filament\Tables\Columns\IconColumn;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\TernaryFilter;
use Filament\Tables\Table;
use Symfony\Component\HttpFoundation\StreamedResponse;
use UnitEnum;

class RouteResource extends Resource
{
    protected static ?string $model = Route::class;

    protected static string | UnitEnum | null $navigationGroup = 'Transporte';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedMap;

    protected static ?int $navigationSort = 1;

    protected static ?string $modelLabel = 'Ruta';

    protected static ?string $pluralModelLabel = 'Rutas';

    protected static ?string $navigationLabel = 'Rutas';

    protected static ?string $recordTitleAttribute = 'name';

    public static function form(Schema $schema): Schema
    {
        return $schema
            ->components([
                Section::make('Información de la Ruta')
                    ->description('Datos generales e identificador visual de la ruta de transporte público.')
                    ->columns(2)
                    ->schema([
                        TextInput::make('code')
                            ->label('Código')
                            ->placeholder('Ej. 101-A, 44')
                            ->required()
                            ->maxLength(32)
                            ->unique(
                                table: 'transit.routes',
                                column: 'code',
                                ignoreRecord: true,
                            )
                            ->validationMessages([
                                'required' => 'El código de la ruta es obligatorio.',
                                'max' => 'El código no puede exceder los 32 caracteres.',
                                'unique' => 'Ya existe una ruta registrada con este código.',
                            ]),

                        TextInput::make('name')
                            ->label('Nombre')
                            ->placeholder('Ej. Ruta 101-A — Santa Tecla / Centro')
                            ->required()
                            ->maxLength(255)
                            ->validationMessages([
                                'required' => 'El nombre de la ruta es obligatorio.',
                                'max' => 'El nombre no puede exceder los 255 caracteres.',
                            ]),

                        ColorPicker::make('color_hex')
                            ->label('Color en mapa')
                            ->required()
                            ->regex('/^#[0-9A-Fa-f]{6}$/')
                            ->default('#1D4ED8')
                            ->validationMessages([
                                'required' => 'El color de la ruta es obligatorio.',
                                'regex' => 'El color debe tener un formato hexadecimal válido (#RRGGBB).',
                            ]),

                        Toggle::make('is_active')
                            ->label('Ruta activa')
                            ->helperText('Las rutas inactivas no se muestran en los listados activos.')
                            ->default(true)
                            ->inline(false),

                        Textarea::make('description')
                            ->label('Descripción')
                            ->placeholder('Recorrido general, zonas atendidas o notas operativas...')
                            ->rows(3)
                            ->nullable()
                            ->columnSpanFull(),
                    ]),
            ]);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->columns([
                ColorColumn::make('color_hex')
                    ->label('Color')
                    ->copyable()
                    ->copyMessage('Color copiado al portapapeles'),

                TextColumn::make('code')
                    ->label('Código')
                    ->badge()
                    ->searchable()
                    ->sortable(),

                TextColumn::make('name')
                    ->label('Nombre')
                    ->searchable()
                    ->sortable(),

                TextColumn::make('variants_count')
                    ->counts('variants')
                    ->label('Variantes')
                    ->badge()
                    ->color('info')
                    ->sortable(),

                IconColumn::make('is_active')
                    ->label('Activa')
                    ->boolean()
                    ->sortable(),

                TextColumn::make('updated_at')
                    ->label('Actualizado')
                    ->dateTime('d/m/Y H:i')
                    ->sortable(),
            ])
            ->defaultSort('code')
            ->filters([
                TernaryFilter::make('is_active')
                    ->label('Estado')
                    ->placeholder('Todas')
                    ->trueLabel('Activas')
                    ->falseLabel('Inactivas'),
            ])
            ->recordActions([
                EditAction::make()
                    ->label('Editar'),

                Action::make('export_geojson')
                    ->label('Exportar GeoJSON')
                    ->icon(Heroicon::OutlinedArrowDownTray)
                    ->color('gray')
                    ->action(static function (Route $record): StreamedResponse {
                        $collection = app(GeoJsonTransitService::class)->exportRoutes((int) $record->getKey());
                        $payload = json_encode(
                            $collection,
                            JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR,
                        );

                        $safeCode = preg_replace('/[^A-Za-z0-9._-]+/', '-', trim((string) $record->code)) ?: (string) $record->getKey();
                        $filename = "ruta-{$safeCode}.geojson";

                        return response()->streamDownload(
                            static function () use ($payload): void {
                                echo $payload;
                            },
                            $filename,
                            [
                                'Content-Type' => 'application/geo+json; charset=utf-8',
                            ],
                        );
                    }),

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

    public static function getRelations(): array
    {
        return [
            VariantsRelationManager::class,
        ];
    }

    public static function getPages(): array
    {
        return [
            'index' => ListRoutes::route('/'),
            'create' => CreateRoute::route('/create'),
            'edit' => EditRoute::route('/{record}/edit'),
        ];
    }
}
