extends SceneTree

# Old mine hoards (docs/TODO.md G5 slice 1; structures.json old_chest, server_items.gd _hoard_lay): an abandoned mine's cell laid out lays an
# old chest beside the far end's pickaxe, once; it holds copper and tin loot, and its copper goes to the first opener's purse; nothing goes in,
# nobody owns it, it is never taken down; refill_days after the first opening it fills again; it and its record survive a save and load.
# G5 slice 3: about one fill in five also holds an heirloom piece (old_chest.hoard.heirloom); a bear cave's old remains (cave scatter kind 3)
# are laid once at the den spot with one heirloom piece and a little copper, and never fill again.
#   godot --headless --path . --script res://src/worldgen/tools/test_mine_hoards.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const MineSites := preload("res://src/worldgen/runtime/mine_sites.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const HeirloomRules := preload("res://src/shared/heirloom_rules.gd")

var failures: int = 0
var game: Array = [100.0 * 86400.0]
var dir: String = "user://test_mine_hoards"
const PICK := Vector3(20.0, 10.0, 20.0)
const DEN := Vector3(40.0, 10.0, 40.0)   # a bear cave's den spot (cave scatter kind 3)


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
		return PackedFloat32Array([PICK.x, PICK.y, PICK.z, 2.0, float(MineSites.LEFTOVERS.find("copper_pickaxe")), DEN.x, DEN.y, DEN.z, 3.0, 0.0]) if cell == Vector2i(0, 0) else PackedFloat32Array()
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "hoard-key-0001")
	items.report_position(1, PICK + Vector3(1.0, 0.0, 1.0))
	items._lay_out_cave_items(Vector2i(0, 0), 64.0, {})
	return items


func chests_of(items, kind: String = "old_chest") -> Array:
	return items._items.keys().filter(func(id): return str(items._items[id].get("struct", {}).get("kind", "")) == kind)


# The heirloom pieces in a box: [item id, qual] for each slot whose instance carries a quality.
func heirlooms_in(items, box) -> Array:
	var out: Array = []

	for s in box.slot_count:
		if box.numbers[s] != 0 and box.inst_of(s).has("qual"):
			out.append([items.table.id_of(box.numbers[s]), int(box.inst_of(s)["qual"])])

	return out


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
	check(ids.size() == 1 and again._hoards.size() == 2 and int(again._hoards.get(str(again._items[int(ids[0])]["struct"]["uid"]), {}).get("fills", 0)) == 2, "after a restart: one old chest, its record kept (%d chests)" % ids.size())
	check(not ids.is_empty() and again._hoards.has(str(again._items[int(ids[0])]["struct"]["uid"])), "its record is the saved chest's (by its uid)")

	# About one fill in five holds an heirloom piece of the place's tier, quality 60 to 100 %.
	var hid: int = int(ids[0])
	var hbox = again._chests[int(again._items[hid]["struct"]["uid"])]
	var with_heir: int = 0
	var tier_kinds: Array = HeirloomRules.KINDS[HeirloomRules.tier_at(again._items[hid]["pos"].x, again._items[hid]["pos"].z)]
	var wrong: Array = []
	var rare: Dictionary = {"silver_ore": 0, "garnet": 0, "amethyst": 0, "gold_nugget": 0}   # G5 slice 4: fills that hold each rare find
	var rare_bad: Array = []
	var base_ok: bool = true
	var garnet_alone: int = 0   # fills with garnet and no silver: the rows roll apart (review: a String hash tied them)
	var all_four: int = 0

	for _n in 200:
		again._hoard_fill(hid)

		for rid in rare:
			var c: int = count_in(again, hbox, rid)
			rare[rid] += 1 if c > 0 else 0

			if c > (2 if rid == "silver_ore" else 1):
				rare_bad.append([rid, c])

		garnet_alone += 1 if count_in(again, hbox, "garnet") > 0 and count_in(again, hbox, "silver_ore") == 0 else 0
		all_four += 1 if rare.keys().all(func(r): return count_in(again, hbox, r) > 0) else 0
		base_ok = base_ok and count_in(again, hbox, "copper_ingot") >= 1 and count_in(again, hbox, "copper_ore") >= 4   # rows with no chance: every fill
		var found: Array = heirlooms_in(again, hbox)
		with_heir += 1 if not found.is_empty() else 0

		for heir in found:
			if not tier_kinds.has(str(heir[0])) or int(heir[1]) < 60 or int(heir[1]) > 100:
				wrong.append(heir)

	check(garnet_alone >= 10 and all_four <= 3, "200 fills: each rare find rolls apart (%d garnet without silver, %d with all four)" % [garnet_alone, all_four])
	check(rare_bad.is_empty() and base_ok, "200 fills: rare finds never over their count; copper in every fill (%s)" % str(rare_bad))
	check(rare["silver_ore"] >= 45 and rare["silver_ore"] <= 95 and rare["garnet"] >= 15 and rare["garnet"] <= 48 and rare["amethyst"] >= 8 and rare["amethyst"] <= 34 and rare["gold_nugget"] >= 5 and rare["gold_nugget"] <= 30, "200 fills: silver ore ~35 %%, garnet ~15 %%, amethyst ~10 %%, gold nugget ~8 %% (%s)" % str(rare))
	check(with_heir >= 25 and with_heir <= 55 and wrong.is_empty(), "200 fills: %d with an heirloom, all of the place's tier and quality (%s)" % [with_heir, str(wrong)])

	# A bear cave's old remains: laid once at the den, one heirloom and 10 to 40 copper, nobody's, never taken down, never filled again.
	var bones: Array = chests_of(again, "old_remains")
	check(bones.size() == 1 and again._items[int(bones[0])]["pos"].is_equal_approx(DEN), "one set of old remains at the den spot (%d)" % bones.size())

	if bones.size() == 1:
		var rid: int = int(bones[0])
		var rbox = again._chests[int(again._items[rid]["struct"]["uid"])]
		var heirs: Array = heirlooms_in(again, rbox)
		check(heirs.size() == 1 and HeirloomRules.KINDS[HeirloomRules.tier_at(DEN.x, DEN.z)].has(str(heirs[0][0])), "one heirloom of the place's tier (%s)" % str(heirs))
		var rinv = again.inventory_of(1)
		again.report_position(1, DEN + Vector3(1.0, 0.0, 1.0))   # within reach of the remains (CHEST_REACH_M)

		var before: int = again.coins_of(1)
		again._chest_action(1, rinv, Net.ACT_CHEST_OPEN, rid, 0, 0)
		var got: int = again.coins_of(1) - before
		check(got >= 10 and got <= 40 and str(again._items[rid]["struct"].get("owner", "")) == "", "the first opening: %d copper; nobody owns them" % got)
		again._chest_action(1, rinv, Net.ACT_CHEST_TAKE, rbox.numbers.find(again.table.number_of(str(heirs[0][0]) if heirs.size() == 1 else "stick")), rid, 1)
		check(heirlooms_in(again, rbox).is_empty(), "the heirloom taken")
		game[0] += 30.0 * 86400.0
		before = again.coins_of(1)
		again._chest_action(1, rinv, Net.ACT_CHEST_OPEN, rid, 0, 0)
		check(heirlooms_in(again, rbox).is_empty() and again.coins_of(1) == before, "30 days on: never filled again")
		again._take_down(1, rinv, rid)
		again._lay_out_cave_items(Vector2i(0, 0), 64.0, {})
		check(again._items.has(rid) and chests_of(again, "old_remains").size() == 1, "never taken down; laid out again: still one")

	print("test_mine_hoards: %s" % ("PASS" if failures == 0 else "%d FAILED" % failures))
	quit(1 if failures > 0 else 0)
