# Desembocadura: continuidad y coste de render

El lago, los ríos y el mar utilizan la misma tonalidad y respuesta de reflejos.
Las entradas y salidas del lago conservan la profundidad del cauce también
en la transparencia del agua, sin dibujar el borde circular del lago sobre
el canal. El cauce se abre entre X=474 y X=504,
de 16 a 30 m de anchura. El fondo navegable conserva 2,40 m de profundidad.

## Luz, transparencia y espuma

`water.gdshader` reconstruye el fondo desde la profundidad de la escena y
atenúa la luz según el recorrido bajo el agua. Los fondos cercanos y los peces
permanecen visibles; el agua profunda toma un tono azul verdoso. La refracción
desplaza ligeramente la imagen sumergida y comprueba su profundidad para que
los objetos sobre el agua no se arrastren hacia las orillas.

Las cáusticas se proyectan sobre el fondo real de las zonas poco profundas.
Su intensidad sigue la luz del día y el color del cielo con nubes. Las ondas
combinan dos mapas de normales independientes: se estiran con la corriente
en los ríos y se mezclan con el viento y el oleaje en el mar. Las normales
se suavizan a ras del horizonte para evitar franjas negras y destellos
demasiado pequeños.

`water_foam.tres` genera una textura celular compartida y con mipmaps. Las
crestas, los bordes del cauce y la espuma de playa utilizan sus filamentos
irregulares; el lavado de la playa combina dos escalas y una película fina
sobre la arena mojada. Las estelas, las ondas de los pasos y las salpicaduras
se dibujan después del agua y de la espuma costera. El material mantiene
las máscaras interiores de los cascos y la captura cacheada del lago.

La geometría y la fase del oleaje siguen compartidas con `SeaSwell`.
La refracción utiliza la captura de color y profundidad del renderizador;
las zonas profundas omiten las muestras de refracción y cáusticas que ya
no serían visibles.

La comprobación gráfica usa un viewport aislado con objetos a distintas
profundidades, un objeto seco y una estela real. Comprueba la atenuación,
la visibilidad de la estela, la vista sumergida y la ausencia de luz propia
durante la noche:

```sh
work/godot4.7/Godot.app/Contents/MacOS/Godot --path . --rendering-method mobile \
  --script tools/debug/WaterFishRegression.gd -- --optics
# Repetir con --rendering-method gl_compatibility para el cliente Compatibility.
```

`RiverMouthPreview -- --water --client-visuals --noon --measure` captura el
río, el vado, el lago, la desembocadura, el mar y la playa. Respeta la resolución
de la ventana y registra las dimensiones de la imagen guardada.
La comparación en Vulkan Mobile sobre el mapa completo, a 1920×1080 y con
límite de 30 FPS, midió 180 fotogramas por vista:

| Vista | GPU mediana anterior | GPU mediana actual |
|---|---:|---:|
| Río | 16,6 ms | 18,8 ms |
| Vado | 17,4 ms | 19,1 ms |
| Lago | 15,3 ms | 15,7 ms |
| Desembocadura | 15,4 ms | 15,6 ms |
| Mar | 16,2 ms | 16,3 ms |
| Playa | 16,8 ms | 19,0 ms |

Las seis vistas mantuvieron 30 FPS. El máximo de fotograma de la versión
actual fue 48,7 ms, sin fotogramas superiores a 50 ms en esta muestra.
Registros y capturas: `build/tmp/water-graphics/`.

## Superficies y terreno

- `RiverMouth` define la apertura, el lecho y las orillas para la geometría,
  la colisión importada, las consultas de profundidad y la espuma de costa.
  Las orillas enlazan con la playa a lo largo de cinco metros.
- Lago, río y mar comparten material, color, absorción y rugosidad. La
  ondulación de corriente se suaviza durante los últimos 34 m hasta el mar
  y durante 18 m al acercarse al lago. Los patrones usan coordenadas y fase
  comunes en las uniones; el viento mantiene el oleaje y la espuma del mar.
- Las mallas interiores guardan la profundidad del lecho dividida entre cuatro
  en `COLOR.b`. El shader la recupera multiplicando por cuatro. Esto conserva tanto los
  canales abiertos en el lago como los vados poco profundos. `COLOR.rg`
  guarda la dirección de corriente, alfa 0 identifica cauces y alfa .5 el
  lago; el umbral .25 tolera la cuantización a RGBA8.
- El reflejo del lago sigue siendo una captura cacheada y afecta también al
  río contiguo. Todas las superficies de agua comparten su capa de reflexión.
- Las dos filas que se encuentran en X=498,3 permanecen al nivel medio del
  agua. `SeaSwell.SurfaceSampler` respeta la misma transición para que casco,
  pasajeros y cámara sigan la superficie visible.
- El lecho pasa de grava a la misma arena y normales de la playa. La humedad
  de las dos mallas sigue la distancia a la orilla. Bajo la playa importada
  se retira la superficie duplicada y su colisión queda por debajo.
- El fondo recortado de la playa lleva alfa 0 en el color de vértice. Esta
  marca mantiene la arena húmeda bajo el canal aunque quede al interior del
  cordón de playa. La arena baja fuera del canal sigue seca; no se utiliza
  únicamente la altura para decidir qué está mojado.
- La costa se recorta al importar. Se regeneran las normales y los LOD de
  la arena, conservando la cuadrícula original del mar para el oleaje.
  No se modifican los GLB fuente.

Los tramos de agua se agrupan en **17 mallas**, de unos 110 m cada una,
con coordenadas de corriente continuas entre grupos. Se mantienen los dos
manantiales completos. Cada pez conserva toda su geometría y animación en
una superficie, sin pases de sombra bajo el agua. Los fondos del río dejan
de dibujarse a más de 320 m; las colisiones siguen activas.

No cambian los identificadores de barcos, asientos, partidas ni mensajes de
red. El servidor utiliza la misma sección de la desembocadura que el cliente.

## Hierba alta y arbustos

Las riberas del río tienen grupos de hierba repartidos en una franja de unos
seis metros, con pequeños claros y bastante menos densidad que la antigua
franja continua. Predominan matas bajas y medianas, de unos 0,35–1,1 m, junto
a algunas altas de hasta 1,55 m. Cuatro tonos de verde se mezclan por mata
mediante el color de instancia, sin duplicar materiales ni lotes de dibujo.
Cada raíz se apoya en el terreno real; las carreteras y los accesos a los
puentes quedan libres. Se conservan los lotes espaciales de 48 m, sin sombras
ni colisiones por planta.

Los sauces bajos de ríos y lago se pueden cortar con cuchillo o hacha
en la mano, mediante la interacción habitual. El corte consume cinco
segundos, desgasta la herramienta y deja tres palos y semillas. Desaparece
solo ese arbusto para todos los jugadores y el corte se conserva al guardar
y volver a entrar. La hierba alta sigue siendo vegetación visual.

`RiverbankRegression` comprueba cobertura, raíces, accesos, cortes reales,
desgaste, recursos, observadores y reconstrucción con cortes guardados.
`ServerHarvestablesRegression` compara posiciones e identificadores
de los arbustos entre cliente y servidor.

## Medición

Apple M2, Godot 4.7, Compatibility, 1280×720, sin VSync. Comparación con
`ac904089` usando `RiverMouthPreview --fast --measure`: costa, cauce, lecho,
orillas y peces de producción, sin el resto del mapa. Medianas de 180 frames.

| Vista | Draw calls antes → después | CPU de render antes → después |
|---|---:|---:|
| Desde la playa | 307 → 100 | 1,76 → 1,41 ms |
| Desde el río | 255 → 101 | 1,75 → 1,41 ms |
| Desde el mar | 488 → 203 | 2,71 → 1,81 ms |
| Desde la barca | 121 → 64 | 1,47 → 1,31 ms |
| Aérea | 349 → 210 | 2,24 → 1,74 ms |
| Cenital | 223 → 105 | 1,77 → 1,41 ms |
| Orilla | 93 → 48 | 1,41 → 1,27 ms |

La reducción de llamadas es del 40–67 % en esta escena aislada. No equivale
a ese aumento de FPS en el juego completo. También se capturó el mapa completo
con vegetación; la vista desde el mar hacia el interior sigue rondando 29 FPS
en esta máquina. Compatibility devuelve 0 en los contadores de tiempo GPU,
por lo que no se presenta ese valor como una medición. Mobile se comprobó
por separado con capturas del río, la barca y la vista cenital.

Evidencia local en `build/tmp/mouth/`: `fast-before.log`, `after-fast.log`,
`before.log`, `after.log`, `after-mobile.log` y sus directorios de imágenes.
`playa-control` permite comparar el litoral fuera del recorte.

## Reproducción y regresiones

Al cambiar `RiverMouth` o el postimportador hay que forzar la reimportación
de las tres escenas: la caché del editor puede conservar el recorte anterior.

```sh
export TMPDIR=/Volumes/copia/Temporales/lastday_tmp
GODOT=work/godot4.7/Godot.app/Contents/MacOS/Godot
# Retirar solo las cachés de estas escenas: cambiar el mtime del GLB no basta
# cuando su contenido conserva el mismo hash y solo cambió el postimportador.
rm -f .godot/imported/estuary_mainland.glb-* \
      .godot/imported/estuary_mainland_physics.glb-* \
      .godot/imported/estuary_sea.glb-*
"$GODOT" --headless --path . --import
"$GODOT" --headless --path . --script tools/debug/RiverCourseRegression.gd
"$GODOT" --headless --path . --script tools/debug/RiverMouthRegression.gd
"$GODOT" --headless --path . --script tools/debug/RiverBoatPassageRegression.gd
"$GODOT" --headless --path . --script tools/debug/WaterFishRegression.gd
"$GODOT" --headless --path . --script tools/debug/SailboatRegression.gd
"$GODOT" --headless --path . --script tools/debug/BotBoatRegression.gd -- --sail
"$GODOT" --path . --script tools/debug/EastCoastRegression.gd -- --render --sea-trial
"$GODOT" --path . --script tools/debug/RiverMouthPreview.gd -- \
  --client-visuals --noon --measure --preview-output=res://build/tmp/mouth/full
```

Las regresiones comprueban cobertura de los manantiales, juntas y dirección
de corriente entre grupos, 500 muestras de malla/colisión y 18 puntos en las
orillas, continuidad del oleaje y navegación real lago↔mar con ambos botes.
El calado mínimo medido en la playa es 2,396 m y en el recorrido físico 2,40 m.
La prueba gráfica de costa conserva el seguimiento de casco/remero/cámara,
las máscaras de agua de los siete barcos y las boyas.

Para revisar toda la continuidad, usar `RiverMouthPreview -- --rivers`.
Incluye `lago-entrada-union`, `lago-salida-union`, `lago-salida-barca`,
`boca-aerea`, `boca-barca` y `playa-control`; admite los mismos filtros de
tomas, `--fast` y `--measure`. `WaterFishRegression` verifica la profundidad
codificada de ambas aperturas, los vados y la propiedad del material compartido.

## Puentes y riberas

Los cruces de carretera del norte del pueblo (8, −65) y de acceso a la ciudad
(8, 385,5) usan el modelo de troncos `wooden_bridge.glb` facilitado por el
usuario: arco sencillo, corteza y extremos irregulares, sin barandillas ni
pilares. Miden 18 × 2,2 m, frente a los 30 × 3,2 m anteriores. El arco termina
en la ribera seca y mantiene espacio para la barca con su remero.
El perfil de `assets/models/environment/river_bridges/profile.json` alimenta
tanto el generador Blender `tools/blender/create_river_bridges.py` como las
colisiones y alturas de apoyo de `RiverBridges.gd`. El generador repite los
troncos originales para conservar un diámetro natural, en lugar de estirar
todo el modelo. Troncos y vigas comparten un material con los mapas de corteza
originales a 1.024 px, mipmaps y compresión GPU. La atribución CC-BY de askei
está en `assets/models/environment/river_bridges/LICENSE.md`.

La navegación conduce a las rampas y a la franja central. Los vados físicos
siguen bajo la estructura; las indicaciones de navegación junto a los bordes
abiertos no crean barreras físicas ni alteran la profundidad del río. La ribera
se extiende a seis metros por lado para suavizar su unión con el terreno,
con tierra, grava fina y grupos de vegetación.

La carretera utiliza el lecho del terreno bajo los puentes, sin proyectarse
sobre sus cubiertas. La regresión comprueba los vértices de la carretera real,
además del paso de la cápsula y del bote con su remero animado.

`RiverBridgeRegression` compara el modelo exportado con las colisiones, cruza
con la cápsula real y con ambos navegadores de bots y comprueba el hueco bajo
el puente. Las tomas `puente-pueblo`, `puente-paso`, `puente-ciudad`,
`rio-pueblo` y `rio-bosque` permiten revisar el conjunto; usar el mundo completo
para detectar interferencias con árboles, farolas y contenedores existentes.
`RiverMouthRegression` comprueba la marca de arena mojada en el GLB importado.
`ForestRegression`, con renderizador, compara los píxeles del fondo fluvial
y de la playa sumergida y conserva la comprobación del borde seco bosque/playa.
