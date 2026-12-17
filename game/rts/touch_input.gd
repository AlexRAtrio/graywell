class_name TouchInput
extends Node
## Phone and tablet controls for the horde game, turned into the same actions
## the mouse does:
##   tap            day: use the tool there; night: use the ability there
##   drag           day: move the build preview, lift to build (a wall, mine,
##                  sell or repair drag covers the whole line); night: pan
##   press and hold move the keeper there, or man the gun or catapult
##   two fingers    drag to pan, pinch to zoom
## Lifting a build drag over the bottom bar cancels it. Taps on the HUD never
## get here: its buttons take them first (Godot turns the touch into a click).
## While a finger is down, and a moment after, the finger is the "mouse" for
## the build preview and the info card.

## How far (in 640x360 screen pixels) a finger may wander and still tap or hold.
const TAP_SLOP := 6.0
## Seconds a still finger takes to become "press and hold".
const HOLD_TIME := 0.45
## Seconds the info card and preview stay after the finger lifts.
const LINGER := 2.5
## How far two fingers must spread (or close) for one zoom step.
const PINCH_STEP := 1.3
## Tools whose drag covers every cell on the line, like a mouse drag.
const LINE_TOOLS := ["wall", "mine", "sell", "repair"]
const OFF := Vector2(-9999, -9999)

var game: Node
## Touch controls on: a phone or tablet, a touch-screen tap, or --touch.
var active := false
## Stay in touch mode even when a mouse moves (phones, --touch).
var forced := false
## Where the finger is, in screen pixels; OFF when there's none.
var pointer := OFF

var _fingers := {}            # index -> screen position
var _gesture := ""            # "", "one", "two", "done" (wait for all fingers up)
var _start := Vector2.ZERO
var _start_cell := Vector2i.ZERO
var _moved := false
var _held := 0.0
var _linger := 0.0
var _mid := Vector2.ZERO
var _pinch_base := 0.0


func _init(p_game: Node) -> void:
	game = p_game


## Whether this device should start in touch mode: Android or iOS, a phone or
## tablet browser, or `--touch` after `--` on the command line (which also
## turns the mouse into a finger, to try the controls on a PC).
func detect() -> void:
	if "--touch" in OS.get_cmdline_user_args():
		Input.emulate_touch_from_mouse = true
		forced = true
	elif OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios"):
		forced = true
	elif OS.has_feature("web"):
		forced = bool(JavaScriptBridge.eval("window.matchMedia('(pointer: coarse)').matches", true))
	active = forced


## A real mouse moved: back to mouse controls, unless touch is forced.
func mouse_moved() -> void:
	if not forced and _fingers.is_empty():
		active = false
		pointer = OFF


func handle(event: InputEvent) -> void:
	var t := event as InputEventScreenTouch
	if t != null:
		active = true
		if t.pressed:
			_fingers[t.index] = t.position
			if _fingers.size() == 1 and _gesture == "":
				_gesture = "one"
				_start = t.position
				_moved = false
				_held = 0.0
				_point(t.position)
				_start_cell = game._hover
			elif _fingers.size() >= 2:
				_begin_two()
		else:
			_fingers.erase(t.index)
			if _gesture == "one":
				_finish_one(t.position)
			if _fingers.is_empty():
				_gesture = ""
				_linger = LINGER
		return
	var d := event as InputEventScreenDrag
	if d == null or not _fingers.has(d.index):
		return
	_fingers[d.index] = d.position
	if _gesture == "one":
		if d.position.distance_to(_start) > TAP_SLOP:
			_moved = true
		if game.sim.phase == "day":
			_point(d.position)
		elif _moved:
			game.camera.position -= d.relative / game.camera.zoom.x
			_hide_pointer()
	elif _gesture == "two" and _fingers.size() >= 2:
		_update_two()


func _process(delta: float) -> void:
	if _gesture == "one" and not _moved:
		_held += delta
		if _held >= HOLD_TIME:
			_gesture = "done"
			game.command_keeper(_start_cell)
			game._sfx.play("click")
	if _fingers.is_empty() and _linger > 0.0:
		_linger -= delta
		if _linger <= 0.0:
			_hide_pointer()


## The cells a build drag would cover now (empty when there's no drag).
func preview_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if _gesture != "one" or not _moved or game.sim.phase != "day" or not (game.tool in LINE_TOOLS):
		return cells
	cells.append(_start_cell)
	cells.append_array(game._line(_start_cell, game._hover))
	return cells


func _finish_one(at: Vector2) -> void:
	_point(at)
	if game.sim.phase == "day":
		if at.y >= GameHud.H - GameHud.BOTTOM:
			return   # dragged onto the tool bar: cancelled
		var to: Vector2i = game._hover
		if _moved and game.tool in LINE_TOOLS:
			game.touch_build(_start_cell, to)
		else:
			game.touch_build(to, to)
	elif game.sim.phase == "night" and not _moved:
		game.sim.use_ability(game.ability, game.mouse_world() / TopdownMap.TILE - Vector2(0.5, 0.5))


func _begin_two() -> void:
	_gesture = "two"
	var ps: Array = _fingers.values()
	_mid = (ps[0] + ps[1]) / 2.0
	_pinch_base = (ps[0] as Vector2).distance_to(ps[1])
	_hide_pointer()


func _update_two() -> void:
	var ps: Array = _fingers.values()
	var mid: Vector2 = (ps[0] + ps[1]) / 2.0
	game.camera.position -= (mid - _mid) / game.camera.zoom.x
	_mid = mid
	var dist := (ps[0] as Vector2).distance_to(ps[1])
	if _pinch_base <= 1.0:
		_pinch_base = dist
		return
	var r := dist / _pinch_base
	if r >= PINCH_STEP:
		game.zoom_at(game._zoom_index + 1, mid)
		_pinch_base = dist
	elif r <= 1.0 / PINCH_STEP:
		game.zoom_at(game._zoom_index - 1, mid)
		_pinch_base = dist


func _point(at: Vector2) -> void:
	pointer = at
	game._hover = game._cell_under_mouse()


func _hide_pointer() -> void:
	pointer = OFF
	game._hover = Vector2i(-1, -1)
