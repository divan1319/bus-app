<?php

namespace App\Filament\Pages;

use App\Models\PointOfInterest;
use App\Models\Stop;
use App\Services\DataQualityService;
use BackedEnum;
use Filament\Notifications\Notification;
use Filament\Pages\Page;
use Filament\Support\Icons\Heroicon;
use UnitEnum;

class DataQualityPage extends Page
{
    protected static ?string $slug = 'data-quality';

    protected static string | UnitEnum | null $navigationGroup = 'Herramientas';

    protected static ?string $navigationLabel = 'Diagnóstico de Red';

    protected static ?string $title = 'Diagnóstico de Red';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedShieldCheck;

    protected static ?int $navigationSort = 3;

    protected string $view = 'filament.pages.data-quality-page';

    /**
     * @var array<string, mixed>
     */
    public array $report = [
        'routes_without_variants' => [],
        'variants_without_stops' => [],
        'short_or_sparse_variants' => [],
        'orphan_stops' => [],
        'misaligned_stops' => [],
        'summary' => [
            'routes_without_variants' => 0,
            'variants_without_stops' => 0,
            'short_or_sparse_variants' => 0,
            'orphan_stops' => 0,
            'misaligned_stops' => 0,
            'total_issues' => 0,
            'status' => 'ok',
        ],
    ];

    public string $lastAnalyzedAt = '';

    /**
     * @var array<string, array{label: string, lat: float, lng: float, kind: string}>
     */
    public array $places = [];

    public string $originKey = '';

    public string $destinationKey = '';

    public int $radiusMeters = 600;

    /**
     * @var array{available: bool, error: ?string, results: list<array<string, mixed>>, transfers: list<array<string, mixed>>}|null
     */
    public ?array $searchResult = null;

    public static function canAccess(): bool
    {
        return auth()->check();
    }

    public function mount(): void
    {
        $this->places = $this->loadPlaces();

        $keys = array_keys($this->places);
        if (count($keys) >= 2) {
            $this->originKey = $keys[0];
            $this->destinationKey = $keys[1];
        } elseif (count($keys) === 1) {
            $this->originKey = $keys[0];
            $this->destinationKey = $keys[0];
        }

        $this->runDiagnostics();
    }

    public function runDiagnostics(): void
    {
        $this->report = app(DataQualityService::class)->analyze();
        $this->lastAnalyzedAt = now()->format('H:i:s');
    }

    public function runRouteSearch(): void
    {
        if (! isset($this->places[$this->originKey]) || ! isset($this->places[$this->destinationKey])) {
            Notification::make()
                ->warning()
                ->title('Seleccione origen y destino')
                ->body('Debe elegir un origen y un destino válidos de la lista.')
                ->send();

            return;
        }

        $origin = $this->places[$this->originKey];
        $destination = $this->places[$this->destinationKey];
        $radius = max(100, min(5000, (int) $this->radiusMeters));

        $this->searchResult = app(DataQualityService::class)->testRouteSearch(
            $origin['lat'],
            $origin['lng'],
            $destination['lat'],
            $destination['lng'],
            $radius,
        );
    }

    /**
     * @return array<string, mixed>
     */
    protected function getViewData(): array
    {
        return [
            'directions' => config('transit.directions', [
                'outbound' => 'Ida',
                'inbound' => 'Vuelta',
                'loop' => 'Circuito',
            ]),
        ];
    }

    /**
     * @return array<string, array{label: string, lat: float, lng: float, kind: string}>
     */
    private function loadPlaces(): array
    {
        $places = [];

        $stops = Stop::query()->withCoordinates()->orderBy('name')->get();
        foreach ($stops as $stop) {
            if ($stop->lat === null || $stop->lng === null) {
                continue;
            }

            $places["stop:{$stop->id}"] = [
                'label' => "Parada · {$stop->name}",
                'lat' => (float) $stop->lat,
                'lng' => (float) $stop->lng,
                'kind' => 'stop',
            ];
        }

        $pois = PointOfInterest::query()->withCoordinates()->orderBy('name')->get();
        foreach ($pois as $poi) {
            if ($poi->lat === null || $poi->lng === null) {
                continue;
            }

            $places["poi:{$poi->id}"] = [
                'label' => "POI · {$poi->name}",
                'lat' => (float) $poi->lat,
                'lng' => (float) $poi->lng,
                'kind' => 'poi',
            ];
        }

        return $places;
    }
}
