<?php

namespace App\Filament\Pages;

use App\Models\RouteVariant;
use App\Services\TelemetryMonitorService;
use BackedEnum;
use Filament\Pages\Page;
use Filament\Support\Icons\Heroicon;
use UnitEnum;

class LiveMonitorPage extends Page
{
    protected static string | UnitEnum | null $navigationGroup = 'Herramientas';

    protected static ?string $navigationLabel = 'Monitor en Vivo';

    protected static ?string $title = 'Monitor de Telemetría en Vivo';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedSignal;

    protected static ?int $navigationSort = 1;

    protected string $view = 'filament.pages.live-monitor-page';

    public int | string | null $selectedVariantId = null;

    public string $viewMode = 'clustered';

    /**
     * @var array{
     *     redis_available: bool,
     *     error: ?string,
     *     total_active_buses: int,
     *     total_virtual_buses: int,
     *     active_variants: int,
     *     buses: list<array<string, mixed>>,
     *     virtual_buses: list<array<string, mixed>>
     * }
     */
    public array $snapshot = [
        'redis_available' => true,
        'error' => null,
        'total_active_buses' => 0,
        'total_virtual_buses' => 0,
        'active_variants' => 0,
        'buses' => [],
        'virtual_buses' => [],
    ];

    /**
     * @var array{postgres: bool, redis: bool, go_api: bool}
     */
    public array $health = [
        'postgres' => true,
        'redis' => true,
        'go_api' => false,
    ];

    public string $lastRefreshedAt = '';

    /**
     * @var array<int, string>
     */
    public array $variantOptions = [];

    public function mount(): void
    {
        $requestedVariant = request()->query('variant');
        if (is_numeric($requestedVariant) && (int) $requestedVariant > 0) {
            $this->selectedVariantId = (int) $requestedVariant;
        }

        $this->variantOptions = $this->loadVariantOptions();
        $this->refreshSnapshot(dispatchEvent: false);
    }

    public function updatedSelectedVariantId(): void
    {
        $this->refreshSnapshot(dispatchEvent: true);
    }

    public function updatedViewMode(): void
    {
        if (! in_array($this->viewMode, ['clustered', 'raw'], true)) {
            $this->viewMode = 'clustered';
        }

        $this->dispatch(
            'live-buses-updated',
            buses: $this->activeBuses(),
            selectedVariantId: $this->resolvedVariantId(),
            viewMode: $this->viewMode,
        );
    }

    public function refreshNow(): void
    {
        $this->refreshSnapshot(dispatchEvent: true);
    }

    public function refreshSnapshot(bool $dispatchEvent = true): void
    {
        $service = app(TelemetryMonitorService::class);
        $variantId = $this->resolvedVariantId();

        $this->snapshot = $service->getSnapshot($variantId);
        $this->health = $service->checkHealth();
        $this->lastRefreshedAt = now()->format('H:i:s');

        if ($dispatchEvent) {
            $this->dispatch(
                'live-buses-updated',
                buses: $this->activeBuses(),
                selectedVariantId: $variantId,
                viewMode: $this->viewMode,
            );
        }
    }

    /**
     * @return list<array<string, mixed>>
     */
    public function activeBuses(): array
    {
        if ($this->viewMode === 'raw') {
            return is_array($this->snapshot['buses'] ?? null) ? $this->snapshot['buses'] : [];
        }

        return is_array($this->snapshot['virtual_buses'] ?? null)
            ? $this->snapshot['virtual_buses']
            : (is_array($this->snapshot['buses'] ?? null) ? $this->snapshot['buses'] : []);
    }

    public function resolvedVariantId(): ?int
    {
        if ($this->selectedVariantId === null || $this->selectedVariantId === '') {
            return null;
        }

        $id = (int) $this->selectedVariantId;

        return $id > 0 ? $id : null;
    }

    /**
     * @return array<string, mixed>
     */
    protected function getViewData(): array
    {
        return [
            'defaultLat' => (float) config('transit.default_lat', 13.6929),
            'defaultLng' => (float) config('transit.default_lng', -89.2182),
            'defaultZoom' => (int) config('transit.default_zoom', 13),
            'tileUrl' => (string) config('transit.tile_url', 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'),
            'tileAttribution' => (string) config(
                'transit.tile_attribution',
                '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors'
            ),
            'directions' => config('transit.directions', [
                'outbound' => 'Ida',
                'inbound' => 'Vuelta',
                'loop' => 'Circuito',
            ]),
            'routePolylines' => $this->loadActivePolylines(),
        ];
    }

    /**
     * @return array<int, string>
     */
    private function loadVariantOptions(): array
    {
        $directions = config('transit.directions', [
            'outbound' => 'Ida',
            'inbound' => 'Vuelta',
            'loop' => 'Circuito',
        ]);

        $variants = RouteVariant::query()
            ->with('route')
            ->where('is_active', true)
            ->orderBy('route_id')
            ->orderBy('id')
            ->get();

        $options = [];

        foreach ($variants as $variant) {
            $routeCode = $variant->route?->code ?? '?';
            $directionLabel = (string) ($directions[$variant->direction] ?? $variant->direction);

            $options[(int) $variant->id] = sprintf(
                '%s · %s — %s',
                $routeCode,
                $directionLabel,
                $variant->label,
            );
        }

        return $options;
    }

    /**
     * @return list<array{
     *     id: int,
     *     route_code: string,
     *     route_name: string,
     *     direction: string,
     *     direction_label: string,
     *     label: string,
     *     color_hex: string,
     *     coordinates: list<array{0: float, 1: float}>
     * }>
     */
    private function loadActivePolylines(): array
    {
        $directions = config('transit.directions', [
            'outbound' => 'Ida',
            'inbound' => 'Vuelta',
            'loop' => 'Circuito',
        ]);

        $variants = RouteVariant::query()
            ->with('route')
            ->withGeoJson()
            ->where('is_active', true)
            ->orderBy('route_id')
            ->orderBy('id')
            ->get();

        $polylines = [];

        foreach ($variants as $variant) {
            $routeCode = $variant->route?->code ?? '?';
            $routeName = $variant->route?->name ?? "Variante #{$variant->id}";
            $colorHex = $variant->route?->color_hex ?: '#1D4ED8';
            $directionLabel = (string) ($directions[$variant->direction] ?? $variant->direction);

            $coordinates = [];
            $geoJsonRaw = $variant->getAttribute('geom_geojson');

            if (is_string($geoJsonRaw) && $geoJsonRaw !== '') {
                $decoded = json_decode($geoJsonRaw, true);
                if (is_array($decoded) && ($decoded['type'] ?? null) === 'LineString' && is_array($decoded['coordinates'] ?? null)) {
                    foreach ($decoded['coordinates'] as $pair) {
                        if (is_array($pair) && count($pair) >= 2 && is_numeric($pair[0]) && is_numeric($pair[1])) {
                            $coordinates[] = [(float) $pair[0], (float) $pair[1]];
                        }
                    }
                }
            }

            $polylines[] = [
                'id' => (int) $variant->id,
                'route_code' => (string) $routeCode,
                'route_name' => (string) $routeName,
                'direction' => (string) $variant->direction,
                'direction_label' => $directionLabel,
                'label' => (string) $variant->label,
                'color_hex' => (string) $colorHex,
                'coordinates' => $coordinates,
            ];
        }

        return $polylines;
    }
}
