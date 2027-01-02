extends Node3D

# Draws trees and plants (plan step 15) from chunk item lists, wherever they
# come from: the flora placer directly (terrain preview) or the server
# (terrain client).
#
# Each chunk is drawn at a level set by its distance from the player: trees
# out to view_m.tree, shrubs to view_m.shrub, small plants to view_m.plant
# (tile_rules.json "runtime_flora"). One MultiMesh per species and part of
# the chunk (256 m for trees, 128 m for shrubs and plants), so whole groups
# are culled cheaply. Trees and shrubs within collision_m get trunk
# colliders so the player cannot walk through them.
#
# Each chunk also carries its rivers and lakes (WaterGrid levels), drawn as
# flat water out to tree view distance.
#
# Meshes are simple stand-ins built from the species table (trunk, crown
# shape and color) until real models exist.

const WaterGridScript := preload("res://src/worldgen/runtime/water_grid.gd")
const TreeBuilder := preload("res://src/flora/tree_builder.gd")
const ShaderPool := preload("res://src/client/shader_pool.gd")
const TreeImpostor := preload("res://src/flora/tree_impostor.gd")
const WaterFallsScript := preload("res://src/worldgen/runtime/water_falls.gd")
const WaterMaterial := preload("res://src/client/water_material.gd")
const LiquidSurface := preload("res://src/water2/liquid_surface.gd")
const PlacerScript := preload("res://src/worldgen/runtime/flora_placer.gd")
const TreeTrunks := preload("res://src/flora/tree_trunks.gd")
const GatherRules := preload("res://src/shared/gather_rules.gd")
const CoverScript := preload("res://src/shared/cover.gd")
const DayCycleScript := preload("res://src/client/day_cycle.gd")
const IceScript := preload("res://src/shared/ice.gd")
const Probe := preload("res://src/debug/frame_probe.gd")
const FILTER_CELL_M := 8.0   # cell of the obstacle grid _filter_cleared looks plants up in
const KIND_TREE := 0
const KIND_SHRUB := 1
const KIND_PLANT := 2
const AUTUMN: Array[Color] = [
	Color(0.80, 0.66, 0.24), Color(0.76, 0.54, 0.20), Color(0.78, 0.43, 0.18), Color(0.70, 0.31, 0.16),
	Color(0.60, 0.22, 0.16), Color(0.46, 0.17, 0.14), Color(0.66, 0.48, 0.22),
	# The bright ones: lemon yellow, burning orange, flame and scarlet red.
	Color(0.98, 0.82, 0.10), Color(1.00, 0.72, 0.08), Color(1.00, 0.46, 0.04), Color(0.96, 0.30, 0.04),
	Color(0.92, 0.12, 0.06), Color(0.82, 0.07, 0.09), Color(0.98, 0.78, 0.12), Color(1.00, 0.40, 0.06)
]

const FOLIAGE_SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;
uniform sampler2D leaves : source_color, filter_linear_mipmap_anisotropic, repeat_disable;   // anisotropic: a card seen edge-on stays sharp with mipmaps (W5 round 2 pictures: blurred)
uniform float sway = 0.012;
// Sway by wind (FloraView.set_wind): until its first call the old two sines.
uniform bool wind_on = false;
uniform float wind_k = 1.0;        // sway scale from the wind speed, k(u) = smoothstep(1.5, 3, u) * (u / 12)^2
uniform float wind_flutter = 1.0;  // leaf flutter scale, 0.1 + 0.9 * smoothstep(2, 8, u)
uniform vec2 wind_to = vec2(0.0);  // where the wind blows toward (x, z), unit length
uniform float flutter = 0.06;
// Leaves are not opaque: about 40% of the sunlight comes through, so a crown
// glows when the sun is behind it (owner, 2026-10-18: autumn leaves shine).
uniform float backlight = 0.4;      // 0.3 to 0.4 (Kathleen 3 Nov, Art_Direction.md: crowns read near-black at noon; more sun through the leaves)
// Leaves that glow (the witness tree): only the veins (R-FLORA-WITNESS-GLOW; Dave's picture,
// art/references/witness_tree_dave_2026-11-25.jpg: near-black leaves at night, each with a midrib and side veins
// glowing bright violet, almost white at the centre of each line). veins is the glow mask painted with the leaf
// texture (leaf_witness_veins.png: 1 at the centre of a vein line, 0 on the blade); EMISSION = the mask x the colour
// (glow, turning to glow_core on the line centres) x glow_energy x the instance custom alpha (how strongly this tree
// glows; young ones weakly). glow_energy is 0 for every other species (no glow, no texture read) and follows the
// daylight for the witness (set_day_sky: barely seen by day, full at night).
uniform sampler2D veins : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform vec3 glow : source_color = vec3(0.0);
uniform vec3 glow_core : source_color = vec3(0.0);
uniform float glow_energy = 0.0;
uniform float core_boost = 1.0;     // how much brighter the line centres glow than the violet round them
// Snow lying on the crown (art_weather_light.md 8.2.2), 0 none .. 1 full: the ground's snow memory (weather_look.gd, set_snow).
uniform float snow = 0.0;
// Leaf relief (W5, WORLD_LOOKS_PLAN.md 4.3): the card's normal map (<card>_normal.png) tilts the crown's soft normal by each leaf's veins and edges.
// bump 0 (Low, or a card with no normal map) reads no texture. The tangent frame comes from the screen slopes: the cards carry no tangents.
uniform sampler2D leaf_normal : hint_normal, filter_linear_mipmap, repeat_disable;
uniform float bump = 0.0;
// Full cards at a distance (W5 Ultra cost): the 512 px photo cards have mipmaps, so a far card reads a small level, not scattered texels of the
// full picture. A mip level averages the leaf edges to part cover, so a plain alpha cut would thin the far crowns: mip_keep raises the alpha by
// this much a level (the card's own level from the UV slopes), so a crown keeps its cover at every distance. 0 for cards with no mipmaps.
uniform float mip_keep = 0.0;
const float RELIEF_FAR = 20.0;   // no leaf relief past this (metres): a vein is under a pixel there. Was 45 (W5 Ultra cost, Lane A 8963dc0b); a 5 cm leaf is about 3 px at 20 m on 1080p
varying vec3 tint;
varying float glow_amount;
varying vec3 view_normal;
varying float crown_up;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float bend = max(VERTEX.y, 0.0) * sway;
	if (wind_on) {
		// Sway by wind (docs/design/trees_weather_design.md part A): one 0.26 Hz sway under a slow gust swell, about a crown bent downwind by half the sway.
		float swell = 0.6 + 0.4 * sin(TIME * 0.38 + wp.x * 0.013 + wp.z * 0.017);
		float swing = swell * sin(TIME * 1.63 + wp.x * 0.05 + wp.z * 0.04);
		vec2 push = wind_to * (0.5 + swing) + vec2(-wind_to.y, wind_to.x) * 0.25 * swing;
		VERTEX.xz += push * bend * wind_k;
	} else {
		float gust = sin(TIME * 0.9 + wp.x * 0.05 + wp.z * 0.04) + 0.4 * sin(TIME * 1.9 + wp.x * 0.11 + wp.z * 0.09);
		VERTEX.x += gust * bend;
		VERTEX.z += gust * bend * 0.6;
	}
	crown_up = normalize(MODEL_NORMAL_MATRIX * NORMAL).y;
	VERTEX += vec3(sin(TIME * 3.7 + wp.x * 1.7 + VERTEX.y), 0.0, cos(TIME * 3.1 + wp.z * 1.3 + VERTEX.y)) * flutter * wind_flutter * COLOR.a;
	tint = INSTANCE_CUSTOM.rgb;
	glow_amount = INSTANCE_CUSTOM.a;
	view_normal = normalize((MODELVIEW_NORMAL_MATRIX * NORMAL));
}

// A normal-mapped normal without mesh tangents (W5): the tangent frame from the screen slopes of the view position and the UV.
// m is the map's red and green (OpenGL: green up the picture, against v); the blue is rebuilt.
// The slopes come in from outside the distance test (a derivative inside a branch that differs between pixels is undefined).
vec3 relief_d(vec3 n, vec3 dp1, vec3 dp2, vec2 duv1, vec2 duv2, vec2 m, float depth) {
	vec3 p2 = cross(dp2, n);
	vec3 p1 = cross(n, dp1);
	float s = sign(dot(dp1, p2));   // screen y runs down in Godot 4: without this the frame flips and ridges read as dents (review of #3237)
	vec3 t = (p2 * duv1.x + p1 * duv2.x) * s;
	vec3 b = (p2 * duv1.y + p1 * duv2.y) * s;
	float k = inversesqrt(max(max(dot(t, t), dot(b, b)), 1e-24));   // t is tiny (metres x UV per pixel): a 1e-12 floor halved the relief up close
	vec2 xy = (m * 2.0 - 1.0) * depth;
	return normalize(t * k * xy.x - b * k * xy.y + n * sqrt(max(1.0 - dot(m * 2.0 - 1.0, m * 2.0 - 1.0), 0.0)));
}

void fragment() {
	vec4 t = texture(leaves, UV);
	// Light every card the same from both sides, using the crown's soft normals. The relief takes screen slopes, so it comes before the discard.
	vec3 n = view_normal;
	// W5 Ultra cost (Lane A 8963dc0b, +2.7 ms p99): the slopes are taken only for the W5 cards (mip_keep or bump above 0). Both are uniforms, so
	// the test is the same for every pixel of a draw and the slopes stay defined. The older cards (most of the forest) pay nothing.
	if (mip_keep > 0.0 || bump > 0.0) {
		vec2 duv1 = dFdx(UV);
		vec2 duv2 = dFdy(UV);
		if (mip_keep > 0.0) {
			vec2 size = vec2(textureSize(leaves, 0));
			float dx = dot(duv1 * size, duv1 * size);
			float dy = dot(duv2 * size, duv2 * size);
			float level = 0.5 * log2(max(max(min(dx, dy), max(dx, dy) / 16.0), 1.0));   // the level a 4x anisotropic read takes (Godot default level): the short slope, or the long one over 4
			t.a *= 1.0 + level * mip_keep;
		}
		// The map read and the tilt stop past RELIEF_FAR, faded over its last fifth.
		float near = bump * (1.0 - smoothstep(RELIEF_FAR * 0.8, RELIEF_FAR, -VERTEX.z));
		vec3 dp1 = dFdx(VERTEX);
		vec3 dp2 = dFdy(VERTEX);
		if (near > 0.0) {
			n = relief_d(n, dp1, dp2, duv1, duv2, textureGrad(leaf_normal, UV, duv1, duv2).rg, near);   // explicit slopes: the read sits in a branch
		}
	}
	if (t.a < 0.5) {
		discard;
	}
	NORMAL = n;
	// Crown shading: undersides sit in the crown's own shadow, and each patch of leaves
	// gets its own tone so a crown reads as clusters, not one smooth lump.
	float under = mix(0.72, 1.0, smoothstep(-0.7, 0.5, crown_up));      // undersides 0.72, was 0.6: the crowns read as dark walls (starter-area critique 3 Nov)
	vec2 cell = floor(UV * 7.0);
	float speck = 0.88 + 0.24 * fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
	ALBEDO = t.rgb * COLOR.rgb * tint * under * speck;
	// Snow only on the upward-facing clusters, in patches that join up as more falls; the undersides stay dark.
	float patch_ = fract(sin(dot(floor(UV * 4.0) + cell * 0.13, vec2(39.346, 11.135))) * 43758.5453);
	float snowed = snow * smoothstep(0.15, 0.75, crown_up) * smoothstep(0.45, 0.75, patch_ + 0.45 * snow);
	ALBEDO = mix(ALBEDO, vec3(0.86, 0.88, 0.92), snowed * 0.9);
	BACKLIGHT = ALBEDO * backlight * (1.0 - snowed);
	ROUGHNESS = 1.0;
	if (glow_energy > 0.0) {
		float vein_mask = texture(veins, UV).r;
		// Far off, a pixel covers many texels and the thin lines blur into an even violet: fade toward a third so the crown stays dark
		// with flecks (Lane A 25 Nov 2026: at 60 m a purple speckled mass).
		float texels_per_px = max(length(dFdx(UV)), length(dFdy(UV))) * 256.0;
		float far_fade = 1.0 - 0.65 * smoothstep(1.5, 6.0, texels_per_px);
		EMISSION = mix(glow, glow_core * core_boost, smoothstep(0.75, 1.0, vein_mask)) * vein_mask * glow_energy * glow_amount * far_fade;
	}
}
"""

const BARK_SHADER := """
shader_type spatial;
render_mode diffuse_burley, specular_disabled;
uniform sampler2D bark : source_color, filter_linear_mipmap, repeat_enable;
uniform float sway = 0.004;
// Sway by wind (FloraView.set_wind): until its first call the old two sines.
uniform bool wind_on = false;
uniform float wind_k = 1.0;        // sway scale from the wind speed, k(u) = smoothstep(1.5, 3, u) * (u / 12)^2
uniform float wind_flutter = 1.0;  // leaf flutter scale, 0.1 + 0.9 * smoothstep(2, 8, u)
uniform vec2 wind_to = vec2(0.0);  // where the wind blows toward (x, z), unit length
uniform vec3 tint = vec3(1.0);              // a felled trunk or stump (inventory_view) sets the species bark tint here; standing trees take it from the vertex colour
uniform vec2 uv_scale = vec2(1.0);
uniform vec3 lift = vec3(1.0);                   // a felled trunk, log or stump is lit by the sky only from above and read half as bright as a standing trunk in the real game: it sets a lift here
uniform float foot_offset = 0.0;            // metres from the model origin up to the trunk foot (a felled trunk's mesh is centred)
uniform float snow = 0.0;                   // snow lying on the upper side of branches (art_weather_light.md 8.2.2), set by set_snow
uniform float wet = 0.0;                    // (rain_look_design.md 3.4 item 5): rain on the bark, set by set_wet
uniform vec2 wet_wind = vec2(1.0, 0.0);     // where the wind blows toward (x, z): the side facing into it is wetter
// Bark relief (W5, WORLD_LOOKS_PLAN.md 4.3): the photo bark's normal map (<bark>_normal.png). bump 0 (Low, a bark with no map) reads no texture.
uniform sampler2D bark_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float bump = 0.0;
const float BARK_RELIEF_FAR = 30.0;   // metres: past this a furrow is a pixel or two
varying float base_h;
varying float north_face;
varying float up_face;
varying float wind_face;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	base_h = VERTEX.y + foot_offset;
	north_face = -normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz).z;   // north is -z
	up_face = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz).y;
	wind_face = dot(normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz).xz, -wet_wind);
	float bend = max(VERTEX.y, 0.0) * sway;
	if (wind_on) {
		// Sway by wind (docs/design/trees_weather_design.md part A): one 0.26 Hz sway under a slow gust swell, about a crown bent downwind by half the sway.
		float swell = 0.6 + 0.4 * sin(TIME * 0.38 + wp.x * 0.013 + wp.z * 0.017);
		float swing = swell * sin(TIME * 1.63 + wp.x * 0.05 + wp.z * 0.04);
		vec2 push = wind_to * (0.5 + swing) + vec2(-wind_to.y, wind_to.x) * 0.25 * swing;
		VERTEX.xz += push * bend * wind_k;
	} else {
		float gust = sin(TIME * 0.9 + wp.x * 0.05 + wp.z * 0.04) + 0.4 * sin(TIME * 1.9 + wp.x * 0.11 + wp.z * 0.09);
		VERTEX.x += gust * bend;
		VERTEX.z += gust * bend * 0.6;
	}
}

// A normal-mapped normal without mesh tangents (W5): the tangent frame from the screen slopes of the view position and the UV.
// m is the map's red and green (OpenGL: green up the picture, against v); the blue is rebuilt.
// The slopes come in from outside the distance test (a derivative inside a branch that differs between pixels is undefined).
vec3 relief(vec3 n, vec3 dp1, vec3 dp2, vec2 duv1, vec2 duv2, vec2 m, float depth) {
	vec3 p2 = cross(dp2, n);
	vec3 p1 = cross(n, dp1);
	float s = sign(dot(dp1, p2));   // screen y runs down in Godot 4: without this the frame flips and ridges read as dents (review of #3237)
	vec3 t = (p2 * duv1.x + p1 * duv2.x) * s;
	vec3 b = (p2 * duv1.y + p1 * duv2.y) * s;
	float k = inversesqrt(max(max(dot(t, t), dot(b, b)), 1e-24));   // t is tiny (metres x UV per pixel): a 1e-12 floor halved the relief up close
	vec2 xy = (m * 2.0 - 1.0) * depth;
	return normalize(t * k * xy.x - b * k * xy.y + n * sqrt(max(1.0 - dot(m * 2.0 - 1.0, m * 2.0 - 1.0), 0.0)));
}

void fragment() {
	vec4 t = texture(bark, UV * uv_scale);
	if (bump > 0.0) {   // a uniform: the slopes inside relief() stay defined
		float near = bump * (1.0 - smoothstep(BARK_RELIEF_FAR * 0.8, BARK_RELIEF_FAR, -VERTEX.z));   // W5 Ultra cost: no furrow relief past BARK_RELIEF_FAR
		vec2 buv = UV * uv_scale;
		vec2 duv1 = dFdx(buv);
		vec2 duv2 = dFdy(buv);
		vec3 dp1 = dFdx(VERTEX);
		vec3 dp2 = dFdy(VERTEX);
		if (near > 0.0) {
			NORMAL = relief(NORMAL, dp1, dp2, duv1, duv2, textureGrad(bark_normal, buv, duv1, duv2).rg, near);   // explicit slopes: the read sits in a branch
		}
	}
	vec3 c = t.rgb * COLOR.rgb * tint * 1.3 * lift;                                // was 1.8: the bark read pale and flat (Dave 2026-10-31)
	c *= vec3(1.06, 0.97, 0.88);                                     // warmer
	c *= mix(0.62, 1.12, t.a);                                       // furrows darker, ridges lighter
	vec2 patch = floor(UV * uv_scale * vec2(5.0, 12.0));   // uv_scale: a felled log's patches keep the standing trunk's size (they read as big squares on logs; coordinator 1 Jan 2027)
	c *= 0.86 + 0.28 * fract(sin(dot(patch, vec2(12.9898, 78.233))) * 43758.5453);   // plates and patches of different tone, no two alike
	c *= mix(0.62, 1.0, smoothstep(0.0, 1.6, base_h));               // shade where the trunk meets the ground
	float moss = (1.0 - smoothstep(0.1, 1.1, base_h)) * (0.35 + 0.65 * (1.0 - t.a));   // damp moss at the foot
	c = mix(c, c * vec3(0.55, 0.75, 0.32), moss * 0.6);
	// Moss on the north side of the trunk (ART_DIRECTION.md section 32), thinning up the trunk.
	float north_moss = smoothstep(0.3, 0.9, north_face) * (1.0 - smoothstep(1.5, 5.0, base_h)) * (0.4 + 0.6 * (1.0 - t.a));
	c = mix(c, c * vec3(0.5, 0.72, 0.3), north_moss * 0.55);
	// Snow on the upper side of branches (and on top of a fallen log); an upright trunk faces sideways and stays dark.
	float snowed = snow * smoothstep(0.35, 0.8, up_face) * smoothstep(0.4, 0.7, t.a + 0.3 * snow);
	c = mix(c, vec3(0.86, 0.88, 0.92), snowed * 0.9);
	// Rain on the bark: darker on the side facing the wind and darkest in the furrows, where the stemflow runs down the trunk.
	if (wet > 0.01) {
		float soaked = wet * (0.55 + 0.45 * smoothstep(-0.3, 0.6, wind_face)) * (1.0 - snowed);
		c *= 1.0 - soaked * (0.22 + 0.16 * (1.0 - t.a));
	}
	ALBEDO = c;
	ROUGHNESS = 1.0;
}
"""

# Wildflower heads (petals, umbels, spikes; Kathreen 3 Nov 2026): plain vertex colour, soft light through the petals, swaying exactly like the stems (the bark shader's
# gust), so a head stays on its stem. They used the bark material, whose bark texture, ground shade and foot moss turned white chamomile and yarrow grey-blue and speckled.
# Far flowers (docs/TODO.md flora line, coordinator ruling 22 Nov 2026, option B): small plants draw only to view_m.plant (60 m) and a flower head
# is under a pixel past that, so from a meadow's edge its middle read bare though placement fills it (flower_edge_count.gd, meadow_flowers.gd).
# Each in-season wildflower of a chunk within far_flower_m also gets one dot at its head: a camera-facing quad at least FAR_FLOWER_MIN_PX
# pixels across in the petal colour, lit like the ground, no shadows. It dithers in from FAR_FLOWER_IN_M (under the full models, so no pop at
# the hand-over) and out over the last FAR_FLOWER_OUT_M of far_flower_m. One MultiMesh a chunk; client only, the item lists the chunk already has.
const FAR_FLOWER_SHADER := """
shader_type spatial;
render_mode diffuse_lambert, specular_disabled, cull_disabled, shadows_disabled;
uniform float fade_in_start = 45.0;
uniform float fade_in_end = 60.0;
uniform float fade_out_start = 120.0;
uniform float fade_out_end = 150.0;
uniform float min_px = 2.0;
uniform float head_m = 0.12;
varying float v_fade;
varying vec3 v_colour;

void vertex() {
	vec4 centre = VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0);
	float d = -centre.z;
	float px = 2.0 * d / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float size = max(head_m, min_px * px);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	VERTEX = vec3(VERTEX.xy * size, 0.0);
	NORMAL = vec3(0.0, 1.0, 0.0);   // local, and the instance basis is identity: lit like flat ground (the normal matrix is not the rewritten MODELVIEW)
	v_fade = smoothstep(fade_in_start, fade_in_end, d) * (1.0 - smoothstep(fade_out_start, fade_out_end, d));
	v_colour = INSTANCE_CUSTOM.rgb;
}

void fragment() {
	if (fract(sin(dot(floor(FRAGCOORD.xy), vec2(12.9898, 78.233))) * 43758.5453) >= v_fade) {
		discard;
	}
	ALBEDO = v_colour;
	ROUGHNESS = 1.0;
}
"""
# Back on 23 Nov 2026 (lag lane): the standing hitch blamed on them was main-thread log prints (#1671, #1675). Lane A at 1b6dd01e, High,
# dots on: 5/4/5 hitches, all at the join, standing clean, the same as a dots-off control (7).
const FAR_FLOWER_M := [0.0, 110.0, 150.0, 150.0]   # far flower reach by quality (Low, Medium, High, Ultra); 0 draws none; never past full_m (_far_flower_reach)
const FAR_FLOWER_IN_M := [45.0, 60.0]   # dots dither in over this, under the full models (view_m.plant), so the hand-over does not pop
const FAR_FLOWER_OUT_M := 30.0          # and out over the last this much of the reach
const FAR_FLOWER_MIN_PX := 2.0          # a dot is never smaller than this on the screen
const FAR_FLOWER_BIT := 64              # level bit 6: the chunk draws its far flower dots
const TIER_FAR_FLOWER := 6              # plan keys only: the chunk's far flower dots (key[0] is -1, no species)

const PETAL_SHADER := """
shader_type spatial;
render_mode diffuse_burley, specular_disabled, cull_disabled;
uniform float sway = 0.004;
// Sway by wind (FloraView.set_wind): until its first call the old two sines.
uniform bool wind_on = false;
uniform float wind_k = 1.0;        // sway scale from the wind speed, k(u) = smoothstep(1.5, 3, u) * (u / 12)^2
uniform float wind_flutter = 1.0;  // leaf flutter scale, 0.1 + 0.9 * smoothstep(2, 8, u)
uniform vec2 wind_to = vec2(0.0);  // where the wind blows toward (x, z), unit length
// Night flowers (tree_builder _night_look: petal alpha 0) are shut by day: set_day_sky sets shut 1 in daylight, 0 after dark.
uniform float shut = 0.0;
uniform float night_sheen = 0.0;   // a night flower's petals (alpha 0) catch a faint pale moonlit sheen after dark, so the dark Nightcrown and Mournbloom can be found

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float bend = max(VERTEX.y, 0.0) * sway;
	if (wind_on) {
		// Sway by wind (docs/design/trees_weather_design.md part A): one 0.26 Hz sway under a slow gust swell, about a crown bent downwind by half the sway.
		float swell = 0.6 + 0.4 * sin(TIME * 0.38 + wp.x * 0.013 + wp.z * 0.017);
		float swing = swell * sin(TIME * 1.63 + wp.x * 0.05 + wp.z * 0.04);
		vec2 push = wind_to * (0.5 + swing) + vec2(-wind_to.y, wind_to.x) * 0.25 * swing;
		VERTEX.xz += push * bend * wind_k;
	} else {
		float gust = sin(TIME * 0.9 + wp.x * 0.05 + wp.z * 0.04) + 0.4 * sin(TIME * 1.9 + wp.x * 0.11 + wp.z * 0.09);
		VERTEX.x += gust * bend;
		VERTEX.z += gust * bend * 0.6;
	}
}

void fragment() {
	if (COLOR.a < 0.5 && shut > 0.5) {
		discard;
	}
	ALBEDO = COLOR.rgb;
	BACKLIGHT = COLOR.rgb * 0.35;
	ROUGHNESS = 0.75;
	EMISSION = mix(COLOR.rgb, vec3(0.78, 0.8, 0.95), 0.6) * (1.0 - step(0.5, COLOR.a)) * night_sheen;
}
"""

# Fruit on a fruit tree (apples, pears, cherries; Dave 2026-10-31: the drawn fruit thins out as the tree is picked). tree_builder.gd gives every fruit a rank 0..1 in the vertex
# alpha (spread evenly) and its colour in the vertex rgb. INSTANCE_CUSTOM.a is the share of the fruit already PICKED (0 = none, the default, so every unwired tree keeps all
# its fruit; 0.34, 0.67, 0.9, 1.0 for the 66, 33, 10 and 0 percent levels): a fruit whose rank is at or above 1 - picked is not drawn. INSTANCE_CUSTOM.rgb is the tree's leaf tint
# (the foliage shader's), so the fruit colour of a variety (red, yellow, green, russet) is baked per species with flora.json "fruit_color", not passed per tree.
const FRUIT_SHADER := """
shader_type spatial;
render_mode diffuse_burley, specular_disabled;
uniform float sway = 0.004;
// Sway by wind (FloraView.set_wind): until its first call the old two sines.
uniform bool wind_on = false;
uniform float wind_k = 1.0;        // sway scale from the wind speed, k(u) = smoothstep(1.5, 3, u) * (u / 12)^2
uniform float wind_flutter = 1.0;  // leaf flutter scale, 0.1 + 0.9 * smoothstep(2, 8, u)
uniform vec2 wind_to = vec2(0.0);  // where the wind blows toward (x, z), unit length
varying float picked;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float bend = max(VERTEX.y, 0.0) * sway;
	if (wind_on) {
		// Sway by wind (docs/design/trees_weather_design.md part A): one 0.26 Hz sway under a slow gust swell, about a crown bent downwind by half the sway.
		float swell = 0.6 + 0.4 * sin(TIME * 0.38 + wp.x * 0.013 + wp.z * 0.017);
		float swing = swell * sin(TIME * 1.63 + wp.x * 0.05 + wp.z * 0.04);
		vec2 push = wind_to * (0.5 + swing) + vec2(-wind_to.y, wind_to.x) * 0.25 * swing;
		VERTEX.xz += push * bend * wind_k;
	} else {
		float gust = sin(TIME * 0.9 + wp.x * 0.05 + wp.z * 0.04) + 0.4 * sin(TIME * 1.9 + wp.x * 0.11 + wp.z * 0.09);
		VERTEX.x += gust * bend;
		VERTEX.z += gust * bend * 0.6;
	}
	picked = INSTANCE_CUSTOM.a;
}

void fragment() {
	if (COLOR.a >= 1.0 - picked) {
		discard;
	}
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.55;
}
"""

# Grown fruit (fruit looks plan, world-looks/plants/FRUIT_LOOKS_PLAN.md, 2 Jan 2027): the near variant of FRUIT_SHADER and BERRY_SHADER (fruit_shaders).
# A fruit vertex from TreeBuilder._bunch carries UV (r, -grow_max); it grows about its fruit's centre (VERTEX - NORMAL * r) so the fruit is never under
# FRUIT_MIN_PX on the screen, up to grow_max (the old diamond's size): true size at 3 m, the old colour spot from about 25 m. Distance from the eye_pos
# uniform (set in update), not VIEW_MATRIX, so the shadow pass grows each fruit as the light pass does. Other vertices (UV.y 0..1) never move.
# Medium and up only: a game started on Low never uses it (its models have the old diamonds and no marks).
const FRUIT_MIN_PX := 5.0   # the 5.0 in FRUIT_GROW_LINES
const FRUIT_GROW_UNIFORMS := """uniform vec3 eye_pos = vec3(0.0);
uniform float m_per_px = 0.0;   // metres per screen pixel at 1 m (0 until the first update: no growth)
"""
const FRUIT_GROW_LINES := """
	if (UV.y <= -1.0 && m_per_px > 0.0) {
		vec3 fc = VERTEX - NORMAL * UV.x;
		float grow_d = distance((MODEL_MATRIX * vec4(fc, 1.0)).xyz, eye_pos);
		float grow_s = clamp(5.0 * m_per_px * grow_d / max(2.0 * UV.x * length(MODEL_MATRIX[0].xyz), 0.0001), 1.0, -UV.y);
		VERTEX = fc + (VERTEX - fc) * grow_s;
	}
"""


# The near variant of a fruit shader (CR removed first: a Windows checkout gives the constants CRLF endings): the grow uniforms before vertex() and the grow lines first in it (before the wind sway).
static func fruit_grow_code(code: String) -> String:
	return code.replace("\r", "").replace("void vertex() {\n", FRUIT_GROW_UNIFORMS + "\nvoid vertex() {" + FRUIT_GROW_LINES)


# Green plant bodies (tree_builder `greens`: grass blades and tufts, reeds, cactus, succulents, kelp, nettles, leafy herbs and the plain flower). They used the bark shader, which multiplied their colour by
# the bark texture (about 0.4), darkened the foot and laid foot moss on them, so a tuft of tall grass came out about a quarter as bright as its own colours
# and much darker than the meadow grass round it (Kathreen, 3 Nov 2026). This keeps the vertex colour: a fine streak up the blade, a little shade at the foot,
# light through thin blades (BACKLIGHT) and the bark shader's wind. No texture.
const GREENS_SHADER := """
shader_type spatial;
render_mode diffuse_burley, specular_disabled;
uniform float sway = 0.006;
// Sway by wind (FloraView.set_wind): until its first call the old two sines.
uniform bool wind_on = false;
uniform float wind_k = 1.0;        // sway scale from the wind speed, k(u) = smoothstep(1.5, 3, u) * (u / 12)^2
uniform float wind_flutter = 1.0;  // leaf flutter scale, 0.1 + 0.9 * smoothstep(2, 8, u)
uniform vec2 wind_to = vec2(0.0);  // where the wind blows toward (x, z), unit length
uniform float gain = 0.72;   // 0.85 until 5 Nov 2026: in the PC meadow noon shot (spawn meadow, sun 1.0) the tall reeds read near white and the tufts a shade brighter than the meadow grass round them
varying vec3 lp;

float h3(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h3(i), h3(i + vec3(1.0, 0.0, 0.0)), f.x), mix(h3(i + vec3(0.0, 1.0, 0.0)), h3(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
		mix(mix(h3(i + vec3(0.0, 0.0, 1.0)), h3(i + vec3(1.0, 0.0, 1.0)), f.x), mix(h3(i + vec3(0.0, 1.0, 1.0)), h3(i + vec3(1.0, 1.0, 1.0)), f.x), f.y), f.z);
}

void vertex() {
	lp = VERTEX;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float bend = max(VERTEX.y, 0.0) * sway;
	if (wind_on) {
		// Sway by wind (docs/design/trees_weather_design.md part A): one 0.26 Hz sway under a slow gust swell, about a crown bent downwind by half the sway.
		float swell = 0.6 + 0.4 * sin(TIME * 0.38 + wp.x * 0.013 + wp.z * 0.017);
		float swing = swell * sin(TIME * 1.63 + wp.x * 0.05 + wp.z * 0.04);
		vec2 push = wind_to * (0.5 + swing) + vec2(-wind_to.y, wind_to.x) * 0.25 * swing;
		VERTEX.xz += push * bend * wind_k;
	} else {
		float gust = sin(TIME * 0.9 + wp.x * 0.05 + wp.z * 0.04) + 0.4 * sin(TIME * 1.9 + wp.x * 0.11 + wp.z * 0.09);
		VERTEX.x += gust * bend;
		VERTEX.z += gust * bend * 0.6;
	}
}

void fragment() {
	float streak = vnoise(lp * vec3(260.0, 30.0, 260.0));     // fine lines running up a blade or a cactus rib
	vec3 c = COLOR.rgb * gain * (0.9 + 0.18 * streak);
	c *= mix(0.78, 1.0, smoothstep(0.0, 0.25, lp.y));         // a little shade at the foot, among the other stems
	ALBEDO = c;
	BACKLIGHT = c * 0.2;   // 0.3 until 5 Nov 2026: with the noon sun behind them the pale reeds glowed white
	ROUGHNESS = 0.9;
}
"""

# Berries and blossoms on the berry bushes and ground berries (tree_builder `berries`; colours from SHRUB_LOOKS, CANE_SHRUBS and GROUND_LOOKS in the vertex colour).
# On the bark shader they wore bark grain and foot moss and came out about a quarter as bright as their colours (Kathreen, 3 Nov 2026). Here: the vertex
# colour, a soft sheen so a ripe berry catches the light, a little light through it (BACKLIGHT), and the bark's wind so they stay on their canes.
const BERRY_SHADER := """
shader_type spatial;
render_mode diffuse_burley;
uniform float sway = 0.004;
// Sway by wind (FloraView.set_wind): until its first call the old two sines.
uniform bool wind_on = false;
uniform float wind_k = 1.0;        // sway scale from the wind speed, k(u) = smoothstep(1.5, 3, u) * (u / 12)^2
uniform float wind_flutter = 1.0;  // leaf flutter scale, 0.1 + 0.9 * smoothstep(2, 8, u)
uniform vec2 wind_to = vec2(0.0);  // where the wind blows toward (x, z), unit length

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float bend = max(VERTEX.y, 0.0) * sway;
	if (wind_on) {
		// Sway by wind (docs/design/trees_weather_design.md part A): one 0.26 Hz sway under a slow gust swell, about a crown bent downwind by half the sway.
		float swell = 0.6 + 0.4 * sin(TIME * 0.38 + wp.x * 0.013 + wp.z * 0.017);
		float swing = swell * sin(TIME * 1.63 + wp.x * 0.05 + wp.z * 0.04);
		vec2 push = wind_to * (0.5 + swing) + vec2(-wind_to.y, wind_to.x) * 0.25 * swing;
		VERTEX.xz += push * bend * wind_k;
	} else {
		float gust = sin(TIME * 0.9 + wp.x * 0.05 + wp.z * 0.04) + 0.4 * sin(TIME * 1.9 + wp.x * 0.11 + wp.z * 0.09);
		VERTEX.x += gust * bend;
		VERTEX.z += gust * bend * 0.6;
	}
}

void fragment() {
	ALBEDO = COLOR.rgb * 0.88;
	ROUGHNESS = 0.45;
	SPECULAR = 0.4;
	BACKLIGHT = COLOR.rgb * 0.2;
}
"""

# Mushrooms (tree_builder `fungi`, MUSHROOM_LOOKS colours in the vertex colour). They used the bark shader, which put bark furrows, a dark foot and green
# foot moss on every cap, so a fly agaric read as a mossy brown lump (Kathreen, 3 Nov 2026). This keeps the species colour: a soft mottle and a fine
# grain so caps are not plastic, a little sheen (a fresh cap is slightly moist), the shade under the cap, and earth at the foot. No texture.
const FUNGUS_SHADER := """
shader_type spatial;
render_mode diffuse_burley;
// A glowing kind (the Lumencap: its colours carry alpha 0, tree_builder MUSHROOM_LOOKS) shines its own colour by night_glow (set_day_sky: full at night,
// none by day; Dave 30 Nov 2026, mushrooms that glow so you can find them at night). Every other mushroom has alpha 1 and no glow.
uniform float night_glow = 0.0;
varying vec3 lp;
varying float up;

float h3(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h3(i), h3(i + vec3(1.0, 0.0, 0.0)), f.x), mix(h3(i + vec3(0.0, 1.0, 0.0)), h3(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
		mix(mix(h3(i + vec3(0.0, 0.0, 1.0)), h3(i + vec3(1.0, 0.0, 1.0)), f.x), mix(h3(i + vec3(0.0, 1.0, 1.0)), h3(i + vec3(1.0, 1.0, 1.0)), f.x), f.y), f.z);
}

void vertex() {
	lp = VERTEX;
	up = NORMAL.y;
}

void fragment() {
	float mottle = vnoise(lp * 90.0);
	float grain = vnoise(lp * 420.0);
	vec3 c = COLOR.rgb * (0.86 + 0.18 * mottle + 0.08 * grain);
	c *= mix(0.72, 1.0, smoothstep(0.0, 0.03, lp.y));      // earth at the foot of the stem
	c *= mix(0.78, 1.0, smoothstep(-0.6, 0.2, up));        // the gills and stem under the cap sit in its shade
	ALBEDO = c * 0.92;
	ROUGHNESS = 0.62;
	SPECULAR = 0.3;
	BACKLIGHT = c * 0.12;
	EMISSION = COLOR.rgb * (1.0 - COLOR.a) * night_glow;
}
"""

# Everember: dark ridged bark with glowing veins in its furrows. The glow
# (EMISSION) is strongest where the bark texture is darkest (the furrows),
# broken up by a second, coarser sample so not every furrow burns, and scaled
# by the vertex alpha (1 low on the trunk and roots, fading up the tree, 0 on
# small limbs). It pulses very slowly.
const EMBER_SHADER := """
shader_type spatial;
render_mode diffuse_burley, specular_disabled;
uniform sampler2D bark : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 glow_color : source_color = vec3(1.0, 0.42, 0.1);
uniform float glow_energy = 4.0;
uniform vec2 uv_scale = vec2(3.0, 0.5);

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x), mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec3 t = texture(bark, UV * uv_scale).rgb;
	ALBEDO = t * COLOR.rgb * 1.8;
	ROUGHNESS = 1.0;
	// Veins: thin lines where a stretched noise crosses its middle, mostly
	// running up the trunk, with a finer second set branching off them.
	float n1 = vnoise(UV * vec2(4.0, 0.12));
	float n2 = vnoise(UV * vec2(9.0, 0.4) + 7.3);
	float vein = max(1.0 - smoothstep(0.015, 0.05, abs(n1 - 0.5)), 0.6 * (1.0 - smoothstep(0.01, 0.035, abs(n2 - 0.5))));
	float pulse = 0.85 + 0.15 * sin(TIME * 0.6 + UV.y * 0.3);
	ALBEDO *= 1.0 - 0.6 * vein * COLOR.a;
	EMISSION = glow_color * glow_energy * vein * COLOR.a * pulse;
}
"""

# Mirrorbark: polished chrome bark. Fully metallic and nearly smooth, so it
# mirrors the sky and ground; the bark is split into faceted patches, each
# tipped a little differently, so the mirror breaks up like the owner's pictures.
const CHROME_SHADER := """
shader_type spatial;
render_mode diffuse_burley;
uniform float sway = 0.004;
// Sway by wind (FloraView.set_wind): until its first call the old two sines.
uniform bool wind_on = false;
uniform float wind_k = 1.0;        // sway scale from the wind speed, k(u) = smoothstep(1.5, 3, u) * (u / 12)^2
uniform float wind_flutter = 1.0;  // leaf flutter scale, 0.1 + 0.9 * smoothstep(2, 8, u)
uniform vec2 wind_to = vec2(0.0);  // where the wind blows toward (x, z), unit length

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float bend = max(VERTEX.y, 0.0) * sway;
	if (wind_on) {
		// Sway by wind (docs/design/trees_weather_design.md part A): one 0.26 Hz sway under a slow gust swell, about a crown bent downwind by half the sway.
		float swell = 0.6 + 0.4 * sin(TIME * 0.38 + wp.x * 0.013 + wp.z * 0.017);
		float swing = swell * sin(TIME * 1.63 + wp.x * 0.05 + wp.z * 0.04);
		vec2 push = wind_to * (0.5 + swing) + vec2(-wind_to.y, wind_to.x) * 0.25 * swing;
		VERTEX.xz += push * bend * wind_k;
	} else {
		float gust = sin(TIME * 0.9 + wp.x * 0.05 + wp.z * 0.04) + 0.4 * sin(TIME * 1.9 + wp.x * 0.11 + wp.z * 0.09);
		VERTEX.x += gust * bend;
		VERTEX.z += gust * bend * 0.6;
	}
}

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 cell = floor(UV * vec2(4.0, 3.0));
	float a = hash2(cell);
	float b = hash2(cell + 17.0);
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(a - 0.5, 0.0, b - 0.5, 0.0)).xyz * 0.5);
	ALBEDO = vec3(0.9, 0.91, 0.93) * (0.85 + 0.3 * a) * COLOR.rgb * 1.6;
	METALLIC = 1.0;
	ROUGHNESS = 0.06 + 0.08 * b;
	SPECULAR = 0.8;
}
"""

const KINDS := ["tree", "shrub", "plant"]
const WITNESS_GLOW_NIGHT := 0.9   # the witness vein glow at night: under the glow threshold (1.2) and low enough that the tone map keeps it violet (1.4 read white, Lane A 25 Nov 2026)
const PETAL_SHEEN_NIGHT := 0.35   # the night flowers' faint sheen after dark (PETAL_SHADER night_sheen): the Nightcrown's indigo and the Mournbloom's near-black petals were invisible at 23:00 (Lane A, 1 Dec 2026)
const MUSHROOM_GLOW_NIGHT := 0.9  # the Lumencap's glow at night: kept under the glow threshold like the witness veins, so it reads blue-green, not white
const WITNESS_GLOW_DAY := 0.02    # and by day: barely seen (Dave's picture, left half; 0.08 still showed purple lines on Lane A's day picture)
const GLOW_CELL_M := 24.0   # one glow light per this square of a glowing grove
const GLOW_LIGHTS := 24     # at most this many glow lights per chunk
const PART_M := [256.0, 128.0, 128.0]
const PART_M_LOW := [256.0, 256.0, 256.0]   # Low, Medium and High: shrubs and plants also in one part per chunk (up to a quarter of the draws; Ultra keeps 128 m parts)
# The share of shrubs drawn by quality (Low, Medium, High, Ultra): the thickets are dense, so lower tiers draw a hashed part of them (the same ones
# every time; colliders and the server are unchanged), except within SHRUB_KEEP_M of the player, where every shrub is drawn because each can be gathered.
const SHRUB_SHARE := [0.4, 0.6, 1.0, 1.0]
const SHRUB_KEEP_M := 16.0   # within this of the player (by 32 m cell, CLOSE_CELL_M) no shrub is thinned: gather reach with room to spare
# Distance thinning (Dave 3 Nov 2026: "thick and lush near me, less dense near the edge of my view"), the same rule and file as the grass
# (data/look/grass_far.json): trees are drawn in full out to fade_start_share of the tree view distance, then the share drawn falls smoothly
# to far_share at the edge. A stable hash per plant picks which stay; colliders are unaffected (only drawing).
const FAR_FILE := "res://data/look/grass_far.json"
const FAR_BAND_M := 48.0   # tree chunks in the thinning ring are re-planned each time the player moves this much nearer or farther
const FAR_BAND_SLACK_M := 8.0   # and only once the player is this far past a band edge (no flip-flop while pacing at one)
const SHAPES_PER_BODY := 64  # trunk colliders per body
# Tree distances. The full model reaches near_m (tile rules, times the client's quality factor
# 0.4 / 0.7 / 1.0 / 1.0: 60, 105, 150 m), the cheaper far model reaches IMPOSTOR_M, and beyond it a pair of
# crossed quads (tree_impostor.gd) reaches view_m (180, 315, 450 m). Switch distances pulled closer 2026-10-20 (flora cost plan step 2). By quality: Low, Medium, High, Ultra.
const IMPOSTOR_M := [100.0, 150.0, 180.0, 210.0]
const IMPOSTOR_TILE_PX := [Vector2i(64, 128), Vector2i(128, 256), Vector2i(128, 256), Vector2i(128, 256)]   # one view; the atlas holds two
const MAX_DROPS_PER_UPDATE := 2
const SLOW_FREE_MS := 50.0   # one old drawing slower than this to free is named in the log
# Load speed (Dave, 2 Nov 2026: flying back to spawn took far too long to load). At most this many chunk plans run on the worker pool at once,
# nearest chunk first, so the pool also serves the ground meshing and the chunk under the player is not queued behind the far forest.
const MAX_PLAN_TASKS := 6
const SHADOW_M := [0.0, 45.0, 60.0, 50.0]   # full-detail trees cast shadows only this near (64 m cells; the sun's shadow range is a render setting)
const TIER_FAR := 0
const TIER_FULL := 1
const TIER_IMPOSTOR := 2
const TIER_MID := 3
const CELL_M := 64.0       # trees choose their tier (full or mid model, shadows) per cell of this size inside a chunk
const FULL_MIN_M := 30.0   # full-detail trees reach at least this far, even where there are no shadows (Low)
const CONTACT_M := 30.0    # full models cast the sun shadow only this near; farther full trees cast it from their far model
const TIER_FULL_LIT := 4   # plan keys only: a full model that does not cast (its shadow is the proxy's)
const TIER_PROXY := 5      # plan keys only: the far model drawn into the sun's shadow pass alone
const CLOSE_CELL_M := 32.0  # shrubs and plants with their own near distance (flora.json "near_m") choose full or far model per cell of this size
const PROXY_BIT := 7       # level bits 7 and up: one per 64 m cell, set where a full-model cell is past CONTACT_M
const MID_MIN_TRIANGLES := 500   # trees with fewer triangles than this keep their full model at every near distance
const MID_LOD_SCALE_MIN := 25.0  # ImporterMesh.generate_lods merge angle (degrees)
const FAR_SHADOWS := [false, false, false, false]   # far-model trees cast no sun shadow (build 453: their shadows fall past the 90 m shadow range, and a part's whole MultiMesh is drawn into every cascade it touches)

var keep_all: bool = false   # look rig (--shot-flora): no plant is removed for placed things or lying logs, so a row always shows what was asked for
var chunk_m: float = 256.0
var view_m: PackedFloat32Array = PackedFloat32Array([900.0, 300.0, 120.0])
var collision_m: float = 160.0
var near_m: PackedFloat32Array = PackedFloat32Array([260.0, 110.0, 0.0])   # full-detail model out to this distance (tree, shrub)
var canopy_version: int = 0           # counts changes to the held trees (the canopy map redraws on it)
var _close_ms: Dictionary = {}            # the distinct "near_m" distances species ask for (shrubs and plants only) -> true
var shrub_share: float = 1.0        # share of shrubs drawn at this quality (set_quality)
var fade_start_share: float = 0.5   # grass_far.json: full density out to this share of the view distance
var far_share: float = 0.3          # grass_far.json: share drawn at the edge of the view distance
var part_m: Array = PART_M            # the size of the square one shrub or plant MultiMesh covers (set by set_quality)
var impostor_m: float = 300.0          # trees beyond this are drawn as impostors (set by set_quality)
var far_shadows: bool = false
var shadow_m: float = 60.0
var far_flower_m: float = 150.0       # far flower dots reach (set_quality, FAR_FLOWER_M); 0 = none
var _far_flower_material: ShaderMaterial = null
var _far_flower_mesh: QuadMesh = null
var instances: int = 0                 # items drawn now
var colliders: int = 0                 # trunk colliders now
var water_chunks: int = 0              # chunks with water drawn
var water_cells: int = 0

var cover = CoverScript.Index.new()   # tree crowns of the chunks held (Cover.at(pos, cover)): rain, sun and fire shelter
var _species: Dictionary = {}          # species id -> {"kind", "mesh", "trunk", "height"}
var _familiarity: Dictionary = {}      # species id -> base chance (percent) of knowing it on sight
var _display: Dictionary = {}          # species id -> display name
var _alikes: Dictionary = {}           # species id -> names of look-alike species
var _slugs: Dictionary = {}            # species id -> table name
var _labels: Dictionary = {}           # species id -> name with a note on its main property
var _chunks: Dictionary = {}           # Vector2i -> {"items", "level", "node"}
var _serial: int = 0                   # numbers each chunk plan, so an outdated plan is skipped
var _tasks: Array = []                 # WorkerThreadPool tasks making chunk plans
var _plan_wait: Dictionary = {}        # chunk -> true: asked to be planned, not started yet (launched nearest first, MAX_PLAN_TASKS at a time)
var _log_tasks: Array = []             # worker tasks printing log lines (_log_off_main)
var _load_count: int = 0               # chunk drawings finished since the last "flora load" log line
var _load_worst_ms: int = 0            # the longest a chunk waited from being asked to being in the scene
var _load_start_msec: int = 0          # when the first of this batch was asked
var _setup_queue: Array = []           # species entries still to build (see _setup_step)
var _setup_next: int = 0
var _meshing: Array = []               # [near, far, mid] meshes made so far for the species _setup_entry is on (it makes a few per frame)
var _models_ready: Dictionary = {}      # species id -> [near, far, mid] from the worker, each a list of TreeBuilder.build_surfaces results (made into meshes in _setup_entry), or [] for the plain model
var _models_mutex: Mutex = Mutex.new()
var _models_task_id: int = -1
var _setup_total: int = 0
var _setup_done: bool = false
var _mid_wanted: Array = []            # [species id, variant, full model surfaces [[arrays, material], ...]] still to be simplified (see _decimate_task)
var _mid_ready: Array = []             # [species id, variant, [surface arrays], [materials]] from the worker, built into meshes in apply_built
var _mid_task: int = -1
var _built: Array = []                 # finished plans: [chunk, serial, level, plan]
var _built_mutex: Mutex = Mutex.new()
var _trunk_shapes: Dictionary = {}     # radius in cm -> CylinderShape3D
var _jobs: Array = []                  # chunk drawings being put in the scene piece by piece
var _trunk_material: StandardMaterial3D
var _softwood_material: StandardMaterial3D   # conifer trunks: dark brown
var _hardwood_material: StandardMaterial3D   # broadleaf trunks: gray
var _water_material: ShaderMaterial
var _fall_material: ShaderMaterial
var _splash_material: ShaderMaterial
var _foam_material: ShaderMaterial
# Falls drawn per water chunk, by quality (Low, Medium, High, Ultra); farther than FALL_VIEW_M none.
const FALL_CAP := [2, 4, 8, 12]
const FALL_VIEW_M := 700.0   # measured from the chunk corner (the mesh origin), not the fall: 350 hid ribbons in a chunk's far half (Dave, build 483)
var fall_cap: int = 4

# Set by the client: whether any ground has arrived over a world point (network_voxel_stream.gd column_loaded). A chunk's plants and
# fall ribbons stay hidden until the ground under its middle exists, so nothing floats over ground that is not built yet (Dave, build 483).
var ground_ready: Callable = Callable()
const GROUND_MESH_WAIT_MS := 1500      # a chunk whose ground data has just arrived stays hidden this long more, for the ground mesh to be built
var stripped: Dictionary = {}          # chunk -> {plant id -> true}: berry bushes that are bare this season (set_stripped); they are drawn bare ("bare" models, when a species has them)
var _setup_entries: Array = []         # the flora table rows, kept for the seasonal models
var fruiting: Dictionary = {}          # species name -> true: the berry bushes (drops.json "berry_yield"), drawn per season and stripped (set_fruiting)
var _seasonal: Dictionary = {}         # "season|stripped 0/1" -> {species id -> [near models, far models]} built on a worker for the current season
var _seasonal_ready: Dictionary = {}   # the worker's finished sets, taken over by apply_built (guarded by _seasonal_mutex)
var _seasonal_mutex: Mutex = Mutex.new()
var _seasonal_task: int = -1
var _seasonal_for: String = ""         # the season the running or last worker builds
var _plume_cells: Dictionary = {}      # 2 m cell -> number of plumed tall-grass plants in it (tall_grass, thatch_grass): the ground grass thins round them (GrassView) so the clumps stand out
var fruit_cfg: Dictionary = {}           # drops.json "fruit_tree" (species name -> {max, per_pick}), set by the client: which trees hold fruit
var fruit_taken: Dictionary = {}         # chunk -> {tree id -> pieces taken this season} (fruit trees; set_fruit_taken, cleared when the season changes)
var season_override: String = ""         # debug: --flora-season=NAME or --flora-day=N (0 to 364) on the client command line pins the season the view shows
var season: String = ""                # the game season the view was told (set_season); a change makes every bush bear again
var cleared: Array = []               # Vector3 spots of placed items: shrubs and small plants within clear_m are not drawn (set_cleared)
var clear_m: float = 5.0
var trunks: Array = []               # felled trunks: [ax, az, bx, bz, radius a, radius b]; no small plants under or beside them (set_trunks)
var trunk_margin_m: float = 0.3
var _trash: Array = []               # old chunk drawings, hidden, freed a piece at a time (_free_trash)
var _filter_queue: Dictionary = {}   # chunk -> {"all": bool, "trunks": [], "spots": []}: the NEW cleared spots or trunks its plants must be tested against (apply_built)
var _last_position: Vector3 = Vector3.ZERO
var _ground_msec: int = 0
var falls_drawn: int = 0
var _tree_materials: Dictionary = {}       # TreeBuilder materials (bark, broad, conifer, palm)
var _impostors: Dictionary = {}            # species id -> {"mesh", "material"}; replaced whole when a capture finishes
var _impostor_tile: Vector2i = Vector2i.ZERO   # tile size of the finished (or running) capture
var _impostor_node: Node


# Owner (2026-10-19): rivers and ponds stay clear up to the start flow and turn muddy brown
# above it, like runoff after rain (fully brown from about 8 times it). The sea stays clear.
# The start flow was x1 until 2026-10-20 and is x10 now.
const START_FLOW_RATE := 10.0      # water_live.gd DEFAULT_RATE (the server's start rate)


# Dave 2 Nov 2026 ("think liquid not squares"): every chunk's settled water is drawn as a liquid sheet (src/water2/liquid_surface.gd) instead of the
# 8 m grid mesh. False brings the grid look back.
const LIQUID_CHUNKS := true
var _liquid_hole: Vector4 = Vector4.ZERO   # the live window (world corner and size): chunk sheets step aside there
var _liquid_fine_holes: PackedVector4Array = PackedVector4Array()   # Sullivan water's fine sheets: chunk sheets step aside there too
var _liquid_hole_inset: float = 8.0
var _liquid_live: Texture2D = null         # the live window's texture: chunk sheets give way only where it draws water


var _live_image: Image = null              # the live window's image as last published (water_surface_at reads the water it draws)
var _live_corner: Vector2 = Vector2.ZERO    # its texel (0, 0) centre
var _live_cell_m: float = 0.0


# The live window's image, its texel (0, 0) centre and cell size, each publish (terrain_client _on_water_flow), for water_surface_at.
func set_liquid_live_image(im: Image, corner: Vector2, cell_m: float) -> void:
	_live_image = im
	_live_corner = corner
	_live_cell_m = cell_m


func set_liquid_live(texture: Texture2D) -> void:
	_liquid_live = texture

	for chunk in _chunks:
		var sheet = _chunks[chunk].get("liquid")

		if sheet != null:
			sheet.set_live(texture)


# Sullivan water: the fine sheets' rectangles; every chunk sheet steps aside inside them (liquid_surface.set_fine_holes).
func set_liquid_fine_holes(holes: PackedVector4Array) -> void:
	_liquid_fine_holes = holes

	for chunk in _chunks:
		var sheet = _chunks[chunk].get("liquid")

		if sheet != null:
			sheet.set_fine_holes(holes)


func set_liquid_hole(corner: Vector2, size: Vector2, inset: float) -> void:
	_liquid_hole = Vector4(corner.x, corner.y, size.x, size.y)
	_liquid_hole_inset = inset

	for chunk in _chunks:
		var sheet = _chunks[chunk].get("liquid")

		if sheet != null:
			sheet.set_hole(corner, size, inset)


func _draw_liquid(chunk: Vector2i, entry: Dictionary, water: Dictionary) -> void:
	if not LIQUID_CHUNKS:
		return

	var sheet = entry.get("liquid")
	var im: Image = water["liquid_image"] if water.has("liquid_image") else LiquidSurface.image_from_grid(water)

	if im == null:
		if sheet != null:
			sheet.queue_free()
			entry["liquid"] = null

		entry.erase("liquid_image_drawn")

		return

	if sheet == null:
		sheet = LiquidSurface.new()
		sheet.add_to_group("water_draw")
		sheet.add_to_group("liquid_sheet")
		add_child(sheet)
		entry["liquid"] = sheet
		sheet.set_hole(Vector2(_liquid_hole.x, _liquid_hole.y), Vector2(_liquid_hole.z, _liquid_hole.w), _liquid_hole_inset)
		sheet.set_live(_liquid_live)
		sheet.set_fine_holes(_liquid_fine_holes)
		sheet.set_mud(maxf(_liquid_flow_mud, 0.7 * _liquid_storm))

	# The shared borders take the edge of each neighbour already drawn, so the two sheets meet without a seam (LiquidSurface.stitch).
	if im.get_width() > 1 and im.get_width() == im.get_height():
		for side in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			im = LiquidSurface.stitch(im, side, _chunks.get(chunk + side, {}).get("liquid_image_drawn"))

	entry["liquid_image_drawn"] = im

	# The image may be finer than the grid (running water laid on the ground at 2 m, LiquidSurface._lay_fine): the same span, more texels.
	var span_m: float = float(water.get("spacing", 8.0)) * float(int(water.get("count", 2)) - 1)
	sheet.show_points(im, Vector2(float(chunk.x) * chunk_m, float(chunk.y) * chunk_m), span_m / float(maxi(im.get_width() - 1, 1)))
	sheet.visible = not water_hidden


# Sway by wind (docs/design/trees_weather_design.md part A; always on since Dave's 8 Nov ruling). Until set_wind first runs, every flora shader
# keeps the old two fixed sines.
const WIND_K_MAX := 7.0


# Sway scale from the world wind in m/s: drag goes with the square of the speed, still under about 2 m/s, 1 at 12 m/s.
static func wind_k(wind_ms: float) -> float:
	return minf(smoothstep(1.5, 3.0, wind_ms) * pow(wind_ms / 12.0, 2.0), WIND_K_MAX)


# Leaf flutter scale: near still in a calm, full from about 8 m/s.
static func wind_flutter(wind_ms: float) -> float:
	return 0.1 + 0.9 * smoothstep(2.0, 8.0, wind_ms)


# Every swaying flora material gets the same wind, so crowns never come off their trunks. heading is where the wind blows toward
# (Weather wind_dir: (cos, sin) on x, z). Called once a second by weather_look.gd.
func set_wind(wind_ms: float, heading: float) -> void:
	var k: float = wind_k(wind_ms)
	var flutter_scale: float = wind_flutter(wind_ms)
	var to: Vector2 = Vector2(cos(heading), sin(heading))

	for key in _tree_materials:
		var material: ShaderMaterial = _tree_materials[key] as ShaderMaterial

		if material == null or material.shader == null or not material.shader.code.contains("uniform bool wind_on"):
			continue

		material.set_shader_parameter("wind_on", true)
		material.set_shader_parameter("wind_k", k)
		material.set_shader_parameter("wind_flutter", flutter_scale)
		material.set_shader_parameter("wind_to", to)


# Ctrl+Shift+F7 hides every river and lake drawing (debug: does an odd patch on the water stay, then it is ground).
var water_hidden: bool = false


func toggle_water_visible() -> void:
	water_hidden = not water_hidden
	get_tree().call_group("water_draw", "set_visible", not water_hidden)


# Ctrl+Shift+F8 colours the water by what the shader sees: red running, blue still, green foam (debug for odd patches).
var water_debug: bool = false


func toggle_water_debug() -> void:
	water_debug = not water_debug

	if _water_material != null:
		_water_material.set_shader_parameter("debug_flow", 1.0 if water_debug else 0.0)

	LiquidSurface.debug_on = 1 if water_debug else 0
	get_tree().call_group("liquid_sheet", "set_debug", water_debug)   # the liquid sheets: which sheet draws where, and its texels


func water_material() -> Material:
	return _water_material


# Bark and leaf relief (W5): the normal maps, Medium and up (Low keeps one texture read per pixel for the GTX 1050 Ti rule).
# W5 round 3 (fresh picture reviews 1 Jan 2027): only the oak and maple cards and the rough and pine bark are new; the other cards and the
# birch and smooth bark are the older pictures (the new ones read worse in play), with no normal map and no mipmaps.
const LEAF_NORMALS := ["oak", "maple"]   # cards with a <card>_normal.png
const BARK_RELIEF := {"bark": 1.0, "pine_bark": 1.0}   # material: bump depth (birch_bark and smooth_bark keep the older pictures, no map)
const LEAF_RELIEF := 0.7
const LEAF_MIPMAPS := ["oak", "maple"]   # the W5 512 px cards, imported with mipmaps (their .import); the older small cards keep none
const LEAF_MIP_KEEP := 0.25   # alpha raised by a quarter a mip level (FOLIAGE_SHADER mip_keep), so far crowns keep their cover
var relief_on: bool = true   # set_quality
const NO_RELIEF_ARG := "--no-tree-relief"   # a user argument (after --): all tree relief off at every quality, for a Lane A A/B of its cost


func _apply_relief() -> void:
	for key in _tree_materials:
		var material: ShaderMaterial = _tree_materials[key] as ShaderMaterial

		if material == null:
			continue

		if BARK_RELIEF.has(key):
			material.set_shader_parameter("bump", float(BARK_RELIEF[key]) if relief_on else 0.0)
		elif LEAF_NORMALS.has(key):
			material.set_shader_parameter("bump", LEAF_RELIEF if relief_on else 0.0)

	var kept: Array = []

	for ref in Engine.get_meta("felled_bark", []):   # felled trunks, stumps and logs (inventory_view.gd _felled_bark)
		var felled: ShaderMaterial = (ref as WeakRef).get_ref() as ShaderMaterial

		if felled != null:
			felled.set_shader_parameter("bump", float(felled.get_meta("relief_depth", 1.0)) if relief_on else 0.0)
			kept.append(ref)

	Engine.set_meta("felled_bark", kept)


# Quality (F2): the distance where trees turn into impostors, their shadows, and the size of
# the impostor images (rendered once; again when the size changes). Safe to call again.
func set_quality(quality: int) -> void:
	quality = clampi(quality, 0, IMPOSTOR_M.size() - 1)
	impostor_m = IMPOSTOR_M[quality]
	far_shadows = FAR_SHADOWS[quality]
	part_m = PART_M_LOW if quality <= 2 else PART_M
	shrub_share = SHRUB_SHARE[clampi(quality, 0, SHRUB_SHARE.size() - 1)]
	shadow_m = SHADOW_M[quality]
	far_flower_m = FAR_FLOWER_M[quality]

	if quality >= 1 and not _fruit_grow:
		_fruit_grow = true   # on for the rest of the session: models built on Medium and up carry grown fruit until they are rebuilt (fruit looks plan 3.8)
		_apply_fruit_grow()
		set_process(true)   # the grow uniforms every frame (update runs only every 500 ms); a game on Low never processes

	relief_on = quality >= 1 and not (NO_RELIEF_ARG in OS.get_cmdline_user_args())   # the switch: Lane A A/B of the relief cost alone
	Engine.set_meta("tree_relief", relief_on)   # for the felled trunks, stumps and logs (inventory_view.gd _felled_bark), which are not FloraView materials
	_apply_relief()

	if _far_flower_material != null:
		_far_flower_fade()
	var tile: Vector2i = IMPOSTOR_TILE_PX[quality]

	if tile != _impostor_tile and TreeImpostor.can_render():
		_impostor_tile = tile
		_capture_impostors(tile)


# Grown fruit (FRUIT_GROW_LINES): the fruit and berry materials take the near shader variant once quality is Medium or up. Low from the start never does.
var _fruit_grow: bool = false


func _apply_fruit_grow() -> void:
	if not _fruit_grow:
		return

	for pair in [["fruit", FRUIT_SHADER], ["berry", BERRY_SHADER]]:
		var material: ShaderMaterial = _tree_materials.get(pair[0]) as ShaderMaterial

		if material != null:
			material.shader = preload("res://src/client/shader_pool.gd").shared(fruit_grow_code(pair[1]))


func _ready() -> void:
	set_process(_fruit_grow)


func _process(_delta: float) -> void:
	if _fruit_grow:
		_fruit_grow_eye(_last_position)


# The grow uniforms from the camera (its position and metres per pixel at 1 m), each update while grown fruit is on.
func _fruit_grow_eye(from_position: Vector3) -> void:
	var eye: Vector3 = from_position
	var m_per_px: float = 2.0 * tan(deg_to_rad(37.5)) / 1080.0
	var camera: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null

	if camera != null:
		eye = camera.global_position
		m_per_px = 2.0 * tan(deg_to_rad(camera.fov * 0.5)) / maxf(float(get_viewport().get_visible_rect().size.y), 1.0)

	for key in ["fruit", "berry"]:
		var material: ShaderMaterial = _tree_materials.get(key) as ShaderMaterial

		if material != null:
			material.set_shader_parameter("eye_pos", eye)
			material.set_shader_parameter("m_per_px", m_per_px)


func _capture_impostors(tile: Vector2i) -> void:
	if _impostor_node == null:
		_impostor_node = TreeImpostor.new()
		add_child(_impostor_node)
		_impostor_node.finished.connect(_on_impostors)

	if _impostor_node._running:
		_impostor_tile = Vector2i.ZERO     # busy: try again at the next set_quality
		return

	var wanted: Dictionary = {}

	for id in _species:
		var info: Dictionary = _species[id]

		if int(info["kind"]) != KIND_TREE or not bool(info["tinted"]) or bool(info["glows"]):
			continue

		wanted[id] = {"mesh": info["far"][0]}     # the far model, so the two tiers match

	_apply_snow(0.0, 0.0)     # no snow baked into the images; set back when the capture finishes
	_impostor_node.start(wanted, tile)


# A finished capture replaces the images; chunks redraw on their next update (the level bit).
func _on_impostors(meshes: Dictionary) -> void:
	if not meshes.is_empty():
		_impostors = meshes

	_apply_snow(tree_snow, tree_snow_broad)


func set_water_quality(quality: int) -> void:
	fall_cap = FALL_CAP[clampi(quality, 0, FALL_CAP.size() - 1)]
	WaterMaterial.apply_quality(_water_material, quality)
	if _fall_material != null:
		_fall_material.set_shader_parameter("detail", 1.0 if quality >= 1 else 0.0)
	water_ease = quality >= 1


# Storm murk of the land water (weather_look.gd), 0 clear .. 1 big storm.
func set_storm_murk(amount: float) -> void:
	if _water_material != null:
		_water_material.set_shader_parameter("storm", amount)

	_liquid_storm = amount
	_tell_liquid_mud()


# Snow lying on the trees, 0 none .. 1 full (weather_look.gd passes the ground's snow memory, so trees whiten and clear
# with the ground; art_weather_light.md 8.2.2). The leaf and bark materials and the far tree images take it. While the
# far images are being captured it is held at 0, so no snow is baked into them (they add their own).
var tree_snow: float = 0.0          # on the conifer crowns (and every tree with set_snow)
var tree_snow_broad: float = 0.0    # on the broadleaf crowns and the bark (set_snow_kinds)


func set_snow(level: float) -> void:
	set_snow_kinds(level, level)


# Snow that holds and sheds (docs/design/trees_weather_design.md part C): the conifer crowns take one value, the
# broadleaf crowns and all bark the other. weather_look.gd steps both with the game clock.
func set_snow_kinds(conifer: float, broadleaf: float) -> void:
	tree_snow = clampf(conifer, 0.0, 1.0)
	tree_snow_broad = clampf(broadleaf, 0.0, 1.0)

	if _impostor_node == null or not _impostor_node._running:
		_apply_snow(tree_snow, tree_snow_broad)


func _apply_snow(conifer: float, broadleaf: float) -> void:
	var foliage: Shader = ShaderPool.shared(FOLIAGE_SHADER)
	var bark: Shader = ShaderPool.shared(BARK_SHADER)

	for key in _tree_materials:
		var material: ShaderMaterial = _tree_materials[key] as ShaderMaterial

		if material != null and (material.shader == foliage or material.shader == bark):
			material.set_shader_parameter("snow", conifer if key == "conifer" else broadleaf)

	for id in _impostors:
		var made: Dictionary = _impostors[id]

		if made.get("material") is ShaderMaterial:
			var hardwood: bool = bool((_species.get(id, {}) as Dictionary).get("hardwood", true))
			(made["material"] as ShaderMaterial).set_shader_parameter("snow", broadleaf if hardwood else conifer)


# How wet the bark is (0 dry .. 1 soaked) and where the wind blows toward, for every bark material (rain_look_design.md 3.4 item 5).
func set_wet(level: float, wind_toward: Vector2) -> void:
	var bark: Shader = ShaderPool.shared(BARK_SHADER)   # the pool's one bark shader (its code has no carriage returns)

	for key in _tree_materials:
		var material: ShaderMaterial = _tree_materials[key] as ShaderMaterial

		if material != null and material.shader == bark:
			material.set_shader_parameter("wet", clampf(level, 0.0, 1.0))
			material.set_shader_parameter("wet_wind", wind_toward)


# The sky colours of the day cycle for the land water (weather_look.gd).
func set_day_sky(top: Color, horizon: Color, cloud_shadow: Color, daylight: float) -> void:
	WaterMaterial.apply_day(_water_material, top, horizon, cloud_shadow, daylight)
	if _tree_materials.has("witness"):   # the witness veins: full at night, barely seen by day (Dave's picture, R-FLORA-WITNESS-GLOW)
		var day_share: float = clampf(inverse_lerp(DayCycleScript.AMBIENT_NIGHT, 1.0, daylight), 0.0, 1.0)
		(_tree_materials["witness"] as ShaderMaterial).set_shader_parameter("glow_energy", lerpf(WITNESS_GLOW_NIGHT, WITNESS_GLOW_DAY, day_share))
	if _tree_materials.has("petal"):   # night flowers open after dark (Dave 30 Nov 2026)
		(_tree_materials["petal"] as ShaderMaterial).set_shader_parameter("shut", 1.0 if inverse_lerp(DayCycleScript.AMBIENT_NIGHT, 1.0, daylight) > 0.3 else 0.0)
		(_tree_materials["petal"] as ShaderMaterial).set_shader_parameter("night_sheen", PETAL_SHEEN_NIGHT * (1.0 - clampf(inverse_lerp(DayCycleScript.AMBIENT_NIGHT, 1.0, daylight) * 3.0, 0.0, 1.0)))
	if _tree_materials.has("fungus"):   # glowing mushrooms (the Lumencap): full at night, none by day
		(_tree_materials["fungus"] as ShaderMaterial).set_shader_parameter("night_glow", MUSHROOM_GLOW_NIGHT * (1.0 - clampf(inverse_lerp(DayCycleScript.AMBIENT_NIGHT, 1.0, daylight) * 3.0, 0.0, 1.0)))
	if is_inside_tree():
		get_tree().call_group("liquid_sheet", "set_daylight", daylight)   # the liquid sheets (chunks and the live window): no glowing foam at night


func set_flow_rate(rate: float) -> void:
	rate /= START_FLOW_RATE

	if _water_material != null:
		_water_material.set_shader_parameter("mud", clampf(log(maxf(rate, 1.0)) / log(8.0), 0.0, 1.0))
		# Owner (2026-10-19): more flow looks more violent (raging from about 10 times the start flow).
		_water_material.set_shader_parameter("rough", clampf(log(maxf(rate, 1.0)) / log(10.0), 0.0, 1.0))

	_liquid_flow_mud = clampf(log(maxf(rate, 1.0)) / log(8.0), 0.0, 1.0)
	_tell_liquid_mud()


var _liquid_storm: float = 0.0
var _liquid_flow_mud: float = 0.0


# The liquid sheets take one mud amount: the high flow's brown, or the storm's, whichever is more.
func _tell_liquid_mud() -> void:
	if is_inside_tree():
		# The cloud after rain comes from its own clearing curve (set_water_look), so the storm murk's brown is left out here.
		get_tree().call_group("liquid_sheet", "set_mud", _liquid_flow_mud if water_look else maxf(_liquid_flow_mud, 0.7 * _liquid_storm))


# Water after rain (docs/design/water_look_after_rain.md, weather_look.gd): the cloud after rain in running and still water and the foam supply,
# for the grid look and the liquid sheets.
var water_look: bool = false


func set_water_look(on: bool, turbid: Vector2, foam_supply: float) -> void:
	var was: bool = water_look
	water_look = on

	if _water_material != null:
		_water_material.set_shader_parameter("look_v2", 1.0 if on else 0.0)
		_water_material.set_shader_parameter("turbid", turbid)

	if is_inside_tree():
		get_tree().call_group("liquid_sheet", "set_look", on, turbid, foam_supply)

	if was != on:
		_tell_liquid_mud()


# The files setup reads that need no flora node: the trunk collider table and the owner-made bush models. terrain_client reads them before
# it connects, behind the Joining window, so the welcome's flora setup finds them read (#2791). Safe to call again.
static func warm_files() -> void:
	TreeTrunks.warm()
	load_owner_bushes()


func setup(tables, tile_rules: Dictionary) -> void:
	var t_files: int = Probe.start()
	TreeTrunks.warm()   # the trunk collider table, read here on the main thread before any chunk plan runs on a worker
	_load_far()
	Probe.stop("flora setup: trunk table and far file", t_files)
	for argument in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if argument.begins_with("--flora-season="):
			season_override = argument.trim_prefix("--flora-season=")
		elif argument.begins_with("--flora-day="):
			season_override = season_of_day(int(argument.trim_prefix("--flora-day=")))

	var rules: Dictionary = tile_rules.get("runtime_flora", {})
	chunk_m = float(rules.get("chunk_m", 256.0))
	var view: Dictionary = rules.get("view_m", {})

	for n in range(3):
		view_m[n] = float(view.get(KINDS[n], view_m[n]))

	collision_m = float(rules.get("collision_m", collision_m))
	var near: Dictionary = rules.get("near_m", {})
	near_m[0] = float(near.get("tree", near_m[0]))
	near_m[1] = float(near.get("shrub", near_m[1]))
	var t_materials: int = Probe.start()
	_make_tree_materials()
	_trunk_material = StandardMaterial3D.new()
	_trunk_material.albedo_color = Color(0.32, 0.24, 0.16)
	_trunk_material.roughness = 1.0
	_softwood_material = StandardMaterial3D.new()
	_softwood_material.albedo_color = Color(0.2, 0.13, 0.08)
	_softwood_material.roughness = 1.0
	_hardwood_material = StandardMaterial3D.new()
	_hardwood_material.albedo_color = Color(0.5, 0.5, 0.5)
	_hardwood_material.roughness = 1.0
	_water_material = WaterMaterial.make()     # the same look as the sea (src/client/water_material.gd)
	_fall_material = WaterFallsScript.make_fall_material()
	_splash_material = WaterFallsScript.make_splash_material()
	_foam_material = WaterFallsScript.make_foam_material()
	Probe.stop("flora setup: materials", t_materials)
	var t_rows: int = Probe.start()
	_setup_queue = tables.get_entries("flora").filter(func(entry): return not entry.get("retired", false) and not entry.get("future", false))
	Probe.stop("flora setup: species rows", t_rows)
	var t_bushes: int = Probe.start()
	load_owner_bushes()
	Probe.stop("flora setup: owner bushes", t_bushes)
	_setup_entries = _setup_queue.duplicate()
	_setup_total = _setup_queue.size()
	_models_task_id = WorkerThreadPool.add_task(_models_task.bind(_setup_queue.duplicate()), false, "flora models")


# Worker thread: builds each species' models (a tree species took 14 to 56 ms on the main thread).
# Only plain surface arrays are made here (no mesh, material or node: an ArrayMesh made here crashed the client at join, 14 Nov 2026);
# _setup_entry makes the meshes and fills the tables on the main thread.
func _models_task(entries: Array) -> void:
	for entry in entries:
		var height: Array = entry["height_m"]
		var reference: float = 0.5 * (float(height[0]) + float(height[1]))
		var kind: int = KINDS.find(str(entry["kind"]))
		var shape: String = str(entry["shape"])
		var built: bool = kind != KIND_PLANT or shape in ["grass", "reed", "fern", "flower", "shrub", "cactus", "mushroom"]
		var near_meshes: Array = []
		var far_meshes: Array = []
		var mid_built: Array = []         # the middle model (flora.json "mid_m"): Kathleen's build(mid=true), about 900 vertices

		if not built:
			pass       # the plain model (_make_mesh) is made on the main thread in _setup_entry
		elif kind == KIND_PLANT:
			# Small plants: two variants, one model at every distance.
			for v in range(2):
				var model: Array = TreeBuilder.build_surfaces(entry, reference, v, false, _tree_materials)
				near_meshes.append(model)
				# The low berry and herb plants (TreeBuilder.GROUND_LOOKS, and the plant-sized blueberry) have a cheaper far model: a patch of 15 to 30 draws it beyond near_m.
				far_meshes.append(TreeBuilder.build_surfaces(entry, reference, v, true, _tree_materials) if (TreeBuilder.GROUND_LOOKS.has(str(entry["name"])) or TreeBuilder.SHRUB_LOOKS.has(str(entry["name"]))) else model)
		else:
			for v in range(TreeBuilder.VARIANTS):
				near_meshes.append(TreeBuilder.build_surfaces(entry, reference, v, false, _tree_materials))
				far_meshes.append(TreeBuilder.build_surfaces(entry, reference, v, true, _tree_materials))

				if entry.has("mid_m"):
					mid_built.append(TreeBuilder.build_surfaces(entry, reference, v, false, _tree_materials, "", false, true))

		_models_mutex.lock()
		_models_ready[int(entry["id"])] = [near_meshes, far_meshes, mid_built]
		_models_mutex.unlock()


# Owner-made bush models (Dave 10 Dec 2026, blueberry): res://assets/tree_meshes/<name>_bush.glb with four mesh objects <name>_body, <name>_fruit,
# <name>_body_far and <name>_fruit_far (stems and leaves, berry clusters; metres, +Y up, base at y = 0). Read here on the main thread into
# TreeBuilder.owner_bushes before the model worker starts; a missing or unreadable file keeps the procedural bush.
# The objects' own transforms are not read: export them applied (at the origin, unrotated, unscaled).
const OWNER_BUSHES: Array[String] = ["blueberry"]
const OWNER_BUSH_DIR := "res://assets/tree_meshes/"


static func load_owner_bushes() -> void:
	for bush_name in OWNER_BUSHES:
		var path: String = "%s%s_bush.glb" % [OWNER_BUSH_DIR, bush_name]

		if TreeBuilder.owner_bushes.has(bush_name) or not ResourceLoader.exists(path):
			continue

		var scene: PackedScene = load(path) as PackedScene

		if scene == null:
			push_warning("bush model %s could not be read, using the built-in bush" % path)
			continue

		var root: Node = scene.instantiate()
		var owned: Dictionary = {}

		for part in ["body", "fruit", "body_far", "fruit_far"]:
			var node: Node = root.find_child("%s_%s" % [bush_name, part], true, false)

			if not (node is MeshInstance3D) or (node as MeshInstance3D).mesh == null:
				break

			var mesh: Mesh = (node as MeshInstance3D).mesh
			var surfaces: Array = []

			for surface in range(mesh.get_surface_count()):
				surfaces.append([mesh.surface_get_arrays(surface), mesh.surface_get_material(surface)])

			owned[part] = surfaces

			if part == "body":
				var box: AABB = mesh.get_aabb()
				owned["h"] = box.position.y + box.size.y

		root.free()

		if owned.size() == 5:
			_owner_bush_material(owned)
			TreeBuilder.owner_bushes[bush_name] = owned
		else:
			push_warning("bush model %s lacks its body, fruit or far parts, using the built-in bush" % path)


# The game's own leaf shader for an owner-made bush, with the model's painted texture (Lane A 10 Dec 2026: drawn with the glb's plain material the bush read
# orange and pink in the noon sun, its texture about twice as bright as the game's leaves). OWNER_BUSH_SHADE darkens it to the built leaves' brightness
# (leaf texture about 0.62 times the species tint) in place of the per-plant tint; no specular, the crown shading and back-light of the other plants
# (shortcut: not in _tree_materials, so it sways by the plain two sines, not set_wind, and takes no snow).
const OWNER_BUSH_SHADE := 0.55   # 0.45 read olive and dark in Lane A's f985ec15 picture


static func _owner_bush_material(owned: Dictionary) -> void:
	var first: Material = (owned["body"][0] as Array)[1]
	var texture: Texture2D = (first as BaseMaterial3D).albedo_texture if first is BaseMaterial3D else null

	if texture == null:
		return

	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = preload("res://src/client/shader_pool.gd").shared(FOLIAGE_SHADER.replace("tint = INSTANCE_CUSTOM.rgb;", "tint = vec3(%s);" % OWNER_BUSH_SHADE))
	material.set_shader_parameter("leaves", texture)
	material.set_shader_parameter("flutter", 0.015)   # the whole model has COLOR.a 1: stems and berries would shake as much as leaf tips

	for part in ["body", "fruit", "body_far", "fruit_far"]:
		for surface: Array in owned[part]:
			surface[1] = material


# Owner-made models (2026-10-20): a glb named like the species in user://tree_meshes/ or
# res://assets/tree_meshes/ replaces the procedural near models (<name>.glb, objects <name>_v0 ..)
# and/or far models (<name>_far.glb, objects <name>_v0_far ..), as exported by
# tools/export_tree_meshes.gd. Anything missing or unreadable keeps the procedural model; nothing
# here touches saves or the protocol. Runs on the main thread (_setup_entry): it makes nodes and meshes.
const MODEL_DIRS := ["user://tree_meshes/", "res://assets/tree_meshes/"]


func _override_models(species: String, near_meshes: Array, far_meshes: Array) -> void:
	for far in [false, true]:
		var meshes: Array = far_meshes if far else near_meshes
		var suffix: String = "_far" if far else ""

		for dir in MODEL_DIRS:
			var path: String = "%s%s%s.glb" % [dir, species, suffix]

			if not FileAccess.file_exists(path):
				continue

			var document: GLTFDocument = GLTFDocument.new()
			var state: GLTFState = GLTFState.new()

			if document.append_from_file(path, state) != OK:
				push_warning("tree mesh %s could not be read, using the built-in model" % path)
				continue

			var root: Node = document.generate_scene(state)

			if root == null:
				continue

			for v in range(meshes.size()):
				var node: Node = root.find_child("%s_v%d%s" % [species, v, suffix], true, false)

				if node is MeshInstance3D and (node as MeshInstance3D).mesh is ArrayMesh:
					var mesh: ArrayMesh = (node as MeshInstance3D).mesh
					_use_game_materials(mesh)
					meshes[v] = mesh

			root.free()
			break


# The glb carries plain stand-in materials named after the game's (bark, leaves ...): put the
# game's own shaders back so wind, back-light and moss still work.
func _use_game_materials(mesh: ArrayMesh) -> void:
	for s in range(mesh.get_surface_count()):
		var material: Material = mesh.surface_get_material(s)

		if material == null:
			continue

		# The importer renames a material that shares a name with an object ("oak" becomes "oak2").
		var key: String = material.resource_name

		while not _tree_materials.has(key) and not key.is_empty() and key[key.length() - 1].is_valid_int():
			key = key.substr(0, key.length() - 1)

		if _tree_materials.has(key):
			mesh.surface_set_material(s, _tree_materials[key])


# Makes a species' meshes from the worker's [near, far, mid] surface lists into _meshing, on the main thread, until deadline_usec (at least one mesh
# a call). Returns true once all are made. A far list that is the very same one as a near list reuses that mesh (a small plant draws one model near and far).
func _mesh_some(models: Array, deadline_usec: int) -> bool:
	if _meshing.is_empty():
		_meshing = [[], [], []]

	var made: bool = false

	for list in range(3):
		while (_meshing[list] as Array).size() < (models[list] as Array).size():
			if made and Time.get_ticks_usec() >= deadline_usec:
				return false

			var surfaces: Array = models[list][(_meshing[list] as Array).size()]
			var mesh: ArrayMesh = null

			for m in range((_meshing[0] as Array).size() if list == 1 else 0):
				if is_same(models[0][m], surfaces):
					mesh = _meshing[0][m]

			_meshing[list].append(mesh if mesh != null else TreeBuilder.to_mesh(surfaces))
			made = true

	return true


# Meshes of a list of surface lists (TreeBuilder.to_mesh), main thread only.
func _meshes_of(surface_lists: Array) -> Array:
	return surface_lists.map(func(surfaces: Array) -> ArrayMesh: return TreeBuilder.to_mesh(surfaces))


# A mesh's surfaces as [[arrays, material], ...] (main thread: reads the mesh back).
func _surfaces_of(mesh: ArrayMesh) -> Array:
	var out: Array = []

	for surface in range(mesh.get_surface_count()):
		out.append([mesh.surface_get_arrays(surface), mesh.surface_get_material(surface)])

	return out


# Builds every queued species now (tools and the preview, which have no frame budget).
func finish_setup() -> void:
	if _models_task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_models_task_id)

	_setup_step(1 << 40)


# Builds queued species until budget_usec is spent (at least one). Returns true once all are built.
func _setup_step(budget_usec: int = 4000) -> bool:
	var start: int = Time.get_ticks_usec()

	while _setup_next < _setup_queue.size():
		if not _setup_entry(_setup_queue[_setup_next], start + budget_usec):
			break      # the worker has not built this species yet, or its meshes go on next frame

		_setup_next += 1

		if Time.get_ticks_usec() - start >= budget_usec:
			break

	if _setup_next < _setup_queue.size():
		return false

	if not _setup_done:
		_setup_done = true
		_setup_queue = []
		WorkerThreadPool.wait_for_task_completion(_models_task_id)
		_models_task_id = -1
		_start_mid_task()

		# Chunks that arrived before their species were built had no crowns in the cover index.
		for chunk in _chunks.keys():
			CoverScript.add_chunk(cover, chunk, _chunks[chunk]["items"], _cover_info)

		canopy_version += 1

	return true


# Builds one species (models and look table). setup queues them; _setup_step does a few per frame
# so the welcome does not stall on all of them at once (build 233).
func _setup_entry(entry: Dictionary, deadline_usec: int = 1 << 62) -> bool:
	var height: Array = entry["height_m"]
	var reference: float = 0.5 * (float(height[0]) + float(height[1]))
	_labels[int(entry["id"])] = _label_for(entry)
	_familiarity[int(entry["id"])] = int(entry.get("familiarity", 50))
	_alikes[int(entry["id"])] = entry.get("look_alikes", [])
	_slugs[int(entry["id"])] = str(entry["name"])
	_display[int(entry["id"])] = str(entry.get("display", entry.get("name", "")))
	var kind: int = KINDS.find(str(entry["kind"]))
	var shape: String = str(entry["shape"])
	var built: bool = kind != KIND_PLANT or shape in ["grass", "reed", "fern", "flower", "shrub", "cactus", "mushroom"]
	# The models come from the worker (_models_task); wait for this species' turn.
	_models_mutex.lock()
	var models: Array = _models_ready.get(int(entry["id"]), [])
	_models_mutex.unlock()

	if models.is_empty() or (built and not _mesh_some(models, deadline_usec)):
		return false

	# The worker made plain surfaces; _mesh_some made the meshes here on the main thread, a few a frame within _setup_step's budget (at least one mesh a frame).
	var near_meshes: Array = []
	var far_meshes: Array = []
	var mid_from_builder: Array = []
	var built_near: Array = []

	if not built:
		var plain: ArrayMesh = _make_mesh(entry, reference)
		near_meshes = [plain]
		far_meshes = [plain]
	else:
		near_meshes = _meshing[0]
		far_meshes = _meshing[1]
		mid_from_builder = _meshing[2]
		_meshing = []
		built_near = near_meshes.duplicate()

		if kind != KIND_PLANT:
			_override_models(str(entry["name"]), near_meshes, far_meshes)

	_models_mutex.lock()
	_models_ready.erase(int(entry["id"]))   # the surfaces are in the meshes now (a tree's near ones also wait in _mid_wanted)
	_models_mutex.unlock()

	if OS.has_environment("FLORA_DEBUG"):
		var counts: Array = []

		for mesh in near_meshes:
			var total: int = 0

			for s in range(mesh.get_surface_count()):
				total += (mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()

			counts.append(total)

		print("FLORA_DEBUG ", entry["name"], " id=", entry["id"], " kind=", entry["kind"], " shape=", shape, " model=", entry.get("model", "-"), " height=", reference, " near_vertices=", counts, " built=", built)

	# The mid model starts as the full model; _decimate_task swaps in the simplified one when ready.
	var mid_meshes: Array = mid_from_builder if not mid_from_builder.is_empty() else near_meshes.duplicate()
	if kind == KIND_TREE and built:
		for v in range(near_meshes.size()):
			# An owner-made model (_override_models) is simplified from its own surfaces, read here on the main thread.
			_mid_wanted.append([int(entry["id"]), v, models[0][v] if is_same(near_meshes[v], built_near[v]) else _surfaces_of(near_meshes[v])])

	var c: Array = entry["color"]
	_species[int(entry["id"])] = {
		"kind": kind,
		"name": str(entry["name"]),
		"height": reference,
		"trunk": float(entry["trunk_m"]),
		"crown": float(entry["crown_m"]),
		# Hardwoods, and any species with autumn colors of its own (the
		# wardpine), take an autumn tint.
		"hardwood": str(entry["shape"]) == "broadleaf" or entry.has("autumn_colors"),
		"tinted": built,
		"near": near_meshes,
		"mid": mid_meshes,
		"far": far_meshes,
		"shape": shape,
		"season_row": {"kind": str(entry["kind"]), "shape": shape, "season": entry.get("season", []), "height_m": entry["height_m"]},
		"log": str(entry.get("model", "")) == "fallen_log" and not (str(entry["name"]) in ["old_stump", "dead_tree"]),   # the dead tree stands (tree_builder _snag)
		"snag": TreeTrunks.is_snag(entry),   # a standing dead tree: blocks like a tree (its own trunk collider)
		"column": str(entry.get("model", "")) == "succulent" and str(entry["name"]) == "cactus",   # the column cactus is not undergrowth: it blocks (Dave 12 Dec 2026)
		"crown_m": float(entry["crown_m"]),
		"glows": entry.has("glow") or entry.has("leaf_glow"),
		"tint": _plant_tint(entry, c),
	}

	if entry.has("near_m") and kind != KIND_TREE:
		_species[int(entry["id"])]["close_m"] = float(entry["near_m"])   # data/tables/flora.json "near_m": full model only this close (default: the kind's near distance)
		_close_ms[float(entry["near_m"])] = true

	if entry.has("mid_m") and not mid_from_builder.is_empty() and entry.has("near_m") and kind != KIND_TREE:
		_species[int(entry["id"])]["mid_m"] = float(entry["mid_m"])   # flora.json "mid_m": the full model only within this, the mid model out to near_m, the far model beyond
		_close_ms[float(entry["mid_m"])] = true

	if str(entry.get("model", "")) == "wildflower" and TreeBuilder.WILDFLOWER_LOOKS.has(str(entry["name"])):
		_species[int(entry["id"])]["far_flower"] = TreeBuilder.WILDFLOWER_LOOKS[str(entry["name"])]["petal"]   # the far dot is the petal colour

	if entry.has("young_below_m"):
		_species[int(entry["id"])]["young_below"] = float(entry["young_below_m"])

	if entry.has("leaf_glow"):
		_species[int(entry["id"])]["leaf_glow"] = true

	if entry.has("glow"):
		var g: Array = entry["glow"]
		_species[int(entry["id"])]["glow"] = Color(float(g[0]), float(g[1]), float(g[2]))
		_species[int(entry["id"])]["glow_energy"] = float(entry.get("glow_energy", 2.0))
		_species[int(entry["id"])]["glow_height"] = float(entry.get("glow_height", 0.0))   # light height, fraction of the tree

	if entry.has("autumn_colors"):
		var palette: Array[Color] = []
		for ac in entry["autumn_colors"]:
			palette.append(Color(float(ac[0]), float(ac[1]), float(ac[2])))
		_species[int(entry["id"])]["autumn"] = palette

	if entry.has("young_color"):
		var yc: Array = entry["young_color"]
		_species[int(entry["id"])]["young_tint"] = _plant_tint(entry, yc)
		_species[int(entry["id"])]["young_m"] = entry.get("young_m", [4.0, 15.0])
	return true

func _make_tree_materials() -> void:
	var foliage: Shader = preload("res://src/client/shader_pool.gd").shared(FOLIAGE_SHADER)
	var bark: Shader = preload("res://src/client/shader_pool.gd").shared(BARK_SHADER)
	_tree_materials = {}
	var bark_material: ShaderMaterial = ShaderMaterial.new()
	bark_material.shader = bark
	bark_material.set_shader_parameter("bark", _load_texture("res://assets/trees/bark.png"))
	bark_material.set_shader_parameter("bark_normal", _load_texture("res://assets/trees/bark_normal.png"))
	_tree_materials["bark"] = bark_material
	var pine_material: ShaderMaterial = ShaderMaterial.new()
	pine_material.shader = bark
	pine_material.set_shader_parameter("bark", _load_texture("res://assets/trees/bark_pine.png"))
	pine_material.set_shader_parameter("bark_normal", _load_texture("res://assets/trees/bark_pine_normal.png"))
	_tree_materials["pine_bark"] = pine_material
	var birch_material: ShaderMaterial = ShaderMaterial.new()
	birch_material.shader = bark
	birch_material.set_shader_parameter("bark", _load_texture("res://assets/trees/bark_birch.png"))
	_tree_materials["birch_bark"] = birch_material
	var smooth_material: ShaderMaterial = ShaderMaterial.new()
	smooth_material.shader = bark
	smooth_material.set_shader_parameter("bark", _load_texture("res://assets/trees/bark_smooth.png"))
	_tree_materials["smooth_bark"] = smooth_material
	var fruit_shader: Shader = preload("res://src/client/shader_pool.gd").shared(FRUIT_SHADER)
	var fruit_material: ShaderMaterial = ShaderMaterial.new()
	fruit_material.shader = fruit_shader
	_tree_materials["fruit"] = fruit_material
	var petal_shader: Shader = preload("res://src/client/shader_pool.gd").shared(PETAL_SHADER)
	var petal_material: ShaderMaterial = ShaderMaterial.new()
	petal_material.shader = petal_shader
	_tree_materials["petal"] = petal_material
	var far_flower_shader: Shader = preload("res://src/client/shader_pool.gd").shared(FAR_FLOWER_SHADER)
	_far_flower_material = ShaderMaterial.new()
	_far_flower_material.shader = far_flower_shader
	_far_flower_material.set_shader_parameter("fade_in_start", FAR_FLOWER_IN_M[0])
	_far_flower_material.set_shader_parameter("fade_in_end", FAR_FLOWER_IN_M[1])
	_far_flower_fade()
	_far_flower_material.set_shader_parameter("min_px", FAR_FLOWER_MIN_PX)
	_far_flower_mesh = QuadMesh.new()
	_far_flower_mesh.size = Vector2.ONE
	_far_flower_mesh.material = _far_flower_material
	var chrome: Shader = preload("res://src/client/shader_pool.gd").shared(CHROME_SHADER)
	var chrome_material: ShaderMaterial = ShaderMaterial.new()
	chrome_material.shader = chrome
	_tree_materials["chrome"] = chrome_material
	var ember: Shader = preload("res://src/client/shader_pool.gd").shared(EMBER_SHADER)
	var ember_material: ShaderMaterial = ShaderMaterial.new()
	ember_material.shader = ember
	ember_material.set_shader_parameter("bark", _load_texture("res://assets/trees/bark.png"))
	_tree_materials["ember"] = ember_material
	var greens: Shader = preload("res://src/client/shader_pool.gd").shared(GREENS_SHADER)
	var greens_material: ShaderMaterial = ShaderMaterial.new()
	greens_material.shader = greens
	_tree_materials["greens"] = greens_material
	var berry: Shader = preload("res://src/client/shader_pool.gd").shared(BERRY_SHADER)
	var berry_material: ShaderMaterial = ShaderMaterial.new()
	berry_material.shader = berry
	_tree_materials["berry"] = berry_material
	var fungus: Shader = preload("res://src/client/shader_pool.gd").shared(FUNGUS_SHADER)
	var fungus_material: ShaderMaterial = ShaderMaterial.new()
	fungus_material.shader = fungus
	_tree_materials["fungus"] = fungus_material
	_apply_fruit_grow()

	for pair in [["broad", "res://assets/trees/leaf_broad.png"], ["conifer", "res://assets/trees/leaf_conifer.png"], ["palm", "res://assets/trees/leaf_palm.png"], ["fern", "res://assets/trees/leaf_fern.png"], ["herb", "res://assets/trees/leaf_herb.png"], ["grass", "res://assets/grass/grass_tall.png"], ["twig", "res://assets/trees/twig_birch.png"], ["oak", "res://assets/trees/leaf_oak.png"], ["willow", "res://assets/trees/leaf_willow.png"], ["rowan", "res://assets/trees/leaf_rowan.png"], ["maple", "res://assets/trees/leaf_maple.png"], ["witness", "res://assets/trees/leaf_witness.png"]]:
		var material: ShaderMaterial = ShaderMaterial.new()
		material.shader = foliage
		material.set_shader_parameter("leaves", _load_texture(pair[1]))
		if LEAF_NORMALS.has(pair[0]):
			material.set_shader_parameter("leaf_normal", _load_texture(str(pair[1]).replace(".png", "_normal.png")))
		if LEAF_MIPMAPS.has(pair[0]):
			material.set_shader_parameter("mip_keep", LEAF_MIP_KEEP)
		_tree_materials[pair[0]] = material
	_apply_relief()

	# Conifer boughs hang from the trunk, so they sway less; palms sway more.
	_tree_materials["conifer"].set_shader_parameter("sway", 0.006)
	_tree_materials["conifer"].set_shader_parameter("backlight", 0.25)   # needles are denser
	_tree_materials["palm"].set_shader_parameter("sway", 0.02)
	_tree_materials["fern"].set_shader_parameter("sway", 0.02)       # ground fern fronds (tools/make_leaf_fern.py), swaying like the palm card they replaced
	_tree_materials["grass"].set_shader_parameter("sway", 0.09)
	_tree_materials["grass"].set_shader_parameter("flutter", 0.01)
	_tree_materials["grass"].set_shader_parameter("backlight", 0.3)
	_tree_materials["twig"].set_shader_parameter("backlight", 0.0)   # bare twigs are solid wood
	_tree_materials["witness"].set_shader_parameter("veins", _load_texture("res://assets/trees/leaf_witness_veins.png"))
	_tree_materials["witness"].set_shader_parameter("glow", Color(0.6, 0.04, 1.0))         # violet vein lines: on screen 0.5, 0.06 measured 254 degrees and 0.72, 0.05 measured 276; Dave's picture 269 (tools/score_witness_night.py)
	_tree_materials["witness"].set_shader_parameter("glow_core", Color(0.92, 0.78, 1.0))   # near white at the very centre: Dave's line cores measure saturation 0.24, brightness 0.93
	_tree_materials["witness"].set_shader_parameter("core_boost", 1.6)                     # line centres measured 0.65 to 0.69 bright against Dave's 0.93 (the mask's core was under a texel wide until 26 Nov)
	_tree_materials["witness"].set_shader_parameter("glow_energy", WITNESS_GLOW_NIGHT)   # set_day_sky turns it down by day


# A painted texture, imported by the editor or else read straight from the file.
static func _load_texture(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		var imported: Texture2D = load(path) as Texture2D

		if imported != null:
			return imported

	var image: Image = Image.load_from_file(ProjectSettings.globalize_path(path))

	if image == null:
		image = Image.create(4, 4, false, Image.FORMAT_RGBA8)
		image.fill(Color(0.5, 0.6, 0.4, 1.0))

	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


# "Hemlock (Toxic)": the display name, with the first listed property as a note.
# The look-at name of a species: its display name, with a warning in brackets when it has one ("Foxglove (Toxic)", "Nettle (Stings)"). Other
# properties (a remedy, a use) are for the encyclopedia, not the hover line (Jamie, 10 Nov 2026: an olive read "Olive (Cough remedy)").
const WARNING_PROPERTIES := ["toxic", "stings"]


static func _label_for(entry: Dictionary) -> String:
	var text: String = str(entry.get("display", entry.get("name", "Plant")))

	for property in entry.get("properties", []):
		if WARNING_PROPERTIES.has(str(property)):
			return text + " (%s)" % str(property).replace("_", " ").capitalize()

	return text


const CROP_VIEW_M := 40.0   # PROVISIONAL CL-1: a garden crop's model is drawn within this distance


# A garden crop's look (CropLook.build; Dave play test 19 Nov 2026: tilled-bed seedlings showed as green boxes, though "they have a model in the game"): the wild
# plant of the crop's name (flora.json), its own full model and leaf tint as the wild ones draw, one at each of `spots` (local to the bed, on its soil), `share` of
# its usual height, each turned its own way. null when no wild plant has that name or its model is not built yet (models_ready says whether to ask again).
var _young_bushes: Dictionary = {}   # species id -> an owner-made bush without its berries (crop_model, garden stages before ripe)


func crop_model(crop: String, share: float, spots: Array, ripe: bool = true) -> Node3D:
	var id: Variant = _slugs.find_key(crop)

	if id == null or not _species.has(int(id)) or spots.is_empty():
		return null

	var info: Dictionary = _species[int(id)]
	var multimesh: MultiMesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = bool(info["tinted"])
	multimesh.mesh = (info["near"] as Array)[0]

	if not ripe and TreeBuilder.owner_bushes.has(str(info["name"])):
		# A young garden bush (Dave 10 Dec 2026: "they should grow into nice big bushes over time") has no berries until it is ripe: the body only.
		if not _young_bushes.has(int(id)):
			var row: Dictionary = {"name": str(info["name"]), "season": (info["season_row"] as Dictionary)["season"]}
			_young_bushes[int(id)] = TreeBuilder.to_mesh(TreeBuilder.build_surfaces(row, float(info["height"]), 0, false, _tree_materials, "", true))
		multimesh.mesh = _young_bushes[int(id)]
	multimesh.instance_count = spots.size()
	var tint: Color = info["tint"]

	for n in spots.size():
		multimesh.set_instance_transform(n, Transform3D(Basis(Vector3.UP, float(n) * 2.4).scaled(Vector3.ONE * share), spots[n]))

		if multimesh.use_custom_data:
			multimesh.set_instance_custom_data(n, Color(tint.r, tint.g, tint.b, 0.0))   # a: no glow, nothing picked

	var draw: MultiMeshInstance3D = MultiMeshInstance3D.new()
	draw.multimesh = multimesh
	draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # as the wild plants
	draw.visibility_range_end = minf(view_m[KIND_PLANT], CROP_VIEW_M)   # every crop is the full model (no mid or far one): drawn only this close
	return draw


# True once every species' models are built (crop_model can then answer for every wild plant).
func models_ready() -> bool:
	return _setup_done


func label_of(species_id: int) -> String:
	return str(_labels.get(species_id, ""))


# The base percent chance a character already knows this species on sight.
func familiarity_of(species_id: int) -> int:
	return int(_familiarity.get(species_id, 50))


# Display names of the species this one might be mistaken for (the table's
# look_alikes), or other species of the same kind when none are listed.
func lookalikes(species_id: int) -> Array:
	var names: Array = []

	for slug in _alikes.get(species_id, []):
		for id in _display:
			if _slugs.get(id, "") == slug:
				names.append(str(_display[id]))

	if not names.is_empty() or not _species.has(species_id):
		return names

	var kind: int = int(_species[species_id]["kind"])

	for id in _species:
		if id != species_id and int(_species[id]["kind"]) == kind:
			names.append(str(_display.get(id, "")))

	return names


# The species id of the shrub, plant or tree standing nearest `point` within
# `radius` metres (-1 when none).
func species_near(point: Vector3, radius: float) -> int:
	var chunk: Vector2i = Vector2i(int(floor(point.x / chunk_m)), int(floor(point.z / chunk_m)))

	if not _chunks.has(chunk):
		return -1

	var items: Dictionary = _chunks[chunk]["items"]
	var best: float = radius * radius
	var found: int = -1
	var positions: PackedVector3Array = items["positions"]
	var ids: PackedInt32Array = items["ids"]

	for n in range(positions.size()):
		var d: Vector3 = positions[n] - point
		var squared: float = d.x * d.x + d.z * d.z + 0.25 * d.y * d.y

		if squared < best and not picked_gone(chunk, ids[n]):   # a picked plant not drawn is not there to name or pick
			best = squared
			found = ids[n] >> 16

	return found


# The nearest plant instance to a point as [chunk, id], or [] when none is within `radius` (species_near, but which one).
func instance_near(point: Vector3, radius: float) -> Array:
	var chunk: Vector2i = Vector2i(int(floor(point.x / chunk_m)), int(floor(point.z / chunk_m)))

	if not _chunks.has(chunk):
		return []

	var items: Dictionary = _chunks[chunk]["items"]
	var best: float = radius * radius
	var found: int = -1
	var positions: PackedVector3Array = items["positions"]
	var ids: PackedInt32Array = items["ids"]

	for n in range(positions.size()):
		var d: Vector3 = positions[n] - point
		var squared: float = d.x * d.x + d.z * d.z + 0.25 * d.y * d.y

		if squared < best and not picked_gone(chunk, ids[n]):   # a picked plant not drawn is not there to name or pick
			best = squared
			found = ids[n]

	return [] if found < 0 else [chunk, found]


# Counts the plumed tall-grass plants of a chunk into 2 m cells (delta +1 when the chunk comes, -1 when it goes).
func _mark_plumes(chunk: Vector2i, items: Dictionary, delta: int) -> void:
	var ids: PackedInt32Array = items.get("ids", PackedInt32Array())
	var positions: PackedVector3Array = items.get("positions", PackedVector3Array())

	for n in range(ids.size()):
		var slug: String = str(_slugs.get(int(ids[n]) >> 16, ""))

		if slug != "tall_grass" and slug != "thatch_grass":
			continue

		var cell: Vector2i = Vector2i(int(floor(positions[n].x / 2.0)), int(floor(positions[n].z / 2.0)))
		var now: int = int(_plume_cells.get(cell, 0)) + delta

		if now <= 0:
			_plume_cells.erase(cell)
		else:
			_plume_cells[cell] = now


# True when a plumed tall-grass plant stands within about 2 m of the point (its own 2 m cell or a neighbour): the ground grass is thinned there.
func near_plume(x: float, z: float) -> bool:
	if _plume_cells.is_empty():
		return false

	var cx: int = int(floor(x / 2.0))
	var cz: int = int(floor(z / 2.0))

	for dz in range(-1, 2):
		for dx in range(-1, 2):
			if _plume_cells.has(Vector2i(cx + dx, cz + dz)):
				return true

	return false


# The chunks to have, nearest first: every chunk within tree view distance.
func wanted_chunks(from_position: Vector3) -> Array:
	var reach: int = int(ceil(view_m[KIND_TREE] / chunk_m))
	var center: Vector2i = Vector2i(int(floor(from_position.x / chunk_m)), int(floor(from_position.z / chunk_m)))
	var list: Array = []

	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var chunk: Vector2i = center + Vector2i(dx, dz)
			var distance: float = _distance(chunk, from_position)

			if distance <= view_m[KIND_TREE]:
				list.append([distance, chunk])

	list.sort_custom(func(a, b): return a[0] < b[0])
	return list.map(func(entry): return entry[1])


func has_chunk(chunk: Vector2i) -> bool:
	return _chunks.has(chunk)


# The chunks held now.
func held_chunks() -> Array:
	return _chunks.keys()


const EASE_STEPS := 3                  # a moved water surface reaches its new level in this many redraws
const EASE_STEP_MSEC := 150
const EASE_MIN_M := 0.02              # levels that moved less than this just jump
var water_ease: bool = true           # off at Low: a chunk's water jumps to the new level (set by the quality setting)
var _ease: Dictionary = {}            # chunk -> {"old", "new", "step", "next_msec"}


# Species facts for the cover query: [kind, crown_m, reference height], empty when unknown.
func _cover_info(species_id: int) -> Array:
	var info: Dictionary = _species.get(species_id, {})
	return [] if info.is_empty() else [int(info["kind"]), float(info.get("crown", 0.0)), float(info["height"]), CoverScript.is_deciduous(str(_slugs.get(species_id, "")))]


# Redraws only a held chunk's water (the simulated water moved). Owner (2026-10-20): the water
# eases to its new levels over a few redraws instead of jumping; only chunks whose levels
# moved are redrawn more than once, and nothing runs while the water is still.
func set_water(chunk: Vector2i, water: Dictionary) -> void:
	var entry: Dictionary = _chunks.get(chunk, {})

	if entry.is_empty():
		return

	_ease.erase(chunk)
	entry["water_in"] = int(entry.get("water_in", 0)) + 1      # for water_dump_text: how many water patches this chunk has had, and when the last came
	entry["water_in_msec"] = Time.get_ticks_msec()
	var old: Dictionary = entry.get("grid", {})
	WaterGridScript.steady_edges(old, water)

	# The liquid sheets are drawn once per update (no easing steps): each step rebuilt the chunk image on the main thread every frame (lag near rivers).
	if water_ease and not LIQUID_CHUNKS and WaterGridScript.moved(old, water, EASE_MIN_M):
		_ease[chunk] = {"old": old, "new": water, "step": 1, "next_msec": Time.get_ticks_msec() + EASE_STEP_MSEC}
		_draw_water(chunk, entry, WaterGridScript.blend(old, water, 1.0 / float(EASE_STEPS)))
		return

	_draw_water(chunk, entry, water)


func _ease_water() -> void:
	var now: int = Time.get_ticks_msec()

	for chunk in _ease.keys():
		var job: Dictionary = _ease[chunk]
		var entry: Dictionary = _chunks.get(chunk, {})

		if entry.is_empty():
			_ease.erase(chunk)
			continue

		if now < int(job["next_msec"]):
			continue

		job["step"] = int(job["step"]) + 1
		job["next_msec"] = now + EASE_STEP_MSEC

		if int(job["step"]) >= EASE_STEPS:
			_ease.erase(chunk)
			_draw_water(chunk, entry, job["new"])
		else:
			_draw_water(chunk, entry, WaterGridScript.blend(job["old"], job["new"], float(job["step"]) / float(EASE_STEPS)))

		# One chunk's mesh per frame keeps the cost flat.
		return


# The ice cover on still water (src/shared/ice.gd; the same number everywhere). From
# Ice.WALK_COVER up, each chunk's pond and lake water gets a flat collider at the water level, so a
# person walks on it and can never fall through (owner, 2026-10-21). Redrawn when it crosses that line.
var ice_cover: float = 0.0
var _ice_bears: bool = false


func set_ice_cover(value: float) -> void:
	ice_cover = value

	if _water_material != null:
		_water_material.set_shader_parameter("ice", value)

	var bears: bool = IceScript.bears(value)

	if bears == _ice_bears:
		return

	_ice_bears = bears

	for chunk in _chunks:
		var entry: Dictionary = _chunks[chunk]
		_draw_ice(chunk, entry, entry.get("grid", {}))


# Ice walk feel (ice_walk_feel.md section 5): the thaw moat in collider cells; the sheets are rebuilt when it changes.
var _ice_moat: int = 0


func set_ice_moat(moat: int) -> void:
	if moat == _ice_moat:
		return

	_ice_moat = moat

	if not _ice_bears:
		return

	for chunk in _chunks:
		var entry: Dictionary = _chunks[chunk]
		_draw_ice(chunk, entry, entry.get("grid", {}))


func _draw_ice(chunk: Vector2i, entry: Dictionary, water: Dictionary) -> void:
	var old: StaticBody3D = entry.get("ice")

	if old != null:
		old.queue_free()
		entry["ice"] = null

	if not _ice_bears or int(water.get("wet", 0)) == 0:
		return

	var triangles: PackedVector3Array = WaterGridScript.ice_triangles(water, _ice_moat)

	if triangles.is_empty():
		return

	var shape: ConcavePolygonShape3D = ConcavePolygonShape3D.new()
	shape.set_faces(triangles)
	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.shape = shape
	var body: StaticBody3D = StaticBody3D.new()
	body.collision_layer = 2        # the ice layer: a swimmer's ground ray (layer 1) does not see it
	body.collision_mask = 0
	body.add_child(collision)
	body.position = Vector3(float(chunk.x) * chunk_m, 0.0, float(chunk.y) * chunk_m)
	add_child(body)
	entry["ice"] = body


func _draw_water(chunk: Vector2i, entry: Dictionary, water: Dictionary) -> void:
	var old: MeshInstance3D = entry.get("water")

	# The new surface goes into the SAME node (Dave 2026-10-23, lake surface flickering): freeing the old node and adding a new one drew both
	# for a frame (queue_free works at the end of the frame), a flash on the clear water each time a chunk was redrawn.
	if old != null:
		water_chunks -= 1
		water_cells -= old.mesh.surface_get_array_index_len(0) / 6

	entry["grid"] = water
	var mesh: ArrayMesh = null

	if int(water.get("wet", 0)) > 0 and not LIQUID_CHUNKS:
		mesh = water["mesh"] if water.has("mesh") else WaterGridScript.build_mesh(water, _water_material)

	if mesh != null and mesh.get_surface_count() > 0:
		var draw: MeshInstance3D = old

		if draw == null:
			draw = MeshInstance3D.new()
			draw.position = Vector3(float(chunk.x) * chunk_m, 0.0, float(chunk.y) * chunk_m)
			draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			draw.add_to_group("water_draw")
			add_child(draw)

		draw.mesh = mesh
		draw.visible = not water_hidden
		entry["water"] = draw
		water_chunks += 1
		@warning_ignore("integer_division")
		water_cells += mesh.surface_get_array_index_len(0) / 6
	elif old != null:
		old.queue_free()
		entry["water"] = null

	_draw_liquid(chunk, entry, water)
	_draw_ice(chunk, entry, water)
	_draw_falls(chunk, entry, water)


# Owner (2026-10-20, Dave, builds 281 at x1 and x10): the fall ribbons drawn over the running
# water looked fake, patchy and misaligned with the real water. At the x10 start flow the sim's
# own water runs down the drops, so water over a drop is shown only by the water surface. The
# fall finder still feeds the list below (sound, mist, spray, wet rock); only the ribbon
# meshes, their splash and foam strips are not drawn. Set true to bring them back.
const DRAW_FALL_RIBBONS := false   # Dave 2 Nov 2026: the fall ribbon panels are the old look; the liquid sheet draws the falling water itself


# The chunk's fall columns (water_falls.gd): kept while the same mesh is still the right one.
func _draw_falls(chunk: Vector2i, entry: Dictionary, water: Dictionary) -> void:
	var mesh: ArrayMesh = water.get("falls_mesh")

	if mesh == null and DRAW_FALL_RIBBONS and not water.get("falls", []).is_empty():
		mesh = WaterFallsScript.build_mesh(water["falls"], fall_cap)

	var old: MeshInstance3D = entry.get("falls")

	if old != null and old.mesh == mesh:
		return

	if old != null:
		falls_drawn -= old.mesh.get_surface_count()
		old.queue_free()
		entry["falls"] = null

	if mesh == null or mesh.get_surface_count() == 0:
		return

	var draw: MeshInstance3D = MeshInstance3D.new()
	draw.mesh = mesh
	draw.position = Vector3(float(chunk.x) * chunk_m, 0.0, float(chunk.y) * chunk_m)
	draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	draw.extra_cull_margin = 30.0
	draw.visibility_range_end = FALL_VIEW_M
	draw.visible = bool(entry.get("ground", true))
	draw.set_surface_override_material(0, _fall_material)

	if mesh.get_surface_count() > 1:
		draw.set_surface_override_material(1, _splash_material)
		draw.set_surface_override_material(2, _foam_material)

	add_child(draw)
	entry["falls"] = draw
	falls_drawn += mesh.get_surface_count()


# Every fall in the held chunks, for other systems (mist, wet rock and moss on the walls,
# sound): [{"id": int, "top": Vector3, "base": Vector3, "pool": float, "flow": m3/s, "width": m}] in
# world coordinates; the id is stable while the fall's chunk is held and its water unchanged.
func fall_list() -> Array:
	var list: Array = []

	for chunk in _chunks:
		for n in range(_chunks[chunk].get("grid", {}).get("falls", []).size()):
			var fall: Dictionary = _chunks[chunk]["grid"]["falls"][n]
			var points: PackedVector3Array = fall["points"]
			var corner: Vector3 = Vector3(float(chunk.x) * chunk_m, 0.0, float(chunk.y) * chunk_m)
			list.append({"id": (chunk.x * 73856093) ^ (chunk.y * 19349663) ^ (n * 83492791), "top": points[0] + corner, "base": points[points.size() - 1] + corner, "pool": float(fall.get("pool", points[points.size() - 1].y)), "flow": float(fall["flow"]), "width": float(fall["width"])})

	return list


# A water grid may carry its drawing already built under "mesh" (made on a worker
# thread by the client, see terrain_client.gd _decode_in).
# Sets a chunk's items (as from FloraPlacer.chunk_items or decode).
func set_chunk(chunk: Vector2i, items: Dictionary, from_position: Vector3, water: Dictionary = {}, full: bool = true) -> void:
	drop_chunk(chunk)
	canopy_version += 1
	var entry: Dictionary = {"items": items, "level": -1, "node": null, "water": null, "grid": water, "full": full, "ground": _ground_here(chunk)}
	_chunks[chunk] = entry
	_mark_plumes(chunk, items, 1)
	_filter_cleared(chunk, false)
	CoverScript.add_chunk(cover, chunk, items, _cover_info)

	if int(water.get("wet", 0)) > 0 and not LIQUID_CHUNKS:
		var mesh: ArrayMesh = water["mesh"] if water.has("mesh") else WaterGridScript.build_mesh(water, _water_material)

		if mesh.get_surface_count() > 0:
			var draw: MeshInstance3D = MeshInstance3D.new()
			draw.mesh = mesh
			draw.position = Vector3(float(chunk.x) * chunk_m, 0.0, float(chunk.y) * chunk_m)
			draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			draw.visible = not water_hidden
			draw.add_to_group("water_draw")
			add_child(draw)
			entry["water"] = draw
			water_chunks += 1
			@warning_ignore("integer_division")
			water_cells += mesh.surface_get_array_index_len(0) / 6

	_draw_liquid(chunk, entry, water)
	_draw_ice(chunk, entry, water)
	_draw_falls(chunk, entry, water)
	_refresh(chunk, from_position)


# The lake or river surface level at a point (NAN where there is none).
func water_level_at(x: float, z: float) -> float:
	var chunk: Vector2i = Vector2i(int(floor(x / chunk_m)), int(floor(z / chunk_m)))
	var grid: Dictionary = _chunks.get(chunk, {}).get("grid", {})

	if int(grid.get("wet", 0)) == 0:
		return NAN

	var spacing: float = float(grid["spacing"])
	var count: int = int(grid["count"])
	var fx: float = (x - float(chunk.x) * chunk_m) / spacing
	var fz: float = (z - float(chunk.y) * chunk_m) / spacing
	var i0: int = clampi(int(floor(fx)), 0, count - 1)
	var j0: int = clampi(int(floor(fz)), 0, count - 1)
	var best: float = NAN

	# The highest wet corner of the square the point is in (a single nearest corner
	# missed the water at the bottom of a steep pond).
	for j in range(j0, mini(j0 + 2, count)):
		for i in range(i0, mini(i0 + 2, count)):
			var level: float = float(grid["levels"][j * count + i])

			if not is_nan(level) and (is_nan(best) or level > best):
				best = level

	return best


# The lake or river level at the grid corner nearest a point (NAN when that corner is dry). Unlike water_level_at (the highest wet corner of
# the square, which reaches up to a whole spacing past the water), this ends about half a spacing past the last wet corner, close to the
# real water's edge: the grass reads its distance to the water from it (grass_view.gd, lush growth by water).
func water_level_nearest(x: float, z: float) -> float:
	var chunk: Vector2i = Vector2i(int(floor(x / chunk_m)), int(floor(z / chunk_m)))
	var grid: Dictionary = _chunks.get(chunk, {}).get("grid", {})

	if int(grid.get("wet", 0)) == 0:
		return NAN

	var spacing: float = float(grid["spacing"])
	var count: int = int(grid["count"])
	var i: int = clampi(int(round((x - float(chunk.x) * chunk_m) / spacing)), 0, count - 1)
	var j: int = clampi(int(round((z - float(chunk.y) * chunk_m) / spacing)), 0, count - 1)
	return float(grid["levels"][j * count + i])

# The water surface at a point (wading, swimming, drinking, footsteps, the view under water): the water a player sees there. The live window's sheet where
# it draws water, else this chunk's liquid sheet where it draws (LiquidSurface.drawn_surface: the same image and the same least depth as the shader),
# NAN where neither draws. The 8 m wet corners alone (the old rule, kept where a chunk has no sheet image) disagreed with the drawing at shores: a
# lake 4.5 m deep beside its shore points was dry to the player, who walked on the bed under the drawn water (x 65012 z 82328), and a thin steep brook
# blended into 1.9 m of water a player swam in with nothing drawn (x 54264 z 72300) (physical world audit, 23 Nov 2026, world_audit --shores). The
# sheet is drawn under the ground where the water ends, so a caller sets this against the ground (depth = surface - ground) as before; one that only
# asks whether water is there reads water_wet_at. Not read: a dig region's 2 m sheet (Sullivan water), where the 8 m sheets are read under it.
func water_surface_at(x: float, z: float) -> float:
	var live: float = LiquidSurface.drawn_surface(_live_image, _live_corner, _live_cell_m, x, z)

	if not is_nan(live):
		return live

	var chunk: Vector2i = Vector2i(int(floor(x / chunk_m)), int(floor(z / chunk_m)))
	return grid_surface_at(_chunks.get(chunk, {}).get("grid", {}), Vector2(float(chunk.x) * chunk_m, float(chunk.y) * chunk_m), x, z)


# Whether there is water at a point, for what only asks that (the water's sounds and its kind, ambient life by water, trail prints on wet ground): the
# wet corners of the 8 m square blended, NAN when half the square or less is wet. water_surface_at also finds the sheet where it runs on under a bank
# (depth 0 there), which would move those (gate review 23 Nov 2026: a brook counted as a river, a dry bank as water to stand in).
func water_wet_at(x: float, z: float) -> float:
	var chunk: Vector2i = Vector2i(int(floor(x / chunk_m)), int(floor(z / chunk_m)))
	return grid_surface_at(_chunks.get(chunk, {}).get("grid", {}), Vector2(float(chunk.x) * chunk_m, float(chunk.y) * chunk_m), x, z, false)


# A chunk's water surface at (x, z) from its grid (`corner` the chunk's world x, z): its liquid sheet where that draws (`drawn`), else (no sheet image:
# the old look, a preview; or not `drawn`) the wet corners of the 8 m square blended, NAN when half the square or less is wet. world_audit --shores
# reads it too.
static func grid_surface_at(grid: Dictionary, corner: Vector2, x: float, z: float, drawn: bool = true) -> float:
	if int(grid.get("wet", 0)) == 0:
		return NAN

	var spacing: float = float(grid["spacing"])
	var count: int = int(grid["count"])
	var sheet: Image = grid.get("liquid_image") if LIQUID_CHUNKS and drawn else null

	if sheet != null:
		return LiquidSurface.drawn_surface(sheet, corner, spacing * float(count - 1) / float(maxi(sheet.get_width() - 1, 1)), x, z)

	var fx: float = (x - corner.x) / spacing
	var fz: float = (z - corner.y) / spacing
	var i0: int = clampi(int(floor(fx)), 0, count - 2)
	var j0: int = clampi(int(floor(fz)), 0, count - 2)
	var tx: float = clampf(fx - float(i0), 0.0, 1.0)
	var tz: float = clampf(fz - float(j0), 0.0, 1.0)
	var total: float = 0.0
	var weight: float = 0.0

	for c in range(4):
		var i: int = i0 + (c & 1)
		var j: int = j0 + (c >> 1)
		var level: float = float(grid["levels"][j * count + i])

		if is_nan(level):
			continue

		var w: float = (tx if c & 1 else 1.0 - tx) * (tz if c >> 1 else 1.0 - tz) + 0.0001
		total += level * w
		weight += w

	# One wet corner up to 8 m away is not water under the feet: need more than half the square wet.
	return total / weight if weight > 0.5 else NAN


# For Esc > Admin > Dump water here: what this client holds for the water at a point (the patch's grid values round it, how many patches
# the chunk has had and how long ago the last one came), to set beside the server's dump of the same spot (dry river, 2026-10-23).
func water_dump_text(x: float, z: float) -> String:
	var chunk: Vector2i = Vector2i(int(floor(x / chunk_m)), int(floor(z / chunk_m)))
	var entry: Dictionary = _chunks.get(chunk, {})

	if entry.is_empty():
		return "client water at x %.0f z %.0f: chunk %s is not held" % [x, z, str(chunk)]

	var grid: Dictionary = entry.get("grid", {})
	var lines: PackedStringArray = PackedStringArray()
	lines.append("client water at x %.1f z %.1f: chunk %s, patches received %d, last %.1f s ago, wet cells %d, surface_at %.2f, level_at %.2f" % [x, z, str(chunk), int(entry.get("water_in", 0)), float(Time.get_ticks_msec() - int(entry.get("water_in_msec", 0))) / 1000.0, int(grid.get("wet", 0)), water_surface_at(x, z), water_level_at(x, z)])

	if int(grid.get("wet", 0)) > 0:
		var spacing: float = float(grid["spacing"])
		var count: int = int(grid["count"])
		var ci: int = clampi(int(floor((x - float(chunk.x) * chunk_m) / spacing)), 0, count - 1)
		var cj: int = clampi(int(floor((z - float(chunk.y) * chunk_m) / spacing)), 0, count - 1)
		lines.append("grid spacing %.1f m, count %d, point square %d,%d; levels (rows z, columns x, nan = dry):" % [spacing, count, ci, cj])

		for j in range(maxi(cj - 3, 0), mini(cj + 5, count)):
			var row: PackedStringArray = PackedStringArray()

			for i in range(maxi(ci - 3, 0), mini(ci + 5, count)):
				row.append("%.2f" % float(grid["levels"][j * count + i]))

			lines.append("z %.0f: %s" % [float(chunk.y) * chunk_m + float(j) * spacing, " ".join(row)])

	return "\n".join(lines)


# The speed of the water current (m/s) at the nearest wet grid point, -1 where there is no water
# or the chunk carries no current. Cheap: one chunk lookup and one point (used by the water sounds).
func water_speed_at(x: float, z: float) -> float:
	var chunk: Vector2i = Vector2i(int(floor(x / chunk_m)), int(floor(z / chunk_m)))
	var grid: Dictionary = _chunks.get(chunk, {}).get("grid", {})

	if int(grid.get("wet", 0)) == 0:
		return -1.0

	var vel: PackedFloat32Array = grid.get("vel", PackedFloat32Array())
	var spacing: float = float(grid["spacing"])
	var count: int = int(grid["count"])
	var i: int = clampi(int(round((x - float(chunk.x) * chunk_m) / spacing)), 0, count - 1)
	var j: int = clampi(int(round((z - float(chunk.y) * chunk_m) / spacing)), 0, count - 1)
	var n: int = j * count + i

	if vel.size() != count * count * 2 or is_nan(float(grid["levels"][n])):
		return -1.0

	return Vector2(vel[n * 2], vel[n * 2 + 1]).length()


func drop_chunk(chunk: Vector2i) -> void:
	_ease.erase(chunk)
	_plan_wait.erase(chunk)
	var entry: Dictionary = _chunks.get(chunk, {})

	if entry.is_empty():
		return

	canopy_version += 1
	_clear_node(entry)
	_clear_colliders(entry)
	cover.remove_chunk(chunk)
	var water: MeshInstance3D = entry.get("water")

	if water != null:
		water_chunks -= 1
		water_cells -= water.mesh.surface_get_array_index_len(0) / 6
		water.queue_free()

	var falls: MeshInstance3D = entry.get("falls")

	if falls != null:
		falls_drawn -= falls.mesh.get_surface_count()
		falls.queue_free()

	var sheet = entry.get("liquid")

	if sheet != null:
		sheet.queue_free()

	var ice: StaticBody3D = entry.get("ice")

	if ice != null:
		ice.queue_free()

	_mark_plumes(chunk, _chunks[chunk]["items"], -1)
	_chunks.erase(chunk)


# Owner (2026-10-19): trees are drawn far, shrubs and small plants only near. Chunks
# beyond this distance are asked for with their trees only; a chunk coming
# closer is asked for again in full.
func full_m() -> float:
	return maxf(view_m[KIND_SHRUB], view_m[KIND_PLANT]) + 0.25 * chunk_m


func needs_full(chunk: Vector2i, from_position: Vector3) -> bool:
	return _distance(chunk, from_position) <= full_m()


func holds_full(chunk: Vector2i) -> bool:
	return bool(_chunks.get(chunk, {}).get("full", false))


# A held chunk's items replaced (its trees-only form by the full one). The old
# drawing stays until the new one is built, so nothing blinks.
func replace_items(chunk: Vector2i, items: Dictionary, from_position: Vector3, full: bool) -> void:
	var entry: Dictionary = _chunks.get(chunk, {})

	if entry.is_empty():
		return

	canopy_version += 1
	entry["items"] = items
	entry["full"] = full
	entry["level"] = -1
	entry.erase("building")
	_filter_cleared(chunk, false)
	_refresh(chunk, from_position)


# Removes one item (cut down) and redraws its chunk.
func remove_item(chunk: Vector2i, id: int, from_position: Vector3) -> void:
	var entry: Dictionary = _chunks.get(chunk, {})

	if entry.is_empty():
		return

	var items: Dictionary = entry["items"]
	var index: int = items["ids"].find(id)

	if index < 0:
		return

	canopy_version += 1

	for key in ["ids", "positions", "heights", "yaws"]:
		items[key].remove_at(index)

	cover.remove_item(chunk, id)

	entry["level"] = -1
	entry.erase("building")
	_refresh(chunk, from_position)


# The placed things of the world: no shrubs or small plants within radius of any of them (trees stay; felling is the server's).
# Items already held are filtered now, and later chunks as they arrive.
# The server says these plants of a chunk are bare this season (berries picked): they redraw bare.
func set_stripped(chunk: Vector2i, ids: PackedInt32Array) -> void:
	if not stripped.has(chunk):
		stripped[chunk] = {}

	for id in ids:
		stripped[chunk][int(id)] = true

	_redraw(chunk)


func is_stripped(chunk: Vector2i, id: int) -> bool:
	return (stripped.get(chunk, {}) as Dictionary).has(id)


# A small ground plant the server keeps standing bare after a pick (a harvest_yield herb, root, mushroom or thatching grass) is not drawn once picked,
# and comes back, drawn and pickable together, when the season changes and the bare set clears (Dave 1 Jan 2027: "I expect to always be able to
# pick grass if its there and visible and it should just disappear if I pick it"; thatch grass and sorrel: "they should all pick"). Berry plants
# (drops.json berry_yield, set_fruiting) keep their plant and are drawn bare; shrubs and trees always stay.
var keep_bare: Dictionary = {}   # species name -> true: the berry plants, drawn bare once picked


# Whether a plant picked bare this season is drawn at all: a small plant is not, unless it is a berry plant.
static func hidden_when_picked(kind: int, slug: String, berries: Dictionary) -> bool:
	return kind == KIND_PLANT and not berries.has(slug)


# True for a plant picked bare this season that is not drawn (hidden_when_picked): the pick prompt, Inspect and a swing skip it.
func picked_gone(chunk: Vector2i, id: int) -> bool:
	if not is_stripped(chunk, id):
		return false

	var row: Dictionary = _species.get(id >> 16, {})
	return hidden_when_picked(int(row.get("kind", -1)), str(row.get("name", "")), keep_bare)


# Bare broadleaves in winter (docs/design/trees_weather_design.md part B, never-see 2; always, since Dave's 8 Nov ruling): the temperate deciduous
# broadleaves are built per season like the fruit trees, so winter draws their bare build (tree_builder season == "winter").
# Evergreen broadleaves (tropical hardwood, mangrove, acacia, olive, orange, lemon, mango, fig, pomegranate, the fantasy evergreens) keep their leaves.
const DECIDUOUS: Array[String] = ["oak", "beech", "birch", "alder", "willow", "maple", "sweet_chestnut", "walnut", "witness_tree"]
var _leaf_only: Dictionary = {}        # species name -> true: seasonal only for their leaves (DECIDUOUS), never picked bare, so no stripped build


# The species names built per season: the fruit bearers, the flora.json "seasonal" rows and, with `bare_winter`, the deciduous broadleaves.
static func seasonal_names(berry_names: Array, entries: Array, bare_winter: bool) -> Dictionary:
	var out: Dictionary = {}

	for plant_name in berry_names:
		out[str(plant_name)] = true

	# Any species whose flora.json row says "seasonal": true is built per season too (its model reads the season name TreeBuilder.build gets).
	for entry in entries:
		if bool(entry.get("seasonal", false)):
			out[str(entry["name"])] = true

	if bare_winter:
		for tree_name in DECIDUOUS:
			out[tree_name] = true

	return out


# The berry bush species (names from drops.json "berry_yield"), set once by the client.
func set_fruiting(names: Array) -> void:
	keep_bare = {}

	for plant_name in names:
		keep_bare[str(plant_name)] = true

	var picked: Dictionary = seasonal_names(names, _setup_entries, false)
	fruiting = seasonal_names(names, _setup_entries, true)
	_leaf_only = {}

	for plant_name in fruiting:
		if not picked.has(plant_name):
			_leaf_only[plant_name] = true

	if season != "":
		_start_seasonal()


# The game season for the view: when it changes every bush bears again (the bare set is cleared) and the bushes' models for the new season
# are built on a worker; the chunks redraw when they are ready.
# The share of fruit picked, in the five levels the fruit shader draws (0, 0.34, 0.67, 0.9, 1.0 = 100, 66, 33, 10 and 0 percent left).
static func fruit_level(picked_share: float) -> float:
	if picked_share < 0.17:
		return 0.0

	if picked_share < 0.5:
		return 0.34

	if picked_share < 0.78:
		return 0.67

	if picked_share < 0.95:
		return 0.9

	return 1.0


# {tree id -> level} for the fruit trees of a chunk with fruit taken (main thread: the draw task only reads it).
func _fruit_levels_of(chunk: Vector2i, items: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var taken: Dictionary = fruit_taken.get(chunk, {})

	if taken.is_empty() or fruit_cfg.is_empty():
		return out

	var ids: PackedInt32Array = items["ids"]

	# Only the picked plants are looked up (find is native): this ran over every plant of the chunk on each redraw.
	for key in taken:
		var id: int = int(key)
		var n: int = ids.find(id)

		if n < 0:
			continue

		var species: Dictionary = _species.get(id >> 16, {})
		var cfg: Dictionary = fruit_cfg.get(str(_slugs.get(id >> 16, "")), {})

		if cfg.is_empty() or not species.has("season_row"):
			continue

		var full: int = GatherRules.fruit_max(cfg, species["season_row"], id, float((items["heights"] as PackedFloat32Array)[n]))
		out[id] = fruit_level(float(taken[id]) / float(maxi(full, 1)))

	return out


# The server's count of fruit taken from trees of a chunk (the prompt shows what is left); a later count replaces an earlier one.
func set_fruit_taken(chunk: Vector2i, ids: PackedInt32Array, taken: PackedInt32Array) -> void:
	if not fruit_taken.has(chunk):
		fruit_taken[chunk] = {}

	var before: Dictionary = {}

	if _chunks.has(chunk):
		before = _fruit_levels_of(chunk, _chunks[chunk]["items"])

	for n in range(ids.size()):
		fruit_taken[chunk][int(ids[n])] = int(taken[n])

	# Only a change of level (100, 66, 33, 10, 0 percent) redraws the chunk: one pick never rebuilds it.
	if _chunks.has(chunk) and _fruit_levels_of(chunk, _chunks[chunk]["items"]) != before:
		_redraw(chunk)


func set_season(now_season: String) -> void:
	if season_override != "":
		now_season = season_override

	if now_season == season:
		return

	var had_season: bool = season != ""

	if had_season and now_season != season:
		fruit_taken.clear()   # a new season starts every fruit tree full again

	season = now_season
	_start_seasonal()

	# Bare winter broadleaves shelter nothing (docs/design/cover_by_season_design.md): the cover index and the canopy map follow.
	if cover.leafless != CoverScript.leafless_for(season):
		cover.leafless = CoverScript.leafless_for(season)
		canopy_version += 1

	# Hardwood leaf colour follows the season (green in spring and summer, colour in autumn, dead leaves in winter): every drawn chunk redraws once.
	if had_season or season_override != "":
		for chunk in _chunks.keys():
			_redraw(chunk)

	if stripped.is_empty():
		return

	var held: Array = stripped.keys()
	stripped = {}

	for chunk in held:
		_redraw(chunk)


# A bare winter broadleaf has no bare impostor card (the cards are captured in leaf), so past the impostor distance it draws its
# bare far model instead.
func _leafless_now(species_id: int) -> bool:
	return season == "winter" and _leaf_only.has(str(_slugs.get(species_id, "")))


func _start_seasonal() -> void:
	if fruiting.is_empty() or season == "" or _setup_entries.is_empty() or _seasonal_task != -1 or _seasonal_for == season:
		return

	_seasonal_for = season
	var wanted: Array = _setup_entries.filter(func(entry): return fruiting.has(str(entry["name"])))
	_seasonal_task = WorkerThreadPool.add_task(_seasonal_models_task.bind(wanted, season, _tree_materials, _leaf_only.duplicate()), false, "flora seasonal models")


# Worker: each berry bush species' near and far models for one season, ripe and picked bare (Kathleen's build(season, stripped)), as plain
# surfaces; the draw makes each list's meshes on the main thread the first time it is drawn (_seasonal_meshes).
func _seasonal_models_task(entries: Array, for_season: String, materials: Dictionary, leaf_only: Dictionary = {}) -> void:
	for bare: bool in [false, true]:
		var models_set: Dictionary = {}

		for entry in entries:
			if bare and leaf_only.has(str(entry["name"])):
				continue   # a deciduous broadleaf is never picked bare: its plain-season build is the only one

			var height: Array = entry["height_m"]
			var reference: float = 0.5 * (float(height[0]) + float(height[1]))
			var near_meshes: Array = []
			var far_meshes: Array = []
			var mid_meshes: Array = []

			for v in range(2 if str(entry["kind"]) == "plant" else TreeBuilder.VARIANTS):
				near_meshes.append(TreeBuilder.build_surfaces(entry, reference, v, false, materials, for_season, bare))
				far_meshes.append(TreeBuilder.build_surfaces(entry, reference, v, true, materials, for_season, bare))

				if entry.has("mid_m"):
					mid_meshes.append(TreeBuilder.build_surfaces(entry, reference, v, false, materials, for_season, bare, true))

			models_set[int(entry["id"])] = [near_meshes, far_meshes, mid_meshes]

		_seasonal_mutex.lock()
		_seasonal_ready["%s|%d" % [for_season, 1 if bare else 0]] = models_set
		_seasonal_mutex.unlock()


# Takes over a finished worker's sets and redraws the chunks that hold berry bushes.
func _take_seasonal() -> void:
	if _seasonal_task == -1 or not WorkerThreadPool.is_task_completed(_seasonal_task):
		return

	WorkerThreadPool.wait_for_task_completion(_seasonal_task)
	_seasonal_task = -1
	_seasonal_mutex.lock()

	for key in _seasonal_ready:
		_seasonal[key] = _seasonal_ready[key]

	_seasonal_ready = {}
	_seasonal_mutex.unlock()

	for chunk in _chunks.keys():
		_redraw(chunk)

	if _seasonal_for != season:
		_start_seasonal()


func _redraw(chunk: Vector2i) -> void:
	var entry: Dictionary = _chunks.get(chunk, {})

	if entry.is_empty():
		return

	entry["level"] = -1
	entry.erase("building")
	_refresh(chunk, _last_position)


func set_cleared(spots: Array, radius: float) -> void:
	# Dave 2 Nov 2026 (log: "client slow: grass and plant clearing" 1.0-1.4 s, 12 times): every change refiltered every chunk, twice. Now
	# only the chunks a NEW spot or segment reaches are queued, and the queue is worked off a few ms a frame (apply_built). A spot taken away
	# needs nothing: plants already dropped stay dropped until their chunk is rebuilt, as before.
	var all: bool = absf(radius - clear_m) > 0.001 and not cleared.is_empty()
	var old: Dictionary = {}

	for spot in cleared:
		old[spot] = true

	cleared = spots
	clear_m = radius

	if all:
		_queue_all_filters()
		return

	for spot in spots:
		if not old.has(spot):
			_queue_filter_box(spot.x - radius, spot.z - radius, spot.x + radius, spot.z + radius, "spots", spot)


# Felled trunks (Dave 2026-10-21): small plants growing out of a lying log are not drawn (the grass is pressed flat in grass_view).
func set_trunks(list: Array, margin: float) -> void:
	var all: bool = absf(margin - trunk_margin_m) > 0.001 and not trunks.is_empty()
	var old: Dictionary = {}

	for t in trunks:
		old[t] = true

	trunks = list
	trunk_margin_m = margin

	if all:
		_queue_all_filters()
		return

	for t in list:
		if not old.has(t):
			var reach: float = maxf(float(t[4]), float(t[5])) + margin + 0.2
			_queue_filter_box(minf(t[0], t[2]) - reach, minf(t[1], t[3]) - reach, maxf(t[0], t[2]) + reach, maxf(t[1], t[3]) + reach, "trunks", t)


# Queues the one new spot or trunk for the held chunks it reaches. Only it is tested there: the plants the older ones covered are gone already
# (Dave 3 Nov 2026 log: every dig, cut or hoe click refiltered a whole chunk against every boulder, stump and path patch in it, 0.8-1 s a time).
func _queue_filter_box(x0: float, z0: float, x1: float, z1: float, list: String, thing: Variant) -> void:
	for cz in range(int(floor(z0 / chunk_m)), int(floor(z1 / chunk_m)) + 1):
		for cx in range(int(floor(x0 / chunk_m)), int(floor(x1 / chunk_m)) + 1):
			var chunk: Vector2i = Vector2i(cx, cz)

			if not _chunks.has(chunk):
				continue

			if not _filter_queue.has(chunk):
				_filter_queue[chunk] = {"all": false, "trunks": [], "spots": []}

			(_filter_queue[chunk][list] as Array).append(thing)


func _queue_all_filters() -> void:
	for chunk in _chunks.keys():
		_filter_queue[chunk] = {"all": true, "trunks": [], "spots": []}


# Works the queued chunk filters for about budget_usec (at least one).
func _run_filter_queue(budget_usec: int) -> void:
	if _filter_queue.is_empty():
		return

	var started: int = Time.get_ticks_usec()

	for chunk in _filter_queue.keys():
		var job: Dictionary = _filter_queue[chunk]
		_filter_queue.erase(chunk)

		if bool(job["all"]):
			_filter_cleared(chunk, true)
		else:
			_filter_cleared(chunk, true, job["trunks"], job["spots"])

		if Time.get_ticks_usec() - started >= budget_usec:
			break


func _under_trunk(p: Vector3, near: Array) -> bool:
	for t in near:
		var a: Vector2 = Vector2(t[0], t[1])
		var ab: Vector2 = Vector2(t[2], t[3]) - a
		var along: float = clampf((Vector2(p.x, p.z) - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)

		if (Vector2(p.x, p.z) - (a + ab * along)).length() < lerpf(t[4], t[5], along) + trunk_margin_m + 0.2:
			return true

	return false


# Drops the shrubs and small plants of a chunk that grow under a trunk, stump, boulder or path patch, or in a cleared spot. With only_trunks or
# only_spots given just those are tested (new ones, _run_filter_queue), otherwise all held ones are.
# Dave 3 Nov 2026 (log: "flora apply" 0.8-1 s after every dig, cut and hoe click): every plant of the chunk was tested against every obstacle
# near it, and each dropped plant shifted four arrays. Now the obstacles are put in a grid of FILTER_CELL_M cells first, a plant only looks at
# its own cell (most cells are empty: one lookup), and the arrays are rebuilt once.
func _filter_cleared(chunk: Vector2i, redraw: bool, only_trunks: Variant = null, only_spots: Variant = null) -> void:
	var entry: Dictionary = _chunks.get(chunk, {})
	var trunk_list: Array = trunks if only_trunks == null else only_trunks
	var spot_list: Array = cleared if only_spots == null else only_spots

	if keep_all or entry.is_empty() or (spot_list.is_empty() and trunk_list.is_empty()):
		return

	var items: Dictionary = entry["items"]
	var positions = items["positions"]
	var ids = items["ids"]
	var count: int = ids.size()

	if count == 0:
		return

	# The chunk's ground, a little padded (plants are placed inside their chunk).
	var lo: Vector2 = Vector2(float(chunk.x) * chunk_m - 1.0, float(chunk.y) * chunk_m - 1.0)
	var hi: Vector2 = lo + Vector2(chunk_m + 2.0, chunk_m + 2.0)
	var grid: Dictionary = {}   # Vector2i cell -> [trunks reaching it, spots reaching it]

	for t in trunk_list:
		var reach: float = maxf(float(t[4]), float(t[5])) + trunk_margin_m + 0.2
		_grid_add(grid, 0, t, Vector2(minf(t[0], t[2]) - reach, minf(t[1], t[3]) - reach), Vector2(maxf(t[0], t[2]) + reach, maxf(t[1], t[3]) + reach), lo, hi)

	for spot in spot_list:
		_grid_add(grid, 1, spot, Vector2(spot.x - clear_m, spot.z - clear_m), Vector2(spot.x + clear_m, spot.z + clear_m), lo, hi)

	if grid.is_empty():
		return

	# The box of the cells used: plants outside it are passed over with four compares (a dig or hoe click touches a few cells only).
	var c_lo: Vector2i = Vector2i(1 << 30, 1 << 30)
	var c_hi: Vector2i = Vector2i(-(1 << 30), -(1 << 30))

	for cell in grid:
		c_lo = Vector2i(mini(c_lo.x, cell.x), mini(c_lo.y, cell.y))
		c_hi = Vector2i(maxi(c_hi.x, cell.x), maxi(c_hi.y, cell.y))

	var bx0: float = float(c_lo.x) * FILTER_CELL_M
	var bz0: float = float(c_lo.y) * FILTER_CELL_M
	var bx1: float = float(c_hi.x + 1) * FILTER_CELL_M
	var bz1: float = float(c_hi.y + 1) * FILTER_CELL_M
	var drop: PackedInt32Array = PackedInt32Array()
	var clear_sq: float = clear_m * clear_m

	for n in range(count):
		var p: Vector3 = positions[n]

		if p.x < bx0 or p.x >= bx1 or p.z < bz0 or p.z >= bz1:
			continue

		var hit: Variant = grid.get(Vector2i(floori(p.x / FILTER_CELL_M), floori(p.z / FILTER_CELL_M)))

		if hit == null:
			continue

		var species: Dictionary = _species.get(int(ids[n]) >> 16, {})

		if species.is_empty() or int(species["kind"]) == KIND_TREE or str(species.get("name", "")) == "old_stump":   # a stump blocks a blueprint: it stays in sight (R-BUILD-BLUEPRINT-BLOCKERS)
			continue

		if not (hit[0] as Array).is_empty() and _under_trunk(p, hit[0]):
			drop.append(n)
			continue

		for spot in hit[1]:
			var dx: float = p.x - spot.x
			var dz: float = p.z - spot.z

			if dx * dx + dz * dz < clear_sq:
				drop.append(n)
				break

	if drop.is_empty():
		return

	_drop_indices(items, drop)

	if redraw:
		entry["level"] = -1
		entry.erase("building")
		_refresh(chunk, _last_position)


# Puts thing in list slot (0 trunks, 1 spots) of every grid cell its box [a, b] covers inside the chunk box [lo, hi].
func _grid_add(grid: Dictionary, slot: int, thing: Variant, a: Vector2, b: Vector2, lo: Vector2, hi: Vector2) -> void:
	if b.x < lo.x or a.x > hi.x or b.y < lo.y or a.y > hi.y:
		return

	a = Vector2(maxf(a.x, lo.x), maxf(a.y, lo.y))
	b = Vector2(minf(b.x, hi.x), minf(b.y, hi.y))

	for cz in range(floori(a.y / FILTER_CELL_M), floori(b.y / FILTER_CELL_M) + 1):
		for cx in range(floori(a.x / FILTER_CELL_M), floori(b.x / FILTER_CELL_M) + 1):
			var cell: Vector2i = Vector2i(cx, cz)

			if not grid.has(cell):
				grid[cell] = [[], []]

			(grid[cell][slot] as Array).append(thing)


# Removes the items at the given indices (ascending) from the chunk's four item arrays. remove_at is native, so a few drops cost little.
func _drop_indices(items: Dictionary, drop: PackedInt32Array) -> void:
	for key in ["ids", "positions", "heights", "yaws"]:
		if not items.has(key):
			continue

		var arr = items[key]

		for k in range(drop.size() - 1, -1, -1):
			arr.remove_at(drop[k])

		items[key] = arr


# Once a second: chunks still waiting for ground are asked again; the moment it is there their plants and ribbons are shown (and stay).
func _check_ground() -> void:
	var now: int = Time.get_ticks_msec()

	if now - _ground_msec < 1000:
		return

	_ground_msec = now

	for chunk in _chunks:
		var entry: Dictionary = _chunks[chunk]

		if not bool(entry.get("ground", true)) and _ground_here(chunk):
			# The ground data is in, but its mesh is built a moment later: wait a little more so no forest stands over bare sea (Sonny, 31 Oct 2026; the sea plane shows where the ground is not drawn yet).
			if not entry.has("ground_seen"):
				entry["ground_seen"] = now

			if now - int(entry["ground_seen"]) < GROUND_MESH_WAIT_MS:
				continue

			entry["ground"] = true
			var node: Node3D = entry.get("node")
			var falls: Node3D = entry.get("falls")

			if node != null:
				node.visible = true

			if falls != null:
				falls.visible = true


func _ground_here(chunk: Vector2i) -> bool:
	return not ground_ready.is_valid() or bool(ground_ready.call((float(chunk.x) + 0.5) * chunk_m, (float(chunk.y) + 0.5) * chunk_m))


# Redraws chunks whose level changed and drops far ones. Returns the
# chunks dropped.
func update(from_position: Vector3) -> Array:
	var dropped: Array = []
	_last_position = from_position
	_check_ground()

	if not _ease.is_empty():
		_ease_water()

	var order: Array = []

	for chunk in _chunks.keys():
		order.append([_distance(chunk, from_position), chunk])

	order.sort_custom(func(a, b): return a[0] < b[0])   # nearest first: the ground under the player is drawn before the far forest

	for pair in order:
		var chunk: Vector2i = pair[1]

		if pair[0] > view_m[KIND_TREE] + 2.0 * chunk_m:
			# Freeing a chunk's draws and colliders costs up to 30 ms (build 176 probe), so a few
			# at a time; the rest go on the next update. They are out of view range meanwhile.
			if dropped.size() < MAX_DROPS_PER_UPDATE:
				drop_chunk(chunk)
				dropped.append(chunk)
		else:
			_refresh(chunk, from_position)

	return dropped


# The crowns of the held trees within radius_m of (x, z), as [x, z, canopy radius]: the shared
# cover index (src/shared/cover.gd, owner Q8, 2026-10-20: anywhere under a crown counts as
# cover). The canopy map (src/client/canopy_map.gd) is drawn from this.
func canopy_discs(x: float, z: float, radius_m: float) -> Array:
	return cover.discs_near(x, z, radius_m)


func item_count() -> int:
	var total: int = 0

	for chunk in _chunks:
		total += _chunks[chunk]["items"]["ids"].size()

	return total


# ---------------------------------------------------------------- drawing

# The far flower dots reach far_flower_m, but no farther than the chunks that hold their plants (full_m): past that a chunk has no dots,
# so a dot fade reaching beyond would end in a strip along that chunk's edge.
func _far_flower_reach() -> float:
	return minf(far_flower_m, full_m())


func _far_flower_fade() -> void:
	var reach: float = _far_flower_reach()
	_far_flower_material.set_shader_parameter("fade_out_start", maxf(reach - FAR_FLOWER_OUT_M, FAR_FLOWER_IN_M[1]))
	_far_flower_material.set_shader_parameter("fade_out_end", maxf(reach, FAR_FLOWER_IN_M[1] + 1.0))


# Level bits: 1 trees, 2 shrubs, 4 plants, 8 colliders, 16 and 32 full models, 64 far flower dots, 128 and up the tree proxy cells (PROXY_BIT).
func _level(chunk: Vector2i, from_position: Vector3) -> int:
	var distance: float = _distance(chunk, from_position)
	var level: int = 0

	for kind in range(3):
		if distance <= view_m[kind]:
			level |= 1 << kind

	if distance <= collision_m:
		level |= 8

	# Far flower dots: only chunks that hold their plants (full_m), within the dots' reach.
	if far_flower_m > 0.0 and distance <= _far_flower_reach():
		level |= FAR_FLOWER_BIT

	# Full-detail models near the player (trees 16, shrubs 32).
	for kind in range(2):
		if distance <= near_m[kind]:
			level |= 16 << kind

	# Trees choose their model per 64 m cell of the chunk, not per chunk (a chunk is 256 m wide, so
	# one near corner used to give the whole chunk full models): two bits per cell from bit 32 up,
	# TIER_FAR 0, TIER_FULL 1 (casts shadows), TIER_IMPOSTOR 2, TIER_MID 3.
	if (level & 1) != 0:
		var cells: int = int(chunk_m / CELL_M)
		var full_range_m: float = maxf(shadow_m, FULL_MIN_M)
		var x0: float = float(chunk.x) * chunk_m
		var z0: float = float(chunk.y) * chunk_m

		for cz in range(cells):
			for cx in range(cells):
				var dx: float = maxf(maxf(x0 + float(cx) * CELL_M - from_position.x, from_position.x - (x0 + float(cx + 1) * CELL_M)), 0.0)
				var dz: float = maxf(maxf(z0 + float(cz) * CELL_M - from_position.z, from_position.z - (z0 + float(cz + 1) * CELL_M)), 0.0)
				var d: float = sqrt(dx * dx + dz * dz)
				var tier: int = TIER_FAR

				if d <= full_range_m:
					tier = TIER_FULL

					if shadow_m > CONTACT_M and d > CONTACT_M:
						level |= 1 << (PROXY_BIT + cz * cells + cx)
				elif d <= near_m[0]:
					tier = TIER_MID
				elif not _impostors.is_empty() and d > impostor_m:
					tier = TIER_IMPOSTOR

				level |= tier << (32 + 2 * (cz * cells + cx))

	return level


# Owner (2026-10-19): the game paused while flying because redrawing a chunk (hundreds of
# trees, set one by one) ran on the main thread, several chunks at a time. Now the layout of
# a chunk is worked out on a worker thread (_plan) and only the finished pieces are put in
# the scene on the main thread (apply_built, called every frame).
func _refresh(chunk: Vector2i, from_position: Vector3) -> void:
	if not _setup_done:
		return

	var entry: Dictionary = _chunks[chunk]
	var level: int = _level(chunk, from_position)
	var masks: Dictionary = _close_masks(chunk, from_position)
	var near_d: float = _distance(chunk, from_position)

	# A chunk inside the tree thinning ring is re-planned every FAR_BAND_M the player comes closer or goes away, so its share follows the distance.
	# Hysteresis (Steve's review): the band only changes once near_d is FAR_BAND_SLACK_M past its edge, so a player pacing at an edge
	# does not re-plan the chunk at every update.
	if near_d <= view_m[KIND_TREE] and near_d + chunk_m * 1.42 >= fade_start_share * view_m[KIND_TREE] and far_share < 1.0:
		var band: int = far_band_of(near_d, int(entry.get("far_band", -1)))
		entry["far_band"] = band
		masks["far_band"] = band

	if (level == entry["level"] and masks == entry.get("masks", {})) or (level == entry.get("building", -2) and masks == entry.get("building_masks", {})):
		return

	_serial += 1
	entry["building"] = level
	entry["building_masks"] = masks
	entry["serial"] = _serial

	if not entry.has("plan_asked_msec"):
		entry["plan_asked_msec"] = Time.get_ticks_msec()

	if _load_count == 0 and _plan_wait.is_empty() and _tasks.is_empty() and _jobs.is_empty():
		_load_start_msec = Time.get_ticks_msec()

	_plan_wait[chunk] = true
	_launch_plans(from_position)


# Starts waiting chunk plans, nearest first, while fewer than MAX_PLAN_TASKS run.
func _launch_plans(from_position: Vector3) -> void:
	if _plan_wait.is_empty() or _tasks.size() >= MAX_PLAN_TASKS:
		return

	var order: Array = []

	for chunk in _plan_wait.keys():
		order.append([_distance(chunk, from_position), chunk])

	order.sort_custom(func(a, b): return a[0] < b[0])

	for pair in order:
		if _tasks.size() >= MAX_PLAN_TASKS:
			return

		var chunk: Vector2i = pair[1]
		_plan_wait.erase(chunk)
		var entry: Dictionary = _chunks.get(chunk, {})

		if entry.is_empty() or not entry.has("building"):
			continue

		# The worker gets real copies of the arrays: remove_item (felling) changes the chunk's own arrays on the
		# main thread while the worker reads, and sharing them crashed the worker (out of bounds in _plan, 2026-10-21).
		var items: Dictionary = {}

		for key in entry["items"]:
			var value = entry["items"][key]
			items[key] = value.duplicate() if (value is PackedInt32Array or value is PackedFloat32Array or value is PackedVector3Array) else value

		items["stripped"] = (stripped.get(chunk, {}) as Dictionary).duplicate()
		items["fruit_levels"] = _fruit_levels_of(chunk, items)
		items["from"] = from_position
		_tasks.append(WorkerThreadPool.add_task(_plan_task.bind(chunk, int(entry["serial"]), int(entry["building"]), items, entry.get("building_masks", {})), false, "flora chunk"))


# True when the shrub at `p` lies in a 32 m cell within SHRUB_KEEP_M of the player (masks from _close_masks), so it is drawn at every quality.
func _shrub_kept(masks: Dictionary, p: Vector3) -> bool:
	var cells: int = int(chunk_m / CLOSE_CELL_M)
	var cx: int = posmod(int(floor(p.x / CLOSE_CELL_M)), cells)
	var cz: int = posmod(int(floor(p.z / CLOSE_CELL_M)), cells)
	return (int(masks.get(SHRUB_KEEP_M, 0)) >> (cz * cells + cx)) & 1 != 0


# For each close distance a species asked for: a 64-bit mask over the chunk's 8 x 8 cells of CLOSE_CELL_M, set where the cell is within that
# distance of the player. Only non-zero masks are kept, so far chunks compare equal and are not redrawn when the player moves.
func _close_masks(chunk: Vector2i, from_position: Vector3) -> Dictionary:
	var masks: Dictionary = {}

	var wanted: Array = _close_ms.keys()

	if shrub_share < 1.0:
		wanted.append(SHRUB_KEEP_M)   # the cells where Low and Medium draw every shrub (only then: High and Ultra re-plan no more often)

	if wanted.is_empty():
		return masks

	var cells: int = int(chunk_m / CLOSE_CELL_M)
	var x0: float = float(chunk.x) * chunk_m
	var z0: float = float(chunk.y) * chunk_m

	for close_m in wanted:
		var mask: int = 0

		for cz in range(cells):
			for cx in range(cells):
				var dx: float = maxf(maxf(x0 + float(cx) * CLOSE_CELL_M - from_position.x, from_position.x - (x0 + float(cx + 1) * CLOSE_CELL_M)), 0.0)
				var dz: float = maxf(maxf(z0 + float(cz) * CLOSE_CELL_M - from_position.z, from_position.z - (z0 + float(cz + 1) * CLOSE_CELL_M)), 0.0)

				if sqrt(dx * dx + dz * dz) <= float(close_m):
					mask |= 1 << (cz * cells + cx)

		if mask != 0:
			masks[close_m] = mask

	return masks


func _plan_task(chunk: Vector2i, serial: int, level: int, items: Dictionary, masks: Dictionary) -> void:
	var plan: Dictionary = _plan(items, level, masks)
	_built_mutex.lock()
	_built.append([chunk, serial, level, plan, masks])
	_built_mutex.unlock()


# Puts finished chunks in the scene a few pieces at a time, for about budget_usec per call
# (always some progress). Call every frame. A chunk keeps its old drawing until the new
# one is complete, so nothing blinks out.
func apply_built(budget_usec: int = 3000) -> void:
	if not _setup_done:
		_setup_step()

	# The pieces are timed apart so a HITCH line names which one stalls (Dave 3 Nov 2026: "flora apply" 0.8-1 s).
	var t0: int = Probe.start()
	_take_seasonal()
	Probe.stop("flora: season redraw", t0)
	t0 = Probe.start()
	_run_filter_queue(2000)
	Probe.stop("flora: plant filter", t0)
	t0 = Probe.start()
	_free_trash(1000)
	Probe.stop("flora: free old drawings", t0)
	t0 = Probe.start()

	var still: Array = []

	for task in _tasks:
		if WorkerThreadPool.is_task_completed(task):
			WorkerThreadPool.wait_for_task_completion(task)
		else:
			still.append(task)

	_tasks = still
	_reap_log_tasks()
	_launch_plans(_last_position)
	Probe.stop("flora: plans", t0)
	t0 = Probe.start()

	if _mid_task != -1 and not _mid_ready.is_empty():
		_apply_mid(1)

	Probe.stop("flora: mid models", t0)

	_built_mutex.lock()
	var arrived: Array = _built
	_built = []
	_built_mutex.unlock()

	for next in arrived:
		var entry: Dictionary = _chunks.get(next[0], {})

		# Dropped, or asked again since: a newer plan is on its way.
		if not entry.is_empty() and int(entry.get("serial", -1)) == int(next[1]):
			var node: Node3D = Node3D.new()
			node.name = "Chunk_%d_%d" % [next[0].x, next[0].y]
			add_child(node)
			var job: Dictionary = {"chunk": next[0], "serial": next[1], "level": next[2], "masks": next[4], "plan": next[3], "node": node, "draw": 0, "shape": 0, "cnode": null, "keep": false}

			# The same trunk colliders as now (a redraw for the player's walking: shrubs and plants changed model, the trees did not): the
			# bodies standing are kept, not rebuilt (Dave 3 Nov 2026: pauses every few steps; every 32 m walked rebuilt each near chunk's colliders).
			if entry.has("cnode") and is_instance_valid(entry["cnode"]) and int(entry.get("shapes_key", 0)) == int(next[3].get("shapes_key", -1)):
				job["keep"] = true
				job["shape"] = (next[3]["shapes"] as Array).size()

			_jobs.append(job)

	var started: int = Time.get_ticks_usec()
	t0 = Probe.start()

	while not _jobs.is_empty() and Time.get_ticks_usec() - started < budget_usec:
		var t_part: int = Probe.start()
		_nearest_job_first()
		Probe.stop("flora: nearest job", t_part)
		var job: Dictionary = _jobs[0]
		var entry: Dictionary = _chunks.get(job["chunk"], {})

		if entry.is_empty() or int(entry.get("serial", -1)) != int(job["serial"]):
			t_part = Probe.start()
			_discard(job["node"])

			if job["cnode"] != null:
				_discard(job["cnode"])

			_jobs.pop_front()
			Probe.stop("flora: discard a stale drawing", t_part)
			continue

		# Timed apart too (5 Nov 2026: one "place drawings" of 1.1-1.4 s in the gate's flora walk, with nothing else slow).
		var step_name: String = "flora: place colliders" if int(job["shape"]) < (job["plan"]["shapes"] as Array).size() else "flora: place a draw"
		var t_step: int = Probe.start()
		var done: bool = _apply_step(job)
		Probe.stop(step_name, t_step)

		if done:
			t_step = Probe.start()
			_clear_node(entry)
			Probe.stop("flora: drop old drawing", t_step)
			entry["node"] = job["node"]

			if not bool(job["keep"]):
				t_step = Probe.start()
				_clear_colliders(entry)
				Probe.stop("flora: drop old colliders", t_step)
				entry["cnode"] = job["cnode"]
				entry["shapes_key"] = int(job["plan"].get("shapes_key", 0))

			t_part = Probe.start()
			job["node"].visible = bool(entry.get("ground", true))
			Probe.stop("flora: show new drawing", t_part)
			t_part = Probe.start()
			entry["level"] = job["level"]
			entry["masks"] = job["masks"]
			entry.erase("building")
			entry.erase("building_masks")
			entry["drawn"] = _drawn_count(job["node"])
			_jobs.pop_front()
			Probe.stop("flora: finish a job", t_part)
			t_part = Probe.start()
			_note_loaded(entry)
			Probe.stop("flora: load note", t_part)

	Probe.stop("flora: place drawings", t0)


# One line about the load state, for the freeze log (FrameProbe.context).
func load_state() -> String:
	return "flora: %d chunks held, %d plans running, %d waiting, %d drawings to place, %d instances, %d colliders" % [_chunks.size(), _tasks.size(), _plan_wait.size(), _jobs.size(), instances, colliders]


# Puts the nearest not-yet-started drawing at the front (a drawing already begun is finished first, so no half-built node waits).
func _nearest_job_first() -> void:
	if _jobs.size() < 2:
		return

	var head: Dictionary = _jobs[0]

	if int(head["draw"]) > 0 or int(head["shape"]) > 0:
		return

	var best: int = 0
	var best_d: float = _distance(head["chunk"], _last_position)

	for k in range(1, _jobs.size()):
		var job: Dictionary = _jobs[k]

		if int(job["draw"]) > 0 or int(job["shape"]) > 0:
			continue

		var d: float = _distance(job["chunk"], _last_position)

		if d < best_d:
			best_d = d
			best = k

	if best > 0:
		var job: Dictionary = _jobs[best]
		_jobs.remove_at(best)
		_jobs.push_front(job)


# Load timing for the log: when every asked chunk is in the scene, one line says how many, how long it took and the longest wait.
func _note_loaded(entry: Dictionary) -> void:
	var now: int = Time.get_ticks_msec()
	_load_count += 1
	_load_worst_ms = maxi(_load_worst_ms, now - int(entry.get("plan_asked_msec", now)))
	entry.erase("plan_asked_msec")

	if _jobs.is_empty() and _plan_wait.is_empty() and _tasks.is_empty():
		if _load_count >= 4:
			_log_off_main("flora load: %d chunk drawings in %d ms, longest wait %d ms" % [_load_count, now - _load_start_msec, _load_worst_ms])

		_load_count = 0
		_load_worst_ms = 0


# A half-built drawing that is no longer wanted.
func _discard(node: Node3D) -> void:
	for child in node.get_children():
		if child is MultiMeshInstance3D:
			instances -= child.multimesh.instance_count
		elif child is StaticBody3D:
			colliders -= child.get_child_count()

	_throw_out(node)


# An old drawing is hidden now and freed a child at a time over the next frames (Dave 3 Nov 2026: freeing a chunk's hundreds of draws and
# collider bodies in one go, at the end of the frame, cost up to 30 ms each time a dig or cut redrew a chunk). Its colliders are taken out
# of the physics world at once, so nothing stands where a plant was felled.
func _throw_out(node: Node3D) -> void:
	node.visible = false

	for child in node.get_children():
		if child is CollisionObject3D:
			(child as CollisionObject3D).process_mode = Node.PROCESS_MODE_DISABLED

	_trash.append(node)


func _free_trash(budget_usec: int) -> void:
	var started: int = Time.get_ticks_usec()

	while not _trash.is_empty() and Time.get_ticks_usec() - started < budget_usec:
		var node: Node3D = _trash[0]

		if not is_instance_valid(node):
			_trash.pop_front()
		else:
			var last: bool = node.get_child_count() == 0
			var gone: Node = node if last else node.get_child(node.get_child_count() - 1)
			var what: String = "%s %s" % [gone.get_class(), gone.name]
			var t_one: int = Time.get_ticks_usec()
			gone.free()
			var one_ms: float = float(Time.get_ticks_usec() - t_one) / 1000.0

			if last:
				_trash.pop_front()

			if one_ms > SLOW_FREE_MS:   # Lane A 25 Nov 2026: one free held the main thread 101 ms; this names what it was
				_log_off_main("flora: freeing %s took %.0f ms" % [what, one_ms])


func _exit_tree() -> void:
	finish_tasks()


# A log line printed by a worker (5 Nov 2026: on Dave's PC one "flora load" print held the main thread 420-480 ms in the gate's flora walk;
# a debug build flushes stdout and the log file on every print). The tasks are reaped in apply_built and waited for in finish_tasks.
func _log_off_main(line: String) -> void:
	_log_tasks.append(WorkerThreadPool.add_task(func(): print(line), false, "flora log line"))


func _reap_log_tasks() -> void:
	var still: Array = []

	for task in _log_tasks:
		if WorkerThreadPool.is_task_completed(task):
			WorkerThreadPool.wait_for_task_completion(task)
		else:
			still.append(task)

	_log_tasks = still


# Waits for chunk work still running (call before freeing the view).
func finish_tasks() -> void:
	for task in _log_tasks:
		WorkerThreadPool.wait_for_task_completion(task)

	_log_tasks = []

	if _models_task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_models_task_id)
		_models_task_id = -1

	for task in _tasks:
		WorkerThreadPool.wait_for_task_completion(task)

	_tasks = []

	if _mid_task != -1:
		WorkerThreadPool.wait_for_task_completion(_mid_task)
		_mid_task = -1

	if _seasonal_task != -1:   # Lane A on #2756: freed while it ran, the worker met a null mutex at shutdown
		WorkerThreadPool.wait_for_task_completion(_seasonal_task)
		_seasonal_task = -1


# The drawing of a chunk at a level, as plain data (safe on a worker thread): per group of
# one species, part and model a MultiMesh buffer; trunk colliders; glow lights.
# Whether a plant is drawn at this share: a stable choice per plant id, so the same plants stay as the player moves.
# The thinning band for a distance, kept at `band` while near_d stays within FAR_BAND_SLACK_M of it (-1: no band yet).
static func far_band_of(near_d: float, band: int) -> int:
	if band < 0 or absf(near_d - (float(band) + 0.5) * FAR_BAND_M) > 0.5 * FAR_BAND_M + FAR_BAND_SLACK_M:
		return int(near_d / FAR_BAND_M)

	return band


static func far_keep(id: int, share: float) -> bool:
	return share >= 1.0 or float(((id * 2246822519) & 0x7fffffff) % 1000) / 1000.0 < share


# The share of plants drawn at distance d for a view distance r (Dave's rule, grass_far.json): 1 out to fade_start x r, then down to far at r.
static func far_share_at(d: float, r: float, fade_start: float, far: float) -> float:
	return lerpf(1.0, far, smoothstep(fade_start * r, r, d)) if r > 0.0 else 1.0


func _load_far() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FAR_FILE)) if FileAccess.file_exists(FAR_FILE) else null

	if typeof(parsed) == TYPE_DICTIONARY:
		fade_start_share = clampf(float(parsed.get("fade_start_share", fade_start_share)), 0.0, 1.0)
		far_share = clampf(float(parsed.get("far_share", far_share)), 0.0, 1.0)


func _plan(items: Dictionary, level: int, masks: Dictionary = {}) -> Dictionary:
	var has_from: bool = items.has("from")   # the player position when the plan was asked for (distance thinning); tests may leave it out
	var from: Vector3 = items.get("from", Vector3.ZERO)
	var ids: PackedInt32Array = items["ids"]
	var groups: Dictionary = {}       # [species, part x, part z, variant, near] -> PackedInt32Array of indices
	var shapes: Array = []            # [species, radius, position]
	var lights: Array = []
	var far_flowers: PackedInt32Array = PackedInt32Array()   # indices of the in-season wildflowers that get a far dot (FAR_FLOWER_BIT)
	# Never past the shortest of the item arrays (they change together; a mismatch must not crash the worker).
	var count: int = mini(mini(ids.size(), items["positions"].size()), mini(items["heights"].size(), items["yaws"].size()))

	for n in range(count):
		var species_id: int = ids[n] >> 16
		var info: Dictionary = _species.get(species_id, {})

		if info.is_empty():
			continue

		var picked: bool = (items.get("stripped", {}) as Dictionary).has(int(ids[n]))
		# A picked mushroom (#195), herb or grass is gone until its next season (Dave 1 Jan 2027: a plant you see can be picked); berry plants draw bare.
		var gone: bool = picked and hidden_when_picked(int(info["kind"]), str(_slugs.get(species_id, "")), keep_bare)

		if (level & FAR_FLOWER_BIT) != 0 and info.has("far_flower") and not gone and GatherRules.in_season(info["season_row"], season):
			far_flowers.append(n)

		if (level & (1 << int(info["kind"]))) == 0:
			continue

		var p: Vector3 = items["positions"][n]
		var part_size: float = float(part_m[info["kind"]])
		var variant: int = (ids[n] * 2654435761 >> 5) % int(info["near"].size())

		if info.has("young_below"):
			# First half of the variants mature, second half young (beech).
			@warning_ignore("integer_division")
			var half: int = int(info["near"].size()) / 2
			variant = variant % half + (half if float(items["heights"][n]) < float(info["young_below"]) else 0)
		var proxy: bool = false
		var is_near: int = 1 if (int(info["kind"]) != KIND_PLANT and (level & (16 << int(info["kind"]))) != 0) else 0

		if info.has("close_m") and int(info["kind"]) != KIND_TREE:
			# A species with its own near distance: the full model only in the cells within it (_close_masks), the far model elsewhere.
			var close_cells: int = int(chunk_m / CLOSE_CELL_M)
			var close_x: int = posmod(int(floor(p.x / CLOSE_CELL_M)), close_cells)
			var close_z: int = posmod(int(floor(p.z / CLOSE_CELL_M)), close_cells)
			var within: int = int(masks.get(info["close_m"], 0)) >> (close_z * close_cells + close_x)
			is_near = 1 if within & 1 != 0 else 0

			if info.has("mid_m") and is_near == 1:
				# Full only inside mid_m, the middle model between mid_m and near_m (Kathleen's ~900-vertex model), the far model beyond.
				is_near = 1 if (int(masks.get(info["mid_m"], 0)) >> (close_z * close_cells + close_x)) & 1 != 0 else TIER_MID

		if int(info["kind"]) == KIND_TREE:
			# The model of this tree's 64 m cell (see _level): far 0, full 1, impostor 2, mid 3.
			var cells: int = int(chunk_m / CELL_M)
			var cx: int = posmod(int(floor(p.x / CELL_M)), cells)
			var cz: int = posmod(int(floor(p.z / CELL_M)), cells)
			is_near = (level >> (32 + 2 * (cz * cells + cx))) & 3

			if is_near == TIER_FULL and ((level >> (PROXY_BIT + cz * cells + cx)) & 1) != 0:
				proxy = true
				is_near = TIER_FULL_LIT

			if is_near == TIER_IMPOSTOR:
				if _impostors.has(species_id) and not _leafless_now(species_id):
					variant = 0
				else:
					is_near = TIER_FAR

			# Far trees are small on the screen: one far model per species, so their draws merge (a third of the nodes).
			if is_near == TIER_FAR:
				variant = 0

		# Lower qualities draw only a stable share of the shrubs (thickets are dense), but every shrub within SHRUB_KEEP_M is drawn: each one can
		# be gathered with E, and at Low 6 in 10 berry bushes, brambles and hazels at arm's length were invisible but there to pick (client bug
		# hunt 23 Nov 2026). The kept cells come from _close_masks, so a chunk re-plans when the player walks into a new one.
		if shrub_share < 1.0 and info["kind"] == KIND_SHRUB and not _shrub_kept(masks, p) and float((int(ids[n]) * 2654435761) % 1000) / 1000.0 >= shrub_share:
			continue

		# Out of season a herb, flower or mushroom is not drawn at all (berry bushes and woody plants stay; GatherRules.hidden_out_of_season).
		if season != "" and info["kind"] == KIND_PLANT and GatherRules.hidden_out_of_season(info["season_row"], season, fruiting.has(str(_slugs.get(species_id, "")))):
			continue

		if gone:
			continue

		var bare: bool = picked and fruiting.has(str(_slugs.get(species_id, "")))
		var key: Array = [species_id, int(floor(p.x / part_size)), int(floor(p.z / part_size)), variant, is_near, bare]

		# Trees only for now: a tree chunk is re-planned whenever one of its 64 m cells changes model tier, so the distance stays close enough;
		# shrub and plant chunks are not re-planned as the player walks closer, so thinning them here would leave near plants thinned.
		var thinned: bool = has_from and not keep_all and int(info["kind"]) == KIND_TREE and not far_keep(int(ids[n]), far_share_at(Vector2(p.x - from.x, p.z - from.z).length(), view_m[int(info["kind"])], fade_start_share, far_share))

		if not thinned:
			if not groups.has(key):
				groups[key] = PackedInt32Array()

			groups[key].append(n)

		if proxy:
			var proxy_key: Array = [species_id, key[1], key[2], variant, TIER_PROXY]

			if not groups.has(proxy_key):
				groups[proxy_key] = PackedInt32Array()

			groups[proxy_key].append(n)

		# Trees from collision_m; shrubs and plants never block (Dave 5 Nov 2026: undergrowth is walk-through, louder instead), except long
		# fallen logs and the standing dead tree (a snag, a trunk not undergrowth: coordinator 23 Nov 2026) within the shrub model range (level bit 32).
		if (level & 8) != 0 and (int(info["kind"]) == KIND_TREE or (level & 32) != 0):
			var size_scale: float = float(items["heights"][n]) / float(info["height"])
			var radius: float = PlacerScript.collider_radius(int(info["kind"]), float(info["trunk"]), size_scale, float(items["heights"][n]))

			if radius > 0.0 and int(info["kind"]) == KIND_TREE:
				radius = TreeTrunks.standing_collider(str(info["name"]), ids[n], float(items["heights"][n]), radius)   # as wide as the model is drawn (tree_trunks.json)
			elif bool(info.get("snag", false)):
				radius = TreeTrunks.standing_collider(str(info["name"]), ids[n], float(items["heights"][n]), TreeTrunks.snag_fallback(float(info["height"]), float(items["heights"][n])))
			elif bool(info.get("column", false)):
				radius = float(info["trunk"]) * size_scale * 0.9   # a little inside the drawn column (tree_builder _succulent)

			if radius > 0.0:
				shapes.append([species_id, radius, p + Vector3(0.0, 1.2, 0.0)])
			elif bool(info.get("log", false)):
				# A long fallen log: a capsule along its length at its yaw (shape entry: species, radius, position, length, yaw).
				var log_size: Vector2 = PlacerScript.log_collider(float(items["heights"][n]), float(info["crown_m"]))

				if log_size.x > 0.0:
					shapes.append([species_id, log_size.x, p + Vector3(0.0, log_size.x, 0.0), log_size.y, float(items["yaws"][n])])

	# Glowing bark (everember) lights the ground around it, near the player only: one warm light per GLOW_CELL_M square, at most
	# GLOW_LIGHTS per chunk. The witness tree sends no light (only its leaf veins glow: R-FLORA-WITNESS-GLOW).
	if (level & 8) != 0:
		var lit: Dictionary = {}

		for n in range(count):
			var info: Dictionary = _species.get(ids[n] >> 16, {})

			if not info.has("glow") or lit.size() >= GLOW_LIGHTS:
				continue

			var p: Vector3 = items["positions"][n]
			var cell: Vector2i = Vector2i(int(floor(p.x / GLOW_CELL_M)), int(floor(p.z / GLOW_CELL_M)))

			if lit.has(cell):
				continue

			if float(items["heights"][n]) < float(info.get("young_below", 0.0)):
				continue

			lit[cell] = true
			var size_scale: float = float(items["heights"][n]) / float(info["height"])
			lights.append([info["glow"], float(info["glow_energy"]),
				maxf(8.0 + float(info["trunk"]) * size_scale * 4.0, float(items["heights"][n]) * 0.6),
				p + Vector3(0.0, maxf(2.0, float(items["heights"][n]) * float(info["glow_height"])), 0.0)])

	var draws: Array = []
	var stands: Dictionary = stand_cache()   # this plan's stand cache (stand_cache): local to the worker, so no lock

	for key in groups:
		var info: Dictionary = _species[key[0]]
		var indices: PackedInt32Array = groups[key]
		var tinted: bool = bool(info["tinted"])
		var stride: int = 16 if tinted else 12
		var buffer: PackedFloat32Array = PackedFloat32Array()
		buffer.resize(indices.size() * stride)

		for m in range(indices.size()):
			var n: int = indices[m]
			var size_scale: float = float(items["heights"][n]) / float(info["height"])
			var axes: Basis = Basis(Vector3.UP, float(items["yaws"][n])).scaled(Vector3.ONE * size_scale)
			# Sunk a little so slopes do not show a gap under the trunk; the sink shrinks with the plant (0.15 m for anything 1.9 m or taller), so a
			# 0.3 m blueberry keeps its height (Dave/Kathleen 2026-10-23).
			var origin: Vector3 = items["positions"][n] - Vector3(0.0, minf(0.15, 0.08 * float(items["heights"][n])), 0.0)
			var o: int = m * stride
			buffer[o] = axes.x.x
			buffer[o + 1] = axes.y.x
			buffer[o + 2] = axes.z.x
			buffer[o + 3] = origin.x
			buffer[o + 4] = axes.x.y
			buffer[o + 5] = axes.y.y
			buffer[o + 6] = axes.z.y
			buffer[o + 7] = origin.y
			buffer[o + 8] = axes.x.z
			buffer[o + 9] = axes.y.z
			buffer[o + 10] = axes.z.z
			buffer[o + 11] = origin.z

			if tinted:
				var custom: Color = _leaf_tint(ids[n], info, items["positions"][n], stands) if info["hardwood"] else (_conifer_tint(ids[n], _age_tint(info, float(items["heights"][n]))) if info["kind"] == KIND_TREE else info["tint"])
				# Glowing leaves: young trees glow weakly, grown ones fully.
				custom.a = clampf(float(items["heights"][n]) / float(info.get("young_below", 1.0)), 0.25, 1.0) if info.has("leaf_glow") else 0.0

				if (items.get("fruit_levels", {}) as Dictionary).has(int(ids[n])):
					custom.a = float(items["fruit_levels"][int(ids[n])])   # a fruit tree: the share of its fruit already picked (FRUIT_SHADER discards that share)
				buffer[o + 12] = custom.r
				buffer[o + 13] = custom.g
				buffer[o + 14] = custom.b
				buffer[o + 15] = custom.a

		draws.append([key, indices.size(), buffer])

	if not far_flowers.is_empty():
		var dots: PackedFloat32Array = PackedFloat32Array()
		dots.resize(far_flowers.size() * 16)

		for m in range(far_flowers.size()):
			var n: int = far_flowers[m]
			var head: Vector3 = items["positions"][n] + Vector3(0.0, float(items["heights"][n]) * 0.9, 0.0)
			var colour: Color = _species[ids[n] >> 16]["far_flower"]
			var o: int = m * 16
			dots[o] = 1.0
			dots[o + 3] = head.x
			dots[o + 5] = 1.0
			dots[o + 7] = head.y
			dots[o + 10] = 1.0
			dots[o + 11] = head.z
			dots[o + 12] = colour.r
			dots[o + 13] = colour.g
			dots[o + 14] = colour.b
			dots[o + 15] = 1.0

		draws.append([[-1, 0, 0, 0, TIER_FAR_FLOWER, false], far_flowers.size(), dots])

	return {"draws": draws, "shapes": shapes, "lights": lights, "shapes_key": hash(shapes)}


# Adds the next piece of a job's drawing: a batch of trunk colliders (each batch its own
# small body: one body taking a thousand shapes took most of a second), the glow lights, or
# one MultiMesh. Returns true when the drawing is complete.
func _apply_step(job: Dictionary) -> bool:
	var plan: Dictionary = job["plan"]
	var node: Node3D = job["node"]
	var shapes: Array = plan["shapes"]

	if int(job["shape"]) < shapes.size():
		var first: int = int(job["shape"])
		var last: int = mini(first + SHAPES_PER_BODY, shapes.size())
		var body: StaticBody3D = StaticBody3D.new()
		var shape_species: PackedInt32Array = PackedInt32Array()

		for k in range(first, last):
			var item: Array = shapes[k]
			var shape: CollisionShape3D = CollisionShape3D.new()
			if item.size() > 3:
				shape.shape = _log_shape(float(item[1]), float(item[3]))
				shape.basis = Basis(Vector3.UP, float(item[4])) * Basis(Vector3(0.0, 0.0, 1.0), PI * 0.5)
			else:
				shape.shape = _trunk_shape(float(item[1]))

			shape.position = item[2]
			body.add_child(shape)
			shape_species.append(int(item[0]))

		body.set_meta("species_ids", shape_species)

		if job["cnode"] == null:
			var holder: Node3D = Node3D.new()
			holder.name = "Colliders_%d_%d" % [job["chunk"].x, job["chunk"].y]
			add_child(holder)
			job["cnode"] = holder

		(job["cnode"] as Node3D).add_child(body)
		colliders += last - first
		job["shape"] = last
		return false

	if int(job["draw"]) == 0:
		for item in plan["lights"]:
			var light: OmniLight3D = OmniLight3D.new()
			light.light_color = item[0]
			light.light_energy = item[1]
			light.omni_range = item[2]
			light.shadow_enabled = false
			light.distance_fade_enabled = true
			light.distance_fade_begin = collision_m * 0.7
			light.distance_fade_length = collision_m * 0.3
			light.position = item[3]
			node.add_child(light)

	var draws: Array = plan["draws"]

	if int(job["draw"]) >= draws.size():
		return true

	var draw_plan: Array = draws[int(job["draw"])]
	job["draw"] = int(job["draw"]) + 1
	var key: Array = draw_plan[0]

	if key[4] == TIER_FAR_FLOWER:
		var dots: MultiMesh = MultiMesh.new()
		dots.transform_format = MultiMesh.TRANSFORM_3D
		dots.use_custom_data = true
		dots.mesh = _far_flower_mesh
		dots.instance_count = int(draw_plan[1])
		dots.buffer = draw_plan[2]
		var dot_draw: MultiMeshInstance3D = MultiMeshInstance3D.new()
		dot_draw.multimesh = dots
		dot_draw.visibility_range_end = far_flower_m + 0.71 * chunk_m   # the shader fades each dot by its own distance; this only culls the chunk
		dot_draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dot_draw.set_meta("kind", KIND_PLANT)
		dot_draw.set_meta("casts", false)
		dot_draw.set_meta("tier", TIER_FAR_FLOWER)
		dot_draw.set_meta("species", "far_flowers")
		node.add_child(dot_draw)
		instances += int(draw_plan[1])
		return int(job["draw"]) >= draws.size()

	var info: Dictionary = _species[key[0]]
	var multimesh: MultiMesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	var proxy_pass: bool = key[4] == TIER_PROXY
	var models: Array = info["near"] if (key[4] == TIER_FULL or key[4] == TIER_FULL_LIT) else (info["mid"] if key[4] == TIER_MID else info["far"])
	# A berry bush draws the models of the game's season (ripe berries, blossom, bare canes) and, once picked, the stripped ones (TreeBuilder.build's
	# season and stripped flags, Kathleen). Until the worker has built a season's models the plain ones above are used.
	if fruiting.has(str(_slugs.get(key[0], ""))):
		var seasonal: Dictionary = _seasonal.get("%s|%d" % [season, 1 if key.size() > 5 and bool(key[5]) else 0], {})   # a proxy-tier key has no stripped flag (5 entries)

		if seasonal.has(key[0]):
			var wanted_set: Array = seasonal[key[0]]
			var which: int = 0 if (key[4] == TIER_FULL or key[4] == TIER_FULL_LIT) else (2 if key[4] == TIER_MID and not (wanted_set[2] as Array).is_empty() else (0 if key[4] == TIER_MID else 1))
			models = _seasonal_meshes(wanted_set, which)

	multimesh.mesh = _impostors[key[0]]["mesh"] if key[4] == TIER_IMPOSTOR and _impostors.has(key[0]) else models[key[3] % models.size()]
	multimesh.use_custom_data = bool(info["tinted"])
	multimesh.instance_count = int(draw_plan[1])
	multimesh.buffer = draw_plan[2]
	var draw: MultiMeshInstance3D = MultiMeshInstance3D.new()
	draw.multimesh = multimesh
	draw.visibility_range_end = view_m[info["kind"]] + 0.7 * float(part_m[info["kind"]])
	var casts: bool = info["kind"] == KIND_TREE and (key[4] == TIER_FULL or proxy_pass or (key[4] == TIER_FAR and far_shadows))
	draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if proxy_pass else (GeometryInstance3D.SHADOW_CASTING_SETTING_ON if casts else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	draw.set_meta("kind", int(info["kind"]))      # for the GPU probe (src/debug/gpu_probe.gd)
	draw.set_meta("casts", casts)
	draw.set_meta("tier", int(key[4]))               # for the look rig (0 far, 1 full, 3 mid)
	draw.set_meta("species", str(_slugs.get(key[0], "")))
	node.add_child(draw)

	if multimesh.mesh != null:
		var seen_key: String = "m%d" % multimesh.mesh.get_instance_id()

		if Probe.is_new(seen_key):
			Probe.first_shown("flora %s tier %d" % [str(_slugs.get(key[0], "")), int(key[4])], seen_key)   # names a first-sight stall (BugsList 108)
	instances += 0 if proxy_pass else int(draw_plan[1])
	return int(job["draw"]) >= draws.size()


# A berry bush's seasonal models of one tier, made into meshes on the first draw (the worker leaves surface lists; one species' 2 to 4 meshes at a time).
func _seasonal_meshes(wanted_set: Array, which: int) -> Array:
	var models: Array = wanted_set[which]

	if not models.is_empty() and not models[0] is ArrayMesh:
		models = _meshes_of(models)
		wanted_set[which] = models

	return models


# The mid model of each variant: the full model with its triangles cut to about a third by mesh
# simplification (Godot's meshoptimizer, ImporterMesh.generate_lods), done once at startup.
# Variants with few triangles keep the full model.
# Simplified mid models (Godot's meshoptimizer, ImporterMesh.generate_lods, about a third of the
# triangles) for trees, made on a worker thread so the start-up does not wait for them; the
# main thread builds the meshes one or two per frame (apply_built) and swaps them into the
# species. Draws planned before a swap keep the full model, later ones use the mid model.
func _start_mid_task() -> void:
	if _mid_wanted.is_empty() or _mid_task != -1:
		return

	_mid_task = WorkerThreadPool.add_task(_decimate_task.bind(_mid_wanted), false, "flora mid models")
	_mid_wanted = []


func _decimate_task(wanted: Array) -> void:
	for item in wanted:
		var surfaces: Array = item[2]     # plain [[arrays, material], ...]: no mesh is read or made on this worker
		var triangles: int = 0
		var arrays_list: Array = []
		var materials: Array = []

		for surface in surfaces:
			var arrays: Array = surface[0]
			var index: Variant = arrays[Mesh.ARRAY_INDEX]

			if not index is PackedInt32Array:      # a surface without indices cannot be simplified: keep the full model
				triangles = -1
				break

			@warning_ignore("integer_division")
			triangles += (index as PackedInt32Array).size() / 3
			arrays_list.append(arrays)
			materials.append(surface[1])

		item[2] = []     # read: the bound task list must not keep every tree's full arrays for the session (the pool holds it until finish_tasks)

		if triangles < MID_MIN_TRIANGLES:
			continue

		var importer: ImporterMesh = ImporterMesh.new()

		for surface in range(arrays_list.size()):
			importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays_list[surface], [], {}, materials[surface], "")

		importer.generate_lods(MID_LOD_SCALE_MIN, 60.0, [])
		var out_arrays: Array = []

		for surface in range(importer.get_surface_count()):
			var arrays: Array = importer.get_surface_arrays(surface)

			if importer.get_surface_lod_count(surface) > 0:
				arrays[Mesh.ARRAY_INDEX] = importer.get_surface_lod_indices(surface, 0)

			out_arrays.append(arrays)

		_built_mutex.lock()
		_mid_ready.append([item[0], item[1], out_arrays, materials])
		_built_mutex.unlock()


func _apply_mid(limit: int) -> void:
	_built_mutex.lock()
	var due: Array = _mid_ready.slice(0, limit)
	_mid_ready = _mid_ready.slice(limit)
	_built_mutex.unlock()

	for item in due:
		var info: Dictionary = _species.get(item[0], {})

		if info.is_empty():
			continue

		var out: ArrayMesh = ArrayMesh.new()

		for surface in range(item[2].size()):
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, item[2][surface])
			out.surface_set_material(surface, item[3][surface])

		info["mid"][item[1]] = out


# One shared trunk shape per radius (to the centimetre).
func _trunk_shape(radius: float) -> CylinderShape3D:
	var key: int = int(round(radius * 100.0))
	var shape: CylinderShape3D = _trunk_shapes.get(key)

	if shape == null:
		shape = CylinderShape3D.new()
		shape.radius = float(key) / 100.0
		shape.height = 3.0 + 2.0 * maxf(shape.radius - 1.0, 0.0)   # a wide trunk (the everember's ~7 m) reaches down to the ground on its downhill side, up to a 45 degree slope
		_trunk_shapes[key] = shape

	return shape


# One shared capsule per radius and length (to the centimetre) for fallen logs; it stands upright, the caller lays it along the log.
func _log_shape(radius: float, length: float) -> CapsuleShape3D:
	var key: int = int(round(radius * 100.0)) * 100000 + int(round(length * 10.0))
	var shape: CapsuleShape3D = _trunk_shapes.get(-key)

	if shape == null:
		shape = CapsuleShape3D.new()
		shape.radius = radius
		shape.height = maxf(float(int(round(length * 10.0))) / 10.0, radius * 2.0)
		_trunk_shapes[-key] = shape

	return shape


func _clear_node(entry: Dictionary) -> void:
	var node: Node3D = entry.get("node")

	if node == null:
		return

	for child in node.get_children():
		if child is MultiMeshInstance3D:
			instances -= child.multimesh.instance_count
		elif child is StaticBody3D:
			colliders -= child.get_child_count()

	_throw_out(node)
	entry["node"] = null


# The chunk's trunk collider bodies (kept apart from its drawing so a redraw that leaves the trees alone keeps them).
func _clear_colliders(entry: Dictionary) -> void:
	var holder: Variant = entry.get("cnode")
	entry.erase("cnode")
	entry.erase("shapes_key")

	if holder == null or not is_instance_valid(holder):
		return

	_discard(holder)


# Draw statistics for the audit and the checks: MultiMesh nodes and instances held, by kind (tree, shrub, plant, in that order),
# and how many nodes hold fewer than 50 instances (the ones a merge would fold together).
func draw_stats() -> Dictionary:
	var nodes: Array = [0, 0, 0]
	var counts: Array = [0, 0, 0]
	var small: int = 0

	for chunk in _chunks:
		var node: Node3D = _chunks[chunk].get("node")

		if node == null:
			continue

		for child in node.get_children():
			if child is MultiMeshInstance3D:
				var kind: int = int(child.get_meta("kind", 0))
				nodes[kind] += 1
				counts[kind] += child.multimesh.instance_count

				if child.multimesh.instance_count < 50:
					small += 1

	return {"nodes": nodes, "instances": counts, "small": small}


static func _drawn_count(node: Node3D) -> int:
	var total: int = 0

	for child in node.get_children():
		if child is MultiMeshInstance3D and child.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			total += child.multimesh.instance_count

	return total


# Distance from the player to the nearest point of a chunk (flat).
func _distance(chunk: Vector2i, from_position: Vector3) -> float:
	var x0: float = float(chunk.x) * chunk_m
	var z0: float = float(chunk.y) * chunk_m
	var dx: float = maxf(maxf(x0 - from_position.x, from_position.x - (x0 + chunk_m)), 0.0)
	var dz: float = maxf(maxf(z0 - from_position.z, from_position.z - (z0 + chunk_m)), 0.0)
	return sqrt(dx * dx + dz * dz)


# One autumn leaf color per hardwood tree, fixed by the tree's id so it
# looks the same for every player and every visit.
static func _autumn_color(id: int, palette: Array[Color] = AUTUMN) -> Color:
	var mix: int = (id * 2654435761) & 0x7fffffff
	var base: Color = palette[mix % palette.size()]
	var shade: float = 0.9 + 0.2 * float((mix >> 8) % 100) / 100.0
	return Color(minf(base.r * shade, 1.0), minf(base.g * shade, 1.0), minf(base.b * shade, 1.0))


# Autumn colour by stand (WORLD_LOOKS_PLAN.md C1, Dave 31 Dec 2026): hardwoods group into stands (one jittered STAND_M cell each, nearest
# centre wins) and a stand turns one colour family together, like an aspen clone or one slope under one frost, so a wood reads as gold
# against dark pines instead of confetti. AUTUMN_FAMILIES index AUTUMN; a species with its own autumn palette (birch gold) takes one entry
# of it per stand. One tree in STAND_LONER keeps its own colour; each tree shades its stand's colour by STAND_SHADE. Same for every player.
const STAND_M := 80.0
const STAND_LONER := 10
const STAND_SHADE := 0.08
const AUTUMN_FAMILIES: Array = [
	[50, [0, 7, 13, 6]],          # gold
	[25, [1, 8, 9, 14]],          # orange
	[15, [10, 11, 12]],           # red
	[10, [3, 4, 5, 2]],           # rust
]


# The stand a spot belongs to: the cell whose jittered centre is nearest (a Voronoi cell about STAND_M across). cache (optional, one per chunk
# plan) keeps each cell's centre and each stand's base colour, so a chunk's trees share the hashing: same result with or without it.
static func autumn_stand(at: Vector3, cache: Dictionary = {}) -> Vector2i:
	var cell: Vector2i = Vector2i(floori(at.x / STAND_M), floori(at.z / STAND_M))
	var best: Vector2i = cell
	var best_d: float = INF

	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var c: Vector2i = cell + Vector2i(dx, dz)
			var centre: Vector2

			if cache.has(c):
				centre = cache[c]
			else:
				centre = _stand_centre(c)

				if cache.has(&"on"):
					cache[c] = centre

			var d: float = centre.distance_squared_to(Vector2(at.x, at.z))

			if d < best_d:
				best_d = d
				best = c

	return best


static func _stand_centre(c: Vector2i) -> Vector2:
	var h: int = _stand_hash(c)
	return (Vector2(c) + Vector2(float(h & 1023), float((h >> 10) & 1023)) / 1023.0) * STAND_M


# A new stand cache for autumn_stand, stand_base_color and stand_autumn_color (one per chunk plan; never shared between threads).
static func stand_cache() -> Dictionary:
	return {&"on": true}


static func _stand_hash(c: Vector2i) -> int:
	return ((c.x * 73856093) ^ (c.y * 19349663) ^ 0x5bd1e995) * 2654435761 & 0x7fffffff


# The colour a stand turns (before each tree's own shade): one family by weight from AUTUMN, or one entry of a species' own palette.
static func stand_base_color(at: Vector3, palette: Array[Color] = AUTUMN, cache: Dictionary = {}) -> Color:
	var stand: Vector2i = autumn_stand(at, cache)
	var h: int = _stand_hash(stand)

	if not is_same(palette, AUTUMN) and palette != AUTUMN:   # is_same first: most trees pass AUTUMN itself, so no 15-colour compare
		return palette[(h >> 8) % palette.size()]

	var key: Vector3i = Vector3i(stand.x, stand.y, 0)   # Vector3i: never equal to a cell's Vector2i centre key

	if cache.has(key):
		return cache[key]

	var roll: int = h % 100
	var family: Array = AUTUMN_FAMILIES[AUTUMN_FAMILIES.size() - 1][1]

	for f in AUTUMN_FAMILIES:
		if roll < int(f[0]):
			family = f[1]
			break

		roll -= int(f[0])

	var base: Color = AUTUMN[int(family[(h >> 8) % family.size()])]

	if cache.has(&"on"):
		cache[key] = base

	return base


static func stand_autumn_color(id: int, at: Vector3, palette: Array[Color] = AUTUMN, cache: Dictionary = {}) -> Color:
	var mix: int = (id * 2654435761) & 0x7fffffff

	if (mix >> 4) % STAND_LONER == 0:
		return _autumn_color(id, palette)

	var base: Color = stand_base_color(at, palette, cache)
	var shade: float = 1.0 - STAND_SHADE + 2.0 * STAND_SHADE * float((mix >> 8) % 100) / 100.0
	return Color(minf(base.r * shade, 1.0), minf(base.g * shade, 1.0), minf(base.b * shade, 1.0))


# The foliage tint for a species: grasses stay near the painted blade color,
# flowers show their bloom color, the rest take the species green.
const FLOWER_LEAF := Color(0.3, 0.46, 0.2)     # a meadow herb's leaf green before the 1.9 lift (alpine flowers' own colour)
const MEADOW_LEAF_TINT := Color(0.24, 0.47, 0.12)   # meadow wildflower clumps on the herb card: aims at sRGB about 115,140,70 in noon light, a touch darker than the grass


static func _plant_tint(entry: Dictionary, c: Array) -> Color:
	var base: Color = Color(float(c[0]), float(c[1]), float(c[2]))
	var shape: String = str(entry["shape"])

	if shape == "grass" or shape == "reed":
		return Color(1.0, 1.0, 1.0).lerp(_natural(base) * 2.2, 0.3)

	# The 26 meadow wildflowers (model "wildflower", shape "shrub": dandelion, yarrow, chamomile ...). Their shrub tint, the desaturated table colour times 1.5,
	# made the basal clumps pale grey-olive (Dino's #490 close-ups, 7 Nov), and the flower green times 1.9 made them a washed-out lime, lighter than the grass
	# (#497 look: clump sRGB 171,183,127 on ground 145,154,91). Real dandelion and yarrow leaves are a mid green a little darker and more saturated than the sward.
	if shape != "flower" and str(entry.get("model", "")) == "wildflower" and not entry.has("leaf_color"):
		return MEADOW_LEAF_TINT

	if shape == "flower":
		# The flower table's colour is the BLOOM colour (owlpetal pale blue, frostglass white, sea holly blue), but this tint lands on the leaves only (the heads carry
		# their own petal colour, tree_builder.gd WILDFLOWER_LOOKS), so pale-flowered plants grew grey-white leaf clumps (Kathreen 3 Nov 2026). Leaves are a natural
		# green with a quarter of the species colour, so a dark fantasy flower still has darker foliage. A row can name "leaf_color" to choose its own.
		var leaf: Color = Color(float(entry["leaf_color"][0]), float(entry["leaf_color"][1]), float(entry["leaf_color"][2])) if entry.has("leaf_color") else FLOWER_LEAF.lerp(base, 0.25)
		return leaf * 1.9

	if shape == "mushroom":
		return Color(1.0, 1.0, 1.0)   # modelled with its own colours (tree_builder MUSHROOM_LOOKS)

	return _natural(base) * 1.5


# The season of a day of the year (0 to 364), as GameClock.season() names it.
static func season_of_day(day: int) -> String:
	return ["spring", "summer", "autumn", "winter"][clampi(posmod(day, 365) * 4 / 365, 0, 3)]   # starter-calendar: a day number the caller already made local


# A hardwood's leaf tint for the season the view was told: fresh yellow-green in spring, the species' green in summer, its autumn colour in autumn
# (before any season is known: autumn, as before), brown dead leaves in winter (trees with a winter-bare model draw that instead).
# data/look/seasons.json is the contract; the per-tree variation stays fixed by the tree's id.
func _leaf_tint(id: int, info: Dictionary, at: Vector3, stands: Dictionary = {}) -> Color:
	var jitter: float = 0.9 + 0.2 * float(((id * 2654435761) & 0x7fffffff) % 1000) / 1000.0
	var green: Color = (info["tint"] as Color) * jitter

	match season:
		"spring":
			return green * Color(1.25, 1.3, 0.8)
		"summer":
			return green

	var autumn: Color = _autumn_tint(id, at, info.get("autumn", AUTUMN), stands)   # only autumn and winter need the stand lookup
	return autumn.lerp(Color(0.62, 0.46, 0.3) * 1.5, 0.7) if season == "winter" else autumn


# The leaf tint for a hardwood tree: its autumn color, scaled up because the
# painted leaf texture is light gray and the tint multiplies it. A species
# with its own autumn colors (birch: golden yellow) picks from those.
func _autumn_tint(id: int, at: Vector3, palette: Array[Color] = AUTUMN, stands: Dictionary = {}) -> Color:
	var c: Color = stand_autumn_color(id, at, palette, stands)
	return Color(c.r * 1.5, c.g * 1.5, c.b * 1.5)


# Species with a young color (balsam fir) are bright when small and darken as
# they grow.
static func _age_tint(info: Dictionary, height: float) -> Color:
	if not info.has("young_tint"):
		return info["tint"]

	var span: Array = info["young_m"]
	var t: float = clampf((height - float(span[0])) / maxf(float(span[1]) - float(span[0]), 0.1), 0.0, 1.0)
	return (info["young_tint"] as Color).lerp(info["tint"], t)


# Evergreens vary tree to tree like a real stand: dark blue-green spruce, mid
# green fir, and the odd bright lime young tree, fixed by the tree's id.
func _conifer_tint(id: int, base: Color) -> Color:
	var mix: int = (id * 2654435761) & 0x7fffffff
	var f: float = float(mix % 1000) / 1000.0
	var dark: Color = Color(0.82, 0.92, 0.86)
	var lime: Color = Color(1.15, 1.35, 0.8)

	if f < 0.1:
		return base * lime

	return base * dark.lerp(Color(1.0, 1.1, 0.95), (f - 0.1) / 0.9)


# Mutes a species color toward natural tones: a little less saturated and
# slightly darker, so greens read as foliage and not as paint.
static func _natural(c: Color) -> Color:
	var grey: float = 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
	return Color(lerpf(grey, c.r, 0.72) * 0.9, lerpf(grey, c.g, 0.72) * 0.9, lerpf(grey, c.b, 0.72) * 0.9)


# ---------------------------------------------------------------- meshes

# A stand-in mesh for a species at its reference height `h`.
func _make_mesh(entry: Dictionary, h: float) -> ArrayMesh:
	var mesh: ArrayMesh = ArrayMesh.new()
	var color: Array = entry["color"]
	var leaf: StandardMaterial3D = StandardMaterial3D.new()
	leaf.albedo_color = _natural(Color(float(color[0]), float(color[1]), float(color[2])))
	leaf.roughness = 1.0
	var broadleaf: bool = str(entry["shape"]) == "broadleaf"

	if broadleaf:
		# Each tree brings its own leaf color (multimesh instance color).
		leaf.albedo_color = Color.WHITE
		leaf.vertex_color_use_as_albedo = true
	var crown: float = float(entry["crown_m"])
	var trunk: float = maxf(float(entry["trunk_m"]), 0.03)

	match str(entry["shape"]):
		"broadleaf":
			_add(mesh, _cylinder(trunk * 0.7, trunk, h * 0.6, 6), Vector3(0.0, h * 0.3, 0.0), _hardwood_material)
			_add(mesh, _sphere(crown, minf(crown * 1.7, h * 0.75), 8, 5), Vector3(0.0, h - minf(crown * 0.85, h * 0.375), 0.0), leaf)
		"conifer":
			_add(mesh, _cylinder(trunk * 0.5, trunk, h * 0.35, 6), Vector3(0.0, h * 0.175, 0.0), _softwood_material)
			_add(mesh, _cylinder(0.0, crown, h * 0.82, 8), Vector3(0.0, h * 0.59, 0.0), leaf)
		"palm":
			_add(mesh, _cylinder(trunk * 0.8, trunk, h, 6), Vector3(0.0, h * 0.5, 0.0), _trunk_material)
			_add(mesh, _sphere(crown, crown * 0.6, 8, 4), Vector3(0.0, h, 0.0), leaf)
		"cactus":
			_add(mesh, _cylinder(trunk, trunk, h, 8), Vector3(0.0, h * 0.5, 0.0), leaf)
		"shrub":
			_add(mesh, _sphere(crown, h, 7, 4), Vector3(0.0, h * 0.5, 0.0), leaf)
		"mushroom":
			_add(mesh, _cylinder(0.03, 0.04, h * 0.7, 5), Vector3(0.0, h * 0.35, 0.0), _trunk_material)
			_add(mesh, _sphere(crown * 0.5, h * 0.4, 6, 3), Vector3(0.0, h * 0.75, 0.0), leaf)
		"fern":
			_add(mesh, _sphere(crown, h, 6, 3), Vector3(0.0, h * 0.4, 0.0), leaf)
		_:
			# grass, reed, flower: a thin cone tuft.
			_add(mesh, _cylinder(0.0, crown, h, 5), Vector3(0.0, h * 0.5, 0.0), leaf)

	return mesh


static func _cylinder(top: float, bottom: float, height: float, sides: int) -> PrimitiveMesh:
	var cylinder: CylinderMesh = CylinderMesh.new()
	cylinder.top_radius = top
	cylinder.bottom_radius = bottom
	cylinder.height = height
	cylinder.radial_segments = sides
	cylinder.rings = 1
	return cylinder


static func _sphere(radius: float, height: float, sides: int, rings: int) -> PrimitiveMesh:
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = radius
	sphere.height = height
	sphere.radial_segments = sides
	sphere.rings = rings
	return sphere


static func _add(mesh: ArrayMesh, part: PrimitiveMesh, offset: Vector3, material: Material) -> void:
	var arrays: Array = part.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]

	for n in range(vertices.size()):
		vertices[n] += offset

	arrays[Mesh.ARRAY_VERTEX] = vertices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)
