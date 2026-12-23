extends RefCounted

# What E does on a tilled bed or garden plot (GOALS-REPAIR WP-R1B; FARMING_SPEC.md steps 3 to 5, 6 for the prompts). The client only asks: the server (server_items.gd plant_grid,
# water_bed, harvest) checks reach, seed, season, bed state and water, and its refusal text reaches the player as a notice. This is the client's wording of the one request it will
# send, from the bed's world-row extras (crop id, stage 0 to 3; server_items.crop_row_extra) and data/items/crops.json. It is pure so test_farm_prompt.gd can hold it.

const STAGE_NAMES := ["seedling", "young", "growing", "ripe"]
const RIPE := 3
const EMPTY_BED_PROMPT := "hold the hoe, right click and choose Plant to sow it"
const PlotWater := preload("res://src/shared/plot_water.gd")


# The seasons a crop row sows in (crops.json sow_seasons, an older row's one sow_season).
static func sow_seasons(def: Dictionary) -> Array:
	return def.get("sow_seasons", [def.get("sow_season", "spring")])


# Whether a row of the hoe's plant list can go in now (Dave 22 Nov 2026): nothing in winter (the ground is frozen hard), a crop seed only in its own
# sowing seasons; a bush or a tree's seed any other season. The server's sowing and planting refusals ask the same, so the list and the server agree.
static func plantable_now(crops: Dictionary, item: String, kind: String, season: String) -> bool:
	if season == "winter":
		return false

	if kind != "seed":
		return true

	return sow_seasons(crops.get(crop_of_seed(crops, item), {})).has(season)


# Greenhouses (Dave 19 Dec 2026, QA #181): a bed under a Glass ceiling or Glass roof panel sows a month earlier and grows a month longer, and
# gives GLASS_YIELD of the crop. GLASS_KINDS are the glass pieces (R-BUILD-GLASS-WINDOWS); a bed's square metre is under glass when one stands
# within GLASS_REACH_M of it on the ground plan (a 2 by 2 m piece covers its square). MONTH_S is a twelfth of the game year in game seconds.
const GLASS_KINDS := ["glass_ceiling", "glass_roof", "glass_roof_65"]
const GLASS_REACH_M := 1.5
const GLASS_YIELD := 1.3
const MONTH_S := 365.0 * 86400.0 / 12.0


# Whether a seed can go in under glass: in its own season now, or in the season a month from now (`ahead`), so spring crops go in at winter's end.
static func plantable_under_glass(crops: Dictionary, item: String, kind: String, season: String, ahead: String) -> bool:
	return plantable_now(crops, item, kind, season) or plantable_now(crops, item, kind, ahead)


# Whether winter stops a crop under glass: only when it is winter now, a month ago and a month ahead (the middle of the winter).
static func glass_winter(season: String, month_ago: String, ahead: String) -> bool:
	return season == "winter" and month_ago == "winter" and ahead == "winter"


# The crop a seed item sows (crops.json "seed"), "" when the item is not a crop seed.
static func crop_of_seed(crops: Dictionary, seed_id: String) -> String:
	if seed_id == "":
		return ""

	for id in crops:
		if str(crops[id].get("seed", "")) == seed_id or str(crops[id].get("grain_seed", "")) == seed_id:   # a grain sows its own threshed grain too (Dave 18 Dec 2026)
			return str(id)

	return ""


# The units one planting spot (a square metre) takes: its threshed grain, one a plant at the crop's real spacing (crops.json grain_seed, plant_m;
# Dave 18 Dec 2026: "we are not planting per square meter we are planting per plant", grain at real weight), else its sow_seeds (a pinch of loose
# seed). The plants are drawn fewer (dot_m, at most DOTS_MAX a side) so a big field stays light to draw.
static func sow_count(crop: Dictionary, seed_id: String) -> int:
	if seed_id != "" and str(crop.get("grain_seed", "")) == seed_id:
		var side: int = maxi(roundi(1.0 / float(crop.get("plant_m", crop.get("dot_m", 1.0)))), 1)
		return side * side

	return maxi(int(crop.get("sow_seeds", 1)), 1)


# The Inspect line on a garden crop (Dave 18 Dec 2026: "when you look at an item in inspection mode it should tell you plant near bees and
# harvest with InsertProperToolNameHere for the best results." / "if its a garden item"): a Wooden beehive within garden_m raises every crop's
# yield (server_items._hive_yield_x; a grain's per-plant roll), and the crop's own tool_to_harvest gives the full yield.
static func best_results_hint(crop: Dictionary) -> String:
	match str(crop.get("tool_to_harvest", "hand")):
		"sickle":
			return "Plant near bees and harvest with a Sickle or a Scythe for the best results."
		"knife":
			return "Plant near bees and harvest with a Knife for the best results."

	return "Plant near bees and pick it by hand for the best results."

# The decision for one bed: {"act": "harvest" | "water" | "none", "prompt": the E line, "b": the pack slot the request carries (the container for a water, else 0)}.
# inventory_view._bed_interaction sends ACT_HARVEST / ACT_WATER_BED with the bed id as `a` and this `b`; "none" sends nothing and shows the prompt as a notice.
# crop_id/stage: the bed's crop ("" for an empty bed); water_slot: the held container that holds water, the one E uses to drink and fill (-1 when none).
# moist: the bed's soil moisture percent from its row (server_items.crop_row_extra "moist", -1 when the row has none); moist_cfg: crops.json "moisture".
# E never sows (Dave play test 19 Nov 2026: seeds went in without the hoe in hand): sowing is the hoe's Plant grid only (ACT_PLANT_GRID), so an empty bed only says how.
# `feed_slot`/`feed_name`: compost or bonemeal in hand (survival audit N2): E on a growing crop feeds the bed with it; the server says when all is fed.
static func bed_action(crops: Dictionary, crop_id: String, stage: int, water_slot: int, moist: int = -1, moist_cfg: Dictionary = {}, feed_slot: int = -1, feed_name: String = "") -> Dictionary:
	var soil: String = soil_words(moist, moist_cfg)

	if crop_id == "":
		return {"act": "none", "prompt": "A tilled bed%s: %s" % [" (%s)" % soil if soil != "" else "", EMPTY_BED_PROMPT], "b": 0}

	var def: Dictionary = crops.get(crop_id, {})
	var name: String = str(def.get("name", crop_id)).to_lower()

	if stage >= RIPE:
		var tool_class: String = str(def.get("tool_to_harvest", "hand"))
		return {"act": "harvest", "prompt": "Press E to harvest the %s%s" % [name, "" if tool_class == "hand" else " (a %s gives the full yield)" % tool_class], "b": 0}

	if feed_slot >= 0:
		return {"act": "feed", "prompt": "Press E to feed the %s with %s (%s%s)" % [name, feed_name.to_lower(), STAGE_NAMES[clampi(stage, 0, RIPE)], ", " + soil if soil != "" else ""], "b": feed_slot}

	# PROVISIONAL (GOALS-REPAIR A-7): to water, hold a filled freshwater container and tap E on the growing crop; the server draws from that slot (REPAIR_DECISIONS.md section 4).
	if water_slot >= 0:
		return {"act": "water", "prompt": "Press E to water the %s (%s%s)" % [name, STAGE_NAMES[clampi(stage, 0, RIPE)], ", " + soil if soil != "" else ""], "b": water_slot}

	return {"act": "none", "prompt": "%s, %s%s: hold a filled bucket or waterskin and press E to water it" % [name.capitalize(), STAGE_NAMES[clampi(stage, 0, RIPE)], ", " + soil if soil != "" else ""], "b": 0}


# The soil's moisture as the look-at line says it (Dave 19 Nov 2026: "if it needs water it should show its moisture content"): "soil 45% damp",
# "soil 15% dry, needs water"; "" when the row carries no moisture.
static func soil_words(moist: int, moist_cfg: Dictionary) -> String:
	if moist < 0:
		return ""

	var word: String = PlotWater.word(moist_cfg, float(moist))
	return "soil %d%% %s" % [moist, "dry, needs water" if word == "dry" else word]


# The hoe's Garden mode (Dave 14 Nov 2026: "gardening should also be another option on the right click of the Hoe ... make garden plots or plant seeds, plants, shrubs";
# master s2.1 "Create Garden Plot, Plant"). What the pack carries that the hoe can plant, one row per kind, in pack order: {"id", "kind": "seed" | "bush" | "tree"}.
# `ids`: the item id in each pack slot ("" for an empty slot). A bush is a dug-up shrub (`<species>_bush`, drops.json shrub_work dig_suffix); a tree seed is any item
# in `tree_seeds` (item id -> species, from drops.json trunk.felled_seeds: each tree's own "<Tree> seed" item). A crop seed is a crop seed first.
static func plantables(crops: Dictionary, ids: Array, bush_suffix: String = "_bush", tree_seeds: Dictionary = {}) -> Array:
	var rows: Array = []
	var seen: Dictionary = {}

	for id in ids:
		var item: String = str(id)

		if item == "" or seen.has(item):
			continue

		var kind: String = "seed" if crop_of_seed(crops, item) != "" else ("bush" if item.ends_with(bush_suffix) else ("tree" if tree_seeds.has(item) else ""))

		if kind != "":
			seen[item] = true
			rows.append({"id": item, "kind": kind})

	return rows


# The hoe grid (Dave 14 Nov 2026): "green markers that show you the size of the garden on the ground and you can size it using the arrow keys plus the alt
# button ... turning the mouse wheel will cause the marked out area to rotate a little bit so you can line up your gardens"; planting uses "the same
# mechanism", with "the spacing ... adjusted according to the plant that you picked". One grid, width by length, turned by the wheel. PROVISIONAL limits.
const GRID_MAX_SIDE := 100     # Dave 10 Dec 2026: the hoe grid grows to 100 by 100 (sides 1 to 10 a metre at a time, then 20 to 100 ten at a time, GRID_SIDES)
const GRID_SIDES := [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100]
const FEED_ITEMS := ["compost", "bonemeal"]   # held, they feed a bed's growing crops (survival audit N2; server_items COMPOST_ITEMS)
const BLOCK_SIDE := 10         # a garden wider than this is tilled as 10 m by 10 m tilled blocks (structures.json tilled_block), not 1 m beds
const GRID_TURN_DEG := 5       # PROVISIONAL: one wheel notch turns the grid this far
const SEED_SPACING_M := 1.0    # seeds go one to a tilled metre bed (the server's beds are 1 m)
const BUSH_SPACING_M := 2.0    # PROVISIONAL: bushes two metres apart (the server's own gap is PLANT_BUSH_GAP_M, 1 m)
const TREE_SPACING_M := 3.0    # PROVISIONAL: tree seeds three metres apart (the server's own gap is PLANT_TREE_GAP_M, 2 m)


# Plants a side in one square metre of a bed for a crop row (Dave 10 Dec 2026: "one plant per dot", the dots "the appropriate size apart according to
# the plant type"): crops.json "dot_m" (0.2 m gives 5 by 5, 0.3 m 3 by 3, 0.5 m 2 by 2), at most 5; one for a crop without it (bushes and trees keep spacing_m between cells).
const DOTS_MAX := 5   # 5 by 5: the close-sown grains (dot_m 0.2, Dave 18 Dec 2026)


static func dots_per_side(crop_row: Dictionary) -> int:
	return clampi(roundi(1.0 / float(crop_row["dot_m"])), 1, DOTS_MAX) if float(crop_row.get("dot_m", 0.0)) > 0.0 else 1


# The dots' offsets inside a square metre (unturned, about its middle), n a side.
static func dot_offsets(n: int) -> Array:
	var out: Array = []

	for a in n:
		for c in n:
			out.append(Vector2((float(c) + 0.5) / float(n) - 0.5, (float(a) + 0.5) / float(n) - 0.5))

	return out


# The next grid side `by` steps (Alt + arrow) from `side`, along GRID_SIDES.
static func side_step(side: int, by: int) -> int:
	var at: int = GRID_SIDES.find(side)

	if at < 0:
		at = GRID_SIDES.find(clampi(side, 1, BLOCK_SIDE))

	return int(GRID_SIDES[clampi(at + by, 0, GRID_SIDES.size() - 1)])


# A side as sent in a grid's code (two digits): its place in GRID_SIDES, counted from 1, so sides 1 to 10 are sent as themselves.
static func side_code(side: int) -> int:
	return maxi(GRID_SIDES.find(side), 0) + 1


static func side_of(code: int) -> int:
	return int(GRID_SIDES[clampi(code - 1, 0, GRID_SIDES.size() - 1)])


# A Till Garden Grid's sides as tilled: when either side is over BLOCK_SIDE, both are whole tilled blocks (each side rounded up to tens).
static func garden_sides(w: int, d: int) -> Vector2i:
	if maxi(w, d) <= BLOCK_SIDE:
		return Vector2i(w, d)

	return Vector2i(ceili(float(w) / BLOCK_SIDE) * BLOCK_SIDE, ceili(float(d) / BLOCK_SIDE) * BLOCK_SIDE)


# The square metre of an n by n plot (centre, turned yaw_deg, PlacementRules.plot_cells order) that a flat point falls on: its centre, or null off the plot.
static func cell_of_plot(n: int, centre: Vector2, yaw_deg: float, flat: Vector2) -> Variant:
	var local: Vector2 = (flat - centre).rotated(deg_to_rad(yaw_deg))
	var half: float = float(n - 1) * 0.5
	var c: int = roundi(local.x + half)
	var a: int = roundi(local.y + half)

	if c < 0 or a < 0 or c >= n or a >= n:
		return null

	var cell: Vector2 = Vector2(float(c) - half, float(a) - half)

	if absf(local.x - cell.x) > 0.5 or absf(local.y - cell.y) > 0.5:
		return null

	return centre + cell.rotated(-deg_to_rad(yaw_deg))


# How many square metres a side a bed or plot holds, one crop each (Dave 14 Nov 2026: Small 1, Medium 4, Large 9): its smaller footprint side in whole
# metres, at least 1 (a tilled bed, a pot and a planter hold one).
static func bed_side(def: Dictionary) -> int:
	return maxi(1, floori(minf(float(def.get("footprint_x", 1.0)), float(def.get("footprint_z", def.get("footprint_x", 1.0)))) + 0.01))


# The grid spacing for a picked plant: its crops.json row's "spacing_m" when it has one, else by kind (seed, bush, tree; tilling is 1 m beds).
static func spacing_of(kind: String, crop_row: Dictionary = {}) -> float:
	if crop_row.has("spacing_m"):
		return float(crop_row["spacing_m"])

	return BUSH_SPACING_M if kind == "bush" else (TREE_SPACING_M if kind == "tree" else SEED_SPACING_M)


# The grid's points, `w` across (x) by `d` along (z) at `step` apart round `centre`, turned `yaw_deg` the way a structure's yaw turns it (Godot's
# rotation about y). The server works the same points from the same centre (server_items.till_garden).
static func grid_points(w: int, d: int, step: float, centre: Vector2, yaw_deg: int) -> Array:
	var points: Array = []
	var turn: float = -deg_to_rad(float(yaw_deg))

	for a in range(d):
		for c in range(w):
			points.append(centre + Vector2((float(c) - float(w - 1) * 0.5) * step, (float(a) - float(d - 1) * 0.5) * step).rotated(turn))

	return points


# The point of an n by n grid of 1 m squares (grid_points, step 1) nearest `here`: here turned into the grid, rounded and kept on it, turned back.
# One sum, not a walk of every square (a 10 m tilled block has 100; survival audit N1).
static func nearest_grid_point(n: int, centre: Vector2, yaw_deg: int, here: Vector2) -> Vector2:
	var turn: float = -deg_to_rad(float(yaw_deg))
	var half: float = float(n - 1) * 0.5
	var local: Vector2 = (here - centre).rotated(-turn)
	var cell: Vector2 = Vector2(clampf(roundf(local.x + half), 0.0, float(n - 1)) - half, clampf(roundf(local.y + half), 0.0, float(n - 1)) - half)
	return centre + cell.rotated(turn)


# Whether a grid turned yaw_deg runs its width (columns) to the player's right, looking along `toward`; false when its length does. The grid grows from its
# corner to the right and forward, and Alt + Right / Alt + Up make it bigger that way (Dave 24 Nov 2026), so the keys follow the axis that points there.
static func across_is_right(yaw_deg: int, toward: Vector2) -> bool:
	var turn: float = -deg_to_rad(float(yaw_deg))
	var fwd: Vector2 = toward.normalized() if toward.length() > 0.001 else Vector2(0.0, -1.0)
	var right: Vector2 = Vector2(-fwd.y, fwd.x)
	return absf(Vector2(1.0, 0.0).rotated(turn).dot(right)) >= absf(Vector2(0.0, 1.0).rotated(turn).dot(right))


# Where the grid's centre goes when its bottom left point sits on `corner` (Dave 24 Nov 2026: "should put the bottom left corner of the grid at your
# crosshairs"): seen by the player looking along `toward`, the grid runs forward and to the right of that point, whatever its turn.
static func grid_from_corner(w: int, d: int, step: float, corner: Vector2, yaw_deg: int, toward: Vector2) -> Vector2:
	var turn: float = -deg_to_rad(float(yaw_deg))
	var across: Vector2 = Vector2(step, 0.0).rotated(turn)   # one column on (width)
	var along: Vector2 = Vector2(0.0, step).rotated(turn)    # one row on (length)
	var fwd: Vector2 = toward.normalized() if toward.length() > 0.001 else Vector2(0.0, -1.0)
	var right: Vector2 = Vector2(-fwd.y, fwd.x)
	var sign_of := func(v: float) -> float: return -1.0 if v < 0.0 else 1.0
	var s_across: float
	var s_along: float

	if across_is_right(yaw_deg, toward):
		s_across = sign_of.call(across.dot(right))
		s_along = sign_of.call(along.dot(fwd))
	else:
		s_across = sign_of.call(across.dot(fwd))
		s_along = sign_of.call(along.dot(right))

	return corner + across * s_across * float(w - 1) * 0.5 + along * s_along * float(d - 1) * 0.5


# Whether a flat point lies on a bed or plot: its square footprint (half side `half`) turned `yaw_deg` round `centre`.
static func on_square(point: Vector2, centre: Vector2, half: float, yaw_deg: float) -> bool:
	var local: Vector2 = (point - centre).rotated(deg_to_rad(yaw_deg))
	return absf(local.x) <= half and absf(local.y) <= half
