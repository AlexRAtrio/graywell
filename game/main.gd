extends Node2D
## Owns the config (and, from M1, the GameState and tick loop). The scene tree
## only displays core state and forwards input as commands.

const RELOAD_POLL_SECONDS := 1.0

var config: GameConfig
var _config_stamp: int = 0
var _board: BoardView
var _status: Label


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color("#11150b"))
	config = GameConfig.load_files()
	_config_stamp = _config_modified_time()
	_report_config_errors()
	_build_board()
	_build_ui()
	if OS.is_debug_build():
		_start_hot_reload()


func _build_board() -> void:
	_board = BoardView.new()
	_board.setup(config.integer("map.width", 13), config.integer("map.height", 11))
	var size := Vector2(_board.pixel_size())
	var viewport := get_viewport_rect().size
	_board.position = ((viewport - size) / 2.0).floor()
	_board.cell_hovered.connect(_on_cell_hovered)
	add_child(_board)


func _build_ui() -> void:
	_status = Label.new()
	_status.position = Vector2(6, 4)
	_status.add_theme_font_size_override("font_size", 12)
	_status.add_theme_color_override("font_color", Color("#efe8d2"))
	add_child(_status)
	_update_status("")


func _on_cell_hovered(cell: Vector2i) -> void:
	_update_status("" if cell.x < 0 else "cell %d,%d" % [cell.x, cell.y])


func _update_status(extra: String) -> void:
	var text := "GRAYWELL  M0  keeper hp %d  raider types %d" % [
		config.integer("keeper.hp"), config.raider_types().size()]
	if not config.is_valid():
		text += "  CONFIG ERRORS (see output)"
	if extra != "":
		text += "  |  " + extra
	_status.text = text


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
		print("Config reloaded")
		_update_status("config reloaded")
	else:
		push_warning("Config change ignored, it has errors:")
		for message: String in fresh.errors:
			push_warning("  " + message)


func _config_modified_time() -> int:
	return (FileAccess.get_modified_time(GameConfig.DEFAULT_BALANCE_PATH)
		+ FileAccess.get_modified_time(GameConfig.DEFAULT_RAIDERS_PATH))
