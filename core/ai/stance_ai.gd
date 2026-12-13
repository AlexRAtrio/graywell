class_name StanceAI
extends RefCounted
## The stance AI (design 3.2). For each candidate action it projects the stance
## after one turn spent that way, keeps those within ±ε of the raider's target T,
## and picks the most useful of them. If none land in the band it takes the one
## closest to T. The whole decision comes back as a DecisionRecord.


static func decide(config: GameConfig, state: GameState, raider: RaiderState) -> DecisionRecord:
	var grid := state.grid
	var record := DecisionRecord.new()
	record.tick = state.tick
	record.stance_before = raider.stance
	record.events = raider.recent_events.duplicate()
	record.modifiers = Rules.turn_modifiers(config, state, raider)
	record.stance_base = Rules.clamp_stance(config, raider.stance + Rules.sum_deltas(record.modifiers))
	record.target = raider.target
	record.epsilon = raider.epsilon
	record.panicking = raider.panicking or record.stance_base <= config.num("stance.panic_threshold", -60)

	var believed_keeper := Belief.keeper_cell(raider)
	var goal := _goal_cell(state, raider, believed_keeper)
	var flee_from := believed_keeper if believed_keeper != TileGrid.NO_CELL else state.beacon_cell
	var beacon_bonus := config.num("utility.on_beacon_bonus", 5)
	# Staying put wins ties, so raiders don't shuffle between equal hexes.
	var hold_bonus := config.num("utility.hold_bonus", 0.2)

	# Moves, including holding still.
	var blocked := state.occupied_cells(raider.id)
	var reach := grid.reachable(raider.cell, raider.move_range, blocked)
	for cell: Vector2i in reach.keys():
		var value := Rules.position_value(config, grid, raider, cell)
		var utility := -float(TileGrid.distance(cell, goal))
		if cell == state.beacon_cell and raider.goes_for == "beacon":
			utility += beacon_bonus
		if record.panicking:
			utility = float(TileGrid.distance(cell, flee_from))
		var holding: bool = cell == raider.cell
		if holding and not record.panicking:
			utility += hold_bonus
		record.candidates.append({
			"kind": "hold" if holding else "move", "cell": cell,
			"delta": value["delta"], "utility": utility,
			"label": ("Hold, " if holding else "Move, ") + str(value["label"]),
		})

	var here := Rules.position_value(config, grid, raider, raider.cell)
	var exposed_here := Rules.exposed_to_beliefs(config, grid, raider, raider.cell)

	# Shoot the keeper.
	if (raider.ammo > 0 and state.tick >= raider.fire_ready_tick
			and Belief.sees_keeper(config, state, raider)
			and TileGrid.distance(raider.cell, state.keeper_cell) <= raider.weapon_range):
		var p := Rules.hit_chance(config, grid, raider.cell, state.keeper_cell, raider.accuracy, true)
		var shoot_utility := (config.num("utility.shoot_base", 20)
			+ config.num("utility.shoot_per_hit_chance", 100) * p)
		if record.panicking:
			shoot_utility = config.num("utility.panic_shoot", -50)
		record.candidates.append({
			"kind": "shoot", "cell": raider.cell, "hit_chance": p,
			"delta": float(here["delta"]) + config.num("action_deltas.fire", -1),
			"utility": shoot_utility,
			"label": "Shoot keeper (%d%%)" % roundi(p * 100),
		})

	# Reload.
	if raider.ammo < raider.max_ammo:
		var reload_delta := float(here["delta"])
		if exposed_here:
			reload_delta += config.num("action_deltas.reload_visible", -2)
		var reload_utility := config.num("utility.reload_empty", 50)
		if raider.ammo > 0:
			reload_utility = (-float(TileGrid.distance(raider.cell, goal))
				- config.num("utility.reload_not_empty_penalty", 0.5))
		record.candidates.append({
			"kind": "reload", "cell": raider.cell, "delta": reload_delta,
			"utility": reload_utility,
			"label": "Reload" + (", exposed" if exposed_here else ""),
		})

	var jitter := config.num("utility.jitter", 0.5)
	for c: Dictionary in record.candidates:
		c["s_after"] = Rules.clamp_stance(config, record.stance_base + float(c["delta"]))
		c["off"] = absf(float(c["s_after"]) - raider.target)
		c["utility"] = float(c["utility"]) + state.rng.next_float() * jitter

	_pick(record)
	return record


static func _goal_cell(state: GameState, raider: RaiderState, believed_keeper: Vector2i) -> Vector2i:
	if raider.goes_for == "keeper" and believed_keeper != TileGrid.NO_CELL:
		return believed_keeper
	return state.beacon_cell


static func _pick(record: DecisionRecord) -> void:
	var band: Array[Dictionary] = []
	for c: Dictionary in record.candidates:
		if float(c["off"]) <= record.epsilon + 1e-6:
			band.append(c)
	var best: Dictionary = {}
	if not band.is_empty():
		for c: Dictionary in band:
			if best.is_empty() or float(c["utility"]) > float(best["utility"]):
				best = c
		record.in_band = true
		record.reason = "%d option%s kept it within ±%s of its target, so it took the most useful one." % [
			band.size(), "" if band.size() == 1 else "s", _num(record.epsilon)]
	else:
		for c: Dictionary in record.candidates:
			if best.is_empty():
				best = c
				continue
			var off := float(c["off"])
			var best_off := float(best["off"])
			if off < best_off - 1e-6 or (absf(off - best_off) <= 1e-6 and float(c["utility"]) > float(best["utility"])):
				best = c
		record.in_band = false
		record.reason = "Nothing kept it within ±%s of its target, so it took whatever got closest." % _num(record.epsilon)
	if record.panicking:
		record.reason = "Panicking, it runs from where it last saw the keeper. " + record.reason
	record.pick = best


static func _num(value: float) -> String:
	return str(roundi(value)) if is_equal_approx(value, roundf(value)) else "%.1f" % value
