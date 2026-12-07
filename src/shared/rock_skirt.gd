extends RefCounted

# The broken rock round a big mountain rock (rock fields, PR #1988): its talus skirt of SKIRT_CHUNKS chunks, or the foot band's boulder field of
# FOOT_CHUNKS big broken boulders, laid out at a rock radius of 1 from a fixed seed per variant. The client draws them (inventory_view
# _skirt_mesh) and gives them collision; the server reads the same layout so that every chunk is a rock to break like any boulder (Dave 5 Dec
# 2026, R-RES-ALL-ROCKS-BREAK: "many of the boulders are making noise when I hit them but not giving any rock. all boulders and rocks should be
# destructible"). Thirty times the rows would cost the world sync thirty times (rocks5), so the chunks are not rows of their own: what is left of
# a worked chunk rides on its rock's row ("chunks": {n: [left, total]}) and in the save (server_items _skirt_left).
# The foot band's big boulders are rows of their own since QA #77 (Dave 7 Dec 2026: "the same item literally as normal rocks just bigger"):
# server_items _lay_foot_boulders lays them from the foot layout here; only the small talus skirt (variants 0..3) is still chunks.
#
# The variant is the rock's row "sv" (from its layout key, so the same after a restart), plus VARIANTS for a foot field.

const VARIANTS := 4         # talus variants; the next VARIANTS are the foot band's boulder fields
const FOOT_CHUNKS := 36     # big broken boulders in a foot field round a rock (Dave 27 Nov 2026: "multiply the boulders numbers by like 30 and make them bigger the lower they go")
const SKIRT_CHUNKS := 14    # broken chunks round the rock (Dave 27 Nov 2026: "broken rocks and smaller 1-3m chunks in between and on the ground around them")
const SKIRT_STONES := 16    # small broken stones in a skirt (look only, no collision: scenery like the bank pebbles)
const LOOKS := 3            # chunk meshes a skirt picks from (inventory_view: OreRockLook.make_mesh 201 + k * 17)

static var _layouts: Array = []


# The layout of `variant` at radius 1: {"chunks": [[x, z, size, look, yaw, roll], ...], "stones": [[angle, out, size, yaw], ...]}. The draws are
# taken in the order the client always took them, so a skirt keeps the look it had.
static func layout(variant: int) -> Dictionary:
	while _layouts.size() < VARIANTS * 2:
		var foot: bool = _layouts.size() >= VARIANTS
		var count: int = FOOT_CHUNKS if foot else SKIRT_CHUNKS
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = 9100 + _layouts.size()
		var placed: Array = [[0.0, 0.0, 1.0]]   # [x, z, size]: the rock itself, then each chunk
		var chunks: Array = []

		for n in range(count * 8):   # tries: a chunk that would overlap another is left out
			if placed.size() > count:
				break

			var angle: float = rng.randf() * TAU
			var size: float = lerpf(0.35, 0.95, pow(rng.randf(), 1.2)) if foot else lerpf(0.25, 0.7, pow(rng.randf(), 1.4))
			var out: float = (lerpf(1.1, 4.5, sqrt(rng.randf())) if foot else lerpf(1.1, 2.6, rng.randf())) + size * 0.5
			var at: Vector2 = Vector2(cos(angle), sin(angle)) * out
			var clear: bool = true

			for q in placed:
				var gap: float = at.distance_to(Vector2(float(q[0]), float(q[1]))) - size - float(q[2])
				if foot:   # a field hard to cross: packed, touching or a gap of at least 0.2 radii (0.4 m at the smallest foot rock)
					clear = clear and gap > -(size + float(q[2])) * 0.25 and (gap < 0.0 or gap >= 0.2)
				else:
					clear = clear and gap > -(size + float(q[2])) * 0.15 and (gap < 0.0 or gap >= 0.5)   # a little into each other, or well apart

			if not clear:
				continue

			placed.append([at.x, at.y, size])
			var look: int = rng.randi() % LOOKS
			var yaw: float = rng.randf() * TAU
			var roll: float = rng.randf_range(-0.35, 0.35)
			chunks.append([at.x, at.y, size, look, yaw, roll])

		var stones: Array = []

		for n in range(SKIRT_STONES):
			var angle: float = rng.randf() * TAU
			var out: float = lerpf(1.05, 3.0, pow(rng.randf(), 1.3))
			var size: float = lerpf(0.06, 0.18, rng.randf())
			stones.append([angle, out, size, rng.randf() * TAU])

		_layouts.append({"chunks": chunks, "stones": stones})

	return _layouts[clampi(variant, 0, VARIANTS * 2 - 1)]


# The variant of a rock's row (its extras): "sv" from its key, a foot field (a 4th skirt value) the second set. -1 when it has no skirt.
static func variant_of(row: Dictionary) -> int:
	var skirt: Array = row.get("skirt", [])

	if skirt.size() < 3:
		return -1

	return posmod(int(row.get("sv", 0)), VARIANTS) + (VARIANTS if skirt.size() >= 4 else 0)


# The variant a rock with layout key `key` gets.
static func variant_for_key(key: int) -> int:
	return posmod(hash([key, "skirt"]), VARIANTS)


# The scale a skirt is drawn and built at for a rock of `radius` (to 0.1 m, so rocks share collision shapes).
static func scale_of(radius: float) -> float:
	return snappedf(radius, 0.1)


# Where chunk `n` of a rock at `pos` with row extras `row` lies: the middle of its foot on the ground, in the skirt's plane (its fall per
# metre along x and z, its height over the rock's spot). INF when the rock has no such chunk.
static func chunk_spot(pos: Vector3, row: Dictionary, n: int) -> Vector3:
	var v: int = variant_of(row)

	if v < 0:
		return Vector3.INF

	var chunks: Array = layout(v)["chunks"]

	if n < 0 or n >= chunks.size():
		return Vector3.INF

	var skirt: Array = row["skirt"]
	var up: Vector3 = Vector3(-float(skirt[0]), 1.0, -float(skirt[1])).normalized()
	var r: float = scale_of(float(row.get("radius", 0.5)))
	var local: Vector3 = Vector3(float(chunks[n][0]) * r, 0.0, float(chunks[n][1]) * r)
	return pos + Vector3(0.0, float(skirt[2]) - drop_of(row, n), 0.0) + Basis(Quaternion(Vector3.UP, up)) * local


# How far chunk `n` has come down from the skirt's plane since the ground under it was dug or levelled away (a row's "drops", keys int or strings
# from a JSON save; 0 when it lies where it was laid). Dave 6 Dec 2026: "boulders are not falling when I level the ground out from under them".
static func drop_of(row: Dictionary, n: int) -> float:
	var drops: Dictionary = row.get("drops", {})
	return float(drops.get(n, drops.get(str(n), 0.0)))


# The full radius of chunk `n` of a rock of `radius` with variant `v` (0 when there is none).
static func chunk_radius(v: int, radius: float, n: int) -> float:
	if v < 0:
		return 0.0

	var chunks: Array = layout(v)["chunks"]
	return float(chunks[n][2]) * scale_of(radius) if n >= 0 and n < chunks.size() else 0.0


# How many chunks a variant has.
static func chunk_count(v: int) -> int:
	return (layout(v)["chunks"] as Array).size() if v >= 0 else 0


# [left, total] of chunk `n` from a row's "chunks" (keys int, or strings from a JSON save), or [] when it is untouched (whole).
static func worked(row: Dictionary, n: int) -> Array:
	var chunks: Dictionary = row.get("chunks", {})
	var got: Variant = chunks.get(n, chunks.get(str(n), null))
	return got if typeof(got) == TYPE_ARRAY and (got as Array).size() >= 2 else []


# True when every chunk of the row's skirt is broken up (or it has none).
static func all_spent(row: Dictionary) -> bool:
	var v: int = variant_of(row)

	for n in chunk_count(v):
		var w: Array = worked(row, n)

		if w.is_empty() or int(w[0]) > 0:
			return false

	return true
