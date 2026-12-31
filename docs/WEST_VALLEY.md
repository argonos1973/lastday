# Valdebruma: the western valley

Leave the Summit base by the road, take the timber steps and wade across
the ford. The forest road runs west past the sawmill to the power station
and San Miguel. The machine hall is below the dam. The three marked aprons
are **landing sites**, not additional aircraft spawns.

From the sea, take a rowing boat through the estuary and the lake, then
follow the Summit branch upstream. At the lock, wait for the near gate,
row to the centre and stop. The opposite gate opens after the chamber
reaches the other level. The lock works in either direction. The side
streams and plunge pools are for exploration on foot, not boat shortcuts.

Look beside the hand pump at the sawmill for orange and fig trees. More
grow near the power station, the machine hall and San Miguel. Face the
trunk and press **F** to shake two pieces of fruit onto the ground. Use
**C** to collect one or right-click to eat it. The same controls work on
the mushrooms along the forest road and under the trees. Fruit ripens in
five real minutes and mushrooms return after 24 real hours. Players and
bots share the same harvest, including across a server restart.

## Starting locations

Players and the four bots share 60 clearings: 20 along the western road,
six additional starts in the South Valley and 34 in the original rotation.
Only new lives draw a start. A reconnect keeps its assigned position, even
if the first connection ended at the name prompt. During dedicated startup
the server waits for the terrain and the saved world before assigning bodies.

The initial census is still 81 animals. Valdebruma has six deer, four foxes,
two packs of three wolves, three pairs of birds and two bears. Ground patrols
use small connected forest grids instead of stretching the mainland grid
over the reservoir. Hunting retains the lower replenishment thresholds
and cooldowns; a reserve territory is not an extra animal.

## Rebuilding the valley

Run from the project root with Godot 4.7 and Blender 4.2. The first pass
supplies the actual rock profiles to Blender. The final pass probes the
imported solids for walkable yards and boat clearance, so the order matters.
The Blender script rebuilds `outputs/Valle-Oeste/Valdebruma.blend` from
scratch. Keep manual edits elsewhere.

```sh
godot --headless --path . --script tools/debug/BakeWestValley.gd -- --scarp-survey
blender --background --factory-startup --python-exit-code 1 \
  --python tools/blender/west_valley.py
godot --headless --path . --import
godot --headless --path . --script tools/debug/BakeWestValley.gd
python3 tools/web/generate_coast_map_features.py
```

Keep `west_terrain.res`, `west_surface.res`, `west_landmarks.glb` and
`west_landmarks_physics.glb` together in `assets/models/environment`.
The client replaces the old dam and both lock panels with the fixed
`heritage/presa.glb`. Edit `tools/blender/sources/heritage/presa.blend`
and export with `tools/blender/export_heritage.py`, not the valley bake.
Keep `Dam`, `DamTrim` and `Spillway` relative to `WestTerrain.DAM` and
`Sluice` relative to the moving gate top. The spillway UVs separate the
chutes (U 0-1) from spray (U 2-3); neither changes the navigable water.
Check `WestValleyPreview` views `compuertas`, `caseta`, `aliviadero` and
`barca-esclusa` and run `WestStreamingRegression` after a reimport.

If the mainland forest models change, rebuild `west_crowns.png` from those
models with `godot --path . --rendering-method gl_compatibility --script
tools/debug/BakeAlpineCrowns.gd -- --west`, then import the atlas. Omit
`--west` to rebuild the separate mountain atlas.
The generated `escarpes.json` and editable Blender scene are not runtime
dependencies. The tactical map generator runs `tools/web/WestMapSurvey.gd`
headlessly to read the shipped heights, roads and waterways. Set `GODOT_BIN`
if Godot 4.7 is not in `work/godot4.7` or on the path. The houses come from
the Blender source; neither cave entrance is a map feature. Run
`node tools/debug/BotPlanMonitorBrowser.cjs --map-only` with the monitor
snapshots and Playwright before publishing the two monitor pages and scripts.
`#valdebruma`, `#embalse` and `#cascadas` open the corresponding map views.

## What streams

- The survey starts at X = -5760 m and joins the old apron at X = -640 m.
  Its 1281 by 513 samples are 4 m apart. Both the height query and the
  client mesh split each quad like `HeightMapShape3D`. Keep the original
  mainland navigation grid; only the four yards need local grids.
- The floor, structures, lock, tree index and boats exist without a camera.
  A dedicated server loads neither the surface meshes nor the visual GLB.
  The relief and landmark shells stay visible on the client at distance.
  The 256 m sectors stream tree batches, bank vegetation and fittings.
  They do not unload simulation state.
- A moving aircraft or boat requests a leading sector up to eight seconds
  ahead, capped at one tile. Use observed hull motion for a remote rower:
  the passenger has no walking velocity and the throttle is not replicated.
  Walking trunks are independent of the rotor and crown collision tests.
- The bake retains the original 33,057 pines and firs and their harvest IDs.
  Mainland trees, birches and windswept pines bring the western total to
  157,541, plus 880 willows. Near sectors group each species into 64 m
  patches. A deterministic pass then adds 4,137 mixed trees along the whole
  old apron without moving one existing trunk or shifting one harvest ID.
  A cut tree must stay hidden if its sector was absent when depletion
  arrived. Recreate growth from the original transform and saved time,
  not a previously scaled instance. Restore saved cuts only after the
  mainland, western and pass registrations all exist.
- Distant mainland and western crowns share `west_crowns.png`; full-size
  alpine conifers use the mainland visibility horizon instead of the short
  scrub range.
- The food survey runs last, without consuming the mainland placement RNG.
  There are 157 orange trees, 154 fig trees and 10,162 mushrooms. Only
  nearby mushroom cells create actions. The host covers each player and
  the bots' wider search area. Evicting a cell never clears depletion or
  creates a new deadline. Mushroom IDs use position, not array order.
- The lock belongs to the world, not to the boat or either player. Save
  its stroke with the hulls. A late observer must also see an unoccupied
  hull rise when its rower disconnects. Only `west:hello` peers receive
  the new fleet. Do not reuse the lake boat as a fallback for an unknown ID.

## Verification

Use isolated processes with no production connection. Run the following
with `godot --headless --path . --script tools/debug/<name>Regression.gd`.
Pass user flags after `--`.

| Test | Checks |
|---|---|
| `WestSpawn`, repeat with `--fallback-nav` | Open starts, local food, camps, routes to water, predator grace, species counts, patrols and replacements |
| `BirdRoute`, `SavePosition`, `ServerSave`, `PhantomPeer --boot` | Shared circuits, saved sectors, interrupted creation and joins during generation |
| `WestValley`, repeat with `--fallback-nav` | Summit steps both ways, 4.39 km of road, four interiors, aprons, ten pool exits and drinking and refilling on 16 banks |
| `InventoryWaterCraft` | Body reach, rock occlusion, turning away and interrupted refills |
| `WestRiver` | 5.76 km survey, 0.45 m fords, physical gates and a beach boat travelling both ways, reloading mid-stroke each way |
| `WestBotPassage`, repeat with `--downstream` | Autonomous departures from both ends, occupied berths, provisioning, rest, three restores and return |
| `HelicopterBases --west` | City and Summit to each apron, on-foot visits and return flights |
| `ServerWorld`, `ServerHarvestables`, `NavNative` | Presentation-free generation, stable resources and navigation parity |
| `MushroomRegrow`, `ServerRestart` | Real-time regrowth, saved fruit and shared harvest deadlines |
| `InteractionRaycast` | Third-person aiming at fruit and mushrooms, body reach and wall occlusion |

For `WestLockNetworkRegression`, start `--listen` on loopback, then a
rower with no flags after `LOCK LISTENING`, then `--observer` after
`LOCK LIFTING`. Repeat with `--websocket` on **all three** processes.
The observer checks the hull through the rower's disconnect.

Use a real renderer for `WestStreamingRegression -- --client-visuals --noon`,
`RiverbankRegression`, `AlpineForestRegression`, `NearGroundCoverRegression`
and `ForestDetailsRegression`. Dummy MultiMesh readback is not evidence of
placement or regrowth. Also run `MultiplayerPickupRegression` graphically,
then repeat with `-- --websocket` to check simultaneous harvests, interrupted
actions, inventory and late observers. For `CloudForestLodRegression`, pass
the full launcher settings below: `--cloud-mode` alone uses different
visibility and LOD radii.

```sh
cloud="--cloud-mode --cloud-fps=30 --cloud-render-scale=1.0 --cloud-detail=1.0"
cloud="$cloud --cloud-visibility=1.0 --cloud-vegetation-density=1.0"
cloud="$cloud --cloud-lod-threshold=2.0 --cloud-tree-lod-enter=180 --cloud-tree-lod-exit=260"
godot --path . --rendering-method mobile --rendering-driver vulkan \
  --script tools/debug/CloudForestLodRegression.gd -- $cloud
for route in west west_flight; do
  godot --path . --resolution 1920x1080 --rendering-method mobile \
    --rendering-driver vulkan --script tools/debug/CombatFrameProfile.gd -- \
    --client-visuals --noon --traversal --route="$route" --secs=8 \
    --keep-window-size --out="$PWD/build/tmp/$route.json" $cloud
done
```

`west` samples approaches and rapid camera changes twice per site. It moves
the actor along fixed paths, not by walking. `west_walk` instead holds
forward along the real path to the pier. `west_flight` starts at 150 m over
the Summit pad and flies to the belfry at full throttle with view changes.
Record the actual viewport in `COMBAT_PROFILE_READY`, not just the requested
resolution. Do not mix engine timings with decoded video frame intervals.

## Local measurements before the mixed forest

Apple M2, 8 GB, Vulkan Mobile, 1920 by 1027 actual pixels, scale 1, 30 fps
cap. These are development runs, not Internet or Linux benchmarks. Times
are milliseconds; the two final columns count frames, not percentages.

| Scenario | Frames | p50 | p95 | p99 | Max | CPU/GPU render p95 | >50 | >100 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Flight before filtering walking trunks | 3923 | 33.34 | 34.03 | 38.54 | 114.27 | 1.91 / 10.73 | 35 | 2 |
| Flight after filtering | 3932 | 33.33 | 34.19 | 35.41 | 84.01 | 2.19 / 10.58 | 6 | 0 |
| Pass, first approach | 479 | 33.36 | 34.54 | 42.89 | 98.15 | 4.21 / 16.73 | 3 | 0 |
| Ford, first approach | 478 | 33.32 | 35.36 | 50.49 | 102.78 | 2.95 / 12.80 | 7 | 1 |
| Ford, repeat | 479 | 33.35 | 34.77 | 48.66 | 102.66 | 2.33 / 12.86 | 4 | 1 |
| Dam, first approach | 479 | 33.33 | 34.31 | 35.34 | 98.32 | 1.35 / 8.36 | 2 | 0 |
| Village, first approach | 480 | 33.30 | 34.45 | 35.59 | 103.73 | 1.39 / 10.95 | 1 | 1 |

The two flights followed the same path at 32 m/s. The largest remaining
flight spike coincided with a camera change. The 16 ground scenarios kept
5,764 frames, dropped none for occlusion and recorded 21 frames over 50 ms,
three over 100 ms. The highest reported video memory reading across the
final flight and ground runs was 1,979 MiB.

Ground timings vary: an earlier repeat at the ford reached 412 ms. The
instrumented run still recorded system-wide swap activity on both visits.
Neither the renderer timings nor the measured script sections explain
the entire delay. Check the actual pilot and walking controls on the
streaming host before drawing conclusions about player-visible stalls.

## Local measurements with the mixed forest

On the same Mac and route the repeat flight held 30 fps over 3,932 frames
(p95 34.75 ms, maximum 81.30 ms). Six frames exceeded 50 ms, none exceeded
100 ms. The first flight was less smooth: a 1.67 s pause coincided with a
camera switch. Do not use the repeat alone to assess the first flight.

Across the 16 ground scenarios, 84 of 5,577 frames exceeded 50 ms and 34
exceeded 100 ms. The longest pause was 1.24 s on the return to the pass.
The system swapped 5.7 GiB in and 6.8 GiB out during the run. This does
not isolate the cost of streaming. Check the pass in both directions on
the cloud host as well as the ford, sawmill and flight.
