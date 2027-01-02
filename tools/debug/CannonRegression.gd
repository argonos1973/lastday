extends SceneTree
## Dedicated range: first contact, same trigger and projectile on both mounts.
const Fixture = preload("res://scripts/RowboatRegression.gd")
const Truck = preload("res://scripts/Humvee.gd")
const Air = preload("res://scripts/Apache.gd")
const Damage = preload("res://scripts/WarDamage.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
const Sites = preload("res://scripts/FrontierSites.gd")
const STEP := 1.0/60
var failures := 0
var world: Fixture.TestWorld

class RangeWorld extends Fixture.TestWorld:
	# Skip the ten axe strokes, not the final 1.5 s of the falling animation.
	func _await_actor_action(actor, duration: float) -> bool:
		if duration == 10.0:
			return true
		return await super(actor, duration)

class Woodcutter extends Node3D:
	signal notice(message: String)
	var axe: Item = Item.create("Hacha","tool_axe",1.2)
	func get_held_item() -> Item:
		return axe

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ",label)
	failures += int(not ok)

func run() -> void:
	world = RangeWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = Fixture.TestNetwork.new()
	world.net.is_connected = false
	world.net.is_dedicated_server = true
	world.add_child(world.net)
	world.player = Node3D.new()
	world.add_child(world.player)
	world.war_damage = Damage.new()
	world.add_child(world.war_damage)
	world._create_invisible_collision_box("Ground", Vector3(0,-1,-120),Vector3(460,1,540))
	world._spawn_helicopter("apache_1",Vector3(0,0,32),0)
	world._spawn_helicopter("rescue_helicopter",Vector3(-80,0,32),0)
	world._register_vehicle(Truck.new(),world.ground_vehicles,"humvee_1",Vector3(48,0,32),0)
	for craft in world.helicopters.values()+world.ground_vehicles.values():
		craft.set_physics_process(false)
	await physics_frame
	var apache: Air = world.helicopters.apache_1
	var humvee: Truck = world.ground_vehicles.humvee_1
	var transport := _fly(world.rescue_helicopter)
	var attack := _fly(apache)
	check(attack > transport*1.3 and apache.crew.size()==1 and world.rescue_helicopter.crew.size()==4,
		"Measured level flight Apache=%.1f vs ET-071=%.1f m/s; two vs five seats" % [attack,transport])
	await _range(apache)
	await _range(humvee)
	await _orchard()
	check(world.war_damage._canvas == null and world.find_children("*","VisualInstance3D",true,false).is_empty()
		and world.find_children("*","AudioStreamPlayer3D",true,false).is_empty(),"No presentation objects on the authority")
	await _active_trunk(humvee)
	world.free()
	await process_frame
	print("CANNON_ERRORS=",failures)
	quit(int(failures>0))

func _fly(heli) -> float:
	var start: Transform3D = heli.transform
	world.player.position = heli.to_global(heli._exit_spots[0])
	check(heli.try_board(1),"Board "+heli.boat_id)
	heli.accept_input(1,Vector4(0,0,0,1))
	for i in 240:
		heli.simulate(STEP)
	heli.accept_input(1,Vector4(1,0,0,0))
	for i in 320:
		heli.simulate(STEP)
	var speed: float = -heli.velocity.z
	check(not heli.landed and heli.health==600 and is_zero_approx(heli.velocity.y),"Undamaged level flight")
	heli._return_to_parking()
	check(heli.landed and heli.occupant==0 and heli.position.distance_to(start.origin)<.05,"Recovered at departure")
	return speed

func _tap(gun, angles: Vector2) -> Dictionary:
	var before: int = gun.ammo
	check(gun.accept_gunner(1,angles,true) and gun.accept_gunner(1,Vector2(.9,0),false),"Both edges in one tick")
	gun.simulate(STEP)
	var shot := world.get_node_or_null("ApacheRound")
	var result := {}
	if shot != null:
		shot.impact.connect(func(body,point,distance,_normal):
			result.merge({"body":body,"point":point,"distance":distance}))
		await physics_frame
		check(result.is_empty() and not shot.is_queued_for_deletion(),"Non-instant physical travel")
		for tick in 40:
			if not result.is_empty():
				break
			await physics_frame
	for tick in 12:
		gun.simulate(STEP)
	check(not result.is_empty() and before-gun.ammo==1,"One projectile, one impact ("+str(result)+")")
	await physics_frame
	return result

func _range(gun) -> void:
	var p: Vector3 = gun.position
	var tree := Vector3(p.x,0,p.z-75)
	var rear := tree+Vector3.FORWARD*52
	world._register_batched_tree(Trees.FOREST,Transform3D(Basis.IDENTITY,tree),true)
	world._register_batched_tree(Trees.BIRCH,Transform3D(Basis.IDENTITY,rear),true)
	var id := "fell_tree_%d"%world._tree_slot_id(tree)
	var wall := Sites.structure(world,"TimberWall"+gun.boat_id,tree+Vector3.FORWARD*36)
	Sites.solid(wall,Vector3.UP*4,Vector3(22,8,.5))
	wall.set_meta(&"war_surface",Damage.Kind.TIMBER)
	var damage: Damage = world.war_damage
	var name_: String = gun.boat_id+"_shed"
	damage.register(name_,wall,84,func(_live): wall.collision_layer=0)
	world.player.position = gun.to_global(gun._exit_spots[0])
	check(gun.try_board(1),"Operator on board "+gun.boat_id)
	if gun.road_vehicle:
		check(not gun.accept_gunner(1,Vector2.ZERO,true) and gun.try_station(1) and gun.gunner_id()==1
			and not gun.occupant and gun.rider_save_state(1).seat==Truck.GUNNER,"Parked driver mans the gun")
	else:
		for tick in 150:
			gun.simulate(STEP)
		gun.landed = false
		gun.position.y = 6.6
	await physics_frame
	var logs := world._dropped_items.size()
	var cutter := Woodcutter.new()
	world.add_child(cutter)
	cutter.position = tree+Vector3.RIGHT*2
	var action = world._create_world_action(id,"fell_tree","Arbol",tree,Vector3.ONE,Color.WHITE,false,false)
	if not gun.road_vehicle:
		var trunk := Node3D.new()
		trunk.name = "StandingTrunk"
		world.add_child(trunk)
		trunk.transform = Transform3D(Basis(Vector3.UP,.78).scaled(Vector3.ONE*1.3),tree)
		var original := trunk.transform
		action.set_meta("visual_name",trunk.name)
		var axe := cutter.axe
		world._execute_world_action(action,cutter)
		cutter.axe = null
		await create_timer(1.6).timeout
		check(trunk.transform.is_equal_approx(original) and not action.depleted and world._dropped_items.size()==logs,
			"Changing hands during the fall restores the standing trunk without creating logs")
		cutter.axe = axe
	world._execute_world_action(action,cutter)
	var first := await _tap(gun,Vector2.ZERO)
	await create_timer(1.55).timeout
	check(cutter.axe.durability==100 and world._dropped_items.size()==logs+2,
		"A round during chopping wins once: %d logs, axe %s"%[world._dropped_items.size()-logs,cutter.axe.durability])
	cutter.free()
	check(first.get("body")==world and world.is_action_depleted(id) and world._tree_regrow.has(id)
		and world._felled_tree_positions.has(world._tree_mm_slot_key(tree))
		and world._dropped_items.size()==logs+2 and damage.marks.is_empty(),"Crown falls outside the streaming radius; two logs")
	await _tap(gun,Vector2.ZERO)
	check(damage.marks.size()==1 and damage.marks[0][3]==Damage.Kind.TIMBER and not damage.is_ruined(name_)
		and not world.is_action_depleted("fell_tree_%d"%world._tree_slot_id(rear)),"Marked wall stops the next shot before the rear tree")
	var data: Dictionary = JSON.parse_string(JSON.stringify(SaveGameHooks.collect_world_data(world)))
	damage.free()
	damage = Damage.new()
	world.war_damage = damage
	world.add_child(damage)
	damage.register(name_,wall,84,func(_live): wall.collision_layer=0)
	SaveGameHooks.restore_saved_structures(world,data)
	check(damage.marks.size()==1 and data.tree_regrow.has(id) and id in data.legit_cut_trees,
		"Dedicated reload keeps the tree, impact and partial wear")
	await _tap(gun,Vector2.ZERO)
	check(damage.is_ruined(name_) and wall.collision_layer==0 and damage.marks.is_empty(),
		"Remaining hit collapses the wall without floating scars")
	await _masonry(gun)
	await _burst(gun)
	check(world.TreeRegrowth.finish(world,id) and not world._felled_tree_positions.has(world._tree_mm_slot_key(tree)),
		"Normal regrowth after a cannon hit")
	if gun.road_vehicle:
		check(gun.try_station(1) and gun.occupant==1 and not gun.gunner_id() and gun.try_exit(1),"Return to wheel and dismount")
	else:
		gun._return_to_parking()

func _burst(gun) -> void:
	# Half a second of held fire at the network input rate, dropping one update.
	var before: int = gun.ammo
	for tick in 30:
		if tick % 4 == 0 and tick != 8:
			gun.accept_gunner(1,Vector2(.86,.09),true)
		gun.simulate(STEP)
		await physics_frame
	check(before-gun.ammo==4,gun.boat_id+": held fire keeps its cadence")
	gun.accept_gunner(1,Vector2.ZERO,false)
	for tick in 48:
		gun.simulate(STEP)
		await physics_frame
	check(before-gun.ammo==4,gun.boat_id+": burst ends on release")

func _masonry(gun) -> void:
	# An oblique shot into a real bay, without bypassing the vehicle trigger,
	# flight or first-contact test. Keep the other range's line of fire clear.
	var h: Array = world._HOUSE_SHELL_LAYOUT[1 if gun.road_vehicle else 0]
	var origin := Vector3(gun.position.x+35,0,gun.position.z-32)
	world._create_house(origin,h[0],h[1],h[4],h[5],h[6],true)
	var at := origin + Vector3(-h[4]*.5,1.5,-.45)
	var id: String = h[1]+"_breach"
	var damage: Damage = world.war_damage
	await physics_frame
	for n in 3:
		var hit := await _tap(gun,gun._bearing(gun.to_local(at)))
		check(hit.get("body")==world.get_node(h[0]+" Left S0")
			and damage.is_ruined(id)==(n==2),"%s chips the correct bay, round %d" % [gun.boat_id,n+1])
	var query := PhysicsRayQueryParameters3D.create(at+Vector3.LEFT,at+Vector3.RIGHT,5)
	check(world.get_world_3d().direct_space_state.intersect_ray(query).is_empty()
		and damage.marks.is_empty() and not world.get_node(h[0]+" Door").is_open,
		"Clear shot through breach, no floating scar, door still closed")
	if gun.road_vehicle:
		# The next rounds actually pass through the hole and strike another
		# surface. A fixed sight line must not count as a second assault.
		for n in 5:
			var hit := await _tap(gun,gun._bearing(gun.to_local(at)))
			check(hit.has("point") and hit.point.x>at.x+1,"Round clears the broken wall")
			if damage.is_ruined(h[1]):
				break
		check(not damage.is_ruined(h[1]) and damage.is_ruined(id),
			"A burst through the same opening cannot demolish the house")
		var parked: Transform3D = gun.transform
		gun.position = origin+Vector3(-2.9,0,-30)
		gun.rotation.y = PI
		var rear := origin+Vector3(-2.9,1.5,-h[5]*.5)
		for n in 3:
			await _tap(gun,gun._bearing(gun.to_local(rear)))
			check(damage.is_ruined(h[1])==(n==2),"Attack the rear support from outside, round %d"%(n+1))
		gun.transform = parked

func _active_trunk(gun: Truck) -> void:
	# On a playable host, a nearby axe target has its own mesh and collider.
	world.net.is_dedicated_server = false
	var tree := gun.position + Vector3.FORWARD*22
	var id := "fell_tree_%d"%world._tree_slot_id(tree)
	world._register_batched_tree(Trees.BIRCH,Transform3D(Basis.IDENTITY,tree),true)
	world._activate_tree(world._tree_entry_for_action(id))
	world.player.position = gun.to_global(gun._exit_spots[0])
	check(world.world_actions_by_id.has(id) and gun.try_board(1) and gun.try_station(1),"Gunner next to an active birch")
	await physics_frame
	var logs := world._dropped_items.size()
	var marks: int = world.war_damage.marks.size()
	await _tap(gun,gun._bearing(gun.to_local(tree+Vector3.UP*.9)))
	check(world.is_action_depleted(id) and world._dropped_items.size()==logs+2 and world.war_damage.marks.size()==marks,
		"A low trunk hit fells an active birch without leaving a floating scar")

func _orchard() -> void:
	var p := world.SouthRoutes.PRAIRIE
	world.south_terrain = load(world.SouthTerrain.FILE)
	world._create_invisible_collision_box("Orchard",p+Vector3.DOWN,Vector3(40,1,200))
	world._create_fruit_tree(p,1,true)
	var slot := world._tree_slot_id(p)
	var cut := "fell_tree_%d"%slot
	var pick := "pick_fruit_%d"%slot
	var action: WorldAction = world.world_actions_by_id[pick]
	var proxy := Node3D.new()
	world.add_child(proxy)
	world.server_proxies[2] = proxy
	proxy.position = p+Vector3.RIGHT*2
	check(not world._claim_world_pickup(cut,2) and not world._net_world_action_completed(cut,[],"tree_remains",p,2),
		"A remote axe action cannot impersonate a cannon hit on a fruit tree")
	world.server_proxies.erase(2)
	proxy.free()
	world._spawn_helicopter("apache_2",p+Vector3.BACK*66,0)
	var heli: Air = world.helicopters.apache_2
	heli.set_physics_process(false)
	world.player.position = heli.to_global(heli._exit_spots[0])
	check(heli.try_board(1),"Pilot at the orchard")
	await physics_frame
	for i in 150:
		heli.simulate(STEP)
	heli.landed = false
	heli.position.y = p.y+6
	var logs := world._dropped_items.size()
	await _tap(heli,Vector2(0,-.074))
	check(world.is_action_depleted(cut) and action.depleted and action.collision_layer==0
		and world._dropped_items.size()==logs+2 and not world._harvest_fruit(pick)
		and not world._claim_world_pickup(pick,1),"A pruned fig falls; no harvesting the stump")
	check(world.TreeRegrowth.finish(world,cut) and not action.depleted and action.collision_layer==1
		and action.is_in_group("interactable") and world._harvest_fruit(pick) and not world._harvest_fruit(pick),
		"The same fruit tree becomes solid again and bears a single crop")
	heli._return_to_parking()
