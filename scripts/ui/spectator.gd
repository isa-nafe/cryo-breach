class_name Spectator
extends Node
## What a player sees once their character is no longer walking the ship
## (dead or escaped): the view through another awake player's eyes. Left mouse
## moves to the next player. When nobody is left awake, a fixed view of the
## Cryo Bay shows until the end screen.
##
## The match adds one on the local machine; call `setup` before adding it.

var _target: PlayerCharacter = null
var _free_camera: Camera3D
var _free_view_at := Vector3.ZERO
var _label: Label


## `free_view_at` is the floor point the "nobody left" view looks at.
func setup(free_view_at: Vector3) -> void:
	_free_view_at = free_view_at


func _ready() -> void:
	var tuning := Config.tuning
	var layer := CanvasLayer.new()
	add_child(layer)
	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layer.add_child(_label)
	_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_label.offset_top = tuning.spectator_label_offset
	_free_camera = Camera3D.new()
	add_child(_free_camera)
	var back := Vector3(0.0, tuning.spectator_free_height, tuning.spectator_free_back)
	_free_camera.global_position = _free_view_at + back
	_free_camera.look_at(_free_view_at)
	_next()


func _process(_delta: float) -> void:
	if _target != null and (not is_instance_valid(_target) or not _target.is_awake()):
		_next()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("fire"):
		_next()


## Moves to the next awake player, or to the free view if there is none.
func _next() -> void:
	var awake := GameState.get_awake_players()
	if awake.is_empty():
		_set_target(null)
		return
	var index := awake.find(_target)
	_set_target(awake[(index + 1) % awake.size()])


func _set_target(player: PlayerCharacter) -> void:
	if _target != null and is_instance_valid(_target):
		_target.set_body_visible(true)
	_target = player
	if player == null:
		_free_camera.make_current()
		_label.text = "Nobody is left awake."
		return
	# Hide the body so it does not block the view from inside it.
	player.set_body_visible(false)
	player.camera.make_current()
	var player_name := Net.get_player_name(player.peer_id)
	_label.text = "Watching %s  |  Left mouse: next player" % player_name
