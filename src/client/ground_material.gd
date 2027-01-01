extends RefCounted

# The ground's look (starter-town playtest work): each voxel's ground
# material (terrain_layout.gd CHANNEL_MATERIAL) drawn in its soil or rock
# color from soils.json and rocks.json, blended across cells by the mesher
# (VoxelMesherTransvoxel TEXTURES_SINGLE_S4: CUSTOM1.x packs 4 material
# indices, CUSTOM1.y their 4 weights). Steep slopes darken toward bare
# stone (rock) or bare earth (soil); mud (lake and river beds) is glossy;
# the sea bed is muddied.

const Layout := preload("res://src/worldgen/runtime/terrain_layout.gd")
const PALETTE_SIZE := 64

const SHADER := """
shader_type spatial;
uniform vec3 palette[64];
// Ground detail (ART_DIRECTION.md step 2): six tileable surface textures in one array
// (0 turf, 1 forest litter, 2 gravel, 3 mud and clay, 4 sand, 5 rock). R is a brightness
// detail the soil colour is multiplied by, G and B a bump, A the height (the photo sets of
// assets/pbr/ground, packed by tools/pack_ground_pbr.py: R brightness, G and B the normal, A roughness). Each palette
// entry names the layer it uses; a mix of materials mixes the layers.
global uniform sampler2DArray ground_detail : filter_linear_mipmap, repeat_enable;
const float WIDE_TILE = 4.33;     // W3 G1: the second tile is 13 m when tile_m is 3 m
const float WIDE_SHARE = 0.4;     // its share of the 60/40 mix
const float WIDE_LIFT = 1.35;     // two uncorrelated copies mixed 60/40 keep about 0.72 of the contrast; this gives it back
const float HEIGHT_BLEND = 0.6;   // W3 G4: how much the photo height moves a layer's weight
const float HEIGHT_EDGE = 0.2;    // the width of the meeting band, in weight
const float VAST_SHADE = 0.12;    // W3 G3: brightness swing of the 300 m patches, either way
const float VAST_FAR = 0.22;      // the same past three grass-card radii, where the patch is the only thing that breaks a far field
// World looks W4 (WORLD_LOOKS_PLAN.md 4.2, world-looks/W4_CLIFFS_PLAN.md): cliff and mountain faces. Each part can be switched off for a picture
// (cliff_parts bits; GroundMaterial.cliff_parts_arg, --cliff-parts=N), so one weak part does not hold back the others (coordinator 1 Jan 2027).
const int CLIFF_STRETCH = 1;      // C1: Low reads a face from the side that faces it most, not the stretched top projection
const int CLIFF_SEAMS = 2;        // C2: Medium and up: sharper projection blend and wandering side tiles (the W1 peak's chevrons)
const int CLIFF_LEDGES = 4;       // C3: rock beds 1.5 to 4 m thick, lit lip and dark undercut
const int CLIFF_MOSS = 8;         // C5: moss on shaded ledges and gentle bare rock
const int CLIFF_VALUE = 16;       // C6: rock about twice as bright as lit turf (the W1 peak read near white)
const int CLIFF_CRACKS = 32;      // C4: joints and cracks cool blue-grey on the shaded side
uniform int cliff_parts = 63;
const float BED_M = 2.75;         // C3: mean bed thickness; each bed's lower edge moves by up to BED_JIT of it, so beds run 1.5 to 4 m
const float BED_JIT = 0.45;
const float BED_TILT_M = 12.0;    // C3: the beds rise and fall by this much over about 125 m (about 5 degrees)
const float ROCK_VALUE = 0.72;    // C6: rock albedo scale on steep rock
const vec3 MOSS_C = vec3(0.065, 0.085, 0.03);   // C5: dark moss (linear), under the turf's 0.15-0.22 green
const float LOW_WIDE_M = 60.0;    // Low reads the 13 m tile only this near (the photo detail is at full strength to 60 m)
uniform float layer_of[64];
uniform float layer_mean[6];
uniform float layer_strength[6];
uniform float layer_bump[6];            // how hard each layer's normal map tilts the surface
uniform bool has_pbr = false;           // the photo sets are loaded (A is roughness); false keeps the old tiles and the flat 0.92
uniform float tile_m = 3.0;             // metres one texture tile covers
global uniform bool ground_triplanar;          // Low skips the side projections
global uniform float ground_wet;                // 0 dry, 1 soaked by rain: darker and glossier (weather_look.gd)
global uniform vec4 ground_cloud_shade;   // moving cloud shadows (weather_look.gd): strength 0..1 (0 = off at Low), drift x, z, coverage
global uniform vec3 ground_sun_toward;          // unit vector from the ground toward the sun
global uniform float ground_snow;               // 0 bare, 1 snow lies on level ground (weather_look.gd)
global uniform float ground_grass_far;         // where the drawn grass cards end (grass_view.gd radius); the ground carries the meadow beyond it
global uniform vec4 ground_season_tint;       // data/look/seasons.json ground.grass: rgb tint_rgb, a ground_straw (grass_view.gd set_season): brown meadow in winter
global uniform sampler2D ground_canopy : filter_linear, hint_default_black;   // where trees shelter the ground (canopy_map.gd)
global uniform vec3 ground_canopy_box;                // its corner x, z and width in metres
global uniform float ground_puddle_any;         // the highest of them, already faded in caves; 0 skips the puddle work
global uniform float ground_puddle_ice;         // 0 open .. 1 frozen (ice.gd at 0.1 m)
global uniform vec4 ground_puddle_air;    // rain 0..1, wind 0..1, wind heading x, z (where it blows toward)
global uniform vec2 ground_puddle_origin; // a corner near the camera, in 60 m steps: the ripples are drawn from it, so they keep their precision far from 0
global uniform sampler2D ground_trail_map : filter_linear, repeat_enable, hint_default_black;   // worn game trails (grass_view.gd), 4 m texels over 1024 m
global uniform float ground_trail_draw;
global uniform sampler2D ground_run_map : filter_linear, repeat_disable, hint_default_black;   // rabbit runs and deer trails round the player (grass_view.gd, the grass's own run map)
global uniform vec2 ground_run_origin;    // its south-west corner, world x, z
global uniform float ground_run_size;         // metres it covers
global uniform vec4 ground_worn_earth;   // worn earth on bare ground (data/look/worn_earth.json): on 0/1, draw_m, dark, litter_cut
global uniform vec4 ground_worn_soil;  // the packed soil's colour (linear) and how much smoother it is
global uniform vec2 ground_summit_snow; // summit snow (weather_look.gd, art_weather_light.md 8.2.1): the island's summit height (0 none known), lowest patches as a share of it
global uniform bool ground_wet_look;          // set on by puddles.gd for the terrain (rain_look_design.md 3.4): wetness per layer (puddles.gd) instead of the one wet value
global uniform float ground_wet_streak;         // run-off streaks on steep rock, kept an hour longer than the face
global uniform vec2 ground_wet_wind; // where the wind blows toward (x, z): faces looking into it wet first
global uniform float ground_splash_rain;        // (rain_look_design.md 3.2): how hard it rains on open ground now; 0 skips the splash flecks
uniform vec3 pool_level = vec3(0.63, 0.68, 0.56);   // fen, bog, swamp: the hollow depth (puddle_hollow) from which still water stands (POOL_LEVEL)
global uniform vec3 ground_caustics;      // under water (underwater_look.gd): surface height, strength 0..1 (0 off), how deep the lines reach
// Mine veins near the camera (set_veins), in one small float texture shared by every ground chunk: VoxelLodTerrain draws each chunk with its
// own copy of this material, so a uniform set on it later never reaches the chunks already drawn (Lane A 4 Dec 2026: no ore ever showed, even
// forced magenta), but a texture is shared and updated in place. Column v (0..7): row 0 its line's start x, y, z and radius, row 1 its end
// x, y, z and metal (0 iron, 1 copper, 2 tin); row 2 column 0: r how many are set (0 skips the ore), g 1 = the rig's check (solid magenta).
uniform sampler2D vein_tex : hint_default_black, filter_nearest, repeat_disable;
// The lists the ground reads near the camera, in one small float texture shared by every chunk (as vein_tex; set_bogs, set_falls, set_list):
// row 0 bog iron patches (centre x, z, radius, strength 0..1, the share of its ore left), row 1 r each patch's generated ground height (ground
// dug below it shows no rust), row 2 the nearest waterfalls (base x, z, spray radius, strength 0..1), row 3 rg their base and top height (the
// walls are damp up to the top), row 4 r puddles per ground layer then worn tracks and peat (0 dry .. 1 full), row 5 r wetness per layer (turf,
// litter, gravel, mud, sand, rock), row 6 column 0 r how many bog patches are set (0 skips the rust), column 1 r how many falls.
uniform sampler2D ground_lists : hint_default_black, filter_nearest, repeat_disable;
varying vec3 world_pos;
varying vec3 world_normal;
varying vec4 material_indices;
varying vec4 material_weights;

vec4 ground_list(int col, int row) {
	return texelFetch(ground_lists, ivec2(col, row), 0);
}

vec4 decode_8bit_vec4(float v) {
	uint i = floatBitsToUint(v);
	return vec4(float(i & 255u), float((i >> 8u) & 255u), float((i >> 16u) & 255u), float((i >> 24u) & 255u));
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	material_indices = decode_8bit_vec4(CUSTOM1.x);
	material_weights = decode_8bit_vec4(CUSTOM1.y) / 255.0;
}

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash3(i), hash3(i + vec3(1.0, 0.0, 0.0)), f.x), mix(hash3(i + vec3(0.0, 1.0, 0.0)), hash3(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0.0, 0.0, 1.0)), hash3(i + vec3(1.0, 0.0, 1.0)), f.x), mix(hash3(i + vec3(0.0, 1.0, 1.0)), hash3(i + vec3(1.0, 1.0, 1.0)), f.x), f.y),
		f.z);
}

// Broken rock blocks on a face (Dave 27 Nov 2026: "can we put a texture on the mountain side its just smooth gray"): 2D cells in the face's
// own plane, [nearest cell's shade 0..1, edge closeness 0..1 (1 on a joint)]. Nine taps of one cheap hash each; at most two calls a pixel.
vec2 rock_blocks(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	float shade = 0.0;
	for (int x = -1; x <= 1; x++) {
		for (int y = -1; y <= 1; y++) {
			vec2 g = vec2(float(x), float(y));
			vec3 h = fract(vec3((i + g).xyx) * vec3(0.1031, 0.1030, 0.0973));   // one hash a tap: offset x, y and the cell's shade
			h += dot(h, h.yxz + 33.33);
			h = fract((h.xxy + h.yzz) * h.zyx);
			vec2 r = g + h.xy - f;
			float d = dot(r, r);
			if (d < d1) { d2 = d1; d1 = d; shade = h.z; } else if (d < d2) { d2 = d; }
		}
	}
	return vec2(shade, 1.0 - smoothstep(0.04, 0.16, sqrt(d2) - sqrt(d1)));
}

// Puddles: an exact integer hash, so puddles.gd draws the same hollows on the CPU (the splash under a foot).
float puddle_hash(ivec2 c) {
	uint h = uint(c.x) * 374761393u + uint(c.y) * 668265263u;
	h = (h ^ (h >> 13u)) * 1274126177u;
	h = h ^ (h >> 16u);
	return float(h & 16777215u) / 16777215.0;
}

float puddle_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	ivec2 c = ivec2(i);
	return mix(mix(puddle_hash(c), puddle_hash(c + ivec2(1, 0)), f.x), mix(puddle_hash(c + ivec2(0, 1)), puddle_hash(c + ivec2(1, 1)), f.x), f.y);
}

// 0 .. 1: higher is a deeper hollow. Two sizes, about 3.6 m and 1.1 m.
float puddle_hollow(vec2 xz) {
	return 0.65 * puddle_noise(xz * 0.28) + 0.35 * puddle_noise(xz * 0.9 + vec2(4.0));
}

// One layer of rain rings on a jittered 0.3 m grid: the slope of the water surface (x, z) at `q` (metres from ground_puddle_origin).
vec2 rain_rings(vec2 q, float rain, float t, int salt) {
	vec2 cell = floor(q / 0.3);
	ivec2 c = ivec2(cell) + ivec2(salt * 7, salt * 13);
	float offset = puddle_hash(c + ivec2(41, 11));
	float cycle = floor(t / 0.6 + offset);
	float phase = fract(t / 0.6 + offset);
	if (puddle_hash(c + ivec2(int(cycle) * 7, 3)) > rain) {
		return vec2(0.0);
	}
	vec2 centre = (cell + vec2(0.35) + 0.3 * vec2(puddle_hash(c + ivec2(17, 3)), puddle_hash(c + ivec2(5, 29)))) * 0.3;
	vec2 away = q - centre;
	float d = length(away);
	float off_ring = d - phase * 0.11;
	float bump = exp(-off_ring * off_ring / 0.00012) * (1.0 - phase);
	return away / max(d, 0.001) * bump * sin(off_ring * 160.0) * 0.6;
}

// A splash crown where a drop lands on hard ground (rain_look_design.md 3.2): a 0.25 m grid of cells, each landing at its own phase in a
// 0.5 s cycle and showing for 0.12 s (a pale dot that opens into a ring about 3 cm across); more cells land the harder it rains.
float rain_crowns(vec2 q, float rain, float t, int salt) {
	vec2 cell = floor(q / 0.25);
	ivec2 c = ivec2(cell) + ivec2(salt * 11, salt * 5);
	float offset = puddle_hash(c + ivec2(23, 7));
	float cycle = floor(t / 0.5 + offset);
	float phase = fract(t / 0.5 + offset) / 0.24;
	if (phase > 1.0 || puddle_hash(c + ivec2(int(cycle) * 5, 9)) > rain) {
		return 0.0;
	}
	vec2 centre = (cell + vec2(0.3) + 0.4 * vec2(puddle_hash(c + ivec2(13, 2)), puddle_hash(c + ivec2(3, 31)))) * 0.25;
	float d = length(q - centre);
	float ring = 1.0 - smoothstep(0.004, 0.012, abs(d - 0.03 * phase));
	float drop = 1.0 - smoothstep(0.008, 0.02, d + 0.02 * phase);
	return max(ring, drop) * (1.0 - phase);
}

void fragment() {
	float total = max(dot(material_weights, vec4(1.0)), 0.0001);
	vec3 color = vec3(0.0);
	float stone = 0.0;
	float mud = 0.0;
	float peat = 0.0;
	vec3 wet_kind = vec3(0.0);              // fen, bog, swamp (terrain_layout.gd MATERIAL_FEN 29, MATERIAL_BOG 30, MATERIAL_SWAMP 31)
	for (int n = 0; n < 4; n++) {
		int index = clamp(int(material_indices[n] + 0.5), 0, 63);
		color += palette[index] * material_weights[n];
		stone += (index >= 32 || index == 0) ? material_weights[n] : 0.0;
		mud += (index == 16) ? material_weights[n] : 0.0;
		peat += (index == 6 || index == 29 || index == 30) ? material_weights[n] : 0.0;
		wet_kind += vec3(index == 29 ? 1.0 : 0.0, index == 30 ? 1.0 : 0.0, index == 31 ? 1.0 : 0.0) * material_weights[n];
	}
	color /= total;
	stone /= total;
	mud /= total;
	peat /= total;
	wet_kind /= total;
	float wetland = wet_kind.x + wet_kind.y + wet_kind.z;

	// The table colors are display (sRGB) values; convert so they read as
	// intended, then mute them toward natural earth tones.
	color = pow(color, vec3(2.2));
	float grey = dot(color, vec3(0.299, 0.587, 0.114));
	color = mix(vec3(grey), color, 0.78) * 1.25;

	float slope = 1.0 - clamp(world_normal.y, 0.0, 1.0);
	float rock_mask = smoothstep(0.3, 0.6, slope);
	// Grass and soil hold on a hillside only up to a point (owner, 2026-10-20: real slopes
	// lose their cover in patches and keep it on ledges): the cover thins as the slope grows,
	// with noise so it breaks up in patches; flat ledges keep theirs because their own surface
	// is flat. grass_view.gd uses the same rule to place the grass.
	float cover_noise = 0.6 * vnoise(world_pos * 0.45) + 0.4 * vnoise(world_pos * 1.6 + 5.0);
	float cover = 1.0 - smoothstep(0.14, 0.42, slope + (cover_noise - 0.5) * 0.24);
	float bare = (1.0 - stone) * (1.0 - cover);
	rock_mask = max(rock_mask, bare);
	// Steep faces: stone turns toward grey rock, soil toward darker bare earth.
	vec3 steep_tint = mix(vec3(0.40, 0.31, 0.21), vec3(0.42, 0.40, 0.38), stone);
	color = mix(color, color * 0.7 + steep_tint * 0.15, rock_mask);
	// Where the cover has failed the stone beneath shows through.
	color = mix(color, vec3(0.22, 0.205, 0.185), bare * 0.8);

	// Detail: broad noise for patches, painted textures for the surface up close. The
	// texture fades out with distance so far ground stays calm and cheap.
	float dist = length(VERTEX);
	float closeness = 1.0 - smoothstep(60.0, 260.0, dist);
	float large = vnoise(world_pos * 0.012);
	float medium = vnoise(world_pos * 0.31) * 0.6 + vnoise(world_pos * 0.9 + 7.0) * 0.4;
	color *= 1.0 + (medium - 0.5) * 0.35 * (1.0 - 0.7 * smoothstep(100.0, 400.0, dist));

	float lw[6];
	for (int k = 0; k < 6; k++) {
		lw[k] = 0.0;
	}
	for (int n = 0; n < 4; n++) {
		int index = clamp(int(material_indices[n] + 0.5), 0, 63);
		lw[clamp(int(layer_of[index] + 0.5), 0, 5)] += material_weights[n] / total;
	}
	// Slopes that lose their cover turn to loose ground first (owner, 2026-10-20): gravel, or sand
	// and gravel where the rock is soft or the patch is dry (broad noise picks), and only the
	// steepest faces show bare cracked rock: from about 42 degrees in patches and everywhere past about 50 (the tiles' own bare rock, TERRAIN
	// 74; Dave 27 Nov 2026 on the rocky ground pictures: "we should give them a rocky texture"; it began at 58 degrees, so mountainsides
	// drew as smooth gravel and sand). The loose ground stays on the gentler bare slopes below, where the fallen rocks lie.
	float face = smoothstep(0.26, 0.36, slope + (cover_noise - 0.5) * 0.12);
	rock_mask = max(rock_mask, face);   // a face that steep is rock even on stone ground, where rock_mask alone came in only from 0.3 to 0.6
	float scree = rock_mask * (1.0 - face);
	float sandy = smoothstep(0.35, 0.65, vnoise(world_pos * 0.017 + 3.0)) * (1.0 - stone * 0.6);
	for (int k = 0; k < 5; k++) {
		lw[k] *= 1.0 - rock_mask;
	}
	lw[2] += scree * (1.0 - 0.55 * sandy);
	lw[4] += scree * 0.55 * sandy;
	lw[5] = mix(lw[5] * (1.0 - scree), 1.0, face * rock_mask);
	color = mix(color, mix(vec3(0.27, 0.25, 0.22), vec3(0.40, 0.34, 0.24), sandy), scree * 0.5);

	// The projections follow the triangle's own facing where it differs a lot from the smoothed vertex normal (Dino's cave shots 6 Nov 2026: a
	// thin steep step in a cave floor, where carved shapes meet, has vertex normals averaged with the flat floor, so it took the top projection
	// and drew a strip of long vertical streaks; the same at a pool's rim drew a pale band like a plank).
	vec3 face_normal = normalize(cross(dFdx(world_pos), dFdy(world_pos)));
	float sliver = smoothstep(0.25, 0.5, abs(world_normal.y) - abs(face_normal.y));
	vec3 tri_normal = normalize(mix(abs(world_normal), abs(face_normal), sliver));
	vec3 tw = vec3(0.0, 1.0, 0.0);
	if (ground_triplanar && tri_normal.y < 0.93) {
		tw = pow(tri_normal, vec3((cliff_parts & CLIFF_SEAMS) != 0 ? 8.0 : 4.0));   // C2: power 8 keeps two crossing copies to a narrow seam
		tw /= tw.x + tw.y + tw.z;
	}
	float detail = 0.0;
	float contrast = 0.0;
	vec2 slope_push = vec2(0.0);
	float tex_rough = 0.0;
	float rough_w = 0.0;
	vec2 uv_top = world_pos.xz / tile_m;
	vec2 uv_x = world_pos.zy / tile_m;
	vec2 uv_z = world_pos.xy / tile_m;
	// Past 260 m (closeness 0) the photo detail, bump and roughness all fade to nothing below, so no texture is read there at all.
	if (closeness > 0.0) {
		// World looks W3 (WORLD_LOOKS_PLAN.md 4.1, Dave 30 Dec 2026: "missing textures and roughness ... overly smooth and bland"). G2, Medium and
		// up: the 3 m tile wanders by up to 0.6 of a tile over about 14 m, so its grid never lines up into rows across a field. Low skips it.
		if (ground_triplanar) {
			uv_top += (vec2(vnoise(world_pos * 0.07), vnoise(world_pos * 0.07 + 19.0)) - 0.5) * 0.6;
			if ((cliff_parts & CLIFF_SEAMS) != 0 && tw.y < 0.99) {   // C2: the side tiles wander too, so a face's 3 m grid does not line up into chevrons
				vec2 side_wander = (vec2(vnoise(world_pos * 0.07 + 37.0), vnoise(world_pos * 0.07 + 53.0)) - 0.5) * 0.6;
				uv_x += side_wander;
				uv_z += side_wander;
			}
		}
		// G1: a second, 13 m tile of the same photo on the top projection, mixed 60/40, so patch-size detail shows with the pebble-size detail
		// and the 3 m repeat breaks up. The mix of two copies is flatter than one, so the detail is pushed back by WIDE_LIFT. One tap a layer.
		vec2 uv_wide = world_pos.xz / (tile_m * WIDE_TILE) + vec2(0.37, 0.71);
		if (!ground_triplanar) {
			// Low: top projection only, no height blend, so one pass with no arrays (Lane A W3: the array path cost Low frame time). The 13 m
			// tap only within LOW_WIDE_M (fading out over its last 15 m), so Low pays the second tap only on the near ground.
			float wide_w = WIDE_SHARE * (1.0 - smoothstep(LOW_WIDE_M - 15.0, LOW_WIDE_M, dist));
			float lift = mix(1.0, WIDE_LIFT, wide_w / WIDE_SHARE);
			// C1: on a face steeper than about 55 degrees the top projection stretches into streaks; Low reads the side that faces it most
			// instead (the same one tap, so no extra cost). The bump is in the top projection's frame, so it is dropped there.
			float push_w = 1.0;
			if ((cliff_parts & CLIFF_STRETCH) != 0 && tri_normal.y < 0.57) {
				bool side_x = tri_normal.x > tri_normal.z;
				uv_top = side_x ? uv_x : uv_z;
				uv_wide = (side_x ? world_pos.zy : world_pos.xy) / (tile_m * WIDE_TILE) + vec2(0.37, 0.71);
				push_w = 0.0;
			}
			for (int k = 0; k < 6; k++) {
				if (lw[k] < 0.02) {
					continue;
				}
				vec4 t = texture(ground_detail, vec3(uv_top, float(k)));
				if (wide_w > 0.0) {
					t = mix(t, texture(ground_detail, vec3(uv_wide, float(k))), wide_w);
				}
				detail += (t.r - layer_mean[k]) * lift * layer_strength[k] * lw[k];
				slope_push += (t.gb * 2.0 - 1.0) * lift * layer_bump[k] * lw[k] * push_w;
				tex_rough += t.a * lw[k];
				rough_w += lw[k];
			}
		} else {
			vec4 tk[6];
			float dk[6];
			for (int k = 0; k < 6; k++) {
				tk[k] = vec4(0.5);
				dk[k] = 0.0;
				if (lw[k] < 0.02) {
					continue;
				}
				vec4 t = mix(texture(ground_detail, vec3(uv_top, float(k))), texture(ground_detail, vec3(uv_wide, float(k))), WIDE_SHARE);
				float d = layer_mean[k] + (t.r - layer_mean[k]) * WIDE_LIFT;
				if (tw.y < 0.99) {
					d = d * tw.y + texture(ground_detail, vec3(uv_x, float(k))).r * tw.x + texture(ground_detail, vec3(uv_z, float(k))).r * tw.z;
				}
				tk[k] = t;
				dk[k] = d;
			}
			// G4, Medium and up: where two layers meet, the one whose texture stands higher there wins (the photo brightness stands in for height):
			// pebbles show through soil at their tops, not as a fade. hw keeps each layer's share of the whole (Low takes the path above).
			float hw[6];
			float h_top = -1.0;
			for (int k = 0; k < 6; k++) {
				hw[k] = lw[k];
				if (lw[k] >= 0.02) {
					h_top = max(h_top, lw[k] + HEIGHT_BLEND * (dk[k] - layer_mean[k]));
				}
			}
			if (h_top > -1.0) {
				float h_sum = 0.0;
				float l_sum = 0.0;
				for (int k = 0; k < 6; k++) {
					if (lw[k] >= 0.02) {
						hw[k] = max(lw[k] + HEIGHT_BLEND * (dk[k] - layer_mean[k]) - h_top + HEIGHT_EDGE, 0.0);
						h_sum += hw[k];
						l_sum += lw[k];
					}
				}
				for (int k = 0; k < 6; k++) {
					hw[k] = lw[k] >= 0.02 ? hw[k] * l_sum / max(h_sum, 0.0001) : lw[k];
				}
			}
			for (int k = 0; k < 6; k++) {
				if (lw[k] < 0.02) {
					continue;
				}
				vec2 b = (tk[k].gb * 2.0 - 1.0) * WIDE_LIFT;   // the 60/40 mix flattens the bump as it does the brightness
				detail += (dk[k] - layer_mean[k]) * layer_strength[k] * hw[k];
				slope_push += b * tw.y * layer_bump[k] * hw[k];
				tex_rough += tk[k].a * hw[k];
				rough_w += hw[k];
			}
		}
	}
	color *= 1.0 + detail * closeness;
	// Grassy ground takes the colour of the grass drawn on it (grass_view.gd), so the meadow reads
	// as one green carpet near and far, and no dark soil shows between the blades.
	vec3 meadow = mix(vec3(0.15, 0.25, 0.07), vec3(0.22, 0.27, 0.08), large) * (0.85 + 0.3 * medium) * ground_season_tint.rgb;
	// Season (seasons.json ground_straw): the meadow turns to dead straw and brown, lighter and darker in patches (Dave 14 Dec 2026).
	meadow = mix(meadow, mix(vec3(0.20, 0.14, 0.07), vec3(0.30, 0.23, 0.11), large) * (0.85 + 0.3 * medium), ground_season_tint.a);
	color = mix(color, meadow, 0.8 * lw[0] * cover);
	// Far field of the meadow (step 2): past the drawn grass the grassy ground carries grass-like streaks
	// and clump mottling, so the meadow fades into grass-coloured ground instead of stopping. Only where
	// it shows (grass soil, beyond 60 percent of the card radius), about 40 ALU there.
	float field = smoothstep(ground_grass_far * 0.6, ground_grass_far, dist) * (1.0 - smoothstep(ground_grass_far * 5.0, ground_grass_far * 9.0, dist)) * lw[0] * cover;
	if (field > 0.01) {
		float streak = vnoise(vec3(world_pos.x * 5.0, 0.0, world_pos.z * 1.4));
		float clump = vnoise(vec3(world_pos.x * 0.9, 0.0, world_pos.z * 0.9));
		color *= 1.0 + field * ((streak - 0.5) * 0.3 + (clump - 0.5) * 0.35);
		color = mix(color, color * vec3(1.05, 1.08, 0.9), field * 0.3);
	}
	// Broad patches of dry and lush, so wide fields are not one flat color.
	color *= mix(vec3(1.06, 1.0, 0.86), vec3(0.92, 1.04, 0.94), large);
	// G3 and G6: a second, 300 m scale of the same: soil water and sun change the ground over hundreds of metres, so a far valley shows broad
	// patches past the grass cards, not one flat colour. Dry patches are paler and warmer, lush ones darker (up to VAST_SHADE either way).
	// One ALU noise (the plan's noise texture was not needed). Under the drawn grass cards the turf keeps its colour, because the cards
	// (grass_view.gd) do not take the patch: no ring where the cards end. Every tier.
	// Laptop W3 check (5be5fa2c): at +-12 % the far patches did not show, so past the grass cards they grow to VAST_FAR (far valleys read by
	// colour masses, M2/M4 in the plan).
	float vast = smoothstep(0.25, 0.75, vnoise(world_pos * vec3(0.0033, 0.0, 0.0033) + 41.0));
	float vast_w = 1.0 - lw[0] * cover * (1.0 - smoothstep(ground_grass_far * 0.6, ground_grass_far, dist));
	float vast_far = smoothstep(ground_grass_far, ground_grass_far * 3.0, dist);
	vec3 vast_tint = mix(vec3(1.04, 1.0, 0.9), vec3(0.95, 1.03, 0.97), vast);
	vast_tint = mix(vec3(1.0), vast_tint, 1.0 + vast_far);   // the hue swing doubles far away
	color *= mix(vec3(1.0), vast_tint * (1.0 + mix(VAST_SHADE, VAST_FAR, vast_far) * (1.0 - 2.0 * vast)), vast_w);

	// Fen, bog and swamp (Dave 21 Nov 2026: "make fens, bogs and swamps stand out"): dark, wet ground that reads as a dark patch from far off,
	// each its own: fen near-black peat with sedge-green flecks, bog brown with rust-red and ochre-green moss, swamp black mud. Linear colours.
	if (wetland > 0.01) {
		float mottle = vnoise(world_pos * 0.45) * 0.6 + vnoise(world_pos * 1.7 + 3.0) * 0.4;
		float moss_patch = vnoise(world_pos * 0.08 + 9.0);
		vec3 fen_c = mix(vec3(0.035, 0.032, 0.016), vec3(0.06, 0.075, 0.022), smoothstep(0.5, 0.78, mottle));
		vec3 bog_c = mix(vec3(0.05, 0.03, 0.016), mix(vec3(0.15, 0.05, 0.025), vec3(0.11, 0.11, 0.035), moss_patch), smoothstep(0.45, 0.75, mottle));
		vec3 swamp_c = vec3(0.022, 0.019, 0.014) * (0.85 + 0.3 * mottle);
		vec3 wet_c = (fen_c * wet_kind.x + bog_c * wet_kind.y + swamp_c * wet_kind.z) / wetland;
		color = mix(color, wet_c * (1.0 + 0.5 * detail * closeness), min(wetland, 1.0) * (1.0 - rock_mask));
	}

	// Rock strata on steep faces: bands that wander with the surface.
	// The bands are about 2.5 m thick, so from far away they alias into wavy ripples across a cliff
	// (owner screenshot, build 393): they fade out with distance and are a little gentler near.
	float strata_fade = 1.0 - smoothstep(60.0, 220.0, dist);
	float bed_lip = 0.0;   // C3 and C5: 1 on the lit top lip of a bed
	if ((cliff_parts & CLIFF_LEDGES) == 0) {
		float strata = vnoise(vec3(world_pos.x * 0.03, world_pos.y * 0.4 + large * 3.0, world_pos.z * 0.03));
		color *= mix(1.0, 0.86 + 0.28 * strata, rock_mask * strata_fade);
	} else {
		// C3: beds of rock. b counts beds up the face; a slow noise tilts them. Each bed's lower edge moves by a hash of its number, so the
		// beds run 1.5 to 4 m thick. t is the height inside the bed, 0 at its foot and 1 at its top: the top is a lit lip (the shelf) and
		// just under it the face is cut back into shadow, so each ledge reads as a light line over a dark one. Each bed has its own tone.
		// The lines fade by the pixel's size in beds (fwidth), not by distance, so they never shimmer; the bed tone stays to twice as far
		// at half strength, so a far cliff reads layered (plan pass 14).
		float b = (world_pos.y + (vnoise(world_pos * vec3(0.008, 0.0, 0.008) + 71.0) - 0.5) * BED_TILT_M) / BED_M;
		float bi = floor(b);
		float f = b - bi;
		float o0 = hash3(vec3(bi, 3.0, 7.0)) * BED_JIT;
		float o1 = hash3(vec3(bi + 1.0, 3.0, 7.0)) * BED_JIT;
		float om = hash3(vec3(bi - 1.0, 3.0, 7.0)) * BED_JIT;
		bool lower = f < o0;   // below this bed's moved foot: still the bed under it
		float bed_t = lower ? (f + 1.0 - om) / (1.0 + o0 - om) : (f - o0) / (1.0 + o1 - o0);
		float bed_id = lower ? bi - 1.0 : bi;
		float px = fwidth(b);
		float line_k = 1.0 - smoothstep(0.04, 0.12, px);
		float tone_k = (1.0 - smoothstep(0.25, 0.6, px)) * mix(1.0, 0.5, smoothstep(60.0, 220.0, dist));
		bed_lip = smoothstep(0.9, 0.97, bed_t) * line_k;
		float under = smoothstep(0.76, 0.84, bed_t) * (1.0 - smoothstep(0.87, 0.92, bed_t)) * line_k;   // the undercut, under the lip (review of #3248)
		float bed_w = rock_mask * smoothstep(0.26, 0.45, slope);   // the same faces as steep_rock below
		float bed_shade = (1.0 + 0.22 * (hash3(vec3(bed_id, 11.0, 5.0)) - 0.5) * 2.0 * tone_k) * (1.0 + 0.3 * bed_lip) * (1.0 - 0.45 * under);
		color *= mix(1.0, bed_shade, bed_w);
		bed_lip *= bed_w;
	}

	// Mountain macro look (Tyler, 2026-10-21: far rock was one smooth lilac blob once the detail faded):
	// colour and shading that survive distance. Broad patches of warm, cool and rusty rock on steep faces, and
	// creases (where the surface bends sharply) darkened so gullies and ridges read from far away.
	float macro_a = vnoise(world_pos * vec3(0.006, 0.02, 0.006));
	float macro_b = vnoise(world_pos * vec3(0.02, 0.05, 0.02) + 11.0);
	vec3 rock_color = mix(vec3(0.24, 0.25, 0.27), vec3(0.30, 0.25, 0.20), smoothstep(0.3, 0.7, macro_a));
	rock_color = mix(rock_color, vec3(0.34, 0.22, 0.15), smoothstep(0.62, 0.8, macro_b) * 0.5);
	float steep_rock = rock_mask * smoothstep(0.26, 0.45, slope);   // from the same 42 degrees as the face above, so far mountainsides read as rock
	color = mix(color, rock_color * (0.8 + 0.5 * macro_b), steep_rock * 0.8);   // 0.6 left the faces pale (rocks8)
	if ((cliff_parts & CLIFF_VALUE) != 0) {
		color *= mix(1.0, ROCK_VALUE, steep_rock);   // C6: before the snow, so snow keeps its brightness; ore and coal outcrops are models, not this
	}
	float shade_side = 1.0 - clamp(dot(world_normal, ground_sun_toward), 0.0, 1.0);   // C4 and C5: 1 on the side away from the sun
	// The rocky texture itself (Dave 27 Nov 2026: "can we put a texture on the mountain side its just smooth gray"): blocks a few metres
	// across, each its own shade, with dark joints between and a finer set of cracks near, on all bare mountainside from about 25 degrees (the
	// terrain's smoothed normals put most mountain foot slopes at 30 to 40 degrees, under the 42 of steep_rock: rocks9 showed no blocks
	// there). Laid in the slope's own plane (along the contour and down the fall line), so neither a face nor a gentle slope stretches them.
	// The joints fade past 250 m (they would shimmer), the block shades carry on so a far mountainside still reads as broken rock.
	// Low (no triplanar) draws the blocks to 120 m only, fading from 80 m (rocks10/11: +1.5 then +1.15 ms at Low).
	float block_reach = ground_triplanar ? 100000.0 : 120.0;
	float rocky = rock_mask * smoothstep(0.1, 0.2, slope) * (1.0 - smoothstep(block_reach * 0.67, block_reach, dist));
	if (rocky > 0.01) {
		float tilt_len = max(length(world_normal.xz), 0.0001);
		vec2 fall_dir = world_normal.xz / tilt_len;
		vec2 slope_uv = vec2(world_pos.x * -fall_dir.y + world_pos.z * fall_dir.x, dot(world_pos.xz, fall_dir) * world_normal.y - world_pos.y * tilt_len);
		vec2 big = rock_blocks(slope_uv * vec2(0.24, 0.36));
		float joints = big.y * (1.0 - smoothstep(150.0, 250.0, dist));
		float cracks = 0.0;
		if (ground_triplanar && dist < 60.0) {   // Low (no triplanar) keeps the blocks and joints only
			cracks = rock_blocks(slope_uv * vec2(0.9, 1.3) + 5.0).y * (1.0 - smoothstep(30.0, 60.0, dist));
		}
		float block_shade = 0.66 + 0.6 * big.x;
		color *= mix(1.0, block_shade * (1.0 - 0.6 * joints) * (1.0 - 0.4 * cracks), rocky);
		if ((cliff_parts & CLIFF_CRACKS) != 0) {   // C4: in shade a crack takes the sky's blue-grey light; in sun it stays warm (plan pass 16)
			color *= mix(vec3(1.0), vec3(0.86, 0.93, 1.12), clamp(joints * 0.7 + cracks, 0.0, 1.0) * shade_side * rocky);
		}
	}
	float crease = clamp(length(fwidth(world_normal)) * 4.0, 0.0, 1.0);
	color *= 1.0 - 0.3 * crease * rock_mask;
	if ((cliff_parts & CLIFF_MOSS) != 0) {
		// C5: moss holds where water and shade stay: on bed lips and on bare rock gentler than about 35 degrees, more on the side away from
		// the sun, in patches, thinning out above 700 m. Not on a vertical face. The snow below covers it.
		// Stone ground counts as rock here (rock_mask is 0 on gentle stone); only from about 15 degrees, so flat floors (caves) stay bare.
		float gentle = max(rock_mask, stone * smoothstep(0.04, 0.1, slope)) * (1.0 - smoothstep(0.12, 0.2, slope));
		float moss_w = max(gentle, bed_lip * 0.7) * (0.35 + 0.65 * shade_side) * (1.0 - smoothstep(700.0, 1000.0, world_pos.y)) * (1.0 - ground_snow);
		if (moss_w > 0.0) {   // the patch noise only where moss can be (turf skips it)
			moss_w *= smoothstep(0.35, 0.65, vnoise(world_pos * 0.15 + 29.0));
			color = mix(color, MOSS_C * (0.8 + 0.4 * medium), moss_w * 0.75);
		}
	}

	// Sea bed and shallows: wet, muddy.
	color = mix(vec3(0.07, 0.065, 0.05), color, smoothstep(-3.0, 0.0, world_pos.y));

	// Beach (31 Oct 2026): within a few metres of sea level the ground is sand whatever the cover below it: pale above the waterline, darker and wet at it. Not on steep ground (cliffs and
	// rock stay rock), and the edge of the beach wanders with noise so it is not a contour line. The beach reaches up to about 5 to 7 m (it was 3 to 4.6 m): the soil layers change at 8 m cells, and a 12 to 16 m dark square of forest soil stood in the sand under a willow at x 52548, z 66528 (ground 3 to 4.5 m, soil 6 and 8 among 15); the wider soft blend covers such cell borders.
	float beach = (1.0 - smoothstep(1.2, 5.0 + 2.2 * vnoise(world_pos * 0.05), world_pos.y)) * smoothstep(-0.5, 0.1, world_pos.y) * (1.0 - smoothstep(0.35, 0.6, slope));
	vec3 sand = mix(vec3(0.58, 0.50, 0.35), vec3(0.68, 0.60, 0.44), vnoise(world_pos * 0.9));
	sand = mix(sand, vec3(0.78, 0.70, 0.52), 0.35 * vnoise(world_pos * 0.13));      // broad pale and darker drifts, so the beach is not one flat tone
	// Wet sand: a narrow darker band at the waterline (it was a wide dark patch on flat shore), lighter than before.
	float wet_sand = beach * (1.0 - smoothstep(0.05, 0.5 + 0.2 * vnoise(world_pos * 0.5), world_pos.y));
	sand = mix(sand, vec3(0.42, 0.36, 0.27), 0.85 * (1.0 - smoothstep(0.05, 0.4 + 0.15 * vnoise(world_pos * 0.5), world_pos.y)));
	// Pebbles and shells: small grey and pale stones in patches, more of them near the waterline and where the beach meets the land.
	float pebble_zone = max(1.0 - smoothstep(0.0, 1.2, world_pos.y), smoothstep(1.2, 2.4, world_pos.y)) * smoothstep(0.35, 0.6, vnoise(world_pos * 0.35));
	float pebble = smoothstep(0.64, 0.7, vnoise(world_pos * 4.0)) * pebble_zone;
	vec3 pebble_color = mix(vec3(0.36, 0.35, 0.34), vec3(0.62, 0.60, 0.55), vnoise(world_pos * 11.0));
	float cobble = smoothstep(0.7, 0.74, vnoise(world_pos * 1.6 + 5.0)) * pebble_zone;      // a few larger stones
	sand = mix(sand, pebble_color * mix(0.8, 1.15, vnoise(world_pos * 3.0)), max(pebble * 0.85, cobble * 0.9));
	sand *= 1.0 - 0.07 * smoothstep(0.45, 0.8, vnoise(world_pos * vec3(0.7, 0.0, 0.45)));      // faint ripple marks and dune drifts
	color = mix(color, sand, beach);

	// Waterfall base (owner, 2026-10-20): the spray keeps the rock and ground around a fall wet:
	// darker, glossy, with moss and ferny green on the walls and down the banks.
	float damp = 0.0;
	int fall_count = int(ground_list(1, 6).r + 0.5);   // 0: no fall near, no more reads
	for (int f = 0; f < 3; f++) {
		if (f >= fall_count) {
			break;
		}
		float zone_r = ground_list(f, 2).z;
		if (zone_r > 0.0) {
			float spray = 1.0 - smoothstep(0.3 * zone_r, zone_r, distance(world_pos.xz, ground_list(f, 2).xy));
			float up = 1.0 - smoothstep(ground_list(f, 3).y, ground_list(f, 3).y + 5.0, world_pos.y);
			float down = smoothstep(ground_list(f, 3).x - 4.0, ground_list(f, 3).x, world_pos.y);
			damp = max(damp, spray * up * down * ground_list(f, 2).w);
		}
	}
	if (damp > 0.0) {
		float moss_n = vnoise(world_pos * vec3(0.9, 0.6, 0.9)) * 0.65 + vnoise(world_pos * 3.1) * 0.35;
		float moss = damp * smoothstep(0.35, 0.65, moss_n) * (0.55 + 0.45 * rock_mask);
		vec3 moss_color = mix(vec3(0.05, 0.12, 0.04), vec3(0.11, 0.2, 0.06), vnoise(world_pos * 1.7));
		color *= 1.0 - 0.38 * damp;
		color = mix(color, moss_color, moss * 0.8);
	}

	// Light touches on the surface: the texture's bump on the normal near the eye.
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(slope_push.x, 0.0, slope_push.y, 0.0)).xyz * 0.6 * closeness);

	// Cave rock (Dave 5 Nov 2026: "they look boring and smooth like you drill them ... the floor should definitely be smooth or there should be
	// like roots growing through the top"). The carved passages are smooth ellipsoids and the photo bump above only tilts surfaces that face up,
	// so walls and roofs were bare paint. Bare stone that faces sideways or down (cave walls and roofs, cliff faces and overhangs) now gets a
	// lumpy, cracked rock relief from 3D noise: hollows darker, bumps catching the torch. It fades out where the wall curves down into the
	// floor, so the lower walls where the stream runs read water-worn and smooth, and floors stay flat to walk on: they get only fine grit and
	// pebble specks in the colour. Roofs get patches of thin roots coming through. Near the eye only; nothing changes the collision ground.
	float rock_relief = stone * (1.0 - smoothstep(0.3, 0.75, world_normal.y)) * (1.0 - smoothstep(25.0, 70.0, dist));
	if (rock_relief > 0.01) {
		// Small, rough relief (Dino's shots 6 Nov: the first try drew noise contour lines, big blotchy loops that read as a repeated pattern).
		// Three octaves 0.4 m to 0.07 m across, as shading and bump only: no lines are drawn.
		vec3 q = world_pos;
		float e = 0.02;
		float f0 = vnoise(q * 2.6) * 0.45 + vnoise(q * 6.5 + 2.0) * 0.33 + vnoise(q * 15.0 + 5.0) * 0.22;
		float fx = vnoise((q + vec3(e, 0.0, 0.0)) * 2.6) * 0.45 + vnoise((q + vec3(e, 0.0, 0.0)) * 6.5 + 2.0) * 0.33 + vnoise((q + vec3(e, 0.0, 0.0)) * 15.0 + 5.0) * 0.22;
		float fy = vnoise((q + vec3(0.0, e, 0.0)) * 2.6) * 0.45 + vnoise((q + vec3(0.0, e, 0.0)) * 6.5 + 2.0) * 0.33 + vnoise((q + vec3(0.0, e, 0.0)) * 15.0 + 5.0) * 0.22;
		float fz = vnoise((q + vec3(0.0, 0.0, e)) * 2.6) * 0.45 + vnoise((q + vec3(0.0, 0.0, e)) * 6.5 + 2.0) * 0.33 + vnoise((q + vec3(0.0, 0.0, e)) * 15.0 + 5.0) * 0.22;
		vec3 grad = vec3(fx - f0, fy - f0, fz - f0) / e;
		vec3 along = grad - world_normal * dot(grad, world_normal);
		vec3 bumped = normalize(world_normal - along * 0.12 * rock_relief);
		NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(bumped, 0.0)).xyz, rock_relief));
		// Hollows a little darker, knobs a little lighter: mottled rock, not lines.
		color *= 1.0 + rock_relief * 0.5 * (f0 - 0.5);
		// Roots through the roof: sparse thin strands that run one way in a patch (stretched noise), only on surfaces that face down.
		float roof = smoothstep(-0.2, -0.6, world_normal.y) * rock_relief;
		if (roof > 0.01) {
			float patch = smoothstep(0.6, 0.8, vnoise(q * 0.2 + 17.0));
			if (patch > 0.01) {
				float strand = 1.0 - smoothstep(0.0, 0.02, abs(vnoise(vec3(q.x * 5.0, q.y * 0.5, q.z * 0.35) + 13.0) - 0.5));
				color = mix(color, vec3(0.16, 0.10, 0.06) * (0.8 + 0.4 * vnoise(q * 6.0)), strand * patch * roof * 0.8);
			}
		}
	}
	// Bare stone floors: fine grit and small pebble specks in the colour only (no relief, nothing to trip on).
	float rock_floor = stone * smoothstep(0.75, 0.95, world_normal.y) * (1.0 - smoothstep(15.0, 40.0, dist));
	if (rock_floor > 0.01) {
		float grit = vnoise(world_pos * 9.0);
		float speck = smoothstep(0.7, 0.76, vnoise(world_pos * 3.2 + 21.0));
		color *= 1.0 + rock_floor * ((grit - 0.5) * 0.18);
		color = mix(color, mix(vec3(0.30, 0.29, 0.27), vec3(0.48, 0.46, 0.42), vnoise(world_pos * 12.0)), speck * rock_floor * 0.6);
	}

	// Bog iron (Dave 21 Nov 2026: "it should be the actual color of the ground so change the grounds color and when I dig it the color goes away
	// as I get the ore"): the ground of a patch is rust, an uneven soft-edged blotch strongest at its heart, with a faint rusty tinge out to five
	// radii so the patches of a field show between them. All of it scales with the ore left, so no colour means no ore; ground dug more than
	// a quarter metre below the patch's generated level (more away from its centre, where a gentle slope may fall below it) shows its own plain peat (a silted hole comes back up and the rust with it).
	int bog_count = int(ground_list(0, 6).r + 0.5);
	if (bog_count > 0) {
		float rust = 0.0;
		for (int b = 0; b < 16; b++) {
			if (b >= bog_count) {
				break;
			}
			vec4 spot = ground_list(b, 0);
			float r = max(spot.z, 0.5);
			float d = distance(world_pos.xz, spot.xy);
			if (spot.w > 0.0 && d < r * 5.0) {
				float wobble = vnoise(vec3(world_pos.x * 0.6, float(b) * 3.7, world_pos.z * 0.6));
				float core = 1.0 - smoothstep(0.25 * r, r * (0.7 + 0.55 * wobble), d);
				float halo = 0.22 * (1.0 - smoothstep(r, r * 5.0, d + 2.0 * (wobble - 0.5)));
				float kept = d < r * 1.3 ? smoothstep(ground_list(b, 1).r - 0.45 - 0.15 * d, ground_list(b, 1).r - 0.25 - 0.15 * d, world_pos.y) : 1.0;
				rust = max(rust, max(core, halo) * spot.w * kept);
			}
		}
		if (rust > 0.001) {
			rust *= 0.7 + 0.6 * vnoise(world_pos * 2.3 + vec3(41.0));
			vec3 ochre = mix(vec3(0.30, 0.10, 0.025), vec3(0.44, 0.20, 0.04), vnoise(world_pos * 0.9 + vec3(13.0)));
			color = mix(color, ochre, clamp(rust, 0.0, 0.92));
		}
	}

	// Mine veins (Dave 4 Dec 2026: ore left standing "needs a pickaxe", so it must be seen to be ore): ground cut within a vein's radius of its
	// line takes the ore's own colour with bright flecks, iron rust red, copper green with orange, tin dark brown with pale grains. The ore
	// line lies 2 m under the ground at its source (boulders.json mine_veins top_m): dug ground shows it, and where the vein's top comes within
	// half a metre of the surface by its source it shows faintly through as an outcrop to find it by.
	vec4 vein_head = texelFetch(vein_tex, ivec2(0, 2), 0);
	int vein_count = int(vein_head.r + 0.5);
	if (vein_count > 0) {
		for (int v = 0; v < 8; v++) {
			if (v >= vein_count) {
				break;
			}
			vec4 from_r = texelFetch(vein_tex, ivec2(v, 0), 0);
			vec4 to_m = texelFetch(vein_tex, ivec2(v, 1), 0);
			vec3 a = from_r.xyz;
			vec3 ab = to_m.xyz - a;
			float t = clamp(dot(world_pos - a, ab) / max(dot(ab, ab), 0.0001), 0.0, 1.0);
			float d = distance(world_pos, a + ab * t);
			float r = from_r.w;
			if (d > r + 1.1) {
				continue;   // far from this vein: no noise or colour work
			}
			// Full colour out to 0.6 m past the vein's surface, fading by 1 m: the ground is 1 m voxels, so the drawn face of a cut lies up
			// to about half a metre off the cut itself; near its source the vein's top is half a metre down, so the ground there shows its
			// metal plainly, the outcrop that finds the vein (coordinator, 4 Dec 2026).
			float edge = 0.15 * (vnoise(world_pos * 3.1 + vec3(float(v) * 5.3)) - 0.5);
			float ore = 1.0 - smoothstep(r + 0.6, r + 1.0, d + edge);
			if (vein_head.g > 0.5 && ore > 0.5) {
				color = vec3(1.0, 0.0, 1.0);   // the rig's check: solid magenta wherever the ore colour reaches,
				EMISSION = vec3(1.0, 0.0, 1.0);   // glowing too, so a dark view cannot hide it
				continue;
			}
			if (ore > 0.001) {
				int metal = int(to_m.w + 0.5);
				float grain = vnoise(world_pos * 7.0 + vec3(19.0));
				float fleck = smoothstep(0.7, 0.78, vnoise(world_pos * 16.0 + vec3(float(v))));
				vec3 base = metal == 0 ? mix(vec3(0.32, 0.08, 0.03), vec3(0.52, 0.17, 0.06), grain)
					: (metal == 1 ? mix(vec3(0.06, 0.30, 0.18), vec3(0.14, 0.46, 0.28), grain) : mix(vec3(0.09, 0.075, 0.065), vec3(0.22, 0.18, 0.15), grain));
				vec3 spark = metal == 0 ? vec3(0.66, 0.30, 0.10) : (metal == 1 ? vec3(0.85, 0.45, 0.12) : vec3(0.80, 0.78, 0.72));
				color = mix(color, mix(base, spark, fleck), clamp(ore, 0.0, 0.97));
			}
		}
	}

	// Cloud shadows (Tyler, 2026-10-21): the cloud layer's own noise shape, projected along the sun ray from the
	// cloud layer 2 km up, drifting with the wind. A 15 to 30 percent light drop in patches, Medium and up.
	if (ground_cloud_shade.x > 0.001 && ground_sun_toward.y > 0.05) {
		vec2 on_layer = world_pos.xz + ground_sun_toward.xz * (max(2000.0 - world_pos.y, 0.0) / ground_sun_toward.y) + ground_cloud_shade.yz;
		float cn = vnoise(vec3(on_layer / 1800.0, 3.0)) * 0.6 + vnoise(vec3(on_layer / 700.0, 7.0)) * 0.3 + vnoise(vec3(on_layer / 260.0, 11.0)) * 0.1;
		float patch = smoothstep(ground_cloud_shade.w - 0.08, ground_cloud_shade.w + 0.1, cn);
		color *= 1.0 - 0.28 * patch * ground_cloud_shade.x;
	}

	// Weather: rain darkens the ground and gives it a sheen, snow whitens level ground above the sea.
	float shelter = 0.0;
	if (ground_wet + ground_snow + ground_puddle_any > 0.01 || ground_wet_look) {
		vec2 cuv = (world_pos.xz - ground_canopy_box.xy) / ground_canopy_box.z;
		if (cuv.x > 0.0 && cuv.x < 1.0 && cuv.y > 0.0 && cuv.y < 1.0) {
			shelter = texture(ground_canopy, cuv).r;      // under a crown the rain and the snow do not reach the ground
		}
	}
	float soak = ground_wet * (1.0 - shelter);
	float wet_rough = 0.38;
	if (!ground_wet_look) {
		color *= 1.0 - 0.35 * soak * (1.0 - ground_snow);
	} else {
		// Lekner and Dorf: light, porous ground darkens most (sand), dense rock least but turns glossy, mud hardly changes. Faces that look up or
		// into the wind wet first and the underside of an overhang stays dry. Under a crown the ground stays dry, but its edge (the drip line)
		// takes the drips and is wet. Steep rock carries run-off streaks.
		float drip_line = smoothstep(0.12, 0.3, shelter) * (1.0 - smoothstep(0.8, 0.95, shelter));
		float open_sky = max(1.0 - shelter, drip_line);
		float facing = clamp(0.6 * world_normal.y + 0.4 * dot(world_normal.xz, -ground_wet_wind) + 0.4, 0.0, 1.0) * smoothstep(-0.15, 0.0, world_normal.y);
		float dark[6] = float[6](0.72, 0.65, 0.70, 0.92, 0.55, 0.78);
		float rough_to[6] = float[6](0.45, 0.45, 0.30, 0.18, 0.30, 0.22);
		float keep = 0.0;
		float rough_sum = 0.0;
		soak = 0.0;
		for (int k = 0; k < 6; k++) {
			float s = clamp(ground_list(k, 5).r * facing * open_sky, 0.0, 1.0);
			keep += lw[k] * mix(1.0, dark[k], s);
			soak += lw[k] * s;
			rough_sum += lw[k] * s * rough_to[k];
		}
		wet_rough = soak > 0.001 ? rough_sum / soak : 0.38;
		if (ground_wet_streak > 0.01 && world_normal.y < 0.64) {
			float run = smoothstep(0.55, 0.75, vnoise(vec3(world_pos.x * 0.6, world_pos.y * 0.075, world_pos.z * 0.6)));
			float streaked = run * 0.6 * ground_wet_streak * smoothstep(0.64, 0.5, world_normal.y) * open_sky;
			keep *= 1.0 - 0.25 * streaked * rock_mask;
			soak = max(soak, streaked * rock_mask);
		}
		color *= mix(keep, 1.0, ground_snow);
		soak = clamp(soak / 0.7, 0.0, 1.0);    // the roughness mix below scales it by 0.7
	}
	float lying = ground_snow * (1.0 - 0.75 * shelter) * smoothstep(0.62, 0.9, world_normal.y) * smoothstep(0.0, 1.0, world_pos.y) * (1.0 - 0.6 * rock_mask);
	// Summit snow (art_weather_light.md 8.2.1), the look of Sonny's A4 snow window until the baked window exists: patches above a
	// share of the island's summit that falls with the season, lower on faces that look north (-Z) and on lee faces (a west wind
	// for now), broad on gentle ground and only in creases and streaks on faces steeper than about 45 degrees. No distance fade:
	// it is meant to be read from the town.
	if (ground_summit_snow.x > 1.0 && world_pos.y > ground_summit_snow.x * 0.4) {
		// Jamie's snow-on-slopes page (#632): under a south-west prevailing wind the deepest old snow lies on north to east aspects, lee slopes
		// fill (2 to 5 times the mean) and windward ones are scoured nearly bare; the last summer patches lie only where lee and shade meet.
		// -Z is north: north-east is (+x, -z). The island's climate record will give the wind; south-west stands in for now.
		float rel = world_pos.y / ground_summit_snow.x;
		vec2 flat_n = world_normal.xz / max(length(world_normal.xz), 0.001) * min(length(world_normal.xz) * 3.0, 1.0);
		float north = clamp(-flat_n.y, 0.0, 1.0);
		float lee = dot(flat_n, vec2(0.7071, -0.7071));          // +1 facing north-east (downwind), -1 facing south-west (into the wind)
		float line = ground_summit_snow.y - 0.07 * north - 0.06 * max(lee, 0.0) + 0.07 * max(-lee, 0.0);
		float patches = 0.6 * vnoise(world_pos * 0.017 + 31.0) + 0.4 * vnoise(world_pos * 0.07 + 7.0);
		float above = smoothstep(0.0, 0.035, rel - line + (patches - 0.5) * 0.12);
		float gentle = smoothstep(0.66, 0.78, world_normal.y);
		float streak = smoothstep(0.6, 0.74, vnoise(vec3(world_pos.x * 0.09, world_pos.y * 0.012, world_pos.z * 0.09)));
		float hold = max(gentle, (1.0 - gentle) * max(streak * 0.8, crease * 0.6));
		// In summer (a high line) only the lee and shaded spots keep their patches; open and windward ground is bare.
		float summer = smoothstep(0.72, 0.8, ground_summit_snow.y);
		hold *= mix(1.0, smoothstep(0.25, 0.65, 0.5 * north + 0.5 * max(lee, 0.0) + 0.3 * crease), summer);
		// Windward faces stay scoured nearly bare even in winter (0 to 0.3 of the mean).
		hold *= 1.0 - 0.7 * smoothstep(0.3, 0.8, -lee);
		lying = max(lying, above * hold * (1.0 - 0.5 * shelter));
	}
	color = mix(color, vec3(0.88, 0.9, 0.94), lying);

	// Puddles (art_weather_light.md 8.1.1): flat ground only, in a fixed pattern of hollows, more of each hollow under water the
	// fuller the ground's level and the more easily water stands on it. A mirror of the sky over dark mud, a damp rim, rain rings
	// and a wind ruffle; frozen, pale and glossy with no ripples. Not on river and lake beds (the mud soil), not under crowns, not
	// on snow or by the sea. puddles.gd keeps the levels and reads the same hollows under a foot.
	float puddle = 0.0;
	float puddle_rim = 0.0;
	float pool = 0.0;
	vec2 ripple = vec2(0.0);
	if (ground_puddle_any > 0.001 && dist < 220.0 && world_normal.y > 0.951) {
		float trail = smoothstep(ground_trail_draw, ground_trail_draw + 0.35, texture(ground_trail_map, world_pos.xz / 1024.0).r);
		float prone[6] = float[6](0.35, 0.25, 0.7, 1.0, 0.0, 0.6);
		// Peat (soil 6) is drawn as litter but keeps its own level (its pools never dry); worn trails add their own level on any ground
		// but sand (tracks dry in days). puddles.gd water_at matches this on unblended ground.
		float peat_w = min(peat * (1.0 - rock_mask), lw[1]);
		float amount = peat_w * ground_list(7, 4).r * 0.6 + (1.0 - lw[4]) * ground_list(6, 4).r * 0.5 * trail;
		for (int k = 0; k < 6; k++) {
			amount += (k == 1 ? lw[1] - peat_w : lw[k]) * ground_list(k, 4).r * prone[k];
		}
		amount = min(amount, 1.2);
		amount *= smoothstep(0.951, 0.985, world_normal.y) * (1.0 - shelter) * (1.0 - lying) * (1.0 - mud) * smoothstep(1.0, 1.5, world_pos.y);
		if (amount > 0.001) {
			float hollow = puddle_hollow(world_pos.xz);
			float level_at = 1.02 - 0.54 * amount;
			float fade = 1.0 - smoothstep(120.0, 220.0, dist);
			puddle = smoothstep(level_at, level_at + 0.035, hollow) * fade;
			puddle_rim = smoothstep(level_at - 0.05, level_at, hollow) * (1.0 - puddle) * fade;
			if (puddle > 0.01 && ground_puddle_ice < 0.99 && dist < 40.0) {
				vec2 q = world_pos.xz - ground_puddle_origin;
				float near = 1.0 - smoothstep(25.0, 40.0, dist);
				float rain_now = ground_puddle_air.x;
				if (rain_now > 0.05) {
					ripple += rain_rings(q, rain_now, TIME, 0) + rain_rings(q + vec2(0.15), rain_now * 0.8, TIME + 0.3, 1);
				}
				float wind = smoothstep(0.2, 0.8, ground_puddle_air.y);
				if (wind > 0.01) {
					vec2 drift = q * 5.0 - ground_puddle_air.zw * TIME * 0.9;
					float e = 0.05;
					float w0 = puddle_noise(drift) + 0.5 * puddle_noise(drift * 2.3 + vec2(9.0));
					float wx = puddle_noise(drift + vec2(e, 0.0)) + 0.5 * puddle_noise((drift + vec2(e, 0.0)) * 2.3 + vec2(9.0));
					float wz = puddle_noise(drift + vec2(0.0, e)) + 0.5 * puddle_noise((drift + vec2(0.0, e)) * 2.3 + vec2(9.0));
					ripple += vec2(wx - w0, wz - w0) / e * 0.05 * wind;
				}
				ripple *= near * (1.0 - ground_puddle_ice);
			}
		}
	}
	// Still water standing in the wetland's hollows whatever the weather (the rain puddles' hollows; puddles.gd pool_at reads the same):
	// most in swamp, least in bog. It freezes with the puddles. Flat ground only, drawn out to 600 m so a wetland shines from a hill.
	if (wetland > 0.01 && dist < 600.0 && world_normal.y > 0.951) {
		float at = dot(wet_kind, pool_level) / wetland;
		float hollow = puddle_hollow(world_pos.xz);
		float share = min(wetland * 2.0, 1.0) * smoothstep(0.951, 0.985, world_normal.y) * (1.0 - lying) * (1.0 - smoothstep(400.0, 600.0, dist));
		pool = smoothstep(at, at + 0.03, hollow) * share;
		puddle_rim = max(puddle_rim, smoothstep(at - 0.06, at, hollow) * (1.0 - pool) * share);
		puddle = max(puddle, pool);
	}
	if (puddle + puddle_rim > 0.001) {
		color *= 1.0 - 0.3 * puddle_rim;                                       // the damp edge
		vec3 water = color * 0.3 + vec3(0.012, 0.010, 0.007);                    // clear water over mud: dark, the sky does the rest
		water = mix(water, vec3(0.022, 0.014, 0.006), pool);                    // wetland water is peat-stained brown
		vec3 ice_look = mix(color * 0.5, vec3(0.6, 0.64, 0.68), 0.55);
		float crack = 1.0 - smoothstep(0.0, 0.025, abs(puddle_noise((world_pos.xz - ground_puddle_origin) * 3.0) - 0.5));
		float bubble = smoothstep(0.82, 0.86, puddle_noise((world_pos.xz - ground_puddle_origin) * 9.0 + vec2(3.0)));
		ice_look = mix(ice_look, vec3(0.82, 0.85, 0.88), max(crack * 0.5, bubble * 0.35));
		color = mix(color, mix(water, ice_look, ground_puddle_ice), puddle);
		vec3 surface = normalize(vec3(-ripple.x, 1.0, -ripple.y));
		vec3 puddle_n = mix(NORMAL, (VIEW_MATRIX * vec4(surface, 0.0)).xyz, puddle);
		NORMAL = dot(puddle_n, puddle_n) > 1e-8 ? normalize(puddle_n) : NORMAL;
	}
	// Splash crowns on hard open ground in rain (rain_look_design.md 3.2): strong on rock, less on gravel, sand and mud (a dull dark plop on
	// mud), almost none in turf and litter, none in puddles (they have rings), under crowns or on lying snow; drawn within 20 m.
	if (ground_splash_rain > 0.3 && dist < 20.0 && puddle < 0.5) {
		float hard_ground = lw[5] * 1.0 + lw[2] * 0.7 + lw[4] * 0.35 + lw[3] * 0.3 + lw[0] * 0.1 + lw[1] * 0.05;
		float where = hard_ground * (1.0 - shelter) * (1.0 - lying) * (1.0 - smoothstep(12.0, 20.0, dist)) * smoothstep(-0.2, 0.3, world_normal.y);
		if (where > 0.01) {
			vec2 q = world_pos.xz - ground_puddle_origin;
			float amount = smoothstep(0.3, 1.0, ground_splash_rain);
			float crown = max(rain_crowns(q, amount, TIME, 0), rain_crowns(q + vec2(0.11, 0.07), amount * 0.8, TIME + 0.21, 1)) * where;
			color = mix(color, mix(vec3(0.80, 0.83, 0.86), color * 0.6, lw[3]), crown * 0.8);
		}
	}
	// Worn earth (TR-14): a run or trail across ground with no meadow turf is a line of bared, packed soil, the litter pushed aside; it fades
	// out toward draw_m. One run map read, only near the eye and only while the trails are on (grass_view.gd binds it after the routes come).
	float worn = 0.0;
	if (ground_worn_earth.x > 0.5 && dist < ground_worn_earth.y) {
		vec2 run_uv = (world_pos.xz - ground_run_origin) / ground_run_size;
		if (run_uv.x > 0.0 && run_uv.y > 0.0 && run_uv.x < 1.0 && run_uv.y < 1.0) {
			worn = textureLod(ground_run_map, run_uv, 0.0).r * (1.0 - lw[0] * cover) * (1.0 - lw[5]) * (1.0 - lying) * (1.0 - puddle) * (1.0 - smoothstep(ground_worn_earth.y * 0.7, ground_worn_earth.y, dist));
			color = mix(color, mix(color, ground_worn_soil.rgb, ground_worn_earth.w * lw[1]) * ground_worn_earth.z, worn);
		}
	}
	// Never a NaN or an over-bright albedo (fen pools drawn flat white under Vulkan, gate Z4 A4 22 Nov 2026): a bad value is dark ground.
	if (any(isnan(color)) || any(isinf(color))) {
		color = vec3(0.05, 0.045, 0.04);
	}
	ALBEDO = clamp(color, vec3(0.0), vec3(1.0));
	// Mud is wet: a little sheen.
	// Photo roughness near the eye, fading to the flat value with distance (it shimmers when far).
	float base_rough = has_pbr && rough_w > 0.01 ? mix(0.92, clamp(tex_rough / rough_w, 0.35, 1.0), closeness) : 0.92;
	ROUGHNESS = mix(mix(base_rough - ground_worn_soil.a * worn, 0.55, mud), wet_rough, max(soak * 0.7 * (1.0 - lying), damp * 0.8));
	ROUGHNESS = mix(ROUGHNESS, 0.36, min(wetland, 1.0) * (1.0 - rock_mask) * (1.0 - lying));      // wet peat and mud have a sheen
	ROUGHNESS = mix(ROUGHNESS, 0.18, wet_sand);      // wet sand shines and mirrors the sky
	ROUGHNESS = mix(ROUGHNESS, 0.3, puddle_rim);
	ROUGHNESS = mix(ROUGHNESS, mix(0.12, 0.2, ground_puddle_ice), puddle);      // a puddle shines with the sky; ice a little less (not a 0.03 mirror: white under Vulkan, gate Z4 A4)
	ROUGHNESS = isnan(ROUGHNESS) ? 0.9 : clamp(ROUGHNESS, 0.05, 1.0);
	if (any(isnan(NORMAL))) {
		NORMAL = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	}

	// Caustics while the player is under water: the ripples overhead focus the sun into a moving net of bright lines on the bed,
	// strongest in shallow water facing up, gone with depth, with distance and at night (the sun's own light carries them).
	if (ground_caustics.y > 0.01) {
		float under_m = ground_caustics.x - world_pos.y;
		float sun_up = clamp(ground_sun_toward.y * 2.5, 0.0, 1.0);
		float reach = smoothstep(0.05, 0.4, under_m) * (1.0 - smoothstep(ground_caustics.z * 0.3, ground_caustics.z, under_m))
			* smoothstep(0.2, 0.8, world_normal.y) * (1.0 - smoothstep(12.0, 35.0, length(VERTEX))) * sun_up;
		if (reach > 0.01) {
			float t = TIME * 0.35;
			vec3 q = vec3(world_pos.xz / 1.3, t);
			float c1 = 1.0 - abs(vnoise(q) * 2.0 - 1.0);
			float c2 = 1.0 - abs(vnoise(q * vec3(1.7, 1.7, 1.3) + vec3(3.1, 7.7, 0.0)) * 2.0 - 1.0);
			float net = pow(c1 * c2, 6.0) + 0.35 * pow(c1, 10.0);
			EMISSION = vec3(0.75, 0.95, 0.9) * net * reach * 0.9 * ground_caustics.y;
		}
	}
}
"""


# The palette: soil id n at n, rock id n at MATERIAL_ROCK + n.
static func palette(tables) -> PackedVector3Array:
	var colors: PackedVector3Array = PackedVector3Array()
	colors.resize(PALETTE_SIZE)
	colors.fill(Vector3(0.5, 0.5, 0.5))

	for entry in tables.get_entries("soils"):
		_put(colors, int(entry["id"]), entry)

	for entry in tables.get_entries("rocks"):
		_put(colors, Layout.MATERIAL_ROCK + int(entry["id"]), entry)

	# The wetland looks start from their soil's colour; the shader paints their surface (fen, bog, swamp block).
	for look in Layout.WETLAND_SOIL:
		colors[look] = colors[int(Layout.WETLAND_SOIL[look])] * 0.7

	return colors


# Texture layer of each palette entry: soil ids 0 to 16, rocks at MATERIAL_ROCK + id.
const SOIL_LAYER := [5, 4, 2, 0, 3, 0, 1, 0, 1, 2, 2, 4, 4, 4, 4, 4, 3]
const POOL_LEVEL := Vector3(0.63, 0.68, 0.56)   # fen, bog, swamp: the shader's pool_level (provisional, judged: about 18, 10 and 32 percent of flat ground under water, test_wetland_signs)
const LAYER_FILES := ["layer_0_turf", "layer_1_litter", "layer_2_gravel", "layer_3_mud", "layer_4_sand", "layer_5_rock"]
const LAYER_MEAN := [0.48, 0.46, 0.56, 0.58, 0.50, 0.68]       # average of each texture's R, so detail is centred
const LAYER_STRENGTH := [0.9, 1.3, 1.1, 0.8, 0.5, 1.1]         # how hard each layer's detail pushes the colour
# The photo sets (Kathleen 2026-10-25, ambientCG CC0, packed by tools/pack_ground_pbr.py): mud and sand share one set (the palette colour makes mud dark).
const PBR_FILES := ["turf", "litter", "gravel", "mud_sand", "mud_sand", "rock"]
const PBR_MEAN := [0.309, 0.513, 0.841, 0.591, 0.591, 0.451]
const PBR_STRENGTH := [3.5, 1.9, 3.5, 3.1, 1.9, 2.2]           # photo brightness varies less than the old tiles, so it is pushed harder
const PBR_BUMP := [0.9, 1.1, 1.0, 0.8, 0.7, 1.1]
const TEXTURE_PX := [512, 512, 1024, 1024]                       # per quality level (Low, Medium, High, Ultra); Low 256 -> 512 (WORLD_LOOKS_PLAN G5, about +6 MB)


static func layers() -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(PALETTE_SIZE)
	out.fill(5.0)

	for n in range(PALETTE_SIZE):
		out[n] = float(layer_of(n))

	return out


# Texture layer of a draw material: a wetland look takes its soil's layer (peat litter, mud), rock and unknown ids the rock.
static func layer_of(material: int) -> int:
	var soil: int = Layout.soil_of(material)
	return int(SOIL_LAYER[soil]) if soil >= 0 and soil < SOIL_LAYER.size() else 5


# True when every photo pack is in the project (then detail_array uses them).
static func pbr_ready() -> bool:
	for name in PBR_FILES:
		if not ResourceLoader.exists("res://assets/pbr/ground/%s_pack.png" % name):
			return false

	return true


# The ground photos read on the main thread (loading and get_image touch the renderer), not yet sized.
static func _raw_images() -> Array[Image]:
	var images: Array[Image] = []
	var photo: bool = pbr_ready()

	for k in range(LAYER_FILES.size()):
		var name: String = LAYER_FILES[k]
		var path: String = "res://assets/pbr/ground/%s_pack.png" % PBR_FILES[k] if photo else "res://assets/ground/%s.png" % name
		var image: Image = null

		if ResourceLoader.exists(path):
			var imported: Texture2D = load(path) as Texture2D

			if imported != null:
				image = imported.get_image()

		if image == null:
			image = Image.load_from_file(ProjectSettings.globalize_path(path))

		if image == null:
			image = Image.create(8, 8, false, Image.FORMAT_RGBA8)
			image.fill(Color(0.5, 0.5, 0.5, 0.5))

		images.append(image)

	return images


# Decompress, convert, size and mipmap: plain image work, safe on a worker thread.
static func _sized(images: Array[Image], px: int) -> Array[Image]:
	for image in images:
		if image.is_compressed():
			image.decompress()

		image.convert(Image.FORMAT_RGBA8)

		if image.get_width() != px:
			image.resize(px, px, Image.INTERPOLATE_LANCZOS)

		image.generate_mipmaps()

	return images


static var _early_task: int = -1
static var _early_px: int = 0
static var _early_images: Array[Image] = []


# Lag run 5 Nov: the ground material took 253 ms of the welcome frame, nearly all of it sizing the six photos.
# The client calls this when it starts connecting, so a worker sizes them while the welcome is on its way.
# Not under headless: tests keep the old path.
static func start_early(quality: int) -> void:
	if _early_task != -1 or DisplayServer.get_name() == "headless":
		return

	var px: int = TEXTURE_PX[clampi(quality, 0, TEXTURE_PX.size() - 1)]
	var images: Array[Image] = _raw_images()
	_early_px = px
	_early_images = images
	_early_task = WorkerThreadPool.add_task(func() -> void: _sized(images, px), false, "ground photos")


# The six textures as one array, at the size the quality level allows.
static func detail_array(quality: int) -> Texture2DArray:
	var px: int = TEXTURE_PX[clampi(quality, 0, TEXTURE_PX.size() - 1)]
	var images: Array[Image] = []

	if _early_task != -1:
		WorkerThreadPool.wait_for_task_completion(_early_task)
		_early_task = -1

		if _early_px == px:
			images = _early_images

		_early_images = []

	if images.is_empty():
		images = _sized(_raw_images(), px)

	var array: Texture2DArray = Texture2DArray.new()
	array.create_from_images(images)
	return array


static func make(tables, quality: int = 2) -> ShaderMaterial:
	var shader: Shader = preload("res://src/client/shader_pool.gd").shared(SHADER)
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = shader
	start_live(material)
	material.set_shader_parameter("palette", palette(tables))
	material.set_shader_parameter("layer_of", layers())
	material.set_shader_parameter("pool_level", POOL_LEVEL)
	set_layer_params(material)
	apply_quality(material, quality)
	material.set_shader_parameter("cliff_parts", cliff_parts_arg())
	return material


# W4 picture switch: --cliff-parts=N (the CLIFF_* bits in SHADER; 63 all on, the default). A picture job turns one part off to judge it alone.
static func cliff_parts_arg() -> int:
	for arg in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if str(arg).begins_with("--cliff-parts="):
			return clampi(int(str(arg).get_slice("=", 1)), 0, 63)

	return 63


static func set_layer_params(material: ShaderMaterial) -> void:
	var photo: bool = pbr_ready()
	material.set_shader_parameter("has_pbr", photo)
	material.set_shader_parameter("layer_mean", PackedFloat32Array(PBR_MEAN if photo else LAYER_MEAN))
	material.set_shader_parameter("layer_strength", PackedFloat32Array(PBR_STRENGTH if photo else LAYER_STRENGTH))
	material.set_shader_parameter("layer_bump", PackedFloat32Array(PBR_BUMP if photo else LAYER_STRENGTH))


# Quality change: new texture size, side projections on or off.
static func apply_quality(material: ShaderMaterial, quality: int) -> void:
	put(material, "detail", detail_array(quality))
	put(material, "triplanar", quality >= 1)


# The ground's looks that change while playing (weather, puddles, worn earth, caustics, the grass's reach, quality) are Godot global shader
# uniforms, ground_<key> (project.godot [shader_globals]): VoxelLodTerrain draws each ground chunk with its own copy of this material, made when
# the chunk is, so a uniform set on the material later reached only chunks made after it (Lane A 4 Dec 2026: the ore never showed; the same held
# for wet, snow, the cloud shadows and the sun's direction, frozen per chunk at the value it was made with). A global is one value every chunk
# reads. Lists (bogs, falls, puddles and wetness per layer) go in the shared ground_lists texture (set_list). A value is sent only when it
# changes: a texture sent again re-queues every chunk's material.
const GLOBALS := ["detail", "triplanar", "wet", "cloud_shade", "sun_toward", "snow", "grass_far", "season_tint", "canopy", "canopy_box", "puddle_any", "puddle_ice",
	"puddle_air", "puddle_origin", "trail_map", "trail_draw", "run_map", "run_origin", "run_size", "worn_earth", "worn_soil", "summit_snow", "wet_look",
	"wet_streak", "wet_wind", "splash_rain", "caustics"]
const BLACK_TEXTURES := ["canopy", "trail_map", "run_map"]
const DEFAULTS := {"wet": 0.0, "cloud_shade": Vector4(0.0, 0.0, 0.0, 0.5), "sun_toward": Vector3(0.0, 1.0, 0.0), "snow": 0.0, "grass_far": 40.0, "season_tint": Vector4(1.0, 1.0, 1.0, 0.0),
	"canopy_box": Vector3(0.0, 0.0, 128.0), "puddle_any": 0.0, "puddle_ice": 0.0, "puddle_air": Vector4(0.0, 0.0, 1.0, 0.0), "puddle_origin": Vector2.ZERO,
	"trail_draw": 0.25, "run_origin": Vector2.ZERO, "run_size": 128.0, "worn_earth": Vector4(0.0, 30.0, 0.85, 0.7), "worn_soil": Vector4(0.16, 0.12, 0.085, 0.1),
	"summit_snow": Vector2(0.0, 0.82), "wet_look": false, "wet_streak": 0.0, "wet_wind": Vector2(1.0, 0.0), "splash_rain": 0.0, "caustics": Vector3.ZERO}   # as project.godot [shader_globals]
const LIST_W := 16
const LIST_ROWS := 7
enum { LIST_BOG_SPOT, LIST_BOG_FLOOR, LIST_FALL_ZONE, LIST_FALL_HEIGHT, LIST_PUDDLE, LIST_WET, LIST_HEAD }
static var held: bool = false   # the rig's ground check holds the game's own values back while it sets its own (release sends them again)
static var _black_tex: ImageTexture = null


# Before any chunk copies the material: the shared vein and lists textures, and the maps black until they come (a global sampler with nothing
# set may read white: all sheltered, all trail).
static func start_live(material: ShaderMaterial) -> void:
	set_veins(material, {}, Vector3.ZERO)
	_flush_lists(material)

	for key in BLACK_TEXTURES:
		put(material, key, _black())

	for key in DEFAULTS:   # the globals live as long as the game: a new world starts from the project's values, not the last one's
		put(material, key, DEFAULTS[key])


# Sets one of the ground's live looks (GLOBALS) for every chunk; the value is kept on the material (value_of) for tests and the rig.
static func put(material: ShaderMaterial, key: String, value: Variant) -> void:
	if material == null:
		return

	var values: Dictionary = material.get_meta("ground_values", {})

	if values.has(key) and typeof(values[key]) == typeof(value) and values[key] == value:
		return

	values[key] = value
	material.set_meta("ground_values", values)

	if not held:
		_send(key, value)


# What put last set for `key` on this material (null: never set).
static func value_of(material: ShaderMaterial, key: String) -> Variant:
	if material == null or not material.has_meta("ground_values"):
		return null

	return (material.get_meta("ground_values") as Dictionary).get(key)


# The rig's ground check: hold() keeps the game's own values back (put and set_list still record them), send_now and send_list_now draw the
# check's values, release() sends the game's again.
static func hold(material: ShaderMaterial) -> void:
	if held or material == null:
		return

	held = true
	material.set_meta("lists_game", _lists_image(material).duplicate())


static func send_now(key: String, value: Variant) -> void:
	_send(key, value)


static func send_list_now(material: ShaderMaterial, row: int, values: Array) -> void:
	if material != null:
		_write_row(_lists_image(material), row, values)
		_flush_lists(material)


static func release(material: ShaderMaterial) -> void:
	held = false

	if material == null:
		return

	if material.has_meta("ground_values"):
		var values: Dictionary = material.get_meta("ground_values")

		for key in values:
			_send(key, values[key])

	if material.has_meta("lists_game"):
		material.set_meta("lists_image", material.get_meta("lists_game"))
		material.remove_meta("lists_game")

	_flush_lists(material)


static func _send(key: String, value: Variant) -> void:
	RenderingServer.global_shader_parameter_set(StringName("ground_" + key), value)


static func _black() -> ImageTexture:
	if _black_tex == null:
		var image: Image = Image.create(1, 1, false, Image.FORMAT_RGBA8)
		image.fill(Color(0.0, 0.0, 0.0, 1.0))
		_black_tex = ImageTexture.create_from_image(image)

	return _black_tex


# One row of the shared lists texture (LIST_*): up to LIST_W colours, the rest zero. A float list goes in r.
static func set_list(material: ShaderMaterial, row: int, values: Array) -> void:
	if material == null:
		return

	if held and material.has_meta("lists_game"):
		_write_row(material.get_meta("lists_game"), row, values)   # the rig's check is drawing: kept for release
		return

	_write_row(_lists_image(material), row, values)
	_flush_lists(material)


# One cell of the lists (a count in LIST_HEAD), the rest of its row kept.
static func set_cell(material: ShaderMaterial, col: int, row: int, value: float) -> void:
	if material == null:
		return

	if held and material.has_meta("lists_game"):
		(material.get_meta("lists_game") as Image).set_pixel(col, row, Color(value, 0.0, 0.0, 0.0))
		return

	_lists_image(material).set_pixel(col, row, Color(value, 0.0, 0.0, 0.0))
	_flush_lists(material)


static func _write_row(image: Image, row: int, values: Array) -> void:
	for col in LIST_W:
		var v: Variant = 0.0

		if col < values.size():
			v = values[col]

		var c: Color = Color(0.0, 0.0, 0.0, 0.0)

		if v is Vector4:
			var q: Vector4 = v
			c = Color(q.x, q.y, q.z, q.w)
		elif v is Vector2:
			var h: Vector2 = v
			c = Color(h.x, h.y, 0.0, 0.0)
		elif v is Color:
			c = v
		else:
			c = Color(float(v), 0.0, 0.0, 0.0)

		image.set_pixel(col, row, c)


# A cell of the lists as set_list wrote it, readable without the GPU (tests, the rig).
static func list_at(material: ShaderMaterial, col: int, row: int) -> Color:
	return _lists_image(material).get_pixel(col, row) if material != null else Color(0.0, 0.0, 0.0, 0.0)


static func _lists_image(material: ShaderMaterial) -> Image:
	if not material.has_meta("lists_image"):
		var image: Image = Image.create(LIST_W, LIST_ROWS, false, Image.FORMAT_RGBAF)
		image.fill(Color(0.0, 0.0, 0.0, 0.0))
		material.set_meta("lists_image", image)

	return material.get_meta("lists_image")


static func _flush_lists(material: ShaderMaterial) -> void:
	var image: Image = _lists_image(material)
	var tex: ImageTexture = material.get_shader_parameter("ground_lists") as ImageTexture

	if tex == null or tex.get_width() != LIST_W or tex.get_height() != LIST_ROWS:   # made once, with the material (make): every chunk's copy holds it
		material.set_shader_parameter("ground_lists", ImageTexture.create_from_image(image))
	else:
		tex.update(image)


static func _put(colors: PackedVector3Array, index: int, entry: Dictionary) -> void:
	var rgb: Variant = entry.get("color")

	if index < 0 or index >= PALETTE_SIZE or typeof(rgb) != TYPE_ARRAY or rgb.size() != 3:
		return

	colors[index] = Vector3(float(rgb[0]), float(rgb[1]), float(rgb[2]))


# Feeds the three nearest waterfalls to the ground shader (flora.fall_list(): top, base, flow, width).
# Spray radius grows with the flow; the moisture is the same at every quality tier (a few ALU ops).
static func set_falls(material: ShaderMaterial, falls: Array, at: Vector3) -> void:
	if material == null:
		return

	var near: Array = []

	for fall in falls:
		var base: Vector3 = fall["base"]
		var d: float = Vector2(base.x - at.x, base.z - at.z).length()

		if d < 220.0:
			near.append([d, fall])

	near.sort_custom(func(a, b): return a[0] < b[0])
	var zones: Array = []
	var heights: Array = []

	for n in range(3):
		if n < near.size():
			var fall: Dictionary = near[n][1]
			var base: Vector3 = fall["base"]
			var top: Vector3 = fall["top"]
			var flow: float = float(fall["flow"])
			var radius: float = clampf(14.0 + 5.0 * sqrt(maxf(flow, 0.0)) + 0.4 * float(fall["width"]), 14.0, 40.0)
			zones.append(Vector4(base.x, base.z, radius, clampf(0.5 + 0.5 * flow / 20.0, 0.5, 1.0)))
			heights.append(Vector2(base.y, top.y))
		else:
			zones.append(Vector4(0.0, 0.0, 0.0, 0.0))
			heights.append(Vector2(0.0, 0.0))

	set_list(material, LIST_FALL_ZONE, zones)
	set_list(material, LIST_FALL_HEIGHT, heights)
	set_cell(material, 1, LIST_HEAD, mini(near.size(), 3))


# Feeds the bog iron patches nearest `at` (inventory_view.bogs: "pos", "left", "total", "r") to the ground shader's rust, at most 16.
static func set_bogs(material: ShaderMaterial, bogs: Dictionary, at: Vector3) -> void:
	if material == null:
		return

	var near: Array = []

	for id in bogs:
		var bog: Dictionary = bogs[id]
		var pos: Vector3 = bog["pos"]
		near.append([Vector2(pos.x - at.x, pos.z - at.z).length(), bog])

	near.sort_custom(func(a, b): return a[0] < b[0])
	var spots: Array = []
	var floors: Array = []

	for n in range(16):
		if n < near.size():
			var bog: Dictionary = near[n][1]
			var pos: Vector3 = bog["pos"]
			spots.append(Vector4(pos.x, pos.z, float(bog.get("r", 3.0)), clampf(float(bog["left"]) / maxf(float(bog["total"]), 1.0), 0.0, 1.0)))
			floors.append(pos.y)
		else:
			spots.append(Vector4(0.0, 0.0, 0.0, 0.0))
			floors.append(0.0)

	set_list(material, LIST_BOG_SPOT, spots)
	set_list(material, LIST_BOG_FLOOR, floors)
	set_cell(material, 0, LIST_HEAD, mini(near.size(), 16))


# Feeds the mine veins nearest `at` (inventory_view.veins: "from", "to", "r", "metal") to the ground shader's ore colour, at most 8.
const VEIN_METALS := ["iron", "copper", "tin"]


static func set_veins(material: ShaderMaterial, veins: Dictionary, at: Vector3, check: bool = false) -> void:
	if material == null:
		return

	var near: Array = []

	for id in veins:
		var v: Dictionary = veins[id]
		var a: Vector3 = v["from"]
		var ab: Vector3 = (v["to"] as Vector3) - a
		var t: float = clampf((at - a).dot(ab) / maxf(ab.dot(ab), 0.0001), 0.0, 1.0)
		near.append([at.distance_to(a + ab * t), v])

	near.sort_custom(func(x, y): return x[0] < y[0])
	var image: Image = Image.create(8, 3, false, Image.FORMAT_RGBAF)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))

	for n in range(mini(near.size(), 8)):
		var v: Dictionary = near[n][1]
		var a: Vector3 = v["from"]
		var b: Vector3 = v["to"]
		image.set_pixel(n, 0, Color(a.x, a.y, a.z, float(v.get("r", 1.5))))
		image.set_pixel(n, 1, Color(b.x, b.y, b.z, float(maxi(VEIN_METALS.find(str(v.get("metal", ""))), 0))))

	image.set_pixel(0, 2, Color(float(mini(near.size(), 8)), 1.0 if check else 0.0, 0.0, 0.0))
	material.set_meta("vein_image", image)   # what was sent, readable without the GPU (vein_head)
	var tex: ImageTexture = material.get_shader_parameter("vein_tex") as ImageTexture

	if tex == null or tex.get_width() != 8 or tex.get_height() != 3:   # made once, with the material (make): every chunk's copy holds this same texture
		material.set_shader_parameter("vein_tex", ImageTexture.create_from_image(image))
	else:
		tex.update(image)


# The vein texture's numbers as set_veins wrote them: [count, check]; tests and the rig's self-check.
static func vein_head(material: ShaderMaterial) -> Vector2:
	if material == null or not material.has_meta("vein_image"):
		return Vector2(-1.0, 0.0)

	var c: Color = (material.get_meta("vein_image") as Image).get_pixel(0, 2)
	return Vector2(c.r, c.g)


# Tells the ground shader where the grass cards end (the far field of the meadow starts to show there).
static func set_grass_far(material: ShaderMaterial, meters: float) -> void:
	put(material, "grass_far", maxf(meters, 4.0))
