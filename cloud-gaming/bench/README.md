# Pruebas privadas de Last Day Cloud

[Vídeo y GPU compartida](../CLOUD_GAMING.md#vídeo-y-gpu-compartida) ·
[CSV de la segunda ronda](routes-gpu-2026-12-20.csv) ·
[Informe inicial](../CLOUD_GAMING.md#informe-de-optimización-privada) ·
[CSV inicial](routes-2026-12-20.csv)

Hay dos pruebas distintas. La de **cámara** mide el viaje de una tecla
hasta el vídeo de una escena repetible. La de **relevo** usa el ejecutable
de lanzamiento, dos contextos de Chrome y el orquestador de la rama. Con
`--world` atraviesa también la portada, el menú de Godot y el servidor de
un mundo desechable. No ejecutar los scripts remotos por separado.

## Requisitos y aislamiento

- Mac de medida: Bash, Python 3.10+, Node, Chrome, Playwright y
  `puppeteer-core` (este último para `test_game_controls.cjs`). Se usaron
  Node 25.2.1, Playwright 1.65.2, Puppeteer Core 26.0.0 y Chrome 159.0.8154.110.
  Dejar el receptor sin otra carga gráfica, especialmente con dos Chrome.
- Linux de QA: acceso SSH por IPv4 privada, Docker, cgroup v2, Intel i915,
  `/dev/dri/renderD128`, editor Linux 4.7 en `/opt/godot/godot`, Python 3.12
  y `~/lastday-cloud/venv/bin/python` con las dependencias del orquestador.
  La imagen Selkies ya debe estar local. No se descarga ni se actualiza.
- Los puertos 18190 y 18191 deben estar libres. HTTP y señalización pasan
  por un reenvío SSH a loopback; WebRTC requiere UDP directo en la LAN.
  Chrome acepta `127.0.0.1` como contexto seguro. No se utiliza TURN. En
  `--reconnect websockets` el propio vídeo también pasa por SSH.
- Una orden cada vez. El banco consulta solo la ocupación de `:8095`,
  no usa cuentas reales. Se retira si hay un jugador o cola, si quedan
  menos de 512 MiB disponibles o si pierde al coordinador. No interrumpir
  sesiones para hacer sitio. Vigilar temperaturas y no encadenar cargas
  dobles si el equipo no se ha enfriado.
- La carpeta de datos, el usuario, el directorio de cada partida y los
  secretos de prueba son temporales. El cliente se monta de solo lectura.
  En cámara no hay multijugador ni guardado. El mundo desechable comparte
  únicamente el espacio de red del cliente de QA, escucha en `127.0.0.1`
  y no publica su puerto. `--check-death` solo opera en ese mundo.

## Preparación

Desde la raíz del repositorio, en una misma sesión de Bash:

```bash
set -eu
umask 077
export TMPDIR=/Volumes/copia/Temporales/lastday_tmp
export NODE_PATH="$PWD/build/tmp/controles-terreno/browser-deps/node_modules"
export CHROME_BIN="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
BENCH="$PWD/cloud-gaming/bench"
HOST=sami@192.168.1.52
OUT=$(mktemp -d "$PWD/build/tmp/cloud-runs.XXXXXXXX")
mkdir "$OUT/baseline" "$OUT/results" "$OUT/handoff"
node -e 'for (const m of ["playwright","puppeteer-core"]) console.log(m,require(m+"/package.json").version)'
python3 -B "$BENCH/measure.py" --help
ssh -T "$HOST" 'docker image inspect -f "{{.Id}}" ghcr.io/selkies-project/selkies/base:main-ubuntu26.04'
```

Si no hay dependencias en `NODE_PATH`, instalarlas solo en el banco:

```bash
npm install --prefix "$OUT/tools" --no-save playwright@1.65.2 puppeteer-core@26.0.0
export NODE_PATH="$OUT/tools/node_modules"
```

Para repetir el informe, usar el cliente Linux de prueba `49c2b4a5`
(SHA-256 `4bdf770eadc477b8c5122337333f30b7b9af6c0a21958bb9e193f05ec3dbeb20`).
El directorio tiene el ejecutable, `liblastday_nav.so`, su copia en
`native/bin/` y `forest-litter.cache`. Si se prueba otra revisión, exportar
**solo Linux**, en serie, desde su árbol ya importado:

```bash
GODOT="$PWD/work/godot4.7/Godot.app/Contents/MacOS/Godot"
mkdir "$OUT/linux"
tools/stamp_version.sh
"$GODOT" --headless --path "$PWD" --export-release Linux "$OUT/linux/LastDay.x86_64"
tools/install_native.sh "$OUT/linux"
shasum -a 256 "$OUT/linux/LastDay.x86_64" "$OUT/linux/liblastday_nav.so" "$OUT/linux/native/bin/liblastday_nav.so"
```

Hornear la hojarasca con **ese mismo binario**, según la
[receta Vulkan en Linux](../CLOUD_GAMING.md#caché-de-hojarasca-al-entrar),
antes de medir. No usar `--headless` para el horneado ni reutilizar la
hojarasca de otra versión. Usar densidad 1, `HOME` vacío y un directorio
de QA, nunca la instalación activa.

Preparar un nombre nuevo por lote. El siguiente ejemplo copia solo el
artefacto de prueba, no activa nada. Si se dispone de una copia ya montada
en QA, asignar su ruta a `GAME` y omitir la copia.

```bash
CLIENT="$PWD/build/tmp/cloud-optim/linux-49c2b4a5"
test -s "$CLIENT/forest-litter.cache"
ssh -T "$HOST" 'df -h "$HOME/lastday-cloud"'
QA=$(ssh -T "$HOST" 'cd "$HOME/lastday-cloud" && umask 077 && mktemp -d qa-bench-XXXXXXXX')
GAME="$QA/candidate"
rsync -a --bwlimit=12000 "$CLIENT/" "$HOST:lastday-cloud/$GAME/"
ssh -T "$HOST" "cd ~/lastday-cloud/$GAME && sha256sum LastDay.x86_64 forest-litter.cache liblastday_nav.so native/bin/liblastday_nav.so"
```

## Matriz de cámara

Las órdenes escriben en archivos **nuevos**. Para repetir una medición
cambiar su nombre. El primer pase de cada binario genera un ZIP exclusivo
del host. La clave incluye el archivo ejecutable, la imagen y el dispositivo:
una copia nueva del binario necesita su propio calentamiento.

```bash
measure() { python3 -B "$BENCH/measure.py" "$HOST" "$@"; }
base() {
  local name=$1; shift
  measure "$OUT/baseline/$name.json" --game "$BASE_GAME" "$@"
}
warm() {
  local name=$1; shift
  measure "$OUT/results/$name.json" --game "$GAME" --render-cache "$QA/cache" "$@"
}
handoff() {
  local name=$1; shift
  measure "$OUT/handoff/$name.json" --game "$GAME" --render-cache "$QA/cache" --height 720 "$@"
}
```

**Referencia opcional.** La ruta `game` se leyó sin modificarla cuando su
versión era `1407a2cc`. Si ya no lo es, usar `BASE_GAME="$QA/base"` con
ese export en QA, o comparar con las filas `baseline/` del CSV. El banco
actual añade contadores que no estaban en las primeras tomas.

```bash
BASE_GAME=game
base 900-30 --codec av1 --save-render-cache "$QA/base-cache"
base dual-720-30 --codec av1 --height 720 --sessions 2
base 900-30-cache --codec av1 --render-cache "$QA/base-cache"
base 900-30-shaders --codec av1 --render-cache "$QA/base-cache" --cache-part shaders
base 900-30-4cpu --codec av1 --render-cache "$QA/base-cache" --cpus 4
base 900-30-2P4E --codec av1 --render-cache "$QA/base-cache" --cpuset 0-7
base 900-30-h264 --codec h264 --render-cache "$QA/base-cache"
```

**Candidato.** Por defecto: 60 s, 900p30, 3 CPU, afinidad 0–11,
preferencia AV1 con H.264 permitido. `auto` en el nombre de una fila se
refiere a la negociación de códec, no al selector de resolución de la web.

```bash
measure "$OUT/results/cold-49c2b4a5.json" --game "$GAME" --codec av1 --save-render-cache "$QA/cache"
warm pipelines-900 --codec av1 --cache-part pipelines --seconds 30
warm shaders-900 --cache-part shaders --seconds 30
warm shaders-900-repeat --cache-part shaders --seconds 30
for h in 720 900 1080; do
  warm "$h-30" --height "$h" --codec av1
  warm "auto-$h-30" --height "$h"
done
for fps in 45 60; do warm "720-$fps" --height 720 --fps "$fps" --codec av1; done
warm auto-720-60 --height 720 --fps 60
warm steady-720-45 --height 720 --fps 45 --seconds 150
warm menu-720-45 --height 720 --fps 45 --session-vsync
warm hud-720-45 --height 720 --fps 45 --codec av1 --check-hud --seconds 24
warm rate-720-30 --height 720 --max-kbps 5000
warm 900-30-h264 --codec h264
warm allowed-900-h264 --h264-only --seconds 30
```

Dos plazas, una instancia de Chrome por plaza en el mismo receptor. Esperar
a que ambas estén listas antes de comenzar el giro es parte del guion.

```bash
warm dual-720-30 --height 720 --sessions 2 --codec av1
warm auto-dual-720-30 --height 720 --sessions 2
warm pacer-dual-720-30 --height 720 --sessions 2
warm auto-dual-720-45 --height 720 --sessions 2 --fps 45 --seconds 90
warm dual-session-2cpu --height 720 --sessions 2 --session-vsync --cpus 2
warm dual-session-3cpu --height 720 --sessions 2 --session-vsync --cpus 3
```

La comparación intermedia del dibujo en reposo usó el export `b4ec34f6`.
Solo si se dispone de ese artefacto en `"$QA/intermediate"`:

```bash
measure "$OUT/results/cold-900-30.json" --game "$QA/intermediate" --codec av1 --save-render-cache "$QA/old-cache"
measure "$OUT/handoff/reconnect-webrtc.json" --game "$QA/intermediate" --render-cache "$QA/old-cache" --height 720 --codec av1 --reconnect webrtc
```

## Vídeo y GPU compartida

Es una serie independiente. Usar las funciones `measure`, `warm` y
`handoff` anteriores. Empezar cada bloque con `OUT`, `QA` y `GAME` nuevos.
No mezclar binarios ni reutilizar el ZIP de otra compilación. En otra
revisión, repetir cada par completo con el mismo cliente en los dos lados.

**Códec.** Cliente `411d6a81` y caché del mismo archivo, sin VSync.
Si aún no hay ZIP de QA, crearlo primero con `--save-render-cache` como
en el bloque siguiente.

```bash
warm one900 --seconds 35
warm h264first900 --seconds 35 --codec h264-first
```

**Reparto y relevo.** Cliente `d07e9b9c`. El primer pase comprueba los
controles y genera el ZIP. Los giros dobles conservan el VSync del menú.
Dejar enfriar el equipo antes de cada carga doble.

```bash
measure "$OUT/results/cold-hud-h264.json" --game "$GAME" --save-render-cache "$QA/cache" \
  --height 720 --h264-only --check-hud --seconds 28
warm dual-native --height 720 --codec h264-first --session-vsync --sessions 2
warm dual-shared --height 720 --codec h264-first --session-vsync --sessions 2 --shared-gpu
handoff hud-webrtc --world --check-death --reconnect webrtc --check-backlog
handoff hud-websockets --world --check-death --reconnect websockets
warm dual-shared-repeat --height 720 --codec h264-first --session-vsync --sessions 2 --shared-gpu
warm dual-native-repeat --height 720 --codec h264-first --session-vsync --sessions 2
```

- En cámara, `--codec h264-first` invierte el orden sin bloquear AV1.
  `--h264-only` restringe la **respuesta del navegador** a la oferta con
  AV1 primero. No son lo mismo. En el mundo, si no se fuerza el códec,
  la portada real propone el orden mediante `MediaCapabilities`.
- Solo en cámara y con dos plazas, `--shared-gpu` pone el marcador en
  los dos directorios temporales. Sin él se mide la referencia. La prueba
  comprueba escala 3D y cielo reales, navegación nativa, hojarasca, tamaño
  de vídeo y pulsaciones. El cambio dinámico al conectar y desconectar lo
  comprueban por separado el orquestador, Godot y la prueba de la portada.
- `--check-backlog` necesita `--world --reconnect webrtc`. Solo en esta
  prueba se omite la extensión opcional `playout-delay` al recibir la oferta:
  de lo contrario Chrome puede aceptar un objetivo de 1100 ms y mostrar
  imágenes al día. Se exige una mediana de 15 imágenes por encima de 750 ms,
  un `START_VIDEO` real, otra imagen clave y una mediana por debajo de
  100 ms a 720p, sin otra admisión. `recoveryMs` empieza **al constatar**
  la cola, no al solicitarla. No se falsifican marcas de tiempo ni se quita
  el objetivo en el receptor retrasado.

## Relevo y partida real

Sin `--world` se usa la cámara de prueba del cliente de lanzamiento. Con
`--world` se espera al primer tick del dedicado, se pulsa Jugar en Godot,
se confirma el nombre y se corre con el mando táctil. Se abre y cierra
el cuaderno con **Obra [Q]** y se comprueba el resultado en el vídeo.
El primer contexto se cierra; el segundo inicia sesión y reclama la misma
plaza. La prueba de controles comprueba también el canal del ratón.

En el segundo navegador `inputMs` marca la conexión del mando. Con
`--world`, `firstFrameMs` identifica la barra de estado del jugador en la
superficie visible, que aún puede mostrar el último cuadro antes del corte.
Después de capturar el ratón (`lockMs`), se abre el inventario con Tab,
se buscan los tres encabezados de columna en el vídeo (`videoMs`) y se
comprueba que desaparecen al cerrar. Después se abre el cuaderno con `Q`,
se cierra con `K` y se comprueba que el ratón sigue capturado. Los tiempos se
miden desde que se reclama la plaza, **no** desde la pulsación de Tab.
Sin `--world` se observa el giro automático. No comparar el tiempo del
inventario con el del movimiento pasivo de las primeras series.

```bash
handoff resume-webrtc --codec av1 --reconnect webrtc
handoff resume-websockets --codec av1 --reconnect websockets
handoff auto-resume-webrtc --reconnect webrtc
handoff qa-sink-ws --reconnect websockets
handoff world-touch-45 --world --reconnect webrtc --fps 45 --h264-only
handoff live-45 --world --reconnect webrtc --fps 45 --check-death
handoff counter-rtc-45 --world --reconnect webrtc --fps 45 --h264-only --check-death
handoff counter-ws-30 --world --reconnect websockets --check-death
```

Con `--check-death` el **servidor de prueba** añade un observador para
comparar cuerpo, posición, inventario y ropa. Antes de terminar envía una
muerte al único superviviente temporal. La retirada la realizan el cliente
y el supervisor normales, no un borrado de sesión del banco. Las pruebas
`final-handoff-45-h264` y `full-websocket-30` son repeticiones de los dos
últimos comandos. No se importan los datos del mundo persistente.

## Lectura de resultados

```bash
python3 -B "$BENCH/summarize.py" "$OUT"/results/*.json > "$OUT/camera.csv"
# Si también se midió la referencia:
python3 -B "$BENCH/summarize.py" "$OUT"/baseline/*.json "$OUT"/results/*.json > "$OUT/comparison.csv"
python3 -B - "$OUT"/handoff/*.json <<'PY'
import json, sys
from pathlib import Path
for file in map(Path, sys.argv[1:]):
    run = json.loads(file.read_text())
    print(file.stem, {k: v for k, v in run["browser"].items() if k != "controls"})
    print(run["host"]["summary"])
PY
```

Para recalcular el CSV inicial sin usar el ASUS, ejecutar desde la raíz:

```bash
python3 -B - <<'PY'
import json, subprocess, sys
from pathlib import Path
root = Path("build/tmp/cloud-optim")
files = sorted(p for d in ("baseline", "results") for p in (root/d).glob("*.json")
               if not json.loads(p.read_text())["config"].get("reconnect"))
subprocess.run([sys.executable, "-B", "cloud-gaming/bench/summarize.py", *files], check=True)
PY
```

Para verificar el segundo CSV contra los JSON originales, definir `R` con
la raíz local de esa ronda (`base`, `candidate`, `paired` y `handoff`).
Los nombres de carpeta identifican la serie, no la compilación. No incluir
giros exploratorios ni mezclar los relevos con las mediciones de tecla.

```bash
python3 -B "$BENCH/summarize.py" "$R/base/one900.json" \
  "$R"/candidate/{h264first900,cold-hud-h264}.json \
  "$R"/paired/dual-{native,shared,shared-repeat,native-repeat}.json \
  | cmp - "$BENCH/routes-gpu-2026-12-20.csv"
PYTHONPATH="$BENCH" python3 -B - "$R/paired" <<'PY'
import json, statistics, sys
from pathlib import Path
from summarize import percentile
for mode in ("native", "shared"):
    runs = [json.loads((Path(sys.argv[1]) / f"dual-{mode}{suffix}.json").read_text())
            for suffix in ("", "-repeat")]
    slots = [s for run in runs for s in run["host"]["slots"]]
    windows = [fps for s in slots for fps in s["fps_windows"]]
    keys = [ms for run in runs for b in run["browser"] for ms in b["delays"]]
    print(mode, "fps", statistics.mean(s["game"]["fps"] for s in slots),
          "<28", sum(f < 28 for f in windows), "/", len(windows),
          "p50/p95/p99", [percentile(keys, p) for p in (.5, .95, .99)],
          ">150 ms", sum(x > 150 for x in keys), "/", len(keys))
PY
```

Las columnas vacías no se midieron. `seeded` indica precarga solicitada;
el banco falla si la clave no coincide. `baseline/900-30-shaders` usó un
ZIP con solo shaders anterior a `cache_part`. `load_*` es previo al giro;
`peak_*` corresponde al giro. `pacer_*` cuenta paquetes en Selkies y
`lost`, `dropped` y `freezes` provienen de Chrome. `video_s` excluye el
margen al final que evita enviar teclas cuando la cámara ya se detuvo.
No llevar los JSON, registros, perfiles de Chrome, cuentas, cachés ni
ejecutables al control de versiones. Al acabar, retirar solo el lote de
QA propio, nunca `game`, `state` o el mundo.

## Regresiones sin servidor público

En una copia aislada de la rama, con las dependencias de
`cloud-gaming/orchestrator/requirements.txt` instaladas (Linux para las
pruebas de activación y retención):

```bash
python3 -B cloud-gaming/test/test_orchestrator_static.py
python3 -B -m unittest discover -v -s cloud-gaming/test -p 'test_*.py'
sh -n cloud-gaming/config/session/launch-lastday.sh
for f in cloud-gaming/web/assets/*.js cloud-gaming/{test,bench}/*.cjs; do node --check "$f"; done
node cloud-gaming/test/test_modal_tablet.cjs
```

En el Mac, desde el proyecto importado y con `OUT` ya creado. Comprobar
también los mensajes de error de Godot, no solo el código de salida.
`GraphicsSettingsRegression` provoca a propósito una escritura fallida y
dos errores de lectura de un archivo dañado en `build/tmp`. Debe acabar
con `PASS` y conservar el contenido dañado hasta el fin de la prueba.
En `HelicopterCrewRegression` exigir `PASS All three aircraft completed
passenger reconnection` además de `errors=0`.

```bash
GODOT="$PWD/work/godot4.7/Godot.app/Contents/MacOS/Godot"
mkdir "$OUT/home"
export HOME="$OUT/home"
headless() { "$GODOT" --headless --path "$PWD" --script "$PWD/$1" -- "${@:2}"; }
display() { "$GODOT" --path "$PWD" --resolution 1920x1080 --script "$PWD/$1" -- "${@:2}"; }
for census in 1 0; do LD_SERVER_NODE_CENSUS=$census headless cloud-gaming/bench/server_perf.gd; done
for name in AudioStartup ClientFrameProfiler GraphicsSettings InicioOnline RemoteSlide \
  M4PvpE2E SprintStamina SurvivalInventory BackItemsSave DeathLoot QuitSave ServerSave \
  ServerWorld ServerRestart NavNative SouthCaves SouthCavesPlay \
  Helicopter HelicopterBases HelicopterCrew HelicopterNetwork HelicopterPersistence BotFlight; do
  headless "tools/debug/${name}Regression.gd"
done
headless tools/debug/SouthCavesRegression.gd --fallback-nav
headless tools/debug/SailboatRegression.gd --persistence
for nav in '' --fallback-nav; do
  for mode in '' --stranded-return --sail --cruiser; do headless tools/debug/BotBoatRegression.gd $mode $nav; done
done
headless tools/debug/BotBoatRegression.gd --sail --cruiser
for mode in '' --cloud-mode; do
  display cloud-gaming/test/idle_render.gd $mode
  display tools/debug/CloudMouseRegression.gd $mode
done
display tools/debug/WorldEntryRegression.gd
display tools/debug/CloudForestLodRegression.gd --cloud-mode --cloud-detail=1 --cloud-visibility=1 \
  --cloud-vegetation-density=1 --cloud-tree-lod-enter=180 --cloud-tree-lod-exit=260
LD_CLOUD_LITTER_CACHE="$OUT/probe.cache" display tools/debug/CloudLitterCacheRegression.gd --cloud-mode --cloud-vegetation-density=1
```

Para el par de cuevas ejecutar `headless tools/debug/SouthCavesNetworkRegression.gd --listen`
y, en otra terminal con otro `HOME` temporal, el mismo comando sin `--listen`.
Repetir con `--dedicated` solo en el oyente, y ambas variantes con
`--websocket` en los dos procesos. Para las demás pruebas con varios
procesos, ver los [roles de Aurora y los barcos](../../docs/VELERO.md)
y las [regresiones de la flota](../../docs/HELICOPTERO.md).
