<?php

namespace App\Filament\Widgets;

use App\Filament\Pages\LiveMonitorPage;
use App\Services\TelemetryMonitorService;
use Filament\Widgets\Concerns\CanPoll;
use Filament\Widgets\Widget;

class ActiveBusesTableWidget extends Widget
{
    use CanPoll;

    protected static ?bool $isLazyLoaded = false;

    protected static ?int $sort = 2;

    protected int | string | array $columnSpan = 'full';

    protected string $view = 'filament.widgets.active-buses-table-widget';

    protected function getPollingInterval(): ?string
    {
        return '10s';
    }

    /**
     * @return array<string, mixed>
     */
    protected function getViewData(): array
    {
        $snapshot = app(TelemetryMonitorService::class)->getSnapshot();
        $buses = is_array($snapshot['virtual_buses'] ?? null)
            ? $snapshot['virtual_buses']
            : (is_array($snapshot['buses'] ?? null) ? $snapshot['buses'] : []);

        return [
            'snapshot' => $snapshot,
            'visibleBuses' => array_slice($buses, 0, 10),
            'totalBuses' => count($buses),
            'totalRawSessions' => (int) ($snapshot['total_active_buses'] ?? count($buses)),
            'directions' => config('transit.directions', [
                'outbound' => 'Ida',
                'inbound' => 'Vuelta',
                'loop' => 'Circuito',
            ]),
            'monitorUrl' => LiveMonitorPage::getUrl(),
        ];
    }
}
