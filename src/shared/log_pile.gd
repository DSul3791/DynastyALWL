extends RefCounted

# Log piles (Dave 4 Dec 2026, R-RES-LOG-PILES: "the same way when we drop stones they join in a pile it would be nice if logs did the same thing";
# "they should line up with wherever the first log is"). A ground record of a log kind (server_items._rolls_item) holding two or more is a
# pile: it lies still (no physics), its logs side by side along its rot_y, the first one where it lay. The server (footprint, collision box)
# and the client (the look, walking into it) both place the logs with slot(), so they agree.
# Layout: ROW logs side by side on the ground, then each row above one log shorter, nested in the grooves below (5 + 4 + 3 + 2 + 1 = CAP).
# A row fills from the middle out (0, +1, -1, +2, -2), so the first log, slot 0, never moves; a row above starts only once the one below is full.
# PROVISIONAL (LP-1, open to Dave's change): ROW 5, CAP 15 logs a pile; join reach and level limit in drops.json log_pile.

const ROW := 5
const CAP := 15   # ROW + (ROW - 1) + ... + 1
const NEST := 1.7320508   # sqrt(3): a log in the groove of two lies this many radii above them


# The middle of the pile's `index`-th log (0 the first) in the pile's own frame: x along the logs (always 0), y its middle over the pile's
# ground point, z across. `r` is one log's radius (lying_logs LOG_R x girth). Past CAP it is laid as the last slot.
static func slot(index: int, r: float) -> Vector3:
	var i: int = clampi(index, 0, CAP - 1)
	var layer: int = 0
	var width: int = ROW

	while i >= width:
		i -= width
		layer += 1
		width -= 1

	var across: float = 0.0   # middle out, the + side first: odd rows 0, +1, -1, +2, -2; even rows +0.5, -0.5, +1.5, -1.5

	if width % 2 == 1:
		across = 0.0 if i == 0 else float((i + 1) >> 1) * (1.0 if i % 2 == 1 else -1.0)
	else:
		across = (float(i >> 1) + 0.5) * (1.0 if i % 2 == 0 else -1.0)

	return Vector3(0.0, r + float(layer) * r * NEST, across * 2.0 * r)


# How far the pile reaches across its logs from its first log, each side: [-z, +z] edges (to the logs' outsides).
static func span(count: int, r: float) -> Vector2:
	var lo: float = 0.0
	var hi: float = 0.0

	for index in range(mini(count, CAP)):
		var z: float = slot(index, r).z
		lo = minf(lo, z - r)
		hi = maxf(hi, z + r)

	return Vector2(lo, hi)


# The pile's height over its ground point (the top of its highest log).
static func height(count: int, r: float) -> float:
	return slot(mini(count, CAP) - 1, r).y + r if count > 0 else 0.0
