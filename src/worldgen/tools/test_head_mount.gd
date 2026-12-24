extends SceneTree

# Hunting trophies (TODO G10 slice 3, trophies.json heads): the last knife blow on a trophy species' carcass gives one Trophy head carrying the
# animal, its hunter, the kill day, a named beast's name and its real weight ("g"); a trap's catch has no hunter; a carcass keeps all of it over a
# save and load; a mine guardian's name never goes on a head; a head too heavy for the pack lies at the carcass for good; the Head mount takes
# a head (not a stick), only its owner's side puts or takes, its open line names the animal and the hunter; comfort only when full; the row
# extras and sync signature follow the head.
#   godot --headless --path . --script res://src/worldgen/tools/test_head_mount.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const InventoryScript := preload("res://src/shared/inventory.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const CarryRules := preload("res://src/shared/carry_rules.gd")
const PieceLook := preload("res://src/client/piece_look.gd")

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
	it.game_seconds = func(): return 12.5 * 86400.0
	it.ground_height = func(_x, _z): return 10.0
	it.maker_name = func(p): return "Ann" if p == 1 else ("Bo" if p == 2 else "")
	it.setup(ItemTableScript.load_default(), dir)
	it.admin_mode_on = func(_p): return false
	it.peer_connected_hello(1, "head-mount-key-01")
	it.peer_connected_hello(2, "head-mount-key-02")
	it.report_position(1, HERE + Vector3(0.0, 0.0, 1.0))
	it.report_position(2, HERE + Vector3(0.8, 0.0, 1.0))
	it.vitals_of(1)["weight"] = 5000.0
	it.vitals_of(2)["weight"] = 5000.0
	return it


# Every knife blow until the carcass is gone, by `peer` (as test_hunting_loop cut).
func cut(peer: int, id: int) -> void:
	var inv = items.inventory_of(peer)

	if inv.numbers.find(num("stone_knife")) < 0:
		items.give(peer, num("stone_knife"), 1)

	items.report_position(peer, items._items[id]["pos"] + Vector3(0.5, 0.0, 0.0))

	for n in 40:
		if not items._items.has(id):
			break

		items._last_process.clear()
		items._process_carcass(peer, inv, id, inv.numbers.find(num("stone_knife")))


func head_of(peer: int) -> Dictionary:
	var inv = items.inventory_of(peer)
	var slot: int = inv.numbers.find(num("trophy_head"))
	return inv.inst_of(slot) if slot >= 0 else {}


func _triangles(node: Node) -> int:
	var total: int = 0

	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		total += floori(float((node as MeshInstance3D).mesh.get_faces().size()) / 3.0)

	for child in node.get_children():
		total += _triangles(child)

	return total


func mount_at(pos: Vector3, owner: String) -> int:
	var id: int = items._next_id
	items._next_id += 1
	items._items[id] = {"number": num("head_mount"), "count": 1, "pos": pos, "left": 1.0e9, "struct": {"kind": "head_mount", "yaw": 0.0, "owner": owner, "uid": items._next_uid}}
	items._chests[items._next_uid] = items._new_store("head_mount")
	items._next_uid += 1
	items._grid_add(id, items._items[id])
	return id


func held(id: int) -> int:
	var b = items._chests[int(items._items[id]["struct"]["uid"])]
	var n: int = 0

	for a in b.slot_count:
		n += int(b.counts[a]) if b.numbers[a] != 0 else 0

	return n


func _init() -> void:
	var dir: String = "user://test_head_mount"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	items = make_server(dir)
	check(num("trophy_head") > 0 and num("head_mount") > 0 and bool(items._structures["head_mount"].get("trophy", false)), "1a. the Trophy head and the Head mount exist; the mount is a trophy store")

	# 1. Ann's deer: worked to the end, one head with the animal, her name, the kill day and 6 kg.
	var deer: int = items.make_carcass("deer", HERE + Vector3(3.0, 0.0, 0.0), 1, {})
	cut(1, deer)
	var head: Dictionary = head_of(1)
	check(items.inventory_of(1).count_of(num("trophy_head")) == 1 and head.get("trophy", []) == ["deer", "Ann", "", 12] and int(head.get("g", 0)) == 6000, "1b. a deer worked to the end gives one head: deer, Ann, day 12, 6,000 g (%s)" % str(head))
	check(said.has("You keep the deer's head."), "1c. the last cut says so")
	check(InventoryScript.trophy_words(head) == "A deer. Taken by Ann on day 12", "1d. the head's words: %s" % InventoryScript.trophy_words(head))

	# 2. A catch nobody killed (a trap's, hunter -1): a head with no hunter; a rabbit gives none.
	var trapped: int = items.make_carcass("wolf", HERE + Vector3(-3.0, 0.0, 0.0), -1, {})
	cut(2, trapped)
	check(InventoryScript.trophy_words(head_of(2)) == "A wolf", "2a. a wolf nobody killed: 'A wolf' (%s)" % str(head_of(2)))
	var rabbit: int = items.make_carcass("rabbit", HERE + Vector3(-2.0, 0.0, 2.0), 2, {})
	var before_heads: int = items.inventory_of(2).count_of(num("trophy_head"))
	cut(2, rabbit)
	check(items.inventory_of(2).count_of(num("trophy_head")) == before_heads, "2b. a rabbit gives no head")

	# 3. A named beast keeps its name, hunter and day over a save and load; a mine guardian's name is not kept.
	var named: int = items.make_carcass("bear", HERE + Vector3(4.0, 0.0, 4.0), 1, {"named": "Ironhide"})
	var guard: int = items.make_carcass("bear", HERE + Vector3(-4.0, 0.0, 4.0), 1, {"named": "mine_guard:abc"})
	check(str(items._items[named]["struct"].get("named", "")) == "Ironhide" and not items._items[guard]["struct"].has("named"), "3a. a player's named kill keeps its name; a mine guardian's does not")
	items._dirty = true
	items.save()
	var again = make_server(dir)
	var kept: Dictionary = {}

	for id in again._items:
		var st: Dictionary = again._items[id].get("struct", {})

		if str(st.get("kind", "")) == "carcass" and str(st.get("species", "")) == "bear" and str(st.get("named", "")) != "":
			kept = st

	check(str(kept.get("named", "")) == "Ironhide" and str(kept.get("by", "")) == "Ann" and int(kept.get("day", -1)) == 12, "3b. after a save and load the bear carcass keeps Ironhide, Ann and day 12 (%s)" % str(kept))
	cut(1, named)
	var bear_head: Dictionary = {}
	var inv1 = items.inventory_of(1)

	for s in inv1.slot_count:
		if inv1.numbers[s] == num("trophy_head") and str(inv1.inst_of(s).get("trophy", ["", "", ""])[2]) == "Ironhide":
			bear_head = inv1.inst_of(s)

	check(InventoryScript.trophy_words(bear_head) == "Ironhide the bear. Taken by Ann on day 12" and int(bear_head.get("g", 0)) == 12000, "3c. Ironhide's head: %s" % InventoryScript.trophy_words(bear_head))

	# 3b. Too heavy: a moose head on a loaded back lies at the carcass for good.
	items.vitals_of(2)["weight"] = 30.0   # a light body: about 21 kg to carry, under the moose head's 25
	var moose: int = items.make_carcass("moose", HERE + Vector3(6.0, 0.0, -3.0), 2, {})
	var moose_at: Vector3 = items._items[moose]["pos"]
	cut(2, moose)
	var lying: int = -1

	for id in items._items:
		if int(items._items[id]["number"]) == num("trophy_head") and not items._items[id].has("struct"):
			lying = int(id)

	check(lying >= 0 and float(items._items[lying].get("left", 0.0)) >= 1.0e9 and (items._items[lying]["pos"] as Vector3).distance_to(moose_at) < 2.0, "3d. a moose head too heavy to carry lies by the carcass and never despawns")

	# 4. The Head mount: a head goes on, a stick does not; a stranger cannot put or take.
	items.vitals_of(2)["weight"] = 5000.0
	items.report_position(1, HERE + Vector3(0.0, 0.0, 1.0))
	items.report_position(2, HERE + Vector3(0.8, 0.0, 1.0))
	var board: int = mount_at(HERE + Vector3(0.6, 0.0, 0.0), "head-mount-key-01")
	items.give(1, num("stick"), 1)
	items.action(1, Net.ACT_CHEST_OPEN, board, 0, 0, Vector3.ZERO)
	items.action(1, Net.ACT_CHEST_PUT, inv1.numbers.find(num("stick")), board, 1, Vector3.ZERO)
	check(held(board) == 0, "4a. a stick is refused")
	items.action(2, Net.ACT_CHEST_OPEN, board, 0, 0, Vector3.ZERO)
	items.action(2, Net.ACT_CHEST_PUT, items.inventory_of(2).numbers.find(num("trophy_head")), board, 1, Vector3.ZERO)
	check(held(board) == 0, "4b. a stranger cannot hang a head on Ann's board")
	var slot: int = -1

	for s in inv1.slot_count:
		if inv1.numbers[s] == num("trophy_head") and str(inv1.inst_of(s).get("trophy", ["", "", ""])[2]) == "Ironhide":
			slot = s

	items.action(1, Net.ACT_CHEST_OPEN, board, 0, 0, Vector3.ZERO)
	items.action(1, Net.ACT_CHEST_PUT, slot, board, 1, Vector3.ZERO)
	check(held(board) == 1, "4c. Ann hangs Ironhide's head")

	# 5. The open line; 6. comfort; 7. row extras and signature.
	said.clear()
	items.action(2, Net.ACT_CHEST_OPEN, board, 0, 0, Vector3.ZERO)
	check(said.has("Ironhide the bear. Taken by Ann on day 12."), "5a. a visitor reads who took it (%s)" % str(said))
	var extra: Dictionary = items._struct_extra(items._items[board])
	check(str(extra.get("sp", "")) == "bear" and bool(extra.get("named", false)), "7a. the row extras carry the bear and the named flag (%s)" % str(extra))
	var sig_full: int = int(items._sync_record(board, items._items[board])[1])
	items.cover_at = func(_p): return 1.0
	items.report_position(1, HERE + Vector3(0.0, 0.0, 1.0))
	check((items.comfort_at(1, true)["items"] as Array).any(func(row): return str(row[0]) == "head_mount"), "6a. a full Head mount counts for comfort")
	items.action(2, Net.ACT_CHEST_TAKE, 0, board, 1, Vector3.ZERO)
	check(held(board) == 1, "4d. a stranger cannot take it down")
	items.action(1, Net.ACT_CHEST_OPEN, board, 0, 0, Vector3.ZERO)
	var b = items._chests[int(items._items[board]["struct"]["uid"])]
	items.action(1, Net.ACT_CHEST_TAKE, b.numbers.find(num("trophy_head")), board, 1, Vector3.ZERO)
	check(held(board) == 0 and not (items.comfort_at(1, true)["items"] as Array).any(func(row): return str(row[0]) == "head_mount"), "6b. taken down by Ann: no comfort from the bare board")
	check(int(items._sync_record(board, items._items[board])[1]) != sig_full, "7b. the row is sent again when the head comes off")

	# 8. A weighed head in a bag counts its grams; every head look stays under the 300-triangle cap with its board.
	var bag_row: Dictionary = {"bag": [[num("trophy_head"), 1, 0, 0, {"g": 25000}]]}
	check(absf(CarryRules.bag_kg(bag_row, items.table, items._carry_cfg) - 25.0) < 0.01, "8a. a 25 kg head in a bag weighs 25 kg (%.2f)" % CarryRules.bag_kg(bag_row, items.table, items._carry_cfg))

	for sp in ["deer", "moose", "boar", "bear", "wolf", "lynx"]:
		var look: Node3D = PieceLook.head_mount()
		PieceLook.show_head(look, sp, true)
		var tris: int = _triangles(look)
		check(tris <= 300, "8b. the %s head on its board: %d triangles" % [sp, tris])
		look.free()

	print("head mount: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)
