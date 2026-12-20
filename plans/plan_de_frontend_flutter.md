# Plan de Frontend: Flutter

Plan técnico y de ejecución para la aplicación móvil de transporte público colaborativo, estructurado con arquitectura *feature-first*, adaptadores desacoplados para mapas/GPS y máquina de estados para el rastreo anónimo.

---

## 1. Stack y paquetes recomendados

> Verifica siempre versiones actuales y licencias en [pub.dev](https://pub.dev/) antes de fijarlos en `pubspec.yaml`.

* **Mapa:** `flutter_map` + `latlong2` (arranque más rápido con widgets estándar) o `maplibre` (renderizado vectorial en GPU). **Importante:** envuélvelo detrás de tu propio adaptador en `core/map` para poder cambiar sin tocar las pantallas.
* **Estado e inyección:** `flutter_bloc` + `get_it` (muy limpio para modelar la máquina de estados del viaje) o `flutter_riverpod` (unifica estado e inyección). Elige uno solo y mantenlo consistente.
* **Red:** `dio` (HTTP con interceptores y timeouts). Para SSE puedes usar el stream de respuesta de `dio` o `http` (o `web_socket_channel` si eliges WebSockets).
* **Navegación:** `go_router`.
* **GPS y permisos:** `geolocator` y `permission_handler`. En Fase 3, `flutter_background_service` para segundo plano.
* **Modelos y utilidades:** `equatable` o `freezed` (inmutabilidad), `uuid` (para `session_id` efímero).

---

## 2. Estructura de carpetas

```text
app/lib/
├── main.dart
├── app.dart
├── core/
│   ├── config/          # URLs y constantes por entorno (--dart-define)
│   ├── error/           # Result<T> / Failure sellados
│   ├── network/         # Cliente Dio y cliente de stream (SSE/WS)
│   ├── location/        # Interfaz LocationService + implementación geolocator
│   ├── map/             # Interfaz MapAdapter + widget wrapper + modelos propios
│   ├── router/          # Configuración de go_router
│   └── theme/           # Paleta y tipografía
└── features/
    ├── routes/          # data/ | domain/ | presentation/ (lista, detalle, buscador)
    ├── live_map/        # data/ | domain/ | presentation/ (mapa, capas, marcadores)
    └── trip_tracking/   # data/ | domain/ | presentation/ (FSM de viaje anónimo)
```

---

## 3. Tareas por fase

### Fase 0 — Cimientos
- [ ] Crear el proyecto, activar reglas estrictas en `analysis_options.yaml` y definir la estructura *feature-first*.
- [ ] Configurar variables de entorno con `--dart-define` (ej. `API_BASE_URL` y `TILE_URL`).
- [ ] Crear el contrato en `core/map` e implementar el mapa base con atribución visible obligatoria a OpenStreetMap. Si usas `flutter_map`, configura un `userAgentPackageName` real (nunca `com.example.app`).
- [ ] Configurar el cliente HTTP (`dio`), manejo de errores tipados (`Failure`) y permisos básicos de ubicación en Android (`AndroidManifest.xml`) e iOS (`Info.plist`).

### Fase 1 — Catálogo, mapa y buscador
- [ ] Implementar `routes` (DTOs, *mappers* de GeoJSON a entidades propias, repositorio y casos de uso).
- [ ] Construir pantalla principal con el mapa (`live_map`) y hoja inferior o panel para listar rutas y alternar entre **ida** y **vuelta** en colores distintos.
- [ ] Dibujar la polilínea de la variante activa, sus paradas y el punto de ubicación actual del usuario.
- [ ] Construir el buscador de rutas con dos formas de entrada:
  - [ ] Texto con *debounce* (~400–500 ms contra `/api/v1/search/places`).
  - [ ] Toque directo en el mapa para fijar origen y destino.
- [ ] Mostrar la lista de rutas sugeridas ordenadas por distancia caminable y, al tocar una, pintarla en el mapa.

### Fase 2 — Modo "Voy en ruta" (primer plano)
- [ ] Implementar la **máquina de estados** en `trip_tracking`:
  `idle` → `requestingPermission` → `active` → `pausedOffRoute` → `stopped` / `error`.
- [ ] Diseñar el botón **"Iniciar viaje (anónimo)" / "Detener"** con un aviso breve explicando que no se guarda identidad ni historial.
- [ ] Al iniciar: generar un `session_id` (UUID v4) en memoria, suscribirse a `geolocator` con **filtro de distancia** (ej. ~15–20 m) y enviar *pings* a `/api/v1/telemetry/ping` respetando un intervalo mínimo (~10–15 s).
- [ ] Si el backend responde `off_route`, pasar el estado a `pausedOffRoute`, mostrar un aviso al usuario y detener el envío.
- [ ] Al pulsar "Detener", llamar a `DELETE /api/v1/telemetry/session/{sessionId}` y descartar el UUID.
- [ ] En `live_map`, aislar la capa de marcadores en vivo para que escuche el `Stream` de SSE/WebSocket **sin reconstruir el mapa base ni la polilínea**. Mostrar frescura del reporte (ej. *"hace 20 s"*).
- [ ] Asegurar que toda `StreamSubscription` (GPS y SSE/WS) se cancele en `dispose()` / `close()`.
- [ ] Escribir tests unitarios de la máquina de estados y de los *mappers* de GeoJSON.

### Fase 3 — Segundo plano y pulido
- [ ] Integrar rastreo en segundo plano (`flutter_background_service`) con notificación persistente en Android y `UIBackgroundModes` en iOS.
- [ ] Adaptar los marcadores para mostrar nivel de confianza cuando el backend envíe buses agrupados (*clustering*).
- [ ] Manejar reconexión automática con *backoff* exponencial si se corta la red móvil durante un viaje.
- [ ] Probar en calle con pantalla bloqueada para medir consumo real de batería y precisión GPS.

---

## 4. Criterios de sincronización con Backend (Go)

| Fase | Hito Frontend (Flutter) | Validación conjunta |
| :--- | :--- | :--- |
| **0** | App abre con mapa base, atribución y estructura lista. | `curl /health` responde `200` y las rutas semilla están en PostgreSQL. |
| **1** | Mapa pinta ida/vuelta + buscador por texto y toque en mapa. | Buscar A → B sugiere la ruta correcta; invertir B → A cambia al sentido contrario. |
| **2** | Modo "Voy en ruta" (FSM) + capa de buses en vivo sin lag. | Al correr `cmd/simulator`, el punto se mueve en la app en tiempo real y desaparece al vencer el TTL. |
| **3** | Segundo plano + indicador de confianza + reconexión. | Prueba real en bus con pantalla bloqueada y otro dispositivo observando la ruta. |