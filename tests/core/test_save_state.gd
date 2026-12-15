extends GdUnitTestSuite
## Saving a day and picking it up again; endless mode.


func _sim(seed: int = 7) -> HordeSim:
	var sim: HordeSim = auto_free(HordeSim.new())
	sim.setup(TileGrid.new(HordeSim.MAP_W, HordeSim.MAP_H), Vector2i(48, 32), seed)
	return sim


func _played(seed: int) -> HordeSim:
	var sim := _sim(seed)
	sim.scrap = 2000.0
	sim._place("wall", Vector2i(60, 32))
	sim._place("turret", Vector2i(44, 36))
	sim._place("light", Vector2i(52, 28))
	sim._place("mine", Vector2i(40, 40))
	sim.structures[Vector2i(60, 32)]["hp"] = 5.0
	sim.buy_upgrade("range")
	sim.buy_upgrade("k_armour")
	sim.crew = 1
	sim.toggle_crew(Vector2i(44, 36))
	sim.planner.known[100] = 3.5
	sim.kills = 321
	sim._end_night()   # on to day 2: new spawn points, wave plan, finds
	return sim


func test_a_saved_day_loads_back_the_same() -> void:
	var a := _played(5)
	var d := a.save_state()
	var b := _sim(5)
	b.load_state(d)
	assert_int(b.night).is_equal(a.night)
	assert_float(b.scrap).is_equal(a.scrap)
	assert_int(b.kills).is_equal(321)
	assert_int(b.structures.size()).is_equal(a.structures.size())
	assert_float(float(b.structures[Vector2i(60, 32)]["hp"])).is_equal(5.0)
	assert_bool(b.mines.has(Vector2i(40, 40))).is_true()
	assert_int(b.upgrades["range"]).is_equal(1)
	assert_float(b.keeper_max_hp()).is_equal(a.keeper_max_hp())
	assert_bool(b.manned.has(Vector2i(44, 36))).is_true()
	assert_int(b.crew).is_equal(a.crew)
	assert_float(b.planner.known[100]).is_equal(a.planner.known[100])
	assert_array(b.spawn_points).is_equal(a.spawn_points)
	assert_str(b.wave_reason).is_equal(a.wave_reason)
	assert_int(b.turrets.size()).is_equal(a.turrets.size())
	assert_float(float(b.turret_at(Vector2i(44, 36))["range"])).is_equal(float(a.turret_at(Vector2i(44, 36))["range"]))
	# The same random stream from here: the next dawn plans the same.
	a._start_night()
	b._start_night()
	assert_int(b.to_spawn).is_equal(a.to_spawn)
	a._end_night()
	b._end_night()
	assert_array(b.spawn_points).is_equal(a.spawn_points)
	assert_str(b.weather).is_equal(a.weather)


func test_a_save_survives_the_disk() -> void:
	Profile.dir = "user://test_profile"
	DirAccess.make_dir_recursive_absolute(Profile.dir)
	var a := _played(9)
	assert_bool(Profile.write_save(Profile.SAVE, {"map": 0, "seed": 9, "sim": a.save_state(), "unix": 1})).is_true()
	var d := Profile.read_save(Profile.SAVE)
	var b := _sim(9)
	b.load_state(d["sim"])
	assert_int(b.structures.size()).is_equal(a.structures.size())
	assert_float(b.planner.known[100]).is_equal(a.planner.known[100])
	Profile.delete_save(Profile.SAVE)
	assert_bool(Profile.has_save(Profile.SAVE)).is_false()
	Profile.dir = "user://"


func test_runs_are_recorded_and_the_best_kept() -> void:
	Profile.dir = "user://test_profile"
	DirAccess.make_dir_recursive_absolute(Profile.dir)
	DirAccess.remove_absolute(Profile.path(Profile.RUNS))
	Profile.record_run({"map": "A", "nights": 3, "kills": 100, "score": 1100, "won": false})
	Profile.record_run({"map": "A", "nights": 5, "kills": 50, "score": 2050, "won": false})
	Profile.record_run({"map": "B", "nights": 8, "kills": 9000, "score": 13000, "won": true})
	assert_int(Profile.list_runs().size()).is_equal(3)
	assert_str(Profile.list_runs()[0]["map"]).is_equal("B")
	assert_int(int(Profile.best("A")["score"])).is_equal(2050)
	assert_bool(Profile.best("C").is_empty()).is_true()
	DirAccess.remove_absolute(Profile.path(Profile.RUNS))
	Profile.dir = "user://"


func test_endless_keeps_going_bigger() -> void:
	assert_int(HordeSim.wave_size(8)).is_equal(HordeSim.WAVE_SIZE[7])
	assert_int(HordeSim.wave_size(9)).is_greater(HordeSim.wave_size(8))
	assert_int(HordeSim.wave_size(40)).is_equal(HordeSim.ENDLESS_MAX)
	assert_bool(HordeSim.is_boss_night(10)).is_true()
	assert_bool(HordeSim.is_boss_night(9)).is_false()
	var sim := _sim()
	sim.night = HordeSim.NIGHTS
	sim.phase = "night"
	sim._end_night()
	assert_str(sim.phase).is_equal("won")
	assert_int(sim.nights_held()).is_equal(8)
	var held := sim.score()
	sim.go_endless()
	assert_str(sim.phase).is_equal("day")
	assert_int(sim.night).is_equal(9)
	assert_int(sim.spawn_points.size()).is_greater(0)
	sim._start_night()
	assert_int(sim.to_spawn).is_greater_equal(HordeSim.wave_size(9))
	sim._end_night()
	assert_str(sim.phase).is_equal("day")
	assert_int(sim.night).is_equal(10)
	assert_int(sim.score()).is_greater(held)


func test_an_older_save_without_crew_names_loads() -> void:
	var a := _played(5)
	var d := a.save_state()
	d["manned"] = a.manned.keys()
	d.erase("crew_names")
	var b := _sim(5)
	b.load_state(d)
	assert_bool(b.manned.has(Vector2i(44, 36))).is_true()
	assert_str(String(b.manned[Vector2i(44, 36)])).is_not_empty()
