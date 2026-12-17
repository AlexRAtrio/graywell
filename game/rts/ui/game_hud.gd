class_name GameHud
extends CanvasLayer
## Everything on screen that isn't the map: the top bar (beacon, night,
## scrap, power, crew, weather; the swarm, kills and the keeper at night), the
## tool bar (tools with icons, costs and hotkeys by day; abilities at night),
## the message feed and log, tonight's panel with upgrades, the help card,
## the title and end cards, and a tooltip for whatever building is under the
## cursor. One theme for all of it, in the game's pixel style.

const W := 640
const H := 360
const TOP := 20
const BOTTOM := 42
const FEED_LINES := 4
const TOOL_W := 45.0
const FEED_W := 380.0
const FEED_SECONDS := 9.0
const LOG_MAX := 200

const BG := UiSkin.METAL
const BG_DEEP := Color("#121416")
const EDGE := UiSkin.EDGE
const EDGE_DARK := UiSkin.OUTLINE
const TEXT := Color("#e4e9ec")
const DIM := Color("#8b959d")
const AMBER := UiSkin.AMBER
const INK_DARK := Color("#16191c")
const RED := Color("#e0553a")
const GREEN := Color("#86c46f")

const TOOLS := [
	["wall", "1", "wall", "Wall", "Blocks the way. The swarm walks round it, or breaks it when the detour is long. Drag to build a line."],
	["turret", "2", "gun", "Gun pit", "Shoots on its own at anything in its circle."],
	["catapult", "3", "catapult", "Catapult", "Lobs a boulder into the thickest crowd in its big circle. Slow, and can't hit close (inner red ring)."],
	["mg", "4", "mg", "MG bunker", "A hail of fire at short range. Deadly on a packed lane, wasted in the open. Needs 2 power."],
	["light", "5", "light", "Floodlight", "Lights up the dark; aliens in its glow keep getting frightened. Needs 2 power."],
	["mine", "6", "mine", "Mine", "Hidden. Blows up the first alien to step on it, and those around it."],
	["generator", "9", "generator", "Generator", "6 power for floodlights and MG bunkers. Spitters go for these first."],
	["repair", "7", "repair", "Repair", "Restores a damaged building (price by the cursor). On a blown bridge: rebuild it (60)."],
	["sell", "8", "sell", "Sell", "Scrap back for a building, scaled by its health. On a bridge: blow it up (20)."],
	["crew", "0", "crew", "Crew", "Click a gun or catapult to post one of your crew there: it fires 60% faster. Click a crate, wreck or nest to send them out (they may not come back). Spare crew repair at night."],
]
const ABILITIES := [
	["flare", "1", "flare", "Flare", "Lights an area for a few seconds and frightens everyone in it."],
	["charge", "2", "charge", "Charge", "The keeper dashes at the cursor, bowling aliens over."],
	["fix", "3", "fix", "Fix", "Repairs every building near the keeper by half."],
]
const WEATHER_ICON := {"clear": "moon", "fog": "fog", "rain": "rain", "snow": "snow"}

var game: Node
var help: PanelContainer
var overlay: PanelContainer
var overlay_text: RichTextLabel
var _overlay_buttons: VBoxContainer
var menu: PanelContainer
var _menu_main: VBoxContainer
var _menu_settings: VBoxContainer
var _menu_buttons := {}
var _continue: Button
var _records: Label
var _records_panel: PanelContainer

var _theme: Theme
var _caps: FontVariation
var _font: FontFile
var _top: Dictionary = {}        # name -> Label
var _beacon_bar: ProgressBar
var _keeper_bar: ProgressBar
var _night_group: Control
var _tool_buttons := {}
var _ability_buttons := {}
var _start: Button
var _pause: Button
var _speed: Button
var _hint: Label
var _feed: VBoxContainer
var _feed_items: Array = []      # [Label, seconds left]
var _log: PanelContainer
var _log_text: RichTextLabel
var _log_lines: PackedStringArray = []
var _day: PanelContainer
var _day_title: Label
var _day_weather: Label
var _day_weather_icon: TextureRect
var _day_rows: GridContainer
var _day_reason: Label
var _upgrade_buttons := {}
var _tip: PanelContainer
var _tip_text: Label
var _pawns: ImageTexture
var _fps: Label
var _small_buttons: Array[Button] = []
## Touch only: one thumb-sized menu button under the top bar, in place of the
## small menu, log and help buttons.
var _big_menu: Button
var _portrait: PanelContainer


func _init(p_game: Node) -> void:
	game = p_game
	layer = 10
	_font = ThemeDB.fallback_font.duplicate() as FontFile
	_font.antialiasing = TextServer.FONT_ANTIALIASING_NONE
	_font.hinting = TextServer.HINTING_NORMAL
	_font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	_caps = FontVariation.new()
	_caps.base_font = _font
	_caps.spacing_glyph = 1
	_caps.variation_embolden = 0.4
	_theme = _make_theme()
	_pawns = PawnAtlas.build()
	var root := Control.new()
	root.size = Vector2(W, H)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = _theme
	add_child(root)
	_build_top(root)
	_build_bottom(root)
	_build_feed(root)
	_build_day(root)
	_build_log(root)
	_build_tip(root)
	help = _build_help()
	help.visible = false
	root.add_child(help)
	overlay = _build_overlay()
	root.add_child(overlay)
	coach = Coach.new(game, self)
	root.add_child(coach)
	_build_title(root)
	menu = _build_menu()
	root.add_child(menu)
	help.move_to_front()
	overlay.move_to_front()
	_build_phone_bits(root)


## Frames a second (a setting, for trying it on a phone) and, when a phone is
## held upright, a card asking to turn it sideways.
const BIG_MENU := Rect2(4, TOP + 4, 34, 26)


func _build_phone_bits(root: Control) -> void:
	_big_menu = Button.new()
	_big_menu.icon = UiIcons.get_icon("menu")
	_big_menu.focus_mode = Control.FOCUS_NONE
	_big_menu.custom_minimum_size = Vector2(BIG_MENU.size)
	_big_menu.position = BIG_MENU.position
	_big_menu.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_big_menu.pressed.connect(toggle_menu)
	_big_menu.visible = false
	root.add_child(_big_menu)
	_fps = _label("", DIM, 9)
	_fps.position = Vector2(6, TOP + 3)
	_fps.visible = bool(Profile.setting("fps"))
	root.add_child(_fps)
	_portrait = PanelContainer.new()
	_portrait.add_theme_stylebox_override("panel", _box(BG, AMBER, 10))
	_portrait.add_child(_label("Turn your phone sideways to play.", TEXT, 10))
	_portrait.visible = false
	root.add_child(_portrait)
	_portrait.reset_size()
	_portrait.position = ((Vector2(W, H) - _portrait.size) / 2.0).round()


# --- Theme ---------------------------------------------------------------------

## A plate from the skin, with its own content margin.
func _box(bg: Color, edge: Color, margin: int = 4) -> StyleBox:
	if bg.a == 0.0:
		var empty := StyleBoxEmpty.new()
		empty.set_content_margin_all(margin)
		return empty
	var sb := UiSkin.plate(Color(bg, 1.0), edge, 4 if margin >= 4 else 2, edge == AMBER).duplicate() as StyleBoxTexture
	sb.modulate_color = Color(1, 1, 1, bg.a)
	sb.set_content_margin_all(maxf(margin, 4))
	return sb


## A section header: dark spaced capitals on an amber tab.
func _header(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_stylebox_override("normal", UiSkin.tab())
	l.add_theme_color_override("font_color", INK_DARK)
	l.add_theme_font_override("font", _caps)
	l.add_theme_font_size_override("font_size", 8)
	l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## A recessed readout slot holding the given controls in a row.
func _readout(items: Array) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiSkin.slot())
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for it: Control in items:
		row.add_child(it)
	p.add_child(row)
	return p


func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font = _font
	t.default_font_size = 10
	t.set_stylebox("panel", "PanelContainer", _box(BG, EDGE, 6))
	t.set_stylebox("panel", "Panel", UiSkin.plate(BG, EDGE, 4, false))
	for st: String in ["normal", "hover", "pressed", "disabled"]:
		t.set_stylebox(st, "Button", UiSkin.key(st))
	t.set_stylebox("hover_pressed", "Button", UiSkin.key("pressed"))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color("#fff3d6"))
	t.set_color("font_hover_pressed_color", "Button", Color("#fff3d6"))
	t.set_color("font_disabled_color", "Button", Color("#6a645a"))
	t.set_color("font_color", "Label", TEXT)
	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_stylebox("panel", "TooltipPanel", _box(BG_DEEP, EDGE, 5))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font_size("font_size", "TooltipLabel", 10)
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color("#050607")
	t.set_stylebox("background", "ProgressBar", bar_bg)
	t.set_stylebox("fill", "ProgressBar", UiSkin.gauge_fill(AMBER))
	t.set_stylebox("slider", "HSlider", UiSkin.slot())
	t.set_stylebox("grabber_area", "HSlider", UiSkin.gauge_fill(AMBER))
	t.set_stylebox("grabber_area_highlight", "HSlider", UiSkin.gauge_fill(AMBER.lightened(0.2)))
	var scroll := StyleBoxFlat.new()
	scroll.bg_color = BG_DEEP
	t.set_stylebox("scroll", "VScrollBar", scroll)
	var grab := StyleBoxFlat.new()
	grab.bg_color = EDGE
	t.set_stylebox("grabber", "VScrollBar", grab)
	t.set_stylebox("grabber_highlight", "VScrollBar", grab)
	t.set_stylebox("grabber_pressed", "VScrollBar", grab)
	return t


func _label(text: String, color: Color = TEXT, size: int = 10) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", size)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _icon(name: String) -> TextureRect:
	var r := TextureRect.new()
	r.texture = UiIcons.get_icon(name)
	r.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	r.custom_minimum_size = Vector2(11, 11)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


func _bar(color: Color, width: float) -> ProgressBar:
	var b := ProgressBar.new()
	b.show_percentage = false
	b.custom_minimum_size = Vector2(width, 7)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_stylebox_override("fill", UiSkin.gauge_fill(color))
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


# --- Top bar -------------------------------------------------------------------

func _build_top(root: Control) -> void:
	var panel := Panel.new()
	panel.position = Vector2(0, 0)
	panel.size = Vector2(W, TOP)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(panel)
	_accent(root, TOP - 1)
	var row := HBoxContainer.new()
	row.position = Vector2(4, 2)
	row.size = Vector2(W - 8, TOP - 4)
	row.add_theme_constant_override("separation", 3)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(row)
	_beacon_bar = _bar(AMBER, 44)
	_top["beacon"] = _label("")
	row.add_child(_readout([_icon("beacon"), _beacon_bar, _top["beacon"]]))
	_top["night"] = _label("")
	row.add_child(_readout([_icon("night"), _top["night"]]))
	_top["scrap"] = _label("", AMBER)
	row.add_child(_readout([_icon("scrap"), _top["scrap"]]))
	_top["power"] = _label("")
	_top["crew"] = _label("")
	row.add_child(_readout([_icon("power"), _top["power"], _icon("crew"), _top["crew"]]))
	_top["hours"] = _label("", AMBER)
	_top["hours_box"] = _readout([_icon("sun"), _top["hours"]])
	_top["hours_box"].tooltip_text = "Daylight left. Walking uses it; building doesn't."
	_top["hours_box"].mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(_top["hours_box"])
	_top["weather_icon"] = _icon("moon")
	_top["weather"] = _label("")
	row.add_child(_readout([_top["weather_icon"], _top["weather"]]))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)
	# Night only: the swarm, kills and the keeper.
	_top["aliens"] = _label("")
	_top["kills"] = _label("")
	_keeper_bar = _bar(UiSkin.CYAN, 30)
	_top["keeper"] = _label("", DIM, 9)
	var night := HBoxContainer.new()
	night.add_theme_constant_override("separation", 3)
	night.mouse_filter = Control.MOUSE_FILTER_IGNORE
	night.add_child(_readout([_icon("alien"), _top["aliens"], _icon("skull"), _top["kills"]]))
	night.add_child(_readout([_icon("heart"), _keeper_bar, _top["keeper"]]))
	row.add_child(night)
	_night_group = night
	for spec: Array in [["menu", "Menu (Esc)", toggle_menu], ["log", "Message log (L)", toggle_log], ["help", "How to play (H)", toggle_help]]:
		var b := _small_button(spec[0], spec[1], spec[2])
		row.add_child(b)
		_small_buttons.append(b)


## A thin amber line along a bar's inner edge, brighter at the ends.
func _accent(root: Control, y: float) -> void:
	for spec: Array in [[0.0, W, 0.25], [0.0, 40.0, 0.9], [W - 40.0, 40.0, 0.9]]:
		var line := ColorRect.new()
		line.color = Color(AMBER, spec[2])
		line.position = Vector2(spec[0], y)
		line.size = Vector2(spec[1], 1)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(line)


func _sep() -> Control:
	var c := ColorRect.new()
	c.color = EDGE
	c.custom_minimum_size = Vector2(1, 12)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _small_button(icon: String, tip: String, action: Callable) -> Button:
	var b := Button.new()
	b.icon = UiIcons.get_icon(icon)
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(16, 15)
	b.add_theme_constant_override("h_separation", 0)
	b.pressed.connect(action)
	return b


# --- Bottom bar ----------------------------------------------------------------

func _build_bottom(root: Control) -> void:
	var panel := Panel.new()
	panel.position = Vector2(0, H - BOTTOM)
	panel.size = Vector2(W, BOTTOM)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(panel)
	_accent(root, H - BOTTOM)
	var row := HBoxContainer.new()
	row.position = Vector2(4, H - BOTTOM + 4)
	row.add_theme_constant_override("separation", 3)
	root.add_child(row)
	for spec: Array in TOOLS:
		var cost: int = int(Sim().BUILD[spec[0]]["cost"]) if Sim().BUILD.has(spec[0]) else -1
		var b := _tool_button(spec, cost)
		b.toggle_mode = true
		b.pressed.connect(func() -> void: game._set_tool(spec[0]))
		row.add_child(b)
		_tool_buttons[spec[0]] = b
	for spec: Array in ABILITIES:
		var b := _tool_button(spec, -1)
		b.toggle_mode = true
		b.pressed.connect(func() -> void:
			game.ability = spec[0]
			game._sfx.play("click")
			refresh())
		row.add_child(b)
		_ability_buttons[spec[0]] = b
	_start = Button.new()
	_start.focus_mode = Control.FOCUS_NONE
	_start.icon = UiIcons.get_icon("night")
	_start.custom_minimum_size = Vector2(146, 34)
	_start.position = Vector2(W - 150, H - BOTTOM + 4)
	_start.tooltip_text = "Start the night (Enter)"
	_start.add_theme_color_override("font_color", AMBER)
	_start.add_theme_color_override("font_hover_color", Color.WHITE)
	_start.add_theme_stylebox_override("normal", UiSkin.hazard(false))
	_start.add_theme_stylebox_override("hover", UiSkin.hazard(true))
	_start.add_theme_stylebox_override("pressed", UiSkin.hazard(true))
	_start.add_theme_font_override("font", _caps)
	_start.pressed.connect(func() -> void: game.sim._start_night())
	root.add_child(_start)
	_pause = Button.new()
	_pause.focus_mode = Control.FOCUS_NONE
	_pause.icon = UiIcons.get_icon("pause")
	_pause.custom_minimum_size = Vector2(52, 34)
	_pause.position = Vector2(W - 112, H - BOTTOM + 4)
	_pause.tooltip_text = "Pause (Space)"
	_pause.pressed.connect(func() -> void: game._toggle_pause())
	root.add_child(_pause)
	_speed = Button.new()
	_speed.focus_mode = Control.FOCUS_NONE
	_speed.icon = UiIcons.get_icon("speed")
	_speed.custom_minimum_size = Vector2(52, 34)
	_speed.position = Vector2(W - 56, H - BOTTOM + 4)
	_speed.tooltip_text = "Speed 1x, 2x, 4x, 8x (F)"
	_speed.pressed.connect(func() -> void: game._toggle_speed())
	root.add_child(_speed)
	_hint = _label("", DIM, 9)
	_hint.position = Vector2(6, H - BOTTOM - 13)
	_hint.size = Vector2(300, 12)
	root.add_child(_hint)


## A square button: the icon, the cost or name under it, the hotkey in the
## corner, a tooltip with what it does.
func _tool_button(spec: Array, cost: int) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(TOOL_W, 34)
	b.tooltip_text = "%s [%s]%s\n%s" % [spec[3], spec[1], ("   %d scrap" % cost) if cost >= 0 else "", spec[4]]
	var icon := _icon(spec[2])
	icon.position = Vector2(floorf((TOOL_W - 11) / 2.0), 5)
	icon.size = Vector2(11, 11)
	b.add_child(icon)
	var caption := _label(str(cost) if cost >= 0 else String(spec[3]), TEXT, 9 if cost >= 0 else 8)
	caption.position = Vector2(0, 19)
	caption.size = Vector2(TOOL_W, 13)
	caption.clip_text = true
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if cost >= 0:
		caption.add_theme_color_override("font_color", AMBER)
	b.add_child(caption)
	b.set_meta("caption", caption)
	var key := _label(spec[1], DIM, 8)
	key.position = Vector2(2, 0)
	b.add_child(key)
	return b


static func Sim() -> GDScript:
	return HordeSim


# --- Message feed and log ----------------------------------------------------

func _build_feed(root: Control) -> void:
	_feed = VBoxContainer.new()
	_feed.position = Vector2(6, H - BOTTOM - 16 - FEED_LINES * 26)
	_feed.size = Vector2(FEED_W, FEED_LINES * 26)
	_feed.alignment = BoxContainer.ALIGNMENT_END
	_feed.add_theme_constant_override("separation", 1)
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_feed)


func _build_log(root: Control) -> void:
	_log = PanelContainer.new()
	_log.position = Vector2(6, TOP + 6)
	_log.size = Vector2(330, H - TOP - BOTTOM - 30)
	_log.custom_minimum_size = _log.size
	var box := VBoxContainer.new()
	_log.add_child(box)
	box.add_child(_header("MESSAGE LOG"))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_log_text = RichTextLabel.new()
	_log_text.bbcode_enabled = true
	_log_text.fit_content = true
	_log_text.scroll_active = false
	_log_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_text.add_theme_font_size_override("normal_font_size", 9)
	scroll.add_child(_log_text)
	_log.visible = false
	root.add_child(_log)


func say(text: String) -> void:
	var stamp := "N%d" % game.sim.night if game.sim != null else ""
	_log_lines.append("[color=#a39a8a]%s[/color]  %s" % [stamp, text])
	if _log_lines.size() > LOG_MAX:
		_log_lines = _log_lines.slice(_log_lines.size() - LOG_MAX)
	if _log.visible:
		_log_text.text = "\n".join(_log_lines)
	var l := _label(text, TEXT, 10)
	l.add_theme_color_override("font_shadow_color", EDGE_DARK)
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(FEED_W, 0)
	_feed.add_child(l)
	_feed_items.append([l, FEED_SECONDS])
	while _feed_items.size() > FEED_LINES:
		var old: Label = _feed_items.pop_front()[0]
		old.queue_free()


func toggle_log() -> void:
	_log.visible = not _log.visible
	if _log.visible:
		_log_text.text = "\n".join(_log_lines)


func toggle_help() -> void:
	help.visible = not help.visible


# --- Tonight panel -------------------------------------------------------------

func _build_day(root: Control) -> void:
	_day = PanelContainer.new()
	_day.position = Vector2(W - 176, TOP + 5)
	_day.custom_minimum_size = Vector2(170, 0)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	_day.add_child(box)
	_day_title = _header("")
	box.add_child(_day_title)
	var wrow := HBoxContainer.new()
	_day_weather_icon = _icon("moon")
	_day_weather_icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	wrow.add_child(_day_weather_icon)
	_day_weather = _label("", Color("#cfe0ea"), 9)
	_day_weather.autowrap_mode = TextServer.AUTOWRAP_WORD
	_day_weather.custom_minimum_size = Vector2(146, 0)
	wrow.add_child(_day_weather)
	box.add_child(wrow)
	_day_rows = GridContainer.new()
	_day_rows.columns = 2
	_day_rows.add_theme_constant_override("h_separation", 6)
	_day_rows.add_theme_constant_override("v_separation", 0)
	box.add_child(_day_rows)
	_day_reason = _label("", Color("#ff9a80"), 9)
	_day_reason.autowrap_mode = TextServer.AUTOWRAP_WORD
	_day_reason.custom_minimum_size = Vector2(160, 0)
	box.add_child(_day_reason)
	for section: Array in [["DEFENCES", false], ["KEEPER", true]]:
		box.add_child(_header(section[0]))
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 2)
		grid.add_theme_constant_override("v_separation", 2)
		box.add_child(grid)
		for k: String in HordeSim.UPGRADES:
			if bool(HordeSim.UPGRADES[k].get("keeper", false)) == section[1]:
				grid.add_child(_upgrade_button(k))
	root.add_child(_day)


const UPGRADE_SHORT := {"range": "Range", "rate": "Fire rate", "walls": "Walls", "catapult": "Catapult",
	"k_gun": "Rifle", "k_speed": "Boots", "k_armour": "Armour", "k_morale": "Morale"}


func _upgrade_button(k: String) -> Button:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(80, 0)
		b.clip_text = true
		b.tooltip_text = HordeSim.UPGRADES[k]["label"]
		b.add_theme_font_size_override("font_size", 8)
		b.pressed.connect(func() -> void:
			if game.sim.buy_upgrade(k):
				say("Bought: %s." % HordeSim.UPGRADES[k]["label"])
				game._sfx.play("place")
			refresh())
		_upgrade_buttons[k] = b
		return b


func _pawn_icon(kind: int) -> TextureRect:
	var at := AtlasTexture.new()
	at.atlas = _pawns
	at.region = Rect2(0, kind * PawnAtlas.CELL_H, PawnAtlas.CELL_W, PawnAtlas.CELL_H)
	var r := TextureRect.new()
	r.texture = at
	r.custom_minimum_size = Vector2(14, 16)
	r.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


func _refresh_day() -> void:
	var sim: HordeSim = game.sim
	_day.visible = sim.phase == "day" and not help.visible
	if not _day.visible:
		return
	var extra := roundi(HordeSim.wave_size(sim.night) * HordeSim.NOISE_PER_CACHE * sim.noise)
	_day_title.text = "TONIGHT: %d%s" % [HordeSim.wave_size(sim.night) + extra, " + OVERLORD" if HordeSim.is_boss_night(sim.night) else " HOSTILES"]
	_day_weather_icon.texture = UiIcons.get_icon(WEATHER_ICON.get(sim.weather, "moon"))
	_day_weather.text = sim.weather_text()
	for c: Node in _day_rows.get_children():
		c.queue_free()
	var counts := sim.wave_counts()
	for j: int in range(counts.size()):
		if counts[j] <= 0:
			continue
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 3)
		r.add_child(_pawn_icon(j))
		r.add_child(_label(str(counts[j]), DIM, 9))
		r.set_meta("kind", j)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_day_rows.add_child(r)
	_day_reason.text = sim.wave_reason
	_day_reason.visible = sim.wave_reason != ""
	_day.reset_size()
	_day.position.x = W - _day.size.x - 4
	for k: String in _upgrade_buttons:
		var cost := sim.upgrade_cost(k)
		var b: Button = _upgrade_buttons[k]
		var lvl: int = sim.upgrades[k]
		var pips := "|".repeat(lvl) + "·".repeat(int(HordeSim.UPGRADES[k]["max"]) - lvl)   # glyphs the bundled font has (web has no fallback)
		b.text = "%s %s %s" % [pips, UPGRADE_SHORT.get(k, k), "max" if cost < 0 else str(cost)]
		b.disabled = cost < 0 or sim.scrap < cost


# --- Tooltip for buildings under the cursor ----------------------------------

func _build_tip(root: Control) -> void:
	_tip = PanelContainer.new()
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.add_theme_stylebox_override("panel", _box(Color(BG_DEEP, 0.94), EDGE, 4))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 1)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.add_child(box)
	_tip_title = _label("", AMBER, 10)
	box.add_child(_tip_title)
	_tip_text = _label("", TEXT, 9)
	_tip_text.autowrap_mode = TextServer.AUTOWRAP_WORD
	_tip_text.custom_minimum_size = Vector2(150, 0)
	box.add_child(_tip_text)
	_mind = Control.new()
	_mind.custom_minimum_size = Vector2(150, 58)
	_mind.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mind.draw.connect(_draw_mind)
	box.add_child(_mind)
	_tip.visible = false
	root.add_child(_tip)


const KIND_NAMES := {"wall": "Wall", "turret": "Gun pit", "mg": "MG bunker", "catapult": "Catapult",
	"light": "Floodlight", "generator": "Generator", "mine": "Mine"}
const ALIEN_NAMES := ["Drone", "Crusher", "Spitter", "Overseer", "Bloater"]
const ALIEN_BLURBS := [
	"The mass of the swarm. Weak alone, scared easily.",
	"Armoured; smashes through walls. Hard to frighten.",
	"Spits acid at buildings from 5 tiles. Goes for generators.",
	"Steadies every alien near it. Kill it first.",
	"Swollen with acid; bursts against walls.",
]
const ACT_COLORS := [Color("#efe8d2"), Color("#8fd09a"), Color("#a6c4d4"), Color("#e0553a")]

var _tip_title: Label
var _mind: Control
var _mind_i := -1


func _refresh_tip() -> void:
	var sim: HordeSim = game.sim
	var mouse: Vector2 = game.mouse_screen()
	var c: Vector2i = game._cell_under_mouse()
	var title := ""
	var text := ""
	_mind_i = -1
	var on_map := mouse.y > TOP and mouse.y < H - BOTTOM and not help.visible and not overlay.visible
	var i: int = game.alien_under_mouse() if on_map else -1
	# Hovering a row of the Tonight panel: what that kind of alien is.
	var row_kind := -1
	if _day.visible and not overlay.visible:
		for r: Control in _day_rows.get_children():
			if not r.is_queued_for_deletion() and r.get_global_rect().grow(1.0).has_point(mouse):
				row_kind = int(r.get_meta("kind"))
	if row_kind >= 0:
		title = ALIEN_NAMES[row_kind]
		text = "Health %d\n%s" % [HordeSim.TYPE_HP[row_kind], ALIEN_BLURBS[row_kind]]
	elif i >= 0:
		_mind_i = i
		var k: int = sim.kind[i]
		title = "OVERLORD" if sim.boss[i] != 0 else ALIEN_NAMES[k]
		var tags: Array[String] = []
		if sim.scout[i] != 0:
			tags.append("scout")
		if sim.fleeing[i]:
			tags.append("fleeing")
		if sim.fury[i] > 0.0:
			tags.append("furious")
		if tags.size() > 0:
			title += "  (" + ", ".join(tags) + ")"
		text = "Health %d/%d\n%s" % [sim.hp[i], (HordeSim.WARLORD_HP if sim.boss[i] != 0 else HordeSim.TYPE_HP[k]), "Never panics; rallies the swarm. Kill it and they break." if sim.boss[i] != 0 else ALIEN_BLURBS[k]]
	elif on_map and sim.occupied(c):
		c = sim.anchor_of(c)
		var st: Dictionary = sim.structures[c]
		var kind: String = st["kind"]
		title = KIND_NAMES.get(kind, kind)
		var lines: Array[String] = ["Health %d/%d" % [ceili(float(st["hp"])), int(st["max_hp"])]]
		var gun: Dictionary = sim.turret_at(c)
		if not gun.is_empty():
			lines.append("Range %.1f   %.1f shots/s" % [float(gun["range"]), float(gun["rate"]) * sim.post_rate(c)])
			lines.append("Kills %d" % int(gun.get("kills", 0)))
		elif kind == "catapult":
			lines.append("Range %d-%d   boulder every %.1f s" % [int(HordeSim.BUILD["catapult"]["min_range"]), int(HordeSim.BUILD["catapult"]["range"]), 1.0 / sim.catapult_rate()])
		elif kind == "light":
			lines.append("Lights %.1f tiles; frightens aliens in it" % float(HordeSim.BUILD["light"]["radius"]))
		elif kind == "generator":
			lines.append("+%d power" % int(HordeSim.BUILD["generator"]["power"]))
		if HordeSim.POWER_USE.has(kind):
			lines.append("Powered" if sim.is_powered(c) else "NO POWER: build a generator")
		if sim.manned.has(c):
			lines.append("Crewed by %s" % String(sim.manned[c]))
		if sim.keeper_mans(c):
			lines.append("The keeper is on it")
		elif not gun.is_empty() or kind == "catapult":
			lines.append("Hold: keeper mans it" if _touch() else "Right-click: keeper mans it")
		if c == sim.marked:
			lines.append("The swarm remembers this one")
		text = "\n".join(lines)
	elif on_map and sim.bridge_at(c) >= 0:
		title = "Bridge"
		text = "Blown. Repair tool by day to rebuild (60)." if sim.bridge_is_blown(sim.bridge_at(c)) else "%s to blow it (20). Whatever is on it drowns." % ("Sell tool" if _touch() else "B")
	_tip.visible = title != ""
	_mind.visible = _mind_i >= 0 and sim.phase == "night"
	if _tip.visible:
		_tip_title.text = title
		_tip_text.text = text
		_mind.queue_redraw()
		_tip.reset_size()
		var at := mouse + Vector2(14, 12)
		if at.x + _tip.size.x > W:
			at.x = mouse.x - 14 - _tip.size.x
		_tip.position = at.clamp(Vector2(0, TOP), Vector2(W, H - BOTTOM) - _tip.size).round()


## The alien's mind: its stance against its comfort zone, and the four moves
## it weighed, the chosen one marked.
func _draw_mind() -> void:
	var sim: HordeSim = game.sim
	var i := _mind_i
	if i < 0 or i >= sim.n:
		return
	var w := _mind.size.x
	var tgt := sim.comfort_target(i)
	_mind.draw_string(_font, Vector2(0, 9), "Nerve", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, DIM)
	var bx := 32.0
	var bw := w - bx
	_mind.draw_rect(Rect2(bx, 3, bw, 6), Color("#2a2622"))
	var lo := clampf(tgt - HordeSim.STANCE_BAND, 0.0, 1.0)
	var hi := clampf(tgt + HordeSim.STANCE_BAND, 0.0, 1.0)
	_mind.draw_rect(Rect2(bx + lo * bw, 3, (hi - lo) * bw, 6), Color(0.35, 0.7, 0.4, 0.7))
	_mind.draw_rect(Rect2(bx + sim.courage[i] * bw - 1, 1, 2, 10), AMBER)
	var y := 22.0
	for opt: Dictionary in sim.evaluate(i):
		var a: int = opt["act"]
		var chosen: bool = a == sim.act[i] and not sim.fleeing[i]
		var col: Color = AMBER if chosen else (ACT_COLORS[a] if opt["in_band"] else Color("#5e574d"))
		_mind.draw_string(_font, Vector2(0, y), ("> " if chosen else "  ") + String(HordeSim.ACT_NAMES[a]), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, col)
		if not opt["in_band"]:
			_mind.draw_string(_font, Vector2(92, y), "too risky" if float(opt["stance"]) < tgt else "too safe", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color("#5e574d"))
		y += 11.0


# --- Help, title and end cards ---------------------------------------------

## The manual: topics down the left, the page on the right.
func _build_help() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(Color(BG_DEEP, 0.97), AMBER, 6))
	panel.position = Vector2(40, TOP + 6)
	panel.custom_minimum_size = Vector2(W - 80, H - TOP - BOTTOM - 12)
	panel.size = panel.custom_minimum_size
	var box := VBoxContainer.new()
	panel.add_child(box)
	var head := HBoxContainer.new()
	head.add_child(_header("FIELD MANUAL"))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var tips := Button.new()
	tips.text = "Show tips again"
	tips.focus_mode = Control.FOCUS_NONE
	tips.add_theme_font_size_override("font_size", 8)
	tips.pressed.connect(func() -> void:
		coach.reset()
		say("Tips are back on; they show as things come up."))
	head.add_child(tips)
	var close := Button.new()
	close.text = "Close (H)"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func() -> void: panel.visible = false)
	head.add_child(close)
	box.add_child(head)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 6)
	box.add_child(body)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 1)
	list.custom_minimum_size = Vector2(110, 0)
	body.add_child(list)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	_page = RichTextLabel.new()
	_page.bbcode_enabled = true
	_page.fit_content = true
	_page.scroll_active = false
	_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page.add_theme_font_size_override("normal_font_size", 9)
	_page.add_theme_font_size_override("bold_font_size", 10)
	scroll.add_child(_page)
	var group := ButtonGroup.new()
	for topic: String in MANUAL:
		var b := Button.new()
		b.text = topic
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 9)
		b.pressed.connect(func() -> void:
			_page.text = "[b][color=#ffd23a]%s[/color][/b]\n\n%s" % [topic.to_upper(), MANUAL[topic]]
			scroll.scroll_vertical = 0)
		list.add_child(b)
		if list.get_child_count() == 1:
			b.button_pressed = true
			b.pressed.emit()
	return panel


var _page: RichTextLabel
var coach: Coach


# --- Title and lore ----------------------------------------------------------

var title_screen: Control
var _lore_i := 0
var _lore_text: RichTextLabel
var _title_box: Control
const AI_BLURBS := [
	"Scouts, pivots when an attack fails, learns your base night to night.",
	"Five set plans (flood, spearhead, pincer, siege, feint), switched at random every 30-45 s.",
]
var _lore_box: Control
var map_choice := 0

const LORE := [
	"[b]RELAY BEACON 7[/b]\n\nThe colony on Graywell was meant to last a hundred years. It lasted nine. When the hives under the hills woke, the evacuation took everyone it could carry and left the beacon behind to guide the last ship home.",
	"You are its keeper. One rifle, a few crates of scrap, and a beacon that sings to the sky every second of every night.\n\nThe swarm hears it too.",
	"They come at dark, from the edges of the map, by the thousand. They are not mindless: they feel fear, they learn where they die, and they come back smarter.\n\n[color=#ffd23a]The ship lands after the eighth night. Keep the beacon lit until then.[/color]",
]


func _build_title(root: Control) -> void:
	title_screen = Control.new()
	title_screen.size = Vector2(W, H)
	root.add_child(title_screen)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.035, 0.05, 0.92)
	bg.size = Vector2(W, H)
	title_screen.add_child(bg)
	# The menu.
	_title_box = VBoxContainer.new()
	_title_box.position = Vector2(200, 52)
	_title_box.custom_minimum_size = Vector2(240, 0)
	_title_box.add_theme_constant_override("separation", 6)
	title_screen.add_child(_title_box)
	var name := _label("GRAYWELL", AMBER, 26)
	name.add_theme_font_override("font", _caps)
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_box.add_child(name)
	var sub := _label("RELAY BEACON 7  ·  HOLD FOR 8 NIGHTS", DIM, 9)
	sub.add_theme_font_override("font", _caps)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_box.add_child(sub)
	_title_box.add_child(Control.new())
	_continue = Button.new()
	_continue.focus_mode = Control.FOCUS_NONE
	_continue.add_theme_color_override("font_color", AMBER)
	_continue.pressed.connect(func() -> void:
		game._sfx.play("click")
		game.load_game(Profile.latest_save()))
	_title_box.add_child(_continue)
	_title_box.add_child(_header("SELECT MAP"))
	var maps := HBoxContainer.new()
	maps.add_theme_constant_override("separation", 4)
	var group := ButtonGroup.new()
	for k: int in range(game.MAPS.size()):
		if not game.map_available(k):
			continue
		var b := Button.new()
		b.text = game.MAPS[k]["name"]
		b.tooltip_text = game.MAPS[k]["blurb"]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = k == map_choice
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void:
			map_choice = k
			_map_blurb.text = game.MAPS[k]["blurb"]
			_refresh_records())
		maps.add_child(b)
	_title_box.add_child(maps)
	_map_blurb = _label(game.MAPS[map_choice]["blurb"], DIM, 9)
	_map_blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_map_blurb.custom_minimum_size = Vector2(240, 26)
	_title_box.add_child(_map_blurb)
	# Which swarm AI the next game uses (kept in the settings).
	_title_box.add_child(_header("SWARM AI"))
	var ais := HBoxContainer.new()
	ais.add_theme_constant_override("separation", 4)
	var ai_group := ButtonGroup.new()
	var ai_blurb := _label("", DIM, 9)
	ai_blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ai_blurb.custom_minimum_size = Vector2(240, 18)
	for spec: Array in [[false, "Adaptive", AI_BLURBS[0]], [true, "Scripted", AI_BLURBS[1]]]:
		var on: bool = spec[0]
		var blurb: String = spec[2]
		var b := Button.new()
		b.text = spec[1]
		b.tooltip_text = blurb
		b.toggle_mode = true
		b.button_group = ai_group
		b.button_pressed = bool(Profile.setting("scripted_ai")) == on
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void:
			Profile.set_setting("scripted_ai", on)
			ai_blurb.text = blurb)
		ais.add_child(b)
		if b.button_pressed:
			ai_blurb.text = blurb
	_title_box.add_child(ais)
	_title_box.add_child(ai_blurb)
	var begin := Button.new()
	begin.text = "Begin"
	begin.focus_mode = Control.FOCUS_NONE
	begin.add_theme_color_override("font_color", AMBER)
	begin.add_theme_font_size_override("font_size", 12)
	begin.pressed.connect(_start_lore)
	_title_box.add_child(begin)
	var manual := Button.new()
	manual.text = "Manual"
	manual.focus_mode = Control.FOCUS_NONE
	manual.pressed.connect(func() -> void:
		help.visible = true
		help.move_to_front())
	_title_box.add_child(manual)
	# Past runs and bests, on the right.
	var rec := PanelContainer.new()
	_records_panel = rec
	rec.position = Vector2(452, 70)
	rec.custom_minimum_size = Vector2(176, 0)
	title_screen.add_child(rec)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 4)
	rec.add_child(rv)
	rv.add_child(_header("RECORDS"))
	_records = _label("", TEXT, 9)
	_records.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_records.custom_minimum_size = Vector2(164, 0)
	rv.add_child(_records)
	# The lore slides.
	_lore_box = PanelContainer.new()
	_lore_box.add_theme_stylebox_override("panel", _box(BG, EDGE, 12))
	_lore_box.position = Vector2(140, 80)
	_lore_box.custom_minimum_size = Vector2(360, 0)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 10)
	_lore_box.add_child(lv)
	_lore_text = RichTextLabel.new()
	_lore_text.bbcode_enabled = true
	_lore_text.fit_content = true
	_lore_text.scroll_active = false
	_lore_text.custom_minimum_size = Vector2(340, 0)
	_lore_text.add_theme_font_size_override("normal_font_size", 11)
	_lore_text.add_theme_font_size_override("bold_font_size", 12)
	lv.add_child(_lore_text)
	var row := HBoxContainer.new()
	var skip := Button.new()
	skip.text = "Skip"
	skip.focus_mode = Control.FOCUS_NONE
	skip.pressed.connect(_finish_title)
	row.add_child(skip)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	var next := Button.new()
	next.text = "Next"
	next.focus_mode = Control.FOCUS_NONE
	next.add_theme_color_override("font_color", AMBER)
	next.pressed.connect(_next_lore)
	row.add_child(next)
	lv.add_child(row)
	_lore_box.visible = false
	title_screen.add_child(_lore_box)


var _map_blurb: Label


func show_title() -> void:
	title_screen.visible = true
	_title_box.visible = true
	_records_panel.visible = true
	var f := Profile.latest_save()
	var d := Profile.read_save(f) if f != "" else {}
	_continue.visible = not d.is_empty() and game.map_available(int(d["map"]))
	if _continue.visible:
		_continue.text = "Continue: %s, day %d" % [String(game.MAPS[int(d["map"])]["name"]), int(d["sim"]["night"])]
	_refresh_records()
	_lore_box.visible = false
	overlay.visible = false


## Bests on the chosen map and the last few runs anywhere.
func _refresh_records() -> void:
	var name: String = game.MAPS[map_choice]["name"]
	var best := Profile.best(name)
	var lines: Array[String] = []
	if best.is_empty():
		lines.append("No runs on %s yet." % name)
	else:
		lines.append("Best on %s:\n %d nights, score %d%s" % [name, int(best["nights"]), int(best["score"]), " (endless)" if best.get("endless", false) else ""])
	var runs := Profile.list_runs()
	if not runs.is_empty():
		lines.append("\nLast runs:")
		for r: Dictionary in runs.slice(0, 6):
			var nn := int(r["nights"])
			var mark := "landed" if r.get("won", false) and not r.get("endless", false) else "%d night%s" % [nn, "" if nn == 1 else "s"]
			lines.append(" %s  %s  %d" % [String(r["map"]).get_slice(" ", 0), mark, int(r["score"])])
	_records.text = "\n".join(lines)


func _start_lore() -> void:
	game._sfx.play("click")
	game.map_index = map_choice
	game._new_game()
	_lore_i = -1
	_title_box.visible = false
	_records_panel.visible = false
	_lore_box.visible = true
	_next_lore()


func _next_lore() -> void:
	_lore_i += 1
	if _lore_i >= LORE.size():
		_finish_title()
		return
	_lore_text.text = LORE[_lore_i]


func _finish_title() -> void:
	title_screen.visible = false
	game._sfx.play("click")


func _build_overlay() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(Color(BG_DEEP, 0.97), AMBER, 14))
	panel.custom_minimum_size = Vector2(320, 0)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(col)
	overlay_text = RichTextLabel.new()
	overlay_text.bbcode_enabled = true
	overlay_text.fit_content = true
	overlay_text.scroll_active = false
	overlay_text.custom_minimum_size = Vector2(292, 0)
	overlay_text.add_theme_font_size_override("normal_font_size", 10)
	overlay_text.add_theme_font_size_override("bold_font_size", 10)
	overlay_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(overlay_text)
	_overlay_buttons = VBoxContainer.new()
	_overlay_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_overlay_buttons.add_theme_constant_override("separation", 3)
	col.add_child(_overlay_buttons)
	panel.visible = false
	# With no buttons, a click anywhere closes it.
	panel.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and _overlay_buttons.get_child_count() == 0:
			panel.visible = false)
	return panel


## A message in the middle of the screen; `buttons` is [[label, Callable], ...].
func show_overlay(bbcode: String, buttons: Array = [], _card: bool = false) -> void:
	overlay_text.text = "[center]%s[/center]" % bbcode
	for c: Node in _overlay_buttons.get_children():
		_overlay_buttons.remove_child(c)
		c.queue_free()
	for spec: Array in buttons:
		var b := Button.new()
		b.text = spec[0]
		b.focus_mode = Control.FOCUS_NONE
		var act: Callable = spec[1]
		b.pressed.connect(func() -> void:
			game._sfx.play("click")
			overlay.visible = false
			act.call())
		_overlay_buttons.add_child(b)
	_overlay_buttons.visible = not buttons.is_empty()
	overlay.visible = true
	help.visible = false
	overlay.reset_size()
	overlay.position = ((Vector2(W, H) - overlay.size) / 2.0).round()


# --- Pause menu and settings ----------------------------------------------------

## True while something covers the game and the night should wait.
func blocking() -> bool:
	return help.visible or overlay.visible or title_screen.visible or menu.visible or coach.is_open()


func toggle_menu() -> void:
	if help.visible:
		help.visible = false
		return
	menu.visible = not menu.visible
	if menu.visible:
		_show_menu_page(false)
		menu.move_to_front()


func _build_menu() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(BG, AMBER, 10))
	panel.visible = false
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	panel.add_child(col)
	_menu_main = VBoxContainer.new()
	_menu_main.add_theme_constant_override("separation", 4)
	col.add_child(_menu_main)
	_menu_main.add_child(_header("PAUSED"))
	var items := [
		["resume", "Resume", func() -> void: menu.visible = false],
		["save", "Save game", func() -> void:
			if game.save_game(Profile.SAVE):
				game._say("Game saved.")
				menu.visible = false],
		["load", "Load saved game", func() -> void: game.load_game(Profile.SAVE)],
		["dawn", "Back to this dawn", func() -> void: game.load_game(Profile.AUTO)],
		["settings", "Settings", func() -> void: _show_menu_page(true)],
		["manual", "Manual", func() -> void:
			menu.visible = false
			toggle_help()],
		["log", "Message log", func() -> void:
			menu.visible = false
			toggle_log()],
		["restart", "Restart map", func() -> void: game.restart()],
		["title", "Quit to title", func() -> void: game.quit_to_title()],
		["quit", "Quit game", func() -> void: game.get_tree().quit()],
	]
	for it: Array in items:
		var b := Button.new()
		b.text = it[1]
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(150, 0)
		var act: Callable = it[2]
		b.pressed.connect(func() -> void:
			game._sfx.play("click")
			act.call())
		_menu_main.add_child(b)
		_menu_buttons[it[0]] = b
	_menu_buttons["quit"].visible = not OS.has_feature("web")
	_menu_buttons["log"].visible = false   # touch only: the L key does it
	# Settings page.
	_menu_settings = VBoxContainer.new()
	_menu_settings.add_theme_constant_override("separation", 5)
	col.add_child(_menu_settings)
	_menu_settings.add_child(_header("SETTINGS"))
	for pair: Array in [["sfx", "Sound"], ["music", "Music"]]:
		var row := HBoxContainer.new()
		row.add_child(_fixed_label(pair[1], 46))
		var sl := HSlider.new()
		sl.min_value = 0.0
		sl.max_value = 1.0
		sl.step = 0.05
		sl.value = float(Profile.setting(pair[0]))
		sl.custom_minimum_size = Vector2(110, 12)
		sl.focus_mode = Control.FOCUS_NONE
		sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var key: String = pair[0]
		sl.value_changed.connect(func(v: float) -> void: Profile.set_setting(key, v))
		row.add_child(sl)
		_menu_settings.add_child(row)
	var sp := HBoxContainer.new()
	sp.add_theme_constant_override("separation", 2)
	sp.add_child(_fixed_label("Speed", 46))
	var group := ButtonGroup.new()
	for v: int in [1, 2, 4]:
		var b := Button.new()
		b.text = "%dx" % v
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.button_pressed = int(Profile.setting("speed")) == v
		b.tooltip_text = "Night speed at the start of each game"
		b.pressed.connect(func() -> void:
			Profile.set_setting("speed", v)
			game._speed = v
			refresh())
		sp.add_child(b)
	_menu_settings.add_child(sp)
	for spec: Array in [["shake", "Screen shake"], ["tips", "Tips"], ["fps", "Show FPS"], ["solid_walls", "Solid walls*"]]:
		var row := HBoxContainer.new()
		row.add_child(_fixed_label(spec[1], 78))
		var b := Button.new()
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(36, 0)
		b.button_pressed = coach.enabled if spec[0] == "tips" else bool(Profile.setting(spec[0]))
		if spec[0] == "solid_walls":
			b.tooltip_text = "Trial rule: walls are 3x tougher but guns can't shoot across them. Takes effect on a new game."
		b.text = "On" if b.button_pressed else "Off"
		var key: String = spec[0]
		b.toggled.connect(func(on: bool) -> void:
			b.text = "On" if on else "Off"
			if key == "fps":
				_fps.visible = on
			if key != "tips":
				Profile.set_setting(key, on)
			elif on:
				coach.reset()
			else:
				coach.enabled = false
				coach._save())
		row.add_child(b)
		_menu_settings.add_child(row)
	var back := Button.new()
	back.text = "Back"
	back.focus_mode = Control.FOCUS_NONE
	back.pressed.connect(func() -> void: _show_menu_page(false))
	_menu_settings.add_child(back)
	return panel


func _fixed_label(text: String, w: float) -> Label:
	var l := _label(text, DIM, 9)
	l.custom_minimum_size = Vector2(w, 0)
	return l


func _show_menu_page(settings: bool) -> void:
	_menu_main.visible = not settings
	_menu_settings.visible = settings
	# Thumb-sized rows on a touch screen.
	var touch := _touch()
	_menu_buttons["log"].visible = touch
	for page: VBoxContainer in [_menu_main, _menu_settings]:
		for c: Node in page.get_children():
			if c is Button:
				(c as Button).custom_minimum_size.y = 22.0 if touch else 0.0
			elif c is HBoxContainer:
				for cc: Node in c.get_children():
					if cc is Button:
						(cc as Button).custom_minimum_size.y = 20.0 if touch else 0.0
	var day: bool = game.sim.phase == "day"
	var save_btn: Button = _menu_buttons["save"]
	save_btn.disabled = not day
	save_btn.tooltip_text = "" if day else "Saves by day only (each dawn saves itself)"
	_menu_buttons["load"].disabled = not Profile.has_save(Profile.SAVE)
	_menu_buttons["dawn"].disabled = not Profile.has_save(Profile.AUTO)
	menu.reset_size()
	menu.position = ((Vector2(W, H) - menu.size) / 2.0).round()


# --- Where things are, for the tips ------------------------------------------

func tool_bar_rect() -> Rect2:
	var a: Button = _tool_buttons["wall"]
	var b: Button = _tool_buttons["crew"]
	return Rect2(a.global_position, b.global_position + b.size - a.global_position)


func tool_rect(t: String) -> Rect2:
	var b: Button = _tool_buttons[t]
	return Rect2(b.global_position, b.size)


func start_rect() -> Rect2:
	return Rect2(_start.global_position, _start.size)


func day_rect() -> Rect2:
	return Rect2(_day.global_position, _day.size)


func top_rect(k: String) -> Rect2:
	var l: Control = _top[k]
	return Rect2(l.global_position, l.size)


# --- Refresh -------------------------------------------------------------------

## After anything changes: which buttons show, which are selected.
func refresh() -> void:
	var sim: HordeSim = game.sim
	if sim == null:
		return
	var day := sim.phase == "day"
	var night := sim.phase == "night"
	for t: String in _tool_buttons:
		var b: Button = _tool_buttons[t]
		b.visible = day
		b.button_pressed = game.tool == t
		if sim.BUILD.has(t) and b.has_meta("caption"):
			var cap: Label = b.get_meta("caption")
			cap.text = str(sim.build_cost(t))
	for a: String in _ability_buttons:
		var b: Button = _ability_buttons[a]
		b.visible = night
		b.button_pressed = game.ability == a
	_start.visible = day
	_start.text = "START NIGHT %d" % sim.night
	_pause.visible = night
	_speed.visible = night
	_pause.modulate = AMBER if game._paused else Color.WHITE
	_pause.tooltip_text = "Resume (Space)" if game._paused else "Pause (Space)"
	_speed.text = "%dx" % game._speed
	_refresh_day()


## Every frame: numbers, cooldowns, the feed fading, the tooltip.
func tick(delta: float) -> void:
	var sim: HordeSim = game.sim
	if sim == null:
		return
	if _fps.visible:
		_fps.text = "%d fps" % Engine.get_frames_per_second()
	var touch := _touch()
	for b: Button in _small_buttons:
		b.visible = not touch
	_big_menu.visible = touch
	_fps.position.x = BIG_MENU.end.x + 4 if touch else 6.0
	# The log opens under the big menu button.
	_log.position.y = BIG_MENU.end.y + 4 if touch else TOP + 6.0
	_log.custom_minimum_size.y = H - BOTTOM - 24 - _log.position.y
	_log.size.y = _log.custom_minimum_size.y
	var win := DisplayServer.window_get_size()
	_portrait.visible = touch and win.y > win.x
	if _portrait.visible:
		_portrait.move_to_front()
	_beacon_bar.max_value = HordeSim.BEACON_HP
	_beacon_bar.value = maxi(0, sim.beacon_hp)
	_top["beacon"].text = str(maxi(0, sim.beacon_hp))
	var left := HordeSim.NIGHTS - sim.night + (0 if sim.phase == "night" else 1)
	if sim.endless:
		_top["night"].text = "NIGHT %d  ENDLESS" % sim.night
		_top["night"].tooltip_text = "Score %d: kills, plus %d a night held" % [sim.score(), HordeSim.SCORE_PER_NIGHT]
	else:
		_top["night"].text = "NIGHT %d/%d" % [sim.night, HordeSim.NIGHTS]
		_top["night"].tooltip_text = "The ship lands in %d night%s" % [left, "" if left == 1 else "s"]
	_top["scrap"].text = str(floori(sim.scrap))
	var use := sim.power_use()
	var supply := sim.power_supply()
	_top["power"].text = "%d/%d" % [use, supply]
	_top["power"].add_theme_color_override("font_color", RED if use > supply else TEXT)
	var busy := sim.manned.size() + sim.expeditions.size()
	_top["crew"].text = "%d" % sim.crew if busy == 0 else "%d (%d free)" % [sim.crew, sim.crew_free()]
	_top["weather_icon"].texture = UiIcons.get_icon(WEATHER_ICON.get(sim.weather, "moon"))
	_top["weather"].text = String(sim.weather).capitalize() + ("" if sim.phase == "night" else " tonight")
	var night := sim.phase == "night"
	_night_group.visible = night
	_top["hours_box"].visible = sim.phase == "day"
	_top["hours"].text = "%.1f h" % sim.day_hours
	_top["hours"].add_theme_color_override("font_color", RED if sim.day_hours < 1.0 else AMBER)
	if night:
		_top["aliens"].text = "%d" % sim.n + ("  +%d" % sim.to_spawn if sim.to_spawn > 0 else "")
		_top["kills"].text = str(sim.kills)
		_keeper_bar.max_value = sim.keeper_max_hp()
		_keeper_bar.value = maxf(0.0, sim.keeper_hp) if sim.keeper_down <= 0.0 else 0.0
		_top["keeper"].text = "down %ds" % ceili(sim.keeper_down) if sim.keeper_down > 0.0 else ""
		for spec: Array in ABILITIES:
			var cd := float(sim.cooldowns[spec[0]])
			var b: Button = _ability_buttons[spec[0]]
			(b.get_meta("caption") as Label).text = "%ds" % ceili(cd) if cd > 0.0 else String(spec[3])
			b.modulate = Color(0.6, 0.6, 0.6) if cd > 0.0 else Color.WHITE
	# The feed: each line fades out over its last second.
	var i := 0
	while i < _feed_items.size():
		_feed_items[i][1] -= delta
		var l: Label = _feed_items[i][0]
		l.modulate.a = clampf(float(_feed_items[i][1]), 0.0, 1.0)
		if float(_feed_items[i][1]) <= 0.0:
			l.queue_free()
			_feed_items.remove_at(i)
		else:
			i += 1
	_hint.text = _hint_text()
	_refresh_tip()
	if sim.phase == "day" and Engine.get_process_frames() % 15 == 0:
		_refresh_day()


func _hint_text() -> String:
	var sim: HordeSim = game.sim
	var touch := _touch()
	match sim.phase:
		"day":
			return "Hold: move keeper · two fingers: move, pinch: zoom" if touch else "Right-click: move keeper"
		"night":
			if game._paused:
				return "Paused" if touch else "Paused (Space)"
			if touch:
				return "Tap: %s · hold: move keeper · drag: look" % game.ability
			return "Left-click: %s · right-click: move" % game.ability
	return "" if touch else "Esc: menu"


## Whether the phone and tablet controls are on.
func _touch() -> bool:
	return game.touch != null and game.touch.active


const MANUAL := {
	"The goal": "A rescue ship lands after the [b]eighth night[/b], guided by your beacon. Each night the swarm walks in from the map edges and heads for the beacon. Every alien that touches it takes 1 of its 100 HP; at 0 you lose.\n\nBy day time is stopped: build, scavenge and buy upgrades, then start the night (Enter).\n\n[b]Saving:[/b] each dawn saves itself; Esc opens the menu to save, load or go back to this dawn. [b]Endless:[/b] after the landing you can keep going. The nights grow and an overlord comes every other night. Score is kills plus 500 a night held.",
	"Building": "Pick a tool from the bar (keys 1-0) and left-click the map. Hold and drag to build a line.\n\n[b]Wall[/b] (2): blocks the way. The swarm walks round, or breaks through if the detour is long.\n[b]Gun pit[/b] (60): shoots anything in its circle.\n[b]Catapult[/b] (90): lobs a boulder into the thickest crowd far away; can't hit close.\n[b]MG bunker[/b] (100): a hail of fire at short range. Needs power.\n[b]Floodlight[/b] (40): lights the ground. Guns always hit in its light, and aliens in it keep getting frightened. Needs power.\n[b]Mine[/b] (15): hidden, blows up the first alien on it.\n[b]Generator[/b] (60): +6 power.\n[b]Repair[/b] and [b]Sell[/b]: fix a damaged building, or get scrap back.\n\nGuns get dearer: each gun pit, MG bunker or catapult you already own makes the next of its kind 35% more expensive. Upgrades, repairs and walls are the cheap way to grow.\n\nThe [color=#ff9a80]red line[/color] shows the route tonight's swarm will take. It bends as you build: lead it past your guns.\n\n[b]Solid walls[/b] (trial rule, on by default, in Settings): walls are 3x tougher, but guns and the keeper can't shoot across them, nor across rock, cliffs or ruins. Catapults lob over; water doesn't block.",
	"Power": "The beacon gives 4 power, each generator 6. Floodlights and MG bunkers use 2 each. When you use more than you have, the ones furthest from the beacon go dark (red ! over them) and do nothing. Spitters go for generators first.",
	"Light and aim": "In the dark your guns hit about 7 shots in 10. Inside a floodlight, a flare or the beacon's glow they hit every time. Catapults lob into a flare's glow before anywhere else, so a flare is how you say [i]shoot here[/i].",
	"Keeper and crew": "Your keeper (blue) shoots on their own. Right-click to walk them somewhere; right-click a gun or catapult to man it (it fires 80% faster while they stand by it, instead of their rifle). At night, keys 1-3 choose an ability and left-click uses it:\n[b]Flare[/b]: lights an area and frightens everyone in it.\n[b]Charge[/b]: a dash that bowls aliens over.\n[b]Fix[/b]: repairs buildings round the keeper.\nIf the keeper's health runs out they go down for 8 s.\n\n[b]The day[/b] has 12 hours of daylight. Building is free, but walking uses daylight (the keeper is quick by day). Out on the map: crates of scrap (noisy: more aliens that night), stranded survivors (blue, waving), a [b]wreck[/b] (2 h to salvage: a free upgrade) and from day 2 [b]nests[/b] (2 h to burn: 15% fewer aliens tonight). Each dawn brings an event with a choice.\n[b]Crew:[/b] each survivor is crew. Each has a name. The Crew tool (0) on a gun or catapult posts one there: it fires 60% faster, but they die if it falls. On a crate, wreck or nest it sends one out instead: no daylight used, but they may not come back (the risk shows by the cursor). Spare crew repair at night.",
	"Upgrades": "Bought by day in the Tonight panel.\n[b]Defences:[/b] gun range, fire rate, wall health, catapult reload.\n[b]Keeper and crew:[/b] rifle (faster, further), boots (speed), armour (health), crew morale (gunners and repairs faster).",
	"The swarm": "[color=#b8c98f]Drone[/color]: the mass. Weak, scared easily.\n[color=#a07cc0]Crusher[/color]: armoured, smashes walls.\n[color=#d8e03a]Spitter[/color]: spits at buildings from 5 tiles, generators first.\n[color=#e0409a]Overseer[/color]: steadies the aliens round it. Kill it first.\n[color=#ff9a2a]Bloater[/color]: from night 2, bursts against walls.\n[color=#e8e08a]Scouts[/color] (pale yellow) run ahead to find your guns and go home to report.\n\n[color=#e0553a]The OVERLORD[/color] comes on nights 4 and 8: huge, never panics, tears through walls, and roars every 14 s so the swarm round it stops running and charges. Kill it and the swarm breaks.",
	"Swarm AI": "Picked on the title screen, for the whole game.\n[b]Adaptive[/b]: the Hive plans each night (probe, hammer, pincer...), scouts your sides, switches attack within seconds when one fails, pours in through a broken wall and remembers your base from night to night.\n[b]Scripted[/b]: five set plans (flood from all sides, spearhead, pincer, siege with brutes first, feint) picked at random, a new one every 30-45 s. They come straight in on their side and smash what is in the way.\nEither way every change of plan is called out and drawn as an arrow. F9 shows what the swarm is thinking.",
	"How they think": "Every alien has a [b]nerve[/b] (how safe it feels) and a comfort zone. About once a second it weighs four moves: push on, take the careful route, hold back in the dark, or charge, and picks the most useful one that keeps it as safe as it likes. Danger it knows about, light and losses shake it; darkness, numbers, and seeing a building fall steady it. Point at an alien at night to see this.\n\nThe swarm [b]learns[/b]: it guesses where your guns are from where it dies, and those who get away tell the rest (red on the map by day). Old knowledge fades, so moving guns fools it. Each night it is bolder, and it changes its makeup to answer your defences.\n\nEach night the Hive picks a [b]plan[/b] (the night preview hints at it): probe your sides first, hammer your weakest side, or hit two sides at once. It sends [b]squads[/b] in waves, not a steady stream: they gather out of range and go in together. When a squad is being slaughtered it [b]changes plan on the spot[/b]: it slides to another side or calls crushers and bloaters for the wall in its way, and you'll see it called out with an arrow. It remembers where it died. A slaughter can make survivors [color=#e07a6a]furious[/color] instead of afraid.",
	"Weather and bridges": "Each night has weather, shown in the top bar.\n[b]Fog[/b]: your guns reach a third less and lights dim, but the swarm sees little and guesses badly.\n[b]Rain[/b]: the swarm is slowed and lights dim.\n[b]Snow[/b]: everyone is slowed and the river freezes, so it can be crossed anywhere.\n\n[b]B[/b] over a bridge blows it up (20 scrap): whatever is on it drowns. Rebuild it by day with Repair (60).",
	"Controls": "[b]On a phone or tablet:[/b] tap to use a tool (drag a wall to draw a line; lift on the tool bar to cancel). Press and hold to walk the keeper, or to man a gun. Two fingers drag the map; pinch to zoom. At night tap to use the ability and drag to look around. The buttons top right open the menu, log and manual.\n\n[b]WASD[/b] or arrows: move the camera (hold [b]Shift[/b] to go faster). Mouse wheel: zoom. Middle-drag: pan.\n[b]1-0[/b]: tools by day, abilities (1-3) at night.\n[b]Enter[/b]: start the night.  [b]Space[/b]: pause.  [b]F[/b]: speed 1-2-4-8x.\n[b]B[/b]: blow the bridge under the cursor.\n[b]L[/b]: message log.  [b]H[/b]: this manual.  [b]Esc[/b]: menu (save, load, settings, restart).  [b]F11[/b]: fullscreen on/off.  [b]F12[/b]: screenshot.",
}
