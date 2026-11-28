extends SceneTree

var failures: int = 0
var checks: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var grid := GridController.new()
	var service := LineOfFire.new(grid)
	var weapon := WeaponDefinition.new()
	weapon.max_range = 14
	var player := Unit.new()
	var enemy := Unit.new()
	enemy.team = Unit.Team.ENEMY
	var middle := Unit.new()
	grid.add_child(player)
	grid.add_child(enemy)
	grid.add_child(middle)
	grid.register_unit(player, Vector2i(0, 0))
	grid.register_unit(enemy, Vector2i(4, 0))
	grid.register_unit(middle, Vector2i(2, 0))
	_check(service.trace(player.grid_position, enemy.grid_position).blocker == middle, "Intermediate ally did not intercept")
	_check(service.trace(enemy.grid_position, player.grid_position).blocker == middle, "Intermediate hostile did not intercept")
	_check(service.can_attack_from(player, player.grid_position, middle.grid_position, weapon), "Intentional friendly target rejected")
	_check(not service.can_plan_attack(player, player.grid_position, enemy.grid_position, weapon), "Planner deliberately shot through an ally")
	_check(service.can_attack_from(enemy, enemy.grid_position, Vector2i(6, 0), weapon, null, true), "Committed empty shot rejected")
	_check(not service.can_attack_from(player, player.grid_position, Vector2i(6, 0), weapon), "Player empty target accepted")
	grid.unregister_unit(middle)
	for kind: int in BattlefieldObstacle.ObstacleType.values():
		var obstacle := BattlefieldObstacle.new()
		grid.add_child(obstacle)
		obstacle.configure(Vector2i(3, 0), kind)
		grid.register_static_blocker(obstacle, obstacle.grid_position)
		_check(not service.can_attack_from(player, player.grid_position, enemy.grid_position, weapon), "Player shot through terrain")
		_check(not service.can_attack_from(enemy, enemy.grid_position, player.grid_position, weapon), "Enemy shot through terrain")
		var trace := service.trace(player.grid_position, enemy.grid_position)
		_check(trace.end == Vector2(96, 16), "Projectile impact does not match tile boundary")
		grid.unregister_static_blocker(obstacle.grid_position)
		obstacle.free()
	var objective := ObjectiveStructure.new()
	grid.add_child(objective)
	objective.set_grid_position(Vector2i(3, 0))
	grid.register_static_blocker(objective, objective.grid_position)
	_check(service.can_attack_from(enemy, enemy.grid_position, objective.grid_position, weapon, objective), "Defense objective rejected")
	_check(not service.can_attack_from(enemy, enemy.grid_position, objective.grid_position, weapon), "Elimination objective accepted")
	_check(not service.can_attack_from(player, player.grid_position, objective.grid_position, weapon, objective), "Player can attack own generator")
	_check(not service.can_attack_from(player, player.grid_position, enemy.grid_position, weapon), "Shot passed through generator")
	grid.unregister_static_blocker(objective.grid_position)
	weapon.min_range = 2
	weapon.max_range = 4
	_check(not service.in_range(Vector2i.ZERO, Vector2i(1, 0), weapon), "Minimum range ignored")
	_check(service.in_range(Vector2i.ZERO, Vector2i(1, 1), weapon), "Diagonal at minimum rejected")
	_check(service.in_range(Vector2i.ZERO, Vector2i(2, 2), weapon), "Maximum range rejected")
	_check(not service.in_range(Vector2i.ZERO, Vector2i(3, 2), weapon), "Maximum range ignored")
	_check(not service.in_range(Vector2i.ZERO, Vector2i.ZERO, weapon), "Self shot accepted")
	_check(not service.in_range(Vector2i.ZERO, Vector2i(-1, 0), weapon), "Outside grid accepted")
	var blocker := Node2D.new()
	grid.add_child(blocker)
	grid.register_static_blocker(blocker, Vector2i(1, 0))
	_check(not service.trace(Vector2i.ZERO, Vector2i(2, 2)).clear, "Diagonal corner leak")
	_check(service.trace(Vector2i.ZERO, Vector2i(2, 2)).end == Vector2(32, 32), "Corner impact location incorrect")
	grid.unregister_static_blocker(Vector2i(1, 0))
	grid.unregister_unit(middle)
	grid.register_static_blocker(blocker, Vector2i(2, 0))
	_check(not service.trace(Vector2i.ZERO, Vector2i(3, 1)).clear, "Shallow-angle corner leak")
	grid.unregister_static_blocker(Vector2i(2, 0))
	grid.unregister_unit(player)
	grid.unregister_unit(enemy)
	grid.register_static_blocker(blocker, Vector2i(3, 3))
	for x: int in range(8):
		for y: int in range(8):
			for tx: int in range(8):
				for ty: int in range(8):
					var first := Vector2i(x, y)
					var second := Vector2i(tx, ty)
					_check(service.trace(first, second).clear == service.trace(second, first).clear, "Asymmetric collision")
	grid.unregister_static_blocker(Vector2i(3, 3))
	grid.register_unit(player, Vector2i.ZERO)
	grid.register_unit(enemy, Vector2i(2, 2))
	var corner_unit := Unit.new()
	grid.add_child(corner_unit)
	grid.register_unit(corner_unit, Vector2i(0, 1))
	grid.register_unit(middle, Vector2i(1, 0))
	_check(service.trace(Vector2i.ZERO, Vector2i(2, 2)).blocker == middle, "Simultaneous unit contacts did not use stable row/column order")
	middle.is_alive = false
	_check(service.trace(Vector2i.ZERO, Vector2i(2, 2)).blocker == corner_unit, "Dead unit intercepted projectile")
	corner_unit.is_alive = false
	_check(service.trace(Vector2i.ZERO, Vector2i(2, 2)).blocker == enemy, "Shot did not pass dead units")
	grid.unregister_unit(corner_unit)
	grid.register_static_blocker(blocker, Vector2i(0, 1))
	middle.is_alive = true
	var corner_trace := service.trace(Vector2i.ZERO, Vector2i(2, 2))
	_check(corner_trace.blocker == blocker and not corner_trace.clear, "Unit contact overrode simultaneous terrain corner blocking")
	grid.free()
	print("LineOfFire: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
