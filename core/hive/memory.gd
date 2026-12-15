class_name HiveMemory
extends RefCounted
## What the Hive remembers across nights: a model of your base, sector by
## sector, with how sure it is; a record of every attempt it made and how it
## went; and your habits as keeper. Part of the Hive (core/hive/hive.gd),
## owned as `hive.memory`.
##
## Evidence only. It learns what its scouts saw (and only as much of it as
## got home), where its aliens died, which walls fell, where mines went off,
## what the keeper did. It never reads your base directly, so a defence it
## hasn't seen, or one you moved, is a surprise to it.
##
## It only watches and remembers: nothing here changes what the swarm does
## tonight. The Director (H2) reads it to pick a plan, and calls
## record_attempt() after each try.

## The map round the beacon is cut into this many sectors, like a clock face:
## sector 0 is due north, numbers go clockwise, 30 degrees each.
const SECTORS := 12
const NAMES: Array[String] = ["north", "north-northeast", "east-northeast", "east", "east-southeast",
	"south-southeast", "south", "south-southwest", "west-southwest", "west", "west-northwest", "north-northwest"]
## Only defences and fighting this close to the beacon count as the base.
const BASE_RADIUS := 32.0
## What one defence is worth in fire, in kills a second at best.
const FIRE := {"turret": 2.0, "mg": 6.0, "catapult": 1.2}
const CATAPULT_REACH := 14.0
## Confidence kept per night with no new evidence.
const CONF_DECAY := 0.85
## A sector whose fighting gives this many alien-seconds counts as fought.
const EXPOSURE_FULL := 600.0
## Seconds the keeper has to reach the first contact to count as answering it.
const ANSWER_WINDOW := 25.0
const ANSWER_RADIUS := 6.0
const MAX_ATTEMPTS := 240
## Moves in the Hive's log that count as an attack on a sector (today's
## warbands and H2's squads).
const ATTACK_MOVES: Array[String] = ["charge", "come again", "pivot", "commit", "storm"]

## The sim this belongs to. Weak, so the two don't keep each other alive.
var _sim_ref: WeakRef

## The base model: one entry per sector (see _blank_sector()).
var sectors: Array[Dictionary] = []
## Every attempt so far: {night, doctrine, sector, spent, damage, depth,
## breached, profile (the sector as it was believed then), ...}.
var attempts: Array[Dictionary] = []
## The keeper, night by night: {night, contact, answered, answer_secs,
## flares, first_flare, keeper_sector, repair}.
var keeper_nights: Array[Dictionary] = []
## Days: where you built after being hit: {night, hit, hit_value, other_value,
## hit_arc}.
var build_days: Array[Dictionary] = []
## Last dawn's debrief: [tried, concluded, remembered].
var debrief_lines: Array[String] = []

# Tonight's evidence, cleared at dusk.
var _seen := {}                              # cell -> [kind, hp] scouts saw
var _scouted := PackedInt32Array()           # looks per sector
var _mines_found := PackedInt32Array()
var _deaths := PackedInt32Array()
var _exposure := PackedFloat32Array()        # alien-seconds spent in the sector
var _closest := PackedFloat32Array()         # nearest any alien got to the beacon
var _damage := PackedFloat32Array()          # HP of buildings it took
var _fallen := PackedInt32Array()            # walls broken
var _destroyed := PackedInt32Array()         # buildings of any kind destroyed
var _recorded := false                       # did the Director record anything
var _sample_t := 0.0
var _contact := {}                           # {p, t, sector}: the first attack on a building
var _answer := -1.0                          # seconds until the keeper got there, or -1
var _keeper_time := PackedFloat32Array()
var _flares: Array[Dictionary] = []          # {t, sector}
var _repair := 0.0                           # HP repaired since dawn (day and night)
var _dawn_value := PackedFloat32Array()      # building value per sector at dawn
var _hit_last: Array[int] = []               # sectors hit last night


func _init(p_sim: HordeSim) -> void:
	_sim_ref = weakref(p_sim)
	for k: int in range(SECTORS):
		sectors.append(_blank_sector())
	_clear_tonight()
	_dawn_value.resize(SECTORS)


func _blank_sector() -> Dictionary:
	## fire: guns' kills a second it believes cover the approach; walls: wall
	## layers on the cheapest line in; wall_hp: HP to break through them;
	## light: floodlights; mines: mines that went off there; reach: how far
	## out from the beacon the guns start to bite; kill_rate: its dead per
	## alien-minute spent there; conf: how sure it is (0..1); seen: the
	## night it last had news.
	return {"fire": 0.0, "walls": 0, "wall_hp": 0.0, "light": 0, "mines": 0.0, "reach": 0.0,
		"kill_rate": 0.0, "conf": 0.0, "seen": 0}


func _clear_tonight() -> void:
	_seen.clear()
	var zeros := PackedInt32Array()
	zeros.resize(SECTORS)
	_scouted = zeros.duplicate()
	_mines_found = zeros.duplicate()
	_deaths = zeros.duplicate()
	_fallen = zeros.duplicate()
	_destroyed = zeros.duplicate()
	_exposure = PackedFloat32Array()
	_exposure.resize(SECTORS)
	_damage = PackedFloat32Array()
	_damage.resize(SECTORS)
	_keeper_time = PackedFloat32Array()
	_keeper_time.resize(SECTORS)
	_closest = PackedFloat32Array()
	_closest.resize(SECTORS)
	_closest.fill(1e9)
	_recorded = false
	_sample_t = 0.0
	_contact = {}
	_answer = -1.0
	_flares.clear()


# --- The interface the Director uses ------------------------------------------

## Which sector a cell is in (0 = north, clockwise).
func sector_of(cell: Vector2i) -> int:
	return sector_at(Vector2(cell))


## Which sector a point (in tiles) is in.
func sector_at(p: Vector2) -> int:
	var sim: HordeSim = _sim_ref.get_ref()
	var d := p - Vector2(sim.beacon)
	if d.length_squared() < 0.0001:
		return 0
	var a := atan2(d.x, -d.y)   # 0 = north, clockwise
	return posmod(floori((a + PI / SECTORS) / (TAU / SECTORS)), SECTORS)


## The unit vector from the beacon down the middle of sector k.
func sector_dir(k: int) -> Vector2:
	var a := float(k) * TAU / SECTORS
	return Vector2(sin(a), -cos(a))


## What the Hive believes about sector k (a copy).
func sector(k: int) -> Dictionary:
	return sectors[posmod(k, SECTORS)].duplicate()


## The Director reports one attempt: {night, doctrine, sector, spent, damage,
## depth, breached}, plus anything else it likes. The sector as it was
## believed is kept with it, so outcomes can be compared by base profile.
func record_attempt(rec: Dictionary) -> void:
	var r := rec.duplicate(true)
	if not r.has("profile"):
		r["profile"] = sector(int(r.get("sector", 0)))
	attempts.append(r)
	if attempts.size() > MAX_ATTEMPTS:
		attempts = attempts.slice(attempts.size() - MAX_ATTEMPTS)
	_recorded = true


## Every recorded attempt of a doctrine, oldest first ("" for all of them).
func outcomes(doctrine: String) -> Array:
	if doctrine == "":
		return attempts.duplicate()
	return attempts.filter(func(r: Dictionary) -> bool: return String(r.get("doctrine", "")) == doctrine)


## Tonight's evidence for sector k so far: {deaths, exposure, damage, fallen,
## destroyed, closest}. For the Director to score an attempt in progress.
func tonight(k: int) -> Dictionary:
	return {"deaths": _deaths[k], "exposure": _exposure[k], "damage": _damage[k], "fallen": _fallen[k],
		"destroyed": _destroyed[k], "closest": _closest[k]}


## Your habits as keeper and builder, summed over the run so far. Each is
## -1 when there isn't evidence yet.
##   answers_first   share of nights the keeper ran to the first attack
##   answer_secs     how long that took, on average
##   flares          flares a night
##   first_flare     seconds into the night of the first flare
##   reinforces_hit  where you build after a hit: > 1 more on the sides that
##                   were hit than their share of the base, < 1 less
##   repair          HP repaired a day
##   keeper_sector   where the keeper spends most of the night
func habits() -> Dictionary:
	var out := {"nights": keeper_nights.size(), "answers_first": -1.0, "answer_secs": -1.0, "flares": -1.0,
		"first_flare": -1.0, "reinforces_hit": -1.0, "repair": -1.0, "keeper_sector": -1}
	var contacts := 0
	var answered := 0
	var secs := 0.0
	var flares := 0
	var firsts: Array[float] = []
	var repair := 0.0
	var where := PackedFloat32Array()
	where.resize(SECTORS)
	for h: Dictionary in keeper_nights:
		if int(h["contact"]) >= 0:
			contacts += 1
			if bool(h["answered"]):
				answered += 1
				secs += float(h["answer_secs"])
		flares += int(h["flares"])
		if float(h["first_flare"]) >= 0.0:
			firsts.append(float(h["first_flare"]))
		repair += float(h["repair"])
		if int(h["keeper_sector"]) >= 0:
			where[int(h["keeper_sector"])] += 1.0
	if not keeper_nights.is_empty():
		out["flares"] = float(flares) / keeper_nights.size()
		out["repair"] = repair / keeper_nights.size()
		var best := -1
		for k: int in range(SECTORS):
			if where[k] > 0.0 and (best < 0 or where[k] > where[best]):
				best = k
		out["keeper_sector"] = best
	if contacts > 0:
		out["answers_first"] = float(answered) / contacts
	if answered > 0:
		out["answer_secs"] = secs / answered
	if not firsts.is_empty():
		var s := 0.0
		for f: float in firsts:
			s += f
		out["first_flare"] = s / firsts.size()
	var hv := 0.0
	var ov := 0.0
	var arc := 0.0
	for b: Dictionary in build_days:
		hv += float(b["hit_value"])
		ov += float(b["other_value"])
		arc += float(b["hit_arc"])
	if hv + ov > 0.0 and arc > 0.0:
		var share := hv / (hv + ov)
		out["reinforces_hit"] = share / (arc / build_days.size())
	return out


# --- Hooks (called by Hive and HordeSim) ------------------------------------------

## Dusk.
func night_started() -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	# How the day was spent: built up where it hit you, or elsewhere?
	if not _hit_last.is_empty():
		var now := _values()
		var hv := 0.0
		var ov := 0.0
		for k: int in range(SECTORS):
			var added := maxf(0.0, now[k] - _dawn_value[k])
			if _hit_last.has(k):
				hv += added
			else:
				ov += added
		if hv + ov > 0.5:
			build_days.append({"night": sim.night, "hit": _hit_last.duplicate(), "hit_value": hv, "other_value": ov,
				"hit_arc": float(_hit_last.size()) / SECTORS})
	_hit_last.clear()
	var day_repair := _repair
	_clear_tonight()
	_repair = day_repair


## Every frame at night.
func tick(delta: float) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	_sample_t += delta
	if _sample_t < 1.0:
		_watch_keeper(sim, 0.0)
		return
	var dt := _sample_t
	_sample_t = 0.0
	# Where the aliens are, and how near they got.
	var b := Vector2(sim.beacon)
	for i: int in range(sim.n):
		if sim.scout[i] != 0:
			continue
		var p := sim.pos[i]
		var d := p.distance_to(b)
		if d > BASE_RADIUS:
			continue
		var k := sector_at(p)
		_exposure[k] += dt
		if d < _closest[k]:
			_closest[k] = d
	_watch_keeper(sim, dt)


func _watch_keeper(sim: HordeSim, dt: float) -> void:
	if sim.keeper_down > 0.0:
		return
	var kp: Vector2 = sim.keeper["pos"]
	if dt > 0.0 and kp.distance_to(Vector2(sim.beacon)) > 3.0:
		_keeper_time[sector_at(kp)] += dt
	if not _contact.is_empty() and _answer < 0.0:
		var since := sim._night_time - float(_contact["t"])
		if since <= ANSWER_WINDOW and kp.distance_to(_contact["p"]) <= ANSWER_RADIUS:
			_answer = since


## An alien died at p.
func alien_lost(p: Vector2) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	if p.distance_to(Vector2(sim.beacon)) <= BASE_RADIUS:
		_deaths[sector_at(p)] += 1


## A scout at p looks round.
func scout_look(p: Vector2) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	var b := Vector2(sim.beacon)
	var reach := HordeSim.SCOUT_SIGHT * sim.wx("sight")
	if p.distance_to(b) > BASE_RADIUS + reach:
		return
	_scouted[sector_at(p)] += 1
	var r2 := reach * reach
	for c: Vector2i in sim.structures:
		if p.distance_squared_to(Vector2(c)) <= r2 and Vector2(c).distance_to(b) <= BASE_RADIUS:
			var st: Dictionary = sim.structures[c]
			_seen[c] = [String(st["kind"]), float(st["max_hp"])]
			_scouted[sector_of(c)] += 1


## A building at c took `amount` (and fell, if destroyed).
func structure_hit(c: Vector2i, amount: float, kind: String, destroyed: bool) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	var k := sector_of(c)
	_damage[k] += amount
	if _contact.is_empty() and sim.phase == "night":
		_contact = {"p": Vector2(c), "t": sim._night_time, "sector": k}
		if Vector2(sim.keeper["pos"]).distance_to(Vector2(c)) <= ANSWER_RADIUS:
			_answer = 0.0
	if destroyed:
		_destroyed[k] += 1
		if kind == "wall":
			_fallen[k] += 1


## A mine went off under an alien at c.
func mine_found(c: Vector2i) -> void:
	_mines_found[sector_of(c)] += 1


## The keeper used an ability.
func ability_used(what: String, at: Vector2) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	if what == "flare":
		_flares.append({"t": sim._night_time, "sector": sector_at(at)})


## HP repaired (by day or with the keeper's fix).
func repaired(hp: float) -> void:
	_repair += hp


## Dawn: what got home is learned. `share` is how much of what was seen got
## home (0..1), the same number the rest of the Hive uses.
func night_ended(share: float) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	if not _recorded:
		_record_tonight(sim)
	var before := _beliefs()
	_learn(sim, share)
	_learn_keeper(sim)
	_hit_last.clear()
	for k: int in range(SECTORS):
		if _damage[k] > 0.0:
			_hit_last.append(k)
	_dawn_value = _values()
	_repair = 0.0
	debrief_lines = _debrief(sim, share, before)


## Until the Director records its own attempts (H2), each sector the Hive's
## log shows it attacked, or that it hurt, counts as one "assault".
func _record_tonight(sim: HordeSim) -> void:
	var hit := {}
	for m: Dictionary in sim.hive.log:
		if ATTACK_MOVES.has(String(m["what"])) and m.has("cell"):
			hit[sector_of(m["cell"])] = int(hit.get(sector_of(m["cell"]), 0)) + 1
	for k: int in range(SECTORS):
		if _damage[k] > 0.0 and not hit.has(k):
			hit[k] = 0
	for k: int in hit:
		record_attempt({"night": sim.night, "doctrine": "assault", "sector": k, "charges": hit[k],
			"spent": _deaths[k], "damage": snappedf(_damage[k], 0.1), "depth": _depth(k),
			"breached": _fallen[k] > 0, "destroyed": _destroyed[k]})
	_recorded = false


## How deep into the base it got in sector k: 0 at the edge, 1 at the beacon.
func _depth(k: int) -> float:
	if _closest[k] > BASE_RADIUS:
		return 0.0
	return snappedf(1.0 - _closest[k] / BASE_RADIUS, 0.01)


func _learn(sim: HordeSim, share: float) -> void:
	# What got home: scouts' reports and the survivors' stories.
	var q := 0.35 + 0.65 * clampf(share, 0.0, 1.0)
	var obs := _observe(sim)
	for k: int in range(SECTORS):
		var s: Dictionary = sectors[k]
		var fresh := float(s["conf"]) * CONF_DECAY
		var w := 0.0
		if _scouted[k] > 0:
			w = q * clampf(float(_scouted[k]) / 3.0, 0.3, 1.0)
			var o: Dictionary = obs[k]
			# A sector that changed since it last looked: it trusts its old
			# picture less.
			var change := absf(float(o["fire"]) - float(s["fire"])) / (2.0 + float(s["fire"])) \
				+ absf(float(o["wall_hp"]) - float(s["wall_hp"])) / (80.0 + float(s["wall_hp"]))
			fresh *= 1.0 - clampf(change, 0.0, 0.8)
			var mix := 1.0 if float(s["conf"]) <= 0.0 else clampf(w / (w + fresh), 0.0, 1.0)
			for key: String in ["fire", "wall_hp", "reach"]:
				s[key] = snappedf(lerpf(float(s[key]), float(o[key]), mix), 0.01)
			s["walls"] = roundi(lerpf(float(s["walls"]), float(o["walls"]), mix))
			s["light"] = roundi(lerpf(float(s["light"]), float(o["light"]), mix))
		if _exposure[k] >= 5.0:
			var wf := q * clampf(_exposure[k] / EXPOSURE_FULL, 0.2, 1.0)
			var rate := float(_deaths[k]) / (_exposure[k] / 60.0)
			var had := float(s["kill_rate"]) > 0.0 or int(s["seen"]) > 0
			s["kill_rate"] = snappedf(lerpf(float(s["kill_rate"]), rate, wf if had else 1.0), 0.01)
			w = maxf(w, wf * 0.7)
		if _mines_found[k] > 0:
			s["mines"] = snappedf(maxf(float(s["mines"]) * 0.5, 0.0) + _mines_found[k], 0.1)
			w = maxf(w, 0.3 * q)
		else:
			s["mines"] = snappedf(float(s["mines"]) * 0.7, 0.1)
		s["conf"] = snappedf(clampf(fresh + w * (1.0 - fresh), 0.0, 1.0), 0.01)
		if w > 0.0:
			s["seen"] = sim.night


## What the scouts saw tonight, per sector, as the base model's fields.
func _observe(sim: HordeSim) -> Array:
	var b := Vector2(sim.beacon)
	var out: Array = []
	for k: int in range(SECTORS):
		out.append({"fire": 0.0, "walls": 0, "wall_hp": 0.0, "light": 0, "reach": 0.0})
	for c: Vector2i in _seen:
		var kind: String = _seen[c][0]
		var p := Vector2(c)
		if kind == "light":
			out[sector_of(c)]["light"] += 1
		if not FIRE.has(kind):
			continue
		var r := CATAPULT_REACH if kind == "catapult" else float(HordeSim.BUILD[kind]["range"])
		for k: int in range(SECTORS):
			# Does it reach the sector's middle line, and how far out?
			var dir := sector_dir(k)
			var along := (p - b).dot(dir)
			var off := absf((p - b).cross(dir))
			if off > r:
				continue
			var far := along + sqrt(r * r - off * off)
			if far <= 1.0:
				continue
			out[k]["fire"] += float(FIRE[kind])
			out[k]["reach"] = maxf(float(out[k]["reach"]), minf(far, BASE_RADIUS))
	# Walls: walk in from the edge along three lines per sector, count the
	# walls crossed; the cheapest line is what it would have to break.
	for k: int in range(SECTORS):
		var best_hp := 1e9
		var best_n := 0
		for da: float in [-0.17, 0.0, 0.17]:
			var a := float(k) * TAU / SECTORS + da
			var dir := Vector2(sin(a), -cos(a))
			var hp := 0.0
			var crossed := 0
			var inside := false
			var t := 1.5
			while t <= BASE_RADIUS:
				var c := Vector2i((b + dir * t).round())
				var wall: bool = _seen.has(c) and String(_seen[c][0]) == "wall"
				if wall and not inside:
					crossed += 1
					hp += float(_seen[c][1])
				inside = wall
				t += 0.5
			if hp < best_hp:
				best_hp = hp
				best_n = crossed
		out[k]["wall_hp"] = best_hp
		out[k]["walls"] = best_n
	return out


func _learn_keeper(sim: HordeSim) -> void:
	var where := -1
	for k: int in range(SECTORS):
		if _keeper_time[k] > 5.0 and (where < 0 or _keeper_time[k] > _keeper_time[where]):
			where = k
	keeper_nights.append({
		"night": sim.night,
		"contact": int(_contact.get("sector", -1)),
		"answered": _answer >= 0.0,
		"answer_secs": snappedf(_answer, 0.1) if _answer >= 0.0 else -1.0,
		"flares": _flares.size(),
		"first_flare": snappedf(float(_flares[0]["t"]), 0.1) if not _flares.is_empty() else -1.0,
		"keeper_sector": where,
		"repair": snappedf(_repair, 0.1),
	})


## Building value per sector: what it would cost, scaled by health. Used only
## for the keeper's own habits (what you did by day), never as intel.
func _values() -> PackedFloat32Array:
	var sim: HordeSim = _sim_ref.get_ref()
	var v := PackedFloat32Array()
	v.resize(SECTORS)
	var b := Vector2(sim.beacon)
	for c: Vector2i in sim.structures:
		if Vector2(c).distance_to(b) > BASE_RADIUS:
			continue
		var st: Dictionary = sim.structures[c]
		v[sector_of(c)] += float(HordeSim.BUILD[st["kind"]]["cost"]) * float(st["hp"]) / maxf(1.0, float(st["max_hp"]))
	for c: Vector2i in sim.mines:
		if Vector2(c).distance_to(b) <= BASE_RADIUS:
			v[sector_of(c)] += float(HordeSim.BUILD["mine"]["cost"])
	return v


func _beliefs() -> Array:
	var out: Array = []
	for s: Dictionary in sectors:
		out.append(s.duplicate())
	return out


# --- The dawn debrief ------------------------------------------------------------

## "What the Hive learned": three lines for the dawn screen.
func debrief_text() -> String:
	return "\n".join(debrief_lines)


func _debrief(sim: HordeSim, share: float, before: Array) -> Array[String]:
	var lines: Array[String] = []
	lines.append(_tried_line(sim))
	lines.append(_concluded_line(share, before))
	lines.append(_remembered_line())
	return lines


func _tried_line(sim: HordeSim) -> String:
	var tonight := attempts.filter(func(r: Dictionary) -> bool: return int(r["night"]) == sim.night)
	if tonight.is_empty():
		return "Tried: nothing much. It only looked."
	tonight.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["spent"]) > int(b["spent"]))
	var where: Array[String] = []
	var spent := 0
	var broke: Array[String] = []
	for r: Dictionary in tonight:
		spent += int(r["spent"])
		if where.size() < 2:
			where.append(NAMES[int(r["sector"])])
		if bool(r["breached"]):
			broke.append(NAMES[int(r["sector"])])
	var t := "Tried: hit your %s" % _and(where)
	if tonight.size() > 2:
		t += " and %d more side%s" % [tonight.size() - 2, "s" if tonight.size() > 3 else ""]
	t += ", lost %d aliens there" % spent
	if broke.is_empty():
		t += ", broke nothing."
	else:
		t += ", broke your walls in the %s." % _and(broke.slice(0, 2))
	return t


func _concluded_line(share: float, before: Array) -> String:
	# The deadliest and softest sectors it is at least half sure of.
	var deadly := -1
	var soft := -1
	var dscore := 0.0
	var sscore := 1e9
	for k: int in range(SECTORS):
		var s: Dictionary = sectors[k]
		if float(s["conf"]) < 0.3:
			continue
		var danger := float(s["fire"]) + float(s["kill_rate"]) * 0.5 + float(s["mines"]) + float(s["wall_hp"]) / 80.0
		if danger > dscore:
			dscore = danger
			deadly = k
		if danger < sscore:
			sscore = danger
			soft = k
	var t := "Concluded: "
	if deadly < 0:
		return t + "not enough got home to tell it anything (%d%%)." % roundi(share * 100.0)
	var parts: Array[String] = []
	var why := "guns" if float(sectors[deadly]["fire"]) >= float(sectors[deadly]["kill_rate"]) * 0.5 else "a killing ground"
	if float(sectors[deadly]["wall_hp"]) / 80.0 > float(sectors[deadly]["fire"]) and why == "guns":
		why = "walls"
	parts.append("your %s is the hardest (%s, %s)" % [NAMES[deadly], why, _sure(float(sectors[deadly]["conf"]))])
	if soft >= 0 and soft != deadly and sscore < dscore * 0.5:
		parts.append("the %s looks soft (%s)" % [NAMES[soft], _sure(float(sectors[soft]["conf"]))])
	# Anything it now thinks changed.
	for k: int in range(SECTORS):
		var was: Dictionary = before[k]
		if float(was["conf"]) >= 0.3 and float(sectors[k]["fire"]) > float(was["fire"]) + 3.0:
			parts.append("you've added guns in the %s" % NAMES[k])
			break
	return t + "; ".join(parts) + "."


func _remembered_line() -> String:
	var h := habits()
	var nn: int = h["nights"]
	var lines: Array[String] = []
	if float(h["answers_first"]) >= 0.0:
		var c := 0
		var a := 0
		for kn: Dictionary in keeper_nights:
			if int(kn["contact"]) >= 0:
				c += 1
				if bool(kn["answered"]):
					a += 1
		var secs := roundi(float(h["answer_secs"]))
		if float(h["answers_first"]) >= 0.7 and c >= 2:
			lines.append("your keeper runs to the first attack (%d of %d nights, about %d s). Noted." % [a, c, secs])
		elif float(h["answers_first"]) <= 0.3 and c >= 2:
			lines.append("your keeper doesn't answer the first attack. Noted.")
		elif a == 1 and c == 1:
			lines.append(("your keeper was at the first attack in %d s. It will watch for that." % secs) if secs > 0
				else "your keeper was right where it hit first. It will watch for that.")
	if float(h["reinforces_hit"]) >= 1.5:
		lines.append("you build up where it hit you. It will hit somewhere else.")
	elif float(h["reinforces_hit"]) >= 0.0 and float(h["reinforces_hit"]) <= 0.5:
		lines.append("you don't rebuild where it hit you.")
	if float(h["first_flare"]) >= 0.0 and float(h["first_flare"]) < 30.0 and float(h["flares"]) >= 1.0:
		lines.append("you flare early, about %d s in." % roundi(float(h["first_flare"])))
	if lines.is_empty():
		var ks: int = h["keeper_sector"]
		if ks >= 0:
			return "Remembers: your keeper spent the night in the %s." % NAMES[ks]
		return "Remembers: it is still watching you." if nn > 0 else "Remembers: nothing yet."
	return "Remembers: " + lines[0]


static func _sure(conf: float) -> String:
	if conf >= 0.7:
		return "sure"
	if conf >= 0.45:
		return "fairly sure"
	return "a guess"


static func _and(items: Array) -> String:
	if items.size() <= 1:
		return "".join(items)
	return ", ".join(items.slice(0, items.size() - 1)) + " and " + String(items[-1])


# --- Saving ------------------------------------------------------------------------

func save_state() -> Dictionary:
	return {
		"version": 1, "sectors": _beliefs(), "attempts": attempts.duplicate(true),
		"keeper_nights": keeper_nights.duplicate(true), "build_days": build_days.duplicate(true),
		"debrief": debrief_lines.duplicate(), "dawn_value": _dawn_value, "hit_last": _hit_last.duplicate(),
		"repair": _repair,
	}


func load_state(d: Dictionary) -> void:
	if d.is_empty():
		return
	var ss: Array = d.get("sectors", [])
	for k: int in range(mini(ss.size(), SECTORS)):
		var s := _blank_sector()
		s.merge(ss[k], true)
		sectors[k] = s
	attempts.assign(d.get("attempts", []))
	keeper_nights.assign(d.get("keeper_nights", []))
	build_days.assign(d.get("build_days", []))
	debrief_lines.assign(d.get("debrief", []))
	_dawn_value = PackedFloat32Array(d.get("dawn_value", PackedFloat32Array()))
	_dawn_value.resize(SECTORS)
	_hit_last.assign(d.get("hit_last", []))
	_repair = float(d.get("repair", 0.0))
