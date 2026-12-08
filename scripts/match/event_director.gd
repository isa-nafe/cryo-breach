class_name EventDirector
extends Node
## Random ship events from 5:00, every 3-5 minutes (GDD "Random events").
## Host only. `HazardSystem` applies them.

## Emitted when an event should happen.
signal event_rolled(kind: Kind)

enum Kind { FIRE, MALFUNCTION, OUTAGE, BREACH }

var _timer := 0.0


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server() or GameState.phase != GameState.Phase.PLAYING:
		return
	if GameState.clock < Config.tuning.first_event_time:
		return
	_timer -= delta
	if _timer > 0.0:
		return
	var tuning := Config.tuning
	_timer = randf_range(tuning.event_interval_min, tuning.event_interval_max)
	event_rolled.emit(_pick_kind())


func _pick_kind() -> Kind:
	var tuning := Config.tuning
	var roll := randf()
	if roll < tuning.event_fire_chance:
		return Kind.FIRE
	roll -= tuning.event_fire_chance
	if roll < tuning.event_malfunction_chance:
		return Kind.MALFUNCTION
	roll -= tuning.event_malfunction_chance
	if roll < tuning.event_outage_chance:
		return Kind.OUTAGE
	return Kind.BREACH
