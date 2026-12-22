extends SceneTree

# Town and temple reputation (R-SOCIAL-REPUTATION, TODO.md G7 slice 1), on the real ServerItems: a deed with a townsperson also
# raises the player's standing with the town (once a game day for each NPC); every townsperson's view adds a share of the town's and
# the temple's standing; own points stay own; goblin tribes and NPCs with no town are not touched; group keys are saved.
#   godot --headless --path . --script res://src/worldgen/tools/test_reputation_town.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TradeScript := preload("res://src/stream/server_trade.gd")
const TownScript := preload("res://src/stream/server_town.gd")
const SkillTableScript := preload("res://src/client/ui/goals/skill_table.gd")


class FakeNpcs:
	var npcs: Dictionary = {}
	var markers: Dictionary = {}

var failures: int = 0
var game_s: float = 100.0
var sent: Array = []


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func make(dir: String):
	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_reputation = func(_p, ids, names, points): sent.append([ids, names, points])
	items.game_seconds = func(): return game_s
	items.rep_town = func(id): return "town_1" if id in ["tom", "elda", "hob"] else ""
	items.rep_key = func(id): return "skritch" if id == "grak" else id   # a goblin tribe member
	items.npc_name = func(id): return {"town:town_1": "Town 1", "temple:town_1": "Town 1 temple"}.get(id, id)
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "reptown1234")
	return items


func _init() -> void:
	var dir: String = "user://test_reputation_town"
	DirAccess.make_dir_recursive_absolute(dir)

	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + f)

	var items = make(dir)
	items._rep_cfg["w_max"] = 1.0   # whole points here; the level weight (G20) is checked at the end
	var trade = TradeScript.new()
	trade.items = items
	var before: Dictionary = trade.multipliers(1, "tom")

	items.add_rep(1, "hob", 2)
	check(items._rep_own(1, "hob") == 2 and items._rep_own(1, "town:town_1") == 2, "a deed with a townsperson adds to the town standing too")
	check(items.rep_points(1, "hob") == 3, "Hob's view = own 2 + half the town's 2 (%d)" % items.rep_points(1, "hob"))
	check(items.rep_points(1, "tom") == 1, "Tom, who saw nothing, has heard of it: half the town's 2 (%d)" % items.rep_points(1, "tom"))
	items.add_rep(1, "hob", 2)
	check(items._rep_own(1, "hob") == 4 and items._rep_own(1, "town:town_1") == 2, "the town hears of deeds with the same NPC once a game day; own points still grow")
	game_s += 86400.0
	items.add_rep(1, "hob", 2)
	check(items._rep_own(1, "town:town_1") == 4, "a new game day: the town hears again")
	items.add_rep(1, "tom", 1)
	check(items._rep_own(1, "tom") == 1 and items._rep_own(1, "town:town_1") == 5, "own points stay own: the view is never written back (%d)" % items._rep_own(1, "tom"))

	items.add_group_rep(1, "temple:town_1", 4)
	check(items.rep_points(1, "tom") == 1 + 2 + 1, "a temple standing of 4 adds a quarter (%d)" % items.rep_points(1, "tom"))
	check(items.rep_points(1, "town:town_1") == 5 and items.rep_points(1, "temple:town_1") == 4, "a group standing reads as itself")

	items.add_rep(1, "wren", 3)
	check(items._rep_own(1, "town:town_1") == 5 and items.rep_points(1, "wren") == 3, "an NPC with no town: no town standing, no share")
	items.add_rep(1, "grak", 3)
	check(items._rep_own(1, "skritch") == 3 and items.rep_points(1, "grak") == 3 and items._rep_own(1, "town:town_1") == 5, "a goblin tribe keeps its own standing")
	items.add_rep(1, "grak", -10)
	check(items.rep_points(1, "grak") == 0, "a tribe standing stops at 0")

	items.add_rep(1, "hob", 500)
	items.add_group_rep(1, "town:town_1", 500)
	check(items.rep_points(1, "hob") == 30 and items._rep_own(1, "town:town_1") == 30, "the view and the standings stop at the cap")

	var stranger: Dictionary = trade.multipliers(1, "nobody")
	check(is_equal_approx(float(before["pay"]), float(stranger["pay"])) and is_equal_approx(float(before["shift"]) - float(stranger["shift"]), 0.0), "a Stranger's prices are unchanged (%.2f)" % float(stranger["pay"]))
	check(float(trade.multipliers(1, "tom")["pay"]) < float(stranger["pay"]), "a Trusted townsperson charges less")
	var last: Array = sent.back()
	var row: int = Array(last[0]).find("town:town_1")
	check(row >= 0 and str(last[1][row]) == "Town 1" and int(last[2][row]) == 30, "the Tab screen gets the town's standing by its name (%s)" % str(last))
	var hob_row: int = Array(last[0]).find("hob")
	check(hob_row >= 0 and int(last[2][hob_row]) == items.rep_points(1, "hob"), "and each NPC's view, not its own points")

	items.save()
	items._finish_writer()
	var again = make(dir)
	check(again._rep_own(1, "town:town_1") == 30 and again._rep_own(1, "temple:town_1") == 4, "town and temple standings are saved with the character")
	again.add_rep(1, "hob", 1)
	check(again._rep_own(1, "town:town_1") == 30 and again._characters["reptown1234"]["rep_heard"].has("hob"), "the once-a-day record is saved too")

	_test_lookup(again)
	_test_level_weight(again)
	_done()



# The real lookup (ServerTown.rep_town): staff town; home inside a town's reserved land; a vendor's own camp spot; ghosts and
# NPCs beyond every town's land have none; a town reset clears every town and temple standing.
func _test_lookup(items) -> void:
	var town = TownScript.new()
	var fake: FakeNpcs = FakeNpcs.new()
	town.npcs = fake
	town.items = items
	town.towns = [{"id": "town_1", "name": "Town 1", "x": 0.0, "z": 0.0, "reserve_m": 1500.0}]
	town.staff = {"tom": {"town": "town_1"}}
	fake.npcs = {"wren": {"home": Vector3(900.0, 0.0, 0.0)}, "far": {"home": Vector3(4000.0, 0.0, 0.0)}, "ghost1": {"home": Vector3(10.0, 0.0, 0.0), "ghost": true}, "hob": {"home": Vector3.INF}}
	fake.markers = {"hob_spot": {"npc": "hob", "x": 300.0, "z": 50.0}}
	check(town.rep_town("tom") == "town_1" and town.rep_town("wren") == "town_1" and town.rep_town("hob") == "town_1", "staff, a home on town land and a vendor's own camp spot belong to the town")
	check(town.rep_town("far") == "" and town.rep_town("ghost1") == "" and town.rep_town("nobody") == "", "beyond every town's land, a ghost, an unknown id: no town")
	check(town.rep_group_name("town:town_1") == "Town 1" and town.rep_group_name("temple:town_1") == "Town 1 temple" and town.rep_group_name("hob") == "", "standings are named for the town")
	items.clear_group_rep()
	check(items._rep_own(1, "town:town_1") == 0 and items._rep_own(1, "temple:town_1") == 0 and items._rep_own(1, "hob") == 30, "a town reset clears the town and temple standings, not own points")


# R-PLAYER-LEVEL (G20): the level (every open skill's shown level added up, the same sum the Journal shows) weighs each act:
# x(1 + level / level_full), at most w_max; good and bad acts the same; the part of a point left over is kept and saved.
func _test_level_weight(items) -> void:
	var level: int = items.player_level(1)
	items._rep_cfg["w_max"] = 2.0
	var seen: Array = []
	items.send_skills = func(_p, _a, rows): seen.append(rows)
	items._sync_skills(1, true)
	check(level > 0 and not seen.is_empty() and level == SkillTableScript.level_of(SkillTableScript.rows(items._skills_cfg, seen.back())), "the server's level is the client's sum of the rows it gets (%d)" % level)
	items._rep_cfg["level_full"] = float(level) * 2.0   # weight x1.5 for this character
	items._characters["reptown1234"]["rep"].erase("edda")
	items.add_rep(1, "edda", 1)
	check(items._rep_own(1, "edda") == 1 and is_equal_approx(float(items._characters["reptown1234"]["rep_frac"]["edda"]), 0.5), "x1.5: one point now, half a point kept")
	items.add_rep(1, "edda", 1)
	check(items._rep_own(1, "edda") == 3 and not items._characters["reptown1234"]["rep_frac"].has("edda"), "the kept half makes the next act worth 2")
	items.add_rep(1, "edda", -2)
	check(items._rep_own(1, "edda") == 0, "a bad act weighs the same: -2 x1.5 = -3")
	items._characters["reptown1234"]["rep"]["edda"] = 5
	items._rep_cfg["level_full"] = float(level) / 0.16   # x1.16, a new character's weight
	items.add_rep(1, "edda", -1)
	items.add_rep(1, "edda", 1)
	check(items._rep_own(1, "edda") == 5, "after a bad act, a good one still counts: its left-over part does not eat the next point (%d)" % items._rep_own(1, "edda"))
	items._characters["reptown1234"]["rep"]["edda"] = 0
	items._characters["reptown1234"]["rep_frac"].erase("edda")
	items._rep_cfg["level_full"] = 1.0
	items.add_rep(1, "edda", 2)
	check(items._rep_own(1, "edda") == 4, "a high level: the weight stops at w_max x2 (%d)" % items._rep_own(1, "edda"))
	items._rep_cfg["level_full"] = float(level) * 2.0
	items.add_rep(1, "edda", 1)
	items.save()
	items._finish_writer()
	var again = make("user://test_reputation_town")
	check(is_equal_approx(float(again._characters["reptown1234"].get("rep_frac", {}).get("edda", 0.0)), 0.5), "the kept part is saved")


func _done() -> void:
	print("test_reputation_town: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(0 if failures == 0 else 1)
