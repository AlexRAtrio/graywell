class_name ColonyMap
extends TopdownMap
## The same generated level as the spike, drawn in a flat colony-sim style:
## straight top-down, muted ground, solid blocks merged into outlined shapes,
## round outlined trees with soft shadows, a faint grid while building.

const INK := Color("#1d1a17")
const SNOW_A := Color("#d3d8da")
const SNOW_B := Color("#e0e3e2")
const GRAVEL := Color("#a49b8d")
const GRAVEL_EDGE := Color("#8d8476")
const ICE := Color("#a6c4d4")
const ICE_LIGHT := Color("#c9dde7")
const ROCK := Color("#64605b")
const ROCK_TOP := Color("#7d7871")
const STONE := Color("#9a958c")
const STONE_LINE := Color("#7a756d")
const WOOD := Color("#a0703f")
const WOOD_LINE := Color("#7a522b")
const LEAF := Color("#4d6a3f")
const LEAF_LIGHT := Color("#668753")

var show_grid := false
var _tint := FastNoiseLite.new()


const WATER := 3   # extra ground kind: deep river, impassable (terrain ROCK)
const WATER_C := Color("#4f7f9a")
const WATER_LIGHT := Color("#7fa9c0")


## The first designed level, "the Graywell pass": a broad valley between cliffs
## to the north and south. The beacon sits in the middle. A river cuts the
## east side, crossed by two bridges; the west is open ground. A couple of
## rock spurs and ruins break the plain, but most of it is free to build on.
func generate(width: int, height: int, seed_value: int) -> void:
	grid = TileGrid.new(width, height)
	ground.resize(width * height)
	ground.fill(Ground.SNOW)
	pines.clear()
	beacon = Vector2i(width / 2 - 6, height / 2)
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.08
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var river_x := beacon.x + 20
	for y: int in range(height):
		for x: int in range(width):
			var c := Vector2i(x, y)
			var edge := 7.0 + noise.get_noise_1d(x * 1.7) * 4.0
			var edge_s := 7.0 + noise.get_noise_1d(x * 1.7 + 300.0) * 4.0
			# Cliffs north and south, with two spurs reaching into the valley.
			var spur := 0.0
			if absi(x - (beacon.x - 22)) < 3:
				spur = 12.0 - absi(x - (beacon.x - 22)) * 2.0
			if y < edge + spur * 0.9 or y > height - 1 - edge_s - (spur * 0.6 if absi(x - (beacon.x - 12)) < 3 else 0.0):
				grid.set_terrain(c, TileGrid.Terrain.ROCK)
				continue
			if absi(x - (beacon.x - 12)) < 3 and y > height - 1 - edge_s - 10.0 + absi(x - (beacon.x - 12)) * 2.0:
				grid.set_terrain(c, TileGrid.Terrain.ROCK)
				continue
			# The river, three wide, wandering a little.
			var rx := river_x + roundi(noise.get_noise_1d(y * 2.0 + 50.0) * 3.0)
			if x >= rx - 1 and x <= rx + 1:
				ground[x + y * width] = WATER
				grid.set_terrain(c, TileGrid.Terrain.ROCK)
				continue
			var d := TileGrid.distance(c, beacon)
			if d > 10 and noise.get_noise_2d(x * 1.3, y * 1.3) > 0.45 and rng.randf() < 0.7:
				pines[c] = true
	# Roads: the valley road west-east through the beacon; two bridges.
	for x: int in range(width):
		var y := beacon.y + roundi(noise.get_noise_1d(x * 2.0 + 900.0) * 2.0)
		for t: int in [y, y + 1]:
			_bridge_road(Vector2i(x, t))
	var north_y := beacon.y - 12
	for x: int in range(river_x - 6, width):
		for t: int in [north_y, north_y + 1]:
			_bridge_road(Vector2i(x, t))
	for y: int in range(north_y, beacon.y + 1):
		_bridge_road(Vector2i(river_x - 6, y))
	# Ruins on the west plain.
	for at: Vector2i in [beacon + Vector2i(-30, -6), beacon + Vector2i(-16, 8)]:
		for x: int in range(5):
			for y: int in range(4):
				if (x == 0 or y == 0 or x == 4 or y == 3) and rng.randf() < 0.65:
					grid.set_terrain(at + Vector2i(x, y), TileGrid.Terrain.WALL)
	grid.set_terrain(beacon, TileGrid.Terrain.BEACON)
	queue_redraw()


func _bridge_road(c: Vector2i) -> void:
	if not grid.in_bounds(c) or TileGrid.distance(c, beacon) <= 7:
		return
	var i := c.x + c.y * grid.width
	if grid.get_terrain(c) == TileGrid.Terrain.ROCK and ground[i] != WATER:
		return   # roads don't cut through cliffs
	grid.set_terrain(c, TileGrid.Terrain.OPEN)
	ground[i] = Ground.ROAD
	pines.erase(c)


func _draw() -> void:
	_tint.seed = 3
	_tint.frequency = 0.05
	var w := grid.width
	var h := grid.height
	# Ground.
	for y: int in range(h):
		for x: int in range(w):
			var c := Vector2i(x, y)
			var r := Rect2(x * TILE, y * TILE, TILE, TILE)
			var hv := hash(c)
			match ground[x + y * w]:
				Ground.ROAD:
					draw_rect(r, GRAVEL)
					for k: int in range(3):
						var s := hash(c * 7 + Vector2i(k, k * 3))
						draw_rect(Rect2(r.position + Vector2(s % 14, (s / 14) % 14), Vector2(1, 1)), GRAVEL_EDGE)
					_edges(c, r, func(n: Vector2i) -> bool: return not grid.in_bounds(n) or ground[n.x + n.y * w] == Ground.ROAD, GRAVEL_EDGE, 1.0)
				WATER:
					draw_rect(r, WATER_C)
					if hv % 3 == 0:
						draw_line(r.position + Vector2(2 + hv % 5, 5), r.position + Vector2(8 + hv % 5, 5), WATER_LIGHT)
				Ground.ICE:
					draw_rect(r, ICE)
					if hv % 3 == 0:
						draw_line(r.position + Vector2(3, 11), r.position + Vector2(10, 4), ICE_LIGHT)
				_:
					var t := 0.5 + 0.5 * _tint.get_noise_2d(x, y)
					draw_rect(r, SNOW_A.lerp(SNOW_B, t))
					if hv % 9 == 0:
						draw_rect(Rect2(r.position + Vector2(hv % 13, (hv / 13) % 13), Vector2(2, 1)), SNOW_A.darkened(0.12))
	if show_grid:
		var gc := Color(0, 0, 0, 0.06)
		for x: int in range(w + 1):
			draw_line(Vector2(x * TILE, 0), Vector2(x * TILE, h * TILE), gc)
		for y: int in range(h + 1):
			draw_line(Vector2(0, y * TILE), Vector2(w * TILE, y * TILE), gc)
	# Shadows first, so no block or tree casts onto another's top.
	for y: int in range(h):
		for x: int in range(w):
			var c := Vector2i(x, y)
			var p := Vector2(x * TILE, y * TILE)
			if _solid(c) and not _solid(c + Vector2i(0, 1)):
				draw_rect(Rect2(p + Vector2(0, TILE), Vector2(TILE, 3)), Color(0, 0, 0, 0.12))
			if pines.has(c) and not _solid(c):
				_ellipse(p + Vector2(10, 12), Vector2(7, 4), Color(0, 0, 0, 0.15))
	# Blocks and props.
	for y: int in range(h):
		for x: int in range(w):
			var c := Vector2i(x, y)
			var p := Vector2(x * TILE, y * TILE)
			var r := Rect2(p, Vector2(TILE, TILE))
			match grid.get_terrain(c):
				TileGrid.Terrain.ROCK:
					if ground[x + y * w] == WATER:
						continue
					_block(c, r, ROCK, ROCK_TOP, func(n: Vector2i) -> bool: return grid.get_terrain(n) == TileGrid.Terrain.ROCK and not (grid.in_bounds(n) and ground[n.x + n.y * grid.width] == WATER))
				TileGrid.Terrain.WALL:
					if structures.has(c):
						if structures[c]["kind"] != "wall":
							continue
						_block(c, r, WOOD, WOOD.lightened(0.15), _is_wood)
						for k: int in [5, 10]:
							draw_line(p + Vector2(k + 0.5, 2), p + Vector2(k + 0.5, TILE - 2), WOOD_LINE)
					else:
						_block(c, r, STONE, STONE.lightened(0.12), _is_stone)
						var off := 0 if y % 2 == 0 else 4
						draw_line(p + Vector2(0, 8.5), p + Vector2(TILE, 8.5), STONE_LINE)
						draw_line(p + Vector2(off + 4.5, 2), p + Vector2(off + 4.5, 8), STONE_LINE)
						draw_line(p + Vector2(off + 8.5, 9), p + Vector2(off + 8.5, 14), STONE_LINE)
				TileGrid.Terrain.BEACON:
					var b := Rect2(p - Vector2(5, 5), Vector2(26, 26))
					draw_rect(b, INK)
					draw_rect(b.grow(-2), Color("#8a8f94"))
					draw_rect(b.grow(-5), Color("#6c7177"))
					draw_circle(p + Vector2(8, 8), 6.0, INK)
					draw_circle(p + Vector2(8, 8), 4.5, Color("#3b5257"))
			if pines.has(c):
				draw_circle(p + Vector2(8, 7), 7.5, INK)
				draw_circle(p + Vector2(8, 7), 6.5, LEAF)
				draw_circle(p + Vector2(6.5, 5.5), 3.5, LEAF_LIGHT)
				draw_circle(p + Vector2(6, 4.5), 1.5, Color("#eef1f0"))


func _solid(c: Vector2i) -> bool:
	if not grid.in_bounds(c):
		return false
	var t := grid.get_terrain(c)
	if t == TileGrid.Terrain.WALL and structures.has(c) and structures[c]["kind"] != "wall":
		return false
	if ground[c.x + c.y * grid.width] == WATER:
		return false
	return t == TileGrid.Terrain.ROCK or t == TileGrid.Terrain.WALL


func _is_wood(n: Vector2i) -> bool:
	return structures.has(n) and structures[n]["kind"] == "wall"


func _is_stone(n: Vector2i) -> bool:
	return grid.in_bounds(n) and grid.get_terrain(n) == TileGrid.Terrain.WALL and not structures.has(n)


## A solid block that merges with same-kind neighbours: outlined only on the
## sides that face something else, with a lighter band on an open top side.
func _block(c: Vector2i, r: Rect2, fill: Color, top: Color, same: Callable) -> void:
	# (water cells count as "other" so cliffs get an outline along the river)
	draw_rect(r, INK)
	var n: bool = not same.call(c + Vector2i(0, -1))
	var s: bool = not same.call(c + Vector2i(0, 1))
	var wst: bool = not same.call(c + Vector2i(-1, 0))
	var e: bool = not same.call(c + Vector2i(1, 0))
	var inner := Rect2(r.position + Vector2(2 if wst else 0, 2 if n else 0), Vector2.ZERO)
	inner.end = r.end - Vector2(2 if e else 0, 2 if s else 0)
	draw_rect(inner, fill)
	if n:
		draw_rect(Rect2(inner.position, Vector2(inner.size.x, 2)), top)


## A 1 px line on each side of r whose neighbour fails `same`.
func _edges(c: Vector2i, r: Rect2, same: Callable, color: Color, width: float) -> void:
	if not same.call(c + Vector2i(0, -1)):
		draw_rect(Rect2(r.position, Vector2(TILE, width)), color)
	if not same.call(c + Vector2i(0, 1)):
		draw_rect(Rect2(r.position + Vector2(0, TILE - width), Vector2(TILE, width)), color)
	if not same.call(c + Vector2i(-1, 0)):
		draw_rect(Rect2(r.position, Vector2(width, TILE)), color)
	if not same.call(c + Vector2i(1, 0)):
		draw_rect(Rect2(r.position + Vector2(TILE - width, 0), Vector2(width, TILE)), color)


func _ellipse(c: Vector2, r: Vector2, color: Color) -> void:
	draw_set_transform(c, 0.0, Vector2(1.0, r.y / r.x))
	draw_circle(Vector2.ZERO, r.x, color)
	draw_set_transform(Vector2.ZERO)
