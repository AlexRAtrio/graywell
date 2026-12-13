extends Node2D
## Tech spike: a horde of thousands of dot-sized raiders flowing across the
## level to the beacon. One shared flow field steers everyone; a crowd-density
## grid pushes them apart (no pair checks); one MultiMesh draws them all.
## The sim runs at 10 Hz like the game core, time-sliced: each frame updates a
## sixth of the horde, and drawing interpolates between updates.
## Click to set off a scare: raiders near it panic and run, and panic spreads
## to their neighbours. Not game code: it measures what the RTS idea costs.

const SIM_HZ := 10.0
const SLICES := 6              # frames a full update of the horde is spread over
const SPEED := 1.6            # tiles per second
const FLEE_SPEED := 2.4
const BUCKET := 0.5           # spatial hash cell, in tiles
const CROWD := 3              # raiders a bucket holds before they push apart
const PUSH := 0.25            # tiles per second per raider of density difference
const PANIC_SECONDS := 3.0
const SPREAD_CHANCE := 0.02   # per sim step, per panicking raider in the bucket
const COUNTS: Array[int] = [1000, 2500, 5000, 10000, 20000, 40000]
const ZOOM_LEVELS: Array[float] = [0.5, 0.75, 1.0, 1.5, 2.0, 3.0]

var state: GameState
var grid: TileGrid
var board: IsoView
var camera: Camera2D
var count_index := 3

var pos := PackedVector2Array()
var prev := PackedVector2Array()      # position before the last update, for drawing
var bucket_of := PackedInt32Array()
var dens := PackedInt32Array()        # raiders per bucket
var fear := PackedInt32Array()        # panicking raiders per bucket
var _bw := 0
var _slice := 0
var panic := PackedFloat32Array()     # seconds of panic left
var flow := PackedVector2Array()      # per grid index: unit direction to the beacon
var dist := PackedInt32Array()
var spawn_cells: Array[Vector2i] = []
var arrived := 0

var _mm := MultiMesh.new()
var _mmi := MultiMeshInstance2D.new()
var _hud: Label
var _sim_ms := 0.0
var _draw_ms := 0.0
var _paused := false
var _zoom_index := 2
var _dragging := false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	RenderingServer.set_default_clear_color(Palette.BACKGROUND)
	var config := GameConfig.load_files()
	var level := Level.load_file(Level.DEFAULT_PATH)
	state = GameState.create(config, 1, level)
	grid = state.grid
	board = IsoView.new()
	add_child(board)
	board.set_state(state, level)
	board.ai_view = false
	_build_flow()
	_mm.transform_format = MultiMesh.TRANSFORM_2D
	_mm.use_colors = true
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 3)
	_mm.mesh = quad
	_mmi.multimesh = _mm
	add_child(_mmi)
	camera = Camera2D.new()
	add_child(camera)
	camera.make_current()
	camera.position = board.cell_center(state.beacon_cell)
	_set_zoom(_zoom_index)
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(6, 4)
	_hud.add_theme_font_size_override("font_size", 10)
	_hud.add_theme_color_override("font_color", Palette.INK)
	_hud.add_theme_color_override("font_outline_color", Color.BLACK)
	_hud.add_theme_constant_override("outline_size", 3)
	layer.add_child(_hud)
	_reset(COUNTS[count_index])


# --- Flow field ----------------------------------------------------------------

func _build_flow() -> void:
	var n := grid.cell_count()
	dist.resize(n)
	dist.fill(-1)
	flow.resize(n)
	var queue: Array[Vector2i] = [state.beacon_cell]
	dist[grid.index_of(state.beacon_cell)] = 0
	var head := 0
	while head < queue.size():
		var cell := queue[head]
		head += 1
		var d := dist[grid.index_of(cell)]
		for next: Vector2i in grid.steps_from(cell):
			var i := grid.index_of(next)
			if dist[i] < 0:
				dist[i] = d + 1
				queue.append(next)
	for i: int in range(n):
		var cell := grid.cell_at_index(i)
		if dist[i] <= 0:
			flow[i] = Vector2.ZERO
			continue
		var best := cell
		var best_d := dist[i]
		for next: Vector2i in grid.steps_from(cell):
			var nd := dist[grid.index_of(next)]
			if nd >= 0 and nd < best_d:
				best_d = nd
				best = next
		flow[i] = Vector2(best - cell).normalized()
		if grid.is_edge(cell) and dist[i] > 0:
			spawn_cells.append(cell)


# --- Horde ---------------------------------------------------------------------

func _reset(count: int) -> void:
	pos.resize(count)
	prev.resize(count)
	panic.resize(count)
	panic.fill(0.0)
	bucket_of.resize(count)
	_bw = ceili(grid.width / BUCKET) + 2
	dens.resize(_bw * (ceili(grid.height / BUCKET) + 2))
	dens.fill(0)
	fear.resize(dens.size())
	fear.fill(0)
	for i: int in range(count):
		# Spread the first horde over the map so the spike starts busy.
		pos[i] = _random_open_point()
		prev[i] = pos[i]
		bucket_of[i] = _bucket(pos[i])
		dens[bucket_of[i]] += 1
	_slice = 0
	_mm.instance_count = count
	arrived = 0


func _random_open_point() -> Vector2:
	while true:
		var c := Vector2i(_rng.randi_range(0, grid.width - 1), _rng.randi_range(0, grid.height - 1))
		if dist[grid.index_of(c)] > 3:
			return Vector2(c) + Vector2(_rng.randf_range(-0.4, 0.4), _rng.randf_range(-0.4, 0.4))
	return Vector2.ZERO


func _spawn_point() -> Vector2:
	var c: Vector2i = spawn_cells[_rng.randi() % spawn_cells.size()]
	return Vector2(c) + Vector2(_rng.randf_range(-0.4, 0.4), _rng.randf_range(-0.4, 0.4))


func _bucket(p: Vector2) -> int:
	return (int((p.x + 0.5) / BUCKET) + 1) + (int((p.y + 0.5) / BUCKET) + 1) * _bw


## Updates raiders [from, to) by one 10 Hz step. Density is kept up to date
## incrementally as raiders change bucket.
func _step(from: int, to: int, dt: float) -> void:
	var w := grid.width
	var h := grid.height
	var bw := _bw
	for i: int in range(from, to):
		var p := pos[i]
		prev[i] = p
		var cx := clampi(roundi(p.x), 0, w - 1)
		var cy := clampi(roundi(p.y), 0, h - 1)
		var dir := flow[cx + cy * w]
		var speed := SPEED
		var b := bucket_of[i]
		var was_scared := panic[i] > 0.5
		if panic[i] > 0.0:
			panic[i] -= dt
			dir = -dir
			speed = FLEE_SPEED
		elif fear[b] > 0 and _rng.randf() < SPREAD_CHANCE * fear[b]:
			panic[i] = PANIC_SECONDS * 0.8
		var push := Vector2.ZERO
		var d := dens[b]
		if d > CROWD:
			push = Vector2(dens[b - 1] - dens[b + 1], dens[b - bw] - dens[b + bw]) * PUSH
			# Jitter so a packed bucket spreads instead of moving as one block.
			push += Vector2(_rng.randf() - 0.5, _rng.randf() - 0.5) * PUSH * d
		var np := p + dir * speed * dt + push * dt
		# Slide along walls: try both axes, then each alone.
		if not _open(np):
			if _open(Vector2(np.x, p.y)):
				np = Vector2(np.x, p.y)
			elif _open(Vector2(p.x, np.y)):
				np = Vector2(p.x, np.y)
			else:
				np = p
		if panic[i] <= 0.0 and dist[clampi(roundi(np.x), 0, w - 1) + clampi(roundi(np.y), 0, h - 1) * w] == 0:
			arrived += 1
			np = _spawn_point()
			prev[i] = np
		pos[i] = np
		var nb := _bucket(np)
		var scared := panic[i] > 0.5
		if nb != b or scared != was_scared:
			dens[b] -= 1
			dens[nb] += 1
			if was_scared:
				fear[b] -= 1
			if scared:
				fear[nb] += 1
			bucket_of[i] = nb


func _open(p: Vector2) -> bool:
	var c := Vector2i(roundi(p.x), roundi(p.y))
	return grid.in_bounds(c) and grid.is_passable(c)


func _scare(at: Vector2, radius: float) -> void:
	var r2 := radius * radius
	for i: int in range(pos.size()):
		if pos[i].distance_squared_to(at) <= r2:
			if panic[i] <= 0.5:
				fear[bucket_of[i]] += 1
			panic[i] = PANIC_SECONDS


func _upload() -> void:
	var n := pos.size()
	var per := ceili(float(n) / SLICES)
	var buf := PackedFloat32Array()
	buf.resize(n * 12)
	var calm := Color("#3a2a2e")
	var fear := Palette.MOOD_PANIC
	var k := 0
	for i: int in range(n):
		# Raiders in slice s were updated (_slice - s) frames ago.
		var age := posmod(_slice - 1 - floori(float(i) / per), SLICES)
		var p := prev[i].lerp(pos[i], (age + 1.0) / SLICES)
		var sx := (p.x - p.y) * 16.0
		var sy := (p.x + p.y) * 8.0 - 2.0
		var c := fear if panic[i] > 0.0 else calm
		buf[k] = 1.0; buf[k + 1] = 0.0; buf[k + 2] = 0.0; buf[k + 3] = sx
		buf[k + 4] = 0.0; buf[k + 5] = 1.0; buf[k + 6] = 0.0; buf[k + 7] = sy
		buf[k + 8] = c.r; buf[k + 9] = c.g; buf[k + 10] = c.b; buf[k + 11] = 1.0
		k += 12
	_mm.buffer = buf


func _process(delta: float) -> void:
	_pan_with_keys(delta)
	if not _paused:
		var n := pos.size()
		var per := ceili(float(n) / SLICES)
		var t0 := Time.get_ticks_usec()
		_step(mini(_slice * per, n), mini((_slice + 1) * per, n), 1.0 / SIM_HZ)
		_sim_ms = lerpf(_sim_ms, (Time.get_ticks_usec() - t0) / 1000.0, 0.1)
		_slice = (_slice + 1) % SLICES
	var t1 := Time.get_ticks_usec()
	_upload()
	_draw_ms = lerpf(_draw_ms, (Time.get_ticks_usec() - t1) / 1000.0, 0.2)
	board.time += delta
	board.queue_redraw()
	var scared := 0
	for f: int in fear:
		scared += f
	_hud.text = "Horde spike   %d raiders   %d panicking   %d FPS   sim %.1f ms/frame (1/%d of the horde)   draw upload %.1f ms   reached beacon %d\n+/- horde size   click: scare   Space: pause   WASD / right-drag: pan   wheel: zoom   R: reset" % [
		pos.size(), scared, Engine.get_frames_per_second(), _sim_ms, SLICES, _draw_ms, arrived]


# --- Input -----------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button != null:
		if button.pressed and button.button_index == MOUSE_BUTTON_LEFT:
			var local := board.get_local_mouse_position()
			var fx := (local.x / 16.0 + local.y / 8.0) / 2.0
			var fy := (local.y / 8.0 - local.x / 16.0) / 2.0
			_scare(Vector2(fx, fy), 2.5)
		elif button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_UP:
			_set_zoom(_zoom_index + 1)
		elif button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_set_zoom(_zoom_index - 1)
		elif button.button_index == MOUSE_BUTTON_RIGHT or button.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = button.pressed
		return
	var motion := event as InputEventMouseMotion
	if motion != null and _dragging:
		camera.position -= motion.relative / camera.zoom.x
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_EQUAL, KEY_KP_ADD:
			count_index = mini(count_index + 1, COUNTS.size() - 1)
			_reset(COUNTS[count_index])
		KEY_MINUS, KEY_KP_SUBTRACT:
			count_index = maxi(count_index - 1, 0)
			_reset(COUNTS[count_index])
		KEY_SPACE:
			_paused = not _paused
		KEY_R:
			_reset(COUNTS[count_index])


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
		camera.position += dir.normalized() * 260.0 * delta / camera.zoom.x


func _set_zoom(index: int) -> void:
	_zoom_index = clampi(index, 0, ZOOM_LEVELS.size() - 1)
	camera.zoom = Vector2.ONE * ZOOM_LEVELS[_zoom_index]
