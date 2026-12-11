# Velero Esperanza

El balandro de 7,2 m lleva mayor, foque y una caña con extensión. Está amarrado
en el lado norte del muelle del continente, cerca de **x 512,5 / z 685,2**.
Admite **un patrón y tres pasajeros**.

## Controles

El crucero de 15,1 m se llama **Aurora**; el balandro pequeño conserva el
nombre **Esperanza**. El Aurora lleva una rueda de timón, camarote habitable,
dos literas, cocina y bodega. Desde la pasarela del
muelle, **J** permite elegirlo aunque la lancha de remos esté más cerca.
El patrón puede echar o levar el ancla con **G**, tanto al timón como caminando
por el barco. Para echarla hay que bajar de 0,5 m/s y tener entre 0,8 y 12 m
de fondo en la proa; aparece un aviso si la velocidad o la profundidad lo impiden.
La cadena sale por el rodillo de proa, el ancla baja al fondo y permanece fija
mientras el casco se balancea. **F**, **B** o **D**, junto a una litera libre,
permiten acostarse si el barco está parado o fondeado; **B/D** despiertan.
**K** abre la bodega: doble clic o arrastrar para trasladar
objetos entre el inventario y los 24 espacios de carga (600 kg en total).
**Y** suelta el remolque o vuelve a atar un bote vacío cercano, también mientras
el patrón camina por cubierta. Ambos barcos deben ir a menos de 0,5 m/s.
La cuerda solo se dibuja mientras existe un auxiliar amarrado. **Mayús+J** pasa
del timón al auxiliar atado y lo suelta; tras remar de vuelta al crucero
parado, **Mayús+J** regresa al timón libre y **Y** recoge el bote. El auxiliar
es una barca del juego con remos, ocupación y posición persistentes.

En el Aurora, **E** deja la rueda para caminar. Se rodea el pedestal por un
lado y se avanza por el centro de la bañera hasta el camarote. El personaje
se agacha automáticamente en la entrada y mantiene esa postura dentro del
camarote, también al despertar. Los escalones a
ambos lados de esa entrada dan acceso a las cubiertas laterales y a proa.
Para volver a gobernar hay que acercarse a la rueda y pulsar **E**.

On Aurora, **J** equips an item from a shoulder, and the inventory's **Use**
action equips the selected item. Using equipment at the wheel releases the helm
before equipping it. **Right mouse** aims, **left mouse** fires, and **R** reloads
an equipped firearm. **S** changes the sitting/prone posture; movement or **E**
gets up without returning to the wheel. Drinking preserves seated and crouched
postures and shows the bottle in the animated hand to other players.

**Shift+R** raises or lowers Aurora's sails, including while walking on deck.
The cruiser starts with its sails lowered, and anchoring lowers them.
After weighing anchor, raise the sails to resume sailing. This choice is saved
and synchronized with other players. With no firearm equipped, **R** controls
automatic sail trim. The instrument panel keeps the sail, tow, anchor,
and cabin controls visible.

La tabla y el izado automático siguientes corresponden al balandro Esperanza:

| Tecla | Acción |
| --- | --- |
| **F**, desde tierra cerca del casco | Subir al timón si está libre, o a una plaza de pasajero |
| **Flechas izquierda/derecha** | Gobernar con la caña |
| **Flechas arriba/abajo** | Cazar / aflojar la escota |
| **R** | Activar o desactivar el trimado automático |
| **E**, siendo patrón | Ceder el timón; con las cuatro plazas ocupadas, intercambiar puesto con el primer pasajero |
| **E**, siendo pasajero | Tomar el timón libre |
| **F**, a bordo | Desembarcar cuando existe una salida segura a tierra |
| **D** | Dormir o despertar a bordo |
| **1–6** | Usar las vistas de cámara existentes |

Para empezar, sube con **F**, activa **R** y gobierna con las flechas. Las velas se
izan al ocupar el timón. El indicador muestra la velocidad, el viento aparente,
la escora y el trimado. El sector rojo señala el rumbo demasiado cercano al
viento: para avanzar hacia barlovento hay que hacer bordadas.

Los personajes cambian de banda y compensan la escora automáticamente. El
patrón sujeta la caña y la escota; los pasajeros usan los apoyos de la bancada.
Las manos siguen los mandos durante todo el recorrido del timón y los pies
mantienen contacto con la bañera.

Las velas se recogen cuando queda libre el timón. Un barco vacío queda
amarrado. En este velero se navega sentado; los bots siguen utilizando las
barcas de remo para pescar de pie.

## Comer y beber a bordo

Se puede comer, beber y curarse desde el inventario sin soltar la plaza,
tanto en el timón como de pasajero. Al usar un alimento, una botella o un
botiquín, el personaje suelta los mandos con la mano izquierda unos segundos
y se lleva la mano a la boca; la derecha sigue en la caña o la escota.
Mientras dura el trago o el bocado el barco no responde a la caña ni a la
escota, así que conviene hacerlo con rumbo libre o mar abierto.
Esperanza keeps its seated sailing controls; Aurora allows weapons and tools
after leaving its wheel.

En el Aurora también se puede comer y beber caminando por cubierta o dentro
del camarote. En el camarote se mantiene el cuerpo agachado durante el bocado
para no atravesar el techo. Las latas cerradas necesitan un cuchillo o hacha
en el inventario: el primer **Comer** abre una lata y el siguiente consume
una porción. No hace falta empuñar la herramienta mientras se ocupa el timón.

In Aurora's cabin, **F**, **B**, or **D** starts resting at a free bunk.
**B/D** wakes the character onto the cabin aisle, still crouched below the roof.
If sleep and energy were already full, resting continues until interrupted;
otherwise, reaching full rest wakes the character automatically.

## Viento, mar y sonido

El viento parte de la meteorología de la sesión y cambia gradualmente.
La simulación mantiene una brisa media de 4,2–12 m/s, con ráfagas, para que
las travesías sigan siendo posibles. La mayor y el foque generan sustentación
y arrastre a partir del viento aparente. La orza se retrae en poca profundidad.
Si el casco queda apoyado contra un bajo fondo y ni la caña ni la vela consiguen
sacarlo, la tripulación tarda unos segundos en apartarlo lentamente hacia agua
más profunda; esa maniobra solo sirve para desvarar y no sustituye a la vela.

El casco, sus ocupantes y la cámara siguen la superficie de agua renderizada.
La estela, la espuma y las salpicaduras acompañan el movimiento; las máscaras
del agua mantienen seca la bañera. El sonido responde al viento, la velocidad,
las velas que flamean, las trasluchadas y los golpes de ola, con crujidos y cabos
que suenan de forma ocasional.

## Bots, guardado y multijugador

Los bots usan las barcas de remo para las expediciones y la pesca; los
veleros están reservados para los jugadores. Los modos de regresión
`--sail` habilitan el velero solo en su entorno de prueba para conservar
la verificación del piloto automático, las bordadas y el presupuesto de agua.

El servidor controla navegación, asientos y acciones. Un pasajero no puede
gobernar ni quitarle el puesto al patrón. Las desconexiones liberan la plaza
y conservan el punto de embarque propio de cada personaje.

El guardado local recupera al patrón o al pasajero en su puesto. Los viajes
de bots conservan inventario, reserva y controles. El guardado dedicado
conserva los personajes mediante la identidad persistente del jugador,
sin reutilizar identificadores temporales de conexión como plazas.

## Autoría y verificación

Los generadores de Blender son `tools/blender/create_sailboat.py` y
`tools/blender/create_sailing_poses.py`. Exportan `assets/models/props/sailboat.glb`
y `assets/animations/sailing.glb`. Las posturas se adaptan al esqueleto Mixamo
real; Godot resuelve el contacto final de manos y pies.
`tools/blender/create_sloop_deckhouse.py` genera la cubierta y el camarote del
Aurora en metros finales, con paredes y literas que siguen el estrechamiento
del casco. El casco y los suelos conservan madera natural, con remates de iroko;
el camarote es marfil y la cubierta exterior tiene acabado antideslizante claro.
`-- --save-blend --render` guarda `aurora.blend` y `aurora-blender.png` en
`build/tmp/aurora-preview`; `--preview-output=<directorio>` cambia ese destino.
El piso interior está en
y=0,60; la bañera, en y=0,68. `LargeSailboat` comparte esos perfiles y limita
el paso por muebles, mástil, pedestal y ancla. El ajuste de la animación de
marcha usa el plano del casco renderizado, incluido su balanceo.
Las escotas se calculan desde la botavara y el foque animados y pasan por los
herrajes del techo antes de bajar a los winches. Las barandillas se dibujan
como una sola malla y las cuerdas conservan su malla mientras sus puntos no
cambian. El acabado reutiliza la textura de madera existente con mipmaps,
sin cargar otra copia de 2k. La cadena alterna eslabones en un único MultiMesh.

`tools/blender/import_dock_pier.py` reconstruye las pasarelas y la rampa corta
que une los tablones bajos con la galería. Sus superficies visibles y de
colisión coinciden. La consulta de inmersión considera secos los pies que
ya están por encima del agua, aunque debajo del embarcadero haya mar profundo.

`tools/audio/build_sailing_audio.py` genera los sonidos de
`assets/audio/sailing/`; `SOURCES.json` registra sus fuentes.

Desde la raíz del proyecto:

```sh
export TMPDIR=/Volumes/copia/Temporales/lastday_tmp
GODOT_SAIL=work/godot4.7/Godot.app/Contents/MacOS/Godot
"$GODOT_SAIL" --headless --path . --check-only --script scripts/Main.gd
"$GODOT_SAIL" --headless --path . --script tools/debug/SailboatRegression.gd
"$GODOT_SAIL" --path . --script tools/debug/SailboatRegression.gd -- --render
"$GODOT_SAIL" --headless --path . --script tools/debug/CruiserRegression.gd
"$GODOT_SAIL" --path . --script tools/debug/CruiserRegression.gd -- --actions
"$GODOT_SAIL" --path . --script tools/debug/CruiserRegression.gd -- --helm-preview
"$GODOT_SAIL" --path . --script tools/debug/CruiserRegression.gd -- --cabin-preview
# Run these in separate terminals; wait for CRUISER_NETWORK_READY before the client.
"$GODOT_SAIL" --headless --path . --script tools/debug/SailboatRegression.gd -- --cruiser --net-server
"$GODOT_SAIL" --headless --path . --script tools/debug/SailboatRegression.gd -- --cruiser --net-client
"$GODOT_SAIL" --headless --path . --script tools/debug/EastCoastRegression.gd -- --dock-only
"$GODOT_SAIL" --headless --path . --script tools/debug/BotBoatRegression.gd -- --sail
"$GODOT_SAIL" --headless --path . --script tools/debug/BotBoatRegression.gd -- --sail --light-wind
```

La prueba gráfica necesita un renderizador y una salida de audio reales.
Captura las cuatro plazas en ambas bandas, ambas posturas y todo el recorrido
del timón, verifica el panel, las cámaras, la estela y el mezclador.
Escribe sus imágenes en `build/tmp/sailboat/`.

La regresión del Aurora compara las zonas caminables con rayos contra el GLB
exportado, además de comprobar la cocina, literas, bodega, remolque y guardado.
Sus modos gráficos verifican las manos en la rueda, varios ciclos de **E**,
el apoyo de los pies, la cabeza contra el techo exportado y ambas almohadas.
También comprueban las escotas durante las dos amuras, **G** desde el camarote,
el contacto del ancla con el fondo, su recogida y el estado enviado al cliente.
Comprueban además el menú real **Comer**, las cantidades al abrir latas,
la mano en la boca sin levantar el cuerpo, **Mayús+R**, el amarre con **Y**
desde cubierta y la desaparición de la cuerda al recibir el estado remoto.
La prueba de posición del camarote envía coordenadas de caminata al servidor,
incluido el barco fondeado, antes de solicitar la litera.

La prueba ENet de `SailboatRegression.gd` usa el puerto local 15574. Arrancar
un proceso con `-- --net-server`, esperar `SAIL_NETWORK_READY` y lanzar tres
procesos con `-- --net-client`, `-- --net-client --crew` y
`-- --net-client --legacy`. Los cuatro deben terminar con
`SAIL_NETWORK_ERRORS=0`. Cubre intercambio de timón, controles exclusivos del
patrón, desconexiones, estados atrasados y clientes costeros antiguos.

La compatibilidad se comprueba con `RowboatRegression`, `WolfBoatRegression`,
`RowboatNetworkRegression` (patrón, observador y unión tardía, con `--two-boats`
y `--wolf`), `EastCoastRegression` (normal, `--homestead` y
`--render --sea-trial`), los modos existentes de `BotBoatRegression`,
`BotTripWaterRegression`, `SavePositionRegression`, `RifleGripRegression`
y `WaterQueryPerformanceRegression`, además de `WaterFishRegression`,
`InventoryWaterCraftRegression` y `NavNativeRegression`. El ensayo de persistencia del servidor
debe usar almacenamiento de prueba: su modo normal conserva y reemplaza
temporalmente el archivo de guardado dedicado.
