extends RefCounted

# Shop trading (Radar, 2026-10-21, Dave: traders buy at a discount and sell at a markup moved by reputation, charisma and luck).
# data/npcs/shops.json says who trades what; data/items/coins.json "trade" holds every number. The prices are the same number
# for every item (a multiple of its value), so the server sends two multipliers and the client prices what it shows; the server
# prices every deal itself.

const SmithingRules := preload("res://src/shared/smithing_rules.gd")
const TradePrices := preload("res://src/shared/trade_prices.gd")   # the sums the shop window shows too
const Attributes := preload("res://src/shared/attributes.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")   # _write_file and restore_missing: whole-file saves (a hard stop never tears one)
const TALK_RANGE_M := 4.5
const PURSE_EMPTY_SAY := "I've bought all I can for now. Come back in a little while."   # Dave's words, playtest 12 Nov 2026 (TEST-003)
const PRICE_MOVED_SAY := "The prices changed. Look at the new prices."   # multiplayer audit M3: the window is sent again (terrain_server trade_requested)

var items                       # ServerItems
var npcs                        # ServerNpcs
var named_beasts                # ServerNamedBeasts: a guard's named beast bounties (server_named_beasts.gd; set by the server, tests may leave it null)
var beasts                      # ServerBeasts: a beast master's pen animals (stock items with beast_of), handed over on a buy
var send_shop: Callable         # (peer, npc id, title, stock ids, buy_milli, sell_milli, buys kinds, demand ids, demand_milli, stock counts, supply_milli, trader purse)
var game_seconds: Callable      # () -> game clock seconds (restocking runs on game days); unset: the real clock x 24
var now: Callable               # () -> seconds; tests set it
var refuse: Callable            # (peer, npc id, strict) -> "" or what a goblin tribe member says instead of trading (server_tribes.gd refuse; may be invalid)
var dealt: Callable             # (peer, npc id) after a completed purchase or sale (server_tribes.gd note_deal: standing with the tribe; may be invalid)
# A town's warehouse keeper (shop row "warehouse": true, server_town.gd): his list is the warehouse itself (Dave 22 Dec 2026: "he will have a
# complete list of whats in the warehouse with prices"; players buy town goods from him, never take them). All three are set by the town.
var warehouse: Callable         # (npc id) -> {item id: units he sells now}
var warehouse_take: Callable    # (npc id, item id, n) -> units taken out of the warehouse
var warehouse_paid: Callable    # (npc id, copper) the price goes into the town's funds
# The Store Master also buys (Dave 25 Dec 2026: "players can buy and sell stuff to him also"): the town's wants, its spare funds, the goods in.
var warehouse_wants: Callable   # (npc id) -> {item id: units he buys now}
var warehouse_till: Callable    # (npc id) -> copper he may pay
var warehouse_bought: Callable  # (npc id, item id, n, copper) the goods onto the town's pile, the copper out of its funds
var _shops: Dictionary = {}
var _bounties: Dictionary = {}  # data/npcs/bounties.json: daily jobs from NPCs who do not trade (Edda's bounties)
var _sold: Dictionary = {}      # "npc|item" -> [sales (float), time] the trader's weariness of that item
var _state: Dictionary = {}     # npc id -> {"stock": {item id: float on the shelf}, "purse": float copper, "t": game seconds of the last refresh}
var _path: String = ""


func setup(store_dir: String = "") -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/shops.json"))
	_shops = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	var bounties: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/bounties.json"))
	_bounties = bounties if typeof(bounties) == TYPE_DICTIONARY else {}
	_path = store_dir.path_join("trade_state.json") if store_dir != "" else ""

	if items != null:
		items.town_spare = town_spare   # a town pile's note asks how much of it the Store Master can sell (Dave play-test 30 Dec 2026)

	if _path != "":
		ItemsScript.restore_missing(_path)

	if _path != "" and FileAccess.file_exists(_path):
		var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(_path))
		_state = saved.get("traders", {}) if typeof(saved) == TYPE_DICTIONARY else {}


# Shelves and purses go in the same whole save as the player's side of the deal (pack, coins): the deal brings that save forward
# (save_soon), seconds later. Until in_save_set (no world save to join, as in some tests) they are written on their own after every deal.
func save() -> void:
	if items != null:
		items.save_soon()

	if _path == "" or _in_set:
		return

	ItemsScript._write_file(_path, JSON.stringify({"version": 1, "traders": _state}), false)   # whole to a .tmp, then moved over: a hard stop never tears it


var _in_set: bool = false


# trade_state.json joins the world save's file set (server_items.gd set_extras): a hard stop mid-save never keeps a shelf from one save and
# the pack that paid for it from another (it used to be written at once while the pack waited for the next save). Read again the way the
# set reads its files, so a shelf from a save that never finished is read from its .prev. Call after setup, with the items loaded.
func in_save_set(world_items) -> void:
	if _path == "" or world_items == null:
		return

	var saved: Variant = world_items.read_set_file(_path.get_file(), 1)
	_state = saved.get("traders", {}) if typeof(saved) == TYPE_DICTIONARY else {}
	world_items.set_extras[_path.get_file()] = func(): return {"version": 1, "traders": _state.duplicate(true)}
	_in_set = true


func _game_s() -> float:
	return float(game_seconds.call()) if game_seconds.is_valid() else Time.get_unix_time_from_system() * 24.0


# Out of season, stored fruit is dearer both ways (TradePrices.season_mult): the season at the trader's own place (Dave: nothing goes by spawn).
# `get_mult` > 0: the multiple for what he PAYS at that pay multiple (the festival raise capped below the cheapest shelf, TradePrices.festival_get_mult).
func _season_mult(entry: Dictionary, npc_id: String, get_mult: float = 0.0) -> float:
	var gs: float = float(items.game_seconds.call()) if items.game_seconds.is_valid() else 0.0
	return TradePrices.season_mult(entry, items._season_of(_post_of(npc_id)), float(_cfg().get("off_season", 1.0))) \
			* (TradePrices.festival_get_mult(entry, gs, get_mult) if get_mult > 0.0 else TradePrices.festival_mult(entry, gs))   # G9 the Harvest Festival


func _stock_cfg() -> Dictionary:
	return _cfg().get("stock", {})


# [most on the shelf, restock per game day] for one stocked item.
func _rule(npc_id: String, item_id: String) -> Array:
	var rules: Dictionary = _shops.get(npc_id, {}).get("stock_rules", {})
	var rule: Array = rules.get(item_id, [])
	var c: Dictionary = _stock_cfg()
	var r: Array = [float(rule[0]), float(rule[1])] if rule.size() == 2 else [float(c.get("default_max", 8)), float(c.get("default_per_day", 3))]

	if (_shops.get(npc_id, {}).get("no_refill", {}) as Dictionary).has(item_id):
		return [r[0], 0.0]   # a row the town makes (T5): no restock from nothing, only what shelf_add puts on it

	if items != null and items.table.entry(item_id).has("beast_of"):
		return r   # live animals in a pen: her own 2 or 3 (Dave 20 Dec 2026), no shelf_min floor
	# Dave 5 Dec 2026 (R-TRADE-SHELF-MIN): "just give him like 4 of each item for now and he can replenish as he needs".
	return [maxf(r[0], float(c.get("shelf_min", 0))), maxf(r[1], float(c.get("shelf_min_per_day", 0)))]


func _purse_cap(npc_id: String) -> float:
	return float(_shops.get(npc_id, {}).get("purse_cap", _stock_cfg().get("purse_cap_default", 300)))


# Brings a trader's shelf and purse up to date: a full shelf and purse at first sight, then restocking by game days.
func _refresh(npc_id: String) -> Dictionary:
	var now_s: float = _game_s()

	if not _state.has(npc_id):
		var stock: Dictionary = {}

		for id in _shops[npc_id].get("stock", []):
			stock[str(id)] = float(_shops[npc_id].get("start", {}).get(str(id), _rule(npc_id, str(id))[0]))   # start: a shelf not full at first sight

		_state[npc_id] = {"stock": stock, "purse": _purse_cap(npc_id), "t": now_s}

	var st: Dictionary = _state[npc_id]

	for id in _shops[npc_id].get("stock", []):   # town audit 23 Dec 2026: an item added to shops.json after the world began had no shelf row, so it showed 0 for ever
		if not (st["stock"] as Dictionary).has(str(id)):
			st["stock"][str(id)] = float(_shops[npc_id].get("start", {}).get(str(id), _rule(npc_id, str(id))[0]))

	var days: float = maxf((now_s - float(st["t"])) / 86400.0, 0.0)

	if days > 0.0:
		for id in st["stock"]:
			var rule: Array = _rule(npc_id, str(id))
			st["stock"][id] = minf(float(st["stock"][id]) + rule[1] * days, rule[0])

		# The coin floor (town plan "Money", Dave 19 Dec 2026): purse_cap is a floor. A purse under it refills to it; coin over it stays until he spends it.
		if float(st["purse"]) < _purse_cap(npc_id):
			st["purse"] = minf(float(st["purse"]) + float(_shops[npc_id].get("purse_regen_per_day", _stock_cfg().get("purse_regen_default", 100))) * days, _purse_cap(npc_id))
		var bought: Dictionary = st.get("bought", {})

		for id in bought.keys():   # a buy_rules item: his daily want comes back per_day units a game day
			bought[id] = maxf(float(bought[id]) - float(_buy_rule(npc_id, str(id)).get("per_day", 0)) * days, 0.0)

		st["t"] = now_s

	return st


# Daily jobs (Dave 2 Nov 2026, QA sal-wanted-orders; widened 30 Nov 2026, coordinator for Dave's "something fun to do"): an NPC's
# wanted_orders (shops.json for a trader, bounties.json for anyone else) offers one order a game day for each entry of "slots", picked from
# the orders of that kind, the same for everyone; each character fills each order once a day.
func _orders_cfg(npc_id: String) -> Dictionary:
	if has_shop(npc_id) and (_shops[npc_id] as Dictionary).has("wanted_orders"):
		return _shops[npc_id]["wanted_orders"]

	return _bounties.get(npc_id, {}).get("wanted_orders", {})


func _day() -> int:
	return int(floor(_game_s() / 86400.0))


# Today's orders as indices into the order list: slot s takes its kind's orders in turn, one step a day, so a slot never repeats the day before.
func orders_today(npc_id: String) -> Array:
	var cfg: Dictionary = _orders_cfg(npc_id)
	var orders: Array = cfg.get("orders", [])
	var picked: Array = []
	var slots: Array = cfg.get("slots", ["forage"])

	for s in slots.size():
		var of_kind: Array = []

		for i in orders.size():
			if str(orders[i].get("kind", "forage")) == str(slots[s]):
				of_kind.append(i)

		var at: int = posmod(_day() + 1 + s * 3, maxi(of_kind.size(), 1))

		for _try in of_kind.size():   # two slots of one kind never offer the same order
			if not picked.has(of_kind[at]):
				picked.append(of_kind[at])
				break

			at = (at + 1) % of_kind.size()

	return picked


# Town audit 2 T4 (23 Dec 2026): an NPC pays no more for goods than the going rate on a shelf. The going rate is the least any player can
# ever pay for `count` of the item on any trader's shelf that lists it (best buy factor min_sell x supply_min, that trader's season).
# Returns [copper, trader id], or [-1, ""] when no trader sells the item.
func market_cost(item_id: String, count: int) -> Array:
	var row: Dictionary = items.table.entry(item_id)

	if row.is_empty() or row.has("beast_of"):
		return [-1, ""]

	var cheapest: float = float(_cfg().get("min_sell", 1.05)) * float(_stock_cfg().get("supply_min", 0.85))
	var best: Array = [-1, ""]

	for npc_id in _shops:
		if not has_shop(str(npc_id)):
			continue   # a note line in shops.json is not a shop

		var mult: float = cheapest

		if _is_warehouse(str(npc_id)):   # the town's keeper lists all it holds, at 0 while it keeps them: a shelf only when he has them to sell, at the town's price
			_sync_warehouse(str(npc_id))

			if stock_of(str(npc_id), item_id) < count:
				continue

			mult = float(_cfg().get("min_sell", 1.05))

		if not (_shops[npc_id].get("stock", []) as Array).has(item_id):
			continue

		var cost: int = TradePrices.total_to_pay(price_to_pay(TradePrices.shelf_value(row, _season_mult(row, str(npc_id))), mult), TradePrices.shelf_lot(row), count)

		if int(best[0]) < 0 or cost < int(best[0]):
			best = [cost, str(npc_id)]

	return best


# An order's pay today: its listed pay, or the going rate of its goods when every need is on some trader's shelf and that is less.
# Returns [copper, trader id of the cheapest shelf when the going rate set the pay, else ""].
func order_pay(order: Dictionary) -> Array:
	var listed: int = int(order.get("pay", 0))
	var total: int = 0
	var seller: String = ""

	for need in order.get("needs", []):
		var m: Array = market_cost(str(need[0]), int(need[1]))

		if int(m[0]) < 0:
			return [listed, ""]   # work no shelf sells: the full pay

		total += int(m[0])
		seller = str(m[1]) if seller == "" else seller

	return [total, seller] if total < listed else [listed, ""]


func _order_why(seller: String) -> String:
	if seller == "":
		return ""

	var name: String = str(npcs.npcs[seller].get("name", seller)) if npcs != null and npcs.npcs.has(seller) else "A trader"
	return "%s sells those, so I pay no more than the cheapest shelf price." % name


# Asked for today's jobs: every offered order the pack holds is taken and paid (once a day each); the rest are said with how to get them.
# One line per order, for the player's notices.
func wanted_order(peer: int, npc_id: String) -> Array:
	var cfg: Dictionary = _orders_cfg(npc_id)
	var today: Array = orders_today(npc_id)
	var key: String = str(items._peer_key.get(peer, ""))

	if today.is_empty() or key == "":
		return ["I need nothing today."]

	var day: int = _day()
	var jobs: Dictionary = _state.get("_jobs", {})
	var mine: Dictionary = jobs.get(npc_id, {}).get(key, {})
	var done: Array = (mine.get("done", []) as Array).map(func(v): return int(v)) if int(mine.get("day", -1)) == day else []   # JSON reads numbers back as floats, and Array.has(7) does not find 7.0
	var lines: Array = []
	var paid: int = 0

	for index in today:
		var order: Dictionary = cfg["orders"][index]
		var priced: Array = order_pay(order)
		var pay: int = int(priced[0])
		var why: String = _order_why(str(priced[1]))

		if done.has(index):
			continue

		var words: Array = []
		var short: bool = false

		for need in order["needs"]:
			var number: int = items.table.number_of(str(need[0]))
			words.append("%d %s" % [int(need[1]), items.table.sentence_name(number)])

			if items.count_for(peer, str(need[0]), true) < int(need[1]):   # a Maturing stack is not what was asked for (master s3.14)
				short = true

		if short:
			lines.append(("I want %s. I pay %s. %s %s" % [" and ".join(words), items._coin_words(pay), why, str(order.get("how", ""))]).strip_edges().replace("  ", " "))
			continue

		for need in order["needs"]:
			items.take_from(peer, str(need[0]), int(need[1]), true)

		items.add_coins(peer, pay, "trade")
		items.add_rep(peer, npc_id, int(cfg.get("rep", 1)))
		done.append(index)
		paid += 1
		items._goal_event(peer, str(cfg.get("event", "wanted_order")), str(order.get("kind", "forage")))   # goals: "Fill Hob's order", its hunt and make orders, Edda's bounty
		lines.append("%s Here is %s for the %s." % [str(cfg.get("thanks", "Just what I wanted.")), items._coin_words(pay), " and ".join(words)])

	if paid > 0:
		if not jobs.has(npc_id):
			jobs[npc_id] = {}

		jobs[npc_id][key] = {"day": day, "done": done}
		_state["_jobs"] = jobs
		save()

	if lines.is_empty():
		lines.append("You did all my jobs today. Come back tomorrow.")

	return lines


# --- Night watch (Dave 30 Nov 2026, night jobs: something worth staying up for; bounties.json <npc>.watch) ---
# Asked at night, a guard takes a player on watch: stay awake within ring_m of her until dawn. Each game hour kept pays pay_per_h, each
# kills animal a watcher kills within kill_m of her pays kill_pay more; she pays when the watch ends (dawn, asleep, or off post longer than
# away_s real seconds). Reaching dawn with full_h hours kept fires the goal event. One watch a night per character.
# shortcut: the watch and the once-a-night mark live in memory, so a server restart mid-watch drops it unpaid; revisit if players lose pay that way.
const WATCH_TICK_S := 2.0
var _watch: Dictionary = {}       # peer -> {"npc", "key", "night", "last": game s, "kept": game s on post, "away": _clock() first seen off post (0 on post), "kills"}
var _watched: Dictionary = {}     # "npc|character key" -> the night (game day of its dusk) of the last watch taken
var _watch_next_s: float = 0.0
var _watch_off: Dictionary = {}   # character key -> its watch, kept while the player is out of the game (multiplayer audit M4, 23 Dec 2026): it goes on, or is paid, when the key is back


func _watch_cfg(npc_id: String) -> Dictionary:
	return _bounties.get(npc_id, {}).get("watch", {})


func _hour() -> float:
	return fposmod(_game_s(), 86400.0) / 3600.0


# The night a moment belongs to: the game day of the dusk before it (after midnight is still the night before).
func _night_of(cfg: Dictionary) -> int:
	return int(floor((_game_s() - float(cfg.get("dawn_h", 6.0)) * 3600.0) / 86400.0))


func _post_of(npc_id: String) -> Vector3:
	return npcs.npcs[npc_id]["pos"] if npcs != null and npcs.npcs.has(npc_id) else Vector3.INF


# The guard's answer to "Can I keep watch tonight?".
func start_watch(peer: int, npc_id: String) -> String:
	var cfg: Dictionary = _watch_cfg(npc_id)
	var key: String = str(items._peer_key.get(peer, ""))

	if cfg.is_empty() or key == "" or not _post_of(npc_id).is_finite():
		return "No."

	if _watch.has(peer):
		return "You are on watch already. Stay near me and stay awake until dawn."

	var hour: float = _hour()

	if hour < float(cfg.get("start_h", 20.0)) and hour >= float(cfg.get("last_start_h", 2.0)):
		return str(cfg.get("say_not_yet", "Come back at dusk."))

	var night: int = _night_of(cfg)

	if int(_watched.get(npc_id + "|" + key, -1)) == night:
		return str(cfg.get("say_done", "You kept watch tonight already. Come back tomorrow at dusk."))

	_watched[npc_id + "|" + key] = night
	_watch[peer] = {"npc": npc_id, "key": key, "night": night, "last": _game_s(), "kept": 0.0, "away": 0.0, "kills": 0}
	return (str(cfg.get("say_start", "")) % [int(cfg.get("ring_m", 120.0)), items._coin_words(int(cfg.get("pay_per_h", 3))), items._coin_words(int(cfg.get("kill_pay", 8)))]).strip_edges()


# Every frame from the server; looks at the watchers every WATCH_TICK_S.
func watch_tick() -> void:
	var now_s: float = _clock()

	if (_watch.is_empty() and _watch_off.is_empty()) or now_s < _watch_next_s:
		return

	_watch_next_s = now_s + WATCH_TICK_S

	for peer in _watch.keys():
		var w: Dictionary = _watch[peer]
		var cfg: Dictionary = _watch_cfg(str(w["npc"]))

		if not items._peer_pos.has(peer) or str(items._peer_key.get(peer, "")) != str(w["key"]):
			_watch.erase(peer)   # left the game, or the character came back on a new connection: the watch waits by key (below)
			_watch_off[str(w["key"])] = w
			continue

		var g: float = _game_s()
		var spent: float = clampf(g - float(w["last"]), 0.0, 3600.0)
		w["last"] = g
		var post: Vector3 = _post_of(str(w["npc"]))
		var at: Vector3 = items._peer_pos[peer]
		var on_post: bool = post.is_finite() and Vector2(at.x - post.x, at.z - post.z).length() <= float(cfg.get("ring_m", 120.0))

		if items.sleeping_of(peer):
			_watch_end(peer, str(cfg.get("say_asleep", "You fell asleep on watch.")), false)
			continue

		if on_post:
			w["kept"] = float(w["kept"]) + spent
			w["away"] = 0.0
		elif float(w["away"]) == 0.0:
			w["away"] = now_s
			items._say(peer, str(cfg.get("say_back", "Back to your post.")))
		elif now_s - float(w["away"]) > float(cfg.get("away_s", 30.0)):
			_watch_end(peer, str(cfg.get("say_left", "You left the watch.")), false)
			continue

		if _night_of(cfg) != int(w["night"]):   # dawn
			_watch_end(peer, str(cfg.get("say_dawn", "Dawn. The watch is over.")), true)

	_watch_back()


# A watcher back in the game (a rejoin moves the key to a new peer): the watch goes on from now, the time away not kept;
# if dawn came while they were away, the hours kept are paid and it ends.
func _watch_back() -> void:
	for key in _watch_off.keys():
		var peer: int = -1

		for p in items._peer_key:
			if str(items._peer_key[p]) == str(key) and items._peer_pos.has(p):
				peer = int(p)
				break

		if peer < 0 or _watch.has(peer):
			continue

		var w: Dictionary = _watch_off[key]
		_watch_off.erase(key)
		var cfg: Dictionary = _watch_cfg(str(w["npc"]))
		w["last"] = _game_s()
		w["away"] = 0.0
		_watch[peer] = w

		if _night_of(cfg) != int(w["night"]):
			_watch_end(peer, str(cfg.get("say_dawn_away", "Dawn came while you were away.")), false)
		else:
			var name: String = str(npcs.npcs[str(w["npc"])]["name"]) if npcs != null and npcs.npcs.has(str(w["npc"])) else "The guard"
			items._say(peer, "%s: %s" % [name, str(cfg.get("say_back_on", "You are back on watch. Stay near me until dawn."))])


func _watch_end(peer: int, said: String, dawn: bool) -> void:
	var w: Dictionary = _watch[peer]
	_watch.erase(peer)
	var npc_id: String = str(w["npc"])
	var cfg: Dictionary = _watch_cfg(npc_id)
	var hours: int = int(floor(float(w["kept"]) / 3600.0))
	var pay: int = hours * int(cfg.get("pay_per_h", 3)) + int(w["kills"]) * int(cfg.get("kill_pay", 8))
	var name: String = str(npcs.npcs[npc_id]["name"]) if npcs != null and npcs.npcs.has(npc_id) else "The guard"

	if pay > 0:
		items.add_coins(peer, pay, "trade")
		items.add_rep(peer, npc_id, int(cfg.get("rep", 1)))
		said += " Here is %s for %d hours kept." % [items._coin_words(pay), hours] if int(w["kills"]) == 0 else " Here is %s for %d hours kept and %d kills." % [items._coin_words(pay), hours, int(w["kills"])]

	items._say(peer, "%s: %s" % [name, said])

	if dawn and hours >= int(cfg.get("full_h", 4)):
		items._goal_event(peer, str(cfg.get("event", "night_watch")))


# An animal a player killed (server_items make_carcass): a watcher's kill near the post earns kill_pay at the end of the watch.
func watch_kill(peer: int, species: String, at: Vector3) -> void:
	if not _watch.has(peer):
		return

	var w: Dictionary = _watch[peer]
	var cfg: Dictionary = _watch_cfg(str(w["npc"]))
	var post: Vector3 = _post_of(str(w["npc"]))

	if (cfg.get("kills", []) as Array).has(species) and post.is_finite() and Vector2(at.x - post.x, at.z - post.z).length() <= float(cfg.get("kill_m", 400.0)):
		w["kills"] = int(w["kills"]) + 1
		items._say(peer, str(cfg.get("say_kill", "That one will not trouble the town.")))


# --- Goblin thieves (Dave 30 Nov 2026, night jobs; shops.json <trader>.thieves) ---
# Goblins steal only at night (server_goblins.gd). A player who hurts one creeping to a thing or carrying one off (it drops the loot) is owed
# pay per thief by the trader; asked "Any trouble with thieves?", he pays what is owed, else says how to catch one. Kept in trade_state _jobs
# _thieves per character, so it survives a restart. A thief stopped on night watch near the guard also counts as a watch kill.
func thief_stopped(peer: int, species: String, at: Vector3) -> void:
	var key: String = str(items._peer_key.get(peer, ""))

	if key == "":
		return

	var jobs: Dictionary = _state.get("_jobs", {})
	var owed: Dictionary = jobs.get("_thieves", {})
	owed[key] = int(owed.get(key, 0)) + 1
	jobs["_thieves"] = owed
	_state["_jobs"] = jobs
	save()
	watch_kill(peer, species, at)

	for npc_id in _shops:
		if _shops[npc_id] is Dictionary and (_shops[npc_id] as Dictionary).has("thieves"):   # shops.json also holds its "note" string
			items._say(peer, str(_shops[npc_id]["thieves"].get("say_stopped", "")))
			break


func thief_reward(peer: int, npc_id: String) -> Array:
	var cfg: Dictionary = _shops.get(npc_id, {}).get("thieves", {})
	var key: String = str(items._peer_key.get(peer, ""))
	var owed: Dictionary = _state.get("_jobs", {}).get("_thieves", {})
	var count: int = int(owed.get(key, 0))

	if cfg.is_empty() or key == "":
		return ["No trouble here."]

	if count <= 0:
		return [str(cfg.get("say_how", "%s")) % items._coin_words(int(cfg.get("pay", 10)))]

	owed.erase(key)
	save()
	var pay: int = count * int(cfg.get("pay", 10))
	items.add_coins(peer, pay, "trade")
	items.add_rep(peer, npc_id, int(cfg.get("rep", 1)))

	for n in count:
		items._goal_event(peer, str(cfg.get("event", "thief_stopped")))

	return [str(cfg.get("say_paid", "%s")) % [count, items._coin_words(pay)]]


# shops.json buy_rules (Dave 2 Nov 2026, lumber): item id -> {lot, lot_value, per_day}. The trader pays lot_value copper (before his discount) for
# each lot of `lot` units, and takes at most per_day units a game day; his want comes back over the day. Items without a rule sell as before.
func _buy_rule(npc_id: String, item_id: String) -> Dictionary:
	return (_shops.get(npc_id, {}).get("buy_rules", {}) as Dictionary).get(item_id, {})


func buy_room(npc_id: String, item_id: String) -> int:
	var rule: Dictionary = _buy_rule(npc_id, item_id)

	if rule.is_empty():
		return 1 << 30

	return maxi(int(floor(float(rule.get("per_day", 0)) - float(_refresh(npc_id).get("bought", {}).get(item_id, 0.0)) + 0.0001)), 0)


# The vendor buy limit for town goods (town economy E7, docs/design/TOWN_ECONOMY.md "Vendor buy limit for town goods"; Dave 19 Dec 2026):
# the town and the players sell into the same purse, so a trader spends on town goods only the coin above his floor (purse_cap) plus
# coins.json stock.town_refill_share of his daily refill, a game day. The rest of the floor stays for the players. Copper he may still
# spend on town goods today.
func town_budget(npc_id: String) -> int:
	if not has_shop(npc_id):
		return 0

	var st: Dictionary = _refresh(npc_id)

	if int(st.get("town_day", -1)) != _day():
		st["town_day"] = _day()
		st["town_floor_spent"] = 0.0

	var above: float = maxf(float(st["purse"]) - _purse_cap(npc_id), 0.0)
	var regen: float = float(_shops[npc_id].get("purse_regen_per_day", _stock_cfg().get("purse_regen_default", 100)))
	var floor_part: float = maxf(regen * float(_stock_cfg().get("town_refill_share", 0.5)) - float(st["town_floor_spent"]), 0.0)
	return int(floor(minf(above + floor_part, float(st["purse"])) + 0.0001))


# True when the trader buys this kind of good at all (shops.json "buys"): the town sale keeps to the same list as a player's.
func town_buys(npc_id: String, item_id: String) -> bool:
	var kinds: Array = _shops.get(npc_id, {}).get("buys", [])
	var entry: Dictionary = items.table.entry(item_id) if items != null and items.table != null else {}
	return kinds.is_empty() or kinds.has("all") or entry.is_empty() or kinds.has(String(entry.get("kind", ""))) or kinds.has(item_id)


# Books `paid` copper of town goods against the trader's town budget: coin above his floor goes first, then the floor share.
func _note_town_spend(npc_id: String, above_before: float, paid: int) -> void:
	var st: Dictionary = _refresh(npc_id)
	st["town_floor_spent"] = float(st.get("town_floor_spent", 0.0)) + maxf(float(paid) - above_before, 0.0)


# A town manager sells town goods to a trader (server_town.gd, Dave 19 Dec 2026: "the town manager can sell stuff to the vendors to help keep
# them stocked and to put money in the town coffers"): by the item's sale lot, as a player sells (TOWN_ECONOMY.md F2/E1, Dave 19 Dec 2026:
# stone by the lot of 60), at the price a trader pays anyone for a lot (value x coins.json sell_share: the item value is the wholesale price),
# at least 1 copper a lot, whole lots only. Town economy E7: only kinds he buys (town_buys), and no more than his town budget (town_budget)
# and his buy room. No demand drop. A good on his shelf goes on it, up to its shelf size. Returns [count sold, copper paid].
func town_sell(npc_id: String, item_id: String, count: int) -> Array:
	if not has_shop(npc_id) or count <= 0 or items == null:
		return [0, 0]

	if not town_buys(npc_id, item_id):
		return [0, 0]

	var budget: int = town_budget(npc_id)
	var st: Dictionary = _refresh(npc_id)
	var above_before: float = maxf(float(st["purse"]) - _purse_cap(npc_id), 0.0)
	var terms: Array = TradePrices.sell_terms(items.table.entry(item_id), _buy_rule(npc_id, item_id))
	var lot: int = int(terms[0])
	var each_lot: int = TradePrices.lot_to_get(int(terms[1]), float(items._coins_cfg.get("sell_share", 0.5)))

	if each_lot <= 0:
		return [0, 0]

	var lots: int = mini(mini(floori(float(count) / float(lot)), floori(float(budget) / float(each_lot))), floori(float(buy_room(npc_id, item_id)) / float(lot)))
	var sold: int = lots * lot

	if lots <= 0:
		return [0, 0]

	st["purse"] = float(st["purse"]) - float(lots * each_lot)
	_note_town_spend(npc_id, above_before, lots * each_lot)

	if (st["stock"] as Dictionary).has(item_id):
		st["stock"][item_id] = minf(float(st["stock"][item_id]) + float(sold), float(_rule(npc_id, item_id)[0]))

	if not _buy_rule(npc_id, item_id).is_empty():
		var bought: Dictionary = st.get("bought", {})
		bought[item_id] = float(bought.get(item_id, 0.0)) + float(sold)
		st["bought"] = bought

	save()
	return [sold, lots * each_lot]


# Coin paid to a trader for a service with no goods (a town worker's meals, server_town.gd): it goes into his purse (no upper limit: the coin floor).
func pay_in(npc_id: String, copper: int) -> void:
	if not has_shop(npc_id) or copper <= 0:
		return

	var st: Dictionary = _refresh(npc_id)
	st["purse"] = float(st["purse"]) + float(copper)
	save()


# Coin out of a trader's purse for a buy of his own (a town shopkeeper who restocks his shelf in person, town_restock.gd): false when
# the purse holds less.
func pay_out(npc_id: String, copper: int) -> bool:
	if not has_shop(npc_id) or copper < 0:
		return false

	var st: Dictionary = _refresh(npc_id)

	if float(st["purse"]) < float(copper):
		return false

	st["purse"] = float(st["purse"]) - float(copper)
	save()
	return true


# The tools of one class (items.json tool_class: axe, hoe, pickaxe) on the traders' shelves, for a town that buys its workers' tools
# (server_town.gd tool rule, design plan stage 6): [[trader, item id, copper, durability, value]], the most valuable (highest tier) first, the cheapest first among equal tools. The price is
# the shelf price a player pays at the base markup (no reputation or charisma), with the shelf's supply.
func town_tool_offers(tool_class: String) -> Array:
	var out: Array = []

	if items == null or items.table == null:
		return out

	for npc_id in traders():
		for id in _shops[npc_id].get("stock", []):
			var row: Dictionary = items.table.entry(str(id))

			if String(row.get("tool_class", "")) != tool_class or stock_of(npc_id, str(id)) < 1:
				continue

			var price: int = price_to_pay(TradePrices.shelf_value(row, _season_mult(row, npc_id)), float(_cfg().get("sell_markup", 1.3)) * supply(npc_id, str(id)))
			out.append([str(npc_id), str(id), price, int(row.get("durability", 0)), int(row.get("value", 0))])

	if items.stalls != null:
		out.append_array(items.stalls.tool_offers(tool_class))   # players' sales stalls in a town (R-TRADE-SALES-STALL)

	out.sort_custom(func(a, b): return int(a[4]) > int(b[4]) or (int(a[4]) == int(b[4]) and int(a[2]) < int(b[2])))   # equal tools: the cheapest first
	return out


# Lots of one item on the traders' shelves for a town site (server_town.gd stage 8): [[trader, item id, copper a lot, units a lot]], the cheapest
# lot for a unit first. The price is the shelf price at the base markup with the shelf's supply, as town_tool_offers.
func town_item_offers(item_id: String) -> Array:
	var out: Array = []

	if items == null or items.table == null:
		return out

	var row: Dictionary = items.table.entry(item_id)

	for npc_id in traders():
		var lot: int = TradePrices.shelf_lot(row)

		if not (_shops[npc_id].get("stock", []) as Array).has(item_id) or stock_of(npc_id, item_id) < lot:
			continue

		out.append([str(npc_id), item_id, price_to_pay(TradePrices.shelf_value(row, _season_mult(row, npc_id)), float(_cfg().get("sell_markup", 1.3)) * supply(npc_id, item_id)), lot])

	if items.stalls != null:
		out.append_array(items.stalls.item_offers(item_id))   # players' sales stalls in a town (R-TRADE-SALES-STALL)

	out.sort_custom(func(a, b): return float(a[2]) / float(a[3]) < float(b[2]) / float(b[3]))
	return out


# Whether any trader keeps item_id on his shelf list (sold out for now or not): the town's sites leave out a good no one keeps (server_town._no_source).
func town_item_stocked(item_id: String) -> bool:
	for npc_id in traders():
		if (_shops[npc_id].get("stock", []) as Array).has(item_id):
			return true

	return false


# The town buys `count` units off the shelf at `copper` (an offer from town_tool_offers or town_item_offers): the coin goes into his purse.
# False when he has fewer left.
func town_buy(npc_id: String, item_id: String, copper: int, count: int = 1) -> bool:
	if npc_id.begins_with("stall:"):
		return items != null and items.stalls != null and bool(items.stalls.npc_buy(npc_id, item_id, copper, count))   # a player's sales stall: the coin goes into its till

	if not has_shop(npc_id) or stock_of(npc_id, item_id) < count:
		return false

	var st: Dictionary = _refresh(npc_id)
	st["stock"][item_id] = float(st["stock"][item_id]) - float(count)
	st["purse"] = float(st["purse"]) + float(copper)
	save()
	return true


func traders() -> Array:
	return _shops.keys().filter(func(id): return has_shop(str(id)) and not _is_warehouse(str(id)) and not (npcs != null and bool(npcs.npcs.get(str(id), {}).get("visitor", false))))   # the town never buys from or sells to its own warehouse, nor the travelling merchant (G15 slice 2: he is away most days)


# How much of `item_id` the Store Master of town `town_id` sells now (server_town.keeper_stock through `warehouse`): 0 with none to spare,
# and 0 while the town has no Store Master. -1 when it cannot be told (no warehouse hook or no town lookup, as in some tests).
func town_spare(town_id: String, item_id: String) -> int:
	if not warehouse.is_valid() or items == null or not (items.rep_town as Callable).is_valid():
		return -1

	for npc_id in _shops:
		if _is_warehouse(str(npc_id)) and str(items.rep_town.call(str(npc_id))) == town_id:
			return int((warehouse.call(str(npc_id)) as Dictionary).get(item_id, 0))

	return 0


# The Store Master with none of a good to spare (Dave play-test 30 Dec 2026: a town stone pile sent him to her, and she said the stones were all out):
# the town keeps what its builds need and works.warehouse.sell_keep of each good (server_town.keeper_stock), and sells only what is over that.
const TOWN_KEEPS_SAY := "The town needs all it has of that for its own work. I sell only what it can spare; ask again when the crews bring more."


func stock_of(npc_id: String, item_id: String) -> int:
	return int(floor(float(_refresh(npc_id)["stock"].get(item_id, 0.0)) + 0.0001))


func purse_of(npc_id: String) -> int:
	if _is_warehouse(npc_id) and warehouse_till.is_valid():
		return int(warehouse_till.call(npc_id))   # the Store Master pays from the town's spare funds

	return int(floor(float(_refresh(npc_id)["purse"])))


# What the player pays moves with supply: a full shelf is cheaper, an empty one dearer.
func supply(npc_id: String, item_id: String) -> float:
	if _is_warehouse(npc_id):
		return 1.0   # the town's own price: no cheap full shelf, so a buy from him never sells on at a profit

	var c: Dictionary = _stock_cfg()
	var rule: Array = _rule(npc_id, item_id)
	var fill: float = float(_refresh(npc_id)["stock"].get(item_id, 0.0)) / maxf(rule[0], 1.0)
	return clampf(1.0 + (0.5 - fill) * float(c.get("supply_strength", 0.3)), float(c.get("supply_min", 0.85)), float(c.get("supply_max", 1.2)))


# A shop that is not in shops.json, given at run time (a town's innkeeper: town.json inn_staff.shop). Its shelf and purse are kept like any
# trader's (_refresh, trade_state.json).
func add_shop(npc_id: String, row: Dictionary) -> void:
	if not row.is_empty():
		_shops[npc_id] = row.duplicate(true)


# T5 inn rows (Town_Trades_Design.md 7.2): the refill switch of one shelf row. Off: the row restocks only from goods made in town
# (shelf_add). Switched on: the shelf is brought up to date first, so the time before restocks at the old rate (none). Switched off: no refill for
# the time before either, so a restart (switches not saved) grants nothing.
func set_refill(npc_id: String, item_id: String, on: bool) -> void:
	if not has_shop(npc_id):
		return

	var off: Dictionary = _shops[npc_id].get("no_refill", {})

	if on:
		_refresh(npc_id)   # the time before restocks at the old rate (none)
		off.erase(item_id)
	else:
		off[item_id] = true   # no look first: the time since the last look gets no refill either, for every row switched off (a restart sets the unsaved switches again)

	_shops[npc_id]["no_refill"] = off


# Whole units the shelf row still takes before it is full (0 for no shop or a row it does not stock).
func shelf_room(npc_id: String, item_id: String) -> int:
	if not has_shop(npc_id) or not (_shops[npc_id].get("stock", []) as Array).has(item_id):
		return 0

	return maxi(floori(_rule(npc_id, item_id)[0] - float(_refresh(npc_id)["stock"].get(item_id, 0.0))), 0)


# Puts up to n made units on the shelf row, up to its most; returns how many went on.
func shelf_add(npc_id: String, item_id: String, n: int) -> int:
	var put: int = mini(n, shelf_room(npc_id, item_id))

	if put > 0:
		var st: Dictionary = _refresh(npc_id)
		st["stock"][item_id] = float(st["stock"].get(item_id, 0.0)) + float(put)

	return put


# Takes up to n whole units of item_id off the shelf (a town staff member's drink at the inn, TownEvening); returns how many came off.
func shelf_take(npc_id: String, item_id: String, n: int) -> int:
	if not has_shop(npc_id) or n <= 0:
		return 0

	var st: Dictionary = _refresh(npc_id)
	var take: int = mini(n, maxi(floori(float(st["stock"].get(item_id, 0.0)) + 0.0001), 0))

	if take > 0:
		st["stock"][item_id] = float(st["stock"][item_id]) - float(take)

	return take


# The most the shelf row of item_id holds (0 for no shop or a row it does not stock).
func shelf_most(npc_id: String, item_id: String) -> int:
	if not has_shop(npc_id) or not (_shops[npc_id].get("stock", []) as Array).has(item_id):
		return 0

	return int(_rule(npc_id, item_id)[0])


func has_shop(npc_id: String) -> bool:
	return typeof(_shops.get(npc_id, null)) == TYPE_DICTIONARY


func _is_warehouse(npc_id: String) -> bool:
	return has_shop(npc_id) and bool(_shops[npc_id].get("warehouse", false))


# A warehouse keeper's list and shelf from the warehouse now. A kind once listed stays on the list (at 0 when none is for sale), so the
# window's row numbers never shift under an open window.
func _sync_warehouse(npc_id: String) -> void:
	if not _is_warehouse(npc_id) or not warehouse.is_valid():
		return

	var held: Dictionary = warehouse.call(npc_id)
	var list: Array = _shops[npc_id].get("stock", [])
	var add: Array = held.keys()
	add.sort()

	for id in add:
		if not list.has(str(id)):
			list.append(str(id))

	_shops[npc_id]["stock"] = list

	if warehouse_wants.is_valid():
		var wants: Array = (warehouse_wants.call(npc_id) as Dictionary).keys()
		wants.sort()
		_shops[npc_id]["buys"] = wants   # the goods the town buys, by item id

	var st: Dictionary = _refresh(npc_id)

	for id in list:
		st["stock"][str(id)] = float(maxi(int(held.get(id, 0)), 0))


func _cfg() -> Dictionary:
	return items._coins_cfg.get("trade", {})


# What the player pays per unit of value (>= min_sell) and what the trader pays per unit of value (<= max_buy), as multiples.
func multipliers(peer: int, npc_id: String) -> Dictionary:
	var c: Dictionary = _cfg()
	var rank_index: int = items.rank_step(items.rep_points(peer, npc_id))   # ranks from Stranger: Trusted +3, Hated -2 (G7 slice 2: dislike costs at the counter)
	var charisma: float = Attributes.offset(float(items.attributes_of(peer).get("charisma", Attributes.NEUTRAL)))   # attributes are 0 to 100, 50 average: the steps are per 5 points
	var shift: float = float(rank_index) * float(c.get("rep_step", 0.04)) + charisma * float(c.get("charisma_step", 0.01)) + Attributes.offset(items.luck_of(peer)) * float(c.get("luck_strength", 0.04)) * float(c.get("luck_share", 0.25))
	var sell: float = maxf(float(c.get("sell_markup", 1.3)) - shift, float(c.get("min_sell", 1.05)))
	var buy: float = minf(float(c.get("buy_discount", 0.55)) + shift, float(c.get("max_buy", 0.9)))
	var port: float = float(_shops.get(npc_id, {}).get("port_mult", 1.0))   # G12 port factor (shops.json): goods brought over the sea fetch more
	if port > 1.0:   # but never above the cheapest any shelf charges (min_sell x supply_min), so no buy-at-Hob, sell-at-port loop (trade_prices.gd)
		buy = maxf(buy, minf(buy * port, float(c.get("min_sell", 1.05)) * float(_stock_cfg().get("supply_min", 0.85)) - 0.0125))
	return {"pay": sell, "get": buy, "shift": shift}


func _clock() -> float:
	return float(now.call()) if now.is_valid() else Time.get_unix_time_from_system()


# 1.0 for an item the trader has not been selling lately, falling with each unit you sell, to the floor.
func demand(npc_id: String, item_id: String) -> float:
	var c: Dictionary = _cfg().get("demand", {})
	var rec: Array = _sold.get("%s|%s" % [npc_id, item_id], [0.0, 0.0])
	var n: float = maxf(float(rec[0]) - float(c.get("recover_per_min", 4.0)) * (_clock() - float(rec[1])) / 60.0, 0.0)
	return clampf(1.0 - n * float(c.get("drop_per_sale", 0.03)), float(c.get("floor", 0.3)), 1.0)


func _note_sale(npc_id: String, item_id: String, count: int) -> void:
	var c: Dictionary = _cfg().get("demand", {})
	var key: String = "%s|%s" % [npc_id, item_id]
	var rec: Array = _sold.get(key, [0.0, 0.0])
	var n: float = maxf(float(rec[0]) - float(c.get("recover_per_min", 4.0)) * (_clock() - float(rec[1])) / 60.0, 0.0)
	_sold[key] = [n + float(count), _clock()]


func price_to_pay(value: int, mult: float) -> int:
	return TradePrices.lot_to_pay(value, mult)


func price_to_get(value: int, mult: float, life: float = 1.0) -> int:
	return TradePrices.lot_to_get(value, mult, life)


# The trader's window: the player is close enough to talk and the NPC trades.
func open(peer: int, npc_id: String) -> bool:
	if not has_shop(npc_id) or not _near(peer, npc_id) or not send_shop.is_valid():
		return false

	_sync_warehouse(npc_id)

	var no: String = str(refuse.call(peer, npc_id, true)) if refuse.is_valid() else ""

	if no != "":
		items._say(peer, no)
		return false

	items.redenominate(peer)   # at a trader the purse becomes the fewest coins (Dave, 14 Nov 2026); sent again after each deal

	var m: Dictionary = multipliers(peer, npc_id)
	var shop: Dictionary = _shops[npc_id]
	var ids: PackedStringArray = PackedStringArray()

	for id in shop.get("stock", []):
		if items.table.number_of(str(id)) > 0:
			ids.append(str(id))

	var kinds: PackedStringArray = PackedStringArray()

	for k in shop.get("buys", []):
		kinds.append(str(k))

	var tired_ids: PackedStringArray = PackedStringArray()
	var tired: PackedInt32Array = PackedInt32Array()

	for key in _sold:
		var parts: PackedStringArray = str(key).split("|")

		if parts[0] == npc_id and demand(npc_id, parts[1]) < 0.999:
			tired_ids.append(parts[1])
			tired.append(int(round(demand(npc_id, parts[1]) * 1000.0)))

	var counts: PackedInt32Array = PackedInt32Array()
	var supply_milli: PackedInt32Array = PackedInt32Array()

	for id in ids:
		counts.append(stock_of(npc_id, id))
		supply_milli.append(int(round(supply(npc_id, id) * 1000.0)))

	send_shop.call(peer, npc_id, str(shop.get("title", "Trade")), ids, int(round(float(m["pay"]) * 1000.0)), int(round(float(m["get"]) * 1000.0)), kinds, tired_ids, tired, counts, supply_milli, purse_of(npc_id))
	var shown_supply: Dictionary = {}
	var shown_demand: Dictionary = {}

	for i in ids.size():
		shown_supply[ids[i]] = float(supply_milli[i]) / 1000.0

	for i in tired_ids.size():
		shown_demand[tired_ids[i]] = float(tired[i]) / 1000.0

	for p in _shown.keys():
		if not items._peer_pos.has(p):
			_shown.erase(p)   # left the game

	_shown[peer] = {"npc": npc_id, "pay": float(m["pay"]), "get": float(m["get"]), "supply": shown_supply, "demand": shown_demand}
	return true


# Multiplayer audit M3 (23 Dec 2026): another player's deal can move the price after this window was sent. A deal goes on at
# today's price, unless that price is worse for the player than the window showed by more than PRICE_MOVED (then the window is sent again).
const PRICE_MOVED := 0.10
var _shown: Dictionary = {}   # peer -> {"npc", "pay", "get", "supply": {id: shown supply}, "demand": {id: shown demand, 1.0 when not listed}}


func _price_moved(peer: int, npc_id: String, item_id: String, mult_now: float, buy: bool) -> bool:
	var s: Dictionary = _shown.get(peer, {})

	if str(s.get("npc", "")) != npc_id:
		return false   # no window seen for this trader (a test, or a deal from the server itself)

	if buy:
		if not (s["supply"] as Dictionary).has(item_id):
			return false

		return mult_now > float(s["pay"]) * float(s["supply"][item_id]) * (1.0 + PRICE_MOVED)

	return mult_now < float(s["get"]) * float((s["demand"] as Dictionary).get(item_id, 1.0)) * (1.0 - PRICE_MOVED)


func _near(peer: int, npc_id: String) -> bool:
	var at: Variant = items.position_of(peer)

	if at == null or not npcs.npcs.has(npc_id):
		return false

	var npc: Dictionary = npcs.npcs[npc_id]
	return not npc["dormant"] and npc["placed"] and not bool(npc.get("away", false)) and Vector2(npc["pos"].x - at.x, npc["pos"].z - at.z).length() <= TALK_RANGE_M   # away (the travelling merchant off his hours): no deal through a window left open


# kind 0 buy: a = index into the shop's stock list as opened; kind 1 sell: a = pack slot. Returns a short text for the player.
# After a deal of the player's own the window they saw is out of date by that deal: the check waits for the window sent after it.
func deal(peer: int, npc_id: String, kind: int, a: int, count: int) -> String:
	var coins: int = items.coins_of(peer) if items != null else 0
	var said: String = _deal(peer, npc_id, kind, a, count)

	if items != null and items.coins_of(peer) != coins:
		_shown.erase(peer)

	return said


func _deal(peer: int, npc_id: String, kind: int, a: int, count: int) -> String:
	if not has_shop(npc_id):
		return ""

	if not _near(peer, npc_id):   # out of talk range with the window still open: say so rather than nothing (TEST-003). Usually the player's distance: Hob is held near his post (npcs.json test_hold, busy round it) unless the NPC AI is down (unwell: he sits)
		return "You are too far from %s to trade. Close this window and go closer." % str(npcs.npcs.get(npc_id, {}).get("name", "the trader"))

	var no: String = str(refuse.call(peer, npc_id, false)) if refuse.is_valid() else ""

	if no != "":
		return no   # a goblin tribe turned on this player, or the trader went into its cave, with the window still open

	count = clampi(count, 1, 999 if kind == 0 else 65535)   # a buy: at most 999 a click; a sale: "All" sells the whole stack (stacks reach 10,000)
	var inv = items.inventory_of(peer)

	if inv == null:
		return ""

	var town_goods: bool = _is_warehouse(npc_id)

	if town_goods:
		if kind != 0 and (kind != 1 or not warehouse_bought.is_valid()):
			return "He only buys and sells the town's goods, one stack at a time."

		_sync_warehouse(npc_id)

	var m: Dictionary = multipliers(peer, npc_id)
	var shop: Dictionary = _shops[npc_id]

	if kind == 3:
		return _sell_extras(peer, npc_id, inv)

	if kind == 0:
		var ids: Array = []

		for id in shop.get("stock", []):
			if items.table.number_of(str(id)) > 0:
				ids.append(str(id))

		if a < 0 or a >= ids.size():
			return ""

		var number: int = items.table.number_of(str(ids[a]))
		var row: Dictionary = items.table.entry(str(ids[a]))
		var each: int = price_to_pay(TradePrices.shelf_value(row, _season_mult(row, npc_id)), float(m["pay"]) * supply(npc_id, str(ids[a])))   # a lot's price (one unit for most goods)
		if _price_moved(peer, npc_id, str(ids[a]), float(m["pay"]) * supply(npc_id, str(ids[a])), true):
			return PRICE_MOVED_SAY

		var shelf_lot: int = TradePrices.shelf_lot(row)   # cheap goods are sold by the lot, as he buys them (coordinator ruling for Dave, 23 Nov 2026)
		var shelf: int = stock_of(npc_id, str(ids[a]))

		if shelf <= 0:
			return TOWN_KEEPS_SAY if town_goods else "He has none left."

		var beast: bool = row.has("beast_of") and beasts != null   # a live animal from the pen: one at a time, never into the pack
		count = mini(count, shelf)

		if beast:
			count = 1
			var why: String = beasts.check_buy(peer, npc_id, str(ids[a]))

			if why != "":
				return why
		else:
			count = mini(count, items._fit(peer, inv, number, count))

		if count <= 0:
			return "You cannot carry any more."

		var cost: int = TradePrices.total_to_pay(each, shelf_lot, count)

		if items.coins_of(peer) < cost:
			return "You cannot afford that."

		if town_goods:   # the goods come out of the warehouse, in person at his desk; fewer there than his list said: only those
			count = int(warehouse_take.call(npc_id, str(ids[a]), count)) if warehouse_take.is_valid() else 0

			if count <= 0:
				return TOWN_KEEPS_SAY

			cost = TradePrices.total_to_pay(each, shelf_lot, count)

		items.take_coins(peer, cost)
		var st: Dictionary = _refresh(npc_id)
		st["stock"][str(ids[a])] = float(st["stock"][str(ids[a])]) - float(count)

		if town_goods:
			if warehouse_paid.is_valid():
				warehouse_paid.call(npc_id, cost)   # the town's coin, not a till
		else:
			st["purse"] = float(st["purse"]) + float(cost)   # the coin goes into his till (no upper limit: the coin floor)

		save()
		if beast:
			beasts.give(peer, npc_id, str(ids[a]))
		else:
			items._gain_source = "trade"
			items.give(peer, number, count)
			items._gain_source = items.SRC_PICKUP
		items._goal_event(peer, "bought")   # ADD-19: a purchase from a trader's shelf

		if dealt.is_valid():
			dealt.call(peer, npc_id)
		if beast:
			return "Bought the %s for %s. It follows you to your Food bowl." % [items.table.sentence_name(number), items._coin_words(cost)]

		return "Bought %d %s for %s." % [count, items.table.sentence_name(number), items._coin_words(cost)]

	if a < 0 or a >= inv.slot_count or inv.numbers[a] == 0:
		return ""

	if kind == 2:
		return _repair_deal(peer, npc_id, inv, a, float(m["pay"]))

	var number2: int = inv.numbers[a]
	var entry: Dictionary = items.table.entry(items.table.id_of(number2))
	var kinds: Array = shop.get("buys", [])

	if not kinds.has("all") and not kinds.has(str(entry.get("kind", ""))) and not kinds.has(items.table.id_of(number2)):   # a kind, or one item id
		return "The trader does not buy that."

	if inv.inst_of(a).has("bag"):   # a sale ends the item, so a bag that holds anything is refused, never sold with its contents (master s3.9 rule 3)
		return "Empty the bag first."
	if inv.maturing_at(a):   # a sealed batch is sold only once Ready (master s3.14 [D14])
		return "That is still maturing."

	var life: float = 1.0
	var durability: int = inv.max_durability(a)

	if durability > 0:
		life = clampf(1.0 - float(inv.wear[a]) / float(durability), 0.0, 1.0)

	if items.table.shelf_units(number2) > 0:
		life = minf(life, items.table.freshness(number2, inv.wear[a]))

	count = mini(count, inv.counts[a])
	var item_id: String = items.table.id_of(number2)
	var brule: Dictionary = _buy_rule(npc_id, item_id)
	var terms: Array = TradePrices.sell_terms(entry, brule, SmithingRules.value_mult(inv.inst_of(a)) * _season_mult(entry, npc_id, float(m["get"])))   # craftsmanship raises it (master s2.9 item 3); a lot (Dave 1 Nov: sell_lot, one price per lot, a single stone pays nothing) or his own buy rule
	var lot: int = int(terms[0])
	var value: int = int(terms[1])

	if not brule.is_empty():   # this trader's daily limit for the item (shops.json buy_rules)
		count = mini(count, buy_room(npc_id, item_id))

		if count <= 0:
			return "He has all the %s he wants for now. Come back in a little while." % (items.table.sentence_name(number2))

	if town_goods:   # the Store Master buys only what the town is short of
		count = mini(count, int((warehouse_wants.call(npc_id) as Dictionary).get(item_id, 0)))

		if count <= 0:
			return "The town has all the %s it needs for now." % items.table.sentence_name(number2)

	var left_over: int = count % lot if lot > 1 else 0

	if lot > 1:
		count -= count % lot

		if count <= 0:
			return _lot_say(entry, number2, lot, brule.is_empty())
	var base_demand: float = demand(npc_id, item_id)

	if _price_moved(peer, npc_id, item_id, float(m["get"]) * base_demand, false):
		return PRICE_MOVED_SAY

	var drop: float = float(_cfg().get("demand", {}).get("drop_per_sale", 0.03))
	var floor_d: float = float(_cfg().get("demand", {}).get("floor", 0.3))

	var st2: Dictionary = _refresh(npc_id)
	var till: int = purse_of(npc_id)
	# Each unit sold lowers the price of the next; the trader can only pay what is in his purse (TradePrices.sale, the window's estimate too).
	var made: Array = TradePrices.sale(value, lot, count, float(m["get"]), base_demand, drop, floor_d, life, till)
	var paid_for: int = int(made[0])
	var total: int = int(made[1])

	if paid_for <= 0:   # his purse is spent (it refills purse_regen_per_day a game day, one real hour)
		return PURSE_EMPTY_SAY if till < price_to_get(value, float(m["get"]), life) else "That is worth nothing."

	count = paid_for

	if town_goods:
		warehouse_bought.call(npc_id, item_id, count, total)   # the town's coin and pile, not a till or a shelf
	else:
		st2["purse"] = float(st2["purse"]) - float(total)

	if not town_goods and st2["stock"].has(item_id):   # what he stocks goes back on the shelf
		st2["stock"][item_id] = minf(float(st2["stock"][item_id]) + float(count), _rule(npc_id, item_id)[0])

	if not brule.is_empty():
		var bought: Dictionary = st2.get("bought", {})
		bought[item_id] = float(bought.get(item_id, 0.0)) + float(count)
		st2["bought"] = bought

	save()
	_note_sale(npc_id, item_id, floori(float(count) / float(maxi(lot, 1))))   # demand falls a lot at a time (a bowl of berries is one sale, not 250)
	var before: Array = items._snapshot(inv)
	inv.counts[a] -= count

	if inv.counts[a] <= 0:
		inv.clear_slot(a)

	items._gain_quiet = true
	items._send_changes(peer, inv, before)
	items._gain_quiet = false
	items._dirty = true
	items.add_coins(peer, total, "trade")
	items._goal_event(peer, "sold")   # the starter goal "Sell to Hob"

	if dealt.is_valid():
		dealt.call(peer, npc_id)
	var lot_note: String = " %d left. %s" % [left_over, _lot_say(entry, number2, lot, brule.is_empty())] if left_over > 0 else ""
	return "Sold %d %s for %s.%s" % [count, items.table.sentence_name(number2), items._coin_words(total), lot_note]


# What he says about the lot he buys `entry` in: "He buys stones 60 at a time.", or by its name (items.json lot_name: berries by the bowl of
# 250, Dave 2 Dec 2026). `named`: false under his own buy rule, whose lot is not the item's.
func _lot_say(entry: Dictionary, number: int, lot: int, named: bool) -> String:
	var lot_name: String = str(entry.get("lot_name", "")) if named else ""

	if lot_name != "":
		return "He buys %s by the %s, %d to a %s." % [items.table.sentence_name(number), lot_name, lot, lot_name]

	return "He buys %s %d at a time." % [items.table.sentence_name(number) + "s", lot]


# kind 3, "Would you like to buy my extra stuff?" (Dave 2026-10-22): one click sells every pack stack of the kinds coins.json
# trade.sell_extras lists that the trader buys and that is worth less than valuable_from copper each. Tools, weapons, coins, gear,
# clothing, kits and anything worth more are never swept. Each stack is an ordinary sale (same prices, demand and purse limits).
func _sell_extras(peer: int, npc_id: String, inv) -> String:
	var rule: Dictionary = _cfg().get("sell_extras", {})
	var kinds: Array = rule.get("kinds", ["material", "food", "medicine"])
	var below: int = int(rule.get("valuable_from", 50))
	var buys: Array = _shops[npc_id].get("buys", [])
	var before_coins: int = items.coins_of(peer)
	var sold: int = 0
	var refused: String = ""
	var moved: bool = false
	var kept: int = 0   # kinds he took only part of, or none, because his purse ran dry or he had his fill: the rest stays in the pack

	for slot in range(inv.slot_count):
		if slot >= inv.slot_count:
			break   # a sale emptied the end of a grown pack and trim() gave those slots back (test_trade_action_fuzz)

		if inv.numbers[slot] == 0 or inv.is_fav(slot):   # QA #174: a favourite is never swept
			continue

		var entry: Dictionary = items.table.entry(items.table.id_of(inv.numbers[slot]))
		var item_kind: String = str(entry.get("kind", ""))

		if not kinds.has(item_kind) or str(entry.get("tool_class", "")) != "" or int(entry.get("value", 0)) >= below:
			continue

		if not buys.has("all") and not buys.has(item_kind):
			continue

		var number_before: int = inv.counts[slot]
		var swept_id: String = items.table.id_of(inv.numbers[slot])
		var said: String = _deal(peer, npc_id, 1, slot, 65535)   # not deal(): the window seen still holds for the next stacks
		var gone: bool = slot >= inv.slot_count or inv.numbers[slot] == 0   # sold out, the slot maybe given back by trim()

		if said != "" and (gone or inv.counts[slot] < number_before):
			sold += 1

			if str(_shown.get(peer, {}).get("npc", "")) == npc_id:
				_shown[peer]["demand"][swept_id] = demand(npc_id, swept_id)   # this sweep's own sale is not a price change for the next stack of that item

			if not gone and inv.counts[slot] >= int(TradePrices.sell_terms(entry, _buy_rule(npc_id, items.table.id_of(inv.numbers[slot])), SmithingRules.value_mult(inv.inst_of(slot)))[0]):
				kept += 1   # a whole lot or more is still there: he stopped short
		elif said == PURSE_EMPTY_SAY or said.contains("Come back in a little while"):
			refused = said
			kept += 1
		elif said == PRICE_MOVED_SAY:   # M3: that stack's price fell since the window; it stays
			moved = true

	if sold == 0:   # a spent purse or a day's limit is said as itself, not as "nothing to sell" (TEST-003)
		return PRICE_MOVED_SAY if moved else (refused if refused != "" else "You have no extra stuff he will buy.")

	var rest: String = "" if kept == 0 else " He could not take it all (his purse, or he has his fill), so the rest stays in your pack."
	rest += " Some prices changed, so those stay in your pack." if moved else ""
	return "Sold %d kinds of extra stuff for %s.%s" % [sold, items._coin_words(items.coins_of(peer) - before_coins), rest]


# What a smith asks to mend the tool in a pack slot (0 = nothing to mend, or a disposable tool: master s2.2 rules 1-3). `most` is its current
# maximum durability (Inventory.max_durability; 0 = the row's).
func repair_cost(number: int, item_wear: int, pay_mult: float, most: int = 0) -> int:
	var entry: Dictionary = items.table.entry(items.table.id_of(number))
	var durability: int = most if most > 0 else int(entry.get("durability", 0))
	var value: int = int(entry.get("value", 0))

	if durability <= 0 or item_wear <= 0 or value <= 0 or SmithingRules.disposable(entry):
		return 0

	var used: float = clampf(float(item_wear) / float(durability), 0.0, 1.0)
	return maxi(int(ceil(float(value) * float(_cfg().get("repair", {}).get("rate", 0.4)) * used * pay_mult - 0.0001)), 1)


func _repair_deal(peer: int, npc_id: String, inv, slot: int, pay_mult: float) -> String:
	if not bool(_shops[npc_id].get("repairs", false)):
		return "He does not mend tools."

	var cost: int = repair_cost(inv.numbers[slot], inv.wear[slot], pay_mult, inv.max_durability(slot))

	if cost <= 0:
		return "That needs no mending."

	if items.coins_of(peer) < cost:
		return "You cannot afford that."

	var name_of: String = items.table.sentence_name(inv.numbers[slot])
	items.take_coins(peer, cost)
	var before: Array = items._snapshot(inv)
	inv.wear[slot] = 0
	items._send_changes(peer, inv, before)
	items._dirty = true
	var st: Dictionary = _refresh(npc_id)
	st["purse"] = float(st["purse"]) + float(cost)   # no upper limit (the coin floor)
	save()
	return "%s Your %s is as good as new for %s." % [str(_cfg().get("repair", {}).get("say_done", "Mended.")), name_of, items._coin_words(cost)]
