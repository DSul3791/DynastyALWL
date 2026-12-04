extends RefCounted

# Rock piles (stone and every ore; items.json pile rows with "shape": "cone" and a density). Dave 4 Dec 2026 (R-RES-ROCK-PILES): "they should
# never be a perfect pyramid they would be more rounded", "just make the base of a normal rock pile a little larger". A pile is a rounded mound,
# not a cone: its height falls from the top as half a cosine wave, h(r) = H (1 + cos(pi r / R)) / 2, flat on top, steepest halfway down and
# easing out to a toe on the ground, like rock tipped out of a basket. Its steepest slope is the angle loose rock rests at, so a mound holds the
# same stones as before on a base about a fifth wider and about three quarters as tall. Its volume is still its pieces' own volume
# (count x kg each / density: Dave 19 Nov 2026, more stones grow it by layers on the outside). The server (merge reach, what a pile may not grow
# into) and the client (the look) both size a pile with these, so they agree.

const REPOSE_DEG := 35.0      # loose angular rock rests at about 35 degrees: the mound's steepest slope (PROVISIONAL PL-2)
const MIN_DRAWN_R_M := 0.15   # a tiny pile is drawn at least this wide so it can be found (look only; the server uses the true size)
const BELL_VOLUME := PI * (0.5 - 2.0 / (PI * PI))   # volume of the mound = BELL_VOLUME x R^2 x H


static func is_cone(pile: Dictionary) -> bool:   # a rock pile row (the name is the data's: "shape": "cone")
	return str(pile.get("shape", "")) == "cone" and float(pile.get("density_kg_m3", 0.0)) > 0.0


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
