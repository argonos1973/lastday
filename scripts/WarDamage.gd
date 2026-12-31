extends Node3D
## Lasting cannon scars, collapsed buildings and shattered windows.
## Clients subscribe once their world exists and only draw what they are told.
const CAPACITY := 400
const ROUND_DAMAGE := 42.0
const WRECK_DAMAGE := 260.0
const BREACH_SMOKE := 26.
const RUIN_SMOKE := 120.
enum Kind { MASONRY, TIMBER, METAL, GROUND }
const SIZES := [1.5,1.35,1.15,3.1]
const WORDS := {
	Kind.METAL: ["fuel","tank","hangar","freight","container","ferreramill","control","lamp","light","bus","aircraft","mast","antenna","metal","barrel","vehicle","car_","bidon"],
	Kind.TIMBER: ["roadhouse","cabin","lodge","barn","hut","pier","dock","walk","shelter","porch","flightcrew","refug","pole","post","plank","granero","leñera","wood","madera","tree","arbol","forestcol","tronco","fence","door","puerta"],
	Kind.GROUND: ["floor_","ground","terrain","massif","ridge","beach","playa","seabed","hill","valley","mainland","foothill","riverbed"],
}
const DamageFX = preload("res://scripts/HelicopterDamageFX.gd")
const WallSection = preload("res://scripts/WallSection.gd")
const Ruin = preload("res://scripts/BuildingRuin.gd")
const Scatter = preload("res://scripts/RubbleScatter.gd")
var world: Node
var marks: Array = []
var ruined := {}
var glazing := {}
var shattered := {}
# Per-site pickup positions chosen once by the host. Repacking the survivors
# after one item has been taken would move the others on a late join/restart.
var landings := {}
# Separate from loot and short-lived smoke. A facade's stones stay on
# the street even when the parent lot later replaces both wall sections.
var debris := {}
var _sites := {}
var _wear := {}
var _rubble := {}
var _ruins: Array[Ruin] = []
var assembling := false
var _next := 0
var _canvas: MultiMeshInstance3D
var _authority := true
var _networked := false
var _subscribers := {}
var _ignitions := {}
var _dust := {}
var _demolition

func _ready() -> void:
	world = get_parent()
	_networked = world.get("net") != null and SaveGameHooks.is_multiplayer_world(world)
	_authority = not _networked or world.net.is_host
	if world.get("net") == null or not world.net.is_dedicated_server:
		_canvas = MultiMeshInstance3D.new()
		var quads := MultiMesh.new()
		quads.transform_format = MultiMesh.TRANSFORM_3D
		quads.use_custom_data = true
		quads.mesh = QuadMesh.new()
		quads.instance_count = CAPACITY
		quads.visible_instance_count = 0
		_canvas.multimesh = quads
		var paint := ShaderMaterial.new()
		paint.shader = load("res://shaders/blast_scar.gdshader")
		paint.set_shader_parameter("albedo_atlas",load("res://assets/textures/blast_scars.png"))
		paint.set_shader_parameter("normal_atlas",load("res://assets/textures/blast_scars_normal.png"))
		paint.render_priority = 1
		_canvas.material_override = paint
		_canvas.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Scars are spread over the whole map: never cull them as one box.
		_canvas.custom_aabb = AABB(Vector3(-8000,-200,-8000),Vector3(16000,1200,16000))
		add_child(_canvas)
		_demolition = load("res://scripts/DemolitionFX.gd").new()
		add_child(_demolition)
	if not _authority:
		if not world.net.is_connected:
			await world.net.connection_succeeded
		_subscribe.rpc_id(1)

func warm_impact(eye: Camera3D) -> void:
	if _canvas == null or DisplayServer.get_name()=="headless":
		return
	var holder := Node3D.new()
	eye.add_child(holder)
	holder.position = Vector3.FORWARD*3.
	DamageFX.warm_impact(holder)
	_demolition.warm(world,holder)
	var formats := {}
	for glass: WindowGlass in glazing.values():
		glass.warm_sheet(holder,formats)
	if not _rubble.is_empty():
		for mesh: Mesh in _rubble.values():
			var fragment := MeshInstance3D.new()
			fragment.mesh = mesh
			fragment.scale = Vector3.ONE*.07
			holder.add_child(fragment)
		WallSection.warm(holder)
	# Draw the instanced shader without touching the live ring of saved marks.
	var sample := MultiMeshInstance3D.new()
	var quad := MultiMesh.new()
	quad.transform_format = MultiMesh.TRANSFORM_3D
	quad.use_custom_data = true
	quad.mesh = _canvas.multimesh.mesh
	quad.instance_count = 1
	quad.set_instance_transform(0,Transform3D.IDENTITY)
	sample.multimesh = quad
	sample.material_override = _canvas.material_override
	sample.cast_shadow = _canvas.cast_shadow
	holder.add_child(sample)
	# Forward Mobile specializes the same surfaces differently while two
	# consecutive shell flashes overlap, then again as each light goes out.
	var passes := 3 if RenderingServer.get_current_rendering_method()=="mobile" else 1
	for i in passes:
		if i>0:
			var flash := OmniLight3D.new()
			flash.omni_range = 75.
			flash.light_energy = 0.
			holder.add_child(flash)
		await RenderingServer.frame_post_draw
		if not is_instance_valid(holder):
			return
	holder.free()

## The site keeps its own colliders and furniture; on_ruin swaps them once.
func register(id: String, root: Node3D, strength: float, on_ruin: Callable, art := []) -> void:
	_sites[id] = {"root":root,"strength":strength,"ruin":on_ruin,"art":art}
	root.set_meta(&"war_site",id)
	if not assembling and ruined.has(id):
		_apply_ruin(id,false)

func finish_map() -> void:
	# A joining peer can receive the snapshot before the doors, furnishings
	# and supply sockets have been installed. Swap complete lots just once.
	assembling = false
	for id in ruined.keys():
		_apply_ruin(id,false)

static func parts_since(parent: Node, first: int) -> Array:
	# Callers bracket the construction of the shell, not the loot pass.
	# Imported towers and their nets also belong to world_action_visual.
	var parts := []
	for i in range(first,parent.get_child_count()):
		var part := parent.get_child(i)
		if part is Node3D and not part is WorldAction:
			parts.append(part)
	return parts

func building(id: String, pose: Transform3D, size: Vector3, rounds: int, profile: String,
		parts: Array, blockers := [], shared: StaticBody3D = null) -> void:
	var site := Ruin.new()
	site.setup(id,pose,size,profile,parts,blockers,shared)
	add_child(site)
	register(id,site,rounds*ROUND_DAMAGE,site.collapse,site._parts)

## Visual kits can be installed after the corresponding collision-only shell.
func attach(id: String, part: Node3D) -> void:
	if _sites.has(id):
		var lot: Ruin = _sites[id].root
		if not assembling and ruined.has(id):
			part.queue_free()
		else:
			lot.attach(part)

func in_ruins(point: Vector3) -> bool:
	for site in _ruins:
		if site.contains(point):
			return true
	return false

func cache_rubble(art: Node3D) -> void:
	for key: String in Ruin.Village.LAYOUT.get_meta("lots"):
		var model := art.get_node_or_null(key+"/"+key+"Ruin")
		if model != null:
			_rubble[key] = model.find_children("*","MeshInstance3D",true,false)[0].mesh

func rubble_mesh(profile: String) -> Mesh:
	if _rubble.is_empty():
		# Standalone districts have no Las Tejeras instance to share.
		var source: Node3D = load(Ruin.Village.MODEL).instantiate()
		cache_rubble(source)
		source.free()
	return _rubble[profile]

func is_ruined(id: String) -> bool:
	return ruined.has(id)

func register_glass(glass: WindowGlass) -> void:
	glazing[glass.site] = glass
	glass.apply(shattered.get(glass.site,[]))

func shot_near_glass(origin: Vector3, direction: Vector3, reach: float) -> bool:
	for glass in glazing.values():
		if is_instance_valid(glass) and glass.near_shot(origin,direction,reach):
			return true
	return false

func shatter(id: String, index: int, point: Vector3, incoming := Vector3.BACK, face := 0) -> void:
	if not _authority or not is_instance_valid(glazing.get(id)):
		return
	var glass: WindowGlass = glazing[id]
	if index < 0 or index >= glass.plan.panes.size() or glass.broken.has(index):
		return
	# Local coordinates keep the hit on a moving windscreen or hinged door.
	var local := glass.to_local(point)
	var direction := glass.global_basis.inverse() * incoming
	_break_pane(id,index,local,direction,face)
	_publish(func(peer): _break_pane.rpc_id(peer,id,index,local,direction,face))
	preload("res://scripts/CannonStrike.gd").save_soon(world)

@rpc("authority","reliable")
func _break_pane(id: String, index: int, local: Vector3, direction: Vector3, face: int) -> void:
	var gone: Array = shattered.get_or_add(id,[])
	if index in gone:
		return
	gone.append(index)
	# The subscription can precede this building on a loading client.
	var glass: WindowGlass = glazing.get(id)
	if is_instance_valid(glass):
		glass.apply([index])
		if _canvas!=null:
			glass.play_break(world,index,local,direction,face)

func _restore_glass(state: Dictionary) -> void:
	for id in state:
		if not id is String or not state[id] is Array or ruined.has(id):
			continue
		var gone: Array = shattered.get_or_add(id,[])
		for n in state[id]:
			if (n is int or n is float) and int(n) not in gone:
				gone.append(int(n))
		if is_instance_valid(glazing.get(id)):
			glazing[id].apply(gone)

static func surface(collider: Node, normal: Vector3) -> Kind:
	if collider == null:
		return Kind.GROUND if normal.y > .55 else Kind.MASONRY
	if collider.has_method("apply_hull_damage"):
		return Kind.METAL
	var node := collider
	var label := ""
	for i in 4:
		if node == null:
			break
		if node.has_meta(&"war_surface"):
			return node.get_meta(&"war_surface")
		label += " "+str(node.name).to_lower()
		node = node.get_parent()
	if normal.y > .55 and not collider.is_in_group("prop_collision") and WORDS[Kind.GROUND].any(func(word): return word in label):
		return Kind.GROUND
	for kind in [Kind.METAL,Kind.TIMBER]:
		if WORDS[kind].any(func(word): return word in label):
			return kind
	return Kind.GROUND if normal.y > .8 and not collider.is_in_group("prop_collision") else Kind.MASONRY

func _site_of(collider: Node, point: Vector3, normal: Vector3) -> String:
	var node := collider
	while node != null and node != world:
		if node.has_meta(&"wall_section"):
			for bay: WallSection in node.get_meta(&"wall_section"):
				if bay.takes_hit(point,normal):
					return bay.get_meta(&"war_site")
		if node.has_meta(&"war_lots"):
			for lot: Ruin in node.get_meta(&"war_lots"):
				if lot.contains(point):
					return lot.get_meta(&"war_site")
		if node.has_meta(&"war_site"):
			return node.get_meta(&"war_site")
		node = node.get_parent()
	return ""

func strike(collider: Node3D, point: Vector3, normal: Vector3, _direction := Vector3.ZERO) -> void:
	if not _authority or not point.is_finite() or not normal.is_finite():
		return
	var id := _site_of(collider,point,normal)
	if not id.is_empty():
		var site: Node3D = _sites.get(id,{}).get("root")
		if site is WallSection:
			# Concentrated fire opens the existing breach first. It also
			# weakens the same building as rounds arriving from other sides.
			wear(site.building_id,ROUND_DAMAGE,point)
			if ruined.has(site.building_id):
				return
		wear(id,ROUND_DAMAGE,point)
		if ruined.has(id):
			return
	if collider is WindowGlass:
		return # Count the shell once, but never paint the empty opening.
	var kind := surface(collider,normal)
	if not id.is_empty() and kind == Kind.GROUND:
		kind = Kind.MASONRY
	var variation := float(hash(point) % 1009) / 1009.
	var size: float = _fit(point,normal,SIZES[kind]*lerpf(.86,1.14,variation),kind)
	for i in range(maxi(0,marks.size()-60),marks.size()):
		# Repeated hits deepen the first scar; stacked quads only shimmer.
		if marks[i][5] == id and marks[i][0].distance_squared_to(point) < pow(size*.22,2):
			return
	_place([point,normal,size,kind,variation*TAU,id])

func wear(id: String, amount: float, point := Vector3.INF) -> void:
	if not _authority or ruined.has(id) or not _sites.has(id):
		return
	_wear[id] = float(_wear.get(id,0.0))+amount
	if _wear[id] >= _sites[id].strength:
		var root: Node3D = _sites[id].root
		if not point.is_finite():
			point = root.global_position+Vector3.UP*1.2
		var bounds: AABB = root.get_meta(&"war_bounds",AABB(Vector3(-5,0,-4),Vector3(10,6,8)))
		var layout := Scatter.survey(world,id,root.global_transform,bounds,root.to_local(point),root is WallSection)
		var event := [point.x,point.y,point.z,_now()]
		_ruin(id,true,event,layout)
		_publish(func(peer): _collapse.rpc_id(peer,id,landings.get(id,{}),event,layout))
		_bury(id)
	else:
		# A repeated hit can deepen damage without creating another scar.
		_publish(func(peer): _condition.rpc_id(peer,id,_wear[id]))
	preload("res://scripts/CannonStrike.gd").save_soon(world)

## A wreck beside a house weakens it like a short burst.
func blast(point: Vector3, radius: float) -> void:
	for id in _sites.keys():
		if not _sites.has(id):
			continue
		var root: Node3D = _sites[id].root
		if not is_instance_valid(root) or ruined.has(id):
			continue
		var bounds: AABB = root.get_meta(&"war_bounds",AABB(Vector3(-5,0,-4),Vector3(10,6,8)))
		var closest := root.to_global(root.to_local(point).clamp(bounds.position,bounds.end))
		if closest.distance_squared_to(point) < radius*radius:
			wear(id,WRECK_DAMAGE,closest)

func _bury(id: String) -> void:
	# The roof comes down on whoever is under it, connected or asleep.
	var root: Node3D = _sites[id].root
	var bounds: AABB = root.get_meta(&"war_bounds",AABB(Vector3(-5,-.4,-4),Vector3(10,6,8)))
	var hit := {}
	for group in [world.get("server_proxies"),world.get("proxy_by_client_id")]:
		if not group is Dictionary:
			continue
		for body in group.values():
			if not is_instance_valid(body) or body.get_meta("proxy_dead",false):
				continue
			var peer := int(body.get_meta("peer_id",0))
			if peer and not hit.has(peer) and bounds.has_point(root.to_local(body.global_position)):
				hit[peer] = true
				world._net_damage_player(peer,46.0,0,"explosion")
	var actor = world.get("player")
	if is_instance_valid(actor) and actor.has_method("apply_damage") and bounds.has_point(root.to_local(actor.global_position)):
		world._net_apply_damage(46.0,"explosion")

func _fit(point: Vector3, normal: Vector3, size: float, kind: Kind) -> float:
	if kind == Kind.GROUND or not is_inside_tree():
		return size
	# Shrink the scar at a corner, sill or doorway instead of hanging it in air.
	var side := normal.cross(Vector3.UP if absf(normal.y) < .9 else Vector3.RIGHT).normalized()
	var up := side.cross(normal)
	var space := get_world_3d().direct_space_state
	for scale: float in [1.0,.72,.5]:
		var held := 0
		for i in 8:
			var rim := point+(side*cos(TAU*i/8)+up*sin(TAU*i/8))*size*scale*.36
			var ray := PhysicsRayQueryParameters3D.create(rim+normal*.3,rim-normal*.3,5)
			held += int(not space.intersect_ray(ray).is_empty())
		if held >= 7:
			return size*scale
	return size*.38

func _place(mark: Array) -> void:
	if marks.size() < CAPACITY:
		marks.append(mark)
		_draw(marks.size()-1)
	else:
		marks[_next] = mark
		_draw(_next)
		_next = (_next+1)%CAPACITY
	_publish(func(peer): _scar.rpc_id(peer,mark))
	if _authority:
		preload("res://scripts/CannonStrike.gd").save_soon(world)

func _draw(index: int) -> void:
	if _canvas == null:
		return
	var mark: Array = marks[index]
	var normal: Vector3 = mark[1]
	var axis := Basis.looking_at(-normal,Vector3.UP if absf(normal.y) < .95 else Vector3.RIGHT)
	# Boards run level: only turn a splintered hole a few degrees.
	var turn: float = mark[4] if mark[3] != Kind.TIMBER else sin(mark[4])*.12
	axis = axis*Basis(Vector3.BACK,turn)
	_canvas.multimesh.set_instance_transform(index,Transform3D(axis.scaled_local(Vector3.ONE*mark[2]),mark[0]+normal*.02))
	_canvas.multimesh.set_instance_custom_data(index,Color(mark[3],0,0,0))
	_canvas.multimesh.visible_instance_count = marks.size()

func _redraw() -> void:
	if _canvas != null:
		_canvas.multimesh.visible_instance_count = marks.size()
	for i in marks.size():
		_draw(i)

func _now() -> float:
	if _networked and world.net.has_method("world_unix_time"):
		return world.net.world_unix_time()
	return Time.get_unix_time_from_system()

static func _smoke_life(id: String) -> float:
	return BREACH_SMOKE if id.ends_with("_breach") or id.ends_with("_upper") else RUIN_SMOKE

# Replicate the ignition, not a particle stream. A late observer only sees
# what is still burning; old saves without timestamps have cold ruins.
func _active_smoke() -> Dictionary:
	var now := _now()
	for id: String in _ignitions.keys():
		if now-_ignitions[id][3] >= _smoke_life(id):
			_ignitions.erase(id)
	return _ignitions.duplicate(true)

func _ruin(id: String, live: bool, event := [], layout := PackedInt32Array()) -> void:
	if ruined.has(id):
		return
	var age := INF
	if event.size()==4 and event.all(func(n): return (n is float or n is int) and is_finite(n)):
		age = _now()-float(event[3])
		if age > -5. and age < _smoke_life(id):
			_ignitions[id] = event
	ruined[id] = true
	_wear.erase(id)
	shattered.erase(id)
	live = live and age> -5. and age<.75
	if not layout.is_empty():
		var origin := Vector3(event[0],event[1],event[2]) if live and not assembling else Vector3.INF
		_keep_debris(id,layout,origin,maxf(0.,age))
	if not assembling:
		_apply_ruin(id,live)

func _keep_debris(id: String, layout: PackedInt32Array, origin := Vector3.INF, age := 0.) -> void:
	if layout.is_empty() or debris.has(id):
		return
	debris[id] = layout
	if _demolition != null:
		_demolition.scatter(id,layout,_sites.get(id,{}).get("root"),origin,age)

func _restore_debris(saved) -> void:
	if not saved is Dictionary:
		return
	for id in saved:
		if id is String and (ruined.has(id) or ruined.has(id.trim_suffix("_breach")) or ruined.has(id.trim_suffix("_upper"))):
			_keep_debris(id,Scatter.from_save(saved[id]))

# The collapse RPC can overtake the lot's construction on a joining client.
# Remove its marks when the real wall exists, even on a silent restore.
func _apply_ruin(id: String, live: bool) -> void:
	var site: Dictionary = _sites.get(id,{})
	if site.is_empty() or not is_instance_valid(site.root):
		return
	var root: Node3D = site.root
	var removed := [id]
	if root is Ruin:
		_ruins.append(root)
		for bay in [id+"_breach",id+"_upper"]:
			removed.append(bay)
			_sites.erase(bay)
			_wear.erase(bay)
			ruined.erase(bay)
			_ignitions.erase(bay)
			_dust.erase(bay)
			if _demolition != null:
				_demolition.extinguish(bay)
	marks = _oldest_first().filter(func(mark):
		return mark[5] not in removed and not (root is WallSection and root.takes_hit(mark[0],mark[1])))
	_next = 0
	_redraw()
	if _ignitions.has(id):
		var event: Array = _ignitions[id]
		var age := maxf(0.,_now()-float(event[3]))
		var bounds: AABB = root.get_meta(&"war_bounds",AABB(Vector3(-5,0,-4),Vector3(10,6,8)))
		var local := root.to_local(Vector3(event[0],event[1],event[2])).clamp(bounds.position,bounds.end)
		var section := root is WallSection
		if live and _authority:
			var radius := 1.45 if section else clampf(minf(bounds.size.x,bounds.size.z)*.5,2.,8.)
			_dust[id] = [root.to_global(Vector3(0,1.35,0)),radius,Time.get_ticks_msec(),1500 if section else 3800]
		if _demolition != null and age < _smoke_life(id):
			# Capture only the render meshes, before the collision and loot swap.
			_demolition.start(world,id,root.global_transform,bounds,local,section,site.art,live,age,_smoke_life(id))
	site.ruin.call(live)
	site.art = []

# Dust obscures acquisition, not ballistics. There is no new collision
# layer and a player can still fire through a cloud at a remembered target.
func obscured(a: Vector3, b: Vector3) -> bool:
	if _dust.is_empty() or a.distance_squared_to(b)<2.25:
		return false
	var now := Time.get_ticks_msec()
	for id in _dust.keys():
		var plume: Array = _dust[id]
		var t := float(now-plume[2])/float(plume[3])
		if t>=1.:
			_dust.erase(id)
			continue
		var radius: float = plume[1]*smoothstep(0.,.18,t)*(1.-smoothstep(.68,1.,t))
		var center: Vector3 = plume[0]
		var nearest := Geometry3D.get_closest_point_to_segment(center,a,b)
		if nearest.distance_squared_to(center)<radius*radius:
			return true
	return false

func _publish(send: Callable) -> void:
	if not _networked or not _authority or not world.net.is_connected:
		return
	for peer in _subscribers:
		if world.net.peer_alive(peer):
			send.call(peer)

@rpc("any_peer","reliable")
func _subscribe() -> void:
	var peer := multiplayer.get_remote_sender_id()
	if _authority and _networked and peer > 1 and world.net.players.has(peer):
		_subscribers[peer] = true
		_state.rpc_id(peer,_oldest_first(),ruined.keys(),shattered,_wear,landings,_active_smoke(),debris)

@rpc("authority","reliable")
func _state(list: Array, fallen: Array, panes := {}, worn := {}, supplies := {}, smoke := {}, scatter := {}) -> void:
	marks = list.filter(_valid)
	_wear = worn.duplicate()
	landings = supplies
	_next = 0
	_redraw()
	for id in fallen:
		_ruin(str(id),false,smoke.get(id,[]))
	_restore_debris(scatter)
	_restore_glass(panes)

@rpc("authority","reliable")
func _condition(id: String, amount: float) -> void:
	if not ruined.has(id):
		_wear[id] = amount

@rpc("authority","reliable")
func _scar(mark: Array) -> void:
	if _valid(mark):
		_place(mark)

@rpc("authority","reliable")
func _collapse(id: String, positions := {}, event := [], layout := PackedInt32Array()) -> void:
	if not positions.is_empty():
		landings[id] = positions
	_ruin(id,true,event,layout)

static func _valid(mark) -> bool:
	return mark is Array and mark.size() == 6 and mark[5] is String and mark[0] is Vector3 and mark[1] is Vector3 and mark[0].is_finite() \
		and absf(mark[1].length()-1.0) < .05 and is_finite(mark[2]) and mark[2] > 0 and mark[2] < 6 and int(mark[3]) in [0,1,2,3] and is_finite(mark[4])

func forget(peer: int) -> void:
	_subscribers.erase(peer)

func _oldest_first() -> Array:
	return marks if _next == 0 else marks.slice(_next)+marks.slice(0,_next)

func save_state() -> Dictionary:
	return {"marks":_oldest_first().map(func(m): return [m[0].x,m[0].y,m[0].z,m[1].x,m[1].y,m[1].z,snappedf(m[2],.01),m[3],snappedf(m[4],.01),m[5]]),
		"ruined":ruined.keys(),"wear":_wear.duplicate(),"glass":shattered.duplicate(true),"landings":landings.duplicate(true),
		"smoke":_active_smoke(),"debris":debris.duplicate()}

func restore_state(state: Dictionary) -> void:
	if not _authority:
		return
	marks.clear()
	_next = 0
	_wear.clear()
	landings = state.get("landings",{}).duplicate(true)
	for m in state.get("marks",[]):
		if m is Array and m.size() in [9,10]:
			var mark := [Vector3(m[0],m[1],m[2]),Vector3(m[3],m[4],m[5]).normalized(),float(m[6]),int(m[7]),float(m[8]),m[9] if m.size()==10 else ""]
			if _valid(mark) and marks.size() < CAPACITY:
				marks.append(mark)
	_redraw()
	var smoke = state.get("smoke",{})
	for id in state.get("ruined",[]):
		var event = smoke.get(id,[]) if smoke is Dictionary else []
		_ruin(str(id),false,event if event is Array else [])
	_restore_debris(state.get("debris",{}))
	if state.get("glass") is Dictionary:
		_restore_glass(state.glass)
	var worn = state.get("wear",{})
	if worn is Dictionary:
		for id in worn:
			if _sites.has(id) and not ruined.has(id) and is_finite(float(worn[id])):
				_wear[id] = float(worn[id])
