extends Resource
class_name Item

@export var item_name := ""
@export var item_type := ""
@export var weight := 0.0
@export var quantity := 1
@export var use_value := 0.0
@export var durability := 100.0
@export var max_durability := 100.0
@export var storage_capacity := 0
var spoilage := 0.0
var spoilage_rate := 0.0
# Objetos guardados dentro del contenedor (mochila). Solo se usa cuando el
# objeto está tirado en el suelo o sin equipar; al equiparse la mochila su
# contenido se fusiona de nuevo con el inventario plano.
var contents: Array = []
# Stable cargo compartment; independent of sorting and display indices.
var cargo_location := ""
var stack_separated := false
# Humedad propia de la prenda (0-1). Solo la ropa equipada se moja con la
# lluvia o el agua; una muda seca en la mochila se conserva seca.
var wetness := 0.0

const DRINK_BOTTLES := ["Botella", "Botella de agua", "Botella de agua llena"]
const TORCH_CAPACITY := 600.0
const TORCH_BURN_RATE := 2.0
const PERISHABLE_FOODS := {
	"Carne cruda": 0.5,
	"Carne cruda de ave": 0.5,
	"Carne cruda de ciervo": 0.5,
	"Carne cruda de zorro": 0.5,
	"Carne cruda de oso": 0.5,
	"Carne cruda de lobo": 0.5,
	"Carne asada en palo": 0.3,
	"Carne asada de oso": 0.35,
	"Carne asada de ciervo": 0.35,
	"Carne asada de lobo": 0.3,
	"Carne asada de zorro": 0.3,
	"Carne asada de ave": 0.3,
	"Carne cocinada": 0.3,
	"Carne ensartada": 0.4,
	"Carne seca": 0.04,
	"Pez crudo": 0.9,
	"Pez ensartado": 0.7,
	"Pez cocinado": 0.4,
	"Naranja": 0.25,
	"Higo": 0.25,
	"Bayas silvestres": 0.35,
	"Seta amanita": 0.3,
	"Seta boletus": 0.3,
	"Seta champinon": 0.3,
	"Carne humana": 0.6,
}

const CLOTHING_STORAGE := {
	"Camiseta": 2,
	"Pantalones": 3,
	"Zapatillas": 0,
	"Guantes survival": 1,
	"Botas survival": 0,
	"Botas militares": 0,
	"Pantalones militares": 4,
	"Guantes militares": 1,
	"Pantalones militares azules": 4,
	"Pantalones militares negros II": 4,
	"Pantalones camuflaje": 4,
	"Pantalones camuflaje desert": 4,
	"Chaqueta militar": 5,
	"Chaqueta militar azul": 5,
	"Chaqueta militar negra II": 5,
	"Chaqueta camuflaje": 5,
	"Chaqueta camuflaje desert": 5,
	"Guantes de trabajo": 1,
	"Sombrero de pescador": 0,
	"Pasamontañas": 0,
	"Pasamontañas navideño": 0,
	"Chaqueta de piel": 3,
	"Pantalones de piel": 3,
	"Botas de piel": 0,
	"Guantes de piel": 1,
	"Gorro de piel": 0,
	"Tocado de piel animal": 0,
	"Casco militar": 0,
	"Chaqueta de otoño": 4,
	"Chaqueta militar digital": 4,
	"Pantalones de senderismo": 4,
	"Pantalones cargo con rodilleras": 4,
	"Botas de montaña": 0,
	"Gorra militar": 0,
	"Gorro de otoño": 0,
	"Linterna frontal": 0,
}

## Pose packets carry only a public name, never the inventory item itself.
static func is_food_visual_name(label: String) -> bool:
	return PERISHABLE_FOODS.has(label) or label in ["Seta", "Verduras", "Bayas", "Moras", "Carne asada", "Comida caducada"] \
		or label.trim_suffix(" abierta") in ["Lata de comida", "Lata de guiso", "Lata de atun"]

static func create(new_name: String, new_type: String, new_weight: float, new_quantity := 1, new_use_value := 0.0):
	if new_name in [preload("res://scripts/Shotgun.gd").NAME,preload("res://scripts/Shotgun.gd").LEGACY_NAME]:
		new_name=preload("res://scripts/Shotgun.gd").NAME
		new_type="weapon_rifle"
		new_weight=3.2
	var item = load("res://scripts/Item.gd").new()
	item.item_name = new_name
	item.item_type = new_type
	item.weight = new_weight
	item.quantity = new_quantity
	item.use_value = new_use_value
	if new_type == "tool_matches":
		# One physical box, with ten charges stored in durability.
		item.quantity = 1
		item.max_durability = 10.0
		item.durability = 10.0
	if new_type == "tool_torch":
		item.max_durability = TORCH_CAPACITY
		item.durability = TORCH_CAPACITY
	if new_type == "clothing" and CLOTHING_STORAGE.has(new_name):
		item.storage_capacity = CLOTHING_STORAGE[new_name]
	return item

func is_lit_torch() -> bool:
	return item_type == "tool_torch" and quantity == 1 and durability > 0.0 and get_meta("torch_lit", false)

static func is_portioned(label: String) -> bool:
	return label in ["Botella de agua", "Botella de agua llena"] or label.ends_with(" abierta")

func duplicate_stack():
	var dup = load("res://scripts/Item.gd").create(item_name, item_type, weight, quantity, use_value)
	dup.durability = durability
	dup.max_durability = max_durability
	dup.storage_capacity = storage_capacity
	dup.cargo_location = cargo_location
	dup.stack_separated = stack_separated
	dup.spoilage = spoilage
	dup.spoilage_rate = spoilage_rate
	dup.wetness = wetness
	for c in contents:
		if c != null:
			dup.contents.append(c.duplicate_stack())
	for key in get_meta_list():
		if str(key) == "equipped_slot":
			continue
		dup.set_meta(key, get_meta(key))
	return dup

func can_stack_with(other, manual := false) -> bool:
	if other != null and not manual and (stack_separated or other.stack_separated or (not cargo_location.is_empty() and not other.cargo_location.is_empty() and cargo_location != other.cargo_location)):
		return false
	if other == null or item_name != other.item_name or item_type != other.item_type or use_value != other.use_value:
		return false
	if item_type == "tool_matches":
		return false # each box keeps its own remaining-charge state
	# For bottles and opened cans durability is the contents of each unit,
	# not wear that can be averaged across a stack.
	if is_portioned(item_name) and durability != other.durability:
		return false
	# A lit torch burns individually; unlit ones stack whether the torch_lit
	# flag was stored (picked up) or never set (crafted/dropped).
	if item_type == "tool_torch":
		if bool(get_meta("torch_lit", false)) or bool(other.get_meta("torch_lit", false)):
			return false
	# A container with items inside never merges into another stack.
	if not contents.is_empty() or not other.contents.is_empty():
		return false
	# Used tools still stack by weighted average.
	if weight != other.weight or max_durability != other.max_durability or storage_capacity != other.storage_capacity:
		return false
	var meta_count: int = get_meta_list().size()
	var other_meta_count: int = other.get_meta_list().size()
	if item_type == "tool_torch":
		if has_meta("torch_lit"):
			meta_count -= 1
		if other.has_meta("torch_lit"):
			other_meta_count -= 1
	if meta_count != other_meta_count:
		return false
	for key in get_meta_list():
		if item_type == "tool_torch" and key == "torch_lit":
			continue
		if not other.has_meta(key) or get_meta(key) != other.get_meta(key):
			return false
	if is_perishable() and absf(spoilage - other.spoilage) > 25.0:
		return false
	# Una prenda mojada no se funde con una seca: conservan su estado.
	if absf(wetness - other.wetness) > 0.05:
		return false
	return true

func to_dict() -> Dictionary:
	var d := {
		"name": item_name,
		"type": item_type,
		"weight": weight,
		"quantity": quantity,
		"use_value": use_value,
		"durability": durability,
		"max_durability": max_durability,
		"storage_capacity": storage_capacity
	}
	d["cargo_location"] = cargo_location
	d["stack_separated"] = stack_separated
	if is_lit_torch():
		d["torch_lit"] = true
	if wetness > 0.001:
		d["wetness"] = wetness
	if is_perishable():
		d["spoilage"] = spoilage
	if has_meta("clothing_camo"):
		d["clothing_camo"] = bool(get_meta("clothing_camo"))
	if item_name == "Chaleco táctico":
		for flag in ["player_dropped", "vest_mags_granted"]:
			if get_meta(flag, false):
				d[flag] = true
	if has_meta("clothing_color"):
		var c: Color = get_meta("clothing_color")
		d["clothing_color"] = [c.r, c.g, c.b, c.a]
	if has_meta("pelt_species"):
		d["pelt_species"] = str(get_meta("pelt_species"))
	if has_meta("species"):
		d["species"] = str(get_meta("species"))
	if not contents.is_empty():
		var cdata: Array = []
		for c in contents:
			if c != null:
				cdata.append(c.to_dict())
		d["contents"] = cdata
	return d

static func from_dict(data: Dictionary):
	var item = load("res://scripts/Item.gd").create(
		str(data.get("name", "")),
		str(data.get("type", "")),
		float(data.get("weight", 0.0)),
		int(data.get("quantity", 1)),
		float(data.get("use_value", 0.0))
	)
	item.durability = float(data.get("durability", 100.0))
	item.max_durability = float(data.get("max_durability", 100.0))
	if item.item_type == "tool_torch":
		item.max_durability = TORCH_CAPACITY
		item.durability = clampf(float(data.get("durability", TORCH_CAPACITY)), 0.0, TORCH_CAPACITY)
		if item.quantity == 1 and item.durability > 0.0 and data.get("torch_lit", false):
			item.set_meta("torch_lit", true)
	item.storage_capacity = int(data.get("storage_capacity", 0))
	item.cargo_location = str(data.get("cargo_location", ""))
	item.stack_separated = bool(data.get("stack_separated", false))
	item.spoilage = float(data.get("spoilage", 0.0))
	item.wetness = float(data.get("wetness", 0.0))
	# Older saves used the generic "tool" type for the axe. Normalize it so
	# hands, inventory thumbnails and tree interaction all use the axe model.
	if item.item_name == "Hacha" and item.item_type in ["tool", "axe_tool"]:
		item.item_type = "tool_axe"
	if item.item_type == "tool_matches":
		# Migrate old saves where quantity represented the ten uses.
		var old_quantity := int(data.get("quantity", 1))
		item.quantity = 1
		item.max_durability = float(data.get("max_durability", 10.0))
		item.durability = float(data.get("durability", old_quantity if old_quantity > 1 else 10))
	if item.item_type == "clothing" and item.storage_capacity == 0 and CLOTHING_STORAGE.has(item.item_name):
		item.storage_capacity = CLOTHING_STORAGE[item.item_name]
	if data.has("clothing_camo") and item.item_type in ["clothing", "backpack"]:
		item.set_meta("clothing_camo", bool(data["clothing_camo"]))
	if item.item_name == "Chaleco táctico":
		for flag in ["player_dropped", "vest_mags_granted"]:
			if data.get(flag, false):
				item.set_meta(flag, true)
	if data.has("clothing_color") and item.item_type == "clothing":
		var c_arr = data["clothing_color"]
		if c_arr is Array and c_arr.size() >= 3:
			item.set_meta("clothing_color", Color(float(c_arr[0]), float(c_arr[1]), float(c_arr[2]), float(c_arr[3]) if c_arr.size() > 3 else 1.0))
	if data.has("pelt_species"):
		item.set_meta("pelt_species", str(data["pelt_species"]))
	if data.has("species"):
		item.set_meta("species", str(data["species"]))
	if data.has("contents") and data["contents"] is Array:
		for cd in data["contents"]:
			if cd is Dictionary:
				var ci = from_dict(cd)
				if ci != null:
					item.contents.append(ci)
	return item

func is_broken() -> bool:
	return durability <= 0.0

func reduce_durability(amount: float) -> void:
	var eff := amount
	if item_name == "Palo afilado":
		eff = amount * 3.5
	elif not (item_type in ["food", "water", "tool_matches", "tool_torch"]):
		eff = amount * 0.45
	durability = max(0.0, durability - eff)

func durability_pct() -> float:
	if max_durability <= 0.0:
		return 1.0
	return durability / max_durability

func is_perishable() -> bool:
	if item_type != "food":
		return false
	if item_name.begins_with("Lata de "):
		return false
	return PERISHABLE_FOODS.has(item_name)

func get_spoilage_rate() -> float:
	if not is_perishable():
		return 0.0
	return PERISHABLE_FOODS[item_name]

func spoil_state() -> int:
	# 0 = fresh, 1 = edible, 2 = rotten
	if spoilage >= 100.0:
		return 2
	if spoilage >= 50.0:
		return 1
	return 0

func spoil_state_label() -> String:
	match spoil_state():
		2:
			return "PODRIDO"
		1:
			return "CADUCADO"
		_:
			return "FRESCO"

func spoil_state_color() -> Color:
	match spoil_state():
		2:
			return Color(0.8, 0.2, 0.15)
		1:
			return Color(0.92, 0.78, 0.30)
		_:
			return Color(0.5, 0.8, 0.3)

func wet_state() -> int:
	# 0 = seca, 1 = húmeda, 2 = mojada, 3 = empapada
	if wetness >= 0.8:
		return 3
	if wetness >= 0.45:
		return 2
	if wetness > 0.02:
		return 1
	return 0

func wet_state_label() -> String:
	match wet_state():
		3:
			return "EMPAPADO"
		2:
			return "MOJADO"
		1:
			return "HÚMEDO"
		_:
			return "SECO"

func wet_state_color() -> Color:
	match wet_state():
		3:
			return Color(0.30, 0.60, 1.0)
		2:
			return Color(0.40, 0.70, 0.95)
		_:
			return Color(0.55, 0.75, 0.85)

func is_wet() -> bool:
	return wet_state() > 0

func tick_spoilage(delta: float) -> void:
	if not is_perishable():
		return
	var rate := get_spoilage_rate()
	if rate <= 0.0:
		return
	spoilage = min(100.0, spoilage + rate * delta)
