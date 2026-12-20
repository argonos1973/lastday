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

## Acceso directo por LAN (2026-12-07)

Todo el tráfico público atraviesa Cloudflare Tunnel, pero en la red del propio servidor ese rodeo cuesta ~25-30 ms de latencia base (medido: 10,7 ms RTT contenedor→servidor de juego por el túnel frente a 0,33 ms por LAN; el navegador local suma otros 11-19 ms por extremo). Dos mecanismos lo evitan cuando el jugador está en casa:

1. **Juego contenedor→servidor dedicado por LAN.** El servidor dedicado escucha además en la interfaz LAN (`LD_SERVER_BIND=0.0.0.0` en un drop-in systemd de .23) y el orquestador inyecta `LD_SERVER_URL=ws://192.168.1.23:8081` en los contenedores cuando `LD_CLOUD_SERVER_URL` está configurado. El cliente del juego acepta `--server-url` o `LD_SERVER_URL` como sustituto de la URL oficial; la contraseña embebida sigue aplicando porque es el mismo servidor por un camino más barato. Sin la variable, todo sigue yendo por el wss público como antes. Ambas URLs se configuran sin tocar systemd en `state/local-config.json` (`{"server_url": ..., "lan_url": ...}`); las variables de entorno tienen prioridad sobre el archivo.
2. **Navegador→orquestador por LAN.** El orquestador sirve HTTPS local en el puerto 8443 con el certificado autofirmado de `bin/ensure_dev_tls.sh` (ya existía de la prueba de concepto). Con `LD_CLOUD_LAN_URL=https://192.168.1.52:8443` configurado, `/api/status` lo anuncia y la portada lo sondea con un fetch `no-cors`: solo si el navegador lo alcanza y ya aceptó el certificado aparece el banner de acceso directo, que enlaza con el enlace firmado del superviviente para trasladar la identidad. La primera visita hay que hacerla a mano y aceptar la advertencia del navegador una vez.

El reinicio del orquestador no reconcilia sesiones vivas: los contenedores quedan huérfanos aunque sigan corriendo. Solo se reinicia con cero sesiones activas.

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

PipeWire crea la salida estéreo `output` al arrancar cada contenedor, antes del primer navegador. El juego espera esa salida y Selkies captura `output.monitor`: conectar el vídeo no debe sustituir el dispositivo que Godot está usando. Si no hay salida tras la espera, el lanzador registra `starting without sound` y usa `Dummy` solo para ese arranque. Para verificar cambios de audio, prueba con una sesión fría: comprueba `wpctl inspect @DEFAULT_AUDIO_SINK@` antes y después de conectar el vídeo y exige `[GEN] entry_to_control` con `PulseAudio`, no solo que se muestre el menú.

La portada espera a que responda el vídeo antes de mostrarlo. **Reconectar vídeo** reabre el mismo contenedor; tras recargar la pestaña, **Jugar** recupera su sesión si sigue activa. Cada pestaña recuerda únicamente el identificador, y el orquestador comprueba su cookie HTTP-only específica para consultar, transmitir o cerrar esa sesión. Cerrar una no cierra la de otra pestaña.

Además de la cookie de sesión, el orquestador estampa una cookie de jugador (`ldc_player`, ~13 meses, firmada con el mismo secreto) y mantiene `state/players.json` con `player_id → client_id`. En la creación de la plaza escribe ese `client_id` en `client_id.txt` del home efímero, así el personaje del servidor acompaña al navegador entre sesiones igual que el archivo en disco del cliente local. Si el jugador ya tiene una plaza viva, `POST /api/session` devuelve esa sesión (`resumed: true`) en lugar de levantar un segundo contenedor que competiría por el mismo `client_id` en el servidor del mundo — eso también da "retomar" en pestañas nuevas. Al cerrar la plaza se relee el `client_id.txt` del home y se corrige el registro si el juego generó uno distinto. La cookie es por navegador/origen, así que la identidad portable es el **enlace firmado**: `/api/status` devuelve `player_link` (`/p/<pid>.<hmac>`) y la landing lo muestra con un botón de copia. Abrir ese enlace en cualquier navegador o dispositivo estampa allí la cookie del mismo `player_id` — quien posee el enlace es ese jugador, hay que tratarlo como una contraseña. `/api/status` también devuelve `identity_bound`: mientras el `player_id` no tenga un `client_id` duradero en `players.json`, la portada muestra un aviso y exige confirmar explícitamente «soy un jugador nuevo» antes de crear una plaza. Ese freno evita que un navegador nuevo, una ventana privada o una cookie borrada generen un personaje vacío por accidente; la recuperación correcta es abrir primero el enlace privado del superviviente.

Al morir, el juego avisa al supervisor mediante `.cloud-player-died` y la plaza se retira. La web consulta su sesión cada tres segundos, también si el vídeo está oculto o ha fallado: al recibir un estado terminal o un 401/404 de la API de sesión, cierra el reproductor, libera la captura y la pantalla completa, borra el identificador de esa pestaña y vuelve a la portada. **Jugar** queda disponible, conservando la calidad elegida; solo una nueva pulsación crea otra plaza. Los fallos temporales de red se reintentan sin cerrar la partida. Un 404 del vídeo por sí solo no confirma que la sesión haya terminado, y una respuesta atrasada de la sesión anterior no puede cerrar la nueva.

`/api/status` y la consulta de una sesión leen el estado en memoria. El supervisor comprueba Docker en segundo plano; la creación, la retirada y las estadísticas de los contenedores no bloquean el bucle que reenvía el vídeo. Una plaza se reserva antes de lanzar Docker y no se reutiliza hasta que termina la retirada.

Cuando las plazas están ocupadas, la cola cuenta jugadores distintos, no
intentos. No reserva recursos ni garantiza orden de admisión. La portada
reutiliza su consulta de estado cada cinco segundos; al quedar una plaza
reintenta con el mismo `queue_id` y perfil. La admisión o el cierre de cuenta
retiran el turno, que también caduca tras una hora sin consultas de espera.
Una petición automática con un turno obsoleto no toma el control de otra
pestaña. Un **Jugar** explícito sí permite el relevo entre dispositivos.

El proxy mantiene ambos tramos de cada WebSocket con ping/pong tras 20 segundos
sin recibir tráfico.
En WebRTC, el vídeo y la entrada pueden seguir por UDP mientras la señalización
queda inactiva; esos pings evitan que el túnel público cierre esa conexión por
inactividad. No cuentan como actividad del jugador. Cuando un extremo deja de
responder, se cierran ambos sockets y sus lectores para permitir la reconexión.
`test_session_lifecycle.py` comprueba una señalización sin mensajes, el envío
posterior de texto/binarios y la retirada de un navegador que deja de responder.
La comprobación pública debe superar los dos minutos y verificar que siguen
llegando fotogramas, además de comprobar la recuperación tras un corte.

Al cerrar una plaza, el orquestador guarda `state/performance/<id>.json` fuera de la carpeta de la sesión, sin exponerlo en la web. Incluye el motivo de cierre, las ventanas medidas de juego conectado (FPS mínimos, peor fotograma y recuentos de tirones) y, si Selkies todavía responde, sus contadores de vídeo. Un episodio de omisión no es un número de fotogramas perdidos. `null` indica que la fuente no estaba disponible y `windows: 0` que no hubo muestras de juego en el registro leído. Se leen como máximo los últimos 4 MiB del log actual; no se guardan posiciones, contenido del juego ni credenciales.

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
cloud-gaming/bin/deploy_local_poc.sh sami@192.168.1.23
el script copia esta carpeta al servidor, prepara el runtime e instala el servicio de usuario
```

El instalador no toca `lastday-server.service`, Apache ni Cloudflare. Después:

```bash
systemctl --user status lastday-cloud-orchestrator
curl http://127.0.0.1:8095/api/status
```

La interfaz local queda en `http://192.168.1.23:8095/` durante la validación.

### Despliegue en el portátil (192.168.1.52, Linux Mint 22.2)

Instalado el 2026-12-01 con el cliente `258cd153` (SHA-256 `df2cdb0a…`). Diferencias frente al flujo estándar:

- `docker.io` 29.1.3 de los repos de Ubuntu + `python3.12-venv` se instalaron con apt; el usuario entra en el grupo `docker`.
- **El servicio `--user` no sirve cuando el usuario se une al grupo `docker` sin cerrar sesión**: el gestor systemd del usuario conserva los grupos de cuando arrancó, y `SupplementaryGroups` no está permitido en unidades `--user` (fallo `216/GROUP`). El orquestador corre como **servicio de sistema** `/etc/systemd/system/lastday-cloud-orchestrator.service` con `User=sami` + `SupplementaryGroups=docker` — mismo env y rutas que la unidad `--user`.
- Disco 138 GB al ~96-99 % antes de empezar: la imagen Selkies (~2,3 GB) + el cliente (~2,6 GB) + contenedores apenas dejan margen; conviene vigilar `df -h` antes de actualizar el ejecutable.

Validado en .52: sesión `minimo` creada por API, contenedor healthy, captura `/api/screenshot` con el menú real del juego, flujo `/play/<sid>/<token>` → cookie → stream 200, HTTPS local 8443 activo y handshake WebSocket `101` desde dentro del contenedor hacia `wss://servidor.cronicasdesupervivencia.com`.


## Controles del navegador

La partida se abre en una modal sobre la portada. **Ocultar partida** desconecta el vídeo, pero no finaliza la sesión: **Retomar mi partida** vuelve a la misma plaza mientras no haya caducado. **Opciones → Finalizar sesión** sí libera la plaza. En escritorio, **Activar ratón para jugar** captura el movimiento relativo sin ampliar la pestaña. **Pantalla completa** es un control independiente del reproductor. `Tab` abre el inventario mostrando el cursor de Godot dentro del vídeo: la captura del navegador se conserva. Al cerrarlo con `Tab`, su botón o una acción del juego, la cámara vuelve a responder sin otra activación. `Esc` permite liberar el puntero del navegador. Selkies compone el cursor nativo durante la captura; el lanzador configura una flecha incluso cuando la imagen Linux no tiene un tema de cursores instalado.

En una pantalla táctil, también con un trackpad conectado, el reproductor usa el espacio disponible sin exigir pantalla completa. Los mandos se sitúan a los lados en pantallas panorámicas y debajo del vídeo en vertical y en tablets 4:3. La imagen conserva su proporción y no se limita al ancho nativo dividido por la densidad de píxeles. **Controles táctiles** permite mostrar u ocultar el panel. La pantalla completa incluye los controles; el iframe no puede ampliarse por separado y taparlos. Si el navegador no admite pantalla completa, **Ampliar vista** oculta la barra inferior y deja más sitio al vídeo en horizontal. Vuelve a **Vista normal** para reconectar o desactivar los mandos.

- **Mover** permite diagonales. Activa **Correr** para enviar `Shift` solo al avanzar. Se respeta el agotamiento del juego y el doble toque de PC. Desliza en **Cámara** para girar; puedes deslizar también sobre **Apuntar** o **Atacar** sin soltar el botón. **Usar** mantiene F mientras dura la pulsación; **Recoger** envía C. Apuntar equivale al botón derecho: si el juego muestra una acción contextual, esta tiene prioridad.
- **Inventario** envía Tab. Sobre el vídeo, toca para hacer clic, toca dos veces para activar, arrastra desde el objeto para moverlo, mantén 480 ms sin arrastrar para el menú contextual o desliza dos dedos para desplazar una columna. El primer contacto se reserva hasta distinguir el gesto, sin enviar un clic izquierdo antes del derecho. La web no deduce el estado del inventario contando pulsaciones de Tab.
- **Más** permite ajustar la sensibilidad, seleccionar manualmente **A pie**, **Barco** o **Helicóptero** y acceder a fabricación, comida, equipo, descanso, chat, confirmación y cancelación. En el helicóptero el mando avanza y gira; los botones laterales desplazan, y Subir/Bajar controlan la altura. En el barco los comandos dependen del modelo y del puesto a bordo. Cambiar de panel no embarca ni desembarca al personaje.
- Para escribir el nombre toca el campo del juego y después **Teclado**. **Más → Chat** abre el chat y enfoca el teclado de Selkies en el mismo gesto. Toca la imagen para volver al juego.

`node test/test_modal_tablet.cjs` (Playwright en `NODE_PATH`, Chrome en `CHROME_BIN`) comprueba tablet, móvil, pantalla híbrida con puntero fino y escritorio. Usa admisión y vídeo simulados, con una superficie `input#overlayInput` independiente del vídeo. Mide el espacio y el acceso a los controles en ambas orientaciones; prueba carrera, puntería y disparo simultáneos con giro, F sostenida, cancelación, gestos de inventario, teclado, cambio de vehículo, reconexión, captura en PC, resolución, pantalla completa del padre y una sola creación de plaza al ocultar y retomar. `SprintStaminaRegression.gd` comprueba también la tecla mantenida, agotamiento, recuperación y compatibilidad con el doble toque.

La misma prueba cubre el fin de sesión con vídeo visible y oculto, sesiones antiguas, caducidad durante la conexión, 401/404, respuesta tardía después de empezar otra partida y un fallo temporal 503 sin perder la sesión. `--lifecycle-only` ejecuta solo esos casos. La comprobación en Linux usa el cliente publicado con su jugador y HUD reales en un entorno privado, provoca la muerte mediante `SurvivalStats` y verifica el marcador, la retirada por el supervisor, la vuelta automática a la portada y la creación explícita de otra partida.

Last Day usa las flechas para mover al personaje. El clic del botón de captura no se envía al juego; el navegador lo usa para autorizar el bloqueo del puntero. La franja solo indica **Ratón capturado** cuando `pointerLockElement` corresponde al control de entrada del stream. También se puede salir de la captura con `Esc`.

Dentro de la modal, `Ctrl+Shift+X`, `Ctrl+Shift+clic izquierdo` y **Activar ratón para jugar** capturan el cursor sin cambiar el tamaño de la ventana; `Ctrl+Shift+F` usa la pantalla completa del reproductor completo. Sin captura, el ratón envía posiciones absolutas y se detiene en los bordes del navegador. Se requiere HTTPS (o localhost); la franja avisa si falta y muestra un error si el navegador rechaza la captura.

No se fuerza `SELKIES_RAW_POINTER_MOTION=true|locked`: Selkies aplica su valor por plataforma y permite la preferencia del jugador. En Mac el valor predeterminado es sin movimiento crudo: forzarlo elimina la aceleración local y puede hacer que movimientos lentos resulten demasiado pequeños. Esto no cambia la sensibilidad ni el controlador del cliente de escritorio.

En `--cloud-mode`, Escape fuera de los menús ya no libera también el cursor de Godot: el navegador puede liberarlo, pero recuperarlo allí no produce un nuevo foco de ventana X11. Antes quedaba `Input.mouse_mode=VISIBLE` y `PlayerController._input` descartaba los movimientos aunque el navegador volviera a estar capturado. Los menús de Main/HUD conservan sus cambios explícitos de modo; escritorio conserva su comportamiento previo. `tools/debug/CloudMouseRegression.gd`, ejecutado gráficamente con y sin `-- --cloud-mode`, reproduce el fallo (dos aserciones antes del cambio) y comprueba giro tras Escape, respeto del cursor visible de menú y recuperación al cerrar el menú.

Regresión de navegador: `test/test_game_controls.cjs` usa Chrome y `puppeteer-core` con `CLOUD_PLAY_URL` y `CLOUD_TEST_DIR` (directorio existente bajo `build/tmp/`). `CLOUD_LOCAL_CONTROLS=1` sustituye los scripts al cargarlos o los instala sobre un backend Selkies de prueba sin el wrapper. Comprueba captura real, ausencia de clic de activación en el juego, mensajes relativos al superar los bordes, conservación de captura durante `Tab`, liberación a coordenadas absolutas, recaptura y rechazo de captura. Escucha también el WebSocket del worker de Selkies; observar solo el hilo principal no registra los mensajes actuales.

La comprobación gráfica debe usar el `HUD` y `PlayerController` reales: abrir inventario, mover su cursor sin girar al personaje y cerrar tanto con `Tab` como con su botón antes de volver a girar. Una prueba de mensajes del navegador no confirma por sí sola ese estado del juego. Puede ejecutarse en una escena privada sin servidor multijugador ni guardados reales. Las pruebas con entrada táctil emulada no sustituyen la valoración del manejo en una tablet física.

## Perfiles de vídeo

### WebRTC desde Internet sin abrir puertos

Producción ya opera con Cloudflare Realtime TURN activo (`turn_key_file` en
`state/local-config.json` de `.52`). El mecanismo para otro orquestador es el
mismo: crear una **TURN key** en Realtime (no el token del
túnel), guardar `{"uid":"...","secret":"..."}` en un archivo modo 0600 del
usuario del orquestador, fuera del repositorio, de `web` y de los volúmenes
de los contenedores, y apuntar a su ruta con `LD_CLOUD_TURN_KEY_FILE` o
`turn_key_file` en `state/local-config.json`.

En modo WebRTC, si `lan_url` contiene una IPv4 privada literal, cada sesión
publica un puerto UDP únicamente en esa dirección LAN, con el mismo número que su puerto TCP
de proxy (por defecto, 18100–18119). Selkies usa ese puerto como mux de ICE y
anuncia la dirección LAN en sus candidatos host; la dirección interna del
puente Docker no es alcanzable desde otro equipo de la red. El HTTP del
contenedor sigue publicado solo en loopback. No hace falta abrir puertos en
el router para el acceso LAN. Las conexiones externas conservan STUN, TURN
y la alternativa WebSocket; se comprueba el par ICE seleccionado para saber
qué ruta está utilizando cada navegador.

El host pide credenciales válidas 12 horas al admitir una partida nueva.
Si falla, arranca con WebSocket. Si funciona, Selkies arranca en WebRTC con
ICE completo y conserva el cambio a WebSocket en su interfaz. Para partidas
de más de 12 horas se requiere reconectar por WebSocket o iniciar una nueva
sesión; no hay renovación automática de credenciales. El relay puede generar
costes por tráfico. Antes de activar en producción, probar desde otra red,
comprobar en `chrome://webrtc-internals` el par ICE seleccionado (`relay`,
transporte UDP), vídeo/entrada y el cambio a WebSocket en la misma plaza.
Comparar latencia bajo carga con el mismo perfil y la misma red. Retirar
`turn_key_file` y reiniciar sin sesiones activas devuelve el modo anterior.

En la práctica el relay casi no se usa: al negociar ICE completo, los dos
extremos se envían UDP simultáneamente y el mapeo temporal que cada NAT crea
con su propio tráfico saliente deja pasar el del otro (*hole punching*), así
que el vídeo suele ir directo navegador↔host sin tocar el router. TURN queda
para NAT simétrico/CGNAT estricto, típico de datos móviles. En la primera
sesión real el candidato relay no llegó a alojarse (`TURN allocation timed
out` en el log) porque el par directo ganó antes; es benigno mientras el
directo funcione, pero conviene verificar el relay de vez en cuando desde una
red que lo necesite.

### AV1 preferido y alternativa H.264

El valor por defecto es `SELKIES_ENCODER=av1enc,h264enc`. En la imagen
probada, pasar solo `av1enc` fija el codificador: el navegador puede
contestar H.264 y conectar por ICE sin recibir imagen. La lista permite
cambiar la captura a H.264 si el receptor no acepta AV1. Se verifican por
separado el codificador activo de Selkies (VA-API en la Intel Meteor Lake),
el códec de `inbound-rtp` y los fotogramas decodificados y presentados.
No se deduce el caudal ni el tipo de decodificador del nombre del códec.

Para fijar un codificador, `encoder` en `state/local-config.json` tiene
prioridad sobre `LD_CLOUD_ENCODER`. `h264enc` fuerza H.264; `av1enc` vuelve
al bloqueo anterior. Quitar ambas opciones restaura la negociación. Estos
ajustes se leen al arrancar el orquestador, no en sesiones ya iniciadas.

### Telemetría WebRTC por sesión

El resumen `state/performance/<id>.json` recoge además las claves `webrtc_*`
cuando la plaza usó WebRTC: codec negociado, bytes/paquetes y fotogramas
acumulados de vídeo, porcentaje de pérdida, jitter, fps reportados por el
navegador y RTT del par ICE (último y medio de los sondeos de consentimiento).
Salen de las etiquetas de la métrica `webrtc_statistics_info`, que Selkies
rellena con el RTCStatsReport del navegador y conserva después de la
desconexión. Los contadores corresponden al receptor de vídeo del informe,
no a la suma de audio, vídeo y reconexiones. Solo se usa el par que señala
`selectedCandidatePairId` del transporte de ese vídeo, en estado `succeeded`.
Si se ha perdido la selección, se omiten el RTT y la ruta: ni la nominación
ni los bytes acumulados prueban que un par siguiera activo. Con evidencia de
la selección, el resumen archiva también el tipo de candidato local/remoto
(`host`, `srflx`, `prflx` o `relay`), su protocolo y `webrtc_media_path`
(`udp-direct`, `tcp-direct`, `turn-udp`, `turn-tcp`, `turn-tls` o `turn`
si se desconoce el protocolo del relé), sin guardar direcciones IP.
Las plazas en WebSocket no tienen esa métrica
y mantienen solo `backpressure_episodes`/`omitted_frame_runs`.
El resumen también conserva la espera media del vídeo en el receptor
(`webrtc_jitter_buffer_ms_mean`), su objetivo de espera, el tiempo medio de
decodificación y el procesamiento total por fotograma, junto al número y
duración de las congelaciones. Son promedios acumulados del flujo de vídeo.
Para comparar intervalos se restan sus contadores de tiempo y fotogramas
entre dos muestras. Los FPS y el RTT deben leerse junto a estos valores:
el navegador puede mantener 30 FPS mientras presenta imágenes retrasadas.
`SELKIES_ENABLE_WEBRTC_STATISTICS=true|locked` es obligatorio en el arranque:
sin ese ajuste el navegador no envía `_stats_video` y el archivo solo tendría
fps/latencia agregada, sin codec, RTT ni pérdida.

`/api/status.transport` anuncia la configuración, no el transporte negociado.
La sesión devuelve `transport_offer` tras preparar ICE; la modal muestra el
transporte, códec y FPS comunicados por el reproductor actual. El archivo de
fin de sesión solo añade `transport_observed` cuando hay vídeo WebRTC o
actividad específica del relé WebSocket. Puede ser `mixed` tras un cambio de
transporte. La ausencia de estadísticas RTC no demuestra el uso de WebSocket.
Los descartes del pacer, los del puente y los del navegador son contadores
distintos: no se deben sumar. La profundidad de cola al cierre no es su máximo.

En `game`, `mean_fps` usa cuadros y tiempo real de las ventanas completas,
`slowest_window_fps` es la menor de esas tasas y `min_fps` conserva la lectura
histórica del motor. `worst_window_*` es el peor percentil de una ventana,
no un percentil global. Los informes anteriores sin duración siguen siendo
legibles y no aportan denominadores inventados.

| perfil | resolución inicial | FPS | CBR adaptativo por sesión |
|---|---:|---:|---:|
| `lento` | 854×480 | 30 | 0,8–4,5 Mbps |
| `minimo` | 1280×720 | 30 | 1,2–8 Mbps |
| `bajo` | 1280×720 | 30 | 1,5–12 Mbps |
| `medio` | 1600×900 | 30 | 2–16 Mbps |
| `alto` | 1920×1080 | 30 | 2,5–20 Mbps |
| `maximo` | 1920×1080 | 60 | 3–25 Mbps |
| `fluido45` (experimental) | 1280×720 | 45 | 1,5–12 Mbps |
| `fluido60` (experimental) | 1280×720 | 60 | 1,5–12 Mbps |

`experimental_profiles: true` en la configuración local o
`LD_CLOUD_EXPERIMENTAL_PROFILES=true` habilita las dos opciones manuales.
Están desactivadas de serie. No cambian Automático ni las opciones gráficas.
Al crear o retomar la sesión, `width`, `height` y `fps` describen el perfil de
esa plaza, no la última opción solicitada por el navegador. `SELKIES_FRAMERATE`
y `LD_CLOUD_FPS` salen de la misma tabla. El lanzador transmite los FPS a
Godot tras `--`; sin un valor válido arranca a 30. El límite no garantiza la
tasa renderizada, enviada, decodificada ni presentada.

Selkies arranca conservadoramente y ajusta el bitrate dentro de ese rango según
el caudal que aguante cada camino. Dos sesiones comparten la subida disponible
en lugar de descartar fotogramas contra dos objetivos fijos. El valor alto del
rango sigue disponible cuando una sola sesión o el camino lo permite.

Validación aislada con dos clientes `medio` (1600×900) detrás de un límite
compartido de 12 Mbps: ambos conservaron una mediana de 30 FPS y la conexión
quedó en `ok`. Con una imagen sintética de alto movimiento, la latencia
terminó entre 10 y 33 ms tras picos iniciales de 110 ms; no hubo nuevos
episodios de bloqueo en el último minuto. La prueba mide el reparto adaptativo,
no el caudal exacto que Cloudflare dará a cada jugador.

**Automático · Fluidez** elige `bajo` si el vídeo de la modal ocupa hasta 1280 píxeles físicos de ancho (incluye DPR, relación 16:9 y espacio que deja el mando); en otro caso elige `medio`. Si el navegador declara ahorro de datos o una red 2G elige `lento`. Se decide **antes** de crear la sesión. La selección manual admite 480p, 720p, 900p y 1080p y se recuerda en ese navegador. En una sesión creada como automática, tres muestras malas separadas por 3 s bajan un escalón de resolución (1080→900→720→480) sin sustituir contenedor ni partida; veinte muestras buenas permiten recuperar un escalón hasta el techo inicial, nunca por encima. Selkies sigue controlando primero el bitrate. Girar la tablet o ampliar la imagen no cambia esa decisión. El
lanzador pasa a Godot la resolución del perfil (`DISPLAY_SIZEW/H`) al crear
la ventana: maximizar X11 por sí solo no garantiza que la partida ocupe todo
el fotograma. El reproductor usa la resolución efectiva de la sesión. En
ventana y en pantalla completa no amplía los píxeles físicos salvo que el
jugador active **Ampliar imagen**. Esta opción solo cambia el tamaño en la
pantalla; no cambia el vídeo ni reinicia el juego.

En **Automático**, si WebRTC ofrece marcas de tiempo por fotograma, el
indicador *vídeo* estima los milisegundos entre la recepción del último paquete
y la presentación prevista en el navegador. El indicador *web* mide la consulta
HTTP de la sesión. La latencia de pulsación a imagen se mide aparte.

Se toma la mediana de cada intervalo de 3 s con al menos cinco fotogramas
válidos. Tres intervalos consecutivos con retraso de 180 ms o más permiten
bajar la resolución incluso con FPS estables. Entre cambios se esperan al
menos 15 s. Para recuperar calidad se exigen veinte intervalos buenos con una
espera de 100 ms o menos. Si se conoce el tiempo de decodificación, se estima
el coste del próximo tamaño en proporción a los píxeles y se reserva un 25 %
del tiempo por fotograma. Ocultar la pestaña o reconectar reinicia el muestreo.
WebSocket y los navegadores sin estas métricas conservan el ajuste por FPS y
estado de la conexión. Los perfiles manuales conservan la resolución elegida.

La API sin perfil conserva `bajo`. Dos conexiones Full HD pueden llegar como
máximo a 40 Mbps de vídeo en total, más audio y transporte, pero el control de
congestión reparte el caudal real disponible. Se mantienen dos plazas, Vulkan
Mobile, FXAA y escala 3D 1.

Prueba en la Intel del `.52` con el cliente `fec54594`, **dos clientes y dos codificadores H.264**: misma aldea, giro de 150 fotogramas y límite de 30 FPS. El peor p95 de GPU entre ambas plazas fue **36,2 ms a 1080p**, **18,2 ms a 900p** y **14,8 ms a 720p** (dos pasadas a 1080p y 720p, una a 900p). En esa escena los dos clientes dieron 30 FPS a 720p y 900p; no es una medición del bosque ni de la latencia desde la tablet.

## Seguridad aplicada

- Un contenedor por jugador, ejecutado por el usuario sin privilegios de la imagen.
- `--security-opt no-new-privileges`, `--cap-drop ALL`, límites de memoria/CPU/PIDs.
- Binario montado solo lectura; configuración mutable aislada por sesión.
- Puerto del streaming escuchando únicamente en loopback del host.
- El orquestador emite tokens opacos de sesión y administra el acceso.
- Contraseña de administración en archivo `0600`, nunca en el repositorio.
- Límite configurable y cola de espera; sesiones inactivas expiran.
- Cada sesión se puede destruir individualmente junto con su volumen si expira.

## Validación de la primera prueba local (2026-11-28)

Entorno: una sesión `720p30`, Intel HD 4600, imagen Selkies base con digest `sha256:b10a6205301da4bd1526427c4181218d1d5a3ff38d6b4c403743629818b0d573`.

Confirmado empíricamente:

- El contenedor arrancó como usuario uid 1000, con Xvfb acelerado por i915/DRI3.
- `LastDay.x86_64` arrancó sin dependencias dinámicas ausentes y quedó maximizado en la aplicación única.
- La captura `/api/screenshot` mostró el menú real de Last Day a 1280×720.
- Una tecla de cursor cambió el personaje del menú; un clic abrió el diálogo de nombre y otro lo aceptó.
- La grabación interna de 4,2 s produjo 53 frames de vídeo y 206 frames de audio Opus.
- Durante la carga del mundo el contenedor usó aproximadamente 113,78% de CPU (algo más de un núcleo) y 1,503 GiB de memoria. Es una muestra de una sesión en carga, no una cifra de capacidad.
- El cierre por API destruyó el contenedor y liberó el puerto; `lastday-server.service` siguió activo.

Bloqueo detectado:

- El único cliente Linux disponible (`/var/www/cronicas/descargas/LastDay-Linux.x86_64`, SHA-256 `e4eef49b55ac68f3a5e4b6d0868616c3412e9b76af1d9f751f030b6d9b18a9ac`, 24 de noviembre) conecta al servidor oficial, pero registra `sync_player_state`: el servidor envía 17 argumentos y ese cliente espera 16.
- Por tanto, la interacción multijugador completa no puede declararse validada con ese binario. La plataforma no lo oculta ni lo compensa modificando el protocolo.
- Tras la autorización expresa del operador se exportó un cliente Linux normal, sin modificar el juego ni crear una versión web: revisión del juego `6d21327d`, SHA-256 `0311fd25d10dc239678612aa9c087d0b8b53f2b59b9f67ca9e2ea93317bdfd22`. Con ese binario desapareció el error de RPC y se confirmó una conexión TCP/TLS saliente hacia el servidor oficial. En el hardware disponible la primera carga completa del mundo tardó aproximadamente seis minutos; después se verificó dentro de la partida el movimiento real con flecha arriba. El artefacto final exacto arrancó en una sesión nueva, mostró la revisión `v6d21327d` en el menú y tenía `liblastday_nav.so` cargada en el mapa de memoria del proceso.
- En una sesión pública temporal servida por `trycloudflare`, Chrome activó correctamente el modo juego (`pointerLock` y pantalla completa). Con el mundo ya cargado, el movimiento horizontal del ratón giró visiblemente la cámara y flecha arriba desplazó al personaje dentro del mundo. Sin ese modo el comportamiento incorrecto esperado es que el cursor se detenga en los bordes del navegador.

## Estado de madurez

La rama implementa la infraestructura y una prueba local funcional de streaming, entrada, audio y aislamiento. La interacción completa con jugadores/NPC queda bloqueada únicamente por la incompatibilidad del cliente Linux disponible. No incluye aún publicación en `https://jugar.cronicasdesupervivencia.com`, TURN público, medición de capacidad concurrente ni controles integrados definitivos de volumen/micrófono. Esas partes quedan expresamente pendientes de validación.


Consumo durante la carga inicial: aproximadamente 113% CPU y picos cercanos a 4 GiB RAM cgroup. Una vez dentro del mundo, una muestra puntual a 720p30 marcó 38–53% CPU y 4,0 GiB RAM cgroup; el límite inicial configurado es 5 GiB. No son mediciones de capacidad.



### HTTPS local de la prueba

Chrome exige un contexto seguro para WebCodecs; por eso el streaming H.264 no funciona desde otra máquina con `http://192.168.1.23:8095`. El orquestador puede servir además HTTPS local en `https://192.168.1.23:8443` mediante un certificado autofirmado generado por `bin/ensure_dev_tls.sh`. El navegador mostrará una advertencia que hay que aceptar manualmente. Es una medida temporal de laboratorio: no usa Apache, Cloudflare ni el dominio público. La publicación real debe usar HTTPS válido.

### Comprobaciones de aislamiento de la prueba actual

- Los puertos efímeros de los contenedores (`18100` y siguientes) están unidos solo a loopback; no responden desde la red local.
- El proxy del orquestador devuelve `401` para `/s/<sesión>/api/computer-use` sin la cookie de juego.
- El endpoint Computer Use exige un bearer token distinto del token de juego y se utiliza únicamente para pruebas automatizadas locales.

## Medición de optimización cloud (2026-11-28)

Metodología: Chrome/Puppeteer entró por el túnel temporal, activó modo juego (`pointerLock` y pantalla completa) y ejecutó fases de reposo, cámara, avance y strafe. Los FPS internos proceden de `[CLIENT_PROFILE]`; los FPS de stream proceden de `window.stream_stats`/Selkies. No se usan estimaciones.

### Antes de la reducción vegetal agresiva

Build `449b917f`/primera iteración cloud, en caliente:

- FPS internos: **7–8**.
- Draw calls: aproximadamente **3.000** por frame.
- Primitivas: aproximadamente **4,8 millones** por frame.
- El stream llegaba a 17–19 FPS parcialmente por composición/repetición, no porque la simulación visual fuese fluida.

### Impostores planos de árboles (`181c70d1`)

- FPS internos: **18–19** tras entrar en caliente.
- Draw calls: **~748–753**.
- Primitivas: **~1,88 millones**.
- `render_gpu_p95`: **~54 ms**.
- Stream durante las fases: 21,5–26,1 FPS medios según fase.
- Resultado visual: no aceptable como estado final; los árboles batched se veían como tarjetas planas.
- Memoria: llegó a **4,97/5 GiB**, con presión real de cgroup.

### Malla volumétrica simplificada + hierba gruesa (`df9c4127`)

Cambios medidos: árboles de fondo con geometría cónica simplificada en vez de tarjetas, hierba siempre en LOD grueso, altura analítica del terreno para vegetación decorativa cloud y límite del contenedor elevado a **6656 MiB** tras comprobar memoria disponible del host.

Resultado en caliente:

- FPS internos: **26–28** sostenidos en los últimos informes.
- `frame_p50`: **37,1–37,9 ms**; `p95`: **46,8–56,2 ms**.
- `render_cpu_p95`: **~24 ms**.
- `render_gpu_p95`: **~35,4 ms**.
- Draw calls: **~876–901**.
- Primitivas: **~1,04 millones**.
- Memoria del contenedor: **5,14/6,5 GiB (79%)** en partida.
- Stream navegador: **28,9–29,8 FPS medios** por fase.
- Pipeline medio: **19,5–24,9 ms**; codificación **5,0–7,0 ms**; decodificación **2,4–2,9 ms**.
- RTT por el túnel: **22,7–26,9 ms** medio según fase; 0 fotogramas perdidos en la ejecución anterior comparable.
- Bitrate medio: **2,2 Mbps** en reposo, **3,4 Mbps** al girar cámara y **6,7–7,7 Mbps** al desplazarse.

Conclusión: el objetivo de streaming 1280×720/30 está casi alcanzado en esta escena y el cuello principal sigue siendo el renderizado local, sobre todo vegetación/geometría. Selkies/VAAPI y la red no son el cuello primario. La calidad visual de los árboles simplificados es funcional pero todavía inferior a la versión de escritorio; se mantiene como compromiso de POC y no como sustituto definitivo de un LOD volumétrico más fiel.

### Problemas abiertos tras `df9c4127`

- La carga inicial siguió tardando **329 s** desde stream listo hasta `[CLIENT_PROFILE] enabled`; la fase “Plantando la hojarasca…” continúa siendo un cuello de botella incluso sin raycasts físicos en cloud.
- La memoria sigue alta por assets/texturas/GEM compartidos, aunque ya no golpea el límite.
- El bitrate en movimiento supera el objetivo de 5 Mbps pese a `target_mbps=5`; hay que distinguir picos/ráfagas del controlador de congestión antes de corregir encoder.
- Falta una versión visualmente mejor del LOD de árboles: idealmente malla detallada cerca y simplificada lejos, o LODs reales generados por superficie.

## Medición de dos sesiones simultáneas (2026-12-02)

Experimento con dos contenedores idénticos a producción (1600x900, calidad
nativa) entrando al mundo a la vez en el portátil .52 (Core Ultra 5 125U,
iGPU MTL compartida, 14 hilos, 15 GB RAM):

- gl_compatibility, misma vista pesada estática (aldea, ~7M primitivas):
  solo 26-28 fps / gpu p95 27 ms; con la segunda sesión activa 20-25 fps /
  gpu p95 53-66 ms. La contención de GPU es aditiva: es el único cuello de
  botella real (CPU load ~2,4 de 14 hilos; RAM 4,3-5,5 GB por contenedor;
  64 °C sostenidos, sin estrangulamiento térmico; la iGPU ya corre a su
  pico de 1850 MHz solicitados).
- **Vulkan Forward Mobile es la palanca decisiva sin pérdida de calidad**:
  la misma vista rinde a 27-30 fps CON la segunda sesión compitiendo, gpu
  p95 ~24 ms y render_cpu 7 ms frente a 17 ms con GL. Sin errores de
  shaders y captura de framebuffer visualmente idéntica. El lanzador usa
  `--rendering-driver vulkan --rendering-method mobile` (va antes del
  separador `--`); revertir es quitar esos dos flags.
- Ojo: en el experimento los modos un jugador simulan bots localmente
  (survivor_bot_manager hasta 25 ms de proceso); en producción el cliente
  se conecta al servidor .23 y ese coste no existe — los fps reales de
  producción serán iguales o mejores.
- cpuset 0-11 mantiene los hilos del juego fuera de los núcleos LP-E de
  2,1 GHz (cpu12-13). Activación del segundo slot: drop-in systemd con
  LD_CLOUD_MAX_SESSIONS=2, LD_CLOUD_CPUSET=0-11, LD_CLOUD_CPUS=3.0 mediante
  `bin/enable-two-sessions.sh` (requiere sudo en el portátil).

### Nitidez dentro del mundo

Con `canvas_items`, el área lógica del HUD puede ser 1280×720 aunque el
framebuffer mida 1920×1080; el perfil registra `ui_size`, `window_px` y
`scale_3d` por separado. El viewport del mundo cloud usa FXAA, sin reducir
la escala ni multisamplear toda la escena. La vista local no cambia.

Prueba aislada en la Intel MTL a 1600×900 con dos clientes, la misma aldea
de prueba y un giro de cámara (1,2 M de primitivas): FXAA mantuvo 30 fps en
ambos. Para probar la compresión por separado, se codificaron los mismos 60
fotogramas a 30 Hz con H.264 VAAPI; el SSIM de luminancia frente al original
pasó de 0,697 a 12 Mbps a 0,717 a 16 Mbps. No es una captura del navegador
ni una garantía de rendimiento para todas las zonas del mapa.

Para verificar Full HD hay que entrar en el mundo y contrastar tres puntos:
`window_px=(1920, 1080) scale_3d=1.00` en `[CLIENT_PROFILE]`, captura Selkies
1920×1080 en VAAPI y `videoWidth`/`videoHeight` del vídeo que decodifica
Chrome. Un canvas o un escritorio X11 de 1920×1080 también pueden contener
un juego de 1280×720 rodeado de negro. La resolución se negocia al cargar
Selkies y solo se reintenta mientras no coincida: pedir el mismo tamaño
repetidamente limpia el descodificador.

En el portátil, el giro de la aldea de prueba alcanzó 30 fps a 1080p. Una
partida local aislada en el bosque a esa misma resolución registró 22–28 fps
con otra sesión abierta en el menú. No mide dos jugadores en el bosque.

### Caché de hojarasca al entrar

Las sesiones cloud leen `forest-litter.cache` junto a `LastDay.x86_64` en
`/opt/lastday` (montaje de solo lectura). Son los mismos buffers de posición,
orientación, escala y color de las hojas; no hay personajes, inventarios,
árboles interactivos ni partidas guardadas. No se reserva una tercera sesión.
La versión del juego, la densidad y la disposición de terreno y árboles deben
coincidir. Si falta el archivo o falla su validación se genera como antes.

Preparar el archivo **antes** de publicar, con el editor Linux 4.7 contra el
cliente exportado, un render Vulkan real y un `HOME` temporal sin partidas.
Ejecutar en un entorno de pruebas sin red, con el directorio de la versión
nueva como directorio actual. La salida debe ser un archivo nuevo:

```sh
/opt/godot/godot --main-pack "$PWD/LastDay.x86_64" \
  --rendering-driver vulkan --rendering-method mobile --audio-driver Dummy \
  --script res://tools/debug/BakeCloudLitter.gd -- \
  --cloud-mode --client-visuals --cloud-detail=1 --cloud-visibility=1 \
  --cloud-vegetation-density=1 --cloud-render-scale=1 --cloud-lod-threshold=2 \
  --cloud-tree-lod-enter=180 --cloud-tree-lod-exit=260 \
  --bake-output="$PWD/forest-litter.cache"
```

Verificar `[LITTER_BAKE] ... result=OK`, el SHA-256 del archivo y, en otra
entrada, `[LITTER] cache hit`, `[GEN] litter` y `[GEN] entry_to_control`
(desde que empieza la carga del mundo hasta que admite movimiento). Publicar
el directorio completo con el ejecutable y el archivo juntos. La prueba
`CloudLitterCacheRegression.gd` usa un archivo temporal nuevo indicado en
`LD_CLOUD_LITTER_CACHE`; ejecutar con Vulkan y `-- --cloud-mode
--cloud-vegetation-density=1`.

### Cliente único en el portátil

`~/lastday-cloud/game/` es la única instalación persistente. No conservar clientes antiguos, ni en `game-retained-before-*` ni en directorios de QA. Montar la versión candidata en las pruebas en vez de copiar el ejecutable a cada prueba. Preparar y verificar el ejecutable, ambas rutas de la biblioteca y la caché en `~/lastday-cloud/game-next-<revision>/`. Con cero sesiones y sin cola, ejecutar `python3 ~/lastday-cloud/app/bin/activate_cloud_client.py <revision> <sha256-cliente> <sha256-biblioteca> <sha256-cache>`. El activador verifica hashes y montajes, intercambia los directorios de forma atómica y elimina inmediatamente la versión desplazada sin reiniciar la web. Si una sesión monta la versión anterior durante el intercambio, el activador registra la identidad de los archivos desplazados en `.displaced-<revision>`. El recolector periódico comprueba los montajes y los inodos antes de retirar esos archivos cuando se libera la sesión. Respeta las subidas nuevas que reutilicen la ruta. No usar los activadores antiguos guardados en informes de QA. Verificar `/api/status` tras la activación.

El activador también libera las cachés gráficas y de hojarasca de pruebas anteriores en `qa-tirones-lan`. Omite la revisión activa, los archivos recientes y las pruebas montadas. Conserva los informes, las partidas y los perfiles. Para actualizar la web, sustituir únicamente los archivos verificados y retirar el directorio temporal al terminar.

El recolector `prune_cloud_clients.py` se ejecuta cada dos minutos como respaldo del activador. Sin `--apply` muestra lo que retiraría. Solo considera archivos heredados en `game-retained-before-*` y versiones desplazadas identificadas por el activador.

```cron
*/2 * * * * /usr/bin/systemd-cat --identifier=lastday-cloud-client-retention /usr/bin/python3 "$HOME/lastday-cloud/app/bin/prune_cloud_clients.py" --apply
```
