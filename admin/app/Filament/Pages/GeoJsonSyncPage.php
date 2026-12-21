<?php

namespace App\Filament\Pages;

use App\Models\PointOfInterest;
use App\Models\Route;
use App\Models\RouteVariant;
use App\Models\Stop;
use App\Services\GeoJsonTransitService;
use BackedEnum;
use Filament\Forms\Components\FileUpload;
use Filament\Forms\Components\Radio;
use Filament\Forms\Components\Textarea;
use Filament\Notifications\Notification;
use Filament\Pages\Page;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Illuminate\Support\Facades\Storage;
use InvalidArgumentException;
use Livewire\Features\SupportFileUploads\TemporaryUploadedFile;
use Symfony\Component\HttpFoundation\StreamedResponse;
use Throwable;
use UnitEnum;

/**
 * @property-read Schema $form
 */
class GeoJsonSyncPage extends Page
{
    protected static string | UnitEnum | null $navigationGroup = 'Herramientas';

    protected static ?string $navigationLabel = 'Importar / Exportar GeoJSON';

    protected static ?string $title = 'Sincronización GeoJSON';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedArrowsUpDown;

    protected static ?int $navigationSort = 2;

    protected string $view = 'filament.pages.geo-json-sync-page';

    public static function canAccess(): bool
    {
        $user = auth()->user();

        return $user !== null && $user->canManageTransit();
    }

    public function canImport(): bool
    {
        $user = auth()->user();

        return $user !== null && $user->canImportGeoJson();
    }

    /**
     * @var array<string, mixed> | null
     */
    public ?array $data = [];

    /**
     * @var array{type: string, message: string, counts: array<string, int>, imported_at: string} | null
     */
    public ?array $lastImportSummary = null;

    public function mount(): void
    {
        $this->form->fill([
            'import_type' => 'routes',
            'geojson_file' => null,
            'geojson_text' => '',
        ]);
    }

    public function form(Schema $schema): Schema
    {
        return $schema
            ->components([
                Radio::make('import_type')
                    ->label('Tipo de archivo GeoJSON')
                    ->options([
                        'routes' => 'Rutas, variantes y paradas',
                        'pois' => 'Puntos de interés',
                    ])
                    ->descriptions([
                        'routes' => 'FeatureCollection de LineString con propiedades de ruta, variante y paradas ordenadas.',
                        'pois' => 'FeatureCollection de Point con nombre y categoría de cada punto de interés.',
                    ])
                    ->default('routes')
                    ->required()
                    ->columns(2),

                FileUpload::make('geojson_file')
                    ->label('Archivo GeoJSON (.geojson o .json)')
                    ->storeFiles(false)
                    ->maxSize(10240)
                    ->helperText('Puedes subir un archivo .geojson/.json (máx. 10 MB) o pegar el contenido en el campo inferior.'),

                Textarea::make('geojson_text')
                    ->label('O pegar GeoJSON directamente')
                    ->rows(10)
                    ->placeholder('{"type": "FeatureCollection", "features": [...]}')
                    ->helperText('Si subes un archivo y además pegas texto, se importará el archivo subido.'),
            ])
            ->statePath('data');
    }

    public function importGeoJson(GeoJsonTransitService $service): void
    {
        abort_unless($this->canImport(), 403, 'Solo un Super Admin puede importar archivos GeoJSON.');

        $state = $this->form->getState();

        $importType = (string) ($state['import_type'] ?? 'routes');
        $jsonContent = $this->extractGeoJsonContent(
            $state['geojson_file'] ?? null,
            (string) ($state['geojson_text'] ?? ''),
        );

        if ($jsonContent === null || trim($jsonContent) === '') {
            Notification::make()
                ->title('Contenido GeoJSON requerido')
                ->body('Sube un archivo .geojson/.json o pega un FeatureCollection GeoJSON válido antes de importar.')
                ->danger()
                ->send();

            return;
        }

        try {
            if ($importType === 'pois') {
                $counts = $service->importPois($jsonContent);
                $message = sprintf(
                    'Se procesaron %d puntos de interés correctamente.',
                    $counts['pois'],
                );
            } else {
                $counts = $service->importRoutes($jsonContent);
                $message = sprintf(
                    'Se procesaron %d rutas, %d variantes, %d paradas y %d asignaciones de paradas.',
                    $counts['routes'],
                    $counts['variants'],
                    $counts['stops'],
                    $counts['variant_stops'],
                );
            }
        } catch (InvalidArgumentException $e) {
            Notification::make()
                ->title('Error al importar GeoJSON')
                ->body($e->getMessage())
                ->danger()
                ->send();

            return;
        }

        $this->lastImportSummary = [
            'type' => $importType,
            'message' => $message,
            'counts' => $counts,
            'imported_at' => now()->format('d/m/Y H:i:s'),
        ];

        $this->form->fill([
            'import_type' => $importType,
            'geojson_file' => null,
            'geojson_text' => '',
        ]);

        Notification::make()
            ->title('Importación completada')
            ->body($message)
            ->success()
            ->send();
    }

    public function exportRoutes(GeoJsonTransitService $service): StreamedResponse
    {
        $payload = json_encode(
            $service->exportRoutes(),
            JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR
        );

        return response()->streamDownload(
            static function () use ($payload): void {
                echo $payload;
            },
            'san_salvador_routes.geojson',
            ['Content-Type' => 'application/geo+json; charset=UTF-8'],
        );
    }

    public function exportPois(GeoJsonTransitService $service): StreamedResponse
    {
        $payload = json_encode(
            $service->exportPois(),
            JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR
        );

        return response()->streamDownload(
            static function () use ($payload): void {
                echo $payload;
            },
            'san_salvador_pois.geojson',
            ['Content-Type' => 'application/geo+json; charset=UTF-8'],
        );
    }

    /**
     * @return array<string, mixed>
     */
    protected function getViewData(): array
    {
        return [
            'counts' => [
                'routes' => Route::query()->count(),
                'variants' => RouteVariant::query()->count(),
                'stops' => Stop::query()->count(),
                'pois' => PointOfInterest::query()->count(),
            ],
        ];
    }

    private function extractGeoJsonContent(mixed $uploadedFile, string $pastedText): ?string
    {
        if (is_array($uploadedFile)) {
            $uploadedFile = reset($uploadedFile) ?: null;
        }

        if ($uploadedFile instanceof TemporaryUploadedFile) {
            try {
                return (string) $uploadedFile->get();
            } catch (Throwable) {
                return null;
            }
        }

        if (is_string($uploadedFile) && trim($uploadedFile) !== '') {
            foreach (['local', 'public'] as $disk) {
                try {
                    if (Storage::disk($disk)->exists($uploadedFile)) {
                        return (string) Storage::disk($disk)->get($uploadedFile);
                    }
                } catch (Throwable) {
                    // Try next disk
                }
            }
        }

        $trimmed = trim($pastedText);

        return $trimmed !== '' ? $trimmed : null;
    }
}
