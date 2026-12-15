class_name TopdownMap
extends Node2D
## Spike-only top-down map: a large generated level drawn with placeholder
## pixel shapes, 16 px tiles. Terrain lives in a TileGrid so the horde code can
## path on it. R1 replaces this with hand-made levels and real art.

const TILE := 16

enum Ground { SNOW, ROAD, ICE }

var grid: TileGrid
var ground := PackedByteArray()
var pines := {}          # cell -> true (passable, drawn as trees)
var structures := {}     # cell -> {kind, hp, max_hp}: what the player built
var parts := {}          # extra cells of multi-tile buildings -> their anchor
var beacon := Vector2i.ZERO
var time := 0.0


func generate(width: int, height: int, seed_value: int) -> void:
	grid = TileGrid.new(width, height)
	ground.resize(width * height)
	beacon = Vector2i(width / 2, height / 2)
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.06
	var noise2 := FastNoiseLite.new()
	noise2.seed = seed_value + 7
	noise2.frequency = 0.11
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for y: int in range(height):
		for x: int in range(width):
			var c := Vector2i(x, y)
			var d := TileGrid.distance(c, beacon)
			var n := noise.get_noise_2d(x, y)
			var m := noise2.get_noise_2d(x, y)
			if d <= 5:
				continue
			if n > 0.42:
				grid.set_terrain(c, TileGrid.Terrain.ROCK)
			elif n < -0.5:
				ground[x + y * width] = Ground.ICE
			elif m > 0.35:
				pines[c] = true
	# Roads: a cross through the beacon, slightly wobbling.
	for x: int in range(width):
		var y := beacon.y + roundi(noise.get_noise_1d(x * 3.0) * 4.0)
		for t: int in [y, y + 1]:
			_road(Vector2i(x, t))
	for y: int in range(height):
		var x := beacon.x + roundi(noise.get_noise_1d(y * 3.0 + 99.0) * 4.0)
		for t: int in [x, x + 1]:
			_road(Vector2i(t, y))
	# A ruined town: hollow wall rectangles with gaps.
	for i: int in range(14):
		var w := rng.randi_range(4, 8)
		var h := rng.randi_range(3, 6)
		var at := Vector2i(rng.randi_range(2, width - w - 3), rng.randi_range(2, height - h - 3))
		if TileGrid.distance(at, beacon) < 9:
			continue
		for x: int in range(w):
			for y: int in range(h):
				if x == 0 or y == 0 or x == w - 1 or y == h - 1:
					if rng.randf() < 0.82:
						grid.set_terrain(at + Vector2i(x, y), TileGrid.Terrain.WALL)
	# A ring of rock around the beacon plateau with four gaps.
	for y: int in range(height):
		for x: int in range(width):
			var c := Vector2i(x, y)
			if TileGrid.distance(c, beacon) == 7 and absi(x - beacon.x) > 1 and absi(y - beacon.y) > 1:
				grid.set_terrain(c, TileGrid.Terrain.ROCK)
	grid.set_terrain(beacon, TileGrid.Terrain.BEACON)
	queue_redraw()


func _road(c: Vector2i) -> void:
	if grid.in_bounds(c) and TileGrid.distance(c, beacon) > 7:
		grid.set_terrain(c, TileGrid.Terrain.OPEN)
		ground[c.x + c.y * grid.width] = Ground.ROAD
		pines.erase(c)


func _draw() -> void:
	var w := grid.width
	for y: int in range(grid.height):
		for x: int in range(w):
			var c := Vector2i(x, y)
			var r := Rect2(x * TILE, y * TILE, TILE, TILE)
			var h := hash(c)
			match ground[x + y * w]:
				Ground.ROAD:
					draw_rect(r, Color("#5d5750"))
					if h % 3 == 0:
						draw_rect(Rect2(r.position + Vector2(3 + h % 7, 5), Vector2(3, 1)), Color("#45403b"))
				Ground.ICE:
					draw_rect(r, Color("#77a0bb"))
					if h % 4 == 0:
						draw_line(r.position + Vector2(3, 4), r.position + Vector2(9, 10), Color("#a8cbe0"))
				_:
					draw_rect(r, Color("#b3c0cf") if h % 5 else Color("#a9b6c6"))
					if h % 7 == 0:
						draw_rect(Rect2(r.position + Vector2(h % 11, (h / 11) % 13), Vector2(2, 1)), Color("#dde6ee"))
	# Blocks and props on top, row by row so taller things overlap the row above.
	for y: int in range(grid.height):
		for x: int in range(w):
			var c := Vector2i(x, y)
			var p := Vector2(x * TILE, y * TILE)
			match grid.get_terrain(c):
				TileGrid.Terrain.WALL:
					if structures.has(c):
						if structures[c]["kind"] != "wall":
							continue
						draw_rect(Rect2(p + Vector2(0, -4), Vector2(TILE, TILE)), Color("#84572f"))
						draw_rect(Rect2(p + Vector2(0, -4), Vector2(TILE, 3)), Color("#ab7a45"))
						draw_rect(Rect2(p + Vector2(0, TILE - 4), Vector2(TILE, 4)), Color("#5c3a1f"))
						draw_line(p + Vector2(5, -1), p + Vector2(5, TILE - 4), Color("#5c3a1f"))
						draw_line(p + Vector2(11, -1), p + Vector2(11, TILE - 4), Color("#5c3a1f"))
						continue
					draw_rect(Rect2(p + Vector2(0, -4), Vector2(TILE, TILE)), Color("#7d756b"))
					draw_rect(Rect2(p + Vector2(0, -4), Vector2(TILE, 4)), Color("#b3c0cf"))
					draw_rect(Rect2(p + Vector2(0, TILE - 4), Vector2(TILE, 4)), Color("#46413d"))
				TileGrid.Terrain.ROCK:
					draw_circle(p + Vector2(8, 9), 8.0, Color("#393b40"))
					draw_circle(p + Vector2(8, 8), 7.0, Color("#77777a"))
					draw_circle(p + Vector2(6, 6), 3.5, Color("#b3c0cf"))
				TileGrid.Terrain.BEACON:
					draw_rect(Rect2(p + Vector2(-4, -2), Vector2(24, 20)), Color("#46413d"))
					draw_rect(Rect2(p + Vector2(-2, -4), Vector2(20, 18)), Color("#7d756b"))
					draw_circle(p + Vector2(8, 5), 6.0, Color("#2f4c50"))
			if pines.has(c):
				draw_circle(p + Vector2(9, 10), 6.0, Color(0, 0, 0, 0.18))
				draw_circle(p + Vector2(8, 8), 6.5, Color("#1c3029"))
				draw_circle(p + Vector2(7, 7), 4.5, Color("#2a4338"))
				draw_circle(p + Vector2(6, 5), 2.0, Color("#dde6ee"))
