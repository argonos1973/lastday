# ET-071 | Transporte militar de Cayo de Pinos

El ET-071 espera en el helipuerto de la base de Cayo de Pinos. Pulsa **F**
junto a una puerta y espera a que el rotor alcance el 95 % para despegar.
El aparato lleva un piloto y **cuatro pasajeros**: copiloto delantero, dos
asientos laterales traseros y un asiento de salto central. Quien entra con
el asiento de piloto libre gobierna el aparato; el resto viaja de pasajero
y sale por su propio costado con **F** una vez en tierra. Los supervivientes
bot tambien saben pilotarlo: cruzan el mar hasta una zona llana escaneada,
visitan la isla y vuelven a su helipuerto.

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

Se mantienen `RescueHelicopter` y `rescue_helicopter` como nombre de nodo
y clave de guardado. El servidor simula el vuelo y transmite los cuatro
ejes. Cada cliente mueve las piezas del GLB y usa sus anclajes para las
manos y los pies. Solo el piloto local necesita las pantallas en vivo.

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
"$GODOT" --headless --path . --script tools/debug/HelicopterNetworkRegression.gd
```

La prueba con ventana usa el personaje real y guarda las capturas en
`build/tmp/helicopter/`. La de red usa un servidor dedicado y dos clientes
locales, sin escribir partidas.

```sh
"$GODOT" --headless --path . --script tools/debug/HelicopterCrewRegression.gd
"$GODOT" --headless --path . --script tools/debug/BotFlightRegression.gd
```

La regresion de tripulacion cubre el embarque ordenado de cinco ocupantes,
la negativa del sexto, la salida escalonada sin apilar cuerpos, la posesion
de copiloto y cabina, el autopiloto (`autopilot_input`, escaneo de zona de
aterrizaje y vuelo autonomo completo) y el contrato de guardado con pasajeros
(`rider_save_state`/`restore_rider` por conexion). La regresion de vuelo de
bots recorre el ciclo entero: caminar al helipuerto, reservar, despegar del
cayo, crucero a 80 m, aterrizaje junto al objetivo en tierra firme y vuelta
a la base, ademas de la restauracion del viaje tras un reinicio del servidor.
