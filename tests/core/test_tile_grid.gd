extends GdUnitTestSuite
## TileGrid: distance, neighbours, steps, line of sight and pathing.


func test_distance_is_chebyshev() -> void:
	assert_int(TileGrid.distance(Vector2i(3, 3), Vector2i(3, 3))).is_equal(0)
	assert_int(TileGrid.distance(Vector2i(0, 0), Vector2i(5, 0))).is_equal(5)
	assert_int(TileGrid.distance(Vector2i(0, 0), Vector2i(3, 3))).is_equal(3)
	assert_int(TileGrid.distance(Vector2i(2, 2), Vector2i(5, 7))).is_equal(5)


func test_neighbours() -> void:
	var grid := TileGrid.new()
	assert_int(grid.neighbours(Vector2i(6, 5)).size()).is_equal(8)
	assert_int(grid.neighbours(Vector2i(0, 0)).size()).is_equal(3)


func test_diagonal_step_cannot_cut_a_corner() -> void:
	var grid := TileGrid.new()
	grid.set_terrain(Vector2i(7, 5), TileGrid.Terrain.WALL)
	var steps := grid.steps_from(Vector2i(6, 5))
	assert_bool(steps.has(Vector2i(7, 5))).is_false()
	assert_bool(steps.has(Vector2i(7, 4))).is_false()
	assert_bool(steps.has(Vector2i(7, 6))).is_false()
	assert_bool(steps.has(Vector2i(5, 4))).is_true()


func test_los_clear_on_open_ground() -> void:
	var grid := TileGrid.new()
	assert_bool(grid.line_of_sight(Vector2i(1, 5), Vector2i(11, 5))).is_true()
	assert_bool(grid.line_of_sight(Vector2i(2, 1), Vector2i(9, 9))).is_true()


func test_los_blocked_by_rock_and_wall_between() -> void:
	var grid := TileGrid.new()
	grid.set_terrain(Vector2i(6, 5), TileGrid.Terrain.ROCK)
	assert_bool(grid.line_of_sight(Vector2i(3, 5), Vector2i(9, 5))).is_false()
	grid.set_terrain(Vector2i(6, 5), TileGrid.Terrain.WALL)
	assert_bool(grid.line_of_sight(Vector2i(3, 5), Vector2i(9, 5))).is_false()


func test_los_is_symmetric() -> void:
	var grid := TileGrid.new()
	for cell: Vector2i in [Vector2i(5, 4), Vector2i(7, 7), Vector2i(3, 8), Vector2i(9, 2)]:
		grid.set_terrain(cell, TileGrid.Terrain.ROCK)
	for a: Vector2i in [Vector2i(1, 1), Vector2i(2, 9), Vector2i(11, 3), Vector2i(6, 5)]:
		for b: Vector2i in [Vector2i(12, 10), Vector2i(0, 5), Vector2i(8, 8), Vector2i(4, 0)]:
			assert_bool(grid.line_of_sight(a, b)).is_equal(grid.line_of_sight(b, a))


func test_los_not_blocked_by_rock_at_the_ends() -> void:
	var grid := TileGrid.new()
	grid.set_terrain(Vector2i(9, 5), TileGrid.Terrain.ROCK)
	assert_bool(grid.line_of_sight(Vector2i(3, 5), Vector2i(9, 5))).is_true()


func test_los_adjacent_and_self_always_visible() -> void:
	var grid := TileGrid.new()
	for n: Vector2i in grid.neighbours(Vector2i(6, 5)):
		grid.set_terrain(n, TileGrid.Terrain.ROCK)
	for n: Vector2i in grid.neighbours(Vector2i(6, 5)):
		assert_bool(grid.line_of_sight(Vector2i(6, 5), n)).is_true()
	assert_bool(grid.line_of_sight(Vector2i(6, 5), Vector2i(6, 5))).is_true()


func test_los_not_blocked_by_cover() -> void:
	var grid := TileGrid.new()
	grid.set_terrain(Vector2i(5, 5), TileGrid.Terrain.RUINS)
	grid.set_terrain(Vector2i(6, 5), TileGrid.Terrain.SANDBAGS)
	assert_bool(grid.line_of_sight(Vector2i(3, 5), Vector2i(9, 5))).is_true()


func test_los_through_a_corner_needs_one_open_side() -> void:
	var grid := TileGrid.new()
	grid.set_terrain(Vector2i(5, 4), TileGrid.Terrain.ROCK)
	assert_bool(grid.line_of_sight(Vector2i(4, 4), Vector2i(6, 6))).is_true()
	grid.set_terrain(Vector2i(4, 5), TileGrid.Terrain.ROCK)
	grid.set_terrain(Vector2i(5, 5), TileGrid.Terrain.ROCK)
	assert_bool(grid.line_of_sight(Vector2i(4, 4), Vector2i(6, 6))).is_false()


func test_can_see_respects_range() -> void:
	var grid := TileGrid.new()
	assert_bool(grid.can_see(Vector2i(0, 5), Vector2i(9, 5), 9)).is_true()
	assert_bool(grid.can_see(Vector2i(0, 5), Vector2i(10, 5), 9)).is_false()


func test_reachable_respects_range_walls_and_occupants() -> void:
	var grid := TileGrid.new()
	var from := Vector2i(6, 5)
	assert_int(grid.reachable(from, 1).size()).is_equal(9)
	assert_int(grid.reachable(from, 2).size()).is_equal(25)
	for row: int in range(3, 8):
		grid.set_terrain(Vector2i(7, row), TileGrid.Terrain.WALL)
	var reach := grid.reachable(from, 2, {Vector2i(5, 5): true})
	assert_bool(reach.has(Vector2i(8, 5))).is_false()
	assert_bool(reach.has(Vector2i(5, 5))).is_false()
	assert_bool(reach.has(Vector2i(4, 5))).is_true()


func test_find_path_goes_around_a_wall() -> void:
	var grid := TileGrid.new()
	for row: int in range(2, 9):
		grid.set_terrain(Vector2i(6, row), TileGrid.Terrain.WALL)
	var path := grid.find_path(Vector2i(4, 5), Vector2i(8, 5))
	assert_bool(path.is_empty()).is_false()
	assert_vector(path.back()).is_equal(Vector2i(8, 5))
	for cell: Vector2i in path:
		assert_bool(grid.is_passable(cell)).is_true()
	assert_int(path.size()).is_greater(4)


func test_find_path_unreachable_is_empty() -> void:
	var grid := TileGrid.new()
	for n: Vector2i in grid.neighbours(Vector2i(6, 5)):
		grid.set_terrain(n, TileGrid.Terrain.ROCK)
	assert_array(grid.find_path(Vector2i(0, 0), Vector2i(6, 5))).is_empty()


func test_shipped_level_loads_and_is_connected() -> void:
	var level := Level.load_file()
	assert_array(Array(level.errors)).is_empty()
	var grid := level.build_grid()
	assert_int(grid.get_terrain(level.beacon)).is_equal(TileGrid.Terrain.BEACON)
	var reach := grid.reachable(level.beacon, 999)
	for i: int in range(grid.cell_count()):
		var cell := grid.cell_at_index(i)
		if grid.is_passable(cell):
			assert_bool(reach.has(cell)).is_true()


func test_level_parse_reports_problems() -> void:
	var level := Level.parse("; comment\n..B\n.K\n..X")
	assert_bool(level.is_valid()).is_false()
	assert_str(" ".join(level.errors)).contains("row 1")
	assert_str(" ".join(level.errors)).contains("unknown tile 'X'")
