extends GdUnitTestSuite
## Sim: determinism, saves, turn flow and keeper commands.

var config: GameConfig
var sim: Sim


func before_test() -> void:
	config = GameConfig.load_files()
	sim = Sim.new(config)


## A simple scripted keeper: shoot the first raider it can, reload when empty,
## otherwise wait. Plays the build phase too. Returns the command it gave.
func _scripted_command(state: GameState) -> Dictionary:
	for r: RaiderState in state.raiders:
		if sim.keeper_can_shoot(state, r):
			return {"type": "shoot", "target": r.id}
	if state.keeper_ammo == 0:
		return {"type": "reload"}
	return {"type": "wait"}


func _play(seed_value: int, turns: int) -> Dictionary:
	var state := GameState.create(config, seed_value)
	sim.step(state, [{"type": "start_night"}])
	for i: int in range(turns):
		if state.phase == GameState.PHASE_BUILD:
			sim.step(state, [{"type": "start_night"}])
		elif state.phase == GameState.PHASE_NIGHT:
			sim.run_turn(state, _scripted_command(state))
	return state.to_dict()


func test_same_seed_and_commands_give_the_same_game() -> void:
	var a := _play(1234, 40)
	var b := _play(1234, 40)
	assert_str(_json(a)).is_equal(_json(b))


func test_different_seeds_give_different_games() -> void:
	assert_str(_json(_play(1, 10))).is_not_equal(_json(_play(2, 10)))


func test_save_round_trip_continues_identically() -> void:
	var state := GameState.create(config, 99)
	sim.step(state, [{"type": "start_night"}])
	for i: int in range(5):
		sim.run_turn(state, _scripted_command(state))
	var copy := GameState.from_dict(JSON.parse_string(_json(state.to_dict())))
	assert_str(_json(copy.to_dict())).is_equal(_json(state.to_dict()))
	for i: int in range(5):
		if state.phase != GameState.PHASE_NIGHT:
			break
		var cmd := _scripted_command(state)
		sim.run_turn(state, cmd)
		sim.run_turn(copy, cmd)
	assert_str(_json(copy.to_dict())).is_equal(_json(state.to_dict()))


func test_keeper_turn_runs_ten_ticks() -> void:
	var state := GameState.create(config, 5)
	sim.step(state, [{"type": "start_night"}])
	assert_bool(state.keeper_can_act()).is_true()
	sim.run_turn(state, {"type": "wait"})
	assert_int(state.tick).is_equal(10)
	assert_bool(state.keeper_can_act()).is_true()


func test_commands_mid_turn_are_rejected() -> void:
	var state := GameState.create(config, 5)
	sim.step(state, [{"type": "start_night"}])
	sim.step(state, [{"type": "wait"}])
	var events := sim.step(state, [{"type": "wait"}])
	assert_str(str(events[0]["type"])).is_equal("rejected")


func test_crates_cost_scrap_and_only_near_the_beacon() -> void:
	config.balance["build"]["radius"] = 3
	var state := GameState.empty(config, 5)
	state.scrap = 12
	var cost := sim.build_cost("crates")
	assert_bool(sim.can_build(state, "crates", Vector2i(0, 0))).is_false()
	sim.step(state, [{"type": "build", "kind": "crates", "cell": state.beacon_cell + Vector2i(2, 0)}])
	sim.step(state, [{"type": "build", "kind": "crates", "cell": state.beacon_cell + Vector2i(-2, 0)}])
	assert_int(state.grid.get_terrain(state.beacon_cell + Vector2i(2, 0))).is_equal(TileGrid.Terrain.SANDBAGS)
	assert_int(state.scrap).is_equal(12 - 2 * cost)
	var events := sim.step(state, [{"type": "build", "kind": "crates", "cell": state.beacon_cell + Vector2i(1, 0)}])
	assert_str(str(events[0]["type"])).is_equal("rejected")


func test_removing_a_build_refunds_it() -> void:
	var state := GameState.empty(config, 5)
	var start := state.scrap
	var cell := state.beacon_cell + Vector2i(2, 0)
	sim.step(state, [{"type": "build", "kind": "crates", "cell": cell}])
	sim.step(state, [{"type": "remove", "cell": cell}])
	assert_int(state.scrap).is_equal(start)
	assert_int(state.grid.get_terrain(cell)).is_equal(TileGrid.Terrain.OPEN)


func test_keeper_moves_freely_in_the_day() -> void:
	var state := GameState.empty(config, 5)
	sim.step(state, [{"type": "place_keeper", "cell": Vector2i(0, 0)}])
	assert_vector(state.keeper_cell).is_equal(Vector2i(0, 0))


func test_two_action_points_then_the_turn_plays() -> void:
	var state := GameState.create(config, 5)
	sim.step(state, [{"type": "start_night"}])
	assert_int(state.keeper_ap).is_equal(2)
	var moves := sim.keeper_moves(state)
	var first: Vector2i = moves.keys()[0]
	sim.step(state, [{"type": "move", "cell": first}])
	assert_int(state.keeper_ap).is_equal(1)
	assert_bool(state.keeper_can_act()).is_true()
	assert_int(state.tick).is_equal(0)
	sim.run_turn(state, {"type": "move", "cell": sim.keeper_moves(state).keys()[0]})
	assert_int(state.tick).is_equal(10)
	assert_int(state.keeper_ap).is_equal(2)


func test_waiting_ends_the_turn_with_ap_left() -> void:
	var state := GameState.create(config, 5)
	sim.step(state, [{"type": "start_night"}])
	sim.step(state, [{"type": "move", "cell": sim.keeper_moves(state).keys()[0]}])
	sim.run_turn(state, {"type": "wait"})
	assert_int(state.tick).is_equal(10)


func test_a_kill_pays_scrap() -> void:
	var state := GameState.empty(config, 5)
	state.phase = GameState.PHASE_NIGHT
	var r := state.spawn_raider(config, "grunt", Vector2i(6, 3))
	state.spawn_raider(config, "grunt", Vector2i(0, 0))
	r.hp = 1
	var before := state.scrap
	var events: Array[Dictionary] = []
	sim._damage_raider(state, r, events)
	assert_int(state.scrap - before).is_equal(10)
	assert_int(sim.scrap_for("sniper")).is_equal(15)
	assert_int(sim.scrap_for("officer", true)).is_equal(12)


func test_wave_preview_counts_types() -> void:
	assert_str(Waves.preview_text(1)).is_equal("3 Grunts")
	assert_str(Waves.preview_text(3)).contains("Berserker")


## Hunts the nearest raider: shoot if it can, else close in.
func _hunter_command(state: GameState) -> Dictionary:
	for r: RaiderState in state.raiders:
		if sim.keeper_can_shoot(state, r):
			return {"type": "shoot", "target": r.id}
	if state.keeper_ammo == 0:
		return {"type": "reload"}
	# Walk the shortest path towards the nearest raider, as far as this AP allows.
	var moves := sim.keeper_moves(state)
	var best_path: Array[Vector2i] = []
	for r: RaiderState in state.raiders:
		var blocked := state.occupied_cells(r.id, false)
		blocked.erase(r.cell)
		var path := state.grid.find_path(state.keeper_cell, r.cell, blocked)
		if not path.is_empty() and (best_path.is_empty() or path.size() < best_path.size()):
			best_path = path
	for i: int in range(best_path.size() - 1, -1, -1):
		if moves.has(best_path[i]):
			return {"type": "move", "cell": best_path[i]}
	return {"type": "wait"}


func test_a_full_three_night_run_and_its_scrap_adds_up() -> void:
	config.balance["waves"]["nights_to_win"] = 3
	var state := GameState.create(config, 77)
	var expected := state.scrap
	var nights := 0
	for step_count: int in range(3000):
		if state.phase == GameState.PHASE_OVER:
			break
		var events: Array[Dictionary]
		if state.phase == GameState.PHASE_BUILD:
			# Spend scrap on one crate a day, next to the beacon if there is room.
			for cell: Vector2i in state.grid.neighbours(state.beacon_cell):
				if sim.can_build(state, "crates", cell):
					sim.step(state, [{"type": "build", "kind": "crates", "cell": cell}])
					expected -= sim.build_cost("crates")
					break
			state.keeper_hp = 999  # The test is about the loop, not survival.
			state.beacon_hp = 999
			events = sim.step(state, [{"type": "start_night"}])
			nights += 1
			expected += config.integer("economy.call_early_flat", 5)
		else:
			events = sim.run_turn(state, _hunter_command(state))
		for e: Dictionary in events:
			if e["type"] == "killed":
				expected += sim.scrap_for(str(e["raider_type"]))
	assert_str(state.phase).is_equal(GameState.PHASE_OVER)
	assert_bool(state.won).is_true()
	assert_int(nights).is_equal(3)
	assert_int(state.scrap).is_equal(expected)


func test_gunfire_tells_every_raider_where_the_keeper_is() -> void:
	var state := GameState.empty(config, 5)
	state.phase = GameState.PHASE_NIGHT
	var far := state.spawn_raider(config, "grunt", Vector2i(0, 0))
	var near := state.spawn_raider(config, "grunt", Vector2i(6, 3))
	sim.step(state, [{"type": "shoot", "target": near.id}])
	assert_vector(Belief.keeper_cell(far)).is_equal(state.keeper_cell)


func test_keeper_reload_heartens_raiders_who_see_it() -> void:
	var state := GameState.empty(config, 5)
	state.phase = GameState.PHASE_NIGHT
	state.keeper_ammo = 0
	var r := state.spawn_raider(config, "grunt", Vector2i(6, 2))
	sim.step(state, [{"type": "reload"}])
	assert_int(state.keeper_ammo).is_equal(state.keeper_max_ammo)
	assert_float(r.stance).is_greater(0.0)


func test_killing_the_last_raider_ends_the_night() -> void:
	var state := GameState.empty(config, 5)
	state.phase = GameState.PHASE_NIGHT
	var r := state.spawn_raider(config, "grunt", Vector2i(6, 3))
	r.hp = 1
	var events: Array[Dictionary] = []
	sim._damage_raider(state, r, events)
	assert_str(state.phase).is_equal(GameState.PHASE_BUILD)
	assert_int(state.wave).is_equal(2)


## Full float precision, so a round trip through text is exact.
func _json(data: Dictionary) -> String:
	return JSON.stringify(data, "", true, true)
