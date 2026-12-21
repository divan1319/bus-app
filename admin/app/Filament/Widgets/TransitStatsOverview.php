<?php

namespace App\Filament\Widgets;

use App\Filament\Pages\LiveMonitorPage;
use App\Models\PointOfInterest;
use App\Models\Route;
use App\Models\RouteVariant;
use App\Models\Stop;
use App\Services\TelemetryMonitorService;
use Filament\Support\Icons\Heroicon;
use Filament\Widgets\StatsOverviewWidget;
use Filament\Widgets\StatsOverviewWidget\Stat;

class TransitStatsOverview extends StatsOverviewWidget
{
    protected static ?bool $isLazyLoaded = false;

    protected ?string $pollingInterval = '10s';

    protected static ?int $sort = 1;

    /**
     * @return array<Stat>
     */
    protected function getStats(): array
    {
        $activeRoutes = Route::query()->where('is_active', true)->count();
        $totalRoutes = Route::query()->count();

        $activeVariants = RouteVariant::query()->where('is_active', true)->count();
        $totalVariants = RouteVariant::query()->count();

        $stopsCount = Stop::query()->count();
        $poisCount = PointOfInterest::query()->count();

        $snapshot = app(TelemetryMonitorService::class)->getSnapshot();
        $redisAvailable = (bool) ($snapshot['redis_available'] ?? false);
        $rawBuses = (int) ($snapshot['total_active_buses'] ?? 0);
        $virtualBuses = (int) ($snapshot['total_virtual_buses'] ?? $rawBuses);
        $activeTelemetryVariants = (int) ($snapshot['active_variants'] ?? 0);

        $liveBusStat = $redisAvailable
            ? Stat::make('Buses en vivo', $virtualBuses)
                ->description(
                    $rawBuses > 0
                        ? "Redis conectado · {$rawBuses} sesión(es) en {$activeTelemetryVariants} variante(s)"
                        : 'Redis conectado · Sin transmisión activa'
                )
                ->descriptionIcon(Heroicon::OutlinedSignal)
                ->color($virtualBuses > 0 ? 'success' : 'gray')
                ->url(LiveMonitorPage::getUrl())
            : Stat::make('Buses en vivo', '—')
                ->description('Redis no disponible')
                ->descriptionIcon(Heroicon::OutlinedSignalSlash)
                ->color('warning')
                ->url(LiveMonitorPage::getUrl());

        return [
            Stat::make('Rutas activas', $activeRoutes)
                ->description("{$totalRoutes} rutas registradas")
                ->descriptionIcon(Heroicon::OutlinedMap)
                ->color('primary'),

            Stat::make('Variantes activas', $activeVariants)
                ->description("{$totalVariants} variantes registradas")
                ->descriptionIcon(Heroicon::OutlinedArrowsRightLeft)
                ->color('info'),

            Stat::make('Paradas', $stopsCount)
                ->description('Georreferenciadas en PostGIS')
                ->descriptionIcon(Heroicon::OutlinedMapPin)
                ->color('gray'),

            Stat::make('Puntos de Interés', $poisCount)
                ->description('Referencias de destino en San Salvador')
                ->descriptionIcon(Heroicon::OutlinedGlobeAmericas)
                ->color('gray'),

            $liveBusStat,
        ];
    }
}
