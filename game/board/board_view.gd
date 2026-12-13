class_name BoardView
extends Node2D
## Draws the board from GameState with code shapes until the pixel-art pass (M8):
## terrain, the keeper, raiders with their meter pips, the AI view, tracers and
## floating numbers. Presentation only: reads state, never changes it.

signal cell_hovered(cell: Vector2i)
signal cell_clicked(cell: Vector2i)

## Pixel size of one hex: width, height and vertical spacing between rows.
const HEX_W := 28
const HEX_H := 32
const ROW_STEP := 24

const COLOR_EDGE := Color("#4a5236")
const COLOR_HOVER := Color("#ff7a2f")
const TERRAIN_FILL := {
	TileGrid.Terrain.OPEN: Color("#39402a"),
	TileGrid.Terrain.ROCK: Color("#262622"),
	TileGrid.Terrain.RUINS: Color("#4d3d2c"),
	TileGrid.Terrain.SANDBAGS: Color("#39402a"),
	TileGrid.Terrain.BEACON: Color("#2f3d3b"),
}
const KEEPER_COLOR := Color("#3f74d8")
const RAIDER_COLORS := {
	"grunt": Color("#8a9a55"),
	"berserker": Color("#e0553a"),
	"sniper": Color("#a07fd0"),
}
const MOOD_BAND := Color("#86d86f")
const MOOD_SHAKEN := Color("#ff5d4c")
const MOOD_RESTLESS := Color("#71b9ff")
const MOOD_PANIC := Color("#ffd23a")

var state: GameState
var hovered: Vector2i = TileGrid.NO_CELL
var selected_id: int = -1
var ai_view: bool = true
## Cells to tint white: where the keeper can move, or where sandbags can go.
var highlight: Dictionary = {}
## How far the sim is between ticks (0..1), to smooth movement.
var tick_fraction: float = 0.0

var _fx: Array[Dictionary] = []
var _font: Font


func _ready() -> void:
	_font = ThemeDB.fallback_font


func set_state(new_state: GameState) -> void:
	state = new_state
	_fx.clear()
	queue_redraw()


func pixel_size() -> Vector2i:
	if state == null:
		return Vector2i.ZERO
	return Vector2i(state.grid.width * HEX_W + HEX_W / 2, (state.grid.height - 1) * ROW_STEP + HEX_H)


func cell_center(cell: Vector2i) -> Vector2:
	var x := cell.x * HEX_W + HEX_W / 2.0 + (HEX_W / 2.0 if cell.y % 2 == 1 else 0.0)
	var y := cell.y * ROW_STEP + HEX_H / 2.0
	return Vector2(x, y)


## Nearest cell centre to a local point, or NO_CELL if off the board.
func cell_at(local_point: Vector2) -> Vector2i:
	if state == null:
		return TileGrid.NO_CELL
	var best := TileGrid.NO_CELL
	var best_dist := INF
	var approx_row := int(local_point.y / ROW_STEP)
	for row: int in range(approx_row - 1, approx_row + 2):
		if row < 0 or row >= state.grid.height:
			continue
		for col: int in range(state.grid.width):
			var d := cell_center(Vector2i(col, row)).distance_squared_to(local_point)
			if d < best_dist:
				best_dist = d
				best = Vector2i(col, row)
	if best_dist > (HEX_H / 2.0) * (HEX_H / 2.0):
		return TileGrid.NO_CELL
	return best


## Where a raider is drawn, between hexes while it walks.
func raider_position(r: RaiderState) -> Vector2:
	var at := cell_center(r.cell)
	if r.action == RaiderState.ACTION_MOVE and not r.path.is_empty():
		var duration := maxf(1.0, float(r.action_until - r.step_started))
		var t := clampf((state.tick - r.step_started + tick_fraction) / duration, 0.0, 1.0)
		at = at.lerp(cell_center(r.path[0]), t)
	return at


static func mood_color(r: RaiderState) -> Color:
	if r.panicking:
		return MOOD_PANIC
	if r.in_band():
		return MOOD_BAND
	return MOOD_SHAKEN if r.offset() < 0 else MOOD_RESTLESS


# --- Effects -----------------------------------------------------------------

func add_float_text(cell: Vector2i, text: String, color: Color) -> void:
	_fx.append({"kind": "text", "pos": cell_center(cell) + Vector2(0, -18), "text": text,
		"color": color, "age": 0.0, "life": 0.9})


func add_tracer(from: Vector2i, to: Vector2i, color: Color) -> void:
	_fx.append({"kind": "tracer", "from": cell_center(from), "to": cell_center(to),
		"color": color, "age": 0.0, "life": 0.3})


func _process(delta: float) -> void:
	if _fx.is_empty():
		return
	for fx: Dictionary in _fx:
		fx["age"] = float(fx["age"]) + delta
	_fx = _fx.filter(func(fx: Dictionary) -> bool: return float(fx["age"]) < float(fx["life"]))
	queue_redraw()


# --- Input -------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var cell := cell_at(to_local(get_global_mouse_position()))
		if cell != hovered:
			hovered = cell
			cell_hovered.emit(cell)
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var cell := cell_at(to_local(get_global_mouse_position()))
		if cell != TileGrid.NO_CELL:
			cell_clicked.emit(cell)
			get_viewport().set_input_as_handled()


# --- Drawing -----------------------------------------------------------------

func _draw() -> void:
	if state == null:
		return
	var grid := state.grid
	for i: int in range(grid.cell_count()):
		var cell := grid.cell_at_index(i)
		var center := cell_center(cell)
		draw_colored_polygon(_hex_points(center), TERRAIN_FILL.get(grid.get_terrain(cell), Color.BLACK))
		_draw_outline(center, COLOR_EDGE, 1.0)
	for cell: Vector2i in highlight.keys():
		draw_colored_polygon(_hex_points(cell_center(cell)), Color(1, 1, 1, 0.16))
	var selected := state.raider_by_id(selected_id)
	if ai_view and selected != null and selected.decision != null:
		_draw_ai_view(selected.decision)
	for i: int in range(grid.cell_count()):
		var cell := grid.cell_at_index(i)
		_draw_terrain_detail(grid.get_terrain(cell), cell_center(cell))
	if ai_view and selected != null and selected.decision != null and not selected.decision.pick.is_empty():
		_draw_outline(cell_center(selected.decision.pick["cell"]), Color.WHITE, 2.0)
	if hovered != TileGrid.NO_CELL:
		_draw_outline(cell_center(hovered), COLOR_HOVER, 2.0)
	_draw_units(selected)
	_draw_fx()


func _draw_ai_view(record: DecisionRecord) -> void:
	for c: Dictionary in record.candidates:
		if c["kind"] != "move" and c["kind"] != "hold":
			continue
		var color := MOOD_BAND
		match record.classify(c):
			"scared":
				color = MOOD_SHAKEN
			"comfortable":
				color = MOOD_RESTLESS
		color.a = 0.35
		draw_colored_polygon(_hex_points(cell_center(c["cell"])), color)


func _draw_terrain_detail(terrain: int, c: Vector2) -> void:
	match terrain:
		TileGrid.Terrain.ROCK:
			draw_colored_polygon(PackedVector2Array([c + Vector2(-8, 5), c + Vector2(-6, -3),
				c + Vector2(0, -7), c + Vector2(7, -3), c + Vector2(9, 5)]), Color("#8a857b"))
			draw_colored_polygon(PackedVector2Array([c + Vector2(-3, -4), c + Vector2(0, -7),
				c + Vector2(5, -3), c + Vector2(1, -1)]), Color("#b5b0a5"))
		TileGrid.Terrain.RUINS:
			draw_rect(Rect2(c + Vector2(-9, -4), Vector2(5, 10)), Color("#ab7a5c"))
			draw_rect(Rect2(c + Vector2(3, -7), Vector2(5, 13)), Color("#ab7a5c"))
			draw_rect(Rect2(c + Vector2(-4, 2), Vector2(7, 4)), Color("#7d5340"))
		TileGrid.Terrain.SANDBAGS:
			for row: int in range(2):
				for k: int in range(3 - row):
					var p := c + Vector2(-8 + k * 6 + row * 3, 3 - row * 4)
					draw_rect(Rect2(p, Vector2(5, 4)), Color("#dcc68f"))
					draw_rect(Rect2(p + Vector2(0, 3), Vector2(5, 1)), Color("#a68e56"))
		TileGrid.Terrain.BEACON:
			draw_rect(Rect2(c + Vector2(-6, -8), Vector2(12, 14)), Color("#4f9a92"))
			draw_rect(Rect2(c + Vector2(-2, -12), Vector2(4, 4)), Color("#ffd23a"))
			var beacon_hp := 0.0 if state.beacon_max_hp <= 0 else float(state.beacon_hp) / state.beacon_max_hp
			draw_rect(Rect2(c + Vector2(-6, 8), Vector2(12 * beacon_hp, 2)), Color("#ffd23a"))


func _draw_units(selected: RaiderState) -> void:
	var units: Array = []
	units.append({"pos": cell_center(state.keeper_cell), "raider": null})
	for r: RaiderState in state.raiders:
		units.append({"pos": raider_position(r), "raider": r})
	units.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["pos"].y < b["pos"].y)
	for u: Dictionary in units:
		var pos: Vector2 = u["pos"]
		var r: RaiderState = u["raider"]
		if r == null:
			_draw_body(pos, KEEPER_COLOR, "K")
			continue
		if r == selected:
			_draw_brackets(pos)
		_draw_body(pos, RAIDER_COLORS.get(r.type, Color.GRAY), r.type.substr(0, 1).to_upper())
		_draw_meter(pos + Vector2(0, -13), r)


func _draw_body(pos: Vector2, color: Color, letter: String) -> void:
	draw_circle(pos + Vector2(0, 1), 7.5, Color(0, 0, 0, 0.55))
	draw_circle(pos, 7.0, color.darkened(0.45))
	draw_circle(pos, 5.5, color)
	draw_string(_font, pos + Vector2(-3.5, 3.5), letter, HORIZONTAL_ALIGNMENT_CENTER, 7, 9, Color("#11150b"))


func _draw_meter(at: Vector2, r: RaiderState) -> void:
	var half := 7.0
	draw_rect(Rect2(at + Vector2(-half - 1, -1.5), Vector2(half * 2 + 2, 3)), Color("#11150b"))
	var length := minf(half, absf(r.offset()) / 6.0)
	var color := mood_color(r)
	if length < 1.0:
		draw_rect(Rect2(at + Vector2(-1, -0.5), Vector2(2, 1)), color)
	elif r.offset() < 0:
		draw_rect(Rect2(at + Vector2(-length, -0.5), Vector2(length, 1)), color)
	else:
		draw_rect(Rect2(at + Vector2(0, -0.5), Vector2(length, 1)), color)
	draw_rect(Rect2(at + Vector2(-0.5, -1.5), Vector2(1, 3)), Color.WHITE)


func _draw_brackets(pos: Vector2) -> void:
	var color := COLOR_HOVER
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			var corner := pos + Vector2(10 * sx, 10 * sy)
			draw_line(corner, corner + Vector2(-4 * sx, 0), color, 1.5)
			draw_line(corner, corner + Vector2(0, -4 * sy), color, 1.5)


func _draw_fx() -> void:
	for fx: Dictionary in _fx:
		var t := float(fx["age"]) / float(fx["life"])
		var color: Color = fx["color"]
		if fx["kind"] == "tracer":
			color.a = 1.0 - t * 0.8
			draw_line(fx["from"], fx["to"], color, 1.5)
		else:
			color.a = 1.0 - t * t
			var pos: Vector2 = fx["pos"] + Vector2(0, -10 * t)
			var text: String = fx["text"]
			var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			draw_string_outline(_font, pos - Vector2(width / 2, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, 3, Color(0, 0, 0, color.a))
			draw_string(_font, pos - Vector2(width / 2, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, color)


func _draw_outline(center: Vector2, color: Color, width: float) -> void:
	var points := _hex_points(center)
	points.append(points[0])
	draw_polyline(points, color, width, true)


func _hex_points(center: Vector2) -> PackedVector2Array:
	var hw := HEX_W / 2.0
	var hh := HEX_H / 2.0
	var q := HEX_H / 4.0
	return PackedVector2Array([
		center + Vector2(0, -hh),
		center + Vector2(hw, -q),
		center + Vector2(hw, q),
		center + Vector2(0, hh),
		center + Vector2(-hw, q),
		center + Vector2(-hw, -q),
	])
