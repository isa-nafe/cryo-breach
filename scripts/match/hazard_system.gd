class_name HazardSystem
extends Node
## Host only. Runs fire, hull breaches, malfunctions and power outages
## (GDD "Ship systems and hazards") and the ship's integrity. The state of
## each zone lives in the Zone itself; this node just ticks the timers.
## Child of the match, in the group "hazard_system".

## Section name -> true while it has power.
var section_powered := {"Fore": true, "Mid": true, "Aft": true}

var _spread_timer := 0.0
var _alarm_timer := 0.0
var _fire_timers: Dictionary = {}
var _breach_time: Dictionary = {}
var _breach_wound_timers: Dictionary = {}
var _air_seconds: Dictionary = {}
var _self_destruct_logged := false


func _ready() -> void:
	add_to_group(&"hazard_system")
	set_physics_process(multiplayer.is_server())
	GameState.ship_state.integrity = Config.tuning.ship_start_integrity


func _physics_process(delta: float) -> void:
	if GameState.phase != GameState.Phase.PLAYING:
		return
	var tuning := Config.tuning
	var integrity_loss := 0.0
	_spread_timer += delta
	var spread_now := _spread_timer >= tuning.fire_spread_interval
	if spread_now:
		_spread_timer = 0.0
	_alarm_timer += delta
	var alarm_now := _alarm_timer >= tuning.alarm_noise_interval
	if alarm_now:
		_alarm_timer = 0.0
	for zone: Zone in GameState.zones.duplicate():
		if zone.is_on_fire:
			integrity_loss += tuning.fire_integrity_per_minute * delta / 60.0
			_tick_fire(zone, delta, spread_now)
		if zone.is_breached:
			integrity_loss += tuning.breach_integrity_per_minute * delta / 60.0
		if alarm_now and zone.has_alarm():
			zone.add_noise(tuning.alarm_noise_amount)
	for player: PlayerCharacter in GameState.get_awake_players():
		_tick_air(player, delta)
	_lose_integrity(integrity_loss)


## Starts something bad. The event director calls this.
func apply_event(kind: EventDirector.Kind) -> void:
	match kind:
		EventDirector.Kind.FIRE:
			var room := _pick_room(func(r: Zone) -> bool: return not r.is_on_fire)
			if room != null:
				start_fire(room)
		EventDirector.Kind.MALFUNCTION:
			var room := _pick_room(func(r: Zone) -> bool: return not r.is_malfunctioning)
			if room != null:
				start_malfunction(room)
		EventDirector.Kind.OUTAGE:
			var powered: Array = []
			for section: String in section_powered:
				if section_powered[section]:
					powered.append(section)
			if not powered.is_empty():
				start_outage(powered.pick_random())
		EventDirector.Kind.BREACH:
			var room := _pick_room(func(r: Zone) -> bool: return not r.is_breached)
			if room != null:
				start_breach(room)


func start_fire(zone: Zone, starter_peer: int = 0) -> void:
	if zone.kind != "Room" or zone.is_on_fire:
		return
	zone.fire_starter_peer = starter_peer
	zone.host_set_state(true, zone.is_breached, zone.is_malfunctioning, zone.is_powered)
	_announce("Fire in %s!" % zone.zone_name)


func start_breach(zone: Zone) -> void:
	if zone.kind != "Room" or zone.is_breached:
		return
	zone.host_set_state(zone.is_on_fire, true, zone.is_malfunctioning, zone.is_powered)
	# The doors of the corridors around the room slam shut.
	for corridor: Zone in zone.neighbours:
		if corridor.door != null:
			corridor.door.set_open(false)
	_announce("Hull breach in %s!" % zone.zone_name)


func start_malfunction(zone: Zone) -> void:
	if zone.kind != "Room" or zone.is_malfunctioning:
		return
	zone.host_set_state(zone.is_on_fire, zone.is_breached, true, zone.is_powered)
	_announce("%s has stopped working." % zone.zone_name)


## A power outage in one section: lights out, locks released.
func start_outage(section: String) -> void:
	set_section_power(section, false)
	for zone: Zone in GameState.zones:
		if zone.power_section == section and zone.door != null:
			zone.door.unlock()
	_announce("Power outage in the %s section!" % section)


## Turns a section's power on or off (the Generator breaker uses it in M4.4).
func set_section_power(section: String, powered: bool) -> void:
	section_powered[section] = powered
	for zone: Zone in GameState.zones:
		if zone.power_section == section:
			zone.host_set_state(zone.is_on_fire, zone.is_breached, zone.is_malfunctioning, powered)


func _tick_fire(zone: Zone, delta: float, spread_now: bool) -> void:
	var tuning := Config.tuning
	zone.fire_seconds += delta
	for alien: Alien in zone.aliens_inside:
		var health := HealthComponent.find_in(alien) if is_instance_valid(alien) else null
		if health != null:
			health.take_damage(tuning.fire_alien_damage_per_second * delta, null)
	for player: PlayerCharacter in zone.players_inside:
		if not is_instance_valid(player) or not player.is_awake():
			continue
		_fire_timers[player] = float(_fire_timers.get(player, 0.0)) + delta
		if _fire_timers[player] >= tuning.fire_wound_interval:
			_fire_timers[player] -= tuning.fire_wound_interval
			player.wounds.add_light()
			player.show_message("You are burning!")
	if spread_now:
		_try_spread(zone)
	if zone.fire_seconds >= tuning.fire_burn_seconds:
		# Burnt out: the fire stops but the room is left broken.
		zone.host_set_state(false, zone.is_breached, true, zone.is_powered)
		_announce("The fire in %s burnt out." % zone.zone_name)


## A fire may jump to another room on the same corridor if its door is open.
func _try_spread(zone: Zone) -> void:
	for corridor: Zone in zone.neighbours:
		if corridor.door != null and not corridor.door.is_open:
			continue
		for other: Zone in corridor.neighbours:
			if other == zone or other.kind != "Room" or other.is_on_fire:
				continue
			if randf() < Config.tuning.fire_spread_chance:
				start_fire(other, zone.fire_starter_peer)


## Breathing: after the grace time in a breached room a player is wounded
## unless an O2 mask has air left. The mask refills in good air.
func _tick_air(player: PlayerCharacter, delta: float) -> void:
	var tuning := Config.tuning
	var zone := player.current_zone
	if zone == null or not zone.is_breached:
		_breach_time.erase(player)
		_breach_wound_timers.erase(player)
		_refill_mask(player, delta)
		return
	_breach_time[player] = float(_breach_time.get(player, 0.0)) + delta
	if _breach_time[player] < tuning.breach_grace_seconds:
		return
	var mask := _find_mask(player, true)
	if mask != null:
		_air_seconds[player] = float(_air_seconds.get(player, 0.0)) + delta
		if _air_seconds[player] >= 1.0:
			_air_seconds[player] -= 1.0
			mask.charges -= 1
			player.inventory.changed.emit()
		return
	_breach_wound_timers[player] = float(_breach_wound_timers.get(player, 0.0)) + delta
	if _breach_wound_timers[player] >= tuning.breach_wound_interval:
		_breach_wound_timers[player] -= tuning.breach_wound_interval
		player.wounds.add_light()
		player.show_message("You cannot breathe!")


func _refill_mask(player: PlayerCharacter, delta: float) -> void:
	var mask := _find_mask(player, false)
	if mask == null or mask.charges >= mask.data.max_charges:
		_air_seconds.erase(player)
		return
	_air_seconds[player] = float(_air_seconds.get(player, 0.0)) + delta
	if _air_seconds[player] >= 1.0:
		_air_seconds[player] -= 1.0
		mask.charges += 1
		player.inventory.changed.emit()


## The player's O2 mask; with `needs_air` only one that still has air.
func _find_mask(player: PlayerCharacter, needs_air: bool) -> ItemStack:
	for stack: ItemStack in player.inventory.get_all_stacks():
		if stack.data.id == &"o2_mask" and (not needs_air or stack.charges > 0):
			return stack
	return null


func _lose_integrity(amount: float) -> void:
	var ship := GameState.ship_state
	if amount <= 0.0 or ship.destroyed:
		return
	ship.integrity = maxf(ship.integrity - amount, 0.0)
	if ship.integrity < Config.tuning.self_destruct_auto_integrity and not _self_destruct_logged:
		_self_destruct_logged = true
		print("Integrity below %d: the self-destruct would arm now (M5.4)" % ship.integrity)
	if ship.integrity <= 0.0:
		ship.destroyed = true
		GameState.end_match(&"destroyed")


func _pick_room(filter: Callable) -> Zone:
	var rooms: Array[Zone] = []
	for zone: Zone in GameState.zones:
		if zone.kind == "Room" and filter.call(zone):
			rooms.append(zone)
	if rooms.is_empty():
		return null
	return rooms.pick_random()


## Tells every awake player what happened.
func _announce(text: String) -> void:
	for player: PlayerCharacter in GameState.get_awake_players():
		player.show_message(text)
