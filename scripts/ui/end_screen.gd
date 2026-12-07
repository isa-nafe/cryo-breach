extends CanvasLayer
## Shown when the match ends. Pauses the game; press R to play again (in a
## network game R goes back to the menu).
## Scene: CanvasLayer (process mode "Always") with Labels "Title", "Details"
## and "Hint". Phase 5 (M5.5) adds every player's objective.

## Titles by why the match ended, for a player who was still aboard.
const TITLES := {
	&"jump": "Left behind at the jump",
	&"destroyed": "The ship was destroyed",
	&"nobody_awake": "Nobody was left awake",
}

## How each player's match ended, by PlayerCharacter.Fate.
const FATE_NAMES := {
	PlayerCharacter.Fate.AWAKE: "Still aboard",
	PlayerCharacter.Fate.DEAD: "Dead",
	PlayerCharacter.Fate.SLEEPING: "Asleep",
	PlayerCharacter.Fate.ESCAPED: "Escaped",
}

@onready var _title: Label = $Title
@onready var _details: Label = $Details


## Fills in the screen and pauses the game. `results` holds one
## {"name", "fate"} per player; `local_fate` is this player's.
func show_result(
	reason: StringName, local_fate: int, clock_text: String, kills: int, results: Array
) -> void:
	if local_fate == PlayerCharacter.Fate.ESCAPED:
		_title.text = "You escaped"
	elif local_fate == PlayerCharacter.Fate.DEAD:
		_title.text = "You died"
	else:
		_title.text = TITLES.get(reason, "Match over")
	var lines := PackedStringArray(["Time  %s" % clock_text, "Aliens killed  %d" % kills, ""])
	for entry: Dictionary in results:
		var fate_text: String = FATE_NAMES.get(int(entry["fate"]), "?")
		lines.append("%s  %s  (%d kills)" % [entry["name"], fate_text, int(entry["kills"])])
	_details.text = "\n".join(lines)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("restart"):
		get_tree().paused = false
		if Net.is_networked():
			Net.leave()
		else:
			get_tree().reload_current_scene()
