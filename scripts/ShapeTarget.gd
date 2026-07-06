extends Node2D
class_name ShapeTarget
## ShapeTarget
## The shape the player is trying to carve the wood into this level. Draws an
## outline and scores how closely a given wood polygon matches it (IoU).

@export var shape_type: String = "star" # "star", "circle", "polygon", "heart"
@export var outer_radius: float = 120.0
@export var inner_radius: float = 50.0
@export var spikes: int = 5
@export var sides: int = 3
@export var outline_color: Color = Color(1, 0.85, 0.55, 0.9)
@export var fill_color: Color = Color(1, 0.85, 0.55, 0.08)

var points: PackedVector2Array
var area: float = 0.0

@onready var outline: Line2D = $Outline

func _ready() -> void:
	_rebuild()

## Reconfigures this target from a level definition and rebuilds it.
func configure(config: Dictionary) -> void:
	shape_type = config.get("shape_type", shape_type)
	outer_radius = config.get("outer_radius", outer_radius)
	inner_radius = config.get("inner_radius", inner_radius)
	spikes = config.get("spikes", spikes)
	sides = config.get("sides", sides)
	_rebuild()

func _rebuild() -> void:
	match shape_type:
		"circle":
			points = CarvingShapes.circle_points(Vector2.ZERO, outer_radius, 40)
		"polygon":
			points = CarvingShapes.polygon_points(Vector2.ZERO, outer_radius, sides)
		"heart":
			points = CarvingShapes.heart_points(Vector2.ZERO, outer_radius, 48)
		_:
			points = CarvingShapes.star_points(Vector2.ZERO, outer_radius, inner_radius, spikes)
	area = CarvingShapes.polygon_area(points)

	var closed_points := points.duplicate()
	closed_points.append(points[0])
	if outline:
		outline.points = closed_points
		outline.default_color = outline_color
	queue_redraw()

func _draw() -> void:
	if points.size() >= 3:
		draw_colored_polygon(points, fill_color)

## Intersection-over-union of the wood polygon against this target, 0..100.
## This is the headline "how good is the carving" number.
func score_match(wood_points: PackedVector2Array) -> float:
	if wood_points.size() < 3 or points.size() < 3:
		return 0.0

	var intersection_area := CarvingShapes.total_area(Geometry2D.intersect_polygons(wood_points, points))
	var union_area := CarvingShapes.total_area(Geometry2D.merge_polygons(wood_points, points))

	if union_area <= 0.0:
		return 0.0
	return (intersection_area / union_area) * 100.0

## How much of `test_points` (e.g. wood just removed by a carve) falls inside
## the target shape. Used to penalize quality when a cut eats into wood the
## target still needed.
func overlap_area(test_points: PackedVector2Array) -> float:
	if test_points.size() < 3 or points.size() < 3:
		return 0.0
	return CarvingShapes.total_area(Geometry2D.intersect_polygons(points, test_points))
