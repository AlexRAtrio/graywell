class_name FlowPlanner
extends RefCounted
## Plans the horde's routes on a TileGrid: shared flow fields toward one goal
## cell, so thousands of raiders steer with one lookup each.
##
## A raider can step onto open ground or onto a breakable structure. Entering
## a cell costs 1, plus a structure's remaining HP times `break_cost` (strong
## walls get walked round, weak ones broken), plus the cell's danger times a
## caution weight, superlinear so a spot where many died is avoided far more
## than scattered deaths suggest. Pure and deterministic: no nodes, no RNG.

var grid: TileGrid
var goal := Vector2i.ZERO
## Extra goal cells (as indices): the whole area the swarm wants to reach,
## when it's more than the one cell. Empty: just `goal`.
var goals := PackedInt32Array()
## Cells that are breakable structures (passable for planning): cell -> HP.
var structure_hp := {}
## Danger per cell index, from deaths and gunfire. Callers add and decay it.
var danger := PackedFloat32Array()
## What the horde remembers from earlier nights (told by survivors). Counts
## like danger but doesn't fade during a night.
var known := PackedFloat32Array()
## Everything marked as dangerous this night, without fading: what a
## survivor could tell the others.
var witnessed := PackedFloat32Array()
## Danger above this counts as this much when planning.
var danger_cap := 18.0
## Steps from the goal ignoring structures and danger (-1: unreachable).
var dist := PackedInt32Array()
## Unit step toward the nearest map edge, for raiders running away.
var flee := PackedVector2Array()
## Passable map-edge cells that can reach the goal.
var edge_cells: Array[Vector2i] = []

var _nbr := PackedInt32Array()   # 8 neighbour slots per cell, -1 = none


func _init(tile_grid: TileGrid, goal_cell: Vector2i, structures: Dictionary = {}) -> void:
	grid = tile_grid
	goal = goal_cell
	structure_hp = structures
	danger.resize(grid.cell_count())
	danger.fill(0.0)
	known.resize(grid.cell_count())
	known.fill(0.0)
	witnessed.resize(grid.cell_count())
	witnessed.fill(0.0)
	rebuild_static()


func traversable(c: Vector2i) -> bool:
	return grid.in_bounds(c) and (grid.is_passable(c) or structure_hp.has(c))


## Recomputes neighbours, plain distance, edge cells and the flee field. Call
## when terrain changes; placing or losing a structure on open ground doesn't
## need it, since structures stay steppable.
func rebuild_static() -> void:
	var count := grid.cell_count()
	var w := grid.width
	_nbr.resize(count * 8)
	_nbr.fill(-1)
	for i: int in range(count):
		var cell := grid.cell_at_index(i)
		if not traversable(cell):
			continue
		var k := 0
		for dir: Vector2i in TileGrid.DIRS:
			var next := cell + dir
			if not traversable(next):
				continue
			# No cutting corners past a block.
			if dir.x != 0 and dir.y != 0:
				if not traversable(cell + Vector2i(dir.x, 0)) or not traversable(cell + Vector2i(0, dir.y)):
					continue
			_nbr[i * 8 + k] = grid.index_of(next)
			k += 1
	dist = _bfs(_goal_set())
	edge_cells.clear()
	var edges := PackedInt32Array()
	for i: int in range(count):
		var c := grid.cell_at_index(i)
		if dist[i] > 0 and grid.is_edge(c) and grid.is_passable(c):
			edge_cells.append(c)
			edges.append(i)
	var edge_d := _bfs(edges)
	flee.resize(count)
	for i: int in range(count):
		flee[i] = Vector2.ZERO
		if edge_d[i] <= 0:
			continue
		for k: int in range(8):
			var j := _nbr[i * 8 + k]
			if j >= 0 and edge_d[j] >= 0 and edge_d[j] < edge_d[i]:
				flee[i] = Vector2(j % w - i % w, j / w - i / w).normalized()
				break


## The price of stepping onto each cell for a raider with these weights.
func enter_costs(break_cost: float, danger_weight: float) -> PackedFloat32Array:
	var count := grid.cell_count()
	var enter := PackedFloat32Array()
	enter.resize(count)
	enter.fill(1.0)
	if danger_weight > 0.0:
		for i: int in range(count):
			# Capped: past a point, more deaths don't make a cell scarier, or a
			# reckless crowd would circle the whole base looking for a clean gap.
			var d := minf(danger[i] + known[i], danger_cap)
			if d > 0.05:
				enter[i] += d * (1.0 + 0.15 * d) * danger_weight
	for c: Vector2i in structure_hp:
		enter[grid.index_of(c)] += float(structure_hp[c]) * break_cost
	return enter


## A flow field: for each cell, the unit step a raider should take.
func plan(break_cost: float, danger_weight: float) -> PackedVector2Array:
	var count := grid.cell_count()
	var w := grid.width
	var enter := enter_costs(break_cost, danger_weight)
	var cost := costs_to_goal(enter)
	var field := PackedVector2Array()
	field.resize(count)
	for i: int in range(count):
		if cost[i] <= 0.0 or cost[i] == INF:
			continue
		var best := -1
		var best_c := INF
		for k: int in range(8):
			var j := _nbr[i * 8 + k]
			if j >= 0 and cost[j] + enter[j] < best_c:
				best_c = cost[j] + enter[j]
				best = j
		if best >= 0:
			field[i] = Vector2(best % w - i % w, best / w - i / w).normalized()
	return field


## Dijkstra from the goal: cost[x] is what a raider on x still has to pay.
## `source` (default: the goal) is where the costs are counted from.
func costs_to_goal(enter: PackedFloat32Array, source: Vector2i = Vector2i(-1, -1)) -> PackedFloat32Array:
	var count := grid.cell_count()
	var cost := PackedFloat32Array()
	cost.resize(count)
	cost.fill(INF)
	var hc := PackedFloat32Array()
	var hi := PackedInt32Array()
	for start: int in (_goal_set() if source.x < 0 else PackedInt32Array([grid.index_of(source)])):
		cost[start] = 0.0
		hc.append(0.0)
		hi.append(start)
	while hc.size() > 0:
		var c0 := hc[0]
		var i0 := hi[0]
		var last := hc.size() - 1
		hc[0] = hc[last]
		hi[0] = hi[last]
		hc.resize(last)
		hi.resize(last)
		var k := 0
		while true:
			var l := 2 * k + 1
			if l >= last:
				break
			var m := l
			if l + 1 < last and hc[l + 1] < hc[l]:
				m = l + 1
			if hc[m] >= hc[k]:
				break
			var tc := hc[k]; hc[k] = hc[m]; hc[m] = tc
			var ti := hi[k]; hi[k] = hi[m]; hi[m] = ti
			k = m
		if c0 > cost[i0]:
			continue
		var nc := c0 + enter[i0]
		for s8: int in range(8):
			var ni := _nbr[i0 * 8 + s8]
			if ni < 0 or nc >= cost[ni]:
				continue
			cost[ni] = nc
			hc.append(nc)
			hi.append(ni)
			var j := hc.size() - 1
			while j > 0:
				var parent := (j - 1) / 2
				if hc[parent] <= hc[j]:
					break
				var tc := hc[j]; hc[j] = hc[parent]; hc[parent] = tc
				var ti := hi[j]; hi[j] = hi[parent]; hi[parent] = ti
				j = parent
	return cost


## Adds danger round a point, falling off with distance.
func add_danger(at: Vector2, amount: float, radius: int) -> void:
	var c := Vector2i(at.round())
	for dy: int in range(-radius, radius + 1):
		for dx: int in range(-radius, radius + 1):
			var q := c + Vector2i(dx, dy)
			if grid.in_bounds(q):
				var add := amount / (1.0 + dx * dx + dy * dy)
				danger[grid.index_of(q)] += add
				witnessed[grid.index_of(q)] += add


## What the horde guesses rather than saw: a flat patch of danger with a
## soft edge, e.g. the probable reach of a gun it can't see, or the
## neighbourhood of a catapult strike.
func add_threat_area(center: Vector2, radius: float, amount: float) -> void:
	var r := ceili(radius)
	var c := Vector2i(center.round())
	for dy: int in range(-r, r + 1):
		for dx: int in range(-r, r + 1):
			var q := c + Vector2i(dx, dy)
			if not grid.in_bounds(q):
				continue
			var d := Vector2(q).distance_to(center)
			if d <= radius:
				var add := amount * clampf((radius - d) / 1.5, 0.0, 1.0)
				danger[grid.index_of(q)] += add
				witnessed[grid.index_of(q)] += add


## Danger the horde now knows for sure (a killbox it just ran into): goes
## straight into what's remembered, not just tonight's live danger.
func add_known(center: Vector2, radius: float, amount: float, cap: float = 8.0) -> void:
	var r := ceili(radius)
	var c := Vector2i(center.round())
	for dy: int in range(-r, r + 1):
		for dx: int in range(-r, r + 1):
			var q := c + Vector2i(dx, dy)
			if grid.in_bounds(q) and Vector2(q).distance_to(center) <= radius:
				var k := grid.index_of(q)
				known[k] = minf(cap, known[k] + amount * (1.0 - Vector2(q).distance_to(center) / (radius + 1.0)))


## End of a night: survivors pass on a share (0..1) of what was witnessed.
## Older knowledge halves each night, so a changed defence is learned anew.
func remember(share: float, cap: float = 8.0) -> void:
	for i: int in range(known.size()):
		known[i] = minf(cap, known[i] * 0.5 + witnessed[i] * share)
	witnessed.fill(0.0)


func clear_danger() -> void:
	danger.fill(0.0)


func decay_danger(factor: float) -> void:
	for i: int in range(danger.size()):
		danger[i] *= factor


## Follows a field from `from` until it stops; the cells visited, for tests
## and route previews.
func trace(field: PackedVector2Array, from: Vector2i, max_steps: int = 1000) -> Array[Vector2i]:
	var cells: Array[Vector2i] = [from]
	var cell := from
	for _k: int in range(max_steps):
		var d := field[grid.index_of(cell)]
		if d == Vector2.ZERO:
			break
		cell += Vector2i(d.round())
		cells.append(cell)
	return cells


func _goal_set() -> PackedInt32Array:
	var out := PackedInt32Array([grid.index_of(goal)])
	for i: int in goals:
		if i != out[0]:
			out.append(i)
	return out


func _bfs(sources: PackedInt32Array) -> PackedInt32Array:
	var d := PackedInt32Array()
	d.resize(grid.cell_count())
	d.fill(-1)
	var queue := sources.duplicate()
	for s: int in sources:
		d[s] = 0
	var head := 0
	while head < queue.size():
		var i := queue[head]
		head += 1
		for k: int in range(8):
			var j := _nbr[i * 8 + k]
			if j >= 0 and d[j] < 0:
				d[j] = d[i] + 1
				queue.append(j)
	return d
