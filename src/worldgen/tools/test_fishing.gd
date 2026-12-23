extends SceneTree

# Fishing (Items refill 12, data/items/fishing.json): a cast needs water, a bite opens a short window, a second click lands the fish,
# the hidden stock of the cell runs down and comes back, raw fish is raw_sick.
#   godot --headless --path . --script res://src/worldgen/tools/test_fishing.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const Net := preload("res://src/stream/terrain_net.gd")

var failures: int = 0
var said: Array = []


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var dir: String = "user://test_fishing"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var clock: Array = [1.0e9]
	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, text): said.append(text)
	items.unix_now = func(): return clock[0]
	items.ground_height = func(_x, _z): return 10.0
	items.water_near = func(_p, _r): return false
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "fish-key-000001")
	items.set_fitness(1, 50)   # an average adult (50): on the game server a new player rolls fitness 40 to 60 (attributes.json), and fitness slows tool wear a little (tool_care)
	items.report_position(1, Vector3(5.0, 10.0, 5.0))
	var rod: int = items.table.number_of("fishing_rod")
	items.action(1, Net.ACT_ADMIN_GIVE, rod, 0, 1, Vector3.ZERO)
	var slot: int = items.inventory_of(1).numbers.find(rod)
	items.action(1, Net.ACT_FISH, slot, 0, 0, Vector3.ZERO)
	check(not items._fishing.has(1) and said.has(items._fishing_data()["say_no_water"]), "no water, no cast")

	items.water_near = func(_p, _r): return true
	items._last_fish.clear()
	var cell: Vector2i = items._fish_cell(Vector3(5.0, 10.0, 5.0))
	var stock: int = items.fish_stock(cell)
	check(stock >= 4 and stock <= 12, "a cell holds a few fish (%d)" % stock)
	items.action(1, Net.ACT_FISH, slot, 0, 0, Vector3.ZERO)
	check(items._fishing.has(1) and str(items._fishing[1]["phase"]) == "wait", "a cast waits for a bite")
	check(items.fishing_float(1).is_finite(), "the line is in: the others see its float (162)")
	check(items.inventory_of(1).wear[slot] == 0, "the cast wears the rod only once it is over (animals audit 3-10)")

	# The bite opens a window; the second click lands the fish and uses up stock.
	items._fishing[1]["bites"] = true
	items._fishing[1]["at"] = Time.get_ticks_msec() - 1
	items._fish_tick()
	check(str(items._fishing[1]["phase"]) == "bite" and said.has(items._fishing_data()["say_bite"]), "something bites")
	items._fishing[1]["species"] = "trout"   # a small fish: a Primitive rod may lose a big one (R-FISH-GEAR-TIERS, checked below)
	var bob: Vector3 = items.fishing_float(1)
	check(bob.is_finite() and Vector2(bob.x - 5.0, bob.z - 5.0).length() <= float(items._fishing_data().get("reach_m", 8.0)) + 0.01, "the float stays in the water for the others to see while it bites (%s, 162)" % str(bob))
	items.action(1, Net.ACT_FISH, slot, 0, 0, Vector3.ZERO)
	var caught: int = 0

	for fish in ["trout", "perch", "carp", "pike"]:
		caught += items.inventory_of(1).count_of(items.table.number_of(fish))

	check(caught == 1 and items.fish_stock(cell) == stock - 1, "the click lands one fish and the stock drops")
	check(items.inventory_of(1).wear[slot] >= 1, "the landed cast wears the rod")

	# A rod on its last use still reels in the fish that bites (animals audit 3-10: "Bite!", a click, and nothing).
	var inv_last = items.inventory_of(1)
	var wear_was: int = inv_last.wear[slot]
	inv_last.wear[slot] = inv_last.max_durability(slot) - 1
	items._last_fish.clear()
	items.action(1, Net.ACT_FISH, slot, 0, 0, Vector3.ZERO)
	items._fishing[1]["bites"] = true
	items._fishing[1]["at"] = Time.get_ticks_msec() - 1
	items._fish_tick()
	items._fishing[1]["species"] = "trout"
	var caught_last: int = 0

	for fish in ["trout", "perch", "carp", "pike"]:
		caught_last -= inv_last.count_of(items.table.number_of(fish))

	items.action(1, Net.ACT_FISH, slot, 0, 0, Vector3.ZERO)

	for fish in ["trout", "perch", "carp", "pike"]:
		caught_last += inv_last.count_of(items.table.number_of(fish))

	check(caught_last == 1 and not items._fishing.has(1), "a rod on its last cast still lands its fish (%d)" % caught_last)

	if inv_last.numbers[slot] == rod:
		inv_last.wear[slot] = wear_was   # a rod that only wore out (not gone): ready again for the rest
	else:
		items.action(1, Net.ACT_ADMIN_GIVE, rod, 0, 1, Vector3.ZERO)
		slot = inv_last.numbers.find(rod)

	# Too slow: the fish gets away.
	items._last_fish.clear()
	items.action(1, Net.ACT_FISH, slot, 0, 0, Vector3.ZERO)
	items._fishing[1]["bites"] = true
	items._fishing[1]["at"] = Time.get_ticks_msec() - 1
	items._fish_tick()
	items._fishing[1]["at"] = Time.get_ticks_msec() - 1
	items._fish_tick()
	check(not items._fishing.has(1), "a bite left alone gets away")

	# Walking off cancels the cast.
	items._last_fish.clear()
	items.action(1, Net.ACT_FISH, slot, 0, 0, Vector3.ZERO)
	items.report_position(1, Vector3(80.0, 10.0, 5.0))
	items._fish_tick()
	check(not items._fishing.has(1), "walking away reels in")
	items.report_position(1, Vector3(5.0, 10.0, 5.0))

	# The stock runs dry and regrows one fish per regrow_s.
	items._fish_stock.clear()
	items._fish_stock["%d,%d" % [cell.x, cell.y]] = [0, clock[0]]
	check(items.fish_stock(cell) == 0, "an empty cell stays empty")
	clock[0] += 2.0 * float(items._fishing_data()["regrow_s"]) + 5.0
	check(items.fish_stock(cell) == 2, "two regrow periods bring two fish back (%d)" % items.fish_stock(cell))

	# Ice: a cast on a bearing sheet needs a hole, six blows with an axe cut one, a hole closes after its game hours.
	var ice: Array = [0.8]
	var game: Array = [0.0]
	items.ice_cover_at = func(_p): return ice[0]
	items.game_seconds = func(): return game[0]
	items._last_fish.clear()
	items.action(1, Net.ACT_FISH, slot, 0, 0, Vector3.ZERO)
	check(not items._fishing.has(1) and said.has(items._fishing_data()["ice"]["say_need_hole"]), "on ice a cast needs a hole")
	var axe: int = items.table.number_of("stone_axe")
	items.action(1, Net.ACT_ADMIN_GIVE, axe, 0, 1, Vector3.ZERO)
	var axe_slot: int = items.inventory_of(1).numbers.find(axe)

	for n in 6:
		items._hole_blows[1] = [int(items._hole_blows.get(1, [0, 0])[0]), -100000]
		items.action(1, Net.ACT_ICEHOLE, axe_slot, 0, 0, Vector3.ZERO)

	check(items._holes.size() == 1 and items._hole_near(Vector3(5.0, 10.0, 5.0)), "six blows cut a hole")
	items._last_fish.clear()
	items.action(1, Net.ACT_FISH, slot, 0, 0, Vector3.ZERO)
	check(items._fishing.has(1), "with a hole the cast goes out")
	items._fishing.erase(1)
	game[0] = 19.0 * 3600.0
	check(not items._hole_near(Vector3(5.0, 10.0, 5.0)), "the hole freezes over after its game hours")
	ice[0] = 0.0
	items.action(1, Net.ACT_ICEHOLE, axe_slot, 0, 0, Vector3.ZERO)
	check(items._holes.is_empty(), "no ice, no hole")

	# Spear: a jab at water while standing still.
	items.game_seconds = Callable()
	var spear: int = items.table.number_of("spear")
	items.action(1, Net.ACT_ADMIN_GIVE, spear, 0, 1, Vector3.ZERO)
	var spear_slot: int = items.inventory_of(1).numbers.find(spear)
	items._moving[1] = 1.0
	items._last_fish.clear()
	var before_wear: int = items.inventory_of(1).wear[spear_slot]
	items.action(1, Net.ACT_FISH, spear_slot, 0, 0, Vector3(6.0, 10.0, 5.0))
	check(items.inventory_of(1).wear[spear_slot] == before_wear, "moving scares the fish: no strike")
	items._moving[1] = 0.0
	var tries: int = 0
	var fish_before: int = 0

	for fish in ["trout", "perch", "carp", "pike"]:
		fish_before += items.inventory_of(1).count_of(items.table.number_of(fish))

	items._fish_stock["%d,%d" % [cell.x, cell.y]] = [12, clock[0]]

	for n in 40:
		items._last_fish.clear()
		items.action(1, Net.ACT_FISH, spear_slot, 0, 0, Vector3(6.0, 10.0, 5.0))

	var fish_after: int = 0

	for fish in ["trout", "perch", "carp", "pike"]:
		fish_after += items.inventory_of(1).count_of(items.table.number_of(fish))

	check(fish_after > fish_before and fish_after - fish_before < 40, "40 spear strikes land some fish but not all (%d)" % (fish_after - fish_before))
	check(items.inventory_of(1).wear[spear_slot] > before_wear, "a strike wears the spear")

	# With a depth hook the spear works only in shallow water.
	var depth: Array = [3.0]
	items.water_depth_at = func(_p): return depth[0]
	var wear_deep: int = items.inventory_of(1).wear[spear_slot]
	items._last_fish.clear()
	items.action(1, Net.ACT_FISH, spear_slot, 0, 0, Vector3(6.0, 10.0, 5.0))
	check(items.inventory_of(1).wear[spear_slot] == wear_deep, "too deep for the spear")
	depth[0] = 0.0
	items._last_fish.clear()
	items.action(1, Net.ACT_FISH, spear_slot, 0, 0, Vector3(6.0, 10.0, 5.0))
	check(items.inventory_of(1).wear[spear_slot] == wear_deep, "dry bank, no strike")
	depth[0] = 0.8
	items._last_fish.clear()
	items.action(1, Net.ACT_FISH, spear_slot, 0, 0, Vector3(6.0, 10.0, 5.0))
	check(items.inventory_of(1).wear[spear_slot] > wear_deep, "shallow water takes the strike")

	# Raw fish makes you sick; cooked fish is a different item.
	check(items._cooking["raw_sick"]["by_id"].has("trout") and str(items._cooking["cooks_into"]["trout"]) == "roast_fish", "raw fish is raw_sick and cooks into roast fish")
	# Bait: raw berries go on the hook, berries a player cooked to eat never do.
	var bait_inv = items.inventory_of(1)
	var bait_cfg: Dictionary = items._fishing_data()

	for s in range(bait_inv.slot_count):
		bait_inv.clear_slot(s)

	bait_inv.add(items.table.number_of("stewed_berries"), 2)
	check(items._fish_bait_slot(bait_inv, bait_cfg) == -1, "stewed berries are not bait")
	bait_inv.add(items.table.number_of("blueberries"), 2)
	var bait_at: int = items._fish_bait_slot(bait_inv, bait_cfg)
	check(bait_at >= 0 and items.table.id_of(bait_inv.numbers[bait_at]) == "blueberries", "raw blueberries are bait")

	# Tiered rods and fish traps (Dave 5 Dec 2026, R-FISH-GEAR-TIERS; fishing.json gear): Primitive, Good and Quality.
	var gear: Dictionary = items._fishing_data()["gear"]
	var here: Vector3 = Vector3(5.0, 10.0, 5.0)

	for id in ["fishing_rod", "good_fishing_rod", "quality_fishing_rod", "fish_trap", "good_fish_trap", "quality_fish_trap", "good_fish_trap_set", "quality_fish_trap_set"]:
		check(items.table.number_of(id) != 0, "gear tiers: %s is an item" % id)

	check(items._gear_loses({"big": 0.0}, "cod") and not items._gear_loses({"big": 0.0}, "trout") and not items._gear_loses({}, "cod") and not items._gear_loses({"big": 1.0}, "salmon"), "gear tiers: only a big fish is lost, and only by gear too weak for it")
	items.water_kind_at = func(_x, _z): return {"kind": "sea_shallow", "depth": 1.0}
	var prim: Dictionary = items._fish_gear("traps", "fish_trap_set")
	check(float(prim["sea"]) < 1.0 and is_equal_approx(items._gear_mult(prim, here, 0.0), float(prim["chance"]) * float(prim["sea"])), "gear tiers: a Primitive fish trap does worse at sea")
	check(is_equal_approx(items._gear_mult(items._fish_gear("traps", "quality_fish_trap_set"), here, 0.0), float(gear["traps"]["quality_fish_trap_set"]["chance"])), "gear tiers: a Quality fish trap does as well at sea")
	items.water_kind_at = func(_x, _z): return {"kind": "river", "depth": 1.0}
	items._schools = null   # made again with this water
	check(is_equal_approx(items._gear_mult(prim, here, 0.0), float(prim["chance"])) and is_equal_approx(items._gear_mult({}, here, 0.0), 1.0), "gear tiers: in a river only the tier's chance counts")
	items._fishing_data()["weight"]["size"] = [1.0, 1.0]   # no size roll: the weights compare straight
	var g_plain: int = int(items._fish_inst("trout", here).get("g", 0))
	var g_quality: int = int(items._fish_inst("trout", here, float(gear["rods"]["quality_fishing_rod"]["size"])).get("g", 0))
	check(g_plain > 0 and absi(g_quality - int(round(float(g_plain) * float(gear["rods"]["quality_fishing_rod"]["size"])))) <= 1, "gear tiers: a Quality rod's fish is heavier (%d g against %d g)" % [g_quality, g_plain])

	for id in ["fishing_rod", "quality_fishing_rod"]:
		items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of(id), 0, 1, Vector3.ZERO)

	var cod: int = items.table.number_of("cod")
	var big_was: float = float(gear["rods"]["fishing_rod"]["big"])
	gear["rods"]["fishing_rod"]["big"] = 0.0   # never holds a big fish, so the check does not hang on a roll

	for id in ["fishing_rod", "quality_fishing_rod"]:
		var rod_at: int = items.inventory_of(1).numbers.find(items.table.number_of(id))
		items._fish_stock["%d,%d" % [cell.x, cell.y]] = [5, clock[0]]
		items._last_fish.clear()
		said.clear()
		items.action(1, Net.ACT_FISH, rod_at, 0, 0, Vector3.ZERO)

		if not items._fishing.has(1):
			check(false, "gear tiers: the %s casts (%s)" % [id, str(said)])
			continue

		items._fishing[1]["bites"] = true
		items._fishing[1]["species"] = "cod"
		items._fishing[1]["at"] = Time.get_ticks_msec() - 1
		items._fish_tick()
		var cod_before: int = items.inventory_of(1).count_of(cod)
		items.action(1, Net.ACT_FISH, rod_at, 0, 0, Vector3.ZERO)
		var lost: bool = said.any(func(t: Variant) -> bool: return str(t).contains("snaps the line"))

		if id == "fishing_rod":
			check(lost and items.inventory_of(1).count_of(cod) == cod_before and items.fish_stock(cell) == 5, "gear tiers: a big cod snaps a Primitive rod's line and stays in the water (%s)" % str(said))
		else:
			check(not lost and items.inventory_of(1).count_of(cod) == cod_before + 1 and items.fish_stock(cell) == 4, "gear tiers: a Quality rod lands the big cod (%s)" % str(said))

	gear["rods"]["fishing_rod"]["big"] = big_was
	print("fishing tests: %d failures" % failures)
	quit(1 if failures > 0 else 0)
