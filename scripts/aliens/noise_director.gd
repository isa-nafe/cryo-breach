class_name NoiseDirector
extends Node
## Turns noise into encounters (GDD "What triggers an encounter"). Host only.
##
## - A zone that reaches the maximum noise triggers at once.
## - Every roll interval, each zone with an awake player in it rolls:
##   chance = noise x chance-per-point.
## - After an encounter the zone cannot trigger for a while, and the whole
##   ship has a shorter cooldown.

## Emitted after an encounter. `token` is an alien id, AlienPool.BLANK, or
## &"" when the active cap stopped the pull.
signal encounter(zone: Zone, token: StringName)

## The hidden pool.
var pool := AlienPool.new()

var _roll_timer := 0.0
var _ship_cooldown := 0.0
var _zone_cooldowns: Dictionary = {}
var _spawn_alien: Callable


## `spawn_alien` is called as spawn_alien(alien_id: StringName, zone: Zone) and
## returns false if the alien could not come out (every vent sealed).
func setup(player_count: int, spawn_alien: Callable) -> void:
	pool.setup(player_count)
	_spawn_alien = spawn_alien
	add_to_group(&"noise_director")


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server() or GameState.phase != GameState.Phase.PLAYING:
		return
	if not GameState.is_grace_over():
		return
	_ship_cooldown = maxf(_ship_cooldown - delta, 0.0)
	for zone: Zone in _zone_cooldowns:
		_zone_cooldowns[zone] = maxf(_zone_cooldowns[zone] - delta, 0.0)
	for zone: Zone in GameState.zones:
		if zone.noise >= Config.tuning.noise_max and _can_trigger(zone):
			_trigger(zone)
	_roll_timer += delta
	if _roll_timer >= Config.tuning.encounter_roll_interval:
		_roll_timer -= Config.tuning.encounter_roll_interval
		_roll_all()


## Debug key F10: an encounter in this zone now, whatever the cooldowns say.
func force_encounter(zone: Zone) -> void:
	_trigger(zone)


## Seconds before any zone can trigger again.
func get_ship_cooldown() -> float:
	return _ship_cooldown


## Seconds before this zone can trigger again.
func get_zone_cooldown(zone: Zone) -> float:
	return _zone_cooldowns.get(zone, 0.0)


func _roll_all() -> void:
	for zone: Zone in GameState.zones:
		if zone.get_awake_player_count() == 0:
			continue
		var chance := zone.noise * Config.tuning.encounter_chance_per_noise
		if randf() < chance and _can_trigger(zone):
			_trigger(zone)


func _can_trigger(zone: Zone) -> bool:
	return _ship_cooldown <= 0.0 and _zone_cooldowns.get(zone, 0.0) <= 0.0


func _trigger(zone: Zone) -> void:
	var tuning := Config.tuning
	_ship_cooldown = tuning.encounter_ship_cooldown
	_zone_cooldowns[zone] = tuning.encounter_zone_cooldown
	var active := get_tree().get_nodes_in_group(&"aliens")
	var cap := maxi(GameState.get_awake_players().size(), tuning.active_alien_minimum_cap)
	if active.size() >= cap:
		# At the cap nothing is pulled; the nearest alien comes instead.
		zone.set_noise(tuning.noise_after_encounter)
		_send_nearest(active, zone)
		encounter.emit(zone, &"")
		return
	var token := pool.pull()
	if token != AlienPool.BLANK and not _spawn_alien.call(token, zone):
		# Every vent that could be used is sealed: the pull counts as a Blank.
		pool.return_alien(token)
		token = AlienPool.BLANK
	if token == AlienPool.BLANK:
		zone.set_noise(floorf(zone.noise * tuning.blank_noise_multiplier))
		if zone.vent != null:
			zone.vent.rattle()
	else:
		zone.set_noise(tuning.noise_after_encounter)
	encounter.emit(zone, token)


func _send_nearest(active: Array[Node], zone: Zone) -> void:
	var nearest: Alien = null
	var nearest_distance := INF
	for node: Node in active:
		var alien := node as Alien
		if alien == null:
			continue
		var distance := alien.global_position.distance_to(zone.global_position)
		if distance < nearest_distance:
			nearest = alien
			nearest_distance = distance
	if nearest:
		nearest.go_to_zone(zone)
