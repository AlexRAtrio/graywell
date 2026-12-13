class_name GameState
extends RefCounted
## All game state in one place. to_dict()/from_dict() for saves and replays.
## A replay is the seed plus the command log: Sim is deterministic.

const PHASE_BUILD := "build"
const PHASE_NIGHT := "night"
const PHASE_OVER := "over"

const KEEPER_ID := "keeper"

var game_seed: int = 0
var rng: Rng
var grid: TileGrid

var tick: int = 0
var wave: int = 1
var phase: String = PHASE_BUILD
## Ticks still to simulate in the current turn. The keeper can act only at 0.
var turn_ticks_left: int = 0
var outcome: String = ""
## True once the last night is cleared.
var won: bool = false

## Scrap to spend in the day; scrap earned in the current (or last) night.
var scrap: int = 0
var night_scrap: int = 0
## Structures the keeper built: cell -> kind ("crates").
var built: Dictionary = {}

var beacon_cell: Vector2i = Vector2i(6, 5)
var beacon_hp: int = 5
var beacon_max_hp: int = 5

var keeper_cell: Vector2i = Vector2i(6, 6)
var keeper_hp: int = 10
var keeper_max_hp: int = 10
var keeper_ammo: int = 6
var keeper_max_ammo: int = 6
var keeper_range: int = 9
## Action points left in the keeper's current turn.
var keeper_ap: int = 2
var keeper_max_ap: int = 2

var raiders: Array[RaiderState] = []
var next_raider_id: int = 1


## A new game on a hand-made level, in the build phase of wave 1.
static func create(config: GameConfig, seed_value: int, level: Level = null) -> GameState:
	if level == null:
		var map: Dictionary = config.balance.get("map", {})
		level = Level.load_file(str(map.get("level", Level.DEFAULT_PATH)))
	var state := empty(config, seed_value)
	if not level.is_valid():
		push_error("Level: " + "; ".join(level.errors))
		return state
	state.grid = level.build_grid()
	state.beacon_cell = level.beacon
	state.keeper_cell = level.keeper_start
	return state


## An all-open map with the beacon in the middle. For tests and as a base.
static func empty(config: GameConfig, seed_value: int) -> GameState:
	var state := GameState.new()
	state.game_seed = seed_value
	state.rng = Rng.new(seed_value)
	state.grid = TileGrid.new(config.integer("map.width", 13), config.integer("map.height", 11))
	state.beacon_cell = Vector2i(floori(state.grid.width / 2.0), floori(state.grid.height / 2.0))
	state.grid.set_terrain(state.beacon_cell, TileGrid.Terrain.BEACON)
	state.keeper_cell = state.beacon_cell + Vector2i(0, 1)
	state.beacon_max_hp = config.integer("beacon.hp", 5)
	state.beacon_hp = state.beacon_max_hp
	state.keeper_max_hp = config.integer("keeper.hp", 10)
	state.keeper_hp = state.keeper_max_hp
	state.keeper_max_ammo = config.integer("keeper.rounds", 6)
	state.keeper_ammo = state.keeper_max_ammo
	state.keeper_range = config.integer("keeper.range", 9)
	state.keeper_max_ap = config.integer("keeper.action_points", 2)
	state.keeper_ap = state.keeper_max_ap
	state.scrap = config.integer("economy.start_scrap", 10)
	return state


## Turn number, counting from 1.
func turn(ticks_per_turn: int = 10) -> int:
	return floori(float(tick) / maxi(1, ticks_per_turn)) + 1


## Nights to survive, from the config.
static func nights_to_win(config: GameConfig) -> int:
	return maxi(1, config.integer("waves.nights_to_win", 8))


func keeper_can_act() -> bool:
	return phase == PHASE_NIGHT and turn_ticks_left == 0


func raider_by_id(raider_id: int) -> RaiderState:
	for r: RaiderState in raiders:
		if r.id == raider_id:
			return r
	return null


func raider_at(cell: Vector2i) -> RaiderState:
	for r: RaiderState in raiders:
		if r.cell == cell:
			return r
	return null


## Cells units stand on or are walking to, except `except_id`'s own.
func occupied_cells(except_id: int = -1, include_keeper: bool = true) -> Dictionary:
	var cells := {}
	if include_keeper:
		cells[keeper_cell] = true
	for r: RaiderState in raiders:
		if r.id == except_id:
			continue
		cells[r.cell] = true
		cells[r.destination()] = true
	return cells


func spawn_raider(config: GameConfig, raider_type: String, at: Vector2i) -> RaiderState:
	var r := RaiderState.create(config, raider_type, next_raider_id, at, tick)
	next_raider_id += 1
	raiders.append(r)
	return r


func to_dict() -> Dictionary:
	var raider_list: Array = []
	for r: RaiderState in raiders:
		raider_list.append(r.to_dict())
	var built_list: Array = []
	for cell: Vector2i in built:
		built_list.append([cell.x, cell.y, built[cell]])
	return {
		"seed": game_seed, "rng_state": str(rng.get_state()), "grid": grid.to_dict(),
		"tick": tick, "wave": wave, "phase": phase,
		"turn_ticks_left": turn_ticks_left,
		"outcome": outcome, "won": won,
		"scrap": scrap, "night_scrap": night_scrap, "built": built_list,
		"keeper_ap": keeper_ap, "keeper_max_ap": keeper_max_ap,
		"beacon_cell": [beacon_cell.x, beacon_cell.y],
		"beacon_hp": beacon_hp, "beacon_max_hp": beacon_max_hp,
		"keeper_cell": [keeper_cell.x, keeper_cell.y],
		"keeper_hp": keeper_hp, "keeper_max_hp": keeper_max_hp,
		"keeper_ammo": keeper_ammo, "keeper_max_ammo": keeper_max_ammo,
		"keeper_range": keeper_range,
		"raiders": raider_list, "next_raider_id": next_raider_id,
	}


static func from_dict(data: Dictionary) -> GameState:
	var state := GameState.new()
	state.game_seed = int(data["seed"])
	state.rng = Rng.new(state.game_seed)
	state.rng.set_state(str(data["rng_state"]).to_int())
	state.grid = TileGrid.from_dict(data["grid"])
	state.tick = int(data["tick"])
	state.wave = int(data["wave"])
	state.phase = str(data["phase"])
	state.turn_ticks_left = int(data["turn_ticks_left"])
	state.outcome = str(data["outcome"])
	state.won = bool(data["won"])
	state.scrap = int(data["scrap"])
	state.night_scrap = int(data["night_scrap"])
	for b: Variant in data["built"]:
		state.built[Vector2i(int(b[0]), int(b[1]))] = str(b[2])
	state.keeper_ap = int(data["keeper_ap"])
	state.keeper_max_ap = int(data["keeper_max_ap"])
	var bc: Array = data["beacon_cell"]
	state.beacon_cell = Vector2i(int(bc[0]), int(bc[1]))
	state.beacon_hp = int(data["beacon_hp"])
	state.beacon_max_hp = int(data["beacon_max_hp"])
	var kc: Array = data["keeper_cell"]
	state.keeper_cell = Vector2i(int(kc[0]), int(kc[1]))
	state.keeper_hp = int(data["keeper_hp"])
	state.keeper_max_hp = int(data["keeper_max_hp"])
	state.keeper_ammo = int(data["keeper_ammo"])
	state.keeper_max_ammo = int(data["keeper_max_ammo"])
	state.keeper_range = int(data["keeper_range"])
	for rd: Variant in data["raiders"]:
		state.raiders.append(RaiderState.from_dict(rd))
	state.next_raider_id = int(data["next_raider_id"])
	return state
