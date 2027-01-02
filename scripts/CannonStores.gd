extends RefCounted
## All pads and the motor pool at Lince draw from the same magazine. A
## replenishment replaces the stock; unused days never stack extra belts.
const Service = preload("res://scripts/VehicleService.gd")
const BELT := 120
const PERIOD := 86400.
const ARMOURIES := {"lince":"motor","vega":"vega"}
var stores := {}

static func depot(world, at: Vector3, road: bool) -> String:
	if not road:
		return "lince"
	# Civilian petrol stations still refuel a Humvee, not its cannon.
	for id: String in ARMOURIES:
		var pump: String = ARMOURIES[id]
		if world.fuel_sites.has(pump) and Service.in_range(at,world.fuel_sites[pump]):
			return id
	return ""

func available(id: String, now: float) -> int:
	if not ARMOURIES.has(id):
		return 0
	var stock: Array = stores.get(id,[])
	return int(stock[0]) if not stock.is_empty() and stock[1]>now else BELT

func draw(id: String, count: int, now: float) -> int:
	var left := available(id,now)
	var taken := mini(count,left)
	if taken<=0:
		return 0
	var refill: float = now+PERIOD if left==BELT else stores[id][1]
	stores[id] = [left-taken,refill]
	return taken

func restore(saved) -> void:
	stores.clear()
	if not saved is Dictionary:
		return
	for id in saved:
		var stock = saved[id]
		if ARMOURIES.has(id) and stock is Array and stock.size()==2 and stock.all(
				func(n): return (n is int or n is float) and is_finite(n)):
			stores[id] = [clampi(int(stock[0]),0,BELT),float(stock[1])]
