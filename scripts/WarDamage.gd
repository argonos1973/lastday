extends Node3D
## Lasting cannon scars, collapsed buildings and shattered windows.
## Clients subscribe once their world exists and only draw what they are told.
const CAPACITY := 400
const Buildings = preload("res://scripts/BuildingDamage.gd")
const ROUND_DAMAGE := Buildings.ROUND_DAMAGE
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
const Stores = preload("res://scripts/CannonStores.gd")
const Strike = preload("res://scripts/CannonStrike.gd")
var buildings := Buildings.new()
var magazines := Stores.new()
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
var _exposed: Array[WallSection] = []
var _pending_moves := {}
signal map_changed

func _ready() -> void:
	world = get_parent()
	_networked = world.get("net") != null and SaveGameHooks.is_multiplayer_world(world)
	_authority = not _networked or world.net.is_host
	if not OS.has_feature("dedicated_server") and (world.get("net") == null or not world.net.is_dedicated_server):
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

## The site keeps its own colliders and furniture for the next repair.
func register(id: String, root: Node3D, strength: float, on_ruin: Callable, art := []) -> void:
	_sites[id] = {"root":root,"strength":strength,"ruin":on_ruin,"art":art,"applied":false,"sections":{}}
	root.set_meta(&"war_site",id)
	if not assembling and ruined.has(id):
		_apply_ruin(id,false)

func finish_map() -> void:
	# A joining peer can receive the snapshot before the doors, furnishings
	# and supply sockets have been installed. Swap complete lots just once.
	assembling = false
	for id in ruined.keys():
		_apply_ruin(id,false)
	map_changed.emit()

# Player drops arrive in the buffered world snapshot, after the fixed lots
# and shelves. Apply the newest positions only to pickups that still exist.
func finish_pickups() -> void:
	if _authority:
		return
	for positions in landings.values():
		_pending_moves.merge(positions,true)
	Ruin.move_items(world,_pending_moves)
	_pending_moves.clear()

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

func village(id: String, key: String, body: StaticBody3D, blockers: Array, rooms: Dictionary,
		intact: Node3D, rubble: Node3D) -> void:
	var site := Ruin.new()
	var lot: Dictionary = Ruin.Village.LAYOUT.get_meta("lots")[key]
	site.setup(id,body.global_transform,lot.room.size,key,[],blockers,null)
	add_child(site)
	site.village(body,rooms,intact,rubble,lot.room)
	body.set_meta(&"war_site",id)
	register(id,site,lot.strength,site.collapse,[intact] if intact else [])

## Visual kits can be installed after the corresponding collision-only shell.
func attach(id: String, part: Node3D) -> void:
	if _sites.has(id):
		var lot: Ruin = _sites[id].root
		lot.attach(part)
		if _sites[id].applied:
			lot.park(part,world)

func in_ruins(point: Vector3) -> bool:
	for site in _ruins:
		if site.contains(point):
			return true
	return false

func open_roof(point: Vector3) -> bool:
	for roof in _exposed:
		if roof.exposed(point):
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

func shot_near_repairs(origin: Vector3, direction: Vector3, reach: float) -> bool:
	for key in buildings.repairs:
		var id := buildings.owner(key)
		if not _sites.has(id):
			continue
		var lot: Ruin = _sites[id].root
		var closest := Geometry3D.get_closest_point_to_segment(lot.global_position,origin,origin+direction*reach)
		if Buildings.near(lot,closest):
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
	buildings.begin(id+Buildings.GLASS,_now())
	combat_at(point)
	_break_pane(id,index,local,direction,face)
	_publish(func(peer): _break_pane.rpc_id(peer,id,index,local,direction,face))
	Strike.save_soon(world)

@rpc("authority","reliable")
func _break_pane(id: String, index: int, local: Vector3, direction: Vector3, face: int) -> void:
	var gone: Array = shattered.get_or_add(id,[])
	if index in gone:
		return
	gone.append(index)
	map_changed.emit()
	# The subscription can precede this building on a loading client.
	var glass: WindowGlass = glazing.get(id)
	if is_instance_valid(glass):
		glass.apply([index])
		if _canvas!=null:
			glass.play_break(world,index,local,direction,face)

func _restore_glass(state: Dictionary) -> void:
	for id in state:
		if not id is String or not state[id] is Array or ruined.has(id) or ruined.has(buildings.owner(id)):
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
				if not ruined.has(str(bay.name)) and bay.takes_hit(point,normal):
					return bay.get_meta(&"war_site")
		if node.has_meta(&"war_lots"):
			for lot: Ruin in node.get_meta(&"war_lots"):
				if lot.contains(point):
					return lot.get_meta(&"war_site")
		if node.has_meta(&"war_site"):
			return node.get_meta(&"war_site")
		node = node.get_parent()
	return ""

func strike(collider: Node3D, point: Vector3, normal: Vector3, travel := Vector3.ZERO) -> void:
	if not _authority or not is_instance_valid(collider) or not collider.is_inside_tree() \
			or not point.is_finite() or not normal.is_finite():
		return
	combat_at(point)
	if collider is WindowGlass:
		return # The glass contact has already been resolved, never a column hit.
	var id := _site_of(collider,point,normal)
	if ruined.has(id):
		return
	if not id.is_empty():
		var site: Node3D = _sites.get(id,{}).get("root")
		if site is WallSection:
			if site.bit in [WallSection.LOWER,WallSection.UPPER]:
				wear(site.building_id,ROUND_DAMAGE,point)
			if ruined.has(site.building_id):
				return
		if site is Ruin and not _bearing_hit(site,collider,point,normal,travel):
			buildings.begin(id,_now())
		else:
			wear(id,ROUND_DAMAGE,point)
		if ruined.has(id):
			return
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

func _bearing_hit(lot: Ruin, collider: Node3D, point: Vector3, normal: Vector3, travel := Vector3.ZERO) -> bool:
	if collider is Door or absf(normal.dot(lot.global_basis.y))>.65:
		return false
	# Keep the real impact (and any local damage) inside the house, but
	# don't give a gun firing through its own breach a second load path.
	for suffix in ["_breach","_upper"]:
		var bay: String = str(lot.name)+suffix
		if ruined.has(bay) and _sites.has(bay) and _sites[bay].root.entered_through(point,travel):
			return false
	var p := (lot.to_local(point)-lot.bounds.get_center())/lot.bounds.size
	# The central stairwells, furnishings and light room partitions are
	# not load-bearing. Narrow masts have a smaller core than houses.
	var inset := .065 if lot.bounds.size.y>lot.bounds.size.x*1.5 else .32
	return maxf(absf(p.x),absf(p.z))>=inset

func wear(id: String, amount: float, point := Vector3.INF) -> void:
	if not _authority or ruined.has(id) or not _sites.has(id) or not is_finite(amount) or amount<=0:
		return
	var root: Node3D = _sites[id].root
	var strength: float = _sites[id].strength
	var failed := false
	if root is Ruin:
		failed = buildings.weaken(id,root,strength,amount,point)
		_wear[id] = buildings.supports[id].reduce(func(a,b): return a+b,0.)
		failed = failed and buildings.room_for(id,ruined)
	else:
		_wear[id] = float(_wear.get(id,0.0))+amount
		failed = _wear[id]>=strength
	buildings.begin(id,_now())
	if failed:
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
		_publish(func(peer): _condition.rpc_id(peer,id,_wear[id],buildings.supports.get(id,[])))
		map_changed.emit()
	Strike.save_soon(world)

## A wreck beside a house weakens it like a short burst.
func blast(point: Vector3, radius: float) -> void:
	if not _authority or not point.is_finite():
		return
	combat_at(point)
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

func combat_at(point: Vector3) -> void:
	if _authority and not buildings.repairs.is_empty():
		buildings.fighting(_sites,point,_now())

func stock(depot: String) -> int:
	return magazines.available(depot,_now())

func rearm(depot: String, rounds: int) -> int:
	if not _authority:
		return 0
	var count := magazines.draw(depot,rounds,_now())
	if count>0:
		_publish(func(peer): _stock.rpc_id(peer,depot,magazines.stores[depot]))
		Strike.save_soon(world)
	return count

@rpc("authority","reliable")
func _stock(depot: String, entry: Array) -> void:
	magazines.stores[depot] = entry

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
				if root is Ruin:
					body.set_meta("saved_sleeping",false)
					if world.net!=null and world.net.players.has(peer):
						world.net.players[peer].sleeping = false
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
	if not mark[5].is_empty():
		map_changed.emit()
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
	for suffix in Buildings.SECTIONS:
		if id.ends_with(suffix):
			return BREACH_SMOKE
	return RUIN_SMOKE

# Replicate the ignition, not a particle stream. A late observer only sees
# what is still burning; old saves without timestamps have cold ruins.
func _active_smoke() -> Dictionary:
	var now := _now()
	for id: String in _ignitions.keys():
		if now-_ignitions[id][3] >= _smoke_life(id):
			_ignitions.erase(id)
	return _ignitions.duplicate(true)

func _ruin(id: String, live: bool, event := [], layout := PackedInt32Array()) -> void:
	if ruined.has(id) or ruined.has(buildings.owner(id)):
		return
	var age := INF
	if event.size()==4 and event.all(func(n): return (n is float or n is int) and is_finite(n)):
		age = _now()-float(event[3])
		if age > -5. and age < _smoke_life(id):
			_ignitions[id] = event
	ruined[id] = true
	_wear.erase(id)
	buildings.supports.erase(id)
	if buildings.districts.has(id):
		_absorb_sections(id)
	live = live and age> -5. and age<.75
	if not layout.is_empty():
		var origin := Vector3(event[0],event[1],event[2]) if live and not assembling else Vector3.INF
		_keep_debris(id,layout,origin,maxf(0.,age))
	if not assembling:
		_apply_ruin(id,live)
	map_changed.emit()

# A collapse supersedes every section immediately, even if both the fall
# and the repair arrive before the client has installed the first wall.
func _absorb_sections(id: String) -> void:
	var removed := [id]
	for suffix in Buildings.SECTIONS:
		var bay: String = id+suffix
		removed.append(bay)
		_wear.erase(bay)
		ruined.erase(bay)
		buildings.forget(bay)
		_ignitions.erase(bay)
		_dust.erase(bay)
		if _demolition:
			_demolition.extinguish(bay)
	_erase_marks(removed)
	for key: String in shattered.keys():
		if buildings.owner(key)==id:
			_mend_glass(key)

func _keep_debris(id: String, layout: PackedInt32Array, origin := Vector3.INF, age := 0.) -> void:
	if layout.is_empty() or debris.has(id):
		return
	var phase: int = buildings.stages.get(buildings.owner(id),0)
	if phase>=2:
		return
	debris[id] = layout
	if _demolition != null:
		_demolition.scatter(id,layout,_sites.get(id,{}).get("root"),origin,age)
		if phase==1:
			_demolition.thin(id)

func _restore_debris(saved) -> void:
	if not saved is Dictionary:
		return
	for id in saved:
		if id is String and (ruined.has(id) or ruined.has(buildings.owner(id))):
			_keep_debris(id,Scatter.from_save(saved[id]))

# The collapse RPC can overtake the lot's construction on a joining client.
# Remove its marks when the real wall exists, even on a silent restore.
func _apply_ruin(id: String, live: bool) -> void:
	var site: Dictionary = _sites.get(id,{})
	if site.is_empty() or site.applied or not is_instance_valid(site.root):
		return
	site.applied = true
	var root: Node3D = site.root
	if root is Ruin:
		_ruins.append(root)
		for suffix in Buildings.SECTIONS:
			var bay: String = id+suffix
			if _sites.has(bay):
				site.sections[bay] = _sites[bay]
				_sites.erase(bay)
	else:
		if root is WallSection and root.bit==WallSection.ROOF:
			_exposed.append(root)
		_erase_marks([id],root)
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
	if root is Ruin:
		# The animation has captured the broken facade. Park the original
		# clean shell so the next cycle cannot inherit any of its holes.
		for bay in site.sections.values():
			if bay.applied:
				_exposed.erase(bay.root)
				bay.root.repair(world)
				bay.applied = false
	site.ruin.call(live)
	if root is Ruin and buildings.stages.has(id):
		_stage(id,buildings.stages[id])

func _erase_marks(ids: Array, section: Node3D = null) -> void:
	marks = _oldest_first().filter(func(mark):
		return mark[5] not in ids and not (section is WallSection and mark[5]==section.building_id and
			section.takes_hit(mark[0],mark[1])))
	_next = 0
	_redraw()

func _mend_glass(id: String) -> void:
	shattered.erase(id)
	buildings.forget(id+Buildings.GLASS)
	if is_instance_valid(glazing.get(id)):
		glazing[id].repair()

func recover(now: float) -> bool:
	if not _authority or assembling:
		return false
	var changed := false
	var cleared := {}
	for key: String in buildings.repairs.keys():
		var id := buildings.owner(key)
		if not _sites.has(id) or not buildings.repairs.has(key):
			continue
		var fraction: float = (now-buildings.repairs[key])/buildings.duration(key,ruined)
		var lot: Ruin = _sites[id].root
		var phase := clampi(floori(fraction*4),0,4) if key==id and ruined.has(id) else (4 if fraction>=1 else 0)
		if phase<=int(buildings.stages.get(id,0)):
			continue
		if not cleared.has(id):
			cleared[id] = buildings.safe(world,lot,now)
		if not cleared[id]:
			continue
		var positions := {}
		# Survey before the scaffold, roof or original walls can obstruct
		# pickups. Publish the chosen positions along with the geometry.
		if phase>=2 and ruined.has(key) and not lot.repair_positions(world,_sites[key].root,positions,phase==4):
			continue
		if phase<4:
			_stage(id,phase,positions)
			_publish(func(peer): _stage.rpc_id(peer,id,phase,positions))
		else:
			_repair(key,positions)
			_publish(func(peer): _repair.rpc_id(peer,key,positions))
		changed = true
	return changed

@rpc("authority","reliable")
func _stage(id: String, phase: int, positions := {}) -> void:
	if not ruined.has(id):
		return
	buildings.stages[id] = phase
	if not positions.is_empty():
		landings.get_or_add(id,{}).merge(positions,true)
		if not assembling:
			Ruin.move_items(world,positions)
	var site: Dictionary = _sites.get(id,{})
	if not assembling and site.get("applied",false):
		site.root.rebuild(phase)
	for suffix in [""]+Buildings.SECTIONS:
		var key: String = id+suffix
		_ignitions.erase(key)
		_dust.erase(key)
		if phase>=2:
			debris.erase(key)
		if _demolition:
			if phase==1:
				_demolition.thin(key)
			else:
				_demolition.clear_site(key)
	map_changed.emit()

@rpc("authority","reliable")
func _repair(key: String, positions: Dictionary) -> void:
	if key.ends_with(Buildings.GLASS):
		_mend_glass(key.trim_suffix(Buildings.GLASS))
		map_changed.emit()
		return
	buildings.forget(key)
	_wear.erase(key)
	_erase_marks([key])
	if ruined.erase(key):
		if not _authority and not world._world_resources_ready:
			# A previous stage may already have moved a bag out of the lot,
			# so the final repair packet only lists the returning stock.
			_pending_moves.merge(landings.get(key,{}),true)
			_pending_moves.merge(positions,true)
		if not assembling:
			Ruin.move_items(world,positions)
		var site: Dictionary = _sites.get(key,{})
		if site.get("applied",false):
			site.applied = false
			if site.root is Ruin:
				_ruins.erase(site.root)
				_sites.merge(site.sections)
				site.sections.clear()
				site.root.restore()
			else:
				_exposed.erase(site.root)
				site.root.repair(world)
		landings.erase(key)
		var removed := [key]
		if buildings.districts.has(key):
			for suffix in Buildings.SECTIONS:
				removed.append(key+suffix)
		for id in removed:
			debris.erase(id)
			_ignitions.erase(id)
			_dust.erase(id)
			if _demolition:
				_demolition.clear_site(id)
	map_changed.emit()

func map_lots() -> Array:
	var status := {}
	for key in _wear:
		status[buildings.owner(key)] = Buildings.Status.DAMAGED
	for key in shattered:
		status[buildings.owner(key)] = Buildings.Status.DAMAGED
	for mark in marks:
		if not mark[5].is_empty():
			status[buildings.owner(mark[5])] = Buildings.Status.DAMAGED
	for key in ruined:
		var id := buildings.owner(key)
		status[id] = Buildings.Status.PARTIAL if key!=id else (
			Buildings.Status.REBUILDING if buildings.stages.has(id) else Buildings.Status.FALLEN)
	var lots := []
	for id in buildings.districts:
		if _sites.has(id):
			var p: Vector3 = _sites[id].root.global_position
			lots.append([id,snappedf(p.x,.1),snappedf(p.z,.1),status.get(id,Buildings.Status.INTACT),buildings.stages.get(id,0)])
	return lots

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
		_state.rpc_id(peer,_oldest_first(),ruined.keys(),shattered,_wear,landings,_active_smoke(),debris,
			buildings.stages,buildings.supports,magazines.stores)

@rpc("authority","reliable")
func _state(list: Array, fallen: Array, panes := {}, worn := {}, supplies := {}, smoke := {}, scatter := {},
		stages := {}, supports := {}, stores := {}) -> void:
	marks = list.filter(_valid)
	_wear = worn.duplicate()
	buildings.stages = stages
	buildings.supports = supports
	magazines.restore(stores)
	landings = supplies
	_next = 0
	_redraw()
	for id in fallen:
		_ruin(str(id),false,smoke.get(id,[]))
	_restore_debris(scatter)
	_restore_glass(panes)
	map_changed.emit()

@rpc("authority","reliable")
func _condition(id: String, amount: float, paths := []) -> void:
	if not ruined.has(id):
		_wear[id] = amount
		if not paths.is_empty():
			buildings.supports[id] = paths
		map_changed.emit()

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
		"smoke":_active_smoke(),"debris":debris.duplicate(),"supports":buildings.supports.duplicate(true),
		"repairs":buildings.repairs.duplicate(),"stages":buildings.stages.duplicate(),
		"combat":buildings.combat.duplicate(),"magazines":magazines.stores.duplicate(true)}

func restore_state(state: Dictionary) -> void:
	if not _authority:
		return
	marks.clear()
	_next = 0
	_wear.clear()
	magazines.restore(state.get("magazines",{}))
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
	var paths = state.get("supports",{})
	if worn is Dictionary:
		for id in worn:
			if _sites.has(id) and not ruined.has(id) and is_finite(float(worn[id])):
				_wear[id] = float(worn[id])
				if _sites[id].root is Ruin:
					buildings.load_paths(id,_sites[id].strength,_wear[id],paths.get(id) if paths is Dictionary else null)
	# Old saves had no deadlines. Give existing damage a full first cycle;
	# never regenerate an old world underneath the people loading into it.
	var now := _now()
	var jobs := ruined.keys()+_wear.keys()
	for key in shattered:
		jobs.append(key+Buildings.GLASS)
	for mark in marks:
		if _sites.has(mark[5]):
			jobs.append(mark[5])
	for key in jobs:
		var id := buildings.owner(key)
		if not _sites.has(id):
			continue
		buildings.begin(key,_stamp(state.get("repairs"),key,now))
		var last := _stamp(state.get("combat"),id,0.)
		if last>0.:
			buildings.combat[id] = last
		if key==id and ruined.has(id) and state.get("stages") is Dictionary:
			var phase := clampi(int(state.stages.get(id,0)),0,3)
			if phase>0:
				_stage(id,phase)
	map_changed.emit()

static func _stamp(data, id: String, fallback: float) -> float:
	var value = data.get(id) if data is Dictionary else null
	return float(value) if (value is float or value is int) and is_finite(value) and value>0 else fallback
