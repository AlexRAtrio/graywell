extends GdUnitTestSuite
## HexGrid: coordinates, distance, neighbours, line of sight and pathing.


func test_axial_round_trip() -> void:
	for row: int in range(11):
		for col: int in range(13):
			var cell := Vector2i(col, row)
			assert_vector(HexGrid.from_axial(HexGrid.to_axial(cell))).is_equal(cell)


func test_distance() -> void:
	assert_int(HexGrid.distance(Vector2i(3, 3), Vector2i(3, 3))).is_equal(0)
	assert_int(HexGrid.distance(Vector2i(0, 0), Vector2i(5, 0))).is_equal(5)
	# Odd-r: (0,0) -> (0,1) and (1,1)... (0,1) is adjacent on even rows' south-east side.
	assert_int(HexGrid.distance(Vector2i(0, 0), Vector2i(0, 1))).is_equal(1)
	assert_int(HexGrid.distance(Vector2i(0, 0), Vector2i(0, 2))).is_equal(2)
	assert_int(HexGrid.distance(Vector2i(2, 2), Vector2i(5, 7))).is_equal(HexGrid.distance(Vector2i(5, 7), Vector2i(2, 2)))


func test_neighbours_are_at_distance_one() -> void:
	var grid := HexGrid.new()
	var middle := grid.neighbours(Vector2i(6, 5))
	assert_int(middle.size()).is_equal(6)
	for n: Vector2i in middle:
		assert_int(HexGrid.distance(n, Vector2i(6, 5))).is_equal(1)
	assert_int(grid.neighbours(Vector2i(0, 0)).size()).is_less(6)


func test_los_clear_on_open_ground() -> void:
	var grid := HexGrid.new()
	assert_bool(grid.line_of_sight(Vector2i(1, 5), Vector2i(11, 5))).is_true()
	assert_bool(grid.line_of_sight(Vector2i(2, 1), Vector2i(9, 9))).is_true()


func test_los_blocked_by_rock_between() -> void:
	var grid := HexGrid.new()
	grid.set_terrain(Vector2i(6, 5), HexGrid.Terrain.ROCK)
	assert_bool(grid.line_of_sight(Vector2i(3, 5), Vector2i(9, 5))).is_false()
	assert_bool(grid.line_of_sight(Vector2i(9, 5), Vector2i(3, 5))).is_false()


func test_los_not_blocked_by_rock_at_the_ends() -> void:
	var grid := HexGrid.new()
	grid.set_terrain(Vector2i(9, 5), HexGrid.Terrain.ROCK)
	assert_bool(grid.line_of_sight(Vector2i(3, 5), Vector2i(9, 5))).is_true()


func test_los_adjacent_and_self_always_visible() -> void:
	var grid := HexGrid.new()
	for n: Vector2i in grid.neighbours(Vector2i(6, 5)):
		grid.set_terrain(n, HexGrid.Terrain.ROCK)
	for n: Vector2i in grid.neighbours(Vector2i(6, 5)):
		assert_bool(grid.line_of_sight(Vector2i(6, 5), n)).is_true()
	assert_bool(grid.line_of_sight(Vector2i(6, 5), Vector2i(6, 5))).is_true()


func test_los_not_blocked_by_cover() -> void:
	var grid := HexGrid.new()
	grid.set_terrain(Vector2i(5, 5), HexGrid.Terrain.RUINS)
	grid.set_terrain(Vector2i(6, 5), HexGrid.Terrain.SANDBAGS)
	assert_bool(grid.line_of_sight(Vector2i(3, 5), Vector2i(9, 5))).is_true()


func test_los_passes_beside_a_rock() -> void:
	var grid := HexGrid.new()
	grid.set_terrain(Vector2i(6, 3), HexGrid.Terrain.ROCK)
	assert_bool(grid.line_of_sight(Vector2i(3, 5), Vector2i(9, 5))).is_true()


func test_can_see_respects_range() -> void:
	var grid := HexGrid.new()
	assert_bool(grid.can_see(Vector2i(0, 5), Vector2i(9, 5), 9)).is_true()
	assert_bool(grid.can_see(Vector2i(0, 5), Vector2i(10, 5), 9)).is_false()


func test_reachable_respects_range_rock_and_occupants() -> void:
	var grid := HexGrid.new()
	var from := Vector2i(6, 5)
	assert_int(grid.reachable(from, 1).size()).is_equal(7)
	assert_int(grid.reachable(from, 2).size()).is_equal(19)
	var east := Vector2i(7, 5)
	grid.set_terrain(east, HexGrid.Terrain.ROCK)
	var reach := grid.reachable(from, 2, {Vector2i(5, 5): true})
	assert_bool(reach.has(east)).is_false()
	assert_bool(reach.has(Vector2i(5, 5))).is_false()
	assert_bool(reach.has(Vector2i(8, 5))).is_false() # straight through the rock only
	assert_bool(grid.reachable(from, 3).has(Vector2i(8, 5))).is_true() # around it in 3


func test_find_path_goes_around_rock() -> void:
	var grid := HexGrid.new()
	for row: int in range(2, 9):
		grid.set_terrain(Vector2i(6, row), HexGrid.Terrain.ROCK)
	var path := grid.find_path(Vector2i(4, 5), Vector2i(8, 5))
	assert_bool(path.is_empty()).is_false()
	assert_vector(path.back()).is_equal(Vector2i(8, 5))
	for cell: Vector2i in path:
		assert_bool(grid.is_passable(cell)).is_true()
	assert_int(path.size()).is_greater(4)


func test_find_path_unreachable_is_empty() -> void:
	var grid := HexGrid.new()
	for n: Vector2i in grid.neighbours(Vector2i(6, 5)):
		grid.set_terrain(n, HexGrid.Terrain.ROCK)
	assert_array(grid.find_path(Vector2i(0, 0), Vector2i(6, 5))).is_empty()
