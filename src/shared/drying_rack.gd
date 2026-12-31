extends RefCounted
# The Drying rack (design/DRYING_RACK_PLAN.md v1.1; Dave 31 Dec 2026: "it needs an inventory and it doesnt need a menu. anything you put in
# it that can dry should start drying and finish and remain in the inventory. its inventory should depend on weight").
# - What dries: data/items/drying.json rows (a raw id or an ingredient group). A put takes whole batches only (need raw items each).
# - Each put is its own stack: inst "dry" = game hours left. The spoil tick (server_items._spoil_tick) runs step() for every rack, so it
#   dries with nobody near. Rate = season_mult, x heat_mult near a heat source; rain on a rack with no cover stops the clock.
# - Done: need raw items become give dried items (100 % of the kcal; food plan N2), at the raw stack's freshness.
# - Dried food on an uncovered rack in rain ages damp_mult times as fast.
# - The rack holds max_kg by weight, any number of kinds.

const CarryRules := preload("res://src/shared/carry_rules.gd")
const PATH := "res://data/items/drying.json"

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if typeof(parsed) == TYPE_DICTIONARY else {"rows": {}}

	return _data


# The drying.json row for an item: its own id first, then a group row it belongs to; {} when it does not dry.
static func row_of(table, number: int) -> Dictionary:
	var rows: Dictionary = data().get("rows", {})
	var id: String = table.id_of(number)

	if rows.has(id):   # a group's own item (the shop's "Mushrooms", "Berries") is not food to dry: only its members dry (no buy-dry-sell loop)
		return {} if table.group_members(number).size() > 1 else rows[id]

	for key in rows:
		var group: int = table.number_of(str(key))

		if group > 0 and group != number and str(rows[key]["into"]) != id and table.group_members(group).has(number):   # dried herbs (in the herbs group) do not dry again
			return rows[key]

	return {}


static func need_of(id: String) -> int:
	return maxi(int(data().get("need", {}).get(id, 1)), 1)


static func give_of(id: String) -> int:
	return maxi(int(data().get("give", {}).get(id, 1)), 1)


static func max_kg() -> float:
	return float(data().get("max_kg", 12.0))


# Why the rack refuses `number` from a player whose pack has `tool_count` of the row's keeps tool; "" when it takes it.
static func refusal(table, number: int, tool_count: int) -> String:
	var row: Dictionary = row_of(table, number)

	if row.is_empty():
		return "That does not dry."

	if row.has("keeps") and tool_count <= 0:
		return "Keep a %s in your pack to scrape it onto the rack." % table.sentence_name(table.number_of(str(row["keeps"])))

	return ""


# Kg on the rack now.
static func kg_in(chest, table, carry_cfg: Dictionary) -> float:
	var kg: float = 0.0

	for s in chest.slot_count:
		if chest.numbers[s] != 0:
			var unit: float = CarryRules.weight_of(table.id_of(chest.numbers[s]), carry_cfg)
			kg += unit * float(chest.counts[s]) + CarryRules.fish_kg_delta(chest.inst_of(s), unit, chest.counts[s])   # a caught fish weighs its own grams

	return kg


# How many of `amount` (inst held_inst) the rack takes: whole batches (need raw items each) within max_kg.
static func room(chest, table, carry_cfg: Dictionary, number: int, amount: int, held_inst: Dictionary = {}) -> int:
	var unit: float = CarryRules.weight_of(table.id_of(number), carry_cfg)
	var each: float = maxf(unit + CarryRules.fish_kg_delta(held_inst, unit, 1), 0.0001)
	var fits: int = clampi(int(floor((max_kg() - kg_in(chest, table, carry_cfg)) / each + 0.0001)), 0, amount)
	var need: int = need_of(table.id_of(number))
	@warning_ignore("integer_division")
	return fits / need * need


# The refusal when room() gave 0 for a put of `amount`.
static func full_line(table, number: int, amount: int) -> String:
	var need: int = need_of(table.id_of(number))

	if amount < need:
		return "One batch takes %d %s." % [need, table.sentence_name(number)]

	return "The Drying rack is full: it holds %d kg." % int(max_kg())


# Whether rain stops a rack's clock (Dave 31 Dec 2026: "if the rack is under cover protected from rain it should keep drying"):
# rain at least rain_min (the fire's RAIN_PUTS_OUT) and no cover. cover = server_items cover_at (0 open, 1 under a tree's crown, 2 under a
# built roof or in a cave); covered over 0.5, the same rule a fire, a lamp and wet wood use.
static func rain_blocks(rain: float, rain_min: float, cover: float) -> bool:
	return rain >= rain_min and cover <= 0.5


# Whether a rack at `at` stands in a heat source's reach (Dave 31 Dec 2026: "if the rack is close to a fireplace or campfire or any heat
# source it should get a small speed boost"): heat = [[position, reach m], ...] (server_items: lit fires, Fireplaces and braziers by their
# fire_tiers heat_radius_m, and lit kilns, smelters and forges).
static func near_heat(at: Vector3, heat: Array) -> bool:
	for row in heat:
		if at.distance_to(row[0]) <= float(row[1]):
			return true

	return false


# The inst a put stack gets: its drying clock in game hours.
static func start_inst(table, number: int, held_inst: Dictionary) -> Dictionary:
	var out: Dictionary = held_inst.duplicate()
	out["dry"] = float(row_of(table, number).get("hours", 24.0))
	return out


# One step for one rack: `hours` game hours of `season`; rained_on = rain on a rack with no cover; damp_units = extra age for dried
# food in that rain. True when anything changed.
static func step(chest, table, hours: float, season: String, rained_on: bool, damp_units: int, heated: bool = false) -> bool:
	var changed: bool = false
	var rate: float = float(data().get("season_mult", {}).get(season, 1.0)) * (float(data().get("heat_mult", 1.25)) if heated else 1.0)

	for s in chest.slot_count:
		if chest.numbers[s] == 0:
			continue

		var inst: Dictionary = chest.inst_of(s)

		if not inst.has("dry"):
			if rained_on and damp_units > 0 and table.shelf_units(chest.numbers[s]) > 0:
				chest.wear[s] += damp_units   # damp: dried food left out in the rain
				changed = true

			continue

		var row: Dictionary = row_of(table, chest.numbers[s])

		if row.is_empty():   # it rotted on the rack (rotten food dries into nothing)
			inst.erase("dry")
			chest.inst[s] = inst
			changed = true
			continue

		if rained_on:   # the clock stops; the store shows "Paused: rain"
			if not inst.has("rain"):
				inst["rain"] = true
				chest.inst[s] = inst
				changed = true

			continue

		inst.erase("rain")
		inst["dry"] = float(inst["dry"]) - hours * rate
		chest.inst[s] = inst
		changed = true

		if float(inst["dry"]) <= 0.0:
			_finish(chest, table, s, row)

	return changed


# A stack's clock ended: need raw items become give dried items at the raw stack's freshness.
static func _finish(chest, table, s: int, row: Dictionary) -> void:
	var raw: int = chest.numbers[s]
	var id: String = table.id_of(raw)
	var out: int = table.number_of(str(row["into"]))
	var fresh: float = table.freshness(raw, chest.wear[s])
	@warning_ignore("integer_division")
	var batches: int = chest.counts[s] / need_of(id)
	var left: int = chest.counts[s] - batches * need_of(id)   # a part batch (some taken off early) stays raw, with no clock
	var age: int = int(round((1.0 - fresh) * float(table.shelf_units(out))))
	var wear_raw: int = chest.wear[s]
	chest.clear_slot(s)
	chest.add(out, batches * give_of(id), age, {})

	if left > 0:
		chest.add(raw, left, wear_raw, {})


# The line a stack shows in the rack's store; "" for a stack that is not drying.
static func status(inst: Dictionary) -> String:
	if not inst.has("dry"):
		return ""

	if inst.has("rain"):
		return "Paused: rain"

	return "Drying: %d h left" % ceili(maxf(float(inst["dry"]), 0.0))
