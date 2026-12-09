# Crucero, embarcadero y contactos entre botes

Implementación en `perf/montana-personajes-pausas` (9 de diciembre de 2026).

## Cambios visibles

- El **crucero grande**, no el balandro pequeño de 7,2 m, genera ahora su propio casco de 15,1 m
  de eslora y perfil suavizado desde `LargeSailboat.gd`. Se sigue reutilizando el mástil,
  el foque y la mayor animados del balandro, y la cubierta/camarote existente de la
  embarcación grande. No hay que ejecutar Blender ni regenerar el GLB para ver el casco.
- Casco blanco, obra viva roja, pinstripe clara, guardamancebos laterales, cabina clara,
  y franja roja en la parte baja de ambas velas. La tela conserva su curvatura, flameo y
  recogida de velas; el diseño rojo solo se aplica al crucero.
- El timonel **gobierna de pie** en el cockpit, con los pies a nivel del suelo, las manos
  siguiendo la rueda y sin usar la postura sentada `CrewPort`. Las literas, el camarote,
  el paseo por cubierta y las tres plazas de tripulación conservan sus rutas.
- Al pulsar **E** se suelta la rueda; el personaje camina por la bañera (evitando los
  bancos), cruza la compañía, baja por escalones a la sala, puede cocinar y dormir
  en las dos literas. Se liberan los IK de las manos al levantarse. La cámara
  sigue al personaje y mantiene una distancia corta dentro del camarote.
- Para retomar el timón con **E** hay que estar físicamente junto a él. El servidor
  consulta la posición actual del personaje, no la última posición del patrón
  cuando se levantó. El despertar deja al superviviente en el pasillo de la litera.
- La cubierta dispone de un acceso continuo hacia los pasillos laterales y la
  cubierta de proa. La ruta de compañía conserva el techo bajo y obliga a
  agacharse únicamente en el tramo indicado.
- La dimensión del crucero es **15,1 × 4,55 m**; frente al bote de remos de
  **5,3 m** la relación de eslora es **2,85:1**. La altura útil interior es de
  unos **2,3 m**. No hace falta alargar el barco: los problemas eran postura,
  pasillos y representación de la cabina.

## Embarcadero

El jugador real usa ahora `floor_snap_length = 0.45`, el mismo margen de contacto
que la cápsula de `EastCoastRegression.dock_access`. Mantiene la adherencia en
las juntas y en el cambio de pendiente de la rampa **sin crear un piso invisible
sobre el agua**. No evita una caída voluntaria fuera de los bordes.

## Choque de embarcaciones

`Rowboat.simulate()` y `Sailboat.simulate()` integran los desplazamientos en
subpasos de hasta 0,24 m (máximo 24 subpasos), resuelven contacto en cada tramo
y recalculan la velocidad para aplicar inmediatamente el choque. La geometría
de contacto mantiene las cápsulas al nivel de flotación; las barcas grandes
aplican su masa distinta. Se conserva la separación ponderada por masa, el
rebote ligero, el par de giro, la reacción contra boyas y las restricciones por
aguas poco profundas y muelles. Ambos barcos registran el impacto. El cálculo
se realiza en la autoridad; los clientes usan la sincronización de siempre.

## Regresiones y previews reales en Godot

Desde la raíz del proyecto, con Godot 4.x y los assets importados:

```bash
GODOT=/ruta/al/binario/godot

# Pruebas automáticas de la cápsula en el muelle y sus pasarelas.
"$GODOT" --headless --path . --script tools/debug/EastCoastRegression.gd

# Contacto de velero-bote, bote-bote y velero-boya.
"$GODOT" --headless --path . --script tools/debug/SailboatRegression.gd

# Timonel de pie, cabina, literas, remolque, colisiones y guardado.
"$GODOT" --headless --path . --script tools/debug/CruiserRegression.gd

# Vistas del crucero completo: babor, proa, popa, cubierta, escaleras, literas.
"$GODOT" --path . --script tools/debug/EastCoastPreview.gd -- velero-crucero

# Vistas del embarcadero real y sus accesos.
"$GODOT" --path . --script tools/debug/EastCoastPreview.gd -- muelle-preview

# Instantes antes/después de choque entre el crucero y un bote.
"$GODOT" --path . --script tools/debug/EastCoastPreview.gd -- choques-preview

# Personaje realmente erguido en la rueda, con contacto IK de manos.
"$GODOT" --path . --script tools/debug/CruiserRegression.gd -- --helm-preview

# Habitabilidad: escalera, camarote, galley, literas y almohadas.
"$GODOT" --path . --script tools/debug/CruiserRegression.gd -- --cabin-preview
```

Las galerías escriben `res://outputs/coast/preview-*.png`; las tomas de los
personajes se guardan en la misma carpeta. Se puede cambiar la ubicación con
`--preview-output=/ruta` en la galería. Las previews necesitan renderizador
gráfico y los GLB del proyecto descargados correctamente (Git LFS).

**Apertura visual del acceso al camarote:** el GLB original tenía el
mamparo delantero de una sola pieza. En ejecución, el shader
`shaders/cruiser_coaming_passage.gdshader` recorta el acceso sobre el material
de esmalte claro para que el personaje no atraviese una pared visible.
También se ha corregido la geometría fuente
`tools/blender/create_sloop_deckhouse.py` para que una futura exportación
lleve la apertura modelada. **La reexportación se recomienda**, pero ya no
es requisito para probar el recorrido de esta rama. Para consolidarla:

```bash
blender --background --factory-startup --python tools/blender/create_sloop_deckhouse.py
git add assets/models/props/sloop_deckhouse.glb
```

El nuevo casco se genera directamente en Godot y no necesita exportación.
El recorte de la puerta se aplica al GLB actual con shader; aun así,
validar visualmente el paso y las manos/los pies del personaje en el motor.
Los esquemas fuera de Godot no sustituyen esas capturas.

**No desplegar desde estas pruebas.** Revalidar en Godot con un cliente local
y en servidor dedicado antes de publicar la rama.
