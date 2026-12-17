extends Node

# Smoke filling a closed room, seen from inside it (QA #172; the rules in src/shared/room_smoke.gd): a grey haze over the whole screen,
# thicker at the top (smoke gathers under the roof) and as the room fills. set_level(0..1) every frame; the haze eases toward it.
# One full-screen rectangle with a few operations per pixel, no texture, no screen read: fine on the Low tier. Hidden when clear.

const EASE_K := 1.5                # how fast the haze follows the level (1 / time constant, per second)
const MOST := 0.7                  # the haze's strength at a full room: the room stays faintly visible

const SHADER := """
shader_type canvas_item;
render_mode unshaded;
uniform float level = 0.0;      // 0 clear, 1 a full room

void fragment() {
	// Thicker toward the top of the screen (the ceiling) and a little at the edges; waves so it is not a flat sheet.
	float top = mix(1.0, 0.55, UV.y);
	float roll = 0.92 + 0.08 * sin(UV.x * 7.0 + UV.y * 3.0 + TIME * 0.4) * sin(UV.y * 5.0 - TIME * 0.25);
	float a = clamp(level * top * roll, 0.0, 1.0);
	COLOR = vec4(vec3(0.42, 0.41, 0.40), a);
}
"""

var shown: float = 0.0             # the level shown, eased

var _rect: ColorRect
var _material: ShaderMaterial
var _target: float = 0.0


func setup(layer: CanvasLayer) -> void:
	_material = ShaderMaterial.new()
	_material.shader = preload("res://src/client/shader_pool.gd").shared(SHADER)
	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.material = _material
	_rect.visible = false
	layer.add_child(_rect)


func set_level(level: float) -> void:
	_target = clampf(level, 0.0, 1.0)


func _process(delta: float) -> void:
	shown = lerpf(shown, _target, 1.0 - exp(-EASE_K * delta))

	if _rect == null:
		return

	var on: bool = shown > 0.01
	_rect.visible = on

	if on:
		_material.set_shader_parameter("level", shown * MOST)
