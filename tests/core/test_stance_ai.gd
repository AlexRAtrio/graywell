extends GdUnitTestSuite
## StanceAI band selection and the scenario checks from the M1 milestone.

var config: GameConfig
var sim: Sim


func before_test() -> void:
	config = GameConfig.load_files()
	sim = Sim.new(config)


## A night on an open map with the keeper placed and made unkillable, so the
## scenario runs as long as the test needs.
func _night(keeper: Vector2i) -> GameState:
	var state := GameState.empty(config, 11)
	state.keeper_cell = keeper
	state.keeper_hp = 999
	state.beacon_hp = 999
	state.phase = GameState.PHASE_NIGHT
	return state


func _spawn(state: GameState, raider_type: String, at: Vector2i) -> RaiderState:
	var r := state.spawn_raider(config, raider_type, at)
	Belief.record(r, GameState.KEEPER_ID, state.keeper_cell, state.tick)
	return r


func test_decision_records_every_candidate() -> void:
	var state := _night(Vector2i(9, 5))
	var r := _spawn(state, "grunt", Vector2i(2, 5))
	var record := StanceAI.decide(config, state, r)
	# Every cell within its move on open ground, plus shoot (keeper at range 7).
	var reach := state.grid.reachable(r.cell, r.move_range, state.occupied_cells(r.id))
	assert_int(record.candidates.size()).is_equal(reach.size() + 1)
	assert_bool(record.pick.is_empty()).is_false()
	assert_str(record.reason).is_not_empty()
	for c: Dictionary in record.candidates:
		assert_float(float(c["off"])).is_equal_approx(absf(float(c["s_after"]) - r.target), 0.0001)


func test_band_picks_most_useful_candidate_in_band() -> void:
	var state := _night(Vector2i(9, 5))
	var r := _spawn(state, "grunt", Vector2i(2, 5))
	r.stance = 3.0 # open ground (-3) lands on T = 0
	var record := StanceAI.decide(config, state, r)
	assert_bool(record.in_band).is_true()
	for c: Dictionary in record.candidates:
		if record.classify(c) == "band":
			assert_float(float(c["utility"])).is_less_equal(float(record.pick["utility"]))
	# The keeper is in the open within range: shooting is the most useful thing.
	assert_str(str(record.pick["kind"])).is_equal("shoot")


func test_out_of_band_takes_closest_to_target() -> void:
	var state := _night(Vector2i(10, 5))
	state.grid.set_terrain(Vector2i(3, 4), TileGrid.Terrain.ROCK)
	var r := _spawn(state, "grunt", Vector2i(2, 5))
	r.stance = -30.0
	var record := StanceAI.decide(config, state, r)
	assert_bool(record.in_band).is_false()
	for c: Dictionary in record.candidates:
		assert_float(float(c["off"])).is_greater_equal(float(record.pick["off"]) - 0.0001)


func test_panicking_raider_flees_and_never_shoots() -> void:
	var state := _night(Vector2i(8, 5))
	var r := _spawn(state, "grunt", Vector2i(4, 5))
	r.stance = -70.0
	r.panicking = true
	var record := StanceAI.decide(config, state, r)
	assert_str(str(record.pick["kind"])).is_not_equal("shoot")
	assert_int(TileGrid.distance(record.pick["cell"], state.keeper_cell)).is_greater(
		TileGrid.distance(r.cell, state.keeper_cell))


func test_hit_grunt_retreats_to_cover_and_returns_within_8_turns() -> void:
	# Keeper to the east; a short rock wall north-east of the grunt leaves hidden
	# hexes within its 2-hex move.
	var state := _night(Vector2i(9, 5))
	for row: int in range(2, 5):
		state.grid.set_terrain(Vector2i(4, row), TileGrid.Terrain.ROCK)
	var grunt := _spawn(state, "grunt", Vector2i(3, 6))
	assert_bool(state.grid.can_see(state.keeper_cell, grunt.cell, 10)).is_true()

	# The keeper hits it: one turn with a guaranteed hit.
	var events: Array[Dictionary] = []
	sim._damage_raider(state, grunt, events)
	Belief.hear_shot(state, GameState.KEEPER_ID, state.keeper_cell)
	state.turn_ticks_left = sim.ticks_per_turn()
	var hit_tick := state.tick
	assert_float(grunt.stance).is_equal_approx(-20.0, 0.0001)

	var hid_at := -1
	var hiding_distance := 0
	var returned_at := -1
	while state.tick - hit_tick < 120 and returned_at < 0:
		if state.turn_ticks_left == 0:
			sim.step(state, [{"type": "wait"}])
		else:
			sim.step(state)
		var hidden := not state.grid.can_see(state.keeper_cell, grunt.cell, 10)
		if hid_at < 0 and hidden and not grunt.is_busy():
			hid_at = state.tick
			hiding_distance = TileGrid.distance(grunt.cell, state.beacon_cell)
		elif hid_at >= 0 and (not hidden or TileGrid.distance(grunt.cell, state.beacon_cell) < hiding_distance):
			returned_at = state.tick
	assert_int(hid_at).is_greater_equal(0)
	assert_int(hid_at - hit_tick).is_less_equal(20)
	assert_int(returned_at).is_greater(hid_at)
	assert_int(returned_at - hit_tick).is_less_equal(80)


func test_sniper_settles_at_its_target_and_fires_from_cover() -> void:
	var state := _night(Vector2i(10, 5))
	for c: Vector2i in [Vector2i(2, 4), Vector2i(3, 6), Vector2i(2, 7), Vector2i(4, 3)]:
		state.grid.set_terrain(c, TileGrid.Terrain.RUINS)
	for c: Vector2i in [Vector2i(5, 2), Vector2i(5, 8), Vector2i(1, 3)]:
		state.grid.set_terrain(c, TileGrid.Terrain.ROCK)
	var sniper := _spawn(state, "sniper", Vector2i(0, 5))

	var fired_from_cover_in_band := false
	var longest_band_run := 0
	var run := 0
	for turn: int in range(20):
		var events := sim.run_turn(state, {"type": "wait"})
		for e: Dictionary in events:
			if e["type"] == "raider_shot" and Rules.cover(config, state.grid.get_terrain(e["from"])) > 0.0:
				if absf(sniper.stance - sniper.target) <= sniper.epsilon + 1.0:
					fired_from_cover_in_band = true
		run = run + 1 if sniper.decision != null and sniper.decision.in_band else 0
		longest_band_run = maxi(longest_band_run, run)
	assert_bool(fired_from_cover_in_band).is_true()
	assert_int(longest_band_run).is_greater_equal(3)
