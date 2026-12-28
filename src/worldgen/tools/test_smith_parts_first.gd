extends SceneTree

# The smith makes a part a building site waits for (the hall's nails) before a guard's weapon, when he has the metal for both
# (coordinator 28 Dec 2026, Lane A 6bcd5350: maces took the copper before the hall's nails). A stand-in town holds only what
# TownSmith._smith_work reads.
#   godot --headless --path . --script res://src/worldgen/tools/test_smith_parts_first.gd

const TownSmith := preload("res://src/stream/town_smith.gd")

var failures: int = 0


class FakeItems:
	func crew_recipe(item: String) -> Dictionary:
		return {"needs": [["copper_ingot", 1]], "gives": 1} if item == "copper_mace" else {}

	func crew_site_needs(_id: int) -> Dictionary:
		return {"needs": [["copper_nails", 10]]}


class FakeTown:
	var cfg: Dictionary = {"works": {"blacksmith": {"makes": ["copper_nails"], "weapon": "copper_mace"}}}
	var items := FakeItems.new()
	var staff: Dictionary = {}
	var yard: Dictionary = {"copper_ingot": 5}
	var made: Array = []

	func _tools_wanted(_t: Dictionary) -> Dictionary:
		return {}

	func _mend_step(_t: Dictionary, _job: Dictionary, _needs: Array) -> bool:
		return false

	func _weapon_wanted(_t: Dictionary) -> String:
		return "copper_mace"

	func _part_recipe(item: String) -> Dictionary:
		return {"needs": [["copper_ingot", 1]], "gives": 10} if item == "copper_nails" else {}

	func _yard_count(_t: Dictionary, item: String) -> int:
		return int(yard.get(item, 0))

	func _yard_take(_t: Dictionary, item: String, n: int) -> int:
		var got: int = mini(int(yard.get(item, 0)), n)
		yard[item] = int(yard.get(item, 0)) - got
		return got

	func _camp_has(_t: Dictionary, _item: String) -> int:
		return 0

	func _camp_take(_t: Dictionary, _item: String, _n: int) -> void:
		pass

	func _hand_gathered(_job: Dictionary, _item: String) -> bool:
		return false

	func _smith_out(_job: Dictionary, item: String, n: int) -> void:
		made.append([item, n])

	func _log(_t: Dictionary, _line: String) -> void:
		pass

	func _smelt_step(_t: Dictionary, _job: Dictionary, _needs: Array) -> bool:
		return false

	func _kiln_step(_t: Dictionary, _job: Dictionary) -> bool:
		return false


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var town := FakeTown.new()
	var t: Dictionary = {"id": "sp", "works": ["blacksmith"], "staff": [], "jobs": [{"id": "sp_town_hall", "kind": "build", "state": "open", "site": 7, "works": "town_hall"}]}
	var job: Dictionary = {"id": "sp_smith", "kind": "smith", "hold": {"copper_ingot": 5}}   # in his hands: no walk to the yard (_smith_craft sets smith_fetch for goods on the yard)
	TownSmith._smith_work(town, t, job)
	check(town.made == [["copper_nails", 10]] and not t.has("weapon_store"), "the hall's nails first, the guard's mace after (%s, %s)" % [str(town.made), str(t.get("weapon_store", []))])
	t["jobs"][0]["state"] = "done"
	TownSmith._smith_work(town, t, job)
	check((t.get("weapon_store", []) as Array) == ["copper_mace"], "no site waits for a part: the guard's mace (%s)" % str(t.get("weapon_store", [])))
	print("test_smith_parts_first: %d failures" % failures)
	quit(1 if failures > 0 else 0)
