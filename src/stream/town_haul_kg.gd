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
			cap_kg = float(bc.get("cart_kg", 120.0))   # the Handcart holds 120 kg (structures.json max_kg)
		_:
			cap_kg = float(bc.get("hand_kg", 42.0))   # one builder's load: the one who takes it carries it (review #3143, NPC same rules)

	var units: int = maxi(floori(cap_kg / kg_each), 1)
	return maxi(mini(need * mini(maxi(sites, 1), int(bc.get("sites_most", 20))), units), 1)


# The fetch walk (ServerTown._build_step): {"item", "n", "at"}. By hand with by_kg on, every builder of the order at the site walks and
# carries his own load (hand_kg each, NPC same rules): n is one load for each of them ("hands"), at most what the sites need; "per" is one
# load and "s" the time they set off (Lane A 37bcd57a pace: one load for a crew of 4 made the hall's walks the bottleneck).
static func go(town, job: Dictionary, mode: String, item: String, need: int, sites: int, carry: int, at: Vector3) -> Dictionary:
	var per: int = fetch_n(town, job, mode, item, need, sites, carry)
	var out: Dictionary = {"item": item, "n": per, "at": [at.x, at.y, at.z]}

	if mode != "carry" or not _by_kg(town, item):
		return out

	var hands: int = maxi(_here(town, job), 1)
	var bc: Dictionary = town.cfg.get("store_master", {}).get("by_kg", {})
	out["n"] = maxi(mini(per * hands, need * mini(maxi(sites, 1), int(bc.get("sites_most", 20)))), 1)
	out["per"] = per
	out["hands"] = hands
	out["s"] = town._now()
	return out


# Units to take at the pile now: one load for each builder who stands there; -1 while some of the crew that set off is still on the way
# (at most by_kg.wait_h game hours, then those who came take theirs). A walk from before (no "hands"): its n.
static func take_n(town, job: Dictionary, go_rec: Dictionary) -> int:
	if not go_rec.has("hands"):
		return int(go_rec["n"])

	var here: int = _here(town, job)
	var wait_s: float = float(town.cfg.get("store_master", {}).get("by_kg", {}).get("wait_h", 0.5)) * 3600.0

	if here < int(go_rec["hands"]) and town._now() - float(go_rec.get("s", 0.0)) < wait_s:
		return -1

	return mini(int(go_rec["n"]), int(go_rec.get("per", go_rec["n"])) * maxi(here, 1))


static func _by_kg(town, item: String) -> bool:
	return bool(town.cfg.get("store_master", {}).get("by_kg", {}).get("on", false)) and item != "log" and not item.begins_with("log_")


# The order's builders at its work spot now (ServerTown._at_work), not lying down.
static func _here(town, job: Dictionary) -> int:
	var n: int = 0

	for id in job.get("workers", []):
		var rec: Dictionary = town.staff.get(str(id), {})

		if not rec.is_empty() and not bool(rec.get("lie_down", false)) and town._at_work(rec, job):
			n += 1

	return n

