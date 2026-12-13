extends Node2D
## Owns the config, the GameState and the Sim, and runs the turn-based tick loop.
## The scene tree only displays core state and forwards input as commands.

const RELOAD_POLL_SECONDS := 1.0
## Real time per simulated tick while a turn plays out.
const TICK_SECONDS := 0.05
const BOARD_ORIGIN := Vector2(8, 22)
const PANEL_RECT := Rect2(394, 22, 238, 330)
const INK := Color("#efe8d2")
const DIM := Color("#b4ae98")
const ACCENT := Color("#ff7a2f")

var config: GameConfig
var sim: Sim
var state: GameState
var selected_id: int = -1
var ai_view: bool = true

var _config_stamp: int = 0
var _tick_timer: float = 0.0
var _log: Array[String] = []

var _board: BoardView
var _hud: Label
var _message: Label
var _log_label: Label
var _inspector: InspectorPanel
var _buttons: Dictionary = {}


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color("#11150b"))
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
	state = GameState.create(config, int(Time.get_unix_time_from_system() * 1000.0) % 1000000007)
	selected_id = -1
	_log.clear()
	_board.set_state(state)
	_add_log("Place %d sandbags near the beacon, then start wave 1." % state.sandbags_left)
	_refresh()


## Sends a command to the sim. A keeper action starts a turn, which then plays
## out tick by tick in _process.
func _command(command: Dictionary) -> void:
	_handle_events(sim.step(state, [command]))
	_tick_timer = 0.0
	_refresh()


func _process(delta: float) -> void:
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
						BoardView.MOOD_RESTLESS if d > 0 else BoardView.MOOD_SHAKEN)
			"panic":
				_board.add_float_text(e["cell"], "!", BoardView.MOOD_PANIC)
				var r := state.raider_by_id(int(e["id"]))
				if r:
					_add_log("%s panics!" % r.display_name())
			"rally":
				var r := state.raider_by_id(int(e["id"]))
				if r:
					_add_log("%s pulls itself together." % r.display_name())
			"sabotage":
				_board.add_float_text(state.beacon_cell, "-1", BoardView.MOOD_PANIC)
				var r := state.raider_by_id(int(e["id"]))
				_add_log("%s sabotages the beacon." % (r.display_name() if r else "A raider"))
			"sandbags":
				_add_log("Sandbags placed.")
			"night_started":
				_add_log("Wave %d: %d raiders inbound." % [e["wave"], e["count"]])
			"night_cleared":
				_add_log("Wave cleared. +%d HP. Place %d sandbags." % [
					config.integer("keeper.heal_between_nights", 3), state.sandbags_left])
			"game_over":
				var held := int(e["wave"]) - 1
				_add_log("%s You held %d wave%s." % [e["reason"], held, "" if held == 1 else "s"])


func _add_log(text: String) -> void:
	_log.push_front(text)
	if _log.size() > 5:
		_log.resize(5)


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
	if sim.can_place_sandbags(state, cell):
		_command({"type": "place_sandbags", "cell": cell})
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


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_F:
			_fire()
		KEY_R:
			_reload()
		KEY_SPACE, KEY_W:
			_wait()
		KEY_ENTER, KEY_KP_ENTER:
			_start_night()
		KEY_V:
			_toggle_ai_view()
		KEY_TAB:
			_cycle_selection()
		KEY_N:
			_new_game()
		_:
			return
	get_viewport().set_input_as_handled()


# --- UI --------------------------------------------------------------------------

func _build_ui() -> void:
	_board = BoardView.new()
	_board.position = BOARD_ORIGIN
	_board.cell_clicked.connect(_on_cell_clicked)
	_board.cell_hovered.connect(_on_cell_hovered)
	add_child(_board)

	var ui := Control.new()
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.size = get_viewport_rect().size
	var theme := Theme.new()
	theme.default_font_size = 11
	ui.theme = theme
	add_child(ui)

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
		["fire", "Fire", _fire], ["reload", "Reload", _reload], ["wait", "Wait", _wait],
		["start", "Start wave", _start_night], ["ai", "AI view", _toggle_ai_view],
		["new", "New map", _new_game],
	]:
		var button := Button.new()
		button.text = spec[1]
		button.custom_minimum_size = Vector2(0, 22)
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(spec[2])
		bar.add_child(button)
		_buttons[spec[0]] = button
	_buttons["ai"].toggle_mode = true
	_buttons["ai"].button_pressed = ai_view

	_message = Label.new()
	_message.position = Vector2(8, 330)
	_message.size = Vector2(380, 24)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD
	_message.add_theme_font_size_override("font_size", 10)
	_message.add_theme_color_override("font_color", DIM)
	ui.add_child(_message)

	_inspector = InspectorPanel.new()
	_inspector.position = PANEL_RECT.position
	_inspector.size = Vector2(PANEL_RECT.size.x, 262)
	ui.add_child(_inspector)

	_log_label = Label.new()
	_log_label.position = PANEL_RECT.position + Vector2(4, 266)
	_log_label.size = Vector2(PANEL_RECT.size.x - 8, PANEL_RECT.size.y - 266)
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
	var hud := "Wave %d   Turn %d   HP %d/%d   Ammo %s   Beacon %d/%d   Raiders %d" % [
		state.wave, state.turn(tpt), maxi(0, state.keeper_hp), state.keeper_max_hp, ammo,
		maxi(0, state.beacon_hp), state.beacon_max_hp, state.raiders.size()]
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
	_buttons["start"].visible = state.phase == GameState.PHASE_BUILD
	_buttons["start"].text = "Start wave %d" % state.wave
	_buttons["new"].text = "New game" if state.phase == GameState.PHASE_OVER else "New map"
	_buttons["ai"].button_pressed = ai_view

	var highlight := {}
	if state.keeper_can_act():
		highlight = sim.keeper_moves(state)
	elif state.phase == GameState.PHASE_BUILD and state.sandbags_left > 0:
		for i: int in range(state.grid.cell_count()):
			var cell := state.grid.cell_at_index(i)
			if sim.can_place_sandbags(state, cell):
				highlight[cell] = true
	_board.highlight = highlight
	_board.selected_id = selected_id
	_board.ai_view = ai_view
	_board.queue_redraw()

	_inspector.show_raider(selected)
	_log_label.text = "\n".join(_log)
	_refresh_message()


func _refresh_message() -> void:
	var text := ""
	match state.phase:
		GameState.PHASE_BUILD:
			text = ("Click open ground near the beacon to place sandbags (%d left)." % state.sandbags_left
				if state.sandbags_left > 0 else "Ready. Start the wave when you are (Enter).")
		GameState.PHASE_NIGHT:
			if not state.keeper_can_act():
				text = "Raiders are moving..."
			else:
				var selected := state.raider_by_id(selected_id)
				if selected == null:
					text = "Your turn: click a lit hex to move, or a raider to inspect and target it. Space waits, R reloads."
				elif sim.keeper_can_shoot(state, selected):
					text = "Click the selected raider again, or press F, to shoot."
				else:
					text = "No clear shot at that one. Move, reload or wait."
		_:
			text = (_log[0] if not _log.is_empty() else "") + "  Press N for a new game."
	var hovered := _board.hovered
	if hovered != TileGrid.NO_CELL:
		text = "[%d,%d] %s   " % [hovered.x, hovered.y, _terrain_name(state.grid.get_terrain(hovered))] + text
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
