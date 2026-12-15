extends Node2D
## F9: a developer's view of the swarm's mind. Over the map: what the Hive
## knows of your danger (red cells), each warband's spawn, staging point,
## flank and killbox, and its target. In the corner: tonight's moves.
## Reads HordeSim.hive.snapshot() and the planner's danger maps; changes
## nothing.

const TILE := TopdownMap.TILE
const BAND_COLORS: Array[Color] = [Color("#ffd23f"), Color("#3fd0ff"), Color("#ff7ad9"), Color("#8cff6a"), Color("#ffa04a")]

## The game node; its `sim` changes on each new game.
var game: Node
var _panel: Label
var _heat_t := 0.0
var _heat: Array = []      # [Rect2, alpha] for cells the Hive fears


func _ready() -> void:
	z_index = 50
	visible = false
	var layer := CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	_panel = Label.new()
	# Top right, clear of the message log at the bottom left.
	_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.offset_top = 52
	_panel.offset_right = -12
	_panel.add_theme_font_size_override("font_size", 12)
	_panel.add_theme_color_override("font_color", Color("#e8f0d0"))
	_panel.add_theme_color_override("font_outline_color", Color("#1d1a17"))
	_panel.add_theme_constant_override("outline_size", 4)
	layer.add_child(_panel)
	_panel.visible = false


func toggle() -> void:
	visible = not visible
	_panel.visible = visible
	_heat_t = 0.0


func _process(delta: float) -> void:
	if not visible:
		return
	var sim := _sim()
	if sim == null:
		return
	_heat_t -= delta
	if _heat_t <= 0.0:
		_heat_t = 0.5
		_rebuild_heat(sim)
	_panel.text = _panel_text(sim)
	queue_redraw()


func _sim() -> HordeSim:
	if game == null:
		return null
	return game.get("sim") as HordeSim


func _rebuild_heat(sim: HordeSim) -> void:
	_heat.clear()
	var known: PackedFloat32Array = sim.planner.known
	var fresh: PackedFloat32Array = sim.planner.danger
	for ix: int in range(known.size()):
		var d := known[ix] + fresh[ix]
		if d > 0.5:
			var c := Vector2i(ix % HordeSim.MAP_W, ix / HordeSim.MAP_W)
			_heat.append([Rect2(Vector2(c) * TILE, Vector2(TILE, TILE)), clampf(d / 10.0, 0.08, 0.45)])


func _draw() -> void:
	var sim := _sim()
	if sim == null:
		return
	for h: Array in _heat:
		draw_rect(h[0], Color(1.0, 0.15, 0.1, float(h[1])))
	var font := ThemeDB.fallback_font
	var snap := sim.hive.snapshot()
	var bands: Array = snap["bands"]
	for k: int in range(bands.size()):
		var b: Dictionary = bands[k]
		var col := BAND_COLORS[k % BAND_COLORS.size()]
		var sp := _at(b["spawn"])
		draw_circle(sp, 6.0, Color(col, 0.8))
		_label(font, sp + Vector2(8, -6), "B%d %s%s" % [k, b["state"], " (feint)" if b["feint"] else ""], col)
		_label(font, sp + Vector2(8, 6), "spawned %d  lost %d  weight %.2f" % [b["spawned"], b["lost"], b["weight"]], col)
		var stage: Vector2i = b["stage"]
		if stage.x >= 0:
			var st := _at(stage)
			draw_dashed_line(sp, st, Color(col, 0.6), 1.5, 6.0)
			draw_arc(st, HiveWarbands.STAGE_RADIUS * TILE, 0.0, TAU, 40, Color(col, 0.7), 1.5)
			_label(font, st + Vector2(-20, -HiveWarbands.STAGE_RADIUS * TILE - 4), "stage: %d massed" % b["gathered"], col)
		var flank: Vector2i = b["flank"]
		if flank.x >= 0:
			var fl := _at(flank)
			draw_line(_origin(sp, stage), fl, Color(col, 0.9), 2.0)
			draw_circle(fl, 4.0, col)
			_label(font, fl + Vector2(6, -6), "flank", col)
		var box: Vector2 = b["killbox"]
		if box.x >= 0.0:
			var bx := box * TILE + Vector2(TILE, TILE) * 0.5
			draw_arc(bx, HiveWarbands.KILLBOX_RADIUS * TILE, 0.0, TAU, 40, Color(1, 0.2, 0.2, 0.9), 2.0)
			_label(font, bx + Vector2(-20, 0), "killbox", Color(1, 0.4, 0.4))
	var marked: Vector2i = snap["marked"]
	if sim.structures.has(marked):
		_label(font, _at(marked) + Vector2(10, 14), "HIVE TARGET", Color(1, 0.3, 0.35))


func _origin(sp: Vector2, stage: Vector2i) -> Vector2:
	return _at(stage) if stage.x >= 0 else sp


func _at(c: Vector2i) -> Vector2:
	return Vector2(c) * TILE + Vector2(TILE, TILE) * 0.5


func _label(font: Font, p: Vector2, text: String, col: Color) -> void:
	draw_string_outline(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, 3, Color("#1d1a17"))
	draw_string(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, col)


func _panel_text(sim: HordeSim) -> String:
	var snap := sim.hive.snapshot()
	var lines: Array[String] = ["HIVE VIEW (F9)   night %d   %s" % [sim.night, sim.phase]]
	lines.append("intel from last night: %d%%" % roundi(float(snap["intel"]) * 100.0))
	if String(snap["reason"]) != "":
		lines.append(String(snap["reason"]))
	lines.append("aliens on map %d, still to come %d" % [sim.n, sim.to_spawn])
	lines.append("")
	lines.append("tonight's moves:")
	var log: Array[Dictionary] = sim.hive.log
	for m: Dictionary in log.slice(maxi(0, log.size() - 8)):
		lines.append("  %5.1fs  B%d %s, %s (%d)" % [m["t"], m["band"], m["what"], m["side"], m["size"]])
	if log.is_empty():
		lines.append("  none yet")
	return "\n".join(lines)
