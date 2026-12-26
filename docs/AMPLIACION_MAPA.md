# LAST DAY: ampliación del mapa por fases

**Mundo conectado: fases 2C a 5.** Desde Cima puedes ir al lago, cruzar las minas y bajar a Valdebruma por la presa. Desde allí puedes seguir hasta La Ferrera y el aeropuerto de La Vega, rodear el pantano y volver por las granjas. En el este hay once islas. La cordillera es verde, sin nieve permanente.

El plano abarca 12 × 8 km, incluido el mar: `X=-5760…6240`, `Z=-2432…5568`. Las coordenadas se dan en metros, con el norte arriba (Z decreciente). Consulta también la [guía de vehículos y helicópteros](HELICOPTERO.md).

![Mundo completo con el observatorio, Base Lince, La Ferrera, La Vega, el pantano y las once islas. Detalles del paso, el estuario y las dos bocas de la mina.](AMPLIACION_MAPA.jpg)

## Cómo recorrer el norte

| Tramo | Referencias (X, Z en metros) | Qué buscar |
| --- | --- | --- |
| Cima → lago | `(-155,-248)` → `(-110.5,-638.6)` → `(-520,-1234)` | Bifurcación en la carretera, vado de piedra, margen del lago y refugio. |
| Costa | `(-114.5,-661)` → `(448,-660)` | Después del vado, seguir hacia el este. El ramal bajo llega a la playa `(532,-680)` y el alto al collado `(500,-1200)`. |
| Refugio → minas | `(-520,-1234)` → `(-2176,-1000)` | Seguir los hitos hacia el oeste. Hay agua en el pinar y en la explanada de la mina. |
| Galerías | La Veta `(-2152,-1032)` ↔ El Pinar `(-2200,-1032)` | El crucero interior pasa por `(-2176,-1072)`. Las dos entradas y el helipuerto `(-2176,-964)` comunican con la misma senda. |
| Base Lince | `(-2416,-1072)` → `(-2448,-944)` → `(-2504,-1144)` | Tras la mina, bajar por el primer acceso. Se puede salir por el segundo y continuar hacia la presa. |
| Minas → presa | `(-2176,-1000)` → `(-3681,-640)` → `(-3681,420)` | Dos bombas más, descenso por bosque y cruce sobre la coronación de la presa. La esclusa sigue navegable por debajo. |
| Collado → observatorio | `(500,-1200)` → `(-5500,-2200)` | Seguir la divisoria. Hay ramales de regreso al lago, al paso de Lince y a la bajada occidental. |

## Cómo usar el monitor

**Mundo** encuadra todas las regiones, aunque los bots aún no las conozcan. **Auto** sigue a los personajes vivos. Para explorar, elige una zona, arrastra el mapa o acerca con la rueda. La vista manual se conserva al recargar. Los enlaces funcionan en ambos idiomas; por ejemplo, `?map#lince` o `?map#isla-alisos`.

| Zona | Atajos de la vista |
| --- | --- |
| Lago, costa norte y cordillera | `#norte` para el valle y su desagüe; `#cordillera` para el paso a la presa; `#minas`, `#lince` y `#observatorio` para el detalle. |
| Oeste | `#valdebruma`, `#embalse` y `#cascadas`. |
| Sur | `#sur` para las granjas; `#costa` para la playa y el muelle; `#llanuras`, `#ferrera`, `#aeropuerto` y `#pantano` para el circuito largo. |
| Este | `#archipielago` y el selector de isla. Al acercar aparecen las curvas de nivel, el bosque y los puntos de agua. |

## Diagnóstico inicial y correcciones

En la primera apertura había 3.648 árboles, 1.341 en la aproximación sur y ninguno por debajo de 35 m ni por encima de 92 m en el valle. El filtro de orilla se aplicaba a toda la montaña. Ahora se limita al lago: en el primer valle hay 13.360 árboles interiores, incluidos 2.100 en cotas bajas y 7.128 en cotas altas. Los palos del refugio pasan de 5,29 m a 1,48 m y el arranque de la senda está despejado y señalizado.

En el antiguo borde este, `X=384`, el terreno físico y la guía de costa ahora continúan sin la barrera anterior. El personaje, los bots y el lobo domesticado pueden cruzar; el límite de vuelo tampoco desplaza el helicóptero hacia el sur. El mar y el relieve llegan a la misma latitud.

## Regla de paisaje

La cordillera debe parecerse al resto del mundo: bosque mixto y coníferas, claros irregulares, praderas verdes, matorral, musgo y roca donde la pendiente lo exija. Las cotas altas no serán blancas por defecto. Se permiten pedregales, crestas desnudas puntuales y clima frío/ventoso, pero **no campos de nieve ni cumbres alpinas blancas**.

En Cloud se precalculan las celdas de hojarasca cercanas a la aldea que caben en la caché de entrada. Al viajar fuera de esa zona, el cliente genera las demás a medida que te acercas. Ambas rutas usan la misma densidad y colocación, incluso si la copa de un árbol cruza el límite de la caché.

## Fases revisadas

| Fase | Objetivo | Contenido | Estado |
| --- | --- | --- | --- |
| 0 | Optimización y carga dinámica | Sectores de 256 m, precarga direccional y streaming en Valdebruma, cordillera y costa | Operativa |
| 1 | Valle occidental, bosque, presa y embalse | Valdebruma, vado, aserradero, cascadas, esclusa y San Miguel | Realizada |
| 2A | **Corregir el primer valle** | Eliminar nieve permanente, reforestar el valle, corregir palos del refugio y hacer visible la bifurcación desde la carretera de Cima | Realizada |
| 2B | **Desagüe del lago y costa norte** | Salida al estuario existente, franja costera y mar ampliado | Realizada; revisión de riberas en 2C |
| 2C | **Cordillera oeste y minas** | Ruta refugio–minas–Base Lince–presa, riberas y regreso por Valdebruma | Realizada |
| 2D | **Cordillera completa y observatorio** | Rutas altas, refugios forestales, fauna y Peña Alta | Realizada |
| 3 | Ciudad industrial y aeropuerto | Dos accesos a La Ferrera y La Vega | Realizada |
| 4 | Llanuras y pantanos del sur | Circuito por Junquera, La Sauceda y Salinas | Realizada |
| 5 | Océano y archipiélago exterior | Seis islas al este de Faro y Aguja | Realizada |

## Fase 2A — corrección del valle actual

Objetivo: que el tramo ya jugable parezca parte del mismo mundo antes de seguir creciendo.

1. **Vegetación real en todo el valle.**
   - Eliminar la caída de bosque a 58-92 m o subirla mucho, dejando la roca dominada por la pendiente y no por la altura.
   - Equilibrar el reparto este/oeste y poblar el valle bajo. Como referencia de aceptación: ninguna mitad del valle debe quedar por debajo del 35 % de los árboles interiores, y deben existir árboles en cotas bajas y en laderas altas transitables.
   - Mantener claros irregulares alrededor del lago y el refugio, pero no una pradera vacía de cientos de metros.
   - Aumentar matorral, helechos, hierba alta, musgo y suelo forestal donde no quepan árboles.
2. **Quitar la nieve permanente del shader y del lenguaje del juego.** Las laderas altas deben ser verdes, grises y marrones. La roca blanca solo puede aparecer como pedregal puntual, nunca como “lago helado” o cordillera nevada.
3. **Corregir el refugio.** Los palos vuelven a la escala normal (`0,28`) y los troncos deben comprobarse visualmente a mediodía. La cabaña debe conservar colisión, lluvia, suministros y acceso.
4. **Bifurcación visible desde Cima.** Convertir el tramo `(-155,-248) → (-127,-493) → (-110,-636)` en una senda reconocible que salga de la carretera existente: rodera o tierra pisada continua, hitos de piedra/madera y ausencia controlada de árboles en el corredor. No debe parecer una línea dibujada que nace en la ladera.
5. **Suavizar el anfiteatro.** Mientras no exista la siguiente cuña, las paredes externas pueden seguir cerrando el mundo, pero deben ser montañas verdes/rocosas y no una pantalla blanca gigante.

Validación mínima: capturas renderizadas a mediodía, conteo de árboles por zona y altura, recorrido a pie de ida y vuelta, regresión de bots, vuelo por el corredor, supervivencia en el refugio y monitor web.

## Fase 2B — el lago desagua al mar y aparece la costa norte

Objetivo: el lago del norte deja de ser una lámina aislada.

1. **Cauce de salida.** El lago norte `(-552,-1135)`, a 36,5 m, desagua hacia el sureste. El río cruza la senda de Cima por el vado, gira hacia el este y después al sur, por el interior de la playa. Se une al río existente en `(437,-239)` y comparte su desembocadura hasta `(526,-235)`. No hay un segundo estuario. El lago de la llanura `(250,-307)` es otra masa de agua.
2. **Cuña costera nororiental.** Extender terreno jugable desde el borde actual `X=384` hacia la costa, con bosque, ribera, playa o acantilado bajo según la pendiente. No debe ser un pasillo plano de relleno.
3. **Mar ampliado al norte.** La primera ampliación debe cubrir al menos la latitud del lago y del valle actual; el diseño final debe llegar al límite norte de la cordillera. La costa debe curvar o retroceder hacia el este para que las montañas no queden aplastadas contra el agua.
4. **Generación única.** `SeaSwell.BOUNDS`, la malla costera de Blender, el horizonte, la profundidad, las olas, los límites de navegación y el monitor web deben salir de las mismas constantes. No se acepta extender el agua visual sin colisión ni profundidad real.
5. **Hidrología integrada.** El desagüe debe responder en `depth`, `surface_y`, `current`, interacciones de beber/llenar, fauna, bloqueo de bots y minimapa. Si no es navegable, debe serlo por estrechez o pendiente de forma intencionada, no porque el agua sea decorativa.

Validación mínima: muestreo continuo lago-mar sin saltos positivos de cota, profundidad real en el cauce, unión visible con el río existente y continuidad hasta la desembocadura, costa caminable, barcas existentes sin regresiones, monitor actualizado y pruebas de cliente/servidor.

## Revisión de las dos riberas

La comprobación sigue los dos bordes de la malla de agua, no solo el eje del río. En `Z=-640` los dos terrenos comparten el perfil del lecho. Cada sección de agua tiene un solo propietario. En la confluencia se conserva el lecho más profundo para no formar un dique bajo las barcas.

| Comprobación local | Resultado |
| --- | --- |
| `NorthRiverbankRegression` | 52.682 rayos sobre lecho, borde y talud. Ningún borde al aire. 11 secciones transversales, 22 salidas de jugador y bot, 22 bebidas y 22 botellas llenas. Girarse interrumpe la interacción. |
| Orilla ocupada | Si un jugador local, remoto u otro bot ocupa el acceso, el bot busca un punto libre de la misma ribera. No aumenta el alcance de 3,5 m ni abre un cruce fuera del vado. |
| `NorthValleyClientRegression` | 10.490 juncos y 242 sauces recolectables en el levantamiento norte; 1.855 juncos en los afluentes occidentales. Raíces sobre suelo seco. |
| `WestRiverRegression` y `WestValleyRegression` | 2.230 comprobaciones de contacto sin fugas en los tres afluentes. 10 salidas de pozas y 16 accesos para beber y llenar. |
| `RiverCrossingRegression`, `RiverMouthRegression` y `RiverBoatPassageRegression` | Vados a pie en ambos sentidos, sin puentes nuevos. La ruta de barca conserva unos 2,40 m de calado mínimo y sus amarres. |

## Fase 2C — enlace con Valdebruma

- **Suelo y bosque.** El borde oeste pasa de `X=-896` a `X=-3968`: 3.072 m de anchura nueva en 36 sectores, con 30.994 árboles y un mínimo de 650 por sector. Se comprueban las juntas de altura y las siete franjas de 20 m contiguas a Valdebruma.
- **Recorrido.** La distancia caminada desde el refugio hasta la carretera al sur de la presa es de 4,66 km por sentido. La cota máxima de la senda es de unos 108 m. Los bots completan el viaje hasta la carretera occidental y el regreso.
- **Mina.** Dos bocas, vías y entibación, lámparas, vagoneta y crucero forman un circuito de unos 191 m entre ambos accesos de la explanada. Hay siete recogidas independientes: luz frontal, casco, botas, pico, comida, botella y piedra. Las galerías protegen de la intemperie y excluyen a la fauna.
- **Base Lince.** Recinto de 176 × 120 m con dos accesos, tres hangares, torre, taller, combustible y cuatro helipuertos. El del oeste está libre para visitantes. Los otros tres alojan los Apache. Los dos Humvees salen del parque junto al taller.
- **Supervivencia y vuelo.** Cuatro bombas repartidas por la ruta. Los territorios de ciervos, zorros y oso se redistribuyen sin duplicar efectivos. El helicóptero usa los collados para volar de Valdebruma a la mina sin rodear por Cima.

`NorthPassRegression` comprueba el trazado, la mina y los suministros. `NorthCoastAccessRegression` recorre los dos ramales costeros a pie. `HelicopterBasesRegression` prueba los vuelos de ida y vuelta. Las pruebas de mundo usan un escenario dedicado sin abrir puertos ni cargar partidas.

## Fase 2D — cordillera completa y observatorio

La ruta de altura recorre unos **6,75 km por sentido** desde el collado de la costa hasta el observatorio. También se puede subir desde la senda baja en `(-610,-1242)`, `(-2680,-1128)` y `(-3204,-952)`. El segundo refugio da acceso al mirador de Peña Alta `(-3232,-2300)`.

Hay tres refugios forestales con camas, provisiones y agua. El claro de aterrizaje del observatorio está en `(-5460,-2224)`. `HighPassRegression` comprueba los ocho tramos, los refugios, la fauna y la vuelta de los bots al lago.

## Fases 3 y 4 — circuito del sur

| Trayecto | Cómo recorrerlo |
| --- | --- |
| Embalse → La Ferrera | Desde `(-4212,574)`, subir al puerto y seguir al sur hasta `(-4200,2456)`. La fundición, las naves, el surtidor, la bomba y la zona de aterrizaje quedan junto al barrio industrial. El Jeep Willys empieza al lado del surtidor, en `(-4126,2472)`. |
| La Ferrera → La Vega | Seguir al sur hasta `(-4020,3704)`. La terminal y los cinco hangares están al norte de la pista de 1.200 × 40 m. El helipuerto está en `(-4060,3756)`. |
| Vuelta corta | Desde La Ferrera, ir al este por Ventorro, Los Llanos y El Encinar. El ramal costero enlaza con la carretera de las granjas en `(65,912)` sin atravesar las colinas. |
| Vuelta larga | Desde La Vega, seguir por El Canal, La Sauceda y Salinas. La carretera rodea Junquera y vuelve a El Encinar. En Salinas hay un desvío a la playa y una barca. |

Las ocho paradas tienen cabaña, provisiones, agua y combustible. En el pantano hay cuatro accesos para pescar y llenar botellas: norte `(-1264,3540)`, oeste `(-2076,4032)`, sur `(-1460,4556)` y este `(-476,4128)`. La pista del oeste permite regresar a Los Llanos sin vadear el pantano.

`SouthPlainsRegression` comprueba las juntas, los arcenes y los edificios. Las opciones `--walk`, `--drive`, `--bots` y `--marsh` ejercitan los recorridos a pie, en pickup, con bots y dentro y fuera del agua.

## Fase 5 — archipiélago exterior

En el Muelle Este `(509,690)` se puede llenar la botella antes de zarpar. Las cinco primeras islas conservan su orden: Cayo de Pinos, Bajo de Sal, Norte, Faro y Aguja. Cada isla tiene bomba de agua y caña de pescar. Las seis exteriores añaden una cabaña con dos camas, provisiones y un claro de aterrizaje.

| Isla | Centro (X, Z), m | Enlace del monitor |
| --- | --- | --- |
| Brezo | `(2580,-860)` | `#isla-brezo` |
| Los Alisos | `(2850,600)` | `#isla-alisos` |
| Vigía | `(3360,80)` | `#isla-vigia` |
| Junco | `(2450,3440)` | `#isla-junco` |
| Arco | `(4370,2820)` | `#isla-arco` |
| Horizonte | `(5720,1560)` | `#isla-horizonte` |

`ArchipelagoRegression` comprueba el calado y la salida a tierra en 36 trayectos: ida y vuelta a las seis islas con lancha, velero Esperanza y crucero Aurora. El monitor traza la costa sobre los mismos triángulos del terreno: el agua de la cala occidental de Los Alisos no se rellena al unir los dos cabos.

## Decisiones técnicas para no romper el mundo actual

1. **Terreno por regiones enlazadas.** Mantener el primer valle como recurso horneado y añadir cuñas regionales compatibles (`contains`, `height`, `depth`, `surface_y`, `current`, árboles y streaming) en vez de agrandar indefinidamente una sola malla. Las juntas deben interpolar exactamente la misma altura.
2. **Nada de abrir murallas por adelantado.** Cada segmento de `MountainRidge` solo se retira cuando el terreno de detrás ya existe y tiene validación.
3. **Costa regenerada, no parcheada.** La extensión del mar se hará desde los scripts de Blender y las constantes compartidas; se regenerarán costa, fondo, horizonte, olas, peces, colisiones y monitor juntos.
4. **Caminos con origen y destino.** Toda senda nueva nace en una vía, pista o asentamiento existente y termina en otro lugar jugable. No más líneas de navegación sin lectura visual.
5. **Métricas de vegetación.** Cada horneado debe imprimir árboles por zona, altura y mitad este/oeste, además de matorral y continuidad de unión. Una expansión con grandes celdas vacías no se despliega.
6. **Despliegue.** Cualquier cambio de jugabilidad o terreno sigue la regla “mundo nuevo siempre”: exportar cliente y servidor, validar, archivar la partida anterior y arrancar un mundo nuevo. Las correcciones del monitor web se pueden publicar aparte, como ya se hizo con `0cffa130`.

## Levantamiento original de los accesos

| Acceso | Inicio (X, Z), m | Último punto (X, Z), m | Ida | Vuelta |
| --- | --- | --- | ---: | ---: |
| A. Carretera de Cima | `(-155, -248)` | `(-110, -636)` | 406,7 m | 406,8 m |
| B. Extremo norte de la presa | `(-3681, 4)` | `(-3681, -636)` | 685,0 m | 685,0 m |

Estas medidas corresponden a las exploraciones iniciales, antes de perfilar el paso. El trazado vigente sale de `NorthTerrain.APPROACH`, `NorthTerrain.TRAIL`, `NorthCoastTrail.LINES`, `NorthPass.paths()`, `HighPass` y `SouthRoutes`. Tras hornear los terrenos, `python3 tools/web/generate_coast_map_features.py` actualiza el monitor. Después, `node tools/web/render_expansion_plan.cjs` genera el plano de esta página con esos mismos datos y la misma escala en ambos ejes. Utiliza Playwright y Chromium (`PLAYWRIGHT_MODULE` y `CHROME_PATH` si no están en las ubicaciones predeterminadas).

<details>
<summary>Puntos de paso probados (X, Z en metros)</summary>

```json
{
  "cima": [
    [-155,-248], [-156,-332], [-150,-338], [-148,-378], [-144,-382], [-144,-386],
    [-141,-390], [-140,-401], [-130,-411], [-130,-417], [-132,-419], [-132,-432],
    [-125,-439], [-125,-451], [-129,-455], [-129,-463], [-127,-465], [-127,-493],
    [-110,-636]
  ],
  "presa": [
    [-3681,4], [-3681,-38], [-3679,-45], [-3681,-49], [-3681,-58], [-3680,-59],
    [-3680,-79], [-3679,-83], [-3682,-86], [-3682,-90], [-3685,-93], [-3684,-121],
    [-3680,-125], [-3680,-127], [-3673,-136], [-3672,-139], [-3672,-149], [-3673,-150],
    [-3673,-159], [-3674,-160], [-3674,-169], [-3675,-170], [-3675,-181], [-3669,-187],
    [-3669,-199], [-3676,-208], [-3676,-211], [-3686,-222], [-3686,-238], [-3692,-244],
    [-3693,-258], [-3695,-262], [-3695,-270], [-3693,-272], [-3694,-284], [-3689,-289],
    [-3688,-296], [-3683,-303], [-3683,-307], [-3682,-308], [-3682,-325], [-3683,-328],
    [-3680,-332], [-3680,-340], [-3682,-342], [-3682,-344], [-3680,-352], [-3679,-369],
    [-3683,-373], [-3683,-386], [-3685,-388], [-3685,-393], [-3686,-394], [-3686,-411],
    [-3680,-418], [-3680,-422], [-3678,-424], [-3678,-437], [-3680,-439], [-3680,-455],
    [-3676,-462], [-3676,-507], [-3681,-514], [-3681,-527], [-3682,-530], [-3689,-538],
    [-3689,-556], [-3691,-561], [-3691,-577], [-3688,-584], [-3684,-588], [-3684,-592],
    [-3681,-596], [-3680,-610], [-3681,-611], [-3681,-619], [-3679,-625], [-3679,-630],
    [-3681,-632], [-3681,-636]
  ]
}
```

</details>
