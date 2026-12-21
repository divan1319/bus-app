@php
    $statePath = $getStatePath();
    $isDisabled = $isDisabled();
    $defaultLat = $field->getDefaultLat();
    $defaultLng = $field->getDefaultLng();
    $defaultZoom = $field->getDefaultZoom();
    $height = $field->getHeight();
    $tileUrl = $field->getTileUrl();
    $tileAttribution = $field->getTileAttribution();
@endphp

@once
    <style>
        .ba-map-card {
            border: 1px solid rgba(15, 23, 42, 0.14);
            border-radius: 0.75rem;
            background: #ffffff;
            overflow: hidden;
        }
        .dark .ba-map-card {
            border-color: rgba(255, 255, 255, 0.12);
            background: #18181b;
        }
        .ba-map-toolbar {
            display: flex;
            flex-wrap: wrap;
            align-items: center;
            justify-content: space-between;
            gap: 0.5rem;
            padding: 0.625rem 0.75rem;
            border-bottom: 1px solid rgba(15, 23, 42, 0.1);
            background: #f8fafc;
        }
        .dark .ba-map-toolbar {
            border-bottom-color: rgba(255, 255, 255, 0.08);
            background: #27272a;
        }
        .ba-map-toolbar-group {
            display: flex;
            flex-wrap: wrap;
            align-items: center;
            gap: 0.375rem;
        }
        .ba-map-btn {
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
            transition: background-color 120ms ease, border-color 120ms ease;
        }
        .ba-map-btn:hover:not(:disabled) {
            background: #f1f5f9;
        }
        .ba-map-btn:disabled {
            opacity: 0.5;
            cursor: not-allowed;
        }
        .dark .ba-map-btn {
            border-color: rgba(255, 255, 255, 0.14);
            background: #18181b;
            color: #f4f4f5;
        }
        .dark .ba-map-btn:hover:not(:disabled) {
            background: #3f3f46;
        }
        .ba-map-btn-primary {
            border-color: #1d4ed8;
            background: #1d4ed8;
            color: #ffffff;
        }
        .ba-map-btn-primary:hover:not(:disabled) {
            background: #1e40af;
        }
        .ba-map-btn-danger {
            border-color: rgba(220, 38, 38, 0.35);
            color: #b91c1c;
        }
        .dark .ba-map-btn-danger {
            color: #fca5a5;
        }
        .ba-map-stage {
            position: relative;
            isolation: isolate;
            z-index: 0;
            width: 100%;
        }
        .ba-map-canvas {
            width: 100%;
            height: 100%;
            min-height: 220px;
            background: #e2e8f0;
        }
        .dark .ba-map-canvas {
            background: #09090b;
        }
        .ba-map-panel {
            padding: 0.75rem;
            border-top: 1px solid rgba(15, 23, 42, 0.1);
            display: flex;
            flex-direction: column;
            gap: 0.75rem;
        }
        .dark .ba-map-panel {
            border-top-color: rgba(255, 255, 255, 0.08);
        }
        .ba-map-coords-grid {
            display: grid;
            grid-template-columns: repeat(auto-fit, minmax(180px, 1fr));
            gap: 0.75rem;
        }
        .ba-map-field-label {
            display: block;
            font-size: 0.75rem;
            font-weight: 600;
            color: #334155;
            margin-bottom: 0.25rem;
        }
        .dark .ba-map-field-label {
            color: #d4d4d8;
        }
        .ba-map-input,
        .ba-map-textarea {
            width: 100%;
            border-radius: 0.5rem;
            border: 1px solid rgba(15, 23, 42, 0.18);
            background: #ffffff;
            color: #0f172a;
            padding: 0.4375rem 0.625rem;
            font-size: 0.8125rem;
            font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
        }
        .dark .ba-map-input,
        .dark .ba-map-textarea {
            border-color: rgba(255, 255, 255, 0.16);
            background: #09090b;
            color: #fafafa;
        }
        .ba-map-hint {
            font-size: 0.75rem;
            color: #64748b;
        }
        .dark .ba-map-hint {
            color: #a1a1aa;
        }
        .ba-map-feedback-error {
            font-size: 0.75rem;
            font-weight: 500;
            color: #dc2626;
        }
        .dark .ba-map-feedback-error {
            color: #f87171;
        }
        .ba-map-feedback-ok {
            font-size: 0.75rem;
            font-weight: 500;
            color: #15803d;
        }
        .dark .ba-map-feedback-ok {
            color: #4ade80;
        }
        .ba-map-geojson-box {
            display: flex;
            flex-direction: column;
            gap: 0.5rem;
        }
    </style>

    <script>
        window.busAppPointMapPicker = window.busAppPointMapPicker || function (config) {
            return {
                state: config.state,
                isDisabled: Boolean(config.isDisabled),
                defaultLat: Number(config.defaultLat),
                defaultLng: Number(config.defaultLng),
                defaultZoom: Number(config.defaultZoom),
                tileUrl: config.tileUrl,
                tileAttribution: config.tileAttribution,
                latInput: '',
                lngInput: '',
                geoJsonOpen: false,
                geoJsonInput: '',
                inputError: null,
                geoJsonError: null,
                geoJsonSuccess: null,
                map: null,
                marker: null,
                resizeObserver: null,
                intersectionObserver: null,
                isSyncingInternal: false,

                init() {
                    this.hydrateInputsFromState(this.state);

                    this.$nextTick(() => {
                        this.initMap();
                    });

                    this.$watch('state', (value) => {
                        if (this.isSyncingInternal) {
                            return;
                        }
                        this.hydrateInputsFromState(value);
                        this.syncMarkerFromState(value, true);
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
                    if (this.map) {
                        this.map.remove();
                        this.map = null;
                        this.marker = null;
                    }
                },

                parseCoordinates(value) {
                    if (!value || typeof value !== 'object') {
                        return null;
                    }
                    const lat = Number(value.lat);
                    const lng = Number(value.lng);
                    if (
                        value.lat === null || value.lat === '' || value.lat === undefined ||
                        value.lng === null || value.lng === '' || value.lng === undefined ||
                        !Number.isFinite(lat) || !Number.isFinite(lng) ||
                        lat < -90 || lat > 90 || lng < -180 || lng > 180
                    ) {
                        return null;
                    }
                    return {
                        lat: Number(lat.toFixed(6)),
                        lng: Number(lng.toFixed(6)),
                    };
                },

                hydrateInputsFromState(value) {
                    const coords = this.parseCoordinates(value);
                    if (coords) {
                        this.latInput = coords.lat.toFixed(6);
                        this.lngInput = coords.lng.toFixed(6);
                        this.geoJsonInput = JSON.stringify({
                            type: 'Point',
                            coordinates: [coords.lng, coords.lat],
                        });
                        this.inputError = null;
                    } else {
                        this.latInput = '';
                        this.lngInput = '';
                    }
                },

                initMap() {
                    if (!window.L || !this.$refs.mapContainer || this.map) {
                        return;
                    }

                    const initial = this.parseCoordinates(this.state);
                    const center = initial ? [initial.lat, initial.lng] : [this.defaultLat, this.defaultLng];
                    const zoom = initial ? Math.max(this.defaultZoom, 15) : this.defaultZoom;

                    this.map = window.L.map(this.$refs.mapContainer, {
                        center,
                        zoom,
                        scrollWheelZoom: true,
                    });

                    window.L.tileLayer(this.tileUrl, {
                        attribution: this.tileAttribution,
                        maxZoom: 19,
                    }).addTo(this.map);

                    if (initial) {
                        this.placeOrMoveMarker(initial.lat, initial.lng, false);
                    }

                    if (!this.isDisabled) {
                        this.map.on('click', (event) => {
                            this.setCoordinates(event.latlng.lat, event.latlng.lng, false);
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

                placeOrMoveMarker(lat, lng, shouldPan) {
                    if (!this.map || !window.L) {
                        return;
                    }

                    if (!this.marker) {
                        this.marker = window.L.marker([lat, lng], {
                            draggable: !this.isDisabled,
                        }).addTo(this.map);

                        if (!this.isDisabled) {
                            this.marker.on('dragend', () => {
                                const pos = this.marker.getLatLng();
                                this.setCoordinates(pos.lat, pos.lng, false);
                            });
                        }
                    } else {
                        this.marker.setLatLng([lat, lng]);
                    }

                    this.marker.bindTooltip(`${lat.toFixed(6)}, ${lng.toFixed(6)}`, {
                        direction: 'top',
                        offset: [0, -10],
                    });

                    if (shouldPan) {
                        this.map.setView([lat, lng], Math.max(this.map.getZoom(), 15));
                    }
                },

                syncMarkerFromState(value, shouldPan) {
                    const coords = this.parseCoordinates(value);
                    if (!coords) {
                        if (this.marker && this.map) {
                            this.map.removeLayer(this.marker);
                            this.marker = null;
                        }
                        return;
                    }
                    this.placeOrMoveMarker(coords.lat, coords.lng, shouldPan);
                },

                setCoordinates(lat, lng, shouldPan) {
                    const normalizedLat = Number(Number(lat).toFixed(6));
                    const normalizedLng = Number(Number(lng).toFixed(6));

                    if (
                        !Number.isFinite(normalizedLat) || !Number.isFinite(normalizedLng) ||
                        normalizedLat < -90 || normalizedLat > 90 ||
                        normalizedLng < -180 || normalizedLng > 180
                    ) {
                        this.inputError = 'Las coordenadas deben estar en los rangos Lat [-90, 90] y Lng [-180, 180].';
                        return;
                    }

                    this.inputError = null;
                    this.geoJsonError = null;
                    this.latInput = normalizedLat.toFixed(6);
                    this.lngInput = normalizedLng.toFixed(6);
                    this.geoJsonInput = JSON.stringify({
                        type: 'Point',
                        coordinates: [normalizedLng, normalizedLat],
                    });

                    this.isSyncingInternal = true;
                    this.state = { lat: normalizedLat, lng: normalizedLng };
                    this.$nextTick(() => {
                        this.isSyncingInternal = false;
                    });

                    this.placeOrMoveMarker(normalizedLat, normalizedLng, shouldPan);
                },

                applyManualInputs() {
                    if (this.isDisabled) {
                        return;
                    }

                    const latStr = String(this.latInput ?? '').trim();
                    const lngStr = String(this.lngInput ?? '').trim();

                    if (latStr === '' && lngStr === '') {
                        this.clearPoint();
                        return;
                    }

                    if (latStr === '' || lngStr === '') {
                        this.inputError = 'Ingresa tanto la latitud como la longitud.';
                        return;
                    }

                    const lat = Number(latStr);
                    const lng = Number(lngStr);

                    if (!Number.isFinite(lat) || lat < -90 || lat > 90) {
                        this.inputError = 'La latitud debe ser un número válido entre -90 y 90.';
                        return;
                    }

                    if (!Number.isFinite(lng) || lng < -180 || lng > 180) {
                        this.inputError = 'La longitud debe ser un número válido entre -180 y 180.';
                        return;
                    }

                    this.setCoordinates(lat, lng, true);
                },

                centerSanSalvador() {
                    if (this.map) {
                        this.map.setView([this.defaultLat, this.defaultLng], this.defaultZoom);
                    }
                },

                clearPoint() {
                    if (this.isDisabled) {
                        return;
                    }

                    this.latInput = '';
                    this.lngInput = '';
                    this.geoJsonInput = '';
                    this.inputError = null;
                    this.geoJsonError = null;
                    this.geoJsonSuccess = null;

                    if (this.marker && this.map) {
                        this.map.removeLayer(this.marker);
                        this.marker = null;
                    }

                    this.isSyncingInternal = true;
                    this.state = null;
                    this.$nextTick(() => {
                        this.isSyncingInternal = false;
                    });
                },

                applyGeoJson() {
                    if (this.isDisabled) {
                        return;
                    }

                    this.geoJsonError = null;
                    this.geoJsonSuccess = null;

                    const raw = String(this.geoJsonInput ?? '').trim();
                    if (raw === '') {
                        this.geoJsonError = 'Pega un objeto GeoJSON de tipo Point antes de aplicar.';
                        return;
                    }

                    let parsed;
                    try {
                        parsed = JSON.parse(raw);
                    } catch (e) {
                        this.geoJsonError = 'JSON inválido. Verifica la sintaxis (ej. {"type":"Point","coordinates":[-89.2182,13.6929]}).';
                        return;
                    }

                    if (parsed && parsed.type === 'Feature' && parsed.geometry) {
                        parsed = parsed.geometry;
                    }

                    if (!parsed || typeof parsed !== 'object' || parsed.type !== 'Point') {
                        this.geoJsonError = 'El GeoJSON debe tener "type": "Point".';
                        return;
                    }

                    if (!Array.isArray(parsed.coordinates) || parsed.coordinates.length < 2) {
                        this.geoJsonError = 'El campo "coordinates" debe ser un arreglo [longitud, latitud].';
                        return;
                    }

                    const lng = Number(parsed.coordinates[0]);
                    const lat = Number(parsed.coordinates[1]);

                    if (!Number.isFinite(lng) || lng < -180 || lng > 180) {
                        this.geoJsonError = 'La longitud en GeoJSON debe estar entre -180 y 180.';
                        return;
                    }

                    if (!Number.isFinite(lat) || lat < -90 || lat > 90) {
                        this.geoJsonError = 'La latitud en GeoJSON debe estar entre -90 y 90.';
                        return;
                    }

                    this.setCoordinates(lat, lng, true);
                    this.geoJsonSuccess = 'Ubicación aplicada correctamente desde GeoJSON.';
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
        x-data="window.busAppPointMapPicker({
            state: $wire.{{ $applyStateBindingModifiers("\$entangle('{$statePath}')") }},
            isDisabled: @js($isDisabled),
            defaultLat: @js($defaultLat),
            defaultLng: @js($defaultLng),
            defaultZoom: @js($defaultZoom),
            tileUrl: @js($tileUrl),
            tileAttribution: @js($tileAttribution),
        })"
        class="ba-map-card"
        {{ $getExtraAttributeBag() }}
    >
        <div class="ba-map-toolbar">
            <span class="ba-map-hint">
                Haz clic en el mapa para ubicar el punto o arrastra el marcador para ajustar.
            </span>
            <div class="ba-map-toolbar-group">
                <button
                    type="button"
                    class="ba-map-btn"
                    x-on:click="centerSanSalvador()"
                >
                    Centrar en San Salvador
                </button>

                @if (! $isDisabled)
                    <button
                        type="button"
                        class="ba-map-btn ba-map-btn-danger"
                        x-show="latInput !== '' && lngInput !== ''"
                        x-on:click="clearPoint()"
                    >
                        Limpiar
                    </button>

                    <button
                        type="button"
                        class="ba-map-btn"
                        x-on:click="geoJsonOpen = !geoJsonOpen"
                    >
                        <span x-text="geoJsonOpen ? 'Ocultar GeoJSON' : 'Pegar GeoJSON (Point)'"></span>
                    </button>
                @endif
            </div>
        </div>

        <div
            wire:ignore
            class="ba-map-stage"
            style="height: {{ $height }};"
        >
            <div x-ref="mapContainer" class="ba-map-canvas"></div>
        </div>

        <div class="ba-map-panel">
            <div class="ba-map-coords-grid">
                <div>
                    <label class="ba-map-field-label" for="{{ $getId() }}-lat">
                        Latitud (-90 a 90)
                    </label>
                    <input
                        id="{{ $getId() }}-lat"
                        type="number"
                        step="any"
                        min="-90"
                        max="90"
                        placeholder="13.692900"
                        class="ba-map-input"
                        x-model="latInput"
                        x-on:change="applyManualInputs()"
                        x-on:blur="applyManualInputs()"
                        @disabled($isDisabled)
                    />
                </div>
                <div>
                    <label class="ba-map-field-label" for="{{ $getId() }}-lng">
                        Longitud (-180 a 180)
                    </label>
                    <input
                        id="{{ $getId() }}-lng"
                        type="number"
                        step="any"
                        min="-180"
                        max="180"
                        placeholder="-89.218200"
                        class="ba-map-input"
                        x-model="lngInput"
                        x-on:change="applyManualInputs()"
                        x-on:blur="applyManualInputs()"
                        @disabled($isDisabled)
                    />
                </div>
            </div>

            <p x-show="inputError" x-text="inputError" class="ba-map-feedback-error"></p>

            @if (! $isDisabled)
                <div x-show="geoJsonOpen" x-cloak class="ba-map-geojson-box">
                    <label class="ba-map-field-label" for="{{ $getId() }}-geojson">
                        Pegar GeoJSON (Point) — formato [longitud, latitud]
                    </label>
                    <textarea
                        id="{{ $getId() }}-geojson"
                        rows="3"
                        class="ba-map-textarea"
                        x-model="geoJsonInput"
                        placeholder='{"type":"Point","coordinates":[-89.2182,13.6929]}'
                    ></textarea>
                    <div class="ba-map-toolbar-group">
                        <button
                            type="button"
                            class="ba-map-btn ba-map-btn-primary"
                            x-on:click="applyGeoJson()"
                        >
                            Aplicar
                        </button>
                    </div>
                    <p x-show="geoJsonError" x-text="geoJsonError" class="ba-map-feedback-error"></p>
                    <p x-show="geoJsonSuccess" x-text="geoJsonSuccess" class="ba-map-feedback-ok"></p>
                </div>
            @endif
        </div>
    </div>
</x-dynamic-component>
