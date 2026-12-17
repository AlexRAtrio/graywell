class_name Coach
extends Control
## First-time tips: a small box next to the thing it explains, with a line
## pointing at it. Each tip shows once (remembered in user://settings.cfg),
## one at a time, in the order they come up. While one is open the night is
## paused. "Got it" closes it; "No more tips" turns them all off.

const BOX_W := 190.0

## id -> [title, text]. Kept short: the manual has the long version.
const TIPS := {
	"beacon": ["Your beacon", "Keep it alive for 8 nights. Each alien that reaches it costs 1 HP."],
	"build": ["Build", "Time is stopped by day. Pick a tool, click the map. Drag for walls."],
	"route": ["Their route", "The red line is where they'll walk. Build to bend it past your guns."],
	"tonight": ["Tonight", "Who's coming, the weather, and upgrades."],
	"start": ["Ready?", "Start the night here, or press Enter."],
	"night": ["The swarm", "They're wary at first: early nights they probe and pull back. Each night they grow bolder. Hover one to read its mind."],
	"dark": ["Light helps aim", "Guns miss in the dark. In light, every shot hits."],
	"power": ["No power", "Lights and MGs need power. Build a Generator (9)."],
	"cache": ["Scavenge", "Right-click to walk the keeper over crates and survivors."],
	"crew": ["Crew", "Use the Crew tool (0) on a gun or catapult: it fires faster."],
	"massing": ["Massing", "Warbands gather out of range, then charge together."],
	"killzone": ["They learn", "They won't trickle into a kill zone: they mass and rush it, or go round."],
	"overlord": ["The OVERLORD", "Its roar makes them charge. Kill it and they break."],
	"daylight": ["Daylight", "Walking by day uses up daylight. Build all you like; when it's gone, start the night."],
	"wreck": ["A wreck", "Salvage it (2 h on site) for a free upgrade."],
	"nest": ["A nest", "Burn it (2 h on site): 15% fewer aliens tonight."],
	"expedition": ["Send crew", "Crew tool (0) on a crate, wreck or nest sends someone there. They may not come back."],
	"weather": ["Weather", "Tonight's weather changes range, speed and light. See the Tonight panel."],
}

## The same tips for phones and tablets, where they differ.
const TOUCH_TIPS := {
	"build": ["Build", "Time is stopped by day. Pick a tool, tap the map. Drag a wall to draw a line."],
	"start": ["Ready?", "Start the night here."],
	"night": ["The swarm", "They're wary at first: early nights they probe and pull back. Each night they grow bolder."],
	"cache": ["Scavenge", "Press and hold to walk the keeper over crates and survivors."],
}

var game: Node
var hud: CanvasLayer
var enabled := true
var _seen := {}
var _queue: Array = []            # [id, anchor Callable]
var _open := ""
var _anchor: Callable
var _box: PanelContainer
var _title: Label
var _text: Label


func _init(p_game: Node, p_hud: CanvasLayer) -> void:
	game = p_game
	hud = p_hud
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(640, 360)
	_load()


func _ready() -> void:
	_box = PanelContainer.new()
	_box.add_theme_stylebox_override("panel", hud._box(GameHud.BG, GameHud.AMBER, 6))
	_box.custom_minimum_size = Vector2(BOX_W, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	_box.add_child(v)
	_title = hud._header("")
	v.add_child(_title)
	_text = hud._label("", GameHud.TEXT, 9)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size = Vector2(BOX_W - 12, 0)
	v.add_child(_text)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var off := Button.new()
	off.text = "No more tips"
	off.focus_mode = Control.FOCUS_NONE
	off.add_theme_font_size_override("font_size", 8)
	off.pressed.connect(func() -> void:
		enabled = false
		_queue.clear()
		_close()
		_save())
	row.add_child(off)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	var ok := Button.new()
	ok.text = "Got it"
	ok.focus_mode = Control.FOCUS_NONE
	ok.add_theme_color_override("font_color", GameHud.AMBER)
	ok.pressed.connect(_close)
	row.add_child(ok)
	v.add_child(row)
	_box.visible = false
	add_child(_box)


## Queue tip `id` (if not seen), pointing at whatever `anchor` returns: a
## screen position (Vector2) or a screen rectangle (Rect2).
func offer(id: String, anchor: Callable) -> void:
	if not enabled or _seen.has(id) or id == _open:
		return
	for q: Array in _queue:
		if q[0] == id:
			return
	_queue.append([id, anchor])


func is_open() -> bool:
	return _open != ""


func seen(id: String) -> bool:
	return _seen.has(id)


func reset() -> void:
	_seen.clear()
	enabled = true
	_save()


func _close() -> void:
	if _open != "":
		_seen[_open] = true
		_save()
	_open = ""
	_box.visible = false
	queue_redraw()


func _process(_delta: float) -> void:
	if _open == "" and not _queue.is_empty() and not hud.overlay.visible and not hud.help.visible and not hud.title_screen.visible:
		var q: Array = _queue.pop_front()
		_open = q[0]
		_anchor = q[1]
		var tip: Array = TOUCH_TIPS[_open] if TOUCH_TIPS.has(_open) and game.touch != null and game.touch.active else TIPS[_open]
		_title.text = String(tip[0]).to_upper()
		_text.text = tip[1]
		_box.visible = true
		_box.reset_size()
		# A point in the world that's off screen: bring it into view.
		var a: Variant = _anchor.call()
		if a is Vector2 and not Rect2(40, 40, 560, 240).has_point(a):
			game.look_at_screen(a)
	if _open != "":
		_place()
		queue_redraw()


func _target() -> Rect2:
	var a: Variant = _anchor.call()
	if a is Rect2:
		return a
	return Rect2(a as Vector2 - Vector2(4, 4), Vector2(8, 8))


## Put the box beside the target, on whichever side has room.
func _place() -> void:
	var t := _target()
	var s := _box.size
	var c := t.get_center()
	var at := Vector2.ZERO
	if t.position.y > 200:              # near the bottom: go above
		at = Vector2(c.x - s.x / 2.0, t.position.y - s.y - 14)
	elif c.x < 320:                     # left half: go right
		at = Vector2(t.end.x + 14, c.y - s.y / 2.0)
	else:                               # right half: go left
		at = Vector2(t.position.x - s.x - 14, c.y - s.y / 2.0)
	_box.position = at.clamp(Vector2(2, 22), Vector2(640, 316) - s - Vector2(2, 0)).round()


func _draw() -> void:
	if _open == "":
		return
	var t := _target()
	var box := Rect2(_box.position, _box.size)
	var from := Vector2(clampf(t.get_center().x, box.position.x, box.end.x), clampf(t.get_center().y, box.position.y, box.end.y))
	var to := Vector2(clampf(from.x, t.position.x, t.end.x), clampf(from.y, t.position.y, t.end.y))
	draw_line(from, to, GameHud.AMBER, 1.0)
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 150.0)
	draw_rect(t.grow(2.0 + pulse * 2.0), Color(GameHud.AMBER, 0.6 + 0.4 * pulse), false, 1.0)


func _load() -> void:
	var cf := ConfigFile.new()
	if cf.load(Profile.path(Profile.SETTINGS)) == OK:
		enabled = bool(cf.get_value("tips", "enabled", true))
		for id: String in cf.get_value("tips", "seen", []):
			_seen[id] = true


func _save() -> void:
	var cf := ConfigFile.new()
	cf.load(Profile.path(Profile.SETTINGS))
	cf.set_value("tips", "enabled", enabled)
	cf.set_value("tips", "seen", _seen.keys())
	cf.save(Profile.path(Profile.SETTINGS))
