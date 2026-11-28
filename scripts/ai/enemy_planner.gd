class_name EnemyPlanner
extends RefCounted

const OBJECTIVE_TARGET_PRIORITY_BONUS: int = 2
var grid: GridController
var line_of_fire: LineOfFire


func _init(battle_grid: GridController, shots: LineOfFire) -> void:
	grid = battle_grid
	line_of_fire = shots


func plan(enemy: Unit, players: Array[Unit], objective: ObjectiveStructure = null) -> EnemyIntent:
	var intent := EnemyIntent.new(enemy, enemy.grid_position, enemy.weapon)
	intent.action = EnemyIntent.Action.WAIT
	if enemy.weapon == null or not enemy.is_alive:
		return intent
	var targets: Array[Vector2i] = []
	for player: Unit in players:
		if player.is_alive:
			targets.append(player.grid_position)
	if objective != null and not objective.is_destroyed:
		# The previous planner preferred the generator on equal adjusted scores.
		targets.push_front(objective.grid_position)
	var reachable: Array[Vector2i] = grid.get_reachable_cells(enemy.grid_position, enemy.movement_range)
	reachable.append(enemy.grid_position)
	var best_attack: Dictionary = {}
	var best_approach: Dictionary = {}
	# Stable cell and target ordering gives deterministic tie-breaking without RNG.
	for y: int in range(GridController.GRID_HEIGHT):
		for x: int in range(GridController.GRID_WIDTH):
			var cell := Vector2i(x, y)
			if cell != enemy.grid_position and grid.is_occupied(cell):
				continue
			var legal_targets: Array[Vector2i] = []
			for target: Vector2i in targets:
				if line_of_fire.can_plan_attack(enemy, cell, target, enemy.weapon, objective):
					legal_targets.append(target)
			if legal_targets.is_empty():
				continue
			var path: Array[Vector2i] = []
			if cell != enemy.grid_position:
				path = grid.get_shortest_path(enemy.grid_position, cell)
				if path.is_empty():
					continue
			for target: Vector2i in legal_targets:
				var bonus: int = OBJECTIVE_TARGET_PRIORITY_BONUS if objective != null and target == objective.grid_position else 0
				var priority: int = _distance(enemy.grid_position, target) - bonus
				if cell in reachable:
					if _better(best_attack, priority, path.size()):
						best_attack = {"priority": priority, "cost": path.size(), "path": path, "target": target}
				elif enemy.movement_range > 0:
					# Route to an actual firing cell, not just closer Manhattan distance.
					# The first step may legitimately go away from the target.
					if _better(best_approach, path.size() - bonus, priority):
						best_approach = {"priority": path.size() - bonus, "cost": priority, "path": path, "target": target}
	if not best_attack.is_empty():
		intent.action = EnemyIntent.Action.ATTACK
		intent.target_cell = best_attack.target
		intent.set_movement_path(best_attack.path)
	elif not best_approach.is_empty():
		intent.action = EnemyIntent.Action.MOVE
		intent.target_cell = best_approach.target
		var prefix: Array[Vector2i] = []
		prefix.assign(best_approach.path.slice(0, enemy.movement_range))
		intent.set_movement_path(prefix)
	refresh(intent, objective)
	return intent


func refresh(intent: EnemyIntent, objective: ObjectiveStructure = null) -> void:
	# Forecast only the still-legal prefix. Execution uses these same grid rules.
	intent.visible_movement_path.clear()
	var origin: Vector2i = intent.actor.grid_position
	for cell: Vector2i in intent.remaining_movement_path():
		if not grid.is_inside_grid(cell) or grid.is_occupied(cell) or _distance(origin, cell) != 1:
			break
		intent.visible_movement_path.append(cell)
		origin = cell
	intent.attack_origin = origin
	intent.display_target_cell = intent.target_cell
	intent.shot_clear = intent.action == EnemyIntent.Action.ATTACK and line_of_fire.can_attack_from(
		intent.actor, origin, intent.display_target_cell, intent.weapon, objective, true
	)
	var impact := line_of_fire.trace(origin, intent.target_cell, objective, intent.actor)
	intent.impact_position = impact.end
	intent.impact_cell = impact.hit_cell


func _better(current: Dictionary, priority: int, cost: int) -> bool:
	return current.is_empty() or priority < current.priority or (priority == current.priority and cost < current.cost)


func _distance(first: Vector2i, second: Vector2i) -> int:
	return absi(first.x - second.x) + absi(first.y - second.y)
