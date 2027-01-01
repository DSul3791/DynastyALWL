extends RefCounted
# The look of what the player builds (Art direction job 10): lean-to, woven chest, chopping block, campfire. Slightly
# stylised and heroic (owner, 2026-10-20): chunky low-poly shapes, hand-made unevenness, colours by vertex so one material
# per kind of surface does it all. Every mesh is built once (static cache) and shared by all copies; a copy is a Node3D
# with one to four MeshInstance3D children and no per-frame work. Flames use one shared unshaded shader (GPU only).
#
# Sizes match what inventory_view.gd had (the lean-to cover box, the placement footprints): lean-to 2.5 x 2.3 m open at the
# front (+Z), chest 0.9 x 0.55 x 0.55, block 0.6 m across and 0.55 high, fire ring 0.84 m across.
# Triangle budget: lean-to about 900, chest about 400, block about 300, fire ring about 500.

const FireWeather := preload("res://src/client/fire_weather.gd")   # fire lights in fog and snow
const PieceLookScript := preload("res://src/client/piece_look.gd")   # the B4 lights' flame spots (LIGHT_SPOTS)
const FlameRules := preload("res://src/shared/flame_rules.gd")   # the held torch's light (a standing torch gives the same, QA #217)
const HELD_TORCH_LIGHT_M := 12.0   # items.json torch light_m (held_item reads it from the item; a placed torch has no item row)
const WOOD_DARK := Color(0.30, 0.20, 0.11)
const WOOD := Color(0.42, 0.29, 0.16)
const WOOD_PALE := Color(0.62, 0.48, 0.30)
const WICKER := Color(0.66, 0.53, 0.30)
const WICKER_DARK := Color(0.52, 0.40, 0.22)
const STONE := Color(0.46, 0.45, 0.43)
const CHAR := Color(0.09, 0.07, 0.06)

static var _cache: Dictionary = {}              # name -> ArrayMesh
static var _solid: StandardMaterial3D           # vertex colours, one side
static var _cards: StandardMaterial3D           # vertex colours, both sides (leaves)
static var _flame: ShaderMaterial
static var _flame_card: ShaderMaterial
static var _fixture_flame_card: ShaderMaterial
static var _coal: ShaderMaterial

const FLAME_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, shadows_disabled;
uniform float height = 0.7;
varying float up;
varying float flick;

// Flicker 8 to 12 Hz: two beating sines per tongue plus slow tilt, so no two tongues pulse together.
void vertex() {
	up = clamp(VERTEX.y / height, 0.0, 1.0);
	float ph = float(INSTANCE_ID) * 1.7 + VERTEX.x * 3.0;
	flick = 0.5 + 0.5 * sin(TIME * 9.0 + ph) * sin(TIME * 11.3 + ph * 0.6 + 1.0);
	float sway = sin(TIME * 6.0 + VERTEX.y * 7.0 + ph) * 0.05 + sin(TIME * 11.0 + VERTEX.y * 3.0) * 0.025;
	VERTEX.x += sway * up;
	VERTEX.z += cos(TIME * 5.0 + VERTEX.y * 6.0 + ph) * 0.04 * up;
	VERTEX.y *= 0.85 + 0.3 * flick;
}

void fragment() {
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float soft = smoothstep(0.0, 0.85, facing);
	vec3 low = vec3(1.0, 0.3, 0.04);
	vec3 high = vec3(1.0, 0.8, 0.3);
	ALBEDO = mix(low, high, 1.0 - up) * (0.75 + 0.35 * flick);
	ALPHA = soft * (1.0 - up * up) * (0.6 + 0.25 * flick);
}
"""

# Campfire and hearth flames (Kathreen 3 Nov 2026): each tongue is three crossed upright cards and the flame is drawn by the shader, not by the geometry, so it reads as fire
# and not as orange cones. Two noise layers scroll upward and bend the tongue more toward the top; its width narrows to a ragged tip that breaks up into licks; a pale yellow
# core sits low and the edges run orange to deep red. Vertex colour red is a per-tongue seed, so no two tongues move together. Additive and unshaded like the cone flames.
const FLAME_CARD_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, shadows_disabled;
uniform float strength = 1.0;      // the lit fixtures (torch, chandelier, fireplace) draw dimmer so overlapping flames in a room do not clip to white
varying float seed;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	seed = COLOR.r * 31.0;
	float up = UV.y;
	VERTEX.x += sin(TIME * 4.3 + seed) * 0.025 * up;
	VERTEX.z += cos(TIME * 3.7 + seed * 1.3) * 0.025 * up;
}

void fragment() {
	float y = UV.y;                                   // 0 at the base, 1 at the top of the card
	float x = UV.x * 2.0 - 1.0;
	float n1 = noise(vec2(UV.x * 3.0 + seed, y * 2.4 - TIME * 2.3));
	float n2 = noise(vec2(UV.x * 7.0 - seed, y * 5.5 - TIME * 3.6));
	float n = n1 * 0.65 + n2 * 0.35;
	float dx = x + (n - 0.5) * 0.7 * y;                // the tongue bends and wavers more toward the top
	float width = 0.8 * pow(max(1.0 - y, 0.0), 0.6) * (0.7 + 0.6 * n);
	float body = smoothstep(width, width * 0.45, abs(dx));
	body *= smoothstep(0.0, 0.1, y);                   // soft where it rises from the coals
	body *= 1.0 - smoothstep(0.45 + 0.4 * n, 1.0, y);  // the tip breaks into licks
	float core = smoothstep(width * 0.55, 0.0, abs(dx)) * (1.0 - smoothstep(0.1, 0.6, y));
	// Kathleen's three stops (#180, QA pic-campfire-lit-real): a hot yellow root, a deep orange body, red-orange edges and tips; dark enough that overlapping tongues do not clip.
	vec3 col = mix(vec3(0.85, 0.2, 0.03), vec3(1.0, 0.42, 0.07), smoothstep(0.0, 0.8, body));
	col = mix(col, vec3(1.0, 0.68, 0.2), core * 0.85);
	ALBEDO = col * (0.5 + 0.45 * body) * strength;
	ALPHA = body * 0.9;
}
"""

# The flames of lit fixtures (torch, chandelier, fireplace): the same flicker, but saturated orange so the additive overlap of the cones does not clip to cream-white (Kathleen, 31 Oct).
const FIXTURE_FLAME_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, shadows_disabled;
uniform float height = 0.34;
varying float up;
varying float flick;

void vertex() {
	up = clamp(VERTEX.y / height, 0.0, 1.0);
	float ph = float(INSTANCE_ID) * 1.7 + VERTEX.x * 3.0 + VERTEX.z * 5.0;
	flick = 0.5 + 0.5 * sin(TIME * 9.0 + ph) * sin(TIME * 11.3 + ph * 0.6 + 1.0);
	float sway = sin(TIME * 6.0 + VERTEX.y * 7.0 + ph) * 0.05 + sin(TIME * 11.0 + VERTEX.y * 3.0) * 0.025;
	VERTEX.x += sway * up;
	VERTEX.z += cos(TIME * 5.0 + VERTEX.y * 6.0 + ph) * 0.04 * up;
	VERTEX.y *= 0.85 + 0.3 * flick;
}

void fragment() {
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float soft = smoothstep(0.0, 0.85, facing);
	vec3 low = vec3(1.0, 0.35, 0.04);
	vec3 high = vec3(1.0, 0.55, 0.1);
	ALBEDO = mix(low, high, 1.0 - up) * (0.3 + 0.12 * flick) * (1.0 - 0.5 * up);
	ALPHA = soft * (1.0 - up * up) * (0.6 + 0.2 * flick);
}
"""

# Coals glow brighter than the flame body and breathe slowly; vertex colours are not used.
const COAL_SHADER := """
shader_type spatial;
render_mode unshaded, shadows_disabled;

instance uniform float heat = 1.0;   // a smithy's coals (BuildingLook.forge_state): dim while idle, far brighter and yellower while it works

void fragment() {
	float t = TIME * 3.0 + NODE_POSITION_WORLD.x * 5.0;
	float pulse = 0.5 + 0.5 * sin(t) * sin(t * 0.7 + 1.3);
	float spot = 0.5 + 0.5 * sin(UV.x * 40.0 + t * 1.3) * sin(UV.y * 40.0 - t);
	vec3 deep = vec3(0.75, 0.16, 0.03);
	vec3 hot = vec3(1.0, 0.62, 0.2);
	float mixed = clamp(0.35 + 0.5 * pulse * spot + 0.3 * max(heat - 1.0, 0.0), 0.0, 1.0);
	ALBEDO = mix(deep, hot, mixed) * (1.5 + 0.7 * pulse) * heat;
}
"""


# --------------------------------------------------------------- shared materials

static func _solid_material() -> StandardMaterial3D:
	if _solid == null:
		_solid = StandardMaterial3D.new()
		_solid.vertex_color_use_as_albedo = true
		_solid.roughness = 1.0
	return _solid


static func _card_material() -> StandardMaterial3D:
	if _cards == null:
		_cards = StandardMaterial3D.new()
		_cards.vertex_color_use_as_albedo = true
		_cards.roughness = 1.0
		_cards.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _cards


static func _flame_material() -> ShaderMaterial:
	if _flame == null:
		var shader: Shader = preload("res://src/client/shader_pool.gd").shared(FLAME_SHADER)
		_flame = ShaderMaterial.new()
		_flame.shader = shader
	return _flame


static func _flame_card_material() -> ShaderMaterial:
	if _flame_card == null:
		var shader: Shader = preload("res://src/client/shader_pool.gd").shared(FLAME_CARD_SHADER)
		_flame_card = ShaderMaterial.new()
		_flame_card.shader = shader
	return _flame_card


static func _fixture_flame_card_material() -> ShaderMaterial:
	if _fixture_flame_card == null:
		_fixture_flame_card = ShaderMaterial.new()
		_fixture_flame_card.shader = _flame_card_material().shader
		_fixture_flame_card.set_shader_parameter("strength", 0.5)
	return _fixture_flame_card


static func _coal_material() -> ShaderMaterial:
	if _coal == null:
		var shader: Shader = preload("res://src/client/shader_pool.gd").shared(COAL_SHADER)
		_coal = ShaderMaterial.new()
		_coal.shader = shader
	return _coal


# --------------------------------------------------------------- mesh building blocks (SurfaceTool, vertex colours)

# One triangle facing away from `inside`; the winding is fixed here so a wrong order can not show a face inside out.
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color, inside: Vector3) -> void:
	var normal: Vector3 = (b - a).cross(c - a)

	if normal.length() < 0.000001:
		return

	normal = normal.normalized()

	if normal.dot((a + b + c) / 3.0 - inside) < 0.0:
		normal = -normal
		var swap: Vector3 = b
		b = c
		c = swap

	# Godot's front face is clockwise seen from outside: the order a, c, b is that when the counter-clockwise normal is `normal`.
	for p in [a, c, b]:
		st.set_color(color)
		st.set_normal(normal)
		st.add_vertex(p)


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, inside: Vector3) -> void:
	_tri(st, a, b, c, color, inside)
	_tri(st, a, c, d, color, inside)


# A double-sided card (a leaf, a flat piece) with the normal toward `up`.
static func _card(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, up: Vector3) -> void:
	for tri in [[a, b, c], [a, c, d]]:
		var normal: Vector3 = (tri[1] - tri[0]).cross(tri[2] - tri[0])

		if normal.length() < 0.000001:
			continue

		normal = normal.normalized()
		var flip: bool = normal.dot(up) < 0.0
		var order: Array = [tri[0], tri[1], tri[2]] if not flip else [tri[0], tri[2], tri[1]]
		var facing: Vector3 = -normal if flip else normal

		for p in [order[0], order[2], order[1]]:
			st.set_color(color)
			st.set_normal(facing)
			st.add_vertex(p)


static func _box(st: SurfaceTool, center: Vector3, size: Vector3, color: Color, yaw: float = 0.0) -> void:
	var h: Vector3 = size * 0.5
	var basis: Basis = Basis(Vector3.UP, yaw)
	var corners: Array = []

	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				corners.append(center + basis * Vector3(h.x * sx, h.y * sy, h.z * sz))

	# Indices: x then y then z, so corner n = 4 * ix + 2 * iy + iz.
	for face in [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]:
		_quad(st, corners[face[0]], corners[face[1]], corners[face[2]], corners[face[3]], color, center)


# A tapered prism from a to b (r0 at a, r1 at b), `sides` flat sides, a tip cap at b. Colours vary a little per side.
static func _tube(st: SurfaceTool, a: Vector3, b: Vector3, r0: float, r1: float, color: Color, sides: int = 6, rng: RandomNumberGenerator = null) -> void:
	var axis: Vector3 = b - a
	var length: float = axis.length()

	if length < 0.0001:
		return

	var dir: Vector3 = axis / length
	var u: Vector3 = dir.cross(Vector3.UP)

	if u.length() < 0.01:
		u = dir.cross(Vector3.RIGHT)

	u = u.normalized()
	var v: Vector3 = dir.cross(u).normalized()
	var mid: Vector3 = (a + b) * 0.5

	for k in range(sides):
		var t0: float = TAU * float(k) / float(sides)
		var t1: float = TAU * float(k + 1) / float(sides)
		var d0: Vector3 = u * cos(t0) + v * sin(t0)
		var d1: Vector3 = u * cos(t1) + v * sin(t1)
		var shade: float = 1.0 + (rng.randf_range(-0.12, 0.12) if rng != null else 0.0) + (0.06 if k % 2 == 0 else -0.06)
		var col: Color = Color(color.r * shade, color.g * shade, color.b * shade, 1.0)
		_quad(st, a + d0 * r0, a + d1 * r0, b + d1 * r1, b + d0 * r1, col, mid)
		_tri(st, b + d0 * r1, b + d1 * r1, b, col, mid)


# A rough lump (stone, root flare, coal): a squashed sphere with its vertices pushed in and out.
static func _blob(st: SurfaceTool, center: Vector3, radii: Vector3, color: Color, rng: RandomNumberGenerator, sides: int = 7, rings: int = 3, jitter: float = 0.18) -> void:
	var grid: Array = []

	for r in range(rings + 1):
		var phi: float = PI * float(r) / float(rings)
		var row: Array = []

		for k in range(sides):
			var theta: float = TAU * float(k) / float(sides)
			var push: float = 1.0 + rng.randf_range(-jitter, jitter) if r != 0 and r != rings else 1.0
			row.append(center + Vector3(sin(phi) * cos(theta) * radii.x, cos(phi) * radii.y, sin(phi) * sin(theta) * radii.z) * push)

		grid.append(row)

	for r in range(rings):
		for k in range(sides):
			var k2: int = (k + 1) % sides
			var shade: float = 1.0 + rng.randf_range(-0.1, 0.1)
			var col: Color = Color(color.r * shade, color.g * shade, color.b * shade, 1.0)

			if r == 0:
				_tri(st, grid[0][0], grid[1][k], grid[1][k2], col, center)
			elif r == rings - 1:
				_tri(st, grid[r][k], grid[rings][0], grid[r][k2], col, center)
			else:
				_quad(st, grid[r][k], grid[r + 1][k], grid[r + 1][k2], grid[r][k2], col, center)


static func _finish(st: SurfaceTool, material: Material) -> ArrayMesh:
	var mesh: ArrayMesh = st.commit()
	mesh.surface_set_material(0, material)
	return mesh


static func _instance(mesh: Mesh) -> MeshInstance3D:
	var node: MeshInstance3D = MeshInstance3D.new()
	node.mesh = mesh
	return node


static func _tone(color: Color, rng: RandomNumberGenerator, amount: float) -> Color:
	var s: float = 1.0 + rng.randf_range(-amount, amount)
	return Color(color.r * s, color.g * s, color.b * s, 1.0)


# --------------------------------------------------------------- the lean-to

# Three turns of plant-fibre twine round a pole at `at`, the pole running along `axis`: thin short rings a little wider than the pole.
static func _lash(st: SurfaceTool, at: Vector3, axis: Vector3, radius: float, color: Color, rng: RandomNumberGenerator) -> void:
	for k in range(3):
		var off: Vector3 = axis.normalized() * (0.03 * float(k) - 0.03)
		_tube(st, at + off, at + off + axis.normalized() * 0.022, radius + 0.014, radius + 0.014, _tone(color, rng, 0.1), 5, rng)


static func _leanto_wood() -> ArrayMesh:
	if _cache.has("leanto_wood"):
		return _cache["leanto_wood"]

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 11
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# A stick lean-to as in Dave's reference photo (art/references/leanto_reference_dave_2026-10-31.jpg; 2026-10-31): NO back wall and NO side walls. Two tall forked uprights at the front (2.0 m) carry a ridge
	# pole lashed with twine at 1.9 m; many round sticks (3 to 5 cm) lean on it side by side and slope back down to the GROUND at the back (z -1.2), so the roof is also the walls; the ends are closed by a few
	# sticks leaning from the uprights to the ground. Under it is a low triangle: tall at the front, crawl height (0.4 to 0.9 m) over the back half. Cut stick ends stand out pale above the ridge. Thin flexible
	# wattle rods are woven across the leaning sticks, and leaf thatch lies on top (the leaf mesh). Footprint 2.6 x 2.4 m. Refs: bushcraft lean-to guides (https://instructables.com/Lean-To-Shelter,
	# https://yonderjournal.com/guide/standard-lean/, https://www.advnture.com/how-to/build-a-natural-shelter).
	var lashing: Color = Color(0.82, 0.5, 0.2)      # orange-brown twine as in the photo, more visible than plain fibre
	var ridge_y: float = 1.5      # references 2 and 3 (art/references/leanto_reference_dave_2_stick_shelter.jpg, _3_wikihow_sleeper.jpg): ridge 1.2 to 1.6 m, roof steeper (about 57 degrees)
	var ridge_z: float = LEANTO_RIDGE_Z      # Dave 2026-10-31: a longer, flatter roof, about 35 degrees: 1.5 m up over 2.1 m of run, ground at the back 2.1 m behind the ridge
	var back_z: float = LEANTO_BACK_Z      # where the roof sticks meet the ground

	for x in [-1.25, 1.25]:   # forked uprights
		_tube(st, Vector3(x, 0.0, ridge_z + 0.05), Vector3(x * 0.99, 1.68, ridge_z), 0.05, 0.04, WOOD, 6, rng)
		_tube(st, Vector3(x * 0.99, 1.5, ridge_z), Vector3(x * 0.99 + signf(x) * 0.13, 1.76, ridge_z + 0.03), 0.025, 0.02, WOOD, 5, rng)
		_lash(st, Vector3(x * 0.99, ridge_y, ridge_z), Vector3(1.0, 0.0, 0.0), 0.055, lashing, rng)

	# The ridge pole, lashed across the uprights.
	_tube(st, Vector3(-1.5, ridge_y + 0.02, ridge_z), Vector3(1.5, ridge_y - 0.01, ridge_z), 0.045, 0.04, WOOD_PALE, 6, rng)

	# The roof sticks: side by side from the ridge down to the ground at the back, each a little off true; a pale cut stub stands above the ridge.
	for n in range(32):
		var x: float = -1.28 + 2.56 * float(n) / 31.0 + rng.randf_range(-0.012, 0.012)
		var top: Vector3 = Vector3(x, ridge_y + 0.02, ridge_z - 0.03)
		var foot: Vector3 = Vector3(x + rng.randf_range(-0.05, 0.05), 0.0, back_z + rng.randf_range(-0.05, 0.05))
		var dir: Vector3 = (top - foot).normalized()
		var r: float = rng.randf_range(0.017, 0.026)
		_tube(st, foot, top, r, r * 0.85, _tone(WOOD, rng, 0.2), 4, rng)
		_tube(st, top, top + dir * rng.randf_range(0.1, 0.3), r * 0.85, r * 0.8, WOOD_PALE, 4, rng)      # the cut end above the ridge

	# The ends: a few sticks leaning from each upright's top down to the ground, closing the end triangles (they lean outward slightly).
	for sx in [-1.0, 1.0]:
		for n in range(8):
			var u: float = float(n) / 7.0
			var top: Vector3 = Vector3(sx * 1.27, lerpf(1.45, 0.6, u), lerpf(ridge_z, ridge_z - 1.3, u))
			var foot: Vector3 = Vector3(sx * (1.36 + 0.03 * float(n % 2) + rng.randf_range(0.0, 0.05)), 0.0, lerpf(ridge_z + 0.3, back_z + 0.05, u))
			_tube(st, foot, top, 0.022, 0.018, _tone(WOOD_DARK, rng, 0.15), 4, rng)

	# Wattle: thin flexible rods woven across the roof sticks in four courses, wavy (in and out of the sticks), tied with twine at the ends.
	for course in range(5):
		var t: float = 0.15 + 0.17 * float(course)
		var y: float = lerpf(0.05, ridge_y - 0.05, t)
		var z: float = lerpf(back_z, ridge_z - 0.04, t)
		var mid_x: float = rng.randf_range(-0.4, 0.4)
		_tube(st, Vector3(-1.32, y, z), Vector3(mid_x, y + 0.025, z + 0.015), 0.011, 0.01, WOOD_PALE, 4, rng)
		_tube(st, Vector3(mid_x, y + 0.025, z + 0.015), Vector3(1.32, y - 0.01, z), 0.01, 0.009, WOOD_PALE, 4, rng)
		_lash(st, Vector3(-1.28, y, z), Vector3(1.0, 0.0, 0.0), 0.03, lashing, rng)
		_lash(st, Vector3(1.28, y, z), Vector3(1.0, 0.0, 0.0), 0.03, lashing, rng)

	return _finish_cached("leanto_wood", st, _solid_material())


static func _leanto_leaves() -> ArrayMesh:
	if _cache.has("leanto_leaves"):
		return _cache["leanto_leaves"]

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 12
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var greens: Array = [Color(0.20, 0.33, 0.13), Color(0.28, 0.38, 0.14), Color(0.36, 0.40, 0.15), Color(0.42, 0.33, 0.14), Color(0.25, 0.30, 0.12)]
	# The roof plane runs from the low back (y 0.97, z -1.05) to the high front (y 2.02, z 0.9): rows of overlapping leafy
	# cards, each row a little farther down the slope than the one above, tilted so the lower edge sticks out like shingles.
	var back: Vector3 = Vector3(0.0, 0.07, LEANTO_BACK_Z + 0.02)
	var front: Vector3 = Vector3(0.0, 1.48, LEANTO_RIDGE_Z - 0.02)
	var slope: Vector3 = (front - back)
	var run: Vector3 = slope.normalized()
	var across: Vector3 = Vector3.RIGHT
	var normal: Vector3 = across.cross(run).normalized()

	if normal.y < 0.0:
		normal = -normal

	var rows: int = 14

	for layer in range(1):   # one layer now (the sticks show through; it was two) of leaf shingles: the under layer darker and offset, so the roof has depth and no flat paper look (guide: lean-to roof)
		for row in range(rows):
			var t: float = float(row) / float(rows - 1) * 0.9      # no thatch on the top tenth: the ridge pole and the cut stick ends stay bare
			var centre: Vector3 = back + slope * t
			var cols: int = 16

			for col in range(cols):
				var x: float = -1.36 + 2.72 * (float(col) + 0.5 * float((row + layer) % 2)) / float(cols - 1) + rng.randf_range(-0.05, 0.05)
				var size: float = rng.randf_range(0.3, 0.46)
				var lift: float = (0.03 if layer == 0 else 0.0) + 0.02 * float(row % 2) + rng.randf_range(0.0, 0.05) + 0.015 * float(layer == 0)
				var c: Vector3 = centre + across * x + normal * lift - run * 0.03 * float(layer)
				var half_w: Vector3 = across * size * 0.5
				var half_l: Vector3 = run * size * 0.62
				var droop: Vector3 = -normal * rng.randf_range(0.05, 0.14)
				var col_leaf: Color = _tone(greens[rng.randi() % greens.size()], rng, 0.12)

				if layer == 1:
					col_leaf = col_leaf.darkened(0.25)

				# a leaf shape: wide at the top edge, narrowing to a point below, the point dipping away from the roof like a shingle
				_card(st, c - half_w * 0.9 - half_l, c + half_w * 0.9 - half_l, c + half_w * 0.12 + half_l + droop, c - half_w * 0.12 + half_l + droop, col_leaf, normal)

	# The floor: a spread of boughs and dry leaves on the ground under the roof.
	for n in range(40):   # leaf litter all round, as on the forest floor in the photos
		var p: Vector3 = Vector3(rng.randf_range(-1.35, 1.35), 0.02 + 0.004 * float(n % 3), rng.randf_range(-1.6, 1.5))
		var yaw: float = rng.randf() * TAU
		var d: Vector3 = Vector3(cos(yaw), 0.0, sin(yaw)) * 0.17
		var e: Vector3 = Vector3(-d.z, 0.0, d.x) * 0.6
		_card(st, p - d - e, p + d - e, p + d + e, p - d + e, _tone(Color(0.46, 0.34, 0.15), rng, 0.2), Vector3.UP)

	return _finish_cached("leanto_leaves", st, _card_material())


static func _finish_cached(name: String, st: SurfaceTool, material: Material) -> ArrayMesh:
	var mesh: ArrayMesh = _finish(st, material)
	_cache[name] = mesh
	return mesh


static func leanto() -> Node3D:
	var root: Node3D = Node3D.new()
	var model: Node3D = Node3D.new()                     # the meshes are built at the old 2.6 m size and drawn LEANTO_SCALE larger
	model.name = "Model"
	model.scale = Vector3.ONE * LEANTO_SCALE
	model.add_child(_instance(_leanto_wood()))
	model.add_child(_instance(_leanto_leaves()))
	root.add_child(model)
	root.add_child(_leanto_roof_body())
	return root


# The lean-to's solid part for the player: only the sloped roof, a thin slab from the ground at the back up to the ridge (about 35 degrees), so the space under it can be walked and crawled into.
# Dave 3 Nov (via Fitness): much bigger, so you can walk in and lie down. Everything is drawn LEANTO_SCALE (1.6) times the old model: ridge 2.4 m (stand up under the front 0.7 m),
# roof sticks reach the ground 3.36 m behind the ridge (lie down full length under it with at least 0.5 m over you), 4.16 m wide. Footprint 4.16 x 5.44 m (half 2.08 x 2.72),
# the open front strip z 0.64 to 2.72; structures.json carries the same numbers for the server's cover box. The LEANTO_* constants below are the model's own (unscaled) units.
const LEANTO_SCALE := 1.6
const LEANTO_BACK_Z := -1.7
const LEANTO_RIDGE_Z := 0.4
const LEANTO_RIDGE_Y := 1.5
const LEANTO_WIDTH := 2.6


# The roof height over a point z metres in front of the lean-to's centre (world size, scaled); 0 behind the back and in the open front strip.
static func leanto_roof_height(z: float) -> float:
	var back: float = LEANTO_BACK_Z * LEANTO_SCALE
	var ridge: float = LEANTO_RIDGE_Z * LEANTO_SCALE

	if z < back or z > ridge:
		return 0.0

	return LEANTO_RIDGE_Y * LEANTO_SCALE * (z - back) / (ridge - back)


static func _leanto_roof_body() -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.set_meta("placed_structure", true)   # a roof you stand under is not ground over your head (the elevation ruler skips it)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var slab: BoxShape3D = BoxShape3D.new()
	var run: float = (LEANTO_RIDGE_Z - LEANTO_BACK_Z) * LEANTO_SCALE
	var rise: float = LEANTO_RIDGE_Y * LEANTO_SCALE
	slab.size = Vector3(LEANTO_WIDTH * LEANTO_SCALE, 0.08, Vector2(run, rise).length())
	shape.shape = slab
	shape.position = Vector3(0.0, rise * 0.5, (LEANTO_BACK_Z + LEANTO_RIDGE_Z) * 0.5 * LEANTO_SCALE)
	shape.rotation = Vector3(-atan2(rise, run), 0.0, 0.0)
	body.add_child(shape)
	return body


# --------------------------------------------------------------- the chopping block

static func _block_mesh() -> ArrayMesh:
	if _cache.has("block"):
		return _cache["block"]

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 21
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides: int = 14
	var bark: Color = Color(0.29, 0.21, 0.14)
	var rings: Array = []    # y, radius jitter table per ring
	var heights: Array = [0.0, 0.18, 0.38, 0.55]
	var radii: Array = [0.36, 0.32, 0.31, 0.3]

	for r in range(heights.size()):
		var row: Array = []

		for k in range(sides):
			var theta: float = TAU * float(k) / float(sides)
			var wobble: float = 1.0 + 0.07 * sin(theta * 3.0 + float(r)) + rng.randf_range(-0.04, 0.04)
			row.append(Vector3(cos(theta), 0.0, sin(theta)) * float(radii[r]) * wobble + Vector3(0.0, float(heights[r]), 0.0))

		rings.append(row)

	var inside: Vector3 = Vector3(0.0, 0.3, 0.0)

	for r in range(heights.size() - 1):
		for k in range(sides):
			var k2: int = (k + 1) % sides
			var shade: float = 1.0 + (0.18 if (k % 3 == 0) else -0.1) + rng.randf_range(-0.06, 0.06)
			var col: Color = Color(bark.r * shade, bark.g * shade, bark.b * shade, 1.0)
			_quad(st, rings[r][k], rings[r][k2], rings[r + 1][k2], rings[r + 1][k], col, inside)

	# The cut top: bands of pale and darker wood in rings round a dark heart, each band a ring of quads.
	var top_y: float = 0.55
	var band_r: Array = [0.0, 0.07, 0.15, 0.22, 0.3]
	var band_col: Array = [Color(0.36, 0.22, 0.12), Color(0.66, 0.5, 0.32), Color(0.56, 0.41, 0.25), Color(0.68, 0.53, 0.34), Color(0.5, 0.36, 0.22)]

	for b in range(band_r.size() - 1):
		for k in range(sides):
			var t0: float = TAU * float(k) / float(sides)
			var t1: float = TAU * float(k + 1) / float(sides)
			var tilt: float = 0.012 * sin(t0 * 2.0)
			var inner0: Vector3 = Vector3(cos(t0), 0.0, sin(t0)) * float(band_r[b]) + Vector3(0.0, top_y + tilt, 0.0)
			var inner1: Vector3 = Vector3(cos(t1), 0.0, sin(t1)) * float(band_r[b]) + Vector3(0.0, top_y + tilt, 0.0)
			var outer0: Vector3 = Vector3(cos(t0), 0.0, sin(t0)) * float(band_r[b + 1]) + Vector3(0.0, top_y + tilt, 0.0)
			var outer1: Vector3 = Vector3(cos(t1), 0.0, sin(t1)) * float(band_r[b + 1]) + Vector3(0.0, top_y + tilt, 0.0)

			if b == 0:
				_tri(st, inner0, outer1, outer0, band_col[b], Vector3(0.0, 0.0, 0.0))
			else:
				_quad(st, inner0, inner1, outer1, outer0, band_col[b], Vector3(0.0, 0.0, 0.0))

	# The axe cut: a dark slot across the top, a little off centre and turned.
	_box(st, Vector3(0.04, top_y + 0.012, 0.0), Vector3(0.44, 0.03, 0.035), Color(0.18, 0.11, 0.06), 0.5)

	# Root flares at the foot and a few chips lying beside it.
	for n in range(3):
		var a: float = TAU * (float(n) / 3.0) + 0.4
		_blob(st, Vector3(cos(a) * 0.36, 0.05, sin(a) * 0.36), Vector3(0.14, 0.09, 0.1), bark, rng, 6, 3, 0.15)

	for n in range(4):
		var a2: float = 0.9 + 1.2 * float(n)
		var p: Vector3 = Vector3(cos(a2) * (0.5 + 0.08 * float(n)), 0.015, sin(a2) * (0.5 + 0.08 * float(n)))
		_box(st, p, Vector3(0.09, 0.02, 0.035), WOOD_PALE, a2)

	return _finish_cached("block", st, _solid_material())


# The block's mesh for the carried and dropped item (Dave 2026-10-22: the chopping block item looks exactly like the placed one).
static func block_mesh() -> ArrayMesh:
	return _block_mesh()


static func block() -> Node3D:
	var root: Node3D = Node3D.new()
	root.add_child(_instance(_block_mesh()))
	return root


# --------------------------------------------------------------- the woven chest

static func _chest_mesh() -> ArrayMesh:
	if _cache.has("chest"):
		return _cache["chest"]

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 31
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w: float = 0.9
	var h: float = 0.55
	var d: float = 0.55

	# The body: rows of woven bands, each a flat box a little wider than the row below on alternate rows, so the sides read
	# as weaving. Eight rows.
	var rows: int = 11
	var row_h: float = h / float(rows)

	for r in range(rows):
		var out: float = 0.012 if r % 2 == 0 else 0.0
		var col: Color = WICKER if r % 2 == 0 else WICKER_DARK
		_box(st, Vector3(0.0, row_h * (float(r) + 0.5), 0.0), Vector3(w + out * 2.0, row_h * 0.96, d + out * 2.0), _tone(col, rng, 0.05))

	# Vertical stakes at the corners and every third of the long sides: dark rods standing proud of the weave.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_tube(st, Vector3(sx * w * 0.5, 0.0, sz * d * 0.5), Vector3(sx * w * 0.5, h + 0.03, sz * d * 0.5), 0.032, 0.028, WOOD_DARK, 5, rng)

	for x in [-0.15, 0.15]:
		for sz in [-1.0, 1.0]:
			_tube(st, Vector3(x, 0.0, sz * (d * 0.5 + 0.01)), Vector3(x, h, sz * (d * 0.5 + 0.01)), 0.02, 0.02, WOOD, 4, rng)

	# The rim: a rod round the top edge.
	for sz in [-1.0, 1.0]:
		_tube(st, Vector3(-w * 0.5, h + 0.015, sz * d * 0.5), Vector3(w * 0.5, h + 0.015, sz * d * 0.5), 0.026, 0.026, WOOD_DARK, 5, rng)

	for sx in [-1.0, 1.0]:
		_tube(st, Vector3(sx * w * 0.5, h + 0.015, -d * 0.5), Vector3(sx * w * 0.5, h + 0.015, d * 0.5), 0.026, 0.026, WOOD_DARK, 5, rng)

	# The lid: a flat domed basket top (a squashed lump) with two straps over it and a knot of twine in front.
	_blob(st, Vector3(0.0, h + 0.03, 0.0), Vector3(w * 0.52, 0.12, d * 0.56), WICKER, rng, 10, 3, 0.04)

	for x in [-0.28, 0.28]:
		_box(st, Vector3(x, h + 0.1, 0.0), Vector3(0.05, 0.03, d * 1.08), WOOD_DARK)

	_blob(st, Vector3(0.0, h * 0.72, d * 0.5 + 0.03), Vector3(0.05, 0.05, 0.03), WOOD_PALE, rng, 6, 3, 0.1)
	return _finish_cached("chest", st, _solid_material())


static func chest() -> Node3D:
	var root: Node3D = Node3D.new()
	root.add_child(_instance(_chest_mesh()))
	return root


# --------------------------------------------------------------- the campfire

# What a laid (ready-to-light) fire is built of, by tier (Dave's spec): a bed of plant fibre inside the ring, thin twigs criss-crossed over it in layers,
# bigger sticks leaned together in a teepee over that, and for the bonfire a stack of logs under the teepee. [fibre strands, twig layers, twigs per layer,
# teepee sticks, teepee stick radius, teepee height, logs]
const FIRE_LAID := {
	1: [9, 1, 7, 4, 0.03, 0.5, 0],
	2: [16, 2, 9, 6, 0.04, 0.62, 0],
	3: [22, 2, 11, 7, 0.055, 0.72, 4],
}
const FIBRE := Color(0.76, 0.68, 0.44)
const FIBRE_DARK := Color(0.6, 0.52, 0.33)


static func _fire_base(loaded: bool, tier: int = 2) -> ArrayMesh:
	tier = clampi(tier, 1, 3)
	var key: String = "fire_loaded_%d" % tier if loaded else "fire_base"

	if _cache.has(key):
		return _cache[key]

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 41
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# A ring of eight rough stones, no two alike, and a scorched patch of ground inside it.
	for n in range(8):
		var a: float = TAU * float(n) / 8.0 + rng.randf_range(-0.12, 0.12)
		var rad: float = rng.randf_range(0.4, 0.46)
		var size: float = rng.randf_range(0.1, 0.16)
		_blob(st, Vector3(cos(a) * rad, size * 0.45, sin(a) * rad), Vector3(size * 1.1, size * 0.8, size), _tone(STONE, rng, 0.14), rng, 7, 3, 0.2)

	var ash: Color = Color(0.07, 0.065, 0.06)

	for k in range(10):
		var t0: float = TAU * float(k) / 10.0
		var t1: float = TAU * float(k + 1) / 10.0
		_tri(st, Vector3(0.0, 0.012, 0.0), Vector3(cos(t1), 0.0, sin(t1)) * 0.36 + Vector3(0.0, 0.012, 0.0), Vector3(cos(t0), 0.0, sin(t0)) * 0.36 + Vector3(0.0, 0.012, 0.0), ash, Vector3(0.0, -1.0, 0.0))

	if loaded:
		var laid: Array = FIRE_LAID[tier]
		# 1. A bed of plant fibre inside the ring: a pale tan patch with loose strands lying across it every way.
		for k in range(10):
			var t0: float = TAU * float(k) / 10.0
			var t1: float = TAU * float(k + 1) / 10.0
			_tri(st, Vector3(0.0, 0.03, 0.0), Vector3(cos(t1), 0.0, sin(t1)) * 0.33 + Vector3(0.0, 0.03, 0.0), Vector3(cos(t0), 0.0, sin(t0)) * 0.33 + Vector3(0.0, 0.03, 0.0), _tone(FIBRE, rng, 0.08), Vector3(0.0, -1.0, 0.0))

		for n in range(int(laid[0])):
			var af: float = rng.randf() * TAU
			var from: Vector3 = Vector3(cos(af) * rng.randf_range(0.02, 0.22), 0.045 + rng.randf_range(0.0, 0.03), sin(af) * rng.randf_range(0.02, 0.22))
			var heading: float = rng.randf() * TAU
			_tube(st, from, from + Vector3(cos(heading) * 0.2, rng.randf_range(0.0, 0.04), sin(heading) * 0.2), 0.009, 0.005, _tone(FIBRE if n % 2 == 0 else FIBRE_DARK, rng, 0.1), 4, rng)

		# 2. Thin sticks criss-crossed over the fibre, in layers, each layer turned against the one below.
		for layer in range(int(laid[1])):
			for n in range(int(laid[2])):
				var ang: float = TAU * float(n) / float(laid[2]) + float(layer) * 0.5 + rng.randf_range(-0.15, 0.15)
				var offset: float = rng.randf_range(-0.12, 0.12)
				var dir: Vector3 = Vector3(cos(ang), 0.0, sin(ang))
				var side: Vector3 = Vector3(-dir.z, 0.0, dir.x) * offset
				var y: float = 0.07 + 0.035 * float(layer) + rng.randf_range(0.0, 0.015)
				_tube(st, dir * -0.27 + side + Vector3(0.0, y, 0.0), dir * 0.27 + side + Vector3(0.0, y + rng.randf_range(-0.01, 0.03), 0.0), 0.011, 0.008, _tone(WOOD, rng, 0.14), 4, rng)

		# 3. The bonfire only: four logs laid as a square stack under the sticks.
		if int(laid[6]) > 0:
			for n in range(2):
				var o: float = (float(n) - 0.5) * 0.36
				_tube(st, Vector3(-0.32, 0.1, o), Vector3(0.32, 0.1, o), 0.055, 0.05, _tone(WOOD, rng, 0.12), 6, rng)
				_tube(st, Vector3(o, 0.2, -0.32), Vector3(o, 0.2, 0.32), 0.055, 0.05, _tone(WOOD, rng, 0.12), 6, rng)

		# 4. Bigger sticks leaned together in a teepee, meeting near the top.
		for n in range(int(laid[3])):
			var a2: float = TAU * float(n) / float(laid[3]) + rng.randf_range(-0.1, 0.1)
			var foot: Vector3 = Vector3(cos(a2) * 0.3, 0.05, sin(a2) * 0.3)
			var top: Vector3 = Vector3(cos(a2) * 0.04, float(laid[5]) + rng.randf_range(-0.05, 0.04), sin(a2) * 0.04)
			_tube(st, foot, top, float(laid[4]), float(laid[4]) * 0.6, _tone(WOOD_PALE, rng, 0.14), 5, rng)
	else:
		# Burnt logs: three thick pieces laid across each other in the ring, charred black with a brown end.
		for n in range(3):
			var a4: float = 0.5 + TAU * float(n) / 3.0
			var dir: Vector3 = Vector3(cos(a4), 0.0, sin(a4))
			_tube(st, dir * -0.3 + Vector3(0.0, 0.07, 0.0), dir * 0.32 + Vector3(0.0, 0.11, 0.0), 0.065, 0.055, _tone(CHAR, rng, 0.2), 6, rng)

	return _finish_cached(key, st, _solid_material())


# Fire tiers (Sal_fire_tiers.md; Dave 24 Oct): 1 survival fire (sticks), 2 campfire (firewood, today's look), 3 bonfire (logs).
# Each tier is its own tongue list: [base, height, radius, lean]; tier 2 is exactly the old three tongues.
const FLAME_TONGUES := {
	1: [[Vector3(0.0, 0.05, 0.0), 0.34, 0.1, 0.0], [Vector3(0.06, 0.05, 0.04), 0.24, 0.07, 0.4]],
	2: [[Vector3(0.0, 0.07, 0.0), 0.72, 0.17, 0.0], [Vector3(0.1, 0.07, 0.07), 0.5, 0.12, 0.4], [Vector3(-0.09, 0.07, -0.05), 0.42, 0.11, 2.2]],
	3: [[Vector3(0.0, 0.1, 0.0), 1.4, 0.34, 0.0], [Vector3(0.2, 0.1, 0.12), 1.0, 0.24, 0.4], [Vector3(-0.18, 0.1, -0.1), 0.95, 0.22, 2.2],
		[Vector3(0.06, 0.1, -0.22), 0.75, 0.18, 3.6], [Vector3(-0.22, 0.1, 0.16), 0.66, 0.16, 5.0]],
}
# Light range and energy by tier (Dave 1 Nov): each step up is twice the radius and twice the brightness; flames about twice as tall; the bonfire's light is warmer.
# Short range with a real falloff (omni_attenuation 2 = inverse-square style), centred on the flame; the nearest-lights pass flickers it a few percent around meta base_energy (Dave 31 Oct).
# [range m, energy, omni_attenuation]. The large fire (tier 3) is the exception, held to Dave's BUG-002 rule: its output is at least 4 times the held torch's (not 4 times the radius).
# Godot's omni gives energy x (1 - (d/range)^4)^2 / d^attenuation, and the torch is 2 (+-0.4) at range 12 with attenuation 1 (FlameRules.TORCH_*), so a bonfire at 14 m / energy 4 / attenuation 2 was dimmer than the torch beyond about 2 m.
# The large fire is 20 m, energy 18, attenuation 1.5: a softer core and a longer tail than the inverse square, still dark past its reach. test_fire_light_vs_torch.gd holds it to 4x by source, emitted flux and light on the ground, against the torch's mean and its flicker peak (ledger BUGLIST-001 BUG-002).
# Smoke, sparks and flames are unchanged (TEST-011). No shadows on any fire light: a shadow-casting omni is six shadow passes, too dear at three fires on a GTX 1050.
# QA #62 (7 Dec 2026): a held torch (18 m, energy 2, falloff 1) lit more ground than a campfire (7 m, energy 2, falloff 2). The doubling now starts
# at the torch: the small fire matches it, the campfire doubles it and the large fire doubles that reach (40 m), energy kept for BUG-002.
const FIRE_LIGHT := {1: [10.0, 2.0, 1.5], 2: [20.0, 4.0, 1.5], 3: [40.0, 36.0, 1.5]}   # large fire energy 18 -> 36 (18 Nov 2026, provisional TS-15) so it stays 4x the longer-reaching held torch (BUG-002 rule)
const FIRE_LIGHT_COLOR := {1: Color(1.0, 0.64, 0.34), 2: Color(1.0, 0.62, 0.3), 3: Color(1.0, 0.54, 0.2)}
const LIGHT_FALLOFF := 2.0
const FIRE_HALO_SCALE := {1: 1.0, 2: 1.2, 3: 1.5}   # the fog halo round a fire, as a share of a torch's (firelight_weather_design.md)
# The coal bed scales with the fire: small for a few sticks, wide for logs (the stones: stone_ring).
const FIRE_RING_SCALE := {1: 0.6, 2: 1.0, 3: 1.3}


# The stones never move in: a small fire burns inside the full ring (QA #141: a lit small fire drew a smaller ring than the unlit campfire).
# Only the coals shrink with it; a bonfire's ring still grows.
static func stone_ring(tier: int) -> float:
	return maxf(1.0, float(FIRE_RING_SCALE[clampi(tier, 1, 3)]))


static func _flames(tier: int = 2) -> ArrayMesh:
	var cache_key: String = "flames" if tier == 2 else "flames_%d" % tier

	if _cache.has(cache_key):
		return _cache[cache_key]

	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Tongues of different height and lean: tapered cones, drawn unshaded with the shared flame shader.
	for tongue in FLAME_TONGUES[tier]:
		var base: Vector3 = tongue[0]
		var height: float = float(tongue[1])
		var radius: float = float(tongue[2])
		var lean: float = float(tongue[3])
		var sides: int = 7

		for k in range(sides):
			var t0: float = TAU * float(k) / float(sides)
			var t1: float = TAU * float(k + 1) / float(sides)
			var tip: Vector3 = base + Vector3(cos(lean) * 0.05, height, sin(lean) * 0.05)
			var a: Vector3 = base + Vector3(cos(t0), 0.0, sin(t0)) * radius
			var b: Vector3 = base + Vector3(cos(t1), 0.0, sin(t1)) * radius
			var mid: Vector3 = base + Vector3(0.0, height * 0.3, 0.0)
			_tri(st, a, b, tip, Color.WHITE, mid)

	return _finish_cached(cache_key, st, _flame_material())


const FLAME_CARD_TALL := 1.25   # a card's height over its tongue's (FLAME_TONGUES)


# The campfire and hearth flames of a tier (FLAME_TONGUES): three crossed cards a tongue, drawn by FLAME_CARD_SHADER. The card is a little taller and wider than the old cone
# so the ragged tip and the licks have room. The lit fixtures use them too, dimmer (strength 0.5).
static func _flame_cards(tier: int = 2) -> ArrayMesh:
	var cache_key: String = "flame_cards_%d" % tier

	if _cache.has(cache_key):
		return _cache[cache_key]

	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n: int = 0

	for tongue in FLAME_TONGUES[tier]:
		var base: Vector3 = tongue[0]
		var height: float = float(tongue[1]) * FLAME_CARD_TALL
		var half: float = float(tongue[2]) * 1.3
		var lean: float = float(tongue[3])
		var tip_shift: Vector3 = Vector3(cos(lean), 0.0, sin(lean)) * 0.05
		var seed: Color = Color(fposmod(float(n) * 0.37 + 0.11, 1.0), 1.0, 1.0)
		n += 1

		for c in range(3):
			var yaw: float = lean + PI * float(c) / 3.0
			var side: Vector3 = Vector3(cos(yaw), 0.0, sin(yaw)) * half
			var normal: Vector3 = Vector3(-sin(yaw), 0.0, cos(yaw))
			var corners: Array = [[base - side, Vector2(0.0, 0.0)], [base + side, Vector2(1.0, 0.0)], [base + side + Vector3(0.0, height, 0.0) + tip_shift, Vector2(1.0, 1.0)], [base - side + Vector3(0.0, height, 0.0) + tip_shift, Vector2(0.0, 1.0)]]

			for k in [0, 1, 2, 0, 2, 3]:
				st.set_color(seed)
				st.set_normal(normal)
				st.set_uv(corners[k][1])
				st.add_vertex(corners[k][0])

	return _finish_cached(cache_key, st, _flame_card_material())


static func _coals() -> ArrayMesh:
	if _cache.has("coals"):
		return _cache["coals"]

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 42
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for n in range(6):
		var a: float = TAU * float(n) / 6.0 + 0.3
		_blob(st, Vector3(cos(a) * 0.14, 0.05, sin(a) * 0.14), Vector3(0.06, 0.04, 0.06), Color.WHITE, rng, 6, 2, 0.15)

	return _finish_cached("coals", st, _coal_material())


# The fire ring as inventory_view.gd had it, with the same "Light" child when lit (kept off until the nearest few are chosen).
# A burnt-out fire's glowing coals (world state 76, docs/design/fire_coals_design.md): the cold ring, the coal bed and a dim red light about 1 m
# across, no flame. A stand-in until Kathleen's look; `glow` 1 fresh .. 0 at the end dims it. The light is marked "ember" so it is not taken
# for a fire's light (fire_light_near).
const COALS_LIGHT_COLOR := Color(1.0, 0.32, 0.12)
const COALS_LIGHT_M := 1.2
const COALS_LIGHT_ENERGY := 0.6


static func coals_fire(glow: float) -> Node3D:
	var root: Node3D = fire(false, false, 2)
	var ring: float = float(FIRE_RING_SCALE[2])
	var coals: MeshInstance3D = _instance(_coals())
	coals.scale = Vector3(ring, 1.0, ring)
	root.add_child(coals)
	var wisp: GPUParticles3D = _campfire_smoke(COALS_TIER)   # glowing coals give a thin wisp, not a fire's plume (Dave 10 Nov 2026)
	wisp.position = Vector3(0.0, 0.15, 0.0)
	root.add_child(wisp)
	var light: OmniLight3D = OmniLight3D.new()
	light.name = "Light"
	light.light_color = COALS_LIGHT_COLOR
	light.omni_range = COALS_LIGHT_M
	light.omni_attenuation = LIGHT_FALLOFF
	light.shadow_enabled = false
	light.position = Vector3(0.0, 0.25, 0.0)
	light.visible = false
	light.set_meta("ember", true)
	coals_glow(light, glow)
	FireWeather.fog_light(light)   # its share in the volumetric fog follows the fog (no orange haze on a clear night)
	root.add_child(light)
	return root


# A burning fire's light, flickering with its flame (BUG-002): the same two beating sines the flame cards pulse on (about 9 and 11 Hz in FLAME_SHADER), so the light and the tongues move together,
# and a slow lean as the fire settles. Returns the share of base_energy, 1 +- 0.15 at most and 1 on average. `phase` keeps two fires from pulsing together.
const FLICKER_FAST := 0.09
const FLICKER_SLOW := 0.06


static func flame_flicker(t_s: float, phase: float) -> float:
	var fast: float = sin(t_s * 9.0 + phase) * sin(t_s * 11.3 + phase * 0.6 + 1.0)
	var slow: float = 0.5 * sin(t_s * 1.7 + phase * 0.5) + 0.5 * sin(t_s * 0.63 + phase)
	return 1.0 + FLICKER_FAST * fast + FLICKER_SLOW * slow


# The colour follows the same swing: a brighter flame is a shade yellower, a dimmer one redder (the green channel moves by half the energy swing).
static func flame_flicker_color(base: Color, factor: float) -> Color:
	return Color(base.r, clampf(base.g * (1.0 + 0.5 * (factor - 1.0)), 0.0, 1.0), base.b)


static func coals_glow(light: Light3D, glow: float) -> void:
	light.light_energy = COALS_LIGHT_ENERGY * (0.3 + 0.7 * clampf(glow, 0.0, 1.0))
	light.set_meta("base_energy", light.light_energy)


static func fire(lit: bool, loaded: bool = false, tier: int = 2) -> Node3D:
	tier = clampi(tier, 1, 3)
	var root: Node3D = Node3D.new()
	var ring: float = float(FIRE_RING_SCALE[tier])
	var base: MeshInstance3D = _instance(_fire_base(loaded and not lit, tier))
	base.name = "FireBase"   # the stone ring: the campfire's model takes its place when its file is here (inventory_view._make_fire)
	base.scale = Vector3(stone_ring(tier), 1.0, stone_ring(tier))
	root.add_child(base)

	if lit:
		var coals: MeshInstance3D = _instance(_coals())
		coals.scale = Vector3(ring, 1.0, ring)
		root.add_child(coals)
		var cards: MeshInstance3D = _instance(_flame_cards(tier))
		cards.name = "FlameCards"   # under_pot squashes them under a hung pot
		root.add_child(cards)
		var sparks: GPUParticles3D = _ember_sparks(tier)
		sparks.position = Vector3(0.0, float(FLAME_TONGUES[tier][0][1]) * 0.5, 0.0)
		root.add_child(sparks)

		var smoke: GPUParticles3D = _campfire_smoke(tier)
		smoke.position = Vector3(0.0, float(FLAME_TONGUES[tier][0][1]), 0.0)
		root.add_child(smoke)
		var tall: GPUParticles3D = _tall_smoke_plume(tier)
		tall.position = smoke.position
		root.add_child(tall)
		var light: OmniLight3D = OmniLight3D.new()
		light.name = "Light"
		light.light_color = FIRE_LIGHT_COLOR[tier]
		light.omni_range = float(FIRE_LIGHT[tier][0])
		light.light_energy = float(FIRE_LIGHT[tier][1])
		light.omni_attenuation = float(FIRE_LIGHT[tier][2])
		light.set_meta("base_energy", light.light_energy)

		if tier == 3:
			light.set_meta("base_color", light.light_color)
			light.set_meta("flame_flicker", true)   # the large fire only (BUG-002): inventory_view flickers it with its flame every frame; tiers 1 and 2 keep the gentle flicker
		light.shadow_enabled = false
		light.position = Vector3(0.0, FIRE_LIGHT_Y, 0.0)
		light.visible = false
		root.add_child(light)
		FireWeather.register(light, FIRE_HALO_SCALE[tier])   # reach and halo follow fog and snow

	return root


# A Campfire pot hung on a lit fire (Dave 16 Dec 2026: "the fire should not come up through the pot once its placed"). The pot in
# stations_more/tripod_pot.glb has its bottom 0.295 m over the fire's ground, so the flame cards are squashed to stay under it, and the light
# and embers go down with them: a light inside the open pot lit its smoke into a bright column. hung false puts the fire back as it was drawn.
const FIRE_LIGHT_Y := 0.8
const POT_BOTTOM_M := 0.28


static func under_pot(lit_fire: Node3D, tier: int, hung: bool) -> void:
	var cards: Node3D = lit_fire.get_node_or_null("FlameCards") as Node3D

	if cards == null:
		return   # not burning: no flames to keep down

	tier = clampi(tier, 1, 3)
	var top: float = 0.0

	for tongue in FLAME_TONGUES[tier]:
		top = maxf(top, (tongue[0] as Vector3).y + float(tongue[1]) * FLAME_CARD_TALL)

	var squash: float = minf(1.0, POT_BOTTOM_M / top) if hung else 1.0
	cards.scale = Vector3(1.0, squash, 1.0)
	var light: Node3D = lit_fire.get_node_or_null("Light") as Node3D

	if light != null:
		light.position.y = minf(FIRE_LIGHT_Y * squash, POT_BOTTOM_M * 0.8) if hung else FIRE_LIGHT_Y   # under the pot whatever the tier

	var sparks: Node3D = lit_fire.get_node_or_null("Embers") as Node3D

	if sparks != null:
		sparks.position.y = float(FLAME_TONGUES[tier][0][1]) * 0.5 * squash


# --------------------------------------------------------------- the masonry forge (station tier 4)

const IRON := Color(0.07, 0.07, 0.075)
const IRON_WARM := Color(0.13, 0.11, 0.10)
const LEATHER := Color(0.34, 0.21, 0.12)
const SOOT := Color(0.07, 0.06, 0.055)
const STONE_DARK := Color(0.26, 0.25, 0.24)
const STONE_PALE := Color(0.42, 0.40, 0.37)
const STONE_FORGE := Color(0.34, 0.33, 0.31)
const STONE_TAN := Color(0.45, 0.39, 0.30)


# A wall of laid stones, `size` across, in courses about `course` tall: each course is a ring of uneven stones round the outside
# (random lengths, a hair of yaw and depth), with a dark core inside so no gap shows through. A little narrower each course
# by `taper` per metre of height (a chimney), tone varied stone by stone.
static func _stone_stack(st: SurfaceTool, base: Vector3, size: Vector3, course: float, rng: RandomNumberGenerator, taper: float = 0.0) -> void:
	var courses: int = maxi(1, int(round(size.y / course)))
	var ch: float = size.y / float(courses)

	for c in range(courses):
		var shrink: float = taper * ch * float(c)
		var w: float = size.x - shrink * 2.0
		var d: float = size.z - shrink * 2.0
		var y: float = base.y + ch * (float(c) + 0.5)
		var thick: float = rng.randf_range(0.2, 0.26)
		_box(st, Vector3(base.x, y, base.z), Vector3(maxf(w - thick, 0.1), ch * 0.96, maxf(d - thick, 0.1)), STONE_DARK)

		# The four sides, stones end to end with an offset on odd courses (running bond).
		for side in range(4):
			var along_x: bool = side < 2
			var length: float = w if along_x else d
			var facing: float = 1.0 if side % 2 == 0 else -1.0
			var cursor: float = -length * 0.5 + (rng.randf_range(0.0, 0.12) if c % 2 == 0 else 0.0)

			while cursor < length * 0.5 - 0.05:
				var run: float = minf(rng.randf_range(0.28, 0.55), length * 0.5 - cursor)
				var mid: float = cursor + run * 0.5
				var out: float = (d if along_x else w) * 0.5 - thick * 0.5 + rng.randf_range(-0.012, 0.02)
				var tall: float = ch * rng.randf_range(0.9, 1.0)
				var center: Vector3 = Vector3(base.x + (mid if along_x else out * facing), y + rng.randf_range(-0.015, 0.015), base.z + (out * facing if along_x else mid))
				var dims: Vector3 = Vector3(run * 0.97, tall, thick) if along_x else Vector3(thick, tall, run * 0.97)
				var pick: float = rng.randf()
				var tone: Color = _tone(STONE_PALE if pick < 0.2 else (STONE_TAN if pick < 0.35 else (STONE_DARK if pick < 0.5 else STONE_FORGE)), rng, 0.14)
				_box(st, center, dims, tone, rng.randf_range(-0.012, 0.012))
				cursor += run


# An anvil: waist and foot in iron, a flat face on top and a tapering horn out the front (+X).
static func _anvil(st: SurfaceTool, at: Vector3, rng: RandomNumberGenerator) -> void:
	_box(st, at + Vector3(0.0, 0.03, 0.0), Vector3(0.34, 0.06, 0.2), IRON)
	_box(st, at + Vector3(0.0, 0.11, 0.0), Vector3(0.18, 0.1, 0.13), IRON_WARM)
	_box(st, at + Vector3(0.0, 0.2, 0.0), Vector3(0.42, 0.09, 0.17), _tone(IRON, rng, 0.05))
	_tube(st, at + Vector3(0.2, 0.2, 0.0), at + Vector3(0.42, 0.2, 0.0), 0.075, 0.015, IRON, 5, rng)
	_box(st, at + Vector3(-0.23, 0.2, 0.0), Vector3(0.06, 0.07, 0.15), IRON_WARM)


static func _masonry_forge_mesh() -> ArrayMesh:
	if _cache.has("masonry_forge"):
		return _cache["masonry_forge"]

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 18
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# The floor: flat fieldstones laid in a loose grid, 4.2 by 3.0 m, a little proud of the ground.
	for gx in range(7):
		for gz in range(5):
			var w: float = 4.2 / 7.0
			var d: float = 3.0 / 5.0
			var at: Vector3 = Vector3(-2.1 + w * (float(gx) + 0.5) + rng.randf_range(-0.03, 0.03), 0.07 + rng.randf_range(-0.012, 0.015), -1.5 + d * (float(gz) + 0.5) + rng.randf_range(-0.03, 0.03))
			_box(st, at, Vector3(w * 0.93, 0.14, d * 0.93), _tone(STONE_DARK if (gx + gz) % 3 == 0 else STONE_FORGE, rng, 0.12), rng.randf_range(-0.05, 0.05))

	# The hearth: a squat stone block, an ash bed sunk into its top, and the chimney breast rising behind it, stepping in
	# as a corbelled hood and then a tall stack (a narrowing stone stack, soot above the fire).
	_stone_stack(st, Vector3(-1.0, 0.14, -0.8), Vector3(1.8, 1.2, 1.2), 0.2, rng)
	_box(st, Vector3(-1.0, 1.36, -0.7), Vector3(1.2, 0.04, 0.8), SOOT)
	_stone_stack(st, Vector3(-1.0, 1.34, -1.15), Vector3(1.4, 0.4, 0.5), 0.2, rng)

	for step in range(3):
		var inset: float = 0.1 * float(step)
		_box(st, Vector3(-1.0, 1.9 + 0.22 * float(step), -1.12 + inset * 0.6), Vector3(1.6 - inset * 2.0, 0.22, 0.7 - inset * 1.2), _tone(STONE_FORGE, rng, 0.1))

	_box(st, Vector3(-1.0, 1.55, -0.75), Vector3(1.2, 0.1, 0.1), WOOD_DARK)
	_box(st, Vector3(-1.0, 1.53, -1.08), Vector3(0.9, 0.5, 0.06), SOOT)
	_stone_stack(st, Vector3(-1.0, 2.3, -1.12), Vector3(0.9, 1.3, 0.6), 0.22, rng, 0.02)
	_box(st, Vector3(-1.0, 3.62, -1.12), Vector3(0.7, 0.1, 0.5), STONE_DARK)
	_box(st, Vector3(-1.0, 3.74, -1.12), Vector3(0.4, 0.14, 0.3), STONE_DARK)

	# An iron hook and tongs hanging from the hood beam, and a poker leaned in the corner.
	_tube(st, Vector3(-1.45, 1.52, -0.74), Vector3(-1.45, 1.05, -0.74), 0.012, 0.012, IRON, 4, rng)
	_tube(st, Vector3(-1.45, 1.05, -0.74), Vector3(-1.4, 0.86, -0.7), 0.01, 0.01, IRON, 4, rng)
	_tube(st, Vector3(-1.78, 0.82, -0.5), Vector3(-1.64, 1.42, -1.0), 0.014, 0.014, IRON, 4, rng)

	# The anvil on a log stump, the stump banded in iron.
	var stump: Vector3 = Vector3(0.6, 0.0, 0.2)
	_tube(st, stump + Vector3(0.0, 0.0, 0.0), stump + Vector3(0.0, 0.5, 0.0), 0.3, 0.27, _tone(WOOD_DARK, rng, 0.08), 9, rng)
	_tube(st, stump + Vector3(0.0, 0.08, 0.0), stump + Vector3(0.0, 0.14, 0.0), 0.31, 0.31, IRON, 9)
	_tube(st, stump + Vector3(0.0, 0.42, 0.0), stump + Vector3(0.0, 0.47, 0.0), 0.28, 0.28, IRON, 9)
	_anvil(st, stump + Vector3(0.0, 0.5, 0.0), rng)
	_box(st, stump + Vector3(-0.28, 0.0, -0.3) + Vector3(0.0, 0.2, 0.0), Vector3(0.1, 0.4, 0.1), WOOD_DARK)

	# Bellows: two wooden boards with a pleated leather bag between, an iron nozzle laid toward the fire, on a post stand.
	var bellows: Vector3 = Vector3(-2.0, 0.0, -0.9)
	_box(st, bellows + Vector3(0.0, 0.2, 0.0), Vector3(0.1, 0.4, 0.5), WOOD_DARK)
	_box(st, bellows + Vector3(0.0, 0.62, 0.0), Vector3(0.62, 0.05, 0.34), WOOD, -0.08)
	_box(st, bellows + Vector3(0.0, 0.5, 0.0), Vector3(0.5, 0.05, 0.3), WOOD, -0.08)

	for pleat in range(3):
		_box(st, bellows + Vector3(0.0, 0.53 + 0.03 * float(pleat), 0.0), Vector3(0.46 + 0.02 * float(pleat % 2), 0.035, 0.28), _tone(LEATHER, rng, 0.1), -0.08)

	_tube(st, bellows + Vector3(0.3, 0.55, 0.0), bellows + Vector3(0.85, 0.62, 0.1), 0.03, 0.018, IRON, 5, rng)
	_tube(st, bellows + Vector3(-0.3, 0.64, 0.0), bellows + Vector3(-0.55, 0.85, 0.0), 0.02, 0.02, WOOD_PALE, 5, rng)

	# The quench trough: a hollowed log with dark water in it, on two stone feet.
	var trough: Vector3 = Vector3(1.4, 0.0, -0.9)
	_box(st, trough + Vector3(0.0, 0.12, 0.0), Vector3(1.15, 0.2, 0.5), STONE_DARK)
	_box(st, trough + Vector3(0.0, 0.43, -0.22), Vector3(1.1, 0.4, 0.1), WOOD_DARK)
	_box(st, trough + Vector3(0.0, 0.43, 0.22), Vector3(1.1, 0.4, 0.1), WOOD_DARK)
	_box(st, trough + Vector3(-0.52, 0.43, 0.0), Vector3(0.1, 0.4, 0.34), WOOD_DARK)
	_box(st, trough + Vector3(0.52, 0.43, 0.0), Vector3(0.1, 0.4, 0.34), WOOD_DARK)
	_box(st, trough + Vector3(0.0, 0.52, 0.0), Vector3(1.0, 0.04, 0.34), Color(0.1, 0.17, 0.22))
	_tube(st, trough + Vector3(-0.55, 0.62, -0.26), trough + Vector3(0.55, 0.62, -0.26), 0.02, 0.02, IRON, 4, rng)

	# The work bench: a thick plank top on four posts and a rail, with a hammer and a pair of tongs laid on it.
	_box(st, Vector3(0.2, 0.9, 1.1), Vector3(1.6, 0.1, 0.7), _tone(WOOD, rng, 0.06))
	_box(st, Vector3(0.2, 0.78, 1.1), Vector3(1.5, 0.1, 0.1), WOOD_DARK)

	for x in [-0.55, 0.95]:
		for z in [0.85, 1.35]:
			_tube(st, Vector3(x, 0.0, z), Vector3(x, 0.86, z), 0.055, 0.05, WOOD_DARK, 5, rng)

	_box(st, Vector3(-0.1, 0.99, 1.05), Vector3(0.3, 0.035, 0.035), WOOD, 0.4)
	_box(st, Vector3(0.0, 1.01, 0.98), Vector3(0.06, 0.07, 0.04), IRON, 0.4)
	_tube(st, Vector3(0.5, 0.97, 1.2), Vector3(0.82, 0.97, 1.08), 0.012, 0.012, IRON, 4, rng)
	_tube(st, Vector3(0.5, 0.97, 1.16), Vector3(0.82, 0.97, 1.04), 0.012, 0.012, IRON, 4, rng)

	# Soot above the fire opening, a coal bin, a hammer and tongs rack on the chimney side, a pile of iron bars.
	_box(st, Vector3(-1.0, 1.66, -0.52), Vector3(1.2, 0.3, 0.03), SOOT)
	_box(st, Vector3(-1.0, 1.98, -0.78), Vector3(1.3, 0.32, 0.03), SOOT)
	var bin: Vector3 = Vector3(1.85, 0.0, 0.5)
	_box(st, bin + Vector3(0.0, 0.25, -0.27), Vector3(0.7, 0.5, 0.06), WOOD_DARK)
	_box(st, bin + Vector3(0.0, 0.25, 0.27), Vector3(0.7, 0.5, 0.06), WOOD_DARK)
	_box(st, bin + Vector3(-0.32, 0.25, 0.0), Vector3(0.06, 0.5, 0.5), WOOD_DARK)
	_box(st, bin + Vector3(0.32, 0.25, 0.0), Vector3(0.06, 0.5, 0.5), WOOD_DARK)

	for n in range(7):
		_blob(st, bin + Vector3(rng.randf_range(-0.22, 0.22), 0.46 + rng.randf_range(0.0, 0.06), rng.randf_range(-0.18, 0.18)), Vector3(0.1, 0.07, 0.09), CHAR, rng, 6, 2, 0.2)

	_box(st, Vector3(-1.55, 1.5, -0.8), Vector3(0.05, 0.05, 0.9), WOOD_DARK)

	for k in range(3):
		var zz: float = -1.1 + 0.3 * float(k)
		_tube(st, Vector3(-1.58, 1.5, zz), Vector3(-1.58, 1.15, zz), 0.012, 0.012, IRON, 4, rng)
		_box(st, Vector3(-1.58, 1.1, zz), Vector3(0.06, 0.1, 0.05), IRON)

	for n in range(4):
		_box(st, Vector3(1.9, 0.04 + 0.05 * float(n % 2), -0.1 + 0.07 * float(n)), Vector3(0.7, 0.04, 0.04), IRON, 0.1 * float(n))

	# Wood stacked beside the hearth: split logs in a heap, ends toward the viewer.
	for n in range(7):
		var col: int = n % 4
		@warning_ignore("integer_division")
		var row: int = n / 4
		var logp: Vector3 = Vector3(-1.95 + 0.17 * float(col) + 0.08 * float(row), 0.22 + 0.17 * float(row), 0.35)
		_tube(st, logp, logp + Vector3(0.02, 0.0, 0.5), 0.075, 0.07, _tone(WOOD, rng, 0.14), 6, rng)

	return _finish_cached("masonry_forge", st, _solid_material())


static func _forge_coals() -> ArrayMesh:
	if _cache.has("forge_coals"):
		return _cache["forge_coals"]

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 19
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for n in range(14):
		var at: Vector3 = Vector3(-1.0 + rng.randf_range(-0.45, 0.45), 1.4, -0.7 + rng.randf_range(-0.28, 0.28))
		_blob(st, at, Vector3(0.07, 0.04, 0.06), Color.WHITE, rng, 6, 2, 0.15)

	return _finish_cached("forge_coals", st, _coal_material())


# --- Lit fixtures (wall torch, chandelier, fireplace; struct.lit from the server, Tyler 31 Oct 2026): flames and a warm light added to the model, named "Light" like a campfire's so the
# nearest-lights limit and fire_light_near treat it alike. The torch flame sits above and in front of the head and its light further out, so the wall behind gets no hard shadow cone.
static func _fixture_flame_material() -> ShaderMaterial:
	if _fixture_flame == null:
		var shader: Shader = preload("res://src/client/shader_pool.gd").shared(FIXTURE_FLAME_SHADER)
		_fixture_flame = ShaderMaterial.new()
		_fixture_flame.shader = shader

	return _fixture_flame


static var _fixture_flame: ShaderMaterial


const FIREPLACE_CONE_DEG := 85.0   # half angle: everything in front of the fireplace, nothing behind (Dave 9 Dec 2026)
const TORCH_FIXTURES := ["wall_torch", "torch_sconce", "standing_torch", "wooden_torch_post", "stone_torch_pillar", "iron_torch_stand"]   # torches light no fog (R-LOOK-TORCH-NO-HAZE)


static func lit_fixture(kind: String) -> Node3D:
	var root: Node3D = Node3D.new()
	var spots: Array = []
	var light_at: Vector3 = Vector3(0.0, 1.0, 0.5)
	var range_m: float = 8.0
	var energy: float = 1.2
	var falloff: float = LIGHT_FALLOFF

	match kind:
		"wall_torch":
			spots = [[Vector3(0.0, 2.27, 0.36), Vector3(0.9, 0.72, 0.9)], [Vector3(0.07, 2.25, 0.33), Vector3(0.5, 0.45, 0.5)]]
			light_at = Vector3(0.0, 2.4, 0.5)
			range_m = 6.5
			energy = 1.9
		"torch_sconce":
			spots = [[Vector3(0.0, 0.57, 0.36), Vector3(0.9, 0.72, 0.9)], [Vector3(0.07, 0.55, 0.33), Vector3(0.5, 0.45, 0.5)]]
			light_at = Vector3(0.0, 0.7, 0.5)
			range_m = 6.5
			energy = 1.9
		"standing_torch":
			# QA #217 (DungeonMaster 26 Dec 2026): a torch stuck in the ground gives the light it gave in the hand (was 6.5 m, about a third).
			spots = [[Vector3(0.0, 0.89, 0.08), Vector3(0.9, 0.72, 0.9)], [Vector3(0.05, 0.88, 0.07), Vector3(0.5, 0.45, 0.5)]]
			light_at = Vector3(0.0, 1.2, 0.15)
			range_m = HELD_TORCH_LIGHT_M * FlameRules.TORCH_REACH_MULT
			energy = FlameRules.TORCH_LIGHT_ENERGY
			falloff = FlameRules.TORCH_LIGHT_ATTENUATION
		"chandelier":
			for k in 6:
				var a: float = TAU * float(k) / 6.0
				spots.append([Vector3(cos(a) * 0.34, 2.3 - 0.36, sin(a) * 0.34), Vector3.ONE * 0.3])

			light_at = Vector3(0.0, 1.95, 0.0)
			range_m = 5.5
			energy = 1.8
		"fireplace":
			spots = [[Vector3(0.0, 0.14, 0.28), Vector3(1.0, 1.0, 0.6)]]   # one fire on the log, inside the shallow firebox (QA #198: a second card set 0.3 m to the side hung in the air)
			light_at = Vector3(0.0, 0.55, 0.35)
			range_m = 7.0
			energy = 1.6
			var coals: MeshInstance3D = _instance(_coals())
			coals.scale = Vector3(1.2, 1.0, 0.6)
			coals.position = Vector3(0.0, 0.12, 0.28)   # tops over the ash bed (0.14 m), review of #2925
			root.add_child(coals)
		_:
			if PieceLookScript.LIGHT_SPOTS.has(kind):   # the buildables plan's B4 lights (lanterns, torch posts, lamp posts, braziers); range from structures.json light_m
				var row: Dictionary = PieceLookScript.LIGHT_SPOTS[kind]
				spots = row["spots"]
				light_at = row["light_at"]
				energy = 1.6

	for spot in spots:
		var hearth: bool = kind == "fireplace"   # the campfire's own flames: tier 2 cards at full strength (QA #198)
		var flame: MeshInstance3D = _instance(_flame_cards(2 if hearth else 1))      # the card flames, dimmer (Kathreen 3 Nov 2026; the cone flames read as cones)
		flame.position = spot[0]
		flame.scale = spot[1]
		flame.material_override = _flame_card_material() if hearth else _fixture_flame_card_material()
		root.add_child(flame)

	if kind == "fireplace":
		var sparks: GPUParticles3D = _ember_sparks(2)
		sparks.position = Vector3(0.0, 0.5, 0.28)
		root.add_child(sparks)

		# Light cannot pass the bricks: a spot cone out of the opening (toward +z), shadows on so the jambs and breast shade the sides. Dave 9 Dec 2026:
		# "the same light with the same light settings as the campfire but only forward. it should not glow back through the fireplace": the campfire's
		# (medium fire, FIRE_LIGHT[2]) colour, reach, strength and falloff, in a near half-sphere cone facing the room, and no glow light behind it.
		var camp: Array = FIRE_LIGHT[2]
		var cone: SpotLight3D = SpotLight3D.new()
		cone.name = "Light"
		cone.light_color = FIRE_LIGHT_COLOR[2]
		cone.spot_range = float(camp[0])
		cone.spot_angle = FIREPLACE_CONE_DEG
		cone.spot_angle_attenuation = 0.6
		cone.spot_attenuation = float(camp[2])
		cone.light_energy = float(camp[1])
		cone.set_meta("base_energy", cone.light_energy)
		cone.shadow_enabled = true
		cone.position = Vector3(0.0, 0.5, 0.3)
		cone.rotation = Vector3(0.0, PI, 0.0)   # a spot shines along -z; turn it to face +z
		cone.visible = false
		FireWeather.fog_light(cone)
		root.add_child(cone)
		return root

	var light: OmniLight3D = OmniLight3D.new()
	light.name = "Light"
	light.light_color = Color(1.0, 0.62, 0.3)
	light.omni_range = range_m
	light.light_energy = energy
	light.omni_attenuation = falloff
	light.set_meta("base_energy", energy)
	light.shadow_enabled = false
	light.position = light_at
	light.visible = false

	if kind in TORCH_FIXTURES:
		light.light_volumetric_fog_energy = 0.0   # a torch makes no haze in any weather (Dave 3 Dec 2026: "the torches give off a weird haze that obscures vision. that shouldnt be.")
	else:
		FireWeather.fog_light(light)   # its share in the volumetric fog follows the fog (no orange haze on a clear night)

	root.add_child(light)
	return root


static func masonry_forge() -> Node3D:
	var root: Node3D = Node3D.new()
	root.add_child(_instance(_masonry_forge_mesh()))
	root.add_child(_instance(_forge_coals()))
	var light: OmniLight3D = OmniLight3D.new()
	light.name = "Light"
	light.light_color = Color(1.0, 0.55, 0.25)
	light.omni_range = 9.0
	light.light_energy = 1.4
	light.shadow_enabled = false
	light.position = Vector3(-1.0, 1.6, -0.5)
	light.visible = false
	FireWeather.fog_light(light)
	root.add_child(light)
	return root


# --------------------------------------------------------------- the smaller stations (camp bench, log workbench, stone forge)

# Camp bench, 1.5 x 1.0 m: three rough planks pinned on two cross-bars over four splayed pole legs, a mallet and a knife on top.
static func _camp_bench_mesh() -> ArrayMesh:
	if _cache.has("camp_bench"):
		return _cache["camp_bench"]

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 13
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for n in range(3):
		_box(st, Vector3(0.0, 0.84 + rng.randf_range(-0.006, 0.008), -0.28 + 0.28 * float(n)), Vector3(1.5 + rng.randf_range(-0.04, 0.02), 0.06, 0.26), _tone(WOOD, rng, 0.1), rng.randf_range(-0.015, 0.015))

	for x in [-0.55, 0.55]:
		_box(st, Vector3(x, 0.79, 0.0), Vector3(0.1, 0.05, 0.9), WOOD_DARK)

		for z in [-0.32, 0.32]:
			_tube(st, Vector3(x + signf(x) * 0.08, 0.0, z + signf(z) * 0.08), Vector3(x, 0.8, z), 0.055, 0.045, _tone(WOOD_DARK, rng, 0.1), 5, rng)

		_tube(st, Vector3(x, 0.3, -0.36), Vector3(x, 0.3, 0.36), 0.025, 0.025, WOOD, 4, rng)

	_tube(st, Vector3(-0.3, 0.9, 0.1), Vector3(0.0, 0.9, 0.2), 0.022, 0.022, WOOD_PALE, 5, rng)
	_box(st, Vector3(0.05, 0.93, 0.21), Vector3(0.14, 0.09, 0.09), WOOD_DARK, 0.3)
	_box(st, Vector3(0.45, 0.875, -0.1), Vector3(0.2, 0.012, 0.03), IRON, 0.5)
	_blob(st, Vector3(-0.45, 0.89, -0.3), Vector3(0.1, 0.04, 0.08), WICKER, rng, 6, 2, 0.12)
	return _finish_cached("camp_bench", st, _solid_material())


static func camp_bench() -> Node3D:
	var root: Node3D = Node3D.new()
	root.add_child(_instance(_camp_bench_mesh()))
	return root


# Log workbench, 2.0 x 1.0 m: a hewn slab top on two log trestles, a peg rail with tools at the back, a wooden screw vice at one end.
static func _log_bench_mesh() -> ArrayMesh:
	if _cache.has("log_bench"):
		return _cache["log_bench"]

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 16
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box(st, Vector3(0.0, 0.9, 0.0), Vector3(2.0, 0.14, 0.86), _tone(WOOD_PALE, rng, 0.05))
	_box(st, Vector3(0.0, 0.97, -0.2), Vector3(1.98, 0.01, 0.02), WOOD_DARK)

	for x in [-0.8, 0.8]:
		_tube(st, Vector3(x, 0.0, -0.3), Vector3(x + 0.04, 0.84, -0.12), 0.085, 0.075, _tone(WOOD_DARK, rng, 0.1), 7, rng)
		_tube(st, Vector3(x, 0.0, 0.3), Vector3(x + 0.04, 0.84, 0.12), 0.085, 0.075, _tone(WOOD_DARK, rng, 0.1), 7, rng)
		_tube(st, Vector3(x - 0.04, 0.26, -0.33), Vector3(x - 0.04, 0.26, 0.33), 0.05, 0.05, WOOD, 6, rng)

	# Back rail on two posts, with pegs and tools hung from it.
	for x in [-0.9, 0.9]:
		_tube(st, Vector3(x, 0.95, -0.4), Vector3(x, 1.62, -0.4), 0.04, 0.035, WOOD_DARK, 5, rng)

	_tube(st, Vector3(-0.92, 1.5, -0.4), Vector3(0.92, 1.5, -0.4), 0.03, 0.03, WOOD, 5, rng)

	for k in range(6):
		var x2: float = -0.7 + 0.28 * float(k)
		_tube(st, Vector3(x2, 1.5, -0.37), Vector3(x2, 1.5, -0.27), 0.012, 0.012, WOOD_PALE, 4, rng)

		if k % 2 == 0:
			_tube(st, Vector3(x2, 1.5, -0.3), Vector3(x2, 1.12, -0.3), 0.012, 0.012, WOOD_PALE, 4, rng)
			_box(st, Vector3(x2, 1.1, -0.3), Vector3(0.09, 0.08, 0.025), IRON)

	# The vice: a thick wooden jaw on the front edge at the right end, a wooden screw through it with a cross handle.
	_box(st, Vector3(0.82, 0.99, 0.43), Vector3(0.3, 0.2, 0.08), WOOD_DARK)
	_box(st, Vector3(0.82, 0.99, 0.35), Vector3(0.3, 0.2, 0.06), WOOD)
	_tube(st, Vector3(0.82, 0.96, 0.47), Vector3(0.82, 0.96, 0.75), 0.03, 0.03, WOOD_PALE, 6, rng)
	_tube(st, Vector3(0.7, 0.96, 0.74), Vector3(0.94, 0.96, 0.74), 0.014, 0.014, WOOD_DARK, 4, rng)
	_box(st, Vector3(-0.3, 0.985, 0.1), Vector3(0.5, 0.025, 0.1), WOOD_DARK, 0.15)
	_box(st, Vector3(0.2, 0.995, 0.0), Vector3(0.05, 0.04, 0.3), IRON, 0.8)
	return _finish_cached("log_bench", st, _solid_material())


static func log_bench() -> Node3D:
	var root: Node3D = Node3D.new()
	root.add_child(_instance(_log_bench_mesh()))
	return root


# Stone forge, 3.2 x 2.0 m: a laid-stone hearth and a hooded chimney, a bellows at one side, an anvil on a log stump, a bench plank.
static func _stone_forge_mesh() -> ArrayMesh:
	if _cache.has("stone_forge"):
		return _cache["stone_forge"]

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 17
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_stone_stack(st, Vector3(-0.8, 0.0, 0.0), Vector3(1.4, 0.8, 1.2), 0.2, rng)
	_box(st, Vector3(-0.8, 0.8, 0.0), Vector3(1.0, 0.04, 0.8), SOOT)
	_stone_stack(st, Vector3(-0.8, 0.8, -0.38), Vector3(1.1, 0.4, 0.44), 0.2, rng)

	for step in range(3):
		var inset: float = 0.08 * float(step)
		_box(st, Vector3(-0.8, 1.22 + 0.2 * float(step), -0.34 + inset * 0.6), Vector3(1.2 - inset * 2.0, 0.2, 0.55 - inset), _tone(STONE_FORGE, rng, 0.1))

	_stone_stack(st, Vector3(-0.8, 1.68, -0.36), Vector3(0.8, 1.6, 0.45), 0.2, rng, 0.06)
	_box(st, Vector3(-0.8, 3.3, -0.36), Vector3(0.5, 0.08, 0.34), STONE_DARK)
	var stump: Vector3 = Vector3(0.55, 0.0, 0.25)
	_tube(st, stump + Vector3(0.0, 0.0, 0.0), stump + Vector3(0.0, 0.5, 0.0), 0.26, 0.23, _tone(WOOD_DARK, rng, 0.08), 8, rng)
	_tube(st, stump + Vector3(0.0, 0.42, 0.0), stump + Vector3(0.0, 0.46, 0.0), 0.235, 0.235, IRON, 8)
	_anvil(st, stump + Vector3(0.0, 0.5, 0.0), rng)
	_box(st, Vector3(-0.8, 0.5, 0.72), Vector3(0.5, 0.4, 0.26), _tone(LEATHER, rng, 0.1))
	_tube(st, Vector3(-0.55, 0.55, 0.72), Vector3(-0.8, 0.82, 0.3), 0.025, 0.017, IRON, 5, rng)
	_box(st, Vector3(1.2, 0.84, -0.4), Vector3(1.0, 0.07, 0.5), _tone(WOOD, rng, 0.06))

	for x in [0.75, 1.65]:
		for z in [-0.6, -0.2]:
			_tube(st, Vector3(x, 0.0, z), Vector3(x, 0.8, z), 0.045, 0.04, WOOD_DARK, 5, rng)

	return _finish_cached("stone_forge", st, _solid_material())


static func _stone_forge_coals() -> ArrayMesh:
	if _cache.has("stone_forge_coals"):
		return _cache["stone_forge_coals"]

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for n in range(9):
		_blob(st, Vector3(-0.8 + rng.randf_range(-0.35, 0.35), 0.84, 0.0 + rng.randf_range(-0.22, 0.22)), Vector3(0.065, 0.035, 0.055), Color.WHITE, rng, 6, 2, 0.15)

	return _finish_cached("stone_forge_coals", st, _coal_material())


static func stone_forge() -> Node3D:
	var root: Node3D = Node3D.new()
	root.add_child(_instance(_stone_forge_mesh()))
	var coals: MeshInstance3D = _instance(_stone_forge_coals())
	coals.name = "Flames"   # its glowing coals are its fire: show_forge_fire hides them on a cold smelter (the stand-in when forge_basic.glb is missing)
	root.add_child(coals)
	return root


# The Primitive smithy's stone anvil (Dave 17 Nov 2026: "a flat topped carved rough stone beside it for hammering on materials"): a rough block of
# three uneven courses narrowing upwards to a dressed flat top 0.6 m up (provisional PS-1), a few chips at its foot. Part of the smithy's model.
static func _stone_anvil_mesh() -> ArrayMesh:
	if _cache.has("stone_anvil"):
		return _cache["stone_anvil"]

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 88
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var widths: Array = [Vector2(0.4, 0.34), Vector2(0.36, 0.31), Vector2(0.33, 0.28)]

	for c in range(3):   # the rough body, each course a little off true
		var w: Vector2 = widths[c]
		_box(st, Vector3(rng.randf_range(-0.012, 0.012), 0.09 + 0.18 * float(c), rng.randf_range(-0.012, 0.012)), Vector3(w.x, 0.19, w.y), _tone(STONE_FORGE, rng, 0.08), rng.randf_range(-0.06, 0.06))

	_box(st, Vector3(0.0, 0.575, 0.0), Vector3(0.34, 0.05, 0.29), _tone(STONE_PALE, rng, 0.04))   # the carved flat top, paler where it is worked

	for n in range(4):   # chips knocked off it
		var a: float = TAU * (float(n) + rng.randf()) / 4.0
		_blob(st, Vector3(cos(a) * 0.27, 0.02, sin(a) * 0.24), Vector3(0.035, 0.02, 0.03), _tone(STONE, rng, 0.1), rng, 5, 2, 0.25)

	return _finish_cached("stone_anvil", st, _solid_material())


# Puts the stone anvil into a forge model built by inventory_view._forge_glb: every part of the forge (mesh, solid, fire hooks) moves `aside` along x
# and the anvil, with a solid of its own, stands at `at`. Ghosts and sites drop or switch off the solid as for any station.
static func add_stone_anvil(model: Node3D, aside: float, at: float) -> void:
	for child in model.get_children():
		if child is Node3D:
			(child as Node3D).position.x += aside

	var anvil: MeshInstance3D = _instance(_stone_anvil_mesh())
	anvil.name = "StoneAnvil"
	anvil.position = Vector3(at, 0.0, 0.0)
	model.add_child(anvil)
	var body: StaticBody3D = StaticBody3D.new()
	body.set_meta("placed_structure", true)   # not rock: the cave module's enclosure rays skip it (BUG-027)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var solid: BoxShape3D = BoxShape3D.new()
	solid.size = Vector3(0.4, 0.6, 0.34)
	shape.shape = solid
	shape.position = Vector3(at, 0.3, 0.0)
	body.add_child(shape)
	model.add_child(body)


# --------------------------------------------------------------- hooks for Dave's own station meshes

# Hooks for Dave's forge models: the "Fire" and "Smoke" marker nodes in each .glb give the points (inventory_view.gd finds them).
static var _embers: ParticleProcessMaterial
static var _ember_mesh: QuadMesh


# Sparks over a lit campfire (Kathreen 3 Nov 2026): a few tiny bright embers that rise on the heat, waver and wink out, more for a bigger fire. Additive billboards, no shadows.
const EMBER_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_disabled;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0), vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0), vec4(0.0, 0.0, 0.0, 1.0));
}

void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float dot_ = smoothstep(1.0, 0.0, d);
	float wink = 0.6 + 0.4 * sin(TIME * 23.0 + COLOR.g * 40.0);
	ALBEDO = mix(vec3(1.0, 0.35, 0.05), vec3(1.0, 0.8, 0.4), dot_) * dot_ * wink * 2.0;
	ALPHA = dot_ * COLOR.a;
}
"""
const EMBERS_BY_TIER := {1: 4, 2: 8, 3: 16}

# Fire smoke (docs/design/fire_smoke_wind_design.md, Jamie's fire page #668; always on since Dave's 8 Nov ruling): campfires smoke, and the smoke and sparks follow the world wind.
# The particle materials are shared, so weather_look.gd sets them once a second for every fire at once (set_fire_air).
# Rise speeds from Jamie's Briggs table: 3.0 / 3.9 / 5.3 m above the flames at 10 m downwind in 1 m/s of wind (height there = 10 x w / u).
# Every number is in data/look/fire_smoke.json (smoke_cfg). Dave 10 Nov 2026: the puffs hovered round the fire "like flies": the turbulence turned each
# puff's velocity toward a random noise direction within a second, so the plume lost its rise and its wind. The puffs now keep the wind and rise,
# slowing as they go (rise_end_share), and spread and fade; nothing steers them at random.
static var _camp_smoke: Dictionary = {}           # tier -> ParticleProcessMaterial
static var _camp_smoke_mesh: QuadMesh
# The tall plume (TEST-011, Dave's playtest 12 Nov 2026: the smoke "looks good near the fire but disappears around tree-canopy height"; it should rise above
# the trees, spread and thin out, and be seen from a distance, a nearby hill too, so a camp can be found by its smoke). A second, sparse emitter on every lit
# campfire: a few dozen big soft puffs that leave the flames with the near plume, unseen for their first moments (the near plume is the smoke there), keep
# rising for fire_smoke.json "tall" life_s, slowing as they go, spread wide and fade: the column carries on over the canopy and drifts off as a haze.
# Limits: tens of puffs per fire, not hundreds; stepped at "tall" fixed_fps (its warm start is life_s x fixed_fps steps, the near plume's count); and only
# the "tall" max_fires fires nearest the camera draw it (set_fire_air, once a second), so a camp of many fires costs no more than a few. Fires 100 m to
# 2 km off (protocol 114 far_fires) get this column alone (far_smoke_plume, src/client/far_smoke.gd, its own cap far_max_fires).
static var _tall_smoke: Dictionary = {}           # tier -> ParticleProcessMaterial
static var _tall_smoke_mesh: QuadMesh
static var _tall_plumes: Array = []               # a WeakRef to every tall plume made (the nearest-fires cap); freed ones drop out
const SMOKE_CFG_PATH := "res://data/look/fire_smoke.json"
const SMOKE_DEFAULTS := {"rise_m_s": [0.30, 0.39, 0.53], "amount": [90, 130, 190], "puff_m": [0.3, 0.4, 0.5], "grow_to": 8.0, "life_s": 20.0, "rise_end_share": 0.4,
	"calm_rise_m_s": 0.8, "calm_mps": [0.3, 1.0], "night_rise_m_s": 1.2, "night_top_m": 12.0, "spread_deg": [8.0, 14.0], "alpha": 0.2, "near_grey": 0.3,
	"far_grey": 0.74, "fade": [[0.0, 0.0], [0.05, 1.0], [0.3, 0.65], [0.7, 0.25], [1.0, 0.0]], "wind_start_share": 0.25, "waver_m": 0.6,
	"grow_shape": [[0.0, 0.0], [1.0, 1.0]], "density": [1.0, 1.0, 1.0], "life_share": [1.0, 1.0, 1.0], "light_grey": 0.7, "fire_light": 0.45,
	"coals": {"amount": 30, "puff_m": 0.15, "rise_m_s": 0.25, "density": 0.45, "grow_to": 6.0},
	"tall": {"amount": [28, 42, 56], "life_s": 70.0, "rise_m_s": [1.2, 1.5, 1.8], "calm_rise_m_s": 1.6, "rise_end_share": 0.45, "puff_m": [1.2, 1.6, 2.0],
		"grow_to": 10.0, "alpha": 0.2, "near_grey": 0.55, "far_grey": 0.78, "waver_m": 2.0, "spread_deg": [4.0, 8.0], "night_top_m": 45.0,
		"fade": [[0.0, 0.0], [0.06, 0.0], [0.15, 0.8], [0.55, 0.75], [0.8, 0.4], [1.0, 0.0]], "max_fires": 6, "fixed_fps": 8, "view_wide_m": 450.0, "view_high_m": 100.0,
		"wind_low_mps": 2.0, "wind_rise_mps": 1.5, "wind_fade_mps": 4.0, "min_rise_m_s": 0.15, "far_max_fires": 8}}
const COALS_TIER := 0                     # _campfire_smoke(COALS_TIER): the thin wisp off a bed of glowing coals (fire_smoke.json "coals")
static var _smoke_cfg: Dictionary = {}
const SPARK_PUSH := 0.6                   # sideways gravity per m/s of wind: about 1 m of carry per m/s over a spark's life
const SPARK_LEAN_DEG := 60.0              # how far the sparks start downwind in a gale
const SPARK_LEAN_MPS := [5.0, 10.0]
const SPARK_LIFT := 0.25

# One continuous plume (Dave 10 Nov 2026: "make fire smoke actually look and act more like fire smoke"): many soft overlapping puffs, dark and dense at the fire
# and lighter as they rise (near_grey to far_grey over the puff's age, INSTANCE_CUSTOM.y), swaying as one column: the sway follows the height and the time,
# so puffs at the same height move together, growing to waver_m by the end of a puff's life.
const CAMP_SMOKE_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, shadows_disabled, cull_disabled, diffuse_lambert_wrap, specular_disabled;

uniform float near_grey = 0.3;
uniform float far_grey = 0.74;
uniform float alpha = 0.2;
uniform float waver_m = 0.6;
uniform float light_grey = 0.7;   // how much of a light's colour the smoke drops: grey smoke, not orange puffs over the fire
uniform float fire_light = 0.45;  // share of a lamp's or fire's own light the smoke takes (the sun and moon light it fully)
varying float age;

void vertex() {
	age = INSTANCE_CUSTOM.y;
	vec3 centre = MODEL_MATRIX[3].xyz;
	vec3 sway = vec3(sin(TIME * 0.83 + centre.y * 0.9), 0.0, cos(TIME * 0.61 + centre.y * 0.7)) * waver_m * age;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], vec4(centre + sway, 1.0));
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0), vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0), vec4(0.0, 0.0, 0.0, 1.0));
}

void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float puff = smoothstep(1.0, 0.0, d);   // soft to the rim, so neighbours blend into one column rather than showing as round puffs
	ALBEDO = vec3(mix(near_grey, far_grey, smoothstep(0.0, 0.6, age)));   // lit by the scene: dark at night but for the fire's own light under it
	ALPHA = puff * COLOR.a * alpha;
}

void light() {
	// Smoke scatters light softly from any side; a lamp's or fire's light is greyed and cut to fire_light, so the column over a fire reads as
	// grey smoke lit from below, not orange embers.
	float wrap = 0.5 + 0.5 * dot(NORMAL, LIGHT);
	vec3 tint = mix(LIGHT_COLOR, vec3(dot(LIGHT_COLOR, vec3(0.299, 0.587, 0.114))), LIGHT_IS_DIRECTIONAL ? 0.0 : light_grey);
	DIFFUSE_LIGHT += ATTENUATION * tint / PI * wrap * (LIGHT_IS_DIRECTIONAL ? 1.0 : fire_light);
}
"""


# data/look/fire_smoke.json, read once; a key it lacks keeps SMOKE_DEFAULTS.
static func smoke_cfg() -> Dictionary:
	if _smoke_cfg.is_empty():
		_smoke_cfg = SMOKE_DEFAULTS.duplicate(true)
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SMOKE_CFG_PATH)) if FileAccess.file_exists(SMOKE_CFG_PATH) else null

		if typeof(parsed) == TYPE_DICTIONARY:
			for key in SMOKE_DEFAULTS:
				if parsed.has(key):
					_smoke_cfg[key] = parsed[key]

	return _smoke_cfg


# A per-tier smoke number (rise_m_s, amount, puff_m, grow_to, density, life_share) for fire tier 1 to 3; COALS_TIER reads fire_smoke.json "coals".
static func smoke_tier(key: String, tier: int) -> float:
	if tier == COALS_TIER:
		var top: Variant = smoke_cfg().get(key, 1.0)                  # a per-tier row the coals lack: the big fire's (density and life 1)
		return float((smoke_cfg()["coals"] as Dictionary).get(key, top[(top as Array).size() - 1] if top is Array else top))

	var row: Variant = smoke_cfg()[key]

	if not row is Array:
		return float(row)

	return float(row[clampi(tier - 1, 0, (row as Array).size() - 1)])


# A tall-plume number (fire_smoke.json "tall"): a per-tier row for fire tier 1 to 3, or one number for all.
static func tall_tier(key: String, tier: int) -> float:
	var row: Variant = (smoke_cfg()["tall"] as Dictionary).get(key, (SMOKE_DEFAULTS["tall"] as Dictionary)[key])

	if not row is Array:
		return float(row)

	return float(row[clampi(tier - 1, 0, (row as Array).size() - 1)])


# The puffs' start velocity: the wind's speed along its heading (where it blows toward) and the plume's rise up. Near calm a column at least
# calm_rise_m_s (or `calm`, the tall plume's); on a still clear night night_rise_m_s.
static func plume_velocity(wind_ms: float, heading: float, rise: float, still_night: float, calm: float = -1.0) -> Vector3:
	var cfg: Dictionary = smoke_cfg()
	var u: float = maxf(wind_ms, 0.0)
	var w: float = lerpf(maxf(rise, calm if calm > 0.0 else float(cfg["calm_rise_m_s"])), rise, smoothstep(float(cfg["calm_mps"][0]), float(cfg["calm_mps"][1]), u))
	w = lerpf(w, float(cfg["night_rise_m_s"]), clampf(still_night, 0.0, 1.0))
	return Vector3(cos(heading) * u, w, sin(heading) * u)


# On a still clear night the column slows to a stop at night_top_m as its life ends (and spreads there as the puffs grow).
static func night_brake(still_night: float, life: float = -1.0) -> float:
	var cfg: Dictionary = smoke_cfg()
	return -float(cfg["night_rise_m_s"]) / (life if life > 0.0 else float(cfg["life_s"])) * clampf(still_night, 0.0, 1.0)


# By day the rise slows as the smoke cools: from `rise` at the flames to rise_end_share of it at the end of the life (a steady downward pull).
static func rise_brake(rise: float, life: float = -1.0) -> float:
	var cfg: Dictionary = smoke_cfg()
	return -rise * (1.0 - clampf(float(cfg["rise_end_share"]), 0.0, 1.0)) / (life if life > 0.0 else float(cfg["life_s"]))


# The downward pull on the puffs: the day's slowing rise, giving way to the night's stop as the still clear night comes in.
static func smoke_brake(velocity: Vector3, still_night: float) -> float:
	var night: float = clampf(still_night, 0.0, 1.0)
	return rise_brake(velocity.y) * (1.0 - night) + night_brake(night)


# The tall plume's start velocity for fire tier 1 to 3: the wind as for the near plume, its own rise (calm at least "tall" calm_rise_m_s). On a still
# clear night it rises only to "tall" night_top_m (the cold air over the ground holds it down), there spreading flat, still above most crowns.
static func tall_velocity(wind_ms: float, heading: float, tier: int, still_night: float) -> Vector3:
	var v: Vector3 = plume_velocity(wind_ms, heading, tall_rise(tier, wind_ms), 0.0, tall_tier("calm_rise_m_s", tier))
	v.y = lerpf(v.y, 2.0 * tall_tier("night_top_m", tier) / maxf(tall_tier("life_s", tier), 0.1), clampf(still_night, 0.0, 1.0))
	return v


# The tall plume's rise in a wind (Dave 13 Nov 2026: "strong wind the smoke stays low and sideways. low wind it climbs higher and dissipates
# slower"): the tier's rise_m_s up to wind_low_mps, then cut to 1 / (1 + the wind over that / wind_rise_mps), never under min_rise_m_s. So a medium
# fire's smoke rises 1.5 m/s in a 2 m/s breeze, 0.5 m/s at 5 m/s and 0.3 m/s at 8 m/s, and the wind lays it over.
static func tall_rise(tier: int, wind_ms: float) -> float:
	var over: float = maxf(wind_ms - tall_tier("wind_low_mps", tier), 0.0)
	return maxf(tall_tier("rise_m_s", tier) / (1.0 + over / maxf(tall_tier("wind_rise_mps", tier), 0.01)), tall_tier("min_rise_m_s", tier))


# The share of its life the tall plume keeps its fade over: 1 up to wind_low_mps, then 1 / (1 + the wind over that / wind_fade_mps): a strong wind
# tears the smoke apart sooner (0.5 at 6 m/s, 0.4 at 8 m/s).
static func tall_fade_share(wind_ms: float) -> float:
	return 1.0 / (1.0 + maxf(wind_ms - tall_tier("wind_low_mps", 1), 0.0) / maxf(tall_tier("wind_fade_mps", 1), 0.01))


# The tall plume's fade (fire_smoke.json "tall" fade) with everything after its thickest point (0.15 of its life) squeezed into `share` of the rest.
static func tall_fade(share: float) -> Gradient:
	var rows: Array = []

	for row in (smoke_cfg()["tall"] as Dictionary).get("fade", (SMOKE_DEFAULTS["tall"] as Dictionary)["fade"]):
		var at: float = float(row[0])
		rows.append([at if at <= 0.15 else 0.15 + (at - 0.15) * clampf(share, 0.05, 1.0), float(row[1])])

	return smoke_fade(1.0, rows)


# The tall plume's downward pull: by day the rise slows to "tall" rise_end_share of its start over its life; on a still clear night it stops at the end of
# its life (at night_top_m, with tall_velocity's night rise).
static func tall_brake(velocity: Vector3, still_night: float) -> float:
	var life: float = maxf(tall_tier("life_s", 1), 0.1)
	var night: float = clampf(still_night, 0.0, 1.0)
	return -velocity.y * (1.0 - clampf(tall_tier("rise_end_share", 1), 0.0, 1.0)) / life * (1.0 - night) - velocity.y / life * night


static func spark_gravity(wind_ms: float, heading: float) -> Vector3:
	return Vector3(cos(heading) * SPARK_PUSH * wind_ms, SPARK_LIFT, sin(heading) * SPARK_PUSH * wind_ms)


static func spark_direction(wind_ms: float, heading: float) -> Vector3:
	var lean: float = deg_to_rad(SPARK_LEAN_DEG) * smoothstep(float(SPARK_LEAN_MPS[0]), float(SPARK_LEAN_MPS[1]), wind_ms)
	return Vector3(cos(heading) * sin(lean), cos(lean), sin(heading) * sin(lean))


# A fresh puff rises on its heat with only wind_start_share of the wind; the wind takes it fully by the end of its life (a steady sideways pull), so the
# plume leaves the fire steep and bends over more the higher it gets.
# `life_s` and `cone` (the [calm, windy] spread_deg) default to the near plume's; the tall plume passes its own.
static func _aim_smoke(material: ParticleProcessMaterial, velocity: Vector3, brake: float, life_s: float = -1.0, cone: Array = []) -> void:
	var share: float = clampf(float(smoke_cfg()["wind_start_share"]), 0.0, 1.0)
	var start: Vector3 = Vector3(velocity.x * share, velocity.y, velocity.z * share)
	var speed: float = maxf(start.length(), 0.01)
	var life: float = maxf(life_s if life_s > 0.0 else float(smoke_cfg()["life_s"]), 0.1)
	material.direction = start / speed
	material.initial_velocity_min = speed * 0.9
	material.initial_velocity_max = speed * 1.1
	material.gravity = Vector3(velocity.x * (1.0 - share) / life, brake, velocity.z * (1.0 - share) / life)
	if cone.is_empty():
		cone = smoke_cfg()["spread_deg"]

	material.spread = lerpf(float(cone[0]), float(cone[1]), clampf(Vector2(velocity.x, velocity.z).length() / 3.0, 0.0, 1.0))


# Once a second from weather_look.gd: the world wind in m/s, where it blows toward, and the still clear night share 0..1.
static func set_fire_air(wind_ms: float, heading: float, still_night: float) -> void:
	for tier in _camp_smoke:
		var velocity: Vector3 = plume_velocity(wind_ms, heading, smoke_tier("rise_m_s", tier), still_night)
		_aim_smoke(_camp_smoke[tier], velocity, smoke_brake(velocity, still_night))

	for tier in _tall_smoke:
		var tall: Vector3 = tall_velocity(wind_ms, heading, tier, still_night)
		_aim_smoke(_tall_smoke[tier], tall, tall_brake(tall, still_night), tall_tier("life_s", tier), (smoke_cfg()["tall"] as Dictionary).get("spread_deg", [4.0, 8.0]))
		var ramp: GradientTexture1D = (_tall_smoke[tier] as ParticleProcessMaterial).color_ramp as GradientTexture1D
		var share: float = snappedf(tall_fade_share(wind_ms), 0.05)   # rebuilt only when it moves a step (a new ramp texture)

		if not is_equal_approx(float(ramp.get_meta("share", 1.0)), share):
			ramp.gradient = tall_fade(share)
			ramp.set_meta("share", share)

	_cap_tall_plumes()

	if _embers != null:
		_embers.gravity = spark_gravity(wind_ms, heading)
		_embers.direction = spark_direction(wind_ms, heading)


# A puff's size over its life: from half its puff_m to grow_to times that, along fire_smoke.json "grow_shape" ([life share, growth share]...),
# straight lines between the points. Most of the growth comes early, so puffs near the fire swell into each other faster than the spread cone
# pulls them apart (10 Nov 2026: Dino's night shot showed a column of separate round puffs).
static func smoke_grow(grow_to: float) -> Curve:
	var grow: Curve = Curve.new()
	grow.max_value = maxf(0.5 * grow_to, 1.0)
	var rows: Array = smoke_cfg()["grow_shape"]

	for i in rows.size():
		var at: float = 0.0 if i == 0 else (1.0 if i == rows.size() - 1 else clampf(float(rows[i][0]), 0.0, 1.0))
		var share: float = 0.0 if i == 0 else (1.0 if i == rows.size() - 1 else clampf(float(rows[i][1]), 0.0, 1.0))
		grow.add_point(Vector2(at, 0.5 + (0.5 * grow_to - 0.5) * share), 0.0, 0.0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR)

	return grow


# The density of a puff over its life (fire_smoke.json "fade"), times `density`: thick as it leaves the fire, thinning to nothing.
static func smoke_fade(density: float, rows: Array = []) -> Gradient:
	var offsets: PackedFloat32Array = PackedFloat32Array()
	var colors: PackedColorArray = PackedColorArray()

	for row in (rows if not rows.is_empty() else smoke_cfg()["fade"]):
		offsets.append(clampf(float(row[0]), 0.0, 1.0))
		colors.append(Color(1.0, 1.0, 1.0, clampf(float(row[1]) * density, 0.0, 1.0)))

	var fade: Gradient = Gradient.new()
	fade.offsets = offsets
	fade.colors = colors
	return fade


static func _campfire_smoke(tier: int) -> GPUParticles3D:
	if not _camp_smoke.has(tier):
		var material: ParticleProcessMaterial = ParticleProcessMaterial.new()
		material.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		material.emission_sphere_radius = 0.15
		material.turbulence_enabled = false     # no random steering: it turned the plume into puffs wandering round the fire (Dave 10 Nov 2026)
		material.damping_min = 0.0
		material.damping_max = 0.0
		material.scale_min = smoke_tier("puff_m", tier) * 0.8
		material.scale_max = smoke_tier("puff_m", tier) * 1.2
		var grow_tex: CurveTexture = CurveTexture.new()
		grow_tex.curve = smoke_grow(smoke_tier("grow_to", tier))
		material.scale_curve = grow_tex
		var fade: Gradient = smoke_fade(smoke_tier("density", tier))
		var fade_tex: GradientTexture1D = GradientTexture1D.new()
		fade_tex.gradient = fade
		material.color_ramp = fade_tex
		material.angle_min = -180.0
		material.angle_max = 180.0
		var still: Vector3 = plume_velocity(0.0, 0.0, smoke_tier("rise_m_s", tier), 0.0)
		_aim_smoke(material, still, smoke_brake(still, 0.0))
		_camp_smoke[tier] = material

	if _camp_smoke_mesh == null:
		_camp_smoke_mesh = QuadMesh.new()
		_camp_smoke_mesh.size = Vector2(1.0, 1.0)
		var shader: Shader = preload("res://src/client/shader_pool.gd").shared(CAMP_SMOKE_SHADER)
		var look: ShaderMaterial = ShaderMaterial.new()
		look.shader = shader

		for key in ["near_grey", "far_grey", "alpha", "waver_m", "light_grey", "fire_light"]:
			look.set_shader_parameter(key, float(smoke_cfg()[key]))

		_camp_smoke_mesh.material = look

	var plume: GPUParticles3D = GPUParticles3D.new()
	plume.name = "Smoke"
	plume.amount = int(smoke_tier("amount", tier))
	plume.lifetime = float(smoke_cfg()["life_s"]) * smoke_tier("life_share", tier)   # a small fire's wisp is gone within a few metres
	plume.preprocess = plume.lifetime               # already a plume when it comes into view
	plume.process_material = _camp_smoke[tier]
	plume.draw_pass_1 = _camp_smoke_mesh
	plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	plume.visibility_aabb = AABB(Vector3(-40.0, -2.0, -40.0), Vector3(80.0, 24.0, 80.0))   # a long life downwind
	keep_upright(plume)
	return plume


# A plume keeps the world's way round, whatever the piece it hangs on is turned or scaled to (QA #111, 9 Dec 2026: a primitive smelter's smoke blew
# against the wind). The particles start with a share of the wind in their direction, which Godot turns with the emitter, while the wind's pull
# (gravity) is the world's: on a piece turned half round the smoke left the chimney upwind. Set once as it enters the tree (pieces are turned before).
static func keep_upright(plume: GPUParticles3D) -> void:
	plume.tree_entered.connect(func() -> void: plume.global_basis = Basis.IDENTITY)


# A fire within world_items' 100 m (server_items.gd NEAR_M) gets this with its flames; one 100 m to 2 km off gets it alone (far_smoke_plume).
# register false: the caller caps it (far_smoke.gd), not _cap_tall_plumes.
static func _tall_smoke_plume(tier: int, register: bool = true) -> GPUParticles3D:
	var tall: Dictionary = smoke_cfg()["tall"]

	if not _tall_smoke.has(tier):
		var material: ParticleProcessMaterial = ParticleProcessMaterial.new()
		material.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		material.emission_sphere_radius = 0.2
		material.turbulence_enabled = false     # as the near plume: no random steering (Dave 10 Nov 2026)
		material.damping_min = 0.0
		material.damping_max = 0.0
		material.scale_min = tall_tier("puff_m", tier) * 0.8
		material.scale_max = tall_tier("puff_m", tier) * 1.2
		var grow_tex: CurveTexture = CurveTexture.new()
		grow_tex.curve = smoke_grow(tall_tier("grow_to", tier))
		material.scale_curve = grow_tex
		var fade_tex: GradientTexture1D = GradientTexture1D.new()
		fade_tex.gradient = tall_fade(1.0)
		material.color_ramp = fade_tex
		material.angle_min = -180.0
		material.angle_max = 180.0
		var still: Vector3 = tall_velocity(0.0, 0.0, tier, 0.0)
		_aim_smoke(material, still, tall_brake(still, 0.0), tall_tier("life_s", tier), tall.get("spread_deg", [4.0, 8.0]))
		_tall_smoke[tier] = material

	if _tall_smoke_mesh == null:
		_tall_smoke_mesh = QuadMesh.new()
		_tall_smoke_mesh.size = Vector2(1.0, 1.0)
		var shader: Shader = preload("res://src/client/shader_pool.gd").shared(CAMP_SMOKE_SHADER)
		var look: ShaderMaterial = ShaderMaterial.new()
		look.shader = shader

		for key in ["near_grey", "far_grey", "alpha", "waver_m"]:
			look.set_shader_parameter(key, tall_tier(key, 1))

		for key in ["light_grey", "fire_light"]:
			look.set_shader_parameter(key, float(smoke_cfg()[key]))

		_tall_smoke_mesh.material = look

	var plume: GPUParticles3D = GPUParticles3D.new()
	keep_upright(plume)   # QA #111: the kiln's column over a turned piece
	plume.name = "TallSmoke"
	plume.amount = int(tall_tier("amount", tier))
	plume.lifetime = tall_tier("life_s", tier)
	plume.fixed_fps = int(tall_tier("fixed_fps", tier))   # slow, big puffs: a coarse step (interpolated) keeps the warm start as cheap as the near plume's
	plume.interpolate = true
	plume.preprocess = plume.lifetime                      # already a column over the trees when it comes into view
	plume.process_material = _tall_smoke[tier]
	plume.draw_pass_1 = _tall_smoke_mesh
	plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var box: float = tall_tier("view_wide_m", tier)
	plume.visibility_aabb = AABB(Vector3(-box * 0.5, -2.0, -box * 0.5), Vector3(box, tall_tier("view_high_m", tier), box))   # 60 s downwind in a breeze, up over the canopy

	if not register:
		plume.visible = false   # far_smoke.gd shows the nearest few (and restarts them warm)
		return plume

	var live: int = 0

	for ref in _tall_plumes:
		live += 1 if (ref as WeakRef).get_ref() != null else 0

	plume.visible = live < int(tall_tier("max_fires", tier))   # past the cap it starts hidden (no warm start paid); the cap corrects it within a second
	_tall_plumes.append(weakref(plume))
	return plume


# A far campfire's smoke (protocol 114 far_fires, src/client/far_smoke.gd): the same tall column and materials (so the same wind), started hidden.
static func far_smoke_plume(tier: int) -> GPUParticles3D:
	var plume: GPUParticles3D = _tall_smoke_plume(tier, false)
	plume.name = "FarSmoke"
	return plume


# Only the "tall" max_fires lit fires nearest the camera draw their tall plume (once a second, from set_fire_air): a hidden one is not simulated, and
# starts again warm (its preprocess) when it comes back into the nearest few.
static func _cap_tall_plumes() -> void:
	var live: Array = []
	var ranked: Array = []

	for ref in _tall_plumes:
		var plume: GPUParticles3D = (ref as WeakRef).get_ref() as GPUParticles3D

		if plume == null:
			continue

		live.append(ref)
		var camera: Camera3D = plume.get_viewport().get_camera_3d() if plume.is_inside_tree() else null

		if camera != null:   # each plume ranked by its own viewport's camera
			ranked.append([plume.global_position.distance_squared_to(camera.global_position), plume])

	_tall_plumes = live
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var cap: int = int(tall_tier("max_fires", 1))

	for i in range(ranked.size()):
		var plume: GPUParticles3D = ranked[i][1]
		var on: bool = i < cap

		if on != plume.visible:
			plume.visible = on

			if on:
				plume.restart()


static func _ember_sparks(tier: int) -> GPUParticles3D:
	if _embers == null:
		_embers = ParticleProcessMaterial.new()
		_embers.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		_embers.emission_sphere_radius = 0.12
		_embers.direction = Vector3(0.0, 1.0, 0.0)
		_embers.spread = 18.0
		_embers.initial_velocity_min = 0.7
		_embers.initial_velocity_max = 1.6
		_embers.gravity = Vector3(0.0, 0.25, 0.0)          # they keep rising on the heat
		_embers.damping_min = 0.3
		_embers.damping_max = 0.6
		_embers.turbulence_enabled = true
		_embers.turbulence_noise_strength = 0.6
		_embers.turbulence_noise_scale = 0.8
		_embers.scale_min = 0.6
		_embers.scale_max = 1.2
		var fade: Gradient = Gradient.new()
		fade.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
		fade.add_point(0.6, Color(1.0, 1.0, 1.0, 0.8))
		fade.set_color(2, Color(1.0, 1.0, 1.0, 0.0))
		var fade_tex: GradientTexture1D = GradientTexture1D.new()
		fade_tex.gradient = fade
		_embers.color_ramp = fade_tex
		var hue: Gradient = Gradient.new()                     # a random green channel per spark: its own wink phase in the shader
		hue.set_color(0, Color(1.0, 0.0, 1.0, 1.0))
		hue.set_color(1, Color(1.0, 1.0, 1.0, 1.0))
		var hue_tex: GradientTexture1D = GradientTexture1D.new()
		hue_tex.gradient = hue
		_embers.color_initial_ramp = hue_tex
		_ember_mesh = QuadMesh.new()
		_ember_mesh.size = Vector2(0.025, 0.025)
		var shader: Shader = preload("res://src/client/shader_pool.gd").shared(EMBER_SHADER)
		var material: ShaderMaterial = ShaderMaterial.new()
		material.shader = shader
		_ember_mesh.material = material

	var sparks: GPUParticles3D = GPUParticles3D.new()
	sparks.name = "Embers"
	sparks.amount = int(EMBERS_BY_TIER[tier])
	sparks.lifetime = 1.8
	sparks.randomness = 0.6
	sparks.process_material = _embers
	sparks.draw_pass_1 = _ember_mesh
	sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sparks.visibility_aabb = AABB(Vector3(-15.0, 0.0, -15.0), Vector3(30.0, 6.0, 30.0))   # they drift downwind
	return sparks


# Every station's smoke is the campfire's (Dave 3 Dec 2026: "the smoke from the kiln doesnt look the same as the smoke from the fire. it should"):
# the same puffs, shader, colour, rise, fade and wind (set_fire_air aims them), sized by a fire tier. Forges, smithies and smelters smoke as a
# small fire; a kiln as a medium one with the tall column over it (kiln_fire), as a working charcoal kiln smokes. PROVISIONAL (SM-1).
const FORGE_SMOKE_TIER := 1
const KILN_SMOKE_TIER := 2


static func forge_smoke(tier: int) -> GPUParticles3D:
	var plume: GPUParticles3D = _campfire_smoke(tier)
	plume.name = "ForgeSmoke"
	plume.set_meta("tier", tier)
	return plume


static func add_hooks(model: Node3D, fire_node: Variant, smoke: Variant, fx_scale: float = 1.0, plume_tier: int = FORGE_SMOKE_TIER) -> Node3D:
	if fire_node != null and model.get_node_or_null("Light") == null:
		var spot: Vector3 = Vector3(float(fire_node[0]), float(fire_node[1]), float(fire_node[2])) if typeof(fire_node) == TYPE_ARRAY else fire_node
		var light: OmniLight3D = OmniLight3D.new()
		light.name = "Light"
		light.light_color = Color(1.0, 0.55, 0.25)
		light.omni_range = 9.0 * maxf(fx_scale, 0.6)
		light.light_energy = 1.4
		light.shadow_enabled = false
		light.position = spot + Vector3(0.0, 0.25, 0.0)
		light.visible = false
		model.add_child(light)
		FireWeather.register(light, 1.2 * maxf(fx_scale, 0.6))   # reach and halo follow fog and snow (a forge or hearth fire)

		# Dave's "Fire_Coals" is a flat untextured card; swap it for the shared coals and flame tongues at the fire_node marker.
		var card: Node3D = model.find_child("Fire_Coals", true, false) as Node3D

		if card != null:
			card.visible = false

		var flames: Node3D = Node3D.new()
		flames.name = "Flames"
		flames.position = spot
		flames.scale = Vector3.ONE * 1.8 * fx_scale
		var coals: MeshInstance3D = _instance(_coals())
		coals.name = "Coals"
		flames.add_child(coals)
		var tongues: MeshInstance3D = _instance(_flame_cards())
		tongues.name = "Tongues"   # forge_state hides them on a smithy's idle coals
		flames.add_child(tongues)
		model.add_child(flames)

	if smoke != null:
		var at: Vector3 = Vector3(float(smoke[0]), float(smoke[1]), float(smoke[2])) if typeof(smoke) == TYPE_ARRAY else smoke
		var plume: GPUParticles3D = forge_smoke(plume_tier)   # the campfire's size whatever the model's scale: the same smoke
		plume.position = at
		model.add_child(plume)

	return model


# A forge model's fire (add_hooks' flames and smoke) shown or hidden: a Smelter shows it only while lit (Dave 17 Nov 2026: "it needs to show
# no fire when its not lit"). Its Light stays off unless the placed row hands it to the lights list (inventory_view).
static func show_forge_fire(model: Node3D, on: bool) -> void:
	var flames: Node3D = model.get_node_or_null("Flames") as Node3D

	if flames != null:
		flames.visible = on

	var plume: GPUParticles3D = model.get_node_or_null("ForgeSmoke") as GPUParticles3D

	if plume != null:
		plume.visible = on
		plume.emitting = on

	var tall: GPUParticles3D = model.get_node_or_null("ForgeTall") as GPUParticles3D

	if tall != null and not on:   # gone, not hidden: _cap_tall_plumes would show a hidden one again
		model.remove_child(tall)
		tall.queue_free()


# A kiln lit or cold (inventory_view draws it again when that changes): its chimney smoke as a campfire's, with the campfire's tall column over it while lit.
static func kiln_fire(model: Node3D, lit: bool) -> void:
	show_forge_fire(model, lit)
	var plume: GPUParticles3D = model.get_node_or_null("ForgeSmoke") as GPUParticles3D

	if lit and plume != null and model.get_node_or_null("ForgeTall") == null:
		var tall: GPUParticles3D = _tall_smoke_plume(int(plume.get_meta("tier", KILN_SMOKE_TIER)))
		tall.name = "ForgeTall"
		tall.position = plume.position
		model.add_child(tall)


# A smithy's fire by its world row "forge" (Dave 21 Nov 2026: "they should have red coals when idle and flare really bright while making stuff";
# 22 Nov 2026: "the forges and kilns dont really need flames just glowing coals. dim when not busy and glowing really bright while busy"):
# 0 cold (no fuel in its fuel slot), 1 dim red coals (fuel in, idle: no smoke, a dim red glow), 2 the coals glowing really bright (a craft worked
# there: smoke and a bright light). Never flame tongues. Light reach and brightness are PROVISIONAL SF-4.
const SMITHY_GLOW := [[0.0, 0.0], [0.45, 3.5], [3.2, 12.0]]   # [energy, range m] by state
const SMITHY_COLOR := [Color(1.0, 0.3, 0.1), Color(1.0, 0.28, 0.08), Color(1.0, 0.62, 0.28)]
const SMITHY_COALS := [0.0, 0.6, 4.0]   # a model with painted coals (meta coal_glow, the new smithy models): their glow by state
const SMITHY_HEAT := [0.0, 0.55, 2.6]   # the shared coal mesh's brightness (COAL_SHADER heat) by state; 1 is a campfire's coals


static func forge_state(model: Node3D, state: int) -> void:
	state = clampi(state, 0, 2)
	show_forge_fire(model, state == 2)
	var flames: Node3D = model.get_node_or_null("Flames") as Node3D

	if flames != null:
		flames.visible = state >= 1
		var tongues: Node3D = flames.get_node_or_null("Tongues") as Node3D

		if tongues != null:
			tongues.visible = false   # no flames at a smithy, only coals (Dave 22 Nov 2026)

		var coal_bed: GeometryInstance3D = flames.get_node_or_null("Coals") as GeometryInstance3D

		if coal_bed != null:
			coal_bed.set_instance_shader_parameter("heat", float(SMITHY_HEAT[state]))

	for coals in model.get_meta("coal_glow", []):
		(coals as BaseMaterial3D).emission_energy_multiplier = float(SMITHY_COALS[state])

	var light: OmniLight3D = model.get_node_or_null("Light") as OmniLight3D

	if light != null:
		light.light_energy = float(SMITHY_GLOW[state][0])
		light.set_meta("base_energy", light.light_energy)   # the nearest-lights pass flickers it round this
		light.omni_range = float(SMITHY_GLOW[state][1])
		light.set_meta("base_range", light.omni_range)   # FireWeather scales the reach from this in fog and snow
		light.light_color = SMITHY_COLOR[state]


# A smelter's bellows worked (inventory_view._note_store, the row's "bellows"; Dave 21 Nov 2026: "the light should get brighter, the smoke should
# puff and their should be a bellows sound"): its fire light burns brighter for as long as they are worked, and at each stroke the flames leap,
# a puff of smoke goes up and `stroke` is called with where it is (the bellows sound). A Timer in the model beats the strokes, so nothing runs
# per frame and nothing on the server; it goes with the model when the smelter is put out or drawn again. Stopped, all of it goes back.
const BELLOWS_STROKE_S := 1.4   # PROVISIONAL (BW-1, 21 Nov 2026): one push and draw of the bellows
const BELLOWS_LIGHT := 1.8      # PROVISIONAL (BW-2): the fire light's energy while worked, times its calm energy
const BELLOWS_FLAME := 1.35     # PROVISIONAL (BW-3): how far the flames leap at a stroke, times their size


static func show_forge_bellows(model: Node3D, on: bool, stroke: Callable = Callable()) -> void:
	var light: Light3D = model.get_node_or_null("Light") as Light3D

	if light != null:   # inventory_view._update_fire_lights flickers it round its base_energy (1.4 when none is set)
		if on and not light.has_meta("calm_energy"):
			light.set_meta("calm_energy", float(light.get_meta("base_energy", 1.4)))
			light.set_meta("base_energy", float(light.get_meta("calm_energy")) * BELLOWS_LIGHT)
		elif not on and light.has_meta("calm_energy"):
			light.set_meta("base_energy", float(light.get_meta("calm_energy")))
			light.remove_meta("calm_energy")

	var timer: Timer = model.get_node_or_null("BellowsStroke") as Timer

	if not on:
		if timer != null:
			timer.stop()

		var puff: GPUParticles3D = model.get_node_or_null("BellowsPuff") as GPUParticles3D

		if puff != null:
			puff.emitting = false

		return

	if timer == null:
		timer = Timer.new()
		timer.name = "BellowsStroke"
		timer.wait_time = BELLOWS_STROKE_S
		timer.timeout.connect(_bellows_stroke.bind(model, stroke))
		model.add_child(timer)

	if model.is_inside_tree():
		if timer.is_stopped():   # worked by one player and then straight on by another: the beat goes on as it was
			timer.start()
			_bellows_stroke(model, stroke)   # the first stroke at once: the press is answered straight away
	else:
		timer.autostart = true


static func _bellows_stroke(model: Node3D, stroke: Callable) -> void:
	var flames: Node3D = model.get_node_or_null("Flames") as Node3D

	if flames != null and flames.visible:
		if not flames.has_meta("calm_scale"):
			flames.set_meta("calm_scale", flames.scale)

		var calm: Vector3 = flames.get_meta("calm_scale")
		flames.scale = calm * BELLOWS_FLAME
		flames.create_tween().tween_property(flames, "scale", calm, BELLOWS_STROKE_S * 0.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

	var plume: GPUParticles3D = model.get_node_or_null("ForgeSmoke") as GPUParticles3D

	if plume != null and plume.visible:
		var puff: GPUParticles3D = model.get_node_or_null("BellowsPuff") as GPUParticles3D

		if puff == null:   # a short burst of the forge's own smoke from its chimney
			puff = forge_smoke(int(plume.get_meta("tier", FORGE_SMOKE_TIER)))
			puff.name = "BellowsPuff"
			puff.amount = 16   # a burst of the campfire's soft puffs (each only alpha of the full density)
			puff.lifetime = 5.0
			puff.preprocess = 0.0
			puff.one_shot = true
			puff.explosiveness = 0.8
			puff.speed_scale = 1.6
			puff.position = plume.position
			model.add_child(puff)

		puff.restart()

	if stroke.is_valid() and model.is_inside_tree():
		stroke.call(model.global_position)


# --------------------------------------------------------------- chair and bed (where the NPCs sit and sleep)

# A log and timber chair, seat 0.42 m high, about 0.5 m square, back 0.95 m, the person facing -Z (the way the sit pose faces).
static func _chair_mesh() -> ArrayMesh:
	if _cache.has("chair"):
		return _cache["chair"]

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 51
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for x in [-0.21, 0.21]:
		_tube(st, Vector3(x, 0.0, -0.31), Vector3(x, 0.4, -0.29), 0.04, 0.036, _tone(WOOD_DARK, rng, 0.1), 6, rng)
		_tube(st, Vector3(x, 0.0, 0.17), Vector3(x, 1.0, 0.2), 0.04, 0.032, _tone(WOOD_DARK, rng, 0.1), 6, rng)
		_tube(st, Vector3(x, 0.2, -0.3), Vector3(x, 0.2, 0.18), 0.022, 0.022, WOOD, 5, rng)

	for n in range(4):
		_box(st, Vector3(0.0, 0.43, -0.3 + 0.145 * float(n)), Vector3(0.52 + rng.randf_range(-0.02, 0.02), 0.045, 0.13), _tone(WOOD_PALE, rng, 0.08), rng.randf_range(-0.02, 0.02))

	for k in range(3):
		_box(st, Vector3(0.0, 0.62 + 0.16 * float(k), 0.185 + 0.01 * float(k)), Vector3(0.46, 0.09, 0.035), _tone(WOOD, rng, 0.08))

	_tube(st, Vector3(-0.2, 0.2, -0.3), Vector3(0.2, 0.2, -0.3), 0.02, 0.02, WOOD, 5, rng)
	return _finish_cached("chair", st, _solid_material())


static func chair() -> Node3D:
	var root: Node3D = Node3D.new()
	root.add_child(_instance(_chair_mesh()))
	return root


# A plank bed with log rails, a straw tick and a coarse blanket, 0.95 x 2.0 m, 0.25 m high, the head (pillow) toward +Z where the
# lie pose puts the head. The sleeper's origin is under the hips, so the bed is centred on z a little toward the feet.
static func _bed_mesh() -> ArrayMesh:
	if _cache.has("bed"):
		return _cache["bed"]

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 52
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var length: float = 2.0
	var width: float = 0.95

	for x in [-1.0, 1.0]:
		_tube(st, Vector3(x * width * 0.5, 0.16, -length * 0.5 - 0.05), Vector3(x * width * 0.5, 0.16, length * 0.5 - 0.05), 0.055, 0.055, _tone(WOOD_DARK, rng, 0.1), 7, rng)

		for z in [-0.95, 0.9]:
			_tube(st, Vector3(x * width * 0.5, 0.0, z), Vector3(x * width * 0.5, 0.26, z), 0.05, 0.045, _tone(WOOD_DARK, rng, 0.1), 6, rng)

	for n in range(8):
		_box(st, Vector3(0.0, 0.17, -0.93 + 0.25 * float(n)), Vector3(width - 0.04, 0.035, 0.22), _tone(WOOD_PALE, rng, 0.08), rng.randf_range(-0.015, 0.015))

	_blob(st, Vector3(0.0, 0.25, -0.05), Vector3(0.42, 0.075, 0.95), Color(0.66, 0.55, 0.3), rng, 9, 3, 0.07)
	_blob(st, Vector3(0.0, 0.3, -0.38), Vector3(0.4, 0.07, 0.6), Color(0.45, 0.2, 0.15), rng, 9, 3, 0.05)
	_blob(st, Vector3(0.0, 0.31, 0.68), Vector3(0.24, 0.08, 0.15), Color(0.78, 0.74, 0.62), rng, 8, 3, 0.08)
	_box(st, Vector3(0.0, 0.34, -length * 0.5 - 0.0), Vector3(width, 0.38, 0.06), _tone(WOOD_DARK, rng, 0.08))
	_box(st, Vector3(0.0, 0.42, length * 0.5 - 0.05), Vector3(width, 0.5, 0.06), _tone(WOOD_DARK, rng, 0.08))
	return _finish_cached("bed", st, _solid_material())


static func bed() -> Node3D:
	var root: Node3D = Node3D.new()
	root.add_child(_instance(_bed_mesh()))
	return root


# Tool rack, 1.0 x 0.2 x 1.5 m (Kathleen, stage-1 pass): two split-log posts on small feet, two cross rails, pegs standing out of the upper rail
# with an axe-head-and-haft, a hammer and a saw hung from them, a shelf board at the foot.
static func _tool_rack_mesh() -> ArrayMesh:
	if _cache.has("tool_rack"):
		return _cache["tool_rack"]

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 21
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for x in [-0.45, 0.45]:
		_tube(st, Vector3(x, 0.0, 0.0), Vector3(x + rng.randf_range(-0.01, 0.01), 1.5, 0.0), 0.05, 0.042, _tone(WOOD_DARK, rng, 0.1), 6, rng)
		_box(st, Vector3(x, 0.03, 0.0), Vector3(0.1, 0.06, 0.3), WOOD_DARK)

	_box(st, Vector3(0.0, 1.38, 0.0), Vector3(1.0, 0.07, 0.06), WOOD)
	_box(st, Vector3(0.0, 0.95, 0.0), Vector3(1.0, 0.06, 0.06), WOOD)
	_box(st, Vector3(0.0, 0.35, 0.05), Vector3(0.95, 0.04, 0.2), WOOD_PALE)

	for k in range(5):
		_tube(st, Vector3(-0.36 + 0.18 * float(k), 1.38, 0.03), Vector3(-0.36 + 0.18 * float(k), 1.38, 0.13), 0.014, 0.012, WOOD_PALE, 4, rng)

	# an axe hanging by its haft, a mallet and a saw
	_tube(st, Vector3(-0.36, 1.36, 0.14), Vector3(-0.36, 0.95, 0.14), 0.016, 0.014, WOOD, 5, rng)
	_box(st, Vector3(-0.31, 1.0, 0.14), Vector3(0.12, 0.09, 0.03), STONE)
	_tube(st, Vector3(-0.0, 1.36, 0.14), Vector3(0.0, 1.0, 0.14), 0.016, 0.014, WOOD, 5, rng)
	_box(st, Vector3(0.0, 0.98, 0.14), Vector3(0.12, 0.07, 0.07), WOOD_DARK)
	_box(st, Vector3(0.36, 1.1, 0.14), Vector3(0.3, 0.2, 0.01), IRON, 0.0)
	_box(st, Vector3(0.36, 1.23, 0.14), Vector3(0.1, 0.04, 0.03), WOOD)
	return _finish_cached("tool_rack", st, _solid_material())


static func tool_rack() -> Node3D:
	var root: Node3D = Node3D.new()
	root.add_child(_instance(_tool_rack_mesh()))
	return root


# Vice, 0.45 x 0.8 x 0.4 m: a hewn stump bench with a thick wooden screw vice bolted to one edge: two jaws, a long screw through them, a cross handle.
static func _vice_mesh() -> ArrayMesh:
	if _cache.has("vice"):
		return _cache["vice"]

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 27
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_tube(st, Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.72, 0.0), 0.2, 0.17, _tone(WOOD_DARK, rng, 0.1), 8, rng)
	_tube(st, Vector3(0.0, 0.2, 0.0), Vector3(0.0, 0.24, 0.0), 0.215, 0.215, IRON, 8, rng)     # two iron bands round the stump
	_tube(st, Vector3(0.0, 0.55, 0.0), Vector3(0.0, 0.59, 0.0), 0.19, 0.19, IRON, 8, rng)
	_box(st, Vector3(0.52, 0.07, 0.42), Vector3(0.0, 0.755, 0.0), WOOD)                         # a hewn top plank wider than the stump
	_box(st, Vector3(0.07, 0.3, 0.3), Vector3(-0.17, 0.94, 0.0), WOOD_PALE)                      # the fixed jaw
	_box(st, Vector3(0.09, 0.3, 0.3), Vector3(0.06, 0.94, 0.0), WOOD)                            # the moving jaw
	_tube(st, Vector3(-0.17, 0.98, 0.0), Vector3(0.4, 0.98, 0.0), 0.028, 0.028, WOOD_DARK, 6, rng)   # the long wooden screw through both jaws
	_tube(st, Vector3(0.4, 0.98, -0.15), Vector3(0.4, 0.98, 0.15), 0.02, 0.02, WOOD_PALE, 5, rng)    # the cross handle
	_box(st, Vector3(-0.134, 0.9, 0.0), Vector3(0.012, 0.1, 0.24), IRON)                         # iron facing on the fixed jaw
	return _finish_cached("vice", st, _solid_material())


static func vice() -> Node3D:
	var root: Node3D = Node3D.new()
	root.add_child(_instance(_vice_mesh()))
	return root


# What a dead player leaves (age 0 fresh, 1 old): a leather pack slumped on the ground, a scatter of long bones and a few ribs, a rag of cloth.
# Fresh remains are dark, old ones pale and weathered; four stages are cached.
static func remains(age: float) -> Node3D:
	var stage: int = clampi(int(round(age * 3.0)), 0, 3)
	var key: String = "remains_%d" % stage

	if not _cache.has(key):
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = 41
		var st: SurfaceTool = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var k: float = float(stage) / 3.0
		var bone: Color = Color(0.45, 0.38, 0.32).lerp(Color(0.86, 0.83, 0.74), k)
		_blob(st, Vector3(0.1, 0.16, 0.0), Vector3(0.24, 0.16, 0.2), WOOD.darkened(0.15 + 0.2 * (1.0 - k)), rng, 7, 3, 0.12)
		_box(st, Vector3(0.1, 0.21, 0.0), Vector3(0.2, 0.025, 0.1), WOOD_DARK, 0.2)

		for n in range(6):
			var a: float = rng.randf() * TAU
			var at: Vector3 = Vector3(cos(a) * rng.randf_range(0.3, 0.7), 0.025, sin(a) * rng.randf_range(0.2, 0.5))
			var dir: Vector3 = Vector3(cos(a + 1.0), 0.0, sin(a + 1.0)) * rng.randf_range(0.12, 0.2)
			_tube(st, at - dir, at + dir, 0.022, 0.017, _tone(bone, rng, 0.08), 5, rng)
			_blob(st, at + dir, Vector3(0.025, 0.02, 0.025), bone, rng, 5, 2, 0.1)
			_blob(st, at - dir, Vector3(0.025, 0.02, 0.025), bone, rng, 5, 2, 0.1)

		for n in range(5):
			var x: float = -0.45 + 0.07 * float(n)
			_tube(st, Vector3(x, 0.01, -0.12), Vector3(x + 0.02, 0.07, 0.0), 0.013, 0.011, bone, 4, rng)
			_tube(st, Vector3(x + 0.02, 0.07, 0.0), Vector3(x, 0.01, 0.12), 0.011, 0.009, bone, 4, rng)

		_blob(st, Vector3(-0.2, 0.03, 0.3), Vector3(0.14, 0.03, 0.1), Color(0.35, 0.3, 0.26), rng, 6, 2, 0.2)
		_cache[key] = _finish(st, _solid_material())

	var root: Node3D = Node3D.new()
	root.add_child(_instance(_cache[key]))
	return root
