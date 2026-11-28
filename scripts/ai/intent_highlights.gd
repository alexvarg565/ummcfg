class_name IntentHighlights
extends Node2D


# ==================================================
# VISUAL SETTINGS
# ==================================================

const MOVE_COLOR: Color = Color(
	1.0,
	0.72,
	0.15,
	0.90
)

const ATTACK_COLOR: Color = Color(
	1.0,
	0.30,
	0.12,
	0.95
)

const TARGET_FILL_COLOR: Color = Color(
	1.0,
	0.25,
	0.10,
	0.35
)

const TARGET_BORDER_COLOR: Color = Color(
	1.0,
	0.40,
	0.15,
	0.95
)

const MOVE_LINE_WIDTH: float = 2.0
const ATTACK_LINE_WIDTH: float = 2.0

const ARROW_LENGTH: float = 6.0
const ARROW_WIDTH: float = 3.0


# ==================================================
# INTENT DATA
# ==================================================

var intents: Array[EnemyIntent] = []


# ==================================================
# PUBLIC API
# ==================================================

func show_intents(
	new_intents: Array[EnemyIntent]
) -> void:
	intents = new_intents.duplicate()

	queue_redraw()


func clear() -> void:
	intents.clear()

	queue_redraw()


func refresh() -> void:
	queue_redraw()


# ==================================================
# DRAWING
# ==================================================

func _draw() -> void:
	for intent: EnemyIntent in intents:
		if intent == null:
			continue

		if intent.actor == null:
			continue

		if not intent.actor.is_alive:
			continue

		_draw_intent(
			intent
		)


func _draw_intent(intent: EnemyIntent) -> void:
	_draw_movement_path(intent.actor.grid_position, intent.visible_movement_path)
	if intent.shot_clear:
		var start: Vector2 = _cell_center(intent.attack_origin)
		var end: Vector2 = intent.impact_position
		draw_line(start, end, ATTACK_COLOR, ATTACK_LINE_WIDTH, false)
		_draw_arrowhead(start, end, ATTACK_COLOR, ATTACK_LINE_WIDTH)
		if intent.impact_cell != intent.display_target_cell:
			_draw_target_cell(intent.display_target_cell, false)
		_draw_target_cell(intent.impact_cell)


func _draw_movement_path(
	start_cell: Vector2i,
	path: Array[Vector2i]
) -> void:
	var previous_cell: Vector2i = \
		start_cell

	for next_cell: Vector2i in path:
		_draw_cardinal_segment(
			previous_cell,
			next_cell,
			MOVE_COLOR,
			MOVE_LINE_WIDTH
		)

		previous_cell = next_cell


func _draw_cardinal_segment(
	from_cell: Vector2i,
	to_cell: Vector2i,
	color: Color,
	line_width: float
) -> void:
	if from_cell == to_cell:
		return

	var difference: Vector2i = \
		to_cell - from_cell

	# Stored movement paths should already be
	# cardinal. This protects the renderer from
	# accidentally drawing a diagonal line.
	if (
		difference.x != 0
		and difference.y != 0
	):
		return

	var start_position: Vector2 = \
		_cell_center(
			from_cell
		)

	var end_position: Vector2 = \
		_cell_center(
			to_cell
		)

	draw_line(
		start_position,
		end_position,
		color,
		line_width,
		false
	)

	_draw_arrowhead(
		start_position,
		end_position,
		color,
		line_width
	)


func _draw_arrowhead(
	start_position: Vector2,
	end_position: Vector2,
	color: Color,
	line_width: float
) -> void:
	var segment: Vector2 = \
		end_position - start_position

	if segment.length_squared() <= 0.0:
		return

	var direction: Vector2 = \
		segment.normalized()

	var perpendicular: Vector2 = \
		Vector2(
			-direction.y,
			direction.x
		)

	# Place the arrow inside the tile-to-tile
	# segment rather than directly over the unit.
	var arrow_tip: Vector2 = \
		start_position.lerp(
			end_position,
			0.72
		)

	var arrow_base: Vector2 = \
		arrow_tip - (
			direction * ARROW_LENGTH
		)

	var left_point: Vector2 = \
		arrow_base + (
			perpendicular * ARROW_WIDTH
		)

	var right_point: Vector2 = \
		arrow_base - (
			perpendicular * ARROW_WIDTH
		)

	draw_line(
		arrow_tip,
		left_point,
		color,
		line_width,
		false
	)

	draw_line(
		arrow_tip,
		right_point,
		color,
		line_width,
		false
	)


# ==================================================
# TARGET CELL
# ==================================================

func _draw_target_cell(
	cell: Vector2i, filled: bool = true
) -> void:
	var tile_size: float = \
		float(
			GridController.TILE_SIZE
		)

	var cell_position := Vector2(
		cell.x * tile_size,
		cell.y * tile_size
	)

	var target_rect := Rect2(
		cell_position,
		Vector2(
			tile_size,
			tile_size
		)
	)

	if filled:
		draw_rect(target_rect, TARGET_FILL_COLOR, true)

	draw_rect(
		target_rect,
		TARGET_BORDER_COLOR if filled else Color(1.0, 0.4, 0.15, 0.35),
		false,
		2.0
	)


# ==================================================
# COORDINATE HELPERS
# ==================================================

func _cell_center(
	cell: Vector2i
) -> Vector2:
	var tile_size: float = \
		float(
			GridController.TILE_SIZE
		)

	return Vector2(
		cell.x * tile_size
			+ tile_size / 2.0,

		cell.y * tile_size
			+ tile_size / 2.0
	)
