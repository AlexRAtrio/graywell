class_name Profile
## What the game keeps between sessions, all under user://: the saved game
## and the dawn autosave, the record of past runs, and the settings (shared
## with the tips, in settings.cfg).

const SAVE := "save.dat"
const AUTO := "autosave.dat"
const RUNS := "runs.cfg"
const SETTINGS := "settings.cfg"
const MAX_RUNS := 30
const DEFAULTS := {"sfx": 0.8, "music": 0.7, "speed": 1, "shake": true, "solid_walls": true, "scripted_ai": false, "fps": false}

## Where the files go. Tests point this somewhere of their own.
static var dir := "user://"


static func path(file: String) -> String:
	return dir.path_join(file)


# --- Saved games ---------------------------------------------------------------

static func write_save(file: String, data: Dictionary) -> bool:
	var f := FileAccess.open(path(file), FileAccess.WRITE)
	if f == null:
		return false
	f.store_var(data)
	return true


static func read_save(file: String) -> Dictionary:
	if not FileAccess.file_exists(path(file)):
		return {}
	var f := FileAccess.open(path(file), FileAccess.READ)
	if f == null:
		return {}
	var v: Variant = f.get_var()
	if v is Dictionary and (v as Dictionary).has("sim"):
		return v
	return {}


static func has_save(file: String) -> bool:
	return not read_save(file).is_empty()


static func delete_save(file: String) -> void:
	if FileAccess.file_exists(path(file)):
		DirAccess.remove_absolute(path(file))


## The newer of the saved game and the autosave, by the time stamp inside: "" if neither.
static func latest_save() -> String:
	var best := ""
	var when := -1
	for f: String in [SAVE, AUTO]:
		var d := read_save(f)
		if not d.is_empty() and int(d.get("unix", 0)) > when:
			when = int(d.get("unix", 0))
			best = f
	return best


# --- Past runs -----------------------------------------------------------------

## Adds a finished run: {map, nights, kills, score, won, endless, date}.
static func record_run(run: Dictionary) -> void:
	var runs := list_runs()
	runs.push_front(run)
	runs.resize(mini(runs.size(), MAX_RUNS))
	var cf := ConfigFile.new()
	cf.set_value("runs", "list", runs)
	cf.save(path(RUNS))


## Newest first.
static func list_runs() -> Array:
	var cf := ConfigFile.new()
	if cf.load(path(RUNS)) != OK:
		return []
	var v: Variant = cf.get_value("runs", "list", [])
	return (v as Array).duplicate() if v is Array else []


## The best run on a map, by score, or {}.
static func best(map_name: String) -> Dictionary:
	var top := {}
	for r: Dictionary in list_runs():
		if r.get("map", "") == map_name and int(r.get("score", 0)) > int(top.get("score", -1)):
			top = r
	return top


# --- Settings ------------------------------------------------------------------

static func setting(key: String) -> Variant:
	var cf := ConfigFile.new()
	cf.load(path(SETTINGS))
	return cf.get_value("settings", key, DEFAULTS[key])


static func set_setting(key: String, value: Variant) -> void:
	var cf := ConfigFile.new()
	cf.load(path(SETTINGS))   # keep the other sections (the tips)
	cf.set_value("settings", key, value)
	cf.save(path(SETTINGS))
	if key == "sfx" or key == "music":
		apply_audio()


## Sets the two buses' volumes from the settings.
static func apply_audio() -> void:
	for pair: Array in [["Sfx", "sfx"], ["Music", "music"]]:
		var i := AudioServer.get_bus_index(ensure_bus(pair[0]))
		var v := float(setting(pair[1]))
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.0001)))
		AudioServer.set_bus_mute(i, v <= 0.001)


## Makes the named bus (sending to Master) if it isn't there yet.
static func ensure_bus(name: String) -> String:
	if AudioServer.get_bus_index(name) == -1:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, name)
		AudioServer.set_bus_send(i, "Master")
	return name
