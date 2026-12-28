extends Node3D
## Client presentation. Physics, automated routes and the monitor all read
## SouthTerrain, never the mesh or its decorative outer rim.
const South = preload("res://scripts/SouthTerrain.gd")
const Roads = South.Roads
const Woods = preload("res://scripts/NorthLandscape.gd")
const AGGREGATE := "res://assets/textures/dirt_road/Ground038_1K-JPG_Color.jpg"
var ground_material: ShaderMaterial

func install(world) -> void:
	name = "SouthernPlains"
	world.add_child(self)
	var surface := load(South.SURFACE)
	world._north_landscape.add_groves(world.south_terrain.trees,surface.get_meta("sedges"))
	_relief(surface.get_meta("survey"))
	_water(world,surface.get_meta("water"))
	_highways(world)
	_runway()

func _relief(survey: Image) -> void:
	ground_material = Woods.survey_material(survey,South.ORIGIN,true)
	ground_material.set_shader_parameter("plains",true)
	ground_material.set_shader_parameter("industrial",Vector4(Roads.TOWN.x,Roads.TOWN.z,180,134))
	ground_material.set_shader_parameter("airbase",Vector4(Roads.FIELD.x,Roads.FIELD.z,267,118))
	South.Grid.draw_relief(self,ground_material,South.ORIGIN,survey.get_size(),South.TILE,206)

func _water(world, mesh: ArrayMesh) -> void:
	var water := RiverWater.new()
	water.name = "MarshWater"
	water.mesh = mesh
	water.set_is_lake(true)
	water.scene_reflections_enabled = false
	water.material_override = world._water_surface_material()
	world._share_river_surface(water)
	water.add_to_group("river_water")
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)
	world._river_water_cache_dirty = true

func _highways(world) -> void:
	var paved := ShaderMaterial.new()
	paved.shader = load("res://scripts/road_surface.gdshader")
	paved.set_shader_parameter("aggregate",load(AGGREGATE))
	paved.set_shader_parameter("junctions",Vector4(Roads.TOWN.x,Roads.TOWN.z,Roads.FIELD.x,Roads.FIELD.z))
	var dirt := paved.duplicate()
	dirt.set_shader_parameter("farm_track",true)
	var lines := Roads.guide().paths
	for i in lines.size():
		var line: Array = lines[i]
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		var length := 0.0
		var row := 0
		for j in range(1,line.size()):
			var a: Vector2 = line[j-1]
			var b: Vector2 = line[j]
			var axis := a.direction_to(b)
			var count := ceili(a.distance_to(b)/1.5)
			var step := a.distance_to(b)/count
			for k in range(0 if j==1 else 1,count+1):
				var center := a.lerp(b,float(k)/count)
				var tangent := axis
				if k == count and j+1 < line.size():
					tangent = (axis+b.direction_to(line[j+1])).normalized()
				var across := Vector2(tangent.y,-tangent.x)/tangent.dot(axis)
				for col in 5:
					var edge := col*.5-1.0
					var p := center+across*Roads.WIDTH*edge
					var v := Vector3(p.x,0,p.y)
					v.y = world._cover_surface_y(v,world._get_ground_height(v))+.036+i*.002
					surface.set_color(Color.BLACK)
					surface.set_uv(p*.5)
					surface.set_uv2(Vector2(edge,length+k*step))
					surface.set_normal(Vector3.UP)
					surface.add_vertex(v)
					if row and col:
						var index := row*5+col
						for id in [index-6,index-5,index,index-6,index,index-1]:
							surface.add_index(id)
				row += 1
			length += a.distance_to(b)
		var road := MeshInstance3D.new()
		road.name = "SouthernRoad%d" % i
		road.mesh = surface.commit()
		road.material_override = dirt if i >= lines.size()-Roads.TRACKS.size() else paved
		road.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(road)

func _runway() -> void:
	ground_material.set_shader_parameter("runway",Vector4(Roads.RUNWAY.x,Roads.RUNWAY.z,Roads.STRIP.x,Roads.STRIP.y))
	for x: int in [-1,1]:
		var number := Label3D.new()
		number.text = "09" if x<0 else "27"
		number.name = "Runway"+number.text
		# The top of each digit points along the inbound heading.
		number.rotation = Vector3(-PI*.5,x*PI*.5,0)
		number.scale.y = 2.0
		number.pixel_size = .118
		number.font_size = 100
		number.outline_size = 0
		number.shaded = true
		number.modulate = Color("e0dbc8")
		number.position = Roads.RUNWAY+Vector3(x*(Roads.STRIP.x-60),.085,0)
		number.visibility_range_end = 760
		add_child(number)
