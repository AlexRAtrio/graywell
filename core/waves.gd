class_name Waves
extends RefCounted
## Wave composition, the wave preview, and spawning. One wave per night.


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


## How many raiders of each type come on a night, in first-seen order.
static func preview(wave: int) -> Dictionary:
	var counts := {}
	for t: String in composition(wave):
		counts[t] = int(counts.get(t, 0)) + 1
	return counts


## The preview as text, e.g. "3 Grunts, 1 Berserker".
static func preview_text(wave: int) -> String:
	var parts: Array[String] = []
	var counts := preview(wave)
	for t: String in counts:
		var n: int = counts[t]
		parts.append("%d %s%s" % [n, t.capitalize(), "" if n == 1 else "s"])
	return ", ".join(parts)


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
