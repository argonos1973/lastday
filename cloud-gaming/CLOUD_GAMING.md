# Last Day Cloud Gaming

Last Day ejecuta un cliente Linux normal por jugador y transmite su imagen al
navegador. No es una exportación WebAssembly. El orquestador controla las
plazas, no la simulación: el servidor dedicado sigue siendo la autoridad.

**Optimización de fluidez y latencia.** Ver la
[prueba de la mira del M4 por TURN](#mira-del-m4-por-turn), la
[segunda ronda privada](#vídeo-y-gpu-compartida), el
[informe de las fases 0 a 10](#informe-de-optimización-privada), los
[comandos de reproducción](bench/README.md) y el
[procedimiento de identidad](IDENTITY_PORTABLE.md). Las mediciones de
noviembre y principios de diciembre son históricas, no la referencia actual.

## Decisión tecnológica

Se selecciona **Selkies** sobre la imagen base `ghcr.io/selkies-project/selkies/base:main-ubuntu26.04`:

- Cliente HTML5 integrado; el jugador no instala nada.
- Captura X11/Wayland, audio PipeWire, teclado, ratón, micrófono y pantalla completa.
- WebRTC con ICE y alternativa WebSocket por TCP.
- Codificación H.264/H.265/VP8/VP9/AV1/JPEG, usando VA-API o NVENC cuando exista.
- Un cliente sin privilegios en cada contenedor.

Se mantiene Selkies: ya resuelve captura, señalización, entrada y adaptación
de bitrate. La ruta medida es X11 → DRI3 → VA-API. No se añade un segundo
codificador ni un traductor de protocolo para el navegador.

## Transporte y Cloudflare

La web y WebSocket públicos pasan por Cloudflare Tunnel. El vídeo y los
controles de WebRTC usan otro camino, elegido por ICE:

- **Dominio público:** no se anuncian candidatos de la LAN. Si el navegador
  comparte salida a Internet con el ASUS o no podemos distinguir las redes,
  se pide TURN al navegador. Entre redes públicas distintas se permite UDP
  directo por Internet para evitar un salto y tráfico facturable innecesarios.
- **URL HTTPS local:** permite a ICE elegir la ruta directa. El acceso
  por LAN es opcional; la portada no lo comprueba al abrirse ni al jugar.
- **WebSocket:** no usa ICE. Si no hay clave o falla la emisión de
  credenciales, la sesión arranca en este modo. También se puede cambiar
  a WebSocket en Selkies sin crear otra plaza.

La barra muestra la ruta que comunica Selkies, no la deduce del tiempo de
respuesta de la web. El enlace entre Godot en el ASUS y el mundo en el HP
sigue siendo independiente de estas rutas.

## Mira del M4 por TURN

Prueba privada del 21 de diciembre de 2026. **Selkies puede seguir enviando
30 imágenes por segundo mientras Godot permanece un segundo en la misma
imagen.** El cliente creaba la mira 3D, sus materiales y el pase MSAA al
apuntar. Ahora el jugador local la dibuja una vez durante la carga. Se
reutiliza al apuntar, se actualiza con el disparo o el cambio de tamaño y se
desactiva al soltar. El mundo y el HUD no se congelan para crear esa imagen.

| Cliente Linux | TURN | Primer clic | Otros 17, p50 / p95 | Peor cuadro de Godot | Cuadros >100 ms |
|---|---|---:|---:|---:|---:|
| `8b52931a`, referencia | UDP | 1.361,8 ms | 233,8 / 302,3 ms | 1.036,24 ms | 18 |
| `55b2d57f`, mira preparada | UDP | 119,7 ms | 114,0 / 146,1 ms | 47,65 ms | 0 |
| `ad1f5e7f`, también permite reapuntar tras la ráfaga | UDP | 158,2 ms | 132,4 / 164,9 ms | 44,62 ms | 0 |
| `ad1f5e7f`, repetición | TCP | 175,8 ms | 116,5 / 133,8 ms | 44,83 ms | 0 |
| `ad1f5e7f`, selección automática con servidor `8b52931a` | UDP | 153,2 ms | 133,7 / 184,0 ms | 48,06 ms | 0 |
| `ad1f5e7f`, repetición automática antes del giro sostenido | UDP | 162,7 ms | 132,1 / 151,5 ms | 48,23 ms | 0 |

[Medidas por ruta](bench/m4-ads-2026-12-21.csv). Una plaza en el ASUS,
Vulkan Mobile en Intel, H.264 1280×720 a 30 FPS, cachés propias de cada
ejecutable, mismo lugar y mediodía. Servidor desechable en loopback, sin
ataques de bots ni acceso al mundo del HP. Chrome 159 en el Mac, en la
misma red de acceso: se comprobó el par de vídeo `relay` de Cloudflare →
`srflx` y `relayProtocol`. En las dos últimas series el proxy eligió la política
según la IP de salida comprobada de ambos equipos, sin forzar ICE en Chrome.
La señalización iba por SSH. No simula una segunda conexión residencial,
una red móvil ni una partida larga con dos jugadores.

- Desde `mousedown` hasta el primer cuadro de vídeo con al menos 34 de 44
  puntos de la mira, usando `requestVideoFrameCallback` y el mayor entre
  la hora del callback y `expectedDisplayTime`. Tras soltar, exigir menos de
  19 puntos antes de repetir. No es una medición óptica. Con 17 repeticiones
  el p95 por rango superior coincide con el máximo. El tiempo de recepción
  a presentación es solo parte de la respuesta al clic.
- Godot: las tres ventanas completas de unos 10 s que abarcan las 18
  pulsaciones, antes de disparar. En `ad1f5e7f` por UDP la activación de
  la mira costó como máximo 0,30 ms de CPU y hasta el fin del dibujo,
  36,88 ms. Hubo un cuadro de 102,59 ms más tarde, fuera de esa serie.
  En un sondeo de 37 el par UDP seleccionado no marcaba `succeeded`;
  no cambió de identificador, transporte ni candidatos.
- No hubo pérdida, descarte ni congelaciones registradas por WebRTC al
  apuntar. Tampoco aumentaron los contadores de NACK, PLI ni cuadros clave.
  Sí hubo un intervalo de 166,7 ms entre callbacks con TURN/TCP.
  Los contadores de CRC y limitación térmica no aumentaron durante las
  series de puntería; sí fuera de ellas. No se atribuyen todos los tirones
  históricos a esta causa.
- En la repetición se comprobó una ráfaga de tres balas, soltar y volver a
  apuntar con un clic antes de terminar la animación, cambiar al francotirador
  y volver con el botón derecho pulsado. La misma partida conservó 27/30,
  personaje y posición al pasar a LAN y después a WebSocket. Las siete
  aperturas por ruta son **en caliente**; WebSocket pasó por SSH y se midió
  sobre el canvas, no sobre el túnel público. Se comprobó el inventario
  mirando los encabezados del HUD, no contando pulsaciones de Tab.
- En la primera serie automática, los 37 sondeos mantuvieron el mismo par TURN/UDP,
  con RTT mediano de 7 ms, 33.282 paquetes de vídeo y cero pérdidas. Godot
  registró 898 cuadros en los 29,98 s que abarcan las pulsaciones. En los
  100 s completos de juego dio 29,93 FPS y hubo dos cuadros de 102,8 y
  105,4 ms **después** de la serie, sin eventos de puntería. El relevo
  y la muerte del personaje de prueba no dejaron ninguna plaza ocupada.
- Tras repetir la serie, giro continuo de cámara por TURN/UDP en la misma
  partida durante 141,95 s: 4.265 cuadros presentados (30,05 FPS), 204.397
  paquetes recibidos, sin pérdidas, congelaciones ni nuevos NACK, PLI o
  cuadros clave. RTT p50/p95 de 7/15 ms en los 212 de 213 sondeos con par
  `succeeded`. Los 13 intervalos completos de Godot dentro del giro dieron
  3.900 cuadros en 130 s, máximo 46,48 ms. En el relevo posterior por LAN
  hubo 7 paquetes perdidos y 6 NACK, sin descarte ni congelación. En los
  230 s de juego Godot promedió 29,97 FPS, máximo 94,08 ms por cuadro.

### Comprobación del cliente instalado

Tras activar `ad1f5e7f` se verificaron los archivos montados de solo lectura,
la precarga Vulkan, el acierto de hojarasca y la biblioteca nativa en memoria.
Se usaron el lanzador instalado sin fijar la hora del día, una cuenta aislada
y un mundo temporal `8b52931a`. La portada y el botón LAN se probaron en el
dominio público; la señalización de prueba usó SSH y el vídeo, Cloudflare
TURN/UDP desde la misma conexión residencial.

- En dos series de 18 pulsaciones, la primera mira apareció en 135,6 y
  135,8 ms. Los otros 17 clics tuvieron medianas de 117,8 y 115,6 ms.
  Ningún cuadro de Godot superó 48 ms en las ventanas de puntería.
- Al girar la cámara durante 141,98 s se presentaron 4.261 cuadros
  (30,01 FPS), sin pérdidas en 204.715 paquetes de vídeo. Los 213 sondeos
  conservaron el mismo par ICE. No se registraron congelaciones.
- En la segunda prueba hubo un cuadro de 105,26 ms fuera de la serie.
  Tras pasar a LAN y cerrar el vídeo 13 s, se suspendió el dibujo. Al volver
  por TURN y después por WebSocket se mantuvieron el proceso, la posición
  y 27/30 balas. `test_reset_during_last_video_frame_only_releases_that_socket`
  reproduce el cierre de un navegador mientras el proxy envía el último cuadro
  y comprueba que la otra conexión sigue respondiendo.

## Acceso directo por LAN

En una medición anterior, el RTT contenedor→servidor de juego fue de 10,7 ms
por el túnel y 0,33 ms por LAN. No es la latencia de pulsación a imagen.
Hay dos caminos independientes para evitar el rodeo:

1. **Cliente→mundo.** El dedicado admite conexiones de la LAN en `.23`.
   `server_url` o `LD_CLOUD_SERVER_URL` inyecta `LD_SERVER_URL=ws://192.168.1.23:8081`
   en el contenedor. Godot admite también `--server-url`. Sin sustitución usa
   el WSS público. No cambia la identificación del servidor.
2. **Navegador→orquestador.** `lan_url` o `LD_CLOUD_LAN_URL` anuncia
   `https://192.168.1.52:8443`. Hay que verificar y confiar en el certificado
   local. Solo al pulsar **Comprobar acceso por LAN** se comprueba si responde
   la URL sin enviar credenciales. Si responde, aparece **Jugar por LAN**.
   Durante 30 s otra pestaña puede reutilizar la hora de esa comprobación,
   nunca el enlace del jugador. No se cambia de origen automáticamente.
   En el otro origen se inicia sesión con la misma cuenta; el enlace privado
   solo se usa para migrar una identidad antigua.

En ambos casos `state/local-config.json` **prevalece** sobre la variable
de entorno genérica de la unidad. Estas son rutas operativas, no las del
banco de pruebas: `--world` usa exclusivamente un mundo temporal en loopback.

El reinicio del orquestador no reconcilia sesiones vivas: los contenedores quedan huérfanos aunque sigan corriendo. Solo se reinicia con cero sesiones activas.

## Arquitectura

```text
navegador ←── vídeo y controles por WebRTC (directo o TURN) ──┐
   │ HTTPS + señalización o streaming WebSocket               │
   ▼
proxy/orquestador Last Day Cloud (ASUS)                      │
   │ Docker local                                           │
   ├── plaza A: Selkies + LastDay.x86_64 ────────────────────┘
   └── plaza B: Selkies + LastDay.x86_64 (otro navegador)
            │ WS por LAN o WSS público, una conexión por cliente
            ▼
servidor multijugador dedicado (HP): mundo, bots y guardado
```

Cada sesión recibe:

- su propio contenedor Docker;
- su propio `Xvfb`, PipeWire y pila Selkies;
- su propio `/home/ubuntu` aislado, reutilizado mientras vive la plaza;
- el primer puerto libre de un rango controlado;
- una ruta propia `SELKIES_SUBFOLDER=/s/<id>/`, multiplexada por el orquestador;
- límites de CPU, memoria y procesos;
- acceso de solo lectura al ejecutable común;
- acceso a `/dev/dri` cuando esté disponible.

PipeWire crea la salida estéreo `output` al arrancar cada contenedor, antes del primer navegador. El juego espera esa salida y Selkies captura `output.monitor`: conectar el vídeo no debe sustituir el dispositivo que Godot está usando. Si no hay salida tras la espera, el lanzador registra `starting without sound` y usa `Dummy` solo para ese arranque. Para verificar cambios de audio, prueba con una sesión fría: comprueba `wpctl inspect @DEFAULT_AUDIO_SINK@` antes y después de conectar el vídeo y exige `[GEN] entry_to_control` con `PulseAudio`, no solo que se muestre el menú.

**Reconectar vídeo** reabre la misma plaza. La pestaña recuerda en
`sessionStorage` su identificador y los ajustes de visualización, no la
credencial. Se necesitan la cuenta (`ldc_account`) y el control vigente
(`ldc_control`). Identificarse en otro navegador no desconecta al primero;
**Jugar** transfiere el control, cierra los canales anteriores y devuelve la
plaza viva, incluso en `creating`. Las pestañas comparten cookies: una
respuesta tardía ya superada se cancela sin emitir una cookie obsoleta.
En navegadores con `BroadcastChannel`, al retomar una plaza se comunica
solo su identificador a las demás pestañas del mismo origen. La anterior
desmonta el vídeo y vuelve a la portada sin finalizar la partida. La
autorización entre navegadores sigue en el servidor, no en ese mensaje.

La cadena persistente es cuenta → `player_id` → `client_id` → personaje del
servidor. Para migrar, registrarse primero en el navegador que ya reconoce
al superviviente, o usar allí el antiguo enlace firmado antes del registro.
Después se utiliza la misma cuenta en todos los dispositivos. No compartir
el enlace ni modificar `user://client_id.txt`. Conservar juntos y respaldar
de forma coherente `state/cookie-secret`, `state/players.json`,
`state/accounts.sqlite3` (copia SQLite consistente) y los guardados del
servidor antes de cualquier futura intervención autorizada.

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

### Recuperación del ASUS

Comprobar primero `systemctl status lastday-cloud-orchestrator.service
lastday-cloud-tunnel.service`. En este equipo las dos unidades son de
sistema y ejecutan como `sami`. No arrancar otro orquestador manual ni un
túnel temporal. El conector necesita la configuración de `~/.cloudflared`
para el túnel existente de `cloud.cronicasdesupervivencia.com` hacia
`http://127.0.0.1:8095`. No reutilizar la credencial del HP.

El código y las cachés se regeneran, pero no las identidades. Conservar
fuera del equipo una copia privada y consistente de `state/accounts.sqlite3`,
`state/players.json` y `state/cookie-secret`, junto con `state/local-config.json`,
`secrets/` y la configuración y credencial del túnel. No versionarlos ni
incluirlos en `web/` o en los ficheros de prueba. Timeshift puede excluir
todo `/home/sami`. Sin la clave de TURN, omitir `turn_key_file` para que el
cliente use WebSocket hasta que se recupere la credencial.


## Controles del navegador

La partida se abre en una modal sobre la portada. **Ocultar partida** desconecta el vídeo, pero no finaliza la sesión: **Retomar mi partida** vuelve a la misma plaza mientras no haya caducado. **Opciones → Finalizar sesión** sí libera la plaza. En escritorio, **Activar ratón para jugar** captura el movimiento relativo sin ampliar la pestaña. **Pantalla completa** es un control independiente del reproductor. `Tab` abre el inventario mostrando el cursor de Godot dentro del vídeo: la captura del navegador se conserva. Al cerrarlo con `Tab`, su botón o una acción del juego, la cámara vuelve a responder sin otra activación. `Esc` permite liberar el puntero del navegador. Selkies compone el cursor nativo durante la captura; el lanzador configura una flecha incluso cuando la imagen Linux no tiene un tema de cursores instalado.

En una pantalla táctil, también con un trackpad conectado, el reproductor usa el espacio disponible sin exigir pantalla completa. Los mandos se sitúan a los lados en pantallas panorámicas y debajo del vídeo en vertical y en tablets 4:3. La imagen conserva su proporción y no se limita al ancho nativo dividido por la densidad de píxeles. **Controles táctiles** permite mostrar u ocultar el panel. La pantalla completa incluye los controles; el iframe no puede ampliarse por separado y taparlos. Si el navegador no admite pantalla completa, **Ampliar vista** oculta la barra inferior y deja más sitio al vídeo en horizontal. Vuelve a **Vista normal** para reconectar o desactivar los mandos.

- **Mover** permite diagonales. Activa **Correr** para enviar `Shift` solo al avanzar. Se respeta el agotamiento del juego y el doble toque de PC. Desliza en **Cámara** para girar; puedes deslizar también sobre **Apuntar** o **Atacar** sin soltar el botón. **Usar** mantiene F mientras dura la pulsación; **Recoger** envía C. Apuntar equivale al botón derecho: si el juego muestra una acción contextual, esta tiene prioridad.
- **Inventario** envía Tab. Sobre el vídeo, toca para hacer clic, toca dos veces para activar, arrastra desde el objeto para moverlo, mantén 480 ms sin arrastrar para el menú contextual o desliza dos dedos para desplazar una columna. El primer contacto se reserva hasta distinguir el gesto, sin enviar un clic izquierdo antes del derecho. La web no deduce el estado del inventario contando pulsaciones de Tab.
- En **A pie**, toca **Obra [Q]** junto a Inventario para abrir o cerrar el cuaderno. `Q` también funciona con `Mayús` pulsada. Detrás del coche parado abre la carga de obra. Durante la colocación, `Q/E` eligen el vano y `K` cancela la vista previa o el trabajo. Al volante, la flecha azul indica la próxima caja y `Q` sigue bajando de marcha en manual.
- A menos de 8 m del suministro, detente de pie y toca **Obra [Q] → Recoger caja** (`Q` y después `Intro`). Si aparece «Recoger caja de obra» en el centro, también puedes pulsar **Usar** o **Recoger**. Pasados 4 s, la caja está a tus pies. Con las manos libres, **Usar** engancha o suelta el trineo.
- Para salir de la partida, pulsa el punto (`.`). Durante los 5 s de cuenta atrás, pulsa `K` u otro punto para cancelar sin perder el ratón. `Esc` también cancela, aunque el navegador puede liberar el puntero. La salida del juego no equivale a **Finalizar sesión** en la web.
- **Más** permite ajustar la sensibilidad, seleccionar manualmente **A pie**, **Coche / camper**, **Barco** o **Helicóptero** y acceder a fabricación, comida, equipo, descanso, chat, confirmación y cancelación. En el helicóptero el mando avanza y gira; los botones laterales desplazan, y Subir/Bajar controlan la altura. En el barco los comandos dependen del modelo y del puesto a bordo. Cambiar de panel no embarca ni desembarca al personaje.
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

Al admitir una sesión WebRTC, el ASUS consulta `cdn-cgi/trace` de Cloudflare
sin credenciales y fuera del bucle de vídeo. En cada conexión se compara
esa salida con la del visitante (`CF-Connecting-IP` solo desde el túnel
local). Si coinciden la IPv4 o el prefijo IPv6 /64, faltan datos o las
familias difieren, el proxy entrega `iceTransportPolicy: "relay"` en
`/s/<id>/api/turn`. No se cambia `turn_switch` ni se guarda la política en
el navegador. El HTML y esta configuración no se reutilizan mediante 304.

En la señalización pública se filtran los candidatos no públicos de la
oferta, la respuesta y los mensajes ICE posteriores, incluidas direcciones
relacionadas. Se conserva la dirección pública STUN de Selkies: basta el
relé del navegador, incluso si al reconectar el ASUS no obtiene otro.
Solo se omite el filtro en HTTPS directo con host, puerto y origen de
`lan_url`; ni loopback ni `X-Forwarded-Proto` bastan. Al actualizar Selkies,
comprobar el par elegido al pasar de Cloud a LAN y volver. Si el local es
`relay`, un remoto `srflx` **no** significa UDP directo: `relayProtocol`
distingue TURN/UDP de TURN/TCP. Si se cambia a WebSocket, un intento tardío
de WebRTC recibe el 503 de Selkies sin interrumpir el vídeo activo.

### Elección entre AV1 y H.264

Al crear una partida, la web consulta `MediaCapabilities.decodingInfo` para
**WebRTC** con el tamaño, FPS y caudal del perfil. Si H.264 se anuncia como
compatible, fluido y eficiente y AV1 como no compatible o no eficiente,
propone `h264enc,av1enc`. No cambia el codificador de una partida retomada.
Si ambos son eficientes, faltan datos, la consulta falla o tarda más de
250 ms, se conserva `av1enc,h264enc`. La eficiencia declarada no demuestra
que el decodificador usado sea de hardware.

La lista es una preferencia, no un bloqueo. En la imagen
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
`prefer_h264` recoge la petición inicial de la web, no el códec resultante.
`webrtc_power_efficient_decoder` solo aparece cuando el informe del receptor
de vídeo incluye un valor booleano de `powerEfficientDecoder`.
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

**Automático · Fluidez** elige `bajo` si la última consulta de la portada
ya muestra otra plaza ocupada o si el vídeo de la modal ocupa hasta 1280
píxeles físicos de ancho (incluye DPR, relación 16:9 y espacio del mando).
En otro caso elige `medio`. El ahorro de datos o una red 2G tienen prioridad
y seleccionan `lento`. Dos altas simultáneas pueden ver ambas plazas libres.
Por eso la web consulta también `shared_gpu` en **su propia sesión**. Cuando
dos partidas dibujan, ambas en Automático tienen un techo de 720p, incluso
si la primera empezó a 900p. No cambia el perfil contratado ni aumenta el
techo de una sesión que empezó a 480p o 720p. Al dejar de compartir se exige
un minuto estable antes de volver a subir. Una elección manual se respeta.

El lanzador pasa a Godot la resolución del perfil (`DISPLAY_SIZEW/H`) al crear
la ventana: maximizar X11 por sí solo no garantiza que la partida ocupe todo
el fotograma. El reproductor usa la resolución efectiva de la sesión. En
ventana y en pantalla completa no amplía los píxeles físicos salvo que el
jugador active **Ampliar imagen**. Esta opción solo cambia el tamaño en la
pantalla; no cambia el vídeo ni reinicia el juego.

Si el vídeo se queda atrás, en **Opciones → Resolución de vídeo** se puede
bajar a 720p o 480p sin reconectar. La resolución elegida queda fija hasta
volver a **Automático** o elegir otra, limitada al perfil de arranque. Se
conserva al retomar la partida en esa pestaña sin modificar la preferencia
de la portada, el límite de FPS ni el rango de bitrate de la plaza.

Tanto en **Automático** como en manual, si WebRTC ofrece marcas de tiempo
por fotograma, el indicador *vídeo* estima los milisegundos entre la recepción
del último paquete y la presentación prevista en el navegador. El indicador
*web* mide la consulta HTTP de la sesión. La latencia de pulsación a imagen
se mide aparte.

Cada segundo se toma la mediana de al menos cinco fotogramas válidos.
Si faltan sus marcas de recepción, se consulta la espera reciente del
vídeo en el búfer de WebRTC de Selkies (`jitter_buffer_ms`), no la latencia
agregada que también incluye audio y red. Tres intervalos seguidos de
600 ms o más en la resolución actual permiten bajar un escalón
(1080→900→720→480) con un mínimo de 4 s entre cambios. Esto evita
esperar 15 s cuando el navegador aún da buenos FPS pero muestra vídeo atrasado.
El ajuste ordinario exige 9 s de mala conexión, FPS bajos o retraso
de 180 ms o más y al menos 15 s entre cambios. Para recuperar calidad se
exigen 60 intervalos buenos con una espera de 100 ms o menos, sin superar
la resolución inicial. Si se conoce el tiempo de decodificación, se estima
el coste del próximo tamaño en proporción a los píxeles y se reserva un 25 %
del tiempo por fotograma. Ocultar la pestaña o reconectar reinicia el muestreo.
WebSocket y los navegadores sin estas métricas conservan el ajuste por FPS y
estado de la conexión. Selkies sigue ajustando el bitrate por su cuenta.

Si la resolución es manual o ya se alcanzó el mínimo, un retraso sostenido
activa primero `START_VIDEO`: pide una imagen clave sin parar audio ni
mandos. Solo si otro tramo de vídeo sigue atrasado se vuelve a conectar
el reproductor de la **misma** plaza. Esta segunda vía puede interrumpir
brevemente el flujo y requerir volver a capturar el ratón. No crea otro
proceso de juego ni cambia la resolución. No se vuelve a conectar de forma
automática hasta acumular 60 intervalos consecutivos de vídeo actual
con retraso de 100 ms o menos. Las vistas compartidas de solo lectura y
las pantallas secundarias no controlan la resolución ni la recuperación.

La API sin perfil conserva `bajo`. Dos sesiones `alto` suman un objetivo
nominal de hasta 40 Mbps, no un límite del tráfico real: hay ráfagas, audio
y transporte. Se mantienen dos plazas, Vulkan Mobile y FXAA.

Con `share_gpu` / `LD_CLOUD_SHARE_GPU` activo (por defecto en esta rama),
el orquestador señala a cada cliente que dibuja mediante `.cloud-gpu-shared`
en su directorio privado. Dos pestañas de una misma partida no cuentan como
dos juegos. En modo Cloud, Godot limita **solo el dibujo 3D** al 85 % por eje
y actualiza los reflejos del cielo por partes a 64 px. No cambia el tamaño
de la ventana, los textos, el inventario, la simulación ni la distancia de
dibujo. El otro jugador recupera los valores originales al cerrar la plaza o
al quedar esta en reposo tras la espera de desconexión (10 s de serie).
`share_gpu: false` desactiva este ajuste y el techo dinámico de la web,
no la elección inicial de la portada. Es independiente de `LD_CLOUD_RENDER_IDLE_SECONDS`.

Prueba en la Intel del `.52` con el cliente `fec54594`, **dos clientes y dos codificadores H.264**: misma aldea, giro de 150 fotogramas y límite de 30 FPS. El peor p95 de GPU entre ambas plazas fue **36,2 ms a 1080p**, **18,2 ms a 900p** y **14,8 ms a 720p** (dos pasadas a 1080p y 720p, una a 900p). En esa escena los dos clientes dieron 30 FPS a 720p y 900p; no es una medición del bosque ni de la latencia desde la tablet.

## Seguridad aplicada

- Un contenedor por jugador, ejecutado por el usuario sin privilegios de la imagen.
- `--security-opt no-new-privileges`, `--cap-drop ALL`, límites de memoria/CPU/PIDs.
- Binario montado solo lectura; configuración mutable aislada por sesión.
- HTTP de cada contenedor solo en loopback; el mux UDP de ICE, si procede, solo en la IPv4 privada anunciada.
- El orquestador emite tokens opacos de sesión y administra el acceso.
- Contraseña de administración en archivo `0600`, nunca en el repositorio.
- Límite configurable y cola de espera; sesiones inactivas expiran.
- Cada sesión se puede destruir individualmente junto con su volumen si expira.

## Vídeo y GPU compartida

**Segunda ronda privada, 20 de diciembre de 2026.** En el ASUS con dos
partidas conviene mantener **720p30** por plaza. Reducir el coste de los
reflejos y del dibujo 3D mejoró la respuesta habitual y la estabilidad de
los FPS, **no** los peores picos de entrada. Ni los menús ni el inventario
se dibujan a escala reducida. No se cambió el mundo del servidor.

[Procedimiento](bench/README.md#vídeo-y-gpu-compartida) ·
[CSV de las 11 series por plaza](bench/routes-gpu-2026-12-20.csv).
Las siete pruebas de cámara completaron **952** ciclos de tecla, liberación
y respuesta visible. Chrome 159.0.8154.110, X11, VA-API y WebRTC directo en
LAN (`host/udp/host`). Se excluyó una toma sin ruta ICE verificable.
Los tiempos de tecla a imagen [se miden en el navegador](#fase-8-qué-se-midió),
no en el panel físico ni mediante el RTT de señalización.

### Una plaza y vídeo atrasado

- En dos giros de 35 s a 900p30 con el cliente `411d6a81` y la misma caché,
  Chrome usó software para AV1 y hardware para H.264. La decodificación pasó
  de **12,20 a 1,84 ms** por cuadro y la respuesta p95 de **105,4 a 89,4 ms**.
  Ambos dieron 30 FPS. No extrapolar la ventaja a equipos que aceleran AV1.
- En tres mundos temporales a 720p manual, la mediana del retraso provocado
  llegó a 1080–1086 ms y volvió a **10–17 ms en 5,73–6,64 s**. En el último
  se solicitó una imagen nueva a los 2,57 s, se confirmó otro cuadro clave
  y la recuperación completa necesitó sustituir el receptor. Se mantuvieron
  la resolución, el cliente y la partida. No son tiempos de entrada al juego.
- Un ZIP de QA con CRC válido tenía **135 264 bytes de relleno** después de
  los datos Vulkan. Con el mismo cliente y ZIP, al ajustar solo la copia
  privada a la longitud de la cabecera, Godot leyó unos 60 MiB en vez de
  cero. `entry_to_control` pasó de 199,28 a 110,51 s en ese par. La caché
  en uso en producción no tenía ese relleno. No es una mejora general de
  89 s ni una razón para reutilizar el ZIP de otro cliente.

`render_cache_hit` confirma que se preparó la copia privada, no que el
motor la haya aceptado. El orquestador comprueba la clave del ejecutable,
imagen y dispositivo, el CRC del ZIP y el tamaño declarado de los datos
Vulkan. Rechaza una copia truncada. Godot conserva la validación del
contenido y del UUID del controlador. No se reescribe el ZIP de origen.

### Dos partidas a 720p30

Cuatro giros de 60 s, en orden normal e inverso, con el mismo `d07e9b9c`,
caché, escena, VSync del menú, H.264, 3 CPU por plaza y caudal adaptativo
de 1,5–12 Mbps. Dos procesos de Chrome en **un solo Mac**. La referencia
también usa la GPU integrada, pero sin recortar el dibujo 3D. Cada celda
con dos valores muestra las plazas 1 y 2.

| Giro | FPS de Godot | Cuadro p95 (ms) | GPU p95 (ms) | Tecla p95 (ms) | Máximo de tecla (ms) |
|---|---:|---:|---:|---:|---:|
| Sin ajuste | 27,82 / 27,34 | 44,24 / 45,59 | 37,71 / 38,24 | 140,3 / 141,1 | 158,5 / 157,7 |
| Compartido | 29,33 / 29,30 | 41,02 / 41,68 | 36,92 / 37,41 | 123,9 / 139,8 | 189,9 / 188,6 |
| Compartido, repetición | 29,65 / 29,60 | 39,87 / 39,73 | 34,32 / 34,53 | 124,8 / 138,3 | 158,1 / 155,4 |
| Sin ajuste, repetición | 28,07 / 28,01 | 42,78 / 43,16 | 35,86 / 35,97 | 139,7 / 139,6 | 158,0 / 157,1 |

| Conjunto de las dos pasadas por modo | Sin ajuste | Compartido |
|---|---:|---:|
| FPS medios del juego por plaza | 27,81 | 29,47 |
| Intervalos de ~1 s por debajo de 28 FPS | 123 de 234 | 27 de 234 |
| Tecla → imagen p50 / p95 / p99 (ms) | 106,4 / 140,1 / 157,1 | 90,7 / 138,2 / 173,2 |
| Pulsaciones por encima de 150 ms | 5 de 392 | 9 de 400 |

Los percentiles conjuntos salen de las pulsaciones individuales, no de
promediar percentiles. Los dos máximos de casi 190 ms ocurrieron en la
pulsación 76 del primer giro compartido. No se repitieron en el segundo.
No hay datos suficientes para atribuirlos al render, al enlace o al Mac.
Durante los giros no se registraron pérdidas, congelaciones ni descartes
de Chrome o del regulador de envío de Selkies. Los ~30 FPS presentados por
Chrome pueden incluir repeticiones. La GPU aún supera los 33,3 ms en p95.

La **carga simultánea** alcanzó 101 °C en ambos modos, con aumento del
contador térmico del procesador y pausas de vídeo. El primer par tardó
87–88 s sin ajuste y 93–94 s compartiendo; en orden inverso, 85–86 s
compartiendo y 97 s sin ajuste. No hay una ventaja de carga consistente.
Durante los giros los máximos fueron 75–85 °C, sin nuevos eventos térmicos
ni limitación por cuota de CPU. El contador CRC del ASUS se mantuvo en
39 039 durante la comparación; no descarta fallos intermitentes de cableado.

### Relevo y muerte en un mundo temporal

| Prueba con el cliente de lanzamiento `d07e9b9c` | WebRTC | WebSocket |
|---|---:|---:|
| Jugar en la web / en Godot → control (s) | 96,75 / 78,91 | 94,56 / 76,74 |
| Relevo → primer HUD / captura / inventario visible (ms) | 736 / 819 / 1177 | 410 / 1230 / 1625 |
| FPS de juego en las ventanas del recorrido | 27,12 (6) | 24,32 (3) |
| Carrera en el servidor / deriva al volver (m) | 10,27 / 0,00 | 8,62 / 0,00 |
| Mismo proceso, identidad, cuerpo y equipo en reposo y al volver | Sí | Sí |
| Muerte `player_died`, plaza libre y vuelta a portada | Sí | Sí |

Se comprobó el inventario por sus tres encabezados incluso de noche y se
conservó la captura del ratón al cerrarlo. El único cambio de equipo fue
un ciclo normal de desgaste de las tres prendas en WebRTC (0,45 por prenda).
Sin espectador, el motor de render de Godot pasó del 62,0 al 1,9 % en
WebRTC y del 72,2 al 2,5 % en WebSocket. La simulación y la plaza siguieron
activas. El recorrido incluye el arranque
de un dedicado temporal y controles reales; solo WebRTC provocó retraso y
WebSocket pasó por SSH. No es una comparación de velocidad entre protocolos.
El último receptor WebRTC archivó una pausa de 648 ms y el puente dos
descartes, fuera de los giros. Persisten los dos avisos `tree_exited` al
entrar, reproducidos también en Godot 4.7 Linux sin LASTDAY ni Selkies.

Pasaron las 60 pruebas de Linux, la portada en Chrome, los controles en
ambos transportes y las pruebas gráficas de ratón y reposo con y sin Cloud.
Para aislar el dibujo en el Mac se desactivó la entrada de micrófono en el
perfil temporal tras un fallo de CoreAudio ya observado en la referencia.
También se comprobó la persistencia del Aurora, los pasajeros en los tres
helicópteros, los guardados y las cuevas con navegación nativa y alternativa,
anfitrión y dedicado por ENet y WebSocket. Quedan por medir dos receptores
físicos independientes, TURN desde Internet y sesiones prolongadas.

## Informe de optimización privada

**20 de diciembre de 2026 · `perf/cloud-fluidez-latencia` · pruebas privadas.**
El informe describe las mediciones previas a la publicación. Durante las
pruebas no se reinició el mundo, no se modificaron las cuentas reales ni
se cambió el formato de guardado.
Las muertes y las desconexiones de prueba pertenecen a mundos temporales.

### Decisión

| Uso | Recomendación para el ASUS medido | Motivo |
|---|---|---|
| Una persona, prioridad a la respuesta | Probar `fluido45` (720p45) en LAN | 45,0 FPS de juego y 74,4 ms de pulsación a imagen p95 en 150 s de giro. No son 45 constantes en el mundo. |
| Una persona, más detalle en pantalla | `medio` (900p30) o Automático | 30,0 FPS y 105,4 ms p95; 1080p30 funciona en la ruta, pero sube a 122,9 ms. |
| Dos personas | `bajo` (720p30) por plaza; mantener el máximo de dos | Unos 27–28 FPS de juego **por plaza**. No hay margen demostrado para dos a 45 ni para tres jugadores. |
| Sin espectador | Suspender el dibujo tras 10 s, no la simulación | En la cámara de prueba, el uso de render de Godot pasó del 46,8 % al 3,7 %. |
| Arranque | Hojarasca compatible y caché Vulkan privada por versión | La entrada de la escena 900p bajó de 165,3 a 77,1 s. Sin el ZIP, la rama tardó 164,0 s. |

**Aceptación parcial.** La carga y la respuesta con una plaza mejoran.
La prueba de dos plazas no demuestra que el p95 nunca crezca; además,
hay picos térmicos al cargar y pausas puntuales en el receptor. No se
activan por defecto los perfiles experimentales ni se cambia la cuota de
CPU. Chrome Remote Desktop es una referencia de experiencia, no un rival
medido aquí. No se ha demostrado equivalencia con el juego local.

[Comandos exactos, requisitos y aislamiento](bench/README.md) ·
[CSV con las 40 series de cámara](bench/routes-2026-12-20.csv).
Los JSON originales del ensayo están fuera de Git, en
`build/tmp/cloud-optim/{baseline,results}`. Cada fila identifica la toma
y la plaza. Un hueco significa **no medido**, no cero.

### Fase 0. Punto de partida

La revisión solicitada `8c04cc6f` precedía en cinco commits a
`perf/montana-personajes-pausas` (`1407a2cc` al empezar). Entre ambas
entraron, entre otros, las cuevas, las bases aéreas y los cambios de Aurora;
no había diferencias en `cloud-gaming/`. Se tomó como referencia el
cliente real `1407a2cc`, no una versión sin esos contenidos. Ya existían
Vulkan Mobile, FXAA, mipmaps, precalentamiento del escenario, hojarasca,
control de congestión, calidad automática, cuentas, TURN y dos plazas.
No se atribuyen a esta rama ni se sustituyen por una reducción de calidad.

| Componente | Comprobación |
|---|---|
| Dedicado habitual | HP ProDesk 600 G1 SFF, i5-4590, 16 GB nominales, Linux 6.8.0-106, servicio activo. Se comprobó en lectura; no hospedó las partidas de QA. |
| Cloud | ASUS ExpertBook B3604CMA, Core Ultra 5 125U, 12 núcleos / 14 hilos, 15 655 788 KiB visibles, Mint 22.2, Linux 7.0.0-43, Docker 29.1.3. |
| Planificación | 0–3: 2 P con SMT; 4–11: 8 E; 12–13: 2 LP-E. `intel_pstate` activo, EPP `balance_performance`. Configuración leída: 3 CPU y 6656 MiB por plaza, afinidad 0–11, dos plazas, LAN y TURN configurados, sin ZIP Vulkan configurado. |
| Imagen local | `ghcr.io/selkies-project/selkies/base@sha256:8e61ea0d0a43c38ce6426d1d54a2d75f8a517f4c5a084d931390ed2b116714fe`. Selkies, pixelflux y pcmflux se identifican como `0.0.0-dev.0`; importa el digest, no solo la etiqueta mutable. |
| Ruta gráfica | Ubuntu 26.04.1 en el contenedor, Mesa 26.0.8, Intel iHD 26.1.2, Godot 4.7, Vulkan 1.4.335 Forward Mobile en Intel MTL, `LastDayNav` activo. X11/DRI3, tres buffers GPU, VA-API en el mismo dispositivo. |
| Receptor | Chrome en Mac; las tomas finales registran `159.0.8154.110`. AV1 por software en este receptor, H.264 por hardware. Dos plazas usan dos Chrome sobre el **mismo** Mac. |

Selkies confirma captura sin copia por la CPU y codificación en la misma
superficie. X11 sí hace un *blit* en GPU; no es prueba de coste cero ni de
una ruta Wayland. No hubo indicios para reemplazar Selkies. La conexión
al dedicado, la señalización HTTP y el par ICE del vídeo se midieron o
identificaron por separado.

### Fases 1 a 7. Cambios y causas

| Fase y commits locales | Problema, intervención y archivos principales |
|---|---|
| 1 · `c4e1567a`, `d0a07ef7`, `78fd5aef`, `33f2afdd` | `scripts/ClientFrameProfiler.gd` ordena cada serie una vez en `_print_report`, añade cuadros, tiempo y límite y excluye el dibujo suspendido. `orchestrator/session_performance.py`: `gameplay`, `summarize_video`, `webrtc_summary` y `archive` separan tasas, colas y ruta del vídeo. Antes podía aparecer el RTT de audio. `create_container` permite vaciar el registro de la versión de lanzamiento antes de leerlo en el cierre, solo con perfil habilitado y sin reemplazar preferencias de audio. |
| 2 · `63736f67` | El límite anunciado no llegaba al cliente. `PROFILES`, `public_session`, `create_container`, `config/session/launch-lastday.sh`, `scripts/Inicio.gd::_ready`, `web/index.html` y `app.js::openPlayer` propagan resolución y FPS de la plaza. 45/60 a 720p son opcionales. |
| 3 · `3bbc7422` | A 30 FPS, reiniciar el acumulador cada dos fotogramas daba 15 en vez de 20 actualizaciones/s. `Main._player_sync_due` conserva el resto sin ráfagas tras una pausa. `_update_remote_players` y `PlayerController.puppet_move` interpolan posición y giro por cuadro; equipo, acciones y poses se actualizan a 20 Hz. No se cambia el protocolo ni se adelanta la autoridad. |
| 4 · `98d00d61`, `a84f8e83`, `5249f83f` | `tablet.js::installWindowedMouseCapture` sustituye el controlador anterior tras reconectar; `game-controls.js` comparte el puente. `app.js::probeLan`, `streamReading` y `adaptResolution` comprueban la LAN desde la primera respuesta, leen el transporte real y usan los FPS de la plaza. Una opción única de codificador bloqueaba AV1 aunque Chrome contestara H.264: `create_container` ofrece ambos salvo que el operador fije uno. |
| 5 · `7f57f80b`, `7c204dc4` | `Main._process` evita el censo periódico completo; `_gen_elapsed`, `_create_map` y `_ready` separan los tiempos de entrada. `orchestrator/render_cache.py` prepara y valida shaders y pipelines de una ejecución sin partidas. Se conserva el calentamiento real de combate, vista y agua. |
| 6 · ensayos de afinidad y cuota | Comparación de 2/3/4 CPU, núcleos P/E, memoria, frecuencias y límites de cgroup. No se cambian el gobernador, los límites de producción ni la afinidad. |
| 7 · `b4ec34f6`, `49c2b4a5` | `cloud_orchestrator.py::proxy_ws`, `update_render_idle` y `reap_inactive_sessions` distinguen señalización silenciosa de desconexión. `GameSession._update_stream_rendering` suspende el bucle y la vista raíz, no las físicas ni la red. Una descarga de recursos Vulkan aún dibujaba sin presentar al suspender solo el bucle. |
| 7 y 9 · `69fd6056`, `6de2267b`, `52da8786` | `api_status`, `api_create`, `play_response` y `app.js` evitan turnos duplicados, reintentos obsoletos y cookies tardías en `creating`. El relevo entre pestañas ya activas desmonta el reproductor anterior. La cola no es una reserva FIFO. |
| 8 y 9 · `e5e48d7e`, `8e52cea6`, `a4c4af30` | `bench/` ejecuta cámara, relevo y verificación desde el servidor. `BotBoatRegression` selecciona correctamente Aurora también con `--cruiser` solo. `SailboatRegression` compara inventario al restaurar. Se corrigieron las pruebas, no la IA naval. |

Las rutas de infraestructura son relativas a `cloud-gaming/`. Los demás
cambios de regresión están en `cloud-gaming/test/` y `tools/debug/`.
El último cambio de código del juego medido es `49c2b4a5`; los cambios
posteriores afectan a la infraestructura, pruebas y documentación. La
última corrección de pestañas se comprobó en Chrome con vídeo simulado;
las medidas de GPU y del mundo preceden a ese ajuste de la portada.

### Fase 8. Qué se midió

- **Cámara:** editor Linux con el paquete exportado y la escena real,
  mediodía, misma semilla, giro `client_turn` en la aldea, sin guardados
  ni IA de servidor. Escala, detalle, visibilidad y vegetación 1, umbral
  LOD 2, árboles 180/260 m. El guion desactiva VSync salvo en las pruebas
  `--session-vsync`. No es un recorrido completo del mapa.
- **Latencia:** en Chrome, de `keydown` de Q hasta que el vídeo devuelve
  el color alternado por Godot, con `requestVideoFrameCallback` y el mayor
  de la hora de observación y la presentación prevista. Se cotejan las
  pulsaciones y liberaciones reales de Godot. Es una aproximación hasta
  la presentación, no mide el interruptor físico ni el panel. No es el
  RTT de la web ni el de ICE, ni la confirmación de una acción del servidor.
- **Contadores:** Godot usa los tiempos de cuadro; Chrome, diferencias
  de `getStats()` y `presentedFrames` en una ventana algo más corta. Los
  FPS presentados pueden incluir repeticiones. El mínimo es el menor
  intervalo completo de aproximadamente 1 s. Codificación y pipeline son
  medianas de Selkies. La resta por muestra estima captura y preparación;
  no se aisló el coste del *blit*. Decodificación y búfer son diferencias
  de tiempo acumulado divididas por sus respectivos cuadros. No sumar
  tiempos solapados como si fueran la latencia de una tecla.
- **Muestra:** 33 ejecuciones completas, 40 series por plaza y **3987**
  pulsaciones, liberaciones y respuestas concordantes. Todas las rutas
  de cámara midieron `host/udp/host` con DRI3 y VA-API. Cero paquetes
  perdidos y cero cuadros descartados **por Chrome durante el giro**;
  sí hubo tres congelaciones, explicadas más adelante. No se incluyen
  intentos interrumpidos por jugadores, ensayos fallidos ni la carga en
  esa cifra. Los cambios de controlador y las pruebas de mundo son aparte.

#### Una plaza: 900p30

`baseline/900-30` frente a `results/auto-900-30`, 60 s de giro, 101
pulsaciones en cada una, AV1, 3 CPU. Antes: sin ZIP; después: ZIP completo.
Las dos tuvieron acierto de hojarasca. La columna de cambio es después
menos antes; no representa significación estadística.

| Métrica | Antes | Después | Cambio |
|---|---:|---:|---:|
| FPS juego / mínimo 1 s | 30,01 / n.d. | 30,01 / 29,87 | estable / n.d. |
| FPS presentados | 30,10 | 30,00 | −0,10 |
| Cuadro p50 / p95 / p99 (ms) | 33,39 / 36,01 / 37,04 | 33,32 / 36,12 / 37,19 | −0,07 / +0,11 / +0,15 |
| Cuadro máximo (ms) / cuadros >50 ms | 39,10 / 0 | 39,04 / 0 | −0,06 / 0 |
| CPU de render p95 / GPU de juego p95 (ms) | 6,74 / 15,91 | 6,62 / 15,82 | −0,12 / −0,09 |
| CPU total de plaza / solo Godot (núcleos medios) | 1,00 / n.d. | 1,00 / 0,80 | estable / n.d. |
| Motores DRM de render Godot / vídeo Selkies | n.d. | 48,1 % / 3,1 % | n.d. |
| Captura y preparación estimadas / codificación (ms) | 0,94 / 3,53 | 0,94 / 3,52 | 0 / −0,01 |
| Pipeline / envío Selkies (ms) | 4,47 / 7,49 | 4,47 / 7,54 | 0 / +0,05 |
| Decodificación / jitter buffer (ms) | 12,32 / 6,85 | 11,76 / 6,73 | −0,56 / −0,12 |
| RTT de vídeo p50 / p95; jitter p95 (ms) | 1 / 6; 6 | 1 / 4; 6 | 0 / −2; 0 |
| Pulsación a imagen p50 / p95 / máx. (ms) | 90,3 / 107,4 / 115,7 | 89,5 / 105,4 / 125,3 | −0,8 / −2,0 / +9,6 |
| Paquetes perdidos / cuadros descartados / congelaciones en giro | 0 / 0 / 0 | 0 / 0 / 0 | 0 |
| Congelaciones previas al giro / duración total | 29 / 35,20 s | 21 / 19,67 s | −8 / −15,53 s |
| Pico de RAM cgroup / memoria de vídeo Godot (MiB) | 5916 / 2043 | 5297 / 2007 | −619 / −36 |
| Temperatura máxima CPU, carga / giro (°C) | 85 / 67 | 88 / 69 | +3 / +2 |
| Vídeo recibido (Mbps) | 17,57 | 17,48 | −0,09 |
| Entrada al control de la escena (s) | 165,27 | 77,15 | −88,12 (−53,3 %) |

El p95 mejora poco a igual perfil y el máximo empeora. **El gran ahorro
es de arranque**. Aislamiento con el mismo cliente `49c2b4a5`: sin ZIP
163,97 s, solo shaders 150,70–153,52 s, solo pipelines 87,29 s,
ambos 77,15 s. Jugador/HUD pasó de 57,46 a 2,09 s, ciudad de 11,33 a
3,11 s y preparación de vistas de 9,22 a 4,73 s. Permanecen unos 8 s
de alfombra de suelo y 8,5 s de navegación/fauna. El cliente base también
bajó a 77,61 s al precargar ambas cachés. No se ganó ese tiempo eliminando
vegetación ni trasladando el calentamiento al primer giro.

#### Comparación de perfiles individuales

| Toma | FPS juego / mínimo / presentados | Cuadro p95 (ms) | Tecla p50 / p95 (ms) | Vídeo recibido (Mbps) |
|---|---:|---:|---:|---:|
| 720p30 `auto-720-30` | 30,01 / 29,92 / 30,00 | 36,04 | 88,4 / 91,0 | 12,80 |
| 720p45 `steady-720-45`, 150 s | 45,00 / 44,28 / 45,98 | 26,21 | 57,3 / 74,4 | 13,52 |
| 720p45 `menu-720-45`, VSync del menú | 44,98 / 43,22 / 45,55 | 26,82 | 56,8 / 74,1 | 13,68 |
| 720p60 `auto-720-60` | 53,92 / 47,53 / 60,23 | 25,72 | 57,3 / 75,3 | 14,61 |
| 900p30 `auto-900-30` | 30,01 / 29,87 / 30,00 | 36,12 | 89,5 / 105,4 | 17,48 |
| 1080p30 `auto-1080-30` | 30,01 / 29,92 / 30,42 | 35,96 | 104,6 / 122,9 | 22,48 |

Con 273 pulsaciones a 720p45, el máximo fue 91,6 ms y el cuadro p99
28,83 ms. Frente a 720p30, el p95 bajó 16,6 ms en estas tomas. Otra
pasada a 60 dio 53,78 FPS y 89,1 ms p95; el motor de render ocupó
70,8 % a 60 frente a 61,2 % a 45 en las tomas de la tabla. No se fuerza 60.

Al contestar solo H.264 a una oferta con AV1 primero, el receptor pasó
de pantalla sin imagen con el codificador bloqueado a **30 FPS**, VA-API y
decodificación hardware. A 900p, `allowed-900-h264` dio 1,75 ms de
decodificación y 106,0 ms p95 de tecla frente a 11,76 y 105,4 ms en AV1.
Ahorrar decodificación no implica ahorrar lo mismo de extremo a extremo.
En `rate-720-30`, objetivo de 5 Mbps, se recibieron 5,89 Mbps y el p95
fue 92,3 ms. No se midió calidad perceptual equivalente; se conserva el
control de congestión, sin fijar un caudal universal.

#### Dos plazas: 720p30

`baseline/dual-720-30` frente a `results/auto-dual-720-30`, misma ruta
sin VSync, 3 CPU por plaza y AV1. Cada celda conserva **A / B** en vez
de esconder la peor plaza en la media. La temperatura es común al host.

| Métrica | Antes | Después | Lectura |
|---|---:|---:|---|
| FPS juego | 27,11 / 27,19 | 27,80 / 27,72 | +0,69 / +0,53 |
| FPS mínimos en 1 s | 21,81 / 21,35 | 23,42 / 22,91 | +1,61 / +1,56 |
| FPS presentados | 30,22 / 30,10 | 30,23 / 30,16 | No son cuadros únicos del juego |
| Cuadro p50 (ms) | 36,00 / 35,77 | 34,85 / 35,06 | −1,15 / −0,71 |
| Cuadro p95 (ms) | 45,42 / 44,70 | 43,96 / 44,08 | −1,46 / −0,62 |
| Cuadro p99 (ms) | 50,46 / 52,04 | 51,26 / 49,73 | +0,80 / −2,31 |
| Cuadros >50 ms | 22 / 29 | 22 / 15 | Ninguno >100 ms |
| CPU render p95 (ms) | 7,47 / 7,60 | 7,56 / 7,30 | +0,09 / −0,30 |
| GPU juego p95 (ms) | 38,55 / 38,08 | 37,30 / 37,20 | Aún supera 33,33 ms |
| CPU cgroup (núcleos) | 1,06 / 1,07 | 1,07 / 1,06 | Godot solo: 0,88 / 0,88 después |
| Motor DRM de render | n.d. | 44,9 % / 45,8 % | Vídeo Selkies: 3,0 % / 3,0 % |
| Captura y preparación estimadas (ms) | 2,20 / 2,30 | 2,26 / 2,24 | +0,06 / −0,06 |
| Codificación (ms) | 3,20 / 3,26 | 3,25 / 3,26 | +0,05 / 0 |
| Decodificación (ms) | 8,31 / 8,36 | 8,44 / 8,42 | +0,13 / +0,06 |
| Jitter buffer (ms) | 5,78 / 5,90 | 6,38 / 6,38 | +0,60 / +0,48 |
| RTT vídeo p95 (ms) | 7 / 5 | 5 / 8 | Jitter p95: 6 ms en ambas |
| Pulsación a imagen p95 (ms) | 142,2 / 157,1 | 155,2 / 157,1 | +13,0 / 0 |
| Pérdidas, descartes Chrome y congelaciones del giro | 0 / 0 | 0 / 0 | El pacer sí descartó paquetes |
| RAM cgroup pico (MiB) | 5844 / 5886 | 5221 / 5222 | −623 / −664 |
| Memoria de vídeo Godot (MiB) | 2023 / 2023 | 2047 / 2023 | No sumarla a la RAM de la iGPU |
| Temperatura CPU (carga → giro) | 101 → 74 °C | 101 → 77 °C | Pico al cargar simultáneamente |
| Vídeo recibido (Mbps) | 13,53 / 13,49 | 13,71 / 13,70 | ≈27,4 Mbps en conjunto |
| Entrada de la escena (s) | 212,53 / 210,49 | 91,85 / 92,69 | −56,4 % en media |

El p95 de **todas las pulsaciones juntas**, no la media de los p95,
pasa de 142,4 a 155,6 ms. En otra pasada AV1 dio 141,2 / 142,9 ms por
plaza. La variación impide declarar una mejora estable. Con 720p45 doble
durante 90 s se presentaron 45 FPS pero Godot produjo 27,28 / 27,06,
con 46 / 40 cuadros de más de 50 ms. La contención de render de la
iGPU es más importante que el coste de codificar.

**CPU y temperatura.** A 900p30 con caché, 3 CPU, 4 CPU y 3 CPU en
0–7 dieron 30 FPS, cero restricciones de cuota en el giro y entradas
de 77,61 / 76,14 / 75,34 s. El p95 de tecla fue 107,4 / 92,0 / 107,8 ms;
una sola toma favorable con 4 no justifica reservar más. En las dos
pruebas siguientes se restituyó VSync antes del giro:

| Cuota/plaza | FPS juego A / B | Tecla p95 A / B | Entrada A / B | CPU pico carga / giro | Incremento del contador térmico durante la carga |
|---|---:|---:|---:|---:|---:|
| 2 | 27,94 / 27,99 | 141,3 / 156,2 ms | 80,57 / 83,89 s | 100 / 78 °C | 188 |
| 3 | 28,05 / 27,93 | 147,7 / 158,3 ms | 93,60 / 96,98 s | 101 / 79 °C | 4836 |

El contador de paquete es común, no segundos de limitación ni la suma
de las plazas. En ambos giros no subió, no hubo limitación de cuota,
swap del cgroup ni muertes por memoria. El pico de GT fue 1850 MHz.
La CPU puede limitarse al cargar aunque durante el giro no lo haga.
Dos CPU merecen otra serie con orden alternado y enfriamiento controlado;
no hay aún evidencia para sustituir tres. No se han medido vatios.

**Pausas y descartes que no deben ocultarse.** En la última toma con 3 CPU
ambos Chrome registraron una congelación hacia el segundo 56 (374 y 368 ms).
En el intervalo recibieron 26 cuadros, decodificaron 17 y 16 y recuperaron
29 en el siguiente. El juego no superó 59 ms por cuadro. No hubo pérdida
de paquetes en el receptor. Es compatible con una pausa en el Mac común,
no prueba su causa. En la segunda plaza Selkies descartó 681 paquetes
del pacer entre el arranque del giro y el segundo 3, **cero después**.
La corrida con 2 CPU no tuvo congelaciones ni descartes de pacer en el
giro. Un tercer episodio, en `shaders-900`, coincidió con trabajo gráfico
adicional en el Mac: 427,4 ms máximos de tecla, 221,3 ms p95. Sin esa
carga, `shaders-900-repeat` dio 107,2 y 106,6 ms, respectivamente.

### Fase 9. Controles, continuidad y regresiones

**Ahorro sin vídeo.** En la cámara 720p30, `b4ec34f6` aún consumía 49,9 %
del motor de render desconectado. En `49c2b4a5`, WebRTC dio
46,8 % conectado → 3,7 % suspendido → 47,1 % al volver; CPU de Godot
0,76 → 0,47 → 0,72 núcleos. WebSocket dio 47,0 → 3,7 → 47,8 %.
La imagen volvió en 591 y 531 ms. No confundir este ahorro con liberar
memoria, terminar la plaza o congelar la supervivencia. La pantalla de
carga espera dibujos y no se aparca durante el precalentamiento.

**Partida de lanzamiento con mundo temporal.** Los últimos pares
`counter-rtc-45` y `counter-ws-30` cambian de contexto, conservan la
cuenta y comprueban los mandos. Difieren también el códec, el límite y
el camino SSH: no son una prueba causal de un protocolo contra otro.

| Origen y métrica | WebRTC H.264, 720p45 | WebSocket AV1, 720p30 |
|---|---:|---:|
| Jugar **web** → control | 76,37 s | 83,32 s |
| Jugar **Godot** → control | 58,68 s | 65,53 s |
| `[GEN] entry_to_control` | 56,27 s | 63,67 s |
| FPS de juego, media / ventana más lenta | 37,53 / 29,89 | 29,26 / 28,00 |
| Peor p95 / p99 de ventana (ms) | 47,58 / 84,26 | 50,31 / 53,99 |
| Cuadros >50 / >100 ms, perfil antes de cierre | 21 / 0 | 19 / 0 |
| Relevo → entrada conectada / imagen en movimiento | 302 / 557 ms | 719 / 822 ms |
| Relevo → captura del puntero | 881 ms | 1160 ms |
| Carrera observada por el servidor | 10,38 m | 10,50 m |
| Deriva horizontal entre puntos de control | 0,00 m | 0,00 m |
| Mismo proceso, identidad, cuerpo y equipo | Sí | Sí |
| Cierre por `player_died` / ventanas archivadas | Sí / 5 | Sí / 3 |

El tiempo web incluye levantar y esperar al servidor temporal. La marca
de control se sondea cada segundo. El relevo empieza al reclamar la plaza
**después** de iniciar sesión; no es latencia por pulsación. Se exige que
cambien píxeles en la superficie visible, no basta el primer cuadro de
un lienzo oculto. En dos pasadas anteriores el vídeo tardó 568 y 443 ms.
No se midió una referencia equivalente en `1407a2cc` ni dos relevos
simultáneos. En otra ejecución WebRTC se registró un cuadro de 105,23 ms.

Durante 20 s conectados por WebRTC se presentaron 46,4 FPS en Chrome sin
descartes ni congelaciones. El informe del receptor al cierre, con otra
ventana, sí registra una congelación de 658 ms, RTT medio 1 ms, cero
paquetes perdidos y cero cuadros descartados en el navegador. El puente
registró dos descartes. No se suman esas fuentes. En WebSocket no hay
RTT ICE ni métricas de receptor WebRTC; no se sustituyen por cifras HTTP.

Se comparó al superviviente antes de cerrar, ya suspendido y tras el
relevo. Permanecieron las tres prendas, con un ciclo de desgaste de 0,45
por prenda en el recorrido más largo y sin cambio en el otro. Al morir,
la plaza quedó libre y la portada mantuvo la calidad elegida. No se
extrapola este inventario inicial a todas las combinaciones posibles.

**Verificaciones ejecutadas:**

- 54 pruebas Python en Linux, incluidas identidad, ciclo de vida,
  admisión, caducidad, TURN simulado, perfiles, cachés y telemetría.
  Comprobación estática del orquestador, sintaxis JS y del lanzador.
- Chrome/Playwright: registro, enlace LAN, ratón, tablet, móvil,
  pantalla híbrida, cola, vídeo oculto, respuestas tardías, 401/404/503,
  arranque con dos pestañas y relevo en caliente. En frío se reprodujo
  la pérdida de control en la base y se comprobó la cancelación de la
  respuesta vieja con una sola plaza. En caliente la pestaña antigua
  retenía el identificador antes de la corrección y ahora lo suelta.
- Prueba real de controles por ambos transportes. HUD real: giro con
  inventario abierto 0 rad, cerrado −0,20 rad, carrera detectada a 0,47 m.
  El clic de captura no dispara un clic del juego. La captura inicial
  sigue necesitando un gesto permitido por el navegador.
- Godot: `WorldEntry`, audio, inicio online, caché de hojarasca, inventario,
  perfilador, suspensión y reanudación, `RemoteSlide`, disparos y reinicio
  de mundo. El acumulador dio 200 envíos en 10 s simulados a 30, 45, 60 y
  120 FPS sin recuperar paquetes atrasados de golpe. El coste mediano extra
  del informe de 12 382 nodos bajó de 4,59 a 0,062 ms en el árbol de prueba
  local, no en el HP de producción.
- Cuevas: juego y persistencia, navegación nativa y alternativa, anfitrión
  y dedicado por ENet y WebSocket. Flota aérea, tripulación, bots,
  persistencia y red. Barcos simultáneos, Aurora, camarote, acciones
  gráficas, pasajero, inventario y reserva de bots con ambos navegadores.
- Fallos investigados: el ensayo de sangrado perdía el único paquete no
  fiable también en la base; pasó cuatro repeticiones a cadencia real.
  Aurora estaba reservada al bot equivocado en la prueba. El LOD de bosque
  pasó en base y rama con render real y distancias 180/260; la ejecución
  sin esas condiciones dio cuatro errores. El horneado válido se verificó
  con Vulkan en el ASUS, no con la tentativa fallida en Metal.

**Pendientes y alcance.** Dos errores de señal `tree_exited` al entrar
también se reproducen en un ejemplo mínimo de Godot 4.7 Linux de lanzamiento
sin LASTDAY ni Selkies, no en el de depuración. No están resueltos en el
motor. Faltan series largas con dos receptores físicos independientes,
comparación controlada de temperatura, Internet real vía TURN y redes
móviles, medición óptica, latencia de voz y recorrido completo de todas
las zonas bajo carga doble. No se puede atribuir rendimiento de la
LAN al túnel público ni garantizar ausencia de degradación durante horas.

### Fase 10. Configuración y reversión

Para otra **prueba privada**, mantener Vulkan Mobile, densidad y escala 1,
la salida permanente de PipeWire, `SELKIES_CONGESTION_CONTROL=true` y
`SELKIES_ENABLE_WEBRTC_STATISTICS=true|locked`. Usar el par de vídeo para
confirmar UDP directo y conservar WebSocket como alternativa. El flujo
automático sigue en 30 FPS; no sube por sí solo a 45. No se ha modificado
la configuración operativa del ASUS.

| Opción | Uso y vuelta atrás en el entorno de prueba |
|---|---|
| `experimental_profiles` / `LD_CLOUD_EXPERIMENTAL_PROFILES` | `true` ofrece dos perfiles manuales; `false` los oculta en nuevas partidas. |
| `render_cache` / `LD_CLOUD_RENDER_CACHE` | Ruta absoluta al ZIP privado de `--save-render-cache`, fuera de `state/homes`. Vacío desactiva la precarga. Nunca copiar el home de otro jugador. |
| `encoder` / `LD_CLOUD_ENCODER` | Sin fijar permite AV1 y después H.264. `av1enc` solo restaura el bloqueo anterior y puede dejar sin vídeo a clientes incompatibles. |
| `LD_CLOUD_RENDER_IDLE_SECONDS` | 10 de serie; 0 desactiva el ahorro. No es la caducidad de la plaza, regulada por `LD_CLOUD_IDLE_SECONDS`. |
| `LD_CLOUD_CLIENT_PROFILE` / `LD_SERVER_NODE_CENSUS` | `0` en el primero desactiva el perfil del cliente. `1` en el segundo recupera el censo completo para diagnóstico. |

El ZIP usado para `49c2b4a5` ocupa 81 942 147 bytes. Se valida la clave
de archivo, imagen y GPU, tipos de fichero, tamaño y CRC; se copia por
plaza sin enlaces compartidos. Si no coincide, el arranque normal compila
en frío. Preparar de nuevo tras cambiar el binario, imagen o GPU. El ZIP
no sustituye a `forest-litter.cache`, que incluye su propia clave.

**Cierre de QA:** se reprodujo el CSV desde los JSON y se comprobó el
análisis de argumentos de los 42 ejemplos de medición sin volver a lanzar
las cargas. Se trasladaron al Mac los 207 archivos temporales del lote
(5,63 GB, SHA-256 verificado). No quedan esos clientes de prueba en el
ASUS. El último estado fue 0 sesiones activas, 0 en cola y 2 plazas libres.

**Reversión local sin destruir trabajo:** desde un árbol sin cambios
pendientes, `git switch -c prueba-sin-optimizacion 1407a2cc` crea una
rama de referencia. `git switch perf/cloud-fluidez-latencia` vuelve a
esta. Para aislar un cambio, crear otra rama local desde esta y usar
`git revert <hash>` en orden inverso de dependencias; repetir las
regresiones correspondientes. Consultar la serie completa con
`git log --reverse --oneline 1407a2cc..perf/cloud-fluidez-latencia` y el
diff con `git diff 1407a2cc..perf/cloud-fluidez-latencia`. Esta operación
solo afecta al árbol local. No tocar `state`, los identificadores ni
los guardados. Ninguna instrucción de despliegue histórica es parte de
esta medición.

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

## Estado histórico de la primera prueba (2026-11-28)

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

Preparar el archivo **antes** de publicar y sin sesiones ni cola. En el ASUS,
usar Python 3.12, el editor Linux 4.7 de `/opt/godot` y la imagen local de
Selkies. Con el cliente exportado y las dos bibliotecas en un directorio
nuevo, ejecutar desde la raíz del repositorio (o llevar los dos scripts al
ASUS y ajustar sus rutas):

```sh
python3 cloud-gaming/bin/bake_cloud_litter.py \
  "$HOME/lastday-cloud/game-next-<revision>" tools/debug/BakeCloudLitter.gd
```

El contenedor no tiene red ni swap, tiene un límite de 8 GiB y monta el
cliente en solo lectura. Su `HOME` es temporal y no se comparte con el
anfitrión. `xvfb-run` sin `-glamor -dri /dev/dri/renderD128` puede usar
`llvmpipe` incluso con Vulkan. El ayudante exige la GPU Intel, densidad 1,
un fichero de salida nuevo y la suma de integridad correcta. El generador
recoge los buffers al terminar la hojarasca, antes de cargar el jugador y
el HUD. No ejecutar en `game` ni con `--headless`.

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
