extends Node
## Records a gameplay trailer take with Godot's Movie Maker:
##   godot --path . --write-movie take.avi --fixed-fps 30 res://tools/trailer/trailer.tscn -- --shot=all
## A director drives the camera and the keeper over a fortified night-8 base
## (same layout as the itch.io demo scene), and quits when the take is done.
## It writes shots.json with each shot's frame range for tools/trailer/cut.sh.
## Doesn't change the game: it only calls into horde_game.gd and horde_sim.gd.

const GameScene := preload("res://game/rts/horde_game.tscn")
const TILE := 16.0
const FPS := 30.0

# name, seconds of footage, fast-forward (sim seconds skipped off camera
# first). Night 8 timeline (see --probe): the swarm masses at the edges by
# ~30 s, closes in from ~60 s, hits the walls from ~80 s; the overlord comes
# at ~20 s and is slow.
const SHOTS := [
	["dusk", 3.0, 0.0],
	["massing", 4.0, 25.0],
	["flares", 4.5, 26.0],
	["assault", 6.0, 22.0],
	["overlord", 5.0, 60.0],   # or until it is close to the walls
	["wide", 5.0, 0.0],
]

var game: Node2D
var sim: HordeSim
var _shot := -1
var _t := 0.0
var _frame := 0
var _log := []
var _cam_from := Vector2.ZERO
var _cam_to := Vector2.ZERO
var _zoom_from := 1.0
var _zoom_to := 1.0
var _flare_t := 0.0
var _ff_left := 0.0


func _ready() -> void:
	game = GameScene.instantiate()
	add_child(game)
	await get_tree().process_frame
	sim = game.get("sim")
	_setup_demo(8)
	game.get("hud").visible = false
	game.set("_speed", 1)
	if "--probe" in OS.get_cmdline_user_args():
		_probe()
		return
	_next_shot()


## Prints how the night unfolds (sim seconds), to place the shots.
func _probe() -> void:
	var b := Vector2(sim.beacon)
	for s: int in range(90):
		for _k: int in range(int(FPS)):
			sim._night_frame(1.0 / FPS)
		var near := 0
		var mid := 0
		var d := 0.0
		for i: int in range(sim.n):
			var r: float = sim.pos[i].distance_to(b)
			d += r
			if r < 12.0: near += 1
			elif r < 25.0: mid += 1
		var w := sim.warlord_at.distance_to(b) if sim.warlord_at.x > -100 else -1.0
		print("t=%d n=%d mean=%.0f near12=%d mid25=%d overlord=%.0f phase=%s structs=%d" % [s + 1, sim.n, d / maxf(1, sim.n), near, mid, w, sim.phase, sim.structures.size()])
	get_tree().quit()


## Same base as the demo scene in PR 16 (itch.io screenshots).
func _setup_demo(n: int) -> void:
	var hud: Object = game.get("hud")
	hud.get("coach").set("enabled", false)
	hud.call("_finish_title")
	sim.night = n
	sim.scrap = 5000.0
	var b := sim.beacon
	var plan := [["generator", Vector2i(-2, 2)], ["generator", Vector2i(2, 2)],
		["turret", Vector2i(-3, -2)], ["turret", Vector2i(3, -2)], ["turret", Vector2i(-3, 3)], ["turret", Vector2i(3, 3)],
		["mg", Vector2i(0, -4)], ["mg", Vector2i(-5, 0)], ["mg", Vector2i(5, 0)], ["mg", Vector2i(0, 5)],
		["light", Vector2i(-4, -4)], ["light", Vector2i(4, -4)], ["light", Vector2i(-4, 4)], ["light", Vector2i(4, 4)],
		["catapult", Vector2i(-1, -2)], ["catapult", Vector2i(1, 3)]]
	for r: int in range(7, 9):
		for k: int in range(64):
			var d := Vector2(r, 0).rotated(TAU * k / 64.0)
			if absf(d.x) > 2.0 and absf(d.y) > 2.0:
				plan.append(["wall", Vector2i(d.round())])
	for m: int in range(12):
		plan.append(["mine", Vector2i(Vector2(10, 0).rotated(TAU * m / 12.0).round())])
	for p: Array in plan:
		var c: Vector2i = b + Vector2i(p[1])
		if sim.can_place(String(p[0]), c):
			sim._place(String(p[0]), c, true)
	for k: String in ["range", "rate", "walls"]:
		if sim.upgrades.has(k):
			sim.upgrades[k] = 2
	sim._build_flow()
	sim._start_night()


## A flare's light without its scare, for looking at what's out in the dark.
func _light(at: Vector2, seconds: float) -> void:
	sim._flares.append({"p": at, "t": seconds})


func _beacon_px() -> Vector2:
	return (Vector2(sim.beacon) + Vector2(0.5, 0.5)) * TILE


## Mean position (tiles) of the aliens nearest to `near`, or of all if near is INF.
func _crowd(near: Vector2, radius: float) -> Vector2:
	var s := Vector2.ZERO
	var c := 0
	for i: int in range(sim.n):
		var p: Vector2 = sim.pos[i]
		if near == Vector2.INF or p.distance_to(near) < radius:
			s += p
			c += 1
	return s / c if c > 0 else Vector2(sim.beacon)


## The densest 12-tile patch of aliens within `max_r` tiles of the beacon.
func _densest(min_r: float, max_r: float) -> Vector2:
	var bins := {}
	var b := Vector2(sim.beacon)
	for i: int in range(sim.n):
		var p: Vector2 = sim.pos[i]
		var r := p.distance_to(b)
		if r < min_r or r > max_r:
			continue
		var k := Vector2i((p / 8.0).floor())
		bins[k] = int(bins.get(k, 0)) + 1
	var best := Vector2i.ZERO
	var most := -1
	for k: Vector2i in bins:
		if bins[k] > most:
			most = bins[k]
			best = k
	if most < 0:
		return b
	return _crowd((Vector2(best) + Vector2(0.5, 0.5)) * 8.0, 8.0)


func _next_shot() -> void:
	if _shot >= 0:
		_log[-1]["end"] = _frame
	_shot += 1
	if _shot >= SHOTS.size():
		var f := FileAccess.open("res://tools/trailer/shots.json", FileAccess.WRITE)
		if f == null:
			f = FileAccess.open("user://shots.json", FileAccess.WRITE)
		f.store_string(JSON.stringify(_log, "  "))
		f.close()
		get_tree().quit()
		return
	_t = 0.0
	_ff_left = float(SHOTS[_shot][2])
	_log.append({"name": SHOTS[_shot][0], "start": -1, "end": -1})


func _fast_forward() -> void:
	# Runs the night off camera: many sim frames in one rendered frame.
	var steps := mini(int(_ff_left * FPS), 60)
	for _k: int in range(steps):
		sim._night_frame(1.0 / FPS)
		if sim.phase == "night":
			game.call("_update_corpses", 1.0 / FPS)
	_ff_left -= steps / FPS
	if SHOTS[_shot][0] == "overlord" and sim.warlord_at.x > -100 \
			and sim.warlord_at.distance_to(Vector2(sim.beacon)) < 17.0:
		_ff_left = 0.0
	if _ff_left <= 0.001:
		_ff_left = 0.0
		_frame_shot_start()


func _frame_shot_start() -> void:
	var name: String = SHOTS[_shot][0]
	var cam: Camera2D = game.get("camera")
	var bp := _beacon_px()
	match name:
		"dusk":
			_cam_from = bp + Vector2(-40, 20); _cam_to = bp + Vector2(30, -10)
			_zoom_from = 0.75; _zoom_to = 1.0
		"massing":
			var c := _densest(14.0, 200.0) * TILE + Vector2(8, 8)
			_cam_from = c + (bp - c).normalized() * 60.0; _cam_to = c - (bp - c).normalized() * 20.0
			_zoom_from = 1.5; _zoom_to = 1.0
			_light((c - Vector2(8, 8)) / TILE, 6.0)
		"flares":
			var c := _densest(10.0, 30.0) * TILE + Vector2(8, 8)
			_cam_from = bp.lerp(c, 0.35); _cam_to = bp.lerp(c, 0.55)
			_zoom_from = 1.5; _zoom_to = 1.5
			_flare_t = 0.3
		"assault":
			var c := _densest(5.0, 14.0) * TILE + Vector2(8, 8)
			_cam_from = c.lerp(bp, 0.25) + Vector2(-20, 0); _cam_to = c.lerp(bp, 0.25) + Vector2(20, 0)
			_zoom_from = 2.0; _zoom_to = 2.0
		"overlord":
			_zoom_from = 2.0; _zoom_to = 3.0
			_flare_t = 0.0
		"wide":
			_cam_from = bp; _cam_to = bp
			_zoom_from = 1.0; _zoom_to = 0.5
	cam.position = _cam_from
	_log[-1]["start"] = _frame + 1


func _process(delta: float) -> void:
	_frame += 1
	if _shot < 0 or _shot >= SHOTS.size():
		return
	if _ff_left > 0.0:
		_fast_forward()
		return
	if _log[-1]["start"] < 0:
		_frame_shot_start()
	_t += delta
	var dur: float = SHOTS[_shot][1]
	var u := clampf(_t / dur, 0.0, 1.0)
	var e := u * u * (3.0 - 2.0 * u)
	var cam: Camera2D = game.get("camera")
	var name: String = SHOTS[_shot][0]
	if name == "overlord":
		_flare_t -= delta
		if _flare_t <= 0.0 and sim.warlord_at.x > -100:
			_flare_t = 2.0
			_light(sim.warlord_at, 5.0)
		if sim.warlord_at.x > -100:
			var target := (sim.warlord_at + Vector2(0.5, 0.5)) * TILE
			cam.position = cam.position.lerp(target, 1.0 - exp(-delta * 4.0)) if _t > delta * 1.5 else target
	else:
		cam.position = _cam_from.lerp(_cam_to, e)
	cam.zoom = Vector2.ONE * lerpf(_zoom_from, _zoom_to, e)
	if name in ["flares", "assault"]:
		_flare_t -= delta
		if _flare_t <= 0.0:
			_flare_t = 1.1 if name == "flares" else 2.5
			sim.cooldowns["flare"] = 0.0
			var at := _densest(4.0, 14.0)
			sim.use_ability("flare", at)
	if _t >= dur:
		_next_shot()
