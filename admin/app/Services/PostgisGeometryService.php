<?php

namespace App\Services;

use Illuminate\Support\Facades\DB;
use InvalidArgumentException;
use JsonException;

class PostgisGeometryService
{
    /**
     * Convert validated WGS84 (lat, lng) into PostGIS EWKB hex with SRID 4326.
     */
    public function pointToEwkb(float $lat, float $lng): string
    {
        $this->assertValidLatLng($lat, $lng);

        // PostGIS ST_MakePoint expects (lng, lat).
        $row = DB::connection('transit')->selectOne(
            'SELECT ST_SetSRID(ST_MakePoint(?, ?), 4326) AS geom',
            [$lng, $lat]
        );

        if ($row === null || ! is_string($row->geom) || $row->geom === '') {
            throw new InvalidArgumentException('No se pudo generar la geometría del punto en PostGIS.');
        }

        return $row->geom;
    }

    /**
     * Validate and convert a GeoJSON LineString into PostGIS EWKB hex with SRID 4326.
     *
     * @param  string|array<string, mixed>  $geoJson
     */
    public function lineStringGeoJsonToEwkb(string|array $geoJson): string
    {
        $normalized = $this->normalizeLineStringGeoJson($geoJson);

        $row = DB::connection('transit')->selectOne(
            'SELECT ST_SetSRID(ST_GeomFromGeoJSON(?), 4326) AS geom',
            [$normalized]
        );

        if ($row === null || ! is_string($row->geom) || $row->geom === '') {
            throw new InvalidArgumentException('No se pudo generar la geometría de la trayectoria en PostGIS.');
        }

        return $row->geom;
    }

    /**
     * Normalize a GeoJSON Point (or Feature wrapping a Point) into ['lat' => float, 'lng' => float].
     *
     * @param  string|array<string, mixed>  $geoJson
     * @return array{lat: float, lng: float}
     */
    public function normalizePointGeoJson(string|array $geoJson): array
    {
        $data = $this->decodeGeoJson($geoJson, 'punto');

        if (($data['type'] ?? null) === 'Feature' && is_array($data['geometry'] ?? null)) {
            $data = $data['geometry'];
        }

        if (($data['type'] ?? null) !== 'Point') {
            throw new InvalidArgumentException('La geometría debe ser de tipo GeoJSON Point.');
        }

        $coordinates = $data['coordinates'] ?? null;

        if (! is_array($coordinates) || count($coordinates) < 2) {
            throw new InvalidArgumentException('El punto GeoJSON debe incluir coordenadas válidas [longitud, latitud].');
        }

        [$lng, $lat] = $this->parseCoordinatePair($coordinates, 'del punto');

        return [
            'lat' => $lat,
            'lng' => $lng,
        ];
    }

    /**
     * Normalize and validate a GeoJSON LineString (or Feature wrapping a LineString) into canonical JSON.
     *
     * @param  string|array<string, mixed>  $geoJson
     */
    public function normalizeLineStringGeoJson(string|array $geoJson): string
    {
        $data = $this->decodeGeoJson($geoJson, 'trayectoria');

        if (($data['type'] ?? null) === 'Feature' && is_array($data['geometry'] ?? null)) {
            $data = $data['geometry'];
        }

        if (($data['type'] ?? null) !== 'LineString') {
            throw new InvalidArgumentException('La geometría debe ser de tipo GeoJSON LineString.');
        }

        $coordinates = $data['coordinates'] ?? null;

        if (! is_array($coordinates) || ! array_is_list($coordinates) || count($coordinates) < 2) {
            throw new InvalidArgumentException('La trayectoria LineString debe contener al menos 2 vértices válidos.');
        }

        $normalized = [];

        foreach ($coordinates as $index => $pair) {
            if (! is_array($pair) || count($pair) < 2) {
                $position = $index + 1;
                throw new InvalidArgumentException("El vértice #{$position} del LineString no tiene un par [longitud, latitud] válido.");
            }

            [$lng, $lat] = $this->parseCoordinatePair($pair, "en el vértice #".($index + 1));
            $normalized[] = [$lng, $lat];
        }

        try {
            return json_encode([
                'type' => 'LineString',
                'coordinates' => $normalized,
            ], JSON_THROW_ON_ERROR);
        } catch (JsonException $e) {
            throw new InvalidArgumentException('No se pudo serializar el GeoJSON de la trayectoria.', 0, $e);
        }
    }

    /**
     * Extract validated [lng, lat] coordinate pairs from a GeoJSON LineString string.
     *
     * @return list<array{0: float, 1: float}>
     */
    public function extractLineStringCoordinates(string $geoJson): array
    {
        $normalized = $this->normalizeLineStringGeoJson($geoJson);

        try {
            /** @var array{type: string, coordinates: list<array{0: float, 1: float}>} $decoded */
            $decoded = json_decode($normalized, true, 512, JSON_THROW_ON_ERROR);
        } catch (JsonException $e) {
            throw new InvalidArgumentException('No se pudo leer las coordenadas del GeoJSON LineString.', 0, $e);
        }

        return array_values(array_map(
            static fn (array $pair): array => [(float) $pair[0], (float) $pair[1]],
            $decoded['coordinates'],
        ));
    }

    /**
     * @param  string|array<string, mixed>  $geoJson
     * @return array<string, mixed>
     */
    private function decodeGeoJson(string|array $geoJson, string $context): array
    {
        if (is_string($geoJson)) {
            $trimmed = trim($geoJson);

            if ($trimmed === '') {
                throw new InvalidArgumentException("El GeoJSON de {$context} no puede estar vacío.");
            }

            try {
                $decoded = json_decode($trimmed, true, 512, JSON_THROW_ON_ERROR);
            } catch (JsonException $e) {
                throw new InvalidArgumentException("El GeoJSON de {$context} no es un JSON válido.", 0, $e);
            }

            if (! is_array($decoded)) {
                throw new InvalidArgumentException("El GeoJSON de {$context} debe ser un objeto JSON.");
            }

            return $decoded;
        }

        return $geoJson;
    }

    /**
     * @param  array<int|string, mixed>  $pair
     * @return array{0: float, 1: float}
     */
    private function parseCoordinatePair(array $pair, string $context): array
    {
        if (! array_key_exists(0, $pair) || ! array_key_exists(1, $pair)) {
            throw new InvalidArgumentException("Coordenadas inválidas {$context}: se esperaba [longitud, latitud].");
        }

        $rawLng = $pair[0];
        $rawLat = $pair[1];

        if ((! is_int($rawLng) && ! is_float($rawLng) && ! is_numeric($rawLng)) || (! is_int($rawLat) && ! is_float($rawLat) && ! is_numeric($rawLat))) {
            throw new InvalidArgumentException("Las coordenadas {$context} deben ser valores numéricos.");
        }

        $lng = (float) $rawLng;
        $lat = (float) $rawLat;

        $this->assertValidLatLng($lat, $lng);

        return [$lng, $lat];
    }

    private function assertValidLatLng(float $lat, float $lng): void
    {
        if (! is_finite($lat) || $lat < -90.0 || $lat > 90.0) {
            throw new InvalidArgumentException('La latitud debe estar entre -90 y 90 grados.');
        }

        if (! is_finite($lng) || $lng < -180.0 || $lng > 180.0) {
            throw new InvalidArgumentException('La longitud debe estar entre -180 y 180 grados.');
        }
    }
}
