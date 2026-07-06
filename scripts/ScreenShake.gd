extends Camera2D
class_name ScreenShake
## ScreenShake
## Trauma-based screen shake (Squirrel Eiserloh's pattern): call add_trauma()
## with a 0..1 amount and the camera jitters for a moment, then settles.
## Shake magnitude scales with trauma^2 so small knocks stay subtle and only
## big hits really rattle the view.

@export var max_offset: Vector2 = Vector2(14, 10)
@export var max_rotation: float = 0.04
@export var decay_per_second: float = 2.2

var trauma: float = 0.0

func add_trauma(amount: float) -> void:
	trauma = clamp(trauma + amount, 0.0, 1.0)

func _process(delta: float) -> void:
	if trauma <= 0.0:
		if offset != Vector2.ZERO or rotation != 0.0:
			offset = Vector2.ZERO
			rotation = 0.0
		return

	var shake := trauma * trauma
	offset = Vector2(
		max_offset.x * shake * randf_range(-1.0, 1.0),
		max_offset.y * shake * randf_range(-1.0, 1.0)
	)
	rotation = max_rotation * shake * randf_range(-1.0, 1.0)
	trauma = max(0.0, trauma - decay_per_second * delta)
