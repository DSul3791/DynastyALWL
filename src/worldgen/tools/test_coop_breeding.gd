extends SceneTree

# Breeding in chicken coops (Dave 4 Dec 2026, R-ANIMAL-COOP-BREEDING): "I think chicks are unlimited in coops. but they start to grow up so once
# they are adolescent they can be removed and moved to their own coop. they must have a sex like all birds. if adolescents are left in the coop
# when they age up all the adults in that coop stop laying eggs and start to suffer with one or two dying each day until they are back down to
# the correct number. they all also consume food" and "should take one week in game time for a chick to become an adolescent. then another week
# to adult." On the real items module and data: a hen or a male out of a trap; with a male, fertile eggs that hatch in the store; a chick
# grows to a young bird of its sex and a young bird to an adult in a game week each; chicks and young birds never count against the room and
# eat a share of an adult; one moved in keeps half its growing; grown birds over the room stop the laying and die one or two a game day.
#   godot --headless --path . --script res://src/worldgen/tools/test_coop_breeding.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const CarryRules := preload("res://src/shared/carry_rules.gd")
const DIR := "user://test_coop_breeding"
const KEY := "breed-key-00000001"

var passes: int = 0
var failures: int = 0
var clock: Array = [10.0 * 3600.0 + 50.0 * 86400.0]
var said: Array = []


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func make():
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, t): said.append(str(t))
	items.ground_height = func(_x, _z): return 10.0
	items.cover_at = func(_p): return 1.0
	items.game_seconds = func(): return clock[0]
	items.rain_now = func(): return 0.0
	items.setup(ItemTableScript.load_default(), DIR)
	items._fate_rng.seed = 55
	items.peer_connected_hello(1, KEY)
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	return items


# A built coop of `kind` at `at`, owned by the test player, with its store (as a finished blueprint leaves it).
func lay_coop(items, at: Vector3, kind: String) -> int:
	var id: int = items._next_id
	items._next_id += 1
	var entry: Dictionary = {"number": items.table.number_of(kind), "count": 1, "pos": at, "left": 1.0e9, "struct": {"kind": kind, "yaw": 0.0, "owner": KEY, "uid": items._next_uid}}
	items._chests[items._next_uid] = items._new_store(kind)
	items._next_uid += 1
	items._items[id] = entry
	items._grid_add(id, entry)
	return id


func box_of(items, id: int):
	return items._chests[int(items._items[id]["struct"]["uid"])]


func hours(coops, id: int, h: float) -> void:
	clock[0] += h * 3600.0
	coops.catch_up(id)

# Wheat by real weight (Dave 18 Dec 2026, R-FARM-GRAIN-LOOP: a grain is 45 mg): the grains that weigh `kg`.
func grain(items, kg: float) -> int:
	return ceili(kg / CarryRules.weight_of("wheat", items._carry_cfg))


func _init() -> void:
	var items = make()
	var coops = items.coops
	var n := func(key: String) -> int: return items.table.number_of(key)

	# The data: every bird has a sex (a hen and a male of each kind), a young bird of each sex and a chick; each is a live animal of its kind.
	for sp in ["chicken", "pheasant", "grouse"]:
		var b: Dictionary = coops.cfg["broods"][sp]

		for r in ["hen", "male", "chick", "young_hen", "young_male"]:
			check(n.call(str(b[r])) > 0 and str(items.table.entry(str(b[r])).get("live_of", "")) == sp, "%s %s is a live %s item" % [sp, r, sp])

		check((coops.pen("crude_chicken_coop")["takes"] as Array).has(str(b["male"])) and (coops.pen("crude_chicken_coop")["brood"] as Array).has(str(b["chick"])) and not (coops.pen("wooden_bird_cage")["brood"] as Array).has(str(b["chick"])), "a coop takes %s males, chicks and young birds; a cage takes no chicks" % sp)

	check(int(coops.cfg["grow_h"]) == 168, "a chick is a young bird after a game week, a young bird grown after another (Dave)")
	check(str(items.table.name_of(n.call("live_chicken"))) == "Live hen" and str(items.table.name_of(n.call("live_rooster"))) == "Live rooster", "the Live chicken is a Live hen now; the male is a Live rooster")

	# A wild bird out of a trap: a hen, or at male_share a male.
	coops.cfg["male_share"] = 1.0
	check(coops.wild_live("live_chicken") == "live_rooster" and coops.wild_live("live_pheasant") == "live_pheasant_cock" and coops.wild_live("live_rabbit") == "live_rabbit", "a trapped bird can be a male; a rabbit is a rabbit")
	coops.cfg["male_share"] = 0.0
	check(coops.wild_live("live_grouse") == "live_grouse", "or a hen")

	# Laying with a rooster: fertile eggs (all of them here); without one, none.
	var coop: int = lay_coop(items, Vector3(0.0, 10.0, 20.0), "crude_chicken_coop")
	var box = box_of(items, coop)
	var st: Dictionary = items._items[coop]["struct"]
	coops.cfg["lay"]["live_chicken"] = ["egg", 24.0]   # a sure egg each hour
	coops.cfg["fertile_share"] = 1.0
	box.add(n.call("live_chicken"), 2)
	box.add(n.call("wheat"), grain(items, 2.0))
	coops.catch_up(coop)
	hours(coops, coop, 1.0)
	check(box.count_of(n.call("egg")) == 2 and not st.has("fertile"), "two hens without a rooster lay two eggs, none fertile")
	box.add(n.call("live_rooster"), 1)
	hours(coops, coop, 1.0)
	check(box.count_of(n.call("egg")) == 4 and (st.get("fertile", {}).get("chicken", []) as Array).size() == 2, "with a rooster their eggs are fertile")
	check(coops._wanted(items._items[coop], coops.held(coop)).has(["live_rooster", false]), "the rooster walks about the coop with the hens, tame")
	box.add(n.call("live_grouse"), 1)
	check(coops._wanted(items._items[coop], coops.held(coop)).has(["live_grouse", false]), "a grouse put in the coop walks about it at once, like the hens (Dave 16 Dec 2026)")
	box.remove(n.call("live_grouse"), 1)

	# A fertile egg hatches after hatch_h hours when it is still in the store: a chick, its sex kept on the coop; the goal "Hatch a chick".
	coops.cfg["lay"]["live_chicken"] = ["egg", 0.0]
	box.remove(n.call("egg"), box.count_of(n.call("egg")) - 1)
	hours(coops, coop, 1.0)
	check((st.get("fertile", {}).get("chicken", []) as Array).size() == 1, "eggs taken out take their fertile ones first")
	st["fertile"]["chicken"] = [int(coops.cfg["hatch_h"]) - 1]
	hours(coops, coop, 1.0)
	check(box.count_of(n.call("chick")) == 1 and box.count_of(n.call("egg")) == 0 and (st["brood"]["chick"] as Array).size() == 1 and not st.has("fertile"), "after %d hours the egg is a chick" % int(coops.cfg["hatch_h"]))
	check(int(items._goal_state_of(1).get("goal_counts", {}).get(items._goal_count_key("coop_chick", ""), 0)) >= 1, "it counts for the goal \"Hatch a chick\"")

	# A chick grows into a young bird of its sex, a young bird into an adult (tame, no stranger to the coop) after grow_h fed hours each.
	st["brood"]["chick"] = [[int(coops.cfg["grow_h"]) - 1, true]]
	hours(coops, coop, 1.0)
	check(box.count_of(n.call("chick")) == 0 and box.count_of(n.call("young_rooster")) == 1 and (st["brood"]["young_rooster"] as Array) == [[0, true]], "a week on, the chick is a Young rooster")
	box.remove(n.call("young_rooster"), 1)
	box.add(n.call("young_hen"), 1)
	hours(coops, coop, 1.0)
	check(int(st["brood"]["young_hen"][0][0]) == int(float(coops.cfg["grow_h"]) * 0.5) + 1, "a young hen put in from outside keeps half its growing")
	st["brood"]["young_hen"] = [[int(coops.cfg["grow_h"]) - 1, false]]
	hours(coops, coop, 1.0)
	check(box.count_of(n.call("young_hen")) == 0 and box.count_of(n.call("live_chicken")) == 3 and not st.has("brood"), "a week on, the young hen is a laying hen")
	check(int(st["pen_seen"].get("live_chicken", 0)) == 3, "grown in the coop she is no stranger to it")

	# A restart keeps the brood's growing and the fertile eggs' waiting.
	box.add(n.call("young_rooster"), 1)
	box.add(n.call("egg"), 1)
	hours(coops, coop, 1.0)
	st["fertile"] = {"chicken": [5]}
	var grown_h: int = int(st["brood"]["young_rooster"][0][0])
	items._dirty = true
	items.save()
	items._finish_writer()
	var copy: Dictionary = items._save_copy(coop)
	var back: Variant = JSON.parse_string(str(copy["struct"].get("state_json", "")))
	check(typeof(back) == TYPE_DICTIONARY and int(back["brood"]["young_rooster"][0][0]) == grown_h and int(back["fertile"]["chicken"][0]) == 5, "a restart keeps the young bird's growing and the fertile egg's waiting")
	box.remove(n.call("young_rooster"), 1)
	box.remove(n.call("egg"), 1)
	st.erase("fertile")

	# Growing stops while there is nothing to eat.
	box.add(n.call("chick"), 1)
	hours(coops, coop, 1.0)
	box.remove(n.call("wheat"), box.count_of(n.call("wheat")))
	st["owed_kg"] = 0.0   # nothing left over from the last grain
	var before: int = int(st["brood"]["chick"][0][0])
	hours(coops, coop, 2.0)
	check(int(st["brood"]["chick"][0][0]) == before, "a hungry chick does not grow")
	box.add(n.call("wheat"), grain(items, 2.0))

	# Chicks and young birds never count against the room, and eat a share of an adult.
	var p: Dictionary = coops.pen("crude_chicken_coop")
	var other: int = lay_coop(items, Vector3(200.0, 10.0, 0.0), "crude_chicken_coop")
	box_of(items, other).add(n.call("live_chicken"), 1)
	var one_hen: float = coops._kg_hour(box_of(items, other), p, coops.held(other))
	box_of(items, other).remove(n.call("live_chicken"), 1)
	box_of(items, other).add(n.call("chick"), 4)
	check(absf(coops._kg_hour(box_of(items, other), p, {}) - one_hen) < 0.00001, "four chicks eat what one hen eats")
	box_of(items, other).remove(n.call("chick"), 4)
	box_of(items, other).add(n.call("young_hen"), 2)
	check(absf(coops._kg_hour(box_of(items, other), p, {}) - one_hen) < 0.00001, "two young birds eat what one hen eats")
	box.add(n.call("live_chicken"), 1)   # 4 hens and the rooster: the crude coop's 5
	box.add(n.call("chick"), 10)
	hours(coops, coop, 1.0)
	check(not st.has("crowd_h"), "a full coop with eleven chicks is not crowded")
	check(items.drop_in_world(n.call("chick"), 1, Vector3(2.0, 10.0, 21.0)) and box.count_of(n.call("chick")) == 12, "a chick set down by a full coop still goes in")

	# Grown birds over the room: no laying, the owner told at once; one or two die each game day until it is back at its room.
	box.remove(n.call("chick"), 12)
	coops.cfg["lay"]["live_chicken"] = ["egg", 24.0]
	box.add(n.call("live_chicken"), 2)   # 7 grown birds in a coop for 5
	var eggs: int = box.count_of(n.call("egg"))
	said.clear()
	hours(coops, coop, 1.0)
	check(int(st.get("crowd_h", 0)) == 1 and box.count_of(n.call("egg")) == eggs and said.any(func(t): return "has room for 5" in str(t)), "over its room they stop laying and the owner is told")
	hours(coops, coop, 23.0)
	var grown: int = box.count_of(n.call("live_chicken")) + box.count_of(n.call("live_rooster"))
	check(grown >= 5 and grown <= 6 and box.count_of(n.call("whole_chicken")) == 7 - grown, "a game day on one or two have died (%d left)" % grown)
	hours(coops, coop, 24.0)
	check(box.count_of(n.call("live_chicken")) + box.count_of(n.call("live_rooster")) == 5, "back at its room the dying stops")
	hours(coops, coop, 1.0)
	check(not st.has("crowd_h") and box.count_of(n.call("egg")) > eggs, "and they lay again")

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)
