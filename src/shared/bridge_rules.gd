extends RefCounted

# Player-built bridges (Dave 5 Dec 2026: "in our design docs we have discussed how to make bridges we need to do that now"; the design is
# docs/design/BRIDGES.md, from the building tiers plan s7 of 22 Oct 2026 and his 24 Oct answer on the ramps). One blueprint is a whole bridge: a deck
# of a fixed length, 2 m wide, and a ramp at BOTH ends at 1 in 6 that runs down until it meets the ground and then 1 m on into it, so a bridge is
# never refused for an awkward bank. Dave 24 Oct 2026: "make the poles 5 m long from the bottom of the bridge floor and make the ramps go down to
# whatever that same height is": a ramp drops at most max_drop_m (5 m) from the deck. The player aims at the near end of the deck and looks across;
# the deck rests on the higher bank, the wheel raises it. The server works the shape out again from its own ground (shape()), so every player sees
# the same bridge, and keeps the two ramp lengths on the bridge.
# Frame: a bridge's pos is the middle of its deck at the deck's top; it runs along its own -Z (the way the player faced, yaw), the near ramp off
# +Z, the far ramp off -Z.

const STEP_M := 0.25          # ramps and the ground under the deck are sampled this often
const ENDS_FREE_M := 0.5      # the deck's ends rest on the banks: the clearance check skips this much at each end
const FROUDE_MAX := 1.0       # the current is capped at critical flow (data/water_flow.json froude_max, the water wheel's cap)


static func cfg_of(def: Dictionary) -> Dictionary:
	return def.get("bridge", {})


static func is_bridge(def: Dictionary) -> bool:
	return def.has("bridge")


static func deck_m(c: Dictionary) -> float:
	return float(c.get("deck_m", 5.0))


static func lift_step_m(c: Dictionary) -> float:
	return float(c.get("lift_step_m", 0.25))


static func lift_max(c: Dictionary) -> int:
	return int(c.get("lift_max", 20))


# The way a bridge turned yaw_deg runs (the way a player facing yaw_deg looks).
static func forward(yaw_deg: float) -> Vector3:
	var a: float = deg_to_rad(yaw_deg)
	return Vector3(-sin(a), 0.0, -cos(a))


# The turn a bridge is laid at from where the player looks: the nearest 15 degrees (the plan's turn step).
static func yaw_of_look(look_yaw_deg: float, c: Dictionary) -> int:
	var step: float = float(c.get("turn_deg", 15.0))
	return posmod(int(round(look_yaw_deg / step) * step), 360)


# The whole bridge from the near end of its deck. ground: Callable(x, z) -> float, the ground height there (NAN where none is known).
# Returns {"why": "" or a PlacementRules reason, "pos": the deck's middle at its top, "top", "ra" (near ramp length), "rb" (far ramp length),
# "sup": each support's height from the deck's underside to 1 m into the ground, in the order of support_spots}.
# water: Callable(x, z) -> metres of water over the ground there (0 or NAN: none), flow: Callable(x, z) -> how fast it runs in m/s (below 0: none);
# either unset is not checked (the ghost has no flow: the server alone refuses fast water, as it alone knows it).
static func shape(c: Dictionary, near: Vector3, yaw_deg: float, lift: int, ground: Callable, water: Callable = Callable(), flow: Callable = Callable()) -> Dictionary:
	var d: Vector3 = forward(yaw_deg)
	var length: float = deck_m(c)
	var far: Vector3 = near + d * length
	var ga: float = float(ground.call(near.x, near.z))
	var gb: float = float(ground.call(far.x, far.z))

	if is_nan(ga) or is_nan(gb):
		return {"why": "bridge_ends"}   # no ground known under an end yet (or a bank too far below to reach)

	var thick: float = float(c.get("thick_m", 0.3))
	var top: float = maxf(ga, gb) + maxf(float(c.get("clear_m", 0.3)), thick) + float(clampi(lift, 0, lift_max(c))) * lift_step_m(c)   # never lower than its own thickness: the deck's underside rests on the bank, not in it
	var under: float = top - thick
	var t: float = ENDS_FREE_M

	while t <= length - ENDS_FREE_M + 0.001:
		var p: Vector3 = near + d * t
		var g: float = float(ground.call(p.x, p.z))

		if not is_nan(g) and g > under + 0.05:
			return {"why": "bridge_bank"}   # the ground rises into the deck between its ends

		if not is_nan(g) and under < g + _depth(water, p) + flood_m(c):
			return {"why": "bridge_low"}   # the plan: the deck's underside clears the flood height + 0.5 m (until floods exist, the water + 1 m)

		t += STEP_M

	var ra: float = ramp(c, top, near, -d, ground)
	var rb: float = ramp(c, top, far, d, ground)

	if ra < 0.0 or rb < 0.0:
		return {"why": "bridge_drop"}

	var sup: Array = []

	for at in support_spots(c):
		var p: Vector3 = near + d * float(at)
		var g: float = float(ground.call(p.x, p.z))

		if is_nan(g) or under - g > float(c.get("max_drop_m", 5.0)):
			return {"why": "bridge_deep"}   # a support reaches at most 5 m below the deck (Dave 24 Oct 2026: "make the poles 5 m long")

		var wet: float = _depth(water, p)

		if wet > 0.05 and flow.is_valid() and current_m_s(float(flow.call(p.x, p.z)), wet) > float(c.get("flow_max_m_s", 99.0)):
			return {"why": "bridge_current"}   # the plan: no support foot in water running faster than its tier holds

		sup.append(snappedf(maxf(under - g, 0.0) + float(c.get("bury_m", 1.0)), 0.01))

	var mid: Vector3 = near + d * (length * 0.5)
	return {"why": "", "pos": Vector3(mid.x, top, mid.z), "top": top, "ra": ra, "rb": rb, "sup": sup}


# The current a support foot meets: the drawn speed (WaterFlow.speed_at, the fastest of 4 cells of the 8 m grid) capped at critical flow,
# FROUDE_MAX x sqrt(9.81 x depth), as the water wheel caps it (data/water_flow.json froude_max; Sonny's water rules section 10 point 9). The drawn
# speed on steep brooks reads 7 to 12 m/s, so with no cap every pier in running water was refused (Dave 31 Dec 2026: "whenever I try to make a
# bridge it reports the water is running to quickly").
static func current_m_s(drawn: float, depth_m: float) -> float:
	return minf(drawn, FROUDE_MAX * sqrt(9.81 * maxf(depth_m, 0.0)))


# How far the deck's underside must stand over the water: the flood height (the water + flood_rise_m, 1 m, until floods exist) and flood_clear_m
# (0.5 m) over it, the building tiers plan s7. Over dry ground nothing more than the bank rule.
static func flood_m(c: Dictionary) -> float:
	return float(c.get("flood_rise_m", 1.0)) + float(c.get("flood_clear_m", 0.5))


static func _depth(water: Callable, p: Vector3) -> float:
	if not water.is_valid():
		return -INF   # not checked

	var d: float = float(water.call(p.x, p.z))
	return d if not is_nan(d) and d > 0.05 else -INF


# Where a deck's supports stand, in metres from its near end: as few as keep every free span within max_free_m, evenly spaced (the plan: a trestle,
# crib or pier "where the span needs them"). A deck no longer than its free span has none.
static func support_spots(c: Dictionary) -> Array:
	var length: float = deck_m(c)
	var gaps: int = maxi(int(ceil(length / float(c.get("max_free_m", length)) - 0.001)), 1)
	var out: Array = []

	for k in range(1, gaps):
		out.append(length * float(k) / float(gaps))

	return out


# How long a ramp from the deck's end at `start` (deck top `top`) runs outward along `out` at 1 in slope until it meets the ground, plus bury_m into
# it; -1 when it would drop more than max_drop_m first (Dave 24 Oct 2026) or no ground is known on the way.
static func ramp(c: Dictionary, top: float, start: Vector3, out: Vector3, ground: Callable) -> float:
	var slope: float = float(c.get("slope", 6.0))
	var reach: float = float(c.get("max_drop_m", 5.0)) * slope
	var s: float = 0.0

	while s <= reach + 0.001:
		var p: Vector3 = start + out * s
		var g: float = float(ground.call(p.x, p.z))

		if is_nan(g):
			return -1.0

		if top - s / slope <= g:
			return snappedf(s + float(c.get("bury_m", 1.0)), 0.01)

		s += STEP_M

	return -1.0


# The whole length paid for: the deck and both ramps (the plan: cost per metre of deck and of ramp).
static func metres(c: Dictionary, ra: float, rb: float) -> float:
	return deck_m(c) + maxf(ra, 0.0) + maxf(rb, 0.0)


# A bridge's materials: each per-metre amount times its length, rounded up.
static func cost(per_m: Array, length_m: float) -> Array:
	var out: Array = []

	for need in per_m:
		out.append([str(need[0]), int(ceil(float(need[1]) * length_m - 0.001))])

	return out


# The whole bill (blueprints.json "per_m" over deck and ramps, "support_per_m" over every support's height), one line an item.
static func bill(row: Dictionary, c: Dictionary, b: Dictionary) -> Array:
	var height: float = 0.0

	for h in b.get("sup", []):
		height += float(h)

	var out: Array = cost(row.get("per_m", []), metres(c, float(b.get("ra", 0.0)), float(b.get("rb", 0.0))))

	for need in cost(row.get("support_per_m", []), height):
		var merged: bool = false

		for line in out:
			if str(line[0]) == str(need[0]):
				line[1] = int(line[1]) + int(need[1])
				merged = true

		if not merged and int(need[1]) > 0:
			out.append(need)

	return out


# Its room on the ground, as PlacementRules._box gives one (centre, half size, turn, bottom, top): the deck and both ramps, from the lowest ramp
# end up to a rail's height over the deck, for the check against what already stands there.
static func room(c: Dictionary, near: Vector3, yaw_deg: float, s: Dictionary) -> Array:
	var d: Vector3 = forward(yaw_deg)
	var a: Vector3 = near - d * float(s["ra"])
	var b: Vector3 = near + d * (deck_m(c) + float(s["rb"]))
	var mid: Vector3 = (a + b) * 0.5
	var drop: float = float(c.get("max_drop_m", 5.0))
	return [Vector2(mid.x, mid.z), Vector2(float(c.get("width_m", 2.0)), a.distance_to(b)) * 0.5, deg_to_rad(yaw_deg), float(s["top"]) - drop, float(s["top"]) + 1.0]
