extends RefCounted

# The sky with drifting clouds (owner, 2026-10-19: "can we now add clouds"). Client only.
# Puffy fair-weather clouds on a layer about 2 km up, carried by a steady wind and slowly
# changing shape (each octave drifts at its own speed), lit from the sun: bright tops,
# blue-grey shaded sides, a silver edge when they pass near the sun. Thin high streaks
# above them from Medium up. The camera's own position moves through the layer, so flying
# or riding fast passes under the clouds.
#
# Cost follows quality (F2): Low has 3 noise octaves and no high streaks, Medium 4, High 5
# with a second light sample, Ultra 6. (Half and quarter resolution sky passes were tried
# and drew a white sky in the test renderer, so the clouds draw at full resolution.)
# The sky's lighting cubemap (ambient light and reflections) is drawn with a cheap cloud cover and is not redrawn as the
# clouds move (PROCESS_MODE_INCREMENTAL, make_sky),
# so moving clouds cost no cubemap updates. TIME wraps once an hour (Godot default), so the
# cloud field jumps once an hour; no weather system yet (coverage is fixed).

const SHADER := """
shader_type sky;

uniform vec3 sky_top_color : source_color = vec3(0.22, 0.39, 0.68);
uniform vec3 sky_horizon_color : source_color = vec3(0.66, 0.72, 0.80);
uniform vec3 ground_bottom_color : source_color = vec3(0.2, 0.169, 0.133);
uniform vec3 ground_horizon_color : source_color = vec3(0.63, 0.68, 0.75);
uniform vec3 cloud_shadow_color : source_color = vec3(0.46, 0.52, 0.62);
uniform float cloud_height_m = 2000.0;   // base of the cloud layer above sea level
uniform float cloud_scale_m = 1800.0;    // size of the biggest cloud shapes
uniform float coverage = 0.53;           // higher = fewer clouds (0.4 overcast, 0.62 a few)
uniform float softness = 0.2;            // width of the cloud edge
uniform vec2 wind_m_s = vec2(9.0, 4.0);  // drift of the cloud layer (east, south)
uniform float cirrus_amount = 0.3;
uniform float sun_angle_max = 0.52;      // glow around the sun (radians)
uniform float sun_curve = 0.15;
uniform float gloom = 0.0;               // 0 clear, 1 storm: sky and clouds turn dark grey (weather_look.gd)
uniform float night = 0.0;               // 0 day .. 1 night: stars (day_cycle.gd)
uniform mat3 sky_turn;       // from the world to the star sphere (day_cycle.gd sky_turn, inverted): the stars turn round the sky's pole through the night
uniform vec3 named_stars[7];             // the Southern Cross and its pointers on the star sphere (day_cycle.gd NAMED_STARS); brightness in the length
uniform float flash = 0.0;               // lightning: lights the clouds from within (weather_look.gd)
uniform float rainbow = 0.0;             // 0 none .. 1 a clear bow on a passing shower (weather_look.gd, art_weather_light.md 4)
uniform float fog_veil = 0.0;            // share of the sky the fog hides (Environment.fog_sky_affect, weather_look.gd), for the faint disc
uniform float fog_disc = 0.35;           // the faint sun or moon disc through deep fog: its brightness over the fog (fog_look.gd DISC)
uniform float fog_disc_rad = 0.028;      // and its soft radius (radians)
uniform float clock_offset = 0.0;        // added to TIME so every player's clouds stand where the shared game clock puts them (cloud_clock_offset, WORLD_LOOKS_PLAN.md S3)

// The clouds' clock: TIME (which wraps every hour) set to the shared game clock, wrapped at the same hour for every player.
float cloud_time() {
	return mod(TIME + clock_offset, 3600.0);
}

// No sine in the hash: stays exact for large coordinates.
float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Octaves turned against each other so no grid shows; each drifts a little faster than the
// one below it so clouds change shape as they travel. foot is the size of a pixel on the
// layer in noise units: octaves finer than that fade to grey so the far clouds do not sparkle.
float fbm(vec2 p, int octaves, float foot, vec2 drift) {
	const mat2 turn = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	float sum = 0.0;
	float amp = 0.5;
	float freq = 1.0;
	float total = 0.0;
	for (int i = 0; i < octaves; i++) {
		float keep = clamp(1.2 - freq * foot * 6.0, 0.0, 1.0);
		sum += amp * mix(0.5, noise(p + drift * float(i) * 0.35), keep);
		total += amp;
		p = turn * p * 2.03 + 11.7;
		amp *= 0.5;
		freq *= 2.03;
	}
	return sum / total;
}

vec3 base_sky(vec3 dir, bool with_sun) {
	float v_angle = acos(clamp(dir.y, -1.0, 1.0));
	vec3 color;
	if (dir.y >= 0.0) {
		float c = 1.0 - v_angle / (PI * 0.5);
		color = mix(sky_horizon_color, sky_top_color, clamp(1.0 - pow(1.0 - c, 1.0 / 0.15), 0.0, 1.0));
	} else {
		float c = (v_angle - PI * 0.5) / (PI * 0.5);
		// Tyler (2026-10-21): the sea plane ends 6 km out, so from height a strip of this below-horizon sky shows
		// between its rim and the horizon, and it was a dark brown band. It now stays close to the horizon colour.
		color = mix(ground_horizon_color, mix(ground_horizon_color, ground_bottom_color, 0.25), clamp(1.0 - pow(1.0 - c, 1.0 / 0.02), 0.0, 1.0));
	}
	if (with_sun && LIGHT0_ENABLED) {
		float sun_angle = acos(clamp(dot(LIGHT0_DIRECTION, dir), -1.0, 1.0));
		vec3 sun = LIGHT0_COLOR * LIGHT0_ENERGY;
		if (sun_angle < LIGHT0_SIZE) {
			color = sun;
		} else if (sun_angle < sun_angle_max) {
			float c2 = (sun_angle - LIGHT0_SIZE) / (sun_angle_max - LIGHT0_SIZE);
			color = mix(sun, color, clamp(1.0 - pow(1.0 - c2, 1.0 / sun_curve), 0.0, 1.0));
		}
	}
	return color;
}

// 1 with the sun (or moon) just over the horizon, 0 once it is 10 degrees up or under the horizon.
float low_sun_share(float sun_y) {
	return smoothstep(-0.05, 0.02, sun_y) * (1.0 - smoothstep(0.08, 0.17, sun_y));
}

// Cloud colour (rgb) and cover (a) in the view direction.
vec4 clouds(vec3 dir, vec3 eye, int octaves, int light_samples, bool cirrus, float pixel) {
	if (dir.y < 0.01) {
		return vec4(0.0);
	}
	vec3 sun_dir = LIGHT0_ENABLED ? LIGHT0_DIRECTION : vec3(0.0, 1.0, 0.0);
	vec3 sun = LIGHT0_ENABLED ? LIGHT0_COLOR * LIGHT0_ENERGY : vec3(1.0);
	float toward_sun = max(dot(dir, sun_dir), 0.0);
	float haze = smoothstep(0.03, 0.4, dir.y);   // far clouds melt into the horizon
	vec4 result = vec4(0.0);

	if (cirrus) {
		float t2 = max(cloud_height_m * 4.0 - eye.y, 500.0) / dir.y;
		vec2 p2 = (eye.xz + dir.xz * t2 + wind_m_s * cloud_time() * 2.0) / (cloud_scale_m * 3.0);
		vec2 along = normalize(wind_m_s);
		vec2 s = vec2(dot(p2, along) * 0.6, dot(p2, vec2(-along.y, along.x)) * 1.8);
		float n2 = fbm(s, CIRRUS_OCTAVES, t2 * pixel / (cloud_scale_m * 3.0), vec2(0.0));
		float low_sun = LIGHT0_ENABLED ? low_sun_share(sun_dir.y) * (1.0 - night) : 0.0;   // dawn and dusk (not a low moon): the streaks show more and take a pink cast (M5)
		float a2 = smoothstep(0.58, 0.85, n2) * cirrus_amount * (CIRRUS ? 1.0 + DUSK_STREAK_BOOST * low_sun : low_sun * (1.0 + DUSK_STREAK_BOOST)) * haze * haze;   // Low: they fade in and out with the low sun
		vec3 c2 = mix(cloud_shadow_color, sun, 0.75 + 0.25 * toward_sun) * mix(vec3(1.0), DUSK_STREAK_PINK, low_sun);
		result = vec4(c2, a2);
	}

	float h = max(cloud_height_m - eye.y, 200.0);
	float t = h / dir.y;
	vec2 drift = wind_m_s * cloud_time() / cloud_scale_m;
	vec2 p = (eye.xz + dir.xz * t) / cloud_scale_m + drift;
	float foot = t * pixel / cloud_scale_m;
	vec2 morph = drift * 0.6;
	float n = fbm(p, octaves, foot, morph);
	float cover = smoothstep(coverage, coverage + softness, n);
	if (cover <= 0.0) {
		return result;
	}

	// Light: denser cloud between this point and the sun means a shaded side.
	vec2 to_sun = normalize(sun_dir.xz + vec2(1e-4)) * (1.0 - sun_dir.y * 0.7);
	float shade = 0.0;
	for (int i = 1; i <= light_samples; i++) {
		float m = fbm(p + to_sun * 0.06 * float(i), max(octaves - 2, 2), foot, morph);
		shade += max(m - n, 0.0);
	}
	shade = shade / float(light_samples);
	float lit = exp(-shade * 9.0);
	float core = smoothstep(coverage + 0.05, coverage + 0.4, n);   // thick middles have greyer bellies
	vec3 color = mix(cloud_shadow_color, sun, lit * (1.0 - 0.35 * core));
	color *= 1.0 - 0.18 * core;
	color += sun * pow(toward_sun, 10.0) * (1.0 - cover) * 1.2;      // silver edge near the sun
	color = mix(sky_horizon_color, color, 0.35 + 0.65 * haze);
	float alpha = cover * (0.25 + 0.75 * haze);
	return vec4(mix(result.rgb, color, alpha), result.a + alpha * (1.0 - result.a));
}

// Stars: one jittered point per cell of a 3D grid over the sky, a few of the cells lit, some brighter.
vec3 stars(vec3 dir) {
	vec3 p = dir * 140.0;
	vec3 cell = floor(p);
	float h = hash(cell.xy + cell.z * 57.31);
	if (h < 0.985) {
		return vec3(0.0);
	}
	vec3 at = vec3(hash(cell.yz + 3.1), hash(cell.zx + 7.7), hash(cell.xy + 11.3));
	float d = length(fract(p) - (0.2 + 0.6 * at));
	float size = 0.1 + 0.08 * hash(cell.xz + 19.9);
	float bright = smoothstep(size, 0.0, d) * (0.4 + 1.6 * hash(cell.xy + 29.0 + cell.z));
	return vec3(0.85, 0.9, 1.0) * bright;
}

// The stars to steer by (day_cycle.gd NAMED_STARS): clearly brighter and bigger than the field, with a faint halo, so the Cross and its pointers stand out.
vec3 named_star_light(vec3 dir) {
	vec3 sum = vec3(0.0);
	if (dot(dir, normalize(named_stars[0])) < 0.93) {   // further than about 21 degrees from Acrux: none of the seven (the pointers are 16 degrees off), so most of the sky skips the loop
		return sum;
	}
	for (int i = 0; i < 7; i++) {
		float bright = length(named_stars[i]);
		if (bright > 0.0) {
			float d = length(dir - named_stars[i] / bright);
			sum += vec3(0.9, 0.93, 1.0) * bright * (3.0 * (1.0 - smoothstep(0.0022, 0.0065, d)) + 0.35 * exp(-d * 350.0));   // a hard core about three times a field star's width and a soft halo, so a player can pick them out
		}
	}
	return sum;
}

// A rainbow with the true geometry (art_weather_light.md 4): centred on the point opposite the sun, the primary bow from
// violet at 40.6 degrees to red at 42.4, the secondary about 40 percent as bright with its colours reversed from red at 50.4
// to violet at 53.4, the sky inside the primary a little brighter and Alexander's dark band between the two a little darker.
// Soft-edged bands of pure spectral colour, added to the sky; the land in front hides the foot of the bow.
vec3 spectrum(float t) {          // 0 violet .. 1 red
	float h = 0.75 * (1.0 - clamp(t, 0.0, 1.0));
	return clamp(abs(fract(vec3(h) + vec3(0.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0) - 1.0, 0.0, 1.0);
}

float bow_band(float t) {         // 1 across the band, soft at both edges
	return smoothstep(-0.2, 0.15, t) * (1.0 - smoothstep(0.85, 1.2, t));
}

vec3 rainbow_on(vec3 c, vec3 dir) {
	if (rainbow <= 0.0 || !LIGHT0_ENABLED || dir.y < -0.02) {
		return c;
	}
	float a = degrees(acos(clamp(dot(dir, -LIGHT0_DIRECTION), -1.0, 1.0)));
	float p = (a - 40.6) / 1.8;
	float q = (53.4 - a) / 3.0;
	vec3 bows = spectrum(p) * bow_band(p) + 0.4 * spectrum(q) * bow_band(q);
	float inside = 1.0 - smoothstep(30.0, 40.6, a);                          // brighter sky inside the primary
	float dark = smoothstep(42.4, 43.5, a) * (1.0 - smoothstep(49.3, 50.4, a));    // Alexander's dark band
	float k = rainbow * (1.0 - 0.6 * gloom) * smoothstep(-0.02, 0.04, dir.y);
	return c * (1.0 - 0.08 * k * dark) + k * (0.16 * bows + 0.03 * inside * vec3(1.0));
}

// Weather grading: grey and darker with gloom (weather_look.gd uses the same formula for the
// fog), and a lightning flash that lights the clouds far more than the open sky.
vec3 weather_grade(vec3 c, float cover) {
	float grey = (c.r + c.g + c.b) / 3.0 * (1.0 - 0.6 * gloom);
	c = mix(c, vec3(grey), 0.85 * gloom);
	c += flash * vec3(0.55, 0.6, 0.85) * (0.15 + 1.2 * cover);
	return c;
}

void sky() {
	if (AT_CUBEMAP_PASS) {
		// Ambient light and reflections: a cheap, still cloud cover.
		vec4 c = clouds(EYEDIR, POSITION, 3, 1, false, 0.01);
		COLOR = weather_grade(mix(base_sky(EYEDIR, true), c.rgb, c.a), c.a);
	} else {
		bool streaks = CIRRUS || (LIGHT0_ENABLED && night < 1.0 && low_sun_share(LIGHT0_DIRECTION.y) > 0.0);   // Low: the high streaks at dawn and dusk only
		vec4 c = clouds(EYEDIR, POSITION, OCTAVES, LIGHT_SAMPLES, streaks, 0.001);
		COLOR = weather_grade(mix(base_sky(EYEDIR, true), c.rgb, c.a), c.a);
		COLOR = rainbow_on(COLOR, EYEDIR);
		if (night > 0.0 && EYEDIR.y > 0.0) {
			vec3 on_sphere = sky_turn * EYEDIR;
			COLOR += (stars(on_sphere) + named_star_light(on_sphere)) * night * (1.0 - c.a) * (1.0 - gloom) * smoothstep(0.0, 0.12, EYEDIR.y);
		}
		// Deep fog (Dave's fog instruction): the engine mixes the fog over the sky by fog_veil, so the sun or moon (this light) is
		// drawn here as a soft disc bright enough to show faintly through it. Light below the horizon: none. Not in the lighting pass.
		if (fog_veil > 0.0 && LIGHT0_ENABLED && LIGHT0_DIRECTION.y > -0.02) {
			float a = acos(clamp(dot(LIGHT0_DIRECTION, EYEDIR), -1.0, 1.0));
			float glow = 1.0 - smoothstep(fog_disc_rad * 0.5, fog_disc_rad * 1.6, a);
			COLOR += LIGHT0_COLOR * min(LIGHT0_ENERGY, 1.0) * fog_disc * glow * fog_veil / max(1.0 - fog_veil, 0.04);
		}
	}
}
"""

# The sky colour at the horizon (the shader's sky_horizon_color); the client's fog uses it so
# far hills melt into the sky.
const HORIZON := Color(0.66, 0.72, 0.80)

# Per quality (Low, Medium, High, Ultra): octaves, light samples, high streaks all day (Low: at dawn and dusk only), streak octaves.
const OCTAVES := [3, 4, 5, 6]
const LIGHT_SAMPLES := [1, 1, 2, 2]
const CIRRUS := [false, true, true, true]
const CIRRUS_OCTAVES := [1, 3, 3, 3]
const DUSK_STREAK_BOOST := 1.5                     # the streaks' cover at dawn and dusk is this much more (sunset colour on high cloud)
const DUSK_STREAK_PINK := Color(1.0, 0.62, 0.74)   # their pink cast then, on top of the sun's own colour

static var _shaders: Array = [null, null, null, null]


static func shader_for(quality: int) -> Shader:
	var q: int = clampi(quality, 0, OCTAVES.size() - 1)
	if _shaders[q] == null:
		var defines: String = "#define OCTAVES %d\n#define LIGHT_SAMPLES %d\n#define CIRRUS %s\n#define CIRRUS_OCTAVES %d\n#define DUSK_STREAK_BOOST %.3f\n#define DUSK_STREAK_PINK vec3(%.3f, %.3f, %.3f)\n" % [
			OCTAVES[q], LIGHT_SAMPLES[q], "true" if CIRRUS[q] else "false", CIRRUS_OCTAVES[q], DUSK_STREAK_BOOST, DUSK_STREAK_PINK.r, DUSK_STREAK_PINK.g, DUSK_STREAK_PINK.b]
		# Windows checkouts have CRLF line ends (.gitattributes text=auto), so match the first
		# line without its newline; build 44 matched "\n" only, the defines went missing and the
		# shader failed to compile on the owner's PC (black sky, dark ambient light).
		_shaders[q] = preload("res://src/client/shader_pool.gd").shared(SHADER.replace("\r", "").replace("shader_type sky;", "shader_type sky;\n" + defines))
	return _shaders[q]


static func make_sky(quality: int) -> Sky:
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = shader_for(quality)
	var sky: Sky = Sky.new()
	sky.sky_material = material
	# Lag lane 23 Nov 2026: QUALITY redraws the whole lighting cubemap in the one frame its sky changes, and weather_look.gd changes the sky
	# colours every SKY_STEP_MSEC (4 s) as the sun moves: a 120-150 ms frame with flat draw calls and normal script time, every few seconds,
	# at the hours whose colours move (Lane A standing plays: 17-28 hitches a play at some game times, 5-7 at others). INCREMENTAL makes the
	# same cubemap over several frames (rendering/reflections/sky_reflections/roughness_layers). The moving clouds still cost no update.
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	return sky


static func set_quality(sky: Sky, quality: int) -> void:
	var material: ShaderMaterial = sky.sky_material as ShaderMaterial
	if material != null:
		material.shader = shader_for(quality)


# The sky's clock_offset for game hour `hour` (WORLD_LOOKS_PLAN.md S3): a game day is one real hour, so the hour gives the shared second of the
# day (0 to 3600). Shader TIME counts from this client's start and wraps every 3600 s (Godot's default roll-over), so TIME + offset, wrapped
# at 3600, is the same for every player. Changes only when the game clock is corrected, so it is sent rarely.
# shortcut: shader TIME sums frame steps, which Godot clips on long frames, so a client that froze drifts by the lost time; revisit if friends report different clouds.
static func cloud_clock_offset(hour: float, ticks_msec: int) -> float:
	return fposmod(hour * 150.0 - float(ticks_msec) / 1000.0, 3600.0)
