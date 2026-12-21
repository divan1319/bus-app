<?php

return [

    /*
    |--------------------------------------------------------------------------
    | Map & Tile Configuration
    |--------------------------------------------------------------------------
    */

    'tile_url' => env('MAP_TILE_URL', 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'),

    'tile_attribution' => env(
        'MAP_TILE_ATTRIBUTION',
        '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors'
    ),

    'default_lat' => (float) env('MAP_DEFAULT_LAT', 13.6929),

    'default_lng' => (float) env('MAP_DEFAULT_LNG', -89.2182),

    'default_zoom' => (int) env('MAP_DEFAULT_ZOOM', 13),

    /*
    |--------------------------------------------------------------------------
    | Go Backend Integration
    |--------------------------------------------------------------------------
    */

    'go_api_url' => env('GO_API_URL', 'http://127.0.0.1:8080'),

    'telemetry_session_ttl' => (int) env('TELEMETRY_SESSION_TTL', 120),

    /*
    |--------------------------------------------------------------------------
    | Domain Labels (Spanish)
    |--------------------------------------------------------------------------
    */

    'directions' => [
        'outbound' => 'Ida',
        'inbound' => 'Vuelta',
        'loop' => 'Circuito',
    ],

    'poi_categories' => [
        'landmark' => 'Lugar emblemático',
        'plaza' => 'Plaza',
        'hospital' => 'Hospital',
        'park' => 'Parque',
        'university' => 'Universidad',
        'mall' => 'Centro comercial',
        'stadium' => 'Estadio',
        'market' => 'Mercado',
        'terminal' => 'Terminal de buses',
        'government' => 'Institución pública',
        'school' => 'Centro educativo',
        'other' => 'Otro',
    ],

];
