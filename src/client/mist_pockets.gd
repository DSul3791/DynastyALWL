extends Node3D

# Mist pockets in clear weather (World looks W7, WORLD_LOOKS_PLAN.md 4.6 A-1 to A-3, A-8, A-9; Dave 30 Dec 2026: mist and low cloud).
# Thin morning mist in the low ground and over rivers and lakes: from a little before sunrise until the sun is 20 degrees up, in calm air,
# and for a game hour after rain stops. Real reason: on a calm clear night the cold air pools in low ground and over water and its moisture
# condenses; the sun burns it off.
# Where: on a coarse grid round the player, the cells whose ground lies within HOLLOW_M of the cold-air floor (fog_ground.gd floor_at: the
# lowest ground within 320 m) or near fresh water (steam_near). The grid comes from the server's valley-fog window, so every player's
# pockets stand in the same places; their strength follows the shared weather and clock.
# Fair (A-2, A-3): look only. Each puff is at most FallMist's 0.07 opacity and a pocket a few puffs deep, so a player sees through it past
# 30 m; animal and player sight do not change (the server's sight uses the weather fog only, fog_shape.gd). Every tier draws the same
# pockets with the same puffs, so no tier sees through the mist better than another.
# Not in fog weather (A-9: the valley fog then rules) or under rock (A-8). Lit by the daylight only (FallMist's shader): no torch halo.
# Cost: nothing outside its hours (no scan, emitters off). In them one grid scan of (2 * SCAN_CELLS + 1)^2 rays each SCAN_MOVE_M walked,
# and PATCHES GPU particle draws of PUFFS small soft quads (FallMist.SHADER: one depth read, no extra pass).

const FallMist := preload("res://src/client/fall_mist.gd")
const FogGroundScript := preload("res://src/shared/fog_ground.gd")

const PATCHES := 6
const PUFFS := 28                     # per patch, the same on every tier (A-3)
const SCAN_STEP_M := 20.0
const SCAN_CELLS := 6                 # cells each way (about 130 m)
const SCAN_MOVE_M := 30.0
const SCAN_EMPTY_MSEC := 20000
const PATCH_GAP_M := 32.0
const HOLLOW_M := 3.0                 # ground this close over the cold-air floor is a hollow
const WATER_NEAR := 0.6               # steam_near from this (about 24 m from the water's edge)
const SUN_FROM := -0.06               # sin of the sun's height: the mist is full from a little before sunrise ...
const SUN_GONE := 0.34                # ... and gone at 20 degrees (A-1); it builds over the last hour of the night
const AFTER_RAIN_S := 150.0           # a game hour (2.5 real minutes) after rain stops
const WIND_CALM := 0.2                # wind 0..1: full mist at or below this ...
const WIND_GONE := 0.35               # ... none from this (about 3 m/s, A-1)
const FOG_OFF := 0.2                  # weather mist from which the valley fog rules and the pockets go (A-9)

var strength: float = 0.0             # 0..1 now (checks and the log)
var patches: Array = []               # Vector3 centres of the pockets now drawn (checks)
var _nodes: Array = []
var _material: ShaderMaterial = null
var _scanned_at: Vector3 = Vector3(INF, 0.0, INF)
var _scanned_msec: int = 0
var _since_rain_s: float = INF


# The share of full mist. sun_up: sin of the sun's height; morning: before noon; since_rain_s: seconds since the rain stopped (INF: none);
# wind 0..1; rain 0..1 now; fog: the weather's valley mist 0..1.
static func strength_of(sun_up: float, morning: bool, since_rain_s: float, wind: float, rain: float, fog: float) -> float:
	var dawn: float = (smoothstep(SUN_FROM - 0.12, SUN_FROM, sun_up) * (1.0 - smoothstep(SUN_GONE * 0.5, SUN_GONE, sun_up))) if morning else 0.0
	var wet: float = 1.0 - smoothstep(AFTER_RAIN_S * 0.5, AFTER_RAIN_S, since_rain_s)
	var calm: float = 1.0 - smoothstep(WIND_CALM, WIND_GONE, wind)
	return maxf(dawn, wet * 0.7) * calm * (1.0 - smoothstep(0.02, 0.08, rain)) * (1.0 - smoothstep(FOG_OFF * 0.5, FOG_OFF, fog))


# Is a ground point a pocket spot? floor_m: the cold-air floor there; near: steam_near there (both from fog_ground.gd).
static func is_spot(ground_y: float, floor_m: float, near: float) -> bool:
	return near >= WATER_NEAR or (is_finite(floor_m) and ground_y - floor_m <= HOLLOW_M and ground_y > 0.5)


# Up to PATCHES spots PATCH_GAP_M apart, nearest the player first.
static func pick_patches(spots: Array, at: Vector3) -> Array:
	var sorted: Array = spots.duplicate()
	sorted.sort_custom(func(a, b): return Vector2(a.x - at.x, a.z - at.z).length() < Vector2(b.x - at.x, b.z - at.z).length())
	var out: Array = []

	for spot in sorted:
		var apart: bool = true

		for kept in out:
			if Vector2(spot.x - kept.x, spot.z - kept.z).length() < PATCH_GAP_M:
				apart = false
				break

		if apart:
			out.append(spot)

			if out.size() >= PATCHES:
				break

	return out


func setup() -> void:
	add_to_group("liquid_sheet")   # daylight from flora_view.set_day_sky (set_daylight)
	_material = ShaderMaterial.new()
	_material.shader = preload("res://src/client/shader_pool.gd").shared(FallMist.SHADER)

	for n in range(PATCHES):
		var particles: GPUParticles3D = GPUParticles3D.new()
		particles.name = "MistPocket%d" % n
		particles.amount = PUFFS
		particles.lifetime = 16.0
		particles.local_coords = false
		particles.emitting = false
		particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		particles.visibility_aabb = AABB(Vector3(-24, -3, -24), Vector3(48, 10, 48))
		var quad: QuadMesh = QuadMesh.new()
		quad.size = Vector2(1.0, 1.0)
		quad.material = _material
		particles.draw_pass_1 = quad
		var process: ParticleProcessMaterial = ParticleProcessMaterial.new()
		process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		process.emission_box_extents = Vector3(14.0, 0.4, 14.0)
		process.direction = Vector3(1.0, 0.0, 0.0)
		process.spread = 180.0
		process.initial_velocity_min = 0.03
		process.initial_velocity_max = 0.15
		process.gravity = Vector3.ZERO
		process.scale_min = 4.0
		process.scale_max = 8.0
		process.damping_min = 0.02
		process.damping_max = 0.05
		var ramp: Gradient = Gradient.new()
		ramp.set_color(0, Color(1, 1, 1, 0))
		ramp.set_color(1, Color(1, 1, 1, 1))
		var tex: GradientTexture1D = GradientTexture1D.new()
		tex.gradient = ramp
		process.color_ramp = tex
		particles.process_material = process
		add_child(particles)
		_nodes.append(particles)


# Every frame from weather_look.gd. fog_ground: the valley-fog window (its grid may still be empty); heading: where the wind blows toward.
func update(delta: float, at: Vector3, sun_up: float, morning: bool, wind: float, rain: float, fog: float, under_rock: float, heading: float, fog_ground) -> void:
	_since_rain_s = 0.0 if rain > 0.15 else _since_rain_s + delta
	strength = strength_of(sun_up, morning, _since_rain_s, wind, rain, fog) * under_rock

	if strength <= 0.02:
		for particles in _nodes:
			particles.emitting = false

		return

	fog_ground.update(at)   # the window is asked for only while a pocket may show
	var now: int = Time.get_ticks_msec()

	if Vector2(at.x - _scanned_at.x, at.z - _scanned_at.z).length() >= SCAN_MOVE_M or (patches.is_empty() and now - _scanned_msec >= SCAN_EMPTY_MSEC):
		_scanned_at = at
		_scanned_msec = now
		patches = pick_patches(_scan(at, fog_ground.grid), at)

	var drift: Vector3 = Vector3(cos(heading), 0.0, sin(heading)) * (0.03 + 0.3 * wind)

	for n in range(_nodes.size()):
		var particles: GPUParticles3D = _nodes[n]

		if n >= patches.size():
			particles.emitting = false
			continue

		particles.global_position = Vector3(patches[n]) + Vector3(0.0, 0.9, 0.0)
		particles.amount_ratio = clampf(strength, 0.05, 1.0)
		(particles.process_material as ParticleProcessMaterial).gravity = drift
		particles.emitting = true


# The pocket spots on the grid round `at`: one ray down per cell, then the window's floor and water nearness at the hit.
func _scan(at: Vector3, grid: Dictionary) -> Array:
	var spots: Array = []

	if not is_inside_tree() or grid.is_empty():
		return spots

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state

	for dz in range(-SCAN_CELLS, SCAN_CELLS + 1):
		for dx in range(-SCAN_CELLS, SCAN_CELLS + 1):
			var x: float = (floorf(at.x / SCAN_STEP_M) + float(dx) + 0.5) * SCAN_STEP_M
			var z: float = (floorf(at.z / SCAN_STEP_M) + float(dz) + 0.5) * SCAN_STEP_M
			var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, at.y + 60.0, z), Vector3(x, at.y - 80.0, z), 1))

			if hit.is_empty():
				continue

			var ground: Vector3 = hit["position"]

			if is_spot(ground.y, FogGroundScript.sample(grid, "floor", x, z, NAN), FogGroundScript.sample(grid, "near", x, z, 0.0)):
				spots.append(ground)

	return spots


func set_daylight(value: float) -> void:
	if _material != null:
		_material.set_shader_parameter("daylight", value)


func set_mud(_value: float) -> void:
	pass


func set_rain(_value: float) -> void:
	pass
