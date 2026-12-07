class_name Vent
extends Interactable
## An air vent. Only aliens use it: they climb out of it when an encounter
## pulls them, and crawl through it to a neighbouring zone. A welder seals it
## (Larvae, Crawlers and Adults can no longer use it) or cuts it open again.
## There is one in every room and corridor, named "Vent_<id>".

## Size of the grey-box grate.
const GRATE_SIZE := Vector3(0.9, 0.06, 0.9)
const OPEN_COLOR := Color(0.12, 0.12, 0.14)
const SEALED_COLOR := Color(0.85, 0.5, 0.1)

## True while a weld holds it shut.
var is_sealed := false

var _material := StandardMaterial3D.new()
var _sound := AudioStreamPlayer3D.new()


func _ready() -> void:
	super._ready()
	add_to_group(&"vents")
	prompt = ""
	# The look-at area is taller than the grate so the crosshair finds it.
	var area_shape := BoxShape3D.new()
	area_shape.size = Vector3(GRATE_SIZE.x, 0.3, GRATE_SIZE.z)
	var area_collider := CollisionShape3D.new()
	area_collider.shape = area_shape
	area_collider.position.y = 0.15
	add_child(area_collider)
	var mesh := BoxMesh.new()
	mesh.size = GRATE_SIZE
	mesh.material = _material
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position.y = GRATE_SIZE.y * 0.5
	add_child(visual)
	_sound.stream = PlaceholderSounds.noise_burst(Config.tuning.vent_rattle_seconds)
	add_child(_sound)
	_update_look()


## Nothing happens on E; a vent is used with a welder.
func can_interact(_player: PlayerCharacter) -> bool:
	return false


func get_item_prompt(_player: PlayerCharacter, item: ItemData) -> String:
	if item.id != &"welder":
		return ""
	return "Cut vent open" if is_sealed else "Seal vent"


func get_item_seconds(_player: PlayerCharacter, _item: ItemData) -> float:
	return Config.tuning.weld_seconds


## Host only: seals or opens the vent for everyone.
func set_sealed(value: bool) -> void:
	is_sealed = value
	_update_look()
	if Net.is_networked():
		_rpc_sealed.rpc(value)


## Host only: the rattle every player hears when an encounter happens here.
func rattle() -> void:
	_sound.play()
	if Net.is_networked():
		_rpc_rattle.rpc()


func _on_item_used(_player: PlayerCharacter, _item: ItemData, _hand: int) -> void:
	set_sealed(not is_sealed)


func _update_look() -> void:
	_material.albedo_color = SEALED_COLOR if is_sealed else OPEN_COLOR


@rpc("authority", "call_remote", "reliable")
func _rpc_sealed(value: bool) -> void:
	is_sealed = value
	_update_look()


@rpc("authority", "call_remote", "unreliable")
func _rpc_rattle() -> void:
	_sound.play()
