class_name PileLook
extends RefCounted
# The look of a pile of loose bulk items on the ground (Dave 2026-10-23, tech/items/ROCK_PILE_DESIGN.md). The client builds it from the item count
# alone: nothing is sent. 1 to 5 stay single items; 6 or more become a pile. Stone and ore are rock piles (_cone_mesh: a loose spill, then a
# rounded mound; R-RES-ROCK-PILES); sand too, as small packed pieces (Dave 18 Dec 2026). Soil, clay and the like ("pyramid" and "mound" rows) are a heap of lumps, row k from the top holding
# 2k-1 (1, 3, 5, ...), the last row holding what is left. Past MAX_DRAWN pieces the same footprint is drawn with MAX_DRAWN bigger pieces.

const MIN_PILE := 6
const MAX_DRAWN := 400
const ROW_RISE_M := 0.22            # height of one row
const ROW_SPREAD_M := 0.17          # footprint radius per row
const ROCK_R_M := 0.27

# What each kind looks like comes from its items.json "pile" row ("logs": _logs_mesh, "boards": _boards_mesh; the others below): {"shape": "pyramid" | "mound" | "cone" (with "density_kg_m3": a rock pile, rounded and spilled, _cone_mesh), "handful", "color", "rock" (rock size scale), "squash",
# optional "tight" (scales footprint and row rise with the lump size, default 1.0) and "jitter" (lump size spread, default 0.2)}.
# A cone (rock pile) row may also set "spill" {"rock_m": drawn piece size of a small pile, "color": its pieces' grey}, "color2" with "mix" (that share of its pieces take the second colour: ore over its host rock, rust on iron),
# "lumps" (0 smooth stones to about 0.4: each piece is one of LUMP_SHAPES knobbly shapes, built once), "rough" (material roughness, default 1.0)
# and "flat_max" (most pieces that lie as one loose layer, default FLAT_MAX; sand 0: always a packed heap).
# Soil and clay (Dave 2026-10-24): lumps half the size of one dirt clump, packed tight so neighbours overlap.

const PileRules := preload("res://src/shared/pile_rules.gd")
const CONE_SEGMENTS := 18        # round the dark core inside a rock pile
const LUMP_SHAPES := 4           # knobbly piece shapes per "lumps" amount; each piece of a lumpy cone is one of them, turned and scaled as stones are
static var _cache: Dictionary = {}
static var _material: StandardMaterial3D
static var _rough_materials: Dictionary = {}   # roughness -> material, for cone rows with their own "rough"
static var _lump_cache: Dictionary = {}        # "lumps" amount -> Array of LUMP_SHAPES [verts, normals, indices]


# A pile row may set its own "min" (firewood: 2, so every split piece beside the chopping block shows; bug 3, Dave 1 Nov 2026).
static func is_pile(entry: Dictionary, count: int) -> bool:
	return entry.has("pile") and count >= int((entry["pile"] as Dictionary).get("min", MIN_PILE))


# The mesh for `count` of `item_id`; `seed_id` (the world item id) decides rock sizes and tilt. Cached by (kind, count, seed).
# `unit_kg` is one piece's weight (weights.json), which sizes a "cone" pile (PileRules); other shapes ignore it.
static func mesh_for(item_id: String, entry: Dictionary, count: int, seed_id: int, unit_kg: float = 0.0) -> Mesh:
	var key: String = "%s|%d|%d" % [item_id, count, seed_id]

	if _cache.has(key):
		return _cache[key]

	if _cache.size() > 200:
		_cache.clear()

	var kind: Dictionary = entry["pile"]

	if str(kind.get("shape", "")) == "logs":
		var wood: Mesh = _logs_mesh(kind, count, seed_id)
		_cache[key] = wood
		return wood

	if str(kind.get("shape", "")) == "boards":
		var sawn: Mesh = _boards_mesh(kind, count, seed_id)
		_cache[key] = sawn
		return sawn

	if PileRules.is_cone(kind) and unit_kg > 0.0:
		var cone: Mesh = _cone_mesh(kind, count, seed_id, unit_kg)
		_cache[key] = cone
		return cone

	var tint: Array = kind["color"]
	var base_color: Color = Color(float(tint[0]), float(tint[1]), float(tint[2]))
	var rock_scale: float = float(kind["rock"])
	var flat: float = float(kind["squash"])
	var tight: float = float(kind.get("tight", 1.0))
	var jitter: float = float(kind.get("jitter", 0.2))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_id * 2654435761 + 91
	var shown: int = mini(count, MAX_DRAWN)
	var rows: int = ceili(sqrt(float(shown)))
	var grow: float = sqrt(float(count) / float(shown))        # bigger rocks, same footprint, once the pile is too big to draw rock by rock
	var base: SphereMesh = SphereMesh.new()
	base.radial_segments = 7
	base.rings = 4
	var arrays: Array = base.get_mesh_arrays()
	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var colors: PackedColorArray = PackedColorArray()
	var indices: PackedInt32Array = PackedInt32Array()

	# Row k from the top gets its 2k-1 share of the count (scaled when the pile is not a full square), so the pile always tapers.
	var counts: Array = []
	var given: int = 0

	for k in range(1, rows + 1):
		var share: int = int(floor(float(shown) * float(2 * k - 1) / float(rows * rows)))
		counts.append(share)
		given += share

	var extra: int = rows

	while given < shown:
		counts[extra - 1] += 1
		given += 1
		extra = extra - 1 if extra > 1 else rows

	for k in range(1, rows + 1):
		var in_row: int = counts[k - 1]

		if in_row <= 0:
			continue

		var spread: float = ROW_SPREAD_M * tight * sqrt(float(in_row)) * grow
		var y: float = ROW_RISE_M * tight * float(rows - k) * flat * grow

		for i in range(in_row):
			var angle: float = float(i) * 2.39996 + rng.randf() * 0.4
			var radius: float = spread * sqrt((float(i) + 0.5) / float(in_row))
			radius *= 1.0 - 0.15 * float(rows - k) / float(rows)
			var size: float = ROCK_R_M * rock_scale * grow * rng.randf_range(1.0 - jitter, 1.0 + jitter)
			var at: Vector3 = Vector3(cos(angle) * radius, y + size * 0.6, sin(angle) * radius)
			var tilt: Basis = Basis.from_euler(Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU))
			var squash: Basis = tilt * Basis.from_scale(Vector3(size * rng.randf_range(1.0, 1.3), size * flat * 1.2, size * rng.randf_range(1.0, 1.3)))
			var shade: float = rng.randf_range(0.85, 1.12)
			var color: Color = Color(minf(base_color.r * shade, 1.0), minf(base_color.g * shade, 1.0), minf(base_color.b * shade, 1.0))
			var first: int = verts.size()
			var source: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var source_n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]

			for v in range(source.size()):
				verts.append(at + squash * source[v])
				normals.append((tilt * source_n[v]).normalized())
				colors.append(color)

			for index in arrays[Mesh.ARRAY_INDEX]:
				indices.append(first + int(index))

	var out_arrays: Array = []
	out_arrays.resize(Mesh.ARRAY_MAX)
	out_arrays[Mesh.ARRAY_VERTEX] = verts
	out_arrays[Mesh.ARRAY_NORMAL] = normals
	out_arrays[Mesh.ARRAY_COLOR] = colors
	out_arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out_arrays)

	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.roughness = 1.0

	mesh.surface_set_material(0, _material)
	_cache[key] = mesh
	return mesh


# --- Rock piles: stone and every ore (Dave 4 Dec 2026, R-RES-ROCK-PILES) ---
# "the rock piles don't look natural ... a pile can look like you just spilled them on the ground. just make the base of a normal rock pile a
# little larger. maybe 10 in a pile are a single layer with not mud like filling between them ... they should never be a perfect pyramid they
# would be more rounded". Up to FLAT_MAX pieces lie as one loose layer on the ground, lying flat, with ground between them and no core. More
# make a rounded mound (PileRules: flat top, toe at the foot) whose outline is lopsided (a few low waves round it, from the pile's id) with a few
# strays rolled out past the foot; its pieces sit on it at even but jittered spots (no spiral rows) and overlap, so the dark core inside only
# shows as shadow. Nothing new is sent: the client sizes it from the count, as before. Ores use it too, with their own colours and lumps
# (Dave 21 Nov 2026: "ore piles should stackup like stone piles do just with different colors and lumps").
# Look only: a small pile is drawn wider than its true size (the drawn pieces are bigger than real ones so a walker
# notices them, QA #28); the extra width fades as the true size grows. The server keeps the true size.
const FLAT_MAX := 12             # this many pieces or fewer lie as one layer
const SPILL_COVER := 0.45        # share of a one-layer spill's ground the pieces cover
const SPILL_ROCK_M := 0.12       # drawn piece size of a small pile when its row sets no spill rock_m
const SKIN_COVER := 1.8          # mound pieces' summed footprint over the mound's skin: they overlap so the core does not show
const CORE_RINGS := 4


static func _cone_mesh(kind: Dictionary, count: int, seed_id: int, unit_kg: float) -> Mesh:
	var tint: Array = kind["color"]
	var spill: Dictionary = kind.get("spill", {})
	var grey: Array = spill.get("color", tint)   # stone's own darker grey (vertex colours are linear: 0.47 drew near white in the sun, Lane A 2 Dec)
	var base_color: Color = Color(float(grey[0]), float(grey[1]), float(grey[2]))
	var tint2: Array = kind.get("color2", tint)
	var second_color: Color = Color(float(tint2[0]), float(tint2[1]), float(tint2[2]))
	var mix: float = float(kind.get("mix", 0.0))
	var jitter: float = float(kind.get("jitter", 0.2))
	var piece_m: float = float(spill.get("rock_m", SPILL_ROCK_M))
	var max_piece: float = maxf(ROCK_R_M * float(kind.get("rock", 1.0)), piece_m)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_id * 2654435761 + 91
	var wobble: PackedFloat32Array = PackedFloat32Array([rng.randf_range(0.06, 0.1), rng.randf() * TAU, rng.randf_range(0.03, 0.05), rng.randf() * TAU, rng.randf_range(0.02, 0.03), rng.randf() * TAU])   # the edge stays within 18% of the radius
	var shapes: Array = _lump_shapes(float(kind.get("lumps", 0.0)))
	var flat_max: int = int(kind.get("flat_max", FLAT_MAX))   # sand: 0, a packed heap from the first pile (Dave 18 Dec 2026)
	var flat_r: float = _spill_radius(mini(count, flat_max), piece_m)
	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var colors: PackedColorArray = PackedColorArray()
	var indices: PackedInt32Array = PackedInt32Array()
	var pieces: Array = []   # [at Vector3, size float, up Vector3 (the ground or skin under it)]

	if count <= flat_max:
		var strays: int = 1 if count >= 6 else 0
		var placed: Array = []

		for i in range(count):
			var size: float = piece_m * rng.randf_range(1.0 - jitter, 1.0 + jitter)
			var spot: Vector2 = Vector2.ZERO

			for _attempt in range(24):   # loose, not touching much: a piece lands where none lies yet
				var angle: float = rng.randf() * TAU
				var reach: float = flat_r * _wobble(wobble, angle) * (rng.randf_range(1.15, 1.5) if i >= count - strays else sqrt(rng.randf()))
				spot = Vector2(cos(angle) * reach, sin(angle) * reach)
				var clear: bool = true

				for other in placed:
					if spot.distance_to(other) < piece_m * 0.85:
						clear = false
						break

				if clear:
					break

			placed.append(spot)
			pieces.append([Vector3(spot.x, size * 0.5, spot.y), size, Vector3.UP])
	else:
		var radius: float = sqrt(pow(PileRules.pile_radius(count, unit_kg, float(kind["density_kg_m3"])), 2.0) + flat_r * flat_r)
		var height: float = minf(PileRules.pile_height(radius), float(count) * pow(piece_m, 3.0) * 0.5 / (PileRules.BELL_VOLUME * radius * radius))   # a small heap holds only its drawn pieces: low and flat at 13, rounded by about 30
		var shown: int = mini(count, MAX_DRAWN)
		var strays: int = clampi(int(shown / 12.0), 1, 24)
		var body: int = shown - strays
		var skin: float = PI * radius * sqrt(radius * radius + 1.44 * height * height)
		var grown: float = maxf(piece_m, minf(max_piece, piece_m * pow(float(count) / float(maxi(flat_max, FLAT_MAX)), 1.0 / 3.0)))   # pieces grow from the spill's size, so the 13th stone does not swap them all for bigger ones (gate review #2237); from FLAT_MAX even when flat_max is 0, so a small sand heap keeps its 5 cm pieces (review #2770)
		var size_base: float = clampf(sqrt(skin * SKIN_COVER / float(body)), minf(piece_m * 0.7, max_piece), grown)
		var spacing: float = sqrt(PI / float(body))   # between neighbours on the unit disc

		for i in range(body):
			var t: float = sqrt((float(i) + rng.randf()) / float(body))
			var angle: float = float(i) * 2.39996 + (rng.randf() - 0.5) * spacing / maxf(t, spacing) * 2.0
			var size: float = size_base * rng.randf_range(1.0 - jitter, 1.0 + jitter)
			var out_r: float = radius * _wobble(wobble, angle)
			var slope: float = height * PI / (2.0 * out_r) * sin(PI * t)
			var up: Vector3 = Vector3(cos(angle) * slope, 1.0, sin(angle) * slope).normalized()
			var at: Vector3 = Vector3(cos(angle) * out_r * t, height * PileRules.profile(t), sin(angle) * out_r * t) - up * size * 0.3
			at.y = maxf(at.y, size * 0.5)
			pieces.append([at, size, up])

		for i in range(strays):   # rolled out past the foot
			var angle: float = rng.randf() * TAU
			var size: float = size_base * rng.randf_range(0.6, 1.0)
			var reach: float = radius * minf(_wobble(wobble, angle) * rng.randf_range(1.0, 1.15), 1.18) + size * 0.3   # the drawn edge stays near the server's (a building stops a pile there)
			pieces.append([Vector3(cos(angle) * reach, size * 0.5, sin(angle) * reach), size, Vector3.UP])

		# The core: the same lopsided mound a little inside the pieces, dark so a gap reads as shadow. A heap under one and a half pieces high has none.
		if height > size_base * 1.5:
			var core_color: Color = base_color * 0.45
			core_color.a = 1.0
			var rings: Array = []

			for ring in range(CORE_RINGS + 1):
				var t: float = float(ring) / float(CORE_RINGS)
				var row: Array = []

				for s in range(CONE_SEGMENTS):
					var angle: float = TAU * float(s) / float(CONE_SEGMENTS)
					var out_r: float = radius * 0.85 * _wobble(wobble, angle)
					var slope: float = height * 0.8 * PI / (2.0 * out_r) * sin(PI * t)
					row.append([Vector3(cos(angle) * out_r * t, height * 0.8 * PileRules.profile(t), sin(angle) * out_r * t), Vector3(cos(angle) * slope, 1.0, sin(angle) * slope).normalized()])

				rings.append(row)

			for ring in range(CORE_RINGS):
				for s in range(CONE_SEGMENTS):
					var u0: Array = rings[ring][s]
					var u1: Array = rings[ring][(s + 1) % CONE_SEGMENTS]
					var l0: Array = rings[ring + 1][s]
					var l1: Array = rings[ring + 1][(s + 1) % CONE_SEGMENTS]

					for corner in [u0, l0, l1, u0, l1, u1]:   # clockwise seen from outside (Godot's front face), as the cone core was
						indices.append(verts.size())
						verts.append(corner[0])
						normals.append(corner[1])
						colors.append(core_color)

	for piece in pieces:
		var at: Vector3 = piece[0]
		var size: float = piece[1]
		var up: Vector3 = piece[2]
		# Lying on what is under it: turned about the up, tipped a little, never stood on edge.
		var lie: Basis = Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_euler(Vector3(rng.randf_range(-0.25, 0.25), 0.0, rng.randf_range(-0.25, 0.25)))
		var squash: Basis = lie * Basis.from_scale(Vector3(size * rng.randf_range(1.0, 1.3), size * 0.8, size * rng.randf_range(1.0, 1.3)))
		var shade: float = rng.randf_range(0.75, 1.2)
		var piece_color: Color = second_color if mix > 0.0 and rng.randf() < mix else base_color
		var color: Color = Color(minf(piece_color.r * shade, 1.0), minf(piece_color.g * shade, 1.0), minf(piece_color.b * shade, 1.0))
		var shape: Array = shapes[rng.randi() % shapes.size()] if shapes.size() > 1 else shapes[0]
		var source: PackedVector3Array = shape[0]
		var source_n: PackedVector3Array = shape[1]
		var first: int = verts.size()

		for v in range(source.size()):
			verts.append(at + squash * source[v])
			normals.append((lie * source_n[v]).normalized())
			colors.append(color)

		for index in shape[2]:
			indices.append(first + int(index))

	var out_arrays: Array = []
	out_arrays.resize(Mesh.ARRAY_MAX)
	out_arrays[Mesh.ARRAY_VERTEX] = verts
	out_arrays[Mesh.ARRAY_NORMAL] = normals
	out_arrays[Mesh.ARRAY_COLOR] = colors
	out_arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out_arrays)
	mesh.surface_set_material(0, _cone_material(float(kind.get("rough", 1.0))))
	return mesh


# The radius of a one-layer spill of `count` pieces `piece_m` across covering SPILL_COVER of its ground (10 fist stones: about 33 cm).
static func _spill_radius(count: int, piece_m: float) -> float:
	return sqrt(float(count) * 0.785 * piece_m * piece_m / (SPILL_COVER * PI))


# How far out the pile's edge lies at `angle`, as a share of its radius: three low waves from the pile's id, so no pile is round.
static func _wobble(w: PackedFloat32Array, angle: float) -> float:
	return 1.0 + w[0] * cos(angle - w[1]) + w[2] * cos(2.0 * angle - w[3]) + w[4] * cos(3.0 * angle - w[5])


static func _cone_material(rough: float) -> StandardMaterial3D:
	if rough >= 1.0:
		if _material == null:
			_material = StandardMaterial3D.new()
			_material.vertex_color_use_as_albedo = true
			_material.roughness = 1.0

		return _material

	if not _rough_materials.has(rough):
		var m: StandardMaterial3D = StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.roughness = rough
		_rough_materials[rough] = m

	return _rough_materials[rough]


# The piece shapes of a rock pile: the 7 x 4 sphere stones have always used (lumps 0, one shape), or LUMP_SHAPES knobbly ones with each point
# pushed in or out by a few low waves over the sphere. The push depends only on the point, so the sphere's seam points stay joined; normals
# are rebuilt from the faces and shared across the seam. Built once per amount, so a lumpy pile costs the same per piece as a stone one.
static func _lump_shapes(lumps: float) -> Array:
	if _lump_cache.has(lumps):
		return _lump_cache[lumps]

	var base: SphereMesh = SphereMesh.new()
	base.radial_segments = 7
	base.rings = 4
	var arrays: Array = base.get_mesh_arrays()
	var sphere_v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var sphere_n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var sphere_i: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var shapes: Array = []

	if lumps <= 0.0:
		shapes.append([sphere_v, sphere_n, sphere_i])
		_lump_cache[lumps] = shapes
		return shapes

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7741

	for k in range(LUMP_SHAPES):
		var waves: Array = []

		for w in range(3):
			waves.append([Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)).normalized() * rng.randf_range(2.0, 4.0), rng.randf() * TAU])

		var moved: PackedVector3Array = PackedVector3Array()

		for p in sphere_v:
			var push: float = 0.0

			for wave in waves:
				push += sin((wave[0] as Vector3).dot(p * 2.0) + float(wave[1]))

			moved.append(p * (1.0 + lumps * push / 3.0))

		var by_point: Dictionary = {}   # rounded point -> summed face normal, so the seam's twin points share one normal

		for t in range(0, sphere_i.size(), 3):
			var a: Vector3 = moved[sphere_i[t]]
			var face: Vector3 = (moved[sphere_i[t + 1]] - a).cross(moved[sphere_i[t + 2]] - a)

			for c in range(3):
				var at_key: Vector3i = Vector3i((moved[sphere_i[t + c]] * 1000.0).round())
				by_point[at_key] = by_point.get(at_key, Vector3.ZERO) + face

		var moved_n: PackedVector3Array = PackedVector3Array()

		for v in range(moved.size()):
			var sum: Vector3 = by_point.get(Vector3i((moved[v] * 1000.0).round()), Vector3.ZERO)
			var n: Vector3 = sum.normalized() if sum.length_squared() > 0.0 else sphere_n[v]

			if n.dot(sphere_n[v]) < 0.0:
				n = -n   # the faces' winding is the mesh's own; keep every normal pointing out

			moved_n.append(n)

		shapes.append([moved, moved_n, sphere_i])

	_lump_cache[lumps] = shapes
	return shapes


# --- Split firewood and wooden blocks (Dave 2 Nov 2026: they looked like little brown balls) ---
# A stack of split-log pieces like a woodpile: each piece is a half-cylinder (round bark side up, flat cut side down) with pale cut ends, or for a
# whole round (kind "round": true) a short full cylinder. Pieces lie side by side along z in a triangular stack (a bottom layer of up to W, one fewer each layer up);
# more than one stack's worth makes several stacks in a grid. From items.json "pile": {"shape": "logs", "color" (bark), "len", "radius", "round" (optional)}.
const LOG_ARC := 6
const LOG_STACK_W := 6
const LOG_PALE := Color(0.84, 0.70, 0.50)
static var _logs_material: StandardMaterial3D


static func _logs_mesh(kind: Dictionary, count: int, seed_id: int) -> Mesh:
	var bark_tint: Array = kind["color"]
	var bark: Color = Color(float(bark_tint[0]), float(bark_tint[1]), float(bark_tint[2]))
	var length: float = float(kind.get("len", 0.4))
	var radius: float = float(kind.get("radius", 0.065))
	var full: bool = bool(kind.get("round", false))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_id * 2654435761 + 17
	var shown: int = mini(count, MAX_DRAWN)
	var width: int = LOG_STACK_W
	var per_stack: int = (width * (width + 1)) >> 1
	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var colors: PackedColorArray = PackedColorArray()
	var indices: PackedInt32Array = PackedInt32Array()
	var left: int = shown
	var stack: int = 0
	var stack_w: float = float(width) * 2.0 * radius + 0.1

	while left > 0:
		var here: int = mini(left, per_stack)
		var w: int = width if here > ((width * (width - 1)) >> 1) else maxi(1, int(ceil((sqrt(8.0 * float(here) + 1.0) - 1.0) / 2.0)))   # a small last stack is only as wide as it needs
		var origin: Vector3 = Vector3(float(floori(float(stack) / 3.0)) * (length + 0.08), 0.0, float(stack % 3) * stack_w)
		var placed: int = 0
		var layer: int = 0

		while placed < here:
			var in_layer: int = mini(w - layer, here - placed)

			for i in range(in_layer):
				var z: float = (float(i) - float(in_layer - 1) * 0.5) * (2.0 * radius * 1.04)
				var y: float = float(layer) * radius * 0.95
				var jitter: Vector3 = Vector3(rng.randf_range(-0.03, 0.03), 0.0, rng.randf_range(-0.004, 0.004))
				var tone: float = rng.randf_range(0.85, 1.12)
				var piece_bark: Color = Color(minf(bark.r * tone, 1.0), minf(bark.g * tone, 1.0), minf(bark.b * tone, 1.0))
				_add_piece(verts, normals, colors, indices, origin + Vector3(0.0, y, z) + jitter, rng.randf_range(-0.12, 0.12), length * rng.randf_range(0.9, 1.1), radius * rng.randf_range(0.9, 1.1), piece_bark, full)

			placed += in_layer
			layer += 1

		left -= here
		stack += 1

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	if _logs_material == null:
		_logs_material = StandardMaterial3D.new()
		_logs_material.vertex_color_use_as_albedo = true
		_logs_material.roughness = 1.0
		_logs_material.cull_mode = BaseMaterial3D.CULL_DISABLED   # thin pieces seen from any side; the winding does not matter

	mesh.surface_set_material(0, _logs_material)
	return mesh


# One piece lying along x: the arc of its round side in bark colour and pale cut ends. Half: flat side down at `at`.y; full: a round resting on it.
static func _add_piece(verts: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, indices: PackedInt32Array, at: Vector3, yaw: float, length: float, radius: float, bark: Color, full: bool) -> void:
	var steps: int = LOG_ARC * 2 if full else LOG_ARC
	var sweep: float = TAU if full else PI
	var lift: float = radius if full else 0.0
	var turn: Basis = Basis(Vector3.UP, yaw)
	var arc: Array = []

	for i in range(steps + 1):
		var a: float = sweep * float(i) / float(steps)
		arc.append(Vector2(sin(a) * radius + lift, cos(a) * radius))   # (y, z)

	var half: float = length * 0.5

	for i in range(steps):
		var p0: Vector2 = arc[i]
		var p1: Vector2 = arc[i + 1]
		var first: int = verts.size()
		var n0: Vector3 = turn * Vector3(0.0, p0.x - lift, p0.y).normalized()
		var n1: Vector3 = turn * Vector3(0.0, p1.x - lift, p1.y).normalized()

		for corner in [[-half, p0, n0], [half, p0, n0], [half, p1, n1], [-half, p1, n1]]:
			verts.append(at + turn * Vector3(float(corner[0]), (corner[1] as Vector2).x, (corner[1] as Vector2).y))
			normals.append(corner[2])
			colors.append(bark)

		indices.append_array([first, first + 1, first + 2, first, first + 2, first + 3])

	for end in [-half, half]:
		var centre: int = verts.size()
		verts.append(at + turn * Vector3(float(end), lift, 0.0))
		normals.append(turn * Vector3(signf(float(end)), 0.0, 0.0))
		colors.append(LOG_PALE)

		for i in range(steps + 1):
			verts.append(at + turn * Vector3(float(end), (arc[i] as Vector2).x, (arc[i] as Vector2).y))
			normals.append(turn * Vector3(signf(float(end)), 0.0, 0.0))
			colors.append(LOG_PALE)

		for i in range(steps):
			indices.append_array([centre, centre + 1 + i, centre + 2 + i])


# --- Sawn boards (Dave 21 Nov 2026: "dropped hardwood boards ... should look like 8ft long boards") ---
# A neat lumber stack: boards lie flat side by side, BOARD_ROW to a layer, each layer on the one below, ends a little staggered; past
# BOARD_LAYERS layers a new stack starts beside it. From items.json "pile": {"shape": "boards", "color", "len", "width", "thick"}.
# Each board is one box of 12 triangles with pale cut ends.
const BOARD_ROW := 4
const BOARD_LAYERS := 10
const BOARD_PALE := Color(0.86, 0.74, 0.56)
const BOARD_FLOOR := -0.12   # the bottom board on the drawn ground: loose items are set 0.12 m over it (InventoryView._snap_loose)


static func _boards_mesh(kind: Dictionary, count: int, seed_id: int) -> Mesh:
	var tint: Array = kind["color"]
	var wood: Color = Color(float(tint[0]), float(tint[1]), float(tint[2]))
	var length: float = float(kind["len"])
	var width: float = float(kind["width"])
	var thick: float = float(kind["thick"])
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_id * 2654435761 + 23
	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var colors: PackedColorArray = PackedColorArray()
	var indices: PackedInt32Array = PackedInt32Array()
	var per_stack: int = BOARD_ROW * BOARD_LAYERS

	for n in range(mini(count, MAX_DRAWN)):
		var stack: int = floori(float(n) / float(per_stack))
		var layer: int = floori(float(n % per_stack) / float(BOARD_ROW))
		var row: int = n % BOARD_ROW
		var z: float = float(stack) * (float(BOARD_ROW) * width + 0.15) + (float(row) - float(BOARD_ROW - 1) * 0.5) * (width + 0.006)
		var at: Vector3 = Vector3(rng.randf_range(-0.06, 0.06), BOARD_FLOOR + (float(layer) + 0.5) * thick, z)
		var tone: float = rng.randf_range(0.88, 1.1)
		_add_board(verts, normals, colors, indices, at, rng.randf_range(-0.012, 0.012), Vector3(length, thick, width), Color(minf(wood.r * tone, 1.0), minf(wood.g * tone, 1.0), minf(wood.b * tone, 1.0)))

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	if _logs_material == null:
		_logs_material = StandardMaterial3D.new()
		_logs_material.vertex_color_use_as_albedo = true
		_logs_material.roughness = 1.0
		_logs_material.cull_mode = BaseMaterial3D.CULL_DISABLED

	mesh.surface_set_material(0, _logs_material)
	return mesh


# One board centred on `at`, its length along x turned by `yaw`: six faces, the two ends pale.
static func _add_board(verts: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, indices: PackedInt32Array, at: Vector3, yaw: float, dims: Vector3, wood: Color) -> void:
	var turn: Basis = Basis(Vector3.UP, yaw)
	var h: Vector3 = dims * 0.5

	for axis in 3:
		for side in [-1.0, 1.0]:
			var normal: Vector3 = Vector3.ZERO
			normal[axis] = side
			var u: Vector3 = Vector3.ZERO
			var v: Vector3 = Vector3.ZERO
			u[(axis + 1) % 3] = h[(axis + 1) % 3]
			v[(axis + 2) % 3] = h[(axis + 2) % 3]
			var centre: Vector3 = normal * h[axis]
			var first: int = verts.size()

			for corner in [-u - v, u - v, u + v, -u + v]:
				verts.append(at + turn * (centre + corner))
				normals.append(turn * normal)
				colors.append(BOARD_PALE if axis == 0 else wood)

			indices.append_array([first, first + 1, first + 2, first, first + 2, first + 3] if side > 0.0 else [first, first + 2, first + 1, first, first + 3, first + 2])
