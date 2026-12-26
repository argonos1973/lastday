# LAST DAY: ampliación del mapa por fases

**Revisión de diseño tras la primera partida real en el valle norte:** la cordillera del norte **no será nevada**. Será una cordillera verde, con bosque, praderas, matorral, roca solo en los farallones y cumbres accesibles por valles y collados. La nieve permanente queda descartada como bioma y como objetivo visual.

El primer valle ya existe al norte de Cima, pero la revisión ha confirmado que todavía es un valle cerrado y demasiado pelado. Las siguientes fases deben convertirlo en el extremo este de una cordillera continua, unida a la base de Cima, a Valdebruma y a una costa norte ampliada. No debe quedar ninguna franja decorativa sin vegetación ni ningún camino que nazca de la nada.

![Plano revisado de la cordillera verde, el desagüe y las fases](AMPLIACION_MAPA.jpg)

## Diagnóstico del primer valle

Medido sobre el recurso horneado actual y con capturas renderizadas a mediodía:

- **Reparto forestal incorrecto.** Hay 3.648 árboles hornados, pero 1.341 están en la aproximación sur (`Z=-640…-500`). Dentro del valle quedan 2.307, casi todos en la mitad este: solo **110** están al oeste de `X=-600`. No hay ninguno en cotas bajas (`<35 m`) ni en cotas altas (`>92 m`). El resultado es una pradera enorme y paredes desnudas.
- **La línea de árboles es demasiado baja.** El horneado empieza a retirar bosque a 58 m y lo elimina a 92 m; el 53 % del área del valle está por encima de 92 m. El shader además convierte la altura en roca desnuda y pinta nieve permanente desde las laderas altas.
- **Los palos del refugio están mal escalados.** `wood_stick.glb` mide 5,29 m con escala 1,0. Con la escala normal de un palo (`0,28`) mide 1,48 m. Por eso aparecen “palos enormes” junto al refugio.
- **El camino sí empieza en la carretera, pero no lo parece.** El primer punto de la aproximación, `(-155,-248)`, coincide exactamente con un punto de la carretera de subida a Cima. Lo que falta es una bifurcación visible: rastro de tierra, huellas, hitos o señalización que lo una a la base/cima y continúe hacia el norte.
- **El lago está aislado.** Su agua solo existe dentro de la lámina del lago; no hay cauce, corriente ni continuidad hacia ningún río o mar.
- **La costa no llega al norte.** El mar jugable termina en `Z=-500`, mientras el primer valle llega a `Z=-1408`. Además el valle termina en `X=384` y la costa actual empieza cerca de `X=500`, dejando una franja nororiental sin construir.
- **El valle es un anfiteatro cerrado.** Las murallas y el fondo decorativo impiden salir hacia el oeste, el norte y el este. Eso fue aceptable para abrir el primer tramo, pero no debe ser la forma final de la cordillera.

## Regla de paisaje

La cordillera debe parecerse al resto del mundo: bosque mixto y coníferas, claros irregulares, praderas verdes, matorral, musgo y roca donde la pendiente lo exija. Las cotas altas no serán blancas por defecto. Se permiten pedregales, crestas desnudas puntuales y clima frío/ventoso, pero **no campos de nieve ni cumbres alpinas blancas**.

## Fases revisadas

| Fase | Objetivo | Contenido | Estado |
| --- | --- | --- | --- |
| 0 | Optimización y carga dinámica | Sectores de 256 m, precarga direccional y streaming en Valdebruma y el primer valle | Operativa, debe extenderse a cada nueva cuña |
| 1 | Valle occidental, bosque, presa y embalse | Valdebruma, vado, aserradero, cascadas, esclusa y San Miguel | Realizada |
| 2A | **Corregir el primer valle** | Eliminar nieve permanente, reforestar el valle, corregir palos del refugio y hacer visible la bifurcación desde la carretera de Cima | Realizada |
| 2B | **Desagüe del lago y costa norte** | Cauce continuo desde el lago hasta el río existente y el mar, franja costera nororiental y mar ampliado hacia el norte | Realizada en esta entrega |
| 2C | **Cordillera oeste y minas** | Unir el valle del lago con la presa de Valdebruma por pasos forestales, minas y un circuito de regreso | Siguiente |
| 2D | **Cordillera completa y observatorio** | Ampliar hasta el extremo noroeste, observatorio, refugios, fauna y rutas de altura sin nieve | Pendiente |
| 3 | Ciudad industrial y aeropuerto | Suroeste, al sur del embalse | Pendiente |
| 4 | Llanuras y pantanos del sur | Más allá de las granjas del Valle del Sur | Pendiente |
| 5 | Océano y archipiélago exterior | Este, más allá de Faro y Aguja | Pendiente |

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

1. **Cauce de salida.** La lámina actual (`(-552,-1135)`, cota 36,5 m) debe tener un desagüe permanente. La solución implementada es un río hacia el este/nordeste que cruza la entrada de Cima en un vado somero, baja por la franja costera interior y **se une al río existente antes de la desembocadura validada**. Así el agua del lago llega al mar de forma continua sin crear un segundo estuario ni mover marea, oleaje, barcas o puerto. El cauce debe tener profundidad, corriente, orillas, vados o pasos y continuidad altimétrica estricta: nada de tramos que suban aguas abajo.
2. **Cuña costera nororiental.** Extender terreno jugable desde el borde actual `X=384` hacia la costa, con bosque, ribera, playa o acantilado bajo según la pendiente. No debe ser un pasillo plano de relleno.
3. **Mar ampliado al norte.** La primera ampliación debe cubrir al menos la latitud del lago y del valle actual; el diseño final debe llegar al límite norte de la cordillera. La costa debe curvar o retroceder hacia el este para que las montañas no queden aplastadas contra el agua.
4. **Generación única.** `SeaSwell.BOUNDS`, la malla costera de Blender, el horizonte, la profundidad, las olas, los límites de navegación y el monitor web deben salir de las mismas constantes. No se acepta extender el agua visual sin colisión ni profundidad real.
5. **Hidrología integrada.** El desagüe debe responder en `depth`, `surface_y`, `current`, interacciones de beber/llenar, fauna, bloqueo de bots y minimapa. Si no es navegable, debe serlo por estrechez o pendiente de forma intencionada, no porque el agua sea decorativa.

Validación mínima: muestreo continuo lago-mar sin saltos positivos de cota, profundidad real en el cauce, unión visible con el río existente y continuidad hasta la desembocadura, costa caminable, barcas existentes sin regresiones, monitor actualizado y pruebas de cliente/servidor.

## Fase 2C — unir la cordillera con Valdebruma

Objetivo: dejar de tener una expansión pequeña y aislada al norte de Cima.

1. **Abrir un corredor occidental real.** Desde el valle del lago hacia el oeste, con valles, collados y bosque continuo. Las actuales murallas del anfiteatro solo se retirarán donde ya exista suelo físico, árboles, navegación y colisiones.
2. **Enlazar con la presa.** La ruta debe bajar hasta el acceso ya probado del extremo norte de la presa (`(-3681,4) → (-3681,-636)`) y cerrar el circuito Cima → lago → minas/paso oeste → presa → Valdebruma.
3. **Minas integradas.** Las galerías deben estar en laderas vegetadas, con entrada caminable, fauna excluida correctamente, botas/casco/lámpara si procede, suministros y navegación segura. No colocarlas como un recinto aislado en una montaña vacía.
4. **Bosque sin costuras.** La unión no debe repetir la franja vacía de 140 m que apareció entre Cima y Valdebruma. Cada sector nuevo se medirá por densidad de árboles, matorral y continuidad visual desde tierra y aire.
5. **Bots, fauna y vuelo.** Rutas regionales conectadas en ambos sentidos; fauna con territorios que crucen los collados; helicóptero por corredores inferiores a su techo o revisión explícita del techo solo cuando haya terreno real.

## Fase 2D — cordillera completa y observatorio

Objetivo final de la fase 2: una cordillera verde continua desde la costa norte hasta el extremo noroeste.

- Extensión orientativa del rectángulo norteño: hasta `Z=-2432` y hacia el oeste de Valdebruma, sin mover las cotas ni los sistemas ya jugables.
- Observatorio meteorológico en el extremo noroeste, alrededor de `(-5500,-2200)`, integrado con una ruta de montaña y no como un punto aislado en la cumbre.
- Refugios forestales, miradores, crestas accesibles por collados, cabañas de cazadores y restos de infraestructura forestal.
- Sin nieve permanente. Las cotas altas usarán pradera ventada, matorral, pinos retorcidos, musgo y roca.
- Revisar el techo de vuelo únicamente cuando existan cumbres o collados físicos que lo requieran. No aumentar el techo para atravesar murallas temporales.

## Decisiones técnicas para no romper el mundo actual

1. **Terreno por regiones enlazadas.** Mantener el primer valle como recurso horneado y añadir cuñas regionales compatibles (`contains`, `height`, `depth`, `surface_y`, `current`, árboles y streaming) en vez de agrandar indefinidamente una sola malla. Las juntas deben interpolar exactamente la misma altura.
2. **Nada de abrir murallas por adelantado.** Cada segmento de `MountainRidge` solo se retira cuando el terreno de detrás ya existe y tiene validación.
3. **Costa regenerada, no parcheada.** La extensión del mar se hará desde los scripts de Blender y las constantes compartidas; se regenerarán costa, fondo, horizonte, olas, peces, colisiones y monitor juntos.
4. **Caminos con origen y destino.** Toda senda nueva nace en una vía, pista o asentamiento existente y termina en otro lugar jugable. No más líneas de navegación sin lectura visual.
5. **Métricas de vegetación.** Cada horneado debe imprimir árboles por zona, altura y mitad este/oeste, además de matorral y continuidad de unión. Una expansión con grandes celdas vacías no se despliega.
6. **Despliegue.** Cualquier cambio de jugabilidad o terreno sigue la regla “mundo nuevo siempre”: exportar cliente y servidor, validar, archivar la partida anterior y arrancar un mundo nuevo. Las correcciones del monitor web se pueden publicar aparte, como ya se hizo con `0cffa130`.

## Accesos comprobados en el mapa actual

| Acceso | Inicio (X, Z), m | Último punto (X, Z), m | Ida | Vuelta |
| --- | --- | --- | ---: | ---: |
| A. Carretera de Cima | `(-155, -248)` | `(-110, -636)` | 406,7 m | 406,8 m |
| B. Extremo norte de la presa | `(-3681, 4)` | `(-3681, -636)` | 685,0 m | 685,0 m |

**A.** El inicio coincide con un punto de la carretera de Cima, pero la fase 2A debe convertirlo en una bifurcación visible. **B.** Sigue siendo la referencia para cerrar el circuito oeste de la fase 2C.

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
