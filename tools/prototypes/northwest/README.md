# Terrain3D: sierra, cordilleras e islas

Este es un proyecto de autor separado del juego. Usa Godot 4.7 y Terrain3D
1.1.0 en `addons/terrain_3d/` (incluidos los pinceles `terrain3.exr` y
`terrain4.exr`). Para abrir las escenas, conserva en `demo/assets/textures/`
las parejas `*_alb_ht.png` y `*_nrm_rgh.png` de Ground037 y Rock023 de la
demo de Terrain3D (ambientCG, CC0). El juego usa sus propias texturas.
Ni el cliente ni el servidor necesitan instalar el complemento.

## Editar

Desde la carpeta principal del juego, en una copia nueva:

```sh
export TMPDIR=/Volumes/copia/Temporales/lastday_tmp
G="$PWD/work/godot4.7/Godot.app/Contents/MacOS/Godot"
A="$PWD/tools/prototypes/northwest"
"$G" --headless --path "$A" --import
"$G" --headless --path "$A" --script res://Sculpt.gd -- --sculpt
"$G" --headless --path "$A" --script res://Ranges.gd -- --sculpt
```

`--sculpt` crea las regiones y el primer horneado. No lo repitas sobre
regiones existentes. Para probar otra variante de las cordilleras sin tocar
el trabajo del editor, usa `--sculpt --output=/ruta/nueva` y pasa la misma
ruta al hornear. Las regiones locales no se incluyen en Git: conserva una
copia de las que edites a mano.

- `Sierra.tscn`: macizo noroeste, cuatro regiones en `data/`. Se protegen
  la carretera, la meseta y el manantial.
- `Ranges.tscn`: las 69 cumbres restantes, 195 colinas y cinco islas en
  `output/mountains/regions/`. Son 20 regiones organizadas como un atlas,
  no como un mapa continuo. Busca el centro X/Z redondeado o el nombre de
  la isla en `output/mountains/atlas.tsv`. Cada paso en el atlas equivale
  a una muestra local, no a un metro del mundo.
- Pinta con Suelo (0) y Roca (1), sin agujeros ni material AUTO. Esculpe
  solo las laderas libres. El horneado rechaza cambios de altura en puntos
  protegidos, colinas suaves e islas. Las islas conservan la costa de
  `islands.tres`, los caminos, los desembarcos y las plataformas.

Guarda los cambios de Terrain3D y vuelve a leer las regiones del disco:

```sh
"$G" --headless --path "$A" --script res://Sculpt.gd -- --bake
"$G" --headless --path "$A" --script res://Ranges.gd -- --bake
```

`Reference.res` y `RidgeReference.res` son las mediciones originales, no
resultados del horneado. Para reconstruir la segunda, ejecuta
`game/RidgeReference.gd` sobre el juego procedural importado de `0b2a8654`,
con la ruta absoluta de un fichero nuevo como argumento tras `--`.
No uses el resultado de una pasada como fuente de la siguiente.

## Probar e integrar

Con el juego principal ya importado, prueba el atlas sin sustituir recursos:

```sh
P=$(python3 "$A/stage.py" --ranges-dir "$A/output/mountains")
"$G" --headless --path "$P" --script res://tools/debug/MountainRidgeRegression.gd
"$G" --headless --path "$P" --script res://tools/debug/EastCoastRegression.gd
"$G" --headless --path "$P" --script res://tools/debug/EastCoastRegression.gd -- --cover-only
"$G" --headless --path "$P" --script res://tools/debug/ServerWorldRegression.gd
"$G" --path "$P" --script res://tools/debug/AlpineForestRegression.gd
"$G" --path "$P" --script "$A/game/Compare.gd" -- --ranges --client-visuals --noon \
  --stills-only --preview-output="$P/build/tmp"
```

Para medir el recorrido por el interior, el valle y la Aguja, cambia
`--stills-only` por `route --repeat`. Con la ventana visible y sin
`--fixed-fps`, se guardan `route.json` y `route-2.json`, con 240 fotogramas
por tramo. Compara las dos versiones con la misma herramienta: al cambiar
de isla hay que actualizar el bosque antes de capturar la imagen.

Para probar el macizo usa `--bake-dir "$A/output"` en vez de `--ranges-dir`
y ejecuta `game/Agreement.gd` con `--path "$P"`.

Integra siempre juntas las alturas y las mallas del mismo horneado:

| Origen | Ficheros | Destino bajo `assets/models/environment/` |
| --- | --- | --- |
| `output/mountains/` | `heights.res`, `meshes.res` | `mountains/` |
| `output/` | `heights.res`, `massif.res` | `northwest/` |

El dedicado solo lee las alturas y las colisiones. En tierra firme, las
mallas y los `HeightMapShape3D` comparten la diagonal. En las islas la
diagonal es la inversa: `heights.res` incluye las caras exactas del suelo
para no cargar la biblioteca visual. Si cambia el terreno costero, regenera
el mapa con `python3 tools/web/generate_coast_map_features.py`.
