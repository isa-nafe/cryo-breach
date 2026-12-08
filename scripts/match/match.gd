extends Node3D
## The game world for one match. Every player builds the ship from the same
## room assignment. The host then adds a character for every player, its own
## HUDs and the rules, and starts the clock. A `MultiplayerSpawner` makes the
## same characters appear on every machine.
##
## Running this scene directly (not from the menu) is a solo match.

const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const HUD_SCENE := preload("res://scenes/ui/hud.tscn")
const DEBUG_HUD_SCENE := preload("res://scenes/ui/debug_hud.tscn")

## The scenes aliens are made from, by alien id.
const ALIEN_SCENES := {
	&"larva": preload("res://scenes/aliens/larva.tscn"),
	&"crawler": preload("res://scenes/aliens/crawler.tscn"),
	&"adult": preload("res://scenes/aliens/adult.tscn"),
	&"breeder": preload("res://scenes/aliens/breeder.tscn"),
	&"queen": preload("res://scenes/aliens/queen.tscn"),
}
const END_SCREEN_SCENE := preload("res://scenes/ui/end_screen.tscn")

## Aliens the crew has killed this match.
var crew_kills: int = 0
## Peer id -> aliens that player killed.
var kills_by_peer: Dictionary = {}

## What the match is doing, shown on the debug overlay.
var status: String = "Match running"

var _client_overview: OverviewCamera
var _spectator: Spectator = null
var _director: NoiseDirector
var _hazards: HazardSystem
var _events: EventDirector
var _client_label: Label

@onready var _players: Node3D = $Players
@onready var _player_spawner: MultiplayerSpawner = $PlayerSpawner
@onready var _alien_spawner: MultiplayerSpawner = $AlienSpawner
@onready var _item_spawner: MultiplayerSpawner = $ItemSpawner
@onready var _aliens: Node3D = $Aliens
@onready var _navigation: NavBaker = $Navigation
@onready var _ship: ShipBuilder = $Navigation/Ship


func _ready() -> void:
	if Net.players.is_empty():
		Net.play_offline()
	GameState.reset()
	var assignment := Net.match_assignment
	if assignment.is_empty():
		assignment = RoomAssignment.make_phase2()
	_ship.build(assignment)
	_navigation.bake()
	# Every machine builds a character the same way when the host spawns it.
	_player_spawner.spawn_function = _spawn_player
	_alien_spawner.spawn_function = _make_alien
	_item_spawner.spawn_function = _make_pickup
	if multiplayer.is_server():
		# The host waits until every player has built the ship.
		Net.all_peers_loaded.connect(_host_start, CONNECT_ONE_SHOT)
	else:
		_player_spawner.spawned.connect(_on_player_spawned)
		_show_client_view()
	Net.report_loaded()


## Builds one player's character. Runs on every machine (it is the
## spawner's spawn function); `data` comes from `_host_start`.
func _spawn_player(data: Dictionary) -> Node:
	var player: PlayerCharacter = PLAYER_SCENE.instantiate()
	player.peer_id = int(data["peer_id"])
	player.name = "Player%d" % player.peer_id
	player.position = data["position"]
	return player


## Host only: adds a character for every player, then the HUDs and the rules,
## and starts the match everywhere.
func _host_start() -> void:
	var bay_node: Node3D = _ship.furnishings[&"cryo_bay"]
	var spawn_points: Array[Node] = bay_node.get_node("SpawnPoints").get_children()
	var host_player: PlayerCharacter = null
	var index := 0
	for peer_id: int in Net.players:
		var marker := spawn_points[index % spawn_points.size()] as Marker3D
		var player := _add_player({"peer_id": peer_id, "position": marker.global_position})
		TestKit.give(player)
		player.fate_changed.connect(_host_on_fate_changed)
		if peer_id == multiplayer.get_unique_id():
			host_player = player
		index += 1
	var bay_zone: Zone = _ship.room_zones[&"cryo_bay"]
	var bay := bay_zone.global_position
	TestKit.scatter(get_tree(), Vector3(bay.x, 0.0, bay.z))
	_add_huds(host_player)
	_watch_local(host_player)
	Net.peer_left.connect(_on_peer_left)
	GameState.loot_deck.setup(load("res://data/loot_table.tres") as LootTable, 1)
	_place_power_cell()
	GameState.match_ended.connect(_on_match_ended)
	_director = NoiseDirector.new()
	_director.setup(Net.players.size(), spawn_alien_at_vent)
	add_child(_director)
	_hazards = HazardSystem.new()
	add_child(_hazards)
	_events = EventDirector.new()
	add_child(_events)
	_events.event_rolled.connect(_hazards.apply_event)
	GameState.start_match()
	if Net.is_networked():
		_rpc_start_match.rpc()


## Host only. In a network game the spawner copies the character to every
## other machine; solo play adds it directly so it never depends on the network.
func _add_player(data: Dictionary) -> PlayerCharacter:
	if Net.is_networked():
		return _player_spawner.spawn(data) as PlayerCharacter
	var player := _spawn_player(data) as PlayerCharacter
	_players.add_child(player)
	return player


## The HUDs need the player to exist, so they are added after it.
func _add_huds(player: PlayerCharacter) -> void:
	for scene: PackedScene in [HUD_SCENE, DEBUG_HUD_SCENE]:
		var hud := scene.instantiate()
		hud.player_path = player.get_path()
		add_child(hud)


## A client's own character has arrived: leave the waiting view.
func _on_player_spawned(node: Node) -> void:
	var player := node as PlayerCharacter
	if player == null or not player.is_local():
		return
	_client_overview.set_active(false)
	_client_label.text = ""
	_add_huds.call_deferred(player)
	_watch_local(player)


## What a player who is not the host sees until their character arrives: the
## whole ship from above.
func _show_client_view() -> void:
	_client_overview = OverviewCamera.new()
	add_child(_client_overview)
	_client_overview.set_active(true)
	var layer := CanvasLayer.new()
	_client_label = Label.new()
	_client_label.text = "Connected to the host. Waiting for the match to start..."
	_client_label.position = Vector2(Config.tuning.menu_spacing, Config.tuning.menu_spacing)
	layer.add_child(_client_label)
	add_child(layer)


## The host tells the other players the match has started.
@rpc("authority", "call_remote", "reliable")
func _rpc_start_match() -> void:
	GameState.start_match()


## The Generator always holds one power cell (GDD "Generator").
func _place_power_cell() -> void:
	var generator: Node3D = _ship.furnishings.get(&"generator")
	if generator == null:
		return
	var spawn: Marker3D = generator.get_node("PowerCellSpawn")
	var stack := ItemStack.create(Config.get_item(&"power_cell"))
	Pickup.spawn(get_tree(), stack, spawn.global_position)


## Makes an alien and puts it in the world. Host only. The noise director
## (M4.1) uses this too.
func spawn_alien(alien_id: StringName, at: Vector3) -> Alien:
	var data := {"alien_id": alien_id, "position": at}
	var alien: Alien
	if Net.is_networked():
		alien = _alien_spawner.spawn(data) as Alien
	else:
		alien = _make_alien(data) as Alien
		if alien != null:
			_aliens.add_child(alien)
	if alien != null:
		alien.died.connect(_on_alien_died)
		alien.fled.connect(_on_alien_fled)
		alien.contamination_dealt.connect(give_contamination)
	return alien


## Host only: an encounter pulled `alien_id` for `zone`. It climbs out of that
## zone's vent, or a neighbour's if that one is sealed. Returns false if every
## vent within two steps is sealed (the pull then counts as a Blank).
func spawn_alien_at_vent(alien_id: StringName, zone: Zone) -> bool:
	var data := Config.get_alien(alien_id)
	var breaker := data != null and data.weld_break_seconds >= 0.0
	var vent := _find_vent(zone, breaker)
	if vent == null:
		return false
	_climb_out(alien_id, vent, zone)
	return true


## The vent of the zone, else of its neighbours, else of their neighbours,
## that an alien may use.
func _find_vent(zone: Zone, breaker: bool) -> Vent:
	var rings: Array[Array] = [[zone], zone.neighbours]
	var far: Array[Zone] = []
	for near: Zone in zone.neighbours:
		far.append_array(near.neighbours)
	rings.append(far)
	for ring: Array in rings:
		for candidate: Zone in ring:
			var vent := candidate.vent
			if vent != null and (breaker or not vent.is_sealed):
				return vent
	return null


## A sealed vent holds a Breeder or Queen for a while; then the alien appears.
func _climb_out(alien_id: StringName, vent: Vent, zone: Zone) -> void:
	if vent.is_sealed:
		vent.rattle()
		await get_tree().create_timer(Config.tuning.vent_break_seconds).timeout
		vent.set_sealed(false)
	vent.rattle()
	var alien := spawn_alien(alien_id, vent.global_position + Vector3.UP * 0.1)
	if alien != null:
		alien.go_to_zone(zone)


## Builds an alien from spawn data. Runs on every machine (the spawn function).
func _make_alien(data: Dictionary) -> Node:
	var alien_id := StringName(data["alien_id"])
	var scene: PackedScene = ALIEN_SCENES.get(alien_id)
	if scene == null:
		push_warning("No scene for alien type %s" % alien_id)
		return null
	var alien: Alien = scene.instantiate()
	alien.position = data["position"]
	return alien


## Builds a pickup from spawn data. Runs on every machine (the spawn function).
func _make_pickup(data: Dictionary) -> Node:
	var pickup := Pickup.create(ItemStack.from_dict(data["stack"]))
	pickup.position = data["position"]
	return pickup


func _on_alien_died(_alien: Alien, killer: Node) -> void:
	crew_kills += 1
	var player := killer as PlayerCharacter
	if player != null:
		kills_by_peer[player.peer_id] = int(kills_by_peer.get(player.peer_id, 0)) + 1


## Host only: an alien's attack contaminated a player. Phase 5 (M5.2) turns
## this into contamination cards; until then the player just sees a message.
func give_contamination(player: PlayerCharacter, count: int) -> void:
	player.show_message("Contaminated x%d (cards come in M5.2)" % count)


## An alien escaped into a vent: its token goes back into the pool.
func _on_alien_fled(alien: Alien) -> void:
	_director.pool.return_alien(alien.data.id)


## Every machine: when this machine's own character stops walking the ship,
## its player starts watching the others.
func _watch_local(player: PlayerCharacter) -> void:
	player.fate_changed.connect(_on_local_fate_changed)


func _on_local_fate_changed() -> void:
	# A short pause first, so a death reads before the view changes.
	await get_tree().create_timer(Config.tuning.death_end_delay).timeout
	if GameState.phase == GameState.Phase.ENDED or _spectator != null:
		return
	_spectator = Spectator.new()
	var bay_zone: Zone = _ship.room_zones[&"cryo_bay"]
	_spectator.setup(Vector3(bay_zone.global_position.x, 0.0, bay_zone.global_position.z))
	add_child(_spectator)


## Host only: the match ends when nobody is left awake aboard (GDD).
func _host_on_fate_changed() -> void:
	await get_tree().create_timer(Config.tuning.death_end_delay).timeout
	if GameState.phase == GameState.Phase.PLAYING and GameState.get_awake_players().is_empty():
		GameState.end_match(&"nobody_awake")


## Host only: a player dropped out mid-match. Their character stays where it
## is (it can still be hurt) and dies when the grace time runs out.
## Reconnecting is not built yet (docs/later.md).
func _on_peer_left(peer_id: int) -> void:
	var player := GameState.get_player_by_peer(peer_id)
	if player == null or not player.is_awake():
		return
	await get_tree().create_timer(Config.tuning.disconnect_grace_seconds).timeout
	if is_instance_valid(player) and player.is_awake() and GameState.phase == GameState.Phase.PLAYING:
		player.wounds.kill()


## Host only: shows the end screen here and sends the result to everyone.
func _on_match_ended(reason: StringName) -> void:
	var results: Array = []
	for peer_id: int in Net.players:
		var player := GameState.get_player_by_peer(peer_id)
		var fate: int = player.fate if player != null else PlayerCharacter.Fate.DEAD
		results.append({
			"peer_id": peer_id,
			"name": Net.get_player_name(peer_id),
			"fate": fate,
			"kills": int(kills_by_peer.get(peer_id, 0)),
		})
	if Net.is_networked():
		_rpc_match_ended.rpc(reason, results, GameState.clock, crew_kills)
	_show_end_screen(reason, results)


@rpc("authority", "call_remote", "reliable")
func _rpc_match_ended(reason: StringName, results: Array, clock_value: float, kills: int) -> void:
	crew_kills = kills
	GameState.clock = clock_value
	GameState.end_match(reason)
	_show_end_screen(reason, results)


func _show_end_screen(reason: StringName, results: Array) -> void:
	var local_fate := PlayerCharacter.Fate.AWAKE
	for entry: Dictionary in results:
		if int(entry["peer_id"]) == multiplayer.get_unique_id():
			local_fate = int(entry["fate"]) as PlayerCharacter.Fate
	var screen := END_SCREEN_SCENE.instantiate()
	add_child(screen)
	screen.show_result(reason, local_fate, GameState.get_clock_text(), crew_kills, results)
