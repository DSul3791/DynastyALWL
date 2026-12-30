extends SceneTree

# Food plan F1 (src/stream/town_food.gd; /mnt/project-files/design/FOOD_SYSTEM_PLAN.md v1.1): a staff day is 2 rations of 1,200 kcal off
# the larder (camp piles first), not 4 items of any kind; raw grain feeds nothing; the NPC food need fills only when fed; the temple bowl
# comes off the larder at its green level and is eaten on the spot; the farmer's winter keep is his household's rations in kcal.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_food.gd

const TownFood := preload("res://src/stream/town_food.gd")
const DAY := 86400.0

var failures: int = 0


class FakeItems:
	@warning_ignore("unused_private_class_variable")
	var _vitals_cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/vitals.json"))
	var vitals: Dictionary = {"fed": 0.0}
	var synced: int = 0
	@warning_ignore("unused_private_class_variable")
	var _dirty: bool = false
	var season: String = ""   # "": no _season_of answer (the keep in every season)

	func vitals_of(_peer: int) -> Dictionary:
		return vitals

	func _sync_vitals(_peer: int, _force: bool) -> void:
		synced += 1


class PileItems extends FakeItems:
	var piles: Dictionary = {}

	func crew_pile_count(pile_id: int, _town: String) -> int:
		return int(piles.get(pile_id, -1))

	func crew_pile_take(pile_id: int, _town: String, most: int) -> Array:
		var n: int = mini(int(piles.get(pile_id, 0)), most)
		piles[pile_id] = int(piles.get(pile_id, 0)) - n
		return [1, n]


class SeasonItems extends FakeItems:
	func _season_of(_at: Vector3) -> String:
		return season


class FakeFamily:
	func age(rec: Dictionary) -> int:
		return int(rec.get("years", -1))

	func stage(years: int) -> String:
		return "child" if years < 18 else "adult"


# The ServerTown calls TownFood makes: the larder lists, the camp and yard piles (item -> count in t.camp / t.yard), the clock.
class FakeTown:
	var cfg: Dictionary = {"forage": {"foods": ["blueberries", "turnip", "potato", "mint"]}, "farm": {"food_store": {"eat": ["carrot", "turnip"]}}}
	var items = FakeItems.new()
	var staff: Dictionary = {}
	var family = null
	var clock: float = 200.0 * 86400.0
	@warning_ignore("unused_private_class_variable")
	var _dirty: bool = false

	func _larder_foods() -> Array:
		return (cfg["forage"]["foods"] as Array) + (cfg["farm"]["food_store"]["eat"] as Array)

	func _camp_has(t: Dictionary, item: String) -> int:
		return int(t.get("camp", {}).get(item, 0))

	func _yard_count(t: Dictionary, item: String) -> int:
		return int(t.get("yard", {}).get(item, 0))

	func _camp_take(t: Dictionary, item: String, n: int) -> int:
		var got: int = mini(_camp_has(t, item), n)
		t["camp"][item] = _camp_has(t, item) - got
		return got

	func _yard_take(t: Dictionary, item: String, n: int) -> int:
		var got: int = mini(_yard_count(t, item), n)
		t["yard"][item] = _yard_count(t, item) - got
		return got

	func _now() -> float:
		return clock

	func _day(at: float) -> int:
		return floori(at / 86400.0)

	var farmers: int = 1

	func _role_count(_t: Dictionary, _role: String) -> int:
		return farmers


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var town := FakeTown.new()

	# 1. Kcal data (vitals.json): raw grain feeds 0; the larder roots have kcal from their weights.
	check(TownFood.kcal_of(town, "wheat") == 0 and TownFood.kcal_of(town, "barley") == 0 and TownFood.kcal_of(town, "oats") == 0 and TownFood.kcal_of(town, "rye") == 0,
		"a raw grain kernel feeds nothing (was wheat 120 kcal a 0.045 g grain)")
	check(TownFood.kcal_of(town, "potato") == 115 and TownFood.kcal_of(town, "onion") == 60 and TownFood.kcal_of(town, "parsnip") == 75 and TownFood.kcal_of(town, "radish") == 3,
		"potato, onion, parsnip and radish have kcal")
	check(TownFood.foods(town) == ["blueberries", "turnip", "potato", "carrot"], "the larder foods that feed, each once (mint has no kcal) (%s)" % str(TownFood.foods(town)))
	check(TownFood.day_kcal(town) == 2400, "a staff day is 2 rations of 1,200 kcal")

	# 2. A day of meals by kcal: 4 blueberries are no longer a day.
	var t: Dictionary = {"id": "f", "staff": ["a"], "camp": {"blueberries": 4}, "yard": {}}
	check(not TownFood.eat_day(town, t) and int(t["camp"]["blueberries"]) == 4, "4 blueberries (16 kcal) are not a day of meals; nothing taken")
	t = {"id": "f", "staff": ["a"], "camp": {"turnip": 10}, "yard": {"potato": 100, "blueberries": 50}}
	check(TownFood.larder_kcal(town, t) == 550 + 11500 + 200, "the larder in kcal: camp and yard piles (%d)" % TownFood.larder_kcal(town, t))
	check(TownFood.eat_day(town, t) and int(t["camp"]["turnip"]) == 0 and int(t["yard"]["potato"]) == 83 and int(t["yard"]["blueberries"]) == 50 and int(t.get("larder_meals", 0)) == 1,
		"a day: the camp turnips first (550 kcal), then the yard pile with the most kcal (17 potatoes) (%s)" % str(t))
	t = {"id": "f", "staff": ["a"], "camp": {}, "yard": {"potato": 20}}
	check(not TownFood.eat_day(town, t) and int(t["yard"]["potato"]) == 20, "2,300 kcal on the larder: no day of meals, nothing taken")

	# 2b. A short larder holds its food off the sales (F1c): full_days (10) of meals for 1 staff = 40 portions, 24,000 kcal.
	t = {"id": "f", "staff": ["a"], "camp": {}, "yard": {"potato": 200}}   # 23,000 kcal
	check(TownFood.larder_short(town, t) and TownFood.sale_cap(town, "potato", TownFood.surplus_kcal(town, t)) == 0 and TownFood.sale_cap(town, "mint", 0) > 100000 and TownFood.sale_cap(town, "stone", 0) > 100000,
		"23,000 kcal: short; no potato for sale; mint (no kcal) and stone have no cap")
	t["yard"]["potato"] = 220   # 25,300 kcal
	check(not TownFood.larder_short(town, t) and TownFood.surplus_kcal(town, t) == 1300 and TownFood.sale_cap(town, "potato", 1300) == 11, "25,300 kcal: 1,300 over its keep, 11 potatoes for sale")
	var fwas: Dictionary = town.cfg["forage"]
	town.cfg.erase("forage")
	check(TownFood.surplus_kcal(town, t) == -1 and TownFood.sale_cap(town, "potato", -1) > 100000, "no forage block: no kcal keep")
	town.cfg["forage"] = fwas

	# 3. Fed: the need fills only while his last daily meal charge fed him (the charge runs after breakfast: a flag, not a day mark).
	var rec: Dictionary = {"id": "a"}
	check(TownFood.fed(town, rec), "a record never marked counts as fed (moved-in vendor, old save)")
	TownFood.mark_fed(rec, false)
	check(not TownFood.fed(town, rec), "the charge found no food: not fed")
	TownFood.mark_fed(rec, true)
	town.clock += DAY * 0.9   # the next morning's breakfast, before the next charge
	check(TownFood.fed(town, rec), "fed holds until the next charge (breakfast fills)")


	# 3b. A road camp's piles (item -> pile id) by kcal (food plan F1b).
	var pitems := PileItems.new()
	town.items = pitems
	pitems.piles = {1: 4, 2: 30}   # 4 blueberries, 30 turnips (1,666 kcal)
	var camp: Dictionary = {"blueberries": 1, "turnip": 2}
	check(TownFood.piles_kcal(town, t, camp) == 1666 and not TownFood.eat_piles(town, t, camp, 2400) and int(pitems.piles[2]) == 30, "a camp with 1,666 kcal: no day of meals, nothing taken")
	pitems.piles[2] = 60
	check(TownFood.eat_piles(town, t, camp, 2400) and int(pitems.piles[2]) == 16 and int(pitems.piles[1]) == 4, "a camp day: 44 turnips (the pile with the most kcal)")
	town.items = null
	check(TownFood.kcal_of(town, "turnip") == 55, "no item server: kcal from vitals.json all the same")
	town.items = FakeItems.new()

	# 4. The temple bowl: off the larder only at its green level (10 staff days after the bowl), eaten on the spot.
	t = {"id": "f", "staff": ["a"], "camp": {}, "yard": {"potato": 218}}   # 25,070 kcal: over 10 staff days (24,000) + the bowl (600)
	check(TownFood.take_bowl(town, t) and int(t["yard"]["potato"]) == 212, "the bowl takes 600 kcal (6 potatoes) while 10 staff days stay")
	t["yard"]["potato"] = 213   # 24,495 kcal: under 24,600
	check(not TownFood.take_bowl(town, t) and int(t["yard"]["potato"]) == 213, "under the green level: no bowl, nothing taken")
	town.items.vitals["fed"] = 2000.0
	check(TownFood.feed_peer(town.items, 1, 600) and is_equal_approx(float(town.items.vitals["fed"]), 2400.0) and town.items.synced == 1, "the bowl fills the stomach up to its cap")
	check(TownFood.full(town.items, 1) and not TownFood.feed_peer(town.items, 1, 600), "a full stomach takes no bowl")

	# 5. The farmer's household and his winter keep.
	t = {"id": "f", "staff": ["f1"], "homes": {"h1": {"ids": ["f1", "w1", "c1"]}}, "people": {"w1": {"years": 30}, "c1": {"years": 6}}}
	town.staff = {"f1": {"id": "f1", "years": 40}}
	check(TownFood.household_rations(town, t, town.staff["f1"]) == 6, "no family helper: 2 rations each of 3")
	town.family = FakeFamily.new()
	check(TownFood.household_rations(town, t, town.staff["f1"]) == 5, "a child eats 1 ration: 2 + 2 + 1")
	check(TownFood.household_rations(town, t, {"id": "x"}) == 2, "no home yet: his own 2 rations")
	check(TownFood.winter_kcal(town, t, town.staff["f1"]) == 5 * 1200 * 91, "winter keep: 5 rations x 1,200 kcal x 91 days (was 60 turnips, 1.4 days)")
	town.items = SeasonItems.new()
	town.items.season = "summer"
	check(TownFood.winter_kcal(town, t, town.staff["f1"]) == 0, "summer: no keep, last winter's store goes back to the sale")
	town.items.season = "autumn"
	check(TownFood.winter_kcal(town, t, town.staff["f1"]) == 546000, "autumn: the keep")
	check(TownFood.keep_of(town, "turnip", 20, 0, 550) == [10, 0, 0], "550 kcal short: he keeps 10 turnips of 20")
	check(TownFood.keep_of(town, "turnip", 20, 5, -110) == [0, 2, 0], "110 kcal over: 2 kept turnips go back to the sale")
	check(TownFood.keep_of(town, "turnip", 3, 0, 1000) == [2, 0, 890], "short more than the sale: he keeps half of it (keep_share), rounded up")
	check(TownFood.keep_of(town, "turnip", 200, 0, 546000) == [100, 0, 540500], "a big shortfall: still only half of each sale kept, the rest sold")
	check(TownFood.keep_of(town, "wheat", 50, 7, 1000) == [0, 7, 1000], "grain is no root-cellar food: none kept, the kept grain offered again")
	check(TownFood.keep_of(town, "radish", 50, 0, 1000) == [0, 0, 1000], "a radish does not keep (not in food.keep_foods): all sold")
	check(TownFood.store_kcal(town, {"turnip": 10, "potato": 2, "wheat": 999}) == 780, "a store's kcal")

	# 6. The farmer's winter market stock (food plan 3.7 part 3, F8c-1).
	town.clock = 400.0 * 86400.0   # day 400: year 1
	check(TownFood.stock_kcal(town, t, town.staff["f1"]) == 65520, "his first winter: 1 ration a day for each 5 of the town's 3 people, 91 days (0.6 x 1,200 x 91)")
	town.farmers = 2
	check(TownFood.stock_kcal(town, t, town.staff["f1"]) == 32760, "two farmers share the first-winter stock: half each (F8b-2)")
	town.farmers = 1
	town.staff["f1"]["ledger_extra"] = {"winter_sold": {"0": 30000, "1": 5000}}
	check(TownFood.stock_kcal(town, t, town.staff["f1"]) == 30000, "then last winter's market sales (year 0: 30,000 kcal), not this winter's")
	check(TownFood.farmer_keep_kcal(town, t, town.staff["f1"], true) == 576000 and TownFood.farmer_keep_kcal(town, t, town.staff["f1"], false) == 576000,
		"autumn: the household's winter and the stock are kept back, at the yard and at the market")
	town.items.season = "winter"
	check(TownFood.farmer_keep_kcal(town, t, town.staff["f1"], true) == 546000 and TownFood.farmer_keep_kcal(town, t, town.staff["f1"], false) == 576000,
		"winter: the stock is for the market (only the household's winter kept back there); not sold to the town at the yard")
	town.items.season = "summer"
	check(TownFood.stock_kcal(town, t, town.staff["f1"]) == 0 and TownFood.farmer_keep_kcal(town, t, town.staff["f1"], false) == 0, "summer: no stock, no keep")

	print("town food tests: %d failures" % failures)
	quit(1 if failures > 0 else 0)
