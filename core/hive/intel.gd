class_name HiveIntel
extends RefCounted
## What the swarm knows of your defences, and how it answers them: tonight's
## unit mix, the one defence it marks as its target, what its scouts report.
## Part of the Hive (core/hive/hive.gd); reads and writes the HordeSim it
## belongs to. The danger maps themselves live in the FlowPlanner.

## The sim this belongs to. Weak, so the two don't keep each other alive.
var _sim_ref: WeakRef
## How much of last night's horde got home to tell (0..1): how sure it is.
var _intel_share := 0.0
## Defences the scouts have reported tonight.
var _seen := {}
## The defence the swarm has picked as tonight's target, or (-1, -1).
var marked := Vector2i(-1, -1)


func _init(p_sim: HordeSim) -> void:
	_sim_ref = weakref(p_sim)


func night_started() -> void:
	_seen.clear()


func night_ended(share: float) -> void:
	_intel_share = share


## Tonight's makeup (the weather is already picked). Night 1 is the plain
## mix; later nights shift it to
## counter the defences the horde knows about, more so the more of last
## night's horde got back to tell it.
func adapt_wave() -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	sim.wave_weights.clear()
	for w: float in HordeSim.TYPE_WEIGHT:
		sim.wave_weights.append(w)
	if sim.night < 2:
		sim.wave_weights[0] += sim.wave_weights[4]
		sim.wave_weights[4] = 0.0
	sim.wave_reason = ""
	if sim.night >= 2:
		var count := {"wall": 0, "gun": 0, "catapult": 0, "light": 0}
		for c: Vector2i in sim.structures:
			var k: String = sim.structures[c]["kind"]
			if k == "turret" or k == "mg":
				count["gun"] += 1
			elif count.has(k):
				count[k] += 1
		var total := maxf(1.0, float(count["wall"]) * 0.25 + count["gun"] + count["catapult"] + count["light"])
		var adapt := HordeSim.ADAPT_BASE + (1.0 - HordeSim.ADAPT_BASE) * _intel_share
		var walls := float(count["wall"]) * 0.25 / total * adapt
		var guns := float(count["gun"]) / total * adapt
		var cats := float(count["catapult"]) / total * adapt
		var lit := float(count["light"]) / total * adapt
		sim.wave_weights[4] += 0.12 * walls
		sim.wave_weights[1] += 0.10 * walls + 0.04 * cats
		sim.wave_weights[2] += 0.10 * guns + 0.06 * cats
		sim.wave_weights[3] += 0.06 * lit
		var rest := 0.0
		for j: int in range(1, sim.wave_weights.size()):
			rest += sim.wave_weights[j]
		sim.wave_weights[0] = maxf(0.4, 1.0 - rest)
		var biggest := maxf(maxf(walls, guns), maxf(cats, lit))
		if biggest > 0.05:
			if biggest == walls:
				sim.wave_reason = "Answering your walls: bloaters, crushers."
			elif biggest == guns:
				sim.wave_reason = "Answering your guns: spitters."
			elif biggest == cats:
				sim.wave_reason = "Answering your catapults: crushers, spitters."
			else:
				sim.wave_reason = "Answering your lights: overseers."
			if _intel_share < 0.2:
				sim.wave_reason += " (a guess)"
	if sim.planner != null and sim.night >= 2:
		_pick_marked()
		if marked.x >= 0:
			var what: String = sim.structures[marked]["kind"]
			what = {"turret": "gun", "mg": "MG nest"}.get(what, what)
			sim.wave_reason += (" " if sim.wave_reason != "" else "") + "Target: your %s (%s)." % [what, sim._side(marked)]
	var sum := 0.0
	for w: float in sim.wave_weights:
		sum += w
	for j: int in range(sim.wave_weights.size()):
		sim.wave_weights[j] /= sum


## The known defence that worries the swarm most: the gun, catapult or light
## whose cell the survivors' reports mark as most dangerous.
func _pick_marked() -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	marked = Vector2i(-1, -1)
	var best := 1.5
	for c: Vector2i in sim.structures:
		if sim._sabotage_rank(c) >= 99:
			continue
		var k: float = sim.planner.known[sim.grid.index_of(c)]
		if sim.structures[c]["kind"] == "catapult":
			k *= 1.5
		if k > best:
			best = k
			marked = c


func _scout_look(p: Vector2) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	for list: Array in [sim.turrets, sim.catapults]:
		for st: Dictionary in list:
			var sp: Vector2 = st["pos"]
			if not _seen.has(st["cell"]) and p.distance_squared_to(sp) <= (HordeSim.SCOUT_SIGHT * sim.wx("sight")) ** 2:
				_seen[st["cell"]] = true
				var reach: float = st.get("range", 6.0)
				if list == sim.catapults:
					reach = 5.0
				sim.planner.add_threat_area(sp, reach * 0.9, HordeSim.THREAT_SEEN)
	for c: Vector2i in sim.lights:
		if not _seen.has(c) and p.distance_squared_to(Vector2(c)) <= (HordeSim.SCOUT_SIGHT * sim.wx("sight")) ** 2:
			_seen[c] = true
			sim.planner.add_threat_area(Vector2(c), float(HordeSim.BUILD["light"]["radius"]), HordeSim.THREAT_SEEN * 0.5)
