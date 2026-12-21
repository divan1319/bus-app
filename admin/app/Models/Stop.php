<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Casts\Attribute;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsToMany;
use Illuminate\Support\Facades\DB;

class Stop extends Model
{
    protected $connection = 'transit';

    protected $table = 'stops';

    public $timestamps = false;

    /**
     * @var list<string>
     */
    protected $fillable = [
        'name',
        'reference_note',
        'geom',
    ];

    /**
     * @var list<string>
     */
    protected $hidden = [
        'geom',
    ];

    /**
     * Prevent NULL writes to NOT NULL DEFAULT '' reference_note column.
     *
     * @return Attribute<string, string>
     */
    protected function referenceNote(): Attribute
    {
        return Attribute::make(
            get: static fn (?string $value): string => $value ?? '',
            set: static fn (?string $value): string => $value ?? '',
        );
    }

    /**
     * @return BelongsToMany<RouteVariant, $this>
     */
    public function routeVariants(): BelongsToMany
    {
        return $this->belongsToMany(RouteVariant::class, 'route_variant_stops', 'stop_id', 'route_variant_id')
            ->withPivot('sequence_order');
    }

    /**
     * Include lat, lng, and GeoJSON representation extracted from PostGIS Point geometry.
     *
     * @param  Builder<self>  $query
     * @return Builder<self>
     */
    public function scopeWithCoordinates(Builder $query): Builder
    {
        if (empty($query->getQuery()->columns)) {
            $query->select('stops.*');
        }

        return $query->selectRaw(
            'ST_Y(stops.geom) AS lat, ' .
            'ST_X(stops.geom) AS lng, ' .
            'ST_AsGeoJSON(stops.geom) AS geom_geojson'
        );
    }

    /**
     * Return ['lat' => float, 'lng' => float] for this stop, querying PostGIS if not preloaded.
     *
     * @return array{lat: float, lng: float}|null
     */
    public function getCoordinates(): ?array
    {
        if (
            array_key_exists('lat', $this->attributes) &&
            array_key_exists('lng', $this->attributes) &&
            $this->attributes['lat'] !== null &&
            $this->attributes['lng'] !== null
        ) {
            return [
                'lat' => (float) $this->attributes['lat'],
                'lng' => (float) $this->attributes['lng'],
            ];
        }

        if (! $this->exists || $this->getKey() === null) {
            return null;
        }

        $row = DB::connection($this->getConnectionName() ?? 'transit')->selectOne(
            'SELECT ST_Y(geom) AS lat, ST_X(geom) AS lng FROM stops WHERE id = ?',
            [$this->getKey()]
        );

        if ($row === null || $row->lat === null || $row->lng === null) {
            return null;
        }

        return [
            'lat' => (float) $row->lat,
            'lng' => (float) $row->lng,
        ];
    }
}
