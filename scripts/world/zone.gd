class_name Zone
extends Area3D
## A room or a corridor segment.
##
## The design doc makes everything room-based: noise, fire, hull breaches,
## power and vents all belong to a zone, and explosions hit everything inside
## one. For now a zone only tracks its noise meter and who is inside.
##
## Setup: give the Area3D a CollisionShape3D that fills the room. Keep
## collision_layer at 0 and collision_mask on "players" and "aliens".

## Emitted when the noise meter changes.
signal noise_changed(value: float)
## Emitted on every machine when fire, breach, malfunction or power changes.
signal hazard_changed

## Name shown to players and in the debug HUD.
@export var zone_name: String = "Unnamed zone"
## Rooms and corridor segments behave slightly differently later
## (fires and breaches only happen in rooms).
@export_enum("Room", "Corridor") var kind: String = "Room"
## Which power section this zone belongs to.
@export_enum("Fore", "Mid", "Aft") var power_section: String = "Fore"

## Current noise, from 0 to Config.tuning.noise_max.
var noise: float = 0.0

## Slot id from ShipLayoutData.SLOTS, or a link id for a corridor.
var slot_id: StringName = &""
## What kind of room this is, or null for a corridor segment.
var room_type: RoomType = null
## The door between this room and the corridor (null for corridor segments).
var door: Door = null
## The air vent aliens use in this zone.
var vent: Vent = null
## True while this zone burns.
var is_on_fire := false
## True while the hull is open to space (rooms only).
var is_breached := false
## True while the room's stations do not work.
var is_malfunctioning := false
## False during a power outage in this zone's section.
var is_powered := true
## Host only: seconds this fire has burned, and who started it (0 = nobody).
var fire_seconds := 0.0
var fire_starter_peer := 0
## The lights of this zone and their normal colours.
var lights: Array[OmniLight3D] = []
## Zones reachable through one door or along the corridor (and by vent).
var neighbours: Array[Zone] = []
## Players currently inside.
var players_inside: Array[PlayerCharacter] = []
## Aliens currently inside.
var aliens_inside: Array[Alien] = []

var _drain_timer := 0.0
var _light_colors: Array[Color] = []
var _alarm_time := 0.0


func _ready() -> void:
	set_process(false)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _physics_process(delta: float) -> void:
	if noise <= 0.0:
		_drain_timer = 0.0
		return
	_drain_timer += delta
	var interval := Config.tuning.noise_drain_interval
	if _drain_timer >= interval:
		_drain_timer -= interval
		set_noise(noise - 1.0)


## True while a room alarm flashes here (fire or breach).
func has_alarm() -> bool:
	return is_on_fire or is_breached


## Builder: remembers a light of this zone so hazards can dim and tint it.
func add_light(light: OmniLight3D) -> void:
	lights.append(light)
	_light_colors.append(light.light_color)


## Host only: sets the whole hazard state and tells every machine.
func host_set_state(fire: bool, breach: bool, malfunction: bool, powered: bool) -> void:
	if fire and not is_on_fire:
		fire_seconds = 0.0
	_apply_state(fire, breach, malfunction, powered)
	if Net.is_networked():
		_rpc_state.rpc(fire, breach, malfunction, powered)


## Host only: the fire is out.
func host_extinguish() -> void:
	host_set_state(false, is_breached, is_malfunctioning, is_powered)


## Host only: the breach is sealed.
func host_seal_breach() -> void:
	host_set_state(is_on_fire, false, is_malfunctioning, is_powered)


## Host only: the room works again.
func host_repair() -> void:
	host_set_state(is_on_fire, is_breached, false, is_powered)


func _apply_state(fire: bool, breach: bool, malfunction: bool, powered: bool) -> void:
	is_on_fire = fire
	is_breached = breach
	is_malfunctioning = malfunction
	is_powered = powered
	for i in lights.size():
		lights[i].visible = powered
		lights[i].light_color = _light_colors[i]
	set_process(has_alarm())
	hazard_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _rpc_state(fire: bool, breach: bool, malfunction: bool, powered: bool) -> void:
	_apply_state(fire, breach, malfunction, powered)


## The room alarm: the lights pulse orange for a fire, red for a breach.
func _process(delta: float) -> void:
	_alarm_time += delta
	var pulse := 0.5 + 0.5 * sin(_alarm_time * 5.0)
	var tint := Color(1.0, 0.45, 0.1) if is_on_fire else Color(1.0, 0.1, 0.1)
	for i in lights.size():
		lights[i].light_color = _light_colors[i].lerp(tint, pulse)


## Adds noise to this zone (it never goes above the maximum).
func add_noise(amount: float) -> void:
	set_noise(noise + amount)


func set_noise(value: float) -> void:
	var clamped := clampf(value, 0.0, Config.tuning.noise_max)
	if is_equal_approx(clamped, noise):
		return
	noise = clamped
	noise_changed.emit(noise)


## How many awake players are inside (used by the noise director later).
func get_awake_player_count() -> int:
	var count := 0
	for player: PlayerCharacter in players_inside:
		if is_instance_valid(player) and player.is_awake():
			count += 1
	return count


func _on_body_entered(body: Node3D) -> void:
	var player := body as PlayerCharacter
	if player:
		players_inside.append(player)
		player.enter_zone(self)
	var alien := body as Alien
	if alien:
		aliens_inside.append(alien)
		alien.enter_zone(self)


func _on_body_exited(body: Node3D) -> void:
	var player := body as PlayerCharacter
	if player:
		players_inside.erase(player)
		player.exit_zone(self)
	var alien := body as Alien
	if alien:
		aliens_inside.erase(alien)
		alien.exit_zone(self)
