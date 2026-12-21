# Bus App — Transporte Público Colaborativo en Tiempo Real

Plataforma de seguimiento y búsqueda de rutas de transporte público colaborativo orientada a **San Salvador Centro**. Permite a los pasajeros consultar recorridos, buscar cómo llegar entre dos puntos (rutas directas o con transbordo a pie), seguir buses en vivo mediante *Server-Sent Events* (SSE) y compartir su ubicación de forma anónima mientras viajan.

El repositorio está organizado como un monorepo con tres componentes principales:

- **`backend/`** — API REST/SSE en Go (PostgreSQL/PostGIS + Redis), semilla GeoJSON y simulador de telemetría.
- **`app/`** — Aplicación móvil multiplataforma en Flutter (`bus_app_commuter`).
- **`admin/`** — Panel administrativo en Laravel + Filament para gestión GIS, monitoreo en vivo, calidad de datos, RBAC y auditoría.

---

## Arquitectura

```mermaid
flowchart LR
    App["App móvil (Flutter)\napp/"] -- "REST + SSE\n/api/v1/*" --> API["Backend API (Go)\nbackend/"]
    Admin["Panel Admin\n(Laravel + Filament)\nadmin/"] -- "Lectura / escritura GIS\nesquema public y admin" --> PG[("PostgreSQL 16\n+ PostGIS 3.4")]
    Admin -- "Monitoreo en vivo" --> Redis[("Redis 7\nTTL + Pub/Sub")]
    Admin -. "Consultas opcionales" .-> API
    API -- "PostGIS + pg_trgm" --> PG
    API -- "Sesiones, rate limit,\nPub/Sub y caché" --> Redis
    API -. "Geocodificación opcional\n(PHOTON_BASE_URL)" .-> Photon["Photon Geocoder"]
```

> **Aislamiento de esquemas en PostgreSQL:** el backend en Go administra las tablas de tránsito (`routes`, `route_variants`, `stops`, `route_variant_stops`, `points_of_interest`) en el esquema `public`. El panel administrativo en Laravel ejecuta sus propias migraciones (usuarios, sesiones, trabajos, caché, logs de auditoría) en el esquema aislado `admin` (`DB_SCHEMA=admin`), verificado con `php artisan admin:ensure-schema`.

---

## Estructura del repositorio

```text
bus-app/
├── backend/                  # API REST/SSE en Go 1.26
│   ├── cmd/
│   │   ├── api/              # Servidor HTTP principal
│   │   ├── seed/             # Migraciones goose + carga idempotente GeoJSON
│   │   └── simulator/        # Simulador CLI de buses en movimiento
│   ├── data/                 # Datasets GeoJSON de San Salvador (6 variantes, 10 POIs)
│   ├── internal/
│   │   ├── config/           # Carga de .env y variables de entorno
│   │   ├── httpapi/          # Router, healthcheck y middlewares (CORS, recovery, timeout)
│   │   ├── platform/         # Clientes de PostgreSQL (pgx/v5) y Redis
│   │   ├── realtime/         # Hub SSE, Redis Pub/Sub y clustering por proximidad
│   │   ├── routes/           # Catálogo y detalle de variantes de ruta
│   │   ├── search/           # Búsqueda de lugares (trigram + Photon) y rutas/transbordos
│   │   └── telemetry/        # Ingesta GPS y pipeline (validación, rate limit, corredor, inmovilidad)
│   ├── migrations/           # Migraciones SQL embebidas (goose)
│   └── compose.yaml          # PostgreSQL/PostGIS + Redis para desarrollo local
├── app/                      # App Flutter (Dart ^3.14.3)
│   ├── lib/
│   │   ├── core/             # Config (--dart-define), DI (GetIt), red (Dio + SSE), mapa, router, tema
│   │   └── features/
│   │       ├── live_map/     # Mapa principal y capa de buses en vivo
│   │       ├── routes/       # Catálogo de rutas y búsqueda origen-destino con transbordos
│   │       └── trip_tracking/# Seguimiento GPS en segundo plano y telemetría
│   └── test/                 # Tests unitarios y de widgets (bloc_test, mocktail)
├── admin/                    # Panel administrativo Laravel 13 + Filament 5 (PHP ^8.3)
│   ├── app/
│   │   ├── Console/Commands/ # admin:ensure-schema
│   │   ├── Enums/            # AdminRole (super_admin, operador, visor)
│   │   ├── Filament/         # Recursos, páginas (LiveMonitor, GeoJsonSync, DataQuality), pickers Leaflet
│   │   ├── Models/           # Modelos Eloquent de tránsito y auditoría
│   │   ├── Observers/        # Auditoría automática de cambios
│   │   ├── Policies/         # Políticas RBAC por recurso
│   │   └── Services/         # GeoJSON, geometrías PostGIS, calidad de datos, monitoreo Redis
│   └── tests/                # Tests PHPUnit (feature y unitarios)
└── plans/                    # Documentos de diseño técnico (backend Go y frontend Flutter)
```

---

## Características principales

### Backend (`backend/`)
- **Catálogo de rutas:** listado y detalle GeoJSON de variantes (`outbound`, `inbound`, `loop`) con paradas ordenadas.
- **Búsqueda inteligente:** lugares mediante índices `pg_trgm` sobre paradas y puntos de interés, con integración opcional a **Photon** cacheada en Redis (`PHOTON_BASE_URL`).
- **Ruteo direccional:** cálculo espacial en PostGIS de rutas directas y combinaciones con un transbordo a pie (`TRANSFER_MAX_WALK_METERS`, por defecto `350` m).
- **Pipeline de telemetría (`POST /api/v1/telemetry/ping`):**
  1. Validación de UUID de sesión, coordenadas y campos requeridos.
  2. *Rate limiting* por sesión (`PING_MIN_INTERVAL_SECONDS`, por defecto `10` s).
  3. Geocerca de corredor de ruta (`CORRIDOR_MAX_METERS`, por defecto `100` m) con expulsión automática al salir de ruta (`422 off_route`).
  4. Detección de inmovilidad (`IMMOBILITY_MAX_SECONDS=180`, `IMMOBILITY_MIN_MOVE_METERS=25`) que pausa la sesión (`422 immobile`).
  5. Persistencia efímera en Redis con TTL configurable (`SESSION_TTL_SECONDS`, por defecto `120` s).
- **Tiempo real (SSE):** stream por variante (`/api/v1/routes/{variantId}/stream`) y snapshot (`/buses`), respaldado por Redis Pub/Sub y clustering por proximidad, rumbo y velocidad.
- **Simulador CLI:** permite emular múltiples buses sobre cualquier variante, probar clustering o disparar detección de inmovilidad.

### App móvil (`app/`)
- Arquitectura por *features* con separación `data` / `domain` / `presentation`, gestión de estado con `flutter_bloc` (BLoC/Cubit), inyección con `get_it` y navegación con `go_router`.
- Mapa interactivo con `flutter_map` y `latlong2` (OpenStreetMap configurable con `TILE_URL`).
- Consumo de stream SSE con política de reconexión (*backoff*).
- Seguimiento de viaje en segundo plano con `flutter_background_service`, `geolocator`, `permission_handler` y notificaciones locales (`flutter_local_notifications`).
- Tema monocromático con soporte claro/oscuro persistido mediante `shared_preferences`.

### Panel administrativo (`admin/`)
- **Gestión GIS en Filament 5:** CRUD de rutas, variantes, paradas y puntos de interés con selectores de mapa **Leaflet** (`PointMapPicker` y `LineStringMapPicker`).
- **Importación / exportación GeoJSON** (`GeoJsonSyncPage`).
- **Monitor en vivo** (`LiveMonitorPage`) con estadísticas y tabla de buses activos leídos desde Redis.
- **Calidad de datos** (`DataQualityPage`) para validar consistencia espacial y operativa.
- **Control de acceso basado en roles (RBAC):**
  - `super_admin`: gestión total, usuarios, importación GeoJSON y consulta de logs de auditoría.
  - `operador`: gestión de entidades de tránsito (rutas, variantes, paradas, POIs).
  - `visor`: solo lectura.
- **Auditoría automática:** registro de cambios en `audit_logs` mediante Observers de Eloquent.

---

## Requisitos previos

- **Docker** y **Docker Compose** (para PostgreSQL/PostGIS y Redis).
- **Go** `1.26+`.
- **PHP** `8.3+`, **Composer** y **Node.js** / **npm** (para `admin/`).
- **Flutter SDK** compatible con Dart `^3.14.3` (para `app/`).

---

## Inicio rápido

### 1. Levantar la infraestructura (PostgreSQL/PostGIS y Redis)

```bash
cd backend
docker compose up -d
```

Esto inicia:
- `busapp-postgres` (`postgis/postgis:16-3.4-alpine`) en el puerto **`5433`** (usuario/contraseña/BD por defecto: `busapp` / `busapp` / `busapp`).
- `busapp-redis` (`redis:7-alpine`) en el puerto **`6379`**.

### 2. Configurar y ejecutar el backend en Go

```bash
cd backend
cp .env.example .env

# Aplica migraciones SQL (goose) y carga de forma idempotente los GeoJSON de San Salvador
go run ./cmd/seed

# Inicia el servidor API en http://localhost:8080
go run ./cmd/api
```

Verifica que el servicio esté saludable:

```bash
curl http://localhost:8080/health
```

#### Simulador de buses (opcional)

En otra terminal dentro de `backend/`:

```bash
# 2 buses recorriendo la variante 1 cada 10s
go run ./cmd/simulator -api-url http://localhost:8080 -variant-id 1 -buses 2 -interval 10s

# Probar clustering de múltiples pasajeros en el mismo bus
go run ./cmd/simulator -variant-id 1 -buses 3 -cluster-together -spread-meters 15

# Probar detección de inmovilidad (422 immobile)
go run ./cmd/simulator -variant-id 1 -buses 1 -immobile
```

Otras banderas disponibles: `-speed-mps` (por defecto `8.5`) y `-leave-to-expire` (omite el `DELETE` de sesión al salir para observar la expiración por TTL en Redis).

### 3. Configurar y ejecutar el panel administrativo (`admin/`)

```bash
cd admin
composer install
cp .env.example .env
php artisan key:generate

# Crea el esquema aislado 'admin' en PostgreSQL (sin tocar 'public')
php artisan admin:ensure-schema

# Ejecuta migraciones y crea el usuario administrador por defecto
php artisan migrate --seed

# Compila los assets frontend
npm install && npm run build

# Inicia el entorno de desarrollo (servidor, queue, logs y Vite)
composer dev
```

Abre `http://127.0.0.1:8000` (redirige a `/admin`).

Credenciales por defecto definidas en `admin/.env.example`:
- **Email:** `admin@busapp.org`
- **Contraseña:** `busapp-admin`

> Cambia `ADMIN_DEFAULT_EMAIL` y `ADMIN_DEFAULT_PASSWORD` antes de ejecutar el seeder en cualquier entorno no local.

### 4. Ejecutar la app móvil (`app/`)

```bash
cd app
flutter pub get

# Emulador Android (por defecto apunta a http://10.0.2.2:8080)
flutter run

# Otra plataforma o URL personalizada
flutter run --dart-define=API_BASE_URL=http://localhost:8080
```

También puedes sobrescribir el servidor de tiles del mapa con `--dart-define=TILE_URL=https://tile.openstreetmap.org/{z}/{x}/{y}.png`.

---

## Referencia de API (`backend/`)

| Método | Ruta | Descripción |
| --- | --- | --- |
| `GET` | `/health` | Estado de salud del API, PostgreSQL y Redis. |
| `GET` | `/api/v1/routes` | Lista el catálogo de rutas activas y sus variantes. |
| `GET` | `/api/v1/routes/{variantId}` | Detalle de una variante (geometría GeoJSON `LineString` y paradas ordenadas). |
| `GET` | `/api/v1/search/places?q=...` | Búsqueda de paradas, POIs y (si está activo) resultados externos Photon. |
| `GET` | `/api/v1/search/routes` | Búsqueda de rutas por coordenadas. Parámetros: `origLat`, `origLng`, `destLat`, `destLng` (requeridos), `radiusMeters` y `includeTransfers` (`true`/`false`, por defecto `true`). |
| `POST` | `/api/v1/telemetry/ping` | Envío de posición GPS (`session_id`, `variant_id`, `lat`, `lng`, `speed`, `heading`, `ts` opcional RFC3339). Responde `200`, `429` (`Retry-After`) o `422` (`off_route` / `immobile`). |
| `DELETE` | `/api/v1/telemetry/session/{sessionId}` | Cierra y elimina de forma idempotente una sesión activa de telemetría (`204`). |
| `GET` | `/api/v1/routes/{variantId}/buses` | Snapshot actual de buses activos (agrupados) para la variante. |
| `GET` | `/api/v1/routes/{variantId}/stream` | Stream SSE de posiciones en tiempo real para la variante. |

---

## Variables de entorno clave

### Backend (`backend/.env.example`)

| Variable | Por defecto | Descripción |
| --- | --- | --- |
| `PORT` | `8080` | Puerto HTTP del servidor Go. |
| `DATABASE_URL` | `postgres://busapp:busapp@localhost:5433/busapp?sslmode=disable` | Conexión a PostgreSQL/PostGIS. |
| `REDIS_ADDR` | `localhost:6379` | Dirección de Redis. |
| `LOG_LEVEL` | `info` | Nivel de logs JSON (`debug`, `info`, `warn`, `error`). |
| `CORS_ALLOWED_ORIGINS` | `*` | Orígenes CORS permitidos separados por coma. |
| `PING_MIN_INTERVAL_SECONDS` | `10` | Intervalo mínimo entre pings por sesión. |
| `CORRIDOR_MAX_METERS` | `100` | Distancia máxima permitida respecto al trazado de la ruta. |
| `SESSION_TTL_SECONDS` | `120` | Tiempo de vida en Redis de una sesión sin pings nuevos. |
| `IMMOBILITY_MAX_SECONDS` | `180` | Segundos estacionarios antes de pausar por inmovilidad. |
| `IMMOBILITY_MIN_MOVE_METERS` | `25` | Desplazamiento mínimo para reiniciar el detector de inmovilidad. |
| `CLUSTER_MAX_DISTANCE_METERS` | `60` | Radio máximo para agrupar sesiones en un mismo bus. |
| `CLUSTER_MAX_HEADING_DIFF_DEGREES` | `45` | Diferencia máxima de rumbo para clustering. |
| `CLUSTER_MAX_SPEED_DIFF_MPS` | `5` | Diferencia máxima de velocidad (m/s) para clustering. |
| `TRANSFER_MAX_WALK_METERS` | `350` | Distancia máxima a pie para sugerir transbordos. |
| `PHOTON_BASE_URL` | *(vacío)* | URL opcional de una instancia Photon para geocodificación externa. |
| `PHOTON_CACHE_TTL_SECONDS` | `3600` | TTL en segundos del caché de Photon en Redis. |
| `PHOTON_BIAS_LAT` / `PHOTON_BIAS_LNG` | `13.6929` / `-89.2182` | Coordenadas de sesgo geográfico (San Salvador). |

### Panel administrativo (`admin/.env.example`)

| Variable | Por defecto | Descripción |
| --- | --- | --- |
| `APP_LOCALE` / `APP_TIMEZONE` | `es` / `America/El_Salvador` | Idioma y zona horaria del panel. |
| `DB_PORT` / `DB_DATABASE` | `5433` / `busapp` | Conexión a la misma base PostgreSQL/PostGIS del backend. |
| `DB_SCHEMA` | `admin` | Esquema exclusivo para tablas de Laravel/Filament. |
| `REDIS_HOST` / `REDIS_PORT` / `REDIS_TELEMETRY_DB` | `127.0.0.1` / `6379` / `0` | Instancia Redis compartida para lectura de telemetría en vivo. |
| `GO_API_URL` | `http://127.0.0.1:8080` | URL base del backend Go. |
| `MAP_TILE_URL` | `https://tile.openstreetmap.org/{z}/{x}/{y}.png` | URL de tiles Leaflet. |
| `MAP_DEFAULT_LAT` / `MAP_DEFAULT_LNG` / `MAP_DEFAULT_ZOOM` | `13.6929` / `-89.2182` / `13` | Vista inicial del mapa en editores GIS. |

---

## Pruebas

```bash
# Backend Go
cd backend && go test ./...

# Panel administrativo Laravel
cd admin && composer test

# App Flutter
cd app && flutter test
```

---

## Documentación adicional

Los planes de arquitectura y diseño técnico detallados se encuentran en la carpeta [`plans/`](plans/):
- [`plans/plan_de_backend_go.md`](plans/plan_de_backend_go.md)
- [`plans/plan_de_frontend_flutter.md`](plans/plan_de_frontend_flutter.md)
