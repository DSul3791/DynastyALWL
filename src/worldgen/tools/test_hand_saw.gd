extends SceneTree

# The early sawyer (Dave 26 Dec 2026: "npcs with saws should be making planks and boards like crazy by day 3"; NPC_NEEDS_PLAN 3.13;
# src/stream/hand_saw.gd): hired once the yard holds softwood logs, before the sawmill; saws one softwood log at the yard bench in
# steps_a_log / saw_speed steps (Planks by hand: 6 lumber, one saw use); lays the lumber on the yard's goods end; no saw, no lumber;
# moves to the mill when it stands.
#   godot --headless --path . --script res://src/worldgen/tools/test_hand_saw.gd

const TownScript := preload("res://src/stream/server_town.gd")
const HandSaw := preload("res://src/stream/hand_saw.gd")
const DIR := "user://test_hand_saw"

var failures: int = 0


class FakeTable:
	func is_softwood_log(n: int) -> bool:
		return n == 112   # log_spruce

	func entry(id: String) -> Dictionary:
		return {"saw_speed": 0.5} if id == "copper_saw" else {"saw_speed": 1.0}


class FakeItems:
	var table: FakeTable = FakeTable.new()
	var piles: Dictionary = {11: 2, 12: 5}   # pile id -> logs: 11 spruce, 12 oak
	var goods: Dictionary = {}

	func crew_pile_count(id: int, _town: String) -> int:
		return int(piles.get(id, 0))

	func crew_pile_take(id: int, _town: String, n: int) -> Array:
		var got: int = mini(int(piles.get(id, 0)), n)
		piles[id] = int(piles.get(id, 0)) - got
		return [id, got]

	func town_item_number(_item: String) -> int:
		return 900

	func crew_pile_goods(id: int, _at: Vector3, num: int, count: int, _town: String) -> int:
		goods[num] = int(goods.get(num, 0)) + count
		return id if id >= 0 else 77


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var town = TownScript.new()
	town.game_seconds = func(): return 200.0 * 86400.0 + 9.0 * 3600.0
	town.ground_height = func(_x, _z): return 10.0
	town.setup(DIR)
	var fake: FakeItems = FakeItems.new()
	town.items = fake
	var t: Dictionary = {"id": "hs", "staff": [], "jobs": [], "works": [], "log": [],
		"yard": {"x": 0.0, "z": 60.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0, "pile_order": ["100"], "piles": {"100": 12}}}
	check(not HandSaw.tick(town, t), "only oak in the yard: no sawyer yet (Planks by hand takes a softwood log)")
	t["yard"]["pile_order"] = ["100", "112"]
	t["yard"]["piles"]["112"] = 11
	check(HandSaw.tick(town, t), "softwood logs in the yard: Tom may hire the sawyer before the sawmill")
	var rec: Dictionary = HandSaw.give_saw(town, {"id": "hs_npc1", "role": "sawyer"})
	check((rec.get("tools", []) as Array).size() == 1 and str(rec["tools"][0]["id"]) == "copper_saw", "the sawyer brings his copper saw (%s)" % str(rec.get("tools", [])))
	town.staff[str(rec["id"])] = rec
	var job: Dictionary = HandSaw.saw_job(town, t)
	check(bool(job.get("by_hand", false)) and (job["at"] as Array).size() == 2, "the saw order stands at the yard bench (%s)" % str(job["at"]))
	job["workers"] = [str(rec["id"])]
	check(HandSaw.steps_a_log(town, "copper_saw") == 10 and HandSaw.steps_a_log(town, "hand_saw") == 5, "a copper saw takes twice the Iron saw's steps a log")
	HandSaw.saw_step(town, t, job)
	check(str(job.get("go", {}).get("kind", "")) == "112", "he walks to the spruce pile, not the oak (%s)" % str(job.get("go", {})))
	HandSaw.saw_step(town, t, job)   # at the pile: one log
	check(int(job.get("log", 0)) == 1 and int(fake.piles[11]) == 1, "one log off the spruce pile")
	var steps: int = 0

	while int(job.get("log", 0)) > 0 and steps < 20:
		HandSaw.saw_step(town, t, job)
		steps += 1

	check(steps == 10 and int(job.get("lumber", 0)) == 6 and float(rec["tools"][0]["uses"]) == 1199.0, "10 cuts with the copper saw: 6 lumber, one saw use (%d steps)" % steps)
	check(str(job.get("go", {}).get("to", "")) == "goods", "with lumber in hand he walks to the goods end")
	HandSaw.saw_step(town, t, job)
	check(int(fake.goods.get(900, 0)) == 6 and int(job.get("lumber", 0)) == 0 and int(t.get("lumber_sawn", 0)) == 6, "the lumber goes on the yard's goods pile")
	rec["tools"][0]["uses"] = 0.0
	job.erase("go")
	job["log"] = 1
	HandSaw.saw_step(town, t, job)
	check(int(job["log"]) == 1 and bool(job.get("no_saw", false)), "a worn-out saw: no cuts, he waits at the bench")
	t["works"] = ["sawmill"]
	t["sawmill"] = {"state": "built", "at": [300.0, 40.0]}
	t["jobs"] = [job]
	town.staff[str(rec["id"])]["role"] = "sawyer"
	t["staff"] = [str(rec["id"])]
	HandSaw.tick(town, t)
	check(not job.has("by_hand") and job["at"] == [300.0, 40.0], "the sawmill stands: the saw order moves there")
	print("test_hand_saw: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
