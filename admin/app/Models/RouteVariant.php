<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\BelongsToMany;
use Illuminate\Support\Facades\DB;

class RouteVariant extends Model
{
    public const DIRECTIONS = ['outbound', 'inbound', 'loop'];

    protected $connection = 'transit';

    protected $table = 'route_variants';

    public $timestamps = false;

    /**
     * @var list<string>
     */
    protected $fillable = [
        'route_id',
        'direction',
        'label',
        'geom',
        'is_active',
    ];

    /**
     * @var list<string>
     */
    protected $hidden = [
        'geom',
    ];

    /**
     * @return array<string, string>
     */
    protected function casts(): array
    {
        return [
            'route_id' => 'integer',
            'is_active' => 'boolean',
        ];
    }

    /**
     * @return BelongsTo<Route, $this>
     */
    public function route(): BelongsTo
    {
        return $this->belongsTo(Route::class, 'route_id');
    }

    /**
     * @return BelongsToMany<Stop, $this>
     */
    public function orderedStops(): BelongsToMany
    {
        return $this->belongsToMany(Stop::class, 'route_variant_stops', 'route_variant_id', 'stop_id')
            ->withPivot('sequence_order')
            ->orderBy('route_variant_stops.sequence_order');
    }

    /**
     * Include GeoJSON representation, geodesic length in meters, and vertex count.
     *
     * @param  Builder<self>  $query
     * @return Builder<self>
     */
    public function scopeWithGeoJson(Builder $query): Builder
    {
        if (empty($query->getQuery()->columns)) {
            $query->select('route_variants.*');
        }

        return $query->selectRaw(
            'ST_AsGeoJSON(route_variants.geom) AS geom_geojson, ' .
            'ST_Length(route_variants.geom::geography) AS length_meters, ' .
            'ST_NPoints(route_variants.geom) AS point_count'
        );
    }

    /**
     * Return the LineString GeoJSON string for this variant.
     */
    public function getGeoJsonString(): ?string
    {
        if (array_key_exists('geom_geojson', $this->attributes) && $this->attributes['geom_geojson'] !== null) {
            return (string) $this->attributes['geom_geojson'];
        }

        $connection = $this->getConnectionName() ?? 'transit';

        if ($this->exists && $this->getKey() !== null) {
            $row = DB::connection($connection)->selectOne(
                'SELECT ST_AsGeoJSON(geom) AS geom_geojson FROM route_variants WHERE id = ?',
                [$this->getKey()]
            );

            return $row?->geom_geojson !== null ? (string) $row->geom_geojson : null;
        }

        if (! empty($this->attributes['geom'])) {
            $row = DB::connection($connection)->selectOne(
                'SELECT ST_AsGeoJSON(?::geometry) AS geom_geojson',
                [$this->attributes['geom']]
            );

            return $row?->geom_geojson !== null ? (string) $row->geom_geojson : null;
        }

        return null;
    }
}
