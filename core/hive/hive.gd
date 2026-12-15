class_name Hive
extends RefCounted
## The swarm's mind above the single alien: what it knows of your defences,
## how it plans a night, and how its squads carry the plan out. HordeSim
## owns one and calls the hooks below; everything here reads and writes that
## sim, so it stays plain data and logic (seeded, headless, testable).
##
## Layers (see docs/hive.md for where this is going):
##   intel     what it knows of your base, tonight's unit mix, its target
##   director  tonight's doctrine, its squads, the reserve, pivots
##   memory    what it has learned across nights: your base by sector, its
##             attempts and how they went, your habits as keeper
## Individual aliens (stance, fear, routes) stay in HordeSim.

## The sim this belongs to. Weak, so the two don't keep each other alive.
## Experiment (branch hive-scripted): a few hand-crafted strategies,
## switched at random during the night, instead of the adaptive Director.
const SCRIPTED := true

var _sim_ref: WeakRef
var intel: HiveIntel
var director: HiveDirector
var memory: HiveMemory
## Tonight's moves, in order, for tools, the overlay and the pivot arrows:
## {t, what, band, cell, side, size, to}. Cleared at dusk.
var log: Array[Dictionary] = []


func _init(p_sim: HordeSim) -> void:
	_sim_ref = weakref(p_sim)
	intel = HiveIntel.new(p_sim)
	director = HiveScripted.new(p_sim) if SCRIPTED else HiveDirector.new(p_sim)
	memory = HiveMemory.new(p_sim)


## Dawn: plan tomorrow night's wave (the weather is already picked).
func plan_night() -> void:
	intel.adapt_wave()
	director.plan_night()


## Dusk: the night begins.
func night_started() -> void:
	log.clear()
	intel.night_started()
	director.night_started()
	memory.night_started()


## Every frame at night.
func tick(delta: float) -> void:
	director.tick(delta)
	memory.tick(delta)


## Spawns what tonight's releases have due; where the last came in, or (-1, -1).
func spawn(delta: float) -> Vector2:
	return director.spawn(delta)


## The night is over; `share` of what was seen got home (0..1).
func night_ended(share: float) -> void:
	intel.night_ended(share)
	director.night_ended()
	memory.night_ended(share)


## Records a move ("charge", "pivot", "switch tool", "commit", "storm").
## Pure bookkeeping: it never changes what the swarm does.
func note(what: String, band: int, cell: Vector2i, size: int = 0, to: Vector2i = Vector2i(-1, -1)) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	log.append({"t": sim._night_time, "what": what, "band": band, "cell": cell, "side": sim._side(cell), "size": size, "to": to})


## A building of `kind` at c was just destroyed.
func structure_lost(c: Vector2i, kind: String) -> void:
	if kind == "wall":
		director.breach(c)


## Alien i is about to die.
func alien_lost(i: int) -> void:
	var sim: HordeSim = _sim_ref.get_ref()
	director.lost(sim.group[i], sim.pos[i])
	memory.alien_lost(sim.pos[i])


func save_state() -> Dictionary:
	return {"director": director.save_state()}


func load_state(d: Dictionary) -> void:
	director.load_state(d.get("director", {}))


## A summary of what the Hive is thinking, for the debug overlay and tools.
func snapshot() -> Dictionary:
	var sim: HordeSim = _sim_ref.get_ref()
	var out: Array = []
	for k: int in range(director.squads.size()):
		var sq: Dictionary = director.squads[k]
		out.append({
			"role": sq["role"], "state": sq["state"], "sector": sq["sector"],
			"entry": sq["entry"], "stage": sq["cell"], "killbox": sq.get("killbox", Vector2(-1, -1)),
			"gathered": int(sq["gathered"]), "spawned": int(sq["spawned"]), "lost": int(sq["lost"]),
			"planned": int(sq["planned"]), "pivots": int(sq["pivots"]),
		})
	return {"doctrine": director.doctrine, "title": director.title(), "squads": out, "reserve": director._reserve,
		"marked": intel.marked, "intel": intel._intel_share, "reason": sim.wave_reason}
