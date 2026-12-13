class_name TileGrid
extends RefCounted
## Square tile grid, drawn isometric by the game. Cells are Vector2i(x, y).
## Holds the terrain and answers distance, neighbours, line of sight and pathing.
## Movement is 8-directional; a diagonal step can't cut the corner of a
## blocking tile. Distance is Chebyshev (a diagonal step counts as 1).
##
## Part of core/: no Node, no scene tree, no Input, no global RNG.

enum Terrain { OPEN, ROCK, RUINS, SANDBAGS, BEACON, WALL }

const DIRS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(-1, 1), Vector2i(-1, -1), Vector2i(1, -1),
]
const NO_CELL := Vector2i(-1, -1)

var width: int
var height: int
var terrain: PackedInt32Array


func _init(grid_width: int = 13, grid_height: int = 11) -> void:
	width = grid_width
	height = grid_height
	terrain = PackedInt32Array()
	terrain.resize(width * height)
	terrain.fill(Terrain.OPEN)


func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < width and cell.y < height


func index_of(cell: Vector2i) -> int:
	return cell.y * width + cell.x


@warning_ignore("integer_division")
func cell_at_index(index: int) -> Vector2i:
	return Vector2i(index % width, index / width)


func cell_count() -> int:
	return width * height


func get_terrain(cell: Vector2i) -> int:
	if not in_bounds(cell):
		return Terrain.ROCK
	return terrain[index_of(cell)]


func set_terrain(cell: Vector2i, value: int) -> void:
	if in_bounds(cell):
		terrain[index_of(cell)] = value


func is_passable(cell: Vector2i) -> bool:
	if not in_bounds(cell):
		return false
	var t := get_terrain(cell)
	return t != Terrain.ROCK and t != Terrain.WALL


func blocks_sight(cell: Vector2i) -> bool:
	var t := get_terrain(cell)
	return t == Terrain.ROCK or t == Terrain.WALL


func is_edge(cell: Vector2i) -> bool:
	return cell.x == 0 or cell.y == 0 or cell.x == width - 1 or cell.y == height - 1


static func distance(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))


func neighbours(cell: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for dir: Vector2i in DIRS:
		var next := cell + dir
		if in_bounds(next):
			result.append(next)
	return result


## Neighbours you can step to from `cell`: passable, and for diagonals both
## side tiles passable too (no squeezing between two blocks or round a corner).
func steps_from(cell: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for dir: Vector2i in DIRS:
		var next := cell + dir
		if not is_passable(next):
			continue
		if dir.x != 0 and dir.y != 0:
			if not is_passable(cell + Vector2i(dir.x, 0)) or not is_passable(cell + Vector2i(0, dir.y)):
				continue
		result.append(next)
	return result


# --- Line of sight -----------------------------------------------------------

## A line between tile centres; a blocking tile strictly between the ends stops
## it. Where the line passes exactly through a corner, one open side is enough.
## The ends themselves never block. Symmetric.
func line_of_sight(a: Vector2i, b: Vector2i) -> bool:
	if distance(a, b) <= 1:
		return true
	return _clear_line(a, b, 1e-4) or _clear_line(a, b, -1e-4)


func _clear_line(a: Vector2i, b: Vector2i, nudge: float) -> bool:
	var steps := maxi(absi(b.x - a.x), absi(b.y - a.y)) * 4
	var from := Vector2(a)
	var to := Vector2(b)
	var side := Vector2(-(to.y - from.y), to.x - from.x).normalized() * nudge
	for i: int in range(1, steps):
		var p := from.lerp(to, float(i) / steps) + side
		var cell := Vector2i(roundi(p.x), roundi(p.y))
		if cell == a or cell == b:
			continue
		if not in_bounds(cell) or blocks_sight(cell):
			return false
	return true


## True if `from` sees `to` within `max_range` tiles.
func can_see(from: Vector2i, to: Vector2i, max_range: int) -> bool:
	return distance(from, to) <= max_range and line_of_sight(from, to)


# --- Pathing -----------------------------------------------------------------

## Cells reachable from `from` in at most `max_steps` moves, mapped to their step
## count. `blocked` holds occupied cells (keys). `from` itself is included at 0.
## Breadth-first in a fixed order, so the result order is deterministic.
func reachable(from: Vector2i, max_steps: int, blocked: Dictionary = {}) -> Dictionary:
	var steps := {from: 0}
	var queue: Array[Vector2i] = [from]
	var head := 0
	while head < queue.size():
		var cell := queue[head]
		head += 1
		var d: int = steps[cell]
		if d >= max_steps:
			continue
		for next: Vector2i in steps_from(cell):
			if steps.has(next) or blocked.has(next):
				continue
			steps[next] = d + 1
			queue.append(next)
	return steps


## Shortest path from `from` to `to`, excluding `from`. Empty if unreachable.
func find_path(from: Vector2i, to: Vector2i, blocked: Dictionary = {}) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if from == to:
		return result
	var parent := {from: from}
	var queue: Array[Vector2i] = [from]
	var head := 0
	while head < queue.size():
		var cell := queue[head]
		head += 1
		if cell == to:
			break
		for next: Vector2i in steps_from(cell):
			if parent.has(next):
				continue
			if blocked.has(next) and next != to:
				continue
			parent[next] = cell
			queue.append(next)
	if not parent.has(to):
		return result
	var cell := to
	while cell != from:
		result.push_front(cell)
		cell = parent[cell]
	return result


func to_dict() -> Dictionary:
	return {"width": width, "height": height, "terrain": Array(terrain)}


static func from_dict(data: Dictionary) -> TileGrid:
	var grid := TileGrid.new(int(data.get("width", 13)), int(data.get("height", 11)))
	var cells: Array = data.get("terrain", [])
	for i: int in range(mini(cells.size(), grid.terrain.size())):
		grid.terrain[i] = int(cells[i])
	return grid
