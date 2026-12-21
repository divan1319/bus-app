<?php

namespace Tests\Feature\Services;

use App\Models\RouteVariant;
use App\Services\TelemetryMonitorService;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\Config;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Redis;
use Illuminate\Support\Str;
use Tests\TestCase;

class TelemetryMonitorServiceTest extends TestCase
{
    public function test_telemetry_redis_connection_uses_empty_prefix_and_reads_active_buses(): void
    {
        $this->assertSame('', config('database.redis.telemetry.options.prefix'));

        $redis = Redis::connection('telemetry');
        $variant = RouteVariant::query()->with('route')->first();
        $variantId = $variant !== null ? (int) $variant->id : 999991;
        $createdSyntheticZset = $variant === null;

        $sessionId = 'test-' . Str::uuid()->toString();
        $staleSessionId = 'stale-' . Str::uuid()->toString();
        $switchedSessionId = 'switched-' . Str::uuid()->toString();

        $zsetKey = "telemetry:variant:{$variantId}";
        $sessionKey = "telemetry:session:{$sessionId}";
        $switchedKey = "telemetry:session:{$switchedSessionId}";
        $zsetExistedBefore = (int) $redis->exists($zsetKey) > 0;

        $updatedAt = CarbonImmutable::now('UTC')->subSeconds(5)->toIso8601ZuluString();

        $payload = json_encode([
            'session_id' => $sessionId,
            'variant_id' => $variantId,
            'lat' => 13.6982,
            'lng' => -89.2015,
            'speed' => 10.0,
            'heading' => 275.4,
            'updated_at' => $updatedAt,
        ], JSON_THROW_ON_ERROR);

        $switchedPayload = json_encode([
            'session_id' => $switchedSessionId,
            'variant_id' => $variantId + 1000,
            'lat' => 13.7000,
            'lng' => -89.2100,
            'speed' => 5.0,
            'heading' => 90.0,
            'updated_at' => $updatedAt,
        ], JSON_THROW_ON_ERROR);

        try {
            $nowScore = CarbonImmutable::now('UTC')->getTimestamp();

            $redis->setex($sessionKey, 90, $payload);
            $redis->setex($switchedKey, 90, $switchedPayload);
            $redis->zadd($zsetKey, $nowScore, $sessionId);
            $redis->zadd($zsetKey, $nowScore - 10, $staleSessionId); // No session key -> must be skipped read-only
            $redis->zadd($zsetKey, $nowScore - 2, $switchedSessionId); // Different variant_id -> must be skipped

            // Confirm no prefix was added by checking exact key presence in SCAN.
            $scanResult = $redis->scan('0', ['MATCH' => $sessionKey, 'COUNT' => 100]);
            $this->assertIsArray($scanResult);
            $this->assertContains($sessionKey, $scanResult[1]);

            $service = app(TelemetryMonitorService::class);

            // Full snapshot includes our test bus.
            $snapshot = $service->getSnapshot();
            $this->assertTrue($snapshot['redis_available']);
            $this->assertNull($snapshot['error']);
            $this->assertGreaterThanOrEqual(1, $snapshot['total_active_buses']);
            $this->assertGreaterThanOrEqual(1, $snapshot['active_variants']);

            // Filtered snapshot by variantId returns exact enriched data.
            $filtered = $service->getSnapshot($variantId);
            $this->assertTrue($filtered['redis_available']);
            $this->assertNull($filtered['error']);

            $bus = collect($filtered['buses'])->firstWhere('session_id', $sessionId);
            $this->assertNotNull($bus);
            $this->assertSame(substr($sessionId, 0, 8), $bus['session_short']);
            $this->assertSame($variantId, $bus['variant_id']);
            $this->assertEqualsWithDelta(13.6982, $bus['lat'], 0.00001);
            $this->assertEqualsWithDelta(-89.2015, $bus['lng'], 0.00001);
            $this->assertSame(10.0, $bus['speed_mps']);
            $this->assertSame(36.0, $bus['speed_kmh']);
            $this->assertSame(275.4, $bus['heading']);
            $this->assertGreaterThanOrEqual(4, $bus['age_seconds']);
            $this->assertGreaterThan(0, $bus['ttl_seconds']);
            $this->assertLessThanOrEqual(90, $bus['ttl_seconds']);

            if ($variant !== null && $variant->route !== null) {
                $this->assertSame($variant->route->code, $bus['route_code']);
                $this->assertSame($variant->route->name, $bus['route_name']);
                $this->assertSame($variant->direction, $bus['direction']);
                $this->assertSame($variant->label, $bus['label']);
                $this->assertSame($variant->route->color_hex, $bus['color_hex']);
            }

            // Stale and switched sessions are filtered out, yet Redis ZSET was NOT mutated (read-only guarantee).
            $this->assertNull(collect($filtered['buses'])->firstWhere('session_id', $staleSessionId));
            $this->assertNull(collect($filtered['buses'])->firstWhere('session_id', $switchedSessionId));
            $this->assertNotNull($redis->zscore($zsetKey, $staleSessionId));

            // Health check succeeds against live Postgres + Redis + faked Go API /health.
            Http::fake([
                '*/health' => Http::response(['status' => 'ok'], 200),
            ]);

            $health = $service->checkHealth();
            $this->assertSame(['postgres' => true, 'redis' => true, 'go_api' => true], $health);
        } finally {
            $redis->del([$sessionKey, $switchedKey]);
            $redis->zrem($zsetKey, $sessionId, $staleSessionId, $switchedSessionId);

            if ($createdSyntheticZset || ! $zsetExistedBefore) {
                if ((int) $redis->zcard($zsetKey) === 0) {
                    $redis->del([$zsetKey]);
                }
            }
        }
    }

    public function test_graceful_degradation_when_redis_is_unavailable(): void
    {
        Config::set('database.redis.telemetry_unreachable', [
            'host' => '127.0.0.1',
            'port' => 6399,
            'database' => 0,
            'timeout' => 0.3,
            'read_write_timeout' => 0.3,
            'options' => [
                'prefix' => '',
            ],
        ]);
        Redis::purge('telemetry_unreachable');

        $service = new TelemetryMonitorService('telemetry_unreachable');

        $snapshot = $service->getSnapshot();
        $this->assertFalse($snapshot['redis_available']);
        $this->assertNotEmpty($snapshot['error']);
        $this->assertSame(0, $snapshot['total_active_buses']);
        $this->assertSame(0, $snapshot['active_variants']);
        $this->assertSame([], $snapshot['buses']);

        Http::fake([
            '*/health' => Http::response(['status' => 'degraded'], 503),
        ]);

        $health = $service->checkHealth();
        $this->assertTrue($health['postgres']);
        $this->assertFalse($health['redis']);
        $this->assertFalse($health['go_api']);
    }

    public function test_cluster_buses_groups_nearby_matching_pings_and_separates_distinct_buses(): void
    {
        $service = new TelemetryMonitorService();
        $baseTs = CarbonImmutable::now('UTC');

        $rawBuses = [
            // Cluster A (high confidence: 3 pings within 60 m, heading wraps around 350°/0°/10°).
            [
                'session_id' => 'bbbbbbbb-0000-0000-0000-000000000002',
                'session_short' => 'bbbbbbbb',
                'variant_id' => 1,
                'route_code' => '42',
                'route_name' => 'Ruta 42',
                'direction' => 'outbound',
                'label' => 'Hacia Escalón',
                'color_hex' => '#1D4ED8',
                'lat' => 13.70000,
                'lng' => -89.20000,
                'speed_mps' => 8.0,
                'speed_kmh' => 28.8,
                'heading' => 350.0,
                'updated_at' => $baseTs->subSeconds(8)->toIso8601ZuluString(),
                'age_seconds' => 8,
                'ttl_seconds' => 80,
            ],
            [
                'session_id' => 'aaaaaaaa-0000-0000-0000-000000000001',
                'session_short' => 'aaaaaaaa',
                'variant_id' => 1,
                'route_code' => '42',
                'route_name' => 'Ruta 42',
                'direction' => 'outbound',
                'label' => 'Hacia Escalón',
                'color_hex' => '#1D4ED8',
                'lat' => 13.70010, // ~11 m north
                'lng' => -89.20000,
                'speed_mps' => 9.0,
                'speed_kmh' => 32.4,
                'heading' => 10.0,
                'updated_at' => $baseTs->subSeconds(3)->toIso8601ZuluString(),
                'age_seconds' => 3,
                'ttl_seconds' => 115,
            ],
            [
                'session_id' => 'cccccccc-0000-0000-0000-000000000003',
                'session_short' => 'cccccccc',
                'variant_id' => 1,
                'route_code' => '42',
                'route_name' => 'Ruta 42',
                'direction' => 'outbound',
                'label' => 'Hacia Escalón',
                'color_hex' => '#1D4ED8',
                'lat' => 13.70005,
                'lng' => -89.20005,
                'speed_mps' => 8.5,
                'speed_kmh' => 30.6,
                'heading' => 0.0,
                'updated_at' => $baseTs->subSeconds(5)->toIso8601ZuluString(),
                'age_seconds' => 5,
                'ttl_seconds' => 95,
            ],
            // Separated by opposite heading (> 45° at >= 1.5 m/s) -> low confidence singleton.
            [
                'session_id' => 'dddddddd-0000-0000-0000-000000000004',
                'session_short' => 'dddddddd',
                'variant_id' => 1,
                'route_code' => '42',
                'route_name' => 'Ruta 42',
                'direction' => 'outbound',
                'label' => 'Hacia Escalón',
                'color_hex' => '#1D4ED8',
                'lat' => 13.70005,
                'lng' => -89.20002,
                'speed_mps' => 8.5,
                'speed_kmh' => 30.6,
                'heading' => 180.0,
                'updated_at' => $baseTs->subSeconds(4)->toIso8601ZuluString(),
                'age_seconds' => 4,
                'ttl_seconds' => 100,
            ],
            // Separated by speed diff (> 5.0 m/s) -> low confidence singleton.
            [
                'session_id' => 'eeeeeeee-0000-0000-0000-000000000005',
                'session_short' => 'eeeeeeee',
                'variant_id' => 1,
                'route_code' => '42',
                'route_name' => 'Ruta 42',
                'direction' => 'outbound',
                'label' => 'Hacia Escalón',
                'color_hex' => '#1D4ED8',
                'lat' => 13.70005,
                'lng' => -89.20002,
                'speed_mps' => 16.0,
                'speed_kmh' => 57.6,
                'heading' => 0.0,
                'updated_at' => $baseTs->subSeconds(2)->toIso8601ZuluString(),
                'age_seconds' => 2,
                'ttl_seconds' => 110,
            ],
            // Cluster B (medium confidence: 2 slow pings < 1.5 m/s ignoring heading diff).
            [
                'session_id' => 'ffffffff-0000-0000-0000-000000000006',
                'session_short' => 'ffffffff',
                'variant_id' => 1,
                'route_code' => '42',
                'route_name' => 'Ruta 42',
                'direction' => 'outbound',
                'label' => 'Hacia Escalón',
                'color_hex' => '#1D4ED8',
                'lat' => 13.70500, // > 500 m away
                'lng' => -89.20500,
                'speed_mps' => 0.5,
                'speed_kmh' => 1.8,
                'heading' => 20.0,
                'updated_at' => $baseTs->subSeconds(6)->toIso8601ZuluString(),
                'age_seconds' => 6,
                'ttl_seconds' => 90,
            ],
            [
                'session_id' => '11111111-0000-0000-0000-000000000007',
                'session_short' => '11111111',
                'variant_id' => 1,
                'route_code' => '42',
                'route_name' => 'Ruta 42',
                'direction' => 'outbound',
                'label' => 'Hacia Escalón',
                'color_hex' => '#1D4ED8',
                'lat' => 13.70505,
                'lng' => -89.20505,
                'speed_mps' => 0.8,
                'speed_kmh' => 2.9,
                'heading' => 200.0,
                'updated_at' => $baseTs->subSeconds(4)->toIso8601ZuluString(),
                'age_seconds' => 4,
                'ttl_seconds' => 105,
            ],
        ];

        $clusters = $service->clusterBuses($rawBuses);

        $this->assertCount(4, $clusters);

        $highCluster = collect($clusters)->firstWhere('bus_id', 'cluster-aaaaaaaa');
        $this->assertNotNull($highCluster);
        $this->assertSame(3, $highCluster['report_count']);
        $this->assertSame('high', $highCluster['confidence']);
        $this->assertEqualsWithDelta(8.5, $highCluster['speed_mps'], 0.01);
        $this->assertEqualsWithDelta(0.0, $highCluster['heading'], 0.5);
        $this->assertSame(3, $highCluster['age_seconds']);
        $this->assertSame(8, $highCluster['max_age_seconds']);
        $this->assertSame(80, $highCluster['min_ttl_seconds']);
        $this->assertSame(115, $highCluster['max_ttl_seconds']);

        $mediumCluster = collect($clusters)->firstWhere('bus_id', 'cluster-11111111');
        $this->assertNotNull($mediumCluster);
        $this->assertSame(2, $mediumCluster['report_count']);
        $this->assertSame('medium', $mediumCluster['confidence']);

        $lowClusters = collect($clusters)->where('confidence', 'low');
        $this->assertCount(2, $lowClusters);
    }
}
