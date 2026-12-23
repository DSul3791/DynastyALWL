extends SceneTree

# Dislike (R-SOCIAL-REPUTATION, TODO.md G7 slice 2), on the real ServerItems, ServerTrade, ServerNpcs and StaticProvider: standings fall
# below 0 to the Disliked and Hated ranks; a blow on a townsperson costs own and town standing once a game hour; goblin tribes stay at 0;
# a disliked player pays more at the counter and for lessons; every NPC greets a disliked player coldly; Stranger prices are as before.
#   godot --headless --path . --script res://src/worldgen/tools/test_reputation_dislike.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TradeScript := preload("res://src/stream/server_trade.gd")
const NpcsScript := preload("res://src/stream/server_npcs.gd")
const StaticProvider := preload("res://src/stream/static_provider.gd")

var failures: int = 0
var game_s: float = 100.0
var said: Array = []


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var dir: String = "user://test_reputation_dislike"
	DirAccess.make_dir_recursive_absolute(dir)

	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + f)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_reputation = func(_p, _i, _n, _pts): pass
	items.send_notice = func(_p, text): said.append(str(text))
	items.game_seconds = func(): return game_s
	items.rep_town = func(id): return "town_1" if id in ["tom", "hob"] else ""
	items.rep_key = func(id): return "skritch" if id == "grak" else id   # a goblin tribe member
	items.npc_name = func(id): return id
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "dislike1234")
	items._rep_cfg["w_max"] = 1.0   # whole points: no level weight here
	var trade = TradeScript.new()
	trade.items = items

	# Ranks: the ladder runs lowest first; Stranger is still 0 to 1, and a Stranger's prices are as they were.
	check(items.rank_of(0) == "Stranger" and items.rank_of(-2) == "Stranger" and items.rank_of(-3) == "Disliked" and items.rank_of(-9) == "Disliked" and items.rank_of(-10) == "Hated" and items.rank_of(-30) == "Hated", "rank words below 0")
	check(items.rank_of(2) == "Known" and items.rank_of(12) == "Trusted", "rank words above 0 unchanged")
	check(items.rank_step(0) == 0 and items.rank_step(12) == 3 and items.rank_step(-5) == -1 and items.rank_step(-20) == -2, "rank steps from Stranger")
	var stranger: Dictionary = trade.multipliers(1, "tom")
	check(is_equal_approx(float(stranger["shift"]), 0.0) or absf(float(stranger["shift"])) < 0.05, "a Stranger's price shift comes only from charisma and luck (%.3f)" % float(stranger["shift"]))

	# A blow on a townsperson: own and town standing fall, once a game hour for each NPC.
	check(items.town_harm(1, "tom"), "the first blow costs standing")
	check(items._rep_own(1, "tom") == -2 and items._rep_own(1, "town:town_1") == -2, "own -2 and town -2 (%d, %d)" % [items._rep_own(1, "tom"), items._rep_own(1, "town:town_1")])
	check(said.any(func(t): return str(t).contains("Word of this")), "the player is told (%s)" % str(said))
	check(said.any(func(t): return str(t) == "Your standing with tom is now Disliked."), "and of the new rank in words that fit it (%s)" % str(said))
	check(items.rep_points(1, "hob") == -1, "Hob heard of it: his view is half the town's -2 (%d)" % items.rep_points(1, "hob"))
	check(not items.town_harm(1, "tom") and items._rep_own(1, "tom") == -2, "more blows within the hour cost nothing more")
	game_s += 3700.0
	check(items.town_harm(1, "tom") and items._rep_own(1, "tom") == -4 and items._rep_own(1, "town:town_1") == -4, "an hour later a blow costs again")
	check(items.rank_of(items.rep_points(1, "tom")) == "Disliked", "Tom dislikes the player (%d)" % items.rep_points(1, "tom"))
	check(not items.town_harm(1, "wren"), "an NPC with no town: no town harm")

	# A disliked player pays more.
	var disliked: Dictionary = trade.multipliers(1, "tom")
	check(float(disliked["pay"]) > float(stranger["pay"]) and float(disliked["get"]) < float(stranger["get"]), "the counter charges a disliked player more and pays less")
	check(items.price_for(1, "tom", 100) == 115, "a lesson costs 15 percent more (%d)" % items.price_for(1, "tom", 100))
	items._characters["dislike1234"]["rep"]["tom"] = -30
	items._characters["dislike1234"]["rep"]["town:town_1"] = -30
	check(items.rep_points(1, "tom") == -30 and items.rank_of(-30) == "Hated" and items.price_for(1, "tom", 100) == 130, "the view stops at min_points; Hated pays 30 percent more")
	items.add_rep(1, "tom", -5)
	check(items._rep_own(1, "tom") == -30, "own points stop at min_points")
	items.add_rep(1, "tom", 40)
	check(items._rep_own(1, "tom") == 10, "good deeds climb back (%d)" % items._rep_own(1, "tom"))

	# Goblin tribes keep their floor of 0.
	items.add_rep(1, "grak", -10)
	check(items._rep_own(1, "skritch") == 0 and items.rep_points(1, "grak") == 0, "a tribe standing stops at 0")

	# Saved and loaded with the character.
	items._characters["dislike1234"]["rep"]["tom"] = -7
	items.save()
	items._finish_writer()
	var again = ItemsScript.new()
	again.send_full = func(_p, _b): pass
	again.send_slots = func(_p, _b): pass
	again.send_world_items = func(_p, _a, _r): pass
	again.setup(ItemTableScript.load_default(), dir)
	again.peer_connected_hello(1, "dislike1234")
	check(again._rep_own(1, "tom") == -7, "a negative standing is saved")

	# The blow's target: the nearest townsperson in front within reach.
	var npcs = NpcsScript.new()
	npcs.npcs = {
		"tom": {"pos": Vector3(1.5, 0.0, 0.0), "dormant": false, "placed": true},
		"grak": {"pos": Vector3(1.0, 0.0, 0.0), "dormant": false, "placed": true},
		"hob": {"pos": Vector3(0.0, 0.0, 2.0), "dormant": false, "placed": true},
	}
	var townsfolk: Callable = func(id: String) -> bool: return items.rep_town_of(id) != ""
	check(npcs.npc_along(Vector3.ZERO, Vector3(1, 0, 0), 3.0, townsfolk) == "tom", "a blow along +x reaches Tom, not the goblin in front of him")
	check(npcs.npc_along(Vector3.ZERO, Vector3(1, 0, 0), 1.0, townsfolk) == "", "out of reach: nobody")
	check(npcs.npc_along(Vector3.ZERO, Vector3(-1, 0, 0), 3.0, townsfolk) == "", "behind the player: nobody")
	npcs.npcs["tom"]["inside"] = true
	check(npcs.npc_along(Vector3.ZERO, Vector3(1, 0, 0), 3.0, townsfolk) == "", "an NPC asleep in its wagon is not there")
	npcs.npcs["tom"].erase("inside")
	npcs.npcs["tom"]["away"] = true
	check(npcs.npc_along(Vector3.ZERO, Vector3(1, 0, 0), 3.0, townsfolk) == "", "an NPC away is not there")

	# Cold greetings: the default pool's rank kind beats the NPC's own plain greeting; a Friend still gets Hob's own.
	var provider = StaticProvider.new()
	provider.load_dir()
	var pools: Dictionary = provider.role_pools.get("default", {})
	var cold: String = str(provider.bark("hob", "greeting", {"rank": "Disliked", "recent": []}))
	check((pools.get("greeting_disliked", []) as Array).has(cold), "Hob greets a disliked player coldly (%s)" % cold)
	var hated: String = str(provider.bark("tobin", "greeting", {"rank": "Hated", "recent": []}))
	check((pools.get("greeting_hated", []) as Array).has(hated), "anyone greets a hated player coldly (%s)" % hated)
	var friend: String = str(provider.bark("hob", "greeting", {"rank": "Friend", "recent": []}))
	check((provider.trees["hob"]["barks"].get("greeting_friend", []) as Array).has(friend), "a Friend still gets Hob's own greeting (%s)" % friend)
	var plain: String = str(provider.bark("hob", "greeting", {"rank": "Stranger", "recent": []}))
	check((provider.trees["hob"]["barks"].get("greeting", []) as Array).has(plain), "a Stranger gets Hob's plain greeting (%s)" % plain)

	print("test_reputation_dislike: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(0 if failures == 0 else 1)
