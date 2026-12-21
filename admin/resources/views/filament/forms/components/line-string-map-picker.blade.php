@php
    $statePath = $getStatePath();
    $isDisabled = $isDisabled();
    $defaultLat = $field->getDefaultLat();
    $defaultLng = $field->getDefaultLng();
    $defaultZoom = $field->getDefaultZoom();
    $height = $field->getHeight();
    $routeColor = $field->getRouteColor();
    $referenceStops = $field->getReferenceStops();
    $tileUrl = $field->getTileUrl();
    $tileAttribution = $field->getTileAttribution();
@endphp

@once
    <style>
        .ba-ls-card {
            border: 1px solid rgba(15, 23, 42, 0.14);
            border-radius: 0.75rem;
            background: #ffffff;
            overflow: hidden;
        }
        .dark .ba-ls-card {
            border-color: rgba(255, 255, 255, 0.12);
            background: #18181b;
        }
        .ba-ls-toolbar {
            display: flex;
            flex-wrap: wrap;
            align-items: center;
            justify-content: space-between;
            gap: 0.5rem;
            padding: 0.625rem 0.75rem;
            border-bottom: 1px solid rgba(15, 23, 42, 0.1);
            background: #f8fafc;
        }
        .dark .ba-ls-toolbar {
            border-bottom-color: rgba(255, 255, 255, 0.08);
            background: #27272a;
        }
        .ba-ls-group {
            display: flex;
            flex-wrap: wrap;
            align-items: center;
            gap: 0.375rem;
        }
        .ba-ls-btn {
            display: inline-flex;
            align-items: center;
            gap: 0.375rem;
            padding: 0.375rem 0.625rem;
            font-size: 0.75rem;
            font-weight: 600;
            line-height: 1.1;
            border-radius: 0.5rem;
            border: 1px solid rgba(15, 23, 42, 0.16);
            background: #ffffff;
            color: #1e293b;
            cursor: pointer;
            transition: background-color 120ms ease;
        }
        .ba-ls-btn:hover:not(:disabled) {
            background: #f1f5f9;
        }
        .ba-ls-btn:disabled {
            opacity: 0.45;
            cursor: not-allowed;
        }
        .dark .ba-ls-btn {
            border-color: rgba(255, 255, 255, 0.14);
            background: #18181b;
            color: #f4f4f5;
        }
        .dark .ba-ls-btn:hover:not(:disabled) {
            background: #3f3f46;
        }
        .ba-ls-btn-primary {
            border-color: #1d4ed8;
            background: #1d4ed8;
            color: #ffffff;
        }
        .ba-ls-btn-primary:hover:not(:disabled) {
            background: #1e40af;
        }
        .ba-ls-btn-danger {
            border-color: rgba(220, 38, 38, 0.35);
            color: #b91c1c;
        }
        .dark .ba-ls-btn-danger {
            color: #fca5a5;
        }
        .ba-ls-stats {
            display: flex;
            flex-wrap: wrap;
            align-items: center;
            justify-content: space-between;
            gap: 0.5rem;
            padding: 0.5rem 0.75rem;
            border-top: 1px solid rgba(15, 23, 42, 0.1);
            background: #f8fafc;
            font-size: 0.75rem;
            color: #334155;
        }
        .dark .ba-ls-stats {
            border-top-color: rgba(255, 255, 255, 0.08);
            background: #27272a;
            color: #d4d4d8;
        }
        .ba-ls-badge {
            display: inline-flex;
            align-items: center;
            gap: 0.375rem;
            padding: 0.1875rem 0.5rem;
            border-radius: 9999px;
            font-weight: 600;
            font-size: 0.75rem;
            background: rgba(29, 78, 216, 0.1);
            color: #1d4ed8;
        }
        .dark .ba-ls-badge {
            background: rgba(59, 130, 246, 0.18);
            color: #93c5fd;
        }
        .ba-ls-badge-warn {
            background: rgba(217, 119, 6, 0.14);
            color: #b45309;
        }
        .dark .ba-ls-badge-warn {
            background: rgba(245, 158, 11, 0.2);
            color: #fcd34d;
        }
        .ba-ls-stage {
            position: relative;
            isolation: isolate;
            z-index: 0;
            width: 100%;
        }
        .ba-ls-canvas {
            width: 100%;
            height: 100%;
            min-height: 260px;
            background: #e2e8f0;
        }
        .dark .ba-ls-canvas {
            background: #09090b;
        }
        .ba-ls-panel {
            padding: 0.75rem;
            border-top: 1px solid rgba(15, 23, 42, 0.1);
            display: flex;
            flex-direction: column;
            gap: 0.5rem;
        }
        .dark .ba-ls-panel {
            border-top-color: rgba(255, 255, 255, 0.08);
        }
        .ba-ls-label {
            display: block;
            font-size: 0.75rem;
            font-weight: 600;
            color: #334155;
        }
        .dark .ba-ls-label {
            color: #d4d4d8;
        }
        .ba-ls-textarea {
            width: 100%;
            border-radius: 0.5rem;
            border: 1px solid rgba(15, 23, 42, 0.18);
            background: #ffffff;
            color: #0f172a;
            padding: 0.5rem 0.625rem;
            font-size: 0.75rem;
            font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
        }
        .dark .ba-ls-textarea {
            border-color: rgba(255, 255, 255, 0.16);
            background: #09090b;
            color: #fafafa;
        }
        .ba-ls-vertex-icon {
            display: flex;
            align-items: center;
            justify-content: center;
            width: 24px;
            height: 24px;
            border-radius: 9999px;
            border: 2px solid #ffffff;
            color: #ffffff;
            font-size: 11px;
            font-weight: 700;
            box-shadow: 0 2px 6px rgba(15, 23, 42, 0.35);
            user-select: none;
        }
        .ba-ls-popup-btn {
            margin-top: 6px;
            display: inline-block;
            padding: 3px 8px;
            border-radius: 5px;
            border: 1px solid #dc2626;
            background: #dc2626;
            color: #ffffff;
            font-size: 11px;
            font-weight: 600;
            cursor: pointer;
        }
        .ba-ls-feedback-error {
            font-size: 0.75rem;
            font-weight: 500;
            color: #dc2626;
        }
        .dark .ba-ls-feedback-error {
            color: #f87171;
        }
        .ba-ls-feedback-ok {
            font-size: 0.75rem;
            font-weight: 500;
            color: #15803d;
        }
        .dark .ba-ls-feedback-ok {
            color: #4ade80;
        }
    </style>

    <script>
        window.busAppLineStringMapPicker = window.busAppLineStringMapPicker || function (config) {
            return {
                state: config.state,
                isDisabled: Boolean(config.isDisabled),
                defaultLat: Number(config.defaultLat),
                defaultLng: Number(config.defaultLng),
                defaultZoom: Number(config.defaultZoom),
                routeColor: config.routeColor || '#1D4ED8',
                referenceStops: Array.isArray(config.referenceStops) ? config.referenceStops : [],
                tileUrl: config.tileUrl,
                tileAttribution: config.tileAttribution,
                coordinates: [], // [[lng, lat], ...]
                geoJsonOpen: false,
                geoJsonInput: '',
                geoJsonError: null,
                geoJsonSuccess: null,
                copyStatus: null,
                map: null,
                polyline: null,
                vertexLayer: null,
                stopLayer: null,
                resizeObserver: null,
                intersectionObserver: null,
                metaObserver: null,
                isSyncingInternal: false,

                get vertexCount() {
                    return this.coordinates.length;
                },

                get lengthKm() {
                    if (this.coordinates.length < 2) {
                        return '0.00';
                    }
                    let meters = 0;
                    for (let i = 1; i < this.coordinates.length; i++) {
                        meters += this.haversineMeters(
                            this.coordinates[i - 1][1],
                            this.coordinates[i - 1][0],
                            this.coordinates[i][1],
                            this.coordinates[i][0]
                        );
                    }
                    return (meters / 1000).toFixed(2);
                },

                init() {
                    this.coordinates = this.parseStateCoordinates(this.state);
                    this.syncGeoJsonTextarea();

                    this.$nextTick(() => {
                        this.initMap();
                        this.observeMetaBridge();
                    });

                    this.$watch('state', (value) => {
                        if (this.isSyncingInternal) {
                            return;
                        }
                        this.coordinates = this.parseStateCoordinates(value);
                        this.syncGeoJsonTextarea();
                        this.redrawGeometry();
                    });
                },

                destroy() {
                    if (this.resizeObserver) {
                        this.resizeObserver.disconnect();
                        this.resizeObserver = null;
                    }
                    if (this.intersectionObserver) {
                        this.intersectionObserver.disconnect();
                        this.intersectionObserver = null;
                    }
                    if (this.metaObserver) {
                        this.metaObserver.disconnect();
                        this.metaObserver = null;
                    }
                    if (this.map) {
                        this.map.remove();
                        this.map = null;
                    }
                },

                observeMetaBridge() {
                    const bridge = this.$refs.metaBridge;
                    if (!bridge || typeof MutationObserver === 'undefined') {
                        return;
                    }
                    this.metaObserver = new MutationObserver(() => {
                        const nextColor = bridge.dataset.routeColor || '#1D4ED8';
                        if (nextColor !== this.routeColor) {
                            this.routeColor = nextColor;
                            this.redrawGeometry();
                        }
                        if (bridge.dataset.referenceStops) {
                            try {
                                const parsedStops = JSON.parse(bridge.dataset.referenceStops);
                                if (Array.isArray(parsedStops)) {
                                    this.referenceStops = parsedStops;
                                    this.redrawReferenceStops();
                                }
                            } catch (e) {
                                // Ignore malformed attribute update
                            }
                        }
                    });
                    this.metaObserver.observe(bridge, {
                        attributes: true,
                        attributeFilter: ['data-route-color', 'data-reference-stops'],
                    });
                },

                parseStateCoordinates(raw) {
                    if (!raw) {
                        return [];
                    }

                    let parsed = raw;
                    if (typeof raw === 'string') {
                        const trimmed = raw.trim();
                        if (trimmed === '') {
                            return [];
                        }
                        try {
                            parsed = JSON.parse(trimmed);
                        } catch (e) {
                            return [];
                        }
                    }

                    if (parsed && parsed.type === 'Feature' && parsed.geometry) {
                        parsed = parsed.geometry;
                    }

                    if (!parsed || typeof parsed !== 'object' || parsed.type !== 'LineString' || !Array.isArray(parsed.coordinates)) {
                        return [];
                    }

                    const valid = [];
                    for (const pair of parsed.coordinates) {
                        if (!Array.isArray(pair) || pair.length < 2) {
                            continue;
                        }
                        const lng = Number(pair[0]);
                        const lat = Number(pair[1]);
                        if (
                            Number.isFinite(lng) && Number.isFinite(lat) &&
                            lng >= -180 && lng <= 180 &&
                            lat >= -90 && lat <= 90
                        ) {
                            valid.push([Number(lng.toFixed(6)), Number(lat.toFixed(6))]);
                        }
                    }
                    return valid;
                },

                initMap() {
                    if (!window.L || !this.$refs.mapContainer || this.map) {
                        return;
                    }

                    this.map = window.L.map(this.$refs.mapContainer, {
                        center: [this.defaultLat, this.defaultLng],
                        zoom: this.defaultZoom,
                        scrollWheelZoom: true,
                    });

                    window.L.tileLayer(this.tileUrl, {
                        attribution: this.tileAttribution,
                        maxZoom: 19,
                    }).addTo(this.map);

                    this.stopLayer = window.L.layerGroup().addTo(this.map);
                    this.vertexLayer = window.L.layerGroup().addTo(this.map);

                    this.redrawReferenceStops();
                    this.redrawGeometry();

                    if (this.coordinates.length >= 2) {
                        this.fitBounds();
                    } else if (this.coordinates.length === 1) {
                        this.map.setView([this.coordinates[0][1], this.coordinates[0][0]], 15);
                    }

                    if (!this.isDisabled) {
                        this.map.on('click', (event) => {
                            this.appendVertex(event.latlng.lat, event.latlng.lng);
                        });
                    }

                    const invalidate = () => {
                        if (this.map) {
                            this.map.invalidateSize({ pan: false });
                        }
                    };

                    setTimeout(invalidate, 150);
                    setTimeout(invalidate, 500);

                    if (typeof ResizeObserver !== 'undefined') {
                        this.resizeObserver = new ResizeObserver(invalidate);
                        this.resizeObserver.observe(this.$refs.mapContainer);
                    }

                    if (typeof IntersectionObserver !== 'undefined') {
                        this.intersectionObserver = new IntersectionObserver((entries) => {
                            if (entries.some((entry) => entry.isIntersecting)) {
                                setTimeout(invalidate, 50);
                            }
                        });
                        this.intersectionObserver.observe(this.$refs.mapContainer);
                    }
                },

                redrawReferenceStops() {
                    if (!this.map || !this.stopLayer || !window.L) {
                        return;
                    }
                    this.stopLayer.clearLayers();

                    for (const stop of this.referenceStops) {
                        const lat = Number(stop.lat);
                        const lng = Number(stop.lng);
                        if (!Number.isFinite(lat) || !Number.isFinite(lng)) {
                            continue;
                        }

                        const label = stop.sequence_order
                            ? `#${stop.sequence_order} ${stop.name || 'Parada'}`
                            : (stop.name || 'Parada');

                        window.L.circleMarker([lat, lng], {
                            radius: 5,
                            color: '#475569',
                            weight: 1.5,
                            fillColor: '#ffffff',
                            fillOpacity: 0.85,
                            interactive: true,
                        })
                            .bindTooltip(label, { direction: 'top', opacity: 0.9 })
                            .addTo(this.stopLayer);
                    }
                },

                redrawGeometry() {
                    if (!this.map || !this.vertexLayer || !window.L) {
                        return;
                    }

                    const latLngs = this.coordinates.map(([lng, lat]) => [lat, lng]);

                    if (this.polyline) {
                        this.polyline.setLatLngs(latLngs);
                        this.polyline.setStyle({ color: this.routeColor });
                    } else {
                        this.polyline = window.L.polyline(latLngs, {
                            color: this.routeColor,
                            weight: 4,
                            opacity: 0.9,
                            lineJoin: 'round',
                        }).addTo(this.map);
                    }

                    this.vertexLayer.clearLayers();

                    this.coordinates.forEach(([lng, lat], idx) => {
                        const isFirst = idx === 0;
                        const isLast = idx === this.coordinates.length - 1 && this.coordinates.length > 1;
                        const bgColor = isFirst ? '#15803d' : (isLast ? '#b91c1c' : this.routeColor);

                        const icon = window.L.divIcon({
                            className: '',
                            html: `<div class="ba-ls-vertex-icon" style="background:${bgColor};">${idx + 1}</div>`,
                            iconSize: [24, 24],
                            iconAnchor: [12, 12],
                        });

                        const marker = window.L.marker([lat, lng], {
                            icon,
                            draggable: !this.isDisabled,
                        }).addTo(this.vertexLayer);

                        if (!this.isDisabled) {
                            marker.on('drag', (event) => {
                                const pos = event.target.getLatLng();
                                this.coordinates[idx] = [
                                    Number(pos.lng.toFixed(6)),
                                    Number(pos.lat.toFixed(6)),
                                ];
                                if (this.polyline) {
                                    this.polyline.setLatLngs(this.coordinates.map(([cLng, cLat]) => [cLat, cLng]));
                                }
                            });

                            marker.on('dragend', () => {
                                this.commitState();
                            });

                            marker.on('contextmenu', (event) => {
                                if (event.originalEvent) {
                                    event.originalEvent.preventDefault();
                                }
                                this.removeVertex(idx);
                            });

                            const popupContainer = document.createElement('div');
                            popupContainer.style.fontSize = '12px';
                            popupContainer.innerHTML = `
                                <div style="font-weight:700;">Vértice #${idx + 1}</div>
                                <div style="font-family:monospace;font-size:11px;margin-top:2px;">${lat.toFixed(6)}, ${lng.toFixed(6)}</div>
                            `;
                            const removeBtn = document.createElement('button');
                            removeBtn.type = 'button';
                            removeBtn.className = 'ba-ls-popup-btn';
                            removeBtn.textContent = 'Eliminar';
                            removeBtn.addEventListener('click', () => {
                                this.map.closePopup();
                                this.removeVertex(idx);
                            });
                            popupContainer.appendChild(removeBtn);
                            marker.bindPopup(popupContainer);
                        } else {
                            marker.bindTooltip(`Vértice #${idx + 1}`, { direction: 'top' });
                        }
                    });
                },

                commitState() {
                    const serialized = this.coordinates.length > 0
                        ? JSON.stringify({
                            type: 'LineString',
                            coordinates: this.coordinates,
                        })
                        : null;

                    this.geoJsonInput = serialized ?? '';
                    this.isSyncingInternal = true;
                    this.state = serialized;
                    this.$nextTick(() => {
                        this.isSyncingInternal = false;
                    });
                },

                syncGeoJsonTextarea() {
                    this.geoJsonInput = this.coordinates.length > 0
                        ? JSON.stringify({
                            type: 'LineString',
                            coordinates: this.coordinates,
                        }, null, 2)
                        : '';
                },

                appendVertex(lat, lng) {
                    if (this.isDisabled) {
                        return;
                    }
                    this.geoJsonError = null;
                    this.geoJsonSuccess = null;
                    this.coordinates.push([
                        Number(Number(lng).toFixed(6)),
                        Number(Number(lat).toFixed(6)),
                    ]);
                    this.redrawGeometry();
                    this.commitState();
                },

                removeVertex(index) {
                    if (this.isDisabled || index < 0 || index >= this.coordinates.length) {
                        return;
                    }
                    this.coordinates.splice(index, 1);
                    this.redrawGeometry();
                    this.commitState();
                },

                undoLastVertex() {
                    if (this.isDisabled || this.coordinates.length === 0) {
                        return;
                    }
                    this.coordinates.pop();
                    this.redrawGeometry();
                    this.commitState();
                },

                reverseDirection() {
                    if (this.isDisabled || this.coordinates.length < 2) {
                        return;
                    }
                    this.coordinates = [...this.coordinates].reverse();
                    this.redrawGeometry();
                    this.commitState();
                },

                clearTrace() {
                    if (this.isDisabled || this.coordinates.length === 0) {
                        return;
                    }
                    this.coordinates = [];
                    this.geoJsonError = null;
                    this.geoJsonSuccess = null;
                    this.redrawGeometry();
                    this.commitState();
                },

                fitBounds() {
                    if (!this.map || !window.L) {
                        return;
                    }

                    if (this.coordinates.length >= 2) {
                        const bounds = window.L.latLngBounds(
                            this.coordinates.map(([lng, lat]) => [lat, lng])
                        );
                        this.map.fitBounds(bounds, { padding: [32, 32] });
                        return;
                    }

                    if (this.coordinates.length === 1) {
                        this.map.setView([this.coordinates[0][1], this.coordinates[0][0]], 15);
                        return;
                    }

                    if (this.referenceStops.length > 0) {
                        const stopBounds = window.L.latLngBounds(
                            this.referenceStops.map((s) => [Number(s.lat), Number(s.lng)])
                        );
                        this.map.fitBounds(stopBounds, { padding: [32, 32] });
                        return;
                    }

                    this.map.setView([this.defaultLat, this.defaultLng], this.defaultZoom);
                },

                applyGeoJson() {
                    if (this.isDisabled) {
                        return;
                    }

                    this.geoJsonError = null;
                    this.geoJsonSuccess = null;

                    const raw = String(this.geoJsonInput ?? '').trim();
                    if (raw === '') {
                        this.geoJsonError = 'Pega un objeto GeoJSON LineString antes de aplicar.';
                        return;
                    }

                    let parsed;
                    try {
                        parsed = JSON.parse(raw);
                    } catch (e) {
                        this.geoJsonError = 'JSON inválido. Verifica el formato del GeoJSON LineString.';
                        return;
                    }

                    if (parsed && parsed.type === 'Feature' && parsed.geometry) {
                        parsed = parsed.geometry;
                    }

                    if (!parsed || typeof parsed !== 'object' || parsed.type !== 'LineString') {
                        this.geoJsonError = 'El GeoJSON debe tener "type": "LineString".';
                        return;
                    }

                    if (!Array.isArray(parsed.coordinates) || parsed.coordinates.length < 2) {
                        this.geoJsonError = 'El LineString debe contener al menos 2 pares de coordenadas [longitud, latitud].';
                        return;
                    }

                    const normalized = [];
                    for (let i = 0; i < parsed.coordinates.length; i++) {
                        const pair = parsed.coordinates[i];
                        if (!Array.isArray(pair) || pair.length < 2) {
                            this.geoJsonError = `La coordenada #${i + 1} no es un par [longitud, latitud] válido.`;
                            return;
                        }
                        const lng = Number(pair[0]);
                        const lat = Number(pair[1]);
                        if (!Number.isFinite(lng) || lng < -180 || lng > 180) {
                            this.geoJsonError = `La longitud en el vértice #${i + 1} debe estar entre -180 y 180.`;
                            return;
                        }
                        if (!Number.isFinite(lat) || lat < -90 || lat > 90) {
                            this.geoJsonError = `La latitud en el vértice #${i + 1} debe estar entre -90 y 90.`;
                            return;
                        }
                        normalized.push([Number(lng.toFixed(6)), Number(lat.toFixed(6))]);
                    }

                    this.coordinates = normalized;
                    this.redrawGeometry();
                    this.commitState();
                    this.fitBounds();
                    this.geoJsonSuccess = `Trazo aplicado correctamente (${normalized.length} vértices).`;
                },

                async copyGeoJson() {
                    const text = this.coordinates.length > 0
                        ? JSON.stringify({
                            type: 'LineString',
                            coordinates: this.coordinates,
                        }, null, 2)
                        : '';

                    if (text === '') {
                        return;
                    }

                    try {
                        if (navigator.clipboard && navigator.clipboard.writeText) {
                            await navigator.clipboard.writeText(text);
                        } else {
                            const temp = document.createElement('textarea');
                            temp.value = text;
                            document.body.appendChild(temp);
                            temp.select();
                            document.execCommand('copy');
                            document.body.removeChild(temp);
                        }
                        this.copyStatus = 'Copiado al portapapeles';
                        setTimeout(() => {
                            this.copyStatus = null;
                        }, 2000);
                    } catch (e) {
                        this.copyStatus = 'No se pudo copiar';
                    }
                },

                haversineMeters(lat1, lng1, lat2, lng2) {
                    const toRad = (deg) => (deg * Math.PI) / 180;
                    const earthRadius = 6371000;
                    const dLat = toRad(lat2 - lat1);
                    const dLng = toRad(lng2 - lng1);
                    const a = Math.sin(dLat / 2) ** 2 +
                        Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2;
                    return 2 * earthRadius * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
                },
            };
        };
    </script>
@endonce

<x-dynamic-component
    :component="$getFieldWrapperView()"
    :field="$field"
>
    <div
        x-data="window.busAppLineStringMapPicker({
            state: $wire.{{ $applyStateBindingModifiers("\$entangle('{$statePath}')") }},
            isDisabled: @js($isDisabled),
            defaultLat: @js($defaultLat),
            defaultLng: @js($defaultLng),
            defaultZoom: @js($defaultZoom),
            routeColor: @js($routeColor),
            referenceStops: @js($referenceStops),
            tileUrl: @js($tileUrl),
            tileAttribution: @js($tileAttribution),
        })"
        class="ba-ls-card"
        {{ $getExtraAttributeBag() }}
    >
        {{-- Reactive bridge outside wire:ignore so dynamic route color and reference stops sync cleanly --}}
        <span
            x-ref="metaBridge"
            data-route-color="{{ $routeColor }}"
            data-reference-stops='@json($referenceStops)'
            style="display: none;"
        ></span>

        <div class="ba-ls-toolbar">
            <div class="ba-ls-group">
                @if (! $isDisabled)
                    <button
                        type="button"
                        class="ba-ls-btn"
                        x-on:click="undoLastVertex()"
                        x-bind:disabled="vertexCount === 0"
                    >
                        Deshacer último punto
                    </button>

                    <button
                        type="button"
                        class="ba-ls-btn"
                        x-on:click="reverseDirection()"
                        x-bind:disabled="vertexCount < 2"
                    >
                        Invertir sentido
                    </button>

                    <button
                        type="button"
                        class="ba-ls-btn ba-ls-btn-danger"
                        x-on:click="clearTrace()"
                        x-bind:disabled="vertexCount === 0"
                    >
                        Limpiar trazo
                    </button>
                @endif

                <button
                    type="button"
                    class="ba-ls-btn"
                    x-on:click="fitBounds()"
                >
                    Ajustar vista
                </button>
            </div>

            <div class="ba-ls-group">
                <button
                    type="button"
                    class="ba-ls-btn"
                    x-on:click="geoJsonOpen = !geoJsonOpen"
                >
                    <span x-text="geoJsonOpen ? 'Ocultar GeoJSON' : 'Editar / Pegar GeoJSON (LineString)'"></span>
                </button>
            </div>
        </div>

        <div
            wire:ignore
            class="ba-ls-stage"
            style="height: {{ $height }};"
        >
            <div x-ref="mapContainer" class="ba-ls-canvas"></div>
        </div>

        <div class="ba-ls-stats">
            <div class="ba-ls-group">
                <span class="ba-ls-badge" x-bind:class="vertexCount === 1 ? 'ba-ls-badge-warn' : ''">
                    <span x-text="vertexCount"></span>
                    <span x-text="vertexCount === 1 ? 'vértice' : 'vértices'"></span>
                </span>

                <span class="ba-ls-badge">
                    Longitud aprox.: <span x-text="lengthKm"></span> km
                </span>

                <span x-show="vertexCount === 1" class="ba-ls-badge ba-ls-badge-warn">
                    Agrega al menos 2 vértices para formar un LineString válido
                </span>
            </div>

            <span style="opacity: 0.8;">
                Clic en mapa: agregar · Arrastrar vértice: mover · Clic derecho o popup: eliminar
            </span>
        </div>

        <div x-show="geoJsonOpen" x-cloak class="ba-ls-panel">
            <label class="ba-ls-label" for="{{ $getId() }}-geojson">
                Editar / Pegar GeoJSON (LineString)
            </label>
            <textarea
                id="{{ $getId() }}-geojson"
                rows="5"
                class="ba-ls-textarea"
                x-model="geoJsonInput"
                placeholder='{"type":"LineString","coordinates":[[-89.2182,13.6929],[-89.1912,13.6978]]}'
                @disabled($isDisabled)
            ></textarea>
            <div class="ba-ls-group">
                @if (! $isDisabled)
                    <button
                        type="button"
                        class="ba-ls-btn ba-ls-btn-primary"
                        x-on:click="applyGeoJson()"
                    >
                        Aplicar GeoJSON
                    </button>
                @endif

                <button
                    type="button"
                    class="ba-ls-btn"
                    x-on:click="copyGeoJson()"
                    x-bind:disabled="vertexCount === 0"
                >
                    Copiar GeoJSON
                </button>

                <span x-show="copyStatus" x-text="copyStatus" class="ba-ls-feedback-ok"></span>
            </div>
            <p x-show="geoJsonError" x-text="geoJsonError" class="ba-ls-feedback-error"></p>
            <p x-show="geoJsonSuccess" x-text="geoJsonSuccess" class="ba-ls-feedback-ok"></p>
        </div>
    </div>
</x-dynamic-component>
