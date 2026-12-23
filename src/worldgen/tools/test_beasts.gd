extends SceneTree

# The beast master (Dave 20 Dec 2026, R-TRADE-BEAST-MASTER: "convert one of the Vendors into a beast master that buys and sells animals. They
# will usually have their own work animals and 2 or 3 for sale"). On the real items, animals, taming and trade modules and data
# (server_beasts.gd, shops.json wren): her pen holds a horse, a donkey and a cow with a player near (no shelf_min floor); a buy with no Food
# bowl is refused and costs nothing; with one, the pen animal becomes the buyer's tame animal at that bowl, following them, and the pen is
# one short; a second horse is refused (none left); led back to her, it sells into her pen and the bowl lets it go; a live hen sells to her.
#   godot --headless --path . --script res://src/worldgen/tools/test_beasts.gd      Prints "beasts: N failures".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const AnimalsScript := preload("res://src/stream/server_animals.gd")
const TradeScript := preload("res://src/stream/server_trade.gd")
const BeastsScript := preload("res://src/stream/server_beasts.gd")
const DIR := "user://test_beasts"
const KEY := "beastkey00000001"
const GROUND := 10.0

var failures: int = 0
var clock: Array = [10.0 * 3600.0 + 50.0 * 86400.0]


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = func(_x, _z): return GROUND
	items.game_seconds = func(): return clock[0]
	items.setup(ItemTableScript.load_default(), DIR)
	items._goals_loaded = true
	items.peer_connected_hello(1, KEY)
	items._characters[KEY]["luck"] = 50

	var trade = TradeScript.new()
	trade.items = items
	trade.setup(DIR)
	trade.game_seconds = func(): return clock[0]
	var pen: Dictionary = trade._shops["wren"]["pen"]
	var centre := Vector3(float(pen["x"]), GROUND, float(pen["z"]))
	var me: Vector3 = centre + Vector3(2.0, 0.0, 0.0)
	trade.npcs = {"npcs": {"wren": {"dormant": false, "placed": true, "pos": centre + Vector3(3.0, 0.0, 0.0)}}}
	items.report_position(1, me)

	var animals = AnimalsScript.new()
	animals.ground_height = func(_x, _z): return GROUND
	animals.blocked = func(_x, _z): return false
	animals.player_positions = func(): return [me]
	animals.setup()
	animals.traits = false
	animals.hour_now = func(): return 12.0

	for sp in animals.cfg["species"]:
		animals.cfg["species"][sp]["target_per_player"] = 0

	items.taming.animals = animals
	animals.taming = items.taming

	var beasts = BeastsScript.new()
	beasts.animals = animals
	beasts.items = items
	beasts.trade = trade
	beasts.ground_ready = func(_x, _z): return true
	trade.beasts = beasts

	# The pen: a horse, a donkey and a cow (2 or 3 for sale), tame-tempered, no sheep or goat until a player sells one.
	beasts.tick(1.0, [me])
	var kinds: Array = []

	for aid in beasts.pen_of:
		kinds.append(str(animals.animals[aid]["sp"]))
		check(animals.animals[aid].has("hob") and animals.temper_of(animals.animals[aid]) == "friendly", "a pen animal grazes her circle, friendly")

	kinds.sort()
	check(kinds == ["cow", "donkey", "horse"], "her pen holds a horse, a donkey and a cow (%s)" % [kinds])
	check(trade.stock_of("wren", "beast_horse") == 1 and trade.stock_of("wren", "beast_sheep") == 0, "one horse on the shelf, no sheep: no shelf_min floor for animals")

	var opened: Array = []
	trade.send_shop = func(_peer, _npc, _title, ids, _pay, _got, _buys, _tired_ids, _tired, _stock, _supply, _till): opened.append(ids)
	check(trade.open(1, "wren"), "her trade window opens")
	var horse_at: int = Array(opened[0]).find("beast_horse")
	items.add_coins(1, 5000)
	var coins: int = items.coins_of(1)
	var said: String = trade.deal(1, "wren", 0, horse_at, 1)
	check(said.contains("Food bowl") and items.coins_of(1) == coins, "no Food bowl: the buy is refused and costs nothing (%s)" % said)

	# A Food bowl of hers 60 m off: the horse is bought, tame to it, following her.
	var bowl: int = items._next_id
	items._next_id += 1
	var entry: Dictionary = {"number": items.table.number_of("food_bowl"), "count": 1, "pos": centre + Vector3(60.0, 0.0, 0.0), "left": 1.0e9, "struct": {"kind": "food_bowl", "yaw": 0.0, "owner": KEY, "uid": items._next_uid}}
	items._chests[items._next_uid] = items._new_store("food_bowl")
	items._next_uid += 1
	items._items[bowl] = entry
	items._grid_add(bowl, entry)
	said = trade.deal(1, "wren", 0, horse_at, 3)
	check(said.begins_with("Bought the horse") and items.coins_of(1) < coins, "the horse is bought, one only (%s)" % said)
	var horse: Dictionary = {}

	for aid in animals.animals:
		if str(animals.animals[aid]["sp"]) == "horse":
			horse = animals.animals[aid]

	check(not horse.is_empty() and int(horse.get("tame_bowl", 0)) == bowl and str(horse.get("tamed_by", "")) == KEY and str(horse.get("order", "")) == "follow" and not horse.has("beast_pen"), "the pen horse is hers now: tame at her bowl, following her")
	check(items.taming.state(bowl)["tame"].has("horse") and items.taming.state(bowl)["trust"].has("horse"), "her bowl keeps the horse and feeds it each day")
	check(Array(items.inventory_of(1).numbers).find(items.table.number_of("beast_horse")) < 0, "nothing goes into her pack")
	beasts.tick(1.1, [me])
	check(beasts.pen_of.size() == 2 and trade.stock_of("wren", "beast_horse") == 0, "the pen is one short (%d)" % beasts.pen_of.size())
	said = trade.deal(1, "wren", 0, horse_at, 1)
	check(said == "He has none left.", "a second horse: none left (%s)" % said)

	# She buys it back: the horse by her, the bowl lets it go, it joins her pen. Her shelf has refilled part of a horse (0.34 a day): no whole
	# horse in the pen, so there is room (the old check, a share + 1 over the shelf's 1, refused nearly always).
	trade._refresh("wren")["stock"]["beast_horse"] = 0.4
	coins = items.coins_of(1)
	items.taming.state(bowl)["tame"]["horse"]["saddle"] = true   # G1 riding 2 S2: saddled with a War saddle
	items.taming.state(bowl)["tame"]["horse"]["saddle_kind"] = "war_saddle"
	items.taming.state(bowl)["tame"]["horse"]["bags"] = {"bag": [[items.table.number_of("stone"), 3, 0]]}   # G1 riding 2 S3: saddlebags holding 3 stones
	horse["saddled"] = true
	var sale_items: int = items._items.size()
	said = beasts.sell(1, "wren")
	check(said.begins_with("Sold your horse") and items.coins_of(1) > coins, "she buys the horse led to her (%s)" % said)
	check(items.inventory_of(1).count_of(items.table.number_of("war_saddle")) == 1 and items.inventory_of(1).count_of(items.table.number_of("riding_saddle")) == 0 and items.inventory_of(1).count_of(items.table.number_of("leather_bridle")) == 1, "its own War saddle and the bridle go back to the seller")
	check(items._items.size() == sale_items, "the tack goes into the pack: no copy on the ground")
	var bags_slot: int = Array(items.inventory_of(1).numbers).find(items.table.number_of("leather_saddlebags"))
	check(bags_slot >= 0 and str(items.inventory_of(1).inst_of(bags_slot).get("bag", [])).contains(str(items.table.number_of("stone"))), "its saddlebags go back to the seller with what they hold")
	check(not items.taming.state(bowl)["tame"].has("horse") and horse.has("beast_pen") and not horse.has("tame_bowl"), "the bowl lets it go and it grazes her pen")
	check(trade.stock_of("wren", "beast_horse") == 1, "one horse on her shelf again")
	said = beasts.sell(1, "wren")
	check(said.begins_with("Bring"), "no tame animal of hers near: she says to bring it (%s)" % said)

	# A live hen sells to her by its item id.
	var hen: int = items.table.number_of("live_chicken")
	items.give(1, hen, 1)
	var inv = items.inventory_of(1)
	var slot: int = Array(inv.numbers).find(hen)
	said = trade.deal(1, "wren", 1, slot, 1)
	check(said.begins_with("Sold"), "she buys a live hen (%s)" % said)

	print("beasts: %d failures" % failures)
	quit(1 if failures > 0 else 0)
