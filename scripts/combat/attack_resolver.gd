class_name AttackResolver
extends Node

## One shared attack lifecycle for both teams. This service never advances turns.
signal busy_changed(value: bool)
signal unit_displaced(unit: Unit, offset: Vector2i)

# A cancellable presentation wait lives outside the battle subtree. A caller may
# remove the battle when an attack returns; the signal emitter must survive that.
class CompletionGate extends Node:
	signal completed(success: bool)
	var condition: Callable
	var done: bool = false

	func _process(_delta: float) -> void:
		if not condition.is_valid() or condition.call():
			finish(true)

	func finish(success: bool) -> void:
		if done:
			return
		done = true
		set_process(false)
		queue_free()
		completed.emit(success)

var grid: GridController
var line_of_fire: LineOfFire
var turns: TurnController
var displacement: DisplacementSystem
var feedback: CombatFeedback
var effect_layer: Node2D
var busy: bool = false
var _serial: int = 0
var _projectile: ProjectileVisual
var _gate: CompletionGate


func attack(actor: Unit, cell: Vector2i, objective: ObjectiveStructure = null, allow_empty: bool = false) -> bool:
	if busy or not _active_actor(actor) or not actor.can_act():
		return false
	if grid.get_unit_at(actor.grid_position) != actor:
		return false
	var weapon: WeaponDefinition = actor.weapon
	if not line_of_fire.can_attack_from(actor, actor.grid_position, cell, weapon, objective, allow_empty):
		return false
	_serial += 1
	var ticket: int = _serial
	busy = true
	actor.mark_acted()
	busy_changed.emit(true)
	if not _current(ticket, actor):
		_release(ticket)
		return false
	var trace := line_of_fire.trace(actor.grid_position, cell, grid.get_static_blocker_at(cell), actor)
	var visual := ProjectileVisual.new()
	_projectile = visual
	effect_layer.add_child(visual)
	visual.fly(trace.start, trace.end)
	var arrived: bool = await visual.completed
	if not arrived or not _current(ticket, actor):
		# Scene teardown must finish this coroutine before its owner is freed.
		_release(ticket)
		return false
	# Leave the visual's signal stack before damage signals or an awaiting caller
	# can remove the battle scene. The visual itself may already be queued for deletion.
	_projectile = null
	await _wait_for_presentation()
	if not _current(ticket, actor):
		_release(ticket)
		return false
	# Inputs are locked during flight. Recheck anyway: external changes must never
	# turn a stale shot into damage at a different point from the visual impact.
	if not arrived or not line_of_fire.can_attack_from(actor, actor.grid_position, cell, weapon, objective, allow_empty):
		_release(ticket)
		return false
	var current_trace := line_of_fire.trace(actor.grid_position, cell, grid.get_static_blocker_at(cell), actor)
	if current_trace.blocker != trace.blocker or current_trace.start != trace.start or current_trace.end != trace.end:
		_release(ticket)
		return false
	var hit_cell: Vector2i = trace.hit_cell
	var target: Unit = trace.blocker as Unit
	var structure: Node2D = trace.blocker
	if target != null:
		var damage: int = _roll_weapon_damage(weapon)
		target.take_damage(damage)
		if not _current(ticket, actor):
			_release(ticket)
			return true
		feedback.show_damage(hit_cell, damage)
		if target.is_alive and weapon.push_distance > 0:
			var old_cell: Vector2i = target.grid_position
			if displacement.try_push(actor, target, weapon.push_distance):
				unit_displaced.emit(target, target.grid_position - old_cell)
				if _current(ticket, actor) and displacement.is_animating:
					await _wait_for_presentation(func() -> bool: return not displacement.is_animating)
	elif structure == objective and objective != null:
		var damage: int = _roll_weapon_damage(weapon)
		objective.take_damage(damage)
		if _current(ticket, actor):
			feedback.show_damage(hit_cell, damage)
	else:
		feedback.show_miss(cell)
	_release(ticket)
	return true


func cancel() -> void:
	_serial += 1
	# Invalidate before emitting completion: awaiting callers may resume immediately.
	var gate: CompletionGate = _gate
	_gate = null
	if is_instance_valid(gate):
		gate.finish(false)
	var visual: ProjectileVisual = _projectile
	_projectile = null
	if is_instance_valid(visual):
		visual.cancel()
	if busy:
		busy = false
		busy_changed.emit(false)


func _wait_for_presentation(condition: Callable = Callable()) -> bool:
	var gate := CompletionGate.new()
	gate.condition = condition
	_gate = gate
	get_tree().root.add_child(gate)
	var success: bool = await gate.completed
	if _gate == gate:
		_gate = null
	return success


func _release(ticket: int) -> void:
	if ticket != _serial:
		return
	busy = false
	busy_changed.emit(false)


func _active_actor(actor: Unit) -> bool:
	return is_inside_tree() and is_instance_valid(actor) and actor.is_alive and turns.battle_running and turns.is_units_turn(actor)


func _current(ticket: int, actor: Unit) -> bool:
	return ticket == _serial and _active_actor(actor)


func _roll_weapon_damage(weapon: WeaponDefinition) -> int:
	var total: int = weapon.damage_bonus
	for _roll_index: int in range(weapon.damage_dice):
		total += randi_range(1, weapon.damage_sides)
	return total


func _exit_tree() -> void:
	cancel()
