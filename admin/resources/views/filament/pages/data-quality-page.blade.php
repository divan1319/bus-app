<x-filament-panels::page>
    @assets
        <style>
        .ba-dq-stack {
            display: flex;
            flex-direction: column;
            gap: 1.25rem;
        }
        .ba-dq-cards {
            display: grid;
            grid-template-columns: repeat(auto-fit, minmax(180px, 1fr));
            gap: 0.875rem;
        }
        .ba-dq-card {
            border-radius: 0.75rem;
            border: 1px solid rgba(15, 23, 42, 0.12);
            padding: 0.875rem 1rem;
            display: flex;
            flex-direction: column;
            gap: 0.25rem;
        }
        .dark .ba-dq-card {
            border-color: rgba(255, 255, 255, 0.1);
        }
        .ba-dq-card-label {
            font-size: 0.75rem;
            font-weight: 600;
            opacity: 0.72;
        }
        .ba-dq-card-value {
            font-size: 1.5rem;
            font-weight: 700;
            line-height: 1.2;
        }
        .ba-dq-table-wrap {
            width: 100%;
            overflow-x: auto;
        }
        .ba-dq-table {
            width: 100%;
            border-collapse: collapse;
            font-size: 0.875rem;
        }
        .ba-dq-table th {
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
        .dark .ba-dq-table th {
            border-bottom-color: rgba(255, 255, 255, 0.1);
        }
        .ba-dq-table td {
            padding: 0.5rem 0.75rem;
            border-bottom: 1px solid rgba(15, 23, 42, 0.08);
            vertical-align: middle;
        }
        .dark .ba-dq-table td {
            border-bottom-color: rgba(255, 255, 255, 0.07);
        }
        .ba-dq-ok {
            border-radius: 0.625rem;
            border: 1px solid rgba(22, 163, 74, 0.35);
            background: rgba(22, 163, 74, 0.08);
            padding: 0.75rem 1rem;
            color: #166534;
            font-size: 0.875rem;
        }
        .dark .ba-dq-ok {
            border-color: rgba(74, 222, 128, 0.3);
            background: rgba(22, 163, 74, 0.14);
            color: #bbf7d0;
        }
        .ba-dq-warn {
            border-radius: 0.625rem;
            border: 1px solid rgba(217, 119, 6, 0.45);
            background: rgba(245, 158, 11, 0.12);
            padding: 0.75rem 1rem;
            color: #92400e;
            font-size: 0.875rem;
        }
        .dark .ba-dq-warn {
            border-color: rgba(251, 191, 36, 0.35);
            background: rgba(245, 158, 11, 0.16);
            color: #fde68a;
        }
        .ba-dq-form-grid {
            display: grid;
            grid-template-columns: repeat(auto-fit, minmax(220px, 1fr));
            gap: 0.875rem;
            align-items: end;
        }
        .ba-dq-input {
            width: 100%;
            border-radius: 0.5rem;
            border: 1px solid rgba(15, 23, 42, 0.18);
            background: #ffffff;
            color: #0f172a;
            padding: 0.5rem 0.75rem;
            font-size: 0.875rem;
        }
        .dark .ba-dq-input {
            border-color: rgba(255, 255, 255, 0.16);
            background: #18181b;
            color: #fafafa;
        }
        .ba-dq-pill {
            display: inline-flex;
            align-items: center;
            padding: 0.15rem 0.5rem;
            border-radius: 9999px;
            color: #ffffff;
            font-size: 0.75rem;
            font-weight: 700;
        }
        .ba-dq-link {
            color: #2563eb;
            font-weight: 600;
            text-decoration: underline;
        }
        .dark .ba-dq-link {
            color: #60a5fa;
        }
        </style>
    @endassets

    @php
        $summary = $report['summary'] ?? [];
        $statusOk = ($summary['status'] ?? 'ok') === 'ok';
        $totalIssues = (int) ($summary['total_issues'] ?? 0);
        $canEdit = auth()->user()?->canManageTransit() ?? false;
    @endphp

    <div class="ba-dq-stack">
        {{-- Header Summary Section --}}
        <x-filament::section
            heading="Resumen de Integridad Geográfica"
            description="Validaciones automáticas de solo lectura sobre PostGIS (rutas, variantes, trazos y paradas)."
        >
            <div style="display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 0.75rem; margin-bottom: 1rem;">
                <div style="display: flex; flex-wrap: wrap; align-items: center; gap: 0.5rem;">
                    <x-filament::badge :color="$statusOk ? 'success' : 'warning'">
                        {{ $statusOk ? 'Estado: Saludable' : "Estado: {$totalIssues} advertencia(s)" }}
                    </x-filament::badge>
                    @if ($lastAnalyzedAt !== '')
                        <span style="font-size: 0.75rem; opacity: 0.72;">
                            Último análisis: {{ $lastAnalyzedAt }}
                        </span>
                    @endif
                </div>

                <x-filament::button
                    type="button"
                    size="sm"
                    color="gray"
                    icon="heroicon-o-arrow-path"
                    wire:click="runDiagnostics"
                >
                    Actualizar diagnóstico
                </x-filament::button>
            </div>

            <div class="ba-dq-cards">
                <div class="ba-dq-card">
                    <span class="ba-dq-card-label">Rutas sin variantes activas</span>
                    <span class="ba-dq-card-value">{{ (int) ($summary['routes_without_variants'] ?? 0) }}</span>
                </div>
                <div class="ba-dq-card">
                    <span class="ba-dq-card-label">Variantes sin paradas</span>
                    <span class="ba-dq-card-value">{{ (int) ($summary['variants_without_stops'] ?? 0) }}</span>
                </div>
                <div class="ba-dq-card">
                    <span class="ba-dq-card-label">Trazos cortos / simples</span>
                    <span class="ba-dq-card-value">{{ (int) ($summary['short_or_sparse_variants'] ?? 0) }}</span>
                </div>
                <div class="ba-dq-card">
                    <span class="ba-dq-card-label">Paradas huérfanas</span>
                    <span class="ba-dq-card-value">{{ (int) ($summary['orphan_stops'] ?? 0) }}</span>
                </div>
                <div class="ba-dq-card">
                    <span class="ba-dq-card-label">Paradas desalineadas (&gt;100 m)</span>
                    <span class="ba-dq-card-value">{{ (int) ($summary['misaligned_stops'] ?? 0) }}</span>
                </div>
            </div>
        </x-filament::section>

        @if ($statusOk)
            <div class="ba-dq-ok">
                No se detectaron problemas de calidad en la red de transporte. Todas las rutas, variantes y paradas cumplen las validaciones geométricas.
            </div>
        @endif

        {{-- 1. Routes without variants --}}
        @if (! empty($report['routes_without_variants']))
            <x-filament::section heading="Rutas activas sin variantes activas">
                <div class="ba-dq-table-wrap">
                    <table class="ba-dq-table">
                        <thead>
                            <tr>
                                <th>Código</th>
                                <th>Nombre</th>
                                <th>Acción</th>
                            </tr>
                        </thead>
                        <tbody>
                            @foreach ($report['routes_without_variants'] as $row)
                                <tr>
                                    <td>
                                        <span class="ba-dq-pill" style="background-color: {{ $row['color_hex'] ?: '#1D4ED8' }};">
                                            {{ $row['code'] }}
                                        </span>
                                    </td>
                                    <td>{{ $row['name'] }}</td>
                                    <td>
                                        <a class="ba-dq-link" href="{{ \App\Filament\Resources\Routes\RouteResource::getUrl('edit', ['record' => $row['id']]) }}">
                                            {{ $canEdit ? 'Editar ruta' : 'Ver ruta' }}
                                        </a>
                                    </td>
                                </tr>
                            @endforeach
                        </tbody>
                    </table>
                </div>
            </x-filament::section>
        @endif

        {{-- 2. Variants without stops --}}
        @if (! empty($report['variants_without_stops']))
            <x-filament::section heading="Variantes activas sin paradas asignadas">
                <div class="ba-dq-table-wrap">
                    <table class="ba-dq-table">
                        <thead>
                            <tr>
                                <th>Ruta</th>
                                <th>Sentido</th>
                                <th>Etiqueta</th>
                                <th>Acción</th>
                            </tr>
                        </thead>
                        <tbody>
                            @foreach ($report['variants_without_stops'] as $row)
                                <tr>
                                    <td>
                                        <span class="ba-dq-pill" style="background-color: {{ $row['color_hex'] ?: '#1D4ED8' }};">
                                            {{ $row['route_code'] }}
                                        </span>
                                    </td>
                                    <td>{{ $directions[$row['direction']] ?? $row['direction'] }}</td>
                                    <td>{{ $row['label'] }}</td>
                                    <td>
                                        <a class="ba-dq-link" href="{{ \App\Filament\Resources\RouteVariants\RouteVariantResource::getUrl('edit', ['record' => $row['id']]) }}">
                                            {{ $canEdit ? 'Editar variante' : 'Ver variante' }}
                                        </a>
                                    </td>
                                </tr>
                            @endforeach
                        </tbody>
                    </table>
                </div>
            </x-filament::section>
        @endif

        {{-- 3. Short or sparse variants --}}
        @if (! empty($report['short_or_sparse_variants']))
            <x-filament::section heading="Variantes con trazo corto (&lt; 200 m) o pocos vértices (&lt; 3 puntos)">
                <div class="ba-dq-table-wrap">
                    <table class="ba-dq-table">
                        <thead>
                            <tr>
                                <th>Ruta</th>
                                <th>Sentido</th>
                                <th>Etiqueta</th>
                                <th>Puntos</th>
                                <th>Longitud</th>
                                <th>Acción</th>
                            </tr>
                        </thead>
                        <tbody>
                            @foreach ($report['short_or_sparse_variants'] as $row)
                                <tr>
                                    <td>
                                        <span class="ba-dq-pill" style="background-color: {{ $row['color_hex'] ?: '#1D4ED8' }};">
                                            {{ $row['route_code'] }}
                                        </span>
                                    </td>
                                    <td>{{ $directions[$row['direction']] ?? $row['direction'] }}</td>
                                    <td>{{ $row['label'] }}</td>
                                    <td>{{ $row['point_count'] }}</td>
                                    <td>{{ number_format((float) $row['length_meters'], 1) }} m</td>
                                    <td>
                                        <a class="ba-dq-link" href="{{ \App\Filament\Resources\RouteVariants\RouteVariantResource::getUrl('edit', ['record' => $row['id']]) }}">
                                            {{ $canEdit ? 'Editar variante' : 'Ver variante' }}
                                        </a>
                                    </td>
                                </tr>
                            @endforeach
                        </tbody>
                    </table>
                </div>
            </x-filament::section>
        @endif

        {{-- 4. Orphan stops --}}
        @if (! empty($report['orphan_stops']))
            <x-filament::section heading="Paradas huérfanas (sin variante asignada)">
                <div class="ba-dq-table-wrap">
                    <table class="ba-dq-table">
                        <thead>
                            <tr>
                                <th>Parada</th>
                                <th>Referencia</th>
                                <th>Acción</th>
                            </tr>
                        </thead>
                        <tbody>
                            @foreach ($report['orphan_stops'] as $row)
                                <tr>
                                    <td>{{ $row['name'] }}</td>
                                    <td>{{ $row['reference_note'] ?: '—' }}</td>
                                    <td>
                                        <a class="ba-dq-link" href="{{ \App\Filament\Resources\Stops\StopResource::getUrl('edit', ['record' => $row['id']]) }}">
                                            {{ $canEdit ? 'Editar parada' : 'Ver parada' }}
                                        </a>
                                    </td>
                                </tr>
                            @endforeach
                        </tbody>
                    </table>
                </div>
            </x-filament::section>
        @endif

        {{-- 5. Misaligned stops --}}
        @if (! empty($report['misaligned_stops']))
            <x-filament::section heading="Paradas desalineadas (distancia &gt; 100 m del trazo)">
                <div class="ba-dq-table-wrap">
                    <table class="ba-dq-table">
                        <thead>
                            <tr>
                                <th>Ruta / Variante</th>
                                <th>Orden</th>
                                <th>Parada</th>
                                <th>Distancia</th>
                                <th>Acciones</th>
                            </tr>
                        </thead>
                        <tbody>
                            @foreach ($report['misaligned_stops'] as $row)
                                <tr>
                                    <td>
                                        <strong>{{ $row['route_code'] }}</strong>
                                        · {{ $directions[$row['direction']] ?? $row['direction'] }}
                                        — {{ $row['variant_label'] }}
                                    </td>
                                    <td>#{{ $row['sequence_order'] }}</td>
                                    <td>{{ $row['stop_name'] }}</td>
                                    <td>
                                        <x-filament::badge color="warning">
                                            {{ number_format((float) $row['distance_meters'], 1) }} m
                                        </x-filament::badge>
                                    </td>
                                    <td style="display: flex; gap: 0.75rem; flex-wrap: wrap;">
                                        <a class="ba-dq-link" href="{{ \App\Filament\Resources\RouteVariants\RouteVariantResource::getUrl('edit', ['record' => $row['variant_id']]) }}">
                                            Variante
                                        </a>
                                        <a class="ba-dq-link" href="{{ \App\Filament\Resources\Stops\StopResource::getUrl('edit', ['record' => $row['stop_id']]) }}">
                                            Parada
                                        </a>
                                    </td>
                                </tr>
                            @endforeach
                        </tbody>
                    </table>
                </div>
            </x-filament::section>
        @endif

        {{-- Live A -> B Route Search Tester --}}
        <x-filament::section
            heading="Probador de Búsqueda de Rutas (A → B)"
            description="Consulta en vivo al motor espacial de la API Go (incluye rutas directas y transbordos cuando están habilitados)."
        >
            <div class="ba-dq-form-grid">
                <div>
                    <label for="dq-origin" style="display: block; font-size: 0.75rem; font-weight: 600; margin-bottom: 0.25rem;">
                        Origen (A)
                    </label>
                    <select id="dq-origin" wire:model="originKey" class="ba-dq-input">
                        @foreach ($places as $key => $place)
                            <option value="{{ $key }}">{{ $place['label'] }}</option>
                        @endforeach
                    </select>
                </div>

                <div>
                    <label for="dq-destination" style="display: block; font-size: 0.75rem; font-weight: 600; margin-bottom: 0.25rem;">
                        Destino (B)
                    </label>
                    <select id="dq-destination" wire:model="destinationKey" class="ba-dq-input">
                        @foreach ($places as $key => $place)
                            <option value="{{ $key }}">{{ $place['label'] }}</option>
                        @endforeach
                    </select>
                </div>

                <div>
                    <label for="dq-radius" style="display: block; font-size: 0.75rem; font-weight: 600; margin-bottom: 0.25rem;">
                        Radio de caminata (m)
                    </label>
                    <input
                        id="dq-radius"
                        type="number"
                        min="100"
                        max="5000"
                        step="50"
                        wire:model="radiusMeters"
                        class="ba-dq-input"
                    />
                </div>

                <div>
                    <x-filament::button
                        type="button"
                        icon="heroicon-o-magnifying-glass"
                        wire:click="runRouteSearch"
                        wire:loading.attr="disabled"
                        wire:target="runRouteSearch"
                    >
                        Probar búsqueda
                    </x-filament::button>
                </div>
            </div>

            @if ($searchResult !== null)
                <div style="margin-top: 1.25rem; display: flex; flex-direction: column; gap: 1rem;">
                    @if (! $searchResult['available'])
                        <div class="ba-dq-warn" role="alert">
                            <strong>API Go no disponible:</strong>
                            {{ $searchResult['error'] ?? 'No se pudo completar la consulta.' }}
                        </div>
                    @else
                        <div>
                            <h3 style="font-size: 0.875rem; font-weight: 700; margin: 0 0 0.5rem 0;">
                                Rutas directas ({{ count($searchResult['results']) }})
                            </h3>
                            @if (empty($searchResult['results']))
                                <div style="font-size: 0.875rem; opacity: 0.78;">
                                    No se encontraron rutas directas dentro del radio indicado.
                                </div>
                            @else
                                <div class="ba-dq-table-wrap">
                                    <table class="ba-dq-table">
                                        <thead>
                                            <tr>
                                                <th>Ruta</th>
                                                <th>Sentido / Variante</th>
                                                <th>Caminata origen</th>
                                                <th>Caminata destino</th>
                                                <th>Total caminata</th>
                                            </tr>
                                        </thead>
                                        <tbody>
                                            @foreach ($searchResult['results'] as $item)
                                                <tr>
                                                    <td>
                                                        <span class="ba-dq-pill" style="background-color: {{ $item['color_hex'] ?? '#1D4ED8' }};">
                                                            {{ $item['route_code'] ?? '?' }}
                                                        </span>
                                                    </td>
                                                    <td>
                                                        {{ $directions[$item['direction'] ?? ''] ?? ($item['direction'] ?? '—') }}
                                                        — {{ $item['label'] ?? ($item['route_name'] ?? '') }}
                                                    </td>
                                                    <td>{{ number_format((float) ($item['origin_walk_meters'] ?? 0), 0) }} m</td>
                                                    <td>{{ number_format((float) ($item['destination_walk_meters'] ?? 0), 0) }} m</td>
                                                    <td><strong>{{ number_format((float) ($item['total_walk_meters'] ?? 0), 0) }} m</strong></td>
                                                </tr>
                                            @endforeach
                                        </tbody>
                                    </table>
                                </div>
                            @endif
                        </div>

                        <div>
                            <h3 style="font-size: 0.875rem; font-weight: 700; margin: 0 0 0.5rem 0;">
                                Opciones con transbordo ({{ count($searchResult['transfers']) }})
                            </h3>
                            @if (empty($searchResult['transfers']))
                                <div style="font-size: 0.875rem; opacity: 0.78;">
                                    No se devolvieron sugerencias con transbordo para este trayecto.
                                </div>
                            @else
                                <div class="ba-dq-table-wrap">
                                    <table class="ba-dq-table">
                                        <thead>
                                            <tr>
                                                <th>Tramo 1</th>
                                                <th>Tramo 2</th>
                                                <th>Caminata transbordo</th>
                                                <th>Total caminata</th>
                                            </tr>
                                        </thead>
                                        <tbody>
                                            @foreach ($searchResult['transfers'] as $tx)
                                                @php
                                                    $first = $tx['first_leg'] ?? [];
                                                    $second = $tx['second_leg'] ?? [];
                                                @endphp
                                                <tr>
                                                    <td>
                                                        <span class="ba-dq-pill" style="background-color: {{ $first['color_hex'] ?? '#1D4ED8' }};">
                                                            {{ $first['route_code'] ?? '?' }}
                                                        </span>
                                                        {{ $first['label'] ?? '' }}
                                                    </td>
                                                    <td>
                                                        <span class="ba-dq-pill" style="background-color: {{ $second['color_hex'] ?? '#0F766E' }};">
                                                            {{ $second['route_code'] ?? '?' }}
                                                        </span>
                                                        {{ $second['label'] ?? '' }}
                                                    </td>
                                                    <td>{{ number_format((float) ($tx['transfer_walk_meters'] ?? 0), 0) }} m</td>
                                                    <td><strong>{{ number_format((float) ($tx['total_walk_meters'] ?? 0), 0) }} m</strong></td>
                                                </tr>
                                            @endforeach
                                        </tbody>
                                    </table>
                                </div>
                            @endif
                        </div>
                    @endif
                </div>
            @endif
        </x-filament::section>
    </div>
</x-filament-panels::page>
