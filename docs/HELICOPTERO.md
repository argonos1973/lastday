# ET-071 | Bases de la cima, la ciudad y Cayo de Pinos

Al iniciar un mundo hay **tres helic&oacute;pteros independientes**. Busca
el c&iacute;rculo amarillo con la H blanca dentro de cada recinto:

- **Cima:** sube por la carretera de la monta&ntilde;a del noroeste. Entra
  por la puerta principal y rodea la tienda izquierda hacia la torre de
  comunicaciones. El helipuerto queda entre la tienda y el muro del fondo.
- **Ciudad:** al cruzar la entrada, gira a la izquierda y sigue el camino
  frente a las tiendas hasta el extremo del recinto.
- **Cayo de Pinos:** se conserva el helipuerto original en la base de la isla.

Pulsa **F** junto a una puerta. Si el puesto de piloto est&aacute; libre,
espera a que el rotor alcance el 95 % y mant&eacute;n **Espacio** para subir.
En la cima, gana altura antes de avanzar hacia la torre. Si ya hay piloto,
viajar&aacute;s en una de las **cuatro plazas de pasajero**: copiloto, dos
asientos laterales traseros y un asiento de salto central. Para bajar,
espera al aterrizaje y pulsa **F**.

Las cinco plazas protegen de la lluvia, la nieve y el viento. Si subes
con la ropa mojada, se seca poco a poco. El fr&iacute;o puede seguir
haci&eacute;ndote da&ntilde;o mientras recuperas temperatura.

Los aparatos pueden volar a la vez. Cada uno conserva sus propios ocupantes,
su &uacute;ltimo aterrizaje y sus da&ntilde;os. Si no lo encuentras en la base,
otro jugador o un bot puede hab&eacute;rselo llevado. El monitor indica la
base de origen incluso lejos del helipuerto.

Los bots pueden elegir un vuelo para explorar las cinco islas o para
ahorrar tiempo en un viaje largo por tierra. Se acercan a pie, reservan
el aparato libre a menos de 30 m y vuelan solos. Buscan un claro en
tierra firme, no una azotea. Al bajar dejan el aparato libre mientras
exploran. Si sigue disponible, vuelven en &eacute;l al lugar de despegue.
Una amenaza, la proximidad de la noche o la falta de fuerzas o provisiones
pueden impedir la salida o acortar la visita.

## Mandos

| Maniobra | Teclado | Mando |
| --- | --- | --- |
| Avanzar / retroceder | W / S | Palanca izquierda arriba / abajo |
| Desplazarse de lado | Q / E | Palanca izquierda en horizontal |
| Girar | A / D | Palanca derecha en horizontal |
| Subir / bajar | Espacio / Ctrl | Palanca derecha arriba / abajo |

Al soltar los mandos, el aparato frena y queda en vuelo estacionario.
Para aterrizar, busca suelo seco y llano, reduce la velocidad y baja con
**Ctrl**. Deja espacio junto a una puerta para poder salir con **F**.

- **1**: piloto. La pantalla izquierda indica rotor, velocidad vertical y
  estado del fuselaje. La derecha muestra rumbo, horizonte artificial,
  velocidad horizontal y altitud sobre el nivel del mar.
- **2**: copiloto. **3** y **4**: ventanillas izquierda y derecha.
- **5**: cabina trasera. **6**: exterior. Mira alrededor con el rat&oacute;n;
  vuelve a pulsar la misma tecla para centrar la vista interior.
- **0**: vuelve a mostrar la ayuda durante siete segundos.

## Modelo y pruebas

| Base | Nodo de red | Clave de guardado | Ampliaci&oacute;n lateral |
| --- | --- | --- | --- |
| Cima | `SummitHelicopter` | `summit_helicopter` | 7,8 m |
| Ciudad | `CityHelicopter` | `city_helicopter` | 15,6 m |
| Cayo de Pinos | `RescueHelicopter` | `rescue_helicopter` | Sin cambios |

Una partida anterior restaura el aparato de Cayo y deja los dos nuevos en
sus bases. Un reinicio devuelve cada vuelo al &uacute;ltimo punto de aterrizaje
seguro; los restos de un aparato destruido permanecen donde se estrell&oacute;.
En multijugador, al reconectar un pasajero se recuperan su aparato y su asiento.
El servidor simula cada vuelo y transmite los cuatro ejes. Cada cliente mueve
las piezas del GLB y usa sus anclajes para las manos y los pies. Solo el
piloto local necesita las pantallas en vivo.

Para regenerar el modelo con Blender 4.2 y Godot 4.7, ejecuta desde la
carpeta del proyecto:

```sh
export TMPDIR=/Volumes/copia/Temporales/lastday_tmp
GODOT=work/godot4.7/Godot.app/Contents/MacOS/Godot
/Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup \
  --python-exit-code 1 --python tools/blender/create_rescue_helicopter.py
"$GODOT" --headless --path . --import
```

Conserva junto al GLB las dos texturas que extrae Godot
(`PinosWoodland` y `PinosCanvas`) y sus archivos `.import`.

```sh
"$GODOT" --headless --path . --script tools/debug/HelicopterRegression.gd
"$GODOT" --path . --script tools/debug/HelicopterRegression.gd -- --preview
"$GODOT" --headless --path . --script tools/debug/HelicopterBasesRegression.gd
"$GODOT" --headless --path . --script tools/debug/HelicopterBasesRegression.gd -- --autonomous
"$GODOT" --headless --path . --script tools/debug/HelicopterBasesRegression.gd -- --routes
"$GODOT" --headless --path . --script tools/debug/HelicopterBasesRegression.gd -- --west
"$GODOT" --headless --path . --script tools/debug/HelicopterNetworkRegression.gd
"$GODOT" --headless --path . --script tools/debug/HelicopterHitRegression.gd
"$GODOT" --headless --path . --script tools/debug/HelicopterCrewRegression.gd
"$GODOT" --headless --path . --script tools/debug/HelicopterPersistenceRegression.gd
"$GODOT" --headless --path . --script tools/debug/BotFlightRegression.gd
```

La prueba con ventana usa el personaje real y guarda las capturas en
`build/tmp/helicopter/`. `HelicopterBasesRegression` genera el mapa completo:
comprueba el acceso a pie desde las puertas de ambos recintos, el espacio
para los rotores y la cola, el despegue, el aterrizaje y el regreso de los
bots tras restaurar dos vuelos en curso. Con `--autonomous` dos bots
eligen sus destinos sin recibir una orden de vuelo, exploran y vuelven.
Con `--routes` salen de cada base continental hacia las cinco islas y
hacia la otra zona del continente. En Bajo de Sal vuelven desde el norte
por ambos lados del recinto hasta la puerta sur. Si el piloto muere a pie,
termina el viaje y queda libre el aparato. Con `--west` se prueban las seis rutas
de Valdebruma y el vuelo de un jugador mojado desde Cima hasta el aterrizaje
en San Miguel bajo la lluvia. No escribe partidas.

Las pruebas de red e impactos usan ENet local para comprobar los mandos,
los pasajeros y los da&ntilde;os en aparatos distintos. La de tripulaci&oacute;n
cubre las cinco plazas, la negativa del sexto ocupante, las salidas sin
apilar cuerpos y la reconexi&oacute;n en los tres aparatos. `BotFlightRegression`
comprueba el viaje de ida y vuelta entre Cayo y tierra firme, los viajes
interrumpidos y la carga de partidas anteriores.
