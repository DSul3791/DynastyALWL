extends SceneTree

# Hob's board limit (Dave 2 Nov 2026, QA sal-lumber-vs-picking C): data/npcs/shops.json buy_rules. Hob takes at most per_day boards a
# game day and wants more again the next day. Items without a rule are unchanged. The price is the items.json value (town economy E2, Dave
# 19 Dec 2026, Q1: a Plank is worth 2, so he pays about a copper a plank).
# And he buys anything in the pack (R-TRADE-BUYS-ALL): picked berries by the lot, a weapon.
#   godot --headless --path . --script res://src/worldgen/tools/test_trade_buy_rules.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TradeScript := preload("res://src/stream/server_trade.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var dir: String = "user://test_trade_buy_rules"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items._goals_loaded = true   # no goals here: a goal's own reward (coins) would change the amounts this test checks; test_goals covers goals (protocol 119 lifted the `after` lock)
	items.peer_connected_hello(1, "buyruleskey01")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	items._characters["buyruleskey01"]["luck"] = 50   # neutral (0 to 100)
	items.set_attribute(1, "charisma", 50)
	var trade = TradeScript.new()
	trade.items = items
	trade.npcs = {"npcs": {"hob": {"dormant": false, "placed": true, "pos": Vector3(1.0, 10.0, 0.0)}}}
	trade.setup(dir)
	var game: Array = [0.0]
	trade.now = func(): return 1000.0
	trade.game_seconds = func(): return game[0]
	trade.send_shop = func(_peer, _npc, _title, _ids, _pay, _got, _buys, _tired_ids, _tired, _stock, _supply, _till): pass
	check(trade.open(1, "hob"), "Hob's stall opens")
	var rule: Dictionary = trade._buy_rule("hob", "lumber")
	check(int(rule.get("per_day", 0)) > 0, "Planks have a daily limit (%s)" % str(rule))
	var per_day: int = int(rule["per_day"])
	var board: int = items.table.number_of("lumber")

	# A whole day's limit and more: he takes per_day, pays about a copper each.
	items.give_to(1, "lumber", per_day + 12)
	var start: int = items.coins_of(1)
	var said: String = trade.deal(1, "hob", 1, items.inventory_of(1).numbers.find(board), per_day + 12)
	var paid: int = items.coins_of(1) - start
	check(items.count_for(1, "lumber") == 12, "he takes only per_day boards (%d left; %s)" % [items.count_for(1, "lumber"), said])
	check(paid >= per_day / 2 and paid <= per_day + 2, "about a copper a plank (%d copper for %d)" % [paid, per_day])

	# The same day: no more.
	said = trade.deal(1, "hob", 1, items.inventory_of(1).numbers.find(board), 12)
	check(items.count_for(1, "lumber") == 12 and said.find("all the") >= 0, "the same day he wants no more (%s)" % said)

	# Next game day: he buys again.
	game[0] += 86400.0
	said = trade.deal(1, "hob", 1, items.inventory_of(1).numbers.find(board), 12)
	check(items.count_for(1, "lumber") == 0, "a day later he buys again (%s)" % said)

	# Stones (no rule) still sell in their lots.
	check(trade._buy_rule("hob", "stone").is_empty(), "stones have no board rule")

	# Anything in the pack (Dave 2 Dec 2026, R-TRADE-BUYS-ALL): berries go by the bowl, 250 small berries to a bowl; Hob pays about 2 copper a
	# bowl and sells one for about 5 (gathered.json value 4, sell_lot 250, lot_name "bowl"), and he buys a weapon too.
	var berry: int = items.table.number_of("raspberries")
	var season: Array = ["summer"]   # raspberries' and blueberries' season, at Hob's own place (server_items season_at)
	items.season_at = func(_pos): return season[0]
	check(int(items.table.entry("raspberries").get("sell_lot", 0)) == 250 and int(items.table.entry("cherries").get("sell_lot", 0)) == 20, "a bowl holds 250 raspberries or 20 cherries")
	items.give_to(1, "raspberries", 200)
	said = trade.deal(1, "hob", 1, items.inventory_of(1).numbers.find(berry), 200)
	check(items.count_for(1, "raspberries") == 200 and said.contains("by the bowl, 250"), "fewer than a bowl do not sell (%s)" % said)
	items.give_to(1, "raspberries", 310)
	start = items.coins_of(1)
	said = trade.deal(1, "hob", 1, items.inventory_of(1).numbers.find(berry), 510)
	check(items.coins_of(1) - start == 4 and items.count_for(1, "raspberries") == 10, "two bowls of raspberries sell for 2 copper each, 10 left over (%s)" % said)
	var shop_ids: Array = (trade._shops["hob"]["stock"] as Array).filter(func(id): return items.table.number_of(str(id)) > 0)
	items.add_coins(1, 50)
	trade._refresh("hob")["stock"]["blueberries"] = 500.0   # a full shelf
	start = items.coins_of(1)
	said = trade.deal(1, "hob", 0, shop_ids.find("blueberries"), 250)
	check(start - items.coins_of(1) == 5 and items.count_for(1, "blueberries") == 250, "a bowl of blueberries off his shelf costs 5 copper (%s)" % said)

	# Out of season (autumn) stored berries are dearer both ways (coins.json trade.off_season): a bowl pays 3 and costs 7.
	season[0] = "autumn"
	start = items.coins_of(1)
	said = trade.deal(1, "hob", 1, items.inventory_of(1).numbers.find(items.table.number_of("blueberries")), 250)
	check(items.coins_of(1) - start == 3 and items.count_for(1, "blueberries") == 0, "in autumn a bowl of blueberries sells for 3 copper (%s)" % said)
	trade._refresh("hob")["stock"]["blueberries"] = 500.0
	start = items.coins_of(1)
	said = trade.deal(1, "hob", 0, shop_ids.find("blueberries"), 250)
	check(start - items.coins_of(1) == 7, "and costs 7 off his shelf (%s)" % said)
	season[0] = "summer"
	items.give_to(1, "wooden_club", 1)
	said = trade.deal(1, "hob", 1, items.inventory_of(1).numbers.find(items.table.number_of("wooden_club")), 1)
	check(said.begins_with("Sold") and items.count_for(1, "wooden_club") == 0, "he buys a weapon (%s)" % said)

	# Town goods (town economy E7, Dave 19 Dec 2026): the town gets the full value (coins.json sell_share 1.0), but a trader spends on town
	# goods only the coin above his floor (purse_cap 300) plus half his daily refill (100), so the players keep the rest of his purse.
	game[0] += 86400.0
	trade._refresh("hob")["purse"] = 300.0
	check(trade.town_budget("hob") == 50, "at his floor Hob has 50 copper a day for town goods (%d)" % trade.town_budget("hob"))
	var town_deal: Array = trade.town_sell("hob", "log", 100, int(items.table.entry("log").get("value", 0)))
	check(int(town_deal[0]) == floori(50.0 / float(items.table.entry("log").get("value", 1))) and int(town_deal[1]) <= 50, "the town sells him only what that buys (%s)" % str(town_deal))
	check(trade.town_budget("hob") == 50 - int(town_deal[1]), "and the rest of his floor stays for the players (%d)" % trade.town_budget("hob"))
	trade._refresh("hob")["purse"] = 400.0
	check(trade.town_budget("hob") == 100 + 50 - int(town_deal[1]), "coin above his floor is his to spend on town goods (%d)" % trade.town_budget("hob"))
	check(not trade.town_buys("wren", "log") and trade.town_buys("hob", "log"), "a trader takes town goods only of the kinds he buys")
	items._finish_writer()
	print("test_trade_buy_rules: ", "FAIL (%d)" % failures if failures > 0 else "ok")
	quit(1 if failures > 0 else 0)
