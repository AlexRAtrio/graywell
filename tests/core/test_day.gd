extends GdUnitTestSuite
## The day: daylight, wrecks and nests, crew sent out, dawn events.


func _sim(seed: int = 7) -> HordeSim:
	var sim: HordeSim = auto_free(HordeSim.new())
	sim.setup(TileGrid.new(HordeSim.MAP_W, HordeSim.MAP_H), Vector2i(48, 32), seed)
	return sim


func _walk(sim: HordeSim, to: Vector2i) -> void:
	sim._keeper_path = sim.grid.find_path(Vector2i(Vector2(sim.keeper["pos"]).round()), to)
	for _k: int in range(2000):
		if sim._keeper_path.is_empty():
			break
		sim._move_keeper(0.05)


func test_walking_uses_daylight_and_stops_when_it_runs_out() -> void:
	var sim := _sim()
	assert_float(sim.day_hours).is_equal(HordeSim.DAY_HOURS)
	_walk(sim, sim.beacon + Vector2i(16, 2))
	assert_float(sim.day_hours).is_less(HordeSim.DAY_HOURS - 0.8)
	sim.day_hours = 0.5
	var at: Vector2 = sim.keeper["pos"]
	_walk(sim, sim.beacon + Vector2i(-30, 0))
	assert_float(Vector2(sim.keeper["pos"]).distance_to(at)).is_less_equal(0.5 * HordeSim.TILES_PER_HOUR + 1.0)
	assert_float(sim.day_hours).is_equal(0.0)


func test_a_wreck_gives_an_upgrade_and_a_nest_cuts_the_wave() -> void:
	var sim := _sim()
	assert_int(sim.sites.size()).is_greater_equal(1)
	sim.sites = [{"cell": sim.beacon + Vector2i(10, 0), "kind": "wreck"}, {"cell": sim.beacon + Vector2i(-10, 0), "kind": "nest"}]
	var before := 0
	for k: String in sim.upgrades:
		before += sim.upgrades[k]
	var scrap := sim.scrap
	_walk(sim, sim.beacon + Vector2i(10, 0))
	var after := 0
	for k: String in sim.upgrades:
		after += sim.upgrades[k]
	assert_int(after).is_equal(before + 1)
	assert_float(sim.scrap).is_equal(scrap)
	_walk(sim, sim.beacon + Vector2i(-10, 0))
	assert_int(sim.nests_burned).is_equal(1)
	sim.noise = 0
	sim._start_night()
	assert_int(sim.to_spawn).is_equal(roundi(HordeSim.wave_size(1) * (1.0 - HordeSim.NEST_CUT)))


func test_crew_sent_out_come_back_or_dont() -> void:
	var got := 0
	var lost := 0
	for seed: int in range(12):
		var sim := _sim(seed)
		sim.crew = 1
		sim.crew_names.assign(["Mara"])
		var cache: Dictionary = sim.caches[0]
		assert_bool(sim.send_crew(cache["cell"])).is_true()
		assert_int(sim.crew_free()).is_equal(0)
		assert_bool(sim.send_crew(sim.caches[1]["cell"])).is_false()
		var s0 := sim.scrap
		sim._start_night()
		if sim.crew == 1:
			got += 1
			assert_float(sim.scrap).is_equal(s0 + int(cache["scrap"]))
		else:
			lost += 1
			assert_bool(sim.crew_names.is_empty()).is_true()
		assert_bool(sim.expeditions.is_empty()).is_true()
	assert_int(got).is_greater(0)
	assert_int(got + lost).is_equal(12)


func test_dawn_brings_an_event_with_choices() -> void:
	var sim := _sim()
	sim._start_night()
	sim._end_night()
	assert_str(sim.event).is_not_empty()
	for id: String in HordeSim.EVENTS:
		sim.event = id
		sim.scrap = 1000.0
		var h := sim.day_hours
		var crew := sim.crew
		assert_bool(sim.answer_event(0)).is_true()
		assert_str(sim.event).is_empty()
		if id == "refugees":
			assert_int(sim.crew).is_equal(crew + 2)
		if id == "trader":
			assert_float(sim.scrap).is_equal(940.0)   # 60 for the shells, the upgrade itself free
	sim.event = "trader"
	sim.scrap = 10.0
	assert_bool(sim.answer_event(0)).is_false()
	assert_bool(sim.answer_event(1)).is_true()
	assert_float(sim.scrap).is_equal(80.0)
