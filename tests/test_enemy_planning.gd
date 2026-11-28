extends SceneTree

var failures: int = 0
var checks: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_positioning()
	_test_generated_maps()
	await _test_committed_execution(false)
	await _test_committed_execution(true)
	await _test_committed_execution(false, true)
	await _test_committed_execution(false, true, true)
	await _test_committed_execution(false, false, false, Unit.Team.PLAYER)
	await _test_committed_execution(false, false, false, Unit.Team.ENEMY)
	await _test_push_translation()
	print("Enemy planning: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _fixture(origin: Vector2i, target: Vector2i, movement: int = 2, max_range: int = 3) -> Dictionary:
	var grid := GridController.new()
	var enemy := Unit.new()
	enemy.team = Unit.Team.ENEMY
	enemy.movement_range = movement
	enemy.weapon = WeaponDefinition.new()
	enemy.weapon.max_range = max_range
	grid.add_child(enemy)
	grid.register_unit(enemy, origin)
	var player := Unit.new()
	grid.add_child(player)
	grid.register_unit(player, target)
	var players: Array[Unit] = [player]
	var shots := LineOfFire.new(grid)
	return {"grid": grid, "enemy": enemy, "player": player, "players": players, "shots": shots, "planner": EnemyPlanner.new(grid, shots)}


func _block(grid: GridController, cell: Vector2i) -> void:
	var obstacle := BattlefieldObstacle.new()
	grid.add_child(obstacle)
	_check(grid.register_static_blocker(obstacle, cell), "Invalid test obstacle")


func _test_positioning() -> void:
	var ghost := _fixture(Vector2i(2, 3), Vector2i(4, 3))
	_check(ghost.shots.can_plan_attack(ghost.enemy, Vector2i(1, 3), ghost.player.grid_position, ghost.enemy.weapon), "Hypothetical firing cell collided with actor's old position")
	ghost.grid.free()
	var env := _fixture(Vector2i(2, 3), Vector2i(5, 3))
	_block(env.grid, Vector2i(3, 3))
	var intent: EnemyIntent = env.planner.plan(env.enemy, env.players)
	_check(intent.action == EnemyIntent.Action.ATTACK and intent.has_planned_movement(), "Did not reposition around obstacle")
	_check(env.shots.can_attack_from(env.enemy, intent.get_move_destination(), intent.target_cell, intent.weapon), "Repositioned shot is blocked")
	_check(intent.shot_clear and intent.attack_origin == intent.get_move_destination(), "Telegraph differs from legal shot")
	env.grid.free()
	env = _fixture(Vector2i(1, 3), Vector2i(4, 3))
	var ally := Unit.new()
	ally.team = Unit.Team.ENEMY
	env.grid.add_child(ally)
	env.grid.register_unit(ally, Vector2i(2, 3))
	intent = env.planner.plan(env.enemy, env.players)
	_check(intent.action == EnemyIntent.Action.ATTACK and intent.has_planned_movement(), "AI did not reposition to avoid shooting an ally")
	_check(env.shots.can_plan_attack(env.enemy, intent.get_move_destination(), intent.target_cell, intent.weapon), "AI planned friendly interception")
	env.enemy.movement_range = 0
	intent = env.planner.plan(env.enemy, env.players)
	_check(intent.action == EnemyIntent.Action.WAIT, "Immobile AI deliberately fired into ally")
	env.grid.free()

	env = _fixture(Vector2i(1, 3), Vector2i(4, 3), 0)
	_block(env.grid, Vector2i(2, 3))
	var alternate := Unit.new()
	env.grid.add_child(alternate)
	env.grid.register_unit(alternate, Vector2i(1, 5))
	env.players.append(alternate)
	intent = env.planner.plan(env.enemy, env.players)
	_check(intent.action == EnemyIntent.Action.ATTACK and intent.target_cell == alternate.grid_position, "Ignored legal alternate target")
	env.grid.free()

	env = _fixture(Vector2i(2, 3), Vector2i(6, 3), 1, 1)
	for y: int in range(1, 6):
		_block(env.grid, Vector2i(3, y))
	intent = env.planner.plan(env.enemy, env.players)
	_check(intent.action == EnemyIntent.Action.MOVE, "No multi-turn detour planned")
	_check(_distance(intent.get_move_destination(), env.player.grid_position) > _distance(env.enemy.grid_position, env.player.grid_position), "Detour could not initially increase target distance")
	var reached_shot := false
	for turn: int in range(16):
		intent = env.planner.plan(env.enemy, env.players)
		if intent.action == EnemyIntent.Action.ATTACK:
			reached_shot = true
			break
		_check(intent.action == EnemyIntent.Action.MOVE, "Detouring AI stalled")
		for cell: Vector2i in intent.movement_path:
			_check(env.grid.move_unit(env.enemy, cell), "Detour movement failed")
	_check(reached_shot, "AI repeatedly failed to reach a firing position")
	env.grid.free()

	env = _fixture(Vector2i(2, 3), Vector2i(6, 3))
	for direction: Vector2i in GridController.CARDINAL_DIRECTIONS:
		_block(env.grid, env.enemy.grid_position + direction)
	intent = env.planner.plan(env.enemy, env.players)
	_check(intent.action == EnemyIntent.Action.WAIT and not intent.shot_clear, "Enclosed AI attempted impossible attack")
	env.grid.free()

	env = _fixture(Vector2i(3, 3), Vector2i(3, 2), 0)
	var objective := ObjectiveStructure.new()
	env.grid.add_child(objective)
	objective.set_grid_position(Vector2i(6, 3))
	env.grid.register_static_blocker(objective, objective.grid_position)
	intent = env.planner.plan(env.enemy, env.players, objective)
	_check(intent.target_cell == objective.grid_position, "Generator preference lost")
	seed(991)
	var expected: int = randi()
	seed(991)
	var replay: EnemyIntent = env.planner.plan(env.enemy, env.players, objective)
	_check(randi() == expected, "Planner consumed combat RNG")
	_check(_snapshot(intent) == _snapshot(replay), "Planner is nondeterministic")
	var shield := Unit.new()
	shield.team = Unit.Team.ENEMY
	env.grid.add_child(shield)
	env.grid.register_unit(shield, Vector2i(5, 3))
	intent = env.planner.plan(env.enemy, env.players, objective)
	_check(intent.target_cell == env.player.grid_position, "Generator preference chose a ray intercepted by an ally")
	env.grid.free()


func _test_generated_maps() -> void:
	var generator := BattlefieldGenerator.new()
	for pattern: int in BattlefieldLayout.Pattern.values():
		for defense: bool in [false, true]:
			for map_seed: int in range(30):
				var layout := generator.generate(3, 3, defense, map_seed, pattern)
				var grid := GridController.new()
				var shots := LineOfFire.new(grid)
				var planner := EnemyPlanner.new(grid, shots)
				for cell: Vector2i in layout.obstacles:
					_block(grid, cell)
				var objective: ObjectiveStructure
				if defense:
					objective = ObjectiveStructure.new()
					grid.add_child(objective)
					objective.set_grid_position(layout.generator_cell)
					grid.register_static_blocker(objective, layout.generator_cell)
				var players: Array[Unit] = []
				for cell: Vector2i in layout.player_spawns:
					var player := Unit.new()
					grid.add_child(player)
					grid.register_unit(player, cell)
					players.append(player)
				var enemies: Array[Unit] = []
				for cell: Vector2i in layout.enemy_spawns:
					var enemy := Unit.new()
					enemy.team = Unit.Team.ENEMY
					enemy.weapon = WeaponDefinition.new()
					enemy.movement_range = 2
					grid.add_child(enemy)
					grid.register_unit(enemy, cell)
					enemies.append(enemy)
				for enemy: Unit in enemies:
					var intent := planner.plan(enemy, players, objective)
					_check(_snapshot(intent) == _snapshot(planner.plan(enemy, players, objective)), "Generated-map plan changed on replay")
					_check(intent.movement_path.size() <= enemy.movement_range, "Movement budget exceeded")
					var previous: Vector2i = enemy.grid_position
					for cell: Vector2i in intent.movement_path:
						_check(_distance(previous, cell) == 1 and not grid.is_occupied(cell), "Illegal planned step")
						previous = cell
					if intent.action == EnemyIntent.Action.ATTACK:
						_check(shots.can_plan_attack(enemy, previous, intent.target_cell, enemy.weapon, objective), "Planned an impossible or intercepted attack")
						_check(intent.shot_clear and intent.display_target_cell == intent.target_cell, "Telegraph does not match planned shot")
					else:
						_check(not intent.shot_clear, "Move/wait intent displays a shot")
				grid.free()


func _test_committed_execution(block_shot: bool, reposition: bool = false, interrupt: bool = false, intercept_team: int = -1) -> void:
	var manager: Node = root.get_node("RunManager")
	var original: ContractDefinition = manager.get_current_contract()
	manager.select_contract(manager.get_available_contracts()[1])
	var battle: Node = manager.get_current_contract().battle_scene.instantiate()
	root.add_child(battle)
	var grid: GridController = battle.grid_controller
	grid.occupied_tiles.clear()
	grid.static_blockers.clear()
	for obstacle: Node in battle.obstacle_layer.get_children():
		obstacle.free()
	var cells: Array[Vector2i] = [Vector2i(3, 3), Vector2i(0, 0), Vector2i(0, 7), Vector2i(6, 3), Vector2i(7, 0), Vector2i(7, 7)]
	for index: int in range(3):
		grid.register_unit(battle.player_units[index], cells[index])
		grid.register_unit(battle.enemy_units[index], cells[index + 3])
	var enemy: Unit = battle.enemy_units[0]
	enemy.weapon = enemy.weapon.duplicate()
	enemy.weapon.damage_dice = 0
	enemy.weapon.damage_bonus = 2
	var player: Unit = battle.player_units[0]
	if reposition:
		_block(grid, Vector2i(5, 3))
	var order: Array[Unit] = [enemy, player]
	battle.turn_controller.stop_battle()
	battle.turn_controller.start_battle(order)
	var committed := EnemyIntent.new(enemy, player.grid_position, enemy.weapon)
	if reposition:
		committed = battle.enemy_intents[enemy]
		_check(committed.action == EnemyIntent.Action.ATTACK and not committed.movement_path.is_empty(), "Live AI did not plan a repositioned attack")
	battle.enemy_intents[enemy] = committed
	if interrupt:
		_block(grid, committed.movement_path[0])
	if block_shot:
		_block(grid, Vector2i(4, 3))
	elif not reposition and intercept_team == -1:
		grid.move_unit(player, Vector2i(3, 4))
	var interceptor: Unit
	if intercept_team != -1:
		interceptor = battle.player_units[1] if intercept_team == Unit.Team.PLAYER else battle.enemy_units[1]
		grid.move_unit(interceptor, Vector2i(4, 3))
	battle._refresh_intent_highlights()
	var telegraphed_origin: Vector2i = committed.attack_origin
	var telegraphed_target: Vector2i = committed.display_target_cell
	var telegraphed_impact: Vector2 = committed.impact_position
	if interceptor != null:
		_check(committed.impact_cell == interceptor.grid_position, "Intent did not show the new interceptor")
	_check(committed.shot_clear == not (block_shot or interrupt), "Invalidated telegraph was not refreshed")
	_check(committed.display_target_cell == Vector2i(3, 3), "Interrupted movement changed committed tile")
	var launched := false
	var deadline: int = Time.get_ticks_msec() + 5000
	while battle.turn_controller.active_unit == enemy and Time.get_ticks_msec() < deadline:
		for child: Node in battle.get_node("Battlefield/EffectLayer").get_children():
			if child is ProjectileVisual and not launched:
				launched = true
				_check(child._start == grid.grid_to_world_center(telegraphed_origin), "Projectile origin differs from telegraph")
				_check(child._end == telegraphed_impact, "Projectile impact differs from telegraph")
		await process_frame
	_check(battle.turn_controller.active_unit == player, "Suppressed/evaded shot did not finish activation")
	_check(player.current_health == player.max_health - (2 if reposition and not interrupt else 0), "Committed shot damage disagrees with telegraph")
	_check(committed.target_cell == telegraphed_target, "Interception changed the committed aim tile")
	if interceptor != null:
		_check(interceptor.current_health == interceptor.max_health - 2, "Committed attack did not hit the unit that entered the line")
	_check(enemy.grid_position == telegraphed_origin, "Executed movement differs from telegraph")
	_check(launched == not (block_shot or interrupt), "Suppressed shot launched, or valid empty shot did not launch")
	_check(not battle.enemy_intents.has(enemy), "Executed intent remained visible")
	battle.free()
	manager.select_contract(original)


func _test_push_translation() -> void:
	var manager: Node = root.get_node("RunManager")
	var original: ContractDefinition = manager.get_current_contract()
	manager.select_contract(manager.get_available_contracts()[1])
	var battle: Node = manager.get_current_contract().battle_scene.instantiate()
	battle.battlefield_seed = 42
	root.add_child(battle)
	var grid: GridController = battle.grid_controller
	grid.occupied_tiles.clear()
	grid.static_blockers.clear()
	for obstacle: Node in battle.obstacle_layer.get_children():
		obstacle.free()
	var players: Array[Vector2i] = [Vector2i(3, 3), Vector2i(0, 0), Vector2i(0, 7)]
	var enemies: Array[Vector2i] = [Vector2i(6, 3), Vector2i(7, 0), Vector2i(7, 7)]
	for index: int in range(3):
		grid.register_unit(battle.player_units[index], players[index])
		grid.register_unit(battle.enemy_units[index], enemies[index])
	var actor: Unit = battle.player_units[0]
	var enemy: Unit = battle.enemy_units[0]
	actor.weapon = actor.weapon.duplicate()
	actor.weapon.damage_dice = 0
	actor.weapon.damage_bonus = 1
	actor.weapon.push_distance = 1
	var intent := EnemyIntent.new(enemy, actor.grid_position, enemy.weapon)
	battle.enemy_intents[enemy] = intent
	await battle.attack_resolver.attack(actor, enemy.grid_position)
	_check(enemy.grid_position == Vector2i(7, 3), "Live push did not move enemy")
	_check(intent.planned_start_cell == Vector2i(7, 3) and intent.target_cell == Vector2i(4, 3), "Resolver did not translate stored enemy plan")
	_check(intent.attack_origin == enemy.grid_position and intent.display_target_cell == intent.target_cell, "Translated telegraph is stale")
	battle.free()
	manager.select_contract(original)


func _snapshot(intent: EnemyIntent) -> Array:
	return [intent.action, intent.target_cell, intent.movement_path, intent.attack_origin, intent.display_target_cell, intent.shot_clear, intent.impact_position, intent.impact_cell]


func _distance(first: Vector2i, second: Vector2i) -> int:
	return absi(first.x - second.x) + absi(first.y - second.y)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
