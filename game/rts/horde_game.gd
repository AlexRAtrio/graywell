extends Node2D
## First playable loop of the horde RTS (docs/design.md). Grown out of the R0
## spike: still one script, still prototype code. R1 moves the horde into a
## deterministic, tested core/.
##
## DAY: the clock is stopped. Spend scrap on walls and turrets, see where
## tonight's horde comes from, then start the night.
## NIGHT: a finite wave streams in from a few spawn points. Turrets and the
## keeper fire on their own; kills pay scrap and scare the crowd; panicking
## raiders flee and leave. The night ends when no raider is left.
## Lose when the beacon's HP hits 0; win after NIGHTS nights.

const TILE := TopdownMap.TILE
const ColonyMapScript := preload("res://game/rts/colony_map.gd")
const PawnAtlasScript := preload("res://game/rts/pawn_atlas.gd")
const FlowPlannerScript := preload("res://core/flow_planner.gd")
const DarknessScript := preload("res://game/rts/darkness.gd")
const INK := Color("#1d1a17")
const MAP_W := 96
const MAP_H := 64
const NIGHTS := 8
const WAVE_SIZE: Array[int] = [500, 1500, 3000, 4000, 5500, 7000, 8500, 9500]
# Boss nights: halfway through the wave a warlord arrives with a brute escort.
# He never panics, rallies fleeing raiders round him, and his death breaks
# the horde's nerve far and wide.
const BOSS_NIGHTS: Array[int] = [4, 8]
const WARLORD_HP := 150
const WARLORD_RALLY := 6.0        # tiles
const WARLORD_SCRAP := 60
const WAVE_SECONDS := 40.0     # how long a night's spawning lasts
const SPAWN_POINTS: Array[int] = [2, 2, 3, 3, 3, 4, 4, 4]
const CAPACITY := 10000
const SIM_HZ := 10.0
const SLICES := 6
const SPEED := 1.4
const FLEE_SPEED := 2.2
const BUCKET := 0.5
const CROWD := 2
const PUSH := 0.35
const SHOCK_PER_DEATH := 0.9
const SHOCK_DECAY := 0.80
const SHOCK_FEAR := 0.7
const CONTAGION := 0.07
const RECOVER := 0.05
const PANIC_AT := 0.2
const RALLY_AT := 0.6
const ZOOM_LEVELS: Array[float] = [0.5, 0.75, 1.0, 1.5, 2.0, 3.0]
# Raider types: grunt, brute, sniper, officer (rows of art/horde.png).
# Raider types: grunt, brute, sniper, officer, sapper (rows of the pawn atlas).
# Snipers shoot buildings from range; officers steady the crowd round them;
# sappers head for walls and blow themselves up against them (from night 2).
const TYPE_WEIGHT := [0.84, 0.07, 0.05, 0.02, 0.02]
const TYPE_FEAR := [1.0, 0.4, 1.2, 0.3, 0.8]
const TYPE_HP := [1, 5, 1, 3, 2]
const TYPE_SCRAP := [0.25, 1.2, 0.6, 2.0, 1.0]
const SNIPER_RANGE := 5.0
const SNIPER_DAMAGE := 4.0
const SNIPER_CHANCE := 0.08      # per sim step: chance a sniper takes a shot
const OFFICER_CALM := 0.6        # share of the shock an officer cancels round him
const SAPPER_DAMAGE := 70.0
const SAPPER_RADIUS := 1.6
const DAWN_SCRAP := 120        # paid at dawn, plus 40 per night survived
const TYPE_FIELD := [0, 1, 0, 0, 2]
const FIELD_BREAK_MULT := [1.0, 0.25, 0.03]
const TYPE_DPS := [1.0, 4.0, 0.5, 1.0, 0.0]
const BREAK_COST := 0.4
const REPATH_SECONDS := 1.5
# Personality: each raider gets a caution score from -5 (reckless) to +5
# (careful). It sets how many tiles of detour they'd walk to avoid one unit of
# danger, and how easily they scare. Raiders share one flow field per
# (break group, caution band), re-planned all night as the danger map changes.
const CAUTION_BANDS := [-5, -2, 2, 5]      # band edges: reckless, steady, careful
const BAND_DANGER_WEIGHT := [0.5, 4.0, 12.0]
const CAUTION_FEAR := 0.08                 # fear multiplier per caution point
const DANGER_PER_DEATH := 2.5
const DANGER_PER_SHOT := 0.15              # cells a shooter fires into get warier
const DANGER_DECAY := 0.96                 # per second (half-life ~17 s)
const REPLAN_FRAMES := 12
# What the horde works out without seeing it. A kill marks the probable reach
# of the gun that fired (its position guessed to within a couple of tiles);
# a catapult strike or a mine marks the whole neighbourhood.
const THREAT_PER_KILL := 0.25
const THREAT_GUESS := 1.5          # tiles of error in where they think the gun is
const THREAT_BLAST := 1.2
# Scouts: fast, careful raiders sent at dusk and every SCOUT_EVERY seconds.
# Every defence they see gets marked for the whole horde; near the beacon
# they turn back.
const SCOUTS := 3
const SCOUT_EVERY := 20.0
const SCOUT_SPEED := 2.6
const SCOUT_SIGHT := 7.0
const SCOUT_TURN_BACK := 5         # steps from the beacon
const THREAT_SEEN := 0.8
# Pressing on: when a blast tears into a group, sometimes the survivors around
# it get furious instead of scared. The chance rises with how bloody it was
# and with how reckless each one is. Furious raiders feel no fear, ignore
# danger and push on through that same spot for FURY_SECONDS, a little faster.
const FURY_CHANCE := 0.5
const FURY_RADIUS := 4.5
const FURY_SECONDS := 9.0
const FURY_SPEED := 1.2
# Variety: each spawn point's warband gets a temperament for the night
# (-3 bloodthirsty .. +2 wary), shifting its raiders' caution; each raider
# also has its own pace.
const TEMPER_MIN := -3
const TEMPER_MAX := 2
const PACE_MIN := 0.8
const PACE_MAX := 1.3
# Aggression: raiders with caution at or below AGGRO_CAUTION (on 0..10) who
# pass within LURE_RANGE tiles of a gun, catapult or light go and wreck it.
const AGGRO_CAUTION := 4
const LURE_RANGE := 2.5
# Ragdolls: the killing shot throws the body back and up; it spins, bounces,
# slides to a stop lying down, stays a while and fades.
const CORPSE_MAX := 2500
const CORPSE_STAY := 12.0
const GRAVITY := 30.0           # tiles / s^2, on the fake height axis
const KNOCKBACK := 0.35         # tiles a non-lethal hit shoves a raider                  # one field re-planned every this many frames
const BEACON_HP := 100
const START_SCRAP := 200
# Buildables: cost, HP; turrets also range (tiles) and shots per second.
const BUILD := {
	"wall": {"cost": 2, "hp": 40.0},
	"turret": {"cost": 40, "hp": 60.0, "range": 6.0, "rate": 2.0},
	# Lobs a boulder at the thickest crowd in range; everything near the impact
	# dies and is thrown outward. Slow, can't hit close.
	# Floodlight: raiders in its glow are frightened all night long.
	# Machine-gun nest: a hail of fire at short range. Shreds a packed lane,
	# wasted on a thin crowd in the open.
	"mg": {"cost": 70, "hp": 80.0, "range": 4.5, "rate": 10.0},
	"light": {"cost": 40, "hp": 30.0, "radius": 4.5, "fear": 0.35},
	# Mine: hidden in the ground (raiders don't see it, so it doesn't block),
	# goes off once when a raider steps on it.
	"mine": {"cost": 15, "radius": 1.3},
	"catapult": {"cost": 60, "hp": 50.0, "range": 14.0, "min_range": 3.0, "rate": 0.35, "radius": 1.6, "flight": 1.1},
}
const SCARE_COOLDOWN := 8.0
# The keeper: can be hurt by raiders in reach, goes down at 0 HP and gets up
# at the beacon after KEEPER_DOWN seconds. Three abilities at night.
const KEEPER_HP := 20.0
const KEEPER_DOWN := 8.0
const KEEPER_REACH := 0.9         # tiles: raiders this close hit the keeper
const ABILITIES := {
	"flare": {"cooldown": 10.0, "range": 14.0, "radius": 5.0, "seconds": 8.0},
	"charge": {"cooldown": 14.0, "range": 6.0, "width": 1.2},
	"fix": {"cooldown": 20.0, "radius": 2.5, "share": 0.5},
}
const REPAIR_SHARE := 0.6       # repairing costs this share of the price of the missing HP
const SCATTER_SECONDS := 25.0  # a raider who keeps fleeing this long fades away
const FADE := 0.6               # seconds to fade in at spawn and out when scattering

var map: TopdownMap
var grid: TileGrid
var camera: Camera2D

# Horde: rows 0..n-1 of packed arrays are alive.
var n := 0
var pos := PackedVector2Array()
var prev := PackedVector2Array()
var kind := PackedByteArray()
var hp := PackedByteArray()
var courage := PackedFloat32Array()
var fleeing := PackedByteArray()
var flee_t := PackedFloat32Array()
var born := PackedFloat32Array()        # game time it arrived, for the fade-in
var stepped_at := PackedInt32Array()    # frame of its last sim step, for smooth drawing
var flee_field := PackedVector2Array()  # downhill to the nearest map edge
var bucket_of := PackedInt32Array()
var dens := PackedInt32Array()
var fear := PackedInt32Array()
var shock := PackedFloat32Array()
var flows: Array[PackedVector2Array] = []
var planner: RefCounted                 # FlowPlanner: routes, danger map, flee field
var caution := PackedByteArray()
var boss := PackedByteArray()           # 1 = the warlord
var scout := PackedByteArray()          # 0 = not a scout, 1 = scouting, 2 = heading home
var nerve := PackedFloat32Array()       # how hard fear hits this one (0.3 .. 1.7)
var fury := PackedFloat32Array()        # > 0: seconds left pressing on regardless
var pace := PackedFloat32Array()        # walking speed multiplier
var _temper: Array[int] = []            # per spawn point, this night
var _lure := PackedInt32Array()         # per cell: index of a nearby defence cell, or -1
var _scout_t := 0.0
var _seen := {}                         # defences the scouts have reported tonight
var warlord_at := Vector2(-999, -999)   # where the warlord is (off-map: none)
var _warlord_sent := false        # per raider: caution score + 5 (0..10)
var _replan_next := 0
var _replan_wait := 0
var _danger_decay_t := 0.0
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
var dist := PackedInt32Array()
var structures := {}
var turrets: Array[Dictionary] = []
var catapults: Array[Dictionary] = []
var lights: Array[Vector2i] = []
var mines := {}                          # cell -> true
var _light_t := 0.0
var _boulders: Array[Dictionary] = []   # {from, to, t, dur}
var _blasts: Array[Dictionary] = []     # {p, t}: dust rings
var keeper := {}

# Game state.
var phase := "day"            # day, night, won, lost
var night := 1
var scrap := float(START_SCRAP)
var beacon_hp := BEACON_HP
var kills := 0
var routs := 0
var survivors := 0      # raiders who got away tonight (routed or scouts home)
# Survivors needed to pass on everything they saw; fewer pass on a share.
const INTEL_FULL := 150.0
var to_spawn := 0
var spawn_points: Array[Vector2i] = []
var tool := "wall"            # wall, turret, sell
var scare_cooldown := 0.0
var ability := "flare"
var cooldowns := {"flare": 0.0, "charge": 0.0, "fix": 0.0}
var keeper_hp := KEEPER_HP
var keeper_down := 0.0            # > 0: seconds until the keeper is back
var _flares: Array[Dictionary] = []   # {p, t}

var _spawn_acc := 0.0
var _bw := 0
var _slice := 0
var _frame := 0
var _night_time := 0.0
var _structure_levels := {}
var _repath_timer := 0.0
var _repath_dirty := false
var _edge_cells: Array[Vector2i] = []
var _mm := MultiMesh.new()
var _mmi := MultiMeshInstance2D.new()
var _fx: Node2D
var _dark: Node2D
var _tracers: Array[Dictionary] = []
var _splats: Array[Dictionary] = []
var _hud: Label
var _msg: Label
var _buttons := {}
var _paused := false
var _speed := 1
var _zoom_index := 2
var _dragging := false
var _rng := RandomNumberGenerator.new()
var _keeper_path: Array[Vector2i] = []
var _hover := Vector2i(-1, -1)
var _painting := false
var _paint_last := Vector2i.ZERO
var _note := ""
var _note_t := 0.0
var _help: PanelContainer


func _ready() -> void:
	RenderingServer.set_default_clear_color(Palette.BACKGROUND)
	_setup_multimesh()
	_fx = Node2D.new()
	_fx.draw.connect(_draw_fx)
	_dark = DarknessScript.new()
	_dark.size = Vector2(MAP_W, MAP_H) * TILE
	add_child(_dark)
	camera = Camera2D.new()
	add_child(camera)
	camera.make_current()
	_build_ui()
	_new_game()


func _new_game() -> void:
	if map != null:
		map.queue_free()
		remove_child(_fx)
	_rng.seed = Time.get_ticks_usec()
	map = ColonyMapScript.new()
	add_child(map)
	move_child(map, 0)
	map.generate(MAP_W, MAP_H, 11)
	grid = map.grid
	structures = {}
	map.structures = structures
	turrets.clear()
	catapults.clear()
	lights.clear()
	mines.clear()
	_boulders.clear()
	_blasts.clear()
	planner = null
	if c_t.size() == CORPSE_MAX:
		c_t.fill(-1.0)
	_splats.clear()
	add_child(_fx)
	_alloc()
	var b := map.beacon
	for off: Vector2i in [Vector2i(-3, 0), Vector2i(3, 0)]:
		_place("turret", b + off, true)
	keeper = {"pos": Vector2(b + Vector2i(0, 2)), "range": 8.0, "rate": 4.0, "cooldown": 0.0, "target": -1, "best": 1e9}
	keeper_hp = KEEPER_HP
	keeper_down = 0.0
	_keeper_path.clear()
	phase = "day"
	night = 1
	scrap = float(START_SCRAP)
	beacon_hp = BEACON_HP
	kills = 0
	routs = 0
	survivors = 0
	_build_flow()
	_pick_spawn_points()
	camera.position = (Vector2(b) + Vector2(0.5, 0.5)) * TILE
	_set_zoom(1)
	_say("Day 1. Build walls and turrets, then start the night (Enter).")
	if _help != null:
		_help.visible = true
	_refresh_ui()


func _alloc() -> void:
	for arr_name: String in ["pos", "prev", "courage", "bucket_of", "kind", "hp", "fleeing", "flee_t", "born", "stepped_at", "caution", "boss", "scout", "nerve", "fury", "pace"]:
		var arr: Variant = get(arr_name)
		arr.resize(CAPACITY)
		set(arr_name, arr)
	_bw = ceili(MAP_W / BUCKET) + 2
	var cells := _bw * (ceili(MAP_H / BUCKET) + 2)
	dens.resize(cells)
	dens.fill(0)
	fear.resize(cells)
	fear.fill(0)
	shock.resize(cells)
	shock.fill(0.0)
	n = 0
	_mm.instance_count = CAPACITY
	# The raiders' bounds change every frame, and Godot keeps the bounds it saw
	# first (all at the origin), culling the horde whenever that corner is off
	# screen. Give it the whole map instead.
	_mm.custom_aabb = AABB(Vector3(-TILE, -TILE, -1), Vector3((MAP_W + 2) * TILE, (MAP_H + 2) * TILE, 2))
	_mm.visible_instance_count = 0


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
// Atlas of 6 x 4 cells: column = frame, row = raider type. Custom data:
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
	_cmm.custom_aabb = AABB(Vector3(-TILE, -TILE, -1), Vector3((MAP_W + 2) * TILE, (MAP_H + 2) * TILE, 2))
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


# --- Flow fields -------------------------------------------------------------------

func _traversable(c: Vector2i) -> bool:
	return planner.traversable(c)


func _field_of(t: int, caution_value: int) -> int:
	var c := caution_value - 5
	var band := 0 if c < CAUTION_BANDS[1] else (1 if c <= CAUTION_BANDS[2] else 2)
	return TYPE_FIELD[t] * BAND_DANGER_WEIGHT.size() + band


## Every field from scratch (on building or a new game). Routing lives in
## core/flow_planner.gd (tested); this keeps it fed with the structures.
## For every cell, the nearest defence (gun, catapult, light) within
## LURE_RANGE tiles, as a cell index, or -1.
func _rebuild_lure() -> void:
	_lure.resize(grid.cell_count())
	_lure.fill(-1)
	var best := PackedFloat32Array()
	best.resize(grid.cell_count())
	best.fill(1e9)
	var r := ceili(LURE_RANGE)
	var targets: Array[Vector2i] = []
	for st: Dictionary in turrets:
		targets.append(st["cell"])
	for st: Dictionary in catapults:
		targets.append(st["cell"])
	for c: Vector2i in lights:
		targets.append(c)
	for c: Vector2i in targets:
		for dy: int in range(-r, r + 1):
			for dx: int in range(-r, r + 1):
				var q := c + Vector2i(dx, dy)
				if not grid.in_bounds(q):
					continue
				var d := float(dx * dx + dy * dy)
				var qi := grid.index_of(q)
				if d <= LURE_RANGE * LURE_RANGE and d < best[qi]:
					best[qi] = d
					_lure[qi] = grid.index_of(c)


func _build_flow() -> void:
	_rebuild_lure()
	if planner == null:
		var hp_of := {}
		for c: Vector2i in structures:
			hp_of[c] = float(structures[c]["hp"])
		planner = FlowPlannerScript.new(grid, map.beacon, hp_of)
		dist = planner.dist
		flee_field = planner.flee
		_edge_cells = planner.edge_cells
	var fields := FIELD_BREAK_MULT.size() * BAND_DANGER_WEIGHT.size()
	if flows.size() != fields:
		flows.resize(fields)
	for f: int in range(fields):
		_plan_field(f)
	_repath_dirty = false
	_structure_levels.clear()
	for c: Vector2i in structures:
		_structure_levels[c] = _hp_level(c)


## One (break group, caution band) field: strong walls get walked round and
## weak ones broken (brutes and sappers sooner); careful raiders detour round
## danger, reckless ones charge straight through.
func _plan_field(f: int) -> void:
	var bands := BAND_DANGER_WEIGHT.size()
	var hp_of := {}
	for c: Vector2i in structures:
		hp_of[c] = float(structures[c]["hp"])
	planner.structure_hp = hp_of
	flows[f] = planner.plan(BREAK_COST * float(FIELD_BREAK_MULT[f / bands]), float(BAND_DANGER_WEIGHT[f % bands]))


func _add_danger(at: Vector2, amount: float, radius: int) -> void:
	planner.add_danger(at, amount, radius)


func _hp_level(c: Vector2i) -> int:
	return ceili(5.0 * float(structures[c]["hp"]) / float(structures[c]["max_hp"]))


func _fields_stale() -> bool:
	for c: Vector2i in structures:
		if _hp_level(c) != int(_structure_levels.get(c, -1)):
			return true
	return false


# --- Structures and building -------------------------------------------------------

func can_place(what: String, c: Vector2i) -> bool:
	if what == "mine" and mines.has(c):
		return false
	return (phase == "day" and grid.in_bounds(c) and grid.get_terrain(c) == TileGrid.Terrain.OPEN
		and TileGrid.distance(c, map.beacon) > 1 and scrap >= float(BUILD[what]["cost"])
		and Vector2i(Vector2(keeper["pos"]).round()) != c)


func _place(what: String, c: Vector2i, free: bool = false) -> void:
	var spec: Dictionary = BUILD[what]
	if what == "mine":
		mines[c] = true
		if not free:
			scrap -= int(spec["cost"])
		return
	grid.set_terrain(c, TileGrid.Terrain.WALL)
	structures[c] = {"kind": what, "hp": spec["hp"], "max_hp": spec["hp"]}
	if what == "turret" or what == "mg":
		turrets.append({"pos": Vector2(c), "cell": c, "range": spec["range"], "rate": spec["rate"],
			"cooldown": 0.0, "target": -1, "best": 1e9, "mg": what == "mg"})
	if what == "light":
		lights.append(c)
	if what == "catapult":
		catapults.append({"pos": Vector2(c), "cell": c, "cooldown": 1.0, "arm": 0.0})
	if not free:
		scrap -= int(spec["cost"])
	_repath_dirty = true
	map.queue_redraw()


func repair_cost(c: Vector2i) -> int:
	if not structures.has(c):
		return 0
	var st: Dictionary = structures[c]
	var missing := 1.0 - float(st["hp"]) / float(st["max_hp"])
	return ceili(float(BUILD[st["kind"]]["cost"]) * missing * REPAIR_SHARE)


## Repairing by day: pay for the missing HP, cheaper than rebuilding.
func _repair(c: Vector2i) -> void:
	var cost := repair_cost(c)
	if phase != "day" or cost <= 0 or scrap < cost:
		return
	scrap -= cost
	structures[c]["hp"] = structures[c]["max_hp"]
	_repath_dirty = true


## Selling by day refunds the cost, scaled by how damaged it is.
func _sell(c: Vector2i) -> void:
	if phase == "day" and mines.has(c):
		mines.erase(c)
		scrap += int(BUILD["mine"]["cost"])
		return
	if phase != "day" or not structures.has(c):
		return
	var st: Dictionary = structures[c]
	scrap += floori(float(BUILD[st["kind"]]["cost"]) * float(st["hp"]) / float(st["max_hp"]))
	_remove_structure(c)


func _remove_structure(c: Vector2i) -> void:
	_remove_structure_only(c)
	_rebuild_lure()


func _remove_structure_only(c: Vector2i) -> void:
	structures.erase(c)
	grid.set_terrain(c, TileGrid.Terrain.OPEN)
	for t: Dictionary in turrets.duplicate():
		if t["cell"] == c:
			turrets.erase(t)
	for t: Dictionary in catapults.duplicate():
		if t["cell"] == c:
			catapults.erase(t)
	lights.erase(c)
	_repath_dirty = true
	map.queue_redraw()


func _damage_structure(c: Vector2i, amount: float) -> void:
	var st: Dictionary = structures[c]
	st["hp"] = float(st["hp"]) - amount
	if float(st["hp"]) <= 0.0:
		_splats.append({"p": Vector2(c), "t": 3.0})
		_say("A %s was destroyed." % st["kind"])
		_remove_structure(c)


# --- Waves -------------------------------------------------------------------------

## Picks tonight's spawn points: edge cells spread around the map.
func _pick_spawn_points() -> void:
	spawn_points.clear()
	var want: int = SPAWN_POINTS[night - 1]
	var tries := 0
	while spawn_points.size() < want and tries < 500:
		tries += 1
		var c: Vector2i = _edge_cells[_rng.randi() % _edge_cells.size()]
		var ok := true
		for other: Vector2i in spawn_points:
			if TileGrid.distance(c, other) < 25:
				ok = false
		if ok:
			spawn_points.append(c)
	_temper.clear()
	for k: int in range(spawn_points.size()):
		_temper.append(_rng.randi_range(TEMPER_MIN, TEMPER_MAX))


func _start_night() -> void:
	if phase != "day":
		return
	phase = "night"
	_warlord_sent = false
	_scout_t = 0.0
	_seen.clear()
	warlord_at = Vector2(-999, -999)
	planner.clear_danger()
	to_spawn = WAVE_SIZE[night - 1]
	_spawn_acc = 0.0
	scare_cooldown = 0.0
	for k: String in cooldowns:
		cooldowns[k] = 0.0
	_flares.clear()
	_say(("BOSS NIGHT %d: about %d raiders, and a warlord." if night in BOSS_NIGHTS else "Night %d: about %d raiders.") % [night, to_spawn])
	_refresh_ui()


func _end_night() -> void:
	if keeper_down > 0.0:
		keeper["pos"] = Vector2(map.beacon + Vector2i(0, 1))
	keeper_down = 0.0
	keeper_hp = KEEPER_HP
	var share := clampf(survivors / INTEL_FULL, 0.0, 1.0)
	planner.remember(share)
	planner.clear_danger()
	survivors = 0
	if night >= NIGHTS:
		phase = "won"
		_say("The rescue ship landed. You held all %d nights! Press N for a new game." % NIGHTS)
	else:
		var pay := DAWN_SCRAP + 40 * night
		scrap += pay
		night += 1
		phase = "day"
		_pick_spawn_points()
		_say("Night cleared, +%d scrap at dawn. %d%% of what the horde saw got back to it (red on the map). Day %d: build, then Enter." % [pay, roundi(share * 100.0), night])
	_refresh_ui()


func _spawn_tick(delta: float) -> void:
	if to_spawn <= 0:
		return
	_scout_t -= delta
	if _scout_t <= 0.0:
		_scout_t = SCOUT_EVERY
		for k: int in range(SCOUTS):
			if n >= CAPACITY:
				break
			var ssp: Vector2i = spawn_points[_rng.randi() % spawn_points.size()]
			_add_raider(Vector2(ssp))
			kind[n - 1] = 0
			hp[n - 1] = 1
			scout[n - 1] = 1
			caution[n - 1] = 10
			nerve[n - 1] = 0.5
	_spawn_acc += float(WAVE_SIZE[night - 1]) / WAVE_SECONDS * delta
	while _spawn_acc >= 1.0 and to_spawn > 0 and n < CAPACITY:
		_spawn_acc -= 1.0
		to_spawn -= 1
		var sp: Vector2i = spawn_points[_rng.randi() % spawn_points.size()]
		var at := Vector2(sp) + Vector2(_rng.randf_range(-0.8, 0.8), _rng.randf_range(-0.8, 0.8))
		at = at.clamp(Vector2.ZERO, Vector2(MAP_W - 1, MAP_H - 1))
		if not _open(at):
			at = Vector2(sp)
		_add_raider(at)
		if night in BOSS_NIGHTS and not _warlord_sent and to_spawn < WAVE_SIZE[night - 1] / 2 and n < CAPACITY:
			_warlord_sent = true
			_add_raider(at)
			var w := n - 1
			kind[w] = 3
			hp[w] = WARLORD_HP
			boss[w] = 1
			courage[w] = 1.0
			caution[w] = 0
			_say("The WARLORD has arrived! He rallies his raiders: kill him and the horde breaks.")


func _add_raider(at: Vector2) -> void:
	var i := n
	n += 1
	var roll := _rng.randf()
	var t := 0
	var acc := 0.0
	if night in BOSS_NIGHTS and roll < 0.12:
		roll = 2.0   # the warlord's escort: extra brutes
		t = 1
	for j: int in range(TYPE_WEIGHT.size()):
		if j == 4 and night < 2:
			continue
		acc += TYPE_WEIGHT[j]
		if roll <= acc:
			t = j
			break
	if roll > 1.5:
		t = 1
	kind[i] = t
	hp[i] = TYPE_HP[t]
	courage[i] = _rng.randf_range(0.7, 1.0)
	# Caution: a rough bell curve over -5..+5, so most are near 0.
	var tmp := 0
	var spi := spawn_points.find(Vector2i(at.round()))
	if spi < 0:
		var best := 1e9
		for k: int in range(spawn_points.size()):
			var dd := Vector2(spawn_points[k]).distance_squared_to(at)
			if dd < best:
				best = dd
				spi = k
	if spi >= 0 and spi < _temper.size():
		tmp = _temper[spi]
	caution[i] = clampi(5 + tmp + _rng.randi_range(-3, 3) + _rng.randi_range(-2, 2), 0, 10)
	pace[i] = _rng.randf_range(PACE_MIN, PACE_MAX)
	fleeing[i] = 0
	boss[i] = 0
	scout[i] = 0
	fury[i] = 0.0
	# Nerve varies a lot between individuals: most are steady, some brittle,
	# a few fearless.
	nerve[i] = clampf(_rng.randfn(0.85, 0.35), 0.25, 1.7)
	flee_t[i] = 0.0
	born[i] = _night_time
	stepped_at[i] = _frame
	pos[i] = at
	prev[i] = at
	bucket_of[i] = _bucket(at)
	dens[bucket_of[i]] += 1


## Removes raider i by moving the last live raider into its row.
func _remove_raider(i: int) -> void:
	dens[bucket_of[i]] -= 1
	if fleeing[i]:
		fear[bucket_of[i]] -= 1
	n -= 1
	if i != n:
		pos[i] = pos[n]
		prev[i] = prev[n]
		kind[i] = kind[n]
		hp[i] = hp[n]
		courage[i] = courage[n]
		fleeing[i] = fleeing[n]
		caution[i] = caution[n]
		boss[i] = boss[n]
		scout[i] = scout[n]
		nerve[i] = nerve[n]
		fury[i] = fury[n]
		pace[i] = pace[n]
		flee_t[i] = flee_t[n]
		born[i] = born[n]
		stepped_at[i] = stepped_at[n]
		bucket_of[i] = bucket_of[n]
	for s: Dictionary in turrets:
		_retarget(s, i)
	_retarget(keeper, i)


func _retarget(s: Dictionary, removed: int) -> void:
	if s["target"] == removed or s["target"] >= n:
		s["target"] = -1
		s["best"] = 1e9


# --- Horde step ---------------------------------------------------------------------

func _bucket(p: Vector2) -> int:
	return (int((p.x + 0.5) / BUCKET) + 1) + (int((p.y + 0.5) / BUCKET) + 1) * _bw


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


func _step(from: int, to: int, dt: float) -> void:
	var w := MAP_W
	var bw := _bw
	var kp: Vector2 = keeper["pos"]
	var kr2: float = float(keeper["range"]) ** 2
	var i := from
	while i < mini(to, n):
		var p := pos[i]
		prev[i] = p
		stepped_at[i] = _frame
		var b := bucket_of[i]
		var t := kind[i]
		var c := courage[i]
		if fleeing[i] and p.distance_squared_to(warlord_at) < WARLORD_RALLY * WARLORD_RALLY:
			c += 0.8 * dt   # the warlord's bellowing steadies them
		if boss[i]:
			c = 1.0
			warlord_at = p
		if fury[i] > 0.0:
			fury[i] -= dt
			c = maxf(c, 0.9)
		else:
			c -= (shock[b] * SHOCK_FEAR + fear[b] * CONTAGION) * TYPE_FEAR[t] * nerve[i] * (1.0 + (caution[i] - 5) * CAUTION_FEAR) * dt
		c = minf(1.0, c + RECOVER * dt)
		courage[i] = maxf(0.0, c)
		if not fleeing[i] and c < PANIC_AT:
			_set_fleeing(i, true)
		elif fleeing[i] and c > RALLY_AT:
			_set_fleeing(i, false)
			flee_t[i] = 0.0
		if not fleeing[i] and t >= 2:
			_type_actions(i, t, b)
		var cx := clampi(roundi(p.x), 0, w - 1)
		var cy := clampi(roundi(p.y), 0, MAP_H - 1)
		# Furious raiders follow the reckless field: danger doesn't turn them.
		var dir: Vector2 = flows[_field_of(t, 0 if fury[i] > 0.0 else caution[i])][cx + cy * w]
		var speed := SPEED * pace[i] * (FURY_SPEED if fury[i] > 0.0 else 1.0)
		if fleeing[i]:
			dir = flee_field[cx + cy * w]
			speed = FLEE_SPEED
			flee_t[i] += dt
		elif dir != Vector2.ZERO:
			var ahead := Vector2i(cx, cy) + Vector2i(dir.round())
			if structures.has(ahead) and p.distance_squared_to(Vector2(ahead)) < 1.0:
				if t == 4:
					# Sapper: the charge goes off against the wall.
					_sapper_blast(Vector2(ahead))
					_kill(i, Vector2.ZERO, 2.0)
					continue
				_damage_structure(ahead, TYPE_DPS[t] * dt)
				speed = 0.0
		# The bloodthirsty go for any gun or light they pass.
		if not fleeing[i] and scout[i] == 0 and (caution[i] <= AGGRO_CAUTION or fury[i] > 0.0) and _lure.size() > 0:
			var li := _lure[cx + cy * w]
			if li >= 0:
				var lc := grid.cell_at_index(li)
				if structures.has(lc):
					if p.distance_squared_to(Vector2(lc)) < 1.0:
						_damage_structure(lc, maxf(TYPE_DPS[t], 0.5) * dt)
						speed = 0.0
					else:
						dir = (Vector2(lc) - p).normalized()
		if scout[i] != 0 and not fleeing[i]:
			speed = SCOUT_SPEED
			if scout[i] == 2:
				dir = flee_field[cx + cy * w]
			else:
				_scout_look(p)
				if dist[cx + cy * w] >= 0 and dist[cx + cy * w] <= SCOUT_TURN_BACK:
					scout[i] = 2
		# Raiders close to the keeper go for them instead of the beacon.
		if not fleeing[i] and keeper_down <= 0.0 and p.distance_squared_to(kp) < 4.0:
			dir = (kp - p).normalized()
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
		if mines.has(Vector2i(ncx, ncy)):
			mines.erase(Vector2i(ncx, ncy))
			_relocate(i, np)
			_explode(Vector2(ncx, ncy), float(BUILD["mine"]["radius"]), 2.0)
			continue
		if not fleeing[i] and Vector2i(ncx, ncy) == map.beacon:
			beacon_hp -= 1
			_remove_raider(i)
			continue
		if scout[i] == 2 and grid.is_edge(Vector2i(ncx, ncy)):
			survivors += 10   # a scout's report is worth a lot
			_remove_raider(i)
			continue
		if fleeing[i] and (grid.is_edge(Vector2i(ncx, ncy)) or flee_t[i] > SCATTER_SECONDS):
			routs += 1
			survivors += 1
			_remove_raider(i)
			continue
		_relocate(i, np)
		for s: Dictionary in turrets:
			var dd: float = np.distance_squared_to(s["pos"])
			var r: float = s["range"]
			if dd <= r * r and dd < float(s["best"]):
				s["best"] = dd
				s["target"] = i
		var kd := np.distance_squared_to(kp)
		if kd < KEEPER_REACH * KEEPER_REACH and not fleeing[i] and keeper_down <= 0.0:
			keeper_hp -= maxf(TYPE_DPS[t], 0.5) * dt
		if kd <= kr2 and kd < float(keeper["best"]):
			keeper["best"] = kd
			keeper["target"] = i
		i += 1


func _open(p: Vector2) -> bool:
	var c := Vector2i(roundi(p.x), roundi(p.y))
	return grid.in_bounds(c) and grid.is_passable(c)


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
		if _open(np):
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
				if _splats.size() < 600:
					_splats.append({"p": c_pos[k], "t": CORPSE_STAY})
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


func _shoot(s: Dictionary, delta: float, color: Color) -> void:
	s["cooldown"] = float(s["cooldown"]) - delta
	if float(s["cooldown"]) > 0.0:
		return
	var i: int = s["target"]
	var r: float = s["range"]
	if i < 0 or i >= n or pos[i].distance_to(s["pos"]) > r:
		s["target"] = -1
		s["best"] = 1e9
		return
	s["cooldown"] = 1.0 / float(s["rate"])
	s["aim"] = (pos[i] - Vector2(s["pos"])).angle()
	_add_danger(pos[i], DANGER_PER_SHOT, 1)
	_tracers.append({"a": s["pos"], "b": pos[i], "t": 0.08, "color": color})
	s["target"] = -1
	s["best"] = 1e9
	hp[i] -= 1
	var push_dir := (pos[i] - Vector2(s["pos"])).normalized()
	if hp[i] == 0:
		# The others work out roughly where that came from and how far it reaches.
		var guess := Vector2(s["pos"]) + Vector2(_rng.randf_range(-THREAT_GUESS, THREAT_GUESS), _rng.randf_range(-THREAT_GUESS, THREAT_GUESS))
		planner.add_threat_area(guess, r * 0.8, THREAT_PER_KILL)
		_kill(i, push_dir)
	else:
		# A hit that doesn't kill still staggers them back.
		var np := pos[i] + push_dir * KNOCKBACK
		if _open(np):
			_relocate(i, np)


func _kill(i: int, push_dir: Vector2 = Vector2.ZERO, blast: float = 1.0) -> void:
	kills += 1
	scrap += TYPE_SCRAP[kind[i]]
	if boss[i]:
		scrap += WARLORD_SCRAP
		warlord_at = Vector2(-999, -999)
		for k: int in range(3):
			_scare(pos[i], 10.0, true)
		_blasts.append({"p": pos[i], "t": 0.0, "r": 3.0})
		_say("The warlord is dead! The horde's nerve breaks. (+%d scrap)" % WARLORD_SCRAP)
	var b := bucket_of[i]
	_add_corpse(pos[i], push_dir, kind[i], blast)
	_add_danger(pos[i], DANGER_PER_DEATH, 2)
	for dy: int in [-1, 0, 1]:
		for dx: int in [-1, 0, 1]:
			var nb := b + dx + dy * _bw
			if nb >= 0 and nb < shock.size():
				shock[nb] += SHOCK_PER_DEATH * (1.0 if dx == 0 and dy == 0 else 0.5)
	_remove_raider(i)


## Catapults: when loaded, aim at the raider in range standing in the densest
## crowd (from a sample), and lob a boulder that lands after `flight` seconds.
func _update_lights(delta: float) -> void:
	_light_t += delta
	if _light_t < 0.5:
		return
	_light_t -= 0.5
	var spec: Dictionary = BUILD["light"]
	var r: float = spec["radius"]
	var steps := ceili(r / BUCKET)
	for c: Vector2i in lights:
		var at := Vector2(c)
		for iy: int in range(-steps, steps + 1):
			for ix: int in range(-steps, steps + 1):
				var off := Vector2(ix, iy) * BUCKET
				if off.length_squared() <= r * r:
					var b := _bucket(at + off)
					if b >= 0 and b < shock.size() and dens[b] > 0:
						shock[b] += float(spec["fear"])


func _update_catapults(delta: float) -> void:
	var spec: Dictionary = BUILD["catapult"]
	for cat: Dictionary in catapults:
		cat["arm"] = maxf(0.0, float(cat["arm"]) - delta * 3.0)
		cat["cooldown"] = float(cat["cooldown"]) - delta
		if float(cat["cooldown"]) > 0.0 or n == 0:
			continue
		var cp: Vector2 = cat["pos"]
		var best := -1
		var best_d := 0
		for _k: int in range(60):
			var i := _rng.randi() % n
			var dd := pos[i].distance_to(cp)
			if fleeing[i] or dd > float(spec["range"]) or dd < float(spec["min_range"]):
				continue
			if dens[bucket_of[i]] > best_d:
				best_d = dens[bucket_of[i]]
				best = i
		if best < 0:
			cat["cooldown"] = 0.3
			continue
		cat["cooldown"] = 1.0 / float(spec["rate"])
		cat["arm"] = 1.0
		cat["aim"] = (pos[best] - cp).angle()
		# Lead the target a little along its path.
		var to := pos[best] + flows[_field_of(kind[best], caution[best])][grid.index_of(Vector2i(pos[best].round()))] * SPEED * float(spec["flight"]) * 0.7
		_boulders.append({"from": cp, "to": to, "t": 0.0, "dur": float(spec["flight"])})
	for bo: Dictionary in _boulders.duplicate():
		bo["t"] = float(bo["t"]) + delta
		if float(bo["t"]) >= float(bo["dur"]):
			_boulders.erase(bo)
			_impact(bo["to"])
	for bl: Dictionary in _blasts.duplicate():
		bl["t"] = float(bl["t"]) + delta
		if float(bl["t"]) > 0.6:
			_blasts.erase(bl)


func _sapper_blast(at: Vector2) -> void:
	_blasts.append({"p": at, "t": 0.0, "r": SAPPER_RADIUS})
	var c := Vector2i(at.round())
	for dy: int in range(-2, 3):
		for dx: int in range(-2, 3):
			var q := c + Vector2i(dx, dy)
			if structures.has(q) and Vector2(q).distance_to(at) <= SAPPER_RADIUS:
				_damage_structure(q, SAPPER_DAMAGE)


## Per-type extras in the sim step: snipers fire at buildings in range,
## officers cancel part of the shock round them.
func _type_actions(i: int, t: int, b: int) -> void:
	if t == 2:
		if _rng.randf() < SNIPER_CHANCE:
			var p := pos[i]
			for list: Array in [turrets, catapults]:
				for st: Dictionary in list:
					if p.distance_to(st["pos"]) <= SNIPER_RANGE and structures.has(st["cell"]):
						_tracers.append({"a": p, "b": st["pos"], "t": 0.1, "color": Color("#ff5a3a")})
						_damage_structure(st["cell"], SNIPER_DAMAGE)
						return
	elif t == 3:
		for dy: int in [-2, -1, 0, 1, 2]:
			for dx: int in [-2, -1, 0, 1, 2]:
				var nb := b + dx + dy * _bw
				if nb >= 0 and nb < shock.size():
					shock[nb] *= 1.0 - OFFICER_CALM


## A scout notes every defence within sight, once per night, for everyone.
func _scout_look(p: Vector2) -> void:
	for list: Array in [turrets, catapults]:
		for st: Dictionary in list:
			var sp: Vector2 = st["pos"]
			if not _seen.has(st["cell"]) and p.distance_squared_to(sp) <= SCOUT_SIGHT * SCOUT_SIGHT:
				_seen[st["cell"]] = true
				var reach: float = st.get("range", 6.0)
				if list == catapults:
					reach = 5.0
				planner.add_threat_area(sp, reach * 0.9, THREAT_SEEN)
	for c: Vector2i in lights:
		if not _seen.has(c) and p.distance_squared_to(Vector2(c)) <= SCOUT_SIGHT * SCOUT_SIGHT:
			_seen[c] = true
			planner.add_threat_area(Vector2(c), float(BUILD["light"]["radius"]), THREAT_SEEN * 0.5)


func _impact(at: Vector2) -> void:
	_explode(at, float(BUILD["catapult"]["radius"]), 1.0)


## Everything within r dies and is thrown outward; the crowd around panics.
func _explode(at: Vector2, r: float, extra: float) -> void:
	_blasts.append({"p": at, "t": 0.0, "r": r})
	# Where one strike landed, more may follow: mark the neighbourhood.
	planner.add_threat_area(at, r + 3.0, THREAT_BLAST)
	_splats.append({"p": at, "t": CORPSE_STAY})
	_scare(at, r * 2.5, true)
	var victims: Array[int] = []
	for i: int in range(n):
		if pos[i].distance_squared_to(at) <= r * r:
			victims.append(i)
	# Kill from the highest index down: removing swaps the last raider in.
	victims.reverse()
	for i: int in victims:
		var off := pos[i] - at
		var closeness := 1.0 - off.length() / r
		_kill(i, off.normalized() if off.length() > 0.05 else Vector2.from_angle(_rng.randf() * TAU), (1.5 + 2.5 * closeness) * extra)
	_maybe_fury(at, victims.size())


## Each spawn point's warband has its own temper (shown by day: bloodthirsty, steady or wary), and raiders walk at different paces. Reckless raiders go out of their way to wreck guns and lights they pass. Sometimes a slaughter makes the group around it furious rather than
## afraid: they rally and push through the same spot.
func _maybe_fury(at: Vector2, dead: int) -> void:
	if phase != "night" or dead < 3:
		return
	if _rng.randf() > FURY_CHANCE * clampf(dead / 8.0, 0.4, 1.5):
		return
	var r2 := FURY_RADIUS * FURY_RADIUS
	var took := 0
	for i: int in range(n):
		if scout[i] != 0 or pos[i].distance_squared_to(at) > r2:
			continue
		# Reckless ones (low caution) almost always join, careful ones rarely.
		if _rng.randf() < 0.9 - caution[i] * 0.08:
			fury[i] = FURY_SECONDS * _rng.randf_range(0.7, 1.3)
			courage[i] = 1.0
			if fleeing[i]:
				_set_fleeing(i, false)
				flee_t[i] = 0.0
			took += 1
	if took >= 10:
		_say("%d raiders are pressing on through the slaughter!" % took)


## The keeper's shout: a burst of fear where you click (night, on a cooldown).
func _scare(at: Vector2, radius: float, free: bool = false) -> void:
	if phase != "night" or (scare_cooldown > 0.0 and not free):
		return
	if not free:
		scare_cooldown = SCARE_COOLDOWN
	var steps := ceili(radius / BUCKET)
	for iy: int in range(-steps, steps + 1):
		for ix: int in range(-steps, steps + 1):
			var off := Vector2(ix, iy) * BUCKET
			if off.length_squared() <= radius * radius:
				var b := _bucket(at + off)
				if b >= 0 and b < shock.size():
					shock[b] += 3.0
	if not free:
		_tracers.append({"a": keeper["pos"], "b": at, "t": 0.3, "color": Color("#ff7a2f")})


func _update_keeper(delta: float) -> void:
	for k: String in cooldowns:
		cooldowns[k] = maxf(0.0, float(cooldowns[k]) - delta)
	for f: Dictionary in _flares.duplicate():
		f["t"] = float(f["t"]) - delta
		if float(f["t"]) <= 0.0:
			_flares.erase(f)
	if keeper_down > 0.0:
		keeper_down -= delta
		if keeper_down <= 0.0:
			keeper_hp = KEEPER_HP
			keeper["pos"] = Vector2(map.beacon + Vector2i(0, 1))
			_say("The keeper is back on their feet at the beacon.")
	elif keeper_hp <= 0.0:
		keeper_down = KEEPER_DOWN
		_keeper_path.clear()
		_add_corpse(keeper["pos"], Vector2.from_angle(_rng.randf() * TAU), 0, 0.3)
		_say("The keeper is down! Back in %d s." % int(KEEPER_DOWN))
	else:
		keeper_hp = minf(KEEPER_HP, keeper_hp + 0.3 * delta)


## Night left-click: use the selected ability at the cursor.
func use_ability(name: String, at: Vector2) -> bool:
	if phase != "night" or keeper_down > 0.0 or float(cooldowns[name]) > 0.0:
		return false
	var spec: Dictionary = ABILITIES[name]
	var kp: Vector2 = keeper["pos"]
	match name:
		"flare":
			# Lights an area for a while and frightens everyone in it.
			if kp.distance_to(at) > float(spec["range"]):
				at = kp + (at - kp).normalized() * float(spec["range"])
			_flares.append({"p": at, "t": float(spec["seconds"])})
			_scare(at, float(spec["radius"]), true)
			_tracers.append({"a": kp, "b": at, "t": 0.3, "color": Color("#ff7a2f")})
		"charge":
			# Dash toward the cursor, bowling over everything on the way.
			var dir := (at - kp).normalized()
			var end := kp
			for k: int in range(int(float(spec["range"]) * 4.0)):
				var nxt := end + dir * 0.25
				if not _open(nxt):
					break
				end = nxt
			var w: float = spec["width"]
			var hit: Array[int] = []
			for i: int in range(n):
				var q := Geometry2D.get_closest_point_to_segment(pos[i], kp, end)
				if q.distance_squared_to(pos[i]) <= w * w:
					hit.append(i)
			hit.reverse()
			for i: int in hit:
				_kill(i, (pos[i] - kp).normalized().lerp(dir, 0.5).normalized(), 1.8)
			_scare(end, 2.5, true)
			keeper["pos"] = end
			_keeper_path.clear()
			_blasts.append({"p": end, "t": 0.0, "r": 1.2})
		"fix":
			var r: float = spec["radius"]
			var fixed := 0
			for c: Vector2i in structures:
				if Vector2(c).distance_to(kp) <= r:
					var st: Dictionary = structures[c]
					st["hp"] = minf(float(st["max_hp"]), float(st["hp"]) + float(st["max_hp"]) * float(spec["share"]))
					fixed += 1
			if fixed == 0:
				return false
			_repath_dirty = true
			_blasts.append({"p": kp, "t": 0.0, "r": r})
	cooldowns[name] = float(spec["cooldown"])
	return true


func _move_keeper(delta: float) -> void:
	if keeper_down > 0.0:
		return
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


# --- Frame ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	_pan_with_keys(delta)
	map.time += delta
	if _note_t > 0.0:
		_note_t -= delta
	if phase == "night" and not _paused and not _help.visible:
		for _r: int in range(_speed):
			_night_frame(delta)
	_move_keeper(delta)
	_update_darkness(delta)
	_upload()
	_upload_corpses()
	_fx.queue_redraw()
	_refresh_hud()


## Fades the dark in at night and out at dawn, and lists this frame's lights:
## fixed ones first, then flashes, so the shader's cap drops flashes first.
func _update_darkness(delta: float) -> void:
	var target := 1.0 if phase == "night" else 0.0
	_dark.amount = move_toward(_dark.amount, target, delta / 2.5)
	_dark.begin_frame()
	if _dark.amount > 0.0:
		var half := Vector2(8, 8)
		_dark.add_light(Vector2(map.beacon) * TILE + half, 3.5 * TILE, 0.9)
		_dark.add_light(Vector2(keeper["pos"]) * TILE + half, 4.0 * TILE, 1.0)
		for c: Vector2i in lights:
			_dark.add_light(Vector2(c) * TILE + half, float(BUILD["light"]["radius"]) * 1.25 * TILE, 1.0)
		for t: Dictionary in turrets:
			_dark.add_light(Vector2(t["pos"]) * TILE + half, 1.4 * TILE, 0.6)
		for cat: Dictionary in catapults:
			_dark.add_light(Vector2(cat["pos"]) * TILE + half, 1.4 * TILE, 0.6)
		for f: Dictionary in _flares:
			_dark.add_light(Vector2(f["p"]) * TILE + half, float(ABILITIES["flare"]["radius"]) * 1.3 * TILE, clampf(float(f["t"]), 0.0, 1.0))
		for bl: Dictionary in _blasts:
			_dark.add_light(Vector2(bl["p"]) * TILE + half, 3.5 * TILE, 1.0 - float(bl["t"]) / 0.6)
		for f: Dictionary in _tracers:
			_dark.add_light(Vector2(f["a"]) * TILE + half, 2.0 * TILE, 0.8)
	_dark.end_frame()


func _night_frame(delta: float) -> void:
	_frame += 1
	_night_time += delta
	_spawn_tick(delta)
	scare_cooldown = maxf(0.0, scare_cooldown - delta)
	var per := ceili(float(n) / SLICES)
	_step(mini(_slice * per, n), mini((_slice + 1) * per, n), 1.0 / SIM_HZ)
	_slice = (_slice + 1) % SLICES
	if _slice == 0:
		for k: int in range(shock.size()):
			shock[k] *= SHOCK_DECAY
	_danger_decay_t += delta
	if _danger_decay_t >= 1.0:
		_danger_decay_t -= 1.0
		planner.decay_danger(DANGER_DECAY)
	if _repath_dirty:
		_build_flow()
	else:
		# Keep re-planning, one field at a time, so routes follow the danger
		# and the damage done to walls without a big hitch.
		_replan_wait -= 1
		if _replan_wait <= 0:
			_replan_wait = REPLAN_FRAMES
			_plan_field(_replan_next)
			_replan_next = (_replan_next + 1) % flows.size()
	for s: Dictionary in turrets:
		_shoot(s, delta, Color("#ffe27a"))
	_update_keeper(delta)
	if keeper_down <= 0.0:
		_shoot(keeper, delta, Color("#9fd0ff"))
	_update_catapults(delta)
	_update_lights(delta)
	_update_corpses(delta)
	for f: Dictionary in _tracers:
		f["t"] = float(f["t"]) - delta
	_tracers = _tracers.filter(func(f: Dictionary) -> bool: return float(f["t"]) > 0.0)
	for f: Dictionary in _splats:
		f["t"] = float(f["t"]) - delta
	_splats = _splats.filter(func(f: Dictionary) -> bool: return float(f["t"]) > 0.0)
	if beacon_hp <= 0:
		phase = "lost"
		_say("The beacon went dark on night %d. Press N for a new game." % night)
		_refresh_ui()
	elif to_spawn <= 0 and n == 0:
		_end_night()


func _upload() -> void:
	_mm.visible_instance_count = n
	if n == 0:
		return
	var buf := _mm.buffer
	if buf.size() != CAPACITY * 16:
		buf.resize(CAPACITY * 16)
	var frame := int(map.time * 6.0)
	var k := 0
	for i: int in range(n):
		var a := prev[i]
		var p := a.lerp(pos[i], clampf(float(_frame - stepped_at[i] + 1) / SLICES, 0.0, 1.0))
		var alpha := clampf((_night_time - born[i]) / FADE, 0.0, 1.0)
		if fleeing[i]:
			alpha = minf(alpha, clampf((SCATTER_SECONDS - flee_t[i]) / FADE, 0.0, 1.0))
		var scared := fleeing[i] == 1
		var sc := 1.9 if boss[i] else 1.0
		buf[k] = sc; buf[k + 1] = 0.0; buf[k + 2] = 0.0; buf[k + 3] = p.x * TILE + 8.0
		buf[k + 4] = 0.0; buf[k + 5] = sc; buf[k + 6] = 0.0; buf[k + 7] = p.y * TILE + 4.0 - (sc - 1.0) * 6.0
		var tint := 1.25 if scared else 1.0
		var blue := 0.8 if scared else 1.0
		if scout[i] != 0:
			tint = 1.3   # scouts: pale yellow, easy to pick out
			blue = 0.55
		var green := tint
		if fury[i] > 0.0 and scout[i] == 0:
			tint = 1.3   # furious: a red flush
			green = 0.75
			blue = 0.7
		buf[k + 8] = tint; buf[k + 9] = green; buf[k + 10] = blue; buf[k + 11] = alpha
		buf[k + 12] = float((frame + i) % 2 + 4) if scared else float((frame + i) % 4)
		buf[k + 13] = float(kind[i])
		buf[k + 14] = 1.0 if pos[i].x < a.x else 0.0
		buf[k + 15] = 0.0
		k += 16
	_mm.buffer = buf


func _draw_fx() -> void:
	var bp := Vector2(map.beacon) * TILE + Vector2(8, 5)
	var blink := 0.5 + 0.5 * sin(map.time * 3.0)
	_fx.draw_circle(bp, 3.0, Color("#ffd23a", 0.6 + 0.4 * blink))
	_fx.draw_circle(bp, 14.0, Color("#ffd23a", 0.10 * blink))
	if planner != null:
		# Where the horde has learned it's dangerous: careful raiders avoid it.
		# By day this is what survivors told it about your defences.
		var danger: PackedFloat32Array = planner.danger
		var known: PackedFloat32Array = planner.known
		for i: int in range(danger.size()):
			var dv := known[i] + (danger[i] if phase == "night" else 0.0)
			if dv > 0.4:
				var dc := grid.cell_at_index(i)
				_fx.draw_rect(Rect2(Vector2(dc) * TILE, Vector2(TILE, TILE)), Color(0.85, 0.15, 0.1, minf(0.22, dv * 0.04)))
	for f: Dictionary in _splats:
		var p: Vector2 = f["p"] * TILE + Vector2(8, 10)
		var al := clampf(float(f["t"]) / 2.0, 0.0, 0.75)
		_fx.draw_circle(p, 2.5, Color(0.42, 0.06, 0.05, al))
		_fx.draw_circle(p + Vector2(2, 1), 1.5, Color(0.42, 0.06, 0.05, al))
	for s: Dictionary in turrets:
		var p: Vector2 = s["pos"] * TILE + Vector2(8, 8)
		if phase == "day":
			_fx.draw_arc(p, float(s["range"]) * TILE, 0.0, TAU, 64, Color(0.2, 0.25, 0.3, 0.25), 1.0)
		var aim: float = s.get("aim", -PI / 2.0)
		if s.get("mg", false):
			# Sandbagged nest with twin barrels.
			_fx.draw_circle(p, 8.5, INK)
			_fx.draw_circle(p, 7.0, Color("#a39672"))
			_fx.draw_circle(p, 4.5, Color("#7d7259"))
			var side := Vector2.from_angle(aim + PI / 2.0) * 1.5
			for o: Vector2 in [side, -side]:
				var tip := p + o + Vector2.from_angle(aim) * 10.0
				_fx.draw_line(p + o, tip, INK, 2.5)
		else:
			_fx.draw_rect(Rect2(p - Vector2(8, 8), Vector2(16, 16)), INK)
			_fx.draw_rect(Rect2(p - Vector2(6, 6), Vector2(12, 12)), Color("#7b8087"))
			_fx.draw_rect(Rect2(p - Vector2(6, 6), Vector2(12, 2)), Color("#959aa1"))
			var tip := p + Vector2.from_angle(aim) * 9.0
			_fx.draw_line(p, tip, INK, 4.0)
			_fx.draw_line(p, tip - Vector2.from_angle(aim), Color("#4a4e54"), 2.0)
		_fx.draw_circle(p, 4.5, INK)
		_fx.draw_circle(p, 3.5, Color("#5b6067"))
	for c: Vector2i in lights:
		var p := Vector2(c) * TILE + Vector2(8, 8)
		var lr := float(BUILD["light"]["radius"]) * TILE
		if phase == "night":
			var flick := 0.9 + 0.1 * sin(map.time * 13.0 + c.x)
			_fx.draw_circle(p, lr, Color(1.0, 0.92, 0.6, 0.10 * flick))
			_fx.draw_circle(p, lr * 0.6, Color(1.0, 0.92, 0.6, 0.08 * flick))
		else:
			_fx.draw_arc(p, lr, 0.0, TAU, 48, Color(0.6, 0.5, 0.1, 0.3), 1.0)
		_fx.draw_rect(Rect2(p - Vector2(6, 6), Vector2(12, 12)), INK)
		_fx.draw_rect(Rect2(p - Vector2(4, 4), Vector2(8, 8)), Color("#6c7177"))
		_fx.draw_circle(p, 3.5, INK)
		_fx.draw_circle(p, 2.5, Color("#ffe9a0"))
	for c: Vector2i in mines:
		var p := Vector2(c) * TILE + Vector2(8, 8)
		_fx.draw_circle(p, 3.0, INK)
		_fx.draw_circle(p, 2.0, Color("#5b5348"))
		if fmod(map.time, 1.0) < 0.5:
			_fx.draw_rect(Rect2(p - Vector2(0.5, 0.5), Vector2(1, 1)), Color("#ff4a2f"))
	for cat: Dictionary in catapults:
		var p: Vector2 = cat["pos"] * TILE + Vector2(8, 8)
		if phase == "day":
			_fx.draw_arc(p, float(BUILD["catapult"]["range"]) * TILE, 0.0, TAU, 96, Color(0.35, 0.2, 0.1, 0.25), 1.0)
		# A wooden frame with a throwing arm that snaps forward when it fires.
		_fx.draw_rect(Rect2(p - Vector2(8, 8), Vector2(16, 16)), INK)
		_fx.draw_rect(Rect2(p - Vector2(6, 6), Vector2(12, 12)), Color("#8a5f35"))
		_fx.draw_rect(Rect2(p - Vector2(6, 1), Vector2(12, 2)), Color("#6b4626"))
		var aim: float = cat.get("aim", -PI / 2.0)
		var arm_len := 4.0 + 7.0 * float(cat["arm"])
		var arm_dir := Vector2.from_angle(aim + PI * (1.0 - float(cat["arm"])) * 0.6)
		_fx.draw_line(p, p + arm_dir * arm_len, INK, 4.0)
		_fx.draw_line(p, p + arm_dir * (arm_len - 1.0), Color("#b0844f"), 2.0)
		if float(cat["cooldown"]) < 0.8:
			_fx.draw_circle(p - arm_dir * 3.0, 2.5, INK)
			_fx.draw_circle(p - arm_dir * 3.0, 1.6, Color("#8f8a82"))
	for bo: Dictionary in _boulders:
		var f := float(bo["t"]) / float(bo["dur"])
		var gp: Vector2 = Vector2(bo["from"]).lerp(bo["to"], f) * TILE + Vector2(8, 8)
		var hgt := sin(f * PI) * 48.0
		_fx.draw_circle(gp, 3.0, Color(0, 0, 0, 0.25))
		_fx.draw_circle(gp - Vector2(0, hgt), 3.5, INK)
		_fx.draw_circle(gp - Vector2(0, hgt), 2.6, Color("#9a958c"))
	for bl: Dictionary in _blasts:
		var p: Vector2 = Vector2(bl["p"]) * TILE + Vector2(8, 8)
		var f := float(bl["t"]) / 0.6
		var rr := float(bl.get("r", 1.6)) * TILE * (0.4 + f)
		_fx.draw_circle(p, rr, Color(0.75, 0.7, 0.62, 0.45 * (1.0 - f)))
		_fx.draw_arc(p, rr, 0.0, TAU, 32, Color(0.95, 0.9, 0.8, 0.8 * (1.0 - f)), 2.0)
	for c: Vector2i in structures:
		var st: Dictionary = structures[c]
		if float(st["hp"]) < float(st["max_hp"]):
			var hb := Vector2(c) * TILE + Vector2(1, -5)
			_fx.draw_rect(Rect2(hb - Vector2(1, 1), Vector2(16, 4)), INK)
			_fx.draw_rect(Rect2(hb, Vector2(14.0 * float(st["hp"]) / float(st["max_hp"]), 2)), Color("#d9643a"))
	if phase == "night":
		for i: int in range(n):
			if boss[i]:
				var wp := pos[i] * TILE + Vector2(8, -18)
				_fx.draw_rect(Rect2(wp - Vector2(13, 1), Vector2(26, 5)), INK)
				_fx.draw_rect(Rect2(wp - Vector2(12, 0), Vector2(24.0 * hp[i] / WARLORD_HP, 3)), Color("#d9643a"))
				_fx.draw_arc(pos[i] * TILE + Vector2(8, 8), WARLORD_RALLY * TILE, 0.0, TAU, 64, Color(0.85, 0.2, 0.15, 0.35), 1.0)
	for f: Dictionary in _flares:
		var fp: Vector2 = Vector2(f["p"]) * TILE + Vector2(8, 8)
		_fx.draw_circle(fp, 3.0 + sin(map.time * 20.0), Color("#ffb347"))
		_fx.draw_circle(fp, 1.5, Color.WHITE)
	# The keeper: a pawn in blue with a ring so you can always find them.
	var kp: Vector2 = keeper["pos"] * TILE + Vector2(8, 8)
	if keeper_down > 0.0:
		kp = Vector2(-1000, -1000)
	elif keeper_hp < KEEPER_HP:
		_fx.draw_rect(Rect2(kp + Vector2(-8, -12), Vector2(16, 3)), INK)
		_fx.draw_rect(Rect2(kp + Vector2(-7, -11), Vector2(14.0 * keeper_hp / KEEPER_HP, 1)), Color("#5fd35f"))
	_fx.draw_arc(kp + Vector2(0, 4), 7.0, 0.0, TAU, 24, Color("#3f74d8", 0.8), 1.0)
	_fx.draw_circle(kp + Vector2(0, 6), 4.0, Color(0, 0, 0, 0.25))
	_fx.draw_circle(kp + Vector2(0, 2), 4.6, INK)
	_fx.draw_circle(kp + Vector2(0, 2), 3.6, Color("#3f74d8"))
	_fx.draw_circle(kp - Vector2(0, 3), 3.9, INK)
	_fx.draw_circle(kp - Vector2(0, 3), 2.9, Color("#e2b08a"))
	for f: Dictionary in _tracers:
		_fx.draw_line(f["a"] * TILE + Vector2(8, 6), f["b"] * TILE + Vector2(8, 6), f["color"], 1.0)
	if phase == "day":
		# Where tonight's horde comes from, and how many.
		var per_point := WAVE_SIZE[night - 1] / spawn_points.size()
		for sp: Vector2i in spawn_points:
			# The route the bulk of the horde will take from here (grunts' field).
			var cell := sp
			var pts := PackedVector2Array([Vector2(cell) * TILE + Vector2(8, 8)])
			for _k: int in range(400):
				var d: Vector2 = flows[_field_of(0, 5)][grid.index_of(cell)]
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
			var ti := spawn_points.find(sp)
			var tv: int = _temper[ti] if ti >= 0 and ti < _temper.size() else 0
			var mood := "bloodthirsty" if tv <= -2 else ("wary" if tv >= 1 else "steady")
			_fx.draw_string(ThemeDB.fallback_font, p + Vector2(10, -6), "~%d %s" % [per_point, mood],
				HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#ffe0d0"))
		if grid.in_bounds(_hover):
			var r := Rect2(Vector2(_hover) * TILE, Vector2(TILE, TILE))
			var ok := false
			match tool:
				"sell":
					ok = structures.has(_hover) or mines.has(_hover)
				"repair":
					ok = repair_cost(_hover) > 0 and scrap >= repair_cost(_hover)
				_:
					ok = can_place(tool, _hover)
			if tool == "repair" and repair_cost(_hover) > 0:
				_fx.draw_string(ThemeDB.fallback_font, Vector2(_hover) * TILE + Vector2(16, -2), "%d" % repair_cost(_hover),
					HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)
			if tool == "light" and ok:
				_fx.draw_arc(Vector2(_hover) * TILE + Vector2(8, 8), float(BUILD["light"]["radius"]) * TILE, 0.0, TAU, 48, Color(1, 1, 0.7, 0.4), 1.0)
			_fx.draw_rect(r, Color(1, 1, 1, 0.8) if ok else Color(1, 0.3, 0.2, 0.8), false, 1.0)
			if (tool == "turret" or tool == "catapult" or tool == "mg") and ok:
				_fx.draw_arc(r.get_center(), float(BUILD[tool]["range"]) * TILE, 0.0, TAU, 96, Color(1, 1, 1, 0.3), 1.0)
			if tool == "catapult" and ok:
				_fx.draw_arc(r.get_center(), float(BUILD["catapult"]["min_range"]) * TILE, 0.0, TAU, 32, Color(1, 0.4, 0.3, 0.4), 1.0)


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
		["wall", "Wall %d" % BUILD["wall"]["cost"], _set_tool.bind("wall")],
		["turret", "Turret %d" % BUILD["turret"]["cost"], _set_tool.bind("turret")],
		["catapult", "Catapult %d" % BUILD["catapult"]["cost"], _set_tool.bind("catapult")],
		["mg", "MG %d" % BUILD["mg"]["cost"], _set_tool.bind("mg")],
		["light", "Light %d" % BUILD["light"]["cost"], _set_tool.bind("light")],
		["mine", "Mine %d" % BUILD["mine"]["cost"], _set_tool.bind("mine")],
		["repair", "Repair", _set_tool.bind("repair")],
		["sell", "Sell", _set_tool.bind("sell")],
		["start", "Start night", _start_night],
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
	for t: String in ["wall", "turret", "catapult", "mg", "light", "mine", "repair", "sell"]:
		_buttons[t].toggle_mode = true
	_help = _make_help_card()
	layer.add_child(_help)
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
A rescue ship is coming, guided by your beacon. It lands after the eighth night. The horde sends [color=#e8e08a]scouts[/color] (pale yellow) ahead to find your defences, and works out roughly where your guns must be from where its raiders die. Each spawn point's warband has its own temper (shown by day: bloodthirsty, steady or wary), and raiders walk at different paces. Reckless raiders go out of their way to wreck guns and lights they pass. Sometimes a slaughter makes the raiders around it [color=#e07a6a]furious[/color] (red flush) instead of afraid: they stop fearing and push through that same spot for a while. Raiders who get away (routed, or scouts back home) tell the horde what they saw: the more survivors, the more it knows next night (red on the map by day). Old knowledge fades, so moving your guns fools it. On nights 4 and 8 a [color=#d47a6a]warlord[/color] comes: he never panics and rallies raiders round him (red circle). Kill him and the horde breaks. Each night a horde walks in from the map edges and heads for the beacon (centre). Every raider that touches it takes 1 HP. At 0 you lose.

[b]DAY[/b]  (time is stopped, take your time)
[color=#ff9a80]Red markers[/color] = where tonight's horde comes from. [color=#ff9a80]Red line[/color] = the route it will walk.
[b]1[/b] Wall (2 scrap): blocks the way. The horde walks round it, or breaks it if the detour is long.
[b]2[/b] Turret (30): shoots on its own at anything in its circle.
[b]3[/b] Catapult (60): lobs a boulder into the thickest crowd in its big circle and sends bodies flying. Slow, and can't hit close (inner red ring).
[b]4[/b] MG nest (70): a hail of fire at short range. Deadly on a packed lane, wasted in the open.
[b]5[/b] Floodlight (40): lights up the dark, and raiders in its glow keep getting frightened.
[b]6[/b] Mine (15): hidden; blows up the first raider to step on it, and its friends.
[b]7[/b] Repair: restore a damaged building (the price shows by the cursor).   [b]8[/b] Sell: scrap back.
Left-click places; hold and drag to build a line. Watch the red line bend as you build: lead the horde past your turrets.
[b]Enter[/b] starts the night.

[b]RAIDERS[/b]  [color=#c9b38a]grunt[/color] (the crowd)  [color=#d47a6a]brute[/color] (tough, smashes walls)  [color=#9fb27f]sniper[/color] (shoots your turrets from 5 tiles)  [color=#aab0bb]officer[/color] (calms the raiders round him: kill him first)  [color=#e39a52]sapper[/color] (from night 2: runs at a wall and blows it up)

[b]NIGHT[/b]
Turrets and your keeper (blue) fire on their own. Kills pay scrap and frighten nearby raiders; frightened ones turn pale, run for the edge and leave.
Every raider has a personality from reckless to careful. Where they die and get shot, the ground turns [color=#ff9a80]red[/color] (danger): careful raiders reroute round it, reckless ones charge on.
Your keeper can be hurt by raiders who reach them; at 0 they go down and get back up at the beacon after 8 s.
Abilities: [b]1[/b] Flare (lights an area and scares everyone in it)  [b]2[/b] Charge (dash, bowling raiders over)  [b]3[/b] Fix (repairs buildings round the keeper).
[b]Left-click[/b]: use the selected ability
[b]Right-click[/b]: move the keeper    [b]Space[/b]: pause    [b]F[/b]: fast

Camera: WASD or arrows, mouse wheel to zoom, middle-drag to pan.  [b]N[/b]: new game

[color=#ffd23a]Press H or click to close[/color]"""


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
	var day := phase == "day"
	var cm := map as ColonyMapScript
	if cm != null and cm.show_grid != day:
		cm.show_grid = day
		cm.queue_redraw()
	for t: String in ["wall", "turret", "catapult", "mg", "light", "mine", "repair", "sell", "start"]:
		_buttons[t].visible = day
	for t: String in ["wall", "turret", "catapult", "mg", "light", "mine", "repair", "sell"]:
		_buttons[t].button_pressed = tool == t
	_buttons["start"].text = "Start night %d" % night
	_buttons["pause"].visible = phase == "night"
	_buttons["speed"].visible = phase == "night"
	_buttons["pause"].text = "Resume" if _paused else "Pause"
	_buttons["speed"].text = "%dx" % _speed


func _refresh_hud() -> void:
	var left := NIGHTS - night + (0 if phase == "night" else 1)
	var t := "Night %d/%d   Ship lands in %d night%s   Scrap %d   Beacon %d/%d" % [night, NIGHTS, left, "" if left == 1 else "s", floori(scrap), maxi(0, beacon_hp), BEACON_HP]
	if phase == "night":
		var scared := 0
		for f: int in fear:
			scared += f
		t += "   Raiders %d (+%d)   Panic %d   Kills %d" % [n, to_spawn, scared, kills]
		t += "   Keeper %s" % ("DOWN %ds" % ceili(keeper_down) if keeper_down > 0.0 else "%d/%d" % [ceili(keeper_hp), int(KEEPER_HP)])
	t += "   %d FPS" % Engine.get_frames_per_second()
	_hud.text = t
	var help := ""
	match phase:
		"day":
			help = "Left-click: %s   Right-click: move keeper   1-8: tools   Enter: night   WASD/wheel: camera" % (
				tool if tool in ["sell", "repair"] else "build %s" % tool)
		"night":
			var parts: Array[String] = []
			for k: Array in [["flare", "1 Flare"], ["charge", "2 Charge"], ["fix", "3 Fix"]]:
				var cd := float(cooldowns[k[0]])
				var label: String = k[1] + (" %ds" % ceili(cd) if cd > 0.0 else "")
				parts.append(("[%s]" % label) if ability == k[0] else label)
			help = "%s   Left-click: use   Right-click: move keeper   Space: pause   F: fast" % "  ".join(parts)
		_:
			help = "N: new game"
	_msg.text = _note if _note_t > 0.0 else help


func _say(text: String) -> void:
	_note = text
	_note_t = 6.0


func _set_tool(t: String) -> void:
	tool = t
	_refresh_ui()


func _toggle_pause() -> void:
	_paused = not _paused
	_refresh_ui()


func _toggle_speed() -> void:
	_speed = 2 if _speed == 1 else 1
	_refresh_ui()


# --- Input ---------------------------------------------------------------------------

func _apply_tool(c: Vector2i) -> void:
	match tool:
		"sell":
			_sell(c)
		"repair":
			_repair(c)
		_:
			if can_place(tool, c):
				_place(tool, c)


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
		if _painting and phase == "day":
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
			_build_flow()
		elif button.pressed and button.button_index == MOUSE_BUTTON_LEFT:
			if phase == "day":
				_painting = true
				_paint_last = c
				_apply_tool(c)
				_refresh_ui()
			elif phase == "night":
				use_ability(ability, get_global_mouse_position() / TILE - Vector2(0.5, 0.5))
		elif button.pressed and button.button_index == MOUSE_BUTTON_RIGHT:
			var from := Vector2i(Vector2(keeper["pos"]).round())
			if grid.in_bounds(c) and grid.is_passable(c):
				_keeper_path = grid.find_path(from, c)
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
		KEY_1 when phase == "night":
			ability = "flare"
		KEY_2 when phase == "night":
			ability = "charge"
		KEY_3 when phase == "night":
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
		KEY_ENTER, KEY_KP_ENTER:
			_start_night()
		KEY_SPACE:
			_toggle_pause()
		KEY_F:
			_toggle_speed()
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
