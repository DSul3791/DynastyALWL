extends RefCounted

# How worn a boulder looks and how big it is (Dave 21 Nov 2026, play test: "it should crack and start to shrink right from the first hit. it should
# shrink right along with however many stones or ore it has left and crack accordingly"). Before this the size was the cube root of the share left,
# so a rock kept almost all of its size until its last few blows. Now its radius falls in a straight line with the share of stones or ore left,
# from its full radius down to SMALLEST_SHARE of it at the last stone, and it shows cracks from the first blow that took anything. The server
# (reach, what blocks, the drop spot) and the client (the look and its solid shape) both size a rock with these, so they agree.

const SMALLEST_SHARE := 0.2   # a rock down to its last stone is drawn a fifth of its full radius (PROVISIONAL BW-1)
const FIRST_CRACK := 0.2      # crack amount after the first blow: a few fine lines; it rises in a straight line to 1.0 at the last stone (PROVISIONAL BW-2)

# How tall a rock is drawn for its size (Dave 25 Dec 2026, ROCKS_PLAN.md 3.3: "rocks are anything smaller than me and boulders are bigger than me").
# The plain rock mesh shows about 0.35 x its width over its spot; a big rock that flat never stands taller than a person. The height scale rises from
# 1 at TALL_FROM_R (0.5 m across) to TALL_MOST at TALL_FULL_R (2 m across) and over, so a 3 m rock stands about 1.8 m and a 4 m rock 2.4 m. Real
# boulders are blocky, about 0.5 to 0.8 as high as wide. Server (top, foot, stones) and client (mesh, hull) both read it from the radius NOW, so a
# rock worn down by mining also grows squatter as it shrinks, and the two always agree. `base`: a mesh drawn taller anyway (the rocky ground's 1.4).
const TALL_FROM_R := 0.25   # PROVISIONAL RS-3
const TALL_FULL_R := 1.0    # PROVISIONAL RS-3
const TALL_MOST := 1.7      # 0.6 / 0.35: the shown height 0.6 x the width (PROVISIONAL RS-3)


static func tall_of(radius: float, base: float = 1.0) -> float:
	return maxf(base, lerpf(1.0, TALL_MOST, clampf((radius - TALL_FROM_R) / (TALL_FULL_R - TALL_FROM_R), 0.0, 1.0)))


# The share of the rock still there: `left` stones of `total`, 0 to 1.
static func share_left(left: int, total: int) -> float:
	return clampf(float(left) / float(maxi(total, 1)), 0.0, 1.0)


# The radius now of a rock of full radius `radius` with `left` of its `total` stones left.
static func radius_now(radius: float, left: int, total: int) -> float:
	return radius * lerpf(SMALLEST_SHARE, 1.0, share_left(left, total))


# The size of what is left of a rock for what stands on it, blocks or falls (server_items): radius_now, or 0 once its last stone is gone (a
# rock broken up whose broken rock is still laid round it keeps its row with no stones; RockSkirt, R-RES-ALL-ROCKS-BREAK).
static func size_left(radius: float, left: int, total: int) -> float:
	return radius_now(radius, left, total) if left > 0 else 0.0


# The crack amount for the look (inventory_view CRACK_SHADER "crack"): 0 on a whole rock, FIRST_CRACK once anything is taken, 1.0 at the last stone.
static func crack(left: int, total: int) -> float:
	var share: float = share_left(left, total)

	if share >= 1.0:
		return 0.0

	return lerpf(FIRST_CRACK, 1.0, 1.0 - share)
