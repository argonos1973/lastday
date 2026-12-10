# Distrito de Mareas: comisaría, costa y travesías

**Rediseño en `multiplayer` local, pendiente de despliegue:** `Main` genera la comisaría junto al anillo norte de la ciudad sur (X 25, Z 630), el muelle este (509, 690), el Cayo de Pinos (800, 690) y Bajo de Sal (940, 529). El faro y la costa occidental siguen sólo en el estudio Blender y el piloto aislado.

En el juego se camina y se rema **sólo con las cuatro flechas**. **F** abre la puerta, embarca o desembarca; **E** cambia de postura a bordo, como en el lago.

## Comisaría y costa ampliada

La comisaría tiene una planta de 14×10 m, dos pisos ocupables y azotea. La primera escalera asciende a Y=3,8 m y la segunda a Y=7,6 m. Recepción, bancos, archivo, mesas, sillas, estanterías y armería son mallas exportadas de Blender; los muebles y los módulos de muelle proceden de modelos CC0 de Poly Haven, reducidos antes de instanciarlos. Las rampas físicas de las escaleras pertenecen a `stair_surface`; el navegador interior usa entradas, descansillos y huecos reales. El servidor importa la misma colisión, sin decoración.

Mar, fondo y playa continental cubren **Z=-500..900**. La playa ya no termina al norte del antiguo muelle. Las antiguas montañas de fondo quedan fuera de esa franja: antes tapaban físicamente la playa norte en el mundo completo. Su eliminación conserva los sorteos históricos de generación. El mar cercano y el horizonte comparten la instancia final del material animado, también cuando cambia el tiempo. La capa del monitor comparte la extensión y el contorno de los cayos. `BotStationNavigation` conduce los recorridos de planta baja, planta superior, azotea y salida; existen POIs interiores. El regreso del bote elige el lado de agua libre del amarre aunque haya quedado orientado de popa.

## Escopeta funcional

La antigua `Muestra de escopeta` se restaura como **Escopeta de corredera** (`weapon_rifle`), conservando la identidad del botín de la comisaría. Se equipa desde inventario o espalda, comparte las posturas y el sistema de agarre de los fusiles y utiliza mira abierta de 1,45×. El modelo mide 1,043 m.

El tubo admite cinco cartuchos. **R** inserta uno cada 0,75 s; cancelar conserva los ya insertados y no consume los pendientes. La escopeta aparece vacía: sus cuatro cartuchos físicos iniciales son la única munición suministrada. El tipo `ammo_shell` y las reservas `shotgun_magazine`/`shotgun_reserve` permanecen separados de M4 y francotirador, también en guardado, reconexión y bots.

Cada disparo consume un cartucho y lanza ocho perdigones físicos a 380 m/s, con dispersión de 2,5°, alcance máximo de 70 m y pérdida de daño con la distancia. La corredera y la mano de apoyo se mueven después del tiro. Paredes, terreno y agua detienen los proyectiles. La réplica remota usa el mismo patrón sin aplicar daño adicional. Se conserva el RPC de armas existente.

`ShotgunRegression` verifica migración, escala, manos en las posturas, mira, recarga completa e interrumpida, persistencia, consumo, impactos, cobertura, espalda, réplica y munición de bots. `M4PvpE2ERegression` verifica también que los ocho impactos llegan por ENet y actualizan la vida persistente.

La mira incorpora un grano naranja, una base mate y una banda superior de
alineación, conservando el encuadre y los agarres. Disparo, inserción y bombeo
tienen grabaciones independientes; guardar el arma cancela el bombeo pendiente.
Los casquillos del M4 y del rifle suenan al tocar el suelo, con variantes
metálicas y amortiguadas para tierra. Una caída al lecho sumergido queda muda;
la cubierta de un puente sobre el río sigue siendo una superficie seca.

Las balas provocan sangrado proporcional al daño recibido. El servidor guarda
la herida antes de esperar la respuesta de la víctima; el goteo se muestra
también en personajes remotos y cesa tras vendarse o morir. Los impactos sobre
personajes utilizan efectos temporales; las marcas de pared quedan reservadas
al entorno. `RifleHitRegression` comprueba daño, guardado y consumo de vendas;
`RifleBurstRegression` comprueba contacto, sonido y límites de los casquillos.
Las fuentes de audio están documentadas en `assets/audio/FIREARMS_LICENSES.md`.

## Recursos del rediseño

La comisaría tiene **107.849 triángulos / 33 materiales**, el muelle **35.294 / 14** y la lancha **7.248 / 3** antes de los LOD automáticos. Las colisiones independientes tienen 1.320 triángulos en la comisaría y 24 en el muelle. No se construyen muebles ni puertos mediante geometría GDScript.

El lote de distribución de escritorio contiene **93 recursos**, **29.712.020 bytes**, o **21.463.254 bytes en ZIP (20,47 MiB)**. Incluye destinos importados de los modelos y texturas, terreno y shader; no suma otra vez GLB/WebP originales ni el `.blend`. Antes de ajustar importación eran 33.207.425 bytes en ZIP: reducción del **35,4 %**. Texturas de arquitectura hasta 1.024 px, mobiliario 512 px y objetos pequeños 256 px; todas usan mipmaps y compresión GPU. El coste es mayor que el antiguo módulo simplificado: las cifras históricas de 2,82 MiB que siguen abajo corresponden a esa versión.

Después de empaquetar recursos o incorporar una textura nueva:

```sh
GODOT=work/godot4.7/Godot.app/Contents/MacOS/Godot
"$GODOT" --headless --path . --import
"$GODOT" --headless --path . --script tools/blender/configure_coast_imports.gd
"$GODOT" --headless --path . --import
"$GODOT" --path . --audio-driver Dummy --script tools/debug/EastCoastPreview.gd
"$GODOT" --path . --audio-driver Dummy --script tools/debug/RifleAimPreview.gd -- --shotgun
```

Las capturas nuevas se escriben en `outputs/coast/preview-*.png`; las posturas del arma, en `build/tmp/shotgun_*.png`. Son escenas sin HUD con los recursos de producción; `EastCoastProfile.gd` genera las capturas y medidas del mundo completo.

`python3 tools/debug/build_coast_gallery.py` reúne **26 capturas** en `outputs/coast/index.html` y `preview-contact-sheet.png`: edificio, plantas, escaleras, azotea, mobiliario, arma, puertos, costas, islas, botín, bote, peces, monitor y seis vistas de equipado/animación. Las dos últimas muestran el mundo completo sin HUD. Las imágenes del monitor se actualizan al ejecutar `BotPlanMonitorBrowser.cjs`, con Playwright instalado.

### Medición final del mundo completo

Apple M2, Godot 4.7 Compatibility, 1280×720; 45 fotogramas de calentamiento y 90 muestras por ventana. Se alterna la visibilidad de la ampliación, conservando el resto del mundo y la simulación. Registro: `build/tmp/final-profile-compressed.log`; carga de esa ejecución: **127,4 s**.

| Vista | p50 visible | p95 visible | p95 oculto | Llamadas visibles |
|---|---:|---:|---:|---:|
| Fachada de comisaría | 96,2 ms | 115,0 ms | 114,6 ms | 3.631 |
| Planta baja | 82,8 ms | 106,4 ms | 100,0 ms | 3.356 |
| Segunda planta | 50,1 ms | 62,9 ms | 60,8 ms | 2.297 |
| Muelle | 23,9 ms | 36,3 ms | 33,9 ms | 116 |
| Playa norte | 72,6 ms | 95,2 ms | 95,3 ms | 4.130 |
| Playa del cayo | 25,8 ms | 37,1 ms | 39,4 ms | 104 |
| Base militar | 26,6 ms | 40,9 ms | 37,3 ms | 119 |
| Campamento | 41,3 ms | 55,3 ms | 53,3 ms | 679 |

La ciudad y el bosque de la costa norte siguen siendo costosos incluso con la ampliación oculta; estos datos no garantizan 30 FPS en todo el mapa ni miden el HP. Diferencias menores entre ventanas incluyen variación de simulación y carga de recursos. La memoria de texturas comunicada por el renderer del mundo completo va de 1.347 a 1.410 MB en esta ejecución; no representa la memoria añadida por el distrito.

Las regresiones funcionales finales pasan: costa y escaleras físicas, botes, escopeta, M4 PvP por ENet, agarres, munición, inventario de espalda, recogida/comida, combate y planes de bots, 18 rutas de tiendas con ambos navegadores, 365 comprobaciones de edificios y monitor en ambos idiomas. El monitor comprueba también píxeles de mar y playa en el norte. La simulación gráfica de recogida mantiene los apoyos durante las transiciones.

Persisten avisos de cierre de Godot: dos shaders en el renderer dummy de la prueba de escopeta y recursos GLES3/ObjectDB al terminar el perfil del mundo completo. Se registran aparte de los fallos funcionales; la galería costera aislada no reproduce esos avisos. No se ha realizado despliegue, reinicio público ni exportación de instaladores de esta revisión.

## Bases, botín y apariciones

- **Cayo de Pinos:** recinto militar de **88×56 m**, seis tiendas, dos torres de vigilancia con escaleras, perímetro de barricadas de hormigón, dos accesos y marca de helipuerto. Su explanada está nivelada a 4,2 m.
- **Bajo de Sal:** campamento de **44×36 m**, dos tiendas y dos torres, con perímetro y acceso sur. Explanada a 3,2 m. Se reutilizan las tiendas, torres, redes y barricadas de las bases existentes; el dedicado recibe paredes, techos y escaleras sin decoración.
- **72 objetos militares:** cada tienda guarda el otro sistema de fusil y dos cargadores extra además de fusiles de asalto y francotirador, cascos, chalecos, mochilas, ropa, comida y linternas. **53 objetos en playas** del continente y las dos islas: cuchillos, comida, botellas vacías o con agua dulce y cerillas. IDs `coast_*` estables, agotamiento persistente y validación de alcance en el servidor; una recogida simultánea sólo concede un ejemplar. El botín queda por encima del suelo físico, también en el talud de la playa.
- **Aparición inicial y respawn:** se añaden cuatro zonas de calles de la ciudad, cuatro de playas continentales y tres del patio de la cima. Jugadores y bots comparten la validación de agua, paredes, techo, espacio corporal y altura. Se conserva la separación entre supervivientes, la protección de aparición frente a lobos y la distancia del respawn de bots a su muerte. Las playas permiten entrar y salir con navegación nativa y GDScript sin ampliar la rejilla ni cambiar su API. Los personajes vivos recuperados de una partida conservan su posición guardada.
- **Agua marina:** `[F] Beber agua del mar (enferma)` desde la orilla. Cada sorbo aplica la enfermedad existente durante al menos 20 segundos y reduce la hidratación; nunca cura ni produce una botella de agua dulce. Alejarse o morir cancela el canal. Enfermedad y tiempo restante usan el guardado normal de `SurvivalStats`. Los bots no incluyen las acciones `drink_seawater` entre sus fuentes potables.

El terreno, el bosque despejado y la distribución de tiendas proceden del mismo `islands.tres`. El `.blend` y el piloto muestran ambas instalaciones; el inventario, el botín y los respawns pertenecen al juego principal. El perímetro visual usa MultiMesh por recurso e isla; tiendas y torres conservan sus modelos originales y tienen distancias de visibilidad de 220/260 m. No se ha desplegado ni reiniciado el mundo público.

Verificación ampliada: `EastCoastRegression` comprueba las ocho entradas, paredes, refugio, explanadas, 101 objetos en seco, recogida remota/simultánea y restauración, bebida salada y persistencia de enfermedad. `SpawnVarietyRegression` fuerza las tres zonas nuevas para humanos y bots y recorre la playa en ambos sentidos con ambos navegadores. `InventoryWaterCraftRegression`: 47 comprobaciones sin fallos; `CityLootCoverage`: las 17 viviendas conservan su botín, sin objetos dentro de muebles.

## Integración y presupuesto

**Con las bases, mundo completo / M2 / Compatibility / 1280×720:** carga 123,2 s. Medición anterior a retirar la sonda de reflejo del mar. Registro: `build/tmp/coast-military-final-profile.log`.

| Vista | p50 visible | p95 visible | p95 oculto | Llamadas visibles | Primitivas visibles |
|---|---:|---:|---:|---:|---:|
| Muelle | 25,5 ms | 30,3 ms | 31,9 ms | 185 | 57.211 |
| Playa del cayo | 27,7 ms | 30,7 ms | 30,6 ms | 178 | 294.170 |
| Base grande | 29,2 ms | 33,6 ms | 31,9 ms | 202 | 446.402 |
| Campamento | 41,9 ms | 48,7 ms | 48,6 ms | 775 | 629.014 |

Ocultar la ampliación mantiene el bosque y la simulación; la vista del campamento ya resulta costosa con las instalaciones ocultas. No se garantiza 30 FPS en esa vista. Estas medidas son locales, no del HP/cloud. El perfil completo y la regresión gráfica del piloto continúan mostrando recursos GLES3/ObjectDB sin liberar al cerrar; las comprobaciones funcionales terminan con cero errores. La regresión aislada de producción no registra esos avisos.

**Medición del rediseño anterior a las bases, mundo completo, M2 / Compatibility / 1280×720:** muelle **p50 22,8 ms / p95 26,7 ms**, 186 llamadas y 58.500 primitivas; playa del cayo **p50 23,8 ms / p95 29,4 ms**, 157 llamadas y 308.390 primitivas. Física media de esas ventanas: 0,25 y 1,75 ms. Carga de esta ejecución: 129,5 s; memoria de texturas comunicada por el renderer del mundo completo: 1.332 MB, no memoria añadida por la costa. La ciudad conserva su coste alto (p95 88–97 ms). Registro: `build/tmp/coast-final-world-profile.log`. La comparación oculto/visible mantiene el bosque y la simulación activos; no mide eliminar toda la ampliación. No son resultados del HP ni una prueba de sesión larga.

- La puerta del puesto, el interior y las superficies para desembarcar tienen colisión en cliente y dedicado. La consulta de fondo marino sólo ve el terreno y el muelle, no a otros jugadores ni sus botes. El mar no registra fuentes de agua potable. Las rutas costeras usan rejillas propias y conservan la rejilla principal de navegación.
- El bote del lago conserva su clave de guardado. El costero se restaura por separado y una partida antigua sin esa clave lo encuentra en su amarre. La red usa los mismos RPC: el cliente anuncia soporte costero, el servidor comprueba la plaza y aplica los mandos al barco que ocupa ese jugador. La lancha vacía no envía transformaciones periódicas; un cliente que entra tarde recibe una instantánea. Usar builds actualizadas en ambos extremos para ver el nuevo terreno.
- La lancha usa un casco de tablas solapadas (7.248 triángulos), cuadernas, bancos, remos con palas y cabos. El nuevo embarcadero importa tablones y pilotes de Poly Haven, cuerdas, cajas, chalecos y baliza. Su colisión continua conserva **24 triángulos**.
- La tierra seca del **Cayo de Pinos mide aproximadamente 228×150 m**; Bajo de Sal, **132×93 m**. El faro del piloto ocupa una isla de 189×138 m. El relieve ya no usa anillos concéntricos: incluye entrantes, playas de anchura variable y lomas. Tras despejar las bases, los cayos conservan **117 árboles** con las mallas, texturas, viento, escala y sistema de interacción del bosque principal. El piloto exporta esos mismos recursos de Godot; Blender importa las mismas variantes originales.
- El mar utiliza `RiverWater`, `water.gdshader` y los mismos materiales y peces `FishController` del lago. Conserva fondo visible, olas animadas, iluminación del cielo y ciclo de luz, pero **no refleja los árboles ni los edificios de las islas**: `scene_reflections_enabled=false` evita crear su `ReflectionProbe`, y la capa marina también queda fuera de la sonda del lago. El horizonte comparte ese material animado. El lago mantiene sus reflejos. Juego y piloto utilizan el mismo código. Los peces se omiten en el dedicado, usan el reloj de red existente y se ocultan a distancia. Se puede pescar desde el muelle y de pie en el bote; el mar **no es potable**.
- **Peso actual:** 20 recursos nuevos importados para escritorio, datos de terreno y shader: **4.810.959 bytes**; ZIP del lote: **2.957.286 bytes (2,82 MiB)**. Se miden los destinos `path`/`path.s3tc` de los `.import`, `islands.tres` y `coast_ground.gdshader`, sin sumar otra vez los originales GLB/WebP. Es el lote gráfico incremental, no el instalador. Árboles, peces, mapas de suelo y modelos militares reutilizan recursos ya incluidos en el juego. Mipmaps y compresión GPU activados; el piloto y su `military.scn` quedan excluidos por `tools/prototypes/.gdignore`.
- La regresión incluye coincidencia del relieve horneado con la colisión real, dos recorridos del piloto, desembarco seco, conservación de la mezcla de materiales al importar, peces sobre el fondo durante diez minutos, pesca y agua no potable. Se mantuvieron verdes `WaterFishRegression` y `RowboatRegression`.

**Medición anterior al rediseño, M2, 1280×720.** Misma sesión y cámara fija, avatar oculto, 45 fotogramas de calentamiento y 90 muestras por vista. Se alterna sólo la visibilidad de los objetos nuevos; la física, el resto del mundo y la simulación siguen activos en ambos casos.

| Vista | Llamadas oculto → visible | p95 de fotograma oculto → visible |
|---|---:|---:|
| Fachada | 3.314 → 3.368 | 99,5 → 98,8 ms |
| Interior | 3.401 → 3.446 | 94,4 → 92,8 ms |
| Muelle | 93 → 105 | 28,0 → 32,0 ms |
| Pueblo | 4.412 → 4.391 | 90,9 → 87,7 ms |

El muelle añade 12 llamadas en esta vista. La ciudad ya supera ampliamente los 33,3 ms antes de mostrar la ampliación. Los tiempos menores con el lote visible son variación entre ventanas, no una aceleración atribuible al contenido. Datos: `build/tmp/east-measured.log`; capturas: `east-fachada.png`, `east-interior.png`, `east-muelle.png`. El perfil completo termina la medición pero GLES3 notifica recursos sin liberar al cerrar; la regresión gráfica del módulo aislado no reproduce ese aviso. No hay medición de sesión larga ni del HP.

```sh
# Tras regenerar el estudio Blender, empaquetar sólo la selección de producción.
python3 tools/blender/pack_east_coast.py  # requiere Pillow
GODOT=work/godot4.7/Godot.app/Contents/MacOS/Godot
"$GODOT" --headless --path . --import
"$GODOT" --path . --audio-driver Dummy --script tools/debug/ExportCoastPreview.gd
"$GODOT" --headless --path tools/prototypes/coast --import
"$GODOT" --headless --path . --script tools/debug/EastCoastRegression.gd
"$GODOT" --path . --audio-driver Dummy --resolution 1280x720 --script tools/debug/EastCoastProfile.gd
```

`EastCoastRegression` prueba la puerta cerrada/abierta, abrigo, profundidad marina, ambos extremos de la travesía, restauración de posición, recogida simultánea y separación de cartuchos. `RowboatNetworkRegression -- --two-boats` añade dos plazas simultáneas a la regresión ENet; `--late --two-boats` comprueba la posición en reposo después de desconectar al ocupante. Sigue siendo necesaria una prueba del cliente final a través del HP antes de valorar rendimiento allí.

Los generadores auxiliares son `coast_boatyard.py` y `coast_islands.py`. `pack_east_coast.py` copia al piloto los scripts de agua y peces sin modificarlos; `ExportCoastPreview.gd` exporta el bosque y los materiales del juego y sus dependencias. Ejecutar este último con renderer gráfico, porque el servidor gráfico dummy no permite leer transformaciones MultiMesh. El terreno se distribuye como `islands.tres`, dependencia exportable, y no como un JSON que pueda faltar en el PCK.

## Travesías autónomas de los bots

Los destinos militares de ambas islas participan en la exploración normal. Para
salir del continente, el bot necesita un bote libre, agua en el inventario y
reservas suficientes de salud, hambre, sed y sueño. No inicia estas expediciones
de noche, con peligro inmediato o mientras deba seguir a un líder. Descubre las
instalaciones al acercarse, sin añadirlas previamente a su conocimiento.

`BotBoatTravel` conduce el bote con `request_action` y `accept_input`, respetando
la velocidad y las colisiones del jugador. Camina al embarcadero, embarca, rodea
las islas por agua navegable, busca una playa con salida física y desembarca.
En tierra conserva el botín, las necesidades y las decisiones habituales. Las
tiendas utilizan sus entradas reales. Puede viajar entre los cayos y volver al
continente. Cada visita dispone de hasta tres minutos en tierra; la expedición
completa tiene un presupuesto de diez minutos y puede regresar antes por sus
necesidades. Al agotar el agua transportada, calcula una reserva corporal para
la travesía de vuelta y el acceso posterior a agua dulce.

El bote queda reservado para ese superviviente mientras está en la isla. Otro
bot o jugador no puede sustituir al ocupante ni llevarse su transporte de
regreso. Al volver, abandonar la salida antes de embarcar o morir, libera la
reserva. Sigue habiendo **una plaza por bote**. La simulación del servidor
reconoce a los bots vivos incluso en una partida sin conexión; no necesitan
fingir un cliente de red.

También pueden pescar desde orillas secas y desde los botes del lago y del mar:
se detienen, se ponen de pie y usan la caña real. Se mantienen los siete segundos
de espera, el 72 % de picada y los tres puntos de desgaste por lance. La captura
entra en el inventario con sus límites normales. Comer, beber, temperatura,
lluvia y cansancio siguen funcionando durante la navegación. Remar cuenta como
actividad, pero estar a bordo no cuenta como estar sumergido.

La reserva se adquiere a menos de 30 metros; un plan lejano no bloquea el bote.
Un guardado conservado incluye el viaje reservado, la posición del bot, sus
constantes, inventario y munición de ambas armas. Al cargar en mar abierto vuelve
al asiento del bote restaurado; al cargar durante una visita conserva el bote
para regresar. No se regalan objetos ni se rellenan cargadores. Un regreso de
seguridad suspende el plan estratégico mediante la interrupción de recuperación.

`BotCoastNavigation` prepara durante la carga una rejilla marina de cuatro
metros y tres rejillas terrestres pequeñas: acceso continental y ambas islas.
Reutiliza `AStarGrid2D` y las reglas de `NavPathfinding`; la navegación nativa del
resto del mapa permanece disponible. En el escenario aislado de pruebas en M2,
preparar las cuatro rejillas costó aproximadamente **0,45 s**, una vez por mundo.
Esta medida no es un perfil del mundo completo ni del HP. No se añaden modelos,
texturas ni capturas de reflexión.

```sh
"$GODOT" --headless --path . --script tools/debug/BotBoatRegression.gd
"$GODOT" --headless --path . --script tools/debug/BotBoatRegression.gd -- --fallback-nav
```

La regresión recorre continente → tienda del cayo → tienda de Bajo de Sal →
continente, recoge un fusil mediante el bucle real de decisiones y prueba pesca
en ambos botes, reserva exclusiva, muerte, restauración en tierra y navegando,
conservación de munición y regreso por sed con supervivencia activa. Las
regresiones de botes y ENet siguen cubriendo pasajeros humanos y clientes tardíos.
La ejecución local terminó sin fallos con navegación principal nativa y
GDScript, `RowboatRegression`, `EastCoastRegression`, `WaterFishRegression`,
`BotPlanContinuityRegression`, los 148 controles de `BotGunAmmoRegression`,
`SurvivorBotsAndCombatRegression`, la simulación diurna completa y el caso
nocturno S29 de salida del río. ENet verificó dos pasajeros simultáneos,
rechazo de ocupación ajena, desconexión y entrada tardía. Registros:
`build/tmp/boat-final-*.log`. No se desplegó esta revisión en el servidor público.

## Ver y recorrer el piloto aislado

- Editable: `outputs/coast/Distrito_de_Mareas.blend`. Postales: `station.png`, `inventario.png`, `district.png` y `launch.png` en la misma carpeta. `outputs/` es local; el generador y los GLB del piloto son las fuentes reproducibles.
- Desde la raíz del repositorio:

```sh
GODOT=work/godot4.7/Godot.app/Contents/MacOS/Godot
PILOT=tools/prototypes/coast
"$GODOT" --headless --path "$PILOT" --import
"$GODOT" --path "$PILOT"
```

Flechas y ratón a pie; **E** junto a un bote para embarcar en el piloto. Arriba/abajo avanza o retrocede e izquierda/derecha vira; **E** junto a tierra o a un muelle para desembarcar. **R** devuelve los botes a los muelles y al visitante al camino. No hay desembarco en mar abierto. El oeste está a X negativa y el este a X positiva.

## Diseño

| Lugar | Qué se puede visitar |
|---|---|
| Comisaría marítima | Dos plantas y azotea accesibles por escaleras, marquesina, recepción, archivo y armería. Ladrillo, revestimientos envejecidos, carpintería azul y mobiliario CC0 importado en Blender. |
| Este, Cayo de Pinos | Playa tendida, dunas y dos islas con pinares. El cayo principal sirve para el primer viaje corto. |
| Oeste, Faro del Oeste | Roca estratificada, cantiles y una isla con faro a franjas. La lengua de playa permite varar sin atravesar el cantil. |
| Muelles | Dos ejemplares del mismo casco de servicio hecho en Blender. Interior hueco, tres bancos, remos y franja de borda. Cada bote conserva su propia posición mientras dura la prueba. |

**Escopeta:** [Pump Shotgun de tevy](https://tevy.dev/models/pump-shotgun), [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Se usa [v1, LOD1](https://tevy.dev/models/pump-shotgun/v1/lod1.glb), 7.710 triángulos. SHA-256 del **original**: `cde9914ae12f9fba4605d977dedfc828f0f3358403a3d9936b0785cb75df2894`. `exhibit.glb` es la copia de distribución: se descomprimieron las mallas, se desquantizaron los atributos y se pasaron las tres texturas KTX2 a PNG para Blender 4.2.

**Mobiliario y puerto:** modelos [Poly Haven, CC0](https://polyhaven.com/license): `ammo_box`, `clipboard`, `industrial_wall_lamp`, `lateral_sea_marker`, `life_jacket`, `medical_box`, `metal_office_desk`, `modular_wooden_pier`, `ocean_buoy`, `old_military_crate`, `painted_wooden_bench`, `painted_wooden_chair_01`, `security_light`, `stationery_supplies`, `steel_frame_shelves_01`, `vintage_wooden_drawer_01`, `wall_clock`. Cada ficha está en `https://polyhaven.com/a/<nombre>`. Los originales glTF de 1K se guardan en `tools/blender/sources/polyhaven_coast/<nombre>/` como caché local excluida de git; los derivados de producción y sus `.import` se versionan. `coast_station_harbor.py` conserva los UV/materiales y reduce las mallas antes de exportarlas.

Los materiales de madera y cal reutilizan los del pueblo. Para regenerar el `.blend`, los tres GLB propios y las postales sin abrir ni modificar la escena del usuario:

```sh
/Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup \
  --python-exit-code 1 --python tools/blender/create_coast_district.py
```

## Coste y validación del primer prototipo (histórico)

| GLB | Mallas | Triángulos de origen | Superficies tras agrupar |
|---|---:|---:|---:|
| Comisaría, muebles y muestras | 4 | 6.792 | 18 |
| Continente, islas, faro y muelles | 11 | 10.394 | 19 |
| Bote, por instancia | 1 | 368 | 4 |
| Escopeta de exposición | 4 | 7.710 | 4 |

Godot importa LOD automáticos. Las piezas se agrupan por zona; no hay un nodo por pilote, letra o tabla. El color por vértice permite compartir materiales sin quitar geometría. Madera y cal conservan sus texturas. El detalle del inventario deja de dibujarse a 18 m. El mar usa una malla con olas animadas en el shader y transparencia para ver el fondo, sin capturar reflejos de la escena.

Medición gráfica local, Apple M2, Godot 4.7 Compatibility, ventana 1280×720, mismo recorrido y cámaras. Contadores de **toda la vista**, incluyendo sombras e interfaz:

| Vista | Draw calls antes → después | Primitivas después |
|---|---:|---:|
| Frente de la comisaría | 160 → 114 | 31.898 |
| Mesa de inventario | 183 → 130 | 47.784 |
| Desde el mar hacia el este | 36 → 20 | 13.250 |

Son contadores del piloto original, no FPS del mundo completo ni mediciones del HP.

```sh
"$GODOT" --headless --path "$PILOT" --script res://CoastRegression.gd
"$GODOT" --path "$PILOT" --resolution 1280x720 --script res://CoastRegression.gd -- --render
```

La regresión atraviesa la puerta con una cápsula, comprueba la pared lateral y hace un viaje desde cada muelle. Comprueba movimiento independiente de los botes, rechazo de desembarco en agua abierta, parada del casco ante tierra y desembarco en las dos islas.

## Propuesta original de diseño (referencia del piloto)

1. **Primero, la comisaría.** Probar una parcela junto al distrito sur con frente a la calle y acceso a pie desde la plaza. No fijar coordenadas definitivas hasta verificar que no solapen casas, vegetación interactiva, cableado ni rutas de bots. Registrar abrigo, entrada, POI y el mismo volumen sólido en cliente y servidor. Asignar IDs estables a un pequeño conjunto de puestos de botín; sembrarlos por separado del RNG histórico. Probar entrada/salida, puerta cerrada, recogida simultánea, agotamiento y recarga de partida. Un POI conocido y vacío no debe atraer expediciones de equipo.
2. **Separar los cartuchos en inventario antes de permitir recogerlos.** Hoy `PlayerController.ammo_item_is_m4` y `_first_ammo_item_index` distinguen solo dos familias; la munición no reconocida cae en la del otro rifle. Una tercera familia necesita un identificador explícito, lectura compatible de partidas antiguas y pruebas de inventario, alijo, bots y representación remota. En este piloto nada se equipa ni dispara.
3. **Extender por franjas, no agrandar `MAP_EXTENT`.** El suelo de `Main` cubre X ±500 m y Z −500…900 m; el límite de fauna en X es 480 m. El río perimetral y algunos relieves decorativos ya ocupan los laterales. Propuesta inicial: dos corredores desde los bordes X ±500 hacia muelles e islas alrededor de X ±700; encajar cada playa con la altura real del borde, fuera de montaña y edificios. Mantener terreno, semillas, vegetación e IDs del núcleo. Añadir consultas de fondo y superficie del **mar** independientes del río: navegar o mojarse en él no debe habilitar bebida de agua dulce.
4. **Navegación.** La rejilla terrestre actual es de 484×700 celdas; no duplicarla para cubrir agua vacía. Mantener islas como regiones terrestres separadas, señalizar muelles como puntos de transferencia y reservar los corredores marinos a los botes. Comprobar máscaras de costa, minimapa, límites del jugador y bordes visuales. La maqueta usa rayos contra el mismo fondo que pisa la cápsula; en producción conviene una consulta de profundidad compartida por servidor y clientes.
5. **Sólo después, varios botes en red.** `Rowboat.clamp_to_lake` limita el bote del lago a una elipse, `Main.lake_rowboat` es único y `NetworkManager.rowboat_state` guarda un solo estado. No duplicar ese nodo sin más: preservar el bote del lago y su regresión, diseñar un registro por `boat_id`, zona de agua y amarre, y acordar la compatibilidad del protocolo antes de tocarlo. Prueba mínima con dos clientes: control simultáneo de barcos distintos, disputa de plaza, desconexión, reingreso tardío, guardado y desembarco seco. Empezar por **una** travesía al este antes de activar ambas costas.
