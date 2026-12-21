<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Facades\DB;

class PointOfInterest extends Model
{
    protected $connection = 'transit';

    protected $table = 'points_of_interest';

    public $timestamps = false;

    /**
     * @var list<string>
     */
    protected $fillable = [
        'name',
        'category',
        'geom',
    ];

    /**
     * @var list<string>
     */
    protected $hidden = [
        'geom',
    ];

    /**
     * Include lat, lng, and GeoJSON representation extracted from PostGIS Point geometry.
     *
     * @param  Builder<self>  $query
     * @return Builder<self>
     */
    public function scopeWithCoordinates(Builder $query): Builder
    {
        if (empty($query->getQuery()->columns)) {
            $query->select('points_of_interest.*');
        }

        return $query->selectRaw(
            'ST_Y(points_of_interest.geom) AS lat, ' .
            'ST_X(points_of_interest.geom) AS lng, ' .
            'ST_AsGeoJSON(points_of_interest.geom) AS geom_geojson'
        );
    }

    /**
     * Return ['lat' => float, 'lng' => float] for this POI, querying PostGIS if not preloaded.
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
            'SELECT ST_Y(geom) AS lat, ST_X(geom) AS lng FROM points_of_interest WHERE id = ?',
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
