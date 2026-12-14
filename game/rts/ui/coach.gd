class_name Coach
extends Control
## First-time tips: a small box next to the thing it explains, with a line
## pointing at it. Each tip shows once (remembered in user://settings.cfg),
## one at a time, in the order they come up. While one is open the night is
## paused. "Got it" closes it; "No more tips" turns them all off.

const SAVE := "user://settings.cfg"
const BOX_W := 190.0

## id -> [title, text]. Kept short: the manual has the long version.
const TIPS := {
	"beacon": ["Your beacon", "Hold it for 8 nights until the rescue ship lands. Every alien that reaches it takes 1 of its 100 HP."],
	"build": ["Build by day", "Time is stopped. Pick a tool here (or keys 1-0) and left-click the map. Drag to build a line of walls."],
	"route": ["Their route", "Red markers are where tonight's swarm comes from; the red line is the way it will walk. It bends as you build: lead it past your guns."],
	"tonight": ["Tonight", "Who's coming, the weather, and upgrades for your defences and your keeper."],
	"start": ["Ready?", "Start the night when you're set. Your guns and keeper fire on their own."],
	"night": ["The swarm", "Point at an alien to see what it is and what it's thinking. Right-click moves your keeper; 1-3 pick an ability, left-click uses it."],
	"dark": ["Light helps aim", "Guns miss a lot in the dark. In a floodlight, a flare or the beacon's glow, every shot hits. Catapults aim into a flare."],
	"power": ["No power", "Floodlights and MG bunkers need 2 power each. The beacon gives 4: build a Generator (9) for 6 more."],
	"cache": ["Scavenging", "Crates of scrap (brown) and stranded survivors (blue) appear by day. Right-click to walk your keeper over them. Crates are noisy: more aliens tonight."],
	"crew": ["A survivor", "Use the Crew tool (0) on a gun to man it: it fires 60% faster. Spare crew repair buildings at night."],
	"massing": ["Massing", "From night 2 warbands gather out of range, then charge together. Have something waiting where they'll come."],
	"killzone": ["They learn", "From night 3 the swarm won't trickle into a spot where it keeps dying: it waits for a crowd and rushes it, or goes round."],
	"overlord": ["The OVERLORD", "Huge, never panics, and roars to make the swarm stop running and charge. Kill it and they break."],
	"weather": ["Weather", "Each night has weather, shown top left. Fog shortens your guns, rain slows the swarm, snow freezes the river."],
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
	_box.add_theme_stylebox_override("panel", hud._box(Color("#171512"), GameHud.AMBER, 6))
	_box.custom_minimum_size = Vector2(BOX_W, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	_box.add_child(v)
	_title = hud._label("", GameHud.AMBER, 10)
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
		_title.text = TIPS[_open][0]
		_text.text = TIPS[_open][1]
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
	if cf.load(SAVE) == OK:
		enabled = bool(cf.get_value("tips", "enabled", true))
		for id: String in cf.get_value("tips", "seen", []):
			_seen[id] = true


func _save() -> void:
	var cf := ConfigFile.new()
	cf.load(SAVE)
	cf.set_value("tips", "enabled", enabled)
	cf.set_value("tips", "seen", _seen.keys())
	cf.save(SAVE)
