# South Valley caves

Keep the two entrances off the map. The mountain loop runs under the existing
west and south summits. It must not introduce a third opening. Walking, flying
and dropping an item from above the ridge need different height queries.

## Rebuilding the rock and foliage

Use Godot 4.7 and Blender 4.2 from the project root. Only after changing
the passages, spurs or hollow peaks, rebuild both rock resources together:

```sh
godot --headless --path . --script tools/debug/BakeSouthCaves.gd -- --blender
```

- `south_caves_collision.res` contains the rock, pierced slopes and section
  map used for navigation and shelter. `south_caves.res` holds the matching
  render tiles, thin floor and slope meshes. Only clients load the visuals.
- `--blender` writes `build/tmp/south_caves.f32` before adding the cosmetic
  floor: the two local mouth X/Z pairs followed by triangles (float32 XYZ).
  Use the survey to refit the reference cliffs, roots and hanging plants in
  `tools/blender/sources/cave_growth.blend`. The exporter does not place or
  regenerate plants. The reference rock is not part of the GLB.

Export the edited scenes independently, then import in Godot:

```sh
tools/stamp_version.sh
blender --background --factory-startup --python-exit-code 1 \
  --python tools/blender/create_cave_growth.py
blender --background tools/blender/sources/heritage/galeria.blend \
  --python-exit-code 1 --python tools/blender/export_heritage.py
godot --headless --path . --import
```

- `cave_growth.glb` has three collections per mouth. `Thicket` keeps the
  inner scan and its texture visible as far as the cliff. `Ivy` and
  `Understory` use the cutout shader and the same `cave_leaves.png`, exported
  from the packed `CaveLeaves` atlas. Keep `Canopy` active on those two
  layers: it holds the leaf tints and shade baked against the reference
  cliffs, not the cutout alpha. Keep the atlas and GLB together. The foliage
  has no collision. Harvestable trees use the normal registry on both peers.
- `heritage/galeria.glb` contains the six chambers, `Arcon` and two parts
  with a shared hearth origin. `Hogar` is permanent; `Lena` belongs to the
  finite fire action. Replacing burned fuel must not add a second stone ring.
  See [asset credits](../THIRD_PARTY_ASSETS.md) for the scans and foliage.

## Verification

Run each script with `godot --path . --script tools/debug/NAME.gd`. Put
`--headless` before `--script` for the first three checks and put script
arguments after `--`.

- `SouthCavesRegression`: run normally and with `--fallback-nav`. Checks the
  walk under both summits, intact roofs, wildlife, bots, shelter and storms.
- `SouthCavesPlayRegression`: checks all four bed frames against the sleeping
  animation, access from the aisles, storage, firewood and save restoration.
  Align sleepers with `cot_position` and `cot_yaw`, not the mattress centre.
- `SouthCavesNetworkRegression`: start one process with `--listen`, wait
  for `CAVE LISTENING`, then start a visitor. Repeat with `--dedicated` on
  the listener. Repeat both pairs with `--websocket` on both processes.
- With a renderer, run `MultiplayerPickupRegression` for simultaneous claims
  on supplies, fuel and beds. Empty stone rings must not restore spent wood.
- Run `SouthCavesCoverRegression` with a renderer, also at Cloud settings.
  The target inside each passage must be visible with the foliage hidden
  and disappear at all nine eye-level viewpoints with the foliage enabled.
- Use `SouthCavesPreview` with `--client-visuals --noon --sleepers` for the
  real forest and camps. Add `--fires` to compare light from the hearths.
  Neither chest should have a lamp. Use `--measure` for frame timings and
  `--preview-output=/absolute/path` for a separate capture directory.
