class_name GameConst
## Central constants file. Reference as GameConst.NAME from any script.
## Migrate constants here in small batches, always parse-check + regression
## after each batch (see AGENTS.md).

# -- World ---------------------------------------------------------------
const WORLD_LIMIT := 480.0
# Fauna puede adentrarse en la expansión sur; el límite en X sigue WORLD_LIMIT.
const SOUTH_TERRAIN_END := 1180.0
const WORLD_LIMIT_Z := SOUTH_TERRAIN_END - 8.0
# The old ridges end at X=-635. Join the new survey beyond them, without
# moving the origins of the river, wildlife or mainland navigation grids.
const WEST_SEAM := -640.0
const MOUNTAIN_WEST := -5760.0
const MOUNTAIN_NORTH := -640.0
const MOUNTAIN_SOUTH := 1260.0
# Keep the first valley and the mainland grid origins fixed when adding sectors.
const NORTH_WEST := -5760.0
const NORTH_VALLEY_WEST := -896.0
const NORTH_EAST := 384.0
const NORTH_FAR := -2432.0
const SOUTH_FAR := 5568.0
const WORLD_SEED := 1337
const PREDATOR_SPAWN_GRACE := 30.0
const CHARACTER_WALK_SPEED := 4.0
const CHARACTER_RUN_SPEED := 7.0
const CHARACTER_RADIUS := .35
const CHARACTER_FOOT_CLEARANCE := .025
const INTERACTION_DISTANCE := 3.5
const MPS_TO_KNOTS := 3600.0 / 1852.0
const WATERLINE_CLEARANCE := .5

# Cargo slots and kg. Folding out the Senda's berth never displaces stored gear.
const TRUNK_LIMITS := {
	"jeep": Vector2i(8, 60),
	"humvee": Vector2i(24, 180),
	"van": Vector2i(32, 280),
	"pickup": Vector2i(40, 400),
}

static func character_height(prone := false, sitting := false, crouching := false) -> float:
	if prone:
		return .4
	if sitting:
		return .8
	return 1.1 if crouching else 1.75

static func character_radius(height: float) -> float:
	return minf(CHARACTER_RADIUS,height*.5)

static func wading_speed_factor(depth: float) -> float:
	# Beyond the river channel, keep forward movement possible in deep lakes:
	# the weight saturates at 1 m. Unclamped it extrapolated to 0.12 in >=2.5 m
	# of water and swimmers crawled at 0.5 m/s without ever reaching the shore.
	return lerpf(0.72, 0.48, clampf(depth, 0.0, 1.0))

static func wading_depth(world: Node, feet: Vector3, channel_depth: float) -> float:
	if channel_depth <= 0.02:
		return 0.0
	# The channel query uses X/Z only; a deck above the water is dry.
	if world.has_method("get_river_surface_y_at"):
		var clearance := feet.y - float(world.get_river_surface_y_at(feet))
		if clearance > WATERLINE_CLEARANCE or (clearance > 0.0 and _on_deck(world, feet)):
			return 0.0
		# Low pier boards need the physical support check. Lowering the
		# general threshold would also hide immersion on uneven river banks.
		if clearance > .04 and world.has_method("get_sea_walk_depth_at") \
				and world.get_sea_depth_at(feet) > .02 and world.get_sea_walk_depth_at(feet) <= .02:
			return 0.0
	return channel_depth

static func _on_deck(world: Node, point: Vector3) -> bool:
	return world.has_method("_deck_covers_water") and world._deck_covers_water(point)

## Use the same exposed surface for footsteps, splashes and dropped objects.
static func water_contact_height(world: Node, point: Vector3) -> float:
	if world == null or not world.has_method("get_river_surface_y_at"):
		return NAN
	var depth: float = world.get_river_depth_at(point) if world.has_method("get_river_depth_at") else 0.
	if depth <= .02 and world.has_method("get_sea_walk_depth_at"):
		depth = world.get_sea_walk_depth_at(point)
	if depth <= .02:
		return NAN
	var surface: float = world.get_river_surface_y_at(point)
	if point.y > surface and _on_deck(world, point):
		return NAN
	return surface

const CAMPFIRE_INPUTS := {"Tronco": 2, "Palo": 1}
const CAMPFIRE_MATCH_SECONDS := 1.5
const CAMPFIRE_STICK_SECONDS := 8.0
const CAMPFIRE_IGNITION_STICKS := 2
const CAMPFIRE_REACH := 3.5
const CAMPFIRE_AUDIBLE_RANGE := 16.0
const BOT_MAX_TREES_PER_CAMPFIRE := 1

# -- Firearms (human player and survivor bots) -----------------------------
const RIFLE_MAG_SIZE := 5
const M4_MAG_SIZE := 30
const M4_BURST_ROUNDS := 3
const GUN_RELOAD_TIME := 2.2

# -- Hand-thrown weapons (same flight for players and bots) ----------------
const SPEAR_THROW_SPEED := 25.0
const BOLA_THROW_SPEED := 22.0
const THROW_MAX_DISTANCE := 45.0
const BOT_THROW_EFFECTIVE_RANGE := 22.0

# -- Survivor emergency recovery -----------------------------------------
const BOT_EMERGENCY_REFUGE_RADIUS := 1400.0
const BOT_HEAT_ALERT_TEMP := 37.75
const BOT_HEAT_RECOVERY_TEMP := 37.5

# -- Network -------------------------------------------------------------
const GAME_PORT := 5005
const DISCOVERY_PORT := 5006
const PEER_TIMEOUT_MS := 8000

# -- WorldAction ---------------------------------------------------------
const INTERACTION_CELL_SIZE := 4.0

# -- DayNightCycle -------------------------------------------------------
const LIGHTING_UPDATE_INTERVAL := 0.20
# Posicion del mundo en el globo: de ella salen amanecer/atardecer reales.
const WORLD_LATITUDE := 40.0    # peninsula iberica
const WORLD_LONGITUDE := -3.7   # centro peninsular (mediodia solar ~13:00 CET)
# Horario unico del mundo (hora decimal). Lo usan DayNightCycle y los bots:
# ningun sistema define sus propios umbrales de dia/noche. Son `static var`
# porque DayNightCycle los recalcula al arrancar y cada medianoche a partir
# de la fecha real del sistema — en noviembre el sol se pone ~18:00, en junio
# ~21:30; los valores de abajo son los respaldos de arranque.
static var DAWN_START := 5.5     # primera luz
static var NIGHT_END := 6.0      # fin de la noche de reloj
static var SUNRISE_END := 7.0    # pleno dia
static var PREP_START := 16.5    # ultimas horas de luz plena: preparar la noche
static var DUSK_START := 19.5    # el sol empieza a caer (crepusculo)
static var NIGHT_START := 21.5   # noche de reloj
const DARK_LIGHT := 0.35    # luz ambiente por debajo de la cual hace falta antorcha

# -- Farming -------------------------------------------------------------
const CROP_GROW_SECONDS := 450.0
const CROP_MOIST_GROWTH := 2.5    # moist soil (rain or watering) multiplies growth
const CROP_WATER_SECONDS := 300.0 # a watering keeps the bed moist this many seconds
const CROP_RAIN_MIN := 0.1        # mm of rain that counts as moist soil
const CROP_WATER_USE := 40.0      # bottle durability drained per watering
const CROP_ROT_SECONDS := 600.0   # a ripe crop rots this many seconds after ready

# Advance a saved or server-side record without a visual WorldAction. Settle
# the previous interval before starting a new watering or changing rain rate.
static func advance_crop(crop: Dictionary, now: float, raining := false) -> void:
	var state := str(crop.get("crop_state", "planted"))
	var ready := float(crop.get("ready_unix", 0.0))
	if state == "planted":
		var start := float(crop.get("updated_unix", crop.get("saved_unix", now)))
		var elapsed := maxf(0.0, now - start)
		var wet := elapsed if raining else clampf(float(crop.get("watered_until", 0.0)) - start, 0.0, elapsed)
		var growth := float(crop.get("growth", 0.0))
		var remaining := maxf(0.0, CROP_GROW_SECONDS - growth)
		crop.growth = minf(CROP_GROW_SECONDS, growth + elapsed + wet * (CROP_MOIST_GROWTH - 1.0))
		if crop.growth >= CROP_GROW_SECONDS:
			# Only wet seconds before ripening count. Spoilage uses wall time.
			var wet_growth := minf(remaining, wet * CROP_MOIST_GROWTH)
			ready = start + wet_growth / CROP_MOIST_GROWTH + (remaining - wet_growth)
			state = "ready"
	if state == "ready" and ready > 0.0 and now - ready >= CROP_ROT_SECONDS:
		state = "rotten"
	crop.crop_state = state
	crop.ready_unix = ready
	crop.updated_unix = now

# -- Food ------------------------------------------------------------------
# Carne cocinada por especie: [nombre, use_value, peso]. La especie viaja en
# el meta "species" del espeton (Carne ensartada) desde la pieza cruda.
# Orden nutritivo: oso > ciervo > lobo > zorro > ave; el pescado cocinado
# supera a toda la carne (COOKED_FISH = 50).
const COOKED_MEAT := {
	"": ["Carne cocinada", 35.0, 0.4],
	"oso": ["Carne asada de oso", 45.0, 0.5],
	"ciervo": ["Carne asada de ciervo", 40.0, 0.5],
	"lobo": ["Carne asada de lobo", 36.0, 0.4],
	"zorro": ["Carne asada de zorro", 32.0, 0.4],
	"ave": ["Carne asada de ave", 30.0, 0.35],
}
const COOKED_FISH := ["Pez cocinado", 50.0, 0.35]
# One raw catch has the same physical length on the line, in hand and as loot.
const CATCH_LENGTH := .32
const FISH_PROP_LENGTH := 2.95 # nose to tail in fish.glb model units (local Z)

# -- Shared asset paths ----------------------------------------------------
# Adapted character (Mixamo body + survival clothing skinned to the same rig).
const PLAYER_MODEL := "res://assets/characters/adapted/player_with_clothes.glb"
const NPC_HOSTILE_MODEL := "res://assets/external/quaternius_zombie_apocalypse/Characters/glTF/Characters_Matt_SingleWeapon.gltf"
const KNIFE_MODEL := "res://assets/external/quaternius_zombie_apocalypse/Weapons/glTF/Knife.gltf"
const MILITARY_HELMET_MODEL := "res://assets/models/equipment/tactical_helmet.glb"
const HEADLAMP_MODEL := "res://assets/characters/adapted/headlamp.glb"
const HEADLAMP_ITEM_NAME := "Linterna frontal"
const HEADLAMP_DROP_SCALE := 0.55
const DRESSING_MODEL := "res://assets/models/environment/heritage/botiquin.glb"
const LOG_MODEL := "res://assets/models/environment/heritage/tronco.glb"
const BANDAGE_MODEL := "res://assets/models/props/bandage_roll.glb"
const MILITARY_BACKPACK_MODEL := "res://assets/characters/adapted/military_backpack.glb"
const BACKPACK_MODEL := "res://assets/characters/adapted/backpack_detailed.glb"
const FISHERMANS_HAT_MODEL := "res://assets/external/polyhaven/fishermans_hat/fishermans_hat_1k.gltf"
const GARDEN_GLOVES_MODEL := "res://assets/external/polyhaven/garden_gloves_01/garden_gloves_01_1k.gltf"
const WOLF_MODEL := "res://assets/models/animals/wolf_companion.glb"
const DEER_MODEL := "res://assets/models/wildlife/deer.glb"
const FOX_MODEL := "res://assets/models/wildlife/fox.glb"
const BEAR_MODEL := "res://assets/models/wildlife/bear.glb"
const RIVERBANK_DIR := "res://assets/models/props/shore/"
const LAKE_DIR := "res://assets/models/props/lake/"
const BIRD_MODEL := "res://assets/external/bird/simple_bird.glb"

# Animal-head tocados generated by tools/blender/make_pelt_headdresses.py —
# each keeps the real animal head and draped pelt of that species.
const PELT_DIR := "res://assets/characters/adapted/pelt/"
const PELT_HEADDRESS := {
	"lobo": PELT_DIR + "headdress_lobo.glb",
	"lobo negro": PELT_DIR + "headdress_lobo.glb",
	"ciervo": PELT_DIR + "headdress_ciervo.glb",
	"zorro": PELT_DIR + "headdress_zorro.glb",
	"oso": PELT_DIR + "headdress_oso.glb",
}
const PELT_DEFAULT_SPECIES := "lobo"

# Seamless fur tiles cropped from a fur-dense island of each species' real
# albedo atlas (tools/blender/make_pelt_fur_tiles.py). The raw atlases are UV
# unwraps on a flat background — sampling them directly would paint garments
# with the background fill. "ave" has no albedo texture (flat-color GLB), so
# its tile is synthesized feather streaks in the Bird_Body tint.
const PELT_FUR_TEXTURES := {
	"lobo": "res://assets/textures/pelt/fur_lobo.png",
	"lobo negro": "res://assets/textures/pelt/fur_lobo.png",
	"ciervo": "res://assets/textures/pelt/fur_ciervo.png",
	"zorro": "res://assets/textures/pelt/fur_zorro.png",
	"oso": "res://assets/textures/pelt/fur_oso.png",
	"ave": "res://assets/textures/pelt/fur_ave.png",
}
const PELT_FUR_ITEMS := ["Chaqueta de piel", "Pantalones de piel", "Botas de piel", "Guantes de piel", "Gorro de piel", "Tocado de piel animal"]
