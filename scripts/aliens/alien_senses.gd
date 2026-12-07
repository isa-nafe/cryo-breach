class_name AlienSenses
extends RefCounted
## What an alien can sense: players it sees, and players it hears walking.
## Static helpers; the alien passes itself in.


## The nearest awake player this alien can see (sight range, cone and walls).
static func find_visible_player(alien: Alien) -> PlayerCharacter:
	var best: PlayerCharacter = null
	var best_distance := INF
	for node: Node in alien.get_tree().get_nodes_in_group(&"players"):
		var player := node as PlayerCharacter
		if player == null or not player.is_awake() or not can_see(alien, player):
			continue
		var distance := alien.global_position.distance_to(player.global_position)
		if distance < best_distance:
			best = player
			best_distance = distance
	return best


## The nearest awake player this alien hears walking or sprinting nearby.
## Only types with `hears_footsteps` do; a crouching player is too quiet.
static func find_heard_player(alien: Alien) -> PlayerCharacter:
	if not alien.data.hears_footsteps:
		return null
	var best: PlayerCharacter = null
	var best_distance := alien.data.hearing_range
	var walk_range := minf(alien.data.hearing_range, Config.tuning.footstep_walk_range)
	for node: Node in alien.get_tree().get_nodes_in_group(&"players"):
		var player := node as PlayerCharacter
		if player == null or not player.is_awake():
			continue
		if player.flat_speed < Config.tuning.footstep_min_speed:
			continue
		var distance := alien.global_position.distance_to(player.global_position)
		# Sprinting carries to the full hearing range, walking only a few metres.
		var reach := best_distance if player.is_sprinting else minf(best_distance, walk_range)
		if distance <= reach:
			best = player
			best_distance = distance
	return best


## True if the alien's eyes see this player's head.
static func can_see(alien: Alien, player: PlayerCharacter) -> bool:
	var data := alien.data
	if data.sight_range <= 0.0:
		return false
	var eye := alien.global_position + Vector3.UP * data.eye_height
	var to_player := player.head.global_position - eye
	if to_player.length() > data.sight_range:
		return false
	if data.sight_cone_degrees < 360.0:
		var flat := Vector3(to_player.x, 0.0, to_player.z)
		var forward := -alien.global_basis.z
		if flat.length() > 0.01 and forward.angle_to(flat) > deg_to_rad(data.sight_cone_degrees) * 0.5:
			return false
	# A wall between the eyes and the player's head blocks sight.
	var query := PhysicsRayQueryParameters3D.create(
		eye, player.head.global_position, Layers.WORLD | Layers.DOORS
	)
	return alien.get_world_3d().direct_space_state.intersect_ray(query).is_empty()
