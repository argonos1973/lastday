# South Valley caves

Keep the two entrances off the map. The mountain loop runs under the existing
west and south summits. It must not introduce a third opening. Walking, flying
and dropping an item from above the ridge need different height queries.

## Rebuilding the rock and foliage

Use Godot 4.7 and Blender 4.2 from the project root. After changing the
passages, spurs or hollow peaks, rebuild both rock resources together:

```sh
godot --headless --path . --script tools/debug/BakeSouthCaves.gd -- --blender
blender --background --factory-startup --python-exit-code 1 \
  --python tools/blender/create_cave_growth.py
godot --headless --path . --import
```

- `south_caves_collision.res` contains the rock, pierced slopes and section
  map used for navigation and shelter. `south_caves.res` holds the matching
  render tiles, thin floor and slope meshes. Only clients load the visuals.
- `--blender` writes `build/tmp/south_caves.f32` before adding the cosmetic
  floor. The generator fits stems and roots to those actual triangles. It
  writes the packed, editable `outputs/Cuevas.blend` and exports only the six
  plant meshes to `cave_growth.glb`. Save manual edits elsewhere before
  regenerating. Do not export the reference rock, ground or cameras.
- Keep the thickets visible at distance even when smaller fronds fade. The
  ivy shader uses the active vertex colour and `cave_leaves.png`. None of
  the foliage in the GLB has collision. Trees flanking the rock use the
  normal harvest registry on both peers and an independent random seed.

The atlas is already in Git LFS. To rebuild it before running Blender, use
Python with Pillow and the original [ambientCG LeafSet017](https://ambientcg.com/view?id=LeafSet017)
2K JPG archive (CC0). The other scans are the project's Poly Haven `fern_02`,
`grass_bermuda_01` and `periwinkle_plant` (CC0).

```sh
python3 tools/blender/cave_atlas.py /path/to/LeafSet017_2K-JPG.zip
```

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
