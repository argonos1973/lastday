# CQB de los bots — combate en espacios cerrados

Sistema de adaptación del combate de los supervivientes IA a interiores:
viviendas, edificios urbanos de varias plantas, torres, estación y tiendas.
No es un segundo planificador ni un motor de navegación: es una **capa de
modulación** sobre la cascada reactiva existente en `SurvivorBotManager`,
implementada en `scripts/bot_ai/BotCQB.gd` siguiendo la arquitectura modular
de `scripts/bot_ai/`.

## Principio de diseño

Los bots son supervivientes que valoran su vida, no soldados. El CQB:

- **Reutiliza** la percepción escalonada, la cobertura balística, la
  inteligencia de enemigos (`_foe_mem`), los waypoints interiores 3D y la
  retirada ya existentes. No duplica sistemas: la búsqueda del enemigo
  perdido sigue siendo la investigadora legítima; la alerta CQB solo cubre
  el ruido interior sin dueño.
- **Nunca atraviesa geometría**: los destinos (salida, escondite,
  aproximación) se enrutan con `_move_bot_towards` y los waypoints
  interiores exactos — puertas, escaleras y rellanos reales.
- **Es una interrupción temporal**: sin pistas frescas el estado muere por
  inanición (`decay`) y el bot retoma su vida. Las emergencias vitales
  (hipotermia, hemorragia, sueño letal, agua profunda) lo interrumpen de
  forma natural porque la cascada las resuelve antes que el combate.

## Estados (`b["_cqb"]["state"]`)

| Estado | Significado |
|---|---|
| `""` | inactivo — sin coste ni efecto |
| `alert` | amenaza oída/comunicada dentro, sin contacto visual |
| `engage` | contacto visual en interior — enfrentamiento adaptado |
| `search` | desplazamiento hacia la última posición conocida interior |
| `withdraw` | ruptura de contacto hacia el exterior por rutas válidas |
| `hide` | ocultación interior en silencio (desarmado/herido/prudente) |
| `hold` | defensa de una posición interior (valiente, acorralado) |

## Percepción realista

- **Atenuación acústica** (`hearing_mult`, analítica, sin raycasts):
  muros ×0,45, cerramiento interior/exterior ×0,75, puerta cerrada en el
  camino ×0,7 y losa entre plantas ×0,48 por planta de separación. Se aplica
  en `notify_sound_event` (radio efectivo) y en `_can_bot_hear_actor`
  (pasos/carreras de fauna y actores).
- **Sin wallhack**: la posición exacta solo la fija la vista. Las pistas
  auditivas se almacenan con error disperso ±3-22 m y confianza rebajada
  desde `_ai_note_foe_intel`. La aproximación sin visual
  (`_bot_pursue_foe` → `_bot_foe_estimated_pos`) usa la última posición
  conocida con su error — jamás la posición viva del nodo oculto. Sin
  ninguna pista el bot se detiene a la escucha en vez de cargar a ciegas.
  Las maniobras defensivas se calculan contra `_bot_threat_perceived_pos`.
- **Escucha diurna**: las pistas auditivas ya no son exclusivas de la noche;
  de día también alimentan la inteligencia difusa (la vigía nocturna sigue
  siendo nocturna).

## Adaptación del combate interior

- **Velocidad**: avance deliberado 3,2 m/s sin visual (limpieza de espacio
  no controlado), 5,6 m/s con visual, 5,0 m/s en retirada.
- **Paso lateral de combate** acotado a 1,05 m en estancias (2,4 m en campo
  abierto atravesaba tabiques).
- **Espacio para el arma larga**: por debajo de 2,1 m un fusil no tiene
  recorrido — si el bot lleva filo, pelea a cuerpo.
- **Sectores de búsqueda** apretados a 4 m en interior (9 m fuera) y
  siempre a paso táctico.
- **Retirada interior**: sale por las puertas hacia el exterior en la
  dirección contraria a la amenaza; si la amenaza corta la salida, el bot
  se oculta en un rincón que rompe la línea de visión (o defiende la
  posición si es valiente y está armado). Escondites y salidas se cachean
  unos segundos — nada de raycasts masivos por tick ni oscilación de
  decisiones.
- **Alerta por ruido interior**: arma en mano, orientación a la pista,
  agachado si es prudente, investigación lenta solo si es valiente. Los
  pasos de aliados, equipo y treguas vigentes no disparan la alerta.

## Sondeo del entorno (`probe`)

El sondeo interior/exterior es **analítico** (envolventes de casas, edificios
urbanos, tiendas, torres, estación, tiendas de campaña y sus variantes de
varias plantas) — sin raycasts por tick. Se cachea 0,5 s **con invalidación
por posición**: si el bot se mueve más de 0,6 m el sondeo se recalcula, de
modo que cruzar un muro nunca hereda el resultado del lado anterior. `kind`
clasifica `house`/`city`/`tower`/`station`/`shop`/`tent` y `cramped` marca
las estancias sin recorrido para las adaptaciones de velocidad y arma.

## Integración en la cascada de `_tick_bot`

1. `CQB.decay` en el bloque de temporizadores: mata el estado sin pistas.
2. Retirada interior dentro de la rama de combate (antes de la evasión de
   campo abierto).
3. Anotación y ajuste de la búsqueda del enemigo perdido (sección 3a).
4. `CQB.alert_tick` como sección 3c — **después** de la búsqueda, que es la
   investigadora legítima, y antes de las necesidades: la alerta interrumpe
   saqueo, comida y planes, pero nunca el combate activo ni la búsqueda.
5. Las emergencias vitales ni se tocan: frío, sangrado, sueño letal y agua
   profunda se resuelven antes en la cascada y por tanto interrumpen el CQB.

## Diagnóstico en el monitor web

`get_bot_debug_snapshot` expone `cqb` y ambos monitores (ES/EN) muestran la
sección **CQB Interior / Indoor CQB**: activo/inactivo, estado, motivo de
activación, fuente de percepción vigente, tipo de edificio, tiempo en el
estado, motivo de retirada, bloqueos de navegación interiores contados
(`nav_blocks`) y motivo de finalización. Cada cierre registra además un
evento `cqb_end` en la memoria del bot.

## Pruebas — `tools/debug/BotCQBRegression.gd`

Mundo real de `Main` con casas físicas, puertas funcionales, edificios de
ciudad de varias plantas y la cascada completa de `_tick_bot`; los enemigos
son proxies de jugador de red reales (compatibilidad multijugador por
construcción). Se ejecuta con ambos navegadores:

```
./work/godot4.7/Godot.app/Contents/MacOS/Godot --headless --path . \
    --script tools/debug/BotCQBRegression.gd                    # LastDayNav
    # añadir `-- --fallback-nav` para el navegador GDScript
```

| Escenario | Qué verifica |
|---|---|
| S1 | atenuación acústica: puerta cerrada/abierta, losa entre plantas, control exterior |
| S2 | anti-wallhack: la persecución sin visual va a la pista difusa, jamás al nodo oculto; sin pista no carga |
| S3 | encuentro en habitación: activación, `engage`, estrecha, daño cuerpo a cuerpo real, sin cruce de muros |
| S3b | espacio para el arma larga: a distancia de forcejeo no empuña el fusil |
| S4 | retirada de herido: abre distancia real estando herido, motivo registrado, recuperación posterior |
| S4b | retirada desde puerta cerrada: la abre, jamás la atraviesa |
| S5 | desarmado evita el enfrentamiento (huida/ocultación) |
| S6 | tregua: ni alerta ni hostilidad, jamás ataca |
| S7 | multipiso: la búsqueda sube por las escaleras reales (y 0,1→3,9 m), sin atravesar el forjado |
| S8 | pasos interiores disparan percepción/alerta |
| S8b | alerta pura unitaria: empuña, prudente agachado, aliado en tregua no alerta |
| S9 | recuperación: el estado decae con `threat_faded` y el bot retoma su vida |
| S10 | hipotermia interrumpe el combate interior (`cold_escape`) |
| S10b | encuentro entre NPC: desconocidos en una habitación no se pelean por defecto; con agravio real el combate interior daña de verdad sin cruzar muros |
| S11 | rendimiento: 4 combates interiores simultáneos dentro de presupuesto |
| S12 | proyección del monitor completa y coherente |

## Resultados de verificación

`BotCQBRegression`: **57 comprobaciones, 0 errores** con ambos navegadores
(LastDayNav y fallback GDScript). Rendimiento medido: 4 combates interiores
simultáneos añaden p50 ≈ 1,7 ms y p95 ≈ 4,3 ms por tick de los cuatro bots
conjunto (muy por debajo del presupuesto del tick de 50 ms). Regresiones
existentes tras la integración: `SurvivorBotsAndCombat` 0 fallos,
`BotHouseTraversal` 446/0, `BotUnderFire` 78/0, `BotCombatMovement` 93/0,
`BotCover`/`BotAwareness`/`BotAimRecoil`/`BotSurvivalPerception`/
`BotExplorationContinuity`/`BotColdMarch`/`BotAudio` (49/0) sin errores y
`BotDaySurvivalSim`/`BotNightSurvivalSim` (hipotermia) limpios.

## Limitaciones conocidas

- La oscilación retirada↔reenfrentamiento puede aparecer cuando la salud
  se recupera por encima del umbral de retirada con el enemigo aún cerca:
  es la lógica de combate de campo abierto ya existente (ventaja táctica),
  no una oscilación de navegación; el CQB no la empeora pero tampoco la
  reeduca.
- La atenuación acústica es analítica (envolventes y puertas conocidas), no
  un trazado de sonido real: un pasillo con dos puertas abiertas atenúa
  igual que una habitación contigua.
- Las alertas usan reloj de pared como el resto del sistema de escucha;
  los harness de tiempo comprimido deben envejecer las pistas a mano
  (como hace S9).
