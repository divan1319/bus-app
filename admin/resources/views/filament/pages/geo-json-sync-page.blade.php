<x-filament-panels::page>
    @assets
        <style>
        .ba-sync-grid {
            display: grid;
            grid-template-columns: repeat(auto-fit, minmax(320px, 1fr));
            gap: 1.5rem;
            align-items: start;
        }
        .ba-sync-summary {
            border-radius: 0.75rem;
            border: 1px solid rgba(22, 163, 74, 0.35);
            background: rgba(22, 163, 74, 0.08);
            padding: 0.875rem 1rem;
            font-size: 0.875rem;
            color: #166534;
        }
        .dark .ba-sync-summary {
            border-color: rgba(74, 222, 128, 0.3);
            background: rgba(22, 163, 74, 0.14);
            color: #bbf7d0;
        }
        .ba-sync-export-card {
            border-radius: 0.75rem;
            border: 1px solid rgba(15, 23, 42, 0.12);
            padding: 1rem;
            display: flex;
            flex-direction: column;
            gap: 0.75rem;
        }
        .dark .ba-sync-export-card {
            border-color: rgba(255, 255, 255, 0.1);
        }
        .ba-sync-export-title {
            font-size: 0.9375rem;
            font-weight: 600;
        }
        .ba-sync-export-desc {
            font-size: 0.8125rem;
            opacity: 0.78;
            line-height: 1.45;
        }
        .ba-sync-pills {
            display: flex;
            flex-wrap: wrap;
            gap: 0.5rem;
        }
        </style>
    @endassets

    <div class="ba-sync-grid">
        <x-filament::section
            heading="Importar GeoJSON"
            description="Carga idempotente hacia PostgreSQL / PostGIS. Los registros existentes se actualizan sin duplicarse."
        >
            @if ($this->canImport())
                <form wire:submit="importGeoJson" style="display: flex; flex-direction: column; gap: 1.25rem;">
                    {{ $this->form }}

                    <div style="display: flex; flex-wrap: wrap; align-items: center; gap: 0.75rem;">
                        <x-filament::button
                            type="submit"
                            icon="heroicon-o-arrow-up-tray"
                            wire:loading.attr="disabled"
                            wire:target="importGeoJson"
                        >
                            Importar GeoJSON
                        </x-filament::button>
                    </div>

                    @if ($lastImportSummary)
                        <div class="ba-sync-summary">
                            <div style="font-weight: 700; margin-bottom: 0.25rem;">
                                Última importación exitosa ({{ $lastImportSummary['imported_at'] }})
                            </div>
                            <div>{{ $lastImportSummary['message'] }}</div>
                        </div>
                    @endif
                </form>
            @else
                <div style="border-radius: 0.75rem; border: 1px solid rgba(217, 119, 6, 0.4); background: rgba(245, 158, 11, 0.1); padding: 1rem; font-size: 0.875rem; line-height: 1.5;">
                    <div style="font-weight: 700; margin-bottom: 0.25rem;">
                        Importación restringida a Super Admin
                    </div>
                    <div>
                        Tu rol actual permite exportar la red de transporte en formato GeoJSON, pero la importación masiva requiere permisos de Super Admin.
                    </div>
                </div>
            @endif
        </x-filament::section>

        <x-filament::section
            heading="Exportar GeoJSON"
            description="Descarga instantánea en formato FeatureCollection compatible con el seeder del backend Go."
        >
            <div style="display: flex; flex-direction: column; gap: 1rem;">
                <div class="ba-sync-export-card">
                    <div class="ba-sync-export-title">Rutas, variantes y paradas</div>
                    <div class="ba-sync-export-desc">
                        Exporta todas las variantes con su geometría <code>LineString</code> y la secuencia ordenada de paradas en <code>san_salvador_routes.geojson</code>.
                    </div>
                    <div class="ba-sync-pills">
                        <x-filament::badge color="primary">
                            {{ $counts['routes'] }} rutas
                        </x-filament::badge>
                        <x-filament::badge color="info">
                            {{ $counts['variants'] }} variantes
                        </x-filament::badge>
                        <x-filament::badge color="gray">
                            {{ $counts['stops'] }} paradas
                        </x-filament::badge>
                    </div>
                    <div>
                        <x-filament::button
                            type="button"
                            color="primary"
                            icon="heroicon-o-arrow-down-tray"
                            wire:click="exportRoutes"
                            wire:loading.attr="disabled"
                            wire:target="exportRoutes"
                        >
                            Descargar san_salvador_routes.geojson
                        </x-filament::button>
                    </div>
                </div>

                <div class="ba-sync-export-card">
                    <div class="ba-sync-export-title">Puntos de interés (POIs)</div>
                    <div class="ba-sync-export-desc">
                        Exporta todos los puntos de interés con geometría <code>Point</code>, nombre y categoría en <code>san_salvador_pois.geojson</code>.
                    </div>
                    <div class="ba-sync-pills">
                        <x-filament::badge color="success">
                            {{ $counts['pois'] }} puntos de interés
                        </x-filament::badge>
                    </div>
                    <div>
                        <x-filament::button
                            type="button"
                            color="gray"
                            icon="heroicon-o-arrow-down-tray"
                            wire:click="exportPois"
                            wire:loading.attr="disabled"
                            wire:target="exportPois"
                        >
                            Descargar san_salvador_pois.geojson
                        </x-filament::button>
                    </div>
                </div>
            </div>
        </x-filament::section>
    </div>
</x-filament-panels::page>
