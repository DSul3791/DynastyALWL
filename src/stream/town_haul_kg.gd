extends RefCounted
# A builders' trip by weight (coordinator 28 Dec 2026: the hall laid by day 7; HALL_BUILD_PACE.md in the project files). Before, a trip
# brought works.<w>.carry units of one good (20), whatever it weighed, for one crew: 20 copper nails (0.2 kg) or 20 lumber (60 kg, over a
# player's 52.5 kg limit). A wall (70 nails, 20 lumber) took 5 walks to the yard, 4 of them for nails; foundations and the ground-floor walls
# about 620 walks. NPC same rules (Dave 23 Dec 2026): each builder carries what a player carries, by weight. With store_master.by_kg on, a
# trip's units of a good are what the load holds by weight (weights.json, ServerItems.crew_item_kg):
# - by hand: hand_kg (a player's free carry, 80% of 52.5 kg), one builder's load (the one who takes it carries it; review #3143);
# - by handcart: cart_kg; by wagon: works.wagon.load_kg;
# for this site and the next sites_most sites of the order, as a cart did before. Logs keep the old count (carried on the shoulder, two at
# most). Static, no state of its own.

const StoreMaster := preload("res://src/stream/town_store_master.gd")


# One trip's units of `item` for an order: by weight with store_master.by_kg on, else StoreMaster.fetch_size as before.
static func fetch_n(town, _job: Dictionary, mode: String, item: String, need: int, sites: int, carry: int) -> int:
	var bc: Dictionary = town.cfg.get("store_master", {}).get("by_kg", {})

	if not bool(bc.get("on", false)) or item == "log" or item.begins_with("log_") or not town.items.has_method("crew_item_kg"):
		return StoreMaster.fetch_size(town, mode, need, sites, carry)

	var kg_each: float = maxf(float(town.items.crew_item_kg(item)), 0.001)
	var cap_kg: float

	match mode:
		"wagon":
			cap_kg = float(town.cfg.get("works", {}).get("wagon", {}).get("load_kg", 300.0))
		"cart":
			cap_kg = float(bc.get("cart_kg", 180.0))
		_:
			cap_kg = float(bc.get("hand_kg", 42.0))   # one builder's load: the one who takes it carries it (review #3143, NPC same rules)

	var units: int = maxi(floori(cap_kg / kg_each), 1)
	return maxi(mini(need * mini(maxi(sites, 1), int(bc.get("sites_most", 20))), units), 1)
