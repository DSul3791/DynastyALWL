extends SceneTree

# A good reaching the store wakes only the blocked orders that wait on it (BuildOrder.wakes; GATE_3210 follow-up a; live 16460: the town hall
# "waits for 1 metal_window" was woken by every log haul and held its crew). The day's end still wakes every order.
#   godot --headless --path . --script res://src/worldgen/tools/test_build_wake.gd

const BuildOrder := preload("res://src/stream/build_order.gd")

var failures: int = 0


class FakeTable:
	extends RefCounted

	func number_of(id: String) -> int:
		return {"log": 1, "log_oak": 2, "metal_window": 3, "iron_ingot": 4, "nails": 5, "lumber": 6, "copper_ore": 7}.get(id, 0)

	func group_members(number: int) -> PackedInt32Array:
		return PackedInt32Array([2]) if number == 1 else PackedInt32Array()


class FakeItems:
	extends RefCounted
	var table := FakeTable.new()


class FakeTown:
	extends RefCounted
	var items := FakeItems.new()

	func _raw_needs(item: String, count: int, out: Dictionary, _depth: int = 0, _t: Dictionary = {}, _gate: bool = true) -> void:
		if item == "metal_window":   # a part the builders make: iron ingot and glass
			out["iron_ingot"] = int(out.get("iron_ingot", 0)) + count
			out["glass_pane"] = int(out.get("glass_pane", 0)) + count
		else:
			out[item] = int(out.get(item, 0)) + count


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var town := FakeTown.new()
	var hall: Dictionary = {"kind": "build", "blocked_day": 5, "blocked_on": ["metal_window"]}
	var shed: Dictionary = {"kind": "build", "blocked_day": 5, "blocked_on": ["log", "nails"]}
	var smith: Dictionary = {"kind": "smith", "blocked_day": 5, "needs": [["iron_ingot", 2]]}
	var old: Dictionary = {"kind": "build", "blocked_day": 5}
	check(not BuildOrder.wakes(town, hall, "log_oak") and not BuildOrder.wakes(town, hall, "nails"), "a log or nails reaching the yard does not wake the hall that waits for a metal window")
	check(BuildOrder.wakes(town, hall, "metal_window"), "the metal window wakes it")
	check(BuildOrder.wakes(town, shed, "log_oak") and BuildOrder.wakes(town, shed, "nails"), "an oak log wakes an order waiting for any log (a group member), nails wake it too")
	check(BuildOrder.wakes(town, smith, "iron_ingot") and BuildOrder.wakes(town, smith, "copper_ore") and BuildOrder.wakes(town, smith, "log_oak"), "a smith wakes for any arrival, as before (ore he smelts, logs for charcoal; review r9)")
	var saw: Dictionary = {"kind": "build", "blocked_day": 5, "blocked_on": ["lumber"]}
	check(BuildOrder.wakes(town, saw, "log_oak") and BuildOrder.wakes(town, saw, "log"), "a build waiting for lumber wakes for any log (the builders saw it)")
	var wall_roof: Dictionary = {"kind": "build"}
	wall_roof["wait_on"] = BuildOrder.wait_on(town, {}, wall_roof, [["lumber", 4]])   # the wall went to the waiting list
	wall_roof["blocked_on"] = BuildOrder.wait_on(town, {}, wall_roof, [["metal_window", 1]])   # then the window site blocked the order
	check(BuildOrder.wakes(town, wall_roof, "log_oak") and BuildOrder.wakes(town, wall_roof, "iron_ingot") and BuildOrder.wakes(town, wall_roof, "metal_window") and not BuildOrder.wakes(town, wall_roof, "nails"), "every waiting site's needs and a made part's inputs wake it (%s)" % str(wall_roof["blocked_on"]))
	check(BuildOrder.wakes(town, old, "log_oak") and BuildOrder.wakes(town, hall, ""), "an order with no list (an old save) and a wake for all still wake, as before")
	var src: String = FileAccess.get_file_as_string("res://src/stream/server_town.gd")
	check(src.contains("BuildOrder.wakes(self, job, item)") and src.contains("job[\"blocked_on\"] = BuildOrder.wait_on(self, t, job, need[\"needs\"])") and src.contains("job[\"wait_on\"] = BuildOrder.wait_on(self, t, job, need[\"needs\"])"), "ServerTown._wake_smith asks BuildOrder.wakes, and a waiting build records what it waits for")
	check(src.contains("if int(job.get(\"blocked_day\", -1)) >= _day(_now()):"), "a blocked_day holds only its own day: the next day every order tries again")
	print("test_build_wake: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)
