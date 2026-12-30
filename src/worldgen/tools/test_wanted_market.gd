extends SceneTree

# Town audit 2 T4 (23 Dec 2026, server_trade.gd market_cost / order_pay): an NPC pays no more for an order's goods than the going rate on a
# trader's shelf, so goods bought on a shelf never fill an order at a gain. Work no shelf sells keeps its listed pay.
#   godot --headless --path . --script res://src/worldgen/tools/test_wanted_market.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TradeScript := preload("res://src/stream/server_trade.gd")
const TradePrices := preload("res://src/shared/trade_prices.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var dir: String = "user://test_wanted_market"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.setup(ItemTableScript.load_default(), dir)
	items._goals_loaded = true
	items.peer_connected_hello(1, "marketkey001")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	items._carry_cfg = {}
	var trade = TradeScript.new()
	trade.items = items
	trade.npcs = {"npcs": {"hob": {"name": "Hob", "dormant": false, "placed": true, "pos": Vector3(1.0, 10.0, 0.0)}, "cadoc": {"name": "Cadoc", "pos": Vector3(50.0, 10.0, 0.0)}}}
	trade.setup(dir)
	trade.now = func(): return 1000.0
	trade.game_seconds = func(): return 0.0

	# 1. Data sweep: no order of any trader or NPC pays more than the least a player can pay for its goods on a shelf.
	var orders: Array = []

	for npc_id in trade._shops:
		if not trade.has_shop(str(npc_id)):
			continue

		for o in trade._orders_cfg(str(npc_id)).get("orders", []):
			orders.append(o)

	for npc_id in trade._bounties:
		if not (trade._bounties[npc_id] is Dictionary):
			continue

		for o in trade._orders_cfg(str(npc_id)).get("orders", []):
			orders.append(o)

	var seen: Dictionary = {}
	var lowered: int = 0
	var bad: Array = []
	var unsold: Dictionary = {}

	for o in orders:
		var tag: String = "%s %d" % [str(o["needs"]), int(o.get("pay", 0))]

		if seen.has(tag):
			continue   # Edda's orders are in shops.json and bounties.json

		seen[tag] = true
		var pay: int = int(trade.order_pay(o)[0])
		var cost: int = 0
		var all_sold: bool = true

		for need in o["needs"]:
			var m: Array = trade.market_cost(str(need[0]), int(need[1]))
			all_sold = all_sold and int(m[0]) >= 0
			cost += maxi(int(m[0]), 0)

		if all_sold and pay > cost:
			bad.append(tag)

		if not all_sold:
			unsold[tag] = pay == int(o.get("pay", 0))

		if pay < int(o.get("pay", 0)):
			lowered += 1
			print("     lowered: %s -> %d" % [tag, pay])

	check(seen.size() > 10 and bad.is_empty(), "no order pays more than its goods cost on a shelf (%d orders, %s)" % [seen.size(), str(bad)])
	check(lowered == 4, "the four orders the audit found pay the going rate (%d lowered)" % lowered)
	check(int(trade.order_pay({"needs": [["hide", 3]], "pay": 12})[0]) < 12 and int(trade.order_pay({"needs": [["copper_ingot", 2]], "pay": 40})[0]) < 40, "Hob's hide and copper ingot orders are lowered")
	check(not unsold.is_empty() and not unsold.values().has(false), "every order with a need no shelf sells keeps its listed pay (%d orders)" % unsold.size())
	check(int(trade.order_pay({"needs": [["hide", 1], ["no_such_item_x", 1]], "pay": 50})[0]) == 50, "one need no shelf sells: the full pay")

	# 2. The town's warehouse keeper: a listed good at 0 is no shelf; goods he has to sell are, at the town's price.
	var brick_free: bool = int(trade.market_cost("brick", 6)[0]) < 0
	var held: Dictionary = {"brick": 0}
	trade.add_shop("keeper1", {"title": "Warehouse", "warehouse": true, "stock": [], "buys": []})
	trade.warehouse = func(_id): return held
	check(brick_free and int(trade.order_pay({"needs": [["brick", 6]], "pay": 10})[0]) == 10, "a warehouse listing brick at 0 leaves the brick order at 10")
	held["brick"] = 50
	var town_cost: int = int(trade.market_cost("brick", 6)[0])
	var row: Dictionary = items.table.entry("brick")
	var want: int = TradePrices.total_to_pay(trade.price_to_pay(TradePrices.shelf_value(row, trade._festival_mult(row, "keeper1")), float(trade._cfg().get("min_sell", 1.05))), TradePrices.shelf_lot(row), 6)
	check(town_cost == want, "with bricks to sell, the going rate is the town's price (%d, want %d)" % [town_cost, want])
	trade._shops.erase("keeper1")

	# 3. Filled: the order pays the going rate and says who sells the goods.
	trade._shops["hob"]["wanted_orders"] = {"rep": 1, "slots": ["hunt"], "orders": [{"kind": "hunt", "needs": [["hide", 3]], "pay": 12}]}
	var rate: int = int(trade.market_cost("hide", 3)[0])
	var asked: Array = trade.wanted_order(1, "hob")
	check(str(asked).contains("Cadoc sells those") and str(asked).contains(items._coin_words(rate)), "asked first, Hob names Cadoc and the going rate (%s)" % str(asked))
	items.give(1, items.table.number_of("hide"), 3)
	var coins: int = items.coins_of(1)
	var filled: Array = trade.wanted_order(1, "hob")
	check(items.coins_of(1) - coins == rate and rate < 12, "filled, the order pays %d, not 12 (%s)" % [items.coins_of(1) - coins, str(filled)])

	print("wanted market: %d failures" % failures)
	quit(1 if failures > 0 else 0)
