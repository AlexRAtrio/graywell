class_name Rules
extends RefCounted
## Combat and stance rules: hit chance, cover, what a hex is worth to a raider,
## and the per-turn modifiers. Stateless; every number comes from the config.


static func cover(config: GameConfig, terrain: int) -> float:
	match terrain:
		TileGrid.Terrain.SANDBAGS:
			return config.num("combat.light_cover", 0.25)
		TileGrid.Terrain.RUINS:
			return config.num("combat.hard_cover", 0.45)
	return 0.0


## clamp(base + accuracy - per_hex * distance - cover, min, max), x0.75 for raiders.
static func hit_chance(config: GameConfig, grid: TileGrid, from: Vector2i, to: Vector2i,
		accuracy: float, shooter_is_raider: bool) -> float:
	var p := (config.num("combat.base_hit", 0.92) + accuracy
		- config.num("combat.per_hex_penalty", 0.07) * TileGrid.distance(from, to)
		- cover(config, grid.get_terrain(to)))
	p = clampf(p, config.num("combat.min_hit", 0.05), config.num("combat.max_hit", 0.95))
	if shooter_is_raider:
		p *= config.num("combat.raider_hit_mult", 0.75)
	return p


static func clamp_stance(config: GameConfig, value: float) -> float:
	return clampf(value, config.num("stance.min", -100), config.num("stance.max", 100))


## True if any threat the raider believes in can see `cell`.
static func exposed_to_beliefs(config: GameConfig, grid: TileGrid, raider: RaiderState,
		cell: Vector2i) -> bool:
	var exposure := config.integer("belief.exposure_range", 10)
	for key: String in raider.known_threats.keys():
		var threat_cell: Vector2i = raider.known_threats[key]["cell"]
		if grid.can_see(threat_cell, cell, exposure):
			return true
	return false


## Stance change for spending a turn on `cell`, judged against the raider's
## beliefs (table 3.3). Returns {"delta": float, "label": String}.
static func position_value(config: GameConfig, grid: TileGrid, raider: RaiderState,
		cell: Vector2i) -> Dictionary:
	if raider.known_threats.is_empty():
		return {"delta": config.num("position_deltas.no_known_threats", 1), "label": "no threats known"}
	if not exposed_to_beliefs(config, grid, raider, cell):
		return {"delta": config.num("position_deltas.hidden", 3), "label": "hidden"}
	match grid.get_terrain(cell):
		TileGrid.Terrain.SANDBAGS:
			return {"delta": config.num("position_deltas.light_cover_visible", 0), "label": "sandbags, exposed"}
		TileGrid.Terrain.RUINS:
			return {"delta": config.num("position_deltas.hard_cover_visible", 2), "label": "ruins, exposed"}
		TileGrid.Terrain.BEACON:
			return {"delta": config.num("position_deltas.open_visible", -3), "label": "beacon, exposed"}
	return {"delta": config.num("position_deltas.open_visible", -3), "label": "open, exposed"}


## Per-turn modifiers in force for a raider (table 3.4): [{"label", "delta"}].
static func turn_modifiers(config: GameConfig, state: GameState, raider: RaiderState) -> Array[Dictionary]:
	var mods: Array[Dictionary] = []
	if raider.hp < raider.max_hp:
		mods.append({"label": "Wounded", "delta": config.num("turn_modifiers.wounded", -2)})
	for other: RaiderState in state.raiders:
		if other != raider and TileGrid.distance(other.cell, raider.cell) == 1:
			mods.append({"label": "Ally adjacent", "delta": config.num("turn_modifiers.ally_adjacent", 1)})
			break
	if state.raiders.size() >= config.integer("turn_modifiers.outnumbering_min_alive", 3):
		mods.append({"label": "Outnumbering", "delta": config.num("turn_modifiers.outnumbering", 1)})
	var ticks_per_turn := config.integer("time.ticks_per_turn", 10)
	var lost_after := config.integer("turn_modifiers.lost_track_turns", 3) * ticks_per_turn
	if state.tick - raider.last_contact_tick >= lost_after:
		mods.append({"label": "Lost track", "delta": config.num("turn_modifiers.lost_track", 1)})
	return mods


static func sum_deltas(entries: Array[Dictionary]) -> float:
	var total := 0.0
	for e: Dictionary in entries:
		total += float(e["delta"])
	return total
