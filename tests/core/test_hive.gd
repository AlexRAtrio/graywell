extends GdUnitTestSuite
## The Hive (core/hive/): the Director, its doctrines and squads, pivots.

const DT := 1.0 / 60.0


func _sim(seed: int = 7) -> HordeSim:
	var sim := HordeSim.new()
	sim.setup(TileGrid.new(HordeSim.MAP_W, HordeSim.MAP_H), Vector2i(48, 32), seed)
	sim.hive.director = HiveDirector.new(sim)   # these test the adaptive Director
	sim.hive.director._score_sectors()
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


func test_a_squad_being_slaughtered_for_nothing_sends_scouts_at_once() -> void:
	var sim := _night("hammer")
	sim.to_spawn = 0
	var d := sim.hive.director
	var at := Vector2(sim.beacon) + Vector2(10, 0)
	var k := _slaughter(sim, at, 30)
	var from := int(d.squads[k]["sector"])
	d._evaluate(k)       # first look: where they stand
	d._evaluate(k)       # 2 s later, no ground gained, 40 dead
	assert_int(int(d.squads[k]["pivots"])).is_equal(1)
	assert_str(String(d.squads[k]["state"])).is_equal("scouting")
	# Two scout parties run for two other sides, well apart, not next door.
	var scouts: Array = d.squads[k]["scouts"]
	assert_int(scouts.size()).is_equal(2)
	var sides: Array[int] = []
	for j: int in scouts:
		assert_str(String(d.squads[j]["role"])).is_equal("scout")
		var s := int(d.squads[j]["sector"])
		assert_int(absi(posmod(s - from + 6, HiveDirector.SECTORS) - 6)).is_greater(1)
		sides.append(s)
	assert_int(absi(posmod(sides[0] - sides[1] + 6, HiveDirector.SECTORS) - 6)).is_greater_equal(3)
	# Everyone is on the move at once: no standing about under the guns.
	var marching := 0
	var scouting := 0
	for i: int in range(sim.n):
		if sim.holding[i] == 3 and (sim.group[i] == k or scouts.has(int(sim.group[i]))):
			marching += 1
		if scouts.has(int(sim.group[i])):
			scouting += 1
	assert_int(marching).is_equal(30)
	assert_int(scouting).is_equal(2 * HiveDirector.SCOUTS_EACH)
	# Where they died is remembered for the rest of the night.
	assert_float(sim.planner.known[sim.grid.index_of(Vector2i(at))]).is_greater(4.0)


func test_they_strike_where_the_scouts_bled_least() -> void:
	var sim := _night("hammer")
	sim.to_spawn = 0
	var d := sim.hive.director
	d._reserve = 100
	var k := _slaughter(sim, Vector2(sim.beacon) + Vector2(10, 0), 30)
	d._evaluate(k)
	d._evaluate(k)
	var scouts: Array = d.squads[k]["scouts"]
	var good: int = scouts[1]
	var bad: int = scouts[0]
	# Both parties get their look; one is cut down, the other barely touched.
	for j: int in scouts:
		d.squads[j]["since"] = sim._night_time - HiveDirector.SCOUT_LOOK - 0.1
	d.squads[bad]["lost"] = 6
	d.squads[good]["lost"] = 1
	d.tick(0.016)
	# They run round, bunch up out of range for a moment, and go in as one.
	assert_str(String(d.squads[k]["state"])).is_equal("marching")
	assert_str(String(d.squads[k]["go"])).is_equal("massed")
	assert_int(int(d.squads[k]["sector"])).is_equal(int(d.squads[good]["sector"]))
	assert_float(float(d.squads[k]["speed"])).is_greater(1.0)
	assert_int(d._reserve).is_less(100)       # backed by the reserve
	assert_bool(sim.messages.any(func(m: String) -> bool: return m.contains("thin"))).is_true()


func test_an_attacking_squad_keeps_to_its_own_side() -> void:
	# A walled base with one gap on the far side: a squad attacking from the
	# east goes at the east wall, not round to the gap under the guns.
	var sim := _night("hammer")
	var d := sim.hive.director
	var b := sim.beacon
	for y: int in range(-6, 7):
		for x: int in range(-6, 7):
			if maxi(absi(x), absi(y)) == 6 and not (x == -6 and absi(y) <= 1):
				var c := b + Vector2i(x, y)
				if sim.grid.is_passable(c) and not sim.structures.has(c):
					sim._place("wall", c)
	d._refresh_lanes()
	var east := 3     # sector 3 = east (0 north, clockwise)
	var costs := d.lane(east)
	var start := b + Vector2i(14, 0)
	var c := start
	var w := HordeSim.MAP_W
	for step: int in range(80):
		var j := sim._downhill(costs, c.x, c.y)
		if j < 0:
			break
		c = Vector2i(j % w, j / w)
		# Never swings round past north or south of the beacon.
		assert_int(c.x).is_greater_equal(b.x - 1)
	assert_int(c.x).is_greater_equal(b.x - 1)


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


func test_a_broken_wall_brings_the_reserve_through_the_gap() -> void:
	var sim := _night("hammer")
	var d := sim.hive.director
	d._reserve = 200
	var k := _slaughter(sim, Vector2(sim.beacon) + Vector2(10, 0), 20)
	d.squads[k]["state"] = "assault"
	var east := Vector2i(int(sim.beacon.x) + 8, sim.beacon.y)
	d._aim(d.squads[k], 3)
	d.squads[k]["state"] = "assault"
	sim._place("wall", east, true)
	sim._damage_structure(east, 1e6)
	assert_int(d._reserve).is_less(200)
	assert_bool(sim.messages.any(func(m: String) -> bool: return m.contains("gap"))).is_true()


func test_it_goes_back_to_the_doctrine_that_hurt_you() -> void:
	var sim := _night("hammer")
	var d := sim.hive.director
	d.history.assign([
		{"night": 1, "doctrine": "probe", "damage": 0, "taken": 0},
		{"night": 2, "doctrine": "pincer", "damage": 30, "taken": 6},
		{"night": 3, "doctrine": "hammer", "damage": 0, "taken": 0},
		{"night": 4, "doctrine": "probe_exploit", "damage": 0, "taken": 1}])
	assert_str(d._learned_doctrine("probe_exploit")).is_equal("pincer")
