class_name BoardView
extends Node2D
## Placeholder board renderer: draws an odd-r, pointy-top hex grid with code
## shapes until the pixel-art pass (M8). Presentation only: holds no game state.

signal cell_hovered(cell: Vector2i)

## Pixel size of one hex: width, height and vertical spacing between rows.
const HEX_W := 28
const HEX_H := 32
const ROW_STEP := 24

const COLOR_OPEN := Color("#2b3220")
const COLOR_EDGE := Color("#3b4329")
const COLOR_HOVER := Color("#ff7a2f")
const COLOR_BEACON := Color("#71b9ff")

var columns: int = 13
var rows: int = 11
var beacon_cell: Vector2i = Vector2i(6, 5)
var hovered: Vector2i = Vector2i(-1, -1)


func setup(width: int, height: int) -> void:
	columns = width
	rows = height
	beacon_cell = Vector2i(width / 2, height / 2)
	queue_redraw()


func pixel_size() -> Vector2i:
	return Vector2i(columns * HEX_W + HEX_W / 2, (rows - 1) * ROW_STEP + HEX_H)


func cell_center(cell: Vector2i) -> Vector2:
	var x := cell.x * HEX_W + HEX_W / 2.0 + (HEX_W / 2.0 if cell.y % 2 == 1 else 0.0)
	var y := cell.y * ROW_STEP + HEX_H / 2.0
	return Vector2(x, y)


## Nearest cell centre to a local point, or (-1, -1) if off the board.
func cell_at(local_point: Vector2) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_dist := INF
	var approx_row := int(local_point.y / ROW_STEP)
	for row: int in range(approx_row - 1, approx_row + 2):
		if row < 0 or row >= rows:
			continue
		for col: int in range(columns):
			var d := cell_center(Vector2i(col, row)).distance_squared_to(local_point)
			if d < best_dist:
				best_dist = d
				best = Vector2i(col, row)
	if best_dist > (HEX_H / 2.0) * (HEX_H / 2.0):
		return Vector2i(-1, -1)
	return best


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var cell := cell_at(to_local(get_global_mouse_position()))
		if cell != hovered:
			hovered = cell
			cell_hovered.emit(cell)
			queue_redraw()


func _draw() -> void:
	for row: int in range(rows):
		for col: int in range(columns):
			var cell := Vector2i(col, row)
			var fill := COLOR_OPEN
			if cell == beacon_cell:
				fill = COLOR_BEACON
			_draw_hex(cell_center(cell), fill, COLOR_EDGE)
	# Drawn last so neighbouring hexes cannot paint over parts of the outline.
	if hovered.x >= 0:
		_draw_outline(cell_center(hovered), COLOR_HOVER, 2.0)


func _draw_hex(center: Vector2, fill: Color, edge: Color) -> void:
	draw_colored_polygon(_hex_points(center), fill)
	_draw_outline(center, edge, 1.0)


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
