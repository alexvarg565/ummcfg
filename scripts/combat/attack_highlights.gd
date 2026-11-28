class_name AttackHighlights
extends Node2D


const HIGHLIGHT_COLOR := Color(1.0, 0.2, 0.2, 0.35)

var highlighted_cells: Array[Vector2i] = []
var impact_cells: Dictionary[Vector2i, Vector2i] = {}


func show_cells(cells: Array[Vector2i], impacts: Dictionary[Vector2i, Vector2i] = {}) -> void:
	highlighted_cells = cells.duplicate()
	impact_cells = impacts.duplicate()
	queue_redraw()


func clear() -> void:
	highlighted_cells.clear()
	impact_cells.clear()
	queue_redraw()


func _draw() -> void:
	for cell: Vector2i in highlighted_cells:
		var draw_position := Vector2(
			cell.x * GridController.TILE_SIZE,
			cell.y * GridController.TILE_SIZE
		)

		draw_rect(
			Rect2(
				draw_position,
				Vector2(
					GridController.TILE_SIZE,
					GridController.TILE_SIZE
				)
			),
			HIGHLIGHT_COLOR if impact_cells.get(cell, cell) == cell else Color(1.0, 0.2, 0.2, 0.12),
			true
		)
	# A dim aim tile is intercepted. Mark the actual first unit, including allies.
	for aim: Vector2i in impact_cells:
		var impact: Vector2i = impact_cells[aim]
		if impact != aim:
			draw_rect(
				Rect2(Vector2(impact * GridController.TILE_SIZE), Vector2.ONE * GridController.TILE_SIZE),
				Color(1.0, 0.65, 0.1, 0.9), false, 2.0
			)
