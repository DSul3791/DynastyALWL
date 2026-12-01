extends SceneTree

# A refused or partial item move says why instead of doing nothing (fix-what-doesn't-work pass, 22 Nov 2026): a take from a chest past the carry
# limit, a gain dropped at the feet because it is too heavy, a split with no free slot, a full chest.
#   godot --headless --path . --script res://src/worldgen/tools/test_refusal_says.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const InventoryScript := preload("res://src/shared/inventory.gd")

var failures: int = 0
var said: Array = []


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func last() -> String:
	return str(said[said.size() - 1]) if not said.is_empty() else ""


func _init() -> void:
	var dir: String = "user://test_refusal_says"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, text): said.append(str(text))
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "refusal-key-0001")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	var stone: int = items.table.number_of("stone")
	var inv = items.inventory_of(1)

	# A gain past the carry limit lands at the feet, and the player is told.
	said.clear()
	var kept: int = items.give(1, stone, 5000)
	check(kept < 5000 and last().contains("dropped at your feet"), "too heavy to carry: the rest is dropped and said (%d kept, \"%s\")" % [kept, last()])

	# Taking from a chest at the carry limit: weight never refuses a take (R-ITEM-PICKUP-WEIGHT), it all comes out and nothing is said about weight.
	var chest = InventoryScript.new(items.table)
	chest.add(stone, 20)
	said.clear()
	var took: int = items._box_take(1, inv, chest, 0, 20)
	check(took == 20 and chest.count_of(stone) == 0 and not said.any(func(t): return str(t).contains("Too heavy")), "a take past the limit is not refused (%d, %s)" % [took, str(said)])

	# A split with no free slot (the pack at its most slots, all full) says so.
	inv.remove(stone, inv.count_of(stone))
	var stick: int = items.table.number_of("stick")

	inv._resize(InventoryScript.MAX_SLOTS)

	for i in inv.slot_count:
		inv.numbers[i] = stick
		inv.counts[i] = 2

	said.clear()
	items._split(inv, 0, 1, 1)
	check(inv.counts[0] == 2 and last().contains("no free slot"), "a split in a full pack is refused and said (\"%s\")" % last())

	# Refusals that were only the refusal sound now say why, once in a while however often the request comes (hands-on screens, 23 Nov 2026).
	var cues: Array = []
	items.send_reject = func(_p, reason): cues.append(int(reason))
	said.clear()
	items._reject_far(1)
	items._reject_far(1)
	items._reject_tool(1, "a shovel")
	check(cues == [0, 0, 1] and said == ["Too far away: step closer.", "That needs a shovel in your hand."], "a far or tool refusal says why once, the sound every time (said %s, sounds %s)" % [str(said), str(cues)])
	items._refusal_said[1]["Too far away: step closer."] -= items.HANDS_FULL_SAY_GAP_MS
	items._reject_far(1)
	check(said.size() == 3 and said[2] == "Too far away: step closer.", "after the gap it is said again")
	var src_lines: PackedStringArray = FileAccess.get_file_as_string("res://src/stream/server_items.gd").split("\n")
	var bare: int = 0

	for i in src_lines.size():
		if src_lines[i].strip_edges() in ["_reject(peer, 0)", "_reject(peer, 1)"] and not "\n".join(src_lines.slice(maxi(i - 5, 0), i)).contains("_say"):
			bare += 1

	check(bare == 0, "no out-of-reach or wrong-tool refusal is the sound alone (%d found)" % bare)
	var src: String = FileAccess.get_file_as_string("res://src/stream/server_items.gd")
	check(src.contains('_say(peer, "Nothing goes back in here: you can only take from it.")'), "a put into remains or a carcass says why")

	print("test_refusal_says: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
