# Montaña a 900p y pausas de personajes/servidor

Mediciones en el ASUS Intel Graphics MTL del cloud, Godot 4.7 estable
`5b4e0cb0f`, Vulkan Mobile, 1600×900 y límite de 30 FPS. Las pruebas usan
contenedores privados; no modifican el mundo persistente. Los scripts, trazas
por fotograma, capturas y registros se conservan en
`build/tmp/cloud-montana-pausas/`, con las mismas etiquetas en
`.52:/home/sami/lastday-cloud/qa-montana-pausas/`.

## Aislamiento gráfico y recorrido

La escena de referencia reproduce las posiciones de la sesión `7b62a2fe`,
con semilla fija y hora 9,23. En el encuadre más pesado se intercala una
medición normal entre cada variante para detectar deriva. Son cinco segundos
por variante después de estabilizar la vista.

| Variante | GPU p95 |
| --- | ---: |
| Normal, antes | 53,5–54,3 ms |
| Sin sombras | 52,3 ms |
| Sin vegetación | 50,2 ms |
| Material plano en montaña | 18,4 ms |
| Material plano en suelo | 22,7 ms |
| Sin efectos | 54,0 ms |

La causa dominante era el muestreo de texturas a distancia. Cuatro importaciones
carecían de mipmaps: `rocky_terrain_02_diff_4k.jpg`,
`rocky_terrain_02_disp_4k.png`, `forest_leaves_02_nor_gl_2k.jpg` y
`forest_leaves_02_rough_2k.jpg`. Activarlos conserva su nivel de máxima
resolución, compresión, geometría, sombras y vegetación.

La comprobación principal es el mismo trayecto de 130 segundos, interpolando
14 posiciones y la orientación correspondiente; no es una captura estática.

| Recorrido completo | Antes (`baseline2`) | Mipmaps (`mips`) |
| --- | ---: | ---: |
| Fotogramas | 3006 | 3901 |
| FPS medios | 23,1 | 30,0 |
| Fotograma p50 / p95 | 42,68 / 53,02 ms | 33,33 / 33,69 ms |
| Fotograma máximo | 65,63 ms | 44,92 ms |
| GPU p50 / p95 | 41,93 / 52,41 ms | 18,89 / 22,13 ms |
| CPU p95 | 7,69 ms | 6,98 ms |

`mountain.gd` contiene las posiciones, el movimiento y las variantes.
`results.json` conserva todas las muestras. El ensayo `mips` usa las cuatro
texturas recompiladas como overlay sobre el mismo paquete Linux de referencia;
el registro confirma que las cuatro imágenes importadas contienen mipmaps.
Las capturas automáticas del aislamiento corresponden al peor rumbo de cada
versión, que cambia después de optimizar: no sirven como comparativa visual
con cámara idéntica.

Estos resultados separan el juego del codificador y la red. La comprobación
del paquete final con Selkies se registra por separado antes de activarlo.

## Personajes remotos

El primer perfil solo envolvía `Main._update_remote_players`. No incluía el
trabajo posterior de los modificadores del esqueleto ni la primera compilación
gráfica. `puppets.gd -- --animate` mide también el intervalo hasta
`frame_post_draw`, con cuatro personajes reales, diez cambios de equipo y dos
pasadas. Incluye la preparación de recursos y render que ejecuta la entrada
real al mundo. No hay simulación del servidor en esta escena.

La comparación completa es `puppets-full-warm-before` frente a
`puppets-avatar-warm-after`: el peor intervalo pasó de **1527,6 a 71,2 ms**.
El máximo restante corresponde a cambiar simultáneamente toda la ropa de
los cuatro personajes; no se afirma que todos los fotogramas estén por debajo
de 33,3 ms.

Las causas corregidas son:

- Instanciación de una correa antigua invisible: se conserva un soporte ligero
  y la banda visible sigue usando `RifleStrap`.
- Lectura y análisis repetido de vértices de manos y cascos. Los centroides
  por influencia dominante se comparten entre instancias; los ajustes usan
  todavía los huesos y matrices de cada personaje. Los datos se invalidan al
  editar la malla y una copia no hereda una caché válida del original.
- Ajuste repetido de la banda al cuerpo. La caché, limitada a 32 rutas, incluye
  geometría, crecimiento del material, matrices de reposo, índices de huesos
  y modo/lado de transporte. Los extremos siguen las anillas reales en cada
  actualización. Las variantes de camuflaje comparten la misma malla.
- Primer uso de modelos y materiales durante la partida. Se cargan los
  recursos comunes y se dibujan en la ventana real durante la carga. Dos
  personajes visuales temporales preparan los formatos de manos, prendas y
  correas; no tienen inventario, identidad de red ni colisiones activas.
  El equipo y la cámara del jugador permanecen intactos.

En el perfil detallado, el ajuste de manos de cuatro escopetas repetidas
consumía unos 137 ms; con los datos compartidos pasa a unos pocos milisegundos.
La botella requería unos 900 ms para construirse y otros 600 ms al dibujarse
por primera vez. Cargar el modelo sin dibujarlo no resolvía esa segunda pausa.

## Pausa independiente del servidor

Se copió la memoria de producción y se reprodujo su compactación/poda en el
HP `.23`, con el mismo motor, sin abrir una sesión ni ejecutar otra instancia
del servidor. El conjunto contenía 491, 500, 517 y 517 lugares conocidos.

| Tres repeticiones sobre la misma memoria | Total de los cuatro bots |
| --- | --- |
| Comparación exhaustiva anterior | 257,57 / 258,08 / 257,17 ms |
| Índice espacial | 18,12 / 17,49 / 17,05 ms |

Los diccionarios completos de salida son **idénticos**, incluidos entradas y
estadísticas. Se conserva la selección del vecino más cercano, el radio
estricto, el desempate por orden de inserción, la separación por prefijo y la
independencia de Y. Los registros con XZ no finitos se conservan fuera del índice.

Esto explica una pausa de la operación periódica de memoria; no atribuye
automáticamente a ella todos los picos de hasta 336 ms del servidor.
Los archivos `memory-before/after.json` y sus registros contienen la prueba.

## Regresiones

Pasaron `RifleStrapRegression`, `RifleGripRegression`, `HeadwearFitRegression`,
`PuppetBackpackRegression`, `ShotgunRegression`,
`SurvivorBotsAndCombatRegression`, `SprintStaminaRegression` y
`NavigationPerformanceRegression`. Las pruebas cubren también paquetes
idénticos de red, cambios reales de arma, geometría editada/duplicada, contactos
de las manos y ajuste de la banda sobre camiseta/chaqueta.

En la Intel pasaron `WorldEntryRegression` con la preparación real de equipo
y `ShotgunPresentationPreview`, incluidas las vistas de escopeta, M4 y
francotirador. La prueba de entrada comprueba que los personajes temporales no
alteran inventario, equipo, posición, cámara o ratón y se eliminan al terminar.

Los avisos ya existentes de recursos del renderer dummy al cerrar algunos
ensayos se distinguen de los errores de ejecución. Los perfiles de mundo
completo tienen además un fallo de cierre del harness reproducido en el
paquete anterior; solo se acepta después de guardar y completar las medidas,
nunca durante el recorrido.

## Validación del paquete publicado (`48c8c94c`)

El paquete exportado final repitió el mismo recorrido de 130 segundos dentro de
un streaming Selkies privado real a 1600×900/30 (TCP, codificador VAAPI H264 con
captura zero-copy confirmada en el registro), con la caché de vegetación horneada
del propio paquete:

- 3901 fotogramas en 130 s (**30 FPS**), p50 33,33 ms, p95 33,62 ms, máximo 74,0 ms.
- GPU p50 18,50 ms, p95 22,97 ms; CPU p95 7,88 ms.
- Navegador durante el recorrido: mediana **29,97 FPS** de vídeo, mínimo 29,1,
  latencia de entrada ~7 ms, dimensiones de vídeo 1600×900 confirmadas.
- Las cuatro texturas aparecen con mipmaps dentro del paquete final y el registro
  muestra `MOUNTAIN_BUILD 48c8c94c` (`video/results.json`, `route-meta.json`,
  `game.log` y `encoder.txt` en `build/tmp/cloud-montana-pausas/video/`).

La entrada al mundo con el paquete final pasó en el mismo hardware con caché
caliente (`entry_to_control` comparable al paquete anterior, 157,9 s en frío de
proceso) y las pruebas de bake/lobo/entrada no mostraron errores de ejecución;
los únicos errores posteriores al volcado de resultados son los avisos de
liberación del renderer ya presentes en el paquete anterior.

Controles con el paquete final (orquestador privado, HUD real): cursor nativo en
el inventario con captura conservada, cierre con Tab y con el botón Cerrar,
cámara al salir, tableta con movimiento+cámara simultáneos, Shift real con carrera
(`--expect-sprint`), cancelación de toques y toque de menú; la regresión de cable
`test_game_controls.cjs` pasó contra la sesión privada.
