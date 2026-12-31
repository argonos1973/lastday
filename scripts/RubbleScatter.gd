extends RefCounted
## The host surveys the footprint once, before publishing the collapse. Only
## ground contacts travel over the wire; no physics nodes or art on the server.
const Bed = preload("res://scripts/RiverTerrain.gd")
const PIECES := ["Sillar","Ladrillo","Tabla"]
const BAY_COUNT := 6
const RUIN_COUNT := 17
const STRIDE := 7 # millimetres xyz, normal xz, yaw and scale in thousandths

static func survey(world, id: String, pose: Transform3D, bounds: AABB, hit: Vector3, bay: bool) -> PackedInt32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = id.hash()
	var outward := hit.slide(Vector3.UP).normalized()
	if outward.is_zero_approx():
		outward = Vector3.FORWARD
	var half := bounds.size*.5
	var layout := PackedInt32Array()
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	var probe := PhysicsRayQueryParameters3D.create(Vector3.ZERO,Vector3.DOWN,5)
	for i in PIECES.size()*(BAY_COUNT if bay else RUIN_COUNT):
		# Throw the wall out onto the street. The rest of the roof breaks
		# around the perimeter, most heavily on the side that gave way.
		var spread := 1.12 if bay or i%3 else PI
		var axis := (Vector3.LEFT if bay else outward).rotated(Vector3.UP,rng.randf_range(-spread,spread))
		var edge := minf(half.x/maxf(.001,absf(axis.x)),half.z/maxf(.001,absf(axis.z)))
		var distance: float = .65 + pow(rng.randf(),1.48)*(7. if bay else 12.)
		var at := pose*(axis*(edge+distance))
		at.y = world._placement_ground_y(at)
		probe.from = at+Vector3.UP*.56
		probe.to = at-Vector3.UP*.64
		var floor_hit := space.intersect_ray(probe)
		var normal := Vector3.UP
		if not floor_hit.is_empty() and floor_hit.collider is StaticBody3D and floor_hit.normal.y>.72 \
				and not floor_hit.collider.is_in_group("prop_collision"):
			at.y = floor_hit.position.y
			normal = floor_hit.normal
		# The dry walking slab is higher than the visible soil. Conversely
		# the asphalt in Ciudad sits 4 cm above the flush road collider.
		if world.CoverSurface.mainland(at) and at.y>=0. and at.y<=Bed.DRY_HEIGHT+.001:
			if world.CityExpansion.on_city_road(at,0.,world._south_road_end()):
				at.y = .04
			elif not world._is_on_road(at):
				at.y = world._relief_height(at,Bed.dry_surface(Vector2(at.x,at.z),world.MAP_EXTENT))
		var size := rng.randf_range(.4,1.05 if bay else 1.42)
		layout.append_array(PackedInt32Array([roundi(at.x*1000.),roundi(at.y*1000.),roundi(at.z*1000.),
			roundi(normal.x*1000.),roundi(normal.z*1000.),rng.randi_range(-3141,3141),roundi(size*1000.)]))
	return layout

static func contact(layout: PackedInt32Array, index: int) -> Transform3D:
	var i := index*STRIDE
	var point := Vector3(layout[i],layout[i+1],layout[i+2])*.001
	var up := Vector3(layout[i+3],0.,layout[i+4])*.001
	up.y = sqrt(maxf(0.,1.-up.length_squared()))
	var basis := Basis(Quaternion(Vector3.UP,up.normalized()))*Basis(Vector3.UP,layout[i+5]*.001)
	return Transform3D(basis.scaled(Vector3.ONE*(layout[i+6]*.001)),point)

static func from_save(raw) -> PackedInt32Array:
	if not (raw is Array or raw is PackedInt32Array) or raw.size() not in [
			STRIDE*PIECES.size()*BAY_COUNT, STRIDE*PIECES.size()*RUIN_COUNT]:
		return PackedInt32Array()
	if raw is Array and not raw.all(func(n): return (n is int or n is float) and is_finite(n)):
		return PackedInt32Array()
	var layout := PackedInt32Array(raw)
	for i in range(0,layout.size(),STRIDE):
		if absi(layout[i])>8000000 or absi(layout[i+1])>1000000 or absi(layout[i+2])>8000000 \
				or absi(layout[i+3])>1000 or absi(layout[i+4])>1000 or layout[i+6]<1 or layout[i+6]>2000:
			return PackedInt32Array()
	return layout
