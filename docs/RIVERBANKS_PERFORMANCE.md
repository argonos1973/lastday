# Riberas del pueblo y rendimiento

Comparación contra `8a4412b9` en el ASUS del cloud: Intel Graphics MTL,
Godot 4.7, Vulkan Mobile, 1280×720, detalle/escala/densidad 1, límite de
30 FPS. Contenedores privados con 2,5 CPU y 6656 MiB, sin red y con el
paquete de producción montado en lectura. La variante nueva aplica los
scripts, shader y textura reimportada sobre ese mismo paquete.

## Aspecto y geometría

La grava ocupaba toda la pendiente seca y su textura se repetía cada tres
metros. Los módulos planos de seis metros colocaban piedras y hierba a una
única altura: sus extremos quedaban elevados sobre el terreno inclinado.
La vegetación individual se añadía sin retirar esas plataformas.

Ahora la ribera expuesta mezcla tierra y hojarasca con grava fina junto al
agua. La textura repite cada metro y conserva mipmaps. Las plantas tienen
raíces individuales sobre suelo seco, tamaños variados y claros entre
grupos. Los tramos vecinos comparten lotes de 48 metros.

No cambian las alturas del terreno, colisiones, cauces, vados, profundidad
navegable ni consumo del RNG del mundo. Las capturas usan la generación
completa de `Main._create_mountain_river`; la antigua escena aislada
`ShorePreview` no reproduce por sí sola estas riberas.

## Dibujado y recorrido

Los lotes de vegetación de ribera del mapa pasan de **722 a 107**.
En los encuadres del vado y de la confluencia, ocultar únicamente esos lotes
retira respectivamente 42/60 llamadas de dibujado antes y 9/6 después.
La escena completa sigue dibujando edificios, árboles, peces y demás objetos;
esta reducción no equivale a reducir un 85% el coste total del juego.

Ambas versiones mantienen aproximadamente 30 FPS en esas vistas.
El p95 de GPU es 16,74 → 15,43 ms en el vado y 16,45 → 17,28 ms en la
confluencia: no hay una mejora general de GPU demostrada por estas muestras.

También se mide el mismo recorrido, desde `(9,0,345)` hasta `(9,0,435)`,
con primera visita, repetición y cambios rápidos de cámara. Cada aproximación
dura 16 segundos y cada ciclo de cámaras, ocho.

| Escenario | FPS antes → después | Fotograma p95 (ms) | Máximo (ms) |
| --- | ---: | ---: | ---: |
| Primera aproximación | 29,92 → 30,02 | 41,25 → 40,59 | 80,01 → 50,48 |
| Primer ciclo de cámaras | 30,20 → 30,22 | 39,05 → 41,21 | 42,96 → 45,27 |
| Segunda aproximación | 30,09 → 30,11 | 39,65 → 39,84 | 48,60 → 56,55 |
| Segundo ciclo de cámaras | 30,22 → 30,21 | 40,07 → 40,65 | 44,32 → 43,23 |

No hay fotogramas superiores a 100 ms ni muestras descartadas por ventana
oculta en ninguno de los dos recorridos. El rendimiento permanece comparable,
con menos objetos de ribera. Son medidas del juego en el servidor gráfico;
no incluyen codificación, transmisión o decodificación de vídeo.

## Verificación y reproducción

Pasan las regresiones de cauce, desembocadura, paso de barcos, natación,
consultas de agua (40.000 puntos), bosque y caché de hojarasca. La prueba
gráfica `RiverbankRegression` comprueba raíces reales de MultiMesh sobre
suelo irregular, cobertura de ambas orillas, agrupación de tramos y ausencia
de vegetación en canales bloqueados. El recorrido de barco conserva
2,40 m de calado físico mínimo.

Ejecutar las capturas con ventana, nunca `--headless`:

```sh
Godot --path . --script tools/debug/RiverMouthPreview.gd -- \
  --rivers --client-visuals --noon --cloud-mode \
  --cloud-vegetation-density=1 --measure \
  --preview-output=/ruta/al/repo/build/tmp/riberas rio-vado rio-confluencia

Godot --path . --script tools/debug/CombatFrameProfile.gd -- \
  --traversal --route=river --client-visuals --noon --cloud-mode \
  --cloud-vegetation-density=1 --secs=8 --captures \
  --out=/ruta/al/repo/build/tmp/recorrido-rio.json
```

Las pruebas de raíces y de caché también requieren renderer real.
`CloudLitterCacheRegression` necesita `-- --cloud-mode
--cloud-vegetation-density=1` y una ruta nueva en `LD_CLOUD_LITTER_CACHE`.

Evidencia local: `build/tmp/rivers-qa-8a4412b9/`, con capturas nativas,
registros de vistas y `walk-before/profile.json` / `walk-after/profile.json`.
Las capturas completas del Mac están en `build/tmp/rivers-before-8a4412b9/`
y `build/tmp/rivers-after-v1/`; sus contadores GPU son cero por limitación
del backend y no se usan como medida del coste GPU.
