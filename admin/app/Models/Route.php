<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Casts\Attribute;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\HasMany;

class Route extends Model
{
    protected $connection = 'transit';

    protected $table = 'routes';

    public $timestamps = true;

    /**
     * @var list<string>
     */
    protected $fillable = [
        'code',
        'name',
        'description',
        'color_hex',
        'is_active',
    ];

    /**
     * @return array<string, string>
     */
    protected function casts(): array
    {
        return [
            'is_active' => 'boolean',
            'created_at' => 'datetime',
            'updated_at' => 'datetime',
        ];
    }

    /**
     * Prevent NULL writes to NOT NULL DEFAULT '' description column.
     *
     * @return Attribute<string, string>
     */
    protected function description(): Attribute
    {
        return Attribute::make(
            get: static fn (?string $value): string => $value ?? '',
            set: static fn (?string $value): string => $value ?? '',
        );
    }

    /**
     * Ensure fixed-length CHAR(7) values are trimmed cleanly on read.
     *
     * @return Attribute<string, string>
     */
    protected function colorHex(): Attribute
    {
        return Attribute::make(
            get: static fn (?string $value): string => $value !== null ? trim($value) : '',
            set: static fn (?string $value): string => strtoupper(trim((string) $value)),
        );
    }

    /**
     * @return HasMany<RouteVariant, $this>
     */
    public function variants(): HasMany
    {
        return $this->hasMany(RouteVariant::class, 'route_id');
    }
}
