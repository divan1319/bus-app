<?php

namespace Tests\Feature\Services;

use App\Models\RouteVariant;
use App\Services\TelemetryMonitorService;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\Config;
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

            // Health check succeeds against live Postgres + Redis.
            $health = $service->checkHealth();
            $this->assertSame(['postgres' => true, 'redis' => true], $health);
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

        $health = $service->checkHealth();
        $this->assertTrue($health['postgres']);
        $this->assertFalse($health['redis']);
    }
}
