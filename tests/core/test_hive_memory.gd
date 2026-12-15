extends GdUnitTestSuite
## Hive memory (core/hive/memory.gd): the base model by sector, attempts,
## the keeper's habits, saving, and the dawn debrief.

const DT := 1.0 / 60.0
const B := Vector2i(48, 32)


func _sim(seed: int = 7) -> HordeSim:
	var sim := HordeSim.new()
	sim.setup(TileGrid.new(HordeSim.MAP_W, HordeSim.MAP_H), B, seed)
	return sim


## Dusk without spawning anything: the memory's night, by hand.
func _dusk(sim: HordeSim) -> HiveMemory:
	sim.phase = "night"
	sim.hive.memory.night_started()
	return sim.hive.memory


func test_sectors_go_clockwise_from_north() -> void:
	var sim := _sim()
	var m := sim.hive.memory
	assert_int(m.sector_of(B + Vector2i(0, -10))).is_equal(0)
	assert_int(m.sector_of(B + Vector2i(10, 0))).is_equal(3)
	assert_int(m.sector_of(B + Vector2i(0, 10))).is_equal(6)
	assert_int(m.sector_of(B + Vector2i(-10, 0))).is_equal(9)
	assert_int(m.sector_of(B + Vector2i(5, -10))).is_equal(1)   # about 27 degrees: north-northeast
	for k: int in range(HiveMemory.SECTORS):
		var c := B + Vector2i((m.sector_dir(k) * 12.0).round())
		assert_int(m.sector_of(c)).is_equal(k)


func test_what_a_scout_sees_is_learned_at_dawn() -> void:
	var sim := _sim()
	sim._place("turret", B + Vector2i(8, 0), true)
	var m := _dusk(sim)
	m.scout_look(Vector2(B + Vector2i(12, 0)))
	assert_float(float(m.sector(3)["fire"])).is_equal(0.0)   # not home yet
	m.night_ended(1.0)
	var east := m.sector(3)
	assert_float(float(east["fire"])).is_greater(0.0)
	assert_float(float(east["reach"])).is_greater(8.0)
	assert_float(float(east["conf"])).is_greater(0.5)
	assert_float(float(m.sector(9)["conf"])).is_equal(0.0)
	assert_float(float(m.sector(9)["fire"])).is_equal(0.0)


func test_a_gun_nobody_saw_stays_unknown() -> void:
	var sim := _sim()
	sim._place("mg", B + Vector2i(8, 0), true)
	var m := _dusk(sim)
	m.night_ended(1.0)
	assert_float(float(m.sector(3)["fire"])).is_equal(0.0)
	assert_float(float(m.sector(3)["conf"])).is_equal(0.0)


func test_less_got_home_means_less_sure() -> void:
	var a := _sim()
	var b := _sim()
	for sim: HordeSim in [a, b]:
		sim._place("turret", B + Vector2i(8, 0), true)
		_dusk(sim).scout_look(Vector2(B + Vector2i(12, 0)))
	a.hive.memory.night_ended(1.0)
	b.hive.memory.night_ended(0.0)
	assert_float(float(a.hive.memory.sector(3)["conf"])).is_greater(float(b.hive.memory.sector(3)["conf"]))


func test_confidence_fades_without_news() -> void:
	var sim := _sim()
	sim._place("turret", B + Vector2i(8, 0), true)
	var m := _dusk(sim)
	m.scout_look(Vector2(B + Vector2i(12, 0)))
	m.night_ended(1.0)
	var c0 := float(m.sector(3)["conf"])
	_dusk(sim)
	m.night_ended(1.0)
	assert_float(float(m.sector(3)["conf"])).is_less(c0)
	assert_float(float(m.sector(3)["fire"])).is_greater(0.0)   # still believed


func test_walls_seen_count_as_hp_to_break() -> void:
	var sim := _sim()
	for y: int in range(-6, 7):
		sim._place("wall", B + Vector2i(-6, y), true)
		sim._place("wall", B + Vector2i(-9, y), true)
	var m := _dusk(sim)
	m.scout_look(Vector2(B + Vector2i(-12, 0)))
	m.night_ended(1.0)
	var west := m.sector(9)
	assert_int(int(west["walls"])).is_equal(2)
	assert_float(float(west["wall_hp"])).is_greater(float(HordeSim.BUILD["wall"]["hp"]))


func test_the_director_records_attempts_by_doctrine() -> void:
	var sim := _sim()
	var m := sim.hive.memory
	m.record_attempt({"night": 2, "doctrine": "probe", "sector": 4, "spent": 30, "damage": 12.0, "depth": 0.2, "breached": false})
	m.record_attempt({"night": 2, "doctrine": "hammer", "sector": 4, "spent": 300, "damage": 200.0, "depth": 0.7, "breached": true})
	assert_int(m.outcomes("probe").size()).is_equal(1)
	assert_int(m.outcomes("").size()).is_equal(2)
	var r: Dictionary = m.outcomes("hammer")[0]
	assert_bool(r["breached"]).is_true()
	assert_bool(r.has("profile")).is_true()


func test_without_a_director_each_hit_sector_is_an_assault() -> void:
	var sim := _sim()
	sim._place("wall", B + Vector2i(0, 8), true)
	var m := _dusk(sim)
	m.alien_lost(Vector2(B + Vector2i(0, 10)))
	sim._damage_structure(B + Vector2i(0, 8), 1000.0)
	m.night_ended(0.5)
	var a := m.outcomes("assault")
	assert_int(a.size()).is_equal(1)
	assert_int(int(a[0]["sector"])).is_equal(6)
	assert_int(int(a[0]["spent"])).is_equal(1)
	assert_bool(a[0]["breached"]).is_true()
	assert_str(m.debrief_lines[0]).contains("south")


func test_it_notices_the_keeper_running_to_the_first_attack() -> void:
	var sim := _sim()
	for night: int in range(2):
		sim._place("wall", B + Vector2i(10, 0), true)
		var m := _dusk(sim)
		sim.keeper["pos"] = Vector2(B)
		sim._night_time = 5.0
		sim._damage_structure(B + Vector2i(10, 0), 1.0)
		sim._night_time = 9.0
		sim.keeper["pos"] = Vector2(B + Vector2i(8, 0))
		m.tick(DT)
		m.night_ended(0.5)
	var h := sim.hive.memory.habits()
	assert_float(float(h["answers_first"])).is_equal(1.0)
	assert_float(float(h["answer_secs"])).is_equal_approx(4.0, 0.01)
	assert_str(sim.hive.memory.debrief_lines[2]).contains("keeper runs to the first attack")


func test_it_notices_you_building_where_it_hit() -> void:
	var sim := _sim()
	sim._place("wall", B + Vector2i(10, 0), true)
	var m := _dusk(sim)
	sim._damage_structure(B + Vector2i(10, 0), 1.0)
	m.night_ended(0.5)
	sim.phase = "day"
	sim._place("turret", B + Vector2i(11, 1), true)
	m.night_started()
	var h := m.habits()
	assert_float(float(h["reinforces_hit"])).is_greater(1.5)


func test_memory_survives_a_save() -> void:
	var sim := _sim()
	sim._place("turret", B + Vector2i(8, 0), true)
	var m := _dusk(sim)
	m.scout_look(Vector2(B + Vector2i(12, 0)))
	m.record_attempt({"night": 1, "doctrine": "probe", "sector": 3, "spent": 5, "damage": 0.0, "depth": 0.1, "breached": false})
	m.night_ended(1.0)
	sim.phase = "day"
	var saved := sim.save_state()
	var back := _sim()
	back.load_state(saved)
	var m2 := back.hive.memory
	assert_dict(m2.sector(3)).is_equal(m.sector(3))
	assert_int(m2.outcomes("probe").size()).is_equal(1)
	assert_int(m2.keeper_nights.size()).is_equal(1)
	assert_array(m2.debrief_lines).is_equal(m.debrief_lines)
	# A save from before memory existed still loads.
	saved.erase("hive_memory")
	var old := _sim()
	old.load_state(saved)
	assert_float(float(old.hive.memory.sector(3)["conf"])).is_equal(0.0)


func test_a_real_night_leaves_a_three_line_debrief() -> void:
	var sim := _sim()
	sim.night = 2
	sim._pick_spawn_points()
	sim._place("turret", B + Vector2i(0, 4), true)
	sim._place("turret", B + Vector2i(4, 0), true)
	sim._build_flow()
	sim._start_night()
	sim.to_spawn = 200
	for _f: int in range(60 * 240):
		sim._night_frame(DT)
		if sim.phase != "night":
			break
	if sim.phase == "night":
		sim.to_spawn = 0
		while sim.n > 0:
			sim._remove_raider(sim.n - 1)
		sim._end_night()
	var lines := sim.hive.memory.debrief_lines
	assert_int(lines.size()).is_equal(3)
	assert_str(lines[0]).starts_with("Tried:")
	assert_str(lines[1]).starts_with("Concluded:")
	assert_str(lines[2]).starts_with("Remembers:")
	assert_int(sim.hive.memory.keeper_nights.size()).is_equal(1)
