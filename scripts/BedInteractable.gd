extends Area3D
class_name BedInteractable

const Lang = preload("res://scripts/GameLang.gd")

@export var bed_position: Vector3 = Vector3.ZERO
var sleep_yaw := NAN
var aisle := Vector3.INF

func _init() -> void:
	# The reticle ray picks the bed. Tracking overlaps with its frame and
	# the floor leaves stale body signals when a release build unloads the map.
	monitoring = false

func _ready() -> void:
	add_to_group("interactable")
	if is_finite(sleep_yaw):
		add_to_group("fixed_beds")

static func fixed_at(player: Node, at: Vector3) -> BedInteractable:
	if not player.is_inside_tree():
		return null
	# Older saves used the centre of the mattress, not the animation root.
	for bed: BedInteractable in player.get_tree().get_nodes_in_group("fixed_beds"):
		if player.get_parent().is_ancestor_of(bed) and (at.distance_squared_to(bed.bed_position) < .01 \
				or at.distance_squared_to(bed.global_position) < .01):
			return bed
	return null

func get_interaction_text(_player = null) -> String:
	return Lang.t("Pulsa F para dormir en la cama", "Press F to sleep in the bed")

func interact(player: Node) -> void:
	if player == null or not player is Node3D:
		return
	if player.has_method("start_sleep"):
		player.call("start_sleep", bed_position, true)
	if player.has_signal("notice"):
		player.call("emit_signal", "notice", Lang.t("Durmiendo en la cama... pulsa D para despertar.", "Sleeping in bed... press D to wake up."))
