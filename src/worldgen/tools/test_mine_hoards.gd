extends SceneTree

# Old mine hoards (docs/TODO.md G5 slice 1; structures.json old_chest, server_items.gd _hoard_lay): an abandoned mine's cell laid out lays an
# old chest beside the far end's pickaxe, once; it holds copper and tin loot, and its copper goes to the first opener's purse; nothing goes in,
# nobody owns it, it is never taken down; refill_days after the first opening it fills again; it and its record survive a save and load.
#   godot --headless --path . --script res://src/worldgen/tools/test_mine_hoards.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const MineSites := preload("res://src/worldgen/runtime/mine_sites.gd")
const Net := preload("res://src/stream/terrain_net.gd")

var failures: int = 0
var game: Array = [100.0 * 86400.0]
var dir: String = "user://test_mine_hoards"
const PICK := Vector3(20.0, 10.0, 20.0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func make():
	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, _t): pass
	items.game_seconds = func(): return game[0]
	items.ground_height = func(_x, _z): return 10.0
	items.cave_floor = func(p: Vector3) -> float: return 10.0 if absf(p.z - PICK.z) < 0.9 else NAN   # an adit 1.8 m wide along x
	items.cave_scatter = func(cell: Vector2i, _m: float) -> PackedFloat32Array:
		return PackedFloat32Array([PICK.x, PICK.y, PICK.z, 2.0, float(MineSites.LEFTOVERS.find("copper_pickaxe"))]) if cell == Vector2i(0, 0) else PackedFloat32Array()
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "hoard-key-0001")
	items.report_position(1, PICK + Vector3(1.0, 0.0, 1.0))
	items._lay_out_cave_items(Vector2i(0, 0), 64.0, {})
	return items


func chests_of(items) -> Array:
	return items._items.keys().filter(func(id): return str(items._items[id].get("struct", {}).get("kind", "")) == "old_chest")


func count_in(items, box, item_id: String) -> int:
	var n: int = 0

	for s in box.slot_count:
		if box.numbers[s] == items.table.number_of(item_id):
			n += box.counts[s]

	return n


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = make()
	var ids: Array = chests_of(items)
	check(ids.size() == 1, "the mine's cell laid out: one old chest (%d)" % ids.size())

	if ids.is_empty():
		quit(1)
		return

	var id: int = int(ids[0])
	var it: Dictionary = items._items[id]
	var box = items._chests[int(it["struct"]["uid"])]
	check(is_equal_approx(absf(it["pos"].x - PICK.x), 1.2) and is_equal_approx(it["pos"].z, PICK.z), "it stands 1.2 m from the pickaxe along the adit, not in its wall (%s)" % str(it["pos"]))
	var ingots: int = count_in(items, box, "copper_ingot")
	check(ingots >= 1 and ingots <= 3 and count_in(items, box, "copper_ore") >= 4 and count_in(items, box, "iron_ingot") == 0, "copper and tin loot, no iron (%d copper ingots)" % ingots)
	items._lay_out_cave_items(Vector2i(0, 0), 64.0, {})
	check(chests_of(items).size() == 1, "laid out again: still one chest")

	# The first opening: its copper to the purse, nobody owns it; a second opening pays nothing.
	var inv = items.inventory_of(1)
	var start: int = items.coins_of(1)
	items._chest_action(1, inv, Net.ACT_CHEST_OPEN, id, 0, 0)
	var paid: int = items.coins_of(1) - start
	check(paid >= 40 and paid <= 120 and str(it["struct"].get("owner", "")) == "", "the first opening: %d copper to the purse; nobody owns the chest" % paid)
	start = items.coins_of(1)
	items._chest_action(1, inv, Net.ACT_CHEST_OPEN, id, 0, 0)
	check(items.coins_of(1) == start, "a second opening: no more copper")

	# Take one ingot; nothing goes in; it is never taken down.
	var slot: int = box.numbers.find(items.table.number_of("copper_ingot"))
	items._chest_action(1, inv, Net.ACT_CHEST_TAKE, slot, id, 1)
	check(count_in(items, box, "copper_ingot") == ingots - 1, "one copper ingot taken")
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("stick"), 0, 1, Vector3.ZERO)
	items._chest_action(1, inv, Net.ACT_CHEST_PUT, inv.numbers.find(items.table.number_of("stick")), id, 1)
	check(count_in(items, box, "stick") == 0, "a stick put in is refused")
	items._take_down(1, inv, id)
	check(items._items.has(id), "it is never taken down")

	# Refilled 7 game days after the first opening, not before.
	game[0] += 6.0 * 86400.0
	items._chest_action(1, inv, Net.ACT_CHEST_OPEN, id, 0, 0)
	check(count_in(items, box, "copper_ingot") == ingots - 1, "6 days on: not filled yet")
	game[0] += 1.5 * 86400.0
	start = items.coins_of(1)
	items._chest_action(1, inv, Net.ACT_CHEST_OPEN, id, 0, 0)
	check(count_in(items, box, "copper_ingot") >= 1 and items.coins_of(1) > start, "7.5 days on: filled again, and its copper paid (%d)" % (items.coins_of(1) - start))

	# Saved and loaded: one chest, its record, no second laid.
	items.save()
	var again = make()
	ids = chests_of(again)
	check(ids.size() == 1 and again._hoards.size() == 1 and int(again._hoards.values()[0].get("fills", 0)) == 2, "after a restart: one old chest, its record kept (%d chests)" % ids.size())
	check(not ids.is_empty() and again._hoards.has(str(again._items[int(ids[0])]["struct"]["uid"])), "its record is the saved chest's (by its uid)")

	print("test_mine_hoards: %s" % ("PASS" if failures == 0 else "%d FAILED" % failures))
	quit(1 if failures > 0 else 0)
