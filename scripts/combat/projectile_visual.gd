class_name ProjectileVisual
extends Node2D

## Presentation only. Arrival never applies damage.
signal completed(arrived: bool)

const SPEED: float = 320.0
var _start: Vector2
var _end: Vector2
var _duration: float
var _elapsed: float = 0.0
var _done: bool = false


func _ready() -> void:
	set_process(false)


func fly(start: Vector2, end: Vector2) -> void:
	_start = start
	_end = end
	position = start
	_duration = maxf(start.distance_to(end) / SPEED, 0.06)
	z_index = 40
	set_process(true)
	queue_redraw()


func _process(delta: float) -> void:
	_elapsed += delta
	position = _start.lerp(_end, minf(_elapsed / _duration, 1.0))
	if _elapsed >= _duration:
		_finish(true)


func cancel() -> void:
	_finish(false)


func _finish(arrived: bool) -> void:
	if _done:
		return
	_done = true
	set_process(false)
	queue_free()
	completed.emit(arrived)


func _exit_tree() -> void:
	if not _done:
		_done = true
		completed.emit(false)


func _draw() -> void:
	draw_circle(Vector2.ZERO, 2.0, Color("ffe5a1"))
