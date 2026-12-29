extends RefCounted
## Fixed supplies use the normal pickup, inventory, wear and claim paths.
## The three original socket names are save IDs, not a description of the item.
const SLOTS := ["ration","bottle","matches"]
const STORES := {
	"tejeras_botica": ["aid","bandage","water"],
	"tejeras_venta": ["tuna","water","knife"],
	"tejeras_horno": ["stew","matches","gloves"],
	"tejeras_olmo": ["fig","water","seeds"],
	"tejeras_ermita": ["bandage","water","matches"],
	"observatory": ["lamp","water","aid"],
	"vega_crew": ["stew","bandage","lamp"],
	"vega_terminal": ["tuna","water","hat"],
	"ferrera_forge": ["gloves","water","axe"],
	"lince_gate": ["bandage","ration","water"],
	"coast_climb": ["stew","rope","water"],
	"sierra_1": ["ration","lamp","matches"],
	"sierra_2": ["bandage","water","rope"],
	"sierra_3": ["tuna","water","axe"],
	"south_puerto": ["tuna","rope","hat"],
	"south_ventorro": ["stew","water","matches"],
	"south_llanos": ["seeds","water","gloves"],
	"south_junquera": ["rope","tuna","knife"],
	"south_canal": ["seeds","stew","rope"],
	"south_sauceda": ["bandage","axe","ration"],
	"south_salinas": ["hat","water","tuna"],
	"south_encinar": ["stew","lamp","axe"],
	"coast_brezo": ["water","matches","knife"],
	"coast_alisos": ["rope","water","seeds"],
	"coast_vigia": ["tuna","lamp","bandage"],
	"coast_junco": ["gloves","stew","water"],
	"coast_arco": ["hat","rope","ration"],
	"coast_horizonte": ["aid","stew","matches"],
}

# Name, inventory type, unit weight, effect, quantity.
const ITEMS := {
	"ration": ["Lata de comida","food",.35,32.0,1],
	"pantry": ["Lata de comida","food",.35,32.0,3],
	"stew": ["Lata de guiso","food",.5,35.0,1],
	"tuna": ["Lata de atun","food",.3,18.0,1],
	"fig": ["Higo","food",.1,12.0,1],
	"orange": ["Naranja","food",.2,20.0,1],
	"water": ["Botella de agua llena","water",.6,35.0,1],
	"aid": ["Vendaje","medical",.38,40.0,1],
	"bandage": ["Venda","medical",.12,24.0,1],
	"matches": ["Cerillas","tool_matches",.05,0.0,4],
	"rope": ["Cuerda","resource",.1,0.0,1],
	"seeds": ["Semillas","resource",.05,0.0,3],
	"lamp": [GameConst.HEADLAMP_ITEM_NAME,"clothing",.22,0.0,1],
	"knife": ["Cuchillo","weapon",.35,0.0,1],
	"axe": ["Hacha","tool_axe",1.2,0.0,1],
	"gloves": ["Guantes survival","clothing",.3,.08,1],
	"hat": ["Sombrero de pescador","clothing",.2,.07,1],
}

static func is_supply(id: String) -> bool:
	if id.begins_with("ferrera_"):
		return true
	var split := id.rfind("_")
	return split > 0 and id.substr(split+1) in SLOTS and STORES.has(id.left(split))

static func place(world, id: String, key: String, surface: Vector3, aisle := Vector3.INF) -> void:
	var spec: Array = ITEMS[key]
	var label: String = spec[0]
	var kind: String = spec[1]
	var item := {"id":id,"name":label,"type":kind,"weight":spec[2],"use":spec[3],"qty":spec[4],
		"pos":surface+Vector3.UP*.045,"fixed_floor":true,"floor_y":surface.y+.005,
		"paths":world._get_drop_model_paths(label,kind),"scale":world._get_drop_scale(label,kind)}
	if key == "pantry":
		item.merge({"paths":["res://assets/models/environment/heritage/conservas.glb"],"scale":1.0,"rot":Vector3(0,180,0)},true)
	elif key == "water":
		# Stand the angled drinking grip upright on the shelf.
		item.rot = Vector3(-1.27,180,4.16)
		item.scale = .013
	elif key == "knife":
		item.merge({"paths":[GameConst.KNIFE_MODEL],"scale":.55,"rot":Vector3(0,38,82)},true)
	elif key == "axe":
		item.rot = Vector3(0,80,0)
	elif key == "aid" or kind=="clothing":
		item.rot = Vector3.ZERO
	# Table sockets are only .78 m apart. A metre-wide ground trigger also
	# covers the neighbour when aiming diagonally from the aisle.
	item.pickup_size = Vector3(.39,.29,.39) if aisle.is_finite() else Vector3(.54,.39,.54)
	world._create_pickup_item(item)
	var action: WorldAction = world.world_actions_by_id.get(id)
	if aisle.is_finite() and is_instance_valid(action):
		action.set_meta(&"bot_approach",aisle)

static func provisions(world, id: String, at: Vector3, along := Vector3.BACK) -> void:
	var items: Array = STORES[id]
	for i in SLOTS.size():
		place(world,id+"_"+SLOTS[i],items[i],at+along*(i*.78))
