class_name BreachPoint
extends Interactable
## The hole in the hull of a breached room. Hold a welder on it.
## Built by the ship builder, one per room. It only shows and works while the
## room has the matching hazard.

const SIZE := Vector3(0.8, 0.3, 0.8)
const COLOR := Color(0.2, 0.25, 0.5)

var _visual := MeshInstance3D.new()


func _ready() -> void:
	super._ready()
	prompt = ""
	var shape := BoxShape3D.new()
	shape.size = SIZE
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position.y = SIZE.y * 0.5
	add_child(collider)
	var mesh := BoxMesh.new()
	mesh.size = SIZE
	var material := StandardMaterial3D.new()
	material.albedo_color = COLOR
	mesh.material = material
	_visual.mesh = mesh
	_visual.position.y = SIZE.y * 0.5
	add_child(_visual)
	zone.hazard_changed.connect(_refresh)
	_refresh()


## Nothing happens on E; it is used with an item.
func can_interact(_player: PlayerCharacter) -> bool:
	return false


func is_active() -> bool:
	return zone != null and zone.is_breached


func get_item_prompt(_player: PlayerCharacter, item: ItemData) -> String:
	if is_active() and item.id == &"welder":
		return "Seal breach"
	return ""


func get_item_seconds(_player: PlayerCharacter, _item: ItemData) -> float:
	return Config.tuning.breach_seal_seconds


func _on_item_used(_player: PlayerCharacter, _item: ItemData, _hand: int) -> void:
	zone.host_seal_breach()


func _refresh() -> void:
	visible = is_active()
	# Switch the look-at area off while inactive so the crosshair ignores it.
	set_deferred("collision_layer", Layers.INTERACTABLES if is_active() else 0)
