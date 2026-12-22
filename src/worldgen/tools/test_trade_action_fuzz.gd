extends SceneTree

# Random and hostile trade requests to the real traders (test audit, 22 Dec 2026, thread "Write tests for untested systems").
# test_town_trade_loop proves each deal in order with good arguments; nothing sent the deal handler what a bad or broken client can send.
# Two players at four traders and a sales stall send ACTIONS requests picked at random: buy (kind 0), sell (1), mend (2), sell the extras (3)
# and the stall's buy, with good and bad arguments: list rows and pack slots that exist, negative ones, ones past the end, huge counts.
# Checked after every request:
#   1. no copper is made: the players' coin, the traders' purses and the stall's till together never rise;
#   2. no goods are made: for each item kind, both packs, the traders' shelves and the stall together never rise;
#   3. the deal handler answers a bad row or slot with no SCRIPT ERROR (tools/run_one_test.sh makes the run red on one).
#   godot --headless --path . --script res://src/worldgen/tools/test_trade_action_fuzz.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TradeScript := preload("res://src/stream/server_trade.gd")
const NpcsScript := preload("res://src/stream/server_npcs.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const DIR := "user://test_trade_action_fuzz"
const SEED := 2214
const ACTIONS := 3000
const KEYS := ["tradefuzz-key-01", "tradefuzz-key-02"]
const TRADERS := ["hob", "cadoc", "durgrim", "marga"]
const GIVES := [["stone", 240], ["hide", 12], ["iron_ingot", 6], ["stone_axe", 3], ["jerky", 20], ["copper_ore", 30], ["roast_meat", 6]]

var failures: int = 0
var items
var npcs
var trade
var gclock: Array = [100000.0]
var rng := RandomNumberGenerator.new()
var stall: int = 0
var last: String = ""


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func make() -> void:
	items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, _t): pass
	items.send_chest = func(_p, _id, _b): pass
	items.send_chest_info = func(_p, _id, _k, _m): pass
	items.ground_height = func(_x, _z): return 10.0
	items.game_seconds = func(): return gclock[0]
	items.setup(ItemTableScript.load_default(), DIR)
	items._goals_loaded = true   # no goal rewards: they would move the coin this test counts
	items.admin_mode_on = func(_p): return false
	items.stalls.send_list = func(_p, _id, _mine, _n, _c, _pr, _l, _t): pass

	for k in KEYS.size():
		items.peer_connected_hello(k + 1, KEYS[k])
		items.report_position(k + 1, Vector3(0.0, 10.0, 0.0))
		items.vitals_of(k + 1)["weight"] = 2000.0

	npcs = NpcsScript.new()
	npcs.hour_now = func(): return 12.5
	npcs.ground_height = func(_x, _z): return 10.0
	npcs.player_positions = func(): return items.peer_positions()
	npcs.setup(DIR)

	for i in 4:
		npcs.tick(0.2)

	trade = TradeScript.new()
	trade.items = items
	trade.npcs = npcs
	trade.game_seconds = func(): return gclock[0]
	trade.send_shop = func(_p, _n, _t, _ids, _pay, _get, _buys, _ti, _tm, _st, _su, _tp): pass
	trade.setup(DIR)


# Both players beside the trader (an NPC is placed when a player comes close).
func near(npc_id: String) -> void:
	for i in 6:
		var at: Vector3 = npcs._anchor(npcs.npcs[npc_id])
		items.report_position(1, Vector3(at.x + 1.0, 10.0, at.z))
		items.report_position(2, Vector3(at.x, 10.0, at.z + 1.0))

		if bool(npcs.npcs[npc_id]["placed"]) and not bool(npcs.npcs[npc_id]["dormant"]):
			return

		npcs.tick(0.2)


# [copper in all hands, {item number: units in all hands}]: both packs, every trader's purse and shelf, the stall's till and store.
func totals() -> Array:
	var copper: float = 0.0
	var goods: Dictionary = {}

	for peer in [1, 2]:
		copper += float(items.coins_of(peer))
		var inv = items.inventory_of(peer)

		for slot in inv.slot_count:
			if inv.numbers[slot] != 0:
				goods[inv.numbers[slot]] = int(goods.get(inv.numbers[slot], 0)) + inv.counts[slot]

	for npc_id in TRADERS:
		var st: Dictionary = trade._refresh(npc_id)
		copper += float(st["purse"])

		for id in st["stock"]:
			var number: int = items.table.number_of(str(id))
			goods[number] = int(goods.get(number, 0)) + int(floor(float(st["stock"][id]) + 0.0001))

	if stall != 0 and items._items.has(stall):
		copper += float(items._items[stall]["struct"].get("stall", {}).get("till", 0))
		var box = items._chests[int(items._items[stall]["struct"]["uid"])]

		for slot in box.slot_count:
			if box.numbers[slot] != 0:
				goods[box.numbers[slot]] = int(goods.get(box.numbers[slot], 0)) + box.counts[slot]

	return [copper, goods]


func pick_count() -> int:
	return rng.randi_range(1, 30) if rng.randf() < 0.75 else [0, -1, -999, 1000, 2147483647][rng.randi_range(0, 4)]


func pick_slot(_peer: int, wide: int) -> int:
	return rng.randi_range(0, wide - 1) if rng.randf() < 0.85 else [-1, -2, -500, wide, wide + 40, 2147483647][rng.randi_range(0, 5)]


func one(npc_id: String) -> void:
	var peer: int = rng.randi_range(1, 2)
	var r: float = rng.randf()

	if r < 0.15 and stall != 0:
		var number: int = [items.table.number_of("stone"), items.table.number_of("stone_axe"), 0, -3][rng.randi_range(0, 3)]
		last = "peer %d stall buy number %d" % [peer, number]
		items.action(peer, Net.ACT_STALL_BUY, stall, number, pick_count(), Vector3.ZERO)
		return

	var kind: int = rng.randi_range(0, 3) if rng.randf() < 0.95 else [-1, 4, 99][rng.randi_range(0, 2)]
	var wide: int = (trade._shops[npc_id].get("stock", []) as Array).size() if kind == 0 else items.inventory_of(peer).slot_count
	var a: int = pick_slot(peer, wide)
	var count: int = pick_count()
	last = "peer %d %s kind %d a %d count %d" % [peer, npc_id, kind, a, count]
	trade.deal(peer, npc_id, kind, a, count)


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	rng.seed = int(OS.get_environment("FUZZ_SEED")) if OS.get_environment("FUZZ_SEED") != "" else SEED   # another seed to search by hand
	make()

	for peer in [1, 2]:
		items.add_coins(peer, 3000)

		for pair in GIVES:
			items.inventory_of(peer).add(items.table.number_of(str(pair[0])), floori(int(pair[1]) / 2.0))

	var made_copper: int = 0
	var made_goods: int = 0
	var deals: int = 0

	for npc_id in TRADERS:
		check(trade.has_shop(npc_id), "%s keeps a shop" % npc_id)
		near(npc_id)
		# A sales stall beside the trader, player 1's, with goods priced, so a customer's buy is in the mix.
		if stall == 0:
			var at: Vector3 = items._peer_pos[1]
			stall = items.dev_place("sales_stall@%d,%d,%d" % [int(at.x) + 1, int(at.y), int(at.z) + 1])
			check(stall != 0, "a sales stall is placed by %s" % npc_id)
			items._items[stall]["struct"]["owner"] = KEYS[0]
			var box = items._chests[int(items._items[stall]["struct"]["uid"])]
			box.add(items.table.number_of("stone"), 120)
			box.add(items.table.number_of("stone_axe"), 2)

		var before: Array = totals()
		var coins_at_start: float = float(items.coins_of(1) + items.coins_of(2))

		for step in floori(float(ACTIONS) / float(TRADERS.size())):
			var was: Array = totals()
			one(npc_id)
			var now: Array = totals()

			if float(now[0]) > float(was[0]) + 0.001:
				made_copper += 1

				if made_copper <= 5:
					print("  copper rose %.2f -> %.2f after: %s" % [float(was[0]), float(now[0]), last])

			for number in now[1]:
				if int(now[1][number]) > int(was[1].get(number, 0)):
					made_goods += 1

					if made_goods <= 5:
						print("  %s rose %d -> %d after: %s" % [items.table.id_of(int(number)), int(was[1].get(number, 0)), int(now[1][number]), last])

		deals += 1 if absf(float(items.coins_of(1) + items.coins_of(2)) - coins_at_start) > 0.5 else 0
		print("  %s: copper in hands %.0f -> %.0f" % [npc_id, float(before[0]), float(totals()[0])])

	check(deals >= TRADERS.size() - 1, "coin changed hands at the traders (the run did something: %d of %d)" % [deals, TRADERS.size()])
	check(made_copper == 0, "no request made copper (%d steps where the total rose)" % made_copper)
	check(made_goods == 0, "no request made goods (%d steps where a total rose)" % made_goods)
	print("trade action fuzz: %d failures" % failures)
	quit(1 if failures > 0 else 0)
