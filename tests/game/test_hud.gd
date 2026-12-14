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
	var top: Control = hud._top["beacon"].get_parent()
	game.sim._start_night()
	await await_idle_frame()
	await await_idle_frame()
	assert_float(top.get_combined_minimum_size().x).is_less_equal(GameHud.W - 10.0)
	for b: Button in hud._ability_buttons.values():
		assert_bool(screen.encloses(Rect2(b.global_position, b.size))).is_true()
