<?php

namespace Tests\Unit;

use App\Filament\Pages\LiveMonitorPage;
use App\Filament\Widgets\ActiveBusesTableWidget;
use App\Services\TelemetryMonitorService;
use Filament\Facades\Filament;
use Livewire\Features\SupportScriptsAndAssets\SupportScriptsAndAssets;
use Livewire\Livewire;
use Mockery;
use Tests\TestCase;

class FilamentLivewireRootElementTest extends TestCase
{
    public function test_custom_filament_page_and_widget_views_start_with_filament_root_component(): void
    {
        $expectedRoots = [
            resource_path('views/filament/pages/live-monitor-page.blade.php') => '<x-filament-panels::page',
            resource_path('views/filament/pages/geo-json-sync-page.blade.php') => '<x-filament-panels::page',
            resource_path('views/filament/pages/data-quality-page.blade.php') => '<x-filament-panels::page',
            resource_path('views/filament/widgets/active-buses-table-widget.blade.php') => '<x-filament-widgets::widget',
        ];

        foreach ($expectedRoots as $path => $expectedRootTag) {
            $contents = file_get_contents($path);
            $this->assertIsString($contents, "Failed reading {$path}");

            $withoutLeadingPhp = preg_replace('/^\s*@php\b.*?@endphp\s*/s', '', $contents);
            $this->assertIsString($withoutLeadingPhp);

            $this->assertStringStartsWith(
                $expectedRootTag,
                ltrim($withoutLeadingPhp),
                "{$path} must start with {$expectedRootTag} so Livewire attaches wire:id to the page/widget root instead of <style>/<script>."
            );
        }
    }

    public function test_live_monitor_page_mounts_wire_id_on_page_root_and_refreshes_on_demand(): void
    {
        Filament::setCurrentPanel(Filament::getPanel('admin'));

        $busPayload = [
            'bus_id' => 'cluster-abc12345',
            'bus_short' => 'c-abc123',
            'session_id' => 'cluster-abc12345',
            'session_short' => 'c-abc123',
            'variant_id' => 1,
            'route_code' => '11AB',
            'route_name' => 'Ruta 11AB',
            'direction' => 'outbound',
            'label' => 'Los Nogales - Terminal del sur',
            'color_hex' => '#38BDF8',
            'lat' => 13.6612,
            'lng' => -89.1885,
            'speed_mps' => 7.2,
            'speed_kmh' => 25.9,
            'heading' => 170.5,
            'updated_at' => now()->toIso8601String(),
            'age_seconds' => 1,
            'max_age_seconds' => 1,
            'ttl_seconds' => 119,
            'min_ttl_seconds' => 119,
            'max_ttl_seconds' => 119,
            'report_count' => 2,
            'confidence' => 'medium',
        ];

        $emptySnapshot = [
            'redis_available' => true,
            'error' => null,
            'total_active_buses' => 0,
            'total_virtual_buses' => 0,
            'active_variants' => 0,
            'buses' => [],
            'virtual_buses' => [],
        ];

        $populatedSnapshot = [
            'redis_available' => true,
            'error' => null,
            'total_active_buses' => 2,
            'total_virtual_buses' => 1,
            'active_variants' => 1,
            'buses' => [$busPayload],
            'virtual_buses' => [$busPayload],
        ];

        $mockTelemetry = Mockery::mock(TelemetryMonitorService::class);
        $mockTelemetry->shouldReceive('checkHealth')->andReturn([
            'postgres' => true,
            'redis' => true,
            'go_api' => true,
        ]);
        $mockTelemetry->shouldReceive('getSnapshot')
            ->with(null)
            ->andReturn($emptySnapshot, $emptySnapshot, $populatedSnapshot);
        $this->app->instance(TelemetryMonitorService::class, $mockTelemetry);

        $html = Livewire::mount(DatabaseFreeLiveMonitorPage::class);

        $this->assertMatchesRegularExpression('/^\s*<div\b[^>]*\bwire:id=/s', $html);
        $this->assertDoesNotMatchRegularExpression('/^\s*<style\b/i', $html);
        $this->assertStringContainsString('wire:poll.5s="refreshSnapshot"', $html);
        $this->assertStringContainsString('wire:click="refreshNow"', $html);
        $this->assertStringContainsString('wire:model.live="selectedVariantId"', $html);
        $this->assertStringContainsString('wire:model.live="viewMode"', $html);

        $assets = implode("\n", SupportScriptsAndAssets::getAssets());
        $this->assertStringContainsString('window.busAppLiveMonitor', $assets);
        $this->assertStringContainsString('.ba-live-stack', $assets);

        Livewire::test(DatabaseFreeLiveMonitorPage::class)
            ->assertSee('Buses virtuales: 0 (0 sesiones)')
            ->call('refreshNow')
            ->assertDispatched('live-buses-updated', buses: [$busPayload], selectedVariantId: null, viewMode: 'clustered')
            ->assertSee('Buses virtuales: 1 (2 sesiones)')
            ->assertSee('c-abc123');
    }

    public function test_active_buses_widget_mounts_wire_id_and_poll_on_widget_root(): void
    {
        Filament::setCurrentPanel(Filament::getPanel('admin'));

        $mockTelemetry = Mockery::mock(TelemetryMonitorService::class);
        $mockTelemetry->shouldReceive('getSnapshot')->andReturn([
            'redis_available' => true,
            'error' => null,
            'total_active_buses' => 0,
            'total_virtual_buses' => 0,
            'active_variants' => 0,
            'buses' => [],
            'virtual_buses' => [],
        ]);
        $this->app->instance(TelemetryMonitorService::class, $mockTelemetry);

        $html = Livewire::mount(ActiveBusesTableWidget::class);

        $this->assertMatchesRegularExpression('/^\s*<div\b[^>]*\bwire:id=/s', $html);
        $this->assertMatchesRegularExpression('/^\s*<div\b[^>]*\bwire:poll\.10s/s', $html);
        $this->assertDoesNotMatchRegularExpression('/^\s*<style\b/i', $html);
    }
}

class DatabaseFreeLiveMonitorPage extends LiveMonitorPage
{
    public function mount(): void
    {
        $this->variantOptions = [1 => '11AB · Ida — Los Nogales - Terminal del sur'];
        $this->refreshSnapshot(dispatchEvent: false);
    }

    /**
     * @return array<string, mixed>
     */
    protected function getViewData(): array
    {
        return [
            'defaultLat' => 13.6929,
            'defaultLng' => -89.2182,
            'defaultZoom' => 13,
            'tileUrl' => 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            'tileAttribution' => 'OpenStreetMap',
            'directions' => [
                'outbound' => 'Ida',
                'inbound' => 'Vuelta',
                'loop' => 'Circuito',
            ],
            'routePolylines' => [],
        ];
    }
}
