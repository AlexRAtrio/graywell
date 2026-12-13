extends GdUnitTestSuite
## HordeSim: determinism, fear from deaths, routing, scouts.

const DT := 1.0 / 60.0


## An open 96 x 64 map with the beacon in the middle.
func _sim(seed: int = 7) -> HordeSim:
	var sim := HordeSim.new()
	sim.setup(TileGrid.new(HordeSim.MAP_W, HordeSim.MAP_H), Vector2i(48, 32), seed)
	return sim


func _run(sim: HordeSim, frames: int) -> void:
	for _f: int in range(frames):
		if sim.phase != "night":
			return
		sim._night_frame(DT)


## A quiet night: no wave, only the raiders a test adds.
func _empty_night(sim: HordeSim) -> void:
	sim._start_night()
	sim.to_spawn = 0
	sim._scout_t = 1e9


func _mean_courage(sim: HordeSim) -> float:
	var total := 0.0
	for i: int in range(sim.n):
		total += sim.courage[i]
	return total / maxf(1.0, float(sim.n))


func test_same_seed_same_night() -> void:
	var runs: Array[String] = []
	for _k: int in range(2):
		var sim := _sim(11)
		sim._place("wall", Vector2i(40, 30))
		sim._place("catapult", Vector2i(52, 32))
		sim._build_flow()
		sim._start_night()
		_run(sim, 900)
		var sig := "%d %d %d %d" % [sim.n, sim.kills, sim.routs, sim.beacon_hp]
		for i: int in range(0, sim.n, 37):
			sig += " %.4f,%.4f" % [sim.pos[i].x, sim.pos[i].y]
		runs.append(sig)
	assert_str(runs[0]).is_equal(runs[1])
	assert_int(runs[0].length()).is_greater(20)


func test_a_death_frightens_the_raiders_around_it() -> void:
	var means: Array[float] = []
	for kill: bool in [false, true]:
		var sim := _sim()
		_empty_night(sim)
		for k: int in range(30):
			sim._add_raider(Vector2(20.0 + (k % 6) * 0.4, 32.0 + (k / 6) * 0.4))
			sim.courage[k] = 1.0
			sim.nerve[k] = 1.0
		if kill:
			for _j: int in range(4):
				sim._kill(0)
		_run(sim, 12)
		means.append(_mean_courage(sim))
	assert_float(means[1]).is_less(means[0] - 0.02)


func test_a_panicking_raider_runs_to_the_edge_and_tells_the_horde() -> void:
	var sim := _sim()
	_empty_night(sim)
	sim._add_raider(Vector2(6, 32))
	sim.courage[0] = 0.0
	sim._set_fleeing(0, true)
	sim.to_spawn = 1   # keep the night going while it runs
	sim._spawn_acc = -1e9
	_run(sim, 600)
	assert_int(sim.n).is_equal(0)
	assert_int(sim.routs).is_equal(1)
	assert_int(sim.survivors).is_equal(1)


func test_scouts_report_the_defences_they_see() -> void:
	var sim := _sim()
	sim._place("turret", Vector2i(44, 32))
	sim._build_flow()
	sim._start_night()
	sim.to_spawn = 1
	sim._spawn_acc = -1e9   # only scouts tonight
	var tries := 0
	while sim._seen.is_empty() and tries < 4000:
		sim._night_frame(DT)
		tries += 1
	assert_bool(sim._seen.has(Vector2i(44, 32)) or sim._seen.has(Vector2i(45, 32)) or sim._seen.has(Vector2i(51, 32))).is_true()


func test_a_slaughter_can_make_the_survivors_furious() -> void:
	var furious := 0
	for seed: int in range(12):
		var sim := _sim(seed)
		_empty_night(sim)
		for k: int in range(60):
			sim._add_raider(Vector2(20.0 + (k % 10) * 0.3, 30.0 + (k / 10) * 0.6))
			sim.caution[k] = 1
		sim._explode(Vector2(21.5, 31.5), 1.6, 1.0)
		for i: int in range(sim.n):
			if sim.fury[i] > 0.0:
				furious += 1
	assert_int(furious).is_greater(0)


func test_upgrades_apply_to_old_and_new_buildings() -> void:
	var sim := _sim()
	sim.scrap = 1000.0
	sim._place("wall", Vector2i(40, 30))
	assert_bool(sim.buy_upgrade("range")).is_true()
	assert_bool(sim.buy_upgrade("walls")).is_true()
	for st: Dictionary in sim.turrets:
		assert_float(float(st["range"])).is_equal(float(HordeSim.BUILD["turret"]["range"]) + 1.0)
	assert_float(float(sim.structures[Vector2i(40, 30)]["max_hp"])).is_equal(60.0)
	sim._place("wall", Vector2i(40, 31))
	assert_float(float(sim.structures[Vector2i(40, 31)]["hp"])).is_equal(60.0)
	sim.upgrades["range"] = 3
	assert_bool(sim.buy_upgrade("range")).is_false()


func test_the_horde_brings_sappers_against_walls_and_snipers_against_guns() -> void:
	var walls := _sim()
	walls.night = 3
	for x: int in range(30, 70):
		walls._place("wall", Vector2i(x, 20), true)
	walls._intel_share = 1.0
	walls.plan_wave()
	var guns := _sim()
	guns.night = 3
	for x: int in range(30, 50, 2):
		guns._place("turret", Vector2i(x, 20), true)
	guns._intel_share = 1.0
	guns.plan_wave()
	assert_float(walls.wave_weights[4]).is_greater(guns.wave_weights[4])
	assert_float(guns.wave_weights[2]).is_greater(walls.wave_weights[2])
	assert_str(walls.wave_reason).contains("walls")
	assert_str(guns.wave_reason).contains("guns")
	var total := 0.0
	for w: float in guns.wave_weights:
		total += w
	assert_float(total).is_equal_approx(1.0, 0.0001)
