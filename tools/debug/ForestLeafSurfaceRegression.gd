# Real renderer required: reads MultiMesh transforms and captures terrain.
extends SceneTree
const GROVE := Vector3(-30,0,1034) # Low knoll between the southern farms.

class World extends "res://scripts/Main.gd":
	func _ready():
		set_process(false)
		set_physics_process(false)
	func _exit_tree(): pass
	func _save_world_change_silent(): pass
func _initialize(): call_deferred("run")
func run():
	var w := World.new()
	root.add_child(w)
	current_scene=w
	w._world_rng.seed=GameConst.WORLD_SEED
	w.SouthValley.build_relief(w)
	var floor_mesh:=MeshInstance3D.new()
	floor_mesh.mesh=PlaneMesh.new()
	floor_mesh.mesh.size=Vector2(100,100)
	# Give the physical floor its own elevation. The analytical hill now
	# matches its collision triangles, but litter must also follow surfaces
	# raised above that terrain by other ground meshes.
	floor_mesh.position=GROVE+Vector3.UP*.12
	floor_mesh.material_override=MaterialFactory.make_forest_ground_material()
	w.add_child(floor_mesh)
	floor_mesh.create_trimesh_collision()
	await physics_frame
	await physics_frame
	var trees:Array=[]
	for x in range(-14,15,4):
		for z in range(-14,15,4): trees.append(GROVE+Vector3(x,0,z))
	var started:=Time.get_ticks_msec()
	await preload("res://scripts/ForestLeafLitter.gd").build(w,trees)
	var build_ms:=Time.get_ticks_msec()-started
	await process_frame
	var checked:=0
	var errors:=0
	var old_buried:=0
	var on_knoll:=0
	var focus:=Vector3.ZERO
	var query:=PhysicsRayQueryParameters3D.new()
	query.collision_mask=1
	for node in w.get_children():
		if not str(node.name).begins_with("ForestLeafLitter_"): continue
		for i in range(node.multimesh.instance_count):
			var t:Transform3D=node.global_transform*node.multimesh.get_instance_transform(i)
			query.from=Vector3(t.origin.x,500,t.origin.z)
			query.to=Vector3(t.origin.x,-50,t.origin.z)
			var hit:=w.get_world_3d().direct_space_state.intersect_ray(query)
			if hit.is_empty(): errors+=1;continue
			if absf(t.origin.y-hit.position.y-.018)>.002:errors+=1
			if t.basis.y.normalized().dot(hit.normal)<.999:errors+=1
			if hit.position.y>w._get_ground_height(t.origin)+.03:old_buried+=1
			if hit.position.y>.25:on_knoll+=1
			if focus==Vector3.ZERO:focus=t.origin
			checked+=1
	if checked<100 or old_buried==0 or on_knoll==0:errors+=1
	var env:=WorldEnvironment.new()
	env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color(.19,.23,.27)
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color(.8,.85,1)
	env.environment.ambient_light_energy=.7
	w.add_child(env)
	var sun:=DirectionalLight3D.new()
	sun.rotation_degrees=Vector3(-45,-30,0)
	w.add_child(sun)
	var camera:=Camera3D.new()
	w.add_child(camera)
	camera.position=focus+Vector3(0,1.7,2)
	camera.look_at(focus)
	root.size=Vector2i(1100,750)
	for i in range(8):await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://build/tmp/leaf_real_surface.png")
	errors += await _check_stream(w,trees)
	print("LEAF_SURFACE checked=",checked," on_knoll=",on_knoll," previously_buried=",old_buried," build_ms=",build_ms," errors=",errors)
	quit(0 if errors==0 else 1)

func _check_stream(world: Node3D, trees: Array) -> int:
	const Litter = preload("res://scripts/ForestLeafLitter.gd")
	const Baker = preload("res://tools/debug/BakeCloudLitter.gd")
	var original := Baker.buffers_from(world)
	for node in world.get_children():
		if str(node.name).begins_with("ForestLeafLitter_"):
			node.free()
	var saved_rng: int = world._world_rng.state
	var stream := Litter.new()
	stream.setup(world,trees+[Vector3(-160,0,-160)])
	# Later collision bodies, including streamed trunks, must not change the
	# surface chosen by the generator. Cover this entire grove with one.
	var late_body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80,1,80)
	collision.shape = box
	late_body.position = GROVE + Vector3.UP * 15
	late_body.add_child(collision)
	world.add_child(late_body)
	await physics_frame
	await physics_frame
	var errors := 0
	var near := GROVE
	var far := Vector3(-160,0,-160)
	# Interrupt a pending job, visit the opposite side and return twice.
	stream.update_focus(near,100)
	for focus: Vector3 in [far,near,far,near]:
		stream.update_focus(focus,1000)
		for i in 2000:
			if not stream.has_visible_pending():
				break
			await process_frame
			stream.update_focus(focus,1000)
		if stream.has_visible_pending():
			push_error("Visible leaf cells never finished loading")
			return errors + 1
		await process_frame
		var actual := Baker.buffers_from(world)
		if focus == near and (original.is_empty() or actual != original):
			push_error("Streaming changed the order, transform or colour of leaf clusters")
			errors += 1
		if focus == far and (actual.is_empty() or actual.keys().any(func(key): return original.has(key))):
			push_error("Distant leaf cells were not released or the new focus was empty")
			errors += 1
	if saved_rng != world._world_rng.state:
		errors += 1
	print("LEAF_STREAM cells=",original.size()," errors=",errors)
	return errors
