<?php

namespace App\Services;

use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Redis;
use Throwable;

class TelemetryMonitorService
{
    public const CLUSTER_MAX_DISTANCE_METERS = 60.0;

    public const CLUSTER_MAX_HEADING_DIFF_DEGREES = 45.0;

    public const CLUSTER_MIN_SPEED_FOR_HEADING_MPS = 1.5;

    public const CLUSTER_MAX_SPEED_DIFF_MPS = 5.0;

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
     *     total_virtual_buses: int,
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
     *     }>,
     *     virtual_buses: list<array{
     *         bus_id: string,
     *         bus_short: string,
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
     *         max_age_seconds: int,
     *         ttl_seconds: int,
     *         min_ttl_seconds: int,
     *         max_ttl_seconds: int,
     *         report_count: int,
     *         confidence: string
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
                    'total_virtual_buses' => 0,
                    'active_variants' => 0,
                    'buses' => [],
                    'virtual_buses' => [],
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

            $virtualBuses = $this->clusterBuses($buses);

            return [
                'redis_available' => true,
                'error' => null,
                'total_active_buses' => count($buses),
                'total_virtual_buses' => count($virtualBuses),
                'active_variants' => count($activeVariantIds),
                'buses' => $buses,
                'virtual_buses' => $virtualBuses,
            ];
        } catch (Throwable $e) {
            return [
                'redis_available' => false,
                'error' => $e->getMessage(),
                'total_active_buses' => 0,
                'total_virtual_buses' => 0,
                'active_variants' => 0,
                'buses' => [],
                'virtual_buses' => [],
            ];
        }
    }

    /**
     * Cluster raw session pings on the same route variant into virtual buses
     * using the exact same spatial/heading/speed thresholds as the Go backend.
     *
     * @param  list<array<string, mixed>>  $rawBuses
     * @return list<array{
     *     bus_id: string,
     *     bus_short: string,
     *     session_id: string,
     *     session_short: string,
     *     variant_id: int,
     *     route_code: string,
     *     route_name: string,
     *     direction: string,
     *     label: string,
     *     color_hex: string,
     *     lat: float,
     *     lng: float,
     *     speed_mps: float,
     *     speed_kmh: float,
     *     heading: float,
     *     updated_at: string,
     *     age_seconds: int,
     *     max_age_seconds: int,
     *     ttl_seconds: int,
     *     min_ttl_seconds: int,
     *     max_ttl_seconds: int,
     *     report_count: int,
     *     confidence: string
     * }>
     */
    public function clusterBuses(array $rawBuses): array
    {
        if ($rawBuses === []) {
            return [];
        }

        $byVariant = [];

        foreach ($rawBuses as $bus) {
            $vid = (int) ($bus['variant_id'] ?? 0);
            $byVariant[$vid][] = $bus;
        }

        $virtualBuses = [];

        foreach ($byVariant as $members) {
            usort($members, static fn (array $a, array $b): int => strcmp(
                (string) ($a['session_id'] ?? ''),
                (string) ($b['session_id'] ?? ''),
            ));

            /** @var list<list<array<string, mixed>>> $clusters */
            $clusters = [];

            foreach ($members as $candidate) {
                $placed = false;

                foreach ($clusters as $idx => $clusterMembers) {
                    $centroid = $this->computeClusterCentroid($clusterMembers);

                    if ($this->belongsToCluster($candidate, $centroid)) {
                        $clusters[$idx][] = $candidate;
                        $placed = true;
                        break;
                    }
                }

                if (! $placed) {
                    $clusters[] = [$candidate];
                }
            }

            foreach ($clusters as $clusterMembers) {
                $virtualBuses[] = $this->buildVirtualBus($clusterMembers);
            }
        }

        usort($virtualBuses, static function (array $a, array $b): int {
            return [$a['route_code'], $a['direction'], $a['bus_id']]
                <=> [$b['route_code'], $b['direction'], $b['bus_id']];
        });

        return $virtualBuses;
    }

    /**
     * Check connectivity to PostgreSQL (transit), Redis (telemetry), and the Go API (/health).
     *
     * @return array{postgres: bool, redis: bool, go_api: bool}
     */
    public function checkHealth(): array
    {
        $postgresOk = false;
        $redisOk = false;
        $goApiOk = false;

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

        try {
            $baseUrl = rtrim((string) config('transit.go_api_url', 'http://127.0.0.1:8080'), '/');
            $response = Http::timeout(2)->acceptJson()->get("{$baseUrl}/health");
            $goApiOk = $response->successful();
        } catch (Throwable) {
            $goApiOk = false;
        }

        return [
            'postgres' => $postgresOk,
            'redis' => $redisOk,
            'go_api' => $goApiOk,
        ];
    }

    /**
     * @param  list<array<string, mixed>>  $members
     * @return array{lat: float, lng: float, speed_mps: float, heading: float}
     */
    private function computeClusterCentroid(array $members): array
    {
        $count = count($members);
        $sumLat = 0.0;
        $sumLng = 0.0;
        $sumSpeed = 0.0;
        $sumSin = 0.0;
        $sumCos = 0.0;

        foreach ($members as $member) {
            $sumLat += (float) ($member['lat'] ?? 0.0);
            $sumLng += (float) ($member['lng'] ?? 0.0);
            $sumSpeed += (float) ($member['speed_mps'] ?? 0.0);
            $headingRad = deg2rad((float) ($member['heading'] ?? 0.0));
            $sumSin += sin($headingRad);
            $sumCos += cos($headingRad);
        }

        $meanHeading = rad2deg(atan2($sumSin, $sumCos));
        $meanHeading = fmod($meanHeading + 360.0, 360.0);
        if ($meanHeading >= 360.0 || $meanHeading == -0.0) {
            $meanHeading = 0.0;
        }

        return [
            'lat' => $sumLat / $count,
            'lng' => $sumLng / $count,
            'speed_mps' => $sumSpeed / $count,
            'heading' => $meanHeading,
        ];
    }

    /**
     * @param  array<string, mixed>  $candidate
     * @param  array{lat: float, lng: float, speed_mps: float, heading: float}  $centroid
     */
    private function belongsToCluster(array $candidate, array $centroid): bool
    {
        $distance = $this->haversineMeters(
            (float) ($candidate['lat'] ?? 0.0),
            (float) ($candidate['lng'] ?? 0.0),
            $centroid['lat'],
            $centroid['lng'],
        );

        if ($distance > self::CLUSTER_MAX_DISTANCE_METERS) {
            return false;
        }

        $candidateSpeed = (float) ($candidate['speed_mps'] ?? 0.0);
        if (abs($candidateSpeed - $centroid['speed_mps']) > self::CLUSTER_MAX_SPEED_DIFF_MPS) {
            return false;
        }

        if (
            $candidateSpeed >= self::CLUSTER_MIN_SPEED_FOR_HEADING_MPS
            && $centroid['speed_mps'] >= self::CLUSTER_MIN_SPEED_FOR_HEADING_MPS
        ) {
            $headingDiff = $this->circularHeadingDiffDegrees(
                (float) ($candidate['heading'] ?? 0.0),
                $centroid['heading'],
            );

            if ($headingDiff > self::CLUSTER_MAX_HEADING_DIFF_DEGREES) {
                return false;
            }
        }

        return true;
    }

    /**
     * @param  list<array<string, mixed>>  $members
     * @return array{
     *     bus_id: string,
     *     bus_short: string,
     *     session_id: string,
     *     session_short: string,
     *     variant_id: int,
     *     route_code: string,
     *     route_name: string,
     *     direction: string,
     *     label: string,
     *     color_hex: string,
     *     lat: float,
     *     lng: float,
     *     speed_mps: float,
     *     speed_kmh: float,
     *     heading: float,
     *     updated_at: string,
     *     age_seconds: int,
     *     max_age_seconds: int,
     *     ttl_seconds: int,
     *     min_ttl_seconds: int,
     *     max_ttl_seconds: int,
     *     report_count: int,
     *     confidence: string
     * }
     */
    private function buildVirtualBus(array $members): array
    {
        $reportCount = count($members);
        $centroid = $this->computeClusterCentroid($members);
        $first = $members[0];

        $sessionIds = array_map(
            static fn (array $m): string => (string) ($m['session_id'] ?? ''),
            $members,
        );
        sort($sessionIds);
        $smallestId = $sessionIds[0];

        $busId = $reportCount > 1
            ? 'cluster-' . substr($smallestId, 0, 8)
            : $smallestId;
        $busShort = $reportCount > 1
            ? 'c-' . substr($smallestId, 0, 6)
            : (strlen($smallestId) > 8 ? substr($smallestId, 0, 8) : $smallestId);

        $ages = array_map(static fn (array $m): int => (int) ($m['age_seconds'] ?? 0), $members);
        $ttls = array_map(static fn (array $m): int => (int) ($m['ttl_seconds'] ?? 0), $members);

        $latestUpdatedAt = '';
        $latestTimestamp = -1;

        foreach ($members as $member) {
            $rawTs = (string) ($member['updated_at'] ?? '');
            if ($rawTs === '') {
                continue;
            }
            try {
                $ts = CarbonImmutable::parse($rawTs)->getTimestamp();
                if ($ts >= $latestTimestamp) {
                    $latestTimestamp = $ts;
                    $latestUpdatedAt = $rawTs;
                }
            } catch (Throwable) {
                if ($latestUpdatedAt === '') {
                    $latestUpdatedAt = $rawTs;
                }
            }
        }

        $confidence = match (true) {
            $reportCount >= 3 => 'high',
            $reportCount === 2 => 'medium',
            default => 'low',
        };

        $minAge = min($ages);
        $maxAge = max($ages);
        $minTtl = min($ttls);
        $maxTtl = max($ttls);

        $roundedHeading = round($centroid['heading'], 1);
        if ($roundedHeading >= 360.0 || $roundedHeading == -0.0) {
            $roundedHeading = 0.0;
        }

        return [
            'bus_id' => $busId,
            'bus_short' => $busShort,
            'session_id' => $busId,
            'session_short' => $busShort,
            'variant_id' => (int) ($first['variant_id'] ?? 0),
            'route_code' => (string) ($first['route_code'] ?? '?'),
            'route_name' => (string) ($first['route_name'] ?? ''),
            'direction' => (string) ($first['direction'] ?? ''),
            'label' => (string) ($first['label'] ?? ''),
            'color_hex' => (string) ($first['color_hex'] ?? '#64748B'),
            'lat' => round($centroid['lat'], 6),
            'lng' => round($centroid['lng'], 6),
            'speed_mps' => round($centroid['speed_mps'], 2),
            'speed_kmh' => round($centroid['speed_mps'] * 3.6, 1),
            'heading' => $roundedHeading,
            'updated_at' => $latestUpdatedAt,
            'age_seconds' => $minAge,
            'max_age_seconds' => $maxAge,
            'ttl_seconds' => $maxTtl,
            'min_ttl_seconds' => $minTtl,
            'max_ttl_seconds' => $maxTtl,
            'report_count' => $reportCount,
            'confidence' => $confidence,
        ];
    }

    private function haversineMeters(float $lat1, float $lng1, float $lat2, float $lng2): float
    {
        $earthRadius = 6371000.0;
        $dLat = deg2rad($lat2 - $lat1);
        $dLng = deg2rad($lng2 - $lng1);

        $a = sin($dLat / 2.0) ** 2
            + cos(deg2rad($lat1)) * cos(deg2rad($lat2)) * (sin($dLng / 2.0) ** 2);

        return 2.0 * $earthRadius * atan2(sqrt($a), sqrt(max(0.0, 1.0 - $a)));
    }

    private function circularHeadingDiffDegrees(float $a, float $b): float
    {
        $diff = abs(fmod($a - $b, 360.0));

        return $diff > 180.0 ? 360.0 - $diff : $diff;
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
