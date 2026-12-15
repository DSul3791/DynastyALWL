extends RefCounted

# Building wear and repair rules (DESIGN_IDEAS.md Section 8.13, data/items/building_wear.json). Pure functions on the config so a test can run them.

const PATH := "res://data/items/building_wear.json"
const GAME_DAY_S := 3600.0
const FULL_WALL_M := 4.0   # the height of a Wall 2x4: a wall row with a height_m below it gets that share of the tier's hit points


static func load_config(path: String = PATH) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


# Structure kind -> ladder tier ("crude" ... "fortified") for every hammer-built piece (a blueprints.json row): its name's first word when that is a
# ladder tier, else name_tiers by that word, else hammer_tiers by the blueprint's hammer; the open or shut twin of each (structures.json toggle)
# too. A row whose structure has a skip_keys key keeps off the ladder. `blueprints`: the blueprints.json rows; `structures`: structures.json "structures".
static func tier_kinds(cfg: Dictionary, blueprints: Array, structures: Dictionary) -> Dictionary:
	var t: Dictionary = cfg.get("tiers", {})
	var ladder: Dictionary = t.get("ladder", {})
	var out: Dictionary = {}

	for row in blueprints:
		var kind: String = str(row.get("structure", ""))
		var def: Dictionary = structures.get(kind, {})

		if bool(row.get("retired", false)) or def.is_empty() or (t.get("skip_keys", []) as Array).any(func(k): return def.has(k)):
			continue

		if t.get("kind_tiers", {}).has(kind) and ladder.has(str(t["kind_tiers"][kind])):
			out[kind] = str(t["kind_tiers"][kind])   # a kind set by name, whatever its name or piece kind (the Log raft: refined, 400 hit points, LOG_RAFT.md A-24; its deck is a floor)
			continue

		if (t.get("skip_piece_kinds", []) as Array).any(func(k): return str(def.get("piece_kind", "")).begins_with(str(k))):
			continue   # a roof never wears (QA #88, Dave 8 Dec 2026): it is what keeps the weather off the rest; nor a Ceiling or flat roof (piece_kind floor, Dave 12 Dec 2026)

		var word: String = str(row.get("name", "")).get_slice(" ", 0).to_lower()
		var tier: String = word if ladder.has(word) else str(t.get("name_tiers", {}).get(word, t.get("hammer_tiers", {}).get(str(int(row.get("hammer", 1))), "")))

		if ladder.has(tier):
			out[kind] = tier

	for kind in out.keys():
		var twin: String = str(structures.get(kind, {}).get("toggle", ""))

		if twin != "":
			out[twin] = out[kind]

	return out


# {"T_s", "floor", "power"} for a structure kind, or {} when it does not wear. A ladder piece (`tiers`, from tier_kinds) wears in a straight line
# to 0 over T_s and also gives "tier", "hp", "shows_wear_at" and "failing_at"; a material wears by the square of the time to its floor.
static func rule_for(cfg: Dictionary, kind: String, tiers: Dictionary = {}, def: Dictionary = {}) -> Dictionary:
	if tiers.has(kind):
		var t: Dictionary = cfg["tiers"]
		var step: Dictionary = t["ladder"][tiers[kind]]
		var upkeep_s: float = float(step["upkeep_weeks"]) * float(t["week_game_days"]) * GAME_DAY_S
		var hp: int = int(step["hp"])

		if str(def.get("piece_kind", "")) == "wall" and float(def.get("height_m", FULL_WALL_M)) < FULL_WALL_M:
			hp = ceili(float(hp) * float(def["height_m"]) / FULL_WALL_M)   # a Wall 2x2 or 2x1 has its area's share of the tier's hit points (newWallPlan.md section 6)

		return {"T_s": upkeep_s / maxf(1.0 - float(t["shows_wear_at"]), 0.01), "floor": 0.0, "power": 1.0, "tier": str(tiers[kind]), "hp": hp,
				"shows_wear_at": float(t["shows_wear_at"]), "failing_at": float(t["failing_at"])}

	var material: String = str(cfg.get("kinds", {}).get(kind, ""))
	var row: Dictionary = cfg.get("materials", {}).get(material, {})

	if row.is_empty():
		return {}

	return {"T_s": float(row["T_game_days"]) * GAME_DAY_S, "floor": float(row["floor"]), "power": 2.0}


# 1.0 when new or just repaired, falling over T by the rule's power of the time since care (2: the square, 1: a straight line) to its floor.
static func condition(rule: Dictionary, cared_at_s: float, now_s: float) -> float:
	var share: float = clampf((now_s - cared_at_s) / maxf(float(rule["T_s"]), 1.0), 0.0, 1.0)
	return 1.0 - (1.0 - float(rule["floor"])) * pow(share, float(rule.get("power", 2.0)))


# A ladder piece's stage at condition `cond`: 0 sound, 1 shows wear (needs upkeep), 2 failing, 3 collapsed. A material piece is always 0.
static func stage(rule: Dictionary, cond: float) -> int:
	if not rule.has("tier") or cond > float(rule["shows_wear_at"]):
		return 0

	if cond <= 0.0:
		return 3

	return 2 if cond <= float(rule["failing_at"]) else 1


# What a repair costs: [[item id, count], ...] from the blueprint's cost [[id, n], ...]; repair_share of each times the condition lost, rounded up, at least 1.
static func repair_needs(cost: Array, cond: float, repair_share: float) -> Array:
	var out: Array = []

	for need in cost:
		out.append([str(need[0]), maxi(1, int(ceil(float(need[1]) * (1.0 - cond) * repair_share)))])

	return out
