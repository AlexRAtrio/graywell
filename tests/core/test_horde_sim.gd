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


func test_lights_and_mgs_go_dark_without_enough_power() -> void:
	var sim := _sim()
	sim.scrap = 1000.0
	sim._place("light", Vector2i(44, 28))
	sim._place("light", Vector2i(52, 28))
	sim._place("mg", Vector2i(60, 40))
	assert_int(sim.power_use()).is_equal(6)
	assert_bool(sim.is_powered(Vector2i(60, 40))).is_false()   # furthest from the beacon
	sim._place("generator", Vector2i(44, 36))
	assert_bool(sim.is_powered(Vector2i(60, 40))).is_true()


func test_the_keeper_picks_up_caches_and_rescues_survivors() -> void:
	var sim := _sim()
	assert_int(sim.caches.size()).is_equal(HordeSim.CACHES_PER_DAY)
	assert_int(sim.stranded.size()).is_equal(HordeSim.SURVIVORS_PER_DAY)
	var cache: Dictionary = sim.caches[0]
	var before := sim.scrap
	sim.keeper["pos"] = Vector2(cache["cell"])
	sim._check_pickups()
	assert_float(sim.scrap).is_equal(before + int(cache["scrap"]))
	assert_int(sim.noise).is_equal(1)
	sim.keeper["pos"] = Vector2(sim.stranded[0])
	sim._check_pickups()
	assert_int(sim.crew).is_equal(1)
	sim._start_night()
	assert_int(sim.to_spawn).is_equal(roundi(HordeSim.WAVE_SIZE[0] * (1.0 + HordeSim.NOISE_PER_CACHE)))


func test_a_gunner_mans_a_gun_and_dies_with_it() -> void:
	var sim := _sim()
	sim.crew = 1
	var gun: Vector2i = sim.turrets[0]["cell"]
	assert_bool(sim.toggle_crew(gun)).is_true()
	assert_bool(sim.toggle_crew(sim.turrets[1]["cell"])).is_false()   # only one crew
	sim._damage_structure(gun, 1e6)
	assert_int(sim.crew).is_equal(0)
	assert_bool(sim.manned.is_empty()).is_true()


func test_free_crew_repair_at_night() -> void:
	var sim := _sim()
	sim.crew = 2
	var gun: Vector2i = sim.turrets[0]["cell"]
	sim.structures[gun]["hp"] = 10.0
	sim._crew_repair(1.0)
	assert_float(float(sim.structures[gun]["hp"])).is_equal(10.0 + HordeSim.REPAIR_RATE * 2.0)


func test_a_warband_gathers_outside_the_guns_then_charges_together() -> void:
	var sim := _sim()
	sim.night = 2
	sim._pick_spawn_points()
	sim._start_night()
	for band: Dictionary in sim.bands:
		if band.get("feint", false):
			band["weight"] = 0.0
	sim._scout_t = 1e9
	var k := 0
	while sim.bands[k].get("feint", false):
		k += 1
	assert_int(int(sim.bands[k]["stage"])).is_greater(0)
	var most := 0
	var charged := false
	for _f: int in range(60 * 60):
		sim._night_frame(DT)
		most = maxi(most, int(sim.bands[k]["gathered"]))
		for m: String in sim.messages:
			if m.contains("charging"):
				charged = true
		sim.messages.clear()
		if charged:
			break
	assert_int(most).is_greater_equal(15)
	assert_bool(charged).is_true()


func test_spitters_go_for_the_generator_first() -> void:
	var sim := _sim()
	sim.scrap = 1000.0
	sim._place("generator", Vector2i(30, 32))
	sim._place("turret", Vector2i(31, 34))
	assert_int(sim._sabotage_rank(Vector2i(30, 32))).is_less(sim._sabotage_rank(Vector2i(31, 34)))
	sim._start_night()
	sim.to_spawn = 1
	sim._spawn_acc = -1e9
	sim._scout_t = 1e9
	sim._add_raider(Vector2(26, 32))
	sim.kind[0] = 2
	sim.hp[0] = 100
	for _k: int in range(400):
		sim._type_actions(0, 2, sim.bucket_of[0])
	assert_bool(sim.structures.has(Vector2i(30, 32))).is_false()
	assert_bool(sim.structures.has(Vector2i(31, 34))).is_true()


func test_from_night_two_one_warband_feints_while_the_others_mass() -> void:
	var sim := _sim()
	sim.night = 3
	sim._pick_spawn_points()
	sim._start_night()
	var feints := 0
	for band: Dictionary in sim.bands:
		if band.get("feint", false):
			feints += 1
			assert_int(int(band["stage"])).is_equal(-1)
	assert_int(feints).is_equal(1)


func test_the_swarm_remembers_a_catapult_and_marks_it() -> void:
	var sim := _sim()
	sim.scrap = 1000.0
	sim._place("catapult", Vector2i(40, 32))
	sim.planner.add_threat_area(Vector2(40, 32), 3.0, 4.0)
	sim.planner.remember(1.0)
	sim.night = 2
	sim.plan_wave()
	assert_that(sim.marked).is_equal(Vector2i(40, 32))
	assert_str(sim.wave_reason).contains("catapult (west)")


func _one_alien(at: Vector2) -> HordeSim:
	var sim := _sim()
	sim._start_night()
	sim.to_spawn = 0
	sim._spawn_acc = -1e9
	sim._scout_t = 1e9
	sim._add_raider(at)
	sim.kind[0] = 0
	sim.scout[0] = 0
	sim.caution[0] = 5
	sim._refresh_pv()
	return sim


func test_an_alien_that_feels_too_safe_charges() -> void:
	var sim := _one_alien(Vector2(8, 32))
	sim.courage[0] = 1.0
	assert_int(sim.decide(0)).is_equal(HordeSim.Act.CHARGE)


func test_a_shaken_alien_holds_back_or_takes_the_careful_route() -> void:
	var sim := _one_alien(Vector2(8, 32))
	sim.courage[0] = 0.3
	assert_int(sim.decide(0)).is_in([HordeSim.Act.HOLD, HordeSim.Act.CAREFUL])


func test_a_comfortable_alien_does_the_most_useful_thing_in_its_band() -> void:
	var sim := _one_alien(Vector2(8, 32))
	sim.courage[0] = sim.comfort_target(0)
	var a := sim.decide(0)
	for o: Dictionary in sim.evaluate(0):
		if o["act"] == a:
			assert_bool(o["in_band"]).is_true()
	assert_int(a).is_not_equal(HordeSim.Act.HOLD)


func test_danger_and_light_lower_the_position_value() -> void:
	var sim := _one_alien(Vector2(8, 32))
	var quiet := sim.position_value(Vector2(8, 20))
	sim.planner.add_danger(Vector2(8, 20), 5.0, 1)
	sim._refresh_pv()
	assert_float(sim.position_value(Vector2(8, 20))).is_less(quiet)


func test_fog_shortens_gun_range_for_the_night_only() -> void:
	var sim := _sim()
	sim.scrap = 1000.0
	sim._place("turret", Vector2i(44, 32))
	var day_range: float = sim.turrets[0]["range"]
	sim.weather = "fog"
	sim._start_night()
	assert_float(float(sim.turrets[0]["range"])).is_less(day_range)
	sim.to_spawn = 0
	sim.n = 0
	sim._end_night()
	assert_float(float(sim.turrets[0]["range"])).is_equal_approx(day_range, 0.001)


func _river_sim() -> HordeSim:
	# A river down x = 20 with a bridge at y = 10..11.
	var sim := _sim()
	var water: Array[Vector2i] = []
	var bridge: Array[Vector2i] = []
	for y: int in range(sim.grid.height):
		var c := Vector2i(20, y)
		if y == 10 or y == 11:
			bridge.append(c)
			sim.grid.set_terrain(c, TileGrid.Terrain.OPEN)
		else:
			water.append(c)
			sim.grid.set_terrain(c, TileGrid.Terrain.ROCK)
	sim.water = water
	sim.bridges = sim._group_cells(bridge)
	sim._terrain_changed()
	return sim


func test_blowing_a_bridge_closes_it_and_drowns_whoever_is_on_it() -> void:
	var sim := _river_sim()
	sim.scrap = 100.0
	sim._start_night()
	sim.to_spawn = 0
	sim._spawn_acc = -1e9
	sim._add_raider(Vector2(20, 10))
	assert_bool(sim.blow_bridge(Vector2i(20, 11))).is_true()
	assert_int(sim.n).is_equal(0)
	assert_bool(sim.grid.is_passable(Vector2i(20, 10))).is_false()
	assert_float(sim.scrap).is_equal(100.0 - HordeSim.BRIDGE_BLOW_COST)


func test_snow_freezes_the_river_until_dawn() -> void:
	var sim := _river_sim()
	sim.weather = "snow"
	sim._start_night()
	assert_bool(sim.grid.is_passable(Vector2i(20, 30))).is_true()
	sim.to_spawn = 0
	sim.n = 0
	sim._end_night()
	assert_bool(sim.grid.is_passable(Vector2i(20, 30))).is_false()


func _kill_zone(sim: HordeSim) -> void:
	# Known deadly ground a few tiles ahead of x = 8, on the way to the beacon.
	for y: int in range(26, 39):
		for x: int in range(11, 22):
			sim.planner.known[sim.grid.index_of(Vector2i(x, y))] = 10.0
	sim._refresh_pv()


func test_alone_at_a_kill_zone_it_waits_for_the_others() -> void:
	var sim := _one_alien(Vector2(8, 32))
	sim.night = 3
	_kill_zone(sim)
	assert_int(sim.decide(0)).is_equal(HordeSim.Act.HOLD)


func test_a_crowd_at_a_kill_zone_charges_in_together() -> void:
	var sim := _one_alien(Vector2(8, 32))
	sim.night = 3
	_kill_zone(sim)
	for k: int in range(HordeSim.DAM_SIZE):
		sim._add_raider(Vector2(7.0 + (k % 5) * 0.4, 31.0 + (k / 5) * 0.4))
	assert_int(sim.decide(0)).is_equal(HordeSim.Act.CHARGE)
	var furious := 0
	for i: int in range(sim.n):
		if sim.fury[i] > 0.0:
			furious += 1
	assert_int(furious).is_greater(HordeSim.DAM_SIZE / 2)


func test_after_waiting_too_long_it_goes_round() -> void:
	var sim := _one_alien(Vector2(8, 32))
	sim.night = 3
	_kill_zone(sim)
	sim.dam_t[0] = HordeSim.DAM_PATIENCE + 1.0
	var a := sim.decide(0)
	assert_int(a).is_in([HordeSim.Act.CAREFUL, HordeSim.Act.HOLD])


func test_the_swarm_is_bolder_on_later_nights() -> void:
	var sim := _one_alien(Vector2(8, 32))
	var early := sim.comfort_target(0)
	sim.night = 6
	assert_float(sim.comfort_target(0)).is_less(early)


func test_the_overlords_roar_stops_the_rout() -> void:
	var sim := _one_alien(Vector2(30, 32))
	sim._add_raider(Vector2(32, 32))
	sim._set_fleeing(1, true)
	sim._roar(Vector2(30, 32))
	assert_bool(sim.fleeing[1] == 0).is_true()
	assert_float(sim.fury[1]).is_greater(0.0)


func test_guns_miss_in_the_dark_but_not_in_the_light() -> void:
	var hits := []
	for lit: bool in [false, true]:
		var sim := _sim()
		sim.scrap = 5000.0
		sim._place("turret", Vector2i(30, 10))
		if lit:
			sim._place("light", Vector2i(30, 12))
		_empty_night(sim)
		sim._refresh_pv()
		var got := 0
		for k: int in range(200):
			sim._add_raider(Vector2(30, 13))
			sim.hp[sim.n - 1] = 200
			var s: Dictionary = sim.turret_at(Vector2i(30, 10))
			s["target"] = sim.n - 1
			s["cooldown"] = 0.0
			var before: int = sim.hp[sim.n - 1]
			sim._shoot(s, 0.01, Color.WHITE)
			if sim.hp[sim.n - 1] < before:
				got += 1
		hits.append(got)
	assert_int(hits[0]).is_less(180)
	assert_int(hits[1]).is_equal(200)


func test_keeper_upgrades() -> void:
	var sim := _sim()
	sim.scrap = 5000.0
	var hp0 := sim.keeper_max_hp()
	var range0 := float(sim.keeper["range"])
	assert_bool(sim.buy_upgrade("k_armour")).is_true()
	assert_bool(sim.buy_upgrade("k_gun")).is_true()
	assert_bool(sim.buy_upgrade("k_morale")).is_true()
	assert_float(sim.keeper_max_hp()).is_greater(hp0)
	assert_float(sim.keeper_hp).is_equal_approx(sim.keeper_max_hp(), 0.01)
	assert_float(float(sim.keeper["range"])).is_greater(range0)
	assert_float(sim.gunner_rate()).is_greater(HordeSim.GUNNER_RATE)


func test_solid_walls_block_the_guns_sight() -> void:
	var sim := _sim()
	sim.solid_walls = true
	sim.scrap = 1000.0
	var gun := Vector2i(30, 10)
	sim._place("turret", gun)
	assert_bool(sim._sight(gun, Vector2(36, 10))).is_true()
	sim._place("wall", Vector2i(33, 10))
	assert_bool(sim._sight(gun, Vector2(36, 10))).is_false()
	assert_bool(sim._sight(gun, Vector2(30, 16))).is_true()
	assert_float(float(sim.structures[Vector2i(33, 10)]["max_hp"])).is_equal(float(HordeSim.BUILD["wall"]["hp"]) * HordeSim.SOLID_WALL_HP)
	sim.solid_walls = false
	assert_bool(sim._sight(gun, Vector2(36, 10))).is_true()


func test_a_massacre_makes_the_band_pull_back_and_come_again() -> void:
	var sim := _sim()
	sim.night = 2
	sim._start_night()
	for k: int in range(40):
		sim._add_raider(Vector2(sim.spawn_points[0]))
		sim.group[sim.n - 1] = 0
	var b: Dictionary = sim.bands[0]
	b["recent"] = HordeSim.REGROUP_LOSS + 1.0
	sim._update_bands(0.1)
	assert_float(float(b["regroup"])).is_greater(0.0)
	var back := 0
	for i: int in range(sim.n):
		if sim.holding[i] == 3:
			back += 1
	assert_int(back).is_greater_equal(40)
	sim._update_bands(HordeSim.REGROUP_MAX)
	var again := 0
	for i: int in range(sim.n):
		if sim.holding[i] == 0 and sim.courage[i] >= 0.8:
			again += 1
	assert_int(again).is_greater_equal(40)


func test_the_keeper_mans_a_gun_by_standing_at_it() -> void:
	var sim := _sim()
	sim.scrap = 1000.0
	var gun := Vector2i(30, 10)
	sim._place("turret", gun)
	assert_float(sim.post_rate(gun)).is_equal(1.0)
	sim.keeper_post = gun
	sim.keeper["pos"] = Vector2(30, 11)
	assert_bool(sim.keeper_mans(gun)).is_true()
	assert_float(sim.post_rate(gun)).is_equal(HordeSim.KEEPER_GUN_RATE)
	sim.keeper["pos"] = Vector2(30, 15)
	assert_bool(sim.keeper_mans(gun)).is_false()


func test_a_killbox_becomes_known_and_routes_bend() -> void:
	var sim := _sim()
	sim.night = 2
	sim._start_night()
	for k: int in range(40):
		sim._add_raider(Vector2(sim.spawn_points[0]))
		sim.group[sim.n - 1] = 0
	var box := Vector2(sim.beacon) + Vector2(12, 0)
	var b: Dictionary = sim.bands[0]
	b["recent"] = HordeSim.REGROUP_LOSS + 1.0
	b["where"] = box * 40.0
	b["wn"] = 40.0
	var before: float = sim.planner.known[sim.grid.index_of(Vector2i(box))]
	sim._update_bands(0.1)
	assert_float(sim.planner.known[sim.grid.index_of(Vector2i(box))]).is_greater(before + 4.0)


func test_rock_blocks_sight_too() -> void:
	var sim := HordeSim.new()
	var g := TileGrid.new(HordeSim.MAP_W, HordeSim.MAP_H)
	g.set_terrain(Vector2i(33, 10), TileGrid.Terrain.ROCK)
	sim.setup(g, Vector2i(48, 32), 7)
	sim.solid_walls = true
	assert_bool(sim._sight(Vector2i(30, 10), Vector2(36, 10))).is_false()
	assert_bool(sim._sight(Vector2i(30, 12), Vector2(36, 12))).is_true()


func test_after_a_killbox_the_band_comes_from_another_side() -> void:
	var sim := _sim()
	sim.night = 3
	sim._start_night()
	var box := Vector2(sim.beacon) + Vector2(8, 0)   # killbox east of the beacon
	for k: int in range(60):
		sim._add_raider(box + Vector2(4, float(k % 5) - 2.0))
		sim.group[sim.n - 1] = 0
	var b: Dictionary = sim.bands[0]
	b["recent"] = HordeSim.REGROUP_LOSS + 1.0
	b["where"] = box * 40.0
	b["wn"] = 40.0
	sim._update_bands(0.1)
	assert_bool(b.has("flank")).is_true()
	var ang := (Vector2(b["flank"]) - Vector2(sim.beacon)).angle()
	assert_float(absf(angle_difference(ang, 0.0))).is_greater(HordeSim.FLANK_AVOID - 0.01)
	# Walking there: after a while the band is nearer the flank than it was.
	var before := 0.0
	var m := 0
	for i: int in range(sim.n):
		if sim.holding[i] == 3:
			before += sim.pos[i].distance_to(Vector2(b["flank"]))
			m += 1
	for _s: int in range(1500):   # 25 s at 60 fps
		sim._night_frame(1.0 / 60.0)
	var after := 0.0
	var m2 := 0
	for i: int in range(sim.n):
		if sim.holding[i] == 3:
			after += sim.pos[i].distance_to(Vector2(b["flank"]))
			m2 += 1
	assert_float(after / maxf(1, m2)).is_less(before / maxf(1, m) * 0.7)


func test_a_catapult_covers_two_by_two_tiles() -> void:
	var sim := _sim()
	sim.scrap = 1000.0
	var c := Vector2i(40, 20)
	assert_bool(sim.can_place("catapult", c)).is_true()
	sim._place("catapult", c)
	for q: Vector2i in [c, c + Vector2i(1, 0), c + Vector2i(0, 1), c + Vector2i(1, 1)]:
		assert_bool(sim.occupied(q)).is_true()
		assert_int(sim.grid.get_terrain(q)).is_equal(TileGrid.Terrain.WALL)
		assert_that(sim.anchor_of(q)).is_equal(c)
	assert_bool(sim.structures.has(c + Vector2i(1, 1))).is_false()   # listed once, under its anchor
	assert_that(sim.catapults[-1]["pos"]).is_equal(Vector2(40.5, 20.5))
	# Nothing else can go on any of its cells, nor a catapult overlapping it.
	assert_bool(sim.can_place("wall", c + Vector2i(1, 1))).is_false()
	assert_bool(sim.can_place("catapult", c + Vector2i(1, 1))).is_false()
	assert_bool(sim.can_place("catapult", c + Vector2i(-1, -1))).is_false()
	# Too close to the beacon if any of its cells is.
	assert_bool(sim.can_place("catapult", sim.beacon + Vector2i(-2, -2))).is_false()


func test_hitting_any_catapult_cell_damages_it_and_destroying_it_frees_them_all() -> void:
	var sim := _sim()
	sim.scrap = 1000.0
	var c := Vector2i(40, 20)
	sim._place("catapult", c)
	var max_hp := float(sim.structures[c]["max_hp"])
	sim._damage_structure(c + Vector2i(1, 1), 10.0)
	assert_float(float(sim.structures[c]["hp"])).is_equal_approx(max_hp - 10.0, 0.001)
	# The planner sees every cell as a building to break through.
	sim._build_flow()
	assert_bool(sim.planner.structure_hp.has(c + Vector2i(1, 0))).is_true()
	sim._damage_structure(c + Vector2i(0, 1), 1e6)
	assert_bool(sim.structures.has(c)).is_false()
	assert_bool(sim.parts.is_empty()).is_true()
	for q: Vector2i in HordeSim.cells_of("catapult", c):
		assert_int(sim.grid.get_terrain(q)).is_equal(TileGrid.Terrain.OPEN)


func test_a_sapper_blast_hits_a_catapult_once() -> void:
	var sim := _sim()
	sim.scrap = 1000.0
	var c := Vector2i(40, 20)
	sim._place("catapult", c)
	sim.structures[c]["hp"] = 1000.0
	sim._sapper_blast(Vector2(40.5, 20.5))
	assert_float(float(sim.structures[c]["hp"])).is_equal_approx(1000.0 - HordeSim.SAPPER_DAMAGE, 0.001)


func test_crew_and_keeper_man_a_catapult_from_beside_it() -> void:
	var sim := _sim()
	sim.scrap = 1000.0
	sim.crew = 1
	var c := Vector2i(40, 20)
	sim._place("catapult", c)
	assert_bool(sim.toggle_crew(c + Vector2i(1, 1))).is_true()   # click any of its cells
	assert_bool(sim.manned.has(c)).is_true()
	var spot := sim.post_spot(c, Vector2i(45, 25))
	assert_that(spot).is_equal(c + Vector2i(2, 2))
	sim.keeper["pos"] = Vector2(spot)
	sim.keeper_post = c
	assert_bool(sim.keeper_mans(c)).is_true()
	# Sell by clicking a non-anchor cell.
	sim._sell(c + Vector2i(1, 0))
	assert_bool(sim.occupied(c + Vector2i(1, 1))).is_false()


func test_a_catapult_survives_a_save_and_load() -> void:
	var sim := _sim()
	sim.scrap = 1000.0
	var c := Vector2i(40, 20)
	sim._place("catapult", c)
	var d := sim.save_state()
	var sim2 := _sim()
	sim2.load_state(d)
	assert_that(sim2.anchor_of(c + Vector2i(1, 1))).is_equal(c)
	assert_int(sim2.catapults.size()).is_equal(1)
