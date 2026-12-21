<?php

namespace App\Filament\Forms\Components;

use Closure;
use Filament\Forms\Components\Field;

class LineStringMapPicker extends Field
{
    protected string $view = 'filament.forms.components.line-string-map-picker';

    protected float | Closure | null $defaultLat = null;

    protected float | Closure | null $defaultLng = null;

    protected int | Closure | null $defaultZoom = null;

    protected string | Closure $height = '440px';

    protected string | Closure | null $routeColor = '#1D4ED8';

    /**
     * @var array<int, array{name: string, lat: float, lng: float, sequence_order?: ?int}> | Closure
     */
    protected array | Closure $referenceStops = [];

    public function defaultCenter(float | Closure $lat, float | Closure $lng): static
    {
        $this->defaultLat = $lat;
        $this->defaultLng = $lng;

        return $this;
    }

    public function defaultZoom(int | Closure $zoom): static
    {
        $this->defaultZoom = $zoom;

        return $this;
    }

    public function height(string | Closure $height): static
    {
        $this->height = $height;

        return $this;
    }

    public function routeColor(string | Closure | null $color): static
    {
        $this->routeColor = $color;

        return $this;
    }

    /**
     * @param  array<int, array{name: string, lat: float, lng: float, sequence_order?: ?int}> | Closure  $stops
     */
    public function referenceStops(array | Closure $stops): static
    {
        $this->referenceStops = $stops;

        return $this;
    }

    public function getDefaultLat(): float
    {
        $evaluated = $this->evaluate($this->defaultLat);

        return $evaluated !== null
            ? (float) $evaluated
            : (float) config('transit.default_lat', 13.6929);
    }

    public function getDefaultLng(): float
    {
        $evaluated = $this->evaluate($this->defaultLng);

        return $evaluated !== null
            ? (float) $evaluated
            : (float) config('transit.default_lng', -89.2182);
    }

    public function getDefaultZoom(): int
    {
        $evaluated = $this->evaluate($this->defaultZoom);

        return $evaluated !== null
            ? (int) $evaluated
            : (int) config('transit.default_zoom', 13);
    }

    public function getHeight(): string
    {
        $evaluated = $this->evaluate($this->height);

        return filled($evaluated) ? (string) $evaluated : '440px';
    }

    public function getRouteColor(): string
    {
        $evaluated = $this->evaluate($this->routeColor);

        if (is_string($evaluated)) {
            $trimmed = trim($evaluated);
            if (preg_match('/^#[0-9A-Fa-f]{6}$/', $trimmed) === 1) {
                return strtoupper($trimmed);
            }
        }

        return '#1D4ED8';
    }

    /**
     * @return list<array{name: string, lat: float, lng: float, sequence_order: ?int}>
     */
    public function getReferenceStops(): array
    {
        $evaluated = $this->evaluate($this->referenceStops);

        if (! is_array($evaluated)) {
            return [];
        }

        $stops = [];

        foreach ($evaluated as $stop) {
            if (! is_array($stop)) {
                continue;
            }

            if (! isset($stop['lat'], $stop['lng']) || ! is_numeric($stop['lat']) || ! is_numeric($stop['lng'])) {
                continue;
            }

            $stops[] = [
                'name' => (string) ($stop['name'] ?? ''),
                'lat' => (float) $stop['lat'],
                'lng' => (float) $stop['lng'],
                'sequence_order' => isset($stop['sequence_order']) && is_numeric($stop['sequence_order'])
                    ? (int) $stop['sequence_order']
                    : null,
            ];
        }

        return $stops;
    }

    public function getTileUrl(): string
    {
        return (string) config('transit.tile_url', 'https://tile.openstreetmap.org/{z}/{x}/{y}.png');
    }

    public function getTileAttribution(): string
    {
        return (string) config(
            'transit.tile_attribution',
            '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors'
        );
    }
}
