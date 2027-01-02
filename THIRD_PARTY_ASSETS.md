# Third-party assets

## Vehicles

The following Sketchfab models are licensed under
[Creative Commons Attribution 4.0 International (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/).
The game credits are also available from the gear menu. Run
`python3 tools/blender/pack_model_credits.py` after editing the Sketchfab
tables to update the offline copy in `assets/models/credits.tres`.

| Original | Creator | Game asset and changes |
| --- | --- | --- |
| [AH-64DJP with AGM-114K Hellfire](https://sketchfab.com/3d-models/ah-64djp-with-agm-114k-hellfire-ce66d8b260cc453db926138a3f9332ba) | [Jeyhun1985](https://sketchfab.com/Jeyhun1985) | `apache.glb`: separate main and tail rotors, articulated cannon, cockpit controls, tandem seats and instrument mount. |
| [Ukrainian modified Humvee](https://sketchfab.com/3d-models/ukrainian-modified-humvee-e804fc759a744e4f9b96348713d5933a) | [42manako](https://sketchfab.com/42manako) | `humvee.glb`: baked bind pose, wheel and steering pivots, seats, driver controls, unmarked paint, roof searchlight and articulated roof gun. |
| [Jeep Willy - Wyend](https://sketchfab.com/3d-models/jeep-willy-wyend-dfdc3b3be30247b6a28beff6dc944f63) | [Francesco Coldesina](https://sketchfab.com/topfrank2013) | `jeep.glb`: simplified geometry, windscreen glazing, wheel and steering pivots, two front seats and rear bench. |
| [Nissan 4x4](https://sketchfab.com/3d-models/nissan-4x4-9d39d85373e14f54a02b95f0e2852546) | [Gabee](https://sketchfab.com/Gabee) | `vega.glb`: extended cabin, second seat row, refitted axles, steering column, instruments and glazing. |
| [Old Chevy van - Low poly model](https://sketchfab.com/3d-models/old-chevy-van-low-poly-model-09d718c9cf72401b8534d265a06a803f) | [Daniel Zhabotinsky](https://sketchfab.com/DanielZhabotinsky) | `senda.glb`: raised roof, sliding side door, axles, steering, instruments, glazing, new finish and removable camper interior. |
| [Svitzer Gelliswick - Fishing boat 3D Scan](https://sketchfab.com/3d-models/svitzer-gelliswick-fishing-boat-3d-scan-172f7b2cddb942c4a6867e55bea4c47a) | [Sircher](https://sketchfab.com/Sircher) | `gelliswick.glb`: rescaled exterior scan, revised waterline, hull repairs, boarding gates, walkable decks, engine room, two cabins, lights and working bridge. |
| [Cessna 172Kr (with cockpit) (ver III)](https://sketchfab.com/3d-models/cessna-172kr-with-cockpit-ver-iii-e104f0a64da5499d9b8b9d60dc896cf8) | [TonyWony](https://sketchfab.com/TonyWony) | `cessna_172.glb`: axis and scale conversion, La Vega livery, glass, cabin refit, twin amphibious floats with retractable gear and water rudders, articulated propeller, yokes, rudder, elevator, flaps and ailerons. |

`tools/blender/adapt_lince_models.py` fits the first three models to the existing character
scale and exports them to `assets/models/props/`. It retains the source title,
author, URL and licence in the `Airframe` extras alongside a modification note.
`tools/blender/create_lince_fleet.py` exports the packed civilian rigs in
`tools/blender/sources/vega.blend` and `tools/blender/sources/senda.blend`.
The camper also refits the Bed and Messy bed 2.0 models credited under
Gelliswick. Its stove, pan, cupboard and provisions are refitted from
Aurora's copy of the CC0 galley described below, with a small copy of
`cc0_-_raw_meat_4.glb`. The door chart reuses the Valdebruma field sheet.
The enamel and lining use Poly Haven's Blue Metal Plate, Teak Veneer and
Old Wooden Floor 02 (CC0, below).

`tools/blender/adapt_cessna.py` exports `tools/blender/sources/cessna_172.blend`
and keeps the creator's licence and source in the `Airframe` extras. The
upholstery and weathered panels adapt Poly Haven's CC0
[Brown Leather](https://polyhaven.com/a/brown_leather), Blue Metal Plate
and Metal Plate 02. The donor import separately produces the game's own
piston engine audio loop.

### Vehicle wrecks

The seven shells in `tools/blender/sources/vehicle_wrecks.blend` adapt the
Apache, Humvee, Jeep, Vega, Senda and Cessna credited above and the game's
own ET-071. Each has reshaped panels, broken running gear or blades, removed
glass, simplified geometry, scorched vertex colours and fire mounts.
`tools/blender/export_vehicle_wrecks.py` keeps the source credits on the shells.

- `wreck_steel.webp` combines [Rusty Metal 03](https://polyhaven.com/a/rusty_metal_03)
  and [Burned Ground 01](https://polyhaven.com/a/burned_ground_01) (Poly Haven, CC0).
- `wreck_fire.png` composites and recolours the two layers of Mikodrak's
  [Fire FX - Burning Fire Animation](https://opengameart.org/content/fire-fx-burning-fire-animation)
  (CC0) into a 40-frame atlas.

### Gelliswick refit

The packed Blender scene `tools/blender/sources/gelliswick.blend` contains
the repaired hull, individually editable furnishings, walk surfaces, obstacles
and equipment mounts. `tools/blender/create_gelliswick.py` exports the model
and deck layout together. The scan retains Sircher's texture and attribution;
the refitted meshes carry their own credits. The following Sketchfab models
are [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). They have been
rescaled, fitted and batched by compartment, with simplified geometry and
repacked, colour-corrected texture atlases.

| Original | Creator | Use |
| --- | --- | --- |
| [Old Control Panel](https://sketchfab.com/3d-models/old-control-panel-b84686130a2442d985c6f36c23d0836d) | [mikelkel2](https://sketchfab.com/mikelkel2) | Bridge and engine controls |
| [Military Radio - Ra 801 MT](https://sketchfab.com/3d-models/military-radio-ra-801-mt-1893f906c3e846468160bfeefb4bfca4) | [LuddePudde](https://sketchfab.com/ludde5000) | Radio sets |
| [Zeiss6x30 Binoculars - GameAsset](https://sketchfab.com/3d-models/zeiss6x30-binoculars-gameasset-6592de15286149de97b171c1fc74e3c6) | [DavidFalke](https://sketchfab.com/davidfalke) | Tile kept in the shared interior atlas |
| [Motorbike Engine](https://sketchfab.com/3d-models/motorbike-engine-33db399c34ef4d61bd93d422b1c0c92e) | [lunea](https://sketchfab.com/lunea) | Components adapted into twin engine banks |
| [Old Industrial Pipe Pack (PBR)](https://sketchfab.com/3d-models/old-industrial-pipe-pack-pbr-a10a6011334e4d11a7023d67705ac1d4) | [SLASH / RENDAR](https://sketchfab.com/SLASH-RENDAR) | Engine-room piping |
| [Neglected Fire Extinguisher](https://sketchfab.com/3d-models/neglected-fire-extinguisher-5809f034270947ecb32b597ed9e80afd) | [JJ Chalupnik](https://sketchfab.com/jjchalupnik) | Safety equipment |
| [Bed](https://sketchfab.com/3d-models/bed-b8222a0e1e7941248874b6f2bd55aaf4) | [AtTheSpeedOf](https://sketchfab.com/AtTheSpeedOf) | Crew bunk |
| [Messy bed 2.0 (with wall mounted backboard)](https://sketchfab.com/3d-models/messy-bed-20-with-wall-mounted-backboard-a2b2645701c94fa49e65661806219c6b) | [thethieme](https://sketchfab.com/thethieme) | Crew bunk |
| [Locker](https://sketchfab.com/3d-models/locker-6ab96c76558f43a3b0e1442bc0065f68) | [andree](https://sketchfab.com/maestronoov) | Cabin storage |
| [Old Wooden Desk](https://sketchfab.com/3d-models/old-wooden-desk-c92290d214a84ea58951bdb6b79261c2) | [Dmitriy Korotkov](https://sketchfab.com/ArtDmitriyK) | Chart and cabin desks |
| [Desk lamp](https://sketchfab.com/3d-models/desk-lamp-b9458e04d30e4b6284d46d35880a9b95) | [HASSAN](https://sketchfab.com/7ASSAN) | Desk lighting |
| [Old Medicine Cabinet](https://sketchfab.com/3d-models/old-medicine-cabinet-9a092f5d0f3a4373a21fe30bafbe5488) | [James Penman](https://sketchfab.com/fallenlemon) | First-aid cabinet |
| [Fishing Tackle Box](https://sketchfab.com/3d-models/fishing-tackle-box-cdadbdff6b2c48c394d0120ec0e2370b) | [Sebastian Webster](https://sketchfab.com/Sebastian.Hamish.Webster) | Aft fishing gear |
| [CAÑA DE PESCAR](https://sketchfab.com/3d-models/cana-de-pescar-b6ae74baf23f4a1f900a1d267dfa2d06) | [amoreno](https://sketchfab.com/amoreno) | `cana_de_pescar.glb` and the two removable stern rods |

Surface maps adapted from [Poly Haven (CC0)](https://polyhaven.com/license):
[blue metal plate](https://polyhaven.com/a/blue_metal_plate), [metal plate](https://polyhaven.com/a/metal_plate),
[metal plate 02](https://polyhaven.com/a/metal_plate_02), [green metal rust](https://polyhaven.com/a/green_metal_rust),
[rubber tiles](https://polyhaven.com/a/rubber_tiles), [teak veneer](https://polyhaven.com/a/teak_veneer),
[wooden panels](https://polyhaven.com/a/wooden_panels) and [old wooden floor 02](https://polyhaven.com/a/old_wooden_floor_02).

The galley beside the cabins combines Poly Haven's CC0
[electric stove](https://polyhaven.com/a/electric_stove),
[painted cupboard](https://polyhaven.com/a/painted_wooden_cabinet),
[brass pan](https://polyhaven.com/a/brass_pan_01), [enamel pot](https://polyhaven.com/a/pot_enamel_01),
[electric kettle](https://polyhaven.com/a/vintage_electric_kettle),
[preserves](https://polyhaven.com/a/long_life_food), [cutting board](https://polyhaven.com/a/wooden_cutting_board)
and [wooden spoon](https://polyhaven.com/a/wooden_spoon), resized, simplified and packed in one atlas.
`binoculars.glb` is Poly Haven's [vintage binoculars](https://polyhaven.com/a/vintage_binocular) (CC0),
simplified by `tools/blender/create_binoculars.py`.
The charts reproduce the game's Valdebruma field sheet credited below.

## Frontier buildings

The following models from Sketchfab are used under
[Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/).
The authors, sources, licence and changes are also available offline in the game's credits.
The editable, packed scene is `tools/blender/sources/frontier.blend`. Run
`blender -b tools/blender/sources/frontier.blend -P tools/blender/export_frontier_works.py`
to export the named meshes in `assets/models/environment/frontier_works.glb`.
The old blockout generator is not the source of these buildings.

| Original | Creator | Adaptation |
| --- | --- | --- |
| [Yosemite Historic Mountaineers Cabin](https://sketchfab.com/3d-models/yosemite-historic-mountaineers-cabin-71a50fcd3d674f388df179015cb139f9) | [Raphael Escamilla](https://sketchfab.com/Raffey) | `TimberLodge`: simplified scan, realigned entry, removed closed door, fitted floor, cots and furniture. |
| [Old house](https://sketchfab.com/3d-models/old-house-19a1121bab5a4aaaad4d973abe5b61cb) | [Yury Misiyuk](https://sketchfab.com/Tim0) | `PineHouse`, `GuardPost`: removed side annex and partitions, new openings and fitted interiors. |
| [Hangar](https://sketchfab.com/3d-models/hangar-64f7d287f5274029bc29755a9839ebbf) | [nermin](https://sketchfab.com/nermin) | `AircraftBay`: raised spring line and vault, cut vehicle opening and fitted reveals, floor and equipment. |
| [Warehouse Building](https://sketchfab.com/3d-models/warehouse-building-08a4f422bc634033b8023d53beaf8242) | [rajibkc](https://sketchfab.com/rajibkc) | `RollingMill`, `MotorPool`, `AirStore`: resized shell, open loading bays, new joinery and furnishings. |
| [Old Industrial Building](https://sketchfab.com/3d-models/old-industrial-building-0dafa7aaadfd4666bb4a32776c84b14e) | [Hrvoje Wächter](https://sketchfab.com/gazdahrco) | `WorksFlats`, `Terminal`: refitted masonry and window bays, new shop entrance, roof and terminal transoms. |
| [Low-poly Modular Building Tenement House](https://sketchfab.com/3d-models/low-poly-modular-building-tenement-house-c579c4f421f94574b98e7eba7cd5f2a8) | [Orzechu](https://sketchfab.com/Orzechu) | `Dispensary`, `Exchange`: cropped and rescaled two-storey shell, re-glazed panes, opened shopfronts, new stairs and rooflines. |
| [Observatory](https://sketchfab.com/3d-models/observatory-ef344b42f92844de80760e7ce1fc549a) | [Wellesley College](https://sketchfab.com/WellesleyCollege) | `WeatherStation`: extracted and simplified the dome; refitted it to the high-pass station. |
| [Tent_Military](https://sketchfab.com/3d-models/tent-military-e06d68ead08a4c44bfd5f826ecca4987) | [Mehdi Shahsavan](https://sketchfab.com/ahmagh2e) | `tent_military.glb`: scaled canvas with separate camp fittings, binoculars and a mounted world map. |

[Poly Haven](https://polyhaven.com/license) supplies the CC0 [wall lamp](https://polyhaven.com/a/industrial_wall_lamp),
[power box](https://polyhaven.com/a/power_box_01), [air conditioning unit](https://polyhaven.com/a/exterior_aircon_unit)
and [map frame](https://polyhaven.com/a/hanging_picture_frame_02), as well as the old wooden floor, stone,
weathered planks, plaster, tiles, painted furniture, basket and crates credited below.

### Player-built cabins, gates and watchtowers

`tools/blender/sources/heritage/hogar.blend` refits the Aurora's starboard
bunk, [Messy bed 2.0 by thethieme](https://sketchfab.com/3d-models/messy-bed-20-with-wall-mounted-backboard-a2b2645701c94fa49e65661806219c6b)
([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)), straightening the
tapered frame and bedding for a 3 m room. The shorter worktop, cooker,
cupboards, utensils and provisions reuse the Poly Haven CC0 galley credited
under [Gelliswick](#gelliswick-refit). The pan uses the Senda's CC0 meat
portion. Export `hogar.glb` and `hogar_layout.tres` together with
`tools/blender/export_heritage.py`.

`tools/blender/sources/heritage/construccion.blend` contains the fixed modules,
hinges, net panels, timber loads and roof racks. Export the scene and its
collision survey together with `tools/blender/export_heritage.py`. The
following [Poly Haven assets are CC0](https://polyhaven.com/license):

- [Gate Latch 01](https://polyhaven.com/a/gate_latch_01) by Desktoy,
  [Handsaw Wood](https://polyhaven.com/a/handsaw_wood) by Konrad Szałankiewicz
  and [Cross Pein Hammer](https://polyhaven.com/a/cross_pein_hammer) by Tics.
  Simplified and fitted to the oak door and the open toolbox.
- [Raw Plank Wall](https://polyhaven.com/a/raw_plank_wall) by Dimitrios Savva,
  [Rough Wood](https://polyhaven.com/a/rough_wood) by Rob Tuytel and
  [Weathered Planks](https://polyhaven.com/a/weathered_planks) by Dario Barresi
  and Dimitrios Savva. Cropped and remapped to individual boards and beams.
- [Rustic Stone Wall 02](https://polyhaven.com/a/rustic_stone_wall_02) by
  Amal Kumar and [Castle Wall Slates](https://polyhaven.com/a/castle_wall_slates)
  by Rob Tuytel, remapped to footings, wall courses and quarried blocks.

The [axe, handsaw, hammer and fittings recordings](assets/audio/construction/SOURCES.md)
are CC0 field recordings from Freesound, edited for the timed building actions.

### Houses, workshops and supplies

The packed sources are in `tools/blender/sources/heritage`. Open the matching
`.blend` and run `tools/blender/export_heritage.py` to export its meshes and,
when present, the collision and stock markers. `suministros.blend` instead uses
`tools/blender/create_bandage_model.py`. Source credits travel with the GLB
collections. The following Sketchfab works are licensed under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The building scans
are cropped, repaired and fitted to the doors, stairwells and window openings;
furnishings and equipment are scaled, simplified, retextured and grouped by room.

| Original | Creator | Use |
| --- | --- | --- |
| [Fumay House 1 (France)](https://sketchfab.com/3d-models/fumay-house-1-france-b75d4fbbee614c4898ee5214b9fd04aa) | Lost Gecko | Village, city, valley and coast |
| [Dijon House 1 (France)](https://sketchfab.com/3d-models/dijon-house-1-france-4b83e5dfcef540a8b5595f925a5d66d4) | Lost Gecko | City |
| [The facade of an old house](https://sketchfab.com/3d-models/the-facade-of-an-old-house-8fb4773d006a4917a65aebf320515998) | 3dhdscan | Village and city |
| [Facade Skrivanova 8, Brno](https://sketchfab.com/3d-models/facade-skrivanova-8-brno-4be117df2df0425e82e8a9ed85a0302d) | 3dhdscan | City |
| [Facade Stankova 3, Brno](https://sketchfab.com/3d-models/facade-stankova-3-brno-4e20a4da0af146318d8c4d38b0266949) | 3dhdscan | City |
| [Small Barracks](https://sketchfab.com/3d-models/small-barracks-6bf1d1cb834d433bb3cd169695d87bc2) | creationwasteland | Houses, outbuildings and door leaves |
| [Tenement doors in the night](https://sketchfab.com/3d-models/tenement-doors-in-the-night-967a3d04c49e46e68b9c7ae42aa23791) | Orzechu | City entrances |
| [Wooden double hung window](https://sketchfab.com/3d-models/wooden-double-hung-window-572f866f92664f6cb9ba8ebffa4ca803) | Marsy | Village windows |
| [Wooden window](https://sketchfab.com/3d-models/wooden-window-99bff051298f4c75a6fada3dd67d28db) | Pavan Salam | Fitted window frames |
| [Metal Shelves](https://sketchfab.com/3d-models/metal-shelves-64fae157be404bf68cec210a3ce44931) | tboiston | City interiors |
| [Clogged Old Sink Cabinet](https://sketchfab.com/3d-models/clogged-old-sink-cabinet-ba6797a70b5e4d039087c60291669f43) | [jimbogies](https://sketchfab.com/jimbogies) | Village and city interiors |
| [Freebie - Game Art: Vintage Fuse Box](https://sketchfab.com/3d-models/freebie-game-art-vintage-fuse-box-4109ae3e180d4ed8b3427fe6a97d58b6) | Alex Filip | Electrical fittings |
| [Transformator Box](https://sketchfab.com/3d-models/transformator-box-3c85682e158b4c7aba70881e48bb7003) | lpfeffer | Facade fittings |
| [Abandoned Light House](https://sketchfab.com/3d-models/abandoned-light-house-80af456dc706485f8fac448b96f36011) | Sajjad Husain | Coast |
| [Reflector telescope](https://sketchfab.com/3d-models/reflector-telescope-62549e8c60d24ee5adb2a01a2c226a03) | GhInko | Observatory |
| [Old Electrical Switchboard](https://sketchfab.com/3d-models/old-electrical-switchboard-951f4260374f4928ac7c5d9e73b49e74) | SPACESCAN | Coast, summit and valley |
| [LOW POLY - INDUSTRIAL WAREHOUSE](https://sketchfab.com/3d-models/low-poly-industrial-warehouse-316a80fb28c04e14933b8b1b40187c90) | Colin.Greenall | Valley industrial buildings |
| [Sinking Bell tower philippines](https://sketchfab.com/3d-models/sinking-bell-tower-philippines-38ca81272add4d398e6f3a8bf3094064) | John.Fothergill | Reservoir ruins |
| [Hydrogenerator - Old work](https://sketchfab.com/3d-models/hydrogenerator-old-work-630a3b2be6904bb1a5ec813a2c0a848f) | TadenStar | Hydro plant |
| [Rusty Petrol Generator Model](https://sketchfab.com/3d-models/rusty-petrol-generator-model-f02b85c8698e48ab9b1c6845fab57c23) | Showdoze | Valley machinery |
| [Electrical cabinet](https://sketchfab.com/3d-models/electrical-cabinet-e25417f2da1e4308ba4fcd3eda740b33) | pinokio21 | Valley plant |
| [Old soviet table with control panel](https://sketchfab.com/3d-models/old-soviet-table-with-control-panel-d22e1bf4cab84baea7bdaacc69594670) | Mikhail Kosaykin | Plant controls |
| [3December 2021 - Table saw blade](https://sketchfab.com/3d-models/3december-2021-table-saw-blade-bb5d301de0664ca99677b31ed16726a4) | Jack Kelly | Sawmill |
| [Desk Lathe](https://sketchfab.com/3d-models/desk-lathe-7b7ef0cdefdf4a0d9e483a026af98fd2) | Sergey Shavin | Workshop |
| [Old Work Bench](https://sketchfab.com/3d-models/old-work-bench-9fbc30ba31a546fe9370e6de2dcc0707) | Oliver Triplett | Workshop |
| [Hospital Bed](https://sketchfab.com/3d-models/hospital-bed-9cd9464990d2456e98b69978447852aa) | Matt LeMoine | Dispensary |
| [Old Cash Register_PBR](https://sketchfab.com/3d-models/old-cash-register-pbr-cfdc8b3756fa4bb4b7c26d8ac92fd1bc) | Li.Wenzhao | Shop counters |
| [Sci-Fi Bench Seats](https://sketchfab.com/3d-models/sci-fi-bench-seats-29a320f329ef4022a5302742e57d5eeb) | dylanheyes | Passenger seating |
| [Plastic Water Bottle](https://sketchfab.com/3d-models/plastic-water-bottle-efa1c4c1f2a947659ded2e61e20eff31) | Jeremy E. Grayson | Bottle |
| [LowPolly Water Bottle](https://sketchfab.com/3d-models/lowpolly-water-bottle-865a12da7eac48f5bc483e090441ccca) | Gabriel Tarzia | Bottle |
| [Medieval Signs](https://sketchfab.com/3d-models/medieval-signs-d94b4dd778df42fea18ccddfee08d9b4) | AnyRPG | Shortened posts, double-sided timber signs and local lettering |
| [Spear Stone](https://sketchfab.com/3d-models/spear-stone-cb08c96d93ae4234bdc0d8ad81a498df) | Lior29 | Spear and haft for bone point |
| [Wooden Spear](https://sketchfab.com/3d-models/wooden-spear-ff18f7e19e4149c9b9ea3f1e94cd42e7) | The_Structure_World | Sharpened stick and bare arrow |
| [Neolithic Knife](https://sketchfab.com/3d-models/neolithic-knife-372f40a8528e4a40855146f319e7bda7) | Alanna Smylie | Flint knife |
| [Bone Knife 1](https://sketchfab.com/3d-models/bone-knife-1-b50e0642376a48389c94b128e797f892) | Sir Erdees | Knife and spear point |
| [Handaxe (84.1162)](https://sketchfab.com/3d-models/handaxe-841162-bb23c1209ec44c31aa1d282153115fd5) | Stanford University Archaeology Collections | Decimated scan of a knapped hand tool |
| [Bird feathers atlas](https://sketchfab.com/3d-models/bird-feathers-atlas-3251932626ff424889c2a1c9479e1e13) | den4ik4irik | Single feather |
| [Rock w/Rope](https://sketchfab.com/3d-models/rock-wrope-a6139504678d4987baf061f096e52574) | Eddx1108 | Three reworked stone weights and cords |

The furnishings also reuse the beds, locker, lamp, cabinet and binoculars
credited under Gelliswick. [Poly Haven (CC0)](https://polyhaven.com/license)
provided the [tape](https://polyhaven.com/a/medical_tape),
[preserves](https://polyhaven.com/a/long_life_food),
[microscope](https://polyhaven.com/a/industrial_microscope),
[wheelchair](https://polyhaven.com/a/wheelchair_01),
[steel shelving](https://polyhaven.com/a/steel_frame_shelves_01),
[storage cart](https://polyhaven.com/a/industrial_storage_cart),
[welding cart](https://polyhaven.com/a/portable_welding_cart),
[tool cart](https://polyhaven.com/a/tool_cart),
[toolbox](https://polyhaven.com/a/metal_toolbox),
[ceiling lamp](https://polyhaven.com/a/modern_ceiling_lamp_01),
[desk lamp](https://polyhaven.com/a/desk_lamp_arm_01),
[wooden cabinet](https://polyhaven.com/a/modern_wooden_cabinet),
[painted cabinet](https://polyhaven.com/a/painted_wooden_cabinet_02),
[drawers](https://polyhaven.com/a/drawer_cabinet),
[chair](https://polyhaven.com/a/dining_chair_02),
[bookshelf](https://polyhaven.com/a/wooden_bookshelf_worn),
[books](https://polyhaven.com/a/book_encyclopedia_set_01),
[binder](https://polyhaven.com/a/binder_notebook),
[suitcase](https://polyhaven.com/a/vintage_suitcase),
[plastic crate](https://polyhaven.com/a/plastic_crate_01) and
[cardboard box](https://polyhaven.com/a/cardboard_box_01).

### Valdebruma dam

The editable dam is `tools/blender/sources/heritage/presa.blend`. Run
`tools/blender/export_heritage.py` on that scene to export `presa.glb`.
`Dam`, `DamTrim` and `Spillway` share the crest datum. `Sluice` is relative
to the moving top edge of either lock gate. The collision survey remains in
`west_landmarks_physics.glb`; the art is not a replacement for that survey.

The following [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)
models were cropped, simplified, resized and reworked for this installation.
Attribution is also packed with the Blender collections and GLB nodes.

| Original | Creator | Adaptation |
| --- | --- | --- |
| [Gravity Dam](https://sketchfab.com/3d-models/gravity-dam-d761a8b4ee184839912d41aefe6f096d) | [USACE Sacramento District](https://sketchfab.com/usacesacramento) | Radial gates refitted and repainted for six bays |
| [Eastern Arch - Avon Dam, Avon, New South Wales](https://sketchfab.com/3d-models/eastern-arch-avon-dam-avon-new-south-wales-5030d8ce07c94496a887c3bafed9f32a) | [Will Andrews](https://sketchfab.com/wandrews) | Scanned pier section on the two control houses |
| [SLJ-900](https://sketchfab.com/3d-models/slj-900-b31584b03f9b440e9782c2ac94e97100) | [Se_Oscar_Ya](https://sketchfab.com/Se_Oscar_Ya) | Girder and lifting hardware, without the transporter |
| [Day 123: Crane Hook](https://sketchfab.com/3d-models/day-123-crane-hook-c3cf47927a604b2c89c6fec3c9ae7eb8) | [alexdelker](https://sketchfab.com/alexdelker) | Hook separated from the chain and rehung |
| [Ladder, Railing and Flood Light Set Up](https://sketchfab.com/3d-models/ladder-railing-and-flood-light-set-up-c75451c06c09431b908790bce04d329d) | [DudleyLong](https://sketchfab.com/DudleyLong) | Gantry access ladder and safety cage |
| [Electrical cabinet](https://sketchfab.com/3d-models/electrical-cabinet-e25417f2da1e4308ba4fcd3eda740b33) | [pinokio21](https://sketchfab.com/pinokio21) | Isolation switches |

[Poly Haven (CC0)](https://polyhaven.com/license):
[Modular Factory Facade](https://polyhaven.com/a/modular_factory_facade),
[Industrial Wall Lamp](https://polyhaven.com/a/industrial_wall_lamp),
[Modular Industrial Pipes 01](https://polyhaven.com/a/modular_industrial_pipes_01),
[Concrete Layers](https://polyhaven.com/a/concrete_layers),
[Concrete Layers 02](https://polyhaven.com/a/concrete_layers_02),
[Concrete Wall 006](https://polyhaven.com/a/concrete_wall_006),
[Concrete Wall 007](https://polyhaven.com/a/concrete_wall_007),
[Wet Mossy Concrete Wall](https://polyhaven.com/a/wet_mossy_concrete_wall),
[Dirty Concrete](https://polyhaven.com/a/dirty_concrete),
[Wood Textured Concrete](https://polyhaven.com/a/wood_textured_concrete),
[Asphalt 02](https://polyhaven.com/a/asphalt_02),
[Asphalt 06](https://polyhaven.com/a/asphalt_06),
[Worn Asphalt](https://polyhaven.com/a/worn_asphalt),
[Gravel Ground 01](https://polyhaven.com/a/gravel_ground_01), Green Metal Rust,
Metal Plate 02, Rusty Painted Metal and Rusty Metal Sheet (linked below).
The three spillway masks are different crops of
[Waterfalls, rapids, nature, and spray](https://www.goodfreephotos.com/public-domain-images/waterfalls-rapids-nature-and-spray.jpg.php)
by Fabian Löffelmann (GoodFreePhotos, CC0).

### Vegetable beds and orchards

`tools/blender/sources/heritage/huerta.blend` holds the tilled bed, five
plantings, orchard rows and harvest equipment. The collections export as
separate meshes with `tools/blender/export_heritage.py`. Adapted, simplified
and retextured [CC0](https://creativecommons.org/publicdomain/zero/1.0/) sources:

- Tevy: [Young Tomato Plant](https://tevy.dev/models/young-tomato-plant),
  [Caged Tomato Plant](https://tevy.dev/models/caged-tomato-plant) and
  [Foam Box Spring Onion Planter](https://tevy.dev/models/foam-box-spring-onion-planter).
- Grab3D: [Cabbage Crop Stages](https://grab3d.com/models/nature/cabbage-crop-stages/).
- Poly Haven: [Yellow Onion](https://polyhaven.com/a/yellow_onion),
  [Nettle Plant](https://polyhaven.com/a/nettle_plant),
  [Weed Plant 02](https://polyhaven.com/a/weed_plant_02),
  [Farm Soil](https://polyhaven.com/a/farm_soil),
  [Weathered Planks](https://polyhaven.com/a/weathered_planks),
  [Wicker Basket 01](https://polyhaven.com/a/wicker_basket_01) and
  [Wooden Crate 01](https://polyhaven.com/a/wooden_crate_01).

The orchard trees are licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
Both fit the existing flight volumes and use layered side and top projections
of these same trees for distance rendering.

| Model | Author | Adaptation |
| --- | --- | --- |
| [Realistic HD Sour orange (16/30)](https://sketchfab.com/3d-models/realistic-hd-sour-orange-1630-9c8ef236b6934ad293cfb00593398f06) | [PlantCatalog](https://sketchfab.com/PlantCatalog) | `Naranjo` |
| [Realistic HD Common fig tree (18/30)](https://sketchfab.com/3d-models/realistic-hd-common-fig-tree-1830-d257c269ba4e401e89f8ebd0d3984b1e) | [PlantCatalog](https://sketchfab.com/PlantCatalog) | `Higuera` |

### Village fences and woodland

The following Sketchfab models are licensed under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
The fitted collections are in `tools/blender/sources/heritage/monte.blend`
and `tronco.blend`. Export them with `tools/blender/export_heritage.py`.

| Model | Author | Adaptation |
| --- | --- | --- |
| [Wooden Old Fence](https://sketchfab.com/3d-models/wooden-old-fence-1f4b998025224824a2a63875baad08a8) | [BytesCrafter](https://sketchfab.com/BytesCrafter) | `CercaHuerto`: rejoined spans, fitted posts, rail and post collision markers. |
| [woodfence](https://sketchfab.com/3d-models/woodfence-8fa9a06380df4268b549e345cf103696) | [pasquill](https://sketchfab.com/pasquill) | `CercaCamino`: selected and aligned sections, added end post and collision markers. |
| [Wood chopping trunk base](https://sketchfab.com/3d-models/wood-chopping-trunk-base-a8196d4889464ab7b5dfdbae60cfd708) | [matousekfoto](https://sketchfab.com/matousekfoto) | `Tocon`: welded and simplified scan, centred the cut and extended the buried base. |
| [Large tree log](https://sketchfab.com/3d-models/large-tree-log-5a3b7ba7b639427ea970ccca90553aab) | [Julian Malik](https://sketchfab.com/julianmalik) | `Tronco`: grounded, rotated and scaled to the carried log and supplies. |

[Poly Haven (CC0)](https://polyhaven.com/license):
[Dry Branches Medium 01](https://polyhaven.com/a/dry_branches_medium_01)
for the fallen wood, branch fragments and chips in `monte.blend`;
[Fern 02](https://polyhaven.com/a/fern_02),
[Weed Plant 02](https://polyhaven.com/a/weed_plant_02),
[Shrub 02](https://polyhaven.com/a/shrub_02) and
[Shrub 04](https://polyhaven.com/a/shrub_04) in `sotobosque.blend`.
The individual specimens were separated, scaled, simplified and fitted with
their original opacity masks for the foliage batches.

`prado.blend` uses [Grass Bermuda 01](https://polyhaven.com/a/grass_bermuda_01)
by Rico Cilliers and [Grass Medium 01](https://polyhaven.com/a/grass_medium_01)
by Rob Tuytel and Rico Cilliers (Poly Haven, CC0). Selected shoots and seed heads
are grouped into six low clumps and two tall clumps, each with a lighter
distance model. The original 16-bit opacity maps are resampled with the
photographs, extending the edge colour into transparent texels for mipmaps.
`Hojarasca` reuses seven individual leaves from
[Shrub 04](https://polyhaven.com/a/shrub_04) (Poly Haven, CC0), laid flat,
simplified and remapped to the autumn photographs in
[Leaf Set 011](https://ambientcg.com/a/LeafSet011) and
[Leaf Set 012](https://ambientcg.com/a/LeafSet012) (ambientCG, CC0).

`tools/blender/sources/heritage/ribera.blend` pairs two specimens each of
[Grass Medium 02](https://polyhaven.com/a/grass_medium_02) and
[Shrub 02](https://polyhaven.com/a/shrub_02) (Poly Haven, CC0). Rooted,
rescaled, simplified and fitted with photographic cutouts. Export just the
two riverbank plants with `blender -b --factory-startup -P tools/blender/create_reference_riverbanks.py -- --plants-only`.

The driftwood uses the fork and dry branch from `monte.glb`. The small
water-worn stones, gravel and camp scree use rocks 08, 09 and 12 from
[Rock Moss Set 02](https://polyhaven.com/a/rock_moss_set_02) (Poly Haven, CC0).
`tools/blender/generate_shore_assets.py -- --props-only` fits the scans to
their shore contact points, preserving the UVs for shared bark and rock maps.
Rebuild these props before `tools/blender/create_field_camp.py`.

### La Veta, Base Lince and the South Valley caves

The following Sketchfab models are licensed under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The editable
collections in `tools/blender/sources/la_veta.blend`, `heritage/lince.blend`,
`heritage/galeria.blend` and `cave_growth.blend` retain their source credits.
The models were cropped, scaled, simplified and combined for the game.
Where indicated, materials, UVs and proportions were changed to fit the site.

| Model | Author | Adaptation |
| --- | --- | --- |
| [Train Track 1k uv unwrapped modular](https://sketchfab.com/3d-models/train-track-1k-uv-unwrapped-modular-3c6b679284cc4964be7e55ab5674d168) | [B._.render](https://sketchfab.com/Brendan_489) | Narrow-gauge rail, fasteners and sleeper fitted to the wheel profile |
| [Coal Cart](https://sketchfab.com/3d-models/coal-cart-04592a5b58884bc39e4e77dd7f3127e5) | [darker](https://sketchfab.com/darker) | Ore tubs and running gear |
| [Chatham Dockyard Winch](https://sketchfab.com/3d-models/chatham-dockyard-winch-f0d68dbbcdbb4e59bc8e690a58dee7af) | [artfletch](https://sketchfab.com/artfletch) | Winding equipment on the mine landings |
| [Wooden Support Beam](https://sketchfab.com/3d-models/wooden-support-beam-93e44ade0d8548d3afcd5c2ce01203c8) | [Cianon](https://sketchfab.com/Cianon) | Remapped gallery timbers, lintels and braces |
| [Mine Shaft Kit](https://sketchfab.com/3d-models/mine-shaft-kit-00b563b64111430e9ebdb71ae784979c) | [DudleyLong](https://sketchfab.com/DudleyLong) | Cables, junctions and headframe fittings |
| [Aged Support Beam](https://sketchfab.com/3d-models/aged-support-beam-3afabff2d68c49a081dc010ff99fccaa) | [Kigha](https://sketchfab.com/Kigha) | Support bases and winding wheel hubs |
| [Simple Metal Beams](https://sketchfab.com/3d-models/simple-metal-beams-af3625572f554b1a896f247c473025c1) | [Blender3D](https://sketchfab.com/Blender3D) | Survey signs, ventilation frames and headframe steelwork |
| [Quartz veins in Slate, Thüringen](https://sketchfab.com/3d-models/quartz-veins-in-slate-thuringen-93ab404a68314709bdb8371d65d0a3da) | [alinaludat](https://sketchfab.com/alinaludat) | Rock at the four working faces |
| [Low poly exhaust fan with motor](https://sketchfab.com/3d-models/low-poly-exhaust-fan-with-motor-dc2468a471164a618cee7d4f3f7db5dd) | [anDDDres](https://sketchfab.com/anDDDres) | Ventilation equipment |
| [HOPPER](https://sketchfab.com/3d-models/hopper-1815b849d9c241dbab34972108a3cbe4) | [proleed](https://sketchfab.com/proleed) | Ore chute and hopper |
| [Mineshaft](https://sketchfab.com/3d-models/mineshaft-3060e1c783ba49968299b878db51f004) | [rileylloydgamedesign](https://sketchfab.com/rileylloydgamedesign) | Headframe winding wheel and axle |
| [Industrial Machine](https://sketchfab.com/3d-models/industrial-machine-40cd1d22f6bd40dd904e37faf0c214d8) | [jimbogies](https://sketchfab.com/jimbogies) | Headframe drive assembly |
| [Industrial lamp](https://sketchfab.com/3d-models/industrial-lamp-e03a1a714528414f93e8b55acc944427) | [scorcho](https://sketchfab.com/scorcho) | Gallery and shaft lighting |
| [Wooden Workbench](https://sketchfab.com/3d-models/wooden-workbench-2916dc4995d14700a2c30758f020b237) | [ashamsu12](https://sketchfab.com/ashamsu12) | Refinished supply tables fitted to the pickup heights |
| [Hanging wall chains](https://sketchfab.com/3d-models/hanging-wall-chains-97bc5d1699c94b619d0666f6eab79ea0) | [Karyu](https://sketchfab.com/karyu.lucca) | Hanging lamp chains |
| [Industrial Concrete Pillar 3D Scan](https://sketchfab.com/3d-models/industrial-concrete-pillar-3d-scan-fe8b09f0a0d64f078dd6442ee2d5e923) | [grafi](https://sketchfab.com/zdenkoroman) | Gantry feet, gate and apron foundations; reprojected concrete |
| [Square Truss Straight Segment 21](https://sketchfab.com/3d-models/square-truss-straight-segment-21-f43719b6267645a587a9d3959b5f2d2b) | [akerStudio](https://sketchfab.com/akerStudio) | Gantry, gate and floodlight trusses |
| [Ladder, Railing and Flood Light Set Up](https://sketchfab.com/3d-models/ladder-railing-and-flood-light-set-up-c75451c06c09431b908790bce04d329d) | [DudleyLong](https://sketchfab.com/DudleyLong) | Railings, fittings and lights at both sites |
| [Guard Rail](https://sketchfab.com/3d-models/guard-rail-0fe3cc82e4534837b025a9d5ac2fcddd) | [tylerlherring](https://sketchfab.com/tylerlherring) | Gates, sign mounts and hopper fittings |
| [Airport light draft](https://sketchfab.com/3d-models/airport-light-draft-11f38ec8166c46198a9a308aa0b0256c) | [blokhinpiotr](https://sketchfab.com/blokhinpiotr) | Apron lights, windsock fittings and machinery plinths |
| [Fence 02](https://sketchfab.com/3d-models/fence-02-cc898a24818b456d9f29c80f899ff3c2) | [Forest Run Forever](https://sketchfab.com/2w) | Lince perimeter panels |
| [Concrete Fence (Textured)](https://sketchfab.com/3d-models/concrete-fence-textured-63572d8495c94315a7eaa0a591c68703) | [Cherk](https://sketchfab.com/alex20010804) | Perimeter base |
| [Barbed Wire Spool](https://sketchfab.com/3d-models/barbed-wire-spool-59cc9460a24a459eac7057443e6a4e72) | [Aidan Callaghan](https://sketchfab.com/aidancallaghan) | Wire on top of the fence |
| [Concrete fence](https://sketchfab.com/3d-models/concrete-fence-1ca049b5951542f094ef409f74534ae3) | [BlackMike](https://sketchfab.com/BlackMike) | Gate sections |
| [Road hazard warning lamp](https://sketchfab.com/3d-models/road-hazard-warning-lamp-639d0e7447fd49a3934e99d770f9ce51) | [Sousinho](https://sketchfab.com/sousinho) | Gate warning lamps and beacons |
| [Approach lighting system / Runway lights](https://sketchfab.com/3d-models/approach-lighting-system-runway-lights-57b8e146fc1048b989f69f024b985dd8) | [TRYFIELD](https://sketchfab.com/tryfield) | Apron edge lights |
| [Wooden pallet](https://sketchfab.com/3d-models/wooden-pallet-f2f21a299e114d43a08cfd596383efbe) | [BlackMike](https://sketchfab.com/BlackMike) | Freight pallets |
| [Arboga-pall](https://sketchfab.com/3d-models/arboga-pall-acacd1674d7f465bae056fd050b7af32) | [LuddePudde](https://sketchfab.com/ludde5000) | Freight pallet collars |
| [Army Green Supply Crate](https://sketchfab.com/3d-models/army-green-supply-crate-3a1d6ffce80a4f7789aee5fabe627b83) | [Glowbox 3D](https://sketchfab.com/ra3id) | Airfield freight |
| [Carp Flag Koinobori](https://sketchfab.com/3d-models/carp-flag-koinobori-aef97f0bb30b4e7da58986723507ac6d) | [Rusty-exe](https://sketchfab.com/dustyrusty) | Windsock fabric and ties |
| [flag in the wind](https://sketchfab.com/3d-models/flag-in-the-wind-563b39480a6745d599eff1c90a38b47f) | [YouniqueĪdeaStudio](https://sketchfab.com/sinnervoncrawsz) | Windsock pole |
| [Rock Pile PBR Scan Dry 1](https://sketchfab.com/3d-models/rock-pile-pbr-scan-dry-1-5206d4d96c2d428b9c1f7ee0e13bcffb) | [Per's Scan Collection](https://sketchfab.com/perz_scans) | Scree in the mine and caves |
| [Fireplace](https://sketchfab.com/3d-models/fireplace-837fd0b70a444014aa398b571a7cbdd2) | [kimitobo](https://sketchfab.com/kimitobo) | Split the stone ring and ashes from the consumable wood |
| [Stalactite with a touch of moss](https://sketchfab.com/3d-models/stalactite-with-a-touch-of-moss-9fdcc98d94294d1fa91c98b9e44b44dd) | [MaJarGraphics](https://sketchfab.com/MaJarGraphics) | Fitted to the vaults |
| [Stalagmites, Collums and Stalacites](https://sketchfab.com/3d-models/stalagmites-collums-and-stalacites-3e06d8e13be64faf85d6ba6a1049b769) | [RBG_illustrations](https://sketchfab.com/RBG_illustrations) | Mineral formations in the six chambers |
| [ivy wall](https://sketchfab.com/3d-models/ivy-wall-c31783db068348b8a489386a77eba252) | [DUT2](https://sketchfab.com/DUT2) | Cropped and shaded thickets behind the hanging leaves |
| [Plant Pot Ivy](https://sketchfab.com/3d-models/plant-pot-ivy-507dae90a1f541e0a3e2ccbee5abc333) | [anybody](https://sketchfab.com/anybody) | Separated, refitted and recoloured ivy sprays; shared leaf atlas |

The [Old Military Crate](https://polyhaven.com/a/old_military_crate) from
[Poly Haven (CC0)](https://polyhaven.com/license) was stripped of its cloth
and fitted to the cave chests. The cutout atlas also uses Fern 02, Shrub 02
and Shrub 04 credited above. Mine and base finishes reuse Weathered Planks,
Metal Plate, Metal Plate 02 and Green Metal Rust, plus
[Concrete Floor 02](https://polyhaven.com/a/concrete_floor_02),
[Rusty Painted Metal](https://polyhaven.com/a/rusty_painted_metal) and
[Rusty Metal Sheet](https://polyhaven.com/a/rusty_metal_sheet) (Poly Haven, CC0).

### Road surfaces

Poly Haven [Asphalt 02](https://polyhaven.com/a/asphalt_02),
[Aerial Asphalt 01](https://polyhaven.com/a/aerial_asphalt_01) and
[Gravel Ground 01](https://polyhaven.com/a/gravel_ground_01) by Rob Tuytel
([CC0](https://polyhaven.com/license)). The diffuse scans are converted to
1K/2K WebP in `assets/textures/dirt_road` and blended at their survey scales.

### Valdebruma field sheet

`assets/textures/refuge_map.webp` is the fixed 3840 x 2240 print for the whole world.
Its 12 x 8 km neatline starts at (96,120) pixels, north-west at (-5760,-2432) metres.
Relief, vegetation, roads and coastline are from the game's terrain and map surveys.
The typography, legend, place labels and pin are original. Paper grain and creases are
adapted from ambientCG [Paper002](https://ambientcg.com/view?id=Paper002) and
[Paper003](https://ambientcg.com/view?id=Paper003) ([CC0](https://ambientcg.com/license)).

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
- Planted pots: [Planter Pot Clay](https://polyhaven.com/a/planter_pot_clay),
  [Periwinkle](https://polyhaven.com/a/periwinkle_plant),
  [Gazania](https://polyhaven.com/a/flower_gazania),
  [Empodium](https://polyhaven.com/a/flower_empodium),
  [Heliophila](https://polyhaven.com/a/flower_heliophila) and
  [Ursinia](https://polyhaven.com/a/flower_ursinia). Selected stems, leaves and
  flower heads are grouped in the original lots with cutout textures.

`tools/blender/create_blast_scars.py` also combines the broken brick, plaster,
weathered planks and burned ground photos into the impact atlases.

## Mountain surfaces

The mountain, mine and cave shaders use the 2K diffuse and displacement maps from
[Rock Face 03](https://polyhaven.com/a/rock_face_03) by Dario Barresi
(photography) and Rico Cilliers (processing), released by Poly Haven
under [CC0](https://polyhaven.com/license). The original JPEGs live in
`assets/external/polyhaven/rock_face_03/textures/`. The game uses a shared
WebP with displacement in the alpha channel and varies scale and colour in the shader.

## Autumn Clothes

License: [Creative Commons Attribution 4.0 International (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/).

| Model | Author | Adaptation |
| --- | --- | --- |
| [Autumn Clothes](https://sketchfab.com/3d-models/autumn-clothes-a2bb7f5ce7ec4b09ad0ffd7e999fe1e0) | Ren Viro Store | Civilian jacket, trousers, boots and cap in `assets/characters/adapted/civil/` |

The original FBX and textures are in `tools/blender/sources/autumn_clothes/`.
`tools/blender/adapt_autumn_clothes.py` fits them to the character, weights them to
the Mixamo skeleton and exports separate wearable GLBs with game-ready material maps.
