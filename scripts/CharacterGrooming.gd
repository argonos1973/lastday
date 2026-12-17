extends RefCounted

# Lista ordenada de peinados disponibles para personajes y selector.
const STYLES := ["buzz", "crop", "short", "medium", "ponytail", "long"]

const STYLE_LABELS := {
	"buzz": "Rapado",
	"crop": "Corto",
	"short": "Clásico",
	"medium": "Raya atrás",
	"ponytail": "Coleta",
	"long": "Pelo largo",
}

const BEARD_LABELS := [
	"Sin barba",
	"Barba de 3 días",
	"Barba corta",
	"Barba poblada",
	"Barba larga",
]

# Styles are deterministic by character identity, including existing saves.
static func style_for(identity: String) -> String:
	var clean := identity.strip_edges().to_lower()
	if clean.contains("|"):
		var parts := clean.split("|", false)
		if parts.size() >= 2:
			var sub := parts[1].split(":", false)[0].strip_edges()
			if sub in STYLES:
				return sub
		clean = parts[0].strip_edges()
	elif clean.contains(":"):
		clean = clean.split(":", false)[0].strip_edges()
	if clean in STYLES:
		return clean
	match clean:
		"laura", "luis":
			return "long"
		"marc":
			return "medium"
		"elena", "edu":
			return "ponytail"
		"soldado":
			return "buzz"
		"dris":
			return "crop"
	return "short"

static func stage_from_identity(identity: String, fallback_seconds: float = 0.0) -> int:
	if identity.contains(":"):
		var tail := identity.substr(identity.rfind(":") + 1).strip_edges()
		if tail.is_valid_int():
			return clampi(int(tail), 0, 4)
	return beard_stage(fallback_seconds)

static func base_name_from_identity(identity: String) -> String:
	var s := identity.strip_edges()
	if s.contains("|"):
		return s.split("|", false)[0].strip_edges()
	if s.contains(":"):
		return s.split(":", false)[0].strip_edges()
	return s

static func encode_identity(base_name: String, style: String, stage: int) -> String:
	var clean_base := base_name_from_identity(base_name).replace("|", "").replace(":", "").strip_edges()
	if clean_base.is_empty():
		clean_base = "Remy"
	var clean_style := style_for(style if not style.is_empty() else clean_base)
	return "%s|%s:%d" % [clean_base, clean_style, clampi(stage, 0, 4)]

# Crecimiento progresivo de barba con el tiempo sobrevivido:
# 0: < 1 h | 1: 1–3 h | 2: 3–6 h | 3: 6–12 h | 4: > 12 h
static func beard_stage(seconds: float) -> int:
	if seconds >= 43200.0:
		return 4
	if seconds >= 21600.0:
		return 3
	if seconds >= 10800.0:
		return 2
	if seconds >= 3600.0:
		return 1
	return 0

static func _find_head_source(model: Node3D) -> MeshInstance3D:
	var head := model.find_child("HeadMesh", true, false) as MeshInstance3D
	if head != null and head.mesh != null:
		return head
	var body := model.find_child("Body", true, false) as MeshInstance3D
	if body != null and body.mesh != null:
		return body
	return null

const HAIR_SHADER := "res://shaders/groom_hair.gdshader"
const BUZZ_SHADER := "res://shaders/groom_buzz.gdshader"
const BEARD_SHADER := "res://shaders/groom_beard.gdshader"
const STRANDS := "res://assets/characters/Remy_Remy_alpha_0.png"
const CACHE_KEY := &"_grooming_surfaces"
static var _grain: Texture2D

static func _grain_texture() -> Texture2D:
	if _grain == null:
		# Four follicles per random word, single channel, filtered in the
		# distance. Shared by all the haircuts and beard growth stages.
		var bytes := PackedByteArray()
		bytes.resize(128*128)
		var rng := RandomNumberGenerator.new()
		rng.seed = 71023
		for i in range(0, bytes.size(), 4):
			bytes.encode_u32(i, rng.randi())
		var image := Image.create_from_data(128, 128, false, Image.FORMAT_R8, bytes)
		image.generate_mipmaps()
		_grain = ImageTexture.create_from_image(image)
	return _grain

static func _invalidate(reference: WeakRef) -> void:
	var source := reference.get_ref() as Mesh
	if source != null:
		source.remove_meta(CACHE_KEY)

static func _surfaces(source: Mesh) -> Dictionary:
	# A duplicate inherits metadata but may carry a different face shape or
	# skeleton. Never put the source itself in this cache (reference cycle).
	var cache: Dictionary = source.get_meta(CACHE_KEY, {})
	if cache.get("owner", 0) != source.get_instance_id():
		cache = {"owner": source.get_instance_id()}
		source.set_meta(CACHE_KEY, cache)
		source.changed.connect(_invalidate.bind(weakref(source)), CONNECT_ONE_SHOT)
	return cache

static func _material(shader_path: String, color: Color, stage := 0) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(shader_path)
	var pigment := Color(
		clampf(color.r * 0.45 + 0.121, 0.07, 0.64),
		clampf(color.g * 0.49 + 0.105, 0.06, 0.64),
		clampf(color.b * 0.58 + 0.095, 0.05, 0.69))
	# Compress the highlights for pale and copper hair in direct sunlight.
	var highlight := smoothstep(0.35, 0.76, color.r)
	var ash := (pigment.r + pigment.g + pigment.b) / 3.0
	pigment = pigment.lerp(Color(ash, ash, ash), highlight * 0.24).darkened(highlight * 0.035)
	pigment.r += 0.023 * highlight
	mat.set_shader_parameter("pigment", pigment)
	mat.set_shader_parameter("grain", _grain_texture())
	if shader_path == HAIR_SHADER:
		mat.set_shader_parameter("locks", MaterialFactory.load_texture(STRANDS))
	elif shader_path == BEARD_SHADER:
		mat.set_shader_parameter("density", [0.0, 0.58, 0.89, 0.98, 1.0][stage])
		mat.set_shader_parameter("length_factor", [0.0, 0.0, 0.5, 0.78, 1.0][stage])
	return mat

static func apply(model: Node3D, style: String, color: Color, stage: int) -> void:
	if model == null:
		return
	var head := _find_head_source(model)
	if head == null or head.mesh == null:
		return
	var resolved_style := style_for(style)
	stage = clampi(stage, 0, 4)
	var key := "%s:%d:%s:%d" % [resolved_style, stage, color.to_html(), head.mesh.get_instance_id()]
	if model.get_meta("grooming_key", "") == key:
		return
	model.set_meta("grooming_key", key)
	MaterialFactory.character_face_detail(model)
	var hair := model.find_child("Hair", true, false) as MeshInstance3D
	if hair != null and hair.mesh != null:
		if not hair.has_meta("grooming_original"):
			hair.set_meta("grooming_original", hair.get_meta("headwear_original_mesh", hair.mesh))
		var original: Mesh = hair.get_meta("grooming_original")
		var scalp := resolved_style == "buzz"
		var styled := original
		var cuts := _surfaces(head.mesh if scalp else original)
		if not cuts.has(resolved_style):
			cuts[resolved_style] = _build_facial_hair(head.mesh, 0) if scalp else _build_styled_hair_mesh(original, resolved_style)
		styled = cuts[resolved_style]
		if styled.get_surface_count() == 0:
			styled = original
			scalp = false
		if hair.has_meta("headwear_original_mesh"):
			hair.set_meta("headwear_original_mesh", styled)
		else:
			hair.mesh = styled
		var shader_path := BUZZ_SHADER if scalp else HAIR_SHADER
		var material := hair.material_override as ShaderMaterial
		if material == null or material.shader == null or material.shader.resource_path != shader_path or hair.get_meta("grooming_color", Color.TRANSPARENT) != color:
			hair.material_override = _material(shader_path, color)
			hair.set_meta("grooming_color", color)

	var beard := model.find_child("GrowingBeard", true, false) as MeshInstance3D
	if beard == null:
		beard = MeshInstance3D.new()
		beard.name = "GrowingBeard"
		head.get_parent().add_child(beard)
	beard.transform = head.transform
	beard.skin = head.skin
	beard.skeleton = head.skeleton
	# The balaclava owns visibility until removed, even on a growth tick.
	if beard.has_meta("headwear_original_visible"):
		beard.set_meta("headwear_original_visible", stage > 0)
		beard.visible = false
	else:
		beard.visible = stage > 0
	if stage <= 0:
		return
	var cache := _surfaces(head.mesh)
	if not cache.has(stage):
		cache[stage] = _build_facial_hair(head.mesh, stage)
	if beard.mesh != cache[stage] or beard.get_meta("grooming_color", Color.TRANSPARENT) != color:
		beard.mesh = cache[stage]
		beard.material_override = _material(BEARD_SHADER, color, stage)
		beard.set_meta("grooming_color", color)

static func _build_styled_hair_mesh(original: Mesh, style: String) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var box := original.get_aabb()
	var cx := box.get_center().x
	var surfaces := preload("res://scripts/HeadwearFit.gd")._surface_arrays(original)
	for surface in range(original.get_surface_count()):
		var arrays: Array = surfaces[surface].duplicate()
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX].duplicate()
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL].duplicate() if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		if surface == 0:
			_append_fringe(points, normals, arrays)
		for i in range(points.size() if style != "short" else 0):
			var v := points[i]
			var h := clampf((v.y - box.position.y) / maxf(box.size.y, 0.001), 0.0, 1.0)
			var back := clampf((box.get_center().z - v.z) / maxf(box.size.z * 0.42, 0.001), 0.0, 1.0)
			var front := clampf((v.z - box.get_center().z) / maxf(box.size.z * 0.38, 0.001), 0.0, 1.0)
			var side := clampf(absf(v.x - cx) / maxf(box.size.x * 0.35, 0.001), 0.0, 1.0)
			var fringe := smoothstep(0.048, 0.19, v.z) * (1.0-smoothstep(3.535,3.737,v.y))
			var pivot := Vector3(cx, 3.502, 0.018)
			match style:
				"crop":
					# Rotate around the skull instead of flattening the fringe.
					v = pivot + (v-pivot).rotated(Vector3.RIGHT, -0.36*fringe)
					v.y -= 0.018*smoothstep(3.64,3.76,v.y)
					if v.y < 3.49:
						v.y = lerpf(v.y, 3.49, 0.38)
					v.x = cx + (v.x - cx) * lerpf(0.86, 0.95, h)
					if back > 0.2 and v.y < 3.46:
						v.y = lerpf(v.y, 3.46, 0.65)
						v.z += 0.022 * back * (1.0 - h)
				"medium":
					v = pivot + (v-pivot).rotated(Vector3.RIGHT, -0.22*fringe).rotated(Vector3.UP, 0.39*fringe)
					v.y -= 0.14 * pow(1.0 - h, 1.45) * back
					v.x = cx + (v.x - cx) * (1.06 + 0.05 * (1.0 - h))
				"ponytail":
					v = pivot + (v-pivot).rotated(Vector3.RIGHT, -0.48*fringe)
					v.x = cx + (v.x - cx) * lerpf(0.87, 0.95, h)
					if back > 0.25 and v.y < 3.46:
						var gather := back * clampf((3.48 - v.y) / 0.24, 0.0, 1.0)
						v.x = lerpf(v.x, cx, 0.58 * gather)
						v.y = lerpf(v.y, 3.43, 0.48 * gather)
						v.z -= 0.025 * gather
				"long":
					# Melena larga hasta los hombros y espalda alta
					var part := smoothstep(-0.06,0.07,v.x-cx) * 2.0 - 1.0
					v = pivot + (v-pivot).rotated(Vector3.RIGHT, -0.085*fringe).rotated(Vector3.UP, 0.17*fringe*part)
					var drape := maxf(back, side * 0.82 * (1.0 - front * 0.65))
					var low := pow(1.0 - h, 1.32)
					v.y -= 0.34 * low * drape
					v.x = cx + (v.x - cx) * (1.05 + 0.24 * low * drape)
					if back > 0.2:
						v.z -= 0.065 * low * back
			points[i] = v
		if style == "ponytail" and surface == 0:
			_append_ponytail_geometry(points, normals, arrays, cx)
		arrays[Mesh.ARRAY_VERTEX] = points
		if not normals.is_empty():
			arrays[Mesh.ARRAY_NORMAL] = normals
		# Only the diffuse normals are needed by the strand shader.
		arrays[Mesh.ARRAY_TANGENT] = null
		if style != "short":
			var deformed := ArrayMesh.new()
			deformed.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			var st := SurfaceTool.new()
			st.create_from(deformed, 0)
			st.generate_normals()
			arrays = st.commit_to_arrays()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if mesh.get_surface_count() > surface:
			mesh.surface_set_material(surface, original.surface_get_material(surface))
	return mesh

static func _append_fringe(points: PackedVector3Array, normals: PackedVector3Array, arrays: Array) -> void:
	# Remy's front curl folds back on itself, leaving a round bald spot.
	# Three overlapping swept cards follow the crown beneath the curl.
	if points.is_empty() or arrays[Mesh.ARRAY_INDEX] == null or arrays[Mesh.ARRAY_TEX_UV] == null or normals.is_empty():
		return
	var top := 0
	for i in points.size():
		if points[i].y > points[top].y:
			top = i
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV].duplicate()
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX].duplicate()
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES].duplicate() if arrays[Mesh.ARRAY_BONES] != null else PackedInt32Array()
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS].duplicate() if arrays[Mesh.ARRAY_WEIGHTS] != null else PackedFloat32Array()
	var stride := bones.size()/points.size()
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR].duplicate() if arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()
	var uv2s: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2].duplicate() if arrays[Mesh.ARRAY_TEX_UV2] != null else PackedVector2Array()
	for layer in 3:
		for row in 6:
			var t := row / 5.0
			var y := 3.682 - (0.13 + 0.006*layer)*t
			var mid := -0.009 + 0.028*layer + 0.025*sin(t*PI) - t*0.019
			var half_width := 0.039 - 0.018*t*t
			var first := points.size()
			for side: float in [-1,1]:
				var x := mid + side*half_width
				var z := 0.256 - 4.65*pow(y-3.568,2) - 1.94*pow(x-0.009,2) - layer*0.002
				points.append(Vector3(x,y,z))
				normals.append(Vector3((x-0.009)*4.0, (y-3.567)*6.0, 1.0).normalized())
				uvs.append(Vector2(0.13 + side*0.068, 0.105 + 0.78*t))
				if not colors.is_empty():
					colors.append(colors[top])
				if not uv2s.is_empty():
					uv2s.append(uv2s[top])
				for k in stride:
					bones.append(bones[top*stride+k])
					weights.append(weights[top*stride+k])
			if row > 0:
				indices.append_array(PackedInt32Array([first-2,first-1,first,first,first-1,first+1]))
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	if not colors.is_empty():
		arrays[Mesh.ARRAY_COLOR] = colors
	if not uv2s.is_empty():
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	if stride > 0:
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights

static func _append_ponytail_geometry(points: PackedVector3Array, normals: PackedVector3Array, arrays: Array, cx: float) -> void:
	var old_count := points.size()
	if old_count == 0:
		return
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV].duplicate() if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR].duplicate() if arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()
	var uv2s: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2].duplicate() if arrays[Mesh.ARRAY_TEX_UV2] != null else PackedVector2Array()
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES].duplicate() if arrays[Mesh.ARRAY_BONES] != null else PackedInt32Array()
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS].duplicate() if arrays[Mesh.ARRAY_WEIGHTS] != null else PackedFloat32Array()
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX].duplicate() if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if indices.is_empty():
		for idx in range(old_count):
			indices.append(idx)
	var bone_stride := int(bones.size() / old_count) if not bones.is_empty() else 0
	var ref_vi := 0
	var best_y := -999.0
	for i in range(old_count):
		if points[i].y > best_y:
			best_y = points[i].y
			ref_vi = i

	# Three overlapping locks with a common tie and uneven tips rather than
	# one rigid cone. 166 triangles including the tie, all on the crown.
	const RINGS := 6
	const SIDES := 5
	for lock: float in [-1.0, 0.0, 1.0]:
		var base_idx := points.size()
		for r in RINGS:
			var t := float(r) / (RINGS-1)
			var spread := 0.011 + 0.028 * sin(t*2.49)
			var center := Vector3(
				cx + lock*spread + sin(t*5.7 + lock*0.9)*t*0.012,
				3.492 - (0.405 - 0.045*absf(lock) + lock*0.011) * t,
				-0.174 - 0.155*sin(t*1.96) - 0.019*(1.0-absf(lock)) - t*lock*0.012
			)
			var radius := (0.025 + 0.016*sin(t*PI)) * (1.0 - 0.91*pow(t, 2.45))
			for j in SIDES+1:
				var u := float(j) / SIDES
				var angle := u*TAU + lock*0.73 + t*0.84
				var n := Vector3(cos(angle), 0.0, sin(angle))
				points.append(center + n*radius)
				if not normals.is_empty():
					normals.append(n)
				if not uvs.is_empty():
					uvs.append(Vector2(lerpf(0.05, 0.21, u), 0.045 + t*0.77))
				if not uv2s.is_empty():
					uv2s.append(Vector2(u,t))
				if not colors.is_empty():
					colors.append(colors[ref_vi])
				for b in bone_stride:
					bones.append(bones[ref_vi * bone_stride + b])
					weights.append(weights[ref_vi * bone_stride + b])
				if r > 0 and j > 0:
					var v := base_idx + r*(SIDES+1) + j
					var p := v - (SIDES+1)
					indices.append_array(PackedInt32Array([p-1, v-1, p, p, v-1, v]))
	# Short dark wrap perpendicular to the gathered locks. Negative UV.y
	# marks the wrap, avoiding a separate material surface for the band.
	var band_start := points.size()
	for ring in 2:
		for i in 8:
			var angle := i * TAU / 8.0
			var n := Vector3(cos(angle), -0.55*sin(angle), 0.835*sin(angle))
			var anchor := Vector3(cx,3.414,-0.244) + Vector3(0,-0.022,-0.014)*ring
			points.append(anchor + n*Vector3(0.067,0.051,0.051))
			if not normals.is_empty():
				normals.append(n)
			if not uvs.is_empty():
				uvs.append(Vector2(i*0.125,-0.1))
			if not uv2s.is_empty():
				uv2s.append(Vector2.ZERO)
			if not colors.is_empty():
				colors.append(colors[ref_vi])
			for b in bone_stride:
				bones.append(bones[ref_vi*bone_stride+b])
				weights.append(weights[ref_vi*bone_stride+b])
			if ring == 1:
				var a := band_start + i
				var b := band_start + (i+1)%8
				indices.append_array(PackedInt32Array([a,a+8,b,b,a+8,b+8]))
	if not uvs.is_empty():
		arrays[Mesh.ARRAY_TEX_UV] = uvs
	if not uv2s.is_empty():
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	if not colors.is_empty():
		arrays[Mesh.ARRAY_COLOR] = colors
	if bone_stride > 0:
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
	arrays[Mesh.ARRAY_INDEX] = indices

# The buzz cut (0) and beard (1..4) share an indexed, skinned subset of the
# current head. UV2 retains undeformed coordinates for soft anatomical edges.
static func _build_facial_hair(head: Mesh, stage: int) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if head.get_surface_count() == 0:
		return mesh
	var src: Array = preload("res://scripts/HeadwearFit.gd")._surface_arrays(head)[0]
	var points: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
	var src_n: PackedVector3Array = src[Mesh.ARRAY_NORMAL]
	var src_b: PackedInt32Array = src[Mesh.ARRAY_BONES] if src[Mesh.ARRAY_BONES] != null else PackedInt32Array()
	var src_w: PackedFloat32Array = src[Mesh.ARRAY_WEIGHTS] if src[Mesh.ARRAY_WEIGHTS] != null else PackedFloat32Array()
	var order: PackedInt32Array = src[Mesh.ARRAY_INDEX] if src[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var stride := src_b.size() / points.size()
	var count := order.size() if not order.is_empty() else points.size()
	var remap := PackedInt32Array()
	remap.resize(points.size())
	remap.fill(-1)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var colors := PackedColorArray()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var indices := PackedInt32Array()
	var push: float = [0.0, 0.0016, 0.0065, 0.012, 0.020][stage]
	var drop: float = [0.0, 0.0, 0.010, 0.032, 0.067][stage]
	const CENTER := 0.009
	for tri in range(0, count, 3):
		var a := order[tri] if not order.is_empty() else tri
		var b := order[tri+1] if not order.is_empty() else tri+1
		var c := order[tri+2] if not order.is_empty() else tri+2
		var p := (points[a] + points[b] + points[c])/3.0
		var side := absf(p.x - CENTER)
		if stage == 0:
			if p.y < 3.305 or (p.z > 0.078 and p.y < 3.51) or (p.z > -0.10 and p.y < 3.445):
				continue
			if side > 0.173 or (side > 0.137 and p.z > -0.115 and p.z < 0.048 and p.y < 3.514):
				continue
		else:
			if p.y < 3.214 or p.y > 3.478 or side > 0.159 or p.z < 0.011:
				continue
			# Avoid inner lips, teeth, nose, eyelids and ear geometry.
			if side < 0.065 and p.y > 3.396:
				continue
			if side < 0.055 and p.y > 3.315 and p.y < 3.382 and p.z < 0.197:
				continue
			if side < 0.03 and absf(p.y - 3.346) < 0.009:
				continue
		for vi in [a,b,c]:
			if remap[vi] == -1:
				remap[vi] = verts.size()
				var v := points[vi]
				var n := src_n[vi]
				var x := v.x - CENTER
				var ax := absf(x)
				var result := v
				var shade := 1.0
				if stage == 0:
					result += n * 0.0024
					# Polar scalp coordinates keep the grain fine at the hairline.
					var radial := Vector2(x, v.z - 0.007)
					uvs.append(radial.normalized() * atan2(radial.length(), v.y-3.502) * 0.52)
				else:
					var chin := smoothstep(0.0, 0.083, 3.335-v.y) * smoothstep(0.041, 0.186, v.z)
					var jaw := 1.0 - 0.50 * smoothstep(0.042, 0.14, ax)
					var upper := lerpf(3.355, 3.444, smoothstep(0.047,0.154,ax))
					var depth := 0.38 + 0.62*smoothstep(-0.02,0.035,upper-v.y)
					var front := Vector3(x*5.2, -0.25*chin, 1.0).normalized()
					n = n.lerp(front, 0.44).normalized()
					result += n * push * depth
					result.y -= drop * chin * jaw
					result.x += x * drop * chin
					shade = 0.78 + 0.22 * depth
					var yaw := atan2(x, maxf(0.03, v.z + 0.038))
					# The moustache grows away from the philtrum.
					var lip := (1.0-smoothstep(0.028, 0.062, ax)) * smoothstep(3.344,3.364,v.y)
					yaw += 2.8*x*lip*smoothstep(3.350,3.389,v.y)
					uvs.append(Vector2(yaw*1.04 + 0.5, (3.446-result.y)*4.85))
				verts.append(result)
				normals.append(n)
				uv2s.append(Vector2(x,v.y))
				colors.append(Color(shade, (v.z+0.3)/0.6, 0, 1))
				for k in stride:
					bones.append(src_b[vi*stride+k])
					weights.append(src_w[vi*stride+k])
			indices.append(remap[vi])
	if indices.is_empty():
		return mesh
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = normals
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_TEX_UV2] = uv2s
	arr[Mesh.ARRAY_COLOR] = colors
	if stride > 0:
		arr[Mesh.ARRAY_BONES] = bones
		arr[Mesh.ARRAY_WEIGHTS] = weights
	arr[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if stride == 8 else 0)
	return mesh
