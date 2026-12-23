extends SceneTree

# Named beast bounties (docs/TODO.md G16; bounties.json edda.named, server_named_beasts.gd): Edda names a beast at a saved spot 600..2500 m
# from her; asked, she says where; it is made only when a player comes near, strong (top level + 5); far from every player it is never taken
# off; the player whose blow kills it is owed the pay, kept over a save and load, paid once; a beast lost another way wakes again; after the
# rest days she names the next kind; in winter the bears (winter rows) are skipped.
#   godot --headless --path . --script res://src/worldgen/tools/test_named_beasts.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TradeScript := preload("res://src/stream/server_trade.gd")
const AnimalsScript := preload("res://src/stream/server_animals.gd")
const NamedScript := preload("res://src/stream/server_named_beasts.gd")
const TameTagsScript := preload("res://src/client/tame_tags.gd")

var failures: int = 0
var game_s: float = 10.0 * 86400.0
var real_s: float = 1000.0
var season: String = "summer"
var dir: String = "user://test_named_beasts"
var players: Array = [Vector3(20.0, 10.0, 0.0)]


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func make_trade(items, animals):
	var trade = TradeScript.new()
	trade.items = items
	trade.npcs = {"npcs": {"edda": {"name": "Edda", "pos": Vector3(0.0, 10.0, 0.0)}}}
	trade.setup(dir)
	trade.now = func(): return real_s
	trade.game_seconds = func(): return game_s
	trade.named_beasts = NamedScript.new()
	trade.named_beasts.trade = trade
	trade.named_beasts.animals = animals
	trade.named_beasts.rng.seed = 7
	return trade


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items._goals_loaded = true
	items.peer_connected_hello(1, "namedkey00001")
	items.report_position(1, players[0])
	var said: Array = []
	items.send_notice = func(_p, text): said.append(str(text))

	var animals = AnimalsScript.new()
	animals.ground_height = func(_x, _z): return 10.0
	animals.blocked = func(_x, _z): return false
	animals.player_positions = func(): return players
	animals.setup()
	animals.hour_now = func(): return 12.0
	animals.season_now = func(): return season

	for sp in animals.cfg["species"]:
		animals.cfg["species"][sp]["target_per_player"] = 0   # no other animals spawn

	var trade = make_trade(items, animals)
	var named = trade.named_beasts
	var cfg: Dictionary = named.cfg("edda")
	check(not cfg.is_empty() and (cfg["beasts"] as Array).size() >= 2, "Edda has named beasts in bounties.json")

	# She names the first kind at a dry spot 600..2500 m from her; asked, she tells where and what it pays.
	named.tick_one("edda")
	var rec: Dictionary = named.record("edda")
	var spot := Vector2(float(rec.get("x", 0.0)), float(rec.get("z", 0.0)))
	check(str(rec.get("name", "")) == "Old Greyjaw" and str(rec.get("sp", "")) == "wolf" and spot.length() >= 600.0 and spot.length() <= 2500.0,
		"she names Old Greyjaw, a wolf, %d m from her" % int(spot.length()))
	var hint: String = str(named.ask(1, "edda")[0])
	check(hint.begins_with("Old Greyjaw") and hint.contains(" m ") and hint.contains(items._coin_words(150)), "asked, she says where and what it pays (%s)" % hint)
	check(int(rec.get("id", 0)) == 0 and animals.animals.is_empty(), "nobody near its spot: it is not made yet")

	# A player near its spot, who built a camp on it: it is made 120 m off, clear of the camp, and strong.
	players[0] = Vector3(spot.x + 100.0, 10.0, spot.y)
	var camp: Vector2 = spot
	animals.no_spawn = func(x, z): return Vector2(x - camp.x, z - camp.y).length() < 30.0
	named.tick_one("edda")
	var moved: float = Vector2(float(rec["x"]), float(rec["z"])).distance_to(camp)
	check(moved > 100.0 and moved < 140.0, "a camp on its spot: it is made 120 m off (%d m)" % int(moved))
	spot = Vector2(float(rec["x"]), float(rec["z"]))
	animals.no_spawn = Callable()
	var id: int = int(rec.get("id", 0))
	var a: Dictionary = animals.animals.get(id, {})
	var top: int = animals.level_span(spot.x, spot.y).y
	check(str(a.get("named", "")) == "Old Greyjaw" and int(a.get("level", 0)) == top + 5, "a player 100 m off: it is made, level %d (top %d + 5)" % [int(a.get("level", 0)), top])
	check(is_equal_approx(float(a.get("hp", 0.0)), 30.0 * animals.level_x(a, "hp")), "its health from the wolf's base health x its level (%.1f)" % float(a.get("hp", 0.0)))

	# G16 slice 2a: its name shows to a player near (a share-0 tags row), not to one far, and never for a mine guardian.
	items.taming.animals = animals
	var tag_at: Vector3 = a.get("pos", Vector3.ZERO)
	var near_rows: Array = items.taming.tags_for(1, tag_at + Vector3(20.0, 0.0, 0.0)).filter(func(r): return int(r[0]) == id)
	check(near_rows.size() == 1 and int(near_rows[0][1]) == 0 and str(near_rows[0][2]) == "Old Greyjaw" and not bool(near_rows[0][6]), "20 m off: its name row, share 0, not the player's (%s)" % str(near_rows))
	check(items.taming.tags_for(1, tag_at + Vector3(45.0, 0.0, 0.0)).filter(func(r): return int(r[0]) == id).is_empty(), "45 m off: no name row")
	a["named"] = "mine_guard:test"
	check(items.taming.tags_for(1, tag_at).filter(func(r): return int(r[0]) == id).is_empty(), "a mine guardian shows no name")
	a["named"] = "Old Greyjaw"
	check(TameTagsScript._shows((near_rows[0] as Array).slice(1)) if not near_rows.is_empty() else false, "the client draws the name row (tags keep a row without its id)")
	check(not TameTagsScript._shows([0, "", "Wolf", "", 1, false, "", ""]) and TameTagsScript._shows([40, "", "Wolf", "", 1, false, "", ""]), "the client draws no nameless share-0 row, and a trust number as before")

	# The player walks 5 km off: an ordinary wolf there is taken off, the named one stays.
	var plain: int = animals.spawn("wolf", spot.x + 20.0, spot.y)
	players[0] = Vector3(spot.x + 5000.0, 10.0, spot.y)

	for n in 5:
		animals.tick(0.1)

	check(animals.animals.has(id) and not animals.animals.has(plain), "5 km from every player: the plain wolf is gone, Old Greyjaw stays")
	named.tick_one("edda")
	check(int(rec.get("id", 0)) == id, "the record keeps its live row")

	# Killed with no player's blow (a snare, wolves): the record stays and it wakes again.
	animals.animals.erase(id)
	named.died(-1, {"named": "Old Greyjaw"})
	check(str(rec.get("name", "")) == "Old Greyjaw" and int(rec.get("id", 0)) == 0, "lost with no player's blow: still named, not alive")
	players[0] = Vector3(float(rec["x"]) + 50.0, 10.0, float(rec["z"]))
	named.tick_one("edda")
	id = int(rec.get("id", 0))
	check(id != 0 and animals.animals.has(id), "a player near again: it wakes again")

	# The player kills it: he is owed the pay, the guard rests, the debt is saved.
	var body: Dictionary = AnimalsScript.dead_body_of(animals.animals[id])
	check(str(body.get("named", "")) == "Old Greyjaw", "the dead body carries the name")
	animals.animals.erase(id)
	named.died(1, body)
	check(not rec.has("name") and float(rec.get("rest_until", 0.0)) > game_s and said.size() > 0, "killed by player 1: no beast named, the guard rests")
	named.tick_one("edda")
	check(not named.record("edda").has("name"), "no new beast before the rest days pass")

	var trade2 = make_trade(items, animals)   # a restart: the debt is in trade_state.json
	var start: int = items.coins_of(1)
	var paid: Array = trade2.named_beasts.ask(1, "edda")
	check(items.coins_of(1) - start == 150 and str(paid[0]).begins_with("Old Greyjaw is dead"), "after a restart he is paid 150 copper once (%s)" % str(paid))
	start = items.coins_of(1)
	check(str(trade2.named_beasts.ask(1, "edda")[0]) == str(cfg["say_none"]) and items.coins_of(1) == start, "asked again: nothing more, no beast named now")

	# After the rest days: the next kind. In winter the bears (winter rows) are skipped: back to the wolf.
	game_s += 3.0 * 86400.0
	season = "winter"
	trade2.named_beasts.tick_one("edda")
	check(str(trade2.named_beasts.record("edda").get("sp", "")) == "wolf", "winter: the bears are skipped, the wolf again (%s)" % str(trade2.named_beasts.record("edda").get("name", "")))
	var rec2: Dictionary = trade2.named_beasts.record("edda")

	for field in ["name", "sp", "what", "pay", "x", "z", "id"]:
		rec2.erase(field)

	rec2["next"] = 1
	season = "summer"
	trade2.named_beasts.tick_one("edda")
	check(str(trade2.named_beasts.record("edda").get("name", "")) == "Ironhide", "summer: the next kind, Ironhide the bear")
	var rec3: Dictionary = trade2.named_beasts.record("edda")
	season = "winter"
	players[0] = Vector3(float(rec3["x"]) + 20.0, 10.0, float(rec3["z"]))
	trade2.named_beasts.tick_one("edda")
	check(int(rec3.get("id", 0)) == 0, "winter: Ironhide sleeps in his den; a player near does not wake him")
	season = "spring"
	trade2.named_beasts.tick_one("edda")
	check(int(rec3.get("id", 0)) != 0 and str(animals.animals.get(int(rec3["id"]), {}).get("named", "")) == "Ironhide", "spring: he wakes")

	print("test_named_beasts: %s" % ("PASS" if failures == 0 else "%d FAILED" % failures))
	quit(1 if failures > 0 else 0)
