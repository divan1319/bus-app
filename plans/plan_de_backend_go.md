# Plan de Backend: Go + PostgreSQL/PostGIS + Redis

Plan técnico y de ejecución para el backend del sistema de transporte público colaborativo, enfocado en bajo consumo de recursos, privacidad (sin historial ni cuentas vinculadas a ubicaciones) y soporte para tiempo real.

---

## 1. Stack y librerías recomendadas

> Verifica siempre las versiones más recientes en [pkg.go.dev](https://pkg.go.dev/) antes de agregarlas a tu `go.mod`.

* **HTTP Router:** `net/http` de la librería estándar (desde Go 1.22 soporta enrutamiento por método y parámetros como `GET /routes/{id}`) o `github.com/go-chi/chi/v5` si prefieres *middlewares* y agrupación de rutas más cómoda.
* **PostgreSQL:** `github.com/jackc/pgx/v5` (usando `pgxpool` para el pool de conexiones). Para evitar librerías pesadas de geometría en Go, devuelve los trazos directamente desde SQL con `ST_AsGeoJSON(geom)` y mapea ese campo a `json.RawMessage`.
* **Migraciones:** `golang-migrate` o `goose`.
* **Redis:** `github.com/redis/go-redis/v9` *(se incorpora en Fase 2)*.
* **Tiempo real:** **Server-Sent Events (SSE)** es la opción más simple y ligera con `net/http` porque la transmisión de posiciones es unidireccional (servidor → app) y los *pings* ya viajan por `POST`. Si más adelante necesitas comunicación bidireccional persistente, puedes usar **WebSockets** (por ejemplo, `github.com/coder/websocket` o `github.com/gorilla/websocket`).
* **Logs y utilidades:** `log/slog` (librería estándar para logs estructurados en JSON) y `github.com/google/uuid`.

---

## 2. Diagrama de base de datos (PostgreSQL + PostGIS)

```mermaid
erDiagram
    routes {
        bigint id PK
        varchar code UK "Ej: 42, 101-A"
        varchar name "Nombre comercial"
        text description
        char color_hex "Ej: #1D4ED8"
        boolean is_active
        timestamptz created_at
        timestamptz updated_at
    }

    route_variants {
        bigint id PK
        bigint route_id FK
        varchar direction "outbound | inbound | loop"
        varchar label "Ej: Hacia el Centro"
        geometry geom "LineString SRID 4326"
        boolean is_active
    }

    stops {
        bigint id PK
        varchar name
        varchar reference_note
        geometry geom "Point SRID 4326"
    }

    route_variant_stops {
        bigint route_variant_id PK, FK
        int sequence_order PK "Orden de paso en el trazo"
        bigint stop_id FK
    }

    points_of_interest {
        bigint id PK
        varchar name "Para buscador sin geocoder"
        varchar category "Ej: universidad, hospital"
        geometry geom "Point SRID 4326"
    }

    routes ||--|{ route_variants : "tiene variantes"
    route_variants ||--o{ route_variant_stops : "define secuencia"
    stops ||--o{ route_variant_stops : "pertenece a"
```

* **Índices obligatorios:** `GIST` sobre `(geom::geography)` en `route_variants`, `stops` y `points_of_interest` para medir distancias reales en metros. En `stops.name` y `points_of_interest.name` conviene añadir un índice trigrama (`pg_trgm`) para búsquedas parciales rápidas.
* **Nota de privacidad:** No existe tabla de `users` ni historial de ubicaciones vinculado a cuentas o dispositivos.

---

## 3. Estructura efímera en Redis (Fase 2)

Como las ubicaciones no se guardan en PostgreSQL y los *Sets* de Redis no expiran elementos individuales, combina un valor con TTL y un *Sorted Set* (`ZSET`) por variante:

* **`telemetry:session:{session_id}`** *(String JSON o Hash)*: Guarda `variant_id`, `lat`, `lng`, `heading`, `speed`, `updated_at`. Lleva **TTL** (aproximadamente 90–120 s).
* **`telemetry:variant:{variant_id}`** *(ZSET)*: Miembro = `session_id`, *score* = timestamp Unix de `updated_at`. Antes de leer o al publicar, limpia sesiones vencidas con `ZREMRANGEBYSCORE`.
* **`pubsub:variant:{variant_id}`** *(Canal Pub/Sub)*: Notifica a los suscriptores SSE/WebSocket cada vez que cambia el estado de esa variante.

---

## 4. Estructura de carpetas en Go

```text
backend/
├── cmd/
│   ├── api/main.go          # Arranque, inyección de dependencias y graceful shutdown
│   ├── seed/main.go         # CLI para cargar GeoJSON de rutas, paradas y POIs
│   └── simulator/main.go    # CLI auxiliar que simula buses enviando pings (Fase 2)
├── internal/
│   ├── config/              # Carga de variables de entorno
│   ├── platform/
│   │   ├── postgres/        # Conexión pgxpool y healthcheck
│   │   └── redis/           # Cliente go-redis y healthcheck
│   ├── routes/              # handler.go, service.go, repository.go, dto.go, model.go
│   ├── search/              # Buscador de lugares y rutas directas (Strategy)
│   ├── telemetry/           # Ingesta de pings + pipeline de validación
│   │   └── pipeline/        # rate_limit.go, corridor.go, immobility.go, store.go
│   ├── realtime/            # Broker/Hub de conexiones SSE o WebSocket por variante
│   └── httpapi/             # Router, middlewares (logging, recovery, CORS, timeout)
├── migrations/              # Archivos .up.sql y .down.sql
├── data/                    # GeoJSON semilla de tus primeras rutas
├── compose.yaml             # Opcional: Redis (y PostGIS si prefieres aislarlo)
└── go.mod
```

---

## 5. Contrato resumido de la API

| Fase | Método | Endpoint | Propósito |
| :--- | :--- | :--- | :--- |
| 0 | `GET` | `/health` | Verifica estado del servidor, PostgreSQL y Redis (cuando aplique). |
| 1 | `GET` | `/api/v1/routes` | Lista rutas activas con sus variantes (sin geometría pesada). |
| 1 | `GET` | `/api/v1/routes/{variantId}` | Detalle de la variante, trazo en GeoJSON y paradas ordenadas. |
| 1 | `GET` | `/api/v1/search/places?q=...` | Busca en `stops` y `points_of_interest`. |
| 1 | `GET` | `/api/v1/search/routes?origLat=&origLng=&destLat=&destLng=` | Sugiere rutas directas ordenadas por distancia a caminar y sentido correcto. |
| 2 | `POST` | `/api/v1/telemetry/ping` | Recibe un *ping* anónimo (`session_id`, `variant_id`, `lat`, `lng`, `speed`, `heading`, `ts`). |
| 2 | `DELETE` | `/api/v1/telemetry/session/{sessionId}` | Cierra explícitamente el viaje al pulsar "Detener". |
| 2 | `GET` | `/api/v1/routes/{variantId}/stream` | Flujo SSE (o upgrade WebSocket) con las posiciones activas de la variante. |

---

## 6. Tareas por fase

### Fase 0 — Base y datos
- [ ] Inicializar `go.mod`, configurar `slog`, carga de `.env` y *graceful shutdown* escuchando `SIGINT`/`SIGTERM`.
- [ ] Habilitar `postgis` y `pg_trgm` en la primera migración y crear las 5 tablas con sus índices en la segunda.
- [ ] Implementar `GET /health` y las convenciones de respuesta de error en JSON.
- [ ] Escribir `cmd/seed` para importar los archivos GeoJSON de tus primeras 2 o 3 rutas de forma idempotente (ejecutable varias veces sin duplicar datos).

### Fase 1 — Catálogo y buscador
- [ ] Implementar `routes` (repository con `pgx`, service, DTOs y handlers).
- [ ] Implementar `search` con una interfaz `RouteFinder` (*Strategy*) y su primera implementación `DirectRouteFinder` usando `ST_DWithin` + `ST_LineLocatePoint`.
- [ ] Implementar búsqueda de lugares con `ILIKE` o similitud de `pg_trgm` (limitando resultados, ej. máximo 10).
- [ ] Escribir **tests de integración** contra PostgreSQL verificando: búsqueda normal, inversión de origen/destino (no debe devolver la misma variante) y puntos fuera de radio.

### Fase 2 — Telemetría y tiempo real
- [ ] Conectar Redis y crear el repositorio de telemetría (Hash/JSON con TTL + `ZSET` por variante).
- [ ] Construir el *Pipeline* de `POST /api/v1/telemetry/ping`:
  - [ ] Validación de rango de coordenadas.
  - [ ] *Rate limit* por `session_id` (ej. 1 *ping* cada ~10 s).
  - [ ] Distancia al corredor de la variante (PostGIS `ST_DWithin` a ~80–100 m; si está fuera, responder con un código/estado claro como `off_route`).
  - [ ] Guardado en Redis con TTL.
  - [ ] Publicación en Pub/Sub.
- [ ] Implementar `DELETE /api/v1/telemetry/session/{sessionId}` y el *hub* de SSE/WebSocket en `realtime` (asegurando limpieza cuando se cierra `r.Context()`).
- [ ] Crear `cmd/simulator` para leer una variante y disparar *pings* simulados cada 10 s a lo largo del `LineString`.
- [ ] Escribir tests unitarios de cada paso del *Pipeline* y un test con `go test -race` sobre el *hub* de tiempo real.

### Fase 3 — Robustez y escala
- [ ] Añadir etapa de detección de inmovilidad prolongada en el *Pipeline*.
- [ ] Implementar estrategia de *clustering* en `realtime` para agrupar sesiones muy cercanas con velocidad/rumbo similar en un solo "bus virtual" con nivel de confianza (`low`, `medium`, `high`).
- [ ] Evaluar *proxy* con caché para un geocodificador externo (ej. Photon) si necesitas direcciones exactas.
- [ ] Evaluar segunda estrategia de búsqueda para **transbordos** (`pgRouting` u OpenTripPlanner).

---

## 7. Criterios de sincronización con Flutter

| Fase | Hito Backend (Go) | Validación conjunta |
| :--- | :--- | :--- |
| **0** | Migraciones PostGIS + `GET /health` + `cmd/seed`. | `curl /health` responde `200` y las rutas semilla están en PostgreSQL. |
| **1** | Endpoints `/routes` y `/search/*` con tests de sentido. | Buscar A → B sugiere la ruta correcta; invertir B → A cambia al sentido contrario. |
| **2** | Redis + *Pipeline* + SSE/WS + `cmd/simulator`. | Al correr `cmd/simulator`, el punto se mueve en la app en tiempo real y desaparece al vencer el TTL. |
| **3** | Inmovilidad + *clustering* con confianza. | Prueba real en bus con pantalla bloqueada y otro dispositivo observando la ruta. |