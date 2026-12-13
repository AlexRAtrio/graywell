extends Node2D
## Night darkness drawn over the whole map: everything is dim blue except
## round pools of light (floodlights, the keeper's lantern, the beacon, muzzle
## flashes, flares). One rectangle and a shader with up to MAX_LIGHTS lights,
## so it costs the same however many raiders there are.

const MAX_LIGHTS := 96

## 0 = full day, 1 = full night.
var amount := 0.0
var size := Vector2.ZERO

var _mat := ShaderMaterial.new()
var _lights := PackedVector4Array()   # x, y (px), radius (px), strength 0..1


func _init() -> void:
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
uniform vec4 lights[%d];
uniform int light_count = 0;
uniform float amount = 0.0;
uniform vec4 night_color : source_color = vec4(0.03, 0.05, 0.10, 1.0);
varying vec2 world;
void vertex() { world = VERTEX; }
void fragment() {
	float lit = 0.0;
	for (int i = 0; i < light_count; i++) {
		vec4 l = lights[i];
		float d = distance(world, l.xy) / l.z;
		// Soft edge: full light in the middle, fading out to the radius.
		lit = max(lit, l.w * (1.0 - smoothstep(0.35, 1.0, d)));
	}
	float dark = amount * 0.86 * (1.0 - lit);
	COLOR = vec4(night_color.rgb, dark);
}
""" % MAX_LIGHTS
	_mat.shader = shader
	material = _mat
	z_index = 5


func begin_frame() -> void:
	_lights.clear()


func add_light(at_px: Vector2, radius_px: float, strength: float = 1.0) -> void:
	if _lights.size() < MAX_LIGHTS:
		_lights.append(Vector4(at_px.x, at_px.y, radius_px, strength))


func end_frame() -> void:
	var padded := _lights.duplicate()
	padded.resize(MAX_LIGHTS)
	_mat.set_shader_parameter("lights", padded)
	_mat.set_shader_parameter("light_count", _lights.size())
	_mat.set_shader_parameter("amount", amount)
	visible = amount > 0.001
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2(-64, -64), size + Vector2(128, 128)), Color.WHITE)
