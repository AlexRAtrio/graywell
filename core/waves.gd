class_name Waves
extends RefCounted
## Wave composition and spawning. M1 keeps the prototype's ramp; M2 replaces it
## with nights, previews and veterans.


## Raider types for a wave, in spawn order.
static func composition(wave: int) -> Array[String]:
	var grunts := 2 + ceili(wave / 2.0)
	var berserkers := floori(wave / 2.0) if wave >= 2 else 0
	var snipers := floori((wave - 1) / 2.0) if wave >= 3 else 0
	var types: Array[String] = []
	for i: int in range(grunts):
		types.append("grunt")
	for i: int in range(berserkers):
		types.append("berserker")
	for i: int in range(snipers):
		types.append("sniper")
	return types


## Spawns the wave on open edge cells away from the keeper. Raiders arrive
## knowing roughly where the keeper is.
static func spawn(state: GameState, config: GameConfig) -> Array[RaiderState]:
	var min_dist := config.integer("map.spawn_min_distance", 6)
	var occupied := state.occupied_cells()
	var spots: Array = []
	for i: int in range(state.grid.cell_count()):
		var cell := state.grid.cell_at_index(i)
		if (state.grid.is_edge(cell) and state.grid.get_terrain(cell) == TileGrid.Terrain.OPEN
				and TileGrid.distance(cell, state.keeper_cell) >= min_dist
				and not occupied.has(cell)):
			spots.append(cell)
	state.rng.shuffle(spots)
	var spawned: Array[RaiderState] = []
	for raider_type: String in composition(state.wave):
		if spots.is_empty():
			break
		var r := state.spawn_raider(config, raider_type, spots.pop_back())
		Belief.record(r, GameState.KEEPER_ID, state.keeper_cell, state.tick)
		spawned.append(r)
	return spawned
