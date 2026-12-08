extends CanvasLayer
## Developer overlay: what the player is doing and how loud their zone is.
## Toggle it with F3.

## The PlayerCharacter to report on.
@export var player_path: NodePath

var _player: PlayerCharacter
var _overview: OverviewCamera
var _test_alien_index := 0

@onready var _info: Label = $Info


func _ready() -> void:
	_player = get_node_or_null(player_path) as PlayerCharacter
	if _player == null:
		push_warning("DebugHUD: no PlayerCharacter at %s" % player_path)


func _unhandled_input(event: InputEvent) -> void:
	_debug_keys(event)
	if event.is_action_pressed("toggle_debug"):
		_info.visible = not _info.visible


func _process(_delta: float) -> void:
	if not _info.visible or _player == null:
		return

	var speed := Vector2(_player.velocity.x, _player.velocity.z).length()
	var zone_text := "none"
	var zone := _player.current_zone
	if zone:
		zone_text = "%s (%s, %s section)  noise %.0f / %.0f" % [
			zone.zone_name, zone.kind, zone.power_section,
			zone.noise, Config.tuning.noise_max,
		]
	var lamp_text := "on" if _player.lamp.visible else "off"

	var lines := PackedStringArray([
		"FPS    %d" % Engine.get_frames_per_second(),
		"State  %s" % _player.get_state_name(),
		"Speed  %.1f m/s" % speed,
		"Zone   %s" % zone_text,
		"Lamp   %s" % lamp_text,
		"Scene  %s" % str(get_tree().current_scene.get(&"status")),
	])
	lines.append_array(_get_director_lines())
	lines.append_array(PackedStringArray([
		"",
		"Left mouse FIRE | Shift+W sprint (1 noise per 3 s) | WASD move | Ctrl or C crouch | Space jump",
		"F4 top-down ship view | F8 lock the door you look at",
		"F5 light wound | F6 serious wound | F7 heal light",
		"F9 +5 noise here | F10 force an encounter here (host only)",
		"F11 spawn the next alien type in front of you (host only)",
		"F lamp | F3 hide this | Esc free the mouse, click to resume",
	]))
	_info.text = "\n".join(lines)


func _get_director() -> NoiseDirector:
	return get_tree().get_first_node_in_group(&"noise_director") as NoiseDirector


## Host only: the hidden pool and the encounter cooldowns.
func _get_director_lines() -> PackedStringArray:
	var director := _get_director()
	var lines := PackedStringArray()
	if director == null:
		return lines
	var pool_parts := PackedStringArray()
	var counts := director.pool.get_counts()
	for token: StringName in counts:
		pool_parts.append("%s %d" % [token, counts[token]])
	lines.append("Pool   %s" % "  ".join(pool_parts))
	var active := get_tree().get_nodes_in_group(&"aliens").size()
	var zone_cooldown := 0.0
	if _player.current_zone != null:
		zone_cooldown = director.get_zone_cooldown(_player.current_zone)
	lines.append(
		"Aliens %d active | ship cooldown %.0f s | this zone %.0f s"
		% [active, director.get_ship_cooldown(), zone_cooldown]
	)
	lines.append(
		"Ship integrity %.1f | shift+F5 fire, F6 breach, F7 malfunction, F8 outage, F9 power"
		% GameState.ship_state.integrity
	)
	return lines


## Debug only (remove in Phase 6): test wounds before aliens exist.
func _debug_keys(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or _player == null:
		return
	# The wound and door keys change the game, so only the host may use them.
	if not multiplayer.is_server() and key.physical_keycode != KEY_F4:
		return
	if key.shift_pressed:
		_hazard_keys(key.physical_keycode)
		return
	match key.physical_keycode:
		KEY_F5:
			_player.wounds.add_light()
		KEY_F6:
			_player.wounds.add_serious()
		KEY_F7:
			_player.wounds.heal_light()
		KEY_F4:
			_toggle_overview()
		KEY_F9:
			if _player.current_zone != null:
				_player.current_zone.add_noise(Config.tuning.debug_noise_amount)
		KEY_F10:
			var director := _get_director()
			if director != null and _player.current_zone != null:
				director.force_encounter(_player.current_zone)
		KEY_F11:
			_spawn_test_alien()
		KEY_F8:
			var door := _player.interactor.focused as Door
			if door:
				door.lock(Config.tuning.door_lock_seconds)


## Debug only: Shift+F5 fire, Shift+F6 breach, Shift+F7 malfunction and
## Shift+F8 power outage in the player's room (the outage in its section);
## Shift+F9 restores the section's power.
func _hazard_keys(code: Key) -> void:
	var hazards := get_tree().get_first_node_in_group(&"hazard_system") as HazardSystem
	var zone := _player.current_zone
	if hazards == null or zone == null:
		return
	match code:
		KEY_F5:
			hazards.start_fire(zone, _player.peer_id)
		KEY_F6:
			hazards.start_breach(zone)
		KEY_F7:
			hazards.start_malfunction(zone)
		KEY_F8:
			hazards.start_outage(zone.power_section)
		KEY_F9:
			hazards.set_section_power(zone.power_section, true)


## Debug only: F11 puts the next alien type (Crawler, Larva, Adult, Breeder,
## Queen, then round again) four metres in front of the player.
func _spawn_test_alien() -> void:
	var ids: Array[StringName] = [&"crawler", &"larva", &"adult", &"breeder", &"queen"]
	var id := ids[_test_alien_index % ids.size()]
	_test_alien_index += 1
	var match_node := get_tree().current_scene
	if not match_node.has_method(&"spawn_alien"):
		return
	var ahead := -_player.global_basis.z
	var at := _player.global_position + ahead * 4.0 + Vector3.UP * 0.2
	match_node.call(&"spawn_alien", id, at)


## Debug only: a camera high above the ship with the ceilings hidden, so you
## can see the whole layout. Press F4 again to go back.
func _toggle_overview() -> void:
	if _overview == null:
		_overview = OverviewCamera.new()
		get_tree().current_scene.add_child(_overview)
	if _overview.is_overview_on():
		_overview.set_active(false)
		_player.camera.make_current()
	else:
		_overview.set_active(true)
