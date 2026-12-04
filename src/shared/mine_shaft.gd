extends RefCounted

# Mine shafts (Dave 4 Dec 2026, thread "Propose how mining will work"; docs/design/MINE_SHAFTS.md). A Mine shaft is placed with the hammer as a
# green see-through guide box in the shape of one tunnel section; players dig it out by hand, and digging inside it only takes ground inside the
# box ("it will only allow you to remove the material that's is inside the box"). When 10% or less is left it is finished into the proper shape
# with timbers ("Once you excavate more than 90% or below 10% remaining it completes the job"). Placed "based on where you are facing and
# elevation counts so you can set the angle"; the next section snaps to the open end of the last "with similar angle and direction like a sticky
# snap point but by looking around you can change the angle and direction by upto 5 degrees in any direction per section"; "sections can be placed
# off to the sides allowing side tunnels"; "Tilt in tunnels will only be front to back. Side to side should always be level".
#
# One section's frame: its origin is the middle of the floor at its back (open) end; local +X runs forward along it, +Y up, +Z across. Turned by
# yaw about the world up, then tilted by pitch about its own across axis (Godot's YXZ euler with x = 0: Basis.from_euler(Vector3(0, yaw, pitch))),
# so the across axis always stays level. This is the same frame a structure row draws in (inventory_view: rotation.y = yaw, rotation.z = pitch).
# The server, the client's ghost and the tests share every rule here. cfg: structures.json mine_shaft "mine".

const KIND_DIG := 0          # a ground edit op [kind, centre, radius], as edits_near gives them (tree_support.gd)
const TAKEN_M := 0.3         # an end is taken when another section starts this close to it
const SAMPLES := Vector3i(5, 6, 5)   # along, up, across: the points the share left to dig is counted on (150)


static func len_m(cfg: Dictionary) -> float:
	return float(cfg.get("len_m", 2.0))


static func w_m(cfg: Dictionary) -> float:
	return float(cfg.get("w_m", 2.0))


static func h_m(cfg: Dictionary) -> float:
	return float(cfg.get("h_m", 2.4))


static func basis_of(yaw_deg: float, pitch_deg: float) -> Basis:
	return Basis.from_euler(Vector3(0.0, deg_to_rad(yaw_deg), deg_to_rad(pitch_deg)))


# The section yaw whose forward (+X) is the way a camera turned `camera_yaw_deg` looks (a camera looks down its -Z).
static func yaw_of_camera(camera_yaw_deg: float) -> float:
	return fposmod(camera_yaw_deg + 90.0, 360.0)


static func to_local(origin: Vector3, yaw_deg: float, pitch_deg: float, p: Vector3) -> Vector3:
	return basis_of(yaw_deg, pitch_deg).inverse() * (p - origin)


static func to_world(origin: Vector3, yaw_deg: float, pitch_deg: float, local: Vector3) -> Vector3:
	return origin + basis_of(yaw_deg, pitch_deg) * local


# Whether `p` lies in the box, grown by `pad` metres on every side.
static func inside(cfg: Dictionary, origin: Vector3, yaw_deg: float, pitch_deg: float, p: Vector3, pad: float = 0.0) -> bool:
	var l: Vector3 = to_local(origin, yaw_deg, pitch_deg, p)
	return l.x >= -pad and l.x <= len_m(cfg) + pad and l.y >= -pad and l.y <= h_m(cfg) + pad and absf(l.z) <= w_m(cfg) * 0.5 + pad


# Whether a player standing with their feet at `feet` is inside the box (Dave 4 Dec 2026: "When inside the guide box the box translucent walls act
# like a ruler to stop you excavating material outside the box. But if you are outside the box you can still manipulate the terrain"). The
# server's dig rule and the status strip's number both ask this, so the number shows exactly where the walls hold a dig.
const STAND_HEAD_M := 0.5    # the feet at least this far under the roof: someone on the ground over a shallow guide stands outside it
const STAND_PAD_M := 0.3     # past the ends, the walls and under the floor (a rough or tilted floor, the step between two sections)


static func standing_in(cfg: Dictionary, origin: Vector3, yaw_deg: float, pitch_deg: float, feet: Vector3, pad: float = STAND_PAD_M) -> bool:
	var l: Vector3 = to_local(origin, yaw_deg, pitch_deg, feet)
	return l.x >= -pad and l.x <= len_m(cfg) + pad and absf(l.z) <= w_m(cfg) * 0.5 + pad and l.y >= -pad and l.y <= h_m(cfg) - STAND_HEAD_M


# Which of `rows` ({"pos", "yaw", "pitch"}) a player with their feet at `feet` stands in: one they are squarely in first, else one within the
# pad (on a rough floor, or at the step between two sections), or -1. The server's dig rule and the status strip's number both pick by this.
static func stand_pick(cfg: Dictionary, rows: Array, feet: Vector3) -> int:
	for pad in [0.0, STAND_PAD_M]:
		for i in rows.size():
			if standing_in(cfg, rows[i]["pos"], float(rows[i]["yaw"]), float(rows[i].get("pitch", 0.0)), feet, pad):
				return i

	return -1


# The middle of the box in the world.
static func middle(cfg: Dictionary, origin: Vector3, yaw_deg: float, pitch_deg: float) -> Vector3:
	return to_world(origin, yaw_deg, pitch_deg, Vector3(len_m(cfg) * 0.5, h_m(cfg) * 0.5, 0.0))


# Half the box's diagonal: every point of it is this close to its middle.
static func half_diagonal(cfg: Dictionary) -> float:
	return 0.5 * Vector3(len_m(cfg), h_m(cfg), w_m(cfg)).length()


# A dig sphere aimed into the box, kept to it: its radius at most dig_r_m, its centre moved so it reaches past a wall, an end or the roof by no more
# than overcut_m and never under the floor. A whole sphere kept inside could never reach the corners; this way every part of the box can be dug
# with only a rough edge past it, and the floor stays flat. [centre, radius].
static func clamp_dig(cfg: Dictionary, origin: Vector3, yaw_deg: float, pitch_deg: float, centre: Vector3, radius: float) -> Array:
	var r: float = minf(radius, float(cfg.get("dig_r_m", 0.7)))
	var over: float = float(cfg.get("overcut_m", 0.2))
	var l: Vector3 = to_local(origin, yaw_deg, pitch_deg, centre)
	l.x = clampf(l.x, r - over, len_m(cfg) - r + over)
	l.y = clampf(l.y, r, h_m(cfg) - r + over)
	l.z = clampf(l.z, -w_m(cfg) * 0.5 + r - over, w_m(cfg) * 0.5 - r + over)
	return [to_world(origin, yaw_deg, pitch_deg, l), r]


# The open ends of one section a next one may start from: [point, yaw, pitch], the far end first, then the middle of each side wall (a side tunnel
# starts level, square off the section: "Side to side should always be level blending between a main tunnel and side tunnels").
static func ends_of(cfg: Dictionary, origin: Vector3, yaw_deg: float, pitch_deg: float) -> Array:
	var out: Array = [[to_world(origin, yaw_deg, pitch_deg, Vector3(len_m(cfg), 0.0, 0.0)), yaw_deg, pitch_deg]]

	if bool(cfg.get("sides", true)):
		var mid: Vector3 = to_world(origin, yaw_deg, pitch_deg, Vector3(len_m(cfg) * 0.5, 0.0, 0.0))
		var across: Vector3 = basis_of(yaw_deg, 0.0) * Vector3(0.0, 0.0, 1.0)
		out.append([mid + across * (w_m(cfg) * 0.5), fposmod(yaw_deg - 90.0, 360.0), 0.0])   # +Z side: yaw - 90 turns +X onto +Z
		out.append([mid - across * (w_m(cfg) * 0.5), fposmod(yaw_deg + 90.0, 360.0), 0.0])

	return out


# Where a section goes. rows: every section standing, as {"pos", "yaw", "pitch"}; aim: the point the player looks at; look_yaw and look_pitch: the
# way they look, in section angles (yaw_of_camera; pitch up positive). Near an open end (snap_m) it starts there, turned and tilted from that end
# by no more than turn_max_deg each way; elsewhere it starts at the aim as the player looks. Pitch never passes pitch_max_deg.
# Returns [origin, yaw, pitch, snapped].
static func snap(cfg: Dictionary, rows: Array, aim: Vector3, look_yaw: float, look_pitch: float) -> Array:
	var limit: float = float(cfg.get("pitch_max_deg", 30.0))   # walkable (Dave 4 Dec 2026): the clamp holds however many 5 degree turns add up
	var turn: float = float(cfg.get("turn_max_deg", 5.0))
	var best: Array = []
	var best_d: float = float(cfg.get("snap_m", 2.5))

	for row in rows:
		for e in ends_of(cfg, row["pos"], float(row["yaw"]), float(row.get("pitch", 0.0))):
			var d: float = (e[0] as Vector3).distance_to(aim)

			if d < best_d and not _taken(rows, e[0]):
				best = e
				best_d = d

	if best.is_empty():
		return [aim, fposmod(look_yaw, 360.0), clampf(look_pitch, -limit, limit), false]

	var yaw: float = fposmod(float(best[1]) + clampf(angle_difference(deg_to_rad(float(best[1])), deg_to_rad(look_yaw)) * 180.0 / PI, -turn, turn), 360.0)
	var pitch: float = clampf(float(best[2]) + clampf(look_pitch - float(best[2]), -turn, turn), -limit, limit)
	return [best[0], yaw, pitch, true]


static func _taken(rows: Array, point: Vector3) -> bool:
	for row in rows:
		if (row["pos"] as Vector3).distance_to(point) < TAKEN_M:
			return true

	return false


# The points the share left to dig is counted on, spread through the box.
static func sample_points(cfg: Dictionary, origin: Vector3, yaw_deg: float, pitch_deg: float) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	var b: Basis = basis_of(yaw_deg, pitch_deg)

	for i in SAMPLES.x:
		for j in SAMPLES.y:
			for k in SAMPLES.z:
				var l: Vector3 = Vector3(len_m(cfg) * (float(i) + 0.5) / float(SAMPLES.x), h_m(cfg) * (float(j) + 0.5) / float(SAMPLES.y), w_m(cfg) * ((float(k) + 0.5) / float(SAMPLES.z) - 0.5))
				out.append(origin + b * l)

	return out


# How many of `points` are solid ground now: under the generated surface (ground_height(x, z)) to start with, then the newest edit covering a point
# decides (a dig empties it, a fill fills it). ops: [kind, centre, radius], oldest first. shortcut: a point in a natural cave's air counts as
# solid; revisit if a shaft is ever dug through a cave.
static func solid_count(points: PackedVector3Array, ground_height: Callable, ops: Array) -> int:
	var n: int = 0

	for p in points:
		var top: float = float(ground_height.call(p.x, p.z))
		var solid: bool = not is_nan(top) and p.y < top

		for op in ops:
			if p.distance_to(op[1]) <= float(op[2]):
				solid = int(op[0]) != KIND_DIG

		n += 1 if solid else 0

	return n


# The spheres that cut the whole box to its shape when it is finished: [centre, radius] rows of big spheres whose edges reach a little past the
# walls, the roof and the ends and a little under the floor's middle, so the walls are rough and the floor flat to the walls (Lane A 55d3479a: with
# the floor row on the floor, the 1 m voxel cut rose half a metre by the walls and the posts stood on its slope as points): 8 spheres of 1 m a 2 x 2.4 x 2 m
# section, every sample point cut. Big, because the ground is a 1 m voxel grid: 64 spheres of 0.5 m left the grid points by the walls barely
# cut and the drawn ground a rounded bowl with ridges (Lane A inside views, 4 Dec 2026); a 1 m sphere cuts them deep enough that the
# mesh's walls stand near the box's.
static func finish_spheres(cfg: Dictionary, origin: Vector3, yaw_deg: float, pitch_deg: float) -> Array:
	var r: float = clampf(minf(w_m(cfg), h_m(cfg)) / 2.0, 0.6, 1.2)
	var a: float = 0.6 * r   # the walls, ends and roof: centres this far in, so the corners are cut too, reaching 0.4 r past them (rough)
	var out: Array = []
	var nx: int = maxi(2, ceili((len_m(cfg) - 2.0 * a) / r - 0.001) + 1)
	var low: float = 0.7 * r   # the floor row's centres: they cut 0.3 r under the floor at the middle, so the floor is flat out to the walls and the ends
	var ny: int = maxi(2, ceili((h_m(cfg) - low - a) / (1.3 * r) - 0.001) + 1)
	var nz: int = maxi(2, ceili((w_m(cfg) - 2.0 * a) / r - 0.001) + 1)

	for i in nx:
		for j in ny:
			for k in nz:
				var l: Vector3 = Vector3(a + (len_m(cfg) - 2.0 * a) * float(i) / float(nx - 1),
					low + (h_m(cfg) - low - a) * float(j) / float(ny - 1),
					-w_m(cfg) * 0.5 + a + (w_m(cfg) - 2.0 * a) * float(k) / float(nz - 1))
				out.append([to_world(origin, yaw_deg, pitch_deg, l), r])

	return out


# The ore vein a point lies in (boulders.json distribution mine_veins; resource_context metal_veins rows): the row, or {} for none. y0 of each row
# is where its line starts (the generated ground over its source less top_m), given by `start_y.call(row)`.
static func vein_at(veins: Array, p: Vector3, start_y: Callable) -> Dictionary:
	var g: Array = vein_gap(veins, p, start_y)
	return g[1] if float(g[0]) <= 0.0 else {}


# How far `p` is from the nearest vein's surface: [metres (0 or less: inside it; INF: none near), that vein row or {}]. A dig sphere smaller than
# this leaves the ore whole (Dave 4 Dec 2026: "it's possible to break dirt without breaking the ore leaving an ore structure that needs a pickaxe").
static func vein_gap(veins: Array, p: Vector3, start_y: Callable) -> Array:
	var best: float = INF
	var row: Dictionary = {}

	for v in veins:
		var from2: Vector2 = Vector2(float(v["x"]), float(v["z"]))
		var dir: Vector2 = v["dir"]
		var along: float = (Vector2(p.x, p.z) - from2).dot(dir)

		if along < -float(v["r"]) - 2.0 or along > float(v["length"]) + float(v["r"]) + 2.0:
			continue

		var t: float = clampf(along, 0.0, float(v["length"]))
		var y0: float = float(start_y.call(v))

		if is_nan(y0):
			continue

		var on_line: Vector3 = Vector3(from2.x + dir.x * t, y0 - t * float(v["dip"]), from2.y + dir.y * t)
		var gap: float = on_line.distance_to(p) - float(v["r"])

		if gap < best:
			best = gap
			row = v

	return [best, row]
