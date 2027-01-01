extends SceneTree

# The town account (Dave 24 Dec 2026; TOWN_PLAN_REVIEW.md problem 1, picks D1, Q6, Q7; src/stream/server_town.gd _account_day): the wage
# goes onto the staff member's account, no coin moves; meals and the bed come off it, never below zero; cash-outs come only from the funds
# above the tools reserve, one wage a day at most, the largest account first. Also: the larder holds 3 days of meals before a trade is hired.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_account.gd

const TownScript := preload("res://src/stream/server_town.gd")
const DIR := "user://test_town_account"
const DAY := 86400.0

var failures: int = 0
var clock: float = 0.0


class ShelfTrade:   # a trader whose shelf list holds every good (fit_later check)
	func town_item_stocked(_item: String) -> bool:
		return true


class KeepItems:   # the next builds' goods (StoreMaster.build_keep): one blueprint cost, one open site's needs
	var _blueprints: Dictionary   # read from outside, as ServerItems._blueprints: set in _init, or Godot warns UNUSED_PRIVATE_CLASS_VARIABLE (Lane B d32a8156)

	func _init() -> void:
		_blueprints = {55: {"id": "log_foundation_rustic", "cost": [["lumber", 10], ["copper_nails", 16], ["stone", 12]]}, 200: {"id": "primitive_smelter", "cost": [["clay", 3]]}}

	func crew_site_needs(id: int) -> Dictionary:
		if id == 501:
			return {"needs": [["lumber", 5], ["stone", 2]]}

		return {"needs": [["lumber", 1]]} if id >= 600 else {}

	func crew_recipe(item: String) -> Dictionary:
		return {"needs": [["copper_ingot", 1]], "gives": 100} if item == "copper_nails" else {}


class WindowItems extends KeepItems:   # the player recipes of a metal window and its frame (recipes.json 838, 839)
	func crew_recipe(item: String) -> Dictionary:
		return {"metal_window": {"needs": [["iron_window_frame", 1], ["glass_pane", 4]], "gives": 1}, "iron_window_frame": {"needs": [["iron_ingot", 3]], "gives": 1}}.get(item, super(item))


class AheadItems:   # no yard, no crates: the town holds none of the goods
	func town_item_id(_kind: int) -> String:
		return ""

	func crew_pile_count(_pile: int, _owner: String) -> int:
		return 0

	func crew_recipe(_item: String) -> Dictionary:
		return {}


class AheadTrade:   # Skritch with `stock` copper ore at 4 copper each
	var stock: int = 10

	func town_item_offers(item: String) -> Array:
		return [["skritch", item, 4, 1]] if item == "copper_ore" and stock > 0 else []

	func town_buy(_npc: String, _item: String, _copper: int, count: int) -> bool:
		if stock < count:
			return false

		stock -= count
		return true


class FoodTable:
	func entry(item: String) -> Dictionary:
		return {"apple_summer": {"value": 7}, "blueberries": {"value": 4, "sell_lot": 250}}.get(item, {})


class BudgetTrade:   # three vendors with these town budgets (copper)
	var budgets: Dictionary = {"hob": 50, "durgrim": 480, "tobin": 50}

	func town_budget(npc_id: String) -> int:
		return int(budgets.get(npc_id, 0))


class FoodBudgetTrade extends BudgetTrade:   # Tobin buys no food (37bcd57a: Ithren, Edda)
	func town_buys(npc_id: String, _item: String) -> bool:
		return npc_id != "tobin"


class TribeNpcs:   # Skritch trades at the goblins' camp (a tribe member); Durgrim at the vendors' camp
	var npcs: Dictionary = {"skritch": {"id": "skritch", "tribe": "ragtooth"}, "durgrim": {"id": "durgrim"}}


class ToolItems:   # the piles by the fire: stone (pile 31), sticks (32), plant fibre (33); the fishing spear keeps a knife (recipes.json)
	var piles: Dictionary = {31: 5, 32: 5, 33: 0}
	var recipes = ToolRecipes.new()
	var table = ToolTable.new()

	func crew_recipe(item_id: String) -> Dictionary:
		return {"stone_axe": {"needs": [["stone", 1], ["stick", 1], ["twine", 2]]}, "stone_pickaxe": {"needs": [["stick", 2], ["stone", 3], ["twine", 2]]},
			"stone_knife": {"needs": [["stone", 2], ["stick", 1]]}, "fishing_spear": {"needs": [["stick", 1]]}}.get(item_id, {})

	func crew_pile_count(pile_id: int, _town_id: String) -> int:
		return int(piles.get(pile_id, 0))


class ToolTable:
	func number_of(item_id: String) -> int:
		return {"fishing_spear": 384, "stone_knife": 6}.get(item_id, 0)


class ToolRecipes:
	func makers_of(number: int) -> Array:
		return [number] if number > 0 else []

	func recipe(number: int) -> Dictionary:
		return {"keeps": [[7, 1]]} if number == 384 else {}


class WorthItems:   # rows by number: 11 summer apples (7 each), 12 blueberries (4 a bowl of 250), 13 seeds (1 for 100)
	var table: FoodTable = WorthTable.new()

	func town_item_id(n: int) -> String:
		return {11: "apple_summer", 12: "blueberries", 13: "flax_seeds"}.get(n, "")


class WorthTable extends FoodTable:
	func entry(item: String) -> Dictionary:
		return {"flax_seeds": {"value": 1, "sell_lot": 100}}.get(item, super.entry(item))


class SpareTown:   # the stone tools order's yard count: 238 sticks on the yard's piles, 5 by the fire, quota 210
	var done: bool = true

	func _yard_done(_t: Dictionary) -> bool:
		return done

	func _yard_count(_t: Dictionary, _item: String) -> int:
		return 238

	func _camp_has(_t: Dictionary, _item: String) -> int:
		return 5

	func _pile_count(_t: Dictionary, _item: String) -> int:
		return 20


class FoodItems:   # the camp larder: pile 1 holds 500 summer apples (number 11), pile 2 3,000 blueberries (number 12)
	var piles: Dictionary = {1: 500, 2: 3000}
	var table: FoodTable = FoodTable.new()

	func town_item_number(item: String) -> int:
		return 11 if item == "apple_summer" else 12

	func crew_pile_count(pile: int, _owner: String) -> int:
		return int(piles.get(pile, 0))

	func crew_pile_take(pile: int, _owner: String, n: int) -> Array:
		var took: int = mini(n, int(piles.get(pile, 0)))
		piles[pile] = int(piles.get(pile, 0)) - took
		return [11 if pile == 1 else 12, took]

	func crew_pile_goods(pile: int, _at: Vector3, _number: int, n: int, _owner: String) -> int:
		piles[pile] = int(piles.get(pile, 0)) + n
		return pile


class SleighItems:   # the yard's goods piles by item number (twine 21, stick 22); none to start
	var piles: Dictionary = {}

	func town_item_number(item: String) -> int:
		return 21 if item == "twine" else 22

	func town_item_id(kind: int) -> String:
		return "twine" if kind == 21 else "stick"

	func crew_pile_count(pile: int, _owner: String) -> int:
		return int(piles.get(pile, 0))

	func crew_pile_goods(pile: int, _at: Vector3, kind: int, n: int, _owner: String) -> int:
		var id: int = pile if pile >= 0 else kind
		piles[id] = int(piles.get(id, 0)) + n
		return id


class TwineTrade:   # Hob: twine at 2 copper, 1 a lot, `stock` of it
	var stock: int = 7

	func town_item_offers(item: String) -> Array:
		return [["hob", "twine", 2, 1]] if item == "twine" and stock > 0 else []

	func town_buy(_npc: String, _item: String, _copper: int, count: int) -> bool:
		if stock < count:
			return false

		stock -= count
		return true


class CampItems:   # one camp stone pile (id 77, 100 stones at 5, 0, 7)
	var piles: Dictionary = {77: 100}

	func crew_pile_count(pile: int, _owner: String) -> int:
		return int(piles.get(pile, 0))

	func crew_pile_take(pile: int, _owner: String, n: int) -> Array:
		var got: int = mini(int(piles.get(pile, 0)), n)
		piles[pile] = int(piles.get(pile, 0)) - got
		return [pile, got]

	func crew_item_pos(_id: int) -> Vector3:
		return Vector3(5.0, 0.0, 7.0)


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	preload("res://src/stream/town_food.gd")._vitals = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()   # food plan N2: town logic runs on pinned food kcal (town_food_pin.gd)
	DirAccess.make_dir_recursive_absolute(DIR)

	for f in ["town.json", "town.json.prev", "town.json.tmp"]:
		DirAccess.remove_absolute(DIR.path_join(f))

	clock = 300.0 * DAY + 9.0 * 3600.0
	var town = TownScript.new()
	town.game_seconds = func(): return clock
	town.ground_height = func(_x, _z): return 10.0
	town.setup(DIR)
	check(bool(town.cfg.get("pay", {}).get("account", false)), "town.json: the town account is on")
	var today: int = town._day(clock)
	var t: Dictionary = {"id": "ac", "name": "Ashby", "staff": ["ac_w", "ac_m"], "funds_copper": 0, "log": [], "hall": null, "x": 0.0, "z": 0.0, "jobs": [], "works": []}
	town.towns = [t]
	town.staff = {"ac_w": {"id": "ac_w", "town": "ac", "name": "Ivo", "role": "worker", "wage_copper": 20, "paid_day": today - 1, "owed_copper": 30},
		"ac_m": {"id": "ac_m", "town": "ac", "name": "Dag", "role": "miner", "wage_copper": 20, "paid_day": today - 1}}
	var w: Dictionary = town.staff["ac_w"]
	var m: Dictionary = town.staff["ac_m"]
	check(town._on_account(w) and town._on_account(m), "the staff are on the account")
	check(town._on_account({"role": "gatherer"}) and town._on_account({"role": "gatherer", "vendor": true, "shop": "gatherer_shop", "wage_copper": 20}) and town._on_account({"role": "tanner", "wage_copper": 60})
		and not town._on_account({"role": "farmer"}), "a forager and a tradesperson on a wage are on the account; the farmer (no wage) pays from his purse")

	# No coin, no larder food, no kitchen: the wage is credit; the meals are not bought; the old owed wages move onto the account.
	town._account_day(t, w, 21)
	check(int(w["account_copper"]) == 51 and not w.has("owed_copper") and int(t["funds_copper"]) == 0 and int(t.get("unfed_days", 0)) == 1,
		"no coin: 21 wage + 30 owed onto the account, the funds stay 0, one unfed day (%s)" % str(w))

	# The inn stands: the night comes off the account, no coin moves.
	t["works"] = ["inn"]
	var before: int = int(w["account_copper"])
	town._pay_inn(t, w)
	check(int(w["account_copper"]) == before - int(town.cfg["pay"].get("inn_night_copper", 5)) and int(t["funds_copper"]) == 0 and int(w.get("purse", 0)) == 0,
		"the inn night off the account (%d -> %d); no coin" % [before, int(w["account_copper"])])

	# Marga cooks in this town: the meals come on account with no coin in the funds (review #3068).
	town.staff["marga"] = {"id": "marga", "town": "ac", "name": "Marga", "role": "baker", "vendor": true}
	m["account_copper"] = 20
	t["funds_copper"] = 0
	t["unfed_days"] = 0
	town._account_day(t, m, 21)
	check(int(m["account_copper"]) == 20 + 21 - int(town.cfg["day"].get("meals_copper", 16)) - int(town.cfg["pay"].get("inn_night_copper", 5)) and int(t.get("unfed_days", 0)) == 0 and int(t["funds_copper"]) == 0,
		"Marga's kitchen in town, funds 0: meals and the inn night on account (%d), nobody unfed" % int(m["account_copper"]))
	town.staff.erase("marga")

	# A mortgage he cannot cover stays on the house, not on the town's cost (review #3068: counted once).
	t["homes"] = {"house_1": {"ids": ["ac_m"], "owed": 100}}
	t["house_1"] = {"state": "built"}
	m["account_copper"] = 1
	t["town_cost"] = 0
	town._pay_inn(t, m)
	check(int(t["homes"]["house_1"]["owed"]) == 99 and int(t.get("town_cost", 0)) == 0 and int(m["account_copper"]) == 0, "mortgage 3 with 1 on the account: the house owes 99, no town cost (%s)" % str(t["homes"]["house_1"]))
	t.erase("homes")
	t.erase("house_1")

	# Never below zero (Q7): the rest is the town's cost.
	m["account_copper"] = 2
	t["town_cost"] = 0
	var took: int = town._account_take(t, m, 16)
	check(took == 2 and int(m["account_copper"]) == 0 and int(t.get("town_cost", 0)) == 14, "an account of 2 pays 2 of 16; 14 is the town's cost")

	# Cash-outs: only above the reserve, one wage a day at most, the largest account first.
	w["account_copper"] = 100
	m["account_copper"] = 45
	w["purse"] = 0
	m["purse"] = 0
	var wd: int = town._wage_due(w)
	var md: int = town._wage_due(m)
	t["funds_copper"] = town._buy_reserve(t) + wd + 3
	town._cash_outs(t)
	check(int(w["account_copper"]) == 100 - wd and int(w["purse"]) == wd and int(m["purse"]) == 3 and int(m["account_copper"]) == 42 and int(t["funds_copper"]) == town._buy_reserve(t),
		"cash-out: Ivo one wage (%d) first, Dag the 3 above the reserve" % wd)
	town._cash_outs(t)
	check(int(m["purse"]) == 3, "nothing above the reserve: no cash-out")
	t["funds_copper"] = town._buy_reserve(t) + 500
	m["purse"] = 50
	town._cash_outs(t)
	check(int(m["purse"]) == 50 and int(w["purse"]) == wd * 2, "a purse at shop_min asks for nothing; Ivo gets one more wage a day")
	m["account_copper"] = 10
	m["purse"] = 0
	town._cash_outs(t)
	check(int(m["purse"]) == 0, "an account under cashout_min asks for nothing (md %d)" % md)

	# Camp stone for the builders (Lane A da20ac34: 1,318 stone on the camp pile while the hall waited for 96 and Tom tried to buy them):
	# a builder walks to the camp pile and takes the stone there.
	var real_items = town.items
	town.items = CampItems.new()
	var ct: Dictionary = {"id": "ct", "staff": [], "log": [], "jobs": [], "camp_piles": {"stone": 77}}
	var hall_job: Dictionary = {"id": "ct_town_hall_build", "kind": "build", "works": "town_hall", "stock": {}, "spare": {}}
	check(town._fetch_spot(ct, hall_job, "stone") == Vector3(5.0, 0.0, 7.0) and town._build_take(ct, hall_job, "stone", 12) == 12 and int(town.items.piles[77]) == 88,
		"the hall's builders walk to the camp's stone pile and take 12 stones there")
	town.items = real_items

	# The larder holds 3 days of the staff's meals before a trade is hired.
	check(not town._larder_holds(t), "an empty larder: no trade hired")
	var forage_cfg: Dictionary = town.cfg["forage"]
	town.cfg.erase("forage")
	check(town._larder_holds(t), "no forage block: no larder check")

	# The funds checks count the coin that leaves the funds (town growth step 6, 27 Dec 2026): an account wage is credit, so it counts
	# pay.account_cash_share of the wage; a tradesperson's purse wage counts in full.
	var share: float = float(town.cfg["pay"].get("account_cash_share", 0.25))
	town.staff["ac_h"] = {"id": "ac_h", "town": "ac", "name": "Rhun", "role": "hunter", "wage_copper": 40}
	t["staff"] = ["ac_w", "ac_m", "ac_h"]
	var cash: int = town.growth.cash_a_day(t)
	check(cash == 2 * ceili(20.0 * share) + ceili(40.0 * share) and cash < town._wages_a_day(t), "the day's coin: three account wages at %.2f, the hunter's too (F1: a tradesperson's wage goes on the account) (%d of %d wages)" % [share, cash, town._wages_a_day(t)])
	town.cfg["expand"]["stages"][1] = {"name": "hamlet", "radius_m": 300.0}   # no residents, buildings or works needed: only the funds and Tom's gate
	t["funds_copper"] = cash * int(town.cfg["expand"].get("upgrade_days", 3))
	var at_cash: String = town.growth.short_of(t)
	t["funds_copper"] -= 1
	check(not at_cash.contains("days of wages") and town.growth.short_of(t).contains("days of wages"), "the stage's funds check holds upgrade_days of that coin, not of the wages (%s; one less: %s)" % [at_cash, town.growth.short_of(t)])
	check(town.growth.cash_wage(town.staff["ac_w"], true) == ceili(float(town._day_wage(town.staff["ac_w"])) * share), "a growth hire counts the wage as paid, at the share")

	t["funds_copper"] = 10000
	check(town.growth.spend_floor(t, 3) == maxi(cash * 3, town._wages_a_day(t) * int(town.cfg.get("tools", {}).get("tool_reserve_days", 1))), "a spend leaves days of that coin, never less than the tools reserve of full wages")
	t["staff"] = ["ac_w", "ac_m"]
	check(town.growth.spend_floor(t, 1) == town._wages_a_day(t) * int(town.cfg.get("tools", {}).get("tool_reserve_days", 1)), "one day of account coin is under the tools reserve: the reserve holds (review #3124)")

	# Goods kept for the next builds (coordinator 27 Dec 2026, Lane A 702c4c02: Tom sold the lumber the hall needs): the open build order's
	# site needs, plus the full cost of the next town-list works with no build order; worked out once a day.
	town.items = KeepItems.new()
	town.cfg["town_list"] = {"rows": [["town_hall", 430, "", ""], ["blacksmith", 412, "", ""], ["smelter", 418, "", ""]]}
	town.cfg["keep"] = {"next_works": 2}
	t["works"] = []
	var many: Array = []

	for k in 30:
		many.append([600 + k, 0.0, 0.0, 0.0])

	t["jobs"] = [{"id": "ac_blacksmith_build", "kind": "build", "works": "blacksmith", "state": "open", "prio": 412, "site": 501, "sites": many, "waiting": [[700, 0.0, 0.0, 0.0]]}]
	t.erase("build_keep")
	var found: int = (JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/plans/town_hall.json"))["pieces"] as Array).filter(func(p): return int(p["bp"]) == 55).size()
	var keep_lumber: int = TownScript.StoreMaster.build_keep(town, t, "lumber")
	check(found > 0 and keep_lumber == 5 + 30 + 1 + 10 * found and TownScript.StoreMaster.build_keep(town, t, "stone") == 2 + 12 * found and TownScript.StoreMaster.build_keep(town, t, "copper_nails") == 16 * found,
		"kept off the sale: every site of the smithy order (30 sites and 1 waiting, past look_ahead 20) and the hall plan's %d foundations (lumber %d)" % [found, keep_lumber])
	check(TownScript.StoreMaster.build_keep(town, t, "clay") == 3 and TownScript.StoreMaster.build_keep(town, t, "copper_ingot") >= 1, "the smelter's blueprint by bp_n takes a slot; nails keep their copper ingots too")
	check(TownScript.StoreMaster.build_keep(town, t, "blueberries") == 0, "a good no build needs is not kept: it still sells")
	t["works"] = ["town_hall"]
	check(TownScript.StoreMaster.build_keep(town, t, "lumber") == keep_lumber, "worked out once a game day (t.build_keep)")
	t.erase("build_keep")
	check(TownScript.StoreMaster.build_keep(town, t, "lumber") == 36, "the hall stands: only the open order's sites are kept (%d)" % TownScript.StoreMaster.build_keep(town, t, "lumber"))

	# The town's income (coordinator 27 Dec 2026): over its keep, a build good or the sawmill's goods sell in full; any other good (flint,
	# food) keeps the month's share. With no build keeping lumber, the sawmill's lumber still sells in full (review #3127).
	check(TownScript.StoreMaster.sell_share(town, t, "lumber", 0.1) == 1.0 and TownScript.StoreMaster.sell_share(town, t, "flint", 0.1) == 0.1 and TownScript.StoreMaster.sell_share(town, t, "blueberries", 0.2) == 0.2
		and TownScript.StoreMaster.sell_share(town, t, "carrot", 0.2) == 1.0 and TownScript.StoreMaster.sell_share(town, t, "leather", 0.2) == 1.0,
		"lumber, the farm's carrots and leather sell in full over the keep; flint and foraged berries keep the month's share")
	t["jobs"] = []
	t["works"] = ["town_hall", "smelter"]
	t.erase("build_keep")
	check(TownScript.StoreMaster.build_keep(town, t, "lumber") == 0 and TownScript.StoreMaster.sell_share(town, t, "lumber", 0.1) == 1.0, "no build keeps lumber: the sawmill's lumber still sells in full (keep.income)")

	# Windows fitted later (coordinator 27 Dec 2026): a trader stocks metal windows, but no smith makes them yet: the window site is left out
	# (the frame stays open) and Tom does not buy them; once the Improved smithy makes them, the site has a source again (_reopen_left_out).
	t["works"] = ["town_hall", "smelter"]
	town.trade = ShelfTrade.new()
	check((town.cfg.get("fit_later", []) as Array).has("metal_window") and town._no_source(t, [["metal_window", 1]]) == "metal_window" and town._no_source(t, [["twine", 1]]) == "",
		"a trader stocks metal windows, but they are fitted later: the window site is left out; twine on the shelf still has a source")
	# Live 16460 (hall stopped at 217/642): the Improved smithy alone makes no window; its iron and glass need the Improved smelter and its ore
	# (R-NPC-TOWN-BUILD-PARTS, town_fit.gd inputs_ok). With those, the left-out window sites have a source again (_reopen_left_out).
	var keep_items = town.items
	var free_goods_was: Array = town.cfg.get("free_goods", [])
	town.items = WindowItems.new()
	t["works"] = ["town_hall", "smelter", "blacksmith", "blacksmithy"]
	check(town._no_source(t, [["metal_window", 1]]) == "metal_window", "the Improved smithy alone: no iron or glass made in town, so the window site stays left out")
	t["works"] = ["town_hall", "smelter", "blacksmith", "blacksmithy", "kiln", "smithy_shop", "improved_smelter"]
	town.cfg["free_goods"] = ["iron_ore", "sand"]
	check(town._no_source(t, [["metal_window", 1]]) == "", "the Improved smithy makes metal windows from the Improved smelter's iron and glass: the left-out window sites have a source again")
	town.cfg["free_goods"] = free_goods_was
	town.items = keep_items
	town.trade = null

	# The town pays the full price for a farmer's food only to the larder's need for trades.food_buy_days in portions and the food's keep
	# (Lane A da20ac34: 420 turnips for 1,265 copper on day 8; MONEY_MODEL.md s7 F2); leather only to its keep (F3).
	town.cfg["forage"] = forage_cfg   # erased above for the larder check
	var fw: Dictionary = {"id": "fw", "staff": ["a", "b"], "log": [], "jobs": []}
	const Food := preload("res://src/stream/town_food.gd")   # food plan F1b: the larder's need in kcal, in turnips (55 kcal)
	var fneed: int = mini(ceili(float(int(town.cfg["forage"].get("meal_items", 4)) * 2 * int(town.cfg.get("trades", {}).get("food_buy_days", 3)) * Food.portion_kcal(town)) / float(Food.kcal_of(town, "turnip"))), town._keep_ore(fw, "turnip"))
	check(TownScript.TownTrades.town_wants(town, fw, "turnip", 5000) == fneed and TownScript.TownTrades.town_wants(town, fw, "turnip", 3) == mini(3, fneed) and TownScript.TownTrades.town_wants(town, fw, "worm", 5000) == 5000
		and TownScript.TownTrades.town_wants(town, fw, "leather", 50) == 20, "an empty larder buys %d turnips of 5,000 (2 staff); leather to its keep of 20; a good that is no larder food is bought in full" % fneed)

	# The early mining crew (Dave 27 Dec 2026: "a mining crew can start anytime ... before the mountain road is finished"): with the yard done
	# and Mountain Rd still open, Tom may hire early_mining.miners miners and Pax plans one mine order a River Rd piece, once.
	const EarlyMining := preload("res://src/stream/town_early_mining.gd")
	var em: Dictionary = {"id": "em", "name": "Emberly", "staff": [], "funds_copper": 0, "log": [], "hall": null, "x": 0.0, "z": 0.0, "works": [],
		"roads": [{"to": "fresh", "name": "River Rd", "points": [[0.0, 0.0], [25.0, 0.0], [50.0, 0.0]]}],
		"jobs": [{"id": "em_yard1", "kind": "yard", "state": "done"}, {"id": "em_mountain_1", "kind": "road", "lanes": [-1.0, 1.0], "state": "open", "after": [], "workers": []}]}
	town.cfg["early_mining"] = {"on": false, "miners": 2, "pieces": 40}
	check(not EarlyMining.ready(town, em) and not em.has("early_mining"), "switch off: no early crew")
	town.cfg["early_mining"]["on"] = true
	check(town._road_stage(em) == "mountain" and EarlyMining.ready(town, em), "Mountain Rd open, the yard done: Tom may hire an early miner")
	var early: Array = (em["jobs"] as Array).filter(func(j): return bool(j.get("early", false)))
	check(early.size() == 2 and str(early[0]["id"]) == "em_freshmine1" and (early[0]["after"] as Array).has("em_fresh_1") and str(early[0]["kind"]) == "mine" and int(em["early_mining"]["orders"]) == 2,
		"one mine order a River Rd piece, each after its piece and the yard (%s)" % str(early.map(func(j): return j["id"])))
	check(not early.is_empty() and not town._waits_for_roads(em, early[0]) and town._waits_for_roads(em, {"id": "em_mine1", "kind": "mine"}), "the early orders skip the road hold; the Mountain Rd mining still waits")
	check(EarlyMining.ready(town, em) and (em["jobs"] as Array).size() == 4, "planned once")
	var em2: Dictionary = {"id": "em2", "name": "Ely", "staff": [], "log": [], "x": 0.0, "z": 0.0, "mining": true, "mine_areas": 1,
		"jobs": [{"id": "em2_mine1", "kind": "mine", "state": "done", "area": 1, "got": 0}, {"id": "em2_freshmine1", "kind": "mine", "state": "open", "early": true}]}
	town._next_mining_area(em2)
	check(bool(em2.get("mining_end", false)), "an open early River Rd order does not hold back the Mountain Rd mining areas (review)")
	town.staff["em_m1"] = {"id": "em_m1", "town": "em", "role": "miner"}
	town.staff["em_m2"] = {"id": "em_m2", "town": "em", "role": "miner"}
	em["staff"] = ["em_m1", "em_m2"]
	check(not EarlyMining.ready(town, em), "2 miners: the early crew is full until the harvest stage")
	em["jobs"][0]["state"] = "open"
	em["staff"] = []
	check(not EarlyMining.ready(town, em), "no yard yet: no early crew (their goods go to the yard)")
	em["jobs"][0]["state"] = "done"
	var en: Dictionary = {"id": "en", "name": "Nore", "staff": [], "funds_copper": 0, "log": [], "hall": null, "x": 0.0, "z": 0.0, "works": [], "places": {"mountain": [0.0, 600.0, 600.0]}, "rock_none": true, "rock_done": true, "centre": {"half_m": 10.0},
		"roads": [{"to": "fresh", "name": "River Rd", "points": [[0.0, 0.0], [25.0, 0.0], [50.0, 0.0]]}],
		"jobs": [{"id": "en_yard1", "kind": "yard", "state": "done"}, {"id": "en_fresh_1", "kind": "road", "state": "done", "after": [], "workers": []}]}
	check(town._mountain_road(en).is_empty() and not town._plan_road(en, "mountain"), "rock_none: no miners' road and no Mountain Rd (review of the rock reach fix)")
	check(EarlyMining.hire_ok(town, en) and int(en["early_mining"]["orders"]) == 2, "rock_none (water before the high ground), River Rd done: Tom may still hire the early crew (%s)" % str(en.get("early_mining")))
	em["places"] = {"mountain": [0.0, 600.0, 600.0]}
	check(EarlyMining.hire_ok(town, em) == EarlyMining.ready(town, em), "with a Mountain Rd before the harvest: hire_ok is the early crew test")


	# Pax's boulder survey counts each rock with the unbroken chunks of its talus apron (Dave 28 Dec 2026: his hand-found boulder field).
	const ItemsScript := preload("res://src/stream/server_items.gd")
	var si = ItemsScript.new()   # RefCounted: freed when it goes out of scope
	var talus_n: int = preload("res://src/shared/rock_skirt.gd").chunk_count(1)
	check(talus_n >= 10 and si._talus_left({"radius": 2.0, "skirt": [0.0, 0.0, 0.0], "sv": 1}) == talus_n, "a scree rock's whole talus counts (%d chunks)" % talus_n)
	check(si._talus_left({"radius": 2.0, "skirt": [0.0, 0.0, 0.0], "sv": 1, "chunks": {"0": [0, 10], 1: [4, 10]}}) == talus_n - 1, "a broken-up chunk no longer counts; a part-worked one does")
	check(si._talus_left({"radius": 2.0, "skirt": [0.0, 0.0, 0.0, 1]}) == 0 and si._talus_left({"radius": 2.0}) == 0, "a foot field's boulders are rows of their own; no skirt, no chunks")
	var lone: Array = [[Vector2(0.0, 0.0), Vector3.ZERO, 1 + talus_n]]
	check(ItemsScript.field_n(lone, Vector2.ZERO, 16.0, 10, 3) == 0 and ItemsScript.field_n(lone, Vector2.ZERO, 16.0, 10, 1) == 1 + talus_n, "one big rock with its apron is never a field alone (field_rocks 3), though its chunks count")
	var three: Array = lone + [[Vector2(6.0, 0.0), Vector3.ZERO, 1], [Vector2(0.0, 9.0), Vector3.ZERO, 1], [Vector2(40.0, 0.0), Vector3.ZERO, 1]]
	check(ItemsScript.field_n(three, Vector2.ZERO, 16.0, 10, 3) == 3 + talus_n, "a core with its apron and two rocks within 16 m: a pile of %d; the rock 40 m off is not in it" % (3 + talus_n))
	check(ItemsScript.field_n([[Vector2.ZERO, Vector3.ZERO, 1], [Vector2(5.0, 0.0), Vector3.ZERO, 1], [Vector2(0.0, 5.0), Vector3.ZERO, 1]], Vector2.ZERO, 16.0, 10, 3) == 0, "3 bare rocks are too few boulders (field_min 10)")
	# The river bank first (Lane A 5b93b701: River Rd gave stone and flint, no ore): bank orders on a line square to River Rd's last leg,
	# through River Rd's dry end, out on both sides by turns, ahead of the River Rd pieces; River Rd from its river end.
	town.cfg["early_mining"] = {"on": true, "miners": 2, "pieces": 40, "bank_pieces": 4, "bank_piece_m": 40.0}
	var eb: Dictionary = {"id": "eb", "name": "Brook", "staff": [], "funds_copper": 0, "log": [], "hall": null, "x": 0.0, "z": 0.0, "works": [],
		"places": {"fresh": [70.0, 0.0, 70.0]}, "roads": [{"to": "fresh", "name": "River Rd", "points": [[0.0, 0.0], [25.0, 0.0], [50.0, 0.0]]}],
		"jobs": [{"id": "eb_yard1", "kind": "yard", "state": "done"}, {"id": "eb_mountain_1", "kind": "road", "lanes": [-1.0, 1.0], "state": "open", "after": [], "workers": []}]}
	check(EarlyMining.ready(town, eb) and int(eb["early_mining"].get("bank", -1)) == 4 and int(eb["early_mining"]["orders"]) == 6, "River Rd 2 pieces and 4 bank pieces planned (%s)" % str(eb.get("early_mining")))
	var eb_jobs: Dictionary = {}

	for j in eb["jobs"]:
		eb_jobs[str(j["id"])] = j

	var bank1: Dictionary = eb_jobs.get("eb_bankmine1", {})
	var bank2: Dictionary = eb_jobs.get("eb_bankmine2", {})
	var bank3: Dictionary = eb_jobs.get("eb_bankmine3", {})
	check(not bank1.is_empty() and Vector2(float(bank1["a"][0]), float(bank1["a"][1])).is_equal_approx(Vector2(50.0, 0.0)) and Vector2(float(bank1["b"][0]), float(bank1["b"][1])).is_equal_approx(Vector2(50.0, 40.0))
		and Vector2(float(bank2["b"][0]), float(bank2["b"][1])).is_equal_approx(Vector2(50.0, -40.0)) and Vector2(float(bank3["a"][0]), float(bank3["a"][1])).is_equal_approx(Vector2(50.0, 40.0)),
		"the bank pieces run square to River Rd through its dry end (Lane A 656d3011: a start in the river was never reached), out on both sides by turns (%s %s)" % [str(bank1.get("a")), str(bank1.get("b"))])
	check(bool(bank1.get("early", false)) and (bank1["after"] as Array).has("eb_fresh_2") and (bank1["after"] as Array).has("eb_yard1") and not town._waits_for_roads(eb, bank1),
		"a bank order is an early order after River Rd's last piece and the yard")
	check(int(bank1["prio"]) < int(bank3["prio"]) and int(bank3["prio"]) < int(eb_jobs["eb_freshmine2"]["prio"]) and int(eb_jobs["eb_freshmine2"]["prio"]) < int(eb_jobs["eb_freshmine1"]["prio"]),
		"the nearest bank piece first, then the River Rd pieces from the river end")
	var eb2: Dictionary = eb.duplicate(true)
	eb2["jobs"] = (eb2["jobs"] as Array).filter(func(j): return not str(j["id"]).contains("bankmine"))
	eb2["early_mining"] = {"day": 0, "orders": 2}
	check(EarlyMining.ready(town, eb2) and int(eb2["early_mining"].get("bank", -1)) == 4 and (eb2["jobs"] as Array).filter(func(j): return str(j["id"]).contains("bankmine")).size() == 4,
		"a town planned before the bank orders gets them once")
	var eb3: Dictionary = eb.duplicate(true)
	eb3.erase("early_mining")
	eb3.erase("places")
	eb3["jobs"] = (eb3["jobs"] as Array).filter(func(j): return not bool(j.get("early", false)))
	check(EarlyMining.ready(town, eb3) and int(eb3["early_mining"].get("bank", -1)) == 0, "no fresh water spot: no bank orders, and it does not ask again")
	var eb4: Dictionary = eb.duplicate(true)
	eb4.erase("early_mining")
	eb4["jobs"] = (eb4["jobs"] as Array).filter(func(j): return not bool(j.get("early", false)))
	town.water_depth = func(v: Vector3) -> float: return 1.0 if v.x > 60.0 - v.z * 0.25 else 0.0   # the river bends toward the town further along the bank
	EarlyMining.ready(town, eb4)
	town.water_depth = Callable()
	var bank3w: Dictionary = (eb4["jobs"] as Array).filter(func(j): return str(j["id"]) == "eb_bankmine3")[0]
	check(Vector2(float(bank3w["a"][0]), float(bank3w["a"][1])).is_equal_approx(Vector2(50.0, 40.0)) and Vector2(float(bank3w["b"][0]), float(bank3w["b"][1])).is_equal_approx(Vector2(40.0, 80.0)),
		"a piece end in the water moves back toward the town in 5 m steps to dry ground (review #3136) (%s)" % str(bank3w["b"]))

	# Ore bought ahead (Lane A 8644956e: Tom walked to the stalls d4-d7 with 1,270-1,587 copper and bought nothing while the hall's lot was
	# open): the ore for the ingots of the goods the builds keep, while Skritch has it, kept in t.store for the smith's order.
	var items_was = town.items
	var trade_was = town.trade
	var keep_was: Variant = town.cfg.get("keep")
	var parts_was: Dictionary = (town.cfg.get("part_recipes", {}) as Dictionary).duplicate(true)
	town.items = AheadItems.new()
	var skritch: AheadTrade = AheadTrade.new()
	town.trade = skritch
	town.cfg["part_recipes"]["copper_nails"] = {"needs": [["copper_ingot", 1]], "gives": 100}
	town.cfg["keep"] = {"buy_ahead": ["copper_ore"], "ahead_days": 0}
	var ba: Dictionary = {"id": "ba", "name": "Ashby", "staff": [], "log": [], "jobs": [], "works": ["smelter"], "funds_copper": 1000,
		"build_keep": {"day": town._day(town._now()), "goods": {"copper_nails": 2000}}}
	check(TownScript.StoreMaster.buy_ahead(town, ba) == 10 and int(ba["store"].get("copper_ore", 0)) == 10 and int(ba["funds_copper"]) == 960 and skritch.stock == 0,
		"2,000 nails kept for the next builds: Tom buys the 10 copper ore Skritch has, ahead (%s, funds %d)" % [str(ba.get("store")), int(ba["funds_copper"])])
	skritch.stock = 20
	check(TownScript.StoreMaster.buy_ahead(town, ba) == 10 and int(ba["store"]["copper_ore"]) == 20 and skritch.stock == 10, "the next day: only the 10 more the 20 ingots need")
	check(TownScript.StoreMaster.buy_ahead(town, ba) == 0, "the store holds the ore for every ingot: no more")
	ba["store"] = {}
	ba["jobs"] = [{"id": "ba_smith", "kind": "smith", "state": "open", "stock": {"copper_ore": 12}, "hold": {"copper_ore": 1}, "made": {"copper_ingot": 2}}]
	skritch.stock = 20
	check(TownScript.StoreMaster.buy_ahead(town, ba) == 5 and int(ba["store"]["copper_ore"]) == 5, "the smith's order holds 13 ore and 2 ingots: only 5 more (review #3136: no double buy)")
	ba["jobs"] = []
	ba["store"] = {}
	skritch.stock = 20
	var free_was: Array = (town.cfg.get("free_goods", []) as Array).duplicate()
	town.cfg["free_goods"] = ["copper_ore"]   # the town makes the ingot from its own ore (_town_makes): Tom buys only buy_share
	var share_n: int = ceili(20.0 * float(town.cfg.get("buy_share", 0.2)))
	check(TownScript.StoreMaster.buy_ahead(town, ba) == share_n and int(ba["store"]["copper_ore"]) == share_n, "the town makes its own ingots: only buy_share of the ore ahead (%d)" % share_n)
	town.cfg["free_goods"] = free_was
	ba["store"] = {}
	ba["funds_copper"] = 2
	check(TownScript.StoreMaster.buy_ahead(town, ba) == 0 and int(ba["funds_copper"]) == 2, "no coin over the floor: no buy")
	town.cfg["keep"] = {}
	ba["funds_copper"] = 1000
	check(TownScript.StoreMaster.buy_ahead(town, ba) == 0, "keep.buy_ahead empty (the code default): no buy ahead")
	town.items = items_was
	town.trade = trade_was
	town.cfg["part_recipes"] = parts_was
	town.cfg.erase("keep")

	if keep_was != null:
		town.cfg["keep"] = keep_was

	# Tom sells the larder's food over its keep (Lane A 6bcd5350: 110,960 food in the larder, none sold, funds 2,028 -> 1,075 in 7 days).
	var food_items_was = town.items
	var food_cfg_was: Variant = town.cfg.get("trades", {}).get("food_sale_a_day")
	var fi: FoodItems = FoodItems.new()
	town.items = fi
	town.cfg["trades"]["food_sale_a_day"] = 200
	var fl: Dictionary = {"id": "fl", "staff": ["a", "b"], "log": [], "jobs": [], "x": 0.0, "z": 0.0, "centre": {"stone": [0.0, 0.0]}, "camp_piles": {"blueberries": 2, "apple_summer": 1}}
	var food_lot: Array = TownScript.StoreMaster.food_lot(town, fl)
	check(food_lot.size() == 1 and food_lot[0] == ["apple_summer", 11, 200, false, "camp"] and int(fi.piles[1]) == 300,
		"72,000 kcal (120 portions) over a keep of 80: Tom takes 40 portions (24,000 kcal), 200 apples, the most valued food first (%s)" % str(food_lot))
	food_lot[0][2] = 50
	TownScript.StoreMaster.lot_back(town, fl, food_lot[0])
	check(int(fi.piles[1]) == 350, "the 50 apples nobody bought go back to their larder pile (%d)" % int(fi.piles[1]))
	town.cfg["trades"]["food_sale_a_day"] = 5000
	food_lot = TownScript.StoreMaster.food_lot(town, fl)
	var food_n: int = 0

	for row in food_lot:
		food_n += int(row[2])

	check(food_n == 50 and int(fi.piles[1]) == 300 and int(fi.piles[2]) == 3000, "a big day's most: 350 apples and 3,000 blueberries are 54,000 kcal, 90 portions of 600; the keep of 80 stays, the rest (6,000 kcal) is 50 apples (%d)" % food_n)
	check(TownScript.StoreMaster.food_lot(town, fl).is_empty(), "at the keep: nothing more")
	town.cfg["trades"]["food_sale_a_day"] = 200
	fi.piles = {1: 0, 2: 30000}
	food_lot = TownScript.StoreMaster.food_lot(town, fl)
	check(food_lot.size() == 1 and int(food_lot[0][2]) == 18000 and int(fi.piles[2]) == 12000, "30,000 blueberries are 200 portions over a keep of 80: Tom takes 120 portions (72,000 kcal), 72 whole bowls (%s)" % str(food_lot))
	fi.piles = {1: 0, 2: 3000}
	check(TownScript.StoreMaster.food_lot(town, fl).is_empty(), "3,000 blueberries (20 portions) are under the keep of 80 portions: no food sale (Lane B 7873c876: 15,328 blueberries held the gatherers off)")
	check(preload("res://src/stream/town_money.gd").larder_portions(town, fl) == 20, "the larder counts portions of 600 kcal (food plan F1b): 3,000 blueberries are 12,000 kcal, 20 portions (%d)" % preload("res://src/stream/town_money.gd").larder_portions(town, fl))
	fi.piles = {1: 500, 2: 3000}
	town.cfg["trades"]["food_sale_a_day"] = 0
	check(TownScript.StoreMaster.food_lot(town, fl).is_empty(), "trades.food_sale_a_day 0: no food sale")
	# Tom's round: the vendors with the most coin for town goods first; the lot's most valued goods first (Lane B 7873c876: Hob took every
	# lot whole at 1 copper a seed lot while Durgrim held 481 copper of the town's own buys).
	var money_trade_was = town.trade
	town.trade = BudgetTrade.new()
	var order: Array = preload("res://src/stream/town_money.gd").buyer_order(town, ["hob", "durgrim", "tobin"])
	check(order == ["durgrim", "hob", "tobin"], "the vendor with the most coin first; equal budgets keep the sell_to order (%s)" % str(order))
	town.trade = FoodBudgetTrade.new()
	order = preload("res://src/stream/town_money.gd").buyer_order(town, ["hob", "durgrim", "tobin"])
	check(order == ["tobin", "durgrim", "hob"], "a vendor who buys no food first, then the most coin (Lane A 37bcd57a: Ithren and Edda unused) (%s)" % str(order))
	town.trade = money_trade_was
	var npcs_was = town.npcs
	town.npcs = TribeNpcs.new()
	var ore_offers: Array = town._outside_first([["skritch", "copper_ore", 4, 1], ["durgrim", "copper_ore", 5, 1]])
	check(ore_offers.size() == 1 and str(ore_offers[0][0]) == "durgrim" and town._outside_first([["skritch", "copper_ore", 4, 1]]).is_empty(),
		"no buy from afar: Skritch's ore at the goblins' camp is left out; Durgrim's at the vendors' camp stays (Lane A 37bcd57a) (%s)" % str(ore_offers))
	town.npcs = npcs_was
	var Money = preload("res://src/stream/town_money.gd")
	var tool_items_was = town.items
	town.items = ToolItems.new()
	var tt: Dictionary = {"id": "tt", "camp_piles": {"stone": 31, "stick": 32, "plant_fibre": 33}, "kit": {}}
	var spare_was = town.cfg["startup"].get("spare_tools", null)
	town.cfg["startup"].erase("spare_tools")
	check(Money.pick(town, tt, {"made": 0}, false) == "stone_pickaxe", "the crew's own pickaxes first, twine or not")
	check(Money.pick(town, tt, {"made": 0}, true) == "stone_knife", "no twine and no fibre for the axe: a stone knife from the stone and sticks by the fire (S2b)")
	town.items.piles[33] = 6
	check(Money.pick(town, tt, {"made": 0}, true) == "stone_axe", "fibre for 2 twine by the fire: the axe, as before")
	town.items.piles[33] = 0
	tt["kit"] = {"twine": 2}
	check(Money.pick(town, tt, {"made": 1}, true) == "stone_pickaxe", "twine in the kit: axes and pickaxes in turn, as before")
	tt["kit"] = {}
	town.cfg["startup"]["spare_tools"] = ["fishing_spear"]
	check(not Money.can_make(town, tt, "fishing_spear") and Money.pick(town, tt, {"made": 0}, true) == "stone_axe", "the fishing spear keeps a knife: never a spare tool (R-NPC-SAME-RULES); the axe, the step gathers for it")
	town.items.piles[31] = 1
	town.cfg["startup"]["spare_tools"] = ["stone_knife"]
	check(Money.pick(town, tt, {"made": 0}, true) == "stone_axe", "one stone by the fire: no knife either; the axe")
	if spare_was == null:
		town.cfg["startup"].erase("spare_tools")
	else:
		town.cfg["startup"]["spare_tools"] = spare_was
	town.items = tool_items_was
	town.items = WorthItems.new()
	var rows: Array = [["s", 13, 500, true], ["b", 12, 500, false, "camp"], ["a", 11, 5, false, "camp"]]
	var by: Array = preload("res://src/stream/town_money.gd").by_worth(town, rows)
	check(by.map(func(r): return int(r[1])) == [11, 12, 13] and is_same(by[0], rows[2]), "the lot by worth per item: apples, blueberries, seeds; the same row arrays (%s)" % str(by))
	# The stone tools crew takes the yard's goods over their quota (Lane B 7873c876: the order ended at 06:10 each day, the yard held 238 sticks).
	var tools_yard = preload("res://src/stream/town_tools.gd")
	var st: SpareTown = SpareTown.new()
	var ty: Dictionary = {"yard": {}, "inventory": {"stick": [243, 210]}}
	check(tools_yard.yard_spare(st, ty, "stick") == 20, "33 sticks over the quota of 210, but only 20 on the yard's piles: 20 spare")
	check(tools_yard.yard_spare(st, ty, "stone") == 0 and tools_yard.yard_spare(st, {"yard": {}}, "stick") == 0, "no count for the good (or none yet): none spare")
	st.done = false
	check(tools_yard.yard_spare(st, ty, "stick") == 0, "the yard not done: none spare")
	town.items = food_items_was

	if food_cfg_was == null:
		town.cfg["trades"].erase("food_sale_a_day")
	else:
		town.cfg["trades"]["food_sale_a_day"] = food_cfg_was

	# An empty buy round waits trades.buy_retry_h (Lane A 6bcd5350: 27 rounds in 7 days for goods nobody had).
	var bt_keep: Variant = town.cfg.get("keep")
	town.cfg["keep"] = {}
	var bt_day: int = town._day(town._now())   # the buy is due today
	var bt: Dictionary = {"id": "bt", "staff": [], "log": [], "jobs": [], "works": [], "funds_copper": 500, "buy_due": bt_day}
	check(TownScript.StoreMaster.buy_go(town, bt), "Tom's buy is due: the round goes")
	TownScript.StoreMaster.buy_trip(town, bt)
	check(bt.has("buy_none_s") and not TownScript.StoreMaster.buy_go(town, bt) and int(bt["funds_copper"]) == 500, "a round that bought nothing: no buy round for a while")
	bt["buy_none_s"] = town._now() - (float(town.cfg["trades"].get("buy_retry_h", 3.0)) + 0.1) * 3600.0
	check(TownScript.StoreMaster.buy_go(town, bt), "trades.buy_retry_h later: the buy round goes again")
	town.cfg.erase("keep")

	if bt_keep != null:
		town.cfg["keep"] = bt_keep

	# The log sleigh's twine on Tom's round (Lane A 6bcd5350: "the log sleigh waits for twine" d4-d8; Hob sells twine).
	var sl_items_was = town.items
	var sl_trade_was = town.trade
	var sl_items: SleighItems = SleighItems.new()
	var hob: TwineTrade = TwineTrade.new()
	town.items = sl_items
	town.trade = hob
	var sl: Dictionary = {"id": "sl", "staff": [], "log": [], "funds_copper": 100, "buy_reserve": 90, "sleighs": 0, "carting": true, "sleigh_h": 0,
		"jobs": [{"id": "sl_yard1", "kind": "yard", "state": "done"}], "yard": {"x": 0.0, "z": 0.0, "dir": 0.0, "half_l": 20.0, "half_w": 10.0, "piles": {}, "goods": []}}
	check(TownScript.StoreMaster.buy_sleigh(town, sl) == 5 and int(sl_items.piles.get(21, 0)) == 5 and int(sl["funds_copper"]) == 90 and hob.stock == 2 and not sl.has("sleigh_h"),
		"the sleigh waits for 8 twine: Tom buys 5 down to the reserve, onto the yard; the sleigh is tried again today (%s, funds %d)" % [str(sl_items.piles), int(sl["funds_copper"])])
	hob.stock = 10
	sl["funds_copper"] = 200
	check(TownScript.StoreMaster.buy_sleigh(town, sl) == 3 and int(sl_items.piles.get(21, 0)) == 8, "the next round: only the 3 still short")
	check(TownScript.StoreMaster.buy_sleigh(town, sl) == 0, "8 twine on the yard: no more")
	sl_items.piles.clear()
	sl["carting"] = false
	check(TownScript.StoreMaster.buy_sleigh(town, sl) > 0, "not carting yet, the yard done: the sleigh is due, so its twine is bought (Lane A 37bcd57a: the sleigh came d5)")
	sl_items.piles.clear()
	sl["carting"] = true
	sl["sleighs"] = 1
	check(TownScript.StoreMaster.buy_sleigh(town, sl) == 0, "the sleigh is made: no twine bought")
	sl["sleighs"] = 0
	sl["jobs"][0]["state"] = "open"
	sl["yard"].erase("half_l")
	check(TownScript.StoreMaster.buy_sleigh(town, sl) == 0, "no yard laid out yet: no twine bought")
	town.items = sl_items_was
	town.trade = sl_trade_was

	# The Store Master walks the buy round on Tom's day off (Lane A 5b93b701: Tom off d5 and d6, nothing bought for the works).
	var wr_day: int = town._day(town._now())
	town.staff["wr_tom"] = {"id": "wr_tom", "town": "wr", "role": "manager", "paid_day": wr_day}
	town.staff["wr_silas"] = {"id": "wr_silas", "town": "wr", "role": "keeper", "paid_day": wr_day}
	town.staff["wr_w"] = {"id": "wr_w", "town": "wr", "role": "worker", "paid_day": wr_day}
	var wr: Dictionary = {"id": "wr", "staff": ["wr_tom", "wr_silas", "wr_w"], "jobs": [], "log": []}
	check(TownScript.StoreMaster.walks_round(town, wr, town.staff["wr_tom"]) and not TownScript.StoreMaster.walks_round(town, wr, town.staff["wr_silas"]) and not TownScript.StoreMaster.walks_round(town, wr, town.staff["wr_w"]),
		"Tom works today: he walks the round, not the Store Master")
	town.staff["wr_tom"]["paid_day"] = wr_day - 1
	check(not TownScript.StoreMaster.walks_round(town, wr, town.staff["wr_tom"]) and TownScript.StoreMaster.walks_round(town, wr, town.staff["wr_silas"]), "Tom's day off: the Store Master walks the round")
	town.staff["wr_tom"]["paid_day"] = wr_day
	town.staff["wr_tom"]["last_birth_day"] = wr_day   # on leave after a birth (town_family.gd on_leave): paid, but kept at home
	check(town.family.on_leave(town.staff["wr_tom"]) and not TownScript.StoreMaster.walks_round(town, wr, town.staff["wr_tom"]) and TownScript.StoreMaster.walks_round(town, wr, town.staff["wr_silas"]),
		"Tom paid but on leave: the Store Master walks the round (review #3136)")
	town.staff["wr_tom"]["paid_day"] = wr_day - 1
	town.staff["wr_silas"]["paid_day"] = wr_day - 1
	check(not TownScript.StoreMaster.walks_round(town, wr, town.staff["wr_silas"]), "both off: nobody walks it")
	for id in ["wr_tom", "wr_silas", "wr_w"]:
		town.staff.erase(id)

	print("test_town_account: %d failures" % failures)
	quit(1 if failures > 0 else 0)
