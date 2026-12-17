extends RefCounted
const StructurePhysics = preload("res://scripts/StructurePhysics.gd")
const Tower = preload("res://scripts/CityClockTower.gd")
const ORIGIN := Vector3(9,0,680)
const CAR_POSITIONS := [Vector3(-7.5,0,-30),Vector3(7.5,0,35),Vector3(56.5,0,-30),Vector3(71.5,0,35),Vector3(-7.5,0,66),Vector3(7.5,0,125),Vector3(56.5,0,66),Vector3(71.5,0,125)]
const APOCALYPSE_KIT := "res://assets/external/quaternius_zombie_apocalypse/Environment/glTF/"
const STREET_LAMP_MODEL := "res://assets/models/environment/city/props/street_lamp_01.glb"
const BUS_STOP_MODEL := "res://assets/models/environment/city/props/bus_stop.glb"
const CITY_BENCH_MODEL := "res://assets/models/environment/city/props/city_bench.glb"
# Keep lamps on the broad transverse sidewalks, away from the parked cars and
# the narrow house entrances. Each instance shares the imported GLB resources.
const STREET_LAMP_OFFSETS := [
 Vector3(-30,0,-5), Vector3(28,0,5), Vector3(38,0,-5), Vector3(90,0,5),
 Vector3(-30,0,101), Vector3(28,0,91), Vector3(38,0,101), Vector3(90,0,91)
]

# Pavement modules sit 4..6 m off each street centre; a 6.2 half-band also
# covers the asphalt so verge dressing can simply skip the whole corridor.
static func on_pavement(pos: Vector3, margin: float = 0.0) -> bool:
 var local := pos - ORIGIN
 for x in [-40.0, 0.0, 64.0, 104.0]:
  if absf(local.x - x) < 6.2 + margin and local.z > -46.0 - margin and local.z < 142.0 + margin:
   return true
 for z in [-40.0, 0.0, 96.0, 136.0]:
  if absf(local.z - z) < 6.2 + margin and local.x > -46.0 - margin and local.x < 110.0 + margin:
   return true
 return false

static func tree_positions() -> Array[Vector3]:
 var result: Array[Vector3] = []
 for x in [0.0,64.0]:
  for z in range(-36,134,9):
   if absf(z)<10 or absf(z-96)<10: continue
   for side in [-1,1]: result.append(ORIGIN+Vector3(x+side*9,0,z))
 return result

static func create(world: Node3D, server: bool) -> void:
 var physics: StructurePhysics = load(StructurePhysics.PATH) if server else null
 var tower: Node3D = physics.instantiate("CityClockTower") if server else Tower.new()
 tower.name="CityClockTower";tower.position=Tower.WORLD_POSITION
 world.add_child(tower)
 var ct_idx:int=world._register_wildlife_blocker(tower.position,12.0)
 world.wildlife_blockers[ct_idx]["house_bounds"]=Rect2(Vector2(tower.position.x-9.0,tower.position.z-8.0),Vector2(18.0,16.0))
 world.wildlife_blockers[ct_idx]["barn_door_always_open"]=true
 world.wildlife_blockers[ct_idx]["door_open"]=true
 world.wildlife_blockers[ct_idx]["front_door_x"]=tower.position.x
 world.wildlife_blockers[ct_idx]["front_door_w"]=3.2
 world.wildlife_blockers[ct_idx]["door_pos"]=tower.position+Vector3(0.0,0.06,-8.0)
 world.wildlife_blockers[ct_idx]["door_center"]=tower.position+Vector3(0.0,0.06,-8.0)
 world.wildlife_blockers[ct_idx]["door_out_dir"]=Vector2(0.0,-1.0)
 world.wildlife_blockers[ct_idx]["is_clock_tower"]=true

 var plaza: Node3D = physics.instantiate("DistrictPlaza") if server else load("res://assets/models/environment/city/district_plaza.glb").instantiate()
 plaza.name="DistrictPlaza";plaza.position=ORIGIN+Vector3(32,0,48)
 world.add_child(plaza)
 if not server:
  for mi in plaza.find_children("*","MeshInstance3D",true,false):
   var mname := str(mi.name)
   # The primitive benches overlap the detailed ones placed below.
   if mname.begins_with("Solid_Bench"):
    mi.visible = false
   elif mname.begins_with("Solid_"):
    mi.create_trimesh_collision()
  var paving:=MeshInstance3D.new();var plane:=PlaneMesh.new();plane.size=Vector2(20,18)
  paving.mesh=plane;paving.position=plaza.position+Vector3(0,.008,0)
  paving.material_override=_make_pavement_material(true);world.add_child(paving)
 _fountain(world,server,plaza.position)
 _pavements(world,physics)
 _urban_details(world,server)
 if not server:
  _telephone_poles(world)
 for i in range(CAR_POSITIONS.size()):
  var pos: Vector3=ORIGIN+CAR_POSITIONS[i]
  var name: String="DistrictParkedCar%d"%i
  var paths: Array=[world.ABANDONED_JUNK_CAR_MODEL] if i%2==0 else [world.SCRAP_BARRICADE_CAR_MODEL]
  var factor: float=2.0 if i%2==0 else .5
  var yaw: float=0.0 if i%2==0 else 180.0
  # Both hosts and clients receive the same solid footprint.
  world._create_invisible_collision_box_rotated(name+"Collision",pos,Vector3(2,1.6,4.2),yaw)
  world._register_wildlife_blocker(pos,2.4)
  if not server:
   world._try_instance_external_scene(paths,name,pos,Vector3.ONE*factor,Vector3(0,yaw,0),true,0.0)
   var car:Node3D=world.get_node_or_null(name)
   if car!=null:
    world._disable_emission_recursive(car)
    if i%2:car.position.y+=world.SCRAP_CAR_Y_CORRECTION

# Street furniture gives the residential grid a readable urban scale: full-size
# PBR lamps, traffic control at the two main crossings, and small abandoned
# service piles. Colliders are created on both hosts so traversal matches in MP.
static func _urban_details(world: Node3D, server: bool) -> void:
 for i in range(STREET_LAMP_OFFSETS.size()):
  var pos: Vector3 = ORIGIN + STREET_LAMP_OFFSETS[i]
  var name := "CityStreetLamp_%02d" % i
  world._create_invisible_collision_box(name + "Collision", pos, Vector3(.28,3.9,.28))
  world._register_wildlife_blocker(pos,0.5)
  if not server:
   world._try_instance_external_scene([STREET_LAMP_MODEL],name,pos,Vector3.ONE,Vector3(0,90.0 if i%2 else -90.0,0),true,0.0)

 # A small bus shelter anchors the eastern approach to the main crossing.
 # Rotated 180 deg so its open front and bench face the roadway (z=0) instead
 # of turning its back glass screen to the street.
 var stop_pos: Vector3 = ORIGIN + Vector3(40,0,5.2)
 world._create_invisible_collision_box("CityBusStopCollision",stop_pos,Vector3(3.8,2.5,1.6))
 world._register_wildlife_blocker(stop_pos,2.2)
 if not server:
  if world._try_instance_external_scene([BUS_STOP_MODEL],"CityBusStop",stop_pos,Vector3.ONE,Vector3(0,180.0,0),true,0.0):
   _weather_prop(world.get_node_or_null("CityBusStop"),Color(.38,.39,.33))

 # The benches face the fountain and keep a clear route around its basin.
 var bench_spots := [
  [Vector3(26,0,48),90.0], [Vector3(38,0,48),-90.0],
  [Vector3(32,0,42),0.0], [Vector3(32,0,54),180.0]
 ]
 for i in range(bench_spots.size()):
  var spot: Array = bench_spots[i]
  var pos: Vector3 = ORIGIN + spot[0]
  var name := "CityPlazaBench_%d" % i
  world._create_invisible_collision_box(name + "Collision",pos,Vector3(1.9,1.0,.75))
  world._register_wildlife_blocker(pos,1.0)
  if not server:
   if world._try_instance_external_scene([CITY_BENCH_MODEL],name,pos,Vector3.ONE,Vector3(0,float(spot[1]),0),true,0.0):
    _weather_prop(world.get_node_or_null(name),Color(.48,.45,.38))

 # The signals sit on the outer corners of the crossings, leaving the road
 # centre and pedestrian entrances clear.
 var signal_spots := [
  [Vector3(3.5,0,-4.3),180.0],
  [Vector3(67.5,0,91.7),0.0]
 ]
 for i in range(signal_spots.size()):
  var spot: Array = signal_spots[i]
  var pos: Vector3 = ORIGIN + spot[0]
  var name := "CityTrafficSignal_%d" % i
  world._create_invisible_collision_box(name + "Collision",pos,Vector3(.48,3.5,.48))
  world._register_wildlife_blocker(pos,0.5)
  if not server:
   world._try_instance_external_scene([APOCALYPSE_KIT + "TrafficLight_1.gltf"],name,pos,Vector3.ONE,Vector3(0,float(spot[1]),0),true,0.0)

 # A damaged town marker and refuse piles establish the outskirts without
 # filling the plaza or narrowing the sidewalks.
 var clutter := [
  ["TownSign.gltf",Vector3(-35,0,-34),Vector3.ONE,270.0,Vector3(.8,1.8,.5)],
  ["TrashBag_1.gltf",Vector3(-25,0,-8),Vector3.ONE,25.0,Vector3(.85,.75,.8)],
  ["TrashBag_2.gltf",Vector3(-24.3,0,-8.35),Vector3(.9,.9,.9),-12.0,Vector3(.85,.7,.8)],
  ["Pallet_Broken.gltf",Vector3(99,0,129),Vector3.ONE,18.0,Vector3(1.4,.35,1.1)],
  ["Barrel.gltf",Vector3(100.5,0,128.5),Vector3(.9,.9,.9),-8.0,Vector3(.65,1.0,.65)],
  ["TrashBag_1.gltf",Vector3(86,0,87),Vector3(.9,.9,.9),48.0,Vector3(.8,.7,.75)]
 ]
 for i in range(clutter.size()):
  var item: Array = clutter[i]
  var pos: Vector3 = ORIGIN + item[1]
  var name := "CityAbandonedProp_%02d" % i
  world._create_invisible_collision_box(name + "Collision",pos,item[4])
  world._register_wildlife_blocker(pos,maxf((item[4] as Vector3).x,(item[4] as Vector3).z)*0.5+0.3)
  if not server:
   world._try_instance_external_scene([APOCALYPSE_KIT + str(item[0])],name,pos,item[2],Vector3(0,float(item[3]),0),true,0.0)

static func _telephone_poles(world: Node3D) -> void:
 var keep_out := _tele_keep_out_positions()
 var south_end: float = world._south_road_end()
 # Continue highway streetlights along the east edge (world x=14.2) of the
 # approach road from the main road end into the city entrance (world z=640).
 var approach_light_idx := 0
 var lz := maxf(528.0, south_end + 28.0)
 while lz <= 632.0:
  var lpos := Vector3(ORIGIN.x + 5.2, 0.0, lz)
  if world.get_river_depth_at(lpos) <= 0.0 and not world._is_near_river(lpos, 3.8):
   var ly: float = world._get_exact_ground_y(lpos.x, lpos.z)
   world._placed_roadside_lights.append(lpos)
   world._spawn_external(APOCALYPSE_KIT + "StreetLights.gltf", "RoadLight_CityApproach_%d" % approach_light_idx, Vector3(lpos.x, ly, lpos.z), Vector3.ONE, Vector3(0.0, -90.0, 0.0), Vector3(0.5, 4.0, 0.5))
   approach_light_idx += 1
  lz += 35.0
 # Avenue streetlights along the 4 N-S city avenues on the sidewalk opposite
 # the telephone pole line, facing inward over the asphalt.
 var ave_lights := [
  [-40.0, 5.2, -90.0],
  [0.0, 5.2, -90.0],
  [64.0, 5.2, -90.0],
  [104.0, -5.2, 90.0],
 ]
 var city_light_idx := 0
 for cfg in ave_lights:
  var lx: float = float(cfg[0]) + float(cfg[1])
  var fyaw: float = float(cfg[2])
  for az in [-22.0, 22.0, 58.0, 116.0]:
   var cpos := ORIGIN + Vector3(lx, 0.0, float(az))
   if not _valid_city_tele_spot(world, cpos, keep_out):
    continue
   var cy: float = world._get_exact_ground_y(cpos.x, cpos.z)
   world._spawn_external(APOCALYPSE_KIT + "StreetLights.gltf", "CityAvenueLight_%d" % city_light_idx, Vector3(cpos.x, cy, cpos.z), Vector3.ONE, Vector3(0.0, fyaw, 0.0), Vector3(0.5, 4.0, 0.5))
   city_light_idx += 1
 # Continuous N-S telephone pole & wire lines along all 4 avenues (outer curb
 # at 5.2 m from lane center, clear of intersections, cars and buildings).
 var ave_tele_configs := [
  [0.0, -5.2],
  [-40.0, -5.2],
  [64.0, -5.2],
  [104.0, 5.2],
 ]
 var city_z_stops := [-31.0, -11.0, 11.0, 30.0, 49.0, 68.0, 86.0, 107.0, 127.0]
 for street_i in range(ave_tele_configs.size()):
  var cfg: Array = ave_tele_configs[street_i]
  var ax: float = float(cfg[0])
  var side_off: float = float(cfg[1])
  var wx: float = ORIGIN.x + ax + side_off
  var poles: Array[Node3D] = []
  if ax == 0.0:
   if not world._road_tele_poles.is_empty():
    var last_road_pole: Node3D = world._road_tele_poles.back()
    if last_road_pole != null and is_instance_valid(last_road_pole):
     poles.append(last_road_pole)
   var az := maxf(511.0, south_end + 18.0)
   while az <= 628.0:
    var apos := Vector3(wx, 0.0, az)
    if world.get_river_depth_at(apos) <= 0.0 and not world._is_near_river(apos, 3.8):
     world._placed_roadside_tele_poles.append(apos)
     var anode: Node3D = world._spawn_telephone_pole("CityTelephonePole_%d_%d" % [street_i, poles.size()], apos, -90.0)
     if anode != null:
      poles.append(anode)
    az += 19.0
  for cz in city_z_stops:
   var ppos := Vector3(wx, 0.0, ORIGIN.z + float(cz))
   if not _valid_city_tele_spot(world, ppos, keep_out):
    continue
   var pnode: Node3D = world._spawn_telephone_pole("CityTelephonePole_%d_%d" % [street_i, poles.size()], ppos, -90.0)
   if pnode != null:
    poles.append(pnode)
  if poles.size() >= 2:
   world._build_telephone_wires(poles, "CityTelephoneWires_%d" % street_i)

static func _valid_city_tele_spot(world: Node3D, pos: Vector3, keep_out: Array) -> bool:
 if preload("res://scripts/CityExpansion.gd").on_road(pos, 1.2, world._south_road_end()):
  return false
 if world.get_river_depth_at(pos) > 0.0 or world._is_near_river(pos, 3.5):
  return false
 if preload("res://scripts/CityExpansion.gd").near_building(pos, 1.2):
  return false
 for kp in keep_out:
  if Vector2(pos.x - kp.x, pos.z - kp.z).length_squared() < 12.25:
   return false
 return true

static func _tele_keep_out_positions() -> Array:
 var pts: Array = []
 for off in STREET_LAMP_OFFSETS:
  pts.append(ORIGIN + off)
 pts.append(ORIGIN + Vector3(40, 0, 5.2))
 for s in [Vector3(3.5, 0, -4.3), Vector3(67.5, 0, 91.7)]:
  pts.append(ORIGIN + s)
 for b in [Vector3(26, 0, 48), Vector3(38, 0, 48), Vector3(32, 0, 42), Vector3(32, 0, 54)]:
  pts.append(ORIGIN + b)
 pts.append(ORIGIN + Vector3(-35, 0, -34))
 for c in CAR_POSITIONS:
  pts.append(ORIGIN + c)
 return pts

static func _weather_prop(root: Node, tint: Color) -> void:
 if root == null:
  return
 var meshes: Array = root.find_children("*","MeshInstance3D",true,false)
 if root is MeshInstance3D:
  meshes.append(root)
 for mesh_node in meshes:
  var mesh_instance := mesh_node as MeshInstance3D
  if mesh_instance.mesh == null:
   continue
  for surface in range(mesh_instance.mesh.get_surface_count()):
   var source: Material = mesh_instance.get_active_material(surface)
   if source is StandardMaterial3D:
    var material := (source as StandardMaterial3D).duplicate() as StandardMaterial3D
    material.albedo_color = material.albedo_color * tint
    material.roughness = maxf(material.roughness,.88)
    material.metallic = minf(material.metallic,.12)
    mesh_instance.set_surface_override_material(surface,material)

# The complete scanned stone fountain (octagonal basin, column and finial),
# recentred and stripped of its scanned paving by clean_fountain_scan.py.
# It stands directly on the plaza medallion; the baked 'FountainWater' sheet
# follows the real inner rim, so the basin reads full to just below the coping.
static func _fountain(world: Node3D, server: bool, center: Vector3) -> void:
 # The scan is ~1.8x2.3 m; 1.6x/1.4x scaling turns it into a monumental
 # plaza fountain (~2.9 m basin, ~3.3 m tall, rim ~1.2 m — still reachable).
 world._create_invisible_collision_box("DistrictFountainCollision",center,Vector3(3.0,.95,3.0))
 world._create_invisible_collision_box("DistrictFountainColumnCollision",center+Vector3(0,.95,0),Vector3(.9,2.4,.9))
 world._register_wildlife_blocker(center,2.0)
 var drink=world._create_world_action("district_fountain_drink","drink_water","Fuente de la plaza",center+Vector3(0,.9,0),Vector3(4.6,1.7,4.6),Color(0.08,0.22,0.48,0.0),true,false)
 if drink!=null:
  drink.set_meta("drink_source","de la fuente")
  drink.set_meta("water_requires_facing",true)
  drink.set_meta("water_reach",2.8)
 if server:return
 var fountain: Node3D = load("res://assets/models/environment/city/district_fountain.glb").instantiate()
 fountain.name="DistrictFountain";fountain.position=center+Vector3(0,.03,0);fountain.scale=Vector3(1.6,1.4,1.6)
 world.add_child(fountain)
 var water:=fountain.find_child("FountainWater",true,false) as MeshInstance3D
 if water!=null:
  water.name="DistrictFountainWater"
  water.material_override=_make_fountain_water_material()

static func _make_fountain_water_material() -> ShaderMaterial:
 var sm := ShaderMaterial.new()
 var sh := Shader.new()
 sh.code = """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;
varying vec3 lpos;

void vertex() {
	lpos = VERTEX;
	float r = length(VERTEX.xz);
	float wave = sin(r * 18.0 - TIME * 4.2) * 0.008 + cos(VERTEX.x * 14.0 + TIME * 3.1) * 0.004;
	VERTEX.y += wave * smoothstep(0.95, 0.1, r);
}

void fragment() {
	float r = length(lpos.xz);
	float angle = atan(lpos.z, lpos.x);
	float w1 = sin(r * 22.0 - TIME * 4.5 + sin(angle * 4.0) * 0.35);
	float w2 = cos(r * 34.0 - TIME * 6.2 - cos(angle * 6.0) * 0.25);
	float ripple = (w1 * 0.6 + w2 * 0.4);
	// Concentric foam rings near center jet and outer stone rim
	float center_foam = smoothstep(0.28, 0.05, r) * (0.55 + 0.45 * sin(TIME * 7.0 + r * 30.0));
	float ring_foam = smoothstep(0.65, 0.92, ripple) * smoothstep(0.88, 0.15, r) * 0.38;
	float rim_foam = smoothstep(0.68, 0.82, r) * (0.35 + 0.25 * sin(angle * 8.0 + TIME * 2.5));
	float foam = clamp(center_foam + ring_foam + rim_foam, 0.0, 1.0);

	vec3 deep_col = vec3(0.09, 0.21, 0.23);
	vec3 shallow_col = vec3(0.16, 0.34, 0.36);
	vec3 water_col = mix(deep_col, shallow_col, smoothstep(0.0, 0.8, r) * 0.6 + ripple * 0.15);
	vec3 foam_col = vec3(0.82, 0.90, 0.92);

	ALBEDO = mix(water_col, foam_col, foam * 0.78);
	ALPHA = mix(0.84, 0.96, foam);
	ROUGHNESS = mix(0.05, 0.35, foam);
	METALLIC = 0.08;
	SPECULAR = 0.85;
	vec2 grad = normalize(lpos.xz + vec2(0.0001)) * cos(r * 22.0 - TIME * 4.5) * 0.28;
	NORMAL = normalize(VIEW_MATRIX * vec4(normalize(vec3(-grad.x, 1.0, -grad.y)), 0.0)).xyz;
}
"""
 sm.shader = sh
 return sm

static func _spawn_fountain_water_fx(fountain: Node3D) -> void:
 # Top water spout arcing out of the finial and falling into the basin
 var jet := GPUParticles3D.new()
 jet.name = "DistrictFountainJet"
 jet.position = Vector3(0.0, 1.72, 0.0)
 jet.amount = 48
 jet.lifetime = 0.95
 jet.preprocess = 0.5
 jet.visibility_aabb = AABB(Vector3(-2.5, -2.5, -2.5), Vector3(5.0, 5.0, 5.0))
 var pmat := ParticleProcessMaterial.new()
 pmat.direction = Vector3(0.0, 1.0, 0.0)
 pmat.spread = 28.0
 pmat.initial_velocity_min = 1.6
 pmat.initial_velocity_max = 2.3
 pmat.gravity = Vector3(0.0, -4.8, 0.0)
 pmat.scale_min = 0.7
 pmat.scale_max = 1.35
 pmat.color = Color(0.80, 0.91, 0.95, 0.68)
 jet.process_material = pmat
 var drop_quad := QuadMesh.new()
 drop_quad.size = Vector2(0.08, 0.14)
 var dmat := StandardMaterial3D.new()
 dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
 dmat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
 dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
 dmat.vertex_color_use_as_albedo = true
 dmat.albedo_color = Color(0.82, 0.92, 0.96, 0.65)
 drop_quad.material = dmat
 jet.draw_pass_1 = drop_quad
 fountain.add_child(jet)

 # Basin splash mist where the falling streams strike the water sheet
 var splash := GPUParticles3D.new()
 splash.name = "DistrictFountainSplash"
 splash.position = Vector3(0.0, 0.62, 0.0)
 splash.amount = 32
 splash.lifetime = 0.65
 splash.preprocess = 0.3
 splash.visibility_aabb = AABB(Vector3(-2.0, -1.0, -2.0), Vector3(4.0, 2.5, 4.0))
 var smat := ParticleProcessMaterial.new()
 smat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
 smat.emission_ring_axis = Vector3(0.0, 1.0, 0.0)
 smat.emission_ring_height = 0.04
 smat.emission_ring_radius = 0.42
 smat.emission_ring_inner_radius = 0.12
 smat.direction = Vector3(0.0, 1.0, 0.0)
 smat.spread = 55.0
 smat.initial_velocity_min = 0.45
 smat.initial_velocity_max = 1.15
 smat.gravity = Vector3(0.0, -3.2, 0.0)
 splash.process_material = smat
 var mist_quad := QuadMesh.new()
 mist_quad.size = Vector2(0.11, 0.11)
 mist_quad.material = dmat
 splash.draw_pass_1 = mist_quad
 fountain.add_child(splash)

static func _make_pavement_material(is_plaza: bool = false) -> ShaderMaterial:
 var sm := ShaderMaterial.new()
 var sh := Shader.new()
 sh.code = """
shader_type spatial;
uniform sampler2D concrete_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool is_plaza = false;
varying vec3 wpos;
varying vec3 lpos;
varying vec3 lnorm;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	lpos = VERTEX;
	lnorm = NORMAL;
}

void fragment() {
	vec2 uv_world = wpos.xz * 0.28;
	vec3 base_tex = texture(concrete_tex, uv_world).rgb;
	float grain = dot(base_tex, vec3(0.333));

	// Sidewalk slab grid (0.66m x 0.66m tiles with beveled mortar joints)
	float tile_sz = is_plaza ? 0.90 : 0.66;
	vec2 tile_uv = wpos.xz / tile_sz;
	vec2 tile_id = floor(tile_uv);
	vec2 f = fract(tile_uv);
	vec2 edge_d = min(f, 1.0 - f);
	float joint = 1.0 - smoothstep(0.018, 0.048, min(edge_d.x, edge_d.y));

	// Per-slab tone variation and weathered stain patches
	float slab_rnd = hash21(tile_id);
	vec3 slab_col = vec3(0.46, 0.45, 0.42) * (0.72 + grain * 0.58) * (0.91 + slab_rnd * 0.16);

	// Granite curbstone along vertical faces and outer 18 cm lip
	float is_side = 1.0 - smoothstep(0.45, 0.85, abs(lnorm.y));
	float curb_band = max(is_side, smoothstep(0.80, 0.96, max(abs(lpos.x), abs(lpos.z))));
	float curb_joint = 1.0 - smoothstep(0.015, 0.04, min(fract((wpos.x + wpos.z) * 0.85), 1.0 - fract((wpos.x + wpos.z) * 0.85)));
	vec3 curb_col = vec3(0.38, 0.37, 0.34) * (0.76 + grain * 0.50);
	curb_col = mix(curb_col, vec3(0.14, 0.13, 0.11), curb_joint * 0.65);

	vec3 col = mix(slab_col, curb_col, curb_band * (is_plaza ? 0.0 : 1.0));
	// Mortar joints and gutter grime at the base of the 12 cm curb
	col = mix(col, vec3(0.15, 0.16, 0.13), joint * (1.0 - curb_band * 0.7) * 0.72);
	float gutter_dirt = (1.0 - smoothstep(0.0, 0.055, lpos.y)) * is_side;
	col = mix(col, vec3(0.16, 0.18, 0.12), gutter_dirt * 0.68);

	float h = grain * 0.45 - joint * 0.35 - curb_joint * curb_band * 0.30;
	vec3 n_pert = normalize(vec3(-dFdx(h) * 2.8, 1.0, -dFdy(h) * 2.8));
	NORMAL = normalize(mix(NORMAL, n_pert, 0.45));

	ALBEDO = col;
	ROUGHNESS = clamp(0.90 - grain * 0.10 + joint * 0.06, 0.78, 0.97);
	SPECULAR = 0.22;
}
"""
 sm.shader = sh
 sm.set_shader_parameter("concrete_tex", load("res://assets/external/textures/concrete_floor_02/concrete_floor_02_diff_4k.jpg"))
 sm.set_shader_parameter("is_plaza", is_plaza)
 return sm

static func _pavement_mesh() -> Mesh:
 var source:Node3D=load("res://assets/models/environment/city/district_pavement.glb").instantiate()
 var mi:MeshInstance3D=source as MeshInstance3D
 if mi==null:
  var meshes:=source.find_children("*","MeshInstance3D",true,false)
  if meshes.is_empty():
   source.free()
   return null
  mi=meshes[0]
 var mesh:Mesh=mi.mesh
 source.free()
 return mesh

static func _pavements(world: Node3D, physics: StructurePhysics) -> void:
 var placements:Array[Transform3D]=[]
 var ns_lanes := [-40.0, 0.0, 64.0, 104.0]
 var ew_lanes := [-40.0, 0.0, 96.0, 136.0]
 # Sidewalks along all 4 N-S streets (interior avenues + west/east perimeter roads)
 for x in ns_lanes:
  for z in range(-44, 142, 2):
   for side in [-1, 1]:
    var px: float = x + float(side) * 5.0
    var pz: float = float(z)
    # Skip modules that would sit directly across an intersecting E-W roadway
    var on_ew_road := false
    for zw in ew_lanes:
     if absf(pz - zw) < 3.8 and px > -43.5 and px < 107.5:
      on_ew_road = true
      break
    if on_ew_road:
     continue
    placements.append(Transform3D(Basis.IDENTITY, ORIGIN + Vector3(px, 0.0, pz)))
 # Sidewalks along all 4 E-W streets (interior cross streets + north/south perimeter roads)
 for z in ew_lanes:
  for x in range(-44, 110, 2):
   for side in [-1, 1]:
    var px: float = float(x)
    var pz: float = z + float(side) * 5.0
    # Skip modules that would sit on an intersecting N-S roadway or overlap a N-S sidewalk corner
    var skip := false
    for xw in ns_lanes:
     if absf(px - xw) < 5.8 and pz > -45.0 and (pz < 141.0 or (pz == 141.0 and xw in [0.0, 64.0])):
      skip = true
      break
    if skip:
     continue
    placements.append(Transform3D(Basis(Vector3.UP, PI / 2.0), ORIGIN + Vector3(px, 0.0, pz)))
 var base: PackedVector3Array
 if physics != null:
  base=physics.pavement_faces
 else:
  var mesh:=_pavement_mesh()
  if mesh==null: return
  base=mesh.get_faces()
  var mm:=MultiMesh.new();mm.transform_format=MultiMesh.TRANSFORM_3D;mm.mesh=mesh;mm.instance_count=placements.size()
  for i in range(placements.size()): mm.set_instance_transform(i,placements[i])
  var visual:=MultiMeshInstance3D.new();visual.name="DistrictPavements";visual.multimesh=mm
  visual.material_override=_make_pavement_material(false)
  world.add_child(visual)
 var faces:=PackedVector3Array()
 for placement in placements:
  faces.append_array(placement*base)
 var body:=StaticBody3D.new();body.name="DistrictPavementCollision"
 var shape:=ConcavePolygonShape3D.new();shape.set_faces(faces)
 var collider:=CollisionShape3D.new();collider.shape=shape;body.add_child(collider);world.add_child(body)
