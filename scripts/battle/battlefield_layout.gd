class_name BattlefieldLayout
extends RefCounted

## Placement data only. Cells are battlefield-local; no live scene nodes are stored.
enum Pattern { OPEN_CENTER, BROKEN_DIVIDER, SCATTERED_CLUSTERS }

const NO_GENERATOR: Vector2i = Vector2i(-1, -1)

var pattern: Pattern = Pattern.OPEN_CENTER
var random_seed: int = 0
var attempts: int = 0
var used_fallback: bool = false
var obstacles: Dictionary[Vector2i, int] = {}
var player_spawns: Array[Vector2i] = []
var enemy_spawns: Array[Vector2i] = []
var generator_cell: Vector2i = NO_GENERATOR


func pattern_name() -> String:
	return Pattern.keys()[pattern]
