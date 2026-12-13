extends GdUnitTestSuite
## GameConfig: loading, lookups and validation of config/*.json.


func test_shipped_config_loads_without_errors() -> void:
	var config := GameConfig.load_files()
	assert_array(Array(config.errors)).is_empty()
	assert_bool(config.is_valid()).is_true()


func test_shipped_config_matches_design_values() -> void:
	var config := GameConfig.load_files()
	assert_int(config.integer("keeper.hp")).is_equal(10)
	assert_int(config.integer("keeper.rounds")).is_equal(6)
	assert_int(config.integer("time.ticks_per_turn")).is_equal(10)
	assert_int(config.integer("stance.panic_threshold")).is_equal(-60)
	assert_float(config.num("combat.base_hit")).is_equal_approx(0.92, 0.0001)
	assert_int(config.integer("structures.mg_nest.cost")).is_equal(30)


func test_shipped_raiders_cover_every_type() -> void:
	var config := GameConfig.load_files()
	assert_array(Array(config.raider_types())).contains_exactly_in_any_order([
		"berserker", "engineer", "grenadier", "grunt", "officer", "scout", "sniper",
	])
	assert_float(config.raider_num("sniper", "target")).is_equal(20.0)
	assert_float(config.raider_num("sniper", "sensitivity")).is_equal_approx(1.3, 0.0001)
	assert_str(str(config.raider("berserker").get("goes_for"))).is_equal("keeper")


func test_missing_paths_return_fallback() -> void:
	var config := GameConfig.from_json_texts('{"a": {"b": 3}}', "{}")
	assert_bool(config.has("a.b")).is_true()
	assert_bool(config.has("a.c")).is_false()
	assert_bool(config.has("a.b.c")).is_false()
	assert_float(config.num("a.missing", 7.5)).is_equal(7.5)
	assert_int(config.integer("nope", -1)).is_equal(-1)
	assert_dict(config.raider("ghost")).is_empty()


func test_integer_rounds_floats() -> void:
	var config := GameConfig.from_json_texts('{"x": 2.6, "y": -2.6}', "{}")
	assert_int(config.integer("x")).is_equal(3)
	assert_int(config.integer("y")).is_equal(-3)


func test_bad_json_is_reported() -> void:
	var config := GameConfig.from_json_texts("{ not json", "{}")
	assert_bool(config.is_valid()).is_false()
	assert_str(config.errors[0]).contains("balance.json")


func test_non_object_top_level_is_reported() -> void:
	var config := GameConfig.from_json_texts("[1, 2]", "{}")
	assert_bool(config.is_valid()).is_false()
	assert_str(config.errors[0]).contains("top level")


func test_raider_missing_field_is_reported() -> void:
	var config := GameConfig.from_json_texts("{}", '{"grunt": {"hp": 2}}')
	assert_bool(config.is_valid()).is_false()
	assert_str(" ".join(config.errors)).contains("'grunt' is missing 'target'")


func test_missing_file_is_reported() -> void:
	var config := GameConfig.load_files("res://config/does_not_exist.json")
	assert_bool(config.is_valid()).is_false()
	assert_str(config.errors[0]).contains("file not found")
