class_name Belief
extends RefCounted
## What raiders know about threats: last-seen positions with a tick stamp,
## refreshed by sight or by hearing gunfire, forgotten after a while.
## In M1 the only threat is the keeper.


## Refreshes every raider's beliefs from what it can see this tick and drops
## entries not refreshed for `belief.forget_turns`.
static func update_all(config: GameConfig, state: GameState) -> void:
	var sight := config.integer("belief.sight_range", 12)
	var forget_ticks := config.integer("belief.forget_turns", 6) * config.integer("time.ticks_per_turn", 10)
	for r: RaiderState in state.raiders:
		if state.grid.can_see(r.cell, state.keeper_cell, sight):
			record(r, GameState.KEEPER_ID, state.keeper_cell, state.tick)
		for key: String in r.known_threats.keys():
			if state.tick - int(r.known_threats[key]["tick"]) >= forget_ticks:
				r.known_threats.erase(key)


static func record(raider: RaiderState, threat_id: String, cell: Vector2i, tick: int) -> void:
	raider.known_threats[threat_id] = {"cell": cell, "tick": tick}
	raider.last_contact_tick = tick


## Everyone hears gunfire: all raiders learn where the shooter is.
static func hear_shot(state: GameState, threat_id: String, cell: Vector2i) -> void:
	for r: RaiderState in state.raiders:
		record(r, threat_id, cell, state.tick)


static func sees_keeper(config: GameConfig, state: GameState, raider: RaiderState) -> bool:
	return state.grid.can_see(raider.cell, state.keeper_cell, config.integer("belief.sight_range", 12))


## Believed keeper position, or NO_CELL if unknown.
static func keeper_cell(raider: RaiderState) -> Vector2i:
	if raider.known_threats.has(GameState.KEEPER_ID):
		return raider.known_threats[GameState.KEEPER_ID]["cell"]
	return TileGrid.NO_CELL
