extends RefCounted
## Physical fuel depots and existing aviation service pads. Coordinates are
## resolved from the host's world; a client cannot supply a location or litres.
const Lince = preload("res://scripts/NorthAirbase.gd")
const West = preload("res://scripts/WestTerrain.gd")
const Pass = preload("res://scripts/NorthPass.gd")
const Works = preload("res://scripts/FrontierWorks.gd")
const CITY := Vector3(111,preload("res://scripts/RiverTerrain.gd").DRY_HEIGHT,784)
const MILL := West.MILL + Vector3(-23,0,-6)
const RADIUS := 22.0
const DEPOTS := [
	["taller",Vector3(104,0,782)], ["aserradero",West.MILL+Vector3(-30,0,6)],
	["central",West.POWER+Vector3(-21,0,4)], ["embalse",West.LANDING+Vector3(-22,0,5)],
	["lince_o",Lince.ORIGIN+Vector3(-52,0,15)], ["lince_c",Lince.ORIGIN+Vector3(-18,0,15)],
	["lince_e",Lince.ORIGIN+Vector3(18,0,15)], ["lince_m",Lince.ORIGIN+Vector3(48,0,11)],
	["motor",Lince.ORIGIN+Vector3(78,0,36)],
]

static func install(world, server: bool) -> void:
	for item in DEPOTS:
		depot(world,server,item[0],item[1])
	for id in ["rescue_helicopter","summit_helicopter","city_helicopter"]:
		if world.helicopters.has(id):
			world.fuel_sites[id] = world.helicopters[id].global_position
	for site in West.SITES:
		world.fuel_sites[str(site)] = site + West.PAD
	world.fuel_sites["mina"] = Pass.LANDING
	world.fuel_sites["observatorio"] = Pass.High.LANDING
	world.fuel_sites["visita"] = Lince.VISITOR
	for i in Lince.PADS.size():
		world.fuel_sites["apache_%d"%i] = Lince.pad(i)

static func depot(world, server: bool, id: String, at: Vector3) -> void:
	world.fuel_sites[id] = at
	var tank: StaticBody3D = world._create_invisible_collision_box("Fuel_"+id,at,Vector3(3.71,1.78,1.61))
	tank.add_to_group("prop_collision")
	world._register_wildlife_blocker(at,1.98)
	if not server:
		Works.place(tank,"FuelStation",Vector3.ZERO,0,285)
		for side in [-1,1]:
			var plate := Label3D.new()
			plate.text = "FUEL"
			plate.position = Vector3(-1.554,3.109,.496+.065*side)
			plate.rotation.y = PI if side<0 else 0
			plate.pixel_size = .008
			plate.font_size = 51
			plate.visibility_range_end = 80
			tank.add_child(plate)

static func in_range(p: Vector3, site: Vector3) -> bool:
	return absf(p.y-site.y)<2.25 and p.distance_squared_to(site)<=RADIUS*RADIUS

static func closest(world: Node, p: Vector3) -> Vector3:
	var sites = world.get("fuel_sites")
	var nearest := Vector3.INF
	var best := INF
	if sites is Dictionary:
		for pos: Vector3 in sites.values():
			# An adjacent pump up a slope must not mask a usable level pad.
			if in_range(p,pos):
				return pos
			var distance := p.distance_squared_to(pos)
			if distance < best:
				nearest = pos
				best = distance
	return nearest

static func nearby(world: Node, p: Vector3) -> bool:
	return in_range(p,closest(world,p))
