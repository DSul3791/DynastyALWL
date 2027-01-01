extends Node3D

# Mist pockets in clear weather (World looks W7, WORLD_LOOKS_PLAN.md 4.6 A-1 to A-3, A-8, A-9; Dave 30 Dec 2026: mist and low cloud).
# Thin morning mist in the low ground and over rivers and lakes: from a little before sunrise until the sun is 20 degrees up, in calm air,
# and for a game hour after rain stops. Real reason: on a calm clear night the cold air pools in low ground and over water and its moisture
# condenses; the sun burns it off.
# Where: the world is cut into fixed BLOCK_M blocks; in each, the first cell (in a fixed order) whose ground lies within HOLLOW_M of the
# cold-air floor (fog_ground.gd floor_at: the lowest ground within 320 m) or near fresh water (steam_near) holds the block's one pocket.
# Every block within SHOW_M of the player draws its pocket, so two players near each other see the same pockets in the same places
# (review of the W7 PR); their strength follows the shared weather and clock. More than PATCHES in reach (rare): the nearest.
# shortcut: a late joiner misses the after-rain mist of a shower that stopped before it joined; puffs can drift into a house built in a pocket.
# Fair (A-2, A-3): look only. Each puff is at most FallMist's 0.07 opacity and a pocket a few puffs deep, so a player sees through it past
# 30 m; animal and player sight do not change (the server's sight uses the weather fog only, fog_shape.gd). Every tier draws the same
# pockets with the same puffs, so no tier sees through the mist better than another.
# Not in fog weather (A-9: the valley fog then rules) or under rock (A-8). Lit by the daylight only (FallMist's shader): no torch halo.
# Cost: nothing outside its hours (no scan, emitters off). In them one grid scan of (2 * SCAN_CELLS + 1)^2 rays each SCAN_MOVE_M walked,
# and PATCHES GPU particle draws of PUFFS small soft quads (FallMist.SHADER: one depth read, no extra pass).

const FallMist := preload("res://src/client/fall_mist.gd")
const FogGroundScript := preload("res://src/shared/fog_ground.gd")

const PATCHES := 12
const PUFFS := 14                     # per pocket, the same on every tier (A-3)
const BLOCK_M := 64.0                 # one pocket at most per block of the world
const CELLS := 4                      # cells each way in a block (16 m apart), tried in a fixed order
const SHOW_M := 110.0                 # blocks whose pocket lies this near are drawn
const SCAN_MOVE_M := 30.0
const SCAN_EMPTY_MSEC := 20000
const RAY_UP_M := 300.0               # the rays reach this far above the eye ...
const RAY_DOWN_M := 400.0             # ... and below it, so a valley far below still has its pockets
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
var _spots: Array = []                # the block pockets found by the last scan (world-fixed spots)
var _held: Array = []                 # per node: the spot it draws (Vector3), or null when free; a node keeps its spot while it is drawn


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


# The blocks whose square comes within SHOW_M of `at`.
static func blocks_near(at: Vector3) -> Array:
	var out: Array = []
	var reach: int = int(ceil(SHOW_M / BLOCK_M))
	var bx: int = int(floor(at.x / BLOCK_M))
	var bz: int = int(floor(at.z / BLOCK_M))

	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			out.append(Vector2i(bx + dx, bz + dz))

	return out


# A block's cells in its own fixed order (a hash of the block), so every player tries them the same way.
static func block_cells(block: Vector2i) -> Array:
	var cells: Array = []
	var step: float = BLOCK_M / float(CELLS)

	for k in range(CELLS * CELLS):
		cells.append(Vector2((float(block.x) * float(CELLS) + float(k % CELLS) + 0.5) * step, (float(block.y) * float(CELLS) + floorf(float(k) / float(CELLS)) + 0.5) * step))

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = (block.x * 73856093) ^ (block.y * 19349663)   # plain integers: the same on every machine

	for k in range(cells.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, k)
		var keep: Vector2 = cells[k]
		cells[k] = cells[j]
		cells[j] = keep

	return cells


# The pockets to draw: those within SHOW_M, at most PATCHES, nearest first.
static func pick_patches(spots: Array, at: Vector3) -> Array:
	var near: Array = spots.filter(func(p): return Vector2(p.x - at.x, p.z - at.z).length() <= SHOW_M)
	near.sort_custom(func(a, b): return Vector2(a.x - at.x, a.z - at.z).length() < Vector2(b.x - at.x, b.z - at.z).length())
	return near.slice(0, PATCHES)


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
	strength = strength_of(sun_up, morning, _since_rain_s, wind, rain, fog) * smoothstep(0.9, 1.0, under_rock)   # A-8: none under rock, even near a cave mouth

	if strength <= 0.02:
		for particles in _nodes:
			particles.emitting = false

		return

	fog_ground.update(at)   # the window is asked for only while a pocket may show
	var now: int = Time.get_ticks_msec()

	if Vector2(at.x - _scanned_at.x, at.z - _scanned_at.z).length() >= SCAN_MOVE_M or (patches.is_empty() and now - _scanned_msec >= SCAN_EMPTY_MSEC):
		_scanned_at = at
		_scanned_msec = now
		_spots = _scan(at, fog_ground.grid)

	patches = pick_patches(_spots, at)

	var drift: Vector3 = Vector3(cos(heading), 0.0, sin(heading)) * (0.03 + 0.3 * wind)
	_held = assign(_held, patches)

	for n in range(_nodes.size()):
		var particles: GPUParticles3D = _nodes[n]

		if _held[n] == null:
			particles.emitting = false
			continue

		particles.global_position = Vector3(_held[n]) + Vector3(0.0, 0.9, 0.0)
		particles.amount_ratio = clampf(strength, 0.05, 1.0)
		(particles.process_material as ParticleProcessMaterial).gravity = drift
		particles.emitting = true


# Which spot each node draws (review of the W7 PR): a node keeps a spot that is still wanted, so a drawn pocket never jumps to another
# node (its puffs would be cut off and rebuilt over 16 s); new spots take the freed nodes. held: the last answer (any size); wanted: spots.
static func assign(held: Array, wanted: Array) -> Array:
	var out: Array = []
	out.resize(PATCHES)
	var taken: Array = []

	for n in range(mini(held.size(), PATCHES)):
		if held[n] != null and _find(wanted, held[n]) >= 0:   # the same spot again, even if a new ray put its height a little off
			out[n] = held[n]
			taken.append(held[n])

	for spot in wanted:
		if _find(taken, spot) >= 0:
			continue

		for n in range(PATCHES):
			if out[n] == null:
				out[n] = spot
				taken.append(spot)
				break

	return out


# The index of the spot in `spots` within 1 m across (x, z), or -1. A block's spot is one of its fixed cells, so x and z never drift.
static func _find(spots: Array, spot: Vector3) -> int:
	for k in range(spots.size()):
		if Vector2(spots[k].x - spot.x, spots[k].z - spot.z).length() < 1.0:
			return k

	return -1


# Each block's pocket round `at`: its cells in their fixed order, one ray down each, until one is a spot (floor and water from the window).
# At most blocks x CELLS^2 rays (25 x 16), usually far fewer: a block stops at its first spot.
func _scan(at: Vector3, grid: Dictionary) -> Array:
	var spots: Array = []

	if not is_inside_tree() or grid.is_empty():
		return spots

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state

	for block in blocks_near(at):
		for cell in block_cells(block):
			# The window's lowest ground near the cell is under the cell's own ground: past HOLLOW_M over the floor there, and away from
			# water, the cell cannot be a spot, so no ray is cast (most of a hillside).
			var floor_m: float = FogGroundScript.sample(grid, "floor", cell.x, cell.y, NAN)
			var near: float = FogGroundScript.sample(grid, "near", cell.x, cell.y, 0.0)

			if near < WATER_NEAR and (not is_finite(floor_m) or FogGroundScript.sample(grid, "low", cell.x, cell.y, INF) - floor_m > HOLLOW_M):
				continue

			var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(cell.x, at.y + RAY_UP_M, cell.y), Vector3(cell.x, at.y - RAY_DOWN_M, cell.y), 1))

			if hit.is_empty():
				continue

			var ground: Vector3 = hit["position"]

			if is_spot(ground.y, floor_m, near):
				spots.append(ground)
				break

	return spots


func set_daylight(value: float) -> void:
	if _material != null:
		_material.set_shader_parameter("daylight", value)


func set_mud(_value: float) -> void:
	pass


func set_rain(_value: float) -> void:
	pass
