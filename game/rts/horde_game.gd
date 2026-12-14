extends Node2D
## The horde RTS (docs/design.md): draws the simulation in core/horde_sim.gd,
## takes the player's input and runs the UI. The game rules live in the sim.

const Sim := preload("res://core/horde_sim.gd")

const TILE := TopdownMap.TILE
const ColonyMapScript := preload("res://game/rts/colony_map.gd")
const PawnAtlasScript := preload("res://game/rts/pawn_atlas.gd")
const DarknessScript := preload("res://game/rts/darkness.gd")
const SfxScript := preload("res://game/rts/sfx.gd")
const MusicScript := preload("res://game/rts/music.gd")
const INK := Color("#1d1a17")
const ZOOM_LEVELS: Array[float] = [0.5, 0.75, 1.0, 1.5, 2.0, 3.0]
# Ragdolls: the killing shot throws the body back and up; it spins, bounces,
# slides to a stop lying down, stays a while and fades.
const CORPSE_MAX := 2500
const CORPSE_STAY := 12.0
const GRAVITY := 30.0           # tiles / s^2, on the fake height axis

var map: TopdownMap
var camera: Camera2D
# Corpses, a ring buffer of CORPSE_MAX.
var c_pos := PackedVector2Array()
var c_vel := PackedVector2Array()
var c_z := PackedFloat32Array()
var c_vz := PackedFloat32Array()
var c_rot := PackedFloat32Array()
var c_spin := PackedFloat32Array()
var c_t := PackedFloat32Array()      # seconds since death; < 0 = slot empty
var c_kind := PackedByteArray()
var c_flip := PackedByteArray()
var _c_next := 0
var _cmm := MultiMesh.new()
var _cmmi := MultiMeshInstance2D.new()
var tool := "wall"            # wall, turret, sell
var ability := "flare"
var _mm := MultiMesh.new()
var _mmi := MultiMeshInstance2D.new()
var _fx: Node2D
var _wx: Node2D   # weather, drawn over the darkness
var _buildings: ImageTexture = BuildingAtlas.build()
var _music: Node
var _music_t := 0.0
var _dark: Node2D
var _hud: Label
var _msg: Label
var _buttons := {}
var _paused := false
var _speed := 1
var _zoom_index := 2
var _dragging := false
var _rng := RandomNumberGenerator.new()
var _hover := Vector2i(-1, -1)
var _painting := false
var _paint_last := Vector2i.ZERO
var _note := ""
var _note_t := 0.0
var _help: PanelContainer
var _day_panel: PanelContainer      # tonight's preview and the upgrades, by day
var _preview: Label
var _upgrade_buttons := {}
var _sfx: Node
var _shake := 0.0
var _overlay: PanelContainer        # title, and the end-of-game card
var _overlay_text: RichTextLabel
var sim: HordeSim
var _last_phase := ""


func _ready() -> void:
	RenderingServer.set_default_clear_color(Palette.BACKGROUND)
	_setup_multimesh()
	_fx = Node2D.new()
	_fx.draw.connect(_draw_fx)
	_dark = DarknessScript.new()
	_dark.size = Vector2(Sim.MAP_W, Sim.MAP_H) * TILE
	add_child(_dark)
	_wx = Node2D.new()
	_wx.draw.connect(_draw_weather)
	add_child(_wx)
	camera = Camera2D.new()
	add_child(camera)
	camera.make_current()
	_sfx = SfxScript.new()
	add_child(_sfx)
	_music = MusicScript.new()
	add_child(_music)
	_build_ui()
	_new_game()
	_show_overlay("[font_size=22][b]GRAYWELL[/b][/font_size]\n\nA rescue ship is coming for the last keeper of Relay Beacon 7.\nIts signal has woken something in the hills.\nHold the beacon for 8 nights against the swarm.\n\n[color=#ffd23a]Click to begin[/color]   (H: how to play)")


func _new_game() -> void:
	if map != null:
		map.queue_free()
		remove_child(_fx)
	_rng.seed = Time.get_ticks_usec()
	map = ColonyMapScript.new()
	add_child(map)
	move_child(map, 0)
	map.generate(Sim.MAP_W, Sim.MAP_H, 11)
	sim = Sim.new()
	sim.setup(map.grid, map.beacon, _rng.randi(), map.water_cells, map.bridge_cells)
	map.structures = sim.structures
	if c_t.size() == CORPSE_MAX:
		c_t.fill(-1.0)
	add_child(_fx)
	_mm.instance_count = Sim.CAPACITY
	# The raiders' bounds change every frame, and Godot keeps the bounds it saw
	# first (all at the origin), culling the horde whenever that corner is off
	# screen. Give it the whole map instead.
	_mm.custom_aabb = AABB(Vector3(-TILE, -TILE, -1), Vector3((Sim.MAP_W + 2) * TILE, (Sim.MAP_H + 2) * TILE, 2))
	_mm.visible_instance_count = 0
	camera.position = (Vector2(map.beacon) + Vector2(0.5, 0.5)) * TILE
	_set_zoom(1)
	_say("Day 1. Build walls and turrets, then start the night (Enter).")
	if _help != null:
		_help.visible = true
	_last_phase = sim.phase
	_refresh_ui()


func _setup_multimesh() -> void:
	_mm.transform_format = MultiMesh.TRANSFORM_2D
	_mm.use_colors = true
	_mm.use_custom_data = true
	var quad := QuadMesh.new()
	quad.size = Vector2(PawnAtlasScript.CELL_W, -PawnAtlasScript.CELL_H)  # negative: QuadMesh is Y-up
	_mm.mesh = quad
	_mmi.multimesh = _mm
	_mmi.texture = PawnAtlasScript.build()
	var mat := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
// Atlas of 6 x 4 cells: column = frame, row = alien type. Custom data:
// x = column, y = row, z = 1 to flip horizontally.
void vertex() {
	vec2 uv = UV;
	if (INSTANCE_CUSTOM.z > 0.5) { uv.x = 1.0 - uv.x; }
	UV = (uv + INSTANCE_CUSTOM.xy) / vec2(6.0, 5.0);
}
"""
	mat.shader = shader
	_mmi.material = mat
	_mmi.z_index = 1
	add_child(_mmi)
	# Corpses share the atlas and shader, drawn under the living.
	_cmm.transform_format = MultiMesh.TRANSFORM_2D
	_cmm.use_colors = true
	_cmm.use_custom_data = true
	_cmm.mesh = quad
	_cmm.instance_count = CORPSE_MAX
	_cmm.visible_instance_count = 0
	_cmm.custom_aabb = AABB(Vector3(-TILE, -TILE, -1), Vector3((Sim.MAP_W + 2) * TILE, (Sim.MAP_H + 2) * TILE, 2))
	_cmmi.multimesh = _cmm
	_cmmi.texture = _mmi.texture
	_cmmi.material = mat
	_cmmi.z_index = 1
	add_child(_cmmi)
	move_child(_cmmi, _mmi.get_index())
	for arr_name: String in ["c_pos", "c_vel", "c_z", "c_vz", "c_rot", "c_spin", "c_t", "c_kind", "c_flip"]:
		var arr: Variant = get(arr_name)
		arr.resize(CORPSE_MAX)
		set(arr_name, arr)
	c_t.fill(-1.0)


func _add_corpse(at: Vector2, push_dir: Vector2, t: int, blast: float = 1.0) -> void:
	var k := _c_next
	_c_next = (_c_next + 1) % CORPSE_MAX
	var power := _rng.randf_range(2.0, 5.0) * blast / (2.0 if t == 1 else 1.0)   # brutes fly less
	c_pos[k] = at
	c_vel[k] = (push_dir + Vector2(_rng.randf_range(-0.4, 0.4), _rng.randf_range(-0.4, 0.4))) * power
	c_z[k] = 0.0
	c_vz[k] = _rng.randf_range(3.0, 7.0) * sqrt(blast)
	c_rot[k] = 0.0
	c_spin[k] = _rng.randf_range(8.0, 16.0) * (1.0 if _rng.randf() < 0.5 else -1.0)
	c_t[k] = 0.0
	c_kind[k] = t
	c_flip[k] = 1 if push_dir.x < 0.0 else 0


## Corpse physics: fly, bounce with losses, slide, settle lying on one side.
func _update_corpses(delta: float) -> void:
	for k: int in range(CORPSE_MAX):
		var t := c_t[k]
		if t < 0.0:
			continue
		t += delta
		c_t[k] = t
		if t > CORPSE_STAY:
			c_t[k] = -1.0
			continue
		var moving := c_z[k] > 0.0 or c_vz[k] > 0.0 or c_vel[k].length_squared() > 0.01
		if not moving:
			continue
		var np := c_pos[k] + c_vel[k] * delta
		if sim._open(np):
			c_pos[k] = np
		else:
			c_vel[k] = -c_vel[k] * 0.3
		c_vz[k] -= GRAVITY * delta
		c_z[k] += c_vz[k] * delta
		c_rot[k] += c_spin[k] * delta
		if c_z[k] <= 0.0:
			c_z[k] = 0.0
			if c_vz[k] < -2.0:
				# Bounce: lose most of the energy, and leave blood where it hits.
				c_vz[k] = -c_vz[k] * 0.35
				c_vel[k] *= 0.6
				c_spin[k] *= 0.5
				if sim._splats.size() < 600:
					sim._splats.append({"p": c_pos[k], "t": CORPSE_STAY})
			else:
				c_vz[k] = 0.0
				c_vel[k] *= 0.8   # sliding friction
				# Come to rest lying down (on its side or face).
				var target := snappedf(c_rot[k] - PI / 2.0, PI) + PI / 2.0
				c_rot[k] = lerpf(c_rot[k], target, 0.3)
				c_spin[k] = 0.0


func _upload_corpses() -> void:
	var buf := _cmm.buffer
	if buf.size() != CORPSE_MAX * 16:
		buf.resize(CORPSE_MAX * 16)
	var count := 0
	var k := 0
	for c: int in range(CORPSE_MAX):
		var t := c_t[c]
		if t < 0.0:
			continue
		var r := c_rot[c]
		var cs := cos(r)
		var sn := sin(r)
		var p := c_pos[c]
		var fade := clampf((CORPSE_STAY - t) / 2.0, 0.0, 1.0)
		var dim := 1.0 if t < 0.5 else 0.75   # bodies on the ground go a bit grey
		buf[k] = cs; buf[k + 1] = -sn; buf[k + 2] = 0.0; buf[k + 3] = p.x * TILE + 8.0
		buf[k + 4] = sn; buf[k + 5] = cs; buf[k + 6] = 0.0; buf[k + 7] = p.y * TILE + 6.0 - c_z[c] * TILE
		buf[k + 8] = dim; buf[k + 9] = dim; buf[k + 10] = dim; buf[k + 11] = fade
		buf[k + 12] = 4.0 if t < 1.0 else 5.0   # flailing in the air
		buf[k + 13] = float(c_kind[c])
		buf[k + 14] = float(c_flip[c])
		buf[k + 15] = 0.0
		k += 16
		count += 1
	_cmm.buffer = buf
	_cmm.visible_instance_count = count


# --- Frame ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	_pan_with_keys(delta)
	map.time += delta
	if _note_t > 0.0:
		_note_t -= delta
	if sim.phase == "night" and not _paused and not _help.visible and not _overlay.visible:
		for _r: int in range(_speed):
			sim._night_frame(delta)
			_update_corpses(delta)
	sim._move_keeper(delta)
	_drain_sim()
	if _shake > 0.0:
		camera.offset = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake
		_shake = maxf(0.0, _shake - delta * 10.0)
	else:
		camera.offset = Vector2.ZERO
	_update_darkness(delta)
	_update_music(delta)
	_upload()
	_upload_corpses()
	_fx.queue_redraw()
	_wx.queue_redraw()
	_refresh_hud()


## Tells the music how things stand: night or day, how close the swarm is to
## the beacon (drums), how many are near the camera (chitter), the weather.
func _update_music(delta: float) -> void:
	_music.phase = sim.phase
	_music.weather = sim.weather
	_music_t -= delta
	if _music_t > 0.0:
		return
	_music_t = 0.25
	var near_beacon := 0
	var near_cam := 0
	var bp := Vector2(sim.beacon)
	var cp := camera.position / TILE
	for i: int in range(0, sim.n, 2):   # every other one is plenty
		var p := sim.pos[i]
		if p.distance_squared_to(bp) < 18.0 * 18.0:
			near_beacon += 2
		if p.distance_squared_to(cp) < 20.0 * 20.0:
			near_cam += 2
	_music.danger = clampf(near_beacon / 150.0, 0.0, 1.0)
	_music.swarm = clampf(near_cam / 250.0, 0.0, 1.0)


## Takes what the sim produced this frame: bodies to ragdoll, lines to show,
## a map to redraw, a phase change for the buttons.
func _drain_sim() -> void:
	for d: Array in sim.deaths:
		_add_corpse(d[0], d[1], d[2], d[3])
	sim.deaths.clear()
	for m: String in sim.messages:
		_say(m)
	sim.messages.clear()
	if sim.structures_changed:
		sim.structures_changed = false
		map.blown = sim.blown
		map.frozen = sim.frozen
		map.queue_redraw()
	var cam_tile := camera.position / TILE
	for e: Array in sim.events:
		var d := cam_tile.distance_to(e[1])
		_sfx.play(e[0], d)
		if e[0] == "boom" and d < 25.0:
			_shake = maxf(_shake, 3.5 * (1.0 - d / 25.0))
	sim.events.clear()
	if sim.phase != _last_phase:
		var was := _last_phase
		_last_phase = sim.phase
		if sim.phase == "night":
			_sfx.play("horn")
		elif was == "night" and sim.phase == "day":
			_sfx.play("dawn")
		if sim.phase == "won" or sim.phase == "lost":
			_show_overlay(("[font_size=20][b]THE SHIP HAS LANDED[/b][/font_size]\n\nYou held the beacon for all %d nights." % Sim.NIGHTS) if sim.phase == "won"
				else ("[font_size=20][b]THE BEACON WENT DARK[/b][/font_size]\n\nThe horde broke through on night %d." % sim.night))
			_overlay_text.text += "\n\nAliens killed: %d\nAliens who fled: %d\n\n[color=#ffd23a]Click for a new game[/color]" % [sim.kills, sim.routs]
		_refresh_ui()


## Fades the dark in at night and out at dawn, and lists this frame's lights:
## fixed ones first, then flashes, so the shader's cap drops flashes first.
func _update_darkness(delta: float) -> void:
	var target := 1.0 if sim.phase == "night" else 0.0
	_dark.amount = move_toward(_dark.amount, target, delta / 2.5)
	_dark.begin_frame()
	if _dark.amount > 0.0:
		var half := Vector2(8, 8)
		_dark.add_light(Vector2(map.beacon) * TILE + half, 3.5 * TILE, 0.9)
		_dark.add_light(Vector2(sim.keeper["pos"]) * TILE + half, 4.0 * TILE, 1.0)
		for c: Vector2i in sim.lights:
			if not sim.is_powered(c):
				continue
			_dark.add_light(Vector2(c) * TILE + half, sim.light_radius() * 1.25 * TILE, 1.0)
		for t: Dictionary in sim.turrets:
			_dark.add_light(Vector2(t["pos"]) * TILE + half, 1.4 * TILE, 0.6)
		for cat: Dictionary in sim.catapults:
			_dark.add_light(Vector2(cat["pos"]) * TILE + half, 1.4 * TILE, 0.6)
		for f: Dictionary in sim._flares:
			_dark.add_light(Vector2(f["p"]) * TILE + half, float(Sim.ABILITIES["flare"]["radius"]) * 1.3 * TILE, clampf(float(f["t"]), 0.0, 1.0))
		for bl: Dictionary in sim._blasts:
			_dark.add_light(Vector2(bl["p"]) * TILE + half, 3.5 * TILE, 1.0 - float(bl["t"]) / 0.6)
		for f: Dictionary in sim._tracers:
			_dark.add_light(Vector2(f["a"]) * TILE + half, 2.0 * TILE, 0.8)
	_dark.end_frame()


func _upload() -> void:
	_mm.visible_instance_count = sim.n
	if sim.n == 0:
		return
	var buf := _mm.buffer
	if buf.size() != Sim.CAPACITY * 16:
		buf.resize(Sim.CAPACITY * 16)
	var frame := int(map.time * 6.0)
	var k := 0
	for i: int in range(sim.n):
		var a := sim.prev[i]
		var p := a.lerp(sim.pos[i], clampf(float(sim._frame - sim.stepped_at[i] + 1) / Sim.SLICES, 0.0, 1.0))
		var alpha := clampf((sim._night_time - sim.born[i]) / Sim.FADE, 0.0, 1.0)
		if sim.fleeing[i]:
			alpha = minf(alpha, clampf((Sim.SCATTER_SECONDS - sim.flee_t[i]) / Sim.FADE, 0.0, 1.0))
		var scared := sim.fleeing[i] == 1
		var sc := 1.9 if sim.boss[i] else 1.0
		buf[k] = sc; buf[k + 1] = 0.0; buf[k + 2] = 0.0; buf[k + 3] = p.x * TILE + 8.0
		buf[k + 4] = 0.0; buf[k + 5] = sc; buf[k + 6] = 0.0; buf[k + 7] = p.y * TILE + 4.0 - (sc - 1.0) * 6.0
		var tint := 1.25 if scared else 1.0
		var blue := 0.8 if scared else 1.0
		if sim.scout[i] != 0:
			tint = 1.3   # scouts: pale yellow, easy to pick out
			blue = 0.55
		var green := tint
		if sim.fury[i] > 0.0 and sim.scout[i] == 0:
			tint = 1.3   # furious: a red flush
			green = 0.75
			blue = 0.7
		if sim.flash[i] > 0.0:
			sim.flash[i] -= get_process_delta_time()
			tint = 3.0   # a white hit flash
			green = 3.0
			blue = 3.0
		buf[k + 8] = tint; buf[k + 9] = green; buf[k + 10] = blue; buf[k + 11] = alpha
		buf[k + 12] = float((frame + i) % 2 + 4) if scared else float((frame + i) % 4)
		buf[k + 13] = float(sim.kind[i])
		buf[k + 14] = 1.0 if sim.pos[i].x < a.x else 0.0
		buf[k + 15] = 0.0
		k += 16
	_mm.buffer = buf


## Point at an alien at night to see how it's deciding: its stance against its
## comfort band, the four actions it weighs, what each would leave its stance
## at, how useful each is, and which it took.
func _draw_inspector() -> void:
	if sim.phase != "night" or sim.n == 0:
		return
	var m := get_global_mouse_position() / TILE - Vector2(0.5, 0.25)
	var best := -1
	var best_d := 1.5 * 1.5
	for i: int in range(sim.n):
		var dd := sim.pos[i].distance_squared_to(m)
		if dd < best_d:
			best_d = dd
			best = i
	if best < 0:
		return
	var at := sim.pos[best] * TILE + Vector2(8, 8)
	_fx.draw_arc(at, 7.0, 0.0, TAU, 20, Color(1, 1, 1, 0.8), 1.0)
	var z := camera.zoom.x
	var o := at + Vector2(10, -10)
	_fx.draw_set_transform(o, 0.0, Vector2.ONE / z * 2.0)
	var font := ThemeDB.fallback_font
	var w := 150.0
	_fx.draw_rect(Rect2(0, 0, w, 86), Color(0.05, 0.06, 0.08, 0.85))
	var kind_name: String = Sim.TYPE_NAMES[sim.kind[best]].trim_suffix("s")
	var state := "fleeing" if sim.fleeing[best] else ("furious" if sim.fury[best] > 0.0 else ("scout" if sim.scout[best] != 0 else ""))
	_fx.draw_string(font, Vector2(4, 10), "%s  %s" % [kind_name, state], HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("#e8e8e8"))
	# Stance bar with the comfort band.
	var tgt := sim.comfort_target(best)
	var bx := 4.0
	var bw := w - 8.0
	_fx.draw_rect(Rect2(bx, 14, bw, 6), Color(0.2, 0.2, 0.22))
	var lo := clampf(tgt - Sim.STANCE_BAND, 0.0, 1.0)
	var hi := clampf(tgt + Sim.STANCE_BAND, 0.0, 1.0)
	_fx.draw_rect(Rect2(bx + lo * bw, 14, (hi - lo) * bw, 6), Color(0.3, 0.7, 0.4, 0.6))
	_fx.draw_rect(Rect2(bx + sim.courage[best] * bw - 1, 12, 2, 10), Color("#ffd23a"))
	_fx.draw_string(font, Vector2(4, 31), "stance %.2f   comfort %.2f" % [sim.courage[best], tgt], HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color("#b8b8b8"))
	var y := 42.0
	for opt: Dictionary in sim.evaluate(best):
		var a: int = opt["act"]
		var chosen: bool = a == sim.act[best] and not sim.fleeing[best]
		var col := Color("#ffd23a") if chosen else (Color("#8fd09a") if opt["in_band"] else Color("#808080"))
		var line := "%s %-13s -> %.2f  use %+.1f" % [">" if chosen else " ", Sim.ACT_NAMES[a], opt["stance"], opt["utility"]]
		_fx.draw_string(font, Vector2(4, y), line, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, col)
		y += 11.0
	_fx.draw_set_transform(Vector2.ZERO)


## Rain streaks, snowflakes or fog banks over the part of the map in view.
func _draw_weather() -> void:
	if sim.phase != "night" or sim.weather == "clear":
		return
	var half := get_viewport_rect().size / camera.zoom / 2.0
	var view := Rect2(camera.position - half, half * 2.0)
	var t := map.time
	match sim.weather:
		"rain":
			for k: int in range(220):
				var h := hash(k)
				var x := fposmod(float(h % 1000) / 1000.0 * view.size.x + t * 60.0, view.size.x)
				var y := fposmod(float((h / 1000) % 1000) / 1000.0 * view.size.y + t * 420.0 * (0.8 + (h % 7) * 0.05), view.size.y)
				var p := view.position + Vector2(x, y)
				_wx.draw_line(p, p + Vector2(-2.0, 7.0), Color(0.75, 0.82, 0.95, 0.35), 1.0)
		"snow":
			for k: int in range(180):
				var h := hash(k * 31)
				var x := fposmod(float(h % 1000) / 1000.0 * view.size.x + sin(t * 0.8 + k) * 8.0 + t * 10.0, view.size.x)
				var y := fposmod(float((h / 1000) % 1000) / 1000.0 * view.size.y + t * (22.0 + h % 13), view.size.y)
				_wx.draw_circle(view.position + Vector2(x, y), 0.8 + (h % 3) * 0.4, Color(1, 1, 1, 0.75))
		"fog":
			_wx.draw_rect(view, Color(0.75, 0.78, 0.8, 0.22))
			for k: int in range(14):
				var h := hash(k * 97)
				var x := fposmod(float(h % 1000) / 1000.0 * (view.size.x + 200.0) + t * (6.0 + h % 5), view.size.x + 200.0) - 100.0
				var y := float((h / 1000) % 1000) / 1000.0 * view.size.y
				var r := 50.0 + (h % 60)
				for ring: int in range(4):
					_wx.draw_circle(view.position + Vector2(x, y), r * (1.0 - ring * 0.22), Color(0.8, 0.83, 0.85, 0.05))


func _building(k: int, c: Vector2i) -> void:
	_fx.draw_texture_rect_region(_buildings, Rect2(Vector2(c) * TILE + Vector2(-2, -4), Vector2(20, 20)), BuildingAtlas.region(k))


func _draw_fx() -> void:
	_fx.draw_texture_rect_region(_buildings, Rect2(Vector2(map.beacon) * TILE + Vector2(-8, -16), Vector2(32, 32)), BuildingAtlas.region(BuildingAtlas.BEACON))
	var bp := Vector2(map.beacon) * TILE + Vector2(8, -12)
	var blink := 0.5 + 0.5 * sin(map.time * 3.0)
	_fx.draw_circle(bp, 3.0, Color("#ffd23a", 0.6 + 0.4 * blink))
	_fx.draw_circle(bp, 14.0, Color("#ffd23a", 0.10 * blink))
	if sim.planner != null:
		# Where the horde has learned it's dangerous: careful raiders avoid it.
		# By day this is what survivors told it about your defences.
		var danger: PackedFloat32Array = sim.planner.danger
		var known: PackedFloat32Array = sim.planner.known
		for i: int in range(danger.size()):
			var dv := known[i] + (danger[i] if sim.phase == "night" else 0.0)
			if dv > 0.4:
				var dc := sim.grid.cell_at_index(i)
				_fx.draw_rect(Rect2(Vector2(dc) * TILE, Vector2(TILE, TILE)), Color(0.85, 0.15, 0.1, minf(0.22, dv * 0.04)))
	for f: Dictionary in sim._splats:
		var p: Vector2 = f["p"] * TILE + Vector2(8, 10)
		var al := clampf(float(f["t"]) / 2.0, 0.0, 0.75)
		_fx.draw_circle(p, 2.5, Color(0.32, 0.46, 0.1, al))
		_fx.draw_circle(p + Vector2(2, 1), 1.5, Color(0.32, 0.46, 0.1, al))
	for s: Dictionary in sim.turrets:
		var p: Vector2 = s["pos"] * TILE + Vector2(8, 8)
		if sim.phase == "day":
			_fx.draw_arc(p, float(s["range"]) * TILE, 0.0, TAU, 64, Color(0.2, 0.25, 0.3, 0.25), 1.0)
		var aim: float = s.get("aim", -PI / 2.0)
		if s.get("mg", false):
			# Concrete bunker with twin barrels poking out of the roof.
			_building(BuildingAtlas.MG, s["cell"])
			var side := Vector2.from_angle(aim + PI / 2.0) * 1.5
			for o: Vector2 in [side, -side]:
				var tip := p + o + Vector2.from_angle(aim) * 10.0
				_fx.draw_line(p + o, tip, INK, 2.5)
				_fx.draw_line(p + o, tip - Vector2.from_angle(aim), Color("#4a4e54"), 1.0)
			_fx.draw_circle(p, 3.5, INK)
			_fx.draw_circle(p, 2.5, Color("#5b6067"))
		else:
			_building(BuildingAtlas.GUN, s["cell"])
			var tip := p + Vector2.from_angle(aim) * 9.0
			_fx.draw_line(p, tip, INK, 4.0)
			_fx.draw_line(p, tip - Vector2.from_angle(aim), Color("#4a4e54"), 2.0)
			_fx.draw_circle(p, 4.0, INK)
			_fx.draw_circle(p, 3.0, Color("#5b6067"))
			_fx.draw_circle(p + Vector2(-1, -1), 1.0, Color("#8f969e"))
	for c: Vector2i in sim.lights:
		var p := Vector2(c) * TILE + Vector2(8, 8)
		var lr := sim.light_radius() * TILE
		if sim.phase == "night" and sim.is_powered(c):
			var flick := 0.9 + 0.1 * sin(map.time * 13.0 + c.x)
			_fx.draw_circle(p, lr, Color(1.0, 0.92, 0.6, 0.10 * flick))
			_fx.draw_circle(p, lr * 0.6, Color(1.0, 0.92, 0.6, 0.08 * flick))
		else:
			_fx.draw_arc(p, lr, 0.0, TAU, 48, Color(0.6, 0.5, 0.1, 0.3), 1.0)
		_building(BuildingAtlas.LIGHT, c)
		if not (sim.phase == "night" and sim.is_powered(c)):
			_fx.draw_rect(Rect2(p + Vector2(-4, -11), Vector2(9, 3)), Color("#4a4a44"))   # lamp off
	# Generators, unpowered marks, gunners.
	for c: Vector2i in sim.structures:
		var kind: String = sim.structures[c]["kind"]
		var gp := Vector2(c) * TILE + Vector2(8, 8)
		if kind == "generator":
			_building(BuildingAtlas.GENERATOR, c)
			# A puff of exhaust now and then.
			var ph := fmod(map.time * 0.7 + c.x * 0.37, 1.0)
			_fx.draw_circle(gp + Vector2(5, -13 - ph * 8.0), 1.5 + ph * 2.0, Color(0.4, 0.4, 0.4, 0.4 * (1.0 - ph)))
		if Sim.POWER_USE.has(kind) and not sim.is_powered(c):
			_fx.draw_string(ThemeDB.fallback_font, gp + Vector2(-3, -9), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#ff5a3a"))
		if sim.manned.has(c):
			_fx.draw_circle(gp + Vector2(6, 6), 3.0, INK)
			_fx.draw_circle(gp + Vector2(6, 6), 2.0, Color("#5aa0e0"))
	_draw_inspector()
	# The defence the swarm remembers and is coming for: a red reticle.
	if sim.structures.has(sim.marked):
		var mk := Vector2(sim.marked) * TILE + Vector2(8, 8)
		var spin := map.time * 1.5
		for q: int in range(4):
			var ang := spin + q * PI / 2.0
			_fx.draw_line(mk + Vector2.from_angle(ang) * 9.0, mk + Vector2.from_angle(ang) * 13.0, Color(1, 0.25, 0.3, 0.85), 1.5)
		_fx.draw_arc(mk, 11.0, 0.0, TAU, 32, Color(1, 0.25, 0.3, 0.6), 1.0)
	# Warbands massing before a charge: a pulsing ring and a count.
	if sim.phase == "night":
		for band: Dictionary in sim.bands:
			var g := int(band["gathered"])
			if g >= 5 and Vector2i(band["cell"]).x >= 0:
				var mp := Vector2(band["cell"]) * TILE + Vector2(8, 8)
				var pulse := 0.5 + 0.5 * sin(map.time * 5.0)
				_fx.draw_arc(mp, (2.5 + pulse * 0.5) * TILE, 0.0, TAU, 40, Color(0.9, 0.3, 0.6, 0.35 + 0.3 * pulse), 1.5)
				_fx.draw_string(ThemeDB.fallback_font, mp + Vector2(-20, -3.2 * TILE), "massing: %d" % g, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#ff9ad0"))
	# Caches and stranded survivors, by day and night.
	for cache: Dictionary in sim.caches:
		var cp := Vector2(cache["cell"]) * TILE + Vector2(8, 8)
		_fx.draw_rect(Rect2(cp - Vector2(5, 4), Vector2(10, 8)), INK)
		_fx.draw_rect(Rect2(cp - Vector2(4, 3), Vector2(8, 6)), Color("#b08850"))
		_fx.draw_line(cp - Vector2(4, 0), cp + Vector2(4, 0), Color("#7a5a30"))
		if sim.phase == "day":
			_fx.draw_string(ThemeDB.fallback_font, cp + Vector2(7, -3), "%d" % int(cache["scrap"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("#ffe0a0"))
	for c: Vector2i in sim.stranded:
		var sp := Vector2(c) * TILE + Vector2(8, 8)
		var wave := sin(map.time * 6.0) * 2.0
		_fx.draw_circle(sp, 9.0 + wave, Color(0.35, 0.65, 0.95, 0.25))
		_fx.draw_circle(sp + Vector2(0, 2), 4.0, INK)
		_fx.draw_circle(sp + Vector2(0, 2), 3.0, Color("#5aa0e0"))
		_fx.draw_circle(sp - Vector2(0, 3), 2.5, INK)
		_fx.draw_circle(sp - Vector2(0, 3), 1.8, Color("#e2b08a"))
		_fx.draw_line(sp + Vector2(3, 0), sp + Vector2(5, -6 + wave), INK, 1.5)
	for c: Vector2i in sim.mines:
		var p := Vector2(c) * TILE + Vector2(8, 8)
		_fx.draw_circle(p, 3.0, INK)
		_fx.draw_circle(p, 2.0, Color("#5b5348"))
		if fmod(map.time, 1.0) < 0.5:
			_fx.draw_rect(Rect2(p - Vector2(0.5, 0.5), Vector2(1, 1)), Color("#ff4a2f"))
	for cat: Dictionary in sim.catapults:
		var p: Vector2 = cat["pos"] * TILE + Vector2(8, 8)
		if sim.phase == "day":
			_fx.draw_arc(p, float(Sim.BUILD["catapult"]["range"]) * TILE, 0.0, TAU, 96, Color(0.35, 0.2, 0.1, 0.25), 1.0)
		# A timber frame with a throwing arm that snaps forward when it fires.
		_building(BuildingAtlas.CATAPULT, cat["cell"])
		var aim: float = cat.get("aim", -PI / 2.0)
		var arm_len := 4.0 + 7.0 * float(cat["arm"])
		var arm_dir := Vector2.from_angle(aim + PI * (1.0 - float(cat["arm"])) * 0.6)
		_fx.draw_line(p, p + arm_dir * arm_len, INK, 4.0)
		_fx.draw_line(p, p + arm_dir * (arm_len - 1.0), Color("#b0844f"), 2.0)
		if float(cat["cooldown"]) < 0.8:
			_fx.draw_circle(p - arm_dir * 3.0, 2.5, INK)
			_fx.draw_circle(p - arm_dir * 3.0, 1.6, Color("#8f8a82"))
	for bo: Dictionary in sim._boulders:
		var f := float(bo["t"]) / float(bo["dur"])
		var gp: Vector2 = Vector2(bo["from"]).lerp(bo["to"], f) * TILE + Vector2(8, 8)
		var hgt := sin(f * PI) * 48.0
		_fx.draw_circle(gp, 3.0, Color(0, 0, 0, 0.25))
		_fx.draw_circle(gp - Vector2(0, hgt), 3.5, INK)
		_fx.draw_circle(gp - Vector2(0, hgt), 2.6, Color("#9a958c"))
	for bl: Dictionary in sim._blasts:
		var p: Vector2 = Vector2(bl["p"]) * TILE + Vector2(8, 8)
		var f := float(bl["t"]) / 0.6
		var rr := float(bl.get("r", 1.6)) * TILE * (0.4 + f)
		_fx.draw_circle(p, rr, Color(0.75, 0.7, 0.62, 0.45 * (1.0 - f)))
		_fx.draw_arc(p, rr, 0.0, TAU, 32, Color(0.95, 0.9, 0.8, 0.8 * (1.0 - f)), 2.0)
	for c: Vector2i in sim.structures:
		var st: Dictionary = sim.structures[c]
		if float(st["hp"]) < float(st["max_hp"]):
			var hb := Vector2(c) * TILE + Vector2(1, -5)
			_fx.draw_rect(Rect2(hb - Vector2(1, 1), Vector2(16, 4)), INK)
			_fx.draw_rect(Rect2(hb, Vector2(14.0 * float(st["hp"]) / float(st["max_hp"]), 2)), Color("#d9643a"))
	if sim.phase == "night":
		for i: int in range(sim.n):
			if sim.boss[i]:
				var wp := sim.pos[i] * TILE + Vector2(8, -18)
				_fx.draw_rect(Rect2(wp - Vector2(13, 1), Vector2(26, 5)), INK)
				_fx.draw_rect(Rect2(wp - Vector2(12, 0), Vector2(24.0 * sim.hp[i] / Sim.WARLORD_HP, 3)), Color("#d9643a"))
				_fx.draw_arc(sim.pos[i] * TILE + Vector2(8, 8), Sim.WARLORD_RALLY * TILE, 0.0, TAU, 64, Color(0.85, 0.2, 0.15, 0.35), 1.0)
	for f: Dictionary in sim._flares:
		var fp: Vector2 = Vector2(f["p"]) * TILE + Vector2(8, 8)
		_fx.draw_circle(fp, 3.0 + sin(map.time * 20.0), Color("#ffb347"))
		_fx.draw_circle(fp, 1.5, Color.WHITE)
	# The keeper: a pawn in blue with a ring so you can always find them.
	var kp: Vector2 = sim.keeper["pos"] * TILE + Vector2(8, 8)
	if sim.keeper_down > 0.0:
		kp = Vector2(-1000, -1000)
	elif sim.keeper_hp < Sim.KEEPER_HP:
		_fx.draw_rect(Rect2(kp + Vector2(-8, -12), Vector2(16, 3)), INK)
		_fx.draw_rect(Rect2(kp + Vector2(-7, -11), Vector2(14.0 * sim.keeper_hp / Sim.KEEPER_HP, 1)), Color("#5fd35f"))
	_fx.draw_arc(kp + Vector2(0, 4), 7.0, 0.0, TAU, 24, Color("#3f74d8", 0.8), 1.0)
	_fx.draw_circle(kp + Vector2(0, 6), 4.0, Color(0, 0, 0, 0.25))
	_fx.draw_circle(kp + Vector2(0, 2), 4.6, INK)
	_fx.draw_circle(kp + Vector2(0, 2), 3.6, Color("#3f74d8"))
	_fx.draw_circle(kp - Vector2(0, 3), 3.9, INK)
	_fx.draw_circle(kp - Vector2(0, 3), 2.9, Color("#e2b08a"))
	for f: Dictionary in sim._tracers:
		_fx.draw_line(f["a"] * TILE + Vector2(8, 6), f["b"] * TILE + Vector2(8, 6), f["color"], 1.0)
	if sim.phase == "day":
		# Where tonight's horde comes from, and how many.
		var per_point := Sim.WAVE_SIZE[sim.night - 1] / sim.spawn_points.size()
		for sp: Vector2i in sim.spawn_points:
			# The route the bulk of the horde will take from here (grunts' field).
			var cell := sp
			var pts := PackedVector2Array([Vector2(cell) * TILE + Vector2(8, 8)])
			for _k: int in range(400):
				var d: Vector2 = sim.flows[sim._field_of(0, 5)][sim.grid.index_of(cell)]
				if d == Vector2.ZERO:
					break
				cell += Vector2i(d.round())
				pts.append(Vector2(cell) * TILE + Vector2(8, 8))
			if pts.size() > 1:
				_fx.draw_polyline(pts, Color(1, 0.35, 0.25, 0.55), 2.0)
			var p := Vector2(sp) * TILE + Vector2(8, 8)
			var pulse := 0.5 + 0.5 * sin(map.time * 4.0)
			_fx.draw_circle(p, 10.0 + 4.0 * pulse, Color(1, 0.3, 0.2, 0.25))
			_fx.draw_circle(p, 5.0, Color("#bd432b"))
			var ti := sim.spawn_points.find(sp)
			var tv: int = sim._temper[ti] if ti >= 0 and ti < sim._temper.size() else 0
			var mood := "bloodthirsty" if tv <= -2 else ("wary" if tv >= 1 else "steady")
			_fx.draw_string(ThemeDB.fallback_font, p + Vector2(10, -6), "~%d %s" % [per_point, mood],
				HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#ffe0d0"))
		if sim.grid.in_bounds(_hover):
			var r := Rect2(Vector2(_hover) * TILE, Vector2(TILE, TILE))
			var ok := false
			match tool:
				"sell":
					ok = sim.structures.has(_hover) or sim.mines.has(_hover)
					var bk := sim.bridge_at(_hover)
					if bk >= 0 and not sim.bridge_is_blown(bk):
						ok = sim.scrap >= Sim.BRIDGE_BLOW_COST
						_fx.draw_string(ThemeDB.fallback_font, Vector2(_hover) * TILE + Vector2(16, -2), "blow bridge: %d" % Sim.BRIDGE_BLOW_COST,
							HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)
				"repair":
					ok = sim.repair_cost(_hover) > 0 and sim.scrap >= sim.repair_cost(_hover)
					var rk := sim.bridge_at(_hover)
					if rk >= 0 and sim.bridge_is_blown(rk):
						ok = sim.phase == "day" and sim.scrap >= Sim.BRIDGE_REBUILD_COST
						_fx.draw_string(ThemeDB.fallback_font, Vector2(_hover) * TILE + Vector2(16, -2), "rebuild bridge: %d" % Sim.BRIDGE_REBUILD_COST,
							HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)
				"crew":
					ok = sim.structures.has(_hover) and sim.structures[_hover]["kind"] in ["turret", "mg"] and (sim.manned.has(_hover) or sim.manned.size() < sim.crew)
				_:
					ok = sim.can_place(tool, _hover)
			if tool == "repair" and sim.repair_cost(_hover) > 0:
				_fx.draw_string(ThemeDB.fallback_font, Vector2(_hover) * TILE + Vector2(16, -2), "%d" % sim.repair_cost(_hover),
					HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)
			if tool == "light" and ok:
				_fx.draw_arc(Vector2(_hover) * TILE + Vector2(8, 8), sim.light_radius() * TILE, 0.0, TAU, 48, Color(1, 1, 0.7, 0.4), 1.0)
			_fx.draw_rect(r, Color(1, 1, 1, 0.8) if ok else Color(1, 0.3, 0.2, 0.8), false, 1.0)
			if (tool == "turret" or tool == "catapult" or tool == "mg") and ok:
				_fx.draw_arc(r.get_center(), float(Sim.BUILD[tool]["range"]) * TILE, 0.0, TAU, 96, Color(1, 1, 1, 0.3), 1.0)
			if tool == "catapult" and ok:
				_fx.draw_arc(r.get_center(), float(Sim.BUILD["catapult"]["min_range"]) * TILE, 0.0, TAU, 32, Color(1, 0.4, 0.3, 0.4), 1.0)


# --- UI ----------------------------------------------------------------------------

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var strip := ColorRect.new()
	strip.color = Color(0.12, 0.115, 0.11, 0.92)
	strip.size = Vector2(640, 18)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(strip)
	var bottom := ColorRect.new()
	bottom.color = Color(0.12, 0.115, 0.11, 0.92)
	bottom.position = Vector2(0, 318)
	bottom.size = Vector2(640, 42)
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(bottom)
	_hud = Label.new()
	_hud.position = Vector2(6, 2)
	_hud.add_theme_font_size_override("font_size", 11)
	_hud.add_theme_color_override("font_color", Palette.INK)
	layer.add_child(_hud)
	var bar := HBoxContainer.new()
	bar.theme = _ui_theme()
	bar.position = Vector2(6, 321)
	bar.add_theme_constant_override("separation", 4)
	layer.add_child(bar)
	for spec: Array in [
		["wall", "Wall %d" % Sim.BUILD["wall"]["cost"], _set_tool.bind("wall")],
		["turret", "Turret %d" % Sim.BUILD["turret"]["cost"], _set_tool.bind("turret")],
		["catapult", "Catapult %d" % Sim.BUILD["catapult"]["cost"], _set_tool.bind("catapult")],
		["mg", "MG %d" % Sim.BUILD["mg"]["cost"], _set_tool.bind("mg")],
		["light", "Light %d" % Sim.BUILD["light"]["cost"], _set_tool.bind("light")],
		["mine", "Mine %d" % Sim.BUILD["mine"]["cost"], _set_tool.bind("mine")],
		["repair", "Repair", _set_tool.bind("repair")],
		["sell", "Sell", _set_tool.bind("sell")],
		["generator", "Gen %d" % Sim.BUILD["generator"]["cost"], _set_tool.bind("generator")],
		["crew", "Crew", _set_tool.bind("crew")],
		["start", "Start night", func() -> void: sim._start_night()],
		["pause", "Pause", _toggle_pause],
		["speed", "1x", _toggle_speed],
		["new", "New", _new_game],
	]:
		var b := Button.new()
		b.text = spec[1]
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 18)
		b.add_theme_font_size_override("font_size", 10)
		b.pressed.connect(spec[2])
		bar.add_child(b)
		_buttons[spec[0]] = b
	for t: String in ["wall", "turret", "catapult", "mg", "light", "mine", "repair", "sell", "generator", "crew"]:
		_buttons[t].toggle_mode = true
	_day_panel = _make_day_panel()
	layer.add_child(_day_panel)
	_help = _make_help_card()
	layer.add_child(_help)
	_overlay = PanelContainer.new()
	var ostyle := StyleBoxFlat.new()
	ostyle.bg_color = Color(0.04, 0.05, 0.08, 0.95)
	ostyle.border_color = Color("#ffd23a")
	ostyle.set_border_width_all(1)
	ostyle.set_content_margin_all(14)
	_overlay.add_theme_stylebox_override("panel", ostyle)
	_overlay.position = Vector2(170, 90)
	_overlay.custom_minimum_size = Vector2(300, 0)
	_overlay_text = RichTextLabel.new()
	_overlay_text.bbcode_enabled = true
	_overlay_text.fit_content = true
	_overlay_text.scroll_active = false
	_overlay_text.custom_minimum_size = Vector2(272, 0)
	_overlay_text.add_theme_font_size_override("normal_font_size", 10)
	_overlay_text.add_theme_font_size_override("bold_font_size", 10)
	_overlay_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(_overlay_text)
	_overlay.visible = false
	_overlay.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed:
			_overlay.visible = false
			if sim.phase == "won" or sim.phase == "lost":
				_new_game())
	layer.add_child(_overlay)
	var hint := Label.new()
	hint.text = "H: how to play"
	hint.position = Vector2(560, 3)
	hint.add_theme_font_size_override("font_size", 10)
	hint.add_theme_color_override("font_color", Color("#ffd23a"))
	layer.add_child(hint)
	_msg = Label.new()
	_msg.position = Vector2(6, 342)
	_msg.size = Vector2(628, 16)
	_msg.add_theme_font_size_override("font_size", 10)
	_msg.add_theme_color_override("font_color", Palette.INK)
	layer.add_child(_msg)


const HELP_TEXT := """[b]HOLD THE BEACON FOR 8 NIGHTS[/b]
A rescue ship is coming, guided by your beacon. It lands after the eighth night. Until then an alien swarm comes every night, drawn by the beacon's signal. The swarm sends [color=#e8e08a]scouts[/color] (pale yellow) ahead to find your defences, and works out roughly where your guns must be from where its aliens die. Each spawn point's warband has its own temper (shown by day: bloodthirsty, steady or wary), and aliens walk at different paces. Reckless aliens go out of their way to wreck guns and lights they pass. Sometimes a slaughter makes the aliens around it [color=#e07a6a]furious[/color] (red flush) instead of afraid: they stop fearing and push through that same spot for a while. Aliens who get away (routed, or scouts back home) tell the horde what they saw: the more survivors, the more it knows next night (red on the map by day). Old knowledge fades, so moving your guns fools it. By day the panel at the top right shows who's coming tonight (the horde changes its makeup to answer your defences, more so when many survivors got back) and sells upgrades. On nights 4 and 8 a [color=#d47a6a]overlord[/color] comes: it never panics and rallies aliens round him (red circle). Kill it and the horde breaks. Each night a horde walks in from the map edges and heads for the beacon (centre). Every alien that touches it takes 1 HP. At 0 you lose.

[b]DAY[/b]  (time is stopped, take your time)
[color=#ff9a80]Red markers[/color] = where tonight's horde comes from. [color=#ff9a80]Red line[/color] = the route it will walk.
[b]1[/b] Wall (2 scrap): blocks the way. The horde walks round it, or breaks it if the detour is long.
[b]2[/b] Turret (30): shoots on its own at anything in its circle.
[b]3[/b] Catapult (60): lobs a boulder into the thickest crowd in its big circle and sends bodies flying. Slow, and can't hit close (inner red ring).
[b]4[/b] MG nest (70): a hail of fire at short range. Deadly on a packed lane, wasted in the open.
[b]5[/b] Floodlight (40): lights up the dark, and aliens in its glow keep getting frightened.
[b]6[/b] Mine (15): hidden; blows up the first alien to step on it, and its friends.
[b]7[/b] Repair: restore a damaged building (the price shows by the cursor).   [b]8[/b] Sell: scrap back.
[b]9[/b] Generator (60): power. Floodlights and MG nests need 2 power each; the beacon gives 4. Unpowered ones (red !) do nothing.
[b]0[/b] Crew: click a gun to man it with a rescued survivor (fires 60% faster; the gunner dies if the gun falls). Crew not on guns repair buildings at night.
[b]Scavenging:[/b] each day, crates of scrap (brown) and stranded survivors (blue, waving) appear around the map. Walk the keeper over them (right-click). Each crate makes noise and draws more aliens that night.
Left-click places; hold and drag to build a line. Watch the red line bend as you build: lead the horde past your turrets.
[b]Enter[/b] starts the night.

[b]RAIDERS[/b]  [color=#c9b38a]grunt[/color] (the crowd)  [color=#d47a6a]brute[/color] (tough, smashes walls)  [color=#9fb27f]sniper[/color] (shoots your turrets from 5 tiles)  [color=#aab0bb]officer[/color] (calms the aliens round him: kill it first)  [color=#e39a52]sapper[/color] (from night 2: runs at a wall and blows it up)

[b]NIGHT[/b]
Turrets and your keeper (blue) fire on their own. Kills pay scrap and frighten nearby aliens; frightened ones turn pale, run for the edge and leave.
Every alien has a personality from reckless to careful. Where they die and get shot, the ground turns [color=#ff9a80]red[/color] (danger): careful aliens reroute round it, reckless ones charge on.
Your keeper can be hurt by aliens who reach them; at 0 they go down and get back up at the beacon after 8 s.
Abilities: [b]1[/b] Flare (lights an area and scares everyone in it)  [b]2[/b] Charge (dash, bowling aliens over)  [b]3[/b] Fix (repairs buildings round the keeper).
[b]Left-click[/b]: use the selected ability
[b]Right-click[/b]: move the keeper    [b]Space[/b]: pause    [b]F[/b]: fast

[b]WEATHER AND BRIDGES[/b]  Each night has weather, shown in the day panel. Fog: your guns reach a third less and lights are dimmer, but the swarm sees little and guesses badly where your guns are. Rain: the swarm is slowed, lights are dimmer. Snow: everyone is slowed and the river freezes, so the swarm can cross anywhere. Blow a bridge to close a route ([b]B[/b] over it, any time, or the Sell tool by day; 20 scrap). Anything on it falls into the river. Rebuild it by day with the Repair tool (60).

[b]HOW THEY THINK[/b]  Each alien has a stance (how safe it feels) and a comfort zone. About once a second it weighs four moves: push on, take the careful route, hold back in the dark, or charge. It keeps the moves that would leave it feeling as safe as it likes, and picks the most useful of those. Shaken aliens hang back, steady ones push, and ones that feel too safe charge. Danger the swarm knows about, your lights and losses lower its stance; darkness, numbers, and seeing a building fall or your keeper drop raise it. Point at an alien at night to see its stance, its comfort zone (green), the moves it weighed and the one it took.

Camera: WASD or arrows, mouse wheel to zoom, middle-drag to pan.  [b]N[/b]: new game

[color=#ffd23a]Press H or click to close[/color]"""


## Top right, by day: who's coming tonight and why, and upgrades to buy.
func _make_day_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.075, 0.07, 0.88)
	style.set_content_margin_all(5)
	panel.add_theme_stylebox_override("panel", style)
	panel.position = Vector2(470, 22)
	panel.custom_minimum_size = Vector2(164, 0)
	panel.theme = _ui_theme()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)
	_preview = Label.new()
	_preview.autowrap_mode = TextServer.AUTOWRAP_WORD
	_preview.custom_minimum_size = Vector2(154, 0)
	_preview.add_theme_font_size_override("font_size", 9)
	_preview.add_theme_color_override("font_color", Color("#f0e6d8"))
	box.add_child(_preview)
	var head := Label.new()
	head.text = "Upgrades"
	head.add_theme_font_size_override("font_size", 9)
	head.add_theme_color_override("font_color", Color("#ffd23a"))
	box.add_child(head)
	for k: String in Sim.UPGRADES:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 9)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func() -> void:
			if sim.buy_upgrade(k):
				_say("Bought: %s." % Sim.UPGRADES[k]["label"])
			_refresh_ui())
		box.add_child(b)
		_upgrade_buttons[k] = b
	return panel


func _refresh_day_panel() -> void:
	_day_panel.visible = sim.phase == "day"
	if not _day_panel.visible:
		return
	var counts := sim.wave_counts()
	var extra := roundi(Sim.WAVE_SIZE[sim.night - 1] * Sim.NOISE_PER_CACHE * sim.noise)
	var lines: Array[String] = ["Power %d/%d   Crew %d (%d on guns)" % [sim.power_use(), sim.power_supply(), sim.crew, sim.manned.size()]]
	lines.append("Night %d: ~%d aliens%s" % [sim.night, Sim.WAVE_SIZE[sim.night - 1] + extra, (" (+%d from noise)" % extra) if extra > 0 else ""])
	for j: int in range(counts.size()):
		if counts[j] > 0:
			lines.append("  %d %s" % [counts[j], Sim.TYPE_NAMES[j]])
	if sim.night in Sim.BOSS_NIGHTS:
		lines.append("  and the OVERLORD")
	if sim.wave_reason != "":
		lines.append(sim.wave_reason)
	lines.append(sim.weather_text())
	_preview.text = "\n".join(lines)
	for k: String in _upgrade_buttons:
		var cost := sim.upgrade_cost(k)
		var b: Button = _upgrade_buttons[k]
		var lvl: int = sim.upgrades[k]
		var pips := "■".repeat(lvl) + "□".repeat(int(Sim.UPGRADES[k]["max"]) - lvl)
		b.text = "%s %s  %s" % [pips, Sim.UPGRADES[k]["label"], "max" if cost < 0 else str(cost)]
		b.disabled = cost < 0 or sim.scrap < cost


func _show_overlay(bbcode: String) -> void:
	_overlay_text.text = "[center]%s[/center]" % bbcode
	_overlay.visible = true
	_help.visible = false


func _make_help_card() -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.06, 0.09, 0.93)
	style.border_color = Color("#ffd23a")
	style.set_border_width_all(1)
	style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", style)
	panel.position = Vector2(80, 24)
	panel.custom_minimum_size = Vector2(480, 0)
	var text := RichTextLabel.new()
	text.bbcode_enabled = true
	text.fit_content = true
	text.scroll_active = false
	text.custom_minimum_size = Vector2(464, 0)
	text.add_theme_font_size_override("normal_font_size", 9)
	text.add_theme_font_size_override("bold_font_size", 9)
	text.text = HELP_TEXT
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(text)
	panel.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed:
			panel.visible = false)
	return panel


## Flat dark panels and buttons, amber when selected.
func _ui_theme() -> Theme:
	var theme := Theme.new()
	var states := {
		"normal": [Color("#2e2c29"), Color("#4d4a45")],
		"hover": [Color("#3b3935"), Color("#6b675f")],
		"pressed": [Color("#5a4824"), Color("#d9a441")],
		"hover_pressed": [Color("#66522a"), Color("#e6b552")],
		"disabled": [Color("#262523"), Color("#3a3835")],
	}
	for state: String in states:
		var sb := StyleBoxFlat.new()
		sb.bg_color = states[state][0]
		sb.border_color = states[state][1]
		sb.set_border_width_all(1)
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		theme.set_stylebox(state, "Button", sb)
	theme.set_color("font_color", "Button", Color("#e8e2d6"))
	theme.set_color("font_pressed_color", "Button", Color("#fff3d6"))
	theme.set_color("font_hover_color", "Button", Color.WHITE)
	return theme


func _refresh_ui() -> void:
	var day := sim.phase == "day"
	var cm := map as ColonyMapScript
	if cm != null and cm.show_grid != day:
		cm.show_grid = day
		cm.queue_redraw()
	for t: String in ["wall", "turret", "catapult", "mg", "light", "mine", "repair", "sell", "generator", "crew", "start"]:
		_buttons[t].visible = day
	for t: String in ["wall", "turret", "catapult", "mg", "light", "mine", "repair", "sell", "generator", "crew"]:
		_buttons[t].button_pressed = tool == t
	_buttons["start"].text = "Start night %d" % sim.night
	_buttons["pause"].visible = sim.phase == "night"
	_buttons["speed"].visible = sim.phase == "night"
	_buttons["pause"].text = "Resume" if _paused else "Pause"
	_buttons["speed"].text = "%dx" % _speed
	_refresh_day_panel()


func _refresh_hud() -> void:
	var left := Sim.NIGHTS - sim.night + (0 if sim.phase == "night" else 1)
	var t := "Night %d/%d   Ship lands in %d night%s   Scrap %d   Beacon %d/%d" % [sim.night, Sim.NIGHTS, left, "" if left == 1 else "s", floori(sim.scrap), maxi(0, sim.beacon_hp), Sim.BEACON_HP]
	if sim.phase == "night":
		var scared := 0
		for f: int in sim.fear:
			scared += f
		t += "   Aliens %d (+%d)   Panic %d   Kills %d" % [sim.n, sim.to_spawn, scared, sim.kills]
		t += "   Keeper %s" % ("DOWN %ds" % ceili(sim.keeper_down) if sim.keeper_down > 0.0 else "%d/%d" % [ceili(sim.keeper_hp), int(Sim.KEEPER_HP)])
	t += "   %d FPS" % Engine.get_frames_per_second()
	_hud.text = t
	if sim.phase == "day":
		_refresh_day_panel()
	var help := ""
	match sim.phase:
		"day":
			help = "Left-click: %s   Right-click: move keeper   1-0: tools   Enter: night   WASD/wheel: camera" % (
				tool if tool in ["sell", "repair"] else "build %s" % tool)
		"night":
			var parts: Array[String] = []
			for k: Array in [["flare", "1 Flare"], ["charge", "2 Charge"], ["fix", "3 Fix"]]:
				var cd := float(sim.cooldowns[k[0]])
				var label: String = k[1] + (" %ds" % ceili(cd) if cd > 0.0 else "")
				parts.append(("[%s]" % label) if ability == k[0] else label)
			help = "%s   Left-click: use   Right-click: move keeper   Space: pause   F: speed 1-2-4-8x" % "  ".join(parts)
		_:
			help = "N: new game"
	_msg.text = _note if _note_t > 0.0 else help


func _say(text: String) -> void:
	_note = text
	_note_t = 6.0


func _set_tool(t: String) -> void:
	if t != tool:
		_sfx.play("click")
	tool = t
	_refresh_ui()


func _toggle_pause() -> void:
	_paused = not _paused
	_refresh_ui()


func _toggle_speed() -> void:
	_speed = {1: 2, 2: 4, 4: 8}.get(_speed, 1)
	_refresh_ui()


# --- Input ---------------------------------------------------------------------------

func _apply_tool(c: Vector2i) -> void:
	var before := sim.scrap
	_apply_tool_inner(c)
	if sim.scrap < before:
		_sfx.play("place")
	elif sim.scrap > before:
		_sfx.play("sell")


func _apply_tool_inner(c: Vector2i) -> void:
	match tool:
		"sell":
			if sim.bridge_at(c) >= 0:
				sim.blow_bridge(c)
			else:
				sim._sell(c)
		"repair":
			if sim.bridge_at(c) >= 0:
				sim.rebuild_bridge(c)
			else:
				sim._repair(c)
		"crew":
			if not sim.toggle_crew(c) and sim.crew == 0:
				_say("No crew yet: rescue survivors (blue, waving) by walking the keeper to them.")
		_:
			if sim.can_place(tool, c):
				sim._place(tool, c)


## Cells on the line from a to b (Bresenham), without a.
func _line(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var d := b - a
	var steps := maxi(absi(d.x), absi(d.y))
	for k: int in range(1, steps + 1):
		cells.append(a + Vector2i((Vector2(d) * k / steps).round()))
	return cells


func _cell_under_mouse() -> Vector2i:
	return Vector2i((get_global_mouse_position() / TILE).floor())


func _unhandled_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null:
		_hover = _cell_under_mouse()
		if _painting and sim.phase == "day":
			# Drag to build: apply the tool to every cell on the line since last time.
			for c: Vector2i in _line(_paint_last, _hover):
				_apply_tool(c)
			_paint_last = _hover
			_refresh_ui()
		if _dragging:
			camera.position -= motion.relative / camera.zoom.x
		return
	var button := event as InputEventMouseButton
	if button != null:
		var c := _cell_under_mouse()
		if button.button_index == MOUSE_BUTTON_LEFT and not button.pressed and _painting:
			_painting = false
			sim._build_flow()
		elif button.pressed and button.button_index == MOUSE_BUTTON_LEFT:
			if sim.phase == "day":
				_painting = true
				_paint_last = c
				_apply_tool(c)
				_refresh_ui()
			elif sim.phase == "night":
				sim.use_ability(ability, get_global_mouse_position() / TILE - Vector2(0.5, 0.5))
		elif button.pressed and button.button_index == MOUSE_BUTTON_RIGHT:
			var from := Vector2i(Vector2(sim.keeper["pos"]).round())
			if sim.grid.in_bounds(c) and sim.grid.is_passable(c):
				sim._keeper_path = sim.grid.find_path(from, c)
		elif button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_UP:
			_set_zoom(_zoom_index + 1)
		elif button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_set_zoom(_zoom_index - 1)
		elif button.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = button.pressed
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_1 when sim.phase == "night":
			ability = "flare"
		KEY_2 when sim.phase == "night":
			ability = "charge"
		KEY_3 when sim.phase == "night":
			ability = "fix"
		KEY_1:
			_set_tool("wall")
		KEY_2:
			_set_tool("turret")
		KEY_3:
			_set_tool("catapult")
		KEY_4:
			_set_tool("mg")
		KEY_5:
			_set_tool("light")
		KEY_6:
			_set_tool("mine")
		KEY_7:
			_set_tool("repair")
		KEY_8:
			_set_tool("sell")
		KEY_9:
			_set_tool("generator")
		KEY_0:
			_set_tool("crew")
		KEY_ENTER, KEY_KP_ENTER:
			sim._start_night()
		KEY_SPACE:
			_toggle_pause()
		KEY_F:
			_toggle_speed()
		KEY_B:
			if sim.bridge_at(_hover) >= 0:
				if not sim.blow_bridge(_hover):
					_say("Can't blow that: it's already down, or you need %d scrap." % Sim.BRIDGE_BLOW_COST)
		KEY_N:
			_new_game()
		KEY_H, KEY_F1:
			_help.visible = not _help.visible
		KEY_EQUAL, KEY_KP_ADD:
			_set_zoom(_zoom_index + 1)
		KEY_MINUS, KEY_KP_SUBTRACT:
			_set_zoom(_zoom_index - 1)


func _pan_with_keys(delta: float) -> void:
	var dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		dir.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		dir.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		dir.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		dir.y += 1
	if dir != Vector2.ZERO:
		camera.position += dir.normalized() * 300.0 * delta / camera.zoom.x


func _set_zoom(index: int) -> void:
	_zoom_index = clampi(index, 0, ZOOM_LEVELS.size() - 1)
	camera.zoom = Vector2.ONE * ZOOM_LEVELS[_zoom_index]

