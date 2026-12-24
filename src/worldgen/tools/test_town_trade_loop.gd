extends SceneTree

# The town people and trade, end to end (coordinator 23 Nov 2026: "the same way" as cooking and farming), through the real ServerItems,
# ServerNpcs, ServerDialogue and ServerTrade, with restarts:
#   1. no buy and sell straight back at a gain, for every good every trader stocks, any stack size, from a full or an empty shelf, at the
#      best standing a character can reach (rank, charisma, luck), with the rounding (coordinator ruling for Dave, 23 Nov 2026);
#   2. goods sold by the lot are bought by the lot too: a stack of stones off Hob's shelf costs its share of a lot's price, not a copper a stone;
#   3. what the shop window shows (TradePrices, the sums dialogue_view.gd uses) is what the server charges and pays;
#   4. every deal moves coin and goods between the player and the trader and nothing else: no copper or item made or lost, a full pack refused
#      before anything moves, a spent purse refused, a sold out shelf refused;
#   5. two players at one trader: the last axe goes to one of them, the other is told, nothing doubled;
#   6. a line dropped mid-trade and mid-talk: no deal is left half done, the player comes back to the same purse and pack;
#   7. a restart keeps the trader's shelf and purse and the player's pack and coin;
#   8. training (Dave: 1 to 24 by use, a trainer for 25 to 49; 3 Dec 2026: "you must reach 24"): before 24 Hob and Edda say the player is not ready
#      yet and take nothing; at 24 Hob's lesson takes its stones once and lifts Trades to 25; it is not offered again until it can be given; it is not offered without the stones; Edda offers the sword lesson from the start (R-SKILLS-OPEN);
#      two players train at once; a restart keeps the lesson and its cooldown. The skill rules themselves are the survival thread's (test_skills).
#   godot --headless --path . --script res://src/worldgen/tools/test_town_trade_loop.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TradeScript := preload("res://src/stream/server_trade.gd")
const NpcsScript := preload("res://src/stream/server_npcs.gd")
const DialogueScript := preload("res://src/stream/server_dialogue.gd")
const TradePrices := preload("res://src/shared/trade_prices.gd")
const SkillWeb := preload("res://src/shared/skill_web.gd")
const Net := preload("res://src/stream/terrain_net.gd")

const DIR := "user://test_town_trade_loop"
const KEYS := ["townloop-key-01", "townloop-key-02"]

var failures: int = 0
var items
var npcs
var talk
var trade
var gclock: Array = [100000.0]
var said: Dictionary = {}   # peer -> the last line said to them
var notes: Array = []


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
	items.send_notice = func(_p, t): notes.append(str(t))
	items.ground_height = func(_x, _z): return 10.0
	items.game_seconds = func(): return gclock[0]
	items.setup(ItemTableScript.load_default(), DIR)
	items._goals_loaded = true   # no goal rewards: they would move the coin this test counts
	items.gather_pace_ms = 0

	for k in KEYS.size():
		items.peer_connected_hello(k + 1, KEYS[k])
		items.report_position(k + 1, Vector3(0.0, 10.0, 0.0))

	npcs = NpcsScript.new()
	npcs.hour_now = func(): return 12.5
	npcs.ground_height = func(_x, _z): return 10.0
	npcs.player_positions = func(): return items.peer_positions()
	npcs.setup(DIR)

	for i in 4:
		npcs.tick(0.2)

	talk = DialogueScript.new()
	talk.items = items
	talk.npcs = npcs
	talk.hour_now = func(): return 12.5
	talk.send_say = func(peer, _id, _name, text, _voice, choices, ends): said[peer] = {"text": str(text), "choices": Array(choices), "ends": ends}
	trade = TradeScript.new()
	trade.items = items
	trade.npcs = npcs
	trade.game_seconds = func(): return gclock[0]
	trade.send_shop = func(_p, _n, _t, _ids, _pay, _get, _buys, _ti, _tm, _st, _su, _tp): pass
	trade.setup(DIR)
	talk.trade = trade
	talk.setup(DIR)


func save_all() -> void:
	items._dirty = true
	items.save()
	items._finish_writer()
	trade.save()


func restart() -> void:
	save_all()
	make()


func near(peer: int, npc_id: String) -> void:
	for i in 6:   # an NPC is placed when a player comes close (ServerNpcs wakes what players are near)
		var at: Vector3 = npcs._anchor(npcs.npcs[npc_id])   # where he stands, or will be placed
		items.report_position(peer, Vector3(at.x + 1.0, 10.0, at.z))

		if bool(npcs.npcs[npc_id]["placed"]) and not bool(npcs.npcs[npc_id]["dormant"]):
			return

		npcs.tick(0.2)


func coins(peer: int = 1) -> int:
	return items.coins_of(peer)


func count(id: String, peer: int = 1) -> int:
	return items.count_for(peer, id)


func empty_pack(peer: int = 1) -> void:
	var inv = items.inventory_of(peer)

	for s in inv.slot_count:
		inv.clear_slot(s)


func entry(id: String) -> Dictionary:
	return items.table.entry(id)


func stock_index(npc_id: String, id: String) -> int:
	var ids: Array = []

	for s in trade._shops[npc_id].get("stock", []):
		if items.table.number_of(str(s)) > 0:
			ids.append(str(s))

	return ids.find(id)


func buy(peer: int, npc_id: String, id: String, n: int) -> String:
	return trade.deal(peer, npc_id, 0, stock_index(npc_id, id), n)


func sell(peer: int, npc_id: String, id: String, n: int) -> String:
	return trade.deal(peer, npc_id, 1, items.inventory_of(peer).numbers.find(items.table.number_of(id)), n)


# Open the talk with an NPC and pick the choice labelled `label` ("" opens only); -> whether that choice was there.
func choose(peer: int, npc_id: String, label: String) -> bool:
	near(peer, npc_id)
	talk._last_msec.clear()
	talk.talk(peer, npc_id, -1)

	if label == "":
		return true

	var at: int = (said.get(peer, {}).get("choices", []) as Array).find(label)

	if at < 0:
		return false

	talk._last_msec.clear()
	talk.talk(peer, npc_id, at)
	return true


# The next answer in a talk already open (choose opened it): picks `label` from the line last shown.
func pick(peer: int, npc_id: String, label: String) -> bool:
	var at: int = (said.get(peer, {}).get("choices", []) as Array).find(label)

	if at < 0:
		return false

	talk._last_msec.clear()
	talk.talk(peer, npc_id, at)
	return true


func offered(peer: int, npc_id: String, label: String) -> bool:
	near(peer, npc_id)
	talk._last_msec.clear()
	talk.talk(peer, npc_id, -1)
	var there: bool = (said.get(peer, {}).get("choices", []) as Array).has(label)
	talk.peer_left(peer)   # walk away without choosing
	return there


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	make()
	near(1, "hob")
	check(npcs.npcs.has("hob") and bool(npcs.npcs["hob"]["placed"]), "Hob is at his stall")
	no_gain_part()
	lots_part()
	conservation_part()
	two_players_part()
	dropped_line_part()
	training_part()
	print("test_town_trade_loop: ", "FAIL (%d)" % failures if failures > 0 else "ok")
	quit(1 if failures > 0 else 0)


# 1. At the best standing anyone reaches and the cheapest shelf, what a stack costs is never under what the same stack sells back for.
func no_gain_part() -> void:
	var key: String = KEYS[0]
	items._characters[key]["luck"] = 100
	items._characters[key]["attributes"] = {"charisma": 100}

	for npc_id in trade._shops:
		if typeof(trade._shops[npc_id]) != TYPE_DICTIONARY:
			continue

		items.add_rep(1, str(npc_id), 1000)   # Trusted, the top rank

	var cfg: Dictionary = trade._cfg()
	var supply_min: float = float(cfg.get("stock", {}).get("supply_min", 0.85))
	var checked: int = 0
	var gains: Array = []

	for npc_id in trade._shops:
		if typeof(trade._shops[npc_id]) != TYPE_DICTIONARY:
			continue

		var m: Dictionary = trade.multipliers(1, str(npc_id))
		check(float(m["get"]) <= float(cfg.get("max_buy", 0.9)) and float(m["pay"]) >= float(cfg.get("min_sell", 1.05)), "%s at the top standing pays %.3f and charges %.3f, within max_buy and min_sell" % [npc_id, float(m["get"]), float(m["pay"])])

		for id in trade._shops[npc_id].get("stock", []):
			var row: Dictionary = entry(str(id))

			if row.is_empty():
				continue

			var lot: int = TradePrices.shelf_lot(row)
			var each_buy: int = trade.price_to_pay(int(row.get("value", 0)), float(m["pay"]) * supply_min)
			var terms: Array = TradePrices.sell_terms(row, trade._buy_rule(str(npc_id), str(id)))
			var each_sell: int = trade.price_to_get(int(terms[1]), float(m["get"]))

			for n in [1, 2, lot - 1, lot, lot + 1, 2 * lot - 1, 2 * lot, 3 * lot + 7, 999]:
				if n <= 0:
					continue

				checked += 1
				var cost: int = TradePrices.total_to_pay(each_buy, lot, n)
				var back: int = each_sell * floori(float(n) / float(int(terms[0])))

				if back > cost:
					gains.append("%s %s x%d: costs %d, sells for %d" % [npc_id, id, n, cost, back])

	check(checked > 100 and gains.is_empty(), "no stack of any stocked good sells back for more than it cost (%d stacks; gains: %s)" % [checked, str(gains.slice(0, 5))])

	# Winter fuel (winter life plan, 22 Dec 2026): Firewood and Log pay half again in winter (not Charcoal), but a trader asks the winter price
	# all year, so wood bought off any shelf out of winter never sells back in winter for more (coordinator: no buy-summer, sell-winter loop).
	var fuel_checked: int = 0
	var fuel_gains: Array = []

	for npc_id in trade._shops:
		if typeof(trade._shops[npc_id]) != TYPE_DICTIONARY:
			continue

		var m: Dictionary = {"pay": float(cfg.get("min_sell", 1.05)), "get": float(cfg.get("max_buy", 0.9))}   # the bounds any standing reaches, not only today's

		for id in trade._shops[npc_id].get("stock", []):
			var row: Dictionary = entry(str(id))

			if not row.has("winter_mult"):
				continue

			for season in ["spring", "summer", "autumn", "winter"]:
				fuel_checked += 1
				var ask: int = trade.price_to_pay(TradePrices.shelf_value(row, TradePrices.season_mult(row, season, 1.0)), float(m["pay"]) * supply_min)
				var terms: Array = TradePrices.sell_terms(row, trade._buy_rule(str(npc_id), str(id)), TradePrices.season_mult(row, "winter", 1.0))
				var back: int = trade.price_to_get(int(terms[1]), float(m["get"]))
				var lots: int = maxi(int(terms[0]), 1)
				var lot: int = TradePrices.shelf_lot(row)

				if back * floori(999.0 / float(lots)) > TradePrices.total_to_pay(ask, lot, 999):
					fuel_gains.append("%s %s bought in %s at %d a lot, sold in winter at %d" % [npc_id, id, season, ask, back])

	check(fuel_checked > 0 and fuel_gains.is_empty(), "winter fuel bought in any season never sells in winter for more (%d checks; %s)" % [fuel_checked, str(fuel_gains)])
	check(is_equal_approx(TradePrices.season_mult(entry("firewood"), "winter", 1.0), 1.5) and is_equal_approx(TradePrices.season_mult(entry("firewood"), "summer", 1.0), 1.0), "firewood pays 1.5x in winter, 1x in summer")

	# Review of the follow-up to #2887: a winter fuel row must pay more copper in winter, not only a larger multiple (a lot of 8 Charcoal at
	# value 1 rounded to 2 and still paid 1 copper a lot). Stranger standing (get 0.55) and the best (0.9).
	var flat: Array = []

	for id in ["firewood", "log", "charcoal"]:
		var row: Dictionary = entry(id)

		if not row.has("winter_mult"):
			continue

		for get_m in [0.55, 0.9]:
			var paid: Array = []

			for season in ["summer", "winter"]:
				var t: Array = TradePrices.sell_terms(row, {}, TradePrices.season_mult(row, season, 1.0))
				paid.append(int(TradePrices.sale(int(t[1]), int(t[0]), int(t[0]) * 10, get_m, 1.0, 0.0, 0.3, 1.0, 100000)[1]))

			if paid[1] <= paid[0]:
				flat.append("%s at get %.2f: summer %d, winter %d" % [id, get_m, paid[0], paid[1]])

	check(flat.is_empty(), "every winter fuel row pays more copper in winter (%s)" % str(flat))

	# And for real at Hob, at the top standing: a lot of sticks (60, so the shelf is topped up past its 40 first) and a rope, bought from a
	# full shelf and sold straight back.
	near(1, "hob")
	items.add_coins(1, 500)

	for good in [["stick", 60], ["rope", 1]]:
		trade._refresh("hob")["stock"][good[0]] = float(good[1]) + 1.0   # a full shelf: the cheapest it charges
		var before: int = coins()
		var got_said: String = buy(1, "hob", str(good[0]), int(good[1]))
		var sold_said: String = sell(1, "hob", str(good[0]), int(good[1]))
		check(count(str(good[0])) == 0 and got_said.begins_with("Bought") and sold_said.begins_with("Sold"), "%d %s bought and sold back (%s / %s)" % [good[1], good[0], got_said, sold_said])
		check(coins() <= before, "and the purse is not fuller (%d -> %d)" % [before, coins()])
	empty_pack()
	items.take_coins(1, coins())
	items._characters[key]["luck"] = 50
	items._characters[key]["attributes"] = {"charisma": 50}
	items._characters[key]["rep"] = {}


# 2. Hob's stones, sticks and plant fibre go by the lot both ways.
func lots_part() -> void:
	near(1, "hob")
	items.add_coins(1, 100)
	var m: Dictionary = trade.multipliers(1, "hob")

	for id in ["stone", "stick", "plant_fibre"]:
		if stock_index("hob", id) < 0:
			continue

		var lot: int = TradePrices.shelf_lot(entry(id))
		trade._refresh("hob")["stock"][id] = trade._rule("hob", id)[0]   # a full shelf
		var shelf: int = trade.stock_of("hob", id)
		var each: int = trade.price_to_pay(int(entry(id).get("value", 0)), float(m["pay"]) * trade.supply("hob", id))
		var want: int = mini(shelf - 1, lot)
		var had: int = coins()
		var said_buy: String = buy(1, "hob", id, want)
		var paid: int = had - coins()
		check(want > 1 and count(id) == want and paid == TradePrices.total_to_pay(each, lot, want), "%d %s off Hob's shelf cost %d copper, their share of %d for %d (%s)" % [want, id, paid, each, lot, said_buy])
		check(paid <= 2, "a stack of %s costs a copper or two, not one a piece (%d)" % [id, paid])
		var one_had: int = coins()
		buy(1, "hob", id, 1)
		check(one_had - coins() == 1, "a single %s still costs the smallest coin, 1 copper" % id)
		empty_pack()

	items.take_coins(1, coins())


# 3, 4 and 7. Deals move coin and goods between the player and the trader only; the window's sums are the server's; a restart keeps both sides.
func conservation_part() -> void:
	near(1, "hob")
	items.add_coins(1, 300)
	var m: Dictionary = trade.multipliers(1, "hob")

	# Buy an axe: the window's price is what is taken; the coin goes into his purse; the axe off his shelf into the pack.
	var axe_shelf: int = trade.stock_of("hob", "stone_axe")
	var shown: int = TradePrices.total_to_pay(TradePrices.lot_to_pay(int(entry("stone_axe").get("value", 0)), float(m["pay"]) * trade.supply("hob", "stone_axe")), TradePrices.shelf_lot(entry("stone_axe")), 1)
	var purse_before: int = trade.purse_of("hob")
	var had: int = coins()
	buy(1, "hob", "stone_axe", 1)
	var paid: int = had - coins()
	check(paid == shown and paid > 0, "the axe costs what the window shows (%d, shown %d)" % [paid, shown])
	check(count("stone_axe") == 1 and trade.stock_of("hob", "stone_axe") == axe_shelf - 1, "the axe leaves his shelf for the pack")
	check(trade.purse_of("hob") - purse_before == paid, "the copper goes into his purse, over its floor too (the coin floor)")

	# Sell it back: the window's price for it is what is paid, out of his purse.
	var slot: int = items.inventory_of(1).numbers.find(items.table.number_of("stone_axe"))
	var quote: int = TradePrices.lot_to_get(TradePrices.sell_terms(entry("stone_axe"), {})[1], float(m["get"]) * trade.demand("hob", "stone_axe"), 1.0 - float(items.inventory_of(1).wear[slot]) / float(maxi(items.inventory_of(1).max_durability(slot), 1)))
	purse_before = trade.purse_of("hob")
	had = coins()
	sell(1, "hob", "stone_axe", 1)
	check(coins() - had == quote and purse_before - trade.purse_of("hob") == quote, "sold back it pays what the window shows (%d, shown %d), out of his purse" % [coins() - had, quote])
	check(count("stone_axe") == 0, "and the axe is gone from the pack")

	# A pack too heavy to carry more (a pack grows, so weight is what fills it): refused before any copper moves or the shelf changes.
	var inv = items.inventory_of(1)
	inv.add(items.table.number_of("iron_ingot"), 5000)
	check(items._fit(1, inv, items.table.number_of("stone_knife"), 1) == 0, "the pack is loaded past what the player can carry")

	var full_shelf: int = trade.stock_of("hob", "stone_knife")
	had = coins()
	var full_said: String = buy(1, "hob", "stone_knife", 1)
	check(full_said == "You cannot carry any more." and coins() == had and trade.stock_of("hob", "stone_knife") == full_shelf, "a full pack is told it cannot carry more; nothing moves (%s)" % full_said)
	empty_pack()

	# Too poor: refused, nothing moves.
	items.take_coins(1, coins())
	var poor_said: String = buy(1, "hob", "stone_knife", 1)
	check(poor_said == "You cannot afford that." and count("stone_knife") == 0 and trade.stock_of("hob", "stone_knife") == full_shelf, "with no copper the knife stays on the shelf (%s)" % poor_said)

	# A spent purse: refused, the goods stay in the pack.
	trade._refresh("hob")["purse"] = 0.0
	items.give_to(1, "stone_knife", 1)
	var spent_said: String = sell(1, "hob", "stone_knife", 1)
	check(spent_said == TradeScript.PURSE_EMPTY_SAY and count("stone_knife") == 1 and coins() == 0, "a spent purse buys nothing and says so (%s)" % spent_said)

	# Sold out: refused.
	trade._refresh("hob")["stock"]["stone_axe"] = 0.0
	items.add_coins(1, 100)
	had = coins()
	check(buy(1, "hob", "stone_axe", 1) == "He has none left." and coins() == had, "a sold out shelf sells nothing")

	# A restart: both sides kept, to the copper.
	gclock[0] += 600.0   # a game hour's restock and purse refill comes back the same either side of the restart
	var keep: Array = [trade.stock_of("hob", "stone_knife"), trade.stock_of("hob", "stone_axe"), trade.purse_of("hob"), coins(), count("stone_knife")]
	restart()
	var back: Array = [trade.stock_of("hob", "stone_knife"), trade.stock_of("hob", "stone_axe"), trade.purse_of("hob"), coins(), count("stone_knife")]
	check(back == keep, "a restart keeps his shelf and purse and the player's coin and pack (%s -> %s)" % [str(keep), str(back)])
	empty_pack()
	items.take_coins(1, coins())


# 5. Two players and one axe left.
func two_players_part() -> void:
	trade._refresh("hob")["stock"]["stone_axe"] = 1.0
	near(1, "hob")
	near(2, "hob")
	items.add_coins(1, 100)
	items.add_coins(2, 100)
	var total_before: int = coins(1) + coins(2) + trade.purse_of("hob")
	var a: String = buy(1, "hob", "stone_axe", 1)
	var b: String = buy(2, "hob", "stone_axe", 1)
	check(count("stone_axe", 1) + count("stone_axe", 2) == 1 and trade.stock_of("hob", "stone_axe") == 0, "the last axe goes to one of them (%s / %s)" % [a, b])
	check(b == "He has none left." and coins(2) == 100, "the other is told and keeps their copper")
	check(coins(1) + coins(2) + trade.purse_of("hob") == total_before, "no copper made or lost between them and Hob")
	empty_pack(1)
	empty_pack(2)
	items.take_coins(1, coins(1))
	items.take_coins(2, coins(2))


# 6. A line dropped mid-trade and mid-talk.
func dropped_line_part() -> void:
	near(1, "hob")
	items.add_coins(1, 100)
	choose(1, "hob", "")   # the talk is open
	var keep: Array = [coins(), count("stone_knife"), trade.stock_of("hob", "stone_knife"), trade.purse_of("hob")]
	talk.peer_left(1)
	trade_peer_left(1)
	items.peer_left(1)
	items.peer_connected_hello(1, KEYS[0])
	near(1, "hob")
	check([coins(), count("stone_knife"), trade.stock_of("hob", "stone_knife"), trade.purse_of("hob")] == keep, "back on a new line: the same purse, pack, shelf and his purse")
	talk._last_msec.clear()
	said.erase(1)
	talk.talk(1, "hob", 0)   # a choice from the old talk, never reopened
	check(not said.has(1), "a choice from the talk before the drop is ignored")
	check(buy(1, "hob", "stone_knife", 1).begins_with("Bought"), "and trading goes on as before")
	empty_pack()
	items.take_coins(1, coins())

	# What he says against what happens: Hob's firewood job pays only for firewood still in the pack when the player says "I have your firewood."
	check(choose(1, "hob", "Can I help with anything?") and str(said[1]["text"]).contains("three firewood"), "Hob asks for three firewood")
	items.give_to(1, "firewood", 3)
	near(1, "hob")
	check(choose(1, "hob", "About the firewood..."), "he reminds of the firewood")   # the hand-over sits under the reminder (Hob shows at most 9 answers at once)
	var at: int = (said[1]["choices"] as Array).find("I have your firewood.")
	check(at >= 0, "with the firewood in the pack he offers to take it")
	items.take_from(1, "firewood", 3)   # dropped or sold while the talk stands open
	talk._last_msec.clear()
	talk.talk(1, "hob", at)
	check(coins() == 0 and count("roast_forage") == 0, "picked after the firewood is gone, nothing is paid (%d copper, %d roasts)" % [coins(), count("roast_forage")])
	items.give_to(1, "firewood", 3)
	check(choose(1, "hob", "About the firewood..."), "asked again")
	talk._last_msec.clear()
	talk.talk(1, "hob", (said[1]["choices"] as Array).find("I have your firewood."))
	check(count("firewood") == 0 and coins() == 5 and count("roast_forage") == 2, "with it in the pack: the three bolts taken, five copper and two roasts paid, as he says (%s)" % str(said[1]["text"]))
	empty_pack()
	items.take_coins(1, coins())


func trade_peer_left(_peer: int) -> void:
	pass   # ServerTrade keeps nothing per connection: a deal is one request, all or nothing


# 8. Training at Hob and Edda (trainer types, Dave 5 Dec 2026, R-SKILLS-TRAINERS: Hob the Craftsman, Edda the Weapons Trainer).
func training_part() -> void:
	var cfg: Dictionary = items._skills_cfg
	var lesson: String = "Teach me a craft."
	var crafting: Callable = func(peer: int) -> float: return SkillWeb.effective(cfg, "crafting", items._skill_records(peer))
	empty_pack(1)
	check(crafting.call(1) < 24.0, "a new player's Crafting is under 24 (%.1f)" % crafting.call(1))
	items.give_to(1, "stone", 3)
	# Dave 3 Dec 2026: "you must reach 24. if you go to a trainer early he will tell you you are not ready yet. come back when you have some experience"
	check(choose(1, "hob", lesson) and str(said[1]["text"]).begins_with("You are not ready yet."), "before 24 Hob says the player is not ready yet (%s)" % str(said.get(1, {}).get("text", "")))
	check(count("stone") == 3 and int(items._skill_records(1).get("crafting", {}).get("t", 0)) == 0 and crafting.call(1) < 24.0, "and takes nothing and trains nothing")
	empty_pack(1)

	for peer in [1, 2]:
		var row: Dictionary = items._skill_records(peer).get("crafting", {})
		row["p"] = SkillWeb.units_for(cfg, "crafting", 24.0)   # worked up to the top of Basic
		items._skill_records(peer)["crafting"] = row

	check(not offered(1, "hob", lesson), "at 24, without the stones Hob does not offer the lesson")
	items.give_to(1, "stone", 3)
	items.give_to(2, "stone", 3)
	check(offered(1, "hob", lesson), "with three stones he offers it")
	check(choose(1, "hob", lesson) and (said[1]["choices"] as Array) == ["Crafting.", "Never mind."], "the Craftsman's lessons list Crafting only (%s)" % str(said.get(1, {}).get("choices", [])))
	check(pick(1, "hob", "Crafting.") and str(said[1]["text"]).contains("stones"), "the player takes the lesson (%s)" % str(said.get(1, {}).get("text", "")))
	check(count("stone") == 0, "the three stones are taken, once")
	check(absf(crafting.call(1) - 25.0) < 0.01, "Crafting jumps to 25 (%.2f)" % crafting.call(1))
	check(SkillWeb.cap_of(cfg, "crafting", items._skill_records(1)) == 50, "and can now rise by use to 49")
	offered(2, "hob", lesson)   # the first talk is Hob's greeting to a stranger; the lesson is on his usual list after it
	var second: bool = choose(2, "hob", lesson) and pick(2, "hob", "Crafting.")
	check(second and count("stone", 2) == 0 and absf(crafting.call(2) - 25.0) < 0.01, "a second player takes the same lesson at once and gets the same")
	items.give_to(1, "stone", 3)
	check(not offered(1, "hob", lesson), "Hob does not offer a second lesson: a Craftsman teaches only to 25")
	check(count("stone") == 3, "and takes nothing")
	var rec: Dictionary = (items._skill_records(1).get("crafting", {}) as Dictionary).duplicate()
	restart()
	var rec2: Dictionary = items._skill_records(1).get("crafting", {})
	check(int(rec2.get("t", 0)) == int(rec.get("t", -1)) and is_equal_approx(float(rec2.get("tlast", 0.0)), float(rec.get("tlast", 1.0))) and absf(crafting.call(1) - 25.0) < 0.01, "a restart keeps the lesson, its time and Crafting at 25")
	check(not offered(1, "hob", "Teach me the trade."), "the general Trades skill is not taught: it rises by use")

	# Edda the Weapons Trainer teaches every weapon skill, each only at 24 (R-SKILLS-OPEN: all open at 1).
	var fight: String = "Teach me to fight."
	check(SkillWeb.unlocked(cfg, "swordplay", items._skill_records(1)), "Swordplay is open to a new player")
	check(choose(1, "edda", fight) and str(said[1]["text"]).begins_with("You are not ready yet.") and SkillWeb.effective(cfg, "spear", items._skill_records(1)) < 24.0, "at 1 Edda says the player is not ready yet")

	for skill in ["swordplay", "spear"]:
		var row2: Dictionary = items._skill_records(1).get(skill, {})
		row2["p"] = SkillWeb.units_for(cfg, skill, 24.0)
		items._skill_records(1)[skill] = row2

	check(offered(1, "edda", fight), "at 24 Edda offers a lesson")
	check(choose(1, "edda", fight) and (said[1]["choices"] as Array) == ["Spear.", "Swordplay.", "Never mind."], "only the weapon skills at 24 are listed, Spear and Swordplay (%s)" % str(said.get(1, {}).get("choices", [])))
	check(pick(1, "edda", "Swordplay.") and absf(SkillWeb.effective(cfg, "swordplay", items._skill_records(1)) - 25.0) < 0.01, "Swordplay jumps to 25 (%.2f)" % SkillWeb.effective(cfg, "swordplay", items._skill_records(1)))
	check(choose(1, "edda", fight) and (said[1]["choices"] as Array) == ["Spear.", "Never mind."], "then the Spear lesson is still there (%s)" % str(said.get(1, {}).get("choices", [])))
	check(pick(1, "edda", "Spear.") and absf(SkillWeb.effective(cfg, "spear", items._skill_records(1)) - 25.0) < 0.01, "and Spear jumps to 25 too")
	check(choose(1, "edda", fight) and str(said[1]["text"]).begins_with("You are not ready yet."), "with no other weapon skill at 24 she says not ready yet")
