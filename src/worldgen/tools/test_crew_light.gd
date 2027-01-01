extends SceneTree

# A town household's Fireplace (winter savings W2; server_items crew_light_near, crew_light_left, crew_light_fuel; town_home_wood.gd): the
# real server_items with a placed fireplace finds it by its fuel, lights it with one firewood as a player's E, and reads the fuel left.
# Since 1 Jan 2027 (Dave: the fireplace acts exactly as a campfire) the firewood goes into its hearth fire's store and burns as a campfire's.
#   godot --headless --path . --script res://src/worldgen/tools/test_crew_light.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const InventoryScript := preload("res://src/shared/inventory.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var dir: String = "user://test_crew_light"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	var said: Array = []
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, t): said.append(t)
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	var at: Vector3 = Vector3(5.0, 10.0, -1.0)
	var id: int = items._next_id
	items._items[id] = {"number": 0, "count": 1, "pos": at, "left": 1.0e9, "struct": {"kind": "fireplace", "yaw": 0.0}}
	items._next_id += 1
	items._grid_add(id, items._items[id])
	var torch: int = items._next_id
	items._items[torch] = {"number": 0, "count": 1, "pos": at + Vector3(0.5, 0.0, 0.0), "left": 1.0e9, "struct": {"kind": "wall_torch", "yaw": 0.0}}
	items._next_id += 1
	items._grid_add(torch, items._items[torch])
	var site: int = items._next_id
	items._items[site] = {"number": 0, "count": 1, "pos": at + Vector3(-0.3, 0.0, 0.0), "left": 1.0e9, "struct": {"kind": "fireplace", "yaw": 0.0, "site": {"need": {}}}}
	items._next_id += 1
	items._grid_add(site, items._items[site])
	var burn: float = float((items._cooking.get("fuel", {}) as Dictionary).get("firewood", 0.0)) / ItemsScript.GAME_RATE   # a firewood on a campfire
	check(items.crew_light_near(at + Vector3(-0.3, 0.0, 0.0), 0.2, "firewood") == -1, "a fireplace still a blueprint site is no light")

	check(items.crew_light_near(at + Vector3(1.0, 0.0, 0.0), 1.5, "firewood") == id, "the fireplace is found by its fuel, firewood (not the torch beside it)")
	check(items.crew_light_near(at + Vector3(3.0, 0.0, 0.0), 1.5, "firewood") == -1, "none within reach: -1")
	check(items.crew_light_left(id) == 0.0, "unlit: no fuel left")
	check(items.crew_light_fuel(id, "tt") == 1 and bool(items._items[id]["struct"]["lit"]) and items.crew_light_left(id) > 0.0 and items.crew_light_left(id) <= burn + 0.01, "one firewood in: lit, %.0f s of light (a firewood %.0f s)" % [items.crew_light_left(id), burn])
	var one: float = items.crew_light_left(id)
	check(items.crew_light_fuel(id, "tt") == 1 and items.crew_light_left(id) > one + burn * 0.5, "a second one goes into the hearth store too (%.0f s)" % items.crew_light_left(id))
	check(items._crew_inv.count_of(items.table.number_of("firewood")) == 0, "no firewood stays in the crew's hand")
	check(said.is_empty(), "no player is told anything (%s)" % str(said))
	check(items.crew_light_fuel(-7, "tt") == -1 and items.crew_light_left(-7) == -1.0, "no such light: -1")

	# The reserve's rotation by real age (winter savings W4; crew_store_take_old): only stacks at or past half their shelf life come out.
	var crate: int = items._next_id
	var uid: int = 990001
	items._chests[uid] = InventoryScript.new(items.table)
	items._items[crate] = {"number": 0, "count": 1, "pos": at + Vector3(0.0, 0.0, 3.0), "left": 1.0e9, "struct": {"kind": "warehouse_crate", "yaw": 0.0, "uid": uid}}
	items._next_id += 1
	var box = items._chests[uid]
	var meat: int = items.table.number_of("raw_meat")
	var life: int = items.table.shelf_units(meat)
	box.numbers[0] = meat
	box.counts[0] = 3
	box.wear[0] = ceili(life / 2.0)   # at half life
	box.numbers[1] = meat
	box.counts[1] = 4
	box.wear[1] = ceili(life / 2.0) - 1   # just fresher than half
	var never: int = items.table.number_of("stone")
	box.numbers[2] = never
	box.counts[2] = 5
	check(life > 2 and items.crew_store_take_old(crate, "raw_meat", 0.5) == 3 and box.count_of(meat) == 4, "half life or older comes out of the crate (3 of 7, life %d units)" % life)
	check(items.crew_store_take_old(crate, "stone", 0.5) == 0 and box.count_of(never) == 5, "what never spoils never comes out")
	check(items.crew_store_take_old(-7, "raw_meat", 0.5) == 0, "no such store: 0")

	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
