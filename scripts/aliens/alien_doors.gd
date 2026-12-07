class_name AlienDoors
extends RefCounted
## How one alien deals with closed doors: open them, break locks and welds if
## its type can (`lock_break_seconds`, `weld_break_seconds`), or be stopped.
## Each alien owns one of these.

enum Result { CLEAR, BREAKING, BLOCKED }

var _door: Door = null
var _progress := 0.0
var _bang_timer := 0.0


## Call every physics frame while the alien walks somewhere.
func update(alien: Alien, delta: float) -> Result:
	var door := _find_closed_door(alien)
	if door == null:
		_door = null
		return Result.CLEAR
	if door.let_alien_through(alien):
		_door = null
		return Result.CLEAR
	var seconds := alien.data.weld_break_seconds if door.is_welded else alien.data.lock_break_seconds
	if seconds < 0.0:
		return Result.BLOCKED
	if door != _door:
		_door = door
		_progress = 0.0
		_bang_timer = 0.0
	_progress += delta
	_bang_timer -= delta
	if _bang_timer <= 0.0:
		_bang_timer = Config.tuning.door_bang_interval
		door.bang()
	if _progress >= seconds:
		_door = null
		door.host_break_open()
		return Result.CLEAR
	return Result.BREAKING


func _find_closed_door(alien: Alien) -> Door:
	var reach := Config.tuning.alien_door_reach
	var best: Door = null
	var best_distance := reach
	for node: Node in alien.get_tree().get_nodes_in_group(&"doors"):
		var door := node as Door
		if door == null or door.is_open:
			continue
		var offset := door.global_position - alien.global_position
		offset.y = 0.0
		if offset.length() <= best_distance:
			best = door
			best_distance = offset.length()
	return best
