extends SceneTree

# Trade stage T3a (Dave 22 Dec 2026: "farmers once told by pax where to build their farms ... grow large gardens planted and rotating crops from
# each season appropriately ... when they harvest they should use the right tools"): the town's farmer on a real item server.
#   1. Pax finds the field beside a main road and orders its lot (server_town _seek_farm);
#   2. the farmer tills the field's two blocks (crew_till_block), owned by the town;
#   3. out of season nothing is sown; in season he sows turnips on one block and wheat on the other from his start seed (crew_sow);
#   4. they grow with rain; he harvests with his sickle (crew_harvest), threshes the sheaves by hand, keeps seed and grain for the next
#      sowing and carries the rest to the yard (_to_yard);
#   5. the empty blocks are sown again, each with another crop (rotation).
#   godot --headless --path . --script res://src/worldgen/tools/test_farm_crew.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TownScript := preload("res://src/stream/server_town.gd")
const TownTrades := preload("res://src/stream/town_trades.gd")

const DIR := "user://test_farm_crew"
const DAY := 86400.0

var failures: int = 0


class Kitchen:
	func has_shop(_id: String) -> bool:
		return true

	func pay_in(_id: String, _copper: int) -> void:
		pass
var clock: Array = [100.0 * DAY + 9.0 * 3600.0]
var season: Array = ["winter"]
var rain: Array = [0.0]


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	preload("res://src/stream/town_food.gd")._vitals = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()   # food plan N2: town logic runs on pinned food kcal (town_food_pin.gd)
	DirAccess.make_dir_recursive_absolute(DIR)

	for f in ["town.json", "town.json.prev", "town.json.tmp"]:
		DirAccess.remove_absolute(DIR + "/" + f)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = func(_x, _z): return 10.0
	items.game_seconds = func(): return clock[0]
	items.season_now = func(): return season[0]
	items.rain_now = func(): return rain[0]
	items.setup(ItemTableScript.load_default(), DIR)
	items._vitals_cfg = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()   # the town reads food kcal from the item server first (TownFood.kcal_of): pin it too

	var town = TownScript.new()
	town.game_seconds = func(): return clock[0]
	town.ground_height = func(_x, _z): return 10.0
	town.setup(DIR)
	town.items = items

	# 1. Pax's field: beside River Rd, 120 to 250 m from the stone, its lot first.
	var t: Dictionary = {"id": "town_9", "x": 0.0, "z": 0.0, "radius_m": 100.0, "log": [], "jobs": [], "staff": [], "works": ["blacksmith"],
		"roads": [{"name": "River Rd", "to": "fresh", "points": [[0.0, 0.0], [100.0, 0.0], [200.0, 0.0], [300.0, 0.0]]}]}
	t["farm_seek"] = {}
	town._seek_farm(t, town.cfg["farm"])
	var farms: Array = t.get("farms", [])
	check(farms.size() == 1, "Pax laid out one field (%s)" % str(t["log"]))

	if farms.is_empty():
		_end()
		return

	var rect: Dictionary = farms[0]["rect"]
	var d: float = Vector2(float(rect["x"]), float(rect["z"])).length()
	check(d >= 120.0 and d <= 260.0 and absf(float(rect["z"])) >= 14.0, "beside the road in the belt, off the road (%d, %d)" % [int(rect["x"]), int(rect["z"])])
	var lot: Dictionary = t["jobs"][0]
	var job: Dictionary = t["jobs"][1]
	check(str(lot["kind"]) == "lot" and int(lot["prio"]) == 480 and str(job["kind"]) == "farm" and (job["after"] as Array).has(str(lot["id"])), "the field's lot first (prio 480), the farm after it")
	check(TownScript._job_role("farm") == "farmer" and town._role_classes("farmer").has("hoe") and town._role_classes("farmer").has("sickle")
		and town._role_classes("farmer").has("hammer"), "the farm is the farmer's; his tools are the hoe, the sickle and a hammer for his beehives (NPC same rules)")

	# 2. Till: one block a step, the town's own.
	town.staff["town_9_npc9"] = {"id": "town_9_npc9", "role": "farmer", "tools": [{"id": "copper_sickle", "class": "sickle", "uses": 1100.0}, {"id": "wooden_hoe", "class": "hoe", "uses": 2025.0}, {"id": "stone_hammer", "class": "hammer", "uses": 4350.0}]}
	job["workers"] = ["town_9_npc9"]
	job["stock"] = {"turnip_seeds": 3000, "wheat": 6400}
	town._farm_step(t, job)
	town._farm_step(t, job)
	var blocks: Array = farms[0]["blocks"]
	check(blocks.size() == 2 and int(blocks[0]) != 0 and int(blocks[1]) != 0 and int(blocks[0]) != int(blocks[1]), "two blocks tilled (%s)" % str(blocks))
	check(items.crew_cells(int(blocks[0]), "town_9").size() == 100 and items.crew_cells(int(blocks[0]), "town_10").is_empty(), "100 square metres each, owned by the town")
	var hoe_left: float = float((town.staff["town_9_npc9"]["tools"] as Array).filter(func(tool): return str(tool["class"]) == "hoe")[0]["uses"])
	check(is_equal_approx(hoe_left, 2023.0), "NPC same rules: each block till wears the hoe once, as a player's (%.1f of 2025 left)" % hoe_left)

	# 3. Winter: nothing sown; spring: turnips on one block, wheat on the other.
	town._farm_step(t, job)   # idle: no clay for a Bee smoker's pot (T3d), so the bees wait, and nothing to sow in winter
	check(int(job.get("blocked_day", -1)) == town._day(clock[0]) and int(job.get("sown", 0)) == 0 and str(t["log"].back()).contains("season"), "winter: nothing sown, the farm waits (%s)" % str(t["log"].back()))
	season[0] = "spring"
	job.erase("blocked_day")

	var stand0: Vector2 = town._farm_stand(job)

	for _w in 3:   # a walk first when no empty square metre is in reach, then the sowing
		stand0 = town._farm_stand(job)
		town._farm_step(t, job)

		if int(job.get("sown", 0)) > 0:
			break
	var far_m: float = 0.0
	var sown0: int = 0

	for b in blocks:
		for cell in items.crew_cells(int(b), "town_9"):
			if str(cell[0]) != "":
				sown0 += 1
				far_m = maxf(far_m, Vector2(cell[2].x, cell[2].z).distance_to(stand0))

	check(sown0 > 0 and sown0 <= 10 and far_m <= 4.5, "NPC same rules: he sows only within a player's reach of where he stands (%d sown, farthest %.1f m)" % [sown0, far_m])

	for _n in 80:
		town._farm_step(t, job)

	check(int(job.get("sown", 0)) == 200, "spring: all 200 square metres sown (%d)" % int(job.get("sown", 0)))
	check(str(farms[0]["last"].get("0", "")) == "turnip" and str(farms[0]["last"].get("1", "")) == "wheat", "turnips on one block, wheat on the other (%s)" % str(farms[0]["last"]))
	check(int(job["stock"].get("turnip_seeds", 0)) == 0 and int(job["stock"].get("wheat", 0)) == 0, "the start seed is used (%s)" % str(job["stock"]))
	var hoe_sown: float = float((town.staff["town_9_npc9"]["tools"] as Array).filter(func(tool): return str(tool["class"]) == "hoe")[0]["uses"])
	check(hoe_sown < 2023.0 and hoe_sown >= 2023.0 - 40.0, "each sowing step wears the hoe once, as a player's Plant grid click (%.0f left)" % hoe_sown)

	# 4. Grow with rain, then harvest, thresh, keep seed and carry.
	rain[0] = 0.8
	var grow: int = maxi(int(items._crop_table()["turnip"]["grow_days"]), int(items._crop_table()["wheat"]["grow_days"])) + 2

	for _d in grow:
		clock[0] += DAY
		items._crops_tick()

	# A player may not harvest the town's field (Dave 22 Dec 2026: players may not take from town stores).
	var cell0: Vector3 = items.crew_cells(int(blocks[0]), "town_9")[0][2]
	items.peer_connected_hello(1, "farmcrew0000001")
	items.report_position(1, cell0)
	check(not items.harvest(1, items.inventory_of(1), int(blocks[0]), cell0) and str(items.crew_cells(int(blocks[0]), "town_9")[0][0]) != "", "a player cannot harvest the town's field")
	job.erase("blocked_day")
	var carried: Dictionary = {}

	for _n in 400:
		town._farm_step(t, job)

		if bool(job.get("deliver", false)):   # plan() walks it to the yard (_deliver)
			for num in job["pack"]:
				carried[items.town_item_id(int(num))] = int(carried.get(items.town_item_id(int(num)), 0)) + int(job["pack"][num])

			job["pack"] = {}
			job["deliver"] = false

		if int(job.get("blocked_day", -1)) == town._day(clock[0]):
			break

	check(int(job.get("harvested", 0)) == 200, "all 200 square metres harvested (%d)" % int(job.get("harvested", 0)))
	var sickle_left: float = float((town.staff["town_9_npc9"]["tools"] as Array).filter(func(tool): return str(tool["class"]) == "sickle")[0]["uses"])

	check(items.has_method("crew_harvest_tool") and sickle_left < 1100.0 and sickle_left >= 1100.0 - 60.0 and int(carried.get("worm", 0)) > 0, "the sickle wears one swing a harvest step; worms from the field, as a player's (%.0f left, %d worms)" % [sickle_left, int(carried.get("worm", 0))])
	check(int(carried.get("turnip", 0)) > 0 and int(carried.get("straw", 0)) > 0, "turnips and straw carried to the yard (%s)" % str(carried))
	check(int(carried.get("wheat_sheaf", 0)) == 0 and int(carried.get("wheat", 0)) > 0, "the sheaves are threshed by hand; the spare grain is carried (%d sheaves)" % int(carried.get("wheat_sheaf", 0)))
	check(int(job["stock"].get("turnip_seeds", 0)) >= 3000 and int(job["stock"].get("wheat", 0)) >= 6400, "seed and grain kept for the next sowing (%s)" % str(job["stock"]))
	check(int(job.get("sown", 0)) == 400, "the empty blocks sown again (%d)" % int(job.get("sown", 0)))
	check(str(farms[0]["last"].get("0", "")) == "wheat" and str(farms[0]["last"].get("1", "")) == "turnip", "each block takes the other crop: rotation (%s)" % str(farms[0]["last"]))

	# 5. The farmer's tools; the season picks the seed (autumn: no carrots, so wheat follows the turnips).
	check(town._farmer_tools(job).has("sickle") and town._farmer_tools(job).has("hoe"), "the farmer's unbroken tools are used")
	season[0] = "autumn"
	job["stock"] = {"carrot_seeds": 3000, "wheat": 6400}
	farms[0]["last"]["0"] = "turnip"
	var pick: Array = town._farm_seed(job, farms[0], 0, true, Vector3(float(rect["x"]), 10.0, float(rect["z"])))
	check(pick.size() == 2 and str(pick[0]) == "wheat", "autumn after turnips: wheat, not carrots out of season (%s)" % str(pick))
	var fresh: Dictionary = {"id": "town_9_npc10", "role": "farmer"}
	town._start_tools(fresh)
	check(town.tools_of(fresh, "hoe") == 2 and town.tools_of(fresh, "sickle") == 0 and town.tools_of(fresh, "hammer") == 2 and (fresh["tools"] as Array).size() == 4, "a new farmer brings two hoes and two stone hammers; no stone sickle (retired): the smith makes his")
	_bees(town, items, t, job, farms[0])
	_money(town, items, t, job)
	_farmstead(town, items, t, job)
	_end()


# 8. The farmstead (trade stage T3c): the farmhouse spots face the field, the fence round it with a way in, the root cellar, their W on the
# lease, his winter store into the cellar, and the town keeps more food in autumn.
func _farmstead(town, items, t: Dictionary, job: Dictionary) -> void:
	var f: Dictionary = t["farms"][0]
	var r: Dictionary = f["rect"]
	var c: Vector2 = Vector2(float(r["x"]), float(r["z"]))
	var mids: Array = []
	var yaws: Array = []
	town._farm_house_spots(t, town.cfg["works"]["farmhouse"], mids, yaws)
	check(mids.size() == 4 and (mids[0] as Vector2).distance_to(c) > 15.0 and yaws.size() == 4, "four farmhouse spots beside the field (%s)" % str(mids))
	var b_mids: Array = []
	var b_yaws: Array = []
	town._farm_house_spots(t, town.cfg["works"]["barn"], b_mids, b_yaws)
	check(b_mids.size() == 4 and (b_mids[0] as Vector2).distance_to(mids[0]) > 30.0, "the barn's first spot is across the field from the farmhouse's (%s)" % str(b_mids[0] if not b_mids.is_empty() else null))
	var bp: Array = town._plan_pieces(str(town.cfg["works"]["barn"]["plan"]))
	var bdx: Array = bp.map(func(q): return float(q["dx"]))
	var bdz: Array = bp.map(func(q): return float(q["dz"]))
	check(bp.size() == 64 and is_equal_approx(bdx.max() - bdx.min(), 12.0) and is_equal_approx(bdz.max() - bdz.min(), 8.0), "Barn (rustic): 64 pieces, 12 x 8 m (%d)" % bp.size())
	t["farmhouse"] = {"state": "build", "home": [c.x + 22.0, c.y]}
	var sc: Dictionary = town.cfg["farm"]["farmstead"]
	town._lay_farm_fence(t, sc)
	check(str(t["farm_fence"].get("state", "")) == "laying" and (t["farm_fence"]["sites"] as Array).size() <= int(sc.get("fence_a_tick", 6)), "the fence is laid a few pieces a tick (%d)" % (t["farm_fence"]["sites"] as Array).size())

	for i in 10:
		if str(t["farm_fence"].get("state", "")) == "laying":
			town._lay_farm_fence(t, sc)

	var fjob: Dictionary = {}

	for j in t["jobs"]:
		if str(j["id"]) == "town_9_farm_fence_build":
			fjob = j

	check(not fjob.is_empty() and (fjob["sites"] as Array).size() + 1 >= 28 and (fjob["sites"] as Array).size() + 1 <= 33, "a fence of up to 33 pieces round the field, one left out for the way in (%d)" % ((fjob.get("sites", []) as Array).size() + 1))
	for i in 3:
		if not t.has("root_cellar"):
			town._lay_root_cellar(t, sc)

	check(t.has("root_cellar") and items.crew_site_needs(int(t["root_cellar"]["id"])).has("needs"), "the root cellar's site by the farmhouse")
	var farmer: Dictionary = town.staff["town_9_npc9"]
	farmer["ledger_extra"] = {"lease_price": 300, "lease_paid": 300, "lease_left": 0}
	t["staff"] = ["town_9_npc9"]
	t["centre"] = {"stone": [0.0, 0.0], "dir": 0.0, "half_m": 20.0}
	var old_water: Callable = town.water_depth
	town.water_depth = func(_p): return 1.0
	var wet_spot: Dictionary = town._plan_spot(t, "farmhouse", 0)
	town.water_depth = old_water
	check(bool(wet_spot.get("taken", false)) and str(wet_spot.get("why", "")) == "its lot is in water", "a farmhouse spot in water is refused: Pax tries the next one (%s)" % str(wet_spot.get("why", "")))
	town.water_depth = func(_p): return 1.0
	var wet_barn: Dictionary = town._plan_spot(t, "barn", 0)
	town.water_depth = old_water
	check(bool(wet_barn.get("taken", false)) and str(wet_barn.get("why", "")) == "its lot is in water", "a barn spot in water is refused too (%s)" % str(wet_barn.get("why", "")))
	var dry: Dictionary = town._plan_spot(t, "farmhouse", 0)
	check(str(dry.get("why", "")) != "a player's building is near", "a dry farmhouse spot with no player building is not refused for one (%s)" % str(dry.get("why", "")))
	items._items[990001] = {"pos": Vector3(float(dry["rect"]["x"]), 10.0, float(dry["rect"]["z"])), "struct": {"owner": "player_1"}}   # a player's building on the spot
	var built_spot: Dictionary = town._plan_spot(t, "farmhouse", 0)
	items._items.erase(990001)
	check(bool(built_spot.get("taken", false)) and str(built_spot.get("why", "")) == "a player's building is near", "a farmhouse spot by a player's building is refused (%s)" % str(built_spot.get("why", "")))
	t["works"] = ["blacksmith", "farm_fence"]
	fjob["value_in"] = 120
	town._farmstead_tick(t, town.cfg["farm"])
	check(int(farmer["ledger_extra"]["lease_price"]) == 420 and int(farmer["ledger_extra"]["lease_left"]) == 120 and (f["leased"] as Array).has("farm_fence"), "the fence stands: its 120 copper go onto the lease (%s)" % str(farmer["ledger_extra"]))
	town._farmstead_tick(t, town.cfg["farm"])
	check(int(farmer["ledger_extra"]["lease_price"]) == 420, "once only")
	fjob["value_in"] = 150   # the fence's lantern comes in after it stands (R-NPC-TOWN-BUILD-PARTS)
	town._farmstead_tick(t, town.cfg["farm"])
	check(int(farmer["ledger_extra"]["lease_price"]) == 450 and int(farmer["ledger_extra"]["lease_left"]) == 150, "a fitting built in after it stands goes onto the lease too (%s)" % str(farmer["ledger_extra"]))
	town._farmstead_tick(t, town.cfg["farm"])
	check(int(farmer["ledger_extra"]["lease_price"]) == 450, "the fitting once only")
	t["jobs"].append({"id": "town_9_farm_fence_rest1", "kind": "build", "works": "farm_fence", "value_in": 20})   # a left-out part built later
	town._farmstead_tick(t, town.cfg["farm"])
	check(int(farmer["ledger_extra"]["lease_price"]) == 470, "a left-out part built later under its own order goes onto the lease (%s)" % str(farmer["ledger_extra"]))
	f.erase("lease_v")   # a save from before lease_v: leased once already
	town._farmstead_tick(t, town.cfg["farm"])
	check(int(farmer["ledger_extra"]["lease_price"]) == 470, "an old save's leased building is not charged again")
	fjob["value_in"] = 160
	town._farmstead_tick(t, town.cfg["farm"])
	check(int(farmer["ledger_extra"]["lease_price"]) == 480, "then only the goods built in after it (%s)" % str(farmer["ledger_extra"]))
	t["works"].append("barn")
	t["jobs"].append({"id": "town_9_barn_build", "kind": "build", "works": "barn", "value_in": 250})
	town._farmstead_tick(t, town.cfg["farm"])
	check(int(farmer["ledger_extra"]["lease_price"]) == 730 and (f["leased"] as Array).has("barn"), "the barn stands: its 250 copper go onto the lease (%s)" % str(farmer["ledger_extra"]))
	t["works"].append("farmhouse")
	town._farmstead_tick(t, town.cfg["farm"])
	check(t.has("barn") and (f["leased"] as Array).has("farmhouse"), "the farmhouse stands: Pax lays the barn, and the lease loop still runs (%s)" % str(t.get("barn", {})))
	var cellar: int = int(t["root_cellar"]["id"])

	for need in items.crew_site_needs(cellar).get("needs", []):
		items.crew_site_add(cellar, str(need[0]), int(need[1]))

	t["works"].append("root_cellar")
	season[0] = "autumn"   # food plan F1: the winter keep (his household's rations for 91 days, in kcal) in autumn and winter only
	job["own"] = {"turnip": 60}
	town._cellar_store(t)
	check(items.crew_store_count(cellar, "turnip") == 60 and town._cellar_count(t, "turnip") == 60 and not job["own"].has("turnip"), "autumn: his winter turnips go into the root cellar")
	season[0] = "spring"
	town._cellar_store(t)
	check(town._cellar_count(t, "turnip") == 0 and int(job["own"].get("turnip", 0)) == 60, "spring: last winter's store comes out of the cellar, back to his sale")
	season[0] = "autumn"
	town._cellar_store(t)
	check(town._cellar_count(t, "turnip") == 60, "autumn again: into the cellar")
	t["root_cellar"]["id"] = cellar + 100000   # a server restart gives world ids again: the saved id names nothing now
	check(town._cellar_count(t, "turnip") == 60 and int(t["root_cellar"]["id"]) == cellar, "after a restart: the cellar is found again where Pax laid it (%s)" % str(t["root_cellar"]))
	items.report_position(2, items.crew_item_pos(cellar))   # in reach: only the town-store rule refuses him
	check(items._chest_of(2, cellar) == null, "a player may not open the town's root cellar")
	season[0] = "autumn"
	check(town._keep_ore(t, "carrot") == 600 and town._keep_ore(t, "turnip") == 600, "autumn: the town keeps 600 of each food for the winter")
	season[0] = "summer"
	check(town._keep_ore(t, "carrot") == int(town.cfg["forage"]["larder_keep"]), "summer: the usual larder keep")


# 7. The farm's money (trade stage T3b): his harvest sold to the town at the yard, his winter store kept, a lease payment, seed bought back.
func _money(town, items, t: Dictionary, job: Dictionary) -> void:
	t["yard"] = {"x": 0.0, "z": -40.0, "dir": 0.0, "half_l": 12.0, "half_w": 8.0, "goods": [], "piles": {}}
	t["funds_copper"] = 5000
	var gw: Dictionary = town.cfg["goodwill"]
	town.cfg["goodwill"] = {}   # the sale checks first, with no goodwill gift; the gift is checked after them (food plan F6a)
	var farmer: Dictionary = town.staff["town_9_npc9"]
	farmer["purse"] = 0
	farmer["ledger_extra"] = {"lease_price": 300, "lease_paid": 0, "lease_left": 300}
	var turnip: String = str(items.town_item_number("turnip"))
	job["pack"] = {turnip: 200}
	job["deliver"] = true
	town._deliver(t, job)
	check(int(job["own"].get("turnip", 0)) == 0 and town._yard_count(t, "turnip") == 200 and not bool(job["deliver"]), "spring: no winter keep (food plan F1: autumn and winter only), all 200 sold onto the yard (%s)" % str(t["log"].back()))
	check(int(farmer["ledger_extra"]["lease_paid"]) > 0 and int(farmer["ledger_extra"]["lease_left"]) == 300 - int(farmer["ledger_extra"]["lease_paid"]) and int(farmer["purse"]) >= 20, "a payment on the lease from his purse (%s)" % str(farmer["ledger_extra"]))
	var paid: int = 5000 - int(t["funds_copper"]) + int(farmer["ledger_extra"]["lease_paid"])   # the lease payment goes back into the funds
	check(int(t.get("food_buy", {}).get("spent", -1)) == paid and paid == 33, "paid by kcal and booked as the day's food buys: no staff, no need, all 200 at the surplus share, 200 x 0.66 x 0.25 = 33 (at W: 150) (paid %d, %s)" % [paid, str(t.get("food_buy", {}))])
	check(int(t["funds_copper"]) < 5000 and int(t["funds_copper"]) >= 5000 - 132, "the town paid for the turnips by kcal: at most 200 x 55 kcal x 12 / 1,000 = 132 (at W 3, at least 150) (funds %d)" % int(t["funds_copper"]))
	check(is_equal_approx(TownTrades.buy_value(town, "turnip"), 0.66) and is_equal_approx(TownTrades.buy_value(town, "carrot"), 0.36) and is_equal_approx(TownTrades.buy_value(town, "worm"), TownTrades._value(town, "worm")),
		"the town pays a larder food by kcal (12 copper the 1,000: turnip 0.66, carrot 0.36), not W 3; other goods at W (21-day run 98ef17af)")
	var most: int = int(town.cfg.get("trades", {}).get("surplus_most", 500))   # Lane A d23e9ba4: the town bought 3,700 roots over a full larder
	town._yard_goods(t, turnip, most)
	var yard0: int = town._yard_count(t, "turnip")
	var own0: int = int(job["own"].get("turnip", 0))
	var want: int = TownTrades.town_wants(town, t, "turnip", 100)
	job["pack"] = {turnip: 100}
	job["deliver"] = true
	town._deliver(t, job)
	check(want < 100 and town._yard_count(t, "turnip") == yard0 + want and int(job["own"].get("turnip", 0)) == own0 + 100 - want, "the yard holds %d turnips (surplus_most): the town takes no surplus, he keeps %d (%s)" % [yard0, 100 - want, str(t["log"].back())])
	var yard1: int = town._yard_count(t, "turnip")
	var own1: int = int(job["own"].get("turnip", 0))
	town.cfg["trades"]["surplus_most"] = yard1 + 150   # room for 150 more: his kept surplus is offered again, and the yard stops at the cap (review 3153 #7, #8)
	job["pack"] = {turnip: 100}
	job["deliver"] = true
	town._deliver(t, job)
	check(town._yard_count(t, "turnip") == yard1 + 150 and int(job["own"].get("turnip", 0)) == own1 + 100 - 150, "room for 150: the yard fills to the cap, his kept surplus goes in first (%d -> %d kept)" % [own1, int(job["own"].get("turnip", 0))])
	town.cfg["trades"].erase("surplus_most")
	town.cfg["goodwill"] = gw
	var share: float = preload("res://src/stream/town_goodwill.gd").share(town, farmer)
	job["pack"] = {turnip: 100}
	job["deliver"] = true
	town._deliver(t, job)
	var lots: Array = t.get("temple_pantry", {}).get("lots", [])
	check(lots.size() == 1 and str(lots[0][0]) == "turnip" and int(lots[0][1]) == floori(100.0 * share + 0.0001) and int(lots[0][1]) >= 7,
		"goodwill (food plan F6a): his share (%.3f) of a harvest over his winter keep goes to the temple pantry (%s)" % [share, str(lots)])
	town.cfg["goodwill"] = {}
	t["staff"] = ["town_9_npc9"]
	TownTrades.ledger_day(town, t, town._day(clock[0]))
	check(TownTrades.said(town, t).contains("lease paid %d of 300" % int(farmer["ledger_extra"]["lease_paid"])), "the admin town report shows his lease (%s)" % TownTrades.said(town, t))
	town._yard_goods(t, str(items.town_item_number("turnip_seeds")), 3000)
	job["stock"] = {}
	var purse: int = int(farmer["purse"])
	var at: Vector3 = Vector3(float(t["farms"][0]["rect"]["x"]), 10.0, float(t["farms"][0]["rect"]["z"]))
	var f: Dictionary = t["farms"][0]
	f["last"]["0"] = "wheat"
	check(not town._farm_buy_seed(t, job, f, 0, 1, false, at) and int(job.get("seed_days", {}).get("0", -1)) == town._day(clock[0]), "a wheat block with one empty square metre: no turnip seed bought for it")
	check(town._farm_buy_seed(t, job, f, 1, 100, true, at) and str(job.get("bee_go", "")) == "seed", "the other block, empty, no seed: he still walks to the yard (its own seed day)")
	check(town._farm_buy_seed(t, job, f, 1, 100, true, at) and int(job["stock"].get("turnip_seeds", 0)) == 3000 and int(farmer["purse"]) < purse, "he buys the block's turnip seed from the town (%s)" % str(t["log"].back()))
	var before: int = int(farmer["purse"])
	town.trade = Kitchen.new()   # Marga's kitchen takes the meals' copper
	town._buy_meals(farmer, 0)
	town.trade = null
	check(int(farmer["purse"]) < before, "no wage, but his meals come from his purse (%d -> %d)" % [before, int(farmer["purse"])])


# 6. The bees (trade stage T3d): his smoker by hand, a wild hive in reach taken, a Wooden beehive at the field's edge, its honey to the yard.
func _bees(town, items, t: Dictionary, job: Dictionary, f: Dictionary) -> void:
	season[0] = "spring"
	var r: Dictionary = f["rect"]
	var hive_at: Vector3 = Vector3(float(r["x"]) + 40.0, 12.0, float(r["z"]))   # 2 m up a tree 40 m off: in reach
	var high_at: Vector3 = Vector3(float(r["x"]) - 40.0, 16.0, float(r["z"]))   # 6 m up: out of reach
	var ids: Array = []

	for at in [hive_at, high_at]:
		var id: int = items._next_id
		items._items[id] = {"number": items.table.number_of("wild_beehive"), "count": 1, "pos": at, "left": 1.0e9, "inst": {"tree_hive": [at.x, at.z]}}
		items._zone_add(id)
		items._next_id += 1
		ids.append(id)

	job.erase("bee_day")   # the field's idle steps tried the bees already today (no clay in this town)
	job["stock"]["clay_pot"] = 1   # the pot from the town's clay (here in his stock)
	job["stock"]["lumber"] = 2   # 2 held (left from a sawn log), 2 more from the town's stock: no endless take (review #1)
	town.cfg["free_goods"] = (town.cfg.get("free_goods", []) as Array) + ["lumber"]   # this town has no yard: its lumber stands in for the yard's
	job["stock"]["twine"] = 10   # twine is made from fibre by its recipe now (NPC same rules, Dave 23 Dec 2026): his own, made before (his smoker)
	job["stock"]["copper_nails"] = 8   # the beehive's nails (Dave 29 Dec 2026: boards, copper nails, honeycomb and a queen bee), made before
	var farmer: Dictionary = town.staff["town_9_npc9"]
	check(town._farm_bees(t, job, f) and town.tools_of(farmer, "smoker") == 1, "he makes a Bee smoker (pot, bark, twine)")
	check(town._farm_bees(t, job, f) and str(job.get("bee_go", "")) == "hive" and absf(float(job["spot"][0]) - hive_at.x) < 0.1, "he walks to the wild hive in reach, not the high one")
	check(town._farm_bees(t, job, f) and int(job["stock"].get("queen_bee", 0)) == 1 and int(job["stock"].get("honeycomb", 0)) == 3 and not items._items.has(ids[0]) and items._items.has(ids[1]), "he smokes it calm and takes its 3 Honeycomb and Queen bee")
	var hammers: Array = (farmer["tools"] as Array).filter(func(tool): return str(tool["class"]) == "hammer")

	for tool in hammers:
		(farmer["tools"] as Array).erase(tool)

	check(not town._farm_bees(t, job, f) and str(t["log"].back()).contains("no hammer") and int(job.get("bee_day", -1)) == town._day(clock[0]), "NPC same rules: no hammer in hand, no beehive")
	(farmer["tools"] as Array).append_array(hammers)
	job.erase("bee_day")
	town.cfg["free_goods"] = (town.cfg["free_goods"] as Array).filter(func(g): return str(g) != "lumber")
	check(not town._farm_bees(t, job, f) and str(t["log"].back()).contains("waits for lumber") and int(job["stock"].get("lumber", 0)) == 2, "no lumber in any town store: he waits; none out of the air (%s)" % str(t["log"].back()))
	town.cfg["free_goods"] = (town.cfg.get("free_goods", []) as Array) + ["lumber"]
	job.erase("bee_day")
	town._farm_bees(t, job, f)   # to the field's edge
	check(town._farm_bees(t, job, f) and (f.get("hives", []) as Array).size() == 1, "a Wooden beehive stands by the field (%s)" % str(t["log"].back()))
	var hive: int = int(f["hives"][0])
	check(items.crew_site_needs(hive).has("built") and int(job["stock"].get("queen_bee", 0)) == 0 and int(job["stock"].get("honeycomb", 0)) == 2 and int(job["stock"].get("copper_nails", 0)) == 0 and int(job["stock"].get("lumber", 0)) == 0, "built from a honeycomb, the queen, the town's lumber and his copper nails")
	items.peer_connected_hello(2, "farmcrew0000002")
	items.report_position(2, items.crew_item_pos(hive))
	check(items._chest_of(2, hive) == null, "a player cannot open the town's beehive")
	check(Vector2(items.crew_item_pos(hive).x - float(r["x"]), items.crew_item_pos(hive).z - float(r["z"])).length() < 30.0, "within 30 m of the crops")
	check(not town._farm_bees(t, job, f) and int(job.get("bee_day", -1)) == town._day(clock[0]), "no second wild hive in reach: the bees wait till tomorrow")
	items.crew_hive_collect(hive, "town_9")   # the hive's clock starts
	clock[0] += 2.0 * DAY
	job["pack"] = {}
	town._farm_bees(t, job, f)   # to the hive
	check(town._farm_bees(t, job, f) and int(job["pack"].get(str(items.town_item_number("honey")), 0)) > 0, "two days on: honey for the yard (%s)" % str(t["log"].back()))


func _end() -> void:
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
