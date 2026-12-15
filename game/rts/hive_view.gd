extends Node2D
## F9: a developer's view of the swarm's mind. On the map: the danger the
## Hive knows (red cells), each warband's route from its spawn to its staging
## ring, its flank and its killbox, and the defence it targets. In a panel at
## the top right: tonight's warbands and moves. Reads HordeSim.hive and the
## planner's danger maps; changes nothing.

const TILE := TopdownMap.TILE
const BAND_COLORS: Array[Color] = [Color("#ffd23f"), Color("#3fd0ff"), Color("#ff7ad9"), Color("#8cff6a"), Color("#ffa04a")]
const TEXT := Color("#e8f0d0")
const PANEL_W := 236.0

## The game node; its `sim` changes on each new game.
var game: Node
var _panel: PanelContainer
var _text: RichTextLabel
var _heat_t := 0.0
var _heat: Array = []      # [Rect2, alpha] for cells the Hive fears


func _ready() -> void:
	z_index = 50
	visible = false
	var layer := CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	_panel = PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.07, 0.07, 0.06, 0.82)
	box.border_color = Color(1, 1, 1, 0.12)
	box.set_border_width_all(1)
	box.set_corner_radius_all(6)
	box.set_content_margin_all(6)
	_panel.add_theme_stylebox_override("panel", box)
	# Top right, under the top bar, clear of the message log at the bottom left.
	_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.offset_left = -PANEL_W - 8.0
	_panel.offset_right = -8.0
	_panel.offset_top = 40.0
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_panel)
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.fit_content = true
	_text.scroll_active = false
	_text.custom_minimum_size = Vector2(PANEL_W - 12.0, 0)
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text.add_theme_font_size_override("normal_font_size", 8)
	_text.add_theme_font_size_override("bold_font_size", 8)
	_text.add_theme_color_override("default_color", TEXT)
	_panel.add_child(_text)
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
		_text.text = _panel_text(sim)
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
			_heat.append([Rect2(Vector2(c) * TILE, Vector2(TILE, TILE)), clampf(d / 12.0, 0.06, 0.3)])


func _draw() -> void:
	var sim := _sim()
	if sim == null:
		return
	for h: Array in _heat:
		draw_rect(h[0], Color(1.0, 0.15, 0.1, float(h[1])))
	if sim.phase != "night":
		return
	var font := ThemeDB.fallback_font
	var snap := sim.hive.snapshot()
	var bands: Array = snap["bands"]
	for k: int in range(bands.size()):
		var b: Dictionary = bands[k]
		var col := BAND_COLORS[k % BAND_COLORS.size()]
		var sp := _at(b["spawn"])
		var stage: Vector2i = b["stage"]
		var head := sp
		var tag_at := sp + Vector2(0, -10)
		if stage.x >= 0:
			head = _at(stage)
			tag_at = head + Vector2(0, -HiveWarbands.STAGE_RADIUS * TILE - 6)
			draw_dashed_line(sp, head, Color(col, 0.45), 1.0, 6.0)
			draw_arc(head, HiveWarbands.STAGE_RADIUS * TILE, 0.0, TAU, 40, Color(col, 0.6), 1.5)
		draw_circle(sp, 5.0, Color(col, 0.9))
		_tag(font, tag_at, "B%d %s" % [k, b["state"]], col)
		var flank: Vector2i = b["flank"]
		if flank.x >= 0:
			var fl := _at(flank)
			draw_line(head, fl, Color(col, 0.9), 2.0)
			draw_circle(fl, 4.0, col)
			_tag(font, fl + Vector2(0, -8), "B%d flank" % k, col)
		var box: Vector2 = b["killbox"]
		if box.x >= 0.0:
			var bx := box * TILE + Vector2(TILE, TILE) * 0.5
			draw_arc(bx, HiveWarbands.KILLBOX_RADIUS * TILE, 0.0, TAU, 40, Color(1, 0.25, 0.25, 0.85), 2.0)
			_tag(font, bx, "killbox", Color(1, 0.45, 0.45))
	var marked: Vector2i = snap["marked"]
	if sim.structures.has(marked):
		_tag(font, _at(marked) + Vector2(0, 22), "target", Color(1, 0.35, 0.4))


func _at(c: Vector2i) -> Vector2:
	return Vector2(c) * TILE + Vector2(TILE, TILE) * 0.5


## A short label centred on p, on a dark chip so it reads over anything.
func _tag(font: Font, p: Vector2, text: String, col: Color) -> void:
	var fs := 10
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_rect(Rect2(p + Vector2(-w / 2.0 - 4.0, -fs - 1.0), Vector2(w + 8.0, fs + 6.0)), Color(0.07, 0.07, 0.06, 0.8))
	draw_string(font, p + Vector2(-w / 2.0, 1.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _panel_text(sim: HordeSim) -> String:
	var snap := sim.hive.snapshot()
	var t := "[b]HIVE VIEW[/b]  [color=#9aa38a]F9 to close[/color]\n"
	t += "Night %d, %s.  Intel from last night: %d%%\n" % [sim.night, sim.phase, roundi(float(snap["intel"]) * 100.0)]
	if String(snap["reason"]) != "":
		t += "[color=#9aa38a]%s[/color]\n" % String(snap["reason"])
	t += "On the map %d, still to come %d.\n" % [sim.n, sim.to_spawn]
	var bands: Array = snap["bands"]
	if sim.phase == "night" and not bands.is_empty():
		t += "\n[b]Warbands[/b]\n"
		for k: int in range(bands.size()):
			var b: Dictionary = bands[k]
			var col := BAND_COLORS[k % BAND_COLORS.size()].to_html(false)
			var extra := ""
			if int(b["gathered"]) > 0:
				extra = ", %d massed" % b["gathered"]
			t += "[color=#%s]B%d[/color] %s, %s%s.  Lost %d of %d.\n" % [col, k, sim._side(b["spawn"]), b["state"], extra, b["lost"], b["spawned"]]
	t += "\n[b]Tonight's moves[/b]\n"
	var log: Array[Dictionary] = sim.hive.log
	if log.is_empty():
		t += "[color=#9aa38a]None yet.[/color]\n"
	for m: Dictionary in log.slice(maxi(0, log.size() - 6)):
		var col := BAND_COLORS[int(m["band"]) % BAND_COLORS.size()].to_html(false)
		var sz := " (%d)" % m["size"] if int(m["size"]) > 0 else ""
		t += "[color=#9aa38a]%3ds[/color]  [color=#%s]B%d[/color] %s, %s%s\n" % [int(m["t"]), col, m["band"], m["what"], m["side"], sz]
	return t.strip_edges()
