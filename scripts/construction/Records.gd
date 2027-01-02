extends RefCounted
## A positive list, so a new private field cannot leak at join or on a hit.
const Book = preload("res://scripts/construction/Catalog.gd")
const Access = preload("res://scripts/construction/Access.gd")
const SCHEMA := 1
const PUBLIC := ["id","kind","serial","rev","base","level","side","pos","yaw","mask",
	"hp","open","steel","mode","stock","carrier","door","fence","split","cargo","rack","wear","furnished"]

static func visible(row: Dictionary, identity: String, base: Dictionary) -> Dictionary:
	var out := {}
	for k in PUBLIC:
		if row.has(k):
			out[k] = row[k]
	var owner: bool = not identity.is_empty() and identity == base.get("owner")
	out.mine = owner
	out.allowed = owner or (not identity.is_empty() and base.get("crew",[]).has(identity))
	out.keys = Access.key_count(row,identity)
	return out

static func save(site) -> Dictionary:
	var data := []
	for row in site.rows.values():
		var encoded: Dictionary = row.duplicate(true)
		encoded.pos = [row.pos.x,row.pos.y,row.pos.z]
		if encoded.has("carrier"):
			encoded.carrier = 0
		data.append(encoded)
	return {"schema":SCHEMA,"serial":site.serial,"revision":site.revision,"pieces":data,"banks":site.supplies.banks.duplicate()}

static func number(value) -> bool:
	return typeof(value) in [TYPE_INT,TYPE_FLOAT] and is_finite(value)

static func counter(value) -> bool:
	return number(value) and value>=0 and value<=2147483647 and value==int(value)

static func stock_valid(stock, spending := false) -> bool:
	if not stock is Dictionary:
		return false
	for m in stock:
		if not m in Book.MATERIALS or not counter(stock[m]) or stock[m]>100000 or (not spending and stock[m]==0):
			return false
		stock[m] = int(stock[m])
	return true

static func valid_request(req: Dictionary) -> bool:
	if not req.get("op") is String or req.size()>10 or req.op.length()>24:
		return false
	for k in req:
		match k:
			"op": pass
			"base","target":
				if not req[k] is String or req[k].length()>48: return false
			"pin":
				if not req[k] is String or req[k].length()>4: return false
			"side","level","turn","rev","peer":
				if not req[k] is int or req[k]<0 or req[k]>2147483647: return false
			"slot":
				if req.op!="Cook" or not req[k] is int or req[k]<0 or req[k]>=256: return false
			"point":
				if not req[k] is Vector3 or not req[k].is_finite(): return false
			_: return false
	return req.get("side",0)<4 and req.get("level",0)<=2 and req.get("turn",0)<24

static func decode(raw, public := false) -> Dictionary:
	if not raw is Dictionary or not raw.get("kind") is String or not raw.get("id") is String \
			or not raw.get("base") is String or not raw.get("mode") in ["","Lock","Dial"]:
		return {}
	var row: Dictionary = raw.duplicate(true)
	var k: String = row.kind
	if not (k in ["Fence","Gate","Load","Key"] or k in Book.ROOTS or k in Book.FURNITURE or k in Book.EDGE or k in Book.CENTER or k in Book.ATTACH):
		return {}
	if not number(row.get("yaw")) or not row.get("open") is bool or not row.get("steel") is bool:
		return {}
	for field in ["level","side","mask","rev","hp","serial"]:
		if not counter(row.get(field)):
			return {}
		row[field] = int(row[field])
	if row.id != "c%d"%row.serial or row.serial<1 or row.rev<row.serial or row.level>2 or row.side>3 or row.mask>255 \
			or (row.steel and k not in Book.DOORS) or row.hp > Book.max_hp(row) \
			or (row.open and k not in Book.HINGED and not (k=="Screen" and row.get("split")==true)):
		return {}
	if row.get("pos") is Array and row.pos.size()==3 and row.pos.all(number):
		row.pos = Vector3(row.pos[0],row.pos[1],row.pos[2])
	if not row.get("pos") is Vector3 or not row.pos.is_finite() or row.pos.length_squared()>4e8:
		return {}
	if (k in ["Load","Key"]) != row.base.is_empty() or not stock_valid(row.get("spent",{}),true):
		return {}
	if row.has("furnished") and (k!="Floor" or not row.furnished is bool):
		return {}
	if k in Book.ROOTS and (row.base != row.id or not public and (not row.get("owner") is String or row.owner.is_empty() \
			or not row.get("crew") is Array or not row.crew.all(func(id): return id is String and not id.is_empty()))):
		return {}
	if k == "Crate":
		if public:
			row.contents = []
		elif not row.get("contents") is Array or not row.contents.all(func(item): return item is Dictionary):
			return {}
	if not row.mode.is_empty() and (k not in Book.DOORS or row.hp==0):
		return {}
	if not public:
		if row.mode=="Dial" and (not row.get("salt") is String or not row.get("check") is String \
				or row.salt.length()!=32 or row.check.length()!=64 or not row.salt.is_valid_hex_number() or not row.check.is_valid_hex_number()):
			return {}
		if row.mode=="Lock" and (not row.get("holders") is Array or row.holders.size()!=2 or not row.holders.all(func(h): return h is String)):
			return {}
	if k == "Load":
		if not stock_valid(row.get("stock")) or row.stock.is_empty() or not counter(row.get("carrier",0)) or not row.get("cargo","") is String:
			return {}
		if not counter(row.get("wear",0)) or row.get("wear",0)>=100 or Book.weight(row.stock)>Book.CARRY_KG+.001:
			return {}
		if row.has("cargo") and (row.cargo.is_empty() or row.get("carrier",0)!=0):
			return {}
		if row.has("rack"):
			if not row.has("cargo") or not Book.timber(row.stock) or not counter(row.rack):
				return {}
			row.rack = int(row.rack)
		row.carrier = int(row.get("carrier",0)) if public else 0
	if k == "Key":
		if not row.get("door") is String:
			return {}
	if k == "Key" and not public:
		# JSON numbers are floats; Array.has() distinguishes 0.0 from 0.
		if not number(row.get("copy")) or (row.copy != 0 and row.copy != 1):
			return {}
		row.copy = int(row.copy)
	return row
