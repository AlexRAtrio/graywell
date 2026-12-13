class_name Sim
extends RefCounted
## Advances the game one tick at a time. step(state, commands) applies the
## commands, simulates one tick and returns what happened as a list of events.
## Deterministic: same state + same commands = same result.
##
## Commands (Dictionaries):
##   {"type": "build", "kind": "crates", "cell": Vector2i}   day: costs scrap
##   {"type": "remove", "cell": Vector2i}            day: takes a build back, full refund
##   {"type": "place_keeper", "cell": Vector2i}      day: reposition freely
##   {"type": "start_night"}                         day
##   {"type": "move", "cell": Vector2i}              night, 1 AP
##   {"type": "shoot", "target": int}                night, 1 AP, raider id
##   {"type": "reload"}                              night, 1 AP
##   {"type": "wait"}                                night: ends the keeper's turn
## The keeper has `keeper.action_points` AP a turn. Actions happen at once;
## when the AP run out (or the keeper waits) the turn of `time.ticks_per_turn`
## ticks plays out and the AP refill.
##
## Events are Dictionaries with a "type" and fields that depend on it:
##   keeper_move, keeper_shot, keeper_reload, keeper_wait, raider_move,
##   raider_shot, raider_reload, stance, panic, rally, decision, killed,
##   sabotage, built, removed, keeper_placed, scrap, night_started,
##   night_cleared, game_over, rejected

var config: GameConfig


func _init(game_config: GameConfig) -> void:
	config = game_config


func ticks_per_turn() -> int:
	return maxi(1, config.integer("time.ticks_per_turn", 10))


func step(state: GameState, commands: Array = []) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	for command: Variant in commands:
		_apply_command(state, command, events)
	if state.phase == GameState.PHASE_NIGHT and state.turn_ticks_left > 0:
		_simulate_tick(state, events)
	return events


## Applies a keeper command and simulates the rest of the turn in one go.
func run_turn(state: GameState, command: Dictionary) -> Array[Dictionary]:
	var events := step(state, [command])
	while state.phase == GameState.PHASE_NIGHT and state.turn_ticks_left > 0:
		events.append_array(step(state))
	return events


# --- Commands ------------------------------------------------------------------

func _apply_command(state: GameState, command: Dictionary, events: Array[Dictionary]) -> void:
	var kind := str(command.get("type", ""))
	match state.phase:
		GameState.PHASE_BUILD:
			match kind:
				"build":
					_build(state, str(command.get("kind", "crates")), command.get("cell", TileGrid.NO_CELL), events)
				"remove":
					_remove(state, command.get("cell", TileGrid.NO_CELL), events)
				"place_keeper":
					_place_keeper(state, command.get("cell", TileGrid.NO_CELL), events)
				"start_night":
					_start_night(state, events)
				_:
					_reject(events, kind, "not during the build phase")
		GameState.PHASE_NIGHT:
			if not state.keeper_can_act():
				_reject(events, kind, "the turn is still running")
				return
			var cost := action_cost(kind)
			if kind != "wait" and cost > state.keeper_ap:
				_reject(events, kind, "not enough action points")
				return
			var ok := false
			match kind:
				"move":
					ok = _keeper_move(state, command.get("cell", TileGrid.NO_CELL), events)
				"shoot":
					ok = _keeper_shoot(state, int(command.get("target", -1)), events)
				"reload":
					ok = _keeper_reload(state, events)
				"wait":
					events.append({"type": "keeper_wait"})
					state.keeper_ap = 0
					ok = true
				_:
					_reject(events, kind, "unknown command")
			if not ok or state.phase != GameState.PHASE_NIGHT:
				return
			state.keeper_ap = maxi(0, state.keeper_ap - cost)
			if state.keeper_ap == 0:
				state.turn_ticks_left = ticks_per_turn()
		_:
			_reject(events, kind, "the game is over")


func _reject(events: Array[Dictionary], kind: String, why: String) -> void:
	events.append({"type": "rejected", "command": kind, "reason": why})


## AP an action costs, from keeper.cost_<action>.
func action_cost(kind: String) -> int:
	match kind:
		"move", "shoot", "reload":
			return config.integer("keeper.cost_" + kind, 1)
	return 0


## Scrap a structure costs, from structures.<kind>.cost.
func build_cost(kind: String) -> int:
	return config.integer("structures.%s.cost" % kind, 5)


## Structures that can be built so far, and the terrain each one becomes.
const BUILDABLE := {"crates": TileGrid.Terrain.SANDBAGS}


func can_build(state: GameState, kind: String, cell: Vector2i) -> bool:
	return (state.phase == GameState.PHASE_BUILD and BUILDABLE.has(kind)
		and state.scrap >= build_cost(kind)
		and state.grid.get_terrain(cell) == TileGrid.Terrain.OPEN
		and cell != state.keeper_cell
		and TileGrid.distance(cell, state.beacon_cell) <= config.integer("build.radius", 6))


func _build(state: GameState, kind: String, cell: Vector2i, events: Array[Dictionary]) -> void:
	if not can_build(state, kind, cell):
		_reject(events, "build", "can't build there")
		return
	state.grid.set_terrain(cell, BUILDABLE[kind])
	state.built[cell] = kind
	state.scrap -= build_cost(kind)
	events.append({"type": "built", "kind": kind, "cell": cell, "scrap": state.scrap})


func _remove(state: GameState, cell: Vector2i, events: Array[Dictionary]) -> void:
	if not state.built.has(cell):
		_reject(events, "remove", "nothing of yours there")
		return
	var kind: String = state.built[cell]
	state.built.erase(cell)
	state.grid.set_terrain(cell, TileGrid.Terrain.OPEN)
	state.scrap += build_cost(kind)
	events.append({"type": "removed", "kind": kind, "cell": cell, "scrap": state.scrap})


func can_place_keeper(state: GameState, cell: Vector2i) -> bool:
	return (state.phase == GameState.PHASE_BUILD and state.grid.in_bounds(cell)
		and state.grid.is_passable(cell) and cell != state.keeper_cell)


func _place_keeper(state: GameState, cell: Vector2i, events: Array[Dictionary]) -> void:
	if not can_place_keeper(state, cell):
		_reject(events, "place_keeper", "can't stand there")
		return
	var from := state.keeper_cell
	state.keeper_cell = cell
	events.append({"type": "keeper_placed", "from": from, "to": cell})


## Scrap a raider pays: its kill value, or its rout value.
func scrap_for(raider_type: String, routed: bool = false) -> int:
	var stats := config.raider(raider_type)
	return int(stats.get("rout_scrap" if routed else "kill_scrap", 0))


func _award_scrap(state: GameState, amount: int, why: String, events: Array[Dictionary]) -> void:
	if amount <= 0:
		return
	state.scrap += amount
	state.night_scrap += amount
	events.append({"type": "scrap", "amount": amount, "reason": why, "scrap": state.scrap})


func _start_night(state: GameState, events: Array[Dictionary]) -> void:
	state.phase = GameState.PHASE_NIGHT
	state.turn_ticks_left = 0
	state.keeper_ap = state.keeper_max_ap
	state.night_scrap = 0
	var spawned := Waves.spawn(state, config)
	events.append({"type": "night_started", "wave": state.wave, "count": spawned.size()})
	# No build timer in turn-based mode, so calling the night pays the flat bonus.
	_award_scrap(state, config.integer("economy.call_early_flat", 5), "Called the night", events)


## Cells the keeper can move to this turn.
func keeper_moves(state: GameState) -> Dictionary:
	var blocked := state.occupied_cells(-1, false)
	var reach := state.grid.reachable(state.keeper_cell, config.integer("keeper.move_tiles_per_ap", 2), blocked)
	reach.erase(state.keeper_cell)
	return reach


func keeper_can_shoot(state: GameState, raider: RaiderState) -> bool:
	return (raider != null and state.keeper_can_act() and state.keeper_ammo > 0
		and state.grid.can_see(state.keeper_cell, raider.cell, state.keeper_range))


func keeper_hit_chance(state: GameState, raider: RaiderState) -> float:
	return Rules.hit_chance(config, state.grid, state.keeper_cell, raider.cell, 0.0, false)


func _keeper_move(state: GameState, cell: Vector2i, events: Array[Dictionary]) -> bool:
	if not keeper_moves(state).has(cell):
		_reject(events, "move", "can't reach that hex")
		return false
	var from := state.keeper_cell
	state.keeper_cell = cell
	events.append({"type": "keeper_move", "from": from, "to": cell})
	return true


func _keeper_shoot(state: GameState, target_id: int, events: Array[Dictionary]) -> bool:
	var target := state.raider_by_id(target_id)
	if not keeper_can_shoot(state, target):
		_reject(events, "shoot", "no clear shot")
		return false
	state.keeper_ammo -= 1
	var p := keeper_hit_chance(state, target)
	var hit := state.rng.chance(p)
	Belief.hear_shot(state, GameState.KEEPER_ID, state.keeper_cell)
	events.append({"type": "keeper_shot", "from": state.keeper_cell, "to": target.cell,
		"target": target.id, "hit": hit, "chance": p})
	if hit:
		_damage_raider(state, target, events)
	else:
		_bump(state, target, config.num("event_deltas.shot_at_missed", -5) * target.sensitivity, "Shot at", events)
	return true


func _damage_raider(state: GameState, target: RaiderState, events: Array[Dictionary]) -> void:
	target.hp -= 1
	if target.hp <= 0:
		state.raiders.erase(target)
		events.append({"type": "killed", "id": target.id, "raider_type": target.type, "cell": target.cell})
		_award_scrap(state, scrap_for(target.type), "Killed a " + target.type, events)
		var radius := config.integer("event_deltas.ally_killed_radius", 5)
		for other: RaiderState in state.raiders:
			if TileGrid.distance(other.cell, target.cell) <= radius:
				_bump(state, other, config.num("event_deltas.ally_killed", -10) * other.sensitivity,
					"Ally killed nearby", events)
		if state.raiders.is_empty():
			_end_night(state, events)
		return
	_bump(state, target, config.num("event_deltas.hit", -20) * target.sensitivity, "Hit", events)
	for other: RaiderState in state.raiders:
		if other != target and TileGrid.distance(other.cell, target.cell) == 1:
			_bump(state, other, config.num("event_deltas.adjacent_ally_hit", -2), "Ally hit next to it", events)


func _keeper_reload(state: GameState, events: Array[Dictionary]) -> bool:
	if state.keeper_ammo >= state.keeper_max_ammo:
		_reject(events, "reload", "rifle is full")
		return false
	state.keeper_ammo = state.keeper_max_ammo
	events.append({"type": "keeper_reload"})
	for r: RaiderState in state.raiders:
		if Belief.sees_keeper(config, state, r):
			_bump(state, r, config.num("event_deltas.saw_keeper_reload", 5), "Saw keeper reload", events)
	return true


func _end_night(state: GameState, events: Array[Dictionary]) -> void:
	state.turn_ticks_left = 0
	events.append({"type": "night_cleared", "wave": state.wave, "scrap": state.night_scrap})
	if state.wave >= GameState.nights_to_win(config):
		state.won = true
		_game_over(state, "The ship landed. You held all %d nights." % state.wave, events)
		return
	state.phase = GameState.PHASE_BUILD
	state.wave += 1
	state.keeper_hp = mini(state.keeper_max_hp, state.keeper_hp + config.integer("keeper.heal_between_nights", 3))
	state.keeper_ammo = state.keeper_max_ammo


func _game_over(state: GameState, why: String, events: Array[Dictionary]) -> void:
	state.phase = GameState.PHASE_OVER
	state.turn_ticks_left = 0
	state.outcome = why
	events.append({"type": "game_over", "reason": why, "wave": state.wave})


# --- One tick --------------------------------------------------------------------

func _simulate_tick(state: GameState, events: Array[Dictionary]) -> void:
	Belief.update_all(config, state)
	_accrue_stance(state, events)
	for r: RaiderState in state.raiders.duplicate():
		_advance_action(state, r, events)
		if state.phase != GameState.PHASE_NIGHT:
			return
	var interval := maxi(1, config.integer("time.decision_interval_ticks", 5))
	for r: RaiderState in state.raiders:
		if r.is_busy():
			continue
		var on_schedule := state.tick % interval == r.decision_phase and state.tick >= r.commit_until
		if r.interrupted or on_schedule:
			_decide(state, r, events)
	state.tick += 1
	state.turn_ticks_left -= 1
	if state.turn_ticks_left == 0:
		_end_of_turn(state, events)
		state.keeper_ap = state.keeper_max_ap


## Per-turn values are applied as per-tick fractions.
func _accrue_stance(state: GameState, events: Array[Dictionary]) -> void:
	var per_tick := 1.0 / ticks_per_turn()
	for r: RaiderState in state.raiders:
		var value := Rules.position_value(config, state.grid, r, r.cell)
		var mods := Rules.turn_modifiers(config, state, r)
		var delta := float(value["delta"]) + Rules.sum_deltas(mods)
		r.stance = Rules.clamp_stance(config, r.stance + delta * per_tick)
		_update_panic(r, events)


func _advance_action(state: GameState, r: RaiderState, events: Array[Dictionary]) -> void:
	if not r.is_busy() or state.tick < r.action_until:
		return
	match r.action:
		RaiderState.ACTION_MOVE:
			var next: Vector2i = r.path.pop_front()
			var from := r.cell
			r.cell = next
			events.append({"type": "raider_move", "id": r.id, "from": from, "to": next})
			var blocked := state.occupied_cells(r.id)
			if r.path.is_empty() or r.interrupted or blocked.has(r.path[0]):
				r.path.clear()
				r.action = RaiderState.ACTION_IDLE
			else:
				r.step_from = r.cell
				r.step_started = state.tick
				r.action_until = state.tick + config.integer("time.move_hex_ticks", 4)
		RaiderState.ACTION_AIM:
			r.action = RaiderState.ACTION_IDLE
			_raider_fire(state, r, events)
		RaiderState.ACTION_RELOAD:
			r.action = RaiderState.ACTION_IDLE
			r.ammo = r.max_ammo
			events.append({"type": "raider_reload", "id": r.id})


func _raider_fire(state: GameState, r: RaiderState, events: Array[Dictionary]) -> void:
	if r.ammo <= 0 or not Belief.sees_keeper(config, state, r):
		return
	r.ammo -= 1
	var p := Rules.hit_chance(config, state.grid, r.cell, state.keeper_cell, r.accuracy, true)
	var hit := state.rng.chance(p)
	events.append({"type": "raider_shot", "id": r.id, "from": r.cell, "to": state.keeper_cell,
		"hit": hit, "chance": p})
	if not hit:
		return
	state.keeper_hp -= 1
	if state.keeper_hp <= 0:
		_game_over(state, "The keeper was taken down.", events)
		return
	for other: RaiderState in state.raiders:
		if Belief.sees_keeper(config, state, other):
			_bump(state, other, config.num("event_deltas.saw_keeper_hit", 5), "Saw keeper get hit", events)


func _decide(state: GameState, r: RaiderState, events: Array[Dictionary]) -> void:
	var record := StanceAI.decide(config, state, r)
	r.decision = record
	r.recent_events.clear()
	r.interrupted = false
	r.commit_until = state.tick + config.integer("time.commit_ticks", 5)
	var pick := record.pick
	events.append({"type": "decision", "id": r.id, "kind": pick.get("kind", "hold")})
	match str(pick.get("kind", "hold")):
		"move":
			var path := state.grid.find_path(r.cell, pick["cell"], state.occupied_cells(r.id))
			if path.is_empty() or path.size() > r.move_range:
				r.action = RaiderState.ACTION_HOLD
				return
			r.path = path
			r.action = RaiderState.ACTION_MOVE
			r.step_from = r.cell
			r.step_started = state.tick
			r.action_until = state.tick + config.integer("time.move_hex_ticks", 4)
		"shoot":
			r.action = RaiderState.ACTION_AIM
			r.action_until = state.tick + config.integer("time.aim_fire_ticks", 3)
			r.fire_ready_tick = state.tick + config.integer("time.fire_cooldown_ticks", 10)
			_shift(r, config.num("action_deltas.fire", -1), events)
		"reload":
			r.action = RaiderState.ACTION_RELOAD
			r.action_until = state.tick + config.integer("time.reload_ticks", 10)
			if Rules.exposed_to_beliefs(config, state.grid, r, r.cell):
				_shift(r, config.num("action_deltas.reload_visible", -2), events)
		_:
			r.action = RaiderState.ACTION_HOLD


func _end_of_turn(state: GameState, events: Array[Dictionary]) -> void:
	for r: RaiderState in state.raiders:
		if r.cell == state.beacon_cell:
			state.beacon_hp -= 1
			events.append({"type": "sabotage", "id": r.id, "beacon_hp": state.beacon_hp})
	if state.beacon_hp <= 0:
		_game_over(state, "The beacon went dark.", events)


# --- Stance changes ----------------------------------------------------------------

## An event that hits the raider: changes S at once, is remembered for the
## inspector, and lets the raider re-think before its commitment runs out.
func _bump(state: GameState, r: RaiderState, delta: float, label: String, events: Array[Dictionary]) -> void:
	if is_zero_approx(delta):
		return
	r.stance = Rules.clamp_stance(config, r.stance + delta)
	r.recent_events.append({"label": label, "delta": delta})
	r.interrupted = true
	events.append({"type": "stance", "id": r.id, "cell": r.cell, "delta": delta, "label": label})
	_update_panic(r, events)


## The stance cost of the raider's own action (firing, reloading exposed).
func _shift(r: RaiderState, delta: float, events: Array[Dictionary]) -> void:
	r.stance = Rules.clamp_stance(config, r.stance + delta)
	_update_panic(r, events)


func _update_panic(r: RaiderState, events: Array[Dictionary]) -> void:
	if not r.panicking and r.stance <= config.num("stance.panic_threshold", -60):
		r.panicking = true
		events.append({"type": "panic", "id": r.id, "cell": r.cell})
	elif r.panicking and r.stance > config.num("stance.rally_threshold", -40):
		r.panicking = false
		events.append({"type": "rally", "id": r.id, "cell": r.cell})
