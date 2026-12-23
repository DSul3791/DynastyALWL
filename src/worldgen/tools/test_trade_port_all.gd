extends SceneTree

# PR #2894 (server_trade.gd): a shop's port_mult (G12 boat trade) raises what it pays, but stays under the cheapest shelf price (no buy-and-sell
# loop); and a sale ("All" in the shop window) sells more than 999 of a stack (stacks reach 10,000), while a buy stays at 999 a click.
#   godot --headless --path . --script res://src/worldgen/tools/test_trade_port_all.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TradeScript := preload("res://src/stream/server_trade.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var dir: String = "user://test_trade_port_all"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.setup(ItemTableScript.load_default(), dir)
	items._goals_loaded = true
	items.peer_connected_hello(1, "portkey00001")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	items._characters["portkey00001"]["luck"] = 50
	items.vitals_of(1)["weight"] = 0.0
	var trade = TradeScript.new()
	trade.items = items
	trade.npcs = {"npcs": {"hob": {"dormant": false, "placed": true, "pos": Vector3(1.0, 10.0, 0.0)}}}
	trade.setup(dir)
	trade.now = func(): return 1000.0
	trade.game_seconds = func(): return 0.0

	# 1. port_mult: more than a plain shop pays, never as much as the cheapest shelf charges.
	var plain: float = float(trade.multipliers(1, "hob")["get"])
	trade._shops["hob"]["port_mult"] = 2.0
	var port: float = float(trade.multipliers(1, "hob")["get"])
	var c: Dictionary = trade._cfg()
	var cheapest: float = float(c.get("min_sell", 1.05)) * float(trade._stock_cfg().get("supply_min", 0.85))
	check(port > plain and port < cheapest, "a port pays more (%.3f > %.3f) but under the cheapest shelf (%.3f)" % [port, plain, cheapest])
	trade._shops["hob"].erase("port_mult")
	check(is_equal_approx(float(trade.multipliers(1, "hob")["get"]), plain), "no port_mult: the plain rate")

	# 2. A sale of more than 999 from one stack.
	var inv = items.inventory_of(1)
	var item: String = ""
	var kinds: Array = trade._shops["hob"].get("buys", [])

	for id in ["plant_fibre", "stick", "stone", "flint"]:
		if kinds.has("all") or kinds.has(id) or kinds.has(str(items.table.entry(id).get("kind", ""))):
			item = id
			break

	check(item != "", "Hob buys a cheap stackable good (%s)" % item)
	var number: int = items.table.number_of(item)
	inv.add(number, 3000)
	var slot: int = -1

	for s in inv.slot_count:
		if inv.numbers[s] == number and inv.counts[s] >= 1000:
			slot = s

	trade._refresh("hob")["purse"] = 10000000.0
	var before: int = inv.count_of(number)
	var said: String = trade.deal(1, "hob", 1, slot, 65535)
	var sold: int = before - inv.count_of(number)
	check(slot >= 0 and sold > 999, "\"All\" sells more than 999 of a %d stack (%d sold: %s)" % [before, sold, said])

	print("trade port and all: %d failures" % failures)
	quit(1 if failures > 0 else 0)
