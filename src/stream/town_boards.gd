extends RefCounted

# Hardwood boards (coordinator 28 Dec 2026: the hall's furniture needs 317 Hardwood boards; HARDWOOD_BOARDS.md in the project files). A player
# saws them from one hardwood log (the log_oak group: oak, beech, birch, maple, walnut, tropical hardwood): 4 boards by hand with a saw
# (recipes.json hardwood_board_by_hand, as Planks by hand) or 4 at a Sawmill (hardwood_board). Same rules (R-NPC-SAME-RULES): while the open
# build orders still need boards, the town's sawyer (by hand at his yard bench, or at the mill) carries a hardwood log from the yard's piles
# instead of a softwood one, saws it by that recipe and lays the boards on the yard's goods piles, where the builders take them. The workers
# no longer make boards at the site without a saw (town.json make_parts). Static funcs; `town` is the ServerTown node (hooks: server_town.gd
# _saw_step and _town_makes, hand_saw.gd saw_step).

# True when the town makes Hardwood boards: it has a sawyer or its sawmill stands.
static func makes(town, t: Dictionary, item: String) -> bool:
	return item == "hardwood_board" and ((t.get("works", []) as Array).has("sawmill") or town._role_count(t, "sawyer") > 0)


# Boards the open build orders still need for their current site (and a plan's next look_ahead sites), less what they hold and the yard's pile.
static func want(town, t: Dictionary) -> int:
	if town.items == null or not town.items.has_method("crew_site_needs"):
		return 0

	var n: int = 0

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) != "build" or str(job.get("state", "")) == "done" or not job.has("site"):
			continue

		var rows: Array = (town.items.crew_site_needs(int(job["site"])).get("needs", []) as Array).duplicate()

		for r in (job.get("sites", []) as Array).slice(0, int(town.cfg.get("works", {}).get(str(job.get("works", "")), {}).get("look_ahead", 20))):
			rows.append_array(town.items.crew_site_needs(int(r[0])).get("needs", []))

		for row in rows:
			if str(row[0]) == "hardwood_board":
				n += int(row[1])

		for store in ["stock", "spare", "load"]:
			n -= int(job.get(store, {}).get("hardwood_board", 0))

	return n - town._yard_count(t, "hardwood_board")


# The pile slot of the first yard pile of hardwood logs that holds a log, or -1.
static func _hardwood_pile(town, t: Dictionary) -> int:
	var y: Dictionary = t.get("yard", {})
	var order: Array = y.get("pile_order", [])

	if town.items == null or not ("table" in town.items) or town.items.table == null or not town.items.has_method("crew_pile_count") or not town.items.table.has_method("group_members"):
		return -1

	var group: PackedInt32Array = town.items.table.group_members(town.items.table.number_of("log_oak"))
	var oak: int = town.items.table.number_of("log_oak")

	for k in order.size():
		var kind: int = int(order[k])

		if (kind == oak or group.has(kind)) and int(town.items.crew_pile_count(int(y.get("piles", {}).get(order[k], -1)), str(t["id"]))) > 0:
			return k

	return -1


# The sawyer's next log pile: a hardwood log while the builds want boards (job.hardwood for the trip), one sawyer at a time. False: none wanted or none in the
# yard; the caller sends him to a softwood pile (HandSaw.go_pile).
static func go_pile(town, t: Dictionary, job: Dictionary) -> bool:
	job.erase("hardwood")

	for other in t.get("jobs", []):
		if other != job and str(other.get("kind", "")) == "saw" and bool(other.get("hardwood", false)) and str(other.get("state", "")) != "done":
			return false   # one sawyer saws boards at a time; the others keep sawing lumber for the walls (coordinator pick 28 Dec 2026, HALL_BOARD_RATE.md)

	var k: int = _hardwood_pile(town, t)   # the cheap look first

	if k < 0 or want(town, t) <= 0:
		return false

	var y: Dictionary = t["yard"]
	var p: Vector3 = town._pile_spot(y, k)
	job["go"] = {"to": "pile", "kind": str(y["pile_order"][k]), "at": [p.x, p.y, p.z]}
	job["hardwood"] = true
	town._dirty = true
	return true


# Hardwood logs sawn: the boards by the player's recipe (recipe: "hardwood_board" at the mill, "hardwood_board_by_hand" at the bench).
static func saw(town, t: Dictionary, logs: int, recipe: String) -> int:
	var gives: int = _gives(town, recipe) * logs
	t["boards_sawn"] = int(t.get("boards_sawn", 0)) + gives
	return gives


static var _gives_by: Dictionary = {}


# A recipe's yield (recipes.json gives), read once; 4 (the boards a hardwood log gives) when the file has no such recipe.
static func _gives(_town, recipe: String) -> int:
	if _gives_by.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/recipes.json"))
		_gives_by = {"": 0}

		if parsed is Dictionary:
			for id in (parsed as Dictionary).get("recipes", {}):
				var row: Variant = parsed["recipes"][id]
				_gives_by[str(id)] = int((row as Dictionary).get("gives", ["", 0])[1]) if row is Dictionary else 0

	return int(_gives_by.get(recipe, 4)) if int(_gives_by.get(recipe, 4)) > 0 else 4
