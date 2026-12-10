extends SceneTree

# Standing in a fire burns (Dave 8 Dec 2026, QA #93: "it should be like real fire"; server_items._fire_burn_tick): nothing for the first
# BURN_AFTER_S seconds, then health falls and the player is told; stepping out stops it; beside the fire nothing burns.
#   godot --headless --path . --script res://src/worldgen/tools/test_fire_burn.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const DIR := "user://test_fire_burn"
const AT := Vector3(2.0, 10.0, 0.0)

var failures: int = 0
var said: Array = []
var thought: Array = []


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	failures += 0 if ok else 1


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var f = ItemsScript.new()
	f.send_full = func(_p, _b): pass
	f.send_slots = func(_p, _b): pass
	f.send_world_items = func(_p, _a, _r): pass
	f.send_notice = func(_p, text): said.append(str(text))
	f.send_thought = func(_p, _id, _text, kind): thought.append(str(kind))
	f.setup(ItemTableScript.load_default(), DIR)
	f.ground_height = func(_x, _z): return 10.0
	f.peer_connected_hello(1, "fire-burn-key-01")
	f._characters[f._peer_key[1]]["grace_s"] = 0.0
	var fire: Dictionary = {"state": 1, "burn_left": 600.0, "wood": {"log": 0.0, "firewood": 0.0, "weak": 4.0}, "covered": false, "recheck": 0.0}
	f._items[900001] = {"number": f.table.number_of("campfire_kit"), "count": 1, "pos": AT, "left": 1.0e9, "fire": fire}
	var v: Dictionary = f.vitals_of(1)

	f.report_position(1, AT + Vector3(1.5, 0.0, 0.0))   # beside the fire, warming
	v["health"] = 80.0
	f._vitals_tick(5.0)
	check(float(v["health"]) >= 80.0 - 0.01, "beside the fire nothing burns (%.1f)" % float(v["health"]))

	f.report_position(1, AT + Vector3(0.3, 0.0, 0.0))   # in it
	f._vitals_tick(1.0)
	check(float(v["health"]) >= 80.0 - 0.01 and said.is_empty(), "the first seconds in the fire do no harm yet")
	f._vitals_tick(3.0)
	check(float(v["health"]) < 80.0 - 10.0, "after a couple of seconds in the fire, health falls fast (%.1f)" % float(v["health"]))
	check(said.any(func(t): return str(t).contains("burning")), "and the player is told they are burning (%s)" % str(said))

	check(thought.has("burn"), "the inner voice says it is hot (%s)" % str(thought))
	# One hit a second (Dave 10 Dec 2026, R-HUD-INNER-VOICE-HINTS): each hit big enough for the client's grunt and red flash (inventory_view.gd HURT_MIN 4).
	var h0: float = float(v["health"])
	f._vitals_tick(0.5)
	var h1: float = float(v["health"])
	f._vitals_tick(0.5)
	var drops: Array = [h0 - h1, h1 - float(v["health"])]
	check(drops.min() < 1.0 and drops.max() >= 4.0, "a whole hit a second, not a trickle (%s)" % str(drops))

	var after: float = float(v["health"])
	f.report_position(1, AT + Vector3(2.0, 0.0, 0.0))   # out
	f._vitals_tick(3.0)
	check(float(v["health"]) >= after - 0.01, "out of the fire the burning stops (%.1f, was %.1f)" % [float(v["health"]), after])

	print("test_fire_burn: %d failures" % failures)
	quit(1 if failures > 0 else 0)
