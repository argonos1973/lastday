# Third-party assets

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
