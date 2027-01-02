extends CharacterBody3D
class_name PlayerController

@export_group("Rifle Strap")
@export var strap_width: float = 0.10
@export var strap_body_offset: float = 0.06
@export var strap_segment_count: int = 128
@export var strap_smoothing: float = 12.0
@export var strap_curvature: float = 1.0
@export var strap_sag: float = 0.06
@export var strap_uv_tile: float = 4.0
@export var strap_debug_points: bool = false

const CharacterFaces = preload("res://scripts/CharacterFaces.gd")
const WaterContact = preload("res://scripts/WaterContact.gd")
const WarDamage = preload("res://scripts/WarDamage.gd")
const VehicleShots = preload("res://scripts/VehicleShots.gd")
const FieldOptics = preload("res://scripts/FieldOptics.gd")
const SouthCaves = preload("res://scripts/SouthCaves.gd")
const RoadFooting = preload("res://scripts/RoadFooting.gd")
const ConsumptionPose = preload("res://scripts/ConsumptionPose.gd")
const SurvivalStatsScript = preload("res://scripts/SurvivalStats.gd")
const InventoryScript = preload("res://scripts/Inventory.gd")
const ItemScript = preload("res://scripts/Item.gd")
const InteractionRaycastScript = preload("res://scripts/InteractionRaycast.gd")
const PlayerEquipmentScript = preload("res://scripts/PlayerEquipment.gd")
const PlayerHandsScript = preload("res://scripts/PlayerHands.gd")
const CraftingSystemScript = preload("res://scripts/CraftingSystem.gd")
const GraphicsSettingsScript = preload("res://scripts/GraphicsSettings.gd")
const RifleStrapScript = preload("res://scripts/RifleStrap.gd")
const CharacterGrooming = preload("res://scripts/CharacterGrooming.gd")
const GameLang = preload("res://scripts/GameLang.gd")
const REAL_BOTTLE_MODEL := "res://assets/external/kenney_survival_kit/Models/GLB format/bottle.glb"
const REAL_PLASTIC_BOTTLE_MODEL := "res://assets/models/props/plastic_water_bottle.glb"
const REAL_WOOD_MODEL := "res://assets/external/kenney_survival_kit/Models/GLB format/resource-wood.glb"
const REAL_STONE_MODEL := "res://assets/models/props/lake/lake_boulder_0.glb"
const REAL_AXE_MODEL := "res://assets/models/props/simple_axe.glb"
const REAL_HOE_MODEL := "res://assets/models/props/tools/tool_hoe.glb"
const REAL_SHOVEL_MODEL := "res://assets/models/props/tools/tool_shovel.glb"
const REAL_HAMMER_MODEL := "res://assets/external/kenney_survival_kit/Models/GLB format/tool-hammer.glb"
const REAL_PICKAXE_MODEL := "res://assets/models/props/tools/tool_pickaxe.glb"
const REAL_BACKPACK_MODEL := GameConst.BACKPACK_MODEL
const REAL_MEAT_ON_STICK_MODEL := "res://assets/models/props/cc0_-_raw_meat_4.glb"
const REAL_WOOD_STICK_MODEL := "res://assets/models/props/wood_stick.glb"
const REAL_TORCH_MODEL := "res://assets/animations/torch_stick.glb"

# Wearable visuals placed on the body relative to its measured bounding box, so
# they fit regardless of the character model's scale/proportions.
#   frac_y: anchor height as a fraction of body height (0 = feet, 1 = head top)
#   size:   item height as a fraction of body height
#   forward: shift toward the front of the body (fraction of depth)
#   align:  "center" (default) or "bottom"; "strip" hides duplicate variant meshes
const CLOTHING_VISUALS := {
	"Pasamontañas": {"path": "res://assets/characters/adapted/civil/balaclava.glb", "frac_y": 0.94, "size": 0.16, "yaw": 0.0, "face_fit": true},
	"Pasamontañas navideño": {"path": "res://assets/characters/adapted/civil/balaclava_navideno.glb", "frac_y": 0.94, "size": 0.16, "yaw": 0.0, "face_fit": true},
	"Sombrero de pescador": {"path": GameConst.FISHERMANS_HAT_MODEL, "frac_y": 0.94, "size": 0.06, "yaw": 0.0, "align": "bottom", "forward": -0.04},
	"Gorro de piel": {"path": GameConst.FISHERMANS_HAT_MODEL, "frac_y": 0.94, "size": 0.065, "yaw": 0.0, "align": "bottom", "forward": -0.04, "tint": Color(0.31, 0.22, 0.13)},
	"Tocado de piel animal": {"path": "", "frac_y": 0.94, "size": 0.09, "yaw": 0.0, "seat_height": 0.56},
	"Casco militar": {"path": GameConst.MILITARY_HELMET_MODEL, "frac_y": 0.96, "size": 0.16, "yaw": 0.0, "align": "bottom", "forward": -0.02},
	"Linterna frontal": {"path": GameConst.HEADLAMP_MODEL, "frac_y": 0.95, "size": 0.08, "yaw": 0.0, "align": "center", "forward": 0.0},
	"Guantes de trabajo": {"path": GameConst.GARDEN_GLOVES_MODEL, "frac_y": 0.45, "size": 0.09, "yaw": 0.0, "forward": 0.2},
}
const SOLDADO_MODEL := "res://assets/characters/adapted/soldado_parts.glb"
const MilitaryJackets = preload("res://scripts/MilitaryJackets.gd")
const MilitaryBoots = preload("res://scripts/MilitaryBoots.gd")
const AutumnClothes = preload("res://scripts/AutumnClothes.gd")
const Coast = preload("res://scripts/EastCoast.gd")

# Survival garments that are skinned to the Mixamo rig inside GameConst.PLAYER_MODEL.
# item_name -> mesh node to show + Mixamo default meshes to hide while worn.
const SURVIVAL_CLOTHING := {
	"Chaqueta de piel": {"mesh": "field_jacket_olive", "hides": ["Tops"], "skin_hides": ["Desnudo_torso", "Desnudo_arms"], "body_hides": ["Body_arms"], "tint": Color(0.28, 0.19, 0.11)},
	"Pantalones de piel": {"mesh": "soldier_legs", "hides": ["Bottoms"], "skin_hides": ["Desnudo_legs"], "body_hides": ["Body_legs"], "tint": Color(0.28, 0.19, 0.11)},
	"Chaqueta de campaña verde": {"mesh": "field_jacket_olive", "hides": ["Tops"], "skin_hides": ["Desnudo_torso", "Desnudo_arms"], "body_hides": ["Body_arms"]},
	"Chaqueta de campaña azul": {"mesh": "field_jacket_navy", "hides": ["Tops"], "skin_hides": ["Desnudo_torso", "Desnudo_arms"], "body_hides": ["Body_arms"]},
	"Chaqueta de campaña arena": {"mesh": "field_jacket_sand", "hides": ["Tops"], "skin_hides": ["Desnudo_torso", "Desnudo_arms"], "body_hides": ["Body_arms"]},
	"Guantes survival": {"mesh": "cloth_hands", "hides": [], "skin_hides": ["Desnudo_hands"], "body_hides": []},
	"Botas survival": {"mesh": "cloth_feet", "hides": ["Shoes"], "skin_hides": ["Desnudo_feet"], "body_hides": ["Body_feet"], "tint": Color(0.05, 0.05, 0.05)},
	"Botas de piel": {"mesh": "cloth_feet", "hides": ["Shoes"], "skin_hides": ["Desnudo_feet"], "body_hides": ["Body_feet"], "tint": Color(0.35, 0.24, 0.13)},
	"Guantes de piel": {"mesh": "cloth_hands", "hides": [], "skin_hides": ["Desnudo_hands"], "body_hides": [], "tint": Color(0.32, 0.22, 0.13)},
	"Botas militares": {"mesh": "military_boots", "hides": ["Shoes"], "skin_hides": ["Desnudo_feet"], "body_hides": ["Body_feet"], "tint": Color(0.16, 0.16, 0.13)},
	"Pantalones militares": {"mesh": "soldier_legs", "hides": ["Bottoms"], "skin_hides": ["Desnudo_legs"], "body_hides": ["Body_legs"]},
	"Guantes militares": {"mesh": "cloth_hands", "hides": [], "skin_hides": ["Desnudo_hands"], "body_hides": []},
	"Pantalones militares azules": {"mesh": "soldier_legs", "hides": ["Bottoms"], "skin_hides": ["Desnudo_legs"], "body_hides": ["Body_legs"], "tint": Color(0.02, 0.04, 0.08)},
	"Pantalones militares negros II": {"mesh": "soldier_legs", "hides": ["Bottoms"], "skin_hides": ["Desnudo_legs"], "body_hides": ["Body_legs"], "tint": Color(0.02, 0.02, 0.03)},
	"Pantalones camuflaje": {"mesh": "soldier_legs", "hides": ["Bottoms"], "skin_hides": ["Desnudo_legs"], "body_hides": ["Body_legs"], "camo": Color(0.18, 0.22, 0.13)},
	"Pantalones camuflaje desert": {"mesh": "soldier_legs", "hides": ["Bottoms"], "skin_hides": ["Desnudo_legs"], "body_hides": ["Body_legs"], "camo": Color(0.32, 0.28, 0.16)},
	# Military jackets reuse the soldier_torso mesh (long sleeves cover the arms);
	# body_shows keeps Body_torso visible so the neck doesn't leave a hole.
	"Chaqueta militar": {"mesh": "soldier_torso", "hides": ["Tops"], "skin_hides": ["Desnudo_torso", "Desnudo_arms"], "body_hides": ["Body_arms"], "body_shows": ["Body_torso"], "camo": Color(0.18, 0.22, 0.13)},
	"Chaqueta militar azul": {"mesh": "soldier_torso", "hides": ["Tops"], "skin_hides": ["Desnudo_torso", "Desnudo_arms"], "body_hides": ["Body_arms"], "body_shows": ["Body_torso"], "tint": Color(0.02, 0.04, 0.08)},
	"Chaqueta militar negra II": {"mesh": "soldier_torso", "hides": ["Tops"], "skin_hides": ["Desnudo_torso", "Desnudo_arms"], "body_hides": ["Body_arms"], "body_shows": ["Body_torso"], "tint": Color(0.02, 0.02, 0.03)},
	"Chaqueta camuflaje": {"mesh": "soldier_torso", "hides": ["Tops"], "skin_hides": ["Desnudo_torso", "Desnudo_arms"], "body_hides": ["Body_arms"], "body_shows": ["Body_torso"], "camo": Color(0.18, 0.22, 0.13)},
	"Chaqueta camuflaje desert": {"mesh": "soldier_torso", "hides": ["Tops"], "skin_hides": ["Desnudo_torso", "Desnudo_arms"], "body_hides": ["Body_arms"], "body_shows": ["Body_torso"], "camo": Color(0.32, 0.28, 0.16)},
	# Skinned Sketchfab garments adapted in Blender (adapt_new_gear.py).
	"Chaqueta de cuadros": {"mesh": "field_jacket_plaid", "hides": ["Tops"], "skin_hides": ["Desnudo_torso", "Desnudo_arms"], "body_hides": ["Body_arms", "Body_torso"]},
	"Chaqueta de otoño": {"mesh": "autumn_jacket", "hides": ["Tops"], "skin_hides": ["Desnudo_torso", "Desnudo_arms"], "body_hides": ["Body_arms", "Body_torso"]},
	"Chaqueta militar digital": {"mesh": "digital_field_jacket", "hides": ["Tops"], "skin_hides": ["Desnudo_torso", "Desnudo_arms"], "body_hides": ["Body_arms", "Body_torso"]},
	"Pantalones de senderismo": {"mesh": "autumn_pants", "hides": ["Bottoms"], "skin_hides": ["Desnudo_legs"], "body_hides": ["Body_legs"]},
	"Pantalones cargo con rodilleras": {"mesh": "cargo_kneepad_pants", "hides": ["Bottoms"], "skin_hides": ["Desnudo_legs"], "body_hides": ["Body_legs"]},
	"Botas de montaña": {"mesh": "autumn_boots", "hides": ["Shoes"], "skin_hides": ["Desnudo_feet"], "body_hides": ["Body_feet"]},
	"Gorra militar": {"mesh": "autumn_hat", "hides": [], "skin_hides": [], "body_hides": []},
	"Gorro de otoño": {"mesh": "autumn_hat", "hides": [], "skin_hides": [], "body_hides": []},
	# Plate carrier is worn over the clothes: it hides nothing, only overlays.
	"Chaleco táctico": {"mesh": "field_jacket_plate_carrier", "hides": [], "skin_hides": [], "body_hides": []},
}

# Maps clothing slot to possible mesh names in custom character models.
# Any clothing item equipped in a slot will show the corresponding mesh.
const CUSTOM_SLOT_MESHES := {
	"torso": ["Tops", "Ch42_Shirt"],
	"legs": ["Bottoms", "Ch42_Shorts"],
	"feet": ["Shoes", "Ch42_Sneakers"],
	"hands": [],
}

const CUSTOM_BODY_MESHES := ["Body", "Ch42_Body1"]

const DEFAULT_CLOTHING := {
	"Camiseta": "Tops",
	"Pantalones": "Bottoms",
	"Zapatillas": "Shoes",
}

const DEFAULT_SKIN_HIDES := {
	"Chaqueta de piel": ["Desnudo_torso", "Desnudo_arms"],
	"Pantalones de piel": ["Desnudo_legs"],
	"Botas de piel": ["Desnudo_feet"],
	"Guantes de piel": ["Desnudo_hands"],
	"Chaqueta de campaña verde": ["Desnudo_torso", "Desnudo_arms"],
	"Chaqueta de campaña azul": ["Desnudo_torso", "Desnudo_arms"],
	"Chaqueta de campaña arena": ["Desnudo_torso", "Desnudo_arms"],
	"Camiseta": ["Desnudo_torso"],
	"Pantalones": ["Desnudo_legs"],
	"Zapatillas": ["Desnudo_feet"],
	"Pantalones militares": ["Desnudo_legs"],
	"Pantalones militares azules": ["Desnudo_legs"],
	"Pantalones militares negros II": ["Desnudo_legs"],
	"Pantalones camuflaje": ["Desnudo_legs"],
	"Pantalones camuflaje desert": ["Desnudo_legs"],
	"Guantes survival": ["Desnudo_hands"],
	"Guantes militares": ["Desnudo_hands"],
	"Botas survival": ["Desnudo_feet"],
	"Botas militares": ["Desnudo_feet"],
	"Chaqueta militar": ["Desnudo_torso", "Desnudo_arms"],
	"Chaqueta militar azul": ["Desnudo_torso", "Desnudo_arms"],
	"Chaqueta militar negra II": ["Desnudo_torso", "Desnudo_arms"],
	"Chaqueta camuflaje": ["Desnudo_torso", "Desnudo_arms"],
	"Chaqueta camuflaje desert": ["Desnudo_torso", "Desnudo_arms"],
	"Chaqueta de cuadros": ["Desnudo_torso", "Desnudo_arms"],
	"Chaqueta de otoño": ["Desnudo_torso", "Desnudo_arms"],
	"Chaqueta militar digital": ["Desnudo_torso", "Desnudo_arms"],
	"Pantalones de senderismo": ["Desnudo_legs"],
	"Pantalones cargo con rodilleras": ["Desnudo_legs"],
	"Botas de montaña": ["Desnudo_feet"],
	"Chaleco táctico": [],
}

const DEFAULT_BODY_HIDES := {
	"Chaqueta de piel": ["Body_arms"],
	"Pantalones de piel": ["Body_legs"],
	"Botas de piel": ["Body_feet"],
	"Chaqueta de campaña verde": ["Body_arms"],
	"Chaqueta de campaña azul": ["Body_arms"],
	"Chaqueta de campaña arena": ["Body_arms"],
	"Chaqueta de cuadros": ["Body_arms"],
	"Chaqueta de otoño": ["Body_arms", "Body_torso"],
	"Chaqueta militar digital": ["Body_arms", "Body_torso"],
	"Pantalones de senderismo": ["Body_legs"],
	"Pantalones cargo con rodilleras": ["Body_legs"],
	"Botas de montaña": ["Body_feet"],
	"Camiseta": [],
	"Pantalones": [],
	"Zapatillas": ["Body_feet"],
}

# Map of body zones covered by each clothing item.
# Used for debug messages and to know which body regions to restore on unequip.
const CLOTHING_COVERED_ZONES := {
	"Chaqueta de piel": ["torso", "brazos"],
	"Pantalones de piel": ["cadera", "piernas"],
	"Botas de piel": ["pies"],
	"Guantes de piel": ["manos"],
	"Chaqueta de campaña verde": ["torso", "brazos"],
	"Chaqueta de campaña azul": ["torso", "brazos"],
	"Chaqueta de campaña arena": ["torso", "brazos"],
	"Camiseta": ["torso"],
	"Pantalones": ["cadera", "piernas"],
	"Zapatillas": ["pies"],
	"Pantalones militares": ["cadera", "piernas"],
	"Pantalones militares azules": ["cadera", "piernas"],
	"Pantalones militares negros II": ["cadera", "piernas"],
	"Pantalones camuflaje": ["cadera", "piernas"],
	"Pantalones camuflaje desert": ["cadera", "piernas"],
	"Chaqueta militar": ["torso", "brazos"],
	"Chaqueta militar azul": ["torso", "brazos"],
	"Chaqueta militar negra II": ["torso", "brazos"],
	"Chaqueta camuflaje": ["torso", "brazos"],
	"Chaqueta camuflaje desert": ["torso", "brazos"],
	"Guantes survival": ["manos"],
	"Guantes militares": ["manos"],
	"Botas survival": ["pies"],
	"Botas militares": ["pies"],
	"Guantes de trabajo": ["manos"],
	"Sombrero de pescador": ["cabeza"],
	"Pasamontañas": ["cabeza"],
	"Pasamontañas navideño": ["cabeza"],
	"Gorro de piel": ["cabeza"],
	"Tocado de piel animal": ["cabeza"],
	"Casco militar": ["cabeza"],
	"Chaqueta de cuadros": ["torso", "brazos"],
	"Chaqueta de otoño": ["torso", "brazos"],
	"Chaqueta militar digital": ["torso", "brazos"],
	"Pantalones de senderismo": ["cadera", "piernas"],
	"Pantalones cargo con rodilleras": ["cadera", "piernas"],
	"Botas de montaña": ["pies"],
	"Gorra militar": ["cabeza"],
	"Gorro de otoño": ["cabeza"],
	"Linterna frontal": ["cabeza"],
	"Chaleco táctico": ["torso"],
}

# Maps each clothing item to a body slot for exchange logic.
const CLOTHING_SLOTS := {
	"Chaqueta de piel": "torso",
	"Pantalones de piel": "legs",
	"Botas de piel": "feet",
	"Guantes de piel": "hands",
	"Chaqueta de campaña verde": "torso",
	"Chaqueta de campaña azul": "torso",
	"Chaqueta de campaña arena": "torso",
	"Camiseta": "torso",
	"Pantalones": "legs",
	"Zapatillas": "feet",
	"Guantes survival": "hands",
	"Botas survival": "feet",
	"Botas militares": "feet",
	"Pantalones militares": "legs",
	"Guantes militares": "hands",
	"Pantalones militares azules": "legs",
	"Pantalones militares negros II": "legs",
	"Pantalones camuflaje": "legs",
	"Pantalones camuflaje desert": "legs",
	"Chaqueta militar": "torso",
	"Chaqueta militar azul": "torso",
	"Chaqueta militar negra II": "torso",
	"Chaqueta camuflaje": "torso",
	"Chaqueta camuflaje desert": "torso",
	"Guantes de trabajo": "hands",
	"Sombrero de pescador": "head",
	# Balaclavas ride in their own face slot so they can be worn under any hat.
	"Pasamontañas": "face",
	"Pasamontañas navideño": "face",
	"Gorro de piel": "head",
	"Tocado de piel animal": "head",
	"Casco militar": "head",
	"Chaqueta de cuadros": "torso",
	"Chaqueta de otoño": "torso",
	"Chaqueta militar digital": "torso",
	"Pantalones de senderismo": "legs",
	"Pantalones cargo con rodilleras": "legs",
	"Botas de montaña": "feet",
	"Gorra militar": "head",
	"Gorro de otoño": "head",
	# Dedicated headlamp slot so it stacks with helmets, hats, tocados and balaclavas.
	"Linterna frontal": "headlamp",
	# The plate carrier rides over the clothing in its own vest slot.
	"Chaleco táctico": "chaleco",
}

# Warmth value per clothing item. Higher = warmer.
# Short sleeves / shorts give little warmth; jackets and long pants give more.
const CLOTHING_WARMTH := {
	"Chaqueta de piel": 1.35,
	"Pantalones de piel": 0.90,
	"Botas de piel": 0.75,
	"Guantes de piel": 0.45,
	"Chaqueta de campaña verde": 0.32,
	"Chaqueta de campaña azul": 0.32,
	"Chaqueta de campaña arena": 0.32,
	"Camiseta": 0.05,
	"Pantalones": 0.08,
	"Zapatillas": 0.05,
	"Guantes survival": 0.08,
	"Botas survival": 0.18,
	"Botas militares": 0.24,
	"Pantalones militares": 0.26,
	"Pantalones militares azules": 0.26,
	"Pantalones militares negros II": 0.26,
	"Pantalones camuflaje": 0.26,
	"Pantalones camuflaje desert": 0.22,
	"Chaqueta militar": 0.38,
	"Chaqueta militar azul": 0.38,
	"Chaqueta militar negra II": 0.38,
	"Chaqueta camuflaje": 0.38,
	"Chaqueta camuflaje desert": 0.34,
	"Guantes militares": 0.12,
	"Guantes de trabajo": 0.08,
	"Sombrero de pescador": 0.07,
	"Pasamontañas": 0.34,
	"Pasamontañas navideño": 0.34,
	"Gorro de piel": 0.60,
	"Tocado de piel animal": 0.70,
	"Casco militar": 0.05,
	"Chaqueta de cuadros": 0.45,
	"Chaqueta de otoño": 0.42,
	"Chaqueta militar digital": 0.42,
	"Pantalones de senderismo": 0.22,
	"Pantalones cargo con rodilleras": 0.22,
	"Botas de montaña": 0.20,
	"Gorra militar": 0.08,
	"Gorro de otoño": 0.08,
	"Linterna frontal": 0.01,
	"Chaleco táctico": 0.10,
}

# Resistencia al agua por prenda (0-1): fracción de lluvia/empapado que repele.
# La piel curtida repele el agua; la piel de oso añade +0.10 extra.
const CLOTHING_WATER_RESIST := {
	"Chaqueta de piel": 0.55,
	"Pantalones de piel": 0.50,
	"Botas de piel": 0.60,
	"Guantes de piel": 0.45,
	"Gorro de piel": 0.50,
	"Tocado de piel animal": 0.40,
}

# Heat protection: reduces body temperature gain in hot environments.
# Hats and headwear shield from the sun; other clothing has no heat protection.
const CLOTHING_HEAT_PROTECTION := {
	"Gorro de piel": 0.20,
	"Tocado de piel animal": 0.20,
	"Pasamontañas": 0.12,
	"Pasamontañas navideño": 0.12,
	"Sombrero de pescador": 0.35,
	"Gorra militar": 0.28,
	"Casco militar": 0.30,
}

# Heat retention: how much body heat is retained in hot environments.
# Heavy clothing retains heat (bad in hot weather); light/short items ventilate (good in hot weather).
# 0.0 = neutral, positive = retains heat, negative = ventilates (cools down).
const CLOTHING_HEAT_RETENTION := {
	"Chaqueta de piel": 0.45,
	"Pantalones de piel": 0.24,
	"Botas de piel": 0.20,
	"Guantes de piel": 0.14,
	"Gorro de piel": 0.18,
	"Tocado de piel animal": 0.22,
	"Pasamontañas": 0.16,
	"Pasamontañas navideño": 0.16,
	"Chaqueta de campaña verde": 0.26,
	"Chaqueta de campaña azul": 0.26,
	"Chaqueta de campaña arena": 0.26,
	"Camiseta": 0.04,
	"Pantalones": 0.06,
	"Zapatillas": 0.03,
	"Guantes survival": 0.05,
	"Botas survival": 0.10,
	"Botas militares": 0.14,
	"Pantalones militares": 0.30,
	"Pantalones militares azules": 0.30,
	"Pantalones militares negros II": 0.30,
	"Pantalones camuflaje": 0.30,
	"Pantalones camuflaje desert": 0.18,
	"Chaqueta militar": 0.36,
	"Chaqueta militar azul": 0.36,
	"Chaqueta militar negra II": 0.36,
	"Chaqueta camuflaje": 0.36,
	"Chaqueta camuflaje desert": 0.24,
	"Guantes militares": 0.10,
	"Guantes de trabajo": 0.05,
	"Sombrero de pescador": 0.0,
	"Gorra militar": 0.02,
	"Gorro de otoño": 0.10,
	"Linterna frontal": 0.01,
	"Casco militar": 0.06,
	"Chaqueta de cuadros": 0.36,
	"Chaqueta de otoño": 0.34,
	"Chaqueta militar digital": 0.34,
	"Pantalones de senderismo": 0.20,
	"Pantalones cargo con rodilleras": 0.20,
	"Botas de montaña": 0.14,
	"Chaleco táctico": 0.15,
}

const THIRD_PERSON_MODEL_CANDIDATES := [
	GameConst.PLAYER_MODEL,
	"res://assets/animations/inicio.glb",
	"res://assets/animations/walking.glb",
	GameConst.NPC_HOSTILE_MODEL
]
static var _third_person_animation_library: AnimationLibrary
const REAL_RIFLE_MODEL := "res://assets/models/weapons/modern_sniper_rifle__free_lowpoly.glb"
const RIFLE_RANGE := 600.0
const RIFLE_MUZZLE_SPEED := 750.0
const SCOPE_MAGNIFICATIONS := [4.0, 8.0, 12.0, 16.0]
var _scope_zoom_index := 0
var _rifle_zero_range := 100.0
const RIFLE_NAME := "Rifle francotirador"
const Shotgun = preload("res://scripts/Shotgun.gd")
const RIFLE_AMMO_TYPE := "7.62x54mm"
const RIFLE_MAG_SIZE := GameConst.RIFLE_MAG_SIZE
const RIFLE_DAMAGE := 260.0
const RIFLE_MAGAZINE_MODEL := "res://assets/models/weapons/rifle_magazine.glb"
# Fusil de asalto M4 — mismo item_type "weapon_rifle" pero semiautomatico,
# mira fija 4x y municion 5.56 propia. El GLB Sketchfab mide ~0.184 m en
# escena (nodo .fbx con escala 0.01) frente a las ~18 unidades del
# francotirador, asi que su weapon_scale y toda su geometria de agarre van
# en el espacio de ese modelo (0.01 x las unidades crudas del mesh).
const M4_NAME := "Fusil de asalto"
const M4_MODEL := "res://assets/models/weapons/m4_carbine_rifle.glb"
const M4_MAGAZINE_MODEL := "res://assets/models/weapons/m4_magazine.glb"
const M4_SHOOT_SOUND := "res://assets/audio/m4_disparo.mp3"
const RIFLE_RELOAD_SOUND := "res://assets/audio/reload.mp3"
const M4_AMMO_TYPE := "5,56 × 45 mm NATO"
const M4_MAG_SIZE := GameConst.M4_MAG_SIZE
const M4_BURST_ROUNDS := GameConst.M4_BURST_ROUNDS
const M4_DAMAGE := 95.0
const M4_PVP_HEAD := 60.0
const M4_PVP_BODY := 28.0
const M4_COOLDOWN := 0.27
const M4_SHOT_VOICES := 4
const M4_MUZZLE_SPEED := 880.0
const M4_SPREAD_MULT := 2.2
const M4_RECOIL := 4.5
const M4_ENERGY_COST := 1.2
const M4_SCALE_FACTOR := 82.0
const M4_SCOPE_MAGNIFICATIONS := [1.35]
const THIRD_PERSON_EXTERNAL_RUN_ANIMATION := "RunExternal"
const THIRD_PERSON_EXTERNAL_IDLE_ANIMATION := "IdleExternal"
const THIRD_PERSON_EXTERNAL_WALK_ANIMATION := "WalkExternal"
const THIRD_PERSON_EXTERNAL_SNEAK_ANIMATION := "SneakExternal"
const THIRD_PERSON_EXTERNAL_SNEAK_WALK_ANIMATION := "SneakWalkExternal"
const THIRD_PERSON_EXTERNAL_LEFT_TURN_ANIMATION := "LeftTurnExternal"
const THIRD_PERSON_EXTERNAL_RIGHT_TURN_ANIMATION := "RightTurnExternal"
const THIRD_PERSON_EXTERNAL_PLANT_ANIMATION := "PlantExternal"
const THIRD_PERSON_EXTERNAL_GATHER_ANIMATION := "GatherExternal"
const THIRD_PERSON_EXTERNAL_FISH_ANIMATION := "FishExternal"
const THIRD_PERSON_EXTERNAL_INTERACT_ANIMATION := "InteractExternal"
# GatherExternal's kneel-and-grab lands at ~5.1s of a 7.1s clip — actions start
# here so the gesture reads inside a short action window. The offset is a
# property of the clip, so local playback and remote puppets stay consistent.
const THIRD_PERSON_GATHER_ANIM_OFFSET := 4.2
# InteractExternal (talking gesture) is only a fallback clip — its forward
# bend sits at ~2.6s of a 4.7s clip.
const THIRD_PERSON_INTERACT_ANIM_OFFSET := 1.55
const THIRD_PERSON_EXTERNAL_ATTACK_ANIMATION := "AttackExternal"
const MINING_CLIP := "external/Pickaxe"
const THIRD_PERSON_EXTERNAL_PUNCH_ANIMATION := "PunchExternal"
const THIRD_PERSON_EXTERNAL_MELEE_DEATH_ANIMATION := "MeleeDeathExternal"
const THIRD_PERSON_EXTERNAL_HIT_ANIMATION := "HitExternal"
const THIRD_PERSON_EXTERNAL_SHOT_ANIMATION := "ShotReceivedExternal"
const THIRD_PERSON_EXTERNAL_GIVE_ANIMATION := "GiveFoodExternal"
const THIRD_PERSON_EXTERNAL_LOW_HEALTH_ANIMATION := "LowHealthExternal"
const THIRD_PERSON_EXTERNAL_DYING_ANIMATION := "DyingExternal"
const THIRD_PERSON_EXTERNAL_JUMP_ANIMATION := "JumpExternal"
const THIRD_PERSON_EXTERNAL_JUMP_DOWN_ANIMATION := "JumpDownExternal"
const THIRD_PERSON_EXTERNAL_SLEEP_ANIMATION := "SleepExternal"
const THIRD_PERSON_EXTERNAL_SIT_ANIMATION := "SitExternal"
const THIRD_PERSON_EXTERNAL_DRINK_ANIMATION := "DrinkExternal"
const THIRD_PERSON_EXTERNAL_RIFLE_FIRE_ANIMATION := "RifleFireExternal"
const THIRD_PERSON_EXTERNAL_RIFLE_LEFT_TURN_ANIMATION := "RifleLeftTurnExternal"
const THIRD_PERSON_EXTERNAL_RIFLE_RIGHT_TURN_ANIMATION := "RifleRightTurnExternal"
const THIRD_PERSON_EXTERNAL_RIFLE_IDLE_ANIMATION := "RifleIdleExternal"
const THIRD_PERSON_EXTERNAL_RIFLE_AIM_IDLE_ANIMATION := "RifleAimIdleExternal"
const THIRD_PERSON_EXTERNAL_RIFLE_WALK_ANIMATION := "RifleWalkExternal"
const THIRD_PERSON_EXTERNAL_RIFLE_RUN_ANIMATION := "RifleRunExternal"
const THIRD_PERSON_EXTERNAL_RIFLE_SIT_ANIMATION := "RifleSitExternal"
const THIRD_PERSON_EXTERNAL_RIFLE_PRONE_ANIMATION := "RifleProneExternal"
const THIRD_PERSON_EXTERNAL_RIFLE_GETUP_ANIMATION := "RifleGetupExternal"
const THIRD_PERSON_EXTERNAL_RIFLE_SIT_FIRE_ANIMATION := "RifleSitFireExternal"
const THIRD_PERSON_EXTERNAL_RIFLE_PRONE_FIRE_ANIMATION := "RifleProneFireExternal"
const THIRD_PERSON_EXTERNAL_RIFLE_RELOAD_ANIMATION := "RifleReloadExternal"
const THIRD_PERSON_EXTERNAL_RIFLE_STRAFE_LEFT_ANIMATION := "RifleStrafeLeftExternal"
const THIRD_PERSON_EXTERNAL_RIFLE_STRAFE_RIGHT_ANIMATION := "RifleStrafeRightExternal"
const CharacterMotions := preload("res://scripts/CharacterMotionLibrary.gd")
# Los GLB Mixamo traen varios takes; el take base (Layer0, idle con rifle) se
# repite en los tres archivos — los clips reales se eligen por nombre.
const RIFLE_MOTION_ANIM_SOURCES := {
	"RifleReloadExternal": ["res://assets/animations/Reloading.glb", "Armature|mixamo_com|Layer0"],
	"RifleStrafeLeftExternal": ["res://assets/animations/Strafe Left.glb", "Armature|mixamo_com|Layer0_001"],
	"RifleStrafeRightExternal": ["res://assets/animations/Strafe Right.glb", "Armature|mixamo_com|Layer0_002"],
}
const THIRD_PERSON_EXTERNAL_TORCH_IDLE_ANIMATION := "TorchIdleExternal"
const THIRD_PERSON_EXTERNAL_TORCH_WALK_ANIMATION := "TorchWalkExternal"
const THIRD_PERSON_EXTERNAL_TORCH_RUN_ANIMATION := "TorchRunExternal"
const THIRD_PERSON_EXTERNAL_TORCH_TURN_LEFT_ANIMATION := "TorchTurnLeftExternal"
const THIRD_PERSON_EXTERNAL_TORCH_TURN_RIGHT_ANIMATION := "TorchTurnRightExternal"
const THIRD_PERSON_EXTERNAL_TORCH_CROUCH_TURN_LEFT_ANIMATION := "TorchCrouchTurnLeftExternal"
const THIRD_PERSON_EXTERNAL_TORCH_CROUCH_TURN_RIGHT_ANIMATION := "TorchCrouchTurnRightExternal"
const THIRD_PERSON_EXTERNAL_TORCH_CROUCH_IDLE_ANIMATION := "TorchCrouchIdleExternal"
const THIRD_PERSON_EXTERNAL_TORCH_CROUCH_WALK_ANIMATION := "TorchCrouchWalkExternal"
const TORCH_IDLE_FBX := "res://assets/animations/Standing Torch Idle 01.glb"
const TORCH_WALK_FBX := "res://assets/animations/Standing Torch Walk Forward.glb"
const TORCH_RUN_FBX := "res://assets/animations/Standing Torch Run Forward.glb"
const TORCH_TURN_LEFT_FBX := "res://assets/animations/Standing Torch Turn Left 90.glb"
const TORCH_TURN_RIGHT_FBX := "res://assets/animations/Standing Torch Turn Right 90.glb"
const TORCH_CROUCH_TURN_LEFT_FBX := "res://assets/animations/Crouch Torch Turn Left 90.glb"
const TORCH_CROUCH_TURN_RIGHT_FBX := "res://assets/animations/Crouch Torch Turn Right 90.glb"
const TORCH_CROUCH_IDLE_FBX := "res://assets/animations/Crouch Torch Idle 01.glb"
const TORCH_CROUCH_WALK_FBX := "res://assets/animations/Crouch Torch Walk Forward.glb"
const DRINK_ANIMATION_GLB := "res://assets/animations/Drinking.glb"
## Combat donor rigs retain animation data without uploading character textures.
const PUNCH_ANIMATION_GLB := "res://assets/animations/punch_rig.scn"
const MELEE_DEATH_ANIMATION_GLB := "res://assets/animations/melee_death_rig.scn"
const HIT_ANIMATION_GLB := "res://assets/animations/melee_hit_rig.scn"
const SHOT_ANIMATION_GLB := "res://assets/animations/RecibirDisparo.glb"
const GIVE_FOOD_ANIMATION_GLB := "res://assets/animations/GiveFood.glb"
const BOW_SHOOT_ANIMATION_GLB := "res://assets/animations/BowShoot.glb"
const BOW_AIM_IDLE_ANIMATION_GLB := "res://assets/animations/BowAimIdle.glb"
const BOW_AIM_WALK_ANIMATION_GLB := "res://assets/animations/BowAimWalk.glb"
const THIRD_PERSON_EXTERNAL_BOW_SHOOT_ANIMATION := "BowShootExternal"
const THIRD_PERSON_EXTERNAL_BOW_AIM_IDLE_ANIMATION := "BowAimIdleExternal"
const THIRD_PERSON_EXTERNAL_BOW_AIM_WALK_ANIMATION := "BowAimWalkExternal"
const WOODEN_BOW_MODEL := "res://assets/models/weapons/wooden_bow.glb"
const REINFORCED_BOW_MODEL := "res://assets/models/weapons/reinforced_bow.glb"
const ARROW_WOOD_MODEL := "res://assets/models/weapons/arrow_wood.glb"
const ARROW_STONE_MODEL := "res://assets/models/weapons/arrow_stone.glb"
const ARROW_BONE_MODEL := "res://assets/models/weapons/arrow_bone.glb"
const ROPE_COIL_MODEL := "res://assets/models/props/rope_coil.glb"
const ANIMAL_BONE_MODEL := "res://assets/models/props/animal_bone.glb"
const ANIMAL_SINEW_MODEL := "res://assets/models/props/animal_sinew.glb"
# Swing timers: the clip's contact frame, and the lead so the whoosh peaks
# just before impact instead of firing at click time.
const MELEE_PUNCH_IMPACT_DELAY := 0.32
const MELEE_SWING_IMPACT_DELAY := 0.22
const MELEE_SWING_SOUND_LEAD := 0.16
const ROD_FISH_START_GLB := "res://assets/animations/inicio_pesca_2.glb"
const ROD_WALK_GLB := ""
const ROD_CAST_GLB := ""
const ROD_IDLE_GLB := "res://assets/animations/fishing_idle_rod_line.glb"
const ROD_FISH_END_GLB := "res://assets/animations/fishing_end_catch.glb"
const FISHING_CAST_DURATION := 2.0
const FISHING_IDLE_DURATION := 10.0
const FISHING_REEL_DURATION := 4.04
const ROD_MODEL_PATH := "res://assets/models/props/cana_de_pescar.glb"
const NORMAL_FISHING_ROD_GRIP_CORRECTION := Vector3(-0.058, 0.051, -0.100)
const THIRD_PERSON_EXTERNAL_ROD_WALK_ANIMATION := "RodWalkExternal"
const THIRD_PERSON_EXTERNAL_ROD_CAST_ANIMATION := "RodCastExternal"
const THIRD_PERSON_EXTERNAL_ROD_IDLE_ANIMATION := "RodIdleExternal"
const THIRD_PERSON_EXTERNAL_ROD_FISH_START_ANIMATION := "RodFishStartExternal"
const THIRD_PERSON_EXTERNAL_ROD_FISH_END_ANIMATION := "RodFishEndExternal"
const THIRD_PERSON_CAMERA_POS := Vector3(0.0, 2.8, 6.5)
const THIRD_PERSON_DEFAULT_SCALE := 1.55
const MIXAMO_CHARACTER_SCALE := 0.72
const MIXAMO_GROUND_CORRECTION := 0.38
const BASE_CARRY_SLOTS := 3
const BASE_CARRY_WEIGHT := 5.0
const TORSO_CARRY_SLOTS := 2
const TORSO_CARRY_WEIGHT := 2.0
const LEGS_CARRY_SLOTS := 2
const LEGS_CARRY_WEIGHT := 2.0
# Descalzo: heridas en los pies por caminar/correr sin calzado
const FEET_WOUND_THRESHOLD := 15.0   # a partir de aqui las heridas duelen y drenan salud
const FEET_WOUND_WALK_RATE := 0.9    # gravedad por segundo caminando descalzo
const FEET_WOUND_RUN_RATE := 5.5     # gravedad por segundo corriendo descalzo
const FEET_DPS_WALK := 0.14          # hp/s con heridas, caminando descalzo
const FEET_DPS_RUN := 0.9            # hp/s con heridas, corriendo descalzo
const FEET_COLD_AMBIENT := 14.0      # bajo esta temperatura ambiente los pies descalzos enfrian
const HEAD_CARRY_SLOTS := 0
const HEAD_CARRY_WEIGHT := 0.0
const SMALL_BACKPACK_SLOTS := 8
const SMALL_BACKPACK_WEIGHT := 10.0
# Plate carriers add magazine/utility pouches on top of the clothes below.
const VEST_CARRY_SLOTS := 4
const VEST_CARRY_WEIGHT := 4.0
# The military rucksack is bigger than the civilian small backpack.
const MILITARY_BACKPACK_SLOTS := 20
const MILITARY_BACKPACK_WEIGHT := 25.0
const DEFAULT_JUMP_STAMINA := 10.0

signal prompt_changed(text: String)
signal notice(text: String)
signal item_dropped(item_name: String, item_type: String, item_weight: float, item_quantity: int, item_use_value: float, pos: Vector3, color: Color, broken: bool, spoilage: float)

@export var walk_speed := GameConst.CHARACTER_WALK_SPEED
@export var sprint_speed := GameConst.CHARACTER_RUN_SPEED
@export var crouch_speed := 2.0
@export var jump_force := 5.0
@export var sprint_jump_force := 9.0
@export var mouse_sensitivity := 0.0025
@export var interaction_distance := GameConst.INTERACTION_DISTANCE
@export var jump_stamina_cost := DEFAULT_JUMP_STAMINA
@export var min_jump_stamina := DEFAULT_JUMP_STAMINA

static var _model_cache: Dictionary = {}
static var _audio_cache: Dictionary = {}
var stats
var _puppet_bleeding := 0.0
var inventory
var equipment
var hands
var camera: Camera3D
var _camera_fov := 85.0
var audio_listener: AudioListener3D
var raycast
var flashlight: SpotLight3D
var torch_light: OmniLight3D
var body_mesh: MeshInstance3D
var _collision_shape: CollisionShape3D
var third_person_model: Node3D
var _full_body_mesh: MeshInstance3D = null
var _head_mesh: MeshInstance3D = null
var _body_no_head_mesh: MeshInstance3D = null
var third_person_hand_item_root: Node3D
var third_person_back_item_root: Node3D
var _torch_hand_root: Node3D
var _drink_hand_root: Node3D
var _left_hand_bone_idx: int = -1
var _drink_grip: ConsumptionPose
var _food_grip: ConsumptionPose
var _spine_skeleton: Skeleton3D = null
var _spine_bone_idx: int = -1
var _hand_skeleton: Skeleton3D = null
var _hand_bone_idx: int = -1
var _head_skeleton: Skeleton3D = null
var _head_bone_idx: int = -1
var _backpack_rest_pos: Vector3 = Vector3(0.0, -0.05, -0.18)
var _backpack_rest_basis_inverse := Basis.IDENTITY
var third_person_left_arm: Node3D
var third_person_right_arm: Node3D
var third_person_left_leg: Node3D
var third_person_right_leg: Node3D
var third_person_animation_player: AnimationPlayer
var third_person_idle_animation := ""
var third_person_walk_animation := ""
var third_person_stairs_animation := ""
var _stairs_last_position := Vector3.ZERO
var _stairs_position_valid := false
var _stairs_grace := 0.0
var third_person_ladder_animation := ""
var is_climbing_ladder := false
var _active_ladder: Node3D = null
var _ladder_climb_speed := 0.0
var _ladder_grace := 0.0
var third_person_run_animation := ""
var third_person_sneak_animation := ""
var third_person_sneak_walk_animation := ""
var third_person_left_turn_animation := ""
var third_person_right_turn_animation := ""
var third_person_plant_animation := ""
var third_person_gather_animation := ""
var third_person_fish_animation := ""
var third_person_interact_animation := ""
var third_person_attack_animation := ""
var third_person_punch_animation := ""
var third_person_melee_death_animation := ""
var third_person_hit_animation := ""
var third_person_shot_animation := ""
var third_person_give_animation := ""
var third_person_low_health_animation := ""
var third_person_dying_animation := ""
var third_person_jump_animation := ""
var third_person_jump_down_animation := ""
var third_person_sleep_animation := ""
var third_person_sit_animation := ""
var third_person_drink_animation := ""
var third_person_eat_animation := ""
const EAT_GESTURE_SPEED := 1.0
var is_sleeping := false
var is_sleeping_on_bed := false
var _sleep_recovery_needed := true
var _saved_collision_mask := 0xFFFFFFFF
var _bed_sleep_position := Vector3.ZERO
var _bed_yaw_locked := false
var _bed_aisle := Vector3.INF
var _upright_model := Transform3D.IDENTITY
const HOUSE_SLEEP := "house_sleep"
# Local joint offsets (degrees) on the curled sleep key. The Aurora berth
# and its land version both need the knees tucked and forearm by the face.
const BERTH_CURL := {
	"Hips": Vector3(9.7, 3.6, -7.3), "Head": Vector3(2.3, 5.2, 5.8),
	"LeftArm": Vector3(-5.7, -22.3, -44.3), "LeftForeArm": Vector3(8.7, 52.8, 62.2),
	"LeftHand": Vector3(-26.4, 14.8, -38.9), "RightArm": Vector3(-7.6, 2.8, -1.7),
	"RightForeArm": Vector3(-1.9, 16.1, .8), "RightHand": Vector3(16.7, 4.0, -44.7),
	"LeftUpLeg": Vector3(-6.4, 2.5, 8.4), "LeftLeg": Vector3(-66.3, -17.8, 11.9),
	"LeftFoot": Vector3(-1.6, -2.2, -3.0), "RightUpLeg": Vector3(-6.1, 7.6, 2.1),
	"RightLeg": Vector3(-9.9, -.8, .9), "RightFoot": Vector3(-23.9, -.2, -1.6),
}
var is_sitting := false
var rowing_boat: Node3D
var _boat_local_offset := Vector2.ZERO
var _boat_local_height := 0.0
var _boat_standing := false
var _deck_walk_speed := 0.0
var _boat_forced_crouch := false
var _pending_boat_equipment: Dictionary = {}
var _rowing_model_transform := Transform3D.IDENTITY
var _rowing_camera_transform := Transform3D.IDENTITY
var _rowing_view_yaw := 0.0
var _rowing_view_height := 3.5
var _rowing_view_dist := 7.0
var _deck_view_dist := 4.2
var _deck_first_person := false
var _deck_model_hidden := false
var _rowing_animation := "rowing/Stroke"
const SAILING_ANIMATIONS := "res://assets/animations/sailing.glb"
# Pelvis height above the bench surface for the seated sailing clips.
const SAIL_HIP_LIFT := 0.1
# Per arm: TwoBoneIK3D plus its target/pole markers while riding the sloop.
var _sailing_ik: Dictionary = {}
var _sailing_contacts: SkeletonModifier3D
var _sailing_contact_pose: Dictionary = {}
var _sailing_contact_view := Transform3D.IDENTITY
var _sailing_contact_seat := Transform3D.IDENTITY

## Keep the soles level with the cockpit after the leg IK has placed the
## ankles. The original foot rest basis includes the Mixamo bone-axis tilt.
class SailingContactPose extends SkeletonModifier3D:
	var actor: Node3D
	var bones: Array[int] = []
	var rest_bases: Array[Basis] = []
	func _process_modification() -> void:
		var skeleton := get_skeleton()
		if skeleton == null:
			return
		if is_instance_valid(actor) and not actor._boat_standing:
			for i in bones.size():
				var pose := skeleton.get_bone_global_pose(bones[i])
				pose.basis = rest_bases[i]
				skeleton.set_bone_global_pose(bones[i], pose)
		if is_instance_valid(actor):
			actor._apply_sailing_hand_contacts(skeleton)
			actor._apply_consumption_pose(skeleton)

var _boat_prompt_shown := ""
var _boat_prompt_timer := 0.0
const BOAT_WALK_SPEED := 1.6
const RAIL_JUMP_FORCE := 5.0
const RAIL_RISE_SECONDS := .16
var _overboard_velocity := Vector3.INF
var _transom_step_time := 0.0
const FlightView = preload("res://scripts/HelicopterCockpit.gd")
var _flight_view: FlightView
var _flight_stowed_gear: Node3D
const BOAT_PROMPT_SECONDS := 5.0
var is_prone := false
var _sit_cooldown := 0.0
var _auto_sleep_triggered := false
var _clothing_wear_timer := 0.0
var _is_falling_from_height := false
var _fall_height := 0.0
var _max_fall_height := 0.0
const FALL_SAFE_HEIGHT := 3.0
const FALL_DAMAGE_SCALE := 9.0
const FALL_WATER_FACTOR := 0.3
# Nadar: el crawl arranca cuando el agua llega a la cintura y termina cuando
# los pies vuelven a tocar el lecho. La histeresis 0.8-0.9 m evita parpadear
# en la orilla; mientras flota, la capsula busca la superficie pero no hunde
# los pies por debajo de una cama al alcance.
const SWIM_ENTER_DEPTH := 0.9
const SWIM_EXIT_DEPTH := 0.8
const SWIM_SUBMERGED := 1.42
const SWIM_BODY_DRAFT := 1.5
var third_person_ground_offset := 0.0
var _road_footing: RoadFooting
var third_person_has_real_idle := false
var _pain_audio_player = null
var _shoot_audio_player = null
var _reload_audio_player = null
var _swing_audio_player = null
var _impact_audio_player = null
var _shot_audio_player = null
var _last_shot_received_audio_msec := -10000
var _fall_audio_player = null
var _unwell_audio_player = null
var _whistle_audio_player = null
var _bite_audio_player: Node = null
var _last_bite_audio_msec := -10000
var _last_primitive_hurt_audio_msec := -999999
var _pain_sound_timer := 0.0
var _critical_sound_timer := 0.0
var _was_critical := false
var third_person_loaded_path := ""
var third_person_action_animation := ""
const GroundGesture = preload("res://scripts/GroundItemGesture.gd")
var _ground_gesture: RefCounted
var third_person_action_timer := 0.0
var third_person_action_start_offset := 0.0
var _hit_reaction_forced := false
var _attack_cooldown := 0.0
var _is_aiming := false
var _scope_overlay: Control = null
var _optics: FieldOptics
var _m4_sight: Control
var _rifle_model_node: Node3D = null
var _shoot_cooldown := 0.0
var _rifle_fire_animation := ""
var _rifle_left_turn_animation := ""
var _rifle_right_turn_animation := ""
var _rifle_idle_animation := ""
var _rifle_aim_idle_animation := ""
var _rifle_walk_animation := ""
var _rifle_run_animation := ""
var _rifle_sit_animation := ""
var _rifle_prone_animation := ""
var _rifle_getup_animation := ""
var _rifle_sit_fire_animation := ""
var _rifle_prone_fire_animation := ""
var _bow_shoot_animation := ""
var _bow_aim_idle_animation := ""
var _bow_aim_walk_animation := ""
var _torch_idle_animation := ""
var _torch_walk_animation := ""
var _torch_run_animation := ""
var _torch_turn_left_animation := ""
var _torch_turn_right_animation := ""
var _torch_crouch_turn_left_animation := ""
var _torch_crouch_turn_right_animation := ""
var _torch_crouch_idle_animation := ""
var _torch_crouch_walk_animation := ""
var _rifle_reload_animation := ""
var _rifle_strafe_left_animation := ""
var _rifle_strafe_right_animation := ""
var _rifle_motion_anims_loaded := false
# Los clips retargeteados son datos inmutables: una misma libreria sirve para
# todos los personajes con el mismo esqueleto (local + puppets). Sin cache
# cada puppet re-instanciaba los 3 GLB en setup_as_puppet.
static var _rifle_motion_lib_cache: Dictionary = {}
var _motion_animations: Dictionary = {}
var _motion_posture := ""
var _cosmetic_rifle_motion := ""
var _cosmetic_rifle_time := 0.0
const RIFLE_POSTURE_MOTION_TIME := 0.35
const RIFLE_JUMP_UP_TIME := 0.20
const RIFLE_LAND_MOTION_TIME := 0.18
var _rifle_action_grip := preload("res://scripts/RifleActionGrip.gd").new()
var _puppet_motion := Vector3.ZERO
var _puppet_motion_initialized := false
var _torch_animations_loaded := false
var _drink_animation_loaded := false
var _drink_animation_length := 2.0
var _punch_animation_loaded := false
var _melee_death_animation_loaded := false
var _hit_animation_loaded := false
var _shot_animation_loaded := false
var _give_animation_loaded := false
var _was_sick := false
var _beaten_death := false
var _runover_death := false
var _torch_in_hands := false
var _has_fishing_rod := false
var _rod_walk_animation := ""
var _rod_cast_animation := ""
var _rod_idle_animation := ""
var _rod_fish_start_animation := ""
var _rod_fish_end_animation := ""
var _rod_animations_loaded := false
var _rod_animations_loading := false
var _rod_animations_pending: Array = []
var _rod_animations_deferred := false
var _is_fishing_idle := false
var _is_fishing := false
var _interact_busy := false  # bloquea interacciones con await en curso
var _eat_shortcut_serial := -1
var _throw_charging := false
var _throw_charge_time := 0.0
var _throw_anim_frozen := false
const THROW_MAX_CHARGE_TIME := 1.2
# Lanzado apuntado (lanzas/bolas): mismo gesto que el lanzado con G — el
# wind-up de AttackExternal se congela mientras se apunta y el proyectil
# sale cuando el brazo llega al punto de suelta.
var _throw_aim_hold := false
var _throw_aim_frozen := false
var _throw_release_item = null
var _throw_release_timer := 0.0
var _throw_release_revision := -1
var _throw_release_target := Vector3.ZERO
# AttackExternal swings forward at 0.82s, after its 0.40s wind-up.
const THROW_RELEASE_DELAY := 0.42
const BOW_RELEASE_DELAY := 22.0 / 30.0
const BOW_SHOT_DURATION := 1.2
var _bow_release_item = null
var _bow_release_timer := 0.0
var _bow_release_revision := -1
var _aim_pitch_saved_rotations: Dictionary = {}
var _applying_aim_pitch := false
const THROW_ANIM_FREEZE_TIME := 0.4
const THROW_MIN_FORCE := 4.0
const THROW_MAX_FORCE := 22.0
const THROW_GRAVITY := 14.0
# F mantenido: guardar al inventario; G mantenido: tirar lejos
var _f_holding := false
var _f_hold_time := 0.0
var _f_hold_triggered := false
var _g_holding := false
var _g_hold_time := 0.0
var _g_hold_item: Item
var _g_hold_revision := -1
const HOLD_THRESHOLD := 0.3
var _can_fish_near_water := false
var _is_near_fishing_shore := false
var _fishing_water_cache_pos := Vector3.INF
var _fishing_water_cache_dir := Vector3.ZERO
var _fishing_water_cache := {"near": false, "facing": false, "point": Vector3.ZERO}
var _rod_socket_keyframes: Array = []
var _rod_base_position := Vector3.ZERO
var _rod_socket_active := false
var _rod_visual_overlays: Dictionary = {}
var _active_rod_visual_key := ""
var _active_rod_visual_root: Node3D = null
var _active_rod_visual_player: AnimationPlayer = null
var _active_rod_visual_animation := ""
var _rod_action_speed_scale := 1.0
var _normal_fishing_rod_source: Node3D = null
var _normal_fishing_rod_hand_transform := Transform3D.IDENTITY
var _normal_fishing_rod_pose_ready := false
var _has_rifle := false
var _rifle_in_hands := false
var _is_reloading := false
var _is_firing := false
var _fire_button_held := false
var _rifle_burst_revision := 0
var _held_selection_revision := 0
var _rifle_ammo_initialized := false
# Pool de municion propio del M4 (5.56) — independiente del 7.62 del
# francotirador para que cada fusil guarde sus balas por separado.
var _m4_magazine := 0
var _m4_reserve_ammo := 0
var _m4_ammo_initialized := false
var _shotgun_magazine := 0
var _shotgun_reserve := 0
# Geometria de agarre/apuntado del arma en mano, en unidades del propio
# modelo. Los valores por defecto son los del francotirador; al montar un
# M4 se cargan sus medidas (espacio 0.01 x unidades crudas, ya volteado).
var _rg_eye := RIFLE_AIM_EYE
var _rg_right_knuckle := RIFLE_AIM_RIGHT_KNUCKLE
var _rg_left_knuckle := RIFLE_AIM_LEFT_KNUCKLE
var _rg_right_fingers := RIFLE_AIM_RIGHT_FINGERS
var _rg_right_palm := RIFLE_AIM_RIGHT_PALM
var _rg_left_fingers := SNIPER_AIM_LEFT_FINGERS
var _rg_left_palm := RIFLE_AIM_LEFT_PALM
var _rg_left_curl := 1.0
var _rg_left_thumb := Vector3(-0.55, 0.65, -1.7)
var _rg_right_grip := Vector3(0.5000, -0.5000, 1.2000)
var _rg_left_grip := Vector3(-1.5, -0.5, -3.8)
var _mounted_rifle_is_m4 := false
var _mounted_rifle_item := ""
# Montura del rifle "aparcada": reconstruir BoneAttachment+markers+IK+correa
# son ~45 ms dentro del RPC de disparo. Al cambiar de item el conjunto se
# retira del árbol en vez de destruirse y el próximo build del mismo rifle lo
# recoloca intacto en microsegundos.
var _parked_rifle_item := ""
var _parked_rifle_is_m4 := false
var _parked_rifle_nodes: Dictionary = {}
var _m4_saved_left_arm_poses: Array = []
var _fishing_session := 0
var _rifle_magazine := 0
var _rifle_reserve_ammo := 0
var _recoil_pitch := 0.0
var _recoil_yaw := 0.0
var _recoil_recover_speed := 3.0
var _crosshair_bloom := 0.0   # dispersion extra en px tras cada disparo
var _wind_dir := Vector3(1.0, 0.0, 0.3).normalized()
var _wind_strength := 0.0
var _wind_target_strength := 0.0
var _wind_timer := 0.0
var _breath_timer := 0.0
var _breath_pitch_offset := 0.0
var _breath_yaw_offset := 0.0
const BREATH_HOLD_DURATION := 15.0
var _breath_shift_pressed := false
var _breath_hold_timer := 0.0
var _breath_hold_active := false
var _breath_hold_recover := 0.0
var _rifle_bone_attachment: BoneAttachment3D = null
var _rifle_weapon_offset: Node3D = null
var _rifle_root: Node3D = null
var _rifle_model: Node3D = null
var _rifle_on_back: Node3D = null
const BACK_SLOT_LEFT := 0
const BACK_SLOT_RIGHT := 1
var _stored_back_items: Array = [null, null]
var _stored_back_visuals: Array = [null, null]
var _rifle_on_back_strap: Node3D = null
var _strap_skeleton: Skeleton3D = null
# Reusable invisible carry handles; the old hidden skinned sling is not built.
# The visible worn band is produced by RifleStrapScript.
static var _sling_root_pool: Array = []
const SLING_POOL_MAX := 8
var _strap_barrel_marker: Marker3D = null
var _strap_stock_marker: Marker3D = null
var _strap_guide_upper: BoneAttachment3D = null
var _strap_guide_lower: BoneAttachment3D = null
var _strap_upper_offset: Marker3D = null
var _strap_lower_offset: Marker3D = null
var _strap_prev_pts: PackedVector3Array = PackedVector3Array()
var _strap_initialized := false
var _rifle_strap_system: RefCounted = null
var _rifle_strap_update_accum := 0.0
var _rifle_right_grip: Marker3D = null
var _rifle_left_hand_grip: Marker3D = null
var _rifle_stock_ref: Marker3D = null
var _rifle_muzzle: Marker3D = null
var _rifle_stock_target: Marker3D = null
var _rifle_muzzle_target: Marker3D = null
var _rifle_shoulder_target: Marker3D = null
var _rifle_aim_target: Marker3D = null
var _rifle_solver_stable_count := 0
var _rifle_solver_ik_activated := false
var _rifle_left_elbow_pole: Marker3D = null
var _rifle_left_arm_ik: TwoBoneIK3D = null
var _rifle_right_arm_ik: TwoBoneIK3D = null
var _rifle_right_elbow_pole: Marker3D = null
var _rifle_cached_basis: Basis = Basis.IDENTITY
var _rifle_cached_rg_local: Vector3 = Vector3.ZERO
var _ik_skel: Skeleton3D = null
var _ik_lh_idx: int = -1
var _ik_skeleton_connected: bool = false
var _ik_upper_arm_idx: int = -1
var _ik_forearm_idx: int = -1
# Standing/crouched aim: the rifle is placed from the body (butt in the right
# shoulder pocket, scope line at the eye, barrel along the aim direction) and
# both arms are IK'd onto it. Points in RifleRoot/model-local units (barrel
# -Z, up +Y, right +X) measured from modern_sniper_rifle__free_lowpoly.glb.
const RIFLE_AIM_BUTT := Vector3(0.0, 0.4, 8.45)
const RIFLE_AIM_EYE := Vector3(0.0, 2.05, 4.31)
# Grip geometry (raycast against the rifle mesh): pistol grip right face at
# x≈0.26, front edge z≈3.3, back z≈4.0, y -0.2..-1.85, raked ~15° back;
# forend underside y≈0.25, sides x≈±0.4, z -6.4..-2.2.
# Knuckle = middle-finger MCP joint (MiddleFinger1 bone) target on the rifle.
const RIFLE_AIM_RIGHT_KNUCKLE := Vector3(0.40, -1.15, 3.5)
const RIFLE_AIM_LEFT_KNUCKLE := Vector3(0.70, 0.15, -1.45)
# Hand anatomy in rifle-local space (-Z barrel, +Y up, +X right):
# fingers = wrist→knuckles direction, palm = direction the palm faces.
# Right hand: knuckles stack down the grip's front-right edge, so fingers
# point down-forward-left across the grip's right face and curl around its
# front; palm presses the grip's right-back corner (faces left, down, back).
# Left hand: palm cupped under the forend, fingers up its right side.
const RIFLE_AIM_RIGHT_FINGERS := Vector3(0.0, -0.45, -0.89)
const RIFLE_AIM_RIGHT_PALM := Vector3(-0.95, -0.10, 0.22)
const RIFLE_AIM_LEFT_FINGERS := Vector3(0.95, 0.05, -0.15)
const SNIPER_AIM_LEFT_FINGERS := Vector3(0.89, 0.05, -0.45)
const RIFLE_AIM_LEFT_PALM := Vector3(0.10, 0.95, 0.15)
# Finger flexion in degrees per joint [1, 2, 3], replacing the animated finger
# pose. Kept ≤65° — sharper bends collapse the low-poly knuckle skinning.
const RIFLE_AIM_RIGHT_CURL := {
	"Thumb": [15.0, 25.0, 20.0], "Index": [30.0, 45.0, 25.0],
	"Middle": [60.0, 65.0, 35.0], "Ring": [62.0, 65.0, 35.0], "Pinky": [62.0, 60.0, 30.0],
}
# Support hand: curl around the forend, with the knuckles outside its
# right face and the fingertips turning over its upper edge.
const RIFLE_AIM_LEFT_CURL := {
	"Thumb": [18.0, 12.0, 8.0], "Index": [65.0, 65.0, 30.0],
	"Middle": [65.0, 65.0, 30.0], "Ring": [65.0, 65.0, 30.0], "Pinky": [65.0, 65.0, 30.0],
}
# Share of the hand twist absorbed by forearm roll, and how strongly the elbow
# is steered to line the forearm up with the hand.
const RIFLE_AIM_FOREARM_TWIST := 0.5
const RIFLE_AIM_FINGER_CLOSE := {"Index": 7.0, "Ring": 7.0, "Pinky": 14.0}
const RIFLE_AIM_ELBOW_STEER := 0.0
# Elbow pole directions in rifle-local space (out + down + slightly back), so
# the firing elbow doesn't flare above the shoulder in the front view.
const RIFLE_AIM_RIGHT_ELBOW := Vector3(0.55, -0.85, 0.20)
const RIFLE_AIM_LEFT_ELBOW := Vector3(-0.20, -1.0, 0.15)
const RIFLE_AIM_ELBOW_POLE := 1.0
var _rifle_aim_pose_active := false
var _ik_right_upper_arm_idx: int = -1
var _ik_right_forearm_idx: int = -1
var _ik_rh_idx: int = -1
# hand bone -> {"frame": rest anatomical frame (hand-local), "knuckle": MCP
# offset (hand-local), "fingers": [[bone, axis_local, rest_basis, deg], ...]}
var _grip_rig: Dictionary = {}
var _grip_rig_skel: Skeleton3D = null
var _grip_pivots_applied := false
var _rifle_has_cache: bool = false
var _rifle_current_ik_weight := 1.0
var _rifle_target_ik_weight := 1.0
var _last_rifle_animation_debug := ""
var _cached_exclude_rids: Array[RID] = []
var _cached_rids_dirty := true
var _cam_ray_exclude: Array[RID] = []
var _cam_ray_exclude_dirty := true
var _cam_collision_timer: float = 0.0
var _cached_cam_z: float = 0.0
var _interaction_prompt_timer := 0.0
var _stats_emit_timer := 0.0
var _ik_bone_cache: Dictionary = {}
# Cache del skeleton del modelo 3P para evitar búsquedas cada frame
var _anim_skel_cache: Skeleton3D = null
var _anim_skel_dirty := true
# Cache de materiales reutilizables para skin/ropa (evita new() cada equip/unequip)
var _skin_mat_cache: Dictionary = {}
# Throttle de bone transform update: solo forzar cuando cambia la animación
var _prev_anim_name := ""
var _bone_update_pending := false
# Alineación de RifleRoot (debug/calibración)
var _auto_align_enabled := false
var _auto_align_iteration := 0
var _auto_align_rifleidle_timer := 0.0
var _auto_align_converged := false
var _auto_align_samples: Array = []
# Medición de agarre mano derecha
var _rh_grip_measure_timer := 0.0
var _rh_grip_measure_samples: Array = []
var _rh_grip_last_dist := 0.0
var _rh_grip_logged := false
var _rifle_two_point_log_timer := 0.0
var _rifle_two_point_logged := false
var _root_align_enabled := false
var _root_align_step := 2.0
var _root_align_axis := 0
var _root_align_phase := 0
var _root_align_timer := 0.0
var _root_align_samples: Array = []
var _root_align_best_dist := 999.0
var _root_align_best_offset := Vector3.ZERO
var _root_align_converged := true
var _root_align_round := 0

@export_group("Rifle Placement")
@export var weapon_scale: float = 12.0
@export_range(0.0, 1.0) var left_hand_ik_weight := 1.0
@export var right_hand_bone_name := "mixamorig:RightHand"
@export_subgroup("WeaponOffset")
@export var weapon_offset_pos := Vector3(0.0, 0.0, 0.0) # rifle anchored via BoneAttachment3D; adjust RifleRoot local if needed
@export var weapon_offset_rot_deg := Vector3(0.0, 135.0, 0.0) # fixed orientation — do not change
@export var ik_enabled := false
@export_subgroup("RifleRoot Local")
@export var rifle_root_offset := Vector3.ZERO # unused: rifle is translated along the real barrel line

var _frontal_camera := false
var _side_camera := false
var _left_camera := false
var _rear_camera := false
var _top_camera := false
var _aerial_camera := false
var _aerial_pos := Vector3(0.0, 0.0, 0.0)
var _aerial_height := 600.0
const _AERIAL_MIN_HEIGHT := 100.0
const _AERIAL_MAX_HEIGHT := 1500.0
const _AERIAL_PAN_SPEED := 400.0
const _AERIAL_ZOOM_STEP := 100.0

var _crosshair_check_timer := 0.0
var is_jumping := false
var _jump_velocity := 0.0
var _jump_apex := false
var _jump_animation_timer := 0.0
var is_dead := false
var _death_anim_played := false
var death_pose_time := 0.0
var _puppet_death_remove_timer := 0.0
var _puppet_naked_pending := false
var _puppet_naked_timer := 0.0
var is_sprinting := false
var _sprint_double_tap := false
var _sprint_hold_exhausted := false
var _last_forward_press_time := 0.0
const DOUBLE_TAP_WINDOW := 0.3
var is_crouching := false
var _force_crouch := false
var is_moving := false
var is_rowing := false
var _feet_blood_timer := 0.0
var _feet_notice_timer := 0.0
var _feet_cold_notice_timer := 0.0
var _feet_emit_timer := 0.0
var _feet_wounded_notice := false
var _bleed_drip_timer := 0.0
var in_shelter := false
var is_in_water := false
var wetness := 0.0
var _rain_wetting := false
var flashlight_charge := 0.0
var held_index := 0
var _consumption_pending := false
var _consumption_is_drink := false
var _consumption_item_name := ""
signal action_cancelled
var _action_serial := 0
var _action_started_frame := -1
var _active_consumption_timer: Timer = null
var _local_action_pending := false
var _held_item_reference = null
var _held_item_external := false
var equipped_clothing := ""
var equipped_backpack := ""
# Survival deformable clothing nodes inside the adapted model (mesh name -> node).
var _survival_cloth_nodes := {}
var _survival_body_nodes := {}
var _worn_survival := {}        # item_name -> true while the garment is shown
var _equipped_slots := {}         # slot -> item_name currently equipped
var _equipped_pelt := {}          # item_name -> hide species of the worn pelt garment
var _active_pelt_species := ""    # species being equipped right now (read by the wear fns)
var _initializing := true         # true during _ready, prevents drop_excess

var _pitch := 0.0
var _gravity := ProjectSettings.get_setting("physics/3d/default_gravity") as float
var _walk_bob := 0.0
var _walk_intensity := 0.0
var _turn_input := 0.0
var _water_depth := 0.0

var _water_step_timer := 0.0
var _water_step_left := false
var _last_water_pos := Vector3.INF
var _water_motion_pause := 0.0
var _raised_swim_hands := 0
var _water_sink := 0.0
var _water_notice_cooldown := 0.0
var _water_query_timer := 0.0
var _is_swimming := false
var _pushing_boat: Node3D = null
var _pushing_boat_timer := 0.0
var _pushing_send_timer := 0.0
var _pushing_direction := Vector3.ZERO
var _aim_screen_offset := Vector2.ZERO
var is_puppet := false
var _client_frame_profiler: Node = null
var _puppet_anim := "idle"
var _puppet_current_anim := ""
var is_custom_character: bool = false
var is_clothing_model: bool = false
var _custom_body_mesh_name: String = ""
var _custom_clothing_mesh_names: Dictionary = {}
var puppet_model_path: String = ""

func setup_as_puppet() -> void:
	is_puppet = true
	# Disable physics entirely — puppet position is set via puppet_apply
	set_physics_process(false)
	# Lightweight puppet: only load 3D model + animations, skip everything heavy
	if puppet_model_path.is_empty():
		var gs := get_node_or_null("/root/GameState")
		if gs != null:
			puppet_model_path = gs.get_selected_model_path()
	# The puppet needs the torch light so puppet_set_torch can show it lit
	# (the same light a local player gets in _create_body).
	torch_light = OmniLight3D.new()
	torch_light.name = "TorchLight"
	torch_light.visible = false
	torch_light.light_energy = 5.0
	torch_light.omni_range = 22.0
	torch_light.omni_attenuation = 0.8
	torch_light.light_color = Color(1.0, 0.7, 0.3)
	torch_light.shadow_enabled = false
	# El fogonazo existe desde el inicio con la luz inerte (energía 0): los
	# materiales cercanos al puppet dibujan siempre la variante "con luz
	# posicional" y el primer disparo remoto no compila pipelines (~150-220 ms).
	_prepare_muzzle_flash()
	_create_third_person_model()
	if third_person_model != null:
		third_person_model.visible = true
		# Find skeleton and bone indices for hand/backpack sockets
		_spine_skeleton = _find_skeleton(third_person_model)
		_spine_bone_idx = -1
		if _spine_skeleton != null:
			for bone_name in ["mixamorig:Spine2", "mixamorig:Spine1", "mixamorig:Spine", "mixamorig_Spine2", "mixamorig_Spine1", "mixamorig_Spine", "Spine2", "Spine1", "Spine"]:
				_spine_bone_idx = _spine_skeleton.find_bone(bone_name)
				if _spine_bone_idx != -1:
					break
			_bind_backpack_socket()
			_hand_skeleton = _spine_skeleton
			_hand_bone_idx = -1
			_left_hand_bone_idx = -1
			if _hand_skeleton != null:
				for bone_name in ["mixamorig:RightHand", "mixamorig:LeftHand", "mixamorig_RightHand", "mixamorig_LeftHand", "RightHand", "LeftHand"]:
					_hand_bone_idx = _hand_skeleton.find_bone(bone_name)
					if _hand_bone_idx != -1:
						break
				for bone_name in ["mixamorig:LeftHand", "mixamorig_LeftHand", "LeftHand"]:
					_left_hand_bone_idx = _hand_skeleton.find_bone(bone_name)
					if _left_hand_bone_idx != -1:
						break
			_head_skeleton = _spine_skeleton
			_head_bone_idx = -1
			if _head_skeleton != null:
				for bone_name in ["mixamorig:Head", "mixamorig_Head", "Head", "head", "Cabeza"]:
					_head_bone_idx = _head_skeleton.find_bone(bone_name)
					if _head_bone_idx != -1:
						break
			_bind_headwear_socket_signal()
	if _hand_skeleton != null and not is_instance_valid(_grip_modifier):
		_grip_modifier = preload("res://scripts/HeldGripModifier.gd").new()
		_grip_modifier.name = "HeldGripModifier"
		_grip_modifier.controller = self
		_hand_skeleton.add_child(_grip_modifier)
	# PvP: puppets are the only shootable representation of remote players —
	# give them damage hitboxes so rifle rays connect and headshots register.
	add_to_group("remote_player")
	_create_puppet_hitboxes()
	# Reset cached puppet visual state so the first puppet_apply_visuals after
	# model creation always equips clothing, held item, backpack and anim even
	# if _update_remote_players ran while the puppet was in _pending_puppets.
	_puppet_clothing = ""
	_puppet_clothing_colors = []
	_puppet_held = ""
	_puppet_backpack = ""
	_puppet_current_anim = ""
	set_process(true)
	set_process_input(false)
	set_physics_process(false)

func _create_puppet_hitboxes() -> void:
	if not is_puppet or _collision_shape != null:
		return
	# The rifle/arrow ray only honors Area3D nodes named *Hitbox. At Mixamo
	# 0.72 scale the standing body spans y=0..2.30 m (hips ~1.49 m, chest ~2.00 m,
	# neck ~2.23 m, head ~2.38..2.65 m). Size the body capsule to cover legs +
	# torso up to the neck, and attach a second torso capsule to the spine bone
	# so leaning/crouching/running animations stay solid across the chest.
	var body_area := Area3D.new()
	body_area.name = "BodyHitbox"
	body_area.collision_layer = 1
	body_area.collision_mask = 0
	body_area.monitorable = true
	body_area.monitoring = false
	var body_col := CollisionShape3D.new()
	var body_capsule := CapsuleShape3D.new()
	body_capsule.radius = 0.46
	body_capsule.height = 2.30
	body_col.shape = body_capsule
	body_col.position.y = 1.15
	body_area.add_child(body_col)
	add_child(body_area)
	if _spine_skeleton != null and _spine_bone_idx >= 0:
		var spine_attach := BoneAttachment3D.new()
		spine_attach.name = "SpineHitboxAttach"
		spine_attach.bone_name = _spine_skeleton.get_bone_name(_spine_bone_idx)
		_spine_skeleton.add_child(spine_attach)
		var torso_area := Area3D.new()
		torso_area.name = "BodyHitboxSpine"
		torso_area.collision_layer = 1
		torso_area.collision_mask = 0
		torso_area.monitorable = true
		torso_area.monitoring = false
		var torso_col := CollisionShape3D.new()
		var torso_capsule := CapsuleShape3D.new()
		torso_capsule.radius = 38.0
		torso_capsule.height = 115.0
		torso_col.shape = torso_capsule
		torso_area.add_child(torso_col)
		spine_attach.add_child(torso_area)
	if _head_skeleton != null and _head_bone_idx >= 0:
		var attach := BoneAttachment3D.new()
		attach.name = "HeadHitboxAttach"
		attach.bone_name = _head_skeleton.get_bone_name(_head_bone_idx)
		_head_skeleton.add_child(attach)
		var head_area := Area3D.new()
		head_area.name = "HeadHitbox"
		head_area.collision_layer = 1
		head_area.collision_mask = 0
		head_area.monitorable = true
		head_area.monitoring = false
		var head_col := CollisionShape3D.new()
		var head_sphere := SphereShape3D.new()
		# Bone space is in centimetres — the armature carries a 0.01 scale.
		head_sphere.radius = 30.0
		head_col.shape = head_sphere
		head_col.position = Vector3(0.0, 16.0, 0.0)
		head_area.add_child(head_col)
		attach.add_child(head_area)
	else:
		var head_area := Area3D.new()
		head_area.name = "HeadHitbox"
		head_area.collision_layer = 1
		head_area.collision_mask = 0
		head_area.monitorable = true
		head_area.monitoring = false
		var head_col := CollisionShape3D.new()
		var head_sphere := SphereShape3D.new()
		head_sphere.radius = 0.28
		head_col.shape = head_sphere
		head_col.position.y = 2.45
		head_area.add_child(head_col)
		add_child(head_area)

var _puppet_clothing := ""
var _puppet_clothing_colors: Array = []
var _puppet_held := ""
var _puppet_backpack := ""
var _applied_appearance := false
var _puppet_char_name := ""
var _puppet_top_color := Color(0.5, 0.5, 0.5)
var _puppet_bottom_color := Color(0.3, 0.3, 0.3)
var _puppet_shoes_color := Color(0.15, 0.15, 0.15)
var _puppet_hair_color := Color(0.2, 0.15, 0.1)
var _puppet_skin_color := Color(0.8, 0.7, 0.6)
var _puppet_top_camo := false
var _puppet_bottom_camo := false

func puppet_move(pos: Vector3, rot: float) -> void:
	var displacement := pos - global_position
	_puppet_motion = displacement if _puppet_motion_initialized and displacement.length_squared() < 64.0 else Vector3.ZERO
	_puppet_motion_initialized = true
	global_position = pos
	rotation.y = rot

func puppet_apply(pos: Vector3, rot: float, anim: String, consumption_ms := 0) -> void:
	var ground_fields := GroundGesture.decode(anim)
	if is_instance_valid(rowing_boat) and not _boat_standing and not anim.to_lower().contains("dead"):
		_sync_puppet_action_audio(anim, consumption_ms)
		return
	if is_dead:
		end_ground_gesture(false)
		_sync_puppet_action_audio("dead")
		# Still update position for dead puppets (corpse sync)
		global_position = pos
		rotation.y = rot
		# A melee-tagged death packet may arrive after a generic "dead" sync —
		# upgrade the corpse to the beaten visual instead of staying procedural.
		if not _beaten_death and anim.to_lower().find("melee") >= 0:
			_apply_melee_death_visual()
		if anim == "dead_runover":
			_apply_runover_fall()
		return
	puppet_move(pos, rot)
	if anim == HOUSE_SLEEP:
		# A snapshot may arrive before setup_as_puppet builds the rig.
		if third_person_model == null:
			return
		if _puppet_anim != HOUSE_SLEEP:
			_sync_puppet_action_audio(anim)
			_pose_house_sleeper()
		_puppet_current_anim = HOUSE_SLEEP
		_puppet_anim = anim
		return
	var leaving_bed := _puppet_anim == HOUSE_SLEEP
	if leaving_bed:
		if third_person_model != null:
			third_person_model.transform = _upright_model
		_puppet_current_anim = ""
	if not ground_fields.is_empty():
		_sync_ground_gesture(ground_fields)
		anim = _ground_pickup_clip() if ground_fields[0] == "pickup" else "eat"
	elif _ground_gesture != null:
		end_ground_gesture()
	_puppet_anim = anim
	_throw_aim_hold = anim == "throw_aim"
	_sync_puppet_action_audio(anim, consumption_ms)
	if (_uses_sailing_consumption_pose() and anim == "idle") \
			or (_puppet_action_audio_kind in ["drink", "eat"] and _uses_consumption_overlay()):
		anim = "prone" if is_prone else ("sitting" if is_sitting else "sneak")
	if anim.to_lower().find("dead") >= 0:
		is_dead = true
		death_pose_time = 0.0
		_puppet_death_remove_timer = 0.0
		third_person_action_timer = 0.0
		third_person_action_animation = ""
		_restore_aim_pitch_pose(_hand_skeleton)
		_restore_grip_origins()
		_rifle_action_grip.clear()
		if is_instance_valid(_grip_modifier):
			_grip_modifier.active = false
		if is_instance_valid(_rifle_left_arm_ik):
			_rifle_left_arm_ik.active = false
		if flashlight != null:
			flashlight.visible = false
		add_to_group("interactable")
		if _death_anim_played:
			return
		_death_anim_played = true
		_apply_melee_death_visual()
		if anim == "dead_runover":
			_apply_runover_fall()
		if not _beaten_death and third_person_animation_player != null:
			third_person_animation_player.stop()
		_puppet_current_anim = anim
		return
	# Do not let a 20 Hz locomotion/idle state snapshot cancel an active hit or
	# shot reaction clip mid-flinch; clear _puppet_current_anim when the action
	# timer ends so locomotion resumes seamlessly right after.
	if third_person_action_timer > 0.0 and not third_person_action_animation.is_empty():
		var incoming_lower := anim.to_lower()
		var fire_to_motion := _is_rifle_fire_clip(third_person_action_animation) and (incoming_lower.contains("walk")
			or incoming_lower.contains("run") or incoming_lower.contains("strafe") or incoming_lower.contains("reload")
			or (_is_rifle_fire_clip(anim) and _puppet_motion.length_squared() > 0.000001))
		if fire_to_motion and incoming_lower.contains("reload"):
			third_person_action_timer = 0.0
			third_person_action_animation = ""
			_is_firing = false
		if _forced_hit_reaction_active() or (not fire_to_motion and not incoming_lower.contains("shot") and not incoming_lower.contains("hit") and not incoming_lower.contains("attack") and not incoming_lower.contains("punch")):
			_update_puppet_ground_alignment(0.08)
			return
	if third_person_animation_player != null and anim.to_lower().contains("reload") and _is_rifle_item_name(_puppet_held):
		var reload_clip := _pick_rifle_reload_animation()
		if not reload_clip.is_empty():
			var finished_same_reload := _puppet_current_anim == anim and not third_person_animation_player.is_playing() and third_person_animation_player.assigned_animation == reload_clip
			if third_person_animation_player.current_animation != reload_clip and not finished_same_reload:
				var fraction := 0.0
				var old_clip := third_person_animation_player.current_animation
				if _is_rifle_reload_clip(old_clip):
					fraction = third_person_animation_player.current_animation_position / maxf(third_person_animation_player.get_animation(old_clip).length, 0.001)
				third_person_animation_player.play(reload_clip, 0.08)
				if fraction > 0.0:
					third_person_animation_player.seek(fraction * third_person_animation_player.get_animation(reload_clip).length, true)
			third_person_animation_player.speed_scale = _rifle_reload_speed(reload_clip)
			_puppet_current_anim = anim
			_update_puppet_ground_alignment(0.08)
			return
	# Direction can change while the network's generic "walk"/"run" tag stays
	# unchanged. Use the rendered displacement, never the local keyboard.
	var rifle_motion := _remote_rifle_motion(anim)
	if not rifle_motion.is_empty() and third_person_animation_player != null:
		if third_person_animation_player.current_animation != rifle_motion or not third_person_animation_player.is_playing():
			third_person_animation_player.play(rifle_motion, 0.15)
		_puppet_current_anim = anim
		_update_puppet_ground_alignment(0.08)
		return
	if third_person_animation_player != null and anim != _puppet_current_anim:
		var target := ""
		if anim.begins_with("rod/"):
			_load_rod_animations()
		# Try exact animation name first (both clients load same animations)
		if anim == MINING_CLIP or anim == "work_swing":
			target = _mining_clip()
		elif not anim.is_empty() and third_person_animation_player.has_animation(anim):
			target = anim
		else:
			# Fall back to keyword matching
			var lower := anim.to_lower()
			var holding_rifle_now: bool = _has_rifle if _puppet_held.is_empty() else _is_rifle_item_name(_puppet_held)
			if lower.find("riflefire") >= 0 and not _rifle_fire_animation.is_empty():
				target = _rifle_fire_animation
			elif lower.find("rifleaim") >= 0 and not _rifle_aim_idle_animation.is_empty():
				target = _rifle_aim_idle_animation
			elif lower.find("rifleidle") >= 0 and not _rifle_idle_animation.is_empty():
				target = _rifle_idle_animation
			elif lower.find("riflewalk") >= 0 and not _rifle_walk_animation.is_empty():
				target = _rifle_walk_animation
			elif lower.find("riflerun") >= 0 and not _rifle_run_animation.is_empty():
				target = _rifle_run_animation
			elif lower.find("stair") >= 0 and not third_person_stairs_animation.is_empty():
				target = third_person_stairs_animation
			elif lower.find("sneak_walk") >= 0 or lower.find("sneakwalk") >= 0 or (is_crouching and (lower == "walk" or lower == "run")):
				target = third_person_sneak_walk_animation if not third_person_sneak_walk_animation.is_empty() else third_person_sneak_animation
			elif lower.find("sneak") >= 0 or (is_crouching and lower == "idle"):
				target = third_person_sneak_animation
			elif lower.find("run") >= 0:
				target = _rifle_run_animation if (holding_rifle_now and not _rifle_run_animation.is_empty()) else third_person_run_animation
			elif lower.find("walk") >= 0:
				target = _rifle_walk_animation if (holding_rifle_now and not _rifle_walk_animation.is_empty()) else third_person_walk_animation
			elif lower.find("idle") >= 0:
				target = (_rifle_aim_idle_animation if _is_aiming else _rifle_idle_animation) if (holding_rifle_now and not _rifle_idle_animation.is_empty()) else third_person_idle_animation
			elif lower.find("jumpdown") >= 0 or lower.find("jump_down") >= 0:
				target = third_person_jump_down_animation
			elif lower.find("jump") >= 0:
				target = third_person_jump_animation
			elif lower.find("shot") >= 0:
				target = third_person_shot_animation
			elif lower.find("hit") >= 0:
				target = third_person_hit_animation
			elif lower.find("punch") >= 0:
				target = third_person_punch_animation
			elif lower.find("attack") >= 0:
				target = third_person_attack_animation
			elif lower.begins_with("throw"):
				target = _throw_animation_name()
			elif lower == "prone":
				target = _rifle_prone_animation
			elif lower.find("sit") >= 0:
				target = third_person_sit_animation
			elif lower.find("sleep") >= 0:
				target = third_person_sleep_animation
			elif lower == "plant_eat" or lower.contains("eat"):
				target = third_person_eat_animation
			elif lower.find("drink") >= 0:
				target = third_person_drink_animation
			elif lower.find("plant") >= 0:
				target = third_person_plant_animation
			elif lower.find("gather") >= 0 or lower.find("forage") >= 0 or lower.find("chop") >= 0:
				target = third_person_gather_animation
			elif lower.find("fish") >= 0:
				target = third_person_fish_animation
			elif lower.find("swim") >= 0:
				target = _motion("swim")
			elif lower.find("interact") >= 0:
				target = third_person_interact_animation
			elif lower.find("dying") >= 0 or lower.find("dead") >= 0:
				target = third_person_dying_animation
			elif lower.find("low") >= 0:
				target = third_person_low_health_animation
		if not target.is_empty() and third_person_animation_player.has_animation(target):
			# A model can finish loading in the middle of the sip. Seek once,
			# not on each pose packet, and never seek the underlying seated clip.
			var joining := consumption_ms > 0 and anim in ["drink", "eat"]
			# Blending from the placeholder idle would align the sleeper's
			# standing hips to the mattress and sink the body through it.
			var already_asleep := target == third_person_sleep_animation and _puppet_current_anim.is_empty()
			var skip_blend := leaving_bed or already_asleep or (joining and consumption_ms >= 150)
			third_person_animation_player.play(target, 0.0 if skip_blend else 0.15, _action_speed(target))
			# Gesture clips (kneel/talk) keep a canonical start offset so remote
			# players see the same readable part of the clip as the sender.
			var clip_offset := _third_person_clip_start_offset(target)
			if joining:
				clip_offset = minf(consumption_ms * .001, third_person_animation_player.get_animation(target).length)
			if clip_offset > 0.0:
				third_person_animation_player.seek(clip_offset, true)
			else:
				third_person_animation_player.advance(0.0)
			if _ground_gesture != null:
				third_person_animation_player.seek(minf(_ground_gesture.elapsed,
					third_person_animation_player.get_animation(target).length), true)
			if target == _motion("throw_object"):
				var throw_start := 0.0 if anim == "throw_aim" else THROW_ANIM_FREEZE_TIME
				if _puppet_held.is_empty():
					throw_start += THROW_RELEASE_DELAY
				third_person_animation_player.seek(throw_start, true)
				third_person_animation_player.speed_scale = 1.0
			_puppet_current_anim = anim
			_update_puppet_ground_alignment(1.0)
			# Confirmed impact audio arrives through a reliable hit event. Swing
			# sounds still follow the attacker's synced action clip.
			if target == third_person_punch_animation or target == third_person_attack_animation:
				_schedule_melee_swing_sound(MELEE_PUNCH_IMPACT_DELAY if target == third_person_punch_animation else MELEE_SWING_IMPACT_DELAY)

var _puppet_action_audio_kind := ""
var _puppet_consumption_started_msec := 0

func _sync_puppet_action_audio(anim: String, consumption_ms := 0) -> void:
	var lower := anim.to_lower()
	var kind := ""
	if is_dead or lower.contains("dead") or lower.contains("death") or lower.contains("dying"):
		_stop_consumption_audio()
		if is_instance_valid(_reload_audio_player): _reload_audio_player.stop()
	else:
		if lower.contains("eat"): kind = "eat"
		elif lower.contains("drink"): kind = "drink"
		elif lower.contains("reload"): kind = "reload"
		elif anim == MINING_CLIP: kind = "mine"
		elif lower.contains("chop"): kind = "chop"
	# A drinking puppet uses the same left-hand bottle as the local actor.
	# Recheck after model creation, even when the audio action is unchanged.
	if kind == "drink" and (_puppet_held in Item.DRINK_BOTTLES or _is_sailing()):
		if is_instance_valid(_drink_hand_root) and _drink_hand_root.get_child_count() == 0:
			_build_third_person_drink_bottle_left_hand()
		if is_instance_valid(third_person_hand_item_root):
			third_person_hand_item_root.visible = false
	elif kind == "eat":
		if kind != _puppet_action_audio_kind or _drink_grip != null:
			_build_eating_prop()
	else:
		if is_instance_valid(_drink_hand_root) and _drink_hand_root.get_child_count() > 0:
			_clear_third_person_drink_bottle_left_hand()
		if is_instance_valid(third_person_hand_item_root):
			third_person_hand_item_root.visible = _ground_gesture == null or _ground_gesture.grabbed
	if kind == _puppet_action_audio_kind: return
	if _puppet_action_audio_kind == "reload" and is_instance_valid(_reload_audio_player):
		_reload_audio_player.stop()
	_puppet_action_audio_kind = kind
	_puppet_consumption_started_msec = Time.get_ticks_msec() - consumption_ms
	# Audio follows the action even while the model is loading or a hit clip
	# temporarily overrides it. Repeated snapshots must not restart the sample.
	_stop_consumption_audio()
	var serial := _mark_action_started()
	match kind:
		"drink": _play_consumption_audio(true, _drink_animation_length if _uses_consumption_overlay() else 1.8, serial)
		"eat": _play_consumption_audio(false, 2.0 if _uses_consumption_overlay() else 1.6, serial)
		"reload": _play_reload_sound()
		"chop", "mine": _play_puppet_chop_sound(kind == "mine")

func puppet_apply_visuals(clothing: String, held_item: String, backpack: String, clothing_colors: Array = []) -> void:
	if not is_puppet:
		return
	if third_person_model == null:
		return
	# If dead and naked swap not yet done, ensure pending is active
	if is_dead and clothing.is_empty() and not _puppet_naked_pending:
		if third_person_model != null and third_person_model.name != "NakedCorpse":
			_puppet_naked_pending = true
			_puppet_naked_timer = 0.0
	# An empty first snapshot also has to remove the model's starter outfit.
	var strip_starters := clothing.is_empty() and not is_dead and not _equipped_slots.is_empty()
	# Loot already dropped on the server. Let the existing corpse swap remove
	# the garments after the fall, not while the bumper is still visible.
	if not _runover_death and (strip_starters or clothing != _puppet_clothing or clothing_colors != _puppet_clothing_colors):
		_puppet_clothing = clothing
		_puppet_clothing_colors = clothing_colors.duplicate()
		var new_items: Array = []
		var new_colors: Array = []
		var new_species: Array = []
		if clothing.is_empty():
			if is_dead:
				# Dead body: delay naked swap until death animation finishes
				_puppet_naked_pending = true
				_puppet_naked_timer = 0.0
				new_items = []
				new_colors = []
			else:
				# Living puppet with no clothing: show naked body
				new_items = []
				new_colors = []
		else:
			var raw_names := clothing.split(",")
			for ri in range(raw_names.size()):
				# Pelt garments carry their species as "name|species" so remote
				# players render the same animal hide (fisherman cap -> wolf
				# head, jacket -> wolf fur). Plain names stay valid for peers
				# that never wear pelt clothing.
				var entry := raw_names[ri].strip_edges()
				var sp := ""
				if entry.contains("|"):
					var parts := entry.split("|")
					entry = parts[0]
					sp = parts[1] if parts.size() > 1 else ""
				if not entry.is_empty():
					new_items.append(entry)
					new_species.append(sp)
					var c: Variant = clothing_colors[ri] if ri < clothing_colors.size() else null
					new_colors.append(c if c is Color else Color(0, 0, 0, 0))
		# The model already wears starter clothes before the first snapshot.
		# Diff the actual slots so a barefoot arrival doesn't keep its sneakers.
		for name in _equipped_slots.values():
			if not new_items.has(name):
				unequip_clothing(name)
		# Equip items in the new list
		for ni in range(new_items.size()):
			equip_clothing(new_items[ni], new_colors[ni], null, new_species[ni])
		if _applied_appearance:
			_apply_puppet_appearance()
	# Update held item. has_rifle es el flag autoritativo de "va armado": si
	# llega true pero held_item viene vacio o con otro nombre (bot que perdio
	# el item del meta, datagram desincronizado), el puppet seguia con las
	# animaciones de rifle y las manos vacias. El visual obedece al flag.
	var vis_held := held_item
	if vis_held==Shotgun.LEGACY_NAME: vis_held=Shotgun.NAME
	if _has_rifle and not _is_rifle_item_name(vis_held):
		vis_held = "Fusil de asalto"
	# El rifle vive fuera de third_person_hand_item_root: si otra ruta lo libero
	# sin cambiar _puppet_held (p.ej. el clear de equipo al vestir ropa), el
	# check de nombre no lo reconstruiria nunca. Reconstruir si falta.
	# A ground gesture temporarily owns the hand slot and hides the rifle.
	var rifle_visual_missing := _ground_gesture == null and _is_rifle_item_name(vis_held) and not is_instance_valid(_rifle_root)
	if vis_held != _puppet_held or rifle_visual_missing:
		_puppet_held = vis_held
		_update_puppet_held_item(vis_held)
	# Update backpack. Si el visual se perdio por cualquier rebuild (los
	# puppets no tienen inventory/equipment y no pueden regenerarlo ahi),
	# se reconstruye aqui aunque el nombre no haya cambiado.
	var bp_visual_missing := not backpack.is_empty() and third_person_back_item_root != null and third_person_back_item_root.get_node_or_null("BackpackAsset") == null
	if backpack != _puppet_backpack or bp_visual_missing:
		_puppet_backpack = backpack
		if third_person_back_item_root != null:
			for child in third_person_back_item_root.get_children():
				# Backpack refreshes must not destroy separately synced shoulder
				# equipment; those nodes are owned by _stored_back_visuals.
				if _stored_back_visuals.has(child):
					continue
				third_person_back_item_root.remove_child(child)
				child.free()
		if not backpack.is_empty():
			equipped_backpack = backpack
			_build_third_person_backpack()
		else:
			equipped_backpack = ""

func puppet_set_aiming(aiming: bool) -> void:
	if not is_puppet:
		return
	# A snapshot sent before the bite may arrive after its reliable hit event.
	# Keep the short reaction visible; subsequent snapshots restore the stance.
	aiming = aiming and not _forced_hit_reaction_active()
	_is_aiming = aiming
	if not aiming:
		# Release the direct-aim state immediately — the next _update_rifle_ik
		# has to rebuild the idle grip instead of holding the last eye-line pose.
		_rifle_aim_pose_active = false
		_restore_grip_origins()

func puppet_apply_appearance(char_name: String, top_color: Color, bottom_color: Color, shoes_color: Color, hair_color: Color, skin_color: Color, top_camo: bool, bottom_camo: bool) -> void:
	if not is_puppet:
		return
	_applied_appearance = true
	_puppet_char_name = char_name
	_puppet_top_color = top_color
	_puppet_bottom_color = bottom_color
	_puppet_shoes_color = shoes_color
	_puppet_hair_color = hair_color
	_puppet_skin_color = skin_color
	_puppet_top_camo = top_camo
	_puppet_bottom_camo = bottom_camo
	_apply_puppet_appearance()

func _apply_puppet_appearance() -> void:
	if third_person_model == null:
		return
	# Apply Tops — reutilizar material cacheado si existe
	var top_mi: MeshInstance3D = _find_mesh_in_third_person("Tops")
	if top_mi != null:
		var top_key := "puppet_top"
		var tmat: StandardMaterial3D = _skin_mat_cache.get(top_key) as StandardMaterial3D
		if tmat == null:
			tmat = StandardMaterial3D.new()
			tmat.roughness = 0.8
			_skin_mat_cache[top_key] = tmat
		if _puppet_top_camo:
			if tmat.albedo_texture == null:
				tmat.albedo_texture = _make_camo_texture()
				tmat.albedo_color = Color.WHITE
				MaterialFactory.cloth_detail(tmat, "jersey")
			top_mi.material_override = tmat
		else:
			top_mi.material_override = MaterialFactory.make_clothing_material("top", _puppet_top_color)
	# Apply Bottoms
	var bot_mi: MeshInstance3D = _find_mesh_in_third_person("Bottoms")
	if bot_mi != null:
		var bot_key := "puppet_bot"
		var bmat: StandardMaterial3D = _skin_mat_cache.get(bot_key) as StandardMaterial3D
		if bmat == null:
			bmat = StandardMaterial3D.new()
			bmat.roughness = 0.8
			_skin_mat_cache[bot_key] = bmat
		if _puppet_bottom_camo:
			if bmat.albedo_texture == null:
				bmat.albedo_texture = _make_camo_texture()
				bmat.albedo_color = Color.WHITE
				MaterialFactory.cloth_detail(bmat, "denim")
			bot_mi.material_override = bmat
		else:
			bot_mi.material_override = MaterialFactory.make_clothing_material("bottom", _puppet_bottom_color)
	# Apply Shoes
	var shoes_mi: MeshInstance3D = _find_mesh_in_third_person("Shoes")
	if shoes_mi != null:
		shoes_mi.material_override = MaterialFactory.make_clothing_material("shoes", _puppet_shoes_color)
	# Apply skin color (shrink -8 mm like local player so skin never pokes through Tops/Bottoms)
	_char_top_color = _puppet_top_color
	_char_bottom_color = _puppet_bottom_color
	_char_shoes_color = _puppet_shoes_color
	_char_hair_color = _puppet_hair_color
	_char_skin_color = _puppet_skin_color
	CharacterFaces.fit(third_person_model, _puppet_skin_color)
	for body_name in ["Desnudo_arms", "Desnudo_hands", "Desnudo_torso", "Desnudo_legs", "Desnudo_feet",
			"Body_torso", "Body_arms", "Body_hands", "Body_legs", "Body_feet"]:
		var bmi: MeshInstance3D = _find_mesh_in_third_person(body_name)
		_tint_mesh(bmi, _puppet_skin_color, -0.008)
	# Apply skin to head/full body
	_tint_mesh(_head_mesh, _puppet_skin_color)
	_tint_mesh(_full_body_mesh, _puppet_skin_color)
	_tint_mesh(_body_no_head_mesh, _puppet_skin_color)
	var p_style := CharacterGrooming.style_for(_puppet_char_name)
	var p_stage := CharacterGrooming.stage_from_identity(_puppet_char_name, 0.0)
	CharacterGrooming.apply(third_person_model, p_style, _puppet_hair_color, p_stage)


func puppet_set_rifle(has_rifle: bool) -> void:
	if not is_puppet:
		return
	_has_rifle = has_rifle

func puppet_set_state_flags(sleeping: bool, sitting: bool, prone: bool, crouching: bool) -> void:
	if not is_puppet:
		return
	is_sleeping = sleeping
	is_sitting = sitting
	is_prone = prone
	is_crouching = crouching

var _puppet_torch_lit := false
var _torch_lit: bool:
	get:
		if is_puppet:
			return _puppet_torch_lit
		var held = get_held_item()
		return held != null and held.is_lit_torch()
var _puppet_back_items_sig := ""

func puppet_set_torch(lit: bool) -> void:
	if not is_puppet:
		return
	# El estado encendido viaja por sync_player_state y se re-aplica en cada
	# rebuild del modelo (_build_third_person_torch fuerza visible=false si
	# mira el meta torch_lit, que el puppet no tiene).
	_puppet_torch_lit = lit
	if torch_light != null:
		torch_light.visible = lit

func puppet_set_flashlight(on: bool) -> void:
	if not is_puppet:
		return
	if flashlight == null:
		flashlight = SpotLight3D.new()
		flashlight.name = "Flashlight"
		flashlight.visible = false
		flashlight.light_energy = 3.0
		flashlight.spot_range = 18.0
		flashlight.spot_angle = 35.0
		flashlight.shadow_enabled = false
		var host: Node3D = third_person_model if third_person_model != null else self
		host.add_child(flashlight)
		flashlight.position = Vector3(0.0, 1.35, 0.0)
		flashlight.rotation_degrees = Vector3(-8.0, 180.0, 0.0)
	flashlight.visible = on
	_sync_headlamp_light_pose()

# Public, visual-only copy of the two shoulder slots. Unlike inventory this is
# meant to be broadcast: carrying a rifle/bow/rod on the back is observable
# equipment, not private loot information.
func public_back_items_data() -> Array:
	var out: Array = []
	for entry in _stored_back_items:
		if entry is Dictionary:
			var nm := str((entry as Dictionary).get("name", ""))
			var tp := str((entry as Dictionary).get("type", ""))
			out.append({"name": nm, "type": tp} if not nm.is_empty() and not tp.is_empty() else {})
		else:
			out.append({})
	return out

# Remote puppets do not own an inventory, but their visible shoulder equipment
# still has to mirror the public sync state. Rebuild only on signature changes
# or when a model rebuild wiped one of the visuals.
func puppet_apply_back_items(items: Array) -> void:
	if not is_puppet:
		return
	var normalized: Array = []
	for slot in range(_stored_back_items.size()):
		var entry: Dictionary = {}
		if slot < items.size() and items[slot] is Dictionary:
			var data: Dictionary = items[slot]
			var nm := str(data.get("name", ""))
			var tp := str(data.get("type", ""))
			if not nm.is_empty() and not tp.is_empty():
				entry = {"name": nm, "type": tp}
		normalized.append(entry)
	var sig := JSON.stringify(normalized)
	var visual_missing := false
	for slot in range(_stored_back_items.size()):
		var wants_visual: bool = not (normalized[slot] as Dictionary).is_empty()
		var has_visual: bool = slot < _stored_back_visuals.size() and is_instance_valid(_stored_back_visuals[slot])
		if wants_visual != has_visual:
			visual_missing = true
			break
	if sig == _puppet_back_items_sig and not visual_missing:
		return
	_puppet_back_items_sig = sig
	for slot in range(_stored_back_items.size()):
		var entry: Dictionary = normalized[slot]
		_stored_back_items[slot] = entry.duplicate(true) if not entry.is_empty() else null
		_build_stored_back_visual(slot)

func _puppet_swap_to_naked() -> void:
	if not is_puppet:
		return
	if third_person_model == null or not is_instance_valid(third_person_model):
		return
	# Mark as naked corpse to prevent re-triggering
	third_person_model.name = "NakedCorpse"
	# Hide ALL MeshInstance3D in the model first
	var stack: Array = [third_person_model]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is MeshInstance3D:
			(node as MeshInstance3D).visible = false
		for c in node.get_children():
			stack.append(c)
	# Show only Desnudo_* parts (naked body)
	for dn in ["Desnudo_arms", "Desnudo_hands", "Desnudo_torso", "Desnudo_legs", "Desnudo_feet"]:
		var dmi: MeshInstance3D = _find_mesh_in_third_person(dn)
		if dmi != null:
			dmi.visible = true
	# Show Body_torso (includes neck)
	var bt: MeshInstance3D = _find_mesh_in_third_person("Body_torso")
	if bt != null:
		bt.visible = true
	# Show head
	if _head_mesh != null:
		_head_mesh.visible = true
	# Hair belongs to the naked body too — the hide-all above switched it off.
	# Strands never touched by headwear go back visible; strands hidden by a
	# balaclava keep their meta and are resolved by restore_hair below.
	for hm in third_person_model.find_children("Hair", "MeshInstance3D", true, false):
		if not hm.has_meta("headwear_original_visible"):
			hm.visible = true
	# Remove any worn visual garments
	preload("res://scripts/HeadwearFit.gd").restore_hair(third_person_model)
	for child in third_person_model.get_children():
		if child.name.begins_with("Worn_"):
			child.free()
	# Clear equipped slots
	_equipped_slots.clear()
	MilitaryBoots.fit(third_person_model)
	_puppet_clothing = ""

func _update_puppet_held_item(item_name: String) -> void:
	if _ground_gesture != null:
		_ground_gesture.apply_equipment()
		return
	if third_person_hand_item_root == null:
		return
	if CombatProf.enabled:
		var _hpt := Time.get_ticks_usec()
		_update_puppet_held_item_impl(item_name)
		CombatProf.mark("pc.puppet_held_update", _hpt)
		CombatProf.event("puppet.held_rebuild")
		return
	_update_puppet_held_item_impl(item_name)

func _update_puppet_held_item_impl(item_name: String) -> void:
	_generic_hand_grip = false
	_food_grip = null
	_has_fishing_rod = item_name == "Caña de pescar"
	_torch_in_hands = item_name == "Antorcha"
	# Always clean up rifle bone attachment when switching items
	_clear_rifle_attachment()
	# The torch lives in the torch hand socket, not the item root — clear it
	# when the remote player swaps to anything else.
	if item_name != "Antorcha":
		if _torch_hand_root != null and is_instance_valid(_torch_hand_root) and _torch_hand_root.get_child_count() > 0:
			_clear_torch_attachment()
		if torch_light != null:
			torch_light.visible = false
	# Clear current held item
	for child in third_person_hand_item_root.get_children():
		third_person_hand_item_root.remove_child(child)
		child.free()
	if item_name.is_empty():
		return
	# The network carries the item name. Use the same palm fitting as the
	# local player after constructing its visual; this creates no inventory.
	var visual_type := "resource"
	if Item.is_food_visual_name(item_name):
		_build_held_food(item_name)
		_fit_held_prop_to_palm({"item_name": item_name, "item_type": "food"})
		return
	if item_name in ["Mochila militar", "Mochila", "Mochila pequena"]:
		_build_held_backpack(item_name)
		_fit_held_prop_to_palm({"item_name": item_name, "item_type": "backpack"})
		return
	if CLOTHING_SLOTS.has(item_name):
		_build_held_clothing(item_name)
		_fit_held_prop_to_palm({"item_name": item_name, "item_type": "clothing"})
		return
	if item_name.begins_with("Piel de "):
		_build_third_person_resource(item_name)
		_fit_held_prop_to_palm({"item_name": item_name, "item_type": "resource"})
		return
	# Build visual based on item name
	match item_name:
		"Antorcha":
			# The torch hangs from the torch hand socket; puppet_set_torch
			# toggles its light according to the remote player's state.
			_build_third_person_torch()
			return
		"Cuchillo":
			visual_type = "weapon"
			_build_third_person_knife()
		"Rifle francotirador", M4_NAME, Shotgun.NAME:
			visual_type = "weapon_rifle"
			_build_third_person_rifle(item_name)
		"Hacha":
			visual_type = "tool_axe"
			_build_third_person_axe()
		"Pala":
			visual_type = "tool"
			_build_third_person_tool(REAL_SHOVEL_MODEL, "PuppetShovel", Color(0.6, 0.4, 0.2), 1.15)
		"Azada":
			visual_type = "tool_hoe"
			_build_third_person_tool(REAL_HOE_MODEL, "PuppetHoe", Color(0.5, 0.35, 0.18), 1.5)
		"Martillo":
			visual_type = "tool_hammer"
			_build_third_person_tool(REAL_HAMMER_MODEL, "PuppetHammer", Color(0.5, 0.5, 0.5))
		"Pico":
			visual_type = "tool_pickaxe"
			_build_third_person_tool(REAL_PICKAXE_MODEL, "PuppetPickaxe", Color(0.4, 0.4, 0.4), 0.9)
		"Linterna":
			visual_type = "tool"
			_build_third_person_flashlight()
		"Caña de pescar":
			visual_type = "tool_fishing"
			_build_third_person_fishing_rod()
		"Palo afilado", "Lanza", "Lanza de hueso":
			visual_type = "tool_spear"
			_build_third_person_primitive(item_name)
		"Arco de madera", "Arco reforzado", "Flecha de madera", "Flecha de piedra", "Flecha de hueso", "Flecha improvisada", "Boleadoras", "Cuerda", "Hueso", "Tendón", "Pluma", "Piedra afilada", "Cuchillo de piedra", "Cuchillo de hueso":
			if item_name.begins_with("Arco"):
				visual_type = "weapon_bow"
			elif item_name == "Boleadoras":
				visual_type = "weapon_bolas"
			elif item_name.begins_with("Cuchillo"):
				visual_type = "weapon"
			_build_third_person_primitive(item_name)
		"Hacha de piedra":
			visual_type = "tool_axe"
			_build_third_person_axe()
		"Cerillas":
			visual_type = "tool_matches"
			_add_held_box(third_person_hand_item_root, "HeldMatches", Vector3(0.12, 0.05, 0.075), Vector3.ZERO, Color(0.38, 0.16, 0.07), Vector3.ZERO)
		"Botella de agua":
			visual_type = "water"
			_build_third_person_plastic_bottle()
		"Botella de agua llena":
			visual_type = "water"
			_build_third_person_plastic_bottle()
		"Botella":
			visual_type = "water"
			_build_third_person_bottle()
		"Venda", "Vendaje":
			visual_type = "medical"
			_build_third_person_bandage(item_name)
		"Bateria":
			visual_type = "battery"
			_build_third_person_battery()
		"Madera", "Ramas", "Palo", "Tronco", "Piedra", "Semillas", "Trapos":
			_build_third_person_resource(item_name)
		"Tela de camuflaje":
			visual_type = "material"
			_build_third_person_resource(item_name)
		"Cargador de M4":
			visual_type = "ammo"
			_add_named_held_model("res://assets/models/weapons/m4_magazine.glb", "HeldRifleMagazine")
		"Cargador de fusil":
			visual_type = "ammo"
			_add_named_held_model(RIFLE_MAGAZINE_MODEL, "HeldRifleMagazine")
		FieldOptics.ITEM:
			visual_type = FieldOptics.TYPE
			_add_named_held_model(FieldOptics.MODEL, "HeldBinoculars")
		Coast.SHELLS, Coast.SAMPLE:
			_add_named_held_model(Coast.item_model(item_name), "HeldEvidence")
		_:
			_build_third_person_pack()
	_fit_held_prop_to_palm({"item_name": item_name, "item_type": visual_type})

# Only the network avatars share this budget. Do not pause their controller,
# interpolation or timers. Skip costly skinning passes instead, advancing the
# animation mixer and the skeleton modifiers together with accumulated time.
var _puppet_pose_period := 0.0
var _puppet_pose_elapsed := 0.0
var _puppet_pose_due := 0.0
var _puppet_pose_clip := &""

func _puppet_pose_interval() -> float:
	if is_dead or third_person_action_timer > 0.0 or _ground_gesture != null \
			or _cosmetic_rifle_time > 0.0 or is_instance_valid(rowing_boat) \
			or not _puppet_action_audio_kind.is_empty() or _throw_aim_hold \
			or not has_meta("peer_id") or not is_instance_valid(third_person_animation_player) \
			or not is_instance_valid(_spine_skeleton):
		return 0.0
	var viewport := get_viewport()
	var view := viewport.get_camera_3d()
	if view == null or view.projection != Camera3D.PROJECTION_PERSPECTIVE:
		return 0.0
	var center := global_position + Vector3.UP * 1.25
	var offset := center - view.global_position
	if offset.length_squared() <= 24.0 * 24.0:
		return 0.0
	# Perspective projected height accounts for zoom and resolution. A wide
	# margin keeps the full silhouette animated as it reaches a screen edge.
	var camera_space := view.get_camera_transform().inverse() * center
	var depth := -camera_space.z
	if depth < -3.0 or depth > view.far + 3.0:
		return .10
	var size := viewport.get_visible_rect().size
	if size.x <= 0.0 or size.y <= 0.0:
		return 0.0
	var span := size.y if view.keep_aspect == Camera3D.KEEP_HEIGHT else size.x
	var half_fov := tan(deg_to_rad(view.fov) * .5)
	var half_frame := (maxf(depth, 0.0) + 3.0) * half_fov
	if maxf(absf(camera_space.x) * span / size.x, absf(camera_space.y) * span / size.y) > half_frame + 3.0:
		return .10
	var pixels := 1.25 * span / maxf(.001, depth * half_fov)
	if pixels < 16.0:
		return 1.0 / 15.0
	if pixels < 40.0:
		return 1.0 / 24.0
	return 0.0

func _puppet_pose_delta(delta: float) -> float:
	var interval := _puppet_pose_interval()
	var mixer := third_person_animation_player
	if interval <= 0.0:
		if _puppet_pose_period > 0.0:
			# Restore normal processing this frame. Consume only the unapplied
			# time from earlier frames, and never charge it to a new clip.
			if is_instance_valid(mixer):
				if mixer.current_animation == _puppet_pose_clip and mixer.active and mixer.is_playing() and _puppet_pose_elapsed > 0.0:
					mixer.advance(_puppet_pose_elapsed)
				mixer.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
			if is_instance_valid(_spine_skeleton):
				_spine_skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_IDLE
			_puppet_pose_period = 0.0
			_puppet_pose_elapsed = 0.0
		return delta
	if _puppet_pose_period <= 0.0:
		if mixer.callback_mode_process != AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE \
				or _spine_skeleton.modifier_callback_mode_process != Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_IDLE:
			return delta
		mixer.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		_spine_skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	if interval != _puppet_pose_period or _puppet_pose_clip != mixer.current_animation:
		_puppet_pose_period = interval
		# Phase offset spreads adjacent peer IDs across frames, preventing a
		# burst when a whole group becomes distant at once.
		_puppet_pose_due = interval * fposmod(float(get_meta("peer_id")) * .618033989, 1.0)
		var catch_up := _puppet_pose_elapsed if _puppet_pose_clip == mixer.current_animation else 0.0
		_puppet_pose_clip = mixer.current_animation
		_puppet_pose_elapsed = 0.0
		return catch_up + delta
	_puppet_pose_elapsed += delta
	_puppet_pose_due -= delta
	if _puppet_pose_due > .00001:
		return 0.0
	_puppet_pose_due += interval
	if _puppet_pose_due < 0.0:
		_puppet_pose_due = fposmod(_puppet_pose_due, interval)
	var elapsed := _puppet_pose_elapsed
	_puppet_pose_elapsed = 0.0
	return elapsed

#region PROCESO PRINCIPAL (_process + input)
func _process(delta: float) -> void:
	_update_bleeding_visuals(delta)
	if _ground_gesture != null:
		if is_dead:
			end_ground_gesture()
		else:
			_ground_gesture.tick(delta)
	if is_puppet:
		_pain_sound_timer = maxf(0.0,_pain_sound_timer-delta)
		# One-shot action clips (fire, punch, ...) must expire on puppets too —
		# otherwise _is_firing pins want_direct_aim forever and the rifle stays
		# glued to the aim pose after a remote shot.
		if third_person_action_timer > 0.0:
			third_person_action_timer = maxf(0.0, third_person_action_timer - delta)
			if third_person_action_timer <= 0.0:
				third_person_action_animation = ""
				third_person_action_start_offset = 0.0
				_is_firing = false
				_puppet_current_anim = ""
		if not is_dead:
			_sample_wading_depth(delta)
			_update_water_sink(delta)
			var remote_moving := _puppet_motion.length_squared() > 0.000001 or _puppet_anim.to_lower().contains("walk") or _puppet_anim.to_lower().contains("run")
			var transition := _tick_cosmetic_rifle_motion(remote_moving, delta)
			if not transition.is_empty() and third_person_animation_player != null:
				if third_person_animation_player.current_animation != transition:
					third_person_animation_player.play(transition, 0.06)
			if third_person_action_timer <= 0.0 and third_person_animation_player != null and not third_person_animation_player.current_animation.is_empty():
				var cur_p_anim := third_person_animation_player.current_animation
				_loop_third_person_animation(cur_p_anim)
				var p_anim_l := _puppet_anim.to_lower()
				var is_p_run := cur_p_anim == third_person_run_animation or cur_p_anim == _rifle_run_animation or p_anim_l.find("run") >= 0
				var is_p_walk := not is_p_run and (cur_p_anim == third_person_walk_animation or cur_p_anim == _rifle_walk_animation or p_anim_l.find("walk") >= 0 or cur_p_anim.contains("/walk_") or cur_p_anim.contains("/crouch_walk_"))
				# La zancada agachada (bots acechando, jugador en cuclillas) se
				# deslizaba: el clip va a speed_scale fijo 0.65 pero la velocidad
				# real del puppet varía 2.0-3.4 m/s. Se escala por el
				# desplazamiento medido — 2.0 m/s reproduce el 0.65 de antes.
				var is_p_sneak_move := (is_crouching or p_anim_l.find("sneak") >= 0) and (is_p_walk or p_anim_l.find("sneak") >= 0)
				if cur_p_anim == third_person_eat_animation:
					third_person_animation_player.speed_scale = EAT_GESTURE_SPEED
				elif _is_cosmetic_rifle_clip(cur_p_anim):
					third_person_animation_player.speed_scale = _cosmetic_rifle_speed(cur_p_anim)
				elif is_p_sneak_move:
					var sneak_spd := float(get_meta("puppet_move_speed", 0.0))
					third_person_animation_player.speed_scale = clampf(sneak_spd / 3.1, 0.4, 1.7) if sneak_spd > 0.4 else 0.65
				elif cur_p_anim == third_person_ladder_animation:
					third_person_animation_player.speed_scale = 1.15
				elif _is_rifle_reload_clip(cur_p_anim):
					third_person_animation_player.speed_scale = _rifle_reload_speed(cur_p_anim)
				elif cur_p_anim == _motion("throw_object"):
					var hold_throw := _puppet_anim == "throw_aim" and third_person_animation_player.current_animation_position >= THROW_ANIM_FREEZE_TIME
					if hold_throw:
						third_person_animation_player.seek(THROW_ANIM_FREEZE_TIME, true)
					third_person_animation_player.speed_scale = 0.0 if hold_throw else 1.0
				else:
					third_person_animation_player.speed_scale = 0.65 if is_crouching else (1.24 if is_p_run else (1.08 if is_p_walk else 1.0))
		var pose_delta := _puppet_pose_delta(delta)
		if pose_delta <= 0.0:
			return
		if not is_dead:
			_update_puppet_ground_alignment(pose_delta)
			_update_rifle_visuals(pose_delta)
		_update_hand_socket()
		_update_torch_hand_socket()
		_update_drink_hand_socket()
		_update_backpack_socket()
		_update_head_worn_items()
		_update_flashlight(pose_delta)
		if _puppet_pose_period > 0.0:
			if third_person_animation_player.active and third_person_animation_player.is_playing():
				third_person_animation_player.advance(pose_delta)
			_spine_skeleton.advance(pose_delta)
		if _has_fishing_rod or _active_rod_visual_root != null:
			_update_puppet_rod_visual()
		if is_dead:
			_sync_puppet_action_audio("dead")
			_update_death_pose(delta)
			if _puppet_naked_pending:
				_puppet_naked_timer += delta
				if _puppet_naked_timer >= 2.0:
					_puppet_naked_pending = false
					_puppet_swap_to_naked()
		return
	if stats != null and stats.sick != _was_sick:
		_was_sick = stats.sick
		if _was_sick:
			_play_unwell_sound()
			_sync_condition_audio("sick")
	if stats != null:
		var critical: bool = stats.health > 0.0 and stats.health <= 20.0
		if critical:
			_critical_sound_timer = maxf(0.0, _critical_sound_timer - delta)
			if not _was_critical or _critical_sound_timer <= 0.0:
				_was_critical = true
				_critical_sound_timer = 14.0
				_play_unwell_sound()
				_sync_condition_audio("critical")
		else:
			_was_critical = false
			_critical_sound_timer = 0.0
	# Detectar hold de F y G por polling (mas fiable que eventos)
	var free_hands := _optics == null and not _building_busy()
	var f_held := free_hands and Input.is_key_pressed(KEY_F) and (not is_instance_valid(rowing_boat) \
		or (_boat_standing and not (rowing_boat.has_method("deck_command") and Input.is_key_pressed(KEY_SHIFT))))
	# G operates the cruiser's anchor even while walking; it must not also
	# discard/throw the item in the skipper's hand.
	var g_held := free_hands and Input.is_key_pressed(KEY_G) and (not is_instance_valid(rowing_boat) \
		or (_boat_standing and not rowing_boat.has_method("deck_command")))
	# F: press ya llama _interact() en _input; aqui solo track hold para guardar
	if f_held and not _f_holding:
		_f_holding = true
		_f_hold_time = 0.0
		_f_hold_triggered = false
	elif not f_held and _f_holding:
		_f_holding = false
	_update_drop_key(g_held, delta)
	if _f_holding:
		_f_hold_time += delta
		if _f_hold_time >= HOLD_THRESHOLD and not _f_hold_triggered:
			_f_hold_triggered = true
			# Solo guardar si no hay target de interaccion (evita double-act)
			if get_held_item() != null and _get_interaction_target() == null:
				_store_held_item()
	if _throw_charging:
		_throw_charge_time = min(_throw_charge_time + delta, THROW_MAX_CHARGE_TIME)
		var pct := int((_throw_charge_time / THROW_MAX_CHARGE_TIME) * 100.0)
		notice.emit(GameLang.t("Cargando lanzamiento... %d%%", "Charging throw... %d%%") % pct)
		var ch_it = get_held_item()
		var ch_spear := ch_it != null and str(ch_it.item_name) in ["Lanza", "Lanza de hueso", "Palo afilado"] and not _bow_aim_idle_animation.is_empty()
		if not ch_spear:
			# Mantener el timer de la animación vivo mientras se carga
			third_person_action_timer = 0.8
			# Congelar la animación a los 0.4s mientras se sigue cargando
			if _throw_charge_time >= THROW_ANIM_FREEZE_TIME and not _throw_anim_frozen:
				_throw_anim_frozen = true
				if third_person_animation_player != null:
					third_person_animation_player.speed_scale = 0.0
	# Wind-up congelado al apuntar con arrojadizas (mismo gesto que G).
	if _throw_aim_hold:
		if _is_aiming and not is_dead and _has_throwable_weapon_equipped():
			var h_it = get_held_item()
			var is_spear_pose := h_it != null and str(h_it.item_name) in ["Lanza", "Lanza de hueso", "Palo afilado"] and not _bow_aim_idle_animation.is_empty()
			if not is_spear_pose:
				third_person_action_timer = 0.8
				if not _throw_aim_frozen and third_person_animation_player != null and third_person_animation_player.current_animation == _throw_animation_name() and third_person_animation_player.current_animation_position >= THROW_ANIM_FREEZE_TIME:
					_throw_aim_frozen = true
					third_person_animation_player.speed_scale = 0.0
		else:
			_throw_aim_hold = false
			_throw_aim_frozen = false
			if not _throw_charging and third_person_animation_player != null:
				third_person_animation_player.speed_scale = 1.0
	_tick_primitive_releases(delta)
	# Tick spoilage for perishable food in inventory
	if inventory != null and not is_dead:
		var _any_spoiled := false
		for item in inventory.items:
			if item.is_perishable():
				var _prev_state: int = item.spoil_state()
				item.tick_spoilage(delta)
				if item.spoil_state() != _prev_state:
					_any_spoiled = true
		if _any_spoiled:
			inventory.changed.emit()
	# Recoil recovery: exponential decay back to neutral
	if _recoil_pitch != 0.0 or _recoil_yaw != 0.0:
		var decay := 1.0 - exp(-_recoil_recover_speed * delta)
		_recoil_pitch = lerp(_recoil_pitch, 0.0, decay)
		_recoil_yaw = lerp(_recoil_yaw, 0.0, decay * 0.6)
	# Wind simulation: smoothly varying wind strength and direction
	_wind_timer += delta
	if _wind_timer > 3.0:
		_wind_timer = 0.0
		_wind_target_strength = randf_range(0.5, 3.5)
		_wind_dir = Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0)).normalized()
	_wind_strength = lerp(_wind_strength, _wind_target_strength, delta * 0.5)
	# Breath sway when aiming: compute oscillation offsets
	_breath_timer += delta
	_breath_pitch_offset = 0.0
	_breath_yaw_offset = 0.0
	_update_breath_hold(delta, Input.is_key_pressed(KEY_SHIFT))
	if _is_aiming and not is_moving:
		# Fatigue increases breath amplitude: less energy = more sway
		var fatigue_mult := 1.0
		if stats != null:
			fatigue_mult = 1.0 + (1.0 - clamp(stats.energy / 100.0, 0.0, 1.0)) * 1.5
		var is_m4_aim := _held_is_m4()
		var mag_scale := 1.0
		if not is_m4_aim:
			var mags := _rifle_scope_mags()
			var mag: float = float(mags[clampi(_scope_zoom_index, 0, mags.size() - 1)]) if not mags.is_empty() else 4.0
			mag_scale = sqrt(4.0 / maxf(mag, 1.0))
		var breath_amp_pitch := (0.65 if is_m4_aim else 0.35 * mag_scale) * fatigue_mult
		var breath_amp_yaw := (0.48 if is_m4_aim else 0.25 * mag_scale) * fatigue_mult
		if _breath_hold_active:
			breath_amp_pitch = 0.0
			breath_amp_yaw = 0.0
		var stance_mult := 0.12 if is_prone else (0.28 if (is_crouching or is_sitting) else 1.0)
		_breath_pitch_offset = deg_to_rad(breath_amp_pitch * sin(_breath_timer * 1.2)) * stance_mult
		_breath_yaw_offset = deg_to_rad(breath_amp_yaw * sin(_breath_timer * 0.8)) * stance_mult
	_crosshair_check_timer += delta
	if _crosshair_check_timer >= 0.5:
		_crosshair_check_timer = 0.0
		var main := get_tree().current_scene
		if main != null and main.get("hud") != null:
			_update_crosshair(_has_rifle_equipped())
	_update_crosshair_spread(delta)
	_update_rifle_visuals(delta)
	# Camera overrides for debug views only
	if camera != null and _flight_view == null and (_frontal_camera or _side_camera or _left_camera or _rear_camera or _top_camera or _aerial_camera):
		var char_forward := -global_basis.z.normalized()
		var char_right := global_basis.x.normalized()
		var char_up := global_basis.y.normalized()
		if _frontal_camera:
			camera.global_position = global_position + char_forward * 3.5 + char_up * 1.5
			camera.look_at(global_position + char_up * 1.2, char_up)
			camera.fov = 55.0
		elif _side_camera:
			camera.global_position = global_position + char_right * 3.5 + char_up * 1.5
			camera.look_at(global_position + char_up * 1.2, char_up)
			camera.fov = 55.0
		elif _left_camera:
			camera.global_position = global_position - char_right * 3.5 + char_up * 1.5
			camera.look_at(global_position + char_up * 1.2, char_up)
			camera.fov = 55.0
		elif _rear_camera:
			camera.global_position = global_position - char_forward * 3.5 + char_up * 1.5
			camera.look_at(global_position + char_up * 1.2, char_up)
			camera.fov = 55.0
		elif _top_camera:
			camera.global_position = global_position + char_up * 5.0
			camera.look_at(global_position, char_forward)
			camera.fov = 55.0
		elif _aerial_camera:
			# Pan with WASD / arrows
			var pan_x := 0.0
			var pan_z := 0.0
			if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
				pan_x += 1.0
			if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
				pan_x -= 1.0
			if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
				pan_z += 1.0
			if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
				pan_z -= 1.0
			var pan_vec := Vector3(pan_x, 0.0, pan_z)
			if pan_vec.length() > 0.0:
				pan_vec = pan_vec.normalized()
				_aerial_pos += pan_vec * _AERIAL_PAN_SPEED * delta * (_aerial_height / 600.0)
			camera.global_position = Vector3(_aerial_pos.x, _aerial_height, _aerial_pos.z)
			camera.look_at(Vector3(_aerial_pos.x, 0.0, _aerial_pos.z), Vector3(0.0, 0.0, -1.0))
			camera.fov = 90.0
			camera.far = 2000.0
	else:
		_sync_camera_lens()
	_tick_beard_growth(delta)

var _beard_check_accum: float = 0.0

func _tick_beard_growth(delta: float) -> void:
	if is_puppet or stats == null or third_person_model == null:
		return
	_beard_check_accum += delta
	if _beard_check_accum < 2.0:
		return
	_beard_check_accum = 0.0
	var surv_sec := maxf(0.0, stats.survival_seconds - _shaved_at_seconds)
	var wanted_stage := CharacterGrooming.beard_stage(surv_sec)
	if wanted_stage != _beard_stage:
		var grew := wanted_stage > _beard_stage
		_beard_stage = wanted_stage
		CharacterGrooming.apply(third_person_model, _char_hair_style, _char_hair_color, _beard_stage)
		if _equipped_slots.get("face", "") in ["Pasamontañas", "Pasamontañas navideño"]:
			var beard_mi := third_person_model.find_child("GrowingBeard", true, false) as MeshInstance3D
			if beard_mi != null:
				beard_mi.set_meta("headwear_original_visible", _beard_stage > 0)
				beard_mi.visible = false
		if grew and wanted_stage > 0 and wanted_stage < CharacterGrooming.BEARD_LABELS.size():
			notice.emit(GameLang.t("Te ha crecido la barba (%s).", "Your beard has grown (%s).") % CharacterGrooming.BEARD_LABELS[wanted_stage])
		var scene := get_tree().current_scene if is_inside_tree() else null
		if scene != null and scene.has_method("_send_character_appearance"):
			scene._send_character_appearance()

func _sync_camera_lens() -> void:
	if camera == null:
		return
	var want_far := RIFLE_RANGE + 50.0 if _is_aiming else 500.0
	if global_position.x < -355.0:
		var reach := 3600.0 if _flight_view != null else 2050.0
		want_far = maxf(want_far,lerpf(500,reach,smoothstep(355,980,-global_position.x)))
	if global_position.x > 450.0:
		want_far = maxf(want_far, preload("res://scripts/CoastLighthouse.gd").VIEW_DISTANCE)
	if camera.far != want_far:
		camera.far = want_far
	if not _is_aiming and _flight_view == null and camera.fov != _camera_fov:
		camera.fov = _camera_fov

#endregion


#region INICIALIZACIÓN (_ready, _create_body, etc.)
func _ready() -> void:
	if is_puppet:
		return
	stats = SurvivalStatsScript.new()
	stats.name = "SurvivalStats"
	add_child(stats)

	inventory = InventoryScript.new()
	inventory.name = "Inventory"
	add_child(inventory)
	inventory.item_used.connect(func(message: String) -> void: notice.emit(message))
	inventory.changed.connect(_on_inventory_changed)
	inventory.max_slots = 10
	inventory.max_weight = 18.0

	equipment = PlayerEquipmentScript.new()
	equipment.name = "PlayerEquipment"
	add_child(equipment)

	hands = PlayerHandsScript.new()
	hands.name = "PlayerHands"
	add_child(hands)

	_add_starting_items()
	_create_body()
	_sync_held_item()
	_apply_view_mode()
	call_deferred("_capture_mouse")
	_initializing = false
	_recalculate_carry_capacity()

func _boat_sleep_key_pressed() -> void:
	if is_sleeping:
		stop_sleep()
		notice.emit(GameLang.t("Has despertado.", "You woke up."))
	elif is_instance_valid(rowing_boat) and rowing_boat.has_method("sleep_on_deck"):
		rowing_boat.deck_command("deck_sleep")
	elif is_instance_valid(rowing_boat) and rowing_boat.has_method("sleep_in_cabin"):
		rowing_boat.deck_command("cabin")
	else:
		start_sleep()
		notice.emit(GameLang.t("Durmiendo... pulsa D para despertar.", "Sleeping... press D to wake up."))


func _flight_input(event: InputEvent) -> bool:
	if _flight_view == null:
		return false
	if rowing_boat.has_method("weapon_input") and rowing_boat.weapon_input(self,event):
		return true
	if event is InputEventKey:
		var code: int = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
		if code == KEY_L and (rowing_boat.road_vehicle or rowing_boat.has_searchlight()):
			if event.pressed and not event.echo and rowing_boat.passenger == self:
				if rowing_boat.has_searchlight() and (not rowing_boat.road_vehicle or event.shift_pressed):
					rowing_boat.request_service("beam_off" if rowing_boat.searchlight else "beam_on")
				else:
					rowing_boat.request_service("lights_off" if rowing_boat.headlights else "lights_on")
			return true
		if rowing_boat.road_vehicle and code in [KEY_M,KEY_Q,KEY_E] and not event.shift_pressed:
			if event.pressed and not event.echo and rowing_boat.passenger == self:
				rowing_boat.request_shift(0 if code == KEY_M else (-1 if code == KEY_Q else 1))
			return true
		if code == KEY_G and rowing_boat.armed and rowing_boat.has_method("request_station"):
			if event.pressed and not event.echo:
				rowing_boat.request_station()
			return true
		if rowing_boat.vehicle_kind=="van" and code in [KEY_G,KEY_C,KEY_B]:
			if event.pressed and not event.echo:
				var id: int = rowing_boat.local_peer()
				var rear: bool = rowing_boat.in_camper(id)
				if code==KEY_G:
					rowing_boat.request_service("front" if rear else "rear")
				elif code==KEY_B and (rear or rowing_boat.passenger==self):
					rowing_boat.request_service("wake" if rowing_boat.is_sleeping_aboard(id) else "sleep")
				elif code==KEY_C and rear:
					rowing_boat.use_galley(id)
				elif code==KEY_C and rowing_boat.passenger==self:
					rowing_boat.request_service("fold" if rowing_boat.camper else "convert")
			return true
		if code == KEY_R:
			if event.pressed and not event.echo and rowing_boat.passenger==self:
				rowing_boat.request_service("fuel")
			return true
		var number := code - KEY_KP_0 if code >= KEY_KP_0 and code <= KEY_KP_6 else code - KEY_0
		if number < 0 or number > FlightView.EXTERIOR:
			return false
		if event.pressed and not event.echo:
			if number == 0:
				_boat_prompt_timer = FlightView.HELP_SECONDS
			else:
				_flight_view.select(camera, number)
		return true
	if _flight_view.mode != FlightView.EXTERIOR:
		if event is InputEventMouseMotion:
			_flight_view.move_look(event.relative * mouse_sensitivity)
			return true
		if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			return true
	return false

func _input(event: InputEvent) -> void:
	if has_meta("construction_modal") or (_building_busy() and not event is InputEventMouseMotion):
		return
	if get_parent().has_node("ShelterPlacement") and not event is InputEventMouseMotion:
		return
	if is_puppet or is_dead:
		return
	# Child input runs before Main. Do not fire, wake up or release the
	# desktop mouse on a key/click meant for the logout countdown.
	if (event is InputEventKey or event is InputEventMouseButton) and event.is_pressed() \
			and (event.is_action_pressed("leave_game", false, true) or get_parent().get("_quit_active")):
		return
	if _optics != null:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or event.is_action_pressed("toggle_inventory") \
				or (event is InputEventKey and event.pressed and event.keycode in [KEY_K,KEY_T,KEY_ENTER,KEY_KP_ENTER,KEY_O,KEY_P]):
			_optics.close()
			return # The HUD and Main still need the menu key.
		_optics.handle(event)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and is_instance_valid(rowing_boat) and rowing_boat.has_method("sailing_status"):
		# Let the GUI and Main handle the panel key without interrupting a meal, cast or nap.
		var code: int = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
		if code in [KEY_0, KEY_KP_0]:
			return
		if rowing_boat.has_method("deck_command"):
			# A modifier by itself must not cancel a sip or wake a sleeper.
			if code in [KEY_SHIFT, KEY_Z]:
				return
			if code == KEY_L and (event.shift_pressed or (rowing_boat.has_method("on_bridge") \
					and rowing_boat.on_bridge(rowing_boat.local_peer()))):
				if event.pressed and not event.echo and not is_sleeping and not _is_chat_open() \
						and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
					if event.shift_pressed:
						rowing_boat.deck_command("lights_off" if rowing_boat.cabin_lights else "lights_on")
					else:
						rowing_boat.deck_command("bridge_off" if rowing_boat.bridge_lights else "bridge_on")
					get_viewport().set_input_as_handled()
				return
	if is_sleeping and is_instance_valid(rowing_boat) and _flight_view!=null and rowing_boat.vehicle_kind=="van" \
			and event.is_action_pressed("interact") and not _is_chat_open() and Input.mouse_mode==Input.MOUSE_MODE_CAPTURED:
		rowing_boat.request_exit()
		get_viewport().set_input_as_handled()
		return
	# Let the manual check the current action before any-key cancellation
	# wakes a sleeper or interrupts a meal. Aboard, Q belongs to the vehicle.
	if event is InputEventKey and not is_instance_valid(rowing_boat) and event.is_action_pressed("toggle_construction",false,true):
		return
	var _pressed_key_or_button: bool = (event is InputEventKey and event.pressed and not event.echo) \
		or (event is InputEventMouseButton and event.pressed and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED)
	if _pressed_key_or_button and not _is_chat_open() and is_performing_interruptible_action() and Engine.get_process_frames() != _action_started_frame:
		# Repeating M during a bite must not cancel it or eat a second item.
		if event is InputEventKey and event.keycode == KEY_M and ((_consumption_pending and not _consumption_is_drink) \
				or (_interact_busy and _eat_shortcut_serial == _action_serial)):
			return
		var was_fishing_or_sleeping := _is_fishing or _is_fishing_idle or is_sleeping or (not third_person_action_animation.is_empty() and third_person_action_animation == _rod_cast_animation)
		cancel_active_action(true)
		# Do not dispatch the same click again to the prompt we just cancelled.
		if was_fishing_or_sleeping or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT):
			return
		if event is InputEventKey and event.keycode in [KEY_F, KEY_C, KEY_M, KEY_D, KEY_E, KEY_ESCAPE, KEY_B, KEY_N, KEY_R]:
			return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if is_instance_valid(rowing_boat) and _flight_view != null and not _is_chat_open() and _flight_input(event):
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(rowing_boat) and rowing_boat.has_method("flight_controls") and event is InputEventKey:
		# E and D steer the aircraft, never stand up or sleep in mid-air.
		if event.is_action_pressed("interact") and not event.echo:
			rowing_boat.request_exit()
			get_viewport().set_input_as_handled()
		return
	if not is_instance_valid(rowing_boat) and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_J:
		if _overboard_velocity.is_finite():
			return
		var fleet = get_parent().get("east_boats")
		if fleet is Dictionary:
			for id in ["eastlarge", "eastfish"]:
				var ship = fleet.get(id)
				if is_instance_valid(ship) and ship.can_board_from(global_position):
					ship.interact(self)
					get_viewport().set_input_as_handled()
					return
	if is_instance_valid(rowing_boat):
		var free_view := rowing_boat.has_method("deck_camera_position")
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_J and event.shift_pressed:
			var ship = rowing_boat if rowing_boat.has_method("transfer_tender") else rowing_boat.nearby_ship()
			if is_instance_valid(ship):
				ship.deck_command("tender")
				get_viewport().set_input_as_handled()
				return
		if event is InputEventKey and event.pressed and not event.echo and rowing_boat.has_method("deck_command"):
			var command := ""
			match event.keycode:
				KEY_SPACE:
					if _boat_standing and not (is_sitting or is_prone or is_sleeping or _is_fishing or _is_aiming) \
							and not _is_chat_open() and stats.energy >= min_jump_stamina:
						rowing_boat.deck_command("overboard")
					return
				KEY_G: command = "anchor_up" if rowing_boat.anchored else "anchor_down"
				KEY_Y:
					if rowing_boat.has_method("tow_boat"):
						command = "tow_release" if not rowing_boat.towed_boat_id.is_empty() else "tow_attach"
				KEY_B: command = "wake" if rowing_boat.is_sleeping_aboard(rowing_boat.local_peer()) else "cabin"
				KEY_C:
					var pair := _deck_instrument()
					if pair != null:
						pair.collect(self, event.shift_pressed)
						get_viewport().set_input_as_handled()
						return
					if rowing_boat.has_method("use_galley"):
						command = "galley"
				KEY_F:
					if event.shift_pressed and "sails_lowered" in rowing_boat:
						command = "troll"
				KEY_R:
					if event.shift_pressed and "sails_lowered" in rowing_boat:
						command = "sails_raise" if rowing_boat.sails_lowered else "sails_lower"
			if not command.is_empty():
				rowing_boat.deck_command(command)
				get_viewport().set_input_as_handled()
				return
		var zoom: bool = event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]
		var change_view: bool = event is InputEventMouseMotion or (event is InputEventMouseButton and event.pressed \
			and (zoom or event.button_index == MOUSE_BUTTON_MIDDLE))
		if free_view and change_view and not _is_aiming and rowing_boat.has_method("release_station_view"):
			if rowing_boat.has_method("viewing_instruments") and rowing_boat.viewing_instruments():
				return
			rowing_boat.release_station_view()
		if event is InputEventMouseMotion:
			_rowing_view_yaw -= event.relative.x * mouse_sensitivity
			if _is_aiming and _boat_standing:
				_pitch = clampf(_pitch - event.relative.y * mouse_sensitivity, deg_to_rad(-78.0), deg_to_rad(78.0))
			elif free_view:
				_pitch = clampf(_pitch - event.relative.y * mouse_sensitivity, deg_to_rad(-89), deg_to_rad(89))
			else:
				_rowing_view_height = clampf(_rowing_view_height + event.relative.y * 0.015, 1.5, 15.0 if rowing_boat.has_method("flight_controls") else 6.0)
			return
		if event is InputEventMouseButton:
			if event.pressed:
				if free_view and not _is_aiming and event.button_index == MOUSE_BUTTON_MIDDLE:
					_deck_first_person = not _deck_first_person
					return
				if free_view and not _is_aiming and zoom:
					var step := -.8 if event.button_index == MOUSE_BUTTON_WHEEL_UP else .8
					_deck_first_person = false
					if _boat_standing:
						_deck_view_dist = clampf(_deck_view_dist + step, .8, 12.0)
					else:
						_rowing_view_dist = clampf(_rowing_view_dist + step, .8, 22.0)
					return
				if event.button_index == MOUSE_BUTTON_WHEEL_UP:
					if _is_aiming and _has_rifle_equipped():
						_on_game_mouse_button_pressed(event)
					else:
						var closest := 3.0
						if rowing_boat.has_method("flight_controls"):
							closest = 5.0 if rowing_boat.road_vehicle else 9.5
							if rowing_boat.vehicle_kind == "apache":
								closest = 15.5
						_rowing_view_dist = maxf(_rowing_view_dist - 0.8, closest)
					return
				elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
					if _is_aiming and _has_rifle_equipped():
						_on_game_mouse_button_pressed(event)
					else:
						_rowing_view_dist = minf(_rowing_view_dist + 0.8, 22.0 if _is_sailing() else 14.0)
					return
				elif event.button_index == MOUSE_BUTTON_LEFT and _boat_standing and _has_fishing_rod_in_hand() and not _is_fishing:
					_start_fishing_near_water()
					return
			if not _boat_standing:
				return
		elif event.is_action_pressed("interact") and not event.is_echo():
			var instrument := _deck_instrument()
			if instrument != null:
				instrument.interact(self)
				get_viewport().set_input_as_handled()
				return
			if rowing_boat.has_method("can_sleep") and rowing_boat.can_sleep(rowing_boat.local_peer()):
				rowing_boat.deck_command("cabin")
				get_viewport().set_input_as_handled()
				return
			# Con la caña en la mano, F lanza el hilo como en la orilla; para
			# salir hay que sentarse primero (E) o guardar la caña.
			if _boat_standing and _has_fishing_rod_in_hand():
				if not _is_fishing:
					_start_fishing_near_water()
			elif _boat_standing and rowing_boat.has_method("use_rod_rack") and rowing_boat.use_rod_rack():
				get_viewport().set_input_as_handled()
			else:
				rowing_boat.request_exit()
			return
		elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_E:
			if _boat_standing and (is_sitting or is_prone):
				is_sitting = false
				is_prone = false
			else:
				rowing_boat.request_toggle_stand()
			return
		elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_J:
			if not use_back_item():
				notice.emit(GameLang.t("No tienes objetos en los hombros.", "You have no items on your shoulders."))
			return
		elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R and _is_sailing() and not _has_rifle_equipped():
			if not rowing_boat.has_method("helm_chase_camera"):
				rowing_boat.request_toggle_autotrim()
			return
		elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_D:
			_boat_sleep_key_pressed()
			return
		if free_view and event is InputEventKey and event.keycode >= KEY_1 and event.keycode <= KEY_6:
			_deck_first_person = false
		elif not _boat_standing:
			return
		# De pie en la barca el resto de entradas corren como si estuviera en tierra.
	if event is InputEventMouseButton and event.pressed:
		_on_game_mouse_button_pressed(event)
	elif event is InputEventMouseButton and not event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_fire_button_held = false
		elif event.button_index == MOUSE_BUTTON_RIGHT and _is_aiming:
			_toggle_aim()
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not _aerial_camera:
		if is_sleeping_on_bed and _bed_yaw_locked:
			return
		rotate_y(-event.relative.x * mouse_sensitivity)
		_turn_input = clamp(event.relative.x, -80.0, 80.0)
		_pitch = clamp(_pitch - event.relative.y * mouse_sensitivity, deg_to_rad(-78.0), deg_to_rad(78.0))
		if camera != null:
			camera.rotation.x = _pitch + _recoil_pitch + _breath_pitch_offset
			if _is_aiming:
				camera.rotation.y = _recoil_yaw + _breath_yaw_offset * 0.5
	if event.is_action_pressed("interact") and not event.echo:
		_interact()
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_C:
		var target = _get_interaction_target()
		if event.shift_pressed and target is WorldAction and target.can_take_in_hand():
			target.collect(self, true)
			get_viewport().set_input_as_handled()
		elif not event.shift_pressed and target != null and target.get("action_type") == "work_stove":
			target.interact(self)
		elif target != null and target.has_method("interact") and "is_open" in target and target.is_open:
			target.interact(self)
		else:
			_collect()
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_E and not _is_chat_open():
		var parked := _nearby_rowboat()
		if parked != null and parked.has_method("can_drape_net") and parked.can_drape_net(self):
			get_parent().toggle_vehicle_camo(parked)
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("flashlight") and not _is_chat_open():
		_toggle_flashlight()
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_I:
		var scene := get_tree().current_scene
		if scene != null and scene.has_method("_close_loot_ui") and scene._loot_panel != null:
			scene._close_loot_ui()
		return
	if event.is_action_pressed("toggle_inventory"):
		notice.emit(GameLang.t("Inventario alternado.", "Inventory toggled."))
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		if is_on_floor() and not is_in_water and not is_jumping and stats.energy >= min_jump_stamina:
			var base_jump := sprint_jump_force if is_sprinting else jump_force
			var carry := _get_carry_weight_ratio()
			_start_jump(base_jump * (1.0 - carry * 0.6))
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_1:
			_frontal_camera = not _frontal_camera
			_side_camera = false
			_left_camera = false
			_rear_camera = false
			_top_camera = false
			_aerial_camera = false
			return
		if event.keycode == KEY_2:
			_side_camera = not _side_camera
			_frontal_camera = false
			_left_camera = false
			_rear_camera = false
			_top_camera = false
			_aerial_camera = false
			return
		if event.keycode == KEY_3:
			_left_camera = not _left_camera
			_frontal_camera = false
			_side_camera = false
			_rear_camera = false
			_top_camera = false
			_aerial_camera = false
			return
		if event.keycode == KEY_4:
			_rear_camera = not _rear_camera
			_frontal_camera = false
			_side_camera = false
			_left_camera = false
			_top_camera = false
			_aerial_camera = false
			return
		if event.keycode == KEY_5:
			_top_camera = not _top_camera
			_frontal_camera = false
			_side_camera = false
			_left_camera = false
			_rear_camera = false
			_aerial_camera = false
			return
		if event.keycode == KEY_6:
			_frontal_camera = false
			_side_camera = false
			_left_camera = false
			_rear_camera = false
			_top_camera = false
			_aerial_camera = false
			return
		if event.keycode == KEY_9:
			_aerial_camera = not _aerial_camera
			_frontal_camera = false
			_side_camera = false
			_left_camera = false
			_rear_camera = false
			_top_camera = false
			if _aerial_camera:
				_aerial_pos = Vector3(global_position.x, 0.0, global_position.z)
				_aerial_height = 600.0
			return
		var inventory_index := _inventory_index_for_key(event.keycode)
		if inventory_index >= 0:
			_use_inventory_index(inventory_index)
			return
		if event.keycode == KEY_B:
			_craft_campfire()
		if event.keycode == KEY_D and not is_sleeping:
			start_sleep()
			notice.emit(GameLang.t("Durmiendo... pulsa D para despertar.", "Sleeping... press D to wake up."))
			return
		if event.keycode == KEY_D and is_sleeping:
			stop_sleep()
			notice.emit(GameLang.t("Has despertado.", "You woke up."))
			return
		if event.keycode == KEY_S and not is_sleeping:
			_toggle_sit()
		if event.keycode == KEY_M:
			_eat_action()
			return
		if event.keycode == KEY_N:
			_light_action()
			return
		if (event.keycode == KEY_R or event.keycode == KEY_T) and _has_rifle_equipped():
			_reload_rifle()
			return
		# Atajos de equipo: H guarda el objeto que esta en la mano y J usa
		# el primer objeto disponible de los hombros.
		if event.keycode == KEY_H:
			_store_held_item()
			return
		if event.keycode == KEY_J:
			if not use_back_item():
				notice.emit(GameLang.t("No llevas nada en la espalda.", "You carry nothing on your back."))
			return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		# In cloud mode Escape also releases the browser's pointer lock. Re-locking
		# there does not focus the X11 window again, so releasing here would leave
		# the game permanently in visible mode behind a captured browser cursor.
		# Menus still own their explicit capture/release in Main and HUD.
		if not GraphicsSettingsScript.cloud_mode():
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED

func _on_game_mouse_button_pressed(event: InputEventMouseButton) -> void:
	if _aerial_camera:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_aerial_height = clamp(_aerial_height - _AERIAL_ZOOM_STEP, _AERIAL_MIN_HEIGHT, _AERIAL_MAX_HEIGHT)
			return
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_aerial_height = clamp(_aerial_height + _AERIAL_ZOOM_STEP, _AERIAL_MIN_HEIGHT, _AERIAL_MAX_HEIGHT)
			return
	_capture_mouse()
	if event.button_index == MOUSE_BUTTON_RIGHT and can_raise_glasses():
		use_optics()
		return
	var has_rifle := _has_rifle_equipped()
	var has_bow := _has_bow_equipped()
	var has_throwable := _has_throwable_weapon_equipped()
	if event.button_index == MOUSE_BUTTON_LEFT:
		if has_rifle:
			_fire_button_held = true
			_shoot_rifle()
		elif has_bow:
			_shoot_bow()
		elif has_throwable and _is_aiming:
			_throw_aimed_weapon()
		else:
			_melee_attack()
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		# El aviso interactivo manda: con una accion anunciada el boton
		# derecho la ejecuta igual que su tecla ([F]/[C]/[M]/[K]) en vez
		# de apuntar. Sin aviso se conserva la punteria/uso rapido.
		var rmb_target = _get_interaction_target()
		if rmb_target == rowing_boat:
			rmb_target = null
		if _nearby_rowboat() != null or (_can_fish_near_water and _has_fishing_rod_in_hand() and not _is_fishing) or _find_nearby_feedable_player() != null:
			_interact()
		elif rmb_target != null and not ((has_rifle or has_bow or has_throwable) and _has_hostile_predator_nearby(14.0)) and _right_click_interact(rmb_target):
			pass
		elif (has_rifle or has_bow or has_throwable) and not _is_aiming:
			_toggle_aim()
		else:
			_quick_use_held_item()
	elif event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var direction := 1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1
		if _is_aiming and event.alt_pressed and _has_rifle_equipped() and not _held_is_m4():
			_rifle_zero_range = clampf(_rifle_zero_range+direction*50.0,50.0,RIFLE_RANGE)
			notice.emit(GameLang.t("Mira calibrada a %d m", "Sight zeroed at %d m") % int(_rifle_zero_range))
		elif _is_aiming:
			_scope_zoom_index = clampi(_scope_zoom_index + direction, 0, _rifle_scope_mags().size()-1)
			_update_scope_zoom()
		else:
			_camera_fov = clampf(_camera_fov - direction * 4.0, 30.0, 90.0)
			if camera != null: camera.fov = _camera_fov

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		call_deferred("_capture_mouse")

## Window focus and actor setup must respect the cursor owned by open menus.
## Remote actors never control the local player's mouse.
func _capture_mouse() -> void:
	if is_puppet or is_dead or not is_inside_tree():
		return
	if has_meta("construction_modal"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	var scene := get_tree().current_scene
	if scene != null:
		var hud = scene.get("hud")
		if is_instance_valid(hud) and (bool(hud.get("inventory_visible")) or bool(hud.get("craft_panel_visible")) \
				or bool(hud.get("chat_open")) or bool(hud.get("players_list_visible"))):
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			return
		for property in ["_backpack_panel", "_loot_panel", "_wolf_menu"]:
			if is_instance_valid(scene.get(property)):
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
				return
	if DisplayServer.window_is_focused() and get_tree().get_root().visible:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _inventory_index_for_key(keycode: Key) -> int:
	match keycode:
		KEY_6:
			return 0
		KEY_7:
			return 1
		KEY_8:
			return 2
		KEY_9:
			return 3
		_:
			return -1

func _use_inventory_index(index: int) -> void:
	if inventory == null or index < 0 or index >= inventory.items.size():
		return
	if _is_aiming and index != held_index:
		_cancel_aim()
	var item = inventory.items[index]
	var item_name := str(item.item_name)
	var item_type := str(item.item_type)
	if item.has_method("is_broken") and item.is_broken() and item_type != "food" and item_type != "water":
		notice.emit(GameLang.t("%s esta roto y no se puede usar.", "%s is broken and cannot be used.") % item_name)
		return
	if item_type == FieldOptics.TYPE:
		if get_held_item() != item:
			_select_held_item(index)
		if get_held_item() == item:
			use_optics()
		return
	# Loose ammunition loads straight into the rifle reserve — there is no
	# hands animation for it and "use" consumes one unit immediately.
	if item_type in ["ammo","ammo_shell"]:
		_load_ammo_item(item, index)
		return
	if _uses_sailing_consumption_pose() and item_type in ["food", "water", "medical"]:
		_consume_aboard(item)
		return
	# Food items: first put in hand, then eat with animation when used again
	if item_type == "food":
		if held_index == index and hands != null and hands.has_item_in_hands():
			_eat_held_item()
		else:
			_select_held_item(index)
			notice.emit(GameLang.t("Tienes %s en la mano. Pulsa usar de nuevo para comer.", "You are holding %s. Press use again to eat.") % item_name)
		return
	# Water items: first put in hand, then drink with animation when used again
	if item_type == "water":
		if held_index == index and hands != null and hands.has_item_in_hands():
			_drink_held_item()
		else:
			_select_held_item(index)
			notice.emit(GameLang.t("Tienes %s en la mano. Pulsa usar de nuevo para beber.", "You are holding %s. Press use again to drink.") % item_name)
		return
	# Plastic bottle: put in hand, then fill at river
	if item_name == "Botella de plastico":
		_select_held_item(index)
		notice.emit(GameLang.t("Tienes la botella en la mano. Ve al rio y pulsa E para llenarla.", "You are holding the bottle. Go to the river and press E to fill it."))
		return
	# Medicinas y ropa también pasan primero por la mano: evita que el botón
	# "Usar" aplique el efecto desde el inventario sin feedback visual.
	if item_type == "clothing":
		equip_clothing(item_name, item.get_meta("clothing_color", Color.TRANSPARENT), item)
		return
	if item_type == "medical":
		if held_index != index or hands == null or not hands.has_item_in_hands():
			_select_held_item(index)
			notice.emit(GameLang.t("Tienes %s en la mano. Pulsa usar de nuevo para usarlo.", "You are holding %s. Press use again to use it.") % item_name)
			return
	var used: bool = inventory.use_index(index, stats)
	if used:
		stats.changed.emit()
	if used and item_type == "clothing":
		var _inv_color: Color = item.get_meta("clothing_color", Color(0, 0, 0, 0))
		equip_clothing(item_name, _inv_color)
	elif not used:
		_select_held_item(index)

func _on_inventory_changed() -> void:
	if not _held_item_external and inventory != null and _held_item_reference != null:
		var current_index: int = inventory.items.find(_held_item_reference)
		if current_index >= 0:
			held_index = current_index
	_recalculate_carry_capacity()
	_sync_held_item()

#endregion


#region ROPA Y APARIENCIA (PlayerAppearance)
# A garment only accepts a flat clothing_color when its look is tint-driven:
# the character-creator clothes, survival entries with tint/camo, and the
# generic soldier/cloth meshes that have no authored texture. Texture-driven
# garments (Pasamontañas, field/autumn jackets, helmets, hats, vests...) must
# never take clothing_color — corrupted save metadata (a death-loot array can
# revive transparent as opaque) would otherwise erase their texture both on
# the body and in thumbnails.
static func clothing_accepts_color(item_name: String) -> bool:
	if item_name in ["Camiseta", "Pantalones", "Zapatillas"]:
		return true
	var cfg: Dictionary = SURVIVAL_CLOTHING.get(item_name, {})
	if cfg.has("tint") or cfg.has("camo"):
		return true
	var mesh_name := str(cfg.get("mesh", ""))
	if mesh_name.begins_with("soldier_") or mesh_name in ["cloth_hands", "cloth_feet", "military_boots"]:
		return true
	var vcfg: Dictionary = CLOTHING_VISUALS.get(item_name, {})
	return vcfg.has("tint")

func get_current_clothing_color(item_name: String, slot := "") -> Color:
	if inventory != null and clothing_accepts_color(item_name):
		# Prefer the item bound to the slot (equipped_slot meta) — a same-named
		# packed copy could carry a different loot color.
		if not slot.is_empty():
			for it in inventory.items:
				if it != null and str(it.get_meta("equipped_slot", "")) == slot and str(it.item_name) == item_name and it.has_meta("clothing_color"):
					var sc: Color = it.get_meta("clothing_color")
					if sc.a > 0.0:
						return sc
		for i in range(inventory.items.size()):
			if str(inventory.items[i].item_name) == item_name and inventory.items[i].has_meta("clothing_color"):
				var c: Color = inventory.items[i].get_meta("clothing_color")
				if c.a > 0.0:
					return c
	# Fall back to the character customization color for default clothing that
	# was never explicitly dyed/looted (color lives only in GameSession).
	if item_name in ["Camiseta", "Pantalones", "Zapatillas"]:
		var gsess := get_node_or_null("/root/GameSession")
		if gsess != null:
			if item_name == "Camiseta":
				return gsess.selected_top_color
			elif item_name == "Pantalones":
				return gsess.selected_bottom_color
			elif item_name == "Zapatillas":
				return gsess.selected_shoes_color
	if SURVIVAL_CLOTHING.has(item_name) and SURVIVAL_CLOTHING[item_name].has("tint"):
		return SURVIVAL_CLOTHING[item_name]["tint"]
	return Color(0, 0, 0, 0)

func restore_worn_clothing(item_name: String, pelt_species := "", saved: Array = [], held_idx := -1) -> void:
	if inventory == null or not CLOTHING_SLOTS.has(item_name):
		return
	var garment: Item = inventory.worn_copy(item_name, CLOTHING_SLOTS[item_name], saved, held_idx)
	if garment == null:
		# Older saves can list worn gear separately. Restore it on the body,
		# not through add_item: full pockets must not reject an equipped item.
		var weight := 0.5 if item_name == "Pantalones" else (0.4 if item_name == "Zapatillas" else 0.3)
		var use_value := 0.10 if item_name == "Pantalones" else (0.08 if item_name == "Zapatillas" else 0.05)
		garment = ItemScript.create(item_name, "clothing", weight, 1, use_value)
		inventory.items.append(garment)
	if not pelt_species.is_empty():
		garment.set_meta("pelt_species", pelt_species)
	equip_clothing(item_name, garment.get_meta("clothing_color", Color.TRANSPARENT), garment, pelt_species)

func equip_clothing(item_name: String, clothing_color: Color = Color(0, 0, 0, 0), source_item = null, pelt_species: String = "") -> void:
	var slot := ""
	if CLOTHING_SLOTS.has(item_name):
		slot = CLOTHING_SLOTS[item_name]
	if not clothing_accepts_color(item_name):
		# Texture-driven garment: a stray clothing_color (e.g. resurrected
		# opaque by death-loot serialization) must never reach the worn
		# meshes — it would replace the authored texture with a flat material.
		clothing_color = Color(0, 0, 0, 0)
	# The crafted garment keeps the hide of the animal it was made from:
	# "Chaqueta de piel" sewn from wolf pelts wears the wolf's fur. The species
	# travels on the item's `pelt_species` meta (craft → save → drop → puppet).
	var species := pelt_species
	if species.is_empty() and source_item != null:
		species = str(source_item.get_meta("pelt_species", ""))
	if species.is_empty() and inventory != null:
		for it in inventory.items:
			if it != null and str(it.item_name) == item_name and it.has_meta("pelt_species"):
				species = str(it.get_meta("pelt_species"))
				break
	_active_pelt_species = species
	if item_name in GameConst.PELT_FUR_ITEMS:
		_equipped_pelt[item_name] = species
	# Unequip previous item in the same slot and drop it on the ground.
	# Same-name swaps (wet jacket -> dry jacket) also count: the worn item is
	# identified by its equipped_slot meta, not by comparing names — otherwise
	# the wet garment keeps claiming the slot and the dry one "stays wet".
	if not slot.is_empty():
		var prev_name := str(_equipped_slots.get(slot, ""))
		var prev_item = _equipped_item_for_slot(slot) if not prev_name.is_empty() else null
		var swap_same: bool = prev_name == item_name and source_item != null and prev_item != null and prev_item != source_item
		if not prev_name.is_empty() and (prev_name != item_name or swap_same):
			var prev_color := get_current_clothing_color(prev_name, slot)
			set_meta("last_dropped_camo", clothing_has_camo(prev_name, prev_item))
			var prev_init := _initializing
			_initializing = true
			unequip_clothing(prev_name)
			_initializing = prev_init
			if swap_same and item_name in GameConst.PELT_FUR_ITEMS:
				# unequip borró la especie que este equip acaba de registrar
				_equipped_pelt[item_name] = species
			# Remove old clothing from inventory and drop it on the ground
			if inventory != null and prev_item != null:
				var prev_idx: int = inventory.items.find(prev_item)
				if prev_idx >= 0:
					set_meta("last_dropped_durability", float(prev_item.durability))
					set_meta("last_dropped_max_durability", float(prev_item.max_durability))
					set_meta("last_dropped_wetness", float(prev_item.wetness))
					set_meta("last_dropped_pelt", str(prev_item.get_meta("pelt_species", "")))
					inventory.remove_index(prev_idx)
			var drop_pos := global_position + (global_transform.basis * Vector3.FORWARD * 0.8)
			drop_pos.y = global_position.y
			item_dropped.emit(prev_name, "clothing", float(prev_item.weight) if prev_item != null else 0.5, 1, float(prev_item.use_value) if prev_item != null else 0.1, drop_pos, prev_color, false, 0.0)
	equipped_clothing = item_name
	# Determine if all clothing slots will be equipped after this item
	var equipped_check := _equipped_slots.duplicate()
	if CLOTHING_SLOTS.has(item_name):
		equipped_check[CLOTHING_SLOTS[item_name]] = item_name
	var all_equipped := not str(equipped_check.get("torso", "")).is_empty() \
		and not str(equipped_check.get("legs", "")).is_empty() \
		and not str(equipped_check.get("feet", "")).is_empty()
	# Check if any survival clothing with skin_hides is equipped — if so, we can't
	# use _full_body_mesh because it shows bare skin that can't be selectively hidden.
	var has_survival_skin_hide := false
	for equipped_item in equipped_check.values():
		var eitem := str(equipped_item)
		if SURVIVAL_CLOTHING.has(eitem) and not SURVIVAL_CLOTHING[eitem]["skin_hides"].is_empty():
			has_survival_skin_hide = true
			break
	if all_equipped and not has_survival_skin_hide and not is_custom_character:
		if _full_body_mesh != null:
			_full_body_mesh.visible = false
		if _body_no_head_mesh != null:
			_body_no_head_mesh.visible = false
		if _head_mesh != null:
			_head_mesh.visible = true
		for dn in ["Desnudo_arms", "Desnudo_hands", "Desnudo_torso", "Desnudo_legs", "Desnudo_feet"]:
			var dmi: MeshInstance3D = _find_mesh_in_third_person(dn)
			if dmi != null:
				dmi.visible = false
		# Show individual Body_* parts from player_with_clothes.glb
		for bn in ["Body_torso", "Body_arms", "Body_hands", "Body_legs", "Body_feet"]:
			var bmi: MeshInstance3D = _find_mesh_in_third_person(bn)
			if bmi != null:
				bmi.visible = true
		# Hide Body_* parts covered by equipped clothing (e.g. Body_feet for Zapatillas)
		for equipped_item in equipped_check.values():
			var eitem := str(equipped_item)
			if DEFAULT_BODY_HIDES.has(eitem):
				for body_name in DEFAULT_BODY_HIDES[eitem]:
					var body_mi: MeshInstance3D = _find_mesh_in_third_person(body_name)
					if body_mi != null:
						body_mi.visible = false
	else:
		if _full_body_mesh != null:
			_full_body_mesh.visible = false
			_tint_mesh(_full_body_mesh, _char_skin_color)
		if _body_no_head_mesh != null:
			_body_no_head_mesh.visible = false
		if _head_mesh != null:
			_head_mesh.visible = true
		for dn in ["Desnudo_arms", "Desnudo_hands", "Desnudo_torso", "Desnudo_legs", "Desnudo_feet"]:
			var dmi: MeshInstance3D = _find_mesh_in_third_person(dn)
			if dmi != null:
				dmi.visible = true
		# Hide all Body_* parts — they overlap with Desnudo_*
		for bn in ["Body_torso", "Body_arms", "Body_hands", "Body_legs", "Body_feet"]:
			var bmi: MeshInstance3D = _find_mesh_in_third_person(bn)
			if bmi != null:
				bmi.visible = false
		# Restore Body_legs/Body_feet for default clothing still equipped in those slots
		for slot_key in ["legs", "feet"]:
			var slot_item := str(equipped_check.get(slot_key, ""))
			if DEFAULT_CLOTHING.has(slot_item):
				var body_name: String = DEFAULT_CLOTHING[slot_item]
				var body_mi: MeshInstance3D = _survival_body_nodes.get(body_name)
				if body_mi != null:
					body_mi.visible = true
				# Also restore the Body_* part for this slot unless DEFAULT_BODY_HIDES lists it
				var body_part: String = "Body_" + slot_key
				var hide_it := false
				if DEFAULT_BODY_HIDES.has(slot_item):
					for hn in DEFAULT_BODY_HIDES[slot_item]:
						if str(hn) == body_part:
							hide_it = true
							break
				if not hide_it:
					var bpmi: MeshInstance3D = _find_mesh_in_third_person(body_part)
					if bpmi != null:
						bpmi.visible = true
		for equipped_item in equipped_check.values():
			var eitem := str(equipped_item)
			if DEFAULT_SKIN_HIDES.has(eitem):
				for skin_name in DEFAULT_SKIN_HIDES[eitem]:
					var skin_mi: MeshInstance3D = _find_mesh_in_third_person(skin_name)
					if skin_mi != null:
						skin_mi.visible = false
	if DEFAULT_CLOTHING.has(item_name):
		var bn: MeshInstance3D = _survival_body_nodes.get(DEFAULT_CLOTHING[item_name])
		if bn != null:
			bn.visible = true
		if DEFAULT_SKIN_HIDES.has(item_name):
			for skin_name in DEFAULT_SKIN_HIDES[item_name]:
				var skin_mi: MeshInstance3D = _find_mesh_in_third_person(skin_name)
				if skin_mi != null:
					skin_mi.visible = false
		if DEFAULT_BODY_HIDES.has(item_name):
			for body_name in DEFAULT_BODY_HIDES[item_name]:
				var body_mi: MeshInstance3D = _find_mesh_in_third_person(body_name)
				if body_mi != null:
					body_mi.visible = false
		# Apply loot color to the clothing mesh if provided
		if clothing_color.a > 0.0 and bn != null:
			bn.material_override = _clothing_material_for(bn.name, clothing_color)
	elif SURVIVAL_CLOTHING.has(item_name):
		_wear_survival_clothing(item_name, true, clothing_color)
	else:
		_wear_clothing_visual(item_name, clothing_color)
	if not slot.is_empty():
		_equipped_slots[slot] = item_name
		# Vincula la prenda equipada con su Item para que su humedad propia
		# alimente la humedad efectiva (ropa seca = menos enfriamiento).
		var item_ref = source_item
		if item_ref == null and inventory != null:
			for it in inventory.items:
				if it != null and str(it.item_name) == item_name and str(it.get_meta("equipped_slot", "")) == "":
					item_ref = it
					break
		if item_ref != null:
			# Un solo Item puede reclamar un slot: barre metadatos duplicados
			# (p. ej. restos de una prenda mojada del mismo nombre).
			for it in inventory.items:
				if it != null and it != item_ref and str(it.get_meta("equipped_slot", "")) == slot:
					it.remove_meta("equipped_slot")
			item_ref.set_meta("equipped_slot", slot)
			if item_ref == get_held_item():
				clear_hands()
			# Vestirse con la piel empapada traspasa algo de humedad a la ropa:
			# solo si la piel supera el 50% y como mucho ~20% (calcetines secos
			# sobre pies empapados quedan apenas humedos, no mojados).
			item_ref.wetness = maxf(float(item_ref.wetness), maxf(0.0, wetness - 0.5) * 0.4)
			if stats != null:
				stats.wetness = _effective_wetness()
		# Equipping a tactical vest guarantees its 5 magazines (25 rounds) of
		# rifle reserve unless it was already drained/dropped by a player.
		if item_name == "Chaleco táctico" and not is_puppet and not _initializing:
			var already_granted := item_ref != null and bool(item_ref.get_meta("vest_mags_granted", false))
			var from_player_drop := item_ref != null and bool(item_ref.get_meta("player_dropped", false))
			if not already_granted and not from_player_drop:
				var vest_rounds: int = RIFLE_MAG_SIZE * 5
				_rifle_reserve_ammo += vest_rounds
				if item_ref != null:
					item_ref.set_meta("vest_mags_granted", true)
			var mags_count: int = int(ceil(float(_rifle_reserve_ammo) / float(RIFLE_MAG_SIZE)))
			notice.emit(GameLang.t("Chaleco táctico equipado: %d cargadores (%d balas) para el fusil [R para recargar].", "Tactical vest equipped: %d magazines (%d rounds) for the rifle [R to reload].") % [mags_count, _rifle_reserve_ammo])
			var main_v := get_tree().current_scene if is_inside_tree() else null
			if main_v != null and main_v.has_method("_sync_local_player_inventory"):
				main_v.call_deferred("_sync_local_player_inventory")
	# Custom character: show the clothing mesh, hide Desnudo_* for covered zones
	# Skip for survival clothing items — _wear_survival_clothing handles mesh visibility
	if is_custom_character and not slot.is_empty() and not SURVIVAL_CLOTHING.has(item_name):
		var cloth_mi := _find_custom_slot_mesh(slot)
		if cloth_mi != null:
			cloth_mi.visible = true
			if clothing_color.a > 0.0:
				cloth_mi.material_override = _clothing_material_for(cloth_mi.name, clothing_color)
		# Hide Desnudo_* parts covered by this clothing item
		if DEFAULT_SKIN_HIDES.has(item_name):
			for skin_name in DEFAULT_SKIN_HIDES[item_name]:
				var skin_mi: MeshInstance3D = _find_mesh_in_third_person(skin_name)
				if skin_mi != null:
					skin_mi.visible = false
	if DEFAULT_CLOTHING.has(item_name):
		var cloth_node: MeshInstance3D = _survival_body_nodes.get(DEFAULT_CLOTHING[item_name])
		var camo := clothing_has_camo(item_name, source_item)
		if cloth_node != null and camo:
			var material := _clothing_material_for(str(cloth_node.name), Color.WHITE).duplicate() as StandardMaterial3D
			material.albedo_texture = _make_camo_texture()
			material.albedo_color = Color.WHITE
			cloth_node.material_override = material
		if source_item != null and not _initializing:
			source_item.set_meta("clothing_camo", camo)
	# Resolve the cuffs after visibility and any late-attached trousers.
	if slot in ["legs", "feet"]:
		MilitaryBoots.fit(third_person_model)
	_recalculate_carry_capacity()
	_recalculate_warmth()
	_recalculate_heat_protection()
	if slot in ["head", "face", "headlamp"]:
		_refit_equipped_headlamp()
	_sync_held_item()
	if inventory != null:
		inventory.changed.emit()

func unequip_clothing(item_name: String) -> void:
	var slot := ""
	if CLOTHING_SLOTS.has(item_name):
		slot = CLOTHING_SLOTS[item_name]
	if DEFAULT_CLOTHING.has(item_name):
		var bn: MeshInstance3D = _survival_body_nodes.get(DEFAULT_CLOTHING[item_name])
		if bn != null:
			bn.visible = false
		if DEFAULT_SKIN_HIDES.has(item_name):
			for skin_name in DEFAULT_SKIN_HIDES[item_name]:
				var skin_mi: MeshInstance3D = _find_mesh_in_third_person(skin_name)
				if skin_mi != null:
					skin_mi.visible = true
		if DEFAULT_BODY_HIDES.has(item_name):
			for body_name in DEFAULT_BODY_HIDES[item_name]:
				var body_mi: MeshInstance3D = _find_mesh_in_third_person(body_name)
				if body_mi != null:
					body_mi.visible = false
	if SURVIVAL_CLOTHING.has(item_name):
		_wear_survival_clothing(item_name, false)
		if item_name in ["Gorra militar", "Gorro de otoño"]:
			preload("res://scripts/HeadwearFit.gd").restore_hair_mesh(third_person_model)
	# Remove the attached 3D garment visual (vests, hat, rubber boots, gloves)
	# so swapping two visual garments in the same slot doesn't leave the old one
	# stuck on the character.
	if CLOTHING_VISUALS.has(item_name) and third_person_model != null:
		var worn := third_person_model.get_node_or_null("Worn_" + item_name)
		if worn != null:
			worn.free()
		_head_worn_rel.erase("Worn_" + item_name)
		match CLOTHING_SLOTS.get(item_name, ""):
			"head":
				# Hats tuck the hair; a balaclava still equipped keeps it hidden.
				preload("res://scripts/HeadwearFit.gd").restore_hair_mesh(third_person_model)
			"face":
				# Balaclavas hide the hair; a hat still equipped keeps it tucked.
				preload("res://scripts/HeadwearFit.gd").restore_hair_visible(third_person_model)
	if CLOTHING_SLOTS.has(item_name):
		if _equipped_slots.get(slot, "") == item_name:
			_equipped_slots.erase(slot)
		_equipped_pelt.erase(item_name)
		if inventory != null:
			for it in inventory.items:
				if it != null and str(it.item_name) == item_name and str(it.get_meta("equipped_slot", "")) == slot:
					it.remove_meta("equipped_slot")
		if stats != null:
			stats.wetness = _effective_wetness()
	if equipped_clothing == item_name:
		equipped_clothing = ""
	if item_name == GameConst.HEADLAMP_ITEM_NAME and flashlight != null and flashlight.visible:
		flashlight.visible = false
	if slot in ["head", "face", "headlamp"]:
		_refit_equipped_headlamp()
	_recalculate_carry_capacity()
	_recalculate_warmth()
	_recalculate_heat_protection()
	# Hide _full_body_mesh, show _head_mesh (face stays visible).
	# Show Desnudo_* for exposed areas.
	var hide_legs := not (_equipped_slots.has("legs") and not str(_equipped_slots["legs"]).is_empty())
	var hide_torso := not (_equipped_slots.has("torso") and not str(_equipped_slots["torso"]).is_empty())
	if _full_body_mesh != null:
		_full_body_mesh.visible = false
		_tint_mesh(_full_body_mesh, _char_skin_color)
	if _body_no_head_mesh != null:
		_body_no_head_mesh.visible = false
	if _head_mesh != null:
		_head_mesh.visible = true
	# Hide all Body_* parts — they overlap with Desnudo_* and _body_no_head_mesh
	for bn in ["Body_torso", "Body_arms", "Body_hands", "Body_legs", "Body_feet"]:
		var bmi: MeshInstance3D = _find_mesh_in_third_person(bn)
		if bmi != null:
			bmi.visible = false
	# Show all Desnudo_* parts (naked skin)
	for dn in ["Desnudo_arms", "Desnudo_hands", "Desnudo_torso", "Desnudo_legs", "Desnudo_feet"]:
		var dmi: MeshInstance3D = _find_mesh_in_third_person(dn)
		if dmi != null:
			dmi.visible = true
	# Hide Desnudo_* parts that are covered by still-equipped clothing
	for equipped_item in _equipped_slots.values():
		var eitem := str(equipped_item)
		if DEFAULT_SKIN_HIDES.has(eitem):
			for skin_name in DEFAULT_SKIN_HIDES[eitem]:
				var skin_mi: MeshInstance3D = _find_mesh_in_third_person(skin_name)
				if skin_mi != null:
					skin_mi.visible = false
	# Restore Body_* parts and survival clothing for still-equipped DEFAULT_CLOTHING items
	for slot_key in ["legs", "feet", "torso"]:
		var slot_item := str(_equipped_slots.get(slot_key, ""))
		if DEFAULT_CLOTHING.has(slot_item):
			var body_name: String = DEFAULT_CLOTHING[slot_item]
			var body_mi: MeshInstance3D = _survival_body_nodes.get(body_name)
			if body_mi != null:
				body_mi.visible = true
			var body_part: String = "Body_" + slot_key
			var hide_it := false
			if DEFAULT_BODY_HIDES.has(slot_item):
				for hn in DEFAULT_BODY_HIDES[slot_item]:
					if str(hn) == body_part:
						hide_it = true
						break
			if not hide_it:
				var bpmi: MeshInstance3D = _find_mesh_in_third_person(body_part)
				if bpmi != null:
					bpmi.visible = true
	# Custom character: hide the clothing mesh, show Desnudo_* for uncovered zones
	# Skip for survival clothing items — _wear_survival_clothing handles mesh visibility
	if is_custom_character and not slot.is_empty() and not SURVIVAL_CLOTHING.has(item_name):
		var cloth_mi := _find_custom_slot_mesh(slot)
		if cloth_mi != null:
			cloth_mi.visible = false
		# Show Desnudo_* parts that were covered by this clothing item
		if DEFAULT_SKIN_HIDES.has(item_name):
			for skin_name in DEFAULT_SKIN_HIDES[item_name]:
				var skin_mi: MeshInstance3D = _find_mesh_in_third_person(skin_name)
				if skin_mi != null:
					skin_mi.visible = true
	if slot in ["legs", "feet"]:
		MilitaryBoots.fit(third_person_model)
	# If torso is still equipped, _head_mesh shows nothing below head,
	# so we need Desnudo_arms/hands for arms
	# (they're already shown above and not hidden by Camiseta's SKIN_HIDES)
	if inventory != null:
		inventory.changed.emit()

# Cache the skinned garments and reveal them as the player equips them.
func _init_survival_clothing(root: Node) -> void:
	if not is_custom_character:
		MilitaryJackets.fit_arms(third_person_model)
	_survival_cloth_nodes.clear()
	_survival_body_nodes.clear()
	var wanted := {}
	for name in SURVIVAL_CLOTHING:
		wanted[String(SURVIVAL_CLOTHING[name]["mesh"])] = true
	var body_names := {}
	for name in SURVIVAL_CLOTHING:
		for h in SURVIVAL_CLOTHING[name]["hides"]:
			body_names[String(h)] = true
	for dname in DEFAULT_CLOTHING:
		body_names[String(DEFAULT_CLOTHING[dname])] = true
	var stack: Array = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is MeshInstance3D:
			var mi := node as MeshInstance3D
			if str(mi.name).begins_with("military_boots_"):
				mi.hide()
			if wanted.has(mi.name):
				_survival_cloth_nodes[mi.name] = mi
				mi.visible = false
				if mi.name == "cloth_hands" or mi.name == "cloth_feet":
					mi.material_override = _clothing_material_for(mi.name, Color(0.05, 0.05, 0.05))
			elif body_names.has(mi.name):
				_survival_body_nodes[mi.name] = mi
				mi.visible = false
				if mi.name == "Shoes":
					mi.material_override = _clothing_material_for("Shoes", Color(0.85, 0.82, 0.78))
		for c in node.get_children():
			stack.append(c)
	# Hide all Desnudo_* parts at init (character starts clothed)
	# EXCEPT Desnudo_arms and Desnudo_hands (leftturn Body_arms/hands have built-in gloves)
	var skin_names := ["Desnudo_legs", "Desnudo_feet"]
	for sn in skin_names:
		var smi: MeshInstance3D = _find_mesh_in_third_person(sn)
		if smi != null:
			smi.visible = false
	# Body_arms and Body_hands from leftturn have built-in gloves, always hide them
	# soldier_hands is also always hidden (not used, would show as gloves)
	for bn in ["Body_arms", "Body_hands", "soldier_hands", "soldier_feet"]:
		var bmi: MeshInstance3D = _find_mesh_in_third_person(bn)
		if bmi != null:
			bmi.visible = false
	# Body_torso includes the neck, always show it under clothing
	var bt: MeshInstance3D = _find_mesh_in_third_person("Body_torso")
	if bt != null:
		bt.visible = true
	# Always show Desnudo_arms and Desnudo_hands as the bare skin
	for dn in ["Desnudo_arms", "Desnudo_hands"]:
		var dmi: MeshInstance3D = _find_mesh_in_third_person(dn)
		if dmi != null:
			dmi.visible = true
	# Add the head/face from inicio.glb (player_with_clothes.glb lacks face geometry)
	_add_head_mesh()

# Maps a clothing mesh to its Blender-baked fabric (jersey shirt, denim pants,
# leather footwear) so the equipped color still tints a detailed material.
func _clothing_material_for(mesh_name: String, color: Color) -> StandardMaterial3D:
	var kind := "denim"
	match mesh_name:
		"Tops":
			kind = "top"
		"Bottoms":
			kind = "bottom"
		"Shoes":
			kind = "shoes"
		"soldier_legs", "soldier_torso":
			kind = "soldier"
		"cloth_hands":
			kind = "gloves"
		"cloth_feet":
			kind = "boots"
		"military_boots":
			kind = "mboots"
		"Ch42_Shirt":
			kind = "jersey"
		"Ch42_Sneakers":
			kind = "leather"
	# The jacket sits over the waistband like a shirt; the pants must stay flat
	# so their belt/holster geometry doesn't poke through the garment above.
	var grow := -999.0
	if mesh_name == "soldier_torso":
		grow = 0.015
	elif mesh_name == "soldier_legs":
		grow = -0.5
	return MaterialFactory.make_clothing_material(kind, color, grow)

# Sync label for the equipped_clothing CSV: pelt garments append "|species" so
# remote puppets render the same animal hide (wolf jacket, deer tocado...).
func clothing_sync_label(item_name: String) -> String:
	var species := str(_equipped_pelt.get(item_name, ""))
	return item_name + "|" + species if not species.is_empty() else item_name

# Fur of the hunted species projected over the garment mesh — shared with the
# world drops and the saved-character preview via MaterialFactory.
func _pelt_fur_material(species: String) -> Material:
	return MaterialFactory.pelt_fur_material(species)

# Applies the selected character's colors (clothing, hair, skin) to the
# player_with_clothes.glb meshes. Colors are read from GameSession.
func _apply_character_colors() -> void:
	var top_color := Color(0.5, 0.5, 0.5)
	var bottom_color := Color(0.3, 0.3, 0.3)
	var shoes_color := Color(0.15, 0.15, 0.15)
	var hair_color := Color(0.2, 0.15, 0.1)
	var skin_color := Color(0.8, 0.7, 0.6)
	var top_camo := false
	var bottom_camo := false
	var gs := get_node_or_null("/root/GameSession")
	if gs != null:
		top_color = gs.selected_top_color
		bottom_color = gs.selected_bottom_color
		shoes_color = gs.selected_shoes_color
		hair_color = gs.selected_hair_color
		skin_color = gs.selected_skin_color
		top_camo = gs.get_meta("top_camo", false) if gs.has_meta("top_camo") else false
		bottom_camo = gs.get_meta("bottom_camo", false) if gs.has_meta("bottom_camo") else false
	# Resolve geometry before reading any source materials, as for remote actors.
	CharacterFaces.fit(third_person_model, skin_color)
	# Apply Tops — reutilizar material cacheado
	var top_mi: MeshInstance3D = _find_mesh_in_third_person("Tops")
	if top_mi != null:
		var tmat: StandardMaterial3D = _skin_mat_cache.get("char_top") as StandardMaterial3D
		if tmat == null:
			tmat = StandardMaterial3D.new()
			tmat.roughness = 0.8
			_skin_mat_cache["char_top"] = tmat
		if top_camo:
			if tmat.albedo_texture == null:
				tmat.albedo_texture = _make_camo_texture()
				tmat.albedo_color = Color.WHITE
				MaterialFactory.cloth_detail(tmat, "jersey")
			top_mi.material_override = tmat
		else:
			top_mi.material_override = MaterialFactory.make_clothing_material("top", top_color)
	# Apply Bottoms
	var bot_mi: MeshInstance3D = _find_mesh_in_third_person("Bottoms")
	if bot_mi != null:
		var bmat: StandardMaterial3D = _skin_mat_cache.get("char_bot") as StandardMaterial3D
		if bmat == null:
			bmat = StandardMaterial3D.new()
			bmat.roughness = 0.8
			_skin_mat_cache["char_bot"] = bmat
		if bottom_camo:
			if bmat.albedo_texture == null:
				bmat.albedo_texture = _make_camo_texture()
				bmat.albedo_color = Color.WHITE
				MaterialFactory.cloth_detail(bmat, "denim")
			bot_mi.material_override = bmat
		else:
			bot_mi.material_override = MaterialFactory.make_clothing_material("bottom", bottom_color)
	# Apply Shoes
	var shoes_mi: MeshInstance3D = _find_mesh_in_third_person("Shoes")
	if shoes_mi != null:
		shoes_mi.material_override = MaterialFactory.make_clothing_material("shoes", shoes_color)
	# Apply skin color to Desnudo_* (bare skin) and Body_* (base body). The skin
	# shrinks ~8 mm so its surface never pokes through the tight clothing meshes
	# (the painted underwear in the source body texture showed as a dark belly
	# patch where the shirt hugs the torso).
	for body_name in ["Desnudo_arms", "Desnudo_hands", "Desnudo_torso", "Desnudo_legs", "Desnudo_feet",
			"Body_torso", "Body_arms", "Body_hands", "Body_legs", "Body_feet"]:
		var bmi: MeshInstance3D = _find_mesh_in_third_person(body_name)
		_tint_mesh(bmi, skin_color, -0.008)
	# Apply skin color to head mesh (face)
	_tint_mesh(_head_mesh, skin_color)
	_tint_mesh(_full_body_mesh, skin_color)
	_tint_mesh(_body_no_head_mesh, skin_color)
	# Store colors so they can be re-applied after unequip
	_char_top_color = top_color
	_char_bottom_color = bottom_color
	_char_shoes_color = shoes_color
	_char_hair_color = hair_color
	_char_skin_color = skin_color
	var Grooming = preload("res://scripts/CharacterGrooming.gd")
	var id_str := ""
	if gs != null:
		if gs.has_meta("hair_style") and not str(gs.get_meta("hair_style", "")).is_empty():
			id_str = str(gs.get_meta("hair_style"))
		elif gs.has_meta("char_name") and not str(gs.get_meta("char_name", "")).is_empty():
			id_str = str(gs.get_meta("char_name"))
		else:
			id_str = str(gs.selected_character_id)
	_char_hair_style = Grooming.style_for(id_str)
	var surv_sec := maxf(0.0, (stats.survival_seconds if stats != null else 0.0) - _shaved_at_seconds)
	var gs_stage := int(gs.get_meta("beard_stage", 0)) if (gs != null and gs.has_meta("beard_stage") and _shaved_at_seconds <= 0.0) else 0
	_beard_stage = maxi(Grooming.beard_stage(surv_sec), gs_stage)
	Grooming.apply(third_person_model, _char_hair_style, hair_color, _beard_stage)
	if _equipped_slots.get("face", "") in ["Pasamontañas", "Pasamontañas navideño"]:
		var beard_mi := third_person_model.find_child("GrowingBeard", true, false) as MeshInstance3D
		if beard_mi != null:
			beard_mi.set_meta("headwear_original_visible", _beard_stage > 0)
			beard_mi.visible = false

var _char_top_color: Color = Color(0.5, 0.5, 0.5)
var _char_bottom_color: Color = Color(0.3, 0.3, 0.3)
var _char_shoes_color: Color = Color(0.15, 0.15, 0.15)
var _char_hair_color: Color = Color(0.2, 0.15, 0.1)
var _char_skin_color: Color = Color(0.8, 0.7, 0.6)
var _char_hair_style: String = "short"
var _beard_stage: int = 0
var _shaved_at_seconds: float = 0.0

func _make_camo_texture(base_color: Color = Color(0.25, 0.3, 0.15)) -> Texture2D:
	return MaterialFactory.make_camo_texture(base_color)

func _skeleton_height(skel: Skeleton3D) -> float:
	if skel == null:
		return 0.0
	var min_y := 1e9
	var max_y := -1e9
	for i in range(skel.get_bone_count()):
		var gp := skel.get_bone_global_pose(i)
		min_y = min(min_y, gp.origin.y)
		max_y = max(max_y, gp.origin.y)
	return max_y - min_y

func _tint_mesh(mi: MeshInstance3D, color: Color, shrink: float = 0.0) -> void:
	if mi == null or mi.mesh == null:
		return
	# All parts on the same atlas can share one immutable tint per actor.
	# Replace the entry when reusing the actor for a different appearance.
	# Refined elbows use a geometry-only GLB. The original skin atlas lives
	# on the surface override. Ignore material_override, our previous tint.
	var orig := mi.get_surface_override_material(0) as StandardMaterial3D
	if orig == null:
		orig = mi.mesh.surface_get_material(0) as StandardMaterial3D
	var key := "skin_%d_%s" % [orig.get_instance_id() if orig else 0, shrink]
	var mat := _skin_mat_cache.get(key) as StandardMaterial3D
	color = MaterialFactory.skin_tint(color)
	if mat == null or mat.albedo_color != color:
		mat = orig.duplicate() as StandardMaterial3D if orig else StandardMaterial3D.new()
		mat.albedo_color = color
		MaterialFactory.skin_detail(mat)
		mat.grow = shrink != 0.0
		mat.grow_amount = shrink
		_skin_mat_cache[key] = mat
	if mi.material_override != mat:
		mi.material_override = mat

func _find_mesh_in_third_person(mesh_name: String) -> MeshInstance3D:
	if third_person_model == null:
		return null
	var stack: Array = [third_person_model]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is MeshInstance3D and node.name == mesh_name:
			return node as MeshInstance3D
		for c in node.get_children():
			stack.append(c)
	return null

func _find_custom_slot_mesh(slot: String) -> MeshInstance3D:
	if not CUSTOM_SLOT_MESHES.has(slot):
		return null
	for mesh_name in CUSTOM_SLOT_MESHES[slot]:
		var mi := _find_mesh_in_third_person(mesh_name)
		if mi != null:
			return mi
	return null

func _find_custom_body_mesh() -> MeshInstance3D:
	for body_name in CUSTOM_BODY_MESHES:
		var mi := _find_mesh_in_third_person(body_name)
		if mi != null:
			return mi
	return null

# Loads the Desnudo_* meshes from player_with_clothes.glb and attaches them
# to the custom character's skeleton so the existing equip/unequip Desnudo_*
# logic works identically for custom characters.
func _create_custom_desnudo_meshes(character_scale: float = 1.0) -> void:
	if third_person_model == null:
		return
	# Use the custom model's own Body as the nude body
	var body_mi := _find_custom_body_mesh()
	if body_mi != null:
		_full_body_mesh = body_mi
		_full_body_mesh.visible = true
	var src_path := GameConst.PLAYER_MODEL
	var src_scene: Node = load(src_path).instantiate()
	if src_scene == null:
		return
	var dst_skel: Skeleton3D = _find_skeleton(third_person_model)
	if dst_skel == null:
		src_scene.free()
		return
	var src_skel: Skeleton3D = _find_skeleton(src_scene)
	if src_skel == null:
		src_scene.free()
		return
	# Custom Body mesh is the head/face; the rest of the body is missing.
	# Clone Desnudo_* from player_with_clothes.glb and build a HeadMesh from Body.
	var desnudo_names := ["Desnudo_arms", "Desnudo_hands", "Desnudo_torso", "Desnudo_legs", "Desnudo_feet"]
	var src_meshes: Dictionary = {}
	var stack: Array = [src_scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and n.name in desnudo_names:
			src_meshes[n.name] = n
		for c in n.get_children():
			stack.append(c)
	# Build bone name -> index map for destination skeleton
	var dst_bone_map: Dictionary = {}
	for i in range(dst_skel.get_bone_count()):
		dst_bone_map[dst_skel.get_bone_name(i)] = i
	# The source and destination meshes are in the same unit system
	# (Desnudo width 0.82 vs Remy Bottoms width 0.82). Vertices don't need scaling.
	# Bind pose = inverse(dst_bone_rest) for correct skinning on destination skeleton.
	var scale_factor := 1.0
	var src_height := _skeleton_height(src_skel)
	var dst_height := _skeleton_height(dst_skel)
	for desnudo_name in desnudo_names:
		if not src_meshes.has(desnudo_name):
			continue
		var src_mi: MeshInstance3D = src_meshes[desnudo_name]
		var clone := MeshInstance3D.new()
		var src_mesh: ArrayMesh = src_mi.mesh
		if src_mesh != null:
			var scaled_mesh := ArrayMesh.new()
			for surf_idx in range(src_mesh.get_surface_count()):
				var arrays := src_mesh.surface_get_arrays(surf_idx)
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				for vi in range(verts.size()):
					verts[vi] *= scale_factor
				arrays[Mesh.ARRAY_VERTEX] = verts
				scaled_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
				scaled_mesh.surface_set_material(surf_idx, src_mesh.surface_get_material(surf_idx))
			clone.mesh = scaled_mesh
		clone.name = desnudo_name
		clone.visible = false
		if src_mi.skin != null:
			var new_skin := Skin.new()
			var src_skin: Skin = src_mi.skin
			var bone_count := src_skin.get_bind_count()
			var matched := 0
			var unmatched := 0
			for bi in range(bone_count):
				var bind_bone := src_skin.get_bind_bone(bi)
				var bone_name: StringName = src_skin.get_bind_name(bi)
				if bind_bone >= 0:
					bone_name = src_skel.get_bone_name(bind_bone)
				if bone_name.is_empty():
					continue
				var dst_bone_idx: int = dst_bone_map.get(bone_name, -1)
				if dst_bone_idx < 0:
					unmatched += 1
					if unmatched <= 3:
						pass
					continue
				matched += 1
				var src_bind_pose := src_skin.get_bind_pose(bi)
				# Source skin bind poses are in cm (basis has 100x scale, origin in cm)
				# Scale entire transform by 0.01 to convert to meters
				var scaled_bind := Transform3D(src_bind_pose.basis * 0.01, src_bind_pose.origin * 0.01)
				new_skin.add_bind(dst_bone_idx, scaled_bind)
			clone.skin = new_skin
		dst_skel.add_child(clone)
		clone.skeleton = dst_skel.get_path()

	# --- Clone survival clothing meshes (cloth_*) from player_with_clothes.glb ---
	var survival_mesh_names := ["cloth_hands", "cloth_feet", "military_boots"]
	var src_survival_meshes: Dictionary = {}
	var sstack: Array = [src_scene]
	while not sstack.is_empty():
		var sn: Node = sstack.pop_back()
		if sn is MeshInstance3D and sn.name in survival_mesh_names:
			src_survival_meshes[sn.name] = sn
		for sc in sn.get_children():
			sstack.append(sc)
	for smesh_name in survival_mesh_names:
		if not src_survival_meshes.has(smesh_name):
			continue
		var s_mi: MeshInstance3D = src_survival_meshes[smesh_name]
		var s_clone := MeshInstance3D.new()
		var s_src_mesh: ArrayMesh = s_mi.mesh
		if s_src_mesh != null:
			s_clone.mesh = s_src_mesh
		s_clone.name = smesh_name
		s_clone.visible = false
		if s_mi.skin != null:
			var s_new_skin := Skin.new()
			var s_src_skin: Skin = s_mi.skin
			var s_matched := 0
			var s_unmatched := 0
			for bi in range(s_src_skin.get_bind_count()):
				var s_bind_bone := s_src_skin.get_bind_bone(bi)
				var s_bone_name: StringName = s_src_skin.get_bind_name(bi)
				if s_bind_bone >= 0:
					s_bone_name = src_skel.get_bone_name(s_bind_bone)
				if s_bone_name.is_empty():
					s_unmatched += 1
					continue
				var s_dst_idx: int = dst_bone_map.get(s_bone_name, -1)
				if s_dst_idx < 0:
					s_unmatched += 1
					continue
				s_matched += 1
				var s_bind := s_src_skin.get_bind_pose(bi)
				var s_scaled_bind := Transform3D(s_bind.basis * 0.01, s_bind.origin * 0.01)
				s_new_skin.add_bind(s_dst_idx, s_scaled_bind)
			s_clone.skin = s_new_skin
		dst_skel.add_child(s_clone)
		s_clone.skeleton = dst_skel.get_path()
		_survival_cloth_nodes[smesh_name] = s_clone

	# --- Clone soldier meshes (soldier_*) from player_with_clothes.glb ---
	# These meshes are already in src_scene with correct scale and same skin as survival
	var soldier_mesh_names := ["soldier_torso", "soldier_legs", "soldier_hands", "soldier_feet"]
	var src_soldier_meshes: Dictionary = {}
	var sol_stack: Array = [src_scene]
	while not sol_stack.is_empty():
		var soln: Node = sol_stack.pop_back()
		if soln is MeshInstance3D and soln.name in soldier_mesh_names:
			src_soldier_meshes[soln.name] = soln
		for solc in soln.get_children():
			sol_stack.append(solc)
	for sol_mesh_name in soldier_mesh_names:
		if not src_soldier_meshes.has(sol_mesh_name):
			continue
		var sol_mi: MeshInstance3D = src_soldier_meshes[sol_mesh_name]
		var sol_clone := MeshInstance3D.new()
		var sol_src_mesh: ArrayMesh = sol_mi.mesh
		if sol_src_mesh != null:
			sol_clone.mesh = sol_src_mesh
		sol_clone.name = sol_mesh_name + "_001"
		sol_clone.visible = false
		if sol_mi.skin != null:
			var sol_new_skin := Skin.new()
			var sol_src_skin: Skin = sol_mi.skin
			var sol_matched := 0
			var sol_unmatched := 0
			for bi in range(sol_src_skin.get_bind_count()):
				var sol_bind_bone := sol_src_skin.get_bind_bone(bi)
				var sol_bone_name: StringName = sol_src_skin.get_bind_name(bi)
				if sol_bind_bone >= 0:
					sol_bone_name = src_skel.get_bone_name(sol_bind_bone)
				if sol_bone_name.is_empty():
					sol_unmatched += 1
					continue
				var sol_dst_idx: int = dst_bone_map.get(sol_bone_name, -1)
				if sol_dst_idx < 0:
					sol_unmatched += 1
					continue
				sol_matched += 1
				var sol_bind := sol_src_skin.get_bind_pose(bi)
				var sol_scaled_bind := Transform3D(sol_bind.basis * 0.01, sol_bind.origin * 0.01)
				sol_new_skin.add_bind(sol_dst_idx, sol_scaled_bind)
			sol_clone.skin = sol_new_skin
		dst_skel.add_child(sol_clone)
		sol_clone.skeleton = dst_skel.get_path()
		var cloth_key: String = sol_mesh_name
		_survival_cloth_nodes[cloth_key] = sol_clone

	# Also cache the custom character's built-in body meshes as _survival_body_nodes
	# Split the custom Body so only the head remains visible; Desnudo_* cover the rest.
	_add_custom_head_mesh()
	# Hide custom character's built-in clothing meshes — survival clothing replaces them
	for cloth_name in ["Bottoms", "Tops", "Shoes", "Pants", "Shirt", "Jacket", "Dress", "Skirt", "Ch42_Shirt", "Ch42_Shorts", "Ch42_Sneakers"]:
		var cmi: MeshInstance3D = _find_mesh_in_third_person(cloth_name)
		if cmi != null:
			_survival_body_nodes[cloth_name] = cmi
			cmi.visible = false
	src_scene.free()

static func soldier_pants_material(item_name: String, loot_color: Color, species: String) -> Material:
	var cfg: Dictionary = SURVIVAL_CLOTHING[item_name]
	if item_name in GameConst.PELT_FUR_ITEMS and not species.is_empty():
		return MaterialFactory.pelt_fur_material(species)
	if cfg.has("camo"):
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = MaterialFactory.make_camo_texture(cfg["camo"])
		MaterialFactory.cloth_detail(mat, "soldier")
		return mat
	var tint: Color = loot_color if loot_color.a > 0.0 else cfg.get("tint", Color(0.15, 0.18, 0.12))
	if item_name in MaterialFactory.KHAKI_UNIFORMS:
		tint = MaterialFactory.KHAKI
	return MaterialFactory.make_clothing_material("soldier", tint, -0.5)

func _wear_survival_clothing(item_name: String, worn: bool, loot_color: Color = Color(0, 0, 0, 0)) -> void:
	if item_name in MaterialFactory.KHAKI_UNIFORMS:
		loot_color = MaterialFactory.KHAKI
	if not SURVIVAL_CLOTHING.has(item_name):
		return
	if item_name in ["Chaqueta de otoño", "Chaqueta militar digital"]:
		AutumnClothes.set_jacket_mask(third_person_model, worn)
	var cfg: Dictionary = SURVIVAL_CLOTHING[item_name]
	var mesh_name := String(cfg["mesh"])
	var mi: MeshInstance3D = _survival_cloth_nodes.get(mesh_name)
	if mi == null and worn and MilitaryJackets.VARIANTS.has(item_name):
		mi = MilitaryJackets.attach(third_person_model, item_name)
		if mi != null:
			_survival_cloth_nodes[mesh_name] = mi
	if mi == null and worn and AutumnClothes.VARIANTS.has(item_name):
		mi = AutumnClothes.attach(third_person_model, item_name)
		if mi != null:
			_survival_cloth_nodes[mesh_name] = mi
	# The fur jacket rides on the olive field-jacket mesh; attach it lazily so
	# it renders even when no campaign jacket created that node first.
	if mi == null and worn and item_name == "Chaqueta de piel":
		mi = MilitaryJackets.attach(third_person_model, "Chaqueta de campaña verde")
		if mi != null:
			_survival_cloth_nodes[mesh_name] = mi
	if mi != null:
		mi.visible = worn
		if worn and item_name in ["Gorra militar", "Gorro de otoño"]:
			preload("res://scripts/HeadwearFit.gd").tuck_hair_under_skinned_cap(third_person_model, mi)
		if worn and item_name == "Chaleco táctico" and clothing_has_camo(item_name):
			var carrier_mat:=StandardMaterial3D.new()
			carrier_mat.albedo_texture=_make_camo_texture()
			MaterialFactory.cloth_detail(carrier_mat,"soldier")
			mi.material_override=carrier_mat
		elif MilitaryJackets.VARIANTS.has(item_name) or AutumnClothes.VARIANTS.has(item_name):
			# Preserve the distinct cloth, cuff and metal surfaces authored in Blender.
			mi.material_override = null
		elif worn and mesh_name == "soldier_legs":
			mi.material_override = soldier_pants_material(item_name, loot_color, str(_equipped_pelt.get(item_name, _active_pelt_species)))
		elif worn and item_name in GameConst.PELT_FUR_ITEMS and not str(_equipped_pelt.get(item_name, _active_pelt_species)).is_empty():
			# Una prenda de piel recogida del suelo llega con clothing_color (el
			# tinte plano del drop): el pelaje de SU especie siempre manda.
			mi.material_override = MaterialFactory.pelt_fur_material(str(_equipped_pelt.get(item_name, _active_pelt_species)))
		elif worn and loot_color.a > 0.0 and not cfg.has("camo"):
			mi.material_override = _clothing_material_for(mesh_name, loot_color)
		elif worn and cfg.has("camo"):
			var mat := StandardMaterial3D.new()
			mat.albedo_texture = _make_camo_texture(cfg["camo"])
			mat.albedo_color = Color.WHITE
			MaterialFactory.cloth_detail(mat, "soldier")
			if mesh_name == "soldier_torso":
				mat.grow = true
				mat.grow_amount = 0.015
			mi.material_override = mat
		elif worn and cfg.has("tint"):
			mi.material_override = _clothing_material_for(mesh_name, cfg["tint"])
		elif worn:
			if mesh_name.begins_with("soldier_"):
				mi.material_override = _clothing_material_for(mesh_name, Color(0.15, 0.18, 0.12))
			elif mesh_name == "cloth_hands":
				mi.material_override = _clothing_material_for(mesh_name, Color(0.28, 0.22, 0.15))
			else:
				mi.material_override = null
	# Build reverse map: body mesh name -> default clothing item name
	var _body_to_default := {}
	for dname in DEFAULT_CLOTHING:
		_body_to_default[DEFAULT_CLOTHING[dname]] = dname
	for h in cfg["hides"]:
		var bn: MeshInstance3D = _survival_body_nodes.get(String(h))
		if bn != null:
			if worn:
				bn.visible = false
			else:
				# Only restore the default body mesh if the corresponding
				# default clothing item is actually still equipped.
				var default_item: String = String(_body_to_default.get(String(h), ""))
				var slot: String = String(CLOTHING_SLOTS.get(default_item, ""))
				var equipped: String = String(_equipped_slots.get(slot, "")) if not slot.is_empty() else ""
				bn.visible = equipped == default_item
	_worn_survival[item_name] = worn
	# Hide/show skin meshes (e.g. Desnudo_*) that would clip through clothing
	if cfg.has("skin_hides"):
		for skin_name in cfg["skin_hides"]:
			var skin_mi: MeshInstance3D = _find_mesh_in_third_person(String(skin_name))
			if skin_mi != null:
				skin_mi.visible = not worn
	# Hide the default Body_* parts while the survival garment is worn, so they
	# don't overlap the garment mesh (e.g. Body_feet clipping through cloth_feet).
	if cfg.has("body_hides"):
		for body_name in cfg["body_hides"]:
			var body_mi: MeshInstance3D = _find_mesh_in_third_person(String(body_name))
			if body_mi != null:
				body_mi.visible = not worn
	# Some garments cover skin but still need a base Body_* part underneath
	# (e.g. the jacket covers the chest yet Body_torso provides the neck).
	if cfg.has("body_shows"):
		for body_name in cfg["body_shows"]:
			var body_mi: MeshInstance3D = _find_mesh_in_third_person(String(body_name))
			if body_mi != null:
				body_mi.visible = worn

# Attaches and fits a clothing model onto the body relative to its measured
# bounding box, so the player is visibly wearing it (e.g. the life vest on the
# chest) regardless of the character model's scale/proportions.
func _wear_clothing_visual(item_name: String, loot_color: Color = Color(0, 0, 0, 0)) -> void:
	if third_person_model == null or not CLOTHING_VISUALS.has(item_name):
		return
	var cfg: Dictionary = CLOTHING_VISUALS[item_name]
	var parent := third_person_model
	var worn_name := "Worn_" + item_name
	var previous := parent.get_node_or_null(worn_name)
	if previous != null:
		previous.free()
	# Godot's GLTF importer bakes the Armature transform into the mesh vertex
	# positions at import time, so get_aabb() already returns bounds in the
	# character root's local space.  Using global_transform would re-apply the
	# Armature's +90°X / 0.01 scale and produce a body height of ~7 mm instead
	# of ~3.8 m.  Collect raw AABBs directly instead.
	var body := _baked_aabb(parent, true)
	if body.size.y <= 0.001:
		return
	var node: Node3D = null
	var model_path := str(cfg["path"])
	if item_name == "Tocado de piel animal":
		# The tocado IS the hunted animal: head + draped pelt of the species
		# whose hide went into the recipe (fallback: wolf).
		model_path = str(GameConst.PELT_HEADDRESS.get(_active_pelt_species,
			GameConst.PELT_HEADDRESS[GameConst.PELT_DEFAULT_SPECIES]))
	node = _load_external_node3d(model_path)
	if node == null:
		return
	if item_name == "Tocado de piel animal" and _active_pelt_species == "lobo negro":
		MaterialFactory.apply_black_wolf_coat(node)
	var face_fit := bool(cfg.get("face_fit", false))
	var external_model := node
	if face_fit:
		node = Node3D.new()
		node.name = worn_name
		external_model.name = "BalaclavaModel"
		_strip_model_lights(external_model)
		_strip_named_meshes(external_model, cfg.get("strip", []))
		parent.add_child(node)
		node.add_child(external_model)
		if not preload("res://scripts/HeadwearFit.gd").fit_face(parent, node, item_name):
			node.queue_free()
			return
	else:
		node.name = worn_name
		_strip_model_lights(node)
		_strip_named_meshes(node, cfg.get("strip", []))
		parent.add_child(node)
		node.rotation_degrees = Vector3(0.0, float(cfg["yaw"]), 0.0)
		var item := _local_aabb_in(parent, node, false)
		if item.size.y > 0.001:
			var target: float = float(cfg["size"]) * body.size.y
			node.scale = Vector3.ONE * (target / item.size.y)
		item = _local_aabb_in(parent, node, false)
		var anchor := Vector3(
			body.position.x + body.size.x * 0.5,
			body.position.y + float(cfg["frac_y"]) * body.size.y,
			body.position.z + body.size.z * 0.5 - float(cfg.get("forward", 0.0)) * body.size.z
		)
		var item_center := item.position + item.size * 0.5
		if str(cfg.get("align", "center")) == "bottom":
			item_center.y = item.position.y
		node.position += anchor - item_center
		node.position += cfg.get("offset", Vector3.ZERO)
		if CLOTHING_SLOTS.get(item_name, "") == "head":
			if item_name == "Tocado de piel animal":
				# Authored with its scalp seat at the GLB origin — sit it on the
				# crown as-is instead of crown-fitting it like a generic hat.
				preload("res://scripts/HeadwearFit.gd").fit_pelt(parent, node, _active_pelt_species)
			else:
				preload("res://scripts/HeadwearFit.gd").fit(parent, node, item_name)
		elif item_name == GameConst.HEADLAMP_ITEM_NAME:
			preload("res://scripts/HeadwearFit.gd").fit_headlamp(parent, node,
				str(_equipped_slots.get("head", "")), str(_equipped_slots.get("face", "")),
				str(_equipped_pelt.get("Tocado de piel animal", _active_pelt_species)))
	if clothing_has_camo(item_name):
		var camo_meshes: Array = []
		_collect_mesh_instances(node, camo_meshes)
		for mi in camo_meshes:
			var cmat := StandardMaterial3D.new()
			cmat.albedo_texture = _make_camo_texture()
			cmat.albedo_color = Color.WHITE
			cmat.roughness = 0.9
			mi.material_override = cmat
	else:
		# Pelaje primero: una prenda de piel recogida del suelo trae
		# clothing_color plano, pero la especie siempre manda sobre el tinte.
		var pelt_sp := str(_equipped_pelt.get(item_name, _active_pelt_species))
		var pelt_mat := _pelt_fur_material(pelt_sp) if (item_name in GameConst.PELT_FUR_ITEMS and item_name != "Tocado de piel animal" and not pelt_sp.is_empty()) else null
		var tint: Color = cfg["tint"] if cfg.has("tint") else Color(0, 0, 0, 0)
		var base_col := loot_color if loot_color.a > 0.0 and clothing_accepts_color(item_name) else tint
		if pelt_mat != null or base_col.a > 0.0:
			var meshes: Array = []
			_collect_mesh_instances(node, meshes)
			for mi in meshes:
				if pelt_mat != null:
					mi.material_override = pelt_mat
					continue
				var mat := StandardMaterial3D.new()
				mat.albedo_color = base_col
				mat.roughness = 0.9
				mat.metallic = 0.0
				mi.material_override = mat
	# If this is a head-slot item and we have a head bone, store the relative
	# transform so _update_head_worn_items() can follow the bone each frame.
	# The offset is captured against the bone REST pose, not the current
	# animated pose — the anchor above was computed from the bind-pose AABB,
	# so equipping while crouched/sitting must not bake that pose's offset.
	if CLOTHING_SLOTS.get(item_name, "") in ["head", "face", "headlamp"] and _head_skeleton != null and _head_bone_idx >= 0:
		var bone_rest := _head_skeleton.get_bone_global_rest(_head_bone_idx)
		var skel_global := _head_skeleton.global_transform
		var rest_world := skel_global * bone_rest
		var local_to_model := third_person_model.global_transform.affine_inverse()
		var rest_local := local_to_model * rest_world
		_head_worn_rel[worn_name] = rest_local.affine_inverse() * node.transform
		_update_head_worn_items()

func _refit_equipped_headlamp() -> void:
	if third_person_model == null:
		return
	var worn_name := "Worn_" + GameConst.HEADLAMP_ITEM_NAME
	var node := third_person_model.get_node_or_null(worn_name) as Node3D
	if node == null or str(_equipped_slots.get("headlamp", "")) != GameConst.HEADLAMP_ITEM_NAME:
		_sync_headlamp_light_pose()
		return
	var head_nm := str(_equipped_slots.get("head", ""))
	var face_nm := str(_equipped_slots.get("face", ""))
	var pelt_sp := str(_equipped_pelt.get("Tocado de piel animal", _active_pelt_species))
	if _head_skeleton != null and _head_bone_idx >= 0:
		var bone_rest := _head_skeleton.get_bone_global_rest(_head_bone_idx)
		var rest_local := third_person_model.global_transform.affine_inverse() * (_head_skeleton.global_transform * bone_rest)
		# Measure rigid hat/face meshes in bind space, even if equipped mid-animation.
		for key in _head_worn_rel:
			var worn := third_person_model.get_node_or_null(str(key)) as Node3D
			if worn != null:
				worn.transform = rest_local * _head_worn_rel[key]
		if preload("res://scripts/HeadwearFit.gd").fit_headlamp(third_person_model, node, head_nm, face_nm, pelt_sp):
			_head_worn_rel[worn_name] = rest_local.affine_inverse() * node.transform
		_update_head_worn_items()
	_headlamp_housing = node.find_child("LampHousing", true, false) as Node3D
	_headlamp_glow = node.find_child("HeadlampLensGlow", true, false) as Node3D
	_sync_headlamp_light_pose()

# Body AABB collected directly from get_aabb() without going through
# global_transform.  This is correct for Mixamo GLTF models because the
# GLTF importer bakes the Armature's transform into the vertex positions,
# meaning get_aabb() already returns bounds in the character root's local
# space.  Applying global_transform on top would double-count the Armature.
func _baked_aabb(root: Node, exclude_worn: bool) -> AABB:
	var combined := AABB()
	var has_any := false
	var meshes: Array = []
	_collect_body_meshes(root, meshes, exclude_worn)
	for mesh_node in meshes:
		var mi := mesh_node as MeshInstance3D
		if mi.mesh == null:
			continue
		if not has_any:
			combined = mi.get_aabb()
			has_any = true
		else:
			combined = combined.merge(mi.get_aabb())
	return combined

# AABB of an entire hierarchy expressed in `root`'s own local space, accumulating
# each descendant's local transform. Required for runtime-loaded GLTF models whose
# meshes carry non-identity node transforms (unlike Mixamo models whose armature
# transform is baked into vertices). Does not require the node to be in the tree.
func _hierarchy_local_aabb(root: Node) -> AABB:
	var combined := AABB()
	var has_any := false
	if root is MeshInstance3D and (root as MeshInstance3D).mesh != null:
		combined = (root as MeshInstance3D).get_aabb()
		has_any = true
	var stack: Array = []
	for child in root.get_children():
		if child is Node3D:
			stack.append([child, (child as Node3D).transform])
	while not stack.is_empty():
		var entry = stack.pop_back()
		var node: Node3D = entry[0]
		var xform: Transform3D = entry[1]
		if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
			var local_aabb: AABB = xform * (node as MeshInstance3D).get_aabb()
			if not has_any:
				combined = local_aabb
				has_any = true
			else:
				combined = combined.merge(local_aabb)
		for c in node.get_children():
			if c is Node3D:
				stack.append([c, xform * (c as Node3D).transform])
	return combined

# AABB of a node's meshes expressed in `frame`'s local space. When `exclude_worn`
# is true, mesh subtrees named "Worn_*" are skipped (used to measure the body).
func _local_aabb_in(frame: Node3D, root: Node, exclude_worn: bool) -> AABB:
	var meshes: Array = []
	_collect_body_meshes(root, meshes, exclude_worn)
	var to_local := frame.global_transform.affine_inverse()
	var combined := AABB()
	var has_any := false
	for mesh_node in meshes:
		var mesh_instance := mesh_node as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		var local_aabb: AABB = to_local * (mesh_instance.global_transform * mesh_instance.get_aabb())
		if not has_any:
			combined = local_aabb
			has_any = true
		else:
			combined = combined.merge(local_aabb)
	return combined

func _collect_body_meshes(node: Node, result: Array, exclude_worn: bool) -> void:
	if exclude_worn:
		# Skip everything attached at runtime (worn garments, sockets, held
		# props, fishing-rod overlays, rifle attachments). Their meshes inflate
		# the body AABB — a rod overlay alone pushes the clothing anchor metres
		# above the head.
		var n := String(node.name)
		if n.begins_with("Worn_") or n.begins_with("RodVisual_") or n.begins_with("BoneAttachment") or n.ends_with("Socket"):
			return
		if n in ["RifleSlingRoot", "RifleRoot", "WeaponOffset", "MuzzleFlash"]:
			return
	if node is MeshInstance3D:
		result.append(node)
	for child in node.get_children():
		_collect_body_meshes(child, result, exclude_worn)

func _strip_named_meshes(root: Node, needles: Array) -> void:
	if needles.is_empty():
		return
	var to_remove: Array = []
	_collect_named_meshes(root, needles, to_remove)
	for node in to_remove:
		if is_instance_valid(node):
			(node as Node).queue_free()

func _collect_named_meshes(node: Node, needles: Array, result: Array) -> void:
	var lower := node.name.to_lower()
	for needle in needles:
		if lower.find(str(needle).to_lower()) >= 0:
			result.append(node)
			return
	for child in node.get_children():
		_collect_named_meshes(child, needles, result)

func _visual_aabb_global(node: Node3D) -> AABB:
	var meshes: Array = []
	_collect_player_meshes(node, meshes)
	var combined := AABB()
	var has_any := false
	for mesh_node in meshes:
		var mesh_instance := mesh_node as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		var world_aabb: AABB = mesh_instance.global_transform * mesh_instance.get_aabb()
		if not has_any:
			combined = world_aabb
			has_any = true
		else:
			combined = combined.merge(world_aabb)
	return combined

func _collect_player_meshes(root: Node, result: Array) -> void:
	if root is MeshInstance3D:
		result.append(root)
	for child in root.get_children():
		_collect_player_meshes(child, result)

func _strip_model_lights(root: Node) -> void:
	var lights: Array = []
	_collect_lights(root, lights)
	for light in lights:
		if is_instance_valid(light):
			(light as Node).queue_free()

func _collect_lights(node: Node, result: Array) -> void:
	if node is Light3D or node.name.to_lower() == "sun" or node.name.to_lower().begins_with("circle"):
		result.append(node)
		return
	for child in node.get_children():
		_collect_lights(child, result)

func can_equip_backpack(item_name: String, warn := false) -> bool:
	if inventory == null or equipped_backpack.is_empty() or item_name == equipped_backpack:
		return true
	var base := _compute_carry_capacity(false)
	var bonus := backpack_capacity(item_name)
	if inventory.get_stored_count() <= base.slots + bonus.slots and inventory.get_total_weight() <= base.weight + bonus.weight:
		return true
	if warn:
		notice.emit(GameLang.t("No tienes espacio en el inventario.", "You have no room in your inventory."))
	return false

# Menu actions select an existing unit, unlike a map pickup or a save restore.
func equip_inventory_backpack(item) -> bool:
	if item == null or item.item_type != "backpack" or inventory == null or not inventory.items.has(item):
		return false
	if not can_equip_backpack(item.item_name, true):
		return false
	if get_held_item() == item:
		clear_hands()
	equip_backpack(item.item_name, item)
	var world := get_parent()
	if world != null and world.has_method("_sync_local_player_inventory"):
		world._sync_local_player_inventory()
	return true

func equip_backpack(item_name: String, source_item = null) -> void:
	equipped_backpack = item_name
	if inventory != null:
		var worn = source_item if source_item != null else _equipped_item_for_slot("backpack")
		for it in inventory.items:
			if it == null or str(it.item_type) != "backpack":
				continue
			if it == worn and str(it.item_name) == item_name:
				it.set_meta("equipped_slot", "backpack")
			elif str(it.get_meta("equipped_slot", "")) == "backpack":
				it.remove_meta("equipped_slot")
	_recalculate_carry_capacity()
	_sync_held_item()
	if inventory != null:
		inventory.changed.emit()

func _has_backpack_in_inventory() -> bool:
	if inventory == null:
		return false
	for it in inventory.items:
		if it != null and str(it.item_type) == "backpack":
			return true
	return false

func refresh_carry_capacity() -> void:
	_recalculate_carry_capacity()
	_sync_held_item()

func _recalculate_carry_capacity() -> void:
	if inventory == null:
		return
	if _initializing:
		return
	var cap := _compute_carry_capacity(true)
	var slots: int = cap["slots"]
	var weight: float = cap["weight"]
	var old_max: int = inventory.max_slots
	inventory.max_slots = slots
	inventory.max_weight = weight
	# Un muerto no expulsa objetos por capacidad: die() desequipa la ropa y cada
	# unequip reduce los slots, lo que soltaba items (p. ej. el sombrero) antes
	# de que el servidor repartiera el loot del cadáver — y sus item_dropped
	# llegaban rechazados (proxy_dead) o duplicados.
	var stored_count: int = inventory.get_stored_count() if inventory.has_method("get_stored_count") else inventory.items.size()
	if not _initializing and not is_dead and slots < old_max and stored_count > slots:
		_drop_excess_items(stored_count - slots)

func _compute_carry_capacity(with_backpack := true) -> Dictionary:
	return carry_capacity_for(_equipped_slots, equipped_backpack if with_backpack else "")

static func carry_capacity_for(clothes: Dictionary, pack: String) -> Dictionary:
	var slots := BASE_CARRY_SLOTS
	var weight := BASE_CARRY_WEIGHT
	# Bonus per equipped clothing slot
	for slot in clothes:
		var equipped_item_name: String = str(clothes[slot])
		if equipped_item_name.is_empty():
			continue
		var is_military := equipped_item_name.find("militar") >= 0 or equipped_item_name.find("camuflaje") >= 0
		match slot:
			"torso":
				slots += TORSO_CARRY_SLOTS
				weight += TORSO_CARRY_WEIGHT
				if is_military:
					slots += 3
					weight += 3.0
			"legs":
				slots += LEGS_CARRY_SLOTS
				weight += LEGS_CARRY_WEIGHT
				if is_military:
					slots += 2
					weight += 2.0
			"head":
				# Sombreros, gorros y cascos no son contenedores.
				slots += HEAD_CARRY_SLOTS
				weight += HEAD_CARRY_WEIGHT
			"chaleco":
				slots += VEST_CARRY_SLOTS
				weight += VEST_CARRY_WEIGHT
	# Backpack bonus only if actually equipped (not just in inventory)
	if not pack.is_empty():
		var bpc := _pack_bonus(pack)
		slots += int(bpc["slots"])
		weight += float(bpc["weight"])
	return {"slots": slots, "weight": weight}

func backpack_capacity(item_name: String = equipped_backpack) -> Dictionary:
	return _pack_bonus(item_name)

static func _pack_bonus(item_name: String) -> Dictionary:
	if item_name == "Mochila militar":
		return {"slots": MILITARY_BACKPACK_SLOTS, "weight": MILITARY_BACKPACK_WEIGHT}
	return {"slots": SMALL_BACKPACK_SLOTS, "weight": SMALL_BACKPACK_WEIGHT}

## Commit the hand, shoulders and cargo together, before sending a receipt.
## The dedicated server has no player model or live inventory for a peer.
static func proxy_receive_pickup(proxy: Node3D, item: Item, in_hand := false) -> bool:
	if not is_instance_valid(proxy) or not proxy.has_meta("saved_inventory") or proxy.get_meta("reconnecting", false) \
			or proxy.get_meta("proxy_dead", false) or proxy.get_meta("saved_sleeping", false) \
			or float(proxy.get_meta("proxy_health", 100)) <= 0.0:
		return false
	var bag := proxy_inventory(proxy)
	var accepted := _proxy_swap_hand(proxy, bag, item) if in_hand else bag.add_item(item)
	if accepted:
		proxy.set_meta("saved_inventory", bag.to_array())
	bag.free()
	return accepted

## Mutable copy for atomic server transactions. The caller owns the node.
static func proxy_inventory(proxy: Node3D) -> Inventory:
	var clothes := {}
	for label in str(proxy.get_meta("saved_clothing", "")).split(",", false):
		var garment := label.get_slice("|", 0).strip_edges()
		if CLOTHING_SLOTS.has(garment):
			clothes[CLOTHING_SLOTS[garment]] = garment
	var capacity := carry_capacity_for(clothes, str(proxy.get_meta("saved_backpack", "")))
	var bag := InventoryScript.new()
	bag.max_slots = capacity.slots
	bag.max_weight = capacity.weight
	var saved: Array = proxy.get_meta("saved_inventory")
	bag.from_live_snapshot(saved)
	for slot in clothes:
		var worn := bag.worn_copy(clothes[slot], slot, saved, int(proxy.get_meta("saved_held_idx", -1)))
		if worn != null:
			worn.set_meta("equipped_slot", slot)
	return bag

static func _proxy_swap_hand(proxy: Node3D, bag: Inventory, item: Item) -> bool:
	var extra: Dictionary = proxy.get_meta("saved_extra", {}).duplicate(true)
	var previous = extra.get("held_item_data", {})
	if not previous is Dictionary:
		return false
	if not previous.is_empty():
		var held: Item = ItemScript.from_dict(previous)
		if not _is_back_only_item(held) or held.quantity != 1 or held.item_name != proxy.get_meta("saved_held_item", ""):
			return false
		var back = extra.get("back_items", [])
		if not back is Array or back.size() > 2:
			return false
		back.resize(2)
		var slot := _free_shoulder(back)
		if slot >= 0 and _can_sling(held, bag):
			back[slot] = previous
			extra["back_items"] = back
		elif not _store_long_item(bag, held):
			return false
		extra.erase("held_item_data")
	var selected := _store_hand_pickup(bag, item)
	if selected == null:
		return false
	if _is_back_only_item(selected):
		extra["held_item_data"] = selected.to_dict()
	if selected.item_name == "Chaleco táctico" and not selected.get_meta("player_dropped", false):
		var ammo = extra.get("rifle_ammo", {})
		if not ammo is Dictionary:
			return false
		ammo["reserve"] = int(ammo.get("reserve", 0)) + RIFLE_MAG_SIZE * 5
		extra["rifle_ammo"] = ammo
		selected.set_meta("vest_mags_granted", true)
	proxy.set_meta("saved_held_item", selected.item_name)
	proxy.set_meta("saved_held_idx", bag.items.find(selected))
	proxy.set_meta("saved_extra", extra)
	return true

# Suelta la última mochila: los objetos que ya no caben sin su bonus se meten
# dentro del propio drop (meta "pending_backpack_contents" → WorldAction "contents")
# en vez de desparramarse por el suelo. Llamar DESPUÉS de quitar la mochila del
# inventario. Devuelve los dicts serializados.
func _pack_backpack_drop_contents() -> Array:
	if inventory == null:
		return []
	# Los repuestos sin equipar no dan capacidad: lo que no quepa en los
	# bolsillos viaja dentro de la mochila soltada aunque quede otra guardada.
	var slots: int = int(_compute_carry_capacity(false)["slots"])
	var stored_count: int = inventory.get_stored_count() if inventory.has_method("get_stored_count") else inventory.items.size()
	var overflow: int = stored_count - slots
	var held = get_held_item()
	var contents: Array = []
	var taken: Array = []
	# Explicitly stored backpack cargo travels with the dropped backpack,
	# even if other pockets have room. Legacy saves still use overflow packing.
	var candidates: Array = inventory.items.duplicate()
	candidates.reverse()
	candidates.sort_custom(func(a, b): return a.cargo_location == "backpack" and b.cargo_location != "backpack")
	for item in candidates:
		if contents.size() >= overflow and item.cargo_location != "backpack":
			continue
		if item == null or item == held:
			continue
		if InventoryScript.is_equipment_item(item):
			continue
		contents.append(item.to_dict())
		taken.append(item)
	for item in taken:
		var ri: int = inventory.items.find(item)
		if ri >= 0:
			inventory.remove_index(ri, int(item.quantity))
	if not contents.is_empty():
		inventory.changed.emit()
		notice.emit(GameLang.t("El resto de objetos quedan dentro de la mochila.", "The rest of the items stay inside the backpack."))
	return contents

func _drop_excess_items(count: int) -> void:
	if inventory == null or count <= 0:
		return
	var dropped := 0
	# Drop from the end of inventory (least recently picked up)
	for i in range(inventory.items.size() - 1, -1, -1):
		if dropped >= count:
			break
		var item = inventory.items[i]
		if item == null:
			continue
		# Don't drop equipped clothing or the equipped backpack
		if InventoryScript.is_equipment_item(item):
			continue
		var drop_pos := global_position + (global_transform.basis * Vector3.FORWARD * 0.8)
		drop_pos.y = global_position.y
		var qty: int = int(item.quantity)
		set_meta("last_dropped_durability", float(item.durability))
		set_meta("last_dropped_max_durability", float(item.max_durability))
		set_meta("last_dropped_wetness", float(item.wetness))
		set_meta("last_dropped_pelt", str(item.get_meta("pelt_species", "")))
		var is_broken := false
		if item.has_method("is_broken"):
			is_broken = item.is_broken()
		item_dropped.emit(str(item.item_name), str(item.item_type), float(item.weight), qty, float(item.use_value), drop_pos, Color(0, 0, 0, 0), is_broken, float(item.spoilage))
		inventory.remove_index(i, qty)
		dropped += 1
	if dropped > 0:
		notice.emit(GameLang.t("Se ha caido %d objeto(s) al perder capacidad.", "%d item(s) fell when capacity was lost.") % dropped)
		inventory.changed.emit()

# Fracción del abrigo que retiene una prenda empapada (la humedad colapsa el
# aislamiento: una chaqueta calada apenas abriga). La piel retiene más calor
# aun mojada que la ropa de tela.
const WET_WARMTH_RETAIN := 0.45
const WET_WARMTH_RETAIN_PELT := 0.62

func _recalculate_warmth(_undress_shock: bool = true) -> void:
	if stats == null:
		return
	var total := 0.0
	for slot in _equipped_slots:
		var item_name: String = str(_equipped_slots[slot])
		if CLOTHING_WARMTH.has(item_name):
			var w: float = float(CLOTHING_WARMTH[item_name])
			if str(_equipped_pelt.get(item_name, "")) == "oso":
				w += 0.15
			var worn = _equipped_item_for_slot(slot)
			if worn != null:
				w *= lerpf(1.0, WET_WARMTH_RETAIN_PELT if CLOTHING_WATER_RESIST.has(item_name) else WET_WARMTH_RETAIN, clampf(float(worn.wetness), 0.0, 1.0))
			total += w
	stats.warmth_bonus = total
	# Equipment changes insulation; body temperature changes over time in tick.
	# The old 34 C clamp warmed hypothermic players when they undressed.
	stats.changed.emit()

func _recalculate_heat_protection() -> void:
	if stats == null:
		return
	var total := 0.0
	var retention := 0.0
	for slot in _equipped_slots:
		var item_name: String = str(_equipped_slots[slot])
		if CLOTHING_HEAT_PROTECTION.has(item_name):
			total += CLOTHING_HEAT_PROTECTION[item_name]
		if CLOTHING_HEAT_RETENTION.has(item_name):
			retention += CLOTHING_HEAT_RETENTION[item_name]
	stats.heat_protection_bonus = total
	stats.heat_retention_bonus = retention
	stats.changed.emit()

func _get_carry_weight_ratio() -> float:
	if inventory == null or inventory.max_weight <= 0.0:
		return 0.0
	var current: float = inventory.get_total_weight()
	return clamp(current / inventory.max_weight, 0.0, 1.0)

func _is_chat_open() -> bool:
	var sc := get_tree().current_scene if get_tree() != null else null
	if sc != null and sc.get("hud") != null and sc.hud.get("chat_open") == true:
		return true
	return false

func _update_crouch_collision() -> void:
	if _collision_shape == null:
		return
	var capsule := _collision_shape.shape as CapsuleShape3D
	if capsule == null:
		return
	# Keep the foot plane fixed through posture changes.
	var height := GameConst.character_height(is_prone,is_sitting,is_crouching)
	capsule.height = height
	# Godot shrinks the radius when lying down but does not restore it on standing.
	capsule.radius = GameConst.character_radius(height)
	_collision_shape.position.y = GameConst.CHARACTER_FOOT_CLEARANCE + height*.5

func _on_forward_press() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	# Armar el sprint exige un mínimo de energía para que un doble-tap
	# con la reserva agotada no produzca un micro-arranque de un frame.
	if now - _last_forward_press_time < DOUBLE_TAP_WINDOW and stats.energy > 10.0:
		_sprint_double_tap = true
	_last_forward_press_time = now

func _update_sprint_state(input_dir: Vector2) -> void:
	# Sprint: double-tap forward to toggle, hold forward to keep sprinting
	var forward_held := Input.is_action_pressed("move_forward") and input_dir.y < -0.1
	if Input.is_action_just_pressed("move_forward"):
		_on_forward_press()
	if not forward_held:
		_sprint_double_tap = false
	# Sin stamina el sprint no parpadea: el toggle se suelta y el personaje
	# pasa directo a paso normal hasta un nuevo doble-tap de avance.
	if _sprint_double_tap and stats.energy <= 4.0:
		_sprint_double_tap = false
	# The web tablet holds the existing sprint action (Shift). Keep the PC
	# double tap, and require a new press after exhaustion in either mode.
	var sprint_held := Input.is_action_pressed("sprint")
	if not sprint_held:
		_sprint_hold_exhausted = false
	elif stats.energy <= 4.0:
		_sprint_hold_exhausted = true
	var hold_requested: bool = sprint_held and forward_held and not _sprint_hold_exhausted \
		and (stats.energy > 10.0 or is_sprinting)
	is_sprinting = (_sprint_double_tap or hold_requested) and not is_crouching \
		and stats.energy > 4.0 and input_dir.length() > 0.1

#endregion


#region FÍSICA Y MOVIMIENTO (_physics_process)
## Pace, load and stamina follow one rule on land and on a ship's open deck.
func _walking_pace(input_dir: Vector2, delta: float, recovering: bool) -> float:
	_update_sprint_state(input_dir)
	var carry := _get_carry_weight_ratio()
	var effective_max_energy: float = stats.max_stat * (1.0 - carry * 0.5)
	# Cannot sprint when heavily loaded
	if carry > 0.85 or stats.get_thermal_stress() >= 0.85:
		is_sprinting = false
	var speed := crouch_speed if is_crouching else (sprint_speed * (1.0 - carry * 0.4) if is_sprinting else walk_speed * (1.0 - carry * 0.2))
	# Reduce speed when aiming with rifle or bow/throwable for careful movement
	if _is_aiming and _has_rifle_equipped():
		speed = crouch_speed * 0.8
		is_sprinting = false
	elif _is_aiming and (_has_bow_equipped() or _has_throwable_weapon_equipped()):
		speed = minf(speed, crouch_speed * 0.95)
		is_sprinting = false
	# Keep footwork mobile while swinging so the player never feels rooted in place
	# when defending against wolves or bears.
	if third_person_action_timer > 0.0 and not _throw_aim_hold and not _throw_charging and (third_person_action_animation == third_person_attack_animation or third_person_action_animation == third_person_punch_animation):
		speed *= 0.96
	if is_sprinting:
		stats.energy = max(0.0, stats.energy - (2.0 + carry * 5.0) * (1.0 + stats.get_thermal_stress()) * delta)
	elif recovering:
		stats.energy = min(effective_max_energy, stats.energy + (8.0 - carry * 5.0) * stats.get_thermal_recovery_multiplier() * delta)
	else:
		return speed
	_stats_emit_timer += delta
	if _stats_emit_timer >= 0.25:
		_stats_emit_timer = 0.0
		stats.changed.emit()
	return speed

func _hampered_pace(speed: float) -> float:
	speed *= stats.get_thermal_speed_multiplier()
	# Cojera: las heridas en los pies reducen la velocidad (hasta -22%)
	speed *= 1.0 - 0.22 * clampf((stats.feet_wound - 40.0) / 60.0, 0.0, 1.0)
	# Boleadoras: traba las piernas durante 6 s al 25% de velocidad, fuerza postura agachada/trabada e impide esprintar o saltar
	var bola_until := float(get_meta("bola_slow_until", 0.0))
	if bola_until > 0.0 and Time.get_unix_time_from_system() < bola_until:
		speed *= 0.25
		is_sprinting = false
		if not is_prone and not is_sitting:
			is_crouching = true
	return speed

func _on_open_deck() -> bool:
	return _boat_standing and is_instance_valid(rowing_boat) and rowing_boat.has_method("can_run_on_deck") \
		and rowing_boat.can_run_on_deck() and not rowing_boat.is_sleeping_aboard(rowing_boat.local_peer())

func set_client_frame_profiler(profiler: Node) -> void:
	_client_frame_profiler = profiler

func _start_jump(force: float) -> void:
	velocity.y = force
	stats.energy = maxf(0.0, stats.energy - jump_stamina_cost)
	stats.changed.emit()
	is_jumping = true
	_jump_apex = false
	_jump_animation_timer = 1.2
	_is_falling_from_height = true
	_fall_height = global_position.y
	_max_fall_height = global_position.y

## Called only after the boat authority has released this sailor.
func begin_water_exit(origin: Vector3, drift: Vector3, push: Vector3, jump: bool) -> void:
	if is_puppet or is_dead or is_instance_valid(rowing_boat):
		return
	global_position = origin
	velocity = drift
	_overboard_velocity = drift + push
	is_crouching = false
	_update_crouch_collision()
	if jump:
		_start_jump(RAIL_JUMP_FORCE)
	else:
		_is_falling_from_height = true
		_max_fall_height = origin.y
		_fall_height = origin.y

func _physics_process(delta: float) -> void:
	var profiler := _client_frame_profiler
	var profile_started := Time.get_ticks_usec() if profiler != null else 0
	_physics_process_impl(delta)
	if profiler != null:
		profiler.record_section("player.physics_process", profile_started)

func _physics_process_impl(delta: float) -> void:
	if is_puppet:
		return
	_pain_sound_timer = max(0.0, _pain_sound_timer - delta)
	_attack_cooldown = max(0.0, _attack_cooldown - delta)
	_shoot_cooldown = max(0.0, _shoot_cooldown - delta)
	var headless_run := DisplayServer.get_name() == "headless"
	var lmb_live := _optics == null and not headless_run and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not _aerial_camera and not _building_busy()
	if _fire_button_held and (is_dead or _is_reloading or not _held_is_m4() or (not headless_run and not lmb_live)):
		_fire_button_held = false
	if (_fire_button_held or (lmb_live and _held_is_m4() and not is_dead and not _is_reloading)) and _held_is_m4() and _shoot_cooldown <= 0.0:
		_fire_button_held = true
		_shoot_rifle()
	# Gradually wear equipped clothing (faster when moving, slower when sleeping)
	if not is_dead and inventory != null:
		var wear_rate := 1.0
		if is_sleeping:
			wear_rate = 0.3
		if is_moving:
			wear_rate = 2.5
		if is_sprinting:
			wear_rate = 4.0
		_clothing_wear_timer += delta * wear_rate
		if _clothing_wear_timer >= 60.0:
			_clothing_wear_timer = 0.0
			var _broken_indices: Array = []
			for i in range(inventory.items.size()):
				var item = inventory.items[i]
				if item != null and item.item_type == "clothing" and item.has_method("reduce_durability"):
					var is_equipped := false
					for slot_val in _equipped_slots.values():
						if str(slot_val) == item.item_name:
							is_equipped = true
							break
					if is_equipped:
						var wear_amount := 0.30 if (item.item_name in GameConst.PELT_FUR_ITEMS or item.item_name == "Tocado de piel animal") else 1.0
						item.reduce_durability(wear_amount)
						if item.is_broken():
							notice.emit(GameLang.t("%s se ha deteriorado y ya no sirve.", "%s has degraded and is no longer usable.") % item.item_name)
							_broken_indices.append(i)
			# Drop and remove broken clothing from highest index to lowest
			if not _broken_indices.is_empty():
				for idx in range(_broken_indices.size() - 1, -1, -1):
					var i_broken: int = _broken_indices[idx]
					var broken_item = inventory.items[i_broken]
					var broken_name := str(broken_item.item_name)
					unequip_clothing(broken_name)
					var drop_pos := global_position + (global_transform.basis * Vector3.FORWARD * 0.8)
					drop_pos.y = global_position.y
					var drop_color := get_current_clothing_color(broken_name)
					set_meta("last_dropped_pelt", str(broken_item.get_meta("pelt_species", "")))
					item_dropped.emit(broken_name, "clothing", float(broken_item.weight), 1, float(broken_item.use_value), drop_pos, drop_color, true, 0.0)
					inventory.remove_index(i_broken, 1)
				# After losing clothing, capacity is reduced — drop items that no longer fit
				_recalculate_carry_capacity()
				while inventory.get_stored_count() > inventory.max_slots:
					var drop_idx := -1
					for k in range(inventory.items.size() - 1, -1, -1):
						if not InventoryScript.is_equipment_item(inventory.items[k]):
							drop_idx = k
							break
					if drop_idx < 0:
						break
					var overflow_item = inventory.items[drop_idx]
					var overflow_pos := global_position + (global_transform.basis * Vector3.FORWARD * 0.8) + Vector3(randf_range(-0.5, 0.5), 0, randf_range(-0.5, 0.5))
					overflow_pos.y = global_position.y
					if overflow_item != null:
						notice.emit(GameLang.t("Has perdido %s al romperse la ropa.", "You lost %s when the clothing broke.") % overflow_item.item_name)
						set_meta("last_dropped_wetness", float(overflow_item.wetness))
						set_meta("last_dropped_pelt", str(overflow_item.get_meta("pelt_species", "")))
						item_dropped.emit(str(overflow_item.item_name), str(overflow_item.item_type), float(overflow_item.weight), int(overflow_item.quantity), float(overflow_item.use_value), overflow_pos, Color(0, 0, 0, 0), false, float(overflow_item.spoilage))
					inventory.remove_index(drop_idx)
				while inventory.get_total_weight() > inventory.max_weight and inventory.get_stored_count() > 0:
					var drop_idx2 := -1
					for k2 in range(inventory.items.size() - 1, -1, -1):
						if not InventoryScript.is_equipment_item(inventory.items[k2]):
							drop_idx2 = k2
							break
					if drop_idx2 < 0:
						break
					var overflow_item2 = inventory.items[drop_idx2]
					var overflow_pos2 := global_position + (global_transform.basis * Vector3.FORWARD * 0.8) + Vector3(randf_range(-0.5, 0.5), 0, randf_range(-0.5, 0.5))
					overflow_pos2.y = global_position.y
					if overflow_item2 != null:
						notice.emit(GameLang.t("Has perdido %s al romperse la ropa.", "You lost %s when the clothing broke.") % overflow_item2.item_name)
						set_meta("last_dropped_wetness", float(overflow_item2.wetness))
						set_meta("last_dropped_pelt", str(overflow_item2.get_meta("pelt_species", "")))
						item_dropped.emit(str(overflow_item2.item_name), str(overflow_item2.item_type), float(overflow_item2.weight), int(overflow_item2.quantity), float(overflow_item2.use_value), overflow_pos2, Color(0, 0, 0, 0), false, float(overflow_item2.spoilage))
					inventory.items.remove_at(drop_idx2)
				if held_index >= inventory.items.size():
					held_index = max(0, inventory.items.size() - 1)
				_sync_held_item()
				inventory.changed.emit()
	if is_dead:
		is_sprinting = false
		is_crouching = false
		velocity.x = 0.0
		velocity.z = 0.0
		if not is_on_floor():
			velocity.y -= _gravity * delta
		else:
			velocity.y = 0.0
		move_and_slide()
		_update_death_pose(delta)
		_update_backpack_socket()
		_update_hand_socket()
		_update_torch_hand_socket()
		_update_drink_hand_socket()
		_update_head_worn_items()
		return
	if is_instance_valid(rowing_boat):
		velocity = Vector3.ZERO
		_deck_walk_speed = 0.0
		var open_deck := _on_open_deck()
		if not open_deck or is_sleeping:
			is_sprinting = false
		# Aboard, depth is zero but wet garments still need to dry.
		_update_water_state(delta)
		_is_swimming = false
		if is_sleeping:
			is_rowing = false
			is_moving = false
			var camper_bunk: bool = _flight_view!=null and rowing_boat.vehicle_kind=="van" and rowing_boat.is_sleeping_aboard(rowing_boat.local_peer())
			stats.do_sleep(delta, is_sleeping_on_bed or camper_bunk)
			if _sleep_recovery_needed and stats.sleep >= stats.max_stat and stats.energy >= stats.max_stat:
				stop_sleep()
				notice.emit(GameLang.t("Has dormido. Te sientes descansado.", "You slept. You feel rested."))
			_boat_prompt_timer = maxf(0.0, _boat_prompt_timer - delta)
			_update_interaction_prompt()
			_update_flashlight(delta)
			_update_torch(delta)
			_update_backpack_socket()
			_update_hand_socket()
			_update_torch_hand_socket()
			_update_drink_hand_socket()
			_update_head_worn_items()
			return
		if _boat_standing:
			is_rowing = false
			var low_headroom: bool = rowing_boat.has_method("boat_local_requires_crouch") and rowing_boat.boat_local_requires_crouch(_boat_local_offset)
			if low_headroom:
				_boat_forced_crouch = true
				is_crouching = true
			elif _boat_forced_crouch:
				_boat_forced_crouch = false
				is_crouching = false
			elif _optics == null and Input.is_action_just_pressed("crouch"):
				is_crouching = not is_crouching
			_update_crouch_collision()
			var boat_move := _boat_movement_input()
			_sit_cooldown = maxf(0.0, _sit_cooldown - delta)
			if is_sitting or is_prone:
				if _sit_cooldown <= 0.0 and boat_move.length() > .1:
					is_sitting = false
					is_prone = false
				else:
					boat_move = Vector2.ZERO
			is_moving = boat_move.length_squared() > 0.001
			var boat_speed := .85 if is_crouching else BOAT_WALK_SPEED
			if open_deck:
				var steps := Input.get_vector("move_left", "move_right", "move_forward", "move_back") if is_moving else Vector2.ZERO
				boat_speed = _hampered_pace(_walking_pace(steps, delta, true))
			var desired_offset := Vector2(
				_boat_local_offset.x + boat_move.x * boat_speed * delta,
				_boat_local_offset.y + boat_move.y * boat_speed * delta)
			# Keep the previous sole as well as X/Z: several decks may overlap.
			var feet := Vector3(_boat_local_offset.x, _boat_local_height, _boat_local_offset.y)
			feet = rowing_boat.step_on_deck(feet, desired_offset)
			# A moving hull is not a stride. Measure only the accepted deck travel.
			_deck_walk_speed = _boat_local_offset.distance_to(Vector2(feet.x, feet.z)) / maxf(delta, .0001)
			is_moving = _deck_walk_speed > .15
			_boat_local_offset = Vector2(feet.x, feet.z)
			_boat_local_height = feet.y
			global_position = rowing_boat.to_global(feet)
			# Only the openings beside the stern light lack lifelines. Require
			# continued outward input, not a stray diagonal step along the rail.
			if boat_move.y < -.6 and rowing_boat.has_method("open_transom") and rowing_boat.open_transom(_boat_local_offset):
				_transom_step_time += delta
				if _transom_step_time >= .25:
					_transom_step_time = -.5
					rowing_boat.deck_command("step_off")
					return
			else:
				_transom_step_time = 0.0
			var facing := rowing_boat.global_basis * Vector3(-sin(_rowing_view_yaw), 0.0, -cos(_rowing_view_yaw))
			if not is_moving and not _is_aiming and rowing_boat.has_method("station_target"):
				var station: Vector3 = rowing_boat.station_target()
				if station.is_finite():
					facing = rowing_boat.to_global(station) - global_position
			rotation.y = atan2(-facing.x, -facing.z)
			if _is_aiming:
				_update_walk_motion(delta, boat_move.length())
			else:
				_update_third_person_animation(is_moving, delta)
			_update_rod_visual_overlay()
		else:
			# Remar exige como caminar: el occupante no se desplaza pero si trabaja.
			is_moving = false
			is_rowing = bool(rowing_boat.get("rowing"))
		_boat_prompt_timer = maxf(0.0, _boat_prompt_timer - delta)
		_update_interaction_prompt()
		_update_flashlight(delta)
		_update_torch(delta)
		_update_backpack_socket()
		_update_hand_socket()
		_update_torch_hand_socket()
		_update_drink_hand_socket()
		_update_head_worn_items()
		return
	if is_sleeping:
		velocity.x = 0.0
		velocity.z = 0.0
		if is_sleeping_on_bed:
			velocity = Vector3.ZERO
			global_position = _bed_sleep_position
		else:
			if not is_on_floor():
				velocity.y -= _gravity * delta
			else:
				velocity.y = 0.0
			move_and_slide()
		stats.do_sleep(delta, is_sleeping_on_bed)
		if (_sleep_recovery_needed or not _bed_aisle.is_finite()) and stats.sleep >= stats.max_stat and stats.energy >= stats.max_stat:
			stop_sleep()
			notice.emit(GameLang.t("Has dormido. Te sientes descansado.", "You slept. You feel rested."))
			return
		_update_backpack_socket()
		_update_hand_socket()
		_update_torch_hand_socket()
		_update_drink_hand_socket()
		_update_head_worn_items()
		_update_interaction_prompt()
		if _bed_aisle.is_finite():
			return
		# Align sleeping model vertically so it stays on top of bed/ground in meters
		if third_person_model != null:
			var sleep_character: Node3D = third_person_model
			var sleep_skel := _find_skeleton(sleep_character)
			if sleep_skel != null:
				sleep_skel.force_update_all_bone_transforms()
				var min_bone_offset_y := 1000000.0
				for i in range(sleep_skel.get_bone_count()):
					var bn := sleep_skel.get_bone_name(i)
					if bn.find("Foot") >= 0 or bn.find("Toe") >= 0 or bn.find("Hips") >= 0 or bn.find("Pelvis") >= 0 or bn.find("Spine") >= 0:
						var bone_world := sleep_skel.global_transform * sleep_skel.get_bone_global_pose(i).origin
						var bone_offset_y := bone_world.y - sleep_character.global_position.y
						if bone_offset_y < min_bone_offset_y:
							min_bone_offset_y = bone_offset_y
				if min_bone_offset_y < 999999.0:
					var sleep_target_y := 0.086 - min_bone_offset_y
					sleep_character.position = sleep_character.position.lerp(Vector3(0.0, sleep_target_y, 0.0), delta * 10.0)
		if camera != null:
			var sleep_cam_pos := Vector3(0.8, 1.2, 4.5)
			camera.position = camera.position.lerp(sleep_cam_pos, delta * 5.0)
			_constrain_camera_to_shelter()
			_pitch = lerp(_pitch, deg_to_rad(-12.0), delta * 5.0)
			camera.rotation.x = _pitch
		return
	# Aerial camera: freeze player movement
	if _aerial_camera:
		velocity.x = 0.0
		velocity.z = 0.0
		if not is_on_floor():
			velocity.y -= _gravity * delta
		else:
			velocity.y = 0.0
		move_and_slide()
		_update_backpack_socket()
		_update_hand_socket()
		_update_torch_hand_socket()
		_update_drink_hand_socket()
		_update_head_worn_items()
		return
	var chat_typing := _is_chat_open() or has_meta("construction_modal")
	var stationary := chat_typing or (_optics != null and _optics.fixed)
	var input_dir := Vector2.ZERO if stationary else Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var direction := (global_transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
	is_moving = input_dir.length() > 0.1 and not is_dead
	if _sit_cooldown > 0.0:
		_sit_cooldown = max(0.0, _sit_cooldown - delta)
	if is_sitting or is_prone:
		if _sit_cooldown <= 0.0 and input_dir.length() > 0.1:
			is_sitting = false
			is_prone = false
		else:
			velocity.x = 0.0
			velocity.z = 0.0
			direction = Vector3.ZERO
	if not chat_typing and _optics == null and Input.is_action_just_pressed("crouch"):
		is_crouching = not is_crouching
		_force_crouch = false
	if _force_crouch and input_dir.length() < 0.1:
		is_crouching = true
	_update_crouch_collision()
	var speed := _walking_pace(input_dir, delta, not is_jumping and is_on_floor())
	var traversal_started := Time.get_ticks_usec() if CombatProf.enabled else 0
	_update_water_state(delta)
	if CombatProf.enabled: CombatProf.mark("player.water_state", traversal_started)
	if is_in_water:
		speed = crouch_speed if is_crouching else walk_speed
		speed *= GameConst.wading_speed_factor(_water_depth)
		is_sprinting = false

	speed = _hampered_pace(speed)
	if not str(get_meta("construction_tow","")).is_empty():
		is_sprinting = false
		speed = minf(speed,1.7)
	if _update_ladder_climb_physics(input_dir, delta):
		_update_walk_motion(delta, absf(_ladder_climb_speed) * 0.35)
		_update_rod_visual_overlay()
		_update_backpack_socket()
		_update_hand_socket()
		_update_torch_hand_socket()
		_update_drink_hand_socket()
		_update_head_worn_items()
		_update_third_person_animation(absf(_ladder_climb_speed) > 0.05, delta)
		return
	if _overboard_velocity.is_finite() and _is_falling_from_height and not is_in_water:
		# Rise above the wire before pushing out. Keep the boat's momentum
		# until splashdown even if the player has let go of the arrows.
		if not is_jumping or velocity.y <= RAIL_JUMP_FORCE - _gravity * RAIL_RISE_SECONDS:
			velocity.x = _overboard_velocity.x
			velocity.z = _overboard_velocity.z
	else:
		_overboard_velocity = Vector3.INF
		velocity.x = direction.x * speed
		velocity.z = direction.z * speed
	if is_jumping:
		velocity.y -= _gravity * delta
		move_and_slide()
		if not is_on_floor():
			_jump_apex = true
			_max_fall_height = max(_max_fall_height, global_position.y)
		if _jump_apex and is_on_floor() and velocity.y <= 0.0:
			is_jumping = false
			_jump_velocity = 0.0
			velocity.y = 0.0
			_jump_animation_timer = 0.0
			_jump_apex = false
			_land_after_fall()
	elif _is_swimming:
		# Flotacion: la capsula busca quedar con los pies ~1.4 m bajo la lamina,
		# pero nunca por debajo de un lecho al alcance — al vadear la costa los
		# pies se acercan al fondo y el siguiente muestreo sale del estado.
		var surface_y := _swim_surface_y()
		var feet_depth := minf(SWIM_SUBMERGED, maxf(0.05, _water_depth - 0.06))
		var dy := (surface_y - feet_depth) - global_position.y
		velocity.y = clampf(dy * 4.0, -3.5, 3.5)
		move_and_slide()
	elif not is_on_floor():
		if not _is_falling_from_height:
			_is_falling_from_height = true
			_fall_height = global_position.y
		_max_fall_height = max(_max_fall_height, global_position.y)
		velocity.y -= _gravity * delta
		move_and_slide()
		if is_on_floor():
			velocity.y = 0.0
			_land_after_fall()
	else:
		velocity.y = -1.0
		move_and_slide()
		velocity.y = 0.0

	_update_boat_push(input_dir, direction, delta)
	_update_barefoot(delta)
	traversal_started = Time.get_ticks_usec() if CombatProf.enabled else 0
	_update_walk_motion(delta, input_dir.length())
	if CombatProf.enabled: CombatProf.mark("player.walk_camera", traversal_started)
	_update_rod_visual_overlay()
	_interaction_prompt_timer += delta
	if _interaction_prompt_timer >= 0.1:
		_interaction_prompt_timer = 0.0
		traversal_started = Time.get_ticks_usec() if CombatProf.enabled else 0
		_update_interaction_prompt()
		if CombatProf.enabled: CombatProf.mark("player.interaction_prompt", traversal_started)
	_update_flashlight(delta)
	_update_torch(delta)
	_update_backpack_socket()
	_update_hand_socket()
	_update_torch_hand_socket()
	_update_drink_hand_socket()
	_update_head_worn_items()

#endregion


#region SOCKETS Y ACCESORIOS (mochila, manos, cabeza)
func _bind_backpack_socket() -> void:
	if _spine_skeleton == null or _spine_bone_idx < 0:
		return
	var skeleton_local := third_person_model.global_transform.affine_inverse() * _spine_skeleton.global_transform
	var rest_basis := skeleton_local.basis * _spine_skeleton.get_bone_global_rest(_spine_bone_idx).basis
	_backpack_rest_basis_inverse = rest_basis.orthonormalized().inverse()
	if not _spine_skeleton.skeleton_updated.is_connected(_update_backpack_socket):
		_spine_skeleton.skeleton_updated.connect(_update_backpack_socket)
	_update_backpack_socket()

func _update_backpack_socket() -> void:
	if _spine_skeleton == null or _spine_bone_idx < 0 or third_person_back_item_root == null:
		return
	if not is_instance_valid(_spine_skeleton) or not is_instance_valid(third_person_back_item_root):
		return
	var bone_pose := _spine_skeleton.get_bone_global_pose(_spine_bone_idx)
	var skel_global := _spine_skeleton.global_transform
	var bone_world := skel_global * bone_pose
	var local_to_model := third_person_model.global_transform.affine_inverse()
	var bone_local := local_to_model * bone_world
	var orientation := bone_local.basis.orthonormalized() * _backpack_rest_basis_inverse
	third_person_back_item_root.transform = Transform3D(orientation, bone_local.origin + orientation * _backpack_rest_pos)

var _hand_socket_offset := Vector3(0.10, 0.0, 0.0)
var _generic_hand_grip := false
var _hand_grip_curl := 1.0
var _hand_grip_adjustment := Vector3.ZERO
var _grip_modifier: SkeletonModifier3D
var _processing_held_grip := false

var _cached_palm_length := -1.0
var _cached_palm_skel: Skeleton3D = null

func _palm_grip_offset() -> Vector3:
	if _food_grip != null:
		return _food_grip.offset
	if _cached_palm_skel == _hand_skeleton and _cached_palm_length > 0.0:
		return Vector3(0.0, _cached_palm_length * 0.92, _cached_palm_length * 0.28) + _hand_grip_adjustment
	# Measure the actual imported rig rather than assuming centimetres/metres.
	var middle := -1
	for prefix in ["mixamorig:", "mixamorig_", ""]:
		middle = _hand_skeleton.find_bone(prefix + "RightHandMiddle1")
		if middle >= 0:
			break
	if middle < 0:
		return Vector3(0.0, 0.08, 0.025)
	var wrist := _hand_skeleton.get_bone_global_rest(_hand_bone_idx)
	var knuckle := wrist.affine_inverse() * _hand_skeleton.get_bone_global_rest(middle).origin
	var model_basis := third_person_model.global_basis.inverse() * _hand_skeleton.global_basis * wrist.basis
	var palm_length := (model_basis * knuckle).length()
	_cached_palm_skel = _hand_skeleton
	_cached_palm_length = palm_length
	return Vector3(0.0, palm_length * 0.92, palm_length * 0.28) + _hand_grip_adjustment

func _fit_held_prop_to_palm(item) -> void:
	_generic_hand_grip = false
	_food_grip = null
	_hand_grip_curl = 1.0
	_hand_grip_adjustment = Vector3.ZERO
	if item == null or third_person_hand_item_root == null:
		return
	var item_name := str(item.item_name)
	var item_type := str(item.item_type)
	# These actions carry their own authored hand/weapon animation; a torch
	# picked off the ground temporarily rides in third_person_hand_item_root.
	if item_type in ["weapon_rifle", "weapon_bow", "tool_fishing", "tool_spear"] or item_name in ["Arco de madera", "Arco reforzado", "Lanza", "Lanza de hueso", "Palo afilado"]:
		return
	if item_type == "tool_torch" and third_person_hand_item_root.get_child_count() == 0:
		return
	if third_person_hand_item_root.get_child_count() == 0:
		return
	_generic_hand_grip = true
	var long_tool := item_type in ["tool_axe", "tool_hoe", "tool_shovel", "tool_hammer", "tool_pickaxe", "tool_spear", "tool_torch", "weapon"] or item_name in ["Hacha", "Hacha de piedra", "Pala", "Pico", "Martillo", "Palo", "Palo afilado", "Madera", "Tronco", "Ramas", "Carne ensartada", "Pez ensartado", "Carne asada en palo"]
	var pivot := Node3D.new()
	pivot.name = "PalmGripVisual"
	for child in third_person_hand_item_root.get_children():
		third_person_hand_item_root.remove_child(child)
		pivot.add_child(child)
		if (long_tool or item_type == "backpack") and child is Node3D:
			child.rotation = Vector3.ZERO
	third_person_hand_item_root.add_child(pivot)
	var bounds := _hierarchy_local_aabb(pivot)
	if bounds.size.length_squared() < 0.000001:
		return
	var model_scale := third_person_model.scale.x if third_person_model != null and third_person_model.scale.x > 0.01 else MIXAMO_CHARACTER_SCALE
	if item_type == FieldOptics.TYPE:
		# The scan is already in world metres. Grip one barrel, leaving the
		# bridge and the other barrel outside the fist.
		pivot.basis = Basis(Vector3.UP, PI*.5).scaled(Vector3.ONE/model_scale)
		pivot.position = -(pivot.basis * (bounds.get_center() + Vector3.RIGHT*.074))
		_hand_grip_curl = .70
		return
	var ground_size := Vector3.ZERO
	if item is Object and item.has_meta("_ground_aabb_size"):
		ground_size = item.get_meta("_ground_aabb_size")
	var ground_extent := maxf(ground_size.x, maxf(ground_size.y, ground_size.z))
	# Backpacks hang from their top carry strap (+Y of the mesh -> -Y of the
	# right hand, so -Y of the pack hangs downward from the fingers) at real
	# ground/worn height instead of shrinking into the palm.
	if item_type == "backpack":
		var bp_height := clampf(ground_size.y, 0.58, 0.88) if ground_size.y > 0.20 else (0.74 if item_name == "Mochila militar" else 0.82)
		pivot.basis = Basis(Vector3.RIGHT, PI)
		pivot.scale = Vector3.ONE * ((bp_height / model_scale) / maxf(bounds.size.y, 0.001))
		var top_handle := Vector3(bounds.get_center().x, bounds.position.y + bounds.size.y * 0.92, bounds.get_center().z)
		pivot.position = -(pivot.basis * top_handle) + Vector3(0.0, 0.0, -0.09)
		_hand_grip_curl = 0.72
		return
	if item_name == "Botas militares":
		# Grip both inner collars. The longest axis is the sole, not a
		# hanging edge like the folded garments below.
		var height := ground_size.y if ground_size.y > 0.0 else bounds.size.y * MilitaryBoots.PICKUP_SCALE
		pivot.basis = Basis(Vector3.RIGHT, PI)
		pivot.scale = Vector3.ONE * (height / (model_scale * maxf(bounds.size.y, 0.001)))
		var collars := bounds.position + bounds.size * Vector3(.5, .86, .2)
		pivot.position = -(pivot.basis * collars)
		_hand_grip_curl = 0.68
		return
	var is_hanging_bundle := item_type == "clothing" or item_name.begins_with("Piel de ") or item_name == "Tela de camuflaje"
	if is_hanging_bundle:
		var bundle_extent := 0.72
		if item_type == "clothing":
			var slot := str(CLOTHING_SLOTS.get(item_name, ""))
			if item_name == "Tocado de piel animal":
				bundle_extent = 0.68
			elif slot in ["head", "face", "hands", "feet"]:
				bundle_extent = 0.38
			elif slot == "chaleco":
				bundle_extent = 0.58
			else:
				bundle_extent = 0.76
		elif item_name == "Tela de camuflaje":
			bundle_extent = 0.68
		if ground_extent > 0.15:
			# Standing T-pose garments span >1.5 m across outstretched sleeves and
			# paired shoes span hip width; cap per slot so they drape naturally.
			var slot_cap := 0.44 if str(CLOTHING_SLOTS.get(item_name, "")) in ["head", "face", "hands", "feet"] and item_name != "Tocado de piel animal" else 0.84
			bundle_extent = clampf(ground_extent, 0.34, slot_cap)
		var b_axis := bounds.size.max_axis_index()
		var b_dir := Vector3.ZERO
		b_dir[b_axis] = 1.0
		pivot.quaternion = Quaternion(b_dir, Vector3.UP)
		pivot.scale = Vector3.ONE * ((bundle_extent / model_scale) / maxf(bounds.size[b_axis], 0.001))
		var edge_anchor := bounds.get_center()
		edge_anchor[b_axis] = bounds.position[b_axis] + bounds.size[b_axis] * 0.16
		pivot.position = -(pivot.basis * edge_anchor) + Vector3(0.0, 0.0, -0.05)
		_hand_grip_curl = 0.68
		return
	var axis := bounds.size.max_axis_index()
	if item_name.begins_with("Lata de "):
		axis = Vector3.AXIS_Y
	var direction := Vector3.ZERO
	# Offer the broad end of a fig or fish to the mouth, not its stem or tail.
	var reverse_handle := item_name in ["Pala", "Higo", "Pez crudo", "Pez cocinado"]
	direction[axis] = -1.0 if reverse_handle else 1.0
	# Handles run across the palm; fingers wrap around their cross-section.
	pivot.quaternion = Quaternion(direction, Vector3.RIGHT)
	var world_extent := 0.24
	if long_tool:
		world_extent = 0.64 if item_type != "weapon" else 0.36
		if item_type == "food": world_extent = 0.44
		match item_name:
			"Cuchillo", "Cuchillo de piedra", "Cuchillo de hueso":
				world_extent = 0.42
			"Martillo":
				world_extent = 0.36
			"Pico":
				world_extent = 0.92
			"Azada":
				world_extent = 1.15
			"Azada de piedra":
				world_extent = 0.92
			"Pala":
				world_extent = 1.48
			"Tronco":
				world_extent = 0.84
			"Palo", "Madera", "Ramas":
				world_extent = 1.05
			"Antorcha":
				world_extent = 0.72
	elif item_type in ["resource", "material"]:
		if item_name == "Piedra":
			world_extent = 0.28
		elif item_name == "Trapos":
			world_extent = 0.32
		else:
			world_extent = 0.22
	elif item_type == "tool_matches":
		world_extent = 0.18
		_hand_grip_curl = 0.8
		_hand_grip_adjustment = Vector3(0, 0.015, 0.025)
	elif item_type == "medical":
		world_extent = 0.18
	elif item_type == "battery":
		world_extent = 0.09
	elif item_type == "ammo":
		world_extent = 0.20
	if item_name == Coast.SAMPLE:
		world_extent = Shotgun.LENGTH
	if item_name.begins_with("Lata de "):
		world_extent = 0.19
		_hand_grip_curl = 0.85
	elif item_type == "water" or item_name == "Botella de plastico":
		world_extent = 0.34
	elif item_name == "Pez crudo":
		world_extent = GameConst.CATCH_LENGTH
	elif item_name in ["Naranja", "Higo", "Bayas", "Bayas silvestres", "Moras"] or item_name.begins_with("Seta"):
		world_extent = 0.16
	if ground_extent > 0.08 and not long_tool and item_type not in ["medical", "tool_matches", "battery", "ammo"]:
		world_extent = clampf(ground_extent, world_extent * 0.85, world_extent * 1.20)
	pivot.scale = Vector3.ONE * ((world_extent / model_scale) / maxf(bounds.size[axis], 0.0001))
	var anchor := bounds.get_center()
	if long_tool:
		# Grip the skewer just below the food. Holding it by the end forces
		# a fully extended elbow and a right angle at the wrist when crouched.
		var fraction := .5 if item_type == "food" else (.78 if reverse_handle else .22)
		anchor[axis] = bounds.position[axis] + bounds.size[axis] * fraction
		anchor = _held_handle_center(pivot, axis, anchor, bounds.size[axis] * 0.10)
	if item_name == "Piedra afilada":
		# Bifaz: los dos filos miran al frente/atrás de la palma y el talón
		# redondeado queda dentro del puño en vez de la piedra entera.
		pivot.rotate_object_local(Vector3.UP, PI * 0.5)
		anchor = Vector3(bounds.get_center().x, bounds.position.y + bounds.size.y * 0.30, bounds.get_center().z)
	pivot.position = -(pivot.basis * anchor)
	if item_type == "food" and is_instance_valid(_hand_skeleton) and _hand_bone_idx >= 0:
		# Measure along the palm; the can rim is higher than the edge of a
		# piece of fruit, and the fish's fins sit above the edible centre.
		var size := (pivot.basis * bounds.size).abs()
		var radius := .022 if long_tool else clampf((size.y + size.z) * .25, .04, .128)
		var bite_height := radius * (.9 if item_name.begins_with("Lata de ") else .40)
		if item_name.begins_with("Pez") and not long_tool:
			bite_height = 0.0
		_food_grip = ConsumptionPose.new(self, false, size.x * (.48 if long_tool else .45), radius, bite_height)
	if item_name == "Pala":
		pivot.set_meta("dig_support", Vector3((world_extent / model_scale) * 0.42, 0.0, 0.0))

func _held_handle_center(root: Node3D, axis: int, fallback: Vector3, tolerance: float) -> Vector3:
	# A blade/head makes the full AABB off-centre. Locate the handle section.
	# Shared rest arrays avoid a GPU readback each time a survivor picks it up.
	var total := Vector3.ZERO
	var count := 0
	var pending: Array = []
	for child in root.get_children():
		if child is Node3D:
			pending.append([child, child.transform])
	while not pending.is_empty():
		var entry: Array = pending.pop_back()
		var node: Node3D = entry[0]
		var transform: Transform3D = entry[1]
		if node is MeshInstance3D and node.mesh != null:
			for arrays: Array in preload("res://scripts/HeadwearFit.gd")._surface_arrays(node.mesh):
				if arrays.is_empty():
					continue
				for vertex in arrays[Mesh.ARRAY_VERTEX]:
					var point: Vector3 = transform * vertex
					if absf(point[axis] - fallback[axis]) <= tolerance:
						total += point
						count += 1
		for child in node.get_children():
			if child is Node3D:
				pending.append([child, transform * child.transform])
	if count == 0:
		return fallback
	var center := total / count
	center[axis] = fallback[axis]
	return center

var _head_worn_rel: Dictionary = {}
var _head_socket_signal_skeleton: Skeleton3D = null

func _bind_headwear_socket_signal() -> void:
	if _head_skeleton == null or _head_bone_idx < 0:
		return
	if _head_socket_signal_skeleton == _head_skeleton and _head_skeleton.skeleton_updated.is_connected(_on_head_skeleton_updated):
		return
	if is_instance_valid(_head_socket_signal_skeleton) and _head_socket_signal_skeleton.skeleton_updated.is_connected(_on_head_skeleton_updated):
		_head_socket_signal_skeleton.skeleton_updated.disconnect(_on_head_skeleton_updated)
	_head_socket_signal_skeleton = _head_skeleton
	if not _head_skeleton.skeleton_updated.is_connected(_on_head_skeleton_updated):
		_head_skeleton.skeleton_updated.connect(_on_head_skeleton_updated)

func _on_head_skeleton_updated() -> void:
	_update_head_worn_items()

func _on_third_person_mixer_applied() -> void:
	_align_road_footing()
	_aim_pitch_saved_rotations.clear()
	if not _m4_saved_left_arm_poses.is_empty() and is_instance_valid(_ik_skel):
		for entry in _m4_saved_left_arm_poses:
			var b_idx: int = entry[0]
			var rest := _ik_skel.get_bone_rest(b_idx)
			_ik_skel.set_bone_pose_position(b_idx, rest.origin)
			_ik_skel.set_bone_pose_scale(b_idx, rest.basis.get_scale())
		_m4_saved_left_arm_poses.clear()
	_restore_grip_origins()
	if _has_rifle:
		_update_rifle_visuals(0.0)

var _spear_world_dir := Vector3(0.0, 0.0, -1.0)
var _spear_grip_shift := 0.20
var _spear_bone_cache: Dictionary = {}
var _spear_bone_cache_skel: Skeleton3D = null

func _find_spear_bone(skel: Skeleton3D, bare_name: String) -> int:
	if _spear_bone_cache_skel != skel:
		_spear_bone_cache.clear()
		_spear_bone_cache_skel = skel
	if _spear_bone_cache.has(bare_name):
		return int(_spear_bone_cache[bare_name])
	for prefix in ["mixamorig:", "mixamorig_", ""]:
		var idx := skel.find_bone(prefix + bare_name)
		if idx >= 0:
			_spear_bone_cache[bare_name] = idx
			return idx
	_spear_bone_cache[bare_name] = -1
	return -1

func _save_bone_pose_once(skel: Skeleton3D, b_idx: int) -> void:
	if b_idx >= 0 and not _aim_pitch_saved_rotations.has(b_idx):
		_aim_pitch_saved_rotations[b_idx] = skel.get_bone_pose(b_idx)

func _restore_aim_pitch_pose(skel: Skeleton3D = null) -> void:
	var target_skel: Skeleton3D = skel if skel != null else _hand_skeleton
	if target_skel == null or not is_instance_valid(target_skel) or _aim_pitch_saved_rotations.is_empty():
		_aim_pitch_saved_rotations.clear()
		return
	for b_idx in _aim_pitch_saved_rotations:
		var val = _aim_pitch_saved_rotations[b_idx]
		if val is Transform3D:
			target_skel.set_bone_pose(int(b_idx), val)
		elif val is Quaternion:
			target_skel.set_bone_pose_rotation(int(b_idx), val)
	_aim_pitch_saved_rotations.clear()
	target_skel.force_update_all_bone_transforms()

func _apply_aim_pitch_pose(skel: Skeleton3D = null) -> void:
	var target_skel: Skeleton3D = skel if skel != null else _hand_skeleton
	if _ground_gesture != null:
		_restore_aim_pitch_pose(target_skel)
		return
	# When HeldGripModifier is active on a rendered viewport, only the modifier
	# may tilt the torso; otherwise _physics_process writes into the base pose
	# before the modifier runs and the lean accumulates every frame.
	if DisplayServer.get_name() != "headless" and target_skel == _hand_skeleton and is_instance_valid(_grip_modifier) and _grip_modifier.active and not _processing_held_grip:
		return
	if is_dead or is_sleeping or _applying_aim_pitch or target_skel == null or not is_instance_valid(target_skel):
		return
	_applying_aim_pitch = true
	_restore_aim_pitch_pose(target_skel)
	var cur_anim: String = third_person_animation_player.current_animation if third_person_animation_player != null else ""
	if cur_anim.is_empty() and third_person_animation_player != null:
		cur_anim = third_person_animation_player.assigned_animation
	var held = get_held_item()
	var held_name := str(held.item_name) if held != null else _puppet_held
	var holding_spear: bool = held_name in ["Lanza", "Lanza de hueso", "Palo afilado"]
	var holding_bow: bool = _ground_gesture == null and (_has_bow_equipped() or _puppet_held in ["Arco de madera", "Arco reforzado"])
	var bow_active: bool = holding_bow and (_is_aiming or _bow_release_item != null or (not cur_anim.is_empty() and cur_anim in [_bow_aim_idle_animation, _bow_aim_walk_animation, _bow_shoot_animation]))
	var throw_active: bool = _throw_aim_hold or _throw_charging or _throw_release_item != null or (_has_throwable_weapon_equipped() and _is_aiming) or (is_puppet and holding_spear and (_is_aiming or _puppet_anim == "throw"))
	var m4_active := _m4_camera_ready() and not _is_aiming
	if not bow_active and not throw_active and not holding_spear and not m4_active:
		_applying_aim_pitch = false
		return
	if bow_active or throw_active or m4_active:
		if holding_spear and throw_active:
			for s_name in ["Spine", "Spine1", "Spine2"]:
				var sb_idx := _find_spear_bone(target_skel, s_name)
				if sb_idx >= 0:
					_save_bone_pose_once(target_skel, sb_idx)
					target_skel.set_bone_pose_rotation(sb_idx, target_skel.get_bone_rest(sb_idx).basis.get_rotation_quaternion())
			target_skel.force_update_all_bone_transforms()
		var aim_pitch := _pitch
		if not is_puppet and is_instance_valid(camera) and not m4_active:
			aim_pitch = camera.rotation.x
		var walking_bow := bow_active and not _bow_aim_walk_animation.is_empty() and cur_anim == _bow_aim_walk_animation
		if holding_spear and throw_active:
			aim_pitch *= 0.45
		aim_pitch = clampf(aim_pitch, deg_to_rad(-72.0), deg_to_rad(72.0))
		var aim_yaw := deg_to_rad(-8.6 if walking_bow else -5.4) if bow_active else 0.0
		if holding_spear and throw_active:
			var rel_p := _throw_visual_release_phase()
			aim_yaw = deg_to_rad(lerpf(-18.0, 12.0, rel_p))
		if absf(aim_pitch) >= 0.001 or absf(aim_yaw) >= 0.001:
			var skel_inv_basis := target_skel.global_transform.basis.orthonormalized().inverse()
			var skel_right := (skel_inv_basis * global_basis.x.normalized()).normalized()
			var skel_up := (skel_inv_basis * global_basis.y.normalized()).normalized()
			if skel_right.length_squared() < 0.001:
				skel_right = Vector3.LEFT
			if skel_up.length_squared() < 0.001:
				skel_up = Vector3.UP
			var weights := [["Spine", 0.28, 0.55], ["Spine1", 0.36, 0.45], ["Spine2", 0.36, 0.0]]
			for entry in weights:
				var b_idx := _find_spear_bone(target_skel, String(entry[0]))
				_save_bone_pose_once(target_skel, b_idx)
			for entry in weights:
				var b_idx := _find_spear_bone(target_skel, String(entry[0]))
				if b_idx < 0:
					continue
				var step_pitch: float = aim_pitch * float(entry[1])
				var step_yaw: float = aim_yaw * float(entry[2])
				var g_basis := target_skel.get_bone_global_pose(b_idx).basis.orthonormalized()
				var g_inv := g_basis.inverse()
				var cur_q := target_skel.get_bone_pose_rotation(b_idx)
				if absf(step_yaw) > 0.0005:
					var local_up := (g_inv * skel_up).normalized()
					if local_up.length_squared() > 0.001:
						cur_q = (cur_q * Quaternion(local_up, step_yaw)).normalized()
				if absf(step_pitch) > 0.0005:
					var local_right := (g_inv * skel_right).normalized()
					if local_right.length_squared() > 0.001:
						cur_q = (cur_q * Quaternion(local_right, step_pitch)).normalized()
				target_skel.set_bone_pose_rotation(b_idx, cur_q)
				target_skel.force_update_all_bone_transforms()
	if holding_spear:
		_pose_spear_in_hand(target_skel, cur_anim, throw_active)
	_applying_aim_pitch = false

func _pose_spear_arm_orthogonal(skel: Skeleton3D, ua_idx: int, fa_idx: int, hand_idx: int, upper_dir_w: Vector3, raw_lower_dir_w: Vector3, spear_dir_w: Vector3, is_left: bool = false) -> void:
	for b in [ua_idx, fa_idx, hand_idx]:
		if b >= 0:
			var rb := skel.get_bone_rest(b)
			skel.set_bone_pose_position(b, rb.origin)
			skel.set_bone_pose_scale(b, rb.basis.get_scale())
	var w2s := skel.global_transform.basis.orthonormalized().inverse()
	var upper_s := (w2s * upper_dir_w).normalized()
	var spear_s := (w2s * spear_dir_w).normalized()
	var lower_s := (w2s * raw_lower_dir_w).normalized()
	if lower_s.length_squared() < 0.01:
		lower_s = (w2s * Vector3.UP).slide(spear_s).normalized()

	var ua_pose := skel.get_bone_global_pose(ua_idx)
	var ua_rest := skel.get_bone_global_rest(ua_idx)
	var fa_rest := skel.get_bone_global_rest(fa_idx)
	var root_pos := ua_pose.origin
	var len1 := ua_rest.origin.distance_to(fa_rest.origin)
	var new_mid := root_pos + upper_s * len1
	var hinge := upper_s.cross(lower_s).normalized()
	if hinge.length_squared() < 0.05:
		hinge = upper_s.cross(spear_s).normalized()
	if not is_left:
		hinge = -hinge

	# Use the same hinge plane for both upper arm and forearm (like _solve_arm_chain)
	# so the off-axis arm mesh never separates or twists at the elbow.
	for bone in [ua_idx, fa_idx]:
		var child := fa_idx if bone == ua_idx else hand_idx
		var rest := skel.get_bone_global_rest(bone)
		var rest_dir := (skel.get_bone_global_rest(child).origin - rest.origin).normalized()
		var rest_hinge := rest.basis.z.slide(rest_dir).normalized()
		if rest_hinge.length_squared() < 0.25:
			rest_hinge = rest.basis.y.slide(rest_dir).normalized()
		var desired_dir := upper_s if bone == ua_idx else lower_s
		var rot := _anatomical_frame(desired_dir, hinge) * _anatomical_frame(rest_dir, rest_hinge).inverse()
		var b_scale := rest.basis.get_scale()
		skel.set_bone_global_pose(bone, Transform3D((rot * rest.basis).orthonormalized().scaled_local(b_scale), root_pos if bone == ua_idx else new_mid))

	# Keep the hand at its exact rest pose relative to the forearm so the wrist
	# mesh seam never separates, and curl the fingers around the spear shaft.
	skel.set_bone_pose(hand_idx, skel.get_bone_rest(hand_idx))
	if not is_left:
		_close_bow_fingers(hand_idx, false, skel)
	skel.force_update_all_bone_transforms()

func _pose_spear_in_hand(target_skel: Skeleton3D, cur_anim: String, throw_active: bool) -> void:
	var rua_idx := _find_spear_bone(target_skel, "RightArm")
	var rfa_idx := _find_spear_bone(target_skel, "RightForeArm")
	var rh_idx := _hand_bone_idx if (_hand_bone_idx >= 0 and target_skel == _hand_skeleton) else _find_spear_bone(target_skel, "RightHand")
	if rua_idx < 0 or rfa_idx < 0 or rh_idx < 0:
		return
	var rsh_idx := _find_spear_bone(target_skel, "RightShoulder")
	var lsh_idx := _find_spear_bone(target_skel, "LeftShoulder")
	var lua_idx := _find_spear_bone(target_skel, "LeftArm")
	var lfa_idx := _find_spear_bone(target_skel, "LeftForeArm")
	var lh_idx := _left_hand_bone_idx if (_left_hand_bone_idx >= 0 and target_skel == _hand_skeleton) else _find_spear_bone(target_skel, "LeftHand")
	var neck_idx := _find_spear_bone(target_skel, "Neck")
	var head_idx := _find_spear_bone(target_skel, "Head")
	for b_idx in [rsh_idx, rua_idx, rfa_idx, rh_idx, lsh_idx, lua_idx, lfa_idx, lh_idx, neck_idx, head_idx]:
		_save_bone_pose_once(target_skel, b_idx)
	var r_rig := _grip_rig_for(target_skel, rh_idx, false)
	for entry in r_rig.get("fingers", []):
		_save_bone_pose_once(target_skel, int(entry[0]))

	var fwd_w := -global_basis.z.normalized()
	var right_w := global_basis.x.normalized()
	var up_w := global_basis.y.normalized()
	var skel_xf := target_skel.global_transform

	var anim_r_sh_w := skel_xf * target_skel.get_bone_global_pose(rua_idx).origin
	var anim_r_el_w := skel_xf * target_skel.get_bone_global_pose(rfa_idx).origin
	var anim_r_hd_w := skel_xf * target_skel.get_bone_global_pose(rh_idx).origin
	var arm_len := maxf(0.35, anim_r_el_w.distance_to(anim_r_sh_w) + anim_r_hd_w.distance_to(anim_r_el_w))
	var swing_z := clampf((anim_r_hd_w - anim_r_sh_w).dot(fwd_w) / arm_len, -0.45, 0.45)
	var anim_upper_dir_w := (anim_r_el_w - anim_r_sh_w).normalized()
	if anim_upper_dir_w.length_squared() < 0.01:
		anim_upper_dir_w = (right_w * 0.25 - up_w * 0.95).normalized()

	var melee_spear := (third_person_action_timer > 0.0 or (not third_person_attack_animation.is_empty() and cur_anim == third_person_attack_animation)) and not throw_active and not third_person_attack_animation.is_empty() and cur_anim == third_person_attack_animation

	var upper_dir_w := anim_upper_dir_w
	var raw_lower_dir_w := (fwd_w * 0.86 - up_w * 0.48 + right_w * 0.06).normalized()

	if throw_active:
		for b_idx in [rsh_idx, lsh_idx, neck_idx, head_idx]:
			if b_idx >= 0:
				target_skel.set_bone_pose_rotation(b_idx, target_skel.get_bone_rest(b_idx).basis.get_rotation_quaternion())
		target_skel.force_update_all_bone_transforms()
		var aim_fwd_w := ((-global_basis.z).rotated(right_w, _pitch)).normalized()
		if _throw_release_item != null:
			var r_sh_now := skel_xf * target_skel.get_bone_global_pose(rua_idx).origin
			var to_tgt := _throw_release_target - (r_sh_now + right_w * 0.18 + up_w * 0.10)
			if to_tgt.length_squared() > 0.01:
				aim_fwd_w = to_tgt.normalized()
		_spear_world_dir = aim_fwd_w
		_spear_grip_shift = 0.22
		# Counterbalance / guard left arm in front of the chest with relaxed fingers
		if lua_idx >= 0 and lfa_idx >= 0 and lh_idx >= 0:
			var l_upper_w := (-right_w * 0.32 - up_w * 0.88 + aim_fwd_w * 0.35).normalized()
			var l_lower_w := (right_w * 0.18 + up_w * 0.10 + aim_fwd_w * 0.98).normalized()
			_pose_spear_arm_orthogonal(target_skel, lua_idx, lfa_idx, lh_idx, l_upper_w, l_lower_w, aim_fwd_w, true)
			var l_rig := _grip_rig_for(target_skel, lh_idx, true)
			for entry in l_rig.get("fingers", []):
				var fb_idx := int(entry[0])
				_save_bone_pose_once(target_skel, fb_idx)
				var f_pose := target_skel.get_bone_pose(fb_idx)
				f_pose.basis = (entry[2] as Basis) * Basis(entry[1] as Vector3, float(entry[3]) * 0.45)
				var f_rest := target_skel.get_bone_rest(fb_idx)
				var f_piv: Vector3 = entry[4]
				f_pose.origin = f_rest.origin + f_rest.basis * f_piv - f_pose.basis * f_piv
				target_skel.set_bone_pose(fb_idx, f_pose)
		if _throw_release_item != null or (is_puppet and _puppet_anim == "throw"):
			var p := _throw_visual_release_phase()
			upper_dir_w = (right_w * lerpf(0.56, 0.26, p) - up_w * lerpf(0.48, 0.24, p) + aim_fwd_w * lerpf(-0.67, 0.94, p)).normalized()
			raw_lower_dir_w = (up_w * lerpf(0.86, 0.16, p) + right_w * lerpf(0.22, 0.06, p) + aim_fwd_w * lerpf(0.46, 0.98, p)).normalized()
		else:
			var walk_bob := swing_z * 0.06 if (not third_person_walk_animation.is_empty() and cur_anim == third_person_walk_animation) else 0.0
			upper_dir_w = (right_w * 0.56 - up_w * (0.48 - walk_bob) - aim_fwd_w * 0.67).normalized()
			raw_lower_dir_w = (up_w * 0.86 + right_w * 0.22 + aim_fwd_w * 0.46).normalized()
	elif melee_spear:
		for sname in ["Spine", "Spine1", "Spine2"]:
			var sb := _find_spear_bone(target_skel, sname)
			if sb >= 0:
				_save_bone_pose_once(target_skel, sb)
				target_skel.set_bone_pose_rotation(sb, target_skel.get_bone_rest(sb).basis.get_rotation_quaternion())
		for b_idx in [rsh_idx, neck_idx, head_idx]:
			if b_idx >= 0:
				target_skel.set_bone_pose_rotation(b_idx, target_skel.get_bone_rest(b_idx).basis.get_rotation_quaternion())
		if lsh_idx >= 0:
			target_skel.set_bone_pose_rotation(lsh_idx, Quaternion(-0.428714, -0.505678, 0.534021, -0.524705).normalized())
		if lua_idx >= 0:
			target_skel.set_bone_pose_rotation(lua_idx, Quaternion(0.237960, -0.076982, -0.101600, 0.962874).normalized())
		if lfa_idx >= 0:
			target_skel.set_bone_pose_rotation(lfa_idx, Quaternion(0.108647, 0.256170, 0.160228, 0.947048).normalized())
		if lh_idx >= 0:
			target_skel.set_bone_pose_rotation(lh_idx, Quaternion(0.103306, -0.141735, 0.049686, 0.983245).normalized())
		target_skel.force_update_all_bone_transforms()
		var anim_t := third_person_animation_player.current_animation_position if third_person_animation_player != null else 0.48
		var strike_phase := clampf((anim_t - 0.18) / 0.35, 0.0, 1.0)
		var pitch_rad := deg_to_rad(lerpf(12.0, 3.0, strike_phase))
		_spear_world_dir = (fwd_w * cos(pitch_rad) + up_w * sin(pitch_rad) - right_w * 0.02).normalized()
		_spear_grip_shift = lerpf(0.24, 0.44, strike_phase)
		upper_dir_w = (right_w * lerpf(0.45, 0.28, strike_phase) - up_w * lerpf(0.78, 0.58, strike_phase) + fwd_w * lerpf(-0.42, 0.42, strike_phase)).normalized()
		raw_lower_dir_w = (up_w * 0.18 + right_w * 0.08 + fwd_w * 0.96).normalized()
	elif is_crouching or (not cur_anim.is_empty() and cur_anim in [third_person_sneak_animation, third_person_sneak_walk_animation]):
		if rsh_idx >= 0:
			target_skel.set_bone_pose_rotation(rsh_idx, target_skel.get_bone_rest(rsh_idx).basis.get_rotation_quaternion())
			target_skel.force_update_all_bone_transforms()
		var pitch_rad := deg_to_rad(20.0) + swing_z * 0.14
		_spear_world_dir = (fwd_w * cos(pitch_rad) + up_w * sin(pitch_rad) - right_w * 0.03).normalized()
		_spear_grip_shift = 0.18
		upper_dir_w = (right_w * 0.30 - up_w * 0.90 + fwd_w * (-0.16 + swing_z * 0.30)).normalized()
		raw_lower_dir_w = (fwd_w * (0.88 + swing_z * 0.20) - up_w * 0.44 + right_w * 0.06).normalized()
	elif is_sprinting or (not third_person_run_animation.is_empty() and cur_anim == third_person_run_animation):
		if rsh_idx >= 0:
			target_skel.set_bone_pose_rotation(rsh_idx, target_skel.get_bone_rest(rsh_idx).basis.get_rotation_quaternion())
			target_skel.force_update_all_bone_transforms()
		var pitch_rad := deg_to_rad(24.0) + swing_z * 0.16
		_spear_world_dir = (fwd_w * cos(pitch_rad) + up_w * sin(pitch_rad) - right_w * 0.03).normalized()
		_spear_grip_shift = 0.18
		upper_dir_w = (right_w * 0.30 - up_w * 0.90 + fwd_w * (-0.14 + swing_z * 0.38)).normalized()
		raw_lower_dir_w = (fwd_w * (0.86 + swing_z * 0.25) - up_w * 0.48 + right_w * 0.08).normalized()
	else:
		if rsh_idx >= 0:
			target_skel.set_bone_pose_rotation(rsh_idx, target_skel.get_bone_rest(rsh_idx).basis.get_rotation_quaternion())
			target_skel.force_update_all_bone_transforms()
		var is_walk := not third_person_walk_animation.is_empty() and cur_anim == third_person_walk_animation
		var pitch_rad := deg_to_rad(44.0 if is_walk else 46.0) + swing_z * 0.16
		_spear_world_dir = (fwd_w * cos(pitch_rad) + up_w * sin(pitch_rad) + right_w * 0.14).normalized()
		_spear_grip_shift = 0.34
		upper_dir_w = (right_w * 0.38 - up_w * 0.90 + fwd_w * (-0.18 + swing_z * 0.35)).normalized()
		raw_lower_dir_w = (fwd_w * (0.88 + swing_z * 0.20) - up_w * 0.36 + right_w * 0.18).normalized()

	_pose_spear_arm_orthogonal(target_skel, rua_idx, rfa_idx, rh_idx, upper_dir_w, raw_lower_dir_w, _spear_world_dir, false)

func _spear_palm_point(skel: Skeleton3D, hand_idx: int, left: bool = false) -> Vector3:
	var rig := _grip_rig_for(skel, hand_idx, left)
	var knuckle := rig.get("knuckle", Vector3.ZERO) as Vector3
	var frame_b := rig.get("frame", Basis.IDENTITY) as Basis
	# Shift from the dorsal knuckle ridge into the hollow of the closed fist.
	return knuckle + frame_b.y * 11.0 - frame_b.x * 1.5

func _close_bow_fingers(hand_idx: int, left: bool, skel: Skeleton3D = null, tight_spear: bool = false) -> Vector3:
	var target := skel if skel != null else _hand_skeleton
	var rig := _grip_rig_for(target, hand_idx, left)
	if DisplayServer.get_name() != "headless" and target == _hand_skeleton and is_instance_valid(_grip_modifier) and _grip_modifier.active and not _processing_held_grip:
		return (rig.get("knuckle", Vector3.ZERO) as Vector3) * 0.7
	_grip_pivots_applied = true
	for entry in rig.get("fingers", []):
		var b_idx: int = entry[0]
		_save_bone_pose_once(target, b_idx)
		var b_name := target.get_bone_name(b_idx)
		var angle_rad: float = entry[3]
		if tight_spear:
			if b_name.contains("Thumb"):
				angle_rad = deg_to_rad(34.0 if b_name.ends_with("1") else (42.0 if b_name.ends_with("2") else 30.0))
			else:
				angle_rad = deg_to_rad(74.0 if b_name.ends_with("1") else (78.0 if b_name.ends_with("2") else 48.0))
		elif not left and b_name.contains("Index"):
			angle_rad = deg_to_rad(64.0 if (b_name.ends_with("1") or b_name.ends_with("2")) else 34.0)
		var pose := target.get_bone_pose(b_idx)
		pose.basis = (entry[2] as Basis) * Basis(entry[1] as Vector3, angle_rad)
		var rest := target.get_bone_rest(b_idx)
		var pivot: Vector3 = entry[4]
		pose.origin = rest.origin + rest.basis * pivot - pose.basis * pivot
		target.set_bone_pose(b_idx, pose)
	return (rig.get("knuckle", Vector3.ZERO) as Vector3) * 0.7

func _update_hand_socket() -> void:
	if _hand_skeleton == null or _hand_bone_idx < 0 or third_person_hand_item_root == null:
		return
	if not is_instance_valid(_hand_skeleton) or not is_instance_valid(third_person_hand_item_root):
		return
	_apply_aim_pitch_pose(_hand_skeleton)
	var skel_global := _hand_skeleton.global_transform
	var local_to_model := third_person_model.global_transform.affine_inverse()
	var holding_bow: bool = _ground_gesture == null and (_has_bow_equipped() or _puppet_held in ["Arco de madera", "Arco reforzado"])
	if holding_bow and _left_hand_bone_idx >= 0:
		var cur_anim: String = third_person_animation_player.current_animation if third_person_animation_player != null else ""
		var bow_drawing: bool = _is_aiming or _bow_release_item != null or (not cur_anim.is_empty() and cur_anim in [_bow_aim_idle_animation, _bow_aim_walk_animation, _bow_shoot_animation])
		var l_world := skel_global * _hand_skeleton.get_bone_global_pose(_left_hand_bone_idx)
		var knuckle_off := _close_bow_fingers(_left_hand_bone_idx, true)
		if bow_drawing:
			l_world.origin = l_world * _spear_palm_point(_hand_skeleton, _left_hand_bone_idx, true)
		else:
			l_world.origin = l_world * knuckle_off
		var l_local := local_to_model * l_world
		var r_world := skel_global * _hand_skeleton.get_bone_global_pose(_hand_bone_idx)
		if bow_drawing:
			var r_knuckle := _close_bow_fingers(_hand_bone_idx, false)
			r_world.origin = r_world * r_knuckle
		var r_local := local_to_model * r_world
		var prim_node := third_person_hand_item_root.find_child("HeldPrimitive", true, false) as Node3D
		if bow_drawing:
			var draw_vec := l_local.origin - r_local.origin
			var draw_dist := draw_vec.length()
			var raw_pitch := camera.rotation.x if (not is_puppet and is_instance_valid(camera)) else _pitch
			var ideal_fwd := Vector3(0.0, sin(raw_pitch), cos(raw_pitch)).normalized()
			var fwd_dir := (draw_vec / draw_dist) if draw_dist > 0.04 else ideal_fwd
			var released := (cur_anim == _bow_shoot_animation and third_person_animation_player.current_animation_position >= BOW_RELEASE_DELAY) or (_bow_release_item == null and _shoot_cooldown > 0.0)
			if released or draw_dist < 0.28:
				fwd_dir = ideal_fwd
			elif fwd_dir.dot(ideal_fwd) < 0.996:
				# Keep the bow aligned with the player's sight line during blend/nock
				# transitions while preserving the hand-to-hand draw line at anchor.
				var align_w := clampf((0.996 - fwd_dir.dot(ideal_fwd)) / 0.12, 0.35, 1.0)
				fwd_dir = fwd_dir.slerp(ideal_fwd, align_w).normalized()
			# Keep right_hint near model -X (player right) so pitching up to the sky
			# or down to the ground never hits gimbal lock with the vertical axis.
			var right_hint := Vector3(-1.0, 0.22, 0.0).normalized()
			var up_dir := right_hint.cross(fwd_dir).normalized()
			if up_dir.length_squared() < 0.001:
				up_dir = Vector3(0.0, 1.0, 0.0)
			var right_dir := fwd_dir.cross(up_dir).normalized()
			# Bow local -Z points forward along the arrow; +Z points directly to the right hand
			var bow_basis := Basis(right_dir, up_dir, -fwd_dir)
			third_person_hand_item_root.position = l_local.origin
			third_person_hand_item_root.basis = bow_basis
			if prim_node != null:
				prim_node.scale = Vector3.ONE * 1.38
				prim_node.rotation_degrees = Vector3.ZERO
				prim_node.position = Vector3.ZERO
				var model_scale_z := maxf(0.01, third_person_model.global_transform.basis.get_scale().z * prim_node.scale.z)
				var world_draw_dist := l_world.origin.distance_to(r_world.origin)
				_update_bow_draw_visuals(prim_node, world_draw_dist / model_scale_z, not released)
			return
		else:
			third_person_hand_item_root.position = l_local.origin
			var swing_z := clampf(l_local.origin.z, -0.35, 0.35)
			var pitch_rad := deg_to_rad(18.0 - swing_z * 38.0)
			# Model space: +X is player-left (outward from left hip), +Y is up, +Z is forward.
			# Bow local +Y is limb-to-limb; +Z is grip-to-string.
			var bow_y := Vector3(0.06, sin(pitch_rad), cos(pitch_rad)).normalized()
			var bow_z := Vector3(0.52, -0.85, 0.0).slide(bow_y).normalized()
			var bow_x := bow_y.cross(bow_z).normalized()
			third_person_hand_item_root.basis = Basis(bow_x, bow_y, bow_z)
			if prim_node != null:
				prim_node.scale = Vector3.ONE * 1.42
				prim_node.rotation_degrees = Vector3.ZERO
				prim_node.position = Vector3.ZERO
				_update_bow_draw_visuals(prim_node, 0.24, false)
			return
	var bone_pose := _hand_skeleton.get_bone_global_pose(_hand_bone_idx)
	var bone_world := skel_global * bone_pose
	var bone_local := local_to_model * bone_world
	var rod_offset := Vector3.ZERO
	if _rod_socket_active and third_person_animation_player != null:
		var anim_time := third_person_animation_player.current_animation_position
		rod_offset = _get_rod_socket_offset(anim_time)
	if _has_fishing_rod and not _is_fishing:
		third_person_hand_item_root.position = local_to_model * (bone_world * _spear_palm_point(_hand_skeleton, _hand_bone_idx, false))
	elif _generic_hand_grip:
		third_person_hand_item_root.position = bone_local.origin + bone_local.basis.orthonormalized() * _palm_grip_offset()
	else:
		third_person_hand_item_root.position = bone_local.origin + _hand_socket_offset + rod_offset
	var euler := bone_local.basis.orthonormalized().get_euler()
	third_person_hand_item_root.rotation_degrees = Vector3(rad_to_deg(euler.x), rad_to_deg(euler.y), rad_to_deg(euler.z))

	var held = get_held_item()
	var held_name := str(held.item_name) if held != null else _puppet_held
	if held_name == "Pala" and third_person_animation_player != null and third_person_animation_player.current_animation == _motion("dig"):
		_apply_digging_grip()
	if held_name in ["Lanza", "Lanza de hueso", "Palo afilado"]:
		var spear := third_person_hand_item_root.find_child("HeldPrimitive", true, false) as Node3D
		if spear != null:
			# Anchor in the hollow of the palm (inside the curled fingers),
			# not on the dorsal knuckle ridge.
			third_person_hand_item_root.position = local_to_model * (bone_world * _spear_palm_point(_hand_skeleton, _hand_bone_idx, false))
			var spear_scale := Vector3(1.22, 1.48, 1.22)
			spear.scale = Vector3.ONE
			var dir_w := _spear_world_dir
			if dir_w.length_squared() < 0.001:
				dir_w = -global_basis.z
			var up_ref := Vector3.UP if absf(dir_w.y) < 0.97 else Vector3.FORWARD
			var world_orient := Basis.looking_at(dir_w, up_ref) * Basis(Vector3.RIGHT, -PI * 0.5)
			var local_orient := third_person_hand_item_root.global_basis.orthonormalized().inverse() * world_orient
			spear.basis = local_orient.scaled_local(spear_scale)
			spear.position = local_orient * Vector3(0.0, _spear_grip_shift, 0.0)

func _apply_digging_grip() -> void:
	# The shovel's D-grip stays in the animated right hand. Aim the rigid
	# shaft toward the other palm, then fit that hand to the actual handle.
	if _left_hand_bone_idx < 0 or (DisplayServer.get_name() != "headless" and not _processing_held_grip):
		return
	var pivot := third_person_hand_item_root.get_node_or_null("PalmGripVisual")
	if pivot == null or not pivot.has_meta("dig_support"):
		return
	var skel := _hand_skeleton
	var left_rig := _grip_rig_for(skel, _left_hand_bone_idx, true)
	var right_rig := _grip_rig_for(skel, _hand_bone_idx, false)
	if not left_rig.has("frame") or not right_rig.has("frame"):
		return
	var left_forearm := skel.get_bone_parent(_left_hand_bone_idx)
	var left_arm := skel.get_bone_parent(left_forearm)
	for bone in [_hand_bone_idx, left_arm, left_forearm, _left_hand_bone_idx]:
		_save_bone_pose_once(skel, bone)
	for finger in left_rig.get("fingers", []):
		_save_bone_pose_once(skel, int(finger[0]))
	var world := skel.global_transform
	var inverse := world.affine_inverse()
	var left_palm := world * skel.get_bone_global_pose(_left_hand_bone_idx) * _spear_palm_point(skel, _left_hand_bone_idx, true)
	var direction := left_palm - third_person_hand_item_root.global_position
	if direction.length_squared() < 0.001:
		return
	var swing := Basis(Quaternion(third_person_hand_item_root.global_basis.x.normalized(), direction.normalized()))
	var right_pose := skel.get_bone_global_pose(_hand_bone_idx)
	right_pose.basis = inverse.basis * swing * world.basis * right_pose.basis
	skel.set_bone_global_pose(_hand_bone_idx, right_pose)
	var model_inverse := third_person_model.global_transform.affine_inverse()
	var local_hand := model_inverse * world * right_pose
	third_person_hand_item_root.transform = Transform3D(local_hand.basis.orthonormalized(),
		local_hand.origin + local_hand.basis.orthonormalized() * _palm_grip_offset())
	var shaft_point := inverse * (third_person_hand_item_root.global_transform * (pivot.get_meta("dig_support") as Vector3))
	var left_frame: Basis = skel.get_bone_global_pose(_left_hand_bone_idx).basis * (left_rig.frame as Basis)
	var shaft_axis := (inverse.basis * third_person_hand_item_root.global_basis.x).normalized()
	var fingers := left_frame.x.slide(shaft_axis).normalized()
	if fingers.length_squared() < 0.001:
		fingers = (right_pose.basis * (right_rig.frame as Basis)).x.normalized()
	var palm := shaft_axis.cross(fingers).normalized()
	if palm.dot(left_frame.y) < 0.0:
		palm = -palm
	var left_basis := (_anatomical_frame(fingers, palm) * (left_rig.frame as Basis).inverse()).orthonormalized()
	left_basis = left_basis.scaled_local(skel.get_bone_global_rest(_left_hand_bone_idx).basis.get_scale())
	var palm_offset := _spear_palm_point(skel, _left_hand_bone_idx, true) - (left_rig.knuckle as Vector3)
	_grip_hand(skel, left_arm, left_forearm, _left_hand_bone_idx, true,
		shaft_point - left_basis * palm_offset, fingers, palm)

func _update_bow_draw_visuals(prim_node: Node3D, draw_dist: float, active: bool) -> void:
	var static_str := prim_node.find_child("BowString", true, false) as Node3D
	var top_seg := prim_node.get_node_or_null("BowDrawStringTop") as MeshInstance3D
	var bot_seg := prim_node.get_node_or_null("BowDrawStringBot") as MeshInstance3D
	var nocked_arrow := prim_node.get_node_or_null("BowNockedArrow") as Node3D
	if not active:
		if static_str != null: static_str.visible = true
		if top_seg != null: top_seg.visible = false
		if bot_seg != null: bot_seg.visible = false
		if nocked_arrow != null: nocked_arrow.visible = false
		return
	# Since +Z of prim_node points directly from the left hand (0,0,0) to the
	# right hand, the right hand string anchor is at (0, 0, draw_dist).
	var pull_z := clampf(draw_dist, 0.26, 1.45)
	var nock_pt := Vector3(0.0, 0.0, pull_z)
	var is_recurve: bool = prim_node.find_child("BoneSiyah_1", true, false) != null
	var tip_z := 0.341 if is_recurve else 0.246
	var top_tip := Vector3(0.0, 0.608, tip_z)
	var bot_tip := Vector3(0.0, -0.608, tip_z)
	if static_str != null:
		static_str.visible = false
	for seg_pair in [[top_seg, top_tip], [bot_seg, bot_tip]]:
		var seg: MeshInstance3D = seg_pair[0]
		var tip: Vector3 = seg_pair[1]
		if seg == null:
			continue
		seg.visible = true
		var span := nock_pt - tip
		var seg_len := maxf(0.01, span.length())
		var cyl := seg.mesh as CylinderMesh
		if cyl != null:
			cyl.height = seg_len
		seg.position = (tip + nock_pt) * 0.5
		var y_axis := span / seg_len
		var x_axis := Vector3(1.0, 0.0, 0.0)
		var z_axis := x_axis.cross(y_axis).normalized()
		seg.basis = Basis(x_axis, y_axis, z_axis)
	if nocked_arrow != null:
		var has_arrows: bool = is_puppet or _count_inventory_arrows() > 0
		nocked_arrow.visible = has_arrows
		if has_arrows:
			var desired_arrow := _peek_best_arrow_name() if not is_puppet else "Flecha de piedra"
			if not desired_arrow.is_empty() and str(nocked_arrow.get_meta("arrow_kind", "")) != desired_arrow:
				for ch in nocked_arrow.get_children():
					nocked_arrow.remove_child(ch)
					ch.queue_free()
				var arrow_vis := _build_arrow_or_spear_visual(desired_arrow, "ammo_arrow", false)
				if arrow_vis != null:
					nocked_arrow.add_child(arrow_vis)
				nocked_arrow.set_meta("arrow_kind", desired_arrow)
			# _build_arrow_or_spear_visual places fletching at +Z (+0.36) and
			# arrowhead base at -0.31 (tip at -0.425). Keep the nock on the string
			# at pull_z and project ~15 cm of shaft + head past the front of the bow.
			var z_scale := maxf(1.25, (pull_z + 0.16) / 0.66)
			nocked_arrow.rotation_degrees = Vector3.ZERO
			nocked_arrow.scale = Vector3(1.85, 1.85, z_scale)
			nocked_arrow.position = Vector3(0.026, 0.028, pull_z - 0.35 * z_scale)

func _update_torch_hand_socket() -> void:
	if _hand_skeleton == null or _left_hand_bone_idx < 0:
		return
	if not is_instance_valid(_hand_skeleton) or not is_instance_valid(_torch_hand_root):
		return
	var bone_pose := _hand_skeleton.get_bone_global_pose(_left_hand_bone_idx)
	var skel_global := _hand_skeleton.global_transform
	var bone_world := skel_global * bone_pose
	var local_to_model := third_person_model.global_transform.affine_inverse()
	var bone_local := local_to_model * bone_world
	# Offset in model space: +Z moves forward (away from body), small -X stays on arm line
	_torch_hand_root.position = bone_local.origin + Vector3(-0.15, 0.0, 0.20)
	var euler := bone_local.basis.get_euler()
	_torch_hand_root.rotation_degrees = Vector3(rad_to_deg(euler.x), rad_to_deg(euler.y), rad_to_deg(euler.z))

func _update_drink_hand_socket() -> void:
	if _drink_grip == null:
		return
	if not is_instance_valid(_hand_skeleton) or not is_instance_valid(_drink_hand_root):
		return
	var wrist := _hand_skeleton.global_transform * _hand_skeleton.get_bone_global_pose(_left_hand_bone_idx)
	_drink_hand_root.transform = _drink_grip.socket(third_person_model.global_transform.affine_inverse() * wrist)

func _apply_consumption_pose(skeleton: Skeleton3D) -> void:
	var grip := _drink_grip if _drink_grip != null else _food_grip
	if grip == null or (not grip.left and not _generic_hand_grip) or is_dead:
		return
	var socket := _drink_hand_root if grip.left else third_person_hand_item_root
	if not is_instance_valid(socket) or not socket.visible or socket.get_child_count() == 0:
		return
	grip.apply(self, skeleton, _consumption_clip_time(grip.left), _uses_consumption_overlay(), socket.get_child(0))
	var wrist := skeleton.global_transform * skeleton.get_bone_global_pose(grip.hand)
	socket.transform = grip.socket(third_person_model.global_transform.affine_inverse() * wrist)

# Keeps head-slot clothing (e.g. the hat) glued to the head bone so it follows
# animations (walking, looking up/down, sitting, etc.) instead of staying
# fixed relative to the character root.
func _update_head_worn_items() -> void:
	if _head_worn_rel.is_empty() or third_person_model == null:
		return
	if _head_skeleton == null or _head_bone_idx < 0 or not is_instance_valid(_head_skeleton):
		return
	var bone_pose := _head_skeleton.get_bone_global_pose(_head_bone_idx)
	var skel_global := _head_skeleton.global_transform
	var bone_world := skel_global * bone_pose
	var local_to_model := third_person_model.global_transform.affine_inverse()
	var bone_local := local_to_model * bone_world
	var stale: Array = []
	for worn_name in _head_worn_rel.keys():
		var node := third_person_model.get_node_or_null(String(worn_name))
		if node == null or not is_instance_valid(node):
			stale.append(worn_name)
			continue
		var rel: Transform3D = _head_worn_rel[worn_name]
		node.transform = bone_local * rel
	for worn_name in stale:
		_head_worn_rel.erase(worn_name)

# Re-aplica los transforms de los accesorios sobre un modelo y esqueleto
# ajenos — el duplicado del retrato de inventario congela la pose de origen
# (sentado, agachado...) y no ejecuta los updaters de _physics_process. Se
# llama una vez tras forzar la pose del retrato (idle).
func _sync_posed_attachments(model: Node3D, skel: Skeleton3D) -> void:
	if model == null or skel == null or not is_instance_valid(skel):
		return
	var local_to_model := model.global_transform.affine_inverse()
	if _head_bone_idx >= 0:
		var head_local := local_to_model * skel.global_transform * skel.get_bone_global_pose(_head_bone_idx)
		for worn_name in _head_worn_rel.keys():
			var worn := model.get_node_or_null(String(worn_name)) as Node3D
			if worn != null:
				worn.transform = head_local * (_head_worn_rel[worn_name] as Transform3D)
	if _spine_bone_idx >= 0 and third_person_back_item_root != null:
		var back := model.get_node_or_null(String(third_person_back_item_root.name)) as Node3D
		if back != null:
			var spine_local := local_to_model * skel.global_transform * skel.get_bone_global_pose(_spine_bone_idx)
			var orientation := spine_local.basis.orthonormalized() * _backpack_rest_basis_inverse
			back.transform = Transform3D(orientation, spine_local.origin + orientation * _backpack_rest_pos)
	if _hand_bone_idx >= 0 and third_person_hand_item_root != null:
		var hand := model.get_node_or_null(String(third_person_hand_item_root.name)) as Node3D
		if hand != null:
			var held_it = get_held_item()
			var held_nm := str(held_it.item_name) if held_it != null else _puppet_held
			if _has_bow_equipped() and _left_hand_bone_idx >= 0:
				var lhand_local := local_to_model * skel.global_transform * skel.get_bone_global_pose(_left_hand_bone_idx)
				hand.position = lhand_local.origin + Vector3(0.12, 0.04, 0.06)
				var lhand_euler := lhand_local.basis.orthonormalized().get_euler()
				hand.rotation_degrees = Vector3(rad_to_deg(lhand_euler.x), rad_to_deg(lhand_euler.y), rad_to_deg(lhand_euler.z))
				var pnode := hand.find_child("HeldPrimitive", true, false) as Node3D
				if pnode != null:
					pnode.scale = Vector3.ONE * 1.42
					pnode.rotation_degrees = Vector3(18.0, 22.0, -16.0)
			elif held_nm in ["Lanza", "Lanza de hueso", "Palo afilado"]:
				var prev_rig_skel := _grip_rig_skel
				var prev_rig := _grip_rig.duplicate()
				var prev_pivots := _grip_pivots_applied
				var rsh := _find_spear_bone(skel, "RightShoulder")
				var rua := _find_spear_bone(skel, "RightArm")
				var rfa := _find_spear_bone(skel, "RightForeArm")
				var rh := _find_spear_bone(skel, "RightHand")
				var p_basis := (model.global_basis * Basis(Vector3.UP, PI)).orthonormalized()
				var p_right := p_basis.x.normalized()
				var p_up := p_basis.y.normalized()
				var p_fwd := (-p_basis.z).normalized()
				var spear_dir_w := (p_fwd * 0.58 + p_up * 0.78 + p_right * 0.22).normalized()
				if rsh >= 0:
					skel.set_bone_pose_rotation(rsh, skel.get_bone_rest(rsh).basis.get_rotation_quaternion())
					skel.force_update_all_bone_transforms()
				if rua >= 0 and rfa >= 0 and rh >= 0:
					var upper_w := (p_right * 0.30 - p_up * 0.92 - p_fwd * 0.18).normalized()
					var lower_w := (p_fwd * 0.86 - p_up * 0.46 + p_right * 0.14).normalized()
					_pose_spear_arm_orthogonal(skel, rua, rfa, rh, upper_w, lower_w, spear_dir_w, false)
				var bone_world := skel.global_transform * skel.get_bone_global_pose(rh if rh >= 0 else _hand_bone_idx)
				var hand_local := local_to_model * bone_world
				hand.position = local_to_model * (bone_world * _spear_palm_point(skel, rh if rh >= 0 else _hand_bone_idx, false))
				var hand_euler := hand_local.basis.orthonormalized().get_euler()
				hand.rotation_degrees = Vector3(rad_to_deg(hand_euler.x), rad_to_deg(hand_euler.y), rad_to_deg(hand_euler.z))
				var spear := hand.find_child("HeldPrimitive", true, false) as Node3D
				if spear != null:
					var spear_scale := Vector3(1.22, 1.48, 1.22)
					spear.scale = Vector3.ONE
					var up_ref := Vector3.UP if absf(spear_dir_w.y) < 0.97 else Vector3.FORWARD
					var world_orient := Basis.looking_at(spear_dir_w, up_ref) * Basis(Vector3.RIGHT, -PI * 0.5)
					var hand_global_basis := (model.global_basis * hand.basis).orthonormalized()
					var local_orient := hand_global_basis.inverse() * world_orient
					spear.basis = local_orient.scaled_local(spear_scale)
					spear.position = local_orient * Vector3(0.0, 0.06, 0.0)
				_grip_rig_skel = prev_rig_skel
				_grip_rig = prev_rig
				_grip_pivots_applied = prev_pivots
			else:
				var hand_local := local_to_model * skel.global_transform * skel.get_bone_global_pose(_hand_bone_idx)
				if _generic_hand_grip:
					hand.position = hand_local.origin + hand_local.basis.orthonormalized() * _palm_grip_offset()
				else:
					hand.position = hand_local.origin + _hand_socket_offset
				var hand_euler := hand_local.basis.orthonormalized().get_euler()
				hand.rotation_degrees = Vector3(rad_to_deg(hand_euler.x), rad_to_deg(hand_euler.y), rad_to_deg(hand_euler.z))
	if _left_hand_bone_idx >= 0 and _torch_hand_root != null:
		var torch := model.get_node_or_null(String(_torch_hand_root.name)) as Node3D
		if torch != null:
			var lhand_local := local_to_model * skel.global_transform * skel.get_bone_global_pose(_left_hand_bone_idx)
			torch.position = lhand_local.origin + Vector3(-0.15, 0.0, 0.20)
			var torch_euler := lhand_local.basis.get_euler()
			torch.rotation_degrees = Vector3(rad_to_deg(torch_euler.x), rad_to_deg(torch_euler.y), rad_to_deg(torch_euler.z))
	if _drink_grip != null and _drink_hand_root != null:
		var drink := model.get_node_or_null(String(_drink_hand_root.name)) as Node3D
		if drink != null:
			drink.transform = _drink_grip.socket(local_to_model * skel.global_transform * skel.get_bone_global_pose(_left_hand_bone_idx))

# Re-seats the held rifle/M4 inside a duplicated model (inventory portrait).
# In the live rig WeaponOffset is top_level and re-solved every frame by
# _update_rifle_ik; the duplicate keeps the stale world transform and the
# weapon would render outside the portrait frame. Runs the same rest solve
# against the posed duplicate skeleton. Returns true when a rifle was seated.
var _in_rifle_ik := false

func _seat_m4_rest_pose(skel: Skeleton3D, char_basis: Basis, rh_idx: int, lh_idx: int, sh_idx: int, s: float, offset: Node3D, rifle_root: Node3D) -> void:
	var char_right := char_basis.x.normalized()
	var char_up := char_basis.y.normalized()
	var char_fwd := (-char_basis.z).normalized()
	var rh_anim := (skel.global_transform * skel.get_bone_global_pose(rh_idx)).origin
	var sh_pos := (skel.global_transform * skel.get_bone_global_pose(sh_idx)).origin
	var barrel_dir: Vector3
	var target_rk: Vector3
	if is_prone:
		barrel_dir = (char_fwd * 0.90 - char_right * 0.42 - char_up * 0.08).normalized()
		target_rk = rh_anim + char_fwd * 0.06 - char_right * 0.04 + char_up * 0.03
	else:
		# Subir un ligero vaiven natural desde la mano animada sin dejar que
		# animaciones con brazos abiertos (sneak/idle) saquen el M4 del pecho.
		var rel_rh := rh_anim - sh_pos
		var bob_y := clampf(rel_rh.dot(char_up) + 0.34, -0.04, 0.04)
		var bob_fwd := clampf(rel_rh.dot(char_fwd) - 0.22, -0.03, 0.03)
		var running := _rifle_running()
		var pitch_down := -0.26 if (is_sitting or is_crouching) else (-0.22 if running else -0.34)
		var fwd_weight := 0.62 if running else 0.54
		barrel_dir = (char_fwd * fwd_weight - char_right * 0.76 + char_up * pitch_down).normalized()
		target_rk = sh_pos + char_right * 0.01 + char_up * (-0.30 + bob_y) + char_fwd * (0.28 + bob_fwd)
		if _mounted_rifle_item == Shotgun.NAME:
			barrel_dir = (char_fwd * 0.64 - char_right * 0.56 + char_up * (pitch_down - 0.18)).normalized()
			target_rk = sh_pos + char_right * 0.09 + char_up * (-0.27 + bob_y) + char_fwd * (0.25 + bob_fwd)
	var v_local_dir := Vector3(0.0, 0.0, -1.0)
	var axis := v_local_dir.cross(barrel_dir)
	var angle := v_local_dir.angle_to(barrel_dir)
	if axis.length_squared() < 0.0001:
		axis = Vector3(1.0, 0.0, 0.0)
		angle = PI if v_local_dir.dot(barrel_dir) < 0.0 else 0.0
	var r := Basis(Quaternion(axis.normalized(), angle))
	var desired_up := (char_up + char_fwd * 0.22).slide(barrel_dir).normalized()
	var current_up := (r * Vector3.UP).slide(barrel_dir).normalized()
	if desired_up.length_squared() > 0.001 and current_up.length_squared() > 0.001:
		var fix_roll := current_up.signed_angle_to(desired_up, barrel_dir)
		r = Basis(Quaternion(barrel_dir, fix_roll)) * r
	var weapon_basis := r.scaled(Vector3.ONE * s)
	rifle_root.position = Vector3.ZERO
	offset.global_basis = weapon_basis
	offset.global_position = target_rk - weapon_basis * _rg_right_knuckle
	offset.force_update_transform()
	rifle_root.force_update_transform()

func _solve_m4_rest_arms(skel: Skeleton3D, wo_xf: Transform3D, save_poses: bool) -> void:
	var rsh := skel.find_bone(_resolve_bone_name_safe("mixamorig:RightShoulder", skel))
	var rua := skel.find_bone(_resolve_bone_name_safe("mixamorig:RightArm", skel))
	var rfa := skel.find_bone(_resolve_bone_name_safe("mixamorig:RightForeArm", skel))
	var rh := skel.find_bone(_resolve_bone_name_safe(right_hand_bone_name, skel))
	var lsh := skel.find_bone(_resolve_bone_name_safe("mixamorig:LeftShoulder", skel))
	var lua := skel.find_bone(_resolve_bone_name_safe("mixamorig:LeftArm", skel))
	var lfa := skel.find_bone(_resolve_bone_name_safe("mixamorig:LeftForeArm", skel))
	var lh := skel.find_bone(_resolve_bone_name_safe("mixamorig:LeftHand", skel))
	for b in [lsh, lua, lfa, lh, rsh, rua, rfa, rh]:
		if b >= 0:
			var rest_b := skel.get_bone_rest(b)
			skel.set_bone_pose_position(b, rest_b.origin)
			skel.set_bone_pose_scale(b, rest_b.basis.get_scale())
	if save_poses:
		_m4_saved_left_arm_poses.clear()
		for b in [lua, lfa, lh, rua, rfa, rh]:
			if b >= 0:
				_m4_saved_left_arm_poses.append([b, skel.get_bone_pose(b)])
	var skel_inv := skel.global_transform.affine_inverse()
	var w2s := skel_inv.basis * wo_xf.basis
	if rh >= 0 and rua >= 0 and rfa >= 0:
		_grip_hand(skel, rua, rfa, rh, false,
			skel_inv * (wo_xf * _rg_right_knuckle), w2s * _rg_right_fingers, w2s * _rg_right_palm, w2s * RIFLE_AIM_RIGHT_ELBOW)
	# Turn clips raise the support elbow; use the weapon-relative down pole
	# in rest poses too, instead of inheriting that animated bend plane.
	if lh >= 0 and lua >= 0 and lfa >= 0:
		_grip_hand(skel, lua, lfa, lh, true,
			skel_inv * (wo_xf * _rg_left_knuckle), w2s * _rg_left_fingers, w2s * _rg_left_palm, w2s * RIFLE_AIM_LEFT_ELBOW, true, _rg_left_curl)
		var lrig := _grip_rig_for(skel, lh, true)
		if lrig.has("thumb_child") and lrig["thumb_child"] >= 0:
			var thumb: int = lrig["thumb"]
			var thumb_pose := skel.get_bone_global_pose(thumb)
			var pivot: Vector3 = lrig["pivots"].get(thumb, Vector3.ZERO)
			var base := thumb_pose * pivot
			var child: int = lrig["thumb_child"]
			var tip := skel.get_bone_global_pose(child) * (lrig["pivots"].get(child, Vector3.ZERO) as Vector3)
			var target: Vector3 = skel_inv * (wo_xf * _rg_left_thumb)
			var turn := Quaternion((tip - base).normalized(), (target - base).normalized())
			var tbasis := (Basis(turn) * thumb_pose.basis).orthonormalized()
			skel.set_bone_global_pose(thumb, Transform3D(tbasis, base - tbasis * pivot))

func _seat_m4_idle_grip(skel: Skeleton3D, hand_idx: int, offset: Node3D) -> bool:
	# Anchor to the skinned knuckle instead of a fixed wrist offset: the idle
	# clip moves the palm, and a cosmetic stock shift must not detach the grip.
	var rig := _grip_rig_for(skel, hand_idx, false)
	var middle := int(rig.get("middle", -1))
	if middle < 0:
		return false
	var contact: Vector3 = skel.global_transform * skel.get_bone_global_pose(middle) * (rig["middle_pivot"] as Vector3)
	var correction := contact - offset.global_transform * _rg_right_knuckle
	if correction.length_squared() < 0.0000000001:
		return false
	offset.global_position += correction
	offset.force_update_transform()
	return true

func pose_rifle_for_portrait(model: Node3D, skel: Skeleton3D) -> bool:
	if model == null or skel == null or not is_instance_valid(skel):
		return false
	var weapon_offset := model.find_child("WeaponOffset", true, false) as Node3D
	var rifle_root := model.find_child("RifleRoot", true, false) as Node3D
	if weapon_offset == null or rifle_root == null:
		return false
	preload("res://scripts/RifleActionGrip.gd").restore_copy(rifle_root)
	var right_grip := rifle_root.get_node_or_null("RightGrip") as Marker3D
	var left_grip := rifle_root.get_node_or_null("LeftHandGripTarget") as Marker3D
	var stock_ref := rifle_root.get_node_or_null("StockReference") as Marker3D
	var muzzle_marker := rifle_root.get_node_or_null("MuzzleRef") as Marker3D
	if right_grip == null or left_grip == null or stock_ref == null:
		return false
	var rh_idx := skel.find_bone(_resolve_bone_name_safe(right_hand_bone_name, skel))
	var lh_idx := skel.find_bone(_resolve_bone_name_safe("mixamorig:LeftHand", skel))
	var sh_idx := skel.find_bone(_resolve_bone_name_safe("mixamorig:RightShoulder", skel))
	if sh_idx < 0:
		sh_idx = skel.find_bone(_resolve_bone_name_safe("mixamorig:RightArm", skel))
	if rh_idx < 0 or lh_idx < 0 or sh_idx < 0:
		return false
	var s := _rifle_weapon_scale() * skel.global_transform.basis.get_scale().x
	var char_basis := model.global_basis.orthonormalized()
	if _is_rifle_item_name(_mounted_rifle_item):
		var prev_rig_skel := _grip_rig_skel
		var prev_rig := _grip_rig.duplicate()
		var prev_pivots_applied := _grip_pivots_applied
		var m4_char_basis := (model.global_basis * Basis(Vector3.UP, PI)).orthonormalized()
		_seat_m4_rest_pose(skel, m4_char_basis, rh_idx, lh_idx, sh_idx, s, weapon_offset, rifle_root)
		_solve_m4_rest_arms(skel, weapon_offset.global_transform, false)
		skel.force_update_all_bone_transforms()
		if _seat_m4_idle_grip(skel, rh_idx, weapon_offset):
			_solve_m4_rest_arms(skel, weapon_offset.global_transform, false)
		skel.force_update_all_bone_transforms()
		_grip_rig_skel = prev_rig_skel
		_grip_rig = prev_rig
		_grip_pivots_applied = prev_pivots_applied
		return true
	var rh_pos := (skel.global_transform * skel.get_bone_global_pose(rh_idx)).origin
	var lh_pos := (skel.global_transform * skel.get_bone_global_pose(lh_idx)).origin
	var shoulder_pos := (skel.global_transform * skel.get_bone_global_pose(sh_idx)).origin
	var raw_shoulder := shoulder_pos + char_basis.x * 0.06 + char_basis.z * 0.02 - char_basis.y * 0.08
	var v_world_dir := (lh_pos - rh_pos).normalized()
	var rg_local := right_grip.position
	var lg_local := left_grip.position
	var v_local_dir := (lg_local - rg_local).normalized()
	if v_world_dir.length_squared() < 0.0001 or v_local_dir.length_squared() < 0.0001:
		return false
	# Shift the left-hand marker along the handguard so its distance matches
	# the animated hands, same as the live solve.
	var target_len := (lh_pos - rh_pos).length() / s
	left_grip.position = rg_local + v_local_dir * target_len
	lg_local = left_grip.position
	var axis := v_local_dir.cross(v_world_dir)
	var angle := v_local_dir.angle_to(v_world_dir)
	if axis.length_squared() < 0.0001:
		axis = Vector3(1.0, 0.0, 0.0) if abs(v_local_dir.y) < 0.9 else Vector3(0.0, 1.0, 0.0)
		angle = PI if v_local_dir.dot(v_world_dir) < 0.0 else 0.0
	var r0 := Basis(Quaternion(axis.normalized(), angle))
	var stock_vec := stock_ref.position - rg_local
	var stock_dist_world := s * stock_vec.length()
	var stock_parallel_len := s * stock_vec.dot(v_local_dir)
	var raw_shoulder_vec := raw_shoulder - rh_pos
	var raw_shoulder_proj := raw_shoulder_vec - v_world_dir * raw_shoulder_vec.dot(v_world_dir)
	var perp_radius_sq := stock_dist_world * stock_dist_world - stock_parallel_len * stock_parallel_len
	if perp_radius_sq < 0.0001:
		perp_radius_sq = 0.0001
	var perp_radius := sqrt(perp_radius_sq)
	var perp_dir := raw_shoulder_proj.normalized()
	if perp_dir.length_squared() < 0.0001:
		perp_dir = (Vector3(1.0, 0.0, 1.0).slide(v_world_dir)).normalized()
	shoulder_pos = rh_pos + v_world_dir * stock_parallel_len + perp_dir * perp_radius
	var stock_perp := stock_vec.slide(v_local_dir).normalized()
	if stock_perp.length_squared() < 0.0001:
		stock_perp = Vector3(0.0, 1.0, 0.0).slide(v_local_dir).normalized()
	var shoulder_vec := shoulder_pos - rh_pos
	var shoulder_perp := shoulder_vec.slide(v_world_dir).normalized()
	if shoulder_perp.length_squared() < 0.0001:
		shoulder_perp = Vector3(0.0, 1.0, 0.0).slide(v_world_dir).normalized()
	var stock_aligned_perp := r0 * stock_perp
	var roll := stock_aligned_perp.signed_angle_to(shoulder_perp, v_world_dir)
	var r := Basis(Quaternion(v_world_dir, roll)) * r0
	var weapon_basis := r.scaled(Vector3.ONE * s)
	rifle_root.position = Vector3.ZERO
	weapon_offset.global_basis = weapon_basis
	weapon_offset.global_position = rh_pos - weapon_basis * rg_local
	weapon_offset.force_update_transform()
	if muzzle_marker != null:
		rifle_root.force_update_transform()
		var barrel_dir := (muzzle_marker.global_position - stock_ref.global_position).normalized()
		rifle_root.global_position += barrel_dir * 0.40
	return true

#endregion


#region ENTORNO (agua, temperatura)
func _update_water_state(delta: float) -> void:
	# Stored garments must dry even when skin and equipped clothes are dry,
	# and remain protected from rain outside the pack.
	var stored_dry_rate := 0.0035 + maxf(0.0, _ambient_temperature() - 10.0) * 0.0007
	_dry_inventory_items(delta * stored_dry_rate * 0.4)
	_water_notice_cooldown = max(0.0, _water_notice_cooldown - delta)
	_sample_wading_depth(delta)
	if is_in_water:
		wetness = min(1.0, wetness + delta * (0.38 + _water_depth * 0.55))
		_soaked_each_equipped(delta * (0.38 + _water_depth * 0.55))
		stats.energy = max(0.0, stats.energy - delta * 0.018 * (0.8 + _water_depth))
		stats.body_temperature = max(32.0, stats.body_temperature - delta * 0.013 * (0.5 + wetness + _water_depth))
		_stats_emit_timer += delta
		if _stats_emit_timer >= 0.25:
			_stats_emit_timer = 0.0
			_recalculate_warmth(false)
			stats.wetness = _effective_wetness()
			stats.changed.emit()
		if _water_notice_cooldown <= 0.0:
			notice.emit(GameLang.t("Te mojas. La ropa fria te roba calor.", "You get wet. Cold clothes steal your heat."))
			_water_notice_cooldown = 8.0
	else:
		if wetness <= 0.0 and not _any_equipped_wet():
			return
		# Rain/snow keeps clothes wet — Main refreshes _rain_wetting each
		# weather tick; without this gate the per-frame dry rate (~0.1/s)
		# outran the 2-second rain wet gain and clothes never got wet.
		if _rain_wetting:
			# stats.tick keeps drying its own wetness copy — pin it back to
			# the real (clothes + skin) value each frame while it rains.
			stats.wetness = _effective_wetness()
			return
		var ambient: float = _ambient_temperature()
		# Secado ambiental lento: ropa al aire tarda minutos (empapada→seca
		# ~2-5 min segun temperatura); junto al fuego sigue siendo rapido
		# via apply_warmth_drying.
		var dry_rate: float = 0.0035 + max(0.0, (ambient - 10.0)) * 0.0007
		wetness = max(0.0, wetness - delta * dry_rate)
		_dry_each_equipped(delta * dry_rate)
		_recalculate_warmth(false)
		stats.wetness = _effective_wetness()
		if wetness > 0.05:
			stats.body_temperature = max(32.0, stats.body_temperature - delta * 0.005 * wetness)
			_stats_emit_timer += delta
			if _stats_emit_timer >= 0.25:
				_stats_emit_timer = 0.0
				stats.changed.emit()

# Peso de cobertura de cada slot sobre la humedad efectiva del cuerpo.
const SLOT_WET_WEIGHT := {"torso": 0.35, "legs": 0.30, "feet": 0.10, "hands": 0.10, "head": 0.15}

func _equipped_item_for_slot(slot: String):
	if inventory == null:
		return null
	var equipped_name := equipped_backpack if slot == "backpack" else str(_equipped_slots.get(slot, ""))
	if equipped_name.is_empty():
		return null
	for it in inventory.items:
		if it != null and str(it.get_meta("equipped_slot", "")) == slot and str(it.item_name) == equipped_name:
			return it
	for it in inventory.items:
		if it != null and str(it.item_name) == equipped_name and str(it.get_meta("equipped_slot", "")) == "" \
				and (slot != "backpack" or it.item_type == "backpack"):
			return it
	return null

func _effective_wetness() -> float:
	# La humedad que enfría es la de la ropa encima; la piel descubierta usa
	# la humedad corporal. Así una muda seca se refleja al instante.
	var eff := 0.0
	for slot in SLOT_WET_WEIGHT:
		var item = _equipped_item_for_slot(slot)
		eff += (item.wetness if item != null else wetness) * float(SLOT_WET_WEIGHT[slot])
	return clampf(eff, 0.0, 1.0)

func _any_equipped_wet() -> bool:
	for slot in SLOT_WET_WEIGHT:
		var item = _equipped_item_for_slot(slot)
		if item != null and item.wetness > 0.001:
			return true
	return false

func _water_resist_for(item_name: String) -> float:
	var r := float(CLOTHING_WATER_RESIST.get(item_name, 0.0))
	if r > 0.0 and str(_equipped_pelt.get(item_name, "")) == "oso":
		r += 0.10
	return clampf(r, 0.0, 0.85)

func _soaked_each_equipped(amount: float) -> void:
	for slot in SLOT_WET_WEIGHT:
		var item = _equipped_item_for_slot(slot)
		if item != null:
			item.wetness = minf(1.0, item.wetness + amount * (1.0 - _water_resist_for(str(item.item_name))))

func _dry_each_equipped(amount: float) -> void:
	for slot in SLOT_WET_WEIGHT:
		var item = _equipped_item_for_slot(slot)
		if item != null:
			item.wetness = maxf(0.0, item.wetness - amount)

func _dry_inventory_items(amount: float) -> void:
	# La ropa guardada en la mochila también se seca poco a poco, más lento
	# que la equipada al ir doblada dentro; sin ella quedaría mojada para siempre.
	if inventory == null:
		return
	for it in inventory.items:
		if it == null or float(it.wetness) <= 0.0:
			continue
		if str(it.get_meta("equipped_slot", "")) != "":
			continue
		it.wetness = maxf(0.0, float(it.wetness) - amount)

func apply_precipitation_wetness(gain: float) -> void:
	# La lluvia empapa la ropa equipada; la piel solo se moja donde queda
	# descubierta (más un poco de traspaso bajo la ropa empapada). Las prendas
	# de piel repelen parte del agua y también dejan pasar menos a la piel.
	var covered := 0.0
	var covered_leaky := 0.0
	for slot in SLOT_WET_WEIGHT:
		var item = _equipped_item_for_slot(slot)
		if item != null:
			var resist := _water_resist_for(str(item.item_name))
			item.wetness = minf(1.0, item.wetness + gain * (1.0 - resist))
			covered += float(SLOT_WET_WEIGHT[slot])
			covered_leaky += float(SLOT_WET_WEIGHT[slot]) * (1.0 - resist)
	wetness = minf(1.0, wetness + gain * ((1.0 - covered) + 0.2 * covered_leaky))
	_recalculate_warmth(false)
	if stats != null:
		stats.wetness = _effective_wetness()

func apply_warmth_drying(amount: float) -> void:
	# Fuego/antorcha: seca la piel y la ropa equipada por igual, y un poco la
	# que va guardada en la mochila.
	wetness = maxf(0.0, wetness - amount)
	_dry_each_equipped(amount)
	_dry_inventory_items(amount * 0.4)
	_recalculate_warmth(false)
	if stats != null:
		stats.wetness = _effective_wetness()

func _sample_wading_depth(delta: float) -> void:
	_water_query_timer += delta
	if _overboard_velocity.is_finite() and _is_falling_from_height:
		# A fast descent can pass through the entire shallow-water band
		# between two ordinary depth samples.
		_water_query_timer = .25 if global_position.y <= _swim_surface_y() + .04 else 0.0
	if is_instance_valid(rowing_boat):
		_water_depth = 0.0
		is_in_water = false
		_water_sink = 0.0
	elif _water_query_timer >= 0.25:
		_water_query_timer = 0.0
		_water_depth = _query_river_depth()
		is_in_water = _water_depth > 0.02
		if is_in_water and _overboard_velocity.is_finite():
			var contact := Vector3(global_position.x, _swim_surface_y(), global_position.z)
			WaterContact.splash(get_tree().current_scene, contact)
			_play_water_splash_sound(contact)
		_update_swimming_state()
	if is_in_water:
		_water_motion_effects(delta)
	elif _last_water_pos.is_finite():
		_last_water_pos = Vector3.INF
		_water_motion_pause = 0.0
		_raised_swim_hands = 0
		_water_step_timer = 0.0

# The same samples drive the local body and interpolated humans/bots. An
# unchanged pose packet, a spawn or a position correction is not a stride.
func _water_motion_effects(delta: float) -> void:
	var previous := _last_water_pos
	_last_water_pos = global_position
	_water_step_timer = maxf(0., _water_step_timer - delta)
	if not previous.is_finite() or delta <= 0. or is_dead or is_sitting or is_sleeping or is_prone \
			or is_jumping or (is_puppet and _puppet_anim.findn("jump") >= 0):
		_raised_swim_hands = 0
		_water_motion_pause = 0.
		return
	var motion := global_position - previous
	motion.y = 0.
	# Offline puppets only advance on simulation ticks. Dividing a whole
	# 20 Hz step by a single render frame looks like a teleport at 120 Hz.
	if is_puppet and motion.length_squared() < .000001:
		_water_motion_pause = minf(.1, _water_motion_pause + delta)
		return
	motion /= delta + _water_motion_pause
	_water_motion_pause = 0.
	var speed := motion.length()
	if speed < .4 or speed > 9.:
		_raised_swim_hands = 0
		return
	var world := get_tree().current_scene
	if world == null or (world.get("net") != null and world.net.is_dedicated_server):
		return
	if is_puppet:
		var view := get_viewport().get_camera_3d()
		if view and view.global_position.distance_squared_to(global_position) > 60.*60.:
			return
	if _is_swimming or (is_puppet and _puppet_anim.contains("swim")):
		_swim_contacts(world, motion)
		return
	_raised_swim_hands = 0
	if _water_step_timer > 0. or (not is_puppet and not is_on_floor()):
		return
	_water_step_timer = clampf(.95 / speed, .28, .65)
	_water_step_left = not _water_step_left
	var side := -1. if _water_step_left else 1.
	var foot := global_position + global_basis.x.normalized() * side * .16
	if is_instance_valid(_hand_skeleton):
		var name_ := "mixamorig:LeftFoot" if _water_step_left else "mixamorig:RightFoot"
		var bone := _hand_skeleton.find_bone(_resolve_mixamo_bone_name(_hand_skeleton, name_))
		if bone >= 0:
			foot = _hand_skeleton.global_transform * _hand_skeleton.get_bone_global_pose(bone).origin
	var strength := clampf(speed / 5., .2, .8) * lerpf(1., .45, clampf(_water_depth / 1.2, 0., 1.))
	_splash_at_surface(world, foot, strength, motion)

func _splash_at_surface(world: Node, point: Vector3, strength: float, motion: Vector3, kind := WaterContact.Source.STEP) -> void:
	# A hand can land on the bank even while the capsule is in the river.
	# Only resample on contact, not on every animation frame.
	var surface := GameConst.water_contact_height(world, point)
	if is_finite(surface) and global_position.y <= surface + .15:
		point.y = surface
		WaterContact.splash(world, point, strength, motion, kind)

func _swim_contacts(world: Node, motion: Vector3) -> void:
	var waterline := _swim_surface_y()
	if global_position.y >= waterline:
		return
	if _water_step_timer <= 0.:
		_water_step_timer = .46
		_splash_at_surface(world, global_position, .24, -motion, WaterContact.Source.WAKE)
	if not is_instance_valid(_hand_skeleton):
		return
	# Arm a wrist above the surface and splash only on the downward crossing.
	for side in 2:
		var bone := _hand_bone_idx if side == 0 else _left_hand_bone_idx
		if bone < 0:
			continue
		var wrist := _hand_skeleton.global_transform * _hand_skeleton.get_bone_global_pose(bone).origin
		var bit := 1 << side
		if wrist.y > waterline + .035:
			_raised_swim_hands |= bit
		elif wrist.y <= waterline and _raised_swim_hands & bit:
			_raised_swim_hands &= ~bit
			_splash_at_surface(world, wrist, .47, -motion)

func _update_swimming_state() -> void:
	if is_puppet:
		return
	if _is_swimming:
		if not is_in_water or _water_depth <= SWIM_EXIT_DEPTH or is_dead \
				or is_sitting or is_prone or is_sleeping:
			_is_swimming = false
	elif is_in_water and _water_depth >= SWIM_ENTER_DEPTH \
			and not is_dead and not is_sitting and not is_prone and not is_sleeping:
		_is_swimming = true
		# Aterrizar en agua cancela la caida: ni daño residual ni animacion de bajada.
		is_jumping = false
		_jump_apex = false
		_is_falling_from_height = false
		_max_fall_height = 0.0

func _swim_surface_y() -> float:
	var scene := get_tree().current_scene
	if scene != null and scene.has_method("get_river_surface_y_at"):
		return float(scene.call("get_river_surface_y_at", global_position))
	return global_position.y + _water_depth

func _update_water_sink(delta: float) -> void:
	var target := -0.8 * _water_depth if is_in_water else 0.0
	# Real beds already lower the feet. Keep the legacy visual offset only
	# in standalone scenes that still use a flat walk plane.
	if is_in_water:
		var scene := get_tree().current_scene
		if Coast.BOUNDS.has_point(Vector2(global_position.x,global_position.z)) or (scene != null and scene.has_method("has_physical_riverbed") and scene.has_physical_riverbed()):
			target = 0.0
	if _is_swimming:
		target = 0.0
	_water_sink = lerpf(_water_sink, target, minf(1.0, delta * 5.0))

func _query_river_depth() -> float:
	var scene := get_tree().current_scene
	if scene != null and scene.has_method("get_sea_depth_at"):
		var sea: float = scene.get_sea_depth_at(global_position)
		if sea > 0:
			return GameConst.wading_depth(scene, global_position, sea)
	if scene != null and scene.has_method("get_river_depth_at"):
		return GameConst.wading_depth(scene, global_position, float(scene.call("get_river_depth_at", global_position)))
	return 0.0

func _ambient_temperature() -> float:
	var ambient: float = 12.0
	var scene := get_tree().current_scene
	if scene != null and scene.has_method("get_day_cycle"):
		var dc = scene.call("get_day_cycle")
		if dc != null and dc.has_method("get_ambient_temperature"):
			ambient = float(dc.call("get_ambient_temperature"))
	if scene != null and scene.has_method("get_hud"):
		var hud = scene.call("get_hud")
		if hud != null and hud.get("_real_temp_parsed") != null and float(hud.get("_real_temp_parsed")) != -999.0:
			ambient = float(hud.get("_real_temp_parsed"))
	return ambient

func _is_barefoot() -> bool:
	return str(_equipped_slots.get("feet", "")).is_empty()

func _is_on_walkable_ground() -> bool:
	return is_on_floor()

func _update_barefoot(delta: float) -> void:
	if stats == null or is_dead or is_puppet:
		return
	_feet_notice_timer = maxf(0.0, _feet_notice_timer - delta)
	_feet_cold_notice_timer = maxf(0.0, _feet_cold_notice_timer - delta)
	var barefoot := _is_barefoot()
	var abusing := barefoot and is_moving and _is_on_walkable_ground() and not is_in_water
	if abusing:
		stats.feet_wound = minf(100.0, stats.feet_wound + (FEET_WOUND_RUN_RATE if is_sprinting else FEET_WOUND_WALK_RATE) * delta)
		if stats.feet_wound >= FEET_WOUND_THRESHOLD:
			if not _feet_wounded_notice:
				_feet_wounded_notice = true
				notice.emit(GameLang.t("Tienes los pies heridos por ir descalzo. Cada paso duele.", "Your feet are hurt from going barefoot. Every step hurts."))
			stats.health = maxf(0.0, stats.health - (FEET_DPS_RUN if is_sprinting else FEET_DPS_WALK) * delta)
			_feet_emit_timer += delta
			if _feet_emit_timer >= 0.5:
				_feet_emit_timer = 0.0
				stats.changed.emit()
			if _feet_notice_timer <= 0.0:
				_feet_notice_timer = 25.0
				notice.emit(GameLang.t("Correr descalzo desgarra tus pies.", "Running barefoot tears your feet.") if is_sprinting else GameLang.t("Caminar descalzo te daña los pies.", "Walking barefoot hurts your feet."))
			if is_sprinting:
				_feet_blood_timer -= delta
				if _feet_blood_timer <= 0.0:
					_feet_blood_timer = 0.45
					_spawn_blood_splatter(global_position + Vector3(0, 0.08, 0), 0.45)
	else:
		var recovery := 2.0 if not barefoot else 0.35
		stats.feet_wound = maxf(0.0, stats.feet_wound - recovery * delta)
		if stats.feet_wound < FEET_WOUND_THRESHOLD:
			_feet_wounded_notice = false
	# Calzado mojado enfría los pies como ir descalzo, en proporción a su
	# humedad (hasta un 65% del efecto); seco o mojado en charcos cuenta igual.
	var feet_cover_wet := 0.0
	if not barefoot:
		var feet_item = _equipped_item_for_slot("feet")
		if feet_item != null:
			feet_cover_wet = float(feet_item.wetness)
	var feet_chill := 1.0 if barefoot else feet_cover_wet * 0.65
	var cur_main := get_tree().current_scene if is_inside_tree() and get_tree() != null else null
	if cur_main != null and cur_main.has_method("_is_near_pelt_lined_shelter") and bool(cur_main._is_near_pelt_lined_shelter(global_position)):
		feet_chill = 0.0
	if feet_chill > 0.0 and _is_on_walkable_ground() and not is_in_water:
		var ambient := _ambient_temperature()
		if ambient < FEET_COLD_AMBIENT:
			stats.body_temperature = maxf(31.0, stats.body_temperature - (FEET_COLD_AMBIENT - ambient) * 0.0025 * feet_chill * delta)
			if _feet_cold_notice_timer <= 0.0:
				_feet_cold_notice_timer = 40.0
				notice.emit(GameLang.t("El frío cala en tus pies descalzos.", "The cold seeps into your bare feet.") if barefoot else GameLang.t("El calzado mojado te hiela los pies.", "Wet footwear freezes your feet."))

func _create_body() -> void:
	floor_max_angle = deg_to_rad(65.0)
	# La rampa y los módulos escaneados del muelle tienen pequeñas juntas.
	# El mismo snap de la regresión del embarcadero evita perder el suelo
	# durante un paso normal; no añade suelo ficticio sobre el agua.
	floor_snap_length = 0.45
	_collision_shape = CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = GameConst.CHARACTER_RADIUS
	capsule.height = GameConst.character_height()
	_collision_shape.shape = capsule
	_collision_shape.position.y = GameConst.CHARACTER_FOOT_CLEARANCE + capsule.height*.5
	add_child(_collision_shape)
	_cached_rids_dirty = true

	var mesh := MeshInstance3D.new()
	var capsule_mesh := CapsuleMesh.new()
	capsule_mesh.radius = GameConst.CHARACTER_RADIUS
	capsule_mesh.height = 1.65
	mesh.mesh = capsule_mesh
	mesh.position.y = 0.9
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.16, 0.18, 0.16)
	material.roughness = 0.95
	mesh.material_override = material
	mesh.visible = false
	add_child(mesh)
	body_mesh = mesh

	camera = Camera3D.new()
	camera.name = "Camera3D"
	camera.current = true
	camera.far = 500.0
	camera.position = THIRD_PERSON_CAMERA_POS
	add_child(camera)

	audio_listener = AudioListener3D.new()
	audio_listener.name = "AudioListener3D"
	camera.add_child(audio_listener)
	audio_listener.make_current()

	raycast = InteractionRaycastScript.new()
	raycast.name = "InteractionRaycast"
	raycast.interaction_distance = interaction_distance
	raycast.collide_with_areas = true
	camera.add_child(raycast)

	flashlight = SpotLight3D.new()
	flashlight.name = "Flashlight"
	flashlight.visible = false
	flashlight.light_energy = 3.0
	flashlight.spot_range = 18.0
	flashlight.spot_angle = 35.0
	flashlight.rotation_degrees.x = -8.0
	camera.add_child(flashlight)
	torch_light = OmniLight3D.new()
	torch_light.name = "TorchLight"
	torch_light.visible = false
	torch_light.light_energy = 5.0
	torch_light.omni_range = 22.0
	torch_light.omni_attenuation = 0.8
	torch_light.light_color = Color(1.0, 0.7, 0.3)
	torch_light.shadow_enabled = false
	_create_third_person_model()
	# torch_light will be re-parented to _torch_hand_root after model creation

func _add_starting_items() -> void:
	var shirt = ItemScript.create("Camiseta", "clothing", 0.3, 1, 0.05)
	shirt.set_meta("equipped_slot", "torso")
	inventory.add_item(shirt)
	var pants = ItemScript.create("Pantalones", "clothing", 0.5, 1, 0.10)
	pants.set_meta("equipped_slot", "legs")
	inventory.add_item(pants)
	var shoes = ItemScript.create("Zapatillas", "clothing", 0.4, 1, 0.08)
	shoes.set_meta("equipped_slot", "feet")
	inventory.add_item(shoes)

func _create_third_person_model() -> void:
	var character: Node3D = null
	# Always use player_with_clothes.glb for the in-game model
	var model_path := GameConst.PLAYER_MODEL
	# Puppet: use puppet_model_path if set
	if is_puppet and not puppet_model_path.is_empty():
		model_path = puppet_model_path
	character = _load_external_node3d(model_path)
	if character != null:
		third_person_loaded_path = model_path
	if character == null:
		# Fallback: try default candidates
		for candidate in THIRD_PERSON_MODEL_CANDIDATES:
			character = _load_external_node3d(candidate)
			if character != null:
				third_person_loaded_path = candidate
				break
	if character != null:
		character.name = "ThirdPersonCharacter"
		character.visible = false
		character.position = Vector3.ZERO
		character.rotation_degrees = Vector3(0.0, 180.0, 0.0)
		is_clothing_model = true
		add_child(character)
		third_person_model = character
		_anim_skel_dirty = true  # Invalida cache al cambiar el modelo
		_prev_anim_name = ""
		_hide_third_person_held_props(character)
		_hide_third_person_export_helpers(character)
		is_custom_character = false
		# Calculate and apply scale after adding to scene tree so skeleton poses are valid
		var character_scale: float = MIXAMO_CHARACTER_SCALE
		character.scale = Vector3.ONE * character_scale
		if is_custom_character:
			# Custom characters Body mesh lacks geometry under clothing (head-only).
			# Clone Desnudo_* meshes from player_with_clothes.glb as the nude body.
			_create_custom_desnudo_meshes(character_scale)
		# Only init survival clothing for the adapted player_with_clothes model.
		# Custom characters (Remy, personaje2) are complete models without the
		# survival clothing node structure.
		if is_clothing_model:
			_init_survival_clothing(character)
			_apply_character_colors()
		if not is_puppet:
			if is_clothing_model or is_custom_character:
				# Ensure default clothing is in inventory and equipped
				if inventory != null:
					var has_camiseta := false
					var has_pantalones := false
					var has_zapatillas := false
					for item in inventory.items:
						if str(item.item_name) == "Camiseta": has_camiseta = true
						if str(item.item_name) == "Pantalones": has_pantalones = true
						if str(item.item_name) == "Zapatillas": has_zapatillas = true
					if not has_camiseta:
						inventory.add_item(ItemScript.create("Camiseta", "clothing", 0.3, 1, 0.0))
					if not has_pantalones:
						inventory.add_item(ItemScript.create("Pantalones", "clothing", 0.4, 1, 0.0))
					if not has_zapatillas:
						inventory.add_item(ItemScript.create("Zapatillas", "clothing", 0.3, 1, 0.0))
				# Equip default clothing items
				for item in inventory.items:
					if DEFAULT_CLOTHING.has(str(item.item_name)):
						var _def_color: Color = item.get_meta("clothing_color", Color(0, 0, 0, 0))
						item.set_meta("clothing_camo", clothing_has_camo(str(item.item_name), item))
						equip_clothing(str(item.item_name), _def_color, item)
		else:
			if is_clothing_model or is_custom_character:
				# Puppet: equip default clothing directly without inventory
				equip_clothing("Camiseta")
				equip_clothing("Pantalones")
				equip_clothing("Zapatillas")
		_create_third_person_item_slots()
		_setup_third_person_animation(character)
		_align_third_person_model_to_ground()
		if not is_puppet and third_person_model != null:
			third_person_model.visible = true
	return
	_create_procedural_third_person_model()

func _create_procedural_third_person_model() -> void:
	var rig := Node3D.new()
	rig.name = "ThirdPersonAnimatedRig"
	rig.visible = false
	add_child(rig)
	third_person_model = rig
	_anim_skel_dirty = true  # Invalida cache al cambiar el modelo
	_prev_anim_name = ""

	_add_held_box(rig, "RigTorso", Vector3(0.42, 0.72, 0.24), Vector3(0.0, 1.18, 0.0), Color(0.62, 0.45, 0.20), Vector3.ZERO)
	_add_held_sphere(rig, "RigHead", Vector3(0.18, 0.18, 0.18), Vector3(0.0, 1.68, 0.0), Color(0.45, 0.34, 0.25), Vector3.ZERO)

	third_person_left_arm = Node3D.new()
	third_person_left_arm.name = "RigLeftArmPivot"
	third_person_left_arm.position = Vector3(-0.29, 1.44, 0.0)
	rig.add_child(third_person_left_arm)
	_add_held_cylinder(third_person_left_arm, "RigLeftArm", 0.055, 0.58, Vector3(0.0, -0.29, 0.0), Color(0.49, 0.36, 0.24), Vector3.ZERO)

	third_person_right_arm = Node3D.new()
	third_person_right_arm.name = "RigRightArmPivot"
	third_person_right_arm.position = Vector3(0.29, 1.44, 0.0)
	rig.add_child(third_person_right_arm)
	_add_held_cylinder(third_person_right_arm, "RigRightArm", 0.055, 0.58, Vector3(0.0, -0.29, 0.0), Color(0.49, 0.36, 0.24), Vector3.ZERO)

	third_person_left_leg = Node3D.new()
	third_person_left_leg.name = "RigLeftLegPivot"
	third_person_left_leg.position = Vector3(-0.13, 0.84, 0.0)
	rig.add_child(third_person_left_leg)
	_add_held_cylinder(third_person_left_leg, "RigLeftLeg", 0.065, 0.72, Vector3(0.0, -0.36, 0.0), Color(0.11, 0.13, 0.14), Vector3.ZERO)

	third_person_right_leg = Node3D.new()
	third_person_right_leg.name = "RigRightLegPivot"
	third_person_right_leg.position = Vector3(0.13, 0.84, 0.0)
	rig.add_child(third_person_right_leg)
	_add_held_cylinder(third_person_right_leg, "RigRightLeg", 0.065, 0.72, Vector3(0.0, -0.36, 0.0), Color(0.11, 0.13, 0.14), Vector3.ZERO)
	_create_third_person_item_slots()

func _create_third_person_item_slots() -> void:
	if third_person_model == null:
		return
	third_person_hand_item_root = Node3D.new()
	third_person_hand_item_root.name = "HandsSocket"
	third_person_hand_item_root.position = Vector3(0.29, 1.15, -0.16)
	third_person_hand_item_root.rotation_degrees = Vector3(8.0, 188.0, -8.0)
	third_person_model.add_child(third_person_hand_item_root)
	if hands != null and hands.has_method("register_socket"):
		hands.register_socket(third_person_hand_item_root, Vector3(0.0, 0.0, -0.10), Vector3(0.0, 0.0, 0.0), Vector3.ONE * 0.55)

	_torch_hand_root = Node3D.new()
	_torch_hand_root.name = "TorchHandSocket"
	third_person_model.add_child(_torch_hand_root)
	if torch_light != null:
		third_person_model.add_child(torch_light)
		torch_light.position = Vector3(0.0, 1.8, -1.2)

	third_person_back_item_root = Node3D.new()
	third_person_back_item_root.name = "BackpackSocket"
	third_person_back_item_root.position = Vector3(0.0, -0.05, -0.18)
	third_person_back_item_root.rotation_degrees = Vector3(0.0, 0.0, 0.0)
	third_person_model.add_child(third_person_back_item_root)
	_spine_skeleton = _find_skeleton(third_person_model)
	_spine_bone_idx = -1
	if _spine_skeleton != null:
		for bone_name in ["mixamorig:Spine2", "mixamorig:Spine1", "mixamorig:Spine", "mixamorig_Spine2", "mixamorig_Spine1", "mixamorig_Spine", "Spine2", "Spine1", "Spine"]:
			_spine_bone_idx = _spine_skeleton.find_bone(bone_name)
			if _spine_bone_idx != -1:
				break
	_bind_backpack_socket()
	_hand_skeleton = _spine_skeleton
	_hand_bone_idx = -1
	_left_hand_bone_idx = -1
	if _hand_skeleton != null:
		for bone_name in ["mixamorig:RightHand", "mixamorig_RightHand", "RightHand"]:
			_hand_bone_idx = _hand_skeleton.find_bone(bone_name)
			if _hand_bone_idx != -1:
				break
		for bone_name in ["mixamorig:LeftHand", "mixamorig_LeftHand", "LeftHand"]:
			_left_hand_bone_idx = _hand_skeleton.find_bone(bone_name)
			if _left_hand_bone_idx != -1:
				break
	if _left_hand_bone_idx >= 0 and _drink_hand_root == null:
		_drink_hand_root = Node3D.new()
		_drink_hand_root.name = "DrinkHandSocket"
		third_person_model.add_child(_drink_hand_root)
	if _hand_skeleton != null:
		_grip_modifier = preload("res://scripts/HeldGripModifier.gd").new()
		_grip_modifier.name = "HeldGripModifier"
		_grip_modifier.controller = self
		_hand_skeleton.add_child(_grip_modifier)
	_head_skeleton = _spine_skeleton
	_head_bone_idx = -1
	if _head_skeleton != null:
		for bone_name in ["mixamorig:Head", "mixamorig_Head", "Head", "head", "Cabeza"]:
			_head_bone_idx = _head_skeleton.find_bone(bone_name)
			if _head_bone_idx != -1:
				break
	_bind_headwear_socket_signal()

	var head_socket := _create_equipment_socket("HeadSocket", Vector3(0.0, 1.72, -0.02), Vector3.ZERO)
	var chest_socket := _create_equipment_socket("ChestSocket", Vector3(0.0, 1.24, -0.18), Vector3.ZERO)
	var primary_socket := _create_equipment_socket("PrimaryWeaponSocket", Vector3(0.32, 1.16, 0.22), Vector3(18.0, 8.0, -22.0))
	var secondary_socket := _create_equipment_socket("SecondaryWeaponSocket", Vector3(-0.32, 1.16, 0.22), Vector3(18.0, -8.0, 22.0))
	var belt_socket := _create_equipment_socket("BeltSocket", Vector3(0.30, 0.90, -0.05), Vector3.ZERO)
	_create_equipment_socket("FeetSocket", Vector3(0.0, 0.0, 0.04), Vector3.ZERO)
	if equipment != null and equipment.has_method("register_socket"):
		equipment.register_socket("backpack", third_person_back_item_root, Vector3(0.0, 0.0, 0.0), Vector3(8.0, 180.0, 0.0), Vector3.ONE * 0.24)
		equipment.register_socket("head", head_socket)
		equipment.register_socket("chest", chest_socket)
		equipment.register_socket("primary_weapon", primary_socket)
		equipment.register_socket("secondary_weapon", secondary_socket)
		equipment.register_socket("belt", belt_socket)

func _create_equipment_socket(socket_name: String, pos: Vector3, rot: Vector3) -> Node3D:
	var socket := Node3D.new()
	socket.name = socket_name
	socket.position = pos
	socket.rotation_degrees = rot
	third_person_model.add_child(socket)
	return socket

func _setup_third_person_animation(character: Node3D) -> void:
	third_person_animation_player = _find_animation_player(character)
	if third_person_animation_player == null:
		# The adapted model (player_with_clothes.glb) is exported without an
		# AnimationPlayer, so it would stay frozen in T-pose. Create one that
		# drives the model's skeleton; the external Mixamo animations below are
		# retargeted onto it exactly as they are for inicio.glb.
		var skeleton := _find_skeleton(character)
		if skeleton == null:
			return
		var created := AnimationPlayer.new()
		created.name = "ThirdPersonAnimationPlayer"
		character.add_child(created)
		created.root_node = created.get_path_to(character)
		third_person_animation_player = created
	if third_person_animation_player != null and not third_person_animation_player.mixer_applied.is_connected(_on_third_person_mixer_applied):
		third_person_animation_player.mixer_applied.connect(_on_third_person_mixer_applied)
	# Load pre-built AnimationLibrary and retarget each animation to the character skeleton
	var debug_skel := _find_skeleton(character)
	if debug_skel != null:
		var debug_root := third_person_animation_player.root_node
		var debug_anim_root: Node = third_person_animation_player.get_node_or_null(debug_root) if not debug_root.is_empty() else third_person_animation_player
		if debug_anim_root == null:
			debug_anim_root = third_person_animation_player
		var debug_skel_path := str(debug_anim_root.get_path_to(debug_skel))
	var lib: AnimationLibrary = AnimationLibrary.new()
	var skip_post_process := [THIRD_PERSON_EXTERNAL_SLEEP_ANIMATION, THIRD_PERSON_EXTERNAL_SIT_ANIMATION, THIRD_PERSON_EXTERNAL_RIFLE_SIT_ANIMATION, THIRD_PERSON_EXTERNAL_RIFLE_PRONE_ANIMATION, THIRD_PERSON_EXTERNAL_RIFLE_GETUP_ANIMATION, THIRD_PERSON_EXTERNAL_RIFLE_SIT_FIRE_ANIMATION, THIRD_PERSON_EXTERNAL_RIFLE_PRONE_FIRE_ANIMATION]
	if _third_person_animation_library == null:
		_third_person_animation_library = load("res://assets/animations/third_person_animations.res")
	for anim_name in _third_person_animation_library.get_animation_list():
		var src_anim: Animation = _third_person_animation_library.get_animation(anim_name)
		if src_anim == null:
			continue
		var copied := src_anim.duplicate(true)
		copied.loop_mode = Animation.LOOP_NONE
		copied.step = 0.0166667
		_retarget_animation_to_character_skeleton(copied)
		var skel := _find_skeleton(third_person_model)
		# For custom characters, retarget rotation tracks to account for
		# different rest pose rotations between source and target skeletons
		if is_custom_character:
			_retarget_rotation_tracks(copied)
		# For custom characters, remove non-Hips position tracks to prevent
		# bone stretching from mismatched skeleton proportions
		if is_custom_character:
			var _allow_hips_y := anim_name in skip_post_process
			var _sit_fraction := 0.0
			if anim_name == THIRD_PERSON_EXTERNAL_SIT_ANIMATION:
				_sit_fraction = 0.20
			elif anim_name == THIRD_PERSON_EXTERNAL_SLEEP_ANIMATION:
				_sit_fraction = 0.10
			_remove_non_hips_position_tracks(copied, _allow_hips_y, _sit_fraction)
		if anim_name in skip_post_process:
			if copied.length > 5.0:
				copied = _trim_animation(copied, 0.0, 5.0)
				copied.loop_mode = Animation.LOOP_LINEAR
		else:
			if not is_custom_character:
				_remove_root_motion_drift(copied, skel)
			_smooth_loop_boundary(copied)
		lib.add_animation(anim_name, copied)
	third_person_animation_player.add_animation_library("external", lib)
	# Load torch-specific animations from FBX files
	third_person_stairs_animation = preload("res://scripts/StairAnimation.gd").install(self)
	third_person_ladder_animation = preload("res://scripts/LadderClimbAnimation.gd").install(self)
	_load_torch_animations()
	_load_rifle_motion_animations()
	# Pre-cache the fishing rod pose and animations at startup so fishing starts instantly.
	if not is_puppet:
		_preload_rod_pose()
		_load_rod_animations()
	# Warm the rifle model cache at startup so selecting it later is instant.
	if not is_puppet:
		var warm_rifle := _load_external_node3d(REAL_RIFLE_MODEL)
		if warm_rifle != null:
			warm_rifle.queue_free()
	var names := third_person_animation_player.get_animation_list()
	var non_loop_keywords := ["jump", "attack", "punch", "dying", "dead", "drink", "interact", "gather", "plant", "fish", "coger", "recoger", "beber", "muerto", "pegar", "riflefire"]
	for animation_name in names:
		var name_text := String(animation_name)
		var animation := third_person_animation_player.get_animation(animation_name)
		if animation != null:
			var lower := name_text.to_lower()
			var is_non_loop := false
			for kw in non_loop_keywords:
				if lower.find(kw) >= 0:
					is_non_loop = true
					break
			if not is_non_loop:
				animation.loop_mode = Animation.LOOP_LINEAR
		var lower_name := name_text.to_lower()
		if lower_name == "idle" or lower_name.find("idle") >= 0:
			third_person_idle_animation = name_text
			third_person_has_real_idle = true
		if lower_name == "walk" or lower_name.find("walk") >= 0:
			third_person_walk_animation = name_text
		if lower_name == "run" or lower_name.find("run") >= 0:
			third_person_run_animation = name_text
	if third_person_idle_animation.is_empty() and names.size() > 0:
		third_person_idle_animation = ""
	if third_person_walk_animation.is_empty():
		third_person_walk_animation = third_person_run_animation if not third_person_run_animation.is_empty() else (String(names[0]) if names.size() > 0 else "")
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_WALK_ANIMATION):
		third_person_walk_animation = "external/" + THIRD_PERSON_EXTERNAL_WALK_ANIMATION
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_IDLE_ANIMATION):
		third_person_idle_animation = "external/" + THIRD_PERSON_EXTERNAL_IDLE_ANIMATION
		third_person_has_real_idle = true
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_RUN_ANIMATION):
		third_person_run_animation = "external/" + THIRD_PERSON_EXTERNAL_RUN_ANIMATION
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_SNEAK_ANIMATION):
		third_person_sneak_animation = "external/" + THIRD_PERSON_EXTERNAL_SNEAK_ANIMATION
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_SNEAK_WALK_ANIMATION):
		third_person_sneak_walk_animation = "external/" + THIRD_PERSON_EXTERNAL_SNEAK_WALK_ANIMATION
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_LEFT_TURN_ANIMATION):
		third_person_left_turn_animation = "external/" + THIRD_PERSON_EXTERNAL_LEFT_TURN_ANIMATION
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_RIGHT_TURN_ANIMATION):
		third_person_right_turn_animation = "external/" + THIRD_PERSON_EXTERNAL_RIGHT_TURN_ANIMATION
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_PLANT_ANIMATION):
		third_person_plant_animation = "external/" + THIRD_PERSON_EXTERNAL_PLANT_ANIMATION
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_GATHER_ANIMATION):
		third_person_gather_animation = "external/" + THIRD_PERSON_EXTERNAL_GATHER_ANIMATION
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_FISH_ANIMATION):
		third_person_fish_animation = "external/" + THIRD_PERSON_EXTERNAL_FISH_ANIMATION
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_INTERACT_ANIMATION):
		third_person_interact_animation = "external/" + THIRD_PERSON_EXTERNAL_INTERACT_ANIMATION
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_ATTACK_ANIMATION):
		third_person_attack_animation = "external/" + THIRD_PERSON_EXTERNAL_ATTACK_ANIMATION
		var atk_anim := third_person_animation_player.get_animation(third_person_attack_animation)
		if atk_anim != null:
			atk_anim.loop_mode = Animation.LOOP_NONE
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_LOW_HEALTH_ANIMATION):
		third_person_low_health_animation = "external/" + THIRD_PERSON_EXTERNAL_LOW_HEALTH_ANIMATION
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_DYING_ANIMATION):
		third_person_dying_animation = "external/" + THIRD_PERSON_EXTERNAL_DYING_ANIMATION
		var dying_animation := third_person_animation_player.get_animation(third_person_dying_animation)
		if dying_animation != null:
			dying_animation.loop_mode = Animation.LOOP_NONE
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_JUMP_ANIMATION):
		third_person_jump_animation = "external/" + THIRD_PERSON_EXTERNAL_JUMP_ANIMATION
		var jump_animation := third_person_animation_player.get_animation(third_person_jump_animation)
		if jump_animation != null:
			jump_animation.loop_mode = Animation.LOOP_NONE
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_JUMP_DOWN_ANIMATION):
		third_person_jump_down_animation = "external/" + THIRD_PERSON_EXTERNAL_JUMP_DOWN_ANIMATION
		var jump_down_animation := third_person_animation_player.get_animation(third_person_jump_down_animation)
		if jump_down_animation != null:
			jump_down_animation.loop_mode = Animation.LOOP_NONE
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_RIFLE_FIRE_ANIMATION):
		_rifle_fire_animation = "external/" + THIRD_PERSON_EXTERNAL_RIFLE_FIRE_ANIMATION
		var rifle_anim := third_person_animation_player.get_animation(_rifle_fire_animation)
		if rifle_anim != null:
			rifle_anim.loop_mode = Animation.LOOP_NONE
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_RIFLE_LEFT_TURN_ANIMATION):
		_rifle_left_turn_animation = "external/" + THIRD_PERSON_EXTERNAL_RIFLE_LEFT_TURN_ANIMATION
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_RIFLE_RIGHT_TURN_ANIMATION):
		_rifle_right_turn_animation = "external/" + THIRD_PERSON_EXTERNAL_RIFLE_RIGHT_TURN_ANIMATION
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_RIFLE_IDLE_ANIMATION):
		_rifle_idle_animation = "external/" + THIRD_PERSON_EXTERNAL_RIFLE_IDLE_ANIMATION
		var rifle_idle_anim := third_person_animation_player.get_animation(_rifle_idle_animation)
		if rifle_idle_anim != null:
			rifle_idle_anim.loop_mode = Animation.LOOP_LINEAR
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_RIFLE_AIM_IDLE_ANIMATION):
		_rifle_aim_idle_animation = "external/" + THIRD_PERSON_EXTERNAL_RIFLE_AIM_IDLE_ANIMATION
		var rifle_aim_anim := third_person_animation_player.get_animation(_rifle_aim_idle_animation)
		if rifle_aim_anim != null:
			rifle_aim_anim.loop_mode = Animation.LOOP_LINEAR
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_RIFLE_WALK_ANIMATION):
		_rifle_walk_animation = "external/" + THIRD_PERSON_EXTERNAL_RIFLE_WALK_ANIMATION
		var rifle_walk_anim := third_person_animation_player.get_animation(_rifle_walk_animation)
		if rifle_walk_anim != null:
			rifle_walk_anim.loop_mode = Animation.LOOP_LINEAR
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_RIFLE_RUN_ANIMATION):
		_rifle_run_animation = "external/" + THIRD_PERSON_EXTERNAL_RIFLE_RUN_ANIMATION
		var rifle_run_anim := third_person_animation_player.get_animation(_rifle_run_animation)
		if rifle_run_anim != null:
			rifle_run_anim.loop_mode = Animation.LOOP_LINEAR
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_SLEEP_ANIMATION):
		third_person_sleep_animation = "external/" + THIRD_PERSON_EXTERNAL_SLEEP_ANIMATION
		var sleep_anim := third_person_animation_player.get_animation(third_person_sleep_animation)
		if sleep_anim != null:
			sleep_anim.loop_mode = Animation.LOOP_LINEAR
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_SIT_ANIMATION):
		third_person_sit_animation = "external/" + THIRD_PERSON_EXTERNAL_SIT_ANIMATION
		var sit_anim := third_person_animation_player.get_animation(third_person_sit_animation)
		if sit_anim != null:
			sit_anim.loop_mode = Animation.LOOP_LINEAR
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_DRINK_ANIMATION):
		third_person_drink_animation = "external/" + THIRD_PERSON_EXTERNAL_DRINK_ANIMATION
		var drink_anim := third_person_animation_player.get_animation(third_person_drink_animation)
		if drink_anim != null:
			drink_anim.loop_mode = Animation.LOOP_LINEAR
	# Custom drink animation converted from Drinking.fbx, overrides the pre-built one if it loads successfully
	_load_drink_animation()
	# Bare-fist melee punch (Cross Punch.glb). Puppets also need it: the attacker's
	# current_animation name is synced over the network and remote players resolve it
	# against their own animation player.
	_load_punch_animation()
	# Death-by-beating clip (Standing Death Forward 02.glb). Puppets load it too:
	# the server tags melee kills in the death broadcast and remote players play
	# the same retargeted clip instead of the procedural fall.
	_load_melee_death_animation()
	# Hit reaction (Head Hit.glb) — the victim plays it on validated melee
	# damage; the synced anim name makes remote puppets flinch too.
	_load_hit_animation()
	# Shot-received reaction (RecibirDisparo.glb) — rifle hits play the
	# impact-only clip; synced to puppets the same way.
	_load_shot_animation()
	# Cooperative feed gesture (GiveFood.glb) — loaded for puppets too so the
	# giver plays the same synced clip on every client.
	_load_give_food_animation()
	_load_bow_animations()
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_RIFLE_SIT_ANIMATION):
		_rifle_sit_animation = "external/" + THIRD_PERSON_EXTERNAL_RIFLE_SIT_ANIMATION
		var rifle_sit_anim := third_person_animation_player.get_animation(_rifle_sit_animation)
		if rifle_sit_anim != null:
			rifle_sit_anim.loop_mode = Animation.LOOP_LINEAR
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_RIFLE_PRONE_ANIMATION):
		_rifle_prone_animation = "external/" + THIRD_PERSON_EXTERNAL_RIFLE_PRONE_ANIMATION
		var rifle_prone_anim := third_person_animation_player.get_animation(_rifle_prone_animation)
		if rifle_prone_anim != null:
			rifle_prone_anim.loop_mode = Animation.LOOP_LINEAR
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_RIFLE_GETUP_ANIMATION):
		_rifle_getup_animation = "external/" + THIRD_PERSON_EXTERNAL_RIFLE_GETUP_ANIMATION
		var rifle_getup_anim := third_person_animation_player.get_animation(_rifle_getup_animation)
		if rifle_getup_anim != null:
			rifle_getup_anim.loop_mode = Animation.LOOP_NONE
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_RIFLE_SIT_FIRE_ANIMATION):
		_rifle_sit_fire_animation = "external/" + THIRD_PERSON_EXTERNAL_RIFLE_SIT_FIRE_ANIMATION
		var sit_fire_anim := third_person_animation_player.get_animation(_rifle_sit_fire_animation)
		if sit_fire_anim != null:
			sit_fire_anim.loop_mode = Animation.LOOP_LINEAR
	if third_person_animation_player.has_animation("external/" + THIRD_PERSON_EXTERNAL_RIFLE_PRONE_FIRE_ANIMATION):
		_rifle_prone_fire_animation = "external/" + THIRD_PERSON_EXTERNAL_RIFLE_PRONE_FIRE_ANIMATION
		var prone_fire_anim := third_person_animation_player.get_animation(_rifle_prone_fire_animation)
		if prone_fire_anim != null:
			prone_fire_anim.loop_mode = Animation.LOOP_LINEAR
	_motion_animations = CharacterMotions.install(self)
	third_person_eat_animation = _motion("eat_fruit")
	_rifle_idle_animation = _motion("stand_idle", _rifle_idle_animation)
	_rifle_aim_idle_animation = _motion("stand_aim_idle", _rifle_aim_idle_animation)
	_rifle_walk_animation = _motion("walk_forward", _rifle_walk_animation)
	_rifle_run_animation = _motion("run_forward", _rifle_run_animation)
	_rifle_left_turn_animation = _motion("turn_left", _rifle_left_turn_animation)
	_rifle_right_turn_animation = _motion("turn_right", _rifle_right_turn_animation)
	_rifle_reload_animation = _motion("reload_stand", _rifle_reload_animation)
	_rifle_prone_animation = _motion("prone_idle", _rifle_prone_animation)
	_rifle_sit_animation = _motion("kneel_idle", _rifle_sit_animation)
	_rifle_sit_fire_animation = _motion("fire_crouch", _rifle_sit_fire_animation)
	_rifle_prone_fire_animation = _motion("fire_prone", _rifle_prone_fire_animation)
	third_person_low_health_animation = _motion("injured_walk", third_person_low_health_animation)
	if third_person_run_animation.is_empty():
		third_person_run_animation = third_person_walk_animation
	if third_person_sneak_animation.is_empty():
		third_person_sneak_animation = third_person_walk_animation
	if third_person_sneak_walk_animation.is_empty():
		third_person_sneak_walk_animation = third_person_sneak_animation
	if third_person_has_real_idle and not third_person_idle_animation.is_empty():
		third_person_animation_player.play(third_person_idle_animation)
	else:
		third_person_animation_player.stop()

func _trim_animation(animation: Animation, start_time: float, end_time: float) -> Animation:
	var trimmed := Animation.new()
	trimmed.loop_mode = animation.loop_mode
	trimmed.step = animation.step
	var duration := end_time - start_time
	if duration <= 0.0:
		return animation
	for track_index in range(animation.get_track_count()):
		var track_type := animation.track_get_type(track_index)
		var track_path := animation.track_get_path(track_index)
		trimmed.add_track(track_type)
		trimmed.track_set_path(track_index, track_path)
		trimmed.track_set_interpolation_type(track_index, animation.track_get_interpolation_type(track_index))
		var key_count := animation.track_get_key_count(track_index)
		for key_index in range(key_count):
			var key_time := animation.track_get_key_time(track_index, key_index)
			if key_time < start_time or key_time > end_time:
				continue
			var new_time := key_time - start_time
			var key_value: Variant = animation.track_get_key_value(track_index, key_index)
			if track_type == Animation.TYPE_POSITION_3D:
				trimmed.position_track_insert_key(track_index, new_time, key_value)
			elif track_type == Animation.TYPE_ROTATION_3D:
				trimmed.rotation_track_insert_key(track_index, new_time, key_value)
			elif track_type == Animation.TYPE_SCALE_3D:
				trimmed.scale_track_insert_key(track_index, new_time, key_value)
			elif track_type == Animation.TYPE_BLEND_SHAPE:
				trimmed.blend_shape_track_insert_key(track_index, new_time, key_value)
			else:
				trimmed.track_insert_key(track_index, new_time, key_value)
	trimmed.length = duration
	return trimmed

func _remove_non_hips_position_tracks(animation: Animation, allow_hips_y: bool = false, sit_fraction: float = 0.0, preserve_hips_anim_y: bool = false) -> void:
	# For custom characters, retarget position tracks to the target skeleton's
	# rest pose. Animations from a different Mixamo skeleton have bone offsets
	# that don't match Remy's proportions, causing deformation.
	# We keep rotation tracks (universal) and replace position values with
	# the target bone's rest pose position.
	# When allow_hips_y is true (sit/sleep), preserve the Hips Y offset from
	# the animation so the character lowers their body.
	var skeleton := _find_skeleton(third_person_model)
	if skeleton == null:
		return
	# First pass: replace non-Hips position values with rest pose
	for track_index in range(animation.get_track_count()):
		var track_type := animation.track_get_type(track_index)
		if track_type != Animation.TYPE_POSITION_3D:
			continue
		var path_text := str(animation.track_get_path(track_index))
		var is_hips := path_text.find("mixamorig_Hips") >= 0 or path_text.find("mixamorig:Hips") >= 0
		if is_hips:
			# Lock Hips to rest pose position (no root motion)
			# But preserve Y offset for sit/sleep/crouch animations
			var bone_name := "mixamorig_Hips"
			var bone_idx := skeleton.find_bone(bone_name)
			if bone_idx == -1:
				bone_idx = skeleton.find_bone("mixamorig:Hips")
			if bone_idx != -1:
				var rest_pos := skeleton.get_bone_rest(bone_idx).origin
				var key_count := animation.track_get_key_count(track_index)
				if preserve_hips_anim_y:
					# Keep original animation Hips Y (for crouch), lock X/Z to rest
					for key_index in range(key_count):
						var orig_val: Vector3 = animation.track_get_key_value(track_index, key_index)
						animation.track_set_key_value(track_index, key_index, Vector3(rest_pos.x, orig_val.y, rest_pos.z))
				elif allow_hips_y and sit_fraction > 0.0:
					# For sit/sleep, set Hips Y to a fraction of standing height
					# This avoids coordinate system mismatches between source/target skeletons
					var target_y := rest_pos.y * sit_fraction
					for key_index in range(key_count):
						animation.track_set_key_value(track_index, key_index, Vector3(rest_pos.x, target_y, rest_pos.z))
				else:
					for key_index in range(key_count):
						animation.track_set_key_value(track_index, key_index, rest_pos)
			continue
		# Non-Hips: replace with rest pose
		var bone_name := _extract_mixamo_bone_name(path_text)
		if bone_name.is_empty():
			continue
		bone_name = _resolve_mixamo_bone_name(skeleton, bone_name)
		if bone_name.is_empty():
			continue
		var bone_idx := skeleton.find_bone(bone_name)
		if bone_idx == -1:
			continue
		var rest_pos := skeleton.get_bone_rest(bone_idx).origin
		var key_count := animation.track_get_key_count(track_index)
		for key_index in range(key_count):
			animation.track_set_key_value(track_index, key_index, rest_pos)
	# Second pass: remove all SCALE_3D tracks
	for track_index in range(animation.get_track_count() - 1, -1, -1):
		if animation.track_get_type(track_index) == Animation.TYPE_SCALE_3D:
			animation.remove_track(track_index)

# Rebase a preserved Hips Y curve (from _remove_non_hips_position_tracks with
# preserve_hips_anim_y=true) onto the target skeleton's rest height, keeping
# the original relative vertical motion (e.g. a crouch/lean) but anchored to
# the character's actual standing height instead of the source rig's own
# coordinate baseline, which otherwise causes a visible offset/deformation.
# Basis product along the node chain root → node (excluding root's own basis):
# maps positions expressed in `node`'s local space into `root`'s model space.
func _node_chain_basis(root: Node, node: Node3D) -> Basis:
	var chain: Array[Node3D] = []
	var n := node
	while n != null and n != root:
		chain.push_front(n)
		n = n.get_parent()
	var b := Basis.IDENTITY
	for c in chain:
		b = b * c.transform.basis
	return b

# The death clip's hips track lives in the source rig's skeleton space, whose
# axes do not match the target rig (source: +Y is forward, +Z is down after the
# FBX -90°X armature fixup; target: +Y is up). Copying Y→Y leaves the corpse
# floating ~2.7 m up. Convert the delta through world space instead, keeping
# only the vertical drop so the body folds down on top of its network spot.
func _retarget_death_hips_track(animation: Animation, tgt_skel: Skeleton3D, src_anim: Animation, src_skel: Skeleton3D, src_root: Node3D) -> void:
	if tgt_skel == null or src_skel == null or src_anim == null:
		return
	var src_hips := src_skel.find_bone("mixamorig_Hips")
	if src_hips == -1:
		src_hips = src_skel.find_bone("mixamorig:Hips")
	var tgt_hips := tgt_skel.find_bone("mixamorig_Hips")
	if tgt_hips == -1:
		tgt_hips = tgt_skel.find_bone("mixamorig:Hips")
	if src_hips == -1 or tgt_hips == -1:
		return
	var src_basis := _node_chain_basis(src_root, src_skel)
	var tgt_inv := _node_chain_basis(third_person_model, tgt_skel).inverse()
	var src_rest := src_skel.get_bone_rest(src_hips).origin
	var tgt_rest := tgt_skel.get_bone_rest(tgt_hips).origin
	# Read the vertical fall from the untouched source clip…
	var src_vals: Array[Vector3] = []
	for t in range(src_anim.get_track_count()):
		if src_anim.track_get_type(t) != Animation.TYPE_POSITION_3D:
			continue
		var p := str(src_anim.track_get_path(t))
		if p.find("Hips") < 0:
			continue
		var kc := src_anim.track_get_key_count(t)
		for k in range(kc):
			var src_val: Vector3 = src_anim.track_get_key_value(t, k)
			var world_delta := src_basis * (src_val - src_rest)
			src_vals.append(Vector3(0.0, world_delta.y, 0.0))
	# …and write it back into the target clip's hips track (already rest-locked).
	var i := 0
	for t in range(animation.get_track_count()):
		if animation.track_get_type(t) != Animation.TYPE_POSITION_3D:
			continue
		var p := str(animation.track_get_path(t))
		if p.find("Hips") < 0:
			continue
		var kc := animation.track_get_key_count(t)
		for k in range(kc):
			if i < src_vals.size():
				animation.track_set_key_value(t, k, tgt_rest + tgt_inv * src_vals[i])
				i += 1

func _normalize_hips_anim_y_offset(animation: Animation, skeleton: Skeleton3D) -> void:
	if skeleton == null:
		return
	var bone_idx := skeleton.find_bone("mixamorig_Hips")
	if bone_idx == -1:
		bone_idx = skeleton.find_bone("mixamorig:Hips")
	if bone_idx == -1:
		return
	var rest_y := skeleton.get_bone_rest(bone_idx).origin.y
	for track_index in range(animation.get_track_count()):
		if animation.track_get_type(track_index) != Animation.TYPE_POSITION_3D:
			continue
		var path_text := str(animation.track_get_path(track_index))
		if path_text.find("mixamorig_Hips") < 0 and path_text.find("mixamorig:Hips") < 0:
			continue
		var key_count := animation.track_get_key_count(track_index)
		if key_count == 0:
			continue
		var base_y: float = (animation.track_get_key_value(track_index, 0) as Vector3).y
		for key_index in range(key_count):
			var val: Vector3 = animation.track_get_key_value(track_index, key_index)
			animation.track_set_key_value(track_index, key_index, Vector3(val.x, rest_y + (val.y - base_y), val.z))

# Cache for source skeleton rest rotations (from player_with_clothes.glb)
var _source_skeleton_rest_cache: Dictionary = {}
var _source_skeleton_rest_pos_cache: Dictionary = {}

func _get_source_skeleton_rest_rot(bone_name: String) -> Quaternion:
	_load_source_skeleton_cache()
	if _source_skeleton_rest_cache.has(bone_name):
		return _source_skeleton_rest_cache[bone_name]
	return Quaternion.IDENTITY

func _get_source_skeleton_rest_pos(bone_name: String) -> Vector3:
	_load_source_skeleton_cache()
	if _source_skeleton_rest_pos_cache.has(bone_name):
		return _source_skeleton_rest_pos_cache[bone_name]
	return Vector3.ZERO

func _load_source_skeleton_cache() -> void:
	if not _source_skeleton_rest_cache.is_empty():
		return
	var src_model: Node3D = load(GameConst.PLAYER_MODEL).instantiate()
	if src_model == null:
		return
	add_child(src_model)
	var src_skel := _find_skeleton(src_model)
	if src_skel != null:
		for i in range(src_skel.get_bone_count()):
			var bn := src_skel.get_bone_name(i)
			_source_skeleton_rest_cache[bn] = src_skel.get_bone_rest(i).basis.get_rotation_quaternion()
			_source_skeleton_rest_pos_cache[bn] = src_skel.get_bone_rest(i).origin
			if bn.begins_with("mixamorig_"):
				_source_skeleton_rest_cache["mixamorig:" + bn.substr("mixamorig_".length())] = src_skel.get_bone_rest(i).basis.get_rotation_quaternion()
				_source_skeleton_rest_pos_cache["mixamorig:" + bn.substr("mixamorig_".length())] = src_skel.get_bone_rest(i).origin
			elif bn.begins_with("mixamorig:"):
				_source_skeleton_rest_cache["mixamorig_" + bn.substr("mixamorig:".length())] = src_skel.get_bone_rest(i).basis.get_rotation_quaternion()
				_source_skeleton_rest_pos_cache["mixamorig_" + bn.substr("mixamorig:".length())] = src_skel.get_bone_rest(i).origin
	src_model.queue_free()

func _retarget_rotation_tracks(animation: Animation) -> void:
	# For custom characters, adjust rotation keyframes to account for
	# different rest pose rotations between source and target skeletons.
	# For each bone: new_rot = target_rest * source_rest.inverse() * original_rot
	var skeleton := _find_skeleton(third_person_model)
	if skeleton == null:
		return
	_retarget_rotation_tracks_with_source(animation, skeleton, null)

func _retarget_rotation_tracks_with_source(animation: Animation, target_skeleton: Skeleton3D, source_skeleton: Skeleton3D) -> void:
	for track_index in range(animation.get_track_count()):
		if animation.track_get_type(track_index) != Animation.TYPE_ROTATION_3D:
			continue
		var path_text := str(animation.track_get_path(track_index))
		var bone_name := _extract_mixamo_bone_name(path_text)
		if bone_name.is_empty():
			continue
		var resolved_name := _resolve_mixamo_bone_name(target_skeleton, bone_name)
		if resolved_name.is_empty():
			continue
		var target_idx := target_skeleton.find_bone(resolved_name)
		if target_idx == -1:
			continue
		var target_rest_rot := target_skeleton.get_bone_rest(target_idx).basis.get_rotation_quaternion()
		# Get source rest rotation: from source_skeleton if provided, else from cache
		var source_rest_rot := Quaternion.IDENTITY
		if source_skeleton != null:
			# Find the bone in the source skeleton (try original and resolved names)
			var src_idx := source_skeleton.find_bone(bone_name)
			if src_idx == -1:
				# Try mixamorig5_ variant
				src_idx = source_skeleton.find_bone("mixamorig5_" + resolved_name.substr("mixamorig_".length()))
			if src_idx != -1:
				source_rest_rot = source_skeleton.get_bone_rest(src_idx).basis.get_rotation_quaternion()
		else:
			source_rest_rot = _get_source_skeleton_rest_rot(bone_name)
		if source_rest_rot == Quaternion.IDENTITY and target_rest_rot == Quaternion.IDENTITY:
			continue
		# Compute offset: target_rest * source_rest.inverse()
		var offset := target_rest_rot * source_rest_rot.inverse()
		if offset == Quaternion.IDENTITY:
			continue
		var key_count := animation.track_get_key_count(track_index)
		for key_index in range(key_count):
			var original_rot: Quaternion = animation.track_get_key_value(track_index, key_index)
			var new_rot := offset * original_rot
			animation.track_set_key_value(track_index, key_index, new_rot)

func _retarget_animation_to_character_skeleton(animation: Animation) -> void:
	var skeleton := _find_skeleton(third_person_model)
	if skeleton == null or third_person_animation_player == null:
		return
	var animation_root := third_person_animation_player.get_node_or_null(third_person_animation_player.root_node)
	if animation_root == null:
		animation_root = third_person_animation_player
	var skeleton_path := str(animation_root.get_path_to(skeleton))
	for track_index in range(animation.get_track_count()):
		var path_text := str(animation.track_get_path(track_index))
		var bone_name := _extract_mixamo_bone_name(path_text)
		if bone_name.is_empty():
			continue
		bone_name = _resolve_mixamo_bone_name(skeleton, bone_name)
		if bone_name.is_empty():
			continue
		animation.track_set_path(track_index, NodePath(skeleton_path + ":" + bone_name))

func _extract_mixamo_bone_name(path_text: String) -> String:
	var slash_index := path_text.rfind("/")
	var colon_index := path_text.find(":mixamorig", max(0, slash_index))
	if colon_index >= 0:
		return path_text.substr(colon_index + 1)
	var underscore_index := path_text.find("mixamorig_", max(0, slash_index))
	if underscore_index >= 0:
		return path_text.substr(underscore_index)
	# Match mixamorig5_, mixamorig6_, etc.
	var digit_index := path_text.find("mixamorig", max(0, slash_index))
	if digit_index >= 0:
		var after := path_text.substr(digit_index + "mixamorig".length())
		var d_end := 0
		while d_end < after.length() and after[d_end] >= '0' and after[d_end] <= '9':
			d_end += 1
		if d_end > 0 and d_end < after.length() and after[d_end] == '_':
			return path_text.substr(digit_index)
	return ""

func _resolve_mixamo_bone_name(skeleton: Skeleton3D, imported_bone_name: String) -> String:
	var candidates: Array[String] = [imported_bone_name]
	if imported_bone_name.begins_with("mixamorig:"):
		candidates.append("mixamorig_" + imported_bone_name.substr("mixamorig:".length()))
	elif imported_bone_name.begins_with("mixamorig_"):
		candidates.append("mixamorig:" + imported_bone_name.substr("mixamorig_".length()))
	# Handle mixamorig5_, mixamorig6_, etc. (different Mixamo FBX export versions)
	var digit_match := imported_bone_name.find("mixamorig")
	if digit_match >= 0:
		var after_prefix := imported_bone_name.substr(digit_match + "mixamorig".length())
		var digit_end := 0
		while digit_end < after_prefix.length() and after_prefix[digit_end] >= '0' and after_prefix[digit_end] <= '9':
			digit_end += 1
		if digit_end > 0 and digit_end < after_prefix.length() and after_prefix[digit_end] == '_':
			var bare_name := after_prefix.substr(digit_end + 1)
			candidates.append("mixamorig_" + bare_name)
			candidates.append("mixamorig:" + bare_name)
	for candidate in candidates:
		if skeleton.find_bone(candidate) == -1:
			continue
		return candidate
	return ""

func _add_head_mesh() -> void:
	if third_person_model == null:
		return
	var skeleton := _find_skeleton(third_person_model)
	if skeleton == null:
		return
	_full_body_mesh = CharacterFaces.attach(skeleton, "Body", true)
	_body_no_head_mesh = CharacterFaces.attach(skeleton, "BodyNoHead", false)
	_head_mesh = CharacterFaces.attach(skeleton, "HeadMesh", false)
	# Hide the Body_* and Desnudo_* parts from player_with_clothes.glb
	for bn in ["Body_arms", "Body_hands", "Body_torso", "Body_legs", "Body_feet",
			"Desnudo_arms", "Desnudo_hands", "Desnudo_torso", "Desnudo_legs", "Desnudo_feet"]:
		var bmi: MeshInstance3D = _find_mesh_in_third_person(bn)
		if bmi != null:
			bmi.visible = false

func _add_custom_head_mesh() -> void:
	if third_person_model == null:
		return
	var skeleton := _find_skeleton(third_person_model)
	if skeleton == null:
		return
	var body_mi := _find_custom_body_mesh()
	if body_mi == null:
		return
	var src_body := body_mi
	var head_dup := src_body.duplicate() as MeshInstance3D
	if head_dup == null:
		return
	head_dup.name = "HeadMesh"
	var mesh_res := src_body.mesh
	if mesh_res != null and mesh_res.get_surface_count() > 0:
		var orig_mat := mesh_res.surface_get_material(0)
		var mdt := MeshDataTool.new()
		mdt.create_from_surface(mesh_res, 0)
		var aabb := mesh_res.get_aabb()
		var cy_threshold := aabb.position.y + aabb.size.y * 0.92
		var cx_threshold := aabb.size.x * 0.08
		var head_faces: PackedInt32Array = []
		for face_idx in range(mdt.get_face_count()):
			var v0 := mdt.get_vertex(mdt.get_face_vertex(face_idx, 0))
			var v1 := mdt.get_vertex(mdt.get_face_vertex(face_idx, 1))
			var v2 := mdt.get_vertex(mdt.get_face_vertex(face_idx, 2))
			var cy := (v0.y + v1.y + v2.y) / 3.0
			var cx := (v0.x + v1.x + v2.x) / 3.0
			if cy >= cy_threshold and absf(cx) < cx_threshold:
				head_faces.append(face_idx)
		var verts: PackedVector3Array = []
		var normals: PackedVector3Array = []
		var uvs: PackedVector2Array = []
		var bones_arr: PackedInt32Array = []
		var weights_arr: PackedFloat32Array = []
		var indices: PackedInt32Array = []
		var vert_map := {}
		for face_idx in head_faces:
			for fv in range(3):
				var orig_vi := mdt.get_face_vertex(face_idx, fv)
				var key := orig_vi
				if not vert_map.has(key):
					var new_idx := verts.size()
					vert_map[key] = new_idx
					verts.append(mdt.get_vertex(orig_vi))
					normals.append(mdt.get_vertex_normal(orig_vi))
					uvs.append(mdt.get_vertex_uv(orig_vi))
					var bs: PackedInt32Array = mdt.get_vertex_bones(orig_vi)
					var ws: PackedFloat32Array = mdt.get_vertex_weights(orig_vi)
					for b in range(4):
						if b < bs.size():
							bones_arr.append(bs[b])
						else:
							bones_arr.append(0)
					for w in range(4):
						if w < ws.size():
							weights_arr.append(ws[w])
						else:
							weights_arr.append(0.0)
				indices.append(vert_map[key])
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_BONES] = bones_arr
		arrays[Mesh.ARRAY_WEIGHTS] = weights_arr
		arrays[Mesh.ARRAY_INDEX] = indices
		var head_mesh := ArrayMesh.new()
		head_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if head_mesh.get_surface_count() > 0 and orig_mat != null:
			head_mesh.surface_set_material(0, orig_mat)
		# Use the original full Body mesh but clip it to the head in the shader.
		# This preserves the original skinning and material, avoiding the fan artefact.
		var shader := Shader.new()
		shader.code = "shader_type spatial;\n" + "uniform sampler2D albedo_texture : source_color;\n" + "uniform vec4 albedo_color : source_color = vec4(1.0);\n" + "uniform float clip_y = 3.45;\n" + "varying float v_local_y;\n" + "void vertex() {\n" + "\tv_local_y = VERTEX.y;\n" + "}\n" + "void fragment() {\n" + "\tif (v_local_y < clip_y) { discard; }\n" + "\tvec4 tex = texture(albedo_texture, UV);\n" + "\tALBEDO = (tex * albedo_color).rgb;\n" + "}\n"
		var head_mat := ShaderMaterial.new()
		head_mat.shader = shader
		if orig_mat is StandardMaterial3D:
			head_mat.set_shader_parameter("albedo_texture", orig_mat.albedo_texture)
			head_mat.set_shader_parameter("albedo_color", orig_mat.albedo_color)
		else:
			head_mat.set_shader_parameter("albedo_color", Color.WHITE)
		head_dup.mesh = head_mesh
		# Create body-without-head mesh (inverse of head extraction)
		var body_nh_dup := src_body.duplicate() as MeshInstance3D
		if body_nh_dup != null:
			body_nh_dup.name = "BodyNoHead"
			var mdt2 := MeshDataTool.new()
			mdt2.create_from_surface(mesh_res, 0)
			var head_face_set := {}
			for hf in head_faces:
				head_face_set[hf] = true
			var verts2: PackedVector3Array = []
			var normals2: PackedVector3Array = []
			var uvs2: PackedVector2Array = []
			var bones_arr2: PackedInt32Array = []
			var weights_arr2: PackedFloat32Array = []
			var indices2: PackedInt32Array = []
			var vert_map2 := {}
			for face_idx in range(mdt2.get_face_count()):
				if head_face_set.has(face_idx):
					continue
				for fv in range(3):
					var orig_vi := mdt2.get_face_vertex(face_idx, fv)
					var key := orig_vi
					if not vert_map2.has(key):
						var new_idx := verts2.size()
						vert_map2[key] = new_idx
						verts2.append(mdt2.get_vertex(orig_vi))
						normals2.append(mdt2.get_vertex_normal(orig_vi))
						uvs2.append(mdt2.get_vertex_uv(orig_vi))
						var bs: PackedInt32Array = mdt2.get_vertex_bones(orig_vi)
						var ws: PackedFloat32Array = mdt2.get_vertex_weights(orig_vi)
						for b in range(4):
							if b < bs.size():
								bones_arr2.append(bs[b])
							else:
								bones_arr2.append(0)
						for w in range(4):
							if w < ws.size():
								weights_arr2.append(ws[w])
							else:
								weights_arr2.append(0.0)
					indices2.append(vert_map2[key])
			var arrays2: Array = []
			arrays2.resize(Mesh.ARRAY_MAX)
			arrays2[Mesh.ARRAY_VERTEX] = verts2
			arrays2[Mesh.ARRAY_NORMAL] = normals2
			arrays2[Mesh.ARRAY_TEX_UV] = uvs2
			arrays2[Mesh.ARRAY_BONES] = bones_arr2
			arrays2[Mesh.ARRAY_WEIGHTS] = weights_arr2
			arrays2[Mesh.ARRAY_INDEX] = indices2
			var body_nh_mesh := ArrayMesh.new()
			body_nh_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays2)
			if body_nh_mesh.get_surface_count() > 0 and orig_mat != null:
				body_nh_mesh.surface_set_material(0, orig_mat)
			body_nh_dup.mesh = body_nh_mesh
			body_nh_dup.skeleton = src_body.skeleton
			body_nh_dup.skin = src_body.skin
			body_nh_dup.visible = false
			src_body.get_parent().add_child(body_nh_dup)
			_body_no_head_mesh = body_nh_dup
	src_body.get_parent().add_child(head_dup)
	# Ensure HeadMesh uses the same skeleton and skin as the original Body
	head_dup.skeleton = src_body.skeleton
	head_dup.skin = src_body.skin
	_full_body_mesh = src_body
	_full_body_mesh.visible = false
	_head_mesh = head_dup
	_head_mesh.visible = true

func _find_skeleton(root: Node) -> Skeleton3D:
	if root == null:
		return null
	if root is Skeleton3D:
		return root as Skeleton3D
	for child in root.get_children():
		var found := _find_skeleton(child)
		if found != null:
			return found
	return null

func _remove_root_motion_drift(animation: Animation, skeleton: Skeleton3D = null) -> void:
	var rest_hips_y := 0.0
	var rest_hips_x := 0.0
	var rest_hips_z := 0.0
	if skeleton != null:
		var hips_bone := skeleton.find_bone("mixamorig_Hips")
		if hips_bone == -1:
			hips_bone = skeleton.find_bone("mixamorig:Hips")
		if hips_bone != -1:
			rest_hips_y = skeleton.get_bone_rest(hips_bone).origin.y
			rest_hips_x = skeleton.get_bone_rest(hips_bone).origin.x
			rest_hips_z = skeleton.get_bone_rest(hips_bone).origin.z
	for track_index in range(animation.get_track_count()):
		if animation.track_get_type(track_index) != Animation.TYPE_POSITION_3D:
			continue
		var key_count := animation.track_get_key_count(track_index)
		if key_count <= 0:
			continue
		var first_value: Variant = animation.track_get_key_value(track_index, 0)
		if not (first_value is Vector3):
			continue
		var last_value: Variant = animation.track_get_key_value(track_index, key_count - 1)
		if not (last_value is Vector3):
			continue
		var first_position := first_value as Vector3
		var last_position := last_value as Vector3
		var drift := last_position - first_position
		var path_text := str(animation.track_get_path(track_index))
		var is_root_hips := path_text.find("mixamorig_Hips") >= 0 or path_text.find("mixamorig:Hips") >= 0
		var is_lower_body := path_text.find("Foot") >= 0 or path_text.find("foot") >= 0 or path_text.find("Leg") >= 0 or path_text.find("leg") >= 0 or path_text.find("Toe") >= 0 or path_text.find("toe") >= 0
		var lock_x := is_root_hips or absf(drift.x) > 2.0
		var lock_y := is_root_hips or is_lower_body or absf(drift.y) > 2.0
		var lock_z := is_root_hips or absf(drift.z) > 2.0
		if not lock_x and not lock_y and not lock_z:
			continue
		for key_index in range(key_count):
			var value: Variant = animation.track_get_key_value(track_index, key_index)
			if value is Vector3:
				var locked_position := value as Vector3
				if lock_x:
					if is_root_hips:
						locked_position.x = rest_hips_x
					else:
						locked_position.x = first_position.x
				if lock_y:
					if is_root_hips:
						locked_position.y = rest_hips_y
					else:
						locked_position.y = first_position.y
				if lock_z:
					if is_root_hips:
						locked_position.z = rest_hips_z
					else:
						locked_position.z = first_position.z
				animation.track_set_key_value(track_index, key_index, locked_position)

func _smooth_loop_boundary(animation: Animation) -> void:
	var blend_keys := 10
	for track_index in range(animation.get_track_count()):
		var key_count := animation.track_get_key_count(track_index)
		if key_count < blend_keys * 2:
			continue
		var track_type := animation.track_get_type(track_index)
		var first_value: Variant = animation.track_get_key_value(track_index, 0)
		if track_type == Animation.TYPE_POSITION_3D and first_value is Vector3:
			var first_pos := first_value as Vector3
			for i in range(blend_keys):
				var idx := key_count - blend_keys + i
				var t := float(i + 1) / float(blend_keys + 1)
				var cur: Variant = animation.track_get_key_value(track_index, idx)
				if cur is Vector3:
					var blended := (cur as Vector3).lerp(first_pos, t)
					animation.track_set_key_value(track_index, idx, blended)
		elif track_type == Animation.TYPE_ROTATION_3D and first_value is Quaternion:
			var first_quat := first_value as Quaternion
			for i in range(blend_keys):
				var idx := key_count - blend_keys + i
				var t := float(i + 1) / float(blend_keys + 1)
				var cur: Variant = animation.track_get_key_value(track_index, idx)
				if cur is Quaternion:
					var blended := (cur as Quaternion).slerp(first_quat, t)
					animation.track_set_key_value(track_index, idx, blended)
		elif track_type == Animation.TYPE_SCALE_3D and first_value is Vector3:
			var first_scale := first_value as Vector3
			for i in range(blend_keys):
				var idx := key_count - blend_keys + i
				var t := float(i + 1) / float(blend_keys + 1)
				var cur: Variant = animation.track_get_key_value(track_index, idx)
				if cur is Vector3:
					var blended := (cur as Vector3).lerp(first_scale, t)
					animation.track_set_key_value(track_index, idx, blended)

func _mark_action_started() -> int:
	_action_serial += 1
	_action_started_frame = Engine.get_process_frames()
	return _action_serial

func _await_local_action(duration: float) -> bool:
	var start_serial := _mark_action_started()
	_local_action_pending = true
	var timer := get_tree().create_timer(maxf(duration, 0.01))
	var done := [false]
	var on_cancel := func():
		if not done[0]:
			done[0] = true
			timer.time_left = 0.0
	action_cancelled.connect(on_cancel, CONNECT_ONE_SHOT)
	await timer.timeout
	done[0] = true
	if action_cancelled.is_connected(on_cancel):
		action_cancelled.disconnect(on_cancel)
	if _action_serial == start_serial:
		_local_action_pending = false
	if is_dead or _action_serial != start_serial:
		return false
	return true

func is_performing_interruptible_action() -> bool:
	if is_dead:
		return false
	if _consumption_pending or _interact_busy or _local_action_pending or is_sleeping or _is_fishing or _is_fishing_idle or _is_reloading:
		return true
	var main := get_tree().current_scene if get_tree() != null else null
	if main != null and main.get("_drink_hold_actor") == self:
		return true
	if third_person_action_timer > 0.0 and not third_person_action_animation.is_empty():
		# The fire animation outlasts the burst. It must not consume the next aim click.
		if _is_rifle_fire_clip(third_person_action_animation):
			return false
		if third_person_action_animation not in [third_person_hit_animation, third_person_shot_animation, _bow_shoot_animation, third_person_attack_animation, third_person_punch_animation] and not _throw_aim_hold:
			return true
	return false

func cancel_active_action(show_cancel_notice: bool = false) -> bool:
	_stop_consumption_audio()
	if not is_performing_interruptible_action():
		return false
	end_ground_gesture()
	if is_instance_valid(_reload_audio_player): _reload_audio_player.stop()
	var was_fishing := _is_fishing or _is_fishing_idle or (not third_person_action_animation.is_empty() and third_person_action_animation == _rod_cast_animation)
	var was_sleeping := is_sleeping
	var keep_posture := _consumption_pending and _uses_consumption_overlay()
	_action_serial += 1
	_local_action_pending = false
	_interact_busy = false
	_is_reloading = false
	_f_holding = false
	_g_holding = false
	_throw_charging = false
	_throw_aim_hold = false
	_throw_aim_frozen = false
	_stop_consumption_audio()
	if _active_consumption_timer != null and is_instance_valid(_active_consumption_timer):
		_active_consumption_timer.stop()
		_active_consumption_timer.queue_free()
	_active_consumption_timer = null
	if _consumption_pending:
		_consumption_pending = false
		_clear_third_person_drink_bottle_left_hand()
		_sync_held_item()
	if was_fishing:
		_is_fishing = false
		_is_fishing_idle = false
		_fishing_session += 1
		_deactivate_rod_visual_overlay()
	if was_sleeping:
		stop_sleep()
	third_person_action_animation = ""
	third_person_action_timer = 0.0
	third_person_action_start_offset = 0.0
	if third_person_animation_player != null:
		third_person_animation_player.speed_scale = 1.0
		if not keep_posture and not third_person_idle_animation.is_empty():
			third_person_animation_player.play(third_person_idle_animation, 0.15)
	if was_fishing:
		_store_held_item()
	var main := get_tree().current_scene if get_tree() != null else null
	if main != null:
		if main.get("_drink_hold_actor") == self:
			main.set("_drink_hold_actor", null)
			main.set("_drink_hold_timer", 0.0)
			main.set("_drink_hold_source", null)
		var aud = main.get("audio_system")
		if aud != null and aud.has_method("stop_chop"):
			aud.stop_chop()
		var hud_node = main.get("hud")
		if hud_node != null and hud_node.has_method("hide_countdown"):
			hud_node.hide_countdown()
	if show_cancel_notice:
		if was_sleeping:
			notice.emit(GameLang.t("Has despertado.", "You woke up."))
		elif not was_fishing:
			notice.emit(GameLang.t("Acción cancelada.", "Action cancelled."))
		else:
			notice.emit("")
	action_cancelled.emit()
	return true

func _sync_ground_gesture(fields: PackedStringArray) -> void:
	if _ground_gesture != null and _ground_gesture.action_id == fields[1] \
			and _ground_gesture.item.item_name == fields[2]:
		if _ground_gesture.phase != fields[0]:
			_ground_gesture.change_phase(fields[0])
			if fields.size() > 4:
				_ground_gesture.elapsed = clampf(float(fields[4]), 0.0, 10.0)
		return
	end_ground_gesture(false)
	_ground_gesture = GroundGesture.new()
	_ground_gesture.setup(self, fields)
	_puppet_current_anim = ""

func begin_ground_gesture(action_id: String, item_name: String, item_type: String) -> void:
	_cancel_aim()
	_sync_ground_gesture(PackedStringArray(["pickup", action_id, item_name, item_type]))

func set_ground_gesture_phase(phase: String) -> void:
	if _ground_gesture != null:
		_ground_gesture.change_phase(phase)

func end_ground_gesture(restore_equipment := true) -> void:
	if _ground_gesture == null:
		return
	# The pickup timer runs on rendered frames, the pose on physics ticks.
	# A trailing tick must not swallow the next input or block raising binoculars.
	if not is_puppet and _ground_gesture.phase == "pickup" and third_person_action_timer > 0.0 \
			and third_person_action_animation == _ground_pickup_clip():
		third_person_action_timer = 0.0
		third_person_action_animation = ""
		third_person_action_start_offset = 0.0
	_ground_gesture.close()
	_ground_gesture = null
	if restore_equipment and is_inside_tree():
		if is_puppet:
			_update_puppet_held_item(_puppet_held)
		else:
			_sync_held_item()

func _ground_pickup_clip() -> String:
	var food: bool = _ground_gesture != null and _ground_gesture.item.item_type == "food"
	return _motion("pickup_ground_food" if food else "pickup_ground", third_person_gather_animation)

# Reuse the retargeted overhead swing without making ordinary melee attacks
# loop. The distinct clip name also tells observers which tool sound to play.
func _mining_clip() -> String:
	if third_person_attack_animation.is_empty():
		return third_person_interact_animation
	if not third_person_animation_player.has_animation(MINING_CLIP):
		var swing: Animation = third_person_animation_player.get_animation(third_person_attack_animation).duplicate()
		swing.loop_mode = Animation.LOOP_LINEAR
		third_person_animation_player.get_animation_library("external").add_animation("Pickaxe", swing)
	return MINING_CLIP

func _action_speed(clip: String) -> float:
	if clip == MINING_CLIP:
		return third_person_animation_player.get_animation(clip).length * 3.0 / WorldAction.MINING_SECONDS
	return 1.0

func play_action_animation(action_name: String, duration := 1.1) -> void:
	if is_dead or third_person_animation_player == null:
		return
	_action_started_frame = Engine.get_process_frames()
	var target_animation := ""
	var anim_start_offset := 0.0
	match action_name:
		"plant":
			target_animation = third_person_plant_animation
		"dig":
			var tool = get_held_item()
			target_animation = _motion("dig", third_person_plant_animation) if tool != null and str(tool.item_name) == "Pala" else third_person_plant_animation
		"pick_fruit":
			target_animation = _motion("pick_fruit", third_person_gather_animation)
		"eat":
			target_animation = third_person_eat_animation
			_build_eating_prop()
		"fish":
			if _has_fishing_rod and not _rod_fish_start_animation.is_empty():
				target_animation = _rod_fish_start_animation
				_is_fishing_idle = false
				_rod_socket_active = not _rod_visual_overlays.has(THIRD_PERSON_EXTERNAL_ROD_FISH_START_ANIMATION)
				var fish_anim := third_person_animation_player.get_animation(target_animation)
				if fish_anim != null:
					fish_anim.loop_mode = Animation.LOOP_NONE
			elif _has_fishing_rod and not _rod_cast_animation.is_empty():
				target_animation = _rod_cast_animation
				_is_fishing_idle = false
				var cast_anim := third_person_animation_player.get_animation(target_animation)
				if cast_anim != null:
					cast_anim.loop_mode = Animation.LOOP_NONE
			else:
				target_animation = third_person_fish_animation
		"fish_end":
			if _has_fishing_rod and not _rod_fish_end_animation.is_empty():
				target_animation = _rod_fish_end_animation
				_is_fishing_idle = false
			else:
				target_animation = third_person_fish_animation
		"forage":
			target_animation = third_person_gather_animation
			if target_animation.is_empty():
				target_animation = third_person_interact_animation
			if target_animation.is_empty():
				target_animation = third_person_plant_animation
		"pickup", "collect":
			target_animation = _ground_pickup_clip()
		"cook":
			target_animation = third_person_sit_animation
			if target_animation.is_empty():
				target_animation = third_person_plant_animation
		"drink":
			target_animation = third_person_drink_animation
			if target_animation.is_empty():
				target_animation = third_person_plant_animation
		"give":
			target_animation = third_person_give_animation
			if target_animation.is_empty():
				target_animation = third_person_interact_animation
			if target_animation.is_empty():
				target_animation = third_person_plant_animation
		"bow_shoot":
			target_animation = _bow_shoot_animation
			if target_animation.is_empty():
				target_animation = third_person_attack_animation
		"mine":
			target_animation = _mining_clip()
		"interact", "chop":
			target_animation = third_person_attack_animation
			if target_animation.is_empty():
				target_animation = third_person_interact_animation
			else:
				var chop_anim := third_person_animation_player.get_animation(target_animation)
				if chop_anim != null:
					chop_anim.loop_mode = Animation.LOOP_LINEAR
	if target_animation.is_empty():
		return
	anim_start_offset = _third_person_clip_start_offset(target_animation)
	third_person_action_animation = target_animation
	third_person_action_timer = duration
	third_person_action_start_offset = anim_start_offset
	_rod_action_speed_scale = 1.0
	if duration > 0.0 and (target_animation == _rod_fish_start_animation or target_animation == _rod_fish_end_animation or target_animation == _rod_cast_animation):
		var rod_action := third_person_animation_player.get_animation(target_animation)
		if rod_action != null and rod_action.length > 0.0:
			_rod_action_speed_scale = rod_action.length / duration
	third_person_animation_player.play(target_animation, 0.08, _action_speed(target_animation))
	if anim_start_offset > 0.0:
		third_person_animation_player.seek(anim_start_offset, true)
	third_person_animation_player.speed_scale = EAT_GESTURE_SPEED if target_animation == third_person_eat_animation else _rod_action_speed_scale
	if target_animation == _rod_fish_start_animation:
		_activate_rod_visual_overlay(THIRD_PERSON_EXTERNAL_ROD_FISH_START_ANIMATION)
	elif target_animation == _rod_fish_end_animation:
		_activate_rod_visual_overlay(THIRD_PERSON_EXTERNAL_ROD_FISH_END_ANIMATION)
	elif target_animation == _rod_cast_animation:
		_activate_rod_visual_overlay(THIRD_PERSON_EXTERNAL_ROD_CAST_ANIMATION)
	else:
		_deactivate_rod_visual_overlay()

func _third_person_clip_start_offset(anim: String) -> float:
	# Gesture clips with a long wind-up start partway in so short action windows
	# show the readable part of the motion. The offset is a property of the clip
	# — local playback and remote puppets resolve it identically.
	if anim == third_person_gather_animation:
		return THIRD_PERSON_GATHER_ANIM_OFFSET
	if anim == third_person_drink_animation and is_puppet and bool(get_meta("is_ai_bot", false)):
		# AI inventory consumption lasts 1.6 s. The normal puppet blend
		# raises its hand just before the sip; keep the server's timing.
		return DRINK_SIP_START - 0.15
	if anim == third_person_interact_animation:
		return THIRD_PERSON_INTERACT_ANIM_OFFSET
	return 0.0

static func death_anim(cause: String) -> String:
	return "dead_" + cause if cause in ["melee", "runover"] else "dead"

func die(cause: String = "") -> void:
	_stop_consumption_audio()
	_clear_third_person_drink_bottle_left_hand()
	if is_instance_valid(_reload_audio_player): _reload_audio_player.stop()
	if is_dead:
		# Already down (e.g. a local death raced the server's order): still honor a
		# melee-death order so the corpse matches what the server broadcast.
		if cause == "melee":
			_apply_melee_death_visual()
		elif cause == "runover":
			_apply_runover_fall()
		return
	is_dead = true
	if _deck_model_hidden:
		_hide_for_deck_camera(false)
	var _cpt := Time.get_ticks_usec()
	var _cpt2 := _cpt
	if CombatProf.enabled: CombatProf.event("death.player")
	_action_serial += 1
	# Un golpe letal llega por force_death sin pasar por apply_damage — si el
	# jugador dormía, is_sleeping quedaba en true: el _sleep_fade del HUD
	# oscurecía la pantalla y la animación de muerte era invisible.
	if is_sleeping:
		stop_sleep()
	# El golpe letal tampoco reproduce el grito de dolor (vive en apply_damage).
	_play_pain_sound()
	# Si moría con el alijo abierto, ninguna tecla podía cerrarlo (todo el
	# gate de _input exige !is_dead) — ciérralo aquí.
	var death_scene := get_tree().current_scene
	if death_scene != null and death_scene.has_method("_close_backpack_ui") and death_scene.get("_backpack_panel") != null:
		death_scene._close_backpack_ui()
	if death_scene != null and death_scene.has_method("_close_wolf_orders") and death_scene.get("_wolf_menu") != null:
		death_scene._close_wolf_orders()
	if death_scene != null and death_scene.has_method("_close_loot_ui") and death_scene.get("_loot_panel") != null:
		death_scene._close_loot_ui()
	if CombatProf.enabled: CombatProf.mark("die.wake_sound_ui", _cpt2); _cpt2 = Time.get_ticks_usec()
	_is_aiming = false
	_breath_hold_active = false
	_remove_scope_overlay()
	mouse_sensitivity = 0.0025
	_death_anim_played = true
	death_pose_time = 0.0
	_apply_view_mode()
	if flashlight != null:
		flashlight.visible = false
	if CombatProf.enabled: CombatProf.mark("die.view_mode", _cpt2); _cpt2 = Time.get_ticks_usec()
	velocity = Vector3.ZERO
	stats.health = 0.0
	stats.dead = true
	stats.changed.emit()
	if CombatProf.enabled: CombatProf.mark("die.stats_changed", _cpt2); _cpt2 = Time.get_ticks_usec()
	third_person_action_timer = 0.0
	third_person_action_animation = ""
	_restore_aim_pitch_pose(_hand_skeleton)
	_restore_grip_origins()
	_rifle_action_grip.clear()
	if is_instance_valid(_grip_modifier):
		_grip_modifier.active = false
	if is_instance_valid(_rifle_left_arm_ik):
		_rifle_left_arm_ik.active = false
	_apply_melee_death_visual()
	if cause == "runover":
		_apply_runover_fall()
	if not _beaten_death and third_person_animation_player != null:
		third_person_animation_player.stop()
	if CombatProf.enabled: CombatProf.mark("die.death_visual", _cpt2); _cpt2 = Time.get_ticks_usec()
	if _runover_death:
		get_tree().create_timer(.7).timeout.connect(_remove_death_clothing)
	else:
		_remove_death_clothing()
	if CombatProf.enabled: CombatProf.mark("die.unequip_clothing", _cpt2); CombatProf.mark("die.total", _cpt)

func _remove_death_clothing() -> void:
	if not is_dead:
		return
	for slot in _equipped_slots.keys():
		var equipped_item := str(_equipped_slots[slot])
		if not equipped_item.is_empty():
			unequip_clothing(equipped_item)

func _apply_melee_death_visual() -> void:
	if _beaten_death:
		return
	if third_person_animation_player == null:
		return
	if third_person_melee_death_animation.is_empty() or not third_person_animation_player.has_animation(third_person_melee_death_animation):
		return
	_beaten_death = true
	# Undo the procedural fall in case it already ran: the clip owns the fall now.
	var character: Node3D = third_person_model if third_person_model != null else body_mesh
	if character != null:
		character.rotation_degrees = Vector3(0.0, 180.0, 0.0)
		character.position = Vector3(0.0, third_person_ground_offset, 0.0)
	third_person_animation_player.play(third_person_melee_death_animation, 0.1)

func _apply_runover_fall() -> void:
	if _runover_death:
		return
	_runover_death = true
	var ap := third_person_animation_player
	if not _beaten_death or ap == null or ap.current_animation != third_person_melee_death_animation:
		return
	# The standing death clip staggers until 1.1 s, then hits the ground at
	# 1.7 s. Go straight into that fall before the rear axle arrives.
	ap.speed_scale = 2.0
	if ap.current_animation_position < 1.1:
		ap.seek(1.1, true)

func _forced_hit_reaction_active() -> bool:
	return _hit_reaction_forced and third_person_action_timer > 0.0 and not third_person_action_animation.is_empty() and third_person_action_animation == third_person_hit_animation

func _play_hit_reaction(play_impact_sound: bool = true, force: bool = false) -> void:
	if is_dead or third_person_animation_player == null:
		return
	if play_impact_sound:
		_play_punch_impact_sound()
	# Ordinary impacts yield to actions/locomotion; a confirmed predator bite
	# must remain visible while escaping, without stopping player movement.
	if not force:
		if _is_aiming or _throw_charging or _throw_aim_hold or third_person_action_timer > 0.0:
			return
		if is_moving or is_sprinting:
			return
	if third_person_hit_animation.is_empty() or not third_person_animation_player.has_animation(third_person_hit_animation):
		return
	_hit_reaction_forced = force
	if force:
		# Observers receive presentation only, so apply_damage did not cancel
		# their cached aiming/throw pose. Release it here as well as locally.
		_throw_charging = false
		_throw_aim_hold = false
		_throw_aim_frozen = false
		_throw_anim_frozen = false
		_is_firing = false
		_cancel_aim()
	# Route through the action-anim slot so the clip also travels in
	# sync_player_state — remote puppets see the victim flinch too.
	third_person_action_animation = third_person_hit_animation
	# Head Hit peaks around 0.35 s. Ending a forced reaction at 0.22 s
	# blended back to running before the actual flinch became visible.
	third_person_action_timer = 0.55 if force else 0.22
	third_person_action_start_offset = 0.0
	third_person_animation_player.speed_scale = 1.0
	third_person_animation_player.play(third_person_hit_animation, 0.06)

func _play_shot_reaction() -> void:
	# Audio must survive missing/unfinished rigs and lethal hits. A visual
	# fallback cannot silence the confirmed hit (or substitute a punch).
	_play_shot_received_sound()
	if is_dead or third_person_animation_player == null:
		return
	if third_person_shot_animation.is_empty() or not third_person_animation_player.has_animation(third_person_shot_animation):
		_play_hit_reaction(false)
		return
	# Route through the action-anim slot so the clip also travels in
	# sync_player_state — remote puppets see the victim flinch too.
	third_person_action_animation = third_person_shot_animation
	third_person_action_timer = 0.5
	third_person_animation_player.play(third_person_shot_animation, 0.06)

func _update_death_pose(delta: float) -> void:
	if _beaten_death:
		return
	death_pose_time += delta
	var character: Node3D = third_person_model if third_person_model != null else body_mesh
	if character == null:
		return
	var fall_ratio: float = clamp((death_pose_time - 0.0) / 1.4, 0.0, 1.0)
	var target_rotation := Vector3(-88.0 * fall_ratio, 180.0, 0.0)
	var ground_y: float = max(0.045, _water_sink * 0.18)
	var target_position := Vector3(0.0, lerp(third_person_ground_offset, ground_y, fall_ratio), -0.34 * fall_ratio)
	character.rotation_degrees = character.rotation_degrees.lerp(target_rotation, delta * 5.5)
	character.position = character.position.lerp(target_position, delta * 5.5)

func _resource_path_exists(path: String) -> bool:
	if ResourceLoader.exists(path):
		return true
	if FileAccess.file_exists(path):
		return true
	if path.begins_with("res://"):
		return FileAccess.file_exists(ProjectSettings.globalize_path(path))
	return false

func _hide_third_person_held_props(root: Node) -> void:
	var lower_name := root.name.to_lower()
	if lower_name.find("knife") >= 0 or lower_name.find("bat") >= 0 or lower_name.find("weapon") >= 0 or lower_name.find("gun") >= 0:
		if root is Node3D:
			(root as Node3D).visible = false
	for child in root.get_children():
		_hide_third_person_held_props(child)

func _hide_third_person_export_helpers(root: Node) -> void:
	var lower_name := root.name.to_lower()
	if _is_third_person_export_helper_name(lower_name):
		if root is Node3D:
			(root as Node3D).visible = false
	for child in root.get_children():
		_hide_third_person_export_helpers(child)

func _is_third_person_export_helper_name(lower_name: String) -> bool:
	return lower_name == "cube" or lower_name.find("placeholder") >= 0 or lower_name.find("floor") >= 0

func _calculate_character_scale(character: Node3D, target_height: float) -> float:
	# Measure model height using skeleton bone global poses (in skeleton space)
	var skeleton := _find_skeleton(character)
	if skeleton != null:
		var min_y := 1000000.0
		var max_y := -1000000.0
		# First try: use foot and head/neck bones
		for i in range(skeleton.get_bone_count()):
			var bone_name := skeleton.get_bone_name(i)
			if bone_name.find("Foot") >= 0 or bone_name.find("foot") >= 0 or bone_name.find("Head") >= 0 or bone_name.find("head") >= 0:
				var gp := skeleton.get_bone_global_pose(i)
				min_y = min(min_y, gp.origin.y)
				max_y = max(max_y, gp.origin.y)
		# If range too small, use all bones
		if max_y - min_y < 0.5:
			min_y = 1000000.0
			max_y = -1000000.0
			for i in range(skeleton.get_bone_count()):
				var gp := skeleton.get_bone_global_pose(i)
				min_y = min(min_y, gp.origin.y)
				max_y = max(max_y, gp.origin.y)
		if max_y > min_y:
			return target_height / (max_y - min_y)
	# Fallback: use mesh AABB (skip Body for custom characters - distorted AABB)
	var meshes := []
	_collect_mesh_instances(character, meshes)
	var aabb_min_y := 1000000.0
	var aabb_max_y := -1000000.0
	for mesh_node in meshes:
		var mi := mesh_node as MeshInstance3D
		if is_custom_character and mi.name == "Body":
			continue
		var aabb := mi.get_aabb()
		aabb_min_y = min(aabb_min_y, aabb.position.y)
		aabb_max_y = max(aabb_max_y, aabb.position.y + aabb.size.y)
	if aabb_max_y > aabb_min_y:
		return target_height / (aabb_max_y - aabb_min_y)
	return MIXAMO_CHARACTER_SCALE

func _is_mixamo_root_asset(path: String) -> bool:
	var file_name := path.get_file().to_lower()
	return file_name.find("player_with_clothes") >= 0 \
		or file_name.find("inicio") >= 0 \
		or file_name.find("idle") >= 0 \
		or file_name.find("walking") >= 0 \
		or file_name.find("start walking") >= 0 \
		or file_name.find("pike") >= 0 \
		or file_name.find("run") >= 0 \
		or file_name.find("leftturn") >= 0 \
		or file_name.find("rightturn") >= 0 \
		or file_name.find("remy") >= 0 \
		or file_name.find("personaje") >= 0

func _align_third_person_model_to_ground() -> void:
	if third_person_model == null:
		return
	third_person_ground_offset = 0.0
	third_person_model.position = Vector3.ZERO
	# Measure in third_person_model local space so the offset is independent of
	# the character's current global_position in the world.
	var min_y := 1000000.0
	if is_custom_character or is_clothing_model:
		var skeleton := _find_skeleton(third_person_model)
		if skeleton != null:
			skeleton.force_update_all_bone_transforms()
			for i in range(skeleton.get_bone_count()):
				var bone_name := skeleton.get_bone_name(i)
				if bone_name.find("Foot") >= 0 or bone_name.find("foot") >= 0 or bone_name.find("Toe") >= 0 or bone_name.find("toe") >= 0:
					var gp := skeleton.get_bone_global_pose(i)
					var world_pos: Vector3 = skeleton.global_transform * gp.origin
					var offset_y: float = world_pos.y - third_person_model.global_position.y
					min_y = min(min_y, offset_y)
	# Fallback: use world-scaled height of non-Body meshes relative to third_person_model
	if min_y > 999999.0:
		var was_visible := third_person_model.visible
		third_person_model.visible = true
		var meshes := []
		_collect_mesh_instances(third_person_model, meshes)
		for mesh_node in meshes:
			var mesh_instance := mesh_node as MeshInstance3D
			if is_custom_character and mesh_instance.name == "Body":
				continue
			var world_aabb: AABB = mesh_instance.global_transform * mesh_instance.get_aabb()
			var offset_min_y: float = world_aabb.position.y - third_person_model.global_position.y
			min_y = min(min_y, offset_min_y)
		third_person_model.visible = was_visible
	if min_y < 999999.0:
		third_person_ground_offset = 0.025 - min_y
		third_person_model.position.y = third_person_ground_offset

func _collect_mesh_instances(root: Node, result: Array) -> void:
	if root is MeshInstance3D:
		var mesh_node := root as MeshInstance3D
		if mesh_node.visible and not _is_third_person_export_helper_name(mesh_node.name.to_lower()):
			result.append(mesh_node)
	for child in root.get_children():
		_collect_mesh_instances(child, result)

func _find_animation_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root as AnimationPlayer
	for child in root.get_children():
		var found := _find_animation_player(child)
		if found != null:
			return found
	return null

func _load_external_node3d(path: String) -> Node3D:
	if _model_cache.has(path):
		var cached = _model_cache[path]
		if cached is PackedScene:
			return (cached as PackedScene).instantiate() as Node3D
	var instance: Node = null
	if ResourceLoader.exists(path):
		var loaded = load(path)
		if loaded is PackedScene:
			_model_cache[path] = loaded
			instance = (loaded as PackedScene).instantiate()
	if instance == null and (path.get_extension().to_lower() == "gltf" or path.get_extension().to_lower() == "glb"):
		instance = _load_gltf_node3d(path)
	if instance is Node3D:
		return instance as Node3D
	if instance != null:
		instance.queue_free()
	return null

func _load_gltf_node3d(path: String) -> Node3D:
	var disk_path := ProjectSettings.globalize_path(path) if path.begins_with("res://") else path
	if not FileAccess.file_exists(disk_path):
		return null
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var error := document.append_from_file(disk_path, state)
	if error != OK:
		return null
	var generated_scene := document.generate_scene(state)
	if generated_scene is Node3D:
		var packed := PackedScene.new()
		if packed.pack(generated_scene) == OK:
			_model_cache[path] = packed
			var instance := packed.instantiate() as Node3D
			generated_scene.queue_free()
			return instance
		return generated_scene as Node3D
	if generated_scene != null:
		generated_scene.queue_free()
	return null

func _request_stand_for_items() -> void:
	# En el velero no se navega de pie: E cede el timon, nunca debe dispararse aqui.
	if _is_sailing():
		return
	# Sacar equipo remando te pone de pie automaticamente en lugar de bloquearse.
	if is_instance_valid(rowing_boat) and not _boat_standing and not bool(rowing_boat.get("occupant_standing")):
		rowing_boat.request_toggle_stand()

func _select_held_item(index: int) -> void:
	if inventory == null or index < 0 or index >= inventory.items.size():
		return
	var next_item = inventory.items[index]
	if _defer_boat_equipment(next_item, -1):
		return
	if is_instance_valid(rowing_boat) and not _boat_standing:
		_request_stand_for_items()
	var current_item = get_held_item()
	if current_item != null and current_item != next_item:
		# Cambiar de rifle/cana/palo a otro objeto guarda automaticamente el
		# equipo largo en un hombro libre. Los objetos normales siguen en el
		# inventario y solo se quitan de la mano.
		if can_store_item_on_back(current_item):
			store_held_on_back()
			index = inventory.items.find(next_item)
			if index < 0:
				return
		elif _is_back_only_item(current_item) or _held_item_external:
			_store_held_item()
			if get_held_item() != null:
				return
	if _is_fishing and current_item != next_item:
		_is_fishing = false
		_is_fishing_idle = false
		_deactivate_rod_visual_overlay()
	# Back equipment is never left as an inventory item while it is in the
	# hands. Remove one physical unit and hold that unit externally.
	if _is_back_only_item(next_item):
		var detached = inventory.remove_index(index, 1)
		if detached == null:
			return
		_held_selection_revision += 1
		held_index = -1
		_held_item_reference = detached
		_held_item_external = true
		_sync_held_item()
		return
	_held_selection_revision += 1
	held_index = index
	_held_item_reference = inventory.items[index]
	_held_item_external = false
	_sync_held_item()

func restore_held_item(item_name: String, index: int, item_data: Dictionary = {}) -> void:
	if item_name==Shotgun.LEGACY_NAME: item_name=Shotgun.NAME
	clear_hands()
	if inventory == null or item_name.is_empty():
		return
	if index >= 0 and index < inventory.items.size() and str(inventory.items[index].item_name) == item_name:
		_select_held_item(index)
		return
	var item = ItemScript.from_dict(item_data) if not item_data.is_empty() else null
	if index < 0 and item != null and item.item_name == item_name and _is_back_only_item(item):
		# An external weapon and a same-named spare are two distinct units.
		_hold_external(item)
		return
	# The saved index can be stale after migrations or stack merges; fall back
	# to a name match so a valid held item is not dropped on load.
	for i in range(inventory.items.size()):
		var candidate = inventory.items[i]
		if candidate != null and str(candidate.item_name) == item_name:
			_select_held_item(i)
			return
	# Back equipment held in the hands is kept outside the inventory, so saves
	# carry the item payload instead of an index. Rebuild that single external
	# unit — the same state use_back_item() produces — instead of losing it.
	if item == null:
		item = _legacy_held_back_item(item_name)
	if item != null and item.item_name == item_name and _is_back_only_item(item):
		_hold_external(item)

func _hold_external(item: Item) -> void:
	item.quantity = 1
	_held_selection_revision += 1
	held_index = -1
	_held_item_reference = item
	_held_item_external = true
	_sync_held_item()

func _legacy_held_back_item(item_name: String):
	# Older saves stored only the held name, never held_item_data. Rebuild the
	# long equipment that can legitimately sit outside the inventory.
	var back_type := ""
	var weight := 1.0
	if item_name.findn("rifle") >= 0 or item_name.findn("fusil") >= 0:
		back_type = "weapon_rifle"
		weight = 3.5
	elif item_name.findn("caña") >= 0 or item_name.findn("cana") >= 0:
		back_type = "tool_fishing"
		weight = 1.2
	elif item_name == "Palo afilado" or item_name in ["Lanza", "Lanza de hueso"]:
		back_type = "tool_spear"
		weight = 0.8
	elif item_name in ["Arco de madera", "Arco reforzado"]:
		back_type = "weapon_bow"
		weight = 1.1 if item_name == "Arco reforzado" else 0.9
	if back_type.is_empty():
		return null
	return ItemScript.create(item_name, back_type, weight, 1, 0.0)

func equip_item_by_name(item_name: String) -> void:
	if inventory == null:
		return
	for i in range(inventory.items.size() - 1, -1, -1):
		if inventory.items[i].item_name == item_name:
			_select_held_item(i)
			return

func get_held_item():
	if _held_item_reference == null:
		return null
	if _held_item_external:
		return _held_item_reference
	if inventory == null:
		return null
	if not inventory.items.has(_held_item_reference):
		return null
	return _held_item_reference

func has_axe_in_hand() -> bool:
	var item = get_held_item()
	return item != null and (str(item.item_name) in ["Hacha", "Hacha de piedra"] or str(item.item_type) == "tool_axe") and (not item.has_method("is_broken") or not item.is_broken())

#endregion


#region DORMIR Y DESCANSO
func _bunk_basis() -> Basis:
	return Basis(Vector3.UP, deg_to_rad(68.0)).rotated(Vector3.RIGHT, deg_to_rad(-3.4))

func _pose_bunk(curl: Dictionary) -> void:
	var player := third_person_animation_player
	if player == null or not player.has_animation(third_person_sleep_animation):
		return
	if player.current_animation != third_person_sleep_animation:
		player.play(third_person_sleep_animation, 0.0)
	# The full loop extends the feet beyond the footboard.
	player.seek(4.1, true)
	player.pause()
	if not curl.is_empty():
		var skeleton := _find_skeleton(third_person_model)
		for joint: String in curl:
			var bone := skeleton.find_bone(_resolve_mixamo_bone_name(skeleton, "mixamorig_" + joint))
			if bone >= 0:
				var fit := Quaternion.from_euler(curl[joint] * (PI / 180.0))
				skeleton.set_bone_pose_rotation(bone, skeleton.get_bone_pose_rotation(bone) * fit)

func _pose_house_sleeper() -> void:
	if third_person_model == null:
		return
	_upright_model = third_person_model.transform
	var frame := (Basis(Vector3.UP, deg_to_rad(-100)) * _bunk_basis()).rotated(Vector3.BACK, deg_to_rad(3))
	third_person_model.transform = Transform3D(frame.scaled(_upright_model.basis.get_scale()), Vector3(.213,-.015,-.272))
	_pose_bunk(BERTH_CURL)

func fit_house_bed(bed: BedInteractable) -> void:
	if not is_sleeping_on_bed or not bed.aisle.is_finite() or _bed_aisle.is_finite():
		return
	_bed_aisle = bed.aisle
	_bed_yaw_locked = true
	_bed_sleep_position = bed.bed_position
	global_position = _bed_sleep_position
	rotation.y = bed.sleep_yaw
	_pose_house_sleeper()
	if camera != null:
		camera.position = Vector3(.14,1.17,1.54)
		camera.look_at(to_global(Vector3(0,.2,0)))

func start_sleep(bed_pos: Vector3 = Vector3.ZERO, on_bed: bool = false) -> void:
	if is_dead or is_sleeping:
		return
	if is_in_water:
		notice.emit(GameLang.t("No puedes dormir en el agua.", "You cannot sleep in the water."))
		return
	_mark_action_started()
	_sleep_recovery_needed = stats == null or stats.sleep < stats.max_stat or stats.energy < stats.max_stat
	is_sleeping = true
	is_sitting = false
	is_prone = false
	is_crouching = false
	_cancel_aim()
	if _deck_model_hidden:
		_hide_for_deck_camera(false)
	_restore_aim_pitch_pose(_hand_skeleton)
	_restore_grip_origins()
	# Cancel fishing if in progress
	if _is_fishing or _is_fishing_idle:
		_is_fishing = false
		_is_fishing_idle = false
		third_person_action_animation = ""
		third_person_action_timer = 0.0
		third_person_action_start_offset = 0.0
		_deactivate_rod_visual_overlay()
	# Store everything held in hands back to inventory
	if hands != null and hands.has_item_in_hands():
		_store_held_item()
	# Clear torch light if lit
	if torch_light != null and torch_light.visible:
		torch_light.visible = false
	# Clear rifle state
	_rifle_in_hands = false
	if on_bed:
		is_sleeping_on_bed = true
		var bed := BedInteractable.fixed_at(self, bed_pos)
		_bed_sleep_position = bed.bed_position if bed != null else bed_pos
		global_position = _bed_sleep_position
		_bed_yaw_locked = bed != null or SouthCaves.on_cot(bed_pos)
		if bed != null:
			rotation.y = bed.sleep_yaw
		elif _bed_yaw_locked:
			rotation.y = SouthCaves.cot_yaw(bed_pos)
		if collision_mask != 0:
			_saved_collision_mask = collision_mask
		collision_mask = 0
		if bed != null and bed.aisle.is_finite():
			fit_house_bed(bed)
			_sync_held_item()
			return
	_sync_held_item()
	if third_person_animation_player != null and not third_person_sleep_animation.is_empty():
		third_person_animation_player.play(third_person_sleep_animation, 0.3)
	elif third_person_animation_player != null and not third_person_idle_animation.is_empty():
		third_person_animation_player.play(third_person_idle_animation, 0.3)

func stop_sleep() -> void:
	if not is_sleeping:
		return
	is_sleeping = false
	if not is_puppet and is_instance_valid(rowing_boat) and _flight_view!=null and rowing_boat.vehicle_kind=="van" \
			and rowing_boat.is_sleeping_aboard(rowing_boat.local_peer()):
		rowing_boat.request_service("wake")
	if is_sleeping_on_bed:
		collision_mask = _saved_collision_mask
	var leaving_bed := _bed_aisle.is_finite()
	if leaving_bed:
		if not is_dead:
			global_position = _bed_aisle
			velocity = Vector3.ZERO
		_bed_aisle = Vector3.INF
		if third_person_model != null:
			third_person_model.transform = _upright_model
		if camera != null:
			camera.position = Vector3(0,2.35,.87)
			camera.rotation = Vector3(_pitch,0,0)
			if not is_dead:
				_house_camera()
	is_sleeping_on_bed = false
	_auto_sleep_triggered = false
	if third_person_animation_player != null and not third_person_idle_animation.is_empty():
		third_person_animation_player.play(third_person_idle_animation, 0.0 if leaving_bed else 0.3)
	_sync_held_item()
	if leaving_bed and not is_dead:
		get_parent()._sync_reliable_player_state()

func clear_hands() -> void:
	_held_selection_revision += 1
	held_index = -1
	_held_item_reference = null
	_held_item_external = false
	_sync_held_item()

func _cycle_held_item() -> void:
	if inventory.items.is_empty():
		return
	if _is_aiming:
		_cancel_aim()
	var next_index: int = (held_index + 1) % inventory.items.size() if get_held_item() != null else 0
	_select_held_item(next_index)
	var item = inventory.items[held_index]
	notice.emit(GameLang.t("En mano: %s.", "In hand: %s.") % item.item_name)

func _craft_campfire(from_ground := false) -> void:
	if inventory == null or is_dead or is_performing_interruptible_action():
		return
	var parent_node := get_parent()
	var recipe := CraftingSystemScript.CAMPFIRE
	from_ground = from_ground or not CraftingSystemScript.can_craft_with(recipe, inventory.items)
	if from_ground and (not parent_node.has_method("craft_ground_recipe") or not CraftingSystemScript.can_craft_with_ground(
			recipe, [], parent_node.get_nearby_ground_items(global_position))):
		notice.emit(GameLang.t("Necesitas 2 troncos y 1 palo para la fogata.", "You need 2 logs and 1 stick for a campfire."))
		return
	# The drop probe needs the builder's level, not the top of the cave.
	var pos := global_position - global_basis.z * (.8 if from_ground else 1.5)
	pos.y = global_position.y
	if parent_node.has_method("_is_water_drop_position") and parent_node._is_water_drop_position(pos):
		notice.emit(GameLang.t("No puedes hacer una fogata en el agua.", "You cannot make a campfire in the water."))
		return
	play_action_animation("plant", 2.0)
	notice.emit(GameLang.t("Crafteando fogata...", "Crafting campfire..."))
	# Show countdown via parent HUD
	if parent_node != null and parent_node.get("hud") != null and parent_node.hud.has_method("show_countdown"):
		parent_node.hud.show_countdown(GameLang.t("Crafteando fogata", "Crafting campfire"), 2.0)
	# Wait for animation then spawn campfire
	if not await _await_local_action(2.0):
		return
	if not from_ground and not CraftingSystemScript.can_craft_with(recipe, inventory.items):
		return
	if parent_node.has_method("campfire_site"):
		pos = parent_node.campfire_site(pos)
		if not pos.is_finite() or global_position.distance_to(pos) > GameConst.CAMPFIRE_REACH:
			notice.emit(GameLang.t("Busca un espacio libre para la fogata.", "Find a clear spot for the campfire."))
			return
	if SaveGameHooks.is_multiplayer_world(parent_node) and (parent_node.net == null or not parent_node.net.is_host):
		if not await parent_node.request_campfire_build(pos, from_ground):
			notice.emit(GameLang.t("No se pudo construir la fogata.", "Could not build the campfire."))
			return
	elif from_ground:
		if not parent_node.craft_ground_recipe(self, recipe):
			notice.emit(CraftingSystemScript.craft_error)
			return
	else:
		CraftingSystemScript.consume_inputs(recipe, inventory)
		item_dropped.emit("campfire", "campfire", 0.0, 1, 0.0, pos, Color(0, 0, 0, 0), false, 0.0)
	notice.emit(GameLang.t("Fogata preparada. Usa cerillas o dos palos para encenderla.", "Campfire ready. Light it with matches or two sticks."))

func _craft_shelter() -> void:
	get_parent().begin_shelter_placement(self, {}, false)

func get_ground_crafting_tools() -> Array:
	var held = get_held_item()
	if held != null and CraftingSystemScript._is_tool(str(held.item_name)) and not held.is_broken():
		return [held]
	return []

func craft_recipe(recipe: Dictionary, from_ground: bool = false) -> void:
	if inventory == null or is_dead or is_performing_interruptible_action() or not CraftingSystemScript.RECIPES.has(recipe):
		return
	var out: Dictionary = recipe["output"]
	var main := get_parent()
	if out["type"] == "shelter":
		main.begin_shelter_placement(self, recipe, from_ground)
		return
	if out["type"] == "campfire":
		await _craft_campfire(from_ground)
		return
	if from_ground:
		if main == null or not main.has_method("craft_ground_recipe"):
			return
		if await main.craft_ground_recipe(self, recipe):
			_post_craft_success(recipe, out)
		elif not CraftingSystemScript.craft_error.is_empty():
			notice.emit(CraftingSystemScript.craft_error)
		return
	if not CraftingSystemScript.can_craft_with(recipe, inventory.items):
		notice.emit(GameLang.t("No tienes los materiales necesarios.", "You do not have the needed materials."))
		return
	if not await _await_recipe_work(main, out):
		return
	var worn_inputs: Array = []
	for name_in_recipe in recipe.inputs:
		var slot: String = CLOTHING_SLOTS.get(name_in_recipe, "")
		if not slot.is_empty() and _equipped_slots.get(slot) == name_in_recipe:
			var garment = _equipped_item_for_slot(slot)
			if garment != null:
				worn_inputs.append(garment)
	if not CraftingSystemScript.craft(recipe, inventory):
		notice.emit(CraftingSystemScript.craft_error)
		return
	for garment in worn_inputs:
		if not inventory.items.has(garment):
			unequip_clothing(garment.item_name)
	_post_craft_success(recipe, out)

func _await_recipe_work(main: Node, out: Dictionary) -> bool:
	var opening_can := str(out["name"]).contains("abierta")
	var duration := 1.5 if opening_can else 2.0
	play_action_animation("plant" if opening_can else "forage", duration)
	notice.emit(GameLang.t("Abriendo lata con cuchillo...", "Opening can with knife...") if opening_can else GameLang.t("Crafteando...", "Crafting..."))
	var craft_hud = main.get("hud") if main != null else null
	if craft_hud != null and craft_hud.has_method("show_countdown"):
		craft_hud.show_countdown(GameLang.t("Abriendo lata", "Opening can") if opening_can else GameLang.t("Crafteando", "Crafting"), duration)
	# Commit only after the interruptible action, using the current ingredients
	# and capacity. Cancelling must not produce an item or wear out the tool.
	return await _await_local_action(duration)

func _post_craft_success(_recipe: Dictionary, out: Dictionary) -> void:
	if (str(out.get("type", "")) == "weapon_bow" or str(out.get("name", "")) in ["Arco de madera", "Arco reforzado"]) and _find_free_back_slot() >= 0:
		_store_inventory_item_type_on_back("weapon_bow", "el arco")
	inventory.changed.emit()
	notice.emit(GameLang.t("Has crafteado: %s.", "You crafted: %s.") % out["name"])

func _toggle_sit(silent := false) -> void:
	var has_rifle := _has_rifle_equipped()
	if is_prone:
		is_prone = false
		is_sitting = false
		_sit_cooldown = 0.3
		if has_rifle and not _rifle_getup_animation.is_empty():
			third_person_action_animation = _rifle_getup_animation
			third_person_action_timer = 2.0
			third_person_animation_player.play(_rifle_getup_animation, 0.1)
		elif not third_person_sit_animation.is_empty():
			third_person_animation_player.play(third_person_sit_animation, 0.1)
		if not silent:
			notice.emit(GameLang.t("Te levantas.", "You get up."))
	elif is_sitting:
		if has_rifle and not _rifle_prone_animation.is_empty():
			is_prone = true
			is_sitting = false
			_sit_cooldown = 0.3
			third_person_animation_player.play(_rifle_prone_animation, 0.1)
			if not silent:
				notice.emit(GameLang.t("Te estiras. Pulsa S para levantarte.", "You stretch. Press S to get up."))
		else:
			is_sitting = false
			_sit_cooldown = 0.3
			if not silent:
				notice.emit(GameLang.t("Te levantas.", "You get up."))
	else:
		is_sitting = true
		_sit_cooldown = 0.3
		if has_rifle and not _rifle_sit_animation.is_empty():
			third_person_animation_player.play(_rifle_sit_animation, 0.1)
		elif not third_person_sit_animation.is_empty():
			third_person_animation_player.play(third_person_sit_animation, 0.1)
		if not silent:
			notice.emit(GameLang.t("Te sientas. Pulsa S para tumbarte.", "You sit down. Press S to lie down."))

func _eat_held_item() -> void:
	if _consumption_pending or is_dead:
		return
	var item = get_held_item()
	if item == null or item.item_type != "food":
		notice.emit(GameLang.t("No tienes comida en la mano.", "You have no food in your hand."))
		return
	if _uses_sailing_consumption_pose():
		_consume_aboard(item)
		return
	# Canned food must be opened with knife/axe before eating
	if item.item_name.begins_with("Lata de ") and not item.item_name.ends_with(" abierta") and item.durability > 0.0:
		_open_food_can(item)
		return
	_start_consumption(item, "eat", 2.0)


func _open_food_can(item) -> void:
	if not _inventory_has_blade():
		notice.emit(GameLang.t("Necesitas un cuchillo o hacha para abrir la lata.", "You need a knife or axe to open the can."))
		return
	# Keep the selected unit's identity, including spoilage and cargo metadata.
	# Split the unopened remainder without merging it into a different stack.
	if item.quantity > 1 and not inventory.split_stack(item, item.quantity - 1):
		notice.emit(GameLang.t("No tienes espacio para la lata abierta.", "You have no room for the opened can."))
		return
	item.durability = 100.0
	item.max_durability = 100.0
	item.item_name += " abierta"
	inventory.changed.emit()
	if get_held_item() == item:
		_sync_held_item()
	notice.emit(GameLang.t("Abres la lata con el cuchillo. Ahora puedes comer.", "You open the can with the knife. You can eat now."))


func _uses_sailing_consumption_pose() -> bool:
	return _is_sailing() and _uses_consumption_overlay()

func _uses_consumption_overlay() -> bool:
	# Keep low stances on land too. A ground pickup owns its own full-body
	# take, including the planted transition from kneeling to eating.
	# A bare network action without a matching prop has no arm solver;
	# play the authored gesture instead of leaving both hands at rest.
	if is_puppet and ((_puppet_action_audio_kind == "eat" and _food_grip == null) \
			or (_puppet_action_audio_kind == "drink" and _drink_grip == null)):
		return false
	return _ground_gesture == null and (is_crouching or is_sitting or is_prone \
		or (not _boat_standing and _is_sailing()))

func _sailing_consumption_active() -> bool:
	return _consumption_pending or (is_puppet and _puppet_action_audio_kind in ["drink", "eat"])

## Remote consumption starts with its first pose packet; repeated snapshots
## keep that clock so the hand does not restart its reach on every update.
func _sailing_consumption_progress() -> float:
	if is_instance_valid(_active_consumption_timer):
		return clampf(1.0 - _active_consumption_timer.time_left / _active_consumption_timer.wait_time, 0.0, 1.0)
	var duration := _drink_animation_length if _puppet_action_audio_kind == "drink" else 2.0
	return clampf(float(Time.get_ticks_msec() - _puppet_consumption_started_msec) / (duration * 1000.0), 0.0, 1.0)

func _consumption_clip_time(drinking: bool) -> float:
	if _uses_consumption_overlay() and _sailing_consumption_active():
		return _sailing_consumption_progress() * (_drink_animation_length if drinking else 2.0)
	var clip := third_person_drink_animation if drinking else third_person_eat_animation
	if clip.is_empty() or not is_instance_valid(third_person_animation_player) or third_person_animation_player.current_animation != clip:
		return -1.0
	return third_person_animation_player.current_animation_position

var _consumption_audio: AudioStreamPlayer3D
# Contact window measured in Drinking.glb: raising/lowering the bottle is
# silent. Follow animation time so pauses, seeks and remote playback agree.
const DRINK_SIP_START := 3.30
const DRINK_SIP_END := 4.85
const EAT_BITE_START := 0.65
const EAT_BITE_END := 1.70

func _stop_consumption_audio() -> void:
	if is_instance_valid(_consumption_audio):
		_consumption_audio.stop()

func _is_consumption_audio_active() -> bool:
	if is_puppet:
		return not is_dead and _puppet_action_audio_kind in ["eat","drink"]
	if _consumption_pending or _interact_busy:
		return true
	var main := get_tree().current_scene if get_tree() != null else null
	return main != null and main.get("_drink_hold_actor") == self

func _play_consumption_audio(drinking: bool, duration: float, serial: int) -> void:
	if not is_instance_valid(_consumption_audio):
		_consumption_audio = AudioStreamPlayer3D.new()
		_consumption_audio.name = "ConsumptionAudio"
		_consumption_audio.position = Vector3(0, 1.5, 0)
		_consumption_audio.max_distance = 28.0
		_consumption_audio.unit_size = 12.0
		add_child(_consumption_audio)
	_consumption_audio.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED if not is_puppet else AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	_consumption_audio.volume_db = 8.0
	# The bite recordings already peak near full scale. Leave room for a
	# simultaneous wave impact when the camera is close to the galley.
	_consumption_audio.max_db = -4.0 if is_instance_valid(rowing_boat) and rowing_boat.has_method("sailing_status") else 6.0
	var pose_action := _consumption_pending \
		or (is_puppet and _puppet_action_audio_kind in ["drink", "eat"]) \
		or (not drinking and third_person_action_timer > 0.0 and third_person_action_animation == third_person_eat_animation)
	var pose_clip := third_person_drink_animation if drinking else third_person_eat_animation
	if pose_action and (is_puppet or (third_person_animation_player != null and not pose_clip.is_empty())):
		_play_pose_consumption_audio(drinking, serial)
		return
	var paths := ["res://BEBER.mp3"] if drinking else ["res://assets/audio/consumption/eat_00.ogg", "res://assets/audio/consumption/eat_01.ogg", "res://assets/audio/consumption/eat_02.ogg"]
	var first_stream := load(paths.pick_random()) as AudioStream
	if first_stream != null and _action_serial == serial and not is_dead:
		_consumption_audio.stream = first_stream
		_consumption_audio.pitch_scale = randf_range(.96, 1.04)
		_consumption_audio.play()
	var first_wait := minf(duration, (first_stream.get_length() if first_stream != null else 0.6) + 0.08)
	await get_tree().create_timer(maxf(0.05, first_wait)).timeout
	var remaining := duration - first_wait
	while remaining > .05 and _is_consumption_audio_active() and _action_serial == serial and not is_dead:
		var stream := load(paths.pick_random()) as AudioStream
		if stream == null:
			return
		_consumption_audio.stream = stream
		_consumption_audio.pitch_scale = randf_range(.96, 1.04)
		_consumption_audio.play()
		var pause := minf(remaining, stream.get_length() + .10)
		await get_tree().create_timer(maxf(.05, pause)).timeout
		remaining -= pause
	if _action_serial == serial and not _is_consumption_audio_active():
		_stop_consumption_audio()

func _play_pose_consumption_audio(drinking: bool, serial: int) -> void:
	var paths := ["res://BEBER.mp3"] if drinking else ["res://assets/audio/consumption/eat_00.ogg", "res://assets/audio/consumption/eat_01.ogg", "res://assets/audio/consumption/eat_02.ogg"]
	var stream := load(paths.pick_random()) as AudioStream
	if stream == null:
		return
	var sound_start := DRINK_SIP_START if drinking else EAT_BITE_START
	var sound_end := DRINK_SIP_END if drinking else EAT_BITE_END
	var previous_phase := -1.0
	var played := false
	while _action_serial == serial and _is_consumption_audio_active() and not is_dead:
		# Puppet audio is announced before its AnimationPlayer changes clip.
		await get_tree().process_frame
		if _action_serial != serial or not _is_consumption_audio_active() or is_dead:
			break
		var phase := _consumption_clip_time(drinking)
		if phase < 0.0:
			_stop_consumption_audio()
			continue
		if phase < previous_phase:
			played = false
		previous_phase = phase
		if phase < sound_start or phase >= sound_end:
			_stop_consumption_audio()
			continue
		if not played:
			played = true
			var offset := phase - sound_start
			if offset < stream.get_length():
				_consumption_audio.stream = stream
				_consumption_audio.pitch_scale = 1.0
				_consumption_audio.play(offset)
	if _action_serial == serial:
		_stop_consumption_audio()

func _play_bottle_fill_audio(duration: float, serial: int) -> void:
	if not is_instance_valid(_consumption_audio):
		_consumption_audio = AudioStreamPlayer3D.new()
		_consumption_audio.name = "ConsumptionAudio"
		_consumption_audio.position = Vector3(0, 1.5, 0)
		_consumption_audio.max_distance = 28.0
		_consumption_audio.unit_size = 12.0
		add_child(_consumption_audio)
	_consumption_audio.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED if not is_puppet else AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	_consumption_audio.volume_db = 8.0
	_consumption_audio.max_db = 6.0
	var stream := load("res://RELLENARBOTELLA.mp3") as AudioStream
	if stream != null and _action_serial == serial and not is_dead:
		_consumption_audio.stream = stream
		_consumption_audio.pitch_scale = randf_range(.98, 1.02)
		_consumption_audio.play()
	await get_tree().create_timer(maxf(0.05, duration)).timeout
	if _action_serial == serial:
		_stop_consumption_audio()

func _start_consumption(item, animation: String, duration: float) -> void:
	if _consumption_pending or is_dead or stats == null:
		return
	var start_serial := _mark_action_started()
	_consumption_pending = true
	_consumption_is_drink = animation == "drink"
	_consumption_item_name = str(item.item_name)
	if _consumption_is_drink:
		_build_third_person_drink_bottle_left_hand()
	elif _is_sailing() and get_held_item() != item and is_instance_valid(third_person_hand_item_root):
		# A menu meal can be a different item from the one held. Only borrow
		# the visual slot: equipping here would force the skipper off the helm.
		for child in third_person_hand_item_root.get_children():
			third_person_hand_item_root.remove_child(child)
			child.free()
		_build_held_food(_consumption_item_name)
		_fit_held_prop_to_palm(item)
		third_person_hand_item_root.visible = true
	var body_animation := not _uses_consumption_overlay()
	if body_animation:
		play_action_animation(animation, duration)
	_play_consumption_audio(animation == "drink", duration, start_serial)
	notice.emit(GameLang.t("Bebiendo...", "Drinking...") if animation == "drink" else GameLang.t("Comiendo...", "Eating..."))
	var timer := Timer.new()
	timer.one_shot = true
	timer.wait_time = maxf(duration, 0.01)
	_active_consumption_timer = timer
	timer.timeout.connect(func():
		if _active_consumption_timer == timer:
			_active_consumption_timer = null
		timer.queue_free()
		if _action_serial != start_serial or not _consumption_pending:
			return
		_consumption_pending = false
		# The item timer and visual clip can tick on different frames. A
		# finished sip must not consume the next deck command as a cancel.
		if body_animation and _is_sailing() and third_person_action_animation in [third_person_drink_animation, third_person_eat_animation]:
			third_person_action_timer = 0.0
			third_person_action_animation = ""
		_stop_consumption_audio()
		# Resolve by identity: sorting, moving or dropping cannot consume another item.
		if not is_dead and inventory != null and stats != null:
			var index: int = inventory.items.find(item)
			if index >= 0:
				var consumed: bool = inventory.use_index(index, stats)
				if consumed:
					stats.changed.emit()
					if is_instance_valid(rowing_boat) and rowing_boat.has_method("commit_provisions"):
						rowing_boat.commit_provisions()
					if item.item_name == "Carne humana":
						stats.health = 0.0
						stats.changed.emit()
						die()
		_clear_third_person_drink_bottle_left_hand()
		_sync_held_item()
	)
	add_child(timer)
	timer.start()

# Consumption follows the selected item's identity aboard. Upright sailors
# use the full animation; helm and crouched postures keep their body pose
# while only the arm carrying the bottle or food leaves its contact.
func _consume_aboard(item) -> bool:
	if not _is_sailing() or item == null or _consumption_pending or is_dead or is_sleeping or stats == null:
		return false
	var kind := ""
	if str(item.item_type) == "water":
		kind = "drink"
	elif str(item.item_type) == "food":
		if item.item_name.begins_with("Lata de ") and not item.item_name.ends_with(" abierta") and item.durability > 0.0:
			_open_food_can(item)
			return true
		kind = "eat"
	elif str(item.item_type) == "medical":
		if inventory == null:
			return false
		var index: int = inventory.items.find(item)
		if index >= 0 and inventory.use_index(index, stats):
			stats.changed.emit()
			notice.emit(GameLang.t("Aplicas %s.", "You apply %s.") % str(item.item_name))
			return true
		return false
	if kind.is_empty():
		return false
	if item.has_method("is_broken") and item.is_broken():
		notice.emit(GameLang.t("La botella esta vacia.", "The bottle is empty."))
		return true
	var held = get_held_item()
	if held != null and str(held.item_type) not in ["food", "water"]:
		_store_held_item()
		if get_held_item() != null:
			return false
	_start_consumption(item, kind, _drink_animation_length if kind == "drink" else 2.0)
	return true

func _sailing_mouth_target(seat: Transform3D) -> Vector3:
	if not is_instance_valid(_hand_skeleton) or _head_bone_idx < 0:
		return seat.origin + seat.basis.z * .25 + seat.basis.y * 1.3
	return ConsumptionPose.mouth(self, _hand_skeleton).origin

func _drink_held_item() -> void:
	if _consumption_pending or is_dead:
		return
	var item = get_held_item()
	if item == null or item.item_type != "water":
		notice.emit(GameLang.t("No tienes agua en la mano.", "You have no water in your hand."))
		return
	if item.is_broken():
		notice.emit(GameLang.t("La botella esta vacia.", "The bottle is empty."))
		return
	if _uses_sailing_consumption_pose():
		_consume_aboard(item)
		return
	_start_consumption(item, "drink", _drink_animation_length)

# The inventory can have been sorted or a weapon moved since the last sync.
# Send the exact layout on the same reliable channel as the drop.
func _prepare_player_drop(source: Dictionary) -> bool:
	var world = get_parent()
	if world != null and world.has_method("_sync_local_player_inventory") and world.player == self \
			and world.net != null and world.net.is_connected and not world.net.is_host:
		if world._inventory_change_pending:
			return false
		if source.has("inventory"):
			source["receipt"] = Time.get_ticks_usec()
		set_meta("pending_drop_source", source)
		world._sync_local_player_inventory()
	return true

func _drop_held_item() -> void:
	var item = get_held_item()
	if item == null:
		# An item mounted on the back is outside the inventory by design. It
		# still needs a single, physical drop path so releasing it cannot leave
		# the back visual behind or create a second copy on the ground.
		if _drop_stored_back_item():
			return
		notice.emit(GameLang.t("No tienes nada que soltar.", "You have nothing to drop."))
		return
	if _held_item_external:
		if not _prepare_player_drop({"hand": true}):
			return
		var item_name := str(item.item_name)
		var item_type := str(item.item_type)
		var drop_pos := global_position + (global_transform.basis * Vector3.FORWARD * 0.8)
		drop_pos.y = global_position.y
		set_meta("last_dropped_durability", float(item.durability))
		set_meta("last_dropped_max_durability", float(item.max_durability))
		set_meta("last_dropped_wetness", float(item.wetness))
		set_meta("last_dropped_pelt", str(item.get_meta("pelt_species", "")))
		item_dropped.emit(item_name, item_type, float(item.weight), 1, float(item.use_value), drop_pos, get_current_clothing_color(item_name), item.is_broken(), float(item.spoilage))
		_held_item_reference = null
		_held_item_external = false
		held_index = -1
		_sync_held_item()
		notice.emit(GameLang.t("Sueltas %s.", "You drop %s.") % item_name)
		return
	drop_inventory_item(inventory.items.find(item))

func _store_held_item() -> void:
	_held_selection_revision += 1
	var item = get_held_item()
	if item == null:
		notice.emit(GameLang.t("No tienes nada en la mano.", "You have nothing in your hand."))
		return
	# Rifle, cana y palo afilado son equipo de espalda. Nunca se guardan como
	# un objeto normal del inventario al pulsar H o el boton equivalente.
	if _is_back_only_item(item) and can_store_item_on_back(item):
		store_held_on_back()
		return
	# Objects taken from a shoulder are held outside the inventory until the
	# player explicitly stores them. Add that single physical unit now; normal
	# inventory-held items are already present and only need their visual cleared.
	if _held_item_external:
		if inventory == null or not _store_long_item(inventory, item):
			notice.emit(GameLang.t("No hay espacio para guardar %s.", "No room to store %s.") % item.item_name)
			return
	_held_item_reference = null
	_held_item_external = false
	held_index = -1
	# Clear hands visual - item stays in inventory but is not shown in hand
	if hands != null:
		hands.clear_hands()
	# Re-sync third person equipment: clear hand items but keep backpack on back
	if third_person_hand_item_root != null:
		for child in third_person_hand_item_root.get_children():
			third_person_hand_item_root.remove_child(child)
			child.free()
	# Rebuild backpack if equipped
	var equip_has_bp: bool = equipment != null and equipment.has_equipped("backpack")
	var eq_bp_set: bool = not equipped_backpack.is_empty()
	if third_person_back_item_root != null:
		if not equip_has_bp:
			for child in third_person_back_item_root.get_children():
				if _stored_back_visuals.has(child):
					continue
				third_person_back_item_root.remove_child(child)
				child.free()
		if (inventory != null or is_puppet) and not equip_has_bp and eq_bp_set:
			_build_third_person_backpack()
	notice.emit(GameLang.t("Guardas %s en el inventario.", "You store %s in the inventory.") % item.item_name)
	_rifle_in_hands = false
	_sync_third_person_equipment(null)
	_update_crosshair(false)

func _prepare_torch_drop(item: Item) -> void:
	set_meta("last_torch_durability", item.durability)
	set_meta("last_torch_lit", item.is_lit_torch())
	if item == get_held_item() and torch_light != null:
		torch_light.visible = false

func drop_inventory_item(index: int) -> void:
	if inventory == null or index < 0 or index >= inventory.items.size():
		return
	if not _prepare_player_drop({"inventory": index}):
		return
	var item = inventory.items[index]
	var item_name := str(item.item_name)
	var item_type := str(item.item_type)
	# La instancia puesta se reconoce ANTES de sacarla del inventario: después
	# la resolución por nombre ya no puede encontrarla.
	var drop_worn_backpack: bool = item_type == "backpack" and (str(item.get_meta("equipped_slot", "")) == "backpack" or item == _equipped_item_for_slot("backpack"))
	set_meta("last_dropped_camo", clothing_has_camo(item_name, item))
	var drop_worn_clothing: bool = CLOTHING_SLOTS.has(item_name) and item == _equipped_item_for_slot(CLOTHING_SLOTS[item_name])
	if item_type == "tool_torch":
		_prepare_torch_drop(item)
	# Water bottles: append fill state to display name
	if item_type == "water" and item_name == "Botella de agua":
		if float(item.durability) >= float(item.max_durability):
			item_name = "Botella de agua llena"
		elif item.is_broken():
			item_name = "Botella de plastico"
			item_type = "misc"
	# Soltar deja caer una sola unidad del stack; el resto se queda en el
	# inventario (y en la mano si era el objeto sostenido).
	var drop_qty := 1
	var drop_pos := global_position + (global_transform.basis * Vector3.FORWARD * 0.8)
	drop_pos.y = global_position.y
	var drop_color: Color = item.get_meta("clothing_color", get_current_clothing_color(item_name))
	# Preservar durabilidad al soltar: usar metas del jugador como canal
	# (mismo patron que last_torch_durability)
	set_meta("last_dropped_durability", float(item.durability))
	set_meta("last_dropped_max_durability", float(item.max_durability))
	set_meta("last_dropped_wetness", float(item.wetness))
	set_meta("last_dropped_pelt", str(item.get_meta("pelt_species", "")))
	var is_broken := false
	if item.has_method("is_broken"):
		is_broken = item.is_broken()
	inventory.remove_index(index, drop_qty)
	if item_type == "backpack":
		# El contenido anidado viaja con la unidad soltada solo cuando el stack
		# sale del todo del inventario.
		var packed: Array = []
		var was_worn: bool = drop_worn_backpack
		if inventory.items.find(item) < 0:
			for c in item.contents:
				if c != null:
					packed.append(c.to_dict())
			item.contents.clear()
		# Soltar la mochila puesta la desequipa aunque queden repuestos sin
		# equipar: la capacidad baja a los bolsillos y lo que no quepa viaja
		# dentro del drop en vez de desparramarse. Soltar solo un repuesto no
		# cambia la capacidad, y una pila con otra unidad sigue equipada.
		if was_worn and inventory.items.find(item) < 0:
			# El exceso no cabe sin la mochila: viaja dentro del drop, no al suelo.
			packed.append_array(_pack_backpack_drop_contents())
			equipped_backpack = ""
			_recalculate_carry_capacity()
		if not packed.is_empty():
			set_meta("pending_backpack_contents", packed)
	item_dropped.emit(item_name, item_type, float(item.weight), drop_qty, float(item.use_value), drop_pos, drop_color, is_broken, float(item.spoilage))
	# Losing pockets can emit more drops. Finish this one before recalculating
	# capacity, so neither its slot nor its one-shot metadata can be reused.
	if drop_worn_clothing:
		unequip_clothing(item_name)
	# A weapon taken from a shoulder is owned by the hand, not inventory.
	# Dropping unrelated cargo must never clear that external ownership.
	if _held_item_external and _held_item_reference != null:
		held_index = -1
	elif _held_item_reference != null and inventory.items.has(_held_item_reference):
		held_index = inventory.items.find(_held_item_reference)
	else:
		_held_item_reference = null
		_held_item_external = false
		held_index = -1
	_sync_held_item()
	notice.emit(GameLang.t("Sueltas %s.", "You drop %s.") % item_name)

func _update_drop_key(pressed: bool, delta: float) -> void:
	if not _g_holding:
		if not pressed:
			return
		_g_holding = true
		_g_hold_time = 0.0
		_g_hold_item = get_held_item()
		_g_hold_revision = _held_selection_revision
		_throw_charging = false
		_throw_anim_frozen = false
	# Keep a cancelled press latched until key-up. A pickup, restore or
	# re-selection during the wind-up must not throw the replacement.
	var valid: bool = _g_hold_revision == _held_selection_revision and _g_hold_item == get_held_item() and not is_dead
	if not pressed or not valid:
		_g_holding = pressed
		_g_hold_item = null
		_g_hold_revision = -1
		var charged := _throw_charging
		if charged:
			_throw_charging = false
			_throw_anim_frozen = false
			if third_person_animation_player != null:
				third_person_animation_player.speed_scale = 1.0
		if not valid:
			return
		if charged:
			if _has_throwable_weapon_equipped():
				_throw_aimed_weapon()
			else:
				_throw_held_item(clampf(_throw_charge_time / THROW_MAX_CHARGE_TIME, 0.15, 1.0))
		elif _g_hold_time < HOLD_THRESHOLD:
			_drop_held_item()
		return
	_g_hold_time += delta
	if _g_hold_time < HOLD_THRESHOLD or _throw_charging or _g_hold_item == null \
			or _g_hold_item.item_type == "weapon_rifle" or _is_fishing or is_sleeping:
		return
	_throw_charging = true
	_throw_charge_time = 0.0
	if not (_g_hold_item.item_name in ["Lanza", "Lanza de hueso", "Palo afilado"] and not _bow_aim_idle_animation.is_empty()):
		_start_throw_animation()

func _throw_animation_name() -> String:
	return _motion("throw_object", third_person_attack_animation)

func _throw_visual_release_phase() -> float:
	if _throw_release_item != null:
		return clampf(1.0 - _throw_release_timer / THROW_RELEASE_DELAY, 0.0, 1.0)
	if is_puppet and _puppet_anim == "throw" and third_person_animation_player != null:
		return clampf((third_person_animation_player.current_animation_position - THROW_ANIM_FREEZE_TIME) / THROW_RELEASE_DELAY, 0.0, 1.0)
	return 0.0

# The donor's forward hand acceleration peaks at 0.83 s. Starting at 0.40 s
# aligns it with the existing 0.42 s release, without changing combat timing.
func _start_throw_animation() -> void:
	var clip := _throw_animation_name()
	if not clip.is_empty() and third_person_animation_player != null:
		var atk_anim := third_person_animation_player.get_animation(clip)
		if atk_anim != null:
			atk_anim.loop_mode = Animation.LOOP_NONE
		third_person_action_animation = clip
		third_person_action_timer = 0.8
		third_person_animation_player.play(clip, 0.08)

# Tirar el item en mano lejos, con fuerza según carga y distancia según peso.
# La animación de ataque ya empezó al cargar. Al soltar G, lanza el objeto
# con toda la fuerza almacenada, usando física real (RigidBody3D).
func _throw_held_item(charge: float) -> void:
	var item = get_held_item()
	if item == null:
		notice.emit(GameLang.t("No tienes nada en la mano para tirar.", "You have nothing in your hand to throw."))
		return
	if str(item.item_type) == "weapon_rifle":
		notice.emit(GameLang.t("No puedes tirar el rifle.", "You cannot throw the rifle."))
		return
	if _consumption_pending or get_tree().current_scene == null:
		return
	# Capture the current prop before inventory.changed rebuilds the hand.
	var thrown_visual := Node3D.new()
	if not _try_spawn_item_visual(thrown_visual, item, str(item.item_name)):
		thrown_visual.free()
		notice.emit(GameLang.t("No se ha podido preparar el modelo del objeto.", "The item model could not be prepared."))
		return
	var item_name := str(item.item_name)
	var item_type := str(item.item_type)
	var item_weight := float(item.weight)
	# Keep a private snapshot until impact. Another item can be dropped or
	# selected during the flight, including a second copy of the same garment.
	var unit: Dictionary = item.to_dict()
	unit.quantity = 1
	unit.flight_id = Time.get_ticks_usec()
	var drop_color: Color = item.get_meta("clothing_color", get_current_clothing_color(item_name))
	var camo := clothing_has_camo(item_name, item)
	var worn := CLOTHING_SLOTS.has(item_name) and item == _equipped_item_for_slot(CLOTHING_SLOTS[item_name])
	var thrown_worn_backpack: bool = item_type == "backpack" and (str(item.get_meta("equipped_slot", "")) == "backpack" or item == _equipped_item_for_slot("backpack"))
	# Remove exactly one unit by identity, and leave the hand empty even for stacks.
	var idx: int = inventory.items.find(item) if inventory != null else -1
	if inventory == null or (idx < 0 and not _held_item_external):
		thrown_visual.free()
		return
	if item_type == "tool_torch" and torch_light != null:
		torch_light.visible = false
	_held_item_reference = null
	_held_item_external = false
	held_index = -1
	_held_selection_revision += 1
	inventory.in_flight.append(unit)
	if idx >= 0 and inventory.remove_index(idx, 1) == null:
		inventory.in_flight.erase(unit)
		thrown_visual.free()
		return
	if worn:
		unequip_clothing(item_name)
	if thrown_worn_backpack and not inventory.items.has(item):
		var packed: Array = unit.get("contents", [])
		packed.append_array(_pack_backpack_drop_contents())
		unit["contents"] = packed
		equipped_backpack = ""
		_recalculate_carry_capacity()
	_sync_held_item()
	# Fuerza de lanzamiento: la carga se escala, el peso la reduce
	var weight_factor := 1.0 / (1.0 + item_weight * 0.5)
	var throw_force: float = lerp(THROW_MIN_FORCE, THROW_MAX_FORCE, charge) * weight_factor
	notice.emit(GameLang.t("Tiras %s.", "You throw %s.") % item_name)
	if third_person_animation_player != null and third_person_action_animation == _motion("throw_object"):
		# Ordinary tossed cargo releases immediately on G-up. Show its
		# follow-through now; aimed weapons retain their delayed release.
		third_person_animation_player.seek(THROW_ANIM_FREEZE_TIME + THROW_RELEASE_DELAY, true)
		third_person_animation_player.speed_scale = 1.0
		_update_hand_socket()
	# Lanzar desde la posición de la cámara hacia donde mira
	var launch_pos := third_person_hand_item_root.global_position if third_person_hand_item_root != null else camera.global_position
	# Dirección real de la cámara (incluye pitch - donde apunta la vista)
	var cam_dir := -camera.global_transform.basis.z.normalized()
	# Añadir un pequeño ángulo hacia arriba para que no caiga de golpe
	var launch_dir := (cam_dir + Vector3(0, 0.15, 0)).normalized()
	var launch_vel: Vector3 = launch_dir * throw_force
	# Lanzar el objeto con física real (RigidBody3D)
	_spawn_thrown_item_physics(unit, drop_color, camo, launch_pos, launch_vel, thrown_visual)

# Crea un RigidBody3D que vuela con física real (gravedad, colisiones).
# Al aterrizar genera el drop; si cae al agua: splash + ondas + hundimiento.
func _spawn_thrown_item_physics(unit: Dictionary, color: Color, camo: bool, start_pos: Vector3, velocity: Vector3, prepared_visual: Node3D) -> void:
	var scene := get_tree().current_scene
	# Crear RigidBody3D con física real
	var body := RigidBody3D.new()
	body.name = "ThrownItem_%d" % Time.get_ticks_msec()
	# La colisión sigue aproximadamente el tamaño real del objeto (un cubo fijo
	# hacía que piedras pequeñas y mochilas grandes se comportasen igual).
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = _thrown_item_collision_size(unit.name, unit.type, unit.weight)
	col.shape = shape
	body.add_child(col)
	body.add_child(prepared_visual)
	# Configurar física: gravedad normal, sin dormir
	body.gravity_scale = 1.0
	body.can_sleep = false
	# Capa de colisión: el objeto en capa 2, colisiona con todo excepto el jugador
	body.collision_layer = 2
	body.collision_mask = 1  # colisiona con capa 1 (terreno, objetos)
	# Excluir al jugador de la colisión
	body.add_collision_exception_with(self)
	# Lanzar
	scene.add_child(body)
	body.global_position = start_pos
	body.linear_velocity = velocity
	body.angular_velocity = Vector3(randf_range(-3, 3), randf_range(-3, 3), randf_range(-3, 3))
	# Monitorear colisiones para detectar aterrizaje
	var water_y := NAN
	var timeout := 8.0
	var rest_time := 0.0
	while timeout > 0.0 and is_instance_valid(body):
		await get_tree().physics_frame
		if not is_instance_valid(body):
			return
		var tick := body.get_physics_process_delta_time()
		timeout -= tick
		# Detectar contacto con suelo/agua; la velocidad baja por sí sola no basta,
		# porque podía convertir un objeto aún en el aire en un drop prematuro.
		var speed := body.linear_velocity.length()
		var pos := body.global_position
		water_y = GameConst.water_contact_height(scene, pos)
		if is_finite(water_y):
			if pos.y <= water_y + .08:
				break
		elif body.linear_velocity.y <= .5:
			var ground_y: float = scene._get_exact_ground_y(pos.x, pos.z, pos.y + 5.) if scene.has_method("_get_exact_ground_y") else 0.
			if pos.y <= ground_y + .10:
				break
		# Un objeto quieto apoyado sobre algo que no es suelo (p.ej. la tapa del
		# collider de un tronco) no cumple reached_ground — tras un reposo breve
		# se toma como aterrizado y el drop final se baja a la superficie real.
		if speed < 0.25:
			rest_time += tick
		else:
			rest_time = 0.0
		if rest_time > 0.8:
			break
	if not is_instance_valid(body) or not inventory.in_flight.has(unit) or is_dead:
		if is_instance_valid(body):
			body.queue_free()
		return
	var land_pos := body.global_position
	if is_finite(water_y):
		land_pos.y = water_y
		notice.emit(GameLang.t("Cae al agua con un chapoteo.", "It falls into the water with a splash."))
		_sink_thrown_item(body, land_pos)
	else:
		# A terrain probe would move the item from the hull to the seabed.
		if scene.has_method("_pos_on_rowboat_deck") and scene._pos_on_rowboat_deck(land_pos):
			land_pos.y -= shape.size.y * .5
		elif scene.has_method("_get_exact_ground_y"):
			land_pos.y = float(scene.call("_get_exact_ground_y", land_pos.x, land_pos.z, land_pos.y + 5.0)) + 0.06
		else:
			land_pos.y = 0.06
		body.queue_free()
	# A splash is a completed throw too. Commit the flight through the same
	# reliable drop as dry cargo, even if we disconnect before the next sync.
	while not _prepare_player_drop({"flight": unit.flight_id}):
		await get_tree().process_frame
		if is_dead or not inventory.in_flight.has(unit):
			return
	inventory.in_flight.erase(unit)
	var landed_contents: Array = unit.get("contents", [])
	if not landed_contents.is_empty():
		set_meta("pending_backpack_contents", landed_contents)
	set_meta("last_dropped_pelt", unit.get("pelt_species", ""))
	set_meta("last_dropped_durability", unit.durability)
	set_meta("last_dropped_max_durability", unit.max_durability)
	set_meta("last_dropped_wetness", unit.get("wetness", 0.0))
	set_meta("last_dropped_camo", camo)
	if unit.type == "tool_torch":
		set_meta("last_torch_lit", unit.get("torch_lit", false))
	if unit.type == "water" and unit.name == "Botella de agua":
		if unit.durability >= unit.max_durability:
			unit.name = "Botella de agua llena"
		elif unit.durability <= 0.0:
			unit.name = "Botella de plastico"
			unit.type = "misc"
	item_dropped.emit(unit.name, unit.type, unit.weight, 1, unit.use_value, land_pos, color,
		unit.durability <= 0.0, unit.get("spoilage", 0.0))

# Intenta usar el modelo real del item para el objeto lanzado
func _try_spawn_item_visual(parent: Node3D, item, item_name: String) -> bool:
	# Copy all parts, including procedural props, while this item is still held.
	if third_person_hand_item_root != null and get_held_item() == item:
		for child in third_person_hand_item_root.get_children():
			if child is Node3D and not child.is_queued_for_deletion():
				var copy := child.duplicate() as Node3D
				if copy != null:
					parent.add_child(copy)
		if parent.get_child_count() > 0:
			_normalize_thrown_visual(parent, item_name, str(item.item_type))
			return true
	# Opción 2: cargar modelo por nombre (fallback)
	var model_path := ""
	match item_name:
		"Botella de agua", "Botella de agua llena":
			model_path = REAL_BOTTLE_MODEL
		"Botella de plastico":
			model_path = REAL_PLASTIC_BOTTLE_MODEL
		"Carne ensartada", "Pez ensartado", "Carne asada en palo":
			model_path = REAL_MEAT_ON_STICK_MODEL
		"Cuchillo":
			model_path = GameConst.KNIFE_MODEL
		"Palo", "Palo afilado":
			model_path = REAL_WOOD_STICK_MODEL
		"Tronco":
			model_path = GameConst.LOG_MODEL
		"Piedra":
			model_path = REAL_STONE_MODEL
		_:
			# Intentar por tipo de item
			if item != null and str(item.item_type) == "tool_torch":
				model_path = REAL_WOOD_MODEL
	if model_path.is_empty():
		return false
	var model := _load_external_node3d(model_path)
	if model == null:
		return false
	model.name = "ThrownItemVisual"
	parent.add_child(model)
	_normalize_thrown_visual(model, item_name, str(item.item_type))
	return true

func _thrown_item_collision_size(item_name: String, item_type: String, item_weight: float) -> Vector3:
	var diameter := 0.22
	if item_type == "tool" or item_type == "tool_axe" or item_type == "weapon":
		diameter = 0.65
	elif item_type == "backpack" or item_type == "clothing":
		diameter = 0.55
	elif item_name in ["Palo", "Palo afilado"]:
		diameter = 0.50
	elif item_name == "Piedra":
		diameter = 0.24
	elif item_type == "food" or item_type == "water":
		diameter = 0.30
	diameter = clampf(diameter + item_weight * 0.01, 0.16, 0.85)
	return Vector3.ONE * diameter

func _normalize_thrown_visual(root: Node3D, item_name: String, item_type: String) -> void:
	var bounds := _hierarchy_local_aabb(root)
	if bounds.size.length_squared() <= 0.000001:
		return
	var target := 0.30
	if item_type == "tool" or item_type == "tool_axe" or item_type == "weapon":
		target = 0.70
	elif item_type == "backpack":
		target = 0.62
	elif item_name in ["Palo", "Palo afilado"]:
		target = 0.55
	elif item_name == "Piedra":
		target = 0.22
	var max_extent := maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z))
	if max_extent > 0.0001:
		root.scale *= clampf(target / max_extent, 0.05, 4.0)
	root.position = -bounds.get_center() * root.scale

# Hunde el objeto lanzado en el agua visualmente
func _sink_thrown_item(body: Node3D, at_pos: Vector3) -> void:
	if not is_instance_valid(body):
		return
	# Desactivar física y hundir
	var rb := body as RigidBody3D
	if rb != null:
		rb.freeze = true
	# Tween para hundir: bajar Y y desvanecer
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(body, "global_position", at_pos + Vector3(0, -1.5, 0), 1.5)
	# Desvanecer todos los meshes, también los anidados dentro de un GLB. Duplicar
	# el material evita cambiar accidentalmente el modelo que sigue en la mano.
	var mesh_nodes: Array[MeshInstance3D] = []
	_collect_thrown_meshes(body, mesh_nodes)
	for mesh_node in mesh_nodes:
		var source_mat := mesh_node.material_override as StandardMaterial3D
		if source_mat == null and mesh_node.mesh != null and mesh_node.mesh.get_surface_count() > 0:
			source_mat = mesh_node.mesh.surface_get_material(0) as StandardMaterial3D
		if source_mat == null:
			continue
		var mat := source_mat.duplicate() as StandardMaterial3D
		if mat == null:
			continue
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mesh_node.material_override = mat
		tween.tween_property(mat, "albedo_color:a", 0.0, 1.5)
	tween.chain().tween_callback(func(): body.queue_free())

func _collect_thrown_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for child in node.get_children():
		_collect_thrown_meshes(child, out)

# Splash de agua: partículas blancas/azules hacia arriba
func _play_water_splash_sound(at_pos: Vector3) -> void:
	var audio = _get_water_audio()
	if audio == null:
		return
	if audio.has_method("play_water_splash"):
		audio.call("play_water_splash", at_pos, true)
	elif audio.has_method("play_sfx"):
		audio.call("play_sfx", "water_splash", at_pos)

func _play_water_step_sound(at_pos: Vector3) -> void:
	var audio = _get_water_audio()
	if audio == null:
		return
	if audio.has_method("play_water_step"):
		audio.call("play_water_step", at_pos, is_sprinting)
	elif audio.has_method("play_sfx"):
		audio.call("play_sfx", "water_step", at_pos)

func _get_water_audio():
	var audio = get_node_or_null("/root/AudioSystem")
	if audio != null:
		return audio
	if has_meta("audio_system"):
		audio = get_meta("audio_system")
		if audio != null and is_instance_valid(audio):
			return audio
	# In the normal game AudioSystem is a child of Main, while the current
	# scene is Inicio. Walk the ownership tree so both launch paths resolve it.
	var owner_node: Node = self
	while owner_node != null:
		var scene_audio = owner_node.get("audio_system")
		if scene_audio != null and is_instance_valid(scene_audio):
			return scene_audio
		owner_node = owner_node.get_parent()
	return null

## Draw the real wading effects behind the loading overlay. Creating the
## resources alone does not compile the particle and transparent draw paths.
func warm_water_step(camera: Camera3D) -> void:
	if camera == null or DisplayServer.get_name() == "headless":
		return
	var holder := Node3D.new()
	add_child(holder)
	var pos := camera.to_global(Vector3(0, -0.35, -2.5))
	WaterContact.splash(holder, pos, .8, Vector3.FORWARD)
	for frame in 8:
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
	holder.free()

#endregion


#region ITEMS EN MANO Y EQUIPAMIENTO (PlayerHeldItems)
func _sync_held_item() -> void:
	if _ground_gesture != null:
		_ground_gesture.apply_equipment()
		return
	if _consumption_pending:
		return
	# En un puppet no hay inventario real: get_held_item() siempre es null y la
	# rama vacia desmontaba el rifle construido por _update_puppet_held_item
	# cada vez que equip_clothing re-sincronizaba (cambio de ropa de un bot =
	# pose de rifle con las manos vacias para siempre). El visual en mano del
	# puppet lo gobierna la red (_puppet_held), no el equipo.
	if is_puppet:
		return
	var held_item = get_held_item()
	if held_item == null:
		_generic_hand_grip = false
		_held_item_reference = null
		_held_item_external = false
		if hands != null:
			hands.clear_hands()
		_sync_third_person_equipment(null)
		_update_crosshair(false)
		return
	held_index = inventory.items.find(held_item) if inventory != null else -1
	if hands != null:
		hands.clear_hands()
		hands.current_item = held_item
	# Build the third-person prop after the item is marked as held. Several
	# equipment paths consult hands.has_item_in_hands() while synchronizing.
	_sync_third_person_equipment(held_item)
	_fit_held_prop_to_palm(held_item)
	_update_hand_socket()
	_update_crosshair(_has_rifle_equipped())

func _sync_third_person_equipment(held_item, preview_only := false) -> void:
	_generic_hand_grip = false
	_food_grip = null
	for stored_visual in _stored_back_visuals:
		if stored_visual != null and is_instance_valid(stored_visual):
			# El objeto del hombro sigue visible mientras se usa el otro
			# hombro o se lleva algo en la mano.
			stored_visual.visible = true
	if is_instance_valid(third_person_back_item_root):
		for slot in _stored_back_items.size():
			if _is_back_slot_occupied(slot) and not is_instance_valid(_stored_back_visuals[slot]):
				_build_stored_back_visual(slot)
	_rifle_in_hands = held_item != null and str(held_item.item_type) == "weapon_rifle"
	# H/J can change the weapon while aiming. Never let another rifle's
	# profile replace the cached M4 rig on the next HUD update.
	if not preview_only and is_instance_valid(_scope_overlay):
		if not _rifle_in_hands:
			_cancel_aim()
		elif held_item.item_name != _mounted_rifle_item:
			_create_scope_overlay()
			_update_scope_zoom()
	# Hide torch character when not holding a torch
	_torch_in_hands = held_item != null and str(held_item.item_type) == "tool_torch"
	_has_fishing_rod = held_item != null and str(held_item.item_type) == "tool_fishing"
	# Don't load rod animations here — only when fishing starts.
	# The rod visual uses the fallback model (ROD_MODEL_PATH) immediately.
	if not _has_fishing_rod:
		_is_fishing_idle = false
		_deactivate_rod_visual_overlay()
	var _is_holding_torch := _torch_in_hands
	if not _is_holding_torch:
		_clear_torch_attachment()
	if third_person_hand_item_root == null or third_person_back_item_root == null:
		if held_item != null and str(held_item.item_type) == "weapon_rifle":
			return
		return
	if is_sleeping:
		for child in third_person_hand_item_root.get_children():
			third_person_hand_item_root.remove_child(child)
			child.free()
		_clear_rifle_attachment()
		if held_item != null and str(held_item.item_type) == "weapon_rifle":
			return
	# Rebuild the hand slot from a clean state. Inventory change notifications
	# can synchronize the same equipped item repeatedly; retaining the previous
	# visual here accumulated duplicate rods and left one visible while fishing.
	for child in third_person_hand_item_root.get_children():
		third_person_hand_item_root.remove_child(child)
		child.free()
	_clear_rifle_attachment()
	var equip_has_bp: bool = equipment != null and equipment.has_equipped("backpack")
	if not equip_has_bp:
		for child in third_person_back_item_root.get_children():
			if _stored_back_visuals.has(child):
				continue
			third_person_back_item_root.remove_child(child)
			child.free()
	var eq_bp_set: bool = not equipped_backpack.is_empty()
	# Los puppets no tienen inventory: sin la excepcion el BackpackAsset
	# borrado arriba nunca se reconstruia y la mochila remota desaparecia.
	if (inventory != null or is_puppet) and not equip_has_bp and eq_bp_set:
		_build_third_person_backpack()
	# Ownership changes happen in pickup/store actions, never while drawing.
	_clear_rifle_on_back()
	# Caña de pescar: si está en el inventario y no en mano, moverla a la espalda
	var _has_rod_in_inventory := false
	if inventory != null and not inventory.items.is_empty():
		for item in inventory.items:
			if item != null and str(item.item_type) == "tool_fishing":
				_has_rod_in_inventory = true
				break
	var _rod_in_hands := held_item != null and str(held_item.item_type) == "tool_fishing"
	if not preview_only and _has_rod_in_inventory and not _rod_in_hands and not _has_stored_back_item_type("tool_fishing") and _back_slot_count() < 2:
		_store_inventory_fishing_rod_on_back()
	if hands != null and hands.has_item_in_hands():
		if held_item != null and str(held_item.item_type) == "weapon_rifle":
			_build_third_person_rifle(str(held_item.item_name))
			if not preview_only:
				_initialize_rifle_ammo()
			return
	if held_item == null:
		return
	var held_name := str(held_item.item_name)
	# Older saves can retain Hacha with the generic "tool" type. Resolve by
	# name before the generic tool/flashlight fallback so it always gets the axe.
	if held_name in ["Hacha", "Hacha de piedra"]:
		_build_third_person_axe()
		_clear_rifle_attachment()
		return
	if held_name in ["Arco de madera", "Arco reforzado", "Flecha de madera", "Flecha de piedra", "Flecha de hueso", "Flecha improvisada", "Lanza", "Lanza de hueso", "Palo afilado", "Boleadoras", "Cuerda", "Hueso", "Tendón", "Pluma", "Piedra afilada", "Cuchillo de piedra", "Cuchillo de hueso"]:
		_build_third_person_primitive(held_name)
		_clear_rifle_attachment()
		return
	if is_instance_valid(flashlight) and flashlight.visible and str(held_item.item_type) == "tool" and held_name in ["Linterna", "Flashlight"]:
		_build_third_person_flashlight()
		return
	match held_item.item_type:
		"backpack":
			_build_held_backpack(str(held_item.item_name))
			_clear_rifle_attachment()
		"weapon":
			if str(held_item.item_name) == "Lanza":
				_build_third_person_resource("Palo afilado")
			else:
				_build_third_person_knife()
			_clear_rifle_attachment()
		"weapon_rifle":
			_build_third_person_rifle(str(held_item.item_name))
			if not preview_only:
				_initialize_rifle_ammo()
		"tool", "tool_shovel", "tool_hammer", "tool_pickaxe":
			if held_name == "Pala":
				_build_third_person_tool(REAL_SHOVEL_MODEL, "ThirdPersonShovel", Color(0.18, 0.16, 0.12), 1.15)
			elif held_name == "Martillo":
				_build_third_person_tool(REAL_HAMMER_MODEL, "ThirdPersonHammer", Color(0.20, 0.15, 0.09))
			elif held_name == "Pico":
				_build_third_person_tool(REAL_PICKAXE_MODEL, "ThirdPersonPickaxe", Color(0.18, 0.15, 0.10), 0.9)
			else:
				_build_third_person_flashlight()
			_clear_rifle_attachment()
		"food":
			_build_held_food(str(held_item.item_name))
			_clear_rifle_attachment()
		"tool_matches":
			# The imported matchbox contains helper meshes with offsets intended for
			# the floor pickup. Use a compact hand prop so every part stays together.
			_add_held_box(third_person_hand_item_root, "HeldMatches", Vector3(0.12, 0.05, 0.075), Vector3.ZERO, Color(0.38, 0.16, 0.07), Vector3.ZERO)
		"water":
			var wname := str(held_item.item_name)
			if wname == "Botella de agua" or wname == "Botella de agua llena":
				_build_third_person_plastic_bottle()
			else:
				_build_third_person_bottle()
			_clear_rifle_attachment()
		"medical":
			_build_third_person_bandage(str(held_item.item_name))
			_clear_rifle_attachment()
		"battery":
			_build_third_person_battery()
			_clear_rifle_attachment()
		"tool_spear":
			_build_third_person_resource("Palo afilado")
		"resource", "material":
			_build_third_person_resource(str(held_item.item_name))
			_clear_rifle_attachment()
		"seed":
			_build_third_person_seed_bag()
			_clear_rifle_attachment()
		"clothing":
			_build_held_clothing(str(held_item.item_name), held_item)
			_clear_rifle_attachment()
		"misc":
			if str(held_item.item_name) == "Botella de plastico":
				_build_third_person_plastic_bottle()
			else:
				_build_third_person_pack()
			_clear_rifle_attachment()
		"tool_torch":
			if preview_only:
				_torch_in_hands = false
				_try_add_model_to_parent(third_person_hand_item_root, REAL_TORCH_MODEL, "HeldPickupTorch", Vector3.ZERO, Vector3.ZERO, Vector3.ONE)
			else:
				_build_third_person_torch()
			_clear_rifle_attachment()
		"tool_fishing":
			_build_third_person_fishing_rod()
			_clear_rifle_attachment()
		"tool_axe":
			_build_third_person_axe()
			_clear_rifle_attachment()
		"tool_hoe":
			_build_third_person_tool(REAL_HOE_MODEL, "ThirdPersonHoe", Color(0.20, 0.14, 0.08), 1.5)
			_clear_rifle_attachment()
		"ammo":
			var mag_path := "res://assets/models/weapons/m4_magazine.glb" if held_name == "Cargador de M4" else RIFLE_MAGAZINE_MODEL
			if not _add_named_held_model(mag_path, "HeldRifleMagazine"):
				_add_named_held_model(RIFLE_MAGAZINE_MODEL, "HeldRifleMagazine")
			_clear_rifle_attachment()
		FieldOptics.TYPE:
			_add_named_held_model(FieldOptics.MODEL, "HeldBinoculars")
			_clear_rifle_attachment()
		"collectible", "ammo_shell":
			_add_named_held_model(Coast.item_model(held_name), "HeldEvidence")
			_clear_rifle_attachment()
		_:
			_build_third_person_pack()
			_clear_rifle_attachment()

func _add_named_held_model(path: String, label: String) -> bool:
	if not _try_add_model_to_parent(third_person_hand_item_root, path, label, Vector3.ZERO, Vector3.ZERO, Vector3.ONE):
		return false
	if path in [MilitaryBoots.PICKUP, FieldOptics.MODEL]:
		# Keep the authored metres for _fit_held_prop_to_palm.
		return true
	var node := third_person_hand_item_root.get_node_or_null(label) as Node3D
	if node == null:
		return false
	var bounds := _hierarchy_local_aabb(node)
	var extent := maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z))
	if extent <= 0.00001:
		return true
	var target := 0.16
	if label == "HeldMatches": target = 0.13
	elif label == "HeldClothing": target = 0.25
	elif label == "HeldFish": target = GameConst.CATCH_LENGTH / third_person_hand_item_root.global_basis.get_scale().x
	elif label == "HeldMeat" or label == "HeldFig": target = 0.18
	node.scale *= target / extent
	node.position = -bounds.get_center() * node.scale
	return true

func _build_held_food(item_name: String) -> void:
	if item_name.begins_with("Lata de "):
		var path := "res://assets/models/props/food_can_415g.glb" if item_name.begins_with("Lata de atun") else "res://assets/models/props/canned_food_low.glb"
		_add_named_held_model(path, "HeldFoodCan")
	elif "ensartad" in item_name or item_name == "Carne asada en palo":
		_build_held_skewer(item_name)
	elif item_name.begins_with("Carne"):
		_add_named_held_model(REAL_MEAT_ON_STICK_MODEL, "HeldMeat")
	elif item_name.begins_with("Pez"):
		_add_named_held_model("res://assets/models/props/fish.glb", "HeldFish")
	elif item_name == "Naranja":
		_add_held_sphere(third_person_hand_item_root, "HeldOrange", Vector3.ONE * 0.08, Vector3.ZERO, Color(0.95, 0.35, 0.025), Vector3.ZERO)
	elif item_name == "Higo":
		_add_named_held_model("res://assets/models/props/fruit/fig.glb", "HeldFig")
	elif item_name.begins_with("Seta"):
		_add_named_held_model("res://assets/models/environment/mushrooms/amanita_muscaria_mushroom.glb", "HeldMushroom")
	elif item_name in ["Bayas", "Bayas silvestres", "Moras", "Verduras"]:
		for i in range(3):
			var berry := item_name != "Verduras"
			_add_held_sphere(third_person_hand_item_root, "HeldProduce%d" % i, Vector3.ONE * 0.025, Vector3((i - 1) * 0.035, 0.012 * (i % 2), 0), Color(0.4, 0.05, 0.12) if berry else Color(0.2, 0.45, 0.08), Vector3.ZERO)
	else:
		_build_third_person_pack()

func _build_held_skewer(item_name: String) -> void:
	# Stop the stick at the centre of the food, not beyond the bite.
	_add_held_cylinder(third_person_hand_item_root, "SkewerStick", 0.008, 0.39, Vector3(0, -.055, 0), Color(0.3, 0.18, 0.08), Vector3.ZERO)
	var food := _load_external_node3d("res://assets/models/props/fish.glb" if item_name == "Pez ensartado" else REAL_MEAT_ON_STICK_MODEL)
	if food == null:
		return
	food.name = "SkeweredFood"
	var bounds := _hierarchy_local_aabb(food)
	var extent := maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z))
	if extent <= 0.00001:
		food.free()
		return
	food.scale = Vector3.ONE * (0.18 / extent)
	food.position = Vector3(0, 0.14, 0) - food.basis * bounds.get_center()
	third_person_hand_item_root.add_child(food)

func _build_held_clothing(item_name: String, held_item = null) -> void:
	var ref_item = held_item if held_item != null else get_held_item()
	var path := MilitaryJackets.pickup_path(item_name)
	if path.is_empty():
		path = preload("res://scripts/AutumnClothes.gd").pickup_path(item_name)
	if path.is_empty():
		match item_name:
			"Pasamontañas": path = "res://assets/characters/adapted/civil/pickup_balaclava.glb"
			"Pasamontañas navideño": path = "res://assets/characters/adapted/civil/pickup_balaclava_navideno.glb"
			"Camiseta": path = "res://assets/characters/adapted/pickup_default_tops.glb"
			"Pantalones": path = "res://assets/characters/adapted/pickup_default_bottoms.glb"
			"Zapatillas", "Botas survival": path = "res://assets/characters/adapted/pickup_default_shoes.glb"
			"Sombrero de pescador", "Gorro de piel": path = GameConst.FISHERMANS_HAT_MODEL
			"Tocado de piel animal":
				var held_pelt := str(ref_item.get_meta("pelt_species", "")) if ref_item is Object and ref_item.has_meta("pelt_species") else ""
				path = str(GameConst.PELT_HEADDRESS.get(held_pelt, GameConst.PELT_HEADDRESS[GameConst.PELT_DEFAULT_SPECIES]))
			"Casco militar": path = GameConst.MILITARY_HELMET_MODEL
			"Linterna frontal": path = GameConst.HEADLAMP_MODEL
			"Guantes survival", "Guantes de trabajo", "Guantes militares": path = GameConst.GARDEN_GLOVES_MODEL
			"Guantes de piel": path = "res://assets/characters/adapted/pickup_soldier_hands.glb"
			"Botas militares": path = MilitaryBoots.PICKUP
			"Botas de piel": path = "res://assets/characters/adapted/pickup_military_boots.glb"
			"Chaqueta de piel", "Chaqueta militar", "Chaqueta militar azul", "Chaqueta militar negra II", "Chaqueta camuflaje", "Chaqueta camuflaje desert":
				path = "res://assets/characters/adapted/pickup_soldier_torso.glb"
			_:
				if item_name.begins_with("Pantalones"):
					path = "res://assets/characters/adapted/pickup_soldier_legs.glb"
				elif item_name.begins_with("Chaqueta"):
					path = "res://assets/characters/adapted/pickup_soldier_torso.glb"
	if path.is_empty() or not _add_named_held_model(path, "HeldClothing"):
		_build_third_person_clothing_bundle()
		return
	var held_node := third_person_hand_item_root.get_node_or_null("HeldClothing") if third_person_hand_item_root != null else null
	if held_node == null:
		return
	if item_name == "Botas survival":
		var shoe_mat := MaterialFactory.make_clothing_material("shoes", Color(0.05, 0.05, 0.05), 0.0)
		var shoe_meshes: Array = []
		_collect_mesh_instances(held_node, shoe_meshes)
		for smi in shoe_meshes:
			(smi as MeshInstance3D).material_override = shoe_mat
	elif item_name == "Tocado de piel animal":
		var pelt_sp := str(ref_item.get_meta("pelt_species", "")) if ref_item is Object and ref_item.has_meta("pelt_species") else ""
		if pelt_sp == "lobo negro":
			MaterialFactory.apply_black_wolf_coat(held_node)
	elif item_name in GameConst.PELT_FUR_ITEMS and item_name != "Tocado de piel animal":
		var sp2 := str(ref_item.get_meta("pelt_species", "")) if ref_item is Object and ref_item.has_meta("pelt_species") else ""
		var fm := MaterialFactory.pelt_fur_material(sp2) if not sp2.is_empty() else null
		if fm != null:
			var _hm: Array = []
			_collect_mesh_instances(held_node, _hm)
			for _mi in _hm:
				(_mi as MeshInstance3D).material_override = fm
	else:
		var scene_main := get_tree().current_scene if is_inside_tree() else null
		if scene_main != null and scene_main.has_method("_apply_military_drop_material"):
			var tint_col := get_current_clothing_color(item_name)
			if ref_item is Object and ref_item.has_meta("clothing_color"):
				var meta_col: Color = ref_item.get_meta("clothing_color")
				if meta_col.a > 0.0:
					tint_col = meta_col
			scene_main._apply_military_drop_material(item_name, held_node, tint_col)

func _build_held_backpack(bp_name: String) -> void:
	if not _try_add_model_to_parent(third_person_hand_item_root, _backpack_model_path(bp_name), "ThirdPersonBackpack", Vector3.ZERO, Vector3.ZERO, Vector3.ONE):
		_build_third_person_pack()

func _backpack_model_path(bp_name: String = "") -> String:
	if bp_name.is_empty():
		bp_name = equipped_backpack
	return GameConst.MILITARY_BACKPACK_MODEL if bp_name == "Mochila militar" else REAL_BACKPACK_MODEL

func _build_third_person_backpack() -> void:
	var bp_node := _load_external_node3d(_backpack_model_path())
	if bp_node == null:
		return
	var raw_aabb := _hierarchy_local_aabb(bp_node)
	if raw_aabb.size.y <= 0.0001 or raw_aabb.size.x <= 0.0001 or raw_aabb.size.z <= 0.0001:
		bp_node.queue_free()
		return
	bp_node.name = "BackpackAsset"
	var worn_height := 1.15 if equipped_backpack == "Mochila militar" else 1.3
	var bp_scale := worn_height / raw_aabb.size.y
	bp_node.scale = Vector3.ONE * bp_scale
	var center_offset := Vector3(
		-(raw_aabb.position.x + raw_aabb.size.x * 0.5) * bp_scale,
		-(raw_aabb.position.y + raw_aabb.size.y * 0.5) * bp_scale,
		-(raw_aabb.position.z + raw_aabb.size.z * 0.5) * bp_scale
	)
	bp_node.position = center_offset
	if equipped_backpack == "Mochila militar":
		bp_node.position.y -= 0.07
		if clothing_has_camo(equipped_backpack, _equipped_item_for_slot("backpack")):
			MilitaryJackets.apply_woodland_camo_recursive(bp_node)
	bp_node.rotation_degrees = Vector3(0, 180, 0)
	third_person_back_item_root.add_child(bp_node)

func _build_third_person_knife() -> void:
	_try_add_model_to_parent(third_person_hand_item_root, GameConst.KNIFE_MODEL, "ThirdPersonKnife", Vector3(0.0, 0.09, 0.02), Vector3(0, 90, 0), Vector3.ONE * 0.8)

func _traverse_mesh_aabb(node: Node, accumulated: Transform3D, state: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.visible = true
		var local_aabb := mi.get_aabb()
		if local_aabb.size != Vector3.ZERO:
			var world_aabb := accumulated * local_aabb
			if not state["has_aabb"]:
				state["aabb"] = world_aabb
				state["has_aabb"] = true
			else:
				state["aabb"] = (state["aabb"] as AABB).merge(world_aabb)
			state["mesh_count"] = state["mesh_count"] + 1
			var mc: int = state["mesh_count"]
	for child in node.get_children():
		if child is Node3D:
			var child_acc := accumulated * (child as Node3D).transform
			_traverse_mesh_aabb(child, child_acc, state)
		else:
			_traverse_mesh_aabb(child, accumulated, state)

func _disable_collision_recursive(node: Node) -> void:
	if node is CollisionShape3D:
		(node as CollisionShape3D).disabled = true
	elif node is CollisionObject3D:
		(node as CollisionObject3D).collision_layer = 0
		(node as CollisionObject3D).collision_mask = 0
	for child in node.get_children():
		_disable_collision_recursive(child)

func can_store_held_on_back() -> bool:
	return can_store_item_on_back(get_held_item())

func _back_slot_count() -> int:
	var count := 0
	for slot in range(_stored_back_items.size()):
		if _is_back_slot_occupied(slot):
			count += 1
	return count

func _is_back_slot_occupied(slot: int) -> bool:
	if slot < 0 or slot >= _stored_back_items.size():
		return false
	var entry = _stored_back_items[slot]
	return entry is Dictionary and not str(entry.get("name", "")).is_empty()

func _find_free_back_slot() -> int:
	return _free_shoulder(_stored_back_items)

static func _free_shoulder(slots: Array) -> int:
	for slot in slots.size():
		var entry = slots[slot]
		if not (entry is Dictionary) or str(entry.get("name", "")).is_empty():
			return slot
	return -1

func _back_shoulder_label(slot: int) -> String:
	return "izquierdo" if slot == BACK_SLOT_LEFT else "derecho"

func _back_shoulder_label_display(slot: int) -> String:
	return GameLang.t("izquierdo", "left") if slot == BACK_SLOT_LEFT else GameLang.t("derecho", "right")

static func _is_back_only_item(item) -> bool:
	if item == null:
		return false
	var item_type := str(item.item_type)
	return item_type == "weapon_rifle" or item_type == "weapon_bow" or item_type == "tool_fishing" or item_type == "tool_spear" or str(item.item_name) in ["Palo afilado", "Lanza", "Lanza de hueso"]

func receive_pickup_item(item, in_hand := false) -> bool:
	if item == null or inventory == null:
		return false
	if in_hand:
		return _take_pickup_in_hand(item)
	if (str(item.item_type) in ["weapon_rifle", "weapon_bow"] or str(item.item_name) in ["Arco de madera", "Arco reforzado"]) and int(item.quantity) == 1:
		var slot := _find_free_back_slot()
		if slot >= 0:
			_stored_back_items[slot] = _back_data_from_item(item)
			_build_stored_back_visual(slot)
			inventory.changed.emit()
			return true
	return inventory.add_item(item)

func can_take_pickup_in_hand(item: Item) -> bool:
	if inventory == null or item == null or item.quantity < 1 or is_dead or is_sleeping or _consumption_pending \
			or (is_instance_valid(rowing_boat) and not _boat_standing):
		return false
	# Reserve room for both the new cargo and any long weapon that cannot
	# go back on a shoulder. Do not move either until the server accepts.
	var slots: int = inventory.get_stored_count()
	var weight: float = inventory.get_total_weight()
	if _held_item_external and not can_store_held_on_back():
		var previous: Item = get_held_item()
		if previous != null:
			weight += previous.weight
			if _separate_pickup(inventory, previous) or not inventory.items.any(func(it): return it.can_stack_with(previous)):
				slots += 1
	var units := item.quantity - int(_is_back_only_item(item))
	if units > 0 and not InventoryScript.is_equipment_item(item):
		weight += units * item.weight
		if _separate_pickup(inventory, item) or not inventory.items.any(func(it): return it.can_stack_with(item)):
			slots += 1
	return slots <= inventory.max_slots and weight <= inventory.max_weight

func _take_pickup_in_hand(item: Item) -> bool:
	if not can_take_pickup_in_hand(item):
		return false
	if _held_item_external:
		_store_held_item()
		if get_held_item() != null:
			return false
	var selected := _store_hand_pickup(inventory, item)
	if selected == null:
		return false
	if _is_back_only_item(selected):
		_hold_external(selected)
		inventory.changed.emit()
	else:
		_select_held_item(inventory.items.find(selected))
	return get_held_item() == selected

static func _separate_pickup(bag: Inventory, item: Item) -> bool:
	# Do not average a picked tool's wear or merge a packed bag into a spare.
	if item.stack_separated or item.item_type in ["clothing", "backpack"]:
		return true
	for other: Item in bag.items:
		if item.can_stack_with(other) and (item.durability != other.durability or item.spoilage != other.spoilage or item.wetness != other.wetness):
			return true
	return false

static func _store_long_item(bag: Inventory, item: Item) -> bool:
	var stored := item.duplicate_stack() as Item
	stored.stack_separated = _separate_pickup(bag, stored)
	return bag.add_item(stored)

static func _store_hand_pickup(bag: Inventory, item: Item) -> Item:
	item.stack_separated = _separate_pickup(bag, item)
	if not _is_back_only_item(item):
		return bag.store_item(item)
	# A long weapon occupies the hand outside the flat inventory.
	if item.quantity > 1:
		var rest: Item = item.duplicate_stack()
		rest.quantity -= 1
		if not bag.add_item(rest):
			return null
	var held: Item = item.duplicate_stack()
	held.quantity = 1
	return held

func _back_data_from_item(item) -> Dictionary:
	if item == null:
		return {}
	var data: Dictionary = item.to_dict()
	data["quantity"] = 1
	return data

func _has_stored_back_item_type(item_type: String) -> bool:
	for entry in _stored_back_items:
		if entry is Dictionary and str(entry.get("type", "")) == item_type:
			return true
	return false

func _store_inventory_rifle_on_back() -> bool:
	return _store_inventory_item_type_on_back("weapon_rifle", "el rifle")

func _store_inventory_fishing_rod_on_back() -> bool:
	return _store_inventory_item_type_on_back("tool_fishing", "la caña")

func _store_inventory_item_type_on_back(item_type: String, label: String) -> bool:
	if inventory == null:
		return false
	var slot := _find_free_back_slot()
	if slot < 0:
		return false
	var item_index := -1
	var item = null
	for index in range(inventory.items.size()):
		var candidate = inventory.items[index]
		if candidate != null and str(candidate.item_type) == item_type:
			item_index = index
			item = candidate
			break
	if item_index < 0 or item == null:
		return false
	_stored_back_items[slot] = _back_data_from_item(item)
	# Remove exactly one physical item. A stack, if present, keeps its
	# remaining units in the inventory.
	if int(item.quantity) > 1:
		item.quantity -= 1
	else:
		inventory.items.remove_at(item_index)
	_build_stored_back_visual(slot)
	inventory.changed.emit()
	notice.emit(GameLang.t("Guardas %s en el hombro %s.", "You store %s on your %s shoulder.") % [label, _back_shoulder_label_display(slot)])
	return true

func can_store_item_on_back(item) -> bool:
	return item != null and inventory != null and _find_free_back_slot() >= 0 and _can_sling(item, inventory)

static func _can_sling(item, bag: Inventory) -> bool:
	var item_type := str(item.item_type)
	if item_type == "weapon_rifle" or item_type == "weapon_bow":
		return true
	# Una caña hecha con cuerda ya lleva su propio cordel y se puede colgar.
	if item_type == "tool_fishing":
		return str(item.item_name) in ["Caña de pescar", "Caña simple"] or bag.has_item_name("Cuerda")
	# El palo afilado o lanza necesita una cuerda disponible para sujetarlo a la espalda.
	if item_type == "tool_spear" or str(item.item_name) in ["Palo afilado", "Lanza", "Lanza de hueso"]:
		return str(item.item_name) == "Lanza de hueso" or bag.has_item_name("Cuerda")
	return false

func get_back_item_data(slot: int) -> Dictionary:
	if slot < 0 or slot >= _stored_back_items.size():
		return {}
	var data = _stored_back_items[slot]
	return data.duplicate(true) if data is Dictionary else {}

func use_back_item(slot: int = -1) -> bool:
	if slot < 0:
		# El atajo usa primero el hombro derecho, que es el ultimo ocupado.
		if _is_back_slot_occupied(BACK_SLOT_RIGHT):
			slot = BACK_SLOT_RIGHT
		elif _is_back_slot_occupied(BACK_SLOT_LEFT):
			slot = BACK_SLOT_LEFT
	if slot < 0 or slot >= _stored_back_items.size():
		return false
	var data = _stored_back_items[slot]
	if not data is Dictionary or str(data.get("name", "")).is_empty():
		return false
	if _defer_boat_equipment(null, slot):
		return not _pending_boat_equipment.is_empty()
	_request_stand_for_items()
	# If the hand already carries back equipment, swap it directly into the
	# shoulder slot being used. It must never be routed through the inventory.
	var held_item = get_held_item()
	var replacement_data: Dictionary = {}
	if held_item != null and _is_back_only_item(held_item):
		replacement_data = _back_data_from_item(held_item)
		var held_inventory_index: int = inventory.items.find(held_item) if inventory != null else -1
		if hands != null:
			hands.clear_hands()
		if third_person_hand_item_root != null:
			for child in third_person_hand_item_root.get_children():
				third_person_hand_item_root.remove_child(child)
				child.free()
		_held_item_reference = null
		_held_item_external = false
		held_index = -1
		if held_inventory_index >= 0 and inventory != null:
			inventory.remove_index(held_inventory_index, 1)
	elif held_item != null:
		_store_held_item()
		if get_held_item() != null:
			return false
	var item_data: Dictionary = data.duplicate(true)
	item_data["quantity"] = 1
	var item = ItemScript.from_dict(item_data)
	if item == null:
		return false
	var stored_visual = _stored_back_visuals[slot]
	if stored_visual != null and is_instance_valid(stored_visual):
		stored_visual.free()
	_stored_back_visuals[slot] = null
	_stored_back_items[slot] = replacement_data if not replacement_data.is_empty() else null
	if not replacement_data.is_empty():
		_build_stored_back_visual(slot)
	_held_selection_revision += 1
	held_index = -1
	_held_item_reference = item
	_held_item_external = true
	_sync_held_item()
	notice.emit(GameLang.t("Usas %s desde el hombro %s.", "You use %s from your %s shoulder.") % [item.item_name, _back_shoulder_label_display(slot)])
	return true

func store_held_on_back(preferred_slot: int = -1) -> bool:
	if not can_store_held_on_back():
		if _back_slot_count() >= 2:
			notice.emit(GameLang.t("No hay un hombro libre para guardar ese objeto.", "No free shoulder to store that item."))
		else:
			notice.emit(GameLang.t("Ese objeto necesita una sujecion valida para la espalda.", "That item needs a valid back strap."))
		return false
	var item = get_held_item()
	if item == null:
		return false
	var slot := preferred_slot if (preferred_slot >= 0 and preferred_slot < _stored_back_items.size() and not _is_back_slot_occupied(preferred_slot)) else _find_free_back_slot()
	if slot < 0:
		notice.emit(GameLang.t("No hay un hombro libre para guardar ese objeto.", "No free shoulder to store that item."))
		return false
	_stored_back_items[slot] = _back_data_from_item(item)
	# A back-mounted item is equipment, not an inventory stack. Remove the
	# exact held unit so a stack of identical tools cannot duplicate or vanish.
	var stored_index: int = inventory.items.find(item)
	if stored_index >= 0:
		inventory.remove_index(stored_index, 1)
	if third_person_hand_item_root != null:
		for child in third_person_hand_item_root.get_children():
			third_person_hand_item_root.remove_child(child)
			child.free()
	_held_item_reference = null
	held_index = -1
	if hands != null:
		hands.clear_hands()
	_build_stored_back_visual(slot)
	_generic_hand_grip = false
	# Refresh all equipment flags after removing the held resource. This also
	# prevents the fishing-rod state from rebuilding another hand prop.
	_sync_held_item()
	notice.emit(GameLang.t("Guardas %s en el hombro %s.", "You store %s on your %s shoulder.") % [item.item_name, _back_shoulder_label_display(slot)])
	return true

func _drop_stored_back_item(slot: int = -1) -> bool:
	if slot < 0:
		# Drop the right shoulder first: it is the last slot filled and keeps
		# the left shoulder stable while the player releases items one by one.
		if _is_back_slot_occupied(BACK_SLOT_RIGHT):
			slot = BACK_SLOT_RIGHT
		elif _is_back_slot_occupied(BACK_SLOT_LEFT):
			slot = BACK_SLOT_LEFT
	if slot < 0 or slot >= _stored_back_items.size():
		return false
	var data = _stored_back_items[slot]
	if not data is Dictionary or str(data.get("name", "")).is_empty():
		return false
	if not _prepare_player_drop({"shoulder": slot}):
		return false
	var item_name := str(data.get("name", ""))
	var item_type := str(data.get("type", ""))
	var drop_pos := global_position + (global_transform.basis * Vector3.FORWARD * 0.8)
	drop_pos.y = global_position.y
	var drop_color := get_current_clothing_color(item_name)
	var durability := float(data.get("durability", 100.0))
	var max_durability := float(data.get("max_durability", 100.0))
	var is_broken := durability <= 0.0
	set_meta("last_dropped_durability", durability)
	set_meta("last_dropped_max_durability", max_durability)
	set_meta("last_dropped_wetness", float(data.get("wetness", 0.0)))
	set_meta("last_dropped_pelt", str(data.get("pelt_species", "")))
	var stored_visual = _stored_back_visuals[slot]
	if stored_visual != null and is_instance_valid(stored_visual):
		stored_visual.free()
	_stored_back_visuals[slot] = null
	_stored_back_items[slot] = null
	var item_weight := float(data.get("weight", 0.0))
	var item_use_value := float(data.get("use_value", 0.0))
	var item_spoilage := float(data.get("spoilage", 0.0))
	item_dropped.emit(item_name, item_type, item_weight, 1, item_use_value, drop_pos, drop_color, is_broken, item_spoilage)
	_sync_held_item()
	notice.emit(GameLang.t("Sueltas %s del hombro %s.", "You drop %s from your %s shoulder.") % [item_name, _back_shoulder_label_display(slot)])
	return true

func _stored_rod_upright_rotation(visual: Node3D) -> Quaternion:
	# Imported parent nodes can tilt the shaft even when its AABB is mostly X.
	# Use the longest mesh's actual transformed axis, not the assembly's AABB.
	var longest := 0.0
	var shaft_axis := Vector3.RIGHT
	var stack: Array = [[visual, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var entry: Array = stack.pop_back()
		var node: Node = entry[0]
		var frame: Transform3D = entry[1]
		if node is MeshInstance3D and node.mesh != null:
			var size: Vector3 = node.get_aabb().size
			for axis_index in range(3):
				var axis := Vector3.ZERO
				axis[axis_index] = size[axis_index]
				var transformed := frame.basis * axis
				if transformed.length() > longest:
					longest = transformed.length()
					shaft_axis = transformed.normalized()
		for child in node.get_children():
			if child is Node3D:
				stack.append([child, frame * child.transform])
	return Quaternion(shaft_axis, Vector3.UP)

func _build_stored_back_visual(slot: int) -> void:
	if slot < 0 or slot >= _stored_back_items.size():
		return
	var old_visual = _stored_back_visuals[slot]
	if old_visual != null and is_instance_valid(old_visual):
		if old_visual.get_parent() != null:
			old_visual.get_parent().remove_child(old_visual)
		old_visual.queue_free()
	_stored_back_visuals[slot] = null
	var data = _stored_back_items[slot]
	if not data is Dictionary or third_person_back_item_root == null:
		return
	var path := ""
	var item_type := str(data.get("type", ""))
	var item_name := str(data.get("name", ""))
	var visual: Node3D = null
	if item_type == "weapon_bow":
		var bpath := REINFORCED_BOW_MODEL if item_name == "Arco reforzado" else WOODEN_BOW_MODEL
		visual = _load_external_node3d(bpath)
	elif item_name in ["Lanza", "Lanza de hueso", "Palo afilado"]:
		visual = MaterialFactory.build_crafted_item(item_name)
	else:
		if item_type == "weapon_rifle":
			path = _rifle_model_path_for(item_name)
		elif item_type == "tool_fishing":
			path = ROD_MODEL_PATH
		else:
			path = REAL_WOOD_STICK_MODEL
		visual = _load_external_node3d(path)
	if visual == null:
		return
	var container := Node3D.new()
	container.name = "StoredItemOnBack_%s" % _back_shoulder_label(slot).capitalize()
	_stored_back_visuals[slot] = container
	visual.position = Vector3.ZERO
	visual.scale = Vector3.ONE
	if item_type == "weapon_rifle":
		var r_basis := Basis.from_euler(Vector3(deg_to_rad(90.0), 0.0, deg_to_rad(-15.0)))
		if str(data.get("name", "")) in [M4_NAME,Shotgun.NAME]:
			r_basis = r_basis * Basis(Vector3.UP, PI)
		visual.basis = r_basis
	elif item_type == "tool_fishing":
		visual.quaternion = _stored_rod_upright_rotation(visual)
	elif item_type == "weapon_bow" or item_name in ["Arco de madera", "Arco reforzado"]:
		visual.rotation_degrees = Vector3(0.0, 90.0, -20.0 if slot == BACK_SLOT_LEFT else 20.0)
	else:
		visual.rotation_degrees = Vector3.ZERO
	container.add_child(visual)
	# Measure after rotation, then scale and center the complete assembly once.
	# Moving individual meshes would separate the reel, handle and shaft.
	var bounds := _hierarchy_local_aabb(container)
	var extent := maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z))
	if extent > 0.00001:
		var target_extent := 1.45 if (item_type == "weapon_rifle" and str(data.get("name", "")) == M4_NAME) else (1.35 if (item_type == "weapon_bow" or item_name in ["Arco de madera", "Arco reforzado"]) else 1.65)
		if item_name==Shotgun.NAME: target_extent=Shotgun.LENGTH/MIXAMO_CHARACTER_SCALE
		var fit_scale := target_extent / extent
		visual.scale = Vector3.ONE * fit_scale
		visual.position = -bounds.get_center() * fit_scale
	_disable_collision_recursive(visual)
	container.position = Vector3(-0.20 if slot == BACK_SLOT_LEFT else 0.20, 0.03, -0.25)
	third_person_back_item_root.add_child(container)

func _build_rifle_on_back() -> void:
	_clear_rifle_on_back()
	if third_person_back_item_root == null or not is_instance_valid(third_person_back_item_root):
		return
	var rifle_slot := _find_free_back_slot()
	if rifle_slot < 0:
		return
	var skeleton := _spine_skeleton if _spine_skeleton != null else _find_skeleton(third_person_model)
	if skeleton == null or not is_instance_valid(skeleton):
		return
	var back_rifle_name := RIFLE_NAME
	if inventory != null:
		for it in inventory.items:
			if it != null and str(it.item_type) == "weapon_rifle":
				back_rifle_name = str(it.item_name)
				break
	var model := _load_external_node3d(_rifle_model_path_for(back_rifle_name))
	if model == null:
		return
	# Rifle on back: container node
	_rifle_on_back = Node3D.new()
	_rifle_on_back.name = "RifleOnBack"
	model.name = "RifleOnBackMesh"
	# Compute AABB to center the model
	var raw_aabb: AABB = _hierarchy_local_aabb(model)
	if raw_aabb.size.y <= 0.0001:
		model.queue_free()
		_rifle_on_back.queue_free()
		_rifle_on_back = null
		return
	# Scale: target ~1.8m length on the back for the sniper, ~1.10m for the M4 carbine
	var model_length: float = max(raw_aabb.size.x, max(raw_aabb.size.y, raw_aabb.size.z))
	var back_scale: float = (1.45 if back_rifle_name == M4_NAME else 1.8) / model_length
	# Rotate: barrel up (+Y), stock down (-Y). The sniper barrel points -Z;
	# the M4's points +Z, so post-multiply a 180° Y flip in model space first.
	var back_rot := Basis.from_euler(Vector3(deg_to_rad(90.0), 0.0, deg_to_rad(-15.0)))
	if back_rifle_name == Shotgun.NAME:
		back_scale = Shotgun.LENGTH / (MIXAMO_CHARACTER_SCALE * model_length)
	if back_rifle_name in [M4_NAME, Shotgun.NAME]:
		back_rot = back_rot * Basis(Vector3.UP, PI)
	model.basis = back_rot.scaled(Vector3.ONE * back_scale)
	model.position = -(model.basis * raw_aabb.get_center())
	model.visible = true
	_rifle_on_back.add_child(model)
	_disable_collision_recursive(model)
	# Automatic rifle display also occupies a free shoulder so it cannot
	# overlap a manually stored item or create a third object on the back.
	_rifle_on_back.position = Vector3(-0.20 if rifle_slot == BACK_SLOT_LEFT else 0.20, 0.05, -0.25)
	_rifle_on_back.rotation_degrees = Vector3(0.0, 0.0, 0.0)
	third_person_back_item_root.add_child(_rifle_on_back)
	# Create Marker3D for strap attachment on the rifle
	var barrel_local := Vector3(-0.10, 0.40, -0.05)
	var stock_local := Vector3(0.12, -0.40, -0.05)
	_strap_barrel_marker = Marker3D.new()
	_strap_barrel_marker.name = "StrapBarrelPoint"
	_strap_barrel_marker.position = barrel_local
	_rifle_on_back.add_child(_strap_barrel_marker)
	_strap_stock_marker = Marker3D.new()
	_strap_stock_marker.name = "StrapStockPoint"
	_strap_stock_marker.position = stock_local
	_rifle_on_back.add_child(_strap_stock_marker)
	_rifle_on_back.force_update_transform()
	RifleStrapScript.attach_swivels(_strap_barrel_marker, _strap_stock_marker, model, back_rifle_name)
	_strap_barrel_marker.force_update_transform()
	_strap_stock_marker.force_update_transform()
	# Create BoneAttachment3D guide points on torso for natural chest curve
	# Guide upper: Spine2 (upper chest / shoulder area)
	var spine2_idx := skeleton.find_bone("mixamorig_Spine2")
	if spine2_idx < 0:
		spine2_idx = skeleton.find_bone("mixamorig_Spine1")
	if spine2_idx >= 0:
		_strap_guide_upper = BoneAttachment3D.new()
		_strap_guide_upper.name = "StrapGuideUpper"
		_strap_guide_upper.bone_name = skeleton.get_bone_name(spine2_idx)
		_strap_guide_upper.bone_idx = spine2_idx
		# Offset: front of chest, slightly right. Mixamo bone -Z = character front.
		_strap_guide_upper.position = Vector3(0.08, 0.05, -0.22)
		skeleton.add_child(_strap_guide_upper)
		# Add a Marker3D child for the actual offset, since BoneAttachment3D may override position
		_strap_upper_offset = Marker3D.new()
		_strap_upper_offset.name = "StrapGuideUpperOffset"
		_strap_upper_offset.position = Vector3(0.12, 0.08, -0.50)
		_strap_guide_upper.add_child(_strap_upper_offset)
	# Guide lower: Spine1 (lower chest / ribcage)
	var spine1_idx := skeleton.find_bone("mixamorig_Spine1")
	if spine1_idx < 0:
		spine1_idx = skeleton.find_bone("mixamorig_Spine")
	if spine1_idx >= 0:
		_strap_guide_lower = BoneAttachment3D.new()
		_strap_guide_lower.name = "StrapGuideLower"
		_strap_guide_lower.bone_name = skeleton.get_bone_name(spine1_idx)
		_strap_guide_lower.bone_idx = spine1_idx
		# Offset: front of chest, slightly left. Mixamo bone -Z = character front.
		_strap_guide_lower.position = Vector3(-0.06, -0.02, -0.20)
		skeleton.add_child(_strap_guide_lower)
		# Add a Marker3D child for the actual offset
		_strap_lower_offset = Marker3D.new()
		_strap_lower_offset.name = "StrapGuideLowerOffset"
		_strap_lower_offset.position = Vector3(-0.10, -0.05, -0.45)
		_strap_guide_lower.add_child(_strap_lower_offset)
	# Create strap mesh (will be populated on first _update_rifle_strap)
	_build_rifle_strap()
	_strap_initialized = false
	_strap_prev_pts = PackedVector3Array()

static var _strap_texture_cache: ImageTexture = null

func _create_strap_texture() -> ImageTexture:
	# Deterministic 256x256 pattern: 65k set_pixel calls per rifle build were
	# ~70 ms on the combat path — cache it like the other shared strap assets.
	if _strap_texture_cache != null:
		return _strap_texture_cache
	var w := 256
	var h := 256
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var base_col := Color(0.28, 0.31, 0.22, 1.0) # Military Olive Drab / Khaki
	var stitch_col := Color(0.12, 0.14, 0.08, 1.0) # Dark tactical thread
	var weave_dark := Color(0.20, 0.23, 0.16, 1.0)
	var weave_light := Color(0.35, 0.38, 0.28, 1.0)
	var steel_col := Color(0.18, 0.20, 0.22, 1.0) # Gunmetal buckle clip ends
	for y in range(h):
		for x in range(w):
			var col := base_col
			if y < 16 or y > (h - 17):
				col = steel_col
				if x < 10 or x > (w - 11):
					col = steel_col.darkened(0.3)
				elif (y >= 6 and y <= 10) or (y >= (h - 11) and y <= (h - 7)):
					col = steel_col.lightened(0.25)
			else:
				if (x + y) % 8 < 4:
					col = col.lerp(weave_dark, 0.25)
				else:
					col = col.lerp(weave_light, 0.15)
				if (x - y + h) % 6 < 3:
					col = col.lerp(weave_dark, 0.10)
				var edge_dist := minf(x, w - 1 - x)
				if edge_dist < 4:
					col = stitch_col
				elif edge_dist >= 8 and edge_dist <= 12:
					if y % 6 < 3:
						col = stitch_col
				elif edge_dist < 8:
					col = col.lerp(weave_dark, 0.4)
				var n := sin(x * 12.9898 + y * 78.233) * 43758.5453
				n = n - floor(n)
				n = (n - 0.5) * 0.04
				col.r = clampf(col.r + n, 0.0, 1.0)
				col.g = clampf(col.g + n, 0.0, 1.0)
				col.b = clampf(col.b + n, 0.0, 1.0)
			img.set_pixel(x, y, col)
	var tex := ImageTexture.create_from_image(img)
	_strap_texture_cache = tex
	return tex

func _get_chest_target_from_mesh() -> Dictionary:
	# Find a chest/torso mesh and return its AABB center in world space.
	# This gives the actual rendered chest position, avoiding broken Skeleton3D pose data.
	if third_person_model == null or not is_instance_valid(third_person_model):
		return {"chest": Vector3.INF, "front_offset": 0.0}
	var torso_names := ["Tops", "Desnudo_torso", "Body", "Torso"]
	var torso_mi: MeshInstance3D = null
	for mesh_name in torso_names:
		torso_mi = _find_mesh_in_third_person(mesh_name)
		if torso_mi != null and is_instance_valid(torso_mi) and torso_mi.mesh != null:
			break
	if torso_mi == null or not is_instance_valid(torso_mi) or torso_mi.mesh == null:
		return {"chest": Vector3.INF, "front_offset": 0.0}
	var aabb: AABB = torso_mi.get_aabb()
	var center: Vector3 = aabb.get_center()
	# Tops is a skinned child of Skeleton3D; its to_global does not apply the 0.72 model scale.
	# Convert the AABB center (in Tops local) to the character model's local, then to world.
	var local_point: Vector3 = torso_mi.position + torso_mi.basis * center
	var chest_world := third_person_model.global_transform * local_point
	# Distance from the AABB center to the front surface (character faces forward_dir)
	var front_local: Vector3 = aabb.position + Vector3(aabb.size.x * 0.5, aabb.size.y * 0.5, aabb.size.z)
	var local_point_front: Vector3 = torso_mi.position + torso_mi.basis * front_local
	var front_world := third_person_model.global_transform * local_point_front
	var forward_dir := (third_person_model.global_basis * Vector3.BACK).normalized()
	var front_offset: float = (front_world - chest_world).dot(forward_dir)
	front_offset = maxf(front_offset, 0.01)
	return {"chest": chest_world, "front_offset": front_offset, "front_world": front_world, "torso_mi": torso_mi}

func _get_bone_global_rest_transform(skel: Skeleton3D, bone_idx: int) -> Transform3D:
	# Accumulate rest transforms from root to bone: root * parent1 * ... * bone
	var chain: Array[int] = []
	var current := bone_idx
	while current >= 0:
		chain.append(current)
		current = skel.get_bone_parent(current)
	chain.reverse()
	var rest := Transform3D.IDENTITY
	for b in chain:
		rest = rest * skel.get_bone_rest(b)
	return rest

func _create_strap_skin() -> Skin:
	# Build a Skin resource from the SlingSkeleton rest pose (inverse bind matrices)
	var skin := Skin.new()
	if _strap_skeleton == null or not is_instance_valid(_strap_skeleton):
		return skin
	var bc := _strap_skeleton.get_bone_count()
	skin.set_bind_count(bc)
	for i in range(bc):
		skin.set_bind_bone(i, i)
		skin.set_bind_name(i, _strap_skeleton.get_bone_name(i))
		var global_rest := _get_bone_global_rest_transform(_strap_skeleton, i)
		skin.set_bind_pose(i, global_rest.affine_inverse())
	return skin

func _build_rifle_strap() -> void:
	if third_person_model == null or not is_instance_valid(third_person_model):
		return
	var _spt := Time.get_ticks_usec()
	# Prevent double instantiation
	if _rifle_on_back_strap != null and is_instance_valid(_rifle_on_back_strap):
		return
	var sling_root: Node3D = null
	while not _sling_root_pool.is_empty():
		var cand: Node3D = _sling_root_pool.pop_back()
		if is_instance_valid(cand):
			sling_root = cand
			break
	if sling_root != null:
		if sling_root.get_parent() != null:
			sling_root.get_parent().remove_child(sling_root)
	else:
		# RifleStrap owns the visible fitted band. The old skinned asset stayed
		# hidden, but instantiating its skeleton still stalled every new mount.
		# Keep the lightweight lifecycle handle used by parking/back carry.
		sling_root = Node3D.new()
		sling_root.name = "RifleSlingRoot"
	sling_root.visible = false # The fitted procedural band owns the visible sling.
	third_person_model.add_child(sling_root)
	# Initial identity transforms (tambien al reutilizar: el padre puede variar)
	sling_root.position = Vector3.ZERO
	sling_root.rotation = Vector3.ZERO
	sling_root.scale = Vector3.ONE
	_rifle_on_back_strap = sling_root
	if CombatProf.enabled: CombatProf.mark("strap.scene", _spt)
	_strap_skeleton = null
	_strap_mesh_cached = false

func _setup_strap_reference_visuals(strap_root: Node3D, strap_mi: MeshInstance3D) -> void:
	if strap_root == null or not is_instance_valid(strap_root) or strap_mi == null or not is_instance_valid(strap_mi):
		return
	var aabb: AABB = strap_mi.get_aabb()
	var ref_pts: Array[Vector3] = [
		Vector3.ZERO,                                              # red: RifleSlingRoot origin
		strap_mi.position,                                         # green: SlingMesh origin
		aabb.get_center(),                                         # blue: AABB center
		aabb.position + Vector3(aabb.size.x * 0.5, aabb.size.y * 0.5, aabb.size.z)  # white: AABB front face
	]
	var ref_colors: Array[Color] = [
		Color(1, 0, 0, 1),  # rojo
		Color(0, 1, 0, 1),  # verde
		Color(0, 0, 1, 1),  # azul
		Color(1, 1, 1, 1)   # blanco
	]
	for i in range(ref_pts.size()):
		var sname := "StrapRef%d" % i
		var sphere := strap_root.get_node_or_null(sname) as MeshInstance3D
		if sphere == null:
			sphere = MeshInstance3D.new()
			sphere.name = sname
			var smesh := SphereMesh.new()
			smesh.radius = 0.015
			smesh.height = 0.030
			sphere.mesh = smesh
			var mat := StandardMaterial3D.new()
			mat.albedo_color = ref_colors[i]
			mat.emission_enabled = true
			mat.emission = ref_colors[i]
			mat.emission_energy_multiplier = 3.0
			mat.no_depth_test = true
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			sphere.material_override = mat
			sphere.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			strap_root.add_child(sphere)
			_strap_reference_spheres.append(sphere)
		sphere.position = ref_pts[i]
		sphere.visible = false
	var boxname := "StrapAABBBox"
	var box_mi := strap_root.get_node_or_null(boxname) as MeshInstance3D
	if box_mi == null:
		box_mi = MeshInstance3D.new()
		box_mi.name = boxname
		var bmesh := BoxMesh.new()
		bmesh.size = aabb.size
		box_mi.mesh = bmesh
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(1, 0, 0, 0.15)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.no_depth_test = true
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		box_mi.material_override = mat
		box_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		strap_root.add_child(box_mi)
		_strap_aabb_box = box_mi
	box_mi.position = aabb.get_center()
	box_mi.visible = false

var _strap_orig_verts: PackedVector3Array = PackedVector3Array()
var _strap_orig_bones: PackedInt32Array = PackedInt32Array()
var _strap_orig_weights: PackedFloat32Array = PackedFloat32Array()
var _strap_orig_normals: PackedVector3Array = PackedVector3Array()
var _strap_orig_tangents: PackedFloat32Array = PackedFloat32Array()
var _strap_orig_indices: PackedInt32Array = PackedInt32Array()
var _strap_orig_uvs: PackedVector2Array = PackedVector2Array()
var _strap_bind_poses: Array[Transform3D] = []
var _strap_mesh_cached: bool = false

func _apply_cpu_skinning() -> void:
	if not _strap_mesh_cached:
		return
	if _strap_skeleton == null or not is_instance_valid(_strap_skeleton):
		return
	if _rifle_on_back_strap == null or not is_instance_valid(_rifle_on_back_strap):
		return
	var strap_mi: MeshInstance3D = null
	for child in _rifle_on_back_strap.get_children():
		if child is MeshInstance3D:
			strap_mi = child as MeshInstance3D
			break
	if strap_mi == null:
		return
	var bc := _strap_skeleton.get_bone_count()
	# Compute skinning matrices: current_global * bind_inverse
	var skin_mats: Array[Transform3D] = []
	skin_mats.resize(bc)
	for b in range(bc):
		var current_global := _strap_skeleton.get_bone_global_pose(b)
		skin_mats[b] = current_global * _strap_bind_poses[b].affine_inverse()
	# Deform vertices
	var n_verts := _strap_orig_verts.size()
	var deformed := PackedVector3Array()
	deformed.resize(n_verts)
	var deformed_normals := PackedVector3Array()
	deformed_normals.resize(n_verts)
	for v in range(n_verts):
		var orig_v := _strap_orig_verts[v]
		var orig_n := _strap_orig_normals[v]
		var def_v := Vector3.ZERO
		var def_n := Vector3.ZERO
		var bi0 := _strap_orig_bones[v * 4]
		var bi1 := _strap_orig_bones[v * 4 + 1]
		var bi2 := _strap_orig_bones[v * 4 + 2]
		var bi3 := _strap_orig_bones[v * 4 + 3]
		var w0 := _strap_orig_weights[v * 4]
		var w1 := _strap_orig_weights[v * 4 + 1]
		var w2 := _strap_orig_weights[v * 4 + 2]
		var w3 := _strap_orig_weights[v * 4 + 3]
		if w0 > 0.0:
			def_v += w0 * (skin_mats[bi0] * orig_v)
			def_n += w0 * (skin_mats[bi0].basis * orig_n)
		if w1 > 0.0:
			def_v += w1 * (skin_mats[bi1] * orig_v)
			def_n += w1 * (skin_mats[bi1].basis * orig_n)
		if w2 > 0.0:
			def_v += w2 * (skin_mats[bi2] * orig_v)
			def_n += w2 * (skin_mats[bi2].basis * orig_n)
		if w3 > 0.0:
			def_v += w3 * (skin_mats[bi3] * orig_v)
			def_n += w3 * (skin_mats[bi3].basis * orig_n)
		deformed[v] = def_v
		deformed_normals[v] = def_n.normalized()
	# Build new mesh
	var new_mesh := ArrayMesh.new()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = deformed
	arr[Mesh.ARRAY_NORMAL] = deformed_normals
	arr[Mesh.ARRAY_TANGENT] = _strap_orig_tangents
	arr[Mesh.ARRAY_TEX_UV] = _strap_orig_uvs
	arr[Mesh.ARRAY_INDEX] = _strap_orig_indices
	new_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	strap_mi.mesh = new_mesh

var _strap_debug_spheres: Array[MeshInstance3D] = []
var _strap_reference_spheres: Array[MeshInstance3D] = []
var _strap_aabb_box: MeshInstance3D = null
var _strap_test_positions: Array[Vector3] = []
var _strap_diagnostic_mode: bool = false

func _update_strap_debug_spheres(pts: Array[Vector3], radius: float = 0.015, custom_colors = []) -> void:
	var default_colors: Array[Color] = [
		Color(1, 0, 0, 1),    # P0: rojo
		Color(0, 1, 0, 1),    # P1: verde
		Color(0, 0.5, 1, 1),  # P2: azul claro
		Color(1, 1, 0, 1),    # P3: amarillo
		Color(1, 0.5, 0, 1),  # P4: naranja
		Color(0.5, 0, 1, 1),  # P5: morado
		Color(0, 1, 1, 1),    # P6: cian
		Color(1, 0, 1, 1),    # P7: magenta
		Color(0.5, 1, 0.5, 1),# P8: verde claro
		Color(1, 0.5, 0.5, 1),# P9: rosa
		Color(1, 1, 1, 1),    # P10: blanco
		Color(0.7, 0.7, 1, 1),# P11: azul claro claro
	]
	var colors: Array = default_colors if custom_colors.is_empty() else custom_colors
	var strap_root: Node3D = _rifle_on_back_strap
	# Crear esferas si no existen
	while _strap_debug_spheres.size() < pts.size():
		var idx: int = _strap_debug_spheres.size()
		var sphere := MeshInstance3D.new()
		sphere.name = "StrapDebugP%d" % idx
		var smesh := SphereMesh.new()
		smesh.radius = radius
		smesh.height = radius * 2.0
		sphere.mesh = smesh
		var mat := StandardMaterial3D.new()
		var col: Color = colors[idx % colors.size()]
		mat.albedo_color = col
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = 2.0
		mat.no_depth_test = true
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sphere.material_override = mat
		strap_root.add_child(sphere)
		_strap_debug_spheres.append(sphere)
	# Actualizar posiciones
	for i in range(pts.size()):
		if i < _strap_debug_spheres.size() and is_instance_valid(_strap_debug_spheres[i]):
			_strap_debug_spheres[i].position = pts[i]

func _update_rifle_strap(delta: float) -> void:
	if _rifle_strap_system == null:
		_rifle_strap_system = RifleStrapScript.new()
		_rifle_strap_system.player = self
	if _rifle_strap_system != null:
		_rifle_strap_system._update_rifle_strap(delta)

func _clear_rifle_on_back() -> void:
	if _rifle_on_back != null and is_instance_valid(_rifle_on_back):
		_rifle_on_back.queue_free()
	_rifle_on_back = null
	if _rifle_on_back_strap != null and is_instance_valid(_rifle_on_back_strap):
		var p = _rifle_on_back_strap.get_parent()
		if p != null:
			p.remove_child(_rifle_on_back_strap)
		# ~40-50 ms instanciarla: vuelve a la bolsa para el proximo build.
		if _sling_root_pool.size() < SLING_POOL_MAX:
			_sling_root_pool.append(_rifle_on_back_strap)
		else:
			_rifle_on_back_strap.free()
	_rifle_on_back_strap = null
	_strap_skeleton = null
	if _strap_guide_upper != null and is_instance_valid(_strap_guide_upper):
		_strap_guide_upper.free()
	_strap_guide_upper = null
	if _strap_guide_lower != null and is_instance_valid(_strap_guide_lower):
		_strap_guide_lower.free()
	_strap_guide_lower = null
	_strap_upper_offset = null
	_strap_lower_offset = null
	_strap_barrel_marker = null
	_strap_stock_marker = null
	_strap_initialized = false
	for s in _strap_debug_spheres:
		if s != null and is_instance_valid(s):
			s.queue_free()
	_strap_debug_spheres.clear()
	_strap_prev_pts = PackedVector3Array()
	if third_person_model != null and is_instance_valid(third_person_model):
		for child in third_person_model.get_children():
			if child is Node3D and (child.name == "RifleSlingRoot" or child.name.begins_with("RifleSling") or child.name == "ProceduralStrapMesh"):
				# La escena rigged del sling cuesta ~40-50 ms instanciarla: no
				# la destruimos, vuelve a la bolsa para el proximo build.
				if child.name == "RifleSlingRoot" and _sling_root_pool.size() < SLING_POOL_MAX:
					third_person_model.remove_child(child)
					_sling_root_pool.append(child)
				else:
					child.free()

func _set_rifle_grip_profile(item_name: String) -> void:
	_grip_rig.clear()
	Shotgun.fit_wrists(self, item_name == Shotgun.NAME)
	var is_m4 := item_name == M4_NAME
	_rg_right_fingers = RIFLE_AIM_RIGHT_FINGERS
	_rg_right_palm = RIFLE_AIM_RIGHT_PALM
	_rg_left_fingers = RIFLE_AIM_LEFT_FINGERS if is_m4 else SNIPER_AIM_LEFT_FINGERS
	_rg_left_palm = RIFLE_AIM_LEFT_PALM
	_rg_left_curl = 1.0
	if item_name == Shotgun.NAME:
		Shotgun.grips(self)
	elif is_m4:
		# Medidas del M4 en el espacio del modelo volteado 180° (bocacha -Z,
		# culata +Z): guardamanos Front_Barrel en z≈-0.024, empuñadura Grip
		# en z≈0.052, linea del punto de mira real (Iron_Sight) en y≈0.0621.
		_rg_eye = Vector3(0.0, 0.0621, 0.025)
		_rg_right_knuckle = Vector3(0.0038, 0.0285, 0.0415)
		_rg_left_knuckle = Vector3(0.0068, 0.0365, -0.022)
		_rg_left_thumb = Vector3(-0.0065, 0.045, -0.018)
		_rg_right_grip = Vector3(0.005, 0.020, 0.048)
		_rg_left_grip = Vector3(-0.007, 0.048, -0.024)
	else:
		_rg_eye = RIFLE_AIM_EYE
		_rg_right_knuckle = RIFLE_AIM_RIGHT_KNUCKLE
		_rg_left_knuckle = RIFLE_AIM_LEFT_KNUCKLE
		_rg_left_thumb = Vector3(-0.55, 0.65, -1.7)
		_rg_right_grip = Vector3(0.5000, -0.5000, 1.2000)
		_rg_left_grip = Vector3(-1.5, -0.5, -3.8)

func _build_third_person_rifle(item_name := "") -> void:
	if third_person_hand_item_root == null or not is_instance_valid(third_person_hand_item_root):
		return
	if item_name.is_empty():
		item_name = _held_rifle_name()
	var _bpt := Time.get_ticks_usec()
	if _parked_rifle_item == item_name and _reattach_parked_rifle():
		if CombatProf.enabled: CombatProf.mark("rifle_build.park_reattach", _bpt)
		return
	_clear_rifle_attachment()
	if CombatProf.enabled: CombatProf.mark("rifle_build.clear", _bpt)
	var is_m4 := item_name == M4_NAME
	_mounted_rifle_item = item_name
	_mounted_rifle_is_m4 = is_m4
	_set_rifle_grip_profile(item_name)
	var model := _load_external_node3d(_rifle_model_path_for(item_name))
	if CombatProf.enabled: CombatProf.mark("rifle_build.model_load", _bpt)
	if model == null:
		return
	var skeleton := _spine_skeleton if _spine_skeleton != null else _find_skeleton(third_person_model)
	if skeleton == null or not is_instance_valid(skeleton):
		model.queue_free()
		return
	var resolved_bone := _resolve_bone_name_safe(right_hand_bone_name, skeleton)
	if resolved_bone.is_empty():
		model.queue_free()
		return
	# 1. BoneAttachment3D on right hand bone — rifle follows right hand animation
	_rifle_bone_attachment = BoneAttachment3D.new()
	_rifle_bone_attachment.name = "BoneAttachment3D_RightHand"
	_rifle_bone_attachment.bone_name = resolved_bone
	skeleton.add_child(_rifle_bone_attachment)
	# 2. WeaponOffset — child of BoneAttachment3D; follows RightHand animation
	_rifle_weapon_offset = Node3D.new()
	_rifle_weapon_offset.name = "WeaponOffset"
	_rifle_bone_attachment.add_child(_rifle_weapon_offset)
	# 3. RifleRoot — holds model and reference markers
	# CORRECCIÓN FASE 1: hereda de WeaponOffset, no es top_level
	_rifle_root = Node3D.new()
	_rifle_root.name = "RifleRoot"
	_rifle_root.top_level = false
	_rifle_weapon_offset.add_child(_rifle_root)
	_rifle_root.transform = Transform3D.IDENTITY
	# Rifle model
	model.name = "RifleMesh"
	model.position = Vector3.ZERO
	# El M4 lleva el canon al +Z; se voltea para coincidir con la convencion
	# -Z que asumen todos los marcadores (culata = max Z, boca = min Z).
	model.rotation_degrees = Vector3(0.0, 180.0, 0.0) if is_m4 or item_name==Shotgun.NAME else Vector3.ZERO
	var skel_scale := skeleton.global_transform.basis.get_scale().x
	var effective_scale := _rifle_weapon_scale() * skel_scale
	# Model at scale 1.0; all scale goes on WeaponOffset (like previous working version)
	model.scale = Vector3.ONE
	model.visible = true
	_rifle_root.add_child(model)
	_rifle_model = model
	_disable_collision_recursive(model)
	# Make all meshes visible and compute AABB in RifleRoot local space
	# Traverse hierarchy accumulating transforms relative to RifleRoot
	var stock_z: float = 0.0
	var muzzle_z: float = 0.0
	var stock_x: float = 0.0
	var stock_y: float = 0.0
	var muzzle_x: float = 0.0
	var muzzle_y: float = 0.0
	var combined_aabb := AABB()
	var has_aabb := false
	var mesh_count := 0
	var aabb_state := {"aabb": AABB(), "has_aabb": false, "mesh_count": 0}
	# model.transform entra en el AABB: el M4 va volteado 180° y sus
	# marcadores de culata/boca deben salir ya en el espacio volteado.
	_traverse_mesh_aabb(model, model.transform, aabb_state)
	has_aabb = aabb_state["has_aabb"]
	combined_aabb = aabb_state["aabb"]
	mesh_count = aabb_state["mesh_count"]
	if has_aabb:
		stock_z = combined_aabb.end.z
		muzzle_z = combined_aabb.position.z
		stock_x = combined_aabb.get_center().x
		stock_y = combined_aabb.get_center().y
		muzzle_x = combined_aabb.get_center().x
		muzzle_y = combined_aabb.get_center().y
	if item_name==Shotgun.NAME:
		stock_x = Shotgun.STOCK.x
		stock_y = Shotgun.STOCK.y
		stock_z = Shotgun.STOCK.z
		muzzle_x=0
		muzzle_y=.047
		muzzle_z=-.69
	if CombatProf.enabled: CombatProf.mark("rifle_build.aabb", _bpt)
	# 4. Reference markers inside RifleRoot (positions in model-local space, scaled by weapon_scale)
	# RightGrip: centro de la empuñadura/palma, sobre el gatillo, ligeramente a la derecha del eje del rifle
	_rifle_right_grip = Marker3D.new()
	_rifle_right_grip.name = "RightGrip"
	_rifle_right_grip.position = _rg_right_grip
	_rifle_right_grip.rotation_degrees = Vector3(0.0, 0.0, 0.0)
	_rifle_root.add_child(_rifle_right_grip)
	# LeftHandGripTarget: guardamanos, delante del grip, lado izquierdo del rifle
	_rifle_left_hand_grip = Marker3D.new()
	_rifle_left_hand_grip.name = "LeftHandGripTarget"
	_rifle_left_hand_grip.position = _rg_left_grip
	_rifle_root.add_child(_rifle_left_hand_grip)
	# Left elbow pole: hijo del personaje, no del rifle
	_rifle_left_elbow_pole = Marker3D.new()
	_rifle_left_elbow_pole.name = "LeftElbowPole"
	self.add_child(_rifle_left_elbow_pole)
	_setup_rifle_left_arm_ik(skeleton, _rifle_left_hand_grip)
	if CombatProf.enabled: CombatProf.mark("rifle_build.ik_markers", _bpt)
	# StockReference: extremo trasero fisico de la culata (max Z del AABB — model barrel points -Z)
	_rifle_stock_ref = Marker3D.new()
	_rifle_stock_ref.name = "StockReference"
	_rifle_stock_ref.position = Vector3(stock_x, stock_y, stock_z)
	_rifle_root.add_child(_rifle_stock_ref)
	# Muzzle: extremo delantero fisico del cañon (min Z del AABB — model barrel points -Z)
	_rifle_muzzle = Marker3D.new()
	_rifle_muzzle.name = "MuzzleRef"
	_rifle_muzzle.position = Vector3(muzzle_x, muzzle_y, muzzle_z)
	_rifle_root.add_child(_rifle_muzzle)

	# Strap attachment markers on held rifle
	_strap_barrel_marker = Marker3D.new()
	_strap_barrel_marker.name = "StrapBarrelPoint"
	_strap_barrel_marker.position = Vector3(muzzle_x * 0.75 + stock_x * 0.25, muzzle_y + 0.05, muzzle_z * 0.75 + stock_z * 0.25)
	_rifle_root.add_child(_strap_barrel_marker)

	_strap_stock_marker = Marker3D.new()
	_strap_stock_marker.name = "StrapStockPoint"
	_strap_stock_marker.position = Vector3(stock_x, stock_y + 0.05, stock_z * 0.90 + muzzle_z * 0.10)
	_rifle_root.add_child(_strap_stock_marker)
	RifleStrapScript.attach_swivels(_strap_barrel_marker, _strap_stock_marker, model, item_name)
	if CombatProf.enabled: CombatProf.mark("rifle_build.swivels", _bpt)

	_build_rifle_strap()
	if CombatProf.enabled: CombatProf.mark("rifle_build.strap", _bpt)

	# Two-point alignment targets. No IK targets, poles, or arm solvers are created.
	_rifle_stock_target = Marker3D.new()
	_rifle_stock_target.name = "StockTarget"
	_rifle_stock_target.top_level = true
	skeleton.add_child(_rifle_stock_target)
	_rifle_muzzle_target = Marker3D.new()
	_rifle_muzzle_target.name = "MuzzleTarget"
	_rifle_muzzle_target.top_level = true
	skeleton.add_child(_rifle_muzzle_target)
	# Auto-solver targets: ShoulderTarget and AimTarget
	_rifle_shoulder_target = Marker3D.new()
	_rifle_shoulder_target.name = "ShoulderTarget"
	_rifle_shoulder_target.top_level = true
	skeleton.add_child(_rifle_shoulder_target)
	_rifle_aim_target = Marker3D.new()
	_rifle_aim_target.name = "AimTarget"
	_rifle_aim_target.top_level = true
	skeleton.add_child(_rifle_aim_target)
	# WeaponOffset remains only as the attachment frame; RifleRoot is aligned below.
	# This way rifle rotates with character but ignores bone animation rotation
	_align_rifle_attachment(skeleton, is_m4)
	_mounted_rifle_item = item_name
	if CombatProf.enabled: CombatProf.mark("rifle_build.targets", _bpt)

#endregion


#region RIFLE: IK Y POSICIONAMIENTO (PlayerRifle)
func _update_rifle_visuals(delta: float) -> void:
	_rifle_strap_update_accum += delta
	# The M4 and its sling must use the same final pose as the rendered skin.
	# _process only advances the sling clock; the modifier consumes it.
	if _rifle_pose_uses_modifier() and not _processing_held_grip:
		return
	if is_instance_valid(_rifle_weapon_offset) and is_instance_valid(_rifle_bone_attachment):
		var skel := _spine_skeleton if is_instance_valid(_spine_skeleton) else _find_skeleton(third_person_model)
		if skel != null:
			_update_rifle_ik(skel, delta)
	if _ground_gesture != null and _ground_gesture.item.item_type == "weapon_rifle":
		# The gun is still being lifted; its sling is not on the shoulder yet.
		if is_instance_valid(_rifle_on_back_strap):
			_rifle_on_back_strap.visible = false
		_rifle_strap_update_accum = 0.0
		return
	# Keep the procedural sling at 30 Hz for either carry mode.
	if is_instance_valid(_rifle_on_back_strap):
		if _rifle_strap_system == null or _rifle_strap_update_accum >= (1.0 / 30.0):
			var strap_delta := _rifle_strap_update_accum
			_rifle_strap_update_accum = 0.0
			_update_rifle_strap(strap_delta)
	else:
		_rifle_strap_update_accum = 0.0

func _update_rifle_ik(skel: Skeleton3D, delta: float) -> void:
	if _in_rifle_ik:
		return
	if _ground_gesture != null:
		# A pickup uses the animated right hand only. Keep the existing measured
		# pistol-grip contact without pulling either arm back into a firing pose.
		if is_instance_valid(_rifle_weapon_offset) and is_instance_valid(_rifle_root):
			var right := _find_bone_cached("rh_idx", _resolve_bone_name_cached("rh", right_hand_bone_name, skel), skel)
			if right >= 0:
				_in_rifle_ik = true
				var scale_value := _rifle_weapon_scale() * skel.global_basis.get_scale().x
				var carry := (global_basis.orthonormalized() * Basis(Vector3.RIGHT, deg_to_rad(-6.0))).scaled(Vector3.ONE * scale_value)
				_rifle_weapon_offset.set_as_top_level(true)
				_rifle_root.transform = Transform3D.IDENTITY
				_rifle_weapon_offset.global_basis = carry
				_seat_m4_idle_grip(skel, right, _rifle_weapon_offset)
				_in_rifle_ik = false
		return
	# Rifle placed by the animation hands and right shoulder; IK disabled.
	if _rifle_root == null or not is_instance_valid(_rifle_root):
		return
	if _rifle_bone_attachment == null or not is_instance_valid(_rifle_bone_attachment):
		return
	if _rifle_weapon_offset == null or not is_instance_valid(_rifle_weapon_offset):
		return
	if _rifle_right_grip == null or not is_instance_valid(_rifle_right_grip):
		return
	if _rifle_left_hand_grip == null or not is_instance_valid(_rifle_left_hand_grip):
		return
	if _rifle_stock_ref == null or not is_instance_valid(_rifle_stock_ref):
		return

	var rh_bone_name := _resolve_bone_name_cached("rh", right_hand_bone_name, skel)
	var lh_bone_name := _resolve_bone_name_cached("lh", "mixamorig:LeftHand", skel)
	var shoulder_bone_name := _resolve_bone_name_cached("sh", "mixamorig:RightShoulder", skel)
	if shoulder_bone_name.is_empty():
		shoulder_bone_name = _resolve_bone_name_cached("sh_alt", "mixamorig:RightArm", skel)
	if rh_bone_name.is_empty() or lh_bone_name.is_empty() or shoulder_bone_name.is_empty():
		return
	var rh_idx := _find_bone_cached("rh_idx", rh_bone_name, skel)
	var lh_idx := _find_bone_cached("lh_idx", lh_bone_name, skel)
	var sh_idx := _find_bone_cached("sh_idx", shoulder_bone_name, skel)
	if rh_idx < 0 or lh_idx < 0 or sh_idx < 0:
		return
	_in_rifle_ik = true
	if _mounted_rifle_is_m4:
		_apply_aim_pitch_pose(skel)
	if not _m4_saved_left_arm_poses.is_empty():
		for entry in _m4_saved_left_arm_poses:
			skel.set_bone_pose(entry[0], entry[1])
		_m4_saved_left_arm_poses.clear()

	var active_clip := third_person_animation_player.current_animation if third_person_animation_player != null else ""
	if _is_rifle_reload_clip(active_clip):
		_register_rifle_ik(skel, lh_idx)
		_rifle_aim_pose_active = false
		if is_instance_valid(_rifle_left_arm_ik):
			_rifle_left_arm_ik.active = false
		if _rifle_action_grip.apply(self, skel):
			_in_rifle_ik = false
			return
	else:
		_rifle_action_grip.clear()
	var skel_scale_wo := skel.global_transform.basis.get_scale().x
	var s := _rifle_weapon_scale() * skel_scale_wo
	var rh_pos := (skel.global_transform * skel.get_bone_global_pose(rh_idx)).origin
	var lh_pos := (skel.global_transform * skel.get_bone_global_pose(lh_idx)).origin
	var shoulder_pos := (skel.global_transform * skel.get_bone_global_pose(sh_idx)).origin

	# Raw shoulder aim: right shoulder muscle pad
	var char_basis := global_basis.orthonormalized()
	var raw_shoulder := shoulder_pos + char_basis.x * 0.06 + char_basis.z * 0.02 - char_basis.y * 0.08

	# Standing/crouched aim: the rifle is placed directly on the body — scope
	# line through the eye, butt into the right-shoulder pocket, barrel along
	# the aim direction — and both arms are IK'd onto it. WeaponOffset goes
	# top-level so the IK'd hands cannot drag it back out of place.
	var want_direct_aim := _is_aiming or _is_firing or _m4_camera_ready()
	if not want_direct_aim and (_rifle_aim_pose_active or _rifle_weapon_offset.top_level):
		_restore_grip_origins()
	_rifle_aim_pose_active = false
	if want_direct_aim and _try_place_rifle_aiming(skel, s):
		_rifle_aim_pose_active = true
		_register_rifle_ik(skel, lh_idx)
		_m4_saved_left_arm_poses.clear()
		for b in [_ik_upper_arm_idx, _ik_forearm_idx, _ik_lh_idx, _ik_right_upper_arm_idx, _ik_right_forearm_idx, _ik_rh_idx]:
			if b >= 0:
				var rest_b := skel.get_bone_rest(b)
				skel.set_bone_pose_position(b, rest_b.origin)
				skel.set_bone_pose_scale(b, rest_b.basis.get_scale())
				_m4_saved_left_arm_poses.append([b, skel.get_bone_pose(b)])
		_solve_aim_arms()
		_in_rifle_ik = false
		return
	# This is a world-space solve. A later BoneAttachment update must not
	# apply the hand rotation a second time after the rifle was aligned.
	if not _rifle_weapon_offset.top_level:
		_rifle_weapon_offset.set_as_top_level(true)

	if not _is_aiming and not _is_firing:
		# Both rifles use their own measured knuckles/handguard. The old
		# sniper path displaced the whole gun 40 cm from the animated wrist.
		_register_rifle_ik(skel, lh_idx)
		_seat_m4_rest_pose(skel, char_basis, rh_idx, lh_idx, sh_idx, s, _rifle_weapon_offset, _rifle_root)
		_solve_m4_rest_arms(skel, _rifle_weapon_offset.global_transform, true)
		if _seat_m4_idle_grip(skel, rh_idx, _rifle_weapon_offset):
			_solve_m4_rest_arms(skel, _rifle_weapon_offset.global_transform, false)
		_rifle_root.force_update_transform()
		_rifle_left_hand_grip.force_update_transform()
		if _rifle_left_arm_ik != null and is_instance_valid(_rifle_left_arm_ik):
			_rifle_left_arm_ik.active = false
			_rifle_left_arm_ik.influence = 0.0
		_in_rifle_ik = false
		return

	var rg_local := _rifle_right_grip.position
	var lg_local := _rifle_left_hand_grip.position
	var stock_local := _rifle_stock_ref.position

	if _mounted_rifle_is_m4:
		var char_fwd := -char_basis.z
		lh_pos -= char_fwd * 0.10 + char_basis.y * 0.05
		raw_shoulder += char_fwd * 0.25 - char_basis.x * 0.05 + char_basis.y * 0.08

	var v_world_dir := (lh_pos - rh_pos).normalized()
	var v_local_dir := Vector3(0.0, 0.0, -1.0) if _mounted_rifle_is_m4 else (lg_local - rg_local).normalized()
	if v_world_dir.length_squared() < 0.0001 or v_local_dir.length_squared() < 0.0001:
		_in_rifle_ik = false
		return

	# Move the left hand marker along the handguard so its world distance matches the animated left hand
	var target_len := (lh_pos - rh_pos).length() / s
	if not _mounted_rifle_is_m4:
		_rifle_left_hand_grip.position = rg_local + v_local_dir * target_len
	lg_local = _rifle_left_hand_grip.position

	# Rotation that aligns the handguard line with the animated hand direction
	var axis := v_local_dir.cross(v_world_dir)
	var angle := v_local_dir.angle_to(v_world_dir)
	if axis.length_squared() < 0.0001:
		axis = Vector3(1.0, 0.0, 0.0) if abs(v_local_dir.y) < 0.9 else Vector3(0.0, 1.0, 0.0)
		if v_local_dir.dot(v_world_dir) < 0.0:
			angle = PI
		else:
			angle = 0.0
	var q0 := Quaternion(axis.normalized(), angle)
	var r0 := Basis(q0)

	# Place the stock end on the shoulder: the stock is a rigid body, so the butt pad
	# lies on a circle around the handguard axis. Constrain the raw shoulder target to that circle.
	var stock_vec := stock_local - rg_local
	var stock_dist_world := s * stock_vec.length()
	var stock_parallel_len := s * stock_vec.dot(v_local_dir)
	var raw_shoulder_vec := raw_shoulder - rh_pos
	var raw_shoulder_proj := raw_shoulder_vec - v_world_dir * raw_shoulder_vec.dot(v_world_dir)
	var perp_radius_sq := stock_dist_world * stock_dist_world - stock_parallel_len * stock_parallel_len
	if perp_radius_sq < 0.0001:
		perp_radius_sq = 0.0001
	var perp_radius := sqrt(perp_radius_sq)
	var perp_dir := raw_shoulder_proj.normalized()
	if perp_dir.length_squared() < 0.0001:
		perp_dir = (Vector3(1.0, 0.0, 1.0).slide(v_world_dir)).normalized()
	shoulder_pos = rh_pos + v_world_dir * stock_parallel_len + perp_dir * perp_radius

	# Roll around the handguard line to bring the stock to the right shoulder
	var stock_perp := stock_vec.slide(v_local_dir).normalized()
	if stock_perp.length_squared() < 0.0001:
		stock_perp = Vector3(0.0, 1.0, 0.0).slide(v_local_dir).normalized()
	var shoulder_vec := shoulder_pos - rh_pos
	var shoulder_perp := shoulder_vec.slide(v_world_dir).normalized()
	if shoulder_perp.length_squared() < 0.0001:
		shoulder_perp = Vector3(0.0, 1.0, 0.0).slide(v_world_dir).normalized()
	var stock_aligned_perp := r0 * stock_perp
	var roll := stock_aligned_perp.signed_angle_to(shoulder_perp, v_world_dir)
	var roll_q := Quaternion(v_world_dir, roll)
	var r := Basis(roll_q) * r0

	# Build the world transform for WeaponOffset
	var weapon_basis := r.scaled(Vector3.ONE * s)
	_rifle_root.position = Vector3.ZERO
	if _is_aiming and not is_puppet and is_instance_valid(camera) and is_instance_valid(_rifle_muzzle):
		var barrel_local := (_rifle_muzzle.position - stock_local).normalized()
		var barrel_world := (weapon_basis * barrel_local).normalized()
		var sight_direction := -camera.global_basis.z.normalized()
		weapon_basis = Basis(Quaternion(barrel_world, sight_direction)) * weapon_basis
	_rifle_weapon_offset.global_basis = weapon_basis
	_rifle_weapon_offset.global_position = rh_pos - weapon_basis * rg_local
	_rifle_weapon_offset.force_update_transform()

	# Shift the whole rifle along the real barrel line (from muzzle toward stock)
	# without changing rotation or scale. Direction is taken from the actual
	# muzzle and stock markers.
	if not _is_aiming and not is_sitting and not is_prone and _rifle_muzzle != null and is_instance_valid(_rifle_muzzle) and _rifle_stock_ref != null and is_instance_valid(_rifle_stock_ref):
		_rifle_root.force_update_transform()
		var barrel_dir := (_rifle_muzzle.global_position - _rifle_stock_ref.global_position).normalized()
		_rifle_root.global_position += barrel_dir * 0.40

	# Force update so the grip marker's global transform is current
	_rifle_root.force_update_transform()
	_rifle_left_hand_grip.force_update_transform()

	# Enable left arm IK when aiming so the left hand reaches the handguard
	if _rifle_left_arm_ik != null and is_instance_valid(_rifle_left_arm_ik):
		if _is_aiming and not _mounted_rifle_is_m4:
			_rifle_left_arm_ik.active = true
			_rifle_left_arm_ik.influence = 1.0
		else:
			_rifle_left_arm_ik.active = false
			_rifle_left_arm_ik.influence = 0.0

	_register_rifle_ik(skel, lh_idx)
	_in_rifle_ik = false

func _register_rifle_ik(skel: Skeleton3D, lh_idx: int) -> void:
	# Store references for the skeleton_updated callback
	_ik_skel = skel
	_ik_lh_idx = lh_idx
	var ua_bone_name := _resolve_bone_name_cached("ua", "mixamorig:LeftArm", skel)
	var fa_bone_name := _resolve_bone_name_cached("fa", "mixamorig:LeftForeArm", skel)
	if not ua_bone_name.is_empty():
		_ik_upper_arm_idx = _find_bone_cached("ua_idx", ua_bone_name, skel)
	if not fa_bone_name.is_empty():
		_ik_forearm_idx = _find_bone_cached("fa_idx", fa_bone_name, skel)
	var rua_bone_name := _resolve_bone_name_cached("rua", "mixamorig:RightArm", skel)
	var rfa_bone_name := _resolve_bone_name_cached("rfa", "mixamorig:RightForeArm", skel)
	var rh_bone_name := _resolve_bone_name_cached("rh", right_hand_bone_name, skel)
	_ik_right_upper_arm_idx = -1 if rua_bone_name.is_empty() else _find_bone_cached("rua_idx", rua_bone_name, skel)
	_ik_right_forearm_idx = -1 if rfa_bone_name.is_empty() else _find_bone_cached("rfa_idx", rfa_bone_name, skel)
	_ik_rh_idx = -1 if rh_bone_name.is_empty() else _find_bone_cached("rh_idx", rh_bone_name, skel)
	if not _ik_skeleton_connected and skel != null:
		skel.skeleton_updated.connect(_on_skeleton_updated)
		_ik_skeleton_connected = true

func _rifle_pose_uses_modifier() -> bool:
	return DisplayServer.get_name() != "headless" and is_instance_valid(_rifle_weapon_offset) and is_instance_valid(_grip_modifier) and _grip_modifier.active

func _rifle_running() -> bool:
	# Puppets do not execute local movement input or update is_sprinting.
	return _puppet_anim.to_lower().contains("run") if is_puppet else is_sprinting

func _m4_camera_ready() -> bool:
	# Third-person camera aiming keeps the stock shouldered without opening ADS.
	return _ground_gesture == null and _mounted_rifle_is_m4 and not _rifle_running() and not is_sitting and not is_prone and not _forced_hit_reaction_active()

func _try_place_rifle_aiming(skel: Skeleton3D, s: float) -> bool:
	# The camera travels from third person to ADS. Its position must never
	# drag the physical rifle away from the character during that transition.
	# The shouldered M4 follows the character aim, not the camera: debug
	# views (frontal/side/top) would otherwise point the rifle backwards
	# through the body and bury both hands inside the chest.
	var sight_dir := (-global_basis.z).rotated(global_basis.x.normalized(), _pitch).normalized()
	if not is_puppet and is_instance_valid(camera) and _is_aiming and not (_frontal_camera or _side_camera or _left_camera or _rear_camera or _top_camera):
		sight_dir = -camera.global_basis.z.normalized()
	var head_name := _resolve_bone_name_safe("mixamorig:Head", skel)
	if head_name.is_empty():
		for fallback in ["Head", "head", "Cabeza"]:
			head_name = _resolve_bone_name_safe(fallback, skel)
			if not head_name.is_empty(): break
	var eye_name := _resolve_bone_name_safe("mixamorig:RightEye", skel)
	var head_idx := skel.find_bone(head_name) if not head_name.is_empty() else -1
	var eye_idx := skel.find_bone(eye_name) if not eye_name.is_empty() else -1
	if eye_idx < 0 and head_idx < 0:
		return false
	var eye_position: Vector3
	if eye_idx >= 0:
		eye_position = (skel.global_transform * skel.get_bone_global_pose(eye_idx)).origin
	else:
		eye_position = (skel.global_transform * skel.get_bone_global_pose(head_idx)).origin + global_basis.y.normalized() * .055 + global_basis.x.normalized() * .035
	var eye := eye_position + sight_dir * .10
	if sight_dir.length_squared() < 0.5:
		return false
	# Rifle basis: model -Z is the barrel, +Y is up, +X is its right side
	var bx := sight_dir.cross(global_basis.y.normalized())
	if bx.length_squared() < 0.01:
		bx = global_basis.x
	bx = bx.normalized()
	var bz := -sight_dir
	var by := bz.cross(bx).normalized()
	var b := Basis(bx, by, bz).scaled(Vector3.ONE * s)
	var o := eye - b * _rg_eye
	if _mounted_rifle_item == Shotgun.NAME:
		# No telescope on this prop: seating it by the sight pushed the rear
		# through the avatar's face. Anchor the mesh to the animated torso.
		var arm := _ik_right_upper_arm_idx
		if arm < 0:
			arm = skel.find_bone(_resolve_bone_name_safe("mixamorig:RightArm", skel))
		if arm >= 0:
			var socket := skel.to_global(skel.get_bone_global_pose(arm).origin)
			o = socket + global_basis.orthonormalized() * Vector3(-0.015, 0.040, -0.07) - b * Shotgun.STOCK
	elif _m4_camera_ready() and not _is_aiming:
		# Camera aim pivots about the shoulder; ADS keeps its separate eye relief.
		var shoulder_idx := skel.find_bone(_resolve_bone_name_safe("mixamorig:RightShoulder", skel))
		if shoulder_idx >= 0:
			var shoulder := (skel.global_transform * skel.get_bone_global_pose(shoulder_idx)).origin
			var pocket := shoulder + bx * 0.02 - by * 0.08 + bz * 0.04
			o = pocket - b * _rifle_stock_ref.position
	# Preserve the ocular eye line and 10 cm eye relief. A shoulder correction
	# here would move the scope into the nose as the animation changes.
	if not _rifle_weapon_offset.top_level:
		_rifle_weapon_offset.set_as_top_level(true)
	_rifle_weapon_offset.global_transform = Transform3D(b, o)
	_rifle_root.transform = Transform3D.IDENTITY
	_rifle_weapon_offset.force_update_transform()
	_rifle_root.force_update_transform()
	# The legacy TwoBoneIK3D modifier targets the handguard marker, which the
	# hand-solve no longer maintains — keep it off while this solver owns the pose.
	if _rifle_left_arm_ik != null and is_instance_valid(_rifle_left_arm_ik):
		_rifle_left_arm_ik.active = false
		_rifle_left_arm_ik.influence = 0.0
	return true

func _solve_aim_arms() -> void:
	# Pull both hands onto the rifle: right wrist to the pistol grip, left wrist
	# under the handguard. Runs inside skeleton_updated, after the animation.
	var skel := _ik_skel
	if _rifle_weapon_offset == null or not is_instance_valid(_rifle_weapon_offset):
		return
	var wo_xf := _rifle_weapon_offset.global_transform
	var skel_inv := skel.global_transform.affine_inverse()
	# rifle-local space -> skeleton space, for the grip orientation targets
	var w2s := skel_inv.basis * wo_xf.basis
	if _ik_lh_idx >= 0 and _ik_upper_arm_idx >= 0 and _ik_forearm_idx >= 0:
		# Sniper support uses a slightly diagonal palm, keeping the wrist
		# behind the knuckles without stretching the sniper's forearm.
		_grip_hand(skel, _ik_upper_arm_idx, _ik_forearm_idx, _ik_lh_idx, true,
			skel_inv * (wo_xf * _rg_left_knuckle), w2s * _rg_left_fingers, w2s * _rg_left_palm, w2s * RIFLE_AIM_LEFT_ELBOW, true, _rg_left_curl)
		var rig := _grip_rig_for(skel, _ik_lh_idx, true)
		if _mounted_rifle_item != Shotgun.NAME and rig.has("thumb_child") and rig["thumb_child"] >= 0:
			var thumb: int = rig["thumb"]
			var thumb_pose := skel.get_bone_global_pose(thumb)
			var pivot: Vector3 = rig["pivots"].get(thumb, Vector3.ZERO)
			var base := thumb_pose * pivot
			var child: int = rig["thumb_child"]
			var tip := skel.get_bone_global_pose(child) * (rig["pivots"].get(child, Vector3.ZERO) as Vector3)
			var target: Vector3 = skel_inv * (wo_xf * _rg_left_thumb)
			var turn := Quaternion((tip - base).normalized(), (target - base).normalized())
			var basis := (Basis(turn) * thumb_pose.basis).orthonormalized()
			skel.set_bone_global_pose(thumb, Transform3D(basis, base - basis * pivot))
	if _ik_rh_idx >= 0 and _ik_right_upper_arm_idx >= 0 and _ik_right_forearm_idx >= 0:
		_grip_hand(skel, _ik_right_upper_arm_idx, _ik_right_forearm_idx, _ik_rh_idx, false,
			skel_inv * (wo_xf * _rg_right_knuckle), w2s * _rg_right_fingers, w2s * _rg_right_palm, w2s * RIFLE_AIM_RIGHT_ELBOW)

static func _anatomical_frame(fingers: Vector3, palm: Vector3) -> Basis:
	var f := fingers.normalized()
	var p := (palm - f * palm.dot(f)).normalized()
	return Basis(f, p, f.cross(p))

func _restore_grip_origins() -> void:
	# Imported clips generally animate finger rotations only. Undo the pivot
	# translations explicitly when aiming ends or the rifle is unequipped.
	if not _grip_pivots_applied or not is_instance_valid(_grip_rig_skel):
		return
	_grip_pivots_applied = false
	for rig in _grip_rig.values():
		for entry in rig.get("fingers", []):
			_grip_rig_skel.set_bone_pose_position(entry[0], _grip_rig_skel.get_bone_rest(entry[0]).origin)

func _grip_skin_pivots(skel: Skeleton3D, mesh: MeshInstance3D) -> Dictionary:
	# The bare hands were transferred from another character. Their finger
	# geometry is offset from this rig's joint axes. Rotate about the actual
	# phalanges instead of swinging the mesh around an empty skeleton pivot.
	var pivots := {}
	if mesh == null or mesh.mesh == null or mesh.skin == null:
		return pivots
	var sums := {}
	var counts := {}
	var centroids := preload("res://scripts/SkinnedHandGeometry.gd").centroids(mesh.mesh)
	for bind in centroids:
		var name := String(mesh.skin.get_bind_name(bind))
		var bone := skel.find_bone(name) if not name.is_empty() else mesh.skin.get_bind_bone(bind)
		if bone >= 0 and bone < skel.get_bone_count():
			name = skel.get_bone_name(bone)
		if bone < 0 or not name.contains("Hand") or name.ends_with("Hand"):
			continue
		var count: int = centroids[bind][1]
		var point: Vector3 = mesh.skin.get_bind_pose(bind) * (centroids[bind][0] as Vector3)
		sums[bone] = sums.get(bone, Vector3.ZERO) + point * count
		counts[bone] = counts.get(bone, 0) + count
	for bone in sums:
		var children := skel.get_bone_children(bone)
		if not children.is_empty():
			pivots[bone] = sums[bone] / counts[bone] - skel.get_bone_rest(children[0]).origin * 0.5
	return pivots

func _grip_rig_for(skel: Skeleton3D, hand_idx: int, is_left: bool) -> Dictionary:
	# Rest-pose analysis, cached per hand: the hand's anatomical frame and each
	# finger joint's flexion axis (bone direction × palm normal, so a positive
	# angle always bends toward the palm — no per-rig sign guessing).
	if _grip_rig_skel != skel:
		_grip_rig.clear()
		_grip_rig_skel = skel
	var skin_mesh: MeshInstance3D = Shotgun.hand_mesh(self) if _mounted_rifle_item == Shotgun.NAME else null
	var flight := _sailing_contact_pose.has("cyclic")
	if _grip_rig.has(hand_idx):
		var cached: Dictionary = _grip_rig[hand_idx]
		if flight:
			if is_instance_valid(cached.get("control_hand")) and cached.control_hand.visible:
				return cached
		elif not cached.has("control_hand") and (skin_mesh == null or
				(cached.get("source_mesh") == skin_mesh.mesh and cached.get("source_skin") == skin_mesh.skin)):
			return cached
	var rig := {}
	var mesh := _find_mesh_in_third_person("Desnudo_hands")
	if flight:
		# Refit only on a change of hand mesh, including gloves worn on reboarding.
		for variant in ["cloth_hands", "Body_hands"]:
			var visible_hand := _find_mesh_in_third_person(variant)
			if visible_hand != null and visible_hand.visible:
				mesh = visible_hand
				break
		rig.control_hand = mesh
	if skin_mesh != null:
		rig["source_mesh"] = skin_mesh.mesh
		rig["source_skin"] = skin_mesh.skin
	_grip_rig[hand_idx] = rig
	var skin_pivots := _grip_skin_pivots(skel, mesh)
	var middle1 := -1
	var thumb1 := -1
	for c in skel.get_bone_children(hand_idx):
		var nm := skel.get_bone_name(c)
		if nm.contains("Middle"):
			middle1 = c
		elif nm.contains("Thumb"):
			thumb1 = c
	if middle1 < 0 or thumb1 < 0:
		return rig
	var f_l := skel.get_bone_rest(middle1).origin
	var t_l := skel.get_bone_rest(thumb1).origin
	var p_l := f_l.cross(t_l) if is_left else t_l.cross(f_l)
	rig["frame"] = _anatomical_frame(f_l, p_l)
	rig["knuckle"] = f_l + skel.get_bone_rest(middle1).basis * (skin_pivots.get(middle1, Vector3.ZERO) as Vector3)
	rig["middle"] = middle1
	rig["middle_pivot"] = skin_pivots.get(middle1, Vector3.ZERO)
	rig["thumb"] = thumb1
	rig["pivots"] = skin_pivots
	var thumb_children := skel.get_bone_children(thumb1)
	rig["thumb_child"] = thumb_children[0] if not thumb_children.is_empty() else -1
	var hand_rest := skel.get_bone_global_rest(hand_idx)
	var palm_rest := (hand_rest.basis * p_l).normalized()
	var curl_table: Dictionary = RIFLE_AIM_LEFT_CURL if is_left else RIFLE_AIM_RIGHT_CURL
	var fingers: Array = []
	for root_bone in skel.get_bone_children(hand_idx):
		var key := ""
		for k in curl_table:
			if skel.get_bone_name(root_bone).contains(k):
				key = k
		if key.is_empty():
			continue
		var b := root_bone
		for depth in 3:
			var kids := skel.get_bone_children(b)
			if kids.is_empty():
				break
			var g := skel.get_bone_global_rest(b)
			var dir := skel.get_bone_global_rest(kids[0]).origin - g.origin
			var axis := dir.cross(palm_rest)
			# Thumb base adducts toward the fingers instead of flexing: it lies
			# along the stock rather than sticking up off the palm.
			if key == "Thumb" and depth == 0:
				axis = dir.cross(skel.get_bone_global_rest(middle1).origin - hand_rest.origin)
			if axis.length_squared() > 1e-10:
				var rest_basis := skel.get_bone_rest(b).basis
				# Close the T-pose finger splay toward the middle finger so the
				# fingers lie together on the grip instead of fanning out.
				if depth == 0 and RIFLE_AIM_FINGER_CLOSE.has(key):
					var toward_mid := skel.get_bone_global_rest(middle1).origin - g.origin
					var close := deg_to_rad(RIFLE_AIM_FINGER_CLOSE[key]) * signf(dir.cross(toward_mid).dot(palm_rest))
					rest_basis = rest_basis * Basis((g.basis.inverse() * palm_rest).normalized(), close)
				fingers.append([b, (g.basis.inverse() * axis).normalized(),
					rest_basis, deg_to_rad(curl_table[key][depth]), skin_pivots.get(b, Vector3.ZERO)])
			b = kids[0]
	rig["fingers"] = fingers
	if _mounted_rifle_item == Shotgun.NAME:
		Shotgun.fit_hand_rig(self, skel, hand_idx, is_left, rig)
	return rig

func _grip_hand(skel: Skeleton3D, ua_idx: int, fa_idx: int, hand_idx: int, is_left: bool, knuckle_s: Vector3, fingers_s: Vector3, palm_s: Vector3, elbow_s: Vector3 = Vector3.ZERO, curl_fingers := true, curl_scale := 1.0) -> void:
	# Orient the hand from its anatomical frame onto the grip frame, derive the
	# wrist from the knuckle target, IK the arm there, then pose the fingers.
	var rig := _grip_rig_for(skel, hand_idx, is_left)
	if not rig.has("frame"):
		_solve_arm_chain(skel, ua_idx, fa_idx, hand_idx, knuckle_s)
		return
	var scale := skel.get_bone_global_rest(hand_idx).basis.get_scale()
	var hand_basis: Basis = (_anatomical_frame(fingers_s, palm_s) * (rig["frame"] as Basis).inverse()).orthonormalized().scaled_local(scale)
	_solve_arm_chain(skel, ua_idx, fa_idx, hand_idx, knuckle_s - hand_basis * (rig["knuckle"] as Vector3), fingers_s, elbow_s)
	# Pronation/supination: roll the forearm about its own axis to take most of
	# the hand's twist, so the wrist skin never wrings like a candy wrapper.
	var wrist_origin := skel.get_bone_global_pose(hand_idx).origin
	var fa := skel.get_bone_global_pose(fa_idx)
	var fa_scale := skel.get_bone_global_rest(fa_idx).basis.get_scale()
	var hand_rest := skel.get_bone_rest(hand_idx)
	var axis_l := hand_rest.origin.normalized()
	var q := Quaternion((fa.basis.orthonormalized().inverse() * hand_basis.orthonormalized()) * hand_rest.basis.orthonormalized().inverse())
	var twist := wrapf(2.0 * atan2(Vector3(q.x, q.y, q.z).dot(axis_l), q.w), -PI, PI)
	var axis_s := (fa.basis * axis_l).normalized()
	var fa_twisted := (Basis(axis_s, clampf(twist * RIFLE_AIM_FOREARM_TWIST, -0.12, 0.12)) * fa.basis).orthonormalized().scaled_local(fa_scale)
	skel.set_bone_global_pose(fa_idx, Transform3D(fa_twisted, fa.origin))
	skel.set_bone_global_pose(hand_idx, Transform3D(hand_basis, wrist_origin))
	_apply_grip_fingers(skel, rig, curl_fingers, curl_scale)
	if _mounted_rifle_item == Shotgun.NAME and curl_fingers:
		Shotgun.pose_digits(self, skel, rig, knuckle_s, fingers_s, palm_s, is_left)

func _apply_grip_fingers(skel: Skeleton3D, rig: Dictionary, curl_fingers := true, curl_scale := 1.0) -> void:
	# Absolute flexion from rest: the animated finger pose is replaced, so the
	# result never stacks on an already-clenched animation fist.
	_grip_pivots_applied = true
	for entry in rig.get("fingers", []):
		var pose := skel.get_bone_pose(entry[0])
		if curl_fingers:
			pose.basis = ((entry[2] as Basis) * Basis(entry[1] as Vector3, (entry[3] as float) * curl_scale)).orthonormalized()
		var rest := skel.get_bone_rest(entry[0])
		var pivot: Vector3 = entry[4]
		pose.origin = rest.origin + rest.basis * pivot - pose.basis * pivot
		skel.set_bone_pose(entry[0], pose)

func _solve_arm_chain(skel: Skeleton3D, ua_idx: int, fa_idx: int, hand_idx: int, target_skel: Vector3, forearm_hint: Vector3 = Vector3.ZERO, elbow_hint: Vector3 = Vector3.ZERO) -> void:
	# Two-bone IK in skeleton space: rotate upper arm + forearm so the hand bone
	# reaches target_skel; the hand keeps its animated grip orientation.
	var ua_pose := skel.get_bone_global_pose(ua_idx)
	var fa_pose := skel.get_bone_global_pose(fa_idx)
	var h_pose := skel.get_bone_global_pose(hand_idx)
	var root_pos := ua_pose.origin
	var mid_pos := fa_pose.origin
	var end_pos := h_pose.origin
	var ua_grest := skel.get_bone_global_rest(ua_idx)
	var fa_grest := skel.get_bone_global_rest(fa_idx)
	var h_grest := skel.get_bone_global_rest(hand_idx)
	var len1 := ua_grest.origin.distance_to(fa_grest.origin)
	var len2 := fa_grest.origin.distance_to(h_grest.origin)
	if len1 < 0.001 or len2 < 0.001:
		return
	var root_to_target := target_skel - root_pos
	var dist := root_to_target.length()
	var max_reach := (len1 + len2) * 0.999
	var min_reach := maxf(absf(len1 - len2) + 0.001, 0.001)
	if dist < 0.000001:
		root_to_target = (end_pos - root_pos).normalized()
		if root_to_target.length_squared() < 0.5:
			root_to_target = Vector3.DOWN
	if dist > max_reach:
		# Shoulder girdle protraction: the shoulder pad pushes the whole arm
		# root toward the target (like shouldering a real rifle) so a hand a
		# few cm past arm length still lands on the weapon. Capped so far
		# targets cannot dislocate the shoulder.
		var shift := root_to_target.normalized() * minf(dist - max_reach, len1 * 0.25)
		root_pos += shift
		mid_pos += shift
		end_pos += shift
		root_to_target = target_skel - root_pos
		dist = root_to_target.length()
	if dist > max_reach:
		dist = max_reach
	if dist < min_reach:
		dist = min_reach
	var target_clamped := root_pos + root_to_target.normalized() * dist
	var a := (dist * dist - len2 * len2 + len1 * len1) / (2.0 * dist)
	var h := sqrt(maxf(len1 * len1 - a * a, 0.0))
	var dir_to_target := (target_clamped - root_pos) / dist
	# Elbow pole: keep the elbow on its current side of the root→target line
	var current_mid_offset := mid_pos - root_pos
	var perp := current_mid_offset - dir_to_target * current_mid_offset.dot(dir_to_target)
	if perp.length_squared() < 0.0001:
		perp = Vector3(0.0, -1.0, 0.0).slide(dir_to_target)
		if perp.length_squared() < 0.0001:
			perp = Vector3(1.0, 0.0, 0.0).slide(dir_to_target)
	perp = perp.normalized()
	# Steer the elbow so the forearm runs along forearm_hint: a forearm aimed
	# where the hand points keeps wrist flexion small (no rig twist bones).
	if forearm_hint.length_squared() > 0.0001:
		var ideal := (target_clamped - forearm_hint.normalized() * len2 - root_pos).slide(dir_to_target)
		if ideal.length_squared() > 0.000001:
			perp = perp.lerp(ideal.normalized(), 0.85 if _mounted_rifle_item == Shotgun.NAME else RIFLE_AIM_ELBOW_STEER).normalized()
	# Pole bias: pull the elbow toward an explicit out/down direction so the
	# firing arm doesn't flare its elbow above the shoulder line.
	if elbow_hint.length_squared() > 0.0001:
		var pole := elbow_hint.slide(dir_to_target)
		if pole.length_squared() > 0.000001:
			perp = perp.lerp(pole.normalized(), 0.30 if _mounted_rifle_item == Shotgun.NAME else RIFLE_AIM_ELBOW_POLE).normalized()
	var new_mid := root_pos + dir_to_target * a + perp * h
	# Use one hinge plane for both bones. Independently swinging their animated
	# orientations preserved unrelated rolls and twisted the elbow skin.
	var upper_dir := (new_mid - root_pos).normalized()
	var lower_dir := (target_clamped - new_mid).normalized()
	var hinge := upper_dir.cross(lower_dir).normalized()
	if hinge.length_squared() < 0.5:
		hinge = upper_dir.cross(perp).normalized()
	var source_hinge := ua_pose.basis.z.normalized()
	var bone_name := skel.get_bone_name(ua_idx)
	if bone_name.contains("Right") or (not bone_name.contains("Left") and hinge.dot(source_hinge) < 0.0):
		hinge = -hinge
	for bone in [ua_idx, fa_idx]:
		var child := fa_idx if bone == ua_idx else hand_idx
		var rest := skel.get_bone_global_rest(bone)
		var rest_dir := (skel.get_bone_global_rest(child).origin - rest.origin).normalized()
		var rest_hinge := rest.basis.z.slide(rest_dir).normalized()
		if rest_hinge.length_squared() < 0.5:
			rest_hinge = rest.basis.y.slide(rest_dir).normalized()
		var desired_dir := upper_dir if bone == ua_idx else lower_dir
		var rotation := _anatomical_frame(desired_dir, hinge) * _anatomical_frame(rest_dir, rest_hinge).inverse()
		var basis := rotation * rest.basis
		var current_scale := rest.basis.get_scale()
		basis = basis.orthonormalized().scaled_local(current_scale)
		skel.set_bone_global_pose(bone, Transform3D(basis, root_pos if bone == ua_idx else new_mid))
	var h_scale := h_grest.basis.get_scale()
	skel.set_bone_global_pose(hand_idx, Transform3D(h_pose.basis.orthonormalized().scaled_local(h_scale), target_clamped))

func _on_skeleton_updated() -> void:
	# The modifier has already solved the rendered M4 skin. Writing bones here
	# mixes pre/post-modifier poses and moves the rigid weapon off the hands.
	if _rifle_pose_uses_modifier():
		return
	if _in_rifle_ik or _ik_skel == null or not is_instance_valid(_ik_skel):
		return
	if third_person_animation_player != null and _is_rifle_reload_clip(third_person_animation_player.current_animation):
		_update_rifle_ik(_ik_skel, 0.0)
		return
	if not _is_aiming and not _is_firing:
		# Turn clips update the hands after _process. Refit to that final pose.
		_update_rifle_ik(_ik_skel, 0.0)
		return
	if _rifle_aim_pose_active:
		if is_instance_valid(_rifle_weapon_offset):
			var skel_s := _ik_skel.global_transform.basis.get_scale().x
			_try_place_rifle_aiming(_ik_skel, _rifle_weapon_scale() * skel_s)
		_solve_aim_arms()
		return
	if _ik_lh_idx < 0 or _ik_upper_arm_idx < 0 or _ik_forearm_idx < 0:
		return
	if _rifle_left_hand_grip == null or not is_instance_valid(_rifle_left_hand_grip):
		return
	var skel := _ik_skel
	var skel_inv := skel.global_transform.affine_inverse()
	# Target in skeleton space
	var grip_in_skel := skel_inv * _rifle_left_hand_grip.global_transform
	var target_pos := grip_in_skel.origin
	# Current bone global poses in skeleton space
	var ua_pose := skel.get_bone_global_pose(_ik_upper_arm_idx)
	var fa_pose := skel.get_bone_global_pose(_ik_forearm_idx)
	var lh_pose := skel.get_bone_global_pose(_ik_lh_idx)
	var root_pos := ua_pose.origin
	var mid_pos := fa_pose.origin
	var end_pos := lh_pose.origin
	# Bone lengths
	var len1 := root_pos.distance_to(mid_pos)
	var len2 := mid_pos.distance_to(end_pos)
	if len1 < 0.001 or len2 < 0.001:
		return
	# Clamp target to reachable distance
	var root_to_target := target_pos - root_pos
	var dist := root_to_target.length()
	if dist < 0.001:
		return
	var max_reach := len1 + len2 - 0.001
	var min_reach := absf(len1 - len2) + 0.001
	if dist > max_reach:
		root_to_target = root_to_target.normalized() * max_reach
		dist = max_reach
	elif dist < min_reach:
		root_to_target = root_to_target.normalized() * min_reach
		dist = min_reach
	var target_clamped := root_pos + root_to_target
	# Law of cosines: find elbow position
	var a := (dist * dist - len2 * len2 + len1 * len1) / (2.0 * dist)
	var h_sq := len1 * len1 - a * a
	if h_sq < 0.0:
		h_sq = 0.0
	var h := sqrt(h_sq)
	var dir_to_target := root_to_target / dist
	# Pole direction: use current elbow offset perpendicular to root-target line
	var current_mid_offset := mid_pos - root_pos
	var perp := current_mid_offset - dir_to_target * current_mid_offset.dot(dir_to_target)
	if perp.length_squared() < 0.0001:
		perp = Vector3(0.0, 1.0, 0.0).slide(dir_to_target)
		if perp.length_squared() < 0.0001:
			perp = Vector3(1.0, 0.0, 0.0).slide(dir_to_target)
	perp = perp.normalized()
	# New elbow position
	var new_mid := root_pos + dir_to_target * a + perp * h
	# Set upper arm: point from root to new_mid
	var ua_orig_dir := (mid_pos - root_pos).normalized()
	var ua_new_dir := (new_mid - root_pos).normalized()
	var ua_q := Quaternion(ua_orig_dir, ua_new_dir)
	var ua_new_basis := Basis(ua_q) * ua_pose.basis
	skel.set_bone_global_pose(_ik_upper_arm_idx, Transform3D(ua_new_basis, root_pos))
	# Set forearm: point from new_mid to target_clamped
	var fa_orig_dir := (end_pos - mid_pos).normalized()
	var fa_new_dir := (target_clamped - new_mid).normalized()
	var fa_q := Quaternion(fa_orig_dir, fa_new_dir)
	var fa_new_basis := Basis(fa_q) * fa_pose.basis
	skel.set_bone_global_pose(_ik_forearm_idx, Transform3D(fa_new_basis, new_mid))
	# Preserve the reachable wrist position; using the original grip origin
	# here stretched the forearm whenever the marker was out of reach. The
	# basis must stay orthonormal: grip_in_skel carries the WeaponOffset
	# scale (weapon_scale x skeleton scale), and storing it would corrupt
	# the hand pose scale read by the next _grip_hand solve.
	skel.set_bone_global_pose(_ik_lh_idx, Transform3D(grip_in_skel.basis.orthonormalized(), target_clamped))

func _measure_right_hand_to_grip(skel: Skeleton3D, delta: float) -> void:
	# Phase 1 only: measure dist between right hand bone and RightGrip after 2s stable RifleIdle.
	# Do NOT adjust anything here. User will manually tune rifle_root_offset in <=5 unit steps.
	if _rh_grip_logged:
		return
	var anim := _get_rifle_anim_player()
	if anim == null or not anim.is_playing():
		_rh_grip_measure_timer = 0.0
		_rh_grip_measure_samples.clear()
		return
	if anim.current_animation != "external/RifleIdleExternal":
		_rh_grip_measure_timer = 0.0
		_rh_grip_measure_samples.clear()
		return
	_rh_grip_measure_timer += delta
	var rh_bone := _resolve_bone_name_safe(right_hand_bone_name, skel)
	var rh_pos := Vector3.ZERO
	if not rh_bone.is_empty():
		var rh_idx := skel.find_bone(rh_bone)
		if rh_idx >= 0:
			rh_pos = (skel.global_transform * skel.get_bone_global_pose(rh_idx)).origin
	if _rifle_right_grip == null or not is_instance_valid(_rifle_right_grip):
		return
	var rg_pos := _rifle_right_grip.global_position
	var d := rh_pos.distance_to(rg_pos)
	_rh_grip_measure_samples.append(d)
	if _rh_grip_measure_timer < 2.0:
		return
	# Compute average
	var sum := 0.0
	for s in _rh_grip_measure_samples:
		sum += s
	var n := float(_rh_grip_measure_samples.size())
	var avg := sum / n if n > 0.0 else 0.0
	_rh_grip_last_dist = avg
	_rh_grip_logged = true

func _root_align_search(skel: Skeleton3D, delta: float) -> void:
	if _rifle_right_grip == null or not is_instance_valid(_rifle_right_grip):
		return
	var anim := _get_rifle_anim_player()
	if anim == null or not anim.is_playing():
		_root_align_timer = 0.0
		_root_align_samples.clear()
		return
	if anim.current_animation != "external/RifleIdleExternal":
		_root_align_timer = 0.0
		_root_align_samples.clear()
		return
	_root_align_timer += delta
	# sample current dist_RH
	var rh_bone := _resolve_bone_name_safe(right_hand_bone_name, skel)
	var rh_pos := Vector3.ZERO
	if not rh_bone.is_empty():
		var rh_idx := skel.find_bone(rh_bone)
		if rh_idx >= 0:
			rh_pos = (skel.global_transform * skel.get_bone_global_pose(rh_idx)).origin
	var rg_pos := _rifle_right_grip.global_position
	var d := rh_pos.distance_to(rg_pos)
	_root_align_samples.append(d)
	if _root_align_timer < 2.0:
		return
	# average over window
	var sum := 0.0
	for s in _root_align_samples:
		sum += s
	var n := float(_root_align_samples.size())
	var avg := sum / n if n > 0.0 else 0.0
	var n_int := _root_align_samples.size()
	_root_align_samples.clear()
	_root_align_timer = 0.0
	var axis_names := ["X", "Z", "Y"]
	var axis_name: String = axis_names[_root_align_axis]
		# _root_align_round, axis_name, _root_align_phase, avg, str(rifle_root_offset), n_int
	# ])
	match _root_align_phase:
		0: # base measurement
			_root_align_best_dist = avg
			_root_align_best_offset = rifle_root_offset
			# try +step on current axis
			_apply_root_offset_delta(_root_align_axis, _root_align_step)
			_root_align_phase = 1
		1: # after +
			if avg < _root_align_best_dist:
				_root_align_best_dist = avg
				_root_align_best_offset = rifle_root_offset
				# continue in same direction
				_apply_root_offset_delta(_root_align_axis, _root_align_step)
				_root_align_phase = 1
			else:
				rifle_root_offset = _root_align_best_offset
				_apply_root_offset_delta(_root_align_axis, -_root_align_step)
				_root_align_phase = 2
		2: # after -
			if avg < _root_align_best_dist:
				_root_align_best_dist = avg
				_root_align_best_offset = rifle_root_offset
				_apply_root_offset_delta(_root_align_axis, -_root_align_step)
				_root_align_phase = 2
			else:
				rifle_root_offset = _root_align_best_offset
				_next_root_axis()
	# convergence check
	if _root_align_best_dist < 0.02:
		rifle_root_offset = _root_align_best_offset
		_root_align_converged = true
		# also log other distances at this stable pose for info (no adjustments)
		var lh_bone := _resolve_bone_name_safe("mixamorig:LeftHand", skel)
		var lh_pos := Vector3.ZERO
		if not lh_bone.is_empty():
			var lh_idx := skel.find_bone(lh_bone)
			if lh_idx >= 0:
				lh_pos = (skel.global_transform * skel.get_bone_global_pose(lh_idx)).origin
		var re_bone := _resolve_bone_name_safe("mixamorig:RightForeArm", skel)
		var re_pos := Vector3.ZERO
		if not re_bone.is_empty():
			var re_idx := skel.find_bone(re_bone)
			if re_idx >= 0:
				re_pos = (skel.global_transform * skel.get_bone_global_pose(re_idx)).origin
			# _root_align_best_dist,
			# lh_pos.distance_to(_rifle_left_hand_grip.global_position),
			# re_pos.distance_to(_rifle_stock_ref.global_position)
		# ])

func _apply_root_offset_delta(axis: int, delta: float) -> void:
	match axis:
		0: rifle_root_offset.x += delta
		1: rifle_root_offset.z += delta
		2: rifle_root_offset.y += delta

func _next_root_axis() -> void:
	_root_align_axis += 1
	_root_align_phase = 0
	_root_align_round += 1
	if _root_align_axis > 2:
		_root_align_axis = 0
		_root_align_step *= 0.5
		if _root_align_step < 0.25:
			_root_align_step = 0.25
		# _root_align_best_dist, str(_root_align_best_offset), _root_align_step
	# ])

func _log_ik_diagnostics(skel: Skeleton3D) -> void:
	var rh_bone := _resolve_bone_name_safe(right_hand_bone_name, skel)
	var rh_pos := Vector3.ZERO
	if not rh_bone.is_empty():
		var rh_idx := skel.find_bone(rh_bone)
		if rh_idx >= 0:
			rh_pos = (skel.global_transform * skel.get_bone_global_pose(rh_idx)).origin
	var rg_pos := _rifle_right_grip.global_position
	var dist_rh := rh_pos.distance_to(rg_pos)
	var lh_bone := _resolve_bone_name_safe("mixamorig:LeftHand", skel)
	var lh_pos := Vector3.ZERO
	if not lh_bone.is_empty():
		var lh_idx := skel.find_bone(lh_bone)
		if lh_idx >= 0:
			lh_pos = (skel.global_transform * skel.get_bone_global_pose(lh_idx)).origin
	var lgrip_pos := _rifle_left_hand_grip.global_position
	var dist_lh := lh_pos.distance_to(lgrip_pos)
	var re_bone := _resolve_bone_name_safe("mixamorig:RightForeArm", skel)
	var re_pos := Vector3.ZERO
	if not re_bone.is_empty():
		var re_idx := skel.find_bone(re_bone)
		if re_idx >= 0:
			re_pos = (skel.global_transform * skel.get_bone_global_pose(re_idx)).origin
	var stock_pos := _rifle_stock_ref.global_position
	var dist_stock := re_pos.distance_to(stock_pos)
	var left_inf := _rifle_left_arm_ik.influence if _rifle_left_arm_ik != null and is_instance_valid(_rifle_left_arm_ik) else 0.0
	var right_inf := _rifle_right_arm_ik.influence if _rifle_right_arm_ik != null and is_instance_valid(_rifle_right_arm_ik) else 0.0
		# left_inf, right_inf, dist_rh, dist_lh, dist_stock,
		# rh_pos.x, rh_pos.y, rh_pos.z, rg_pos.x, rg_pos.y, rg_pos.z
	# ])

func _clear_rifle_attachment() -> void:
	if _mounted_rifle_item == Shotgun.NAME:
		Shotgun.fit_wrists(self, false)
	_rifle_action_grip.clear()
	if is_instance_valid(_ik_skel):
		for entry in _m4_saved_left_arm_poses:
			_ik_skel.set_bone_pose(entry[0], entry[1])
	_m4_saved_left_arm_poses.clear()
	_restore_grip_origins()
	if _park_rifle_attachment():
		return
	if _rifle_left_arm_ik != null and is_instance_valid(_rifle_left_arm_ik):
		_rifle_left_arm_ik.active = false
		_rifle_left_arm_ik.queue_free()
	if _rifle_right_arm_ik != null and is_instance_valid(_rifle_right_arm_ik):
		_rifle_right_arm_ik.active = false
		_rifle_right_arm_ik.queue_free()
	if _rifle_stock_target != null and is_instance_valid(_rifle_stock_target):
		_rifle_stock_target.queue_free()
	if _rifle_muzzle_target != null and is_instance_valid(_rifle_muzzle_target):
		_rifle_muzzle_target.queue_free()
	if _rifle_left_elbow_pole != null and is_instance_valid(_rifle_left_elbow_pole):
		_rifle_left_elbow_pole.queue_free()
	if _rifle_right_elbow_pole != null and is_instance_valid(_rifle_right_elbow_pole):
		_rifle_right_elbow_pole.queue_free()
	_rifle_left_arm_ik = null
	_rifle_right_arm_ik = null
	_rifle_left_elbow_pole = null
	_rifle_right_elbow_pole = null
	_rifle_stock_target = null
	_rifle_muzzle_target = null
	_rifle_right_grip = null
	_rifle_left_hand_grip = null
	_rifle_stock_ref = null
	_rifle_muzzle = null
	_rifle_model = null
	_rifle_root = null
	_mounted_rifle_is_m4 = false
	_mounted_rifle_item = ""
	_m4_saved_left_arm_poses.clear()
	if _rifle_weapon_offset != null and is_instance_valid(_rifle_weapon_offset):
		_rifle_weapon_offset.queue_free()
	_rifle_weapon_offset = null
	_rifle_aim_pose_active = false
	_is_firing = false
	if _rifle_bone_attachment != null and is_instance_valid(_rifle_bone_attachment):
		_rifle_bone_attachment.queue_free()
	_rifle_bone_attachment = null
	if _rifle_on_back_strap != null and is_instance_valid(_rifle_on_back_strap):
		var p2 = _rifle_on_back_strap.get_parent()
		if p2 != null:
			p2.remove_child(_rifle_on_back_strap)
		# ~40-50 ms instanciarla: vuelve a la bolsa para el proximo build.
		if _sling_root_pool.size() < SLING_POOL_MAX:
			_sling_root_pool.append(_rifle_on_back_strap)
		else:
			_rifle_on_back_strap.free()
	_rifle_on_back_strap = null
	_strap_skeleton = null
	if _strap_guide_upper != null and is_instance_valid(_strap_guide_upper):
		_strap_guide_upper.free()
	_strap_guide_upper = null
	if _strap_guide_lower != null and is_instance_valid(_strap_guide_lower):
		_strap_guide_lower.free()
	_strap_guide_lower = null
	_strap_upper_offset = null
	_strap_lower_offset = null
	_strap_barrel_marker = null
	_strap_stock_marker = null
	_strap_initialized = false
	_strap_prev_pts = PackedVector3Array()
	if third_person_model != null and is_instance_valid(third_person_model):
		for child in third_person_model.get_children():
			if child is Node3D and (child.name == "RifleSlingRoot" or child.name.begins_with("RifleSling") or child.name == "ProceduralStrapMesh"):
				# La escena rigged del sling cuesta ~40-50 ms instanciarla: no
				# la destruimos, vuelve a la bolsa para el proximo build.
				if child.name == "RifleSlingRoot" and _sling_root_pool.size() < SLING_POOL_MAX:
					third_person_model.remove_child(child)
					_sling_root_pool.append(child)
				else:
					child.free()

func _exit_tree() -> void:
	end_ground_gesture(false)
	_free_parked_rifle()

# Apartar la montura del rifle en lugar de destruirla. Devuelve true si se
# aparcó (montura completa y válida); false si no había nada que aparcar y el
# clear debe seguir la ruta de destrucción habitual.
func _park_rifle_attachment() -> bool:
	if _rifle_bone_attachment == null or not is_instance_valid(_rifle_bone_attachment):
		return false
	if _rifle_model == null or not is_instance_valid(_rifle_model):
		return false
	if _mounted_rifle_item.is_empty():
		return false
	if _mounted_rifle_item == Shotgun.NAME:
		Shotgun.reset_pump(_rifle_model.find_child("pump", true, false))
		Shotgun.pump_hand(self, 0.0)
	_free_parked_rifle()
	for ik in [_rifle_left_arm_ik, _rifle_right_arm_ik]:
		if ik != null and is_instance_valid(ik):
			ik.active = false
	_parked_rifle_nodes = {
		"bone_attachment": _rifle_bone_attachment,
		"weapon_offset": _rifle_weapon_offset,
		"rifle_root": _rifle_root,
		"model": _rifle_model,
		"right_grip": _rifle_right_grip,
		"left_hand_grip": _rifle_left_hand_grip,
		"stock_ref": _rifle_stock_ref,
		"muzzle": _rifle_muzzle,
		"stock_target": _rifle_stock_target,
		"muzzle_target": _rifle_muzzle_target,
		"shoulder_target": _rifle_shoulder_target,
		"aim_target": _rifle_aim_target,
		"left_elbow_pole": _rifle_left_elbow_pole,
		"right_elbow_pole": _rifle_right_elbow_pole,
		"left_arm_ik": _rifle_left_arm_ik,
		"right_arm_ik": _rifle_right_arm_ik,
		"strap_barrel": _strap_barrel_marker,
		"strap_stock": _strap_stock_marker,
		"sling_root": _rifle_on_back_strap,
		"strap_skeleton": _strap_skeleton,
	}
	# Solo cuelgan del personaje estas raíces: el resto de referencias viven
	# dentro del subárbol de bone_attachment (o del sling) y viajan con él.
	for key in ["bone_attachment", "stock_target", "muzzle_target", "shoulder_target",
			"aim_target", "left_arm_ik", "right_arm_ik", "left_elbow_pole",
			"right_elbow_pole", "sling_root"]:
		var n: Node = _parked_rifle_nodes[key]
		if n != null and is_instance_valid(n) and n.get_parent() != null:
			n.get_parent().remove_child(n)
	_parked_rifle_item = _mounted_rifle_item
	_parked_rifle_is_m4 = _mounted_rifle_is_m4
	_rifle_left_arm_ik = null
	_rifle_right_arm_ik = null
	_rifle_left_elbow_pole = null
	_rifle_right_elbow_pole = null
	_rifle_stock_target = null
	_rifle_muzzle_target = null
	_rifle_shoulder_target = null
	_rifle_aim_target = null
	_rifle_right_grip = null
	_rifle_left_hand_grip = null
	_rifle_stock_ref = null
	_rifle_muzzle = null
	_rifle_model = null
	_rifle_root = null
	_rifle_bone_attachment = null
	_rifle_weapon_offset = null
	_mounted_rifle_is_m4 = false
	_mounted_rifle_item = ""
	_m4_saved_left_arm_poses.clear()
	_rifle_aim_pose_active = false
	_is_firing = false
	_rifle_on_back_strap = null
	_strap_skeleton = null
	if _strap_guide_upper != null and is_instance_valid(_strap_guide_upper):
		_strap_guide_upper.free()
	_strap_guide_upper = null
	if _strap_guide_lower != null and is_instance_valid(_strap_guide_lower):
		_strap_guide_lower.free()
	_strap_guide_lower = null
	_strap_upper_offset = null
	_strap_lower_offset = null
	_strap_barrel_marker = null
	_strap_stock_marker = null
	_strap_initialized = false
	_strap_prev_pts = PackedVector3Array()
	if third_person_model != null and is_instance_valid(third_person_model):
		for child in third_person_model.get_children():
			if child is Node3D and (child.name == "RifleSlingRoot" or child.name.begins_with("RifleSling") or child.name == "ProceduralStrapMesh"):
				child.free()
	return true

func _free_parked_rifle() -> void:
	for n in _parked_rifle_nodes.values():
		if is_instance_valid(n):
			n.free()
	_parked_rifle_nodes.clear()
	_parked_rifle_item = ""
	_parked_rifle_is_m4 = false

# Recolocar la montura aparcada del mismo rifle: mismo resultado visual que un
# rebuild completo sin reconstruir nodos, IK ni correa.
func _reattach_parked_rifle() -> bool:
	var ba: Node = _parked_rifle_nodes.get("bone_attachment")
	if ba == null or not is_instance_valid(ba):
		return false
	var model: Node3D = _parked_rifle_nodes.get("model")
	if model == null or not is_instance_valid(model):
		return false
	var skeleton: Skeleton3D = _spine_skeleton if _spine_skeleton != null and is_instance_valid(_spine_skeleton) else _find_skeleton(third_person_model)
	if skeleton == null or not is_instance_valid(skeleton):
		return false
	var nodes := _parked_rifle_nodes
	_parked_rifle_nodes = {}
	var is_m4 := _parked_rifle_is_m4
	_mounted_rifle_item = _parked_rifle_item
	_mounted_rifle_is_m4 = is_m4
	_set_rifle_grip_profile(_mounted_rifle_item)
	_parked_rifle_item = ""
	_parked_rifle_is_m4 = false
	_rifle_bone_attachment = nodes.get("bone_attachment")
	_rifle_weapon_offset = nodes.get("weapon_offset")
	_rifle_root = nodes.get("rifle_root")
	_rifle_model = nodes.get("model")
	_rifle_right_grip = nodes.get("right_grip")
	_rifle_left_hand_grip = nodes.get("left_hand_grip")
	_rifle_stock_ref = nodes.get("stock_ref")
	_rifle_muzzle = nodes.get("muzzle")
	_rifle_stock_target = nodes.get("stock_target")
	_rifle_muzzle_target = nodes.get("muzzle_target")
	_rifle_shoulder_target = nodes.get("shoulder_target")
	_rifle_aim_target = nodes.get("aim_target")
	_rifle_left_elbow_pole = nodes.get("left_elbow_pole")
	_rifle_right_elbow_pole = nodes.get("right_elbow_pole")
	_rifle_left_arm_ik = nodes.get("left_arm_ik")
	_rifle_right_arm_ik = nodes.get("right_arm_ik")
	_strap_barrel_marker = nodes.get("strap_barrel")
	_strap_stock_marker = nodes.get("strap_stock")
	_rifle_on_back_strap = nodes.get("sling_root")
	_strap_skeleton = nodes.get("strap_skeleton")
	skeleton.add_child(ba)
	for k in ["stock_target", "muzzle_target", "shoulder_target", "aim_target", "left_arm_ik", "right_arm_ik"]:
		var n: Node = nodes.get(k)
		if n != null and is_instance_valid(n):
			skeleton.add_child(n)
	for k in ["left_elbow_pole", "right_elbow_pole"]:
		var n: Node = nodes.get(k)
		if n != null and is_instance_valid(n):
			add_child(n)
	if _rifle_on_back_strap != null and is_instance_valid(_rifle_on_back_strap) and third_person_model != null and is_instance_valid(third_person_model):
		third_person_model.add_child(_rifle_on_back_strap)
		_rifle_on_back_strap.visible = false
	model.visible = true
	_align_rifle_attachment(skeleton, is_m4)
	return true

# Colocación inicial de la montura en el hueso de la mano; compartida por el
# build completo y por el reenganche de la montura aparcada.
func _align_rifle_attachment(skeleton: Skeleton3D, is_m4: bool) -> void:
	_rifle_bone_attachment.force_update_transform()
	var skel_scale_wo := skeleton.global_transform.basis.get_scale().x
	var rh_bone_idx_init := skeleton.find_bone(_resolve_bone_name_safe(right_hand_bone_name, skeleton))
	var rh_world_init := (skeleton.global_transform * skeleton.get_bone_global_pose(rh_bone_idx_init)).origin
	var rot_basis_init := global_basis * Basis.from_euler(weapon_offset_rot_deg * deg_to_rad(1.0))
	var weapon_basis_init := rot_basis_init.scaled(Vector3.ONE * _rifle_weapon_scale() * skel_scale_wo)
	_rifle_weapon_offset.global_basis = weapon_basis_init
	var init_offset := Vector3.ZERO if is_m4 else weapon_offset_pos
	_rifle_weapon_offset.global_position = rh_world_init + _rifle_weapon_offset.global_basis * (init_offset - _rifle_right_grip.position)
	_rifle_root.transform = Transform3D.IDENTITY
	_rifle_bone_attachment.force_update_transform()
	_rifle_weapon_offset.force_update_transform()
	_rifle_root.force_update_transform()
	if _rifle_left_arm_ik != null and is_instance_valid(_rifle_left_arm_ik):
		_rifle_left_arm_ik.active = true
		_rifle_left_arm_ik.influence = 0.0

func _setup_rifle_left_arm_ik(skel: Skeleton3D, target: Node3D) -> void:
	var upper_arm := _resolve_bone_name_safe("mixamorig:LeftArm", skel)
	var forearm := _resolve_bone_name_safe("mixamorig:LeftForeArm", skel)
	var left_hand := _resolve_bone_name_safe("mixamorig:LeftHand", skel)
	if upper_arm.is_empty() or left_hand.is_empty():
		return
	_rifle_left_arm_ik = TwoBoneIK3D.new()
	_rifle_left_arm_ik.name = "TwoBoneIK3D_LeftArm"
	_rifle_left_arm_ik.process_priority = 100
	skel.add_child(_rifle_left_arm_ik)
	_rifle_left_arm_ik.setting_count = 1
	_rifle_left_arm_ik.set_root_bone_name(0, upper_arm)
	_rifle_left_arm_ik.set_middle_bone_name(0, forearm)
	_rifle_left_arm_ik.set_end_bone_name(0, left_hand)
	var target_path := _rifle_left_arm_ik.get_path_to(target)
	var pole_path := _rifle_left_arm_ik.get_path_to(_rifle_left_elbow_pole)
	_rifle_left_arm_ik.set_target_node(0, target_path)
	_rifle_left_arm_ik.set_pole_node(0, pole_path)
	_rifle_left_arm_ik.active = true
	_rifle_left_arm_ik.influence = 0.0

func _setup_rifle_right_arm_ik(skel: Skeleton3D, target: Node3D) -> void:
	var upper_arm := _resolve_bone_name_safe("mixamorig:RightArm", skel)
	var forearm := _resolve_bone_name_safe("mixamorig:RightForeArm", skel)
	var right_hand := _resolve_bone_name_safe("mixamorig:RightHand", skel)
	if upper_arm.is_empty() or right_hand.is_empty():
		return
	_rifle_right_arm_ik = TwoBoneIK3D.new()
	_rifle_right_arm_ik.name = "TwoBoneIK3D_RightArm"
	_rifle_right_arm_ik.process_priority = 100
	skel.add_child(_rifle_right_arm_ik)
	_rifle_right_arm_ik.setting_count = 1
	_rifle_right_arm_ik.set_root_bone_name(0, upper_arm)
	_rifle_right_arm_ik.set_middle_bone_name(0, forearm)
	_rifle_right_arm_ik.set_end_bone_name(0, right_hand)
	_rifle_right_arm_ik.set_target_node(0, target.get_path())
	_rifle_right_arm_ik.set_pole_node(0, _rifle_right_elbow_pole.get_path())
	_rifle_right_arm_ik.active = true
	_rifle_right_arm_ik.influence = 0.0

func _auto_align_step(skel: Skeleton3D, delta: float) -> void:
	if not _auto_align_enabled or _auto_align_converged:
		return
	if _rifle_weapon_offset == null or not is_instance_valid(_rifle_weapon_offset):
		return
	if _rifle_stock_ref == null or not is_instance_valid(_rifle_stock_ref):
		return
	if _rifle_left_hand_grip == null or not is_instance_valid(_rifle_left_hand_grip):
		return
	if _rifle_right_grip == null or not is_instance_valid(_rifle_right_grip):
		return
	# Check if RifleIdle is playing
	var anim := _get_rifle_anim_player()
	if anim == null or not anim.is_playing():
		return
	var anim_name := anim.current_animation
	if anim_name != "external/RifleIdleExternal":
		_auto_align_rifleidle_timer = 0.0
		_auto_align_samples.clear()
		return
	# Accumulate time in RifleIdle
	_auto_align_rifleidle_timer += delta
	# Collect samples every frame during the 2s window
	var elbow_pos := Vector3.ZERO
	var lhand_pos := Vector3.ZERO
	var rh_pos := Vector3.ZERO
	var re_bone := _resolve_bone_name_safe("mixamorig:RightForeArm", skel)
	if not re_bone.is_empty():
		var re_idx := skel.find_bone(re_bone)
		if re_idx >= 0:
			elbow_pos = (skel.global_transform * skel.get_bone_global_pose(re_idx)).origin
	var lh_bone := _resolve_bone_name_safe("mixamorig:LeftHand", skel)
	if not lh_bone.is_empty():
		var lh_idx := skel.find_bone(lh_bone)
		if lh_idx >= 0:
			lhand_pos = (skel.global_transform * skel.get_bone_global_pose(lh_idx)).origin
	var rh_bone := _resolve_bone_name_safe(right_hand_bone_name, skel)
	if not rh_bone.is_empty():
		var rh_idx := skel.find_bone(rh_bone)
		if rh_idx >= 0:
			rh_pos = (skel.global_transform * skel.get_bone_global_pose(rh_idx)).origin
	var stock_pos := _rifle_stock_ref.global_position
	var lgrip_pos := _rifle_left_hand_grip.global_position
	var rg_pos := _rifle_right_grip.global_position
	_auto_align_samples.append({
		"error_stock": elbow_pos - stock_pos,
		"error_left": lhand_pos - lgrip_pos,
		"error_right": rh_pos - rg_pos,
	})
	if _auto_align_rifleidle_timer < 2.0:
		return
	# Average all samples
	var avg_stock := Vector3.ZERO
	var avg_left := Vector3.ZERO
	var avg_right := Vector3.ZERO
	for s in _auto_align_samples:
		avg_stock += s["error_stock"]
		avg_left += s["error_left"]
		avg_right += s["error_right"]
	var n := float(_auto_align_samples.size())
	avg_stock /= n
	avg_left /= n
	avg_right /= n
	var dist_stock := avg_stock.length()
	var dist_left := avg_left.length()
	var dist_right := avg_right.length()
	_auto_align_iteration += 1
	# Check convergence with user-specified thresholds
	if dist_stock < 0.05 and dist_left < 0.03 and dist_right < 0.02:
		_auto_align_converged = true
		return
	# Strategy: only adjust weapon_offset_pos to minimize all three errors.
	# Markers are FIXED. IK should bring hands to grips, but if the rifle is too far,
	# IK can't reach. So we need weapon_offset_pos that minimizes all errors.
	# Use weighted least squares: move by weighted average of all errors.
	# Weight stock more (it can't be reached by IK, only by position),
	# weight right hand less (IK should handle it, but if too far, need position help).
	var skel_scale_align := skel.global_transform.basis.get_scale().x
	# Weighted combination: stock has no IK, so weight it highest.
	# Right and left hands have IK, but if IK can't reach, position must help.
	var w_stock := 1.0
	var w_right := 0.5
	var w_left := 0.5
	var total_weight := w_stock + w_right + w_left
	var combined_error := (avg_stock * w_stock + avg_right * w_right + avg_left * w_left) / total_weight
	weapon_offset_pos += combined_error / skel_scale_align
	# Reset for next iteration
	_auto_align_rifleidle_timer = 0.0
	_auto_align_samples.clear()

func _get_rifle_anim_player() -> AnimationPlayer:
	if _rifle_model != null and is_instance_valid(_rifle_model):
		var p := _rifle_model.get_parent()
		while p != null:
			for c in p.get_children():
				if c is AnimationPlayer:
					return c as AnimationPlayer
			p = p.get_parent()
	return null

func _resolve_bone_name_safe(preferred: String, skeleton: Skeleton3D = null) -> String:
	var target_skeleton := skeleton if skeleton != null else _spine_skeleton
	if target_skeleton == null:
		return ""
	var idx := target_skeleton.find_bone(preferred)
	if idx >= 0:
		return preferred
	var alt := preferred.replace(":", "_")
	idx = target_skeleton.find_bone(alt)
	if idx >= 0:
		return alt
	var short_name := preferred.split(":")[-1] if preferred.find(":") >= 0 else preferred
	idx = target_skeleton.find_bone(short_name)
	if idx >= 0:
		return short_name
	return ""

func _resolve_bone_name_cached(cache_key: String, preferred: String, skeleton: Skeleton3D) -> String:
	if _ik_bone_cache.has(cache_key):
		return _ik_bone_cache[cache_key]
	var resolved := _resolve_bone_name_safe(preferred, skeleton)
	if not resolved.is_empty():
		_ik_bone_cache[cache_key] = resolved
	return resolved

func _find_bone_cached(cache_key: String, bone_name: String, skeleton: Skeleton3D) -> int:
	if _ik_bone_cache.has(cache_key):
		return _ik_bone_cache[cache_key]
	var idx := skeleton.find_bone(bone_name)
	if idx >= 0:
		_ik_bone_cache[cache_key] = idx
	return idx

# Grip-sized flashlight body and lens.
func _build_third_person_flashlight() -> void:
	_add_held_cylinder(third_person_hand_item_root, "FlashlightBody", 0.022, 0.16, Vector3.ZERO, Color(0.12, 0.14, 0.16), Vector3.ZERO)
	_add_held_cylinder(third_person_hand_item_root, "FlashlightLens", 0.035, 0.025, Vector3(0, 0.08, 0), Color(0.8, 0.85, 0.9), Vector3.ZERO)

func _build_third_person_can() -> void:
	_build_third_person_meat_on_stick()

func _build_third_person_meat_on_stick() -> void:
	var stick_node := _load_external_node3d(REAL_WOOD_STICK_MODEL)
	if stick_node != null:
		stick_node.name = "ThirdPersonStick"
		stick_node.scale = Vector3.ONE * 0.2
		stick_node.position = Vector3(0.0, 0.05, -0.15)
		stick_node.rotation_degrees = Vector3(75, 0, 0)
		third_person_hand_item_root.add_child(stick_node)
	var meat_node := _load_external_node3d(REAL_MEAT_ON_STICK_MODEL)
	if meat_node != null:
		meat_node.name = "ThirdPersonMeat"
		meat_node.scale = Vector3.ONE * 0.15
		meat_node.position = Vector3(0.0, 0.12, -0.20)
		meat_node.rotation_degrees = Vector3(75, 0, 0)
		third_person_hand_item_root.add_child(meat_node)

func _build_third_person_bottle() -> void:
	_try_add_model_to_parent(third_person_hand_item_root, REAL_BOTTLE_MODEL, "ThirdPersonBottle", Vector3(0, 0, -0.12), Vector3(0, 0, 0), Vector3.ONE * 0.5)

func _build_third_person_plastic_bottle() -> void:
	_try_add_model_to_parent(third_person_hand_item_root, REAL_PLASTIC_BOTTLE_MODEL, "ThirdPersonPlasticBottle", Vector3(0, 0, -0.12), Vector3(180, 0, 0), Vector3.ONE * 0.015)

func _build_eating_prop() -> void:
	if not is_instance_valid(_drink_hand_root) or not is_instance_valid(third_person_hand_item_root):
		return
	if _drink_grip != null:
		_clear_third_person_drink_bottle_left_hand()
	var held = get_held_item()
	var holding_food: bool = Item.is_food_visual_name(_puppet_held) if is_puppet else held != null and str(held.item_type) == "food"
	if not holding_food:
		return
	# The eating take raises the right hand. Keep the actual held food and
	# its palm fit instead of copying it into the bottle's left-hand socket.
	third_person_hand_item_root.visible = true
	_generic_hand_grip = third_person_hand_item_root.has_node("PalmGripVisual")

func _build_third_person_drink_bottle_left_hand() -> void:
	if not is_instance_valid(_drink_hand_root) or _drink_hand_root.get_child_count() > 0:
		return
	var bottle := _load_external_node3d(REAL_PLASTIC_BOTTLE_MODEL)
	if bottle == null:
		return
	var neck := ConsumptionPose.BOTTLE_RIM - ConsumptionPose.BOTTLE_GRIP
	bottle.name = "ThirdPersonDrinkBottleLeft"
	bottle.basis = Basis(Quaternion(neck.normalized(), Vector3.LEFT)) * ConsumptionPose.BOTTLE_SCALE
	bottle.position = -(bottle.basis * ConsumptionPose.BOTTLE_GRIP)
	var cap := bottle.find_child("Object_3", true, false) as Node3D
	if cap != null:
		cap.hide()
	_drink_hand_root.add_child(bottle)
	_drink_grip = ConsumptionPose.new(self, true, neck.length() * ConsumptionPose.BOTTLE_SCALE, 4.5 * ConsumptionPose.BOTTLE_SCALE)
	third_person_hand_item_root.visible = false
	_generic_hand_grip = false
	_update_drink_hand_socket()

func _print_tree_debug(node: Node, depth: int) -> void:
	var prefix = ""
	for i in range(depth):
		prefix += "  "
	var info = prefix + node.name + " [" + node.get_class() + "]"
	if node is Node3D:
		info += " visible=" + str(node.visible) + " pos=" + str(node.position) + " scale=" + str(node.scale)
	print("DEBUG drink: ", info)
	for child in node.get_children():
		_print_tree_debug(child, depth + 1)

func _clear_third_person_drink_bottle_left_hand() -> void:
	_drink_grip = null
	_consumption_item_name = ""
	if is_instance_valid(third_person_hand_item_root):
		third_person_hand_item_root.visible = _ground_gesture == null or _ground_gesture.grabbed
		_generic_hand_grip = third_person_hand_item_root.has_node("PalmGripVisual")
	if _drink_hand_root == null or not is_instance_valid(_drink_hand_root):
		return
	for child in _drink_hand_root.get_children():
		_drink_hand_root.remove_child(child)
		child.queue_free()

func _build_third_person_drink_bottle() -> void:
	_try_add_model_to_parent(third_person_hand_item_root, REAL_PLASTIC_BOTTLE_MODEL, "ThirdPersonDrinkBottle", Vector3(0, 0, -0.12), Vector3(180, 0, 0), Vector3.ONE * 0.5)

func _build_third_person_bandage(item_name: String) -> void:
	if item_name == "Vendaje":
		_add_named_held_model(GameConst.DRESSING_MODEL, "FieldDressing")
	else:
		_add_named_held_model(GameConst.BANDAGE_MODEL, "BandageRoll")

func _build_third_person_battery() -> void:
	_add_held_cylinder(third_person_hand_item_root, "BatteryBody", 0.014, 0.055, Vector3.ZERO, Color(0.15, 0.16, 0.18), Vector3.ZERO)
	_add_held_cylinder(third_person_hand_item_root, "BatteryTerminal", 0.006, 0.004, Vector3(0, 0.029, 0), Color(0.7, 0.7, 0.72), Vector3.ZERO)

func _build_third_person_resource(item_name: String) -> void:
	if item_name in ["Palo", "Palo afilado"]:
		_try_add_model_to_parent(third_person_hand_item_root, REAL_WOOD_STICK_MODEL, "ThirdPersonStick", Vector3.ZERO, Vector3.ZERO, Vector3.ONE)
	elif item_name == "Madera" or item_name == "Ramas":
		_try_add_model_to_parent(third_person_hand_item_root, REAL_WOOD_MODEL, "ThirdPersonWood", Vector3(0, 0, -0.18), Vector3(82, 0, 8), Vector3.ONE * 0.5)
	elif item_name == "Piedra":
		_try_add_model_to_parent(third_person_hand_item_root, REAL_STONE_MODEL, "ThirdPersonStone", Vector3(0, 0, -0.12), Vector3(8, 18, 6), Vector3.ONE * 0.11)
	elif item_name == "Tronco":
		_add_named_held_model(GameConst.LOG_MODEL, "HeldLog")
	elif item_name == "Semillas":
		_build_third_person_seed_bag()
	elif item_name == "Trapos":
		_add_named_held_model("res://assets/external/kenney_survival_kit/Models/GLB format/bedroll.glb", "HeldRags")
	elif item_name.begins_with("Piel de "):
		var pelt_sp := CraftingSystem.pelt_species_of(item_name)
		var pelt_mesh := MaterialFactory.build_pelt_hide_mesh(pelt_sp if not pelt_sp.is_empty() else item_name)
		pelt_mesh.name = "HeldPelt"
		third_person_hand_item_root.add_child(pelt_mesh)
	elif item_name == "Tela de camuflaje":
		if _add_named_held_model("res://assets/models/props/camo_net_pickup.glb", "HeldClothing"):
			var held_net := third_person_hand_item_root.get_node_or_null("HeldClothing")
			var scene_main := get_tree().current_scene if is_inside_tree() else null
			if held_net != null and scene_main != null and scene_main.has_method("_apply_camo_net_material"):
				scene_main._apply_camo_net_material(held_net)
	else:
		_build_third_person_pack()

# Same linen pouch in the hand and as ground loot.
func _build_third_person_seed_bag() -> void:
	_try_add_model_to_parent(third_person_hand_item_root, "res://assets/models/props/farming/farm_seed_pouch.glb", "HeldSeeds", Vector3(0, -0.07, -0.03), Vector3.ZERO, Vector3.ONE)

func _build_third_person_primitive(item_name: String) -> void:
	if third_person_hand_item_root == null:
		return
	var glb_path := ""
	match item_name:
		"Arco de madera": glb_path = WOODEN_BOW_MODEL
		"Arco reforzado": glb_path = REINFORCED_BOW_MODEL
		"Flecha de madera": glb_path = ARROW_WOOD_MODEL
		"Flecha de piedra": glb_path = ARROW_STONE_MODEL
		"Flecha de hueso": glb_path = ARROW_BONE_MODEL
		"Cuerda": glb_path = ROPE_COIL_MODEL
		"Hueso": glb_path = ANIMAL_BONE_MODEL
		"Tendón": glb_path = ANIMAL_SINEW_MODEL
	var prim: Node3D = null
	if not glb_path.is_empty():
		prim = _load_external_node3d(glb_path)
	elif MaterialFactory.CRAFTED_PARTS.has(item_name):
		prim = MaterialFactory.build_crafted_item(item_name)
	if prim == null:
		return
	prim.name = "HeldPrimitive"
	if item_name in ["Lanza", "Lanza de hueso", "Palo afilado"]:
		prim.rotation_degrees = Vector3(85.0, 0.0, 0.0)
	elif item_name in ["Arco de madera", "Arco reforzado"]:
		prim.rotation_degrees = Vector3(0.0, 90.0, 0.0)
		var str_mat := StandardMaterial3D.new()
		str_mat.albedo_color = Color(0.88, 0.82, 0.66)
		str_mat.roughness = 0.68
		for seg_name in ["BowDrawStringTop", "BowDrawStringBot"]:
			var seg := MeshInstance3D.new()
			seg.name = seg_name
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.0036
			cyl.bottom_radius = 0.0036
			cyl.height = 0.62
			cyl.radial_segments = 8
			seg.mesh = cyl
			seg.material_override = str_mat
			seg.visible = false
			prim.add_child(seg)
		var nocked := Node3D.new()
		nocked.name = "BowNockedArrow"
		nocked.visible = false
		var init_arrow_name := _peek_best_arrow_name()
		if init_arrow_name.is_empty():
			init_arrow_name = "Flecha de piedra"
		var init_arrow_vis := _build_arrow_or_spear_visual(init_arrow_name, "ammo_arrow", false)
		if init_arrow_vis != null:
			nocked.add_child(init_arrow_vis)
		nocked.set_meta("arrow_kind", init_arrow_name)
		prim.add_child(nocked)
	third_person_hand_item_root.add_child(prim)

# Bundle de ropa: sin modelo 3P diferenciado, usa pack genérico
func _build_third_person_clothing_bundle() -> void:
	_build_third_person_pack()

func _build_third_person_tool(path: String, node_name: String, _fallback_color: Color, hand_scale := 0.44) -> void:
	_try_add_model_to_parent(third_person_hand_item_root, path, node_name, Vector3(0.0, -0.02, -0.11), Vector3(82, 0, 18), Vector3.ONE * hand_scale)

func _build_third_person_axe() -> void:
	var node := _load_external_node3d(REAL_AXE_MODEL)
	if node == null:
		for fallback_path in [
			"res://assets/external/kenney_survival_kit/Models/GLB format/tool-axe.glb",
			"res://assets/external/realistic/root_glb/axe_survival.glb"
		]:
			node = _load_external_node3d(fallback_path)
			if node != null:
				break
	if node == null:
		return
	node.name = "ThirdPersonAxe"
	# Use same base position as knife which sits in the hand correctly
	node.position = Vector3(0.0, 0.0, 0.0)
	node.rotation_degrees = Vector3(30, 90, 0)
	node.scale = Vector3.ONE * 1.2
	# Offset the mesh children so the handle end is at the node origin
	var meshes: Array = []
	_collect_meshes_recursive(node, meshes)
	for mi in meshes:
		var mesh_inst := mi as MeshInstance3D
		if mesh_inst != null and mesh_inst.mesh != null:
			var aabb := mesh_inst.get_aabb()
			# Shift mesh so handle end (min Z) is at origin
			mesh_inst.position += Vector3(0.0, 0.0, -aabb.position.z)
	third_person_hand_item_root.add_child(node)

func _build_third_person_fishing_rod() -> void:
	# Carrying always uses this assembly. Fishing temporarily supplies its
	# authored overlay; loading those clips must not change later carry poses.
	var node := _load_external_node3d(ROD_MODEL_PATH)
	if node == null:
		return
	node.name = "ThirdPersonFishingRod"
	node.rotation_degrees = Vector3(0, 90, 0)
	node.scale = Vector3.ONE * 1.0
	node.position = Vector3.ZERO
	third_person_hand_item_root.add_child(node)
	# CUERO2 is the leather handle, behind the reel. Anchor its measured
	# centre rather than an extremity of the pole or the reel's wide AABB.
	var handle := node.find_child("CUERO2*", true, false) as MeshInstance3D
	if handle != null:
		var handle_center := node.to_local(handle.to_global(handle.get_aabb().get_center()))
		node.position = -(node.basis * handle_center)
		return
	# The rod is a multi-part model (reel, cork grip, blank, guides, line...).
	# Shifting each mesh individually by its own local AABB (like the axe/knife
	# helpers do for single-piece models) tears the parts apart. Instead compute
	# ONE combined AABB for the whole assembly (in the node's own local space)
	# and rigidly offset the root so the grip end (minimum local X — the cork
	# handle/reel end) sits at the hand socket origin.
	var acc := {"aabb": AABB(), "has": false}
	_collect_rod_local_aabb(node, node.transform.affine_inverse(), acc)
	if acc["has"]:
		var combined: AABB = acc["aabb"]
		var grip_local := Vector3(combined.position.x, combined.position.y + combined.size.y * 0.5, combined.position.z + combined.size.z * 0.5)
		node.position = -(node.transform.basis * grip_local)

func _collect_rod_local_aabb(node: Node, xform: Transform3D, acc: Dictionary) -> void:
	if node is Node3D:
		xform = xform * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mesh_aabb: AABB = (node as MeshInstance3D).mesh.get_aabb()
		var local_aabb: AABB = xform * mesh_aabb
		if not acc["has"]:
			acc["aabb"] = local_aabb
			acc["has"] = true
		else:
			acc["aabb"] = (acc["aabb"] as AABB).merge(local_aabb)
	for c in node.get_children():
		_collect_rod_local_aabb(c, xform, acc)

func _collect_meshes_recursive(root: Node, result: Array) -> void:
	if root is MeshInstance3D:
		result.append(root)
	for child in root.get_children():
		_collect_meshes_recursive(child, result)

# Pack genérico (caja marrón pequeña) para objetos sin modelo 3P específico
func _build_third_person_pack() -> void:
	_add_held_box(third_person_hand_item_root, "ThirdPersonPack",
		Vector3(0.08, 0.05, 0.12), Vector3(0.0, 0.0, -0.08),
		Color(0.5, 0.35, 0.18), Vector3.ZERO)

func _add_held_box(parent: Node, node_name: String, size: Vector3, pos: Vector3, color: Color, rot: Vector3) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = node_name
	mesh_instance.position = pos
	mesh_instance.rotation_degrees = rot
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh_instance.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	mesh_instance.material_override = material
	parent.add_child(mesh_instance)
	return mesh_instance

func _add_held_cylinder(parent: Node, node_name: String, radius: float, height: float, pos: Vector3, color: Color, rot: Vector3) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = node_name
	mesh_instance.position = pos
	mesh_instance.rotation_degrees = rot
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 12
	mesh_instance.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	mesh_instance.material_override = material
	parent.add_child(mesh_instance)
	return mesh_instance

func _add_held_sphere(parent: Node, node_name: String, scale_value: Vector3, pos: Vector3, color: Color, rot: Vector3) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = node_name
	mesh_instance.position = pos
	mesh_instance.rotation_degrees = rot
	mesh_instance.scale = scale_value
	var mesh := SphereMesh.new()
	mesh.radius = 1.0
	mesh.height = 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	mesh_instance.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	mesh_instance.material_override = material
	parent.add_child(mesh_instance)
	return mesh_instance

func _debug_collect_aabb(node: Node, base_xform: Transform3D, out_aabb: Array) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mesh_aabb: AABB = (node as MeshInstance3D).mesh.get_aabb()
		var xform: Transform3D = base_xform * (node as Node3D).transform
		var world_aabb: AABB = xform * mesh_aabb
		if out_aabb.is_empty():
			out_aabb.append(world_aabb)
		else:
			out_aabb[0] = (out_aabb[0] as AABB).merge(world_aabb)
	for child in node.get_children():
		var next_xform := base_xform
		if node is Node3D:
			next_xform = base_xform * (node as Node3D).transform
		_debug_collect_aabb(child, next_xform, out_aabb)

func _try_add_model_to_parent(parent: Node, path: String, node_name: String, pos: Vector3, rot: Vector3, scale_value: Vector3) -> bool:
	if parent == null:
		return false
	var node := _load_external_node3d(path)
	if node == null:
		return false
	node.name = node_name
	if node_name == "ThirdPersonDrinkBottleLeft":
		var aabb_result: Array = []
		_debug_collect_aabb(node, Transform3D.IDENTITY, aabb_result)
		if not aabb_result.is_empty():
			pass
	node.position = pos
	node.rotation_degrees = rot
	node.scale = scale_value
	parent.add_child(node)
	return true

func _apply_view_mode() -> void:
	if third_person_model != null:
		third_person_model.visible = true
	if body_mesh != null:
		body_mesh.visible = third_person_model == null
	if camera != null:
		camera.position = THIRD_PERSON_CAMERA_POS
		_pitch = deg_to_rad(-8.0)
		camera.rotation.x = _pitch
		camera.rotation.z = 0.0
		camera.fov = _camera_fov

func _constrain_camera_to_shelter() -> void:
	var world := get_parent()
	if camera != null and world != null and world.has_method("constrain_shelter_camera"):
		camera.global_position = world.constrain_shelter_camera(global_position, camera.global_position)

func _house_camera(debug_view := false) -> void:
	if is_instance_valid(rowing_boat) or third_person_model == null:
		return
	# The normal boom puts the lens above the beams, looking through the
	# player's back. Use the same close view as in a narrow boat cabin.
	var site = get_parent().get("construction")
	var close: bool = not debug_view and not _is_aiming and is_instance_valid(site) and site.rules.under_house_roof(global_position)
	if close:
		var height := .45 if is_prone else (.92 if is_sitting else (1.15 if is_crouching else 1.65))
		camera.position = Vector3.UP*height
	_hide_for_deck_camera(close)

func _update_walk_motion(delta: float, movement_amount: float) -> void:
	if camera == null:
		return
	var _debug_cam_active := _frontal_camera or _side_camera or _left_camera or _rear_camera or _top_camera
	var moving := movement_amount > 0.05 and is_on_floor()
	var target_intensity: float = 1.0 if moving else 0.0
	if is_sprinting:
		target_intensity = 1.35
	elif is_crouching:
		target_intensity = 0.55 if moving else 0.0
	_walk_intensity = lerp(_walk_intensity, target_intensity, delta * 8.0)
	if moving:
		var step_speed: float = 11.5 if is_sprinting else (4.4 if is_crouching else 7.2)
		_walk_bob += delta * step_speed
	else:
		_walk_bob = lerp(_walk_bob, 0.0, delta * 4.0)
	var base_height: float = 1.0 if is_crouching else 1.65
	var vertical_bob: float = abs(sin(_walk_bob)) * 0.055 * _walk_intensity
	var side_bob: float = sin(_walk_bob * 0.5) * 0.028 * _walk_intensity
	var roll: float = sin(_walk_bob) * deg_to_rad(0.75) * _walk_intensity
	_update_water_sink(delta)
	var target_position := Vector3(side_bob, base_height + vertical_bob, 0.0)
	var third_height := (1.55 if is_crouching else THIRD_PERSON_CAMERA_POS.y) + vertical_bob * 0.45
	var desired_z := THIRD_PERSON_CAMERA_POS.z

	# Camera collision: throttled to 10/s, caches exclude array
	_cam_collision_timer += delta
	if _cam_collision_timer >= 0.1:
		_cam_collision_timer = 0.0
		var space_state := get_world_3d().direct_space_state
		if space_state != null:
			if _cam_ray_exclude_dirty:
				_cam_ray_exclude = [self.get_rid()]
				_cam_ray_exclude_dirty = false
			var camera_origin := global_position + Vector3(0, third_height, 0)
			var camera_target := camera_origin + global_transform.basis.z * desired_z
			var query := PhysicsRayQueryParameters3D.create(camera_origin, camera_target)
			query.collide_with_bodies = true
			query.collide_with_areas = false
			query.exclude = _cam_ray_exclude
			var hit := space_state.intersect_ray(query)
			if not hit.is_empty():
				var hit_point: Vector3 = hit["position"]
				var hit_distance := camera_origin.distance_to(hit_point)
				_cached_cam_z = max(hit_distance - 0.3, 1.0)
			else:
				_cached_cam_z = desired_z
			if global_position.x <= GameConst.WEST_SEAM and _cached_cam_z > 1.0:
				# A steep bank behind the player can hide the shore from the
				# reticle even when the horizontal camera boom clears the hill.
				query.from = global_position + Vector3.UP * GameConst.WATERLINE_CLEARANCE
				query.to = camera_target - Vector3.UP * .25
				hit = space_state.intersect_ray(query)
				if not hit.is_empty():
					var along := (Vector3(hit.position) - query.from).dot(global_basis.z)
					_cached_cam_z = clampf(along - .3, 1.0, _cached_cam_z)
	desired_z = _cached_cam_z if _cached_cam_z > 0.0 else desired_z
	
	target_position = Vector3(side_bob * 0.45, third_height, desired_z)
	target_position.y += _water_sink
	if _is_aiming:
		# First-person eye position looking down the rifle barrel.
		# Height adapts to stance.
		var aim_height: float = 1.65
		if is_crouching:
			aim_height = 1.15
		elif is_prone:
			aim_height = 0.45
		aim_height += vertical_bob * 0.2
		# Slight lateral offset to align with rifle scope (right eye)
		var aim_side: float = 0.12
		# Add breathing lateral sway
		var breath_sway_x: float = 0.0
		var breath_sway_y: float = 0.0
		var fatigue_mult := 1.0
		if stats != null:
			fatigue_mult = 1.0 + (1.0 - clamp(stats.energy / 100.0, 0.0, 1.0)) * 1.5
		var pos_stance_mult := 0.12 if is_prone else (0.28 if (is_crouching or is_sitting) else 1.0)
		var pos_rifle_mult := 1.0 if _held_is_m4() else 0.35
		if not is_moving:
			breath_sway_x = sin(_breath_timer * 0.8) * 0.02 * fatigue_mult * pos_stance_mult * pos_rifle_mult
			breath_sway_y = sin(_breath_timer * 1.2) * 0.015 * fatigue_mult * pos_stance_mult * pos_rifle_mult
			if _breath_hold_active:
				breath_sway_x = 0.0
				breath_sway_y = 0.0
		else:
			# Weapon sway when moving while aiming: more intense bob
			var move_sway: float = 0.02 * _walk_intensity * pos_stance_mult * pos_rifle_mult
			breath_sway_x = sin(_walk_bob * 0.5) * move_sway
			breath_sway_y = abs(sin(_walk_bob)) * move_sway * 0.7
			if not is_on_floor():
				breath_sway_x *= 2.0
				breath_sway_y *= 2.0
		# Position the camera: first-person eye level for scoped rifles,
		# or third-person over-the-shoulder archer view for bows/throwables
		# so the player clearly sees the bow draw animation and arrow.
		if _has_bow_equipped() or _has_throwable_weapon_equipped():
			var bow_cam_z := minf(desired_z, 1.42)
			var base_pivot_y := 1.15 if is_crouching else 1.68
			if is_instance_valid(_hand_skeleton) and _spine_bone_idx >= 0:
				var live_spine_y := (_hand_skeleton.global_transform * _hand_skeleton.get_bone_global_pose(_spine_bone_idx).origin).y - global_position.y
				if is_finite(live_spine_y) and live_spine_y > 0.4:
					base_pivot_y = clampf(live_spine_y, 0.75, 1.85)
			var pivot_y := base_pivot_y + breath_sway_y + _water_sink
			var side_x := 0.56 if _has_bow_equipped() else 0.46
			var shoulder_pivot := Vector3(side_x + breath_sway_x, pivot_y, 0.0)
			var orbit_pitch := clampf(_pitch, deg_to_rad(-65.0), deg_to_rad(65.0))
			var boom_offset := Vector3(0.0, 0.52 if _has_bow_equipped() else 0.48, bow_cam_z).rotated(Vector3.RIGHT, orbit_pitch)
			target_position = shoulder_pivot + boom_offset
			target_position.y = maxf(target_position.y, 0.28 + _water_sink)
		else:
			target_position = Vector3(aim_side + breath_sway_x, aim_height + breath_sway_y + _water_sink, 0.15)
		if not _debug_cam_active:
			camera.position = camera.position.lerp(target_position, delta * 18.0)
			# Use _pitch for vertical aim control (mouse up/down)
			# Breath sway adds small offsets to pitch only (yaw handled by body rotation)
			camera.rotation.x = _pitch + _recoil_pitch + _breath_pitch_offset
			# Small lateral sway via rotation.y (offset from body, not absolute)
			camera.rotation.y = _recoil_yaw + _breath_yaw_offset * 0.5
	else:
		if not _debug_cam_active:
			camera.position = camera.position.lerp(target_position, delta * 10.0)
			camera.rotation.x = _pitch + _recoil_pitch + _breath_pitch_offset
			camera.rotation.y = _recoil_yaw
	if not _debug_cam_active:
		camera.rotation.z = lerp_angle(camera.rotation.z, roll, delta * 8.0)
	if not _debug_cam_active:
		_constrain_camera_to_shelter()
	_house_camera(_debug_cam_active)
	_update_third_person_animation(moving, delta)

#endregion


#region ANIMACIÓN TERCERA PERSONA (PlayerAnimation)
var _cached_foot_bones: Array[int] = []
var _cached_hip_bone: int = -1
var _cached_bones_skel: Skeleton3D = null

func _align_road_footing() -> void:
	if is_dead or is_jumping or is_in_water or is_sitting or is_prone or is_sleeping \
			or is_instance_valid(rowing_boat) or is_climbing_ladder or _stairs_grace > 0.0 \
			or (not is_puppet and not is_on_floor()) or not is_instance_valid(_anim_skel_cache):
		return
	if is_puppet:
		var clip := _puppet_anim.to_lower()
		if clip.contains("swim") or clip.contains("stair") or clip.contains("ladder") or clip.contains("jump") \
				or clip.contains("prone") or clip.contains("sit") or clip.contains("sleep") or _puppet_anim == third_person_ladder_animation:
			return
	var world := get_parent()
	if not is_instance_valid(world) or not world.has_method("_paved_support"):
		return
	var support: Vector4 = world._paved_support(global_position)
	if support.w > 0:
		if _road_footing == null:
			_road_footing = RoadFooting.new()
		_road_footing.align(self, _anim_skel_cache, support)

func _compute_skeleton_ground_target_y(bob: float = 0.0) -> float:
	var target_y := third_person_ground_offset + bob + _water_sink
	if third_person_model == null:
		return target_y
	if _anim_skel_dirty or _anim_skel_cache == null or not is_instance_valid(_anim_skel_cache):
		_anim_skel_cache = _find_skeleton(third_person_model)
		_anim_skel_dirty = false
	var skel := _anim_skel_cache
	if skel == null:
		return target_y
	if _cached_bones_skel != skel:
		_cached_bones_skel = skel
		_cached_foot_bones.clear()
		_cached_hip_bone = -1
		for i in range(skel.get_bone_count()):
			var bn := skel.get_bone_name(i)
			if _cached_hip_bone < 0 and (bn.find("Hips") >= 0 or bn.find("Pelvis") >= 0 or bn.find("Spine") >= 0):
				_cached_hip_bone = i
			if bn.find("Foot") >= 0 or bn.find("Toe") >= 0:
				_cached_foot_bones.append(i)
	var cur_anim: String = third_person_animation_player.current_animation if third_person_animation_player != null else ""
	var swim_clip := _motion("swim")
	if not swim_clip.is_empty() and cur_anim == swim_clip:
		# Nadando, el "suelo" es la lamina: el cuerpo horizontal queda con la
		# cadera algo sumergida y hombros/cabeza rompiendo la superficie.
		return _swim_surface_y() - SWIM_BODY_DRAFT - global_position.y
	if cur_anim != _prev_anim_name or _bone_update_pending:
		_restore_aim_pitch_pose(skel)
		skel.force_update_all_bone_transforms()
		_prev_anim_name = cur_anim
		_bone_update_pending = false
	var sitting_or_sleeping_clip := (not cur_anim.is_empty() and (cur_anim == third_person_sit_animation or cur_anim == third_person_sleep_animation))
	if ((is_prone or is_sitting or is_sleeping) and third_person_action_timer <= 0.0 and not is_crouching) or sitting_or_sleeping_clip:
		if _cached_hip_bone >= 0:
			var bone_world := skel.global_transform * skel.get_bone_global_pose(_cached_hip_bone).origin
			var hip_model_y := bone_world.y - third_person_model.global_position.y
			var has_rifle := _has_rifle_equipped()
			var sit_pose := is_sitting or (not cur_anim.is_empty() and cur_anim == third_person_sit_animation)
			var target_hip_ground_y := (0.85 if has_rifle else 0.25) if sit_pose else (0.2 if has_rifle else 0.15)
			target_y = target_hip_ground_y - hip_model_y + _water_sink
	else:
		var min_foot_model_y := 1000000.0
		for bi in _cached_foot_bones:
			var bone_world := skel.global_transform * skel.get_bone_global_pose(bi).origin
			var foot_offset_y := bone_world.y - third_person_model.global_position.y
			if foot_offset_y < min_foot_model_y:
				min_foot_model_y = foot_offset_y
		if min_foot_model_y < 999999.0:
			target_y = 0.025 - min_foot_model_y + bob + _water_sink
	return target_y

func _update_puppet_ground_alignment(delta: float) -> void:
	if _puppet_anim == HOUSE_SLEEP or (is_instance_valid(rowing_boat) and not _boat_standing):
		return
	var character: Node3D = third_person_model if third_person_model != null else body_mesh
	if character == null:
		return
	var target_y := _compute_skeleton_ground_target_y(0.0)
	character.position = character.position.lerp(Vector3(0.0, target_y, 0.0), minf(1.0, delta * 14.0))

func _update_third_person_animation(moving: bool, delta: float) -> void:
	var climbing_ladder := _update_ladder_motion(moving, delta)
	var climbing_stairs := false if climbing_ladder else _update_stair_motion(moving, delta)
	if is_instance_valid(rowing_boat) and not _boat_standing:
		return
	var character: Node3D = third_person_model if third_person_model != null else body_mesh
	if character == null:
		return
	var cosmetic_motion := _tick_cosmetic_rifle_motion(moving, delta, climbing_ladder or climbing_stairs)
	# Defensive guard: if a one-shot fishing animation is playing without an
	# active action timer, stop it immediately and clear the action state.
	# This prevents the fish start/end/cast animation from ever looping or
	# playing automatically at game start.
	if third_person_animation_player != null and third_person_action_timer <= 0.0:
		var cur := third_person_animation_player.current_animation
		if cur == _rod_fish_start_animation or cur == _rod_fish_end_animation or cur == _rod_cast_animation:
			third_person_animation_player.stop()
			third_person_animation_player.speed_scale = 1.0
			_rod_action_speed_scale = 1.0
			third_person_action_animation = ""
			third_person_action_start_offset = 0.0
			_rod_socket_active = false
	var base_rotation := Vector3(0.0, 180.0, 0.0) if character == third_person_model else Vector3.ZERO
	var bob: float = abs(sin(_walk_bob)) * (0.02 if _is_aiming else 0.08) * _walk_intensity if moving else 0.0
	var sway: float = sin(_walk_bob) * (0.6 if _is_aiming else 4.5) * _walk_intensity if moving else 0.0
	var target_y := _compute_skeleton_ground_target_y(bob)
	character.position = character.position.lerp(Vector3(0.0, target_y, 0.0), delta * 10.0)
	character.rotation_degrees = character.rotation_degrees.lerp(base_rotation + Vector3(0.0, 0.0, sway), delta * 9.0)
	if third_person_animation_player != null:
		if climbing_ladder and not _forced_hit_reaction_active() and not third_person_ladder_animation.is_empty():
			if third_person_animation_player.current_animation != third_person_ladder_animation:
				third_person_animation_player.play(third_person_ladder_animation, 0.12)
			_loop_third_person_animation(third_person_ladder_animation)
			third_person_animation_player.speed_scale = 1.15 if moving else 0.0
			return
		if is_jumping and not _forced_hit_reaction_active() and not third_person_jump_animation.is_empty():
			_jump_animation_timer = max(0.0, _jump_animation_timer - delta)
			var jump_clip := third_person_jump_animation
			if _has_rifle_equipped():
				jump_clip = _motion("jump_up" if _jump_animation_timer > 1.2 - RIFLE_JUMP_UP_TIME else "jump_air", jump_clip)
			if third_person_animation_player.current_animation != jump_clip:
				third_person_animation_player.play(jump_clip, 0.06)
			third_person_animation_player.speed_scale = _cosmetic_rifle_speed(jump_clip)
			return
		if _is_falling_from_height and not is_jumping and not _forced_hit_reaction_active() and not third_person_jump_down_animation.is_empty():
			var fall_dist := _max_fall_height - global_position.y
			if fall_dist > 0.2:
				var falling_clip := _motion("jump_air", third_person_jump_down_animation) if _has_rifle_equipped() else third_person_jump_down_animation
				if third_person_animation_player.current_animation != falling_clip:
					third_person_animation_player.play(falling_clip, 0.1)
				third_person_animation_player.speed_scale = 1.0
				return
		var throw_aim_walking := (_throw_aim_hold or _throw_charging or (_has_throwable_weapon_equipped() and _is_aiming)) and moving and not _bow_aim_walk_animation.is_empty()
		var rifle_fire_walking := moving and _is_rifle_fire_clip(third_person_action_animation)
		if rifle_fire_walking:
			third_person_action_timer = maxf(0.0, third_person_action_timer - delta)
		var hit_flinch_walking := moving and (third_person_action_animation == third_person_hit_animation or third_person_action_animation == third_person_shot_animation)
		if hit_flinch_walking and not _forced_hit_reaction_active():
			third_person_action_timer = 0.0
			third_person_action_animation = ""
		if third_person_action_timer > 0.0 and not third_person_action_animation.is_empty() and not throw_aim_walking and not rifle_fire_walking:
			third_person_action_timer = max(0.0, third_person_action_timer - delta)
			if third_person_animation_player.current_animation != third_person_action_animation:
				third_person_animation_player.play(third_person_action_animation, 0.08)
				if _throw_aim_hold and _throw_aim_frozen:
					third_person_animation_player.seek(THROW_ANIM_FREEZE_TIME, true)
				elif third_person_action_start_offset > 0.0:
					third_person_animation_player.seek(third_person_action_start_offset, true)
			if third_person_action_animation == _rod_fish_start_animation or third_person_action_animation == _rod_fish_end_animation or third_person_action_animation == _rod_cast_animation:
				third_person_animation_player.speed_scale = _rod_action_speed_scale
			elif _throw_aim_hold and _throw_aim_frozen:
				third_person_animation_player.speed_scale = 0.0
			elif _throw_charging:
				# Lanzamiento cargado: 1.0 los primeros 0.4s, luego congelar
				if _throw_charge_time < THROW_ANIM_FREEZE_TIME:
					third_person_animation_player.speed_scale = 1.0
				else:
					third_person_animation_player.speed_scale = 0.0
			elif third_person_action_animation == third_person_eat_animation:
				third_person_animation_player.speed_scale = EAT_GESTURE_SPEED
			elif third_person_action_animation == _motion("throw_object"):
				third_person_animation_player.speed_scale = 1.0
			elif third_person_action_animation == third_person_attack_animation:
				third_person_animation_player.speed_scale = 1.45
			elif third_person_action_animation == third_person_punch_animation:
				third_person_animation_player.speed_scale = 1.65
			elif _is_rifle_reload_clip(third_person_action_animation):
				third_person_animation_player.speed_scale = _rifle_reload_speed(third_person_action_animation)
			else:
				third_person_animation_player.speed_scale = 1.0
			return
		elif third_person_action_timer <= 0.0:
			if not _consumption_pending and is_instance_valid(_drink_hand_root) and _drink_hand_root.get_child_count() > 0:
				_clear_third_person_drink_bottle_left_hand()
			if _is_fishing and _has_fishing_rod and not _rod_idle_animation.is_empty():
				_is_fishing_idle = true
			_rod_socket_active = false
			_rod_action_speed_scale = 1.0
			third_person_action_animation = ""
			third_person_action_start_offset = 0.0
			_is_firing = false
		if _boat_push_active():
			var push_clip := _motion("push")
			if not push_clip.is_empty():
				if third_person_animation_player.current_animation != push_clip or not third_person_animation_player.is_playing():
					third_person_animation_player.play(push_clip, 0.12)
				third_person_animation_player.speed_scale = 1.0
				return
		if _is_swimming:
			var swim_clip := _motion("swim")
			if not swim_clip.is_empty():
				if third_person_animation_player.current_animation != swim_clip or not third_person_animation_player.is_playing():
					third_person_animation_player.play(swim_clip, 0.18)
				third_person_animation_player.speed_scale = 1.0 if moving else 0.75
				_turn_input = lerp(_turn_input, 0.0, delta * 7.0)
				return
		if not cosmetic_motion.is_empty():
			if third_person_animation_player.current_animation != cosmetic_motion:
				third_person_animation_player.play(cosmetic_motion, 0.06)
			third_person_animation_player.speed_scale = _cosmetic_rifle_speed(cosmetic_motion)
			return
		if is_prone and third_person_action_timer <= 0.0:
			var prone_anim := _rifle_prone_animation
			if _has_rifle_equipped() and not _rifle_prone_animation.is_empty():
				prone_anim = _rifle_prone_animation
			elif _has_rifle_equipped() and not _rifle_aim_idle_animation.is_empty():
				prone_anim = _rifle_aim_idle_animation
			if _has_rifle_equipped() and absf(_turn_input) > 2.0:
				prone_anim = _motion("prone_turn_left" if _turn_input < 0.0 else "prone_turn_right", prone_anim)
			_turn_input = lerp(_turn_input, 0.0, delta * 7.0)
			if not prone_anim.is_empty():
				if third_person_animation_player.current_animation != prone_anim:
					third_person_animation_player.play(prone_anim, 0.1)
				third_person_animation_player.speed_scale = 1.0
				return
		if is_sitting and third_person_action_timer <= 0.0:
			var sit_anim := third_person_sit_animation
			if _has_rifle_equipped():
				if not _rifle_sit_animation.is_empty():
					sit_anim = _rifle_sit_animation
				elif not _rifle_aim_idle_animation.is_empty():
					sit_anim = _rifle_aim_idle_animation
			if not sit_anim.is_empty():
				if third_person_animation_player.current_animation != sit_anim:
					third_person_animation_player.play(sit_anim, 0.1)
				third_person_animation_player.speed_scale = 1.0
				return
		var target_animation := ""
		# Solo activar la pose lenta de agonía en salud crítica real (<= 20 HP) y
		# sin bloquear nunca el sprint; antes se activaba con cualquier sangrado
		# desde el primer mordisco de lobo/oso, dejando al personaje a cámara lenta.
		var low_health: bool = stats != null and (stats.health <= 20.0 or stats.sick) and not is_sprinting and not third_person_low_health_animation.is_empty()
		# Update rifle equipped state: _rifle_in_hands is set by _sync_third_person_equipment
		_has_rifle = _rifle_in_hands
		# Torch locomotion: use torch-specific animations when holding torch
		if _torch_in_hands and not _has_rifle and not is_sitting and not is_prone:
			if moving:
				if is_sprinting and not _torch_run_animation.is_empty():
					target_animation = _torch_run_animation
				elif is_crouching:
					if not _torch_crouch_walk_animation.is_empty():
						target_animation = _torch_crouch_walk_animation
					elif not _torch_walk_animation.is_empty():
						target_animation = _torch_walk_animation
					else:
						target_animation = third_person_walk_animation
				elif not _torch_walk_animation.is_empty():
					target_animation = _torch_walk_animation
				else:
					target_animation = third_person_walk_animation
			elif _turn_input < -2.0:
				if is_crouching and not _torch_crouch_turn_left_animation.is_empty():
					target_animation = _torch_crouch_turn_left_animation
				elif not _torch_turn_left_animation.is_empty():
					target_animation = _torch_turn_left_animation
			elif _turn_input > 2.0:
				if is_crouching and not _torch_crouch_turn_right_animation.is_empty():
					target_animation = _torch_crouch_turn_right_animation
				elif not _torch_turn_right_animation.is_empty():
					target_animation = _torch_turn_right_animation
			elif is_crouching:
				if not _torch_crouch_idle_animation.is_empty():
					target_animation = _torch_crouch_idle_animation
				elif not _torch_idle_animation.is_empty():
					target_animation = _torch_idle_animation
			elif not _torch_idle_animation.is_empty():
				target_animation = _torch_idle_animation
			if not target_animation.is_empty():
				if third_person_animation_player.current_animation != target_animation:
					third_person_animation_player.play(target_animation, 0.15)
				elif not third_person_animation_player.is_playing():
					third_person_animation_player.play(target_animation, 0.15)
				third_person_animation_player.speed_scale = 1.0 if is_sprinting else (0.55 if is_crouching else 1.0)
				_turn_input = lerp(_turn_input, 0.0, delta * 7.0)
				return
		# Fishing rod locomotion: use rod-specific animations when holding fishing rod
		if _has_fishing_rod and not _has_rifle and not is_sitting and not is_prone:
			if moving:
				_is_fishing_idle = false
			if _is_fishing_idle and not _rod_idle_animation.is_empty():
				target_animation = _rod_idle_animation
			elif moving and not _rod_walk_animation.is_empty():
				target_animation = _rod_walk_animation
			if not target_animation.is_empty():
				if third_person_animation_player.current_animation != target_animation:
					third_person_animation_player.play(target_animation, 0.15)
				elif not third_person_animation_player.is_playing():
					third_person_animation_player.play(target_animation, 0.15)
				third_person_animation_player.speed_scale = 1.0
				_turn_input = lerp(_turn_input, 0.0, delta * 7.0)
				return
			# No rod-specific animation available — fall through to normal locomotion
		if _has_rifle:
			var rifle_motion := _pick_rifle_motion(moving)
			if not rifle_motion.is_empty():
				if third_person_animation_player.current_animation != rifle_motion or not third_person_animation_player.is_playing():
					third_person_animation_player.play(rifle_motion, 0.15)
				third_person_animation_player.speed_scale = 0.55 if is_crouching else 1.0
				_turn_input = lerp(_turn_input, 0.0, delta * 7.0)
				_update_rifle_visuals(0.0)
				return
		if _has_rifle and not _is_aiming and not is_sprinting:
			# Rifle locomotion: use rifle-specific animations
			if moving:
				if is_crouching and not third_person_sneak_walk_animation.is_empty():
					target_animation = third_person_sneak_walk_animation
				elif is_crouching:
					target_animation = third_person_sneak_animation
				else:
					# Paso lateral tambien sin apuntar: el cuerpo mantiene el
					# rumbo de la camara y A/D produce desplazamiento lateral.
					target_animation = _pick_rifle_strafe_animation()
					if target_animation.is_empty():
						if not _rifle_walk_animation.is_empty():
							target_animation = _rifle_walk_animation
						else:
							target_animation = third_person_walk_animation
			elif is_crouching and not _rifle_sit_animation.is_empty():
				target_animation = _rifle_sit_animation
			elif is_crouching and not third_person_sneak_animation.is_empty():
				target_animation = third_person_sneak_animation
			elif _turn_input < -2.0 and not _rifle_left_turn_animation.is_empty():
				target_animation = _rifle_left_turn_animation
			elif _turn_input > 2.0 and not _rifle_right_turn_animation.is_empty():
				target_animation = _rifle_right_turn_animation
			elif _m4_camera_ready() and not _rifle_aim_idle_animation.is_empty():
				target_animation = _rifle_aim_idle_animation
			elif not _rifle_idle_animation.is_empty():
				target_animation = _rifle_idle_animation
			elif third_person_has_real_idle:
				target_animation = third_person_idle_animation
		elif _has_rifle and _is_aiming:
			# Aiming with rifle: use aim idle when stationary, strafe/walk when moving
			if moving:
				target_animation = _pick_rifle_strafe_animation()
				if target_animation.is_empty():
					if not _rifle_walk_animation.is_empty():
						target_animation = _rifle_walk_animation
					else:
						target_animation = third_person_walk_animation
			elif _turn_input < -2.0 and not _rifle_left_turn_animation.is_empty():
				target_animation = _rifle_left_turn_animation
			elif _turn_input > 2.0 and not _rifle_right_turn_animation.is_empty():
				target_animation = _rifle_right_turn_animation
			elif not _rifle_aim_idle_animation.is_empty():
				target_animation = _rifle_aim_idle_animation
			elif not _rifle_idle_animation.is_empty():
				target_animation = _rifle_idle_animation
			elif third_person_has_real_idle:
				target_animation = third_person_idle_animation
		elif _has_bow_equipped() and (_is_aiming or _throw_charging) and not _bow_aim_idle_animation.is_empty():
			if moving and not _bow_aim_walk_animation.is_empty():
				target_animation = _bow_aim_walk_animation
			else:
				target_animation = _bow_aim_idle_animation
		elif moving:
			if low_health:
				target_animation = third_person_low_health_animation
			elif is_sprinting:
				if _has_rifle and not _rifle_run_animation.is_empty():
					target_animation = _rifle_run_animation
				else:
					target_animation = third_person_run_animation
			elif is_crouching and not third_person_sneak_walk_animation.is_empty():
				target_animation = third_person_sneak_walk_animation
			elif is_crouching:
				target_animation = third_person_sneak_animation
			else:
				target_animation = third_person_walk_animation
		elif _turn_input < -2.0 and not third_person_left_turn_animation.is_empty():
			if _is_aiming and not _rifle_left_turn_animation.is_empty():
				target_animation = _rifle_left_turn_animation
			else:
				target_animation = third_person_left_turn_animation
		elif _turn_input > 2.0 and not third_person_right_turn_animation.is_empty():
			if _is_aiming and not _rifle_right_turn_animation.is_empty():
				target_animation = _rifle_right_turn_animation
			else:
				target_animation = third_person_right_turn_animation
		elif is_crouching and not third_person_sneak_animation.is_empty():
			target_animation = third_person_sneak_animation
		elif is_crouching and _has_rifle and not _rifle_idle_animation.is_empty():
			target_animation = _rifle_idle_animation
		elif low_health:
			target_animation = _motion("injured_idle", third_person_low_health_animation)
		elif third_person_has_real_idle:
			target_animation = third_person_idle_animation
		else:
			if third_person_animation_player.is_playing():
				third_person_animation_player.stop()
				if not third_person_walk_animation.is_empty():
					third_person_animation_player.play(third_person_walk_animation)
					third_person_animation_player.seek(0.0, true)
					third_person_animation_player.stop()
			return
		if climbing_stairs and not third_person_stairs_animation.is_empty() and not _has_rifle and not _torch_in_hands and not _has_fishing_rod:
			target_animation = third_person_stairs_animation
		if _has_rifle and target_animation != _last_rifle_animation_debug:
			_last_rifle_animation_debug = target_animation
		if not target_animation.is_empty() and third_person_animation_player.current_animation != target_animation:
			third_person_animation_player.play(target_animation, 0.15)
		elif not target_animation.is_empty() and not third_person_animation_player.is_playing():
			third_person_animation_player.play(target_animation, 0.15)
		_loop_third_person_animation(target_animation)
		if target_animation == third_person_low_health_animation:
			third_person_animation_player.speed_scale = 0.78 if moving else 0.58
		else:
			third_person_animation_player.speed_scale = 1.0 if is_sprinting else (0.55 if is_crouching else 1.0)
		_turn_input = lerp(_turn_input, 0.0, delta * 7.0)
		if _has_rifle:
			_update_rifle_visuals(0.0)
		return
	var limb_swing: float = sin(_walk_bob) * 32.0 * _walk_intensity if moving else 0.0
	if third_person_left_arm != null:
		third_person_left_arm.rotation_degrees = third_person_left_arm.rotation_degrees.lerp(Vector3(limb_swing, 0.0, -7.0), delta * 12.0)
	if third_person_right_arm != null:
		third_person_right_arm.rotation_degrees = third_person_right_arm.rotation_degrees.lerp(Vector3(-limb_swing, 0.0, 7.0), delta * 12.0)
	if third_person_left_leg != null:
		third_person_left_leg.rotation_degrees = third_person_left_leg.rotation_degrees.lerp(Vector3(-limb_swing * 0.85, 0.0, 0.0), delta * 12.0)
	if third_person_right_leg != null:
		third_person_right_leg.rotation_degrees = third_person_right_leg.rotation_degrees.lerp(Vector3(limb_swing * 0.85, 0.0, 0.0), delta * 12.0)

# Paso lateral con fusil: dominante cuando el eje lateral supera al frontal.
# Devuelve "" sin input lateral real (el cuerpo sigue a la camara, asi que A/D
# es strafe puro) o si el clip no esta cargado — el llamador cae a rifle_walk.
func _pick_rifle_strafe_animation() -> String:
	if is_puppet or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or get_tree().paused:
		return ""
	var move_vec := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if absf(move_vec.x) <= 0.5 or absf(move_vec.x) < absf(move_vec.y):
		return ""
	if move_vec.x < 0.0:
		return _rifle_strafe_left_animation
	return _rifle_strafe_right_animation

func _motion(role: String, fallback := "") -> String:
	return str(_motion_animations.get(role, fallback))

func _is_cosmetic_rifle_clip(clip: String) -> bool:
	return clip.begins_with("motion/") and (clip.contains("_to_") or clip in ["motion/jump_up", "motion/jump_land"])

func _cosmetic_rifle_speed(clip: String) -> float:
	if not _is_cosmetic_rifle_clip(clip) or third_person_animation_player == null:
		return 1.0
	var duration := RIFLE_POSTURE_MOTION_TIME
	if clip == "motion/jump_up": duration = RIFLE_JUMP_UP_TIME
	if clip == "motion/jump_land": duration = RIFLE_LAND_MOTION_TIME
	return third_person_animation_player.get_animation(clip).length / duration

func _tick_cosmetic_rifle_motion(moving: bool, delta: float, climbing := false) -> String:
	var posture := "prone" if is_prone else ("kneel" if is_sitting else ("crouch" if is_crouching else "stand"))
	var previous := _motion_posture
	_motion_posture = posture
	var was_active := _cosmetic_rifle_time > 0.0
	_cosmetic_rifle_time = maxf(0.0, _cosmetic_rifle_time - delta)
	var held_rifle := (_has_rifle or _is_rifle_item_name(_puppet_held)) if is_puppet else _has_rifle_equipped()
	var remote_tag := _puppet_anim.to_lower()
	var remote_action := is_puppet and (remote_tag.contains("reload") or remote_tag.contains("fire")
		or remote_tag.contains("hit") or remote_tag.contains("shot") or remote_tag.contains("eat")
		or remote_tag.contains("drink") or remote_tag.contains("throw") or remote_tag.contains("attack")
		or remote_tag.contains("punch") or remote_tag.contains("fish") or remote_tag.contains("gather")
		or remote_tag.contains("plant") or remote_tag.contains("dig") or remote_tag.contains("fruit"))
	if is_puppet:
		if _puppet_anim.begins_with("motion/"):
			remote_action = not CharacterMotions.is_locomotion(_puppet_anim.trim_prefix("motion/"))
		if third_person_animation_player != null:
			var current := third_person_animation_player.current_animation
			remote_action = remote_action or _is_rifle_reload_clip(current) or _is_rifle_fire_clip(current)
	if not held_rifle or moving or climbing or is_jumping or _is_falling_from_height \
			or is_sleeping or _is_aiming or third_person_action_timer > 0.0 or remote_action or _is_swimming:
		_cosmetic_rifle_time = 0.0
	elif not previous.is_empty() and previous != posture:
		var transition := _motion(previous + "_to_" + posture)
		_cosmetic_rifle_motion = ""
		_cosmetic_rifle_time = 0.0
		if not transition.is_empty():
			_cosmetic_rifle_motion = transition
			_cosmetic_rifle_time = RIFLE_POSTURE_MOTION_TIME
	if _cosmetic_rifle_time > 0.0:
		return _cosmetic_rifle_motion
	if was_active and is_puppet:
		_puppet_current_anim = ""
	_cosmetic_rifle_motion = ""
	return ""

func _is_rifle_reload_clip(clip: String) -> bool:
	return not clip.is_empty() and (clip == _rifle_reload_animation or clip.begins_with("motion/reload_")
		or clip == "rifle_motion/" + THIRD_PERSON_EXTERNAL_RIFLE_RELOAD_ANIMATION)

func _is_rifle_fire_clip(clip: String) -> bool:
	return not clip.is_empty() and (clip in [_rifle_fire_animation, _rifle_sit_fire_animation, _rifle_prone_fire_animation]
		or clip.begins_with("motion/fire_") or clip in ["external/" + THIRD_PERSON_EXTERNAL_RIFLE_FIRE_ANIMATION,
			"external/" + THIRD_PERSON_EXTERNAL_RIFLE_SIT_FIRE_ANIMATION, "external/" + THIRD_PERSON_EXTERNAL_RIFLE_PRONE_FIRE_ANIMATION])

func _pick_rifle_reload_animation() -> String:
	return _motion("reload_prone" if is_prone else ("reload_crouch" if is_crouching or is_sitting else "reload_stand"), _rifle_reload_animation)

func _rifle_reload_speed(clip: String) -> float:
	return third_person_animation_player.get_animation(clip).length / GameConst.GUN_RELOAD_TIME

func _pick_rifle_motion(moving: bool) -> String:
	if _motion_animations.is_empty() or is_sitting or is_prone:
		return ""
	if moving:
		var travel := _puppet_motion if is_puppet else velocity
		travel.y = 0.0
		var local_travel := global_basis.orthonormalized().inverse() * travel
		var family := "crouch_walk" if is_crouching else "walk"
		var running := _rifle_running()
		if running and not is_crouching and not _is_aiming:
			family = "run"
		return _motion(family + "_" + CharacterMotions.direction(local_travel))
	if absf(_turn_input) > 2.0:
		return _motion(("crouch_turn_" if is_crouching else "turn_") + ("left" if _turn_input < 0.0 else "right"))
	var aimed := _is_aiming or _m4_camera_ready()
	return _motion(("crouch_" if is_crouching else "stand_") + ("aim_idle" if aimed else "idle"))

func _remote_rifle_motion(tag: String) -> String:
	var holding_rifle := _has_rifle if _puppet_held.is_empty() else _is_rifle_item_name(_puppet_held)
	var lower := tag.to_lower()
	var resting_tag := lower in ["idle", "sneak", "sit", "prone"] or lower.ends_with("_idle") \
		or lower.ends_with("idleexternal") or lower.ends_with("riflesitexternal") or lower.ends_with("rifleproneexternal")
	if holding_rifle and resting_tag and _cosmetic_rifle_time > 0.0 and _puppet_motion.length_squared() <= 0.000001:
		return _cosmetic_rifle_motion
	if not holding_rifle or is_sitting or is_prone:
		return ""
	if _is_rifle_fire_clip(tag) and _puppet_motion.length_squared() > 0.000001:
		return _pick_rifle_motion(true)
	# Explicit actions (including injury, reload and transitions) retain priority.
	if lower.begins_with("motion/"):
		var role := lower.trim_prefix("motion/")
		if not (role.begins_with("walk_") or role.begins_with("run_") or role.begins_with("crouch_walk_")
				or role in ["stand_idle", "stand_aim_idle", "crouch_idle", "crouch_aim_idle",
					"turn_left", "turn_right", "crouch_turn_left", "crouch_turn_right"]):
			return ""
	if lower.contains("turn"):
		if lower.contains("left"):
			return _motion("crouch_turn_left" if is_crouching else "turn_left")
		if lower.contains("right"):
			return _motion("crouch_turn_right" if is_crouching else "turn_right")
		return ""
	var moving := lower.contains("walk") or lower.contains("run") or lower.contains("strafe") \
		or ((lower == "sneak" or lower.contains("idle")) and _puppet_motion.length_squared() > 0.000001)
	if moving or lower.contains("idle") or lower == "sneak":
		return _pick_rifle_motion(moving)
	return ""

func _loop_third_person_animation(animation_name: String) -> void:
	if third_person_animation_player == null or animation_name.is_empty():
		return
	if animation_name.begins_with(CharacterMotions.PREFIX) and not CharacterMotions.is_loop(animation_name.trim_prefix(CharacterMotions.PREFIX)):
		return
	# Never auto-restart one-shot action animations (fish start/end, cast)
	if animation_name == _rod_fish_start_animation or animation_name == _rod_fish_end_animation or animation_name == _rod_cast_animation:
		return
	var animation := third_person_animation_player.get_animation(animation_name)
	if animation == null:
		return
	if animation.loop_mode != Animation.LOOP_NONE:
		return
	var length := animation.length
	if length > 0.0 and third_person_animation_player.current_animation_position >= length - 0.05:
		third_person_animation_player.play(animation_name, 0.25)

func _boat_push_active() -> bool:
	return is_instance_valid(_pushing_boat) and _pushing_boat_timer > 0.0

func _clear_boat_push() -> void:
	_pushing_boat = null
	_pushing_boat_timer = 0.0
	_pushing_send_timer = 0.0
	_pushing_direction = Vector3.ZERO

func _update_boat_push(input_dir: Vector2, direction: Vector3, delta: float) -> void:
	_pushing_boat_timer = maxf(0.0, _pushing_boat_timer - delta)
	_pushing_send_timer = maxf(0.0, _pushing_send_timer - delta)
	if is_puppet or is_dead or is_sleeping or is_sitting or is_prone or _is_swimming \
			or input_dir.length_squared() < .04 or direction.length_squared() < .04 or get_held_item() != null:
		if _pushing_boat_timer <= 0.0:
			_clear_boat_push()
		return
	var move_dir := direction.normalized()
	var best_boat: Node3D = null
	var best_normal := Vector3.ZERO
	var best_alignment := 0.0
	for index in get_slide_collision_count():
		var hit := get_slide_collision(index)
		if hit == null:
			continue
		var body = hit.get_collider()
		if body == null or not body.has_method("accept_external_push"):
			continue
		var normal := hit.get_normal()
		normal.y = 0.0
		if normal.length_squared() < .0001:
			continue
		normal = normal.normalized()
		var alignment := move_dir.dot(-normal)
		if alignment > best_alignment:
			best_alignment = alignment
			best_boat = body
			best_normal = normal
	if best_boat == null or best_alignment < .34:
		if _pushing_boat_timer <= 0.0:
			_clear_boat_push()
		return
	_pushing_boat = best_boat
	_pushing_boat_timer = .18
	_pushing_direction = -best_normal
	var intensity := clampf(input_dir.length(), 0.0, 1.0) * clampf(best_alignment, 0.0, 1.0)
	if bool(best_boat.call("_authority")):
		best_boat.accept_external_push(int(best_boat.call("local_peer")), _pushing_direction, intensity, global_position)
	elif _pushing_send_timer <= 0.0:
		_pushing_send_timer = .1
		var main := get_tree().current_scene
		if main != null and main.get("net") != null and main.net.has_method("rowboat_push"):
			main.net.rowboat_push.rpc_id(1, str(best_boat.get("boat_id")), _pushing_direction, intensity)

func _nearby_rowboat() -> Node3D:
	var main := get_tree().current_scene
	if main == null or is_dead or is_sleeping or is_instance_valid(rowing_boat) or _overboard_velocity.is_finite():
		return null
	var boats := [main.get("lake_rowboat")]
	for fleet in [main.get("helicopters"), main.get("ground_vehicles")]:
		if fleet is Dictionary:
			boats.append_array(fleet.values())
	var east = main.get("east_boats")
	if east is Dictionary:
		boats.append_array(east.values())
	elif is_instance_valid(main.get("east_rowboat")):
		boats.append(main.get("east_rowboat"))
	var best: Node3D = null
	var best_distance := INF
	for boat in boats:
		if is_instance_valid(boat) and boat.can_board_from(global_position):
			var distance: float = boat.boarding_distance(global_position)
			if distance < best_distance:
				best = boat
				best_distance = distance
	return best

func _is_sailing() -> bool:
	return is_instance_valid(rowing_boat) and rowing_boat.has_method("rider_pose")

func _load_sailing_animations() -> void:
	if third_person_animation_player == null or third_person_animation_player.has_animation_library("sailing"):
		return
	if not ResourceLoader.exists(SAILING_ANIMATIONS):
		return
	var source: Node = (load(SAILING_ANIMATIONS) as PackedScene).instantiate()
	var source_player := _find_animation_player(source)
	var source_skeleton := _find_skeleton(source)
	var target_skeleton := _find_skeleton(third_person_model)
	if source_player != null and source_skeleton != null and target_skeleton != null:
		var library := AnimationLibrary.new()
		for clip_name: StringName in source_player.get_animation_list():
			var animation: Animation = source_player.get_animation(clip_name).duplicate(true)
			for i in range(animation.get_track_count() - 1, -1, -1):
				var bone := _extract_mixamo_bone_name(str(animation.track_get_path(i)))
				if bone.is_empty() or (animation.track_get_type(i) != Animation.TYPE_ROTATION_3D and not bone.ends_with("Hips")):
					animation.remove_track(i)
			_retarget_rotation_tracks_with_source(animation, target_skeleton, source_skeleton)
			_retarget_animation_to_character_skeleton(animation)
			animation.loop_mode = Animation.LOOP_NONE
			library.add_animation(clip_name, animation)
		third_person_animation_player.add_animation_library("sailing", library)
	source.free()

# Contact modifiers adapt the authored poses to each character's proportions.
# Hands follow the rig and benches; feet stay on the sole under the straps.
func _ensure_sailing_ik() -> void:
	if not _sailing_ik.is_empty() or third_person_model == null:
		return
	var skeleton := _find_skeleton(third_person_model)
	if skeleton == null:
		return
	var feet := SailingContactPose.new()
	feet.actor = self
	for spec: Array in [["Left", "UpLeg", "Leg", "Foot"], ["Right", "UpLeg", "Leg", "Foot"]]:
		var side: String = spec[0]
		var leg: bool = spec[3] == "Foot"
		var key := side.to_lower() + ("_foot" if leg else "")
		var arm := _resolve_mixamo_bone_name(skeleton, "mixamorig_" + side + str(spec[1]))
		var fore := _resolve_mixamo_bone_name(skeleton, "mixamorig_" + side + str(spec[2]))
		var hand := _resolve_mixamo_bone_name(skeleton, "mixamorig_" + side + str(spec[3]))
		if arm.is_empty() or fore.is_empty() or hand.is_empty():
			continue
		var ik := TwoBoneIK3D.new()
		ik.name = "SailIK_" + key
		skeleton.add_child(ik)
		ik.setting_count = 1
		ik.set_root_bone_name(0, arm)
		ik.set_middle_bone_name(0, fore)
		ik.set_end_bone_name(0, hand)
		var target := Marker3D.new()
		target.name = "SailTarget_" + key
		skeleton.add_child(target)
		var pole := Marker3D.new()
		pole.name = "SailPole_" + key
		skeleton.add_child(pole)
		ik.set_target_node(0, ik.get_path_to(target))
		ik.set_pole_node(0, ik.get_path_to(pole))
		ik.influence = 0.0
		_sailing_ik[key] = {"ik": ik, "target": target, "pole": pole}
		if leg:
			var bone := skeleton.find_bone(hand)
			feet.bones.append(bone)
			feet.rest_bases.append(skeleton.get_bone_global_rest(bone).basis)
	feet.name = "SailContactPose"
	skeleton.add_child(feet)
	_sailing_contacts = feet

func _clear_sailing_ik() -> void:
	if is_instance_valid(_sailing_contacts):
		_sailing_contacts.influence = 0.0
		_sailing_contacts.queue_free()
	_sailing_contacts = null
	_sailing_contact_pose.clear()
	_restore_grip_origins()
	for side: String in _sailing_ik:
		var entry: Dictionary = _sailing_ik[side]
		(entry.ik as SkeletonModifier3D).influence = 0.0
		for key: String in ["ik", "target", "pole"]:
			var node: Node = entry.get(key)
			if is_instance_valid(node):
				node.queue_free()
	_sailing_ik.clear()

func _update_sailing_ik(pose: Dictionary, view: Transform3D, seat: Transform3D) -> void:
	_sailing_contact_pose = pose
	_sailing_contact_view = view
	_sailing_contact_seat = seat
	for side: String in _sailing_ik:
		var entry: Dictionary = _sailing_ik[side]
		var ik: SkeletonModifier3D = entry.ik
		if not is_instance_valid(ik):
			continue
		if not pose.has(side):
			ik.influence = 0.0
			continue
		var target_world: Vector3 = view * (pose[side] as Vector3)
		(entry.target as Node3D).global_position = target_world
		if side.ends_with("_foot"):
			# Keep the pilot's knees on either side of the centre stick.
			var pole_key := side + "_pole"
			(entry.pole as Node3D).global_position = view * (pose[pole_key] as Vector3) if pose.has(pole_key) else \
				target_world.lerp(seat.origin, .5) + seat.basis.z * .6 + seat.basis.y * .3
		else:
			var outward := seat.basis.x * (1.0 if side == "left" else -1.0)
			(entry.pole as Node3D).global_position = target_world.lerp(seat.origin, .5) + outward * .45 - seat.basis.y * .25 - seat.basis.z * .15
		ik.influence = move_toward(ik.influence, 1.0, .08)

## Reuse the character's anatomical grip solver for palm contact, finger
## flexion, and wrist orientation around the tiller, sheets, and gunwale.
func _apply_sailing_hand_contacts(skeleton: Skeleton3D) -> void:
	var pose := _sailing_contact_pose
	if pose.is_empty():
		return
	var inverse := skeleton.global_transform.affine_inverse()
	for side: String in ["Left", "Right"]:
		var key := side.to_lower()
		if not pose.has(key):
			continue
		var upper := skeleton.find_bone(_resolve_mixamo_bone_name(skeleton, "mixamorig_%sArm" % side))
		var fore := skeleton.find_bone(_resolve_mixamo_bone_name(skeleton, "mixamorig_%sForeArm" % side))
		var hand := skeleton.find_bone(_resolve_mixamo_bone_name(skeleton, "mixamorig_%sHand" % side))
		if upper < 0 or fore < 0 or hand < 0:
			continue
		var contact: Vector3 = _sailing_contact_view * (pose[key] as Vector3)
		var axis: Vector3 = (_sailing_contact_view.basis * (pose.get(key + "_axis", Vector3.BACK) as Vector3)).normalized()
		var palm := (_sailing_contact_view.basis * (pose.get(key + "_palm", Vector3.DOWN) as Vector3)).slide(axis).normalized()
		if palm.length_squared() < .1:
			palm = _sailing_contact_seat.basis.z.slide(axis).normalized()
		var fingers := axis.cross(palm).normalized()
		var shoulder := skeleton.global_transform * skeleton.get_bone_global_pose(upper).origin
		if fingers.dot(contact - shoulder) < 0:
			fingers = -fingers
		var outward := _sailing_contact_seat.basis.x * (1.0 if side == "Left" else -1.0)
		var flight := pose.has("cyclic")
		var elbow := outward * .45 - _sailing_contact_seat.basis.y * .25
		if flight:
			# Tuck the elbows below the window sills, clear of the door and copilot.
			elbow = outward * .33 - _sailing_contact_seat.basis.y * .43 - _sailing_contact_seat.basis.z * .08
		else:
			# The rim, line or rail fixes a point, not a rigid hand orientation.
			# Estimate the forearm direction with the palm included in its reach,
			# then let the fingers cross the handle at a comfortable diagonal.
			var reach := contact - shoulder
			var direction := reach.normalized()
			var sign_side := 1.0 if side == "Left" else -1.0
			elbow += direction.cross(palm) * sign_side * .42
			var hinge := elbow.cross(direction).normalized()
			var joint := skeleton.get_bone_global_rest(fore).origin
			var knuckle := skeleton.get_bone_global_rest(hand) * (_grip_rig_for(skeleton, hand, side == "Left").knuckle as Vector3)
			var a := (skeleton.global_basis * (joint - skeleton.get_bone_global_rest(upper).origin)).length()
			var b := (skeleton.global_basis * (knuckle - joint)).length()
			var d := maxf(reach.length(), .001)
			var bend := acos(clampf((b*b + d*d - a*a) / (2.0 * b * d), -1.0, 1.0))
			var forearm := direction.rotated(hinge, bend)
			fingers = (forearm - axis * forearm.dot(axis) * .50).normalized()
			var relaxed := (hinge * sign_side).rotated(forearm, sign_side * .50)
			palm = relaxed.lerp(palm, .44).slide(fingers).normalized()
		var curl := .55 if flight else (.95 if bool(pose.get("helm", false)) else .35)
		var knuckles := contact - palm * .025
		if flight and side == "Left":
			# The knuckles sit over the front edge of the transverse lift grip.
			knuckles += fingers * .022
		_grip_hand(skeleton, upper, fore, hand, side == "Left",
			inverse * knuckles, inverse.basis * fingers, inverse.basis * palm,
			inverse.basis * elbow, true, curl)
		if flight:
			# The axis runs towards the thumb, mirroring the wrap for the left hand.
			var frame := Basis(-palm, axis, -fingers)
			FlightView.grip_control(skeleton, hand, _grip_rig_for(skeleton, hand, side == "Left"), inverse * Transform3D(frame, contact))

func _update_sailing_pose() -> void:
	var pose: Dictionary = rowing_boat.rider_pose(self)
	if pose.is_empty() or third_person_model == null:
		return
	var view: Transform3D = rowing_boat.global_transform * (rowing_boat.hull_swell as Transform3D)
	var player := third_person_animation_player
	var standing_helm := bool(pose.get("standing_helm", false))
	if pose.get("bunk", false):
		if not _sailing_ik.is_empty():
			_clear_sailing_ik()
		var pillow: Vector3 = pose.seat.origin
		# Mirror the curled pose across the aisle; reversing its yaw alone
		# puts the starboard sleeper's head at the foot of the mattress.
		var bunk_basis := _bunk_basis()
		if pose.get("deck_rest", false):
			bunk_basis = pose.seat.basis * bunk_basis
		elif pillow.x > 0:
			bunk_basis = Basis.FLIP_X * bunk_basis
		third_person_model.global_transform = view * Transform3D(bunk_basis * Basis.from_scale(_rowing_model_transform.basis.get_scale()), pillow)
		_pose_bunk(pose.get("bunk_curl", {}))
		if camera != null and not is_puppet:
			var side := signf(pillow.x)
			var inward := -side
			# La cámara no puede usar la raíz de la pose: queda junto al costado
			# del casco y se metería en la pared. Desde el pasillo se ve el cuerpo
			# entero en la litera sin atravesar el mástil ni el mamparo.
			var eye: Vector3 = pose.get("bunk_eye",pillow + Vector3(inward * .72, .92, -.68))
			var focus: Vector3 = pose.get("bunk_focus",pillow + Vector3(inward * .10, .12, .30))
			camera.global_position = view * eye
			camera.look_at(view * focus, view.basis.y)
		return
	if _sailing_ik.is_empty() and (rowing_boat.has_method("deck_command") or rowing_boat.get("vehicle_kind")=="van"):
		_ensure_sailing_ik()
	if player != null:
		if standing_helm:
			# Crucero: timonel de PIE. Las poses de vela del balandro flexionan
			# las caderas para sentarse y no deben reutilizarse en el pedestal.
			if not third_person_idle_animation.is_empty() and player.has_animation(third_person_idle_animation):
				if player.assigned_animation != third_person_idle_animation:
					player.play(third_person_idle_animation)
					player.pause()
				player.seek(0.0, true)
			else:
				player.stop()
		else:
			var clip := "sailing/" + str(pose.clip)
			if not player.has_animation(clip):
				clip = _rowing_animation
			if player.assigned_animation != clip:
				player.play(clip)
				player.pause()
			if player.has_animation(clip):
				var length := player.get_animation(clip).length
				player.seek(clampf(float(pose.t), 0.0, 1.0) * length if clip != _rowing_animation else 0.0, true)
	var seat: Transform3D = view * (pose.seat as Transform3D)
	var scale := _rowing_model_transform.basis.get_scale()
	third_person_model.global_transform = Transform3D(seat.basis.scaled(scale), seat.origin)
	var skeleton := _find_skeleton(third_person_model)
	if skeleton != null and not standing_helm:
		var hips := skeleton.find_bone(_resolve_mixamo_bone_name(skeleton, "mixamorig_Hips"))
		if hips >= 0:
			var hips_world := skeleton.global_transform * skeleton.get_bone_global_pose(hips).origin
			var lift := float(pose.get("hip_lift", SAIL_HIP_LIFT))
			third_person_model.global_position += seat.origin + seat.basis.y * lift - hips_world
	_update_sailing_ik(pose, view, seat)
	_update_backpack_socket()
	_update_hand_socket()
	_update_head_worn_items()
	if _flight_view != null and rowing_boat.has_method("sight_camera") and rowing_boat.sight_camera(self):
		return
	if _flight_view != null and _flight_view.mode != FlightView.EXTERIOR:
		_flight_view.apply(camera, view)
		return
	var debug_view := _frontal_camera or _side_camera or _left_camera or _rear_camera or _top_camera or _aerial_camera
	if camera != null and not is_puppet and (not debug_view or _flight_view != null):
		if rowing_boat.has_method("deck_camera_position"):
			_update_deck_camera(view)
			return
		# Follow the hull but only part of its heel and pitch: the sail and
		# the horizon visibly lean without rolling the whole screen.
		var base: Transform3D = rowing_boat.global_transform
		var follow := Transform3D(base.basis * Basis.IDENTITY.slerp((rowing_boat.hull_swell as Transform3D).basis, .3), view.origin)
		if _flight_view == null:
			follow.origin = base.origin.lerp(view.origin, .58)
		var desired := follow * Vector3(sin(_rowing_view_yaw) * _rowing_view_dist, _rowing_view_height, cos(_rowing_view_yaw) * _rowing_view_dist)
		var pivot := follow * Vector3(0, 2.1, -.6)
		if _flight_view != null and rowing_boat.road_vehicle:
			# See over the roof and keep the rear tyres in shot at the default zoom.
			pivot = follow * Vector3(0, 2.68 if rowing_boat.vehicle_kind == "van" else 2.28, -1.0)
		var query := PhysicsRayQueryParameters3D.create(pivot, desired, 1)
		query.exclude = [get_rid(), rowing_boat.get_rid()]
		var obstruction := get_world_3d().direct_space_state.intersect_ray(query)
		camera.global_position = desired if obstruction.is_empty() else obstruction.position + obstruction.normal * 0.2
		# The half-angle bisector stays stable when levelling off; a slerp
		# here can try to rotate about a near-zero cross product.
		camera.look_at(pivot, (Vector3.UP + follow.basis.y).normalized())

func _hide_for_deck_camera(hidden: bool) -> void:
	if _optics != null:
		return
	if hidden == _deck_model_hidden:
		return
	_deck_model_hidden = hidden
	third_person_model.visible = not hidden and not (_is_aiming and _has_rifle_equipped())

func _update_deck_camera(view: Transform3D) -> void:
	if rowing_boat.has_method("frame_station") and rowing_boat.frame_station(camera):
		_hide_for_deck_camera(camera.global_position.distance_squared_to(global_position + Vector3.UP*1.8) < 1.0)
		return
	if not _boat_standing and not _deck_first_person and rowing_boat.has_method("helm_chase_camera"):
		_hide_for_deck_camera(false)
		camera.global_transform = rowing_boat.helm_chase_camera(_rowing_view_yaw, _pitch, _rowing_view_dist)
		return
	var height := 1.65
	if is_prone:
		height = .45
	elif is_sitting or (not _boat_standing and rowing_boat.passenger != self):
		height = .92
	elif is_crouching:
		height = 1.15
	elif rowing_boat.has_method("helm_chase_camera"):
		# At the trawler wheel, clear the top of the depth sounder on approach.
		height = 2.13 if _boat_standing else 2.30
	var feet := rowing_boat.to_local(global_position)
	var eye := feet + Vector3.UP * height
	var pivot := view * eye
	var up_frame := view.basis
	if not _deck_first_person and not rowing_boat.is_sheltered(feet):
		up_frame = rowing_boat.global_basis.slerp(view.basis, .45)
	var look := up_frame * Basis(Vector3.UP, _rowing_view_yaw) * Basis(Vector3.RIGHT, _pitch)
	var lens := pivot
	if not _deck_first_person:
		# Keep pitch independent of zoom and collision. Only the eye-to-lens
		# segment shortens; a wall behind the head cannot turn the camera.
		var distance := _deck_view_dist if _boat_standing else _rowing_view_dist
		var boom := Vector3(.45 if _boat_standing else 0.0, .45, distance)
		var desired := eye + view.basis.inverse() * (look * boom)
		lens = view * rowing_boat.deck_camera_position(eye, desired)
		if _boat_standing and rowing_boat.has_method("helm_chase_camera") and lens.distance_squared_to(pivot) < 1.0:
			# A bulkhead behind the shoulders need not force a first-person view.
			# Lift the lens inside this compartment, keeping the walk direction.
			var back := Vector3.BACK.rotated(Vector3.UP, _rowing_view_yaw)
			var high: Vector3 = rowing_boat.deck_camera_position(eye, eye + back*.36 + Vector3.UP*1.45)
			if high.y > eye.y+.67:
				lens = view * high
				look = Basis.looking_at(view.basis*(eye-back*1.5-Vector3.UP*.52-high), view.basis.y)
		if lens.distance_to(pivot) > .01:
			var ray := PhysicsRayQueryParameters3D.create(pivot, lens, 1)
			ray.exclude = [get_rid(), rowing_boat.get_rid()]
			var hit := get_world_3d().direct_space_state.intersect_ray(ray)
			if not hit.is_empty():
				lens = (hit.position as Vector3).move_toward(pivot, .16)
	var close := lens.distance_to(pivot) < (.66 if rowing_boat.has_method("helm_chase_camera") else 1.0)
	_hide_for_deck_camera(close and camera.current)
	camera.global_transform = Transform3D(look, pivot if close else lens)

func _load_rowing_animation() -> void:
	if third_person_animation_player == null or third_person_animation_player.has_animation(_rowing_animation):
		return
	var source := _load_external_node3d("res://assets/animations/rowing.glb")
	var source_player := _find_animation_player(source)
	var source_skeleton := _find_skeleton(source)
	var target_skeleton := _find_skeleton(third_person_model)
	if source_player != null and source_skeleton != null and target_skeleton != null:
		var animation: Animation = source_player.get_animation("Animation").duplicate(true)
		for i in range(animation.get_track_count() - 1, -1, -1):
			var bone := _extract_mixamo_bone_name(str(animation.track_get_path(i)))
			if bone.is_empty() or (animation.track_get_type(i) != Animation.TYPE_ROTATION_3D and not bone.ends_with("Hips")):
				animation.remove_track(i)
		_retarget_rotation_tracks_with_source(animation, target_skeleton, source_skeleton)
		_retarget_animation_to_character_skeleton(animation)
		animation.length = 2.0
		animation.loop_mode = Animation.LOOP_LINEAR
		var library := AnimationLibrary.new()
		library.add_animation("Stroke", animation)
		third_person_animation_player.add_animation_library("rowing", library)
	source.free()

func _boat_movement_input() -> Vector2:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or get_tree().paused or _is_chat_open() or _is_fishing or _consumption_pending:
		return Vector2.ZERO
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var relative := Vector3(input.x, 0, input.y).rotated(Vector3.UP, _rowing_view_yaw)
	return Vector2(relative.x, relative.z)

## Equipping from Aurora's wheel first releases it through the boat authority.
## Keep the selected object by identity until the accepted standing snapshot;
## no inventory transfer or local movement prediction precedes that reply.
## Retrying an idempotent release tolerates the shared boat action cooldown.
func _defer_boat_equipment(item, slot: int) -> bool:
	if not _is_sailing() or _boat_standing:
		return false
	if rowing_boat.has_method("flight_controls"):
		notice.emit(GameLang.t("Baja del vehículo para usar el equipo.", "Leave the vehicle to use equipment."))
		return true
	if not rowing_boat.has_method("deck_command") or not rowing_boat.carries(rowing_boat.local_peer()):
		notice.emit(GameLang.t("Deja el timón para usar el equipo.", "Leave the helm to use your equipment."))
		return true
	var already_requested := not _pending_boat_equipment.is_empty()
	_held_selection_revision += 1
	_pending_boat_equipment = {"boat": rowing_boat, "item": item, "slot": slot, "revision": _held_selection_revision}
	if not already_requested:
		rowing_boat.deck_command("leave_helm")
	_finish_boat_equipment(_held_selection_revision)
	return true

## Complete only the newest request after authority accepts walking.
func _finish_boat_equipment(revision: int) -> void:
	var deadline := Time.get_ticks_msec() + 2500
	var next_request := Time.get_ticks_msec() + 250
	while not _boat_standing and not _pending_boat_equipment.is_empty() \
			and _held_selection_revision == revision and not is_dead and not is_sleeping \
			and is_instance_valid(rowing_boat) and rowing_boat == _pending_boat_equipment.boat \
			and Time.get_ticks_msec() < deadline:
		if Time.get_ticks_msec() >= next_request:
			rowing_boat.deck_command("leave_helm")
			next_request = Time.get_ticks_msec() + 250
		await get_tree().physics_frame
	if _pending_boat_equipment.is_empty() or int(_pending_boat_equipment.revision) != revision:
		return
	var request := _pending_boat_equipment
	_pending_boat_equipment = {}
	if not _boat_standing or _held_selection_revision != revision or is_dead or is_sleeping \
			or not is_instance_valid(rowing_boat) or rowing_boat != request.boat:
		return
	if request.item != null:
		var index: int = inventory.items.find(request.item)
		if index >= 0:
			_select_held_item(index)
	else:
		use_back_item(int(request.slot))

func prepare_to_row() -> bool:
	if is_dead or _consumption_pending or _interact_busy:
		return false
	if get_held_item() != null:
		_store_held_item()
		if get_held_item() != null:
			notice.emit(GameLang.t("Necesitas las manos libres para gobernar el barco.", "You need your hands free to steer."))
			return false
	return true

func _cancel_boat_actions() -> void:
	_is_fishing = false
	_is_fishing_idle = false
	_fishing_session += 1
	_deactivate_rod_visual_overlay()
	third_person_action_animation = ""
	third_person_action_timer = 0.0
	_f_holding = false
	_g_holding = false
	_throw_charging = false
	if not is_puppet:
		if _is_aiming:
			_toggle_aim()
		var main := get_tree().current_scene
		if main != null and main.get("hud") != null and main.hud.has_method("hide_countdown"):
			main.hud.hide_countdown()

func begin_rowing(boat: Node3D) -> void:
	if is_instance_valid(rowing_boat) or is_dead or third_person_model == null:
		return
	# The inventory restore can arrive before the authoritative berth.
	if is_sleeping:
		stop_sleep()
	var sailing := boat.has_method("rider_pose")
	if sailing:
		_load_sailing_animations()
	else:
		_load_rowing_animation()
	rowing_boat = boat
	_fishing_water_cache_pos = Vector3.INF
	_rowing_model_transform = third_person_model.transform
	if camera != null:
		_rowing_camera_transform = camera.transform
	_rowing_view_yaw = PI
	_rowing_view_height = 4.6 if sailing else 3.5
	_rowing_view_dist = 11.0 if sailing else 7.0
	if boat.has_method("deck_command"):
		# Leave the transom and the start of the wake in frame on the 15 m hull.
		_rowing_view_dist = 15.5
		_deck_view_dist = 4.2
		_deck_first_person = false
		_pitch = deg_to_rad(-12.0)
	if boat.has_method("flight_controls"):
		_rowing_view_yaw = 0.0
		_rowing_view_dist = 8.35 if boat.road_vehicle else 12.5
		_rowing_view_height = 4.95 if boat.road_vehicle else 5.2
		if boat.vehicle_kind == "jeep":
			_rowing_view_dist = 6.15
			_rowing_view_height = 3.95
		elif boat.vehicle_kind == "van":
			_rowing_view_dist = 8.9
			_rowing_view_height = 5.65
		elif boat.vehicle_kind == "cessna":
			_rowing_view_dist = 15.6
			_rowing_view_height = 6.2
		elif boat.vehicle_kind == "apache":
			# Leave the long tail clear for the passengers' orbit as well.
			_rowing_view_dist = 18.5
			_rowing_view_height = 7.6
		# Stow only the rendered gear, for both local and remote pilots.
		if is_instance_valid(third_person_back_item_root) and third_person_back_item_root.visible:
			_flight_stowed_gear = third_person_back_item_root
			_flight_stowed_gear.hide()
		if not is_puppet and camera != null:
			_flight_view = FlightView.new(camera,boat)
			_boat_prompt_timer = FlightView.HELP_SECONDS
			prompt_changed.emit("")
	_boat_standing = false
	_boat_forced_crouch = false
	_boat_local_offset = Vector2.ZERO
	_transom_step_time = 0.0
	_overboard_velocity = Vector3.INF
	_is_swimming = false
	is_in_water = false
	_water_depth = 0.0
	is_sleeping = false
	is_sitting = false
	is_prone = false
	is_crouching = false
	is_jumping = false
	_is_falling_from_height = false
	_is_fishing = false
	_is_fishing_idle = false
	_fishing_session += 1
	_deactivate_rod_visual_overlay()
	third_person_action_animation = ""
	third_person_action_timer = 0.0
	if not is_puppet:
		if _is_aiming:
			_toggle_aim()
		if get_held_item() != null:
			_store_held_item()
		_f_holding = false
		_g_holding = false
		_throw_charging = false
		var main := get_tree().current_scene
		if main != null and main.get("hud") != null:
			main.hud.hide_countdown()
	_update_crouch_collision()
	third_person_model.position = Vector3.ZERO
	third_person_model.rotation = Vector3(0, PI, 0)
	third_person_model.visible = true
	velocity = Vector3.ZERO
	var rowing_skeleton := _find_skeleton(third_person_model)
	if rowing_skeleton != null:
		rowing_skeleton.reset_bone_poses()
	if sailing:
		_ensure_sailing_ik()
	elif third_person_animation_player != null and third_person_animation_player.has_animation(_rowing_animation):
		third_person_animation_player.play(_rowing_animation)
		third_person_animation_player.pause()

func update_rowing_pose(time: float) -> void:
	if not is_instance_valid(rowing_boat):
		return
	var debug_view := _frontal_camera or _side_camera or _left_camera or _rear_camera or _top_camera or _aerial_camera
	if _deck_model_hidden and (debug_view or _is_aiming or is_sleeping):
		_hide_for_deck_camera(false)
	var standing := bool(rowing_boat.get("occupant_standing"))
	var offset := Vector3.INF
	if rowing_boat.has_method("actor_standing_offset"):
		offset = rowing_boat.actor_standing_offset(self)
		standing = offset.is_finite()
	if standing != _boat_standing:
		_set_boat_standing(standing, offset)
	if _is_sailing() and not standing:
		_update_sailing_pose()
		return
	var base := rowing_boat.global_transform
	var swell: Transform3D = rowing_boat.hull_swell
	var view := base * swell
	# Tilt only the rendered rider around the hull centre, including a rider
	# standing away from the seat. Never feed that offset back into input/sync.
	var rest := _rowing_model_transform if standing else Transform3D(
		Basis(Vector3.UP, PI).scaled(_rowing_model_transform.basis.get_scale()), Vector3.ZERO)
	third_person_model.global_transform = view * base.affine_inverse() * global_transform * rest
	if standing:
		# The swell transform replaces the animation's ground correction.
		# Restore support in the rendered hull's frame, not world Y.
		_compute_skeleton_ground_target_y()
		var skeleton := _anim_skel_cache
		var support_y := INF
		var inverse_view := view.affine_inverse()
		if (is_sitting or is_prone) and _cached_hip_bone >= 0 and third_person_action_timer <= 0.0:
			# In the low takes the toes aren't the support point. Use the
			# same hip clearance as on land, measured along the heeled deck.
			var hip: Vector3 = inverse_view * skeleton.to_global(skeleton.get_bone_global_pose(_cached_hip_bone).origin)
			support_y = hip.y - (.25 if is_sitting else .15) + .025
		else:
			for bone in _cached_foot_bones:
				var foot: Vector3 = inverse_view * (skeleton.global_transform * skeleton.get_bone_global_pose(bone).origin)
				support_y = minf(support_y, foot.y)
		if support_y != INF:
			var local_feet: Vector3 = base.affine_inverse() * global_position
			third_person_model.global_position += view.basis.y * (local_feet.y + .025 - support_y)
		if not _sailing_ik.is_empty():
			_clear_sailing_ik()
	if not standing and third_person_animation_player != null and third_person_animation_player.has_animation(_rowing_animation):
		third_person_animation_player.seek(time, true)
	_update_backpack_socket()
	_update_hand_socket()
	_update_head_worn_items()
	if _is_aiming and standing and not is_puppet:
		return
	# The rowing follow owns the camera every frame, so it must yield while a
	# number-key debug view is active — otherwise those views never appear
	# on the water no matter how often 1-6 are pressed.
	if camera != null and not is_puppet and not debug_view:
		if rowing_boat.has_method("deck_camera_position"):
			_update_deck_camera(view)
			return
		# Follow the heave, but only part of the tilt so the hull can also
		# be seen rocking against the horizon rather than locking to the view.
		var local_actor: Vector3 = rowing_boat.to_local(global_position)
		view.basis = base.basis * Basis.IDENTITY.slerp(swell.basis, .58)
		if not _boat_standing:
			view.origin = base.origin.lerp(view.origin, .62)
		var pivot := view * (local_actor + Vector3.UP * (1.35 if _boat_standing else .9))
		var desired: Vector3
		if _boat_standing:
			# En cubierta la cámara sigue el cuerpo, no el origen del barco.
			var follow_offset := Vector3(sin(_rowing_view_yaw) * minf(_rowing_view_dist, 5.5),
				minf(_rowing_view_height, 3.2), cos(_rowing_view_yaw) * minf(_rowing_view_dist, 5.5))
			desired = view * (local_actor + follow_offset)
		else:
			desired = view * Vector3(sin(_rowing_view_yaw) * _rowing_view_dist,
				_rowing_view_height, cos(_rowing_view_yaw) * _rowing_view_dist)
		var query := PhysicsRayQueryParameters3D.create(pivot, desired, 1)
		query.exclude = [get_rid(), rowing_boat.get_rid()]
		var obstruction := get_world_3d().direct_space_state.intersect_ray(query)
		camera.global_position = desired if obstruction.is_empty() else obstruction.position + obstruction.normal * .2
		if _boat_standing:
			var fwd := view.basis * Vector3(-sin(_rowing_view_yaw), 0.0, -cos(_rowing_view_yaw))
			camera.look_at(pivot + fwd * 2.5, view.basis.y)
		else:
			camera.look_at(pivot, view.basis.y)

func _set_boat_standing(standing: bool, offset := Vector3.INF) -> void:
	_boat_standing = standing
	_deck_walk_speed = 0.0
	# The boat replaces the base clip independently of pose packets. The next
	# deck action can have the same name as the last one seen before boarding.
	_puppet_current_anim = ""
	if standing:
		# Soltar la rueda libera los IK que dejaban las manos pegadas al
		# aro incluso después de caminar hacia el camarote.
		if _is_sailing() and not _sailing_ik.is_empty():
			_clear_sailing_ik()
		var initial_offset = offset if offset.is_finite() else rowing_boat.get("_stand_offset")
		_boat_local_offset = Vector2(initial_offset.x, initial_offset.z) if initial_offset is Vector3 else Vector2.ZERO
		_boat_local_height = initial_offset.y if initial_offset is Vector3 else 0.0
		_boat_forced_crouch = rowing_boat.has_method("boat_local_requires_crouch") and rowing_boat.boat_local_requires_crouch(_boat_local_offset)
		is_crouching = _boat_forced_crouch
		_update_crouch_collision()
		if third_person_model != null:
			third_person_model.transform = _rowing_model_transform
		if third_person_animation_player != null and not third_person_idle_animation.is_empty():
			var clip := third_person_sneak_animation if is_crouching and not third_person_sneak_animation.is_empty() else third_person_idle_animation
			third_person_animation_player.play(clip, 0.0)
			third_person_animation_player.advance(0.0)
	else:
		_boat_forced_crouch = false
		is_crouching = false
		_update_crouch_collision()
		if rowing_boat.has_method("helm_chase_camera"):
			_rowing_view_yaw = PI
			_pitch = deg_to_rad(-10.0)
		if not is_puppet:
			if _is_aiming:
				_toggle_aim()
			_is_fishing = false
			_is_fishing_idle = false
			_fishing_session += 1
			_deactivate_rod_visual_overlay()
			third_person_action_animation = ""
			third_person_action_timer = 0.0
			var main := get_tree().current_scene
			if main != null and main.get("hud") != null and main.hud.has_method("hide_countdown"):
				main.hud.hide_countdown()
			notice.emit("")
			if get_held_item() != null:
				_store_held_item()
		if third_person_model != null:
			third_person_model.position = Vector3.ZERO
			third_person_model.rotation = Vector3(0, PI, 0)
		if third_person_animation_player != null and third_person_animation_player.has_animation(_rowing_animation):
			third_person_animation_player.play(_rowing_animation)
			third_person_animation_player.pause()

func end_rowing(pos: Vector3) -> void:
	_cancel_boat_actions()
	if is_sleeping and is_instance_valid(rowing_boat) and rowing_boat.get("vehicle_kind")=="van":
		stop_sleep()
	if is_instance_valid(rowing_boat) and rowing_boat.get("destroyed") == true and rowing_boat.has_method("sink_from_cannon"):
		stop_sleep()
		if _optics != null:
			_optics.close()
		is_sitting = false
		is_prone = false
		is_crouching = false
		_boat_forced_crouch = false
		_update_crouch_collision()
		if not is_puppet and not is_dead:
			notice.emit(GameLang.t("¡Al agua! El barco se hunde.", "Overboard! The ship is sinking."))
	_hide_for_deck_camera(false)
	_clear_sailing_ik()
	_puppet_current_anim = ""
	if _flight_view != null:
		_flight_view.select(camera, FlightView.EXTERIOR)
		_flight_view = null
	if is_instance_valid(_flight_stowed_gear):
		_flight_stowed_gear.show()
	_flight_stowed_gear = null
	rowing_boat = null
	_boat_standing = false
	is_rowing = false
	_boat_prompt_shown = ""
	_boat_prompt_timer = 0.0
	_boat_local_offset = Vector2.ZERO
	global_position = pos
	velocity = Vector3.ZERO
	_water_query_timer = 0.25
	is_in_water = false
	_water_depth = 0.0
	_water_sink = 0.0
	_is_swimming = false
	_is_falling_from_height = false
	_fall_height = 0.0
	_max_fall_height = 0.0
	if third_person_model != null:
		third_person_model.transform = _rowing_model_transform
	if camera != null:
		camera.transform = _rowing_camera_transform
	if third_person_model != null:
		var rowing_skeleton := _find_skeleton(third_person_model)
		if rowing_skeleton != null:
			rowing_skeleton.reset_bone_poses()
	if third_person_animation_player != null:
		third_person_animation_player.speed_scale = 1.0
		if not is_dead:
			third_person_animation_player.play(third_person_idle_animation, 0.15)
	if not is_puppet:
		prompt_changed.emit("")

func _get_current_anim() -> String:
	if is_dead:
		if _runover_death:
			return "dead_runover"
		return "dead_melee" if _beaten_death else "dead"
	if is_sleeping and _bed_aisle.is_finite():
		return HOUSE_SLEEP
	if _ground_gesture != null:
		return GroundGesture.packet(_ground_gesture.phase, _ground_gesture.action_id,
			_ground_gesture.item.item_name, _ground_gesture.item.item_type, _ground_gesture.elapsed)
	if _throw_aim_hold or _throw_charging:
		return "throw_aim"
	if _throw_release_item != null or (third_person_action_timer > 0.0 and third_person_action_animation == "motion/throw_object"):
		return "throw"
	# Send consumption intent so presentation and sound remain distinct
	# from other actions that can reuse the same source gesture.
	if _consumption_pending:
		return "drink" if _consumption_is_drink else "eat"
	if third_person_animation_player != null:
		# The work order already carries the spatial axe/pick sound. A regular
		# mining pose would also trigger the puppet's one-shot pickaxe.
		if has_meta("construction_work") and third_person_animation_player.current_animation == MINING_CLIP:
			return "work_swing"
		return third_person_animation_player.current_animation
	return "idle"

func can_raise_glasses() -> bool:
	var item = get_held_item()
	return item != null and item.item_type == FieldOptics.TYPE and not item.is_broken() \
		and (not is_instance_valid(rowing_boat) or _boat_standing)

func use_optics(instrument: FieldOptics.Telescope = null) -> void:
	if _optics != null or _aerial_camera or _g_holding or _is_swimming or is_climbing_ladder \
			or is_dead or is_sleeping or is_performing_interruptible_action() or not is_instance_valid(third_person_model) \
			or (instrument == null and not can_raise_glasses()):
		return
	_cancel_aim()
	_fire_button_held = false
	_optics = FieldOptics.new()
	_optics.begin(self,instrument)
	prompt_changed.emit("")

func _deck_instrument() -> FieldOptics.DeckPair:
	if _boat_standing and rowing_boat.has_meta(&"field_glasses"):
		return _get_aimed_interaction_target() as FieldOptics.DeckPair
	return null

func _toolbox_site():
	if is_instance_valid(rowing_boat) or is_sleeping or _building_busy():
		return null
	var site = get_parent().get("construction")
	return site if is_instance_valid(site) and site.supplies.box_in_reach(global_position) else null

func _interact() -> void:
	if _interact_busy:
		return
	var boat_target := _nearby_rowboat()
	if boat_target != null and not (_has_fishing_rod_in_hand() and _get_fishing_water_state().facing):
		boat_target.interact(self)
		return
	var feed_target := _find_nearby_feedable_player()
	if feed_target != null:
		_give_food_or_drink_to_player(feed_target)
		return
	if _has_fishing_rod_in_hand() and not _is_fishing:
		var fishing_state := _get_fishing_water_state()
		if bool(fishing_state.get("near", false)):
			if bool(fishing_state.get("facing", false)):
				_start_fishing_near_water()
			else:
				notice.emit(GameLang.t("Mira hacia el agua para poder pescar.", "Look towards the water to fish."))
			return
	var target = _get_interaction_target()
	if target == null:
		if can_raise_glasses():
			use_optics()
			return
		# The depot is a fallback, never steal F from a vehicle or a load.
		var site = _toolbox_site()
		if site != null:
			site.collect_box()
			return
		notice.emit(GameLang.t("No hay nada al alcance.", "Nothing within reach."))
		return
	if camera != null and not target is FieldOptics.Fixture \
			and not (target is WorldAction and target.get_meta("item_type", "") == FieldOptics.TYPE):
		var tw := create_tween()
		tw.tween_property(camera, "fov", 72.0, 0.12).set_ease(Tween.EASE_OUT)
		tw.chain().tween_property(camera, "fov", 75.0, 0.18).set_ease(Tween.EASE_IN_OUT)
	target.interact(self)

func _start_fishing_near_water() -> void:
	if is_instance_valid(rowing_boat) and rowing_boat.has_method("station_target") and rowing_boat.station_target().is_finite():
		return
	if not _has_fishing_rod_in_hand():
		notice.emit(GameLang.t("Necesitas una caña de pescar en la mano.", "You need a fishing rod in your hand."))
		return
	if _is_fishing:
		return
	# Load rod animations on demand (only when actually fishing)
	_load_rod_animations()
	var fishing_state := _get_fishing_water_state()
	if not bool(fishing_state.get("near", false)):
		_can_fish_near_water = false
		notice.emit(GameLang.t("Acércate a la orilla del mar, de un lago o de un río para pescar.", "Approach the sea, a lake or a river to fish."))
		return
	if not bool(fishing_state.get("facing", false)):
		_can_fish_near_water = false
		notice.emit(GameLang.t("Mira hacia el agua para poder pescar.", "Look towards the water to fish."))
		return
	var held = get_held_item()
	if held == null or str(held.item_type) != "tool_fishing":
		notice.emit(GameLang.t("Necesitas una caña de pescar en la mano.", "You need a fishing rod in your hand."))
		return
	if held.has_method("is_broken") and held.is_broken():
		notice.emit(GameLang.t("Tu caña de pescar esta rota y no se puede usar.", "Your fishing rod is broken and cannot be used."))
		return
	var main := get_tree().current_scene
	if main == null:
		return
	_is_fishing = true
	_fishing_session += 1
	var session := _fishing_session
	var fishing_origin := global_position
	var fish_start_anim := _rod_fish_start_animation
	var fish_start_duration := FISHING_CAST_DURATION
	if not fish_start_anim.is_empty():
		play_action_animation("fish", fish_start_duration)
	elif not _rod_cast_animation.is_empty():
		fish_start_duration = 1.6
		play_action_animation("fish", fish_start_duration)
	notice.emit(GameLang.t("Lanzas el hilo...", "You cast the line..."))
	if main.get("hud") != null and main.hud.has_method("show_countdown"):
		main.hud.show_countdown(GameLang.t("Lanzando", "Casting"), fish_start_duration)
	await get_tree().create_timer(fish_start_duration).timeout
	if session != _fishing_session:
		return
	if not _fishing_attempt_valid(session, held, fishing_origin):
		_is_fishing = false
		return

	# Continue with the authored fishing idle, including its rod and line, for
	# the full waiting period before deciding whether a fish bites.
	_is_fishing_idle = true
	third_person_action_timer = 0.0
	third_person_action_animation = ""
	if not _rod_idle_animation.is_empty():
		third_person_animation_player.play(_rod_idle_animation, 0.08)
		third_person_animation_player.speed_scale = 1.0
		_activate_rod_visual_overlay(THIRD_PERSON_EXTERNAL_ROD_IDLE_ANIMATION)
	if main.get("hud") != null and main.hud.has_method("show_countdown"):
		main.hud.show_countdown(GameLang.t("Pescando", "Fishing"), FISHING_IDLE_DURATION)
	await get_tree().create_timer(FISHING_IDLE_DURATION).timeout
	if session != _fishing_session:
		return
	if not _fishing_attempt_valid(session, held, fishing_origin):
		_is_fishing = false
		_is_fishing_idle = false
		_deactivate_rod_visual_overlay()
		return

	var caught_fish := randf() < 0.72
	_is_fishing_idle = false
	if caught_fish and not _rod_fish_end_animation.is_empty():
		var end_animation := third_person_animation_player.get_animation(_rod_fish_end_animation)
		var end_duration := end_animation.length if end_animation != null else FISHING_REEL_DURATION
		play_action_animation("fish_end", end_duration)
		if main.get("hud") != null and main.hud.has_method("show_countdown"):
			main.hud.show_countdown(GameLang.t("Recogiendo", "Reeling in"), end_duration)
		await get_tree().create_timer(end_duration).timeout
	if session != _fishing_session:
		return
	if not _fishing_attempt_valid(session, held, fishing_origin):
		_is_fishing = false
		_is_fishing_idle = false
		_deactivate_rod_visual_overlay()
		return
	if caught_fish:
		var on_boat := is_instance_valid(rowing_boat)
		var stored := false
		if on_boat and inventory != null:
			# En la barca el pez va directo al inventario; sin hueco cae en cubierta.
			stored = inventory.add_item(ItemScript.create("Pez crudo", "food", 0.55, 1, 24.0))
		if stored:
			notice.emit(GameLang.t("Pescas un pez.", "You catch a fish."))
		else:
			# Drop the fish on the ground instead of adding to inventory
			# Land a shore catch at the angler's feet, not in front of them
			# in the surf (the normal drop handler discards submerged items).
			var drop_pos := global_position + Vector3.UP*.05
			if on_boat and not rowing_boat.has_method("fishing_water_point"):
				var deck_point := rowing_boat.to_local(drop_pos - global_basis.z*.6)
				deck_point.x = clampf(deck_point.x,-.85,.85)
				deck_point.z = clampf(deck_point.z,-2.4,2.5)
				drop_pos = rowing_boat.to_global(deck_point)
			item_dropped.emit("Pez crudo", "food", 0.55, 1, 24.0, drop_pos, Color(0, 0, 0, 0), false, 0.0)
			notice.emit(GameLang.t("Pescas un pez. Lo dejas en la barca.", "You catch a fish. You leave it in the boat.") if on_boat else GameLang.t("Pescas un pez. Lo has dejado en el suelo.", "You catch a fish. You left it on the ground."))
	else:
		notice.emit(GameLang.t("No pica nada.", "Nothing is biting."))
	if held != null and held.has_method("reduce_durability"):
		held.reduce_durability(3.0)
		if held.is_broken():
			notice.emit(GameLang.t("Tu caña de pescar se ha roto!", "Your fishing rod has broken!"))
	_is_fishing = false
	_is_fishing_idle = false
	_deactivate_rod_visual_overlay()
	# Return to normal animation (same as when canceling fishing)
	third_person_action_animation = ""
	third_person_action_timer = 0.0
	if third_person_animation_player != null and not third_person_idle_animation.is_empty():
		third_person_animation_player.play(third_person_idle_animation, 0.3)
		third_person_animation_player.speed_scale = 1.0
	# Store the fishing rod back into inventory after fishing ends
	_store_held_item()
	if is_instance_valid(rowing_boat) and rowing_boat.has_method("commit_provisions"):
		rowing_boat.commit_provisions()

func get_interaction_text(viewer = null) -> String:
	# La interaccion directa [F] con bots esta desactivada: solo chat de texto.
	return ""

func interact(_player: Node) -> void:
	# Bots: la interaccion [F] esta desactivada (solo chat de texto).
	return

func _collect() -> void:
	var target = _get_interaction_target()
	if target == null:
		# The tablet's Pick up button sends C, not the Use key.
		var site = _toolbox_site()
		if site != null:
			site.collect_box()
		return
	if target.has_method("collect"):
		target.collect(self)

# El clic derecho usa el alimento anunciado; para los demás objetos sigue
# la primera tecla del aviso. Sin aviso conserva la puntería y el uso en mano.
func _right_click_interact(target) -> bool:
	# Use the actual prompt target even for a small, nearby piece of food.
	# M deliberately uses only the reticle and otherwise eats the held item.
	if target is WorldAction and target.can_eat_from_ground():
		eat_from_ground(target)
		return true
	var prompt := ""
	if raycast != null and raycast.has_method("get_default_text"):
		prompt = str(raycast.get_default_text(target, self))
	elif target != null and target.has_method("get_interaction_text"):
		prompt = str(target.call("get_interaction_text", self))
	if prompt.is_empty():
		return false
	var best_pos := -1
	var best_tag := ""
	for tag in ["[F]", "[C]", "[M]", "[N]", "[K]"]:
		var tag_pos := prompt.find(tag)
		if tag_pos >= 0 and (best_pos < 0 or tag_pos < best_pos):
			best_pos = tag_pos
			best_tag = tag
	match best_tag:
		"[C]":
			# Misma prioridad que la tecla C: una mochila abierta vuelve a
			# abrirse, el resto se recoge.
			if target != null and target.has_method("interact") and "is_open" in target and target.is_open:
				target.interact(self)
			else:
				_collect()
		"[M]":
			_eat_action()
		"[N]":
			_light_action()
		"[K]":
			_open_pointed_container(target)
		_:
			# "[F]" o un aviso sin teclas: equivale a pulsar F.
			_interact()
	return true

func _open_pointed_container(target) -> void:
	var main := get_tree().current_scene
	if main == null:
		return
	var is_shelter_target: bool = str(target.get("action_type", "")) == "shelter"
	var is_container: bool = main.has_method("_is_backpack_container") and main._is_backpack_container(target)
	if (is_container or is_shelter_target) and main.has_method("_toggle_backpack_ui"):
		main._toggle_backpack_ui(target)
	else:
		_interact()

#endregion


#region INTERACCIÓN Y UI
func _update_interaction_prompt() -> void:
	if _optics != null:
		return
	if _building_busy():
		# F releases the attached skid regardless of aim. During work even
		# the log under the crosshair cannot be hauled.
		var rope := str(get_meta("construction_tow",""))
		var site = get_parent().get("construction")
		prompt_changed.emit(site.prompt(site.rows[rope]) if is_instance_valid(site) and site.rows.has(rope) else "")
		return
	if _boat_push_active():
		var sailing := _pushing_boat.has_method("rider_pose")
		prompt_changed.emit(GameLang.t("Empujando el velero", "Pushing the sailboat") if sailing else GameLang.t("Empujando el bote", "Pushing the boat"))
		return
	if is_instance_valid(rowing_boat):
		if _flight_view != null:
			# Flight telemetry changes continuously. It must not re-arm help.
			return
		var instrument := _deck_instrument()
		if instrument != null:
			prompt_changed.emit(instrument.get_interaction_text())
			return
		# El aviso del bote se muestra unos segundos y luego se oculta solo;
		# reaparece cuando cambia el estado (entrar, sentarse, poder salir...).
		var boat_text: String = rowing_boat.passenger_prompt()
		if boat_text != _boat_prompt_shown:
			_boat_prompt_shown = boat_text
			_boat_prompt_timer = BOAT_PROMPT_SECONDS
		prompt_changed.emit(boat_text if _boat_prompt_timer > 0.0 else _optics_prompt())
		return
	var boat_target := _nearby_rowboat()
	if boat_target != null and not (_has_fishing_rod_in_hand() and _get_fishing_water_state().facing):
		prompt_changed.emit(boat_target.get_interaction_text(self))
		return
	if is_sleeping:
		prompt_changed.emit("")
		return
	# Check if player can fish near water with rod in hand
	if _has_fishing_rod_in_hand():
		var fishing_state := _get_fishing_water_state()
		_is_near_fishing_shore = bool(fishing_state.get("near", false))
		_can_fish_near_water = _is_near_fishing_shore and bool(fishing_state.get("facing", false))
		if _can_fish_near_water:
			prompt_changed.emit(GameLang.t("Pescar - [F]", "Fish - [F]"))
			return
		if _is_near_fishing_shore:
			prompt_changed.emit(GameLang.t("Mira hacia el agua para pescar", "Look towards the water to fish"))
			return
	_can_fish_near_water = false
	_is_near_fishing_shore = false
	# Cooperativo: si llevas comida o bebida en la mano y miras de cerca a otro
	# jugador vivo, mostrar el aviso para darle de comer o de beber con [F].
	var feed_peer := _find_nearby_feedable_player()
	if feed_peer != null:
		var held_f = get_held_item()
		var peer_label := _get_remote_player_display_name(feed_peer)
		var action_verb := GameLang.t("Dar de beber", "Give a drink") if str(held_f.item_type) == "water" else GameLang.t("Dar de comer", "Give food")
		prompt_changed.emit(GameLang.t("%s (%s) a %s - [F]", "%s (%s) to %s - [F]") % [action_verb, str(held_f.item_name), peer_label])
		return
	# Primero: acciones del mundo (WorldAction) apuntadas con la mirada
	var target = _get_interaction_target()
	if target != null:
		if raycast != null and raycast.has_method("get_default_text"):
			prompt_changed.emit(raycast.get_default_text(target, self))
		elif target.has_method("get_interaction_text"):
			prompt_changed.emit(target.call("get_interaction_text", self))
		else:
			prompt_changed.emit(GameLang.t("Pulsa F para interactuar", "Press F to interact"))
		return
	var fallback := _optics_prompt()
	if fallback.is_empty() and _toolbox_site() != null:
		fallback = GameLang.t("[F] / [C] Recoger caja de obra · 4 s    [Q] Construcción",
			"[F] / [C] Collect toolbox · 4 s    [Q] Construction")
	prompt_changed.emit(fallback)

func _optics_prompt() -> String:
	if not can_raise_glasses():
		return ""
	return GameLang.t("Prismáticos · Clic derecho: mirar · H: guardar", "Binoculars · Right click: look · H: stow")

func _find_nearby_feedable_player() -> Node3D:
	if is_dead or _consumption_pending or _interact_busy:
		return null
	var held = get_held_item()
	if held == null:
		return null
	var itype := str(held.item_type)
	if itype != "food" and itype != "water":
		return null
	var iname := str(held.item_name)
	if held.has_method("is_broken") and held.is_broken():
		return null
	if iname.begins_with("Lata de ") and not iname.ends_with(" abierta"):
		return null
	if iname == "Carne humana" or iname.begins_with("Carne cruda"):
		return null
	var main := get_tree().current_scene if get_tree() != null else null
	if main == null or not ("remote_players" in main):
		return null
	var rps: Dictionary = main.remote_players
	if rps.is_empty():
		return null
	var forward := -global_transform.basis.z
	forward.y = 0.0
	if forward.length_squared() > 0.0001:
		forward = forward.normalized()
	var best: Node3D = null
	var best_dist := 2.65
	for pid in rps.keys():
		var rp = rps[pid]
		if rp == null or not is_instance_valid(rp) or not (rp is Node3D):
			continue
		if bool(rp.get("is_dead")) or bool(rp.get_meta("proxy_dead", false)):
			continue
		# Los bots no se alimentan por [F]: solo chat de texto.
		if bool(rp.get_meta("is_ai_bot", false)):
			continue
		var rpos: Vector3 = (rp as Node3D).global_position
		if absf(rpos.y - global_position.y) > 2.0:
			continue
		var delta_xz := Vector3(rpos.x - global_position.x, 0.0, rpos.z - global_position.z)
		var d := delta_xz.length()
		if d > best_dist:
			continue
		if d > 0.25 and forward.length_squared() > 0.0001:
			if forward.dot(delta_xz / d) < 0.35:
				continue
		best_dist = d
		best = rp as Node3D
	if best != null:
		var target = _get_aimed_interaction_target()
		if target != null and target.is_in_group("aim_only"):
			return null
	return best

func _get_remote_player_display_name(rp: Node3D) -> String:
	if rp == null or not is_instance_valid(rp):
		return "superviviente"
	var pid := int(rp.get_meta("peer_id", -1))
	var main := get_tree().current_scene if get_tree() != null else null
	if main != null and main.get("net") != null and pid not in [0, -1]:
		var net_node = main.net
		if net_node.players.has(pid):
			var cn := str(net_node.players[pid].get("char_name", "")).strip_edges()
			if not cn.is_empty():
				return cn
	var fallback := str(rp.get("character_name")).strip_edges()
	return fallback if not fallback.is_empty() else "superviviente"

func _give_food_or_drink_to_player(target_puppet: Node3D) -> void:
	if target_puppet == null or not is_instance_valid(target_puppet) or is_dead or _consumption_pending or inventory == null:
		return
	var held = get_held_item()
	if held == null:
		return
	var itype := str(held.item_type)
	if itype != "food" and itype != "water":
		return
	var idx: int = inventory.items.find(held)
	if idx < 0:
		return
	var target_pid := int(target_puppet.get_meta("peer_id", -1))
	if target_pid in [0, -1]:
		return
	var iname := str(held.item_name)
	var peer_label := _get_remote_player_display_name(target_puppet)
	var is_hot := iname == "Carne asada en palo" or iname == "Carne ensartada" or iname == "Pez ensartado"
	# Measure the exact stat restoration produced by Inventory.use_index on a probe stats object
	var probe := SurvivalStatsScript.new()
	probe.hunger = 20.0
	probe.thirst = 20.0
	probe.health = 50.0
	# The restore values are measured on a throwaway stats probe — suppress the
	# "Comes/Bebes..." item_used chatter so the giver only sees the give notice.
	var used_conns: Array = inventory.item_used.get_connections()
	for conn in used_conns:
		inventory.item_used.disconnect(conn.callable)
	var consumed: bool = inventory.use_index(idx, probe)
	for conn in used_conns:
		inventory.item_used.connect(conn.callable, conn.flags)
	var d_hunger := maxf(0.0, float(probe.hunger) - 20.0)
	var d_thirst := maxf(0.0, float(probe.thirst) - 20.0)
	var d_health := maxf(0.0, float(probe.health) - 50.0)
	probe.free()
	if not consumed:
		return
	play_action_animation("give", 1.4)
	_sync_held_item()
	var verb := GameLang.t("Le das de beber", "You give a drink") if itype == "water" else GameLang.t("Le das de comer", "You give food")
	notice.emit(GameLang.t("%s (%s) a %s.", "%s (%s) to %s.") % [verb, iname, peer_label])
	var main := get_tree().current_scene if get_tree() != null else null
	if main != null:
		var net_node = main.get("net")
		if net_node != null and net_node.is_connected:
			if net_node.is_host:
				if main.has_method("_net_feed_other_player"):
					main._net_feed_other_player(target_pid, iname, itype, d_hunger, d_thirst, d_health, is_hot, net_node.get_my_id())
			elif net_node.has_method("feed_other_player"):
				net_node.feed_other_player.rpc_id(1, target_pid, iname, itype, d_hunger, d_thirst, d_health, is_hot)
		if main.has_method("_sync_local_player_inventory"):
			main.call_deferred("_sync_local_player_inventory")

func _fishing_attempt_valid(session: int, rod, origin: Vector3) -> bool:
	if session != _fishing_session or not _is_fishing or is_dead:
		return false
	if rod == null or get_held_item() != rod or rod.is_broken():
		return false
	# En la barca la posicion la lleva el casco: una deriva suave no debe
	# cancelar el lance (el limite de 1 m es para quien pesca a pie).
	if not is_instance_valid(rowing_boat) and global_position.distance_to(origin) > 1.0:
		return false
	var water := _get_fishing_water_state()
	return bool(water.get("near", false)) and bool(water.get("facing", false))

func _has_fishing_rod_in_hand() -> bool:
	var held = get_held_item()
	return held != null and held.item_type == "tool_fishing" and not held.is_broken()

func _get_fishing_water_state() -> Dictionary:
	var result := {"near": false, "facing": false, "point": Vector3.ZERO}
	if is_in_water:
		_fishing_water_cache_pos = Vector3.INF
		return result
	if is_instance_valid(rowing_boat):
		# De pie en la barca el lance cae unos metros por delante, sobre el agua.
		if not _boat_standing:
			return result
		var cast_forward := global_transform.basis * Vector3.FORWARD
		cast_forward.y = 0.0
		if cast_forward.length_squared() < 0.0001:
			return result
		if rowing_boat.has_method("fishing_water_point"):
			var landing: Vector3 = rowing_boat.fishing_water_point(global_position, cast_forward)
			if landing.is_finite():
				return {"near": true, "facing": true, "point": landing}
			return result
		var cast_pos := global_position + cast_forward.normalized() * 4.0
		var boat_main := get_tree().current_scene
		if boat_main == null or not boat_main.has_method("get_river_depth_at"):
			return result
		var depth: float = boat_main.get_river_depth_at(cast_pos)
		if boat_main.has_method("get_sea_depth_at"):
			depth=maxf(depth,boat_main.get_sea_depth_at(cast_pos))
		if depth <= 0.05:
			return result
		result["near"] = true
		result["facing"] = true
		result["point"] = Vector3(cast_pos.x, boat_main.get_river_surface_y_at(cast_pos), cast_pos.z)
		return result
	var pos := global_position
	var main := get_tree().current_scene
	var facing_dir := -global_basis.z
	facing_dir.y = 0
	facing_dir = facing_dir.normalized()
	var coastal := absf(pos.y - Coast.WATER_Y) < 3.0 and Coast.BOUNDS.grow(8.0).has_point(Vector2(pos.x,pos.z))
	if _fishing_water_cache_pos.distance_squared_to(pos) > 0.25 or (coastal and _fishing_water_cache_dir.dot(facing_dir) < .985):
		_fishing_water_cache_pos = pos
		if main == null or not main.has_method("get_nearest_fishing_water_point"):
			_fishing_water_cache = result
			return result
		_fishing_water_cache_dir = facing_dir
		# Cast into the sea ahead, not necessarily towards the single nearest
		# sample on a curved island beach. No new rays for a stationary cast.
		if coastal and main.has_method("get_sea_depth_at"):
			for distance: float in [4.0, 6.0, 8.0]:
				var q := pos + facing_dir * distance
				if main.get_sea_depth_at(q) > .4:
					_fishing_water_cache = {"near":true, "facing":true, "point":Vector3(q.x,Coast.WATER_Y,q.z)}
					return _fishing_water_cache
		var water_info: Dictionary = main.get_nearest_fishing_water_point(pos, 5.0)
		if not bool(water_info.get("valid", false)):
			_fishing_water_cache = result
			return result
		var water_point: Vector3 = water_info.get("point", Vector3.ZERO)
		_fishing_water_cache = {"near": true, "facing": false, "point": water_point}
	var cached: Dictionary = _fishing_water_cache
	if not bool(cached.get("near", false)):
		return result
	var water_point: Vector3 = cached.get("point", Vector3.ZERO)
	var to_water := water_point - pos
	to_water.y = 0.0
	if to_water.length_squared() < 0.0001:
		return result
	result["near"] = true
	result["facing"] = facing_dir.dot(to_water.normalized()) >= 0.25
	result["point"] = water_point
	return result

func _get_aimed_interaction_target():
	if raycast != null and raycast.has_method("get_aimed_interactable"):
		return raycast.get_aimed_interactable(self, camera, _aim_screen_offset)
	return null

func _get_interaction_target():
	if raycast != null and raycast.has_method("get_interactable"):
		return raycast.get_interactable(self, camera, _aim_screen_offset)
	var collider = _get_aim_collider()
	if collider != null:
		return _find_interactable_owner(collider)
	return null

func _get_aim_collider():
	if camera == null or camera.get_world_3d() == null:
		return null
	var viewport := camera.get_viewport()
	if viewport == null:
		return null
	var aim_point := viewport.get_visible_rect().size * 0.5 + _aim_screen_offset
	var origin := camera.project_ray_origin(aim_point)
	var end := origin + camera.project_ray_normal(aim_point) * interaction_distance
	var query := PhysicsRayQueryParameters3D.create(origin, end)
	query.collide_with_areas = true
	query.collide_with_bodies = true
	if _cached_rids_dirty:
		_cached_exclude_rids = [self.get_rid()]
		_collect_child_collision_rids(self, _cached_exclude_rids)
		_cached_rids_dirty = false
	query.exclude = _cached_exclude_rids
	if is_instance_valid(rowing_boat):
		var boat_exclude: Array[RID] = _cached_exclude_rids.duplicate()
		boat_exclude.append(rowing_boat.get_rid())
		_collect_child_collision_rids(rowing_boat, boat_exclude)
		query.exclude = boat_exclude
	var result := camera.get_world_3d().direct_space_state.intersect_ray(query)
	if result.is_empty():
		return null
	return result.get("collider", null)

func _collect_child_collision_rids(node: Node, rids: Array[RID]) -> void:
	for child in node.get_children():
		if child is CollisionObject3D:
			rids.append((child as CollisionObject3D).get_rid())
		_collect_child_collision_rids(child, rids)

func _find_interactable_owner(node):
	var cursor = node
	while cursor != null:
		if cursor.is_in_group("interactable") or cursor.has_method("interact"):
			return cursor
		cursor = cursor.get_parent() if cursor is Node else null
	return null

func get_aim_screen_offset() -> Vector2:
	return _aim_screen_offset

# Only one torch burns at a time: when lighting a stacked torch, split one
# unit off so the unlit remainder keeps stacking and the lit unit stays single.
func _split_torch_for_lighting(held):
	if held == null or int(held.quantity) <= 1 or inventory == null:
		return held
	held.quantity -= 1
	var lit_torch = held.duplicate_stack()
	lit_torch.quantity = 1
	inventory.items.append(lit_torch)
	_held_item_reference = lit_torch
	held_index = inventory.items.size() - 1
	inventory.changed.emit()
	return lit_torch

const HEADLAMP_BEAM_COLOR := Color(0.84, 0.94, 1.0)
const HEADLAMP_SPOT_ENERGY := 6.4
const HEADLAMP_SPOT_RANGE := 48.0
const HEADLAMP_SPOT_ANGLE := 31.0
var _headlamp_spill_light: OmniLight3D
var _headlamp_housing: Node3D
var _headlamp_glow: Node3D

func has_headlamp_equipped() -> bool:
	return str(_equipped_slots.get("headlamp", "")) == GameConst.HEADLAMP_ITEM_NAME

func _ensure_flashlight_node() -> void:
	if flashlight != null and is_instance_valid(flashlight):
		return
	flashlight = SpotLight3D.new()
	flashlight.name = "Flashlight"
	flashlight.visible = false
	var host: Node3D = camera if (not is_puppet and is_instance_valid(camera)) else (third_person_model if third_person_model != null else self)
	host.add_child(flashlight)

func _sync_headlamp_light_pose() -> void:
	if has_headlamp_equipped() and (is_dead or is_sleeping) and is_instance_valid(flashlight):
		flashlight.visible = false
	var active := flashlight != null and is_instance_valid(flashlight) and flashlight.visible and has_headlamp_equipped() and not is_dead and not is_sleeping
	if is_instance_valid(_headlamp_glow):
		_headlamp_glow.visible = active
	if not active:
		if is_instance_valid(_headlamp_spill_light):
			_headlamp_spill_light.visible = false
		if flashlight != null and is_instance_valid(flashlight) and flashlight.is_set_as_top_level():
			flashlight.set_as_top_level(false)
			flashlight.light_energy = 3.0
			flashlight.spot_range = 18.0
			flashlight.spot_angle = 35.0
			flashlight.spot_attenuation = 1.0
			flashlight.spot_angle_attenuation = 1.0
			flashlight.light_color = Color.WHITE
			if is_puppet:
				flashlight.position = Vector3(0.0, 1.35, 0.0)
				flashlight.rotation_degrees = Vector3(-8.0, 180.0, 0.0)
			else:
				flashlight.position = Vector3.ZERO
				flashlight.rotation_degrees = Vector3(-8.0, 0.0, 0.0)
		return
	flashlight.light_color = HEADLAMP_BEAM_COLOR
	flashlight.light_energy = HEADLAMP_SPOT_ENERGY
	flashlight.spot_range = HEADLAMP_SPOT_RANGE
	flashlight.spot_angle = HEADLAMP_SPOT_ANGLE
	flashlight.spot_angle_attenuation = 0.62
	flashlight.spot_attenuation = 0.85
	flashlight.shadow_enabled = false
	flashlight.set_as_top_level(true)
	var lens_pos := global_position + Vector3(0.0, 1.66, 0.0)
	var fwd_flat := -global_basis.z.normalized()
	if third_person_model != null:
		# third_person_model is rotated 180 deg around Y, so its +Z faces character forward
		fwd_flat = third_person_model.global_basis.z.normalized()
	if fwd_flat.length_squared() < 0.001:
		fwd_flat = Vector3.FORWARD
	var look_pitch := deg_to_rad(-6.0)
	if is_instance_valid(_headlamp_housing):
		var l_fwd := _headlamp_housing.global_basis.z.normalized()
		lens_pos = _headlamp_housing.to_global(Vector3(0, 0, 0.073))
		if is_puppet:
			fwd_flat = Vector3(l_fwd.x, 0.0, l_fwd.z).normalized()
			look_pitch = asin(clampf(l_fwd.y, -0.99, 0.99))
	if not is_puppet and is_instance_valid(camera):
		look_pitch = clampf(camera.rotation.x, deg_to_rad(-58.0), deg_to_rad(40.0))
	var beam_dir := (fwd_flat * cos(look_pitch) + Vector3.UP * sin(look_pitch)).normalized()
	flashlight.global_transform = Transform3D(Basis.looking_at(beam_dir, Vector3.UP), lens_pos)
	if not is_instance_valid(_headlamp_spill_light):
		_headlamp_spill_light = OmniLight3D.new()
		_headlamp_spill_light.name = "HeadlampSpill"
		_headlamp_spill_light.shadow_enabled = false
		_headlamp_spill_light.omni_range = 8.5
		_headlamp_spill_light.omni_attenuation = 1.10
		_headlamp_spill_light.light_energy = 1.05
		_headlamp_spill_light.light_color = HEADLAMP_BEAM_COLOR
		add_child(_headlamp_spill_light)
	_headlamp_spill_light.set_as_top_level(true)
	_headlamp_spill_light.global_position = lens_pos + beam_dir * 0.18
	_headlamp_spill_light.visible = true

func _toggle_flashlight() -> void:
	if has_headlamp_equipped():
		_ensure_flashlight_node()
		flashlight.visible = not flashlight.visible
		_sync_headlamp_light_pose()
		notice.emit(GameLang.t("Linterna frontal encendida.", "Tactical headlamp on.") if flashlight.visible else GameLang.t("Linterna frontal apagada.", "Tactical headlamp off."))
		return
	var held = get_held_item()
	if held != null and str(held.item_type) == "tool_torch":
		if held.is_broken():
			notice.emit(GameLang.t("La antorcha está gastada.", "The torch is spent."))
			return
		if held.is_lit_torch():
			held.set_meta("torch_lit", false)
			_update_torch(0.0)
			notice.emit(GameLang.t("Antorcha apagada.", "Torch extinguished."))
			return
		if not inventory.has_item_name("Cerillas"):
			if not inventory.has_item_name("Palo", 2):
				notice.emit(GameLang.t("Necesitas cerillas o 2 palos para encender la antorcha.", "You need matches or 2 sticks to light the torch."))
				return
			play_action_animation("forage", 8.0)
			notice.emit(GameLang.t("Frotando palos para encender antorcha... (8s)", "Rubbing sticks to light torch... (8s)"))
			var _hud = get_parent().get("hud") if get_parent() != null else null
			if _hud != null and _hud.has_method("show_countdown"):
				_hud.show_countdown(GameLang.t("Encendiendo antorcha con palos", "Lighting torch with sticks"), 8.0)
			if not await _await_local_action(8.0):
				return
			if not inventory.has_item_name("Palo", 2) or get_held_item() != held:
				return
			inventory.consume_item_name("Palo", 2)
			inventory.changed.emit()
			held = _split_torch_for_lighting(held)
			held.set_meta("torch_lit", true)
			_update_torch(0.0)
			notice.emit(GameLang.t("Antorcha encendida frotando palos.", "Torch lit by rubbing sticks."))
			return
		inventory.consume_match_charge()
		inventory.changed.emit()
		held = _split_torch_for_lighting(held)
		held.set_meta("torch_lit", true)
		_update_torch(0.0)
		notice.emit(GameLang.t("Antorcha encendida con cerillas.", "Torch lit with matches."))
		return
	if not inventory.has_item_type("tool"):
		notice.emit(GameLang.t("No llevas una linterna frontal equipada.", "You have no headlamp equipped."))
		return
	if flashlight.visible:
		flashlight.visible = false
		_sync_headlamp_light_pose()
		_sync_held_item()
		notice.emit(GameLang.t("Linterna apagada.", "Flashlight off."))
		return
	if flashlight_charge <= 0.0:
		if inventory.consume_one_type("battery"):
			flashlight_charge = 90.0
			notice.emit(GameLang.t("Pilas colocadas.", "Batteries installed."))
		else:
			notice.emit(GameLang.t("No quedan pilas.", "No batteries left."))
			return
	flashlight.visible = true
	_sync_headlamp_light_pose()
	_sync_held_item()
	notice.emit(GameLang.t("Linterna encendida.", "Flashlight on."))

func _update_flashlight(delta: float) -> void:
	if flashlight == null:
		return
	if has_headlamp_equipped():
		_sync_headlamp_light_pose()
		return
	if is_instance_valid(_headlamp_spill_light) and _headlamp_spill_light.visible:
		_headlamp_spill_light.visible = false
	if flashlight.visible and not is_puppet:
		flashlight_charge = max(0.0, flashlight_charge - delta)
		flashlight.light_energy = 1.1 + 2.2 * (flashlight_charge / 90.0)
		if flashlight_charge <= 0.0:
			flashlight.visible = false
			_sync_held_item()
			notice.emit(GameLang.t("La linterna se queda sin pilas.", "The flashlight runs out of batteries."))

var _torch_arm_active := false
var _torch_arm_bone_idx := -1
var _torch_forearm_bone_idx := -1
var _torch_hand_bone_idx := -1
var _torch_pose_connected := false

func _load_drink_animation() -> void:
	if _drink_animation_loaded:
		return
	_drink_animation_loaded = true
	if third_person_animation_player == null:
		return
	var skel := _find_skeleton(third_person_model)
	if skel == null:
		return
	if not ResourceLoader.exists(DRINK_ANIMATION_GLB):
		return
	var loaded = load(DRINK_ANIMATION_GLB)
	if not loaded is PackedScene:
		return
	var instance = (loaded as PackedScene).instantiate()
	if not instance is Node3D:
		if instance != null:
			instance.queue_free()
		return
	var src_skeleton := _find_skeleton(instance)
	var src_anim_player := _find_animation_player(instance)
	if src_anim_player == null:
		instance.queue_free()
		return
	var best_anim: Animation = null
	var best_length := 0.0
	for src_anim_name in src_anim_player.get_animation_list():
		var candidate: Animation = src_anim_player.get_animation(src_anim_name)
		if candidate == null:
			continue
		if candidate.length > best_length:
			best_length = candidate.length
			best_anim = candidate
	if best_anim == null:
		instance.queue_free()
		return
	var copied := best_anim.duplicate(true)
	copied.loop_mode = Animation.LOOP_LINEAR
	copied.step = 0.0166667
	_retarget_animation_to_character_skeleton(copied)
	_retarget_rotation_tracks_with_source(copied, skel, src_skeleton)
	_remove_non_hips_position_tracks(copied, false, 0.0)
	_smooth_loop_boundary(copied)
	instance.queue_free()
	var drink_lib: AnimationLibrary = AnimationLibrary.new()
	drink_lib.add_animation(THIRD_PERSON_EXTERNAL_DRINK_ANIMATION, copied)
	third_person_animation_player.add_animation_library("drink", drink_lib)
	if third_person_animation_player.has_animation("drink/" + THIRD_PERSON_EXTERNAL_DRINK_ANIMATION):
		third_person_drink_animation = "drink/" + THIRD_PERSON_EXTERNAL_DRINK_ANIMATION
		_drink_animation_length = copied.length

func _load_punch_animation() -> void:
	if _punch_animation_loaded:
		return
	_punch_animation_loaded = true
	if third_person_animation_player == null:
		return
	var skel := _find_skeleton(third_person_model)
	if skel == null:
		return
	if not ResourceLoader.exists(PUNCH_ANIMATION_GLB):
		return
	var loaded = load(PUNCH_ANIMATION_GLB)
	if not loaded is PackedScene:
		return
	var instance = (loaded as PackedScene).instantiate()
	if not instance is Node3D:
		if instance != null:
			instance.queue_free()
		return
	var src_skeleton := _find_skeleton(instance)
	var src_anim_player := _find_animation_player(instance)
	if src_anim_player == null:
		instance.queue_free()
		return
	var best_anim: Animation = null
	var best_length := 0.0
	for src_anim_name in src_anim_player.get_animation_list():
		var candidate: Animation = src_anim_player.get_animation(src_anim_name)
		if candidate == null:
			continue
		if candidate.length > best_length:
			best_length = candidate.length
			best_anim = candidate
	if best_anim == null:
		instance.queue_free()
		return
	var copied := best_anim.duplicate(true)
	copied.loop_mode = Animation.LOOP_NONE
	copied.step = 0.0166667
	_retarget_animation_to_character_skeleton(copied)
	_retarget_rotation_tracks_with_source(copied, skel, src_skeleton)
	_remove_non_hips_position_tracks(copied, false, 0.0)
	instance.queue_free()
	var punch_lib: AnimationLibrary = AnimationLibrary.new()
	punch_lib.add_animation(THIRD_PERSON_EXTERNAL_PUNCH_ANIMATION, copied)
	third_person_animation_player.add_animation_library("punch", punch_lib)
	if third_person_animation_player.has_animation("punch/" + THIRD_PERSON_EXTERNAL_PUNCH_ANIMATION):
		third_person_punch_animation = "punch/" + THIRD_PERSON_EXTERNAL_PUNCH_ANIMATION

func _load_melee_death_animation() -> void:
	if _melee_death_animation_loaded:
		return
	_melee_death_animation_loaded = true
	if third_person_animation_player == null:
		return
	var skel := _find_skeleton(third_person_model)
	if skel == null:
		return
	if not ResourceLoader.exists(MELEE_DEATH_ANIMATION_GLB):
		return
	var loaded = load(MELEE_DEATH_ANIMATION_GLB)
	if not loaded is PackedScene:
		return
	var instance = (loaded as PackedScene).instantiate()
	if not instance is Node3D:
		if instance != null:
			instance.queue_free()
		return
	var src_skeleton := _find_skeleton(instance)
	var src_anim_player := _find_animation_player(instance)
	if src_anim_player == null:
		instance.queue_free()
		return
	var best_anim: Animation = null
	var best_length := 0.0
	for src_anim_name in src_anim_player.get_animation_list():
		var candidate: Animation = src_anim_player.get_animation(src_anim_name)
		if candidate == null:
			continue
		if candidate.length > best_length:
			best_length = candidate.length
			best_anim = candidate
	if best_anim == null:
		instance.queue_free()
		return
	var copied := best_anim.duplicate(true)
	copied.loop_mode = Animation.LOOP_NONE
	copied.step = 0.0166667
	_retarget_animation_to_character_skeleton(copied)
	_retarget_rotation_tracks_with_source(copied, skel, src_skeleton)
	# Lock every position track to rest (hips included), then write the hips
	# fall back in — converted through world space because the rig's skeleton
	# axes differ from plain Y-up (the vertical drop lives in skeleton +Z).
	_remove_non_hips_position_tracks(copied, false, 0.0)
	_retarget_death_hips_track(copied, skel, best_anim, src_skeleton, instance)
	instance.queue_free()
	var death_lib: AnimationLibrary = AnimationLibrary.new()
	death_lib.add_animation(THIRD_PERSON_EXTERNAL_MELEE_DEATH_ANIMATION, copied)
	third_person_animation_player.add_animation_library("melee_death", death_lib)
	if third_person_animation_player.has_animation("melee_death/" + THIRD_PERSON_EXTERNAL_MELEE_DEATH_ANIMATION):
		third_person_melee_death_animation = "melee_death/" + THIRD_PERSON_EXTERNAL_MELEE_DEATH_ANIMATION

func _load_hit_animation() -> void:
	if _hit_animation_loaded:
		return
	_hit_animation_loaded = true
	if third_person_animation_player == null:
		return
	var skel := _find_skeleton(third_person_model)
	if skel == null:
		return
	if not ResourceLoader.exists(HIT_ANIMATION_GLB):
		return
	var loaded = load(HIT_ANIMATION_GLB)
	if not loaded is PackedScene:
		return
	var instance = (loaded as PackedScene).instantiate()
	if not instance is Node3D:
		if instance != null:
			instance.queue_free()
		return
	var src_skeleton := _find_skeleton(instance)
	var src_anim_player := _find_animation_player(instance)
	if src_anim_player == null:
		instance.queue_free()
		return
	var best_anim: Animation = null
	var best_length := 0.0
	for src_anim_name in src_anim_player.get_animation_list():
		var candidate: Animation = src_anim_player.get_animation(src_anim_name)
		if candidate == null:
			continue
		if candidate.length > best_length:
			best_length = candidate.length
			best_anim = candidate
	if best_anim == null:
		instance.queue_free()
		return
	var copied := best_anim.duplicate(true)
	copied.loop_mode = Animation.LOOP_NONE
	copied.step = 0.0166667
	_retarget_animation_to_character_skeleton(copied)
	_retarget_rotation_tracks_with_source(copied, skel, src_skeleton)
	_remove_non_hips_position_tracks(copied, false, 0.0)
	instance.queue_free()
	var hit_lib: AnimationLibrary = AnimationLibrary.new()
	hit_lib.add_animation(THIRD_PERSON_EXTERNAL_HIT_ANIMATION, copied)
	third_person_animation_player.add_animation_library("hit", hit_lib)
	if third_person_animation_player.has_animation("hit/" + THIRD_PERSON_EXTERNAL_HIT_ANIMATION):
		third_person_hit_animation = "hit/" + THIRD_PERSON_EXTERNAL_HIT_ANIMATION

func _load_shot_animation() -> void:
	if _shot_animation_loaded:
		return
	_shot_animation_loaded = true
	if third_person_animation_player == null:
		return
	var skel := _find_skeleton(third_person_model)
	if skel == null:
		return
	if not ResourceLoader.exists(SHOT_ANIMATION_GLB):
		return
	var loaded = load(SHOT_ANIMATION_GLB)
	if not loaded is PackedScene:
		return
	var instance = (loaded as PackedScene).instantiate()
	if not instance is Node3D:
		if instance != null:
			instance.queue_free()
		return
	var src_skeleton := _find_skeleton(instance)
	var src_anim_player := _find_animation_player(instance)
	if src_anim_player == null:
		instance.queue_free()
		return
	var best_anim: Animation = null
	var best_length := 0.0
	for src_anim_name in src_anim_player.get_animation_list():
		var candidate: Animation = src_anim_player.get_animation(src_anim_name)
		if candidate == null:
			continue
		if candidate.length > best_length:
			best_length = candidate.length
			best_anim = candidate
	if best_anim == null:
		instance.queue_free()
		return
	var copied := best_anim.duplicate(true)
	copied.loop_mode = Animation.LOOP_NONE
	copied.step = 0.0166667
	_retarget_animation_to_character_skeleton(copied)
	_retarget_rotation_tracks_with_source(copied, skel, src_skeleton)
	_remove_non_hips_position_tracks(copied, false, 0.0)
	instance.queue_free()
	var shot_lib: AnimationLibrary = AnimationLibrary.new()
	shot_lib.add_animation(THIRD_PERSON_EXTERNAL_SHOT_ANIMATION, copied)
	third_person_animation_player.add_animation_library("shot", shot_lib)
	if third_person_animation_player.has_animation("shot/" + THIRD_PERSON_EXTERNAL_SHOT_ANIMATION):
		third_person_shot_animation = "shot/" + THIRD_PERSON_EXTERNAL_SHOT_ANIMATION

func _load_give_food_animation() -> void:
	if _give_animation_loaded:
		return
	_give_animation_loaded = true
	if third_person_animation_player == null:
		return
	var skel := _find_skeleton(third_person_model)
	if skel == null:
		return
	if not ResourceLoader.exists(GIVE_FOOD_ANIMATION_GLB):
		return
	var loaded = load(GIVE_FOOD_ANIMATION_GLB)
	if not loaded is PackedScene:
		return
	var instance = (loaded as PackedScene).instantiate()
	if not instance is Node3D:
		if instance != null:
			instance.queue_free()
		return
	var src_skeleton := _find_skeleton(instance)
	var src_anim_player := _find_animation_player(instance)
	if src_anim_player == null:
		instance.queue_free()
		return
	var best_anim: Animation = null
	var best_length := 0.0
	for src_anim_name in src_anim_player.get_animation_list():
		var candidate: Animation = src_anim_player.get_animation(src_anim_name)
		if candidate == null:
			continue
		if candidate.length > best_length:
			best_length = candidate.length
			best_anim = candidate
	if best_anim == null:
		instance.queue_free()
		return
	var copied := best_anim.duplicate(true)
	copied.loop_mode = Animation.LOOP_NONE
	copied.step = 0.0166667
	_retarget_animation_to_character_skeleton(copied)
	_retarget_rotation_tracks_with_source(copied, skel, src_skeleton)
	_remove_non_hips_position_tracks(copied, false, 0.0)
	instance.queue_free()
	var give_lib: AnimationLibrary = AnimationLibrary.new()
	give_lib.add_animation(THIRD_PERSON_EXTERNAL_GIVE_ANIMATION, copied)
	third_person_animation_player.add_animation_library("give", give_lib)
	if third_person_animation_player.has_animation("give/" + THIRD_PERSON_EXTERNAL_GIVE_ANIMATION):
		third_person_give_animation = "give/" + THIRD_PERSON_EXTERNAL_GIVE_ANIMATION

func _load_bow_animations() -> void:
	if third_person_animation_player == null:
		return
	var skel := _find_skeleton(third_person_model)
	if skel == null:
		return
	var bow_lib := AnimationLibrary.new()
	var clips := {
		THIRD_PERSON_EXTERNAL_BOW_SHOOT_ANIMATION: [BOW_SHOOT_ANIMATION_GLB, Animation.LOOP_NONE],
		THIRD_PERSON_EXTERNAL_BOW_AIM_IDLE_ANIMATION: [BOW_AIM_IDLE_ANIMATION_GLB, Animation.LOOP_LINEAR],
		THIRD_PERSON_EXTERNAL_BOW_AIM_WALK_ANIMATION: [BOW_AIM_WALK_ANIMATION_GLB, Animation.LOOP_LINEAR],
	}
	for anim_key in clips:
		var glb_path: String = clips[anim_key][0]
		var loop_mode: int = clips[anim_key][1]
		if not ResourceLoader.exists(glb_path):
			continue
		var loaded = load(glb_path)
		if not (loaded is PackedScene):
			continue
		var instance = (loaded as PackedScene).instantiate()
		if not (instance is Node3D):
			if instance != null:
				instance.queue_free()
			continue
		var src_skeleton := _find_skeleton(instance)
		var src_anim_player := _find_animation_player(instance)
		var best_anim: Animation = null
		var best_length := 0.0
		if src_anim_player != null:
			for src_anim_name in src_anim_player.get_animation_list():
				var candidate: Animation = src_anim_player.get_animation(src_anim_name)
				if candidate != null and candidate.length > best_length:
					best_length = candidate.length
					best_anim = candidate
		if best_anim != null:
			var copied := best_anim.duplicate(true)
			copied.loop_mode = loop_mode
			copied.step = 0.0166667
			_retarget_animation_to_character_skeleton(copied)
			_retarget_rotation_tracks_with_source(copied, skel, src_skeleton)
			_remove_non_hips_position_tracks(copied, false, 0.0)
			bow_lib.add_animation(anim_key, copied)
		instance.queue_free()
	if bow_lib.get_animation_list().size() > 0:
		third_person_animation_player.add_animation_library("bow", bow_lib)
	if third_person_animation_player.has_animation("bow/" + THIRD_PERSON_EXTERNAL_BOW_SHOOT_ANIMATION):
		_bow_shoot_animation = "bow/" + THIRD_PERSON_EXTERNAL_BOW_SHOOT_ANIMATION
	if third_person_animation_player.has_animation("bow/" + THIRD_PERSON_EXTERNAL_BOW_AIM_IDLE_ANIMATION):
		_bow_aim_idle_animation = "bow/" + THIRD_PERSON_EXTERNAL_BOW_AIM_IDLE_ANIMATION
	if third_person_animation_player.has_animation("bow/" + THIRD_PERSON_EXTERNAL_BOW_AIM_WALK_ANIMATION):
		_bow_aim_walk_animation = "bow/" + THIRD_PERSON_EXTERNAL_BOW_AIM_WALK_ANIMATION

func _load_torch_animations() -> void:
	if _torch_animations_loaded:
		return
	if third_person_animation_player == null:
		return
	var skel := _find_skeleton(third_person_model)
	if skel == null:
		return
	var torch_lib: AnimationLibrary = AnimationLibrary.new()
	var torch_anims := {
		THIRD_PERSON_EXTERNAL_TORCH_IDLE_ANIMATION: TORCH_IDLE_FBX,
		THIRD_PERSON_EXTERNAL_TORCH_WALK_ANIMATION: TORCH_WALK_FBX,
		THIRD_PERSON_EXTERNAL_TORCH_RUN_ANIMATION: TORCH_RUN_FBX,
		THIRD_PERSON_EXTERNAL_TORCH_TURN_LEFT_ANIMATION: TORCH_TURN_LEFT_FBX,
		THIRD_PERSON_EXTERNAL_TORCH_TURN_RIGHT_ANIMATION: TORCH_TURN_RIGHT_FBX,
		THIRD_PERSON_EXTERNAL_TORCH_CROUCH_TURN_LEFT_ANIMATION: TORCH_CROUCH_TURN_LEFT_FBX,
		THIRD_PERSON_EXTERNAL_TORCH_CROUCH_TURN_RIGHT_ANIMATION: TORCH_CROUCH_TURN_RIGHT_FBX,
		THIRD_PERSON_EXTERNAL_TORCH_CROUCH_IDLE_ANIMATION: TORCH_CROUCH_IDLE_FBX,
		THIRD_PERSON_EXTERNAL_TORCH_CROUCH_WALK_ANIMATION: TORCH_CROUCH_WALK_FBX,
	}
	for anim_name in torch_anims:
		var fbx_path: String = torch_anims[anim_name]
		if not ResourceLoader.exists(fbx_path):
			continue
		var loaded = load(fbx_path)
		if loaded is PackedScene:
			var instance = (loaded as PackedScene).instantiate()
			if instance is Node3D:
				var src_skeleton := _find_skeleton(instance)
				var src_anim_player := _find_animation_player(instance)
				if src_anim_player != null:
					var src_lib_names := src_anim_player.get_animation_list()
					# Find the longest animation (skip "Take 001" which is a 0.001s rest pose)
					var best_anim: Animation = null
					var best_length := 0.0
					for src_anim_name in src_lib_names:
						var candidate: Animation = src_anim_player.get_animation(src_anim_name)
						if candidate == null:
							continue
						if candidate.length > best_length:
							best_length = candidate.length
							best_anim = candidate
					if best_anim != null:
						var copied := best_anim.duplicate(true)
						copied.loop_mode = Animation.LOOP_LINEAR
						copied.step = 0.0166667
						var track_count_before: int = copied.get_track_count()
						_retarget_animation_to_character_skeleton(copied)
						var resolved_count := 0
						var unresolved_count := 0
						for ti in range(copied.get_track_count()):
							var tp := str(copied.track_get_path(ti))
							var bn := _extract_mixamo_bone_name(tp)
							if not bn.is_empty():
								if skel.find_bone(bn) >= 0:
									resolved_count += 1
								else:
									unresolved_count += 1
						# Torch GLBs have a different skeleton (mixamorig5_) with different rest pose
						# and scale, so always retarget rotations using the source skeleton and remove position tracks
						_retarget_rotation_tracks_with_source(copied, skel, src_skeleton)
						var is_crouch_anim: bool = anim_name.find("Crouch") >= 0
						_remove_non_hips_position_tracks(copied, false, 0.0, is_crouch_anim)
						_smooth_loop_boundary(copied)
						torch_lib.add_animation(anim_name, copied)
				else:
					pass
			instance.queue_free()
	if torch_lib.get_animation_list().size() > 0:
		third_person_animation_player.add_animation_library("torch", torch_lib)
		if third_person_animation_player.has_animation("torch/" + THIRD_PERSON_EXTERNAL_TORCH_IDLE_ANIMATION):
			_torch_idle_animation = "torch/" + THIRD_PERSON_EXTERNAL_TORCH_IDLE_ANIMATION
		if third_person_animation_player.has_animation("torch/" + THIRD_PERSON_EXTERNAL_TORCH_WALK_ANIMATION):
			_torch_walk_animation = "torch/" + THIRD_PERSON_EXTERNAL_TORCH_WALK_ANIMATION
		if third_person_animation_player.has_animation("torch/" + THIRD_PERSON_EXTERNAL_TORCH_RUN_ANIMATION):
			_torch_run_animation = "torch/" + THIRD_PERSON_EXTERNAL_TORCH_RUN_ANIMATION
		if third_person_animation_player.has_animation("torch/" + THIRD_PERSON_EXTERNAL_TORCH_TURN_LEFT_ANIMATION):
			_torch_turn_left_animation = "torch/" + THIRD_PERSON_EXTERNAL_TORCH_TURN_LEFT_ANIMATION
		if third_person_animation_player.has_animation("torch/" + THIRD_PERSON_EXTERNAL_TORCH_TURN_RIGHT_ANIMATION):
			_torch_turn_right_animation = "torch/" + THIRD_PERSON_EXTERNAL_TORCH_TURN_RIGHT_ANIMATION
		if third_person_animation_player.has_animation("torch/" + THIRD_PERSON_EXTERNAL_TORCH_CROUCH_IDLE_ANIMATION):
			_torch_crouch_idle_animation = "torch/" + THIRD_PERSON_EXTERNAL_TORCH_CROUCH_IDLE_ANIMATION
		if third_person_animation_player.has_animation("torch/" + THIRD_PERSON_EXTERNAL_TORCH_CROUCH_WALK_ANIMATION):
			_torch_crouch_walk_animation = "torch/" + THIRD_PERSON_EXTERNAL_TORCH_CROUCH_WALK_ANIMATION
		if third_person_animation_player.has_animation("torch/" + THIRD_PERSON_EXTERNAL_TORCH_CROUCH_TURN_LEFT_ANIMATION):
			_torch_crouch_turn_left_animation = "torch/" + THIRD_PERSON_EXTERNAL_TORCH_CROUCH_TURN_LEFT_ANIMATION
		if third_person_animation_player.has_animation("torch/" + THIRD_PERSON_EXTERNAL_TORCH_CROUCH_TURN_RIGHT_ANIMATION):
			_torch_crouch_turn_right_animation = "torch/" + THIRD_PERSON_EXTERNAL_TORCH_CROUCH_TURN_RIGHT_ANIMATION
	_torch_animations_loaded = true

# Recarga de fusil y pasos laterales apuntando (Mixamo, mismo esqueleto
# mixamorig_ que el resto de la libreria externa). Los clips se eligen por
# nombre: cada GLB trae el take base compartido mas los takes reales.
func _load_rifle_motion_animations() -> void:
	if _rifle_motion_anims_loaded or third_person_animation_player == null:
		return
	_rifle_motion_anims_loaded = true
	var target_skel := _find_skeleton(third_person_model)
	if target_skel == null:
		return
	# La huella del esqueleto (modelo + nº de huesos) distingue variantes con
	# distinto rest pose: solo esas necesitan una libreria retargeteada propia.
	var cache_key := "%s|%s|%d" % [str(is_custom_character), target_skel.name, target_skel.get_bone_count()]
	var motion_lib: AnimationLibrary = _rifle_motion_lib_cache.get(cache_key)
	if motion_lib != null:
		third_person_animation_player.add_animation_library("rifle_motion", motion_lib)
		if third_person_animation_player.has_animation("rifle_motion/" + THIRD_PERSON_EXTERNAL_RIFLE_RELOAD_ANIMATION):
			_rifle_reload_animation = "rifle_motion/" + THIRD_PERSON_EXTERNAL_RIFLE_RELOAD_ANIMATION
		if third_person_animation_player.has_animation("rifle_motion/" + THIRD_PERSON_EXTERNAL_RIFLE_STRAFE_LEFT_ANIMATION):
			_rifle_strafe_left_animation = "rifle_motion/" + THIRD_PERSON_EXTERNAL_RIFLE_STRAFE_LEFT_ANIMATION
		if third_person_animation_player.has_animation("rifle_motion/" + THIRD_PERSON_EXTERNAL_RIFLE_STRAFE_RIGHT_ANIMATION):
			_rifle_strafe_right_animation = "rifle_motion/" + THIRD_PERSON_EXTERNAL_RIFLE_STRAFE_RIGHT_ANIMATION
		return
	motion_lib = AnimationLibrary.new()
	for anim_name in RIFLE_MOTION_ANIM_SOURCES:
		var spec: Array = RIFLE_MOTION_ANIM_SOURCES[anim_name]
		if not ResourceLoader.exists(spec[0]):
			continue
		var loaded = load(spec[0])
		if not (loaded is PackedScene):
			continue
		var instance = (loaded as PackedScene).instantiate()
		var src_skeleton := _find_skeleton(instance)
		var src_anim_player := _find_animation_player(instance)
		if src_anim_player != null and src_skeleton != null and src_anim_player.has_animation(spec[1]):
			var src_anim: Animation = src_anim_player.get_animation(spec[1])
			var copied := src_anim.duplicate(true)
			copied.loop_mode = Animation.LOOP_NONE if anim_name == THIRD_PERSON_EXTERNAL_RIFLE_RELOAD_ANIMATION else Animation.LOOP_LINEAR
			copied.step = 0.0166667
			_retarget_animation_to_character_skeleton(copied)
			if is_custom_character:
				_retarget_rotation_tracks_with_source(copied, target_skel, src_skeleton)
				_remove_non_hips_position_tracks(copied, false, 0.0)
			else:
				_remove_root_motion_drift(copied, target_skel)
			_smooth_loop_boundary(copied)
			motion_lib.add_animation(anim_name, copied)
		instance.queue_free()
	if motion_lib.get_animation_list().size() > 0:
		_rifle_motion_lib_cache[cache_key] = motion_lib
		third_person_animation_player.add_animation_library("rifle_motion", motion_lib)
		if third_person_animation_player.has_animation("rifle_motion/" + THIRD_PERSON_EXTERNAL_RIFLE_RELOAD_ANIMATION):
			_rifle_reload_animation = "rifle_motion/" + THIRD_PERSON_EXTERNAL_RIFLE_RELOAD_ANIMATION
		if third_person_animation_player.has_animation("rifle_motion/" + THIRD_PERSON_EXTERNAL_RIFLE_STRAFE_LEFT_ANIMATION):
			_rifle_strafe_left_animation = "rifle_motion/" + THIRD_PERSON_EXTERNAL_RIFLE_STRAFE_LEFT_ANIMATION
		if third_person_animation_player.has_animation("rifle_motion/" + THIRD_PERSON_EXTERNAL_RIFLE_STRAFE_RIGHT_ANIMATION):
			_rifle_strafe_right_animation = "rifle_motion/" + THIRD_PERSON_EXTERNAL_RIFLE_STRAFE_RIGHT_ANIMATION

func _set_rod_overlay_mesh_visibility(node: Node) -> void:
	if node is MeshInstance3D:
		var mesh_instance := node as MeshInstance3D
		var is_character_mesh := mesh_instance.skin != null or not mesh_instance.skeleton.is_empty()
		mesh_instance.visible = not is_character_mesh
	for child in node.get_children():
		_set_rod_overlay_mesh_visibility(child)

func _cache_normal_fishing_rod_pose(instance: Node3D, anim_player: AnimationPlayer, source_animation: String) -> void:
	var source_rod := instance.find_child("FishingRod", true, false) as Node3D
	var source_skeleton := _find_skeleton(instance)
	var source_clip := anim_player.get_animation(source_animation)
	if source_rod == null or source_skeleton == null or source_clip == null:
		return
	var hand_bone := -1
	for bone_name in ["mixamorig:RightHand", "mixamorig_RightHand", "RightHand"]:
		hand_bone = source_skeleton.find_bone(bone_name)
		if hand_bone != -1:
			break
	if hand_bone == -1:
		return

	# Use the final authored pose of the start-fishing clip. Both transforms
	# are converted to the imported scene root, so the result can be applied
	# directly below HandsSocket on the in-game character.
	anim_player.play(source_animation)
	anim_player.seek(source_clip.length, true)
	source_skeleton.force_update_all_bone_transforms()
	var root_inverse := instance.global_transform.affine_inverse()
	var hand_transform := root_inverse * (source_skeleton.global_transform * source_skeleton.get_bone_global_pose(hand_bone))
	var source_socket_transform := hand_transform
	source_socket_transform.origin += _hand_socket_offset
	# The imported Mixamo skeleton carries a 0.01 basis scale. HandsSocket is
	# updated with the hand rotation and position only, so remove that import
	# scale before calculating the rod's local transform. This keeps the rod's
	# own 0.01 scale instead of expanding its geometry 100 times in-game.
	source_socket_transform.basis = source_socket_transform.basis.orthonormalized()
	var rod_transform := root_inverse * source_rod.global_transform
	_normal_fishing_rod_source = source_rod
	_normal_fishing_rod_hand_transform = source_socket_transform.affine_inverse() * rod_transform
	# Place the handle through the centre of the adapted character's palm. The
	# authored fishing pose leaves the rod offset from the wrist when reused by
	# the normal idle/walk animations.
	_normal_fishing_rod_hand_transform.origin += NORMAL_FISHING_ROD_GRIP_CORRECTION
	_normal_fishing_rod_pose_ready = true
	anim_player.seek(0.0, true)
	anim_player.pause()

func _register_rod_visual_overlay(key: String, instance: Node3D, anim_player: AnimationPlayer, source_animation: String) -> bool:
	if third_person_model == null or instance == null or anim_player == null or source_animation.is_empty():
		return false
	var has_socket := instance.find_child("FishingRodSocket", true, false) != null
	var has_line := instance.find_child("Hilo de pesca", true, false) != null
	if not has_socket and not has_line:
		return false
	_set_rod_overlay_mesh_visibility(instance)
	instance.name = "RodVisual_" + key
	instance.position = Vector3.ZERO
	instance.rotation = Vector3.ZERO
	instance.scale = Vector3.ONE
	instance.visible = false
	third_person_model.add_child(instance)
	if key == THIRD_PERSON_EXTERNAL_ROD_FISH_END_ANIMATION:
		var hooked := instance.find_child("Pez_capturado", true, false) as Node3D
		if hooked != null:
			var length := _hierarchy_local_aabb(hooked).size.y * hooked.global_basis.get_scale().y
			if length > .001:
				hooked.scale *= GameConst.CATCH_LENGTH / length
	anim_player.play(source_animation)
	anim_player.seek(0.0, true)
	anim_player.pause()
	if key == THIRD_PERSON_EXTERNAL_ROD_FISH_START_ANIMATION:
		_cache_normal_fishing_rod_pose(instance, anim_player, source_animation)
	_rod_visual_overlays[key] = {
		"root": instance,
		"player": anim_player,
		"animation": source_animation,
	}
	return true

func _set_normal_fishing_rod_visible(value: bool) -> void:
	if third_person_hand_item_root == null:
		return
	var normal_rod := third_person_hand_item_root.get_node_or_null("ThirdPersonFishingRod") as Node3D
	if normal_rod != null:
		normal_rod.visible = value

func _activate_rod_visual_overlay(key: String) -> void:
	_deactivate_rod_visual_overlay()
	if not _rod_visual_overlays.has(key):
		return
	var info: Dictionary = _rod_visual_overlays[key]
	var visual_root := info.get("root") as Node3D
	var visual_player := info.get("player") as AnimationPlayer
	var visual_animation := str(info.get("animation", ""))
	if visual_root == null or visual_player == null or visual_animation.is_empty():
		return
	_active_rod_visual_key = key
	_active_rod_visual_root = visual_root
	_active_rod_visual_player = visual_player
	_active_rod_visual_animation = visual_animation
	visual_root.visible = true
	visual_player.play(visual_animation)
	visual_player.seek(0.0, true)
	visual_player.pause()
	_set_normal_fishing_rod_visible(false)

func _deactivate_rod_visual_overlay() -> void:
	if _active_rod_visual_player != null and is_instance_valid(_active_rod_visual_player):
		_active_rod_visual_player.stop()
	if _active_rod_visual_root != null and is_instance_valid(_active_rod_visual_root):
		_active_rod_visual_root.visible = false
	_active_rod_visual_key = ""
	_active_rod_visual_root = null
	_active_rod_visual_player = null
	_active_rod_visual_animation = ""
	_set_normal_fishing_rod_visible(_has_fishing_rod)

func _update_puppet_rod_visual() -> void:
	# Pose and equipment arrive independently. The remote has no local
	# fishing timer or inventory; follow the actual clip after both updates.
	var key := ""
	if not is_dead and _has_fishing_rod and _puppet_anim.begins_with("rod/") \
			and third_person_animation_player != null and third_person_animation_player.assigned_animation == _puppet_anim:
		key = _puppet_anim.trim_prefix("rod/")
	if key != _active_rod_visual_key:
		_activate_rod_visual_overlay(key)
	if _active_rod_visual_player != null:
		_sync_rod_visual_time()

func _update_rod_visual_overlay() -> void:
	if _active_rod_visual_root == null or _active_rod_visual_player == null:
		return
	if not is_instance_valid(_active_rod_visual_root) or not is_instance_valid(_active_rod_visual_player):
		_deactivate_rod_visual_overlay()
		return
	var is_matching_action := false
	if _active_rod_visual_key == THIRD_PERSON_EXTERNAL_ROD_FISH_START_ANIMATION:
		is_matching_action = third_person_action_animation == _rod_fish_start_animation
	elif _active_rod_visual_key == THIRD_PERSON_EXTERNAL_ROD_FISH_END_ANIMATION:
		is_matching_action = third_person_action_animation == _rod_fish_end_animation
	elif _active_rod_visual_key == THIRD_PERSON_EXTERNAL_ROD_CAST_ANIMATION:
		is_matching_action = third_person_action_animation == _rod_cast_animation
	elif _active_rod_visual_key == THIRD_PERSON_EXTERNAL_ROD_IDLE_ANIMATION:
		is_matching_action = _is_fishing_idle and third_person_animation_player.current_animation == _rod_idle_animation
	var needs_action_timer := _active_rod_visual_key != THIRD_PERSON_EXTERNAL_ROD_IDLE_ANIMATION
	if not _has_fishing_rod_in_hand() or not is_matching_action or (needs_action_timer and third_person_action_timer <= 0.0):
		_deactivate_rod_visual_overlay()
		return
	_sync_rod_visual_time()

func _sync_rod_visual_time() -> void:
	var visual_animation := _active_rod_visual_player.get_animation(_active_rod_visual_animation)
	if visual_animation == null or third_person_animation_player == null:
		_deactivate_rod_visual_overlay()
		return
	var synchronized_time := clampf(third_person_animation_player.current_animation_position, 0.0, visual_animation.length)
	_active_rod_visual_player.seek(synchronized_time, true)

func _remove_rod_visual_tracks_from_character_animation(animation: Animation) -> void:
	for track_index in range(animation.get_track_count() - 1, -1, -1):
		var path_text := str(animation.track_get_path(track_index))
		if _extract_mixamo_bone_name(path_text).is_empty():
			animation.remove_track(track_index)

func _load_rod_animations() -> void:
	if _rod_animations_loaded or _rod_animations_loading:
		return
	if third_person_animation_player == null:
		return
	var skel := _find_skeleton(third_person_model)
	if skel == null:
		return
	_rod_animations_loading = true
	# Load synchronously — called only when fishing starts, not when equipping.
	_load_rod_animations_deferred()

func _preload_rod_pose() -> void:
	# Pre-cache the fishing rod pose from the fish_start GLB so the rod is
	# held correctly when equipped, without loading all animation GLBs.
	if _normal_fishing_rod_pose_ready:
		return
	if not ResourceLoader.exists(ROD_FISH_START_GLB):
		return
	var loaded = load(ROD_FISH_START_GLB)
	if not (loaded is PackedScene):
		return
	var instance = (loaded as PackedScene).instantiate()
	if not (instance is Node3D):
		return
	add_child(instance)
	instance.visible = false
	var src_anim_player := _find_animation_player(instance)
	var src_skeleton := _find_skeleton(instance)
	if src_anim_player != null and src_skeleton != null:
		var src_lib_names := src_anim_player.get_animation_list()
		var best_anim: Animation = null
		var best_source_animation := ""
		var best_length := 0.0
		for src_anim_name in src_lib_names:
			var candidate: Animation = src_anim_player.get_animation(src_anim_name)
			if candidate == null:
				continue
			if candidate.length > best_length:
				best_length = candidate.length
				best_anim = candidate
				best_source_animation = str(src_anim_name)
		if best_anim != null:
			_cache_normal_fishing_rod_pose(instance as Node3D, src_anim_player, best_source_animation)
	# Keep the source rod alive — _normal_fishing_rod_source points to it.
	# Reparent it to a hidden holder so it survives but isn't rendered.
	if _normal_fishing_rod_source != null and is_instance_valid(_normal_fishing_rod_source):
		_normal_fishing_rod_source.visible = false
	else:
		instance.queue_free()

func _load_rod_animations_deferred() -> void:
	if _rod_animations_loaded:
		_rod_animations_loading = false
		return
	if third_person_animation_player == null:
		_rod_animations_loading = false
		return
	var skel := _find_skeleton(third_person_model)
	if skel == null:
		_rod_animations_loading = false
		return
	var rod_lib: AnimationLibrary = AnimationLibrary.new()
	var rod_anims := {
		THIRD_PERSON_EXTERNAL_ROD_WALK_ANIMATION: ROD_WALK_GLB,
		THIRD_PERSON_EXTERNAL_ROD_CAST_ANIMATION: ROD_CAST_GLB,
		THIRD_PERSON_EXTERNAL_ROD_IDLE_ANIMATION: ROD_IDLE_GLB,
		THIRD_PERSON_EXTERNAL_ROD_FISH_START_ANIMATION: ROD_FISH_START_GLB,
		THIRD_PERSON_EXTERNAL_ROD_FISH_END_ANIMATION: ROD_FISH_END_GLB,
	}
	for anim_name in rod_anims:
		var glb_path: String = rod_anims[anim_name]
		if not ResourceLoader.exists(glb_path):
			continue
		var loaded = load(glb_path)
		if loaded is PackedScene:
			var instance = (loaded as PackedScene).instantiate()
			if instance is Node3D:
				var src_skeleton := _find_skeleton(instance)
				var src_anim_player := _find_animation_player(instance)
				var keep_visual_instance := false
				if src_anim_player != null:
					var src_lib_names := src_anim_player.get_animation_list()
					var best_anim: Animation = null
					var best_source_animation := ""
					var best_length := 0.0
					# First pass: prefer animation whose name matches the expected anim_name
					var anim_name_lower: String = anim_name.to_lower()
					for src_anim_name in src_lib_names:
						var candidate: Animation = src_anim_player.get_animation(src_anim_name)
						if candidate == null:
							continue
						var src_lower := str(src_anim_name).to_lower()
						if src_lower.find(anim_name_lower) >= 0 or (src_lower.find("walk") >= 0 and anim_name_lower.find("walk") >= 0):
							best_anim = candidate
							best_source_animation = str(src_anim_name)
							best_length = candidate.length
							break
					# Fallback: pick the longest animation
					if best_anim == null:
						for src_anim_name in src_lib_names:
							var candidate: Animation = src_anim_player.get_animation(src_anim_name)
							if candidate == null:
								continue
							if candidate.length > best_length:
								best_length = candidate.length
								best_anim = candidate
								best_source_animation = str(src_anim_name)
					if best_anim != null:
						keep_visual_instance = _register_rod_visual_overlay(anim_name, instance as Node3D, src_anim_player, best_source_animation)
						if anim_name == THIRD_PERSON_EXTERNAL_ROD_FISH_START_ANIMATION and not keep_visual_instance:
							_rod_socket_keyframes = _extract_rod_socket_keyframes(src_anim_player, src_lib_names)
						var copied := best_anim.duplicate(true)
						if keep_visual_instance:
							_remove_rod_visual_tracks_from_character_animation(copied)
						copied.loop_mode = Animation.LOOP_NONE if (anim_name == THIRD_PERSON_EXTERNAL_ROD_CAST_ANIMATION or anim_name == THIRD_PERSON_EXTERNAL_ROD_FISH_START_ANIMATION or anim_name == THIRD_PERSON_EXTERNAL_ROD_FISH_END_ANIMATION) else Animation.LOOP_LINEAR
						copied.step = 0.0166667
						_retarget_animation_to_character_skeleton(copied)
						_retarget_rotation_tracks_with_source(copied, skel, src_skeleton)
						var is_fish_pose: bool = anim_name == THIRD_PERSON_EXTERNAL_ROD_FISH_START_ANIMATION or anim_name == THIRD_PERSON_EXTERNAL_ROD_FISH_END_ANIMATION
						_remove_non_hips_position_tracks(copied, false, 0.0, is_fish_pose)
						if is_fish_pose:
							_normalize_hips_anim_y_offset(copied, skel)
						if anim_name != THIRD_PERSON_EXTERNAL_ROD_CAST_ANIMATION and anim_name != THIRD_PERSON_EXTERNAL_ROD_FISH_START_ANIMATION and anim_name != THIRD_PERSON_EXTERNAL_ROD_FISH_END_ANIMATION:
							_smooth_loop_boundary(copied)
						rod_lib.add_animation(anim_name, copied)
				if not keep_visual_instance:
					instance.queue_free()
	if rod_lib.get_animation_list().size() > 0:
		third_person_animation_player.add_animation_library("rod", rod_lib)
		if third_person_animation_player.has_animation("rod/" + THIRD_PERSON_EXTERNAL_ROD_WALK_ANIMATION):
			_rod_walk_animation = "rod/" + THIRD_PERSON_EXTERNAL_ROD_WALK_ANIMATION
		if third_person_animation_player.has_animation("rod/" + THIRD_PERSON_EXTERNAL_ROD_CAST_ANIMATION):
			_rod_cast_animation = "rod/" + THIRD_PERSON_EXTERNAL_ROD_CAST_ANIMATION
		if third_person_animation_player.has_animation("rod/" + THIRD_PERSON_EXTERNAL_ROD_IDLE_ANIMATION):
			_rod_idle_animation = "rod/" + THIRD_PERSON_EXTERNAL_ROD_IDLE_ANIMATION
		if third_person_animation_player.has_animation("rod/" + THIRD_PERSON_EXTERNAL_ROD_FISH_START_ANIMATION):
			_rod_fish_start_animation = "rod/" + THIRD_PERSON_EXTERNAL_ROD_FISH_START_ANIMATION
		if third_person_animation_player.has_animation("rod/" + THIRD_PERSON_EXTERNAL_ROD_FISH_END_ANIMATION):
			_rod_fish_end_animation = "rod/" + THIRD_PERSON_EXTERNAL_ROD_FISH_END_ANIMATION
	_rod_animations_loaded = true
	_rod_animations_loading = false

func _extract_rod_socket_keyframes(anim_player: AnimationPlayer, anim_names: Array) -> Array:
	var keyframes: Array = []
	for anim_name in anim_names:
		var anim: Animation = anim_player.get_animation(anim_name)
		if anim == null:
			continue
		for track_idx in range(anim.get_track_count()):
			var path_text := str(anim.track_get_path(track_idx))
			if path_text.find("FishingRodSocket") < 0:
				continue
			if anim.track_get_type(track_idx) != Animation.TYPE_POSITION_3D:
				continue
			var key_count := anim.track_get_key_count(track_idx)
			for key_idx in range(key_count):
				var time := anim.track_get_key_time(track_idx, key_idx)
				var pos: Vector3 = anim.track_get_key_value(track_idx, key_idx)
				keyframes.append({"time": time, "pos": pos})
			break
		if not keyframes.is_empty():
			break
	return keyframes

func _get_rod_socket_offset(anim_time: float) -> Vector3:
	if _rod_socket_keyframes.is_empty():
		return Vector3.ZERO
	if _rod_socket_keyframes.size() == 1:
		return Vector3.ZERO
	var base_pos: Vector3 = _rod_socket_keyframes[0]["pos"]
	var first_time: float = _rod_socket_keyframes[0]["time"]
	var last_idx := _rod_socket_keyframes.size() - 1
	var last_time: float = _rod_socket_keyframes[last_idx]["time"]
	if anim_time <= first_time:
		return Vector3.ZERO
	if anim_time >= last_time:
		var last_pos: Vector3 = _rod_socket_keyframes[last_idx]["pos"]
		return last_pos - base_pos
	for i in range(last_idx):
		var t1: float = _rod_socket_keyframes[i]["time"]
		var t2: float = _rod_socket_keyframes[i + 1]["time"]
		if anim_time >= t1 and anim_time <= t2:
			var p1: Vector3 = _rod_socket_keyframes[i]["pos"]
			var p2: Vector3 = _rod_socket_keyframes[i + 1]["pos"]
			var alpha: float = (anim_time - t1) / (t2 - t1) if t2 > t1 else 0.0
			return p1.lerp(p2, alpha) - base_pos
	return Vector3.ZERO

func _build_third_person_torch() -> void:
	# Place torch_stick.glb in the torch hand root (follows left hand bone via _update_torch_hand_socket)
	if _torch_hand_root == null or not is_instance_valid(_torch_hand_root):
		return

	# The light and its particles must be attached to the tip, not to the
	# character root. Detach it before recreating the visual model.
	_detach_torch_light_from_tip()
	# Clear previous children
	for child in _torch_hand_root.get_children():
		if child == torch_light:
			continue
		child.queue_free()

	# Check if torch is broken - show stick instead
	var held = get_held_item()
	var is_broken_torch: bool = held != null and str(held.item_type) == "tool_torch" and held.is_broken()
	var model_path: String = REAL_TORCH_MODEL if not is_broken_torch else REAL_WOOD_STICK_MODEL
	var torch_node := _load_external_node3d(model_path)
	if torch_node != null:
		torch_node.name = "HeldTorch"
		torch_node.scale = Vector3.ONE * (0.7 if not is_broken_torch else 0.4)
		torch_node.position = Vector3.ZERO
		torch_node.rotation_degrees = Vector3(0.0, 0.0, 90.0)
		_torch_hand_root.add_child(torch_node)
		_attach_torch_light_to_tip(torch_node)

	if torch_light != null and torch_light.get_node_or_null("FireVisuals") == null:
		var effects := preload("res://scripts/FireVisuals.gd").new()
		effects.name = "FireVisuals"
		effects.small = true
		effects.flicker = false
		torch_light.add_child(effects)

	# Torch animations from Mixamo handle the arm pose; no manual bone override needed.
	if torch_light != null:
		if is_puppet:
			# El puppet no tiene inventario con meta torch_lit: el estado
			# encendido lo dicta el remoto via puppet_set_torch.
			torch_light.visible = _puppet_torch_lit
		else:
			var has_lit_meta = held != null and held.has_meta("torch_lit")
			var lit_value = false
			if has_lit_meta:
				lit_value = bool(held.get_meta("torch_lit", false))
			if held != null and str(held.item_type) == "tool_torch" and not held.is_broken() and lit_value:
				torch_light.visible = true
			else:
				torch_light.visible = false

func _detach_torch_light_from_tip() -> void:
	if torch_light == null or third_person_model == null:
		return
	# Equipment is initialized before the newly created light is added to the tree.
	if torch_light.get_parent() == null:
		return
	if torch_light.get_parent() != third_person_model:
		torch_light.reparent(third_person_model, false)
		torch_light.position = Vector3(0.0, 1.8, -1.2)

func _attach_torch_light_to_tip(torch_node: Node3D) -> void:
	if torch_light == null or not is_instance_valid(torch_node):
		return
	var flame_tip := torch_node.get_node_or_null("TorchFlameTip") as Marker3D
	if flame_tip == null:
		flame_tip = Marker3D.new()
		flame_tip.name = "TorchFlameTip"
		var local_bounds := _hierarchy_local_aabb(torch_node)
		# The source model is upright: its positive local Y end is the burning tip.
		flame_tip.position = Vector3(local_bounds.get_center().x, local_bounds.position.y + local_bounds.size.y + 0.05, local_bounds.get_center().z)
		torch_node.add_child(flame_tip)
	if torch_light.get_parent() != flame_tip:
		torch_light.reparent(flame_tip, false)
	torch_light.position = Vector3.ZERO
	torch_light.rotation = Vector3.ZERO

func _override_torch_arm_pose() -> void:
	pass

func _clear_torch_attachment() -> void:
	_torch_arm_active = false
	if _torch_pose_connected:
		var skel := _find_skeleton(third_person_model)
		if skel != null and is_instance_valid(skel):
			if skel.pose_updated.is_connected(_override_torch_arm_pose):
				skel.pose_updated.disconnect(_override_torch_arm_pose)
			# Clear bone overrides
			skel.clear_bones_global_pose_override()
		_torch_pose_connected = false
	_torch_arm_bone_idx = -1
	_torch_forearm_bone_idx = -1
	_detach_torch_light_from_tip()
	# Clear torch from torch hand root (left hand)
	if _torch_hand_root != null and is_instance_valid(_torch_hand_root):
		for child in _torch_hand_root.get_children():
			if child == torch_light:
				continue
			child.queue_free()

func _update_torch(delta: float) -> void:
	var held = get_held_item()
	var burning: bool = held != null and held.is_lit_torch()
	if torch_light != null:
		torch_light.visible = burning
	if held == null or str(held.item_type) != "tool_torch":
		return
	if burning:
		held.reduce_durability(delta * ItemScript.TORCH_BURN_RATE)
		var pct: float = held.durability_pct()
		if torch_light != null:
			torch_light.light_energy = 1.0 + 4.0 * clamp(pct, 0.0, 1.0)
			torch_light.light_color = Color(1.0, 0.6 + 0.3 * clamp(pct, 0.0, 1.0), 0.2 + 0.2 * clamp(pct, 0.0, 1.0))
		stats.apply_external_heat(delta * 1.5 * pct, 37.5)
		if wetness > 0.0 or _any_equipped_wet():
			apply_warmth_drying(delta * 0.03 * pct)
		_stats_emit_timer += delta
		if _stats_emit_timer >= 0.25:
			_stats_emit_timer = 0.0
			stats.changed.emit()
	if held.is_broken():
		if torch_light != null:
			torch_light.visible = false
		if burning:
			notice.emit(GameLang.t("La antorcha se ha apagado.", "The torch has gone out."))
		held.remove_meta("torch_lit")
		held.item_name = "Palo"
		held.item_type = "resource"
		_sync_held_item()

#endregion


#region VIDA, DAÑO Y COMBATE
func take_damage(amount: float, from_knife: bool = false, weapon: String = "melee") -> void:
	if is_puppet:
		# The authoritative hit event supplies the reaction once the server
		# accepts this request. A cosmetic intersection alone is not a hit.
		var scene_node := get_tree().current_scene if is_inside_tree() else null
		var net_node := scene_node.get_node_or_null("/root/NetworkManager") if scene_node != null else null
		var peer_id: int = get_meta("peer_id", 0)
		if peer_id != 0:
			if net_node != null and net_node.is_connected and not net_node.is_host:
				net_node.damage_player.rpc_id(1, peer_id, amount, weapon)
			elif scene_node != null and scene_node.has_method("_net_damage_player"):
				var my_id: int = net_node.get_my_id() if (net_node != null and net_node.has_method("get_my_id")) else 1
				scene_node._net_damage_player(peer_id, amount, my_id, weapon)
			elif scene_node != null and scene_node.get("survivor_bot_mgr") != null:
				scene_node.survivor_bot_mgr.on_bot_damaged(peer_id, amount, 1, weapon)
		return
	apply_damage(amount, weapon)

func _land_after_fall() -> void:
	var drop := _max_fall_height - global_position.y
	_is_falling_from_height = false
	_fall_height = 0.0
	_max_fall_height = 0.0
	if _has_rifle_equipped() and not _motion("jump_land").is_empty():
		_cosmetic_rifle_motion = _motion("jump_land")
		_cosmetic_rifle_time = RIFLE_LAND_MOTION_TIME
	if drop <= FALL_SAFE_HEIGHT or is_puppet:
		return
	var damage := (drop - FALL_SAFE_HEIGHT) * FALL_DAMAGE_SCALE
	if is_in_water or _water_depth >= 0.5:
		damage *= FALL_WATER_FACTOR
	if damage <= 0.0:
		return
	stats.feet_wound = minf(100.0, stats.feet_wound + damage * 0.5)
	# The dedicated landing grunt replaces the generic pain tick this frame.
	_pain_sound_timer = 1.5
	apply_damage(damage)
	if not is_dead:
		notice.emit(GameLang.t("Te has hecho dano al caer.", "You hurt yourself in the fall."))
		_play_fall_damage_sound()

func apply_damage(amount: float, cause: String = "") -> void:
	if is_puppet or is_dead:
		return
	var _cpt := Time.get_ticks_usec()
	if CombatProf.enabled: CombatProf.event("damage.player")
	if is_sleeping:
		stop_sleep()
		notice.emit(GameLang.t("Te han despertado!", "You have been woken up!"))
	# Attacks wear equipped clothing. Notify condition separately so a bite
	# cannot rebuild the held weapon, rifle sling, IK and backpack mid-combat.
	if amount >= 10.0:
		var any_broken := false
		for item in inventory.items:
			if item != null and item.item_type == "clothing" and item.has_method("reduce_durability"):
				var is_equipped := false
				for slot_val in _equipped_slots.values():
					if str(slot_val) == item.item_name:
						is_equipped = true
						break
				if is_equipped:
					var was_broken: bool = item.is_broken()
					item.reduce_durability(3.0)
					if not was_broken and item.is_broken():
						any_broken = true
						notice.emit(GameLang.t("%s se ha roto por el ataque!", "%s broke from the attack!") % item.item_name)
		if any_broken:
			# Only condition changed: rebuilding rifle/sling/IK here caused
			# a hitch on the bite that broke a garment. Contents are unchanged.
			inventory.condition_changed.emit()
	# Una flecha solo mata si se clava en la cabeza (cause == "arco_head"):
	# fuera de la cabeza deja como minimo 1 HP.
	var nonlethal_arrow := cause in ["arco", "arco_madera", "arrow", "flecha"]
	var min_hp := minf(1.0, stats.health) if (nonlethal_arrow and stats.health > 0.0) else 0.0
	var health_before: float = stats.health
	stats.health = max(min_hp, stats.health - amount)
	var stagger := cause in ["melee", "lanza", "arco", "arco_head", "runover"] or cause.ends_with("_bite")
	if stagger or cause in ["rifle", "m4", "bola", "apache", "explosion"]:
		is_sitting = false
		is_prone = false
		_sit_cooldown = 0.0
		_force_crouch = false
		if _throw_charging or _throw_aim_hold:
			_throw_charging = false
			_throw_aim_hold = false
			_throw_aim_frozen = false
			_throw_anim_frozen = false
			_g_holding = false
			if third_person_animation_player != null:
				third_person_animation_player.speed_scale = 1.0
		# Un zarpazo o golpe te quita la mira como ya quita la comida, la pesca
		# o la recarga: sin esto, morder a quien apunta al depredador (lo mas
		# comun en combate) jamas mostraba la reaccion de impacto.
		if _is_aiming and stagger:
			_cancel_aim()
		# En primera persona la animacion 3P propia es invisible: la sacudida
		# de camara es la "animacion" que el jugador ve al ser mordido.
		if stagger:
			_recoil_pitch -= deg_to_rad(5.0 if cause == "bear_bite" else 3.5)
			_recoil_yaw += deg_to_rad(randf_range(-3.5, 3.5))
		if is_performing_interruptible_action():
			cancel_active_action(false)
		var dmg_scene := get_tree().current_scene if is_inside_tree() else null
		if dmg_scene != null:
			if dmg_scene.has_method("_close_backpack_ui") and dmg_scene.get("_backpack_panel") != null:
				dmg_scene._close_backpack_ui()
			if dmg_scene.has_method("_close_wolf_orders") and dmg_scene.get("_wolf_menu") != null:
				dmg_scene._close_wolf_orders()
			if dmg_scene.has_method("_close_loot_ui") and dmg_scene.get("_loot_panel") != null:
				dmg_scene._close_loot_ui()
			var dmg_hud = dmg_scene.get("hud")
			if dmg_hud != null:
				if dmg_hud.get("inventory_visible") == true and dmg_hud.has_method("toggle_inventory"):
					dmg_hud.toggle_inventory()
				if dmg_hud.get("craft_panel_visible") == true and dmg_hud.has_method("toggle_craft_panel"):
					dmg_hud.toggle_craft_panel()
	# Las heridas abiertas pierden sangre hasta vendarse. Se usa el daño
	# sufrido para que cada perdigón no equivalga a un impacto de rifle.
	var wound := SurvivalStats.wound_severity(cause, maxf(0.0, health_before - stats.health))
	if stats.health > 0.0 and stats.health < health_before and wound > 0.0:
		stats.apply_bleeding(wound)
		notice.emit(GameLang.t("¡Estás sangrando! Usa una venda antes de desangrarte.", "You are bleeding! Use a bandage before you bleed out."))
	_play_damage_audio(cause)
	stats.changed.emit()
	notice.emit(GameLang.t("Has recibido dano.", "You have taken damage."))
	_spawn_blood_splatter()
	if CombatProf.enabled: CombatProf.mark("pc.apply_damage", _cpt)

func _melee_attack() -> void:
	if is_dead or _attack_cooldown > 0.0:
		return
	if stats.energy < 5.0:
		notice.emit(GameLang.t("Estas demasiado cansado para atacar.", "You are too tired to attack."))
		return
	# Determine damage and energy cost based on held item
	var held = get_held_item()
	# Play attack animation — bare fists use the cross punch clip
	var attack_anim_name := third_person_attack_animation
	if held == null and not third_person_punch_animation.is_empty():
		attack_anim_name = third_person_punch_animation
	var is_punch_anim := not third_person_punch_animation.is_empty() and attack_anim_name == third_person_punch_animation
	if not attack_anim_name.is_empty() and third_person_animation_player != null:
		var atk_anim := third_person_animation_player.get_animation(attack_anim_name)
		if atk_anim != null:
			atk_anim.loop_mode = Animation.LOOP_NONE
		third_person_action_animation = attack_anim_name
		third_person_action_timer = 0.58 if is_punch_anim else 0.45
		third_person_animation_player.play(attack_anim_name, 0.06)
		third_person_animation_player.speed_scale = 1.65 if is_punch_anim else 1.45
	var base_damage := 10.0  # bare fists
	var energy_cost := 8.0
	var attack_range := 3.6
	var is_knife := false
	if held != null:
		match held.item_type:
			"weapon":
				base_damage = 60.0
				energy_cost = 4.0
				is_knife = true
				attack_range = 3.8
				if held.item_name == "Lanza":
					base_damage = 75.0
					attack_range = 4.4
				elif held.item_name == "Lanza de hueso":
					base_damage = 85.0
					attack_range = 4.4
				elif held.item_name == "Cuchillo de piedra":
					base_damage = 45.0
				elif held.item_name == "Cuchillo de hueso":
					base_damage = 52.0
			"tool_spear":
				base_damage = 50.0
				energy_cost = 5.0
				attack_range = 4.3
				is_knife = true
			"tool_axe":
				base_damage = 55.0 if held.item_name == "Hacha de piedra" else 65.0
				energy_cost = 10.0
				attack_range = 4.0
			"tool":
				if held.item_name == "Hacha":
					base_damage = 65.0
					energy_cost = 10.0
					attack_range = 4.0
				elif held.item_name == "Pico":
					base_damage = 20.0
					energy_cost = 8.0
				elif held.item_name == "Pala":
					base_damage = 15.0
					energy_cost = 7.0
				elif held.item_name == "Martillo":
					base_damage = 18.0
					energy_cost = 7.0
				else:
					base_damage = 8.0
					energy_cost = 6.0
			_:
				# Resources and other items cannot be used to attack
				notice.emit(GameLang.t("No puedes atacar con %s.", "You cannot attack with %s.") % str(held.item_name))
				return
	if held != null and held.has_method("is_broken") and held.is_broken():
		notice.emit(GameLang.t("%s esta roto y no se puede usar.", "%s is broken and cannot be used.") % str(held.item_name))
		return
	stats.energy = max(0.0, stats.energy - energy_cost)
	stats.changed.emit()
	_attack_cooldown = 0.42 if is_knife else 0.56
	var impact_delay := MELEE_PUNCH_IMPACT_DELAY if is_punch_anim else MELEE_SWING_IMPACT_DELAY
	_schedule_melee_swing_sound(impact_delay)
	# Resolve the strike at the swing's contact frame so the damage, blood and
	# victim flinch land when the arm actually reaches — not at click time.
	get_tree().create_timer(impact_delay).timeout.connect(_resolve_melee_strike.bind(base_damage, is_knife, attack_range, held))

func _has_hostile_predator_nearby(radius: float = 14.0) -> bool:
	if not is_inside_tree():
		return false
	var r_sq := radius * radius
	for node in get_tree().get_nodes_in_group("wildlife"):
		if not (node is Node3D) or not is_instance_valid(node):
			continue
		if bool(node.get("_is_dead")):
			continue
		var at := str(node.get("animal_type"))
		if at != "wolf" and at != "bear":
			continue
		if at == "wolf" and not str(node.get("tamed_to")).is_empty():
			continue
		if global_position.distance_squared_to((node as Node3D).global_position) <= r_sq:
			return true
	return false

func _resolve_melee_strike(base_damage: float, is_knife: bool, attack_range: float, held) -> void:
	if is_dead or not is_inside_tree():
		return
	# Damage the closest target (wildlife or player) in range
	var closest_target: Node3D = null
	var closest_dist := attack_range
	var closest_dist_sq := attack_range * attack_range  # Opt: comparar con sq para evitar sqrt
	var fwd := -global_transform.basis.z.normalized()
	fwd.y = 0.0
	fwd = fwd.normalized()
	# Check wildlife (con cono amplio y alcance cuerpo-a-hocico para lobos/osos que orbitan pegados)
	var wild_reach := attack_range + 0.85
	var wild_reach_sq := wild_reach * wild_reach
	for node in get_tree().get_nodes_in_group("wildlife"):
		if not (node is Node3D) or not is_instance_valid(node):
			continue
		var animal := node as Node3D
		if animal == self or bool(animal.get("_is_dead")):
			continue
		var d_sq := global_position.distance_squared_to(animal.global_position)
		if d_sq > wild_reach_sq or d_sq > closest_dist_sq + 1.5:
			continue
		var dir := animal.global_position - global_position
		dir.y = 0.0
		if dir.length() > 0.001:
			dir = dir.normalized()
		# Si está encima (< 2.5 m) el golpe defensivo alcanza en casi 260°; a más distancia mantiene arco frontal amplio
		var min_dot := -0.45 if d_sq <= 6.25 else -0.18
		if fwd.dot(dir) < min_dot:
			continue
		if closest_target == null or d_sq < closest_dist_sq:
			closest_target = animal
			closest_dist_sq = d_sq
			closest_dist = sqrt(d_sq)
	# Check NPCs (NPCController class)
	for node in get_tree().get_nodes_in_group("npc"):
		if not (node is Node3D) or not is_instance_valid(node):
			continue
		var npc_node := node as Node3D
		var d_sq := global_position.distance_squared_to(npc_node.global_position)
		if d_sq > closest_dist_sq:
			continue
		var dir := (npc_node.global_position - global_position).normalized()
		if fwd.dot(dir) < 0.3:
			continue
		closest_target = npc_node
		closest_dist_sq = d_sq
		closest_dist = sqrt(d_sq)
	# Check server proxies (net_player_proxy group)
	for node in get_tree().get_nodes_in_group("net_player_proxy"):
		if not (node is Node3D) or not is_instance_valid(node):
			continue
		var proxy_node := node as Node3D
		var d_sq := global_position.distance_squared_to(proxy_node.global_position)
		if d_sq > closest_dist_sq:
			continue
		var dir := (proxy_node.global_position - global_position).normalized()
		if fwd.dot(dir) < 0.3:
			continue
		closest_target = proxy_node
		closest_dist_sq = d_sq
		closest_dist = sqrt(d_sq)
	# Check remote player avatars (puppets on clients)
	var scene := get_tree().current_scene
	if scene != null and scene.get("remote_players") != null:
		for pid in scene.remote_players.keys():
			var rp: Node3D = scene.remote_players[pid]
			if not is_instance_valid(rp):
				continue
			var d_sq := global_position.distance_squared_to(rp.global_position)
			if d_sq > closest_dist_sq:
				continue
			var dir := (rp.global_position - global_position).normalized()
			if fwd.dot(dir) < 0.3:
				continue
			closest_target = rp
			closest_dist_sq = d_sq
			closest_dist = sqrt(d_sq)
	if closest_target != null:
		if closest_target.has_method("take_damage"):
			# Wildlife recibe el atacante: un lobo al que golpeas pierde la
			# confianza ganada y uno domesticado se defiende.
			if closest_target is WildlifeController:
				closest_target.take_damage(base_damage, is_knife, self)
			else:
				closest_target.take_damage(base_damage, is_knife)
		elif closest_target.is_in_group("net_player_proxy"):
			# Server proxy: route through _net_damage_player so AI bots and
			# players get synchronized hit reactions, blood, aggro and death.
			var peer_id: int = closest_target.get_meta("peer_id", 0)
			var is_proxy_dead: bool = closest_target.get_meta("proxy_dead", false)
			if not is_proxy_dead and peer_id != 0:
				var scene_node := get_tree().current_scene
				if scene_node != null and scene_node.has_method("_net_damage_player"):
					var my_id := 1
					var net_node0 := scene_node.get_node_or_null("/root/NetworkManager")
					if net_node0 != null and net_node0.has_method("get_my_id"):
						my_id = net_node0.get_my_id()
					scene_node._net_damage_player(peer_id, base_damage, my_id, "melee")
				else:
					var hp: float = closest_target.get_meta("proxy_health", 100.0)
					hp = max(0.0, hp - base_damage)
					closest_target.set_meta("proxy_health", hp)
					if hp <= 0.0:
						closest_target.set_meta("proxy_dead", true)
						closest_target.remove_from_group("net_player_proxy")
						if scene_node != null:
							if scene_node.has_method("_drop_player_loot"):
								scene_node._drop_player_loot(peer_id, closest_target)
							if scene_node.has_method("_broadcast_player_death") and not closest_target.get_meta("death_broadcasted", false):
								closest_target.set_meta("death_broadcasted", true)
								scene_node._broadcast_player_death(peer_id, closest_target, "melee")
						var net_node2 := get_tree().current_scene.get_node_or_null("/root/NetworkManager")
						if net_node2 != null and net_node2.peer != null and net_node2.peer_alive(peer_id):
							net_node2.force_death_to_client.rpc_id(peer_id, "melee")
					else:
						var net_node := get_tree().current_scene.get_node_or_null("/root/NetworkManager")
						if net_node != null and net_node.peer != null and net_node.peer_alive(peer_id):
							net_node.apply_damage_to_client.rpc_id(peer_id, base_damage, "melee")
		elif closest_target.has_method("apply_damage"):
			closest_target.apply_damage(base_damage)
		if held != null and held.has_method("reduce_durability"):
			held.reduce_durability(5.0)
			if held.is_broken():
				notice.emit(GameLang.t("%s se ha roto!", "%s has broken!") % str(held.item_name))

func _has_rifle_equipped() -> bool:
	if not _rifle_in_hands:
		return false
	var held = get_held_item()
	if held == null:
		return false
	return held.item_type == "weapon_rifle"

# --- Perfil por arma: todo el comportamiento que cambia entre el
# francotirador y el fusil de asalto se decide por el nombre del item.
static func _is_rifle_item_name(item_name: String) -> bool:
	return item_name in Shotgun.GUNS

func _held_rifle_name() -> String:
	if is_puppet:
		return _puppet_held
	var held = get_held_item()
	return "" if held == null else str(held.item_name)

func _held_is_m4() -> bool:
	return _held_rifle_name() == M4_NAME

func _rifle_mag_size() -> int:
	if _held_rifle_name()==Shotgun.NAME: return Shotgun.CAPACITY
	return M4_MAG_SIZE if _held_is_m4() else RIFLE_MAG_SIZE

func _loaded_rounds() -> int:
	if _held_rifle_name()==Shotgun.NAME: return _shotgun_magazine
	return _m4_magazine if _held_is_m4() else _rifle_magazine

func _set_loaded_rounds(v: int) -> void:
	if _held_rifle_name()==Shotgun.NAME:
		_shotgun_magazine=v
		return
	if _held_is_m4():
		_m4_magazine = v
	else:
		_rifle_magazine = v

func _reserve_rounds() -> int:
	if _held_rifle_name()==Shotgun.NAME: return _shotgun_reserve
	return _m4_reserve_ammo if _held_is_m4() else _rifle_reserve_ammo

func _set_reserve_rounds(v: int) -> void:
	if _held_rifle_name()==Shotgun.NAME:
		_shotgun_reserve=v
		return
	if _held_is_m4():
		_m4_reserve_ammo = v
	else:
		_rifle_reserve_ammo = v

func _rifle_scope_mags() -> Array:
	if _held_rifle_name()==Shotgun.NAME: return [1.45]
	return M4_SCOPE_MAGNIFICATIONS if _held_is_m4() else SCOPE_MAGNIFICATIONS

func _rifle_cooldown_time() -> float:
	return firearm_cooldown(_held_rifle_name())

static func firearm_cooldown(weapon: String) -> float:
	if weapon == Shotgun.NAME: return .85
	return M4_COOLDOWN if weapon == M4_NAME else 1.5

func _rifle_model_path_for(item_name: String) -> String:
	if item_name==Shotgun.NAME: return Shotgun.MODEL
	return M4_MODEL if item_name == M4_NAME else REAL_RIFLE_MODEL

func _rifle_weapon_scale() -> float:
	# The imported character skeleton is in centimetres; the shotgun is in metres.
	if _mounted_rifle_item==Shotgun.NAME: return 100.0 * Shotgun.PRESENTATION_SCALE / MIXAMO_CHARACTER_SCALE
	return weapon_scale * M4_SCALE_FACTOR if _mounted_rifle_is_m4 else weapon_scale

func _current_spread_deg() -> float:
	# Misma regla que _shoot_rifle: mas precision quieto/agachado/tumbado/apuntando
	var spread_deg := 0.6
	if is_crouching or is_sitting:
		spread_deg = 0.20
	if is_prone:
		spread_deg = 0.08
	if _is_aiming:
		spread_deg = .006 if is_prone else (.012 if (is_crouching or is_sitting) else .025)
		if _breath_hold_active: spread_deg *= .7
	if _held_is_m4():
		spread_deg *= M4_SPREAD_MULT
	if is_moving:
		spread_deg *= 2.5
	if not is_on_floor() and not (is_instance_valid(rowing_boat) and _boat_standing):
		spread_deg *= 4.0
	return minf(spread_deg, 12.0)

func _update_crosshair_spread(delta: float) -> void:
	if is_puppet:
		return
	_crosshair_bloom = maxf(0.0, _crosshair_bloom - delta * 90.0)
	var main := get_tree().current_scene
	if main == null or main.get("hud") == null or not main.hud.has_method("set_crosshair_spread"):
		return
	var is_bow_or_throw := _has_bow_equipped() or _has_throwable_weapon_equipped()
	if main.hud.has_method("set_crosshair_bow_aim"):
		main.hud.set_crosshair_bow_aim(_is_aiming and is_bow_or_throw, _has_bow_equipped())
	if _is_aiming and is_bow_or_throw:
		var move_extra := 6.0 if is_moving else 0.0
		var stance_mult := 0.55 if (is_crouching or is_sitting or is_prone) else 1.0
		var bow_gap := (5.5 + move_extra) * stance_mult + _crosshair_bloom
		main.hud.set_crosshair_spread(bow_gap)
		return
	if not _rifle_in_hands or _is_aiming:
		return
	var fov_y := deg_to_rad(camera.fov) if camera != null else deg_to_rad(55.0)
	var vp_h := get_viewport().get_visible_rect().size.y
	var px_per_rad: float = (vp_h * 0.5) / tan(fov_y * 0.5)
	var gap := tan(deg_to_rad(_current_spread_deg())) * px_per_rad + _crosshair_bloom
	var main_hud = main.get("hud") if main != null else null
	if main_hud != null:
		main_hud.set_crosshair_spread(gap)

func _update_crosshair(is_rifle: bool) -> void:
	if is_puppet:
		return
	var main := get_tree().current_scene
	var main_hud = main.get("hud") if main != null else null
	if main_hud != null and main_hud.has_method("set_crosshair_rifle"):
		main_hud.set_crosshair_rifle(is_rifle)

func _update_breath_hold(delta: float, shift_pressed: bool) -> void:
	var just_pressed := shift_pressed and not _breath_shift_pressed
	_breath_shift_pressed = shift_pressed
	_breath_hold_recover = maxf(0.0, _breath_hold_recover - delta)
	if not _is_aiming:
		_breath_hold_active = false
		return
	if just_pressed and not _breath_hold_active and _breath_hold_recover <= 0.0:
		_breath_hold_active = true
		_breath_hold_timer = 0.0
	if _breath_hold_active:
		_breath_hold_timer = minf(BREATH_HOLD_DURATION, _breath_hold_timer + delta)
		if _breath_hold_timer >= BREATH_HOLD_DURATION:
			_breath_hold_active = false
			_breath_hold_recover = 4.0

func _update_scope_zoom() -> void:
	if _has_bow_equipped() or _has_throwable_weapon_equipped():
		var p_mag := 1.45 if _has_bow_equipped() else 1.25
		if camera != null:
			camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(_camera_fov) * 0.5) / p_mag))
		mouse_sensitivity = 0.0025 / p_mag
		return
	var mags := _rifle_scope_mags()
	_scope_zoom_index = clampi(_scope_zoom_index, 0, mags.size() - 1)
	var magnification: float = mags[_scope_zoom_index]
	if camera != null:
		camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(_camera_fov)*0.5)/magnification))
	mouse_sensitivity = 0.0025 / magnification
	if is_instance_valid(_scope_overlay): _scope_overlay.queue_redraw()

func _toggle_aim() -> void:
	_is_aiming = not _is_aiming
	if _is_aiming:
		if _has_rifle_equipped():
			_create_scope_overlay()
		_update_scope_zoom()
		if third_person_model != null and _has_rifle_equipped():
			third_person_model.visible = false
		_breath_hold_active = false
		_breath_hold_timer = 0.0
		_breath_hold_recover = 0.0
		if _has_bow_equipped():
			# Aiming is not a shot: the release clip hides the nocked arrow.
			# Enter the drawn idle directly and let locomotion choose aim-walk.
			if _bow_release_item == null and third_person_animation_player != null and not _bow_aim_idle_animation.is_empty():
				third_person_action_timer = 0.0
				third_person_action_animation = ""
				third_person_animation_player.play(_bow_aim_idle_animation, 0.15)
				third_person_animation_player.speed_scale = 1.0
			var ac := _count_inventory_arrows()
			notice.emit(GameLang.t("Apuntando con arco (%d flechas). Clic izq: disparar.", "Aiming with bow (%d arrows). Left click: shoot.") % ac if ac > 0 else GameLang.t("No tienes flechas en el inventario.", "No arrows in your inventory."))
		elif _has_throwable_weapon_equipped():
			var h_it = get_held_item()
			var h_nm := str(h_it.item_name) if h_it != null else "arma"
			notice.emit(GameLang.t("Apuntando con %s. Clic izq: lanzar.", "Aiming with %s. Left click: throw.") % h_nm)
			_throw_aim_hold = true
			_throw_aim_frozen = false
			if h_nm in ["Lanza", "Lanza de hueso", "Palo afilado"] and not _bow_aim_idle_animation.is_empty():
				third_person_action_timer = 0.0
				third_person_action_animation = ""
			else:
				_start_throw_animation()
	else:
		_throw_aim_hold = false
		_throw_aim_frozen = false
		if not _throw_charging and third_person_animation_player != null:
			third_person_animation_player.speed_scale = 1.0
		_remove_scope_overlay()
		if camera != null:
			camera.fov = _camera_fov
		mouse_sensitivity = 0.0025
		if third_person_model != null:
			third_person_model.visible = true
		_breath_hold_active = false

func _cancel_aim() -> void:
	if not _is_aiming:
		return
	_is_aiming = false
	_breath_hold_active = false
	_throw_aim_hold = false
	_throw_aim_frozen = false
	if not _throw_charging and third_person_animation_player != null:
		third_person_animation_player.speed_scale = 1.0
	_remove_scope_overlay()
	if camera != null:
		camera.fov = _camera_fov
	mouse_sensitivity = 0.0025
	if third_person_model != null:
		third_person_model.visible = true

func _create_scope_overlay() -> void:
	_remove_scope_overlay()
	if _held_is_m4():
		var started := Time.get_ticks_usec() if CombatProf.enabled else 0
		_scope_overlay = _get_m4_sight()
		_scope_overlay.set_aim_active(true)
		if CombatProf.enabled:
			CombatProf.event("aim.m4")
			CombatProf.mark("aim.m4", started)
			if DisplayServer.window_can_draw():
				_profile_m4_draw(started)
	else:
		_scope_overlay = _new_scope_overlay()

func _profile_m4_draw(started: int) -> void:
	# The client profiler closes the input sample before the renderer draws.
	# Tag both windows so a first-draw hitch isn't attributed to an idle frame.
	await RenderingServer.frame_post_draw
	if CombatProf.enabled and _scope_overlay == _m4_sight and is_instance_valid(_m4_sight) and _m4_sight.is_visible_in_tree():
		CombatProf.event("aim.m4.draw")
		CombatProf.mark("aim.m4.draw", started)

func _get_m4_sight() -> Control:
	if not is_instance_valid(_m4_sight):
		_m4_sight = _new_scope_overlay(true)
		_m4_sight.prepare_m4(get_rifle_info(M4_NAME))
	return _m4_sight

func _new_scope_overlay(standby := false) -> Control:
	var scope_script: GDScript = load("res://scripts/ScopeOverlay.gd")
	var overlay: Control = scope_script.new()
	overlay.name = "ScopeOverlay"
	overlay.visible = not standby
	var scope_layer := CanvasLayer.new()
	scope_layer.name = "ScopeCanvas"
	scope_layer.layer = 9
	add_child(scope_layer)
	scope_layer.add_child(overlay)
	return overlay

func _remove_scope_overlay() -> void:
	if is_instance_valid(_scope_overlay):
		if _scope_overlay == _m4_sight:
			_m4_sight.set_aim_active(false)
		else:
			_scope_overlay.set_process(false)
			_scope_overlay.hide()
			_scope_overlay.get_parent().queue_free()
	_scope_overlay = null

func _initialize_rifle_ammo() -> void:
	# The station gun is empty. Only physical shells supply its tube/reserve.
	if _held_rifle_name()==Shotgun.NAME: return
	if _held_is_m4():
		if _m4_ammo_initialized:
			return
		_m4_ammo_initialized = true
		_m4_magazine = M4_MAG_SIZE
		return
	if _rifle_ammo_initialized:
		return
	_rifle_ammo_initialized = true
	_rifle_magazine = RIFLE_MAG_SIZE
	# La reserva no se regala: sin chaleco ni cargadores fisicos no hay
	# cargadores — la unica dotacion es la del propio chaleco del mundo.
	var vest = _equipped_item_for_slot("chaleco")
	if _equipped_slots.get("chaleco", "") == "Chaleco táctico" and (vest == null or (
			not vest.get_meta("player_dropped", false) and not vest.get_meta("vest_mags_granted", false))):
		_rifle_reserve_ammo = maxi(_rifle_reserve_ammo, RIFLE_MAG_SIZE * 5)

func get_vest_magazines_count() -> int:
	var mag_size := _rifle_mag_size()
	return int(ceil(float(maxi(0, _reserve_rounds())) / float(mag_size)))

func _reload_rifle() -> void:
	var rifle = get_held_item()
	if is_dead or rifle == null or rifle.item_type != "weapon_rifle":
		return
	if _is_reloading:
		return
	if _held_rifle_name()==Shotgun.NAME:
		await _reload_shotgun()
		return
	var mag_size := _rifle_mag_size()
	var needed := mag_size - _loaded_rounds()
	if needed <= 0:
		notice.emit(GameLang.t("Cargador lleno (%d/%d). Reserva: %d cargadores (%d balas).", "Magazine full (%d/%d). Reserve: %d magazines (%d rounds).") % [_loaded_rounds(), mag_size, get_vest_magazines_count(), _reserve_rounds()])
		return
	# La recarga vuelca los cargadores fisicos del inventario cuando la
	# reserva no cubre el cargador — igual que la recarga de los bots.
	var is_m4_caliber := _held_is_m4()
	var poured := false
	while _reserve_rounds() < needed:
		var ammo_idx := _first_ammo_item_index(is_m4_caliber)
		if ammo_idx < 0:
			break
		var ammo_item = inventory.items[ammo_idx]
		_set_reserve_rounds(_reserve_rounds() + ammo_item_rounds(str(ammo_item.item_name), float(ammo_item.use_value)))
		inventory.remove_index(ammo_idx, 1)
		poured = true
	if poured:
		var main_early := get_tree().current_scene
		if main_early != null and main_early.get("hud") != null and main_early.hud.has_method("_update_inventory"):
			main_early.hud._update_inventory()
		if main_early != null and main_early.has_method("_sync_local_player_inventory"):
			main_early.call_deferred("_sync_local_player_inventory")
	if _reserve_rounds() <= 0:
		notice.emit(GameLang.t("Sin cargadores ni munición de reserva.", "No magazines or reserve ammo."))
		return
	_is_reloading = true
	_rifle_burst_revision += 1
	var selection_revision := _held_selection_revision
	notice.emit(GameLang.t("Recargando fusil...", "Reloading rifle..."))
	_play_reload_sound()
	# Posture affects presentation only; ammo still transfers after the same
	# authoritative 2.2-second action, with the existing cancellation rules.
	var reload_clip := _pick_rifle_reload_animation()
	if third_person_animation_player != null and not reload_clip.is_empty() and third_person_animation_player.has_animation(reload_clip):
		var r_anim := third_person_animation_player.get_animation(reload_clip)
		if r_anim != null:
			r_anim.loop_mode = Animation.LOOP_NONE
		third_person_action_animation = reload_clip
		third_person_action_timer = GameConst.GUN_RELOAD_TIME
		third_person_action_start_offset = 0.0
		third_person_animation_player.play(reload_clip, 0.08)
		third_person_animation_player.speed_scale = _rifle_reload_speed(reload_clip)
	if not await _await_local_action(GameConst.GUN_RELOAD_TIME):
		_is_reloading = false
		return
	_is_reloading = false
	if is_dead or get_held_item() != rifle or selection_revision != _held_selection_revision:
		return
	var to_load: int = min(needed, _reserve_rounds())
	_set_reserve_rounds(_reserve_rounds() - to_load)
	_set_loaded_rounds(_loaded_rounds() + to_load)
	_is_reloading = false
	var mags_left := get_vest_magazines_count()
	notice.emit(GameLang.t("Fusil recargado: %d/%d en cargador · %d cargadores en reserva (%d balas).", "Rifle reloaded: %d/%d in magazine · %d magazines in reserve (%d rounds).") % [_loaded_rounds(), mag_size, mags_left, _reserve_rounds()])
	var main := get_tree().current_scene
	if main != null and main.get("hud") != null:
		if main.hud.has_method("_update_equipment_labels"):
			main.hud._update_equipment_labels()
		if main.hud.has_method("_update_inventory"):
			main.hud._update_inventory()
	if main != null and main.has_method("_sync_local_player_inventory"):
		main.call_deferred("_sync_local_player_inventory")

func _reload_shotgun() -> void:
	var rifle=get_held_item()
	var revision:=_held_selection_revision
	_is_reloading=true
	_rifle_burst_revision+=1
	while _shotgun_magazine<Shotgun.CAPACITY and get_held_item()==rifle and revision==_held_selection_revision:
		var available:=_shotgun_reserve>0
		for item in inventory.items:
			available=available or (item.item_type=="ammo_shell" and item.quantity>0)
		if not available:
			break
		var clip:=_pick_rifle_reload_animation()
		if third_person_animation_player!=null and third_person_animation_player.has_animation(clip):
			third_person_action_animation=clip
			third_person_action_timer=Shotgun.INSERT_TIME
			third_person_action_start_offset=0.0
			third_person_animation_player.play(clip,.08)
			third_person_animation_player.speed_scale=third_person_animation_player.get_animation(clip).length/Shotgun.INSERT_TIME
		_play_reload_sound()
		if not await _await_local_action(Shotgun.INSERT_TIME):
			break
		if is_dead or get_held_item()!=rifle or revision!=_held_selection_revision:
			break
		if _shotgun_reserve<=0:
			for i in inventory.items.size():
				var item=inventory.items[i]
				if item.item_type=="ammo_shell" and item.quantity>0:
					_shotgun_reserve+=ammo_item_rounds(str(item.item_name),float(item.use_value))
					inventory.remove_index(i,1)
					break
		if _shotgun_reserve<=0:
			break
		_shotgun_reserve-=1
		_shotgun_magazine+=1
		var main:=get_tree().current_scene
		if main!=null and main.has_method("_sync_local_player_inventory"):
			main.call_deferred("_sync_local_player_inventory")
	_is_reloading=false
	notice.emit(GameLang.t("Escopeta: %d/%d cartuchos · %d en reserva.", "Shotgun: %d/%d shells · %d in reserve.")%[_shotgun_magazine,Shotgun.CAPACITY,_shotgun_reserve])

func rifle_ammo_state() -> Dictionary:
	return {"initialized":_rifle_ammo_initialized,"magazine":_rifle_magazine,"reserve":_rifle_reserve_ammo,
		"m4_initialized":_m4_ammo_initialized,"m4_magazine":_m4_magazine,"m4_reserve":_m4_reserve_ammo,
		"shotgun_magazine":_shotgun_magazine,"shotgun_reserve":_shotgun_reserve}

func restore_shotgun_ammo(ammo: Dictionary) -> void:
	_shotgun_magazine=clampi(int(ammo.get("shotgun_magazine",0)),0,Shotgun.CAPACITY)
	_shotgun_reserve=maxi(0,int(ammo.get("shotgun_reserve",0)))

static func ammo_item_is_m4(item_name: String) -> bool:
	return item_name.findn("5.56") >= 0 or item_name.findn("5,56") >= 0 or item_name.findn("m4") >= 0 or item_name.findn("asalto") >= 0

static func ammo_weapon_name(item_name: String) -> String:
	return Shotgun.NAME if Shotgun.is_shell(item_name) else (M4_NAME if ammo_item_is_m4(item_name) else RIFLE_NAME)

static func ammo_item_rounds(item_name: String, use_value: float) -> int:
	if use_value > 0.0:
		return int(use_value)
	if Shotgun.is_shell(item_name): return 1
	return M4_MAG_SIZE if ammo_item_is_m4(item_name) else RIFLE_MAG_SIZE

# Primer item de municion del inventario cuyo calibre sirve al fusil en
# manos (5.56/M4 vs el resto), o -1 — el mismo reparto que _load_ammo_item.
func _first_ammo_item_index(is_m4_caliber: bool) -> int:
	if inventory == null:
		return -1
	for i in range(inventory.items.size()):
		var it = inventory.items[i]
		if it == null or str(it.item_type) != "ammo" or int(it.quantity) <= 0:
			continue
		if ammo_item_is_m4(str(it.item_name)) == is_m4_caliber:
			return i
	return -1

func _load_ammo_item(item, index := -1) -> void:
	if item == null or inventory == null or str(item.item_type) not in ["ammo","ammo_shell"]:
		return
	var idx: int = index if index >= 0 else inventory.items.find(item)
	if idx < 0:
		return
	if str(item.item_type)=="ammo_shell":
		_shotgun_reserve+=ammo_item_rounds(str(item.item_name),float(item.use_value))
		inventory.remove_index(idx,1)
		notice.emit(GameLang.t("Cartucho guardado. Reserva: %d.", "Shell stored. Reserve: %d.")%_shotgun_reserve)
		var shell_world:=get_tree().current_scene
		if shell_world!=null and shell_world.has_method("_sync_local_player_inventory"):
			shell_world.call_deferred("_sync_local_player_inventory")
		return
	# La 5.56 del M4 va a su propia reserva; el resto alimenta el 7.62 del
	# francotirador. Los nombres de los items de municion deciden el calibre.
	var ammo_name := str(item.item_name)
	var is_556 := ammo_item_is_m4(ammo_name)
	var rounds := ammo_item_rounds(ammo_name, float(item.use_value))
	inventory.remove_index(idx, 1)
	if is_556:
		_m4_reserve_ammo += rounds
	else:
		_rifle_reserve_ammo += rounds
	notice.emit(GameLang.t("Munición guardada: +%d balas de reserva (%d en total). Mantén el fusil en las manos y pulsa [R] para recargar.", "Ammo stored: +%d reserve rounds (%d total). Keep the rifle in your hands and press [R] to reload.") % [rounds, _m4_reserve_ammo if is_556 else _rifle_reserve_ammo])
	var main := get_tree().current_scene
	if main != null and main.get("hud") != null:
		if main.hud.has_method("_update_equipment_labels"):
			main.hud._update_equipment_labels()
		if main.hud.has_method("_update_inventory"):
			main.hud._update_inventory()
	if main != null and main.has_method("_sync_local_player_inventory"):
		main.call_deferred("_sync_local_player_inventory")

func get_rifle_info(weapon_name := "") -> Dictionary:
	if (weapon_name if not weapon_name.is_empty() else _held_rifle_name())==Shotgun.NAME:
		return {"name":Shotgun.NAME,"ammo_type":"Cartuchos 12","magazine":_shotgun_magazine,
			"mag_size":Shotgun.CAPACITY,"reserve":_shotgun_reserve,"magazines_left":_shotgun_reserve,
			"damage":Shotgun.DAMAGE*Shotgun.PELLETS,"range":Shotgun.RANGE,"magnification":1.45,
			"zoom_fixed":true,"iron_sights":true,"zero_range":25.0,"scope_fov":40.0}
	var is_m4 := _held_is_m4() if weapon_name.is_empty() else weapon_name == M4_NAME
	if is_m4:
		return {
			"name": M4_NAME,
			"ammo_type": M4_AMMO_TYPE,
			"magazine": _m4_magazine,
			"mag_size": M4_MAG_SIZE,
			"reserve": _m4_reserve_ammo,
			"magazines_left": int(ceil(float(maxi(0, _m4_reserve_ammo)) / float(M4_MAG_SIZE))),
			"damage": M4_DAMAGE,
			"range": RIFLE_RANGE,
			"magnification": M4_SCOPE_MAGNIFICATIONS[0],
			"zoom_fixed": true,
			"iron_sights": true,
			"zero_range": 100.0,
			"scope_fov": camera.fov if camera != null else 40.0,
		}
	return {
		"name": RIFLE_NAME,
		"ammo_type": RIFLE_AMMO_TYPE,
		"magazine": _rifle_magazine,
		"mag_size": RIFLE_MAG_SIZE,
		"reserve": _rifle_reserve_ammo,
		"magazines_left": get_vest_magazines_count(),
		"damage": RIFLE_DAMAGE,
		"range": RIFLE_RANGE,
		"magnification": _rifle_scope_mags()[clampi(_scope_zoom_index, 0, _rifle_scope_mags().size() - 1)],
		"zoom_fixed": false,
		"iron_sights": false,
		"zero_range": _rifle_zero_range,
		"scope_fov": camera.fov if camera != null else 15.0,
	}

func get_wind_info() -> Dictionary:
	return {
		"strength": _wind_strength,
		"direction": _wind_dir,
		"target_strength": _wind_target_strength,
	}

func _rifle_sight_hit(origin: Vector3, direction: Vector3, excluded: Array[RID]) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction.normalized() * RIFLE_RANGE, 5)
	var world := get_tree().current_scene
	var ignored := excluded.duplicate()
	var cabins := VehicleShots.along(world,query.from,query.to,ignored) if world else []
	query.exclude = ignored
	query.collide_with_areas = true
	query.hit_from_inside = true
	var space := get_world_3d().direct_space_state
	var hit := VehicleShots.trace(space,query,cabins,ignored)
	if world != null and world.has_method("raycast_distant_props"):
		var endpoint: Vector3 = hit.position if not hit.is_empty() else query.to
		var distant: Dictionary = world.raycast_distant_props(origin, endpoint)
		if not distant.is_empty():
			hit = distant
	return hit

func _apply_rifle_recoil(is_m4: bool) -> void:
	var recoil_kick := M4_RECOIL if is_m4 else 8.0
	if is_prone:
		recoil_kick *= 0.375
	elif is_crouching:
		recoil_kick *= 0.625
	if _is_aiming:
		recoil_kick *= 0.7
	_recoil_pitch -= deg_to_rad(recoil_kick)
	_recoil_yaw += deg_to_rad(randf_range(-recoil_kick * 0.4, recoil_kick * 0.4))
	if camera != null:
		camera.rotation.x = _pitch + _recoil_pitch + _breath_pitch_offset
		camera.rotation.y = _recoil_yaw + _breath_yaw_offset

func _building_busy() -> bool:
	return has_meta("construction_modal") or has_meta("construction_preview") or has_meta("construction_work") or not str(get_meta("construction_tow","")).is_empty()

func _shoot_rifle() -> void:
	if _building_busy() or is_climbing_ladder:
		return
	var held = get_held_item()
	if is_dead or _is_reloading or camera == null or held == null or held.item_type != "weapon_rifle":
		return
	# Capture the sight line before recoil moves the camera.
	var aim_point := camera.get_viewport().get_visible_rect().size * 0.5 + (Vector2.ZERO if _is_aiming else _aim_screen_offset)
	var cam_ray_origin := camera.project_ray_origin(aim_point)
	var cam_ray_dir := camera.project_ray_normal(aim_point)
	if _shoot_cooldown > 0.0:
		return
	if _loaded_rounds() <= 0:
		if _reserve_rounds() > 0:
			notice.emit(GameLang.t("Cargador vacío. Recargando... (o pulsa [R])", "Magazine empty. Reloading... (or press [R])"))
			_reload_rifle()
		else:
			notice.emit(GameLang.t("Sin munición. No quedan cargadores ni balas de reserva.", "No ammo. No magazines or reserve rounds left."))
		return
	var is_m4_shot := _held_is_m4()
	var energy_cost := M4_ENERGY_COST if is_m4_shot else 3.0
	if stats.energy < energy_cost:
		notice.emit(GameLang.t("Estas demasiado cansado para disparar.", "You are too tired to shoot."))
		return
	var burst_rounds := mini(M4_BURST_ROUNDS, _loaded_rounds()) if is_m4_shot else 1
	# Consume only rounds that actually leave the barrel.
	_set_loaded_rounds(_loaded_rounds() - 1)
	_rifle_burst_revision += 1
	var burst_revision := _rifle_burst_revision
	var selection_revision := _held_selection_revision
	var _cpt := Time.get_ticks_usec()
	var _cpt2 := _cpt
	if CombatProf.enabled: CombatProf.event("shot.local")
	_shoot_cooldown = _rifle_cooldown_time()
	_crosshair_bloom = minf(_crosshair_bloom + 26.0, 60.0)
	stats.energy = max(0.0, stats.energy - energy_cost)
	stats.changed.emit()
	_is_firing = true
	var main_shot := get_tree().current_scene if is_inside_tree() else null
	if main_shot != null and main_shot.has_method("_sync_local_player_inventory"):
		main_shot.call_deferred("_sync_local_player_inventory")
	# Notify nearby wildlife of gunshot — all animals flee running
	var gunshot_pos := global_position
	for w in get_tree().get_nodes_in_group("wildlife"):
		if w == null or not is_instance_valid(w) or not (w is Node3D):
			continue
		if not w.has_method("flee_from_gunshot"):
			continue
		# flee_from_gunshot repite esta misma comprobación por dentro; filtrar
		# aquí evita la llamada para toda la fauna fuera de oído.
		if (w as Node3D).global_position.distance_to(gunshot_pos) > 120.0:
			continue
		w.flee_from_gunshot(gunshot_pos, 120.0)
	if CombatProf.enabled: CombatProf.mark("pc.shoot_alert_wild", _cpt2); _cpt2 = Time.get_ticks_usec()
	_apply_rifle_recoil(is_m4_shot)
	if third_person_animation_player != null:
		var fire_anim_name := ""
		if is_prone and not _rifle_prone_fire_animation.is_empty():
			fire_anim_name = _rifle_prone_fire_animation
		elif is_sitting and not _rifle_sit_fire_animation.is_empty():
			fire_anim_name = _rifle_sit_fire_animation
		elif not _rifle_fire_animation.is_empty():
			fire_anim_name = _rifle_fire_animation
		if not fire_anim_name.is_empty():
			var fire_anim := third_person_animation_player.get_animation(fire_anim_name)
			if fire_anim != null:
				fire_anim.loop_mode = Animation.LOOP_NONE
			third_person_action_animation = fire_anim_name
			third_person_action_timer = 1.0
			if velocity.x * velocity.x + velocity.z * velocity.z < 0.01:
				third_person_animation_player.play(fire_anim_name, 0.05)
	if not _is_aiming and not is_sitting and not is_prone:
		_update_rifle_visuals(0.0)
		_on_skeleton_updated()
	if CombatProf.enabled: CombatProf.mark("pc.shoot_anim", _cpt2); _cpt2 = Time.get_ticks_usec()
	_play_shoot_sound(is_m4_shot)
	if CombatProf.enabled: CombatProf.mark("fx.shoot_sound", _cpt2); _cpt2 = Time.get_ticks_usec()
	var space_state := get_world_3d().direct_space_state
	if _cached_rids_dirty:
		_cached_exclude_rids = [self.get_rid()]
		_collect_child_collision_rids(self, _cached_exclude_rids)
		_cached_rids_dirty = false
	var exclude_arr: Array[RID] = _cached_exclude_rids.duplicate()
	if is_instance_valid(rowing_boat):
		exclude_arr.append(rowing_boat.get_rid())
		_collect_child_collision_rids(rowing_boat, exclude_arr)
	var aim_dir: Vector3 = cam_ray_dir.normalized()
	var spread_rad := deg_to_rad(_current_spread_deg())
	# Uniform disk spread, without the old square-shaped distribution.
	var angle := randf()*TAU
	var radius := sqrt(randf())*tan(spread_rad)
	var right := camera.global_basis.x.normalized()
	var up := right.cross(aim_dir).normalized()
	aim_dir = (aim_dir+right*cos(angle)*radius+up*sin(angle)*radius).normalized()
	var shot_origin := global_position + Vector3(0, 0.3 if is_prone else (1.0 if is_crouching else 1.4), 0)
	# Validate against the character, not the third-person camera several
	# metres behind it. Camera distance previously forced a waist-level origin.
	if is_instance_valid(_rifle_muzzle):
		var muzzle_pos: Vector3 = _rifle_muzzle.global_position
		if muzzle_pos.is_finite() and muzzle_pos.distance_to(global_position) < 3.5:
			shot_origin = muzzle_pos
	# Adjustable optical zero in ADS; in third-person hip-fire, converge the
	# muzzle onto whatever is under the crosshair ray so the 6.5 m camera
	# offset does not send close shots below the target.
	var muzzle_speed := Shotgun.SPEED if _held_rifle_name()==Shotgun.NAME else (M4_MUZZLE_SPEED if _held_is_m4() else RIFLE_MUZZLE_SPEED)
	var converge_dist := _rifle_zero_range if _is_aiming and not is_m4_shot else 100.0
	if _held_rifle_name()==Shotgun.NAME: converge_dist=25.0
	# Scoped shots converge on whatever the crosshair actually touches, same
	# as hip fire: a fixed zero left aimed shots dropping below targets past
	# ~200 m. With no sight hit the manual zero (Alt+wheel) still applies.
	if space_state != null:
		var sight_hit := _rifle_sight_hit(cam_ray_origin, cam_ray_dir, exclude_arr)
		if not sight_hit.is_empty():
			var hit_d := cam_ray_origin.distance_to(sight_hit.position)
			if hit_d > 2.5:
				converge_dist = clampf(hit_d, 3.0, RIFLE_RANGE)
	var zero_target := cam_ray_origin + aim_dir * converge_dist
	var drop_dist := minf(shot_origin.distance_to(zero_target), converge_dist if _is_aiming else 100.0)
	var flight_time := -log(maxf(0.05, 1.0 - drop_dist * 0.12 / muzzle_speed)) / 0.12
	zero_target.y += 9.81 / 0.12 * (flight_time - drop_dist / muzzle_speed)
	aim_dir = (zero_target - shot_origin).normalized()
	if aim_dir.length_squared() < 0.5:
		aim_dir = cam_ray_dir
	# A muzzle pushed through cover must not shoot through that cover.
	var obstruction := PhysicsRayQueryParameters3D.create(cam_ray_origin, shot_origin, 5)
	obstruction.exclude = exclude_arr
	obstruction.collide_with_areas = false
	obstruction.hit_from_inside = true
	var blocked := space_state.intersect_ray(obstruction)
	if not blocked.is_empty():
		shot_origin = blocked.position - aim_dir*.01
	var shot_wind := _wind_dir * _wind_strength
	if CombatProf.enabled: CombatProf.mark("pc.shoot_aim_rays", _cpt2)
	_launch_rifle_projectile(shot_origin, aim_dir, shot_wind, exclude_arr, true, is_m4_shot)
	# Fogonazo en la punta REAL del cañon (sin rayo/trazadora).
	var flash_pos: Vector3 = shot_origin
	if CombatProf.enabled: _cpt2 = Time.get_ticks_usec()
	_spawn_muzzle_flash(flash_pos, aim_dir)
	if CombatProf.enabled: CombatProf.mark("fx.muzzle", _cpt2)
	for extra_i in range(1, burst_rounds):
		get_tree().create_timer(0.09 * float(extra_i)).timeout.connect(func():
			if not is_inside_tree() or is_dead or _is_reloading or _building_busy() or is_climbing_ladder \
					or camera == null or not _held_is_m4() or get_held_item() != held or _held_selection_revision != selection_revision \
					or _rifle_burst_revision != burst_revision or _loaded_rounds() <= 0:
				return
			var b_vp := camera.get_viewport().get_visible_rect().size * 0.5 + (Vector2.ZERO if _is_aiming else _aim_screen_offset)
			var b_cam_orig := camera.project_ray_origin(b_vp)
			var b_cam_dir := camera.project_ray_normal(b_vp).normalized()
			var b_right := camera.global_basis.x.normalized()
			var b_up := b_right.cross(b_cam_dir).normalized()
			var b_ang := randf() * TAU
			var b_rad := sqrt(randf()) * tan(spread_rad * 1.15)
			var b_aim := (b_cam_dir + b_right * cos(b_ang) * b_rad + b_up * sin(b_ang) * b_rad).normalized()
			var b_origin := global_position + Vector3(0, 0.3 if is_prone else (1.0 if is_crouching else 1.4), 0)
			if is_instance_valid(_rifle_muzzle):
				var b_muzzle_pos: Vector3 = _rifle_muzzle.global_position
				if b_muzzle_pos.is_finite() and b_muzzle_pos.distance_to(global_position) < 3.5:
					b_origin = b_muzzle_pos
			var b_space := get_world_3d().direct_space_state
			var b_conv := 100.0
			if b_space != null:
				var b_sh := _rifle_sight_hit(b_cam_orig, b_cam_dir, exclude_arr)
				if not b_sh.is_empty():
					var b_hd := b_cam_orig.distance_to(b_sh.position)
					if b_hd > 2.5:
						b_conv = clampf(b_hd, 3.0, RIFLE_RANGE)
			var b_zero := b_cam_orig + b_aim * b_conv
			var b_drop_d := minf(b_origin.distance_to(b_zero), b_conv if _is_aiming else 100.0)
			var b_ft := -log(maxf(0.05, 1.0 - b_drop_d * 0.12 / M4_MUZZLE_SPEED)) / 0.12
			b_zero.y += 9.81 / 0.12 * (b_ft - b_drop_d / M4_MUZZLE_SPEED)
			var b_dir := (b_zero - b_origin).normalized()
			if b_dir.length_squared() < 0.5:
				b_dir = b_cam_dir
			if b_space != null:
				var b_obs := PhysicsRayQueryParameters3D.create(b_cam_orig, b_origin, 5)
				b_obs.exclude = exclude_arr
				b_obs.collide_with_areas = false
				b_obs.hit_from_inside = true
				var b_blk := b_space.intersect_ray(b_obs)
				if not b_blk.is_empty():
					b_origin = b_blk.position - b_dir * 0.01
			_apply_rifle_recoil(true)
			_set_loaded_rounds(_loaded_rounds() - 1)
			_launch_rifle_projectile(b_origin, b_dir, shot_wind, exclude_arr, true, true)
			_play_shoot_sound(true)
			var world := get_tree().current_scene
			if world != null and world.has_method("_sync_local_player_inventory"):
				world.call_deferred("_sync_local_player_inventory")
			if world != null and world.get("hud") != null and world.hud.has_method("_update_equipment_labels"):
				world.hud._update_equipment_labels()
			_spawn_muzzle_flash(b_origin, b_dir)
			_report_local_rifle_shot(b_origin, b_dir, shot_wind))
	if _is_aiming and _scope_overlay != null and is_instance_valid(_scope_overlay) and _scope_overlay.has_method("muzzle_flash"):
		_scope_overlay.muzzle_flash()
	_report_local_rifle_shot(shot_origin, aim_dir, shot_wind)
	# Refrescar contador de municion en el HUD
	if CombatProf.enabled: _cpt2 = Time.get_ticks_usec()
	var main := get_tree().current_scene
	if main != null and main.get("hud") != null and main.hud.has_method("_update_equipment_labels"):
		main.hud._update_equipment_labels()
	if CombatProf.enabled: CombatProf.mark("pc.shoot_hud", _cpt2); CombatProf.mark("pc.shoot_local", _cpt)

func _report_local_rifle_shot(origin: Vector3, direction: Vector3, wind: Vector3) -> void:
	if is_puppet:
		return
	var net := get_node_or_null("/root/NetworkManager")
	if net != null and net.is_connected and not net.is_host:
		net.player_shot_rifle.rpc_id(1, net.get_my_id(), origin, direction, wind)
		return
	# The host cannot RPC itself. Its player already played the shot locally.
	var scene := get_tree().current_scene
	if scene != null and scene.get("survivor_bot_mgr") != null:
		scene.survivor_bot_mgr.notify_sound_event(1, origin, "gunshot", 220.0)
	if net != null and net.is_connected and net.is_host:
		for pid in multiplayer.get_peers():
			if net.peer_alive(pid):
				net.player_shot_rifle.rpc_id(pid, 1, origin, direction, wind)

## Virtual hull damage is shared by bots, local players and the dedicated server.
## Resolve from the equipment at launch, even if the actor has since switched items.
static func hull_hit_damage(weapon: String, distance: float) -> float:
	if not is_finite(distance) or distance < 0.0:
		return 0.0
	match weapon:
		M4_NAME: return 26.0 * exp(-.0002 * distance)
		RIFLE_NAME: return 48.0 * exp(-.0002 * distance)
		Shotgun.NAME: return Shotgun.DAMAGE * exp(-.025 * distance)
		_: return 0.0

static func firearm_actor_damage(weapon: String, distance: float, head: bool) -> float:
	match weapon:
		M4_NAME: return (M4_PVP_HEAD if head else M4_PVP_BODY)*exp(-.0002*distance)
		RIFLE_NAME: return (120.0 if head else 60.0)*exp(-.0002*distance)
		Shotgun.NAME: return Shotgun.DAMAGE*(1.5 if head else 1.0)*exp(-.025*distance)
		_: return 0.0

func _apply_rifle_damage(collider, hit_pos: Vector3, hit_dist: float, hit_normal: Vector3 = Vector3.UP, is_m4 := false, shotgun := false) -> void:
	var _cpt := Time.get_ticks_usec()
	var weapon := Shotgun.NAME if shotgun else (M4_NAME if is_m4 else RIFLE_NAME)
	if collider is VehicleShots.Rider:
		# The dedicated host retraces the shot, never a client hit report.
		var craft: Node = collider.vehicle
		if not is_puppet and craft._authority:
			craft.world._server_aircraft_contact(collider,hit_pos,hit_dist,hit_normal,craft.local_peer(),weapon)
		_spawn_blood_splatter(hit_pos,1.8 if collider.head else 1.3)
		_hit_marker(not craft.carries(collider.id))
		return
	if collider is Node3D and collider.has_method("apply_hull_damage"):
		# A human host (including solo) owns the local simulation. On a
		# remote client the hull rejects local changes and only shows FX.
		if not is_puppet and collider.apply_hull_damage(hull_hit_damage(weapon, hit_dist), collider.local_peer()):
			_hit_marker(collider.destroyed)
		_spawn_bullet_impact(hit_pos, hit_normal, collider)
		return
	# Smooth energy loss; damage remains a game abstraction rather than a medical model.
	var damage := (Shotgun.DAMAGE if shotgun else (M4_DAMAGE if is_m4 else RIFLE_DAMAGE)) * exp((-.025 if shotgun else -.0002)*hit_dist)
	var weapon_kind := "m4" if is_m4 else "rifle"
	var is_headshot := false
	if collider is Node3D:
		var node: Node3D = collider as Node3D
		# Find the damageable entity by walking up the tree, skipping self
		var target_node: Node = null
		if node.name == "HeadHitbox":
			is_headshot = true
			var parent: Node = node.get_parent()
			while parent != null:
				if parent == self:
					break
				if parent.has_method("take_damage") and _is_rifle_damage_target(parent):
					target_node = parent
					break
				parent = parent.get_parent()
		elif node.name == "BodyHitbox":
			var parent: Node = node.get_parent()
			while parent != null:
				if parent == self:
					break
				if parent.has_method("take_damage") and _is_rifle_damage_target(parent):
					target_node = parent
					break
				parent = parent.get_parent()
		else:
			var walked: Node = node
			while walked != null:
				if walked == self:
					break
				if walked.has_method("take_damage") and _is_rifle_damage_target(walked):
					target_node = walked
					break
				walked = walked.get_parent()
		if target_node != null:
			var is_player_target := target_node is PlayerController or target_node.is_in_group("remote_player") or target_node.is_in_group("net_player_proxy")
			if is_player_target:
				_apply_rifle_target_damage(target_node, firearm_actor_damage(weapon, hit_dist, is_headshot), weapon_kind)
				_spawn_blood_splatter(hit_pos, 1.8 if is_headshot else 1.3)
				_hit_marker(bool(target_node.get("is_dead")))
				notice.emit(GameLang.t("¡Disparo en la cabeza!", "Headshot!") if is_headshot else GameLang.t("¡Impacto al jugador!", "Player hit!"))
				return
			if is_headshot:
				_apply_rifle_target_damage(target_node, damage * (1.5 if shotgun else 3.0), weapon_kind)
			else:
				_apply_rifle_target_damage(target_node, damage, weapon_kind)
			_spawn_blood_splatter(hit_pos)
			_hit_marker(bool(target_node.get("_is_dead")))
			return
		# Handle net_player_proxy directly
		if node.is_in_group("net_player_proxy"):
			var peer_id: int = node.get_meta("peer_id", 0)
			var is_proxy_dead: bool = node.get_meta("proxy_dead", false)
			if not is_proxy_dead and peer_id != 0:
				# Capsula sin hitboxes: la cabeza es el tercio superior de la
				# postura actual (los proxies del servidor no tienen HeadHitbox).
				var _cap_top := 0.55 if bool(node.get_meta("prone", false)) or bool(node.get_meta("sleeping", false)) else (1.25 if bool(node.get_meta("crouching", false)) or bool(node.get_meta("sitting", false)) else 1.72)
				if hit_pos.y - node.global_position.y >= _cap_top - 0.35:
					is_headshot = true
				var proxy_dmg := firearm_actor_damage(weapon, hit_dist, is_headshot)
				var scene_node := get_tree().current_scene
				if scene_node != null and scene_node.has_method("_net_damage_player"):
					var my_id := 1
					var net_node := scene_node.get_node_or_null("/root/NetworkManager")
					if net_node != null and net_node.has_method("get_my_id"):
						my_id = net_node.get_my_id()
					scene_node._net_damage_player(peer_id, proxy_dmg, my_id, "m4" if is_m4 else "rifle")
				else:
					var hp: float = node.get_meta("proxy_health", 100.0)
					hp = max(0.0, hp - proxy_dmg)
					node.set_meta("proxy_health", hp)
					node.set_meta("saved_health", hp)
					if hp <= 0.0:
						node.set_meta("proxy_dead", true)
						node.remove_from_group("net_player_proxy")
						if scene_node != null:
							if scene_node.has_method("_drop_player_loot"):
								scene_node._drop_player_loot(peer_id, node)
							if scene_node.has_method("_broadcast_player_death") and not node.get_meta("death_broadcasted", false):
								node.set_meta("death_broadcasted", true)
								scene_node._broadcast_player_death(peer_id, node)
					else:
						var net_node := get_tree().current_scene.get_node_or_null("/root/NetworkManager")
						if net_node != null and net_node.peer != null and net_node.peer.has_peer(peer_id):
							net_node.apply_damage_to_client.rpc_id(peer_id, proxy_dmg, "m4" if is_m4 else "rifle")
			_spawn_blood_splatter(hit_pos)
			_hit_marker(true)
			return
		if node.has_method("apply_damage"):
			node.apply_damage(damage)
	# Non-living surface: dust puff, debris chips and a bullet hole decal
	_alert_wildlife_near_point(hit_pos, 85.0)
	if CombatProf.enabled: CombatProf.mark("pc.rifle_alert_wild", _cpt)
	_spawn_bullet_impact(hit_pos, hit_normal, collider)
	if CombatProf.enabled: CombatProf.mark("pc.apply_rifle_damage", _cpt)

func _is_rifle_damage_target(node: Node) -> bool:
	return node is PlayerController or node.is_in_group("wildlife") or node.is_in_group("npc") or node.is_in_group("net_player_proxy") or node.is_in_group("remote_player")

func _apply_rifle_target_damage(target: Node, amount: float, weapon_kind: String = "rifle") -> void:
	# Remote-player puppets report the weapon so the server can validate the
	# shot distance per weapon type; NPCs use their own two-arg signature.
	if target is PlayerController or target.is_in_group("remote_player"):
		target.take_damage(amount, false, weapon_kind)
	elif target.is_in_group("net_player_proxy"):
		var peer_id: int = target.get_meta("peer_id", 0)
		var scene_node := get_tree().current_scene if is_inside_tree() else null
		if peer_id != 0 and scene_node != null and scene_node.has_method("_net_damage_player"):
			var my_id := 1
			var net_node := scene_node.get_node_or_null("/root/NetworkManager")
			if net_node != null and net_node.has_method("get_my_id"):
				my_id = net_node.get_my_id()
			scene_node._net_damage_player(peer_id, amount, my_id, weapon_kind)
	elif target is WildlifeController:
		target.take_damage(amount, false, self)
	else:
		target.take_damage(amount, false)

func _spawn_bullet_tracer(from_pos: Vector3, dir: Vector3) -> void:
	var scene := get_tree().current_scene
	if scene == null or dir.length_squared() < 0.001:
		return
	# Short-lived bright streak so remote shots are seen, not only heard.
	var tracer := MeshInstance3D.new()
	tracer.name = "BulletTracer"
	var mesh := BoxMesh.new()
	var length := 14.0
	mesh.size = Vector3(0.02, 0.02, length)
	tracer.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.9, 0.55, 0.9)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.8, 0.35)
	mat.emission_energy_multiplier = 3.0
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tracer.material_override = mat
	scene.add_child(tracer)
	var forward := dir.normalized()
	tracer.global_position = from_pos + forward * (length * 0.5)
	tracer.look_at(from_pos + forward * length, Vector3.UP)
	var t := get_tree().create_timer(0.09)
	t.timeout.connect(tracer.queue_free)

static var _blood_drops_ramp: GradientTexture1D = null
static var _blood_mist_ramp: GradientTexture1D = null
static var _blood_drops_mesh: QuadMesh = null
static var _blood_mist_mesh: QuadMesh = null
static var _blood_mist_scale: CurveTexture = null
static var _blood_drops_mat: ParticleProcessMaterial = null
static var _blood_mist_mat: ParticleProcessMaterial = null

func _prepare_blood_effects() -> Node3D:
	var scene := get_tree().current_scene
	if scene == null: return null
	var pool := scene.get_node_or_null("CombatBloodEffects")
	if pool != null: return pool
	if _blood_drops_ramp == null:
		_blood_drops_ramp = _make_fade_ramp(0.03, 0.75)
		_blood_mist_ramp = _make_fade_ramp(0.08, 0.5)
		_blood_drops_mesh = _make_soft_mesh(Vector2(0.05, 0.05), Color.WHITE)
		_blood_mist_mesh = _make_soft_mesh(Vector2(0.22, 0.22), Color.WHITE)
		var mist_curve := Curve.new()
		mist_curve.add_point(Vector2(0.0, 0.5))
		mist_curve.add_point(Vector2(1.0, 1.8))
		_blood_mist_scale = CurveTexture.new()
		_blood_mist_scale.curve = mist_curve
		_blood_drops_mat = ParticleProcessMaterial.new()
		_blood_drops_mat.direction = Vector3(0, 1, 0)
		_blood_drops_mat.spread = 70.0
		_blood_drops_mat.initial_velocity_min = 3.0
		_blood_drops_mat.initial_velocity_max = 8.0
		_blood_drops_mat.gravity = Vector3(0, -18.0, 0)
		_blood_drops_mat.scale_min = 0.4
		_blood_drops_mat.scale_max = 1.1
		_blood_drops_mat.color = Color(0.45, 0.01, 0.01, 1.0)
		_blood_drops_mat.hue_variation_min = -0.02
		_blood_drops_mat.hue_variation_max = 0.02
		_blood_drops_mat.color_ramp = _blood_drops_ramp
		_blood_mist_mat = ParticleProcessMaterial.new()
		_blood_mist_mat.direction = Vector3(0, 0.4, 0)
		_blood_mist_mat.spread = 80.0
		_blood_mist_mat.initial_velocity_min = 0.5
		_blood_mist_mat.initial_velocity_max = 2.2
		_blood_mist_mat.gravity = Vector3(0, -0.8, 0)
		_blood_mist_mat.damping_min = 1.5
		_blood_mist_mat.damping_max = 3.0
		_blood_mist_mat.scale_min = 0.4
		_blood_mist_mat.scale_max = 0.9
		_blood_mist_mat.color = Color(0.35, 0.0, 0.0, 0.55)
		_blood_mist_mat.color_ramp = _blood_mist_ramp
		_blood_mist_mat.scale_curve = _blood_mist_scale
	pool = preload("res://scripts/CombatBloodEffects.gd").new()
	pool.name = "CombatBloodEffects"
	scene.add_child(pool)
	pool.configure(_blood_drops_mat, _blood_drops_mesh, _blood_mist_mat, _blood_mist_mesh)
	return pool

func prepare_combat_effects() -> void:
	WindowGlass.prepare_break()
	_prepare_muzzle_flash().warm_up()
	_prepare_casing_effects()
	var pool := _prepare_blood_effects()
	if pool != null: pool.warm_up()
	var impacts := _prepare_impact_effects()
	if impacts != null: impacts.warm_up()
	_get_bullet_hole_mesh_pair(false)
	_get_bullet_hole_mesh_pair(true)
	for kind in WarDamage.Kind.values():
		_bullet_hole_finish(kind)
	# Los GLB de armas se instancian la primera vez que un puppet las muestra;
	# un load() frio dentro del RPC de disparo eran ~100 ms de parseo GLB en
	# pleno combate (el congelamiento del primer tiro). _model_cache es
	# estatico: calentarlo una vez cubre puppets y proyectiles de la sesion.
	var warm_paths: Array = [M4_MODEL, REAL_RIFLE_MODEL, _rifle_model_path_for(Shotgun.NAME),
			M4_MAGAZINE_MODEL, RIFLE_MAGAZINE_MODEL,
			WOODEN_BOW_MODEL, REINFORCED_BOW_MODEL,
			ARROW_WOOD_MODEL, ARROW_STONE_MODEL, ARROW_BONE_MODEL,
			REAL_AXE_MODEL, REAL_TORCH_MODEL, REAL_WOOD_STICK_MODEL, REAL_PLASTIC_BOTTLE_MODEL, REAL_BACKPACK_MODEL,
			GameConst.MILITARY_BACKPACK_MODEL, GameConst.MILITARY_HELMET_MODEL]
	# These same shared resources are used when a remote survivor finds gear.
	# Warm assets only: do not equip the local player or alter their inventory.
	for variant in MilitaryJackets.VARIANTS.values():
		warm_paths.append(MilitaryJackets.DIRECTORY + "military_jacket_" + str(variant) + ".glb")
	for _wpath in warm_paths:
		var _warm := _load_external_node3d(_wpath)
		if _warm != null:
			if _wpath in [GameConst.MILITARY_HELMET_MODEL, REAL_WOOD_STICK_MODEL, REAL_AXE_MODEL, REAL_TORCH_MODEL]:
				for mesh in _warm.find_children("*", "MeshInstance3D", true, false):
					if mesh.mesh != null:
						preload("res://scripts/HeadwearFit.gd")._surface_arrays(mesh.mesh)
			_warm.free()
	for kind in ["soldier", "mboots", "gloves"]:
		MaterialFactory.make_clothing_material(kind, Color.WHITE)
	MilitaryBoots.prepare()
	MaterialFactory.make_camo_texture(Color(0.18, 0.22, 0.13))
	Shotgun.prepare_hands()
	var hand_mesh := _find_mesh_in_third_person("Desnudo_hands")
	if hand_mesh != null and hand_mesh.mesh != null:
		preload("res://scripts/SkinnedHandGeometry.gd").centroids(hand_mesh.mesh)
	if not is_instance_valid(_pain_audio_player):
		_pain_audio_player = _make_action_sound_player("PainSound")
	if not is_instance_valid(_shot_audio_player):
		_shot_audio_player = _make_action_sound_player("ShotReceivedSound")
	if not is_instance_valid(_bite_audio_player):
		_bite_audio_player = _make_action_sound_player("AnimalBiteImpact", 7.0, 32.0)
	preload("res://scripts/WildlifeAudio.gd").prepare()
	# Small shared audio assets are decoded during loading, not the first bite.
	for path in [M4_SHOOT_SOUND, RIFLE_RELOAD_SOUND, "res://assets/audio/disparo.wav", "res://assets/audio/punch_swing.wav", "res://assets/audio/recibirdisparo.mp3", "res://assets/audio/punch_impact.wav",
			Shotgun.FIRE_SOUND, Shotgun.PUMP_SOUND, Shotgun.INSERT_SOUND,
		"res://assets/external/audio/downloaded/pain1.wav", "res://assets/external/audio/downloaded/pain2.wav",
		"res://assets/external/audio/downloaded/pain3.wav"]:
		_load_audio_stream(path)

# --- Warm-up de RENDER durante la carga -------------------------------------
# prepare_combat_effects() calienta recursos (load/instancias/texturas), pero
# el renderer Compatibility solo compila el pipeline de cada material cuando
# se dibuja por primera vez: el primer fogonazo costaba ~300 ms, el primer
# agujero de bala ~185 ms y el primer cruce del umbral de vida ~800 ms. Estas
# dos funciones dibujan todo una vez detrás del overlay de carga.
var _combat_warm_holder: Node3D = null
var _combat_warm_holes_before := 0

func begin_combat_render_warmup() -> void:
	var scene := get_tree().current_scene if get_tree() != null else null
	if scene == null or _combat_warm_holder != null:
		return
	# The first-person M4 has its own model, materials and multisampled pass.
	# Draw it during loading without equipping a weapon or moving the camera.
	if not is_puppet and DisplayServer.get_name() != "headless":
		_get_m4_sight()
	var eye := global_position + Vector3(0.0, 1.55, 0.0)
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 0.01 else Vector3.FORWARD
	var spot := eye + fwd * 2.0
	_combat_warm_holder = Node3D.new()
	_combat_warm_holder.name = "CombatRenderWarmup"
	scene.add_child(_combat_warm_holder)
	_combat_warm_holder.global_position = spot
	# Armas que aparecen en manos de puppets sin aviso (el RPC de disparo las
	# instanciaba en pleno intercambio): un frame dibujadas basta para compilar.
	var warm_paths := [M4_MODEL, REAL_RIFLE_MODEL, _rifle_model_path_for(Shotgun.NAME), M4_MAGAZINE_MODEL, RIFLE_MAGAZINE_MODEL,
			WOODEN_BOW_MODEL, REINFORCED_BOW_MODEL, ARROW_WOOD_MODEL, ARROW_STONE_MODEL,
			ARROW_BONE_MODEL, REAL_AXE_MODEL, REAL_TORCH_MODEL, REAL_WOOD_STICK_MODEL, REAL_PLASTIC_BOTTLE_MODEL,
			REAL_BACKPACK_MODEL, GameConst.MILITARY_BACKPACK_MODEL, GameConst.MILITARY_HELMET_MODEL,
			"res://assets/characters/adapted/shotgun_hands.glb"]
	for variant in MilitaryJackets.VARIANTS.values():
		warm_paths.append(MilitaryJackets.DIRECTORY + "military_jacket_" + str(variant) + ".glb")
	# Imported models have very different units. Seat every one inside the
	# actual viewport so its pipeline really draws behind the loading overlay.
	if is_instance_valid(camera):
		_combat_warm_holder.global_transform = camera.global_transform
		_combat_warm_holder.translate_object_local(Vector3(0, 0, -3.0))
	WindowGlass.warm_fracture(_combat_warm_holder)
	for index in warm_paths.size():
		var wpath: String = warm_paths[index]
		var wm: Node3D = _load_external_node3d(wpath)
		if wm != null:
			_combat_warm_holder.add_child(wm)
			if wpath == GameConst.MILITARY_BACKPACK_MODEL or wpath.ends_with("military_jacket_olive.glb"):
				MilitaryJackets.apply_woodland_camo_recursive(wm)
			var bounds := _local_aabb_in(wm, wm, false)
			var extent := maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z))
			var model_scale := 0.42 / maxf(extent, 0.001)
			wm.scale *= model_scale
			wm.position = Vector3((index % 5 - 2) * 0.5, (2 - int(index / 5)) * 0.5, 0) - wm.basis * bounds.get_center()
	# Use isolated visual puppets for skinned hands/clothing and the procedural
	# sling: their vertex formats/pipelines differ from the imported gun alone.
	# No inventory, input, network identity, active collision or player mutations.
	var outfits := ["Camiseta,Pantalones,Zapatillas",
		"Chaqueta de campaña verde,Pantalones militares,Botas militares,Guantes militares,Casco militar"]
	for index in outfits.size():
		var avatar = get_script().new()
		avatar.name = "EquipmentWarmup" + str(index)
		avatar.is_puppet = true
		_combat_warm_holder.add_child(avatar)
		avatar.position = Vector3(-0.7 if index == 0 else 0.7, -1.15, 0.15)
		avatar.setup_as_puppet()
		avatar.remove_from_group("remote_player")
		avatar.collision_layer = 0
		avatar.collision_mask = 0
		for hitbox in avatar.find_children("*", "CollisionObject3D", true, false):
			hitbox.collision_layer = 0
			hitbox.collision_mask = 0
		avatar.puppet_set_rifle(true)
		avatar.puppet_apply_visuals(outfits[index], M4_NAME if index == 0 else Shotgun.NAME, "")
		avatar.puppet_apply(avatar.global_position, avatar.global_rotation.y, "idle")
		RifleStrapScript.prepare(avatar)
	# Fogonazo (variante de luz posicional), polvo/astillas/chispas, sangre y
	# el decal del agujero de bala en sus dos variantes (suelo y pared).
	_combat_warm_holes_before = _bullet_holes.size()
	_spawn_bullet_impact(spot, Vector3.UP, null)
	_spawn_bullet_impact(spot + fwd * 0.05, fwd, null)
	_prepare_muzzle_flash().burst(spot, fwd, null)
	var blood = _prepare_blood_effects()
	if blood != null:
		blood.burst(spot, 1.0)
	var impacts = _prepare_impact_effects()
	if impacts != null:
		impacts.burst("sparks", spot, Vector3.UP, Color(0.7, 0.7, 0.7, 1.0))
	# Un proyectil visual real contra el suelo: compila su malla/traza y la
	# instanciación de la clase en carga, no en el primer disparo (~100-280 ms
	# medidos en el primer disparo local sin este paso).
	var down_dir := (fwd * 0.35 + Vector3.DOWN).normalized()
	_launch_rifle_projectile(spot, down_dir, Vector3.ZERO, [get_rid()], false)

func finish_combat_render_warmup() -> void:
	while _bullet_holes.size() > _combat_warm_holes_before:
		var hole = _bullet_holes.pop_back()
		if is_instance_valid(hole):
			hole.free()
	if _combat_warm_holder != null:
		if is_instance_valid(_combat_warm_holder):
			_combat_warm_holder.free()
		_combat_warm_holder = null

func _spawn_blood_splatter(at_pos: Vector3 = Vector3.ZERO, strength: float = 1.0) -> void:
	var net_node := get_tree().root.get_node_or_null("NetworkManager")
	if net_node != null and net_node.get("is_dedicated_server") == true: return
	var _cpt := Time.get_ticks_usec()
	var pool := _prepare_blood_effects()
	if pool != null:
		var pos := at_pos if at_pos != Vector3.ZERO else global_position + Vector3(0,1.2,0)
		pool.burst(pos, strength)
	if CombatProf.enabled: CombatProf.mark("fx.blood", _cpt)

func puppet_set_bleeding(amount: float) -> void:
	_puppet_bleeding = clampf(amount, 0.0, 5.0) if is_finite(amount) else 0.0

func _update_bleeding_visuals(delta: float) -> void:
	var bleeding: float = _puppet_bleeding if is_puppet else (stats.bleeding if stats != null else 0.0)
	if is_dead or bleeding <= 0.0:
		_bleed_drip_timer = 0.0
		return
	_bleed_drip_timer -= delta
	if _bleed_drip_timer > 0.0:
		return
	_bleed_drip_timer = lerpf(1.6, 0.8, clampf(bleeding / 5.0, 0.0, 1.0))
	var net_node := get_tree().root.get_node_or_null("NetworkManager")
	if net_node != null and net_node.get("is_dedicated_server") == true:
		return
	var view := get_viewport().get_camera_3d()
	if view != null and view.global_position.distance_squared_to(global_position) > 40.0 * 40.0:
		return
	var height := 0.22 if is_prone or is_sleeping else (0.55 if is_crouching or is_sitting else 1.0)
	var pool := _prepare_blood_effects()
	if pool != null:
		# Start outside the clothing silhouette; drops inside the thigh were
		# completely hidden by the character during their downward flight.
		pool.burst(global_position + Vector3.UP * height + global_basis.x * 0.34,
			0.12 + bleeding * 0.035, true)

# --- Impactos en superficies no vivas ---
static var _bullet_hole_materials := {}
static var _soft_particle_texture: Texture2D = null
static var _bullet_holes: Array = []
const MAX_BULLET_HOLES := 160

func _get_soft_particle_texture() -> Texture2D:
	if _soft_particle_texture != null:
		return _soft_particle_texture
	var size := 64
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(size, size) * 0.5
	for y in range(size):
		for x in range(size):
			var d: float = (Vector2(x, y) - center).length() / (size * 0.5)
			var a := clampf(1.0 - d, 0.0, 1.0)
			a = pow(a, 1.8)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	_soft_particle_texture = ImageTexture.create_from_image(img)
	return _soft_particle_texture

func _make_fade_ramp(fade_in_end := 0.15, fade_out_start := 0.55) -> GradientTexture1D:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0., fade_in_end, fade_out_start, 1.])
	grad.colors = PackedColorArray([Color(1,1,1,0), Color.WHITE, Color(1,1,1,.85), Color(1,1,1,0)])
	var tex := GradientTexture1D.new()
	tex.gradient = grad
	return tex

func _make_soft_mesh(sz: Vector2, color: Color) -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = sz
	var m := StandardMaterial3D.new()
	m.albedo_texture = _get_soft_particle_texture()
	m.albedo_color = color
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	quad.material = m
	return quad

func _hit_marker(lethal: bool) -> void:
	var main := get_tree().current_scene
	if main != null and main.get("hud") != null and main.hud.has_method("show_hit_marker"):
		main.hud.show_hit_marker(lethal)

func _spawn_bullet_impact(hit_pos: Vector3, hit_normal: Vector3, collider) -> void:
	if collider is WindowGlass:
		return
	var scene := get_tree().current_scene
	if scene == null or (scene.get("net") != null and scene.net.is_dedicated_server):
		return
	var _cpt := Time.get_ticks_usec()
	if hit_normal.length_squared() < 0.01:
		hit_normal = Vector3.UP
	hit_normal = hit_normal.normalized()
	var surface: Node = collider as Node
	for i in 6:
		if surface == null: break
		if _is_rifle_damage_target(surface) or surface is RiverWater:
			return
		surface = surface.get_parent()
	var kind := WarDamage.surface(collider,hit_normal)
	var effects := _prepare_impact_effects()
	if effects != null:
		effects.impact(hit_pos,hit_normal,kind)
	# The aircraft uses an invisible swept volume, including the rotor.
	# A persistent decal on it would appear to float outside the mesh.
	if not (collider is Node3D and collider.has_method("apply_hull_damage")):
		_spawn_bullet_hole_decal(hit_pos, hit_normal, collider, kind)
	if CombatProf.enabled: CombatProf.mark("pc.bullet_impact", _cpt)

func _prepare_impact_effects() -> Node3D:
	# A local player can live in a different viewport from the tree's main scene.
	var scene := get_parent()
	if scene == null or not "net" in scene:
		scene = get_tree().current_scene
	if scene == null or (scene.get("net") != null and scene.net.is_dedicated_server):
		return null
	var pool := scene.get_node_or_null("CombatImpactEffects")
	if pool == null:
		pool = preload("res://scripts/CombatImpactEffects.gd").new()
		pool.name = "CombatImpactEffects"
		scene.add_child(pool)
		pool.configure(self)
	return pool

func _spawn_impact_dust(hit_pos: Vector3, hit_normal: Vector3, color: Color) -> void:
	var pool := _prepare_impact_effects()
	if pool != null: pool.burst("dust", hit_pos, hit_normal, color)

func _spawn_impact_chips(hit_pos: Vector3, hit_normal: Vector3, color: Color, sparks: bool = false) -> void:
	var pool := _prepare_impact_effects()
	if pool != null: pool.burst("sparks" if sparks else "chips", hit_pos, hit_normal, color)

static func _bullet_hole_finish(kind: int) -> StandardMaterial3D:
	if not _bullet_hole_materials.has(kind):
		var m := StandardMaterial3D.new()
		m.albedo_texture = load("res://assets/textures/blast_scars.png")
		m.normal_enabled = true
		m.normal_texture = load("res://assets/textures/blast_scars_normal.png")
		m.uv1_scale = Vector3(.5,.5,1.)
		m.uv1_offset = Vector3(kind % 2,kind >> 1,0) * .5
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.roughness = .43 if kind == WarDamage.Kind.METAL else .91
		m.render_priority = 4
		_bullet_hole_materials[kind] = m
	return _bullet_hole_materials[kind]

static var _bullet_hole_mesh_pairs: Dictionary = {}

func _get_bullet_hole_mesh_pair(is_ground: bool) -> Array:
	if _bullet_hole_mesh_pairs.has(is_ground):
		return _bullet_hole_mesh_pairs[is_ground]
	var quad := QuadMesh.new()
	var hole_size := 0.20 if is_ground else 0.16
	quad.size = Vector2(hole_size, hole_size)
	# Núcleo volumétrico achatado: garantiza que en troncos curvos de árboles,
	# rocas y terreno con desnivel o hierba la marca nunca quede enterrada.
	var core_sphere := SphereMesh.new()
	core_sphere.radius = hole_size * .086
	core_sphere.height = hole_size * .064
	core_sphere.radial_segments = 10
	core_sphere.rings = 5
	var core_mat := StandardMaterial3D.new()
	core_mat.albedo_color = Color(0.05, 0.04, 0.035, 0.96)
	core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	core_mat.render_priority = 5
	core_sphere.material = core_mat
	var pair: Array = [quad, core_sphere]
	_bullet_hole_mesh_pairs[is_ground] = pair
	return pair

func _spawn_bullet_hole_decal(hit_pos: Vector3, hit_normal: Vector3, collider = null, kind := -1) -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	if kind < 0:
		kind = WarDamage.surface(collider,hit_normal)
	var is_ground := kind == WarDamage.Kind.GROUND
	var is_tree_or_rock := false
	var is_building := false
	var can_parent_to_collider := false
	if is_instance_valid(collider) and collider is Node3D:
		var cnode := collider as Node3D
		var cname := str(cnode.name).to_lower()
		var pname := str(cnode.get_parent().name).to_lower() if cnode.get_parent() != null else ""
		if "tree" in cname or "forestcol" in cname or "arbol" in cname or "tronco" in cname or "rock" in cname or "boulder" in cname or "tree" in pname:
			is_tree_or_rock = true
		if "house" in cname or "casa" in cname or "front" in cname or "back" in cname or "left" in cname or "right" in cname or "solid_" in cname or "city_" in pname or "house" in pname or "wall" in cname or "pared" in cname:
			is_building = true
		var cscale := cnode.global_transform.basis.get_scale()
		var uniform_scale := absf(cscale.x - cscale.y) < 0.05 and absf(cscale.y - cscale.z) < 0.05
		if uniform_scale and not ("forestcol" in cname):
			can_parent_to_collider = true
	var mi := MeshInstance3D.new()
	mi.name = "BulletHole"
	var pair := _get_bullet_hole_mesh_pair(is_ground)
	mi.mesh = pair[0]
	mi.material_override = _bullet_hole_finish(kind)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var core := MeshInstance3D.new()
	core.name = "BulletHoleCore"
	core.mesh = pair[1]
	core.rotation.x = PI * .5
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.add_child(core)
	if can_parent_to_collider:
		(collider as Node3D).add_child(mi)
	else:
		scene.add_child(mi)
	var surface_offset := .026 if is_ground else (.042 if is_tree_or_rock else (.013 if is_building else .006))
	var pos := hit_pos + hit_normal * surface_offset
	var up := Vector3.UP if absf(hit_normal.y) < 0.95 else Vector3.RIGHT
	var variation := float(hash(hit_pos) % 1009) / 1009.
	var turn := (variation - .5) * .34 if kind == WarDamage.Kind.TIMBER else variation * TAU
	var basis_ := Basis.looking_at(-hit_normal, up) * Basis(Vector3.BACK, turn)
	mi.global_transform = Transform3D(basis_, pos)
	_bullet_holes.append(mi)
	while _bullet_holes.size() > MAX_BULLET_HOLES:
		var old = _bullet_holes.pop_front()
		if is_instance_valid(old):
			old.queue_free()

func _prepare_muzzle_flash() -> Node3D:
	var flash := get_node_or_null("MuzzleFlash")
	if flash == null:
		flash = preload("res://scripts/CombatMuzzleFlash.gd").new()
		flash.name = "MuzzleFlash"
		add_child(flash)
	return flash

func _prepare_casing_effects() -> Node3D:
	var scene := get_tree().current_scene
	if scene == null:
		return null
	var effects := scene.get_node_or_null("CombatCasingEffects")
	if effects == null:
		effects = preload("res://scripts/CombatCasingEffects.gd").new()
		effects.name = "CombatCasingEffects"
		scene.add_child(effects)
	return effects

func _eject_firearm_case(origin: Vector3, direction: Vector3, is_m4: bool) -> void:
	var net_node := get_tree().root.get_node_or_null("NetworkManager")
	if net_node != null and net_node.get("is_dedicated_server") == true:
		return
	var shotgun := _held_rifle_name() == Shotgun.NAME
	var kind := "shotgun" if shotgun else ("m4" if is_m4 else "rifle")
	var effects := _prepare_casing_effects()
	if effects != null:
		var port := origin - direction.normalized() * (0.75 if shotgun else 0.55) + Vector3.UP * 0.02
		var excluded: Array[RID] = [get_rid()]
		effects.eject(kind, port, direction, velocity, excluded, 0.35 if shotgun else (0.0 if is_m4 else 0.26))

func _spawn_muzzle_flash(at_pos: Vector3, dir: Vector3) -> void:
	if get_tree().current_scene == null:
		return
	_prepare_muzzle_flash().burst(at_pos, dir, _rifle_muzzle)


func _make_action_sound_player(player_name: String, unit_size: float = 6.0, max_distance: float = 45.0) -> Node:
	var p: Node
	if is_puppet:
		var p3 := AudioStreamPlayer3D.new()
		p3.unit_size = unit_size
		p3.max_distance = max_distance
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE
		p = p3
	else:
		p = AudioStreamPlayer.new()
	p.name = player_name
	add_child(p)
	return p

func _play_shoot_sound(is_m4 := false) -> void:
	if _shoot_audio_player == null:
		# A gunshot carries far: full volume inside ~55 m, still audible at
		# the rifle's own max reach (320 m, matches the server reach check).
		_shoot_audio_player = _make_action_sound_player("ShootSound", 55.0, 320.0)
	var use_m4 := is_m4 or _held_is_m4()
	var shotgun := _held_rifle_name() == Shotgun.NAME
	var stream := _load_audio_stream(Shotgun.FIRE_SOUND if shotgun else (M4_SHOOT_SOUND if use_m4 else "res://assets/audio/disparo.wav"))
	if stream == null:
		return
	if _shoot_audio_player.stream != stream:
		_shoot_audio_player.stream = stream
	# El M4 suena una vez por bala real: las voces se solapan para que cada
	# cola de eco siga sonando bajo el tiro siguiente y la ultima se oiga entera.
	_shoot_audio_player.max_polyphony = M4_SHOT_VOICES if use_m4 else 1
	_shoot_audio_player.volume_db = 1.0 if use_m4 or shotgun else 3.0
	_shoot_audio_player.pitch_scale = randf_range(0.98, 1.02) if use_m4 or shotgun else randf_range(0.95, 1.05)
	_shoot_audio_player.play()

var _last_reload_audio_msec := -10000
var _shotgun_pump_audio: Node

func _play_shotgun_pump_sound() -> void:
	var stream := _load_audio_stream(Shotgun.PUMP_SOUND)
	if stream == null:
		return
	if not is_instance_valid(_shotgun_pump_audio):
		_shotgun_pump_audio = _make_action_sound_player("PumpSound", 3.0, 22.0)
	_shotgun_pump_audio.stream = stream
	_shotgun_pump_audio.volume_db = -4.0
	_shotgun_pump_audio.pitch_scale = randf_range(0.98, 1.02)
	_shotgun_pump_audio.play()

func _play_reload_sound() -> void:
	var now := Time.get_ticks_msec()
	var shotgun := _held_rifle_name() == Shotgun.NAME
	if is_puppet and now-_last_reload_audio_msec < (600 if shotgun else 1700) and is_instance_valid(_reload_audio_player) and _reload_audio_player.playing: return
	_last_reload_audio_msec = now
	if _reload_audio_player == null:
		# Cerrojo/cargador: se oye cerca, nada que ver con el alcance de un tiro.
		_reload_audio_player = _make_action_sound_player("ReloadSound", 8.0, 60.0)
	var stream := _load_audio_stream(Shotgun.INSERT_SOUND if shotgun else RIFLE_RELOAD_SOUND)
	if stream == null:
		return
	if _reload_audio_player.stream != stream:
		_reload_audio_player.stream = stream
	_reload_audio_player.volume_db = 0.0
	_reload_audio_player.pitch_scale = randf_range(0.95, 1.05)
	_reload_audio_player.play()
	if shotgun and is_puppet and _puppet_action_audio_kind == "reload":
		get_tree().create_timer(Shotgun.INSERT_TIME).timeout.connect(func():
			if is_instance_valid(self) and not is_dead and _last_reload_audio_msec == now \
					and _puppet_action_audio_kind == "reload" and _held_rifle_name() == Shotgun.NAME:
				_play_reload_sound())

func _play_puppet_chop_sound(mining: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var sc := get_tree().current_scene if get_tree() != null else null
	if sc != null and sc.get("player") is Node3D and is_instance_valid(sc.player):
		if global_position.distance_to((sc.player as Node3D).global_position) > 40.0:
			return
	var st := _load_audio_stream(AudioSystem.PICKAXE_STRIKES if mining else "res://cortarArbol.mp3")
	if st == null:
		return
	if not is_instance_valid(_consumption_audio):
		_consumption_audio = AudioStreamPlayer3D.new()
		_consumption_audio.name = "ConsumptionAudio"
		_consumption_audio.position = Vector3(0, 1.2, 0)
		_consumption_audio.max_distance = 35.0
		_consumption_audio.unit_size = 8.0
		add_child(_consumption_audio)
	_consumption_audio.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	_consumption_audio.volume_db = 4.0
	_consumption_audio.stream = st
	_consumption_audio.pitch_scale = 1.0 if mining else randf_range(0.94, 1.05)
	_consumption_audio.play()

func play_rifle_shot_remote(_origin: Vector3, _dir: Vector3, wind: Vector3 = Vector3.ZERO) -> void:
	var _cpt := Time.get_ticks_usec()
	if is_puppet:
		# El RPC fiable player_shot_rifle puede llegar antes de que el snapshot
		# unreliable_ordered actualice _puppet_held en un bot que acaba de
		# desenfundar: asegurar el arma para que el sonido 3D nunca se pierda.
		if not _is_rifle_item_name(_puppet_held):
			_puppet_held = M4_NAME
			var _hpt := Time.get_ticks_usec()
			_update_puppet_held_item(_puppet_held)
			if CombatProf.enabled: CombatProf.mark("pc.puppet_held_rebuild", _hpt)
	else:
		if not _has_rifle_equipped():
			return
	var remote_fire_anim := _rifle_fire_animation
	if is_prone and not _rifle_prone_fire_animation.is_empty():
		remote_fire_anim = _rifle_prone_fire_animation
	elif is_sitting and not _rifle_sit_fire_animation.is_empty():
		remote_fire_anim = _rifle_sit_fire_animation
	if not remote_fire_anim.is_empty() and third_person_animation_player != null:
		var fire_anim := third_person_animation_player.get_animation(remote_fire_anim)
		if fire_anim != null:
			fire_anim.loop_mode = Animation.LOOP_NONE
		third_person_action_animation = remote_fire_anim
		third_person_action_timer = 1.0
		_is_firing = true
		if _puppet_motion.length_squared() < 0.000001:
			third_person_animation_player.play(remote_fire_anim, 0.05)
	var remote_m4 := is_puppet and _puppet_held == M4_NAME
	var _cpt2 := Time.get_ticks_usec()
	if not _is_aiming and not is_sitting and not is_prone:
		_update_rifle_visuals(0.0)
		_on_skeleton_updated()
	if CombatProf.enabled: CombatProf.mark("pc.remote_anim", _cpt2); _cpt2 = Time.get_ticks_usec()
	_play_shoot_sound(remote_m4)
	if CombatProf.enabled: CombatProf.mark("fx.shoot_sound", _cpt2); _cpt2 = Time.get_ticks_usec()
	# Show muzzle flash at the reported muzzle (no tracer streak) and impact on static surfaces.
	_spawn_muzzle_flash(_origin, _dir)
	if CombatProf.enabled: CombatProf.mark("fx.muzzle", _cpt2); _cpt2 = Time.get_ticks_usec()
	var excluded: Array[RID] = [get_rid()]
	_collect_child_collision_rids(self, excluded)
	if CombatProf.enabled: CombatProf.mark("pc.remote_collect_rids", _cpt2)
	_launch_rifle_projectile(_origin, _dir, wind, excluded, false, remote_m4)
	if CombatProf.enabled: CombatProf.mark("pc.play_shot_remote", _cpt)
	# Each RPC describes one actual round; never synthesize extra burst shots.

func _launch_rifle_projectile(origin: Vector3, direction: Vector3, wind: Vector3, excluded: Array[RID], deal_damage: bool, is_m4 := false) -> void:
	if direction.length_squared()<.001 or get_tree().current_scene==null: return
	_eject_firearm_case(origin, direction, is_m4)
	var _cpt := Time.get_ticks_usec()
	var shotgun := _held_rifle_name() == Shotgun.NAME
	if shotgun:
		Shotgun.cycle(self)
	var weapon := Shotgun.NAME if shotgun else (M4_NAME if is_m4 else RIFLE_NAME)
	var on_hit := _apply_rifle_damage.bind(is_m4, shotgun) if deal_damage else _remote_surface_impact
	launch_firearm_projectiles(get_tree().current_scene, origin, direction, wind, excluded, weapon, on_hit, null, deal_damage)
	if CombatProf.enabled: CombatProf.mark("pc.launch_projectile", _cpt)

func _remote_surface_impact(collider, point: Vector3, _distance: float, normal: Vector3) -> void:
	if not is_instance_valid(collider) or collider is VehicleShots.Rider: return
	var target: Node = collider as Node
	while target != null:
		if _is_rifle_damage_target(target): return
		target = target.get_parent()
	_spawn_bullet_impact(point, normal, collider)

## Server checks of hulls and windows use exactly the local simulation,
## with its own impact handler and no audio, animation, or hit reports.
static func launch_firearm_projectiles(scene: Node, origin: Vector3, direction: Vector3, wind: Vector3,
		excluded: Array[RID], weapon: String, on_hit: Callable, source: Node3D = null, live := true) -> void:
	var shotgun := weapon == Shotgun.NAME
	var directions: Array[Vector3] = [direction.normalized()]
	if shotgun:
		directions = Shotgun.pellet_directions(direction)
	var speed := Shotgun.SPEED if shotgun else (M4_MUZZLE_SPEED if weapon == M4_NAME else RIFLE_MUZZLE_SPEED)
	for ray in directions:
		var projectile := preload("res://scripts/RifleProjectile.gd").new()
		projectile.firearm = true
		projectile.structure_weapon = weapon if live else ""
		projectile.break_glass = live
		projectile.velocity = ray * speed
		projectile.wind_velocity = wind
		projectile.max_distance = Shotgun.RANGE if shotgun else RIFLE_RANGE
		projectile.excluded = excluded.duplicate()
		projectile.shooter = source
		projectile.impact.connect(on_hit)
		scene.add_child(projectile)
		projectile.global_position = origin

func _has_bow_equipped() -> bool:
	var held = get_held_item()
	return held != null and (str(held.item_type) == "weapon_bow" or str(held.item_name) in ["Arco de madera", "Arco reforzado"])

func _has_throwable_weapon_equipped() -> bool:
	var held = get_held_item()
	return held != null and (str(held.item_type) in ["tool_spear", "weapon_bola"] or str(held.item_name) in ["Palo afilado", "Lanza", "Lanza de hueso", "Boleadoras"])

func _count_inventory_arrows() -> int:
	if inventory == null:
		return 0
	var total := 0
	for it in inventory.items:
		if it != null and (str(it.item_type) == "ammo_arrow" or str(it.item_name) in ["Flecha de madera", "Flecha de piedra", "Flecha de hueso", "Flecha improvisada"]):
			total += int(it.quantity)
	return total

func _peek_best_arrow_name() -> String:
	if inventory == null:
		return ""
	for pref in ["Flecha de hueso", "Flecha de piedra", "Flecha de madera", "Flecha improvisada"]:
		if inventory.has_item_name(pref, 1):
			return pref
	for it in inventory.items:
		if it != null and str(it.item_type) == "ammo_arrow" and int(it.quantity) > 0:
			return str(it.item_name)
	return ""

func _consume_best_arrow() -> String:
	if inventory == null:
		return ""
	for pref in ["Flecha de hueso", "Flecha de piedra", "Flecha de madera", "Flecha improvisada"]:
		if inventory.has_item_name(pref, 1):
			inventory.consume_item_name(pref, 1)
			inventory.changed.emit()
			return pref
	for i in range(inventory.items.size()):
		var it = inventory.items[i]
		if it != null and str(it.item_type) == "ammo_arrow" and int(it.quantity) > 0:
			var aname := str(it.item_name)
			inventory.remove_index(i, 1)
			inventory.changed.emit()
			return aname
	return ""

func _shoot_bow() -> void:
	var held = get_held_item()
	if is_dead or camera == null or held == null or not _has_bow_equipped():
		return
	if held.has_method("is_broken") and held.is_broken():
		notice.emit(GameLang.t("Tu %s está roto.", "Your %s is broken.") % str(held.item_name))
		return
	if _shoot_cooldown > 0.0 or _bow_release_item != null:
		return
	if stats.energy < 3.5:
		notice.emit(GameLang.t("Estás demasiado cansado para tensar el arco.", "You are too tired to draw the bow."))
		return
	if _count_inventory_arrows() <= 0:
		notice.emit(GameLang.t("No tienes flechas en el inventario.", "No arrows in your inventory."))
		return
	_bow_release_item = held
	_bow_release_revision = _held_selection_revision
	_bow_release_timer = BOW_RELEASE_DELAY
	_shoot_cooldown = BOW_SHOT_DURATION
	play_action_animation("bow_shoot", BOW_SHOT_DURATION)

func _tick_primitive_releases(delta: float) -> void:
	if _bow_release_item != null:
		if is_dead or get_held_item() != _bow_release_item or _held_selection_revision != _bow_release_revision:
			_bow_release_item = null
			_bow_release_timer = 0.0
		else:
			_bow_release_timer -= delta
			if _bow_release_timer <= 0.0:
				_finish_bow_shot()
	if _throw_release_item != null:
		if is_dead or get_held_item() != _throw_release_item or _held_selection_revision != _throw_release_revision:
			_throw_release_item = null
			_throw_release_timer = 0.0
		else:
			_throw_release_timer -= delta
			if _throw_release_timer <= 0.0:
				_finish_aimed_throw()

func _finish_bow_shot() -> void:
	var held = _bow_release_item
	_bow_release_timer = 0.0
	if held == null or is_dead or camera == null or get_held_item() != held or _held_selection_revision != _bow_release_revision or stats.energy < 3.5:
		_bow_release_item = null
		return
	if held.has_method("is_broken") and held.is_broken():
		_bow_release_item = null
		return
	var arrow_name := _peek_best_arrow_name()
	if arrow_name.is_empty():
		_bow_release_item = null
		notice.emit(GameLang.t("No tienes flechas en el inventario.", "No arrows in your inventory."))
		return
	var aim_point := camera.get_viewport().get_visible_rect().size * 0.5 + (Vector2.ZERO if _is_aiming else _aim_screen_offset)
	var cam_ray_origin := camera.project_ray_origin(aim_point)
	var cam_ray_dir := camera.project_ray_normal(aim_point).normalized()
	var exclude_arr: Array[RID] = [self.get_rid()]
	_collect_child_collision_rids(self, exclude_arr)
	var space_state := get_world_3d().direct_space_state
	var converge_dist := 35.0
	var zero_target := cam_ray_origin + cam_ray_dir * converge_dist
	# Read bow release origin BEFORE consuming the arrow from inventory:
	# _consume_best_arrow() emits inventory.changed -> _sync_held_item(), which
	# rebuilds third_person_hand_item_root and would clobber the live bow pose.
	var shot_origin := _bow_release_origin(exclude_arr, cam_ray_dir)
	if space_state != null:
		# Start the sight ray past the bow so obstacles between the third-person
		# over-shoulder camera and the player's hand never deflect the arrow.
		var bow_along_ray := maxf(0.0, (shot_origin - cam_ray_origin).dot(cam_ray_dir))
		var sight_start := cam_ray_origin + cam_ray_dir * (bow_along_ray + 0.35)
		var sight_hit := _rifle_sight_hit(sight_start, cam_ray_dir, exclude_arr)
		if not sight_hit.is_empty():
			var hit_d_from_bow := sight_start.distance_to(sight_hit.position)
			# The sight ray already excludes the actor and starts beyond the hand.
			# A nearby hit is real cover/target, not something to aim through.
			converge_dist = bow_along_ray + 0.35 + hit_d_from_bow
			zero_target = sight_hit.position
			shot_origin = _bow_release_origin(exclude_arr, cam_ray_dir, zero_target)
	_bow_release_item = null
	_consume_best_arrow()
	_crosshair_bloom = minf(_crosshair_bloom + 18.0, 42.0)
	stats.energy = maxf(0.0, stats.energy - 3.5)
	stats.changed.emit()
	if held.has_method("reduce_durability"):
		held.reduce_durability(2.0)
	_schedule_melee_swing_sound(0.0)
	var is_reinf := str(held.item_name) == "Arco reforzado"
	var arrow_speed := 95.0 if is_reinf else 75.0
	var base_dmg := 125.0
	if arrow_name == "Flecha de piedra":
		base_dmg = 175.0
	elif arrow_name == "Flecha de hueso":
		base_dmg = 215.0
	elif arrow_name == "Flecha improvisada":
		# Sin punta ni emplumado: el astil desnudo sale más lento, tarda más en
		# llegar y golpea con mucha menos energía.
		base_dmg = 60.0
		arrow_speed *= 0.80
	if is_reinf:
		base_dmg *= 1.18
	var aim_dist := minf(shot_origin.distance_to(zero_target), 60.0)
	# Time of flight under exponential drag: x(t) = v0/k·(1-e^-kt), so
	# t = -ln(1 - x·k/v0)/k. Arrows arrive later than the vacuum estimate —
	# without this correction the compensated aim lands low past ~35 m.
	var arrow_drag := _primitive_projectile_drag("ammo_arrow", arrow_name)
	var flight_t := aim_dist / arrow_speed
	var drag_arg := 1.0 - aim_dist * arrow_drag / arrow_speed
	if arrow_drag > 0.001 and drag_arg > 0.05:
		flight_t = -log(drag_arg) / arrow_drag
	zero_target.y += 0.5 * 9.81 * flight_t * flight_t
	var aim_dir := (zero_target - shot_origin).normalized()
	if aim_dir.length_squared() < 0.5:
		aim_dir = cam_ray_dir
	_launch_primitive_projectile(shot_origin, aim_dir, arrow_speed, 140.0, exclude_arr, base_dmg, arrow_name, "ammo_arrow", 0.06, 3.0, false)
	_play_primitive_release_sound(true)
	var main := get_tree().current_scene
	if main != null and main.has_method("_sync_local_player_inventory"):
		main.call_deferred("_sync_local_player_inventory")

func _throw_aimed_weapon() -> void:
	var held = get_held_item()
	if is_dead or camera == null or held == null or not _has_throwable_weapon_equipped():
		return
	if _shoot_cooldown > 0.0 or _throw_release_item != null or _throw_charging:
		return
	if stats.energy < 6.0:
		notice.emit(GameLang.t("Estás demasiado cansado para lanzar.", "You are too tired to throw."))
		return
	# Capturar la dirección en el clic; la lanza sale del brazo cuando el
	# swing llega al punto de suelta, igual que al soltar la tecla G.
	var aim_point := camera.get_viewport().get_visible_rect().size * 0.5
	var cam_ray_dir := camera.project_ray_normal(aim_point).normalized()
	_throw_release_revision = _held_selection_revision
	var cam_origin := camera.project_ray_origin(aim_point)
	var excluded: Array[RID] = [get_rid()]
	_collect_child_collision_rids(self, excluded)
	var hand_approx := global_position + Vector3(0.0, 0.35 if is_prone else (1.0 if is_crouching else 1.42), 0.0)
	var hand_along := maxf(0.0, (hand_approx - cam_origin).dot(cam_ray_dir))
	var sight_start := cam_origin + cam_ray_dir * (hand_along + 0.35)
	var target_hit := _rifle_sight_hit(sight_start, cam_ray_dir, excluded)
	_throw_release_target = target_hit.position if not target_hit.is_empty() else cam_origin + cam_ray_dir * 35.0
	_throw_release_item = held
	_throw_release_timer = THROW_RELEASE_DELAY
	_throw_aim_hold = false
	_throw_aim_frozen = false
	_cancel_aim()
	_shoot_cooldown = 0.8
	# Reanudar el wind-up congelado en vez de reiniciar el clip desde cero.
	if third_person_animation_player != null:
		if third_person_animation_player.current_animation != _throw_animation_name():
			_start_throw_animation()
		third_person_animation_player.seek(THROW_ANIM_FREEZE_TIME, true)
		third_person_animation_player.speed_scale = 1.0
		third_person_action_animation = _throw_animation_name()
		third_person_action_timer = 0.85
	else:
		play_action_animation("attack", 0.65)
	_schedule_melee_swing_sound(THROW_RELEASE_DELAY)

func _finish_aimed_throw() -> void:
	var held = _throw_release_item
	_throw_release_item = null
	_throw_release_timer = 0.0
	if held == null or camera == null or is_dead or get_held_item() != held or _held_selection_revision != _throw_release_revision:
		return
	if stats.energy < 6.0 or (held.has_method("is_broken") and held.is_broken()):
		return
	var throw_wear := 20.0 if str(held.item_name) == "Palo afilado" else 2.0
	set_meta("last_dropped_durability", maxf(0.0, float(held.durability) - throw_wear))
	set_meta("last_dropped_max_durability", float(held.max_durability))
	var item_name := str(held.item_name)
	var item_type := str(held.item_type)
	var item_weight := float(held.weight)
	var item_use := float(held.use_value)
	var idx: int = inventory.items.find(held) if inventory != null else -1
	if idx < 0 and not _held_item_external:
		return
	var exclude_arr: Array[RID] = [self.get_rid()]
	_collect_child_collision_rids(self, exclude_arr)
	# Read the animated grip BEFORE clearing/rebuilding the held visual.
	var release_origin := _spear_release_origin(exclude_arr)
	stats.energy = maxf(0.0, stats.energy - 6.0)
	stats.changed.emit()
	_held_item_reference = null
	_held_item_external = false
	held_index = -1
	_held_selection_revision += 1
	if idx >= 0:
		inventory.remove_index(idx, 1)
	_sync_held_item()
	var is_bola := item_type == "weapon_bola" or item_name == "Boleadoras"
	var proj_speed := GameConst.BOLA_THROW_SPEED if is_bola else GameConst.SPEAR_THROW_SPEED
	var base_dmg := 35.0 if is_bola else (110.0 if item_name == "Palo afilado" else (165.0 if item_name == "Lanza" else 210.0))
	var aim_target := _throw_release_target
	var aim_dist := minf(release_origin.distance_to(aim_target), 32.0)
	var proj_drag := _primitive_projectile_drag(item_type, item_name)
	var flight_t := aim_dist / proj_speed
	var drag_arg := 1.0 - aim_dist * proj_drag / proj_speed
	if proj_drag > 0.001 and drag_arg > 0.08:
		flight_t = -log(drag_arg) / proj_drag
	aim_target.y += 0.5 * 9.81 * flight_t * flight_t
	var throw_dir := (aim_target - release_origin).normalized()
	if throw_dir.length_squared() < 0.001:
		throw_dir = -camera.global_basis.z
	_launch_primitive_projectile(release_origin, throw_dir, proj_speed, GameConst.THROW_MAX_DISTANCE, exclude_arr, base_dmg, item_name, item_type, item_weight, item_use, is_bola)
	_play_primitive_release_sound(false)
	notice.emit(GameLang.t("Lanzas %s.", "You throw %s.") % item_name)
	var main := get_tree().current_scene
	if main != null and main.has_method("_sync_local_player_inventory"):
		main.call_deferred("_sync_local_player_inventory")

func _bow_release_origin(excluded: Array[RID], cam_ray_dir: Vector3, target_pt: Vector3 = Vector3.INF) -> Vector3:
	var body := global_position + Vector3(0, 0.35 if is_prone else (1.0 if is_crouching else 1.42), 0)
	var fwd_flat := Vector3(cam_ray_dir.x, 0.0, cam_ray_dir.z)
	if fwd_flat.length_squared() < 0.001:
		fwd_flat = -global_basis.z
	fwd_flat = fwd_flat.normalized()
	var fallback := body + cam_ray_dir * 0.55
	var grip := fallback
	if is_instance_valid(third_person_hand_item_root) and is_instance_valid(_hand_skeleton):
		if DisplayServer.get_name() == "headless" or not (is_instance_valid(_grip_modifier) and _grip_modifier.active):
			_hand_skeleton.force_update_all_bone_transforms()
			_update_hand_socket()
		var bow_fwd := -third_person_hand_item_root.global_basis.z.normalized()
		if bow_fwd.length_squared() < 0.001:
			bow_fwd = cam_ray_dir
		grip = third_person_hand_item_root.global_position + bow_fwd * 0.08
		body = Vector3(global_position.x, grip.y, global_position.z)
		# Never allow a non-drawn or stale socket behind the torso to spawn the arrow from the back
		if (grip - body).dot(fwd_flat) < 0.20:
			grip = body + cam_ray_dir * 0.55
	if target_pt.is_finite():
		var body_to_target := body.distance_to(target_pt)
		var body_to_grip := body.distance_to(grip)
		if body_to_target < body_to_grip + 0.35:
			grip = body.lerp(grip, clampf((body_to_target - 0.25) / maxf(body_to_grip, 0.01), 0.25, 1.0))
	if grip.distance_squared_to(body) > 0.0001 and get_world_3d() != null:
		var query := PhysicsRayQueryParameters3D.create(body, grip, 5, excluded)
		query.hit_from_inside = true
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		var world := get_tree().current_scene
		if world != null and world.has_method("raycast_distant_props"):
			var end_pt: Vector3 = hit.position if not hit.is_empty() else grip
			var distant: Dictionary = world.raycast_distant_props(body, end_pt)
			if not distant.is_empty():
				hit = distant
		if not hit.is_empty():
			var dir_bg := (grip - body).normalized()
			var safe_dist := maxf(0.22, body.distance_to(hit.position) - 0.12)
			return body + dir_bg * safe_dist
	return grip

func _spear_release_origin(excluded: Array[RID]) -> Vector3:
	var body := global_position + Vector3(0, 0.35 if is_prone else (1.0 if is_crouching else 1.42), 0)
	var grip := body
	if is_instance_valid(third_person_hand_item_root) and is_instance_valid(_hand_skeleton):
		_hand_skeleton.force_update_all_bone_transforms()
		_update_hand_socket()
		grip = third_person_hand_item_root.global_position
	# An animated hand beyond a wall must not spawn a projectile through it.
	if grip.distance_squared_to(body) > 0.0001:
		var query := PhysicsRayQueryParameters3D.create(body, grip, 5, excluded)
		query.hit_from_inside = true
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		var world := get_tree().current_scene
		if world != null and world.has_method("raycast_distant_props"):
			var endpoint: Vector3 = hit.position if not hit.is_empty() else grip
			var distant: Dictionary = world.raycast_distant_props(body, endpoint)
			if not distant.is_empty():
				hit = distant
		if not hit.is_empty():
			return hit.position - (grip - body).normalized() * 0.12
	return grip

# Exponential drag per thrown/shot projectile: light fletched arrows shed
# speed fast, heavy spears keep it, bolas tumble and stall quickest.
func _primitive_projectile_drag(item_type: String, item_name: String) -> float:
	match item_name:
		"Flecha improvisada":
			return 0.52
		"Flecha de madera":
			return 0.34
		"Flecha de piedra":
			return 0.28
		"Flecha de hueso":
			return 0.26
		"Lanza", "Lanza de hueso":
			return 0.20
		"Palo afilado":
			return 0.26
		"Boleadoras":
			return 0.40
	return 0.30 if item_type == "ammo_arrow" else 0.24

static func spear_actor_damage(headshot: bool, speed_ratio: float) -> float:
	# Impact energy falls with v². A distant, spent shaft cannot retain
	# the point-blank headshot damage merely because it touched a head.
	return (120.0 if headshot else 55.0) * pow(clampf(speed_ratio, 0.0, 1.0), 2.0)

func _build_arrow_or_spear_visual(item_name: String, item_type: String, for_flight: bool = false) -> Node3D:
	var wrapper := Node3D.new()
	wrapper.name = "ProjectileVisual"
	var vis: Node3D = null
	if item_type == "ammo_arrow":
		var apath := ""
		if item_name == "Flecha de madera":
			apath = ARROW_WOOD_MODEL
		elif item_name == "Flecha de piedra":
			apath = ARROW_STONE_MODEL
		elif item_name == "Flecha de hueso":
			apath = ARROW_BONE_MODEL
		if not apath.is_empty():
			vis = _load_external_node3d(apath)
			if vis != null:
				# GLB shafts are modeled head-at-+Z; projectile forward is -Z, so
				# flip the visual or the arrow flies fletching-first.
				vis.rotation_degrees.y = 180.0
	if MaterialFactory.CRAFTED_PARTS.has(item_name):
		vis = MaterialFactory.build_crafted_item(item_name)
		vis.rotation_degrees.x = -90.0 if (item_type != "ammo_arrow" and item_name != "Boleadoras") else 0.0
	if vis == null:
		return wrapper
	wrapper.add_child(vis)
	if for_flight and item_name == "Boleadoras":
		vis.scale = Vector3.ONE * 1.85
	elif for_flight and item_type == "ammo_arrow":
		vis.scale = Vector3(1.35, 1.35, 0.95)
		# Place the fletching at the projectile origin (the bow riser) and extend
		# the shaft/head forward along -Z so no part of the arrow or streak ever
		# protrudes backward behind the archer's hand or body on release.
		vis.position = Vector3(0.0, 0.0, -0.34)
		var wake := MeshInstance3D.new()
		wake.name = "ArrowFlightStreak"
		var wcyl := CylinderMesh.new()
		wcyl.top_radius = 0.003
		wcyl.bottom_radius = 0.010
		wcyl.height = 0.48
		wcyl.radial_segments = 8
		wake.mesh = wcyl
		wake.rotation_degrees.x = 90.0
		wake.position = Vector3(0.0, 0.0, -0.24)
		var wmat := StandardMaterial3D.new()
		wmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		wmat.cull_mode = BaseMaterial3D.CULL_DISABLED
		wmat.albedo_color = Color(0.96, 0.94, 0.84, 0.34)
		wake.material_override = wmat
		wrapper.add_child(wake)
	return wrapper

func _launch_primitive_projectile(origin: Vector3, direction: Vector3, speed: float, max_dist: float, excluded: Array[RID], base_damage: float, item_name: String, item_type: String, item_weight: float, item_use: float, is_bola: bool, visual_only: bool = false, remote_wind: Vector3 = Vector3.ZERO) -> void:
	if direction.length_squared() < 0.001 or get_tree().current_scene == null:
		return
	var projectile := preload("res://scripts/RifleProjectile.gd").new()
	projectile.shooter = self
	projectile.velocity = direction.normalized() * speed
	projectile.wind_velocity = remote_wind if visual_only else _wind_dir * _wind_strength * 0.35
	projectile.max_distance = max_dist
	projectile.excluded = excluded.duplicate()
	projectile.drag_coeff = _primitive_projectile_drag(item_type, item_name)
	projectile.launch_speed = speed
	projectile.align_flight = item_type == "ammo_arrow" or item_type == "tool_spear" or item_name in ["Lanza", "Lanza de hueso", "Palo afilado"]
	projectile.spin_speed = 22.0 if is_bola else 0.0
	var vis := _build_arrow_or_spear_visual(item_name, item_type, true)
	projectile.add_child(vis)
	get_tree().current_scene.add_child(projectile)
	projectile.global_position = origin
	projectile.look_at(origin + direction.normalized(), Vector3.UP if absf(direction.normalized().y) < 0.97 else Vector3.FORWARD)
	if visual_only:
		return
	_alert_wildlife_along_shot(origin, direction.normalized(), minf(max_dist, 55.0), 22.0, 15.0)
	var network := get_node_or_null("/root/NetworkManager")
	if network != null and network.is_connected:
		if network.is_host:
			network.primitive_shot(network.get_my_id(), origin, direction, item_name, speed, projectile.wind_velocity)
		else:
			network.primitive_shot.rpc_id(1, network.get_my_id(), origin, direction, item_name, speed, projectile.wind_velocity)
	var recovered_state: Dictionary = {}
	if item_type != "ammo_arrow":
		for key in ["last_dropped_durability", "last_dropped_max_durability"]:
			if has_meta(key):
				recovered_state[key] = get_meta(key)
				remove_meta(key)
	projectile.expired.connect(func(pos: Vector3):
		_recover_primitive_item(pos, Vector3.UP, item_name, item_type, item_weight, item_use, recovered_state))
	projectile.impact.connect(func(collider, hit_pos: Vector3, hit_dist: float, hit_normal: Vector3):
		# Wounding power scales with the speed the shaft still carries: heavy
		# drag makes long shots land softer instead of using a fixed falloff.
		var energy := clampf(projectile.velocity.length() / maxf(speed, 1.0), 0.45, 1.0)
		var flight_dir := projectile.velocity.normalized()
		if flight_dir.length_squared() < 0.001:
			flight_dir = direction.normalized()
		_on_primitive_projectile_impact(collider, hit_pos, hit_dist, hit_normal, base_damage, item_name, item_type, item_weight, item_use, is_bola, energy, recovered_state, flight_dir)
	)

func _on_primitive_projectile_impact(collider, hit_pos: Vector3, hit_dist: float, hit_normal: Vector3, base_damage: float, item_name: String, item_type: String, item_weight: float, item_use: float, is_bola: bool, energy_mult: float = 1.0, recovered_state: Dictionary = {}, flight_dir: Vector3 = Vector3.ZERO) -> void:
	var is_headshot := false
	var target_node: Node = null
	if collider is Node3D:
		var node: Node3D = collider as Node3D
		if node.name == "HeadHitbox":
			is_headshot = true
		var walked: Node = node
		while walked != null:
			if walked == self:
				break
			if walked.has_method("take_damage") and _is_rifle_damage_target(walked):
				target_node = walked
				break
			walked = walked.get_parent()
		if target_node == null and (node.is_in_group("net_player_proxy") or node.is_in_group("ai_survivor_bot")):
			target_node = node
	if target_node != null and not is_headshot and (target_node.is_in_group("net_player_proxy") or target_node.is_in_group("ai_survivor_bot")):
		var cap_top := 0.55 if bool(target_node.get_meta("prone", false)) or bool(target_node.get_meta("sleeping", false)) else (1.25 if bool(target_node.get_meta("crouching", false)) or bool(target_node.get_meta("sitting", false)) else 1.72)
		if hit_pos.y - (target_node as Node3D).global_position.y >= cap_top - 0.30:
			is_headshot = true
	if target_node != null:
		var dmg := base_damage * (2.2 if is_headshot else 1.0) * energy_mult
		if is_bola and target_node is Node3D:
			target_node.set_meta("bola_slow_until", Time.get_unix_time_from_system() + 6.0)
			if "is_crouching" in target_node and not bool(target_node.get("is_prone")) and not bool(target_node.get("is_sitting")):
				target_node.set("is_crouching", true)
			_attach_bola_snare_visual(target_node as Node3D, 6.0)
			notice.emit(GameLang.t("¡Boleadoras! Has trabado a la presa (6s).", "Bolas! You snared the prey (6s)."))
		if target_node.is_in_group("remote_player") or target_node.is_in_group("net_player_proxy") or target_node.is_in_group("ai_survivor_bot"):
			var is_arrow := item_name.begins_with("Flecha")
			var pvp_dmg := (18.0 if is_bola else (120.0 if is_headshot else 55.0))
			if not is_bola and not is_arrow:
				pvp_dmg = spear_actor_damage(is_headshot, energy_mult)
			var wtag := "bola" if is_bola else (("arco_head" if is_headshot else "arco") if is_arrow else "lanza")
			_apply_rifle_target_damage(target_node, pvp_dmg, wtag)
			if not is_bola:
				notice.emit(GameLang.t("¡Impacto en la cabeza!", "Head hit!") if is_headshot else GameLang.t("¡Impacto al jugador!", "Player hit!"))
		elif is_bola and target_node is WildlifeController and target_node.is_puppet:
			var network := get_node_or_null("/root/NetworkManager")
			if network != null and network.is_connected:
				network.damage_animal.rpc_id(1, target_node.name, dmg, false, true)
		else:
			_apply_rifle_target_damage(target_node, dmg)
		_spawn_blood_splatter(hit_pos, 1.4 if is_headshot else 1.0)
		_hit_marker(bool(target_node.get("_is_dead")) or bool(target_node.get("is_dead")))
	else:
		_spawn_bullet_impact(hit_pos, hit_normal, collider)
	if not is_bola:
		_play_arrow_stick_sound(hit_pos, hit_dist, target_node != null)
	_alert_wildlife_near_point(hit_pos, 36.0)
	_recover_primitive_item(hit_pos, hit_normal, item_name, item_type, item_weight, item_use, recovered_state, flight_dir, target_node, collider)

func _attach_bola_snare_visual(target: Node3D, duration: float = 6.0) -> void:
	if target == null or not is_instance_valid(target):
		return
	var prev := target.get_node_or_null("BolaSnareWrap")
	if prev != null:
		prev.queue_free()
	var wrap := Node3D.new()
	wrap.name = "BolaSnareWrap"
	var mesh_root := MaterialFactory.build_crafted_item("Boleadoras")
	mesh_root.scale = Vector3(1.12, 0.95, 1.12)
	wrap.add_child(mesh_root)
	var ring_mi := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.16
	torus.outer_radius = 0.175
	ring_mi.mesh = torus
	var cord_mat := StandardMaterial3D.new()
	cord_mat.albedo_color = Color(0.54, 0.43, 0.27)
	cord_mat.roughness = 0.92
	ring_mi.material_override = cord_mat
	wrap.add_child(ring_mi)
	wrap.position = Vector3(0.0, 0.26, 0.0)
	target.add_child(wrap)
	if is_inside_tree():
		get_tree().create_timer(duration).timeout.connect(func():
			if is_instance_valid(wrap):
				wrap.queue_free()
		)

func _alert_wildlife_near_point(pos: Vector3, radius: float) -> void:
	if not is_inside_tree():
		return
	for w in get_tree().get_nodes_in_group("wildlife"):
		if w == null or not is_instance_valid(w) or not (w is Node3D) or not w.has_method("flee_from_gunshot"):
			continue
		if (w as Node3D).global_position.distance_to(pos) > radius:
			continue
		w.flee_from_gunshot(pos, radius)

func _alert_wildlife_along_shot(origin: Vector3, dir: Vector3, max_len: float, origin_radius: float, corridor_radius: float) -> void:
	if not is_inside_tree() or dir.length_squared() < 0.001:
		return
	var ndir := dir.normalized()
	for w in get_tree().get_nodes_in_group("wildlife"):
		if w == null or not is_instance_valid(w) or not (w is Node3D) or not w.has_method("flee_from_gunshot"):
			continue
		var wpos := (w as Node3D).global_position
		if wpos.distance_to(origin) <= origin_radius:
			w.flee_from_gunshot(origin, origin_radius + 2.0)
			continue
		var rel := wpos - origin
		var along := rel.dot(ndir)
		if along > 0.0 and along <= max_len:
			var closest := origin + ndir * along
			if wpos.distance_to(closest) <= corridor_radius:
				w.flee_from_gunshot(closest, corridor_radius + 4.0)

func _play_arrow_stick_sound(hit_pos: Vector3, hit_dist: float, hit_flesh: bool) -> void:
	if _impact_audio_player == null:
		_impact_audio_player = _make_action_sound_player("PunchImpactSound")
	var stream_path := "res://assets/audio/punch_impact.wav" if hit_flesh else "res://assets/external/audio/footstep_wood_01.wav"
	var stream := _load_wav_stream(stream_path)
	if stream == null:
		stream = _load_wav_stream("res://assets/audio/punch_impact.wav")
	if stream != null:
		_impact_audio_player.stream = stream
		_impact_audio_player.volume_db = clampf(5.5 - hit_dist * 0.14, -10.0, 5.5)
		_impact_audio_player.pitch_scale = randf_range(1.18, 1.38) if not hit_flesh else randf_range(0.92, 1.08)
		_impact_audio_player.play()
	var scene := get_tree().current_scene
	if scene != null and stream != null:
		var p3d := AudioStreamPlayer3D.new()
		p3d.stream = stream
		p3d.unit_size = 14.0
		p3d.max_distance = 55.0
		p3d.volume_db = 4.0
		p3d.pitch_scale = randf_range(1.22, 1.42)
		scene.add_child(p3d)
		p3d.global_position = hit_pos
		p3d.finished.connect(p3d.queue_free)
		p3d.play()

func _recover_primitive_item(hit_pos: Vector3, hit_normal: Vector3, item_name: String, item_type: String, item_weight: float, item_use: float, recovered_state: Dictionary = {}, flight_dir: Vector3 = Vector3.ZERO, target_node: Node = null, collider = null) -> void:
	var drop_pos := hit_pos + hit_normal * 0.08
	var scene := get_tree().current_scene
	if scene != null and scene.has_method("_get_exact_ground_y") \
			and not (scene.has_method("_pos_on_rowboat_deck") and scene._pos_on_rowboat_deck(drop_pos)):
		drop_pos.y = float(scene.call("_get_exact_ground_y", drop_pos.x, drop_pos.z, hit_pos.y + 2.0)) + 0.06
	# Drop handlers consume these synchronously; each projectile owns its state.
	for key in ["last_dropped_durability", "last_dropped_max_durability"]:
		if recovered_state.has(key):
			set_meta(key, recovered_state[key])
		elif has_meta(key):
			remove_meta(key)
	item_dropped.emit(item_name, item_type, item_weight, 1, item_use, drop_pos, Color(0, 0, 0, 0), false, 0.0)
	if flight_dir.length_squared() > 0.001 and (item_type == "ammo_arrow" or item_type == "tool_spear" or item_name in ["Lanza", "Lanza de hueso", "Palo afilado"]):
		_embed_stuck_projectile_visual(hit_pos, flight_dir.normalized(), item_name, item_type, target_node, collider)

func _embed_stuck_projectile_visual(hit_pos: Vector3, fdir: Vector3, item_name: String, item_type: String, target_node: Node = null, collider = null) -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var pickup_node: Node3D = null
	var dropped_list = scene.get("_dropped_items")
	if dropped_list is Array and not (dropped_list as Array).is_empty():
		var last_entry = (dropped_list as Array).back()
		if last_entry is Dictionary and str(last_entry.get("name", "")) == item_name:
			var pid := "Pickup_" + str(last_entry.get("id", ""))
			pickup_node = scene.get_node_or_null(NodePath(pid)) as Node3D
	if pickup_node == null:
		pickup_node = Node3D.new()
		pickup_node.name = "StuckProjectile_%d" % [Time.get_ticks_usec() % 1000000]
		pickup_node.add_to_group("world_action_visual")
		scene.add_child(pickup_node)
	else:
		for ch in pickup_node.get_children():
			pickup_node.remove_child(ch)
			ch.queue_free()
	var shaft_vis := _build_arrow_or_spear_visual(item_name, item_type, false)
	if item_type == "ammo_arrow":
		shaft_vis.scale = Vector3(2.15, 2.15, 1.35)
		# Tip is at -0.425 * 1.35 = -0.57m; shifting +0.43m buries 14 cm of
		# arrowhead inside the hit surface and leaves ~78 cm of shaft + feathers sticking out.
		shaft_vis.position = Vector3(0.0, 0.0, 0.43)
	else:
		shaft_vis.scale = Vector3(1.25, 1.25, 1.15)
		shaft_vis.position = Vector3(0.0, 0.0, 0.72)
	pickup_node.add_child(shaft_vis)
	var attach_parent: Node3D = null
	if target_node is Node3D and is_instance_valid(target_node):
		attach_parent = target_node as Node3D
	elif collider is Node3D and is_instance_valid(collider):
		var col_node := collider as Node3D
		if col_node is Door or col_node.is_in_group("doors"):
			attach_parent = col_node
		elif not (col_node is StaticBody3D) and col_node != scene and (String(col_node.name).begins_with("ChoppableTree_") or String(col_node.name).begins_with("StuckTarget")):
			attach_parent = col_node
		elif col_node is StaticBody3D and String(col_node.name).ends_with("_Collision"):
			var vis_tree_name := String(col_node.name).trim_suffix("_Collision")
			var vis_tree := scene.get_node_or_null(NodePath(vis_tree_name)) as Node3D
			if vis_tree != null and String(vis_tree.name).begins_with("ChoppableTree_"):
				attach_parent = vis_tree
	if attach_parent != null and pickup_node.get_parent() != attach_parent:
		if pickup_node.get_parent() != null:
			pickup_node.get_parent().remove_child(pickup_node)
		attach_parent.add_child(pickup_node)
		var fallback_scene := scene
		var node_ref := pickup_node
		attach_parent.tree_exiting.connect(func():
			if is_instance_valid(node_ref) and is_instance_valid(fallback_scene) and node_ref.is_inside_tree():
				var xform := node_ref.global_transform
				node_ref.get_parent().remove_child(node_ref)
				fallback_scene.add_child(node_ref)
				node_ref.global_transform = xform
		, CONNECT_ONE_SHOT)
	var up_ref := Vector3.UP if absf(fdir.y) < 0.97 else Vector3.FORWARD
	var world_basis := Basis.looking_at(fdir, up_ref)
	pickup_node.global_transform = Transform3D(world_basis, hit_pos)

func _load_wav_stream(path: String) -> AudioStream:
	if _audio_cache.has(path):
		return _audio_cache[path]
	var stream: AudioStream = null
	if ResourceLoader.exists(path):
		stream = load(path)
	if stream == null:
		var disk_path := ProjectSettings.globalize_path(path)
		if FileAccess.file_exists(disk_path):
			stream = AudioStreamWAV.load_from_file(disk_path)
	if stream != null:
		_audio_cache[path] = stream
	return stream

static func _load_audio_stream(path: String) -> AudioStream:
	if _audio_cache.has(path):
		return _audio_cache[path]
	var stream: AudioStream = null
	if ResourceLoader.exists(path):
		stream = load(path)
	if stream == null:
		var disk_path := ProjectSettings.globalize_path(path)
		if FileAccess.file_exists(disk_path):
			if path.get_extension().to_lower() == "mp3":
				stream = AudioStreamMP3.load_from_file(disk_path)
			else:
				stream = AudioStreamWAV.load_from_file(disk_path)
	if stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = false
	if stream != null:
		_audio_cache[path] = stream
	return stream

func _play_shot_received_sound() -> void:
	var now := Time.get_ticks_msec()
	# A burst or a duplicate presentation event must not keep restarting the
	# first syllable. Damage itself is still applied separately for every hit.
	if now - _last_shot_received_audio_msec < 250: return
	_last_shot_received_audio_msec = now
	_pain_sound_timer = 1.5
	if _shot_audio_player == null:
		_shot_audio_player = _make_action_sound_player("ShotReceivedSound")
	var stream := _load_audio_stream("res://assets/audio/recibirdisparo.mp3")
	if stream == null:
		return
	_shot_audio_player.stream = stream
	_shot_audio_player.volume_db = 3.0
	_shot_audio_player.pitch_scale = randf_range(0.9, 1.1)
	_shot_audio_player.play()

func _play_fall_damage_sound() -> void:
	if _fall_audio_player == null:
		_fall_audio_player = _make_action_sound_player("FallDamageSound")
	var stream := _load_audio_stream("res://assets/audio/saltardano.mp3")
	if stream == null:
		return
	_fall_audio_player.stream = stream
	_fall_audio_player.volume_db = 3.0
	_fall_audio_player.pitch_scale = randf_range(0.9, 1.1)
	_fall_audio_player.play()

func _play_unwell_sound() -> void:
	if _unwell_audio_player == null:
		_unwell_audio_player = _make_action_sound_player("UnwellSound")
	var stream := _load_audio_stream("res://assets/audio/malo.mp3")
	if stream == null:
		return
	_unwell_audio_player.stream = stream
	_unwell_audio_player.volume_db = 3.0
	_unwell_audio_player.pitch_scale = randf_range(0.9, 1.1)
	_unwell_audio_player.play()

# Silbido del personaje (tecla X): 3D en proxies/puppets para que los demás lo
# oigan a distancia, 2D para el jugador local. Alcanza ~95 m, como el lobo.
func _play_whistle_sound() -> void:
	if _whistle_audio_player == null:
		_whistle_audio_player = _make_action_sound_player("WhistleSound", 14.0, 95.0)
	var stream := _load_audio_stream("res://assets/audio/silbido.mp3")
	if stream == null:
		return
	_whistle_audio_player.stream = stream
	_whistle_audio_player.volume_db = 2.0
	_whistle_audio_player.pitch_scale = randf_range(0.97, 1.03)
	_whistle_audio_player.play()

func _sync_condition_audio(condition: String) -> void:
	var net_node := get_tree().root.get_node_or_null("NetworkManager")
	if net_node == null or not net_node.get("is_connected"):
		return
	if net_node.get("is_host"):
		net_node._broadcast_player_condition_audio(net_node.get_my_id(), condition)
	else:
		net_node.player_condition_audio.rpc_id(1, condition)

func _schedule_melee_swing_sound(impact_delay: float) -> void:
	# The whoosh belongs to the arm's extension, not the initial recoil —
	# schedule it just ahead of the contact frame.
	var tree := get_tree()
	if tree == null:
		return
	tree.create_timer(maxf(impact_delay - MELEE_SWING_SOUND_LEAD, 0.0)).timeout.connect(_play_melee_swing_sound)

func _play_melee_swing_sound() -> void:
	if _swing_audio_player == null:
		_swing_audio_player = _make_action_sound_player("MeleeSwingSound")
	var stream := _load_wav_stream("res://assets/audio/punch_swing.wav")
	if stream == null:
		return
	_swing_audio_player.stream = stream
	_swing_audio_player.volume_db = 2.0
	_swing_audio_player.pitch_scale = randf_range(0.9, 1.15)
	_swing_audio_player.play()

# Whoosh de liberacion del arco/lanza del jugador local — mismo feedback que
# oye el resto por _net_primitive_shot (antes el arco propio era completamente
# silencioso).
func _play_primitive_release_sound(is_arrow := true) -> void:
	if _swing_audio_player == null:
		_swing_audio_player = _make_action_sound_player("MeleeSwingSound")
	var stream := _load_wav_stream("res://assets/audio/punch_swing.wav")
	if stream == null:
		return
	_swing_audio_player.stream = stream
	_swing_audio_player.volume_db = 1.0
	_swing_audio_player.pitch_scale = randf_range(1.15, 1.35) if is_arrow else randf_range(0.9, 1.05)
	_swing_audio_player.play()

func _play_punch_impact_sound() -> void:
	if _impact_audio_player == null:
		_impact_audio_player = _make_action_sound_player("PunchImpactSound")
	var stream := _load_wav_stream("res://assets/audio/punch_impact.wav")
	if stream == null:
		return
	_impact_audio_player.stream = stream
	_impact_audio_player.volume_db = 3.0
	_impact_audio_player.pitch_scale = randf_range(0.85, 1.1)
	_impact_audio_player.play()

func _play_damage_audio(cause: String) -> void:
	if cause in ["rifle", "m4"]:
		_play_shot_received_sound()
		return
	if cause in ["lanza", "arco", "arco_head", "bola"]:
		var now := Time.get_ticks_msec()
		if now - _last_primitive_hurt_audio_msec < 100:
			return
		_last_primitive_hurt_audio_msec = now
		_pain_sound_timer = 0.0
	if cause.ends_with("_bite"):
		# A confirmed bite must carry both the teeth impact and the victim's
		# voice, even during the generic fall/shot pain cooldown. Deduplicate
		# the reliable presentation event together with its damage event.
		if Time.get_ticks_msec() - _last_bite_audio_msec < 100:
			return
		_play_animal_bite_sound(cause)
		_pain_sound_timer = 0.0
	_play_pain_sound()

func _play_animal_bite_sound(cause: String = "wolf_bite") -> void:
	var now := Time.get_ticks_msec()
	if now - _last_bite_audio_msec < 100: return
	_last_bite_audio_msec = now
	if not is_instance_valid(_bite_audio_player):
		_bite_audio_player = _make_action_sound_player("AnimalBiteImpact", 7.0, 32.0)
	var sample := preload("res://scripts/WildlifeAudio.gd").stream(preload("res://scripts/WildlifeAudio.gd").BITE)
	if sample == null: return
	_bite_audio_player.stream = sample
	_bite_audio_player.volume_db = -6.0
	_bite_audio_player.pitch_scale = .85 if cause == "bear_bite" else 1.0
	_bite_audio_player.play()

func _play_pain_sound() -> void:
	if _pain_sound_timer > 0.0:
		return
	_pain_sound_timer = 1.5
	if _pain_audio_player == null:
		_pain_audio_player = _make_action_sound_player("PainSound")
	var paths := [
		"res://assets/external/audio/downloaded/pain1.wav",
		"res://assets/external/audio/downloaded/pain2.wav",
		"res://assets/external/audio/downloaded/pain3.wav"
	]
	var path: String = paths[randi() % paths.size()]
	var stream := _load_audio_stream(path)
	if stream == null:
		return
	_pain_audio_player.stream = stream
	_pain_audio_player.volume_db = 3.0
	_pain_audio_player.pitch_scale = randf_range(0.85, 1.15)
	_pain_audio_player.play()

func to_dict() -> Dictionary:
	return {
		"position": [global_position.x, global_position.y, global_position.z],
		"rotation_y": rotation.y,
		"stats": stats.to_dict(),
		"inventory": inventory.to_array(),
		"inventory_max_slots": inventory.max_slots,
		"inventory_max_weight": inventory.max_weight,
		"equipped_clothing": equipped_clothing,
		"equipped_backpack": equipped_backpack,
		"flashlight_charge": flashlight_charge,
		"wetness": wetness
	}

func from_dict(data: Dictionary) -> void:
	var pos = data.get("position", [])
	if pos is Array and pos.size() == 3:
		global_position = Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
	rotation.y = float(data.get("rotation_y", rotation.y))
	if data.get("stats", null) is Dictionary:
		stats.from_dict(data["stats"])
	inventory.max_slots = int(data.get("inventory_max_slots", inventory.max_slots))
	inventory.max_weight = float(data.get("inventory_max_weight", inventory.max_weight))
	if data.get("inventory", null) is Array:
		inventory.from_array(data["inventory"])
	equipped_clothing = str(data.get("equipped_clothing", equipped_clothing))
	equipped_backpack = str(data.get("equipped_backpack", equipped_backpack))
	flashlight_charge = float(data.get("flashlight_charge", flashlight_charge))
	wetness = float(data.get("wetness", wetness))
	_recalculate_carry_capacity()
	if not equipped_clothing.is_empty():
		_wear_clothing_visual(equipped_clothing)
	_sync_held_item()

# Uso rápido del objeto en mano: delega a la implementación real
func _quick_use_held_item() -> void:
	_quick_use_held_item_impl()

func _inventory_has_blade() -> bool:
	if inventory == null:
		return false
	for item in inventory.items:
		if item != null and item.item_name in ["Cuchillo", "Hacha"] and not item.is_broken():
			return true
	return false

func _quick_use_held_item_impl() -> void:
	var item = get_held_item()
	if item == null:
		return
	match item.item_type:
		"food":
			_eat_held_item()
		"water":
			_drink_held_item()
		_:
			if item.item_name == "Cerillas":
				var target = _get_interaction_target()
				if target != null and target is WorldAction and target.action_type == "light_campfire":
					target.interact(self)

func eat_from_ground(target: WorldAction) -> bool:
	if is_dead or is_performing_interruptible_action() \
			or not is_instance_valid(target) or not target.can_eat_from_ground():
		return false
	var main := get_tree().current_scene
	if main == null or not main.has_method("handle_world_action_eat"):
		return false
	main.handle_world_action_eat(target, self)
	if not _interact_busy:
		return false
	_eat_shortcut_serial = _action_serial
	return true

func _eat_action() -> void:
	if _interact_busy or _consumption_pending or is_dead:
		return
	# M uses the reticle, not the proximity fallback used by C.
	var target = _get_aimed_interaction_target()
	if target is WorldAction and target.can_eat_from_ground():
		eat_from_ground(target)
		return
	# Solo se come lo que se lleva en la mano. M nunca saca comida del
	# inventario por atajo (antes comia items[held_index] clampeado).
	_eat_held_item()

func _light_action() -> void:
	var target = _get_interaction_target()
	if target != null and target is WorldAction:
		if target.action_type == "light_campfire":
			target.interact(self)
		elif target.action_type == "shelter":
			var main := get_tree().current_scene
			if main != null and main.has_method("handle_shelter_dismantle"):
				main.handle_shelter_dismantle(target, self)

#endregion

func clothing_has_camo(item_name: String, item = null) -> bool:
	if SURVIVAL_CLOTHING.get(item_name, {}).has("camo"):
		return true
	if item != null and (item.has_meta("clothing_camo") or item.item_type == "backpack"):
		return bool(item.get_meta("clothing_camo", false))
	if inventory != null:
		for candidate in inventory.items:
			if candidate.item_name == item_name and candidate.has_meta("clothing_camo"):
				return bool(candidate.get_meta("clothing_camo"))
	if is_puppet and item_name in ["Camiseta", "Pantalones"]:
		return _puppet_top_camo if item_name == "Camiseta" else _puppet_bottom_camo
	var session := get_node_or_null("/root/GameSession")
	if session != null and item_name in ["Camiseta", "Pantalones"]:
		return bool(session.get_meta("top_camo" if item_name == "Camiseta" else "bottom_camo", false))
	return false

func _update_stair_motion(moving: bool, delta: float) -> bool:
	var travelled := global_position - _stairs_last_position
	_stairs_last_position = global_position
	if not _stairs_position_valid:
		_stairs_position_valid = true
		return false
	_stairs_grace = maxf(0.0, _stairs_grace-delta)
	if not moving or is_crouching or is_sitting or is_prone or is_jumping or travelled.length()>1.5:
		_stairs_grace = 0.0
		return false
	if travelled.y>delta*.04 and Vector2(travelled.x,travelled.z).length()>delta*.1:
		var ray := PhysicsRayQueryParameters3D.create(global_position+Vector3.UP*.4,global_position-Vector3.UP*.7)
		ray.collision_mask=1
		ray.exclude=[get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(ray)
		if not hit.is_empty() and hit.collider.is_in_group("stair_surface"):
			_stairs_grace=.16
	return _stairs_grace>0.0

func _find_nearby_ladder(pos: Vector3, climb := 0.0) -> Node3D:
	var tree := get_tree()
	if tree == null:
		return null
	var best: Node3D = null
	var best_d2 := 1.45 * 1.45
	for node in tree.get_nodes_in_group("ladder_volume"):
		if not (node is Node3D) or not is_instance_valid(node):
			continue
		var ln := node as Node3D
		var y0 := float(ln.get_meta("ladder_bottom_y", ln.global_position.y - 5.0))
		var y1 := float(ln.get_meta("ladder_top_y", ln.global_position.y + 5.0))
		if ln.has_meta("work_ladder"):
			if pos.y>y1+.25 or pos.y<y0-.25 or (climb>0 and pos.y>=y1-.35) or (climb<0 and pos.y<=y0+.35):
				continue
		if pos.y < y0 - 0.65 or pos.y > y1 + 1.25:
			continue
		var cxz: Vector2 = ln.get_meta("ladder_center_xz", Vector2(ln.global_position.x, ln.global_position.z))
		var d2 := Vector2(pos.x, pos.z).distance_squared_to(cxz)
		if d2 < best_d2:
			best_d2 = d2
			best = ln
	return best

func _update_ladder_climb_physics(input_dir: Vector2, delta: float) -> bool:
	if is_dead or is_sleeping or is_puppet or not str(get_meta("construction_tow","")).is_empty():
		is_climbing_ladder = false
		_active_ladder = null
		_ladder_climb_speed = 0.0
		return false
	if not is_climbing_ladder or not is_instance_valid(_active_ladder):
		var cand := _find_nearby_ladder(global_position,-input_dir.y)
		if cand == null:
			is_climbing_ladder = false
			_active_ladder = null
			_ladder_climb_speed = 0.0
			return false
		var y0 := float(cand.get_meta("ladder_bottom_y", 0.0))
		var y1 := float(cand.get_meta("ladder_top_y", 10.0))
		var cxz: Vector2 = cand.get_meta("ladder_center_xz", Vector2(cand.global_position.x, cand.global_position.z))
		var horiz_dist := Vector2(global_position.x, global_position.z).distance_to(cxz)
		var near_top := global_position.y >= y1 - 0.35
		var wants_up := input_dir.y < -0.15 and not near_top
		var built := cand.has_meta("work_ladder")
		var wants_down := global_position.y > y0 + 0.35 and (input_dir.y > 0.15 or (not built and near_top and input_dir.y < -0.15 and horiz_dist <= 1.15))
		if horiz_dist <= (.76 if built and not near_top else 1.25) and (wants_up or wants_down):
			is_climbing_ladder = true
			_active_ladder = cand
			if near_top and input_dir.y < -0.15:
				global_position.y = y1 - 0.18
		else:
			return false

	var lad := _active_ladder
	var y_bot := float(lad.get_meta("ladder_bottom_y", 0.0))
	var y_top := float(lad.get_meta("ladder_top_y", 10.0))
	var center_xz: Vector2 = lad.get_meta("ladder_center_xz", Vector2(lad.global_position.x, lad.global_position.z))
	var inward: Vector2 = lad.get_meta("ladder_inward_dir", Vector2(0.0, -1.0))

	# Allow stepping off sideways at a landing or jumping off with Space
	if absf(input_dir.x) > 0.65 and absf(input_dir.y) < 0.25 and (absf(global_position.y - y_bot) < 0.65 or absf(global_position.y - y_top) < 0.65):
		is_climbing_ladder = false
		_active_ladder = null
		_ladder_climb_speed = 0.0
		return false

	is_jumping = false
	_jump_apex = false
	_is_falling_from_height = false
	_fall_height = global_position.y
	_max_fall_height = global_position.y
	is_crouching = false

	var climb_input := -input_dir.y # W = +1 (up), S = -1 (down)
	var base_climb_spd := 4.4 if Input.is_key_pressed(KEY_SHIFT) else 3.2
	_ladder_climb_speed = climb_input * base_climb_spd if absf(climb_input) > 0.1 else 0.0
	is_moving = absf(_ladder_climb_speed) > 0.05

	# Smoothly keep player centered on the ladder rungs and facing the ladder
	global_position.x = lerpf(global_position.x, center_xz.x, minf(1.0, delta * 12.0))
	global_position.z = lerpf(global_position.z, center_xz.y, minf(1.0, delta * 12.0))
	global_position.y += _ladder_climb_speed * delta
	velocity = Vector3.ZERO
	if inward.length_squared() > 0.01:
		var target_yaw := atan2(-inward.x, -inward.y)
		rotation.y = lerp_angle(rotation.y, target_yaw, minf(1.0, delta * 10.0))

	# Reach top deck -> step onto the walkable ring platform
	if _ladder_climb_speed > 0.0 and global_position.y >= y_top + 0.06:
		global_position.y = y_top + 0.08
		if lad.has_meta("ladder_top_exit_xz"):
			var top_xz: Vector2 = lad.get_meta("ladder_top_exit_xz")
			global_position.x = top_xz.x
			global_position.z = top_xz.y
		else:
			var tangent := Vector2(-inward.y, inward.x).normalized()
			global_position.x = center_xz.x + tangent.x * 1.05 - inward.x * 0.45
			global_position.z = center_xz.y + tangent.y * 1.05 - inward.y * 0.45
		is_climbing_ladder = false
		_active_ladder = null
		_ladder_climb_speed = 0.0
	elif _ladder_climb_speed < 0.0 and global_position.y <= y_bot + 0.05:
		global_position.y = y_bot + 0.06
		if lad.has_meta("ladder_bottom_exit_xz"):
			var bot_xz: Vector2 = lad.get_meta("ladder_bottom_exit_xz")
			global_position.x = bot_xz.x
			global_position.z = bot_xz.y
		else:
			global_position.x = center_xz.x - inward.x * 0.55
			global_position.z = center_xz.y - inward.y * 0.55
		is_climbing_ladder = false
		_active_ladder = null
		_ladder_climb_speed = 0.0
	return true

func _update_ladder_motion(moving: bool, delta: float) -> bool:
	if is_climbing_ladder:
		_ladder_grace = 0.20
		return true
	_ladder_grace = maxf(0.0, _ladder_grace - delta)
	if is_puppet and moving:
		var near_lad := _find_nearby_ladder(global_position)
		if near_lad != null:
			_ladder_grace = 0.20
	return _ladder_grace > 0.0
