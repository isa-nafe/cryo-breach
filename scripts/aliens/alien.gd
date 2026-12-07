class_name Alien
extends CharacterBody3D
## An active alien. Runs only on the host; clients see its synced position.
##
## One class for every type: the numbers come from `data` (an AlienData).
## Stand still, walk to loud noises, chase a player it senses (sight, or
## footsteps for the Adult, Breeder and Queen), attack in reach, latch on (Larva),
## flee into a vent, crawl through vents, break locked and welded doors.
## Senses are in `AlienSenses`, door handling in `AlienDoors`.
## Scene: CharacterBody3D on the "aliens" layer with children
## "CollisionShape3D", "NavigationAgent3D" and "HealthComponent".

## Emitted when this alien is killed. `killer` dealt the last damage.
signal died(alien: Alien, killer: Node)
## Emitted when this alien escaped into a vent (its token goes back in the pool).
signal fled(alien: Alien)
## Emitted when this alien's attack gives a player contamination cards (M5.2
## decides what that means).
signal contamination_dealt(player: PlayerCharacter, count: int)

enum State { IDLE, INVESTIGATE, CHASE, DEAD, FLEE, VENTING, LATCH }

## This alien's numbers.
@export var data: AlienData

var state: State = State.IDLE
## The player being chased, or null.
var target: PlayerCharacter = null
## The room or corridor segment this alien is standing in (or null).
var current_zone: Zone = null

var _zones: Array[Zone] = []
var _goal_zone: Zone = null
var _flee_vent: Vent = null
var _heard_position := Vector3.ZERO
var _latched_to: PlayerCharacter = null
var _latch_time := 0.0
var _flee_rolled := false
var _stun_left := 0.0
var _think_timer := 0.0
var _attack_cooldown := 0.0
var _repath_timer := 0.0
var _lost_sight_timer := 0.0
var _doors := AlienDoors.new()

@onready var health: HealthComponent = $HealthComponent
@onready var _agent: NavigationAgent3D = $NavigationAgent3D
@onready var _collider: CollisionShape3D = $CollisionShape3D


func _ready() -> void:
	# Only the host thinks; clients get the position and turn from a synchronizer.
	set_physics_process(multiplayer.is_server())
	add_to_group(&"aliens")
	health.max_health = data.max_health
	health.revive()
	health.died.connect(_on_health_died)
	health.damaged.connect(_on_damaged)


func _physics_process(delta: float) -> void:
	if state == State.DEAD or state == State.VENTING:
		return
	_attack_cooldown = maxf(_attack_cooldown - delta, 0.0)
	if _stun_left > 0.0:
		_stun_left -= delta
		_steer(0.0, delta)
		move_and_slide()
		return
	if state == State.FLEE:
		_flee_step(delta)
		return
	if state == State.LATCH:
		_latch_step(delta)
		return
	_update_target(delta)
	var speed := 0.0
	match state:
		State.CHASE:
			_repath_to(_chase_position(), delta)
			speed = _get_chase_speed()
			_try_attack()
		State.INVESTIGATE:
			speed = data.move_speed
			if _navigation_ready() and _agent.is_navigation_finished():
				state = State.IDLE
		State.IDLE:
			_think(delta)
	if _handle_doors(delta):
		speed = 0.0
	if state == State.VENTING or state == State.LATCH:
		return
	_steer(speed, delta)
	move_and_slide()


## Called through the "aliens" group whenever a player makes noise.
func hear_noise(noise_position: Vector3, amount: float) -> void:
	if state == State.DEAD or state == State.CHASE:
		return
	if amount < Config.tuning.loud_noise_threshold:
		return
	if global_position.distance_to(noise_position) > data.hearing_range:
		return
	go_to(noise_position)


## Sends the alien to a place (noise, encounter zone).
func go_to(place: Vector3) -> void:
	var busy := state == State.CHASE or state == State.VENTING or state == State.FLEE
	if state == State.DEAD or state == State.LATCH or busy:
		return
	_goal_zone = null
	_agent.target_position = place
	state = State.INVESTIGATE


## Sends the alien to a zone. If a door blocks the way it may use a vent.
func go_to_zone(zone: Zone) -> void:
	go_to(zone.global_position)
	if state == State.INVESTIGATE:
		_goal_zone = zone


## Called by a Zone when this alien walks into it.
func enter_zone(zone: Zone) -> void:
	if zone not in _zones:
		_zones.append(zone)
	current_zone = zone


## Called by a Zone when this alien walks out of it.
func exit_zone(zone: Zone) -> void:
	_zones.erase(zone)
	current_zone = null if _zones.is_empty() else _zones.back()


## Host only: run for the nearest usable vent and escape into it. The alien
## goes back into the pool, healed (GDD "Fled").
func flee() -> void:
	if state == State.DEAD or state == State.FLEE or state == State.VENTING:
		return
	_flee_vent = _find_nearest_vent()
	if _flee_vent == null:
		return
	_end_latch()
	target = null
	state = State.FLEE
	_agent.target_position = _flee_vent.global_position


## Host only: freezes the alien for a while (stun baton), unless it is immune.
func stun(seconds: float) -> void:
	if data.stun_immune:
		return
	_stun_left = maxf(_stun_left, seconds)


## Host only: crawls through a vent to another vent. The alien is hidden and
## cannot be hit while it travels.
func travel_by_vent(destination: Vent) -> void:
	if state == State.DEAD or state == State.VENTING:
		return
	target = null
	state = State.VENTING
	velocity = Vector3.ZERO
	_set_hidden(true)
	await get_tree().create_timer(Config.tuning.vent_travel_seconds).timeout
	if state == State.DEAD:
		return
	if destination.is_sealed and data.weld_break_seconds >= 0.0:
		destination.set_sealed(false)
	global_position = destination.global_position + Vector3.UP * 0.1
	_set_hidden(false)
	state = State.IDLE


## True if this alien can climb through this vent right now.
func can_use_vent(vent: Vent) -> bool:
	return vent != null and (not vent.is_sealed or data.weld_break_seconds >= 0.0)


## Closed doors: opens them, breaks locks and welds if this type can, or gives
## up. Returns true while the alien is busy breaking one (it stands still).
func _handle_doors(delta: float) -> bool:
	if state != State.CHASE and state != State.INVESTIGATE and state != State.FLEE:
		return false
	match _doors.update(self, delta):
		AlienDoors.Result.BLOCKED:
			target = null
			state = State.IDLE
			_bypass_door()
		AlienDoors.Result.BREAKING:
			return true
	return false


func _update_target(delta: float) -> void:
	if target != null and (not is_instance_valid(target) or not target.is_awake()):
		target = null
		state = State.IDLE
	var sensed := AlienSenses.find_visible_player(self)
	if sensed == null:
		sensed = AlienSenses.find_heard_player(self)
	if sensed != null:
		target = sensed
		_heard_position = sensed.global_position
		state = State.CHASE
		_lost_sight_timer = 0.0
	elif state == State.CHASE:
		_lost_sight_timer += delta
		if _lost_sight_timer >= Config.tuning.alien_lose_target_seconds:
			# Give up the chase but check where the player was last.
			var last_place := _chase_position()
			target = null
			state = State.IDLE
			go_to(last_place)


## Where a chasing alien runs to: the player if it sees them, otherwise the
## place it last heard them.
func _chase_position() -> Vector3:
	if target == null:
		return global_position
	if data.sight_range <= 0.0:
		return _heard_position
	return target.global_position


## Walking speed while chasing; the Adult charges when the sound is close.
func _get_chase_speed() -> float:
	var distance := global_position.distance_to(_chase_position())
	if distance <= data.attack_range * 0.8:
		return 0.0
	if data.charge_speed > 0.0 and distance <= data.charge_range:
		return data.charge_speed
	return data.move_speed


func _try_attack() -> void:
	if _attack_cooldown > 0.0:
		return
	var victim := _find_victim()
	if victim == null:
		return
	if data.latch_seconds > 0.0:
		_start_latch(victim)
		return
	_attack_cooldown = data.attack_interval
	var wounded := data.light_wounds_per_hit > 0 or data.serious_wounds_per_hit > 0
	if data.light_wounds_per_hit > 0:
		victim.wounds.add_light(data.light_wounds_per_hit)
	if data.serious_wounds_per_hit > 0:
		victim.wounds.add_serious(data.serious_wounds_per_hit)
	if data.knockdown_seconds > 0.0:
		victim.knock_down(data.knockdown_seconds)
	if wounded and data.contamination_per_hit > 0:
		contamination_dealt.emit(victim, data.contamination_per_hit)


## Who the attack lands on: the chased player if in reach. A blind alien hits
## whoever is in reach when it arrives.
func _find_victim() -> PlayerCharacter:
	if target != null and global_position.distance_to(target.global_position) <= data.attack_range:
		return target
	if data.sight_range > 0.0:
		return null
	var best: PlayerCharacter = null
	var best_distance := data.attack_range
	for node: Node in get_tree().get_nodes_in_group(&"players"):
		var player := node as PlayerCharacter
		if player == null or not player.is_awake():
			continue
		var distance := global_position.distance_to(player.global_position)
		if distance <= best_distance:
			best = player
			best_distance = distance
	return best


## Asks for a new path at most a few times per second (paths are costly).
func _repath_to(place: Vector3, delta: float) -> void:
	_repath_timer -= delta
	if _repath_timer > 0.0:
		return
	_repath_timer = Config.tuning.alien_repath_interval
	_agent.target_position = place


func _steer(speed: float, delta: float) -> void:
	if not is_on_floor():
		velocity += get_gravity() * delta
	var direction := Vector3.ZERO
	if speed > 0.0 and _navigation_ready() and not _agent.is_navigation_finished():
		direction = _agent.get_next_path_position() - global_position
		direction.y = 0.0
		direction = direction.normalized()
	elif state == State.CHASE:
		# In reach: stand still but keep facing what it chases.
		direction = _chase_position() - global_position
		direction.y = 0.0
		direction = direction.normalized()
	velocity.x = direction.x * speed
	velocity.z = direction.z * speed
	if direction != Vector3.ZERO:
		var yaw := atan2(-direction.x, -direction.z)
		var weight := clampf(Config.tuning.alien_turn_speed * delta, 0.0, 1.0)
		rotation.y = lerp_angle(rotation.y, yaw, weight)


## False until the navigation map has been built at least once.
func _navigation_ready() -> bool:
	return NavigationServer3D.map_get_iteration_id(_agent.get_navigation_map()) != 0


## Idle: head for the loudest place within two steps, else maybe wander.
func _think(delta: float) -> void:
	_think_timer -= delta
	if _think_timer > 0.0 or current_zone == null:
		return
	_think_timer = Config.tuning.alien_think_interval
	var loudest := _find_loudest_zone()
	if loudest != null:
		go_to_zone(loudest)
		return
	if randf() < Config.tuning.alien_wander_chance:
		var options := _get_vent_neighbours()
		if not options.is_empty():
			travel_by_vent(options.pick_random().vent)


## The noisiest zone among the neighbours and their neighbours (not on fire).
func _find_loudest_zone() -> Zone:
	var best: Zone = null
	var best_noise := 0.0
	var candidates: Array[Zone] = []
	for near: Zone in current_zone.neighbours:
		candidates.append(near)
		candidates.append_array(near.neighbours)
	for zone: Zone in candidates:
		if zone == current_zone or zone.is_on_fire:
			continue
		if zone.noise > best_noise:
			best = zone
			best_noise = zone.noise
	return best


## Neighbouring zones with a vent this alien can use and no fire.
func _get_vent_neighbours() -> Array[Zone]:
	var options: Array[Zone] = []
	if current_zone == null or not can_use_vent(current_zone.vent):
		return options
	for zone: Zone in current_zone.neighbours:
		if not zone.is_on_fire and can_use_vent(zone.vent):
			options.append(zone)
	return options


## A door stopped the alien: crawl through a vent toward where it wanted to go.
func _bypass_door() -> void:
	if _goal_zone == null:
		return
	var best: Zone = null
	var best_distance := global_position.distance_to(_goal_zone.global_position)
	for zone: Zone in _get_vent_neighbours():
		var distance := zone.global_position.distance_to(_goal_zone.global_position)
		if distance < best_distance:
			best = zone
			best_distance = distance
	if best != null:
		travel_by_vent(best.vent)


func _find_nearest_vent() -> Vent:
	var best: Vent = null
	var best_distance := INF
	for node: Node in get_tree().get_nodes_in_group(&"vents"):
		var vent := node as Vent
		if vent == null or not can_use_vent(vent):
			continue
		var distance := global_position.distance_to(vent.global_position)
		if distance < best_distance:
			best = vent
			best_distance = distance
	return best


func _flee_step(delta: float) -> void:
	if _flee_vent == null or not is_instance_valid(_flee_vent):
		state = State.IDLE
		return
	var breaking := _handle_doors(delta)
	_steer(0.0 if breaking else data.move_speed, delta)
	move_and_slide()
	var flat := _flee_vent.global_position - global_position
	flat.y = 0.0
	if flat.length() <= Config.tuning.vent_use_distance:
		state = State.DEAD
		remove_from_group(&"aliens")
		fled.emit(self)
		queue_free()


## The Larva clings to the player's face for a few seconds, then flees.
func _start_latch(victim: PlayerCharacter) -> void:
	target = victim
	_latched_to = victim
	_latch_time = 0.0
	state = State.LATCH
	velocity = Vector3.ZERO
	_set_player_ignored(victim, true)


func _latch_step(delta: float) -> void:
	if _latched_to == null or not is_instance_valid(_latched_to) or not _latched_to.is_awake():
		_end_latch()
		flee()
		return
	_latch_time += delta
	var tuning := Config.tuning
	var head := _latched_to.head
	var local_offset := Vector3(0.0, -tuning.latch_down_offset, -tuning.latch_forward_offset)
	var offset := head.global_basis * local_offset
	global_position = head.global_position + offset
	rotation.y = _latched_to.rotation.y + PI
	if _latch_time >= data.latch_seconds:
		contamination_dealt.emit(_latched_to, data.contamination_per_hit)
		_end_latch()
		flee()


func _end_latch() -> void:
	if _latched_to == null:
		return
	if is_instance_valid(_latched_to):
		_set_player_ignored(_latched_to, false)
	_latched_to = null
	if state == State.LATCH:
		state = State.IDLE


## A latched alien sits right in front of the player's face, so the player's
## body must not collide with it. Every machine that moves the player needs
## to know.
func _set_player_ignored(player: PlayerCharacter, ignored: bool) -> void:
	_apply_ignore(player, ignored)
	if Net.is_networked() and not player.is_local() and player.peer_id in multiplayer.get_peers():
		_rpc_ignore_player.rpc_id(player.peer_id, player.get_path(), ignored)


func _apply_ignore(player: PlayerCharacter, ignored: bool) -> void:
	if ignored:
		player.add_collision_exception_with(self)
	else:
		player.remove_collision_exception_with(self)


@rpc("authority", "call_remote", "reliable")
func _rpc_ignore_player(player_path: NodePath, ignored: bool) -> void:
	var player := get_node_or_null(player_path) as PlayerCharacter
	if player != null:
		_apply_ignore(player, ignored)


## Hides or shows the alien on every machine (while it is in a vent).
func _set_hidden(hidden: bool) -> void:
	visible = not hidden
	_collider.set_deferred("disabled", hidden)
	if Net.is_networked():
		_rpc_hidden.rpc(hidden)


@rpc("authority", "call_remote", "reliable")
func _rpc_hidden(hidden: bool) -> void:
	visible = not hidden
	_collider.set_deferred("disabled", hidden)


## The first time health drops below the flee line, roll once whether to flee.
func _on_damaged(_amount: float, _source: Node) -> void:
	if _flee_rolled or data.flee_health_fraction <= 0.0 or health.is_dead:
		return
	if health.get_fraction() < data.flee_health_fraction:
		_flee_rolled = true
		if randf() < data.flee_chance:
			flee()


func _on_health_died(killer: Node) -> void:
	_end_latch()
	state = State.DEAD
	remove_from_group(&"aliens")
	if data.drops_sample:
		var sample := Config.get_item(&"alien_sample")
		if sample != null:
			Pickup.spawn(get_tree(), ItemStack.create(sample), global_position)
	died.emit(self, killer)
	queue_free()
