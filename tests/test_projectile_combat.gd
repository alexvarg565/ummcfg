extends SceneTree

var failures: int = 0
var checks: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for team: int in [Unit.Team.PLAYER, Unit.Team.ENEMY]:
		await _test_shared_resolution(team)
	await _test_cancellation()
	await _test_interception()
	await _test_player_preview()
	await _test_live_battles()
	await _test_mission_defeat()
	print("Projectile combat: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _fixture(team: int = Unit.Team.PLAYER) -> Dictionary:
	var host := Node2D.new()
	var grid := GridController.new()
	grid.name = "GridController"
	host.add_child(grid)
	var turns := TurnController.new()
	host.add_child(turns)
	var displacement := DisplacementSystem.new()
	host.add_child(displacement)
	var feedback := CombatFeedback.new()
	host.add_child(feedback)
	var effects := Node2D.new()
	host.add_child(effects)
	var actor: Unit = load("res://scenes/units/unit.tscn").instantiate()
	actor.team = team as Unit.Team
	actor.weapon = WeaponDefinition.new()
	actor.weapon.damage_dice = 0
	actor.weapon.damage_bonus = 2
	host.add_child(actor)
	var target: Unit = load("res://scenes/units/unit.tscn").instantiate()
	target.team = Unit.Team.ENEMY if team == Unit.Team.PLAYER else Unit.Team.PLAYER
	host.add_child(target)
	var resolver := AttackResolver.new()
	resolver.grid = grid
	resolver.turns = turns
	resolver.line_of_fire = LineOfFire.new(grid)
	resolver.displacement = displacement
	resolver.feedback = feedback
	resolver.effect_layer = effects
	host.add_child(resolver)
	root.add_child(host)
	grid.register_unit(actor, Vector2i(1, 3))
	grid.register_unit(target, Vector2i(3, 3))
	var order: Array[Unit] = [actor, target]
	turns.start_battle(order)
	return {"host": host, "grid": grid, "actor": actor, "target": target, "turns": turns, "resolver": resolver, "effects": effects}


func _test_shared_resolution(team: int) -> void:
	var env := _fixture(team)
	var actor: Unit = env.actor
	var target: Unit = env.target
	var resolver: AttackResolver = env.resolver
	var initial: int = target.current_health
	# Fire without awaiting to inspect the in-flight state and duplicate request.
	resolver.attack(actor, target.grid_position)
	_check(resolver.busy and actor.has_acted, "Launch did not reserve the action")
	_check(target.current_health == initial, "Damage applied before projectile arrival")
	_check(env.effects.get_child_count() == 1, "Projectile not created")
	var visual: ProjectileVisual = env.effects.get_child(0)
	var expected := resolver.line_of_fire.trace(actor.grid_position, target.grid_position)
	_check(visual.position == expected.start, "Visual did not start at traced origin")
	_check(not await resolver.attack(actor, target.grid_position), "Duplicate launch accepted")
	while resolver.busy:
		await process_frame
	_check(target.current_health == initial - 2, "Clear shot did not resolve exactly once")
	_check(not await resolver.attack(actor, target.grid_position), "Used action accepted again")
	env.host.free()

	env = _fixture(team)
	var obstacle := BattlefieldObstacle.new()
	env.host.add_child(obstacle)
	env.grid.register_static_blocker(obstacle, Vector2i(2, 3))
	_check(not await env.resolver.attack(env.actor, env.target.grid_position), "Blocked launch accepted")
	_check(not env.actor.has_acted and env.effects.get_child_count() == 0, "Blocked launch consumed action or created visual")
	_check(env.target.current_health == env.target.max_health, "Blocked target damaged")
	env.host.free()

	env = _fixture(team)
	env.actor.weapon.push_distance = 1
	_check(await env.resolver.attack(env.actor, env.target.grid_position), "Push attack failed")
	_check(env.target.grid_position == Vector2i(4, 3), "Existing cardinal push changed")
	_check(not env.resolver.displacement.is_animating, "Input unlocked before push finished")
	env.host.free()

	env = _fixture(team)
	env.actor.weapon.push_distance = 1
	obstacle = BattlefieldObstacle.new()
	env.host.add_child(obstacle)
	env.grid.register_static_blocker(obstacle, Vector2i(4, 3))
	await env.resolver.attack(env.actor, env.target.grid_position)
	_check(env.target.grid_position == Vector2i(3, 3) and env.target.current_health == 8, "Blocked push changed damage or occupancy")
	env.host.free()

	env = _fixture(team)
	env.actor.weapon.push_distance = 1
	env.grid.move_unit(env.target, Vector2i(2, 4))
	await env.resolver.attack(env.actor, env.target.grid_position)
	_check(env.target.grid_position == Vector2i(2, 4) and env.target.current_health == 8, "Diagonal attack incorrectly pushed")
	env.host.free()

	env = _fixture(team)
	var committed: Vector2i = env.target.grid_position
	env.grid.move_unit(env.target, Vector2i(3, 4))
	_check(await env.resolver.attack(env.actor, committed, null, true), "Empty committed shot failed")
	_check(env.target.current_health == 10, "Committed shot followed evading target")
	env.host.free()

	env = _fixture(team)
	env.actor.weapon.damage_dice = 2
	env.actor.weapon.damage_bonus = 1
	seed(42)
	var expected_damage: int = randi_range(1, 6) + randi_range(1, 6) + 1
	seed(42)
	await env.resolver.attack(env.actor, env.target.grid_position)
	_check(env.target.current_health == maxi(10 - expected_damage, 0), "Existing damage dice changed")
	env.host.free()


func _test_cancellation() -> void:
	var env := _fixture()
	env.resolver.attack(env.actor, env.target.grid_position)
	var visual: ProjectileVisual = env.effects.get_child(0)
	env.turns.stop_battle()
	env.resolver.cancel()
	# A late/duplicate visual callback must not resurrect resolution.
	visual._finish(true)
	await process_frame
	_check(env.target.current_health == 10 and not env.resolver.busy, "Cancelled shot damaged target")
	env.host.free()
	env = _fixture()
	env.resolver.attack(env.actor, env.target.grid_position)
	var obstacle := BattlefieldObstacle.new()
	env.host.add_child(obstacle)
	env.grid.register_static_blocker(obstacle, Vector2i(2, 3))
	while env.resolver.busy:
		await process_frame
	_check(env.target.current_health == 10, "Changed obstruction bypassed impact validation")
	env.host.free()
	env = _fixture()
	env.resolver.attack(env.actor, env.target.grid_position)
	env.host.free()
	await process_frame
	_check(true, "Scene-exit cancellation completed")
	# Exercise teardown in the handoff frame and during a push, not only in flight.
	env = _fixture()
	env.resolver.attack(env.actor, env.target.grid_position)
	visual = env.effects.get_child(0)
	visual._finish(true)
	env.host.free()
	await process_frame
	env = _fixture()
	env.actor.weapon.push_distance = 1
	env.resolver.attack(env.actor, env.target.grid_position)
	while not env.resolver.displacement.is_animating:
		await process_frame
	env.host.free()
	await process_frame


func _test_interception() -> void:
	var env := _fixture()
	env.target.team = env.actor.team
	_check(await env.resolver.attack(env.actor, env.target.grid_position), "Intentional friendly fire rejected")
	_check(env.target.current_health == 8, "Intentional friendly fire did not deal normal damage")
	env.host.free()
	# Both allegiances can intercept an enemy projectile. Only the first unit is hit.
	for interceptor_team: int in [Unit.Team.PLAYER, Unit.Team.ENEMY]:
		env = _fixture(Unit.Team.ENEMY)
		var interceptor: Unit = load("res://scenes/units/unit.tscn").instantiate()
		interceptor.team = interceptor_team as Unit.Team
		env.host.add_child(interceptor)
		env.grid.register_unit(interceptor, Vector2i(2, 3))
		var damage_events: Array[int] = [0]
		interceptor.health_changed.connect(func(_unit: Unit, _health: int, _max: int) -> void: damage_events[0] += 1)
		env.resolver.attack(env.actor, env.target.grid_position, null, true)
		var visual: ProjectileVisual = env.effects.get_child(0)
		_check(visual._end == Vector2(64, 112), "Projectile did not stop at first unit boundary")
		_check(interceptor.current_health == 10, "Interceptor damaged before arrival")
		while env.resolver.busy:
			await process_frame
		_check(interceptor.current_health == 8 and env.target.current_health == 10, "Projectile pierced first unit")
		_check(damage_events[0] == 1, "Interception resolved damage more than once")
		await process_frame
		_check(env.effects.get_child_count() == 0, "Projectile remained after impact")
		env.host.free()
	# A vacated target tile still has a committed ray, not a tracked unit target.
	env = _fixture(Unit.Team.ENEMY)
	var committed: Vector2i = env.target.grid_position
	env.grid.move_unit(env.target, Vector2i(3, 4))
	var interceptor: Unit = load("res://scenes/units/unit.tscn").instantiate()
	interceptor.team = Unit.Team.ENEMY
	env.host.add_child(interceptor)
	env.grid.register_unit(interceptor, Vector2i(2, 3))
	await env.resolver.attack(env.actor, committed, null, true)
	_check(interceptor.current_health == 8 and env.target.current_health == 10, "Vacated-tile shot ignored interceptor or tracked target")
	env.host.free()
	# Displacement belongs to the actual victim, even when that victim is an ally.
	env = _fixture()
	env.target.team = Unit.Team.PLAYER
	env.actor.weapon.push_distance = 1
	await env.resolver.attack(env.actor, env.target.grid_position)
	_check(env.target.current_health == 8 and env.target.grid_position == Vector2i(4, 3), "Friendly damage/push changed existing weapon effects")
	env.host.free()
	# A generator remains an authorized enemy endpoint, but a unit in front takes the hit.
	env = _fixture(Unit.Team.ENEMY)
	var objective: ObjectiveStructure = load("res://scenes/objectives/objective_structure.tscn").instantiate()
	env.host.add_child(objective)
	objective.set_grid_position(Vector2i(4, 3))
	env.grid.register_static_blocker(objective, objective.grid_position)
	await env.resolver.attack(env.actor, objective.grid_position, objective)
	_check(env.target.current_health == 8 and objective.current_health == objective.max_health, "Projectile pierced unit to hit generator")
	env.host.free()


func _test_player_preview() -> void:
	var manager: Node = root.get_node("RunManager")
	var original: ContractDefinition = manager.get_current_contract()
	manager.select_contract(manager.get_available_contracts()[1])
	var battle: Node = manager.get_current_contract().battle_scene.instantiate()
	battle.battlefield_seed = 42
	root.add_child(battle)
	var grid: GridController = battle.grid_controller
	grid.occupied_tiles.clear()
	grid.static_blockers.clear()
	for child: Node in battle.obstacle_layer.get_children():
		child.free()
	var players: Array[Vector2i] = [Vector2i(1, 3), Vector2i(2, 3), Vector2i(0, 7)]
	var enemies: Array[Vector2i] = [Vector2i(4, 3), Vector2i(7, 0), Vector2i(7, 7)]
	for index: int in range(3):
		grid.register_unit(battle.player_units[index], players[index])
		grid.register_unit(battle.enemy_units[index], enemies[index])
	var actor: Unit = battle.player_units[0]
	var ally: Unit = battle.player_units[1]
	var target: Unit = battle.enemy_units[0]
	actor.weapon = actor.weapon.duplicate()
	actor.weapon.damage_dice = 0
	actor.weapon.damage_bonus = 2
	actor.weapon.push_distance = 0
	battle._try_enter_attack_mode()
	_check(ally.grid_position in battle.valid_attack_cells, "Allied unit missing from player targeting")
	_check(target.grid_position in battle.valid_attack_cells, "Intercepted aim tile missing from player targeting")
	_check(battle.attack_highlights.impact_cells[target.grid_position] == ally.grid_position, "Player preview marked aimed target instead of interceptor")
	battle._try_attack_cell(target.grid_position)
	while battle.attack_resolver.busy:
		await process_frame
	_check(ally.current_health == ally.max_health - 2 and target.current_health == target.max_health, "Player click damaged aimed target instead of previewed interceptor")
	var label: Label = battle.combat_feedback.get_child(0)
	_check(label.position.x == ally.grid_position.x * GridController.TILE_SIZE, "Damage feedback appeared at aim tile instead of impact tile")
	# Aim at an ally behind the final enemy. The intercepted kill must still win.
	grid.unregister_unit(ally)
	grid.move_unit(target, Vector2i(2, 3))
	grid.register_unit(ally, Vector2i(4, 3))
	for index: int in range(1, battle.enemy_units.size()):
		battle.enemy_units[index].take_damage(100)
	actor.weapon.damage_bonus = 100
	actor.begin_activation()
	battle._try_enter_attack_mode()
	_check(battle.attack_highlights.impact_cells[ally.grid_position] == target.grid_position, "Friendly aim did not preview final enemy interception")
	battle._try_attack_cell(ally.grid_position)
	while battle.attack_resolver.busy:
		await process_frame
	_check(target.current_health == 0 and not battle.turn_controller.battle_running, "Intercepted final-enemy kill did not end combat")
	_check(ally.current_health == ally.max_health - 2, "Final intercepted shot also damaged the aimed ally")
	battle.free()
	manager.select_contract(original)


func _test_live_battles() -> void:
	var manager: Node = root.get_node("RunManager")
	var original: ContractDefinition = manager.get_current_contract()
	var original_salvage: int = manager.salvage
	var original_completed: int = manager.contracts_completed
	for contract: ContractDefinition in manager.get_available_contracts():
		manager.select_contract(contract)
		for pattern: int in BattlefieldLayout.Pattern.values():
			var battle: Node = contract.battle_scene.instantiate()
			battle.battlefield_seed = 42
			battle.battlefield_pattern = pattern
			root.add_child(battle)
			current_scene = battle
			var grid: GridController = battle.grid_controller
			# Keep the generated map and find a legal existing attacker/target pair.
			var actor: Unit = battle.player_units[0]
			actor.weapon = actor.weapon.duplicate()
			actor.weapon.damage_dice = 0
			actor.weapon.damage_bonus = 100
			var victim: Unit = battle.enemy_units[0]
			var firing_cell := _find_firing_cell(battle.line_of_fire, grid, actor, victim)
			_check(firing_cell != Vector2i(-1, -1), "Generated map has no usable firing position")
			if firing_cell != actor.grid_position:
				grid.move_unit(actor, firing_cell)
			for other: Unit in battle.enemy_units:
				if other != victim:
					other.take_damage(other.max_health)
			battle._try_enter_attack_mode()
			_check(victim.grid_position in battle.valid_attack_cells, "Legal target missing from highlights")
			battle._try_attack_cell(victim.grid_position)
			battle._try_end_player_activation()
			_check(battle.turn_controller.active_unit == actor, "End turn accepted during projectile flight")
			while battle.attack_resolver.busy:
				await process_frame
			_check(not battle.turn_controller.battle_running, "Final enemy kill did not end mission")
			_check(victim.current_health == 0 and battle.enemy_intents.is_empty(), "Late attack state after victory")
			var before_salvage: int = manager.salvage
			var before_completed: int = manager.contracts_completed
			battle.battle_hud.result_continue_requested.emit()
			await scene_changed
			_check(manager.salvage == before_salvage + contract.salvage_reward, "Victory salvage changed")
			_check(manager.contracts_completed == before_completed + 1, "Contract completion count changed")
			_check(current_scene.scene_file_path == "res://scenes/run/contract_screen.tscn", "Continue did not return to contract screen")
			current_scene.queue_free()
			await process_frame
	manager.select_contract(original)
	manager.salvage = original_salvage
	manager.contracts_completed = original_completed


func _test_mission_defeat() -> void:
	var manager: Node = root.get_node("RunManager")
	var original: ContractDefinition = manager.get_current_contract()
	for contract: ContractDefinition in manager.get_available_contracts():
		manager.select_contract(contract)
		var battle: Node = contract.battle_scene.instantiate()
		battle.battlefield_seed = 42
		root.add_child(battle)
		var enemy: Unit = battle.enemy_units[0]
		enemy.weapon = enemy.weapon.duplicate()
		enemy.weapon.damage_dice = 0
		enemy.weapon.damage_bonus = 100
		# Control the active actor directly to isolate mission resolution from AI timing.
		battle.turn_controller.active_unit.end_activation()
		battle.turn_controller.active_unit = enemy
		enemy.begin_activation()
		var target_cell: Vector2i
		var objective: ObjectiveStructure
		if contract.mission_type == ContractDefinition.MissionType.SETTLEMENT_DEFENSE:
			objective = battle.objective_structure
			target_cell = objective.grid_position
		else:
			for index: int in range(1, battle.player_units.size()):
				battle.player_units[index].take_damage(100)
			target_cell = battle.player_units[0].grid_position
		var destination := Vector2i(-1, -1)
		for x: int in range(8):
			for y: int in range(8):
				var cell := Vector2i(x, y)
				if battle.grid_controller.is_occupied(cell) and cell != enemy.grid_position:
					continue
				if battle.line_of_fire.can_plan_attack(enemy, cell, target_cell, enemy.weapon, objective):
					destination = cell
		_check(destination != Vector2i(-1, -1), "No mission defeat firing position")
		if destination != enemy.grid_position:
			battle.grid_controller.move_unit(enemy, destination)
		await battle.attack_resolver.attack(enemy, target_cell, objective)
		_check(not battle.turn_controller.battle_running, "Projectile did not trigger mission defeat")
		_check(not battle.attack_resolver.busy, "Resolver remained busy after defeat")
		if objective != null:
			_check(objective.is_destroyed and not battle.grid_controller.static_blockers.has(target_cell), "Generator defeat did not unregister objective")
		battle.free()
	manager.select_contract(original)


func _find_firing_cell(service: LineOfFire, grid: GridController, actor: Unit, target: Unit) -> Vector2i:
	for x: int in range(8):
		for y: int in range(8):
			var cell := Vector2i(x, y)
			if grid.is_occupied(cell) and cell != actor.grid_position:
				continue
			if service.can_plan_attack(actor, cell, target.grid_position, actor.weapon):
				return cell
	return Vector2i(-1, -1)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
