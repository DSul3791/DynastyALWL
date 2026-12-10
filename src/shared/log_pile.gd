extends RefCounted

# Log piles (Dave 4 Dec 2026, R-RES-LOG-PILES: "the same way when we drop stones they join in a pile it would be nice if logs did the same thing";
# "they should line up with wherever the first log is"). A ground record of a log kind (server_items._rolls_item) holding two or more is a
# pile: it lies still (no physics), its logs side by side along its rot_y, the first one where it lay. The server (footprint, collision box)
# and the client (the look, walking into it) both place the logs with slot(), so they agree.
# A dynamic log run (Dave 10 Dec 2026: "until the pile gets about 5 tiers high then I want logs to add only onto the right side climbing up the
# side until they get to the same height at 5 and then adding another one on the right side at the ground and climbing up the side the same way";
# "you can add logs all day"): the first PYRAMID logs lie ROW on the ground from the first log out to +z, then each row above one shorter,
# nested in the grooves below (5 + 4 + 3 + 2 + 1); after that each new log goes on the +z end, a column of ROW from the ground up, forever.
# Logs come off in reverse order (taking lowers the count, so the last laid goes first). Logs sit on a hex grid: tier t, place k, at
# z = (k + t / 2) x 2r, y = r + t x r x sqrt(3).

const ROW := 5
const PYRAMID := 15   # ROW + (ROW - 1) + ... + 1: the first, full-height block
const CAP := 60000    # no real limit: a run grows as long as logs are added (the record's count)
const NEST := 1.7320508   # sqrt(3): a log in the groove of two lies this many radii above them


# [place k along the run, tier] of the pile's `index`-th log (0 the first).
static func grid(index: int) -> Vector2i:
	var i: int = maxi(index, 0)

	if i >= PYRAMID:
		var j: int = i - PYRAMID
		var tier: int = j % ROW
		return Vector2i(ROW + floori(float(j) / float(ROW)) - tier, tier)

	var layer: int = 0
	var width: int = ROW

	while i >= width:
		i -= width
		layer += 1
		width -= 1

	return Vector2i(i, layer)


# The middle of the pile's `index`-th log in the pile's own frame: x along the logs (always 0), y its middle over the pile's ground point,
# z across (the first log at 0, the run growing to +z). `r` is one log's radius (lying_logs LOG_R x girth).
static func slot(index: int, r: float) -> Vector3:
	var g: Vector2i = grid(index)
	return Vector3(0.0, r + float(g.y) * r * NEST, (float(g.x) + float(g.y) * 0.5) * 2.0 * r)


# The indices of the logs that lie on the ground (tier 0), for walkers.
static func ground_slots(count: int) -> Array:
	var out: Array = []

	for i in range(mini(count, ROW)):
		out.append(i)

	var i: int = PYRAMID

	while i < count:
		out.append(i)
		i += ROW

	return out


# How far the pile reaches across its logs from its first log: [-z, +z] edges (to the logs' outsides).
static func span(count: int, r: float) -> Vector2:
	if count <= 0:
		return Vector2.ZERO

	var last_ground: int = mini(count, ROW) - 1 if count <= PYRAMID else PYRAMID + floori(float(count - PYRAMID - 1) / float(ROW)) * ROW   # O(1): nearest() runs every frame
	return Vector2(-r, slot(last_ground, r).z + r)


# The pile's height over its ground point (the top of its highest log).
static func height(count: int, r: float) -> float:
	if count <= 0:
		return 0.0

	var top: int = 0

	for i in range(mini(count, PYRAMID)):
		top = maxi(top, grid(i).y)

	if count > PYRAMID:
		top = maxi(top, mini(count - PYRAMID, ROW) - 1)

	return r + float(top) * r * NEST + r


# The point of a pile (ground point `at`, turned `yaw`) nearest `here`, half way up: what reach and aim are measured to, so E works anywhere
# along a long run (Dave 10 Dec 2026: "no matter where I press e on the pile").
static func nearest(at: Vector3, yaw: float, count: int, r: float, here: Vector3) -> Vector3:
	var across: Vector3 = Basis(Vector3.UP, yaw) * Vector3(0.0, 0.0, 1.0)
	var edges: Vector2 = span(count, r)
	var t: float = clampf((here - at).dot(across), edges.x + r, edges.y - r)
	return at + across * t + Vector3(0.0, height(count, r) * 0.5, 0.0)
