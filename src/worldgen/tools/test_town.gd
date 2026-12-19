extends SceneTree

# Towns, first build (Dave 19 Dec 2026; src/stream/server_town.gd): a flag reserves its land, a second flag too near is refused, the hall
# must stand inside the circle, the hall hires the staff from data/npcs/town.json with saved traits that survive a reload, wages come
# out of the funds each dawn, staff nobody could pay are named, and staff are away off shift.
#   godot --headless --path . --script res://src/worldgen/tools/test_town.gd

const TownScript := preload("res://src/stream/server_town.gd")
const NpcsScript := preload("res://src/stream/server_npcs.gd")
const DIR := "user://test_town"
const DAY := 86400.0

var failures: int = 0
var clock: float = 0.0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _make() -> Array:
	var npcs = NpcsScript.new()
	npcs.setup("")
	var town = TownScript.new()
	town.game_seconds = func(): return clock
	town.ground_height = func(_x, _z): return 10.0
	town.npcs = npcs
	npcs.town_plan = func(npc): return town.plan(npc)
	town.setup(DIR)
	return [town, npcs]


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for f in ["town.json", "town.json.prev", "town.json.tmp"]:
		DirAccess.remove_absolute(DIR + "/" + f)

	clock = 100.0 * DAY + 9.0 * 3600.0   # day 100 (a work day: 100 % 7 = 2), 9 AM
	var made: Array = _make()
	var town = made[0]
	var npcs = made[1]

	check(town.admin_act("admin", Vector3(1000.0, 0.0, 1000.0)).begins_with("Town flag planted"), "first flag planted")
	check(town.towns.size() == 1, "one town")
	check(town.admin_act("admin", Vector3(3500.0, 0.0, 1000.0)).begins_with("No town flag"), "a flag whose land would overlap is refused")
	check(town.towns.size() == 1, "still one town")
	check(town.set_hall(town.towns[0], Vector3(1300.0, 0.0, 1000.0)).begins_with("The town hall must stand"), "hall outside the circle refused")
	var said: String = town.admin_act("admin", Vector3(1020.0, 0.0, 1010.0))
	check(said.contains("Tom") and said.contains("Pax"), "hall hires Tom and Pax: %s" % said)
	check(town.staff.size() == 5, "five staff hired (%d)" % town.staff.size())
	check(npcs.npcs.size() >= 5 and npcs.npcs.has("town_1_npc1"), "staff walk as NPCs")
	var tom: Dictionary = town.staff["town_1_npc1"]
	check((tom["traits"] as Dictionary).size() == 7, "seven traits stored")
	check(town.admin_act("admin", Vector3(1020.0, 0.0, 1010.0)).contains("staff"), "a third press reports the town")

	var funds: int = int(town.towns[0]["funds_copper"])
	clock += DAY   # next work day, 9 AM
	town.tick(1.0)
	check(int(town.towns[0]["funds_copper"]) == funds - 130, "a day's wages paid (%d -> %d)" % [funds, int(town.towns[0]["funds_copper"])])
	town.tick(1.0)
	check(int(town.towns[0]["funds_copper"]) == funds - 130, "paid once a day")
	check(town.paid_today("town_1_npc3"), "a worker is paid today")

	town.towns[0]["funds_copper"] = 50
	clock += DAY
	town.tick(1.0)
	check(town.paid_today("town_1_npc1") and not town.paid_today("town_1_npc5"), "funds ran out: the first staff are paid, the last are not")
	check(str(town.towns[0]["log"].back()[2]).contains("unpaid"), "the day's log names the unpaid")

	var npc: Dictionary = npcs.npcs["town_1_npc3"]
	check(not town.plan(npc).has("away"), "on shift: not away")
	clock = floor(clock / DAY) * DAY + 22.0 * 3600.0
	check(town.plan(npc).has("away"), "at night: away")

	town.save()
	var again: Array = _make()
	check(again[0].staff.size() == 5 and again[1].npcs.has("town_1_npc5"), "staff back after a reload")
	var kept: Dictionary = again[0].staff["town_1_npc1"]["traits"]

	for trait_id in tom["traits"]:
		check(int(kept.get(trait_id, -1)) == int(tom["traits"][trait_id]), "trait %s never rerolls" % trait_id)

	print("test_town: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
