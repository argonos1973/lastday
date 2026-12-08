# Velero Esperanza

El balandro de 7,2 m lleva mayor, foque y una caña con extensión. Está amarrado
en el lado norte del muelle del continente, cerca de **x 512,5 / z 685,2**.
Admite **un patrón y tres pasajeros**.

## Controles

El crucero grande comparte el aparejo del Esperanza. Desde la pasarela del
muelle, **J** permite elegirlo aunque la lancha de remos esté más cerca.
Con el barco casi parado, **G** echa o leva el ancla y **B** ocupa una de
las dos literas. **K** abre la bodega: doble clic o arrastrar para trasladar
objetos entre el inventario y los 24 espacios de carga (600 kg en total).
**Y** suelta el remolque o vuelve a atar un bote vacío cercano. **J** pasa
del timón al auxiliar atado y lo suelta; tras remar de vuelta al crucero
parado, **J** regresa al timón libre y **Y** recoge el bote. El auxiliar
es una barca del juego con remos, ocupación y posición persistentes.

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
escota, así que conviene hacerlo con rumbo libre o mar abierto. Las armas y
las herramientas siguen sin poder empuñarse a bordo.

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

Los bots pueden reservar el velero, preparar agua, embarcar y navegar a las
islas. Comprueban el espacio para salir de la costa, ciñen con bordadas y
escogen una aproximación al muelle que puedan recorrer a vela. Desembarcan,
conservan la reserva durante la visita y liberan el barco al volver.
El presupuesto de agua tiene en cuenta la menor velocidad con brisa floja.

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
`tools/audio/build_sailing_audio.py` genera los sonidos de
`assets/audio/sailing/`; `SOURCES.json` registra sus fuentes.

Desde la raíz del proyecto:

```sh
export TMPDIR=/Volumes/copia/Temporales/lastday_tmp
GODOT_SAIL=work/godot4.7/Godot.app/Contents/MacOS/Godot
"$GODOT_SAIL" --headless --path . --check-only --script scripts/Main.gd
"$GODOT_SAIL" --headless --path . --script tools/debug/SailboatRegression.gd
"$GODOT_SAIL" --path . --script tools/debug/SailboatRegression.gd -- --render
"$GODOT_SAIL" --headless --path . --script tools/debug/BotBoatRegression.gd -- --sail
"$GODOT_SAIL" --headless --path . --script tools/debug/BotBoatRegression.gd -- --sail --light-wind
```

La prueba gráfica necesita un renderizador y una salida de audio reales.
Captura las cuatro plazas en ambas bandas, ambas posturas y todo el recorrido
del timón, verifica el panel, las cámaras, la estela y el mezclador.
Escribe sus imágenes en `build/tmp/sailboat/`.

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
