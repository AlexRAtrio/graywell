extends GdUnitTestSuite
## The HUD: icons, and the layout fitting the 640x360 screen.


func test_every_icon_is_11_by_11_and_drawn() -> void:
	for name: String in UiIcons.ART:
		var rows: Array = UiIcons.ART[name]
		assert_int(rows.size()).override_failure_message(name).is_equal(11)
		for row: String in rows:
			assert_int(row.length()).override_failure_message(name).is_equal(11)
		var img := UiIcons.get_icon(name).get_image()
		assert_bool(img.is_invisible()).override_failure_message(name).is_false()


func test_every_tool_and_ability_has_an_icon() -> void:
	for spec: Array in GameHud.TOOLS + GameHud.ABILITIES:
		assert_bool(UiIcons.ART.has(spec[2])).override_failure_message(spec[2]).is_true()


func test_layout_fits_the_screen() -> void:
	var game: Node = auto_free(load("res://game/rts/horde_game.tscn").instantiate())
	add_child(game)
	await await_idle_frame()
	await await_idle_frame()
	var hud: GameHud = game.hud
	hud.overlay.visible = false
	hud.help.visible = false
	await await_idle_frame()
	var screen := Rect2(0, 0, GameHud.W, GameHud.H)
	for b: Button in hud._tool_buttons.values():
		assert_bool(screen.encloses(Rect2(b.global_position, b.size))).is_true()
		assert_float(b.global_position.x + b.size.x).is_less(hud._start.global_position.x)
	var top: Control = hud._top["beacon"].get_parent().get_parent().get_parent()
	game.sim._start_night()
	await await_idle_frame()
	await await_idle_frame()
	assert_float(top.get_combined_minimum_size().x).is_less_equal(GameHud.W - 10.0)
	for b: Button in hud._ability_buttons.values():
		assert_bool(screen.encloses(Rect2(b.global_position, b.size))).is_true()


func test_the_drowned_city_is_playable() -> void:
	var m: Node2D = auto_free(load("res://game/rts/colony_map.gd").new())
	m.generate_city(HordeSim.MAP_W, HordeSim.MAP_H, 23)
	var sim := HordeSim.new()
	sim.setup(m.grid, m.beacon, 3, m.water_cells, m.bridge_cells)
	assert_int(sim.bridges.size()).is_greater_equal(4)
	for sp: Vector2i in sim.spawn_points:
		assert_int(sim.dist[sim.grid.index_of(sp)]).is_greater(0)


func test_every_tip_and_manual_page_has_text() -> void:
	for id: String in Coach.TIPS:
		assert_int(String(Coach.TIPS[id][1]).length()).is_greater(20)
	for topic: String in GameHud.MANUAL:
		assert_int(String(GameHud.MANUAL[topic]).length()).is_greater(50)


func test_a_full_tonight_panel_fits() -> void:
	var game: Node = auto_free(load("res://game/rts/horde_game.tscn").instantiate())
	add_child(game)
	await await_idle_frame()
	var hud: GameHud = game.hud
	hud.title_screen.visible = false
	game.sim.night = 4
	game.sim.weather = "fog"
	game.sim.noise = 3
	game.sim.wave_reason = "Answering your catapults: crushers, spitters. (a guess) Target: your catapult (south)."
	hud._refresh_day()
	await await_idle_frame()
	await await_idle_frame()
	var r := Rect2(hud._day.global_position, hud._day.size)
	assert_bool(Rect2(0, GameHud.TOP, GameHud.W, GameHud.H - GameHud.TOP - GameHud.BOTTOM).encloses(r)).is_true()


func test_shift_pans_the_camera_three_times_faster() -> void:
	var game_script: GDScript = load("res://game/rts/horde_game.gd")
	assert_float(game_script.pan_speed(true)).is_equal_approx(game_script.pan_speed(false) * 3.0, 0.001)
