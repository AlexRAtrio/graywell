class_name InspectorPanel
extends Control
## Shows the selected raider: meter and band, mood, and its last decision as a
## table of candidates with Δ, S′ and distance from T, plus the reason.

const PANEL_COLOR := Color("#1b2013")
const LINE_COLOR := Color("#3b4329")
const INK := Color("#efe8d2")
const DIM := Color("#b4ae98")
const METER_TOP := 40.0
const METER_HEIGHT := 10.0

var _title: Label
var _sub: Label
var _body: RichTextLabel
var _raider: RaiderState = null


func _ready() -> void:
	clip_contents = true
	_title = Label.new()
	_title.position = Vector2(8, 4)
	_title.add_theme_font_size_override("font_size", 13)
	add_child(_title)
	_sub = Label.new()
	_sub.position = Vector2(8, 22)
	_sub.add_theme_font_size_override("font_size", 9)
	_sub.add_theme_color_override("font_color", DIM)
	add_child(_sub)
	_body = RichTextLabel.new()
	_body.bbcode_enabled = true
	_body.scroll_active = false
	_body.fit_content = false
	_body.position = Vector2(8, METER_TOP + METER_HEIGHT + 18)
	_body.add_theme_font_size_override("normal_font_size", 9)
	_body.add_theme_font_size_override("bold_font_size", 9)
	_body.add_theme_color_override("default_color", INK)
	_body.add_theme_constant_override("table_h_separation", 4)
	add_child(_body)
	resized.connect(_layout)
	_layout()
	show_raider(null)


func _layout() -> void:
	if _body:
		_body.size = Vector2(size.x - 16, size.y - _body.position.y - 4)


func show_raider(r: RaiderState) -> void:
	_raider = r
	if r == null:
		_title.text = "Click a raider"
		_title.remove_theme_color_override("font_color")
		_sub.text = "Its meter, band and reasoning show up here."
		_body.text = ("Each raider has a stance meter S from -100 (danger) to +100 (too comfortable) "
			+ "and a target T. Every decision it picks what keeps S within ±ε of T, and among those "
			+ "does the most useful thing. Hits push S down, so it hides. Hiding pushes S up, so it "
			+ "comes back.\n\n[color=#86d86f]green[/color] in band   [color=#ff5d4c]red[/color] shaken   "
			+ "[color=#71b9ff]blue[/color] restless   [color=#ffd23a]yellow[/color] panicking")
		queue_redraw()
		return
	var mood := _mood(r)
	_title.text = r.display_name()
	_title.add_theme_color_override("font_color", BoardView.RAIDER_COLORS.get(r.type, INK))
	_sub.text = "HP %d/%d  Ammo %d/%d  T %s ±%s  %s" % [r.hp, r.max_hp, r.ammo, r.max_ammo,
		_sg(r.target), _n(r.epsilon), mood]
	_body.text = _decision_text(r)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), PANEL_COLOR)
	draw_rect(Rect2(Vector2.ZERO, size), LINE_COLOR, false, 1.0)
	if _raider == null:
		return
	var r := _raider
	var left := 8.0
	var width := size.x - 16.0
	var to_x := func(v: float) -> float: return left + (v + 100.0) / 200.0 * width
	var top := METER_TOP
	draw_rect(Rect2(left, top, width, METER_HEIGHT), Color("#151a0e"))
	var band_from: float = to_x.call(r.target - r.epsilon)
	var band_to: float = to_x.call(r.target + r.epsilon)
	draw_rect(Rect2(band_from, top, maxf(1.0, band_to - band_from), METER_HEIGHT), Color(0.53, 0.85, 0.44, 0.35))
	draw_rect(Rect2(to_x.call(0.0), top - 2, 1, METER_HEIGHT + 4), Color(1, 1, 1, 0.3))
	draw_rect(Rect2(to_x.call(r.stance) - 2, top - 3, 4, METER_HEIGHT + 6), BoardView.mood_color(r))
	draw_rect(Rect2(left, top, width, METER_HEIGHT), LINE_COLOR, false, 1.0)
	var font := ThemeDB.fallback_font
	var y := top + METER_HEIGHT + 11
	draw_string(font, Vector2(left, y), "-100 danger", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, DIM)
	draw_string(font, Vector2(left, y), "S = %s" % _sg(r.stance), HORIZONTAL_ALIGNMENT_CENTER, width, 8, INK)
	draw_string(font, Vector2(left, y), "comfort +100", HORIZONTAL_ALIGNMENT_RIGHT, width, 8, DIM)


func _decision_text(r: RaiderState) -> String:
	var d := r.decision
	if d == null:
		return "It hasn't made a decision yet."
	var parts: Array[String] = []
	var events := _entries(d.events)
	var mods := _entries(d.modifiers)
	var line := "[color=#b4ae98]Turn %d, tick %d: " % [floori(d.tick / 10.0) + 1, d.tick % 10]
	if not events.is_empty():
		line += "after %s, " % ", ".join(events)
	line += "S was %s" % _sg(d.stance_before)
	if not mods.is_empty():
		line += "; per turn %s → %s" % [", ".join(mods), _sg(d.stance_base)]
	parts.append(line + ".[/color]")
	var table := "[table=4][cell][color=#b4ae98]Option[/color][/cell][cell][color=#b4ae98]Δ[/color][/cell][cell][color=#b4ae98]S′[/color][/cell][cell][color=#b4ae98]Off T[/color][/cell]"
	var shown := 0
	var pick_shown := false
	for c: Dictionary in d.sorted_candidates():
		var is_pick := c == d.pick
		if shown >= 5 and not is_pick:
			continue
		if shown >= 5 and pick_shown:
			break
		shown += 1
		pick_shown = pick_shown or is_pick
		var color := "#ffffff" if is_pick else "#efe8d2"
		var mark := "▶ " if is_pick else ""
		table += "[cell][color=%s]%s%s[/color][/cell][cell]%s[/cell][cell]%s[/cell][cell]%s[/cell]" % [
			color, mark, c["label"], _sg(c["delta"]), _sg(c["s_after"]), _n(c["off"])]
	table += "[/table]"
	parts.append(table)
	parts.append(d.reason)
	var since := _entries(r.recent_events)
	if not since.is_empty():
		parts.append("[color=#b4ae98]Since then: %s.[/color]" % ", ".join(since))
	return "\n".join(parts)


static func _mood(r: RaiderState) -> String:
	if r.panicking:
		return "Panicking"
	if r.in_band():
		return "Steady, hunting"
	return "Shaken, seeks safety" if r.offset() < 0 else "Restless, pushes in"


static func _entries(list: Array[Dictionary]) -> Array[String]:
	var out: Array[String] = []
	for e: Dictionary in list:
		out.append("%s %s" % [e["label"], _sg(e["delta"])])
	return out


static func _sg(value: float) -> String:
	var v := roundi(value)
	return ("+%d" % v) if v > 0 else str(v)


static func _n(value: float) -> String:
	return str(roundi(value))
