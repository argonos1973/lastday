# Integración — LargeSailboat.gd

Archivo nuevo: `scripts/LargeSailboat.gd` (clase que extiende `scripts/Sailboat.gd`).
Repo: `argonos1973/lastday`, rama `perf/montana-personajes-pausas`, HEAD `2ea2aae`.
No se toca `Sailboat.gd`, `Rowboat.gd` ni `EastBoat.gd`.

## 1. Darlo de alta en el mundo (EastCoast.create)

En `scripts/EastCoast.gd`, junto al sloop (`create()`, L364-378, `boats["eastsail"]`):

```gdscript
var large = load("res://scripts/LargeSailboat.gd").new()
large.name = "EastLargeSailboat"
large.boat_id = "eastlarge"
large.position = large.LARGE_BERTH
large.rotation.y = PI / 2
boats["eastlarge"] = large
world.add_child(large)
```

`LARGE_BERTH` propuesto: `(525.0, .065, 690.0)`. **Verificar antes de
mergear:** la profundidad allí debe ser >= 1,5 m (`world.get_sea_depth_at`)
y no debe chocar con el sloop (`BERTH (512.5, .065, 685.15)`) ni con el
muelle (`PIER (509, 0, 690)`). Si es somero, mover el amarre hacia +X
(mar abierto) hasta que `contains_hull_at()` pase.

## 2. Bots

Al registrarlo en `world.east_boats`, `BotBoatTravel._pick_boat` ya lo ve
como un barco más (usa ese diccionario). Su `passage_speed_estimate()`
es algo más lento que el sloop (0,9–2,0 m/s frente a 1,0–2,2), así que
los bots presupuestan más sed para la travesía — correcto, es más lento.
No hace falta tocar `BotBoatTravel.gd`. Ojo: un bot que lo reserve con
gente durmiendo a bordo no puede (ver `reserve_for_bot()`).

## 3. Acciones del jugador (request_action)

Nuevas acciones, ya cableadas en `LargeSailboat.request_action()`:
`anchor_down`, `anchor_up`, `tow_release`, `sleep`, `wake`, `hold_open`.
Hay que añadirlas a la UI de interacción del barco (la que hoy ofrece
`enter` / `helm` / `trim` en el sloop). El remolque se ata desde código
o desde una acción de interacción con el bote: `large.tow_boat(bote)`.
La bodega se consulta con `list_hold()` y se usa con
`store_item(item)` / `take_item(nombre, cantidad)`.

## 4. Física: límite conocido

`Sailboat.simulate()` usa las constantes del sloop (`MASS 950`,
`TOP_SPEED 7,0`, `HULL_SPEED 3,6`). GDScript no permite redefinir una
`const` del padre, así que `LargeSailboat` aplica su masa/velocidad como
límites post-paso (`_apply_large_boat_limits()` en `_physics_process()`:
tope 6,2 m/s, menos con carga/remolque, y posición fija con el ancla).
Para una física nativa completa, convertir en `Sailboat.gd` esas
constantes en `var` y asignarlas en `_ready()` del hijo. Sin eso el
barco navega bien, pero la inercia/escora siguen siendo las del sloop.

## 5. Pendiente (TODO en el código)

- **TODO MODEL**: no existe modelo 3D de velero grande; se reutiliza
  `sailboat.glb` escalado x1,6. Hace falta un modelo propio
  (`res://assets/models/props/large_sailboat.glb`) con camarote.
- **TODO SLEEP-API**: no se verificó API de sueño del superviviente
  (solo `actor.get("is_sleeping")`). Conectar la recuperación real en
  `_apply_sleep_recovery()`.
- **TODO COOKING-API**: no se encontró sistema de cocina; `use_galley()`
  solo valida la estación.
- **TODO WEATHER-API**: `is_sheltered()` / `shelter_factor()` son la
  interfaz para que lluvia/frío no afecten dentro del camarote.
- **Tests**: añadir a `tools/debug/SailboatRegression.gd` un modo para
  el grande (bodega llena/vacía, ancla en fondo > 12 m, remolque y
  rotura de cuerda a > 18 m, dormir en litera fondeado o navegando) y a
  `tools/debug/BotBoatRegression.gd` una travesía con `eastlarge`.
  Nada de esto se ha ejecutado: el código se revisó solo por web/API.
