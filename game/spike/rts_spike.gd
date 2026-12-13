extends Node2D
## Tech spike v2 for the RTS pivot: a top-down horde of thousands of tiny
## humanoid raiders flowing to the beacon, automatic turrets and the keeper
## shooting into it, and fear spreading through the crowd. Not game code: it
## proves the look and the cost. See docs/design.md, milestone R0.
##
## Horde data lives in packed arrays. One flow field steers everyone; a density
## grid pushes them apart; the 10 Hz sim is spread over SLICES frames and
## drawing interpolates. One MultiMesh draws every raider from one atlas.

const TILE := TopdownMap.TILE
const MAP_W := 96
const MAP_H := 64
const SIM_HZ := 10.0
const SLICES := 6
const SPEED := 1.4            # tiles per second
const FLEE_SPEED := 2.2
const BUCKET := 0.5           # density cell, in tiles
const CROWD := 2
const PUSH := 0.35
# Fear: courage runs 0..1. Shock is fear left in a cell by deaths and scares.
const SHOCK_PER_DEATH := 0.9
const SHOCK_DECAY := 0.80     # per full horde update
const SHOCK_FEAR := 0.9       # courage lost per second per unit of shock
const CONTAGION := 0.10       # courage lost per second per panicking raider in the cell
const RECOVER := 0.05         # courage regained per second
const PANIC_AT := 0.25
const RALLY_AT := 0.6
const COUNTS: Array[int] = [500, 2000, 5000, 10000, 20000, 40000]
const ZOOM_LEVELS: Array[float] = [0.5, 0.75, 1.0, 1.5, 2.0, 3.0]
# Raider types: row in the atlas, spawn weight, fear taken (brutes shrug it off).
const TYPE_ROW := [0, 1, 2, 3]
const TYPE_WEIGHT := [0.86, 0.07, 0.05, 0.02]
const TYPE_FEAR := [1.0, 0.4, 1.2, 0.6]
const TYPE_HP := [1, 3, 1, 2]
# Break or bypass: a structure counts in a raider's path as a detour of
# hp * BREAK_COST tiles, scaled by its type's appetite for breaking things.
# Each type group gets its own flow field. Damage per second when hitting.
const TYPE_FIELD := [0, 1, 0, 0]
const FIELD_BREAK_MULT := [1.0, 0.25]
const TYPE_DPS := [1.0, 4.0, 0.5, 1.0]
const BREAK_COST := 0.4
const WALL_HP := 40.0
const TURRET_HP := 60.0
const REPATH_SECONDS := 1.5

var map: TopdownMap
var grid: TileGrid
var camera: Camera2D
var count_index := 2

var pos := PackedVector2Array()
var prev := PackedVector2Array()
var kind := PackedByteArray()
var hp := PackedByteArray()
var courage := PackedFloat32Array()
var fleeing := PackedByteArray()
var bucket_of := PackedInt32Array()
var dens := PackedInt32Array()
var fear := PackedInt32Array()        # panicking raiders per cell
var shock := PackedFloat32Array()
var flows: Array[PackedVector2Array] = [PackedVector2Array(), PackedVector2Array()]
var dist := PackedInt32Array()        # plain steps to the beacon, ignoring structures
var structures := {}                  # cell -> {kind, hp, max_hp}
var _repath_timer := 0.0
var _repath_dirty := false
## Static neighbour table: 8 slots per cell, -1 where a raider can't step.
## Building never changes it (structures are breakable, so still steppable).
var _nbr := PackedInt32Array()
var _structure_levels := {}           # cell -> HP fifth it had at the last repath
var spawn_cells: Array[Vector2i] = []
var _bw := 0
var _slice := 0

var turrets: Array[Dictionary] = []   # {pos, range, rate, cooldown, target, best}
var keeper := {}
var beacon_hp := 500
var kills := 0
var routs := 0

var _mm := MultiMesh.new()
var _mmi := MultiMeshInstance2D.new()
var _fx: Node2D
var _tracers: Array[Dictionary] = []  # {a, b, t, color}
var _splats: Array[Dictionary] = []   # {p, t}
var _hud: Label
var _sim_ms := 0.0
var _draw_ms := 0.0
var _paused := false
var _zoom_index := 2
var _dragging := false
var _rng := RandomNumberGenerator.new()
var _keeper_path: Array[Vector2i] = []
var _flash := 0.0
var _repath_ms := 0.0


func _ready() -> void:
	RenderingServer.set_default_clear_color(Palette.BACKGROUND)
	_rng.seed = 7
	map = TopdownMap.new()
	add_child(map)
	map.generate(MAP_W, MAP_H, 11)
	grid = map.grid
	map.structures = structures
	_setup_multimesh()
	_fx = Node2D.new()
	_fx.draw.connect(_draw_fx)
	add_child(_fx)
	var b := Vector2(map.beacon)
	for off: Vector2i in [Vector2i(-3, -3), Vector2i(3, -3), Vector2i(-3, 3), Vector2i(3, 3), Vector2i(0, -5), Vector2i(0, 5)]:
		var c := map.beacon + off
		turrets.append({"pos": Vector2(c), "cell": c, "range": 7.0, "rate": 3.0, "cooldown": 0.0, "target": -1, "best": 1e9})
		_add_structure(c, "turret", TURRET_HP)
	_build_flow()
	keeper = {"pos": b + Vector2(1, 2), "range": 8.0, "rate": 4.0, "cooldown": 0.0, "target": -1, "best": 1e9}
	camera = Camera2D.new()
	add_child(camera)
	camera.make_current()
	camera.position = (b + Vector2(0.5, 0.5)) * TILE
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


func _setup_multimesh() -> void:
	_mm.transform_format = MultiMesh.TRANSFORM_2D
	_mm.use_colors = true
	_mm.use_custom_data = true
	var quad := QuadMesh.new()
	quad.size = Vector2(9, -12)  # negative: QuadMesh is Y-up, the canvas is Y-down
	_mm.mesh = quad
	_mmi.multimesh = _mm
	_mmi.texture = load("res://art/horde.png")
	var mat := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
// Atlas of 6 x 4 cells: column = frame, row = raider type. Custom data:
// x = column, y = row, z = 1 to flip horizontally.
void vertex() {
	vec2 uv = UV;
	if (INSTANCE_CUSTOM.z > 0.5) { uv.x = 1.0 - uv.x; }
	UV = (uv + INSTANCE_CUSTOM.xy) / vec2(6.0, 4.0);
}
"""
	mat.shader = shader
	_mmi.material = mat
	add_child(_mmi)


# --- Flow field ----------------------------------------------------------------

## Steps a raider may take from `cell`: open ground, or a structure it could
## break. Diagonals may not cut a corner past a block.
func _steps(cell: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for dir: Vector2i in TileGrid.DIRS:
		var next := cell + dir
		if not _traversable(next):
			continue
		if dir.x != 0 and dir.y != 0:
			if not _traversable(cell + Vector2i(dir.x, 0)) or not _traversable(cell + Vector2i(0, dir.y)):
				continue
		result.append(next)
	return result


func _traversable(c: Vector2i) -> bool:
	return grid.in_bounds(c) and (grid.is_passable(c) or structures.has(c))


func _build_neighbours() -> void:
	var n := grid.cell_count()
	_nbr.resize(n * 8)
	_nbr.fill(-1)
	for i: int in range(n):
		var cell := grid.cell_at_index(i)
		if not _traversable(cell):
			continue
		var k := 0
		for next: Vector2i in _steps(cell):
			_nbr[i * 8 + k] = grid.index_of(next)
			k += 1


## Rebuilds the flow fields with Dijkstra from the beacon. Open ground costs 1
## a step; a structure costs its remaining HP as a detour, so a raider walks
## round a strong wall but breaks a weak one, and brutes break sooner.
func _build_flow() -> void:
	var n := grid.cell_count()
	if _nbr.size() != n * 8:
		_build_neighbours()
		# Plain distance (structures ignored) for spawning and turret checks.
		dist.resize(n)
		dist.fill(-1)
		var queue := PackedInt32Array([grid.index_of(map.beacon)])
		dist[queue[0]] = 0
		var head := 0
		while head < queue.size():
			var i := queue[head]
			head += 1
			for k: int in range(8):
				var j := _nbr[i * 8 + k]
				if j >= 0 and dist[j] < 0:
					dist[j] = dist[i] + 1
					queue.append(j)
		spawn_cells.clear()
		for i: int in range(n):
			var c := grid.cell_at_index(i)
			if dist[i] > 0 and grid.is_edge(c) and grid.is_passable(c):
				spawn_cells.append(c)
	for f: int in range(flows.size()):
		var enter := PackedFloat32Array()
		enter.resize(n)
		enter.fill(1.0)
		for c: Vector2i in structures:
			enter[grid.index_of(c)] = 1.0 + float(structures[c]["hp"]) * BREAK_COST * FIELD_BREAK_MULT[f]
		var cost := _dijkstra(enter)
		var field := PackedVector2Array()
		field.resize(n)
		var w := grid.width
		for i: int in range(n):
			if cost[i] <= 0.0 or cost[i] == INF:
				continue
			# The step that minimises (price of stepping in + cost from there).
			var best := -1
			var best_c := INF
			for k: int in range(8):
				var j := _nbr[i * 8 + k]
				if j >= 0 and cost[j] + enter[j] < best_c:
					best_c = cost[j] + enter[j]
					best = j
			if best >= 0:
				field[i] = Vector2(best % w - i % w, best / w - i / w).normalized()
		flows[f] = field
	_repath_dirty = false
	_structure_levels.clear()
	for c: Vector2i in structures:
		_structure_levels[c] = _hp_level(c)


func _hp_level(c: Vector2i) -> int:
	return ceili(5.0 * float(structures[c]["hp"]) / float(structures[c]["max_hp"]))


## True when some structure has lost a fifth of its HP since the last repath.
func _fields_stale() -> bool:
	for c: Vector2i in structures:
		if _hp_level(c) != int(_structure_levels.get(c, -1)):
			return true
	return false


## Cost to the beacon from every cell; cost[x] is what a raider standing on x
## still has to pay, `enter` the price of stepping onto each cell.
func _dijkstra(enter: PackedFloat32Array) -> PackedFloat32Array:
	var n := grid.cell_count()
	var cost := PackedFloat32Array()
	cost.resize(n)
	cost.fill(INF)
	var hc := PackedFloat32Array()
	var hi := PackedInt32Array()
	var start := grid.index_of(map.beacon)
	cost[start] = 0.0
	hc.append(0.0)
	hi.append(start)
	while hc.size() > 0:
		var c0 := hc[0]
		var i0 := hi[0]
		var last := hc.size() - 1
		hc[0] = hc[last]
		hi[0] = hi[last]
		hc.resize(last)
		hi.resize(last)
		var k := 0
		while true:
			var l := 2 * k + 1
			if l >= last:
				break
			var m := l
			if l + 1 < last and hc[l + 1] < hc[l]:
				m = l + 1
			if hc[m] >= hc[k]:
				break
			var tc := hc[k]; hc[k] = hc[m]; hc[m] = tc
			var ti := hi[k]; hi[k] = hi[m]; hi[m] = ti
			k = m
		if c0 > cost[i0]:
			continue
		# A raider on a neighbour pays enter[i0] to step here.
		var nc := c0 + enter[i0]
		for s8: int in range(8):
			var ni := _nbr[i0 * 8 + s8]
			if ni < 0 or nc >= cost[ni]:
				continue
			cost[ni] = nc
			hc.append(nc)
			hi.append(ni)
			var j := hc.size() - 1
			while j > 0:
				var parent := (j - 1) / 2
				if hc[parent] <= hc[j]:
					break
				var tc := hc[j]; hc[j] = hc[parent]; hc[parent] = tc
				var ti := hi[j]; hi[j] = hi[parent]; hi[parent] = ti
				j = parent
	return cost


# --- Structures ----------------------------------------------------------------

func _add_structure(c: Vector2i, kind_name: String, max_hp: float) -> void:
	grid.set_terrain(c, TileGrid.Terrain.WALL)
	structures[c] = {"kind": kind_name, "hp": max_hp, "max_hp": max_hp}


func _remove_structure(c: Vector2i) -> void:
	structures.erase(c)
	grid.set_terrain(c, TileGrid.Terrain.OPEN)
	for t: Dictionary in turrets.duplicate():
		if t["cell"] == c:
			turrets.erase(t)
	_repath_dirty = true
	map.queue_redraw()


func _damage_structure(c: Vector2i, amount: float) -> void:
	var st: Dictionary = structures[c]
	st["hp"] = float(st["hp"]) - amount
	if float(st["hp"]) <= 0.0:
		_splats.append({"p": Vector2(c), "t": 3.0})
		_remove_structure(c)


# --- Horde ---------------------------------------------------------------------

func _reset(count: int) -> void:
	pos.resize(count)
	prev.resize(count)
	courage.resize(count)
	bucket_of.resize(count)
	kind.resize(count)
	hp.resize(count)
	fleeing.resize(count)
	fleeing.fill(0)
	_bw = ceili(MAP_W / BUCKET) + 2
	var cells := _bw * (ceili(MAP_H / BUCKET) + 2)
	dens.resize(cells)
	dens.fill(0)
	fear.resize(cells)
	fear.fill(0)
	shock.resize(cells)
	shock.fill(0.0)
	for i: int in range(count):
		_spawn(i, _random_far_point())
		dens[bucket_of[i]] += 1
	_mm.instance_count = count
	_slice = 0
	kills = 0
	routs = 0


func _spawn(i: int, at: Vector2) -> void:
	var roll := _rng.randf()
	var t := 0
	var acc := 0.0
	for j: int in range(TYPE_WEIGHT.size()):
		acc += TYPE_WEIGHT[j]
		if roll <= acc:
			t = j
			break
	kind[i] = t
	hp[i] = TYPE_HP[t]
	courage[i] = _rng.randf_range(0.7, 1.0)
	fleeing[i] = 0
	pos[i] = at
	prev[i] = at
	bucket_of[i] = _bucket(at)


func _random_far_point() -> Vector2:
	while true:
		var c := Vector2i(_rng.randi_range(0, MAP_W - 1), _rng.randi_range(0, MAP_H - 1))
		if dist[grid.index_of(c)] > 14 and grid.is_passable(c):
			return Vector2(c) + Vector2(_rng.randf_range(-0.4, 0.4), _rng.randf_range(-0.4, 0.4))
	return Vector2.ZERO


func _edge_point() -> Vector2:
	var c: Vector2i = spawn_cells[_rng.randi() % spawn_cells.size()]
	return Vector2(c) + Vector2(_rng.randf_range(-0.4, 0.4), _rng.randf_range(-0.4, 0.4))


func _bucket(p: Vector2) -> int:
	return (int((p.x + 0.5) / BUCKET) + 1) + (int((p.y + 0.5) / BUCKET) + 1) * _bw


## Moves a raider to a new spot, keeping the density grids right.
func _relocate(i: int, np: Vector2) -> void:
	var b := bucket_of[i]
	var nb := _bucket(np)
	pos[i] = np
	if nb != b:
		dens[b] -= 1
		dens[nb] += 1
		if fleeing[i]:
			fear[b] -= 1
			fear[nb] += 1
		bucket_of[i] = nb


func _set_fleeing(i: int, value: bool) -> void:
	if bool(fleeing[i]) == value:
		return
	fleeing[i] = 1 if value else 0
	fear[bucket_of[i]] += 1 if value else -1


## One 10 Hz step for raiders [from, to). Also lets every shooter note the
## closest raider it saw, so targeting needs no extra pass over the horde.
func _step(from: int, to: int, dt: float) -> void:
	var w := MAP_W
	var bw := _bw
	var kp: Vector2 = keeper["pos"]
	var kr2: float = float(keeper["range"]) ** 2
	for i: int in range(from, to):
		var p := pos[i]
		prev[i] = p
		var b := bucket_of[i]
		var t := kind[i]
		# Fear.
		var c := courage[i]
		c -= (shock[b] * SHOCK_FEAR + fear[b] * CONTAGION) * TYPE_FEAR[t] * dt
		c = minf(1.0, c + RECOVER * dt)
		courage[i] = maxf(0.0, c)
		if not fleeing[i] and c < PANIC_AT:
			_set_fleeing(i, true)
		elif fleeing[i] and c > RALLY_AT:
			_set_fleeing(i, false)
		# Movement.
		var cx := clampi(roundi(p.x), 0, w - 1)
		var cy := clampi(roundi(p.y), 0, MAP_H - 1)
		var dir: Vector2 = flows[TYPE_FIELD[t]][cx + cy * w]
		var speed := SPEED
		if fleeing[i]:
			dir = -dir
			speed = FLEE_SPEED
		elif dir != Vector2.ZERO:
			# The field says go through a structure: hit it when close enough.
			var ahead := Vector2i(cx, cy) + Vector2i(dir.round())
			if structures.has(ahead) and p.distance_squared_to(Vector2(ahead)) < 1.0:
				_damage_structure(ahead, TYPE_DPS[t] * dt)
				speed = 0.0
		var push := Vector2.ZERO
		var d := dens[b]
		if d > CROWD:
			push = Vector2(dens[b - 1] - dens[b + 1], dens[b - bw] - dens[b + bw]) * PUSH
			push += Vector2(_rng.randf() - 0.5, _rng.randf() - 0.5) * PUSH * d
		var np := p + dir * speed * dt + push * dt
		if not _open(np):
			if _open(Vector2(np.x, p.y)):
				np = Vector2(np.x, p.y)
			elif _open(Vector2(p.x, np.y)):
				np = Vector2(p.x, np.y)
			else:
				np = p
		var ncx := clampi(roundi(np.x), 0, w - 1)
		var ncy := clampi(roundi(np.y), 0, MAP_H - 1)
		if not fleeing[i] and Vector2i(ncx, ncy) == map.beacon:
			beacon_hp -= 1
			_respawn(i)
			continue
		if fleeing[i] and grid.is_edge(Vector2i(ncx, ncy)):
			routs += 1
			_respawn(i)
			continue
		_relocate(i, np)
		# Shooters note the closest raider they saw (turrets sit near the beacon).
		if dist[ncx + ncy * w] >= 0 and dist[ncx + ncy * w] <= 14:
			for s: Dictionary in turrets:
				var dd: float = np.distance_squared_to(s["pos"])
				if dd <= 49.0 and dd < float(s["best"]):
					s["best"] = dd
					s["target"] = i
		var kd := np.distance_squared_to(kp)
		if kd <= kr2 and kd < float(keeper["best"]):
			keeper["best"] = kd
			keeper["target"] = i


func _respawn(i: int) -> void:
	_set_fleeing(i, false)
	var at := _edge_point()
	var b := bucket_of[i]
	_spawn(i, at)
	dens[b] -= 1
	dens[bucket_of[i]] += 1


func _open(p: Vector2) -> bool:
	var c := Vector2i(roundi(p.x), roundi(p.y))
	return grid.in_bounds(c) and grid.is_passable(c)


func _shoot(s: Dictionary, delta: float, color: Color) -> void:
	s["cooldown"] = float(s["cooldown"]) - delta
	if float(s["cooldown"]) > 0.0:
		return
	var i: int = s["target"]
	var r: float = s["range"]
	if i < 0 or i >= pos.size() or pos[i].distance_to(s["pos"]) > r:
		s["target"] = -1
		s["best"] = 1e9
		return
	s["cooldown"] = 1.0 / float(s["rate"])
	_tracers.append({"a": s["pos"], "b": pos[i], "t": 0.08, "color": color})
	hp[i] -= 1
	if hp[i] == 0:
		_kill(i)
	s["target"] = -1
	s["best"] = 1e9


func _kill(i: int) -> void:
	kills += 1
	var b := bucket_of[i]
	_splats.append({"p": pos[i], "t": 6.0})
	# Shock in the cell and its neighbours: this is what makes crowds break.
	for dy: int in [-1, 0, 1]:
		for dx: int in [-1, 0, 1]:
			var nb := b + dx + dy * _bw
			if nb >= 0 and nb < shock.size():
				shock[nb] += SHOCK_PER_DEATH * (1.0 if dx == 0 and dy == 0 else 0.5)
	_respawn(i)


func _scare(at: Vector2, radius: float) -> void:
	var steps := ceili(radius / BUCKET)
	for iy: int in range(-steps, steps + 1):
		for ix: int in range(-steps, steps + 1):
			var off := Vector2(ix, iy) * BUCKET
			if off.length_squared() <= radius * radius:
				var b := _bucket(at + off)
				if b >= 0 and b < shock.size():
					shock[b] += 3.0


# --- Building ------------------------------------------------------------------

## Shift-click: put down or take away a wall. The flow fields are rebuilt,
## so the horde reroutes at once. Sealing the beacon off is allowed: then the
## horde picks the weakest point and breaks through.
func _toggle_wall(c: Vector2i) -> void:
	if not grid.in_bounds(c) or TileGrid.distance(c, map.beacon) <= 1:
		return
	if structures.has(c) and structures[c]["kind"] == "wall":
		_remove_structure(c)
	elif grid.get_terrain(c) == TileGrid.Terrain.OPEN:
		_add_structure(c, "wall", WALL_HP)
		_repath_dirty = true
	else:
		return
	_build_flow()
	map.queue_redraw()


# --- Keeper --------------------------------------------------------------------

func _move_keeper(delta: float) -> void:
	if _keeper_path.is_empty():
		return
	var target := Vector2(_keeper_path[0])
	var p: Vector2 = keeper["pos"]
	var step := 3.0 * delta
	if p.distance_to(target) <= step:
		keeper["pos"] = target
		_keeper_path.pop_front()
	else:
		keeper["pos"] = p + (target - p).normalized() * step


# --- Frame ---------------------------------------------------------------------

func _process(delta: float) -> void:
	_pan_with_keys(delta)
	map.time += delta
	if not _paused:
		var n := pos.size()
		var per := ceili(float(n) / SLICES)
		var t0 := Time.get_ticks_usec()
		_step(mini(_slice * per, n), mini((_slice + 1) * per, n), 1.0 / SIM_HZ)
		_slice = (_slice + 1) % SLICES
		if _slice == 0:
			for k: int in range(shock.size()):
				shock[k] *= SHOCK_DECAY
		_sim_ms = lerpf(_sim_ms, (Time.get_ticks_usec() - t0) / 1000.0, 0.1)
		_repath_timer -= delta
		if _repath_timer <= 0.0 and (_repath_dirty or _fields_stale()):
			# Damage changes what's worth breaking: refresh the fields now and then.
			_repath_timer = REPATH_SECONDS
			var t2 := Time.get_ticks_usec()
			_build_flow()
			_repath_ms = (Time.get_ticks_usec() - t2) / 1000.0
			map.queue_redraw()
		elif _repath_dirty:
			_build_flow()
		for s: Dictionary in turrets:
			_shoot(s, delta, Color("#ffe27a"))
		_shoot(keeper, delta, Color("#9fd0ff"))
		_move_keeper(delta)
		for f: Dictionary in _tracers:
			f["t"] = float(f["t"]) - delta
		_tracers = _tracers.filter(func(f: Dictionary) -> bool: return float(f["t"]) > 0.0)
		for f: Dictionary in _splats:
			f["t"] = float(f["t"]) - delta
		_splats = _splats.filter(func(f: Dictionary) -> bool: return float(f["t"]) > 0.0)
	var t1 := Time.get_ticks_usec()
	_upload()
	_draw_ms = lerpf(_draw_ms, (Time.get_ticks_usec() - t1) / 1000.0, 0.1)
	_fx.queue_redraw()
	var scared := 0
	for f: int in fear:
		scared += f
	_hud.text = "RTS spike   %d raiders   %d panicking   kills %d   routs %d   beacon %d   %d FPS   sim %.1f ms   draw %.1f ms   repath %.0f ms\n+/- horde size   right-click: move keeper   shift-click: wall   left-click: scare   Space: pause   WASD / middle-drag: pan   wheel: zoom   R: reset" % [
		pos.size(), scared, kills, routs, beacon_hp, Engine.get_frames_per_second(), _sim_ms, _draw_ms, _repath_ms]


func _upload() -> void:
	var n := pos.size()
	var per := ceili(float(n) / SLICES)
	var buf := PackedFloat32Array()
	buf.resize(n * 16)
	var frame := int(map.time * 6.0)
	var k := 0
	for i: int in range(n):
		var age := posmod(_slice - 1 - floori(float(i) / per), SLICES)
		var a := prev[i]
		var p := a.lerp(pos[i], (age + 1.0) / SLICES)
		var sx := p.x * TILE + 8.0
		var sy := p.y * TILE + 2.0
		var scared := fleeing[i] == 1
		var col := float((frame + i) % 2 + 4) if scared else float((frame + i) % 4)
		var tint := 1.0 if not scared else 1.25
		buf[k] = 1.0; buf[k + 1] = 0.0; buf[k + 2] = 0.0; buf[k + 3] = sx
		buf[k + 4] = 0.0; buf[k + 5] = 1.0; buf[k + 6] = 0.0; buf[k + 7] = sy
		buf[k + 8] = tint; buf[k + 9] = tint; buf[k + 10] = 1.0 if not scared else 0.8; buf[k + 11] = 1.0
		buf[k + 12] = col; buf[k + 13] = float(TYPE_ROW[kind[i]])
		buf[k + 14] = 1.0 if pos[i].x < a.x else 0.0; buf[k + 15] = 0.0
		k += 16
	_mm.buffer = buf


func _draw_fx() -> void:
	if _flash > 0.0:
		_flash -= get_process_delta_time()
		var r := Rect2(camera.position - Vector2(320, 180) / camera.zoom, Vector2(640, 360) / camera.zoom)
		_fx.draw_rect(r, Color(1, 0.2, 0.1, _flash * 0.4))
	var bp := Vector2(map.beacon) * TILE + Vector2(8, 5)
	var blink := 0.5 + 0.5 * sin(map.time * 3.0)
	_fx.draw_circle(bp, 3.0, Color("#ffd23a", 0.6 + 0.4 * blink))
	_fx.draw_circle(bp, 14.0, Color("#ffd23a", 0.10 * blink))
	for f: Dictionary in _splats:
		var p: Vector2 = f["p"] * TILE + Vector2(8, 8)
		var alpha := clampf(float(f["t"]) / 2.0, 0.0, 0.7)
		_fx.draw_rect(Rect2(p + Vector2(-2, 1), Vector2(4, 2)), Color(0.45, 0.05, 0.05, alpha))
	for c: Vector2i in structures:
		var st: Dictionary = structures[c]
		if float(st["hp"]) < float(st["max_hp"]):
			var bp2 := Vector2(c) * TILE + Vector2(1, -7)
			_fx.draw_rect(Rect2(bp2, Vector2(14, 2)), Color(0, 0, 0, 0.7))
			_fx.draw_rect(Rect2(bp2, Vector2(14.0 * float(st["hp"]) / float(st["max_hp"]), 2)), Color("#ff7a2f"))
	for s: Dictionary in turrets:
		var p: Vector2 = s["pos"] * TILE + Vector2(8, 8)
		_fx.draw_arc(p, float(s["range"]) * TILE, 0.0, TAU, 64, Color(1, 0.9, 0.5, 0.12), 1.0)
		_fx.draw_rect(Rect2(p - Vector2(6, 6), Vector2(12, 12)), Color("#46413d"))
		_fx.draw_rect(Rect2(p - Vector2(5, 7), Vector2(10, 10)), Color("#7d756b"))
		_fx.draw_circle(p - Vector2(0, 2), 3.0, Color("#2f4c50"))
	var kp: Vector2 = keeper["pos"] * TILE + Vector2(8, 8)
	_fx.draw_circle(kp + Vector2(0, 3), 5.0, Color(0, 0, 0, 0.3))
	_fx.draw_circle(kp, 4.5, Color("#141820"))
	_fx.draw_circle(kp, 3.5, Color("#3f74d8"))
	_fx.draw_circle(kp - Vector2(0, 1), 1.6, Color("#e3b387"))
	for f: Dictionary in _tracers:
		_fx.draw_line(f["a"] * TILE + Vector2(8, 6), f["b"] * TILE + Vector2(8, 6), f["color"], 1.0)


# --- Input -----------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button != null:
		var at := get_global_mouse_position() / TILE - Vector2(0.5, 0.5)
		if button.pressed and button.button_index == MOUSE_BUTTON_LEFT and button.shift_pressed:
			_toggle_wall(Vector2i(at.round()))
		elif button.pressed and button.button_index == MOUSE_BUTTON_LEFT:
			_scare(at, 2.5)
		elif button.pressed and button.button_index == MOUSE_BUTTON_RIGHT:
			var from := Vector2i(Vector2(keeper["pos"]).round())
			var to := Vector2i(at.round())
			if grid.in_bounds(to) and grid.is_passable(to):
				_keeper_path = grid.find_path(from, to)
		elif button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_UP:
			_set_zoom(_zoom_index + 1)
		elif button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_set_zoom(_zoom_index - 1)
		elif button.button_index == MOUSE_BUTTON_MIDDLE:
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
		camera.position += dir.normalized() * 300.0 * delta / camera.zoom.x


func _set_zoom(index: int) -> void:
	_zoom_index = clampi(index, 0, ZOOM_LEVELS.size() - 1)
	camera.zoom = Vector2.ONE * ZOOM_LEVELS[_zoom_index]
