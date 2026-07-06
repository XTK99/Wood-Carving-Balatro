extends Node2D
class_name WoodBlock
## WoodBlock
## The carvable material: a polygon that starts as a circle and gets chunks
## subtracted from it as the player carves. Tracks "knots" -- small hidden
## flaws scattered in the wood each level that cost Quality if carved
## through, independent of how well the overall shape matches. Also tracks
## remaining Weight (how much of the block's original mass is left).

signal carved(removed_points: PackedVector2Array, removed_area: float)
signal knot_hit(knot_radius: float)
## Fired when a carve happens far enough against the grain to visibly tear.
## Purely a feedback signal -- the actual Quality/Match cost falls out for
## free from carve() enlarging the cut radius when a stroke fights the grain.
signal grain_splinter(alignment: float)

## Extra clearance (beyond its own radius) a knot must keep from the target
## shape's edge, so there's always a valid path to carve flush to an edge
## without touching a knot.
const KNOT_EDGE_MARGIN: float = 24.0

## A stroke carving parallel to the grain gets no radius bonus; one carving
## straight across it gets up to this much extra radius, so the cut tears
## out more than the tool's own footprint.
const GRAIN_MAX_RADIUS_BONUS: float = 0.6
## Above this alignment score (0=with the grain, 1=dead across it) a carve
## counts as an actual "splinter" for feedback purposes.
const GRAIN_SPLINTER_THRESHOLD: float = 0.55
const GRAIN_LINE_SPACING: float = 16.0
const GRAIN_LINE_ALPHA: float = 0.16

@export var start_radius: float = 160.0
@export var start_segments: int = 48
@export var wood_color: Color = Color(0.62, 0.42, 0.22)
@export var knot_color: Color = Color(0.16, 0.1, 0.05, 0.95)
@export var knot_hit_color: Color = Color(0.16, 0.1, 0.05, 0.25)

var polygon: PackedVector2Array
var initial_area: float = 0.0
var knots: Array[Dictionary] = []
## Direction the wood's fibers run this level, in radians. Treated as a line
## (mod PI). Randomized fresh each level in configure().
var grain_angle: float = 0.0

## Wood quality traits for this level's block -- rolled per level so runs
## feel varied without a full species system. 1.0 on both is neutral.
var grain_strength_mult: float = 1.0
var toughness_mult: float = 1.0

## Total area actually removed by the most recent carve() call. The host
## reads this right after calling carve() to drain the active card's uses.
var last_removed_area: float = 0.0

func _ready() -> void:
	_rebuild()

## Resets this block to a fresh, uncarved circle and clears knots -- used at
## the start of each level. `wood_radius` comes from the level config.
## Call generate_knots() afterwards (it needs the level's ShapeTarget).
func configure(config: Dictionary) -> void:
	start_radius = config.get("wood_radius", start_radius)
	grain_strength_mult = config.get("grain_strength", 1.0)
	toughness_mult = config.get("toughness", 1.0)
	knots.clear()
	grain_angle = randf() * PI
	_rebuild()

## Scatters `count` knots inside the wood but outside `shape_target`'s
## polygon, so avoiding them takes deliberate, careful cuts.
func generate_knots(shape_target: ShapeTarget, count: int) -> void:
	knots.clear()
	var attempts_per_knot := 80
	for i in range(count):
		for attempt in range(attempts_per_knot):
			var candidate := _random_point_in_wood()
			var radius := randf_range(7.0, 12.0)
			if Geometry2D.is_point_in_polygon(candidate, shape_target.points):
				continue
			if CarvingShapes.distance_to_polygon_edge(candidate, shape_target.points) < radius + KNOT_EDGE_MARGIN:
				continue
			knots.append({"position": candidate, "radius": radius, "hit": false})
			break
	queue_redraw()

func current_area() -> float:
	return CarvingShapes.polygon_area(polygon)

func remaining_weight_percent() -> float:
	if initial_area <= 0.0:
		return 0.0
	return (current_area() / initial_area) * 100.0

## Removes a circular chunk of wood centered at a point in this node's local
## space. Returns the polygon of the material actually removed (the largest
## piece, if the cut produced several), or an empty array if the carve missed
## the wood entirely. Also checks the cut against any un-hit knots.
func carve(local_pos: Vector2, radius: float, stroke_dir: Vector2 = Vector2.ZERO) -> PackedVector2Array:
	if polygon.size() < 3:
		return PackedVector2Array()

	var alignment := _grain_alignment(stroke_dir)
	var grain_bonus := alignment * GRAIN_MAX_RADIUS_BONUS * grain_strength_mult
	var effective_radius: float = (radius * (1.0 + grain_bonus)) / max(toughness_mult, 0.1)

	var tool_shape := CarvingShapes.circle_points(local_pos, effective_radius, 24)
	var removed_pieces := Geometry2D.intersect_polygons(polygon, tool_shape)
	var remaining_pieces := Geometry2D.clip_polygons(polygon, tool_shape)

	# Keep only the largest remaining chunk; smaller offcuts are discarded.
	polygon = CarvingShapes.largest_piece(remaining_pieces)

	for knot in knots:
		if knot["hit"]:
			continue
		if local_pos.distance_to(knot["position"]) <= effective_radius + float(knot["radius"]):
			knot["hit"] = true
			knot_hit.emit(knot["radius"])

	queue_redraw()

	var removed_points := CarvingShapes.largest_piece(removed_pieces)
	var removed_area := CarvingShapes.total_area(removed_pieces)
	last_removed_area = removed_area
	if removed_area > 0.0:
		carved.emit(removed_points, removed_area)
		var effective_threshold: float = clamp(GRAIN_SPLINTER_THRESHOLD / max(grain_strength_mult, 0.1), 0.15, 0.95)
		if alignment >= effective_threshold:
			grain_splinter.emit(alignment)

	return removed_points

## 0.0 (stroke runs parallel to the grain) to 1.0 (perpendicular to it).
func _grain_alignment(stroke_dir: Vector2) -> float:
	if stroke_dir == Vector2.ZERO:
		return 0.0
	var stroke_angle := stroke_dir.angle()
	var diff := fmod(abs(stroke_angle - grain_angle), PI)
	if diff > PI / 2.0:
		diff = PI - diff
	return diff / (PI / 2.0)

func _random_point_in_wood() -> Vector2:
	var angle := randf() * TAU
	var r := sqrt(randf()) * start_radius * 0.85
	return Vector2(cos(angle), sin(angle)) * r

func _rebuild() -> void:
	polygon = CarvingShapes.circle_points(Vector2.ZERO, start_radius, start_segments)
	initial_area = CarvingShapes.polygon_area(polygon)
	queue_redraw()

func _draw() -> void:
	if polygon.size() >= 3:
		draw_colored_polygon(polygon, wood_color)
		_draw_grain()
	for knot in knots:
		var color: Color = knot_hit_color if knot["hit"] else knot_color
		draw_circle(knot["position"], knot["radius"], color)

## Subtle parallel stripes along grain_angle, clipped to the current
## (possibly carved-down, possibly concave) wood polygon.
func _draw_grain() -> void:
	var grain_dir := Vector2.RIGHT.rotated(grain_angle)
	var perp := grain_dir.orthogonal()
	var half_span := start_radius * 1.5
	var line_half_length := start_radius * 2.0
	var color := wood_color.darkened(0.3)
	color.a = GRAIN_LINE_ALPHA

	var offset := -half_span
	while offset <= half_span:
		var center := perp * offset
		var line := PackedVector2Array([
			center - grain_dir * line_half_length,
			center + grain_dir * line_half_length,
		])
		var segments := Geometry2D.intersect_polyline_with_polygon(line, polygon)
		for segment in segments:
			if segment.size() >= 2:
				draw_polyline(segment, color, 1.0)
		offset += GRAIN_LINE_SPACING
