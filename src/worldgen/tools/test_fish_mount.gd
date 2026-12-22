extends SceneTree

# Fish mount (TODO G10 slice 2, structures.json "trophy"): a wall board that holds one fish. One fish goes in (max_units 1), nothing else; the server
# sends its fill (the look's Load fish); the fish never spoils, in a cellar too; it is no crafting stock and no Autoload store; it counts for comfort
# only while full; only its owner (and clan) takes the fish down; on open the server tells the fish's weight and the island record mark; a save and load keep the fish.
#   godot --headless --path . --script res://src/worldgen/tools/test_fish_mount.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const StoreRules := preload("res://src/shared/store_rules.gd")
const Net := preload("res://src/stream/terrain_net.gd")

const HERE := Vector3(0.0, 10.0, 0.0)

var failures: int = 0
var items
var said: Array = []


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1
		print("     the server said: ", str(said.slice(maxi(said.size() - 3, 0))) if not said.is_empty() else "nothing")


func num(id: String) -> int:
	return items.table.number_of(id)


func make_server(dir: String):
	var it = ItemsScript.new()
	it.send_full = func(_p, _b): pass
	it.send_slots = func(_p, _b): pass
	it.send_world_items = func(_p, _a, _r): pass
	it.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	it.send_reject = func(_p, _r): pass
	it.send_notice = func(_p, text): said.append(str(text))
	it.game_seconds = func(): return 100.0 * 86400.0
	it.ground_height = func(_x, _z): return 10.0
	it.setup(ItemTableScript.load_default(), dir)
	it.admin_mode_on = func(_p): return false
	it.peer_connected_hello(1, "fish-mount-key-01")
	it.report_position(1, HERE + Vector3(0.0, 0.0, 1.0))
	it.vitals_of(1)["weight"] = 5000.0
	return it


# A finished Fish mount at `pos`, as the hammer leaves one (struct with an owner and a store).
func mount_at(pos: Vector3) -> int:
	var id: int = items._next_id
	items._next_id += 1
	items._items[id] = {"number": num("fish_mount"), "count": 1, "pos": pos, "left": 1.0e9, "struct": {"kind": "fish_mount", "yaw": 0.0, "owner": "fish-mount-key-01", "uid": items._next_uid}}
	items._chests[items._next_uid] = items._new_store("fish_mount")
	items._next_uid += 1
	items._grid_add(id, items._items[id])
	return id


func box(id: int):
	return items._chests[int(items._items[id]["struct"]["uid"])]


func held(id: int) -> int:
	var b = box(id)
	var n: int = 0

	for a in b.slot_count:
		n += int(b.counts[a]) if b.numbers[a] != 0 else 0

	return n


func put(id: int, item: String) -> void:
	var inv = items.inventory_of(1)
	items.action(1, Net.ACT_CHEST_OPEN, id, 0, 0, Vector3.ZERO)
	items.action(1, Net.ACT_CHEST_PUT, inv.numbers.find(num(item)), id, 99, Vector3.ZERO)


func _init() -> void:
	var dir: String = "user://test_fish_mount"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	items = make_server(dir)
	var def: Dictionary = items._structures["fish_mount"]
	check(bool(def.get("snug", false)) and bool(def.get("trophy", false)) and int(def.get("max_units", 0)) == 1, "1a. the Fish mount is a snug trophy store for one")
	check(not StoreRules.autoloads(def), "1b. Autoload never empties into it")

	# 2. One fish in, nothing else.
	var id: int = mount_at(HERE + Vector3(0.6, 0.0, 0.0))
	items.give(1, num("pike"), 2, {"g": 2400})
	items.give(1, num("stick"), 1)
	put(id, "stick")
	check(held(id) == 0, "2a. a stick is refused")
	put(id, "pike")
	check(held(id) == 1 and items.inventory_of(1).count_of(num("pike")) == 1, "2b. of two pike, one goes on the board (%d held)" % held(id))
	check(items._store_fill(items._items[id]) == 1, "2c. the server sends it full (fill 1: the look shows the fish)")
	check(not items._is_storage(items._items[id]), "2d. its fish is no crafting stock, storage view or Stack to nearby")

	# 3. The open line: the weight, and the record mark.
	said.clear()
	items.action(1, Net.ACT_CHEST_OPEN, id, 0, 0, Vector3.ZERO)
	check(said.has("On the board: 2.40 kg pike."), "3a. on open it tells the fish and its weight (%s)" % str(said))
	items.trophies.fish_best["pike"] = [2400, "fish-mount-key-01", "Ann", 100]
	said.clear()
	items.action(1, Net.ACT_CHEST_OPEN, id, 0, 0, Vector3.ZERO)
	check(said.has("On the board: 2.40 kg pike, the island record."), "3b. the island record is marked (%s)" % str(said))

	# 4. Never spoils, in the open and in a cellar.
	var cellar: int = mount_at(HERE + Vector3(-0.6, -4.0, 0.0))   # 4 m under the ground: a cold store place, out of the comfort check's 3 m height
	items.give(1, num("pike"), 1, {"g": 900})
	items.report_position(1, HERE + Vector3(-0.6, -4.0, 1.0))
	put(cellar, "pike")
	items.report_position(1, HERE + Vector3(0.0, 0.0, 1.0))
	var age_before: Array = [box(id).wear[box(id).numbers.find(num("pike"))], box(cellar).wear[box(cellar).numbers.find(num("pike"))] if held(cellar) == 1 else -1]

	for s in 40:
		items._spoil_tick(3600.0)

	var age_after: Array = [box(id).wear[box(id).numbers.find(num("pike"))], box(cellar).wear[box(cellar).numbers.find(num("pike"))] if held(cellar) == 1 else -1]
	check(held(cellar) == 1 and age_after == age_before, "4a. after many game days both fish are as fresh as they went in (%s -> %s)" % [str(age_before), str(age_after)])

	# 5. Comfort only while full.
	items.cover_at = func(_p): return 1.0
	var kinds: Callable = func() -> Array: return (items.comfort_at(1, true)["items"] as Array).map(func(row): return str(row[0]))
	check(kinds.call().has("fish_mount"), "5a. a full mount counts for comfort")

	# 6. A save and load keep the fish; taken out, the mount is bare again.
	items.save()
	var again = make_server(dir)
	var kept: int = -1

	for other in again._items:
		if again._items[other].has("struct") and str(again._items[other]["struct"]["kind"]) == "fish_mount" and again._items[other]["pos"].is_equal_approx(HERE + Vector3(0.6, 0.0, 0.0)):
			var b = again._chests.get(int(again._items[other]["struct"]["uid"]))
			kept = int(b.inst_of(b.numbers.find(num("pike"))).get("g", 0)) if b != null and b.numbers.find(num("pike")) >= 0 else 0

	check(kept == 2400, "6a. after a save and load the mount still holds the 2.40 kg pike (%d g)" % kept)
	var slot: int = box(id).numbers.find(num("pike"))
	items.peer_connected_hello(2, "fish-mount-key-02")
	items.report_position(2, HERE + Vector3(0.6, 0.0, 1.0))
	items.action(2, Net.ACT_CHEST_OPEN, id, 0, 0, Vector3.ZERO)
	items.action(2, Net.ACT_CHEST_TAKE, slot, id, 1, Vector3.ZERO)
	check(held(id) == 1 and items.inventory_of(2).count_of(num("pike")) == 0 and said.has("That trophy is not yours to take down."), "6b. another player cannot take the fish down")
	var bare: int = mount_at(HERE + Vector3(0.6, 0.0, -0.8))
	items.give(2, num("pike"), 1, {"g": 700})
	items.action(2, Net.ACT_CHEST_OPEN, bare, 0, 0, Vector3.ZERO)
	items.action(2, Net.ACT_CHEST_PUT, items.inventory_of(2).numbers.find(num("pike")), bare, 1, Vector3.ZERO)
	check(held(bare) == 0 and items.inventory_of(2).count_of(num("pike")) == 1, "6b2. nor hang a fish on another player's board")
	items.action(1, Net.ACT_CHEST_OPEN, id, 0, 0, Vector3.ZERO)
	items.action(1, Net.ACT_CHEST_TAKE, slot, id, 1, Vector3.ZERO)
	check(held(id) == 0 and items._store_fill(items._items[id]) == 0, "6c. its owner takes it out: the mount is bare (fill 0)")
	check(not kinds.call().has("fish_mount"), "6d. an empty mount is no comfort")

	print("fish mount: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)
