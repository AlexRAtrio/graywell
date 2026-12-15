extends Node2D
## F9: a developer's view of the swarm's mind. On the map: the danger the
## Hive knows (red cells), what it remembers of your base by sector (the
## wedges round the beacon: fire F, wall layers W, how sure it is), each
## squad's way in, staging ring and where it failed, and the defence it
## targets. In a panel at the top right: tonight's doctrine, squads and
## moves, the last dawn debrief and the keeper's habits. Reads HordeSim.hive and the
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
	var font := ThemeDB.fallback_font
	_draw_memory(sim, font)
	if sim.phase != "night":
		return
	var snap := sim.hive.snapshot()
	var squads: Array = snap["squads"]
	for k: int in range(squads.size()):
		var q: Dictionary = squads[k]
		if q["state"] == "waiting" or q["state"] == "spent":
			continue
		var col := BAND_COLORS[k % BAND_COLORS.size()]
		var stage: Vector2i = q["stage"]
		if stage.x < 0:
			continue
		var head := _at(stage)
		var entry: Vector2i = q["entry"]
		if entry.x >= 0:
			draw_circle(_at(entry), 4.0, Color(col, 0.9))
			draw_dashed_line(_at(entry), head, Color(col, 0.35), 1.0, 6.0)
		draw_arc(head, HiveDirector.STAGE_RADIUS * TILE, 0.0, TAU, 40, Color(col, 0.6), 1.5)
		_tag(font, head + Vector2(0, -HiveDirector.STAGE_RADIUS * TILE - 6), "S%d %s, %s" % [k, q["role"], q["state"]], col)
		var box: Vector2 = q["killbox"]
		if box.x >= 0.0:
			var bx := box * TILE + Vector2(TILE, TILE) * 0.5
			draw_arc(bx, HiveDirector.KILLBOX_RADIUS * TILE, 0.0, TAU, 40, Color(1, 0.25, 0.25, 0.85), 2.0)
			_tag(font, bx, "failed here", Color(1, 0.45, 0.45))
	var marked: Vector2i = snap["marked"]
	if sim.structures.has(marked):
		_tag(font, _at(marked) + Vector2(0, 22), "target", Color(1, 0.35, 0.4))


## The Hive's picture of your base: one wedge per sector round the beacon,
## redder the deadlier it thinks it is, more solid the surer it is.
func _draw_memory(sim: HordeSim, font: Font) -> void:
	var m := sim.hive.memory
	var c := _at(sim.beacon)
	var r := 11.0 * TILE   # drawn close in, so it fits the screen; it covers 32 tiles
	var step := TAU / HiveMemory.SECTORS
	for k: int in range(HiveMemory.SECTORS):
		var s := m.sector(k)
		var conf := float(s["conf"])
		# Godot's angles start east and go clockwise on screen; sector 0 is north.
		var mid := float(k) * step - PI / 2.0
		var a0 := mid - step / 2.0
		draw_line(c, c + Vector2.from_angle(a0) * r, Color(1, 1, 1, 0.12), 1.0)
		if conf <= 0.0:
			continue
		var danger := clampf((float(s["fire"]) + float(s["kill_rate"]) * 0.5 + float(s["mines"])) / 12.0, 0.0, 1.0)
		var col := Color(0.4, 1.0, 0.5).lerp(Color(1.0, 0.25, 0.2), danger)
		draw_arc(c, r, a0 + 0.03, a0 + step - 0.03, 16, Color(col, 0.25 + 0.65 * conf), 4.0)
		var walls := "" if int(s["walls"]) == 0 else "  W%d" % int(s["walls"])
		_tag(font, c + Vector2.from_angle(mid) * (r + 14.0), "%d%%  F%.0f%s" % [roundi(conf * 100.0), float(s["fire"]), walls], Color(col, 0.6 + 0.4 * conf))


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
	t += "Swarm AI: [b]%s[/b].\n" % ("scripted" if bool(snap["scripted"]) else "adaptive")
	t += "Doctrine: [b]%s[/b].  Reserve %d.\n" % [String(snap["title"]), snap["reserve"]]
	var squads: Array = snap["squads"]
	if sim.phase == "night" and not squads.is_empty():
		t += "\n[b]Squads[/b]\n"
		for k: int in range(squads.size()):
			var q: Dictionary = squads[k]
			var col := BAND_COLORS[k % BAND_COLORS.size()].to_html(false)
			var where := sim._side(q["stage"]) if Vector2i(q["stage"]).x >= 0 else "?"
			t += "[color=#%s]S%d[/color] %s, %s, %s.  Lost %d of %d.\n" % [col, k, q["role"], where, q["state"], q["lost"], q["spawned"]]
	var lines: Array[String] = sim.hive.memory.debrief_lines
	if not lines.is_empty():
		t += "\n[b]Last dawn[/b]\n[color=#9aa38a]%s[/color]\n" % "\n".join(lines)
	var h := sim.hive.memory.habits()
	if int(h["nights"]) > 0:
		t += "Keeper: answers first %s, flares %.1f/night, builds where hit x%s.\n" % [
			"-" if float(h["answers_first"]) < 0.0 else "%d%%" % roundi(float(h["answers_first"]) * 100.0),
			maxf(0.0, float(h["flares"])), "-" if float(h["reinforces_hit"]) < 0.0 else "%.1f" % float(h["reinforces_hit"])]
	t += "\n[b]Tonight's moves[/b]\n"
	var log: Array[Dictionary] = sim.hive.log
	if log.is_empty():
		t += "[color=#9aa38a]None yet.[/color]\n"
	for m: Dictionary in log.slice(maxi(0, log.size() - 6)):
		var col := BAND_COLORS[int(m["band"]) % BAND_COLORS.size()].to_html(false)
		var sz := " (%d)" % m["size"] if int(m["size"]) > 0 else ""
		t += "[color=#9aa38a]%3ds[/color]  [color=#%s]S%d[/color] %s, %s%s\n" % [int(m["t"]), col, m["band"], m["what"], m["side"], sz]
	return t.strip_edges()
