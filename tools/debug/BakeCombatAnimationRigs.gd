extends SceneTree
## Keep combat animation rigs without loading their donor character textures.
## The saved scenes retain bone rests, hierarchy, and every animation key.
const CLIPS := {
	"Cross Punch": "punch",
	"Standing Death Forward 02": "melee_death",
	"Head Hit": "melee_hit",
}

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	for original: String in CLIPS:
		var source: Node3D = load("res://assets/animations/%s.glb" % original).instantiate()
		for mesh: MeshInstance3D in source.find_children("*","MeshInstance3D",true,false):
			if mesh.get_child_count() != 0:
				push_error("Animation donor mesh contains nonvisual children: "+str(mesh.name))
				quit(1)
				return
			mesh.free()
		var scene := PackedScene.new()
		var path := "res://assets/animations/%s_rig.scn" % CLIPS[original]
		if scene.pack(source) != OK or ResourceSaver.save(scene,path,ResourceSaver.FLAG_COMPRESS) != OK:
			push_error("Cannot save animation rig: "+path)
			quit(1)
			return
		var saved: Node3D = (ResourceLoader.load(path,"PackedScene",ResourceLoader.CACHE_MODE_IGNORE) as PackedScene).instantiate()
		if not _same_animation_data(source,saved) or not saved.find_children("*","MeshInstance3D",true,false).is_empty():
			push_error("Animation rig changed during packing: "+path)
			quit(1)
			return
		print("ANIMATION_RIG_OK ",path," bytes=",FileAccess.open(path,FileAccess.READ).get_length())
		source.free()
		saved.free()
	quit()

func _same_animation_data(source: Node, saved: Node) -> bool:
	for original: Skeleton3D in source.find_children("*","Skeleton3D",true,false):
		var restored := saved.get_node(source.get_path_to(original)) as Skeleton3D
		if restored == null or restored.get_bone_count() != original.get_bone_count():
			return false
		for bone in original.get_bone_count():
			if original.get_bone_name(bone) != restored.get_bone_name(bone) \
					or original.get_bone_parent(bone) != restored.get_bone_parent(bone) \
					or original.get_bone_rest(bone) != restored.get_bone_rest(bone):
				return false
	for original: AnimationPlayer in source.find_children("*","AnimationPlayer",true,false):
		var restored := saved.get_node(source.get_path_to(original)) as AnimationPlayer
		if restored == null or original.root_node != restored.root_node \
				or original.get_animation_list() != restored.get_animation_list():
			return false
		for name_ in original.get_animation_list():
			var a := original.get_animation(name_)
			var b := restored.get_animation(name_)
			if a.length != b.length or a.loop_mode != b.loop_mode or a.get_track_count() != b.get_track_count():
				return false
			for track in a.get_track_count():
				if a.track_get_path(track) != b.track_get_path(track) \
						or a.track_get_type(track) != b.track_get_type(track) \
						or a.track_get_key_count(track) != b.track_get_key_count(track) \
						or a.track_get_interpolation_type(track) != b.track_get_interpolation_type(track):
					return false
				for key in a.track_get_key_count(track):
					if a.track_get_key_time(track,key) != b.track_get_key_time(track,key) \
							or a.track_get_key_value(track,key) != b.track_get_key_value(track,key):
						return false
	return true
