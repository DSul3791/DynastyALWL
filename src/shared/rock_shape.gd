extends RefCounted

# Real rock shapes and colours (Dave 1 Jan 2027: "make a few of the right shapes then recolor or texture them and rotate and bury them";
# /mnt/project-files/design/ROCK_SHAPES_PLAN.md). Eight shapes in four families (river rocks, blocky boulders, crags, layered slabs), each
# turned, tipped, sized and sunk by the rock's key, and drawn in one of five stone colours by the bedrock under it. The server picks every
# value from the key, the row and the bedrock (look), stores them on the rock's row and sends them; the client draws what the row says, so
# every player sees the same rock. River ore rocks (OreRockLook: copper, tin, iron, meteorite) keep their own look and are never stamped.
#
# The table (data/items/rock_shapes.json, made by assets/rocks_meshy/scripts/export_table.py) holds each shape's convex hull (footprint
# half-width 1, underside at y 0) and its far version. fit() sizes a shape upright so its shown height is today's size rule (BOULDER_TOP_SHARE
# x BoulderWear.tall_of) times its family's factor; the server reads the top ("ts") and the buried depth ("fs") from the row, the client draws
# and collides with the same numbers. A worked rock shrinks evenly: top and foot are ts and fs times its radius NOW.

const BoulderWear := preload("res://src/shared/boulder_wear.gd")

const TABLE_PATH := "res://data/items/rock_shapes.json"
const NEAR_GLB := "res://assets/rocks/rock_%s_near.glb"   # the near version, once the models are in; until then the far version draws near too
const TOP_SHARE := 0.7    # server_items BOULDER_TOP_SHARE: a small rock's drawn top over its spot as a share of its radius

# Families: shape ids 0-1 river rocks, 2-3 blocky boulders, 4-5 crags, 6-7 layered slabs (variant A, B).
const RIVER := 0
const BLOCK := 2
const CRAG := 4
const SLAB := 6
const SHAPES := ["river_round_a", "river_round_b", "block_a", "block_b", "crag_a", "crag_b", "slab_a", "slab_b"]

# Shown height against today's rule: water keeps river rocks low, crags stand tall, beds lie flat (plan 3.2). PROVISIONAL RSH-1
const FACTOR := {RIVER: 0.6, BLOCK: 1.0, CRAG: 1.4, SLAB: 0.7}
const STRETCH_MOST := 0.3   # a shape is stretched or squashed at most this share of its own height to meet its shown height
const RING := 0.6           # hull points this far out (of a unit shape) make its foot ring: a block, crag or slab buries the lowest of each quarter
const CORNER := 0.3         # and the lowest point of each footprint corner (x and z both past this)

# "ang" bands, as OreRockLook: under ROUND_UNDER water-worn, from ANGULAR_FROM freshly broken.
const ROUND_UNDER := 0.35
const ANGULAR_FROM := 0.7
const SLAB_SHARE := 0.6    # mid-"ang" rocks on bedded rock that lie as slabs (the rest are blocks). PROVISIONAL RSH-2
const GIANT_R := 2.0       # from this radius variant A only (the tallest, most readable shape): landmarks stand out. PROVISIONAL RSH-3

# Tip (degrees, most) by family; a crag keeps the row's slope lean ("tilt") and gets no tip of its own. Loose rocks settle near flat; beds lie flat.
const TIP_MOST := {RIVER: 8.0, BLOCK: 15.0, CRAG: 0.0, SLAB: 10.0}
# Sink: share of the shape's height under the ground. River sand buries rocks; small rocks lie loose. PROVISIONAL RSH-4
const SINK := {RIVER: [0.2, 0.35], BLOCK: [0.1, 0.4], CRAG: [0.1, 0.4], SLAB: [0.1, 0.4]}
const SMALL_R := 0.4
const SMALL_SINK := [0.1, 0.2]

# Stone colours (plan 3.3). PROVISIONAL RSH-5: Lane A pictures set the final values.
const LIGHT_GREY := 0
const DARK_GREY := 1
const BROWN_GREY := 2
const RED_SANDSTONE := 3
const PALE_LIMESTONE := 4
const COLOURS := [Color(0.36, 0.35, 0.33), Color(0.20, 0.20, 0.20), Color(0.33, 0.28, 0.22), Color(0.45, 0.22, 0.14), Color(0.55, 0.52, 0.45)]
const AREA_M := 256.0      # one colour choice per area cell, so the land keeps one or two colours and does not look random
# rocks.json name -> [colour, share of areas, other colour]; names not listed (unknown bedrock "") are light grey.
const ROCK_COLOUR := {
	"granite": [LIGHT_GREY, 0.7, DARK_GREY],
	"sediment": [BROWN_GREY, 0.65, RED_SANDSTONE],
	"sandstone": [RED_SANDSTONE, 0.6, BROWN_GREY],
	"limestone": [PALE_LIMESTONE, 1.0, PALE_LIMESTONE],
	"chalk": [PALE_LIMESTONE, 1.0, PALE_LIMESTONE],
	"marble": [PALE_LIMESTONE, 1.0, PALE_LIMESTONE],
	"shale": [DARK_GREY, 1.0, DARK_GREY],
	"coal": [DARK_GREY, 1.0, DARK_GREY],
	"slate": [DARK_GREY, 1.0, DARK_GREY],
	"basalt": [DARK_GREY, 1.0, DARK_GREY],
	"tuff": [BROWN_GREY, 1.0, BROWN_GREY],
}
const BEDDED := ["sediment", "sandstone", "shale", "limestone", "chalk", "coal", "slate"]   # rock that splits along beds: slabs
const ORE_LOOKS := ["copper", "tin", "iron", "meteorite"]   # OreRockLook.FRAGMENT: river ore rocks keep their own look

static var _table: Array = []   # per shape: {"name", "h", "hulls": [PackedVector3Array], "far": PackedVector3Array, "far_pts": its corners once each}
static var _far_meshes: Dictionary = {}    # shape -> its far version's ArrayMesh
static var _low_meshes: Dictionary = {}    # shape -> its low version's ArrayMesh (Low quality, past the near ring)
static var _near_meshes: Dictionary = {}   # shape -> its near version (GLB mesh, or the far version until the GLB is in)


static func shapes() -> Array:
	if _table.is_empty():
		var text: String = FileAccess.get_file_as_string(TABLE_PATH)
		var data = JSON.parse_string(text)

		if not data is Dictionary:
			push_error("rock_shape: %s unreadable" % TABLE_PATH)
			return _table

		for row in (data as Dictionary).get("shapes", []):
			var hulls: Array = []

			for hull in row.get("hulls", []):
				var pts: PackedVector3Array = PackedVector3Array()

				for p in hull:
					pts.append(Vector3(float(p[0]), float(p[1]), float(p[2])))

				hulls.append(pts)

			var far: PackedVector3Array = PackedVector3Array()
			var flat: Array = row.get("far", [])

			for k in range(0, flat.size() - 2, 3):
				far.append(Vector3(float(flat[k]), float(flat[k + 1]), float(flat[k + 2])))

			var low: PackedVector3Array = PackedVector3Array()   # the lighter far version Low draws past its near ring (never touched)
			var low_flat: Array = row.get("low", [])

			for k in range(0, low_flat.size() - 2, 3):
				low.append(Vector3(float(low_flat[k]), float(low_flat[k + 1]), float(low_flat[k + 2])))

			var far_pts: PackedVector3Array = PackedVector3Array()   # the far version's corners once each: fit() keeps them inside the radius too

			for p in far:
				if not far_pts.has(p):
					far_pts.append(p)

			_table.append({"name": str(row.get("name", "")), "h": float(row.get("h", 1.0)), "hulls": hulls, "far": far, "far_pts": far_pts, "low": low if not low.is_empty() else far})

	return _table


# A number 0 to 1 from the key and a salt: the same on every run and machine.
static func unit(key: int, salt: String) -> float:
	return float(posmod(hash([key, salt]), 100003)) / 100003.0


# Whether a row is stamped: every rock row but a river ore rock (those keep OreRockLook).
static func stamps(row: Dictionary) -> bool:
	return row.has("vein") or not ORE_LOOKS.has(str(row.get("ore", "")))


static func family_of(shape: int) -> int:
	var s: int = clampi(shape, 0, 7)
	return s - s % 2


# The shape for a rock: family from its "ang", a crag lean and the bedrock; variant from the key (A only for giants).
static func pick_shape(key: int, ang: float, leans: bool, rock: String, radius: float) -> int:
	var family: int = BLOCK

	if leans or ang >= ANGULAR_FROM:
		family = CRAG
	elif ang >= 0.0 and ang < ROUND_UNDER:
		family = RIVER
	elif BEDDED.has(rock) and unit(key, "slab") < SLAB_SHARE:
		family = SLAB

	return family + (0 if radius >= GIANT_R else int(unit(key, "variant") >= 0.5))


# The stone colour for a rock on bedrock `rock` at `pos`: one choice per AREA_M cell and rock name.
static func pick_colour(rock: String, pos: Vector3) -> int:
	if not ROCK_COLOUR.has(rock):
		return LIGHT_GREY

	var c: Array = ROCK_COLOUR[rock]
	var area: int = hash([int(floor(pos.x / AREA_M)), int(floor(pos.z / AREA_M)), rock])
	return int(c[0]) if unit(area, "colour") < float(c[1]) else int(c[2])


# Every look value of a rock, to merge into its row: "sh" shape, "tp" tip [x, z] degrees, "sk" sink share, "st" colour, "v" vertical stretch,
# "ts" top and "fs" foot (buried depth) over and under its spot as shares of its radius, "hk" squeeze across (keeps it inside its radius).
static func look(key: int, ang: float, leans: bool, rock: String, radius: float, pos: Vector3) -> Dictionary:
	var sh: int = pick_shape(key, ang, leans, rock, radius)
	var family: int = family_of(sh)
	var most: float = float(TIP_MOST[family])
	var tip: Array = [snappedf((unit(key, "tipx") * 2.0 - 1.0) * most, 0.1), snappedf((unit(key, "tipz") * 2.0 - 1.0) * most, 0.1)]
	var band: Array = SMALL_SINK if radius < SMALL_R and family != RIVER else SINK[family]
	var sink: float = snappedf(lerpf(float(band[0]), float(band[1]), unit(key, "sink")), 0.01)
	var target: float = TOP_SHARE * BoulderWear.tall_of(radius) * float(FACTOR[family])
	var fitted: Array = fit(sh, tip, sink, target)
	return {"sh": sh, "tp": tip, "sk": sink, "st": pick_colour(rock, pos), "v": fitted[0], "ts": fitted[1], "fs": fitted[2], "hk": fitted[3]}


# The tip as a basis (x then z, degrees).
static func tip_basis(tip: Array) -> Basis:
	if tip.size() < 2:
		return Basis.IDENTITY

	return Basis.from_euler(Vector3(deg_to_rad(float(tip[0])), 0.0, deg_to_rad(float(tip[1]))))


# A shape's hull points tipped, split so a stretch `v` is cheap: point = a + v x b. The third value lists the foot regions of a block, crag or slab
# point (0-3 ring quarters, 4-7 corners): the lowest point of each region goes under the ground (river rocks are round underneath: sides curve up).
static func _tipped(shape: int, tip: Array) -> Array:
	var table: Array = shapes()
	var out: Array = []

	if shape < 0 or shape >= table.size():
		return out

	var turn: Basis = tip_basis(tip)
	var flat_foot: bool = family_of(shape) != RIVER

	for hull in table[shape]["hulls"]:
		for p in (hull as PackedVector3Array):
			var regions: Array = []
			var side: int = (0 if p.x >= 0.0 else 1) + (0 if p.z >= 0.0 else 2)

			if flat_foot and Vector2(p.x, p.z).length() > RING:
				regions.append(side)

			if flat_foot and absf(p.x) > CORNER and absf(p.z) > CORNER:
				regions.append(4 + side)

			out.append([turn * Vector3(p.x, 0.0, p.z), turn * Vector3(0.0, p.y, 0.0), regions])

	return out


# The highest and lowest point of a shape's hulls stretched by `v` and tipped: [top, bottom] at radius 1.
static func span(shape: int, tip: Array, v: float) -> Vector2:
	return _span_of(_tipped(shape, tip), v)


static func _span_of(points: Array, v: float) -> Vector2:
	var top: float = -INF
	var bottom: float = INF

	for q in points:
		var y: float = (q[0] as Vector3).y + v * (q[1] as Vector3).y
		top = maxf(top, y)
		bottom = minf(bottom, y)

	return Vector2(top, bottom) if not points.is_empty() else Vector2(1.0, 0.0)


# Sizes a shape: the stretch `v` (within STRETCH_MOST) that brings its shown height to `target` with `sink` of it under the ground, and the
# squeeze across `hk` (at most 1) that keeps all of it over the ground inside its radius (a tip pivots at the underside and swings the top out:
# review 1 Jan 2027 found a tipped block reaching 1.26 radii), so NPC paths, stacks and spacing, which take a rock as a circle of its radius,
# still hold. [v, shown top, buried depth, squeeze], top and depth as shares of the radius.
static func fit(shape: int, tip: Array, sink: float, target: float) -> Array:
	var points: Array = _tipped(shape, tip)
	var lo: float = 1.0 - STRETCH_MOST
	var hi: float = 1.0 + STRETCH_MOST
	var v: float = 1.0

	if _shown_of(points, lo, sink) >= target:
		v = lo
	elif _shown_of(points, hi, sink) <= target:
		v = hi
	else:
		for _n in 16:
			v = (lo + hi) * 0.5

			if _shown_of(points, v, sink) < target:
				lo = v
			else:
				hi = v

	var s: Vector2 = _span_of(points, v)
	var tall: float = s.x - s.y
	var depth: float = _depth_of(points, v, sink, s)
	var shown: float = tall - depth
	var reach: float = 0.0
	var turn: Basis = tip_basis(tip)
	# The far version (what a player touches) reaches up to ~10% past the hull points (Lane B 2 Jan 2027): both count.
	var corners: PackedVector3Array = shapes()[shape]["far_pts"] if not points.is_empty() else PackedVector3Array()

	for q in points:
		var at: Vector3 = (q[0] as Vector3) + v * (q[1] as Vector3)

		if at.y - s.x + shown > 0.0:   # over the ground
			reach = maxf(reach, Vector2(at.x, at.z).length())

	for p in corners:
		var at: Vector3 = turn * Vector3(p.x, p.y * v, p.z)

		if at.y - s.x + shown > 0.0:
			reach = maxf(reach, Vector2(at.x, at.z).length())

	return [snappedf(v, 0.0001), snappedf(shown, 0.0001), snappedf(depth, 0.0001), snappedf(minf(1.0, 1.0 / maxf(reach, 0.01)), 0.0001)]


static func _shown_of(points: Array, v: float, sink: float) -> float:
	var s: Vector2 = _span_of(points, v)
	return s.x - s.y - _depth_of(points, v, sink, s)


# How deep a tipped shape goes under the ground: `sink` of its height, or deeper so the lowest foot point of every region is buried (review 1 Jan
# 2027: a tipped block or slab, or slab_b built on a slant, showed daylight under its raised side, up to half a radius).
static func _depth_of(points: Array, v: float, sink: float, s: Vector2) -> float:
	var lows: Array = [INF, INF, INF, INF, INF, INF, INF, INF]

	for q in points:
		for region in (q[2] as Array):
			lows[region] = minf(lows[region], (q[0] as Vector3).y + v * (q[1] as Vector3).y)

	var foot: float = s.y

	for low in lows:
		if low < INF:
			foot = maxf(foot, low)

	return maxf((s.x - s.y) * sink, foot - s.y)


# The shape's place inside the rock's node (the node at the rock's spot, turned by its yaw and a crag's lean) for radius NOW `r`: stretched,
# tipped, and lifted so its top is ts x r over the spot (and its underside fs x r under it).
static func lump_xf(row: Dictionary, r: float) -> Transform3D:
	var shape: int = int(row.get("sh", BLOCK))
	var tip: Array = row.get("tp", [])
	var v: float = float(row.get("v", 1.0))
	var s: Vector2 = span(shape, tip, v)
	var hk: float = float(row.get("hk", 1.0))
	var basis: Basis = Basis.from_scale(Vector3(hk, 1.0, hk)) * tip_basis(tip) * Basis.from_scale(Vector3(r, r * v, r))   # the squeeze is across only: top and underside stay
	return Transform3D(basis, Vector3(0.0, (float(row.get("ts", TOP_SHARE)) - s.x) * r, 0.0))


# The rock's node turn: its yaw, and a crag leaning with the face (its up the ground's normal from its fall per metre along x and z). The client's
# node and the server's top reading use this same turn (inventory_view _rock_basis).
static func node_basis(yaw: float, tilt: Array) -> Basis:
	var turn: Basis = Basis(Vector3.UP, deg_to_rad(yaw))

	if tilt.size() >= 2:
		return Basis(Quaternion(Vector3.UP, Vector3(-float(tilt[0]), 1.0, -float(tilt[1])).normalized())) * turn

	return turn


# The height of what a player touches over the point `off` (x, z from the rock's spot) for a rock of radius now `r`, over its spot; NAN where
# the point is off the rock. The server puts a dropped stack there (a flat-topped block or slab is flat, not a dome: review 1 Jan 2027).
static func top_at(row: Dictionary, r: float, off: Vector2) -> float:
	var faces: PackedVector3Array = touch_faces(row, r)
	var turn: Basis = node_basis(float(row.get("yaw", 0.0)), row.get("tilt", []))
	var from: Vector3 = Vector3(off.x, 1000.0, off.y)
	var best: float = NAN

	for k in range(0, faces.size() - 2, 3):
		var hit = Geometry3D.ray_intersects_triangle(from, Vector3.DOWN, turn * faces[k], turn * faces[k + 1], turn * faces[k + 2])

		if hit is Vector3 and (is_nan(best) or (hit as Vector3).y > best):
			best = (hit as Vector3).y

	return best


# The far version as a mesh (flat shaded; also drawn near until the near GLB is in the game).
static func far_mesh(shape: int) -> ArrayMesh:
	if _far_meshes.has(shape):
		return _far_meshes[shape]

	var mesh: ArrayMesh = _flat_mesh(shapes()[shape]["far"] if shape >= 0 and shape < shapes().size() else PackedVector3Array())
	_far_meshes[shape] = mesh
	return mesh


# The low version as a mesh (about half the far version's faces; Lane A 2 Jan 2027: Low drew 1.0 ms slower with the far version everywhere).
static func low_mesh(shape: int) -> ArrayMesh:
	if _low_meshes.has(shape):
		return _low_meshes[shape]

	var mesh: ArrayMesh = _flat_mesh(shapes()[shape]["low"] if shape >= 0 and shape < shapes().size() else PackedVector3Array())
	_low_meshes[shape] = mesh
	return mesh


static func _flat_mesh(tris: PackedVector3Array) -> ArrayMesh:
	var tool: SurfaceTool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)

	for k in range(0, tris.size() - 2, 3):
		var a: Vector3 = tris[k]
		var b: Vector3 = tris[k + 1]
		var c: Vector3 = tris[k + 2]
		var n: Vector3 = (b - a).cross(c - a).normalized()   # Blender's counter-clockwise front; Godot draws clockwise faces as the front
		tool.set_normal(n)
		tool.add_vertex(a)
		tool.set_normal(n)
		tool.add_vertex(c)
		tool.set_normal(n)
		tool.add_vertex(b)

	return tool.commit()


# The near version: the GLB's first mesh when it is in the game, else the far version.
static func near_mesh(shape: int) -> Mesh:
	if _near_meshes.has(shape):
		return _near_meshes[shape]

	var mesh: Mesh = null
	var path: String = NEAR_GLB % SHAPES[clampi(shape, 0, 7)]

	if ResourceLoader.exists(path):
		var scene: PackedScene = load(path) as PackedScene

		if scene != null:
			var root: Node = scene.instantiate()
			var found: Array = root.find_children("*", "MeshInstance3D", true, false)

			if not found.is_empty():
				mesh = (found[0] as MeshInstance3D).mesh

			root.free()

	if mesh == null:
		mesh = far_mesh(shape)

	_near_meshes[shape] = mesh
	return mesh


# What a player touches: the far version's triangles, placed (client ConcavePolygonShape3D faces). No air in a slab's undercuts.
static func touch_faces(row: Dictionary, r: float) -> PackedVector3Array:
	var shape: int = int(row.get("sh", BLOCK))
	var tris: PackedVector3Array = shapes()[shape]["far"] if shape >= 0 and shape < shapes().size() else PackedVector3Array()
	var xf: Transform3D = lump_xf(row, r)
	var out: PackedVector3Array = PackedVector3Array()
	out.resize(tris.size())

	for k in range(0, tris.size() - 2, 3):   # the table is counter-clockwise from outside; Godot's front (and its concave shapes' solid side) is clockwise
		out[k] = xf * tris[k]
		out[k + 1] = xf * tris[k + 2]
		out[k + 2] = xf * tris[k + 1]

	return out
