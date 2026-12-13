class_name HexGrid
extends RefCounted
## Odd-r offset hex grid, pointy-top. Cells are Vector2i(column, row).
## Holds the terrain and answers distance, neighbours, line of sight and pathing.
##
## Part of core/: no Node, no scene tree, no Input, no global RNG.

enum Terrain { OPEN, ROCK, RUINS, SANDBAGS, BEACON }

## Axial directions, starting east and going counter-clockwise.
const AXIAL_DIRS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1),
	Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1),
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
	return in_bounds(cell) and get_terrain(cell) != Terrain.ROCK


func blocks_sight(cell: Vector2i) -> bool:
	return get_terrain(cell) == Terrain.ROCK


func is_edge(cell: Vector2i) -> bool:
	return cell.x == 0 or cell.y == 0 or cell.x == width - 1 or cell.y == height - 1


# --- Coordinates -------------------------------------------------------------

static func to_axial(cell: Vector2i) -> Vector2i:
	return Vector2i(cell.x - ((cell.y - (cell.y & 1)) >> 1), cell.y)


static func from_axial(axial: Vector2i) -> Vector2i:
	return Vector2i(axial.x + ((axial.y - (axial.y & 1)) >> 1), axial.y)


static func distance(a: Vector2i, b: Vector2i) -> int:
	var d := to_axial(a) - to_axial(b)
	return maxi(maxi(absi(d.x), absi(d.y)), absi(d.x + d.y))


## Rounds fractional axial coordinates to the nearest hex (cube rounding).
static func axial_round(q: float, r: float) -> Vector2i:
	var s := -q - r
	var rq := roundf(q)
	var rr := roundf(r)
	var rs := roundf(s)
	var dq := absf(rq - q)
	var dr := absf(rr - r)
	var ds := absf(rs - s)
	if dq > dr and dq > ds:
		rq = -rr - rs
	elif dr > ds:
		rr = -rq - rs
	return Vector2i(int(rq), int(rr))


func neighbours(cell: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var axial := to_axial(cell)
	for dir: Vector2i in AXIAL_DIRS:
		var next := from_axial(axial + dir)
		if in_bounds(next):
			result.append(next)
	return result


# --- Line of sight -----------------------------------------------------------

## Hex line between centres; rock on any cell strictly between the ends blocks it.
## The ends themselves never block, so you can see a unit standing next to a rock.
func line_of_sight(a: Vector2i, b: Vector2i) -> bool:
	if a == b:
		return true
	var n := distance(a, b)
	var qa := Vector2(to_axial(a))
	var qb := Vector2(to_axial(b))
	for i: int in range(1, n):
		var t := float(i) / float(n)
		# Tiny nudges pick a consistent side when the line runs along an edge.
		var p := qa.lerp(qb, t) + Vector2(1e-6, 2e-6)
		var cell := from_axial(axial_round(p.x, p.y))
		if not in_bounds(cell) or blocks_sight(cell):
			return false
	return true


## True if `from` sees `to` within `max_range` hexes.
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
		for next: Vector2i in neighbours(cell):
			if steps.has(next) or not is_passable(next) or blocked.has(next):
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
		for next: Vector2i in neighbours(cell):
			if parent.has(next) or not is_passable(next):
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


static func from_dict(data: Dictionary) -> HexGrid:
	var grid := HexGrid.new(int(data.get("width", 13)), int(data.get("height", 11)))
	var cells: Array = data.get("terrain", [])
	for i: int in range(mini(cells.size(), grid.terrain.size())):
		grid.terrain[i] = int(cells[i])
	return grid
