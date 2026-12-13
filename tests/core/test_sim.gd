extends GdUnitTestSuite
## Sim: determinism, saves, turn flow and keeper commands.

var config: GameConfig
var sim: Sim


func before_test() -> void:
	config = GameConfig.load_files()
	sim = Sim.new(config)


## A simple scripted keeper: shoot the first raider it can, reload when empty,
## otherwise wait. Plays the build phase too. Returns the command it gave.
func _scripted_command(state: GameState) -> Dictionary:
	for r: RaiderState in state.raiders:
		if sim.keeper_can_shoot(state, r):
			return {"type": "shoot", "target": r.id}
	if state.keeper_ammo == 0:
		return {"type": "reload"}
	return {"type": "wait"}


func _play(seed_value: int, turns: int) -> Dictionary:
	var state := GameState.create(config, seed_value)
	sim.step(state, [{"type": "start_night"}])
	for i: int in range(turns):
		if state.phase == GameState.PHASE_BUILD:
			sim.step(state, [{"type": "start_night"}])
		elif state.phase == GameState.PHASE_NIGHT:
			sim.run_turn(state, _scripted_command(state))
	return state.to_dict()


func test_same_seed_and_commands_give_the_same_game() -> void:
	var a := _play(1234, 40)
	var b := _play(1234, 40)
	assert_str(_json(a)).is_equal(_json(b))


func test_different_seeds_give_different_games() -> void:
	assert_str(_json(_play(1, 10))).is_not_equal(_json(_play(2, 10)))


func test_save_round_trip_continues_identically() -> void:
	var state := GameState.create(config, 99)
	sim.step(state, [{"type": "start_night"}])
	for i: int in range(5):
		sim.run_turn(state, _scripted_command(state))
	var copy := GameState.from_dict(JSON.parse_string(_json(state.to_dict())))
	assert_str(_json(copy.to_dict())).is_equal(_json(state.to_dict()))
	for i: int in range(5):
		if state.phase != GameState.PHASE_NIGHT:
			break
		var cmd := _scripted_command(state)
		sim.run_turn(state, cmd)
		sim.run_turn(copy, cmd)
	assert_str(_json(copy.to_dict())).is_equal(_json(state.to_dict()))


func test_generated_map_keeps_every_cell_reachable() -> void:
	for seed_value: int in [1, 2, 3, 4, 5]:
		var state := GameState.create(config, seed_value)
		var reach := state.grid.reachable(state.beacon_cell, 999)
		for i: int in range(state.grid.cell_count()):
			var cell := state.grid.cell_at_index(i)
			if state.grid.is_passable(cell):
				assert_bool(reach.has(cell)).is_true()


func test_keeper_turn_runs_ten_ticks() -> void:
	var state := GameState.create(config, 5)
	sim.step(state, [{"type": "start_night"}])
	assert_bool(state.keeper_can_act()).is_true()
	sim.run_turn(state, {"type": "wait"})
	assert_int(state.tick).is_equal(10)
	assert_bool(state.keeper_can_act()).is_true()


func test_commands_mid_turn_are_rejected() -> void:
	var state := GameState.create(config, 5)
	sim.step(state, [{"type": "start_night"}])
	sim.step(state, [{"type": "wait"}])
	var events := sim.step(state, [{"type": "wait"}])
	assert_str(str(events[0]["type"])).is_equal("rejected")


func test_sandbags_only_near_the_beacon_and_limited() -> void:
	var state := GameState.empty(config, 5)
	assert_bool(sim.can_place_sandbags(state, Vector2i(0, 0))).is_false()
	sim.step(state, [{"type": "place_sandbags", "cell": state.beacon_cell + Vector2i(2, 0)}])
	sim.step(state, [{"type": "place_sandbags", "cell": state.beacon_cell + Vector2i(-2, 0)}])
	assert_int(state.grid.get_terrain(state.beacon_cell + Vector2i(2, 0))).is_equal(HexGrid.Terrain.SANDBAGS)
	assert_int(state.sandbags_left).is_equal(0)
	var events := sim.step(state, [{"type": "place_sandbags", "cell": state.beacon_cell + Vector2i(1, 0)}])
	assert_str(str(events[0]["type"])).is_equal("rejected")


func test_gunfire_tells_every_raider_where_the_keeper_is() -> void:
	var state := GameState.empty(config, 5)
	state.phase = GameState.PHASE_NIGHT
	var far := state.spawn_raider(config, "grunt", Vector2i(0, 0))
	var near := state.spawn_raider(config, "grunt", Vector2i(6, 3))
	sim.step(state, [{"type": "shoot", "target": near.id}])
	assert_vector(Belief.keeper_cell(far)).is_equal(state.keeper_cell)


func test_keeper_reload_heartens_raiders_who_see_it() -> void:
	var state := GameState.empty(config, 5)
	state.phase = GameState.PHASE_NIGHT
	state.keeper_ammo = 0
	var r := state.spawn_raider(config, "grunt", Vector2i(6, 2))
	sim.step(state, [{"type": "reload"}])
	assert_int(state.keeper_ammo).is_equal(state.keeper_max_ammo)
	assert_float(r.stance).is_greater(0.0)


func test_killing_the_last_raider_ends_the_night() -> void:
	var state := GameState.empty(config, 5)
	state.phase = GameState.PHASE_NIGHT
	var r := state.spawn_raider(config, "grunt", Vector2i(6, 3))
	r.hp = 1
	var events: Array[Dictionary] = []
	sim._damage_raider(state, r, events)
	assert_str(state.phase).is_equal(GameState.PHASE_BUILD)
	assert_int(state.wave).is_equal(2)


## Full float precision, so a round trip through text is exact.
func _json(data: Dictionary) -> String:
	return JSON.stringify(data, "", true, true)
