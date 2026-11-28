extends SceneTree

## Run: Godot --headless --path . --script res://tests/test_battlefield_generation.gd
var failures: int = 0
var checked_layouts: int = 0
var generator := BattlefieldGenerator.new()


class RejectingGenerator extends BattlefieldGenerator:
	# Simulate candidates that always fail placement, without breaking the fallback.
	func _place_pattern(layout: BattlefieldLayout, rng: RandomNumberGenerator) -> void:
		super._place_pattern(layout, rng)
		layout.obstacles.erase(layout.obstacles.keys()[0])
		layout.obstacles[Vector2i(-1, -1)] = BattlefieldObstacle.ObstacleType.ROCK


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_seed_sweep()
	_test_fallbacks_and_inputs()
	_test_rejected_layouts()
	_test_global_rng_isolation()
	_test_battle_startup()
	print("Checkpoint 2: %d generated layouts checked; %d failures." % [checked_layouts, failures])
	quit(0 if failures == 0 else 1)


func _test_seed_sweep() -> void:
	for pattern: int in BattlefieldLayout.Pattern.values():
		for needs_generator: bool in [false, true]:
			var obstacle_positions: Dictionary = {}
			var obstacle_types: Dictionary = {}
			var generator_positions: Dictionary = {}
			var player_positions: Dictionary = {}
			var enemy_positions: Dictionary = {}
			var fallback_count: int = 0
			for map_seed: int in range(1000):
				var layout := generator.generate(3, 3, needs_generator, map_seed, pattern)
				_expect(layout != null, "Generation failed: seed=%d pattern=%d defense=%s" % [map_seed, pattern, needs_generator])
				if layout == null:
					return
				checked_layouts += 1
				_expect(generator.is_valid(layout, 3, 3, needs_generator), "Returned invalid layout")
				_check_independent_invariants(layout, needs_generator)
				_check_pattern(layout)
				var replay := generator.generate(3, 3, needs_generator, map_seed, pattern)
				_expect(_snapshot(layout) == _snapshot(replay), "Seed replay differs")
				_expect(layout.random_seed == map_seed and layout.pattern == pattern, "Incorrect debug metadata")
				_expect(layout.attempts <= BattlefieldGenerator.MAX_ATTEMPTS, "Unbounded retry count")
				obstacle_positions[str(layout.obstacles.keys())] = true
				player_positions[str(layout.player_spawns)] = true
				enemy_positions[str(layout.enemy_spawns)] = true
				generator_positions[layout.generator_cell] = true
				for kind: int in layout.obstacles.values():
					obstacle_types[kind] = true
				if layout.used_fallback:
					fallback_count += 1
			_expect(obstacle_positions.size() > 1, "Obstacle positions did not vary")
			_expect(obstacle_types.size() == 3, "Not all obstacle types appeared")
			_expect(player_positions.size() > 1 and enemy_positions.size() > 1, "Spawns did not vary")
			if needs_generator:
				_expect(generator_positions.size() > 1, "Generator did not move")
			print("Sweep: pattern=%d defense=%s seeds=1000 fallbacks=%d" % [pattern, needs_generator, fallback_count])
	var seen_patterns: Dictionary = {}
	for map_seed: int in range(30):
		var layout := generator.generate(3, 3, true, map_seed)
		seen_patterns[layout.pattern] = true
		_expect(_snapshot(layout) == _snapshot(generator.generate(3, 3, true, map_seed)), "Random pattern replay differs")
		_expect(_snapshot(layout) == _snapshot(generator.generate(3, 3, true, map_seed, layout.pattern)), "Logged seed and pattern replay differs")
	_expect(seen_patterns.size() == 3, "Random selection did not cover all patterns")


func _check_independent_invariants(layout: BattlefieldLayout, needs_generator: bool) -> void:
	# Independent flood fill catches mistakes in generation's GridController-based check.
	var blocked: Dictionary = {}
	for cell: Vector2i in layout.obstacles:
		blocked[cell] = true
	if needs_generator:
		_expect(not blocked.has(layout.generator_cell), "Generator overlaps terrain")
		blocked[layout.generator_cell] = true
	else:
		_expect(layout.generator_cell == BattlefieldLayout.NO_GENERATOR, "Elimination has a generator")
	var occupied: Dictionary = blocked.duplicate()
	var spawns: Array[Vector2i] = []
	spawns.append_array(layout.player_spawns)
	spawns.append_array(layout.enemy_spawns)
	for cell: Vector2i in spawns:
		_expect(not occupied.has(cell), "Overlapping object")
		occupied[cell] = true
	for cell: Vector2i in occupied:
		_expect(cell.x >= 0 and cell.x < 8 and cell.y >= 0 and cell.y < 8, "Out-of-bounds object")
	for cell: Vector2i in spawns:
		var exits: int = 0
		for direction: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var next: Vector2i = cell + direction
			if next.x >= 0 and next.x < 8 and next.y >= 0 and next.y < 8 and not occupied.has(next):
				exits += 1
		_expect(exits > 0, "Blocked starting location")
	for player: Vector2i in layout.player_spawns:
		_expect(player.x <= 2, "Player outside deployment zone")
		for enemy: Vector2i in layout.enemy_spawns:
			_expect(enemy.x >= 5, "Enemy outside deployment zone")
			_expect(absi(player.x - enemy.x) + absi(player.y - enemy.y) >= 3, "Opponents too close")
	var frontier: Array[Vector2i] = [spawns[0]]
	var visited: Dictionary = {spawns[0]: true}
	while not frontier.is_empty():
		var current: Vector2i = frontier.pop_back()
		for direction: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var next: Vector2i = current + direction
			if next.x < 0 or next.x >= 8 or next.y < 0 or next.y >= 8:
				continue
			if blocked.has(next) or visited.has(next):
				continue
			visited[next] = true
			frontier.append(next)
	_expect(visited.size() == 64 - blocked.size(), "Disconnected traversable terrain")


func _check_pattern(layout: BattlefieldLayout) -> void:
	var cells: Array[Vector2i] = []
	cells.assign(layout.obstacles.keys())
	match layout.pattern:
		BattlefieldLayout.Pattern.OPEN_CENTER:
			for cell: Vector2i in cells:
				_expect(cell.y == 0 or cell.y == 7, "Open center obstructed")
		BattlefieldLayout.Pattern.BROKEN_DIVIDER:
			var bands: Dictionary = {}
			for cell: Vector2i in cells:
				_expect(cell.x == cells[0].x, "Divider spans multiple columns")
				_expect(cell.y != 2 and cell.y != 5, "Divider crossing blocked")
				bands[0 if cell.y < 2 else (1 if cell.y < 5 else 2)] = true
			_expect(bands.size() == 3, "Divider missing a segment")
		BattlefieldLayout.Pattern.SCATTERED_CLUSTERS:
			var adjacent_pairs: int = 0
			for i: int in range(cells.size()):
				for j: int in range(i + 1, cells.size()):
					if absi(cells[i].x - cells[j].x) + absi(cells[i].y - cells[j].y) == 1:
						adjacent_pairs += 1
			_expect(adjacent_pairs == 1, "Expected a pair and a separated cluster")


func _test_fallbacks_and_inputs() -> void:
	for pattern: int in BattlefieldLayout.Pattern.values():
		for needs_generator: bool in [false, true]:
			for player_count: int in range(1, 9):
				for enemy_count: int in range(1, 9):
					var layout := generator.generate(player_count, enemy_count, needs_generator, 99, pattern, 0)
					_expect(layout != null, "Fallback failed for supported unit counts")
					if layout != null:
						_expect(layout.used_fallback and layout.attempts == 0, "Forced fallback not reported")
						_check_independent_invariants(layout, needs_generator)
						_check_pattern(layout)
			var bounded := generator.generate(8, 8, needs_generator, 88, pattern, 1000000)
			_expect(bounded != null and bounded.attempts <= 32, "Attempt limit not clamped")
	_expect(generator.generate(0, 3, true, 1) == null, "Accepted missing players")
	_expect(generator.generate(3, 0, true, 1) == null, "Accepted missing enemies")
	_expect(generator.generate(9, 3, true, 1) == null, "Accepted unsupported counts")
	_expect(generator.generate(3, 3, true, 1, 3) == null, "Accepted unknown pattern")
	_expect(generator.generate(3, 3, true, 1, -2) == null, "Accepted invalid pattern override")
	var negative_budget := generator.generate(3, 3, true, 1, 0, -1)
	_expect(negative_budget != null and negative_budget.used_fallback, "Negative budget did not fall back")
	var rejecting := RejectingGenerator.new()
	for pattern: int in BattlefieldLayout.Pattern.values():
		for needs_generator: bool in [false, true]:
			var exhausted := rejecting.generate(3, 3, needs_generator, 1, pattern, 1000000)
			_expect(exhausted != null, "Retry exhaustion failed to recover")
			if exhausted != null:
				_expect(exhausted.used_fallback and exhausted.attempts == 32, "Retries not bounded to 32")
				_check_independent_invariants(exhausted, needs_generator)


func _test_rejected_layouts() -> void:
	var layout := generator.generate(3, 3, true, 1, 0, 0)
	layout.enemy_spawns[0] = layout.player_spawns[0]
	_expect(not generator.is_valid(layout, 3, 3, true), "Accepted overlapping teams")
	layout = generator.generate(3, 3, true, 1, 0, 0)
	layout.player_spawns[1] = layout.player_spawns[0]
	_expect(not generator.is_valid(layout, 3, 3, true), "Accepted duplicate spawns")
	layout = generator.generate(3, 3, true, 1, 0, 0)
	layout.player_spawns[0] = Vector2i(-1, 0)
	_expect(not generator.is_valid(layout, 3, 3, true), "Accepted out-of-bounds spawn")
	layout = generator.generate(3, 3, true, 1, 0, 0)
	layout.obstacles[Vector2i(3, 0)] = 999
	_expect(not generator.is_valid(layout, 3, 3, true), "Accepted invalid terrain type")
	layout = generator.generate(3, 3, true, 1, 0, 0)
	layout.obstacles = {Vector2i(3, 3): 0, Vector2i(4, 4): 1, Vector2i(5, 5): 2}
	_expect(not generator.is_valid(layout, 3, 3, true), "Accepted generator-terrain overlap")
	layout = generator.generate(3, 3, false, 1, 0, 0)
	layout.obstacles = {Vector2i(6, 7): 0, Vector2i(7, 6): 1, Vector2i(3, 3): 2}
	_expect(not generator.is_valid(layout, 3, 3, false), "Accepted an isolated empty corner")
	layout = generator.generate(3, 3, false, 1, 0, 0)
	layout.obstacles = {Vector2i(1, 0): 0, Vector2i(0, 1): 1, Vector2i(4, 4): 2}
	_expect(not generator.is_valid(layout, 3, 3, false), "Accepted a trapped starting unit")
	layout = generator.generate(3, 3, true, 1, 0, 0)
	_expect(not generator.is_valid(layout, 3, 3, false), "Accepted a generator in elimination")
	_expect(not generator.is_valid(layout, 2, 3, true), "Accepted incorrect unit count")
	layout.generator_cell = BattlefieldLayout.NO_GENERATOR
	_expect(not generator.is_valid(layout, 3, 3, true), "Accepted missing defense generator")


func _test_global_rng_isolation() -> void:
	seed(123456)
	var expected: int = randi()
	seed(123456)
	generator.generate(3, 3, true, 900)
	_expect(randi() == expected, "Generation consumed the combat/global RNG")


func _test_battle_startup() -> void:
	var manager: Node = root.get_node("RunManager")
	var original_contract: ContractDefinition = manager.get_current_contract()
	for contract: ContractDefinition in manager.get_available_contracts():
		manager.select_contract(contract)
		for pattern: int in BattlefieldLayout.Pattern.values():
			# Load at runtime: --script compiles before autoload names are registered.
			var battle: Node = contract.battle_scene.instantiate()
			battle.battlefield_seed = 42
			battle.battlefield_pattern = pattern
			root.add_child(battle)
			_expect(battle.turn_controller.battle_running, "Live battle failed to start")
			_expect(battle.grid_controller.occupied_tiles.size() == 6, "Live unit occupancy mismatch")
			var defense: bool = contract.mission_type == ContractDefinition.MissionType.SETTLEMENT_DEFENSE
			_expect(battle.grid_controller.static_blockers.size() == (4 if defense else 3), "Live static occupancy mismatch")
			_expect(battle.objective_structure.visible == defense, "Generator visibility mismatch")
			_expect(battle.obstacle_layer.get_child_count() == 3, "Live terrain count mismatch")
			for unit: Unit in battle.all_units:
				_expect(battle.grid_controller.get_unit_at(unit.grid_position) == unit, "Live unit not registered")
				_expect(unit.position == battle.grid_controller.grid_to_world(unit.grid_position), "Unit visual/grid mismatch")
			for obstacle: BattlefieldObstacle in battle.obstacle_layer.get_children():
				_expect(battle.grid_controller.get_static_blocker_at(obstacle.grid_position) == obstacle, "Live obstacle not registered")
				_expect(obstacle.obstacle_type == battle.battlefield_layout.obstacles[obstacle.grid_position], "Live obstacle type mismatch")
			for index: int in range(battle.player_units.size()):
				_expect(battle.player_units[index].grid_position == battle.battlefield_layout.player_spawns[index], "Player placement differs from plan")
			for index: int in range(battle.enemy_units.size()):
				_expect(battle.enemy_units[index].grid_position == battle.battlefield_layout.enemy_spawns[index], "Enemy placement differs from plan")
			_expect(battle.enemy_intents.size() == 3, "Initial enemy plans not created")
			if defense:
				_expect(battle.objective_structure.grid_position == battle.battlefield_layout.generator_cell, "Generator grid mismatch")
				battle.objective_structure.take_damage(battle.objective_structure.max_health)
				_expect(not battle.turn_controller.battle_running, "Generator destruction did not end mission")
			else:
				for enemy: Unit in battle.enemy_units:
					enemy.take_damage(enemy.max_health)
				_expect(not battle.turn_controller.battle_running, "Elimination did not end after enemy deaths")
			battle.free()
	manager.select_contract(original_contract)


func _snapshot(layout: BattlefieldLayout) -> Array:
	if layout == null:
		return []
	return [layout.pattern, layout.random_seed, layout.obstacles, layout.player_spawns, layout.enemy_spawns, layout.generator_cell, layout.attempts, layout.used_fallback]


func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
