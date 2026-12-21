@php
    $pollingInterval = $this->getPollingInterval();
@endphp

<x-filament-widgets::widget
    :attributes="
        (new \Filament\Support\View\ComponentAttributeBag)
            ->merge([
                'wire:poll.' . $pollingInterval => $pollingInterval ? true : null,
            ], escape: false)
    "
>
    @assets
        <style>
        .ba-wi-header {
            display: flex;
            flex-wrap: wrap;
            align-items: center;
            justify-content: space-between;
            gap: 0.75rem;
            margin-bottom: 0.75rem;
        }
        .ba-wi-warn {
            border-radius: 0.625rem;
            border: 1px solid rgba(217, 119, 6, 0.45);
            background: rgba(245, 158, 11, 0.12);
            padding: 0.75rem 1rem;
            color: #92400e;
            font-size: 0.875rem;
        }
        .dark .ba-wi-warn {
            border-color: rgba(251, 191, 36, 0.35);
            background: rgba(245, 158, 11, 0.16);
            color: #fde68a;
        }
        .ba-wi-table-wrap {
            width: 100%;
            overflow-x: auto;
        }
        .ba-wi-table {
            width: 100%;
            border-collapse: collapse;
            font-size: 0.875rem;
        }
        .ba-wi-table th {
            text-align: left;
            padding: 0.5rem 0.75rem;
            font-size: 0.75rem;
            font-weight: 600;
            text-transform: uppercase;
            letter-spacing: 0.03em;
            opacity: 0.72;
            border-bottom: 1px solid rgba(15, 23, 42, 0.12);
            white-space: nowrap;
        }
        .dark .ba-wi-table th {
            border-bottom-color: rgba(255, 255, 255, 0.1);
        }
        .ba-wi-table td {
            padding: 0.5rem 0.75rem;
            border-bottom: 1px solid rgba(15, 23, 42, 0.08);
            vertical-align: middle;
        }
        .dark .ba-wi-table td {
            border-bottom-color: rgba(255, 255, 255, 0.07);
        }
        .ba-wi-pill {
            display: inline-flex;
            align-items: center;
            padding: 0.15rem 0.5rem;
            border-radius: 9999px;
            color: #ffffff;
            font-size: 0.75rem;
            font-weight: 700;
        }
        .ba-wi-mono {
            font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
            font-size: 0.8125rem;
        }
        .ba-wi-empty {
            padding: 1.25rem 0.5rem;
            text-align: center;
            font-size: 0.875rem;
            opacity: 0.78;
        }
        </style>
    @endassets

    <x-filament::section>
        <div class="ba-wi-header">
            <div>
                <h2 style="font-size: 1rem; font-weight: 600; margin: 0;">
                    Buses en Vivo
                </h2>
                <p style="font-size: 0.8125rem; opacity: 0.72; margin: 0.125rem 0 0 0;">
                    Buses virtuales agrupados desde Redis ({{ $totalRawSessions ?? $totalBuses }} sesión(es) activa(s) · cada 10s).
                </p>
            </div>

            <div style="display: flex; align-items: center; gap: 0.5rem;">
                <x-filament::badge :color="$snapshot['redis_available'] ? 'success' : 'warning'">
                    {{ $snapshot['redis_available'] ? 'Redis conectado' : 'Redis sin conexión' }}
                </x-filament::badge>

                <x-filament::button
                    tag="a"
                    :href="$monitorUrl"
                    size="sm"
                    color="primary"
                    icon="heroicon-o-signal"
                >
                    Abrir Monitor en Vivo
                </x-filament::button>
            </div>
        </div>

        @if (! $snapshot['redis_available'])
            <div class="ba-wi-warn" role="alert">
                Redis de telemetría no está disponible en este momento. Verifica el servicio para visualizar buses en vivo.
            </div>
        @elseif ($totalBuses === 0)
            <div class="ba-wi-empty">
                No hay buses transmitiendo telemetría en este momento.
            </div>
        @else
            <div class="ba-wi-table-wrap">
                <table class="ba-wi-table">
                    <thead>
                        <tr>
                            <th>Unidad</th>
                            <th>Ruta y sentido</th>
                            <th>Confianza</th>
                            <th>Velocidad</th>
                            <th>Rumbo</th>
                            <th>Última señal</th>
                            <th>TTL</th>
                        </tr>
                    </thead>
                    <tbody>
                        @php
                            $confidenceMeta = [
                                'high' => ['label' => 'Alta', 'color' => 'success'],
                                'medium' => ['label' => 'Media', 'color' => 'warning'],
                                'low' => ['label' => 'Baja', 'color' => 'gray'],
                            ];
                        @endphp
                        @foreach ($visibleBuses as $bus)
                            @php
                                $directionLabel = $directions[$bus['direction']] ?? $bus['direction'];
                                $confKey = (string) ($bus['confidence'] ?? 'low');
                                $confInfo = $confidenceMeta[$confKey] ?? $confidenceMeta['low'];
                                $reportCount = (int) ($bus['report_count'] ?? 1);
                            @endphp
                            <tr>
                                <td class="ba-wi-mono">{{ $bus['bus_short'] ?? $bus['session_short'] }}</td>
                                <td>
                                    <div style="display: flex; flex-wrap: wrap; align-items: center; gap: 0.375rem;">
                                        <span
                                            class="ba-wi-pill"
                                            style="background-color: {{ $bus['color_hex'] ?: '#1D4ED8' }};"
                                        >
                                            {{ $bus['route_code'] }}
                                        </span>
                                        <x-filament::badge color="gray">
                                            {{ $directionLabel ?: '—' }}
                                        </x-filament::badge>
                                        <span>{{ $bus['label'] ?: $bus['route_name'] }}</span>
                                    </div>
                                </td>
                                <td>
                                    <x-filament::badge :color="$confInfo['color']">
                                        {{ $confInfo['label'] }} ({{ $reportCount }})
                                    </x-filament::badge>
                                </td>
                                <td>{{ number_format((float) $bus['speed_kmh'], 1) }} km/h</td>
                                <td>{{ number_format((float) $bus['heading'], 0) }}°</td>
                                <td>hace {{ (int) $bus['age_seconds'] }}s</td>
                                <td class="ba-wi-mono">{{ (int) $bus['ttl_seconds'] }}s</td>
                            </tr>
                        @endforeach
                    </tbody>
                </table>
            </div>

            @if ($totalBuses > count($visibleBuses))
                <div style="margin-top: 0.75rem; font-size: 0.8125rem; opacity: 0.78;">
                    Mostrando {{ count($visibleBuses) }} de {{ $totalBuses }} buses activos.
                    <a href="{{ $monitorUrl }}" style="text-decoration: underline; font-weight: 600;">
                        Ver todos en el Monitor en Vivo
                    </a>
                </div>
            @endif
        @endif
    </x-filament::section>
</x-filament-widgets::widget>
