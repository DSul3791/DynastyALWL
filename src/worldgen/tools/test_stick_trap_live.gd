extends SceneTree

# Live catches from the stick trap (Dave 4 Dec 2026, R-HUNT-STICK-LIVE): "the stick trap shouldn't kill them. It should give me live birds and
# rabbits" and "if you take the rabbit you get an item in your inventory called a live rabbit or a live bird. you can only carry 2 because one in
# each hand and you cant use tools or weapons while holding them." On the real items module and data: every stick trap catch is kept alive and
# E takes it out as its Live item; a third live animal is refused; while one is held no tool works; Use kills it into the whole catch; set down
# far from a coop it runs off.
#   godot --headless --path . --script res://src/worldgen/tools/test_stick_trap_live.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const CarryRules := preload("res://src/shared/carry_rules.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const InventoryScript := preload("res://src/shared/inventory.gd")
const DIR := "user://test_stick_trap_live"
const KEY := "live-key-00000001"

var passes: int = 0
var failures: int = 0
var clock: Array = [10.0 * 3600.0 + 50.0 * 86400.0]
var said: Array = []


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func make():
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, t): said.append(str(t))
	items.ground_height = func(_x, _z): return 10.0
	items.cover_at = func(_p): return 1.0
	items.game_seconds = func(): return clock[0]
	items.rain_now = func(): return 0.0
	items.setup(ItemTableScript.load_default(), DIR)
	items._fate_rng.seed = 21
	items.peer_connected_hello(1, KEY)
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	return items


func lay_trap(items, at: Vector3) -> int:
	var trap: int = items._next_id
	items._next_id += 1
	items._items[trap] = {"number": items.table.number_of("bird_trap_set"), "count": 1, "pos": at, "left": 1.0e9, "struct": {"kind": "bird_trap_set", "yaw": 0.0}}
	items._traps.on_placed(1, trap)
	return trap


func _init() -> void:
	var items = make()
	var traps = items._traps
	items.coops.cfg["male_share"] = 0.0   # every wild bird a hen here; males are test_coop_breeding's
	var inv = items.inventory_of(1)
	var live_rabbit: int = items.table.number_of("live_rabbit")
	var live_pheasant: int = items.table.number_of("live_pheasant")
	var live_grouse: int = items.table.number_of("live_grouse")
	var whole_rabbit: int = items.table.number_of("whole_rabbit")
	check(live_rabbit > 0 and live_pheasant > 0 and live_grouse > 0, "Live rabbit, Live pheasant and Live grouse exist")

	# Every catch is kept alive in the trap, no carcass; E takes it out as its Live item.
	var trap: int = lay_trap(items, Vector3(60.0, 10.0, 0.0))
	traps._lay_catch(trap, "rabbit", traps.of("bird_trap_set"))
	var st: Dictionary = items._items[trap]["struct"]
	check(str(st.get("live", "")) == "rabbit" and not items._items.has(int(st.get("catch", 0))), "a rabbit in the stick trap is kept alive, no dead rabbit")
	check(traps.collect(1, trap) and inv.count_of(live_rabbit) == 1 and not st.has("live"), "E takes it out as a Live rabbit")
	traps._lay_catch(trap, "pheasant", traps.of("bird_trap_set"))
	check(traps.collect(1, trap) and inv.count_of(live_pheasant) == 1, "a pheasant comes out as a Live pheasant")

	# Two at most, one in each hand: a third stays in the trap.
	traps._lay_catch(trap, "grouse", traps.of("bird_trap_set"))
	said.clear()
	check(traps.collect(1, trap) and inv.count_of(live_grouse) == 0 and str(st.get("live", "")) == "grouse", "a third live animal is refused and stays in the trap")
	check(said.has(CarryRules.LIVE_FULL_SAY), "the player is told their hands are full")

	# While holding one, no tool works.
	var axe: int = items.table.number_of("stone_axe")
	inv.add(axe, 1)
	var axe_slot: int = -1

	for slot in range(inv.slot_count):
		if inv.numbers[slot] == axe:
			axe_slot = slot

	if axe_slot > 0:   # into the hand: hotbar slot 0 (a gain goes to the backpack slots first); move swaps
		inv.move(axe_slot, 0)
		axe_slot = 0

	check(axe_slot >= 0 and inv.on_hotbar(axe_slot) and items._held_tool(inv, axe_slot, "axe") == -1, "with a live animal in hand the axe does not swing")

	# Use kills it: the whole catch in its place.
	var rabbit_slot: int = -1

	for slot in range(inv.slot_count):
		if inv.numbers[slot] == live_rabbit:
			rabbit_slot = slot

	check(items._kill_live(1, inv, rabbit_slot) and inv.count_of(live_rabbit) == 0 and inv.count_of(whole_rabbit) == 1, "Use on the Live rabbit kills it: a Whole rabbit")
	check(not items._kill_live(1, inv, axe_slot), "Use on anything else is not a kill")
	check(traps.collect(1, trap) and inv.count_of(live_grouse) == 1, "with a hand free the grouse can be taken")

	# Set down away from any coop it runs off: nothing lies there.
	var ground_before: int = items._items.size()
	inv.remove(live_grouse, 1)
	check(items.drop_in_world(live_grouse, 1, Vector3(200.0, 10.0, 200.0)) and items._items.size() == ground_before, "a Live grouse set down runs off: nothing lies there")

	# Use through the action the client sends (ACT_EAT on the slot) kills the pheasant too.
	var pheasant_slot: int = -1

	for slot in range(inv.slot_count):
		if inv.numbers[slot] == live_pheasant:
			pheasant_slot = slot

	items.action(1, Net.ACT_EAT, pheasant_slot, 0, 0, Vector3.ZERO)
	check(inv.count_of(live_pheasant) == 0 and inv.count_of(items.table.number_of("whole_pheasant")) == 1, "Use on the Live pheasant (the client's action) kills it: a Whole pheasant")

	# With both hands free again the axe swings.
	check(CarryRules.live_count(inv, items.table) == 0 and items._held_tool(inv, axe_slot, "axe") == axe_slot, "hands free, the axe swings again")

	# Out of a store (a coop's hens): no more than two come into the hands.
	var hen: int = items.table.number_of("live_chicken")
	var store = InventoryScript.new(items.table, 4)
	store.add(hen, 4)
	said.clear()
	check(items._box_take(1, inv, store, 0, 4) == 2 and store.count_of(hen) == 2 and said.has(CarryRules.LIVE_FULL_SAY), "only two hens come out of a coop into the hands")
	check(items._box_take(1, inv, store, 0, 1) == 0 and inv.count_of(hen) == 2, "a third is refused while two are held")
	check(items._live_in_hands(1, inv), "with live animals in hand no bow, rod, net or ice hole works")

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)
