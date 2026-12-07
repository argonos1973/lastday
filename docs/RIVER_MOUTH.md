# Desembocadura: continuidad y coste de render

La salida oriental del lago desemboca en el mar sin el rectángulo de otro
color que aparecía al cruzar la playa. El cauce se abre entre X=474 y X=504,
de 16 a 30 m de anchura. El fondo navegable conserva 2,40 m de profundidad.

## Superficies y terreno

- `RiverMouth` define la apertura, el lecho y las orillas para la geometría,
  la colisión importada, las consultas de profundidad y la espuma de costa.
  Las orillas enlazan con la playa a lo largo de cinco metros.
- Río y mar comparten material. La corriente pierde intensidad durante los
  últimos 34 m y el color se difunde hasta 48 m mar adentro. El lago conserva
  su material y su reflejo independientes.
- Las dos filas que se encuentran en X=498,3 permanecen al nivel medio del
  agua. `SeaSwell.SurfaceSampler` respeta la misma transición para que casco,
  pasajeros y cámara sigan la superficie visible.
- El lecho pasa de grava a la misma arena y normales de la playa. La humedad
  de las dos mallas sigue la distancia a la orilla. Bajo la playa importada
  se retira la superficie duplicada y su colisión queda por debajo.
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
touch assets/models/environment/east_coast/estuary_mainland.glb \
      assets/models/environment/east_coast/estuary_mainland_physics.glb \
      assets/models/environment/east_coast/estuary_sea.glb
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
