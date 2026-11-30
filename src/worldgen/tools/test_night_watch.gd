extends SceneTree

# Night watch for Edda (Dave 30 Nov 2026, night jobs; bounties.json edda.watch, server_trade.gd start_watch, watch_tick, watch_kill):
# only asked at night, once a night; hours kept on post pay, a wolf killed near her pays more, a deer does not; dawn pays and ends it;
# walking off or falling asleep ends it with pay for the hours kept. Goblin thieves (shops.json hob.thieves): Hob pays for each stopped.
#   godot --headless --path . --script res://src/worldgen/tools/test_night_watch.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TradeScript := preload("res://src/stream/server_trade.gd")

var failures: int = 0
var day0: float = 10.0 * 86400.0
var game_s: float = 0.0
var real_s: float = 1000.0
var dir: String = "user://test_night_watch"
var items
var trade
var said: Array = []


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


# Moves the game clock to `hour` (on day0 + day) and runs the watch, a few looks an hour as the server would.
func run_to(day: int, hour: float) -> void:
	var to: float = day0 + float(day) * 86400.0 + hour * 3600.0

	while game_s < to:
		game_s = minf(game_s + 600.0, to)
		real_s += 2.5
		trade.watch_tick()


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
	items._goals_loaded = true   # no goals here (test_goals covers the goal list)
	items.peer_connected_hello(1, "watchkey00001")
	items.report_position(1, Vector3(20.0, 10.0, 0.0))
	var lines: Array = said
	items.send_notice = func(_p, text): lines.append(str(text))
	trade = TradeScript.new()
	trade.items = items
	trade.npcs = {"npcs": {"edda": {"name": "Edda", "pos": Vector3(0.0, 10.0, 0.0)}}}
	trade.setup(dir)
	trade.now = func(): return real_s
	trade.game_seconds = func(): return game_s
	var cfg: Dictionary = trade._watch_cfg("edda")
	check(not cfg.is_empty() and int(cfg["pay_per_h"]) > 0, "Edda has a night watch in bounties.json")

	# Noon: not yet.
	game_s = day0 + 12.0 * 3600.0
	check(trade.start_watch(1, "edda") == str(cfg["say_not_yet"]) and trade._watch.is_empty(), "at noon she says come back at dusk")

	# 21:00: the watch starts; asking again is refused.
	game_s = day0 + 21.0 * 3600.0
	var start: int = items.coins_of(1)
	check(trade.start_watch(1, "edda").begins_with("Good.") and trade._watch.has(1), "at nine in the evening the watch starts")
	check(trade.start_watch(1, "edda").contains("already"), "asking again says you are on watch already")

	# A wolf killed near her counts; a deer and a wolf far away do not.
	trade.watch_kill(1, "wolf", Vector3(150.0, 10.0, 0.0))
	trade.watch_kill(1, "deer", Vector3(50.0, 10.0, 0.0))
	trade.watch_kill(1, "wolf", Vector3(5000.0, 10.0, 0.0))
	check(int(trade._watch[1]["kills"]) == 1, "one wolf near the town counts, a deer and a far wolf do not")

	# On post until dawn: 9 hours kept (21:00 to 06:00), paid with the wolf.
	run_to(1, 6.5)
	var want: int = 9 * int(cfg["pay_per_h"]) + int(cfg["kill_pay"])
	check(not trade._watch.has(1), "dawn ends the watch")
	check(items.coins_of(1) - start == want, "dawn pays 9 hours and one wolf: %d copper (got %d)" % [want, items.coins_of(1) - start])
	check(items.rep_points(1, "edda") == int(cfg.get("rep", 1)), "and a reputation point with Edda")

	# Once a night: the same night again is refused (after midnight it is still that night).
	game_s = day0 + 86400.0 + 1.0 * 3600.0
	check(trade.start_watch(1, "edda").contains("already") and not trade._watch.has(1), "only one watch a night")

	# The next night: two hours on post, then walking off for longer than away_s ends it with pay for two hours.
	game_s = day0 + 86400.0 + 20.0 * 3600.0
	start = items.coins_of(1)
	check(trade.start_watch(1, "edda").begins_with("Good."), "the next night a new watch starts")
	run_to(1, 22.05)
	items.report_position(1, Vector3(400.0, 10.0, 0.0))
	trade._watch_next_s = 0.0
	trade.watch_tick()
	check(trade._watch.has(1), "a moment off post is a warning, not the end")
	real_s += float(cfg["away_s"]) + 5.0
	game_s += 60.0
	trade._watch_next_s = 0.0
	trade.watch_tick()
	check(not trade._watch.has(1) and items.coins_of(1) - start == 2 * int(cfg["pay_per_h"]), "off post too long ends the watch with pay for 2 hours (got %d)" % (items.coins_of(1) - start))

	# Asleep on watch ends it at once.
	items.report_position(1, Vector3(20.0, 10.0, 0.0))
	game_s = day0 + 2.0 * 86400.0 + 21.0 * 3600.0
	trade.start_watch(1, "edda")
	items._asleep[1] = true
	trade._watch_next_s = 0.0
	trade.watch_tick()
	check(not trade._watch.has(1), "falling asleep ends the watch")
	items._asleep.erase(1)

	# A player who leaves the game is dropped.
	game_s = day0 + 3.0 * 86400.0 + 21.0 * 3600.0
	trade.start_watch(1, "edda")
	items._peer_pos.erase(1)
	trade._watch_next_s = 0.0
	trade.watch_tick()
	check(not trade._watch.has(1), "leaving the game drops the watch")

	# Goblin thieves (shops.json hob.thieves): nothing owed says how; each thief stopped is owed until Hob pays it, also after a restart.
	items.report_position(1, Vector3(20.0, 10.0, 0.0))
	var thieves: Dictionary = trade._shops["hob"]["thieves"]
	var how: Array = trade.thief_reward(1, "hob")
	check(how.size() == 1 and str(how[0]).contains("Goblins creep out") and not str(how[0]).contains("%"), "with no thief stopped Hob says how to catch one (%s)" % str(how))
	trade.thief_stopped(1, "goblin", Vector3(900.0, 10.0, 0.0))
	trade.thief_stopped(1, "goblin", Vector3(900.0, 10.0, 0.0))
	trade = TradeScript.new()   # a restart keeps what is owed
	trade.items = items
	trade.npcs = {"npcs": {"edda": {"name": "Edda", "pos": Vector3(0.0, 10.0, 0.0)}}}
	trade.setup(dir)
	trade.game_seconds = func(): return game_s
	start = items.coins_of(1)
	var paid: Array = trade.thief_reward(1, "hob")
	check(items.coins_of(1) - start == 2 * int(thieves["pay"]) and str(paid[0]).contains("2"), "two thieves stopped pay %d copper (%s)" % [2 * int(thieves["pay"]), str(paid)])
	check(str(trade.thief_reward(1, "hob")[0]).contains("Goblins creep out") and items.coins_of(1) - start == 2 * int(thieves["pay"]), "paid once: asking again says how, no more pay")

	# A thief stopped near Edda on watch counts as a watch kill.
	game_s = day0 + 4.0 * 86400.0 + 21.0 * 3600.0
	trade.start_watch(1, "edda")
	trade.thief_stopped(1, "goblin", Vector3(100.0, 10.0, 0.0))
	check(int(trade._watch[1]["kills"]) == 1, "a goblin thief stopped near Edda on watch counts for the watch")

	print("Test done: %s" % ("pass" if failures == 0 else "%d fail" % failures))
	quit(1 if failures > 0 else 0)
