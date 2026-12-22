extends SceneTree

# Free time by traits, R0 (Dave 22 Dec 2026: "for now they just find empty seats at the in and sit down. in the future this will be
# controlled more by ai"; data/npcs/free_time.json, src/stream/town_free_time.gd): a sociable one goes to the inn and a shy, dutiful one to
# the fire; the pick holds for the block; two never share a seat; friends sit together and a shy one keeps to an empty table; a seat not
# refreshed comes free again.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_free_time.gd

const FreeTime := preload("res://src/stream/town_free_time.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeTown:
	extends RefCounted
	var staff: Dictionary = {}


func _person(town: FakeTown, id: String, traits: Dictionary) -> Dictionary:
	var rec: Dictionary = {"id": id, "town": "ta", "role": "worker", "slot": 0, "traits": traits}
	town.staff[id] = rec
	return rec


func _init() -> void:
	var town: FakeTown = FakeTown.new()
	var ft = FreeTime.new(town)
	var clock: Array = [1000]
	ft.now_ms = func() -> int: return int(clock[0])
	check(not ft.rules.is_empty() and ft.rules.get("places", {}).has("inn"), "the rules load (data/npcs/free_time.json)")

	var both: Array = ["inn", "fire"]
	var social: Dictionary = _person(town, "soc", {"sociability": 90, "generosity": 70, "civic_duty": 40, "compassion": 50})
	var shy: Dictionary = _person(town, "shy", {"sociability": 10, "generosity": 40, "civic_duty": 85, "compassion": 60})
	check(ft.pick(social, "3:dinner", both) == "inn", "a sociable, generous one spends dinner at the inn")
	check(ft.pick(shy, "3:dinner", both) == "fire", "a shy, dutiful one spends it by the town fire")
	check(ft.pick(social, "3:off", ["fire"]) == "fire", "no inn yet: the fire")
	var again: bool = true

	for n in 5:
		again = again and ft.pick(shy, "3:dinner", both) == "fire"

	check(again and FreeTime.new(town).pick(shy, "3:dinner", both) == "fire", "the same block always gives the same place, also after a restart")

	var avg_inn: int = 0

	for n in 40:
		if ft.pick(_person(town, "avg%d" % n, {"sociability": 50, "generosity": 50, "civic_duty": 50, "compassion": 50}), "4:dinner", both) == "inn":
			avg_inn += 1

	check(avg_inn >= 26 and avg_inn < 40, "average people mostly go to the inn, a few to the fire (%d of 40 at the inn)" % avg_inn)

	for n in 40:
		town.staff.erase("avg%d" % n)

	# Seats: 3 tables, 12 seats.
	var a: Dictionary = _person(town, "a", {"sociability": 80, "honesty": 60, "bravery": 70, "work_ethic": 60})
	var a_friend: Dictionary = _person(town, "af", {"sociability": 78, "honesty": 62, "bravery": 68, "work_ethic": 58})
	var stranger: Dictionary = _person(town, "st", {"sociability": 80, "honesty": 10, "bravery": 15, "work_ethic": 95})
	var loner: Dictionary = _person(town, "lo", {"sociability": 25, "honesty": 60, "bravery": 70, "work_ethic": 60})
	var sa: int = ft.inn_seat("ta", a, 12)
	check(sa == 0, "the first one in takes the first free seat (%d)" % sa)
	check(ft.inn_seat("ta", a, 12) == sa, "he keeps his seat while he refreshes it")
	var sf: int = ft.inn_seat("ta", a_friend, 12)
	check(sf >= 0 and sf != sa and sf >> 2 == sa >> 2, "a friend (close traits) sits at his table, in another seat (%d)" % sf)
	var ss: int = ft.inn_seat("ta", stranger, 12)
	check(ss >= 0 and ss >> 2 != sa >> 2, "a stranger (far traits) takes another table (%d)" % ss)
	var sl: int = ft.inn_seat("ta", loner, 12)
	check(sl >= 0 and sl >> 2 != sa >> 2 and sl >> 2 != ss >> 2, "a shy one keeps to an empty table (%d)" % sl)

	var ft2 = FreeTime.new(town)
	ft2.now_ms = func() -> int: return 1000
	var mate: Dictionary = _person(town, "mate", {"sociability": 50, "honesty": 60, "bravery": 60, "work_ethic": 60, "civic_duty": 60})
	var quiet: Dictionary = _person(town, "quiet", {"sociability": 25, "honesty": 50, "bravery": 50, "work_ethic": 50, "civic_duty": 50})
	var sm: int = ft2.inn_seat("ta", mate, 12)
	var sq: int = ft2.inn_seat("ta", quiet, 12)
	check(sm >= 0 and sq >= 0 and sq >> 2 != sm >> 2, "a shy one at the lowest hired sociability (25) does not join an ordinary colleague's table (%d, %d)" % [sm, sq])

	var taken: Dictionary = {}
	var unique: bool = true
	var full: int = 0

	for n in 12:
		var s: int = ft.inn_seat("ta", _person(town, "f%d" % n, {"sociability": 60}), 12)

		if s < 0:
			full += 1
		else:
			unique = unique and not taken.has(s) and s != sa and s != sf and s != ss and s != sl
			taken[s] = true

	check(unique and taken.size() == 8 and full == 4, "never two in one seat; when all 12 are taken the rest get none (-1) (%d seated, %d without)" % [taken.size(), full])
	check(ft.inn_seat("tb", a, 12) >= 0, "another town's seats are its own")

	clock[0] = 1000 + int(ft.rules.get("claim_ms", 10000)) + 1
	var back: int = ft.inn_seat("ta", _person(town, "late", {"sociability": 60}), 12)
	check(back >= 0, "a seat not refreshed for claim_ms comes free again (%d)" % back)
	ft.pick(a, "5:off", ["fire"])
	check(ft._seat_of.get("a", "") == "", "going to the fire gives up the inn seat")

	print("town free time: %d failures" % failures)
	quit(1 if failures > 0 else 0)
