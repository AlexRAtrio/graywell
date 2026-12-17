extends GdUnitTestSuite
## Phone and tablet controls (game/rts/touch_input.gd): fingers pushed into
## the viewport as Godot would on a touch screen.

var game: Node


func before_test() -> void:
	game = auto_free(load("res://game/rts/horde_game.tscn").instantiate())
	add_child(game)
	await await_idle_frame()
	game.hud.title_screen.visible = false
	game.hud.overlay.visible = false
	game.hud.coach.enabled = false
	game.sim.scrap = 5000.0
	game._set_zoom(2)   # 1x: a tile is 16 screen pixels


## A row of n free cells near the beacon, with the camera on its first cell.
func _free_row(n: int) -> Vector2i:
	var b: Vector2i = game.sim.beacon
	for dy: int in range(-12, 13):
		for dx: int in range(-14, 10):
			var ok := true
			for k: int in range(n):
				if not game.sim.can_place("wall", b + Vector2i(dx + k, dy)):
					ok = false
					break
			if ok:
				var c := b + Vector2i(dx, dy)
				game.camera.position = Vector2(c) * 16.0 + Vector2(8, 8)
				return c
	return Vector2i(-1, -1)


## The screen point over cell c (the camera is centred on the screen).
func _screen(c: Vector2i) -> Vector2:
	return (Vector2(c) * 16.0 + Vector2(8, 8) - game.camera.position) * game.camera.zoom.x + Vector2(320, 180)


func _touch(index: int, at: Vector2, pressed: bool) -> void:
	var t := InputEventScreenTouch.new()
	t.index = index
	t.position = at
	t.pressed = pressed
	get_tree().root.push_input(t)


func _drag(index: int, from: Vector2, to: Vector2) -> void:
	var d := InputEventScreenDrag.new()
	d.index = index
	d.position = to
	d.relative = to - from
	get_tree().root.push_input(d)


func test_touch_mode_turns_on_with_a_finger() -> void:
	assert_bool(game.touch.active).is_false()
	_touch(0, Vector2(320, 180), true)
	_touch(0, Vector2(320, 180), false)
	assert_bool(game.touch.active).is_true()


func test_a_tap_builds_where_it_lands() -> void:
	var c := _free_row(1)
	assert_int(c.x).is_greater_equal(0)
	await await_idle_frame()
	_touch(0, _screen(c), true)
	_touch(0, _screen(c), false)
	assert_bool(game.sim.occupied(c)).is_true()


func test_dragging_a_wall_builds_the_whole_line() -> void:
	var c := _free_row(4)
	await await_idle_frame()
	var a := _screen(c)
	var b := _screen(c + Vector2i(3, 0))
	_touch(0, a, true)
	_drag(0, a, b)
	assert_int(game.touch.preview_cells().size()).is_equal(4)
	assert_bool(game.sim.occupied(c)).is_false()   # nothing built until the finger lifts
	_touch(0, b, false)
	for k: int in range(4):
		assert_bool(game.sim.occupied(c + Vector2i(k, 0))).is_true()


func test_lifting_on_the_tool_bar_cancels() -> void:
	var c := _free_row(1)
	await await_idle_frame()
	var a := _screen(c)
	var bar := Vector2(a.x, GameHud.H - 5)
	_touch(0, a, true)
	_drag(0, a, bar)
	_touch(0, bar, false)
	assert_bool(game.sim.occupied(c)).is_false()


func test_a_tap_on_a_tool_button_picks_it_and_builds_nothing() -> void:
	var before: int = game.sim.structures.size()
	var btn: Button = game.hud._tool_buttons["mine"]
	var p := btn.global_position + btn.size / 2.0
	# Godot turns a tap into a click for the HUD; do the same here.
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = p
	click.pressed = true
	get_tree().root.push_input(click)
	_touch(0, p, true)
	click = click.duplicate()
	click.pressed = false
	get_tree().root.push_input(click)
	_touch(0, p, false)
	assert_str(game.tool).is_equal("mine")
	assert_int(game.sim.structures.size()).is_equal(before)


func test_press_and_hold_sends_the_keeper() -> void:
	var c := _free_row(1)
	await await_idle_frame()
	game.sim._keeper_path.clear()
	_touch(0, _screen(c), true)
	await await_millis(700)
	assert_bool(game.sim._keeper_path.is_empty()).is_false()
	_touch(0, _screen(c), false)
	assert_bool(game.sim.occupied(c)).is_false()   # a hold doesn't build


func test_two_fingers_pan_and_pinch_zooms() -> void:
	game.camera.position = Vector2(800, 500)
	var zoom: int = game._zoom_index
	_touch(0, Vector2(200, 180), true)
	_touch(1, Vector2(440, 180), true)
	# Both fingers slide 32 px left (one event each): the map follows them.
	_drag(0, Vector2(200, 180), Vector2(168, 180))
	_drag(1, Vector2(440, 180), Vector2(408, 180))
	assert_float(game.camera.position.x).is_equal_approx(832.0, 0.01)
	assert_int(game._zoom_index).is_equal(zoom)
	# Spread them apart: one zoom step in.
	_drag(0, Vector2(168, 180), Vector2(128, 180))
	_drag(1, Vector2(408, 180), Vector2(448, 180))
	assert_int(game._zoom_index).is_equal(zoom + 1)
	_touch(0, Vector2(128, 180), false)
	_touch(1, Vector2(448, 180), false)
	assert_bool(game.touch.preview_cells().is_empty()).is_true()


func test_at_night_a_tap_uses_the_ability_and_a_drag_pans() -> void:
	game.sim._start_night()
	game.ability = "flare"
	await await_idle_frame()
	var p := Vector2(330, 190)
	_touch(0, p, true)
	_touch(0, p, false)
	assert_float(float(game.sim.cooldowns["flare"])).is_greater(0.0)
	game.camera.position = Vector2(800, 500)
	_touch(0, p, true)
	_drag(0, p, p + Vector2(40, 0))
	_touch(0, p + Vector2(40, 0), false)
	assert_float(game.camera.position.x).is_equal_approx(760.0, 0.01)


func test_touch_mode_has_a_big_menu_button_and_a_menu_that_fits() -> void:
	_touch(0, Vector2(320, 180), true)
	_touch(0, Vector2(320, 180), false)
	await await_idle_frame()
	var hud: GameHud = game.hud
	assert_bool(hud._big_menu.visible).is_true()
	for b: Button in hud._small_buttons:
		assert_bool(b.visible).is_false()
	assert_float(hud._big_menu.size.x).is_greater_equal(30.0)
	hud.toggle_menu()
	await await_idle_frame()
	await await_idle_frame()
	assert_bool(hud._menu_buttons["log"].visible).is_true()
	assert_bool(Rect2(0, 0, GameHud.W, GameHud.H).encloses(Rect2(hud.menu.position, hud.menu.size))).is_true()
