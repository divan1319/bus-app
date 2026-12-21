<?php

namespace App\Services;

use App\Enums\AdminRole;
use App\Models\AuditLog;
use BackedEnum;
use DateTimeInterface;
use Illuminate\Support\Facades\Auth;

class AuditLogger
{
    /**
     * Fields that must never be persisted into audit logs.
     *
     * @var list<string>
     */
    private const REDACTED_KEYS = [
        'password',
        'remember_token',
        'two_factor_secret',
        'two_factor_recovery_codes',
    ];

    /**
     * Record an immutable audit log entry in admin.audit_logs.
     * Never logs passenger/telemetry data, passwords, or raw PostGIS binary hex blobs.
     *
     * @param  array<string, mixed>|null  $changes
     */
    public function record(
        string $action,
        string $entityType,
        int | string | null $entityId,
        string $entityLabel,
        ?array $changes = null,
    ): AuditLog {
        $sanitizedChanges = $changes !== null ? $this->sanitizeArray($changes) : null;

        if ($sanitizedChanges === []) {
            $sanitizedChanges = null;
        }

        $rawUserId = Auth::id();
        $userId = is_numeric($rawUserId) ? (int) $rawUserId : null;

        return AuditLog::query()->create([
            'user_id' => $userId,
            'action' => mb_substr(trim($action), 0, 40),
            'entity_type' => mb_substr(trim($entityType), 0, 80),
            'entity_id' => $entityId !== null ? mb_substr((string) $entityId, 0, 64) : null,
            'entity_label' => mb_substr(trim($entityLabel), 0, 255),
            'changes' => $sanitizedChanges,
            'created_at' => now(),
        ]);
    }

    /**
     * Sanitize an attribute map for create/delete audit snapshots.
     *
     * @param  array<string, mixed>  $attributes
     * @return array<string, mixed>
     */
    public function sanitizeAttributes(array $attributes): array
    {
        return $this->sanitizeArray($attributes);
    }

    /**
     * Recursively remove sensitive keys and summarize PostGIS geometry blobs.
     *
     * @param  array<string, mixed>  $data
     * @return array<string, mixed>
     */
    private function sanitizeArray(array $data): array
    {
        $clean = [];
        $geomUpdated = false;

        foreach ($data as $key => $value) {
            if (is_string($key)) {
                if (in_array($key, self::REDACTED_KEYS, true)) {
                    continue;
                }

                if ($key === 'geom') {
                    $geomUpdated = true;

                    continue;
                }
            }

            if (is_array($value)) {
                $nested = $this->sanitizeArray($value);
                if (array_key_exists('geom_updated', $nested) && $nested['geom_updated'] === true) {
                    $geomUpdated = true;
                    unset($nested['geom_updated']);
                }
                if ($nested !== [] || ! array_is_list($value)) {
                    $clean[$key] = $nested;
                } else {
                    $clean[$key] = [];
                }

                continue;
            }

            if ($value instanceof BackedEnum) {
                $clean[$key] = $value->value;

                continue;
            }

            if ($value instanceof DateTimeInterface) {
                $clean[$key] = $value->format(DateTimeInterface::ATOM);

                continue;
            }

            // Guard against raw PostGIS EWKB hex blobs stored under any unexpected key.
            if (is_string($value) && $this->looksLikeBinaryGeometryHex($value)) {
                $geomUpdated = true;

                continue;
            }

            $clean[$key] = $value;
        }

        if ($geomUpdated) {
            $clean['geom_updated'] = true;
        }

        return $clean;
    }

    private function looksLikeBinaryGeometryHex(string $value): bool
    {
        $length = strlen($value);

        // PostGIS EWKB hex strings start with 00/01 endian byte and are at least 42 hex chars (Point).
        return $length >= 42
            && ($length % 2 === 0)
            && (str_starts_with($value, '01') || str_starts_with($value, '00'))
            && ctype_xdigit($value);
    }

    /**
     * Helper to normalize role labels cleanly for display.
     *
     * @return array<string, string>
     */
    public static function actionLabels(): array
    {
        return [
            'created' => 'Creación',
            'updated' => 'Actualización',
            'deleted' => 'Eliminación',
            'geojson_imported' => 'Importación GeoJSON',
        ];
    }

    /**
     * @return array<string, string>
     */
    public static function actionColors(): array
    {
        return [
            'created' => 'success',
            'updated' => 'info',
            'deleted' => 'danger',
            'geojson_imported' => 'warning',
        ];
    }

    /**
     * @return array<string, string>
     */
    public static function entityTypeLabels(): array
    {
        return [
            'route' => 'Ruta',
            'route_variant' => 'Variante de Ruta',
            'stop' => 'Parada',
            'point_of_interest' => 'Punto de Interés',
            'user' => 'Administrador',
            'geojson' => 'GeoJSON',
        ];
    }

    public static function formatRoleValue(mixed $value): mixed
    {
        return $value instanceof AdminRole ? $value->value : $value;
    }
}
