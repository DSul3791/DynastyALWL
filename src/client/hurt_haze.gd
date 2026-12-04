extends Node

# Being hurt shown on screen (R-COMBAT-HIT-FELT, Dave 3 Dec 2026: "the edges of the screen flashed with a little bit of red, maybe like a
# bloody haze" and "the more damage you are the more blood splatter there could be around the edges of your screen and it doesn't go away
# until you're healed up, but it's directly proportional to your health"). Two parts in one full-screen rectangle, no text, nothing new on
# the HUD:
#   - a lasting blood haze at the edges, its reach and strength following the health missing (none at full health, heaviest near 1), so it
#     fades as the player heals: set_health(health, health_max), every frame;
#   - a short red pulse on each blow, stronger on the side it came from: pulse(strength, side); side is the blow's direction on the screen
#     (x right, y down, both -1..1; zero for no side: all round).
# The middle of the screen always stays clear. Hidden (nothing drawn) when there is neither. Cost when shown: one rectangle with a few
# arithmetic operations per pixel and no screen read, fine on the Low tier.

const PULSE_S := 0.45              # how long a pulse takes to fade
const EASE_K := 3.0                # how fast the lasting haze follows the health (1 / time constant, per second)
const HAZE_START := 0.15           # health missing below this share shows no haze (a scratch is not a wound)

const SHADER := """
shader_type canvas_item;
render_mode unshaded;
uniform float haze = 0.0;      // 0 none, 1 near death: the lasting blood at the edges
uniform float pulse = 0.0;     // 0 none, 1 a fresh blow
uniform vec2 side = vec2(0.0); // the blow's side on the screen (x right, y down), zero for all round
uniform float aspect = 1.78;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);   // quintic: no creases at the cell edges
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec2 c = (UV - 0.5) * 2.0;                       // -1..1 across the screen
	float edge = max(abs(c.x), abs(c.y));            // 0 at the middle, 1 at the border
	float round_edge = length(c * vec2(1.0, 0.85)) * 0.72;
	edge = max(edge, round_edge);
	// Three octaves, each turned against the last, so no square cell grid shows through (Lane A, 7a1af501: blocks at h40 and h10).
	vec2 q = UV * vec2(aspect, 1.0) * 6.0;
	float ragged = noise(q) * 0.5;
	q = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * q * 2.1 + vec2(3.7, 1.3);
	ragged += noise(q) * 0.3;
	q = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * q * 2.3 + vec2(-5.1, 2.9);
	ragged += noise(q) * 0.2;
	// The haze creeps in from the border as health falls: a ragged edge, darker towards the outside.
	float reach = mix(0.97, 0.55, haze);
	float h = smoothstep(reach, reach + 0.3, edge + (ragged - 0.5) * 0.22) * haze;
	// The pulse: a soft band at the border, strongest on the blow's side.
	float toward = length(side) > 0.01 ? clamp(dot(normalize(c + vec2(0.0001)), normalize(side)) * 0.5 + 0.5, 0.0, 1.0) : 1.0;
	float p = smoothstep(0.6, 1.05, edge) * pulse * mix(0.25, 1.0, toward * toward);
	float a = clamp(h * 0.8 + p * 0.6, 0.0, 0.88);
	// Blood red, not brown over green grass (Lane A, 7a1af501): a bright red, deepening only a little where it is thickest.
	vec3 red = mix(vec3(0.85, 0.04, 0.03), vec3(0.6, 0.01, 0.01), clamp(h * h, 0.0, 1.0));
	COLOR = vec4(red, a);
}
"""

var haze: float = 0.0              # shown haze, eased
var pulse_left: float = 0.0        # seconds of the current pulse left

var _rect: ColorRect
var _material: ShaderMaterial
var _target: float = 0.0
var _strength: float = 0.0


func setup(layer: CanvasLayer) -> void:
	var shader: Shader = Shader.new()
	shader.code = SHADER
	_material = ShaderMaterial.new()
	_material.shader = shader
	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.material = _material
	_rect.visible = false
	layer.add_child(_rect)


# The haze to show for this health: 0 at full health (and below HAZE_START of it missing), rising to 1 at none left.
static func haze_for(health: float, health_max: float) -> float:
	var missing: float = 1.0 - clampf(health / maxf(health_max, 1.0), 0.0, 1.0)
	return clampf((missing - HAZE_START) / (1.0 - HAZE_START), 0.0, 1.0)


func set_health(health: float, health_max: float) -> void:
	_target = haze_for(health, health_max)


# A blow: strength 0..1 (a nip is faint, a big blow full), side on the screen (Vector2.ZERO: all round).
func pulse(strength: float, side: Vector2 = Vector2.ZERO) -> void:
	_strength = maxf(clampf(strength, 0.0, 1.0), _strength if pulse_left > 0.0 else 0.0)
	pulse_left = PULSE_S

	if _material != null:
		_material.set_shader_parameter("side", side.limit_length(1.0))


func _process(delta: float) -> void:
	haze = lerpf(haze, _target, 1.0 - exp(-EASE_K * delta))
	pulse_left = maxf(pulse_left - delta, 0.0)

	if _rect == null:
		return

	var p: float = _strength * (pulse_left / PULSE_S)
	var on: bool = haze > 0.005 or p > 0.005
	_rect.visible = on

	if on:
		var size: Vector2 = _rect.get_viewport_rect().size
		_material.set_shader_parameter("haze", haze)
		_material.set_shader_parameter("pulse", p)
		_material.set_shader_parameter("aspect", size.x / maxf(size.y, 1.0))
