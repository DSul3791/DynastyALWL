extends RefCounted

# Where a part is made (R-NPC-SAME-RULES, Dave 23 Dec 2026: same rules for everything; NPC_SAME_RULES_AUDIT.md in the project files, 28 Dec
# section): a part the site workers make (ServerTown._build_make, town.json make_parts) whose player recipe needs a station is made only once
# the town has that station (town.json part_station: part -> station). "sawyer": only the town's sawyers make it (town_boards.gd), never the
# site. A part with no row is a hand recipe (mortar, twine, candles). Static funcs; `town` is the ServerTown node.

# The works that serve each station (structures.json "station"; log_workbench: a level 2 workbench, the Carpenter's bench; "fire" is a campfire: the town camp's fire).
const SERVES := {"workbench": ["workbench", "carpenter_bench"], "log_workbench": ["carpenter_bench"], "forge": ["blacksmith"], "brick_forge": ["blacksmithy"], "smelter": ["smelter", "improved_smelter"], "kiln": ["kiln"]}


# The station `item`'s player recipe needs, "" for none (town.json part_station).
static func station_of(town, item: String) -> String:
	return str(town.cfg.get("part_station", {}).get(item, ""))


# True when the town has the station `item` needs (or it needs none). "sawyer": false (the site never makes it).
static func ok(town, t: Dictionary, item: String) -> bool:
	var st: String = station_of(town, item)

	if st == "":
		return true

	if st == "fire":
		return str(t.get("camp", {}).get("state", "")) == "built"   # the camp fire (the kiln is no campfire: structures.json kiln has no "also"; review xp6pna)

	for w in SERVES.get(st, []):
		if (t.get("works", []) as Array).has(w):
			return true

	return false
