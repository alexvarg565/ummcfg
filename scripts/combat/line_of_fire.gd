class_name LineOfFire
extends RefCounted

## Shared first-impact collision. Living units and terrain fill their grid tile.
class Trace extends RefCounted:
	# A legal first impact (unit, miss, or permitted objective), not a guarantee
	# that the aimed-at unit is reached. Planning checks blocker identity as well.
	var clear: bool = true
	var start: Vector2
	var end: Vector2
	var hit_cell: Vector2i
	# The first collision, including units; null means the aim tile was empty.
	var blocker: Node2D

var grid: GridController


func _init(battle_grid: GridController) -> void:
	grid = battle_grid


func in_range(origin: Vector2i, target: Vector2i, weapon: WeaponDefinition) -> bool:
	if weapon == null or origin == target:
		return false
	if not grid.is_inside_grid(origin) or not grid.is_inside_grid(target):
		return false
	var distance: int = absi(origin.x - target.x) + absi(origin.y - target.y)
	return distance >= weapon.min_range and distance <= weapon.max_range


func can_attack_from(
	actor: Unit, origin: Vector2i, target: Vector2i, weapon: WeaponDefinition,
	objective: ObjectiveStructure = null, allow_empty: bool = false
) -> bool:
	if not is_instance_valid(actor) or not actor.is_alive or not in_range(origin, target, weapon):
		return false
	var unit: Unit = grid.get_unit_at(target)
	var endpoint: Node2D = grid.get_static_blocker_at(target)
	if unit != null:
		if not unit.is_alive:
			return false
	elif endpoint != null:
		if endpoint != objective or not actor.is_enemy_unit():
			return false
		if objective == null or objective.is_destroyed:
			return false
	elif not allow_empty:
		return false
	return trace(origin, target, endpoint, actor).clear


func can_plan_attack(
	actor: Unit, origin: Vector2i, target: Vector2i, weapon: WeaponDefinition,
	objective: ObjectiveStructure = null
) -> bool:
	# Planning requires the intended hostile/objective to be the first impact.
	# Execution deliberately does not repeat this allegiance check: a later ally
	# entering a committed firing line must be able to take friendly fire.
	if not can_attack_from(actor, origin, target, weapon, objective):
		return false
	var unit: Unit = grid.get_unit_at(target)
	if unit != null and unit.team == actor.team:
		return false
	var expected: Node2D = unit if unit != null else grid.get_static_blocker_at(target)
	return trace(origin, target, objective, actor).blocker == expected


func trace(origin: Vector2i, target: Vector2i, permitted_endpoint: Node2D = null, ignored_unit: Unit = null) -> Trace:
	var result := Trace.new()
	result.start = grid.grid_to_world_center(origin)
	result.end = grid.grid_to_world_center(target)
	result.hit_cell = target
	if not grid.is_inside_grid(origin) or not grid.is_inside_grid(target) or origin == target:
		result.clear = false
		result.end = result.start
		return result
	var first_fraction: float = 1.0
	var full_end: Vector2 = result.end
	# Terrain is tested first and wins simultaneous corner contacts with a unit.
	for cell: Vector2i in grid.static_blockers:
		var blocker: Node2D = grid.get_static_blocker_at(cell)
		var fraction: float = _entry_fraction(result.start, full_end, grid.grid_to_world(cell))
		if fraction >= 0.0 and (fraction < first_fraction or (is_equal_approx(fraction, first_fraction) and result.blocker == permitted_endpoint)):
			first_fraction = fraction
			result.blocker = blocker
			result.hit_cell = cell
	var shooter: Unit = ignored_unit if ignored_unit != null else grid.get_unit_at(origin)
	var cells: Array = grid.occupied_tiles.keys()
	cells.sort_custom(func(first: Vector2i, second: Vector2i) -> bool:
		return first.y < second.y or (first.y == second.y and first.x < second.x)
	)
	for cell: Vector2i in cells:
		var unit: Unit = grid.get_unit_at(cell)
		if not is_instance_valid(unit) or not unit.is_alive or unit == shooter:
			continue
		var fraction: float = _entry_fraction(result.start, full_end, grid.grid_to_world(cell))
		if fraction >= 0.0 and fraction < first_fraction and not is_equal_approx(fraction, first_fraction):
			first_fraction = fraction
			result.blocker = unit
			result.hit_cell = cell
	if result.blocker != null:
		result.end = result.start.lerp(full_end, first_fraction)
		result.clear = result.blocker is Unit or (result.blocker == permitted_endpoint and result.hit_cell == target)
	return result


func _entry_fraction(start: Vector2, end: Vector2, tile_origin: Vector2) -> float:
	# Segment versus CLOSED tile square. Inclusive slab boundaries make exact
	# corner touches block in both directions, including non-45-degree shots.
	var delta: Vector2 = end - start
	var entry: float = 0.0
	var leave: float = 1.0
	for axis: int in range(2):
		var low: float = tile_origin[axis]
		var high: float = low + GridController.TILE_SIZE
		if is_zero_approx(delta[axis]):
			if start[axis] < low or start[axis] > high:
				return -1.0
		else:
			var first: float = (low - start[axis]) / delta[axis]
			var last: float = (high - start[axis]) / delta[axis]
			entry = maxf(entry, minf(first, last))
			leave = minf(leave, maxf(first, last))
			if entry > leave:
				return -1.0
	return entry
