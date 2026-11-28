# Last Day Cloud Gaming

Infraestructura experimental para ejecutar el cliente Linux de Last Day en sesiones aisladas y transmitirlo a un navegador. Todo el contenido de este directorio es independiente del videojuego: no modifica su proyecto, ejecutable ni protocolo.

## Decisión tecnológica

Se selecciona **Selkies** sobre la imagen base `ghcr.io/selkies-project/selkies/base:main-ubuntu26.04`:

- Cliente HTML5 integrado; el jugador no instala nada.
- Captura X11/Wayland, audio PipeWire, teclado, ratón, micrófono y pantalla completa.
- Un solo puerto TCP en modo WebSocket; WebRTC queda como opción posterior.
- Codificación H.264/H.265/VP8/VP9/AV1/JPEG, usando VA-API o NVENC cuando exista.
- Sesiones rootless en contenedores, una instancia completa por jugador.

Sunshine queda descartado para esta plataforma porque su cliente natural es Moonlight; usarlo desde navegador exigiría añadir Moonlight Web como traductor y aumentaría la cadena. GStreamer se usa dentro de Selkies, no como implementación propia, para no duplicar señalización, entrada y adaptación de bitrate.

## Transporte y Cloudflare

La primera versión usa el transporte WebSocket de Selkies. Es TCP y puede atravesar un proxy HTTP/HTTPS. La documentación oficial de Cloudflare indica que Cloudflare Tunnel es un off-ramp para aplicaciones y no debe asumirse como transporte directo del UDP efímero de WebRTC. WebRTC se evaluará después con rango de puertos controlado, UDP mux o TURN; no forma parte de la primera prueba.

## Arquitectura

```text
navegador
   │ HTTPS/HTTP + WebSocket
   ▼
proxy/orquestador Last Day Cloud
   │ Docker API local
   ├── contenedor sesión A: Selkies + LastDay.x86_64
   ├── contenedor sesión B: Selkies + LastDay.x86_64
   └── ...
        │ wss://servidor.cronicasdesupervivencia.com
        ▼
servidor multijugador actual, sin cambios
```

Cada sesión recibe:

- su propio contenedor Docker;
- su propio `Xvfb`, PipeWire y pila Selkies;
- su propio directorio `/home/ubuntu` persistente;
- puerto local aleatorio dentro de un rango controlado;
- una ruta propia `SELKIES_SUBFOLDER=/s/<id>/`, multiplexada por el orquestador;
- límites de CPU, memoria y procesos;
- acceso de solo lectura al ejecutable común;
- acceso a `/dev/dri` cuando esté disponible.

La ventana se ejecuta como aplicación única maximizada (`SELKIES_WM=true`), con escritorio bloqueado (`SELKIES_DESKTOP=false|locked`), sin menús ni atajos del gestor de ventanas. La imagen base no incluye terminal ni escritorio.

## Hardware comprobado el 2026-11-28

Servidor `192.168.1.23`:

- HP ProDesk 600 G1 SFF, Linux x86_64.
- Intel Core i5-4590, 4 núcleos.
- 16 GB RAM.
- GPU integrada Intel HD 4600 (`i915`, `/dev/dri/renderD128`).
- **No hay NVIDIA GTX 1660 Super instalada** (`nvidia-smi` ausente y no aparece en `lspci`).
- Docker 28.2.2 disponible.

La capacidad concurrente no se declara antes de medir. El primer objetivo es una sesión 720p30 usando Quick Sync/VA-API si el driver i965 lo permite, con x264 como reserva.

## Componentes

- `orchestrator/`: API y gestor de sesiones.
- `web/`: interfaz de jugador y panel de administración.
- `bin/`: instalación, preparación y pruebas locales.
- `config/`: perfiles y ejemplos de entorno.
- `test/`: pruebas sin necesidad de iniciar el videojuego.
- `docker-compose.yml`: despliegue de referencia del orquestador.

## Instalación local de prueba

En el servidor Linux:

```bash
sudo cloud-gaming/bin/install_host.sh
cloud-gaming/bin/prepare_runtime.sh /var/www/cronicas/descargas/LastDay-Linux.x86_64
cloud-gaming/bin/install_orchestrator.sh
```

El instalador no toca `lastday-server.service`, Apache ni Cloudflare. Después:

```bash
systemctl --user status lastday-cloud-orchestrator
curl http://127.0.0.1:8095/api/status
```

La interfaz local queda en `http://192.168.1.23:8095/` durante la validación.

## Perfiles iniciales

| perfil | resolución | FPS | bitrate inicial |
|---|---:|---:|---:|
| `480p30` | 854×480 | 30 | 1.8 Mbps |
| `720p30` | 1280×720 | 30 | 3.5 Mbps |
| `720p60` | 1280×720 | 60 | 6 Mbps |
| `1080p30` | 1920×1080 | 30 | 6 Mbps |
| `1080p60` | 1920×1080 | 60 | 10 Mbps |

Son valores iniciales, no mediciones. Selkies adapta el bitrate a la congestión; el rendimiento real se documentará tras `tools`-pruebas locales.

## Seguridad aplicada

- Un contenedor por jugador, ejecutado por el usuario sin privilegios de la imagen.
- `--security-opt no-new-privileges`, `--cap-drop ALL`, límites de memoria/CPU/PIDs.
- Binario montado solo lectura; configuración mutable aislada por sesión.
- Puerto del streaming escuchando únicamente en loopback del host.
- El orquestador emite tokens opacos de sesión y administra el acceso.
- Contraseña de administración en archivo `0600`, nunca en el repositorio.
- Límite configurable y cola de espera; sesiones inactivas expiran.
- Cada sesión se puede destruir individualmente junto con su volumen si expira.

## Estado de madurez

La rama implementa una prueba de concepto local. No incluye aún publicación en `https://jugar.cronicasdesupervivencia.com`, TURN público, ni cifras de capacidad. Esas partes quedan expresamente pendientes de validación.
