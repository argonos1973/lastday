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
        var pixel := Vector2i((Vector2(origin.x,origin.z)/1000.0+Vector2(.5,.5))*4096.0)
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
    lake.free()
    late_reach.free()
    sea.free()
    reach.free()
    bend.free()
    _check_fish_distance()
    world.free()
    print("WATER_FISH_REGRESSION failures=",failures)
    quit(1 if failures else 0)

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
