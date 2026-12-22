extends SceneTree

# Sales stalls (Dave 21 Dec 2026, R-TRADE-SALES-STALL; src/stream/server_stalls.gd): real server state with three players. The owner opens the
# store and sets prices; a customer gets the sale list, never the store, and cannot take or price; a buy needs the coin, moves the goods to the
# pack and puts the coin in the till; the owner takes the till on opening; prices and till survive a restart; town folk see a town stall's goods
# at no more than a trader could ask and buy them into the till.
#   godot --headless --path . --script res://src/worldgen/tools/test_sales_stall.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TradeScript := preload("res://src/stream/server_trade.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const DIR := "user://test_sales_stall"

var failures: int = 0
var items
var chest_sends: Dictionary = {}   # peer -> how many chest_contents they were sent
var lists: Dictionary = {}         # peer -> the last stall_list [id, mine, {number: [count, price, lot]}, till]
var keys: Dictionary = {1: "stallowner01", 2: "stallbuyer02", 3: "stallfar03"}
var stone: int = 0
var pick: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func make_server():
	var s = ItemsScript.new()
	s.send_full = func(_p, _b): pass
	s.send_slots = func(_p, _b): pass
	s.send_world_items = func(_p, _a, _r): pass
	s.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	s.send_notice = func(_p, _t): pass
	s.send_carry = func(_p, _id): pass
	s.send_chest = func(p, _id, _b): chest_sends[p] = int(chest_sends.get(p, 0)) + 1
	s.send_chest_info = func(_p, _id, _k, _m): pass
	s.send_chest_lock = func(_p, _id, _l, _m, _o, _w, _a): pass
	s.send_storage_view = func(_p, _id, _n, _c, _k): pass
	s.send_craft_stock = func(_p, _n, _c): pass
	s.send_bulk_done = func(_p, _k, _s, _c, _i): pass
	s.ground_height = func(_x, _z): return 10.0
	s.setup(ItemTableScript.load_default(), DIR)
	s.admin_mode_on = func(_p): return false
	s.stalls.send_list = func(p, id, mine, numbers, counts, prices, lots, till):
		var rows: Dictionary = {}
		for i in numbers.size():
			rows[int(numbers[i])] = [int(counts[i]), int(prices[i]), int(lots[i])]
		lists[p] = [id, mine, rows, till]
	return s


func join(peer: int, key: String, at: Vector3) -> void:
	items.peer_connected_hello(peer, key)
	items.report_position(peer, at)
	items.vitals_of(peer)["weight"] = 2000.0


func act(peer: int, kind: int, a: int, b: int = 0, count: int = 0) -> void:
	items.action(peer, kind, a, b, count, Vector3.ZERO)


func box(id: int):
	return items._chests[int(items._items[id]["struct"]["uid"])]


func id_of_uid(uid: int) -> int:
	for id in items._items:
		if items._items[id].has("struct") and int(items._items[id]["struct"].get("uid", 0)) == uid:
			return id

	return 0


func joined() -> void:
	join(1, keys[1], Vector3(0.0, 10.0, 1.0))
	join(2, keys[2], Vector3(0.0, 10.0, 2.5))
	join(3, keys[3], Vector3(0.0, 10.0, 40.0))


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	items = make_server()
	stone = items.table.number_of("stone")
	pick = items.table.number_of("stone_pickaxe")
	joined()

	var def: Dictionary = items._structures.get("sales_stall", {})
	check(bool(def.get("stall", false)) and int(def.get("slots", 0)) >= 60, "the Sales stall is a store of 60 slots, flagged stall")

	var stall: int = items.dev_place("sales_stall@0,0,0")
	check(stall != 0, "a stall is placed")
	items._items[stall]["struct"]["owner"] = keys[1]
	box(stall).add(stone, 120)
	box(stall).add(pick, 2)

	# 1. The owner opens the store and gets the price list; prices start at what a trader asks.
	var sends: int = int(chest_sends.get(1, 0))
	act(1, Net.ACT_CHEST_OPEN, stall)
	check(int(chest_sends.get(1, 0)) > sends, "the owner opens the stall's store")
	check(lists.has(1) and bool(lists[1][1]) and (lists[1][2] as Dictionary).has(pick), "the owner gets the price list (mine)")
	check(int(lists[1][2][pick][1]) == items.stalls.trader_price("stone_pickaxe") and int(lists[1][2][stone][2]) == 60, "a new price is the trader's (%d); stone sells by its lot of 60" % int(lists[1][2][pick][1]))
	check(bool(items._items[stall]["struct"].get("keep_out", false)), "its goods are kept out of the owner's crafting")

	# 2. A customer gets the sale list, never the store, and cannot take or price.
	sends = int(chest_sends.get(2, 0))
	act(2, Net.ACT_CHEST_OPEN, stall)
	check(int(chest_sends.get(2, 0)) == sends, "a customer is not sent the store")
	check(lists.has(2) and not bool(lists[2][1]) and int(lists[2][2][pick][0]) == 2 and int(lists[2][3]) == 0, "a customer gets the sale list with counts, no till")
	act(2, Net.ACT_CHEST_TAKE, 0, stall, 10)
	check(box(stall).count_of(stone) == 120 and items.inventory_of(2).count_of(stone) == 0, "a customer cannot take from the store")
	act(2, Net.ACT_STALL_PRICE, stall, pick, 1)
	check(items.stalls.price_of(items._items[stall], "stone_pickaxe") == items.stalls.trader_price("stone_pickaxe"), "a customer cannot set a price")
	act(3, Net.ACT_CHEST_OPEN, stall)
	check(not lists.has(3), "a player out of reach gets nothing")

	# 3. The owner sets a price; a buy needs the coin.
	act(1, Net.ACT_STALL_PRICE, stall, pick, 15)
	check(int(lists[1][2][pick][1]) == 15, "the owner sets the pickaxe at 15 copper")
	act(2, Net.ACT_STALL_BUY, stall, pick, 1)
	check(items.inventory_of(2).count_of(pick) == 0 and box(stall).count_of(pick) == 2, "no coin: no sale")
	items.add_coins(2, 100)
	act(2, Net.ACT_STALL_BUY, stall, pick, 1)
	check(items.inventory_of(2).count_of(pick) == 1 and box(stall).count_of(pick) == 1 and items.coins_of(2) == 85, "a buy moves one pickaxe and takes 15 copper (%d left)" % items.coins_of(2))
	check(int(items._items[stall]["struct"]["stall"]["till"]) == 15, "the coin goes into the till")
	items.action(2, Net.ACT_STALL_BUY, stall, stone, 1, Vector3(float(items.stalls.trader_price("stone")), 0.0, 0.0))   # the price the list showed: the buy goes through
	check(items.inventory_of(2).count_of(stone) == 60 and box(stall).count_of(stone) == 60 and items.coins_of(2) == 85 - items.stalls.trader_price("stone"), "one lot of stone is 60 stones at the lot price")
	act(1, Net.ACT_STALL_BUY, stall, pick, 1)
	check(box(stall).count_of(pick) == 1, "the owner does not buy from their own stall")
	var coins_before: int = items.coins_of(2)
	items.action(2, Net.ACT_STALL_BUY, stall, pick, 1, Vector3(10.0, 0.0, 0.0))   # the buyer's list said 10; the owner set 15 since
	check(box(stall).count_of(pick) == 1 and items.coins_of(2) == coins_before, "a buy at a price the owner changed since is refused")

	# 4. The owner opens it and takes the till.
	var till: int = int(items._items[stall]["struct"]["stall"]["till"])
	var owner_coins: int = items.coins_of(1)
	act(1, Net.ACT_CHEST_OPEN, stall)
	check(items.coins_of(1) == owner_coins + till and int(items._items[stall]["struct"]["stall"]["till"]) == 0, "opening pays the till (%d) into the owner's purse" % till)

	# 5. Prices and till survive a restart.
	act(2, Net.ACT_STALL_BUY, stall, stone, 1)
	items._dirty = true
	items.save()
	var uid: int = int(items._items[stall]["struct"]["uid"])
	items = make_server()
	joined()
	stall = id_of_uid(uid)
	check(stall != 0 and items.stalls.price_of(items._items[stall], "stone_pickaxe") == 15 and int(items._items[stall]["struct"]["stall"]["till"]) == items.stalls.trader_price("stone"), "after a restart the stall keeps its price and till")

	# 6. Town folk: a town stall's goods at no more than a trader could ask; they buy into the till.
	check(items.stalls.item_offers("stone_pickaxe").is_empty(), "outside a town, town folk see no stall goods")
	items.stalls.in_town = func(_x: float, _z: float) -> bool: return true
	items.stalls._ids_ms = -1000000
	var offers: Array = items.stalls.item_offers("stone_pickaxe")
	check(offers.size() == 1 and int(offers[0][2]) == 15 and str(offers[0][0]) == "stall:%d" % stall, "a town stall offers its pickaxe at 15")
	check(items.stalls.tool_offers(str(items.table.entry("stone_pickaxe").get("tool_class", ""))).size() == 1, "and as a tool")
	act(1, Net.ACT_STALL_PRICE, stall, pick, items.stalls.npc_cap("stone_pickaxe") + 1)
	check(items.stalls.item_offers("stone_pickaxe").is_empty(), "priced over what a trader could ask, town folk pass it by")
	act(1, Net.ACT_STALL_PRICE, stall, pick, 15)
	var trade = TradeScript.new()
	trade.items = items
	till = int(items._items[stall]["struct"]["stall"]["till"])
	check(bool(trade.town_buy("stall:%d" % stall, "stone_pickaxe", 15)) and box(stall).count_of(pick) == 0 and int(items._items[stall]["struct"]["stall"]["till"]) == till + 15, "a town buy takes the pickaxe and pays the till")
	check(not bool(trade.town_buy("stall:%d" % stall, "stone_pickaxe", 15)), "sold out: no more town buys")

	print("sales stall: %d failures" % failures)
	quit(1 if failures > 0 else 0)
