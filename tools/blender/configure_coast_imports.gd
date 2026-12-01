extends SceneTree
## Run after the first import, then reimport. Keep source images for Blender;
## desktop/mobile builds use GPU compression, mipmaps and prop-sized textures.
func _initialize() -> void:
	var directory:="res://assets/models/environment/east_coast/"
	var count:=0
	for filename in DirAccess.get_files_at(directory):
		if not filename.ends_with(".webp.import"):
			continue
		var config:=ConfigFile.new()
		if config.load(directory+filename)!=OK:
			push_error("Cannot load "+filename)
			quit(1)
			return
		var limit:=512 if "_1k" in filename else 1024
		if filename.begins_with("modular_wooden_pier"):
			limit=1024
		for small in ["clipboard","wall_clock","stationery_supplies","industrial_wall_lamp",
				"ammo_box","medical_box","lateral_sea_marker","ocean_buoy"]:
			if filename.begins_with(small):
				limit=256
		config.set_value("params","compress/mode",2)
		config.set_value("params","mipmaps/generate",true)
		config.set_value("params","process/size_limit",limit)
		config.set_value("params","compress/normal_map",1 if "_nor_gl_" in filename or "_normal" in filename else 0)
		if config.save(directory+filename)!=OK:
			push_error("Cannot save "+filename)
			quit(1)
			return
		count+=1
	print("Coast texture imports configured: ",count)
	quit()
