extends RefCounted

const DRIFT_END := 49152   # flora_placer.gd DRIFT_END (its STAND_BASE); a literal, as flora_placer loads this file through tree_builder (test_flower_drifts checks they match)

# What picking a plant by hand gives and needs (data/items/drops.json). Shared so the client's
# "Press E to harvest" prompt says the same thing the server will do.


# The tool class a natural yield needs ("" = by hand), from drops.json tool_rules.
static func tool_for(item_id: String, drops: Dictionary) -> String:
	var suffixes: Dictionary = drops.get("tool_rules", {}).get("suffixes", {})

	for tool_class in suffixes:
		for suffix in suffixes[tool_class]:
			if item_id.ends_with(str(suffix)):
				return str(tool_class)

	return ""


static func tool_name(tool_class: String, drops: Dictionary) -> String:
	return str(drops.get("tool_rules", {}).get("tool_names", {}).get(tool_class, tool_class))


# The harvest row of a species: {"item", "count"} from drops.json "berry_yield" (berries) or "harvest_yield" (herbs, flowers, roots, mushrooms, other fruit);
# {} when it has none. One field for both: E gives that product only, once a season, and the plant stays standing and bare until the season changes.
# A row with "by_season" gives a different product by season (wild rose: petals in summer, hips in autumn): `season` picks that season's row, {} in a
# season it has none; with no season ("" or "all") the first season's row answers "is this a harvest plant" and names its product.
static func harvest_row(drops: Dictionary, species_name: String, season: String = "") -> Dictionary:
	var row: Dictionary = (drops.get("berry_yield", {}) as Dictionary).get(species_name, {})

	if row.is_empty():
		row = (drops.get("harvest_yield", {}) as Dictionary).get(species_name, {})

	if not row.has("by_season"):
		return row

	var by_season: Dictionary = row["by_season"]

	if season == "" or season == "all":
		return {} if by_season.is_empty() else by_season[by_season.keys()[0]]

	return by_season.get(season, {})


# Dave's count rule, once: the table count scaled by the plant's size against an average one of its species (patch scale 1 to 3 from drops.json
# "yield_scale", never below the table number, never above 3x), rounded up, never 0. Berries and every other harvest plant call this.
static func harvest_scale(drops: Dictionary, plant_height: float, flora_entry: Dictionary) -> float:
	var limits: Dictionary = drops.get("yield_scale", {})
	var low: float = float(limits.get("min", 1.0))
	var high: float = float(limits.get("max", 3.0))

	if plant_height <= 0.0 or not flora_entry.has("height_m"):
		return low

	var range_m: Array = flora_entry["height_m"]
	return clampf(plant_height / maxf((float(range_m[0]) + float(range_m[1])) * 0.5, 0.01), low, high)


static func harvest_count(row: Dictionary, scale: float) -> int:
	return maxi(1, int(ceil(float(row.get("count", 1)) * scale - 0.0001)))


# Flower drifts (W6; coordinator 1 Jan 2027: no free store): a drift plant (flora_placer drift numbers, below DRIFT_END, of a species with a
# "drift" block) gives its drift count, 1 by default, and no seeds; a lone or patch plant keeps the full count. Player and town gatherer alike.
# plant_id: the flora item id as the flora key carries it (species << 16 | plant number); only the plant number is read.
static func drift_plant(flora_entry: Dictionary, plant_id: int) -> bool:
	return flora_entry.has("drift") and plant_id >= 0 and (plant_id & 0xFFFF) < DRIFT_END


static func drift_count(flora_entry: Dictionary, plant_id: int, count: int) -> int:
	return mini(count, maxi(1, int((flora_entry["drift"] as Dictionary).get("count", 1)))) if drift_plant(flora_entry, plant_id) else count


# Can this plant be picked now? {"ok": bool, "reason": String}. `flora_row` is the flora table row,
# `has_tool` a Callable(tool class) -> bool, `item_exists` a Callable(item id) -> bool.
# How many pieces of fruit a tree holds when full (drops.json "fruit_tree" max range, the flora row's height range, the tree's id and height): the species range, scaled by
# the tree's height against the species reference (0.6 to 1.5 times) with a stable variance from its id. Server and client use this one formula.
static func fruit_max(fruit_cfg: Dictionary, flora_row: Dictionary, flora_id: int, plant_height: float) -> int:
	if fruit_cfg.is_empty():
		return 0

	var range_: Array = fruit_cfg.get("max", [40, 100])
	var size: float = 1.0

	if plant_height > 0.0 and flora_row.has("height_m"):
		var heights: Array = flora_row["height_m"]
		size = clampf(plant_height / maxf((float(heights[0]) + float(heights[1])) * 0.5, 0.01), 0.6, 1.5)

	var variance: float = float(hash(flora_id * 2654435761) % 1000) / 1000.0
	return maxi(int(round(lerpf(float(range_[0]), float(range_[1]), variance) * size)), 1)


# True when the plant's flora.json "season" list allows the season now (an empty list or "all" always does).
static func in_season(flora_row: Dictionary, season: String) -> bool:
	var seasons: Array = flora_row.get("season", [])
	return seasons.is_empty() or seasons.has("all") or season == "" or seasons.has(season)


# Unripe fruit (Dave 19 Dec 2026, R-FLORA-FRUIT-IN-SEASON): a fruit tree's fruit hangs unripe in the season just before its first pick season, and can be
# picked then as its drops.json fruit_tree "unripe" item. Not in a pick season, and never for a tree that bears all year.
const SEASON_ORDER := ["spring", "summer", "autumn", "winter"]


static func unripe(flora_row: Dictionary, season: String) -> bool:
	var seasons: Array = flora_row.get("season", [])
	var at: int = SEASON_ORDER.find(season)

	if at < 0 or seasons.is_empty() or seasons.has("all") or seasons.has(season):
		return false

	return seasons.has(SEASON_ORDER[(at + 1) % SEASON_ORDER.size()])


# Out of season, a herb, flower or mushroom is not drawn at all (FloraView) and offers nothing; woody plants and berry bushes stay drawn but offer nothing either.
# Plants of the shapes below stay drawn all year (ground cover that is not a seasonal product).
const ALWAYS_DRAWN_SHAPES := ["grass", "fern", "reed"]


# A grass or reed (or other always-drawn plant) with a plain drops.json by_species yield (plant fibre) picks all year: Dave 1 Jan 2027, "I expect
# to always be able to pick grass if its there and visible" and "they should all pick" (R-FARM-PICK-GONE). Out of its season it gives only the
# plain rows (and seeds in their own season); its special yields (cotton grass tinder, stormreed stalks) keep their season.
static func picks_all_year(flora_row: Dictionary, rows: Array) -> bool:
	return not rows.is_empty() and str(flora_row.get("kind", "")) == "plant" and ALWAYS_DRAWN_SHAPES.has(str(flora_row.get("shape", "")))


# A harvest plant drawn as a grass tuft all year (samphire, plantain) picks out of its season too: drops.json "off_season" gives its plain rows
# (plant fibre) and the plant is cut; its food or medicine keeps its season (coordinator's pick under "they should all pick", 1 Jan 2027).
static func off_season_rows(flora_row: Dictionary, drops: Dictionary) -> Array:
	if str(flora_row.get("kind", "")) != "plant" or not ALWAYS_DRAWN_SHAPES.has(str(flora_row.get("shape", ""))):
		return []

	return (drops.get("off_season", {}) as Dictionary).get(str(flora_row.get("name", "")), [])


static func hidden_out_of_season(flora_row: Dictionary, season: String, berry_bush: bool) -> bool:
	if str(flora_row.get("kind", "")) != "plant" or berry_bush or ALWAYS_DRAWN_SHAPES.has(str(flora_row.get("shape", ""))):
		return false

	return not in_season(flora_row, season)


static func check(flora_row: Dictionary, kind: String, drops: Dictionary, season: String, has_tool: Callable, item_exists: Callable) -> Dictionary:
	var name: String = str(flora_row.get("name", ""))
	var rows: Array = drops.get("by_species", {}).get(name, drops.get("by_kind", {}).get(kind, []))

	# A harvest plant (drops.json "berry_yield" or "harvest_yield"): E picks its product, in the plant's season only.
	if not harvest_row(drops, name).is_empty():
		var berry_seasons: Array = flora_row.get("season", [])
		var in_berry_season: bool = berry_seasons.is_empty() or berry_seasons.has("all") or berry_seasons.has(season)
		var harvest_now: bool = in_berry_season and not harvest_row(drops, name, season).is_empty()
		return {"ok": true, "reason": ""} if harvest_now or not off_season_rows(flora_row, drops).is_empty() else {"ok": false, "reason": "not in season"}

	if not rows.is_empty():
		return {"ok": true, "reason": ""} if in_season(flora_row, season) or picks_all_year(flora_row, rows) else {"ok": false, "reason": "not in season"}

	var yields: Array = flora_row.get("yields", [])
	var seasons: Array = flora_row.get("season", [])

	if yields.is_empty():
		var wild_seed: Dictionary = (drops.get("seed_drops", {}) as Dictionary).get(name, {})   # a plant with only its seed to give (sea holly): picked when it has gone to seed
		return {"ok": true, "reason": ""} if (wild_seed.get("seasons", []) as Array).has(season) else {"ok": false, "reason": "nothing to pick"}

	if not (seasons.has("all") or seasons.has(season)):
		return {"ok": false, "reason": "nothing to pick this season"}

	var missing: String = ""

	for candidate in yields:
		if not item_exists.call(str(candidate)):
			continue

		var needed: String = tool_for(str(candidate), drops)

		if needed == "" or has_tool.call(needed):
			return {"ok": true, "reason": ""}

		missing = needed

	if missing != "":
		return {"ok": false, "reason": "needs %s" % tool_name(missing, drops)}

	return {"ok": false, "reason": "nothing to pick"}
