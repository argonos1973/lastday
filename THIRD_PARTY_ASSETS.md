# Third-party assets

## Vehicles

The following Sketchfab models are licensed under
[Creative Commons Attribution 4.0 International (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/).
The game credits are also available from the gear menu.

| Original | Creator | Game asset and changes |
| --- | --- | --- |
| [AH-64DJP with AGM-114K Hellfire](https://sketchfab.com/3d-models/ah-64djp-with-agm-114k-hellfire-ce66d8b260cc453db926138a3f9332ba) | [Jeyhun1985](https://sketchfab.com/Jeyhun1985) | `apache.glb`: separate main and tail rotors, articulated cannon, cockpit controls, tandem seats and instrument mount. |
| [Ukrainian modified Humvee](https://sketchfab.com/3d-models/ukrainian-modified-humvee-e804fc759a744e4f9b96348713d5933a) | [42manako](https://sketchfab.com/42manako) | `humvee.glb`: baked bind pose, wheel and steering pivots, seats and driver controls. |
| [Jeep Willy - Wyend](https://sketchfab.com/3d-models/jeep-willy-wyend-dfdc3b3be30247b6a28beff6dc944f63) | [Francesco Coldesina](https://sketchfab.com/topfrank2013) | `jeep.glb`: simplified geometry, windscreen glazing, wheel and steering pivots, two front seats and rear bench. |

`tools/blender/adapt_lince_models.py` fits these models to the existing character
scale and exports them to `assets/models/props/`. It retains the source title,
author, URL and licence in the `Airframe` extras alongside a modification note.
The Vega and Senda bodies are built separately by `tools/blender/create_lince_fleet.py`.

## Mountain surfaces

The mountain shader uses the 2K diffuse and displacement maps from
[Rock Face 03](https://polyhaven.com/a/rock_face_03) by Dario Barresi
(photography) and Rico Cilliers (processing), released by Poly Haven
under [CC0](https://polyhaven.com/license). The original JPEGs live in
`assets/external/polyhaven/rock_face_03/textures/`. The game varies their
scale and colour in the shader.

## Autumn Clothes

- Creator: Ren Viro Store
- Source: [Autumn Clothes on Sketchfab](https://sketchfab.com/3d-models/autumn-clothes-a2bb7f5ce7ec4b09ad0ffd7e999fe1e0)
- License: [Creative Commons Attribution 4.0 International (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/)
- Used as adapted civilian jacket, trousers, boots and cap in `assets/characters/adapted/civil/`.
- Original FBX and texture files are retained in `tools/blender/sources/autumn_clothes/`; `tools/blender/adapt_autumn_clothes.py` fits them to the game character and Mixamo skeleton.

Changes: fitted to the game's character proportions, weighted to its Mixamo skeleton, and exported as separate wearable GLBs with game-ready material maps. Author credit is retained here as required by the license.
