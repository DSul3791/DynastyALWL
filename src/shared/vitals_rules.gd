extends RefCounted

# What eating or applying an item does (data/items/vitals.json). Shared so the client's Eat button
# and right click offer only what the server will accept.

const PATH := "res://data/items/vitals.json"


static func load_config() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


# What a bite of food worth `kcal` fresh really feeds at `freshness` (0 rotten to 1 fresh): stale food feeds less, down to half. The server's eat
# and the item tooltip both use it, so the tooltip's kcal is what eating it gives.
static func eaten_kcal(kcal: int, freshness: float) -> int:
	return int(round(float(kcal) * (0.5 + 0.5 * clampf(freshness, 0.0, 1.0))))


# Hunger points one item gives (0 = not food).
static func food_value(item_id: String, cfg: Dictionary) -> int:
	var food: Dictionary = cfg.get("food", {})

	if food.get("by_id", {}).has(item_id):
		return int(food["by_id"][item_id])

	for suffix in food.get("by_suffix", {}):
		if item_id.ends_with(str(suffix)):
			return int(food["by_suffix"][suffix])

	return 0


# Health points one item restores (0 = not medicine).
static func heal_value(item_id: String, cfg: Dictionary) -> int:
	return int(cfg.get("heal", {}).get(item_id, 0))


# Millilitres one drink item gives (0 = not a drink).
static func drink_value(item_id: String, cfg: Dictionary) -> int:
	var drink: Dictionary = cfg.get("drink", {})

	if drink.get("by_id", {}).has(item_id):
		return int(drink["by_id"][item_id])

	for suffix in drink.get("by_suffix", {}):
		if item_id.ends_with(str(suffix)):
			return int(drink["by_suffix"][suffix])

	return 0


# What an energy supplement gives: {energy} (at once, only when its food group slot is new: server_items _use_energy_aid), or {} when it is not one.
static func energy_aid(item_id: String, cfg: Dictionary) -> Dictionary:
	return cfg.get("energy_aids", {}).get(item_id, {})


# What a medicine does: {cure_h} (game hours of sickness it takes away), or {} when it is not one.
static func medicine(item_id: String, cfg: Dictionary) -> Dictionary:
	return cfg.get("medicines", {}).get(item_id, {})


# Does this item set a hurt leg (vitals.json limp "cure_items": the splint)? The server ends the limp in _eat.
static func limp_cure(item_id: String, cfg: Dictionary) -> bool:
	return (cfg.get("limp", {}).get("cure_items", []) as Array).has(item_id)


static func edible(item_id: String, cfg: Dictionary) -> bool:
	return not medicine(item_id, cfg).is_empty() or food_value(item_id, cfg) > 0 or heal_value(item_id, cfg) > 0 or drink_value(item_id, cfg) > 0 or not energy_aid(item_id, cfg).is_empty() or limp_cure(item_id, cfg)   # QA #212: without the limp cure the client never sent Use for a splint
