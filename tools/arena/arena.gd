extends SceneTree
## The AI arena: scripted bases (tools/arena/bots.gd) play whole campaigns
## against the swarm, headless, and the arena measures how well the swarm
## plays. It is the yardstick for the Hive overhaul: every change to the
## swarm's mind should move these numbers the right way.
##
##   godot --headless --path . -s tools/arena/arena.gd -- [bots=turtle,killbox,spread,maze]
##       [nights=8] [seeds=1] [map=plateau|city|fields|line|square] [immortal=1] [bonus=0] [debrief=0] [out=user://arena.json]
##
## immortal=1 (the default) gives the beacon its HP back each dawn, so every
## night is played and measured even when the bot would have lost.
## bonus=N gives the bot N extra scrap each day: the stock bots are weak, and
## a stronger base shows more of how the swarm plays against real defences.
##
## debrief=1 also prints the Hive's dawn debrief ("What the Hive learned")
## after each night; it is saved either way.
##
## Per night it prints and saves:
##   beacon      damage the swarm did to the beacon
##   breach      seconds until the first wall fell (-1: none fell)
##   lost        buildings destroyed / buildings standing at dusk
##   cost        aliens killed per building destroyed (lower is a smarter swarm)
##   moves       the Hive's moves (charges, regroups, flanks, shifts)
##   sides       how many different sides it attacked from
##   check       a checksum of the night's end state: the same code and seed
##               must give the same number (used to prove a refactor changed
##               nothing)

const DT := 1.0 / 60.0
const MAX_NIGHT_SECONDS := 600.0


func _initialize() -> void:
	var args := {"bots": "turtle,killbox,spread,maze", "nights": "8", "seeds": "1", "map": "plateau",
		"immortal": "1", "bonus": "0", "out": "user://arena.json", "debrief": "0"}
	for a: String in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() == 2:
			args[kv[0]] = kv[1]
	var runs: Array = []
	for bot: String in String(args["bots"]).split(","):
		for seed: int in range(int(args["seeds"])):
			runs.append(_campaign(bot, seed, int(args["nights"]), String(args["map"]), args["immortal"] == "1", float(args["bonus"]), args["debrief"] == "1"))
	_summary(runs)
	var f := FileAccess.open(String(args["out"]), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(runs, "  "))
		f.close()
		print("saved ", ProjectSettings.globalize_path(String(args["out"])))
	quit()


func _campaign(bot: String, seed: int, nights: int, map_name: String, immortal: bool, bonus: float, debrief: bool) -> Dictionary:
	var map := ColonyMap.new()
	if map_name == "city":
		map.generate_city(HordeSim.MAP_W, HordeSim.MAP_H, 23)
	elif map_name == "fields":
		map.generate_fields(HordeSim.MAP_W, HordeSim.MAP_H, 5)
	elif map_name == "line":
		map.generate_powerline(HordeSim.MAP_W, HordeSim.MAP_H, 11)
	elif map_name == "square":
		map.generate_square(HordeSim.MAP_W, HordeSim.MAP_H, 23)
	else:
		map.generate(HordeSim.MAP_W, HordeSim.MAP_H, 11)
	var sim := HordeSim.new()
	sim.setup(map.grid, map.beacon, 1000 + seed, map.water_cells, map.bridge_cells)
	if not map.ward_cells.is_empty():
		sim.set_ward(map.ward_cells)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var out := {"bot": bot, "seed": seed, "map": map_name, "bonus": bonus, "nights": []}
	var start := Time.get_ticks_msec()
	while sim.phase == "day" and sim.night <= nights:
		sim.scrap += bonus
		ArenaBots.build(bot, sim, rng)
		sim._build_flow()
		var night := sim.night
		var built := sim.structures.size()
		var walls0 := _walls(sim)
		var hp0 := sim.beacon_hp
		var k0 := sim.kills
		var r0 := sim.routs
		var wave := sim.to_spawn
		var doctrine := sim.hive.director.doctrine
		sim._start_night()
		wave = sim.to_spawn
		var t := 0.0
		var breach := -1.0
		var next_check := 1.0
		while sim.phase == "night" and t < MAX_NIGHT_SECONDS:
			sim._night_frame(DT)
			t += DT
			if breach < 0.0 and t >= next_check:
				next_check += 1.0
				if _walls(sim) < walls0:
					breach = t
			sim.messages.clear()
			sim.deaths.clear()
			sim.events.clear()
		var moves := {}
		var sides := {}
		for m: Dictionary in sim.hive.log:
			moves[m["what"]] = int(moves.get(m["what"], 0)) + 1
			if m["what"] in ["charge", "come again", "pivot", "storm", "commit"]:
				sides[m["side"]] = true
		var lost := built - sim.structures.size()
		var kills := sim.kills - k0
		var row := {
			"night": night, "doctrine": doctrine, "result": sim.phase if sim.phase != "night" else "timeout",
			"wave": wave, "kills": kills, "fled": sim.routs - r0,
			"beacon": hp0 - maxi(sim.beacon_hp, 0), "breach": snappedf(breach, 0.1),
			"lost": lost, "built": built, "cost": snappedf(float(kills) / maxf(1.0, float(lost)), 0.1),
			"moves": moves, "sides": sides.size(), "seconds": int(t), "check": _checksum(sim),
		}
		out["nights"].append(row)
		print("%-8s s%d n%d %-14s %-7s beacon %3d  breach %5.1f  lost %3d/%3d  cost %6.1f  kills %5d  sides %d  moves %s  check %d" % [
			bot, seed, night, row["doctrine"], row["result"], row["beacon"], breach, lost, built, row["cost"], kills, row["sides"], str(moves), row["check"]])
		if sim.phase == "lost" and immortal:
			# Keep playing: dawn comes as if the beacon had held.
			sim.phase = "night"
			sim.beacon_hp = HordeSim.BEACON_HP
			while sim.n > 0:
				sim._remove_raider(sim.n - 1)
			sim.to_spawn = 0
			sim._end_night()
		elif sim.phase == "night":
			break
		if sim.hive.memory.debrief_lines.size() > 0 and debrief:
			for l: String in sim.hive.memory.debrief_lines:
				print("           ", l)
		row["debrief"] = sim.hive.memory.debrief_lines.duplicate()
	out["seconds_real"] = (Time.get_ticks_msec() - start) / 1000.0
	map.free()
	return out


func _walls(sim: HordeSim) -> int:
	var c := 0
	for k: Vector2i in sim.structures:
		if sim.structures[k]["kind"] == "wall":
			c += 1
	return c


## A number that changes if anything about the night's outcome does.
func _checksum(sim: HordeSim) -> int:
	var h := sim.kills * 31 + sim.routs * 17 + sim.beacon_hp * 7 + sim.structures.size()
	for c: Vector2i in sim.structures:
		h = (h * 131 + c.x * 7 + c.y) % 1000000007
	h = (h * 131 + int(sim.scrap)) % 1000000007
	return h


func _summary(runs: Array) -> void:
	print("\n%-8s %8s %8s %8s %8s %6s" % ["bot", "beacon", "breach", "lost", "cost", "sides"])
	for r: Dictionary in runs:
		var nb := 0.0
		var br := 0.0
		var brn := 0
		var lo := 0.0
		var co := 0.0
		var si := 0.0
		var nights: Array = r["nights"]
		for row: Dictionary in nights:
			nb += float(row["beacon"])
			if float(row["breach"]) >= 0.0:
				br += float(row["breach"])
				brn += 1
			lo += float(row["lost"])
			co += float(row["cost"])
			si += float(row["sides"])
		var k := maxf(1.0, float(nights.size()))
		print("%-8s %8.1f %8.1f %8.1f %8.1f %6.1f   (means per night, breach over nights with one)" % [
			r["bot"], nb / k, br / maxf(1.0, brn), lo / k, co / k, si / k])
