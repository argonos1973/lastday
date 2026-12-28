# Un dia mas

Juego de supervivencia sin zombies en Godot 4.7, en solitario o en multijugador con servidor dedicado.

[Mapa y rutas](docs/AMPLIACION_MAPA.md) | [Helicopteros y coches](docs/HELICOPTERO.md) | [Pesquero y veleros](docs/VELERO.md)

## Como abrirlo

Opcion directa:

1. Haz doble clic en `outputs/Abrir_Un_Dia_Mas.command`.
2. Haz clic dentro de la ventana del juego para capturar el raton.

Opcion desde Godot:

1. Abre Godot 4.x.
2. Importa esta carpeta como proyecto.
3. Ejecuta la escena principal `res://scenes/Main.tscn`.

## Controles

- WASD o flechas de direccion: moverse
- Raton: mirar
- Clic en la ventana: capturar el raton si no responde
- Shift: correr
- Ctrl: agacharse
- F: interactuar
- L: linterna personal. Si aparece la opcion de cubrir un vehiculo con tela, L la coloca y F la retira desde fuera.
- Apache: 6 para ver desde fuera, raton para apuntar y clic izquierdo para disparar. El zoom con el boton derecho es opcional.
- Humvee: G para pasar a la torreta o dejarla. K abre el maletero con el vehiculo parado, desde dentro o junto al porton.
- R en un vehiculo: repostar en una estacion o usar la reserva, en tierra y en parado.
- I o Tab: mostrar u ocultar inventario
- T o Enter: abrir el chat. [Hablar con los supervivientes](docs/CHAT_SUPERVIVIENTES.md)
- V: voz entre jugadores humanos, nunca con bots
- En los veleros y el pesquero, 0 oculta o muestra los instrumentos.
- Gelliswick: en el muelle de Salinas, F junto a la escalerilla de popa. Sube dos escaleras, pulsa E junto a la rueda, G para levar el ancla y usa las flechas para navegar. [Guia del pesquero](docs/VELERO.md#gelliswick)
- Aurora: Mayus+L enciende o apaga el camarote. Manten Z para leer los instrumentos. Las luces de posicion son automaticas.
- Aurora: E para dejar el timon, Mayus+F para pescar a popa, C junto al fogon y Tab para comer. [Guia de los veleros](docs/VELERO.md)
- R: cambiar el objeto visible en la mano
- 1-4: usar los primeros objetos del inventario
- Escape: liberar o capturar el raton
- Q: salir del juego

## Mundo y supervivencia

- Movimiento 3D con camara controlada por raton.
- Estadisticas de supervivencia: salud, hambre, sed, energia y temperatura.
- Inventario por slots con peso, objetos iniciales y uso de comida, agua y vendas.
- Loot escaso en armarios, cajas, mochilas, coches y edificios.
- Base Lince y aeropuerto de La Vega: entra por la puerta TWR y sube los 80 peldaños hasta la cabina. Cada recinto tiene una armería y una tienda de intendencia con botín compartido.
- Mina La Veta: una sola entrada, tres niveles y cuatro frentes hasta 60 m bajo la bocamina. Equipa el pico del primer nivel y pulsa `F` frente a una veta. Usa `K` para fabricar con las piedras del suelo o `C` para recogerlas. Sigue las vías y los carteles de SALIDA para regresar.
- 86 zonas de aparicion, cuatro bots y 90 animales. Los bots pueden pilotar los ET-071 y Apache y conducir los Humvees libres.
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

Las Tejeras es una escena fija de Blender con edificios intactos y en ruinas. Los impactos del Apache y del Humvee dejan marcas, derriban arboles y pueden destruir las cinco casas del pueblo. La partida conserva los danos y el rebrote del bosque al reconectar o reiniciar.
