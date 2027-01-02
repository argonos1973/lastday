# Un dia mas

Juego de supervivencia sin zombies en Godot 4.7, en solitario o en multijugador con servidor dedicado.

[Mapa y rutas](docs/AMPLIACION_MAPA.md) | [Casas y atalayas](docs/CONSTRUCCION.md) | [Aeronaves y coches](docs/HELICOPTERO.md) | [Pesquero y veleros](docs/VELERO.md)

## Como abrirlo

Opcion directa:

1. En Mac, haz doble clic en `tools/Lanzar Cliente.command`.
2. Haz clic dentro de la ventana del juego para capturar el raton.

El cliente local y la nube usan el renderizador Mobile. Si tu equipo no admite Vulkan, puedes arrancar con `./tools/Lanzar\ Cliente.command --rendering-method gl_compatibility` desde la terminal. En ese modo los colores pueden variar.

Opcion desde Godot:

1. Abre Godot 4.7.
2. Importa esta carpeta como proyecto.
3. Ejecuta la escena principal `res://scenes/Main.tscn`.

## Controles

- Flechas de dirección: caminar. Al volante también puedes usar WASD.
- Raton: mirar
- Clic en la ventana: capturar el raton si no responde
- Shift: correr
- Ctrl: agacharse
- F: interactuar. C: recoger. Mayús+C: coger en la mano sin comer, vestir ni abrir el objeto. También puedes elegir «Coger en la mano» con clic derecho en el inventario o arrastrar el objeto a las manos.
- H o «Guardar»: dejar las manos libres. Si recoges una pila con Mayús+C, llevas una unidad en la mano y el resto en el inventario. Una caña o un fusil se cuelgan del hombro si hay sitio.
- A pie, Q abre y cierra el cuaderno de construcción, incluso con Mayús pulsada. En pantalla táctil, toca «Obra [Q]». K sigue abriendo Fabricación o el contenedor cercano y cancela la vista previa o el trabajo en curso.
- Casa de obra: F mirando la cama para dormir, D para levantarte. Frente a la sartén, C o F cocina una ración de carne o pescado en 10 s. K cancela sin gastar la comida.
- Mapas de pared: pulsa F para ver tu posición en el mundo. Amplía con la rueda, arrastra con el botón izquierdo y cierra con F o Esc.
- Prismáticos: apunta y pulsa F para recoger y mirar. Clic derecho para volver a mirar con ellos en la mano o doble clic en el inventario. Rueda: aumento. F o Esc: bajarlos. H: guardarlos sin salir antes de la vista. El telescopio del observatorio se usa con F y se queda allí.
- L: faros al volante, incluso en marcha. En el Humvee, Mayús+L controla el foco del techo por separado. En el ET-071, pulsa L para encender el foco y mantén el botón derecho mientras mueves el ratón para apuntar. Al soltarlo vuelves a tu vista y el foco conserva el ángulo.
- A pie, L enciende o apaga la linterna, incluso junto a un vehículo. Con el motor parado y sin ocupantes, E coloca la tela de camuflaje y F la retira.
- Coches: W acelera, A/D giran, Espacio frena y Mayús + giro permite derrapar. En automático, S frena y luego da marcha atrás. M cambia a manual y Q/E bajan y suben de marcha. Pulsa 0 para ver los controles.
- Al volante, sigue la flecha amarilla de FUEL para repostar o la azul de CAJA para llegar al punto de obra más cercano con existencias. Si se agotan las cajas, verás los minutos hasta la próxima.
- K con el coche parado: abre el maletero desde dentro o junto al portón trasero. Doble clic para guardar o sacar una unidad. [Capacidades y conducción](docs/HELICOPTERO.md#carretera-y-camper).
- Senda: en parado, F junto a la corredera permite entrar y salir sin ocupar el volante. G cambia entre la cabina y la camper; 3 y 4 son las vistas del interior y la cocina. Atrás, C cocina una ración de pescado o carne y B permite dormir o despertar. Al volante, C pliega o despliega el interior.
- Disparos: los cristales y los huecos dejan expuestos al conductor y a los pasajeros. La chapa y el blindaje sirven de cobertura frente a otros jugadores y a los bots.
- Apache: 6 para ver desde fuera, raton para apuntar y clic izquierdo para disparar. El zoom con el boton derecho es opcional.
- Humvee: sube con F y pulsa G para pasar a la torreta. Si conduces, frena antes. 1: mira, 6: exterior. Apunta con el ratón, clic izquierdo para disparar y derecho para acercar. G vuelve a la cabina.
- Cessna 172 anfibia: en La Vega, acelera con W, gira con A/D y despega con Espacio a partir de 83 km/h. Ctrl para descender y S para frenar. Las ruedas se recogen solas para amerizar. En parado, S + A/D permite apartarse de un obstáculo. [Vuelo y amerizaje](docs/HELICOPTERO.md#cessna-172--la-vega-y-los-llanos).
- R en un vehiculo: repostar en una estacion o usar la reserva, en tierra y en parado.
- Tab: mostrar u ocultar el inventario
- T o Enter: abrir el chat. [Hablar con los supervivientes](docs/CHAT_SUPERVIVIENTES.md)
- V: voz entre jugadores humanos, nunca con bots
- En los veleros y el pesquero, 0 oculta o muestra los instrumentos.
- Gelliswick: en Salinas, F junto a la escalerilla de popa para subir en tercera persona. D duerme o despierta en el mismo sitio, B usa una cama. Sube dos escaleras, pulsa E junto a la rueda, G para levar el ancla y usa las flechas para navegar. [Guía del pesquero](docs/VELERO.md#gelliswick)
- En el puente del Gelliswick, L enciende o apaga las luces del puente. Mayús+L controla las cubiertas inferiores. Las luces de navegación siguen siendo automáticas.
- Gelliswick y Aurora: cada uno empieza con su propio auxiliar. En parado, Mayús+J para saltar al bote o volver al barco. Y para soltar el cabo o amarrar un bote vacío cercano.
- Pesca en el Gelliswick: pulsa F junto a una de las dos cañas de popa. Con la caña en la mano, mira al mar y pulsa F o haz clic izquierdo para lanzar. H la guarda.
- Aurora: Mayus+L enciende o apaga el camarote. Manten Z para leer los instrumentos. Las luces de posicion son automaticas.
- Aurora: E para dejar el timón y Mayús+F para pescar a popa. [Guía de los veleros](docs/VELERO.md)
- Cocina en ambos barcos: ve al fogón junto a las literas, pulsa C y espera 10 segundos. Tab para comer. En el Gelliswick puedes correr con Mayús también por el interior.
- H: guardar lo que tienes en la mano. J: equipar un objeto de los hombros.
- R con un arma de fuego: recargar
- 1-4: cambiar la vista de la cámara
- Escape: liberar o capturar el raton
- Punto (`.`): salir de la partida tras 5 segundos. Esc, K u otro punto cancelan la salida. En el navegador, K y el punto conservan la captura del ratón.

### De la mina a la casa

1. **Materiales.** Detente de pie a menos de 8 m del suministro. Cuando veas «Recoger caja de obra», pulsa **F** o **C**. Si aparece otra acción, pulsa **Q → Intro** o toca **Obra [Q] → Recoger caja**. En 4 s la caja queda a tus pies, no en la mochila. Con el pico, elige «Extraer piedra de obra» en un frente de la mina. Con el hacha de acero, elige «Talar para obra» ante un árbol adulto. Cada troza se puede serrar para sacar una viga y dos tablas, ocho tablas o un fardo de tejuelas.
2. **Transporte.** Con las manos libres, **F** engancha y suelta el trineo. A pie, detrás del vehículo parado, **Q** abre directamente la carga de obra. La Vega admite tres bultos de madera larga y la Senda dos. Descarga junto a la obra: no se gasta material del maletero.
3. **Casa.** Monta cimiento, suelo, pilares, paredes, marco, hoja y tejado. En «Presentar pieza», **R** gira o cambia de lado, **Q/E** elige el vano y la **rueda** cambia la distancia o la planta. De pie y quieto, pulsa **Intro** para trabajar. **K** cancela la vista previa o el trabajo sin gastar material. El arcón se abre con **F** o **K** y no tiene cerradura propia.
4. **Accesos.** Cierra la puerta o el portón con **F** y, en «Cierres y obra», instala una cerradura con dos llaves físicas o un candado de cuatro cifras. Al cerrar, vuelve a bloquearse incluso para el dueño. Entrega una copia desde «Carga y llaves → Soltar una»; el compañero la recoge con **F**. El permiso de obra no abre puertas. La chapa y el tipo de proyectil cambian la resistencia.
5. **Altura y camuflaje.** Refuerza tres caras por nivel. Elige plataforma maciza con escalera exterior o plataforma con hueco, escala y trampilla. **F** abre la trampilla. A 2,70 o 5,40 m puedes izar por un lado libre. Usa la tela como pantalla, toldo de lluvia o red de tejado. Oculta, pero no detiene disparos.

**[Cama y cocina del Aurora](docs/CONSTRUCCION.md#cama-y-cocina-del-aurora).** Al completar el módulo de entrada se instalan sin materiales adicionales. Deja libre el fondo y el lado de las bisagras; el arcón va en el otro lateral. Si ya tenías casa, monta los dos muebles desde **Q → Casa**.

[Cuaderno ilustrado](docs/CONSTRUCCION.pdf) · [English field manual](docs/CONSTRUCCION.pdf#page=13) · [Recetas y seis ejemplos](docs/CONSTRUCCION.csv) · [Cierres, daños y reparaciones](docs/CONSTRUCCION.md#resistencia)

### Conducir y cruzar un río

Pulsa **F** junto a la puerta. La caja empieza en automático: **W** acelera, **A/D** giran y **Espacio** frena. **S** frena primero; mantenla con el coche parado para dar marcha atrás. Pulsa **F** en parado para bajar.

**Mayús** acciona el freno de mano. Entra en una curva con velocidad, gira y pulsa **Mayús** para derrapar. Los neumáticos chirrían sobre asfalto y arrastran grava en tierra. Suelta la tecla y corrige el giro para recuperar el agarre. Para repostar, busca uno de los [nueve surtidores FUEL](docs/HELICOPTERO.md#combustible-y-guardado).

**M** alterna entre automático y manual. En manual, **Q** baja una marcha y **E** sube una (`R`, `N`, `1` a `5`). Para retroceder, detente, pasa por `N` hasta `R` y acelera con **W**. **0** muestra los mandos.

Busca una orilla con poca pendiente y entra despacio. Puedes vadear hasta **50 cm** incluso fuera de carretera. Si aparece **Agua profunda**, retrocede por donde entraste.

## Mundo y supervivencia

- Movimiento 3D con camara controlada por raton.
- Estadisticas de supervivencia: salud, hambre, sed, energia y temperatura.
- Inventario por slots con peso, objetos iniciales y uso de comida, agua y vendas.
- En La Ferrera, busca conservas, fruta y agua en el economato y vendajes en el dispensario. Los suministros son compartidos y no reaparecen al cargar la partida.
- Base Lince y aeropuerto de La Vega: entra por la puerta TWR y sube los 80 peldaños hasta la cabina. Cada recinto tiene una armería y una tienda de intendencia con botín compartido.
- Un disparo rompe el cristal que alcanza. Puedes volver a disparar por el hueco, pero los marcos de metal siguen parando las balas.
- Mina La Veta: una sola entrada, tres niveles y cuatro frentes hasta 60 m bajo la bocamina. Equipa el pico del primer nivel y pulsa `F` frente a una veta. Usa `K` para fabricar con las piedras del suelo o `C` para recogerlas. Sigue las vías y los carteles de SALIDA para regresar.
- 86 zonas de aparición, cuatro bots y 90 animales. Los bots usan los coches, las aeronaves y los barcos libres. En Salinas pueden sacar el pesquero, pescar y devolverlo al muelle.
- Dos muelles y once islas. En el camino de las granjas a Salinas, el desvio de Las Tejeras lleva a la plaza, la fuente y cinco edificios con provisiones.
- Ciclo de dia y noche de 10 minutos reales.
- Frio aumentado durante la noche.
- Linterna que consume pilas.
- Refugio con cama, guardado y baul.
- NPC humano hostil que patrulla, advierte, persigue y ataca.
- Guardado de posicion, estadisticas, inventario, hora, baul y contenedores ya saqueados.
- Sonidos incluidos: pasos en hierba, grava/carretera y madera, ambiente de dia, ambiente de noche y viento.
- Soporte para reemplazar arboles, coches, casas, gasolinera, comisaria, refugio, punto de radio, brazo y sonidos con assets externos.
- Assets Quaternius integrados desde los zips de la raiz: vehiculos, humano hostil, cuchillo, contenedores, barreras, farolas, sofa, baul, barriles, palets, bolsas de basura, tuberias, bloques, senales y torre de agua.
- Assets Kenney integrados desde los zips de la raiz: hierba, hierba alta, parches de hierba, rocas, tienda, cama enrollada, cajas, baules, piezas de suelo, puerta, tejado, metal oxidado, tablones y hoguera.
- Assets de `trees.zip` integrados como arboles naturales por textura con transparencia.
- Assets Quaternius Stylized Nature MegaKit integrados: arboles comunes, arboles retorcidos, algunos arboles muertos, hierba alta/corta, helechos, arbustos, plantas y rocas con texturas.
- Paisaje ampliado: montanas alrededor del mapa, campos de hierba alta, mas bosque, rocas grandes y laderas visuales para cerrar el horizonte.

## Notas de diseno

Los [107 edificios del mapa](docs/HELICOPTERO.md#edificios-y-reparaciones) conservan los daños por sectores. En Las Tejeras, solo uno de los cinco edificios puede estar derrumbado a la vez. Los mapas de los refugios y el monitor muestran los daños y el avance de la obra. Las casas construidas por jugadores no se reconstruyen solas.
