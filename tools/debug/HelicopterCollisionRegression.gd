extends SceneTree
## Fly the same routes into GLB walls, real terrain and streamed crowns in
## both modes. A shape query alone would miss errors in flight integration.
const Fixtures = preload("res://scripts/RowboatRegression.gd")
const H = preload("res://scripts/RescueHelicopter.gd")
const City = preload("res://scripts/CityExpansion.gd")
const Tower = preload("res://scripts/CityClockTower.gd")
const Mountain = preload("res://scripts/HighMountainZone.gd")
const Coast = preload("res://scripts/EastCoast.gd")
const Valley = preload("res://scripts/SouthValley.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
const FORWARD := Vector4(1,0,0,0)
const DOWN := Vector4(0,0,0,-1)
var errors := 0
var completed := 0
var events := 0
var heli: H

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label, " at ", heli.position, " hits=", events)
	errors += int(not ok)

func fly(start: Vector3, velocity: Vector3, controls: Vector4, ticks := 28) -> void:
	# Each obstacle is an independent collision with an intact test vehicle.
	heli._set_health(H.MAX_HEALTH,false)
	heli.global_transform = Transform3D(Basis.IDENTITY,start)
	heli.velocity = velocity
	heli.landed = false
	heli.occupant = 1
	heli.rpm = 1.0
	heli._controls = controls
	heli._yaw_rate = 0.0
	heli._impact_wait = 0.0
	events = 0
	for tick in ticks:
		heli.simulate(1.0/30.0)

func _run() -> void:
	for server in [true, false]:
		await _route(server)
	if completed != 2:
		errors += 1
	print("HELICOPTER_COLLISION_ERRORS=", errors)
	quit(1 if errors else 0)

func _route(server: bool) -> void:
	print("dedicated=", server)
	var world := Fixtures.TestWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = Fixtures.TestNetwork.new()
	world.add_child(world.net)
	world.net.is_connected = false
	world.net.is_dedicated_server = server
	Valley.build_relief(world)
	Coast.append_forest(world,[[],[]],[])
	Mountain._build_mountain_rock_outcrops(world,world,server)
	var peak := Vector3.DOWN * 100
	for body in world.get_children():
		if body.name.begins_with("MountainRockCollision_"):
			for point: Vector3 in body.get_child(0).shape.get_faces():
				if point.y > peak.y and point.x >= -470 and point.z >= -470:
					peak = point
	var block := City.BLOCK.new()
	block.position = City.CENTER
	world.add_child(block)
	block.set_process(false)
	var highrise := block.load_building(City.BLOCK.BUILDINGS.size()-1)
	var tower := Tower.new()
	tower.position = Tower.WORLD_POSITION
	world.add_child(tower)
	world._create_invisible_collision_box("Roof",Vector3(-70,6,0),Vector3(20,.5,20),4)
	world._create_invisible_collision_box("Pole",Vector3(-113,8,2.4),Vector3(.35,20,.35))
	var slope := Vector3(-2460,139,-1200)
	world._create_invisible_collision_box("Slope",slope,Vector3(40,1,64)).rotation.x = .10
	var tree := Vector3(150,0,90)
	var transform := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*1.5),tree)
	world._register_tree_in_grid({"pos":tree,"id":342,"variant_idx":0,"mm_transform":transform})
	Trees.register_extra(world,Vector3(90,36,-20),0,1.1)
	var pine := Vector3(-2540,150,-1200)
	Trees.register_extra(world,pine,Trees.WIND_PINE,10.0)
	heli = H.new()
	heli.position = Vector3(820,4.22,690)
	world.add_child(heli)
	heli.set_physics_process(false)
	heli.set_process(false)
	heli.impacted.connect(func(_value): events += 1)
	await physics_frame
	await physics_frame
	var top := Vector3.UP*10
	var fast := Vector3.FORWARD*H.MAX_SPEED
	fly(Coast.Military.HELIPAD+Vector3.UP*.02,Vector3.UP*8.5,Vector4(0,0,0,1),90)
	check(events == 0 and heli.position.y > 28, "clear take-off at the island helipad")
	fly(highrise.global_position+top+Vector3.BACK*29,fast,FORWARD,60)
	check(events == 1 and heli.position.z > highrise.global_position.z+9 and heli.velocity.length() < 1.0, "upper storey stops the rotor")
	check(heli.health < H.MAX_HEALTH*.5, "A frontal strike at cruise speed damages the airframe")
	fly(tower.position+Vector3(0,20,24),fast,FORWARD)
	check(events == 1 and heli.position.z > tower.position.z+6, "clock tower")
	# Approach the real eastern spur from its clear southern apron.
	fly(Vector3(430,9,989),fast,FORWARD,45)
	check(events > 0 and heli.position.z > 949 and heli.position.z < 985, "ridge side at full speed")
	fly(peak+Vector3.UP*3.1,Vector3.DOWN*5.2,DOWN)
	check(peak.y > 8 and events > 0 and heli.position.y > peak.y-.2, "granite outcrop in flight area")
	fly(Vector3(-120,8,0),Vector3.ZERO,Vector4(0,1,0,0),52)
	check(events == 1 and heli.rotation.y > .9 and heli.rotation.y < 1.24, "tail cannot rotate through a pole")
	fly(tree+Vector3(0,12,23),fast,FORWARD)
	check(events == 1 and heli.position.z > tree.z+4, "scaled crown well above trunk")
	fly(tree+Vector3.UP*23,Vector3.DOWN*5.2,DOWN,60)
	check(events > 0 and not heli.landed and heli.position.y > 18.4, "no landing in the canopy")
	world._remove_felled_tree_collision(tree)
	fly(tree+Vector3(0,12,23),fast,FORWARD)
	check(events == 0 and heli.position.z < tree.z, "cut tree no longer blocks flight")
	world._restore_felled_tree_collision(tree)
	fly(tree+Vector3(0,12,23),fast,FORWARD)
	check(events == 1 and heli.position.z > tree.z+4, "regrown crown")
	fly(tree+Vector3(0,21,23),fast,FORWARD)
	check(events == 0 and heli.position.z < tree.z, "clear passage over canopy")
	fly(Vector3(90,41,3),fast,FORWARD)
	check(events == 1 and heli.position.z > -16, "alpine trees outside chopping index")
	fly(slope+Vector3(0,2,14),fast,FORWARD)
	check(heli.position.z > slope.z-10 and heli.health == H.MAX_HEALTH,
		"A skid grazing a 10% grade is not a 32 m/s head-on collision")
	fly(pine+Vector3(0,9.85,19),fast,FORWARD)
	check(events > 0 and heli.health < H.MAX_HEALTH and heli.health > H.MAX_HEALTH*.5,
		"A swept contact with the flexible treetop is not a concrete wall")
	fly(pine+Vector3(0,10.25,19),fast,FORWARD)
	check(events == 0 and heli.position.z < pine.z and heli.health == H.MAX_HEALTH,
		"Passing above the actual tip leaves the hull intact")
	fly(pine+Vector3.UP*29,Vector3.UP*8,Vector4(0,0,0,1),540)
	check(heli.position.y > 290 and heli.position.y <= H.ALTITUDE_LIMIT and heli.health == H.MAX_HEALTH,
		"Climb across the former ceiling and clear the 272 m northern canopy")
	fly(Vector3(-70,10,0),Vector3.DOWN*5.2,DOWN)
	check(events == 0 and heli.landed and heli.health==H.MAX_HEALTH and absf(heli.position.y - 6.52)<.06, "roof layer catches skids without damage")
	for x in [-4200.0, 490.0, 501.0, 803.0, 2200.0, 5720.0]:
		var south := Vector3(x,60,GameConst.SOUTH_FAR-16)
		check(heli._bounded(south) == south and heli._bounded(south + Vector3.BACK*30) == south,
			"flight to southern margin across land, beach and sea at x=%d" % x)
		for z in [1164,1194,1261,2456,3904]:
			var p := Vector3(x,120,z)
			check(heli._bounded(p,p-Vector3.BACK) == p,"No displacement over the southern links at "+str(p))
	check(heli._water_level(Vector3(803,60,1010)) == .265, "water beneath southern flight path")
	check(heli._bounded(Vector3(375,60,1140)) == Vector3(375,60,1140), "inland expansion remains accessible")
	for p in [Vector3(-575,80,-105), Vector3(260,80,-555), Vector3(-464,80,1210)]:
		check(heli._bounded(p) == p, "flight over the mountain rim %s" % p)
	for x in [367,369,384,485,520,820,2200]:
		var point := Vector3(x,140,-1250)
		check(heli._bounded(point,point-Vector3.RIGHT) == point, "no flight snap at northern seam x=%d" % x)
		check(heli._bounded(Vector3(x,140,GameConst.NORTH_FAR-20)).z == Coast.BOUNDS.position.y+16.0,
			"flight stops at the shared northern perimeter x=%d" % x)
	var corner := Vector3(GameConst.NORTH_WEST+16,110,GameConst.NORTH_FAR+16)
	var outside := corner+Vector3(-1,0,-1)
	check(heli._bounded(outside,corner) == corner and heli._bounded(corner+Vector3(0,0,1100))==corner+Vector3(0,0,1100),
		"The northwest corner is closed only at the outer ridge")
	fly(Vector3(270,9,1050),fast,FORWARD,64)
	check(events > 0 and heli.position.z > 986 and heli.position.z < 1040, "southern valley ridge")
	world._scene_quitting = true
	world.free()
	completed += 1
	await process_frame
