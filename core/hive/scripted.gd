class_name HiveScripted
extends HiveDirector
## Experiment: a dumb, readable swarm. Instead of scoring sectors, pivoting
## and learning, the night runs a handful of hand-crafted strategies, picked
## at random, and switches to another one every 30-45 s. Each strategy says
## which sides the swarm comes from and how (all at once, massed, two sides
## together, brutes first, a feint). Every switch is announced and drawn as an
## arrow on the map.
##
## Pathing is hand-crafted too: a squad marches round the outside of the base
## to its side, then comes straight in at the beacon, smashing whatever stands
## in its way. It does not look for the cheapest gap.
##
## Squads, staging, releases and marching are the Director's (director.gd);
## this only replaces the decisions.

const PHASE_MIN := 30.0            # seconds a strategy runs, at least...
const PHASE_MAX := 45.0            # ...and at most
const PHASES := 4                  # the wave is split over this many strategies
const STRAIGHT_COST := 30.0        # per cell for straying off the straight line in
const STRAIGHT_WIDTH := 0.3        # radians either side of the bearing that count as straight
const STRAIGHT_BREAK := 0.15       # walls cost this share of the usual to smash through
const FEINT_DELAY := 8.0
const SIEGE_DELAY := 10.0
## Brutes and sappers, for a siege's first wave (weights by raider type).
const SIEGE_KINDS := [0.2, 0.5, 0.0, 0.0, 0.3]

## The strategies. Squads: side (offset from the strategy's main sector, in
## sectors of 30 degrees), share of the phase's aliens, delay before release
## (s), go ("arrive": attack on arrival; "massed": gather, then go together;
## "sync": every sync squad goes at once) and optional unit kinds.
const STRATEGIES := {
	"flood": {
		"title": "Flood",
		"tell": "from every side at once, straight in",
		"squads": [
			{"side": 0, "share": 0.25, "go": "arrive"},
			{"side": 3, "share": 0.25, "go": "arrive"},
			{"side": 6, "share": 0.25, "go": "arrive"},
			{"side": 9, "share": 0.25, "go": "arrive"},
		],
	},
	"spearhead": {
		"title": "Spearhead",
		"tell": "everything massed on the %s, then one charge",
		"squads": [
			{"side": 0, "share": 1.0, "go": "massed"},
		],
	},
	"pincer": {
		"title": "Pincer",
		"tell": "the %s and the opposite side, together",
		"squads": [
			{"side": 0, "share": 0.5, "go": "sync"},
			{"side": 6, "share": 0.5, "go": "sync"},
		],
	},
	"siege": {
		"title": "Siege",
		"tell": "brutes and sappers at your %s walls, the rest behind",
		"squads": [
			{"side": 0, "share": 0.35, "go": "arrive", "kinds": SIEGE_KINDS},
			{"side": 0, "share": 0.65, "go": "massed", "delay": SIEGE_DELAY},
		],
	},
	"feint": {
		"title": "Feint",
		"tell": "a small push on the %s, the real one opposite",
		"squads": [
			{"side": 0, "share": 0.25, "go": "arrive"},
			{"side": 6, "share": 0.75, "go": "massed", "delay": FEINT_DELAY},
		],
	},
}

var phase := 0                      # tonight's strategies so far
var _next_switch := 0.0             # night time of the next switch
var _main := 0                      # the current strategy's main sector
var _budget := 0                    # aliens per phase
var _opener := 0                    # the sector tonight's first strategy uses
var _pending: Array[Dictionary] = []  # delayed squads: {squad, at}


func title() -> String:
	return String(STRATEGIES.get(doctrine, {"title": doctrine})["title"])


## Dawn: tonight's opening strategy, at random. Says so, and that it changes.
func plan_night() -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	doctrine = _random_strategy("")
	_opener = sim._rng.randi_range(0, SECTORS - 1)
	var tell := "They open with %s: %s. Every 30-45 s they switch to another plan." % [title(), _tell(doctrine, _opener)]
	sim.wave_reason += (" " if sim.wave_reason != "" else "") + tell
	_plan_entries()


## They can come from anywhere tonight: four entries, one per side.
func _plan_entries() -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	squads.clear()
	sim.spawn_points.clear()
	for k: int in [0, 3, 6, 9]:
		var e := _edge_for(posmod(k + _opener, SECTORS))
		if not sim.spawn_points.has(e):
			sim.spawn_points.append(e)
	sim._temper.clear()
	for _k: int in range(sim.spawn_points.size()):
		sim._temper.append(sim._rng.randi_range(HordeSim.TEMPER_MIN, HordeSim.TEMPER_MAX))


func night_started() -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	squads.clear()
	_queue.clear()
	_pending.clear()
	_lanes.clear()
	_lanes_built = sim.structures.size()
	_fails.resize(SECTORS)
	_fails.fill(0)
	_reserve = 0
	_stormed = true             # no storm: the last strategy takes what's left
	_eval_t = 0.0
	_hp_at_dusk = sim.beacon_hp
	phase = 0
	_budget = ceili(float(sim.to_spawn) / PHASES)
	_start_phase(doctrine, _opener, false)


func tick(delta: float) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	var now := sim._night_time
	for p: Dictionary in _pending:
		if now >= float(p["at"]):
			var sq := squads[int(p["squad"])]
			_release(sq, int(sq["planned"]), sq.get("kinds", []) as Array)
			sq["state"] = "marching"
	_pending = _pending.filter(func(p: Dictionary) -> bool: return now < float(p["at"]))
	for sq: Dictionary in squads:
		sq["cd"] = maxf(0.0, float(sq["cd"]) - delta)
		if sq["state"] == "marching" or sq["state"] == "staged":
			_maybe_go(sq, delta)
	_sync_go()
	_eval_t += delta
	if _eval_t >= EVAL_EVERY:
		_eval_t = 0.0
		_refresh_lanes()
		for k: int in range(squads.size()):
			_evaluate(k)
	var left := sim.to_spawn - _queued() - _pending_count()
	if now >= _next_switch and (left > 0 or _anyone_waiting()):
		var from := Vector2i(squads.back()["cell"]) if not squads.is_empty() else sim.beacon
		var next := _random_strategy(doctrine)
		var k := sim._rng.randi_range(0, SECTORS - 1)
		_start_phase(next, k, true, from)


## Starts strategy `s` aimed at sector k: its squads, their sides, releases.
## Squads still marching or waiting from the last strategy join the new one.
func _start_phase(s: String, k: int, announce: bool, from: Vector2i = Vector2i(-1, -1)) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	doctrine = s
	_main = k
	phase += 1
	_next_switch = sim._night_time + sim._rng.randf_range(PHASE_MIN, PHASE_MAX)
	var left := sim.to_spawn - _queued() - _pending_count()
	var count := left if phase >= PHASES else mini(left, _budget)
	var book: Dictionary = STRATEGIES[s]
	var first := squads.size()
	for spec: Dictionary in book["squads"]:
		var n := roundi(float(spec["share"]) * count)
		var sq := _new_squad(s, -1, n, String(spec["go"]))
		squads.append(sq)
		_aim(sq, posmod(k + int(spec["side"]), SECTORS))
		if spec.has("kinds"):
			sq["kinds"] = spec["kinds"]
		var delay := float(spec.get("delay", 0.0))
		if delay > 0.0:
			_pending.append({"squad": squads.size() - 1, "at": sim._night_time + delay})
		else:
			_release(sq, n, spec.get("kinds", []) as Array)
			sq["state"] = "marching"
	# Whoever hasn't attacked yet follows the new plan: off to the new main side.
	var moved := 0
	for j: int in range(first):
		var old := squads[j]
		if old["state"] != "marching" and old["state"] != "staged":
			continue
		var to := squads[first]
		for i: int in range(sim.n):
			if sim.group[i] == j and (sim.holding[i] == 1 or sim.holding[i] == 3):
				sim.group[i] = first
				sim.holding[i] = 3
				moved += 1
		for q: Dictionary in _queue:
			if int(q["squad"]) == j:
				q["squad"] = first
		to["spawned"] = int(to["spawned"]) + int(old["spawned"]) - int(old["lost"])
		old["state"] = "spent"
	if announce:
		var side := sim._side(squads[first]["cell"])
		sim.messages.append("The swarm switches plan: %s! (%s)" % [title(), _tell(s, k)])
		sim.hive.note("pivot", first, from, count + moved, squads[first]["cell"])
		sim.events.append(["roar", Vector2(squads[first]["cell"])])
		if moved > 0:
			sim.messages.append("%d still on their way turn for the %s." % [moved, side])


## Scripted squads don't adapt: they fight until they're gone.
func _evaluate(k: int) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	var sq := squads[k]
	if sq["state"] == "spent" or sq["state"] == "waiting":
		return
	for i: int in range(sim.n):
		if sim.group[i] == k:
			return
	if _queue_for(k) == 0 and int(sq["spawned"]) > 0:
		sq["state"] = "spent"


## No reserve to throw through breaches.
func breach(_c: Vector2i) -> void:
	pass


## Straight in: from its side, on the bearing to the beacon, through walls.
func lane(k: int) -> PackedFloat32Array:
	if _lanes.has(k):
		return _lanes[k]
	var sim: HordeSim = _sim_ref.get_ref()
	var enter: PackedFloat32Array = sim.planner.enter_costs(HordeSim.BREAK_COST * STRAIGHT_BREAK, 0.0)
	var b := Vector2(sim.beacon)
	var bearing := _angle(k)
	var r := RING * 1.6
	var w := HordeSim.MAP_W
	for y: int in range(maxi(0, int(b.y - r)), mini(HordeSim.MAP_H, int(b.y + r) + 1)):
		for x: int in range(maxi(0, int(b.x - r)), mini(w, int(b.x + r) + 1)):
			var off := Vector2(x, y) - b
			var d := off.length()
			if d > r or d < 2.0:
				continue
			var dev := absf(angle_difference(off.angle(), bearing)) - STRAIGHT_WIDTH
			if dev > 0.0:
				enter[x + y * w] += STRAIGHT_COST * (1.0 + dev)
	var costs: PackedFloat32Array = sim.planner.costs_to_goal(enter)
	_lanes[k] = costs
	return costs


func _random_strategy(not_this: String) -> String:
	var sim: HordeSim = _sim_ref.get_ref()
	var names: Array = STRATEGIES.keys()
	names.erase(not_this)
	return String(names[sim._rng.randi_range(0, names.size() - 1)])


func _tell(s: String, k: int) -> String:
	var sim: HordeSim = _sim_ref.get_ref()
	var t := String(STRATEGIES[s]["tell"])
	if t.contains("%s"):
		t = t % sim._side(_ring_cell(k) if _ring_cell(k).x >= 0 else sim.beacon)
	return t


func _pending_count() -> int:
	var c := 0
	for p: Dictionary in _pending:
		c += int(squads[int(p["squad"])]["planned"])
	return c


func _anyone_waiting() -> bool:
	for sq: Dictionary in squads:
		if sq["state"] == "marching" or sq["state"] == "staged":
			return true
	return false
