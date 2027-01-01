extends RefCounted
## A key exists exactly once: in a server keyring, or on the ground. Public
## inventory/pose packets never mint keys, carry the verifier or confer access.
const Book = preload("res://scripts/construction/Catalog.gd")
const Lang = preload("res://scripts/GameLang.gd")
const MAX_TRIES := 4
const WAIT := 30
const KEY_BITS := 2048
var site
var attempts := {}
var _session_key: CryptoKey

func _init(parent) -> void:
	site = parent
	if site.networked and site.authority:
		_session_key = Crypto.new().generate_rsa(KEY_BITS)

func public_key() -> String:
	return _session_key.save_to_string(true) if _session_key != null else ""

func receive_public_key(pem: String) -> void:
	if site.authority:
		return
	var key := CryptoKey.new()
	_session_key = key if not pem.is_empty() and key.load_from_string(pem,true)==OK else null

## ENet doesn't provide transport privacy. Send only an encrypted PIN to the
## host, bound to this connection, order, door and revision. The session key
## is unrelated to the persistent verifier and never enters a world save.
static func _context(req: Dictionary, peer: int, ticket: int) -> String:
	return "%d:%d:%s:%s:%d:" % [peer,ticket,req.op,req.get("target",""),req.get("rev",-1)]

func seal(req: Dictionary, ticket: int, pin: String) -> PackedByteArray:
	if _session_key==null or not _session_key.is_public_only() or not valid_pin(pin):
		return PackedByteArray()
	var message := _context(req,site.local_peer(),ticket)+pin
	return Crypto.new().encrypt(_session_key,message.to_utf8_buffer())

func read_pin(req: Dictionary, peer: int, ticket: int, sealed: PackedByteArray) -> String:
	if _session_key==null or _session_key.is_public_only() or sealed.size()*8!=KEY_BITS or req.op not in ["Dial","Toggle"]:
		return ""
	var prefix := _context(req,peer,ticket).to_utf8_buffer()
	var message := Crypto.new().decrypt(_session_key,sealed)
	if message.size()!=prefix.size()+4 or message.slice(0,prefix.size())!=prefix:
		return ""
	var pin := message.slice(prefix.size()).get_string_from_ascii()
	return pin if valid_pin(pin) else ""

static func valid_pin(pin: String) -> bool:
	if pin.length() != 4:
		return false
	for i in 4:
		if pin.unicode_at(i) < 48 or pin.unicode_at(i) > 57:
			return false
	return true

static func key_count(part: Dictionary, holder: String) -> int:
	return part.get("holders",[]).count(holder) if not holder.is_empty() else 0

func fit_lock(part: Dictionary, op: String, identity: String, pin: String) -> void:
	part.mode = op
	if op == "Dial":
		part.salt = Crypto.new().generate_random_bytes(16).hex_encode()
		part.check = (part.salt + ":" + pin).sha256_text()
	else:
		part.holders = [identity,identity]

func _check(actor: Node3D, part: Dictionary, pin: String) -> String:
	var identity: String = site.identity(actor)
	if identity.is_empty() or actor.get_meta("is_ai_bot",false):
		return Lang.t("Puerta cerrada.","Door locked.")
	if part.mode == "Lock":
		return "" if key_count(part,identity)>0 else Lang.t("Necesitas su llave.","Matching key required.")
	if part.mode != "Dial" or not valid_pin(pin):
		return Lang.t("Introduce cuatro cifras.","Enter four digits.")
	var k: String = part.id + ":" + identity
	var now := int(Time.get_unix_time_from_system())
	var rate: Dictionary = attempts.get(k,{"n":0,"time":0})
	if now < rate.time:
		return Lang.t("Espera %d s antes de volver a probar.","Wait %d s before trying again.") % (rate.time-now)
	if part.get("salt","").is_empty() or (part.salt + ":" + pin).sha256_text() != part.get("check",""):
		rate.n += 1
		rate.time = now + (WAIT if rate.n>=MAX_TRIES else 1)
		if rate.n >= MAX_TRIES:
			rate.n = 0
		attempts[k] = rate
		return Lang.t("Código incorrecto.","Incorrect code.")
	attempts.erase(k)
	return ""

func toggle(actor: Node3D, part: Dictionary, pin: String) -> String:
	if not part.kind in Book.HINGED or part.hp <= 0 or not site.rules.within(actor,part,2.65):
		return Lang.t("Acceso fuera de alcance.","Entrance out of reach.")
	if not part.open and not part.mode.is_empty():
		var error := _check(actor,part,pin)
		if not error.is_empty():
			return error
	if not site.rules.can_swing(part):
		return Lang.t("Hay algo en el recorrido. Apártate del giro.","Something is in the way. Stand clear of the swing.")
	part.open = not part.open
	site.put(part)
	return ""

func drop_key(part: Dictionary, identity: String, at: Vector3) -> bool:
	if key_count(part,identity)==0:
		return false
	var i: int = part.holders.find(identity)
	part.holders[i] = ""
	var item: Dictionary = site.create("Key",at+Vector3(.13*(i*2-1),.04,0),0.)
	item.door = part.id
	item.copy = i
	site.put(item)
	site.put(part)
	return true

func collect(actor: Node3D, key: Dictionary) -> String:
	var part: Dictionary = site.rows.get(key.door,{})
	if not site.rules.within(actor,key,2.) or part.get("mode") != "Lock" or part.holders[key.copy] != "":
		return Lang.t("Llave no disponible.","Key not available.")
	part.holders[key.copy] = site.identity(actor)
	site.erase(key.id)
	site.put(part)
	return ""

func death(identity: String, at: Vector3) -> void:
	if identity.is_empty() or not at.is_finite():
		return
	for part in site.rows.values():
		if part.mode == "Lock":
			for i in key_count(part,identity):
				drop_key(part,identity,at)
	site.commit()

func retire(part: Dictionary) -> void:
	if part.mode == "Lock":
		for row in site.rows.values():
			if row.get("door") == part.id:
				site.erase(row.id)
	for k in ["holders","salt","check"]:
		part.erase(k)
	part.mode = ""
