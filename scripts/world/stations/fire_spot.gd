class_name FireSpot
extends Interactable
## The flames in the middle of a burning room. Hold an extinguisher on it.
## Built by the ship builder, one per room. It only shows and works while the
## room has the matching hazard.

const SIZE := Vector3(0.9, 0.7, 0.9)
const COLOR := Color(1.0, 0.4, 0.05)

var _visual := MeshInstance3D.new()
var _light := OmniLight3D.new()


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
	_light.light_color = COLOR
	_light.omni_range = 7.0
	_light.position.y = 1.0
	add_child(_light)
	zone.hazard_changed.connect(_refresh)
	_refresh()


## Nothing happens on E; it is used with an item.
func can_interact(_player: PlayerCharacter) -> bool:
	return false


func is_active() -> bool:
	return zone != null and zone.is_on_fire


func get_item_prompt(_player: PlayerCharacter, item: ItemData) -> String:
	if is_active() and item.id == &"extinguisher":
		return "Put out fire"
	return ""


func get_item_seconds(_player: PlayerCharacter, _item: ItemData) -> float:
	return Config.tuning.extinguish_seconds


func _on_item_used(player: PlayerCharacter, _item: ItemData, hand: int) -> void:
	var stack := player.inventory.hands[hand]
	stack.charges -= 1
	if stack.charges <= 0:
		player.inventory.hands[hand] = null
		player.show_message("The extinguisher is empty")
	player.inventory.changed.emit()
	zone.host_extinguish()


func _refresh() -> void:
	visible = is_active()
	# Switch the look-at area off while inactive so the crosshair ignores it.
	set_deferred("collision_layer", Layers.INTERACTABLES if is_active() else 0)
	_light.visible = is_active()
