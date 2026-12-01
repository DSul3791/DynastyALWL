extends RefCounted

# Hair sized to the head it sits on (Dave 1 Dec 2026: "the head is still clipping through the hair. can we make the hair models just a little bigger than the heads
# dynamically so it doesnt matter if they change their character build settings"; "simply size the hair dynamically when they create the character").
#
# The hair glbs are fitted to Body 1's bare head (tools/hair/prepare_hair.py) and carried onto the other bodies by a box fit (body_models.gd hair_fit), so on Body B,
# on Slayer Steve and under the Build, Ears, Brow and Jaw sliders the head came through the hair (measured 1 Dec 2026: up to 4 mm on Body B, 10 mm with the
# ears and build sliders, 20 to 39 mm on Steve). Now each body measures its own head as it is drawn, with its sliders, and every hair point under that head is
# pushed straight out from the head's middle to GAP above it. Hair already clear of the head is left exactly as made. Nothing is saved: the fit is worked out
# again from the character's own sliders whenever the body is built or a slider moves, so old characters are fitted the same way.
#
# The head is kept as a grid of directions from the head's middle (BINS rows from the top down, 2 x BINS round): the furthest head or neck point in each direction.
# dynasty_shapes.gd makes it on its worker with each shape's own reach (room()); head_grid() adds the body's slider weights; fitted() moves the hair.

const BINS := 48
const GAP := 0.005         # metres of air between the skin and the hair (the hair glbs were made 4 mm out from Body 1's scalp)
const META := "hair_room"  # on the shaped body mesh (dynasty_shapes.gd _finish)


static func bin_of(dir: Vector3) -> int:
	var row: int = clampi(int(acos(clampf(dir.y, -1.0, 1.0)) / PI * BINS), 0, BINS - 1)
	var col: int = clampi(int((atan2(dir.x, dir.z) + PI) / TAU * 2 * BINS), 0, 2 * BINS - 1)
	return row * 2 * BINS + col


static func _empty() -> PackedFloat32Array:
	var grid: PackedFloat32Array = PackedFloat32Array()
	grid.resize(BINS * 2 * BINS)
	grid.fill(0.0)
	return grid


# On the shapes worker: the head's reach in each direction from `centre` for the head and neck vertices `picks` of `verts`, and for each shape (`shapes`: name ->
# that shape's whole vertex copy) how far a weight of +1 reaches further out ("out") and -1 ("in"). The neck vertices (`neck`, a part of `picks`) also keep how far
# they are from the neck's middle line (`neck_from` to `neck_to`), as the Neck slider thickens the neck round it ("neck_r", "neck_d"). `into` gathers several surfaces.
static func room(verts: PackedVector3Array, picks: PackedInt32Array, neck: PackedInt32Array, shapes: Dictionary, centre: Vector3, neck_from: Vector3, neck_to: Vector3, into: Dictionary) -> void:
	if not into.has("base"):
		into["centre"] = centre
		into["base"] = _empty()
		into["neck_r"] = _empty()
		into["neck_d"] = _empty()
		into["out"] = {}
		into["in"] = {}

	var base: PackedFloat32Array = into["base"]

	for v in picks:
		var off: Vector3 = verts[v] - centre
		var r: float = off.length()

		if r > 1e-6:
			var b: int = bin_of(off / r)
			base[b] = maxf(base[b], r)

	into["base"] = base
	var neck_r: PackedFloat32Array = into["neck_r"]
	var neck_d: PackedFloat32Array = into["neck_d"]
	var axis: Vector3 = neck_to - neck_from

	for v in neck:
		var off: Vector3 = verts[v] - centre
		var r: float = off.length()

		if r > 1e-6:
			var b: int = bin_of(off / r)
			var t: float = clampf((verts[v] - neck_from).dot(axis) / maxf(axis.length_squared(), 1e-9), 0.0, 1.0)
			neck_r[b] = maxf(neck_r[b], r)
			neck_d[b] = maxf(neck_d[b], (verts[v] - (neck_from + axis * t)).length())

	into["neck_r"] = neck_r
	into["neck_d"] = neck_d

	for shape_name in shapes:
		var moved: PackedVector3Array = shapes[shape_name]
		var out: PackedFloat32Array = into["out"].get(shape_name, _empty())
		var inn: PackedFloat32Array = into["in"].get(shape_name, _empty())
		var any: bool = into["out"].has(shape_name)

		for v in picks:
			var push: Vector3 = moved[v] - verts[v]

			if push.length_squared() < 1e-12:
				continue

			var off: Vector3 = verts[v] - centre
			var r: float = off.length()

			if r < 1e-6:
				continue

			var b: int = bin_of(off / r)
			# The point's own reach at weight +1 and at -1, past the base reach of its direction (the shapes are linear in the weight).
			out[b] = maxf(out[b], (off + push).length() - base[b])
			inn[b] = maxf(inn[b], (off - push).length() - base[b])
			any = true

		if any:
			into["out"][shape_name] = out
			into["in"][shape_name] = inn


# The head's reach in each direction with these slider weights (shape name -> weight): each direction's base reach plus the furthest any weighted shape takes a
# point past it, and the neck thickened by `neck_scale` (the Neck slider's scale over the Head slider's: the hair rides on the head), then widened by one direction
# each way (a point a shape moves may cross into its neighbour, and the hair's points sit between the head's).
static func head_grid(room_data: Dictionary, weights: Dictionary, neck_scale: float = 1.0) -> PackedFloat32Array:
	var base: PackedFloat32Array = room_data["base"]
	var reach: PackedFloat32Array = base.duplicate()

	if neck_scale > 1.0:
		var neck_r: PackedFloat32Array = room_data["neck_r"]
		var neck_d: PackedFloat32Array = room_data["neck_d"]

		for b in range(reach.size()):
			if neck_r[b] > 0.0:
				reach[b] = maxf(reach[b], neck_r[b] + (neck_scale - 1.0) * neck_d[b])

	for shape_name in weights:
		var w: float = float(weights[shape_name])

		if absf(w) < 0.001 or not room_data["out"].has(shape_name):
			continue

		var extra: PackedFloat32Array = room_data["out" if w > 0.0 else "in"][shape_name]

		for b in range(reach.size()):
			if base[b] > 0.0:
				reach[b] += maxf(extra[b] * absf(w), 0.0)

	var cols: int = 2 * BINS
	var across: PackedFloat32Array = _empty()      # widened round first, then up and down

	for row in range(BINS):
		for col in range(cols):
			var at: int = row * cols
			across[at + col] = maxf(reach[at + col], maxf(reach[at + posmod(col - 1, cols)], reach[at + posmod(col + 1, cols)]))

	var grid: PackedFloat32Array = across.duplicate()

	for row in range(BINS):
		for col in range(cols):
			if row > 0:
				grid[row * cols + col] = maxf(grid[row * cols + col], across[(row - 1) * cols + col])

			if row < BINS - 1:
				grid[row * cols + col] = maxf(grid[row * cols + col], across[(row + 1) * cols + col])

	return grid


# A hair mesh's points as seen from the head's middle, made once per style, mesh and body model. `to_body`: hair mesh space -> body mesh space (metres); `lods`: each
# surface's LOD index lists (dynasty_shapes.gd source_lods), kept on the fitted copy (its points keep their order).
static func prepare(mesh: ArrayMesh, to_body: Transform3D, centre: Vector3, lods: Array) -> Dictionary:
	var parts: Array = []

	for s in range(mesh.get_surface_count()):
		var arrays: Array = mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var dirs: PackedVector3Array = PackedVector3Array()
		var radius: PackedFloat32Array = PackedFloat32Array()
		var by_bin: Dictionary = {}       # direction -> the points in it
		var inner: Dictionary = {}        # direction -> the hair's nearest point to the middle
		dirs.resize(verts.size())
		radius.resize(verts.size())

		for v in range(verts.size()):
			var off: Vector3 = to_body * verts[v] - centre
			var r: float = off.length()
			var dir: Vector3 = off / r if r > 1e-6 else Vector3.UP
			var b: int = bin_of(dir)
			dirs[v] = dir
			radius[v] = r

			if not by_bin.has(b):
				by_bin[b] = PackedInt32Array()
				inner[b] = r

			var list: PackedInt32Array = by_bin[b]
			list.append(v)
			by_bin[b] = list
			inner[b] = minf(inner[b], r)

		parts.append({"arrays": arrays, "dirs": dirs, "radius": radius, "by_bin": by_bin, "inner": inner,
			"primitive": mesh.surface_get_primitive_type(s), "material": mesh.surface_get_material(s), "lods": lods[s] if s < lods.size() else {}})

	return {"source": mesh, "to_body": to_body, "from_body": to_body.affine_inverse(), "centre": centre, "parts": parts}


# The hair mesh with every point the head would come through pushed out to GAP above the head (`grid`, head_grid()); the made mesh itself when none is.
static func fitted(prep: Dictionary, grid: PackedFloat32Array) -> ArrayMesh:
	var moves: Array = []        # per surface: point index -> its new place (hair mesh space)
	var any: bool = false
	var centre: Vector3 = prep["centre"]
	var from_body: Transform3D = prep["from_body"]

	for part in prep["parts"]:
		var move: Dictionary = {}

		for b in part["inner"]:
			var need: float = grid[b] + GAP

			if grid[b] <= 0.0 or float(part["inner"][b]) >= need:
				continue

			for v in part["by_bin"][b]:
				if part["radius"][v] < need:
					move[v] = from_body * (centre + (part["dirs"][v] as Vector3) * need)

		any = any or not move.is_empty()
		moves.append(move)

	if not any:
		return prep["source"]

	var out: ArrayMesh = ArrayMesh.new()

	for s in range(prep["parts"].size()):
		var part: Dictionary = prep["parts"][s]
		var arrays: Array = (part["arrays"] as Array).duplicate()
		var verts: PackedVector3Array = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()

		for v in moves[s]:
			verts[v] = moves[s][v]

		arrays[Mesh.ARRAY_VERTEX] = verts
		out.add_surface_from_arrays(part["primitive"], arrays, [], part["lods"])
		out.surface_set_material(s, part["material"])

	return out
