extends RefCounted

# What a store takes: a fire's store, a container's (structures.json "takes" / "takes_kinds") and a station's. One rule for both sides
# (Dave 17 Nov 2026: a campfire's window lit fiddleheads it would refuse): the server's put checks it (server_items._fire_takes, _box_takes)
# and the pack's golden line at an open store asks it (station_use.gd), so the two cannot drift apart again.


# Food a fire cooks: cooking.json cooks_into, or an id ending with one of cookable_suffixes; never the roast it gives.
static func cookable(item_id: String, cooking: Dictionary) -> bool:
	if item_id == "" or item_id == str(cooking.get("gives", "")):
		return false

	if cooking.get("cooks_into", {}).has(item_id):
		return true

	for suffix in cooking.get("cookable_suffixes", []):
		if item_id.ends_with(str(suffix)):
			return true

	return false


# Wood a fire burns (cooking.json fuel) or food it cooks: all a fire's store takes. A Fireplace's hearth fire (`hearth`) takes only the wood in
# cooking.json hearth_fuel (Dave 1 Jan 2027: "it cant take logs. it can only take kindling, sticks and firewood"), and the same food.
static func fire_takes(item_id: String, cooking: Dictionary, hearth: bool = false) -> bool:
	if item_id == "":
		return false

	if cooking.get("fuel", {}).has(item_id):
		return not hearth or (cooking.get("hearth_fuel", []) as Array).has(item_id)

	return cookable(item_id, cooking)


const CarryRules := preload("res://src/shared/carry_rules.gd")

static var _weights: Dictionary = {}   # weights.json, read once for each_max_kg


# Whether the structure kind's def names what it takes. A def with neither "takes" nor "takes_kinds" takes anything (each_max_kg still applies).
static func limited(def: Dictionary) -> bool:
	return not (def.get("takes", []) as Array).is_empty() or not (def.get("takes_kinds", []) as Array).is_empty()


# Whether one of the item is small enough for the def's "each_max_kg" (the Small sleigh's box: Dave 4 Dec 2026, R-HAUL-SLEIGHS). True when it has none.
static func fits(def: Dictionary, number: int, table) -> bool:
	if not def.has("each_max_kg"):
		return true

	if _weights.is_empty():
		_weights = CarryRules.load_config()

	return CarryRules.weight_of(table.id_of(number), _weights) <= float(def["each_max_kg"])


# How many of `amount` a container with "max_units" (the Log sleigh's 4 logs) still takes, counting every item in `box`; `amount` when it has none.
static func units_room(def: Dictionary, box, amount: int) -> int:
	if int(def.get("max_units", 0)) <= 0 or box == null:
		return amount

	var held: int = 0

	for i in box.slot_count:
		if box.numbers[i] != 0:
			held += box.counts[i]

	return clampi(int(def["max_units"]) - held, 0, amount)


# Whether a container (its structures.json def) takes an item number: "takes_kinds" items.json kinds, "takes" item ids or ingredient groups (any member).
static func takes(def: Dictionary, number: int, table) -> bool:
	if not fits(def, number, table):
		return false

	if not limited(def):
		return true

	if (def.get("takes_kinds", []) as Array).has(str(table.entry(table.id_of(number)).get("kind", ""))):
		return true

	for id in def.get("takes", []):
		var n: int = table.number_of(str(id))

		if n == number or table.group_members(n).has(number):
			return true

	return false


# Whether a container (its structures.json def) takes part in Autoload (protocol 139): plain storage with slots (chests, crates, barrels, racks,
# bins and the vehicles), not a Water barrel (its slots fill water containers), not a store that does its own work (a kiln, smelter, chopping block, platter, fish trap, a station's store) or a body's remains.
static func autoloads(def: Dictionary) -> bool:
	return int(def.get("slots", 0)) > 0 and not bool(def.get("take_only", false)) and str(def.get("use", "")) == "" and not bool(def.get("fills_containers", false)) and not def.has("smelt") and int(def.get("batch_logs", 0)) == 0 and int(def.get("out_slots", 0)) == 0 and not bool(def.get("one_store", false)) and not bool(def.get("fish_trap", false)) and not bool(def.get("trophy", false))
