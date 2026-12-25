# LAST DAY: ampliación del mapa por fases

**Estado actual: el primer valle del norte ya está abierto desde la carretera de Cima.** Incluye el paso forestal, el lago, el refugio, el claro de aterrizaje, fauna y navegación de ida y vuelta. El siguiente paso recomendado es continuar la cordillera hacia el oeste para enlazar con el acceso de la presa de Valdebruma.

![Plano del terreno actual, los dos accesos probados y la propuesta de cordillera](AMPLIACION_MAPA.jpg)

En amarillo, recorridos a pie sobre el terreno de `4dff4ac0`. En azul discontinuo, una propuesta: **la cordillera todavía no existe**. El norte corresponde a valores de Z cada vez más negativos.

## Las seis fases

El orden y las superficies objetivo proceden del plan original de la conversación sobre las distancias en helicóptero. Las ubicaciones concretas de los accesos y la división de la fase 2 son propuestas de esta revisión.

| Fase | Objetivo original | Superficie objetivo | Estado y dirección |
| --- | --- | ---: | --- |
| 0 | Optimización y carga dinámica | Mapa de partida | Base operativa en el oeste: sectores de 256 m y precarga en la dirección de vuelo. Falta extenderla a otras regiones. |
| 1 | Valle Occidental, bosque, presa y embalse | 15 km² | Núcleo jugable en [Valdebruma](WEST_VALLEY.md): vado, aserradero, cascadas, central, esclusa y San Miguel inundado. |
| 2 | Cordillera nevada, minas y observatorio | 30 km² | **En curso.** Primer valle abierto al norte de Cima; faltan minas, enlace oeste con la presa y observatorio. |
| 3 | Ciudad industrial y aeropuerto | 50 km² | Suroeste, al sur del embalse. Conectar con la red de caminos del valle. No es la [ampliación del barrio actual](CITY_ROADMAP.md). |
| 4 | Llanuras y pantanos del sur | 65 km² | Prolongar el recorrido de las dos granjas del Valle del Sur más allá de las lomas. |
| 5 | Océano y archipiélago exterior | 96 km² | Este, más allá de Faro y Aguja. Conservar las cinco islas existentes y sus rutas. |

Las superficies son acumuladas y miden el **rectángulo exterior**, incluido el mar y las esquinas sin terreno. No son kilómetros cuadrados de tierra jugable. El objetivo final original era de 12 × 8 km. El ferrocarril abandonado y las cabañas de cazadores eran ideas complementarias para el oeste, no requisitos para abrir el norte.

## Dos accesos comprobados en el mapa actual

| Acceso | Inicio (X, Z), m | Último punto (X, Z), m | Ida | Vuelta |
| --- | --- | --- | ---: | ---: |
| A. Carretera de Cima | `(-155, -248)` | `(-110, -636)` | 406,7 m | 406,8 m |
| B. Extremo norte de la presa | `(-3681, 4)` | `(-3681, -636)` | 685,0 m | 685,0 m |

**A. Entrada principal.** Saliendo del pueblo hacia Cima, tomar el desvío a la derecha antes de empezar la subida. El paso llano entre las lomas evita las crestas que hay justo detrás del helipuerto. El trazado queda a más de 100 m de las 60 zonas de aparición.

**Evitar otra franja vacía.** En la banda de 100 m de ancho entre `X = -175` y `X = -75` hay 98 árboles registrados entre `Z = -360` y `-500`, pero ninguno en los siguientes 140 m hasta `Z = -640`. Empezar a mezclar el bosque actual con las coníferas antes de `-500`. Mantener claros irregulares, suelo forestal y copas visibles en los dos sentidos, también desde el aire.

**B. Regreso por Valdebruma.** Desde la punta norte del muro de la presa hay una ruta seca entre pinos, de la cota 53 a la 65,4 m. Reservarla para una senda estrecha hacia las minas, sin modificar las compuertas ni la navegación del embalse.

**Qué se probó.** Godot 4.7 en local, mundo generado sin red ni guardados, con el personaje de [WestValleyRegression](../tools/debug/WestValleyRegression.gd), las colisiones del terreno y 2.512 troncos en las dos zonas. Los cuatro trayectos terminaron sin bloqueo ni entrada en el agua. Los objetivos quedan 4 m antes del límite físico de `Z = -640`. Son pasos posibles por el terreno actual, no caminos ya señalizados. No se probaron bots ni vuelos en la región futura.

## Fase 2 propuesta

1. **Paso y primer refugio — realizado.** Primer tramo de 5 × 3 sectores al norte del acceso A (`X = -896…384`, `Z = -1408…-640`, unos 0,98 km²). El bosque cruza la unión, la ruta a pie funciona sin helicóptero y el valle tiene lago, refugio con agua/leña, fauna y un claro para aterrizar.
2. **Minas y enlace oeste.** Continuar desde el lago actual hacia el oeste entre coníferas, excavar las galerías y bajar por B a la presa. Así se cierra un circuito con la carretera de Valdebruma, sin obligar a desandar la expedición.
3. **Cumbres y observatorio.** Reservar el extremo noroeste para el observatorio. En `(-5500, -2200)` quedaría a 6,37 km del helipuerto de la ciudad: unos 3 min 19 s a 32 m/s en línea recta, sin ascenso ni aterrizaje. Introducir frío regional, refugios y nieve en altura sin enfriar toda la costa.

**Escala.** Hoy los extremos de [tierra](../scripts/GameConst.gd) y [mar](../scripts/SeaSwell.gd) abarcan 8,01 × 1,90 km (15,22 km²). Siete filas de 256 m llevarían el límite norte a `Z = -2432` y el rectángulo a 8,01 × 3,692 km (29,57 km²). La zona azul del plano, de 24 × 7 sectores, añadiría 11,01 km² de terreno nuevo entre `X = -5760` y `384`, sin ampliar el mar.

## Antes de continuar la cordillera

- **Terreno.** [WestTerrain](../scripts/WestTerrain.gd) usa `MOUNTAIN_NORTH` como origen de su mapa de alturas. Separar el nuevo perímetro del origen de Valdebruma para no desplazar el valle. Ajustar las barreras de [MountainRidge](../scripts/MountainRidge.gd) solo donde ya exista suelo con colisión.
- **Navegación.** En el acceso A, la [rejilla continental](../scripts/NavPathfinding.gd) empieza en `Z = -500` y [los bots](../scripts/bot_ai/BotCoastNavigation.gd) rechazan destinos más al norte. Enlazar ambos accesos con rutas regionales y validar ida, regreso y reanudación con navegación nativa y GDScript.
- **Vuelo.** El [ET-071](../scripts/RescueHelicopter.gd) tiene techo absoluto de 180 m y el [piloto automático](../scripts/bot_ai/BotFlightTravel.gd) limita el crucero a 150 m. Antes de crear cumbres de 300 a 500 m, adaptar el techo, la detección del relieve y los tiempos de ascenso y descenso. No reducir la velocidad.
- **Validación.** Comprobar las uniones a pie y en vuelo, la supervivencia, el guardado, la reconexión y el mapa web. Objetivos: 30 FPS en el ASUS y 60 FPS en el HP. Probar dos sesiones Cloud y separar los resultados de LAN de los de Internet por TURN.

<details>
<summary>Puntos de paso probados (X, Z en metros)</summary>

Tomar la altura del suelo en cada punto. Para la vuelta se invierte el orden.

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
