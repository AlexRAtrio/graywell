extends SceneTree

var _map := "plateau"
## Headless balance runs: plays whole campaigns of HordeSim with simple
## build strategies and prints a line per night. No window, no scene.
##
##   godot --headless --path . -s tools/balance/balance.gd -- [bots=naive,funnel,mixed] [nights=8] [seeds=2]
##
## Bots (tools/arena/bots.gd): none, naive, funnel, gaps, mixed, turtle, maze.
## For measuring the swarm's play, use tools/arena/arena.gd.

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
		ArenaBots.build(bot, sim, rng)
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
