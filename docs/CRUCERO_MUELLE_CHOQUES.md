# Crucero, embarcadero y contactos entre botes

Implementación en `perf/montana-personajes-pausas` (9 de diciembre de 2026).

## Cambios visibles

- El **Aurora** lleva un casco propio de 15,1 m modelado en Blender con la proa
  cerrada. Conserva el mástil, el foque y la mayor animados del balandro.
  Consulta [Veleros Aurora y Esperanza](VELERO.md) para pescar, cocinar y
  ocultar el panel de viento.
- Casco de madera, obra viva roja, línea de flotación clara, guardamancebos laterales, cabina clara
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
  cubierta de proa. Se puede entrar en el camarote y llegar a las literas de pie.
- La dimensión del crucero es **15,1 × 4,55 m**; frente al bote de remos de
  **5,3 m** la relación de eslora es **2,85:1**. La altura útil interior es de
  unos **3 m** en el pasillo.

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

**Autoría:** el casco, el hueco de la entrada y el techo son geometría de
`sloop_deckhouse.glb`. Si cambian las secciones en `tools/blender/aurora_hull.py`,
actualiza también los perfiles de `LargeSailboat.gd` y regenera los herrajes:

```bash
blender --background --factory-startup --python tools/blender/create_sloop_deckhouse.py
blender --background --factory-startup --python tools/blender/create_sailing_details.py
"$GODOT" --headless --path . --import
```

Valida el paso, la altura de la cabeza y el apoyo de las manos y los pies en
Godot. Los esquemas fuera del motor no sustituyen esas capturas.

**No desplegar desde estas pruebas.** Revalidar en Godot con un cliente local
y en servidor dedicado antes de publicar la rama.
