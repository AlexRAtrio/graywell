class_name RaiderState
extends RefCounted
## One raider: stats from its personality row, its stance meter, its beliefs
## and what it is doing right now. Plain data; Sim and StanceAI change it.

const ACTION_IDLE := "idle"
const ACTION_HOLD := "hold"
const ACTION_MOVE := "move"
const ACTION_AIM := "aim"
const ACTION_RELOAD := "reload"

var id: int = 0
var type: String = "grunt"
var cell: Vector2i = Vector2i.ZERO

var hp: int = 1
var max_hp: int = 1
var ammo: int = 1
var max_ammo: int = 1
var move_range: int = 2
var weapon_range: int = 7
var accuracy: float = 0.0
var goes_for: String = "beacon"

## Stance meter S in [-100, 100], its target T, band half-width and sensitivity.
var stance: float = 0.0
var target: float = 0.0
var epsilon: float = 3.0
var sensitivity: float = 1.0
var panicking: bool = false

## Belief: threat id -> {"cell": Vector2i, "tick": int} (last seen or heard).
var known_threats: Dictionary = {}
## Last tick any threat was seen or heard, for "lost track".
var last_contact_tick: int = 0

## Current action. A move walks `path` one hex at a time; `step_from` and
## `step_started` let the presentation interpolate the current step.
var action: String = ACTION_IDLE
var action_until: int = 0
var path: Array[Vector2i] = []
var step_from: Vector2i = Vector2i.ZERO
var step_started: int = 0
var fire_ready_tick: int = 0

## Decision timing: the raider re-thinks on ticks where tick % interval == phase,
## keeps its choice until commit_until, and re-thinks early when interrupted.
var decision_phase: int = 0
var commit_until: int = 0
var interrupted: bool = false

## Stance events since the last decision: [{"label": String, "delta": float}].
var recent_events: Array[Dictionary] = []
## The last decision, for the inspector and tests. Not saved.
var decision: DecisionRecord = null


static func create(config: GameConfig, raider_type: String, raider_id: int,
		at: Vector2i, tick: int) -> RaiderState:
	var r := RaiderState.new()
	r.id = raider_id
	r.type = raider_type
	r.cell = at
	r.step_from = at
	r.max_hp = roundi(config.raider_num(raider_type, "hp", 1))
	r.hp = r.max_hp
	r.max_ammo = roundi(config.raider_num(raider_type, "ammo", 1))
	r.ammo = r.max_ammo
	r.move_range = roundi(config.raider_num(raider_type, "move", 2))
	r.weapon_range = roundi(config.raider_num(raider_type, "range", 7))
	r.accuracy = config.raider_num(raider_type, "accuracy", 0.0)
	r.goes_for = str(config.raider(raider_type).get("goes_for", "beacon"))
	r.target = config.raider_num(raider_type, "target", 0.0)
	r.epsilon = config.raider_num(raider_type, "epsilon", 3.0)
	r.sensitivity = config.raider_num(raider_type, "sensitivity", 1.0)
	r.decision_phase = raider_id % maxi(1, config.integer("time.decision_interval_ticks", 5))
	r.last_contact_tick = tick
	r.commit_until = tick
	return r


func display_name() -> String:
	return "%s %d" % [type.capitalize(), id]


func is_busy() -> bool:
	return action == ACTION_MOVE or action == ACTION_AIM or action == ACTION_RELOAD


## Where the raider will be once its current move finishes.
func destination() -> Vector2i:
	return path.back() if action == ACTION_MOVE and not path.is_empty() else cell


func offset() -> float:
	return stance - target


func in_band() -> bool:
	return absf(offset()) <= epsilon


func to_dict() -> Dictionary:
	var threats := {}
	for key: String in known_threats.keys():
		var entry: Dictionary = known_threats[key]
		threats[key] = {"cell": _v(entry["cell"]), "tick": entry["tick"]}
	var path_list: Array = []
	for c: Vector2i in path:
		path_list.append(_v(c))
	return {
		"id": id, "type": type, "cell": _v(cell),
		"hp": hp, "max_hp": max_hp, "ammo": ammo, "max_ammo": max_ammo,
		"move_range": move_range, "weapon_range": weapon_range,
		"accuracy": accuracy, "goes_for": goes_for,
		"stance": stance, "target": target, "epsilon": epsilon,
		"sensitivity": sensitivity, "panicking": panicking,
		"known_threats": threats, "last_contact_tick": last_contact_tick,
		"action": action, "action_until": action_until, "path": path_list,
		"step_from": _v(step_from), "step_started": step_started,
		"fire_ready_tick": fire_ready_tick, "decision_phase": decision_phase,
		"commit_until": commit_until, "interrupted": interrupted,
		"recent_events": recent_events.duplicate(true),
	}


static func from_dict(data: Dictionary) -> RaiderState:
	var r := RaiderState.new()
	r.id = int(data["id"])
	r.type = str(data["type"])
	r.cell = _cell(data["cell"])
	r.hp = int(data["hp"])
	r.max_hp = int(data["max_hp"])
	r.ammo = int(data["ammo"])
	r.max_ammo = int(data["max_ammo"])
	r.move_range = int(data["move_range"])
	r.weapon_range = int(data["weapon_range"])
	r.accuracy = float(data["accuracy"])
	r.goes_for = str(data["goes_for"])
	r.stance = float(data["stance"])
	r.target = float(data["target"])
	r.epsilon = float(data["epsilon"])
	r.sensitivity = float(data["sensitivity"])
	r.panicking = bool(data["panicking"])
	var threats: Dictionary = data["known_threats"]
	for key: String in threats.keys():
		var entry: Dictionary = threats[key]
		r.known_threats[key] = {"cell": _cell(entry["cell"]), "tick": int(entry["tick"])}
	r.last_contact_tick = int(data["last_contact_tick"])
	r.action = str(data["action"])
	r.action_until = int(data["action_until"])
	for c: Variant in data["path"]:
		r.path.append(_cell(c))
	r.step_from = _cell(data["step_from"])
	r.step_started = int(data["step_started"])
	r.fire_ready_tick = int(data["fire_ready_tick"])
	r.decision_phase = int(data["decision_phase"])
	r.commit_until = int(data["commit_until"])
	r.interrupted = bool(data["interrupted"])
	for e: Variant in data["recent_events"]:
		r.recent_events.append(e)
	return r


static func _v(c: Vector2i) -> Array:
	return [c.x, c.y]


static func _cell(value: Variant) -> Vector2i:
	if value is Vector2i:
		return value
	var a: Array = value
	return Vector2i(int(a[0]), int(a[1]))
