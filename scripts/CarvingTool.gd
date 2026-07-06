extends Node2D
class_name CarvingTool
## CarvingTool
## Reads mouse input, draws a cursor preview, and fires carve_requested while
## the mouse is dragged over the wood. Assumes this node shares the same
## position/transform as WoodBlock and ShapeTarget so local coordinates line
## up (see Main.gd). Unlike a fixed tool roster, the active tool's radius
## comes from whichever hand card Main.gd currently has selected -- call
## set_active_radius() any time the selection changes.

signal carve_requested(local_pos: Vector2, radius: float, stroke_dir: Vector2)
## Fired once per new stroke (mouse-down that starts a drag), before that
## stroke's first carve_requested. Main.gd listens to this to spend the
## selected card's remaining uses.
signal stroke_started()

@export var min_stroke_spacing: float = 6.0

## True only when a card is selected and it (and the level) still has cuts
## left. Main.gd keeps this in sync. When false, a new mouse-down starts no
## drag -- but doesn't cut a drag already underway short.
var strokes_available: bool = false
var _active_radius: float = 12.0

var _is_dragging: bool = false
var _last_carve_pos: Vector2 = Vector2.INF

func set_active_radius(radius: float) -> void:
	_active_radius = radius
	queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if not strokes_available:
				_is_dragging = false
				return
			_is_dragging = true
			_last_carve_pos = Vector2.INF
			stroke_started.emit()
			_try_carve(get_local_mouse_position())
		else:
			_is_dragging = false
	elif event is InputEventMouseMotion:
		queue_redraw()
		if _is_dragging:
			_try_carve(get_local_mouse_position())

func _try_carve(local_pos: Vector2) -> void:
	if _last_carve_pos != Vector2.INF and local_pos.distance_to(_last_carve_pos) < min_stroke_spacing:
		return
	var stroke_dir := Vector2.ZERO
	if _last_carve_pos != Vector2.INF:
		stroke_dir = (local_pos - _last_carve_pos).normalized()
	_last_carve_pos = local_pos
	carve_requested.emit(local_pos, _active_radius, stroke_dir)

func _draw() -> void:
	# Red cursor ring once out of strokes/no card selected, same "you're
	# locked out" language as the hand's card-disabled tint.
	var color := Color(1, 1, 1, 0.65) if strokes_available else Color(1, 0.35, 0.35, 0.6)
	draw_arc(get_local_mouse_position(), _active_radius, 0, TAU, 32, color, 1.5)
