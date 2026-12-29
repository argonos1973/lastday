extends SceneTree
## Export the physical road map, marsh, services and island stations.
const South = preload("res://scripts/SouthTerrain.gd")
const Roads = South.Roads
const Sites = preload("res://scripts/SouthSites.gd")
const Valley = preload("res://scripts/SouthValley.gd")
const Coast = preload("res://scripts/EastCoast.gd")
const FishingBoat = preload("res://scripts/Gelliswick.gd")
const Supplies = Coast.Supplies
const Relief = preload("res://tools/web/MapRelief.gd")

func xz(p) -> Array:
	return [snappedf(p.x,.1),snappedf(p.y if p is Vector2 else p.z,.1)]

func path(line: Array) -> Array:
	return line.map(xz)

func marsh(terrain: South) -> Dictionary:
	# Runs of wet cells retain the dry islands inside the reed beds. A single
	# outline of each lake would flood the causeway and the narrow levee.
	var rows := []
	var size := Vector2i(South.WETLAND.size/South.STEP)
	for z in size.y:
		var spans := []
		var wet := false
		for x in size.x:
			var p := South.WETLAND.position+(Vector2(x,z)+Vector2.ONE*.5)*South.STEP
			var next := terrain.height(p.x,p.y)<South.WATER
			if wet != next:
				spans.append(x)
				wet = next
		if wet:
			spans.append(size.x)
		rows.append(spans)
	return {"bounds":xz(South.WETLAND.position)+xz(South.WETLAND.end),"step":South.STEP,"rows":rows}

func village() -> Dictionary:
	var lots: Dictionary = Sites.Village.LAYOUT.get_meta("lots")
	var houses := []
	for key: String in lots:
		var lot: Dictionary = lots[key]
		if not lot.strength:
			continue
		var frame := Transform3D(Basis(Vector3.UP,lot.yaw),Roads.TEJERAS+lot.at)
		var room: AABB = lot.room
		var corners := []
		for i in [0,4,5,1]:
			corners.append(xz(frame*room.get_endpoint(i)))
		houses.append({"id":"tejeras_"+key.to_lower(),"pos":xz(frame.origin),"outline":corners})
	return {"pos":xz(Roads.TEJERAS),"pump":xz(Roads.TEJERAS+lots.Plaza.pump),
		"turn":xz(Roads.TURN),"houses":houses}

func plains() -> Dictionary:
	var terrain := load(South.FILE) as South
	var huts := [xz(Sites.BARRACKS)]
	var pumps := [xz(Sites.MILL_PUMP),xz(Sites.FIELD_PUMP)]
	var tejeras := village()
	pumps.append(tejeras.pump)
	var fuel := [xz(Sites.MILL_DEPOT),xz(Sites.FIELD_DEPOT)]
	for i in Roads.STOPS.size():
		huts.append(xz(Sites.hut(i)))
		pumps.append(xz(Sites.tap(i)))
		if Sites.KEYS[i] in Sites.FUEL_STOPS:
			fuel.append(xz(Sites.depot(i)))
	var banks := []
	for i in Roads.FISHING.size():
		banks.append(xz(Roads.bank(i)))
	var blocks := []
	for spec in Sites.BLOCKS:
		blocks.append(xz(Sites.TOWN+spec[0]))
	var hangars := []
	for x in Sites.HANGARS:
		hangars.append(xz(Sites.FIELD+Vector3(x,0,-52)))
	var lines: Array = Roads.guide().paths
	var relief := Relief.sample(South.ORIGIN,South.END,South.STEP*4,terrain.height,[terrain.trees])
	return {"bounds":xz(South.ORIGIN)+xz(South.END),"relief":relief,"marsh":marsh(terrain),
		"roads":lines.slice(0,lines.size()-Roads.TRACKS.size()).map(path),"width":2*Roads.WIDTH,
		"tracks":lines.slice(lines.size()-Roads.TRACKS.size()).map(path),"track_width":2*Roads.TRACK_WIDTH,
		"banks":banks,"huts":huts,"pumps":pumps,"fuel":fuel,
		"stops":path(Roads.STOPS),"town":xz(Sites.TOWN),"mill":xz(Sites.MILL),"blocks":blocks,"tejeras":tejeras,
		"town_bounds":path([Sites.TOWN-Vector3(180,0,134),Sites.TOWN+Vector3(180,0,134)]),"bays":path(Sites.BAYS),
		"pads":[xz(Roads.landing_for(Sites.TOWN)),xz(Roads.AIRPAD)],"airport":xz(Sites.FIELD),
		"terminal":xz(Sites.TERMINAL),"hangars":hangars,"tower":xz(Sites.TOWER),"tents":path(Sites.TENTS),
		"runway":xz(Roads.RUNWAY)+xz(Roads.STRIP),"pasture":xz(Roads.GRASS_RUNWAY)+xz(Roads.GRASS_STRIP)}

func islands() -> Array:
	var keys := ["cay","salt","north","faro","aguja"]+Supplies.KEYS
	var records := []
	for i in Coast.ISLANDS.size():
		var key: String = keys[i]
		var record := {"id":key,"center":xz(Coast.ISLANDS[i]),"pump":xz(Supplies.PUMPS[key]),
			"rod":xz(Supplies.ISLAND_RODS[key]),"terrain":Coast.ISLAND_TERRAIN.values()[i]}
		if i>=Coast.INNER.size():
			record.hut = xz(Supplies.hut(i-Coast.INNER.size()))
			record.pad = xz(Supplies.pad(i-Coast.INNER.size()))
		elif key=="cay":
			record.pad = xz(Coast.Military.HELIPAD)
		elif key=="north":
			record.hut = xz(Supplies.HOUSE)
		elif key=="faro":
			record.lighthouse = xz(Supplies.Lighthouse.SITE)
			record.hut = xz(Supplies.Lighthouse.origin()+Supplies.Lighthouse.BED)
		records.append(record)
	return records

func _initialize() -> void:
	var fuel := []
	for depot in Sites.Fuel.DEPOTS:
		fuel.append(xz(depot[1]))
	var shore := []
	for z in range(int(Coast.BOUNDS.position.y),int(Coast.BOUNDS.end.y)+1,8):
		shore.append([snappedf(Coast.shore_x(z),.01),z])
	var rail := []
	for station: Vector3 in FishingBoat.STATIONS:
		rail.append([station.y,station.x])
	var drives := []
	for line in Valley.paths().slice(1):
		drives.append(path(Array(line)))
	print("FRONTIER_MAP=",JSON.stringify({"plains":plains(),"drives":drives,"islands":islands(),"shore":shore,
		"offset":xz(Coast.LANDSCAPE_OFFSET),"station":xz(Coast.STATION),
		"sea":xz(Coast.BOUNDS.position)+xz(Coast.BOUNDS.end),"sea_level":Coast.WATER_Y,"pier":xz(Coast.PIER),
		"salinas":{"pos":xz(Coast.SALINAS_HEAD.get_center()),"road":path(Roads.BEACH),
			"ramp":xz(Coast.SALINAS_RAMP.position)+xz(Coast.SALINAS_RAMP.end),
			"head":xz(Coast.SALINAS_HEAD.position)+xz(Coast.SALINAS_HEAD.end)},
		"gelliswick":{"rail":rail,"ladder":[FishingBoat.Deck.GATE_X,FishingBoat.Deck.GATE_Z]},
		"buoys":path(Supplies.BUOYS),"fuel":fuel,"pier_pump":xz(Supplies.MAINLAND_PUMPS.pier)}))
	quit()
