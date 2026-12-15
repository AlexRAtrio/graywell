class_name Hive
extends RefCounted
## The swarm's mind above the single alien: what it knows of your defences,
## how it plans a night, and how its warbands carry the plan out. HordeSim
## owns one and calls the hooks below; everything here reads and writes that
## sim, so it stays plain data and logic (seeded, headless, testable).
##
## Layers (see docs/hive.md for where this is going):
##   intel     what it knows of your base, tonight's unit mix, its target
##   warbands  staging, charging, feints, regrouping, spawn drift
##   memory    what it has learned across nights: your base by sector, its
##             attempts and how they went, your habits as keeper
## Individual aliens (stance, fear, routes) stay in HordeSim.

## The sim this belongs to. Weak, so the two don't keep each other alive.
var _sim_ref: WeakRef
var intel: HiveIntel
var warbands: HiveWarbands
var memory: HiveMemory
## Tonight's moves, in order, for tools and the overlay: {t, what, band,
## cell, side, size}. Cleared at dusk.
var log: Array[Dictionary] = []


func _init(p_sim: HordeSim) -> void:
	_sim_ref = weakref(p_sim)
	intel = HiveIntel.new(p_sim)
	warbands = HiveWarbands.new(p_sim)
	memory = HiveMemory.new(p_sim)


## Dawn: plan tomorrow night's wave (the weather is already picked).
func plan_night() -> void:
	intel.adapt_wave()


## Dusk: the night begins.
func night_started() -> void:
	log.clear()
	intel.night_started()
	warbands.night_started()
	memory.night_started()


## Every frame at night.
func tick(delta: float) -> void:
	warbands.update(delta)
	memory.tick(delta)


## The night is over; `share` of what was seen got home (0..1).
func night_ended(share: float) -> void:
	intel.night_ended(share)
	memory.night_ended(share)


## Records a move ("charge", "regroup", "come again", "shift"). Pure
## bookkeeping: it never changes what the swarm does.
func note(what: String, band: int, cell: Vector2i, size: int = 0) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	log.append({"t": sim._night_time, "what": what, "band": band, "cell": cell, "side": sim._side(cell), "size": size})


## Alien i is about to die.
func alien_lost(i: int) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	warbands.lost(sim.group[i], sim.pos[i])
	memory.alien_lost(sim.pos[i])


## Which warband the next spawn joins.
func pick_band() -> int:
	return warbands.pick_band()


## A summary of what the Hive is thinking, for the debug overlay and tools.
## Plain data: {bands: [...], marked, intel, reason}.
func snapshot() -> Dictionary:
	var sim: HordeSim = _sim_ref.get_ref()
	var out: Array = []
	for k: int in range(warbands.bands.size()):
		var bd: Dictionary = warbands.bands[k]
		var state := "own way"
		if float(bd.get("regroup", 0.0)) > 0.0:
			state = "regrouping"
		elif int(bd["gathered"]) > 0:
			state = "massing"
		elif bool(bd.get("feint", false)):
			state = "feint"
		out.append({
			"spawn": sim.spawn_points[k] if k < sim.spawn_points.size() else Vector2i(-1, -1),
			"stage": bd["cell"] if int(bd["stage"]) >= 0 else Vector2i(-1, -1),
			"flank": bd.get("flank", Vector2i(-1, -1)),
			"killbox": bd.get("killbox", Vector2(-1, -1)),
			"gathered": int(bd["gathered"]), "spawned": int(bd["spawned"]), "lost": int(bd["lost"]),
			"weight": float(bd["weight"]), "feint": bool(bd.get("feint", false)), "state": state,
		})
	return {"bands": out, "marked": intel.marked, "intel": intel._intel_share, "reason": sim.wave_reason}
