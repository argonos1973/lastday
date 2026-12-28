# Third-party assets

## Vehicles

The following Sketchfab models are licensed under
[Creative Commons Attribution 4.0 International (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/).
The game credits are also available from the gear menu.

| Original | Creator | Game asset and changes |
| --- | --- | --- |
| [AH-64DJP with AGM-114K Hellfire](https://sketchfab.com/3d-models/ah-64djp-with-agm-114k-hellfire-ce66d8b260cc453db926138a3f9332ba) | [Jeyhun1985](https://sketchfab.com/Jeyhun1985) | `apache.glb`: separate main and tail rotors, articulated cannon, cockpit controls, tandem seats and instrument mount. |
| [Ukrainian modified Humvee](https://sketchfab.com/3d-models/ukrainian-modified-humvee-e804fc759a744e4f9b96348713d5933a) | [42manako](https://sketchfab.com/42manako) | `humvee.glb`: baked bind pose, wheel and steering pivots, seats, driver controls and articulated roof gun. |
| [Jeep Willy - Wyend](https://sketchfab.com/3d-models/jeep-willy-wyend-dfdc3b3be30247b6a28beff6dc944f63) | [Francesco Coldesina](https://sketchfab.com/topfrank2013) | `jeep.glb`: simplified geometry, windscreen glazing, wheel and steering pivots, two front seats and rear bench. |
| [Svitzer Gelliswick - Fishing boat 3D Scan](https://sketchfab.com/3d-models/svitzer-gelliswick-fishing-boat-3d-scan-172f7b2cddb942c4a6867e55bea4c47a) | [Sircher](https://sketchfab.com/Sircher) | `gelliswick.glb`: rescaled exterior scan, revised waterline, hull repairs, boarding gates, walkable decks, engine room, two cabins, lights and working bridge. |

`tools/blender/adapt_lince_models.py` fits the first three models to the existing character
scale and exports them to `assets/models/props/`. It retains the source title,
author, URL and licence in the `Airframe` extras alongside a modification note.
The Vega and Senda bodies are built separately by `tools/blender/create_lince_fleet.py`.

`tools/blender/create_gelliswick.py` keeps the original scan's texture and
attribution in the `SvitzerGelliswick` mesh node, with a summary of the refit.
The interiors and Salinas pier are new geometry, not part of the original scan.

## Las Tejeras and impact textures

The fixed village, its five ruined buildings and the square are authored in
`tools/blender/sources/las_tejeras.blend`. The following assets from
[Poly Haven](https://polyhaven.com/) are [CC0](https://polyhaven.com/license).
The Blender file includes the materials and fitted, simplified props.

- Walls and roofs: [Plaster Stone Wall 01](https://polyhaven.com/a/plaster_stone_wall_01),
  [Rough Plaster Broken](https://polyhaven.com/a/rough_plaster_broken),
  [Old Stone Wall 02](https://polyhaven.com/a/old_stone_wall_02),
  [Broken Brick Wall](https://polyhaven.com/a/broken_brick_wall),
  [Clay Roof Tiles 02](https://polyhaven.com/a/clay_roof_tiles_02) and
  [Roof Slates 02](https://polyhaven.com/a/roof_slates_02).
- Paving, timber and rubble: [Stone Pavers](https://polyhaven.com/a/stone_pavers),
  [Old Wooden Floor 02](https://polyhaven.com/a/old_wooden_floor_02),
  [Rough Pine Door](https://polyhaven.com/a/rough_pine_door),
  [Weathered Planks](https://polyhaven.com/a/weathered_planks) and
  [Burned Ground 01](https://polyhaven.com/a/burned_ground_01).
- Interiors: [Barrel Stove](https://polyhaven.com/a/barrel_stove),
  [Painted Wooden Table](https://polyhaven.com/a/painted_wooden_table),
  [Painted Wooden Chair 01](https://polyhaven.com/a/painted_wooden_chair_01),
  [Painted Wooden Bench](https://polyhaven.com/a/painted_wooden_bench),
  [Vintage Wooden Drawer 01](https://polyhaven.com/a/vintage_wooden_drawer_01),
  [Medical Box](https://polyhaven.com/a/medical_box) and
  [Wall Clock](https://polyhaven.com/a/wall_clock).
- Smaller props: [Wicker Basket 01](https://polyhaven.com/a/wicker_basket_01),
  [Wooden Broom](https://polyhaven.com/a/wooden_broom),
  [Wooden Crate 01](https://polyhaven.com/a/wooden_crate_01) and
  [Wine Barrel 01](https://polyhaven.com/a/wine_barrel_01).

`tools/blender/create_blast_scars.py` also combines the broken brick, plaster,
weathered planks and burned ground photos into the impact atlases.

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
