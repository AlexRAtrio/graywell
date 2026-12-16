extends GdUnitTestSuite
## The pause menu, saving and loading through the game, the title screen.


func before_test() -> void:
	Profile.dir = "user://test_profile"
	DirAccess.make_dir_recursive_absolute(Profile.dir)
	for f: String in [Profile.SAVE, Profile.AUTO, Profile.RUNS]:
		DirAccess.remove_absolute(Profile.path(f))


func after_test() -> void:
	for f: String in [Profile.SAVE, Profile.AUTO, Profile.RUNS]:
		DirAccess.remove_absolute(Profile.path(f))
	Profile.dir = "user://"


func _game() -> Node:
	var game: Node = auto_free(load("res://game/rts/horde_game.tscn").instantiate())
	add_child(game)
	await await_idle_frame()
	await await_idle_frame()
	game.hud.title_screen.visible = false
	game.hud.coach.enabled = false
	return game


func test_save_and_load_a_day() -> void:
	var game: Node = await _game()
	game.map_index = 1
	game._new_game()
	var sim: HordeSim = game.sim
	sim.scrap = 1000.0
	var c := Vector2i(sim.beacon) + Vector2i(5, 3)
	while not sim.can_place("turret", c):
		c += Vector2i(1, 0)
	sim._place("turret", c)
	assert_bool(game.save_game(Profile.SAVE)).is_true()
	var count := sim.structures.size()
	game._new_game()
	game.map_index = 0
	game._new_game()
	assert_bool(game.load_game(Profile.SAVE)).is_true()
	assert_int(game.map_index).is_equal(1)
	assert_int(game.sim.structures.size()).is_equal(count)
	assert_bool(game.sim.structures.has(c)).is_true()
	assert_bool(game.map.structures == game.sim.structures).is_true()


func test_menu_pauses_the_night_and_fits() -> void:
	var game: Node = await _game()
	var hud: GameHud = game.hud
	game.sim._start_night()
	hud.toggle_menu()
	await await_idle_frame()
	assert_bool(hud.menu.visible).is_true()
	assert_bool(hud.blocking()).is_true()
	assert_bool(hud._menu_buttons["save"].disabled).is_true()
	var screen := Rect2(0, 0, GameHud.W, GameHud.H)
	assert_bool(screen.encloses(Rect2(hud.menu.position, hud.menu.size))).is_true()
	var t: float = game.sim._night_time
	await await_idle_frame()
	await await_idle_frame()
	assert_float(game.sim._night_time).is_equal(t)
	hud._show_menu_page(true)
	await await_idle_frame()
	assert_bool(screen.encloses(Rect2(hud.menu.position, hud.menu.size))).is_true()
	hud.toggle_menu()
	assert_bool(hud.menu.visible).is_false()


func test_dawn_autosaves_and_a_loss_is_recorded() -> void:
	var game: Node = await _game()
	var sim: HordeSim = game.sim
	sim._start_night()
	await await_idle_frame()
	sim._end_night()
	await await_idle_frame()
	assert_bool(Profile.has_save(Profile.AUTO)).is_true()
	assert_int(int(Profile.read_save(Profile.AUTO)["sim"]["night"])).is_equal(2)
	sim._start_night()
	await await_idle_frame()
	sim.phase = "lost"
	await await_idle_frame()
	assert_int(Profile.list_runs().size()).is_equal(1)
	assert_bool(game.hud.overlay.visible).is_true()
	assert_int(game.hud._overlay_buttons.get_child_count()).is_equal(2)   # retry, title
	game.hud.show_title()
	assert_bool(game.hud._continue.visible).is_true()
	assert_str(game.hud._records.text).contains("Last runs")


func test_debug_map_is_hidden_from_release_builds() -> void:
	var game: Node = await _game()
	var debug_k := -1
	for k: int in range(game.MAPS.size()):
		if game.MAPS[k].get("debug", false):
			debug_k = k
	assert_int(debug_k).is_not_equal(-1)
	game.allow_debug_maps = true
	assert_bool(game.map_available(debug_k)).is_true()
	game.map_index = debug_k
	game._new_game()
	assert_bool(game.save_game(Profile.SAVE)).is_true()
	# A release export: the map can't be picked, and its saves don't load or show.
	game.allow_debug_maps = false
	assert_bool(game.map_available(debug_k)).is_false()
	assert_bool(game.map_available(0)).is_true()
	game.map_index = 0
	game._new_game()
	assert_bool(game.load_game(Profile.SAVE)).is_false()
	assert_int(game.map_index).is_equal(0)
	game.hud.show_title()
	assert_bool(game.hud._continue.visible).is_false()
