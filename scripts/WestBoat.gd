extends "res://scripts/Rowboat.gd"
## Same hull and input contract as the original lake boat. Only its home
## position and the fleet capability announced by the client are different.
var mooring: Vector3

func _join_fleet() -> void:
	var state: Dictionary = world.net.east_boat_states.get(boat_id,{})
	if not state.is_empty():
		apply_network_state(state)
	world.net.request_rowboat.rpc_id(1,"west:hello")

func can_sync_to(id: int) -> bool:
	return world.net.west_boat_peers.has(id)

func clamp_to_lake(pos: Vector3) -> Vector3:
	return _float_at(pos) if contains_hull(pos) else mooring
