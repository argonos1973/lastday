extends Node
class_name CraftingSystem

const ItemScript = preload("res://scripts/Item.gd")

const CAMPFIRE := {
	"inputs": GameConst.CAMPFIRE_INPUTS,
	"output": { "name": "Fogata", "type": "campfire", "weight": 0.0, "use_value": 0.0 },
	"label": "Construir fogata con troncos"
}

# Each recipe: { "inputs": { "item_name": amount, ... }, "output": { "name": ..., "type": ..., "weight": ..., "use_value": ... }, "label": "..." }
const RECIPES := [
	{
		"inputs": { "Palo": 1, "Cuchillo": 1 },
		"output": { "name": "Palo afilado", "type": "tool_spear", "weight": 0.3, "use_value": 0.0 },
		"label": "Afilar palo con cuchillo/hacha"
	},
	{
		"inputs": { "Piedra": 2 },
		"output": { "name": "Piedra afilada", "type": "resource", "weight": 0.25, "use_value": 0.0, "quantity": 1, "durability": 45.0, "max_durability": 45.0 },
		"label": "Golpear 2 piedras para lascar una piedra afilada"
	},
	{
		"inputs": { "Palo": 1, "Piedra afilada": 1, "Cuerda": 1 },
		"consumed_tools": ["Piedra afilada"],
		"output": { "name": "Cuchillo de piedra", "type": "weapon", "weight": 0.3, "use_value": 10.0, "durability": 60.0, "max_durability": 60.0 },
		"label": "Atar piedra afilada a un palo para crear cuchillo de piedra"
	},
	{
		"inputs": { "Palo": 1, "Hueso": 1, "Cuerda": 1 },
		"output": { "name": "Cuchillo de hueso", "type": "weapon", "weight": 0.25, "use_value": 12.0, "durability": 80.0, "max_durability": 80.0 },
		"label": "Tallar hueso y atarlo para crear cuchillo de hueso"
	},
	{
		"inputs": { "Palo": 1, "Piedra": 1, "Cuerda": 1 },
		"output": { "name": "Hacha de piedra", "type": "tool_axe", "weight": 1.1, "use_value": 0.0, "durability": 65.0, "max_durability": 65.0 },
		"label": "Atar piedra a un palo para fabricar hacha de piedra"
	},
	{
		"inputs": { "Palo": 1, "Piedra": 1, "Cuerda": 1 },
		"output": { "name": "Azada de piedra", "type": "tool_hoe", "weight": 1.0, "use_value": 0.0, "durability": 8.0, "max_durability": 8.0 },
		"label": "Atar piedra a un palo para fabricar azada de piedra (2 usos)"
	},
	{
		"inputs": { "Palo afilado": 1, "Cuerda": 1 },
		"output": { "name": "Caña de pescar", "type": "tool_fishing", "weight": 0.4, "use_value": 0.0, "durability": 3.0, "max_durability": 3.0 },
		"label": "Unir cuerda y palo afilado para crear una caña (3 usos)"
	},
	{
		"inputs": { "Palo afilado": 1, "Piedra": 1 },
		"output": { "name": "Lanza", "type": "weapon", "weight": 0.8, "use_value": 15.0, "durability": 80.0, "max_durability": 80.0 },
		"label": "Crear lanza con punta de piedra"
	},
	{
		"inputs": { "Palo afilado": 1, "Hueso": 1, "Cuerda": 1 },
		"output": { "name": "Lanza de hueso", "type": "weapon", "weight": 0.75, "use_value": 20.0, "durability": 110.0, "max_durability": 110.0 },
		"label": "Crear lanza de caza con punta de hueso"
	},
	{
		"inputs": { "Palo": 2, "Cuerda": 1, "Cuchillo": 1 },
		"output": { "name": "Arco de madera", "type": "weapon_bow", "weight": 0.9, "use_value": 0.0, "durability": 120.0, "max_durability": 120.0 },
		"label": "Tallar arco de madera con cuerda"
	},
	{
		"inputs": { "Palo": 2, "Tendón": 2, "Hueso": 1, "Cuchillo": 1 },
		"output": { "name": "Arco reforzado", "type": "weapon_bow", "weight": 1.1, "use_value": 0.0, "durability": 180.0, "max_durability": 180.0 },
		"label": "Fabricar arco reforzado con hueso y tendones"
	},
	{
		"inputs": { "Palo": 1, "Pluma": 2, "Cuchillo": 1 },
		"output": { "name": "Flecha de madera", "type": "ammo_arrow", "weight": 0.05, "use_value": 3.0, "quantity": 3 },
		"label": "Tallar 3 flechas de madera con plumas"
	},
	{
		"inputs": { "Palo": 1, "Piedra": 1, "Pluma": 2, "Cuchillo": 1 },
		"output": { "name": "Flecha de piedra", "type": "ammo_arrow", "weight": 0.06, "use_value": 3.0, "quantity": 3 },
		"label": "Fabricar 3 flechas con punta de piedra"
	},
	{
		"inputs": { "Palo": 1, "Hueso": 1, "Pluma": 2, "Cuchillo": 1 },
		"output": { "name": "Flecha de hueso", "type": "ammo_arrow", "weight": 0.06, "use_value": 3.0, "quantity": 3 },
		"label": "Fabricar 3 flechas con punta de hueso"
	},
	{
		"inputs": { "Palo": 1, "Cuchillo": 1 },
		"output": { "name": "Flecha improvisada", "type": "ammo_arrow", "weight": 0.04, "use_value": 3.0, "quantity": 3 },
		"label": "Tallar 3 flechas improvisadas sin plumas"
	},
	{
		"inputs": { "Cuerda": 1, "Piedra": 3 },
		"output": { "name": "Boleadoras", "type": "weapon_bola", "weight": 0.65, "use_value": 0.0, "quantity": 1 },
		"label": "Atar 3 piedras con cuerda para hacer boleadoras"
	},
	{
		"inputs": { "Trapos": 2, "Piedra": 3 },
		"output": { "name": "Boleadoras", "type": "weapon_bola", "weight": 0.65, "use_value": 0.0, "quantity": 1 },
		"label": "Atar 3 piedras con 2 trapos para hacer boleadoras"
	},
	{
		"inputs": { "Tendón": 1 },
		"output": { "name": "Cuerda", "type": "resource", "weight": 0.1, "use_value": 0.0, "quantity": 1 },
		"label": "Trenzar tendón seco para hacer una cuerda resistente"
	},
	{
		"inputs": { "Carne cocinada": 1, "Palo": 1, "Cuchillo": 1 },
		"output": { "name": "Carne seca", "type": "food", "weight": 0.25, "use_value": 30.0, "quantity": 1 },
		"label": "Cortar y curar carne cocinada en tiras de carne seca (no caduca rápido)"
	},
	{
		"inputs": { "Palo": 1, "Cuerda": 1 },
		"output": { "name": "Caña simple", "type": "tool_fishing", "weight": 0.3, "use_value": 0.0 },
		"label": "Crear caña simple con cuerda"
	},
	{
		"inputs": { "Tronco": 1, "Cuchillo": 1 },
		"output": { "name": "Palo", "type": "resource", "weight": 0.15, "use_value": 0.0, "quantity": 2 },
		"label": "Tallar tronco con cuchillo/hacha para hacer 2 palos"
	},
	{
		"inputs": { "Palo afilado": 1, "Carne cruda de lobo": 1 },
		"output": { "name": "Carne ensartada", "type": "food", "weight": 0.4, "use_value": 15.0, "species": "lobo" },
		"label": "Ensartar carne de lobo en palo"
	},
	{
		"inputs": { "Palo afilado": 1, "Carne cruda": 1 },
		"output": { "name": "Carne ensartada", "type": "food", "weight": 0.5, "use_value": 20.0 },
		"label": "Ensartar carne en palo"
	},
	{
		"inputs": { "Palo afilado": 1, "Carne cruda de ciervo": 1 },
		"output": { "name": "Carne ensartada", "type": "food", "weight": 0.5, "use_value": 20.0, "species": "ciervo" },
		"label": "Ensartar carne de ciervo en palo"
	},
	{
		"inputs": { "Palo afilado": 1, "Carne cruda de zorro": 1 },
		"output": { "name": "Carne ensartada", "type": "food", "weight": 0.4, "use_value": 15.0, "species": "zorro" },
		"label": "Ensartar carne de zorro en palo"
	},
	{
		"inputs": { "Palo afilado": 1, "Carne cruda de ave": 1 },
		"output": { "name": "Carne ensartada", "type": "food", "weight": 0.35, "use_value": 16.0, "species": "ave" },
		"label": "Ensartar carne de ave en palo"
	},
	{
		"inputs": { "Palo afilado": 1, "Carne cruda de oso": 1 },
		"output": { "name": "Carne ensartada", "type": "food", "weight": 0.5, "use_value": 22.0, "species": "oso" },
		"label": "Ensartar carne de oso en palo"
	},
	{
		"inputs": { "Palo afilado": 1, "Pez crudo": 1 },
		"output": { "name": "Pez ensartado", "type": "food", "weight": 0.45, "use_value": 18.0, "species": "pez" },
		"label": "Ensartar pez en palo"
	},
	CAMPFIRE,
	{
		"inputs": { "Palo": 11 },
		"output": { "name": "Refugio", "type": "shelter", "weight": 0.0, "use_value": 0.0 },
		"label": "Construir refugio con palos"
	},
	{
		"inputs": { "ANY_PELT": 4, "Cuchillo": 1 },
		"output": { "name": "Chaqueta de piel", "type": "clothing", "weight": 1.8, "use_value": 0.0, "durability": 300.0, "max_durability": 300.0 },
		"label": "Coser una chaqueta resistente con pieles"
	},
	{
		"inputs": { "ANY_PELT": 2, "Cuchillo": 1 },
		"output": { "name": "Botas de piel", "type": "clothing", "weight": 1.0, "use_value": 0.0, "durability": 300.0, "max_durability": 300.0 },
		"label": "Fabricar botas de piel"
	},
	{
		"inputs": { "ANY_PELT": 1, "Cuchillo": 1 },
		"output": { "name": "Guantes de piel", "type": "clothing", "weight": 0.35, "use_value": 0.0, "durability": 300.0, "max_durability": 300.0 },
		"label": "Coser unos guantes de piel"
	},
	{
		"inputs": { "ANY_PELT": 3, "Cuchillo": 1 },
		"output": { "name": "Pantalones de piel", "type": "clothing", "weight": 1.2, "use_value": 0.0, "durability": 300.0, "max_durability": 300.0 },
		"label": "Coser unos pantalones de piel"
	},
	{
		"inputs": { "ANY_PELT": 2, "Trapos": 1, "Cuchillo": 1 },
		"output": { "name": "Gorro de piel", "type": "clothing", "weight": 0.35, "use_value": 0.0, "durability": 300.0, "max_durability": 300.0 },
		"label": "Coser un gorro de piel"
	},
	{
		"inputs": { "ANY_PELT": 3, "Cuchillo": 1 },
		"output": { "name": "Tocado de piel animal", "type": "clothing", "weight": 0.7, "use_value": 0.0, "durability": 300.0, "max_durability": 300.0 },
		"label": "Crear un tocado de piel animal"
	},
	{
		"inputs": { "Palo": 1, "Trapos": 1 },
		"output": { "name": "Antorcha", "type": "tool_torch", "weight": 0.3, "use_value": 0.0, "durability": 600.0, "max_durability": 600.0 },
		"label": "Crear antorcha con palo y trapos"
	},
	{
		"inputs": { "Trapos": 2 },
		"output": { "name": "Cuerda", "type": "resource", "weight": 0.1, "use_value": 0.0, "quantity": 1 },
		"label": "Trenzar 2 trapos para hacer una cuerda"
	},
	{
		"inputs": { "Trapos": 3 },
		"output": { "name": "Venda", "type": "medical", "weight": 0.12, "use_value": 24.0, "quantity": 1 },
		"label": "Enrollar 3 trapos para hacer una venda"
	},
	{
		"inputs": { "Pantalones militares": 1, "Cuchillo": 1 },
		"output": { "name": "Trapos", "type": "resource", "weight": 0.05, "use_value": 0.0, "quantity": 2 },
		"label": "Cortar pantalones militares con cuchillo para hacer trapos"
	},
	{
		"inputs": { "Pantalones militares azules": 1, "Cuchillo": 1 },
		"output": { "name": "Trapos", "type": "resource", "weight": 0.05, "use_value": 0.0, "quantity": 2 },
		"label": "Cortar pantalones militares azules con cuchillo para hacer trapos"
	},
	{
		"inputs": { "Pantalones militares negros II": 1, "Cuchillo": 1 },
		"output": { "name": "Trapos", "type": "resource", "weight": 0.05, "use_value": 0.0, "quantity": 2 },
		"label": "Cortar pantalones militares negros con cuchillo para hacer trapos"
	},
	{
		"inputs": { "Pantalones camuflaje": 1, "Cuchillo": 1 },
		"output": { "name": "Trapos", "type": "resource", "weight": 0.05, "use_value": 0.0, "quantity": 2 },
		"label": "Cortar pantalones camuflaje con cuchillo para hacer trapos"
	},
	{
		"inputs": { "Pantalones camuflaje desert": 1, "Cuchillo": 1 },
		"output": { "name": "Trapos", "type": "resource", "weight": 0.05, "use_value": 0.0, "quantity": 2 },
		"label": "Cortar pantalones camuflaje desert con cuchillo para hacer trapos"
	},
	{
		"inputs": { "Chaqueta militar": 1, "Cuchillo": 1 },
		"output": { "name": "Trapos", "type": "resource", "weight": 0.05, "use_value": 0.0, "quantity": 3 },
		"label": "Cortar chaqueta militar con cuchillo para hacer trapos"
	},
	{
		"inputs": { "Chaqueta militar azul": 1, "Cuchillo": 1 },
		"output": { "name": "Trapos", "type": "resource", "weight": 0.05, "use_value": 0.0, "quantity": 3 },
		"label": "Cortar chaqueta militar azul con cuchillo para hacer trapos"
	},
	{
		"inputs": { "Chaqueta militar negra II": 1, "Cuchillo": 1 },
		"output": { "name": "Trapos", "type": "resource", "weight": 0.05, "use_value": 0.0, "quantity": 3 },
		"label": "Cortar chaqueta militar negra con cuchillo para hacer trapos"
	},
	{
		"inputs": { "Chaqueta camuflaje": 1, "Cuchillo": 1 },
		"output": { "name": "Trapos", "type": "resource", "weight": 0.05, "use_value": 0.0, "quantity": 3 },
		"label": "Cortar chaqueta camuflaje con cuchillo para hacer trapos"
	},
	{
		"inputs": { "Chaqueta camuflaje desert": 1, "Cuchillo": 1 },
		"output": { "name": "Trapos", "type": "resource", "weight": 0.05, "use_value": 0.0, "quantity": 3 },
		"label": "Cortar chaqueta camuflaje desert con cuchillo para hacer trapos"
	},
	{
		"inputs": { "Guantes militares": 1, "Cuchillo": 1 },
		"output": { "name": "Trapos", "type": "resource", "weight": 0.05, "use_value": 0.0, "quantity": 1 },
		"label": "Cortar guantes militares con cuchillo para hacer trapos"
	},
	{
		"inputs": { "Camiseta": 1, "Cuchillo": 1 },
		"output": { "name": "Trapos", "type": "resource", "weight": 0.05, "use_value": 0.0, "quantity": 2 },
		"label": "Cortar camiseta con cuchillo para hacer trapos"
	},
	{
		"inputs": { "Pantalones": 1, "Cuchillo": 1 },
		"output": { "name": "Trapos", "type": "resource", "weight": 0.05, "use_value": 0.0, "quantity": 2 },
		"label": "Cortar pantalones con cuchillo para hacer trapos"
	},
	{
		"inputs": { "Lata de guiso": 1, "Cuchillo": 1 },
		"output": { "name": "Lata de guiso abierta", "type": "food", "weight": 0.5, "use_value": 35.0, "quantity": 1, "durability": 100.0, "max_durability": 100.0 },
		"label": "Abrir lata de guiso con cuchillo"
	},
	{
		"inputs": { "Lata de atun": 1, "Cuchillo": 1 },
		"output": { "name": "Lata de atun abierta", "type": "food", "weight": 0.3, "use_value": 18.0, "quantity": 1, "durability": 100.0, "max_durability": 100.0 },
		"label": "Abrir lata de atun con cuchillo"
	},
	{
		"inputs": { "Lata de comida": 1, "Cuchillo": 1 },
		"output": { "name": "Lata de comida abierta", "type": "food", "weight": 0.35, "use_value": 32.0, "quantity": 1, "durability": 100.0, "max_durability": 100.0 },
		"label": "Abrir lata de comida con cuchillo"
	},
]

# Footwear, hats and helmets are never cut into rags — the recipe list has no
# entries for them, and this guard keeps menus/prompts consistent everywhere.
static func is_rag_exempt(item_name: String) -> bool:
	var n := str(item_name)
	return n == "Zapatillas" or n.begins_with("Botas") or n.contains("Casco") or n.contains("Sombrero") or n.begins_with("Gorro") or n.begins_with("Tocado") or n == "Guantes de piel"

# Returns all recipes that can be crafted with the given inventory items
static func get_available_recipes(inventory_items: Array) -> Array:
	var available := []
	for recipe in RECIPES:
		if _can_craft(recipe, inventory_items):
			available.append(recipe)
	return available

# Returns all recipes that use the given item name as an input
static func get_recipes_for_item(item_name: String, item_type: String = "") -> Array:
	var result := []
	for recipe in RECIPES:
		if item_type != "clothing" and str(recipe.get("output", {}).get("name", "")) == "Trapos" and recipe["inputs"].has("Cuchillo"):
			continue
		if recipe["inputs"].has(item_name):
			result.append(recipe)
		elif item_name != "Piedra afilada":
			for input_name in recipe["inputs"]:
				if input_name == "ANY_PELT" and _is_pelt_name(item_name):
					result.append(recipe)
					break
				elif _is_substitute(input_name, item_name):
					result.append(recipe)
					break
				elif input_name == "ANY_CLOTHING" and item_type == "clothing":
					result.append(recipe)
					break
	return result

static func can_craft_with(recipe: Dictionary, inventory_items: Array) -> bool:
	return _can_craft(recipe, inventory_items)

# Check if a recipe can be crafted with inventory + ground items
static func can_craft_with_ground(recipe: Dictionary, inventory_items: Array, ground_items: Array) -> bool:
	return _can_craft_with_ground(recipe, inventory_items, ground_items)

static func consume_inputs(recipe: Dictionary, inventory) -> void:
	for input_name in recipe["inputs"]:
		var needed: int = recipe["inputs"][input_name]
		if _is_recipe_tool(recipe, input_name):
			continue
		if input_name == "ANY_CLOTHING":
			_consume_clothing(inventory, needed)
		elif input_name == "ANY_PELT":
			_consume_pelts(inventory, needed)
		else:
			inventory.consume_item_name(input_name, needed)
			inventory.changed.emit()

static func _can_craft(recipe: Dictionary, inventory_items: Array) -> bool:
	for input_name in recipe["inputs"]:
		var needed: int = recipe["inputs"][input_name]
		var have := 0
		for item in inventory_items:
			if item == null:
				continue
			if _matches_input(input_name, item):
				have += item.quantity
		if have < needed:
			return false
	return true

static func _can_craft_with_ground(recipe: Dictionary, inventory_items: Array, ground_items: Array) -> bool:
	for input_name in recipe["inputs"]:
		var needed: int = recipe["inputs"][input_name]
		var have := 0
		# Count from inventory
		for item in inventory_items:
			if item == null:
				continue
			if _matches_input(input_name, item):
				have += item.quantity
		# Count from ground
		for g in ground_items:
			if _matches_ground_input(input_name, g):
				have += int(g.get("quantity", 1))
		if have < needed:
			return false
	return true

static func _matches_ground_input(input_name: String, g: Dictionary) -> bool:
	if _is_tool(input_name) and float(g.get("durability", 100.0)) <= 0.0:
		return false
	var gname: String = str(g.get("name", ""))
	var gtype: String = str(g.get("type", ""))
	if input_name == "ANY_CLOTHING":
		return gtype == "clothing"
	if input_name == "ANY_PELT":
		return _is_pelt_name(gname)
	if gname == input_name or _is_substitute(input_name, gname):
		return true
	return false

static func _matches_input(input_name: String, item) -> bool:
	if item == null:
		return false
	if _is_tool(input_name) and item.is_broken():
		return false
	if input_name == "ANY_CLOTHING":
		return str(item.item_type) == "clothing"
	if input_name == "ANY_PELT":
		return _is_pelt_name(str(item.item_name))
	if str(item.item_name) == input_name or _is_substitute(input_name, str(item.item_name)):
		return true
	return false

static var craft_error := ""

static func plan_ground_craft(recipe: Dictionary, carried_tools: Array, ground_items: Array, inventory_items: Array = []) -> Dictionary:
	craft_error = ""
	if not RECIPES.has(recipe):
		craft_error = "Receta desconocida."
		return {}
	var sources: Array = []
	for entry in ground_items:
		var item = ItemScript.create(entry.name, entry.type, float(entry.get("weight", 0.0)), int(entry.quantity), float(entry.get("use_value", 0.0)))
		item.durability = float(entry.get("durability", 100.0))
		item.max_durability = float(entry.get("max_durability", 100.0))
		item.spoilage = float(entry.get("spoilage", 0.0))
		sources.append({"item": item, "action": entry.action, "quantity": item.quantity, "durability": item.durability})
	var seen_items: Array = []
	for inv_item in inventory_items:
		if inv_item != null and not seen_items.has(inv_item):
			seen_items.append(inv_item)
			sources.append({"item": inv_item, "action": null, "quantity": inv_item.quantity, "durability": inv_item.durability})
	for item in carried_tools:
		if item != null and _is_tool(str(item.item_name)) and not seen_items.has(item):
			seen_items.append(item)
			sources.append({"item": item, "action": null, "quantity": item.quantity, "durability": item.durability})
	var consumed_pelts: Dictionary = {}
	for input_name in recipe.inputs:
		var needed: int = recipe.inputs[input_name]
		var ordered := sources.duplicate()
		if _is_recipe_tool(recipe, input_name):
			ordered.reverse()
		for source in ordered:
			if needed <= 0:
				break
			if source.quantity <= 0 or not _matches_input(input_name, source.item):
				continue
			var take := mini(needed, int(source.quantity))
			if _is_recipe_tool(recipe, input_name):
				var worn = source.item.duplicate_stack()
				worn.durability = float(source.durability)
				worn.reduce_durability(3.0)
				source.durability = worn.durability
			else:
				source.quantity -= take
				if input_name == "ANY_PELT":
					consumed_pelts[str(source.item.item_name)] = consumed_pelts.get(str(source.item.item_name), 0) + take
			needed -= take
		if needed > 0:
			craft_error = "Faltan materiales cercanos: %dx %s." % [needed, input_name]
			return {}
	var out: Dictionary = recipe.output
	var pelt_species := _dominant_species(consumed_pelts)
	out = _pelt_output(out, pelt_species)
	var output = ItemScript.create(out.name, out.type, out.weight, int(out.get("quantity", 1)), out.use_value)
	if not pelt_species.is_empty():
		output.set_meta("pelt_species", pelt_species)
	if out.has("species"):
		output.set_meta("species", str(out["species"]))
	output.durability = float(out.get("durability", output.durability))
	output.max_durability = float(out.get("max_durability", output.durability))
	return {"sources": sources, "output": output}

static func craft(recipe: Dictionary, inventory) -> bool:
	craft_error = ""
	if not RECIPES.has(recipe):
		craft_error = "Receta desconocida."
		return false
	if not _can_craft(recipe, inventory.items):
		var missing := []
		for input_name in recipe["inputs"]:
			var needed: int = recipe["inputs"][input_name]
			var have := 0
			for item in inventory.items:
				if item != null and _matches_input(input_name, item):
					have += item.quantity
			if have < needed:
				missing.append("%dx %s (tienes %d)" % [needed, input_name, have])
		craft_error = "Faltan materiales: %s" % ", ".join(missing)
		return false
	# Simulate the complete transaction before touching live resources or emitting signals.
	var staged = load("res://scripts/Inventory.gd").new()
	staged.max_slots = inventory.max_slots
	staged.max_weight = inventory.max_weight
	var original_items: Array = inventory.items.duplicate()
	var staged_originals: Array = []
	for item in original_items:
		var copy = item.duplicate_stack()
		# duplicate_stack() quita equipped_slot a propósito; la copia staged debe
		# conservarlo o la ropa/mochila puesta cuenta como carga y el crafteo
		# falla con "no hay espacio" aunque sobren bolsillos.
		if item.has_meta("equipped_slot"):
			copy.set_meta("equipped_slot", str(item.get_meta("equipped_slot")))
		staged.items.append(copy)
		staged_originals.append(copy)
	var consumed_pelts: Dictionary = {}
	for input_name in recipe["inputs"]:
		var needed: int = recipe["inputs"][input_name]
		# Consumir primero las copias sin equipar: la prenda puesta solo alimenta
		# la receta cuando no queda ninguna de repuesto.
		var candidates: Array = []
		for item in staged.items:
			if str(item.get_meta("equipped_slot", "")).is_empty():
				candidates.append(item)
		for item in staged.items:
			if not str(item.get_meta("equipped_slot", "")).is_empty():
				candidates.append(item)
		for item in candidates:
			if needed <= 0:
				break
			if not _matches_input(input_name, item):
				continue
			if _is_recipe_tool(recipe, input_name):
				item.reduce_durability(3.0)
				needed -= item.quantity
			else:
				var taken := mini(needed, int(item.quantity))
				item.quantity -= taken
				needed -= taken
				if input_name == "ANY_PELT":
					consumed_pelts[item.item_name] = consumed_pelts.get(item.item_name, 0) + taken
				if item.quantity <= 0:
					staged.items.erase(item)
		if needed > 0:
			craft_error = "Faltan materiales: " + str(input_name)
			staged.free()
			return false
	var out: Dictionary = recipe["output"]
	# The garment keeps the species of the dominant pelt used — a jacket sewn
	# from wolf pelts keeps the wolf's fur, one from deer pelts the deer's.
	var pelt_species := _dominant_species(consumed_pelts)
	out = _pelt_output(out, pelt_species)
	var new_item = ItemScript.create(out["name"], out["type"], out["weight"], int(out.get("quantity", 1)), out["use_value"])
	if not pelt_species.is_empty():
		new_item.set_meta("pelt_species", pelt_species)
	if out.has("species"):
		new_item.set_meta("species", str(out["species"]))
	if out.has("durability"):
		new_item.durability = float(out["durability"])
		new_item.max_durability = float(out.get("max_durability", out["durability"]))
	if not staged.add_item(new_item):
		craft_error = "No hay espacio o peso disponible para %s." % out["name"]
		staged.free()
		return false
	var committed: Array = []
	for item in staged.items:
		var original_index := staged_originals.find(item)
		if original_index >= 0:
			var original = original_items[original_index]
			original.quantity = item.quantity
			original.durability = item.durability
			original.spoilage = item.spoilage
			committed.append(original)
		else:
			committed.append(item)
	inventory.items = committed
	staged.free()
	inventory.changed.emit()
	return true

static func _consume_clothing(inventory, amount: int) -> void:
	var consumed := 0
	for item in inventory.items.duplicate():
		if consumed >= amount:
			break
		if str(item.item_type) == "clothing":
			var take: int = min(item.quantity, amount - consumed)
			item.quantity -= take
			consumed += take
			if item.quantity <= 0:
				inventory.items.erase(item)
	inventory.changed.emit()

static func _consume_pelts(inventory, amount: int) -> void:
	var consumed := 0
	for item in inventory.items.duplicate():
		if consumed >= amount:
			break
		if not _is_pelt_name(str(item.item_name)):
			continue
		var take: int = mini(item.quantity, amount - consumed)
		item.quantity -= take
		consumed += take
		if item.quantity <= 0:
			inventory.items.erase(item)
	inventory.changed.emit()

static func _is_pelt_name(item_name: String) -> bool:
	return item_name.begins_with("Piel de ")

## The species behind a pelt item name ("Piel de lobo" -> "lobo"). The crafted
## garment keeps this in its `pelt_species` meta so the visual layer can show
## the real animal's fur on the jacket/boots/hat and its head on the tocado.
static func pelt_species_of(pelt_name: String) -> String:
	if not _is_pelt_name(pelt_name):
		return ""
	return pelt_name.trim_prefix("Piel de ").strip_edges()

static func _dominant_species(consumed: Dictionary) -> String:
	if consumed.is_empty():
		return ""
	var best_name := ""
	var best_count := -1
	for pelt_name in consumed:
		if int(consumed[pelt_name]) > best_count:
			best_count = int(consumed[pelt_name])
			best_name = str(pelt_name)
	return pelt_species_of(best_name)

# Species without an animal-head headdress (e.g. bird pelts — the bird has no
# trophy GLB) downgrade the "Tocado de piel animal" recipe output to the
# generic fur cap, which still takes the species' fur texture.
static func _pelt_output(out: Dictionary, pelt_species: String) -> Dictionary:
	if str(out.get("name", "")) != "Tocado de piel animal":
		return out
	if pelt_species.is_empty() or GameConst.PELT_HEADDRESS.has(pelt_species):
		return out
	var downgraded := out.duplicate()
	downgraded["name"] = "Gorro de piel"
	downgraded["weight"] = 0.35
	return downgraded

static func _is_recipe_tool(recipe: Dictionary, input_name: String) -> bool:
	return _is_tool(input_name) and not recipe.get("consumed_tools", []).has(input_name)

static func _is_tool(item_name: String) -> bool:
	return item_name in ["Cuchillo", "Cuchillo de piedra", "Cuchillo de hueso", "Piedra afilada", "Hacha", "Hacha de piedra", "Azada", "Azada de piedra", "Pala", "Martillo", "Pico", "Cerillas"]

# Returns true if 'have' can substitute for 'needed' in a recipe (e.g. Hacha for Cuchillo)
static func _is_substitute(needed: String, have: String) -> bool:
	if needed == "Cuchillo" and have in ["Hacha", "Hacha de piedra", "Cuchillo de piedra", "Cuchillo de hueso", "Piedra afilada"]:
		return true
	if needed == "Hacha" and have == "Hacha de piedra":
		return true
	if needed == "Cuerda" and have == "Tendón":
		return true
	return false

static func get_recipe_label(recipe: Dictionary) -> String:
	return recipe.get("label", "Combinar")

static func get_recipe_inputs_text(recipe: Dictionary) -> String:
	var parts := []
	for input_name in recipe["inputs"]:
		var amount: int = recipe["inputs"][input_name]
		if _is_recipe_tool(recipe, input_name):
			parts.append("%s (se desgasta)" % input_name)
		elif input_name == "ANY_CLOTHING":
			parts.append("%dx Ropa (cualquiera)" % amount)
		elif input_name == "ANY_PELT":
			parts.append("%dx Piel animal (cualquiera)" % amount)
		else:
			parts.append("%dx %s" % [amount, input_name])
	return " + ".join(parts)
