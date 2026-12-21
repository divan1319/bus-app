<?php

namespace App\Filament\Forms\Components;

use Closure;
use Filament\Forms\Components\Field;

class PointMapPicker extends Field
{
    protected string $view = 'filament.forms.components.point-map-picker';

    protected float | Closure | null $defaultLat = null;

    protected float | Closure | null $defaultLng = null;

    protected int | Closure | null $defaultZoom = null;

    protected string | Closure $height = '360px';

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

        return filled($evaluated) ? (string) $evaluated : '360px';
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
