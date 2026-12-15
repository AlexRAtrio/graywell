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
## River cells and bridge cells, for the sim (weather and blowing bridges).
var water_cells: Array[Vector2i] = []
var bridge_cells: Array[Vector2i] = []
## Set by the game from the sim: blown bridge cells, and a frozen river.
var blown := {}
var frozen := false
var _tint := FastNoiseLite.new()
## What the beacon keeps alive on this level, beyond its own cell: fields or a
## power line (HordeSim.set_ward). Empty on the classic levels.
var ward_cells: Array[Vector2i] = []
var _ward := {}          # cell -> "field" or "line" (or "relay"), for drawing
const FIELD_SOIL := Color("#7a6248")
const FIELD_ROW := Color("#5f4a35")
const FIELD_CROP := Color("#6f9a4f")
const FIELD_EDGE := Color("#4c3b2a")
const CABLE := Color("#2a2f36")
const CABLE_GLOW := Color("#7ff6ff")


const WATER := 3   # extra ground kind: deep river, impassable (terrain ROCK)
const WATER_C := Color("#4f7f9a")
const WATER_LIGHT := Color("#7fa9c0")


## The level: "Graywell Hold". The beacon stands on a plateau ringed by
## cliffs, with four natural gaps in the ring: west (the town road), north-east
## (the bridge road), south-east and south-west (narrow, steep). Outside:
##   - north: a mountain ridge with one pass;
##   - west: a pine forest, then the ruined town in the south-west, a maze of
##     houses and narrow streets;
##   - east: a river with two bridges and an icy ford to the south;
##   - south: a frozen lake, wide open and fast;
##   - a broken outer ridge between them that splits the horde's approaches.
func generate(width: int, height: int, seed_value: int) -> void:
	grid = TileGrid.new(width, height)
	ground.resize(width * height)
	ground.fill(Ground.SNOW)
	bridge_cells.clear()
	water_cells.clear()
	pines.clear()
	beacon = Vector2i(width / 2 - 4, height / 2 - 4)
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.08
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var river_x := width - 30
	var lake := Vector2(width * 0.55, height - 10)
	var town := Rect2i(6, height - 34, 34, 28)
	# Gaps in the plateau ring (angle in degrees, half-width in tiles).
	var gaps := [[180.0, 2.5], [-40.0, 2.0], [40.0, 1.5], [135.0, 1.2]]
	# The outer ridge: an arc of cliffs with breaks, further out.
	var outer_breaks := [[180.0, 4.0], [-80.0, 3.0], [-10.0, 5.0], [70.0, 4.0], [120.0, 3.0]]
	for y: int in range(height):
		for x: int in range(width):
			var c := Vector2i(x, y)
			var i := x + y * width
			var off := Vector2(c - beacon) * Vector2(1.0, 1.35)
			var r := off.length()
			var ang := rad_to_deg(off.angle())
			var wob := noise.get_noise_2d(x * 1.1, y * 1.1) * 2.0
			# Mountain ridge along the north edge, with one pass.
			var top := 6.0 + noise.get_noise_1d(x * 1.5) * 4.0 + (6.0 if absi(x - width / 4) < 10 else 0.0)
			if y < top and absi(x - (width / 2 + 14)) > 2:
				grid.set_terrain(c, TileGrid.Terrain.ROCK)
				continue
			# The plateau ring.
			if r > 13.0 + wob and r < 16.0 + wob and not _in_gap(ang, r, gaps):
				grid.set_terrain(c, TileGrid.Terrain.ROCK)
				continue
			# The broken outer ridge.
			if r > 27.0 + wob * 1.5 and r < 29.5 + wob * 1.5 and not _in_gap(ang, r, outer_breaks) and y > top + 2:
				grid.set_terrain(c, TileGrid.Terrain.ROCK)
				continue
			# The river, three wide, wandering; an icy ford in the south.
			var rx := river_x + roundi(noise.get_noise_1d(y * 2.0 + 50.0) * 3.0)
			if x >= rx - 1 and x <= rx + 1:
				if y > height - 20 and y < height - 14:
					ground[i] = Ground.ICE
					continue
				ground[i] = WATER
				grid.set_terrain(c, TileGrid.Terrain.ROCK)
				continue
			# The frozen lake.
			if (Vector2(c) - lake).length() < 9.0 + wob * 2.0:
				ground[i] = Ground.ICE
				continue
			# Forest west of the plateau.
			if x > 8 and x < 34 and y < height - 36 and noise.get_noise_2d(x * 2.0, y * 2.0) > -0.05 and rng.randf() < 0.55:
				pines[c] = true
	_town(town, rng)
	# Roads: west through the town gate to the plateau, east over two bridges.
	var mid := beacon.y
	for x: int in range(0, beacon.x):
		for t: int in [mid, mid + 1]:
			_bridge_road(Vector2i(x, t))
	var ne_y := beacon.y - 12
	for x: int in range(beacon.x + 10, width):
		for t: int in [ne_y, ne_y + 1]:
			_bridge_road(Vector2i(x, t))
	for y: int in range(ne_y, beacon.y - 6):
		_bridge_road(Vector2i(beacon.x + 10, y))
	var se_y := beacon.y + 16
	for x: int in range(beacon.x + 6, width):
		for t: int in [se_y, se_y + 1]:
			_bridge_road(Vector2i(x, t))
	grid.set_terrain(beacon, TileGrid.Terrain.BEACON)
	for wi: int in range(ground.size()):
		if ground[wi] == WATER:
			water_cells.append(grid.cell_at_index(wi))
	queue_redraw()


# --- Ward levels: a big area to defend ----------------------------------------

## "Hearthfields": the open valley (the pass), with the colony's heated
## fields spread round the beacon. Every alien that reaches any field costs
## the beacon, so the whole field edge, about 70 tiles of it, is the line.
func generate_fields(width: int, height: int, seed_value: int) -> void:
	generate_pass(width, height, seed_value)
	_clear_ward()
	for y: int in range(beacon.y - 9, beacon.y + 10):
		for x: int in range(beacon.x - 13, beacon.x + 14):
			var c := Vector2i(x, y)
			var off := Vector2(c - beacon) * Vector2(1.0, 1.4)
			var wob := sin(float(x) * 0.7) * 0.8 + cos(float(y) * 0.9) * 0.8
			if off.length() <= 12.0 + wob and grid.in_bounds(c) and grid.get_terrain(c) == TileGrid.Terrain.OPEN:
				_add_ward(c, "field")
	queue_redraw()


## "The Long Line": Graywell plateau, but the beacon feeds a pumping station
## out by the old town through a cable along the west road, 30 tiles long.
## Cut it anywhere and the beacon pays: the plateau gaps are not enough.
func generate_powerline(width: int, height: int, seed_value: int) -> void:
	generate(width, height, seed_value)
	_clear_ward()
	var y := beacon.y
	var end_x := beacon.x - 32
	for x: int in range(end_x, beacon.x):
		_add_ward(Vector2i(x, y), "line")
	for dy: int in range(-2, 3):
		for dx: int in range(-2, 3):
			if dx * dx + dy * dy <= 5:
				_add_ward(Vector2i(end_x + dx, y + dy), "relay")
	queue_redraw()


## "The Old Square": the Drowned City, but the beacon keeps the whole square
## (and the survivors' gardens in it) alive: everything open within 11 tiles.
## Five bridges and the streets in between, rather than one doorstep.
func generate_square(width: int, height: int, seed_value: int) -> void:
	generate_city(width, height, seed_value)
	_clear_ward()
	for y: int in range(beacon.y - 11, beacon.y + 12):
		for x: int in range(beacon.x - 11, beacon.x + 12):
			var c := Vector2i(x, y)
			if Vector2(c - beacon).length() <= 10.5 and grid.in_bounds(c) and grid.get_terrain(c) == TileGrid.Terrain.OPEN and ground[x + y * width] != WATER:
				_add_ward(c, "field")
	queue_redraw()


func _clear_ward() -> void:
	ward_cells.clear()
	_ward.clear()


func _add_ward(c: Vector2i, kind: String) -> void:
	if not grid.in_bounds(c) or grid.get_terrain(c) != TileGrid.Terrain.OPEN or ground[c.x + c.y * grid.width] == WATER:
		return
	if _ward.has(c):
		return
	_ward[c] = kind
	ward_cells.append(c)
	pines.erase(c)


func _draw_ward() -> void:
	for c: Vector2i in _ward:
		var p := Vector2(c) * TILE
		var r := Rect2(p, Vector2(TILE, TILE))
		match String(_ward[c]):
			"field":
				draw_rect(r, FIELD_SOIL)
				for k: int in [3, 8, 13]:
					draw_line(p + Vector2(1, k + 0.5), p + Vector2(TILE - 1, k + 0.5), FIELD_ROW)
					var hv := hash(c * 3 + Vector2i(k, 0))
					for j: int in range(3):
						draw_rect(Rect2(p + Vector2(2 + (hv >> j) % 4 + j * 5, k - 1), Vector2(2, 2)), FIELD_CROP)
				_edges(c, r, func(n: Vector2i) -> bool: return _ward.has(n), FIELD_EDGE, 1.0)
			"line":
				draw_rect(Rect2(p + Vector2(0, 6), Vector2(TILE, 4)), CABLE)
				if (c.x + c.y) % 3 == 0:
					draw_rect(Rect2(p + Vector2(6, 7), Vector2(3, 2)), CABLE_GLOW)
			"relay":
				draw_rect(r, Color("#5a6068"))
				_edges(c, r, func(n: Vector2i) -> bool: return _ward.has(n) and _ward[n] == "relay", INK, 1.0)
				if (c.x + c.y) % 2 == 0:
					draw_rect(Rect2(p + Vector2(5, 5), Vector2(6, 6)), CABLE_GLOW.darkened(0.3))


func _in_gap(ang: float, r: float, gaps: Array) -> bool:
	for g: Array in gaps:
		var half := rad_to_deg(float(g[1]) / r)
		if absf(wrapf(ang - float(g[0]), -180.0, 180.0)) <= half:
			return true
	return false


## The ruined town: a grid of houses (stone walls, a door, some walls fallen)
## along narrow streets.
func _town(area: Rect2i, rng: RandomNumberGenerator) -> void:
	for by: int in range(area.position.y, area.end.y - 4, 7):
		for bx: int in range(area.position.x, area.end.x - 5, 8):
			if rng.randf() < 0.15:
				continue   # an empty plot: a little square
			var w := rng.randi_range(4, 6)
			var h := rng.randi_range(3, 5)
			var door := rng.randi_range(0, 3)
			for y: int in range(h):
				for x: int in range(w):
					if not (x == 0 or y == 0 or x == w - 1 or y == h - 1):
						continue
					var is_door := (door == 0 and y == 0 and x == w / 2) or (door == 1 and y == h - 1 and x == w / 2) \
						or (door == 2 and x == 0 and y == h / 2) or (door == 3 and x == w - 1 and y == h / 2)
					if is_door or rng.randf() < 0.12:
						continue
					var c := Vector2i(bx + x, by + y)
					if grid.in_bounds(c) and grid.get_terrain(c) == TileGrid.Terrain.OPEN:
						grid.set_terrain(c, TileGrid.Terrain.WALL)
						pines.erase(c)


## The old level, "the Graywell pass": a broad valley between cliffs
## to the north and south. The beacon sits in the middle. A river cuts the
## east side, crossed by two bridges; the west is open ground. A couple of
## rock spurs and ruins break the plain, but most of it is free to build on.
func generate_pass(width: int, height: int, seed_value: int) -> void:
	grid = TileGrid.new(width, height)
	ground.resize(width * height)
	ground.fill(Ground.SNOW)
	bridge_cells.clear()
	water_cells.clear()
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
	for wi: int in range(ground.size()):
		if ground[wi] == WATER:
			water_cells.append(grid.cell_at_index(wi))
	queue_redraw()


## "The Drowned City": the beacon stands in the old square of a flooded city.
## Two rivers cut the map: one across the north, one down the east, so the
## square sits on an island reached by five bridges (and the ice when it
## snows). Around it, a grid of city blocks: streets two wide, houses with
## doors and fallen walls, a few open plazas. North-west, a canyon maze of
## rock. Every approach is a choice of streets, which makes it a map of
## chokepoints, detours and bridges to blow.
func generate_city(width: int, height: int, seed_value: int) -> void:
	grid = TileGrid.new(width, height)
	ground.resize(width * height)
	ground.fill(Ground.SNOW)
	bridge_cells.clear()
	water_cells.clear()
	pines.clear()
	beacon = Vector2i(width / 2 - 6, height / 2 + 4)
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.09
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var river_y := beacon.y - 15
	var river_x := beacon.x + 19
	# Rivers first: the north one runs from the west edge to the east river,
	# which runs the full height.
	for y: int in range(height):
		for x: int in range(width):
			var c := Vector2i(x, y)
			var ry := river_y + roundi(noise.get_noise_1d(x * 2.0) * 2.5)
			var rx := river_x + roundi(noise.get_noise_1d(y * 2.0 + 77.0) * 2.5)
			var in_n := y >= ry - 1 and y <= ry + 1 and x <= rx
			var in_e := x >= rx - 1 and x <= rx + 1
			if in_n or in_e:
				ground[x + y * width] = WATER
				grid.set_terrain(c, TileGrid.Terrain.ROCK)
	# The canyon maze, north-west of the north river.
	# Ridges where smooth noise crosses zero: winding walls of rock with gaps.
	var ridge := FastNoiseLite.new()
	ridge.seed = seed_value + 1
	ridge.frequency = 0.05
	ridge.fractal_type = FastNoiseLite.FRACTAL_NONE
	for y: int in range(0, river_y - 2):
		for x: int in range(0, width):
			var c := Vector2i(x, y)
			if grid.get_terrain(c) != TileGrid.Terrain.OPEN:
				continue
			var v := absf(ridge.get_noise_2d(x, y))
			var gap := noise.get_noise_2d(x * 0.5, y * 0.5) > 0.3
			var west := x < width / 2
			if (west and v < 0.16 and not gap) or (not west and ridge.get_noise_2d(x * 1.4 + 400.0, y * 1.4) > 0.5):
				grid.set_terrain(c, TileGrid.Terrain.ROCK)
			elif v > 0.4 and rng.randf() < 0.1:
				pines[c] = true
	# City blocks everywhere south of the north river, both sides of the
	# east one, keeping a square round the beacon clear.
	var block := 9            # 7 of buildings, 2 of street
	for by: int in range(river_y + 3, height - 2, block):
		for bx: int in range(1, width - 1, block):
			var plot := Rect2i(bx, by, block - 2, block - 2)
			if Vector2(plot.get_center()).distance_to(Vector2(beacon)) < 10.0:
				continue
			var roll := rng.randf()
			if roll < 0.12:
				continue   # a plaza
			if roll < 0.2:
				for k: int in range(6):
					pines[plot.position + Vector2i(rng.randi_range(0, plot.size.x - 1), rng.randi_range(0, plot.size.y - 1))] = true
				continue   # an overgrown yard
			_house(plot, rng)
	# A few ruined houses north of the river, among the rocks.
	for k: int in range(5):
		var at := Vector2i(rng.randi_range(width / 2 + 2, width - 12), rng.randi_range(3, river_y - 9))
		_house(Rect2i(at, Vector2i(6, 5)), rng)
	# Roads: the main street east-west past the beacon, a north road over the
	# river, and streets over the east river.
	for x: int in range(width):
		for t: int in [beacon.y, beacon.y + 1]:
			_bridge_road(Vector2i(x, t))
	for y: int in range(0, beacon.y):
		for t: int in [beacon.x, beacon.x + 1]:
			_bridge_road(Vector2i(t, y))
	for y: int in range(0, beacon.y):
		for t: int in [beacon.x - 26, beacon.x - 25]:
			_bridge_road(Vector2i(t, y))
	for x: int in range(beacon.x, width):
		for t: int in [beacon.y - 9, beacon.y - 8]:
			_bridge_road(Vector2i(x, t))
	for x: int in range(beacon.x, width):
		for t: int in [beacon.y + 12, beacon.y + 13]:
			_bridge_road(Vector2i(x, t))
	for y: int in range(beacon.y - 9, beacon.y + 14):
		_bridge_road(Vector2i(river_x - 5, y))
	# The square round the beacon: open, paved.
	for y: int in range(-6, 7):
		for x: int in range(-7, 8):
			var c := beacon + Vector2i(x, y)
			if grid.in_bounds(c) and ground[c.x + c.y * width] != WATER:
				grid.set_terrain(c, TileGrid.Terrain.OPEN)
				pines.erase(c)
				if absi(x) <= 5 and absi(y) <= 4:
					ground[c.x + c.y * width] = Ground.ROAD
	grid.set_terrain(beacon, TileGrid.Terrain.BEACON)
	for wi: int in range(ground.size()):
		if ground[wi] == WATER:
			water_cells.append(grid.cell_at_index(wi))
	queue_redraw()


## One city house: stone walls round the plot's edge with a door, some
## walls fallen, sometimes split in two rooms.
func _house(plot: Rect2i, rng: RandomNumberGenerator) -> void:
	var door := rng.randi_range(0, 3)
	var split := rng.randf() < 0.4
	for y: int in range(plot.size.y):
		for x: int in range(plot.size.x):
			var edge := x == 0 or y == 0 or x == plot.size.x - 1 or y == plot.size.y - 1
			var inner := split and x == plot.size.x / 2 and y != plot.size.y / 2
			if not (edge or inner):
				continue
			var is_door := (door == 0 and y == 0 and absi(x - plot.size.x / 2) <= 0) \
				or (door == 1 and y == plot.size.y - 1 and absi(x - plot.size.x / 2) <= 0) \
				or (door == 2 and x == 0 and y == plot.size.y / 2) \
				or (door == 3 and x == plot.size.x - 1 and y == plot.size.y / 2)
			if is_door or rng.randf() < 0.1:
				continue
			var c := plot.position + Vector2i(x, y)
			if grid.in_bounds(c) and grid.get_terrain(c) == TileGrid.Terrain.OPEN and ground[c.x + c.y * grid.width] != WATER:
				grid.set_terrain(c, TileGrid.Terrain.WALL)
				pines.erase(c)


func _bridge_road(c: Vector2i) -> void:
	if not grid.in_bounds(c) or TileGrid.distance(c, beacon) <= 7:
		return
	var i := c.x + c.y * grid.width
	if grid.get_terrain(c) == TileGrid.Terrain.ROCK and ground[i] != WATER:
		return   # roads don't cut through cliffs
	if ground[i] == WATER and not bridge_cells.has(c):
		bridge_cells.append(c)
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
			if bridge_cells.has(c):
				_draw_bridge(c, r)
				continue
			match ground[x + y * w]:
				Ground.ROAD:
					draw_rect(r, GRAVEL)
					for k: int in range(3):
						var s := hash(c * 7 + Vector2i(k, k * 3))
						draw_rect(Rect2(r.position + Vector2(s % 14, (s / 14) % 14), Vector2(1, 1)), GRAVEL_EDGE)
					_edges(c, r, func(n: Vector2i) -> bool: return not grid.in_bounds(n) or ground[n.x + n.y * w] == Ground.ROAD, GRAVEL_EDGE, 1.0)
				WATER:
					if frozen:
						draw_rect(r, ICE)
						if hv % 3 == 0:
							draw_line(r.position + Vector2(3, 11), r.position + Vector2(10, 4), ICE_LIGHT)
					else:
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
	_draw_ward()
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
					if parts.has(c):
						continue   # under a big building, drawn by the game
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


## A plank bridge over the river; blown, just water (or ice) with charred stubs.
func _draw_bridge(c: Vector2i, r: Rect2) -> void:
	if blown.has(c):
		draw_rect(r, ICE if frozen else WATER_C)
		if hash(c) % 2 == 0:
			draw_rect(Rect2(r.position + Vector2(2, 3), Vector2(4, 2)), Color("#3a2a1c"))
		return
	draw_rect(r, WOOD)
	for k: int in range(4):
		draw_line(r.position + Vector2(0, 2 + k * 4), r.position + Vector2(TILE, 2 + k * 4), WOOD_LINE)


func _solid(c: Vector2i) -> bool:
	if not grid.in_bounds(c):
		return false
	var t := grid.get_terrain(c)
	if t == TileGrid.Terrain.WALL and (parts.has(c) or (structures.has(c) and structures[c]["kind"] != "wall")):
		return false
	if ground[c.x + c.y * grid.width] == WATER:
		return false
	return t == TileGrid.Terrain.ROCK or t == TileGrid.Terrain.WALL


func _is_wood(n: Vector2i) -> bool:
	return structures.has(n) and structures[n]["kind"] == "wall"


func _is_stone(n: Vector2i) -> bool:
	return grid.in_bounds(n) and grid.get_terrain(n) == TileGrid.Terrain.WALL and not structures.has(n) and not parts.has(n)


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
