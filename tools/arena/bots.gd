class_name ArenaBots
extends RefCounted
## Scripted players for headless runs (tools/arena, tools/balance). Each day a
## bot repairs everything, then spends its scrap on its own kind of base.
##
##   none     builds nothing (the floor)
##   naive    turrets scattered round the beacon
##   funnel   a wall ring with one gap, mines in the gap, guns behind (alias: killbox)
##   gaps     guns inside the plateau, walls in its cliff gaps
##   mixed    a loose ring of MGs, catapults, lights, turrets, generators (alias: spread)
##   turtle   everything packed tight inside two closed wall rings
##   maze     two wall rings with gaps on opposite sides, guns along the corridor

static func _try(sim: HordeSim, what: String, c: Vector2i) -> void:
	if sim.can_place(what, c):
		sim._place(what, c)


static func build(bot: String, sim: HordeSim, rng: RandomNumberGenerator) -> void:
	var b := sim.beacon
	for c: Vector2i in sim.structures.keys():
		sim._repair(c)
	match bot:
		"naive":
			for _k: int in range(3000):
				if sim.scrap < 40:
					break
				_try(sim, "turret", b + Vector2i(rng.randi_range(-7, 7), rng.randi_range(-7, 7)))
		"funnel":
			var r := 9
			for y: int in range(-r, r + 1):
				for x: int in range(-r, r + 1):
					if maxi(absi(x), absi(y)) == r and not (y == r and absi(x) <= 1):
						_try(sim, "wall", b + Vector2i(x, y))
			for k: int in range(4):
				for x: int in range(-1, 2):
					if sim.scrap > 60:
						_try(sim, "mine", b + Vector2i(x, r + 2 + k * 2))
			var turn := 0
			for sp: Vector2i in [Vector2i(0, 4), Vector2i(-3, 4), Vector2i(3, 4), Vector2i(-2, 7), Vector2i(2, 7), Vector2i(0, 1), Vector2i(-5, 3), Vector2i(5, 3), Vector2i(-4, 7), Vector2i(4, 7)]:
				_try(sim, "catapult" if turn % 2 == 0 else "turret", b + sp)
				turn += 1
			for _k: int in range(500):
				if sim.scrap < 40:
					break
				_try(sim, "turret", b + Vector2i(rng.randi_range(-4, 4), rng.randi_range(3, 8)))
		"gaps":
			# Like a player: guns and a catapult inside the plateau, then walls
			# in the gaps of its cliff ring with what's left.
			var spots: Array[Vector2i] = []
			for y: int in range(-9, 10):
				for x: int in range(-11, 12):
					var r := (Vector2(x, y) * Vector2(1.0, 1.35)).length()
					if r > 7.0 and r < 10.5:
						spots.append(b + Vector2i(x, y))
			var budget := sim.scrap * 0.7
			var turn := 0
			for _k: int in range(400):
				if sim.scrap < 40 or spots.is_empty() or sim.scrap < float(sim.scrap) - budget:
					break
				var before := sim.scrap
				_try(sim, ["turret", "turret", "catapult", "mg", "generator", "light"][turn % 6], spots[rng.randi() % spots.size()])
				if sim.scrap < before:
					budget -= before - sim.scrap
					turn += 1
				if budget <= 0:
					break
			for y: int in range(-16, 17):
				for x: int in range(-20, 21):
					var c := b + Vector2i(x, y)
					var r := (Vector2(x, y) * Vector2(1.0, 1.35)).length()
					if r > 12.5 and r < 17.0 and sim.grid.in_bounds(c) and sim.grid.get_terrain(c) == TileGrid.Terrain.OPEN:
						_try(sim, "wall", c)
		"mixed":
			var order := ["mg", "catapult", "light", "turret"]
			for _k: int in range(3000):
				if sim.scrap < 40:
					break
				var a := rng.randf() * TAU
				var d := rng.randf_range(3.0, 7.0)
				var what: String = order[_k % order.size()]
				if (what == "mg" or what == "light") and sim.power_use() + 2 > sim.power_supply():
					what = "generator"
				_try(sim, what, b + Vector2i((Vector2.from_angle(a) * d).round()))
		"killbox":
			build("funnel", sim, rng)
		"spread":
			build("mixed", sim, rng)
		"turtle":
			_turtle(sim)
		"maze":
			_maze(sim, rng)


## Turtle: guns, catapults and lights packed tight round the beacon, then
## two closed wall rings (no gap at all), so every way in is through a wall.
static func _turtle(sim: HordeSim) -> void:
	var b := sim.beacon
	var inner: Array[Vector2i] = [Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2),
		Vector2i(2, 2), Vector2i(-2, -2), Vector2i(2, -2), Vector2i(-2, 2), Vector2i(3, 1), Vector2i(-3, -1), Vector2i(1, -3), Vector2i(-1, 3)]
	var order := ["turret", "catapult", "turret", "generator", "mg", "light", "turret", "catapult", "mg", "light", "turret", "turret"]
	for k: int in range(inner.size()):
		var what: String = order[k]
		if (what == "mg" or what == "light") and sim.power_use() + 2 > sim.power_supply():
			what = "generator"
		_try(sim, what, b + inner[k])
	for r: int in [6, 8]:
		for y: int in range(-r, r + 1):
			for x: int in range(-r, r + 1):
				if maxi(absi(x), absi(y)) == r:
					_try(sim, "wall", b + Vector2i(x, y))


## Maze: a ring of walls with one gap, and inside it a second ring whose gap
## is on the far side, so the way in winds half round the base between them,
## past guns that line the corridor.
static func _maze(sim: HordeSim, rng: RandomNumberGenerator) -> void:
	var b := sim.beacon
	for spec: Array in [[11, Vector2i(0, 1)], [8, Vector2i(0, -1)]]:
		var r: int = spec[0]
		var gap: Vector2i = spec[1]
		for y: int in range(-r, r + 1):
			for x: int in range(-r, r + 1):
				if maxi(absi(x), absi(y)) != r:
					continue
				if gap.y > 0 and y == r and absi(x) <= 1:
					continue
				if gap.y < 0 and y == -r and absi(x) <= 1:
					continue
				_try(sim, "wall", b + Vector2i(x, y))
	var lane: Array[Vector2i] = []
	for x: int in range(-9, 10, 3):
		lane.append(b + Vector2i(x, 9))
		lane.append(b + Vector2i(x, -9))
	for y: int in range(-6, 7, 3):
		lane.append(b + Vector2i(9, y))
		lane.append(b + Vector2i(-9, y))
	var turn := 0
	for c: Vector2i in lane:
		if sim.scrap < 40:
			break
		_try(sim, "catapult" if turn % 4 == 3 else "turret", c)
		turn += 1
	for _k: int in range(200):
		if sim.scrap < 40:
			break
		_try(sim, "turret", b + Vector2i(rng.randi_range(-5, 5), rng.randi_range(-5, 5)))

