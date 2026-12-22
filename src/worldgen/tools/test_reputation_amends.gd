extends SceneTree

# The way back (R-SOCIAL-REPUTATION, TODO.md G7 slice 3), on the real ServerItems, ServerNpcs and StaticProvider: negative standings heal
# one point a game day (positive ones never fade, tribes untouched); a Hated townsperson refuses trade and names the manager; amends cost
# amends_copper a point below the mark (-2 own, -1 town), lift each to its mark (a Stranger again) and fill the town funds; too little coin takes nothing; a blow brings the guards,
# who face it and never strike; the manager's choice shows only while amends are owed.
#   godot --headless --path . --script res://src/worldgen/tools/test_reputation_amends.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const NpcsScript := preload("res://src/stream/server_npcs.gd")
const StaticProvider := preload("res://src/stream/static_provider.gd")
const TownStanding := preload("res://src/stream/town_standing.gd")

const DAY_S := 86400.0

var failures: int = 0
var game_s: float = 100.0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var dir: String = "user://test_reputation_amends"
	DirAccess.make_dir_recursive_absolute(dir)

	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + f)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_reputation = func(_p, _i, _n, _pts): pass
	items.game_seconds = func(): return game_s
	items.rep_town = func(id): return "town_1" if id in ["tom", "ann"] else ""
	items.rep_key = func(id): return "skritch" if id == "grak" else id
	items.npc_name = func(id): return id
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "amends1234")
	items._rep_cfg["w_max"] = 1.0

	# Time heals: a negative standing rises a point a game day; a positive one stays.
	items.add_rep(1, "tom", -10)
	check(items._rep_own(1, "tom") == -10 and items._rep_own(1, "town:town_1") == -10, "a bad act: own and town -10")
	items.set_rep_own(1, "ann", 4)
	game_s += DAY_S * 3.0
	check(items._rep_own(1, "tom") == -7 and items._rep_own(1, "town:town_1") == -7, "three game days later: -7 (%d)" % items._rep_own(1, "tom"))
	check(items._rep_own(1, "ann") == 4, "a good standing does not fade (%d)" % items._rep_own(1, "ann"))
	items.add_rep(1, "tom", -1)
	check(items._rep_own(1, "tom") == -8, "a new act counts from the healed value (%d)" % items._rep_own(1, "tom"))
	game_s += DAY_S
	check(items._rep_own(1, "tom") == -7, "and heals on from its own day")
	game_s += DAY_S * 30.0
	check(items._rep_own(1, "tom") == 0, "healing stops at 0")
	items.add_rep(1, "grak", -5)
	check(items._rep_own(1, "skritch") == 0, "a tribe standing stays at 0 or more")

	# Refusal: only a Hated view, only a town's people.
	items.set_rep_own(1, "tom", -12)
	items.set_rep_own(1, "town:town_1", -12)
	check(TownStanding.refuse_line(items, 1, "tom") == TownStanding.REFUSE_SAY, "a Hated townsperson refuses trade and names the manager")
	check(TownStanding.refuse_line(items, 1, "wren") == "", "an NPC with no town does not")
	items.set_rep_own(1, "tom", 30)
	check(TownStanding.refuse_line(items, 1, "tom") == "", "a townsperson who likes the player trades, whatever the town thinks")
	items.set_rep_own(1, "tom", -12)

	# Amends: 3 copper a point below -2 over the town and each own view in it.
	check(TownStanding.price(items, 1, "town_1") == (10 + 11) * 3, "price: (10 own + 11 town) points x 3 copper (%d)" % TownStanding.price(items, 1, "town_1"))
	check(TownStanding.amends(items, 1, {"id": "town_1"}, "quote") == "Amends cost 63 copper. Pay now?" and items._rep_own(1, "tom") == -12, "a quote names the price and changes nothing")
	var town: Dictionary = {"id": "town_1", "funds_copper": 100}
	check(TownStanding.amends(items, 1, town).contains("Come back") and items._rep_own(1, "tom") == -12 and int(town["funds_copper"]) == 100, "too little coin: nothing taken, nothing lifted")
	items.add_coins(1, 70)
	var said: String = TownStanding.amends(items, 1, town)
	check(said.contains("63 copper") and items.coins_of(1) == 7, "amends paid: 63 copper (%s, purse %d)" % [said, items.coins_of(1)])
	check(items._rep_own(1, "tom") == -2 and items._rep_own(1, "town:town_1") == -1 and items.rank_of(items.rep_points(1, "tom")) == "Stranger", "lifted to -2 own and -1 town: a Stranger again (%d)" % items.rep_points(1, "tom"))
	check(int(town["funds_copper"]) == 163, "the copper went into the town funds")
	items.set_rep_own(1, "tom", -2)
	items.set_rep_own(1, "town:town_1", -2)
	check(items.rank_of(items.rep_points(1, "tom")) == "Disliked" and TownStanding.price(items, 1, "town_1") == 3, "one blow (own -2, town -2) is Disliked, and amends are owed: 3 copper")
	items.add_coins(1, 3)
	TownStanding.amends(items, 1, town)
	check(items.rank_of(items.rep_points(1, "tom")) == "Stranger", "and paying it makes a Stranger")
	check(TownStanding.price(items, 1, "town_1") == 0 and TownStanding.amends(items, 1, town) == "You owe the town nothing.", "nothing owed after")
	check(items._rep_own(1, "ann") >= 4, "a good view is not touched by amends")

	# Saved with the character: the day stamps go with the standings.
	items.add_rep(1, "tom", -5)
	items.save()
	items._finish_writer()
	var again = ItemsScript.new()
	again.send_full = func(_p, _b): pass
	again.send_slots = func(_p, _b): pass
	again.send_world_items = func(_p, _a, _r): pass
	again.game_seconds = func(): return game_s + DAY_S * 2.0
	again.setup(ItemTableScript.load_default(), dir)
	again.peer_connected_hello(1, "amends1234")
	check(again._rep_own(1, "tom") == items._rep_own(1, "tom") + 2, "the day stamp is saved: two days later two points healed")

	# Guards answer a blow: they come and face it, and never strike.
	var npcs = NpcsScript.new()
	npcs.cfg = {"camp_defence": {"raid_m": 25.0, "alarm_m": 80.0, "look_s": 0.5, "stand_m": 1.6, "reach_m": 3.0, "hp": 100.0, "damage": 15.0}}
	var struck: Array = []
	npcs.strike = func(id, amount): struck.append([id, amount])
	var guard: Dictionary = {"id": "bram", "role": "guard", "pos": Vector3(10.0, 0.0, 0.0), "heading": 0.0, "state": 0}
	npcs.npcs = {"bram": guard}
	npcs.warn(Vector3.ZERO, 30.0)

	for i in 40:
		npcs._guard_fight(guard, 0.25)

	check(Vector2(guard["pos"].x, guard["pos"].z).length() < 3.0, "the guard came to the blow (%s)" % str(guard["pos"]))
	check(struck.is_empty(), "and struck nobody")
	npcs._t += 40.0
	guard["look_t"] = 0.0
	check(not npcs._guard_fight(guard, 0.25), "after the warning runs out he goes back to his round")
	var far: Dictionary = {"id": "ned", "role": "guard", "pos": Vector3(200.0, 0.0, 0.0), "heading": 0.0, "state": 0}
	npcs.npcs["ned"] = far
	npcs.warn(Vector3.ZERO, 30.0)
	check(not npcs._guard_fight(far, 0.25), "a guard out of reach does not come")

	# The manager's choice shows only while amends are owed.
	var provider = StaticProvider.new()
	check(provider.test({"amends_owed": true}, {"amends_owed": func() -> bool: return true}), "owed: the choice shows")
	check(not provider.test({"amends_owed": true}, {"amends_owed": func() -> bool: return false}), "not owed: hidden")
	check(not provider.test({"amends_owed": true}, {}), "no hook: hidden")

	print("test_reputation_amends: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(0 if failures == 0 else 1)
