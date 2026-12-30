extends RefCounted
const GraphicsSettings=preload("res://scripts/GraphicsSettings.gd")

const DIR := "res://assets/models/environment/east_coast/"
const Mouth = preload("res://scripts/RiverMouth.gd")
const Landscape = preload("res://scripts/CoastLandscape.gd")
const Ridge = preload("res://scripts/MountainRidge.gd")
const Military = preload("res://scripts/CoastMilitary.gd")
const Supplies = preload("res://scripts/CoastSupplies.gd")
const Heritage = preload("res://scripts/Heritage.gd")
const Optics = preload("res://scripts/FieldOptics.gd")
const Swell = preload("res://scripts/SeaSwell.gd")
const STATION := Vector3(25, 0, 630)
const DOOR := STATION + Vector3(-1.1,.15,4.86)
const PIER := Vector3(509,0,690)
const SALINAS_PIER := Vector3(500,0,4708)
const SALINAS_HEAD := Rect2(520,4705,40,6)
const SALINAS_RAMP := Rect2(496,4706,24,4)
const FISHING_BERTH := Rect2(522,4711,40,15.2)
const LANDSCAPE_OFFSET := Vector3(510,0,684)
const CAY := Vector3(800,0,690)
const SALT_ISLAND := Vector3(940,0,529)
const NORTH_ISLAND := Vector3(760,0,-301)
const LIGHTHOUSE_ISLAND := Vector3(1500,0,150)
const NEEDLE_ISLAND := Vector3(2040,0,-155)
const INNER := [CAY, SALT_ISLAND, NORTH_ISLAND, LIGHTHOUSE_ISLAND, NEEDLE_ISLAND]
const ISLANDS := INNER + Supplies.OUTER
const ISLAND_TERRAIN := {"cay":"Cayo de Pinos", "salt_island":"Bajo de Sal", "north_island":"Isla Norte",
	"lighthouse_island":"Isla del Faro", "needle_island":"Isla de la Aguja",
	"heath_island":"Isla del Brezo","alder_island":"Isla de los Alisos","watch_island":"Isla del Vigia",
	"reed_island":"Isla del Junco","arch_island":"Isla del Arco","horizon_island":"Isla del Horizonte"}
static var _island_material: ShaderMaterial
# Farthest dry ground from each island's centre, with a margin: landing
# authority, wave rays and navigation grids stop here.
const ISLAND_REACH := [175.0, 175.0, 175.0, 210.0, 155.0, 165.0, 195.0, 155.0, 175.0, 190.0, 165.0]
const MOORING := Vector3(514.5,.065,698.0)
# Floating rowboats moored just past the waterline, at profile u≈505
# (pos.x = 505 + shore_shift(z)) so the bow stays wet and the stern shoreward.
const BEACH_BOATS := {"east2":-300.0,"east3":120.0,"east4":470.0,"east5":835.0,"east6":4696.0}
const BOUNDS := Swell.BOUNDS
const FLOOR_HEIGHT := 3.8
const STATION_GROUND := .15
const STATION_ROOF := STATION_GROUND+FLOOR_HEIGHT*2
const WATER_Y := .265
# Additional query-only bit: characters, dropped items and hulls cannot turn
# open water into a temporary landing surface. Bodies retain layer 1 for feet.
const BED_LAYER := 1 << 20
const SAMPLE := preload("res://scripts/Shotgun.gd").NAME
const SHELLS := "Cartuchos de corredera"
const SHELL_TYPE := "ammo_shell"

# The shoreline is no longer a straight line at x≈501: a sum of sines shifts
# the whole profile east/west with z (single source: CoastLandscape).

static func near_salinas_pier(point: Vector3) -> bool:
	return SALINAS_HEAD.grow(15).has_point(Vector2(point.x,point.z))

# Kinematic hulls need the waterline footprint in addition to the walking GLB.
static func pier_hull_blocked(point: Vector3) -> bool:
	if absf(point.z-SALINAS_PIER.z) <= 3.5:
		var at := Vector2(point.x,point.z)
		return SALINAS_HEAD.grow(.40).has_point(at) or SALINAS_RAMP.has_point(at)
	return (point.x >= 498.0 and point.x <= 515 and point.z >= 681.65 and point.z <= 696.9) \
		or (point.x >= 515 and point.x <= 518.2 and point.z >= 685.7 and point.z <= 687)

static func shore_shift(z: float) -> float:
	return Landscape.shore_shift(z)

static func shore_x(z: float) -> float:
	return 501.3 + shore_shift(z)

static func item_model(item_name: String) -> String:
	match item_name:
		SAMPLE, "Muestra de escopeta": return preload("res://scripts/Shotgun.gd").MODEL
		SHELLS: return DIR + "shell_box.glb"
		Optics.ITEM: return Optics.MODEL
	return ""

static func station_contains(pos: Vector3, margin := 0.0) -> bool:
	return absf(pos.x-STATION.x) <= 7+margin and absf(pos.z-STATION.z) <= 5+margin

static func station_shelters(pos: Vector3) -> bool:
	var p:=pos-STATION
	return station_contains(pos,-.2) and p.y>=-.2 and (p.y<STATION_ROOF-.15 \
		or (p.x< -3.9 and p.z<3.3 and p.y<10.2))

static func _island_ground() -> ShaderMaterial:
	if _island_material == null:
		_island_material = MaterialFactory.make_island_terrain_material().duplicate()
		# The island variant packs beach-normal X/Y in the alpha channels of
		# the two colour maps it already samples. This keeps the complete
		# Terrain3D material within the sixteen GLES3 image units.
		_island_material.set_shader_parameter("sand_texture",load("res://assets/external/polyhaven/aerial_beach_01/textures/aerial_beach_01_diff_nx_2k.webp"))
		_island_material.set_shader_parameter("soil_texture",load("res://assets/textures/dirt_road/Ground038_1K_Color_beachny.webp"))
	return _island_material

static func _island_floor(world: Node3D, key: String, origin: Vector3, yaw: float) -> void:
	var body := StaticBody3D.new()
	body.name = key
	body.position = origin
	body.rotation.y = yaw
	body.collision_layer = 1 | BED_LAYER
	var collision := CollisionShape3D.new()
	collision.shape = Ridge.island_shape(key)
	body.add_child(collision)
	world.add_child(body)

static func install_part(world, name_: String, origin: Vector3, server: bool, distance: float, yaw := 0.0) -> void:
	var island: String = ISLAND_TERRAIN.get(name_, "")
	if not island.is_empty():
		_island_floor(world, island, origin, yaw)
	for suffix in ["_physics",""]:
		if server and suffix.is_empty():
			continue
		# Only Pinos has additional colliders in its Blender scene (the depot).
		if suffix == "_physics" and not island.is_empty() and name_ != "cay":
			continue
		var part: Node3D = load(DIR + name_ + suffix + ".glb").instantiate()
		if suffix == "_physics" and name_ == "cay":
			part.get_node(island).free()
		part.position = origin
		part.rotation.y = yaw
		world.add_child(part)
		if suffix == "_physics" and name_ == "station":
			for body in part.find_children("*","StaticBody3D",true,false):
				if str(body.name).begins_with("StairRamp"):
					body.add_to_group("stair_surface")
		elif suffix == "_physics" and island.is_empty():
			# Island ground is already installed. Its buildings are solid,
			# but their roofs and shelves must not count as the seabed.
			for body in part.find_children("*","StaticBody3D",true,false):
				# import_dock_pier.py keeps the original walls and railings
				# alongside the walk surfaces. Their tops are not a floor.
				if name_ == "dock_pier":
					if "VdHWalls" in body.name or "Fence" in body.name:
						continue
					body.add_to_group("pier_walkway")
				elif name_ == "salinas_pier":
					if not str(body.name).begins_with("SalinasWalk"):
						continue
					body.add_to_group("pier_walkway")
				body.collision_layer |= BED_LAYER
		if suffix.is_empty():
			if name_ == "salinas_pier" and world.get("day_cycle") is DayNightCycle:
				preload("res://scripts/MarineLights.gd").new().mount_pier(part, world.day_cycle)
			for m in part.find_children("*","MeshInstance3D",true,false):
				m.visibility_range_end = 45 if str(m.name).begins_with("Interior") else distance
				if str(m.name) == island:
					m.transform = Transform3D.IDENTITY
					m.mesh = Ridge.mesh_for(island)
					m.material_override = _island_ground()
					m.visibility_range_end=Supplies.Lighthouse.VIEW_DISTANCE
				elif str(m.name).ends_with("Details"):
					m.material_override=Landscape.rock_material()
				elif name_=="estuary_mainland" and str(m.name).begins_with("PlayaDressing"):
					# Baked beach clutter in 100 m chunks: vertex-coloured, lit
					# from both sides (grass blades, seaweed) and range-culled.
					m.material_override=Landscape.dressing_material()
					m.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					m.visibility_range_end=150
					m.visibility_range_end_margin=20
					m.visibility_range_fade_mode=GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
				elif name_=="estuary_mainland":
					m.material_override=Landscape.rock_material() if str(m.name).ends_with("Details") else Landscape.mainland_ground_material()
					# Long shoreline bounds must not cull at their distant centre.
					m.visibility_range_end=0
					# Sand and seabed only receive shadows: a ground sheet
					# drawn again in every cascade shades nothing.
					if not str(m.name).ends_with("Details"):
						m.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				elif str(m.name)=="DepositoAcabados":
					m.visibility_range_end=90
					m.visibility_range_end_margin=15
					m.visibility_range_fade_mode=GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

static func create(world, server: bool) -> void:
	if not server:
		Heritage.request("litoral")
	var first: int = world.get_child_count()
	install_part(world,"station",STATION-Vector3.UP*.85,server,180)
	var precinct: Array = world.war_damage.parts_since(world,first) if is_instance_valid(world.get("war_damage")) else []
	install_part(world,"dock_pier",Vector3(501.3,.22,690),server,170,-PI/2)
	install_part(world,"salinas_pier",SALINAS_PIER,server,450)
	var depot := []
	for key: String in ISLAND_TERRAIN:
		var distance := 650.0 if key in ["cay","salt_island","north_island"] else 1050.0
		first = world.get_child_count()
		install_part(world,key,LANDSCAPE_OFFSET,server,Supplies.Lighthouse.VIEW_DISTANCE if key=="lighthouse_island" else distance)
		if key=="cay":
			# The Blender exports also contain the island and its rock detail.
			for i in range(first,world.get_child_count()):
				depot.append_array(world.get_child(i).find_children("Deposito*","Node3D",false,false))
	Military.create(world,server,depot)
	if not server:
		precinct.append(Heritage.place(world,"litoral","Precinct",STATION,180))
		precinct.append(Heritage.place(world,"litoral","Briefing",STATION,55))
		var stores := Heritage.place(world,"litoral","Stores",Military.DEPOT.pos,85)
		if is_instance_valid(world.get("war_damage")):
			world.war_damage.attach("coast_depot",stores)
	var door := Door.new()
	door.name = "litoral_07_door"
	door.position = DOOR
	world.add_child(door)
	door.setup("Puerta de la comisaria",Vector3(2.2,2.5,.13),Color.DARK_SLATE_GRAY,-95,"",true)
	if not server:
		var leaf: Node3D = load(DIR+"door.glb").instantiate()
		door.add_child(leaf)
		for m in leaf.find_children("*","MeshInstance3D",true,false):
			m.visibility_range_end = 120
	var idx: int = world._register_wildlife_blocker(STATION,9)
	world.wildlife_blockers[idx].merge({"door":door,"door_name":str(door.name),"door_pos":DOOR,
		"door_center":STATION+Vector3(0,.15,4.86),"door_out_dir":Vector2.DOWN,
		"house_bounds":Rect2(STATION.x-7,STATION.z-5,14,10)},true)
	if is_instance_valid(world.get("war_damage")):
		world.war_damage.building("litoral_07",Transform3D(Basis.IDENTITY,STATION),
			Vector3(14.4,11,10.4),9,"Venta",precinct+[door],[idx])
	# Physical salt-water bed and a continuous apron from the old ground plane.
	var centre := BOUNDS.get_center()
	world._create_invisible_collision_box("EastSeabed",Vector3(centre.x,-6.4,centre.y),
		Vector3(BOUNDS.size.x,.4,BOUNDS.size.y),1|BED_LAYER)
	install_part(world,"estuary_mainland",Vector3(500,0,0),server,0)
	if not server:
		var art: Node3D=load(DIR+"estuary_sea.glb").instantiate()
		var water:=Landscape.Water.new()
		water.name="CoastalWater"
		water.mesh=(art.find_child("MarCostero",true,false) as MeshInstance3D).mesh
		water.position=Vector3(500,WATER_Y,0)
		# Reaches and sea share one material so the estuary has no seam.
		if world.has_method("_water_surface_material"):
			water.material_override=world._water_surface_material()
			water.shared_channel_material=true
		else:
			water.material_override=MaterialFactory.make_river_water_material()
		water.scene_reflections_enabled=false
		water.open_sea=true
		water.river_mouth_seam = Mouth.WAVE_SEAM
		water.layers=RiverWater.WATER_LAYER
		water.set_is_lake(true)
		water.add_to_group("river_water")
		water.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var horizon:=MeshInstance3D.new()
		horizon.mesh=(art.find_child("HorizonteMarino",true,false) as MeshInstance3D).mesh
		horizon.layers=water.layers
		horizon.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		water.add_child(horizon)
		art.free()
		world.add_child(water)
		# RiverWater._ready duplicates/configures the lake material. Share the
		# final instance, including later weather changes, across the horizon.
		horizon.material_override=water.material_override
		Landscape.add_fish(world,Landscape.fish_specs(LANDSCAPE_OFFSET,Callable(EastCoastDepth,"depth")))
	# Contain foot travel at the edge of the new seabed, not across the entrance.
	for wall in [[Vector3(BOUNDS.end.x,-6.4,centre.y),Vector3(.4,12,BOUNDS.size.y)],
			[Vector3(centre.x,-6.4,BOUNDS.position.y),Vector3(BOUNDS.size.x,12,.4)],
			[Vector3(centre.x,-6.4,BOUNDS.end.y),Vector3(BOUNDS.size.x,12,.4)]]:
		world._create_invisible_collision_box("SeaLimit",wall[0],wall[1])
	var boats: Dictionary = {}
	var boat = load("res://scripts/EastBoat.gd").new()
	boat.name = "EastLaunch"
	boat.boat_id = "east"
	boat.mooring = MOORING
	boat.position = MOORING
	boat.rotation.y = PI/2
	boats["east"] = boat
	world.add_child(boat)
	# Extra rowboats moored along the beach use the animated lake-oars model
	# instead of the authored pier launch: players get oar motion, splash and
	# rowing sound exactly like the lake boat.
	for id: String in BEACH_BOATS:
		var zb: float = BEACH_BOATS[id]
		var row = load("res://scripts/EastBoat.gd").new()
		row.name = "EastRowboat" + id.trim_prefix("east")
		row.boat_id = id
		row.mooring = Vector3(505.0 + shore_shift(zb), MOORING.y, zb)
		row.position = row.mooring
		row.rotation.y = PI/2
		row.rowboat_visual = true
		boats[id] = row
		world.add_child(row)
	# The sloop lies alongside the north face of the pier, bow to the sea.
	var sloop = load("res://scripts/Sailboat.gd").new()
	sloop.name = "EastSailboat"
	sloop.boat_id = "eastsail"
	sloop.position = sloop.BERTH
	sloop.rotation.y = PI/2
	boats["eastsail"] = sloop
	world.add_child(sloop)
	var large = load("res://scripts/LargeSailboat.gd").new()
	large.name = "EastLargeSailboat"
	large.boat_id = "eastlarge"
	large.position = large.LARGE_BERTH
	large.rotation.y = PI / 2
	boats["eastlarge"] = large
	world.add_child(large)
	var tender = load("res://scripts/EastBoat.gd").new()
	tender.name = "EastTender"
	tender.boat_id = "easttender"
	tender.rowboat_visual = true
	tender.mooring = large.tender_abeam_position()
	tender.position = tender.mooring
	tender.rotation.y = large.rotation.y
	boats[tender.boat_id] = tender
	world.add_child(tender)
	var fishing = load("res://scripts/Gelliswick.gd").new()
	fishing.name = "SvitzerGelliswick"
	fishing.boat_id = "eastfish"
	var berth := FISHING_BERTH.get_center()
	fishing.position = Vector3(berth.x, MOORING.y, berth.y)
	fishing.rotation.y = PI / 2
	boats[fishing.boat_id] = fishing
	world.add_child(fishing)
	var skiff = load("res://scripts/EastBoat.gd").new()
	skiff.name = "GelliswickTender"
	skiff.boat_id = fishing.TENDER_ID
	skiff.rowboat_visual = true
	skiff.mooring = fishing.tender_abeam_position()
	skiff.position = skiff.mooring
	skiff.rotation.y = fishing.rotation.y
	boats[skiff.boat_id] = skiff
	world.add_child(skiff)
	world.east_boats = boats
	if large._authority():
		large.tow_boat(tender)
		fishing.tow_boat(skiff)
	else:
		# Cached snapshots may predate the tender nodes and the fleet dictionary.
		for ship in [large, fishing]:
			if not ship.towed_boat_id.is_empty():
				ship._apply_tow(ship.towed_boat_id)
	world.east_rowboat = boats["east"]
	_create_saltwater_actions(world)
	_create_island_orchards(world)
	Supplies.create(world, server)
	Optics.place(world,"litoral_07",STATION+Vector3(-.716,4.778,.278),PI)
	if not server:
		var sea: Node = load("res://scripts/SeaAmbience.gd").new()
		world.add_child(sea)
		var waves: Node = load("res://scripts/ShoreWaves.gd").new()
		world.add_child(waves)
	for def in [["litoral_07_sample",SAMPLE,"weapon_rifle",3.2,1,Vector3(4.15,.98,-2.45)],
			["litoral_07_shells",SHELLS,SHELL_TYPE,.07,4,Vector3(3.52,.98,-2.48)]]:
		world._create_pickup_item({"id":def[0],"name":def[1],"type":def[2],"weight":def[3],"qty":def[4],
			"pos":STATION+def[5],"floor_y":.98,"paths":[item_model(def[1])],"scale":1.0,
			"rot":Vector3(0,90,90) if def[1]==SAMPLE else Vector3.ZERO})
		var visual = world.get_node_or_null("Pickup_"+def[0])
		if visual:
			for m in visual.find_children("*","MeshInstance3D",true,false):
				m.visibility_range_end = 20

# A pure sampler is available during generation, before physics has registered
# the imported collision shapes. It never marks the sea as drinking water.
class EastCoastDepth:
	const NorthCoast = preload("res://scripts/NorthCoastTerrain.gd")
	static var _north_coast: Resource = load(NorthCoast.FILE)
	static func depth(pos: Vector3) -> float:
		return maxf(0,WATER_Y-ground_height(pos))
	static func ground_height(pos: Vector3) -> float:
		var floor_y:=Landscape.height_at(pos,LANDSCAPE_OFFSET)
		if pos.x >= NorthCoast.END.x:
			return floor_y
		# The playable sea rectangle overlaps the surveyed coastal mountains
		# west of the shifted waterline. That land wins over the nominal beach
		# profile; otherwise bots, fish and swimming see a flooded mountainside.
		if _north_coast != null and NorthCoast.survey_contains(pos):
			floor_y = maxf(floor_y,_north_coast.height(pos.x,pos.z))
		# u is the cross-shore coordinate after the wavy waterline shift.
		var u:=pos.x-Landscape.shore_shift(pos.z)
		if u < 488.0 and pos.x >= BOUNDS.position.x and pos.z > GameConst.MOUNTAIN_NORTH:
			# Match the Blender backshore apron between the slab and first beach column.
			var span := NorthCoast.inland_edge(pos.z)-BOUNDS.position.x
			floor_y = maxf(floor_y,lerpf(.10,-.04,(pos.x-BOUNDS.position.x)/span))
		elif u<488:
			floor_y=maxf(floor_y,0.0)
		elif u<492:
			floor_y=maxf(floor_y,lerpf(-.04,.11,(u-488)/4))
		elif u<=497:
			floor_y=maxf(floor_y,lerpf(.11,.44,(u-492)/5))
		elif u<=500:
			floor_y=maxf(floor_y,lerpf(.44,.56,(u-497)/3))
		elif u<504:
			floor_y=maxf(floor_y,lerpf(.56,-.35,(u-500)/4))
		elif u<526:
			floor_y=maxf(floor_y,lerpf(-.35,-2,(u-504)/8) if u<512 else lerpf(-2,-6,(u-512)/14))
		if u >= 465.0 and u <= 526.0:
			return Mouth.cut_height(pos.x, pos.z, floor_y)
		return floor_y

static func append_forest(world, batches: Array, positions: Array) -> void:
	for spec: Dictionary in Landscape.trees():
		var t:=Landscape.tree_transform(spec,LANDSCAPE_OFFSET)
		var variant:=int(spec.variant)
		batches[variant].append(t)
		positions.append(t.origin)
		var tree_id:=absi(roundi(t.origin.x)*73856093 ^ roundi(t.origin.z)*19349663)
		world._register_tree_in_grid({"pos":t.origin,"id":tree_id,"visual_name":"Tree_%d"%tree_id,
			"active":false,"multimesh":true,"variant_idx":variant,"mm_transform":t})

## Client-only groundcover uses the world's spatial batches, wind and distance
## LOD. Fixed candidates and a private RNG keep quality changes out of gameplay.
static func append_ground_cover(world) -> void:
	if world.net != null and world.net.is_dedicated_server:
		return
	var rng:=RandomNumberGenerator.new()
	rng.seed=GameConst.WORLD_SEED ^ 0xC0A57
	var quality:=GraphicsSettings.vegetation_density_factor()*clampf(GraphicsSettings.detail_factor()/1.35,.35,1.0)
	var clear:=Military.ground_cover_clearances()
	clear = clear.duplicate()
	clear.append_array(Supplies.clearances())
	var regions: Array[Rect2]=[]
	for field: Dictionary in Landscape.data().fields:
		if str(field.name)!="Faro del Oeste":
			regions.append(Rect2(Vector2(field.x+LANDSCAPE_OFFSET.x,field.z+LANDSCAPE_OFFSET.z),
				Vector2((field.nx-1)*field.step,(field.nz-1)*field.step)))
	# Coordinates in the last region are metres inland of the irregular shore.
	regions.append(Rect2(-32,BOUNDS.position.y+12,30,BOUNDS.size.y-24))
	var count:=0
	var slice_start:=Time.get_ticks_usec()
	for region_index in regions.size():
		var region:=regions[region_index]
		var mainland:=region_index==regions.size()-1
		var spacing:=1.25
		for iz in ceili(region.size.y/spacing):
			for ix in ceili(region.size.x/spacing):
				if Time.get_ticks_usec()-slice_start>25000:
					await world.get_tree().process_frame
					slice_start=Time.get_ticks_usec()
				var p:=Vector3(region.position.x+(ix+rng.randf())*spacing,0,
					region.position.y+(iz+rng.randf())*spacing)
				# Consume every candidate's samples before any quality/placement veto.
				var density_roll:=rng.randf()
				var quality_roll:=rng.randf()
				var size_roll:=rng.randf()
				var width_roll:=rng.randf()
				var tint_roll:=rng.randf()
				var kind_roll:=rng.randf()
				if quality_roll>quality:
					continue
				var shore_cover:=1.0
				if mainland:
					var inland:=p.x
					p.x+=500+shore_shift(p.z)
					if absf(p.z - Mouth.Z) < Mouth.cut_extent(p.x) or station_contains(p,5.0) or (absf(p.z-690)<32 and inland> -17):
						continue
					shore_cover=1.0-Landscape.mainland_sand_weight(p)
					p.y=world._get_exact_ground_y(p.x,p.z)
					# The curved backshore has low spots inside the sea footprint.
					# The old mainland slab west of it is dry even at y=0.
					if p.x>=BOUNDS.position.x and p.y<WATER_Y:
						continue
					if p.y>1.0 or world._is_near_road(p,1.0) or shore_cover<.04:
						continue
				else:
					p.y=Landscape.height_at(p,LANDSCAPE_OFFSET)
					if p.y<.75:
						continue
					shore_cover=smoothstep(.75,2.8,p.y)
					var slope:=maxf(absf(Landscape.height_at(p+Vector3.RIGHT,LANDSCAPE_OFFSET)-p.y),
						absf(Landscape.height_at(p+Vector3.BACK,LANDSCAPE_OFFSET)-p.y))
					if slope>.72:
						continue
				var blocked:=false
				for footprint: Rect2 in clear:
					if footprint.has_point(Vector2(p.x,p.z)):
						blocked=true
						break
				if blocked:
					continue
				var wear:=0.0 if mainland else Landscape.wear_at(p,LANDSCAPE_OFFSET)
				var patch: float=world._ground_patch_density(p)
				var density:=lerpf(.18,.94,patch)*lerpf(.12,1.0,shore_cover)*(1.0-smoothstep(.44,.88,wear))
				if density_roll>density:
					continue
				p.y+=.008
				var tint:=Color(.20,.30,.10).lerp(Color(.36,.40,.18),tint_roll)
				tint=tint.lerp(Color(.42,.40,.23),1.0-shore_cover)
				if mainland and kind_roll<.045 and patch>.55 and shore_cover>.18 and shore_cover<.88:
					# Decorative scrub uses the existing bush batches without
					# adding harvest actions or consuming the gameplay RNG.
					var scale_value := lerpf(.15,.25,size_roll)
					var basis := Basis(Vector3.UP,width_roll*TAU).scaled(Vector3.ONE*scale_value)
					world._pending_bushes.append({"part":"Mata","t":Transform3D(basis,p)})
				elif kind_roll<(.18 if mainland else .075) and patch>.55 and wear<.35:
					var tuft_rng:=RandomNumberGenerator.new()
					tuft_rng.seed=hash(p)
					world._queue_tall_grass_instance(p,lerpf(.45,.78,size_roll) if mainland else lerpf(.30,.52,size_roll),tint,tuft_rng)
				else:
					world._queue_grass_instance(p,lerpf(.18,.40,size_roll),lerpf(.35,.65,width_roll),tint)
				count+=1
	print("[COAST_COVER] clumps=",count," quality=",snappedf(quality,.01))

# Small orchards on every island: fruit trees double as food sources for
# bots and players visiting by boat.
static func _create_island_orchards(world) -> void:
	var idx := 90
	for isl: Vector3 in ISLANDS:
		var plots := [Vector2(-30,18),Vector2(24,-22),Vector2(6,34),Vector2(-14,-40),Vector2(38,10)]
		if isl == LIGHTHOUSE_ISLAND:
			# The keeper's orchard rings the well terrace above the cove.
			plots = [Vector2(-68,14),Vector2(-66,34),Vector2(-50,40),Vector2(-34,32),Vector2(-40,2)]
		elif isl == NEEDLE_ISLAND:
			# Keep the approach clear and avoid the steep northern ridge.
			plots = [Vector2(-49,26),Vector2(-35,33),Vector2(-30,7),Vector2(-12,23),Vector2(6,34)]
		elif isl in Supplies.OUTER:
			plots = [Vector2(-61,36),Vector2(-48,43),Vector2(-33,39),Vector2(-20,34),Vector2(-16,3)]
		for off: Vector2 in plots:
			var pos := Vector3(isl.x+off.x,0,isl.z+off.y)
			if world._can_place_ground_vegetation(pos):
				world._create_fruit_tree(pos,idx)
				idx += 1

static func _create_saltwater_actions(world) -> void:
	var points: Array=[]
	# Keep existing action IDs stable for old saves: the northern coast and
	# then each later island are appended after the original shores.
	for z in range(355,897,6):
		points.append(Vector3(503.3+shore_shift(z),WATER_Y,z))
	# Preserve the order even if Blender changes the order of its fields.
	var fields := {}
	for field: Dictionary in Landscape.data().fields:
		fields[field.name] = field
	for key: String in ISLAND_TERRAIN:
		if key=="lighthouse_island":
			for z in range(-495,355,6):
				points.append(Vector3(503.3+shore_shift(z),WATER_Y,z))
		elif key=="heath_island":
			for z in range(901,int(GameConst.SOUTH_TERRAIN_END)-3,6):
				points.append(Vector3(503.3+shore_shift(z),WATER_Y,z))
		var field: Dictionary = fields[ISLAND_TERRAIN[key]]
		# Island shorelines are disjoint. Only compare points on this island.
		var first := points.size()
		for i in field.heights.size():
			var h:=float(field.heights[i])
			if h<-.25 or h>.28:
				continue
			var p:=Vector3(field.x+(i%int(field.nx))*field.step,WATER_Y,
				field.z+floorf(float(i)/int(field.nx))*field.step)+LANDSCAPE_OFFSET
			var near:=false
			for j in range(first,points.size()):
				if p.distance_squared_to(points[j])<5.5*5.5:
					near=true
					break
			if not near:
				points.append(p)
	for z in range(int(GameConst.SOUTH_TERRAIN_END)-3,int(BOUNDS.end.y)-3,6):
		points.append(Vector3(503.3+shore_shift(z),WATER_Y,z))
	for z in range(-501,int(BOUNDS.position.y)+2,-6):
		points.append(Vector3(503.3+shore_shift(z),WATER_Y,z))
	for i in points.size():
		var action=world._create_world_action("coast_seawater_%d"%i,"drink_seawater","Agua del mar",
			points[i],Vector3(5,.5,5),Color(0,0,0,0),true,false)
		action.set_meta("water_reach",3.5)
		action.set_meta("drink_source","del mar")
