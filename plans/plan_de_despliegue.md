# Plan y Guía de Despliegue a Producción y Pruebas Reales

Documento técnico y operativo para desplegar **Bus App** (`backend/` en Go, `admin/` en Laravel + Filament, `app/` en Flutter, PostgreSQL/PostGIS con doble esquema y Redis compartido) y comenzar pruebas reales en campo.

Está diseñado con un **doble propósito**:
1. **Para un agente de código:** especifica exactamente qué archivos crear, modificar y verificar en el repositorio (Sección 2).
2. **Para operación humana (cuando necesites meter mano):** incluye los comandos paso a paso para levantar el servidor, inicializar esquemas, actualizar sin perder datos, respaldar la base de datos, compilar Flutter y depurar en producción (Secciones 3 a 7).

---

## 1. Arquitectura de despliegue recomendada (VPS único + Docker Compose)

Para pruebas reales y lanzamiento inicial, la opción más rápida, económica y compatible con **Server-Sent Events (SSE)** es un único **VPS Linux** (Ubuntu 24.04 LTS o Debian 12, mínimo 2 vCPU / 2–4 GB RAM, disco NVMe) corriendo **Docker Compose**:

```mermaid
flowchart LR
    Phone["App Flutter (Android / iOS)\nHTTPS + SSE"] --> Caddy["Caddy Reverse Proxy\n:80 / :443 (SSL automático)"]
    Browser["Navegador Admin\nHTTPS"] --> Caddy

    subgraph Docker["Red interna Docker (busapp-internal — no expuesta a internet)"]
        Caddy -- "api.tudominio.com\n(flush_interval -1)" --> GoAPI["Backend Go (api)\n:8080"]
        Caddy -- "admin.tudominio.com" --> Laravel["Panel Admin Laravel + Filament\n:8080"]
        GoAPI -- "Esquema public\nPostGIS + pg_trgm" --> PG[("PostgreSQL 16\n+ PostGIS 3.4\n(volumen NVMe)")]
        Laravel -- "Esquema admin (pgsql)\nEsquema public (transit)" --> PG
        GoAPI -- "DB 0: sesiones, TTL,\nrate limit, Pub/Sub" --> Redis[("Redis 7\n(con contraseña)")]
        Laravel -- "DB 0: LiveMonitor\n(solo lectura telemetría)" --> Redis
        Laravel -. "Opcional: http://api:8080" .-> GoAPI
    end

    GoAPI -. "Opcional (HTTPS)" .-> Photon["Photon Geocoder"]
    PG -. "Cron diario pg_dump" .-> Backup["Almacenamiento externo\n(Cloudflare R2 / B2 / S3)"]
```

### Principios de seguridad y rendimiento de esta topología
- **Única puerta de entrada pública:** solo `caddy` publica los puertos `80` y `443`. PostgreSQL (`5432`), Redis (`6379`), Go (`8080`) y Laravel (`8080`) viven solo en la red privada interna de Docker.
- **Misma base de datos PostgreSQL, dos esquemas aislados:**
  - `public` → administrado por **Go** (`goose`: `routes`, `route_variants`, `stops`, `route_variant_stops`, `points_of_interest` + extensiones `postgis` y `pg_trgm`).
  - `admin` → administrado por **Laravel** (`users`, `sessions`, `cache`, `jobs`, `audit_logs`, `migrations`), configurado vía `DB_SCHEMA=admin` en `admin/config/database.php` (conexión `pgsql`), mientras lee/escribe tablas GIS en `public` con la conexión `transit`.
- **Redis compartido en DB `0`:** tanto Go (`REDIS_DB=0`) como el monitor en vivo de Filament (`REDIS_TELEMETRY_DB=0`) leen y escriben en la misma instancia Redis protegida por contraseña. En `admin/.env.example`, las sesiones, caché y colas de Laravel usan `database` (esquema `admin`), evitando colisiones de llaves con telemetría.
- **PostgreSQL en Docker:** en Linux el overhead sobre volumen nativo es mínimo (~1–3%). Lo crítico es asignar `shm_size` suficiente, limitar memoria de los contenedores y **automatizar backups diarios fuera del VPS**.

---

## 2. Especificación de tareas para el agente (cambios en el repositorio)

> **Instrucciones para el agente que ejecute este plan:**
> Implementa las tareas 2.1 a 2.5 en el repositorio sin romper el entorno de desarrollo local (`backend/compose.yaml`, `go test ./...`, `composer test`, `flutter test`). Nunca escribas secretos reales en el repositorio; usa únicamente archivos `*.example` con valores placeholder. Al finalizar, ejecuta las suites de pruebas y verifica que los `Dockerfile` construyan correctamente (`docker build`).

### 2.1 Backend Go (`backend/`): binario `migrate` dedicado y `Dockerfile` multi-stage

#### Problema actual a resolver
Hoy `backend/cmd/seed/main.go` ejecuta las migraciones `goose` **y además** hace `UPSERT` de `data/san_salvador_routes.geojson` (poda paradas extra en `route_variant_stops`). Si se corre `seed` en despliegues posteriores a editar rutas desde Filament, puede sobrescribir cambios reales de producción.

#### Cambios requeridos
1. **Crear `backend/cmd/migrate/main.go`:**
   - Carga configuración con `config.Load()`.
   - Ejecuta únicamente `postgres.RunMigrations(ctx, cfg.DatabaseURL, migrations.FS)`.
   - Emite logs JSON con `log/slog` y termina con código `0` si aplica migraciones (o si no hay pendientes) y `1` en error.
   - Mantener `backend/cmd/seed/main.go` intacto para desarrollo y para el poblado inicial opcional.
2. **Crear `backend/Dockerfile` (multi-stage):**
   - **Stage `builder`:** imagen `golang:1.26-alpine` (alineada con `backend/go.mod`).
     - Copia `go.mod` y `go.sum`, ejecuta `go mod download`.
     - Copia el resto de `backend/`.
     - Compila los 3 binarios estáticos con `CGO_ENABLED=0 GOOS=linux`:
       - `/out/api` desde `./cmd/api` (`-ldflags="-s -w"`)
       - `/out/migrate` desde `./cmd/migrate` (`-ldflags="-s -w"`)
       - `/out/seed` desde `./cmd/seed` (`-ldflags="-s -w"`)
   - **Stage `runtime`:** imagen `alpine:3.21`.
     - Instala `ca-certificates`, `tzdata` y `wget` (o `curl`) para healthchecks y llamadas HTTPS salientes (ej. Photon).
     - Crea usuario no-root `appuser` (`adduser -D -u 10001 appuser`).
     - Copia `/out/api`, `/out/migrate`, `/out/seed` a `/app/`.
     - Copia `data/` a `/app/data/` (necesario si se ejecuta `/app/seed` la primera vez).
     - `WORKDIR /app`, `USER appuser`, `EXPOSE 8080`.
     - `HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 CMD wget -qO- http://127.0.0.1:8080/health || exit 1`
     - `ENTRYPOINT ["/app/api"]`
3. **Crear `backend/.dockerignore`:**
   - Ignorar `.env`, `bin/`, `api`, `seed`, `simulator`, `compose.yaml`, `*.test`, `.git/`.
4. **(Opcional recomendado para escalabilidad futura) Soporte TLS en Redis:**
   - En `backend/internal/config/config.go`, añadir `RedisTLS bool` leído de `REDIS_TLS` (por defecto `false`).
   - En `backend/internal/platform/redis/redis.go`, aceptar `useTLS bool` y configurar `TLSConfig: &tls.Config{MinVersion: tls.VersionTLS12}` cuando `useTLS` sea `true`.
   - Actualizar llamadas en `backend/cmd/api/main.go` y tests unitarios de config si corresponde.

#### Criterio de verificación (2.1)
- `cd backend && go test ./...` pasa al 100%.
- `docker build -t busapp-api:test ./backend` termina sin errores.
- `docker run --rm --entrypoint /app/migrate busapp-api:test` existe y se ejecuta (fallará solo por falta de DB si no se pasa `DATABASE_URL`).

---

### 2.2 Panel Admin Laravel + Filament (`admin/`): Trusted Proxies y `Dockerfile` multi-stage

#### Problema actual a resolver
En `admin/bootstrap/app.php`, `withMiddleware` está vacío. Detrás de un reverse proxy TLS (Caddy/Nginx), Laravel no confía en los encabezados `X-Forwarded-Proto` / `X-Forwarded-Host` y Filament/Livewire genera URLs `http://` o falla la verificación de firmas (403 en descargas/uploads/acciones Livewire).

#### Cambios requeridos
1. **Actualizar `admin/bootstrap/app.php`:**
   - Dentro de `withMiddleware`, configurar `trustProxies`:
     ```php
     $middleware->trustProxies(at: env('TRUSTED_PROXIES', '*'));
     ```
     *(Nota: detrás de la red interna Docker no expuesta públicamente, `*` o el CIDR de la red Docker permite que Caddy reenvíe `X-Forwarded-*` de forma segura. Documentar `TRUSTED_PROXIES=*` en `admin/.env.example`.)*
2. **Crear `admin/Dockerfile` (multi-stage):**
   - **Stage `vendor` (`composer:2`):** instala dependencias PHP de producción (`composer install --no-dev --no-interaction --prefer-dist --optimize-autoloader --no-scripts`).
   - **Stage `assets` (`node:22-alpine`):** copia `package.json`, `package-lock.json`, `vite.config.js`, `resources/`, `public/` y ejecuta `npm ci && npm run build` (compila Vite + Tailwind + Leaflet en `public/build/`).
   - **Stage `runtime` (`serversideup/php:8.4-fpm-nginx-alpine` o `php:8.4-fpm-alpine` + Nginx ligero, PHP `^8.3`):**
     - Instalar extensiones PHP requeridas por Laravel 13 + Filament 5 + PostgreSQL: `pdo_pgsql`, `pgsql`, `intl`, `zip`, `bcmath`, `opcache`, `pcntl`, `exif` (y `gd` si se usan imágenes). *(Nota: `predis/predis` ya está en `composer.json`, por lo que `phpredis` no es obligatorio).*
     - Copiar el código de `admin/`, `vendor/` desde stage `vendor`, y `public/build/` desde stage `assets`.
     - Ejecutar `php artisan package:discover --ansi` y `php artisan filament:assets` en build (asegurando que no dependan de la BD).
     - Servir `public/` en el puerto interno `8080` (sin SSL interno; TLS lo termina Caddy).
     - Garantizar permisos de escritura en `storage/` y `bootstrap/cache/`.
     - `HEALTHCHECK` contra `http://127.0.0.1:8080/up` (endpoint de salud ya definido en `admin/bootstrap/app.php`).
3. **Crear `admin/docker/entrypoint.sh`:**
   - Al arrancar el contenedor web, ejecutar:
     - `php artisan storage:link` (si no existe)
     - `php artisan config:cache`
     - `php artisan route:cache`
     - `php artisan view:cache`
     - `php artisan filament:cache-components` (o `php artisan icons:cache` si aplica)
   - **NO** ejecutar migraciones automáticamente en el entrypoint del contenedor web para evitar condiciones de carrera; las migraciones se corren explícitamente durante el deploy (`admin:ensure-schema` y `migrate --force`).
4. **Crear `admin/.dockerignore`:**
   - Ignorar `.env`, `vendor/`, `node_modules/`, `public/build/`, `storage/logs/*`, `storage/framework/cache/data/*`, `storage/framework/sessions/*`, `storage/framework/views/*`, `.phpunit.result.cache`, `tests/`.

#### Criterio de verificación (2.2)
- `cd admin && composer test` pasa al 100%.
- `docker build -t busapp-admin:test ./admin` construye sin errores y genera `public/build/manifest.json`.

---

### 2.3 Orquestación de producción (`compose.prod.yaml`, Reverse Proxy y Backups)

#### Cambios requeridos en la raíz del monorepo y `deploy/`
1. **Crear `compose.prod.yaml` en la raíz del proyecto (`/opt/projects/bus-app/compose.prod.yaml`):**
   - Red privada única: `busapp-internal` (`driver: bridge`).
   - Volúmenes nombrados: `postgres_data`, `redis_data`, `admin_storage`, `caddy_data`, `caddy_config`.
   - Servicios:
     - **`postgres`:**
       - Imagen: `postgis/postgis:16-3.4-alpine`
       - `restart: unless-stopped`
       - `shm_size: 256mb`
       - `mem_limit: 1g` *(ajustable según RAM del VPS)*
       - `environment`: `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB` desde `.env.prod`.
       - `command` con tuning base conservador para VPS de 2–4 GB RAM:
         `-c shared_buffers=256MB -c effective_cache_size=768MB -c work_mem=8MB -c maintenance_work_mem=64MB -c max_connections=100`
       - **SIN sección `ports:`** (solo accesible desde `busapp-internal`).
       - `healthcheck` con `pg_isready`.
     - **`redis`:**
       - Imagen: `redis:7-alpine`
       - `restart: unless-stopped`
       - `mem_limit: 256m`
       - `command`: `redis-server --requirepass ${REDIS_PASSWORD} --maxmemory 192mb --maxmemory-policy volatile-ttl --save "" --appendonly no`
         *(La telemetría es efímera con TTL; desactivar persistencia en disco evita I/O innecesario y protege la privacidad de no persistir ubicaciones).*
       - **SIN sección `ports:`**.
       - `healthcheck`: `["CMD-SHELL", "redis-cli -a \"$REDIS_PASSWORD\" ping | grep -q PONG"]`.
     - **`api`:**
       - `build: ./backend`
       - `restart: unless-stopped`
       - `mem_limit: 512m`
       - `depends_on`: `postgres` (`service_healthy`), `redis` (`service_healthy`).
       - `environment`: inyectar todas las variables de `backend/.env.example` desde `.env.prod` (`PORT=8080`, `DATABASE_URL`, `REDIS_ADDR=redis:6379`, `REDIS_PASSWORD`, `REDIS_DB=0`, `CORS_ALLOWED_ORIGINS`, parámetros de telemetría/clustering y `PHOTON_*`).
       - **SIN sección `ports:`**.
     - **`admin`:**
       - `build: ./admin`
       - `restart: unless-stopped`
       - `mem_limit: 512m`
       - `depends_on`: `postgres` (`service_healthy`), `redis` (`service_healthy`).
       - `volumes`: `admin_storage:/var/www/html/storage/app`
       - `environment`: `APP_ENV=production`, `APP_DEBUG=false`, `APP_KEY`, `APP_URL=https://${ADMIN_DOMAIN}`, `DB_CONNECTION=pgsql`, `DB_HOST=postgres`, `DB_PORT=5432`, `DB_DATABASE`, `DB_USERNAME`, `DB_PASSWORD`, `DB_SCHEMA=admin`, `DB_SSLMODE=disable`, `REDIS_HOST=redis`, `REDIS_PORT=6379`, `REDIS_PASSWORD`, `REDIS_TELEMETRY_DB=0`, `GO_API_URL=http://api:8080`, `SESSION_SECURE_COOKIE=true`, `TRUSTED_PROXIES=*`, `ADMIN_DEFAULT_EMAIL`, `ADMIN_DEFAULT_PASSWORD`, `MAP_TILE_URL`.
       - **SIN sección `ports:`**.
     - **`caddy`:**
       - Imagen: `caddy:2-alpine`
       - `restart: unless-stopped`
       - `ports`: `"80:80"`, `"443:443"`, `"443:443/udp"`
       - `depends_on`: `api`, `admin`
       - `volumes`: `./deploy/Caddyfile:/etc/caddy/Caddyfile:ro`, `caddy_data:/data`, `caddy_config:/config`
       - `environment`: `API_DOMAIN`, `ADMIN_DOMAIN`, `ACME_EMAIL`.
2. **Crear `deploy/Caddyfile`:**
   ```caddyfile
   {
       email {$ACME_EMAIL}
   }

   {$API_DOMAIN} {
       encode zstd gzip
       reverse_proxy api:8080 {
           # Crítico para Server-Sent Events (/api/v1/routes/{id}/stream)
           flush_interval -1
       }
   }

   {$ADMIN_DOMAIN} {
       encode zstd gzip
       reverse_proxy admin:8080
   }
   ```
   *(Nota: `encode` en Caddy automáticamente evita comprimir `text/event-stream` si los headers son correctos; aun así, verificar con `curl -N` que los eventos SSE lleguen de inmediato sin buffering. Si notas buffering en algún cliente, limitar `encode` a rutas que no terminen en `/stream`.)*
3. **Crear `.env.prod.example` en la raíz del proyecto:**
   - Incluir todas las variables requeridas por `compose.prod.yaml` con comentarios claros sobre cuáles generar con contraseñas seguras (`POSTGRES_PASSWORD`, `REDIS_PASSWORD`, `APP_KEY`, `ADMIN_DEFAULT_PASSWORD`) y cuáles corresponden a dominios (`API_DOMAIN`, `ADMIN_DOMAIN`, `ACME_EMAIL`).
4. **Crear `deploy/scripts/backup_postgres.sh` (ejecutable `chmod +x`):**
   - Carga `.env.prod` (o recibe ruta por argumento).
   - Ejecuta `docker compose -f compose.prod.yaml --env-file .env.prod exec -T postgres pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" --format=custom --no-owner` guardando en `/var/backups/busapp/busapp_YYYYMMDD_HHMMSS.dump` (el formato custom `-Fc` incluye **ambos esquemas `public` y `admin`** + extensiones y comprime automáticamente).
   - Borra backups locales con más de 14 días (`find ... -mtime +14 -delete`).
   - Incluye sección opcional comentada/activable por variable (`RCLONE_REMOTE`) para subir el `.dump` a almacenamiento externo (Cloudflare R2 / Backblaze B2 / S3) usando `rclone copy`.

#### Criterio de verificación (2.3)
- `docker compose -f compose.prod.yaml --env-file .env.prod.example config` valida la sintaxis sin errores ni advertencias de variables faltantes.

---

### 2.4 Seguridad del repositorio (`.gitignore`)

Actualizar `.gitignore` en la raíz para agregar:
```gitignore
# Production secrets & deployment overrides
.env.prod
deploy/*.env
deploy/backups/

# Mobile signing keys & credentials
app/android/key.properties
app/android/app/*.jks
app/android/app/*.keystore
*.jks
*.keystore
*.p8
*.p12
*.mobileprovision
```

---

### 2.5 Preparación de Flutter (`app/`) para builds de release

#### Problemas actuales a resolver en `app/`
1. En `app/android/app/build.gradle.kts`, el bloque `buildTypes.release` firma actualmente con `signingConfigs.getByName("debug")`.
2. En `app/android/app/src/main/AndroidManifest.xml`, `android:label` es `"bus_app_commuter"` (nombre técnico).
3. No existe todavía un archivo ejemplo `app/android/key.properties.example` ni documentación/script de build con `--dart-define`.

#### Cambios requeridos
1. **Actualizar `app/android/app/build.gradle.kts`:**
   - Leer opcionalmente `app/android/key.properties` (usando `java.util.Properties` + `FileInputStream`).
   - Si existe `key.properties`, crear `signingConfigs.create("release")` con `keyAlias`, `keyPassword`, `storeFile`, `storePassword` y asignarlo a `buildTypes.release.signingConfig`.
   - Si no existe `key.properties`, mantener fallback a `debug` **solo** si no se está compilando un release firmado (o imprimir un aviso claro en Gradle) para no romper `flutter test` / CI local.
   - Mantener `applicationId` configurable o confirmado (actualmente `org.busapp.commuter`, alineado con `PRODUCT_BUNDLE_IDENTIFIER` en iOS y `defaultUserAgentPackageName` en `app/lib/core/config/app_config.dart`).
2. **Crear `app/android/key.properties.example`:**
   ```properties
   storePassword=CAMBIAR_PASSWORD_KEYSTORE
   keyPassword=CAMBIAR_PASSWORD_LLAVE
   keyAlias=upload
   storeFile=/ruta/segura/fuera/del/repo/busapp-upload-keystore.jks
   ```
3. **Actualizar etiqueta visible (cuando el usuario defina el nombre comercial final):**
   - `app/android/app/src/main/AndroidManifest.xml`: `android:label` (actualmente `"bus_app_commuter"`).
   - `app/ios/Runner/Info.plist`: `CFBundleDisplayName` (actualmente `"Bus App Commuter"`).
4. **Verificar tracking GPS en segundo plano con pantalla bloqueada:**
   - Revisar `app/lib/features/trip_tracking/data/services/flutter_background_tracking_service.dart` y `app/lib/features/trip_tracking/presentation/bloc/trip_tracking_bloc.dart`: actualmente el isolate de fondo solo gestiona la notificación persistente mientras `geolocator` corre en el isolate principal. Documentar/verificar que `LocationSettings` use `AndroidSettings(foregroundNotificationConfig: ...)` o que el servicio foreground mantenga vivo el stream en Android 12–15 con pantalla apagada; si en pruebas reales de campo el sistema detiene los pings con pantalla bloqueada, mover el ciclo GPS + HTTP ping al isolate de `flutter_background_service` (usando el `api_base_url` que ya se envía en `service.invoke('configure', ...)`).

#### Criterio de verificación (2.5)
- `cd app && flutter analyze && flutter test` pasan sin errores.
- `cd app && flutter build apk --release --dart-define=API_BASE_URL=https://api.tudominio.com` compila correctamente.

---

## 3. Guía manual para ti: aprovisionamiento del servidor (primera vez)

Estos pasos los haces **tú** una sola vez al contratar el VPS y comprar tu dominio.

### 3.1 Configurar DNS
En tu proveedor de DNS (Cloudflare, Namecheap, Porkbun, etc.), crea dos registros tipo `A` apuntando a la IP pública de tu VPS:
- `api.tudominio.com` → `<IP_DEL_VPS>`
- `admin.tudominio.com` → `<IP_DEL_VPS>`

> **Si usas Cloudflare:** para `api.tudominio.com` se recomienda empezar con **DNS only (nube gris)** para que Caddy obtenga el certificado SSL directamente y Cloudflare no interfiera con conexiones SSE largas. Si luego activas el proxy (nube naranja), verifica que el stream SSE no se corte cada 100 s.

### 3.2 Preparar el VPS Linux (Ubuntu 24.04 / Debian 12)
```bash
# 1. Actualizar sistema e instalar utilidades básicas
sudo apt update && sudo apt upgrade -y
sudo apt install -y git ufw fail2ban curl ca-certificates

# 2. Firewall: solo SSH, HTTP y HTTPS
sudo ufw allow OpenSSH
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw allow 443/udp
sudo ufw enable

# 3. Instalar Docker + Docker Compose Plugin (script oficial)
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker $USER
# Cierra sesión SSH y vuelve a entrar para que aplique el grupo docker
```

### 3.3 Clonar repositorio y crear `.env.prod`
```bash
sudo mkdir -p /opt/bus-app
sudo chown -R $USER:$USER /opt/bus-app
git clone <URL_DE_TU_REPO> /opt/bus-app
cd /opt/bus-app

cp .env.prod.example .env.prod
chmod 600 .env.prod
```

Edita `.env.prod` con `nano .env.prod` y genera secretos fuertes:
```bash
# Generar contraseñas URL-safe para Postgres/Redis (evita `/` o `+` en DATABASE_URL)
openssl rand -hex 24

# Generar APP_KEY para Laravel (formato base64:...)
echo "base64:$(openssl rand -base64 32)"
```

Revisa especialmente estas variables en `.env.prod`:
- `API_DOMAIN=api.tudominio.com`
- `ADMIN_DOMAIN=admin.tudominio.com`
- `ACME_EMAIL=tu-correo@tudominio.com`
- `POSTGRES_USER=busapp`
- `POSTGRES_PASSWORD=<clave-fuerte-1>`
- `POSTGRES_DB=busapp`
- `DATABASE_URL=postgres://busapp:<clave-fuerte-1>@postgres:5432/busapp?sslmode=disable`
- `REDIS_PASSWORD=<clave-fuerte-2>`
- `APP_KEY=base64:<clave-generada>`
- `ADMIN_DEFAULT_EMAIL=tu-admin@tudominio.com`
- `ADMIN_DEFAULT_PASSWORD=<clave-fuerte-3>`
- `CORS_ALLOWED_ORIGINS=https://admin.tudominio.com`

---

## 4. Primer despliegue (orden exacto para la BD con doble esquema)

Sigue este orden la **primera vez** para que PostgreSQL cree primero `public` (Go + PostGIS) y luego `admin` (Laravel):

```bash
cd /opt/bus-app

# 1. Construir imágenes de Go y Laravel
docker compose -f compose.prod.yaml --env-file .env.prod build

# 2. Levantar solo PostgreSQL/PostGIS y Redis, y esperar a que estén healthy
docker compose -f compose.prod.yaml --env-file .env.prod up -d postgres redis
docker compose -f compose.prod.yaml --env-file .env.prod ps

# 3. Inicializar esquema 'public' (extensiones PostGIS + pg_trgm + tablas de tránsito)
# Opción A: Migraciones + rutas/POIs GeoJSON de prueba de San Salvador
docker compose -f compose.prod.yaml --env-file .env.prod run --rm --entrypoint /app/seed api
# Opción B (si quieres empezar 100% vacío y cargar todo desde Filament):
# docker compose -f compose.prod.yaml --env-file .env.prod run --rm --entrypoint /app/migrate api

# 4. Inicializar esquema aislado 'admin' para Laravel + Filament
docker compose -f compose.prod.yaml --env-file .env.prod run --rm admin php artisan admin:ensure-schema
docker compose -f compose.prod.yaml --env-file .env.prod run --rm admin php artisan migrate --force --seed

# 5. Levantar todo el stack (Go API, Admin Laravel y Caddy con SSL automático)
docker compose -f compose.prod.yaml --env-file .env.prod up -d
```

### Verificación inmediata
```bash
# Debe devolver HTTP 200 con estado ok para postgres y redis
curl -i https://api.tudominio.com/health

# Debe devolver la lista de rutas en JSON
curl https://api.tudominio.com/api/v1/routes

# Verificar SSE sin buffering (debe devolver evento inicial al instante y : keepalive cada 15s)
curl -N https://api.tudominio.com/api/v1/routes/1/stream
```
Luego abre `https://admin.tudominio.com/admin` en tu navegador e inicia sesión con `ADMIN_DEFAULT_EMAIL` y `ADMIN_DEFAULT_PASSWORD`.

---

## 5. Cómo hacer actualizaciones futuras (sin perder datos)

Cada vez que subas cambios a Git y quieras actualizar producción:

```bash
cd /opt/bus-app

# 1. Respaldo rápido antes de tocar producción
./deploy/scripts/backup_postgres.sh

# 2. Traer cambios y reconstruir imágenes
git pull origin main
docker compose -f compose.prod.yaml --env-file .env.prod build api admin

# 3. Aplicar SOLO migraciones nuevas (NO correr /app/seed si ya editaste rutas en Filament)
docker compose -f compose.prod.yaml --env-file .env.prod run --rm --entrypoint /app/migrate api
docker compose -f compose.prod.yaml --env-file .env.prod run --rm admin php artisan migrate --force

# 4. Recrear contenedores de aplicación sin reiniciar postgres/redis
docker compose -f compose.prod.yaml --env-file .env.prod up -d --no-deps api admin

# 5. Comprobar salud y logs
curl https://api.tudominio.com/health
docker compose -f compose.prod.yaml --env-file .env.prod logs --tail=50 api admin
```

---

## 6. Backups automáticos y comandos de mantenimiento

### 6.1 Programar backup diario (crontab en el VPS)
```bash
sudo mkdir -p /var/backups/busapp
sudo chown -R $USER:$USER /var/backups/busapp

crontab -e
```
Agrega esta línea (corre todos los días a las 3:15 AM):
```cron
15 3 * * * /opt/bus-app/deploy/scripts/backup_postgres.sh >> /var/backups/busapp/backup.log 2>&1
```
> **Muy importante:** configura `rclone` apuntando a Cloudflare R2 o Backblaze B2 (tienen capa gratuita generosa para backups pequeños) para sacar una copia fuera del VPS. Un backup que solo vive en el mismo disco no te salva si el VPS falla.

### 6.2 Restaurar un backup (incluye ambos esquemas `public` y `admin`)
```bash
docker compose -f compose.prod.yaml --env-file .env.prod exec -T postgres \
  pg_restore -U busapp -d busapp --clean --if-exists --no-owner < /var/backups/busapp/busapp_YYYYMMDD_HHMMSS.dump
```

### 6.3 Comandos útiles de depuración (cuando necesites meter mano)
```bash
# Ver logs en vivo del backend Go (JSON estructurado)
docker compose -f compose.prod.yaml --env-file .env.prod logs -f api

# Ver logs de Caddy (certificados SSL y errores HTTP)
docker compose -f compose.prod.yaml --env-file .env.prod logs -f caddy

# Abrir psql e inspeccionar ambos esquemas
docker compose -f compose.prod.yaml --env-file .env.prod exec postgres psql -U busapp -d busapp
# Dentro de psql:
#   \dn             -- lista esquemas (public, admin)
#   \dt public.*    -- tablas de Go
#   \dt admin.*     -- tablas de Laravel

# Inspeccionar sesiones activas de buses en Redis (DB 0)
docker compose -f compose.prod.yaml --env-file .env.prod exec redis \
  redis-cli -a "<REDIS_PASSWORD>" KEYS "telemetry:*"

# Probar telemetría y SSE en producción desde tu PC con el simulador Go
cd backend
go run ./cmd/simulator -api-url https://api.tudominio.com -variant-id 1 -buses 2 -interval 10s
```

### 6.4 Alternativa si prefieres Nginx en vez de Caddy
Si ya manejas Nginx en el host con Certbot, asegúrate de incluir estas directivas en el `location` de `api.tudominio.com` para no romper SSE:
```nginx
proxy_http_version 1.1;
proxy_set_header Connection "";
proxy_buffering off;
proxy_cache off;
proxy_read_timeout 3600s;
```

---

## 7. Compilación, distribución y pruebas reales de Flutter (`app/`)

### 7.1 Generar llave de firma Android (una sola vez, en tu PC local)
```bash
keytool -genkey -v \
  -keystore ~/busapp-keys/busapp-upload-keystore.jks \
  -keyalg RSA -keysize 2048 -validity 10000 \
  -alias upload
```
1. **Haz respaldo de ese archivo `.jks` y sus contraseñas** (gestor de contraseñas + copia cifrada). Si lo pierdes, no podrás actualizar tu app en Play Store.
2. Copia `app/android/key.properties.example` a `app/android/key.properties` y rellena la ruta y contraseñas (está en `.gitignore`).

### 7.2 Compilar para pruebas reales
- **APK para instalar directo en Android o subir a Firebase App Distribution (lo más rápido para probar hoy):**
  ```bash
  cd app
  flutter build apk --release \
    --dart-define=API_BASE_URL=https://api.tudominio.com
  ```
  El archivo queda en `app/build/app/outputs/flutter-apk/app-release.apk`.
- **App Bundle (`.aab`) para Google Play Console (Pruebas internas / cerradas / Producción):**
  ```bash
  cd app
  flutter build appbundle --release \
    --dart-define=API_BASE_URL=https://api.tudominio.com
  ```
  *(Recuerda incrementar el número de compilación `+1` → `+2` en `version:` de `app/pubspec.yaml` en cada subida).*
- **iOS (requiere Mac + Xcode + cuenta Apple Developer de USD 99/año, o CI como Codemagic):**
  ```bash
  cd app
  flutter build ipa --release \
    --dart-define=API_BASE_URL=https://api.tudominio.com
  ```
  Sube el `.ipa` a App Store Connect para distribuir por **TestFlight**.

### 7.3 Checklist de pruebas reales en campo (San Salvador)
Antes de abrir la app a más usuarios, valida estos 6 escenarios con 2 teléfonos físicos:
1. **Carga de rutas reales en Filament:** traza 1 o 2 rutas reales con `LineStringMapPicker` y ubica sus paradas con `PointMapPicker`. Verifica que aparezcan limpias en la app Flutter.
2. **Prueba remota con simulador:** corre `cmd/simulator` contra `https://api.tudominio.com`, abre la app en tu celular con datos móviles (4G/5G, sin Wi-Fi) y confirma que el bus se mueve en tiempo real (SSE) y aparece en *Live Monitor* de Filament.
3. **Viaje real con pantalla encendida:** súbete a un bus/vehículo sobre la ruta trazada, inicia seguimiento en Teléfono A y observa el movimiento en Teléfono B. Revisa que los pings respondan `200` cada ~10 s en los logs de Go.
4. **Viaje real con pantalla bloqueada (crítico):** bloquea la pantalla del Teléfono A durante 5–10 minutos en movimiento (prueba en marcas con ahorro agresivo como Xiaomi/Samsung). Verifica en logs de Go si siguen llegando pings cada 10 s y si la notificación persistente sigue activa.
5. **Pruebas de reglas del pipeline:**
   - Aléjate >100 m del trazado de la ruta → debe expulsar la sesión con `422 off_route` y desaparecer del mapa.
   - Quédate estacionado >3 min en un punto → debe pausar con `422 immobile`.
   - Cierra el viaje manualmente → `DELETE /api/v1/telemetry/session/{id}` (`204`) y desaparece de inmediato.
6. **Ajuste de parámetros reales:** si en zonas con edificios/árboles el GPS salta mucho y expulsa falsamente a usuarios, ajusta `CORRIDOR_MAX_METERS` (ej. de `100` a `130`–`150`) o `IMMOBILITY_MAX_SECONDS` (ej. `240` para tráfico pesado en hora pico) directamente en `.env.prod` y reinicia solo `api`.

---

## 8. Antes del lanzamiento público masivo (y cómo escalar)

Cuando las pruebas reales pasen bien y vayas a abrirlo al público general:
1. **Cambiar el servidor de tiles del mapa (`TILE_URL`):** la política de uso de `tile.openstreetmap.org` **prohíbe** tráfico alto de apps móviles. Antes de publicar masivamente, contrata un proveedor (MapTiler, Stadia Maps, Carto, Protomaps) y pasa `--dart-define=TILE_URL=https://...` en Flutter y `MAP_TILE_URL` en Laravel.
2. **Requisitos de Google Play para ubicación en primer plano:** al declarar `FOREGROUND_SERVICE_LOCATION`, Play Console pide completar la declaración de servicios en primer plano y adjuntar un video corto mostrando la notificación persistente y cómo el usuario inicia/detiene el viaje voluntariamente. Cuentas personales nuevas también requieren prueba cerrada con testers activos por 14 días.
3. **Ruta de escalamiento sin reescribir código:**
   - **Nivel 1 (tráfico creciente en el mismo VPS):** cachear las geometrías de `route_variants` en memoria de Go (reduce a casi 0 las consultas a PostgreSQL por ping GPS) y subir plan del VPS.
   - **Nivel 2 (BD gestionada / separada):** hacer `pg_dump` (incluye `public` y `admin`), restaurar en un PostgreSQL gestionado con PostGIS (DigitalOcean Managed Postgres, AWS RDS, Cloud SQL o Supabase) y cambiar únicamente `DATABASE_URL` en Go y `DB_HOST`/`DB_SSLMODE=require` en Laravel.
   - **Nivel 3 (múltiples instancias del backend Go):** como el estado de telemetría y Pub/Sub ya viven en Redis (`realtime/redis_pubsub.go`), puedes escalar horizontalmente varios contenedores `api` detrás del balanceador sin perder sincronización SSE.
