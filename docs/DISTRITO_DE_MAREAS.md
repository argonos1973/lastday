# Distrito de Mareas: comisaría y primera travesía

**En `multiplayer` local:** `Main` genera la comisaría junto al anillo norte de la ciudad sur (X 25, Z 630), el muelle este (509, 690), el Cayo de Pinos (800, 690) y Bajo de Sal (940, 529). El faro y la costa occidental siguen sólo en el estudio Blender y el piloto aislado. No se ha desplegado al servidor público.

En el juego se camina y se rema **sólo con las cuatro flechas**. **F** abre la puerta, embarca o desembarca; **E** cambia de postura a bordo, como en el lago. La muestra de escopeta y los cuatro cartuchos se pueden recoger, guardar y soltar. La muestra no dispara ni recibe cargadores. Los cartuchos tienen su propio tipo persistente, `ammo_shell`: ni los jugadores ni los bots los convierten en reserva de fusil.

## Bases, botín y apariciones

- **Cayo de Pinos:** recinto militar de **88×56 m**, seis tiendas, dos torres de vigilancia con escaleras, perímetro de barricadas de hormigón, dos accesos y marca de helipuerto. Su explanada está nivelada a 4,2 m.
- **Bajo de Sal:** campamento de **44×36 m**, dos tiendas y dos torres, con perímetro y acceso sur. Explanada a 3,2 m. Se reutilizan las tiendas, torres, redes y barricadas de las bases existentes; el dedicado recibe paredes, techos y escaleras sin decoración.
- **48 objetos militares:** fusiles de asalto y francotirador, cargadores correspondientes, cascos, chalecos, mochilas, ropa, comida y linternas. **53 objetos en playas** del continente y las dos islas: cuchillos, comida, botellas vacías o con agua dulce y cerillas. IDs `coast_*` estables, agotamiento persistente y validación de alcance en el servidor; una recogida simultánea sólo concede un ejemplar. El botín queda por encima del suelo físico, también en el talud de la playa.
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
- La revisión de realismo usa un casco de tablas solapadas (7.248 triángulos), cuadernas, bancos, remos con palas y cabos. Los embarcaderos tienen pilotes, arriostramientos, tablones de 18 cm, cornamusas, defensas, escalera, salvavidas y baliza. El muelle visual tiene 6.680 triángulos y su colisión continua sólo **24**. Una textura compartida de 1024×512 conserva la dirección de la veta sin repetir el antiguo tablero a escala incorrecta.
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
| Comisaría litoral 07 | Edificio de una planta con entrada bajo marquesina, ventanillas, sala de espera, mostrador, archivo y mesa de inventario. Cal envejecida, esmalte verde petróleo, bajantes, lamas y mástil de radio. |
| Este, Cayo de Pinos | Playa tendida, dunas y dos islas con pinares. El cayo principal sirve para el primer viaje corto. |
| Oeste, Faro del Oeste | Roca estratificada, cantiles y una isla con faro a franjas. La lengua de playa permite varar sin atravesar el cantil. |
| Muelles | Dos ejemplares del mismo casco de servicio hecho en Blender. Interior hueco, tres bancos, remos y franja de borda. Cada bote conserva su propia posición mientras dura la prueba. |

**Objeto de exposición:** [Pump Shotgun de tevy](https://tevy.dev/models/pump-shotgun), [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Es una escopeta de corredera ficticia, no un rifle; se eligió por las texturas y por ofrecer tres niveles de detalle. Se usa [v1, LOD1](https://tevy.dev/models/pump-shotgun/v1/lod1.glb), 7.710 triángulos. SHA-256 del **original**: `cde9914ae12f9fba4605d977dedfc828f0f3358403a3d9936b0785cb75df2894`. `exhibit.glb` es la copia de distribución: se descomprimieron las mallas, se desquantizaron los atributos y se pasaron las tres texturas KTX2 a PNG para Blender 4.2. Los cartuchos sueltos y las cajas de la mesa son mallas propias. Alternativa estilizada, no incluida: [Shotgun Pump West, Pichuliru, CC0](https://poly.pizza/m/NfQETBKOiw).

Los materiales de madera y cal reutilizan los del pueblo. Para regenerar el `.blend`, los tres GLB propios y las postales sin abrir ni modificar la escena del usuario:

```sh
/Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup \
  --python-exit-code 1 --python tools/blender/create_coast_district.py
```

## Coste y validación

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
