extends SceneTree

var _map := "plateau"
## Headless balance runs: plays whole campaigns of HordeSim with simple
## build strategies and prints a line per night. No window, no scene.
##
##   godot --headless --path . -s tools/balance/balance.gd -- [bots=naive,funnel,mixed] [nights=8] [seeds=2]
##
## Bots, each building by day with what scrap it has:
##   none    builds nothing (the floor)
##   naive   turrets scattered round the beacon
##   funnel  a wall ring with one gap, mines in the gap, catapults and turrets behind it
##   mixed   a looser ring of MG nests, catapults, floodlights and turrets, with generators
##           to power them, repaired each day

const DT := 1.0 / 60.0
const MAX_NIGHT_SECONDS := 600.0

var _trace := false
var _force_wx := ""
var _solid := false
var _wx_was := ""
var _last_d := PackedInt32Array()
var _why := {}


func _initialize() -> void:
	var args := {"bots": "none,naive,funnel,mixed", "nights": "8", "seeds": "2"}
	for a: String in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() == 2:
			args[kv[0]] = kv[1]
	var nights := int(args["nights"])
	_trace = args.get("trace", "0") == "1"
	_force_wx = args.get("weather", "")
	_solid = args.get("solid", "0") == "1"
	_map = args.get("map", "plateau")
	for bot: String in String(args["bots"]).split(","):
		for seed: int in range(int(args["seeds"])):
			_campaign(bot, seed, nights)
	quit()


func _campaign(bot: String, seed: int, nights: int) -> void:
	var map := ColonyMap.new()
	if _map == "city":
		map.generate_city(HordeSim.MAP_W, HordeSim.MAP_H, 23)
	else:
		map.generate(HordeSim.MAP_W, HordeSim.MAP_H, 11)
	var sim := HordeSim.new()
	sim.solid_walls = _solid
	sim.setup(map.grid, map.beacon, 1000 + seed, map.water_cells, map.bridge_cells)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var start := Time.get_ticks_msec()
	while sim.phase == "day" and sim.night <= nights:
		_build(bot, sim, rng)
		sim._build_flow()
		var night := sim.night
		var built := sim.structures.size()
		var k0 := sim.kills
		var r0 := sim.routs
		if _force_wx != "":
			sim.weather = _force_wx
		sim._start_night()
		var t := 0.0
		_wx_was = sim.weather
		var frame := 0
		while sim.phase == "night" and t < MAX_NIGHT_SECONDS:
			sim._night_frame(DT)
			t += DT
			frame += 1
			if _trace and frame % 600 == 0:
				var ring := 0
				var hold := 0
				var md := 0.0
				var cau := 0.0
				for i: int in range(sim.n):
					var d: int = sim.dist[sim.grid.index_of(Vector2i(sim.pos[i].round()))]
					md += d
					cau += sim.caution[i]
					if d >= 6 and d <= 22:
						ring += 1
					if sim.holding[i] == 1:
						hold += 1
				var backing := 0
				for i: int in range(mini(sim.n, _last_d.size())):
					var dn: int = sim.dist[sim.grid.index_of(Vector2i(sim.pos[i].round()))]
					if sim.fleeing[i] == 0 and dn > _last_d[i] + 2 and dn < 40:
						backing += 1
						var c := Vector2i(sim.pos[i].round())
						var f: int = sim._field_of(sim.kind[i], sim.caution[i])
						var nx := c + Vector2i(sim.flows[f][sim.grid.index_of(c)].round())
						var key := "f%d cau%d flowUp%s scout%d fury%d hold%d kind%d" % [f, sim.caution[i], str(sim.dist[sim.grid.index_of(nx)] > dn), sim.scout[i], int(sim.fury[i] > 0), sim.holding[i], sim.kind[i]]
						_why[key] = int(_why.get(key, 0)) + 1
				_last_d.resize(sim.n)
				for i: int in range(sim.n):
					_last_d[i] = sim.dist[sim.grid.index_of(Vector2i(sim.pos[i].round()))]
				var fl := 0
				var hitting := 0
				var furious := 0
				for i: int in range(sim.n):
					fl += sim.fleeing[i]
					if sim.pos[i].distance_squared_to(sim.prev[i]) < 0.0004 and sim.holding[i] != 1:
						hitting += 1
					if sim.fury[i] > 0.0:
						furious += 1
				var acts := [0, 0, 0, 0]
				var cs := 0.0
				for i: int in range(sim.n):
					acts[sim.act[i]] += 1
					cs += sim.courage[i]
				print("     backing off %4d  acts push/careful/hold/charge %s  mean stance %.2f" % [backing, str(acts), cs / maxf(1, sim.n)])
				var ks := _why.keys()
				ks.sort_custom(func(a, b2): return _why[a] > _why[b2])
				for kk in ks.slice(0, 5):
					print("        ", kk, " ", _why[kk])
				_why.clear()
				print("     t %3d  on map %4d  spawn %4d  near %4d  holding %3d  fleeing %3d  stopped %3d  furious %3d  dist %.1f  caution %.1f  beacon %d  walls %d" % [int(t), sim.n, sim.to_spawn, ring, hold, fl, hitting, furious, md / maxf(1, sim.n), cau / maxf(1, sim.n), sim.beacon_hp, sim.structures.size()])
		if sim.phase == "night":
			var fl := 0
			var sc := 0
			var stuck := 0
			for i: int in range(sim.n):
				fl += sim.fleeing[i]
				sc += 1 if sim.scout[i] != 0 else 0
				if sim.pos[i].distance_to(sim.prev[i]) < 0.01:
					stuck += 1
			var hold := [0, 0, 0]
			for i: int in range(sim.n):
				hold[sim.holding[i]] += 1
			var gs := []
			for bd: Dictionary in sim.bands:
				gs.append([bd["stage"], bd["gathered"], snappedf(float(bd["wait"]), 0.1)])
			print("   holding ", hold, " bands ", gs)
			for i: int in range(mini(sim.n, 6)):
				var c := Vector2i(sim.pos[i].round())
				print("     ", sim.pos[i], " kind ", sim.kind[i], " caution ", sim.caution[i], " dist ", sim.dist[sim.grid.index_of(c)], " dir ", sim.flows[sim._field_of(sim.kind[i], sim.caution[i])][sim.grid.index_of(c)], " lure ", sim._lure[sim.grid.index_of(c)], " act ", sim.act[i], " S ", snappedf(sim.courage[i], 0.01), " T ", snappedf(sim.comfort_target(i), 0.01), " pv ", snappedf(sim.position_value(sim.pos[i]), 0.001), " opts ", sim.evaluate(i).map(func(o): return [o["act"], snappedf(o["stance"], 0.01), snappedf(o["utility"], 0.1)]), " prev ", sim.prev[i])
			print("   still on the map: %d (fleeing %d, scouts %d, not moving %d), to spawn %d" % [sim.n, fl, sc, stuck, sim.to_spawn])
		sim.messages.clear()
		sim.deaths.clear()
		print("   weather was %s" % _wx_was)
		print("%-6s seed %d  night %d  %-5s beacon %3d  kills %5d  fled %4d  lost %3d/%3d  scrap %5d  %3ds" % [
			bot, seed, night, sim.phase if sim.phase != "night" else "TIME", sim.beacon_hp, sim.kills - k0,
			sim.routs - r0, built - sim.structures.size(), built, int(sim.scrap), int(t)])
	print("%-6s seed %d  => %s after night %d  (%.1f s real)" % [bot, seed, sim.phase.to_upper(), mini(sim.night, nights), (Time.get_ticks_msec() - start) / 1000.0])
	map.free()


func _try(sim: HordeSim, what: String, c: Vector2i) -> void:
	if sim.can_place(what, c):
		sim._place(what, c)


func _build(bot: String, sim: HordeSim, rng: RandomNumberGenerator) -> void:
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
