extends "res://tools/debug/NorthValleyRegression.gd"
## Full-map passages, including the real sea bed, moorings and dry walk
## from each landfall. No player saves, bot services or network listener.
const Sailing = preload("res://scripts/bot_ai/BotBoatTravel.gd")
const Supplies = EastCoast.Supplies
const Wind = preload("res://scripts/SeaWind.gd")

func run() -> void:
	var world := await generate_world()
	check_presentation(world,"archipelago")
	for boat in world.east_boats.values():
		boat.set_physics_process(false)
	var pilot := Sailing.new()
	Wind.test_reading = Vector2(7.7,235)
	Wind.steady = true
	for i in Supplies.OUTER.size():
		var key: String = Supplies.KEYS[i]
		var hut := Supplies.hut(i)
		var island := EastCoast.INNER.size()+i+1
		var pad := Supplies.pad(i)
		check(Sailing.Navigation.island_at(hut)==island and Sailing.Navigation.island_at(pad)==island
			and world._is_player_in_house(hut+Vector3.UP) and world.get_sea_walk_depth_at(hut)==0,
			key+" lodge and landing pad belong to the same dry island")
		check(world.has_node("IslandLodge_"+key+"/CotRight") and world.has_node("IslandLodge_"+key+"/CotLeft"),
			key+" has both sleeping places")
		for suffix in ["ration","bottle","matches","log_0","log_1","log_2"]:
			var id: String = "coast_"+key+"_"+suffix
			var action = world.world_actions_by_id.get(id)
			check(is_instance_valid(action) and Sailing.Navigation.island_at(action.position)==island,id)
		for id in ["east","eastsail","eastlarge"]:
			var boat = world.east_boats[id]
			var landing := pilot._landing(boat,hut,island)
			var label: String = key+" "+id
			check(not landing.is_empty(),label+" has a landing")
			if landing.is_empty():
				continue
			var shore: Vector3 = landing.shore
			check(world.get_sea_walk_depth_at(shore)<=.05 and Sailing.Navigation.island_at(shore)==island,
				label+" dry exit at "+str(shore))
			var approach: Vector3 = landing.approach
			var fairway := Vector3(552,EastCoast.MOORING.y,700)
			for returning in [false,true]:
				var start := approach if returning else fairway
				var end := fairway if returning else approach
				var requirements: Vector2 = boat.nav_requirements()
				var path := pilot.navigation.sea_path(start,end,requirements.x,requirements.y)
				check(not path.is_empty(),label+" maritime connection")
				path.push_front(start)
				path.append(end)
				if returning:
					path.push_front(landing.boat)
				else:
					path.append(landing.boat)
				_sweep(boat,path,label+(" back" if returning else " out"))
			if id=="east" and not "--sea-only" in OS.get_cmdline_user_args():
				await _check_bot_travel(world,shore,hut,key+"_hut",1600)
				await _check_bot_travel(world,hut,shore,key+"_shore",1600)
				await _check_bot_travel(world,pad,hut,key+"_pad",900)
	Wind.steady = false
	Wind.test_reading = Vector2(-1,0)
	print("ARCHIPELAGO failures=",failures)
	quit(int(failures>0))

func _sweep(boat, path: Array, label: String) -> void:
	var samples := 0
	for i in range(1,path.size()):
		var a: Vector3 = path[i-1]
		var b: Vector3 = path[i]
		var n := ceili(a.distance_to(b)/1.5)
		if not n:
			continue
		var yaw := atan2(b.x-a.x,b.z-a.z)
		for j in n+1:
			var p := a.lerp(b,float(j)/n)
			samples += 1
			if not boat.contains_hull_at(p,yaw):
				check(false,"%s obstruction at %s bed=%s contacts=%s course=%s"%
					[label,p,boat.world.get_sea_depth_at(p),boat._hull_contacts_at(p,yaw,.045),path])
				return
	print("PASS ",label," samples=",samples)
