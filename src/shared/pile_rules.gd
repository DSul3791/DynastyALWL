extends RefCounted

# Heaps: every pile row but the special stacks (is_cone; stone, ore, soil, produce, straw ...), sized by real volume. Dave 4 Dec 2026 (R-RES-ROCK-PILES): "they should
# never be a perfect pyramid they would be more rounded", "just make the base of a normal rock pile a little larger". A pile is a rounded mound,
# not a cone: its height falls from the top as half a cosine wave, h(r) = H (1 + cos(pi r / R)) / 2, flat on top, steepest halfway down and
# easing out to a toe on the ground, like rock tipped out of a basket. Its steepest slope is the angle loose rock rests at, so a mound holds the
# same stones as before on a base about a fifth wider and about three quarters as tall. Its volume is still its pieces' own volume
# (count x kg each / density: Dave 19 Nov 2026, more stones grow it by layers on the outside). The server (merge reach, what a pile may not grow
# into) and the client (the look) both size a pile with these, so they agree.

const REPOSE_DEG := 35.0      # loose angular rock rests at about 35 degrees: the mound's steepest slope (PROVISIONAL PL-2)
const BELL_VOLUME := PI * (0.5 - 2.0 / (PI * PI))   # volume of the mound = BELL_VOLUME x R^2 x H


# The heap is every pile's look (Dave 25 Dec 2026, R-ITEM-PILE-HEAP: "heap seems like it should be the default for everything"): a pile row
# with no "shape" (or "cone") is a heap of its pieces' real volume. Only a truly special look sets a shape: "logs" and "boards" (stacks).
const SPECIAL_SHAPES := ["logs", "boards"]
const DEFAULT_DENSITY_KG_M3 := 700.0   # bulk density when a row sets none (thread pick: loose produce and goods, open to Dave)
const DEFAULT_UNIT_KG := 0.05          # weights.json default_kg: one piece when the caller knows no weight


static func is_cone(pile: Dictionary) -> bool:   # a heap row (the old data name "cone"; any pile row with no special shape). No pile row = not a heap.
	return not pile.is_empty() and not (str(pile.get("shape", "")) in SPECIAL_SHAPES)


# A heap row's bulk density: its own "density_kg_m3", else DEFAULT_DENSITY_KG_M3.
static func density(pile: Dictionary) -> float:
	var own: float = float(pile.get("density_kg_m3", 0.0))
	return own if own > 0.0 else DEFAULT_DENSITY_KG_M3


# The smallest drawn piece (metres) that holds a heap's real volume: a heap's drawn volume is about half its pieces' cubes (pile_look's height
# cap), so a piece must be at least the cube root of 2 x its real volume, or the heap is drawn as a flat disc (#3094 review: gravel).
static func min_piece_m(unit_kg: float, density_kg_m3: float) -> float:
	return pow(2.0 * maxf(unit_kg, 0.0) / maxf(density_kg_m3, 1.0), 1.0 / 3.0)


# The height of the mound's top over its base radius: the steepest slope (pi H / 2R, halfway out) is the angle of repose.
static func height_share() -> float:
	return 2.0 * tan(deg_to_rad(REPOSE_DEG)) / PI


# The base radius in metres of a rounded mound of `count` pieces of `unit_kg` each at `density_kg_m3`.
static func pile_radius(count: int, unit_kg: float, density_kg_m3: float) -> float:
	if count <= 0 or unit_kg <= 0.0 or density_kg_m3 <= 0.0:
		return 0.0

	var volume: float = float(count) * unit_kg / density_kg_m3
	return pow(volume / (BELL_VOLUME * height_share()), 1.0 / 3.0)


# The height of the top of a mound `radius` wide.
static func pile_height(radius: float) -> float:
	return radius * height_share()


# The mound's height `t` of the way out (0 the middle, 1 the foot), as a share of its top.
static func profile(t: float) -> float:
	return 0.5 * (1.0 + cos(PI * clampf(t, 0.0, 1.0)))
