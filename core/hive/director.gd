class_name HiveDirector
extends RefCounted
## The Director: plans each night as a doctrine from the playbook (below),
## runs it with squads, and changes it within seconds when an attack fails.
##
## A night: at dawn it picks a doctrine (the night preview says so in a
## word). At dusk it scores the 12 sectors round the beacon by how costly the
## way in looks from what the swarm knows, and gives each of the doctrine's
## squads a sector. The wave is not a stream any more: it waits off the map as
## a reserve and is released in bursts, squad by squad, so the night has
## lulls and surges. A squad marches round the outside to its staging point,
## out of your guns' reach, and attacks when its doctrine says (on arrival,
## once massed, or together with another squad).
##
## Every 2 s an attacking squad is scored: losses in the last few seconds
## against the ground it gained. When it is being slaughtered for nothing it
## pivots at once, without pulling back: it slides to the next weaker sector,
## swaps in the right tool (crushers and bloaters for walls), or throws in the
## reserve when it was close. Each pivot is announced, and the place it failed
## is remembered for the rest of the night. Late in the night whatever is left
## storms the weakest sector.
##
## Each alien's `group` is its squad and `holding` its part: 0 on its own
## (stance AI), 1 waiting at the staging point, 2 attacking, 3 marching.

const SECTORS := 12
const RING := 15.0                 # tiles from the beacon where sectors are compared
const STAGE_MARGIN := 4.0          # tiles outside the defences' reach
const STAGE_RADIUS := 5.0
const ARRIVED := 2.5               # route cost under which a marcher has arrived
const KEEP_OUT := 0.65             # share of RING kept clear when marching round
const MARCH_SPEED := 1.5           # marching squads move this much faster than a walk
const RELEASE_RATE := 260.0        # aliens per second at most, per squad
const RELEASE_SECONDS := 8.0       # a squad comes out over about this long
const MASSED_SHARE := 0.7          # of a squad's released aliens, to go
const MASS_WAIT := 10.0            # seconds after the first arrives, then go anyway
const SYNC_WAIT := 14.0
const EVAL_EVERY := 2.0
const LOSS_WINDOW := 6.0           # losses fade with this time constant
const FAIL_MIN := 10.0             # losses in the window that can mean failure
const FAIL_SHARE := 0.3            # ...or this share of the squad
const FAIL_PROGRESS := 2.0         # tiles gained in the window that still counts
const PIVOT_COOLDOWN := 8.0
const CLOSE := 4                   # route steps from the beacon that count as close
const FAIL_COST := 60.0            # sector cost added for each failure tonight
const KILLBOX_RADIUS := 6.0
const KILLBOX_FEAR := 8.0
const STORM_AT := 80.0             # seconds into the night: the rest storms
const STORM_LATEST := 140.0        # ...everything left goes by now regardless

## The playbook. Each squad: role, which sector (pick), share of the wave,
## when it's released (s), and when it attacks (go). Picks: "cheap:N" the
## Nth cheapest sector, "far:N" the cheapest one well away from squad N,
## "best_probe" the sector the probes did best at (decided at release).
## Go: "arrive" each attacks on reaching the staging point; "massed" waits
## for most of the squad; "sync" waits for every sync squad.
const PLAYBOOK := {
	"probe": {
		"title": "Probe", "from": 1,
		"tell": "They'll feel out your defences first.",
		"reserve": 0.3,
		"squads": [
			{"role": "probe", "pick": "cheap:0", "share": 0.1, "at": 0.0, "go": "arrive"},
			{"role": "probe", "pick": "cheap:1", "share": 0.1, "at": 3.0, "go": "arrive"},
			{"role": "probe", "pick": "cheap:2", "share": 0.1, "at": 6.0, "go": "arrive"},
			{"role": "main", "pick": "best_probe", "share": 0.4, "at": 22.0, "go": "arrive"},
		],
	},
	"probe_exploit": {
		"title": "Probe and exploit", "from": 2,
		"tell": "They'll test you, then hit where you're weakest.",
		"reserve": 0.3,
		"squads": [
			{"role": "probe", "pick": "cheap:0", "share": 0.08, "at": 0.0, "go": "arrive"},
			{"role": "probe", "pick": "cheap:1", "share": 0.08, "at": 2.0, "go": "arrive"},
			{"role": "probe", "pick": "cheap:2", "share": 0.08, "at": 4.0, "go": "arrive"},
			{"role": "main", "pick": "best_probe", "share": 0.46, "at": 18.0, "go": "massed"},
		],
	},
	"hammer": {
		"title": "Hammer", "from": 2,
		"tell": "They mean to hit one point, hard.",
		"reserve": 0.3,
		"squads": [
			{"role": "screen", "pick": "cheap:1", "share": 0.1, "at": 0.0, "go": "arrive"},
			{"role": "main", "pick": "cheap:0", "share": 0.6, "at": 2.0, "go": "massed"},
		],
	},
	"pincer": {
		"title": "Pincer", "from": 3,
		"tell": "They'll come from two sides at once.",
		"reserve": 0.3,
		"squads": [
			{"role": "main", "pick": "cheap:0", "share": 0.35, "at": 0.0, "go": "sync"},
			{"role": "main", "pick": "far:0", "share": 0.35, "at": 0.0, "go": "sync"},
		],
	},
}

var _sim_ref: WeakRef
## Tonight's (or tomorrow's) doctrine, picked at dawn.
var doctrine := "probe"
## Last nights' doctrines and how they went: [{night, doctrine, damage}].
var history: Array[Dictionary] = []
## The squads, in the order the doctrine made them, plus pivot reinforcements
## and the storm. HordeSim.bands points here.
var squads: Array[Dictionary] = []
var sector_cost := PackedFloat32Array()
var _fails := PackedInt32Array()       # per sector, failures tonight
var _queue: Array[Dictionary] = []     # releases under way: {squad, left, acc, rate}
var _reserve := 0                      # aliens held back for pivots and the storm
var _stormed := false
var _eval_t := 0.0
var _hp_at_dusk := 0
var _into := PackedFloat32Array()      # cost from each cell to the beacon
## Tonight's planned sector per doctrine squad, picked at dawn (-1: decided
## during the night), and the map-edge entry for each.
var _plan_sectors: Array[int] = []


func _init(p_sim: HordeSim) -> void:
	_sim_ref = weakref(p_sim)


# --- Dawn: the doctrine -------------------------------------------------------

## Picks tomorrow night's doctrine from what the swarm knows now, and says so.
func plan_night() -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	_score_sectors()
	var sorted := _sorted_sectors()
	var cheapest := sector_cost[sorted[0]]
	var median := sector_cost[sorted[SECTORS / 2]]
	var last: Dictionary = history.back() if not history.is_empty() else {}
	var failed_last: bool = not last.is_empty() and int(last["damage"]) <= 0
	if sim.night <= 1:
		doctrine = "probe"
	elif cheapest < median * 0.6 and not (failed_last and last["doctrine"] == "hammer"):
		doctrine = "hammer"
	elif sim.night >= 3 and absf(angle_difference(_angle(sorted[0]), _angle(sorted[1]))) > PI * 0.6 \
			and not (failed_last and last["doctrine"] == "pincer"):
		doctrine = "pincer"
	else:
		doctrine = "probe_exploit"
	var tell: String = PLAYBOOK[doctrine]["tell"]
	sim.wave_reason += (" " if sim.wave_reason != "" else "") + tell
	_plan_entries()


## Where each of tonight's squads will come in: a sector for each, and the
## map edge straight out from it, so the night preview shows the real sides.
func _plan_entries() -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	_plan_sectors.clear()
	squads.clear()
	var book: Dictionary = PLAYBOOK[doctrine]
	for spec: Dictionary in book["squads"]:
		var pick := String(spec["pick"])
		var k := _pick_sector(pick if pick != "best_probe" else "cheap:0")
		_plan_sectors.append(k)
		var sq := _new_squad("plan", k, 0, "")
		squads.append(sq)       # so "far:N" can see the earlier picks
	squads.clear()
	sim.spawn_points.clear()
	for k: int in _plan_sectors:
		var e := _edge_for(k)
		if not sim.spawn_points.has(e):
			sim.spawn_points.append(e)
	sim._temper.clear()
	for _k: int in range(sim.spawn_points.size()):
		sim._temper.append(sim._rng.randi_range(HordeSim.TEMPER_MIN, HordeSim.TEMPER_MAX))


## The map-edge cell straight out from the beacon through sector k.
func _edge_for(k: int) -> Vector2i:
	var sim: HordeSim = _sim_ref.get_ref()
	var best := Vector2i(-1, -1)
	var best_d := INF
	for c: Vector2i in sim._edge_cells:
		if sim.dist[sim.grid.index_of(c)] < 0:
			continue
		var d := absf(angle_difference((Vector2(c) - Vector2(sim.beacon)).angle(), _angle(k)))
		if d < best_d:
			best_d = d
			best = c
	return best if best.x >= 0 else (sim.spawn_points[0] if not sim.spawn_points.is_empty() else sim.beacon)


# --- Dusk: squads -------------------------------------------------------------

func night_started() -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	squads.clear()
	_queue.clear()
	_fails.resize(SECTORS)
	_fails.fill(0)
	_stormed = false
	_eval_t = 0.0
	_hp_at_dusk = sim.beacon_hp
	_score_sectors()
	var book: Dictionary = PLAYBOOK.get(doctrine, PLAYBOOK["probe"])
	var wave := sim.to_spawn
	var planned := 0
	for spec: Dictionary in book["squads"]:
		var count := roundi(float(spec["share"]) * wave)
		planned += count
		var sq := _new_squad(String(spec["role"]), -1, count, String(spec["go"]))
		sq["pick"] = spec["pick"]
		sq["at"] = float(spec["at"])
		squads.append(sq)
	_reserve = maxi(0, wave - planned)
	# The sectors picked at dawn, unless what was built today makes a
	# neighbour clearly better; "best_probe" waits for the probes.
	for j: int in range(squads.size()):
		var sq := squads[j]
		if String(sq["pick"]) == "best_probe":
			continue
		var k := _plan_sectors[j] if j < _plan_sectors.size() else _pick_sector(String(sq["pick"]))
		var alt := _slide_target(k, false)
		if sector_cost[alt] * 1.3 < sector_cost[k]:
			k = alt
		_aim(sq, k)


## Every frame at night: releases, go signals, scoring, pivots, the storm.
func tick(delta: float) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	var now := sim._night_time
	for sq: Dictionary in squads:
		var fade := exp(-delta / LOSS_WINDOW)
		sq["recent"] = float(sq["recent"]) * fade
		sq["where"] = Vector2(sq["where"]) * fade
		sq["wn"] = float(sq["wn"]) * fade
		sq["cd"] = maxf(0.0, float(sq["cd"]) - delta)
		if sq["state"] == "waiting" and now >= float(sq["at"]) and (String(sq["pick"]) != "best_probe" or _probes_done(now - float(sq["at"]))):
			if int(sq["sector"]) < 0:
				_aim(sq, _best_probed())
			_release(sq, int(sq["planned"]))
			sq["state"] = "marching"
		if sq["state"] == "marching" or sq["state"] == "staged":
			_maybe_go(sq, delta)
	_sync_go()
	_eval_t += delta
	if _eval_t >= EVAL_EVERY:
		_eval_t = 0.0
		for k: int in range(squads.size()):
			_evaluate(k)
	if not _stormed and (now >= STORM_AT or (now > 30.0 and _idle())) and (_reserve > 0 or sim.to_spawn > 0):
		_storm()
	elif _stormed and now >= STORM_LATEST and sim.to_spawn > 0 and _queue.is_empty():
		_storm()


## Spawns what the releases under way have due. Returns where the last one
## came in (for the overlord), or (-1, -1).
func spawn(delta: float) -> Vector2:
	var sim: HordeSim = _sim_ref.get_ref()
	var last := Vector2(-1, -1)
	for q: Dictionary in _queue:
		q["acc"] = float(q["acc"]) + float(q["rate"]) * delta
		var k: int = q["squad"]
		var sq := squads[k]
		while float(q["acc"]) >= 1.0 and int(q["left"]) > 0 and sim.to_spawn > 0 and sim.n < HordeSim.CAPACITY:
			q["acc"] = float(q["acc"]) - 1.0
			q["left"] = int(q["left"]) - 1
			sim.to_spawn -= 1
			sim._last_spawn = sim._night_time
			var entry: Vector2i = sq["entry"]
			var at := Vector2(entry) + Vector2(sim._rng.randf_range(-0.8, 0.8), sim._rng.randf_range(-0.8, 0.8))
			at = at.clamp(Vector2.ZERO, Vector2(HordeSim.MAP_W - 1, HordeSim.MAP_H - 1))
			if not sim._open(at):
				at = Vector2(entry)
			sim._add_raider(at)
			var i := sim.n - 1
			sim.group[i] = k
			sim.holding[i] = 3      # march to the staging point first
			if q.has("kinds"):
				var t := _roll_kind(q["kinds"])
				sim.kind[i] = t
				sim.hp[i] = HordeSim.TYPE_HP[t]
			sq["spawned"] = int(sq["spawned"]) + 1
			last = at
	_queue = _queue.filter(func(q: Dictionary) -> bool: return int(q["left"]) > 0)
	return last


## Alien i of squad k died at p.
func lost(k: int, p: Vector2) -> void:
	if k < 0 or k >= squads.size():
		return
	var sq := squads[k]
	sq["lost"] = int(sq["lost"]) + 1
	sq["recent"] = float(sq["recent"]) + 1.0
	sq["where"] = Vector2(sq["where"]) + p
	sq["wn"] = float(sq["wn"]) + 1.0


## Alien i of squad k reached its staging point. True: it attacks now
## (holding 2); false: it waits there for the squad (holding 1).
func arrived(k: int) -> bool:
	var sim: HordeSim = _sim_ref.get_ref()
	if k < 0 or k >= squads.size():
		return true
	var sq := squads[k]
	if sq["state"] == "assault":
		return true
	if sq["go"] == "arrive":
		sq["state"] = "assault"
		sq["since"] = sim._night_time
		sq["progress"] = []
		return true
	if sq["state"] == "marching":
		sq["state"] = "staged"
		sq["first_at"] = sim._night_time
	sq["gathered"] = int(sq["gathered"]) + 1
	return false


func night_ended() -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	history.append({"night": sim.night, "doctrine": doctrine, "damage": _hp_at_dusk - maxi(sim.beacon_hp, 0)})
	if history.size() > 8:
		history.pop_front()


func save_state() -> Dictionary:
	return {"doctrine": doctrine, "history": history.duplicate(true), "plan": _plan_sectors.duplicate()}


func load_state(d: Dictionary) -> void:
	doctrine = String(d.get("doctrine", "probe"))
	history.assign(d.get("history", []))
	_plan_sectors.assign(d.get("plan", []))


# --- Squads -------------------------------------------------------------------

func _new_squad(role: String, sector: int, planned: int, go: String) -> Dictionary:
	return {"role": role, "sector": sector, "planned": planned, "go": go, "state": "waiting",
		"pick": "", "at": 0.0, "entry": Vector2i(-1, -1), "cell": Vector2i(-1, -1), "stage": -1,
		"route": PackedFloat32Array(), "gathered": 0, "spawned": 0, "lost": 0, "recent": 0.0,
		"where": Vector2.ZERO, "wn": 0.0, "cd": 0.0, "pivots": 0, "first_at": -1.0,
		"progress": [], "weight": 1.0, "feint": false, "committed": false}


## Points squad sq at sector k: its staging point there, the route to it and
## the way in from the map edge.
func _aim(sq: Dictionary, k: int) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	sq["sector"] = k
	var stage := _stage_cell(k)
	sq["cell"] = stage
	sq["stage"] = sim.dist[sim.grid.index_of(stage)]
	sq["route"] = _route_to(stage)
	sq["gathered"] = 0
	sq["entry"] = _entry_for(k)


func _release(sq: Dictionary, count: int, kinds: Array = []) -> void:
	if count <= 0:
		return
	var q := {"squad": squads.find(sq), "left": count, "acc": 0.0,
		"rate": minf(RELEASE_RATE, maxf(20.0, count / RELEASE_SECONDS))}
	if not kinds.is_empty():
		q["kinds"] = kinds
	_queue.append(q)


func _maybe_go(sq: Dictionary, _delta: float) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	if sq["go"] != "massed" or sq["state"] != "staged":
		return
	var out := int(sq["spawned"]) - int(sq["lost"])
	var waited := sim._night_time - float(sq["first_at"])
	if int(sq["gathered"]) >= maxi(1, roundi(out * MASSED_SHARE)) and int(sq["spawned"]) >= int(sq["planned"]) * 0.9 or waited > MASS_WAIT:
		_go(squads.find(sq))


func _sync_go() -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	var ready := true
	var any := false
	var first := INF
	for sq: Dictionary in squads:
		if sq["go"] != "sync" or sq["state"] == "assault":
			continue
		any = true
		if sq["state"] != "staged":
			ready = false
			continue
		first = minf(first, float(sq["first_at"]))
		var out := int(sq["spawned"]) - int(sq["lost"])
		if int(sq["gathered"]) < roundi(out * 0.6):
			ready = false
	if any and (ready or sim._night_time - first > SYNC_WAIT):
		var size := 0
		for k: int in range(squads.size()):
			if squads[k]["go"] == "sync" and squads[k]["state"] != "assault":
				size += _go(k, false)
		if size >= 15:
			sim.messages.append("%d hit you from two sides at once!" % size)


## Squad k attacks: everyone waiting goes in, marchers attack on arrival.
func _go(k: int, say: bool = true) -> int:
	var sim: HordeSim = _sim_ref.get_ref()
	var sq := squads[k]
	sq["state"] = "assault"
	sq["since"] = sim._night_time
	sq["progress"] = []
	var count := 0
	for i: int in range(sim.n):
		if sim.group[i] == k and sim.holding[i] == 1:
			sim.holding[i] = 2
			sim.courage[i] = maxf(sim.courage[i], 0.9)
			count += 1
	sq["gathered"] = 0
	if count > 0:
		sim.hive.note("charge", k, sq["cell"], count)
	if count >= 15:
		sim.events.append(["roar", Vector2(sq["cell"])])
		if say:
			sim.messages.append("%d charging from the %s!" % [count, sim._side(sq["cell"])])
	return count


## Scores an attacking squad: is it getting anywhere for what it's losing?
func _evaluate(k: int) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	var sq := squads[k]
	if sq["state"] != "assault":
		return
	var alive := 0
	var members := 0
	var sum_d := 0.0
	var best_d := 1 << 30
	for i: int in range(sim.n):
		if sim.group[i] != k:
			continue
		members += 1
		if sim.holding[i] == 2 and not sim.fleeing[i]:
			var c := Vector2i(clampi(roundi(sim.pos[i].x), 0, HordeSim.MAP_W - 1), clampi(roundi(sim.pos[i].y), 0, HordeSim.MAP_H - 1))
			var d := sim.dist[sim.grid.index_of(c)]
			if d >= 0:
				alive += 1
				sum_d += d
				best_d = mini(best_d, d)
	var hist: Array = sq["progress"]
	var mean := sum_d / maxf(1.0, float(alive))
	hist.append(mean)
	if hist.size() > int(LOSS_WINDOW / EVAL_EVERY) + 1:
		hist.pop_front()
	if members == 0 and _queue_for(k) == 0:
		sq["state"] = "spent"
		return
	if alive == 0:
		return
	# Close to the beacon: throw in the reserve while it's working.
	if best_d <= CLOSE and not bool(sq["committed"]) and _reserve > 0:
		sq["committed"] = true
		var count := mini(_reserve, maxi(40, _reserve / 2))
		_reserve -= count
		_release(sq, count)
		sim.messages.append("They've broken in from the %s: more pour in behind!" % sim._side(sq["cell"]))
		sim.hive.note("commit", k, sq["cell"], count)
		return
	if float(sq["cd"]) > 0.0 or sim._night_time - float(sq.get("since", 0.0)) < 4.0 or hist.size() < 2:
		return
	var gained := float(hist[0]) - mean
	var losses := float(sq["recent"])
	if losses >= maxf(FAIL_MIN, FAIL_SHARE * (alive + losses)) and gained < FAIL_PROGRESS:
		_pivot(k, alive)


## Squad k is being slaughtered for nothing: change the plan now.
func _pivot(k: int, alive: int) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	var sq := squads[k]
	var from := int(sq["sector"])
	var from_cell: Vector2i = sq["cell"]
	sq["cd"] = PIVOT_COOLDOWN
	sq["pivots"] = int(sq["pivots"]) + 1
	if from >= 0:
		_fails[from] += 1
	# Remember where it died, so every route tonight bends round it.
	var at := Vector2(sim.beacon)
	if float(sq["wn"]) > 1.0:
		at = Vector2(sq["where"]) / float(sq["wn"])
		sim.planner.add_known(at, KILLBOX_RADIUS, KILLBOX_FEAR)
		sq["killbox"] = at
		sim._repath_dirty = true
	var cause := _cause(at)
	var side := sim._side(Vector2i(at.round()))
	sq["recent"] = 0.0
	sq["where"] = Vector2.ZERO
	sq["wn"] = 0.0
	_score_sectors()
	# Walls in the way: same place, the right tool. Survivors keep at it.
	if cause == "walls" and int(sq["pivots"]) == 1 and _reserve > 0 and sim.night >= 2:
		var count := mini(_reserve, maxi(30, roundi(alive * 0.5)))
		_reserve -= count
		var helpers := _new_squad("breakers", from, count, "arrive")
		helpers["cell"] = sq["cell"]
		helpers["stage"] = sq["stage"]
		helpers["route"] = sq["route"]
		helpers["entry"] = sq["entry"]
		helpers["state"] = "assault"
		helpers["since"] = sim._night_time
		squads.append(helpers)
		_release(helpers, count, [0.2, 0.45, 0.0, 0.05, 0.3])
		sim.messages.append("Your %s wall holds them. Crushers and bloaters are coming for it." % side)
		sim.hive.note("switch tool", k, from_cell, count)
		return
	# Slide to the next weaker sector; after two failures, the weakest anywhere.
	var to := _slide_target(from, int(sq["pivots"]) >= 3)
	var moved := 0
	_aim(sq, to)
	sq["state"] = "assault"     # they attack again as they arrive, no waiting
	sq["since"] = sim._night_time
	sq["progress"] = []
	for i: int in range(sim.n):
		if sim.group[i] == k and (sim.holding[i] == 2 or sim.holding[i] == 1):
			sim.holding[i] = 3
			if sim.fleeing[i]:
				sim._set_fleeing(i, false)
				sim.flee_t[i] = 0.0
			sim.courage[i] = maxf(sim.courage[i], 0.75)
			moved += 1
		elif sim.group[i] == k and sim.holding[i] == 3:
			moved += 1
	var to_side := sim._side(sq["cell"])
	var why := "Your %s wall holds them." % side if cause == "walls" else "Your %s %s are shredding them." % [side, cause]
	if to_side == side:
		sim.messages.append(why + " They shift along to try again.")
	else:
		sim.messages.append(why + " They slide %s." % to_side)
	sim.events.append(["roar", at])
	sim.hive.note("pivot", k, from_cell, moved, sq["cell"])


## Whatever is left storms the weakest sector, all at once.
func _storm() -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	_stormed = true
	_reserve = 0
	var count := sim.to_spawn - _queued()
	if count <= 0:
		return
	_score_sectors()
	var sq := _new_squad("storm", -1, count, "arrive")
	squads.append(sq)
	_aim(sq, _sorted_sectors()[0])
	sq["state"] = "assault"
	sq["since"] = sim._night_time
	_release(sq, count)
	sim.messages.append("The rest of the swarm storms the %s!" % sim._side(sq["cell"]))
	sim.hive.note("storm", squads.size() - 1, sq["cell"], count)


# --- Sectors ------------------------------------------------------------------

## How costly each sector's way in looks: the route cost from the ring to the
## beacon through what the swarm knows (danger, walls), plus tonight's failures.
func _score_sectors() -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	_into = sim.planner.costs_to_goal(sim.planner.enter_costs(HordeSim.FIELD_BREAK_MULT[0] * HordeSim.BREAK_COST, 3.0))
	sector_cost.resize(SECTORS)
	if _fails.size() != SECTORS:
		_fails.resize(SECTORS)
		_fails.fill(0)
	for k: int in range(SECTORS):
		var c := _ring_cell(k)
		var cost := INF if c.x < 0 else _into[sim.grid.index_of(c)]
		if is_inf(cost):
			cost = 1e6
		sector_cost[k] = cost + FAIL_COST * _fails[k]


func _sorted_sectors() -> Array[int]:
	var ks: Array[int] = []
	for k: int in range(SECTORS):
		ks.append(k)
	ks.sort_custom(func(a: int, b: int) -> bool: return sector_cost[a] < sector_cost[b])
	return ks


func _pick_sector(pick: String) -> int:
	var sorted := _sorted_sectors()
	var arg := int(pick.get_slice(":", 1))
	if pick.begins_with("cheap"):
		return sorted[mini(arg, SECTORS - 1)]
	if pick.begins_with("far"):
		var other := int(squads[arg]["sector"]) if arg < squads.size() else sorted[0]
		for k: int in sorted:
			if absf(angle_difference(_angle(k), _angle(other))) > PI * 0.5:
				return k
	return sorted[0]


## True when every probe has been attacking for a while (or is spent), or
## after waiting `waited` s anyway.
func _probes_done(waited: float) -> bool:
	var sim: HordeSim = _sim_ref.get_ref()
	if waited > 25.0:
		return true
	for sq: Dictionary in squads:
		if sq["role"] != "probe" or sq["state"] == "spent":
			continue
		if sq["state"] != "assault" or sim._night_time - float(sq.get("since", 0.0)) < 6.0:
			return false
	return true


## The sector the probes did best in: fewest lost for each one sent, or
## failing that the cheapest.
func _best_probed() -> int:
	var best := -1
	var best_rate := INF
	for sq: Dictionary in squads:
		if sq["role"] != "probe" or int(sq["spawned"]) < 5:
			continue
		var rate := float(sq["lost"]) / float(sq["spawned"]) + 0.3 * int(sq["pivots"])
		if rate < best_rate:
			best_rate = rate
			best = int(sq["sector"])
	_score_sectors()
	return best if best >= 0 else _sorted_sectors()[0]


## Where to go after failing at sector `from`: the cheapest of its
## neighbours (up to 3 sectors either side), or anywhere when `anywhere`.
func _slide_target(from: int, anywhere: bool) -> int:
	if from < 0 or anywhere:
		return _sorted_sectors()[0]
	var best := from
	var best_c := INF
	for off: int in [-3, -2, -1, 1, 2, 3]:
		var k := posmod(from + off, SECTORS)
		var c := sector_cost[k] + absi(off) * 4.0
		if c < best_c:
			best_c = c
			best = k
	return best


## Sector k's direction from the beacon: 0 is north, then clockwise, 30
## degrees each (the same numbering as core/hive/memory.gd).
func _angle(k: int) -> float:
	return TAU * k / SECTORS - PI / 2.0


## The first open, reachable cell along sector k's ray at about RING tiles.
func _ring_cell(k: int) -> Vector2i:
	var sim: HordeSim = _sim_ref.get_ref()
	var dir := Vector2.from_angle(_angle(k))
	for dr: float in [0.0, 2.0, -2.0, 4.0, -4.0, 6.0, 8.0]:
		var c := Vector2i((Vector2(sim.beacon) + dir * (RING + dr)).round())
		if sim.grid.in_bounds(c) and sim.dist[sim.grid.index_of(c)] >= 0:
			return c
	return Vector2i(-1, -1)


## Out along sector k's ray until clear of every known gun, catapult and
## light by STAGE_MARGIN.
func _stage_cell(k: int) -> Vector2i:
	var sim: HordeSim = _sim_ref.get_ref()
	var reach: Array = []
	for st: Dictionary in sim.turrets:
		reach.append([Vector2(st["pos"]), float(st["range"]) + STAGE_MARGIN])
	for st: Dictionary in sim.catapults:
		reach.append([Vector2(st["pos"]), 6.0 + STAGE_MARGIN])
	for c: Vector2i in sim.lights:
		reach.append([Vector2(c), sim.light_radius() + STAGE_MARGIN])
	var dir := Vector2.from_angle(_angle(k))
	var last := _ring_cell(k)
	for r: int in range(8, 60):
		var c := Vector2i((Vector2(sim.beacon) + dir * r).round())
		if not sim.grid.in_bounds(c):
			break
		if sim.dist[sim.grid.index_of(c)] < 0:
			continue
		last = c
		var hit := false
		for rr: Array in reach:
			if Vector2(c).distance_to(rr[0]) <= float(rr[1]):
				hit = true
				break
		if not hit and r >= RING * 0.8:
			return c
	return last if last.x >= 0 else sim.beacon


## Route costs to `stage` that keep out of the guns and round the outside of
## the base, never across the middle.
func _route_to(stage: Vector2i) -> PackedFloat32Array:
	var sim: HordeSim = _sim_ref.get_ref()
	var enter: PackedFloat32Array = sim.planner.enter_costs(1000.0, 6.0)
	var keep_out := RING * KEEP_OUT
	var b := sim.beacon
	for y: int in range(maxi(0, b.y - ceili(keep_out)), mini(HordeSim.MAP_H, b.y + ceili(keep_out) + 1)):
		for x: int in range(maxi(0, b.x - ceili(keep_out)), mini(HordeSim.MAP_W, b.x + ceili(keep_out) + 1)):
			var q := Vector2i(x, y)
			var dd := Vector2(q).distance_to(Vector2(b))
			if dd < keep_out:
				enter[sim.grid.index_of(q)] += 40.0 * (1.0 - dd / keep_out) + 5.0
	return sim.planner.costs_to_goal(enter, stage)


## The map-edge cell they come in by for sector k: tonight's entry point
## nearest that side.
func _entry_for(k: int) -> Vector2i:
	var sim: HordeSim = _sim_ref.get_ref()
	var best := sim.spawn_points[0] if not sim.spawn_points.is_empty() else Vector2i.ZERO
	var best_d := INF
	for sp: Vector2i in sim.spawn_points:
		var d := absf(angle_difference((Vector2(sp) - Vector2(sim.beacon)).angle(), _angle(k)))
		if d < best_d:
			best_d = d
			best = sp
	return best


## What killed them round p, in a word: the defence that dominates there.
func _cause(p: Vector2) -> String:
	var sim: HordeSim = _sim_ref.get_ref()
	var guns := 0
	var cats := 0
	var walls := 0
	for c: Vector2i in sim.structures:
		if Vector2(c).distance_to(p) > 7.0:
			continue
		match String(sim.structures[c]["kind"]):
			"turret", "mg":
				guns += 1
			"catapult":
				cats += 1
			"wall":
				walls += 1
	if walls >= 6 and walls > guns * 3:
		return "walls"
	if cats > guns:
		return "catapults"
	if guns > 0:
		return "guns"
	return "defences"


func _roll_kind(weights: Array) -> int:
	var sim: HordeSim = _sim_ref.get_ref()
	var r := sim._rng.randf()
	var acc := 0.0
	for j: int in range(weights.size()):
		acc += float(weights[j])
		if r <= acc:
			return j
	return 0


func _queue_for(k: int) -> int:
	var c := 0
	for q: Dictionary in _queue:
		if int(q["squad"]) == k:
			c += int(q["left"])
	return c


func _queued() -> int:
	var c := 0
	for q: Dictionary in _queue:
		c += int(q["left"])
	return c


## Nothing left fighting or about to: every squad spent or never released.
func _idle() -> bool:
	if not _queue.is_empty():
		return false
	for sq: Dictionary in squads:
		if sq["state"] == "marching" or sq["state"] == "staged" or sq["state"] == "assault":
			return false
		if sq["state"] == "waiting":
			return false
	return true
