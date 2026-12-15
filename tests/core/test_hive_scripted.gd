extends GdUnitTestSuite
## The scripted swarm (core/hive/scripted.gd): a few hand-crafted strategies,
## switched at random during the night.

const DT := 1.0 / 60.0


func _sim(seed: int = 7) -> HordeSim:
	var sim := HordeSim.new()
	sim.setup(TileGrid.new(HordeSim.MAP_W, HordeSim.MAP_H), Vector2i(48, 32), seed)
	sim.hive.director = HiveScripted.new(sim)
	return sim


func _night(seed: int = 7) -> HordeSim:
	var sim := _sim(seed)
	sim.night = 4
	sim.scrap = 1000.0
	sim._place("turret", Vector2i(52, 32))
	sim._build_flow()
	sim.plan_wave()
	sim._start_night()
	sim._scout_t = 1e9
	sim.beacon_hp = 1000000   # the night runs its course
	return sim


func _run(sim: HordeSim, seconds: float, said: Array[String]) -> void:
	for _f: int in range(roundi(seconds / DT)):
		if sim.phase != "night":
			return
		sim._night_frame(DT)
		said.append_array(sim.messages)
		sim.messages.clear()


func test_dawn_names_the_opening_and_warns_it_will_switch() -> void:
	var sim := _sim()
	sim.night = 3
	sim.plan_wave()
	assert_bool(HiveScripted.STRATEGIES.has(sim.hive.director.doctrine)).is_true()
	assert_str(sim.wave_reason).contains("They open with")
	assert_str(sim.wave_reason).contains("switch")
	assert_int(sim.spawn_points.size()).is_greater_equal(3)


func test_it_switches_strategy_during_the_night_and_says_so() -> void:
	var sim := _night()
	var d: HiveScripted = sim.hive.director
	assert_int(d.phase).is_equal(1)
	var said: Array[String] = []
	_run(sim, HiveScripted.PHASE_MAX + 2.0, said)
	assert_int(d.phase).is_greater_equal(2)
	assert_bool(said.any(func(m: String) -> bool: return m.begins_with("The swarm switches plan"))).is_true()
	assert_bool(sim.hive.log.any(func(e: Dictionary) -> bool: return e["what"] == "pivot")).is_true()


func test_the_whole_wave_comes_over_the_strategies() -> void:
	var sim := _night()
	var said: Array[String] = []
	_run(sim, HiveScripted.PHASE_MAX * HiveScripted.PHASES + 60.0, said)
	# Every alien was sent and the night ran out: it's dawn of the next day.
	assert_str(sim.phase).is_not_equal("night")
	assert_int(sim.night).is_equal(5)


func test_strategies_never_pivot_or_scout() -> void:
	var sim := _night(11)
	var said: Array[String] = []
	_run(sim, 70.0, said)
	for sq: Dictionary in sim.hive.director.squads:
		assert_bool(HiveScripted.STRATEGIES.has(String(sq["role"]))).is_true()
		assert_int(int(sq["pivots"])).is_equal(0)


func test_attackers_come_straight_in_on_their_side() -> void:
	var sim := _sim()
	sim._build_flow()
	var d: HiveScripted = sim.hive.director
	var east := d.lane(3)       # sector 3: due east
	var b := sim.beacon
	var on_line := east[sim.grid.index_of(b + Vector2i(10, 0))]
	var round_the_side := east[sim.grid.index_of(b + Vector2i(0, 10))]
	assert_float(on_line).is_less(round_the_side)


func test_the_switch_picks_the_ai_and_a_save_keeps_it() -> void:
	var sim := HordeSim.new()
	sim.scripted_ai = true
	sim.setup(TileGrid.new(HordeSim.MAP_W, HordeSim.MAP_H), Vector2i(48, 32), 3)
	assert_bool(sim.hive.director is HiveScripted).is_true()
	assert_str(sim.wave_reason).contains("They open with")
	var saved := sim.save_state()
	var other := HordeSim.new()
	other.setup(TileGrid.new(HordeSim.MAP_W, HordeSim.MAP_H), Vector2i(48, 32), 3)
	assert_bool(other.hive.director is HiveScripted).is_false()
	other.load_state(saved)
	assert_bool(other.hive.director is HiveScripted).is_true()
	assert_str(other.hive.director.doctrine).is_equal(sim.hive.director.doctrine)
