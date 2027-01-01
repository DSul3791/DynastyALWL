extends SceneTree

# The reserve's rotation by real age (winter savings W4; src/stream/town_reserve.gd rotate): with the item server's crew_store_take_old, a
# crate's stacks past half their life (freshness 0.5 or less) go back to the larder, and the lot record is cut oldest first; a food that
# never spoils never rotates; past half the shelf by the clock, a fresh crate stays. Real spoilage.json; a fake town and item server.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_reserve_age.gd

const R := preload("res://src/stream/town_reserve.gd")
const DAY := 86400.0

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeTable:
	const IDS := {2: "potato", 3: "smoked_meat"}

	func number_of(id: String) -> int:
		for n in IDS:
			if IDS[n] == id:
				return n

		return 0


class FakeItems:
	var table := FakeTable.new()
	var stores: Dictionary = {}   # crate id -> {item: n}
	var old: Dictionary = {}   # crate id -> {item: n past half its life}
	var asked: Array = []

	func crew_store_count(id: int, item: String) -> int:
		return int(stores[id].get(item, 0)) if stores.has(id) else -1

	func crew_store_take_old(id: int, item: String, fresh: float) -> int:
		asked.append([id, item, fresh])
		var n: int = mini(int(old.get(id, {}).get(item, 0)), crew_store_count(id, item))
		stores[id][item] = crew_store_count(id, item) - n
		old[id] = {}
		return n


class FakeTown:
	var cfg: Dictionary = {"reserve": {}}
	var items := FakeItems.new()
	var clock: float = 200.0 * DAY
	@warning_ignore("unused_private_class_variable")
	var _dirty: bool = false

	func _now() -> float:
		return clock

	func _yard_goods(t: Dictionary, kind: String, n: int) -> void:
		var item: String = str(FakeTable.IDS.get(int(kind), kind))
		t["yard"][item] = int(t["yard"].get(item, 0)) + n


func _init() -> void:
	var town := FakeTown.new()
	town.items.stores = {12: {"potato": 300}, 13: {"smoked_meat": 37}}
	var t: Dictionary = {"id": "t1", "yard": {}, "reserve": {"crates": {"potato": 12.0, "smoked_meat": 13.0},
		"lots": {"potato": [[0.0, 300]], "smoked_meat": [[10.0 * DAY, 20], [150.0 * DAY, 17]]}}}
	var moved: Array = []
	var back: Array = []

	# 1. Smoked meat lot 1 is 190 days old by the clock (half its 80-day life is 40), but the crate kept it fresh: nothing moves.
	check(R.rotate(town, t, moved, back) == 0 and int(town.items.stores[13]["smoked_meat"]) == 37 and moved.is_empty(), "past half by the clock, fresh in the crate: it stays")
	check(town.items.asked == [[13, "smoked_meat", 0.5]], "only the food that spoils is asked, at freshness 0.5 (%s)" % str(town.items.asked))
	check((t["reserve"]["lots"]["smoked_meat"] as Array).size() == 2 and int(t["reserve"]["lots"]["potato"][0][1]) == 300, "the lot records stay")

	# 2. 15 smoked meat past half their real life: to the larder; the record loses 15 from the oldest lot; held back.
	town.items.old = {13: {"smoked_meat": 15}}
	check(R.rotate(town, t, moved, back) == 15 and int(t["yard"]["smoked_meat"]) == 15 and int(town.items.stores[13]["smoked_meat"]) == 22, "15 old smoked meat to the larder")
	check(str(t["reserve"]["lots"]["smoked_meat"]) == str([[10.0 * DAY, 5], [150.0 * DAY, 17]]), "the oldest lot cut to 5 (%s)" % str(t["reserve"]["lots"]["smoked_meat"]))
	check(back == ["smoked_meat"] and float(t["reserve"]["back"]["smoked_meat"]) == town.clock and moved == ["15 smoked_meat from the reserve to the larder"], "held back and logged")

	# 3. 10 taken from the crate by hand: the record follows the crate (oldest first: lot 1 gone, lot 2 cut to 12).
	town.items.stores[13]["smoked_meat"] = 12
	R.rotate(town, t, moved, back)
	check(str(t["reserve"]["lots"]["smoked_meat"]) == str([[150.0 * DAY, 12]]), "the record follows the crate (%s)" % str(t["reserve"]["lots"]["smoked_meat"]))

	# 4. All gone: the record and the crate are freed.
	town.items.old = {13: {"smoked_meat": 12}}
	R.rotate(town, t, moved, back)
	check(not (t["reserve"]["lots"] as Dictionary).has("smoked_meat") and not (t["reserve"]["crates"] as Dictionary).has("smoked_meat") and int(t["yard"]["smoked_meat"]) == 27,
		"the last 12 to the larder; the lot record and the crate freed")

	print("FAILURES: %d" % failures)
	print("test_town_reserve_age: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
