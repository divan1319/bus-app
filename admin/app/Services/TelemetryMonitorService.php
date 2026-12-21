<?php

namespace App\Services;

use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Redis;
use Throwable;

class TelemetryMonitorService
{
    public function __construct(
        private readonly string $redisConnection = 'telemetry',
    ) {}

    /**
     * Read-only snapshot of active bus telemetry sessions from Redis enriched with PostGIS route metadata.
     *
     * @return array{
     *     redis_available: bool,
     *     error: ?string,
     *     total_active_buses: int,
     *     active_variants: int,
     *     buses: list<array{
     *         session_id: string,
     *         session_short: string,
     *         variant_id: int,
     *         route_code: string,
     *         route_name: string,
     *         direction: string,
     *         label: string,
     *         color_hex: string,
     *         lat: float,
     *         lng: float,
     *         speed_mps: float,
     *         speed_kmh: float,
     *         heading: float,
     *         updated_at: string,
     *         age_seconds: int,
     *         ttl_seconds: int
     *     }>
     * }
     */
    public function getSnapshot(?int $variantId = null): array
    {
        try {
            $redis = Redis::connection($this->redisConnection);
            $variantKeys = $variantId !== null
                ? ["telemetry:variant:{$variantId}"]
                : $this->scanVariantKeys($redis);

            // Ensure Redis connectivity is verified even when filtering a single variant.
            $sessionsByVariant = [];

            foreach ($variantKeys as $zsetKey) {
                $parsedVariantId = $this->parseVariantIdFromKey($zsetKey);

                if ($parsedVariantId === null) {
                    continue;
                }

                $sessionIds = $redis->zrange($zsetKey, 0, -1);

                if (! is_array($sessionIds) || $sessionIds === []) {
                    continue;
                }

                $sessionsByVariant[$parsedVariantId] = array_values(array_map('strval', $sessionIds));
            }

            if ($sessionsByVariant === []) {
                return [
                    'redis_available' => true,
                    'error' => null,
                    'total_active_buses' => 0,
                    'active_variants' => 0,
                    'buses' => [],
                ];
            }

            $variantMeta = $this->loadVariantMetadata(array_keys($sessionsByVariant));
            $nowTimestamp = CarbonImmutable::now('UTC')->getTimestamp();

            $buses = [];
            $seenSessions = [];
            $activeVariantIds = [];

            foreach ($sessionsByVariant as $vid => $sessionIds) {
                $sessionKeys = array_map(
                    static fn (string $sid): string => "telemetry:session:{$sid}",
                    $sessionIds,
                );

                $rawPayloads = $redis->mget($sessionKeys);

                if (! is_array($rawPayloads)) {
                    continue;
                }

                foreach ($sessionIds as $idx => $sid) {
                    if (isset($seenSessions[$sid])) {
                        continue;
                    }

                    $raw = $rawPayloads[$idx] ?? null;

                    if (! is_string($raw) || $raw === '') {
                        continue;
                    }

                    $decoded = json_decode($raw, true);

                    if (! is_array($decoded)) {
                        continue;
                    }

                    $storedVariantId = (int) ($decoded['variant_id'] ?? 0);

                    // Match Go's guard for sessions that switched variants before lazy ZSET pruning.
                    if ($storedVariantId !== $vid) {
                        continue;
                    }

                    $ttl = (int) $redis->ttl($sessionKeys[$idx]);

                    if ($ttl === -2) {
                        continue;
                    }

                    $speedMps = (float) ($decoded['speed'] ?? 0.0);
                    $heading = (float) ($decoded['heading'] ?? 0.0);
                    $updatedAtRaw = (string) ($decoded['updated_at'] ?? '');
                    $ageSeconds = $this->calculateAgeSeconds($updatedAtRaw, $nowTimestamp);

                    $meta = $variantMeta[$vid] ?? [
                        'route_code' => '?',
                        'route_name' => "Variante #{$vid}",
                        'direction' => '',
                        'label' => '',
                        'color_hex' => '#64748B',
                    ];

                    $buses[] = [
                        'session_id' => $sid,
                        'session_short' => strlen($sid) > 8 ? substr($sid, 0, 8) : $sid,
                        'variant_id' => $vid,
                        'route_code' => $meta['route_code'],
                        'route_name' => $meta['route_name'],
                        'direction' => $meta['direction'],
                        'label' => $meta['label'],
                        'color_hex' => $meta['color_hex'],
                        'lat' => (float) ($decoded['lat'] ?? 0.0),
                        'lng' => (float) ($decoded['lng'] ?? 0.0),
                        'speed_mps' => round($speedMps, 2),
                        'speed_kmh' => round($speedMps * 3.6, 1),
                        'heading' => round($heading, 1),
                        'updated_at' => $updatedAtRaw,
                        'age_seconds' => $ageSeconds,
                        'ttl_seconds' => $ttl,
                    ];

                    $seenSessions[$sid] = true;
                    $activeVariantIds[$vid] = true;
                }
            }

            usort($buses, static function (array $a, array $b): int {
                return [$a['route_code'], $a['direction'], $a['session_id']]
                    <=> [$b['route_code'], $b['direction'], $b['session_id']];
            });

            return [
                'redis_available' => true,
                'error' => null,
                'total_active_buses' => count($buses),
                'active_variants' => count($activeVariantIds),
                'buses' => $buses,
            ];
        } catch (Throwable $e) {
            return [
                'redis_available' => false,
                'error' => $e->getMessage(),
                'total_active_buses' => 0,
                'active_variants' => 0,
                'buses' => [],
            ];
        }
    }

    /**
     * Check connectivity to PostgreSQL (transit) and Redis (telemetry).
     *
     * @return array{postgres: bool, redis: bool}
     */
    public function checkHealth(): array
    {
        $postgresOk = false;
        $redisOk = false;

        try {
            DB::connection('transit')->selectOne('SELECT 1 AS ok');
            $postgresOk = true;
        } catch (Throwable) {
            $postgresOk = false;
        }

        try {
            Redis::connection($this->redisConnection)->ping();
            $redisOk = true;
        } catch (Throwable) {
            $redisOk = false;
        }

        return [
            'postgres' => $postgresOk,
            'redis' => $redisOk,
        ];
    }

    /**
     * Discover all telemetry:variant:* ZSET keys using cursor-based SCAN (non-blocking, read-only).
     *
     * @param  mixed  $redis
     * @return list<string>
     */
    private function scanVariantKeys(mixed $redis): array
    {
        $keys = [];
        $cursor = '0';

        do {
            $result = $redis->scan($cursor, [
                'MATCH' => 'telemetry:variant:*',
                'COUNT' => 100,
            ]);

            if (! is_array($result) || count($result) < 2) {
                break;
            }

            $cursor = (string) $result[0];
            $batch = is_array($result[1]) ? $result[1] : [];

            foreach ($batch as $key) {
                if (is_string($key)) {
                    $keys[$key] = true;
                }
            }
        } while ($cursor !== '0');

        return array_keys($keys);
    }

    private function parseVariantIdFromKey(string $key): ?int
    {
        if (! preg_match('/^telemetry:variant:(\d+)$/', $key, $matches)) {
            return null;
        }

        return (int) $matches[1];
    }

    /**
     * @param  list<int>  $variantIds
     * @return array<int, array{route_code: string, route_name: string, direction: string, label: string, color_hex: string}>
     */
    private function loadVariantMetadata(array $variantIds): array
    {
        if ($variantIds === []) {
            return [];
        }

        try {
            $placeholders = implode(', ', array_fill(0, count($variantIds), '?'));
            $rows = DB::connection('transit')->select(
                <<<SQL
                SELECT
                    rv.id AS variant_id,
                    r.code AS route_code,
                    r.name AS route_name,
                    rv.direction AS direction,
                    rv.label AS label,
                    TRIM(r.color_hex) AS color_hex
                FROM route_variants rv
                INNER JOIN routes r ON r.id = rv.route_id
                WHERE rv.id IN ({$placeholders})
                SQL,
                $variantIds
            );

            $map = [];

            foreach ($rows as $row) {
                $map[(int) $row->variant_id] = [
                    'route_code' => (string) $row->route_code,
                    'route_name' => (string) $row->route_name,
                    'direction' => (string) $row->direction,
                    'label' => (string) $row->label,
                    'color_hex' => trim((string) $row->color_hex),
                ];
            }

            return $map;
        } catch (Throwable) {
            return [];
        }
    }

    private function calculateAgeSeconds(string $updatedAtRaw, int $nowTimestamp): int
    {
        if ($updatedAtRaw === '') {
            return 0;
        }

        try {
            $updatedTimestamp = CarbonImmutable::parse($updatedAtRaw)->getTimestamp();

            return max(0, $nowTimestamp - $updatedTimestamp);
        } catch (Throwable) {
            return 0;
        }
    }
}
