extends SceneTree
class World extends "res://scripts/Main.gd":
 func _ready():set_process(false);set_physics_process(false)
 func _exit_tree():pass
 func _save_world_change_silent():pass
var failures:=0
func check(ok:bool,label:String):
 if not ok:failures+=1;push_error(label)
func _initialize():call_deferred("run")
func run():
 var world:=World.new();root.add_child(world);current_scene=world
 world.net=root.get_node("NetworkManager")
 world.net.is_dedicated_server=true
 world.net.is_host=true
 world.river_segments_data=world._default_river_segments()
 var district:=await preload("res://scripts/CityExpansion.gd").create(world,true)
 world._spawn_parked_vehicles()
 check(district.buildings.size()==preload("res://scripts/CityBlock.gd").BUILDINGS.size(),"all resident houses")
 var ids:Dictionary={}
 for i in range(district.buildings.size()):
  var b:Node3D=district.buildings[i]
  check(not ids.has(b.name),"unique persistent building id")
  ids[b.name]=true
  check(world.get_river_depth_at(b.global_position)<=0,"building on dry land")
  check(world.CityExpansion.inside_building(b.global_position+Vector3(0,1,0)),"indoor protection")
  check(world.CityExpansion.near_building(b.global_position,4),"vegetation exclusion")
  check(b.has_node(str(b.name)+"_door"),"persistent door")
 check(str(district.buildings[0].name)=="city_01","original id retained")
 check(district.buildings[0].position==Vector3(-16,0,-17),"original location retained")
 for pos in [Vector3(73,0,720),Vector3(41,0,776),Vector3(9,0,810)]:
  check(world.CityExpansion.on_road(pos),"secondary road query")
  check(world.get_river_depth_at(pos)<=0,"new street is dry")
 await physics_frame
 await physics_frame
 for bay in world.CityStreetscape.PARKING:
  var car=world.vessel_by_id(bay[0])
  check(car!=null and car.bot_operable() and car.road_vehicle,"drivable district vehicle "+bay[0])
  if car==null: continue
  var ray:=PhysicsRayQueryParameters3D.create(car.to_global(Vector3(-2.2,.65,0)),car.to_global(Vector3(2.2,.65,0)),5)
  var impact:=world.get_world_3d().direct_space_state.intersect_ray(ray)
  check(not impact.is_empty() and impact.collider==car,"parked car protects a crouched torso (no floating collision)")
  var car_pos:Vector3=car.position-world.CityStreetscape.ORIGIN
  var nearest_lane:=minf(absf(car_pos.x),absf(car_pos.x-64))
  check(nearest_lane-car._half_size.y*car.UNIT>6.0,"parked car leaves pavement clear")
  car.position.z+=10
  await physics_frame
  check(world.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(),"no invisible wreck after departure")
 check(world.find_children("*","VisualInstance3D",true,false).is_empty(),"dedicated city has no visual nodes")
 check(not ResourceLoader.has_cached(district.asset_path(0)) and not ResourceLoader.has_cached("res://assets/models/environment/city/clock_tower.glb"),"no building or tower GLB on server")
 check(world.has_node("CityClockTower/ArchivoFittings/Shelf6"),"archive fittings included in dedicated physics bake")
 check(world.has_node("DistrictPavementCollision"),"server pavement collider")
 var pavement: CollisionShape3D=world.get_node("DistrictPavementCollision").get_child(0)
 var bounds := AABB()
 for v in pavement.shape.get_faces(): bounds=bounds.expand(v)
 check(absf(bounds.size.y-.12)<.01,"pavement collision is 12 cm high")
 for i in range(preload("res://scripts/CityStreetscape.gd").STREET_LAMP_OFFSETS.size()):
  check(world.has_node("CityStreetLamp_%02dCollision" % i),"server street lamp collider %d" % i)
 check(world.has_node("CityBusStopCollision"),"server bus stop collider")
 for i in range(4):
  check(world.has_node("CityPlazaBench_%dCollision" % i),"server plaza bench collider %d" % i)
 for i in range(2):
  check(world.has_node("CityTrafficSignal_%dCollision" % i),"server traffic signal collider %d" % i)
 for i in range(6):
  check(world.has_node("CityAbandonedProp_%02dCollision" % i),"server urban prop collider %d" % i)
 check(world.has_node("DistrictPlaza"),"Blender plaza loaded")
 check(world.has_node("DistrictFountainCollision"),"server fountain collider")
 check(not world.has_node("DistrictFountain"),"fountain mesh is client-only")
 check(not world.has_node("DistrictFountainWater"),"fountain water is client-only")
 var basin:CollisionShape3D=world.get_node("DistrictFountainCollision").get_child(0)
 check(basin.shape.size.x>=3.0,"fountain basin collider is enlarged")
 var drink=world.world_actions_by_id.get("district_fountain_drink")
 check(drink!=null and drink.action_type=="drink_water","fountain drink action registered")
 check(drink!=null and drink.get_meta("drink_source")=="de la fuente","fountain drink source label")
 world._create_invisible_collision_box("TestGround",Vector3(0,-.1,700),Vector3(300,.2,300))
 var walker:=CharacterBody3D.new();var cs:=CollisionShape3D.new();var capsule:=CapsuleShape3D.new()
 capsule.radius=.35;capsule.height=1.75;cs.shape=capsule;cs.position.y=.9;walker.add_child(cs);walker.floor_snap_length=.4
 world.add_child(walker);walker.position=Vector3(1,.03,660)
 for frame in range(180):
  await physics_frame
  walker.velocity=Vector3(3,-2,0);walker.move_and_slide()
 check(walker.position.x>8.5,"capsule crosses raised pavement onto road")
 walker.free()
 print("CITY_LEVEL_ONE failures=",failures," houses=",district.buildings.size()," nodes=",get_node_count())
 world.free()
 quit(1 if failures else 0)
