extends RefCounted
## Prices are per joint or part, never per completed building. The GLB and the
## collision survey use the same pivots (floor surface, edge, or hinge).
const Lang = preload("res://scripts/GameLang.gd")
const PLAN = preload("res://assets/models/environment/heritage/construccion_layout.tres")
const INTERIOR = preload("res://assets/models/environment/heritage/hogar_layout.tres")
const BAY := 3.0
const RISE := 2.7
const REACH := 3.5
const CARRY_KG := 120.0
const CORNERS := [Vector3(1.5,0,1.5), Vector3(1.5,0,-1.5), Vector3(-1.5,0,-1.5), Vector3(-1.5,0,1.5)]
const POSTS := [Vector3(-1.42,0,0),Vector3(1.42,0,0)]
const STAIR_ENTRY := Vector3(-1.35,0,.65)
const STAIRS_CONTINUE := 1
const RACKS := {"pickup":"VegaRack","van":"SendaRack"}
const MATERIALS := {
	"X": ["troza", "log", 120.0], "V": ["viga", "beam", 42.0], "T": ["tabla", "plank", 7.0],
	"J": ["tejuelas", "shingles", 36.0], "P": ["piedra", "stone", .45],
	"M": ["mampuesto", "block", 15.0], "C": ["clavo", "nail", .008],
	"H": ["herraje", "fitting", .5], "L": ["cerradura", "lock", .8],
	"K": ["caja de herramientas", "toolbox", 4.8], "N": ["tela de camuflaje", "camo net", .8],
	"R": ["tronco corto", "firewood", 1.2],
}
const LOOSE := {"Tela de camuflaje": "N", "Piedra": "P", "Tronco": "R"}
const STOCK := {"K":1, "C":1600, "H":36, "L":2}
const SAW := {"SawBeam":{"V":1,"T":2}, "SawBoards":{"T":8}, "SawShingles":{"J":1}}
const YARD := ["Tools","Quarry","Fell","SawBeam","SawBoards","SawShingles","Bundle"]
const SUPPLY := YARD + ["Hoist"]
const ROOTS := ["Foot","Stakes"]
const GROUND := ["Foot","Extend","Stakes","Stretch"]
const FITTED := ["Bed","Stove"]
const FURNITURE := ["Crate","Bench"] + FITTED
const EDGE := ["Wall","Window","Jamb","Brace","Parapet","Rail","StoneWall"]
const PANELS := ["Wall","Window","Jamb","Brace","StoneWall"]
const CENTER := ["Floor","Frame","Deck","Loft","Ladder","Hatch","Roof","Fly","Veil"]
const ATTACH := ["Leaf","Shutter","Threshold","Flights","Screen"]
const DOORS := ["Leaf","Gate"]
const HINGED := ["Leaf","Shutter","Hatch","Gate"]
const UPGRADES := ["Lock","Dial","Straps","Repair","Recover","Dismantle","Gate"]
const SECTIONS := [
	YARD,
	["Foot","Extend","Floor","Frame","Threshold","Wall","Window","Shutter","Jamb","Leaf","Roof","Bed","Stove","Crate","Bench"],
	["Brace","Deck","Flights","Loft","Ladder","Hatch","Parapet","Rail","StoneWall"],
	["Stakes","Stretch","Fence","Gate","Screen","Fly","Veil"],
	["Lock","Dial","Straps","Repair","Recover","Dismantle"],
]
# Spanish, English, seconds, materials, condition. Foot costs are per new corner.
const RECIPES := {
	"Tools":["Recoger caja de obra", "Collect building supplies", 4, {}, 0],
	"Fell":["Talar para obra", "Fell for timber", 25, {}, 0],
	"Quarry":["Extraer piedra de obra", "Quarry stone", 25, {}, 0],
	"SawBeam":["Serrar viga y dos tablas", "Saw one beam and two planks", 30, {"X":1}, 0],
	"SawBoards":["Serrar ocho tablas", "Saw eight planks", 30, {"X":1}, 0],
	"SawShingles":["Hendir tejuelas", "Split shingles", 30, {"X":1}, 0],
	"Bundle":["Agrupar para arrastrar", "Bundle for hauling", 3, {}, 0],
	"Hoist":["Izar con eslinga", "Hoist with sling", 9, {}, 0],
	"Stakes":["Postes de cerca", "Fence posts", 10, {"V":1,"P":4}, 0],
	"Stretch":["Prolongar la cerca", "Extend fence", 8, {"V":1,"P":4}, 0],
	"Fence":["Empalizada de tablas", "Palisade panel", 14, {"T":16,"C":56}, 800],
	"Gate":["Convertir en portón", "Convert to double gate", 16, {"T":2,"H":6,"C":24}, 540],
	"Bench":["Banco de aserrado", "Saw bench", 14, {"V":2,"T":4,"C":24,"H":2}, 0],
	"Crate":["Arcón de madera", "Wooden chest", 12, {"T":4,"H":2,"C":18}, 0],
	"Bed":["Cama del Aurora", "Aurora bed", 10, {}, 0],
	"Stove":["Cocina del Aurora", "Aurora galley", 12, {}, 0],
	"Foot":["Cimiento de piedra", "Stone footings", 16, {"M":4,"P":2,"H":1}, 0],
	"Extend":["Ampliar un vano", "Extend one bay", 12, {"M":4,"P":2,"H":1}, 0],
	"Floor":["Suelo y viguetas", "Joists and floor", 22, {"V":7,"T":20,"C":160,"H":4}, 0],
	"Frame":["Pilares y vigas de atado", "Posts and ring beams", 20, {"V":8,"T":4,"C":32,"H":4}, 0],
	"Threshold":["Peldaños de acceso", "Entry steps", 8, {"T":2,"R":1,"C":12}, 0],
	"Wall":["Pared de tablas", "Plank wall", 16, {"V":1,"T":18,"C":100}, 900],
	"Window":["Pared con ventana", "Window wall", 16, {"V":1,"T":16,"C":88}, 850],
	"Shutter":["Postigo abatible", "Hinged shutter", 8, {"T":3,"C":12,"H":2}, 180],
	"Jamb":["Marco y dintel", "Doorway", 14, {"V":1,"T":13,"C":76}, 1350],
	"Leaf":["Puerta de roble", "Oak door", 12, {"T":8,"C":24,"H":3}, 360],
	"Roof":["Tejado a dos aguas", "Shingled roof", 32, {"V":4,"T":26,"J":4,"C":276,"H":2}, 1250],
	"Brace":["Cruz de refuerzo", "Cross brace", 12, {"V":2,"H":1}, 0],
	"Deck":["Plataforma superior", "Upper platform", 24, {"V":3,"T":20,"C":160}, 0],
	"Flights":["Escalera en U y descansillo", "Return stairs and landing", 40, {"V":16,"T":32,"C":160,"H":12}, 0],
	"Loft":["Plataforma con hueco", "Hatch platform", 22, {"V":3,"T":18,"C":144}, 0],
	"Ladder":["Escala interior", "Interior ladder", 12, {"V":1,"T":3,"C":20,"H":2}, 0],
	"Hatch":["Trampilla", "Trapdoor", 10, {"T":3,"C":16,"H":3}, 240],
	"Parapet":["Peto de vigilancia", "Lookout parapet", 12, {"V":1,"T":8,"C":40}, 460],
	"Rail":["Barandilla", "Railing", 9, {"V":1,"T":4,"C":24}, 280],
	"StoneWall":["Murete de piedra", "Dry stone wall", 26, {"M":36,"P":8}, 1600],
	"Screen":["Pantalla de camuflaje", "Camouflage screen", 6, {"N":1}, 0],
	"Fly":["Toldo de observación", "Lookout fly", 8, {"N":1}, 0],
	"Veil":["Red sobre tejado", "Roof camouflage", 8, {"N":1}, 0],
	"Lock":["Cerradura y dos llaves", "Lock and two keys", 6, {"L":1}, 0],
	"Dial":["Candado de cuatro cifras", "Four-digit lock", 6, {"L":1}, 0],
	"Straps":["Blindar la puerta", "Plate the door", 15, {"H":8,"C":24}, 720],
	"Repair":["Reparar la pieza", "Repair part", 6, {"T":1,"C":4}, 0],
	"Recover":["Retirar la red", "Recover netting", 3, {}, 0],
	"Dismantle":["Desmontar la pieza", "Dismantle part", 8, {}, 0],
}

static func title(kind: String) -> String:
	if kind == "Cook":
		return Lang.t("Cocinando","Cooking")
	if kind == "Load":
		return Lang.t("Acopio", "Supplies")
	if kind == "Key":
		return Lang.t("Llave", "Key")
	if not RECIPES.has(kind):
		return ""
	return Lang.t(RECIPES[kind][0], RECIPES[kind][1])

static func part_title(part: Dictionary) -> String:
	if part.kind=="Gate":
		return Lang.t("Portón doble blindado","Plated double gate") if part.steel else Lang.t("Portón doble","Double gate")
	if part.kind=="Leaf" and part.steel:
		return Lang.t("Puerta blindada","Plated door")
	return title(part.kind)

static func list(stock: Dictionary) -> String:
	var labels := PackedStringArray()
	for k in stock:
		if stock[k] > 0:
			labels.append("%d × %s" % [stock[k],Lang.t(MATERIALS[k][0],MATERIALS[k][1])])
	return "  ·  ".join(labels)

static func weight(stock: Dictionary) -> float:
	var kg := 0.0
	for k in stock:
		kg += int(stock[k]) * float(MATERIALS[k][2])
	return kg

static func timber(stock: Dictionary) -> bool:
	return stock.has("X") or stock.has("T") or stock.has("V")

static func rack_slots(kind: String) -> Array:
	return PLAN.get_meta("lots").get(RACKS.get(kind,""),[])

static func max_hp(part: Dictionary) -> int:
	if part.get("steel",false):
		return 2 * int(RECIPES[part.kind][4])
	return RECIPES[part.kind][4] if RECIPES.has(part.kind) else 0

static func repair_cost(part: Dictionary) -> Dictionary:
	if part.kind=="StoneWall":
		return {"M":1,"P":2}
	if part.steel:
		return {"H":1,"C":4}
	return RECIPES.Repair[3].duplicate()

static func damage(part: Dictionary, weapon: String) -> int:
	if part.hp <= 0 or max_hp(part) == 0:
		return 0
	if weapon == "cannon":
		return 240
	if part.kind == "StoneWall":
		return 0
	var steel: bool = part.get("steel",false)
	match weapon:
		PlayerController.M4_NAME: return 8 if steel else 12
		PlayerController.RIFLE_NAME: return 24 if steel else 30
		PlayerController.Shotgun.NAME: return 2 if steel else 6 # Per pellet that actually hits.
	return 0

static func axis(side: int) -> Basis:
	return Basis(Vector3.UP, side * PI * .5)

## Keep the same clearance around the supports on placement and on regrowth.
static func footprint(part: Dictionary) -> Array[Rect2]:
	if part.level != 0:
		return []
	match part.kind:
		"Foot": return [Rect2(-1.99,-1.99,3.98,3.98)]
		"Stakes": return [Rect2(-1.99,-.54,3.98,1.08)]
		"Threshold": return [Rect2(-1.1,-.1,2.2,1.5)]
		"Flights": return [Rect2(-1.76,-.1,3.52,4.7),Rect2(-2.74,-.27,1.4,1.84)]
	return []

static func hinge(kind: String, opened: bool) -> Basis:
	if not opened:
		return Basis.IDENTITY
	if kind in DOORS:
		return Basis(Vector3.UP, PI*.53)
	return Basis(Vector3.RIGHT, -PI * (.48 if kind == "Shutter" else .52))

static func anchor(part: Dictionary) -> Vector3:
	match part.kind:
		"Bed","Stove": return part.pos + Basis(Vector3.UP,part.yaw) * fixture(part.kind)
		"Leaf": return part.pos + Basis(Vector3.UP,part.yaw) * hinge("Leaf",part.get("open",false)) * Vector3(.616,1,0)
		"Gate": return part.pos + Vector3.UP
		"Shutter": return part.pos - Vector3.UP*.56
		"Hatch": return part.pos + Basis(Vector3.UP,part.yaw) * Vector3(0,0,.6)
	return part.pos

## The mattress, pan and waking position are surveyed with their mesh.
static func fixture(kind: String, aisle := false) -> Vector3:
	return INTERIOR.get_meta("stock")[kind][0][3 if aisle else 2]

static func swing(part: Dictionary, entry: Array, amount := 1.) -> Transform3D:
	var opened: bool = part.get("open",false)
	if entry.size() == 3:
		var sign_: int = entry[2]
		# Stop at 90 degrees; the adjacent wing can share this post.
		var pivot := Basis(Vector3.UP,(PI*.5*amount*sign_ if opened else 0.) + (PI if sign_ < 0 else 0.))
		return Transform3D(pivot,Vector3(-1.33*sign_,0,-.015)) * entry[1]
	var motion := Basis.IDENTITY.slerp(hinge(part.kind,opened),amount)
	return Transform3D(motion,Vector3.ZERO)*entry[1]

static func load_art(stock: Dictionary) -> String:
	if stock.has("K") or stock.has("L") or stock.has("H") or stock.has("C"):
		return "SawBox"
	if stock.has("X"): return "Log"
	if stock.has("M") or stock.has("P"): return "Blocks"
	if stock.has("J"): return "Shakes"
	if stock.has("N"): return "Canvas"
	return "Stock"

## The only layout operations are attaching named parts to the measured
## sockets. Shared posts are omitted on both the visual and the solid side.
static func mounts(part: Dictionary) -> Array:
	var kind: String = part.kind
	var out := []
	if kind in ["Foot","Frame"]:
		for i in 4:
			if part.mask & (1 << i):
				out.append(["Foot" if kind == "Foot" else "Post",Transform3D(Basis.IDENTITY,CORNERS[i])])
			if kind == "Frame" and part.mask & (16 << i):
				out.append(["Tie",Transform3D(axis(i),axis(i).z*1.5)])
		return out
	if kind == "Stakes":
		for i in 2:
			if part.mask & (1<<i):
				out.append(["FencePost",Transform3D(Basis.IDENTITY,POSTS[i])])
		return out
	if kind == "Load":
		var lifted: bool = part.get("carrier",0) != 0
		if lifted:
			out.append(["Skid",Transform3D.IDENTITY])
		out.append([load_art(part.stock),Transform3D(Basis.IDENTITY,Vector3.UP*(.19 if lifted else 0.0))])
		return out
	if max_hp(part) > 0 and part.hp == 0:
		if kind in ["Fence","Gate","Jamb","Window","Wall","Parapet","Rail"]:
			return [["Splinters",Transform3D.IDENTITY]]
		if kind in ["Leaf","Shutter","Hatch"]:
			return [["Splinters",Transform3D(Basis.IDENTITY,Vector3(.61,0,0) if kind == "Leaf" else
				(Vector3(0,-2.08,0) if kind == "Shutter" else Vector3(0,0,1.45)))]]
		return []
	if kind == "Gate" or kind == "Screen" and part.get("split",false):
		for wing in [1,-1]:
			if kind == "Screen":
				out.append(["LeftNet" if wing == 1 else "RightNet",Transform3D.IDENTITY,wing])
				continue
			out.append(["Wing",Transform3D.IDENTITY,wing])
			if part.steel:
				out.append(["Straps",Transform3D(Basis.IDENTITY,Vector3(.04,-.025,0)),wing])
			if part.hp <= max_hp(part)*.5:
				out.append(["Split",Transform3D(Basis.IDENTITY,Vector3(.05,0,0)),wing])
			if wing == 1 and part.mode in ["Lock","Dial"]:
				out.append([part.mode,Transform3D(Basis.IDENTITY,Vector3(.11,.01,0)),wing])
		return out
	if kind == "Screen" and part.get("fence",false):
		return [["LeftNet",Transform3D.IDENTITY,1],["RightNet",Transform3D.IDENTITY,-1]]
	out.append(["Floor" if kind == "Deck" else kind,Transform3D.IDENTITY])
	if kind == "Flights":
		if part.level == 0:
			out.append(["FlightBase",Transform3D.IDENTITY])
			out.append(["FlightSteps",Transform3D(axis(3),STAIR_ENTRY)])
		if not part.mask & STAIRS_CONTINUE:
			out.append(["FlightEnd",Transform3D.IDENTITY])
	if kind == "Leaf":
		if part.get("steel",false):
			out.append(["Straps",Transform3D.IDENTITY])
		if part.hp <= max_hp(part)*.5:
			out.append(["Split",Transform3D.IDENTITY])
		if part.get("mode","") in ["Lock","Dial"]:
			out.append([part.mode,Transform3D.IDENTITY])
	return out
