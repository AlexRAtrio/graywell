class_name GameConfig
extends RefCounted
## Every balance number in the game, loaded from config/*.json.
##
## Part of core/: no Node, no scene tree, no Input, no global RNG.
## Values are read with dotted paths, e.g. `config.num("keeper.hp")`.

const DEFAULT_BALANCE_PATH := "res://config/balance.json"
const DEFAULT_RAIDERS_PATH := "res://config/raiders.json"

const REQUIRED_RAIDER_FIELDS: Array[String] = [
	"hp", "target", "epsilon", "sensitivity", "move", "range", "goes_for",
	"accuracy", "ammo", "kill_scrap", "rout_scrap",
]

var balance: Dictionary = {}
var raiders: Dictionary = {}
## Problems found while parsing or validating. Empty means the config is usable.
var errors: PackedStringArray = PackedStringArray()


func is_valid() -> bool:
	return errors.is_empty()


## Builds a config from raw JSON text. Never returns null; check `is_valid()`.
static func from_json_texts(balance_text: String, raiders_text: String) -> GameConfig:
	var config := GameConfig.new()
	var balance_data: Variant = _parse_object(balance_text, "balance.json", config.errors)
	var raider_data: Variant = _parse_object(raiders_text, "raiders.json", config.errors)
	if balance_data is Dictionary:
		config.balance = balance_data
	if raider_data is Dictionary:
		config.raiders = raider_data
	config._validate_raiders()
	return config


## Reads both files from disk. Missing files are reported in `errors`.
static func load_files(
		balance_path: String = DEFAULT_BALANCE_PATH,
		raiders_path: String = DEFAULT_RAIDERS_PATH) -> GameConfig:
	var read_errors := PackedStringArray()
	var balance_text := _read_text(balance_path, read_errors)
	var raiders_text := _read_text(raiders_path, read_errors)
	var config := from_json_texts(balance_text, raiders_text)
	read_errors.append_array(config.errors)
	config.errors = read_errors
	return config


## True if a dotted path exists in balance.json.
func has(path: String) -> bool:
	return _lookup(balance, path) != null


## A number from balance.json. Missing or non-numeric paths return `fallback`.
func num(path: String, fallback: float = 0.0) -> float:
	var value: Variant = _lookup(balance, path)
	if value is float or value is int:
		return float(value)
	return fallback


## Like num(), rounded to the nearest int.
func integer(path: String, fallback: int = 0) -> int:
	var value: Variant = _lookup(balance, path)
	if value is float or value is int:
		return roundi(float(value))
	return fallback


func raider_types() -> PackedStringArray:
	var types := PackedStringArray()
	for key: Variant in raiders.keys():
		types.append(str(key))
	types.sort()
	return types


func has_raider(type: String) -> bool:
	return raiders.has(type)


## The personality row for a raider type, or an empty dictionary.
func raider(type: String) -> Dictionary:
	var row: Variant = raiders.get(type, {})
	return row if row is Dictionary else {}


func raider_num(type: String, field: String, fallback: float = 0.0) -> float:
	var value: Variant = raider(type).get(field)
	if value is float or value is int:
		return float(value)
	return fallback


func _validate_raiders() -> void:
	for type: String in raider_types():
		var row := raider(type)
		if row.is_empty():
			errors.append("raiders.json: '%s' is not an object" % type)
			continue
		for field: String in REQUIRED_RAIDER_FIELDS:
			if not row.has(field):
				errors.append("raiders.json: '%s' is missing '%s'" % [type, field])


static func _lookup(root: Dictionary, path: String) -> Variant:
	var node: Variant = root
	for part: String in path.split("."):
		if not node is Dictionary:
			return null
		var dict: Dictionary = node
		if not dict.has(part):
			return null
		node = dict[part]
	return node


static func _parse_object(text: String, label: String, out_errors: PackedStringArray) -> Variant:
	if text.is_empty():
		out_errors.append("%s: empty" % label)
		return null
	var json := JSON.new()
	if json.parse(text) != OK:
		out_errors.append("%s: line %d: %s" % [label, json.get_error_line(), json.get_error_message()])
		return null
	if not json.data is Dictionary:
		out_errors.append("%s: top level must be an object" % label)
		return null
	return json.data


static func _read_text(path: String, out_errors: PackedStringArray) -> String:
	if not FileAccess.file_exists(path):
		out_errors.append("%s: file not found" % path)
		return ""
	return FileAccess.get_file_as_string(path)
