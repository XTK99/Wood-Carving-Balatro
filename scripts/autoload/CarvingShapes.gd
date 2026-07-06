extends Node
## CarvingShapes
## Autoload singleton. Procedural point generators for wood blocks and target
## shapes, plus shared polygon math used by WoodBlock/ShapeTarget.

func star_points(center: Vector2, outer_radius: float, inner_radius: float, spikes: int = 5) -> PackedVector2Array:
	var points := PackedVector2Array()
	var total_points := spikes * 2
	var angle_step := TAU / total_points
	var start_angle := -PI / 2.0 # point straight up
	for i in range(total_points):
		var radius := outer_radius if i % 2 == 0 else inner_radius
		var angle := start_angle + i * angle_step
		points.append(center + Vector2(cos(angle), sin(angle)) * radius)
	return points

func circle_points(center: Vector2, radius: float, segments: int = 40) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(segments):
		var angle := TAU * i / segments
		points.append(center + Vector2(cos(angle), sin(angle)) * radius)
	return points

## Regular n-gon (triangle/square/pentagon/hexagon/etc), point straight up like star_points.
func polygon_points(center: Vector2, radius: float, sides: int) -> PackedVector2Array:
	var points := PackedVector2Array()
	var start_angle := -PI / 2.0
	var angle_step := TAU / sides
	for i in range(sides):
		var angle := start_angle + i * angle_step
		points.append(center + Vector2(cos(angle), sin(angle)) * radius)
	return points

## Simple two-lobe heart silhouette, traced as a single closed polygon.
func heart_points(center: Vector2, radius: float, segments: int = 48) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(segments):
		var t := TAU * i / segments
		var x := 16.0 * pow(sin(t), 3)
		var y := -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
		points.append(center + Vector2(x, y) * (radius / 16.0))
	return points

## Shoelace formula. Returns an unsigned (always positive) area.
func polygon_area(points: PackedVector2Array) -> float:
	var n := points.size()
	if n < 3:
		return 0.0
	var area := 0.0
	for i in range(n):
		var p1 := points[i]
		var p2 := points[(i + 1) % n]
		area += p1.x * p2.y - p2.x * p1.y
	return abs(area) * 0.5

## Sums polygon_area() over an array of polygons, e.g. results returned by
## Geometry2D.intersect_polygons()/clip_polygons(), which can be disjoint.
func total_area(polygons: Array) -> float:
	var total := 0.0
	for piece in polygons:
		total += polygon_area(piece)
	return total

## Returns the largest polygon (by area) from an array of polygons, or an
## empty PackedVector2Array if the array is empty.
func largest_piece(polygons: Array) -> PackedVector2Array:
	if polygons.is_empty():
		return PackedVector2Array()
	var largest: PackedVector2Array = polygons[0]
	var largest_area := polygon_area(largest)
	for piece in polygons:
		var area := polygon_area(piece)
		if area > largest_area:
			largest = piece
			largest_area = area
	return largest

## Shortest distance from `point` to the boundary of the closed polygon
## `points` (its nearest edge, not just its nearest vertex).
func distance_to_polygon_edge(point: Vector2, points: PackedVector2Array) -> float:
	var n := points.size()
	if n < 2:
		return INF
	var min_dist := INF
	for i in range(n):
		var a := points[i]
		var b := points[(i + 1) % n]
		var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
		min_dist = min(min_dist, point.distance_to(closest))
	return min_dist
