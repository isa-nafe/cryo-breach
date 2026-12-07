class_name AlienPool
extends RefCounted
## The hidden bag of alien tokens (GDD "Pool rules"). Host only.
##
## One token per alien plus one Blank. Pulling an alien removes its token;
## the Blank always stays. Kills shrink the pool for good; an alien that
## flees is put back with `return_alien`.

## The token of the Blank.
const BLANK := &"blank"

var _tokens: Array[StringName] = []


## Fills the pool for a player count (GDD "Starting pool" table). Fewer than
## 3 players use the 3-player column, more than 6 the 6-player column.
func setup(player_count: int) -> void:
	var tuning := Config.tuning
	var column := clampi(player_count, 3, 6) - 3
	_tokens.clear()
	_add(&"larva", tuning.pool_larva[column])
	_add(&"crawler", tuning.pool_crawler[column])
	_add(&"adult", tuning.pool_adult[column])
	_add(&"breeder", tuning.pool_breeder[column])
	_add(&"queen", tuning.pool_queen[column])
	_tokens.append(BLANK)


## Pulls one token at random. Returns BLANK or an alien id.
func pull() -> StringName:
	var token: StringName = _tokens.pick_random()
	if token != BLANK:
		_tokens.erase(token)
	return token


## An alien fled into a vent (or could not come out): its token goes back in.
func return_alien(alien_id: StringName) -> void:
	_tokens.append(alien_id)


## True when only the Blank is left in the pool.
func is_empty_of_aliens() -> bool:
	return _tokens.size() <= 1


## Alien id -> how many tokens are left (debug overlay only).
func get_counts() -> Dictionary:
	var counts := {}
	for token: StringName in _tokens:
		counts[token] = counts.get(token, 0) + 1
	return counts


func _add(alien_id: StringName, amount: int) -> void:
	for _i in amount:
		_tokens.append(alien_id)
