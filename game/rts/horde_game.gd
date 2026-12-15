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
const HiveViewScript := preload("res://game/rts/hive_view.gd")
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
var _anims: Array[Dictionary] = []   # keeper abilities in flight: {kind, a, b, t, seed}
const FLARE_FLIGHT := 0.35
const CHARGE_TIME := 0.5
const PLASMA := Color("#7ff6ff")
const PLASMA_DEEP := Color("#2fb8ff")
var _music_t := 0.0
var _dark: Node2D
var hud: GameHud
var map_index := 0
const MAPS := [
	{"name": "Graywell Plateau", "gen": "generate", "seed": 11,
		"blurb": "The beacon on a rocky plateau ringed by cliffs, with a few ramps up. A good first map."},
	{"name": "Drowned City", "gen": "generate_city", "seed": 23,
		"blurb": "A flooded city. The beacon's square sits on an island: five bridges, a maze of streets and houses, a canyon to the north-west. Harder."},
	{"name": "Last Blocks: the Square", "gen": "generate_last_square", "seed": 23, "scrap": 300,
		"blurb": "Test level. The city has fallen; you hold the island round the beacon square: a hospital, a power plant, a foundry, a water tower. Each has a job. Lose one, lose its job; lose the beacon, lose the city."},
	{"name": "Last Blocks: the Avenue", "gen": "generate_last_avenue", "seed": 31, "scrap": 300,
		"blurb": "Test level. A dry quarter of the fallen city. Your last blocks are strung along the main avenue: a long line to hold from north and south."},
]
var _paused := false
var _speed := 1
var _zoom_index := 2
var _dragging := false
var _rng := RandomNumberGenerator.new()
var _hover := Vector2i(-1, -1)
var _painting := false
var _paint_last := Vector2i.ZERO
var _sfx: Node
var _shake := 0.0
var sim: HordeSim
var _last_phase := ""
var _sim_seed := 0
var _recorded := false
var _hive_view: Node2D   # F9: the swarm's mind, for tuning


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
	_hive_view = HiveViewScript.new()
	_hive_view.set("game", self)
	add_child(_hive_view)
	camera = Camera2D.new()
	add_child(camera)
	camera.make_current()
	Profile.apply_audio()
	_sfx = SfxScript.new()
	add_child(_sfx)
	_music = MusicScript.new()
	add_child(_music)
	_build_ui()
	_new_game()
	hud.show_title()
	var demo := _demo_night()
	if demo > 0:
		_setup_demo(demo)


## A fresh run on the current map; `seed` replays a saved one.
func _new_game(seed: int = -1) -> void:
	if map != null:
		map.queue_free()
		remove_child(_fx)
	_rng.seed = Time.get_ticks_usec()
	map = ColonyMapScript.new()
	add_child(map)
	move_child(map, 0)
	map.call(MAPS[map_index]["gen"], Sim.MAP_W, Sim.MAP_H, int(MAPS[map_index]["seed"]))
	sim = Sim.new()
	_sim_seed = seed if seed >= 0 else _rng.randi()
	sim.solid_walls = bool(Profile.setting("solid_walls"))
	sim.setup(map.grid, map.beacon, _sim_seed, map.water_cells, map.bridge_cells)
	if not map.ward_cells.is_empty():
		sim.set_ward(map.ward_cells)
	for v: Array in map.vitals:
		sim.place_vital(String(v[0]), v[1])
	# A long edge to wall: those levels start with more scrap.
	sim.scrap = float(MAPS[map_index].get("scrap", sim.scrap))
	_speed = int(Profile.setting("speed"))
	_paused = false
	_recorded = false
	_anims.clear()
	_shake = 0.0
	map.structures = sim.structures
	map.parts = sim.parts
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
	_say("Day 1: the city has fallen. Barricade the streets round your last blocks, then Enter." if not map.vitals.is_empty() else "Day 1: build, then Enter.")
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
// Atlas of 6 x 6 cells: column = frame, row = alien type. Custom data:
// x = column, y = row, z = 1 to flip horizontally.
void vertex() {
	vec2 uv = UV;
	if (INSTANCE_CUSTOM.z > 0.5) { uv.x = 1.0 - uv.x; }
	UV = (uv + INSTANCE_CUSTOM.xy) / vec2(6.0, 6.0);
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
	if sim.phase == "night" and not _paused and not hud.blocking():
		for _r: int in range(_speed):
			sim._night_frame(delta)
			_update_corpses(delta)
	if not hud.blocking() and not (_paused and sim.phase == "night"):
		sim._move_keeper(delta)
	_drain_sim()
	if _shake > 0.0:
		camera.offset = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake
		_shake = maxf(0.0, _shake - delta * 10.0)
	else:
		camera.offset = Vector2.ZERO
	_update_darkness(delta)
	_update_music(delta)
	_update_anims(delta)
	_upload()
	_upload_corpses()
	_fx.queue_redraw()
	_wx.queue_redraw()
	hud.tick(delta)
	_offer_tips()


## Pans the camera so the screen point p comes to the middle.
func look_at_screen(p: Vector2) -> void:
	camera.position += (p - Vector2(320, 170)) / camera.zoom.x


## First-time tips, each pointing at what it explains, as things come up.
func _offer_tips() -> void:
	var c := hud.coach
	if not c.enabled or hud.title_screen.visible:
		return
	var to_screen := func(cell: Vector2) -> Vector2:
		return get_canvas_transform() * ((cell + Vector2(0.5, 0.5)) * TILE)
	if sim.phase == "day":
		c.offer("beacon", func() -> Vector2: return to_screen.call(Vector2(sim.beacon)))
		c.offer("build", func() -> Rect2: return hud.tool_bar_rect())
		if not sim.spawn_points.is_empty():
			c.offer("route", func() -> Vector2: return to_screen.call(Vector2(sim.spawn_points[0])))
		c.offer("tonight", func() -> Rect2: return hud.day_rect())
		if not sim.caches.is_empty():
			var at: Vector2i = sim.caches[0]["cell"]
			c.offer("cache", func() -> Vector2: return to_screen.call(Vector2(at)))
		if sim.crew > 0:
			c.offer("crew", func() -> Rect2: return hud.tool_rect("crew"))
		if sim.night == 1:
			c.offer("daylight", func() -> Rect2: return hud.top_rect("hours"))
		for site: Dictionary in sim.sites:
			var at: Vector2i = site["cell"]
			c.offer(site["kind"], func() -> Vector2: return to_screen.call(Vector2(at)))
		if sim.crew > 0 and not sim.sites.is_empty() and c.seen("crew"):
			c.offer("expedition", func() -> Rect2: return hud.tool_rect("crew"))
		if sim.power_use() > sim.power_supply():
			c.offer("power", func() -> Rect2: return hud.top_rect("power"))
		if c.seen("build"):
			c.offer("start", func() -> Rect2: return hud.start_rect())
		if sim.weather != "clear":
			c.offer("weather", func() -> Rect2: return hud.top_rect("weather"))
	elif sim.phase == "night" and sim.n > 0:
		c.offer("night", func() -> Vector2: return to_screen.call(sim.pos[0]) if sim.n > 0 else Vector2(320, 180))
		if sim.night >= 2 and sim.kills > 30:
			c.offer("dark", func() -> Vector2: return to_screen.call(Vector2(sim.beacon)))
		for b: Dictionary in sim.bands:
			if int(b.get("gathered", 0)) > 5:
				var at: Vector2i = b["cell"]
				c.offer("massing", func() -> Vector2: return to_screen.call(Vector2(at)))
				break
		if sim.night >= 3 and sim.kills > 100:
			c.offer("killzone", func() -> Vector2: return to_screen.call(Vector2(sim.beacon)))
		if sim.warlord_at.x > -100.0:
			c.offer("overlord", func() -> Vector2: return to_screen.call(sim.warlord_at))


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
		if e[0] == "boom" and d < 25.0 and bool(Profile.setting("shake")):
			_shake = maxf(_shake, 3.5 * (1.0 - d / 25.0))
	sim.events.clear()
	for a: Dictionary in sim.ability_fx:
		var anim := a.duplicate()
		anim["t"] = 0.0
		anim["seed"] = _rng.randi()
		_anims.append(anim)
	sim.ability_fx.clear()
	if sim.phase != _last_phase:
		var was := _last_phase
		_last_phase = sim.phase
		if sim.phase == "night":
			_sfx.play("horn")
		elif was == "night" and sim.phase == "day":
			_sfx.play("dawn")
			save_game(Profile.AUTO)
			_show_debrief()
		if sim.phase == "won" or sim.phase == "lost":
			_end_of_run()
		_refresh_ui()


## Dawn: what the Hive learned last night, then the day's event.
func _show_debrief() -> void:
	var lines: Array[String] = sim.hive.memory.debrief_lines
	if lines.is_empty():
		_show_event()
		return
	var body := ""
	for l: String in lines:
		var cut := l.find(": ")
		if cut > 0:
			body += "[color=#ffb63a]%s[/color]%s\n" % [l.substr(0, cut + 1), l.substr(cut + 1)]
		else:
			body += l + "\n"
	hud.show_overlay("[font_size=14][b]WHAT THE HIVE LEARNED[/b][/font_size]\n[color=#9aa38a]Night %d[/color]\n\n%s" % [sim.night - 1, body.strip_edges()],
		[["Continue", _show_event]], true)


## This dawn's event, as a card with its choices.
func _show_event() -> void:
	if sim.event == "":
		return
	var ev: Dictionary = Sim.EVENTS[sim.event]
	var buttons: Array = []
	var opts: Array = ev["options"]
	for k: int in range(opts.size()):
		var kk := k
		buttons.append([String(opts[k][0]), func() -> void:
			if not sim.answer_event(kk):
				_say("Not enough scrap.")
				_show_event()
				return
			_drain_sim()
			_refresh_ui()])
	hud.show_overlay("[font_size=14][b]%s[/b][/font_size]\n\n%s" % [String(ev["title"]).to_upper(), ev["text"]], buttons, true)


## The run is over (or the ship has landed): record it and say how it went.
func _end_of_run() -> void:
	var won := sim.phase == "won"
	var name: String = MAPS[map_index]["name"]
	var prev := Profile.best(name)
	if not _recorded:
		Profile.record_run({"map": name, "nights": sim.nights_held(), "kills": sim.kills,
			"score": sim.score(), "won": won or sim.endless, "endless": sim.endless,
			"date": Time.get_date_string_from_system()})
		_recorded = not won   # a landing can still go on to an endless run
	var title := "THE SHIP HAS LANDED" if won else "THE BEACON WENT DARK"
	var line := ("You held the beacon for all %d nights." % Sim.NIGHTS) if won else (
		"Endless: you held %d nights." % sim.nights_held() if sim.endless else "The horde broke through on night %d." % sim.night)
	var text := "[font_size=20][b]%s[/b][/font_size]\n\n%s\n\nKilled %d  ·  Fled %d\n[color=#ffb63a]Score %d[/color]" % [title, line, sim.kills, sim.routs, sim.score()]
	if not prev.is_empty() and sim.score() > int(prev["score"]):
		text += "  [color=#7ff6ff]new best![/color]"
	var buttons: Array = []
	if won:
		buttons.append(["Keep going (endless)", func() -> void:
			sim.go_endless()
			_last_phase = sim.phase
			save_game(Profile.AUTO)
			_refresh_ui()])
	elif Profile.has_save(Profile.AUTO) and int(Profile.read_save(Profile.AUTO)["sim"]["night"]) == sim.night:
		buttons.append(["Retry from dawn", func() -> void: load_game(Profile.AUTO)])
	buttons.append(["Title screen", quit_to_title])
	hud.show_overlay(text, buttons)


# --- Saving and the menu -------------------------------------------------------------

## Saves the day to `file` (Profile.SAVE or Profile.AUTO). Days only.
func save_game(file: String) -> bool:
	if sim.phase != "day":
		return false
	return Profile.write_save(file, {"map": map_index, "seed": _sim_seed, "sim": sim.save_state(),
		"unix": int(Time.get_unix_time_from_system()), "date": Time.get_datetime_string_from_system(false, true)})


## Picks up a saved day: rebuilds its map from the seed, then lays the save over it.
func load_game(file: String) -> bool:
	var d := Profile.read_save(file)
	if d.is_empty() or int(d["map"]) >= MAPS.size():
		return false
	map_index = int(d["map"])
	_new_game(int(d["seed"]))
	sim.load_state(d["sim"])
	sim.messages.clear()
	map.structures = sim.structures
	map.parts = sim.parts
	map.blown = sim.blown
	map.queue_redraw()
	_last_phase = sim.phase
	hud.title_screen.visible = false
	hud.overlay.visible = false
	hud.menu.visible = false
	_say("Loaded: day %d%s." % [sim.night, ", endless" if sim.endless else ""])
	_refresh_ui()
	_show_event()
	return true


## A new run on the same map, straight in.
func restart() -> void:
	_new_game()
	hud.menu.visible = false
	hud.overlay.visible = false


func quit_to_title() -> void:
	_new_game()
	hud.menu.visible = false
	hud.show_title()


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
			if bl.has("roar"):
				continue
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
		var sc := 3.0 if sim.boss[i] else 1.0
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
		buf[k + 13] = float(PawnAtlasScript.OVERLORD_ROW if sim.boss[i] else sim.kind[i])
		buf[k + 14] = 1.0 if sim.pos[i].x < a.x else 0.0
		buf[k + 15] = 0.0
		k += 16
	_mm.buffer = buf


## Point at an alien at night to see how it's deciding: its stance against its
## comfort band, the four actions it weighs, what each would leave its stance
## at, how useful each is, and which it took.
func _draw_inspector() -> void:
	var i := alien_under_mouse()
	if i >= 0:
		var r := 7.0 * (2.0 if sim.boss[i] != 0 else 1.0)
		_fx.draw_arc(sim.pos[i] * TILE + Vector2(8, 8), r, 0.0, TAU, 20, Color(1, 1, 1, 0.8), 1.0)


## Where the mouse points in the world; tests can set `probe` (screen
## position) instead, since a headless run has no mouse.
var probe := Vector2.INF


func mouse_screen() -> Vector2:
	return probe if probe.is_finite() else get_viewport().get_mouse_position()


func mouse_world() -> Vector2:
	return get_canvas_transform().affine_inverse() * mouse_screen()


## The alien nearest the mouse, within a tile and a half, or -1.
func alien_under_mouse() -> int:
	if sim.phase != "night" or sim.n == 0:
		return -1
	var m := mouse_world() / TILE - Vector2(0.5, 0.25)
	var best := -1
	var best_d := 1.5 * 1.5
	for i: int in range(sim.n):
		var dd := sim.pos[i].distance_squared_to(m)
		if dd < best_d:
			best_d = dd
			best = i
	return best


## Burning flares: a plasma beacon on the ground, a white-cyan core in a
## slowly turning hexagon, a pulse ring and a thin beam of light upward.
## Hidden while the flare that lit it is still in the air.
func _draw_flares() -> void:
	var tm := map.time
	for f: Dictionary in sim._flares:
		var fp: Vector2 = Vector2(f["p"]) * TILE + Vector2(8, 8)
		var in_air := false
		for a: Dictionary in _anims:
			if a["kind"] == "flare" and float(a["t"]) < FLARE_FLIGHT and Vector2(a["b"]).is_equal_approx(Vector2(f["p"])):
				in_air = true
		if in_air:
			continue
		var fade := clampf(float(f["t"]), 0.0, 1.0)
		var r := float(Sim.ABILITIES["flare"]["radius"]) * TILE
		# The pulse: a ring sweeping out to the flare's reach every second.
		var ph := fmod(tm * 1.2, 1.0)
		_fx.draw_arc(fp, r * ph, 0.0, TAU, 48, Color(PLASMA, 0.35 * (1.0 - ph) * fade), 1.0)
		_fx.draw_arc(fp, r, 0.0, TAU, 64, Color(PLASMA_DEEP, 0.18 * fade), 1.0)
		# The beam.
		_fx.draw_line(fp, fp - Vector2(0, 40), Color(PLASMA, 0.25 * fade), 2.0)
		_fx.draw_line(fp, fp - Vector2(0, 26), Color(1, 1, 1, 0.35 * fade), 1.0)
		# A turning hexagon round the core.
		var hex := PackedVector2Array()
		for k: int in range(7):
			hex.append(fp + Vector2.from_angle(tm * 2.0 + k * TAU / 6.0) * 5.0)
		_fx.draw_polyline(hex, Color(PLASMA, 0.9 * fade), 1.0)
		var flick := 1.0 + 0.3 * sin(tm * 37.0)
		_fx.draw_circle(fp, 2.6 * flick, Color(PLASMA, fade))
		_fx.draw_circle(fp, 1.3, Color(1, 1, 1, fade))


## The flare in flight (an arcing plasma bolt with a trail, then a burst of
## rings and sparks where it lands) and the charge (blue afterimages, two
## crackling arcs along the path and a shockwave at the end).
func _draw_ability_anims() -> void:
	var rng := RandomNumberGenerator.new()
	for an: Dictionary in _anims:
		var a: Vector2 = Vector2(an["a"]) * TILE + Vector2(8, 8)
		var b: Vector2 = Vector2(an["b"]) * TILE + Vector2(8, 8)
		var t: float = an["t"]
		rng.seed = int(an["seed"]) + int(t * 30.0)   # crackle changes 30 times a second
		if an["kind"] == "flare":
			if t < FLARE_FLIGHT:
				var u := t / FLARE_FLIGHT
				var lift := a.distance_to(b) * 0.35 + 10.0
				for k: int in range(8):
					var uu := maxf(0.0, u - k * 0.035)
					var q := a.lerp(b, uu) - Vector2(0, 4.0 * lift * uu * (1.0 - uu))
					_fx.draw_circle(q, 2.2 - k * 0.22, Color(PLASMA, 1.0 - k * 0.12))
				var head := a.lerp(b, u) - Vector2(0, 4.0 * lift * u * (1.0 - u))
				_fx.draw_circle(head, 1.2, Color.WHITE)
			else:
				var u := clampf((t - FLARE_FLIGHT) / 0.5, 0.0, 1.0)
				for k: int in range(3):
					var rr := (6.0 + 30.0 * u) * (1.0 - k * 0.22)
					var hex := PackedVector2Array()
					for j: int in range(7):
						hex.append(b + Vector2.from_angle(j * TAU / 6.0 + k * 0.3) * rr)
					_fx.draw_polyline(hex, Color(PLASMA, (1.0 - u) * (0.9 - k * 0.25)), 1.0)
				for j: int in range(12):
					var dir := Vector2.from_angle(j * TAU / 12.0 + float(int(an["seed"]) % 7))
					var p0 := b + dir * (4.0 + 24.0 * u)
					_fx.draw_line(p0, p0 + dir * 4.0 * (1.0 - u), Color(1, 1, 1, 1.0 - u), 1.0)
		else:
			var u := clampf(t / CHARGE_TIME, 0.0, 1.0)
			var fade := 1.0 - u
			# Afterimages of the keeper along the dash.
			for k: int in range(5):
				var q := a.lerp(b, k / 4.0)
				_fx.draw_circle(q + Vector2(0, 2), 3.5, Color(PLASMA_DEEP, 0.35 * fade * (0.4 + k * 0.15)))
			# Two arcs of lightning along the path, re-jittered each tick.
			var dir := (b - a).normalized()
			var side := dir.orthogonal()
			for arc: int in range(2):
				var pts := PackedVector2Array()
				var steps := maxi(3, int(a.distance_to(b) / 6.0))
				for k: int in range(steps + 1):
					var q := a.lerp(b, float(k) / steps)
					var j := 0.0 if k == 0 or k == steps else rng.randf_range(-4.0, 4.0)
					pts.append(q + side * j)
				_fx.draw_polyline(pts, Color(PLASMA, fade * (0.9 if arc == 0 else 0.5)), 1.0 if arc == 0 else 2.0)
			# Speed lines either side.
			for k: int in range(4):
				var off := side * (k - 1.5) * 4.0
				var s0 := a.lerp(b, u * 0.6) + off
				_fx.draw_line(s0, s0 + dir * 10.0, Color(1, 1, 1, 0.5 * fade), 1.0)
			# The shockwave where it stops.
			var rr := 4.0 + 26.0 * u
			_fx.draw_arc(b, rr, 0.0, TAU, 32, Color(PLASMA, fade), 2.0)
			_fx.draw_arc(b, rr * 0.7, 0.0, TAU, 32, Color(1, 1, 1, 0.6 * fade), 1.0)


func _update_anims(delta: float) -> void:
	var i := 0
	while i < _anims.size():
		_anims[i]["t"] = float(_anims[i]["t"]) + delta
		var life := FLARE_FLIGHT + 0.5 if _anims[i]["kind"] == "flare" else CHARGE_TIME
		if float(_anims[i]["t"]) > life:
			_anims.remove_at(i)
		else:
			i += 1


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


## "cache", "wreck", "nest" or "" for what's at cell c.
func _site_kind(c: Vector2i) -> String:
	for cache: Dictionary in sim.caches:
		if cache["cell"] == c:
			return "cache"
	for site: Dictionary in sim.sites:
		if site["cell"] == c:
			return site["kind"]
	return ""


## Wrecks (a crashed hull, smoking) and nests (a pulsing purple mound), with
## the hours they take, and the name of any crew member heading there.
func _draw_sites() -> void:
	var font := ThemeDB.fallback_font
	for site: Dictionary in sim.sites:
		var p := Vector2(site["cell"]) * TILE + Vector2(8, 8)
		if site["kind"] == "wreck":
			var hull := PackedVector2Array([p + Vector2(-9, 3), p + Vector2(-4, -4), p + Vector2(7, -3), p + Vector2(10, 2), p + Vector2(3, 5)])
			_fx.draw_colored_polygon(hull, INK)
			_fx.draw_colored_polygon(PackedVector2Array([p + Vector2(-7, 2), p + Vector2(-3, -3), p + Vector2(6, -2), p + Vector2(8, 2), p + Vector2(3, 4)]), Color("#6a7078"))
			_fx.draw_line(p + Vector2(-3, -3), p + Vector2(5, 3), Color("#3a3e44"), 1.0)
			_fx.draw_rect(Rect2(p + Vector2(1, -2), Vector2(3, 2)), Color("#7ff6ff", 0.6 + 0.4 * sin(map.time * 4.0)))
			var ph := fmod(map.time * 0.5, 1.0)
			_fx.draw_circle(p + Vector2(4, -6 - ph * 10.0), 2.0 + ph * 3.0, Color(0.3, 0.3, 0.3, 0.5 * (1.0 - ph)))
		else:
			var pulse := 0.5 + 0.5 * sin(map.time * 3.0 + p.x)
			_fx.draw_circle(p + Vector2(0, 2), 8.0, INK)
			_fx.draw_circle(p + Vector2(0, 2), 7.0, Color("#4a2440"))
			_fx.draw_circle(p + Vector2(-2, 0), 3.5, Color("#6a3060"))
			for k: int in range(4):
				var e := p + Vector2.from_angle(k * 1.7 + 0.4) * 4.0
				_fx.draw_circle(e, 1.5, Color(0.85, 0.3, 0.7, 0.5 + 0.5 * pulse))
		if sim.phase == "day":
			_fx.draw_string_outline(font, p + Vector2(8, -6), "%dh" % int(Sim.SITE_HOURS[site["kind"]]), HORIZONTAL_ALIGNMENT_LEFT, -1, 8, 2, INK)
			_fx.draw_string(font, p + Vector2(8, -6), "%dh" % int(Sim.SITE_HOURS[site["kind"]]), HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color("#ffe0a0"))
	for e: Dictionary in sim.expeditions:
		var p := Vector2(e["cell"]) * TILE + Vector2(8, 8)
		_fx.draw_line(Vector2(sim.beacon) * TILE + Vector2(8, 8), p, Color(0.45, 0.65, 0.3, 0.35), 1.0)
		_person(p + Vector2(-10, 0), {"suit": Color("#6b7a3a"), "hair": _hair(String(e["name"])), "rifle": false}, true, String(e["name"]))


## A person standing at p (their feet a little below): bobbing when busy or
## walking, with a name in small type over their head if given.
func _person(p: Vector2, spec: Dictionary, busy: bool, name: String) -> void:
	var tex := PeopleArt.texture(spec)
	var bob := (1.0 if fmod(map.time * 6.0 + p.x * 0.1, 2.0) < 1.0 else 0.0) if busy else 0.0
	_fx.draw_circle(p + Vector2(0, 7), 4.0, Color(0, 0, 0, 0.25))
	_fx.draw_texture(tex, (p - Vector2(PeopleArt.W / 2.0, PeopleArt.H - 8.0) - Vector2(0, bob)).round())
	if name != "" and camera.zoom.x >= 1.0:
		var font := ThemeDB.fallback_font
		var w := font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 6).x
		var at := (p + Vector2(-w / 2.0, -11)).round()
		_fx.draw_string_outline(font, at, name, HORIZONTAL_ALIGNMENT_LEFT, -1, 6, 2, INK)
		_fx.draw_string(font, at, name, HORIZONTAL_ALIGNMENT_LEFT, -1, 6, Color("#e8f0d0"))


## Each crew member keeps a hair colour of their own, from their name.
func _hair(name: String) -> Color:
	var hairs := [Color("#2c2018"), Color("#8a5a2a"), Color("#d8b860"), Color("#6a3020"), Color("#b0b0a8"), Color("#1c1c24")]
	return hairs[absi(name.hash()) % hairs.size()]


## What upgrades look like on the buildings: guns get longer barrels
## (range) and ammo drums (rate), walls steel bands then spikes, catapults
## a reinforced arm.
func _draw_upgrade_look(kind: String, c: Vector2i, gp: Vector2) -> void:
	var up: Dictionary = sim.upgrades
	match kind:
		"turret", "mg":
			for k: int in range(int(up["rate"])):
				var d := gp + Vector2(-7 + k * 3, 4)
				_fx.draw_rect(Rect2(d, Vector2(3, 3)), INK)
				_fx.draw_rect(Rect2(d + Vector2(0.5, 0.5), Vector2(2, 2)), Color("#c8a040"))
			if int(up["range"]) > 0:
				var s := sim.turret_at(c)
				var aim: float = s.get("aim", -PI / 2.0)
				var tip := gp + Vector2.from_angle(aim) * (9.0 + 2.5 * int(up["range"]))
				_fx.draw_line(gp + Vector2.from_angle(aim) * 8.0, tip, INK, 2.0)
				if int(up["range"]) >= 2:
					_fx.draw_circle(tip, 1.2, Color("#ffe27a"))
		"wall":
			var lvl := int(up["walls"])
			if lvl >= 1:
				var top := gp + Vector2(-8, -3)
				_fx.draw_line(top, top + Vector2(16, 0), Color("#6a7078"), 1.0)
				_fx.draw_line(top + Vector2(0, 5), top + Vector2(16, 5), Color("#6a7078"), 1.0)
				for x: int in [2, 8, 14]:
					_fx.draw_rect(Rect2(top + Vector2(x, -0.5), Vector2(1, 1)), Color("#c0c8d0"))
			if lvl >= 2:
				for x: int in [1, 5, 9, 13]:
					var b := gp + Vector2(-8 + x, -6)
					_fx.draw_colored_polygon(PackedVector2Array([b, b + Vector2(2, 0), b + Vector2(1, -3)]), Color("#9aa2aa"))
		"catapult":
			for k: int in range(int(up["catapult"])):
				_fx.draw_rect(Rect2(gp + Vector2(-6 + k * 4, 5), Vector2(3, 2)), Color("#8f969e"))


## A building sprite on cell c; big machines (scale 2) spill over the
## cells round them, standing on their own.
func _building(k: int, c: Vector2i, scale: int = 1) -> void:
	_building_at(k, Vector2(c), scale)


## A building sprite centred on a point in tile coordinates (the middle of a
## multi-tile footprint).
func _building_at(k: int, mid: Vector2, scale: int = 1) -> void:
	var sz := 20.0 * scale
	var at := mid * TILE + Vector2(8, 8) - Vector2(sz / 2.0, sz / 2.0 + 2.0 * scale)
	_fx.draw_texture_rect_region(_buildings, Rect2(at, Vector2(sz, sz)), BuildingAtlas.region(k))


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
		if Sim.VITAL.has(kind):
			_draw_vital(c, kind)
		if kind == "generator":
			_building(BuildingAtlas.GENERATOR, c, 2)
			# A puff of exhaust now and then.
			var ph := fmod(map.time * 0.7 + c.x * 0.37, 1.0)
			_fx.draw_circle(gp + Vector2(10, -26 - ph * 10.0), 2.0 + ph * 3.0, Color(0.4, 0.4, 0.4, 0.4 * (1.0 - ph)))
		if Sim.POWER_USE.has(kind) and not sim.is_powered(c):
			_fx.draw_string(ThemeDB.fallback_font, gp + Vector2(-3, -9), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#ff5a3a"))
		if sim.manned.has(c) and kind != "catapult":   # catapult crews are drawn with the catapult
			# The gunner, at their post beside it, with their name.
			var busy := sim.phase == "night"
			_person(gp + Vector2(9, 3), {"suit": Color("#6b7a3a"), "hair": _hair(String(sim.manned[c])), "rifle": false}, busy, String(sim.manned[c]))
		_draw_upgrade_look(kind, c, gp)
	_draw_inspector()
	# The defence the swarm remembers and is coming for: a red reticle.
	if sim.structures.has(sim.marked):
		var mk := sim.center_of(sim.marked) * TILE + Vector2(8, 8)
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
		# A squad changing its plan: an arrow from where it failed to where
		# it's going now, for a few seconds.
		for m: Dictionary in sim.hive.log:
			var age: float = sim._night_time - float(m["t"])
			var to: Vector2i = m["to"]
			var scouting: bool = m["what"] == "scout"
			if (m["what"] != "pivot" and not scouting) or age > 3.0 or to.x < 0:
				continue
			var fade := 1.0 - age / 3.0
			var a := Vector2(m["cell"]) * TILE + Vector2(8, 8)
			var b := Vector2(to) * TILE + Vector2(8, 8)
			var tip := a.lerp(b, minf(1.0, 0.35 + age * 0.4))
			# Scouts: a thin pale arrow; the strike: a thick orange one.
			var col := Color(1.0, 0.9, 0.6, 0.7 * fade) if scouting else Color(1.0, 0.55, 0.2, 0.85 * fade)
			_fx.draw_line(a, tip, col, 1.5 if scouting else 3.0)
			var dir := (b - a).normalized()
			_fx.draw_colored_polygon(PackedVector2Array([tip + dir * 9.0, tip - dir * 3.0 + dir.orthogonal() * 7.0, tip - dir * 3.0 - dir.orthogonal() * 7.0]), col)
	# Caches and stranded survivors, by day and night.
	for cache: Dictionary in sim.caches:
		var cp := Vector2(cache["cell"]) * TILE + Vector2(8, 8)
		_fx.draw_rect(Rect2(cp - Vector2(5, 4), Vector2(10, 8)), INK)
		_fx.draw_rect(Rect2(cp - Vector2(4, 3), Vector2(8, 6)), Color("#b08850"))
		_fx.draw_line(cp - Vector2(4, 0), cp + Vector2(4, 0), Color("#7a5a30"))
		if sim.phase == "day":
			_fx.draw_string(ThemeDB.fallback_font, cp + Vector2(7, -3), "%d" % int(cache["scrap"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("#ffe0a0"))
	_draw_sites()
	for c: Vector2i in sim.stranded:
		var sp := Vector2(c) * TILE + Vector2(8, 8)
		var wave := sin(map.time * 6.0) * 2.0
		_fx.draw_circle(sp, 9.0 + wave, Color(0.35, 0.65, 0.95, 0.25))
		_person(sp, {"suit": Color("#7a8a9a"), "hair": Color("#8a6a3a"), "wave": fmod(map.time, 0.6) < 0.3, "rifle": false}, false, "")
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
		_building_at(BuildingAtlas.CATAPULT, cat["pos"], 2)
		var aim: float = cat.get("aim", -PI / 2.0)
		var arm_len := 8.0 + 14.0 * float(cat["arm"])
		var arm_dir := Vector2.from_angle(aim + PI * (1.0 - float(cat["arm"])) * 0.6)
		_fx.draw_line(p, p + arm_dir * arm_len, INK, 6.0)
		_fx.draw_line(p, p + arm_dir * (arm_len - 1.5), Color("#b0844f"), 3.5)
		_fx.draw_line(p + arm_dir.orthogonal() * 1.0, p + arm_dir.orthogonal() * 1.0 + arm_dir * (arm_len - 2.0), Color("#d0a46a"), 1.0)
		if float(cat["cooldown"]) < 0.8:
			_fx.draw_circle(p - arm_dir * 6.0, 4.5, INK)
			_fx.draw_circle(p - arm_dir * 6.0, 3.4, Color("#8f8a82"))
			_fx.draw_circle(p - arm_dir * 6.0 + Vector2(-1, -1), 1.2, Color("#b8b2a8"))
		var cc: Vector2i = cat["cell"]
		if sim.manned.has(cc):
			# The crew stands just off the frame, on the side away from where it last threw.
			var side := 1.0 if cos(aim) <= 0.0 else -1.0
			_person(p + Vector2(side * 22.0, 8.0), {"suit": Color("#6b7a3a"), "hair": _hair(String(sim.manned[cc])), "rifle": false},
				sim.phase == "night", String(sim.manned[cc]))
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
		if bl.has("roar"):
			for w: int in range(3):
				_fx.draw_arc(p, rr * (1.0 - w * 0.15), 0.0, TAU, 64, Color(0.9, 0.2, 0.15, 0.7 * (1.0 - f)), 2.0)
			continue
		_fx.draw_circle(p, rr, Color(0.75, 0.7, 0.62, 0.45 * (1.0 - f)))
		_fx.draw_arc(p, rr, 0.0, TAU, 32, Color(0.95, 0.9, 0.8, 0.8 * (1.0 - f)), 2.0)
	for c: Vector2i in sim.structures:
		var st: Dictionary = sim.structures[c]
		if float(st["hp"]) < float(st["max_hp"]):
			var hb := sim.center_of(c) * TILE + Vector2(1, -5 - 8.0 * (Sim.footprint(String(st["kind"])).y - 1))
			_fx.draw_rect(Rect2(hb - Vector2(1, 1), Vector2(16, 4)), INK)
			_fx.draw_rect(Rect2(hb, Vector2(14.0 * float(st["hp"]) / float(st["max_hp"]), 2)), Color("#d9643a"))
	if sim.phase == "night":
		for i: int in range(sim.n):
			if sim.boss[i]:
				var wp := sim.pos[i] * TILE + Vector2(8, -34)
				_fx.draw_rect(Rect2(wp - Vector2(13, 1), Vector2(26, 5)), INK)
				_fx.draw_rect(Rect2(wp - Vector2(12, 0), Vector2(24.0 * sim.hp[i] / Sim.WARLORD_HP, 3)), Color("#d9643a"))
				_fx.draw_arc(sim.pos[i] * TILE + Vector2(8, 8), Sim.WARLORD_RALLY * TILE, 0.0, TAU, 64, Color(0.85, 0.2, 0.15, 0.35), 1.0)
	_draw_flares()
	_draw_ability_anims()
	# The keeper: a pawn in blue with a ring so you can always find them.
	var kp: Vector2 = sim.keeper["pos"] * TILE + Vector2(8, 8)
	if sim.keeper_down > 0.0:
		kp = Vector2(-1000, -1000)
	elif sim.keeper_hp < sim.keeper_max_hp():
		_fx.draw_rect(Rect2(kp + Vector2(-8, -12), Vector2(16, 3)), INK)
		_fx.draw_rect(Rect2(kp + Vector2(-7, -11), Vector2(14.0 * sim.keeper_hp / sim.keeper_max_hp(), 1)), Color("#5fd35f"))
	_fx.draw_arc(kp + Vector2(0, 6), 7.0, 0.0, TAU, 24, Color("#3f74d8", 0.8), 1.0)
	if sim.structures.has(sim.keeper_post):
		var pp := sim.center_of(sim.keeper_post) * TILE + Vector2(8, 8)
		var on := sim.keeper_mans(sim.keeper_post)
		_fx.draw_arc(pp, 10.0 + 8.0 * (Sim.footprint(String(sim.structures[sim.keeper_post]["kind"])).x - 1), 0.0, TAU, 24, Color("#7fb4ff", 0.9 if on else 0.4), 1.0)
	if kp.x > -500.0:
		var up: Dictionary = sim.upgrades
		var walking := not sim._keeper_path.is_empty()
		_person(kp, {"suit": Color("#3f74d8"), "hair": Color("#2c2018"), "gun": up["k_gun"], "armour": up["k_armour"],
			"speed": up["k_speed"], "morale": up["k_morale"]}, walking, "")
	for f: Dictionary in sim._tracers:
		_fx.draw_line(f["a"] * TILE + Vector2(8, 6), f["b"] * TILE + Vector2(8, 6), f["color"], 1.0)
	if sim.phase == "day":
		# Where tonight's horde comes from, and how many.
		var per_point := Sim.wave_size(sim.night) / sim.spawn_points.size()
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
					ok = sim.occupied(_hover) or sim.mines.has(_hover)
					var bk := sim.bridge_at(_hover)
					if bk >= 0 and not sim.bridge_is_blown(bk):
						ok = sim.scrap >= Sim.BRIDGE_BLOW_COST
						_fx.draw_string(ThemeDB.fallback_font, Vector2(_hover) * TILE + Vector2(16, -2), "blow bridge: %d" % Sim.BRIDGE_BLOW_COST,
							HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)
				"repair":
					ok = sim.repair_cost(sim.anchor_of(_hover)) > 0 and sim.scrap >= sim.repair_cost(sim.anchor_of(_hover))
					var rk := sim.bridge_at(_hover)
					if rk >= 0 and sim.bridge_is_blown(rk):
						ok = sim.phase == "day" and sim.scrap >= Sim.BRIDGE_REBUILD_COST
						_fx.draw_string(ThemeDB.fallback_font, Vector2(_hover) * TILE + Vector2(16, -2), "rebuild bridge: %d" % Sim.BRIDGE_REBUILD_COST,
							HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)
				"crew":
					var ha := sim.anchor_of(_hover)
					ok = (sim.structures.has(ha) and sim.structures[ha]["kind"] in ["turret", "mg", "catapult"] and (sim.manned.has(ha) or sim.crew_free() > 0)) or (_site_kind(_hover) != "" and sim.crew_free() > 0)
					var sk := _site_kind(_hover)
					if sk != "" and sim.phase == "day":
						_fx.draw_string(ThemeDB.fallback_font, Vector2(_hover) * TILE + Vector2(16, -2), "send crew: %d%% risk" % roundi(sim.expedition_risk(sk, _hover) * 100.0),
							HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)
				_:
					ok = sim.can_place(tool, _hover)
			if tool == "repair" and sim.repair_cost(sim.anchor_of(_hover)) > 0:
				_fx.draw_string(ThemeDB.fallback_font, Vector2(_hover) * TILE + Vector2(16, -2), "%d" % sim.repair_cost(sim.anchor_of(_hover)),
					HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)
			if tool == "light" and ok:
				_fx.draw_arc(Vector2(_hover) * TILE + Vector2(8, 8), sim.light_radius() * TILE, 0.0, TAU, 48, Color(1, 1, 0.7, 0.4), 1.0)
			if Sim.FOOTPRINT.has(tool):
				# A big building: outline its whole footprint.
				r = Rect2(Vector2(_hover) * TILE, Vector2(Sim.footprint(tool)) * TILE)
			_fx.draw_rect(r, Color(1, 1, 1, 0.8) if ok else Color(1, 0.3, 0.2, 0.8), false, 1.0)
			if (tool == "turret" or tool == "catapult" or tool == "mg") and ok:
				_fx.draw_arc(r.get_center(), float(Sim.BUILD[tool]["range"]) * TILE, 0.0, TAU, 96, Color(1, 1, 1, 0.3), 1.0)
			if tool == "catapult" and ok:
				_fx.draw_arc(r.get_center(), float(Sim.BUILD["catapult"]["min_range"]) * TILE, 0.0, TAU, 32, Color(1, 0.4, 0.3, 0.4), 1.0)


# --- UI ----------------------------------------------------------------------------

func _build_ui() -> void:
	hud = GameHud.new(self)
	add_child(hud)


func _show_overlay(bbcode: String) -> void:
	hud.show_overlay(bbcode)


func _refresh_ui() -> void:
	var day := sim.phase == "day"
	var cm := map as ColonyMapScript
	if cm != null and cm.show_grid != day:
		cm.show_grid = day
		cm.queue_redraw()
	hud.refresh()


func _say(text: String) -> void:
	hud.say(text)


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
			if sim.crew == 0:
				_say("No crew yet: rescue survivors (blue).")
			elif sim.occupied(c):
				if not sim.toggle_crew(c):
					_say("Everyone's busy.")
			elif not sim.send_crew(c) and sim.crew_free() <= 0:
				_say("Everyone's busy.")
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
	return Vector2i((mouse_world() / TILE).floor())


func _unhandled_input(event: InputEvent) -> void:
	if hud.title_screen.visible:
		return
	if hud.menu.visible:
		var k := event as InputEventKey
		if k != null and k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
			hud.toggle_menu()
		return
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
			sim.keeper_post = Vector2i(-1, -1)
			if sim.occupied(c) and sim.structures[sim.anchor_of(c)]["kind"] in ["turret", "mg", "catapult"]:
				# Man it: walk to the free cell beside it nearest the keeper.
				c = sim.anchor_of(c)
				var best := sim.post_spot(c, from)
				if best.x >= 0:
					sim._keeper_path = sim.grid.find_path(from, best)
					sim.keeper_post = c
					_say("Keeper to the %s: it fires faster while they're there." % ("catapult" if sim.structures[c]["kind"] == "catapult" else "gun"))
			elif sim.grid.in_bounds(c) and sim.grid.is_passable(c):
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
					_say("Needs %d scrap." % Sim.BRIDGE_BLOW_COST)
		KEY_ESCAPE:
			hud.toggle_menu()
		KEY_F12:
			_screenshot()
		KEY_F9:
			_hive_view.call("toggle")
		KEY_F11:
			var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
		KEY_H, KEY_F1:
			hud.toggle_help()
		KEY_L:
			hud.toggle_log()
		KEY_EQUAL, KEY_KP_ADD:
			_set_zoom(_zoom_index + 1)
		KEY_MINUS, KEY_KP_SUBTRACT:
			_set_zoom(_zoom_index - 1)


## Camera pan speed with the keys, in screen pixels a second.
const PAN_SPEED := 300.0
## Holding Shift multiplies the pan speed by this.
const PAN_FAST := 3.0


## How fast the keys pan the camera, Shift held or not.
static func pan_speed(fast: bool) -> float:
	return PAN_SPEED * (PAN_FAST if fast else 1.0)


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
		camera.position += dir.normalized() * pan_speed(Input.is_key_pressed(KEY_SHIFT)) * delta / camera.zoom.x


func _set_zoom(index: int) -> void:
	_zoom_index = clampi(index, 0, ZOOM_LEVELS.size() - 1)
	camera.zoom = Vector2.ONE * ZOOM_LEVELS[_zoom_index]


## F12: saves what's on screen as a PNG in the Pictures folder (desktop) or
## downloads it (web).
func _screenshot() -> void:
	var img := get_viewport().get_texture().get_image()
	var name := "Graywell-%s.png" % Time.get_datetime_string_from_system().replace(":", "-")
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(img.save_png_to_buffer(), name, "image/png")
	else:
		var path := OS.get_system_dir(OS.SYSTEM_DIR_PICTURES).path_join(name)
		img.save_png(path)
		_say("Screenshot saved: %s" % path)


const VITAL_COLORS := {"hospital": Color("#d9a07a"), "power_plant": Color("#d8b84a"),
	"foundry": Color("#a8845c"), "water_tower": Color("#8fb0c4")}


## One of the city's last blocks: a big roofed building, its name, its health.
func _draw_vital(c: Vector2i, kind: String) -> void:
	var size := Vector2(Sim.footprint(kind)) * TILE
	var r := Rect2(Vector2(c) * TILE, size)
	var col: Color = VITAL_COLORS[kind]
	_fx.draw_rect(Rect2(r.position + Vector2(0, size.y), Vector2(size.x, 4)), Color(0, 0, 0, 0.18))
	_fx.draw_rect(r, INK)
	_fx.draw_rect(r.grow(-2), col.darkened(0.25))
	_fx.draw_rect(Rect2(r.position + Vector2(4, 4), Vector2(size.x - 8, size.y * 0.5 - 4)), col)
	match kind:
		"hospital":
			var m := r.get_center()
			_fx.draw_rect(Rect2(m - Vector2(3, 10), Vector2(6, 20)), Color("#e8e4dc"))
			_fx.draw_rect(Rect2(m - Vector2(10, 3), Vector2(20, 6)), Color("#e8e4dc"))
			_fx.draw_rect(Rect2(m - Vector2(2, 9), Vector2(4, 18)), Color("#c0443a"))
			_fx.draw_rect(Rect2(m - Vector2(9, 2), Vector2(18, 4)), Color("#c0443a"))
		"power_plant":
			for k: int in range(2):
				var sp := r.position + Vector2(16 + k * 24, 14)
				_fx.draw_circle(sp, 8.0, INK)
				_fx.draw_circle(sp, 6.0, Color("#6c7177"))
				if sim.phase == "night":
					var ph := fmod(map.time * 0.6 + k * 0.5, 1.0)
					_fx.draw_circle(sp + Vector2(0, -8 - ph * 14.0), 3.0 + ph * 4.0, Color(0.5, 0.5, 0.5, 0.4 * (1.0 - ph)))
			_fx.draw_string(ThemeDB.fallback_font, r.get_center() + Vector2(-4, 14), "⚡", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, PLASMA)
		"foundry":
			_fx.draw_rect(Rect2(r.position + Vector2(size.x - 16, -10), Vector2(10, 18)), INK)
			_fx.draw_rect(Rect2(r.position + Vector2(size.x - 14, -8), Vector2(6, 16)), Color("#6c5a48"))
			_fx.draw_rect(Rect2(r.position + Vector2(10, size.y - 18), Vector2(size.x - 20, 8)), Color("#e07a3a", 0.7 + 0.3 * sin(map.time * 3.0)))
		"water_tower":
			var m := r.get_center()
			_fx.draw_circle(m, size.x * 0.38, INK)
			_fx.draw_circle(m, size.x * 0.33, col)
			_fx.draw_circle(m + Vector2(-3, -3), size.x * 0.12, col.lightened(0.3))
	var name: String = Sim.VITAL[kind]["name"]
	var font := ThemeDB.fallback_font
	var tw := font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
	var tp := Vector2(r.get_center().x - tw / 2, r.position.y - 4)
	_fx.draw_rect(Rect2(tp + Vector2(-3, -9), Vector2(tw + 6, 12)), Color(0.08, 0.08, 0.1, 0.75))
	_fx.draw_string(font, tp, name, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, col.lightened(0.35))
	var st: Dictionary = sim.structures[c]
	var share := float(st["hp"]) / float(st["max_hp"])
	if share < 1.0:
		var bar := Rect2(r.position + Vector2(4, size.y - 6), Vector2(size.x - 8, 4))
		_fx.draw_rect(bar, INK)
		_fx.draw_rect(Rect2(bar.position, Vector2(bar.size.x * share, bar.size.y)), Color("#e0503c") if share < 0.35 else Color("#e0c040"))


## Demo scene for screenshots and trailers: `--demo=5` after `--` on the
## command line, or `?demo=5` in the web build's address. Skips the title,
## builds a fortified base and starts that night.
func _demo_night() -> int:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if OS.has_feature("web"):
		args.append(String(JavaScriptBridge.eval("location.search.replace('?', '--')", true)))
	for a: String in args:
		if a.begins_with("--demo="):
			return int(a.get_slice("=", 1))
	return 0


func _setup_demo(n: int) -> void:
	hud.coach.enabled = false
	hud._finish_title()
	sim.night = n
	sim.scrap = 5000.0
	var b := sim.beacon
	var plan := [["generator", Vector2i(-2, 2)], ["generator", Vector2i(2, 2)],
		["turret", Vector2i(-3, -2)], ["turret", Vector2i(3, -2)], ["turret", Vector2i(-3, 3)], ["turret", Vector2i(3, 3)],
		["mg", Vector2i(0, -4)], ["mg", Vector2i(-5, 0)], ["mg", Vector2i(5, 0)], ["mg", Vector2i(0, 5)],
		["light", Vector2i(-4, -4)], ["light", Vector2i(4, -4)], ["light", Vector2i(-4, 4)], ["light", Vector2i(4, 4)],
		["catapult", Vector2i(-1, -3)], ["catapult", Vector2i(1, 3)]]
	for r in range(7, 9):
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
	sim._start_night()
