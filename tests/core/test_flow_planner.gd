extends GdUnitTestSuite
## FlowPlanner: routes to the beacon, break-or-bypass, danger avoidance.


## A 21 x 11 open grid with the goal on the right middle.
func _planner(structures: Dictionary = {}) -> FlowPlanner:
	var grid := TileGrid.new(21, 11)
	for c: Vector2i in structures:
		grid.set_terrain(c, TileGrid.Terrain.WALL)
	return FlowPlanner.new(grid, Vector2i(18, 5), structures)


func test_open_ground_goes_straight_to_the_goal() -> void:
	var p := _planner()
	var route := p.trace(p.plan(1.0, 0.0), Vector2i(2, 5))
	assert_that(route[-1]).is_equal(Vector2i(18, 5))
	assert_int(route.size()).is_equal(17)
	assert_int(p.dist[p.grid.index_of(Vector2i(2, 5))]).is_equal(16)


func test_a_strong_wall_with_a_short_detour_gets_walked_round() -> void:
	# A wall across x = 10, rows 3..7, of 40 HP each.
	var walls := {}
	for y: int in range(3, 8):
		walls[Vector2i(10, y)] = 40.0
	var p := _planner(walls)
	var route := p.trace(p.plan(0.4, 0.0), Vector2i(2, 5))
	assert_that(route[-1]).is_equal(Vector2i(18, 5))
	for c: Vector2i in route:
		assert_bool(walls.has(c)).is_false()


func test_a_full_seal_gets_broken_at_its_weakest_point() -> void:
	var walls := {}
	for y: int in range(11):
		walls[Vector2i(10, y)] = 40.0
	walls[Vector2i(10, 8)] = 5.0
	var p := _planner(walls)
	var route := p.trace(p.plan(0.4, 0.0), Vector2i(2, 5))
	assert_that(route[-1]).is_equal(Vector2i(18, 5))
	assert_array(route).contains([Vector2i(10, 8)])


func test_wall_breakers_go_through_where_others_go_round() -> void:
	# A tall map: a long wall with gaps only at the very top and bottom, so
	# going round costs about 4 extra steps.
	var grid := TileGrid.new(21, 21)
	var walls := {}
	for y: int in range(1, 20):
		walls[Vector2i(10, y)] = 10.0
		grid.set_terrain(Vector2i(10, y), TileGrid.Terrain.WALL)
	var p := FlowPlanner.new(grid, Vector2i(18, 10), walls)
	var careful := p.trace(p.plan(1.0, 0.0), Vector2i(2, 10))
	var brute := p.trace(p.plan(0.05, 0.0), Vector2i(2, 10))
	assert_that(careful[-1]).is_equal(Vector2i(18, 10))
	assert_bool(careful.any(func(c: Vector2i) -> bool: return walls.has(c))).is_false()
	assert_bool(brute.any(func(c: Vector2i) -> bool: return walls.has(c))).is_true()


func test_careful_raiders_detour_round_danger_and_reckless_ones_dont() -> void:
	var p := _planner()
	# Many deaths on the straight line halfway.
	for k: int in range(6):
		p.add_danger(Vector2(10, 5), 2.5, 2)
	var reckless := p.trace(p.plan(1.0, 0.0), Vector2i(2, 5))
	var careful := p.trace(p.plan(1.0, 12.0), Vector2i(2, 5))
	assert_array(reckless).contains([Vector2i(10, 5)])
	assert_array(careful).not_contains([Vector2i(10, 5)])
	assert_that(careful[-1]).is_equal(Vector2i(18, 5))


func test_danger_decays() -> void:
	var p := _planner()
	p.add_danger(Vector2(10, 5), 2.0, 0)
	p.decay_danger(0.5)
	assert_float(p.danger[p.grid.index_of(Vector2i(10, 5))]).is_equal_approx(1.0, 0.0001)


func test_flee_field_leads_to_the_nearest_edge() -> void:
	var p := _planner()
	var route := p.trace(p.flee, Vector2i(10, 2))
	assert_bool(p.grid.is_edge(route[-1])).is_true()
	assert_int(route.size()).is_less_equal(4)


func test_a_guessed_threat_area_makes_careful_raiders_go_round_it() -> void:
	var grid := TileGrid.new(31, 21)
	var p := FlowPlanner.new(grid, Vector2i(28, 10))
	# The horde suspects a gun covering the middle of the straight line.
	p.add_threat_area(Vector2(15, 10), 4.0, 1.5)
	assert_float(p.danger[grid.index_of(Vector2i(15, 10))]).is_equal_approx(1.5, 0.001)
	assert_float(p.danger[grid.index_of(Vector2i(15, 15))]).is_equal(0.0)
	var careful := p.trace(p.plan(1.0, 12.0), Vector2i(2, 10))
	assert_array(careful).not_contains([Vector2i(15, 10)])
	assert_that(careful[-1]).is_equal(Vector2i(28, 10))


func test_survivors_pass_on_what_they_saw_to_the_next_night() -> void:
	var grid := TileGrid.new(31, 21)
	var p := FlowPlanner.new(grid, Vector2i(28, 10))
	var c := grid.index_of(Vector2i(15, 10))
	p.add_threat_area(Vector2(15, 10), 4.0, 2.0)
	p.decay_danger(0.0)   # tonight's fear is gone by dawn...
	assert_float(p.danger[c]).is_equal(0.0)
	p.remember(0.5)       # ...but the survivors talk
	assert_float(p.known[c]).is_equal_approx(1.0, 0.001)
	p.clear_danger()
	var route := p.trace(p.plan(1.0, 12.0), Vector2i(2, 10))
	assert_array(route).not_contains([Vector2i(15, 10)])
	# No survivors next night: old knowledge halves.
	p.remember(0.0)
	assert_float(p.known[c]).is_equal_approx(0.5, 0.001)
