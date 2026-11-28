class_name BattlefieldGenerator
extends RefCounted

## Plans and validates placements without touching the live battlefield.
## Keep the existing three-obstacle budget and existing combat rules.
const MAX_ATTEMPTS: int = 32
const OBSTACLE_COUNT: int = 3
const MIN_TEAM_SPACING: int = 2
const MIN_ENEMY_SPACING: int = 3
const MAX_UNITS_PER_TEAM: int = 8


func generate(
	player_count: int,
	enemy_count: int,
	needs_generator: bool,
	random_seed: int,
	requested_pattern: int = -1,
	attempt_limit: int = MAX_ATTEMPTS
) -> BattlefieldLayout:
	if not _supported_counts(player_count, enemy_count):
		return null
	if requested_pattern < -1 or requested_pattern >= BattlefieldLayout.Pattern.size():
		return null

	var rng := RandomNumberGenerator.new()
	rng.seed = random_seed
	# Always consume the selection draw, so seed + logged pattern reproduces
	# the same map whether the original pattern was random or explicitly forced.
	var selected_pattern: int = rng.randi_range(0, BattlefieldLayout.Pattern.size() - 1)
	var pattern: int = requested_pattern
	if pattern == -1:
		pattern = selected_pattern

	for attempt: int in range(clampi(attempt_limit, 0, MAX_ATTEMPTS)):
		var layout := _new_layout(random_seed, pattern)
		layout.attempts = attempt + 1
		layout.player_spawns = _choose_spawns(player_count, 0, 2, rng)
		layout.enemy_spawns = _choose_spawns(enemy_count, 5, 7, rng)
		if needs_generator:
			layout.generator_cell = Vector2i(rng.randi_range(2, 3), rng.randi_range(1, 6))
		_place_pattern(layout, rng)
		if is_valid(layout, player_count, enemy_count, needs_generator):
			return layout

	# Deterministic, pattern-specific fallback. Still validate it before returning.
	var fallback := _fallback(random_seed, pattern, player_count, enemy_count, needs_generator)
	fallback.attempts = clampi(attempt_limit, 0, MAX_ATTEMPTS)
	if is_valid(fallback, player_count, enemy_count, needs_generator):
		return fallback
	return null


func is_valid(
	layout: BattlefieldLayout,
	player_count: int,
	enemy_count: int,
	needs_generator: bool
) -> bool:
	if layout == null or not _supported_counts(player_count, enemy_count):
		return false
	if layout.pattern < 0 or layout.pattern >= BattlefieldLayout.Pattern.size():
		return false
	if layout.player_spawns.size() != player_count or layout.enemy_spawns.size() != enemy_count:
		return false
	if layout.obstacles.size() != OBSTACLE_COUNT:
		return false
	if needs_generator == (layout.generator_cell == BattlefieldLayout.NO_GENERATOR):
		return false

	# A scratch GridController reuses the game's bounds, occupancy and BFS rules.
	# Nodes never enter the scene tree; freeing the grid also frees the test occupants.
	var grid := GridController.new()
	var valid := _validate_on_grid(layout, grid, needs_generator)
	grid.free()
	return valid


func _validate_on_grid(layout: BattlefieldLayout, grid: GridController, needs_generator: bool) -> bool:
	var blocker := Node2D.new()
	grid.add_child(blocker)
	for cell: Vector2i in layout.obstacles:
		if layout.obstacles[cell] not in BattlefieldObstacle.ObstacleType.values():
			return false
		if not grid.register_static_blocker(blocker, cell):
			return false
	if needs_generator:
		if layout.generator_cell.x < 2 or layout.generator_cell.x > 3:
			return false
		if layout.generator_cell.y < 1 or layout.generator_cell.y > 6:
			return false
		if not grid.register_static_blocker(blocker, layout.generator_cell):
			return false

	var spawns: Array[Vector2i] = []
	spawns.append_array(layout.player_spawns)
	spawns.append_array(layout.enemy_spawns)
	for cell: Vector2i in spawns:
		if not grid.is_inside_grid(cell) or grid.is_occupied(cell):
			return false
	for cell: Vector2i in layout.player_spawns:
		if cell.x > 2:
			return false
	for cell: Vector2i in layout.enemy_spawns:
		if cell.x < 5:
			return false
	if not _spaced(layout.player_spawns, layout.player_spawns, MIN_TEAM_SPACING):
		return false
	if not _spaced(layout.enemy_spawns, layout.enemy_spawns, MIN_TEAM_SPACING):
		return false
	if not _spaced(layout.player_spawns, layout.enemy_spawns, MIN_ENEMY_SPACING):
		return false
	if needs_generator:
		for cell: Vector2i in layout.enemy_spawns:
			if _distance(cell, layout.generator_cell) < MIN_ENEMY_SPACING:
				return false

	# Units are temporary blockers. Test terrain connectivity before registering them.
	var floor_count: int = GridController.GRID_WIDTH * GridController.GRID_HEIGHT - grid.static_blockers.size()
	if grid.get_reachable_cells(spawns[0], floor_count).size() + 1 != floor_count:
		return false
	for cell: Vector2i in spawns:
		var occupant := Unit.new()
		grid.add_child(occupant)
		if not grid.register_unit(occupant, cell):
			return false
	# Every starting unit must have a free cardinal step with all other units present.
	for cell: Vector2i in spawns:
		if grid.get_reachable_cells(cell, 1).is_empty():
			return false
	# The generator blocks its own tile; check free approach cells, not a path onto it.
	if needs_generator and grid.get_reachable_cells(layout.generator_cell, 1).size() < 2:
		return false
	return true


func _choose_spawns(count: int, min_x: int, max_x: int, rng: RandomNumberGenerator) -> Array[Vector2i]:
	var candidates: Array[Vector2i] = []
	for x: int in range(min_x, max_x + 1):
		for y: int in range(GridController.GRID_HEIGHT):
			candidates.append(Vector2i(x, y))
	_shuffle(candidates, rng)
	var selected: Array[Vector2i] = []
	for cell: Vector2i in candidates:
		var clear := true
		for other: Vector2i in selected:
			if _distance(cell, other) < MIN_TEAM_SPACING:
				clear = false
		if clear:
			selected.append(cell)
		if selected.size() == count:
			break
	return selected


func _place_pattern(layout: BattlefieldLayout, rng: RandomNumberGenerator) -> void:
	var cells: Array[Vector2i] = []
	match layout.pattern:
		BattlefieldLayout.Pattern.OPEN_CENTER:
			# Keep the middle six rows free of obstacles.
			var edges: Array[Vector2i] = []
			for x: int in range(2, 6):
				edges.append(Vector2i(x, 0))
				edges.append(Vector2i(x, 7))
			_shuffle(edges, rng)
			cells.assign(edges.slice(0, OBSTACLE_COUNT))
		BattlefieldLayout.Pattern.BROKEN_DIVIDER:
			# Three segments in one column; rows 2 and 5 always remain crossings.
			var column: int = rng.randi_range(3, 4)
			cells = [Vector2i(column, rng.randi_range(0, 1)), Vector2i(column, rng.randi_range(3, 4)), Vector2i(column, rng.randi_range(6, 7))]
		BattlefieldLayout.Pattern.SCATTERED_CLUSTERS:
			# An adjacent pair and a separated outlier, with routes around both.
			var row: int = rng.randi_range(1, 2)
			cells = [Vector2i(3, row), Vector2i(4, row), Vector2i(rng.randi_range(3, 4), rng.randi_range(5, 6))]
	for cell: Vector2i in cells:
		layout.obstacles[cell] = rng.randi_range(0, BattlefieldObstacle.ObstacleType.size() - 1)


func _fallback(random_seed: int, pattern: int, player_count: int, enemy_count: int, needs_generator: bool) -> BattlefieldLayout:
	var layout := _new_layout(random_seed, pattern)
	layout.used_fallback = true
	for x: int in [0, 2]:
		for y: int in [0, 2, 4, 6]:
			if layout.player_spawns.size() < player_count:
				layout.player_spawns.append(Vector2i(x, y))
	for x: int in [7, 5]:
		for y: int in [0, 2, 4, 6]:
			if layout.enemy_spawns.size() < enemy_count:
				layout.enemy_spawns.append(Vector2i(x, y))
	if needs_generator:
		layout.generator_cell = Vector2i(3, 3)
	var cells: Array[Vector2i] = []
	match pattern:
		BattlefieldLayout.Pattern.OPEN_CENTER:
			cells = [Vector2i(3, 0), Vector2i(4, 7), Vector2i(4, 0)]
		BattlefieldLayout.Pattern.BROKEN_DIVIDER:
			cells = [Vector2i(4, 1), Vector2i(4, 3), Vector2i(4, 6)]
		BattlefieldLayout.Pattern.SCATTERED_CLUSTERS:
			cells = [Vector2i(3, 1), Vector2i(4, 1), Vector2i(4, 6)]
	var rng := RandomNumberGenerator.new()
	rng.seed = random_seed
	for cell: Vector2i in cells:
		layout.obstacles[cell] = rng.randi_range(0, BattlefieldObstacle.ObstacleType.size() - 1)
	return layout


func _new_layout(random_seed: int, pattern: int) -> BattlefieldLayout:
	var layout := BattlefieldLayout.new()
	layout.random_seed = random_seed
	layout.pattern = pattern as BattlefieldLayout.Pattern
	return layout


func _supported_counts(player_count: int, enemy_count: int) -> bool:
	# Eight spaced slots per deployment zone are guaranteed by the fallback.
	return player_count > 0 and player_count <= MAX_UNITS_PER_TEAM and enemy_count > 0 and enemy_count <= MAX_UNITS_PER_TEAM


func _spaced(first: Array[Vector2i], second: Array[Vector2i], minimum: int) -> bool:
	for i: int in range(first.size()):
		for j: int in range(second.size()):
			if is_same(first, second) and i == j:
				continue
			if _distance(first[i], second[j]) < minimum:
				return false
	return true


func _distance(first: Vector2i, second: Vector2i) -> int:
	return absi(first.x - second.x) + absi(first.y - second.y)


func _shuffle(cells: Array[Vector2i], rng: RandomNumberGenerator) -> void:
	# Array.shuffle() uses the global RNG, which would couple maps to damage rolls.
	for i: int in range(cells.size() - 1, 0, -1):
		var other: int = rng.randi_range(0, i)
		var saved: Vector2i = cells[i]
		cells[i] = cells[other]
		cells[other] = saved
