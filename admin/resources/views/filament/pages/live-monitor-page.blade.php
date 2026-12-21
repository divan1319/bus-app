<x-filament-panels::page>
    @assets
        <style>
        .ba-live-stack {
            display: flex;
            flex-direction: column;
            gap: 1.25rem;
        }
        .ba-live-bar {
            display: flex;
            flex-wrap: wrap;
            align-items: center;
            justify-content: space-between;
            gap: 0.75rem;
        }
        .ba-live-group {
            display: flex;
            flex-wrap: wrap;
            align-items: center;
            gap: 0.5rem;
        }
        .ba-live-select {
            min-width: 260px;
            max-width: 100%;
            border-radius: 0.5rem;
            border: 1px solid rgba(15, 23, 42, 0.18);
            background: #ffffff;
            color: #0f172a;
            padding: 0.45rem 0.75rem;
            font-size: 0.875rem;
        }
        .dark .ba-live-select {
            border-color: rgba(255, 255, 255, 0.16);
            background: #18181b;
            color: #fafafa;
        }
        .ba-live-alert {
            border-radius: 0.75rem;
            border: 1px solid rgba(217, 119, 6, 0.45);
            background: rgba(245, 158, 11, 0.12);
            padding: 0.875rem 1rem;
            color: #92400e;
            font-size: 0.875rem;
        }
        .dark .ba-live-alert {
            border-color: rgba(251, 191, 36, 0.35);
            background: rgba(245, 158, 11, 0.16);
            color: #fde68a;
        }
        .ba-live-map-shell {
            position: relative;
            isolation: isolate;
            z-index: 0;
            width: 100%;
            height: 460px;
            border-radius: 0.75rem;
            overflow: hidden;
            border: 1px solid rgba(15, 23, 42, 0.14);
            background: #e2e8f0;
        }
        .dark .ba-live-map-shell {
            border-color: rgba(255, 255, 255, 0.12);
            background: #09090b;
        }
        .ba-live-table-wrap {
            width: 100%;
            overflow-x: auto;
        }
        .ba-live-table {
            width: 100%;
            border-collapse: collapse;
            font-size: 0.875rem;
        }
        .ba-live-table th {
            text-align: left;
            padding: 0.625rem 0.75rem;
            font-size: 0.75rem;
            font-weight: 600;
            text-transform: uppercase;
            letter-spacing: 0.03em;
            opacity: 0.72;
            border-bottom: 1px solid rgba(15, 23, 42, 0.12);
            white-space: nowrap;
        }
        .dark .ba-live-table th {
            border-bottom-color: rgba(255, 255, 255, 0.1);
        }
        .ba-live-table td {
            padding: 0.625rem 0.75rem;
            border-bottom: 1px solid rgba(15, 23, 42, 0.08);
            vertical-align: middle;
        }
        .dark .ba-live-table td {
            border-bottom-color: rgba(255, 255, 255, 0.07);
        }
        .ba-live-row-clickable {
            cursor: pointer;
            transition: background-color 120ms ease;
        }
        .ba-live-row-clickable:hover {
            background: rgba(59, 130, 246, 0.07);
        }
        .ba-live-route-pill {
            display: inline-flex;
            align-items: center;
            padding: 0.1875rem 0.5rem;
            border-radius: 9999px;
            color: #ffffff;
            font-size: 0.75rem;
            font-weight: 700;
            line-height: 1.2;
        }
        .ba-live-mono {
            font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
            font-size: 0.8125rem;
        }
        .ba-live-bus-pin {
            display: inline-flex;
            align-items: center;
            gap: 4px;
            padding: 3px 8px;
            border-radius: 9999px;
            border: 2px solid #ffffff;
            color: #ffffff;
            font-size: 11px;
            font-weight: 700;
            white-space: nowrap;
            box-shadow: 0 3px 10px rgba(15, 23, 42, 0.4);
        }
        .ba-live-empty {
            text-align: center;
            padding: 2rem 1rem;
            opacity: 0.78;
            font-size: 0.875rem;
        }
    </style>

    <script>
        window.busAppLiveMonitor = window.busAppLiveMonitor || function (config) {
            return {
                defaultLat: Number(config.defaultLat),
                defaultLng: Number(config.defaultLng),
                defaultZoom: Number(config.defaultZoom),
                tileUrl: config.tileUrl,
                tileAttribution: config.tileAttribution,
                polylinesData: Array.isArray(config.polylines) ? config.polylines : [],
                directions: config.directions || {},
                initialBuses: Array.isArray(config.initialBuses) ? config.initialBuses : [],
                selectedVariantId: config.selectedVariantId ? Number(config.selectedVariantId) : null,
                map: null,
                polylineLayers: {},
                busMarkers: {},
                onBusesUpdatedHandler: null,
                onFocusBusHandler: null,
                resizeObserver: null,

                init() {
                    this.$nextTick(() => {
                        this.initMap();
                    });

                    this.onBusesUpdatedHandler = (event) => {
                        const detail = Array.isArray(event.detail) ? (event.detail[0] || {}) : (event.detail || {});
                        const buses = Array.isArray(detail.buses) ? detail.buses : [];
                        const nextVariantId = detail.selectedVariantId ? Number(detail.selectedVariantId) : null;
                        const variantChanged = nextVariantId !== this.selectedVariantId;
                        this.selectedVariantId = nextVariantId;
                        this.initialBuses = buses;

                        if (variantChanged) {
                            this.applyPolylineSelection();
                        }
                        this.syncBusMarkers(buses);
                    };

                    this.onFocusBusHandler = (event) => {
                        const detail = event.detail || {};
                        const marker = detail.sessionId ? this.busMarkers[detail.sessionId] : null;
                        if (marker && this.map) {
                            this.map.setView(marker.getLatLng(), Math.max(this.map.getZoom(), 15), { animate: true });
                            marker.openPopup();
                        }
                    };

                    window.addEventListener('live-buses-updated', this.onBusesUpdatedHandler);
                    window.addEventListener('live-bus-focus', this.onFocusBusHandler);
                },

                destroy() {
                    if (this.onBusesUpdatedHandler) {
                        window.removeEventListener('live-buses-updated', this.onBusesUpdatedHandler);
                    }
                    if (this.onFocusBusHandler) {
                        window.removeEventListener('live-bus-focus', this.onFocusBusHandler);
                    }
                    if (this.resizeObserver) {
                        this.resizeObserver.disconnect();
                    }
                    if (this.map) {
                        this.map.remove();
                        this.map = null;
                    }
                },

                initMap() {
                    if (!window.L || !this.$refs.liveMap || this.map) {
                        return;
                    }

                    this.map = window.L.map(this.$refs.liveMap, {
                        center: [this.defaultLat, this.defaultLng],
                        zoom: this.defaultZoom,
                        scrollWheelZoom: true,
                    });

                    window.L.tileLayer(this.tileUrl, {
                        attribution: this.tileAttribution,
                        maxZoom: 19,
                    }).addTo(this.map);

                    this.renderPolylines();
                    this.applyPolylineSelection(false);
                    this.syncBusMarkers(this.initialBuses);
                    this.fitToVisible();

                    const invalidate = () => {
                        if (this.map) {
                            this.map.invalidateSize({ pan: false });
                        }
                    };
                    setTimeout(invalidate, 150);
                    setTimeout(invalidate, 500);

                    if (typeof ResizeObserver !== 'undefined') {
                        this.resizeObserver = new ResizeObserver(invalidate);
                        this.resizeObserver.observe(this.$refs.liveMap);
                    }
                },

                renderPolylines() {
                    if (!this.map || !window.L) {
                        return;
                    }
                    for (const variant of this.polylinesData) {
                        if (!Array.isArray(variant.coordinates) || variant.coordinates.length < 2) {
                            continue;
                        }
                        const latLngs = variant.coordinates.map(([lng, lat]) => [lat, lng]);
                        const line = window.L.polyline(latLngs, {
                            color: variant.color_hex || '#1D4ED8',
                            weight: 4,
                            opacity: 0.65,
                        })
                            .bindTooltip(`${variant.route_code} · ${variant.direction_label} — ${variant.label}`, { sticky: true })
                            .addTo(this.map);

                        this.polylineLayers[variant.id] = line;
                    }
                },

                applyPolylineSelection(shouldFit = true) {
                    if (!this.map) {
                        return;
                    }

                    let selectedLine = null;
                    for (const [variantIdStr, line] of Object.entries(this.polylineLayers)) {
                        const vid = Number(variantIdStr);
                        if (this.selectedVariantId === null) {
                            line.setStyle({ opacity: 0.65, weight: 4 });
                            if (!this.map.hasLayer(line)) {
                                line.addTo(this.map);
                            }
                        } else if (vid === this.selectedVariantId) {
                            line.setStyle({ opacity: 0.95, weight: 5 });
                            if (!this.map.hasLayer(line)) {
                                line.addTo(this.map);
                            }
                            selectedLine = line;
                        } else {
                            if (this.map.hasLayer(line)) {
                                this.map.removeLayer(line);
                            }
                        }
                    }

                    if (shouldFit) {
                        if (selectedLine) {
                            this.map.fitBounds(selectedLine.getBounds(), { padding: [32, 32] });
                        } else {
                            this.fitToVisible();
                        }
                    }
                },

                createBusIcon(bus) {
                    const color = bus.color_hex || '#1D4ED8';
                    const heading = Number.isFinite(Number(bus.heading)) ? Number(bus.heading) : 0;
                    const code = this.escapeHtml(String(bus.route_code || '?'));
                    const reports = Number(bus.report_count || 0);
                    const countBadge = reports > 1
                        ? `<span style="background:rgba(15,23,42,0.45);border-radius:9999px;padding:0 4px;font-size:10px;">×${reports}</span>`
                        : '';
                    return window.L.divIcon({
                        className: '',
                        html: `<div class="ba-live-bus-pin" style="background:${color};">
                            <span>${code}</span>
                            ${countBadge}
                            <span style="display:inline-block;transform:rotate(${heading}deg);font-size:11px;line-height:1;">▲</span>
                        </div>`,
                        iconSize: [reports > 1 ? 72 : 54, 24],
                        iconAnchor: [reports > 1 ? 36 : 27, 12],
                    });
                },

                buildBusPopup(bus) {
                    const dir = this.directions[bus.direction] || bus.direction || '—';
                    const idLabel = this.escapeHtml(String(bus.bus_short || bus.session_short || ''));
                    const confidenceMap = { high: 'Alta', medium: 'Media', low: 'Baja' };
                    const hasCluster = typeof bus.report_count === 'number' && bus.report_count > 0;
                    const confidenceHtml = hasCluster
                        ? `<div><strong>Confianza:</strong> ${this.escapeHtml(confidenceMap[bus.confidence] || 'Baja')} (${Number(bus.report_count)} ${Number(bus.report_count) === 1 ? 'reporte' : 'reportes'})</div>`
                        : '';
                    return `
                        <div style="font-size:12px;line-height:1.45;min-width:185px;">
                            <div style="font-weight:700;margin-bottom:4px;">
                                Ruta ${this.escapeHtml(String(bus.route_code || '?'))} · ${this.escapeHtml(String(dir))}
                            </div>
                            <div style="opacity:0.85;margin-bottom:4px;">${this.escapeHtml(String(bus.label || bus.route_name || ''))}</div>
                            <div><strong>${hasCluster ? 'Unidad' : 'Sesión'}:</strong> <code>${idLabel}</code></div>
                            ${confidenceHtml}
                            <div><strong>Velocidad:</strong> ${Number(bus.speed_kmh || 0).toFixed(1)} km/h</div>
                            <div><strong>Rumbo:</strong> ${Number(bus.heading || 0).toFixed(0)}°</div>
                            <div><strong>Señal:</strong> hace ${Number(bus.age_seconds || 0)}s (TTL ${Number(bus.ttl_seconds || 0)}s)</div>
                        </div>
                    `;
                },

                syncBusMarkers(buses) {
                    if (!this.map || !window.L) {
                        return;
                    }

                    const activeIds = new Set();

                    for (const bus of buses) {
                        const sid = String(bus.bus_id || bus.session_id || '');
                        const lat = Number(bus.lat);
                        const lng = Number(bus.lng);
                        if (!sid || !Number.isFinite(lat) || !Number.isFinite(lng)) {
                            continue;
                        }
                        activeIds.add(sid);

                        const icon = this.createBusIcon(bus);
                        const popupHtml = this.buildBusPopup(bus);

                        if (this.busMarkers[sid]) {
                            const existing = this.busMarkers[sid];
                            existing.setLatLng([lat, lng]);
                            existing.setIcon(icon);
                            if (existing.getPopup()) {
                                existing.setPopupContent(popupHtml);
                            } else {
                                existing.bindPopup(popupHtml);
                            }
                        } else {
                            this.busMarkers[sid] = window.L.marker([lat, lng], {
                                icon,
                                zIndexOffset: 500,
                            })
                                .bindPopup(popupHtml)
                                .addTo(this.map);
                        }
                    }

                    for (const [sid, marker] of Object.entries(this.busMarkers)) {
                        if (!activeIds.has(sid)) {
                            this.map.removeLayer(marker);
                            delete this.busMarkers[sid];
                        }
                    }
                },

                fitToVisible() {
                    if (!this.map || !window.L) {
                        return;
                    }

                    const points = [];
                    for (const marker of Object.values(this.busMarkers)) {
                        points.push(marker.getLatLng());
                    }

                    if (points.length >= 2) {
                        this.map.fitBounds(window.L.latLngBounds(points), { padding: [36, 36] });
                        return;
                    }

                    if (points.length === 1) {
                        this.map.setView(points[0], 15);
                        return;
                    }

                    const visibleBounds = [];
                    for (const line of Object.values(this.polylineLayers)) {
                        if (this.map.hasLayer(line)) {
                            visibleBounds.push(line.getBounds());
                        }
                    }

                    if (visibleBounds.length > 0) {
                        const combined = visibleBounds.reduce((acc, b) => acc.extend(b), visibleBounds[0]);
                        if (combined.isValid()) {
                            this.map.fitBounds(combined, { padding: [28, 28] });
                            return;
                        }
                    }

                    this.map.setView([this.defaultLat, this.defaultLng], this.defaultZoom);
                },

                escapeHtml(str) {
                    return str
                        .replace(/&/g, '&amp;')
                        .replace(/</g, '&lt;')
                        .replace(/>/g, '&gt;')
                        .replace(/"/g, '&quot;')
                        .replace(/'/g, '&#039;');
                },
            };
        };
        </script>
    @endassets

    @php
        $displayedBuses = $this->activeBuses();
        $isClustered = $viewMode === 'clustered';
        $virtualCount = (int) ($snapshot['total_virtual_buses'] ?? count($snapshot['virtual_buses'] ?? $snapshot['buses']));
        $rawCount = (int) ($snapshot['total_active_buses'] ?? count($snapshot['buses']));
        $confidenceMeta = [
            'high' => ['label' => 'Alta', 'color' => 'success'],
            'medium' => ['label' => 'Media', 'color' => 'warning'],
            'low' => ['label' => 'Baja', 'color' => 'gray'],
        ];
    @endphp
    <div wire:poll.5s="refreshSnapshot" class="ba-live-stack">
        {{-- Controls & Health Status Bar --}}
        <x-filament::section>
            <div class="ba-live-bar">
                <div class="ba-live-group">
                    <label for="live-variant-filter" style="font-size: 0.8125rem; font-weight: 600;">
                        Variante:
                    </label>
                    <select
                        id="live-variant-filter"
                        wire:model.live="selectedVariantId"
                        class="ba-live-select"
                    >
                        <option value="">Todas las variantes</option>
                        @foreach ($variantOptions as $variantId => $variantLabel)
                            <option value="{{ $variantId }}">{{ $variantLabel }}</option>
                        @endforeach
                    </select>

                    <label for="live-view-mode" style="font-size: 0.8125rem; font-weight: 600;">
                        Vista:
                    </label>
                    <select
                        id="live-view-mode"
                        wire:model.live="viewMode"
                        class="ba-live-select"
                        style="min-width: 220px;"
                    >
                        <option value="clustered">Buses virtuales (clustering)</option>
                        <option value="raw">Sesiones crudas</option>
                    </select>

                    <x-filament::button
                        type="button"
                        size="sm"
                        color="gray"
                        icon="heroicon-o-arrow-path"
                        wire:click="refreshNow"
                        wire:loading.attr="disabled"
                        wire:target="refreshNow"
                    >
                        Actualizar ahora
                    </x-filament::button>
                </div>

                <div class="ba-live-group">
                    <x-filament::badge :color="$health['postgres'] ? 'success' : 'danger'">
                        PostgreSQL: {{ $health['postgres'] ? 'Conectado' : 'Sin conexión' }}
                    </x-filament::badge>

                    <x-filament::badge :color="$health['redis'] ? 'success' : 'danger'">
                        Redis: {{ $health['redis'] ? 'Conectado' : 'Sin conexión' }}
                    </x-filament::badge>

                    <x-filament::badge :color="($health['go_api'] ?? false) ? 'success' : 'danger'">
                        API Go: {{ ($health['go_api'] ?? false) ? 'Activa' : 'Sin conexión' }}
                    </x-filament::badge>

                    <x-filament::badge color="primary">
                        Buses virtuales: {{ $virtualCount }} ({{ $rawCount }} sesiones)
                    </x-filament::badge>

                    @if ($lastRefreshedAt !== '')
                        <span style="font-size: 0.75rem; opacity: 0.72;">
                            Actualizado: {{ $lastRefreshedAt }} (cada 5s)
                        </span>
                    @endif
                </div>
            </div>
        </x-filament::section>

        {{-- Redis unavailable warning banner --}}
        @if (! $snapshot['redis_available'])
            <div class="ba-live-alert" role="alert">
                <div style="font-weight: 700; margin-bottom: 0.25rem;">
                    Redis de telemetría no disponible
                </div>
                <div>
                    No fue posible leer las sesiones efímeras de telemetría desde Redis. Los trazos de rutas en PostgreSQL siguen disponibles en el mapa; se reintentará automáticamente cada 5 segundos.
                </div>
                @if (! empty($snapshot['error']))
                    <div class="ba-live-mono" style="margin-top: 0.375rem; opacity: 0.85;">
                        Detalle: {{ $snapshot['error'] }}
                    </div>
                @endif
            </div>
        @endif

        {{-- Interactive Leaflet Map (wire:ignore preserves map/tiles across 5s polls) --}}
        <x-filament::section
            heading="Mapa en Tiempo Real"
            description="Trazos activos desde PostGIS y posiciones efímeras desde Redis (sin reconstruir el mapa entre actualizaciones)."
        >
            <div
                wire:ignore
                x-data="window.busAppLiveMonitor({
                    defaultLat: @js($defaultLat),
                    defaultLng: @js($defaultLng),
                    defaultZoom: @js($defaultZoom),
                    tileUrl: @js($tileUrl),
                    tileAttribution: @js($tileAttribution),
                    polylines: @js($routePolylines),
                    directions: @js($directions),
                    initialBuses: @js($displayedBuses),
                    selectedVariantId: @js($this->resolvedVariantId()),
                })"
                style="display: flex; flex-direction: column; gap: 0.75rem;"
            >
                <div style="display: flex; justify-content: flex-end;">
                    <x-filament::button
                        type="button"
                        size="xs"
                        color="gray"
                        x-on:click="fitToVisible()"
                    >
                        Ajustar vista del mapa
                    </x-filament::button>
                </div>

                <div class="ba-live-map-shell">
                    <div x-ref="liveMap" style="width: 100%; height: 100%;"></div>
                </div>
            </div>
        </x-filament::section>

        {{-- Ephemeral Telemetry Table --}}
        <x-filament::section
            :heading="$isClustered ? 'Buses Virtuales (Clustering)' : 'Sesiones Efímeras Activas'"
            :description="$isClustered
                ? 'Agrupación en tiempo real usando los mismos umbrales del backend Go (60 m, 45°, 5.0 m/s).'
                : 'Solo lectura desde Redis. Los identificadores de sesión se muestran truncados por privacidad.'"
        >
            @if (! $snapshot['redis_available'])
                <div class="ba-live-empty">
                    Telemetría pausada mientras Redis esté sin conexión.
                </div>
            @elseif (count($displayedBuses) === 0)
                <div class="ba-live-empty">
                    No hay buses transmitiendo telemetría en este momento{{ $this->resolvedVariantId() !== null ? ' para la variante seleccionada' : '' }}.
                </div>
            @else
                <div class="ba-live-table-wrap">
                    <table class="ba-live-table">
                        <thead>
                            <tr>
                                <th>{{ $isClustered ? 'Unidad' : 'Sesión' }}</th>
                                <th>Ruta y sentido</th>
                                @if ($isClustered)
                                    <th>Confianza</th>
                                    <th>Reportes</th>
                                @endif
                                <th>Velocidad</th>
                                <th>Rumbo</th>
                                <th>Última señal</th>
                                <th>TTL restante</th>
                            </tr>
                        </thead>
                        <tbody>
                            @foreach ($displayedBuses as $bus)
                                @php
                                    $directionLabel = $directions[$bus['direction']] ?? $bus['direction'];
                                    $rowId = (string) ($bus['bus_id'] ?? $bus['session_id'] ?? '');
                                    $rowShort = (string) ($bus['bus_short'] ?? $bus['session_short'] ?? '');
                                    $confKey = (string) ($bus['confidence'] ?? 'low');
                                    $confInfo = $confidenceMeta[$confKey] ?? $confidenceMeta['low'];
                                    $reportCount = (int) ($bus['report_count'] ?? 1);
                                @endphp
                                <tr
                                    wire:key="live-bus-{{ $viewMode }}-{{ $rowId }}"
                                    class="ba-live-row-clickable"
                                    x-on:click="$dispatch('live-bus-focus', { sessionId: @js($rowId) })"
                                    title="Centrar en el mapa"
                                >
                                    <td class="ba-live-mono">
                                        {{ $rowShort }}
                                    </td>
                                    <td>
                                        <div style="display: flex; flex-wrap: wrap; align-items: center; gap: 0.5rem;">
                                            <span
                                                class="ba-live-route-pill"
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
                                    @if ($isClustered)
                                        <td>
                                            <x-filament::badge :color="$confInfo['color']">
                                                {{ $confInfo['label'] }}
                                            </x-filament::badge>
                                        </td>
                                        <td class="ba-live-mono">{{ $reportCount }}</td>
                                    @endif
                                    <td>{{ number_format((float) $bus['speed_kmh'], 1) }} km/h</td>
                                    <td>{{ number_format((float) $bus['heading'], 0) }}°</td>
                                    <td>hace {{ (int) $bus['age_seconds'] }}s</td>
                                    <td class="ba-live-mono">{{ (int) $bus['ttl_seconds'] }}s</td>
                                </tr>
                            @endforeach
                        </tbody>
                    </table>
                </div>
            @endif
        </x-filament::section>
    </div>
</x-filament-panels::page>
