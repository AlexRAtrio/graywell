extends GdUnitTestSuite
## The Hive (core/hive/): the swarm's mind above the single alien.

const DT := 1.0 / 60.0


func _sim(seed: int = 7) -> HordeSim:
	var sim := HordeSim.new()
	sim.setup(TileGrid.new(HordeSim.MAP_W, HordeSim.MAP_H), Vector2i(48, 32), seed)
	return sim


func test_the_sim_and_its_hive_free_each_other() -> void:
	var sim := _sim()
	var hive: WeakRef = weakref(sim.hive)
	var ref: WeakRef = weakref(sim)
	sim = null
	assert_object(ref.get_ref()).is_null()
	assert_object(hive.get_ref()).is_null()


func test_snapshot_has_a_band_per_spawn_point() -> void:
	var sim := _sim()
	sim.night = 3
	sim._pick_spawn_points()
	sim._start_night()
	var snap := sim.hive.snapshot()
	var bands: Array = snap["bands"]
	assert_int(bands.size()).is_equal(sim.spawn_points.size())
	var feints := 0
	for b: Dictionary in bands:
		assert_that(b["spawn"]).is_not_equal(Vector2i(-1, -1))
		if b["feint"]:
			feints += 1
	assert_int(feints).is_equal(1)


func test_a_charge_goes_in_the_log_and_dusk_clears_it() -> void:
	var sim := _sim()
	sim.night = 2
	sim._pick_spawn_points()
	sim._place("turret", Vector2i(48, 36))
	sim._build_flow()
	sim._start_night()
	sim._scout_t = 1e9
	var charged := false
	for _f: int in range(60 * 60):
		sim._night_frame(DT)
		for m: Dictionary in sim.hive.log:
			if m["what"] == "charge":
				charged = true
		if charged:
			break
	assert_bool(charged).is_true()
	var m: Dictionary = sim.hive.log[0]
	assert_str(String(m["side"])).is_not_empty()
	sim.phase = "day"
	sim._start_night()
	assert_int(sim.hive.log.size()).is_equal(0)


func test_intel_and_marked_go_through_to_the_hive() -> void:
	var sim := _sim()
	sim._intel_share = 0.5
	assert_float(sim.hive.intel._intel_share).is_equal(0.5)
	sim.marked = Vector2i(3, 4)
	assert_that(sim.hive.intel.marked).is_equal(Vector2i(3, 4))
