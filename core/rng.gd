class_name Rng
extends RefCounted
## Seeded random numbers for the core. Never use the global randf()/randi() in
## core/: everything random goes through one of these, owned by the GameState.

var _rng := RandomNumberGenerator.new()


func _init(seed_value: int = 0) -> void:
	_rng.seed = seed_value


## Uniform float in [0, 1].
func next_float() -> float:
	return _rng.randf()


## Uniform int in [from, to], both included.
func next_int(from: int, to: int) -> int:
	return _rng.randi_range(from, to)


func chance(probability: float) -> bool:
	return _rng.randf() < probability


## Fisher-Yates shuffle in place.
func shuffle(items: Array) -> void:
	for i: int in range(items.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp: Variant = items[i]
		items[i] = items[j]
		items[j] = tmp


func get_state() -> int:
	return _rng.state


func set_state(value: int) -> void:
	_rng.state = value
