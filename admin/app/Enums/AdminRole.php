<?php

namespace App\Enums;

enum AdminRole: string
{
    case SuperAdmin = 'super_admin';
    case Operator = 'operador';
    case Viewer = 'visor';

    public function label(): string
    {
        return match ($this) {
            self::SuperAdmin => 'Super Admin',
            self::Operator => 'Operador',
            self::Viewer => 'Visor',
        };
    }

    public function color(): string
    {
        return match ($this) {
            self::SuperAdmin => 'danger',
            self::Operator => 'warning',
            self::Viewer => 'gray',
        };
    }

    public function canManageTransit(): bool
    {
        return match ($this) {
            self::SuperAdmin, self::Operator => true,
            self::Viewer => false,
        };
    }

    public function canManageUsers(): bool
    {
        return $this === self::SuperAdmin;
    }

    public function canImportGeoJson(): bool
    {
        return $this === self::SuperAdmin;
    }

    public function canViewAuditLogs(): bool
    {
        return $this === self::SuperAdmin;
    }

    /**
     * @return array<string, string>
     */
    public static function options(): array
    {
        $options = [];

        foreach (self::cases() as $case) {
            $options[$case->value] = $case->label();
        }

        return $options;
    }
}
