extends SceneTree
const Fish = preload("res://scripts/FishController.gd")
const Network = preload("res://scripts/NetworkManager.gd")
const Main = preload("res://scripts/Main.gd")
var failures := 0
func _initialize() -> void:
    call_deferred("run")
func check(value: bool, label: String) -> void:
    print("PASS " if value else "FAIL ",label)
    if not value: failures += 1
func run() -> void:
    if "--optics" in OS.get_cmdline_user_args():
        await _check_water_optics()
        print("WATER_OPTICS_ERRORS=",failures)
        quit(1 if failures else 0)
        return
    var world := Main.new()
    var banks = preload("res://scripts/RiverbankDetails.gd")
    for size in [Vector2(14,5.5),Vector2(150,90)]:
        var origin := Vector3(32,.085,-24)
        var specs := Fish.school_specs(origin,size,37.0)
        check(specs == Fish.school_specs(origin,size,37.0),"deterministic school " + str(size))
        check(specs.size() >= (36 if size.x>60 else 7),"population includes lake")
        world.river_segments_data = [{"center":origin,"size":size,"yaw":37.0}]
        var bank_rng: int = world._world_rng.state
        var plants: Array = banks.placements(world,origin,size,37.0)
        check(plants == banks.placements(world,origin,size,37.0) and world._world_rng.state == bank_rng,
                "Riparian plants are deterministic without advancing gameplay RNG")
        check(plants[0].size() > 4 and plants[1].size() > 0, "Both river and lake margins contain tall sedges and shrubs")
        var dry_roots := true
        for variant in [0,1]:
            for transform: Transform3D in plants[variant]:
                dry_roots = dry_roots and world.get_river_depth_at(transform.origin) <= .02
                dry_roots = dry_roots and absf(transform.origin.y-world._get_ground_height(transform.origin)) < .025
        check(dry_roots,"Riparian roots follow dry ground and leave boat channels open")
        if size.x > 60:
            var bands := [0,0,0]
            for spec in specs:
                var offset: Vector3 = spec.center-origin
                var radius := Vector2(offset.dot(spec.along)/size.x,offset.dot(spec.across)/size.y).length()
                bands[0 if radius<.16 else (1 if radius<.34 else 2)] += 1
            check(bands[0]>=8 and bands[1]>=8 and bands[2]>=8,"fish cover center, middle and shoreline")
            var lake_mesh := world._make_lake_mesh(size)
            var vertices: PackedVector3Array = lake_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
            var maximum := 0.0
            for v in vertices:
                maximum = maxf(maximum,Vector2(v.x/size.x,v.z/size.y).length())
            check(is_equal_approx(maximum,.425),"rendered lake matches swimming and boat boundary")
            var rim_vertices := 0
            for v in vertices:
                if is_equal_approx(Vector2(v.x/size.x,v.z/size.y).length(),.425):
                    rim_vertices += 1
            check(rim_vertices >= 129,"lake perimeter has enough segments for smooth close-up shores")
            check(world.has_method("_make_lake_bed_mesh"),"lake has a sloping bed instead of a flat abyss")
            if world.has_method("_make_lake_bed_mesh"):
                var bed: ArrayMesh = world.call("_make_lake_bed_mesh",size)
                var arrays := bed.surface_get_arrays(0)
                var bed_vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
                var bed_normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
                var bed_uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
                var bed_colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
                var profile_matches := true
                var upward_normals := true
                var metre_uvs := true
                var shallow_vertices := 0
                var coverage := 0.0
                for i in range(bed_vertices.size()):
                    var v := bed_vertices[i]
                    var radius := Vector2(v.x/(size.x*.425),v.z/(size.y*.425)).length()
                    coverage = maxf(coverage,radius)
                    profile_matches = profile_matches and absf(v.y + clampf((1.0-radius)*5.5,.18,4.0) + .025) < .001
                    upward_normals = upward_normals and bed_normals[i].y > .9
                    metre_uvs = metre_uvs and bed_uvs[i].is_equal_approx(Vector2(v.x,v.z)/3.0)
                    if radius >= .9 and radius <= 1.0 and v.y > -.6:
                        shallow_vertices += 1
                check(profile_matches,"lake bed follows the existing swimming depth profile")
                check(upward_normals,"lake bed normals face the water")
                check(metre_uvs,"lake pebbles retain their scale across the basin")
                check(shallow_vertices > 200,"shallow shelf has multiple supporting rings")
                check(coverage > 1.05,"lake bed extends beneath the shore without holes")
                check(bed_colors.size() == bed_vertices.size() and bed_colors[0].r < bed_colors[-1].r,"bed darkens gradually toward deep water")
                check(bed_vertices.size() < 5000,"lake bed geometry stays bounded")
            var excludes_trees := true
            for i in range(64):
                var a := TAU*i/64.0
                var p: Vector3 = origin + specs[0].along*cos(a)*size.x*.424 + specs[0].across*sin(a)*size.y*.424
                excludes_trees = excludes_trees and not world._can_place_ground_vegetation(p,2.0)
            check(excludes_trees,"tree exclusion covers the full visible lake perimeter")
            var rng_state := world._world_rng.state
            var shore_trees: Array = world._lake_forest_specs(origin,size,37.0)
            check(shore_trees.size() > 100 and shore_trees.size() < 260,"bounded forest belt around lake")
            check(shore_trees == world._lake_forest_specs(origin,size,37.0),"shore forest is deterministic")
            check(world._world_rng.state == rng_state,"shore forest leaves gameplay RNG unchanged")
            var dry_trees := true
            var spaced_trees := true
            for i in range(shore_trees.size()):
                var tree_pos: Vector3 = shore_trees[i].position
                dry_trees = dry_trees and world._can_place_ground_vegetation(tree_pos,2.8)
                for j in range(i):
                    spaced_trees = spaced_trees and tree_pos.distance_to(shore_trees[j].position) >= 2.8
            check(dry_trees,"shore forest respects water and building clearance")
            check(spaced_trees,"shore trunks do not overlap")
        var species := {}
        var contained := true
        var small := true
        var smooth := true
        var submerged := true
        var above_bed := true
        var actual_scale := true
        for spec in specs:
            var fish := Fish.new()
            fish.setup(spec.center,spec.along,spec.across,spec.length,spec.width,spec.seed,spec.species)
            small = small and fish.body_length >= .17 and fish.body_length < .48
            var visual := fish.get_child(0) as Node3D
            if visual is MeshInstance3D:
                actual_scale = actual_scale and is_equal_approx(visual.get_aabb().size.z*visual.scale.z,fish.body_length)
                if not species.has(fish.species):
                    var original := Fish.Loader.new().load_node3d(Fish.MODEL_PATHS[fish.species],Fish.COLORS[fish.species]) as MeshInstance3D
                    check(visual.mesh.get_faces().size() == original.mesh.get_faces().size(), "fish batching preserves body and fins")
                    check(visual.mesh.get_surface_count() == 1 and visual.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
                            "each fish draws once without submerged shadow passes")
                    original.free()
            else:
                actual_scale = false
            species[fish.species] = true
            for t in range(0,600,3):
                var p := fish.pose_at(float(t))
                contained = contained and world.get_river_depth_at(p)>.05
                submerged = submerged and p.y < origin.y+.02 and p.y>origin.y-.5
                if size.x >= 60.0 and visual is MeshInstance3D:
                    var belly_y: float = p.y - visual.get_aabb().size.y * visual.scale.y * .5
                    above_bed = above_bed and belly_y > origin.y - world.get_river_depth_at(p) - .025
                smooth = smooth and p.distance_to(fish.pose_at(float(t)+.0167))<.02
            fish.free()
        check(species.size()==3,"three distinct meshes")
        check(small and actual_scale,"actual mesh length 17–48 cm including root mesh")
        check(contained and submerged,"paths stay underwater inside rotated banks for 10 minutes")
        if size.x >= 60.0:
            check(above_bed,"fish remain above the sloping lake bed throughout their paths")
        check(smooth,"continuous paths without wrap teleport")
        var mask := world._make_water_channel_mask().get_image()
        # The northern apron adds rows above the mainland, not below it.
        var pixel := Vector2i((Vector2(origin.x,origin.z)/(2.0*world.MAP_EXTENT)+Vector2(.5,.5))*mask.get_width())
        pixel.y += mask.get_height()-mask.get_width()
        check(mask.get_pixelv(pixel).r>.5,"terrain exposes underwater channel")
        check(mask.get_pixel(0,0).r<.5,"dry terrain remains intact")
    var river_appearance := {}
    for is_lake in [false,true]:
        var water := RiverWater.new()
        water.mesh = PlaneMesh.new()
        water.material_override = MaterialFactory.make_river_water_material()
        water.set_is_lake(is_lake)
        root.add_child(water)
        var material := water.material_override as ShaderMaterial
        for parameter in ["water_color", "normal_scale", "roughness_scale", "mirror_strength", "shallow_strength", "wave_height", "use_foam"]:
            if not is_lake:
                river_appearance[parameter] = material.get_shader_parameter(parameter)
            else:
                check(material.get_shader_parameter(parameter) == river_appearance[parameter],
                        "Lake and river retain the same %s" % parameter)
        if is_lake:
            check(water._reflection.update_mode == ReflectionProbe.UPDATE_ONCE,"lake reflections remain cached")
        water.set_night_amount(.2,0.0)
        var clear_reflection: Color = material.get_shader_parameter("mirror_color")
        water.set_night_amount(.2,1.0)
        check(material.get_shader_parameter("mirror_color") != clear_reflection,"cloud-only change updates water reflection")
        water.free()
    const Course = preload("res://scripts/RiverCourse.gd")
    world.river_segments_data = Course.segments()
    var connected_lake := world._make_lake_mesh(Course.LAKE_SIZE, Course.LAKE)
    var lake_arrays := connected_lake.surface_get_arrays(0)
    var lake_vertices: PackedVector3Array = lake_arrays[Mesh.ARRAY_VERTEX]
    var lake_depths: PackedColorArray = lake_arrays[Mesh.ARRAY_COLOR]
    var outlet_depths := 0
    var inlet_depths := 0
    var connected_depth := true
    var opening_samples := []
    for i in lake_vertices.size():
        var p := lake_vertices[i] + Course.LAKE
        var rim := Vector2(lake_vertices[i].x / (Course.LAKE_SIZE.x * .425),
                lake_vertices[i].z / (Course.LAKE_SIZE.y * .425)).length()
        if rim < .999:
            continue
        if p.x > 312 and absf(p.z + 307) < 3.0:
            outlet_depths += 1
            opening_samples.append([p, lake_depths[i].b * 4.0])
            connected_depth = connected_depth and lake_depths[i].b * 4.0 > 2.3
        if p.x > 229 and p.x < 236 and p.z > -273 and p.z < -269:
            inlet_depths += 1
            opening_samples.append([p, lake_depths[i].b * 4.0])
            connected_depth = connected_depth and lake_depths[i].b * 4.0 > 1.55
    check(connected_depth and inlet_depths > 0 and outlet_depths > 0,
            "Lake surface preserves deep inlet/outlet openings instead of a circular shallow rim: %s" % [opening_samples])
    var channel_depths := true
    for chunk: Dictionary in Course.water_chunks(world.river_segments_data,110.0,Course.Mouth.SURFACE_SEAM_X,world.get_river_depth_at):
        var arrays: Array = chunk.mesh.surface_get_arrays(0)
        var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
        var depths: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
        for i in vertices.size():
            var p: Vector3 = chunk.origin + vertices[i]
            channel_depths = channel_depths and absf(depths[i].b * 4.0 - world.get_river_depth_at(p)) < .025
    check(channel_depths,"Rendered river depth follows the same bed as lake passages and shallow road fords")
    check(Network.accepts_player_state(true,42,42),"server accepts own player")
    check(not Network.accepts_player_state(true,42,43),"server rejects impersonation")
    check(Network.accepts_player_state(false,1,42),"client accepts server relay")
    check(not Network.accepts_player_state(false,43,42),"client rejects direct peer spoof")
    var reach := RiverWater.new()
    var bend := RiverWater.new()
    for part in [reach, bend]:
        part.mesh = PlaneMesh.new()
        part.material_override = MaterialFactory.make_river_water_material()
        world._share_river_surface(part)
        root.add_child(part)
    check(reach.material_override == bend.material_override, "Hull masks are shared through a river bend")
    check(reach.is_processing() and not bend.is_processing(), "Only one segment updates the shared hulls")
    check(reach.material_override.get_shader_parameter("flow_direction_multiplier") > 0, "Ripples follow the downstream segment axis")
    var sea := RiverWater.new()
    sea.mesh = PlaneMesh.new()
    sea.material_override = world._water_surface_material()
    sea.shared_channel_material = true
    sea.scene_reflections_enabled = false
    sea.open_sea = true
    sea.set_is_lake(true)
    root.add_child(sea)
    var sea_material := sea.material_override as ShaderMaterial
    check(sea_material == reach.material_override, "Sea and river retain the same material after ready")
    var lake := RiverWater.new()
    lake.mesh = PlaneMesh.new()
    lake.material_override = MaterialFactory.make_river_water_material()
    lake.set_is_lake(true)
    world._share_river_surface(lake)
    root.add_child(lake)
    check(lake.material_override == sea_material and lake.is_processing(),
            "Connected lake shares the sea material while maintaining its cached reflection")
    check(lake._reflection.reflection_mask & reach.layers and lake._reflection.reflection_mask & sea.layers,
            "The lake reflection also covers the adjoining river and sea surfaces")
    var sea_color: Color = sea_material.get_shader_parameter("water_color")
    var late_reach := RiverWater.new()
    late_reach.mesh = PlaneMesh.new()
    late_reach.material_override = MaterialFactory.make_river_water_material()
    world._share_river_surface(late_reach)
    root.add_child(late_reach)
    check(sea_material.get_shader_parameter("water_color") == sea_color and not sea_material.get_shader_parameter("use_river_flow"),
            "Late river generation cannot overwrite the sea's material settings")
    check(is_equal_approx(sea_material.get_shader_parameter("shallow_strength"),1.0)
            and float(sea_material.get_shader_parameter("river_normal_scale")) > 0.0,
            "Shared material retains clear shallows and downstream ripple normals")
    # A wind change alters only subsequent travel. The lake and channel share
    # the material but must never advance its integrated wind a second time.
    const Wind = preload("res://scripts/SeaWind.gd")
    var old_reading := Wind.test_reading
    var old_steady := Wind.steady
    Wind.steady = true
    Wind.test_reading = Vector2(8.0,270.0)
    sea._process(.1)
    var east: Vector2 = sea_material.get_shader_parameter("sea_drift")
    Wind.test_reading = Vector2(8.0,0.0)
    sea._process(.05)
    sea._process(.05)
    var south: Vector2 = sea_material.get_shader_parameter("sea_drift")
    reach._process(.1)
    lake._process(.1)
    check(east.x > .0 and is_equal_approx(south.x,east.x)
            and absf(fposmod(south.y-east.y,100.0)-east.x) < .00002
            and sea_material.get_shader_parameter("sea_drift") == south,
            "Wind turns preserve prior ripple travel and only the sea advances it")
    Wind.test_reading = old_reading
    Wind.steady = old_steady
    lake.free()
    late_reach.free()
    sea.free()
    reach.free()
    bend.free()
    _check_fish_distance()
    world.free()
    print("WATER_FISH_REGRESSION failures=",failures)
    quit(1 if failures else 0)

## Exercise scene-depth transmission with real opaque geometry in an isolated viewport.
func _check_water_optics() -> void:
    check(DisplayServer.get_name() != "headless","Optics checks use a real renderer")
    if failures:
        return
    var time_scale := Engine.time_scale
    Engine.time_scale = 0.0
    var viewport := SubViewport.new()
    viewport.size = Vector2i(512,384)
    viewport.own_world_3d = true
    viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    root.add_child(viewport)
    var scene := Node3D.new()
    viewport.add_child(scene)
    var environment := WorldEnvironment.new()
    environment.environment = Environment.new()
    environment.environment.background_mode = Environment.BG_COLOR
    environment.environment.background_color = Color(.2,.3,.4)
    environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    environment.environment.ambient_light_color = Color.WHITE
    environment.environment.ambient_light_energy = .6
    scene.add_child(environment)
    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-60,-20,0)
    scene.add_child(sun)
    var camera := Camera3D.new()
    scene.add_child(camera)
    camera.position = Vector3(0,3.2,4)
    camera.look_at(Vector3(0,-.3,0))
    camera.make_current()
    var floor_mesh := MeshInstance3D.new()
    var floor_box := BoxMesh.new()
    floor_box.size = Vector3(14,.2,14)
    floor_mesh.mesh = floor_box
    floor_mesh.position.y = -3.4
    var floor_material := StandardMaterial3D.new()
    floor_material.albedo_color = Color(.24,.32,.34)
    floor_mesh.material_override = floor_material
    scene.add_child(floor_mesh)
    var markers: Array[MeshInstance3D] = []
    for spec in [
        [Vector3(-.9,-.45,.1),Color(.03,.9,.08)],
        [Vector3(.5,-2.5,-1),Color(.03,.9,.08)],
        [Vector3(1,.45,.4),Color(.9,.03,.03)],
    ]:
        var marker := MeshInstance3D.new()
        var box := BoxMesh.new()
        box.size = Vector3(.65,.2,.65)
        marker.mesh = box
        marker.position = spec[0]
        var material := StandardMaterial3D.new()
        material.albedo_color = spec[1]
        material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
        marker.material_override = material
        scene.add_child(marker)
        markers.append(marker)
    var surface := MeshInstance3D.new()
    var plane := PlaneMesh.new()
    plane.size = Vector2(12,12)
    surface.mesh = plane
    var water := MaterialFactory.make_river_water_material().duplicate() as ShaderMaterial
    water.set_shader_parameter("use_vertex_waves",false)
    water.set_shader_parameter("use_river_flow",false)
    water.set_shader_parameter("refraction_strength",.06)
    surface.material_override = water
    surface.visible = false
    scene.add_child(surface)
    for frame in 12:
        await RenderingServer.frame_post_draw
    var dry := viewport.get_texture().get_image()
    surface.visible = true
    for frame in 12:
        await RenderingServer.frame_post_draw
    var wet := viewport.get_texture().get_image()
    var near_pixel := Vector2i(camera.unproject_position(markers[0].position+Vector3.UP*.1))
    var deep_pixel := Vector2i(camera.unproject_position(markers[1].position+Vector3.UP*.1))
    var dry_pixel := Vector2i(camera.unproject_position(markers[2].position+Vector3.UP*.1))
    var near_color := wet.get_pixelv(near_pixel)
    var deep_color := wet.get_pixelv(deep_pixel)
    check(near_color.g > .25 and near_color.g > near_color.r*2 and near_color.g > near_color.b*1.5,
            "Submerged opaque objects remain visible through refracting water")
    check(deep_color.g < near_color.g*.85 and deep_color.g > .03,
            "A deeper submerged object loses more light than a shallow one")
    var above_delta := wet.get_pixelv(dry_pixel)-dry.get_pixelv(dry_pixel)
    check(maxf(absf(above_delta.r),maxf(absf(above_delta.g),absf(above_delta.b))) < .03,
            "Water does not recolor objects above the surface")
    print("WATER_OPTICS_TRANSMISSION shallow_green=",near_color.g," deep_green=",deep_color.g)
    var output := ""
    for argument in OS.get_cmdline_user_args():
        if argument.begins_with("--preview-output="):
            output = argument.trim_prefix("--preview-output=")
    if not output.is_empty():
        DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
        wet.save_png(output.path_join("water-optics-day.png"))
    # Exercise the highest water-layer priority, also used by shoreline wash.
    water.render_priority = 2
    var wake := preload("res://scripts/RowboatWake.gd").new()
    scene.add_child(wake)
    wake.advance(.15,Vector3(-1,.035,.8),Vector3.RIGHT,1.0,false)
    wake.advance(.15,Vector3(-1,.035,1.4),Vector3.RIGHT,1.0,false)
    for frame in 8:
        await RenderingServer.frame_post_draw
    var wake_image := viewport.get_texture().get_image()
    var wake_pixels := 0
    for y in wake_image.get_height():
        for x in wake_image.get_width():
            var difference := wake_image.get_pixel(x,y)-wet.get_pixel(x,y)
            if difference.r > .045 and difference.b > .025:
                wake_pixels += 1
    check(wake_pixels > 30,"A boat wake remains visible above the water and shore-wash layers")
    print("WATER_OPTICS_WAKE pixels=",wake_pixels)
    if not output.is_empty():
        wake_image.save_png(output.path_join("water-optics-wake.png"))
    wake.free()
    water.render_priority = 0
    for marker in markers:
        marker.visible = false
    sun.visible = false
    environment.environment.ambient_light_energy = 0
    environment.environment.background_color = Color.BLACK
    water.set_shader_parameter("night_amount",1.0)
    for frame in 8:
        await RenderingServer.frame_post_draw
    var night := viewport.get_texture().get_image()
    check(night.get_pixel(256,220).v < .025,"Unlit water and caustics do not glow at night")
    if not output.is_empty():
        night.save_png(output.path_join("water-optics-night.png"))
    sun.visible = true
    environment.environment.ambient_light_energy = .6
    environment.environment.background_color = Color(.2,.3,.4)
    water.set_shader_parameter("night_amount",0.0)
    camera.position = Vector3(0,-1,3)
    camera.look_at(Vector3.ZERO)
    for frame in 8:
        await RenderingServer.frame_post_draw
    var underwater := viewport.get_texture().get_image()
    check(underwater.get_pixel(256,192).v > .06,"The surface remains visible from underwater")
    if not output.is_empty():
        underwater.save_png(output.path_join("water-optics-underwater.png"))
    await _check_sea_skirt(viewport, camera, environment.environment)
    viewport.queue_free()
    await process_frame
    Engine.time_scale = time_scale

func _check_sea_skirt(viewport: SubViewport, camera: Camera3D, environment: Environment) -> void:
    # A bright background reveals sub-metre holes between the compressed
    # ocean grid and its separate 16 km horizon mesh at grazing angles.
    const Coast = preload("res://scripts/EastCoast.gd")
    var sea := load(Coast.DIR+"estuary_sea.glb").instantiate() as Node3D
    viewport.add_child(sea)
    sea.position = Vector3(Coast.BOUNDS.position.x,Coast.WATER_Y,0)
    var material := MaterialFactory.make_river_water_material().duplicate() as ShaderMaterial
    material.set_shader_parameter("use_river_flow",false)
    Coast.Swell.configure(material)
    for part in ["MarCostero","HorizonteMarino"]:
        (sea.find_child(part,true,false) as MeshInstance3D).material_override = material
    camera.fov = 18
    camera.far = 4000
    environment.background_color = Color(1,0,1)
    environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
    var centre := Coast.BOUNDS.get_center()
    var half_size := Vector3(Coast.BOUNDS.size.x,0,Coast.BOUNDS.size.y)*.5
    for heading: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.RIGHT]:
        var target := Vector3(centre.x, Coast.WATER_Y, centre.y) + heading*half_size
        camera.position = target-heading*8+Vector3.UP*2
        camera.look_at(target)
        for i in 4:
            await RenderingServer.frame_post_draw
        var image := viewport.get_texture().get_image()
        var gaps := 0
        for y in range(image.get_height()/2-8,image.get_height()/2+8):
            for x in image.get_width():
                var c := image.get_pixel(x,y)
                if c.r>.65 and c.g<.2 and c.b>.65:
                    gaps += 1
        check(gaps == 0,"No exposed background between sea and horizon toward %s (%d pixels)" % [heading,gaps])

func _check_fish_distance() -> void:
    var parent := Node3D.new()
    parent.position = Vector3(140,3,-95)
    root.add_child(parent)
    var fish := Fish.new()
    fish.setup(Vector3(2,0,3),Vector3.RIGHT,Vector3.BACK,8.0,2.0,42,1)
    parent.add_child(fish)
    var camera := Camera3D.new()
    root.add_child(camera)
    camera.make_current()
    var near_position := parent.global_transform * fish.center + Vector3(0,3,7)
    camera.global_position = near_position
    fish._process(.25)
    var last_position := fish.position
    var last_swim: float = fish._materials[0].get_shader_parameter("swim_time")
    camera.global_position = near_position + Vector3(500,0,0)
    fish._process(20.0)
    check(not fish._visual.visible and fish.position == last_position,"distant fish stop submitting meshes and pose updates")
    check(fish._materials[0].get_shader_parameter("swim_time") == last_swim,"distant fish do not upload shader parameters")
    camera.global_position = near_position
    fish._process(.25)
    check(fish._visual.visible and fish.position.is_equal_approx(fish.pose_at(20.5)),"returning to translated shore restores the current trajectory")
    var network = root.get_node("NetworkManager")
    var was_connected: bool = network.is_connected
    var water_time: float = network.water_world_time
    network.is_connected = true
    network.water_world_time = 125.5
    fish._process(.1)
    check(fish.position.is_equal_approx(fish.pose_at(125.5)),"near fish use server water time")
    camera.global_position = near_position + Vector3(500,0,0)
    network.water_world_time = 600.0
    fish._process(15.0)
    camera.global_position = near_position
    fish._process(.1)
    check(fish._visual.visible and fish.position.is_equal_approx(fish.pose_at(600.0)),"returning fish catch up to server time")
    network.is_connected = was_connected
    network.water_world_time = water_time
    camera.free()
    parent.free()
