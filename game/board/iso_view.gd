class_name IsoView
extends Node2D
## Draws the level isometrically from GameState: ground, buildings, rocks and
## pines standing up, units, meter pips, the AI view, tracers and floating
## numbers. Uses a sprite from res://art/ when one exists for a key, otherwise
## a placeholder shape. Presentation only: reads state, never changes it.

signal cell_hovered(cell: Vector2i)
signal cell_clicked(cell: Vector2i)

const TILE_W := 32
const TILE_H := 16
const ART_DIR := "res://art/"
## Height above the tile centre where a unit's chest is (tracers, numbers).
const UNIT_CHEST := Vector2(0, -9)

var state: GameState
var level: Level
var hovered: Vector2i = TileGrid.NO_CELL
var selected_id: int = -1
var ai_view: bool = true
## Tiles to highlight: where the keeper can move, or where crates can go.
var highlight: Dictionary = {}
## How far the sim is between ticks (0..1), to smooth movement.
var tick_fraction: float = 0.0
var time: float = 0.0

var _fx: Array[Dictionary] = []
var _font: Font
var _art: Dictionary = {}


func _ready() -> void:
	_font = ThemeDB.fallback_font
	_load_art()


func set_state(new_state: GameState, new_level: Level) -> void:
	state = new_state
	level = new_level
	_fx.clear()
	queue_redraw()


func _load_art() -> void:
	for key: String in ["snow", "snow2", "road", "ice", "wall", "rock", "pine", "ruins", "crates",
			"sandbags", "beacon", "keeper", "grunt", "berserker", "sniper"]:
		var path := ART_DIR + key + ".png"
		if ResourceLoader.exists(path):
			_art[key] = load(path)


# --- Geometry ----------------------------------------------------------------

## Screen position of a (possibly fractional) tile's centre, in local space.
static func to_screen(cell: Vector2) -> Vector2:
	return Vector2((cell.x - cell.y) * TILE_W / 2.0, (cell.x + cell.y) * TILE_H / 2.0)


static func to_cell(local_point: Vector2) -> Vector2i:
	var fx := (local_point.x / (TILE_W / 2.0) + local_point.y / (TILE_H / 2.0)) / 2.0
	var fy := (local_point.y / (TILE_H / 2.0) - local_point.x / (TILE_W / 2.0)) / 2.0
	return Vector2i(roundi(fx), roundi(fy))


func cell_center(cell: Vector2i) -> Vector2:
	return to_screen(Vector2(cell))


func cell_at(local_point: Vector2) -> Vector2i:
	if state == null:
		return TileGrid.NO_CELL
	var cell := to_cell(local_point)
	return cell if state.grid.in_bounds(cell) else TileGrid.NO_CELL


## Bounding box of the whole map in local space, objects included.
func map_rect() -> Rect2:
	if state == null:
		return Rect2()
	var w := state.grid.width
	var h := state.grid.height
	var left := to_screen(Vector2(0, h - 1)).x - TILE_W / 2.0
	var right := to_screen(Vector2(w - 1, 0)).x + TILE_W / 2.0
	var top := to_screen(Vector2(0, 0)).y - TILE_H / 2.0 - 40.0
	var bottom := to_screen(Vector2(w - 1, h - 1)).y + TILE_H / 2.0
	return Rect2(left, top, right - left, bottom - top)


## Fractional tile a raider stands on, between tiles while it walks.
func raider_tile(r: RaiderState) -> Vector2:
	var at := Vector2(r.cell)
	if r.action == RaiderState.ACTION_MOVE and not r.path.is_empty():
		var duration := maxf(1.0, float(r.action_until - r.step_started))
		var t := clampf((state.tick - r.step_started + tick_fraction) / duration, 0.0, 1.0)
		at = at.lerp(Vector2(r.path[0]), t)
	return at


func unit_screen(cell: Vector2i) -> Vector2:
	var r := state.raider_at(cell)
	return to_screen(raider_tile(r)) if r else cell_center(cell)


# --- Effects -----------------------------------------------------------------

func add_float_text(cell: Vector2i, text: String, color: Color) -> void:
	_fx.append({"kind": "text", "pos": cell_center(cell) + Vector2(0, -26), "text": text,
		"color": color, "age": 0.0, "life": 1.0})


func add_tracer(from: Vector2i, to: Vector2i, color: Color) -> void:
	_fx.append({"kind": "tracer", "from": cell_center(from) + UNIT_CHEST,
		"to": cell_center(to) + UNIT_CHEST, "color": color, "age": 0.0, "life": 0.3})


func _process(delta: float) -> void:
	time += delta
	for fx: Dictionary in _fx:
		fx["age"] = float(fx["age"]) + delta
	_fx = _fx.filter(func(fx: Dictionary) -> bool: return float(fx["age"]) < float(fx["life"]))
	queue_redraw()


# --- Input -------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var cell := cell_at(get_local_mouse_position())
		if cell != hovered:
			hovered = cell
			cell_hovered.emit(cell)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var cell := cell_at(get_local_mouse_position())
		if cell != TileGrid.NO_CELL:
			cell_clicked.emit(cell)
			get_viewport().set_input_as_handled()


# --- Drawing -----------------------------------------------------------------

func _draw() -> void:
	if state == null or level == null:
		return
	var grid := state.grid
	var selected := state.raider_by_id(selected_id)
	var record: DecisionRecord = selected.decision if selected != null else null

	# Ground, then flat overlays on it.
	for i: int in range(grid.cell_count()):
		_draw_ground(grid.cell_at_index(i))
	for cell: Vector2i in highlight.keys():
		_fill_tile(cell, Color(1, 1, 1, 0.14))
		_outline_tile(cell, Color(1, 1, 1, 0.35), 1.0)
	if ai_view and record != null:
		_draw_ai_view(record)
	if hovered != TileGrid.NO_CELL:
		_outline_tile(hovered, Palette.ACCENT, 1.5)

	# Everything standing up, back to front.
	var items: Array[Dictionary] = []
	for i: int in range(grid.cell_count()):
		var cell := grid.cell_at_index(i)
		var key := _object_key(cell)
		if key != "":
			items.append({"depth": cell.x + cell.y, "x": float(cell.x), "kind": key, "cell": cell})
	items.append({"depth": state.keeper_cell.x + state.keeper_cell.y + 0.5,
		"x": float(state.keeper_cell.x), "kind": "keeper", "pos": Vector2(state.keeper_cell)})
	for r: RaiderState in state.raiders:
		var tile := raider_tile(r)
		items.append({"depth": tile.x + tile.y + 0.5, "x": tile.x, "kind": "raider", "pos": tile, "raider": r})
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(a["depth"], b["depth"]):
			return a["depth"] < b["depth"]
		return a["x"] < b["x"])
	for item: Dictionary in items:
		match str(item["kind"]):
			"keeper":
				_draw_unit(to_screen(item["pos"]), Palette.KEEPER, "keeper", 1.0)
			"raider":
				var r: RaiderState = item["raider"]
				_draw_unit(to_screen(item["pos"]), Palette.raider(r.type), r.type, 1.0)
			_:
				_draw_object(item["kind"], item["cell"])

	# Units seen through whatever stands in front of them, then their pips.
	_draw_unit_ghost(cell_center(state.keeper_cell), Palette.KEEPER)
	for r: RaiderState in state.raiders:
		var pos := to_screen(raider_tile(r))
		_draw_unit_ghost(pos, Palette.raider(r.type))
		if r == selected:
			_draw_brackets(pos + Vector2(0, -8))
		_draw_meter(pos + Vector2(0, -24), r)
	if ai_view and record != null and not record.pick.is_empty():
		_outline_tile(record.pick["cell"], Color.WHITE, 1.5)
	_draw_fx()


func _object_key(cell: Vector2i) -> String:
	match level.symbol(cell):
		"#":
			return "wall"
		"R":
			return "rock"
		"T":
			return "pine"
		"r":
			return "ruins"
		"c":
			return "crates"
		"s":
			return "sandbags"
		"B":
			return "beacon"
	# Structures the keeper built.
	if state.built.has(cell):
		return str(state.built[cell])
	if state.grid.get_terrain(cell) == TileGrid.Terrain.SANDBAGS:
		return "sandbags"
	return ""


func _draw_ground(cell: Vector2i) -> void:
	var key := "snow2" if _art.has("snow2") and hash(cell) % 3 == 0 else "snow"
	match level.symbol(cell):
		",":
			key = "road"
		"~":
			key = "ice"
	if _art.has(key):
		_draw_sprite(key, cell_center(cell))
		return
	var base: Color = {"snow": Color("#7d8995"), "road": Color("#5a5650"), "ice": Color("#6e93a8")}[key]
	# Cheap per-tile variation so the snow doesn't look like a board.
	var h := hash(cell) % 7
	_fill_tile(cell, base.lightened(h * 0.012).darkened(0.03 if (cell.x + cell.y) % 2 == 0 else 0.0))


func _draw_object(key: String, cell: Vector2i) -> void:
	var c := cell_center(cell)
	if _art.has(key):
		# Object sprites carry their outline one row below the floor diamond.
		_draw_sprite(key, c + Vector2(0, 1))
		if key == "beacon":
			_draw_beacon_status(c + Vector2(0, -55))
		return
	match key:
		"wall":
			_draw_block(c, 22.0, Color("#5c5751"), Color("#46423d"), Color("#8a847b"))
		"rock":
			_draw_block(c + Vector2(0, 1), 12.0, Color("#55524c"), Color("#3f3d39"), Color("#8b877e"), 0.8)
		"ruins":
			_draw_block(c + Vector2(-5, 2), 9.0, Color("#6d5a48"), Color("#54453a"), Color("#8f7a62"), 0.45)
			_draw_block(c + Vector2(5, -1), 5.0, Color("#6d5a48"), Color("#54453a"), Color("#8f7a62"), 0.4)
		"crates":
			_draw_block(c + Vector2(-3, 1), 8.0, Color("#8a6238"), Color("#6b4a29"), Color("#b0844f"), 0.4)
			_draw_block(c + Vector2(4, -1), 6.0, Color("#8a6238"), Color("#6b4a29"), Color("#b0844f"), 0.35)
		"sandbags":
			_draw_block(c, 6.0, Color("#a69064"), Color("#86734d"), Color("#cdb886"), 0.75)
		"pine":
			draw_rect(Rect2(c + Vector2(-1, -10), Vector2(2, 10)), Color("#3a2c22"))
			for k: int in range(3):
				var y := -12.0 - k * 7.0
				var w := 8.0 - k * 2.0
				draw_colored_polygon(PackedVector2Array([c + Vector2(-w, y + 4), c + Vector2(w, y + 4),
					c + Vector2(0, y - 6)]), Color("#2f3d36").lightened(k * 0.05))
				draw_line(c + Vector2(-w, y + 4), c + Vector2(0, y - 6), Color("#c9d3d6", 0.6), 1.0)
		"beacon":
			_draw_block(c, 6.0, Color("#3d4f52"), Color("#2c3a3c"), Color("#5a7376"), 0.7)
			draw_rect(Rect2(c + Vector2(-1.5, -36), Vector2(3, 32)), Color("#4f9a92"))
			draw_line(c + Vector2(-6, -8), c + Vector2(0, -30), Color("#4f9a92"), 1.0)
			draw_line(c + Vector2(6, -8), c + Vector2(0, -30), Color("#4f9a92"), 1.0)
			_draw_beacon_status(c + Vector2(0, -38))


## The beacon's blinking lamp at `lamp`, and its HP bar under the tile.
func _draw_beacon_status(lamp: Vector2) -> void:
	var blink := 0.5 + 0.5 * sin(time * 3.0)
	draw_circle(lamp, 2.0, Color("#ffd23a", 0.5 + 0.5 * blink))
	draw_circle(lamp, 7.0, Color("#ffd23a", 0.15 * blink))
	var base := lamp + Vector2(0, 55.0 if _art.has("beacon") else 38.0)
	var hp := 0.0 if state.beacon_max_hp <= 0 else float(state.beacon_hp) / state.beacon_max_hp
	draw_rect(Rect2(base + Vector2(-8, 6), Vector2(16, 2)), Color(0, 0, 0, 0.6))
	draw_rect(Rect2(base + Vector2(-8, 6), Vector2(16 * hp, 2)), Color("#ffd23a"))


## An isometric box on a tile: `scale` shrinks its footprint.
func _draw_block(c: Vector2, height: float, left: Color, right: Color, top: Color, scale: float = 1.0) -> void:
	var hw := TILE_W / 2.0 * scale
	var hh := TILE_H / 2.0 * scale
	var n := c + Vector2(0, -hh)
	var e := c + Vector2(hw, 0)
	var s := c + Vector2(0, hh)
	var w := c + Vector2(-hw, 0)
	var up := Vector2(0, -height)
	draw_colored_polygon(PackedVector2Array([w, s, s + up, w + up]), left)
	draw_colored_polygon(PackedVector2Array([s, e, e + up, s + up]), right)
	draw_colored_polygon(PackedVector2Array([n + up, e + up, s + up, w + up]), top)


func _draw_unit(pos: Vector2, color: Color, key: String, alpha: float) -> void:
	if _art.has(key):
		draw_set_transform(pos + Vector2(0, 1), 0.0, Vector2(1, 0.5))
		draw_circle(Vector2.ZERO, 6.0, Color(0, 0, 0, 0.35 * alpha))
		draw_set_transform(Vector2.ZERO)
		# Unit sprites stand on the tile centre, not its south corner.
		var tex: Texture2D = _art[key]
		var at := pos + Vector2(-tex.get_width() / 2.0, 2.0 - tex.get_height())
		draw_texture(tex, at, Color(1, 1, 1, alpha))
		return
	draw_set_transform(pos + Vector2(0, 0), 0.0, Vector2(1, 0.5))
	draw_circle(Vector2.ZERO, 6.0, Color(0, 0, 0, 0.4 * alpha))
	draw_set_transform(Vector2.ZERO)
	var body := color
	body.a = alpha
	var dark := color.darkened(0.5)
	dark.a = alpha
	draw_rect(Rect2(pos + Vector2(-3, -6), Vector2(2, 6)), dark)
	draw_rect(Rect2(pos + Vector2(1, -6), Vector2(2, 6)), dark)
	draw_rect(Rect2(pos + Vector2(-4, -14), Vector2(8, 9)), body)
	draw_rect(Rect2(pos + Vector2(-3, -19), Vector2(6, 5)), Color("#e3b387", alpha))
	draw_rect(Rect2(pos + Vector2(-3, -20), Vector2(6, 2)), dark)


## Faint outline of a unit drawn over everything, so walls don't hide it.
func _draw_unit_ghost(pos: Vector2, color: Color) -> void:
	var c := color
	c.a = 0.35
	draw_rect(Rect2(pos + Vector2(-4, -20), Vector2(8, 20)), c, false, 1.0)


func _draw_sprite(key: String, anchor: Vector2) -> void:
	var tex: Texture2D = _art[key]
	# Sprites are anchored bottom-centre on the tile's south corner area:
	# the image's bottom sits TILE_H / 2 below the tile centre.
	draw_texture(tex, anchor + Vector2(-tex.get_width() / 2.0, TILE_H / 2.0 - tex.get_height()))


func _draw_meter(at: Vector2, r: RaiderState) -> void:
	var half := 7.0
	draw_rect(Rect2(at + Vector2(-half - 1, -1.5), Vector2(half * 2 + 2, 3)), Color("#11150b"))
	var length := minf(half, absf(r.offset()) / 6.0)
	var color := Palette.mood(r)
	if length < 1.0:
		draw_rect(Rect2(at + Vector2(-1, -0.5), Vector2(2, 1)), color)
	elif r.offset() < 0:
		draw_rect(Rect2(at + Vector2(-length, -0.5), Vector2(length, 1)), color)
	else:
		draw_rect(Rect2(at + Vector2(0, -0.5), Vector2(length, 1)), color)
	draw_rect(Rect2(at + Vector2(-0.5, -1.5), Vector2(1, 3)), Color.WHITE)


func _draw_brackets(pos: Vector2) -> void:
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			var corner := pos + Vector2(8 * sx, 13 * sy)
			draw_line(corner, corner + Vector2(-3 * sx, 0), Palette.ACCENT, 1.0)
			draw_line(corner, corner + Vector2(0, -3 * sy), Palette.ACCENT, 1.0)


func _draw_ai_view(record: DecisionRecord) -> void:
	for c: Dictionary in record.candidates:
		if c["kind"] != "move" and c["kind"] != "hold":
			continue
		var color := Palette.MOOD_BAND
		match record.classify(c):
			"scared":
				color = Palette.MOOD_SHAKEN
			"comfortable":
				color = Palette.MOOD_RESTLESS
		color.a = 0.35
		_fill_tile(c["cell"], color)


func _draw_fx() -> void:
	for fx: Dictionary in _fx:
		var t := float(fx["age"]) / float(fx["life"])
		var color: Color = fx["color"]
		if fx["kind"] == "tracer":
			color.a = 1.0 - t * 0.8
			draw_line(fx["from"], fx["to"], color, 1.0)
		else:
			color.a = 1.0 - t * t
			var pos: Vector2 = fx["pos"] + Vector2(0, -10 * t)
			var text: String = fx["text"]
			var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
			draw_string_outline(_font, pos - Vector2(width / 2, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, 3, Color(0, 0, 0, color.a))
			draw_string(_font, pos - Vector2(width / 2, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, color)


func _tile_points(cell: Vector2i) -> PackedVector2Array:
	var c := cell_center(cell)
	return PackedVector2Array([c + Vector2(0, -TILE_H / 2.0), c + Vector2(TILE_W / 2.0, 0),
		c + Vector2(0, TILE_H / 2.0), c + Vector2(-TILE_W / 2.0, 0)])


func _fill_tile(cell: Vector2i, color: Color) -> void:
	draw_colored_polygon(_tile_points(cell), color)


func _outline_tile(cell: Vector2i, color: Color, width: float) -> void:
	var points := _tile_points(cell)
	points.append(points[0])
	draw_polyline(points, color, width)
