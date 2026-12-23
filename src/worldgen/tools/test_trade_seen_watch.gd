extends SceneTree

# Multiplayer audit 23 Dec 2026 (server_trade.gd):
# M3: another player's deal moves a price after the window was sent. The deal goes on at today's price, unless that price is worse
#     for the player than the window showed by more than PRICE_MOVED: then it is refused and the window is sent again.
# M4: a night watch is kept by character key. A rejoin on a new connection keeps the watch; a watcher out of the game over dawn is
#     paid for the hours kept when the key is back.
#   godot --headless --path . --script res://src/worldgen/tools/test_trade_seen_watch.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TradeScript := preload("res://src/stream/server_trade.gd")

var failures: int = 0
var day0: float = 10.0 * 86400.0
var game_s: float = 0.0
var real_s: float = 1000.0
var items
var trade
var said: Array = []


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func run_to(day: int, hour: float) -> void:
	var to: float = day0 + float(day) * 86400.0 + hour * 3600.0

	while game_s < to:
		game_s = minf(game_s + 600.0, to)
		real_s += 2.5
		trade.watch_tick()


func _init() -> void:
	var dir: String = "user://test_trade_seen_watch"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items._goals_loaded = true
	var lines: Array = said
	items.send_notice = func(_p, text): lines.append(str(text))
	items.peer_connected_hello(1, "seenkey00001")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	items.vitals_of(1)["weight"] = 0.0
	trade = TradeScript.new()
	trade.items = items
	trade.npcs = {"npcs": {"hob": {"name": "Hob", "dormant": false, "placed": true, "pos": Vector3(1.0, 10.0, 0.0)}, "edda": {"name": "Edda", "pos": Vector3(0.0, 10.0, 0.0)}}}
	trade.setup(dir)
	trade.now = func(): return real_s
	trade.game_seconds = func(): return game_s
	trade.send_shop = func(_a, _b, _c, _d, _e, _f, _g, _h, _i, _j, _k, _l): pass

	# M3 buy: another player empties a shelf, so the price rises.
	items.add_coins(1, 2000, "test")
	items._carry_cfg = {}   # no carry limit here (carry rules have their own tests)
	var ids: Array = []

	for id in trade._shops["hob"].get("stock", []):
		if items.table.number_of(str(id)) > 0:
			ids.append(str(id))

	var pick: int = -1

	for i in ids.size():
		if trade.stock_of("hob", ids[i]) >= 4 and not items.table.entry(ids[i]).has("beast_of"):
			pick = i
			break

	check(pick >= 0, "Hob has a shelf of 4 or more")
	trade._refresh("hob")["stock"][ids[pick]] = float(trade._rule("hob", ids[pick])[0])   # full shelf: the lowest price
	trade.open(1, "hob")
	trade._refresh("hob")["stock"][ids[pick]] = 1.0   # another player bought nearly all
	var coins: int = items.coins_of(1)
	var out: String = trade.deal(1, "hob", 0, pick, 1)
	check(out == trade.PRICE_MOVED_SAY and items.coins_of(1) == coins, "a buy after the price rose more than 10%% is refused (%s)" % out)
	trade.open(1, "hob")
	out = trade.deal(1, "hob", 0, pick, 1)
	check(out.begins_with("Bought") and items.coins_of(1) < coins, "with the new window the buy goes on (%s)" % out)

	# M3 sell: a pile Hob buys.
	var inv = items.inventory_of(1)
	var item: String = ""
	var kinds: Array = trade._shops["hob"].get("buys", [])

	for id in ["stone", "stick", "plant_fibre", "flint"]:
		if kinds.has("all") or kinds.has(id) or kinds.has(str(items.table.entry(id).get("kind", ""))):
			item = id
			break

	var number: int = items.table.number_of(item)
	inv.add(number, 400)
	var slot: int = inv.find(number) if inv.has_method("find") else -1

	if slot < 0:
		for s in inv.slot_count:
			if inv.numbers[s] == number:
				slot = s
				break

	trade._refresh("hob")["purse"] = 100000.0
	check(item != "" and slot >= 0 and trade.open(1, "hob"), "the window opens with a pile of %s in the pack" % item)
	trade._note_sale("hob", item, 30)   # another player sells 30: demand falls far
	var before: int = inv.count_of(number)
	out = trade.deal(1, "hob", 1, slot, 120)
	check(out == trade.PRICE_MOVED_SAY and inv.count_of(number) == before, "a sale after the price fell more than 10%% is refused (%s)" % out)
	trade.open(1, "hob")   # the window is sent again (terrain_server)
	out = trade.deal(1, "hob", 1, slot, 120)
	check(out != trade.PRICE_MOVED_SAY and inv.count_of(number) < before, "with the new window the sale goes on (%s)" % out)
	trade.open(1, "hob")
	trade._note_sale("hob", item, 1)   # a small move: within 10%
	before = inv.count_of(number)
	out = trade.deal(1, "hob", 1, slot, 60)
	check(out != trade.PRICE_MOVED_SAY, "a small move does not stop the sale (%s)" % out)
	check(inv.count_of(number) < before, "the small-move sale sold")

	# M3 "Sell extras" (kind 3): one kind's price fell since the window, so that kind stays; the other kind sells.
	var stick: int = items.table.number_of("stick")
	inv.add(number, 120)
	inv.add(stick, 240)
	trade._sold.clear()
	trade.open(1, "hob")
	trade._note_sale("hob", "stick", 40)
	var stones: int = inv.count_of(number)
	var sticks: int = inv.count_of(stick)
	out = trade.deal(1, "hob", 3, 0, 1)
	check(inv.count_of(number) < stones and inv.count_of(stick) == sticks and out.contains("prices changed"), "sell extras: stone sells, the stick price fell so sticks stay (%s)" % out)

	# Sell extras: two stacks of one item. The first stack's own sale is not a price change for the second.
	for s2 in inv.slot_count:
		if inv.numbers[s2] == number or inv.numbers[s2] == stick:
			inv.numbers[s2] = 0
			inv.counts[s2] = 0

	inv.add(number, 300)
	var spare: int = -1

	for s2 in inv.slot_count:
		if inv.numbers[s2] == 0:
			spare = s2
			break

	inv.numbers[spare] = number   # a second stack, as the pack's Split makes
	inv.counts[spare] = 300
	trade._sold.clear()
	trade._refresh("hob")["purse"] = 100000.0
	trade.open(1, "hob")
	out = trade.deal(1, "hob", 3, 0, 1)
	check(inv.count_of(number) == 0 and not out.contains("prices changed"), "sell extras sells both stacks of one item (%s, %d left)" % [out, inv.count_of(number)])

	# M4: a rejoin keeps the watch.
	var key: String = "seenkey00001"
	items.report_position(1, Vector3(20.0, 10.0, 0.0))
	var cfg: Dictionary = trade._watch_cfg("edda")
	game_s = day0 + 21.0 * 3600.0
	var start: int = items.coins_of(1)
	check(trade.start_watch(1, "edda").begins_with("Good."), "the watch starts at nine")
	run_to(0, 23.0)
	items.peer_connected_hello(2, key)   # the same character on a new connection
	items.report_position(2, Vector3(20.0, 10.0, 0.0))
	items.peer_left(1)
	trade._watch_next_s = 0.0
	trade.watch_tick()
	check(trade._watch.has(2) and not trade._watch.has(1), "after a rejoin the watch goes on for the new connection")
	run_to(1, 6.5)
	check(not trade._watch.has(2) and items.coins_of(2) - start == 9 * int(cfg["pay_per_h"]), "dawn pays all 9 hours after the rejoin (got %d)" % (items.coins_of(2) - start))
	check(int(trade._watched.get("edda|" + key, -1)) == int(day0 / 86400.0), "the night stays taken for that character after the rejoin")

	# M4: out of the game over dawn, paid when the key is back.
	game_s = day0 + 86400.0 + 21.0 * 3600.0
	start = items.coins_of(2)
	check(trade.start_watch(2, "edda").begins_with("Good."), "the next night a watch starts")
	run_to(1, 23.0)
	items.peer_left(2)
	trade._watch_next_s = 0.0
	trade.watch_tick()
	check(trade._watch_off.has(key), "out of the game: the watch waits by key")
	run_to(2, 8.0)
	said.clear()
	items.peer_connected_hello(3, key)
	items.report_position(3, Vector3(20.0, 10.0, 0.0))
	trade._watch_next_s = 0.0
	trade.watch_tick()
	check(trade._watch_off.is_empty() and not trade._watch.has(3), "back after dawn: the watch ends")
	check(items.coins_of(3) - start == 2 * int(cfg["pay_per_h"]), "and pays the 2 hours kept (got %d)" % (items.coins_of(3) - start))
	check(said.any(func(t): return str(t).contains("while you were away")), "and says dawn came while away (%s)" % str(said))

	print("trade seen and watch: %d failures" % failures)
	quit(1 if failures > 0 else 0)
