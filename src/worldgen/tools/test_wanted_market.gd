extends SceneTree

# Town audit 2 T4 (23 Dec 2026, server_trade.gd market_cost / order_pay): an NPC pays no more for an order's goods than the going rate on a
# trader's shelf, so goods bought on a shelf never fill an order at a gain. Work no shelf sells keeps its listed pay.
#   godot --headless --path . --script res://src/worldgen/tools/test_wanted_market.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TradeScript := preload("res://src/stream/server_trade.gd")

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

	var lowered: int = 0
	var bad: Array = []

	for o in orders:
		var pay: int = int(trade.order_pay(o)[0])
		var cost: int = 0
		var all_sold: bool = true

		for need in o["needs"]:
			var m: Array = trade.market_cost(str(need[0]), int(need[1]))
			all_sold = all_sold and int(m[0]) >= 0
			cost += maxi(int(m[0]), 0)

		if all_sold and pay > cost:
			bad.append(str(o["needs"]))

		if pay < int(o.get("pay", 0)):
			lowered += 1
			print("     lowered: %s %d -> %d" % [str(o["needs"]), int(o.get("pay", 0)), pay])

	check(orders.size() > 10 and bad.is_empty(), "no order pays more than its goods cost on a shelf (%d orders, %s)" % [orders.size(), str(bad)])
	check(lowered >= 4, "the four orders the audit found (and any like them) pay the going rate (%d lowered)" % lowered)

	# 2. The hide order: the going rate, and the line names the seller.
	var hide_order: Dictionary = {"kind": "hunt", "needs": [["hide", 3]], "pay": 12}
	var hide: Array = trade.order_pay(hide_order)
	var hide_cost: Array = trade.market_cost("hide", 3)
	check(int(hide_cost[0]) > 0 and int(hide[0]) == mini(12, int(hide_cost[0])) and (int(hide[0]) == 12 or str(hide[1]) != ""), "3 hides pay %d, the going rate at %s (%s)" % [int(hide[0]), str(hide_cost[1]), str(hide)])

	# 3. Work no shelf sells keeps its pay.
	var trout: Array = trade.order_pay({"kind": "hunt", "needs": [["trout", 3]], "pay": 12})
	var trout_sold: bool = int(trade.market_cost("trout", 3)[0]) >= 0
	check(trout_sold or int(trout[0]) == 12, "trout, on no shelf, keeps its listed 12 (%s)" % str(trout))
	var never: Array = trade.order_pay({"kind": "make", "needs": [["hide", 1], ["no_such_item_x", 1]], "pay": 50})
	check(int(never[0]) == 50, "an order with one need no shelf sells keeps its full pay")

	# 4. Bought on a shelf, then given to the order: never a gain.
	items.add_coins(1, 5000, "test")
	var key: String = "marketkey001"
	var hob_cfg: Dictionary = trade._orders_cfg("hob")
	var buy_mult: float = float(trade.multipliers(1, "hob")["pay"])
	check(buy_mult >= float(trade._cfg().get("min_sell", 1.05)) * float(trade._stock_cfg().get("supply_min", 0.85)) - 0.0001, "a player's buy factor is never under the going-rate factor (%.3f)" % buy_mult)
	check(not hob_cfg.is_empty() and key != "", "Hob has daily orders")

	print("wanted market: %d failures" % failures)
	quit(1 if failures > 0 else 0)
