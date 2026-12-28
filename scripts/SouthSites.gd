extends RefCounted
## Ferrera, its airport and the roadside refuges. The dimensions are those
## of the Blender kit, in metres. Front doors face local -Z.
const Roads = preload("res://scripts/SouthRoutes.gd")
const Sites = preload("res://scripts/FrontierSites.gd")
const Village = preload("res://scripts/LasTejeras.gd")
const Airbase = preload("res://scripts/NorthAirbase.gd")
const Fuel = preload("res://scripts/VehicleService.gd")
const Supplies = preload("res://scripts/CoastSupplies.gd")
const Signs = preload("res://scripts/NorthSites.gd")
const Camp = preload("res://scripts/MilitaryCamp.gd")
const TOWN := Roads.TOWN
const FIELD := Roads.FIELD
const TERMINAL := FIELD+Vector3(36,0,60)
const MILL := TOWN+Vector3(-76,0,-34)
const BARRACKS := FIELD+Vector3(54,0,-54)
const MILL_DEPOT := TOWN+Vector3(84,0,16)
const MILL_PUMP := TOWN+Vector3(21,0,14)
const FIELD_DEPOT := FIELD+Vector3(-42,0,21)
const FIELD_PUMP := TERMINAL+Vector3(-13,0,-18)
const TOWER := FIELD+Vector3(-92,0,55)
const TENTS := [FIELD+Vector3(-142,0,48),FIELD+Vector3(-164,0,48)]
const HANGARS := [-194,-140,-86,130,184]
const BAYS := [MILL+Vector3.LEFT*33,MILL,MILL+Vector3.RIGHT*33,
	TOWN+Vector3(-112,0,32),TOWN+Vector3(-78,0,32),TOWN+Vector3(-44,0,32)]
const BLOCKS := [
	[Vector3(38,0,-73),"WorksFlats","ECONOMATO"],
	[Vector3(90,0,-73),"Dispensary","DISPENSARIO"],
	[Vector3(80,0,-28),"Exchange","AYUNTAMIENTO"],
	[Vector3(-97,0,78),"Exchange","CORREOS"],
	[Vector3(41,0,82),"Dispensary","VIAJEROS"],
	[Vector3(106,0,82),"WorksFlats","ALMACEN"],
]
const HUTS := [Vector3(16,0,-10),Vector3(0,0,18),Vector3(14,0,-16),Vector3(16,0,10),
	Vector3(-16,0,12),Vector3(0,0,18),Vector3(16,0,14),Vector3(16,0,12)]
const KEYS := ["puerto","ventorro","llanos","junquera","canal","sauceda","salinas","encinar"]
# One clearing beside each road stop, plus Ferrera, La Vega, the pier road and Las Tejeras.
const STARTS := [
	Vector3(-4220,66,1968), Vector3(-2848,18,2312), Vector3(-1440,13,2460), Vector3(-1252,7,3400),
	Vector3(-2628,10,4096), Vector3(-1224,8,5068), Vector3(329,4,4707), Vector3(200,7,2440),
	Vector3(-4174,38,2488), Vector3(-4268,38,2520), Vector3(-3964,24,3735), Vector3(418,3,4685),
	Roads.TEJERAS+Vector3(-5,0,3),
]
const SIGNS := [
	[Roads.RESERVOIR+Vector3(-9,0,9),180,"FERRERA","AEROPUERTO"],
	[Roads.FARM+Vector3(10,0,-9),-90,"LOS LLANOS","FERRERA"],
	[Roads.TURN+Vector3(9,0,-7),-146,"< TEJERAS","SALINAS"],
	[TOWN+Vector3(10,0,11),180,"AEROPUERTO","GRANJAS >"],
	[FIELD+Vector3(12,0,12),180,"LA VEGA","PANTANO >"],
	[Roads.PRAIRIE+Vector3(-10,0,10),90,"JUNQUERA","FUENTE"],
	[Roads.STOPS[7]+Vector3(-11,0,10),0,"< FERRERA","SALINAS"],
	[Roads.POINT+Vector3(9,0,-10),0,"MUELLE >","FERRERA"],
	[Roads.LEVEE[0]+Vector3(10,0,9),-19,"DIQUE","JUNQUERA"],
	[Roads.LEVEE[2]+Vector3(11,0,-9),100,"CARRIZAL","PESCA"],
	[Roads.SOUTH_BANK[0]+Vector3(10,0,11),-12,"SAUCEDA","PESCA"],
	[Roads.EAST_BANK[0]+Vector3(-10,0,-11),-164,"ESTEROS","PESCA"],
]

var _server: bool
var _world: Node3D
var _interiors: Array[AABB] = []
var _village := Village.new()

static func hut(i: int) -> Vector3:
	return Roads.STOPS[i]+HUTS[i]

static func tap(i: int) -> Vector3:
	var side := signf(HUTS[i].x)
	return hut(i)+Vector3(8 if side==0 else side*7,0,-5)

static func depot(i: int) -> Vector3:
	return Roads.STOPS[i]+[Vector3(-12,0,0),Vector3(0,0,-12),Vector3(-12,0,12),
		Vector3(-12,0,0),Vector3(15,0,-12),Vector3(6,0,-12),Vector3(-13,0,0),Vector3(16,0,-8)][i]

func inside(p: Vector3) -> bool:
	if p.z < 1900 or p.z > 5110:
		return false
	if _village.inside(p) or Airbase.Field.in_tower(p-TOWER) or Airbase.Field.in_tents(p,TENTS):
		return true
	for room in _interiors:
		if room.has_point(p):
			return true
	var at := Roads.stop_near(p.x,p.z)
	return at.is_finite() and Sites.inside_cabin(p,hut(Roads.STOPS.find(at)))

func _room(label: String, model: String, p: Vector3, size: Vector3, yaw := 0.0) -> StaticBody3D:
	var root := Sites.structure(_world,label,p)
	root.rotation.y = yaw
	_interiors.append(AABB(p-Vector3(size.x*.5,.1,size.z*.5),size))
	if not _server:
		Sites.Art.place(root,model,Vector3.ZERO,0,1400)
	return root

func _label(root: Node3D, text: String, p: Vector3, size: float, yaw := PI) -> void:
	if _server:
		return
	var signpost := Label3D.new()
	signpost.text = text
	signpost.position = p
	signpost.rotation.y = yaw
	signpost.font_size = 84
	signpost.pixel_size = size/66
	signpost.modulate = Color("f2dfaa")
	signpost.outline_size = 5
	signpost.visibility_range_end = 220
	root.add_child(signpost)

func _bay(p: Vector3, number: int, hangar: bool, yaw := 0.0) -> void:
	var w := 14.0 if hangar else 11.0
	var d := 14.0 if hangar else 10.0
	var h := 8.64 if hangar else 5.38
	var gap := 10.0 if hangar else 4.3
	var top := 6.9 if hangar else 4.1
	var label := ("Hangar" if hangar else "FerreraMill")+str(number)
	var root := _room(label,"AircraftBay" if hangar else "RollingMill",p,Vector3(2*w,h,2*d),yaw)
	for side: int in [-1,1]:
		Sites.solid(root,Vector3(side*w,h*.5,0),Vector3(.42,h,2*d))
		Sites.solid(root,Vector3(side*(w+gap)*.5,top*.5,-d),Vector3(w-gap,top,.48))
	Sites.solid(root,Vector3(0,h*.5,d),Vector3(2*w,h,.4))
	Sites.solid(root,Vector3(0,(top+h)*.5,-d),Vector3(2*w,h-top,.4))
	Sites.solid(root,Vector3(0,h,0),Vector3(2*w,.3,2*d))
	Airbase.roof_collision(root,Vector3.ZERO,hangar)
	if not _server:
		Sites.Art.place(root,"BarrelRoof" if hangar else "Sawtooth",Vector3.ZERO,0,1400)
	_label(root,("V G A   /   " if hangar else "F E   /   ")+"%02d"%number,Vector3(0,top+.39,-d-.56),.49)

func _furniture(root: StaticBody3D, model: String, at: Vector3, yaw := 0.0) -> void:
	var size := Vector3(3.65,1.12,.85) if model=="ConcourseSeats" else Vector3(4.9,1.16,1.23)
	Sites.solid(root,at+Vector3.UP*size.y*.5,size,yaw)
	if not _server:
		Sites.Art.place(root,model,at,yaw,150)

func _block(number: int) -> void:
	var spec: Array = BLOCKS[number]
	var model: String = spec[1]
	var root := _room("FerreraBlock%d"%number,model,TOWN+spec[0],Vector3(34,4,16),PI if number<3 else 0.0)
	var top: float = {"WorksFlats":16.0,"Dispensary":7.9,"Exchange":11.0}[model]
	Sites.solid(root,Vector3(0,(top+4)*.5,0),Vector3(34,top-4,16))
	Sites.solid(root,Vector3(0,2,8),Vector3(34,4,.43))
	Sites.solid(root,Vector3(0,3.59,-9.19),Vector3(12.5,.26,2.61))
	for side: int in [-1,1]:
		Sites.solid(root,Vector3(17*side,2,0),Vector3(.4,4,16))
		Sites.solid(root,Vector3(10.5*side,2,-8),Vector3(13,4,.46))
	match model:
		"WorksFlats":
			for x in [-13,-8,11]:
				Sites.solid(root,Vector3(x,17.5,2.7),Vector3(1.2,3,1.2))
			if not _server:
				Sites.Art.place(root,"Receiver",Vector3(8,13.2,8.3),0,128)
		"Dispensary":
			for s in [-1,1]:
				Sites.solid(root,Vector3(0,9.39,s*4.375),Vector3(35.76,.4,9.25),0,0,s*atan(3./8.75))
				Sites.solid(root,Vector3(s*12.4,10.4,2.7),Vector3(1.27,3,1.27))
		"Exchange":
			for i in 3:
				Sites.solid(root,Vector3(0,11.6+i*1.23,-5.5),Vector3(14-3*i,1.53,6.4))
			Sites.solid(root,Vector3(0,9,-8.6),Vector3(7,10,1.8))
	if not _server:
		# Shade only the shop windows; keep the full central opening clear.
		if spec[2] in ["ECONOMATO","VIAJEROS","CORREOS"]:
			for x in [-14.24,-10.68,-7.12,7.12,10.68,14.24]:
				Sites.Art.place(root,"Arcade",Vector3(x,3.38,-8.19),PI,185)
		if model=="Dispensary":
			for x in [-10.68,10.68]:
				Sites.Art.place(root,"Balconette",Vector3(x,4.704,-8.112),PI,165)
	_furniture(root,"TicketDesk",Vector3(-7,0,3))
	_furniture(root,"ConcourseSeats",Vector3(12,0,-3),PI)
	_label(root,spec[2],Vector3(0,3.6,-10.53),.42)
	Sites.provisions(_world,"ferrera_%d"%number,root.to_global(Vector3(3,0,-1)))

func _cargo(p: Vector3, number: int, stacked := false) -> void:
	var root := Sites.structure(_world,"Freight%d"%number,p)
	Sites.solid(root,Vector3.UP*(2.6 if stacked else 1.3),Vector3(12.2,5.2 if stacked else 2.6,2.46))
	if not _server:
		for row in (2 if stacked else 1):
			var paint: String = ["Oxide","Baltic","Ash"][(number+row)%3]
			Sites.Art.place(root,"Freight"+paint,Vector3.UP*2.6*row,0,620)

func _foundry() -> void:
	for i in 3:
		_bay(BAYS[i],i+1,false,PI)
		_bay(BAYS[i+3],i+4,false)
		var tank := Sites.structure(_world,"FuelTank%d"%i,TOWN+Vector3(-28,0,-49-i*16))
		Sites.solid(tank,Vector3(0,6,0),Vector3(10.4,12,10.4))
		if not _server:
			Sites.Art.place(tank,"FoundryTank",Vector3.ZERO,0,1250)
	for i in 2:
		var stack := Sites.structure(_world,"Kilns%d"%i,TOWN+Vector3(-106+i*42,0,-77))
		for j in 3:
			var h: int = [31,18,39][j]
			Sites.solid(stack,Vector3((j-1)*6,h*.5,0),Vector3(4.7,h,4.7))
		Sites.solid(stack,Vector3(0,5.22,-.3),Vector3(18.62,.6,5.64))
		if not _server:
			Sites.Art.place(stack,"Kilns",Vector3.ZERO,0,1850)
	for i in BLOCKS.size():
		_block(i)
	for i in 12:
		_cargo(TOWN+Vector3(-54+16*(i%3),0,56+8*(i/3)),i,i%3==0)
	for i in 6:
		_cargo(TOWN+Vector3(-122+i*16,0,-56),i+12,i%2==0)
	for x in [21,31,41,51,118,128]:
		_world._create_fruit_tree(TOWN+Vector3(x,0,32),x%3)
	for x in [29,49,69,101,121]:
		_world._create_fruit_tree(TOWN+Vector3(x,0,-51),x%2)
	Sites.provisions(_world,"ferrera_forge",MILL+Vector3(-6,0,-2))
	Fuel.depot(_world,_server,"ferrera",MILL_DEPOT)
	Supplies.hand_pump(_world,_server,"ferrera",MILL_PUMP,"south_pump_")

func _airport() -> void:
	var root := _room("VegaTerminal","Terminal",TERMINAL,Vector3(58,7.9,24))
	for s: int in [-1,1]:
		Sites.solid(root,Vector3(s*29,5,0),Vector3(.42,10,24))
		for side: int in [-1,1]:
			Sites.solid(root,Vector3(s*17,4,12*side),Vector3(24,8,.24))
			Sites.solid(root,Vector3(s*17,8.52,12*side),Vector3(24,1.55,.24),0,s*.069)
			Sites.solid(root,Vector3(s*9,2.34,15.32*side),Vector3(.3,4.68,.3))
		Sites.solid(root,Vector3(0,6.46,s*12),Vector3(10,3.1,.46))
		Sites.solid(root,Vector3(0,4.76,s*14),Vector3(21.43,.34,4.43))
		Sites.solid(root,Vector3(s*15.5,9.24,0),Vector3(31.42,.48,31),0,s*.069)
		_label(root,"V G A   /   0 9 - 2 7",Vector3(0,6.55,s*12.34),.71,PI if s<0 else 0.0)
		_furniture(root,"ConcourseSeats",Vector3(s*14,0,-13.85))
		for x in [10,17,24]:
			_furniture(root,"ConcourseSeats",Vector3(x,0,s*4),PI if s<0 else 0)
		for x in [-14,-21]:
			_furniture(root,"TicketDesk",Vector3(x,0,s*5),0 if s>0 else PI)
			Sites.solid(root,Vector3(x,3.62,s*5),Vector3(4.22,1.14,.25))
		_label(root,"SALIDAS    /    DEPARTURES" if s>0 else "LLEGADAS    /    ARRIVALS",
			Vector3(-17.5,7.32,s*11.8),.58,PI if s>0 else 0.0)
	Airbase.Field.control(_world,_server,TOWER,false)
	Airbase.Field.vega_yard(_world,_server,FIELD,root)
	Airbase.Field.supplies(_world,_server,TENTS,false)
	if not _server:
		Airbase.Field.runway_lights(_world,Roads.RUNWAY,Roads.STRIP,Roads.AIRPAD)
	for i in HANGARS.size():
		_bay(FIELD+Vector3(HANGARS[i],0,-52),i+1,true,PI)
	for i in 8:
		_cargo(FIELD+Vector3(119+18*(i%4),0,36+20*(i/4)),i+18,i%3==1)
	Sites.cabin(_world,_server,"FlightCrew",BARRACKS)
	_interiors.append(AABB(BARRACKS-Vector3(5,.1,4),Vector3(10,3.5,8)))
	Sites.provisions(_world,"vega_crew",BARRACKS+Vector3(2,0,-1))
	Sites.provisions(_world,"vega_terminal",TERMINAL+Vector3(-8,0,-3))
	Fuel.depot(_world,_server,"vega",FIELD_DEPOT)
	Supplies.hand_pump(_world,_server,"terminal",FIELD_PUMP,"south_pump_")

func install(world: Node3D, server: bool) -> void:
	_server = server
	_world = world
	_foundry()
	_airport()
	_village.install(world,server)
	for center: Vector3 in [TOWN,FIELD]:
		var row := Sites.structure(world,"FerreraLights" if center==TOWN else "TerminalLights",center)
		for i in range(-5,6):
			if i==0:
				continue
			var side := 1 if i%2 else -1
			var base := Vector3(i*26,0,side*7)
			Sites.solid(row,base+Vector3.UP*3.42,Vector3(.36,6.84,.36))
			if not server:
				Sites.Art.place(row,"StreetLantern",base,PI if side<0 else 0.0,410)
	for i in Roads.STOPS.size():
		var key: String = KEYS[i]
		Sites.cabin(world,server,"Roadhouse_"+key,hut(i))
		Sites.provisions(world,"south_"+key,hut(i)+Vector3(2,0,-1))
		Supplies.hand_pump(world,server,key,tap(i),"south_pump_")
		Fuel.depot(world,server,"south_"+key,depot(i))
		for j in 2:
			var tree := hut(i)+Vector3((j*2-1)*7,0,5)
			if Roads.distance_to_road(tree)>7:
				tree.y = world._get_ground_height(tree)
				world._create_fruit_tree(tree,j,true)
	for spec in SIGNS:
		Signs._install_marker(world,server,"SouthernSign",spec[0],spec[1],[[spec[2],1.68],[spec[3],1.30]])
	for i in Roads.FISHING.size():
		var dir: Vector3 = Roads.INTO_WATER[i]
		var bank := Roads.bank(i)
		var tackle := bank+dir.cross(Vector3.UP)*3-dir*3
		tackle.y = world._get_ground_height(tackle)
		Supplies._rod(world,"marsh_%d"%i,tackle)
		if not server:
			var pool := bank+dir*9
			pool.y = world.get_river_surface_y_at(pool)
			world._create_fish_school(pool,Vector2(10,5),rad_to_deg(atan2(dir.x,dir.z)))
	for site: Vector3 in [FIELD,TOWN]:
		var pad := Roads.landing_for(site)
		var key := "VegaPad" if site == FIELD else "FerreraPad"
		world.fuel_sites[key] = pad
		if not server:
			Camp.add_helipad(world,key,pad,0)
