extends Node2D
## Owns the config, the GameState and the Sim, and runs the turn-based tick loop.
## The scene tree only displays core state and forwards input as commands.

const RELOAD_POLL_SECONDS := 1.0
## Real time per simulated tick while a turn plays out.
const TICK_SECONDS := 0.05
const PANEL_RECT := Rect2(396, 24, 238, 262)
const ZOOM_LEVELS: Array[float] = [0.75, 1.0, 1.5, 2.0, 3.0]
const PAN_SPEED := 260.0
const INK := Color("#efe8d2")
const DIM := Color("#b4ae98")
const ACCENT := Color("#ff7a2f")

var config: GameConfig
var sim: Sim
var state: GameState
var selected_id: int = -1
var ai_view: bool = true
## Day tool: "crates" builds, "keeper" repositions the keeper.
var build_tool: String = "crates"

var _config_stamp: int = 0
var _tick_timer: float = 0.0
var _log: Array[String] = []

var _board: IsoView
var _camera: Camera2D
var _level: Level
var _zoom_index: int = 1
var _dragging: bool = false
var _hud: Label
var _message: Label
var _log_label: Label
var _inspector: InspectorPanel
var _buttons: Dictionary = {}


func _ready() -> void:
	RenderingServer.set_default_clear_color(Palette.BACKGROUND)
	config = GameConfig.load_files()
	_config_stamp = _config_modified_time()
	_report_config_errors()
	sim = Sim.new(config)
	_build_ui()
	_new_game()
	if OS.is_debug_build():
		_start_hot_reload()


# --- Game flow -------------------------------------------------------------------

func _new_game() -> void:
	var map: Dictionary = config.balance.get("map", {})
	_level = Level.load_file(str(map.get("level", Level.DEFAULT_PATH)))
	for problem: String in _level.errors:
		push_error("Level: " + problem)
	state = GameState.create(config, int(Time.get_unix_time_from_system() * 1000.0) % 1000000007, _level)
	selected_id = -1
	_log.clear()
	_board.set_state(state, _level)
	_center_camera_on(_board.cell_center(state.keeper_cell))
	build_tool = "crates"
	_add_log("Night 1 of %d: %s. Build, then start the night." % [
		GameState.nights_to_win(config), Waves.preview_text(state.wave)])
	_refresh()


## Sends a command to the sim. A keeper action starts a turn, which then plays
## out tick by tick in _process.
func _command(command: Dictionary) -> void:
	_handle_events(sim.step(state, [command]))
	_tick_timer = 0.0
	_refresh()


func _process(delta: float) -> void:
	_pan_with_keys(delta)
	if state == null or state.phase != GameState.PHASE_NIGHT or state.turn_ticks_left <= 0:
		_board.tick_fraction = 0.0
		return
	_tick_timer += delta
	while _tick_timer >= TICK_SECONDS and state.turn_ticks_left > 0:
		_tick_timer -= TICK_SECONDS
		_handle_events(sim.step(state))
		_refresh()
	_board.tick_fraction = clampf(_tick_timer / TICK_SECONDS, 0.0, 1.0)
	_board.queue_redraw()


func _handle_events(events: Array[Dictionary]) -> void:
	for e: Dictionary in events:
		match str(e["type"]):
			"keeper_shot":
				var target := state.raider_by_id(int(e["target"]))
				var who := target.display_name() if target else "raider"
				_board.add_tracer(e["from"], e["to"], Color("#9fd0ff"))
				if not e["hit"]:
					_board.add_float_text(e["to"], "MISS", INK)
					_add_log("You miss the %s." % who)
				elif target:
					_add_log("You hit the %s." % who)
			"killed":
				_board.add_float_text(e["cell"], "-1", Color("#ff5d4c"))
				_add_log("%s %d down." % [str(e["raider_type"]).capitalize(), e["id"]])
				if int(e["id"]) == selected_id:
					selected_id = -1
			"keeper_reload":
				_add_log("You reload.")
			"keeper_wait":
				_add_log("You hold position.")
			"raider_shot":
				var shooter := state.raider_by_id(int(e["id"]))
				var who := shooter.display_name() if shooter else "A raider"
				_board.add_tracer(e["from"], e["to"], Color("#ffe27a"))
				if e["hit"]:
					_board.add_float_text(e["to"], "-1", Color("#ff5d4c"))
					_add_log("%s hits you." % who)
				else:
					_board.add_float_text(e["to"], "MISS", INK)
					_add_log("%s fires and misses." % who)
			"raider_reload":
				var r := state.raider_by_id(int(e["id"]))
				if r:
					_add_log("%s reloads." % r.display_name())
			"stance":
				var d := roundi(float(e["delta"]))
				if d != 0:
					_board.add_float_text(e["cell"], ("+%d" % d) if d > 0 else str(d),
						Palette.MOOD_RESTLESS if d > 0 else Palette.MOOD_SHAKEN)
			"panic":
				_board.add_float_text(e["cell"], "!", Palette.MOOD_PANIC)
				var r := state.raider_by_id(int(e["id"]))
				if r:
					_add_log("%s panics!" % r.display_name())
			"rally":
				var r := state.raider_by_id(int(e["id"]))
				if r:
					_add_log("%s pulls itself together." % r.display_name())
			"sabotage":
				_board.add_float_text(state.beacon_cell, "-1", Palette.MOOD_PANIC)
				var r := state.raider_by_id(int(e["id"]))
				_add_log("%s sabotages the beacon." % (r.display_name() if r else "A raider"))
			"built":
				_add_log("Crates built. %d scrap left." % e["scrap"])
			"removed":
				_add_log("Crates taken back. %d scrap." % e["scrap"])
			"keeper_placed":
				pass
			"scrap":
				if str(e["reason"]).begins_with("Killed"):
					_board.add_float_text(state.keeper_cell, "+%d scrap" % e["amount"], Palette.ACCENT)
			"night_started":
				_add_log("Night %d: %d raiders inbound. +%d scrap for calling it." % [
					e["wave"], e["count"], config.integer("economy.call_early_flat", 5)])
			"night_cleared":
				if state.phase == GameState.PHASE_BUILD:
					_add_log("Night %d cleared: +%d scrap, +%d HP. Next: %s." % [e["wave"], e["scrap"],
						config.integer("keeper.heal_between_nights", 3), Waves.preview_text(state.wave)])
			"game_over":
				if state.won:
					_add_log(str(e["reason"]))
				else:
					var held := int(e["wave"]) - 1
					_add_log("%s You held %d night%s." % [e["reason"], held, "" if held == 1 else "s"])


func _add_log(text: String) -> void:
	_log.push_front(text)
	if _log.size() > 4:
		_log.resize(4)


# --- Input -----------------------------------------------------------------------

func _on_cell_clicked(cell: Vector2i) -> void:
	var raider := state.raider_at(cell)
	if raider != null:
		if raider.id == selected_id and sim.keeper_can_shoot(state, raider):
			_fire()
			return
		selected_id = raider.id
		_refresh()
		return
	if state.keeper_can_act() and sim.keeper_moves(state).has(cell):
		_command({"type": "move", "cell": cell})
		return
	if state.phase == GameState.PHASE_BUILD:
		if build_tool == "keeper":
			if sim.can_place_keeper(state, cell):
				_command({"type": "place_keeper", "cell": cell})
				build_tool = "crates"
				_refresh()
			return
		if state.built.has(cell):
			_command({"type": "remove", "cell": cell})
			return
		if sim.can_build(state, "crates", cell):
			_command({"type": "build", "kind": "crates", "cell": cell})
			return
	selected_id = -1
	_refresh()


func _on_cell_hovered(_cell: Vector2i) -> void:
	_refresh_message()


func _fire() -> void:
	var target := state.raider_by_id(selected_id)
	if sim.keeper_can_shoot(state, target):
		_command({"type": "shoot", "target": selected_id})


func _reload() -> void:
	if state.keeper_can_act() and state.keeper_ammo < state.keeper_max_ammo:
		_command({"type": "reload"})


func _wait() -> void:
	if state.keeper_can_act():
		_command({"type": "wait"})


func _set_tool(tool: String) -> void:
	if state.phase == GameState.PHASE_BUILD:
		build_tool = tool
		_refresh()


func _start_night() -> void:
	if state.phase == GameState.PHASE_BUILD:
		_command({"type": "start_night"})


func _toggle_ai_view() -> void:
	ai_view = not ai_view
	_refresh()


func _cycle_selection() -> void:
	if state.raiders.is_empty():
		return
	var index := 0
	for i: int in range(state.raiders.size()):
		if state.raiders[i].id == selected_id:
			index = (i + 1) % state.raiders.size()
	selected_id = state.raiders[index].id
	_refresh()


# --- Camera ----------------------------------------------------------------------

func _center_camera_on(point: Vector2) -> void:
	_camera.position = point
	_clamp_camera()


func _clamp_camera() -> void:
	var rect := _board.map_rect()
	if rect.size == Vector2.ZERO:
		return
	_camera.position = _camera.position.clamp(rect.position, rect.end)


func _pan_with_keys(delta: float) -> void:
	var dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		dir.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		dir.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		dir.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		dir.y += 1
	if dir != Vector2.ZERO:
		_camera.position += dir.normalized() * PAN_SPEED * delta / _camera.zoom.x
		_clamp_camera()


func _set_zoom(index: int) -> void:
	_zoom_index = clampi(index, 0, ZOOM_LEVELS.size() - 1)
	_camera.zoom = Vector2.ONE * ZOOM_LEVELS[_zoom_index]
	_clamp_camera()


func _unhandled_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button != null:
		if button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_UP:
			_set_zoom(_zoom_index + 1)
		elif button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_set_zoom(_zoom_index - 1)
		elif button.button_index == MOUSE_BUTTON_RIGHT or button.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = button.pressed
		return
	var motion := event as InputEventMouseMotion
	if motion != null and _dragging:
		_camera.position -= motion.relative / _camera.zoom.x
		_clamp_camera()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_F:
			_fire()
		KEY_R:
			_reload()
		KEY_SPACE:
			_wait()
		KEY_ENTER, KEY_KP_ENTER:
			_start_night()
		KEY_1:
			_set_tool("crates")
		KEY_2:
			_set_tool("keeper")
		KEY_V:
			_toggle_ai_view()
		KEY_TAB:
			_cycle_selection()
		KEY_N:
			_new_game()
		KEY_C:
			_center_camera_on(_board.cell_center(state.keeper_cell))
		KEY_EQUAL, KEY_KP_ADD:
			_set_zoom(_zoom_index + 1)
		KEY_MINUS, KEY_KP_SUBTRACT:
			_set_zoom(_zoom_index - 1)
		_:
			return
	get_viewport().set_input_as_handled()


# --- UI --------------------------------------------------------------------------

func _build_ui() -> void:
	_board = IsoView.new()
	_board.cell_clicked.connect(_on_cell_clicked)
	_board.cell_hovered.connect(_on_cell_hovered)
	add_child(_board)
	_camera = Camera2D.new()
	_camera.zoom = Vector2.ONE * ZOOM_LEVELS[_zoom_index]
	add_child(_camera)
	_camera.make_current()

	var layer := CanvasLayer.new()
	add_child(layer)
	var ui := Control.new()
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.size = get_viewport_rect().size
	layer.add_child(ui)
	var top_strip := ColorRect.new()
	top_strip.color = Color(0, 0, 0, 0.55)
	top_strip.position = Vector2.ZERO
	top_strip.size = Vector2(640, 20)
	top_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(top_strip)
	var bottom_strip := ColorRect.new()
	bottom_strip.color = Color(0, 0, 0, 0.55)
	bottom_strip.position = Vector2(0, 298)
	bottom_strip.size = Vector2(640, 62)
	bottom_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(bottom_strip)
	var theme := Theme.new()
	theme.default_font_size = 11
	ui.theme = theme

	_hud = Label.new()
	_hud.position = Vector2(8, 3)
	_hud.add_theme_font_size_override("font_size", 12)
	_hud.add_theme_color_override("font_color", INK)
	ui.add_child(_hud)

	var bar := HBoxContainer.new()
	bar.position = Vector2(8, 302)
	bar.add_theme_constant_override("separation", 4)
	ui.add_child(bar)
	for spec: Array in [
		["fire", "Fire", _fire], ["reload", "Reload", _reload], ["wait", "End turn", _wait],
		["crates", "Crates", _set_tool.bind("crates")], ["keeper", "Move keeper", _set_tool.bind("keeper")],
		["start", "Start night", _start_night], ["ai", "AI view", _toggle_ai_view],
		["new", "Restart", _new_game],
	]:
		var button := Button.new()
		button.text = spec[1]
		button.custom_minimum_size = Vector2(0, 22)
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(spec[2])
		bar.add_child(button)
		_buttons[spec[0]] = button
	_buttons["crates"].toggle_mode = true
	_buttons["keeper"].toggle_mode = true
	_buttons["ai"].toggle_mode = true
	_buttons["ai"].button_pressed = ai_view

	_message = Label.new()
	_message.position = Vector2(8, 330)
	_message.size = Vector2(384, 28)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD
	_message.add_theme_font_size_override("font_size", 9)
	_message.add_theme_color_override("font_color", DIM)
	ui.add_child(_message)

	_inspector = InspectorPanel.new()
	_inspector.position = PANEL_RECT.position
	_inspector.size = PANEL_RECT.size
	ui.add_child(_inspector)

	_log_label = Label.new()
	_log_label.position = Vector2(396, 300)
	_log_label.size = Vector2(238, 58)
	_log_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	_log_label.clip_text = true
	_log_label.add_theme_font_size_override("font_size", 9)
	_log_label.add_theme_color_override("font_color", DIM)
	ui.add_child(_log_label)


func _refresh() -> void:
	if state.raider_by_id(selected_id) == null:
		selected_id = -1
	var tpt := sim.ticks_per_turn()
	var ammo := "▮".repeat(state.keeper_ammo) + "▯".repeat(state.keeper_max_ammo - state.keeper_ammo)
	var ap := "●".repeat(state.keeper_ap) + "○".repeat(maxi(0, state.keeper_max_ap - state.keeper_ap))
	var hud := "Night %d/%d   HP %d/%d   Ammo %s   Beacon %d/%d   Scrap %d" % [
		state.wave, GameState.nights_to_win(config), maxi(0, state.keeper_hp), state.keeper_max_hp, ammo,
		maxi(0, state.beacon_hp), state.beacon_max_hp, state.scrap]
	if state.phase == GameState.PHASE_NIGHT:
		hud += "   Turn %d   AP %s   Raiders %d" % [state.turn(tpt), ap, state.raiders.size()]
	if not config.is_valid():
		hud += "   CONFIG ERRORS"
	_hud.text = hud

	var night := state.phase == GameState.PHASE_NIGHT
	var selected := state.raider_by_id(selected_id)
	var can_fire := sim.keeper_can_shoot(state, selected)
	_buttons["fire"].visible = night
	_buttons["reload"].visible = night
	_buttons["wait"].visible = night
	_buttons["fire"].disabled = not can_fire
	_buttons["fire"].text = "Fire %d%%" % roundi(sim.keeper_hit_chance(state, selected) * 100) if can_fire else "Fire"
	_buttons["reload"].disabled = not state.keeper_can_act() or state.keeper_ammo >= state.keeper_max_ammo
	_buttons["wait"].disabled = not state.keeper_can_act()
	var day := state.phase == GameState.PHASE_BUILD
	_buttons["crates"].visible = day
	_buttons["keeper"].visible = day
	_buttons["crates"].text = "Crates %d" % sim.build_cost("crates")
	_buttons["crates"].button_pressed = build_tool == "crates"
	_buttons["keeper"].button_pressed = build_tool == "keeper"
	_buttons["start"].visible = day
	_buttons["start"].text = "Start night %d" % state.wave
	_buttons["new"].text = "New game" if state.phase == GameState.PHASE_OVER else "Restart"
	_buttons["ai"].button_pressed = ai_view

	var highlight := {}
	if state.keeper_can_act():
		highlight = sim.keeper_moves(state)
	elif state.phase == GameState.PHASE_BUILD and build_tool == "crates":
		for i: int in range(state.grid.cell_count()):
			var cell := state.grid.cell_at_index(i)
			if sim.can_build(state, "crates", cell) or state.built.has(cell):
				highlight[cell] = true
	_board.highlight = highlight
	_board.selected_id = selected_id
	_board.ai_view = ai_view
	_board.queue_redraw()

	_inspector.visible = selected != null
	_inspector.show_raider(selected)
	_log_label.text = "\n".join(_log)
	_refresh_message()


func _refresh_message() -> void:
	var text := ""
	match state.phase:
		GameState.PHASE_BUILD:
			var tonight := "Tonight: %s. " % Waves.preview_text(state.wave)
			if build_tool == "keeper":
				text = tonight + "Click any open tile to move the keeper there."
			elif state.scrap >= sim.build_cost("crates"):
				text = tonight + "Click lit ground to build crates (%d scrap), click your crates to take them back. 2 moves the keeper, Enter starts the night." % sim.build_cost("crates")
			else:
				text = tonight + "Out of scrap. Click your crates to take them back, or press Enter to start the night."
		GameState.PHASE_NIGHT:
			if not state.keeper_can_act():
				text = "Raiders are moving..."
			else:
				var selected := state.raider_by_id(selected_id)
				if selected == null:
					text = "Your turn, %d AP: click a lit tile to move, or a raider to inspect and target it. Moving, firing and reloading cost 1 AP. Space ends the turn." % state.keeper_ap
				elif sim.keeper_can_shoot(state, selected):
					text = "Click the selected raider again, or press F, to shoot."
				else:
					text = "No clear shot at that one. Move, reload or wait."
		_:
			text = (_log[0] if not _log.is_empty() else "") + "  Press N for a new game."
	var hovered := _board.hovered
	if hovered != TileGrid.NO_CELL:
		text = "%s   " % _terrain_name(state.grid.get_terrain(hovered)) + text
	_message.text = text


static func _terrain_name(terrain: int) -> String:
	match terrain:
		TileGrid.Terrain.ROCK:
			return "rock"
		TileGrid.Terrain.RUINS:
			return "ruins"
		TileGrid.Terrain.SANDBAGS:
			return "sandbags"
		TileGrid.Terrain.BEACON:
			return "beacon"
	return "open"


func _report_config_errors() -> void:
	for message: String in config.errors:
		push_error("Config: " + message)


# --- Debug hot reload of config/*.json -------------------------------------

func _start_hot_reload() -> void:
	var timer := Timer.new()
	timer.wait_time = RELOAD_POLL_SECONDS
	timer.autostart = true
	timer.timeout.connect(_poll_config)
	add_child(timer)


func _poll_config() -> void:
	var stamp := _config_modified_time()
	if stamp == _config_stamp:
		return
	_config_stamp = stamp
	var fresh := GameConfig.load_files()
	if fresh.is_valid():
		config = fresh
		sim.config = fresh
		print("Config reloaded")
		_add_log("Config reloaded.")
		_refresh()
	else:
		push_warning("Config change ignored, it has errors:")
		for message: String in fresh.errors:
			push_warning("  " + message)


func _config_modified_time() -> int:
	return (FileAccess.get_modified_time(GameConfig.DEFAULT_BALANCE_PATH)
		+ FileAccess.get_modified_time(GameConfig.DEFAULT_RAIDERS_PATH))
