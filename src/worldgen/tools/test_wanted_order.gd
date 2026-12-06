extends SceneTree

# Daily jobs (Sal, 3 Nov 2026; Dave QA sal-wanted-orders: a poor wage; 30 Nov 2026: three orders from Hob at once and bounties from Edda),
# on the real server code: each NPC offers one order of each slot's kind a game day, says what it wants and how to get it, takes and pays
# every order the pack holds once a day, keeps that through a restart, and has new orders the next day.
#   godot --headless --path . --script res://src/worldgen/tools/test_wanted_order.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TradeScript := preload("res://src/stream/server_trade.gd")

var failures: int = 0
var game_s: float = 100.0
var dir: String = "user://test_wanted_order"
var items


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func give_order(order: Dictionary) -> void:
	for need in order["needs"]:
		items.give_to(1, str(need[0]), int(need[1]))


func clear_order(order: Dictionary) -> void:
	for need in order["needs"]:
		items.take_from(1, str(need[0]), items.count_for(1, str(need[0])))


func new_trade():
	var trade = TradeScript.new()
	trade.items = items
	trade.npcs = {"npcs": {"hob": {"dormant": false, "placed": true, "pos": Vector3(1.0, 10.0, 0.0)}}}
	trade.setup(dir)
	trade.now = func(): return 1000.0
	trade.game_seconds = func(): return game_s
	return trade


func count_begins(lines: Array, start: String) -> int:
	return lines.filter(func(l): return str(l).begins_with(start)).size()


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items._goals_loaded = true   # no goals here: a goal's own small reward would land inside the fills this test measures; test_goals covers goals
	items.peer_connected_hello(1, "wantedkey0001")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	var trade = new_trade()

	# Every order of both lists asks for real items, pays copper, and every non-forage order says how.
	for npc_id in ["hob", "edda"]:
		var cfg: Dictionary = trade._orders_cfg(npc_id)
		check(not cfg.get("orders", []).is_empty(), "%s has orders" % npc_id)

		for order in cfg.get("orders", []):
			for need in order["needs"]:
				check(items.table.number_of(str(need[0])) > 0, "%s's order asks for a real item (%s)" % [npc_id, str(need[0])])

			check(int(order.get("pay", 0)) >= 5 and int(order.get("pay", 0)) <= 50, "%s's order pays 5 to 50 copper (%s)" % [npc_id, str(order)])
			check(str(order.get("kind", "forage")) == "forage" or str(order.get("how", "")) != "", "%s's order says how (%s)" % [npc_id, str(order["needs"])])

	# Edda keeps a weapons stall (Dave 5 Dec 2026, R-SKILLS-TRAINERS: every trainer is a vendor), but her orders stay her bounties (bounties.json), not a shop row.
	check(trade.has_shop("edda") and not (trade._shops["edda"] as Dictionary).has("wanted_orders") and trade._orders_cfg("edda") == trade._bounties["edda"]["wanted_orders"], "Edda's stall leaves her bounties as they were")

	# Hob: three orders today, one of each kind.
	var orders: Array = trade._orders_cfg("hob")["orders"]
	var today: Array = trade.orders_today("hob")
	check(today.size() == 3, "Hob offers three orders today (%s)" % str(today))
	var kinds: Array = today.map(func(i): return str(orders[i].get("kind", "forage")))
	check(kinds == ["forage", "hunt", "make"], "one to gather, one to hunt or fish, one to make (%s)" % str(kinds))

	# Empty pack: he says all three and pays nothing.
	var start: int = items.coins_of(1)
	var said: Array = trade.wanted_order(1, "hob")
	check(said.size() == 3 and count_begins(said, "I want") == 3, "an empty pack hears three orders (%s)" % str(said))
	check(items.coins_of(1) == start, "and is not paid")

	# The hunt order alone in the pack: that one is taken and paid, the other two are said.
	var hunt: Dictionary = orders[today[1]]
	give_order(hunt)
	said = trade.wanted_order(1, "hob")
	check(items.coins_of(1) == start + int(hunt["pay"]), "the hunt order pays %d copper (%s)" % [int(hunt["pay"]), str(said)])
	check(count_begins(said, "Just what I wanted") == 1 and count_begins(said, "I want") == 2, "he thanks for one and says the other two (%s)" % str(said))
	check(items.rep_points(1, "hob") == 1, "one reputation point with Hob")

	for need in hunt["needs"]:
		check(items.count_for(1, str(need[0])) == 0, "he takes the %s" % str(need[0]))

	# The same order again the same day: not paid twice.
	give_order(hunt)
	said = trade.wanted_order(1, "hob")
	check(items.coins_of(1) == start + int(hunt["pay"]) and said.size() == 2, "a second fill of the same order is refused (%s)" % str(said))
	clear_order(hunt)

	# A restart keeps what was filled today.
	trade = new_trade()
	said = trade.wanted_order(1, "hob")
	check(said.size() == 2, "after a restart the hunt order stays filled (%s)" % str(said))

	# The other two together: both paid, then nothing left today.
	var before: int = items.coins_of(1)
	give_order(orders[today[0]])
	give_order(orders[today[2]])
	said = trade.wanted_order(1, "hob")
	check(items.coins_of(1) - before == int(orders[today[0]]["pay"]) + int(orders[today[2]]["pay"]), "both other orders pay at once (%s)" % str(said))
	said = trade.wanted_order(1, "hob")
	check(said.size() == 1 and str(said[0]).contains("Come back tomorrow"), "all done today (%s)" % str(said))

	# Next day: every slot has a new order, and they pay again.
	game_s += 86400.0
	var tomorrow: Array = trade.orders_today("hob")
	check(tomorrow.size() == 3 and tomorrow[0] != today[0] and tomorrow[1] != today[1] and tomorrow[2] != today[2], "the next day has three new orders (%s, %s)" % [str(today), str(tomorrow)])
	give_order(orders[tomorrow[1]])
	before = items.coins_of(1)
	trade.wanted_order(1, "hob")
	check(items.coins_of(1) - before == int(orders[tomorrow[1]]["pay"]), "the next day's hunt order pays again")

	# Edda: two different bounties a day, paid and counted with her.
	var bounties: Array = trade._orders_cfg("edda")["orders"]
	var wanted: Array = trade.orders_today("edda")
	check(wanted.size() == 2 and wanted[0] != wanted[1], "Edda offers two different bounties (%s)" % str(wanted))
	said = trade.wanted_order(1, "edda")
	check(count_begins(said, "I want") == 2, "she says both (%s)" % str(said))
	give_order(bounties[wanted[0]])
	before = items.coins_of(1)
	said = trade.wanted_order(1, "edda")
	check(items.coins_of(1) - before == int(bounties[wanted[0]]["pay"]) and count_begins(said, "Good work") == 1, "a bounty pays %d copper (%s)" % [int(bounties[wanted[0]]["pay"]), str(said)])
	check(items.rep_points(1, "edda") == 1, "one reputation point with Edda")

	items._finish_writer()
	print("test_wanted_order: ", "FAIL (%d)" % failures if failures > 0 else "ok")
	quit(1 if failures > 0 else 0)
