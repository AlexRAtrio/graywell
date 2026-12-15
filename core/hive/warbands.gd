class_name HiveWarbands
extends RefCounted
## The swarm's warbands: one per spawn point each night. They mass at a
## staging point outside your guns and charge together, feint, pull back from
## a killbox and come again from another side, and spawning drifts toward the
## band that is losing fewest. Part of the Hive (core/hive/hive.gd).
##
## Each alien's `group` is its band's index; `holding` is its part in the
## band's plan: 0 own way, 1 massing, 2 charging, 3 regrouping.

# The hive: coordinated behaviour per warband (one per spawn point).
# Massing: a warband stops at a staging point just outside the reach of your
# defences until enough of it has gathered, then charges all at once.
const STAGE_MARGIN := 4.0       # tiles outside the defences' reach
const STAGE_RADIUS := 5.0       # how far from the staging point they gather
const RUSH_SIZE := 25           # gathered aliens that trigger a charge
const RUSH_SHARE := 0.15        # ...or this share of the warband's night
# Regrouping: a warband that loses REGROUP_LOSS in a few seconds (a killbox)
# pulls back for REGROUP_BACK s out of reach, waits, and comes again together
# after REGROUP_SECONDS, by whatever way the danger it saw now favours.
const REGROUP_LOSS := 35.0
const REGROUP_SECONDS := 16.0     # at least; then until most reach the new flank
const REGROUP_MAX := 45.0
const FLANK_RADIUS := 15.0        # the new staging point, this far from the beacon
const FLANK_AVOID := 1.4          # radians either side of the killbox it won't pick
const REGROUP_BACK := 6.0
const REGROUP_COOLDOWN := 40.0
const KILLBOX_RADIUS := 6.0
const KILLBOX_FEAR := 8.0
const RUSH_WAIT := 8.0          # seconds after the first arrives before charging anyway
# Exploit: spawning shifts toward the warbands that are losing fewest.
const SHIFT_EVERY := 6.0

## The sim this belongs to. Weak, so the two don't keep each other alive.
var _sim_ref: WeakRef
var bands: Array[Dictionary] = []
var _shift_t := 0.0


func _init(p_sim: HordeSim) -> void:
	_sim_ref = weakref(p_sim)


## An alien of band k died at p.
func lost(k: int, p: Vector2) -> void:
	if k >= bands.size():
		return
	var bd := bands[k]
	bd["lost"] = int(bd["lost"]) + 1
	bd["recent"] = float(bd.get("recent", 0.0)) + 1.0
	bd["where"] = Vector2(bd.get("where", Vector2.ZERO)) + p
	bd["wn"] = float(bd.get("wn", 0.0)) + 1.0


## Tonight's warbands: where each will stage before charging.
func night_started() -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	bands.clear()
	_shift_t = 0.0
	for k: int in range(sim.spawn_points.size()):
		bands.append({"stage": -1, "cell": Vector2i(-1, -1), "gathered": 0, "wait": 0.0, "spawned": 0, "lost": 0, "weight": 1.0, "recent": 0.0, "regroup": 0.0, "cd": 0.0})
	# Night 1 the swarm is still feeling you out: no massing yet.
	if sim.night >= 2:
		_place_stages()
	# A feint: from night 2, one warband (smaller) attacks at once, to draw your
	# fire and your keeper, while the others mass for the real charge.
	if sim.night >= 2 and bands.size() >= 2:
		var f := sim._rng.randi() % bands.size()
		bands[f]["stage"] = -1
		bands[f]["weight"] = 0.6
		bands[f]["feint"] = true


## Follows each warband's route from its spawn point and puts the staging
## point STAGE_MARGIN tiles before the first defence could reach it.
func _place_stages() -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	var reach: Array = []
	for st: Dictionary in sim.turrets:
		reach.append([Vector2(st["pos"]), float(st["range"]) + STAGE_MARGIN])
	for st: Dictionary in sim.catapults:
		reach.append([Vector2(st["pos"]), 6.0 + STAGE_MARGIN])
	for c: Vector2i in sim.lights:
		reach.append([Vector2(c), sim.light_radius() + STAGE_MARGIN])
	for k: int in range(bands.size()):
		var cell := sim.spawn_points[k]
		var stage := -1
		var at := Vector2i(-1, -1)
		for _s: int in range(400):
			var hit := false
			for r: Array in reach:
				if Vector2(cell).distance_to(r[0]) <= float(r[1]):
					hit = true
					break
			if hit:
				stage = sim.dist[sim.grid.index_of(cell)]
				at = cell
				break
			var d: Vector2 = sim.flows[sim._field_of(0, 5)][sim.grid.index_of(cell)]
			if d == Vector2.ZERO:
				break
			cell += Vector2i(d.round())
		# Don't stage right at the spawn or on top of the beacon.
		if stage >= 0 and (TileGrid.distance(at, sim.spawn_points[k]) < 6 or stage < 6):
			stage = -1
		bands[k]["stage"] = stage
		bands[k]["cell"] = at


## Every frame at night: charge when enough have gathered, or when the
## stragglers stop coming; shift spawning toward the warbands losing fewest.
func update(delta: float) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	var wave := float(sim.wave_size(sim.night)) / maxf(1.0, float(bands.size()))
	for k: int in range(bands.size()):
		_update_regroup(k, delta)
	for k: int in range(bands.size()):
		var band: Dictionary = bands[k]
		var g := int(band["gathered"])
		if g <= 0:
			band["wait"] = 0.0
			continue
		band["wait"] = float(band["wait"]) + delta
		if g >= RUSH_SIZE or g >= wave * RUSH_SHARE or float(band["wait"]) > RUSH_WAIT:
			_charge(k)
	_shift_t += delta
	if _shift_t >= SHIFT_EVERY and bands.size() > 1:
		_shift_t = 0.0
		var best := -1
		var best_rate := 1e9
		for k: int in range(bands.size()):
			var sp := float(bands[k]["spawned"])
			if sp < 20.0:
				continue
			var rate := float(bands[k]["lost"]) / sp
			bands[k]["weight"] = clampf(1.5 - rate * 2.0, 0.25, 1.5)
			if rate < best_rate:
				best_rate = rate
				best = k
		var lost_total := 0
		for bd: Dictionary in bands:
			lost_total += int(bd["lost"])
		if best >= 0 and lost_total >= 40 and float(bands[best]["weight"]) >= 1.3 and not bool(bands[best].get("told", false)):
			bands[best]["told"] = true
			sim.messages.append("The swarm shifts %s." % sim._side(sim.spawn_points[best]))
			sim.hive.note("shift", best, sim.spawn_points[best])


## Losses in the last few seconds decay; a massacre makes the band pull back
## (holding 3), and when its time is up it comes again (holding 2).
func _update_regroup(k: int, delta: float) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	var band: Dictionary = bands[k]
	var fade := exp(-delta / 6.0)
	band["recent"] = float(band.get("recent", 0.0)) * fade
	band["where"] = Vector2(band.get("where", Vector2.ZERO)) * fade
	band["wn"] = float(band.get("wn", 0.0)) * fade
	band["cd"] = maxf(0.0, float(band.get("cd", 0.0)) - delta)
	var rg := float(band.get("regroup", 0.0))
	if rg > 0.0:
		rg -= delta
		# Past the minimum, go as soon as most have reached the new flank.
		if rg < REGROUP_MAX - REGROUP_SECONDS and band.has("flank_cost") and _flank_share(k) >= 0.7:
			rg = 0.0
		band["regroup"] = rg
		if rg <= 0.0:
			if band.has("flank"):
				# Mass at the new flank and charge from there.
				band["cell"] = band["flank"]
				band["stage"] = sim.dist[sim.grid.index_of(band["flank"])]
				band["gathered"] = 0
				band["wait"] = 0.0
				band.erase("flank_cost")
			var count := 0
			for i: int in range(sim.n):
				if sim.group[i] == k and sim.holding[i] == 3:
					# Back to thinking for themselves, bold, with the killbox
					# now in what they know: the routes bend round it.
					sim.holding[i] = 0
					sim.courage[i] = maxf(sim.courage[i], 0.8)
					sim.decide_t[i] = 0.0
					count += 1
			if count > 0:
				sim.hive.note("come again", k, Vector2i(band.get("flank", sim.spawn_points[k])), count)
			if count >= 10:
				sim.events.append(["roar", Vector2(sim.spawn_points[k])])
				sim.messages.append("%d come again, now from the %s!" % [count, sim._side(Vector2i(band.get("flank", sim.spawn_points[k])))])
		return
	if float(band["recent"]) < REGROUP_LOSS or float(band["cd"]) > 0.0 or sim._last_stand:
		return
	var count := 0
	for i: int in range(sim.n):
		if sim.group[i] == k and sim.holding[i] != 3 and not sim.fleeing[i] and sim.fury[i] <= 0.0 and sim.boss[i] == 0 and sim.scout[i] == 0:
			if sim.holding[i] == 1:
				band["gathered"] = int(band["gathered"]) - 1
			sim.holding[i] = 3
			count += 1
	band["recent"] = 0.0
	band["cd"] = REGROUP_COOLDOWN
	if count >= 10:
		band["regroup"] = REGROUP_MAX
		# Mark the killbox as known deadly, so the next routes go round it,
		# and pick another side to come from.
		if float(band.get("wn", 0.0)) > 1.0:
			var at := Vector2(band["where"]) / float(band["wn"])
			sim.planner.add_known(at, KILLBOX_RADIUS, KILLBOX_FEAR)
			band["killbox"] = at
			_pick_flank(k, at)
		band["where"] = Vector2.ZERO
		band["wn"] = 0.0
		sim._repath_dirty = true
		sim.messages.append("The swarm pulls back from the %s to regroup." % sim._side(sim.spawn_points[k]))
		sim.hive.note("regroup", k, sim.spawn_points[k], count)
	else:
		for i: int in range(sim.n):
			if sim.group[i] == k and sim.holding[i] == 3:
				sim.holding[i] = 0


## A new side for warband k to come from after a killbox at `box`: the
## staging point round the beacon whose way in is cheapest (danger, walls),
## not within FLANK_AVOID of the killbox. Also the route there, round the
## outside of the guns.
func _pick_flank(k: int, box: Vector2) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	var b := Vector2(sim.beacon)
	var box_ang := (box - b).angle()
	var into: PackedFloat32Array = sim.planner.costs_to_goal(sim.planner.enter_costs(HordeSim.FIELD_BREAK_MULT[0] * HordeSim.BREAK_COST, 3.0))
	var best := Vector2i(-1, -1)
	var best_c := INF
	for a: int in range(24):
		var ang := TAU * a / 24.0
		if absf(angle_difference(ang, box_ang)) < FLANK_AVOID:
			continue
		var c := Vector2i((b + Vector2.from_angle(ang) * FLANK_RADIUS).round())
		if not sim.grid.in_bounds(c) or sim.dist[sim.grid.index_of(c)] < 0:
			continue
		var cost: float = into[sim.grid.index_of(c)] + sim._rng.randf() * 4.0
		if cost < best_c:
			best_c = cost
			best = c
	if best.x < 0:
		return
	band_flank(k, best)


func band_flank(k: int, c: Vector2i) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	var band: Dictionary = bands[k]
	band["flank"] = c
	# Getting there: stay out of the guns' reach, walk round walls.
	var enter: PackedFloat32Array = sim.planner.enter_costs(1000.0, 6.0)
	# ...and round the outside, never across the middle of the base.
	var keep_out := FLANK_RADIUS * 0.65
	for y: int in range(maxi(0, sim.beacon.y - ceili(keep_out)), mini(HordeSim.MAP_H, sim.beacon.y + ceili(keep_out) + 1)):
		for x: int in range(maxi(0, sim.beacon.x - ceili(keep_out)), mini(HordeSim.MAP_W, sim.beacon.x + ceili(keep_out) + 1)):
			var q := Vector2i(x, y)
			var dd := Vector2(q).distance_to(Vector2(sim.beacon))
			if dd < keep_out:
				enter[sim.grid.index_of(q)] += 40.0 * (1.0 - dd / keep_out) + 5.0
	band["flank_cost"] = sim.planner.costs_to_goal(enter, c)


## Share of warband k's regrouping aliens that have reached the flank.
func _flank_share(k: int) -> float:
	var sim: HordeSim = _sim_ref.get_ref()
	var fc: PackedFloat32Array = bands[k]["flank_cost"]
	var tot := 0
	var there := 0
	for i: int in range(sim.n):
		if sim.group[i] == k and sim.holding[i] == 3:
			tot += 1
			var c := Vector2i(clampi(roundi(sim.pos[i].x), 0, HordeSim.MAP_W - 1), clampi(roundi(sim.pos[i].y), 0, HordeSim.MAP_H - 1))
			if fc[sim.grid.index_of(c)] < 6.0:
				there += 1
	return 1.0 if tot == 0 else float(there) / tot


func _charge(k: int) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	var count := 0
	for i: int in range(sim.n):
		if sim.group[i] == k and sim.holding[i] == 1:
			sim.holding[i] = 2
			sim.courage[i] = maxf(sim.courage[i], 0.9)
			count += 1
	bands[k]["gathered"] = 0
	bands[k]["wait"] = 0.0
	if count > 0:
		sim.hive.note("charge", k, bands[k]["cell"], count)
	if count >= 15:
		sim.events.append(["roar", Vector2(bands[k]["cell"])])
		sim.messages.append("%d charging from the %s!" % [count, sim._side(sim.spawn_points[k])])


func pick_band() -> int:
	var sim: HordeSim = _sim_ref.get_ref()
	if bands.size() != sim.spawn_points.size():
		return sim._rng.randi() % sim.spawn_points.size()
	var total := 0.0
	for b: Dictionary in bands:
		total += float(b["weight"])
	var r := sim._rng.randf() * total
	for k: int in range(bands.size()):
		r -= float(bands[k]["weight"])
		if r <= 0.0:
			return k
	return bands.size() - 1
