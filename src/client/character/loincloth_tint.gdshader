// The loincloth colour (tester idea QA #55, Dave 8 Dec 2026: approved). Drawn as the grey body material's next pass: where the body's cloth mask is white
// (body_models.gd cloth_mask, tools/character/untint_mask.py) the painted cloth is redrawn in the creator's colour, keeping its painted shading.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;

uniform sampler2D painted : source_color, filter_linear_mipmap;
uniform sampler2D cloth_mask : hint_default_black, filter_linear;
uniform vec3 tint : source_color = vec3(0.8, 0.75, 0.68);
uniform float roughness = 1.0;

const float PAINTED_LUMA = 0.71;      // the cloth's painted brightness (the Meshy bodies' beige undergarments): this brightness shows the tint exactly

void fragment() {
	vec3 c = texture(painted, UV).rgb;
	ALBEDO = clamp(tint * dot(c, vec3(0.299, 0.587, 0.114)) / PAINTED_LUMA, 0.0, 1.0);
	ALPHA = texture(cloth_mask, UV).r;
	ROUGHNESS = roughness;
}
