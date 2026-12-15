extends GdUnitTestSuite
## The Hive (core/hive/): the Director, its doctrines and squads, pivots.

const DT := 1.0 / 60.0


func _sim(seed: int = 7) -> HordeSim:
	var sim := HordeSim.new()
	sim.setup(TileGrid.new(HordeSim.MAP_W, HordeSim.MAP_H), Vector2i(48, 32), seed)
	return sim


## A night with a turret east of the beacon and the given doctrine.
func _night(doctrine: String, night: int = 3) -> HordeSim:
	var sim := _sim()
	sim.night = night
	sim.scrap = 1000.0
	sim._place("turret", Vector2i(52, 32))
	sim._build_flow()
	sim.hive.director.doctrine = doctrine
	sim.hive.director._plan_entries()
	sim._start_night()
	sim._scout_t = 1e9
	return sim


func _run(sim: HordeSim, seconds: float) -> void:
	for _f: int in range(roundi(seconds / DT)):
		if sim.phase != "night":
			return
		sim._night_frame(DT)
		sim.messages.clear()


func test_the_sim_and_its_hive_free_each_other() -> void:
	var sim := _sim()
	var hive: WeakRef = weakref(sim.hive)
	var ref: WeakRef = weakref(sim)
	sim = null
	assert_object(ref.get_ref()).is_null()
	assert_object(hive.get_ref()).is_null()


func test_intel_and_marked_go_through_to_the_hive() -> void:
	var sim := _sim()
	sim._intel_share = 0.5
	assert_float(sim.hive.intel._intel_share).is_equal(0.5)
	sim.marked = Vector2i(3, 4)
	assert_that(sim.hive.intel.marked).is_equal(Vector2i(3, 4))


func test_dawn_picks_a_doctrine_and_says_so() -> void:
	var sim := _sim()
	sim.night = 1
	sim.plan_wave()
	assert_str(sim.hive.director.doctrine).is_equal("probe")
	assert_str(sim.wave_reason).contains(String(HiveDirector.PLAYBOOK["probe"]["tell"]))
	# Each planned sector comes in from the map edge on its own side.
	assert_int(sim.spawn_points.size()).is_greater_equal(2)
	for sp: Vector2i in sim.spawn_points:
		assert_bool(sim.grid.is_edge(sp)).is_true()


func test_the_wave_is_held_back_and_released_in_bursts() -> void:
	var sim := _night("hammer")
	var wave := sim.to_spawn
	var d := sim.hive.director
	assert_int(d._reserve).is_greater(wave / 5)
	_run(sim, 14.0)
	# The main body is out, the reserve is not: no steady stream.
	assert_int(d._reserve).is_greater(0)
	assert_int(sim.to_spawn).is_greater_equal(d._reserve)
	assert_bool(d._queue.is_empty()).is_true()


func test_a_massed_squad_charges_together() -> void:
	var sim := _night("hammer")
	var charged := 0
	for _f: int in range(roundi(70.0 / DT)):
		sim._night_frame(DT)
		sim.messages.clear()
		for m: Dictionary in sim.hive.log:
			if m["what"] == "charge":
				charged = maxi(charged, int(m["size"]))
		if charged > 0:
			break
	assert_int(charged).is_greater_equal(15)


func test_a_pincer_waits_for_both_sides() -> void:
	var sim := _night("pincer")
	var d := sim.hive.director
	assert_int(d.squads.size()).is_equal(2)
	var a := int(d.squads[0]["sector"])
	var b := int(d.squads[1]["sector"])
	assert_float(absf(angle_difference(d._angle(a), d._angle(b)))).is_greater(PI * 0.5)
	_run(sim, 70.0)
	assert_str(String(d.squads[0]["state"])).is_equal("assault")
	assert_str(String(d.squads[1]["state"])).is_equal("assault")


## Squad 0 attacking with `count` aliens around `at`, being cut down.
func _slaughter(sim: HordeSim, at: Vector2, count: int) -> int:
	var d := sim.hive.director
	var k := 0
	var sq: Dictionary = d.squads[k]
	sq["state"] = "assault"
	sq["since"] = sim._night_time - 10.0
	for j: int in range(count):
		sim._add_raider(at + Vector2(float(j % 5) - 2.0, float(j / 5 % 5) - 2.0) * 0.5)
		sim.group[sim.n - 1] = k
		sim.holding[sim.n - 1] = 2
	sq["recent"] = 40.0
	sq["where"] = at * 40.0
	sq["wn"] = 40.0
	return k


func test_a_squad_being_slaughtered_for_nothing_pivots_at_once() -> void:
	var sim := _night("hammer")
	sim.to_spawn = 0
	var d := sim.hive.director
	var at := Vector2(sim.beacon) + Vector2(10, 0)
	var k := _slaughter(sim, at, 30)
	var from := int(d.squads[k]["sector"])
	d._evaluate(k)       # first look: where they stand
	d._evaluate(k)       # 2 s later, no ground gained, 40 dead
	assert_int(int(d.squads[k]["pivots"])).is_equal(1)
	assert_int(int(d.squads[k]["sector"])).is_not_equal(from)
	# No pulling back to wait: they are already marching on the new side and
	# will attack as they arrive.
	assert_str(String(d.squads[k]["state"])).is_equal("assault")
	var marching := 0
	for i: int in range(sim.n):
		if sim.group[i] == k and sim.holding[i] == 3:
			marching += 1
	assert_int(marching).is_equal(30)
	var pivots := sim.hive.log.filter(func(m: Dictionary) -> bool: return m["what"] == "pivot")
	assert_int(pivots.size()).is_equal(1)
	# Where they died is remembered for the rest of the night.
	assert_float(sim.planner.known[sim.grid.index_of(Vector2i(at))]).is_greater(4.0)


func test_a_squad_that_is_getting_somewhere_does_not_pivot() -> void:
	var sim := _night("hammer")
	sim.to_spawn = 0
	var d := sim.hive.director
	var k := _slaughter(sim, Vector2(sim.beacon) + Vector2(14, 0), 30)
	d._evaluate(k)
	for i: int in range(sim.n):
		if sim.group[i] == k:
			sim.pos[i] -= Vector2(6, 0)     # 6 tiles nearer the beacon
	d._evaluate(k)
	assert_int(int(d.squads[k]["pivots"])).is_equal(0)


func test_a_wall_brings_crushers_and_bloaters_instead() -> void:
	var sim := _night("hammer")
	var d := sim.hive.director
	var at := Vector2(sim.beacon) + Vector2(-10, 0)
	for y: int in range(-4, 5):
		sim._place("wall", Vector2i(at) + Vector2i(1, y))
		sim._place("wall", Vector2i(at) + Vector2i(2, y))
	var k := _slaughter(sim, at, 30)
	d._pivot(k, 30)
	var helpers: Dictionary = d.squads.back()
	assert_str(String(helpers["role"])).is_equal("breakers")
	var q: Dictionary = d._queue.back()
	assert_int(int(q["left"])).is_greater(0)
	assert_bool(q.has("kinds")).is_true()


func test_late_in_the_night_the_rest_storms() -> void:
	var sim := _night("hammer")
	var d := sim.hive.director
	sim._night_time = HiveDirector.STORM_AT + 1.0
	d.tick(DT)
	var storm := sim.hive.log.filter(func(m: Dictionary) -> bool: return m["what"] == "storm")
	assert_int(storm.size()).is_equal(1)
	assert_int(d._reserve).is_equal(0)
	assert_int(d._queued()).is_equal(sim.to_spawn)
