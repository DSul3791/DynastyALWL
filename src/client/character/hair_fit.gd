extends RefCounted

# Hair sized to the head it sits on (Dave 1 Dec 2026: "the head is still clipping through the hair. can we make the hair models just a little bigger than the heads
# dynamically so it doesnt matter if they change their character build settings"; "simply size the hair dynamically when they create the character").
#
# The hair glbs are fitted to Body 1's bare head (tools/hair/prepare_hair.py) and carried onto the other bodies by a box fit (body_models.gd hair_fit), so on Body B,
# on Slayer Steve and under the Build, Ears, Brow and Jaw sliders the head came through the hair (measured 1 Dec 2026: up to 4 mm on Body B, 10 mm with the
# ears and build sliders, 20 to 39 mm on Steve). Now each body measures its own head as it is drawn, with its sliders, and every hair point under that head is
# moved straight out from the head's middle until it sits GAP above it. Hair already clear of the head is left exactly as made. Nothing is saved: the fit is worked out
# again from the character's own sliders whenever the body is built or a slider moves, so old characters are fitted the same way.
#
# The head is kept as a grid of directions from the head's middle (BINS rows from the top down, 2 x BINS round): the furthest head point in each direction.
# dynasty_shapes.gd keeps the head's points and each shape's moves (room()); head_grid() moves them by the body's slider weights; fitted() moves the hair.

const BINS := 64        # about 2.8 degrees: 5 mm on a head (checked offline 1 Dec 2026 against a 128 grid, every body, style and the head sliders at 3/4: clear)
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


# On the shapes worker: the head's points (`picks` of `verts`) as offsets from `centre`, and for each shape (`shapes`: name -> that shape's whole vertex copy) the
# points it moves and by how much at a weight of 1. `into` gathers several surfaces. Only the head: the neck is not round about the head's middle (the jaw overhangs it,
# a long style hangs beside it), and the hair glbs were made clear of Body A's and Body B's necks (tools/hair/prepare_hair.py).
static func room(verts: PackedVector3Array, picks: PackedInt32Array, shapes: Dictionary, centre: Vector3, into: Dictionary) -> void:
	if not into.has("off"):
		into["centre"] = centre
		into["off"] = PackedVector3Array()
		into["moves"] = {}

	var off: PackedVector3Array = into["off"]
	var first: int = off.size()

	for v in picks:
		off.append(verts[v] - centre)

	into["off"] = off

	for shape_name in shapes:
		var moved: PackedVector3Array = shapes[shape_name]
		var move: Dictionary = into["moves"].get(shape_name, {"at": PackedInt32Array(), "push": PackedVector3Array()})
		var at: PackedInt32Array = move["at"]
		var push: PackedVector3Array = move["push"]

		for k in range(picks.size()):
			var d: Vector3 = moved[picks[k]] - verts[picks[k]]

			if d.length_squared() > 1e-12:
				at.append(first + k)
				push.append(d)

		if not at.is_empty():
			into["moves"][shape_name] = {"at": at, "push": push}


# The head's reach in each direction from its middle with these slider weights (shape name -> weight): the furthest of its points, each moved by the weighted shapes.
static func head_grid(room_data: Dictionary, weights: Dictionary) -> PackedFloat32Array:
	var points: PackedVector3Array = (room_data["off"] as PackedVector3Array).duplicate()

	for shape_name in weights:
		var w: float = float(weights[shape_name])

		if absf(w) < 0.001 or not room_data["moves"].has(shape_name):
			continue

		var at: PackedInt32Array = room_data["moves"][shape_name]["at"]
		var push: PackedVector3Array = room_data["moves"][shape_name]["push"]

		for k in range(at.size()):
			points[at[k]] += push[k] * w

	var grid: PackedFloat32Array = _empty()

	for p in points:
		var r: float = p.length()

		if r > 1e-6:
			var b: int = bin_of(p / r)
			grid[b] = maxf(grid[b], r)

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


# The hair mesh moved out wherever the head (`grid`, head_grid()) would come through it: in each direction the whole hair there moves out by what its innermost point
# lacks to sit GAP above the head, so the dark cap stays under the curls and every lock keeps its shape and layers. The lift fades into the next directions
# (SPREAD), so the hair has no step. The made mesh itself when nothing needs to move.
const SPREAD := [0.7, 0.45, 0.2]       # a lift's share kept one, two and three directions away
# The hem (coordinator 11 Dec 2026, Lane A picture of a half-orc's nape: "torn dark tufts with skin holes between them hang on the neck", "side flares stick out
# past the ears"): low on the head (direction under HEM_UP from the middle), hair that would have to move out more than HEM_LIFT to clear a thick neck or jaw is
# cut away instead, so the hair ends in a clean line where it meets the skin. Bodies A and B and the slim bodies lift less than this, so they keep every lock.
const HEM_LIFT := 0.012
const HEM_UP := 0.15


static func fitted(prep: Dictionary, grid: PackedFloat32Array) -> ArrayMesh:
	var cols: int = 2 * BINS
	var lift: PackedFloat32Array = _empty()
	var any: bool = false

	for part in prep["parts"]:
		for b in part["inner"]:
			if grid[b] > 0.0:
				var short: float = grid[b] + GAP - float(part["inner"][b])

				if short > lift[b]:
					lift[b] = short
					any = true

	if not any:
		return prep["source"]

	var soft: PackedFloat32Array = lift.duplicate()

	for row in range(BINS):
		for col in range(cols):
			var here: float = lift[row * cols + col]

			if here <= 0.0:
				continue

			for step in range(SPREAD.size()):
				var reach: int = step + 1

				for dr in range(-reach, reach + 1):
					var r2: int = row + dr

					if r2 < 0 or r2 >= BINS:
						continue

					for dc in range(-reach, reach + 1):
						if maxi(absi(dr), absi(dc)) != reach:
							continue

						var b2: int = r2 * cols + posmod(col + dc, cols)
						soft[b2] = maxf(soft[b2], here * float(SPREAD[step]))

	var centre: Vector3 = prep["centre"]
	var from_body: Transform3D = prep["from_body"]
	var out: ArrayMesh = ArrayMesh.new()

	for s in range(prep["parts"].size()):
		var part: Dictionary = prep["parts"][s]
		var arrays: Array = (part["arrays"] as Array).duplicate()
		var verts: PackedVector3Array = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()

		var cut: PackedByteArray = PackedByteArray()
		cut.resize(verts.size())
		cut.fill(0)
		var any_cut: bool = false

		for b in part["by_bin"]:
			if soft[b] <= 0.0:
				continue

			for v in part["by_bin"][b]:
				var dir: Vector3 = part["dirs"][v]
				verts[v] = from_body * (centre + dir * (float(part["radius"][v]) + soft[b]))

				if soft[b] > HEM_LIFT and dir.y < HEM_UP:
					cut[v] = 1
					any_cut = true

		arrays[Mesh.ARRAY_VERTEX] = verts
		var lods: Dictionary = part["lods"]

		if any_cut and arrays[Mesh.ARRAY_INDEX] != null:
			arrays[Mesh.ARRAY_INDEX] = _uncut(arrays[Mesh.ARRAY_INDEX], cut)
			lods = {}

			for key in part["lods"]:
				lods[key] = _uncut(part["lods"][key], cut)

		out.add_surface_from_arrays(part["primitive"], arrays, [], lods)
		out.surface_set_material(s, part["material"])

	return out


# The triangles of an index list with none of their corners cut.
static func _uncut(indices: PackedInt32Array, cut: PackedByteArray) -> PackedInt32Array:
	var kept: PackedInt32Array = PackedInt32Array()

	for t in range(0, indices.size() - 2, 3):
		if cut[indices[t]] == 0 and cut[indices[t + 1]] == 0 and cut[indices[t + 2]] == 0:
			kept.append(indices[t])
			kept.append(indices[t + 1])
			kept.append(indices[t + 2])

	return kept
