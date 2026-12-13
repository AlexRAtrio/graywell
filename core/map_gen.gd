class_name MapGen
extends RefCounted
## Scatters rock, ruins and sandbags around the beacon, as the prototype did.
## Every passable cell stays reachable from the beacon.

const MAX_TRIES := 40


static func generate(state: GameState, config: GameConfig) -> void:
	var grid := state.grid
	var clear_radius := config.integer("map.beacon_clear_radius", 2)
	var counts := [
		[HexGrid.Terrain.ROCK, config.integer("map.rocks", 13)],
		[HexGrid.Terrain.RUINS, config.integer("map.ruins", 9)],
		[HexGrid.Terrain.SANDBAGS, config.integer("map.sandbags", 7)],
	]
	for attempt: int in range(MAX_TRIES):
		grid.terrain.fill(HexGrid.Terrain.OPEN)
		grid.set_terrain(state.beacon_cell, HexGrid.Terrain.BEACON)
		for entry: Array in counts:
			_place(state, entry[0], entry[1], clear_radius)
		if _all_connected(grid, state.beacon_cell):
			return
	# Fall back to a map without rock rather than an unreachable one.
	for i: int in range(grid.cell_count()):
		if grid.terrain[i] == HexGrid.Terrain.ROCK:
			grid.terrain[i] = HexGrid.Terrain.OPEN


static func _place(state: GameState, terrain: int, count: int, clear_radius: int) -> void:
	var grid := state.grid
	var placed := 0
	var guard := 0
	while placed < count and guard < 800:
		guard += 1
		var cell := grid.cell_at_index(state.rng.next_int(0, grid.cell_count() - 1))
		if grid.get_terrain(cell) != HexGrid.Terrain.OPEN or grid.is_edge(cell):
			continue
		if HexGrid.distance(cell, state.beacon_cell) <= clear_radius:
			continue
		grid.set_terrain(cell, terrain)
		placed += 1


static func _all_connected(grid: HexGrid, from: Vector2i) -> bool:
	var seen := grid.reachable(from, grid.cell_count())
	for i: int in range(grid.cell_count()):
		var cell := grid.cell_at_index(i)
		if grid.is_passable(cell) and not seen.has(cell):
			return false
	return true
