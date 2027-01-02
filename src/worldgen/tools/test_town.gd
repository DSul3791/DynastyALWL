extends SceneTree

const TownRouteScript := preload("res://src/stream/town_route.gd")
const TownEvening := preload("res://src/stream/town_evening.gd")

# Towns (Dave 19 Dec 2026; src/stream/server_town.gd): a flag reserves its land and hires the manager, a second flag too near is refused,
# the manager hires the planner and then the workers an hour apart, the hall must stand inside the circle, saved traits survive a reload,
# wages come out of the funds each dawn, staff nobody could pay are named, and staff are away off shift. The job board: each worker holds
# one order, the haul waits for the road and the yard, a spare worker helps, orders stop at the end of the shift and keep their front.
#   godot --headless --path . --script res://src/worldgen/tools/test_town.gd

const TownScript := preload("res://src/stream/server_town.gd")
const TownLoggerScript := preload("res://src/stream/town_logger.gd")
const CarryRules := preload("res://src/shared/carry_rules.gd")
const NpcsScript := preload("res://src/stream/server_npcs.gd")
const LogPile := preload("res://src/shared/log_pile.gd")
const SurveyLine := preload("res://src/shared/survey_line.gd")
const TownTrades := preload("res://src/stream/town_trades.gd")
const TownRestock := preload("res://src/stream/town_restock.gd")
const DialogueScript := preload("res://src/stream/server_dialogue.gd")   # the {"temple"} talk effect (_test_temple)
const DIR := "user://test_town"
const DAY := 86400.0

var failures: int = 0
var clock: float = 0.0


# The crews' calls into ServerItems, counted (no world here): every row's trees are cleared at once, every patch is already level.
class SoftTable:   # the sawyer's softwood check (HandSaw._softwood_pile): every log in these old scenarios is a softwood log
	func is_softwood_log(_n: int) -> bool:
		return true


class FakeItems:
	var water_flow_at: Callable   # unset: no water sim (still water); the river tests set a flow
	var table = null   # unset: no item table (the town's table reads skip); the mill scenario sets a SoftTable
	var stations: int = 0
	var rows: int = 0
	var levels: int = 0
	var level_at: Array = []   # Vector2 (x, z) of each crew_level call: the yard's calls are told from a lot's by place (a lot patch by a road may need no call)

	var station_done: bool = true   # false: a station that keeps needing work (the crew stops after station_tries)

	var last_edits: int = 0   # the edits a step the last crew_road_station call was given

	func crew_road_station(_seg: Dictionary, _i: int, edits: int = 1) -> bool:
		stations += 1
		last_edits = edits
		return station_done

	var last_clear: Array = []   # [tool id, blows] of the last crew_clear_trees call
	var clear_chop: int = 0   # calls that only chop (the tree still stands, seg.chop kept)
	var clear_fell: int = 0   # calls that fell a tree after those

	func crew_clear_trees(seg: Dictionary, _t: float, tool_id: String = "", blows: float = 0.0) -> int:
		last_clear = [tool_id, blows]

		if tool_id == "no_axe" and clear_chop + clear_fell > 0:
			return -1   # as ServerItems: at a tree, a tool with no wood rate strikes no blow

		if clear_chop > 0:
			clear_chop -= 1
			seg["chop"] = ["oak", 1, 3.0]
			return 0

		seg.erase("chop")

		if clear_fell > 0:
			clear_fell -= 1
			return 1

		seg["trees"] = []
		rows += 1
		return 0

	var level_made: int = 0   # edits each crew_level call reports (0: the ground is level)
	var level_soil: int = 0   # soil each call's cuts add to the crew's soil
	var level_short: bool = false   # each call reports a fill it had no soil for
	var level_got: Array = []   # [item number, count]: what each call's cuts gave that is not soil

	func crew_level(_at: Vector3, _spots: Array, _target: float, _max_ops: int, soil: Dictionary = {}, _targets: Array = [], _radii: Array = []) -> int:
		levels += 1
		level_at.append(Vector2(_at.x, _at.z))

		if soil.has("have"):
			soil["have"] = int(soil["have"]) + level_soil
			soil["short"] = level_short

			if not level_got.is_empty():
				soil["got"] = level_got

		return level_made

	func _log_off_main(_line: String) -> void:
		pass   # server_town's slow-tick lines (a loaded test machine can pass 40 ms)

	func survey_blocked(_a: Vector3, _b: Vector3) -> bool:
		return false

	var water_kind_at: Callable   # (x, z) -> {"kind", "depth"}, as server_fish_water.gd (the map scan)
	var ground_material: Callable   # (x, z) -> "sand", "loam", ... (the loggers stop at sand)
	var logs_left: int = 10   # ten logs of one kind lie by the road's first stop
	var piles: Dictionary = {}

	func crew_take_logs(_at: Vector3, _r: float, most: int) -> Array:
		var n: int = mini(logs_left, most)
		logs_left -= n
		return [[7, n, NAN]] if n > 0 else []

	var laid: Array = []   # [at, rot_y, the pile's count after] for each call

	func crew_pile_logs(pile_id: int, at: Vector3, _number: int, count: int, rot_y: float, _town_id: String) -> int:
		var id: int = pile_id if pile_id > 0 else 900 + laid.size()
		laid.append([at, rot_y, int(piles.get(id, 0)) + count])
		piles[id] = int(piles.get(id, 0)) + count
		return id

	var pile_was: Dictionary = {}   # pile id -> the item number it holds now, when it changed (rotted)

	func crew_pile_find(pile_id: int, _at: Vector3, number: int, _town_id: String) -> int:
		return pile_id if piles.has(pile_id) and int(pile_was.get(pile_id, number)) == number else -1

	func crew_pile_take(pile_id: int, _town_id: String, most: int) -> Array:
		var n: int = mini(int(piles.get(pile_id, 0)), most)
		piles[pile_id] = int(piles.get(pile_id, 0)) - n
		return [7, n]

	var trees_left: int = 0
	var tree_spots: Array = []   # where the next trees stand (else one spot)   # the logger's trees: each felled one leaves the logs crew_take_logs hands out

	var last_log: Array = []   # [tool id, blows] of the last crew_log_fell call
	var chop_first: int = 0   # calls that only chop (the tree still stands) before the next fell

	func crew_log_fell(seg: Dictionary, _reach: float, _may_cut: Callable, tool_id: String = "", blows: float = 1.0) -> Dictionary:
		seg["chunks"] = {"all": true}   # the flora round the piece is made
		last_log = [tool_id, blows]

		if chop_first > 0:
			chop_first -= 1
			return {"chopping": true, "pos": Vector3(20105.0, 30.0, 5025.0), "work": 3.0}

		if trees_left <= 0:
			return {}

		trees_left -= 1
		return {"pos": tree_spots.pop_front() if not tree_spots.is_empty() else Vector3(20100.0, 30.0, 5020.0), "height": 15.0}

	var rock_stones: int = 0   # the stones in the rock by the road (the miners)
	var goods_laid: Array = []   # [at, count] for each crew_pile_goods call

	func crew_mine(_seg: Dictionary, _reach: float, _tool_id: String) -> Dictionary:
		if rock_stones <= 0:
			return {}

		var n: int = mini(2, rock_stones)   # two stones a blow (a bronze pick's rate)
		rock_stones -= n
		return {"pos": Vector3(20100.0, 30.0, 5005.0), "goods": [[3, n]]}

	var mine_wait: bool = false   # the cells near the road are not laid out yet (no player near)

	func crew_mine_find(_seg: Dictionary, _reach: float, _tool_id: String) -> Dictionary:
		if mine_wait:
			return {"wait": true}

		return {} if rock_stones <= 0 else {"pos": Vector3(20100.0, 30.0, 5005.0), "id": 1}

	var veins: Array = []   # mine vein rows (resource_context metal_veins) near every rock

	func crew_veins_near(_pos: Vector3, _reach: float) -> Array:
		return veins

	var shaft_lays: Array = []   # [at, yaw, pitch] for each crew_shaft_lay call
	var shaft_digs: int = 0
	var shaft_done: Array = []   # section ids finished

	func crew_shaft_size() -> Array:
		return [20.0, 6.0, 2.4]

	func crew_shaft_grid() -> int:
		return 6

	func crew_shaft_lay(at: Vector3, yaw_deg: int, pitch_deg: int, _town_id: String) -> Dictionary:
		shaft_lays.append([at, yaw_deg, pitch_deg])
		return {"id": 900 + shaft_lays.size()}

	func crew_shaft_dig(_id: int, k: int, _material: String) -> Dictionary:
		shaft_digs += 1
		return {"goods": {41: 2}} if k % 2 == 0 else {"goods": {3: 1}}

	func crew_shaft_finish(id: int) -> bool:
		shaft_done.append(id)
		return true

	var pit_digs: Array = []   # centres of crew_pit_dig calls

	var pit_ground: Array = []   # the ground arg of each crew_pit_dig call (shovel digs a sphere; 0: an ore pit)

	var pit_tiers: Array = []   # the shovel tier of each crew_pit_dig call

	func crew_pit_dig(centre: Vector3, _material: String, ground: int = 0, tier: int = 1) -> Dictionary:
		pit_digs.append(centre)
		pit_ground.append(ground)
		pit_tiers.append(tier)
		return {"goods": {50: 2, 62: 1}} if ground > 0 else {"goods": {41: 1}}

	func crew_tool_material(item_id: String) -> String:
		return item_id.get_slice("_", 0)

	func crew_tool_tier(item_id: String) -> int:
		return 4 if item_id.begins_with("iron") else 1

	func crew_pick_takes(metal: String, material: String) -> bool:
		return metal != "iron" or material in ["bronze", "iron", "steel"]

	func crew_pile_goods(pile_id: int, at: Vector3, _number: int, count: int, _town_id: String) -> int:
		var id: int = pile_id if pile_id > 0 else 800 + goods_laid.size()
		goods_laid.append([at, count])
		piles[id] = int(piles.get(id, 0)) + count
		return id

	func crew_log_drop(_seg: Dictionary) -> bool:
		return false   # the fake fells with its logs down already

	var litter_rows: Array = []   # what the cleanup picks up (crew_pick_litter), all in one step
	var planted: Array = []   # [seed, at] for each tree planted

	func crew_pick_litter(_seg: Dictionary, _reach: float, _most: int) -> Array:
		var out: Array = litter_rows
		litter_rows = []
		return out

	var refuse_plant: bool = false   # crew_plant_tree refuses every spot (a path near: R-NPC-TOWN-PLANT-PATHS)

	func crew_plant_tree(item_id: String, at: Vector2) -> bool:
		if refuse_plant:
			return false

		planted.append([item_id, at])
		return true

	func tree_seed_species(item_id: String) -> String:
		return "oak" if item_id == "oak_seed" else ""

	var trail_cells: Callable   # the worn trail cells (server_trails.worn_cells)
	var run_distance: Callable   # (x, z, kind) -> metres to the nearest animal run (unset: none known)
	var run_points: Callable   # (centre, r, kind) -> [Vector2] on the animal runs (server_ranges.route_points; unset: none)
	var snares: Dictionary = {}   # the hunter's snares: id -> the catch waiting in it (0 none)
	var snare_next: int = 700

	func crew_snare_set(_at: Vector3, _town_id: String) -> Dictionary:
		snare_next += 1
		snares[snare_next] = 0
		return {"id": snare_next}

	func crew_snare_check(id: int) -> int:
		if not snares.has(id):
			return -1

		var got: int = int(snares[id])
		snares[id] = 0
		return got

	func crew_trap_take(id: int, _town_id: String) -> int:
		if not snares.has(id):
			return -1

		snares.erase(id)
		return 177   # the snare kit back

	func town_item_id(number: int) -> String:
		return str({3: "stone", 27: "lumber", 41: "copper_ore", 42: "copper_ingot", 43: "charcoal", 44: "copper_nails", 45: "iron_ore", 46: "iron_ingot", 47: "glass_pane", 48: "hinges", 49: "sand", 50: "clay", 52: "worm", 60: "stick", 61: "oak_seed", 62: "soil"}.get(number, "log"))

	func crew_log_hardwood(_number: int) -> bool:
		return false

	func town_item_number(item_id: String) -> int:
		return int({"stone": 3, "lumber": 27, "copper_ore": 41, "copper_ingot": 42, "charcoal": 43, "copper_nails": 44, "iron_ore": 45, "iron_ingot": 46, "glass_pane": 47, "hinges": 48, "sand": 49, "clay": 50, "worm": 52, "stick": 60, "oak_seed": 61, "soil": 62}.get(item_id, 7))

	func crew_pile_count(pile_id: int, _town_id: String) -> int:
		return int(piles.get(pile_id, 0))

	var site_tries: int = 0   # crew_place_site calls so far
	var site_takes_at: int = 4   # the call that takes the blueprint
	var site_need: Dictionary = {}   # item id -> still needed (the fake's one site)

	var wheel_looks: int = 0

	func crew_wheel_ok(_kind: String, _at: Vector3, _yaw: int) -> bool:
		wheel_looks += 1
		return wheel_looks % 2 == 0   # every other turn would turn the wheel

	func crew_place_site(_bp: String, _at: Vector3, _yaw: int, _town: String) -> Dictionary:
		site_tries += 1
		return {"id": 777} if site_tries >= site_takes_at else {"why": "The wheel needs running water."}

	var piece_calls: Array = []   # [bp, at, yaw, lift] for each crew_place_piece call
	var piece_y: Dictionary = {}   # site id -> its height
	var piece_refuse: int = 1   # the first calls refused (the first spot is too steep)

	func crew_batch(_on: bool, _near: Vector3 = Vector3.ZERO, _reach: float = 60.0) -> void:
		pass

	func crew_place_piece(bp: int, at: Vector3, yaw: int, lift: int, _town: String) -> Dictionary:
		piece_calls.append([bp, at, yaw, lift])

		if piece_calls.size() <= piece_refuse:
			return {"why": "The ground is too steep."}

		var id: int = 5000 + piece_calls.size()
		piece_y[id] = 30.0 if is_nan(at.y) else at.y
		return {"id": id, "y": piece_y[id]}

	func crew_site_needs(_id: int) -> Dictionary:
		var out: Array = []

		for item in site_need:
			if int(site_need[item]) > 0:
				out.append([item, int(site_need[item])])

		return {"built": true} if out.is_empty() else {"needs": out}

	func crew_site_add(_id: int, item: String, count: int) -> int:
		var put: int = mini(count, int(site_need.get(item, 0)))
		site_need[item] = int(site_need.get(item, 0)) - put
		return put

	var sites_off: Array = []   # the site ids crew_site_remove took off (live repair 5)
	var sites_kept: Array = []   # the site ids it refuses (their build has started)

	func crew_site_remove(id: int, _town: String, check: bool = false) -> bool:
		if sites_kept.has(id):
			return false

		if not check:
			sites_off.append(id)

		return true

	func town_item_value(_number: int) -> int:
		return 4

	var wagon_pos: Vector3 = Vector3.INF   # the town wagon (world id 777 once built)
	var horse_calls: int = 0
	var follows: int = 0

	var item_pos: Dictionary = {}   # world id -> where it stands (piles, crates), for the builders' carry trips

	func crew_item_pos(id: int) -> Vector3:
		return wagon_pos if id == 777 else item_pos.get(id, Vector3.INF)

	func crew_refind(id: int, _kind: String, _town: String, _near: Vector3, _r: float, _built: int = -1) -> int:
		if crew_item_pos(id) != Vector3.INF:
			return id

		return 777 if _kind == "small_wagon" and wagon_pos != Vector3.INF else -1   # the town wagon under its new id after a "restart"

	func crew_item_kind(_id: int) -> String:
		return ""

	func crew_bp_kind(bp: String) -> String:
		return "small_wagon" if bp == "small_wagon" else ""

	func crew_item_kg(item: String) -> float:
		return 2.0 if item == "stone" else 10.0

	var stores: Dictionary = {}   # built store id -> {item: count} (the warehouse crates)

	func crew_store_count(id: int, item: String) -> int:
		return int(stores[id].get(item, 0)) if stores.has(id) else -1

	func crew_store_add(id: int, item: String, count: int) -> int:
		if not stores.has(id):
			return 0

		stores[id][item] = int(stores[id].get(item, 0)) + count
		return count

	func crew_store_take(id: int, item: String, count: int) -> int:
		var n: int = mini(count, int(stores.get(id, {}).get(item, 0)))

		if n > 0:
			stores[id][item] = int(stores[id][item]) - n

		return n

	func crew_recipe(item: String) -> Dictionary:
		return {"wooden_cart_wheel": {"needs": [["lumber", 2], ["wooden_pin", 8], ["iron_band", 1]], "gives": 1}, "wooden_pin": {"needs": [["lumber", 1]], "gives": 20},
			"iron_band": {"needs": [["iron_ingot", 1]], "gives": 2}, "copper_axe": {"needs": [["copper_ingot", 2], ["stick", 1]], "gives": 1},
			"stone_axe": {"needs": [["stone", 1], ["stick", 1], ["twine", 2]], "gives": 1}, "stone_pickaxe": {"needs": [["stick", 2], ["stone", 3], ["twine", 2]], "gives": 1},
			"copper_hoe": {"needs": [["copper_ingot", 2], ["stick", 2]], "gives": 1}, "stone_mace": {"needs": [["stone", 1], ["stick", 1], ["twine", 2]], "gives": 1}, "copper_nails": {"needs": [["copper_ingot", 1]], "gives": 100}, "hinges": {"needs": [["iron_ingot", 1]], "gives": 20}}.get(item, {})

	func town_tool(item: String) -> Dictionary:
		return {"class": "axe" if item.ends_with("axe") else "hoe", "uses": 1800}

	func crew_horse(_aid: int, _sp: String, _wagon: int, _town: String) -> int:
		horse_calls += 1
		return 55

	func crew_wagon_follow(_wagon: int, _lead: Vector3, _horse: int, _step_m: float = 3.0) -> bool:
		follows += 1
		return true


# A trader who buys everything at half value.
class PitItems extends FakeGather:   # the hunter's spiked pits (T4c): a deer run, the pit covers, the bodies that fall in
	const IDS: Dictionary = {90: "raw_meat", 91: "hide", 92: "bone", 94: "sinew", 96: "animal_fat", 97: "antler", 98: "gut"}
	var run_m: float = 2.0   # every point this far from a deer run
	var covers: Dictionary = {}   # cover id -> [rim, the species in it or ""]
	var cover_next: int = 900

	func _init() -> void:
		run_distance = func(_x, _z, _kind): return run_m

	func crew_trap_set(item_id: String, at: Vector3, _town_id: String) -> Dictionary:
		if item_id == "snare":
			return crew_snare_set(at, _town_id)

		cover_next += 1
		covers[cover_next] = [at, ""]
		return {"id": cover_next}

	func crew_pit_check(id: int, _at: Vector3) -> Dictionary:
		if not covers.has(id):
			return {"cover": false, "species": ""}

		var sp: String = str(covers[id][1])

		if sp != "":
			covers.erase(id)   # a deer breaks the cover as it falls in

		return {"cover": covers.has(id), "species": sp}

	func town_item_id(number: int) -> String:
		return str(IDS.get(number, super.town_item_id(number)))

	func town_item_number(item_id: String) -> int:
		for n in IDS:
			if IDS[n] == item_id:
				return n

		return super.town_item_number(item_id)


class FoodItems extends FakeItems:   # one forage food on the yard (Tom's food line, _test_quota)
	func town_item_id(number: int) -> String:
		return "raspberries" if number == 1900 else super.town_item_id(number)

	func town_item_number(item_id: String) -> int:
		return 1900 if item_id == "raspberries" else super.town_item_number(item_id)


class ButchItems extends FakeItems:   # the butcher's goods by name (the base fake knows the yard goods only)
	const IDS: Dictionary = {1546: "whole_rabbit", 1547: "whole_fox", 90: "raw_meat", 91: "hide", 92: "bone", 93: "roast_meat", 94: "sinew", 95: "fur",
		96: "animal_fat", 97: "tallow", 98: "candle", 99: "plant_fibre", 100: "sea_salt", 101: "jerky", 102: "smoked_meat", 103: "twine", 104: "gut"}

	func town_item_id(number: int) -> String:
		return str(IDS.get(number, super.town_item_id(number)))

	func town_item_number(item_id: String) -> int:
		for n in IDS:
			if IDS[n] == item_id:
				return n

		return super.town_item_number(item_id)

	func crew_dry_put(id: int, item: String, count: int) -> int:   # the Drying rack's put: up to 24 raw meat (12 kg) on its store
		var room: int = 24 - int(stores.get(id, {}).get(item, 0))
		return crew_store_add(id, item, clampi(count, 0, room))


class FakeTrade:
	var bought: int = 0
	var room: Dictionary = {}

	var paid_in: int = 0   # meal copper (pay_in)
	var offers: Dictionary = {}   # tool class -> [[trader, item id, copper, durability, value]] (town_tool_offers)
	var tools_sold: int = 0

	func town_tool_offers(cls: String) -> Array:
		return offers.get(cls, [])

	func town_buy(_npc_id: String, _item_id: String, _copper: int, _count: int = 1) -> bool:
		tools_sold += 1
		return true

	var item_offers: Dictionary = {}   # item id -> [[trader, item id, copper a lot, units a lot]] (town_item_offers)

	func town_item_offers(item: String) -> Array:
		return item_offers.get(item, [])

	var stocked: Array = []   # items on a shelf list but sold out (town_item_stocked)

	func town_item_stocked(item: String) -> bool:
		return item_offers.has(item) or stocked.has(item)

	func traders() -> Array:
		return ["hob"]

	func has_shop(_npc_id: String) -> bool:
		return true

	func pay_in(_npc_id: String, copper: int) -> void:
		paid_in += copper

	func purse_of(_npc_id: String) -> int:
		return 300

	func town_budget(_npc_id: String) -> int:
		return 300

	func town_buys(_npc_id: String, _item_id: String) -> bool:
		return true

	func town_sell(npc_id: String, _item_id: String, count: int) -> Array:
		var n: int = mini(count, int(room.get(npc_id, count)))   # room: a vendor's coin or day limit left, in items
		room[npc_id] = int(room.get(npc_id, count)) - n if room.has(npc_id) else 0
		bought += n
		return [n, n * 2]   # 4 copper value at half


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


# Each worker asks for its plan and stands where it goes (no walking here), then asks again: at the front its order is "working".
func _walk(town, npcs, ids: Array) -> void:
	for id in ids:
		var npc: Dictionary = npcs.npcs[id]

		for n in 80:   # to the goal, by the road's points when a road serves, then once more at it
			var p: Dictionary = town.plan(npc)

			if p.has("goal"):
				npc["pos"] = p["goal"]
			elif n >= 1:
				break


var startup_cfg: Dictionary = {}
var quota_cfg: Dictionary = {}   # town.json quota, taken out in _make (_test_quota)
var forage_cfg: Dictionary = {}   # town.json forage, taken out in _make (the food gatherer has its own test, _test_forage)


# The first days (Dave 21 Dec 2026): 3 stone pickaxes for the crew, then tools sold until no vendor buys; then the centre clearing and haul.
func _test_startup() -> void:
	var town = _make()[0]
	town.cfg["startup"] = startup_cfg.duplicate(true)
	town.cfg["startup"]["buyers"] = ["hob"]
	town.items = FakeItems.new()
	var ft: FakeTrade = FakeTrade.new()
	ft.room = {"hob": 2}
	town.trade = ft
	var t: Dictionary = {"id": "su", "centre": {"stone": [0.0, 0.0]}, "jobs": [], "log": [], "funds_copper": 0}
	town._plan_startup(t)
	var kinds: Array = (t["jobs"] as Array).map(func(j): return str(j["kind"]))
	check(kinds == ["tools", "clear", "haul", "build"] and int(t["jobs"][0]["prio"]) < 0, "the first days: tools first, then the centre clearing and its haul; the camp's build order (%s)" % str(kinds))
	var camp: Dictionary = t["jobs"][3]
	check(bool(camp.get("camp", false)) and int(camp["prio"]) < int(t["jobs"][0]["prio"]) and not town._waits_for_roads(t, camp), "the camp (fire, benches, beds) comes first and does not wait for the roads (Dave 21 Dec 2026)")
	check(town._gathered(camp, "stone") and not town._gathered({"kind": "build"}, "stone"), "the camp's stone is gathered, not bought (Lane A #2738)")
	var sleeper: Dictionary = {"id": "su_w1", "slot": 2, "town": "su"}
	var bed_at: Vector3 = town._camp_spot(t, sleeper)
	var laid_n: int = (town.items as FakeItems).goods_laid.size()
	check(town._camp_night(t, sleeper, {"pos": bed_at}).has("sleep") and (t.get("camp_rolls", {}) as Dictionary).has("su_w1") and (town.items as FakeItems).goods_laid.size() == laid_n + 1, "the first night he lays out his own bedroll at his spot and sleeps on it (Dave 21 Dec 2026)")
	town._camp_night(t, sleeper, {"pos": bed_at})
	check((town.items as FakeItems).goods_laid.size() == laid_n + 1, "it stays laid out: one bedroll, not one a night")
	t["inn"] = {"state": "built"}
	check(town._camp_pack_up(t, sleeper, {"pos": bed_at}).has("work") and (t["camp_rolls"] as Dictionary).is_empty() and town._camp_pack_up(t, sleeper, {"pos": bed_at}).is_empty(), "the inn stands: he rolls it up, then goes to the inn")
	t.erase("inn")
	town.towns.append(t)
	sleeper["role"] = "worker"
	town.staff["su_w1"] = sleeper
	t["sick"] = {"su_w1": {"kind": "fever", "day": town._day(town._now()), "dose": {}, "last_s": -1.0e9}}
	var sick_plan: Dictionary = town._plan_of({"id": "su_w1", "pos": bed_at})
	check(bool(sick_plan.get("sit", false)) and not sick_plan.has("sleep") and not sick_plan.has("away"), "a sick worker in a town with no inn sits awake on his camp bed, never away (healer's rounds) (%s)" % str(sick_plan))
	t.erase("sick")
	town.staff.erase("su_w1")
	var hand: Dictionary = {"id": "w1", "town": "su", "role": "worker"}
	var first: Dictionary = town.take_order(hand)
	var again: Dictionary = town.take_order(hand)
	check(first == camp and again == camp and str(camp["state"]) == "claimed" and (t["jobs"][0]["workers"] as Array).is_empty(), "the worker on the camp keeps it at his next step; the tools order does not take him off it (Lane A #2738: stopped 2 s after the claim)")
	camp["workers"] = []
	camp["state"] = "open"
	town.towns.erase(t)
	var logs_before: int = (town.items as FakeItems).logs_left
	check(town._build_take(t, camp, "log", 1) == 1 and (town.items as FakeItems).logs_left == logs_before - 1, "the camp's bench takes a log the centre clearing felled, before the haul (Lane A #2738: waited for 1 log)")
	var job: Dictionary = t["jobs"][0]
	var was_clock: float = clock
	clock = floor(clock / DAY) * DAY + 8.0 * 3600.0   # 8 AM: the morning's tool making
	var steps: int = 0
	check(not town._tools_step(t, job) and int(job.get("picks_made", 0)) == 0, "no tool is made while the crew is out gathering (Dave 21 Dec 2026: no goods out of the air)")

	for item in ["stone", "stick", "plant_fibre"]:
		town._camp_put(t, item, 500)   # the piles by the fire, as the crew gathered them (_test_gather walks the trips)

	job["phase"] = "make"

	while steps < 500 and TownScript._bag_size(t) < 4 and not town._tools_step(t, job):
		steps += 1

	check(int(job.get("picks_made", 0)) == 3 and ft.bought == 0 and TownScript._bag_size(t) == 4, "3 crew pickaxes, then 4 tools in Tom's bag; nothing sold from afar (Dave 21 Dec 2026) (%d steps, %s)" % [steps, str(t.get("sell_bag", {}))])
	town.cfg["sell_to"] = []   # startup.buyers only: Hob
	town.npcs.npcs["hob"] = {"id": "hob", "pos": Vector3(60.0, 10.0, 0.0)}
	var tom: Dictionary = {"id": "su_tom", "town": "su", "role": "manager", "slot": 0}
	var tom_npc: Dictionary = {"id": "su_tom", "pos": Vector3(0.0, 10.0, 0.0)}
	var leg: Dictionary = town._sell_round(t, tom, tom_npc)
	check(leg.has("goal") and ft.bought == 0, "Tom walks to the vendor with the bag before any sale (%s)" % str(leg))
	tom_npc["pos"] = Vector3(59.0, 10.0, 0.0)
	town._sell_round(t, tom, tom_npc)
	town._sell_round(t, tom, tom_npc)
	check(ft.bought == 2 and int(t["funds_copper"]) == 4 and int(t.get("tool_stock", {}).values().reduce(func(a, b): return a + b, 0)) == 2 and int(t.get("vendors_full_day", -1)) == town._day(clock), "at the vendor he sells the 2 it takes; the other 2 stay in town stock; the vendors are full today (%s)" % str(t.get("tool_stock", {})))
	town._tools_step(t, job)
	check(str(job["state"]) == "done", "the vendors are full: the tools order is done for the day")
	(town.npcs.npcs as Dictionary).erase("hob")
	town._reopen_tools(t)
	check(str(job["state"]) == "open", "the tools order opens again the next day")
	t["yard"] = {"x": 500.0, "z": 0.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0}
	t["buy_due"] = town._day(clock)
	t.erase("sell_round")
	t.erase("sold_day")
	var first_leg: Dictionary = town._sell_round(t, tom, tom_npc)
	check(int(t.get("sold_day", -1)) == town._day(clock) and bool((t.get("sell_round", {}) as Dictionary).get("yard", false)) and first_leg.has("goal"),
		"Tom's first round of the day takes today's yard lot with it (Lane A 37bcd57a: a second round for the lot, ~3.5 h of his shift) (%s)" % str(t.get("sell_round", {})))
	t.erase("sell_round")
	t.erase("yard")
	t.erase("buy_due")
	ft.room = {"hob": 1000}
	clock = floor(clock / DAY) * DAY + 11.0 * 3600.0   # the shift began at 7: past startup.tools_hours
	steps = 0

	while steps < 500 and not town._tools_step(t, job):
		steps += 1

	check(str(job["state"]) == "done" and steps < 5, "a vendor that buys all day: the tool making still ends tools_hours after the shift starts (Lane A #2740: it held the crew all day)")
	town._reopen_tools(t)
	t["jobs"].append({"id": "su_mountain_1", "kind": "road", "lanes": [-1.0, 1.0], "state": "open"})   # Mountain Rd open
	clock = floor(clock / DAY) * DAY + (float(town.shift_hours(t)[0]) + float(town.cfg["startup"]["tools_hours_road"]) + 0.1) * 3600.0
	steps = 0

	while steps < 500 and not town._tools_step(t, job):
		steps += 1

	check(town._road_stage(t) == "mountain" and str(job["state"]) == "done" and float(town.cfg["startup"]["tools_hours_road"]) < float(town.cfg["startup"]["tools_hours"]),
		"Mountain Rd open: the tool making ends tools_hours_road after the shift starts (Lane A 37bcd57a: 3 h of every hand each morning)")
	t["jobs"].pop_back()
	town._reopen_tools(t)
	clock = was_clock
	var talk: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TownScript.TALK_PATH))
	var said: Dictionary = TownScript._fill_talk(talk["roles"]["manager"], "Tom", "Town 1")
	check(str(said["nodes"]["about"]["text"]).begins_with("I am Tom. I run Town 1.") and str(said["barks"]["greeting"][0]).contains("Hello, friend"), "each town role has its talk, the name and the town filled in (Dave 21 Dec 2026)")


# The job routines (Dave 21 Dec 2026): a log section is felled, cleaned, replanted on the grid, rests and is cut again when it grows back; with
# no section left Pax gives the next road. A mining area gets one drop-off site (a wagon loop on level ground; only its track smoothed); once
# the area is cleared the road goes on at the wagon's grade to the next area; an area with no rock ends it.
func _test_routines() -> void:
	var town = _make()[0]
	var fi: FakeItems = FakeItems.new()
	town.items = fi
	var t: Dictionary = {"id": "rt", "x": 0.0, "z": 0.0, "jobs": [], "log": [], "funds_copper": 0, "staff": [], "places": {"mountain": [1000.0, 0.0]},
		"yard": {"x": 0.0, "z": 0.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0},
		"roads": [{"name": "Mountain Rd", "to": "mountain", "heading": 0.0, "points": [[100.0, 0.0], [125.0, 0.0], [150.0, 0.0]]},
			{"name": "River Rd", "to": "fresh", "heading": PI, "points": [[-100.0, 0.0], [-125.0, 0.0]]}]}
	town.plan_logging(t)
	var lj: Dictionary = t["jobs"][0]
	fi.trees_left = 2
	fi.tree_spots = [Vector3(110.0, 10.0, 8.0), Vector3(120.0, 10.0, -9.0)]
	fi.litter_rows = [[60, 5], [61, 4]]
	var steps: int = 0

	while steps < 40 and not town._step_job(t, lj):
		steps += 1

		if bool(lj.get("deliver", false)):
			town._deliver(t, lj)

	check(str(lj["state"]) == "done" and fi.planted.size() == 4 and fi.goods_laid.size() == 1 and int(fi.goods_laid[0][1]) == 5 and lj.has("regrow_at"),
		"a log section: 2 trees felled, the 5 sticks to the yard, the 4 seeds planted, then it rests (%d steps, %d planted)" % [steps, fi.planted.size()])
	var grid_ok: bool = fi.planted.all(func(p): return is_equal_approx(fmod(absf((p[1] as Vector2).x), 4.0), 0.0) and absf((p[1] as Vector2).y) >= 6.0)
	check(grid_ok, "the seeds go in on the 4 m grid, clear of the road (%s)" % str(fi.planted.map(func(p): return p[1])))
	# R-NPC-TOWN-PLANT-PATHS (Dave 1 Jan 2027: "they should not plant trees withing 3m of any path"): 3 m from the edge of every town road and
	# path line, built or planned (a main road's two lanes at 1 m, a patch's brown 1.25 m each side of its line); replanting goes on away from them.
	var pt: Dictionary = {"jobs": [{"kind": "road", "a": [0.0, 50.0], "b": [200.0, 50.0], "lanes": [-1.0, 1.0], "state": "open"},
		{"kind": "road", "street": true, "a": [130.0, 0.0], "b": [130.0, 100.0], "state": "done"}, {"kind": "path", "a": [0.0, -40.0], "b": [60.0, -40.0]}],
		"roads": [{"name": "Sea Lane", "points": [[0.0, -80.0], [60.0, -80.0]]}]}
	var pl: Array = TownLoggerScript._path_lines(town, pt, Vector2(100.0, 0.0), Vector2(150.0, 0.0), 200.0)
	check(TownLoggerScript._near_path(pl, Vector2(20.0, 50.0 - 2.25 - 2.9)) and not TownLoggerScript._near_path(pl, Vector2(20.0, 50.0 - 2.25 - 3.1)),
		"no tree 2.9 m from a planned road's edge; 3.1 m is allowed")
	check(TownLoggerScript._near_path(pl, Vector2(130.0 + 1.25 + 2.9, 20.0)) and not TownLoggerScript._near_path(pl, Vector2(130.0 + 1.25 + 3.1, 20.0)),
		"no tree 2.9 m from a side street's edge; 3.1 m is allowed")
	check(TownLoggerScript._near_path(pl, Vector2(30.0, -40.0 + 1.25 + 2.9)) and not TownLoggerScript._near_path(pl, Vector2(30.0, -40.0 + 1.25 + 3.1)),
		"no tree 2.9 m from a town path's edge; 3.1 m is allowed")
	check(TownLoggerScript._near_path(pl, Vector2(30.0, -80.0 + 2.25 + 2.9)) and not TownLoggerScript._near_path(pl, Vector2(30.0, -80.0 + 2.25 + 3.1)),
		"no tree 2.9 m from a planned main road's edge (t.roads, no order yet); 3.1 m is allowed")
	var gt: Dictionary = t.duplicate()
	var gjob: Dictionary = {"kind": "log", "a": [100.0, 0.0], "b": [150.0, 0.0], "stood": [[120.0, 12.0]]}
	gt["jobs"] = []
	gt["roads"] = []
	var free_grid: Array = town._plant_grid(gt, gjob)
	gt["jobs"] = [{"kind": "path", "a": [100.0, 12.0], "b": [150.0, 12.0]}]
	var path_grid: Array = town._plant_grid(gt, gjob)
	check(not free_grid.is_empty() and path_grid.is_empty(), "the replant grid round a stump by a path keeps 3 m off it; with no path it plants there (%s, %s)" % [str(free_grid), str(path_grid)])
	var was_planted: int = fi.planted.size()
	fi.refuse_plant = true
	var rjob: Dictionary = {"kind": "log", "state": "working", "phase": "plant", "a": [100.0, 0.0], "b": [150.0, 0.0], "stood": [[120.0, 20.0]], "seeds": {"oak_seed": 3}}
	gt["jobs"] = []
	for _k in 6:   # logging.plant_a_step spots a step, 9 spots round the stump
		if bool(rjob.get("deliver", false)):
			break

		TownLoggerScript._plant_step(town, gt, rjob)

	fi.refuse_plant = false
	check(fi.planted.size() == was_planted and int((rjob.get("pack", {}) as Dictionary).get("61", 0)) == 3 and bool(rjob.get("deliver", false)),
		"a seed the planter refuses (near a path) is kept and goes to the yard, not lost (%s)" % str(rjob.get("pack", {})))
	# NPC same rules (Dave 23 Dec 2026): the logger chops with the axe this step wore, logging.blows_a_step blows a step.
	var lj2: Dictionary = t["jobs"][1]
	town.staff["rt_w"] = {"id": "rt_w", "town": "rt", "role": "worker", "name": "Rolf", "tools": [{"id": "copper_axe", "class": "axe", "uses": 900.0}]}
	lj2["workers"] = ["rt_w"]
	lj2["state"] = "working"
	fi.trees_left = 1
	fi.chop_first = 1
	var felled_was: int = int(lj2.get("felled", 0))
	var sig_was: int = town._job_sig(lj2)
	town._wear(t, lj2)
	town._step_job(t, lj2)
	check(fi.last_log == ["copper_axe", float(town.cfg["logging"]["blows_a_step"])], "the logger's step: his copper axe, logging.blows_a_step blows (%s)" % str(fi.last_log))
	check(int(lj2.get("felled", 0)) == felled_was and lj2["at"] == [20105.0, 5025.0] and town._job_sig(lj2) != sig_was, "a chopping step: no tree down yet; he stands at the tree, and the blows count as progress (%s)" % str(lj2.get("at")))
	town._wear(t, lj2)
	town._step_job(t, lj2)
	check(int(lj2.get("felled", 0)) == felled_was + 1 and not lj2.has("chop"), "the next step fells it")
	# The logger stands on the road side of the tree (the tree falls away from the road): a falling tree hurts an NPC under it (NPC same rules).
	var stand: Vector2 = town._fell_stand(Vector2(110.0, 8.0), Vector2(100.0, 0.0), Vector2(150.0, 0.0), 1)
	var stand0: Vector2 = town._fell_stand(Vector2(110.0, 8.0), Vector2(100.0, 0.0), Vector2(150.0, 0.0), 0)
	check(stand.is_equal_approx(Vector2(110.0, 5.0)) and stand0.y < 8.0 and absf(stand0.x - 110.0) <= 1.3, "the logger stands 3 m off the tree, between it and the road (%s, %s)" % [str(stand), str(stand0)])
	check(not town._fell_stand(Vector2(120.0, 0.2), Vector2(100.0, 0.0), Vector2(150.0, 0.0), 0).is_finite(), "a tree on the line: no side, the usual spot")
	# NPC same rules (Dave 23 Dec 2026): a clearing row's tree takes a player's axe blows too, struck with the axe of the worker whose turn it is.
	town.staff["rt_v"] = {"id": "rt_v", "town": "rt", "role": "worker", "name": "Vic", "tools": []}
	var cj: Dictionary = {"id": "rt_clear9", "kind": "clear", "name": "a test clearing", "rect": {"x": 0.0, "z": 0.0, "dir": 0.0, "half_l": 4.0, "half_w": 4.0},
		"rows": 2, "row": 0, "patches": [], "i": 0, "tries": 0, "prio": 1, "workers": ["rt_w", "rt_v"], "state": "working"}
	var axe_rec: Dictionary = town.staff["rt_w"]["tools"][0]
	var uses_was: float = float(axe_rec["uses"])
	var clear_blows: float = float(town.cfg["tools"]["clear_blows_a_step"])
	fi.clear_chop = 1
	fi.clear_fell = 1
	town._wear(t, cj)
	town._step_job(t, cj)
	check(fi.last_clear == ["copper_axe", clear_blows] and cj.has("chop") and is_equal_approx(float(axe_rec["uses"]), uses_was - clear_blows),
		"a clearing step: Rolf's copper axe, %d blows, the tree still stands, the axe worn a use a blow (%s, %.0f uses)" % [int(clear_blows), str(fi.last_clear), float(axe_rec["uses"])])
	town._wear(t, cj)
	town._step_job(t, cj)
	check(fi.last_clear[0] == "no_axe" and is_equal_approx(float(axe_rec["uses"]), uses_was - clear_blows) and int(cj["wear_i"]) == 2,
		"Vic's turn: no axe, no blow, no wear; the turn goes on (%s)" % str(fi.last_clear))
	town._wear(t, cj)
	town._step_job(t, cj)
	check(fi.last_clear[0] == "copper_axe" and not cj.has("chop") and int(cj["row"]) == 0 and is_equal_approx(float(axe_rec["uses"]), uses_was - 2.0 * clear_blows),
		"Rolf's next blows fell it: the row stays for its next tree (%s)" % str(fi.last_clear))
	town.staff.erase("rt_v")
	town.staff.erase("rt_w")
	t["jobs"][1]["state"] = "done"   # the second section done too
	town._routines(t)
	check(str(lj["state"]) == "done" and (t["jobs"] as Array).any(func(j): return str(j["id"]) == "rt_log_fresh1"), "no section left to cut: Pax gives the loggers River Rd")
	var was: float = clock
	clock += 7.0 * DAY
	town._routines(t)
	clock = was
	check(str(lj["state"]) == "open" and int(lj["felled"]) == 0 and str(lj.get("phase", "fell")) == "fell", "grown back: the first section is cut again")

	town.cfg["mining"]["area_pieces"] = 2
	town.cfg["mining"]["extend_pieces"] = 2
	t["mining"] = true
	town._plan_mining_on(t, t["roads"][0], 0)
	var drop_jobs: Array = (t["jobs"] as Array).filter(func(j): return str(j["kind"]) == "drop")
	var mines: Array = (t["jobs"] as Array).filter(func(j): return str(j["kind"]) == "mine")
	check(mines.size() == 2 and drop_jobs.size() == 1 and (t["drops"] as Array).size() == 1 and mines.all(func(m): return int(m["area"]) == 1) and town._job_role("drop") == "worker"
		and not (t["jobs"] as Array).any(func(j): return str(j["kind"]) == "landing"), "the miners' area: one drop-off site, no landing order")
	var site: Dictionary = t["drops"][0]
	var dj: Dictionary = drop_jobs[0]
	check((site["spots"] as Array).size() == 2 and (dj["patches"] as Array).size() >= 8 and (dj["patches"] as Array).all(func(pp): return (pp as Array).size() == 3)
		and absf(Vector2(float(dj["patches"][0][0]) - float(site["x"]), float(dj["patches"][0][1]) - float(site["z"])).length() - float(site["r"])) < 0.2,
		"the drop-off site: 2 loading spots, its track patches round the loop at its radius, each with its own height")

	for m in mines:
		m["state"] = "done"
		m["got"] = 6

	town._next_mining_area(t)
	var points: Array = t["roads"][0]["points"]
	var new_roads: Array = (t["jobs"] as Array).filter(func(j): return str(j["kind"]) == "road")
	check(points.size() == 5 and new_roads.size() == 2 and (t["drops"] as Array).size() == 2, "the area cleared: the road goes on 2 pieces at the wagon's grade, with the next drop-off site (%d points)" % points.size())

	for j in t["jobs"]:
		if str(j["kind"]) == "mine":
			j["state"] = "done"
			j.erase("got")

	town._next_mining_area(t)
	check(bool(t.get("mining_end", false)) and points.size() == 5, "an area with no rock: the road ends there")


# The tools crew gathers by hand (Dave 21 Dec 2026: "they actually have to go get the materials then they should come back and drop them near the
# fire. then when they have a bunch everyone can sit on the beches and make tools"): trips to loose goods in the world, piles by the fire, then the benches.
class FakeGather extends FakeItems:
	var loose: Dictionary = {}   # world id -> [kind, position, count]
	var taken: int = 0

	func crew_gather_find(at: Vector3, r: float, kind: String, skip: Array = []) -> Dictionary:
		var best: int = -1

		for id in loose:
			if str(loose[id][0]) == kind and not skip.has(id) and (loose[id][1] as Vector3).distance_to(at) <= r and (best < 0 or (loose[id][1] as Vector3).distance_to(at) < (loose[best][1] as Vector3).distance_to(at)):
				best = int(id)

		return {} if best < 0 else {"pos": loose[best][1], "id": best}

	func crew_gather_take(found: Dictionary, most: int) -> int:
		var id: int = int(found.get("id", -1))

		if not loose.has(id):
			return 0

		var n: int = mini(most, int(loose[id][2]))
		loose[id][2] = int(loose[id][2]) - n

		if int(loose[id][2]) <= 0:
			loose.erase(id)

		taken += n
		return n


func _test_gather() -> void:
	var town = _make()[0]
	town.cfg["startup"] = startup_cfg.duplicate(true)
	var fake: FakeGather = FakeGather.new()
	town.items = fake

	for k in 40:
		var kind: String = ["stone", "stick", "plant_fibre"][k % 3]
		fake.loose[k] = [kind, Vector3(15.0 + float(k), 10.0, -10.0 + float(k % 5)), 3 if kind == "plant_fibre" else 1]

	var t: Dictionary = {"id": "ga", "centre": {"stone": [0.0, 0.0]}, "jobs": [], "log": [], "funds_copper": 0, "staff": ["ga_w1"], "kit": {}}
	var job: Dictionary = {"id": "ga_tools", "kind": "tools", "state": "claimed", "workers": ["ga_w1"], "after": [], "prio": -40}
	t["jobs"].append(job)
	town.towns.append(t)
	var rec: Dictionary = {"id": "ga_w1", "town": "ga", "role": "worker", "slot": 0}
	var npc: Dictionary = {"id": "ga_w1", "pos": Vector3(0.0, 10.0, 3.0)}
	var was_clock: float = clock
	clock = floor(clock / DAY) * DAY + 8.0 * 3600.0
	var first: Dictionary = town._tools_hand(t, rec, npc, job)
	var trip: Dictionary = (job.get("trips", {}) as Dictionary).get("ga_w1", {})
	check(not first.has("goal") and not trip.is_empty() and not trip.has("carry"), "he picks the nearest loose good it is shortest of (%s)" % str(trip))
	var walked: int = 0
	var sat: Dictionary = {}

	for _n in 400:
		town._find_frame = -1   # a new frame each pass (this test runs in one)
		var p: Dictionary = town._tools_hand(t, rec, npc, job)

		if p.has("goal"):
			walked += 1
			npc["pos"] = p["goal"]   # he walks there (the walk itself is _test_walk_round's)
		elif bool(p.get("sit", false)):
			sat = p
			break

	var want: Dictionary = town._tools_want(t, job)
	var piled: int = 0
	var enough: bool = true

	for item in want:
		piled += town._camp_has(t, item)
		enough = enough and town._camp_has(t, item) >= int(want[item])

	check(not sat.is_empty() and str(job.get("phase", "")) == "make" and enough, "the piles by the fire hold a batch, then he sits on a bench (%s, %s)" % [str(want), str(t.get("camp_piles", {}))])
	check(fake.taken == piled and fake.goods_laid.size() > 3 and walked > 6, "every good on the piles was taken from the world and carried there, none made from nothing (%d taken, %d piled, %d walks)" % [fake.taken, piled, walked])
	check((npc["pos"] as Vector3).distance_to(town._bench_seat(t, rec)) < 1.6, "his seat is his bench (%s)" % str(npc["pos"]))
	job["state"] = "working"
	var steps: int = 0

	while steps < 50 and int(job.get("picks_made", 0)) < 1:
		town._tools_step(t, job)
		steps += 1

	check(int(job.get("picks_made", 0)) == 1, "at the bench they make a stone pickaxe from the piles (%d steps)" % steps)
	fake.loose.clear()
	job["phase"] = "gather"
	job["trips"] = {}
	var looks: int = 0

	while looks < 6 and str(job["state"]) != "done":
		town._find_frame = -1
		town._tools_hand(t, rec, npc, job)
		looks += 1

	check(str(job["state"]) == "done" and float(job.get("reach_m", 0.0)) == float(town.cfg["startup"].get("fuel_gather_m", 150.0)),
		"no loose good left out to fuel_gather_m (the reach widens from gather_m, Lane B 7873c876): the order ends for the day, nothing comes from the air (%d looks)" % looks)
	town.towns.erase(t)
	clock = was_clock

	# NPC same rules (Dave 23 Dec 2026: no free materials): a worker with no stone axe and no goods for one gathers a stone, a stick and plant
	# fibre by hand onto the piles by the fire, makes his two stone axes (1 stone, 1 stick, 2 twine of 3 fibre each), then gathers no more.
	var own_town = _make()[0]
	var own_items: FakeGather = FakeGather.new()
	own_town.items = own_items

	for k in 12:
		var own_kind: String = ["stone", "stick", "plant_fibre"][k % 3]
		own_items.loose[100 + k] = [own_kind, Vector3(20.0 + float(k), 10.0, 5.0), 3 if own_kind == "plant_fibre" else 1]

	var ot: Dictionary = {"id": "ow", "centre": {"stone": [0.0, 0.0]}, "jobs": [], "log": [], "funds_copper": 0, "staff": ["ow_w"], "kit": {}}
	own_town.towns.append(ot)
	var orec: Dictionary = {"id": "ow_w", "town": "ow", "role": "worker", "name": "Ola", "slot": 0}
	own_town.staff["ow_w"] = orec
	own_town._start_tools(orec)
	orec["tools"] = (orec["tools"] as Array).filter(func(tool): return str(tool["class"]) != "axe")
	var onpc: Dictionary = {"id": "ow_w", "pos": Vector3(0.0, 10.0, 0.0)}
	own_town._tools_now(orec)
	check(str(orec.get("own_fetch", "")) == "stone" and own_town.tools_of(orec, "axe") == 0, "no axe and no goods: he makes none and goes to gather stone first (%s)" % str(orec.get("own_fetch")))
	var trips_n: int = 0

	for _n in 300:
		own_town._find_frame = -1
		var op: Dictionary = own_town._own_gather(ot, orec, onpc)

		if op.has("goal"):
			onpc["pos"] = op["goal"]
		elif op.is_empty():
			break

		trips_n += 1

	var left_n: int = own_items.loose.size()
	check(own_town.tools_of(orec, "axe") == 2 and not orec.has("own_fetch"), "he gathered by hand and made his two stone axes (%d axes, %d passes)" % [own_town.tools_of(orec, "axe"), trips_n])
	check(own_town._own_gather(ot, orec, onpc).is_empty() and own_items.loose.size() == left_n, "with his axes made he gathers no more")
	check(own_items.taken == 16, "every good came off the ground by hand: 2 stone, 2 sticks, 12 fibre (%d taken)" % own_items.taken)
	orec["tools"] = (orec["tools"] as Array).filter(func(tool): return str(tool["class"]) != "axe")
	own_items.loose.clear()
	own_town._tools_now(orec)
	own_town._find_frame = -1
	own_town._own_gather(ot, orec, onpc)
	check(not orec.has("own_fetch") and int(orec.get("own_none_day", -1)) == own_town._day(own_town._now()) and own_town.tools_of(orec, "axe") == 0,
		"no stone within reach: he stops for the day and makes no axe (%s)" % str(orec.get("own_fetch", "")))


# A town walker in a pocket open away from its goal walks out and round it (Lane A #2738: the sawyer stood all night at the sawmill), never jumps.
func _test_walk_round() -> void:
	var npcs = NpcsScript.new()
	npcs.setup("")
	npcs.ground_height = func(_x, _z): return 0.0
	npcs.blocked = func(x, z): return (x > 1.0 and x < 2.0 and absf(z) < 4.0) or (x > -4.0 and x < 2.0 and absf(z) > 3.5 and absf(z) < 4.5)   # a pocket open away from the goal
	var npc: Dictionary = {"pos": Vector3.ZERO, "heading": 0.0, "speed": 0.0, "state": 0}
	var goal: Vector3 = Vector3(10.0, 0.0, 0.0)
	var jump: float = 0.0

	for i in 400:
		var was: Vector3 = npc["pos"]
		npcs._step_chore(npc, {"goal": goal, "mps": 1.3}, 0.5)
		jump = maxf(jump, (npc["pos"] - was).length())

	check(Vector2(npc["pos"].x - goal.x, npc["pos"].z - goal.z).length() < 1.0 and jump < 1.0, "boxed in: the walker goes out of the pocket and round to the goal (%s, longest step %.2f m)" % [str(npc["pos"]), jump])
	var wide = NpcsScript.new()   # Lane A d23e9ba4: Cedric stayed 12 days behind a pond by the sawmill; the side tries never went round it
	wide.setup("")
	wide.ground_height = func(_x, _z): return 0.0
	wide.blocked = func(x, z): return x > 5.0 and x < 9.0 and absf(z) < 40.0   # a pond 80 m wide across the way
	var far_goal: Vector3 = Vector3(20.0, 0.0, 0.0)

	for start in [0, 500]:
		var w: Dictionary = {"pos": Vector3.ZERO, "heading": 0.0, "speed": 0.0, "state": 0, "sides": start}
		var big: float = 0.0
		var rounded: bool = false

		for i in 4000:
			var at: Vector3 = w["pos"]
			wide._step_chore(w, {"goal": far_goal, "mps": 1.3}, 0.5)
			big = maxf(big, (w["pos"] - at).length())
			rounded = rounded or w.has("round")

			if Vector2(w["pos"].x - far_goal.x, w["pos"].z - far_goal.z).length() < 0.5:
				break

		check(Vector2(w["pos"].x - far_goal.x, w["pos"].z - far_goal.z).length() < 1.0 and big < 1.0 and rounded and not w.has("sides"),
			"an 80 m pond, %d side tries before: the walker finds a way round it (A*), never jumps, and the count is gone at the goal (%s, longest step %.2f m)" % [start, str(w["pos"]), big])

	wide.cfg["round_cells"] = 0   # no grid: the side tries alone (review 3153 #6)
	var s: Dictionary = {"pos": Vector3.ZERO, "heading": 0.0, "speed": 0.0, "state": 0}
	var most_m: float = 0.0
	var step_m: float = 0.0
	var tries: int = 0

	for i in 600:
		var at2: Vector3 = s["pos"]
		wide._step_chore(s, {"goal": far_goal, "mps": 1.3}, 0.5)
		step_m = maxf(step_m, (s["pos"] - at2).length())
		most_m = maxf(most_m, absf(float(s["pos"].z)))
		tries = maxi(tries, int(s.get("sides", 0)))

	check(not s.has("round") and tries > 0 and step_m < 1.0 and most_m > 8.0,
		"no grid: the side tries go wider, never jump (%d tries, %.0f m off the line, longest step %.2f m)" % [tries, most_m, step_m])


# The town's week (Dave 21 Dec 2026: "set the marker thats day 1. get to work for 5 days, then take 2 days off").
func _test_week() -> void:
	var town = _make()[0]
	town.cfg["week_from_founding"] = true
	var t: Dictionary = {"id": "wk", "founded_s": 103.0 * DAY + 15.0 * 3600.0}   # the flag went in on world day 103, in the afternoon
	var works: Array = []

	for d in 9:
		works.append(town._work_day(103.0 * DAY + float(d) * DAY + 9.0 * 3600.0, t))

	check(works == [true, true, true, true, true, false, false, true, true], "day 1 is the flag's day: 5 work days, then 2 days off (%s)" % str(works))
	town.cfg["work_sun_margin_h"] = 1.0   # the shift follows each town's own sun (survival audit F10): its z, not the starter's
	town.sunrise_now = func(z: float) -> float: return 5.0 if not is_nan(z) and z > 0.0 else (7.0 if not is_nan(z) else 99.0)
	var north: Array = town.shift_hours({"centre": {"stone": [0.0, 500.0]}})
	var south: Array = town.shift_hours({"z": -500.0})
	var polar: Array = town.shift_hours({})
	town.sunrise_now = Callable()
	check(north == [6.0, 18.0] and south == [8.0, 16.0] and polar == [9.0, 15.0], "each town works by its own sunrise; a sun past 8 h is held at 8 (%s / %s / %s)" % [str(north), str(south), str(polar)])
	t["staff"] = ["wk_k", "wk_i", "wk_e", "wk_g"]   # Dave 22 Dec 2026: on days off only the inn, the temples and the guards work; the shops are closed
	town.towns = [t]
	town.staff = {"wk_k": {"id": "wk_k", "town": "wk", "role": "keeper"}, "wk_i": {"id": "wk_i", "town": "wk", "role": "innkeeper"},
		"wk_e": {"id": "wk_e", "town": "wk", "role": "temple_keeper"}, "wk_g": {"id": "wk_g", "town": "wk", "role": "guard"}}
	clock = 108.0 * DAY + 9.0 * 3600.0   # a day off, mid-morning
	var off_day: Array = [town.trade_closed("wk_k") != "", town.trade_closed("wk_i"), town.trade_closed("wk_g"), town.trade_closed("hob"), town._day_off_shift(town.staff["wk_e"]), town._day_off_shift(town.staff["wk_k"])]
	clock = 108.0 * DAY + 2.0 * 3600.0
	var night_temple: bool = town._day_off_shift(town.staff["wk_e"])
	t["centre"] = {"stone": [0.0, 0.0]}
	t["x"] = 0.0
	t["z"] = 0.0
	t["hall"] = {"x": 10.0, "z": 0.0}
	clock = 108.0 * DAY + 9.0 * 3600.0
	town.staff["wk_g"]["paid_day"] = 107   # paid on the last work day; no wages on the days off
	var guard_on: Dictionary = town._guard_plan(town.staff["wk_g"], {"pos": Vector3(0.0, 0.0, 6.0)})
	clock = 109.0 * DAY + 9.0 * 3600.0
	var guard_on2: Dictionary = town._guard_plan(town.staff["wk_g"], {"pos": Vector3(0.0, 0.0, 6.0)})
	town.staff["wk_g"]["paid_day"] = 106   # not paid on the last work day: off duty
	var guard_off: Dictionary = town._guard_plan(town.staff["wk_g"], {"pos": Vector3(0.0, 0.0, 6.0)})
	var temple_plan: Dictionary = town._plan_of({"id": "wk_e", "pos": Vector3(0.0, 0.0, 0.0)})
	var post: Vector3 = guard_on.get("goal", Vector3.INF)
	check(Vector2(post.x, post.z).is_equal_approx(Vector2(6.0, 0.0)) and str(guard_on2) == str(guard_on) and str(guard_off) != str(guard_on),
		"the day guard keeps his post on both days off on the last work day's pay; unpaid he is off duty (%s / %s / %s)" % [str(guard_on), str(guard_on2), str(guard_off)])
	check((temple_plan.get("goal", Vector3.INF) as Vector3).is_equal_approx(town.stand_spot(town.staff["wk_e"])),
		"on a day off the temple keeper walks to her work spot, not to the fire (%s)" % str(temple_plan))
	clock = 107.0 * DAY + 9.0 * 3600.0   # a work day
	check(off_day == [true, "", "", "", true, false] and not night_temple and town.trade_closed("wk_k") == "",
		"on a day off the warehouse keeper's shop is closed, the inn trades, the temple keeper works her shift hours (%s, night %s)" % [str(off_day), str(night_temple)])


# The crew calls the inn's room makes (ServerItems take_coins, inn_rented, rent_inn), with a purse of `coins` copper.
class InnItems:
	var coins: int = 3
	var rented: Dictionary = {}

	func take_coins(_peer: int, copper: int) -> bool:
		if coins < copper:
			return false

		coins -= copper
		return true

	func inn_rented(peer: int, town_id: String) -> bool:
		return rented.has(peer) and str(rented[peer][0]) == town_id

	func rent_inn(peer: int, town_id: String, until: float) -> void:
		rented[peer] = [town_id, until]


# The inn (Dave 21 Dec 2026: "the inn keeper will need a wife or a helper. the inn should always be open ... eat, buy a room to sleep. talk
# to the bartender/inn keeper of the day. talk to patrons"): the keeper and the helper take turns every day, at the counter; staff eat at its
# tables; a room costs room_copper into the funds and is kept till the next morning.
func _test_inn() -> void:
	var town = _make()[0]
	var fake := InnItems.new()
	town.items = fake
	var t: Dictionary = {"id": "inn", "staff": ["inn_a", "inn_b", "inn_w"], "funds_copper": 100, "log": [], "jobs": [], "inn": {"state": "built", "anchor": [100.0, 10.0, 200.0], "yaw": 90.0}}
	town.towns = [t]
	town.staff = {"inn_a": {"id": "inn_a", "town": "inn", "role": "innkeeper", "slot": 0}, "inn_b": {"id": "inn_b", "town": "inn", "role": "innkeeper", "slot": 1},
		"inn_w": {"id": "inn_w", "town": "inn", "role": "worker", "slot": 5}}
	var day0: float = 105.0 * DAY   # the shifts are checked on day 110, a day off in the world's week (110 % 7 = 5)
	var shifts: Array = []

	for h in [9.0, 22.0, 3.0]:
		shifts.append([town.inn_shift_now(t, "inn_a", 110.0 * DAY + h * 3600.0), town.inn_shift_now(t, "inn_b", 110.0 * DAY + h * 3600.0)])

	check(shifts == [[true, false], [false, true], [false, true]], "the keeper works the day, the helper the night, on a day off too (%s)" % str(shifts))
	var counter: Vector3 = town._inn_spot(t, [16.5, -10.5])
	check(counter.is_equal_approx(Vector3(89.5, 10.6, 183.5)), "the counter in the inn's frame, turned with the inn (%s)" % str(counter))
	clock = day0 + 9.0 * 3600.0
	var far: Dictionary = town._innkeeper_plan(town.staff["inn_a"], {"pos": Vector3(60.0, 10.0, 200.0)})
	var there: Dictionary = town._innkeeper_plan(town.staff["inn_a"], {"pos": counter})
	var off: Dictionary = town._innkeeper_plan(town.staff["inn_b"], {"pos": counter})
	var rested: Dictionary = town._innkeeper_plan(town.staff["inn_b"], {"pos": town._inn_spot(t, [14.5, -8.5])})
	check(far.has("goal") and there.has("face") and not there.has("away") and off.has("goal") and bool(rested.get("away", false)), "on shift he walks to the counter and stays; off shift he walks to the stairs and is away there (%s / %s / %s / %s)" % [str(far), str(there), str(off), str(rested)])
	t["staff"] = ["inn_a", "inn_w"]
	check(town.inn_shift_now(t, "inn_a", 110.0 * DAY + 22.0 * 3600.0), "one keeper alone keeps the inn open at night too")
	t["staff"] = ["inn_a", "inn_x1", "inn_x2", "inn_x3", "inn_w"]   # the beds go in turn to the staff with no home: the fifth gets an upstairs bed
	var w: Dictionary = town.staff["inn_w"]
	var low: Vector3 = town._inn_spot(t, [14.5, -4.0])   # the stair piece's foot (local +z; town.json inn_staff.stairs)
	var high: Vector3 = town._inn_spot(t, [14.5, -8.0])
	var bed: Array = town._inn_bed(t, w)
	var to_stairs: Dictionary = town._night(t, w, {"pos": Vector3(60.0, 10.0, 260.0)})
	var up_run: Dictionary = town._night(t, w, {"pos": low})
	var mid_y: float = town._floor_y(t, w, low.lerp(high, 0.5))
	var at_top: Dictionary = town._night(t, w, {"pos": high})
	var to_bed: Dictionary = town._night(t, w, {"pos": high})
	var asleep: Dictionary = town._night(t, w, {"pos": bed[0] if not bed.is_empty() else high})
	check(bed.size() == 2 and int(bed[1]) == 1 and to_stairs.has("goal") and (to_stairs["goal"] as Vector3).distance_to(low) < 0.01 and (up_run["goal"] as Vector3).distance_to(high) < 0.01
		and is_equal_approx(mid_y, 10.0 + (0.6 + 4.72) * 0.5) and int(w.get("storey", 0)) == 1 and bool(at_top.get("upstairs", false)) and (to_bed["goal"] as Vector3).distance_to(bed[0]) < 0.01
		and bool(asleep.get("sleep", false)) and is_equal_approx(town._floor_y(t, w, bed[0]), 14.72),
		"at night a worker walks to the stairs, up the run (the floor rises under him), to his bed upstairs and sleeps in it (%s / %s / %s / %s)" % [str(to_stairs), str(up_run), str(to_bed), str(asleep)])
	var down: Dictionary = town._climb(t, w, {"pos": bed[0] if not bed.is_empty() else high}, false, "inn")
	var down_run: Dictionary = town._climb(t, w, {"pos": high}, false, "inn")
	var down_end: Dictionary = town._climb(t, w, {"pos": low}, false, "inn")
	check(down.has("goal") and (down["goal"] as Vector3).distance_to(high) < 0.01 and (down_run["goal"] as Vector3).distance_to(low) < 0.01 and not down_end.has("goal") and int(w.get("storey", 1)) == 0,
		"in the morning he comes down: to the top of the stairs, down the run, then on the ground floor (%s / %s)" % [str(down), str(down_run)])
	check(is_nan(town._floor_y(t, w, Vector3(60.0, 10.0, 260.0))) and is_equal_approx(town._floor_y(t, w, town._inn_spot(t, [4.0, -11.0])), 10.6), "outside the inn: the ground; inside on the ground floor: its floor")
	t["staff"] = ["inn_a", "inn_b", "inn_w"]
	var seat: Array = town.seat_spot(t, 5)
	check(seat.size() == 2 and (seat[0] as Vector3).is_equal_approx(town._inn_spot(t, [3.7, -15.15])) and (seat[1] as Vector3).is_equal_approx(town._inn_spot(t, [4.0, -15.8])), "slot 5 sits at the second table, facing it (%s)" % str(seat))
	check(town.inn_room(7, "inn_a").contains("5 copper") and fake.rented.is_empty() and int(t["funds_copper"]) == 100, "3 copper: no room")
	fake.coins = 10
	var said: String = town.inn_room(7, "inn_a")
	check(said.contains("Sleep well") and int(t["funds_copper"]) == 105 and fake.coins == 5 and is_equal_approx(float(fake.rented[7][1]), day0 + DAY + 10.0 * 3600.0), "a room: 5 copper to the funds, the bed till 10 the next morning (%s)" % said)
	check(town.inn_room(7, "inn_a").contains("ready") and fake.coins == 5, "asked again the same night: no second charge")
	t["inn"]["state"] = "build"
	check(town.seat_spot(t, 99).is_empty() and bool(town._innkeeper_plan(town.staff["inn_a"], {"pos": counter}).get("away", false)), "no inn yet: no seat there, no keeper at a counter")


# The evening (G3 plan E1; Dave 22 Dec 2026: "people come out for an hour or two at night then home to bed so they can work tomorrow";
# "for now they just find empty seats at the in and sit down"): from the shift's end each paid staff member walks to the nearest free inn
# seat, stays the meal plus 0 to 2 hours by sociability, buys one drink, then goes home. A held seat is nobody else's.
class FirePick:   # NPC free time R0: this staff member always keeps to the fire
	func pick(_rec: Dictionary, _block: String, _places: Array) -> String:
		return "fire"


class BarTrade:
	var stock: Dictionary = {"herbal_tea": 10, "fruit_juice": 4, "milk": 10}
	var taken: Array = []

	func stock_of(_npc_id: String, item_id: String) -> int:
		return int(stock.get(item_id, 0))

	func shelf_most(_npc_id: String, _item_id: String) -> int:
		return 10

	func shelf_take(_npc_id: String, item_id: String, n: int) -> int:
		var k: int = mini(n, int(stock.get(item_id, 0)))
		stock[item_id] = int(stock.get(item_id, 0)) - k
		taken.append(item_id)
		return k


# Perf audit 0004: on the server Tom and Pax plan once each plan_every_ms (50), not every frame; tests keep 0 (every tick).
func _test_plan_gate() -> void:
	var town = _make()[0]
	check(town.plan_gate(0) and town.plan_gate(0), "plan_every_ms 0: every tick plans")
	town.plan_every_ms = 50
	var opens: Array = [town.plan_gate(1000), town.plan_gate(1010), town.plan_gate(1049), town.plan_gate(1050), town.plan_gate(1060), town.plan_gate(1101)]
	check(opens == [true, false, false, true, false, true], "plan_every_ms 50: the gate opens once each 50 ms (%s)" % str(opens))


func _test_evening() -> void:
	var town = _make()[0]
	town.items = InnItems.new()
	var bar := BarTrade.new()
	town.trade = bar
	var t: Dictionary = {"id": "eve", "staff": ["eve_k", "eve_a", "eve_b", "eve_c"], "funds_copper": 100, "log": [], "jobs": [], "inn": {"state": "built", "anchor": [100.0, 10.0, 200.0], "yaw": 90.0}}
	town.towns = [t]
	var day0: float = 105.0 * DAY

	while not town._work_day(day0, t):
		day0 += DAY

	var d: int = town._day(day0)
	town.staff = {"eve_k": {"id": "eve_k", "town": "eve", "role": "innkeeper", "slot": 0},
		"eve_a": {"id": "eve_a", "town": "eve", "role": "worker", "slot": 1, "paid_day": d, "purse": 20, "traits": {"sociability": 25}},
		"eve_b": {"id": "eve_b", "town": "eve", "role": "worker", "slot": 2, "paid_day": d, "purse": 20, "traits": {"sociability": 75}},
		"eve_c": {"id": "eve_c", "town": "eve", "role": "worker", "slot": 3, "paid_day": d - 1, "purse": 20, "traits": {"sociability": 50}}}
	var door: Vector3 = town._inn_spot(t, [4.0, -11.0])
	clock = day0 + 18.2 * 3600.0
	check(town.cfg.has("evening") and is_equal_approx(float(town.cfg["day"]["dinner_h"]), 1.0), "town.json has the evening and a 1-hour dinner")
	var a: Dictionary = {"id": "eve_a", "pos": door}
	var b: Dictionary = {"id": "eve_b", "pos": door}
	var go_a: Dictionary = town._plan_of(a)
	var go_b: Dictionary = town._plan_of(b)
	check(go_a.has("goal") and go_b.has("goal") and (go_a["goal"] as Vector3).distance_to(go_b["goal"]) > 0.3, "after the shift both walk to the inn, each to a different free seat (%s / %s)" % [str(go_a), str(go_b)])
	a["pos"] = go_a["goal"]
	var sat: Dictionary = town._plan_of(a)
	var rec_a: Dictionary = town.staff["eve_a"]
	check(bool(sat.get("sit", false)) and int(rec_a.get("out_day", -1)) == d and float(rec_a["out_until"]) > clock and float(rec_a["out_until"]) <= day0 + 22.0 * 3600.0 + 0.1, "at the seat he sits; his stay is set, at most till the window's end (%s)" % str(rec_a))
	check(bar.taken.size() == 1 and int(rec_a["purse"]) == 19 and int(t["funds_copper"]) == 101, "one drink off the inn shelf, paid into the town funds (%s, purse %d)" % [str(bar.taken), int(rec_a["purse"])])
	check(not bar.taken.has("fruit_juice"), "a row at or under half its most is left for the players")
	town._plan_of(a)
	check(bar.taken.size() == 1, "one drink an evening")
	var by_fire: Dictionary = {"id": "eve_f", "town": "eve", "role": "worker", "purse": 20}
	TownEvening.sat_down(town, t, by_fire, false)   # R0 fire pick with the inn built: his evening is set, no drink from the inn shelf
	check(bar.taken.size() == 1 and int(by_fire["purse"]) == 20 and int(by_fire.get("out_day", -1)) == d, "a fire pick sits out the evening at the fire: no inn drink, no pay (%s)" % str(bar.taken))
	bar.stock = {"herbal_tea": 5, "fruit_juice": 5, "milk": 5}   # every drink row at half its most: all left for the players
	b["pos"] = go_b["goal"]
	var sat_b: Dictionary = town._plan_of(b)
	check(bool(sat_b.get("sit", false)) and bar.taken.size() == 1 and int(town.staff["eve_b"]["purse"]) == 20, "every row at half its most: he sits, no drink (%s)" % str(bar.taken))
	var c: Dictionary = {"id": "eve_c", "pos": door}
	var home_c: Dictionary = town._plan_of(c)
	check(not bool(home_c.get("sit", false)) and (town.evening_seats.get("eve", {}) as Dictionary).values().count("eve_c") == 0, "unpaid today: no evening out, no seat, home (%s)" % str(home_c))
	clock = float(rec_a["out_until"]) + 60.0
	var later: Dictionary = town._plan_of(a)
	check(not bool(later.get("sit", false)), "his stay is over: he leaves the seat for home (%s)" % str(later))
	# NPC free time R0 through _plan_of: with the inn built, a fire pick walks to the town fire, holds no inn seat and takes no inn drink.
	var real_free = town.free_time
	town.free_time = FirePick.new()
	t["centre"] = {"stone": [100.0, 230.0]}
	town.staff["eve_d"] = {"id": "eve_d", "town": "eve", "role": "worker", "slot": 4, "paid_day": d, "purse": 20, "traits": {"sociability": 50}}
	(t["staff"] as Array).append("eve_d")
	clock = day0 + 18.3 * 3600.0
	var dd: Dictionary = {"id": "eve_d", "pos": door}
	var go_d: Dictionary = town._plan_of(dd)
	var fire_d: Vector3 = town.fire_spot(town.staff["eve_d"])
	check(go_d.has("goal") and Vector2(fire_d.x - 100.0, fire_d.z - 230.0).length() < 8.0 and (town.evening_seats.get("eve", {}) as Dictionary).values().count("eve_d") == 0, "a fire pick walks to the town fire and holds no inn seat (%s)" % str(go_d))
	dd["pos"] = fire_d
	bar.stock = {"herbal_tea": 10, "fruit_juice": 10, "milk": 10}   # full rows: an inn seat here would take a drink
	var taken_before: int = bar.taken.size()
	var at_fire: Dictionary = town._plan_of(dd)
	check(not bool(at_fire.get("sit", false)) and bool(at_fire.get("at_fire", false)) and at_fire.has("face") and bar.taken.size() == taken_before and int(town.staff["eve_d"]["purse"]) == 20 and int(town.staff["eve_d"].get("out_day", -1)) == d, "at the fire his evening is set; no inn drink, no pay (%s)" % str(at_fire))
	var f13: Vector3 = town.fire_spot({"town": "eve", "slot": 13})
	check(f13.distance_to(fire_d) > 0.5, "fire seats: slot 4 and slot 13 are different spots (second ring)")
	town.free_time = real_free
	t.erase("centre")
	var counts: Array = [0, 0, 0]
	var low: Dictionary = {"id": "x", "traits": {"sociability": 25}}
	var high: Dictionary = {"id": "x", "traits": {"sociability": 75}}
	var low_sum: int = 0
	var high_sum: int = 0

	for k in 200:
		counts[TownEvening.extra_hours(town, low, k)] += 1
		low_sum += TownEvening.extra_hours(town, low, k)
		high_sum += TownEvening.extra_hours(town, high, k)

	check(high_sum > low_sum and counts[0] > counts[2] and TownEvening.extra_hours(town, low, 7) == TownEvening.extra_hours(town, low, 7), "the sociable stay longer; the roll is fixed for a day (low %d, high %d, %s)" % [low_sum, high_sum, str(counts)])
	clock = day0 + 23.5 * 3600.0
	var bed_b: Dictionary = town._plan_of(b)
	check(not bool(bed_b.get("sit", false)) and (town.evening_seats.get("eve", {}) as Dictionary).values().count("eve_b") == 0, "past the window everyone goes home to bed and the seat is free (%s)" % str(bed_b))
	t["staff"] = ["eve_k", "eve_a", "eve_b", "eve_c"]
	town.evening_seats = {"eve": {}}

	for i in (town.cfg["inn_staff"]["tables"] as Array).size() * 4:
		town.evening_seats["eve"][i] = "someone_%d" % i

	town.staff["eve_b"].erase("out_day")
	clock = day0 + 18.5 * 3600.0
	var full: Dictionary = town._plan_of({"id": "eve_b", "pos": door})
	check(not bool(full.get("sit", false)) and town.evening_seats["eve"].values().count("eve_b") == 0, "every seat held: home, no seat taken (%s)" % str(full))


# The far-front camp (mine standards v1.4: camp mines travel only before and after the work week; Lane A #2768: the walk took the shift).
func _test_front_camp() -> void:
	var town = _make()[0]
	var t: Dictionary = {"id": "fc", "name": "Front", "x": 0.0, "z": 0.0, "staff": ["fc_w"], "jobs": [], "log": [], "funds_copper": 100, "works": [], "founded_s": 0.0,
		"centre": {"stone": [0.0, 0.0], "dir": 0.0, "half_m": 20.0}, "hall": null}
	town.towns = [t]
	town.staff = {"fc_w": {"id": "fc_w", "town": "fc", "role": "worker", "slot": 0, "paid_day": 1000}}
	var road: Dictionary = {"id": "fc_r", "kind": "road", "a": [400.0, 0.0], "b": [420.0, 0.0], "n": 20, "i": 0, "state": "working", "workers": ["fc_w"], "prio": 390, "after": []}
	t["jobs"].append(road)
	clock = 100.0 * DAY + 18.5 * 3600.0   # day 100 (a work day: 100 % 7 = 2), after the shift
	town._stop_orders(t)
	var rec: Dictionary = town.staff["fc_w"]
	var far: Dictionary = town._plan_of({"id": "fc_w", "pos": Vector3(0.0, 10.0, 0.0)})
	var camp_at: Vector3 = Vector3(float(rec.get("camp_at", [0.0, 0.0])[0]), 10.0, float(rec.get("camp_at", [0.0, 0.0])[1]))
	check(rec.has("camp_at") and camp_at.x > 390.0 and far.has("goal") and Vector2(far["goal"].x, far["goal"].z).distance_to(Vector2(camp_at.x, camp_at.z)) < 10.0,
		"a front 400 m out: at the shift end he keeps a camp by it and walks there, not home (%s, %s)" % [str(rec.get("camp_at", [])), str(far)])
	var spot: Vector3 = far.get("goal", Vector3.ZERO)
	clock = 100.0 * DAY + 23.0 * 3600.0
	var night: Dictionary = town._plan_of({"id": "fc_w", "pos": spot})
	clock = 101.0 * DAY + 6.5 * 3600.0
	var breakfast: Dictionary = town._plan_of({"id": "fc_w", "pos": spot})
	check(bool(night.get("sleep", false)) and breakfast.has("face") and not breakfast.has("goal"), "the night and breakfast at the camp (%s / %s)" % [str(night), str(breakfast)])
	clock = 102.0 * DAY + 23.0 * 3600.0   # day 102: tomorrow is a day off (103 % 7 = 5)
	var home: Dictionary = town._plan_of({"id": "fc_w", "pos": spot})
	check(not rec.has("camp_at") and not bool(home.get("sleep", false)), "the last evening of the week: the camp is left, he goes home (%s)" % str(home))
	road["workers"] = ["fc_w"]
	road["state"] = "working"
	road["a"] = [100.0, 0.0]
	road["b"] = [120.0, 0.0]
	rec["camp_at"] = [400.0, 0.0]
	town._stop_orders(t)
	check(not rec.has("camp_at"), "a front near the town: no camp")
	var ftools: Dictionary = {"id": "fc_tools", "kind": "tools", "state": "open", "workers": [], "after": [], "prio": -10, "picks_made": 0}
	t["jobs"].push_front(ftools)
	clock = 101.0 * DAY + 7.0 * 3600.0
	var near_pick: Dictionary = town._take_order(rec)
	ftools["workers"] = []
	ftools["state"] = "open"
	rec["camp_at"] = [400.0, 0.0]
	var camp_pick: Dictionary = town._take_order(rec)
	check(str(near_pick.get("id", "")) == "fc_tools" and str(camp_pick.get("id", "")) != "fc_tools" and not (ftools["workers"] as Array).has("fc_w"),
		"the morning tools order: a town hand takes it, a far-front camp hand does not walk to the fire (G1: about 2 h a day) (%s, %s)" % [str(near_pick.get("id", "")), str(camp_pick.get("id", ""))])
	ftools["state"] = "done"
	var ffar: Dictionary = {"id": "fc_mountain_61", "kind": "road", "a": [400.0, 0.0], "b": [420.0, 0.0], "n": 20, "i": 5, "state": "working", "workers": ["fc_x"], "prio": 990, "after": []}
	t["jobs"].append(ffar)

	for j in t["jobs"]:
		(j["workers"] as Array).erase("fc_w")

	road["state"] = "open"
	rec.erase("camp_at")
	var town_pick: Dictionary = town._take_order(rec)
	(road["workers"] as Array).erase("fc_w")
	rec["camp_at"] = [415.0, 0.0]   # fc_r (mid 110) is 305 m off, past front_camp.far_m 300
	var front_pick: Dictionary = town._take_order(rec)
	(ffar["workers"] as Array).erase("fc_w")
	ffar["workers"] = ["fc_x", "fc_y", "fc_z", "fc_v"]
	var full_pick: Dictionary = town._take_order(rec)
	check(str(town_pick.get("id", "")) == "fc_r" and str(front_pick.get("id", "")) == "fc_mountain_61" and str(full_pick.get("id", "")) == "fc_r",
		"the last road piece: a town hand takes the free near order; a camp hand helps the piece by his camp, up to road_camp.piece_hands (Lane A 7631744e: 1-2 hands d6-d11) (%s, %s, %s)" % [str(town_pick.get("id", "")), str(front_pick.get("id", "")), str(full_pick.get("id", ""))])
	(road["workers"] as Array).erase("fc_w")
	ffar["workers"] = ["fc_x"]
	ffar["lanes"] = 2   # a Mountain Rd piece: the stage is "mountain"
	var fmine: Dictionary = {"id": "fc_mine1_0", "kind": "road", "mine_road": true, "a": [405.0, 0.0], "b": [415.0, 0.0], "state": "open", "workers": [], "prio": 990, "after": []}
	t["jobs"].append(fmine)
	var mine_pick: Dictionary = town._take_order(rec)
	(fmine["workers"] as Array).erase("fc_w")
	(ffar["workers"] as Array).erase("fc_w")
	check(town._road_stage(t) == "mountain" and str(mine_pick.get("id", "")) == "fc_mountain_61",
		"a camp hand in the Mountain Rd stage takes no free mine road by his camp (Lane A 656d3011) (%s, %s)" % [town._road_stage(t), str(mine_pick.get("id", ""))])

# The test mine (--dev-town-mine, Lane A #2768 adit run): the nearest find that Pax cannot lay out gives way to the next one.
func _test_dev_mine_next() -> void:
	var town = _make()[0]
	var fi: FakeItems = FakeItems.new()
	town.items = fi
	town.water_depth = func(p: Vector3): return 2.0 if p.x < 20250.0 else 0.0   # the nearer deposit lies by water
	fi.veins = [{"id": 1, "metal": "tin", "kind": "deposit", "x": 20100.0, "z": 5000.0, "a": 6.0, "b": 4.0, "yaw": 0.0, "top": 1.0, "thick": 3.0},
		{"id": 2, "metal": "tin", "kind": "deposit", "x": 20500.0, "z": 5000.0, "a": 6.0, "b": 4.0, "yaw": 0.0, "top": 1.0, "thick": 3.0}]
	var t: Dictionary = {"id": "dm", "name": "Dev Mine", "x": 20000.0, "z": 5000.0, "staff": [], "jobs": [], "log": [], "funds_copper": 500, "works": [],
		"yard": {"x": 19980.0, "z": 5000.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0, "goods": [], "piles": {}}}
	town.towns = [t]
	town._dev_force_mine(t, "pit")
	check(int(t.get("mine", {}).get("find", 0)) == 2 and str(t["finds"][0]["state"]) == "unminable" and t["jobs"].any(func(j): return str(j["kind"]) == "pit"),
		"the nearest deposit is by water: the test mine takes the next one (%s)" % str(t["log"].slice(-3)))


# The town grows with its work (Dave 22 Dec 2026): two pay days with growth.backlog free worker orders, a free bed and the funds: up to growth.hires_a_day more workers.
func _test_staff_growth() -> void:
	var town = _make()[0]
	town.cfg["growth"]["backlog"] = 3
	var t: Dictionary = {"id": "gr", "name": "Grow", "x": 0.0, "z": 0.0, "staff": [], "jobs": [], "log": [], "funds_copper": 100000, "works": [], "founded_unix": 1, "hall": null}
	town.towns = [t]
	town.staff = {}
	town._hire_role(t, "manager")
	town._hire_role(t, "planner")
	town._hire_role(t, "worker")
	town._hire_role(t, "worker")
	town._hire_role(t, "worker")
	var before: int = (t["staff"] as Array).size()
	var hands: Array = (t["staff"] as Array).filter(func(id): return str(town.staff[id].get("role", "")) == "worker")

	for k in 3:   # 3 workers, each on his order; the evening stop empties the holds (gate review #2798)
		(t["jobs"] as Array).append({"id": "gr_b%d" % k, "kind": "build", "prio": 430 + k, "after": [], "state": "claimed", "workers": [hands[k]]})

	town._stop_orders(t)
	town._grow_staff(t)
	town._grow_staff(t)
	check(hands.size() == 3 and (t["staff"] as Array).size() == before, "3 orders for 3 workers, the holds emptied off shift: no backlog, no hire (%d hands)" % hands.size())

	for k in range(3, 10):
		(t["jobs"] as Array).append({"id": "gr_b%d" % k, "kind": "build", "prio": 430 + k, "after": []})

	t.erase("free_orders")
	town._grow_staff(t)
	check((t["staff"] as Array).size() == before, "one pay day with orders beyond the hands: no hire yet")
	town._grow_staff(t)
	var hired: Dictionary = town.staff.get(str((t["staff"] as Array).back()), {})
	check(int(town.cfg["growth"].get("hires_a_day", 1)) == 2 and (t["staff"] as Array).size() == before + 2 and str(hired.get("role", "")) == "worker" and (t["log"] as Array).slice(-6).filter(func(e): return str(e).contains("orders waited for 3 hands") or str(e).contains("orders waited for 4 hands")).size() == 2,
		"the second pay day: Tom hires two more workers, growth.hires_a_day (21-day run 98ef17af: one a day, hands_short 14-18) (%s)" % str(t["log"].back()))
	town._grow_staff(t)
	check((t["staff"] as Array).size() == before + 4, "the next pay day: 10 orders for 5 workers, then 6: two more (%s)" % str(t["log"].back()))
	t["funds_copper"] = 0
	town._grow_staff(t)
	check((t["staff"] as Array).size() == before + 4, "no funds for hire_days of wages: no hire")
	t["funds_copper"] = 100000
	t["works"] = ["inn"]
	var beds: int = (t["staff"] as Array).size() + town._beds_free(t)
	check(beds == 25, "once the inn stands, its plan's 25 beds hold the staff (%d)" % beds)
	town.cfg["camp"]["beds"] = (t["staff"] as Array).size()
	t["works"] = []
	town._grow_staff(t)
	check((t["staff"] as Array).size() == before + 4, "no free bed: no hire")
	town.cfg["camp"]["beds"] = (t["staff"] as Array).size() + 1   # one free bed: one hire though two a day are allowed
	t["jobs"] = []   # no free order at all: only the crews' short hands (BuildOrder.pick_crews)
	t.erase("free_orders")
	t["hands_short"] = int(town.cfg["growth"].get("short_hands", 3))
	town._grow_staff(t)
	check((t["staff"] as Array).size() == before + 4, "crews short of hands one pay day: no hire yet")
	town._grow_staff(t)
	check((t["staff"] as Array).size() == before + 5 and str(t["log"].back()).contains("worker orders waited"),
		"crews short_hands hands short two pay days: Tom hires a worker though no free order shows (Lane A 4a0f89ca: hall lot and handcart no hand d2-d7, funds 3405) (%s)" % str(t["log"].back()))
	t["hands_short"] = int(town.cfg["growth"].get("short_hands", 3)) - 1
	town._grow_staff(t)
	town._grow_staff(t)
	town.cfg["camp"]["beds"] = (t["staff"] as Array).size() + 5
	town._grow_staff(t)
	town._grow_staff(t)
	check((t["staff"] as Array).size() == before + 5, "fewer than short_hands short: no more hires")


# Houses (Dave 20 Dec 2026: once the inn is full, houses by seniority; couples share a home; a town mortgage less a day than an inn night).
func _test_houses() -> void:
	var town = _make()[0]
	var t: Dictionary = {"id": "hs", "name": "Homes", "x": 0.0, "z": 0.0, "staff": [], "jobs": [], "log": [], "funds_copper": 100000, "works": ["inn"], "founded_unix": 1, "hall": null,
		"roads": [{"name": "Sea Lane", "points": [[0.0, 0.0], [0.0, 25.0], [0.0, 50.0], [0.0, 75.0]]}]}
	town.towns = [t]
	town.staff = {}
	town._hire_role(t, "manager")
	town._hire_role(t, "planner")
	var ann: Dictionary = town._hire(t, {"role": "worker", "wage_copper": 20})
	var bea: Dictionary = town._hire(t, {"role": "worker", "wage_copper": 20})
	check(town._sex(town.staff[t["staff"][0]]) == "m" and town._sex(ann) == "f" and (town.cfg["worker_names_women"] as Array).has(str(ann["name"])) and town._sex(bea) == "f",
		"named rows are men; new faces even out men and women (%s, %s)" % [str(ann["name"]), str(bea["name"])])
	t["staff"] = (t["staff"] as Array).slice(0, 3)   # Tom, Pax, Ann (Bea comes later)
	var tom: String = str(t["staff"][0])
	var pax: String = str(t["staff"][1])
	town.staff[tom]["hired_s"] = 1.0
	town.staff[pax]["hired_s"] = 2.0
	ann["hired_s"] = 3.0
	bea["hired_s"] = 4.0
	t["couples"] = {"c_tom_ann": {"ids": [tom, str(ann["id"])], "wed_day": 0, "wants": 0}}   # NPC families H2: a house is for one single or one couple
	town._houses_step(t, false)
	check(not t.has("homes"), "the inn has free beds: no house")
	town.cfg["houses"]["start_free"] = 30
	t.erase("house_check_h")
	town._houses_step(t, false)
	check(t.get("homes", {}).has("house_1") and t["homes"]["house_1"]["ids"] == [tom, str(ann["id"])] and str(t["house_1"]["state"]) == "site" and int(t["homes"]["house_1"]["owed"]) == 600
		and str(t["log"].back()).contains("next house"), "the inn is full: the most senior couple gets the first house (%s)" % str(t.get("homes", {})))
	t["house_1"]["state"] = "build"   # laid and placed before the town's first F2 day
	town.family.homes_fill(t)
	check(str(t["homes"]["house_1"]["plan"]) == "family", "a house made now is a family house, even when placed before the town's first F2 day (#3030 review)")
	t["house_1"]["state"] = "site"
	var mids: Array = []
	var yaws: Array = []
	town._house_spots(t, town.cfg["houses"], Vector2.ZERO, mids, yaws)
	var road_at: Vector2 = Vector2(0.0, 50.0)
	var front: Vector3 = Vector3(0.0, 0.0, 1.0).rotated(Vector3.UP, deg_to_rad(float(yaws[0]))) if not yaws.is_empty() else Vector3.ZERO
	check(mids.size() == 8 and is_equal_approx((mids[0] as Vector2).distance_to(road_at), 10.0) and Vector2(front.x, front.z).dot(road_at - (mids[0] as Vector2)) > 0.0,
		"house lots beside the main road 30 m out and more, the nearest first, the front to the road (%s, %s)" % [str(mids.slice(0, 2)), str(yaws.slice(0, 2))])
	var beds_before: int = town._beds_free(t)
	t["house_1"] = {"state": "built", "anchor": [100.0, 10.0, 200.0], "yaw": 0.0}
	var tom_bed: Array = town._home_bed(t, town.staff[tom], "house_1")
	var ann_bed: Array = town._home_bed(t, ann, "house_1")
	var far: Dictionary = town._night(t, town.staff[tom], {"pos": Vector3(60.0, 10.0, 260.0)})
	check(town._home_of(t, tom) == "house_1" and town._beds_free(t) == beds_before + 2 and int(tom_bed[1]) == 1 and (tom_bed[0] as Vector3).is_equal_approx(Vector3(99.2, 14.42, 201.3))
		and (ann_bed[0] as Vector3).is_equal_approx(Vector3(100.6, 14.42, 201.3)) and far.has("goal") and (far["goal"] as Vector3).distance_to(town._spot_in(t, "house_1", [0.0, -5.5])) < 0.01,
		"the house stands: they sleep in its two beds upstairs; at night he walks to its stairs; two inn beds come free (%s / %s)" % [str(tom_bed), str(far)])
	var inn_was: Variant = t.get("inn")
	t["inn"] = {"state": "built", "anchor": [0.0, 10.0, 0.0], "yaw": 0.0}   # NPC scale A2: the inn bed turn skips staff with a house
	var inn_beds: Array = town._plan_beds(str(town.cfg.get("works", {}).get("inn", {}).get("plan", "")))
	var pax_bed: Array = town._inn_bed(t, town.staff[pax])
	check(not inn_beds.is_empty() and pax_bed == town._bed_at(t, "inn", inn_beds[0]), "Pax (after Tom, who has a house) takes the first inn bed (%s)" % str(pax_bed))

	if inn_was == null:
		t.erase("inn")
	else:
		t["inn"] = inn_was

	var funds: int = int(t["funds_copper"])
	var purse: int = int(ann.get("purse", 0))
	town._pay_inn(t, ann)
	check(int(t["funds_copper"]) == funds + 3 and int(t["homes"]["house_1"]["owed"]) == 597 and int(ann.get("purse", 0)) == purse - 3, "at home she pays the mortgage, 3 copper a day, not the inn's 5")
	var tom_purse0: int = int(town.staff[tom].get("purse", 0))
	town.staff[tom]["purse"] = -1000
	ann["purse"] = -1000   # deep in debt: the household is in relief (NPC families F2)
	funds = int(t["funds_copper"])
	town._pay_inn(t, ann)
	check(town.family.relief(t, "house_1") and int(t["homes"]["house_1"]["owed"]) == 597 and int(t["funds_copper"]) == funds, "in relief the mortgage pauses: nothing owed is paid (#3030 review)")
	town.staff[tom]["purse"] = tom_purse0
	ann["purse"] = purse - 3
	# NPC families F2c: an old house whose couple wants children gets the family plan's child beds as an order; when it stands, 4 beds.
	t["homes"]["house_1"]["plan"] = "old"
	t["couples"]["c_tom_ann"]["wants"] = 2
	town.staff[tom]["sex"] = "m"
	ann["sex"] = "f"
	check(town.family.house_beds(t, "house_1") == 2 and town.family.extra_pieces().size() == 2, "an old house has 2 beds; the family plan adds 2")
	var items0 = town.items
	var no_items: FakeItems = FakeItems.new()
	no_items.piece_refuse = 99
	town.items = no_items
	town.family.child_beds_step(t, 10)
	check(not t["homes"]["house_1"].has("beds_order") and int(t["homes"]["house_1"].get("beds_retry", 0)) == 17, "refused beds: the house waits 7 days (%s)" % str(t["homes"]["house_1"]))
	t["homes"]["house_1"].erase("beds_retry")
	var bed_items: FakeItems = FakeItems.new()
	bed_items.piece_refuse = 0
	town.items = bed_items
	town.family.child_beds_step(t, 10)
	check(bed_items.piece_calls.size() == 2 and (bed_items.piece_calls[0][1] as Vector3).is_equal_approx(Vector3(102.0, 14.42, 199.0)), "the beds go in the house's frame (%s)" % str(bed_items.piece_calls))
	var beds_job: Array = (t["jobs"] as Array).filter(func(j): return str(j["id"]) == "hs_beds_house_1_build")
	check(str(t["homes"]["house_1"].get("beds_order", "")) == "beds_house_1" and str(t.get("beds_house_1", {}).get("state", "")) == "build" and beds_job.size() == 1,
		"Pax lays the child beds as a build order (%s)" % str(t["log"].back()))
	town.family.child_beds_step(t, 10)
	check((t["jobs"] as Array).filter(func(j): return str(j["id"]).contains("beds_house")).size() == 1, "one order at a time")
	check(int(beds_job[0]["prio"]) == int(town.cfg["houses"]["works"]["prio"]) + 1 if not beds_job.is_empty() else false, "the order comes after new houses")
	t["beds_house_1"]["state"] = "built"
	beds_job[0]["state"] = "done"   # the build order is done when its building stands (_build_step); a not-done order keeps the key (_beds_owed)
	t["works"].append("beds_house_1")
	town.family.child_beds_step(t, 11)
	check(str(t["homes"]["house_1"]["plan"]) == "family" and not t.has("beds_house_1") and not (t["works"] as Array).has("beds_house_1") and town.family.house_beds(t, "house_1") == 4,
		"the beds stand: a family house of 4 beds, the order gone from the works")
	check((town._home_bed(t, ann, "house_1")[0] as Vector3).is_equal_approx(Vector3(100.6, 14.42, 201.3)), "the adults keep their beds")
	t["jobs"] = (t["jobs"] as Array).filter(func(j): return not str(j["id"]).contains("beds_house"))
	t["couples"]["c_tom_ann"]["wants"] = 0
	town.items = items0
	t.erase("house_check_h")
	town._houses_step(t, false)
	check(t["homes"].has("house_2") and t["homes"]["house_2"]["ids"] == [pax], "the next most senior gets the next house, alone (%s)" % str(t["homes"]))
	t["house_2"] = {"state": "built", "anchor": [140.0, 10.0, 200.0], "yaw": 0.0}
	t["staff"].append(str(bea["id"]))
	t.erase("house_check_h")
	town._houses_step(t, false)
	check(t["homes"]["house_2"]["ids"] == [pax] and t["homes"].get("house_3", {}).get("ids", []) == [str(bea["id"])] and town._home_of(t, str(bea["id"])) == "",
		"NPC families H2: no stranger joins a single owner; Bea, single, gets the next house (%s)" % str(t["homes"]))
	t["homes"].erase("house_3")
	t.erase("house_3")
	# Gate review #2807: a salaried owner pays; the yard is no house lot.
	var tom_purse: int = int(town.staff[tom].get("purse", 0))
	town._pay_inn(t, town.staff[tom])
	check(int(town.staff[tom].get("purse", 0)) == tom_purse - 3 and int(t["homes"]["house_1"]["owed"]) == 594, "Tom, on a wage, pays his mortgage too")
	t["homes"]["house_2"]["ids"] = [pax]
	var cal: Dictionary = town._hire(t, {"role": "worker", "wage_copper": 20, "name": "Cal"})
	cal["sex"] = "m"
	cal["hired_s"] = 3.5
	town.cfg["expand"]["stages"][0]["houses"] = 2   # growth past the hamlet: the stage's house limit
	t.erase("house_check_h")
	town._houses_step(t, false)
	check(t["homes"]["house_2"]["ids"] == [pax] and not t["homes"].has("house_3"), "at the house limit no one joins Pax: a house is for one single or one couple (%s)" % str(t["homes"]))
	t["yard"] = {"x": 0.0, "z": 50.0, "dir": 0.0, "half_l": 25.0, "half_w": 25.0}
	check(town._lot_taken(t, "house_3", {"x": 10.0, "z": 50.0, "dir": 0.0, "half_l": 5.0, "half_w": 5.0}) and not town._lot_taken(t, "house_3", {"x": 10.0, "z": 150.0, "dir": 0.0, "half_l": 5.0, "half_w": 5.0}),
		"a roadside house lot on the yard is refused; one clear of it is not")
	var lot_at: Callable = func(x: float, z: float) -> Dictionary: return {"x": x, "z": z, "dir": 0.0, "half_l": 5.0, "half_w": 5.0}
	t["drops"] = [{"x": 10.0, "z": 150.0, "r": 10.0}]
	check(town._lot_taken(t, "house_3", lot_at.call(10.0, 150.0)) and town._lot_taken(t, "house_3", lot_at.call(23.0, 150.0)) and not town._lot_taken(t, "house_3", lot_at.call(30.0, 150.0)),
		"a roadside house lot on a drop-off site (or within its r) is refused; one clear of it is not")
	check(not town._lot_taken(t, "inn", lot_at.call(10.0, 150.0)), "the yard, drop-off and wet checks are for houses only")
	t.erase("drops")
	town.water_depth = func(pos): return 0.5 if pos.x > 300.0 else 0.0
	check(town._lot_taken(t, "house_3", lot_at.call(320.0, 150.0)) and town._lot_taken(t, "house_3", lot_at.call(297.0, 150.0)) and not town._lot_taken(t, "house_3", lot_at.call(290.0, 150.0)),
		"a roadside house lot on wet ground (its middle or one corner) is refused; a dry one is not")
	town.water_depth = Callable()
	t["lots"] = [{"mid": [60.0, 60.0], "yaw": 90, "use": "house", "state": "free", "rect": {"x": 60.0, "z": 60.0, "dir": 0.0, "half_l": 6.0, "half_w": 6.0}}]
	var hm: Array = []
	var hy: Array = []
	town.growth.house_spots(t, hm, hy)
	check(town.growth.take_lot(t, {"x": 60.0, "z": 60.0}, "house_3") and str(t["lots"][0]["state"]) == "taken" and hm.size() == 1, "a street lot is a house spot, and the house takes it")
	t["lots"].append({"mid": [80.0, 60.0], "yaw": 90, "use": "house", "state": "free", "rect": {"x": 80.0, "z": 60.0, "dir": 0.0, "half_l": 6.0, "half_w": 6.0}})
	town.growth.take_lot(t, {"x": 80.0, "z": 60.0}, "house_3")
	var held: String = str(t["lots"][0]["state"]) + "/" + str(t["lots"][1]["state"])
	town.growth.free_lot(t, "house_3")
	check(held == "free/taken" and str(t["lots"][1]["state"]) == "free" and not t["lots"][1].has("owner"),
		"a house holds one street lot: its next spot frees the old lot, and a dropped spot frees its lot (%s)" % held)


# The smithy shop by the warehouse (Dave 22 Dec 2026; Town_Trades_Design.md section 5): spots beside the warehouse's road, nearest its door
# first. Dave 26 Dec 2026: the Primitive smithy itself goes in the yard by day 2 and waits for no lot.
func _test_trade_quarter() -> void:
	var town = _make()[0]
	var wc: Dictionary = town.cfg["works"]["smithy_shop"]
	var t: Dictionary = {"id": "tq", "roads": [{"name": "Sea Lane", "points": [[0.0, 0.0], [0.0, 25.0], [0.0, 50.0], [0.0, 75.0], [0.0, 100.0], [0.0, 125.0]]}],
		"warehouse": {"state": "build", "yaw": 270}, "jobs": [{"id": "tq_warehouse_lot0", "kind": "lot", "rect": {"x": 17.0, "z": 60.0, "dir": PI / 2.0, "half_l": 8.0, "half_w": 12.0}}]}
	var mids: Array = []
	var yaws: Array = []
	town._near_spots(t, wc, mids, yaws)
	var door: Vector2 = Vector2(5.0, 60.0)
	var first: Vector2 = mids[0] if not mids.is_empty() else Vector2.INF
	check(mids.size() == yaws.size() and mids.size() == 40 and first.distance_to(door) <= 60.0 and absf(first.x) >= 6.0, "spots on both sides of the warehouse road, the first within 60 m of its door and 6 m or more off the road (%s)" % str(first))
	var face: Vector3 = Vector3.BACK.rotated(Vector3.UP, deg_to_rad(float(yaws[0]))) if not yaws.is_empty() else Vector3.ZERO
	check(signf(face.x) == -signf(first.x), "the lot's front faces the road (yaw %s)" % str(yaws[0] if not yaws.is_empty() else -1))
	check(mids.slice(0, 4).all(func(m): return (m as Vector2).distance_to(door) <= (mids[4] as Vector2).distance_to(door) + 0.01), "the nearest the door first")
	t["jobs"].append({"id": "tq_warehouse_lot1", "kind": "lot", "rect": {"x": -17.0, "z": 60.0, "dir": PI / 2.0, "half_l": 8.0, "half_w": 12.0}})
	check(is_equal_approx(float(town._lot_rect(t, "warehouse").get("x", 0.0)), -17.0), "a second try's lot: the newest lot counts, not the stale first one (Lane F #2812)")
	t["jobs"] = []
	check(not town._near_lot_ready(t, "smithy_shop") and town._near_lot_ready(t, "blacksmith"), "no warehouse lot yet: the smithy shop waits for it; the yard smithy does not (Dave 26 Dec 2026)")
	t["warehouse"]["retry_day"] = 999999
	check(town._near_lot_ready(t, "smithy_shop"), "the warehouse found no spot: the smithy shop goes round the centre as before")



	# The trade shops (Dave 22 Dec 2026: each trade gets a shop; Town_Trades_Design.md T1): the trade rows in prio order, the Shop (rustic)
	# plans 8 x 15 m (type B: a 3 m strip, past a foundation's 2.5 m snap) and 8 x 20 m (type C), their lot edge 6 m off the warehouse road.
	check(town._trade_works() == ["gatherer_shop", "hunter_shop", "butcher_shop", "baker_shop", "tanner_shop"], "the trade shops in prio order (%s)" % str(town._trade_works()))
	t["gatherer_shop"] = {"state": "site"}
	var held: bool = town._shop_may_follow(t, "gatherer_shop")
	t["gatherer_shop"] = {"state": "site", "retry_day": 999999}
	check(not held and town._shop_may_follow(t, "gatherer_shop") and not town._shop_may_follow(t, "hunter_shop"),
		"a shop still looking for a spot holds the next; one that found no spot (retry day) does not (Lane A #2830)")
	t.erase("gatherer_shop")

	for row in [["gatherer_shop", 15.0], ["baker_shop", 20.0]]:
		var sc: Dictionary = town.cfg["works"][row[0]]
		var pcs: Array = town._plan_pieces(str(sc["plan"]))
		var dz: Array = pcs.map(func(p): return float(p["dz"]))
		var dx: Array = pcs.map(func(p): return float(p["dx"]))
		check(pcs.size() == 110 and is_equal_approx(dz.max() - dz.min(), row[1]) and is_equal_approx(dx.max() - dx.min(), 8.0), "%s: the Shop (rustic) plan, 110 pieces, 8 x %d m (%d pieces)" % [row[0], int(row[1]), pcs.size()])
		var s_mids: Array = []
		var s_yaws: Array = []
		t["jobs"] = [{"id": "tq_warehouse_lot0", "kind": "lot", "rect": {"x": 17.0, "z": 60.0, "dir": PI / 2.0, "half_l": 8.0, "half_w": 12.0}}]
		t["warehouse"].erase("retry_day")
		town._near_spots(t, sc, s_mids, s_yaws)
		var edge: float = absf((s_mids[0] as Vector2).x) - float(row[1]) * 0.5 - float(town.cfg.get("lot_margin_m", 2.0)) if not s_mids.is_empty() else -1.0
		check(is_equal_approx(edge, 6.0) and town._near_lot_ready(t, row[0]), "%s: its lot edge 6 m off the warehouse road (%.2f)" % [row[0], edge])

	# A slant warehouse road (Lane A town run 22 Dec 2026: every gatherer's shop spot failed with "its lot reaches the road"): the lot keeps its
	# quarter turn, and its nearest corner stays near_edge_m off the road's centre line.
	for slant in [0.0, 20.0, 45.0, 70.0]:
		var dir: Vector2 = Vector2.from_angle(deg_to_rad(90.0 + slant))
		var pts: Array = []
		for k in 6:
			pts.append([dir.x * 25.0 * k, dir.y * 25.0 * k])
		var wh: Vector2 = dir * 60.0 + dir.orthogonal() * 17.0
		var st: Dictionary = {"id": "sl", "roads": [{"name": "Sea Lane", "points": pts}], "warehouse": {"state": "build", "yaw": 270},
			"centre": {"stone": [-200.0, -200.0], "dir": 0.0, "half_m": 10.0}, "lots": [],
			"jobs": [{"id": "sl_road", "kind": "road", "a": pts[0], "b": pts[5]}, {"id": "sl_warehouse_lot0", "kind": "lot", "rect": {"x": wh.x, "z": wh.y, "dir": dir.angle(), "half_l": 8.0, "half_w": 12.0}}]}
		var spot: Dictionary = town._plan_spot(st, "gatherer_shop", 0)
		var tries: int = 0
		while bool(spot.get("taken", false)) and tries < 40:   # the spots by the warehouse's own lot are taken: the next one
			tries += 1
			spot = town._plan_spot(st, "gatherer_shop", tries)
		var corner: float = INF
		if spot.has("rect"):
			var r: Dictionary = spot["rect"]
			var l: Vector2 = Vector2.from_angle(float(r["dir"])) * float(r["half_l"])
			var w: Vector2 = Vector2.from_angle(float(r["dir"])).orthogonal() * float(r["half_w"])
			for p in [l + w, l - w, -l + w, -l - w]:
				var at: Vector2 = Vector2(float(r["x"]), float(r["z"])) + p
				corner = minf(corner, Geometry2D.get_closest_point_to_segment(at, Vector2(pts[0][0], pts[0][1]), Vector2(pts[5][0], pts[5][1])).distance_to(at))
		check(not spot.is_empty() and not bool(spot.get("taken", false)) and absf(corner - 6.0) < 0.05, "a road %d degrees off the square's lines: the gatherer's shop finds a spot (try %d), its nearest lot corner 6 m off the road (%.2f m; %s)" % [int(slant), tries, corner, str(spot.get("why", ""))])


# Town growth (town_growth.gd; Dave 22 Dec 2026, R-NPC-TOWN-GROWTH): Pax lays a side street with house lots once the inn stands, off Sea
# Lane only (not the logging road), on the quarter lines; the lots never overlap; a street never holds the land orders; Tom moves the town
# up a stage when it has the residents, buildings, works, funds and guards, and the circle grows.
func _test_growth() -> void:
	var town = _make()[0]
	town.items = FakeItems.new()
	var g = town.growth
	var road_jobs: Array = []
	var pts: Array = []

	for k in 9:
		pts.append([20.0 + 25.0 * k, 0.0])

	for k in 8:
		road_jobs.append({"id": "gr_sea_%d" % (k + 1), "kind": "road", "a": pts[k], "b": pts[k + 1], "state": "done", "prio": 100})
		road_jobs.append({"id": "gr_mountain_%d" % (k + 1), "kind": "road", "a": [-pts[k][0], 0.0], "b": [-pts[k + 1][0], 0.0], "state": "done", "prio": 300})

	var t: Dictionary = {"id": "gr", "name": "Growtown", "x": 0.0, "z": 0.0, "reserve_m": 1500.0, "radius_m": 200.0, "funds_copper": 5000, "log": [], "jobs": road_jobs, "staff": [],
		"centre": {"stone": [0.0, 0.0], "half_m": 20.0, "dir": PI, "layout": "square", "well": [8.0, 0.0], "hall_site": [-34.0, 0.0]}, "places": {"mountain": [-900.0, 0.0, 900.0], "sea": [900.0, 0.0, 900.0]},
		"roads": [{"name": "Sea Lane", "to": "sea", "heading": 0.0, "points": pts}, {"name": "Mountain Rd", "to": "mountain", "heading": PI, "points": pts.map(func(q): return [-float(q[0]), 0.0])}],
		"inn": {"state": "build"}, "warehouse": {"state": "site", "retry_day": 999}, "hall": [0.0, 0.0]}
	town.towns = [t]
	g.plan_streets(t)
	check(not t.has("lots"), "no street before the inn stands")
	t["inn"]["state"] = "built"
	for z in [-40.0, 40.0]:   # roadside houses across both streets at the first mouth (x 60)
		t["jobs"].append({"id": "gr_house_%d_lot0" % int(z), "kind": "lot", "state": "done", "prio": 465, "rect": {"x": 60.0, "z": z, "dir": 0.0, "half_l": 1.0, "half_w": 6.0}})   # thin: only the street line meets it, not the street lots

	t["jobs"].append({"id": "gr_clear", "kind": "clear", "state": "done", "prio": 5, "rect": {"x": 0.0, "z": 0.0, "dir": 0.0, "half_l": 40.0, "half_w": 40.0}})   # the centre's clearing is no lot
	check(not g._on_lot(t, Vector2.ZERO) and g._on_lot(t, Vector2(60.0, 40.0)), "the centre's clearing holds no street; a house lot does")
	g.plan_streets(t)
	g.plan_streets(t)
	check(not t.has("lots") and int(t.get("street_i", 0)) == 2, "a street never runs across a roadside house's lot")
	t["jobs"] = (t["jobs"] as Array).filter(func(j): return not str(j.get("kind", "")) in ["lot", "clear"])
	g.plan_streets(t)
	var lots: Array = t.get("lots", [])
	var street: Dictionary = (t["jobs"] as Array).back()
	check(lots.size() == 6 and str(street["kind"]) == "path" and bool(street.get("street", false)) and int(street["prio"]) == 468, "the inn stands: one street with 6 house lots (%d lots, %s)" % [lots.size(), str(street)])
	check(is_zero_approx(float(street["a"][1])) and is_equal_approx(float(street["a"][0]), float(street["b"][0])) and absf(float(street["b"][1])) > 50.0, "the street leaves Sea Lane on a quarter line (%s)" % str(street))
	check(float(street["a"][0]) > 0.0, "not off the logging road")
	check(town._roads_done(t), "an open street does not hold the land orders (roads first)")
	g.plan_streets(t)
	check((t["lots"] as Array).size() == 6, "6 free lots: no second street")

	for k in 5:
		check(g.take_lot(t, {"x": lots[k]["mid"][0], "z": lots[k]["mid"][1]}, "house_%d" % (k + 1)), "lot %d taken" % k)

	check(not g.take_lot(t, {"x": lots[0]["mid"][0], "z": lots[0]["mid"][1]}, "house_9") and not g.take_lot(t, {"x": 500.0, "z": 500.0}, "house_9"), "a taken lot or a roadside spot is not given")

	for n in 4:
		g.plan_streets(t)

	lots = t["lots"]
	var overlap: int = 0

	for i in lots.size():
		for j in range(i + 1, lots.size()):
			if town._lot_box(lots[i]["rect"]).intersects(town._lot_box(lots[j]["rect"])):
				overlap += 1

	check(int(t.get("streets_n", 0)) == 2 and lots.size() == 12 and overlap == 0, "one free lot left: a second street, no lot overlaps (%d streets, %d lots, %d overlaps)" % [int(t.get("streets_n", 0)), lots.size(), overlap])
	var mids: Array = []
	var yaws: Array = []
	g.house_spots(t, mids, yaws)
	check(mids.size() == 12 and (mids[0] as Vector2).is_equal_approx(Vector2(float(lots[0]["mid"][0]), float(lots[0]["mid"][1]))) and int(t.get("house_try", -1)) == 0, "house spots: all 12 street lots in the order laid, the next house looks from the first")
	var free: Dictionary = g.free_lots(t)[0]
	var house: Dictionary = {"x": free["mid"][0], "z": free["mid"][1], "dir": 0.0, "half_l": 6.0, "half_w": 6.0}
	check(not town._lot_taken(t, "house_6", house), "a house on its own street lot is not refused")
	var smithy: Dictionary = {"x": free["mid"][0], "z": free["mid"][1], "dir": 0.0, "half_l": 15.0, "half_w": 15.0}
	check(town._lot_taken(t, "blacksmith", smithy), "a big building over street lots is refused")
	check(g.built_up(t, Vector2(float(free["mid"][0]), float(free["mid"][1]))) and not g.built_up(t, Vector2(100.0, 150.0)), "no tree is planted on a lot")

	for k in 10:
		town.staff["gr_s%d" % k] = {"id": "gr_s%d" % k, "town": "gr", "role": ["guard", "guard", "sawyer", "carter", "smith"][k] if k < 5 else "worker", "wage_copper": 20}
		t["staff"].append("gr_s%d" % k)

	t["works"] = ["town_hall", "inn", "pavilion", "sawmill", "wagon", "blacksmith", "smelter", "kiln", "warehouse", "house_1"]
	check(not g.day(t) and str(t["stage_short"]).contains("10 buildings (9)"), "9 buildings (the wagon is not one): still a settlement (%s)" % str(t["stage_short"]))
	t["works"].append("house_2")
	t["funds_copper"] = 100
	check(not g.day(t) and str(t["stage_short"]).contains("days of wages"), "funds short: no stage (%s)" % str(t["stage_short"]))
	t["funds_copper"] = 5000
	check(g.day(t) and g.stage_name(t) == "hamlet" and is_equal_approx(float(t["radius_m"]), 300.0) and str(t["log"].back()[2]).contains("now a hamlet"), "a hamlet: the circle grows to 300 m (%s; %s)" % [str(t.get("stage_short", "")), str(t["log"].back())])
	check(not g.day(t) and str(t["stage_short"]).contains("100 residents") and town.admin_act("admin", Vector3(5.0, 0.0, 5.0)).contains("Stage hamlet (village needs 100 residents"), "the report names the stage and what the next one needs")
	# Growth past the hamlet (TOWN_GROWTH_PAST_HAMLET_PLAN.md): families count; the house limit by stage; the settler hire.
	t["people"] = {"gr_p1": {"id": "gr_p1"}, "gr_p2": {"id": "gr_p2"}}
	check(g.residents(t) == 12 and g.short_of(t).contains("100 residents (12: 10 staff, 2 family)"), "the town's people count as residents (%s)" % g.short_of(t))
	check(g.houses_max(t) == 25 and g.houses_max({"stage": 0}) == 12, "25 houses at the hamlet, 12 at the settlement")
	check(town.cfg["works"].has("house_25") and not town.cfg["works"].has("house_26"), "works rows for every house a stage allows (house_25)")
	t["founded_unix"] = 7
	t["hall"] = {"x": 0.0, "z": 0.0}   # the fixture's hall as the town keeps it (set_hall)
	town.staff["gr_pax"] = {"id": "gr_pax", "town": "gr", "name": "Pax", "role": "planner", "wage_copper": 23}
	t["staff"].append("gr_pax")
	var staff_n: int = (t["staff"] as Array).size()
	town._grow_staff(t)
	check((t["staff"] as Array).size() == staff_n, "a free bed on the first pay day only: no settler yet")
	town._grow_staff(t)
	check((t["staff"] as Array).size() == staff_n + 1 and not t.has("settler_wait") and str(t["log"].back()[2]).contains("a free bed"), "a free bed on two pay days: Tom hires a settler (%s)" % str(t["log"].back()))
	town._grow_staff(t)
	check((t["staff"] as Array).size() == staff_n + 1, "the next pay day: no second settler (the wait starts again)")
	t["funds_copper"] = 0
	town._grow_staff(t)
	town._grow_staff(t)
	check((t["staff"] as Array).size() == staff_n + 1, "no funds: no settler")
	var works_was: Array = (t.get("works", []) as Array).duplicate()
	var camp_was: Dictionary = (town.cfg.get("camp", {}) as Dictionary).duplicate(true)
	t["works"] = works_was.filter(func(w): return str(w) != "inn")   # the camp's beds, none free
	town.cfg["camp"] = camp_was.duplicate(true)
	town.cfg["camp"]["beds"] = 0
	t["settler_wait"] = 1
	town._grow_staff(t)
	check(not t.has("settler_wait"), "no free bed on a pay day: the settler wait starts again")
	t["works"] = works_was
	town.cfg["camp"] = camp_was


# The temple keeper's talk calls (ServerItems key_of, take_coins, give_to, add_rep), with a purse of `coins` copper.
class TempleItems extends InnItems:
	var given: Array = []
	var rep: int = 0

	func key_of(peer: int) -> String:
		return "char_%d" % peer

	func give_to(_peer: int, id: String, count: int) -> void:
		given.append([id, count])

	func add_rep(_peer: int, _npc_id: String, points: int) -> void:
		rep += points

	var temple_rep: int = 0

	func add_group_rep(_peer: int, _key: String, points: int) -> void:
		temple_rep += points   # the temple's standing (R-SOCIAL-REPUTATION): once a game day

	# The bowl (food plan F1): the larder's camp piles (pile id -> count) and the player's stomach.
	var piles: Dictionary = {}
	var vitals: Dictionary = {"fed": 500.0}
	@warning_ignore("unused_private_class_variable")
	var _vitals_cfg: Dictionary = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()   # read by TownFood (the stomach cap)
	@warning_ignore("unused_private_class_variable")
	var _dirty: bool = false   # set by TownFood.feed_peer

	func crew_pile_count(pile_id: int, _town_id: String) -> int:
		return int(piles.get(pile_id, 0))

	func crew_pile_take(pile_id: int, _town_id: String, most: int) -> Array:
		var n: int = mini(int(piles.get(pile_id, 0)), most)
		piles[pile_id] = int(piles.get(pile_id, 0)) - n
		return [1, n]

	func vitals_of(_peer: int) -> Dictionary:
		return vitals

	func _sync_vitals(_peer: int, _force: bool) -> void:
		pass


# The town temple (TODO G6, DESIGN_IDEAS.md 8.11): laid only from the hamlet stage, its lot after the trades; its keeper is hired once it
# stands and stands behind the altar; a free bowl once a day off the larder (food plan F1); gifts go to the town funds and add reputation with her.
func _test_temple() -> void:
	var town = _make()[0]
	var fake := TempleItems.new()
	town.items = fake
	var tp = town.temple
	var wc: Dictionary = town.cfg["works"]["temple"]
	check(town._plan_pieces(str(wc["plan"])).size() > 50, "the temple plan loads (%d pieces)" % town._plan_pieces(str(wc["plan"])).size())
	var last_works: int = 0   # the last works that unlocks something (the trades and their stations)

	for w in town.cfg["works"]:
		if not w in ["temple", "job_board"] and int(town.cfg["works"][w].get("prio", 0)) < 500:   # the job board unlocks no town work either
			last_works = maxi(last_works, int(town.cfg["works"][w]["prio"]))

	check(int(wc["prio"]) - 5 > last_works and int(wc["prio"]) < 500, "the temple's lot comes after every other works, before logging (%d, %d)" % [int(wc["prio"]), last_works])
	check(FileAccess.get_file_as_string("res://data/items/items.json").contains("\"%s\"" % str(wc["meal_item"])), "the meal item is a real item")
	var t: Dictionary = {"id": "tp", "staff": [], "funds_copper": 100, "log": [], "jobs": [], "hall": null, "x": 0.0, "z": 0.0, "founded_unix": 1, "stage": 0}
	town.towns = [t]
	check(not tp.due(t), "a settlement lays no temple")
	t["stage"] = 1
	check(tp.due(t), "a hamlet lays the temple")
	tp.hire(t)
	check(not town._has_role(t, "temple_keeper"), "no keeper before the temple stands")
	t["temple"] = {"state": "built", "at": [4.0, -9.2], "anchor": [0.0, 5.0, 0.0], "yaw": 0}
	tp.hire(t)
	check(town._has_role(t, "temple_keeper"), "Tom hires the keeper once the temple stands")
	var keeper: String = str(t["staff"][0])
	check(tp.keeper_spot(t).is_equal_approx(Vector3(4.0, 5.0 + float(wc["floor_dy"]), -9.2)), "she stands behind the altar on the floor")
	tp.hire(t)
	check(town._role_count(t, "temple_keeper") == 1, "one keeper")
	var spot: Vector3 = tp.keeper_spot(t)
	var npc: Dictionary = {"id": keeper, "pos": spot}
	clock = 200.0 * DAY + 10.0 * 3600.0
	var at_altar: Dictionary = {}

	for d in 7:   # a work day of hers, mid-morning
		clock = (200.0 + float(d)) * DAY + 10.0 * 3600.0
		at_altar = town.plan(npc)

		if at_altar.has("face"):
			break

	check(is_equal_approx(float(at_altar.get("floor_y", NAN)), spot.y) and at_altar.get("face", Vector3.ZERO).is_equal_approx(tp.keeper_face(t, spot))
			and tp.keeper_face(t, spot).is_equal_approx(Vector3(4.0, spot.y, 2.0)), "at the altar she stands on the floor and faces the door (%s)" % str(at_altar))
	npc["pos"] = spot + Vector3(30.0, 0.0, 0.0)
	check(is_nan(float(town.plan(npc).get("floor_y", NAN))), "away from the temple she walks on the ground")
	check(is_equal_approx(tp.floor_y(t, town.staff[keeper], Vector3(1.0, 5.0, 1.5)), spot.y) and is_nan(tp.floor_y(t, town.staff[keeper], Vector3(1.0, 5.0, -11.0))), "on the porch she is on the floor; behind the back wall on the ground")
	clock = 200.0 * DAY + 10.0 * 3600.0
	town.cfg["forage"] = forage_cfg.duplicate(true)   # the larder foods (_make takes the forage block out)
	t["camp_piles"] = {"turnip": 1}
	fake.piles[1] = 1000   # 55,000 kcal: the larder keeps its green level (10 staff days) after a bowl
	tp.talk(7, keeper, "meal")
	var again: String = tp.talk(7, keeper, "meal")
	check(fake.given.is_empty() and is_equal_approx(float(fake.vitals["fed"]), 1100.0) and int(fake.piles[1]) == 989 and again.contains("tomorrow"),
		"one free bowl a day off the larder (11 turnips), eaten on the spot, no item (%s, fed %.0f, %d left)" % [str(fake.given), float(fake.vitals["fed"]), int(fake.piles[1])])
	clock += DAY
	fake.vitals["fed"] = 2400.0
	check(tp.talk(7, keeper, "meal").contains("not hungry") and int(fake.piles[1]) == 989, "a full stomach: no bowl, the larder keeps it")
	fake.vitals["fed"] = 0.0
	fake.piles[1] = 400   # 22,000 kcal: under the green level
	check(tp.talk(7, keeper, "meal").contains("bare") and int(fake.piles[1]) == 400, "the larder under its green level: no bowl")
	fake.piles[1] = 1000
	tp.talk(7, keeper, "meal")
	check(is_equal_approx(float(fake.vitals["fed"]), 600.0), "the next day: a bowl again")
	fake.coins = 3
	var said: String = tp.talk(7, keeper, "give")
	check(int(t["funds_copper"]) == 100 and fake.rep == 0 and said.contains("Keep your coins"), "no coins: nothing taken")
	fake.coins = 100

	for _k in 9:
		tp.talk(7, keeper, "give")

	said = tp.talk(7, keeper, "give")
	check(int(t["funds_copper"]) == 150 and fake.rep == 10 and fake.temple_rep == 1 and said.contains("friend"), "gifts go to the funds and add reputation; at 50 copper a friend of the town (%d, %s)" % [int(t["funds_copper"]), said])
	check(int(t["temple_book"]["char_7"]["given"]) == 50 and not t["temple"].has("given"), "the gifts are kept apart from the build state")
	var dlg = DialogueScript.new()   # the talk effect {"temple": what} (server_dialogue.gd _apply; terrain_server wires dlg.temple = town.temple.talk)
	dlg.temple = tp.talk
	clock += DAY
	dlg._line_over = ""
	dlg._apply(7, "char_7", keeper, [{"temple": "meal"}])
	check(fake.given.is_empty() and str(dlg._line_over).contains("bowl"), "the {\"temple\": \"meal\"} talk effect serves the bowl and says her answer (%s)" % dlg._line_over)
	dlg._apply(7, "char_7", keeper, [{"temple": "give"}])
	check(int(t["funds_copper"]) == 155 and fake.rep == 11 and str(dlg._line_over).contains("Thank you"), "the {\"temple\": \"give\"} talk effect takes the gift (%s)" % dlg._line_over)
	var talk: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town_talk.json"))
	var tn: Dictionary = talk["roles"]["temple_keeper"]["nodes"]
	check((tn["meal"]["effects"] as Array).has({"temple": "meal"}) and (tn["give"]["effects"] as Array).has({"temple": "give"})
			and (tn["post"]["choices"] as Array).any(func(c): return str(c.get("goto", "")) == "give"), "her talk has the meal and give choices with their effects")
	t["temple"] = {"state": "site", "try": 3}
	town._spots["tp_temple_0"] = {"taken": true}
	t["jobs"] = [{"id": "tp_temple_lot3", "kind": "lot"}]
	tp.day(t)
	check(int(t["temple"]["try"]) == 3 and town._spots.has("tp_temple_0"), "a lot being levelled keeps its spot")
	t["jobs"] = [{"id": "tp_temple_lot3", "kind": "lot", "state": "done"}]   # a lot that was levelled, then refused the plan
	tp.day(t)
	check(int(t["temple"]["try"]) == 0 and not town._spots.has("tp_temple_0"), "a temple site looks at every spot again each day")


# The temple waits for its stage in Pax's lay-out loop (_hire_next: hall, inn, warehouse, pavilion, temple): with the pavilion laid, a
# settlement gets no temple site; a hamlet does.
func _test_temple_gate() -> void:
	var town = _make()[0]
	town.items = TempleItems.new()
	var t: Dictionary = {"id": "tg", "name": "Gate", "x": 0.0, "z": 0.0, "staff": [], "jobs": [], "log": [], "funds_copper": 0, "works": [], "founded_unix": 1, "stage": 0,
		"hall": {"x": 0.0, "z": 0.0}, "centre": {"stone": [0.0, 0.0], "dir": 0.0, "half_m": 10.0}, "roads": [], "yard": {"x": 0.0, "z": 60.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0}}
	town.towns = [t]
	town.staff = {}
	town._hire_role(t, "manager")
	town._hire_role(t, "planner")

	for w in ["town_hall", "inn", "warehouse", "pavilion"]:
		t[w] = {"state": "built"}

	town._hire_next(t, clock)
	check(not t.has("temple"), "a settlement with the pavilion laid gets no temple site")
	t["stage"] = 1
	town._hire_next(t, clock)
	check(t.has("temple"), "a hamlet with the pavilion laid gets the temple site (%s)" % str(t.get("temple", {})))
	t["stage"] = 1
	t.erase("temple")
	t["pavilion"] = {"state": "site"}
	town._hire_next(t, clock)
	check(not t.has("temple"), "the temple waits for the pavilion to be laid out")


# The Store Master (the warehouse keeper; Dave 22 and 25 Dec 2026) sells: every good the warehouse holds is on his list; he sells only what is over the town's own keep.
func _test_keeper_sale() -> void:
	var town = _make()[0]
	var fake := FakeItems.new()
	town.items = fake
	fake.piles[501] = 250
	fake.piles[502] = 30
	var t: Dictionary = {"id": "kt", "staff": ["kt_keep"], "funds_copper": 100, "log": [], "jobs": [], "works": [], "yard": {"goods": ["42", "3"], "piles": {"42": 501, "3": 502}}}
	town.towns = [t]
	town.staff = {"kt_keep": {"id": "kt_keep", "town": "kt", "role": "keeper", "name": "Ula"}}
	var floor_keep: int = int(town.cfg["works"]["warehouse"].get("sell_keep", 50))
	check(town.keeper_stock("kt_keep") == {"copper_ingot": 250 - floor_keep, "stone": 0}, "no smithy yet: he lists every good and sells what is over the town's %d of each (%s)" % [floor_keep, str(town.keeper_stock("kt_keep"))])
	t["works"] = ["blacksmith"]
	var keep: int = int(town.cfg.get("keep_ore", 200))
	check(town.keeper_stock("kt_keep") == {"copper_ingot": 250 - keep, "stone": 0}, "with the smithy he keeps %d copper ingots for the town's work (%s)" % [keep, str(town.keeper_stock("kt_keep"))])
	check(town.keeper_take("kt_keep", "copper_ingot", 999) == 250 - keep and int(fake.piles[501]) == keep, "a buy never takes the town's keep")
	town.keeper_paid("kt_keep", 40)
	check(int(t["funds_copper"]) == 140 and str((t["log"] as Array)[-1][2]).contains("40 copper"), "the price goes into the town's funds, with a log line")
	check(town.keeper_stock("nobody").is_empty() and town.keeper_take("nobody", "stone", 5) == 0, "no keeper: nothing to sell")
	# Dave 25 Dec 2026: apples by the camp fire he could not buy. The Store Master sells the camp piles too, over the same keep.
	fake.piles[503] = 80
	t["camp_piles"] = {"wild_apples": 503}
	check(int(town.keeper_stock("kt_keep").get("wild_apples", -1)) == 80 - floor_keep, "the Store Master lists the camp's apples (%s)" % str(town.keeper_stock("kt_keep")))
	check(town.keeper_take("kt_keep", "wild_apples", 999) == 80 - floor_keep and int(fake.piles[503]) == floor_keep, "a buy takes the camp's apples over the keep")
	town.cfg["forage"] = forage_cfg.duplicate(true)   # food plan F1c: a larder under its keep (full_days of meals for 1 staff, 24,000 kcal) sells no food
	var fkeep: int = town._keep_ore(t, "wild_apples")   # a forage food's item keep (200)
	fake.piles[503] = 250   # 20,000 kcal: under 24,000
	check(int(town.keeper_stock("kt_keep").get("wild_apples", -1)) == 0 and town.keeper_take("kt_keep", "wild_apples", 999) == 0, "a short larder: the camp's apples are not for sale, though 50 are over the item keep (%s)" % str(town.keeper_stock("kt_keep")))
	fake.piles[503] = 320   # 25,600 kcal: 1,600 over the keep, 20 apples
	check(int(town.keeper_stock("kt_keep").get("wild_apples", -1)) == 20, "1,600 kcal over the larder's keep: 20 apples for sale, not the 120 over the item keep (%s)" % str(town.keeper_stock("kt_keep")))
	fake.piles[503] = 1000   # 80,000 kcal
	check(int(town.keeper_stock("kt_keep").get("wild_apples", -1)) == 700 and 1000 - fkeep == 800, "a full larder: the 56,000 kcal over its keep sell, 700 apples (the item keep would let 800 go) (%s)" % str(town.keeper_stock("kt_keep")))
	# Dave 25 Dec 2026: "a store master who stands with tom and pax who is responsible for keeping track of stores and where they are
	# stored": hired right after Pax, he stands with them and tells where each pile lies.
	town.cfg["quota"] = quota_cfg.duplicate(true)   # _make takes these out
	town.cfg["forage"] = forage_cfg.duplicate(true)
	var t2: Dictionary = {"id": "sm", "name": "Store", "x": 0.0, "z": 0.0, "staff": [], "jobs": [], "log": [], "funds_copper": 100000,
		"works": [], "founded_unix": 1, "stage": 0, "roads": [], "hall": {"x": 0.0, "z": 0.0}}
	town.towns = [t2]
	town.staff = {}
	town._hire_role(t2, "manager")
	town._hire_role(t2, "planner")
	t2["last_hire_s"] = clock - 3600.0   # an hour after Pax
	town._hire_next(t2, clock)
	var sm_id: String = ""

	for sid in t2["staff"]:
		if str(town.staff[str(sid)]["role"]) == "keeper":
			sm_id = str(sid)

	check(sm_id != "", "Tom hires the Store Master with the first workers, before any yard or warehouse")
	var sm_at: Vector3 = town.stand_spot(town.staff[sm_id]) if sm_id != "" else Vector3.INF
	check(sm_at != Vector3.INF and Vector2(sm_at.x, sm_at.z).distance_to(Vector2(0.0, 2.5)) < 0.1, "he stands with Tom and Pax by the hall (%s)" % str(sm_at))
	check(town.keeper_where(sm_id) == "The town holds nothing yet." if sm_id != "" else false, "nothing piled yet: he says so")
	fake.piles[504] = 30
	t2["camp_piles"] = {"wild_apples": 504}
	t2["centre"] = {"stone": [0.0, 0.0], "dir": 0.0, "half_m": 10.0}

	if sm_id != "":   # Dave 26 Dec 2026 (live 15950): "standing out in a field when they have benches next to the fire to sit on"
		var sm_bench: Vector3 = town.stand_spot(town.staff[sm_id])
		check(sm_bench.is_equal_approx(town._bench_seat(t2, town.staff[sm_id])) and Vector2(sm_bench.x, sm_bench.z).length() < 6.0,
			"with the camp set and no hall standing, he sits on a camp bench by the fire, not in the field (%s)" % str(sm_bench))
		var sm_npc: Dictionary = {"id": sm_id, "pos": sm_bench}
		var no_bench: Dictionary = town._plan_of(sm_npc)
		t2["camp"] = {"state": "built", "benches": [[0.0, 3.5], [-3.5, 0.0], [0.0, -3.5], [3.5, 0.0]]}
		var on_bench: Vector3 = town.stand_spot(town.staff[sm_id])
		sm_npc["pos"] = on_bench
		var sat: Dictionary = town._plan_of(sm_npc)
		var near_bench: float = INF

		for bn in t2["camp"]["benches"]:
			near_bench = minf(near_bench, Vector2(on_bench.x, on_bench.z).distance_to(Vector2(float(bn[0]), float(bn[1]))))

		check(not bool(no_bench.get("sit", false)) and (not sat.has("face") or bool(sat.get("sit", false))) and near_bench < 0.6,
			"no bench built yet: he does not sit; once built, his seat is on a bench where it was laid and he sits there (%s / %s, %.2f m)" % [str(no_bench), str(sat), near_bench])
		t2.erase("camp")
		t2["town_hall"] = {"state": "built"}
		var sm_hall: Vector3 = town.stand_spot(town.staff[sm_id])
		check(Vector2(sm_hall.x, sm_hall.z).distance_to(Vector2(0.0, 2.5)) < 0.1, "once the hall stands, he stands by the hall again (%s)" % str(sm_hall))
		t2.erase("town_hall")

	var where_said: String = town.keeper_where(sm_id) if sm_id != "" else ""
	check(where_said.contains("By the camp fire") and where_said.contains("30 wild apples") and where_said.contains(" m "), "he tells where the camp's apples lie (%s)" % where_said)
	var wants: Dictionary = town.keeper_wants(sm_id) if sm_id != "" else {}
	check(int(wants.get("stick", -1)) > 0 and wants.has("wild_apples"), "he buys the ground goods and foods the town is short of (%s)" % str(wants))
	var funds_was: int = int(t2["funds_copper"])
	town.keeper_bought(sm_id, "wild_apples", 10, 25)
	check(int(t2["funds_copper"]) == funds_was - 25 and int(fake.piles[504]) == 40, "a player's 10 apples go onto the camp pile; 25 copper comes out of the funds")
	# Dave 25 Dec 2026: the builders pull supplies through the Store Master: a wagon for a big order, else a cart, else carried.
	var sm: GDScript = preload("res://src/stream/town_store_master.gd")
	check(sm.supply_mode(town, t2, 50) == "carry" and sm.trip_load(town, "carry", 20) == 20, "no cart or wagon: the builders carry 20 a trip")
	t2["works"] = ["handcart"]
	check(sm.supply_mode(town, t2, 50) == "cart" and sm.trip_load(town, "cart", 20) == int(town.cfg["store_master"]["cart_load"]), "the handcart stands: he sends the supplies by cart")
	t2["works"] = ["handcart", "wagon"]
	t2["wagon"] = {"state": "built", "horse": 77}
	check(sm.supply_mode(town, t2, 50) == "cart" and sm.supply_mode(town, t2, 300) == "wagon", "a big order with the wagon and horse: by wagon; a small one by cart")
	check(sm.sites_left({"sites": [1, 2], "waiting": []}) == 3 and sm.order_size([["stone", 4], ["log", 2]], 3) == 18, "the order counts this site and the two after it: 6 x 3 = 18")
	check(sm.fetch_size(town, "cart", 4, 3, 20) == 12 and sm.fetch_size(town, "carry", 4, 3, 20) == 4 and sm.fetch_size(town, "carry", 40, 3, 20) == 20 and sm.fetch_size(town, "cart", 40, 3, 20) == int(town.cfg["store_master"]["cart_load"]),
		"a cart trip brings for the sites still to go, at most its load; by hand only this site's need, at most the carry")
	t2["works"] = []
	t2.erase("wagon")
	check(str(town.cfg["works"]["warehouse"]["shop"].get("title", "")).contains("Store Master"), "the player sees the Store Master's name on his shop")


# The job board's calls on ServerItems (a pack of `pack` goods, a purse, reputation), its item table and the sign's name.
class BoardItems:
	var pack: Dictionary = {}
	var coins: int = 0
	var rep: Dictionary = {}
	var named: Dictionary = {}
	var at: Vector3 = Vector3(1.0, 0.0, 1.0)
	var table := BoardTable.new()

	func key_of(peer: int) -> String:
		return "char_%d" % peer

	func position_of(_peer: int) -> Variant:
		return at

	func count_for(_peer: int, id: String, _ready_only: bool = false) -> int:
		return int(pack.get(id, 0))

	func take_from(_peer: int, id: String, n: int, _ready_only: bool = false) -> bool:
		if int(pack.get(id, 0)) < n:
			return false

		pack[id] = int(pack[id]) - n
		return true

	func add_coins(_peer: int, copper: int, _source: String = "") -> void:
		coins += copper

	func add_rep(_peer: int, npc_id: String, points: int) -> void:
		rep[npc_id] = int(rep.get(npc_id, 0)) + points

	func name_town_piece(id: int, text: String) -> void:
		named[id] = text


class BoardTable:
	func entry(item: String) -> Dictionary:
		return {"value": 10, "sell_lot": 5} if item == "iron_ore" else ({"value": 1, "sell_lot": 20} if item == "clay" else {"value": 4, "sell_lot": 1})


class TierTable extends BoardTable:   # tools at their items.json tiers (the town's _speed reads them)
	func entry(item: String) -> Dictionary:
		return {"tier": {"bronze_axe": 3, "bronze_pickaxe": 3, "copper_hoe": 3}.get(item, 2)}


class BoardDialogue:
	var said: Array = []
	var flags: Dictionary = {}
	var send_say: Callable = func(peer, id, npc_name, text, _voice, choices, ends): said.append({"peer": peer, "id": id, "name": npc_name, "text": text, "choices": Array(choices), "ends": ends})

	func set_flag(key: String, npc_id: String, flag: String) -> void:
		flags["%s|%s|%s" % [key, npc_id, flag]] = true

	func clear_flag(key: String, npc_id: String, flag: String) -> void:
		flags.erase("%s|%s|%s" % [key, npc_id, flag])


class BoardTrade:
	var offers: Dictionary = {}

	func town_item_offers(item: String) -> Array:
		return offers.get(item, [])


# The Work Bulletin board (TODO T6, DESIGN.md v0.4, slice 1): delivery jobs from what no trader sells, the keeper's hand-in at value
# +5% (Dave 22 Dec 2026), reputation once a job a day, word jobs taken at the board, the page in the talk window, posters.
func _test_board() -> void:
	var town = _make()[0]
	var fake := BoardItems.new()
	var talk := BoardDialogue.new()
	var shops := BoardTrade.new()
	town.items = fake
	town.dialogue = talk
	town.trade = shops
	var bd = town.board
	var t: Dictionary = {"id": "bd", "name": "Ashby", "staff": ["bd_k", "bd_w"], "funds_copper": 1000, "log": [], "jobs": [{"id": "bd_hall_build", "kind": "build", "state": "open", "stock": {}}],
		"hall": null, "x": 0.0, "z": 0.0}
	town.towns = [t]
	town.staff = {"bd_k": {"id": "bd_k", "town": "bd", "name": "Bren", "role": "keeper", "wage_copper": 30, "slot": 0}, "bd_w": {"id": "bd_w", "town": "bd", "name": "Ivo", "role": "worker", "wage_copper": 20, "slot": 1}}
	var wc: Dictionary = town.cfg["works"]["job_board"]
	check(int(wc["prio"]) - 5 > int(town.cfg["works"]["butcher_pot"]["prio"]) and int(wc["prio"]) < 500, "the board's lot comes after the trades' works, before logging")
	check((town.cfg["board"]["items"] as Array).has("lumber") and (town.cfg["board"]["items"] as Array).has("candle"), "the board asks for lumber and candles too (PR-A)")
	check(int(town._plan_pieces(str(wc["plan"]))[0]["bp"]) == 160, "the board is a Sign")
	t["store"] = {"iron_ore": 4}
	bd.post(t, [["iron_ore", 30, "bd_hall_build"]])
	check(t["board"]["jobs"].is_empty(), "no job for a good the town holds")
	t["store"] = {}
	bd.post(t, [["iron_ore", 30, "bd_hall_build"], ["stone", 10, "bd_hall_build"]])
	check(t["board"]["jobs"].size() == 1 and int(t["board"]["jobs"][0]["want"]) == 30, "a job for a good no trader sells; none for a good off the list (%s)" % str(t["board"]["jobs"]))
	t["job_board"] = {"state": "built", "home": [0.0, 0.0], "keep": {"160": [77]}}
	bd.tick(t)
	check(str(fake.named.get(77, "")) == "Town job board", "the board's sign carries its name")
	bd._last.clear()
	bd.talk(7, "board:77", -1)
	var line: Dictionary = talk.said.back() if not talk.said.is_empty() else {}
	check(str(line.get("text", "")).contains("Ashby") and (line.get("choices", []) as Array).has("Wanted: 30 iron ore") and (line.get("choices", []) as Array).back() == "Leave", "E on the board: its page of jobs (%s)" % str(line))
	fake.at = Vector3(30.0, 0.0, 0.0)
	var n_said: int = talk.said.size()
	bd._last.clear()
	bd.talk(7, "board:77", -1)
	check(talk.said.size() == n_said, "too far from the board: no page")
	fake.at = Vector3(1.0, 0.0, 1.0)
	bd._last.clear()
	bd.talk(7, "board:99", -1)
	check(talk.said.size() == n_said, "a sign that is not a town board: no page")
	t["jobs"][0]["blocked_day"] = 0
	fake.pack = {"iron_ore": 12}
	town.caravan.name_of = func(_p): return "Mara"   # the player's shown character name (server_players.name_of)
	t["jobs"][0]["name"] = "the town hall"
	var said: String = bd.effect(7, "bd_k", "deliver")
	check((t.get("thanks", []) as Array).size() == 1 and str(t["thanks"][0][1]) == "Mara", "12 ore (thanks_min 10): the Notices thank her by her character name (%s)" % str(t.get("thanks", [])))
	check(preload("res://src/stream/town_fire_evening.gd").thanks_lines(town, t) == ["Thanks to Mara: iron ore for the town hall."], "the thank-you line (%s)" % str(preload("res://src/stream/town_fire_evening.gd").thanks_lines(town, t)))
	var td: int = town._day(town._now())
	var fe_t: Dictionary = {"thanks": [[td, "Mara", 12, "iron_ore", "the town hall"], [td, "Jon", 20, "lumber", "the inn"], [td, "Ria", 10, "lumber", "the town hall"], [td - 2, "Old", 10, "clay", "the kiln"]]}
	check(preload("res://src/stream/town_fire_evening.gd").thanks_lines(town, fe_t) == ["Thanks to Mara and Ria: iron ore and lumber for the town hall.", "Thanks to Jon: lumber for the inn."],
		"two givers share the hall's line, the newest building first; rows past thanks_days are gone (%s)" % str(preload("res://src/stream/town_fire_evening.gd").thanks_lines(town, fe_t)))
	check(not t["jobs"][0].has("blocked_day"), "a hand-in unblocks the order")
	check(town.rep_group_name("town:bd") == "Ashby", "town reputation is named for the town")
	check(fake.coins == 25 and int(t["jobs"][0]["stock"]["iron_ore"]) == 12 and int(t["funds_copper"]) == 975 and int(fake.rep.get("town:bd", 0)) == 1 and said.contains("25 copper"),
		"the keeper takes 12 ore at value +5%% (12 x 10 / 5 x 1.05 = 25 copper), into the hall's stock, +1 town reputation (%d, %s)" % [fake.coins, said])
	fake.pack = {"iron_ore": 6}
	town.cfg["board"]["thanks_min"] = 5   # 6 ore would be thanked ...
	bd.effect(7, "bd_k", "deliver_quiet")
	town.cfg["board"]["thanks_min"] = 10
	check((t.get("thanks", []) as Array).size() == 1, "... but she asked to leave her name off: no new thank-you row")
	check(fake.coins == 37 and int(fake.rep.get("town:bd", 0)) == 1 and int(t["board"]["jobs"][0]["got"]) == 18, "the same job the same day: paid, no second reputation")
	fake.pack = {"iron_ore": 50}
	shops.offers = {"iron_ore": [["hob", "iron_ore", 3, 5]]}
	said = bd.effect(7, "bd_k", "deliver")
	var coins_now: int = fake.coins
	check(fake.coins == 37 and t["board"]["jobs"].is_empty() and said.contains("nothing"), "a trader sells it now: the job ends, nothing is bought (%s)" % said)
	shops.offers = {}
	t["board"]["jobs"] = [{"id": "d_clay_bd_hall_build", "kind": "deliver", "item": "clay", "want": 30, "got": 0, "order": "bd_hall_build"}]
	fake.pack = {"clay": 3}
	coins_now = fake.coins
	said = bd.effect(7, "bd_k", "deliver")
	check(int(fake.pack["clay"]) == 3 and fake.coins == coins_now and said.contains("Bring more"), "too few of a cheap good for a copper: nothing taken (%s)" % said)
	bd._last.clear()
	bd.talk(7, "board:77", -1)
	t["board"]["jobs"].clear()
	bd._last.clear()
	bd.talk(7, "board:77", 0)
	check(not (talk.said.back()["choices"] as Array).has("Back to the board"), "a job gone while its page was open: the list again (%s)" % str(talk.said.back()))
	t["temple"] = {"state": "built"}
	t["inn"] = {"state": "built"}
	for k in 8:
		t["board"]["jobs"].append({"id": "d_x%d" % k, "kind": "deliver", "item": "clay", "want": 30, "got": 0, "order": "bd_hall_build"})
	bd._last.clear()
	bd.talk(7, "board:77", -1)
	var full: Array = talk.said.back()["choices"]
	check(full.size() <= 9 and full.back() == "Leave" and full[full.size() - 2] == "Notices", "a full board fits the talk window, Notices and Leave kept (%d)" % full.size())
	t["board"]["jobs"].clear()
	t.erase("temple")
	t.erase("inn")
	town.trade = shops
	town.dialogue = talk
	clock = 300.0 * DAY + 8.0 * 3600.0
	bd.day(t)
	var word: Dictionary = t["board"]["jobs"][0] if not t["board"]["jobs"].is_empty() else {}
	check(str(word.get("kind", "")) == "word" and str(word.get("npc", "")) in ["bd_k", "bd_w"], "a word job for a staff member (%s)" % str(word))
	bd._last.clear()
	bd.talk(7, "board:77", -1)
	bd._last.clear()
	bd.talk(7, "board:77", 0)
	check((talk.said.back()["choices"] as Array) == ["Take this job", "Back to the board"], "a word job's page: take it or go back")
	bd._last.clear()
	bd.talk(7, "board:77", 0)
	check(talk.flags.has("char_7|%s|board_word" % str(word["npc"])), "taking it sets the word flag with that staff member")
	var coins_before: int = fake.coins
	coins_now = coins_before
	said = bd.effect(7, str(word["npc"]), "word")
	check(fake.coins == coins_before + int(town.cfg["board"]["word_copper"]) and not talk.flags.has("char_7|%s|board_word" % str(word["npc"])), "the word brought: paid, flag cleared (%s)" % said)
	said = bd.effect(7, str(word["npc"]), "word")
	check(fake.coins == coins_before + int(town.cfg["board"]["word_copper"]) and said.contains("no word"), "paid once")
	t["temple"] = {"state": "built"}
	bd._last.clear()
	bd.talk(7, "board:77", -1)
	var choices: Array = talk.said.back()["choices"]
	bd._last.clear()
	bd.talk(7, "board:77", choices.find("Notices"))
	var notes: String = str(talk.said.back()["text"])
	check(notes.contains("The temple of Ashby") and notes.contains("Hob at the beach camp"), "the notices: posters and the listed givers (%s)" % notes)
	bd._last.clear()
	bd.talk(7, "board:77", -1)
	bd._last.clear()
	bd.talk(7, "board:77", choices.size() - 1)
	check(str(talk.said.back()["text"]) == "" and bool(talk.said.back()["ends"]), "Leave closes the page")
	clock += 2.0 * DAY
	bd.day(t)
	check(not t["board"]["jobs"].any(func(j): return str(j["id"]) == str(word["id"])), "an old word job ends")
	var dlg = load("res://src/stream/server_dialogue.gd").new()
	var opened: Array = []
	dlg.board_talk = func(peer, id, choice): opened.append([peer, id, choice])
	dlg.talk(7, "board:77", -1)
	check(opened == [[7, "board:77", -1]], "the talk request for a board goes to the board's page (%s)" % str(opened))
	var tree: Dictionary = {"nodes": {"post": {"choices": [{"text": "Hi.", "goto": "post"}, {"text": "Goodbye.", "goto": "bye"}]}}}
	bd.add_choices("keeper", tree)
	var texts: Array = tree["nodes"]["post"]["choices"].map(func(c): return str(c["text"]))
	check(texts.has("I bring word from the job board.") and texts.has("I have goods for a board job.") and texts.back() == "Goodbye." and tree["nodes"].has("board_deliver"), "the keeper's talk: word and hand-in choices (%s)" % str(texts))
	for item in town.cfg["board"]["items"]:
		check(FileAccess.get_file_as_string("res://data/items/items.json").contains("\"%s\": {" % str(item)), "board item %s is a real item" % str(item))

class TanItems extends FakeItems:
	var at: Dictionary = {}   # station world id -> where it stands

	func town_item_id(number: int) -> String:
		return str({70: "hide", 71: "processed_hide", 72: "tannin_bark", 73: "leather", 74: "leather_strap"}.get(number, super.town_item_id(number)))

	func town_item_number(item_id: String) -> int:
		return int({"hide": 70, "processed_hide": 71, "tannin_bark": 72, "leather": 73, "leather_strap": 74}.get(item_id, super.town_item_number(item_id)))

	func crew_item_pos(id: int) -> Vector3:
		return at.get(id, Vector3.INF)

	func crew_recipe(item: String) -> Dictionary:
		return {"leather_strap": {"needs": [["leather", 1]], "gives": 2}}.get(item, {})

	var rack: Dictionary = {}   # the tanner's drying rack store (id 11): item -> count

	func crew_store_count(id: int, item: String) -> int:
		return int(rack.get(item, 0)) if id == 11 else super.crew_store_count(id, item)

	func crew_store_take(id: int, item: String, count: int) -> int:
		if id != 11:
			return super.crew_store_take(id, item, count)

		var n: int = mini(count, int(rack.get(item, 0)))
		rack[item] = int(rack.get(item, 0)) - n
		return n

	func crew_dry_put(id: int, item: String, count: int, scraper: bool = false) -> int:   # server_items: a hide goes on only with a Scraper
		if id != 11 or count <= 0 or (item == "hide" and not scraper):
			return 0

		rack[item] = int(rack.get(item, 0)) + count
		return count

	func dry_all() -> void:   # 24 game hours on the rack (the spoil tick's DryingRack.step)
		rack["processed_hide"] = int(rack.get("processed_hide", 0)) + int(rack.get("hide", 0))
		rack["hide"] = 0


# Slice 2 fakes: an item table with a log group, and the crew piles (logs on the yard's log piles, goods on the yard's goods piles).
class CrewTable extends BoardTable:
	const IDS := {4: "log", 5: "oak_log", 1: "stone", 301: "copper_ore", 900: "log_group"}

	func number_of(id: String) -> int:
		for n in IDS:
			if IDS[n] == id:
				return n

		return 0

	func id_of(number: int) -> String:
		return str(IDS.get(number, ""))

	func group_members(number: int) -> PackedInt32Array:
		return PackedInt32Array([4, 5]) if number == 900 else PackedInt32Array()

	func entry(item: String) -> Dictionary:
		return {"value": 1, "sell_lot": 60} if item == "stone" else {"value": 3, "sell_lot": 1}


class CrewItems extends BoardItems:
	var logs: Dictionary = {}    # number -> count on yard log piles
	var goods: Dictionary = {}   # number -> count on goods piles

	func _init() -> void:
		table = CrewTable.new()

	func crew_log_hardwood(number: int) -> bool:
		return number == 5

	func town_item_id(number: int) -> String:
		return table.id_of(number)

	func crew_pile_logs(pile: int, _at: Vector3, number: int, count: int, _rot: float, _town: String) -> int:
		logs[number] = int(logs.get(number, 0)) + count
		return maxi(pile, 1)

	func crew_pile_goods(pile: int, _at: Vector3, number: int, count: int, _town: String) -> int:
		goods[number] = int(goods.get(number, 0)) + count
		return maxi(pile, 1)


# The beast master's shop for the tame-horse notice: a pen of `pen` whole horses (most 1), a purse, her buy multiplier.
class TameTrade extends BoardTrade:
	var pen: int = 0
	var purse: int = 500

	func has_shop(id: String) -> bool:
		return id == "wren"

	func stock_of(_id: String, _item: String) -> int:
		return pen

	func _rule(_id: String, _item: String) -> Array:
		return [1.0, 0.34]

	func purse_of(_id: String) -> int:
		return purse

	func multipliers(_peer: int, _id: String) -> Dictionary:
		return {"pay": 1.3, "get": 0.55}

	func price_to_get(value: int, mult: float, _life: float = 1.0) -> int:
		return floori(float(value) * mult)


# Work Bulletin slice 2 (Dave 22 Dec 2026: "help the logging crew today or help the mining crew today ... tame a horse for such and such"):
# one crew job a crew a day while it has an open order and a member; hand-in to any member at value x 0.85 (under every trader's lowest
# price), a day cap, the yard's piles; Wren's tame-horse notice.
func _test_board_crews() -> void:
	var town = _make()[0]
	var fake := CrewItems.new()
	var talk := BoardDialogue.new()
	town.items = fake
	town.dialogue = talk
	town.trade = BoardTrade.new()
	town.cfg["board"]["crew"]["crews"]["log"]["group"] = "log_group"
	var bd = town.board
	var t: Dictionary = {"id": "cr", "name": "Ashby", "staff": ["cr_w", "cr_m", "cr_k"], "funds_copper": 1000, "log": [], "hall": null, "x": 0.0, "z": 0.0,
		"yard": {"x": 0.0, "z": 0.0, "dir": 0.0, "half_w": 15.0, "half_l": 20.0, "piles": {}},
		"jobs": [{"id": "cr_log1", "kind": "log", "state": "open", "workers": []}, {"id": "cr_mine1", "kind": "mine", "state": "done", "workers": []}],
		"job_board": {"state": "built", "home": [0.0, 0.0], "keep": {"160": [77]}}}
	town.towns = [t]
	town.staff = {"cr_w": {"id": "cr_w", "town": "cr", "name": "Ivo", "role": "worker", "wage_copper": 20}, "cr_m": {"id": "cr_m", "town": "cr", "name": "Dag", "role": "miner", "wage_copper": 20},
		"cr_k": {"id": "cr_k", "town": "cr", "name": "Bren", "role": "keeper", "wage_copper": 30}}
	var coins: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/coins.json"))["trade"]
	check(float(town.cfg["board"]["crew"]["pay_mult"]) < float(coins["min_sell"]) * float(coins["stock"]["supply_min"]), "crew pay stays under every trader's lowest price (no buy-and-hand-in profit)")
	clock = 400.0 * DAY + 8.0 * 3600.0
	bd.day(t)
	var crews: Array = t["board"]["jobs"].filter(func(j): return str(j["kind"]) == "crew")
	check(crews.size() == 1 and str(crews[0]["crew"]) == "log", "a crew job for the logging crew; none for a mine with no open order (%s)" % str(crews))
	fake.pack = {"log": 30, "oak_log": 2}
	var said: String = bd.effect(7, "cr_w", "crew")
	check(said.contains("job board") and fake.coins == 0, "not taken: nothing handed in (%s)" % said)
	bd._last.clear()
	bd.talk(7, "board:77", -1)
	var choices: Array = talk.said.back()["choices"]
	check(choices[0] == "Help the logging crew today" and choices.back() == "Leave", "the crew job on the page (%s)" % str(choices))
	bd._last.clear()
	bd.talk(7, "board:77", 0)
	bd._last.clear()
	bd.talk(7, "board:77", 0)
	check((t["board"]["jobs"][0]["takers"] as Array).has("char_7"), "taken at the board")
	said = bd.effect(7, "cr_m", "crew")
	check(said.contains("no help") and fake.coins == 0, "a miner takes no logs for the logging crew (%s)" % said)
	said = bd.effect(7, "cr_w", "crew")
	check(fake.coins == 40 and int(fake.logs.get(4, 0)) == 16 and int(fake.pack["log"]) == 14 and int(t["funds_copper"]) == 960 and int(fake.rep.get("town:cr", 0)) == 1,
		"16 logs at 2.55 = 40 copper (the day cap) onto the yard's log pile, +1 town rep (%d copper, %s, %s)" % [fake.coins, str(fake.logs), said])
	said = bd.effect(7, "cr_w", "crew")
	check(fake.coins == 40 and said.contains("your share"), "the day cap holds (%s)" % said)
	clock += DAY
	bd.day(t)
	crews = t["board"]["jobs"].filter(func(j): return str(j["kind"]) == "crew")
	check(crews.size() == 1 and (crews[0]["takers"] as Array).is_empty() and not t["board"].get("crew_paid", {}).keys().any(func(k): return str(k).contains("400")), "a new day: a new crew job, yesterday's pay record gone")
	t["jobs"][1]["state"] = "open"
	t["jobs"][0]["state"] = "done"
	clock += DAY
	bd.day(t)
	var mine: Array = t["board"]["jobs"].filter(func(j): return str(j["kind"]) == "crew" and str(j["crew"]) == "mine")
	check(mine.size() == 1 and not t["board"]["jobs"].any(func(j): return str(j["kind"]) == "crew" and str(j["crew"]) == "log"), "the mining crew's job when a mine order is open; no logging job when its orders are done")
	(mine[0]["takers"] as Array).append("char_7")
	fake.pack = {"stone": 50, "copper_ore": 3}
	var rep_before: int = int(fake.rep.get("town:cr", 0))
	said = bd.effect(7, "cr_m", "crew")
	check(int(fake.pack["stone"]) == 50 and int(fake.goods.get(301, 0)) == 3 and int(fake.pack["copper_ore"]) == 0 and said.contains("worth less than a copper"),
		"50 stones pay 0: none taken; 3 copper ore onto the goods piles (%s)" % said)
	check(int(fake.rep.get("town:cr", 0)) == rep_before, "3 units, under rep_min: no reputation")
	t["works"] = ["wagon"]
	t["horses"] = 1
	t["staff"].append("cr_c")
	town.staff["cr_c"] = {"id": "cr_c", "town": "cr", "name": "Cal", "role": "carter", "wage_copper": 30}
	t["drops"] = [{"id": 5, "area": 2, "x": 0.0, "z": 0.0, "far": 0.0, "r": 12.0, "slots": [], "piles": {}, "held": {}}]
	t["jobs"][1]["workers"] = ["cr_m"]
	t["jobs"][1]["a"] = [0.0, 0.0]
	t["jobs"][1]["area"] = 2
	fake.pack = {"copper_ore": 6}
	bd.effect(7, "cr_m", "crew")
	check(int(t["drops"][0]["held"].get("301", 0)) == 6 and int(fake.goods.get(301, 0)) == 9, "the wagon runs: a miner's goods go to his order's drop site (%s)" % str(t["drops"][0]["held"]))
	clock += DAY
	bd._last.clear()
	bd.talk(7, "board:77", -1)
	check(not (talk.said.back()["choices"] as Array).has("Help the mining crew today"), "a day later with no new post (a day off): yesterday's crew job is gone from the page")
	var tree: Dictionary = {"nodes": {"post": {"choices": [{"text": "Goodbye.", "goto": "bye"}]}}}
	bd.add_choices("miner", tree)
	check(tree["nodes"]["post"]["choices"][0]["text"] == "I came to help the crew." and tree["nodes"].has("board_crew"), "a miner's talk: the crew hand-in")
	check(bd._tame_line(7) == "", "no trade shop: no tame-horse notice")
	var wren := TameTrade.new()
	town.trade = wren
	fake.table = BoardTable.new()   # beast_horse: value 4 here
	check(bd._tame_line(7).contains("pays you 2 copper for a tame horse"), "Wren's notice: her price for this player (%s)" % bd._tame_line(7))
	wren.pen = 1
	check(bd._tame_line(7) == "", "her pen is full: no notice")
	wren.pen = 0
	wren.purse = 1
	check(bd._tame_line(7) == "", "her purse cannot pay: no notice")


# The town tanner (Town_Trades_Design.md T6): hired when his shop stands; his stations stand beside it; in person he buys hides and bark at the
# yard, scrapes, fetches water, tans, cuts one leather a batch into straps and sells the rest back to the town.
func _test_tanner() -> void:
	var town = _make()[0]
	var fake := TanItems.new()
	town.items = fake
	check(town._trade_stations().filter(func(w): return str(town.cfg["works"][w].get("near", "")) == "tanner_shop").size() == 3 and town._trade_stations().has("tan_rack"), "the tanner's three stations stand beside his shop (%s)" % str(town._trade_stations()))
	fake.piles[701] = 6
	fake.piles[702] = 20
	var t: Dictionary = {"id": "tn", "x": 0.0, "z": 0.0, "founded_unix": 1, "hall": null, "staff": [], "funds_copper": 5000, "log": [], "jobs": [], "works": ["tanner_shop"],
		"centre": {"well": [60.0, 60.0]}, "yard": {"x": 0.0, "z": 0.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0, "goods": ["70", "72"], "piles": {"70": 701, "72": 702}},
		"tanner_shop": {"state": "built"}, "tan_dry": {"state": "built", "id": 11}, "tan_rack": {"state": "built", "id": 12}, "tan_table": {"state": "built", "id": 13}}
	fake.at = {11: Vector3(30.0, 10.0, 0.0), 12: Vector3(32.0, 10.0, 0.0), 13: Vector3(30.0, 10.0, 6.0)}
	town.towns = [t]
	town._trades_move_in(t)
	var tanners: Array = (t["staff"] as Array).filter(func(id): return str(town.staff[str(id)]["role"]) == "tanner")
	check(tanners.size() == 1 and str(town.staff[str(tanners[0])].get("shop", "")) == "tanner_shop" and int(town.staff[str(tanners[0])]["wage_copper"]) == 60, "his shop stands: the town hires a new tanner at 60 copper")
	check(town._keep_ore(t, "hide") > 0 and town._keep_ore(t, "tannin_bark") > 0 and town._keep_ore(t, "leather") == 0, "Tom keeps the hides and bark for him, not the leather")

	if tanners.is_empty():
		return

	var rec: Dictionary = town.staff[str(tanners[0])]
	var npc: Dictionary = {"pos": town._goods_spot(t["yard"], 0)}
	var walks: Array = []
	var run := func(n: int) -> void:
		for i in n:
			clock += 2000.0
			var p: Dictionary = town._tanner_plan(t, rec, npc)

			if p.has("goal"):
				npc["pos"] = p["goal"]
				walks.append(Vector2(p["goal"].x, p["goal"].z).round())
			elif p.is_empty():
				break

	var game_x: float = 3600.0 / float(town.cfg["npc_exertion"]["real_s_a_game_h"])
	check(is_equal_approx(float(town.cfg["tanner"]["time_x"]), game_x) and is_equal_approx(float(town.cfg["butcher"]["time_x"]), game_x), "the tanner and the butcher work a recipe in a player's craft time (craft_s real s = x%.0f game s)" % game_x)

	run.call(80)
	# B3 review (1 Jan 2027): hides dry 24 game hours on the rack, as a player's (drying.json hide); he no longer scrapes them at once.
	check(int(fake.rack.get("hide", 0)) == 4 and int(rec["bag"].get("processed_hide", 0)) == 0 and town._yard_count(t, "leather") == 0, "he puts a batch of 4 hides on the drying rack and waits for them to dry (%s, rack %s)" % [str(rec["bag"]), str(fake.rack)])
	check(int(rec["bag"].get("hide_scraper", 0)) == 1, "a hired tanner brings his own Scraper (%s)" % str(rec["bag"]))
	fake.dry_all()
	run.call(80)
	fake.dry_all()
	run.call(80)
	check(town._yard_count(t, "leather") == 4 and town._yard_count(t, "leather_strap") == 4, "6 hides in 2 batches: 4 leather and 4 straps (one leather a batch) on the yard (%d, %d; %s)" % [town._yard_count(t, "leather"), town._yard_count(t, "leather_strap"), str(rec.get("bag", {}))])
	check(town._yard_count(t, "hide") == 0 and town._yard_count(t, "tannin_bark") == 8 and rec.get("bag", {}) == {"hide_scraper": 1} and fake.rack.get("hide", 0) == 0, "he used 12 bark and holds only his Scraper (%s)" % str(rec.get("bag", {})))
	check(walks.has(Vector2(60.0, 60.0)) and walks.has(Vector2(30.0, 0.0)) and walks.has(Vector2(32.0, 0.0)) and walks.has(Vector2(30.0, 6.0)), "he walked to the well, the drying rack, the tanning rack and the table (%s)" % str(walks))
	fake.piles[701] = 2
	t["tan_rack"]["state"] = "build"
	rec.erase("yard_hour")
	run.call(40)
	fake.dry_all()
	run.call(40)
	check(int(rec["bag"].get("processed_hide", 0)) == 2 and town._yard_count(t, "leather") == 4, "no tanning rack yet: he scrapes the hides and keeps them till it stands (%s)" % str(rec["bag"]))
	# No Scraper: he puts no hide on the rack (NPC same rules; coordinator 1 Jan 2027).
	rec["bag"] = {"hide": 2}
	rec["busy_until"] = 0.0
	rec.erase("rack_hour")
	npc["pos"] = town._goods_spot(t["yard"], 0)   # away from the rack, so a walk to it would show
	var no_tool: Dictionary = town._tanner_plan(t, rec, npc)
	check(not (no_tool.has("goal") and Vector2(no_tool["goal"].x, no_tool["goal"].z).round() == Vector2(30.0, 0.0)) and int(fake.rack.get("hide", 0)) == 0, "without a Scraper he does not go to put hides on the rack (%s)" % str(no_tool))
	# The warehouse stands: he sells at the keeper's desk; no desk found yet, at the yard's goods piles.
	(t["works"] as Array).append("warehouse")
	t["warehouse"] = {"keep": {"235": [901]}}
	fake.at[901] = Vector3(-20.0, 0.0, -20.0)
	rec["bag"] = {"leather_strap": 2}
	rec["busy_until"] = 0.0
	npc["pos"] = Vector3(50.0, 0.0, 50.0)
	var to_desk: Dictionary = town._tanner_plan(t, rec, npc)
	check(Vector2(to_desk.get("goal", Vector3.INF).x, to_desk.get("goal", Vector3.INF).z).distance_to(Vector2(-20.0, -19.0)) < 0.1, "with straps to sell he walks to the warehouse desk (%s)" % str(to_desk))
	fake.at.erase(901)
	var to_yard: Dictionary = town._tanner_plan(t, rec, npc)
	var pile_at: Vector3 = town._goods_spot(t["yard"], 0)
	check(to_yard.has("goal") and Vector2(to_yard["goal"].x, to_yard["goal"].z).distance_to(Vector2(pile_at.x, pile_at.z)) < 0.1, "no desk found: he walks to the yard's goods piles (%s)" % str(to_yard))


# The admin reset (Dave 21 Dec 2026: "when I reset the terrain it did not reset the npcs"): the towns, their staff and the staff NPCs go.
func _test_reset() -> void:
	var made: Array = _make()
	var town = made[0]
	var npcs = made[1]
	town.towns = [{"id": "rs", "jobs": [], "log": []}]   # setup() read the earlier tests' town.json: this world starts with one town only
	town.staff = {}
	town.staff["rs_w1"] = {"id": "rs_w1", "town": "rs", "role": "worker"}
	npcs.add_town_npc("rs_w1", "Ann", "worker", "", Vector3.ZERO)
	check(town.reset_all() == 1 and town.towns.is_empty() and town.staff.is_empty() and not npcs.npcs.has("rs_w1"), "the reset: no town, no staff, no town NPC left")


# Founding funds (coordinator 22 Dec 2026, cloud town sim: 390 copper paid about 3 days of wages and no log was sold by then): the flag's funds
# pay start_funds.days of the wages of the crew hired before the first sale (guards: guards.min), so they follow the staff rows; Tom's buys
# keep the pay days left back (times pay_margin) until the first yard sale; a town from before has the old reserve; a road section says
# "built" once, when its last piece is done; the fire's worker looks for sticks out to startup.fuel_gather_m, with more trip time.
func _test_start_funds() -> void:
	var made: Array = _make()
	var town = made[0]
	var sf: Dictionary = town.cfg["start_funds"]
	var guards: int = int(town.cfg["guards"].get("min", 2))
	var day: int = 0

	for row in town.cfg["staff"]:
		var role: String = str(row.get("role", "worker"))

		if role == "guard":
			guards -= 1

			if guards < 0:
				continue

		if (sf["roles"] as Array).has(role):
			day += int(row.get("wage_copper", 0))

	var want: int = ceili(float(day) * float(sf["pay_margin"]) * float(sf["days"]))
	check(town.start_funds() == want and want >= day * int(sf["days"]), "the founding funds pay %d days of the crew's wages (%d copper)" % [int(sf["days"]), want])
	town.cfg["staff"] = (town.cfg["staff"] as Array) + [{"role": "worker", "wage_copper": 10}]
	check(town.start_funds() == ceili(float(day + 10) * float(sf["pay_margin"]) * float(sf["days"])), "one more worker row: more founding funds")

	var keep: int = int(town.cfg.get("tools", {}).get("tool_reserve_days", 1))
	town.staff = {"sf_a": {"id": "sf_a", "wage_copper": 20}, "sf_b": {"id": "sf_b", "wage_copper": 30}}
	var t: Dictionary = {"id": "sf", "staff": ["sf_a", "sf_b"], "paydays": 0}
	var margin: float = float(sf["pay_margin"])
	check(town._buy_reserve(t) == ceili(50.0 * margin * float(sf["days"])), "founding day: the buys keep %d pay days of wages back, with the margin (%d)" % [int(sf["days"]), town._buy_reserve(t)])
	t["paydays"] = 2
	check(town._buy_reserve(t) == ceili(50.0 * margin * float(maxi(keep, int(sf["days"]) - 2))), "two pay days on: two fewer kept back")
	t["paydays"] = 40
	check(town._buy_reserve(t) == ceili(50.0 * margin * float(keep)), "past the pay days, no sale yet: tool_reserve_days, with the margin")
	t["paydays"] = 0
	t["goods_sold"] = true
	check(town._buy_reserve(t) == 50 * keep, "after the first yard sale: tool_reserve_days of wages only")
	t.erase("goods_sold")
	t.erase("paydays")
	check(town._buy_reserve(t) == 50 * keep, "a town from before this change: the old reserve")

	# A guard hired before the first sale: Tom's buy for his weapon keeps the same reserve back (review of #2829: it kept one day only).
	town.cfg["buy_in_person"] = true
	town.trade = FakeTrade.new()
	t["paydays"] = 1
	t["log"] = []
	t["jobs"] = []
	town.staff["sf_g"] = {"id": "sf_g", "town": "sf", "role": "guard", "name": "Gil", "wage_copper": 30}
	t["staff"].append("sf_g")
	town._arm_new_guard(t, town.staff["sf_g"])
	check(int(t.get("buy_reserve", -1)) == town._buy_reserve(t) and int(t["buy_reserve"]) > town._wages_a_day(t) * keep, "a new guard's weapon buy keeps the founding reserve back (%d)" % int(t.get("buy_reserve", -1)))
	# ... and makes his own stone mace at his bench from the piles by the fire (coordinator 22 Dec 2026).
	var gi: FakeItems = FakeItems.new()
	town.items = gi
	t["centre"] = {"stone": [100.0, 100.0]}
	t["camp"] = {"state": "built"}
	t["camp_piles"] = {"stone": 11, "stick": 12, "plant_fibre": 13}
	gi.piles = {11: 1, 12: 1, 13: 6}
	var g_npc: Dictionary = {"id": "sf_g", "pos": Vector3(150.0, 10.0, 150.0)}
	var g_walk: Dictionary = town._guard_make_weapon(t, town.staff["sf_g"], g_npc)
	check(g_walk.has("goal"), "the guard with no weapon walks to his bench (%s)" % str(g_walk))
	g_npc["pos"] = town._bench_seat(t, town.staff["sf_g"])
	town._guard_make_weapon(t, town.staff["sf_g"], g_npc)
	check(str(town.staff["sf_g"].get("weapon", "")) == "", "at the bench: he works first")
	clock += float(town.cfg["guards"].get("make_s", 600.0)) + 1.0
	town._guard_make_weapon(t, town.staff["sf_g"], g_npc)
	check(str(town.staff["sf_g"].get("weapon", "")) == "stone_mace" and int(gi.piles[11]) == 0 and int(gi.piles[12]) == 0 and int(gi.piles[13]) == 0 and int(t["kit"]["twine"]) == 0, "he made a stone mace from a stone, a stick and twine twisted from 6 fibre (%s)" % str(gi.piles))
	check(town._guard_make_weapon(t, town.staff["sf_g"], g_npc).is_empty(), "armed: no more making")
	town.staff["sf_g"]["weapon"] = ""
	check(town._guard_make_weapon(t, town.staff["sf_g"], g_npc).is_empty(), "nothing left by the fire: he makes none")

	var rt: Dictionary = {"id": "rd", "log": [], "jobs": []}
	var a: Dictionary = {"id": "rd_sea_1", "kind": "road", "name": "Sea Lane section 1", "state": "open"}
	var b: Dictionary = {"id": "rd_sea_2", "kind": "road", "name": "Sea Lane section 1", "state": "open"}
	rt["jobs"] = [a, b]
	town._finish(rt, a, town._built_said(rt, a))
	check((rt["log"] as Array).is_empty(), "the first piece of a section done: no log line")
	town._finish(rt, b, town._built_said(rt, b))
	check((rt["log"] as Array).size() == 1 and str(rt["log"][0][2]) == "Sea Lane section 1 built", "the last piece done: one \"section 1 built\" line")

	town.cfg["startup"] = startup_cfg
	check(town._gather_reach({"kind": "fuel"}) == float(startup_cfg.get("fuel_gather_m", 150.0)) and town._gather_reach({"kind": "fuel"}) > town._gather_reach({"kind": "tools"}), "the fire's worker looks farther for sticks than the tools order")


# Goblin raids on the town (TODO.md G4, 22 Dec 2026): the raiders see each town by its stone and funds; a won raid pays loot, a lost one
# takes loss_share of the funds (at most loss_max); each is a town log line.
func _test_raids() -> void:
	var town = _make()[0]
	var rc: Dictionary = town.cfg["raids"]
	var t: Dictionary = {"id": "rz", "name": "Raid Town", "funds_copper": 1000, "log": [], "jobs": [], "staff": [], "centre": {"stone": [50.0, 60.0]}}
	town.towns = [t, {"id": "rz2", "funds_copper": 5000, "log": []}]
	var seen: Array = town.raid_targets()
	check(seen.size() == 1 and str(seen[0]["id"]) == "rz" and int(seen[0]["funds"]) == 1000 and seen[0]["pos"] == Vector3(50.0, 10.0, 60.0), "the raiders see a town with a stone, where it stands and its funds (%s)" % str(seen))
	check(town.raid_end("rz", "won", 6) == 6 * int(rc["loot_per_goblin"]) and int(t["funds_copper"]) == 1000 and str(t["log"].back()[2]).contains("drove off"), "a won raid: loot, no loss")
	var take: int = mini(floori(1000.0 * float(rc["loss_share"])), int(rc["loss_max"]))
	check(town.raid_end("rz", "lost", 6) == take and int(t["funds_copper"]) == 1000 - take and str(t["log"].back()[2]).contains("got away"), "a lost raid: the town loses %d copper" % take)
	var funds_before: int = int(t["funds_copper"])
	var logs_before: int = (t["log"] as Array).size()
	check(town.raid_end("rz", "held", 6) == 0 and int(t["funds_copper"]) == funds_before and (t["log"] as Array).size() > logs_before and str(t["log"].back()[2]).contains("held"),
		"the town wall held (G4): no loot, no loss, a log line (%s)" % str(t["log"].back()))


# Ore vein plan stage 1 (Dave 21 Dec 2026): a miner finds a vein by a rock he breaks; Tom mines it only when its metal is short short_days days
# in a row and the funds pay the miners pay_days days; a player's map shows it only near the town mine.
func _test_veins() -> void:
	var made: Array = _make()
	var town = made[0]
	var fi: FakeItems = FakeItems.new()
	town.items = fi
	town.cfg["veins"]["kinds_built"] = ["adit", "pit"]   # stage 1 checks the pit choice of a vein under flat ground
	town.cfg["veins"]["vein_pits"] = true
	var t: Dictionary = {"id": "vn", "name": "Vein Town", "x": 20000.0, "z": 5000.0, "staff": ["vn_m1"], "jobs": [], "log": [], "funds_copper": 50, "works": []}
	town.towns = [t]
	town.staff = {"vn_m1": {"id": "vn_m1", "town": "vn", "role": "miner", "name": "Seth", "wage_copper": 20}}
	var job: Dictionary = {"workers": ["vn_m1"]}
	town._note_vein(t, job, {"pos": Vector3(20105.0, 30.0, 5050.0), "goods": [], "ore": "copper"})
	check((t.get("finds", []) as Array).is_empty() and int(t["ore_rocks"]["copper"]) == 1, "no vein near the rock: no find; the ore rock is counted")
	fi.veins = [{"id": 42, "metal": "copper", "x": 20100.0, "z": 5000.0, "dir": Vector2(0.0, 1.0), "length": 200.0, "r": 1.5}]
	town._note_vein(t, job, {"pos": Vector3(20105.0, 30.0, 5050.0), "goods": [], "ore": ""})
	town._note_vein(t, job, {"pos": Vector3(20104.0, 30.0, 5060.0), "goods": [], "ore": ""})
	var f: Dictionary = t["finds"][0] if not (t.get("finds", []) as Array).is_empty() else {}
	check((t["finds"] as Array).size() == 1 and is_equal_approx(float(f["x"]), 20100.0) and is_equal_approx(float(f["z"]), 5050.0) and int(f["dist_m"]) == 112 \
		and str(f["by"]) == "Seth" and str(f["state"]) == "found", "Seth finds the copper vein once, at the spot on its line by his rock, 112 m from the flag (%s)" % str(t.get("finds")))
	for _d in 3:
		town._vein_day(t, {"copper_ore": 10})
	check(not t.has("mine") and int(t["ore_short"]["copper"]) == 3 and int(t["ore_short"]["iron"]) == 0, "3 short days, but 50 copper does not pay the miner 5 days: no mine")
	t["funds_copper"] = 500
	town._vein_day(t, {})
	check(not t.has("mine") and int(t["ore_short"]["copper"]) == 0, "a day with enough copper ore: the count starts again")
	for _d in 2:
		town._vein_day(t, {"copper_ore": 10})
	check(not t.has("mine"), "2 short days: Tom waits")
	town._vein_day(t, {"copper_ore": 10})
	check(t.has("mine") and str(t["mine"]["kind"]) == "pit" and int(t["mine"]["find"]) == 42 and str(f["state"]) == "chosen", "3 short days and the funds: Tom mines the vein; flat ground, a small pit (%s)" % str(t.get("mine")))
	check(town.mine_marks_near(Vector3(20100.0, 0.0, 5020.0), 60.0) == [["mine:copper", 20100.0, 5050.0, "Copper mine"]] and town.mine_marks_near(Vector3(20000.0, 0.0, 5000.0), 60.0).is_empty(),
		"a player's map gets the mine mark only near the town mine")
	check(town._finds_said(t).contains("copper vein 112 m") and town._finds_said(t).contains("to be mined: pit"), "the town report lists the find (%s)" % town._finds_said(t))
	t["mine"] = {"find": 42, "kind": "pit", "day": 1}   # as ore vein stage 1 saved it: chosen, no layout
	town._unchoose_mine(t)
	check(not t.has("mine") and str(f["state"]) == "found" and not f.has("mine"), "a stage 1 mine with no layout: the choice is gone, the find is found again (gate review #3018)")


# Ore vein stage 2: Pax lays out the adit (sections down to the vein, the mine road, the shaft orders); a miner carries the timbers from the yard,
# digs the grid, carries the pack off and finishes the section; the tunnel floor carries the walkers' feet.
func _test_shaft() -> void:
	var made: Array = _make()
	var town = made[0]
	var fi: FakeItems = FakeItems.new()
	town.items = fi
	town.ground_height = func(x, _z): return 10.0 + maxf(float(x) - 20000.0, 0.0) * 0.3   # a hill that rises to the east
	fi.veins = [{"id": 7, "metal": "copper", "x": 20050.0, "z": 5000.0, "dir": Vector2(1.0, 0.0), "length": 100.0, "dip": 0.1, "top": 2.0, "r": 1.5}]
	fi.piles = {500: 100}
	var f: Dictionary = {"id": 7, "metal": "copper", "kind": "vein", "x": 20050.0, "z": 5000.0, "head": [20050.0, 5000.0], "dir": [1.0, 0.0], "length": 100.0,
		"dist_m": 50, "state": "chosen", "mine": "adit"}
	var t: Dictionary = {"id": "sh", "name": "Shaft Town", "x": 20000.0, "z": 5000.0, "staff": ["sh_m1"], "jobs": [], "log": [], "funds_copper": 500, "works": [],
		"finds": [f], "mine": {"find": 7, "kind": "adit", "day": 100},
		"yard": {"x": 19980.0, "z": 5000.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0, "goods": ["27"], "piles": {"27": 500}}}
	town.towns = [t]
	town.staff = {"sh_m1": {"id": "sh_m1", "town": "sh", "role": "miner", "name": "Seth", "wage_copper": 20, "slot": 0}}
	check(town._plan_mine(t, f), "Pax lays out the copper mine (%s)" % str(t["log"].back()))
	var shafts: Array = t["jobs"].filter(func(j): return str(j["kind"]) == "shaft")
	var roads: Array = t["jobs"].filter(func(j): return str(j["kind"]) == "road")
	check(shafts.size() == 3 and int(t["mine"]["sections"]) == 3, "60 m of air: three 20 m sections (%d)" % shafts.size())
	var s1: Dictionary = shafts[0] if not shafts.is_empty() else {}
	check(not s1.is_empty() and is_equal_approx(float(s1["o"][1]), 24.0) and int(s1["yaw"]) == 0 and int(s1["pitch"]) == -12,
		"section 1 starts 1 m under the ground at the vein's head, heads along the vein and dips to 1.2 m under its line (%s)" % str(s1))
	var p2: int = int(shafts[1]["pitch"]) if shafts.size() > 1 else 99
	check(absi(p2 - int(s1.get("pitch", 0))) <= 5, "the next section turns at most 5 degrees (%d)" % p2)
	check(not roads.is_empty() and (s1["after"] as Array).has(str(roads.back()["id"])) and str(roads.back()["id"]).begins_with("sh_mine1_"),
		"the mine road first: section 1 waits for its last piece")
	check(shafts.size() > 1 and (shafts[1]["after"] as Array).has(str(s1["id"])), "each section waits for the one before it")
	var step: float = float(town.cfg.get("roads", {}).get("step_m", 25.0))
	var spur_ok: Callable = func(r): return bool(r.get("spur", false)) and (r["lanes"] as Array).size() == 1 and Vector2(float(r["a"][0]), float(r["a"][1])).distance_to(Vector2(float(r["b"][0]), float(r["b"][1]))) <= step + 0.01
	check(roads.all(spur_ok),
		"the mine road is a one-lane spur in pieces of at most %.0f m (Lane A #2768: one 630 m piece)" % step)
	check(roads.size() < 2 or (roads[1]["after"] as Array).has(str(roads[0]["id"])), "each spur piece waits for the one before it (one worker on the spur)")
	check(not roads.is_empty() and town._roads_done(t), "an open spur does not hold the town's roads-first work (the town has no other road orders)")
	check(town._job_role("shaft") == "miner", "the miners take the shaft orders")
	var rec: Dictionary = town.staff["sh_m1"]
	rec["tools"] = [{"class": "pick", "id": "stone_pickaxe", "uses": 100.0}]
	check(town._role_classes("miner").has("hoe") and town._role_classes("miner").has("shovel"), "the miners keep a hoe (their mine's road) and a shovel (dig pits), as a player needs them")
	rec["tools"].append({"class": "hoe", "id": "wooden_hoe", "uses": 100.0})
	var first: Dictionary = town.take_order(rec)
	check(not roads.is_empty() and str(first.get("id", "")) == str(roads[0]["id"]) and town._tool_kind(rec, first) == "road",
		"a miner with a hoe lays his mine's road first (Lane A #2768 run 4: the road stood open, the miners idle) (%s)" % str(first.get("id", "")))
	if not first.is_empty():
		rec["paid_day"] = town._day(town._now())
		first["workers"] = ["sh_m1"]
		town._credit(t, first)
		town._credit(t, first)
		check(float(rec.get("earned", 0.0)) > 0.0, "he is paid by the piece on his mine's road (%s)" % str(rec.get("earned")))
		town._put_down(t, first, "sh_m1", "test")
	check(town._is_mine_road({"id": "sh_mine2_14", "kind": "road", "spur": true}) and not town._is_mine_road({"id": "sh_mountain_3", "kind": "road", "spur": true}) and not town._is_mine_road({"id": "sh_mine3", "kind": "mine"}),
		"an older save's mine road piece is known by its id")
	town.staff["sh_w1"] = {"id": "sh_w1", "town": "sh", "role": "worker", "name": "Will", "wage_copper": 20, "slot": 1, "tools": [{"class": "hoe", "id": "wooden_hoe", "uses": 100.0}]}
	for r in roads:
		r["state"] = "done"
	s1["deliver"] = true
	var wgot: Dictionary = town.take_order(town.staff["sh_w1"])
	check(str(wgot.get("kind", "")) != "shaft", "a worker never takes a miner's order that carries a pack off (%s)" % str(wgot.get("id", "")))
	if not wgot.is_empty():
		town._put_down(t, wgot, "sh_w1", "test")
	s1.erase("deliver")
	for r in roads:
		r["state"] = "open"
	town.staff.erase("sh_w1")
	s1["workers"] = ["sh_m1"]
	town._shaft_step(t, s1)
	check(str(s1["phase"]) == "timber" and fi.shaft_lays.size() == 1 and int(fi.shaft_lays[0][2]) == -12, "the miner lays section 1 out at its pitch")
	fi.site_need = {"lumber": 20}
	town._shaft_step(t, s1)
	check(bool(s1.get("fetching", false)) and fi.site_need["lumber"] == 20, "no timbers out of the air: he goes to the yard for them")
	var spot: Vector3 = town.work_spot(rec)
	var gy: Vector3 = town._goods_spot(t["yard"], 0)
	check(Vector2(spot.x - gy.x, spot.z - gy.z).length() < 3.0, "his work spot is the yard's goods piles")
	town._shaft_step(t, s1)
	check(int(s1["carry"].get("lumber", 0)) == 20 and int(fi.piles[500]) == 80 and not s1.has("fetching"), "he takes 20 lumber off the yard pile")
	town._shaft_step(t, s1)
	town._shaft_step(t, s1)
	check(str(s1["phase"]) == "dig" and int(fi.site_need["lumber"]) == 0, "back at the section the timbers go in: he digs")
	check(is_equal_approx(float(rec["tools"][0]["uses"]), 100.0), "laying out, fetching and timbering do not wear his pick (#3018 review) (%s)" % str(rec["tools"][0]))
	town._shaft_step(t, s1)
	check((t.get("tunnel", []) as Array).size() == 1 and is_equal_approx(float(t["tunnel"][0]["dug"]), 10.0), "the first dig opens half the section's length for the walkers (%s)" % str(t.get("tunnel")))
	for _i in 5:
		town._shaft_step(t, s1)
	check(fi.shaft_digs == 6 and int(s1["k"]) == 6 and int(s1["pack"].get("41", 0)) == 6 and int(s1["pack"].get("3", 0)) == 3, "the grid: 6 digs, 6 copper ore and 3 stone (%s)" % str(s1["pack"]))
	check(float(rec["tools"][0]["uses"]) < 100.0, "  and each dig wears it (%s)" % str(rec["tools"][0]))
	check(not town._wears_a_step(s1) and not town._wears_a_step({"kind": "pit"}) and not town._wears_a_step({"kind": "mine"}) and town._wears_a_step({"kind": "log"}), "  and the work tick does not wear it again at each step (only the dig does)")
	town._shaft_step(t, s1)
	check(bool(s1.get("deliver", false)) and fi.shaft_done.is_empty(), "the pack goes off before the section is finished")
	s1.erase("deliver")
	s1["pack"] = {}
	check(town._shaft_step(t, s1) == true and str(s1["state"]) == "done" and fi.shaft_done.size() == 1, "the section is finished")
	var o: Array = s1["o"]
	var inside: float = town.tunnel_floor(float(o[0]) + 10.0, float(o[2]), 40.0)
	check(is_equal_approx(inside, float(o[1]) + 10.0 * tan(deg_to_rad(-12.0))), "10 m in, the walkers' feet are on the section's floor (%.2f)" % inside)
	check(town.tunnel_floor(float(o[0]) + 10.0, float(o[2]) + 5.0, 40.0) == 40.0 and town.tunnel_floor(19000.0, 5000.0, 7.0) == 7.0, "beside the tunnel and far off: the ground")
	var at_mouth: float = town.tunnel_floor(float(o[0]) + 0.3, float(o[2]), 25.0)
	check(at_mouth > float(o[1]) and at_mouth < 25.0, "at the mouth the floor blends from the ground (%.2f)" % at_mouth)
	for j in shafts.slice(1):
		j["phase"] = "dig"
		j["k"] = 6
		j["site"] = 950
		j["workers"] = ["sh_m1"]
		town._shaft_step(t, j)
	check(str(f["state"]) == "mined" and not t.has("mine") and (t["mines_done"] as Array).size() == 1, "after the last section the mine closes; the vein is mined")


# Ore vein stage 4: Pax lays a pit over a deposit (layers, sloped walls, the ramp end), the miners dig a layer's grid and carry the pack off, and
# the walkers' floor follows the layers dug.
func _test_pit() -> void:
	var made: Array = _make()
	var town = made[0]
	var fi: FakeItems = FakeItems.new()
	town.items = fi
	var f: Dictionary = {"id": 9, "metal": "tin", "kind": "deposit", "x": 20100.0, "z": 5000.0, "head": [20100.0, 5000.0], "dir": [1.0, 0.0], "length": 0.0,
		"a": 6.0, "b": 4.0, "yaw": 0.0, "top": 1.0, "thick": 3.0, "dist_m": 100, "state": "chosen", "mine": "pit"}
	var t: Dictionary = {"id": "pt", "name": "Pit Town", "x": 20000.0, "z": 5000.0, "staff": ["pt_m1"], "jobs": [], "log": [], "funds_copper": 500, "works": [],
		"finds": [f], "mine": {"find": 9, "kind": "pit", "day": 100},
		"yard": {"x": 19980.0, "z": 5000.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0, "goods": [], "piles": {}}}
	town.towns = [t]
	town.staff = {"pt_m1": {"id": "pt_m1", "town": "pt", "role": "miner", "name": "Ada", "wage_copper": 20, "slot": 0}}
	check(town._mine_kind(f) == "pit" and town._plan_pit(t, f), "a deposit is a pit: Pax lays it out (%s)" % str(t["log"].back()))
	var layers: Array = t["jobs"].filter(func(j): return str(j["kind"]) == "pit")
	check((t.get("drops", []) as Array).is_empty() and not str(t["log"]).contains("no level ground"), "a pit by the yard (under drops.yard_near_m): no drop-off site, its miners carry to the yard (Lane A 37bcd57a: the clay pit 60 m from the yard)")
	t["drops"] = [{"id": 1, "area": 102, "x": 20500.0, "z": 5000.0}]
	t["jobs"].append({"id": "pt_drop1", "kind": "drop", "state": "done"})
	check(town._drop_for(t, layers[0]).is_empty(), "another area's site farther off than the yard: the yard (Lane A 37bcd57a: the nearest site 380 m off)")
	t["drops"][0]["x"] = 20100.0
	check(int(town._drop_for(t, layers[0]).get("id", 0)) == 1, "a site nearer than the yard: that site, as before")
	t.erase("drops")
	t["jobs"].pop_back()
	check(layers.size() == 2 and int(layers[0]["nu"]) * int(layers[0]["nv"]) == 120 and int(layers[1]["nu"]) * int(layers[1]["nv"]) == 50,
		"4 m deep: two layers of 2 m, the lower one cut back by the walls (%s)" % str(layers.map(func(j): return [j["nu"], j["nv"]])))
	check(float(layers[0]["u0"]) < -15.0 and float(layers[1]["u0"]) > float(layers[0]["u0"]) + 6.0, "the ramp end reaches out and falls at 1 in 3")
	check(town._job_role("pit") == "miner" and (layers[1]["after"] as Array).has(str(layers[0]["id"])), "the miners dig the layers one after another")
	var l1: Dictionary = layers[0]
	l1["workers"] = ["pt_m1"]
	town._pit_step(t, l1)
	check(fi.pit_digs.size() == 1 and is_equal_approx(fi.pit_digs[0].y, 9.0) and int(l1["k"]) == 1 and int(l1["pack"].get("41", 0)) == 1,
		"a dig at the first grid point, mid-layer (1 m under the ground); its ore goes in the pack")
	for _i in 119:
		l1.erase("deliver")
		town._pit_step(t, l1)
	l1.erase("deliver")
	l1["pack"] = {}
	check(town._pit_step(t, l1) == true and str(l1["state"]) == "done" and fi.pit_digs.size() == 120, "120 digs and the layer is done")
	var pit: Dictionary = t["pits"][0]
	check(is_equal_approx(town.tunnel_floor(20100.0, 5000.0, 10.0), 8.0) and is_equal_approx(town.tunnel_floor(20107.0, 5000.0, 10.0), 9.2) and town.tunnel_floor(20200.0, 5000.0, 10.0) == 10.0,
		"the walkers' floor: 2 m down in the middle, the wall's slope near the edge, the ground outside (%s)" % str(pit))
	var l2: Dictionary = layers[1]
	l2["k"] = 50
	l2["workers"] = ["pt_m1"]
	town._pit_step(t, l2)
	check(is_equal_approx(town.tunnel_floor(20100.0, 5000.0, 10.0), 6.0) and str(f["state"]) == "mined" and not t.has("mine"), "the last layer: 4 m down in the middle; the pit closes, the deposit is mined")


class FishItems extends FakeItems:
	var traps: Dictionary = {}   # world id -> where (the traps set, and the smoker)
	var catches: Array = [[["perch", 2], ["crab", 1]]]   # each look takes the next row
	var refuse: bool = false   # true: the placing says the water is too shallow

	func crew_fish_trap_set(_kit: String, at: Vector3, _yaw: int, _town: String) -> Dictionary:
		if refuse:
			return {"why": "A Primitive fish trap needs water at least 0.3 m deep."}

		var id: int = 500 + traps.size()
		traps[id] = at
		return {"id": id}

	func crew_item_pos(id: int) -> Vector3:
		return traps.get(id, Vector3.INF)

	func crew_fish_trap_check(_id: int) -> Array:
		return catches.pop_front() if not catches.is_empty() else []

	func crew_in_group(_group: String, item: String) -> bool:
		return item in ["perch", "trout"]

	func crew_recipe(item: String) -> Dictionary:
		return {"needs": [["stick", 10], ["twine", 4]], "gives": 1} if item == "fish_trap" else {}

	func town_item_id(number: int) -> String:
		return str({60: "stick", 70: "perch", 71: "smoked_fish", 72: "crab"}.get(number, "log"))

	func town_item_number(item_id: String) -> int:
		return int({"stick": 60, "perch": 70, "smoked_fish": 71, "crab": 72}.get(item_id, 7))


# T6 town fisher (Town_Trades_Design.md s8 "Fisher"): traps in River Rd's fresh water, spaced, each with a dry shore spot; he makes a trap
# from the yard's sticks and fibre and sets it in person; he looks at each once a day, smokes fish with sea salt at the town smoker and
# carries the rest to the yard's goods piles; a trap that is gone is set again.
func _test_fisher() -> void:
	var town = _make()[0]
	var fi := FishItems.new()
	town.items = fi
	town.cfg["fisher"]["traps"] = 2
	town.cfg["market"]["own_roles"] = []   # his traps and the goods piles here; his own account: test_town_market_food (food plan 3.8)
	fi.water_kind_at = func(x: float, _z: float) -> Dictionary: return {"kind": "river", "depth": 1.0} if x >= 20100.0 and x < 20106.0 else {"kind": "", "depth": 0.0}
	fi.stores = {9: {"stick": 20, "plant_fibre": 30, "sea_salt": 1}}
	var t: Dictionary = {"id": "fs", "staff": ["fs_f"], "jobs": [], "log": [], "funds_copper": 0, "works": [], "places": {"fresh": [20103.0, 5000.0, 2.0]},
		"crates": {"stick": 9, "plant_fibre": 9, "sea_salt": 9}, "yard": {"x": 20000.0, "z": 5000.0, "dir": 0.0, "half_l": 20.0, "half_w": 10.0, "piles": {}, "goods": []}}
	town.towns = [t]
	var rec: Dictionary = {"id": "fs_f", "town": "fs", "role": "fisher", "name": "Tobin"}
	town.staff = {"fs_f": rec}
	var spots: Array = town._trap_spots(t)
	check(spots.size() == 2 and spots.all(func(sp): return float(sp[0]) >= 20100.0 and float(sp[0]) < 20106.0 and (float(sp[2]) < 20100.0 or float(sp[2]) >= 20106.0))
		and Vector2(float(spots[0][0]), float(spots[0][1])).distance_to(Vector2(float(spots[1][0]), float(spots[1][1]))) >= 6.0, "2 trap spots in the river, 6 m apart, each with a dry shore spot (%s)" % str(spots))
	clock = 200.0 * DAY + 9.0 * 3600.0
	var npc: Dictionary = {"id": "fs_f", "pos": Vector3(20100.0, 10.0, 4900.0)}
	var yard_at: Vector3 = town._goods_spot(t["yard"], 0)
	check(town._fisher_plan(t, rec, npc).has("goal"), "no trap yet: he walks to the yard for its goods")

	for k in 2:
		npc["pos"] = yard_at
		town._fisher_plan(t, rec, npc)   # the trap's goods into his hands
		town._fisher_plan(t, rec, npc)   # at the bench (no town centre here: by the yard) he starts it

		if k == 0:
			town._fisher_plan(t, rec, npc)
			check(int(rec.get("kits", 0)) == 0 and bool(rec.get("trap_goods", false)) and rec.has("trap_until"), "NPC same rules: the trap is not made at once; he makes it at the bench (%s)" % str(rec.get("trap_until")))

		clock += float(town.cfg["fisher"].get("make_s", 1200.0))
		town._fisher_plan(t, rec, npc)
		check(int(rec.get("kits", 0)) == 1 and town._fisher_plan(t, rec, npc).has("goal"), "at the yard he makes a trap, then walks to the shore")
		npc["pos"] = Vector3(float(spots[k][2]), 10.0, float(spots[k][3]))
		town._fisher_plan(t, rec, npc)

	check((rec["traps"] as Array).size() == 2 and int(rec["kits"]) == 0 and int(fi.stores[9]["stick"]) == 0 and int(fi.stores[9]["plant_fibre"]) == 6, "2 traps of 10 sticks and 4 twine (12 fibre) each, set at their spots (%s)" % str(fi.stores[9]))
	check(town._fisher_plan(t, rec, npc).is_empty(), "both set today: nothing more to do")
	clock += DAY
	var walk: Dictionary = town._fisher_plan(t, rec, npc)
	npc["pos"] = Vector3(float(spots[0][2]), 10.0, float(spots[0][3]))
	town._fisher_plan(t, rec, npc)
	check(walk.has("goal") and int(rec["catch"].get("perch", 0)) == 2 and int(rec["catch"].get("crab", 0)) == 1, "the next morning he walks to the first trap and takes 2 perch and a crab (%s)" % str(rec.get("catch")))
	npc["pos"] = Vector3(float(spots[1][2]), 10.0, float(spots[1][3]))
	town._fisher_plan(t, rec, npc)
	check((rec["traps"] as Array).all(func(trap): return int(trap["day"]) == town._day(clock)), "the second trap is looked at too (empty)")
	t["fisher_smoker"] = 777
	fi.traps[777] = Vector3(20090.0, 10.0, 5000.0)
	npc["pos"] = yard_at
	town._fisher_plan(t, rec, npc)
	check(int(rec.get("salt", 0)) == 1 and int(rec["catch"].get("perch", 0)) == 2 and not rec["catch"].has("crab") and int(fi.stores[9]["sea_salt"]) == 0,
		"at the yard: the crab goes on the piles; he keeps the perch and takes the one sea salt for the smoker (%s)" % str(rec["catch"]))
	npc["pos"] = fi.traps[777]
	town._fisher_plan(t, rec, npc)
	town._fisher_plan(t, rec, npc)
	check(not rec["catch"].has("smoked_fish") and rec.has("smoke_until"), "NPC same rules: smoking takes the smoker's time; nothing smoked at once")
	clock += float(town.cfg["fisher"].get("smoke_s", 300.0))
	town._fisher_plan(t, rec, npc)
	check(int(rec["catch"].get("smoked_fish", 0)) == 1 and int(rec["catch"].get("perch", 0)) == 1 and int(rec["salt"]) == 0, "at the smoker one perch and the salt make smoked fish (%s)" % str(rec["catch"]))
	npc["pos"] = yard_at
	town._fisher_plan(t, rec, npc)
	check((rec["catch"] as Dictionary).is_empty() and fi.goods_laid.size() == 3 and town._keep_ore(t, "smoked_fish") > 0, "no salt left: the rest goes onto the yard's goods piles, kept from Tom's sale (%s)" % str(fi.goods_laid))
	fi.traps.erase(500)
	town._fisher_plan(t, rec, npc)
	check((rec["traps"] as Array).size() == 1 and int(rec.get("trap_fail_day", -1)) == town._day(clock), "a trap gone: he would make another, but the yard has no sticks left; he tries tomorrow")
	fi.stores[9]["stick"] = 10
	fi.stores[9]["plant_fibre"] = 12
	rec.erase("trap_fail_day")
	town._fisher_plan(t, rec, npc)
	town._fisher_plan(t, rec, npc)
	clock += float(town.cfg["fisher"].get("make_s", 1200.0))
	town._fisher_plan(t, rec, npc)
	fi.refuse = true
	npc["pos"] = Vector3(float(spots[0][2]), 10.0, float(spots[0][3]))
	town._fisher_plan(t, rec, npc)
	check((t["trap_spots"] as Array).size() == 1 and int(rec["kits"]) == 1, "the placing refuses the spot (too shallow): it is dropped and he keeps the trap (%s)" % str(t["trap_spots"]))


# The forage fake: a few harvest plants and the food item numbers (crew_forage_find / crew_forage_take), and FakeGather's loose stones.
class ForageItems extends FakeGather:
	var plants: Array = []   # [key, pos, item, count]; a picked plant leaves the list
	var crew_seeds: Array = []   # the wild seeds of the last pick (server_items.crew_seeds)

	func town_item_id(number: int) -> String:
		return str({53: "raspberries", 54: "potato"}.get(number, super.town_item_id(number)))

	func town_item_number(item_id: String) -> int:
		return int({"raspberries": 53, "potato": 54}.get(item_id, super.town_item_number(item_id)))

	func crew_item_kg(item: String) -> float:
		return float({"raspberries": 0.1, "potato": 0.3, "raspberry_seed": 0.001}.get(item, super.crew_item_kg(item)))

	func crew_forage_find(at: Vector3, r: float, _foods: Array, skip: Array = []) -> Dictionary:
		var best: Array = []

		for p in plants:
			var d: float = Vector2(p[1].x - at.x, p[1].z - at.z).length()

			if d <= r and not skip.has(p[0]) and (best.is_empty() or d < Vector2(best[1].x - at.x, best[1].z - at.z).length()):
				best = p

		return {} if best.is_empty() else {"pos": best[1], "plant": [Vector2i(0, 0), plants.find(best)], "name": "raspberry", "key": best[0], "d": 0.0}

	func crew_forage_take(found: Dictionary, _foods: Array) -> Array:
		for p in plants:
			if str(p[0]) == str(found["key"]):
				plants.erase(p)
				return [p[2], p[3]]

		return []


# Dave 26 Dec 2026: "the smithy with a smelter to be built by day 2". With works.blacksmith.early the yard smithy is laid once the yard is
# set, before the sawmill; without the flag it waits for the sawmill; with no placement (no items) nothing is laid (build_order.gd).
func _test_smithy_day2() -> void:
	var town = TownScript.new()
	town.game_seconds = func(): return clock
	town.ground_height = func(_x, _z): return 10.0
	town.setup(DIR)
	town.cfg["stagger_days_off"] = false   # the whole-town week checks; _test_build_crews checks the staggered week
	town.items = FakeItems.new()
	var yard: Dictionary = {"x": 0.0, "z": 60.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0}
	var t: Dictionary = {"id": "sd", "jobs": [], "works": [], "yard": yard.duplicate()}
	TownScript.BuildOrder.smithy_sites(town, t, false)
	check(str(t.get("blacksmith", {}).get("state", "")) == "site", "the yard smithy is laid once the yard is set, before the sawmill (%s)" % str(t.get("blacksmith", {})))
	var no_items: Dictionary = {"id": "sd2", "jobs": [], "works": [], "yard": yard.duplicate()}
	town.items = null
	TownScript.BuildOrder.smithy_sites(town, no_items, false)
	check(not no_items.has("blacksmith"), "no placement (no items): no smithy site")
	town.items = FakeItems.new()
	town.cfg["works"]["blacksmith"].erase("early")
	var late: Dictionary = {"id": "sd3", "jobs": [], "works": [], "yard": yard.duplicate()}
	TownScript.BuildOrder.smithy_sites(town, late, false)
	late["works"] = ["sawmill"]
	var before_mill: bool = late.has("blacksmith")
	TownScript.BuildOrder.smithy_sites(town, late, false)
	check(not before_mill and late.has("blacksmith"), "no early flag: the smithy waits for the sawmill, as before")
	var smithy_job: Dictionary = {"kind": "build", "works": "blacksmith"}
	town.cfg["works"]["blacksmith"]["early"] = true
	check(TownScript.BuildOrder.early(town, smithy_job) and town._hand_gathered(smithy_job, "stone") and not town._hand_gathered({"kind": "build", "works": "town_hall"}, "stone"),
		"the day-2 smithy's loose stone is gathered by hand, as the camp's; the hall's is not (Lane A 13dca56b: no stone for sale)")
	var camp_up: Dictionary = {"id": "sd4", "jobs": [], "works": [], "yard": yard.duplicate(), "camp": {"state": "placing"}}
	TownScript.BuildOrder.smithy_sites(town, camp_up, false)
	var while_camp: bool = camp_up.has("blacksmith")
	camp_up["camp"]["state"] = "built"
	TownScript.BuildOrder.smithy_sites(town, camp_up, false)
	check(not while_camp and camp_up.has("blacksmith"), "the smithy is laid after the camp stands: both draw on the fire's stone (Lane A 9572333c)")
	var trip_job: Dictionary = {"kind": "build"}
	var trip_rec: Dictionary = {}
	TownScript.BuildOrder.trip_mark(town, trip_job, trip_rec)
	check(float(trip_job.get("step_s", -1.0)) == town._now() and float(trip_rec.get("at_s", -1.0)) == town._now(), "a hand-gathering trip marks the order and the worker for the crew check (Lane A 9572333c)")
	var stock_job: Dictionary = {"kind": "build", "works": "blacksmith", "stock": {"clay": 10}}
	check(town._fetch_spot(t, stock_job, "clay") == Vector3.INF, "the yard not cleared yet: what Tom bought for the day-2 smithy is delivered to the site, not left at the goods end (Lane A cdee3c4b)")
	var crew_job: Dictionary = {"kind": "build", "works": "blacksmith", "prio": 412, "workers": ["c1"]}
	var short_prio: int = TownScript.BuildOrder.take_prio(town, crew_job)
	crew_job["workers"].append("c2")
	check(short_prio < 100 and not TownScript.BuildOrder.crew_wants(town, crew_job) and TownScript.BuildOrder.take_prio(town, crew_job) == 412,
		"the day-2 smithy takes its crew of 2 ahead of River Rd (prio %d), then no more ahead of the roads (Lane A cd7d6bb5)" % short_prio)
	var near_job: Dictionary = {"kind": "build"}
	var reaches: Array = [town._gather_reach(near_job)]

	while TownScript.BuildOrder.widen(town, near_job) and reaches.size() < 6:
		reaches.append(town._gather_reach(near_job))

	check(reaches == [60.0, 120.0, 150.0], "a site gathers near the fire first and looks farther when it finds none, up to fuel_gather_m (%s; Lane A 420f4d7b)" % str(reaches))
	var Turns = load("res://src/stream/gather_turns.gd")
	town._find_frame = -1
	var a1: bool = Turns.my_turn(town, "ta", town._find_frame)
	var b1: bool = Turns.my_turn(town, "tb", town._find_frame)
	Turns._frame = -5   # the next frame
	var a2: bool = Turns.my_turn(town, "ta", town._find_frame)
	var b2: bool = Turns.my_turn(town, "tb", town._find_frame)
	check(a1 and not b1 and not a2 and b2, "one gather search a frame, in turn: the worker who waited goes next, not the first in the staff loop (%s; Lane A 420f4d7b)" % str([a1, b1, a2, b2]))
	town._find_frame = -1
	var site_job: Dictionary = {"kind": "build", "works": "blacksmith", "at": [5.0, 70.0], "stock": {}}
	var fire_t: Dictionary = {"centre": {"stone": [100.0, 0.0]}}
	var site_mid: Vector2 = TownScript.BuildOrder.gather_mid(town, fire_t, site_job)
	TownScript.BuildOrder.drop(town, fire_t, site_job, "stone", 3)
	var hall_mid: Vector2 = TownScript.BuildOrder.gather_mid(town, fire_t, {"kind": "build", "works": "town_hall", "at": [5.0, 70.0]})
	check(site_mid == Vector2(5.0, 70.0) and int(site_job["stock"].get("stone", 0)) == 3 and hall_mid == Vector2(100.0, 0.0),
		"the day-2 smithy gathers round its own site into its site stock; other orders gather round the fire (Lane A 8cc822eb: the fire 180 m off)")
	var bed_job: Dictionary = {"kind": "build", "works": "rcamp11_1_beds", "at": [900.0, 40.0], "stock": {}}
	var bed_mid: Vector2 = TownScript.BuildOrder.gather_mid(town, fire_t, bed_job)
	TownScript.BuildOrder.drop(town, fire_t, bed_job, "straw", 2)
	check(bed_mid == Vector2(900.0, 40.0) and int(bed_job.get("spare", {}).get("straw", 0)) == 2 and int(bed_job["stock"].get("straw", 0)) == 0 and town._fetch_spot(fire_t, bed_job, "straw") == Vector3.INF and TownScript.BuildOrder.drop_spot(town, fire_t, bed_job, "straw") == town._v3(Vector2(900.0, 40.0)),
		"a road camp's beds gather straw round their camp onto the site (spare: no walk to the yard), not round the town fire (live 16460 d148-151: trips 900 m off timed out, 6 hands, no progress)")
	var buy_t: Dictionary = {"id": "bn", "staff": [], "log": []}
	TownScript.BuildOrder.buy_now(town, buy_t, {"kind": "build", "works": "town_hall"})
	var hall_buy: bool = buy_t.has("buy_due")
	TownScript.BuildOrder.buy_now(town, buy_t, {"kind": "build", "works": "blacksmith"})
	check(not hall_buy and int(buy_t.get("buy_due", -1)) == town._day(town._now()) and buy_t.has("buy_reserve"),
		"the day-2 smithy laid: Tom's buy is due today, so its clay comes on his next round (Lane A 739f1cb2); the hall waits for the pay-day buy")
	var walk: Dictionary = {"yard": true}
	var first_on: bool = TownScript.BuildOrder.yard_walk_on(town, buy_t, walk)
	walk["yard_s"] = town._now() - float(town.cfg.get("startup", {}).get("yard_walk_h", 2.0)) * 3600.0 - 60.0
	var late_on: bool = TownScript.BuildOrder.yard_walk_on(town, buy_t, walk)
	check(first_on and not late_on and not bool(walk["yard"]) and (walk["lot"] as Array).is_empty(),
		"Tom gives up the walk to the yard's goods after yard_walk_h (2 game hours) and goes on to the stalls without the lot (Lane A 739f1cb2, 268b151c: the round took a day)")


# The starter-town list (Dave 24 Dec 2026, TOWN_PLAN_REVIEW.md problem 8; coordinator picks): the ladder read from town_list.
func _test_town_list() -> void:
	var made: Array = _make()
	var town = made[0]
	var rows: Array = town.cfg.get("town_list", {}).get("rows", [])
	var rising: bool = rows.size() >= 10

	for i in range(1, rows.size()):
		rising = rising and int(rows[i][1]) > int(rows[i - 1][1])

	check(rising, "the town list's prios rise down the list (%d rows)" % rows.size())
	var names: Array = rows.map(func(r): return str(r[0]))
	check(names.slice(0, 10) == ["blacksmith", "smelter", "town_hall", "inn", "sawmill", "warehouse", "gatherer_shop", "smithy_shop", "kiln", "pavilion"],
		"Dave 26 Dec 2026: the yard smithy and smelter first; then the ladder; the smithy shop and kiln where the smithy stood (%s)" % str(names.slice(0, 10)))
	check(int(town.cfg["works"]["gatherer_shop"]["prio"]) == 451 and int(town.cfg["works"]["blacksmith"]["prio"]) == 412 and int(town.cfg["works"]["smithy_shop"]["prio"]) == 457 and int(town.cfg["works"]["warehouse"]["prio"]) == 445 and int(town.cfg["houses"]["works"]["prio"]) == 470
		and int(town.cfg["works"].get("house_1", {}).get("prio", 0)) == 470 and int(town.cfg["farm"]["prio"]) == 485, "each row's prio is its works' prio at load")
	var old_built: Dictionary = {"id": "os", "works": ["blacksmith"], "blacksmith": {"state": "built", "keep": [], "anchor": [1.0, 2.0, 3.0], "yaw": 90}, "jobs": []}
	town._smithy_shop_split(old_built)
	check(old_built.has("smithy_shop") and old_built.has("blacksmith") and (old_built["works"] as Array).has("smithy_shop"), "a town saved with the shop plan built as its smithy keeps it as both (Dave 26 Dec 2026 split)")
	var old_laid: Dictionary = {"id": "ol", "works": [], "blacksmith": {"state": "placing", "sites": [[5, 0.0, 0.0, 0.0, 0]], "anchor": [1.0, 2.0, 3.0], "yaw": 0}, "jobs": [{"id": "ol_blacksmith_build", "kind": "build", "works": "blacksmith"}]}
	town._smithy_shop_split(old_laid)
	check(old_laid.has("smithy_shop") and not old_laid.has("blacksmith") and str(old_laid["jobs"][0]["works"]) == "smithy_shop", "a shop plan still being laid becomes the smithy shop; the yard smithy is laid fresh")
	var yard_one: Dictionary = {"id": "oy", "works": ["blacksmith"], "blacksmith": {"state": "built", "home": [0.0, 0.0], "yaw": 0}, "jobs": []}
	town._smithy_shop_split(yard_one)
	check(not yard_one.has("smithy_shop"), "a yard smithy is not a shop")


# Tom's ledger, the data side (Dave 24 Dec 2026; TOWN_PLAN_REVIEW.md problem 7): four pages as rows, and the text in the town report.
func _test_ledger_pages() -> void:
	var made: Array = _make()
	var town = made[0]
	var lf: FakeItems = FakeItems.new()
	town.items = lf
	lf.piles = {905: 4}
	town.cfg["pay"]["account"] = true
	var t: Dictionary = {"camp_piles": {"twine": 905}, "id": "lg", "name": "Ledger Town", "x": 20000.0, "z": 5000.0, "staff": ["lg_w"], "log": [], "funds_copper": 412, "town_cost": 14, "works": [], "founded_unix": 1, "hall": null,
		"inventory": {"log": [40, 16], "stick": [3, 21], "straw": [20, 18]},
		"jobs": [{"id": "lg_hall", "kind": "build", "name": "the town hall", "state": "working", "workers": [], "after": [], "prio": 300, "site": 77, "sites": [[78], [79]], "all_sites": 4, "works": "hall"},
			{"id": "lg_inn", "kind": "build", "name": "the inn", "state": "open", "workers": [], "after": [], "prio": 310, "site": -1, "sites": []},
			{"id": "lg_fresh_1", "kind": "road", "name": "River Rd 1", "state": "done", "workers": [], "after": []},
			{"id": "lg_fresh_2", "kind": "road", "name": "River Rd 2", "state": "open", "workers": [], "after": []}],
		"roads": [{"name": "River Rd", "to": "fresh", "points": []}]}
	town.towns = [t]
	town.staff = {"lg_w": {"id": "lg_w", "town": "lg", "name": "Ivo", "role": "worker", "account_copper": 30, "account_in": 63, "account_out": 21, "cashed_out": 12}}
	town._book(t, "sale", "log", 20, "hob", 60)
	var p: Dictionary = town.ledger_pages(t)
	var a: Dictionary = p.get("accounts", {})
	check(int(a.get("funds", 0)) == 412 and int(a.get("accounts_total", 0)) == 30 and int(a.get("town_cost", 0)) == 14 and (a.get("book", []) as Array).size() == 1
		and (a["book"][0] as Array).slice(1) == ["sale", "log", 20, "hob", 60] and (a.get("staff", []) as Array) == [["Ivo", "worker", 30, 63, 21, 12]], "the accounts page: funds, the coin row, the staff account (%s)" % str(a))
	check((p.get("inventory", []) as Array) == [["log", 40, 16, "over"], ["stick", 3, 21, "short"], ["straw", 20, 18, "enough"], ["twine", 4, -1, ""]],
		"the inventory page: short, enough, over; the twine by the fire with no quota (%s)" % str(p.get("inventory")))
	check(int((a.get("totals", {}) as Dictionary).get("sale", 0)) == 60, "totals since the founding: sales 60")
	town._book_balance(t)
	check((t["book"] as Array).size() == 1, "the book balances to the funds: no other row")
	t["funds_copper"] = 427   # a tool sold for 15 with no book row
	town._book_balance(t)
	check((t["book"] as Array).size() == 2 and (t["book"][1] as Array).slice(1) == ["other", "", 0, "", 15], "one other row of +15 balances the book (review #3070) (%s)" % str(t["book"]))
	var bl: Array = p.get("buildings", [])
	check(bl.slice(0, 2) == [["the town hall", "under construction", 1, 4], ["the inn", "planned", 0, 1]] and bl.back() == ["River Rd", "under construction", 1, 2]
		and bl.has([str(town.cfg["works"]["sawmill"].get("name", "sawmill")), "planned", 0, 0]), "the buildings page; the town list's sawmill with no order yet: planned (%s)" % str(bl))
	check((p.get("staff", []) as Array).size() == 1 and str(p["staff"][0][0]) == "Ivo" and str(p["staff"][0][3]) == "camp" and int(p["staff"][0][4]) == 30, "the staff page (%s)" % str(p.get("staff")))
	# The order column says why a person holds no order (Lane A 40-day d1d8c746: 54% "idle" from off-shift hours, days off and duty roles).
	var ledger_clock: float = 100.0 * town.DAY_S + 12.0 * 3600.0   # noon of a work day
	var old_clock: Callable = town.game_seconds
	town.game_seconds = func(): return ledger_clock
	var keeper: Dictionary = {"id": "lg_k", "town": "lg", "name": "Bram", "role": "keeper"}
	var on_day: bool = town._work_day(ledger_clock, t)
	check(town._order_said(t, keeper, {}) == ("the stores" if on_day else "day off") and town._order_said(t, town.staff["lg_w"], {}) == ("" if on_day else "day off"),
		"no order: the Store Master's duty; a worker on shift with nothing is really idle (empty) (%s, %s)" % [town._order_said(t, keeper, {}), town._order_said(t, town.staff["lg_w"], {})])
	ledger_clock = 100.0 * town.DAY_S + 1.0 * 3600.0   # 1 am
	town.game_seconds = func(): return ledger_clock   # a lambda keeps the value it saw when made
	check(town._order_said(t, town.staff["lg_w"], {}) in ["off shift", "day off"] and town._order_said(t, town.staff["lg_w"], {"name": "the town hall"}) == "the town hall",
		"at night a worker is off shift; with an order, its name (%s)" % town._order_said(t, town.staff["lg_w"], {}))
	town.game_seconds = old_clock
	var said: String = town._ledger_said(t)
	check(said.contains("Money by day (Day | sales food | tools | lumber | other | buys and other costs | cash-outs)") and said.contains("| 60 |") and said.contains("Larder: "),
		"the money lines for the Lane A money check: the log sale is other; the larder in portions (%s)" % said.substr(said.find("Money by day")))
	check(said.contains("Tom's ledger, accounts: funds 427") and said.contains("sale | 20 log | hob | +60") and said.contains("the town hall | under construction | 1 of 4"), "the town report shows the pages (funds 427 after the tool sale) (%s)" % said)


# Quotas and the day's mode (Dave 24 Dec 2026: wood quota, then gathering, then a builders' day; TOWN_PLAN_REVIEW.md problem 6).
func _test_quota() -> void:
	var made: Array = _make()
	var town = made[0]
	var fi: FakeItems = FoodItems.new()   # FakeItems, plus raspberries for the food line
	town.items = fi
	town.cfg["quota"] = quota_cfg.duplicate(true)
	town.cfg["quota"]["a_day"] = {"log": 2, "stick": 3}
	town.cfg["quota"]["gather"] = ["stick"]
	town.cfg["quota"]["days"] = 7
	var t: Dictionary = {"id": "qt", "name": "Quota Town", "x": 20000.0, "z": 5000.0, "staff": [], "log": [], "funds_copper": 0, "works": [], "founded_unix": 1, "hall": null,
		"centre": {"stone": [20000.0, 5000.0], "dir": 0.0},
		"yard": {"x": 19980.0, "z": 5000.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0, "goods": ["60"], "piles": {"7": 901, "60": 902}, "pile_order": ["7"]},
		"jobs": [{"id": "qt_log1", "kind": "log", "state": "open", "workers": [], "after": [], "prio": 500, "piles": {"a": 903}},
			{"id": "qt_hall", "kind": "build", "state": "open", "workers": [], "after": [], "prio": 300, "site": 77, "sites": [], "works": "hall"},
			{"id": "qt_yard1", "kind": "yard", "state": "done", "workers": [], "after": []}]}
	town.towns = [t]
	fi.site_need = {"lumber": 12}   # the hall still needs 12 lumber: 2 logs
	fi.piles = {901: 5, 902: 0, 903: 3}
	check(town._log_stock(t) == 8, "logs: 5 on the yard + 3 on the roadside pile")
	check(int(town._builds_need(t, 3).get("log", 0)) == 2, "12 lumber still needed: 2 logs (6 a log)")
	town._quota_day(t)
	check(str(t.get("quota_mode", "")) == "work" and (t["inventory"]["log"] as Array) == [8, 16] and (t["inventory"]["stick"] as Array) == [0, 21],
		"logs 8 of 16 (2 for the hall + 7 days x 2): the loggers work (%s)" % str(t["inventory"]))
	check(not town._quota_held(t, t["jobs"][0]), "the log order is not held")
	town.cfg["forage"] = forage_cfg.duplicate(true)   # Lane A 86907d6e: Tom's inventory page showed no food
	t["staff"] = ["qt_a", "qt_b"]
	(t["yard"]["goods"] as Array).append("1900")   # 600 raspberries (a forage.foods item) on the yard
	t["yard"]["piles"]["1900"] = 904
	fi.piles[904] = 600   # 2,400 kcal: 4 portions of 600 kcal (food plan F1)
	town._quota_day(t)
	var food_row: Array = t["inventory"].get("food", [])
	check(food_row.size() == 2 and int(food_row[0]) == 4 and int(food_row[1]) == int(forage_cfg.get("meal_items", 4)) * 2 * int(forage_cfg.get("trade_larder_days", 3)),
		"Tom's count has a food line: 4 portions (600 kcal each) in the larder against meals for the staff for the larder days (%s)" % str(food_row))
	(t["yard"]["goods"] as Array).erase("1900")
	(t["yard"]["piles"] as Dictionary).erase("1900")
	fi.piles.erase(904)
	town.cfg.erase("forage")
	t["staff"] = []
	t["inventory"].erase("food")
	t["jobs"][0]["workers"] = ["qt_w"]   # a logger on the log order
	fi.piles[901] = 20
	town._quota_day(t)
	var gather: Dictionary = (t["jobs"] as Array).filter(func(j): return str(j["id"]) == "qt_gather").front() if (t["jobs"] as Array).any(func(j): return str(j["id"]) == "qt_gather") else {}
	check(str(t["quota_mode"]) == "gather" and town._quota_held(t, t["jobs"][0]) and not gather.is_empty() and not town._quota_held(t, gather),
		"logs 23 of 16: the log order waits, the gather order opens")
	check((t["jobs"][0]["workers"] as Array).is_empty(), "the mode changed: the logger puts the log order down (review #3069)")
	town.staff["qt_w"] = {"id": "qt_w", "town": "qt", "name": "Ivo", "role": "worker", "paid_day": town._day(town._now())}
	t["jobs"][0]["workers"] = ["qt_w"]
	var took: Dictionary = town.take_order(town.staff["qt_w"])
	check(not (t["jobs"][0]["workers"] as Array).has("qt_w") and str(took.get("id", "")) != "qt_log1", "a held log order in his hands: he puts it down and takes another (%s)" % str(took.get("id", "")))
	for j in t["jobs"]:
		(j["workers"] as Array).erase("qt_w")
	check(town._gather_pick(t, gather) == "stick", "the gather order goes for sticks (0 of 21)")
	t["gather_run"] = 2   # Lane A 86907d6e: sticks never reach their quota; the hall has its own goods
	town._quota_day(t)
	check(str(t["quota_mode"]) == "build", "after 2 gather days with the hall's goods in stock: a builders' day")
	t["quota_mode"] = "gather"
	t["gather_run"] = 1
	check(town._over_quota(t, "log") == 7, "7 logs over quota go on Tom's sale")
	fi.piles[902] = 21
	town._quota_day(t)
	check(str(t["quota_mode"]) == "build" and town._quota_held(t, t["jobs"][0]) and town._quota_held(t, gather) and not town._quota_held(t, t["jobs"][1]),
		"all at quota with the hall open: a builders' day (log and gather wait, the build does not)")
	check(town._gather_pick(t, gather) == "", "nothing under quota: nothing to gather")
	t["jobs"][1]["state"] = "done"
	town._quota_day(t)
	check(str(t["quota_mode"]) == "gather", "no build open: no builders' day; the wood stays held")
	fi.piles[901] = 1
	fi.piles[903] = 0
	town._quota_day(t)
	check(str(t["quota_mode"]) == "work" and not town._quota_held(t, t["jobs"][0]) and town._quota_held(t, gather), "logs under quota again: the loggers cut, the gather order waits")


# Foragers from day 1 (Dave 24 Dec 2026, TOWN_PLAN_REVIEW.md problem 9): two foragers before the yard, food only, to the camp larder by the
# fire; meals from the camp piles first; the order moves to the yard once it is done.
func _test_forage_day1() -> void:
	var made: Array = _make()
	var town = made[0]
	var fi: ForageItems = ForageItems.new()
	town.items = fi
	town.trade = null
	town.cfg["forage"] = forage_cfg.duplicate(true)
	var t: Dictionary = {"id": "fd", "name": "Day One", "x": 20000.0, "z": 5000.0, "staff": [], "jobs": [], "log": [], "funds_copper": 0, "works": [],
		"founded_unix": 1, "hall": null, "centre": {"stone": [20000.0, 5000.0], "dir": 0.0, "half_m": 20.0}}
	town.towns = [t]
	check(int(town.cfg["forage"].get("day1", 0)) == 2 and town._rows_of("gatherer").size() >= 2, "town.json: two foragers on day 1 and two gatherer rows")
	town._hire_gatherer(t)
	town._hire_gatherer(t)
	var job: Dictionary = town._forage_job(t)
	var spot: Vector3 = town._camp_larder_spot(t, 0)
	check(town._role_count(t, "gatherer") == 2 and (t["jobs"] as Array).size() == 1 and not job.is_empty() and Vector2(float(job["at"][0]), float(job["at"][1])).distance_to(Vector2(spot.x, spot.z)) < 0.1,
		"no yard, no coin: Tom hires two foragers and one gathering order at the camp larder (%s)" % str(job.get("at", [])))
	check(absf(Vector2(spot.x - 20000.0, spot.z - 5000.0).length() - 10.0) < 0.1 and absf(spot.z - 5010.0) < 0.1, "the camp larder: 10 m from the stone, at the side away from the hall (%s)" % str(spot))
	var s1: Vector3 = town._camp_larder_spot(t, 1)
	var s2: Vector3 = town._camp_larder_spot(t, 2)
	check(absf(s1.distance_to(spot) - 2.0) < 0.1 and absf(s2.distance_to(spot) - 2.0) < 0.1 and s1.distance_to(s2) > 3.0, "the next piles 2 m each side along the arc")

	if job.is_empty():
		return

	var rec: Dictionary = town.staff[str(t["staff"][0])]
	var id: String = str(rec["id"])
	var npc: Dictionary = {"id": id, "pos": spot}
	fi.plants = [["0,0,1", Vector3(20030.0, 10.0, 5010.0), "raspberries", 12]]
	fi.loose = {901: ["stone", Vector3(20005.0, 10.0, 5010.0), 30]}
	town._find_frame = -1
	town._forage_hand(t, rec, npc, job)
	check(str(job["trips"].get(id, {}).get("key", "")) == "0,0,1", "before the yard he looks for food only (the stone nearer is left)")
	npc["pos"] = Vector3(20030.0, 10.0, 5010.0)
	town._forage_hand(t, rec, npc, job)
	town._find_frame = -1
	town._forage_hand(t, rec, npc, job)
	check(bool(job["trips"][id].get("home", false)), "picked, nothing more near: back to the camp")
	check(town._forage_hand(t, rec, npc, job).has("goal"), "he walks to the camp larder")
	npc["pos"] = spot
	town._forage_hand(t, rec, npc, job)
	check(town._camp_has(t, "raspberries") == 12 and town._larder_count(t) == 12 and not t.has("yard"), "the food lies on the camp larder by the fire: the larder holds 12")
	var w: Dictionary = {"id": "fd_w", "town": "fd", "role": "worker", "purse": 0}
	town._buy_meals(w, 21)
	check(town._camp_has(t, "raspberries") == 12, "12 raspberries (48 kcal) are no day of meals (food plan F1: 2,400 kcal): none eaten")
	town._camp_put(t, "potato", 21)   # 2,415 kcal
	town._buy_meals(w, 21)
	check(town._camp_has(t, "potato") == 0 and town._camp_has(t, "raspberries") == 12 and int(t["funds_copper"]) > 0 and bool(w.get("fed", false)),
		"the day's meals from the camp larder by kcal: 21 potatoes, the pile with the most kcal; the meal copper stays in town (funds %d)" % int(t["funds_copper"]))
	# The yard is done: the order moves there, and new food goes to the yard's piles; the camp piles are eaten first.
	t["yard"] = {"x": 19980.0, "z": 5000.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0, "goods": [], "piles": {}}
	t["jobs"].append({"id": "fd_yard1", "kind": "yard", "state": "done", "at": [19980.0, 5000.0]})
	town._forage_home(t)
	check(absf(float(job["at"][0]) - 19980.0) < 0.1 and absf(float(job["at"][1]) - 5000.0) < 0.1, "the yard is done: the gathering order moves to the yard")
	fi.plants = [["0,0,2", Vector3(19990.0, 10.0, 5000.0), "potato", 20]]
	fi.loose = {}
	job.erase("none_day")
	npc["pos"] = Vector3(19980.0, 10.0, 5000.0)
	town._find_frame = -1
	town._forage_hand(t, rec, npc, job)
	npc["pos"] = Vector3(19990.0, 10.0, 5000.0)
	town._forage_hand(t, rec, npc, job)

	for i in 8:   # nothing more near him of any kind: one look a kind, then home
		town._find_frame = -1
		town._forage_hand(t, rec, npc, job)

		if bool(job["trips"].get(id, {}).get("home", false)):
			break

	npc["pos"] = town._goods_spot(t["yard"], 0)
	town._forage_hand(t, rec, npc, job)
	check(town._yard_count(t, "potato") == 20 and town._camp_has(t, "potato") == 0, "after the yard, the food goes to the yard's piles (yard potatoes %d)" % town._yard_count(t, "potato"))
	town._camp_put(t, "potato", 21)
	town._buy_meals(w, 21)
	check(town._camp_has(t, "potato") == 0 and town._camp_has(t, "raspberries") == 12 and town._yard_count(t, "potato") == 20, "the camp piles are eaten first (camp potatoes %d, yard potatoes %d)" % [town._camp_has(t, "potato"), town._yard_count(t, "potato")])


# The town's gatherer (Dave 22 Dec 2026: the town gathers its own resources; "gatherers probably use hand wagons to walk around and gather up
# sticks, rocks ... everything on the ground that is useful"): his trips, the larder piles and the meals from them, the handcart's load.
func _test_forage() -> void:
	var made: Array = _make()
	var town = made[0]
	var fi: ForageItems = ForageItems.new()
	town.items = fi
	town.trade = null
	town.cfg["forage"] = forage_cfg.duplicate(true)
	town.cfg["forage"]["kinds"] = ["food"]   # food only first; the loose stones with the handcart below
	var t: Dictionary = {"id": "ft", "name": "Food Town", "x": 20000.0, "z": 5000.0, "staff": [], "jobs": [{"id": "ft_yard1", "kind": "yard", "state": "done", "at": [19980.0, 5000.0]}], "log": [], "funds_copper": 500, "works": [],
		"founded_unix": 1, "hall": null, "yard": {"x": 19980.0, "z": 5000.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0, "goods": [], "piles": {}}}
	town.towns = [t]
	town._hire_gatherer(t)
	var job: Dictionary = t["jobs"].back() if not (t["jobs"] as Array).is_empty() else {}
	check((t["staff"] as Array).size() == 1 and str(town.staff[str(t["staff"][0])]["role"]) == "gatherer" and str(job.get("kind", "")) == "forage" and town._job_role("forage") == "gatherer",
		"Tom hires the gatherer and puts the gathering order on the board")

	if (t["staff"] as Array).is_empty() or job.is_empty():
		return

	var rec: Dictionary = town.staff[str(t["staff"][0])]
	var id: String = str(rec["id"])
	var npc: Dictionary = {"id": id, "pos": Vector3(19980.0, 10.0, 5000.0)}
	fi.plants = [["0,0,1", Vector3(20000.0, 10.0, 5000.0), "raspberries", 12], ["0,0,2", Vector3(20010.0, 10.0, 5000.0), "potato", 20], ["0,0,3", Vector3(20400.0, 10.0, 5000.0), "potato", 5]]
	town._find_frame = -1
	check(not town._forage_hand(t, rec, npc, job).get("work", true) and str(job["trips"].get(id, {}).get("key", "")) == "0,0,1", "he picks the nearest food plant from the yard")
	check(town._forage_hand(t, rec, npc, job).has("goal"), "and walks to it")
	npc["pos"] = Vector3(20000.0, 10.0, 5000.0)
	fi.crew_seeds = [["raspberry_seed", 17]]
	check(bool(town._forage_hand(t, rec, npc, job).get("work", false)) and int(job["trips"][id]["bag"].get("raspberries", 0)) == 12
		and int(job["trips"][id]["bag"].get("raspberry_seed", 0)) == 17, "he picks it: 12 raspberries, and its 17 seeds go in his load")
	fi.crew_seeds = []
	job["trips"][id]["bag"].erase("raspberry_seed")   # the rest of this test counts the food alone
	town._find_frame = -1
	town._forage_hand(t, rec, npc, job)
	check(str(job["trips"][id].get("key", "")) == "0,0,2", "the next plant near him, not back to the yard with a light load")
	npc["pos"] = Vector3(20010.0, 10.0, 5000.0)
	town._forage_hand(t, rec, npc, job)
	town._find_frame = -1
	town._forage_hand(t, rec, npc, job)
	check(bool(job["trips"][id].get("home", false)), "7.2 of 20 kg in his arms and nothing more within 30 m: back to the yard")
	check(town._forage_hand(t, rec, npc, job).has("goal"), "he walks to the yard's goods piles")
	npc["pos"] = town._goods_spot(t["yard"], 0)
	town._forage_hand(t, rec, npc, job)
	check(town._yard_count(t, "raspberries") == 12 and town._yard_count(t, "potato") == 20 and town._larder_count(t) == 32 and not job["trips"].has(id), "the food lies on the yard's piles: the larder holds 32")
	town._find_frame = -1
	check(town._forage_hand(t, rec, npc, job).is_empty() and int(job.get("none_day", -1)) == town._day(town._now()) and not job["trips"].has(id),
		"the last plant is 420 m out (gather_m 150): nothing today, no trip left over, he works at the yard")
	check(town._forage_hand(t, rec, npc, job).is_empty() and not town._step_job(t, job), "no new search the same day; the order has no steps")
	check(town._keep_ore(t, "potato") == 200, "Tom keeps 200 of each food off his sales")
	var w: Dictionary = {"id": "ft_w", "town": "ft", "role": "worker", "purse": 0}
	var funds: int = int(t["funds_copper"])
	town._yard_goods(t, str(town.items.town_item_number("potato")), 2)   # 22 potatoes, 2,530 kcal (food plan F1: a day is 2,400 kcal)
	town._buy_meals(w, 21)
	check(int(t["funds_copper"]) == funds + 12 and town._yard_count(t, "potato") == 1 and town._yard_count(t, "raspberries") == 12 and int(w["purse"]) == 9,
		"the day's meals from the larder by kcal (21 potatoes, the pile with the most kcal): 12 of the 16 copper to the town; no kitchen: the outside share stays with the worker (funds +%d, purse %d)" % [int(t["funds_copper"]) - funds, int(w["purse"])])
	town._yard_take(t, "potato", 1)
	town._yard_take(t, "raspberries", 12)
	funds = int(t["funds_copper"])
	town._buy_meals(w, 21)
	check(int(t["funds_copper"]) == funds and int(w["purse"]) == 30, "an empty larder: the meals go to the meal vendor as before")
	# The handcart: loose stones by the hundred-weight, the cart following him.
	town.cfg["forage"]["kinds"] = ["food", "stone"]
	t["works"] = ["handcart"]
	t["handcart"] = {"state": "built", "id": 777}
	fi.wagon_pos = Vector3(19980.0, 10.0, 5000.0)   # the handcart stands (the fake's world id 777)
	job.erase("none_day")
	fi.loose = {901: ["stone", Vector3(19995.0, 10.0, 5000.0), 30]}
	npc["pos"] = Vector3(19980.0, 10.0, 5000.0)
	town._find_frame = -1
	town._forage_hand(t, rec, npc, job)
	town._find_frame = -1
	town._forage_hand(t, rec, npc, job)
	check(int(job["trips"].get(id, {}).get("id", -1)) == 901 and str(job["trips"][id].get("kind", "")) == "stone", "no food in reach: the next kind, a loose stone 15 m out")
	npc["pos"] = Vector3(19995.0, 10.0, 5000.0)
	town._forage_hand(t, rec, npc, job)
	check(int(job["trips"][id]["bag"].get("stone", 0)) == 30 and fi.follows >= 3, "30 stones (60 kg) in the handcart, which follows him (%d follows)" % fi.follows)
	# Lane A 40-day 870be9a0: 74k food items in the larder, 2 of 210 sticks. With full_days of meals in it he goes for the ground goods.
	job["trips"].erase(id)
	job.erase("none_day")
	town.cfg["forage"]["full_days"] = 1
	town._yard_goods(t, str(fi.town_item_number("raspberries")), 600)   # 2,400 kcal: a day of meals (food plan F1b: the keep is in kcal)
	fi.plants = [["0,0,9", Vector3(19985.0, 10.0, 5000.0), "raspberries", 5]]
	fi.loose = {902: ["stone", Vector3(19990.0, 10.0, 5000.0), 10]}
	npc["pos"] = Vector3(19980.0, 10.0, 5000.0)
	town._find_frame = -1
	town._forage_hand(t, rec, npc, job)
	check(int(job["trips"].get(id, {}).get("id", -1)) == 902 and not job["trips"][id].has("key"), "the larder holds a day of meals (full_days 1): he goes for the loose stone 10 m out, not the raspberries 5 m out")

# The town hunter (Town trades design T4a): hired once his shop stands; makes his snares at the bench from the town's twine and sticks; his
# line on the worn trails outside the circle, clear of roads; the round sets and checks the snares; the whole catch goes to the yard.
func _test_hunt() -> void:
	var made: Array = _make()
	var town = made[0]
	var npcs = made[1]
	var fi: FakeItems = FakeItems.new()
	town.items = fi
	town.cfg["market"]["own_roles"] = []   # his round and the goods piles here; his own account and stall: test_town_market_food (food plan 3.8)
	clock = 100.0 * DAY + 9.0 * 3600.0
	var t: Dictionary = {"id": "hu", "name": "Hunt Town", "x": 20000.0, "z": 5000.0, "radius_m": 200.0, "staff": ["hu_m"], "log": [], "funds_copper": 1000, "works": [], "hall": {"x": 20000.0, "z": 5010.0},
		"centre": {"stone": [20000.0, 5000.0]}, "yard": {"x": 20050.0, "z": 5000.0, "dir": 0.0, "half_l": 15.0, "half_w": 10.0}, "kit": {"twine": 6}, "founded_unix": 0, "camp_piles": {"stick": 1},
		"jobs": [{"kind": "road", "a": [20000.0, 5000.0], "b": [20600.0, 5000.0]}]}
	fi.piles[1] = 4   # 4 sticks on the camp pile
	town.towns = [t]
	town.staff = {"hu_m": {"id": "hu_m", "town": "hu", "role": "manager", "name": "Tom", "wage_copper": 27, "slot": 0}}
	t["kit"] = {}   # no stock while the line is looked for (the snares made below)
	fi.trail_cells = func(_c, _r, _lo): return []
	var hrec: Dictionary = {"id": "hu_h", "town": "hu", "role": "hunter", "name": "Garr", "slot": 1}
	town.hunt.plan(t, hrec, {"id": "hu_h", "pos": Vector3(20000.0, 10.0, 5000.0)})
	check((hrec["hunt"]["line"] as Array).is_empty(), "no worn trail yet: no line")
	fi.trail_cells = func(_c, _r, _lo): return [[Vector2(20300.0, 5100.0), 0.7]]
	town.hunt.plan(t, hrec, {"id": "hu_h", "pos": Vector3(20000.0, 10.0, 5000.0)})
	check((hrec["hunt"]["line"] as Array).is_empty(), "the same day: not looked for again")
	clock += DAY
	town.hunt.plan(t, hrec, {"id": "hu_h", "pos": Vector3(20000.0, 10.0, 5000.0)})
	check((hrec["hunt"]["line"] as Array).size() == 1, "the next day the worn trail gives the line")
	clock -= DAY
	t["kit"] = {"twine": 6}
	fi.trail_cells = func(_c, _r, _lo): return [[Vector2(20100.0, 5100.0), 0.9], [Vector2(20300.0, 5010.0), 0.8], [Vector2(20300.0, 5100.0), 0.7], [Vector2(20305.0, 5100.0), 0.6], [Vector2(20000.0, 5400.0), 0.5]]
	var line: Array = town.hunt.line_spots(t)
	check(line == [[20300.0, 5100.0, 0], [20000.0, 5400.0, 0]], "the line: worn cells outside the circle, 20 m clear of the road, 15 m apart, in walking order (%s)" % str(line))
	town._hire_trade(t, "hunter", "hunt")
	check(not town._has_role(t, "hunter"), "no hunter before his shop stands")
	t["works"] = ["hunter_shop"]
	town._hire_trade(t, "hunter", "hunt")
	check(town._has_role(t, "hunter"), "his shop stands and the funds hold 3 days of wages: Tom hires the hunter")
	var id: String = str(t["staff"].back())
	var rec: Dictionary = town.staff[id]
	rec["paid_day"] = town._day(town._now())
	var npc: Dictionary = {"id": id, "pos": town._bench_seat(t, rec)}
	var p: Dictionary = town.hunt.plan(t, rec, npc)
	check(p.has("goal") and int(t["kit"]["twine"]) == 3 and fi.piles[1] == 4 and town.hunt._fetch_for(rec["hunt"]) == "snare",
		"NPC same rules: the snare's 3 twine off the kit; to the stick pile by the fire for its 2 sticks, not from afar (%s, %s)" % [str(p), str(t["kit"])])
	npc["pos"] = town._camp_pile_spot(t, "stick")
	p = town.hunt.plan(t, rec, npc)
	check(fi.piles[1] == 2 and rec["hunt"].has("make_until") and p.has("goal"), "at the pile he takes the 2 sticks, then to the bench (%s)" % str(p))
	npc["pos"] = town._bench_seat(t, rec)
	p = town.hunt.plan(t, rec, npc)
	check(p.get("work", false), "at the bench he makes the snare")
	clock += 1300.0
	town.hunt.plan(t, rec, npc)
	town.hunt.plan(t, rec, npc)
	npc["pos"] = town._camp_pile_spot(t, "stick")
	town.hunt.plan(t, rec, npc)
	npc["pos"] = town._bench_seat(t, rec)
	clock += 1300.0
	town.hunt.plan(t, rec, npc)
	check(int(rec["hunt"]["held"]) == 2 and int(t["kit"]["twine"]) == 0, "two snares made; no stock for more (%s)" % str(rec["hunt"]))
	p = town.hunt.plan(t, rec, npc)
	check(p.has("goal"), "then he walks his line")
	npc["pos"] = Vector3(20300.0, 10.0, 5100.0)
	town.hunt.plan(t, rec, npc)
	npc["pos"] = Vector3(20000.0, 10.0, 5400.0)
	town.hunt.plan(t, rec, npc)
	check(fi.snares.size() == 2 and int(rec["hunt"]["held"]) == 0 and int(rec["hunt"]["round_day"]) == 100, "both snares set in person; the round is done for the day")
	var first: int = int(rec["hunt"]["line"][0][2])
	fi.snares[first] = 88
	clock += DAY
	rec["paid_day"] = town._day(town._now())
	npc["pos"] = Vector3(20300.0, 10.0, 5100.0)
	town.hunt.plan(t, rec, npc)
	check(int(rec["hunt"]["pack"]["88"]) == 1 and is_equal_approx(float(rec.get("earned", 0.0)), 0.0), "next day the snare holds a catch: he takes it whole; no piece pay (own account, food plan 3.8) (%s)" % str(rec.get("earned")))
	npc["pos"] = Vector3(20000.0, 10.0, 5400.0)
	town.hunt.plan(t, rec, npc)
	p = town.hunt.plan(t, rec, npc)
	check(p.has("goal"), "the round done: to the yard with the catch")
	npc["pos"] = Vector3(20050.0, 10.0, 5000.0)
	town.hunt.plan(t, rec, npc)
	check((rec["hunt"]["pack"] as Dictionary).is_empty() and (t["yard"]["goods"] as Array).has("88"), "the catch is on the yard's goods pile (%s)" % str(t["yard"]))
	check(not town.run_watch.has(id), "back by the town: the runs round him are no longer worked out for him")
	# NPC same rules: a catch too heavy for his pack waits on a pile by the snare; he takes it on his next visit there.
	fi.snares[first] = 88
	rec["weight"] = 1.0   # a 0.7 kg carry limit: the catch does not fit
	var sn_at: Vector3 = Vector3(20300.0, 10.0, 5100.0)
	town.hunt._at_spot(t, rec, rec["hunt"], rec["hunt"]["line"][0], sn_at)
	check(not (rec["hunt"]["pack"] as Dictionary).has("88") and (rec["hunt"].get("left", []) as Array).size() == 1, "a catch too heavy for him: on a pile by the snare (%s)" % str(rec["hunt"].get("left")))
	rec.erase("weight")
	town.hunt._at_spot(t, rec, rec["hunt"], rec["hunt"]["line"][0], sn_at)
	check(int(rec["hunt"]["pack"].get("88", 0)) == 1 and (rec["hunt"].get("left", []) as Array).is_empty(), "the next visit: he carries it")
	rec["hunt"]["pack"] = {}
	fi.run_distance = func(_x, _z, _kind): return INF   # far from any player: the runs there not worked out yet
	clock += DAY
	rec["paid_day"] = town._day(town._now())
	npc["pos"] = Vector3(20300.0, 10.0, 5100.0)
	var i0: int = int(rec["hunt"]["i"])
	town.hunt.plan(t, rec, npc)
	check(int(rec["hunt"]["i"]) == i0 and town.run_watch.has(id), "the runs at the spot not worked out: he waits there, and they are worked out round him")
	fi.run_distance = func(_x, _z, _kind): return 3.0
	town.hunt.plan(t, rec, npc)
	check(int(rec["hunt"]["i"]) == i0 + 1, "worked out: he checks the snare")
	# Town audit #4: the town grows past a snare; he takes it up in person (its catch first) and a new spot outside the circle joins the line.
	rec["hunt"]["pack"] = {}
	var inner: int = int(rec["hunt"]["line"][0][2])
	fi.snares[inner] = 88
	t["radius_m"] = 350.0
	fi.trail_cells = func(_c, _r, _lo): return [[Vector2(20300.0, 5100.0), 0.9], [Vector2(20000.0, 4500.0), 0.8]]
	npc["pos"] = Vector3(20000.0, 10.0, 5400.0)
	var held0: int = int(rec["hunt"].get("held", 0))
	p = town.hunt.plan(t, rec, npc)
	var lh: Dictionary = rec["hunt"]
	check(p.has("goal") and (lh["up"] as Array).size() == 1 and (lh["line"] as Array).size() == 2 and not (lh["line"] as Array).any(func(q): return int(q[2]) == inner) \
		and (lh["line"] as Array).any(func(q): return is_equal_approx(float(q[0]), 20000.0) and is_equal_approx(float(q[1]), 4500.0)) and fi.snares.has(inner),
		"the town grew past a snare: it leaves the line, goes on his take-up list, a new spot outside joins; he walks there first (%s)" % str(lh))
	npc["pos"] = Vector3(20300.0, 10.0, 5100.0)
	town.hunt.plan(t, rec, npc)
	check(not fi.snares.has(inner) and int(lh["held"]) == held0 + 1 and int(lh["pack"].get("88", 0)) == 1 and (lh["up"] as Array).is_empty(),
		"at the snare he takes its catch, then takes it up by hand: the snare back in his hands (%s)" % str(lh))
	town.hunt.plan(t, rec, npc)
	check((lh.get("up", []) as Array).is_empty() and is_equal_approx(float(lh["line_r"]), 350.0), "the same circle: nothing more to take up")
	fi.snares[900] = 0   # a pit cover he set over an old hole (not dug): its kit comes back, as for a player
	lh["pits"] = [[20010.0, 5400.0, 900, 10.0]]
	var kits0: int = int(lh.get("pit_kits", 0))
	var held1: int = int(lh["held"])
	t["radius_m"] = 450.0
	npc["pos"] = Vector3(20000.0, 10.0, 5400.0)
	town.hunt.plan(t, rec, npc)
	npc["pos"] = Vector3(20010.0, 10.0, 5400.0)
	town.hunt.plan(t, rec, npc)
	check(not fi.snares.has(900) and int(lh["pit_kits"]) == kits0 + 1 and int(lh["held"]) == held1 + 1 and (lh["pits"] as Array).is_empty(),
		"the circle grows again: the snare and the pit cover inside it taken up in person; both kits back in his hands (%s)" % str(lh))
	npcs.npcs.erase(id)


# The hunter's spiked pits and tracking (Town trades design T4c): a pit spot on a deer run, the leaves picked by hand, the kit made from the town's
# stock, the pit set; a deer killed in it dressed where it lies; a new cover set over the same hole; Tracking grows on a run.
# Scouting (Lane A #2815: no worn grass near the town, the hunter stood all day): with no worn trail he walks out past the circle, the runs
# round him worked out, and takes his snare spots from the rabbit runs and a pit spot from the deer runs there.
func _test_hunt_scout() -> void:
	var town = _make()[0]
	var fi: PitItems = PitItems.new()
	town.items = fi
	clock = 100.0 * DAY + 9.0 * 3600.0
	var t: Dictionary = {"id": "hs", "name": "Scout Town", "x": 20000.0, "z": 5000.0, "radius_m": 200.0, "staff": [], "log": [], "funds_copper": 1000, "works": ["hunter_shop"], "hall": {"x": 20000.0, "z": 5010.0},
		"centre": {"stone": [20000.0, 5000.0]}, "founded_unix": 0, "jobs": []}
	town.towns = [t]
	town.staff = {}
	fi.trail_cells = func(_c, _r, _lo): return []
	fi.run_points = func(c: Vector2, _r, kind): return [c + Vector2(10.0, 0.0), c + Vector2(30.0, 0.0), c + Vector2(50.0, 5.0)] if kind == 0 else [c + Vector2(0.0, 40.0)]
	town._hire_trade(t, "hunter", "hunt")
	var id: String = str(t["staff"].back())
	var rec: Dictionary = town.staff[id]
	rec["paid_day"] = 100
	var npc: Dictionary = {"id": id, "pos": town._v3(Vector2(20000.0, 5000.0))}
	var p: Dictionary = town.hunt.plan(t, rec, npc)
	var h: Dictionary = rec["hunt"]
	var to: Vector2 = Vector2(float(h["scout_at"][0]), float(h["scout_at"][1]))
	check(p.has("goal") and is_equal_approx(to.distance_to(Vector2(20000.0, 5000.0)), 350.0) and town.run_watch.has(id), "no worn trail: he walks out 150 m past the circle to scout, the runs round him worked out (%s)" % str(to))
	npc["pos"] = town._v3(to)
	town.hunt.plan(t, rec, npc)
	check((h["line"] as Array).size() == 3 and (h["pits"] as Array).size() == 1 and not h.has("scout_at"), "there: snare spots on the rabbit runs, a pit spot on a deer run (%s, %s)" % [str(h["line"]), str(h["pits"])])
	p = town.hunt.plan(t, rec, npc)
	check(p.has("goal") or p.get("work", false), "then he works his new line (%s)" % str(p))
	fi.run_points = func(_c, _r, _kind): return []
	rec["hunt"] = {}
	h = rec["hunt"]
	for _k in 8:
		town.hunt.plan(t, rec, npc)

		if h.has("scout_at"):
			npc["pos"] = town._v3(Vector2(float(h["scout_at"][0]), float(h["scout_at"][1])))
	check(int(h.get("scout_n", 0)) == 3 and int(h.get("scout_k", 0)) == 3 and town.hunt.plan(t, rec, npc).get("goal", Vector3.ZERO) != Vector3.ZERO,
		"no runs anywhere: 3 headings tried, then he goes home for the day (%s)" % str(h))
	# A deer run only: the pit is kept and he scouts again for a line (gate review #2871), with no second pit.
	clock += DAY
	rec["paid_day"] = 101
	fi.run_points = func(c: Vector2, _r, kind): return [] if kind == 0 else [c + Vector2(0.0, 40.0)]
	rec["hunt"] = {}
	h = rec["hunt"]
	town.hunt.plan(t, rec, npc)
	npc["pos"] = town._v3(Vector2(float(h["scout_at"][0]), float(h["scout_at"][1])))
	town.hunt.plan(t, rec, npc)
	var pits_then: int = (h["pits"] as Array).size()
	town.hunt.plan(t, rec, npc)
	check(pits_then == 1 and h.has("scout_at") and (h["pits"] as Array).size() == 1, "a deer run but no rabbit run: one pit, and he scouts on for his snare line (%s)" % str(h))
	# A point not reached in scout_walk_s: the next heading.
	clock += float(town.cfg["hunt"]["scout_walk_s"]) + 1.0
	var n0: int = int(h["scout_n"])
	npc["pos"] = town._v3(Vector2(20000.0, 5000.0))
	town.hunt.plan(t, rec, npc)
	check(int(h["scout_n"]) == n0 + 1 and not h.has("scout_at"), "a scout point not reached in time is passed over")
	# A town circle as wide as a day's walk: no scouting past it.
	t["radius_m"] = 700.0
	rec["hunt"] = {}
	check(not town.hunt.plan(t, rec, npc).has("goal") or not (rec["hunt"] as Dictionary).has("scout_at"), "the circle reaches day_m: he does not walk more than a day out (%s)" % str(rec["hunt"]))
	t["radius_m"] = 200.0


func _test_hunt_pits() -> void:
	var made: Array = _make()
	var town = made[0]
	var fi: PitItems = PitItems.new()
	town.items = fi
	clock = 100.0 * DAY + 9.0 * 3600.0
	var t: Dictionary = {"id": "hp", "name": "Pit Town", "x": 20000.0, "z": 5000.0, "radius_m": 200.0, "staff": ["hp_m"], "log": [], "funds_copper": 1000, "works": ["hunter_shop"], "hall": {"x": 20000.0, "z": 5010.0},
		"centre": {"stone": [20000.0, 5000.0]}, "yard": {"x": 20050.0, "z": 5000.0, "dir": 0.0, "half_l": 15.0, "half_w": 10.0}, "kit": {"twine": 13}, "camp_piles": {"stick": 1, "stone": 2},
		"founded_unix": 0, "jobs": []}
	fi.piles[1] = 35   # sticks for one snare (2), one pit (32) and his knife (1)
	fi.piles[2] = 2   # stones: 1 for his knife (recipes.json stone_knife), 1 the shovel keeps
	town.towns = [t]
	town.staff = {"hp_m": {"id": "hp_m", "town": "hp", "role": "manager", "name": "Tom", "wage_copper": 27, "slot": 0}}
	fi.trail_cells = func(_c, _r, _lo): return [[Vector2(20300.0, 5000.0), 0.9], [Vector2(20400.0, 5000.0), 0.8]]
	fi.loose = {1: ["leaves", Vector3(20410.0, 10.0, 5000.0), 1500], 2: ["leaves", Vector3(20420.0, 10.0, 5000.0), 1500]}
	town._hire_trade(t, "hunter", "hunt")
	var id: String = str(t["staff"].back())
	var rec: Dictionary = town.staff[id]
	rec["paid_day"] = 100
	town.cfg["hunt"]["snares"] = 1
	var npc: Dictionary = {"id": id, "pos": town._bench_seat(t, rec)}
	town.hunt.plan(t, rec, npc)
	var h: Dictionary = rec["hunt"]
	check(h["line"] == [[20300.0, 5000.0, 0]] and h["pits"] == [[20400.0, 5000.0, 0, 0.0]], "one snare spot, one pit spot on the deer run, 15 m apart (%s, %s)" % [str(h["line"]), str(h.get("pits"))])
	npc["pos"] = town._camp_pile_spot(t, "stick")
	town.hunt.plan(t, rec, npc)
	npc["pos"] = town._bench_seat(t, rec)
	clock += 1300.0
	town.hunt.plan(t, rec, npc)
	check(int(h.get("held", 0)) == 1, "the snare made first (its sticks fetched at the pile)")
	var p: Dictionary = town.hunt.plan(t, rec, npc)
	check(p.has("goal") and int(t["kit"]["twine"]) == 10, "then to the forest floor by the pit for its leaves (%s)" % str(p))

	for _i in 4:
		npc["pos"] = (town.hunt._leaf_at[id]["pos"] as Vector3) if town.hunt._leaf_at.has(id) else npc["pos"]
		town.hunt.plan(t, rec, npc)

	check(int(h.get("leaves", 0)) >= 2000 or h.has("pit_until"), "2000 leaves picked by hand (%s)" % str(h.get("leaves")))
	npc["pos"] = town._bench_seat(t, rec)
	p = town.hunt.plan(t, rec, npc)
	check(p.has("goal") and int(fi.piles[1]) == 33 and town.hunt._fetch_for(h) == "pit", "the kit's twine off the kit; to the stick pile for 33 sticks (%s)" % str(p))
	npc["pos"] = town._camp_pile_spot(t, "stick")
	p = town.hunt.plan(t, rec, npc)
	check(int(fi.piles[1]) == 0 and int(fi.piles[2]) == 2 and p.has("goal"), "the sticks taken at their pile; then to the stone pile")
	npc["pos"] = town._camp_pile_spot(t, "stone")
	town.hunt.plan(t, rec, npc)
	npc["pos"] = town._bench_seat(t, rec)
	town.hunt.plan(t, rec, npc)
	check(h.has("pit_until") and int(t["kit"]["twine"]) == 0 and int(fi.piles[1]) == 0 and int(fi.piles[2]) == 1 and str(rec.get("knife", "")) == "stone_knife",
		"the kit made at the bench: 10 twine, 32 sticks (30 and the shovel); his stone knife first (1 stone, 1 stick); the shovel's stone kept")
	clock += 3700.0
	town.hunt.plan(t, rec, npc)
	check(int(h.get("pit_kits", 0)) == 1, "a spiked pit trap in his hands")
	npc["pos"] = Vector3(20300.0, 10.0, 5000.0)
	town.hunt.plan(t, rec, npc)
	npc["pos"] = Vector3(20400.0, 10.0, 5000.0)
	town.hunt.plan(t, rec, npc)
	var cover: int = int(h["pits"][0][2])
	check(cover > 0 and fi.covers.has(cover) and int(h["pit_kits"]) == 0 and int(h["round_day"]) == 100, "the pit set on the round (it digs its own hole)")
	check(float(rec["skills"].get("tracking", {}).get("p", 0.0)) > 0.0, "a round on a run trains his Tracking, a player record (NPC_NEEDS_PLAN N3) (%s)" % str(rec["skills"].get("tracking")))
	fi.covers[cover][1] = "deer"
	clock += DAY
	rec["paid_day"] = 101
	npc["pos"] = Vector3(20300.0, 10.0, 5000.0)
	town.hunt.plan(t, rec, npc)
	npc["pos"] = Vector3(20400.0, 10.0, 5000.0)
	town.hunt.plan(t, rec, npc)
	var pack: Dictionary = h["pack"]
	check(int(pack.get("90", 0)) >= 8 and int(pack.get("96", 0)) >= 1 and int(h["pits"][0][2]) == 0, "a deer in the pit: dressed where it lies, the cover is gone (%s)" % str(pack))
	check(rec.has("knife_uses") and str(rec.get("knife", "")) == "stone_knife", "NPC same rules: dressed with his stone knife in hand, which wears (%s uses left)" % str(rec.get("knife_uses")))
	# NPC same rules: his pack takes only what his carry limit allows; the rest waits on a pile by the pit for a later visit.
	var pack_was: Dictionary = pack.duplicate()
	pack.clear()
	fi.covers[999] = [10.0, "deer"]
	var pit_at: Vector3 = Vector3(20400.0, 10.0, 5000.0)
	rec["weight"] = 5.0   # a 3.5 kg carry limit
	town.hunt._at_pit(t, rec, h, [20400.0, 5000.0, 999, 10.0], pit_at)
	var cc: Dictionary = CarryRules.load_config()
	check(not (h.get("left", []) as Array).is_empty() and town.hunt._pack_kg(h["pack"], cc) <= 3.5 + 0.001,
		"a deer too heavy for his pack: %.2f kg in it, the rest on a pile by the pit (%s)" % [town.hunt._pack_kg(h["pack"], cc), str(h.get("left"))])
	var rot_row: Array = (h["left"] as Array)[0]
	fi.pile_was[int(rot_row[0])] = 1   # one leftover pile rotted into another item
	rec["weight"] = 75.0
	town.hunt._pick_left(t, rec, h, pit_at)
	check(not (h.get("left", []) as Array).has(rot_row) and int(fi.piles[int(rot_row[0])]) > 0, "a rotted pile: not taken as its old item; off his list")
	fi.pile_was.erase(int(rot_row[0]))
	(h["left"] as Array).append(rot_row)   # back for the pick-up check below
	town.hunt._pick_left(t, rec, h, pit_at)
	check((h.get("left", []) as Array).is_empty() and int(h["pack"].get("90", 0)) >= 8, "the next visit: the rest from the pile into his pack (%s)" % str(h["pack"]))
	pack = h["pack"]
	pack.merge(pack_was)
	rec.erase("weight")
	var bronze: Dictionary = {"knife": "bronze_knife", "knife_uses": 10.0}
	check(town.hunt.knife_blows(town, {}, 4, {"bronze": 1.5}) == 0 and town.hunt.knife_blows(town, bronze, 4, {"bronze": 1.5}) == 3 and is_equal_approx(float(bronze["knife_uses"]), 7.0),
		"no knife: nothing dressed; a bronze knife: 4 blows / 1.5 = 3, 3 uses off, as a player's (carcass.json knife_speed)")
	bronze["knife_uses"] = 2.0
	town.hunt.knife_blows(town, bronze, 4, {"bronze": 1.5})
	check(not bronze.has("knife"), "a worn-out knife is gone")
	var knife_was: String = str(rec["knife"])
	rec.erase("knife")
	h["pit_kits"] = 1
	h["pits"][0][2] = cover
	var kits_was: int = int(h["pit_kits"])
	var stones: int = town.hunt._have(t, "stone")

	if stones < 2:
		town.hunt._at_pit(t, rec, h, h["pits"][0], Vector3(20400.0, 10.0, 5000.0))
		check(int(h["pits"][0][2]) == cover and int(h["pit_kits"]) == kits_was and not rec.has("knife"), "no knife and no stone for one: the body stays in the pit; no second cover over it")

	fi.piles[2] = int(fi.piles[2]) + 2
	fi.piles[1] = int(fi.piles[1]) + 1
	npc["pos"] = town._bench_seat(t, rec)
	(h["pits"] as Array).append([20500.0, 5000.0, 0, 0.0])   # a second pit with no cover: the knife still comes first (no kit stock, no leaves)
	h["pit_kits"] = 0   # no kit in hand, so the open pit wants one
	kits_was = 0
	var kp: Dictionary = town.hunt._make_pit(t, rec, npc, h, town.cfg["hunt"])
	check(kp.has("goal") and town.hunt._fetch_for(h) == "knife" and not rec.has("knife"), "a body in his pit, no knife: to the piles by the fire for a stone knife's goods (%s)" % str(kp))
	npc["pos"] = town._camp_pile_spot(t, "stone")
	town.hunt._make_pit(t, rec, npc, h, town.cfg["hunt"])
	npc["pos"] = town._camp_pile_spot(t, "stick")
	kp = town.hunt._make_pit(t, rec, npc, h, town.cfg["hunt"])
	check(kp.is_empty() and str(rec.get("knife", "")) == "stone_knife" and not h.has("fetch") and not h.has("pit_until") and int(h["pit_kits"]) == kits_was,
		"his stone knife made from 2 stones and 1 stick taken at their piles; no pit kit made")
	(h["pits"] as Array).pop_back()
	# A pile run short mid-fetch: all he took goes back, the kit's twine too.
	t["kit"]["twine"] = 3
	fi.piles[1] = int(fi.piles[1]) + 2
	var sticks_was: int = int(fi.piles[1])
	var line_was: Array = (h["line"] as Array).duplicate(true)
	var held_was: int = int(h.get("held", 0))
	h["held"] = 0
	h["line"][0][2] = 0
	h["fetch"] = {"for": "snare", "rows": [["stick", 2], ["stone", 5]], "got": [], "kit": 3}
	t["kit"]["twine"] = 0
	npc["pos"] = town._camp_pile_spot(t, "stick")
	town.hunt._make_snares(t, rec, npc, h, town.cfg["hunt"])
	check(int(fi.piles[1]) == sticks_was - 2, "the sticks taken at their pile")
	npc["pos"] = town._camp_pile_spot(t, "stone")
	var sp: Dictionary = town.hunt._make_snares(t, rec, npc, h, town.cfg["hunt"])
	check(sp.is_empty() and not h.has("fetch") and int(fi.piles[1]) == sticks_was and int(t["kit"]["twine"]) == 3 and not h.has("make_until"),
		"the stone pile short: the sticks go back on their pile, the 3 twine back to the kit; nothing made")
	h["line"] = line_was
	h["held"] = held_was

	rec["knife"] = knife_was
	h["pit_kits"] = 0
	npc["pos"] = Vector3(20050.0, 10.0, 5000.0)
	town.hunt.plan(t, rec, npc)
	check((h["pack"] as Dictionary).is_empty() and town._yard_count(t, "raw_meat") >= 8, "the meat, fat and hide to the yard")
	town.hunt.pit_spots(t, [], 1)
	fi.run_m = 9.0
	check(town.hunt.pit_spots(t, [], 1).is_empty(), "no deer run near the worn trail: no pit spot")
	# No player near (gate review #2815): the runs there are not worked out (INF). The spot is one to look at; no kit is made for it; at the
	# spot, with the runs worked out round him, a deer run keeps it and none drops it.
	fi.run_m = INF
	var look: Array = town.hunt.pit_spots(t, [], 1)
	check(look.size() == 1 and (look[0] as Array).size() == 5, "runs not worked out: the spot is one to look at (%s)" % str(look))
	var h2: Dictionary = {"pits": look.duplicate(true)}
	check(town.hunt._make_pit(t, rec, npc, h2, town.cfg["hunt"]).is_empty(), "no pit kit for a spot still to look at")
	fi.run_m = 2.0
	town.hunt._at_pit(t, rec, h2, h2["pits"][0], Vector3(20300.0, 10.0, 5000.0))
	var kept: bool = (h2["pits"][0] as Array).size() == 4
	var spot2: Array = [20300.0, 5000.0, 0, 0.0, 1]
	fi.run_m = 9.0
	town.hunt._at_pit(t, rec, h2, spot2, Vector3(20300.0, 10.0, 5000.0))
	check(kept and int(spot2[4]) == 2 and int(h2["pits_day"]) == -1, "worked out round him: on a deer run the spot is kept; off one it is dropped (%s)" % str(spot2))
	fi.run_m = INF
	fi.trail_cells = func(_c, _r, _lo): return [[Vector2(20300.0, 5000.0), 0.9]]
	check(town.hunt.pit_spots(t, h2["no_run"], 1).is_empty() and h2["no_run"] == [[20300.0, 5000.0]], "a spot found with no deer run is not picked again, though its runs read INF again (%s)" % str(h2.get("no_run")))



# The town butcher (Town trades design T4b): hired once his shop stands; fetches the whole game from the yard, dresses it at his shop
# (carcass.json parts), roasts the raw meat at the town fire, and carries the parts and the roast meat back to the yard's goods piles.
func _test_butcher() -> void:
	var made: Array = _make()
	var town = made[0]
	var fi: ButchItems = ButchItems.new()
	town.items = fi
	clock = 100.0 * DAY + 9.0 * 3600.0
	var t: Dictionary = {"id": "bu", "name": "Butch Town", "x": 20000.0, "z": 5000.0, "radius_m": 200.0, "staff": ["bu_m"], "log": [], "funds_copper": 1000, "works": [], "hall": {"x": 20000.0, "z": 5010.0},
		"centre": {"stone": [20000.0, 5000.0]}, "yard": {"x": 20050.0, "z": 5000.0, "dir": 0.0, "half_l": 15.0, "half_w": 10.0}, "founded_unix": 0, "jobs": []}
	town.towns = [t]
	town.staff = {"bu_m": {"id": "bu_m", "town": "bu", "role": "manager", "name": "Tom", "wage_copper": 27, "slot": 0}}
	town._hire_trade(t, "butcher", "butcher")
	check(not town._has_role(t, "butcher"), "no butcher before his shop stands")
	t["works"] = ["butcher_shop"]
	t["butcher_shop"] = {"state": "built", "at": [20030.0, 5030.0]}
	town._hire_trade(t, "butcher", "butcher")
	check(town._has_role(t, "butcher"), "his shop stands: Tom hires the butcher")
	var id: String = str(t["staff"].back())
	var rec: Dictionary = town.staff[id]
	var npc: Dictionary = {"id": id, "pos": Vector3(20030.0, 10.0, 5030.0)}
	check(town.butcher.plan(t, rec, npc) == {"work": false}, "no game on the yard: he waits at his shop")
	town._yard_goods(t, "1546", 2)
	town._yard_goods(t, "1547", 1)
	check(town.butcher.plan(t, rec, npc).has("goal"), "game on the yard: he walks there")
	npc["pos"] = Vector3(20050.0, 10.0, 5000.0)
	town.butcher.plan(t, rec, npc)
	check((rec["butcher"]["hands"] as Array).size() == 3 and town._yard_count(t, "whole_rabbit") == 0 and town._yard_count(t, "whole_fox") == 0, "he takes the 3 whole catches in hand (%s)" % str(rec["butcher"]))
	check(town.butcher.plan(t, rec, npc).has("goal"), "to his shop to dress them")
	npc["pos"] = Vector3(20030.0, 10.0, 5030.0)

	for _i in 3:
		town.butcher.plan(t, rec, npc)
		clock += 601.0
		town.butcher.plan(t, rec, npc)

	var pack: Dictionary = rec["butcher"]["pack"]
	check(int(rec["butcher"]["dressed"]) == 3 and int(pack.get("raw_meat", 0)) >= 4 and int(pack.get("raw_meat", 0)) <= 7 and int(pack.get("hide", 0)) == 3 and int(pack.get("fur", 0)) >= 1,
		"each dressed at his shop, 2 blows each: the carcass.json parts (%s)" % str(pack))
	check(str(rec.get("knife", "")) == "stone_knife" and bool(rec.get("knife_kit", false)), "NPC same rules: he dresses with a stone knife in hand (his hire kit)")
	var b_knife: String = str(rec["knife"])
	rec.erase("knife")
	(rec["butcher"]["hands"] as Array).append("1546")
	rec["butcher"].erase("until")
	var no_stone: bool = town.butcher._count(t, "stone") < 2 or town.butcher._count(t, "stick") < 1

	check(no_stone, "the fixture has no stone or sticks for a knife (the no-knife checks below run)")

	if no_stone:
		var held: Dictionary = pack.duplicate()
		pack.clear()
		check(town.butcher.plan(t, rec, npc) == {"work": false} and not rec["butcher"].has("until") and (rec["butcher"]["hands"] as Array).size() == 1, "his knife worn out, no stone for another: he waits at his shop with the game in hand")
		pack.merge(held)
		check(town.butcher.plan(t, rec, npc).has("goal") and pack.size() == held.size(), "no knife, a dressed pack: he walks it to the yard; it does not wait with him")
		npc["pos"] = Vector3(20050.0, 10.0, 5000.0)
		town.butcher.plan(t, rec, npc)
		check(pack.is_empty() and town._yard_count(t, "hide") == 3 and (rec["butcher"]["hands"] as Array).size() == 1, "at the yard: the pack on the goods piles, the game still in his hands")
		check(town.butcher.plan(t, rec, npc).has("goal"), "then back to his shop to wait")

		for k in held:   # back as before, for the roast checks below
			town._yard_take(t, str(k), int(held[k]))

		pack.merge(held)
		npc["pos"] = Vector3(20030.0, 10.0, 5030.0)

	# NPC same rules: his next stone knife from 1 stone and a stick he takes at their piles by the fire, not from afar.
	town._camp_put(t, "stone", 1)
	town._camp_put(t, "stick", 1)
	var kn: Dictionary = town.butcher.plan(t, rec, npc)
	check(kn.has("goal") and not rec.has("knife") and town._camp_has(t, "stone") == 1, "no knife, stone and a stick by the fire: he walks to the stone pile (%s)" % str(kn))
	npc["pos"] = town._camp_pile_spot(t, "stone")
	town.butcher.plan(t, rec, npc)
	npc["pos"] = town._camp_pile_spot(t, "stick")
	kn = town.butcher.plan(t, rec, npc)
	check(str(rec.get("knife", "")) == "stone_knife" and town._camp_has(t, "stone") == 0 and town._camp_has(t, "stick") == 0 and kn.has("goal"),
		"at the piles: 1 stone and a stick taken, the stone knife made; then to his shop (%s)" % str(kn))
	npc["pos"] = Vector3(20030.0, 10.0, 5030.0)
	rec.erase("knife")
	town._yard_goods(t, "3", 1)
	town._yard_goods(t, "60", 1)
	kn = town.butcher.plan(t, rec, npc)
	check(kn.has("goal") and not rec.has("knife"), "none by the fire, stone and a stick on the yard: he walks to the yard (%s)" % str(kn))
	npc["pos"] = Vector3(20050.0, 10.0, 5000.0)
	town.butcher.plan(t, rec, npc)
	check(str(rec.get("knife", "")) == "stone_knife" and town._yard_count(t, "stone") == 0 and town._yard_count(t, "stick") == 0, "at the yard: the stone knife made from its goods")
	npc["pos"] = Vector3(20030.0, 10.0, 5030.0)
	rec["knife"] = b_knife
	(rec["butcher"]["hands"] as Array).clear()
	var raw: int = int(pack["raw_meat"])
	check(town.butcher.plan(t, rec, npc).has("goal"), "to the town fire with the raw meat")
	npc["pos"] = town.fire_spot(rec)
	town.butcher.plan(t, rec, npc)
	clock += 240.0 * float(raw) + 1.0
	town.butcher.plan(t, rec, npc)
	check(not pack.has("raw_meat") and int(pack["roast_meat"]) == raw, "the raw meat roasted at the fire")
	npc["pos"] = Vector3(20050.0, 10.0, 5000.0)
	town.butcher.plan(t, rec, npc)
	check(pack.is_empty() and town._yard_count(t, "roast_meat") == raw and town._yard_count(t, "hide") == 3, "the roast meat and the parts on the yard's goods piles")
	town._yard_goods(t, "90", 9)   # raw meat on the yard (a deer the hunter dressed in his pit)
	town.butcher.plan(t, rec, npc)
	check(int(rec["butcher"]["pack"].get("raw_meat", 0)) == 9 and town._yard_count(t, "raw_meat") == 0, "raw meat on the yard: he takes it to roast")
	_test_butcher_make(town, t, rec, npc, fi)
	t.erase("butcher_shop")
	rec["butcher"]["hands"] = ["whole_rabbit"]
	check(town.butcher.plan(t, rec, npc).has("goal"), "the shop gone: he dresses what he holds by the town fire")

# Slice 2 (T4b plan section 5): stations by the shop; tallow, candles, sea salt with his own bucket, jerky; no fuel, no pot work.
func _test_butcher_make(town, t: Dictionary, rec: Dictionary, npc: Dictionary, fi) -> void:
	var b: Dictionary = rec["butcher"]
	b["pack"].clear()
	b["hands"].clear()
	var yard: Vector3 = Vector3(20050.0, 10.0, 5000.0)
	npc["pos"] = yard
	t["butcher_shop"]["yaw"] = 0
	t["butcher_shop"]["anchor"] = [20030.0, 10.0, 5030.0]
	t["drying_rack"] = {"state": "site"}
	fi.piece_refuse = 0
	town._place_beside(t, "drying_rack")
	check(str(t["drying_rack"]["state"]) == "build" and is_nan((fi.piece_calls.back()[1] as Vector3).y) and int(fi.piece_calls.back()[0]) == 152, "the drying rack laid on the ground beside the butcher's shop (%s)" % str(fi.piece_calls.back()))
	var u: int = town._yard_take(t, "raw_meat", 1000)   # the yard's raw meat out of the way (the slice 1 checks above left some)
	town._yard_goods(t, "96", 8)   # fat (a deer's, from the pits)
	town._camp_put(t, "plant_fibre", 11)   # the fibre pile by the fire: 4 for the candles, 6 twisted into the bucket's 2 twine
	check(town.butcher.next_recipe(t, b).is_empty(), "no pot built: no tallow; no tallow: no candles; nothing to make (%d)" % u)
	t["butcher_pot"] = {"state": "built", "spot": [20039.5, 5026.0]}
	check(town.butcher.next_recipe(t, b).is_empty(), "the pot stands, but no charcoal on the yard: the tallow waits")
	town._yard_goods(t, "43", 3)   # charcoal
	check(str(town.butcher.next_recipe(t, b).get("row", {}).get("recipe", "")) == "tallow", "pot and charcoal: tallow first")
	town.butcher.plan(t, rec, npc)
	check(str(b.get("job", {}).get("recipe", "")) == "tallow" and int(b["job"]["sets"]) == 4 and town._yard_count(t, "animal_fat") == 0 and town._yard_count(t, "charcoal") == 2, "at the yard he takes 4 sets of fat and 1 charcoal (%s)" % str(b.get("job", {})))
	var p: Dictionary = town.butcher.plan(t, rec, npc)
	check(p.has("goal") and (p["goal"] as Vector3).distance_to(town._v3(Vector2(20039.5, 5026.0))) < 0.01, "to the pot (%s)" % str(p))
	npc["pos"] = p["goal"]
	town.butcher.plan(t, rec, npc)
	clock += 14.0 * 60.0 * 4.0 + 1.0
	town.butcher.plan(t, rec, npc)
	check(not b.has("job") and int(b["pack"].get("tallow", 0)) == 4, "4 sets of 2 fat: 4 tallow (%s)" % str(b["pack"]))
	npc["pos"] = yard
	town.butcher.plan(t, rec, npc)
	check(str(b.get("job", {}).get("recipe", "")) == "tallow_candle" and int(b["job"]["sets"]) == 4 and town._yard_count(t, "tallow") == 0 and town._camp_has(t, "plant_fibre") == 11 and (b["job"]["camp"] as Array) == [["job", "plant_fibre", "plant_fibre", 4]],
		"the 4 tallow on the yard, then candles: 4 sets of 1 tallow; the 4 plant fibre he fetches at the pile by the fire, not from afar (%s)" % str(b.get("job", {})))
	t["butcher_shop"]["state"] = "build"
	town.butcher.plan(t, rec, npc)
	t["butcher_shop"]["state"] = "built"
	check(not b.has("job") and town._yard_count(t, "tallow") == 4 and town._camp_has(t, "plant_fibre") == 11, "the shop taken down mid-job: the tallow goes back to the yard (%d); the fibre was never taken" % town._yard_count(t, "tallow"))
	b.erase("job")
	town._yard_goods(t, "98", 40)   # candles at their keep
	town._yard_goods(t, "97", 20)   # tallow at its keep
	town._yard_goods(t, "27", 6)   # lumber
	t["places"] = {"sea": [20300.0, 5000.0, 300.0]}
	check(str(town.butcher.next_recipe(t, b).get("row", {}).get("recipe", "")) == "sea_salt", "tallow and candles at their keep: sea salt next")
	town.butcher.plan(t, rec, npc)
	check(not bool(b.get("bucket", false)) and town._yard_count(t, "lumber") == 0 and town._camp_has(t, "plant_fibre") == 11 and int(b["job"]["sea"]) == 10, "the bucket's 6 lumber off the yard; its twine still to fetch; 5 sets: 10 sea water to fill (%s)" % str(b.get("job", {})))
	town._camp_take(t, "plant_fibre", 7)   # the pile runs short (4 left, the bucket wants 6)
	npc["pos"] = town._camp_pile_spot(t, "plant_fibre")
	town.butcher.plan(t, rec, npc)
	check(not b.has("job") and not bool(b.get("bucket", false)) and town._yard_count(t, "lumber") == 6 and town._camp_has(t, "plant_fibre") == 4,
		"the fibre pile short: the job ends, the 4 fibre stay on the pile, the 6 lumber go back to the yard")
	town._camp_put(t, "plant_fibre", 7)
	npc["pos"] = yard
	town.butcher.plan(t, rec, npc)
	p = town.butcher.plan(t, rec, npc)
	check(p.has("goal") and (p["goal"] as Vector3).distance_to(town._camp_pile_spot(t, "plant_fibre")) < 0.01, "to the fibre pile by the fire for the bucket's twine (%s)" % str(p))
	npc["pos"] = p["goal"]
	p = town.butcher.plan(t, rec, npc)
	check(bool(b.get("bucket", false)) and town._camp_has(t, "plant_fibre") == 5, "at the pile: 2 twine twisted from 6 fibre; his own bucket made")
	check(p.has("goal") and absf((p["goal"] as Vector3).x - 20297.0) < 0.01, "to the sea edge, 3 m back from the sea place (%s)" % str(p))
	npc["pos"] = p["goal"]
	town.butcher.plan(t, rec, npc)
	clock += 201.0
	town.butcher.plan(t, rec, npc)
	p = town.butcher.plan(t, rec, npc)
	check(int(b["job"]["filled"]) == 10 and p.has("goal"), "filled at the sea; then to the pot")
	npc["pos"] = p["goal"]
	town.butcher.plan(t, rec, npc)
	clock += 20.0 * 60.0 * 5.0 + 1.0
	town.butcher.plan(t, rec, npc)
	check(int(b["pack"].get("sea_salt", 0)) == 5, "5 sea salt boiled down (%s)" % str(b["pack"]))
	t["drying_rack"] = {"state": "built", "spot": [20039.5, 5034.0], "id": 7700}
	fi.stores[7700] = {}   # the rack's own store (drying rack plan, 31 Dec 2026: no recipes, what is put on it dries)
	town._yard_goods(t, "90", 6)   # raw meat
	npc["pos"] = yard
	check(town.butcher.meat_wanted(t) == 10, "the rack stands: a batch of raw meat (10) is kept for jerky, no salt needed (%d)" % town.butcher.meat_wanted(t))
	town.butcher.plan(t, rec, npc)
	check(str(b.get("job", {}).get("dry", "")) == "raw_meat" and town._yard_count(t, "raw_meat") == 0 and town._yard_count(t, "sea_salt") == 5 and int(b["job"]["took"].get("raw_meat", 0)) == 6,
		"the raw meat is kept for jerky, not roasted: all 6 to the rack, the salt stays (%s)" % str(b.get("job", {})))
	var dry_job: Dictionary = (b["job"] as Dictionary).duplicate(true)
	p = town.butcher.plan(t, rec, npc)
	check(p.has("goal") and (p["goal"] as Vector3).distance_to(town._v3(Vector2(20039.5, 5034.0))) < 0.01, "he walks to the rack with the meat (%s)" % str(p))
	npc["pos"] = p["goal"]
	town.butcher.plan(t, rec, npc)
	check(not b.has("job") and int(fi.stores[7700].get("raw_meat", 0)) == 6, "at the rack: the 6 raw meat go on its store to dry (%s)" % str(fi.stores[7700]))
	fi.stores[7700] = {"jerky": 6, "rotten_food": 2}   # a day later the server's spoil tick has dried it
	npc["pos"] = yard
	check(not town.butcher.next_recipe(t, b).is_empty(), "jerky on the rack: he has a job to take it off")
	town.butcher.plan(t, rec, npc)
	p = town.butcher.plan(t, rec, npc)
	npc["pos"] = p["goal"]
	town.butcher.plan(t, rec, npc)
	check(int(fi.stores[7700].get("jerky", 0)) == 0 and int(b["pack"].get("jerky", 0)) == 6 and int(fi.stores[7700].get("rotten_food", 0)) == 0 and not b["pack"].has("rotten_food"),
		"at the rack: the 6 jerky into his pack for the yard; meat that rotted on the rack is thrown out (%s)" % str(b["pack"]))
	b["pack"].erase("jerky")
	fi.stores[7700] = {"raw_meat": 24}   # the rack is full
	town._yard_goods(t, "90", 6)   # more raw meat on the yard: only the full rack stops the next job
	b["job"] = dry_job
	town.butcher.make_step(t, rec, b, npc)
	check(int(b["pack"].get("raw_meat", 0)) == 6 and town.butcher.meat_wanted(t) == 0 and str(town.butcher.next_recipe(t, b).get("row", {}).get("dry", "")) == "", "the rack is full: the meat goes back with him, and no meat is kept for it for a while")
	b["pack"].erase("raw_meat")
	t["drying_rack"].erase("full_until")
	fi.stores[7700] = {}
	npc["pos"] = yard
	town.butcher.plan(t, rec, npc)
	check(str(b.get("job", {}).get("dry", "")) == "raw_meat", "a new jerky job (%s)" % str(b.get("job", {})))
	clock += 3.0 * DAY   # stuck past job_most_s and longer than the night just past
	town.butcher.make_step(t, rec, b, npc)
	check(not b.has("job") and town._yard_count(t, "raw_meat") == 6 and town._yard_count(t, "sea_salt") == 5, "a job past job_most_s ends; its meat goes back to the yard")
	var clock_was: float = clock   # town audit 22 Dec 2026: a job left at the shift's end is not ended the next morning (the night is longer than job_most_s)
	b["job"] = {"recipe": "tallow", "work": "butcher_pot", "sets": 1, "sea": 0, "filled": 0, "took": {}, "give_up": clock + 14400.0}
	town.butcher.make_step(t, rec, b, npc)
	clock += 86400.0
	town.butcher.make_step(t, rec, b, npc)
	check(b.has("job") and float(b["job"]["give_up"]) > clock, "a job left overnight goes on the next day with a new give-up time (%s)" % str(b.get("job", {})))
	b.erase("job")
	clock = clock_was
	t["drying_rack"]["state"] = "build"
	t["smoker"] = {"state": "built", "spot": [20039.5, 5022.0]}
	town._yard_take(t, "charcoal", 100)
	check(town.butcher.meat_wanted(t) == 0, "the smoker stands but there is no charcoal: no raw meat is kept for it (it is roasted)")
	t.erase("butcher_sea")
	town.water_depth = func(pos): return 2.0 if pos.x > 20280.0 else 0.0
	check(absf(town.butcher.sea_spot(t).x - 20280.0) < 1.01, "the sea place 20 m out in deep water: he fills at the first wadeable spot back toward town (%s)" % str(town.butcher.sea_spot(t)))
	town.water_depth = Callable()
	# The fire under the pot (gate review #2830: the pot hangs over a fire): the fire beside the shop, then the pot on its spot.
	t["butcher_fire"] = {"state": "site"}
	town._place_beside(t, "butcher_fire")
	check(int(fi.piece_calls.back()[0]) == 366 and str(t["butcher_fire"]["state"]) == "build", "the butcher's fire laid beside his shop (%s)" % str(fi.piece_calls.back()))
	var fire_spot: Array = t["butcher_fire"]["spot"]
	t["butcher_pot"] = {"state": "site"}
	town._place_beside(t, "butcher_pot")
	var pc: Array = fi.piece_calls.back()
	check(int(pc[0]) == 28 and is_equal_approx((pc[1] as Vector3).x, float(fire_spot[0])) and is_equal_approx((pc[1] as Vector3).z, float(fire_spot[1])), "the pot laid on the fire's spot (%s)" % str(pc))

class RowItems extends FakeItems:
	func town_fills(item: String) -> Array:
		return {"fruit": ["raspberries", "blueberries"]}.get(item, [item])


class InnTrade:
	var room: Dictionary = {}   # item -> units the shelf still takes
	var shelf: Dictionary = {}   # item -> units cooked onto it
	var refill: Dictionary = {}   # item -> the last switch
	var _shops: Dictionary = {"ir_k": {"stock": ["fruit_juice", "herbal_tea", "cheese"]}}

	func has_shop(id: String) -> bool:
		return _shops.has(id)

	func set_refill(_npc_id: String, item: String, on: bool) -> void:
		refill[item] = on

	func shelf_room(_npc_id: String, item: String) -> int:
		return int(room.get(item, 0))

	func shelf_add(_npc_id: String, item: String, n: int) -> int:
		var put: int = mini(n, int(room.get(item, 0)))
		room[item] = int(room.get(item, 0)) - put
		shelf[item] = int(shelf.get(item, 0)) + put
		return put


# T5 inn rows from the trades (Town_Trades_Design.md 7.2): with a gatherer and fruit in the larder the juice row stops refilling from nothing
# and the innkeeper cooks it in person (Dave's rule: NPCs act in person): he walks to the kitchen's preparation table, takes the warehouse's
# berries there and works the recipe's craft time; a fire row also needs fuel. NPC same rules item 9: no row refills from nothing, with or
# without a source or a cook.
func _test_inn_rows() -> void:
	var made: Array = _make()
	var town = made[0]
	var npcs = made[1]
	var fi := RowItems.new()
	var inn_tr := InnTrade.new()
	town.items = fi
	town.trade = inn_tr
	fi.stores = {8: {"raspberries": 4, "blueberries": 2}}
	var t: Dictionary = {"id": "ir", "staff": ["ir_k"], "jobs": [], "log": [], "funds_copper": 0, "works": [], "crates": {"raspberries": 8, "blueberries": 8},
		"inn": {"state": "built", "anchor": [100.0, 10.0, 200.0], "yaw": 90.0}}
	town.towns = [t]
	town.staff = {"ir_k": {"id": "ir_k", "town": "ir", "role": "innkeeper", "name": "Hal", "slot": 0}}
	npcs.add_town_npc("ir_k", "Hal", "innkeeper", "", Vector3.ZERO)
	var hal: Dictionary = npcs.npcs["ir_k"]
	var rec: Dictionary = town.staff["ir_k"]
	var counter: Vector3 = town._inn_spot(t, town.cfg["inn_staff"]["work_at"])
	var prep: Vector3 = town._inn_spot(t, town.cfg["inn_staff"]["kitchen"]["prep_at"])
	hal["pos"] = counter
	inn_tr.room = {"fruit_juice": 5, "herbal_tea": 5}
	clock = 200.0 * DAY + 9.0 * 3600.0
	town.feed_inn_rows(t)
	check(not bool(inn_tr.refill.get("fruit_juice", true)) and not bool(inn_tr.refill.get("cheese", true)) and (t.get("inn_due", {}) as Dictionary).is_empty(), "no gatherer: no row refills from nothing (juice, cheese); nothing due (%s)" % str(inn_tr.refill))
	(t["staff"] as Array).append("ir_g")
	town.staff["ir_g"] = {"id": "ir_g", "town": "ir", "role": "gatherer", "name": "Kess"}
	town.feed_inn_rows(t)
	check((t.get("inn_due", {}) as Dictionary).is_empty(), "the same game hour: no second look")
	clock += 3600.0
	town.feed_inn_rows(t)
	check(not bool(inn_tr.refill["fruit_juice"]) and not bool(inn_tr.refill["herbal_tea"]) and int(t["inn_due"].get("fruit_juice", 0)) == 2 and inn_tr.shelf.is_empty(),
		"a gatherer and 6 berries: 2 juice due, nothing on the shelf yet; no herbs: the tea gets nothing and does not refill (%s, %s)" % [str(inn_tr.refill), str(t["inn_due"])])
	var walk: Dictionary = town._innkeeper_plan(rec, hal)
	check(walk.has("goal") and Vector2(walk["goal"].x - prep.x, walk["goal"].z - prep.z).length() < 0.1 and int(fi.stores[8]["raspberries"]) == 4, "he walks to the preparation table first; nothing taken at the counter (%s)" % str(walk))
	hal["pos"] = prep
	var work: Dictionary = town._innkeeper_plan(rec, hal)
	check(bool(work.get("work", false)) and int(fi.stores[8]["raspberries"]) + int(fi.stores[8]["blueberries"]) == 3 and inn_tr.shelf.is_empty(), "at the table he takes 3 berries and works; no juice yet (%s)" % str(work))
	clock += 50.0
	town._innkeeper_plan(rec, hal)
	check(inn_tr.shelf.is_empty(), "50 game s: still working (the recipe's 4 s x 24)")
	clock += 50.0
	town._innkeeper_plan(rec, hal)
	check(int(inn_tr.shelf.get("fruit_juice", 0)) == 1 and not rec.has("inn_cook"), "after the craft time 1 juice is on his shelf")
	town._innkeeper_plan(rec, hal)
	clock += 100.0
	town._innkeeper_plan(rec, hal)
	var back: Dictionary = town._innkeeper_plan(rec, hal)
	check(int(inn_tr.shelf.get("fruit_juice", 0)) == 2 and int(fi.stores[8]["raspberries"]) + int(fi.stores[8]["blueberries"]) == 0 and back.has("goal")
		and Vector2(back["goal"].x - counter.x, back["goal"].z - counter.z).length() < 0.1, "the second batch, then back to his counter (%s)" % str(back))
	hal["pos"] = counter
	clock += 3600.0
	town.feed_inn_rows(t)
	check(not bool(inn_tr.refill["fruit_juice"]) and not t["inn_due"].has("fruit_juice"), "no fruit left: nothing due, and still no refill from nothing")
	fi.stores[8]["raspberries"] = 3
	hal["pos"] = Vector3.ZERO
	clock += 3600.0
	town.feed_inn_rows(t)
	check(not bool(inn_tr.refill["fruit_juice"]) and not t["inn_due"].has("fruit_juice") and int(fi.stores[8]["raspberries"]) == 3, "away from the inn he cooks nothing, and the juice row does not refill from nothing")

	# A fire row (the tea at the fireplace's cooking crane) needs fuel too.
	fi.stores[8]["mint"] = 3
	t["crates"]["mint"] = 8
	hal["pos"] = counter
	clock += 3600.0
	town.feed_inn_rows(t)
	check(not bool(inn_tr.refill["herbal_tea"]) and not t["inn_due"].has("herbal_tea"), "mint but no fuel: no tea due, no refill from nothing")
	t["inn"]["fuel_batches"] = 1
	clock += 3600.0
	town.feed_inn_rows(t)
	check(not bool(inn_tr.refill["herbal_tea"]) and int(t["inn_due"].get("herbal_tea", 0)) == 2, "mint and fuel: the tea is due")
	t["inn_due"].erase("fruit_juice")
	var fire: Vector3 = town._inn_spot(t, town.cfg["inn_staff"]["kitchen"]["fire_at"])
	var to_fire: Dictionary = town._innkeeper_plan(rec, hal)
	hal["pos"] = fire
	town._innkeeper_plan(rec, hal)
	check(to_fire.has("goal") and Vector2(to_fire["goal"].x - fire.x, to_fire["goal"].z - fire.z).length() < 0.1 and int(t["inn"]["fuel_batches"]) == 0 and int(fi.stores[8]["mint"]) == 0,
		"he cooks the tea at the fireplace: the mint and one batch of fuel go (%s)" % str(to_fire))
	clock += 100.0
	town._innkeeper_plan(rec, hal)
	check(int(inn_tr.shelf.get("herbal_tea", 0)) == 1, "1 tea on his shelf")


class ToolItems extends FakeItems:
	func town_tool(item: String) -> Dictionary:
		var r: Array = {"copper_axe": ["axe", 1800, [["copper_ingot", 1], ["stick", 1]], "forge"], "iron_axe": ["axe", 3750, [["iron_ingot", 1], ["stick", 1]], "brick_forge"],
			"bronze_pickaxe": ["pick", 2400, [["bronze_ingot", 1], ["stick", 1]], "forge"],
			"stone_axe": ["axe", 900, [], ""]}.get(item, ["", 0, [], ""])
		return {"class": r[0], "uses": r[1], "repair": r[2], "station": r[3]}

	func crew_recipe(item: String) -> Dictionary:
		return {"copper_axe": {"needs": [["copper_ingot", 2], ["stick", 1]], "gives": 1}, "iron_axe": {"needs": [["iron_ingot", 2], ["stick", 1]], "gives": 1},
			"bronze_pickaxe": {"needs": [["bronze_ingot", 3], ["stick", 2]], "gives": 1}}.get(item, {})


# One baker's make with its walks (NPC same rules: she fetches her inputs and a fire log, and carries the bread to the yard), the walks at once.
func _bake_round(town, t: Dictionary, job: Dictionary) -> void:
	for _i in 12:
		town._step_job(t, job)

		if not job.has("go") and (job.get("smith_fetch", {}) as Dictionary).is_empty() and (job.get("made", {}) as Dictionary).is_empty() \
			and (job.get("hold", {}) as Dictionary).values().all(func(v): return int(v) <= 0):
			return


# One smith make with its walks (NPC same rules, Dave 23 Dec 2026: he fetches his inputs and lays what he made in person), the walks taken at once.
func _smith_round(town, t: Dictionary, job: Dictionary) -> void:
	for _i in 12:
		town._smith_step(t, job)

		if not job.has("go") and (job.get("smith_fetch", {}) as Dictionary).is_empty() and (job.get("made", {}) as Dictionary).is_empty() \
			and (job.get("hold", {}) as Dictionary).values().all(func(v): return int(v) <= 0):
			return


# One smelt with its walks: the fetch of the ore and the fuel, the smelt at the smelter, the ingots laid at the yard's goods end.
func _smelt_round(town, t: Dictionary, job: Dictionary, needs: Array) -> bool:
	var did: bool = false

	for _i in 2:
		did = town._smelt_step(t, job, needs) or did
		town._smith_go(t, job)

		for _k in 6:
			if not job.has("go"):
				break

			town._smith_arrive(t, job)

	return did


# Twine for a site is made from plant fibre the workers gathered, by its recipe (NPC same rules, Dave 23 Dec 2026).
func town_twine_test(scan_town, ht: Dictionary, job: Dictionary) -> void:
	var wet = scan_town.items
	scan_town.cfg["part_recipes"]["twine"] = {"needs": [["plant_fibre", 3]], "gives": 1}
	ht["camp_piles"] = {"plant_fibre": 952}
	wet.piles[952] = 3
	var got: int = 0

	for _n in 6:
		got = scan_town._build_take(ht, job, "twine", 1)

		if got > 0:
			break

	check(got == 1 and int(wet.piles[952]) == 0, "a site's twine: made from 3 fibre off the pile by the fire (%d)" % got)
	scan_town.cfg["part_recipes"].erase("twine")
	ht.erase("camp_piles")


# T2 tool making (TODO.md "Town runs itself"): workers dig with shovels; a worn copper tool goes to the smith, who mends it from the
# warehouse stock (Dave 5 Dec 2026: stone tools are never mended); with the Improved smithy he makes the iron tier when he has the ingots.
func _test_tool_care() -> void:
	var town = _make()[0]
	var fi := ToolItems.new()
	town.items = fi
	fi.stores = {5: {"copper_ingot": 1}, 6: {"iron_ingot": 0}, 9: {"stick": 20}}
	var t: Dictionary = {"id": "tc", "staff": ["tc_w"], "jobs": [], "log": [], "funds_copper": 0, "works": ["blacksmith"], "crates": {"copper_ingot": 5, "iron_ingot": 6, "stick": 9}}
	town.towns = [t]
	var w: Dictionary = {"id": "tc_w", "town": "tc", "role": "worker", "name": "Ann"}
	town.staff = {"tc_w": w}
	check(town._role_classes("worker").has("shovel") and town.tools_of(w, "shovel") == 2 and town.has_tool(w, "lot")
		and not town.has_tool({"tools": [{"id": "wooden_hoe", "class": "hoe", "uses": 9.0}]}, "lot"), "a hire brings 2 wooden shovels; a lot order needs a shovel, not a hoe")
	# NPC same rules (Dave 23 Dec 2026): a builder needs a hammer in hand, as a player does; the miners keep one too (they build when the digs back up).
	check(town.tools_of(w, "hammer") == 2 and town.has_tool(w, "build") and not town.has_tool({"tools": [{"id": "stone_axe", "class": "axe", "uses": 9.0}]}, "build")
		and town._role_classes("miner").has("hammer") and town._role_classes("miner").has("pick"), "a hire brings 2 stone hammers; a build order needs a hammer; a miner keeps a hammer too")
	w["tools"] = [{"id": "copper_axe", "class": "axe", "uses": 400.0}, {"id": "stone_axe", "class": "axe", "uses": 100.0}] \
		+ (w["tools"] as Array).filter(func(tool): return str(tool["class"]) != "axe")
	town._check_tools(t, w)
	var bin: Array = t.get("tool_repair", [])
	check(bin.size() == 1 and str(bin[0]["id"]) == "copper_axe" and town.tools_of(w, "axe") == 1, "the pay: the copper axe at 400 of 1800 uses goes to the smith; the stone axe, more worn, is never mended (%s)" % str(bin))
	var lone: Dictionary = {"id": "tc_x", "role": "worker", "name": "Bo", "tools": [{"id": "copper_axe", "class": "axe", "uses": 10.0}]}
	town._hand_in(t, lone, "axe")
	check(bin.size() == 1 and town.tools_of(lone, "axe") == 1, "his only axe: he works on with it")
	var job: Dictionary = {"id": "tc_smith", "kind": "smith", "stock": {}, "workers": []}
	_smith_round(town, t, job)
	var store: Array = t.get("tool_store", [])
	check(bin.is_empty() and store.size() == 1 and is_equal_approx(float(store[0]["uses"]), 1800.0) and int(fi.stores[5]["copper_ingot"]) == 0 and int(t.get("tools_mended", 0)) == 1,
		"the smith mends it with the warehouse's copper ingot and a stick: full uses, into the store (%s)" % str(store))
	t["works"] = ["blacksmith", "blacksmithy"]
	t["tool_store"] = []
	w["tools"] = (w["tools"] as Array).filter(func(tool): return str(tool["class"]) != "axe")
	fi.stores[5]["copper_ingot"] = 2
	fi.stores[6]["iron_ingot"] = 2
	_smith_round(town, t, job)
	_smith_round(town, t, job)
	var ids: Array = (t["tool_store"] as Array).map(func(tool): return str(tool["id"]))
	check(ids == ["iron_axe", "copper_axe"] and int(fi.stores[6]["iron_ingot"]) == 0 and int(fi.stores[5]["copper_ingot"]) == 0,
		"with the Improved smithy: an iron axe from the iron ingots, then a copper axe when the iron is gone (%s)" % str(ids))
	# NPC same rules (Dave 23 Dec 2026): the store lies at the smith's forge; a worker takes from it there, in person, never from afar.
	t["blacksmith"] = {"at": [50.0, 0.0]}
	t["tool_store"] = [{"id": "copper_axe", "class": "axe", "uses": 1800.0}]
	w["tools"] = (w["tools"] as Array).filter(func(tool): return str(tool["class"]) != "axe") + [{"id": "stone_axe", "class": "axe", "uses": 900.0}]
	var body: Dictionary = {"id": "tc_w", "pos": Vector3(0.0, 10.0, 0.0)}
	town.npcs.npcs["tc_w"] = body
	town._check_tools(t, w)
	check(int(w.get("store_due", -1)) == town._day(town._now()) and town.tools_of(w, "axe") == 1 and (t["tool_store"] as Array).size() == 1,
		"away from the forge: nothing from afar; he walks to the store before work (%s)" % str(w.get("store_due")))
	var go: Dictionary = town._store_walk(t, w, body)
	check(go.has("goal") and w.has("store_due"), "his walk goes to the forge (%s)" % str(go))
	body["pos"] = Vector3(50.0, 10.0, 0.5)
	go = town._store_walk(t, w, body)
	check(bool(go.get("work", false)) and not w.has("store_due") and town.tools_of(w, "axe") == 2 and (t["tool_store"] as Array).is_empty(), "at the forge he takes the smith's copper axe")
	# Two workers away from the forge, one axe in the store: one walks for it; the other takes nothing from afar.
	var w2: Dictionary = {"id": "tc_w2", "town": "tc", "role": "worker", "name": "Cy", "tools": [{"id": "stone_axe", "class": "axe", "uses": 900.0}]}
	town.staff["tc_w2"] = w2
	(t["staff"] as Array).append("tc_w2")
	town.npcs.npcs["tc_w2"] = {"id": "tc_w2", "pos": Vector3(0.0, 10.0, 6.0)}
	body["pos"] = Vector3(0.0, 10.0, 0.0)
	w["tools"] = (w["tools"] as Array).filter(func(tool): return str(tool["class"]) != "axe") + [{"id": "stone_axe", "class": "axe", "uses": 900.0}]
	t["tool_store"] = [{"id": "copper_axe", "class": "axe", "uses": 1800.0}]
	w.erase("store_due")
	town._check_tools(t, w)
	town._check_tools(t, w2)
	check(w.has("store_due") and (t["tool_store"] as Array).size() == 1 and not (w2["tools"] as Array).any(func(tool): return str(tool["id"]) == "copper_axe"),
		"one axe, two workers away: Ann walks for it; Cy takes nothing from afar (store %d)" % (t["tool_store"] as Array).size())
	town.npcs.npcs.erase("tc_w2")
	town.staff.erase("tc_w2")
	(t["staff"] as Array).erase("tc_w2")
	# A miner on his own errand is no claim on an axe (a miner never uses one): the worker still walks for the store's axe (final recheck).
	var m2: Dictionary = {"id": "tc_m2", "town": "tc", "role": "miner", "name": "Dag", "tools": [], "store_due": town._day(town._now())}
	town.staff["tc_m2"] = m2
	(t["staff"] as Array).append("tc_m2")
	w.erase("store_due")
	town._check_tools(t, w)
	check(w.has("store_due") and (t["tool_store"] as Array).size() == 1, "a miner's errand does not claim the axe: the worker walks for it (%s)" % str(w.get("store_due")))
	town.staff.erase("tc_m2")
	(t["staff"] as Array).erase("tc_m2")
	# A walk cut off on an earlier day: the walk time starts again today, so no give-up at once (final recheck).
	w["store_due"] = town._day(town._now())
	w["store_from"] = town._now() - DAY
	body["pos"] = Vector3(0.0, 10.0, 0.0)
	var again_go: Dictionary = town._store_walk(t, w, body)
	check(again_go.has("goal") and w.has("store_due") and town._day(float(w.get("store_from", -1.0))) == town._day(town._now()),
		"yesterday's cut-off walk: today's walk time starts again; he walks on (%s)" % str(again_go))
	w.erase("store_due")
	w.erase("store_from")
	town.npcs.npcs.erase("tc_w")
	# Two unarmed guards, one mace in the store: one walks for it; the other is no claim on it and Tom buys his at the stalls. The one who finds
	# the store empty on arrival does not ask Tom for a buy.
	var trade_was = town.trade
	town.trade = FakeTrade.new()
	town.cfg["buy_in_person"] = true
	var ga: Dictionary = {"id": "tc_ga", "town": "tc", "role": "guard", "name": "Gil"}
	var gb: Dictionary = {"id": "tc_gb", "town": "tc", "role": "guard", "name": "Hal"}
	town.staff["tc_ga"] = ga
	town.staff["tc_gb"] = gb
	(t["staff"] as Array).append_array(["tc_ga", "tc_gb"])
	var ga_body: Dictionary = {"id": "tc_ga", "pos": Vector3(0.0, 10.0, 0.0)}
	var gb_body: Dictionary = {"id": "tc_gb", "pos": Vector3(0.0, 10.0, 4.0)}
	town.npcs.npcs["tc_ga"] = ga_body
	town.npcs.npcs["tc_gb"] = gb_body
	t["weapon_store"] = ["bronze_mace"]
	t["funds_copper"] = 500
	t.erase("buy_due")
	town._arm_guard(t, ga, 0)
	town._arm_guard(t, gb, 0)
	check(ga.has("store_due") and not gb.has("store_due") and int(t.get("buy_due", -1)) == town._day(town._now()) and (t["weapon_store"] as Array).size() == 1,
		"one mace: Gil walks to the forge for it; Hal, no claim on it, waits for Tom's buy at the stalls (%s)" % str(t.get("buy_due")))
	t.erase("buy_due")
	t.erase("buy_reserve")
	gb["store_due"] = town._day(town._now())   # Hal set out for it too, as if before Gil's claim
	t["weapon_store"] = []   # Gil got there first
	gb_body["pos"] = Vector3(50.0, 10.0, 0.5)
	var gb_go: Dictionary = town._store_walk(t, gb, gb_body)
	check(bool(gb_go.get("work", false)) and str(gb.get("weapon", "")) == "" and not t.has("buy_due") and not t.has("buy_reserve"), "the store empty on arrival: from the store only, no buy asked of Tom")
	# NPC same rules (Dave 23 Dec 2026): the mace Tom buys Hal at the stalls waits at the yard's goods end; Hal walks there and takes it.
	gb.erase("store_due")
	t["yard"] = {"x": 0.0, "z": 0.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0}
	(town.trade as FakeTrade).item_offers["bronze_mace"] = [["hob", "bronze_mace", 40, 1]]
	town._at_stalls = true
	town._arm_guard(t, gb, 0)
	town._at_stalls = false
	check(str(gb.get("weapon", "")) == "" and town._guard_buy_of(t, gb) == "bronze_mace" and int(t["funds_copper"]) == 460,
		"Tom bought Hal a mace at the stalls: it waits at the yard, not in Hal's hands (%s)" % str(t.get("guard_buys")))
	town._arm_guard(t, gb, 0)
	check(int(t["funds_copper"]) == 460, "no second buy while his mace waits at the yard")
	gb_body["pos"] = Vector3(60.0, 10.0, 0.0)
	var gb_walk: Dictionary = town._guard_fetch(t, gb, gb_body)
	check(gb_walk.has("goal") and str(gb.get("weapon", "")) == "", "Hal far from the yard: he walks there, no mace from afar")
	gb["weapon"] = "spear"   # he took a lesser one from the store meanwhile
	t["weapon_store"] = []
	gb_body["pos"] = town._goods_spot(t["yard"], 0)
	var gb_take: Dictionary = town._guard_fetch(t, gb, gb_body)
	check(bool(gb_take.get("work", false)) and str(gb.get("weapon", "")) == "bronze_mace" and (t.get("guard_buys", []) as Array).is_empty(),
		"Hal at the yard's goods end takes the mace Tom bought him")
	check((t["weapon_store"] as Array) == ["spear"], "his lesser spear goes into the weapon store, not lost (%s)" % str(t["weapon_store"]))
	t["weapon_store"] = []
	t.erase("yard")
	for gid in ["tc_ga", "tc_gb"]:
		town.npcs.npcs.erase(gid)
		town.staff.erase(gid)
		(t["staff"] as Array).erase(gid)
	# Lane A 40-day 870be9a0: each pay day the workers set out for a stall no road reached with nothing there they could buy, every morning
	# 07:00-11:00. Now no trip without an offer his savings buy, and a walk that does not arrive ends after pay.shop_walk_s (town_errands.gd).
	var shopper: Dictionary = {"id": "tc_sh", "town": "tc", "role": "worker", "name": "Fenn", "purse": 50, "tools": [{"class": "axe", "id": "stone_axe", "uses": 900.0}]}
	(town.trade as FakeTrade).offers["axe"] = [["hob", "copper_axe", 60, 1200, 60]]
	var errands = preload("res://src/stream/town_errands.gd")
	check(not errands.worth_a_trip(town, shopper), "a copper axe at 60 copper over his 50 savings: no trip to the stalls")
	(town.trade as FakeTrade).offers["axe"] = [["hob", "copper_axe", 30, 1200, 60]]
	check(errands.worth_a_trip(town, shopper), "a copper axe at 30 copper for his worn stone axe: a trip")
	shopper["tools"] = [{"class": "axe", "id": "copper_axe", "uses": 1200.0}]
	check(not errands.worth_a_trip(town, shopper), "no stone tool left to better: no trip")
	shopper["shop_due"] = town._day(town._now())
	shopper["shop_from"] = town._now() - 7300.0
	var sh_body: Dictionary = {"id": "tc_sh", "pos": Vector3(0.0, 10.0, 0.0)}
	check(town._shop_walk(t, shopper, sh_body).is_empty() and not shopper.has("shop_due") and not shopper.has("shop_from"), "out over 2 game hours and not there: he gives up and goes to work")
	(town.trade as FakeTrade).offers.erase("axe")
	town.trade = trade_was
	town.cfg["buy_in_person"] = false
	# NPC same rules (Dave 23 Dec 2026): no free sticks. None in stock or by the fire: he goes for them; none in reach today: he waits.
	t["centre"] = {"stone": [0.0, 0.0]}
	fi.stores[9]["stick"] = 0
	fi.stores[5]["copper_ingot"] = 2
	var sj: Dictionary = {"id": "tc_smith4", "kind": "smith", "stock": {}, "workers": []}
	var axe_r: Dictionary = {"needs": [["copper_ingot", 2], ["stick", 1]], "gives": 1}
	var s_needs: Array = []
	check(not town._smith_craft(t, sj, axe_r, s_needs, 1) and str(sj.get("fetch", "")) == "stick" and s_needs.is_empty(), "no sticks: the smith goes to gather them (%s)" % str(sj))
	sj.erase("fetch")
	sj["none_days"] = {"stick": town._day(town._now())}
	check(not town._smith_craft(t, sj, axe_r, s_needs, 1) and not sj.has("fetch") and str(s_needs).contains("stick"), "none in reach today: he waits for the day (%s)" % str(s_needs))
	t.erase("centre")

	# NPC same rules (Dave 23 Dec 2026): iron ore needs a bronze or better pick, so the smithy makes bronze picks from its own bronze.
	check(town._smith_tool_ids(t, "pick") == ["iron_pickaxe", "bronze_pickaxe", "copper_pickaxe"] and town._smith_tool_ids({"works": ["blacksmith"]}, "pick") == ["bronze_pickaxe", "copper_pickaxe"],
		"picks: iron (Improved smithy), then bronze, then copper (%s)" % str(town._smith_tool_ids(t, "pick")))
	t["works"] = ["blacksmith", "smelter"]   # bronze needs the smelter by his forge (town.json part_station; test_town_stations.gd)
	t["crates"]["tin_ingot"] = 7
	fi.stores[7] = {"tin_ingot": 1}
	fi.stores[5]["copper_ingot"] = 3
	var mi: Dictionary = {"id": "tc_m", "town": "tc", "role": "miner", "name": "Ivo", "tools": []}
	town.staff["tc_m"] = mi
	t["staff"].append("tc_m")
	fi.stores[9]["stick"] = 10   # sticks back in the warehouse after the no-stick checks above
	var store_n: int = (t["tool_store"] as Array).size()
	var pj: Dictionary = {"id": "tc_smith2", "kind": "smith", "stock": {}, "workers": []}
	_smith_round(town, t, pj)
	check(int(pj["stock"].get("bronze_ingot", 0)) == 4 and int(fi.stores[5]["copper_ingot"]) == 0 and int(fi.stores[7]["tin_ingot"]) == 0 and (t["tool_store"] as Array).size() == store_n,
		"a miner with no pick: the smith first makes the bronze for a bronze pick, 3 copper + 1 tin -> 4 (%s)" % str(pj["stock"]))
	_smith_round(town, t, pj)
	ids = (t["tool_store"] as Array).map(func(tool): return str(tool["id"]))
	check(ids.has("bronze_pickaxe") and int(pj["stock"]["bronze_ingot"]) == 1, "then the bronze pick from 3 of them (%s)" % str(ids))
	pj["stock"]["bronze_ingot"] = 0
	fi.stores[5]["copper_ingot"] = 3
	fi.stores[7]["tin_ingot"] = 1
	t["tool_repair"] = [{"id": "bronze_pickaxe", "class": "pick", "uses": 10.0}]
	_smith_round(town, t, pj)
	_smith_round(town, t, pj)
	check((t["tool_repair"] as Array).is_empty() and int(t.get("tools_mended", 0)) == 2 and int(pj["stock"]["bronze_ingot"]) == 3,
		"a worn bronze pick: the smith makes bronze, then mends it with one (%s)" % str(pj["stock"]))
	t["tool_repair"] = []
	t["tool_store"] = []
	var none_job: Dictionary = {"id": "tc_smith3", "kind": "smith", "stock": {}, "workers": []}
	_smith_round(town, t, none_job)
	check(not str(none_job.get("needs", [])).contains("copper_ingot") and not str(none_job.get("needs", [])).contains("tin_ingot") and int(t.get("tools_made", 0)) == 3,
		"no copper or tin in town: no pick, and Tom buys none for it (Dave 23 Dec 2026: the miners' ore only) (%s)" % str(none_job.get("needs", [])))

# Town trades T2a (Town_Trades_Design.md; Dave 22 Dec 2026: the beach vendors move into town; unlimited overdraft; a trades ledger): Kesska
# moves in once the gatherer's shop stands, keeps her NPC; her purse goes below zero; the ledger row, the report and town_ledger.csv.
func _test_trades() -> void:
	var made: Array = _make()
	var town = made[0]
	var npcs = made[1]
	var t: Dictionary = {"id": "tr", "name": "Trade Town", "x": 30000.0, "z": 5000.0, "staff": [], "jobs": [], "log": [], "funds_copper": 1000, "works": [],
		"founded_unix": 1, "hall": null, "gatherer_shop": {"state": "build"}}
	town.towns = [t]
	var stand_in: Dictionary = town._hire(t, {"role": "gatherer", "outfit": "woodsman", "wage_copper": 20})   # the yard's gatherer (#2806), before the shop
	town._trades_move_in(t)
	check((t["staff"] as Array).size() == 1, "the shop is not built yet: Kesska stays at the beach")
	t["gatherer_shop"]["state"] = "built"
	town._trades_move_in(t)
	var rec: Dictionary = town.staff.get("kesska", {})
	check(str(rec.get("role", "")) == "gatherer" and bool(rec.get("vendor", false)) and str(rec.get("shop", "")) == "gatherer_shop" and str(rec.get("name", "")) == "Kesska"
		and bool(npcs.npcs.get("kesska", {}).get("town", false)) and (t["staff"] as Array).has("kesska"), "the shop stands: Kesska moves in as the town's gatherer, her own NPC (%s)" % str(rec))
	check(npcs.npcs["kesska"]["home"] == town.stand_spot(rec), "her home is the town's stand spot: never placed at the world's origin (review #2824)")
	check(str(stand_in["role"]) == "worker" and str(npcs.npcs[str(stand_in["id"])]["role"]) == "worker", "the yard's gatherer goes to the town's other work: one gatherer, one handcart driver (review #2824)")
	town._trades_move_in(t)
	check((t["staff"] as Array).size() == 2, "one tradesperson a shop")
	var t2: Dictionary = {"id": "tr2", "name": "Second Town", "x": 40000.0, "z": 5000.0, "staff": [], "jobs": [], "log": [], "funds_copper": 1000, "works": [],
		"founded_unix": 2, "hall": null, "gatherer_shop": {"state": "built"}}
	town.towns = [t, t2]
	town._trades_move_in(t2)
	var other: Dictionary = town.staff.get(str((t2["staff"] as Array).back()) if not (t2["staff"] as Array).is_empty() else "", {})
	check((t2["staff"] as Array).size() == 1 and not other.has("vendor") and str(other.get("shop", "")) == "gatherer_shop" and str(rec["town"]) == "tr",
		"a second town's gatherer's shop: Kesska is taken, the server makes a new NPC (review #2824)")
	town._trades_move_in(t2)
	check((t2["staff"] as Array).size() == 1, "and only one")
	town.towns = [t]
	check(not town.staff.has("cadoc") and town.cfg["sell_to"].has("kesska") and town.cfg["sell_to"].filter(func(b): return not town.staff.has(str(b))).has("cadoc")
		and not town.cfg["sell_to"].filter(func(b): return not town.staff.has(str(b))).has("kesska"), "Tom no longer sells to her: she is the town's own")
	var day: int = town._day(town._now())
	rec["last_wage"] = 20
	rec["paid_day"] = day + 1
	rec["purse"] = 20
	TownTrades.purse_add(rec, -50)
	TownTrades.purse_add(rec, 10)
	check(int(rec["purse"]) == -20, "a cost past her purse: the overdraft, no limit (purse %d)" % int(rec["purse"]))
	DirAccess.remove_absolute(DIR + "/town_ledger.csv")
	TownTrades.ledger_day(town, t, day)
	var row: Array = t.get("trades_ledger", [[]])[0]
	check(row == [day, "Kesska", "gatherer", 30, 50, -20, -20], "the ledger row: income 30 (wage 20 + a sale 10), costs 50, net -20, balance -20 (%s)" % str(row))
	check(TownTrades.said(town, t).contains("Kesska (gatherer): income 30, costs 50, net -20, balance -20"), "the admin report shows the trades ledger")
	var csv: String = FileAccess.get_file_as_string(DIR + "/town_ledger.csv")
	check(csv == "%s\n%d,Kesska,gatherer,30,50,-20,-20\n" % [TownTrades.CSV_HEAD, day], "town_ledger.csv holds the header and the row (%s)" % csv)
	check(TownTrades.town_price(town, "raspberries") >= 1, "the town price is at least 1 copper")
	if town.items != null and "table" in town.items and town.items.table != null:
		var wheat: Dictionary = town.items.table.entry("wheat")
		check(absf(TownTrades._value(town, "wheat") - float(wheat.get("value", 0)) / maxf(float(wheat.get("sell_lot", 1)), 1.0)) < 0.000001 and TownTrades._value(town, "wheat") < 1.0, "W is per item: items.json value / sell_lot (wheat %.4f, review T3b)" % TownTrades._value(town, "wheat"))
	town.reset_all()
	check(npcs.npcs.has("kesska") and not npcs.npcs["kesska"].has("town") and not bool(npcs.npcs["kesska"]["placed"]), "the admin reset: Kesska goes back to the beach, her NPC kept (review #2824)")


# Noon of the first work day from the clock on (TownRestock stocks only in the work hours of a work day).
func _work_noon(town, t: Dictionary) -> float:
	var at: float = floorf(clock / DAY) * DAY + 12.0 * 3600.0

	for _d in 14:
		if town.on_shift(at, t):
			return at

		at += DAY

	return at


class InnBuyTrade extends InnTrade:
	var purse: Dictionary = {"ib_k": 30, "ib_hob": 0}
	var stock: Dictionary = {"ib_hob": {"cheese": 2}}

	func _init() -> void:
		_shops = {"ib_k": {"stock": ["cheese", "fruit_juice"]}}

	func pay_out(id: String, copper: int) -> bool:
		if int(purse.get(id, 0)) < copper:
			return false

		purse[id] = int(purse[id]) - copper
		return true

	func pay_in(id: String, copper: int) -> void:
		purse[id] = int(purse.get(id, 0)) + copper

	func purse_of(id: String) -> int:
		return int(purse.get(id, 0))

	func shelf_most(_id: String, _item: String) -> int:
		return 6

	func stock_of(id: String, item: String) -> int:
		return int(shelf.get(item, 0)) if id == "ib_k" else int(stock.get(id, {}).get(item, 0))

	func town_item_offers(item: String) -> Array:
		return [["ib_hob", item, 5, 1]] if stock_of("ib_hob", item) > 0 else []

	func town_buy(id: String, item: String, copper: int, count: int = 1) -> bool:
		if stock_of(id, item) < count:
			return false

		stock[id][item] = int(stock[id][item]) - count
		purse[id] = int(purse.get(id, 0)) + copper
		return true


# NPC same rules item 9: the inn's cheese has no maker in town. The innkeeper buys it in person at an outside seller's stall with the inn's
# purse; no seller in reach, or an empty purse: no trip, and the row stays empty (no refill from nothing).
func _test_inn_restock() -> void:
	var made: Array = _make()
	var town = made[0]
	var npcs = made[1]
	var ibt := InnBuyTrade.new()
	town.items = RowItems.new()
	town.trade = ibt
	town.cfg["sell_to"] = (town.cfg.get("sell_to", []) as Array) + ["ib_hob"]
	var t: Dictionary = {"id": "ib", "staff": ["ib_k"], "jobs": [], "log": [], "funds_copper": 0, "works": [], "inn": {"state": "built", "anchor": [300.0, 10.0, 200.0], "yaw": 90.0}}
	town.towns = [t]
	town.staff = {"ib_k": {"id": "ib_k", "town": "ib", "role": "innkeeper", "name": "Bram", "slot": 0}}
	npcs.add_town_npc("ib_k", "Bram", "innkeeper", "", Vector3.ZERO)
	var bram: Dictionary = npcs.npcs["ib_k"]
	var rec: Dictionary = town.staff["ib_k"]
	var counter: Vector3 = town._inn_spot(t, town.cfg["inn_staff"]["work_at"])
	bram["pos"] = counter
	ibt.room = {"cheese": 6, "fruit_juice": 6}
	clock = _work_noon(town, t)
	check(TownRestock.plan(town, t, rec, bram, counter).is_empty() and not rec.has("restock"), "no outside seller at a stall: no trip; the cheese row stays empty")
	npcs.npcs["ib_hob"] = {"id": "ib_hob", "pos": counter + Vector3(0.0, 0.0, 40.0), "placed": true}
	var stall: Vector3 = town._stall_of("ib_hob")
	rec.erase("restock_day")
	var go: Dictionary = TownRestock.plan(town, t, rec, bram, counter)
	check(go.has("goal") and Vector2(go["goal"].x - stall.x, go["goal"].z - stall.z).length() < 0.1, "a seller at his stall: the innkeeper walks there (%s)" % str(go))
	bram["pos"] = stall
	TownRestock.plan(town, t, rec, bram, counter)
	check(int(ibt.purse["ib_k"]) == 20 and int(ibt.purse["ib_hob"]) == 10 and int(ibt.stock["ib_hob"]["cheese"]) == 0 and ibt.shelf.is_empty(),
		"he buys the seller's 2 cheese for 10 copper from the inn's purse; the 3rd lot is not there, so its coin comes back (%s)" % str(ibt.purse))
	bram["pos"] = counter
	TownRestock.plan(town, t, rec, bram, counter)
	check(int(ibt.shelf.get("cheese", 0)) == 2 and not rec.has("restock"), "at his counter the 2 cheese go on the shelf (%s)" % str(ibt.shelf))
	ibt.stock["ib_hob"]["cheese"] = 4
	ibt.purse["ib_k"] = 3
	rec.erase("restock_day")
	check(TownRestock.plan(town, t, rec, bram, counter).is_empty() and not rec.has("restock"), "a purse under the price: no trip for nothing")
	ibt.purse["ib_k"] = 30
	clock += 8.0 * 3600.0
	rec.erase("restock_day")
	check(TownRestock.plan(town, t, rec, bram, counter).is_empty() and int(ibt.purse["ib_k"]) == 30, "20:00, the night innkeeper's shift: the stalls are closed, so no buy")
	clock = floorf(clock / DAY) * DAY + DAY
	clock = _work_noon(town, t) - 7.0 * 3600.0   # 05:00 of the next work day: before the stalls open
	check(TownRestock.plan(town, t, rec, bram, counter).is_empty(), "05:00: a look with the stalls closed buys nothing")
	clock += 7.0 * 3600.0
	var noon_go: Dictionary = TownRestock.plan(town, t, rec, bram, counter)
	check(noon_go.has("goal") and Vector2(noon_go["goal"].x - stall.x, noon_go["goal"].z - stall.z).length() < 0.1, "noon the same day: the early look did not use up the day; he walks to the stall (%s)" % str(noon_go))
	rec.erase("restock")
	rec.erase("restock_day")
	rec["shelf_hold"] = {"cheese": 3}
	TownRestock.plan(town, t, rec, bram, counter)   # noon, room for 4, he holds 3
	check(int(rec.get("restock", {}).get("rows", {}).get("cheese", 0)) == 1 and int(rec.get("restock", {}).get("got", {}).get("cheese", 0)) == 3 and not rec.has("shelf_hold"),
		"the held cheese goes with the load; he buys only what still fits (%s)" % str(rec.get("restock", {})))
	ibt.room["cheese"] = 1
	rec["restock"] = {"state": "back", "rows": {}, "got": {"cheese": 3}}
	TownRestock.plan(town, t, rec, bram, counter)
	check(int(rec.get("shelf_hold", {}).get("cheese", 0)) == 2 and int(ibt.shelf.get("cheese", 0)) == 3, "1 fits the shelf; the other 2 stay with him (%s)" % str(rec.get("shelf_hold", {})))
	# A give-up on the way to the next seller, goods in hand: tomorrow he takes them home, not the same far walk again (review fix).
	var tools_cfg: Dictionary = town.cfg.get_or_add("tools", {})
	var walk_s: Variant = tools_cfg.get("store_walk_s", 14400.0)
	tools_cfg["store_walk_s"] = -1.0
	rec.erase("shelf_hold")
	bram["pos"] = counter
	rec["restock"] = {"state": "buy", "seller": "ib_hob", "rows": {"cheese": 1}, "got": {"cheese": 1}}
	var gave_up: Dictionary = TownRestock.plan(town, t, rec, bram, counter)
	check(gave_up.is_empty() and str(rec.get("restock", {}).get("state", "")) == "back" and int(rec.get("restock", {}).get("got", {}).get("cheese", 0)) == 1,
		"a give-up with 1 cheese in hand: the load is kept and his next errand is home (%s)" % str(rec.get("restock", {})))
	tools_cfg["store_walk_s"] = walk_s


class ShelfTrade extends RefCounted:
	var _shops: Dictionary = {"marga": {"stock": ["flour", "trail_bread"]}}
	var off: Dictionary = {}
	var shelf: Dictionary = {}

	func has_shop(id: String) -> bool:
		return _shops.has(id)

	func set_refill(_id: String, item: String, on: bool) -> void:
		off[item] = not on

	func shelf_add(_id: String, item: String, n: int) -> int:
		var put: int = mini(n, 5 - int(shelf.get(item, 0)))
		shelf[item] = int(shelf.get(item, 0)) + put
		return put


# The restock calls a town shopkeeper makes (town_restock.gd): Marga's shop and one outside seller, rs_hob.
class RestockTrade extends ShelfTrade:
	var purse: Dictionary = {"marga": 100, "rs_hob": 0}
	var stock: Dictionary = {"rs_hob": {"salt": 9}}

	func _init() -> void:
		_shops = {"marga": {"stock": ["flour", "trail_bread", "salt"]}}

	func pay_out(id: String, copper: int) -> bool:
		if int(purse.get(id, 0)) < copper:
			return false

		purse[id] = int(purse[id]) - copper
		return true

	func pay_in(id: String, copper: int) -> void:
		purse[id] = int(purse.get(id, 0)) + copper

	func purse_of(id: String) -> int:
		return int(purse.get(id, 0))

	func shelf_room(_id: String, item: String) -> int:
		return maxi(5 - int(shelf.get(item, 0)), 0)

	func shelf_most(_id: String, _item: String) -> int:
		return 5

	func stock_of(id: String, item: String) -> int:
		return int(shelf.get(item, 0)) if id == "marga" else int(stock.get(id, {}).get(item, 0))

	func town_item_offers(item: String) -> Array:
		return [["rs_hob", item, 4, 1]] if stock_of("rs_hob", item) > 0 else []

	func town_buy(id: String, item: String, copper: int, count: int = 1) -> bool:
		if stock_of(id, item) < count:
			return false

		stock[id][item] = int(stock[id][item]) - count
		purse[id] = int(purse.get(id, 0)) + copper
		return true


class BakeItems extends FakeItems:
	func town_item_id(number: int) -> String:
		return str({70: "seed_bundle", 71: "flour", 72: "unbaked_flatbread", 73: "flatbread", 74: "wheat"}.get(number, super.town_item_id(number)))

	func town_item_number(item_id: String) -> int:
		return int({"seed_bundle": 70, "flour": 71, "unbaked_flatbread": 72, "flatbread": 73, "wheat": 74}.get(item_id, super.town_item_number(item_id)))


# Town trades T2b (Town_Trades_Design.md 3.2 and 8 "Baker"): Marga moves in at the baker's shop with her "bake" order; with her quern, table
# and hearth built she makes flour from seed bundles, the dough, then flatbread onto the larder piles; short of flour: Tom's buy list; the
# staff's meal copper stays in the town now that her kitchen is the town's.
func _test_bake() -> void:
	var made: Array = _make()
	var town = made[0]
	var fi: BakeItems = BakeItems.new()
	town.items = fi
	town.trade = null
	var t: Dictionary = {"id": "bk", "name": "Bread Town", "x": 50000.0, "z": 5000.0, "staff": [], "jobs": [], "log": [], "funds_copper": 1000, "works": ["baker_shop"],
		"founded_unix": 3, "hall": null, "baker_shop": {"state": "built", "at": [50005.0, 5000.0], "yaw": 0, "anchor": [50000.0, 10.0, 5000.0]},
		"yard": {"x": 49980.0, "z": 5000.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0, "goods": [], "piles": {}}}
	town.towns = [t]
	town._trades_move_in(t)
	var rec: Dictionary = town.staff.get("marga", {})
	var jobs: Array = (t["jobs"] as Array).filter(func(j): return str(j.get("kind", "")) == "bake")
	check(str(rec.get("role", "")) == "baker" and rec.has("vendor") and jobs.size() == 1 and town._job_role("bake") == "baker", "Marga moves in as the town's baker with her baking order (%s)" % str(rec))

	if jobs.is_empty():
		return

	var job: Dictionary = jobs[0]
	check(town._trade_stations().has("baker_quern") and town._trade_stations().has("baker_oven"), "the baker's stations are works rows laid by her shop")
	town._yard_goods(t, "70", 6)
	_bake_round(town, t, job)
	check(town._yard_count(t, "flour") == 0 and town._yard_count(t, "seed_bundle") == 6, "no station built yet: nothing made")
	t["works"] = ["baker_shop", "baker_quern", "baker_table", "baker_hearth"]
	fi.item_pos[int(t["yard"]["piles"]["70"])] = Vector3(49990.0, 10.0, 5000.0)
	town._step_job(t, job)
	check(str(job.get("go", {}).get("item", "")) == "seed_bundle" and town._yard_count(t, "seed_bundle") == 6, "NPC same rules: she walks to the seed pile; the seeds stay there until she stands at it (%s)" % str(job.get("go", {})))
	fi.item_pos.erase(int(t["yard"]["piles"]["70"]))
	_bake_round(town, t, job)
	check(town._yard_count(t, "flour") == 1 and town._yard_count(t, "seed_bundle") == 3, "the quern: 3 seed bundles make 1 flour")
	_bake_round(town, t, job)
	check(town._yard_count(t, "unbaked_flatbread") == 2 and town._yard_count(t, "flour") == 0, "the table: the flour and well water make 2 dough (unbaked flatbread)")
	_bake_round(town, t, job)
	check(town._yard_count(t, "flatbread") == 0 and town._yard_count(t, "unbaked_flatbread") == 2, "no yard log, no spare stick: the hearth stays cold, the dough waits (review #2828)")
	t["bake_fuel"] = 2   # the fire left from a log: two more batches
	_bake_round(town, t, job)
	check(town._yard_count(t, "flatbread") == 2 and town._yard_count(t, "unbaked_flatbread") == 0, "the clay hearth: 2 flatbread on the larder piles")
	_bake_round(town, t, job)
	_bake_round(town, t, job)
	_bake_round(town, t, job)
	_bake_round(town, t, job)
	check(town._yard_count(t, "flatbread") == 4 and town._yard_count(t, "seed_bundle") == 0 and int(t["bake_fuel"]) == 0, "the last seeds baked too, each hearth batch burning one of the log's batches (%d flatbread)" % town._yard_count(t, "flatbread"))
	check(str(job.get("needs", [])) == str([["flour", 1]]), "no seeds or flour left: flour on Tom's buy list, nothing she makes herself (%s)" % str(job.get("needs", [])))
	# NPC same rules (the town miller): the farm's threshed wheat on the yard: she mills it at her quern (flour_from_wheat), so Tom buys no flour.
	var tc: Dictionary = town.cfg["trades"]
	check((tc["bake"] as Array).find("flour_from_wheat") >= 0 and (tc["bake"] as Array).find("flour_from_wheat") < (tc["bake"] as Array).find("prep_flatbread"), "milling comes before the doughs in her bake list")
	town._yard_goods(t, "74", 5500)
	_bake_round(town, t, job)
	check(town._yard_count(t, "flour") == 1 and town._yard_count(t, "wheat") == 0,
		"5500 wheat on the yard (one flour's worth): she fetches it, mills 1 flour at her quern and lays it on the yard (%s)" % str(job.get("needs", [])))
	town._yard_take(t, "flour", 1)
	town._yard_goods(t, "72", 2)   # 2 more dough; the hearth is cold, a log on a yard pile
	var log_pile: int = fi.crew_pile_goods(-1, Vector3(49975.0, 10.0, 5000.0), 7, 1, "bk")
	t["yard"]["piles"]["7"] = log_pile
	t["yard"]["pile_order"] = ["7"]
	fi.item_pos[log_pile] = Vector3(49975.0, 10.0, 5000.0)
	town._step_job(t, job)
	check(str(job.get("go", {}).get("item", "")) == "log" and int(fi.piles[log_pile]) == 1, "NPC same rules: a cold hearth: she walks to the yard's log pile for a log; it stays there until she stands at it (%s)" % str(job.get("go", {})))
	fi.item_pos.erase(log_pile)
	_bake_round(town, t, job)
	check(town._yard_count(t, "flatbread") == 6 and int(fi.piles[log_pile]) == 0 and int(t["bake_fuel"]) == 3, "she lights the hearth with the carried log: 2 more flatbread, 3 batches of fire left (%d, fuel %d)" % [town._yard_count(t, "flatbread"), int(t.get("bake_fuel", 0))])
	var w: Dictionary = {"id": "bk_w", "town": "bk", "role": "worker", "purse": 0}
	var funds: int = int(t["funds_copper"])
	town._buy_meals(w, 21)
	check(int(t["funds_copper"]) == funds + 16 and int(w["purse"]) == 5, "the meal copper goes to the town: Marga's kitchen is the town's now (funds +%d)" % (int(t["funds_copper"]) - funds))
	check(town._outside_first([["marga", "flour", 3, 1], ["hob", "flour", 4, 1]]).map(func(o): return o[0]) == ["hob"] and town._outside_first([["marga", "flour", 3, 1]]).size() == 1,
		"Tom buys from an outside seller first; from Marga's shop only when nobody else sells it (review #2832)")
	# T2c and NPC same rules item 9: no row of her shelf refills from nothing. She carries the yard's flour above shelf_keep to her shop in
	# person, and buys what the town lacks from an outside seller at his stall with her shop's purse (town_restock.gd).
	var shelf: RestockTrade = RestockTrade.new()
	town.trade = shelf
	town._yard_goods(t, "71", 27)
	TownTrades.stock_shelves(town, t)
	check(bool(shelf.off.get("flour", false)) and bool(shelf.off.get("trail_bread", false)) and bool(shelf.off.get("salt", false)) and shelf.shelf.is_empty() and town._yard_count(t, "flour") == 27,
		"Marga's shelf: no row refills from nothing; nothing moves from afar (%s, %s, yard %d)" % [str(shelf.off), str(shelf.shelf), town._yard_count(t, "flour")])
	town.cfg["sell_to"] = (town.cfg.get("sell_to", []) as Array) + ["rs_hob"]
	clock = _work_noon(town, t)   # she stocks her shelf in the work hours of a work day
	var marga: Dictionary = town.npcs.npcs.get("marga", {})
	var counter: Vector3 = TownRestock.shop_counter(town, t, rec)
	var goods_at: Vector3 = town._goods_spot(t["yard"], 0)
	marga["pos"] = counter
	var to_yard: Dictionary = TownRestock.plan(town, t, rec, marga, counter)
	check(to_yard.has("goal") and Vector2(to_yard["goal"].x - goods_at.x, to_yard["goal"].z - goods_at.z).length() < 0.1 and town._yard_count(t, "flour") == 27,
		"she walks to the yard's goods end for the spare flour; the yard keeps it until she is there (%s)" % str(to_yard))
	marga["pos"] = goods_at
	TownRestock.plan(town, t, rec, marga, counter)
	check(town._yard_count(t, "flour") == 22 and shelf.shelf.is_empty() and int(rec.get("restock", {}).get("got", {}).get("flour", 0)) == 5,
		"at the yard she takes 5 flour (the shelf's room), 20 kept; none on the shelf yet (%s)" % str(rec.get("restock", {})))
	var to_shop: Dictionary = TownRestock.plan(town, t, rec, marga, counter)
	check(to_shop.has("goal") and Vector2(to_shop["goal"].x - counter.x, to_shop["goal"].z - counter.z).length() < 0.1, "she carries it back to her shop (%s)" % str(to_shop))
	marga["pos"] = counter
	TownRestock.plan(town, t, rec, marga, counter)
	check(int(shelf.shelf.get("flour", 0)) == 5 and not rec.has("restock"), "at her counter the 5 flour go on the shelf (%s)" % str(shelf.shelf))
	town.npcs.npcs["rs_hob"] = {"id": "rs_hob", "pos": Vector3(50005.0, 10.0, 5060.0), "placed": true}
	var stall: Vector3 = town._stall_of("rs_hob")
	var to_stall: Dictionary = TownRestock.plan(town, t, rec, marga, counter)
	check(to_stall.has("goal") and Vector2(to_stall["goal"].x - stall.x, to_stall["goal"].z - stall.z).length() < 0.1 and int(shelf.purse["marga"]) == 100,
		"salt: no yard stock, no maker in town: she walks to the outside seller's stall; trail bread waits for her own baking (%s)" % str(to_stall))
	marga["pos"] = stall
	TownRestock.plan(town, t, rec, marga, counter)
	check(int(shelf.purse["marga"]) == 80 and int(shelf.purse["rs_hob"]) == 20 and int(shelf.stock["rs_hob"]["salt"]) == 4 and not shelf.shelf.has("salt"),
		"at the stall she buys 5 salt for 20 copper from her shop's purse; the coin goes to the seller (%s, %s)" % [str(shelf.purse), str(shelf.stock)])
	marga["pos"] = counter
	TownRestock.plan(town, t, rec, marga, counter)
	check(int(shelf.shelf.get("salt", 0)) == 5, "back at her counter the salt goes on the shelf (%s)" % str(shelf.shelf))
	check(TownRestock.plan(town, t, rec, marga, counter).is_empty(), "a full shelf: no more trips today")
	# Warehouse goods (same rules): the yard's piles have no trail bread, the crates 23. She walks to its crate and takes it there.
	var crate_at: Vector3 = Vector3(50030.0, 10.0, 5010.0)
	fi.stores[50] = {"trail_bread": 23}
	fi.item_pos[50] = crate_at
	t["crates"] = {"trail_bread": 50}
	rec.erase("restock_day")
	var to_crate: Dictionary = TownRestock.plan(town, t, rec, marga, counter)
	check(to_crate.has("goal") and Vector2(to_crate["goal"].x - crate_at.x, to_crate["goal"].z - crate_at.z).length() < 0.1 and int(fi.stores[50]["trail_bread"]) == 23,
		"crate stock: she walks to the trail bread's crate; nothing is taken from afar (%s)" % str(to_crate))
	marga["pos"] = crate_at
	TownRestock.plan(town, t, rec, marga, counter)
	check(int(fi.stores[50]["trail_bread"]) == 20 and int(rec.get("restock", {}).get("got", {}).get("trail_bread", 0)) == 3, "at the crate she takes 3: the town keeps 20 of its 23 (shelf_keep binds, not the room of 5)")
	TownRestock.plan(town, t, rec, marga, counter)
	var crate_back: Dictionary = TownRestock.plan(town, t, rec, marga, counter)
	check(crate_back.has("goal") and Vector2(crate_back["goal"].x - counter.x, crate_back["goal"].z - counter.z).length() < 0.1, "then back to her shop (%s)" % str(crate_back))
	marga["pos"] = counter
	TownRestock.plan(town, t, rec, marga, counter)
	check(int(shelf.shelf.get("trail_bread", 0)) == 3, "the 3 trail bread go on her shelf (%s)" % str(shelf.shelf))
	shelf.off.clear()
	town._shelves_set.clear()
	town._shelves_first(t)
	check(bool(shelf.off.get("flour", false)) and (town._shelves_set as Dictionary).has(str(t["id"])), "after a restart (switches not saved) the first tick sets her shelf again (review #2832) (%s)" % str(shelf.off))
	town.reset_all()
	check(not bool(shelf.off.get("flour", true)) and not bool(shelf.off.get("trail_bread", true)), "the admin reset: her shelves refill from nothing again (review #2832) (%s)" % str(shelf.off))


# NPC same rules (Dave 23 Dec 2026): a boulder's crush knocks an NPC out as a player's faint (ServerNpcs.knock_out): it lies there, no plan
# runs and it does not move, then it wakes and stands.
func _test_knock_out() -> void:
	var made: Array = _make()
	var npcs = made[1]
	var planned: Array = [0]
	npcs.town_plan = func(_npc) -> Dictionary:
		planned[0] += 1
		return {"away": true}   # off at work out of sight: no walk to check here
	var npc: Dictionary = {"id": "ko", "pos": Vector3(0.0, 10.0, 0.0), "heading": 0.0, "state": 0, "package": "town", "placed": true, "dormant": false, "acc": 0.0,
		"town": "kt", "hp": 100.0, "schedule": []}
	npcs.npcs["ko"] = npc
	npcs.knock_out("ko", 20.0)
	npcs._step(npc, 12.0, 5.0)
	check(int(npc["state"]) == npcs.SLEEP and planned[0] == 0 and npc["pos"] == Vector3(0.0, 10.0, 0.0) and is_equal_approx(float(npc["out_s"]), 15.0),
		"knocked out: he lies there, no plan, no step (%s)" % str(npc))
	npcs.knock_out("ko", 5.0)
	check(is_equal_approx(float(npc["out_s"]), 15.0), "a shorter knock-out does not cut the one under way")
	var town = made[0]
	check(not town._at_work({"id": "ko"}, {"deliver": true}), "knocked out: he adds no work, not even a delivery")
	npcs._step(npc, 12.0, 16.0)
	check(not npc.has("out_s") and int(npc["state"]) == npcs.STAND and planned[0] == 0, "he wakes and stands")
	npcs._step(npc, 12.0, 0.5)
	check(planned[0] == 1, "awake: his town plan runs again")
	npcs.npcs.erase("ko")

# Dig pits (Dave 22 Dec 2026: the miners dig a simple open pit for clay, rocks, dirt and worms, and a beach spot for sand, if needed).
func _test_dig_pit() -> void:
	var made: Array = _make()
	var town = made[0]
	var fi: FakeItems = FakeItems.new()
	fi.ground_material = func(x, z): return "beach_sand" if z < 4700.0 else ("clay" if x > 20150.0 else "loam")
	town.items = fi
	town.water_depth = func(v): return 1.0 if v.z < 4645.0 else 0.0   # the sea a few metres south of the sea place: a pit's corners keep clear of it
	var t: Dictionary = {"id": "dt", "name": "Dig Town", "x": 20000.0, "z": 5000.0, "staff": ["dt_w1"], "jobs": [], "log": [], "funds_copper": 500, "works": [],
		"places": {"sea": [20000.0, 4650.0, 350.0]}, "mine": {"find": 4, "kind": "adit", "day": 100},
		"yard": {"x": 19980.0, "z": 5000.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0, "goods": [], "piles": {}}}
	town.towns = [t]
	town.staff = {"dt_w1": {"id": "dt_w1", "town": "dt", "role": "worker", "name": "Bo", "wage_copper": 20, "slot": 0}}
	check(not (town.cfg.get("free_goods", []) as Array).has("sand"), "sand is no longer a free good: it is dug")
	town._dig_pit_day(t)
	check((t["jobs"] as Array).is_empty(), "no miner on the staff: no pit")
	town.staff["dt_m1"] = {"id": "dt_m1", "town": "dt", "role": "miner", "name": "Ada", "wage_copper": 20, "slot": 1}
	t["staff"].append("dt_m1")
	town._dig_pit_day(t)
	var clay: Array = t["jobs"].filter(func(j): return str(j.get("dig", "")) == "clay")
	var sand: Array = t["jobs"].filter(func(j): return str(j.get("dig", "")) == "sand")
	check(clay.size() == 2 and float(clay[0]["c"][0]) > 20150.0, "a clay pit of two 1.5 m layers on the nearest clay ground, not the loam nearer the yard (%s)" % str(clay.map(func(j): return j["c"])))
	check(sand.size() == 1 and float(sand[0]["c"][1]) < 4700.0, "a one-layer sand dig on the beach by the sea place, its whole outline clear of the water (%s)" % str(sand.map(func(j): return j["c"])))
	check(town._dig_open(t, "clay") and town._town_makes(t, "clay") and town._town_makes(t, "sand") and not town._town_makes(t, "stone"), "while a pit is open the town makes clay and sand: Tom buys only the outside share")
	check(int(t["mine"].get("find", -1)) == 4 and not t["mine"].has("key"), "a dig pit leaves the vein mine's state alone")
	var n: int = (t["jobs"] as Array).size()
	town._dig_pit_day(t)
	check((t["jobs"] as Array).size() == n, "one open pit of a kind at a time")
	var l1: Dictionary = clay[0]
	l1["workers"] = ["dt_m1"]
	town._pit_step(t, l1)
	check(fi.pit_ground.back() == 3 and int(l1["pack"].get("50", 0)) == 2 and int(l1["pack"].get("62", 0)) == 1, "a dig gives the ground's shovel yield, 3 digs a sphere: clay and soil into the pack")
	check(is_equal_approx(fi.pit_digs.back().y, 10.0 - 0.75), "mid-layer: 0.75 m under the ground for a 1.5 m layer")
	check(int(fi.pit_tiers.back()) == 1, "no shovel named: tier 1")
	town.staff["dt_m1"]["tools"] = [{"class": "shovel", "id": "iron_shovel", "uses": 100.0}]
	town._pit_step(t, l1)
	check(int(fi.pit_tiers.back()) == 4 and float(town.staff["dt_m1"]["tools"][0]["uses"]) < 100.0, "his iron shovel's tier goes with the dig (digging.json tier_extra), and the dig wears it (#3018 review) (%s)" % str(town.staff["dt_m1"]["tools"]))
	var s1: Dictionary = sand[0]
	s1["workers"] = ["dt_m1"]
	s1["k"] = int(s1["nu"]) * int(s1["nv"])
	check(town._pit_step(t, s1) == true and str(s1["state"]) == "done" and t.has("mine") and int(t["mine"]["find"]) == 4, "the sand dig's last layer is done; the vein mine stays open")
	town._dig_pit_day(t)
	var sand2: Array = t["jobs"].filter(func(j): return str(j.get("dig", "")) == "sand" and str(j.get("state", "")) != "done")
	check(sand2.size() == 1 and Vector2(float(sand2[0]["c"][0]), float(sand2[0]["c"][1])).distance_to(Vector2(float(s1["c"][0]), float(s1["c"][1]))) >= 20.0, "the yard is still short of sand: a new dig 20 m or more from the old one")
	for j in sand2:
		j["state"] = "done"
	town._yard_goods(t, "49", 60)
	n = (t["jobs"] as Array).size()
	town._dig_pit_day(t)
	check((t["jobs"] as Array).size() == n, "60 sand on the yard (keep): no new sand dig")
	check(town._lot_taken(t, "inn", {"x": float(clay[0]["c"][0]), "z": float(clay[0]["c"][1]), "dir": 0.0, "half_l": 5.0, "half_w": 5.0}), "no building lot is laid over a pit")
	town._dig_pit_close(t, l1, "the smithy stands there")
	check(not town._dig_open(t, "clay") and str(clay[1]["state"]) == "done", "a pit that cannot go on closes all its layers")


# G13 clan land upkeep into a town's funds (pay_in): the nearest town whose reserved land holds the spot takes it; none outside every reserve.
func _test_land_pay_in() -> void:
	var town = _make()[0]
	town.towns.append({"id": "town_7", "name": "Ashford", "x": 0.0, "z": 0.0, "reserve_m": 1500.0, "radius_m": 200.0, "funds_copper": 10, "log": [], "staff": [], "jobs": [], "works": []})
	check(town.pay_in(900.0, 0.0, 6, "Oak Hall paid 6 copper of land upkeep") == "Ashford" and int(town.towns[-1]["funds_copper"]) == 16, "clan land on a town's reserve pays its upkeep into the funds")
	check(town.pay_in(5000.0, 0.0, 6, "x") == "" and int(town.towns[-1]["funds_copper"]) == 16, "land outside every reserve pays no town")
	check(not town._on_clan_land(Vector2(900.0, 0.0)), "no clan land wired: every spot is free")
	town.clan_land = func(at: Vector3) -> String: return "This is the land of the clan Oak Hall." if Vector2(at.x - 900.0, at.z).length() <= 30.0 else ""
	check(town._on_clan_land(Vector2(910.0, 0.0)) and not town._on_clan_land(Vector2(950.0, 0.0)), "Pax sees a clan's land and skips it in his site search")


func _make() -> Array:
	var npcs = NpcsScript.new()
	npcs.setup("")
	var town = TownScript.new()
	town.game_seconds = func(): return clock
	town.ground_height = func(_x, _z): return 10.0
	town.npcs = npcs
	npcs.town_plan = func(npc): return town.plan(npc)
	town.setup(DIR)
	town.cfg["stagger_days_off"] = false   # the whole-town week checks; _test_build_crews checks the staggered week
	town.cfg["scan"]["ms_per_tick"] = 1.0e6   # the whole scan in the hiring tick: this test checks order, not timing
	town.cfg["roads"]["plan_ms"] = 1000000   # no road plan stops at its time here (a slow PC); the stop and the survey: _test_bridge_crossing
	town.cfg["buy_in_person"] = false   # Tom's buys at wage time (the walk to the stalls: _test_startup)
	startup_cfg = town.cfg.get("startup", {})
	town.cfg.erase("startup")   # the first days' tool making has its own test (_test_startup); these check the later orders
	town.cfg["growth"]["backlog"] = 1000000   # the hires as the work grows have their own test (_test_growth); these count the staff


	forage_cfg = town.cfg.get("forage", {})
	town.cfg.erase("forage")   # no food gatherer hired in the other checks (their staff and wage counts); _test_forage puts it back
	town.cfg["pay"]["account"] = false   # cash wages in these checks (funds counts); the town account: test_town_account.gd
	quota_cfg = town.cfg.get("quota", {})
	town.cfg.erase("quota")   # no quota holds in the other checks (their logging); _test_quota puts it back
	town.cfg["week_from_founding"] = false   # these checks count days off on the world's days; _test_week checks the town's own week
	return [town, npcs]


func _init() -> void:
	preload("res://src/stream/town_food.gd")._vitals = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()   # food plan N2: town logic runs on pinned food kcal (town_food_pin.gd)
	DirAccess.make_dir_recursive_absolute(DIR)

	for f in ["town.json", "town.json.prev", "town.json.tmp"]:
		DirAccess.remove_absolute(DIR + "/" + f)

	clock = 100.0 * DAY + 9.0 * 3600.0   # day 100 (a work day: 100 % 7 = 2), 9 AM
	var made: Array = _make()
	var town = made[0]
	var npcs = made[1]

	var planted: String = town.admin_act("admin", Vector3(1000.0, 0.0, 1000.0))
	check(planted.begins_with("Town flag planted") and planted.contains("Tom"), "first flag planted, Tom hired: %s" % planted)
	check(town.towns.size() == 1 and town.staff.size() == 1 and str(town.staff["town_1_npc1"]["role"]) == "manager", "one town, the manager only")
	check(town.admin_act("admin", Vector3(3500.0, 0.0, 1000.0)).begins_with("No town flag"), "a flag whose land would overlap is refused")
	check(town.towns.size() == 1, "still one town")
	check(town.set_hall(town.towns[0], Vector3(1300.0, 0.0, 1000.0)).begins_with("The town hall must stand"), "hall outside the circle refused")
	var early_hall: String = town.admin_act("admin", Vector3(1020.0, 0.0, 1010.0))
	check(early_hall.contains("Pax picks the town hall site") and town.towns[0]["hall"] == null, "a press before Pax has his centre sets no hall (Dave 27 Dec 2026: Pax picks it): %s" % early_hall)
	clock += 1800.0
	town.tick(1.0)
	check(town.staff.size() == 1, "no planner after half an hour")
	clock += 1800.0
	town.tick(1.0)
	check(town.staff.size() == 2 and str(town.staff["town_1_npc2"]["name"]) == "Pax", "Tom hires Pax after an hour")
	clock += 3600.0
	town.tick(1.0)
	check(town.staff.size() == 6, "Tom hires the three workers and the Store Master an hour later (%d staff)" % town.staff.size())
	var women: Array = town.staff.values().filter(func(r): return town.is_woman(r))
	check(not town.is_woman(town.staff["town_1_npc1"]) and not town.is_woman(town.staff["town_1_npc2"]) and women.size() >= 2 and women.size() <= 3, "even men and women (Dave 20 Dec 2026): Tom and Pax men, the workers make it even (%d women of 6)" % women.size())
	check(women.all(func(r): return str(r["body"]) == "body_2" and str(r["hair"]) != "" and not (town.cfg["worker_names"] as Array).has(str(r["name"]))), "a woman: Body B, her own hair, a woman's name")
	var her_row: Array = npcs.roster().filter(func(row): return str(row[0]) == str(women[0]["id"]))[0]
	check(her_row.size() >= 8 and str(her_row[6]) == "body_2" and str(her_row[7]) == str(women[0]["hair"]), "the roster sends her body and hair %s" % str(her_row))
	check(town.towns[0].has("centre") and town.towns[0].has("yard") and town.towns[0]["hall"] != null and is_equal_approx(float(town.towns[0]["hall"]["x"]), float(town.towns[0]["centre"]["hall_site"][0])),
		"Pax sets the hall at his own hall site and plans the yard for it (%s)" % str(town.towns[0]["hall"]))
	check(npcs.npcs.size() >= 5 and npcs.npcs.has("town_1_npc1"), "staff walk as NPCs")
	var tom: Dictionary = town.staff["town_1_npc1"]
	check((tom["traits"] as Dictionary).size() == 7, "seven traits stored")
	check(town.admin_act("admin", Vector3(1020.0, 0.0, 1010.0)).contains("staff"), "a third press reports the town")

	var funds: int = int(town.towns[0]["funds_copper"])
	clock += DAY   # next work day, 9 AM
	town.tick(1.0)
	check(int(town.towns[0]["funds_copper"]) == funds - 143, "a day's wages paid: Tom 27, Pax 23, the Store Master 30, 3 workers 21 each (meals and a bed) with no output yet (%d -> %d)" % [funds, int(town.towns[0]["funds_copper"])])
	town.tick(1.0)
	check(int(town.towns[0]["funds_copper"]) == funds - 143, "paid once a day")
	check(town.paid_today("town_1_npc3"), "a worker is paid today")
	check(funds == town.start_funds() and int(town.towns[0]["paydays"]) == 1, "the flag's funds are start_funds(); a pay day counted (%d paydays)" % int(town.towns[0].get("paydays", -1)))

	town.towns[0]["funds_copper"] = 50
	clock += DAY
	town.tick(1.0)
	check(town.paid_today("town_1_npc1") and not town.paid_today("town_1_npc5"), "funds ran out: the first staff are paid, the last are not")
	check(str(town.towns[0]["log"].back()[2]).contains("unpaid"), "the day's log names the unpaid")

	# Town founding review S5: a broke town's founding crew (Tom, Pax, the workers) makes the morning's stone tools unpaid; a miner stays home.
	var t_b: Dictionary = town.towns[0]
	var t_snap: Dictionary = t_b.duplicate(true)   # this block's pay day must not change the checks after it: all put back at its end
	var staff_snap: Dictionary = town.staff.duplicate(true)
	town.cfg["startup"] = startup_cfg
	t_b["startup"] = true
	town.staff["town_1_m9"] = {"id": "town_1_m9", "town": "town_1", "name": "Dag", "role": "miner", "wage_copper": 20, "paid_day": -1, "slot": 9}
	(t_b["staff"] as Array).append("town_1_m9")
	t_b["funds_copper"] = 50
	var was_b: float = clock
	clock += DAY

	while not town._work_day(clock, t_b):
		clock += DAY

	town.tick(1.0)
	check(town._broke_crew(town.staff["town_1_npc5"]) and not town.paid_today("town_1_npc5") and town._broke_crew(town.staff["town_1_m9"]) and int(town.staff["town_1_m9"].get("owed_copper", 0)) == town._wage_due(town.staff["town_1_m9"]), "broke: the unpaid worker and miner work on; the town owes the wage (Dave 24 Dec 2026)")
	check(not town._broke_crew(town.staff["town_1_npc1"]), "Tom was paid: a normal day")
	check((t_b["log"] as Array).any(func(r): return str(r[2]).contains("the unpaid crew works on today")), "the town log says the crew works on unpaid")
	town.staff.erase("town_1_m9")
	town.cfg.erase("startup")
	t_b.clear()
	t_b.merge(t_snap)

	for sid in staff_snap:
		(town.staff[sid] as Dictionary).clear()
		(town.staff[sid] as Dictionary).merge(staff_snap[sid])

	clock = was_b

	var npc: Dictionary = npcs.npcs["town_1_npc3"]
	check(not town.plan(npc).has("away"), "on shift: not away")
	clock = floor(clock / DAY) * DAY + 22.0 * 3600.0
	check(town.plan(npc).has("sleep") or town.plan(npc).has("goal"), "at night, no inn yet: to his bed roll by the founding stone, never gone (Dave 21 Dec 2026)")

	# The worker day (plan stage 6): breakfast at the town fire before the shift, wages less two meals (paid to the meal vendor) at 7 AM,
	# dinner at the fire after the shift, then home.
	var night_clock: float = clock   # the steps after this block count days from here (their days off are fixed weekdays)
	var day0: float = floor(clock / DAY) * DAY + DAY

	while not town._work_day(day0):
		day0 += DAY

	var kitchen: FakeTrade = FakeTrade.new()
	town.trade = kitchen
	town.towns[0]["funds_copper"] = 100000
	clock = day0 + 6.5 * 3600.0
	var seat: Vector3 = town.fire_spot(town.staff["town_1_npc3"])
	var breakfast: Dictionary = town.plan(npc)
	check(breakfast.get("goal", Vector3.INF) == seat and seat.distance_to(Vector3(float(town.towns[0]["centre"]["stone"][0]), seat.y, float(town.towns[0]["centre"]["stone"][1]))) < 4.5, "6:30 AM: to breakfast round the founding stone (%s)" % str(breakfast))
	npc["pos"] = seat
	check(town.plan(npc).has("face"), "at the fire: eats, facing the stone")
	for sid in town.staff:
		town.staff[sid].erase("owed_copper")   # the wages owed from the short day above are settled here (their pay back: test_town_broke_crew)

	var purse0: int = int(town.staff["town_1_npc3"].get("purse", 0))
	clock = day0 + 7.0 * 3600.0
	town.towns[0]["ledger"] = [[town._day(clock) - 4, "Old", 1, 21, 0], [town._day(clock) - 3, "Kept", 1, 21, 0]] + (town.towns[0].get("ledger", []) as Array).filter(func(row): return int(row[0]) >= town._day(clock) - 3)   # a row too old for the ledger's 3 days and one just inside them
	town.tick(1.0)
	var ledger_names: Array = (town.towns[0]["ledger"] as Array).map(func(row): return str(row[1]))
	check(not ledger_names.has("Old") and ledger_names.has("Kept"), "the pay day trims the ledger to its last 3 days, so town.json does not grow a row a worker a day (%s)" % str(ledger_names))
	check(kitchen.paid_in == 16 * 6 and int(town.staff["town_1_npc3"]["purse"]) == purse0 + 5, "7 AM: each wage pays two meals (16) to the kitchen; no inn yet, so the worker keeps the bed money 5 (%d, purse %d)" % [kitchen.paid_in, int(town.staff["town_1_npc3"]["purse"])])

	# The tool rule (plan stage 6): a hire brings two stone axes and two wooden hoes. A log step wears one axe; at 0 uses it breaks. At the wage
	# pay the manager buys the highest tier on sale that the funds pay for; without a tool the worker takes no order that needs it.
	var w: Dictionary = town.staff["town_1_npc3"]
	check(town.tools_of(w, "axe") == 2 and town.tools_of(w, "hoe") == 2 and town.tools_of(w, "pick") == 2, "a hired worker has 2 axes, 2 hoes and 2 picks for the rocks on the road (R-NPC-TOWN-ROAD-CLEAR) (%s)" % str(w.get("tools")))
	check(kitchen.tools_sold == 0, "the 7 AM check buys nothing while the worker has 2 of each")

	for tool in w["tools"]:
		if str(tool["class"]) == "axe":
			tool["uses"] = 3.0

	var cut: Dictionary = {"kind": "log", "workers": ["town_1_npc3"]}
	town._wear(town.towns[0], cut)
	check(town.tools_of(w, "axe") == 1 and town.has_tool(w, "log"), "one log step (3 uses) breaks an axe at 3 uses; the second axe works")
	town._wear(town.towns[0], cut)
	check(not town.has_tool(w, "log") and town.has_tool(w, "haul") and town.has_tool(w, "road"), "both axes broken: no log order; haul and road orders still")
	# NPC same rules (Dave 23 Dec 2026): a road wears the hoe by the station, as a player's hoe road (1 use every 4 stations), not by the step.
	var hoe_was: float = float((w["tools"] as Array).filter(func(tool): return str(tool["class"]) == "hoe")[0]["uses"])
	var road_cut: Dictionary = {"kind": "road", "workers": ["town_1_npc3"]}
	town._wear(town.towns[0], road_cut)
	town._wear(town.towns[0], road_cut, float(town.cfg["tools"]["uses_a_station"]["road"]))
	check(is_equal_approx(float((w["tools"] as Array).filter(func(tool): return str(tool["class"]) == "hoe")[0]["uses"]), hoe_was - 0.25),
		"a road step wears no hoe; a finished station wears 0.25 of it (%s)" % str(w["tools"]))
	var hoe_uses: Callable = func(rec: Dictionary) -> float: return float((rec["tools"] as Array).filter(func(tool): return str(tool["class"]) == "hoe")[0]["uses"])
	town.staff["rw2"] = {"id": "rw2", "town": "town_1", "role": "worker", "name": "Rob", "tools": [{"id": "wooden_hoe", "class": "hoe", "uses": 100.0}, {"id": "wooden_hoe", "class": "hoe", "uses": 100.0}]}
	var road_items = town.items
	town.items = FakeItems.new()   # every station done in one step
	var two_road: Dictionary = {"id": "rt_road", "kind": "road", "workers": ["town_1_npc3", "rw2"], "a": [0.0, 0.0], "b": [10.0, 0.0], "n": 5, "i": 0, "lanes": [0.0]}
	var w_was: float = hoe_uses.call(w)

	for _n in 2:
		town._wear(town.towns[0], two_road)
		town._step_job(town.towns[0], two_road)

	check(int(two_road["i"]) == 2 and is_equal_approx(hoe_uses.call(w), w_was - 0.25) and is_equal_approx(hoe_uses.call(town.staff["rw2"]), 99.75),
		"two road stations with two workers: each one's hoe wears 0.25, in turn (%s)" % str(town.staff["rw2"]["tools"]))
	# R-NPC-TOWN-ROAD-CLEAR (Dave 26 Dec 2026): a rock on the road is mined first with the worker's own pick, a blow a step; the stones go to the yard
	# (the town stores); then the station. A rock back on a finished piece gets a rocks_only order that no road stage waits on.
	var rr = preload("res://src/stream/town_road_rocks.gd")
	var st_items = town.items
	var rk_items: FakeItems = FakeItems.new()
	town.items = rk_items
	rk_items.rock_stones = 4
	var rk_pile_m: float = float(town.cfg.get("roads", {}).get("stone_pile_m", 40.0))
	town.cfg["roads"]["stone_pile_m"] = 1.0e9   # the checks below carry the stones to the yard; the roadside pile is checked after them
	town.staff["rk_w"] = {"id": "rk_w", "town": "rkt", "role": "worker", "name": "Rok", "tools": [{"id": "stone_pickaxe", "class": "pick", "uses": 100.0}, {"id": "wooden_hoe", "class": "hoe", "uses": 100.0}]}
	var rk_t: Dictionary = {"id": "rkt", "jobs": [], "log": [], "staff": ["rk_w"], "yard": {"x": 0.0, "z": 0.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0, "goods": [], "piles": {}}}
	var rk_road: Dictionary = {"id": "rk_road", "kind": "road", "workers": ["rk_w"], "a": [20095.0, 5005.0], "b": [20105.0, 5005.0], "n": 5, "i": 0, "lanes": [0.0]}
	rk_t["jobs"] = [rk_road]
	town._step_job(rk_t, rk_road)
	check(rk_road.has("rock") and int(rk_road["i"]) == 0 and rr.spot(town, rk_t, rk_road, Vector2.ZERO) == Vector2(20100.0, 5005.0) and town._hold_for(town.staff["rk_w"], rk_road) == ["stone_pickaxe", "pick"],
		"a rock on the road: the station waits, the worker walks to the rock with his pickaxe in hand (%s)" % str(rk_road))

	for _n in 4:
		town._step_job(rk_t, rk_road)

	check(bool(rk_road.get("deliver", false)) and int(rk_road["pack"].get("3", 0)) == 4 and int(rk_road["i"]) == 0 and is_equal_approx(float(town.staff["rk_w"]["tools"][0]["uses"]), 98.0),
		"two blows wear the pick 1 each; the rock gone, the 4 stones go to the yard (%s)" % str(rk_road))
	town._deliver(rk_t, rk_road)
	town._step_job(rk_t, rk_road)
	check(int(rk_items.goods_laid.back()[1]) == 4 and not rk_road.has("rock") and int(rk_road["i"]) == 1, "the stones are on the yard's pile; then the station is worked (%s)" % str(rk_road))
	var rk_piece: Dictionary = {"id": "rkt_fresh_1", "kind": "road", "name": "River Rd section 1", "a": [20095.0, 5005.0], "b": [20105.0, 5005.0], "n": 5, "i": 5, "state": "done", "lanes": [-1.0, 1.0], "prio": 3}
	rk_t["jobs"] = [rk_piece]
	rr.day(town, rk_t)
	check((rk_t["jobs"] as Array).size() == 1, "no rock on the finished road: no order")
	var rk_old_clock: Callable = town.game_seconds
	var rk_clock: Array = [100.0 * 86400.0 + 8.0 * 3600.0]
	town.game_seconds = func(): return rk_clock[0]
	rk_items.mine_wait = true
	rk_items.rock_stones = 3
	var rk_k: int = int(rk_t.get("rock_check", 0))
	rr.day(town, rk_t)
	check((rk_t["jobs"] as Array).size() == 1 and rk_t.has("rock_wait") and int(rk_t["rock_check"]) == rk_k, "cells not laid out (wait): no order, and the same piece is asked again later today (review #3121)")
	rk_items.mine_wait = false
	rr.retry(town, rk_t)
	check((rk_t["jobs"] as Array).size() == 1, "no retry before roads.rock_retry_h")
	rk_clock[0] += 0.5 * 3600.0
	rr.retry(town, rk_t)
	check((rk_t["jobs"] as Array).size() == 2 and not rk_t.has("rock_wait"), "the retry finds the respawned rock once the cells are laid out (%s)" % str(rk_t["jobs"]))
	town.game_seconds = rk_old_clock
	rr.day(town, rk_t)
	var rk_job: Dictionary = rk_t["jobs"][-1]
	check((rk_t["jobs"] as Array).size() == 2 and bool(rk_job.get("rocks_only", false)) and bool(rk_job.get("spur", false)) and is_equal_approx(float(rk_job["reach"]), 3.0) and town._piece_key(rk_t, rk_job) == "",
		"a rock back on River Rd: one rocks_only order (both lanes), not a main road piece, so no road stage waits on it (%s)" % str(rk_t["jobs"]))
	rk_job["workers"] = ["rk_w"]

	for _n in 6:
		town._step_job(rk_t, rk_job)

	check(bool(rk_job.get("deliver", false)) and int(rk_job["pack"].get("3", 0)) == 3, "the rocks order mines the rock; its 3 stones go to the yard (%s)" % str(rk_job))
	town._deliver(rk_t, rk_job)
	town._step_job(rk_t, rk_job)
	check(str(rk_job.get("state", "")) == "done" and str(rk_t["log"].back()).contains("clear of rocks"), "then the order ends: the road is clear (%s)" % str(rk_t["log"].back()))
	rr.day(town, rk_t)
	check((rk_t["jobs"] as Array).size() == 1, "the done rocks order is dropped the next morning")
	# Far from the yard the stones go on a town pile beside the road; the stone haul brings them in after the main roads (coordinator 27 Dec 2026,
	# Lane A 6908271a: each 20-stone walk to the yard took near a game hour).
	town.cfg["roads"]["stone_pile_m"] = rk_pile_m
	rk_items.rock_stones = 4
	var far_road: Dictionary = {"id": "rkt_fresh_2", "kind": "road", "name": "River Rd section 2", "workers": ["rk_w"], "a": [20095.0, 5005.0], "b": [20105.0, 5005.0], "n": 5, "i": 0, "lanes": [0.0]}
	rk_t["jobs"] = [far_road]

	for _n in 5:
		town._step_job(rk_t, far_road)

	var heap: Dictionary = rk_t.get("stone_piles", {}).get("rkt_fresh_2", {})
	var heap_at: Vector2 = Vector2(float(heap.get("at", [0.0, 0.0])[0]), float(heap.get("at", [0.0, 0.0])[1]))
	check(not bool(far_road.get("deliver", false)) and int(heap.get("3", -1)) > 0 and int(rk_items.goods_laid.back()[1]) == 4 and absf(absf(heap_at.y - 5005.0) - 5.0) < 0.2 and (far_road.get("pack", {}) as Dictionary).is_empty()
		and (rk_t["log"] as Array).any(func(l): return str(l).contains("pile beside the road")),
		"far from the yard: the 4 stones go on a heap 5 m beside the road, no walk to the yard (%s, %s)" % [str(heap), str(far_road)])
	var haul: Dictionary = {"id": "rkt_stonehaul", "kind": "road", "name": "the roadside stone", "workers": ["rk_w"], "a": [heap_at.x, heap_at.y], "b": [heap_at.x + 1.0, heap_at.y], "n": 1, "i": 0,
		"spur": true, "rocks_only": true, "stone_haul": true, "piles": [[int(heap["3"]), "3", heap_at.x, heap_at.y]]}
	rk_t["jobs"] = [haul]
	town._step_job(rk_t, haul)
	town._step_job(rk_t, haul)
	check(bool(haul.get("deliver", false)) and int(haul["pack"].get("3", 0)) == 4 and rk_items.crew_pile_count(int(heap["3"]), "rkt") == 0, "the stone haul takes the heap's 4 stones and carries them to the yard (%s)" % str(haul))
	town._deliver(rk_t, haul)
	town._step_job(rk_t, haul)
	check(str(haul.get("state", "")) == "done" and str(rk_t["log"].back()).contains("roadside stone is in the yard"), "no heap left: the haul is done; the yield is in the town stores (%s)" % str(rk_t["log"].back()))
	rk_t["yard"]["goods"] = []   # the yard has no stone: the checks above delivered some there (Lane B 34119d30: the builder took the yard's 4 first)
	rk_t["yard"]["piles"] = {}
	var heap_id: int = rk_items.crew_pile_goods(-1, Vector3(20100.0, 0.0, 5000.0), 3, 30, "rkt")
	rk_t["stone_piles"] = {"rkt_fresh_2": {"3": heap_id, "at": [20100.0, 5000.0]}}
	var heap_hall: Dictionary = {"id": "rkt_hall", "kind": "build", "name": "the hall", "stock": {}, "spare": {}, "at": [20090.0, 5010.0]}
	check(town._build_take(rk_t, heap_hall, "stone", 20) == 20 and rk_items.crew_pile_count(heap_id, "rkt") == 10,
		"the hall needs 20 stone, the yard has none: the builder takes them off the roadside heap (town thread review 27 Dec 2026) (%d left)" % rk_items.crew_pile_count(heap_id, "rkt"))
	rk_t.erase("stone_piles")
	rk_items.rock_stones = 4
	var rk_field: Dictionary = {"id": "rk_field", "kind": "road", "workers": ["rk_w"], "a": [20095.0, 5005.0], "b": [20105.0, 5005.0], "n": 5, "i": 0, "lanes": [0.0]}
	rk_t["places"] = {"rock": [20100.0, 5005.0, 300.0]}
	rk_t["jobs"] = [rk_field]
	town._step_job(rk_t, rk_field)
	check(not rk_field.has("rock"), "a boulder of the field at the road's end is the miners': the road station does not stop for it (Lane A f203b5eb) (%s)" % str(rk_field))
	rk_t.erase("places")
	town.items = st_items
	town.staff.erase("rk_w")   # the rock test's worker leaves (a reload below counts the staff)
	# NPC same rules (Dave 23 Dec 2026): a levelling edit wears the shovel 0.25 (a player's Level stroke: 4 edits, 1 wear), the cut soil is the crew's own and
	# pays the fills, and what is left over goes to the yard at the end.
	var lv_items: FakeItems = town.items
	lv_items.level_made = 3
	lv_items.level_soil = 5
	town.staff["lv_w"] = {"id": "lv_w", "town": "lvt", "role": "worker", "name": "Lev", "tools": [{"id": "wooden_shovel", "class": "shovel", "uses": 100.0}]}
	var lv: Dictionary = {"id": "lv", "kind": "lot", "rows": 0, "row": 0, "patches": [[0.0, 0.0]], "i": 0, "tries": 0.0, "workers": ["lv_w"], "y": 10.0}
	var lvt: Dictionary = {"id": "lvt", "jobs": [lv], "log": [], "staff": ["lv_w"], "yard": {"x": 0.0, "z": 0.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0, "goods": ["62"], "piles": {"62": 900}}}
	town._wear(lvt, lv)
	town._step_job(lvt, lv)
	check(is_equal_approx(float(town.staff["lv_w"]["tools"][0]["uses"]), 99.25) and int(lv.get("soil", 0)) == 5, "a levelling stroke of 3 edits: the shovel wears 0.75 (a player's 4 edits a wear), the cut soil is the crew's (%s, %d)" % [str(town.staff["lv_w"]["tools"]), int(lv.get("soil", 0))])
	lv_items.level_made = 0
	lv_items.level_soil = 0
	town._step_job(lvt, lv)
	var laid_was: int = lv_items.goods_laid.size()
	check(town._step_job(lvt, lv) and lv_items.goods_laid.size() == laid_was + 1 and int(lv_items.goods_laid.back()[1]) == 5 and int(lv["soil"]) == 0, "levelled: the 5 soil left over go to the yard")
	# A patch left low for want of soil goes once to the back of the list: the cuts of the patches after it may pay for it.
	var lv2: Dictionary = {"id": "lv2", "kind": "lot", "rows": 0, "row": 0, "patches": [[0.0, 0.0], [4.0, 0.0]], "i": 0, "tries": 0.0, "workers": ["lv_w"], "y": 10.0}
	lvt["jobs"] = [lv2]
	lv_items.level_short = true
	town._step_job(lvt, lv2)
	check(int(lv2["i"]) == 1 and (lv2["patches"] as Array).size() == 3, "a patch short of soil goes to the back of the list (%s)" % str(lv2["patches"]))
	lv_items.level_short = false
	town._step_job(lvt, lv2)
	lv_items.level_short = true
	town._step_job(lvt, lv2)
	lv_items.level_short = false
	check(int(lv2["i"]) == 3 and (lv2["patches"] as Array).size() == 3 and town._step_job(lvt, lv2), "short again at the back: it does not go back a second time, the job ends (%s)" % str(lv2["patches"]))
	# No soil of its own and the yard has some: the crew walks to the yard's soil pile and carries a load back (NPC same rules, Dave 23 Dec 2026).
	lv_items.piles[900] = 30
	lv_items.item_pos[900] = Vector3(-12.0, 10.0, -8.0)
	var lv3: Dictionary = {"id": "lv3", "kind": "lot", "rows": 0, "row": 0, "patches": [[0.0, 0.0]], "i": 0, "tries": 0.0, "workers": ["lv_w"], "y": 10.0}
	lvt["jobs"] = [lv3]
	town.towns.append(lvt)   # work_spot reads the board
	lv_items.level_short = true
	town._step_job(lvt, lv3)
	check(lv3.has("go") and int(lv3["i"]) == 0 and int(lv_items.piles[900]) == 30 and town.work_spot(town.staff["lv_w"]) == lv_items.item_pos[900], "short of soil with none of its own: the crew walks to the yard's soil (%s)" % str(lv3.get("go", {})))
	town._step_job(lvt, lv3)
	check(not lv3.has("go") and int(lv3["soil"]) == 20 and int(lv_items.piles[900]) == 10, "at the pile they take a load of 20 soil and walk back to the patch (%d)" % int(lv3.get("soil", 0)))
	lv_items.level_short = false
	lv_items.item_pos.erase(900)
	lv3["soil"] = 2   # a load's last 2 units: too few for the next fill
	lv_items.piles[900] = 30
	lv_items.item_pos[900] = Vector3(-12.0, 10.0, -8.0)
	lv_items.level_short = true
	town._step_job(lvt, lv3)
	check(lv3.has("go") and int(lv3["i"]) == 0, "2 soil left and a fill it cannot pay: the crew goes for another load")
	lv3.erase("go")
	lv3["soil"] = 20
	lv_items.level_short = false
	lv_items.item_pos.erase(900)
	# A cut in sand gives sand, as a player's: it cannot fill, so it goes to the yard at the end.
	lv_items.level_got = [3, 4]
	lv_items.level_made = 1
	town._step_job(lvt, lv3)
	lv_items.level_got = []
	lv_items.level_made = 0
	check(int(lv3.get("dug", {}).get("3", 0)) == 4 and int(lv3["soil"]) == 20, "a cut that gave 4 of another material keeps it apart from the soil (%s)" % str(lv3.get("dug", {})))
	town._step_job(lvt, lv3)
	var laid_n: int = lv_items.goods_laid.size()
	check(town._step_job(lvt, lv3) and lv_items.goods_laid.size() == laid_n + 2 and not lv3.has("dug"), "levelled: the soil and the 4 cut stones go to the yard")
	# NPC same rules (Dave 23 Dec 2026): each hand carries a player's load of Soil by weight (hand_kg; the fake's Soil is 10 kg, so hand_kg 400 = 40),
	# and at the yard each hand who came takes his own load only (Lane A 28f70c68: the hall lot 93 hand-hours at 20 Soil a walk).
	var bk: Dictionary = town.cfg["store_master"]["by_kg"]
	var bk_was: Array = [bk.get("on", false), bk.get("hand_kg", 42.0)]
	bk["on"] = true
	bk["hand_kg"] = 400.0
	town.staff["lv_x"] = {"id": "lv_x", "town": "lvt", "role": "worker", "name": "Lex", "tools": [{"id": "wooden_shovel", "class": "shovel", "uses": 100.0}]}
	var lv4: Dictionary = {"id": "lv4", "kind": "lot", "rows": 0, "row": 0, "patches": [[0.0, 0.0]], "i": 0, "tries": 0.0, "workers": ["lv_w", "lv_x"], "y": 10.0}
	lvt["jobs"] = [lv4]
	lv_items.piles[900] = 200
	lv_items.item_pos[900] = Vector3(-12.0, 10.0, -8.0)
	lv_items.level_short = true
	town._step_job(lvt, lv4)
	check(int(lv4.get("go", {}).get("n", 0)) == 80 and int(lv4["go"].get("per", 0)) == 40 and int(lv4["go"].get("hands", 0)) == 2, "a crew of 2 sets off for a player's load of Soil each by weight (%s)" % str(lv4.get("go", {})))
	town.staff["lv_x"]["lie_down"] = true   # one hand lies down on the way
	town._step_job(lvt, lv4)
	check(lv4.has("go") and int(lv4.get("soil", 0)) == 0 and int(lv_items.piles[900]) == 200, "one hand at the pile: he waits for the other, nothing taken")
	clock += float(bk.get("wait_h", 0.5)) * 3600.0 + 1.0
	town._step_job(lvt, lv4)
	check(not lv4.has("go") and int(lv4["soil"]) == 40 and int(lv_items.piles[900]) == 160, "past wait_h the one there takes his own load only, not the crew's (%d)" % int(lv4.get("soil", 0)))
	lv_items.level_short = false
	lv_items.item_pos.erase(900)
	town.staff.erase("lv_x")
	bk["on"] = bk_was[0]
	bk["hand_kg"] = bk_was[1]
	town.towns.erase(lvt)
	town.staff.erase("lv_w")
	town.items = road_items
	town.staff.erase("rw2")
	kitchen.offers = {"axe": [["ithren", "copper_axe", 55, 1800, 42], ["hob", "stone_axe", 14, 900, 11]]}
	var funds_was: int = int(town.towns[0]["funds_copper"])
	# NPC same rules (Dave 23 Dec 2026: no free materials): a stone axe takes its stone, stick and twine off the town's stock.
	var kit_items: FakeItems = FakeItems.new()   # its recipes: a stone axe of 1 stone, 1 stick, 2 twine; its crates hold the stock
	town.items = kit_items
	var crates_was: Dictionary = town.towns[0].get("crates", {})
	town.towns[0]["crates"] = {"stone": 91, "stick": 92, "twine": 93}
	kit_items.stores[91] = {"stone": 0}
	kit_items.stores[92] = {"stick": 0}
	kit_items.stores[93] = {"twine": 0}
	var axes_was: int = town.tools_of(w, "axe")
	check(town._make_own(town.towns[0], w, "axe", "stone_axe") == "stone" and town.tools_of(w, "axe") == axes_was, "no stone, stick or twine in stock: he makes no stone axe; stone is the first good short")
	kit_items.stores[91] = {"stone": 9}
	kit_items.stores[92] = {"stick": 9}
	kit_items.stores[93] = {"twine": 18}
	w["purse"] = 60
	town._check_tools(town.towns[0], w)
	check(town.tools_of(w, "axe") == 2 and int(w["purse"]) == 5 and kitchen.tools_sold == 1 and int(town.towns[0]["funds_copper"]) == funds_was, "purse 60: he buys one copper axe (55, the highest tier) himself, then makes his own stone axe; the town pays nothing (%d axes, purse %d)" % [town.tools_of(w, "axe"), int(w["purse"])])

	for tool in w["tools"]:
		if str(tool["class"]) == "axe":
			tool["uses"] = 0.0   # both axes broken (his picks stay whole: they would take the same stone)

	w["purse"] = 0
	town._check_tools(town.towns[0], w)
	check(town.tools_of(w, "axe") == 2 and kitchen.tools_sold == 1, "no savings: he makes two stone axes; nobody buys one")
	var used_stone: int = 9 - int(kit_items.stores[91]["stone"])
	check(used_stone >= 2 and 9 - int(kit_items.stores[92]["stick"]) == used_stone and 18 - int(kit_items.stores[93]["twine"]) == 2 * used_stone,
		"each stone axe took 1 stone, 1 stick and 2 twine off the stock (%s)" % str([kit_items.stores[91], kit_items.stores[92], kit_items.stores[93]]))
	town.towns[0]["crates"] = crates_was
	town.items = road_items
	w.erase("own_fetch")
	w["purse"] = 70
	town._spend_savings(town.towns[0], w)
	var ids: Array = (w["tools"] as Array).filter(func(tool): return float(tool["uses"]) > 0.0).map(func(tool): return str(tool["id"]))
	check(town.tools_of(w, "axe") == 2 and ids.has("copper_axe") and ids.has("stone_axe") and int(w["purse"]) == 15, "savings: a copper axe in place of a stone axe (%s, purse %d)" % [str(ids), int(w["purse"])])
	town._spend_savings(town.towns[0], w)
	check(int(w["purse"]) == 15, "one buy a pay, and not without the money")
	town.cfg["pay"]["piece_day_copper"] = 4
	w["earned"] = 0.0
	var log_job: Dictionary = {"kind": "log", "workers": ["town_1_npc3"]}

	town.towns[0]["pace"] = {"log": 66.0}   # the town measured 66 log steps a stone-pace worker-day

	for _n in 60:   # 60 steps of one worker earn 60/66 of the day's 4
		town._credit(town.towns[0], log_job)

	check(absf(float(w["earned"]) - 4.0 * 60.0 / 66.0) < 0.01 and town._wage_due(w) == 24, "output pay: 60 log steps earn %.2f; the next wage is 21 + 3" % float(w["earned"]))
	town._measure_pace(town.towns[0])
	check(absf(float(town.towns[0]["pace"]["log"]) - lerpf(66.0, 60.0 / town._speed(w, "log"), 0.3)) < 0.01 and (w["steps_day"] as Dictionary).is_empty(), "the pay eases the town's measure toward the day's 60 steps at stone pace and skill 1 (%.1f)" % float(town.towns[0]["pace"]["log"]))
	town.towns[0].erase("pace")
	check(absf(town._pace(town.towns[0], "log") - float(town.cfg["log_steps_per_hour"]) * 11.0 * 0.25) < 0.01, "no measure yet: a quarter of the full day's steps (log_steps_per_hour x the 11 h shift)")
	var report: String = town.admin_act("admin", Vector3(1020.0, 0.0, 1010.0))
	check(report.contains("Day | Worker | Value of resources | Salary | Bonus") and report.contains(" | 0 | 21 | 0"), "the town report shows the pay ledger, a row a worker a day: %s" % report)
	var kinds_n: int = (town.towns[0]["jobs"] as Array).map(func(j): return str(j["kind"])).reduce(func(acc, k): return acc if acc.has(k) else acc + [k], []).size()
	check(report.split("Orders: ")[1].split(".")[0].split("; ").size() == kinds_n, "the report counts the orders by kind, one entry a kind (Dave 21 Dec 2026: the list filled the screen)")
	var works_before: Array = (town.towns[0].get("works", []) as Array).duplicate()
	town.towns[0]["works"] = works_before + ["inn"]
	w["purse"] = 10
	var funds_inn: int = int(town.towns[0]["funds_copper"])
	town._pay_inn(town.towns[0], w)
	check(int(w["purse"]) == 5 and int(town.towns[0]["funds_copper"]) == funds_inn + 5, "with the inn built a worker pays 5 for his bed, into the town funds")
	town.towns[0]["works"] = works_before
	w.erase("tools")
	town._start_tools(w)   # the starter kit back: the later checks need the worker's hoes
	var old_pick: Dictionary = {"role": "miner", "tools": [{"id": "stone_pickaxe", "class": "pickaxe", "uses": 10.0}]}
	check(town.tools_of(old_pick, "pick") == 1 and town.has_tool(old_pick, "mine"), "a pickaxe saved under the old class name counts as a pick")
	town.towns[0]["funds_copper"] = 100000
	clock = day0 + 19.0 * 3600.0
	check(town.plan(npc).has("face"), "7 PM: dinner at the fire")
	clock = day0 + 22.5 * 3600.0
	check(town.plan(npc).has("sleep") or town.plan(npc).has("goal"), "10:30 PM: to sleep at the camp")
	var day_off: float = day0

	while town._work_day(day_off):
		day_off += DAY

	clock = day_off + 6.5 * 3600.0
	check(not town.plan(npc).has("face"), "a day off: no breakfast at the fire")
	clock = day_off + 10.0 * 3600.0
	var off_plan: Dictionary = town.plan(npc)
	check(not off_plan.has("sleep") and (off_plan.has("face") or off_plan.has("goal")), "a day off, 10 AM: awake by the fire, not asleep (Dave 21 Dec 2026: they all slept on into the day) %s" % str(off_plan))
	town.trade = null
	clock = night_clock

	town.save()
	var again: Array = _make()
	check(again[0].staff.size() == 6 and again[1].npcs.has("town_1_npc5"), "staff back after a reload")
	check(again[0].staff.values().filter(func(r): return again[0].is_woman(r)).size() == women.size() and str(again[1].npcs[str(women[0]["id"])]["body"]) == "body_2", "the women stay women after a reload")
	var saved_path: String = town.store_dir + "/" + town.FILE
	var saved_text: String = FileAccess.get_file_as_string(saved_path)
	check(saved_text != "" and not saved_text.contains("\t") and not saved_text.contains("\n"), "town.json is written compact (%d bytes)" % saved_text.length())
	var pretty: FileAccess = FileAccess.open(saved_path, FileAccess.WRITE)
	pretty.store_string(JSON.stringify(JSON.parse_string(saved_text), "\t"))   # an older save, written with tabs
	pretty.close()
	var old_save: Array = _make()
	check(old_save[0].staff.size() == 6 and old_save[1].npcs.has("town_1_npc5"), "an older tab-indented town.json still loads")
	var kept: Dictionary = again[0].staff["town_1_npc1"]["traits"]

	for trait_id in tom["traits"]:
		check(int(kept.get(trait_id, -1)) == int(tom["traits"][trait_id]), "trait %s never rerolls" % trait_id)

	# Pax's plan and the crews' work (Dave 19 Dec 2026): a yard at the circle's edge, the road to it, then the yard; work only by paid workers on shift.
	var t2: Dictionary = again[0].towns[0]
	check(str(t2["centre"]["layout"]) == "square" and (t2["jobs"] as Array).size() == 7, "flat ground: a square centre; four path orders, then the road, the yard and the haul")
	check(t2.has("yard") and (t2["jobs"] as Array).map(func(j): return str(j["kind"])) == ["path", "path", "path", "path", "road", "yard", "haul"], "Pax set the centre paths, then the yard's three jobs")
	check((t2["jobs"] as Array).back()["after"] == ["%s_road1" % t2["id"], "%s_yard1" % t2["id"]], "the haul waits for the yard's road and the yard only")
	var yard_d: float = Vector2(float(t2["yard"]["x"]) - 1000.0, float(t2["yard"]["z"]) - 1000.0).length()
	check(yard_d > 100.0 and yard_d < 200.0, "the yard is near the circle's edge (%d m)" % int(yard_d))
	var fake: FakeItems = FakeItems.new()
	again[0].items = fake
	again[0].cfg["works"]["blacksmith"].erase("early")   # these checks follow the miners and Pax: the yard smithy after the sawmill, as before (day-2 smithy: _test_smithy_day2)
	t2["funds_copper"] = 100000
	clock = floor(clock / DAY) * DAY + DAY * 7.0 + 6.0 * 3600.0   # day 109 (a work day), 6 AM
	again[0].tick(1.0)
	clock += 3600.0
	again[0].tick(1.0)   # 7 AM: wages paid, the first work step
	var worker: Dictionary = again[1].npcs["town_1_npc3"]
	check(again[0].plan(worker).has("goal") or again[0].plan(worker).get("work", false), "a paid worker on shift goes to the work")
	var w_ids: Array = ["town_1_npc3", "town_1_npc4", "town_1_npc5"]
	_walk(again[0], again[1], w_ids)
	var first: Array = w_ids.map(func(id): return str(again[0].order_of(again[0].staff[id]).get("kind", "")))
	check(first == ["path", "path", "path"], "the centre paths come first (%s)" % str(first))

	for job in t2["jobs"]:
		if str(job["kind"]) == "path":   # the paths are built (the road's own stepping is tested below)
			job["state"] = "done"
			job["done"] = true
			job["workers"] = []

	_walk(again[0], again[1], w_ids)
	var held: Array = w_ids.map(func(id): return str(again[0].order_of(again[0].staff[id]).get("kind", "")))
	check(held.count("road") == 3, "roads first: all three workers on the road, the yard waits (Dave 21 Dec 2026) (%s)" % str(held))
	check(str(t2["jobs"][6]["state"]) == "open" and (t2["jobs"][6]["workers"] as Array).is_empty(), "the haul waits for the road and the yard")
	var road_holder: String = w_ids[held.find("road")]

	for k in 30:   # half a game hour: the piece is not done yet at road_steps_per_hour 80 (NPC_NEEDS_PLAN 3.13; an hour at 40 before)
		clock += 60.0
		again[0].tick(1.0)
		_walk(again[0], again[1], w_ids)

	var front: int = int(t2["jobs"][4]["i"])
	check(front > 0 and str(t2["jobs"][4]["state"]) == "working", "the road moves while its workers are at the front (%d)" % front)
	clock = floor(clock / DAY) * DAY + 19.0 * 3600.0   # 7 PM: the shift is over
	again[0].tick(1.0)
	check(str(t2["jobs"][4]["state"]) == "stopped" and (t2["jobs"][4]["workers"] as Array).is_empty() and int(t2["jobs"][4]["i"]) == front, "the road order stops at the shift end and keeps its front")
	clock = floor(clock / DAY) * DAY + DAY * 3.0 + 7.0 * 3600.0   # day 112 (110 and 111 are days off), 7 AM
	again[0].tick(1.0)
	_walk(again[0], again[1], [road_holder])
	check(str(again[0].order_of(again[0].staff[road_holder]).get("kind", "")) == "road", "the road's worker takes the road again first")
	_walk(again[0], again[1], w_ids)

	for k in 660:
		clock += 60.0
		again[0].tick(1.0)
		_walk(again[0], again[1], w_ids)

	check(fake.stations >= int(t2["jobs"][4]["n"]), "the road was built station by station (%d of %d)" % [fake.stations, int(t2["jobs"][4]["n"])])
	check(fake.last_edits == int(again[0].cfg.get("road_edits_a_step", 1)), "a road step makes road_edits_a_step ground edits, a player's whole station (%d)" % fake.last_edits)
	check(bool(t2["jobs"][4].get("done", false)) and bool(t2["jobs"][5].get("done", false)), "road and yard done")
	var lot_levels: int = 0   # the town hall's lot is levelled once the yard is (town buildings from blueprints)

	for j in t2["jobs"]:
		if str(j.get("kind", "")) == "lot":
			lot_levels += int(j["i"])

	# Counted by place, not as all calls less the lot's patches: L1 (TownLots.spot_plan) passes over a lot patch whose every spot reaches a road,
	# with no crew_level call, so "calls - lot patches" came out short (Lane B d463fb09: 155 calls, 147 lot patches).
	var yard_patches: Array = t2["jobs"][5]["patches"]
	var yard_keys: Dictionary = {}

	for yp in yard_patches:
		yard_keys[Vector2(float(yp[0]), float(yp[1]))] = true

	var yard_levels: int = fake.level_at.filter(func(at): return yard_keys.has(at)).size()
	var yard_missed: int = yard_keys.keys().filter(func(k): return not fake.level_at.has(k)).size()
	check(yard_missed == 0 and yard_levels == yard_patches.size(), "every yard patch levelled once (%d yard calls for %d patches, %d missed; %d calls in all, %d lot patches)" % [yard_levels, yard_patches.size(), yard_missed, fake.levels, lot_levels])
	check(bool(t2["jobs"][6].get("done", false)), "the logs were hauled")
	check(fake.piles.size() == 1 and int(fake.piles.get(900, 0)) == 10 and int(t2.get("logs_piled", 0)) == 10, "ten logs on one pile (%s)" % str(fake.piles))

	# The manager's sale: from 10 AM the next day, the yard's logs go to a trader and the copper to the town funds.
	var sales: FakeTrade = FakeTrade.new()
	again[0].trade = sales
	again[0].cfg["sell_to"] = ["hob"]
	again[0].cfg["sell_logs_a_day"] = 20   # the sale walk itself (town.json sells only logs over quota since 870be9a0)
	clock = floor(clock / DAY) * DAY + DAY + 9.0 * 3600.0   # day 113, a work day
	again[0].tick(1.0)   # 9 AM: wages, no sale yet
	var before_sale: int = int(t2["funds_copper"])
	check(sales.bought == 0, "no sale before 10 AM")
	clock += 3600.0
	again[0].tick(1.0)
	again[0].tick(1.0)
	check(sales.bought == 0 and int(t2.get("lot_due", -1)) == again[0]._day(clock), "10 AM: the day's lot is due; nothing is sold from afar (Dave 21 Dec 2026)")
	var tom_id: String = str((t2["staff"] as Array).filter(func(id): return str(again[0].staff[id]["role"]) == "manager")[0])
	var tom_body: Dictionary = {"id": tom_id, "pos": Vector3(float(t2["x"]), 10.0, float(t2["z"]))}
	again[1].npcs["hob"] = {"id": "hob", "pos": Vector3(float(t2["x"]) + 120.0, 10.0, float(t2["z"]))}
	var walks: int = 0
	var at_yard: bool = false

	for _n in 200:
		var leg: Dictionary = again[0]._sell_round(t2, again[0].staff[tom_id], tom_body)

		if leg.has("goal"):
			walks += 1
			tom_body["pos"] = leg["goal"]
		elif leg.is_empty():
			break

		at_yard = at_yard or (t2.get("sell_round", {}) as Dictionary).has("lot")

	(again[1].npcs as Dictionary).erase("hob")
	check(walks >= 2 and at_yard and not t2.has("sell_round"), "Tom walks to the yard for the lot, then to the vendor (%d walks)" % walks)
	check(sales.bought == 10 and int(t2["funds_copper"]) == before_sale + 20, "Tom sold the ten logs for 20 copper, once (%d logs, funds %d -> %d)" % [sales.bought, before_sale, int(t2["funds_copper"])])
	check(int(fake.piles.get(900, -1)) == 0, "the pile is empty")
	var miners: int = (t2["staff"] as Array).filter(func(id): return str(again[0].staff[id]["role"]) == "miner").size()
	var inn_up: bool = str(t2.get("inn", {}).get("state", "")) == "built"   # base L1/L2 with the stack: hall and inn stand by day 113 here, and Tom hires the inn's staff (server_town.gd "for the inn")
	var first_staff: int = (t2["staff"] as Array).filter(func(id): return not str(again[0].staff[id]["role"]) in ["guard", "innkeeper"]).size()
	var hosts: int = (t2["staff"] as Array).filter(func(id): return str(again[0].staff[id]["role"]) == "innkeeper").size()
	check(hosts == (2 if inn_up else 0), "innkeepers come only once the inn stands (%d, inn built %s)" % [hosts, str(inn_up)])
	check(miners == 0 and first_staff == 6 and (t2["jobs"] as Array).filter(func(j): return str(j["kind"]) == "mine").is_empty(), "flat ground, no road to the mountains: no miners and no mine orders (%d miners, %d first staff, inn built %s)" % [miners, first_staff, str(inn_up)])

	# The hall set before Pax is hired: Pax plans when Tom hires him.
	var early: String = again[0].admin_act("admin", Vector3(6000.0, 0.0, 1000.0))
	var t3: Dictionary = again[0].towns[1]
	var hall_said: String = again[0].set_hall(t3, Vector3(6010.0, 0.0, 1000.0))
	check(early.contains("Tom") and hall_said.contains("Pax plans the work") and not t3.has("jobs"), "a hall before Pax waits for him: %s" % hall_said)
	clock += 3600.0
	again[0].tick(1.0)   # Tom hires Pax; Pax scans
	again[0].tick(1.0)   # the tick after: the centre, then the survey for the hall already set
	check(t3.has("centre") and t3.has("yard") and (t3["jobs"] as Array).size() == 7, "Pax plans the tick after Tom hires him")

	# The town planner picks the hall site (Dave 24 Dec 2026): no admin press after the flag. Pax sets the hall at his centre's hall site.
	var auto_said: String = again[0].admin_act("admin", Vector3(11000.0, 0.0, 1000.0))
	var t4: Dictionary = again[0].towns[2]
	check(auto_said.contains("Pax picks the town hall site") and t4["hall"] == null, "the flag notice: Pax picks the hall site (%s)" % auto_said)
	clock += 3600.0
	again[0].tick(1.0)   # Tom hires Pax; Pax scans
	again[0].tick(1.0)   # the centre, then Pax sets the hall at its hall site and plans the yard
	check(t4.has("centre") and t4["hall"] != null and is_equal_approx(float(t4["hall"]["x"]), float(t4["centre"]["hall_site"][0])) and is_equal_approx(float(t4["hall"]["z"]), float(t4["centre"]["hall_site"][1])) and t4.has("yard"),
		"with no press, Pax sets the hall at his hall site and plans the yard (%s)" % str(t4["hall"]))
	check((t4["log"] as Array).any(func(row): return str(row).contains("Pax set the town hall at")), "the town log names Pax's hall")
	check(again[0].admin_act("admin", Vector3(11000.0, 0.0, 1000.0)).contains("staff"), "a press at the town now gives its report")
	t4["hall"] = null   # an old save: Pax had his centre, the hall was never pressed
	again[0].tick(1.0)
	check(t4["hall"] != null and is_equal_approx(float(t4["hall"]["x"]), float(t4["centre"]["hall_site"][0])), "an old save with a centre and no hall: Pax sets the hall on the next tick (%s)" % str(t4["hall"]))

	# Pax's map scan (plan stage 2): the sea 400 m west, a river 2 m deep 300 m south, the ground rising east to the mountains.
	var scan_town = TownScript.new()
	scan_town.game_seconds = func(): return clock
	scan_town.ground_height = func(x, _z): return 10.0 + maxf(0.0, x - 20000.0) * 0.2
	var wet: FakeItems = FakeItems.new()
	wet.water_kind_at = func(x, z):
		if x < 19600.0:
			return {"kind": "sea_shallow", "depth": 3.0}

		if z > 5300.0 and z < 5340.0:
			return {"kind": "river", "depth": 2.0}

		if z < 4700.0 and z > 4680.0:
			return {"kind": "brook", "depth": 0.4}   # too shallow to fish: not the fresh water

		return {"kind": "", "depth": 0.0}
	scan_town.items = wet
	scan_town.water_depth = func(pos): return 3.0 if pos.x < 19600.0 else 0.0   # the sea's water, for the roads
	scan_town.setup("")
	scan_town.cfg["part_station"] = {}   # these checks carry and make parts at the site; the station gate has its own test (test_town_stations.gd)
	scan_town.cfg["roads"]["harvest_orders_later"] = false   # this walk-through checks the log and haul orders right after the roads plan (the later layout: _test_harvest_orders_later)
	scan_town.cfg["stagger_days_off"] = false
	scan_town.cfg["buy_in_person"] = false   # the guard weapon checks buy at once (the walk to the stalls: _test_startup)
	scan_town.cfg.erase("startup")
	scan_town.cfg.erase("forage")   # no food gatherer here: his handcart would take a placement try before the sawmill (_test_forage has his own checks)
	scan_town.cfg["works"]["blacksmith"].erase("early")   # nor the day-2 yard smithy: it would take a placement try before the sawmill (_test_smithy_day2)
	scan_town.cfg.erase("fit_later")   # the metal windows below are bought and made as before; fit_later: test_town_account
	scan_town.plant("admin", Vector3(20000.0, 10.0, 5000.0))
	var places: Dictionary = scan_town.scan_places(scan_town.towns[0])
	check(places.has("sea") and absf(float(places["sea"][2]) - 410.0) <= 15.0, "the sea 400 m west (%s)" % str(places.get("sea")))
	check(places.has("fresh") and absf(float(places["fresh"][2]) - 310.0) <= 15.0, "the river 300 m south, not the brook (%s)" % str(places.get("fresh")))
	check(places.has("mountain") and absf(float(places["mountain"][2]) - 300.0) <= 20.0, "the mountain foot 300 m east (%s)" % str(places.get("mountain")))
	scan_town.plan_centre(scan_town.towns[0])

	while scan_town.plan_next_road(scan_town.towns[0]):
		pass
	var hall_site: Array = scan_town.towns[0]["centre"]["hall_site"]
	check(float(hall_site[0]) > 20000.0 + 20.0, "the hall site is on the mountain side (%s)" % str(hall_site))
	var centre: Dictionary = scan_town.towns[0]["centre"]
	check(centre["stone"] == [20000.0, 5000.0] and float(centre["well"][0]) < 20000.0 - 5.0, "the founding stone holds the exact centre; the well stands off it, away from the hall (%s)" % str(centre["well"]))

	# The main roads (plan stage 3): River Rd, Mountain Rd, Sea Lane, in that order (Dave 24 Dec 2026: the fresh water and the rock first), after the centre's paths; the sea road stops at the shore.
	var st: Dictionary = scan_town.towns[0]
	check((st["roads"] as Array).map(func(r): return str(r["name"])) == ["River Rd", "Mountain Rd", "Sea Lane"], "three main roads, named, in order: fresh water, mountain, sea (%s)" % str((st["roads"] as Array).map(func(r): return str(r["name"]))))
	var pl: Dictionary = st["places"]
	var targets: Dictionary = {"Sea Lane": Vector2(float(pl["sea"][0]), float(pl["sea"][1])), "River Rd": Vector2(float(pl["fresh"][0]), float(pl["fresh"][1])), "Mountain Rd": Vector2(float(pl["mountain"][0]), float(pl["mountain"][1]))}

	for road in st["roads"]:
		var last: Array = (road["points"] as Array).back()
		var gap: float = Vector2(float(last[0]), float(last[1])).distance_to(targets[str(road["name"])])
		var limit: float = 45.0 if str(road["name"]) == "Sea Lane" else 30.0   # a shore road stops on the last dry point: up to one road step (25 m) plus one scan step (20 m) short
		check(gap <= limit, "%s reaches its place (%d m short)" % [road["name"], int(gap)])

	var sea_dry: bool = true

	for p in st["roads"][2]["points"]:
		sea_dry = sea_dry and float(p[0]) >= 19600.0

	check(sea_dry, "Sea Lane never runs into the sea")
	var shore_clear: bool = true

	for p in (st["roads"][2]["points"] as Array).slice(0, -2):
		shore_clear = shore_clear and float(p[0]) >= 19600.0 + 15.0

	check(shore_clear, "Sea Lane keeps 15 m from the water till its last piece to the shore (Dave 24 Dec 2026)")
	var road_jobs: Array = (st["jobs"] as Array).filter(func(j): return str(j["kind"]) == "road")
	check(not road_jobs.is_empty() and int(road_jobs[0]["prio"]) == 100 and (road_jobs[0]["after"] as Array).size() == 12, "road orders wait for the twelve roundabout paths; River Rd's first section first")
	check(str(road_jobs.back()["name"]).begins_with("Sea Lane") and int(road_jobs.back()["prio"]) >= 300, "Sea Lane's sections come last")
	var far_jobs: Array = road_jobs.filter(func(j): return scan_town._far_piece(st, j))
	var waited: Array = (st["jobs"] as Array).filter(func(j): return str(j["kind"]) in ["log", "mine"]).reduce(func(acc, j): return acc + (j["after"] as Array).map(func(x): return str(x)), [])
	var sea_far: Array = far_jobs.filter(func(j): return str(j["name"]).begins_with("Sea Lane") and not waited.has(str(j["id"])))
	var mtn_far: Array = far_jobs.filter(func(j): return str(j["name"]).begins_with("Mountain Rd") and waited.has(str(j["id"])))
	check(not sea_far.is_empty() and sea_far.all(func(j): return int(j["prio"]) >= 700) and road_jobs.filter(func(j): return not scan_town._far_piece(st, j)).all(func(j): return int(j["prio"]) < 400), "a road piece past roads.town_m (200 m) goes after the town's own work; the near pieces keep their order (Dave's play test 24 Dec 2026)")
	check(not mtn_far.is_empty() and mtn_far.all(func(j): return int(j["prio"]) < 700 and int(j["prio"]) < int(sea_far[0]["prio"])), "a far Mountain Rd piece that a log or mine order waits on goes just before that order, ahead of the far Sea Lane (review #3063)")
	var way_jobs: Array = (st["jobs"] as Array).filter(func(j): return str(j["kind"]) in ["road", "path"])
	var near_states: Array = way_jobs.map(func(j): return str(j["state"]))
	for j in way_jobs:
		if not scan_town._far_piece(st, j):
			j["state"] = "done"
	check(scan_town._roads_done(st) and not scan_town._waits_for_roads(st, {"kind": "yard"}), "only the far pieces open: the yard no longer waits (roads first holds only the town's own roads)")
	for k in way_jobs.size():
		way_jobs[k]["state"] = near_states[k]
	sea_far[0]["prio"] = 2
	scan_town._far_roads_later(st)
	check(int(sea_far[0]["prio"]) == 702, "an older save's far piece moves after the town's work once a morning")

	# Logging on Mountain Rd (plan stage 4): one log order per road piece, the town's end first, each after its own road piece; the haul waits
	# for the yard only. A logger fells a tree and piles its logs by the road; a piece with no tree left is done.
	var log_jobs: Array = (st["jobs"] as Array).filter(func(j): return str(j["kind"]) == "log")
	var mountain_pieces: int = (st["roads"][1]["points"] as Array).size() - 1
	check(log_jobs.size() == mountain_pieces and int(log_jobs[0]["prio"]) == 500 and log_jobs[0]["after"] == ["%s_mountain_1" % st["id"]] and str(log_jobs[0]["name"]).begins_with("Mountain Rd"), "one log order per Mountain Rd piece, after its road piece (%d of %d)" % [log_jobs.size(), mountain_pieces])
	wet.trees_left = 2
	var lj: Dictionary = log_jobs[0]
	var steps_done: int = 0
	scan_town.cfg["logging"]["cycle"] = false   # the felling alone here; the section routine has its own test (_test_routines)

	while not scan_town._step_job(st, lj) and steps_done < 10:
		steps_done += 1

	scan_town.cfg["logging"]["cycle"] = true

	check(bool(lj.get("done", false)) and int(lj["felled"]) == 2 and steps_done == 6, "two trees felled and piled (a step each), then three empty looks end the piece (%d steps)" % steps_done)
	check(int(wet.piles.get(900, 0)) == 10 and (lj["pile_order"] as Array).size() == 1, "the logs lie on one roadside pile on the tree's side (%s)" % str(wet.piles))
	check(scan_town._may_cut({"name": "oak", "position": Vector3(20100.0, 30.0, 5000.0)}), "an oak is cut")
	check(not scan_town._may_cut({"name": "beech", "position": Vector3(20100.0, 30.0, 5000.0)}) and not scan_town._may_cut({"name": "wild_apple", "position": Vector3(20100.0, 30.0, 5000.0)}), "a food tree (beechnuts, apples) stays")
	check(not scan_town._may_cut({"name": "mirrorbark", "position": Vector3(20100.0, 30.0, 5000.0)}), "a magical tree stays")
	check(not scan_town._may_cut({"name": "oak", "position": Vector3(19500.0, 10.0, 5000.0)}), "a tree in water stays")
	# A road station that keeps needing work (ground that will not take an edit) is left after station_tries steps.
	var rj: Dictionary = (st["jobs"] as Array).filter(func(j): return str(j["kind"]) == "road")[0]
	wet.station_done = false

	for _n in 5:
		scan_town._step_job(st, rj)

	check(int(rj["i"]) == 0, "five steps on a station that needs more: still on it")
	scan_town._step_job(st, rj)
	check(int(rj["i"]) == 1 and int(rj["tries"]) == 0, "the sixth step leaves it for the next station")
	wet.station_done = true

	# Walking on the roads (Dave 20 Dec 2026): along the finished pieces, keep_right_m right of the centre line; a main road has two lanes.
	check(rj.get("lanes", []) == [-1.0, 1.0], "a main road is built as two lanes (%s)" % str(rj.get("lanes")))
	var rt: Dictionary = st.duplicate(true)

	for j in rt["jobs"]:
		if str(j["kind"]) in ["road", "path"]:
			j["state"] = "done"

	var mpts: Array = scan_town._mountain_road(rt)["points"]
	var m0: Vector2 = Vector2(float(mpts[0][0]), float(mpts[0][1]))
	var m1: Vector2 = Vector2(float(mpts[1][0]), float(mpts[1][1]))
	var mend: Vector2 = Vector2(float(mpts.back()[0]), float(mpts.back()[1]))
	var mpre: Vector2 = Vector2(float(mpts[mpts.size() - 2][0]), float(mpts[mpts.size() - 2][1]))
	var near_end: Vector2 = mpre.lerp(mend, 0.7)
	var way: Array = scan_town._road_way(rt, m0 - (m1 - m0).normalized() * 3.0, near_end + TownScript._right_of(mend - mpre) * 5.0)
	check(way.size() >= 2 and (way[0] as Vector2).distance_to(m0 + TownScript._right_of(m1 - m0)) < float(scan_town.cfg.get("roads", {}).get("join_m", 3.0)) + 1.01 and (way.back() as Vector2).distance_to(near_end + TownScript._right_of(mend - mpre)) < 0.05, "the walker goes along Mountain Rd, 1 m right of its centre line, and leaves it beside his goal, not at the road's end (%d points)" % way.size())
	var back: Array = scan_town._road_way(rt, mend, m0)
	check(back.size() >= 2 and (back[0] as Vector2).distance_to(mend + TownScript._right_of(mpre - mend)) < 0.01, "coming back he keeps to his own right: the other side of the centre line")
	check(scan_town._road_way(rt, m0, m0 + Vector2(10.0, 0.0)).is_empty(), "a short way: straight there")

	# Long roadside piles (Lane A 19 Dec 2026: a pile grew across the road): a 200-log pile on each side lies wholly off the road, along it.
	var lj2: Dictionary = log_jobs[1]
	var pa: Vector2 = Vector2(float(lj2["a"][0]), float(lj2["a"][1]))
	var pb: Vector2 = Vector2(float(lj2["b"][0]), float(lj2["b"][1]))
	var mid: Vector2 = pa.lerp(pb, 0.5)
	var across: Vector2 = (pb - pa).normalized().orthogonal()
	wet.tree_spots = [Vector3(mid.x + across.x * 20.0, 30.0, mid.y + across.y * 20.0), Vector3(mid.x - across.x * 20.0, 30.0, mid.y - across.y * 20.0)]
	wet.trees_left = 2
	wet.logs_left = 400
	wet.laid.clear()
	wet.piles.clear()
	scan_town.cfg["logging"]["logs_a_tree"] = 200

	for _n in 4:   # fell, pile, fell, pile
		scan_town._log_step(st, lj2)

	check(wet.laid.size() == 2, "one pile on each side (%d)" % wet.laid.size())

	for pile in wet.laid:
		var rot: float = float(pile[1])
		var axis: Vector2 = Vector2(cos(rot), -sin(rot))   # the logs' axis (lying_logs.gd)
		var run: Vector2 = Vector2(sin(rot), cos(rot))   # the way the run grows
		var edges: Vector2 = LogPile.span(int(pile[2]), 0.25)
		var base: Vector2 = Vector2(pile[0].x, pile[0].z)
		var nearest: float = INF
		var along_max: float = -INF

		for e in [edges.x, edges.y]:
			for h in [-1.5, 1.5]:
				var c: Vector2 = base + run * e + axis * h
				nearest = minf(nearest, SurveyLine.offset(pa, pb, c).x)
				along_max = maxf(along_max, (c - pa).dot((pb - pa).normalized()))

		check(nearest >= 2.5 and absf(run.dot((pb - pa).normalized())) > 0.99, "a 200-log pile lies along the road, %.1f m from its middle line at the nearest" % nearest)
		check(along_max <= pa.distance_to(pb) + 0.5, "and stays inside its own 25 m piece (%.1f m)" % along_max)

	# Mining on Mountain Rd (plan stage 5): one mine order per piece, after its road piece and the yard. Only miners take them. A miner fills
	# a pack of 20 off the rock, carries it to the yard's goods piles, and a piece with no rock left is done.
	scan_town.plan_mining(st)
	var mine_jobs: Array = (st["jobs"] as Array).filter(func(j): return str(j["kind"]) == "mine")
	check(mine_jobs.size() == mountain_pieces and int(mine_jobs[0]["prio"]) == 600 and mine_jobs[0]["after"] == ["%s_mountain_1" % st["id"], "%s_yard1" % st["id"]], "one mine order per Mountain Rd piece, after its road piece and the yard (%d of %d)" % [mine_jobs.size(), mountain_pieces])
	var mj: Dictionary = mine_jobs[0]
	mj["after"] = []
	check(scan_town.take_order({"id": "m0", "town": st["id"], "role": "miner"}).is_empty(), "roads first: no mine order while a road is open (Dave 21 Dec 2026)")
	var roads_first: Array = scan_town.cfg.get("roads_first", [])
	scan_town.cfg["roads_first"] = []   # the checks below are about who takes which order, not the road rule
	var miner_holds: Dictionary = scan_town.take_order({"id": "m1", "town": st["id"], "role": "miner"})
	var worker_holds: Dictionary = scan_town.take_order({"id": "w1", "town": st["id"], "role": "worker"})
	scan_town.cfg["roads_first"] = roads_first
	var kit: Array = [{"id": "stone_axe", "class": "axe", "uses": 9.0}, {"id": "wooden_hoe", "class": "hoe", "uses": 9.0}]
	var road_job: Dictionary = {"kind": "road", "workers": ["w1", "w2"]}
	check(scan_town._hold_for({"id": "w1", "tools": kit}, road_job) == ["wooden_hoe", "hoe"] and scan_town._hold_for({"id": "w2", "tools": kit}, road_job) == ["stone_axe", "axe"]
		and scan_town._hold_for({"id": "w1", "tools": kit}, {"kind": "log", "workers": ["w1"]}) == ["stone_axe", "axe"], "on the road the first worker holds the hoe, the others the axe; a logger the axe (Dave 21 Dec 2026)")
	check(miner_holds == mj and str(worker_holds.get("kind", "")) != "mine", "a miner takes the mine order, a worker never does (%s)" % str(worker_holds.get("kind", "")))
	st["yard"] = {"x": 20050.0, "z": 5050.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0}
	wet.rock_stones = 30
	mj["state"] = "working"

	scan_town._step_job(st, mj)
	check(wet.rock_stones == 30 and mj.get("rock", []) == [20100.0, 30.0, 5005.0] and mj.get("at", []) == [20100.0, 5005.0], "the first step finds the rock and sends him to it: no blow from afar (review #3062)")

	for _n in 10:
		scan_town._step_job(st, mj)

	check(bool(mj.get("deliver", false)) and str(mj["state"]) == "claimed" and int(mj["pack"]["3"]) == 20, "ten blows at the rock fill a pack of 20; the miner takes it to the yard (%s)" % str(mj["pack"]))
	scan_town._step_job(st, mj)
	check(int(mj["pack"]["3"]) == 20 and wet.rock_stones == 10, "no more stones while the pack goes to the yard")
	scan_town._deliver(st, mj)
	check(wet.goods_laid.size() == 1 and int(wet.goods_laid[0][1]) == 20 and int(st.get("goods_piled", 0)) == 20 and (mj["pack"] as Dictionary).is_empty() and not bool(mj["deliver"]), "20 stones on the yard's goods pile")
	mj["state"] = "working"
	var mine_steps: int = 0

	while not scan_town._step_job(st, mj) and mine_steps < 20:
		mine_steps += 1

		if bool(mj.get("deliver", false)):
			scan_town._deliver(st, mj)
			mj["state"] = "working"

	check(bool(mj.get("done", false)) and int(st["goods_piled"]) == 30 and mine_steps == 9, "the last 10 stones to the yard, the spent rock let go, then three empty looks end the piece (%d steps)" % mine_steps)
	var goods_sale: FakeTrade = FakeTrade.new()
	scan_town.trade = goods_sale
	scan_town.cfg["sell_to"] = ["hob"]
	scan_town._sell_kinds(st, str(st["staff"][0]), st["yard"]["goods"], true, 60)
	check(goods_sale.bought == 30, "Tom sells the yard's stones (%d)" % goods_sale.bought)
	scan_town.cfg["sell_to"] = ["hob", "edda"]
	goods_sale.room = {"hob": 12}   # Hob has the fuller purse but room for 12 only: Edda buys the rest (Dave 20 Dec 2026)
	goods_sale.bought = 0
	scan_town._deliver(st, {"name": "test", "pack": {"3": 30}})
	scan_town._sell_kinds(st, str(st["staff"][0]), st["yard"]["goods"], true, 60)
	check(goods_sale.bought == 30 and int(goods_sale.room["hob"]) == 0, "a vendor at his limit: Tom sells the rest to the next (%d)" % goods_sale.bought)
	goods_sale.room = {}
	scan_town.cfg["sell_to"] = ["hob"]
	st["works"] = ["blacksmith", "sawmill"]
	st["funds_copper"] = 0   # broke: Tom sells the most share this month (20 percent)
	scan_town._deliver(st, {"name": "test", "pack": {"3": 40}})
	goods_sale.bought = 0
	scan_town._sell_kinds(st, str(st["staff"][0]), st["yard"]["goods"], true, 60)
	check(goods_sale.bought == 8 and int(wet.piles.get(800, 0)) == 32 and is_equal_approx(float(st["sell_part"]), 0.2), "with its own blacksmith and sawmill the town sells only a share Tom sets for the month (%d of 40, %d kept)" % [goods_sale.bought, int(wet.piles.get(800, 0))])
	st["funds_copper"] = 1000000
	scan_town._sell_kinds(st, str(st["staff"][0]), st["yard"]["goods"], true, 60)
	check(is_equal_approx(float(st["sell_part"]), 0.2), "the share holds for the rest of the month")
	st.erase("works")

	# Hauling (plan stage 7): one haul order per logging piece, after its logging and the yard. The workers make a log sleigh from 4 town logs;
	# one worker a sleigh loads 7 logs off the piece's roadside piles and lays them on the yard's log piles.
	var fresh: Dictionary = st.duplicate(true)   # the hiring tick plans the hauling itself (Lane A #2718: a misplaced block left new towns without it)

	fresh["jobs"] = (fresh["jobs"] as Array).filter(func(j): return str(j["id"]) != "%s_yard1" % fresh["id"])
	fresh["jobs"].append({"id": "%s_yard1" % fresh["id"], "kind": "yard", "state": "done", "workers": [], "after": []})   # the yard is ready (this test town has no yard order)

	scan_town._hire_next(fresh, clock)
	check(fresh.has("carting") and (fresh["jobs"] as Array).any(func(j): return str(j.get("kind", "")) == "cart"), "a town with its yard done and logging orders gets its haul orders from the hiring tick")
	scan_town.plan_carting(st)
	var cart_jobs: Array = (st["jobs"] as Array).filter(func(j): return str(j["kind"]) == "cart")
	check(cart_jobs.size() == mountain_pieces and str(cart_jobs[1]["src"]) == str(lj2["id"]) and (cart_jobs[1]["after"] as Array).has(lj2["id"]), "one haul order per logging piece, after its logging (%d of %d)" % [cart_jobs.size(), mountain_pieces])
	var cj: Dictionary = cart_jobs[1]
	cj["after"] = []
	check(not scan_town._claimable(st, cj), "no sleigh yet: nobody hauls")
	var roadside: int = int(wet.piles.get(900, 0)) + int(wet.piles.get(901, 0))
	var stones: int = int(wet.piles.get(800, 0))
	# Same rules 6 (R-NPC-SAME-RULES): the builders build the Log sleigh at a yard site with a hammer, like a player; nothing is taken from afar.
	var tries_was: Array = [wet.site_tries, wet.site_takes_at]   # put back after the sleigh: the sawmill seek below counts its own tries
	wet.site_tries = 0
	wet.site_takes_at = 1
	scan_town._make_sleigh(st)
	var sleigh_jobs: Array = (st["jobs"] as Array).filter(func(j): return str(j.get("works", "")) == "sleigh")
	check(str(st.get("sleigh", {}).get("state", "")) == "build" and sleigh_jobs.size() == 1 and str(sleigh_jobs[0]["kind"]) == "build" and int(st.get("sleighs", 0)) == 0
		and int(wet.piles.get(900, 0)) + int(wet.piles.get(901, 0)) == roadside and int(wet.piles.get(800, 0)) == stones, "Pax lays a Log sleigh site in the yard; one build order; no log moved from afar (%s)" % str(st.get("sleigh", {})))
	scan_town._make_sleigh(st)
	check((st["jobs"] as Array).filter(func(j): return str(j.get("works", "")) == "sleigh").size() == 1, "the same hour: no second site")
	check(int(scan_town.cfg.get("build_crews", {}).get("own_crew", {}).get("sleigh", 0)) >= 1 and str(scan_town.cfg["works"]["sleigh"]["bp"]) == "log_sleigh", "the sleigh site has its own hand (build_crews.own_crew) and the player's blueprint")
	st["jobs"] = (st["jobs"] as Array).filter(func(j): return str(j.get("works", "")) != "sleigh")
	st["sleigh"] = {"state": "built", "id": 777}
	st["sleighs"] = 1   # as the build's finish counts it (_build_step: works "sleigh" stands)
	wet.site_tries = int(tries_was[0])
	wet.site_takes_at = int(tries_was[1])
	check(scan_town._claimable(st, cj), "with the sleigh the haul order is open")
	cj["workers"] = ["w1"]
	var other_cart: Dictionary = cart_jobs[0]
	other_cart["after"] = []
	check(not scan_town._claimable(st, cj) and not scan_town._claimable(st, other_cart), "one hauler a sleigh: no helper, no second haul order")
	cj["state"] = "working"
	scan_town._step_job(st, cj)
	check(bool(cj.get("deliver", false)) and int(cj["load"]["7"]) == 7 and str(cj["state"]) == "claimed", "one step loads 7 logs; the hauler takes them to the yard (%s)" % str(cj["load"]))
	scan_town._step_job(st, cj)
	check(int(cj["load"]["7"]) == 7, "no more logs while the sleigh goes to the yard")
	scan_town._deliver(st, cj)
	check(int(st.get("logs_hauled", 0)) == 7 and (cj["load"] as Dictionary).is_empty() and (st["yard"]["pile_order"] as Array).has("7"), "7 logs on the yard's log pile (%d hauled)" % int(st.get("logs_hauled", 0)))
	wet.piles[900] = 3
	wet.piles[901] = 0
	cj["state"] = "working"
	scan_town._step_job(st, cj)
	check(int(cj["load"]["7"]) == 3 and not bool(cj.get("deliver", false)), "a part load: 3 logs, the hauler looks for more")
	scan_town._step_job(st, cj)
	check(bool(cj.get("deliver", false)), "no pile left: the part load goes to the yard")
	scan_town._deliver(st, cj)
	check(scan_town._step_job(st, cj) and int(st["logs_hauled"]) == 10, "an empty sleigh and no pile left: the piece's hauling is done (%d hauled)" % int(st["logs_hauled"]))

	# The sawmill (plan stage 8 part 1): Pax tries spots round River Rd's end until the blueprint takes one; the workers build it from yard logs
	# (lumber by hand), yard stone and what Tom buys; then the sawyer saws yard logs into lumber on the yard's goods piles.
	check(not scan_town._fresh_road(st).is_empty(), "River Rd leads to fresh water")
	var town_water: Callable = scan_town.water_depth
	var river_end: Array = scan_town._fresh_road(st)["points"].back()
	scan_town.water_depth = func(pos): return 2.0 if Vector2(pos.x, pos.z).distance_to(Vector2(float(river_end[0]), float(river_end[1]))) > 20.0 else 0.0   # a river 20 m out from River Rd's end
	st["sawmill"] = {"state": "seek"}
	var seek_ticks: int = 0

	while str(st["sawmill"]["state"]) == "seek" and seek_ticks < 50:
		scan_town._seek_sawmill(st)
		seek_ticks += 1

	check(wet.wheel_looks == 8 and wet.site_tries == 4 and seek_ticks > 1, "dry spots cost no wheel look; only a turning wheel gets a placement try (%d looks, %d tries, %d ticks)" % [wet.wheel_looks, wet.site_tries, seek_ticks])

	var bjobs: Array = (st["jobs"] as Array).filter(func(j): return str(j["kind"]) == "build")
	var bank: Vector2 = Vector2(float(st["sawmill"]["at"][0]), float(st["sawmill"]["at"][1]))
	var mill_at: Vector2 = Vector2(float(st["sawmill"]["site_at"][0]), float(st["sawmill"]["site_at"][1]))
	var end_v: Vector2 = Vector2(float(river_end[0]), float(river_end[1]))
	check(str(st["sawmill"]["state"]) == "build" and int(st["sawmill"]["site"]) == 777 and bjobs.size() == 1 and int(st["sawmill"].get("ring", 0)) == 6, "the fourth try, on the first ring over the water, takes the sawmill site; one build order (%s)" % str(st["sawmill"]))
	check(mill_at.distance_to(end_v) > 20.0 and bank.distance_to(end_v) <= 20.0 and bank.distance_to(mill_at) <= 3.5, "the site over the water, the builders on the nearest bank (%.1f m from the mill)" % bank.distance_to(mill_at))
	scan_town.water_depth = town_water
	var bj: Dictionary = bjobs[0]
	wet.site_need = {"lumber": 12, "stone": 4, "nails": 10}
	wet.piles[int(st["yard"]["piles"]["7"])] = 5   # yard logs
	bj["state"] = "working"
	scan_town.staff["bh_w"] = {"id": "bh_w", "town": st["id"], "role": "worker", "name": "Hal", "slot": 0, "tools": [{"id": "stone_hammer", "class": "hammer", "uses": 100.0}]}
	bj["workers"] = ["bh_w"]
	scan_town._step_job(st, bj)
	scan_town._step_job(st, bj)
	check(int(wet.site_need["lumber"]) == 0 and int(wet.piles[int(st["yard"]["piles"]["7"])]) == 3, "two yard logs sawn by hand give the 12 lumber")
	scan_town._step_job(st, bj)
	check(int(wet.site_need["stone"]) == 0, "the yard's stone goes in")
	scan_town._step_job(st, bj)
	check(int(wet.site_need["nails"]) == 10 and int(bj.get("blocked_day", -1)) >= 0 and not scan_town._claimable(st, bj), "no nails in town: the order waits for Tom's buy")
	scan_town._wear(st, bj)
	check(is_equal_approx(float(scan_town.staff["bh_w"]["tools"][0]["uses"]), 100.0) and is_equal_approx(scan_town._speed(scan_town.staff["bh_w"], "build"), 1.0),
		"building does not wear the hammer and a hammer gives no speed, as a player's on a blueprint (%s)" % str(scan_town.staff["bh_w"]["tools"]))
	# The goods are carried in person (NPC same rules, Dave 23 Dec 2026): the builders walk to the yard's stone pile, take a load, walk back.
	var stone_pile: int = int(st["yard"]["piles"]["3"])
	wet.piles[stone_pile] = 10
	wet.item_pos[stone_pile] = Vector3(float(st["yard"]["x"]), 10.0, float(st["yard"]["z"]))
	wet.site_need = {"stone": 4, "nails": 10}
	bj.erase("blocked_day")
	scan_town._step_job(st, bj)
	check(bj.has("go") and int(wet.site_need["stone"]) == 4 and int(wet.piles[stone_pile]) == 10 and scan_town.work_spot(scan_town.staff["bh_w"]) == wet.item_pos[stone_pile],
		"a good on a yard pile: the builders walk to the pile first, nothing goes in from afar (%s)" % str(bj.get("go", {})))
	scan_town._step_job(st, bj)
	check(not bj.has("go") and int(wet.piles[stone_pile]) == 6 and int(bj.get("load", {}).get("stone", 0)) == 4 and int(wet.site_need["stone"]) == 4
		and Vector2(scan_town.work_spot(scan_town.staff["bh_w"]).x, scan_town.work_spot(scan_town.staff["bh_w"]).z).distance_to(Vector2(float(bj["at"][0]), float(bj["at"][1]))) < 3.0,
		"at the pile they take a load of 4 stone and walk back to the site")
	scan_town._step_job(st, bj)
	check(int(wet.site_need["stone"]) == 0 and int(bj["load"]["stone"]) == 0, "at the site the load goes in")
	wet.site_need["stone"] = 2
	scan_town._step_job(st, bj)
	wet.piles[stone_pile] = 0   # someone took the stone while they walked
	scan_town._step_job(st, bj)
	check(not bj.has("go") and int(wet.site_need["stone"]) == 2 and int(bj["load"]["stone"]) == 0, "the pile emptied while they walked: nothing taken, nothing in from afar")
	wet.piles[stone_pile] = 1
	scan_town._step_job(st, bj)
	scan_town._step_job(st, bj)
	check(not bj.has("go") and int(wet.piles[stone_pile]) == 0 and int(bj["load"]["stone"]) == 1, "a pile of 1 for a need of 2: they carry the 1 it holds")
	bj["load"]["stone"] = 0
	wet.site_need["stone"] = 0
	wet.item_pos.erase(stone_pile)
	scan_town.cfg["store_master"]["by_kg"]["on"] = false   # the old fetch by count from here (the fake weighs every good 10 kg; trips by weight: test_town_haul_kg.gd)
	bj["blocked_day"] = scan_town._day(scan_town._now())   # no nails yet: the wait Tom's buy clears
	bj["workers"] = []
	scan_town.staff.erase("bh_w")
	var mill_trade: FakeTrade = FakeTrade.new()
	mill_trade.item_offers = {"nails": [["durgrim", "nails", 5, 10]]}
	scan_town.trade = mill_trade
	st["funds_copper"] = 100
	scan_town._buy_for_builds(st, 90)
	check(int(st["funds_copper"]) == 95 and int(bj["stock"]["nails"]) == 10 and not bj.has("blocked_day"), "Tom buys a lot of 10 nails from the funds above the reserve (funds %d)" % int(st["funds_copper"]))
	scan_town._buy_for_builds(st, 90)
	check(int(st["funds_copper"]) == 95, "no second buy: the stock covers the need")
	bj["stock"]["stone"] = 4   # left over from a lot (Lane A #2720: 20 clay bought, 10 used)
	var laid_before: int = wet.goods_laid.size()
	scan_town._step_job(st, bj)
	var nail_go: Dictionary = bj.get("go", {})
	var goods_at: Vector3 = scan_town._goods_spot(st["yard"], 0)
	check(str(nail_go.get("item", "")) == "nails" and Vector2(float(nail_go["at"][0]), float(nail_go["at"][2])).distance_to(Vector2(goods_at.x, goods_at.z)) < 0.01,
		"the nails Tom bought wait at the yard: the builders walk there for them (%s)" % str(nail_go))
	scan_town._step_job(st, bj)
	check(not bj.has("go") and int(bj["load"].get("nails", 0)) == 10 and int(bj["stock"]["nails"]) == 0, "at the yard they take the 10 nails")
	scan_town._buy_for_builds(st, 90)
	check(int(st["funds_copper"]) == 95, "no buy for the nails they carry")
	scan_town._step_job(st, bj)
	check(scan_town._step_job(st, bj) and (st.get("works", []) as Array).has("sawmill") and str(st["sawmill"]["state"]) == "built", "the nails go in and the sawmill stands")
	check(wet.goods_laid.size() == laid_before + 1 and int(wet.goods_laid.back()[1]) == 4 and int(bj["stock"].get("stone", 0)) == 0, "the 4 stones left over go on the yard's goods piles")
	# Carry limits b and c (23 Dec 2026): a part made at the site gets its input carried from the yard; what is left over is carried back.
	var carry_works_was: Array = (st.get("works", []) as Array).duplicate()
	st["works"] = []
	st["carry_w"] = {"state": "build"}
	var carry_job: Dictionary = {"id": "carry_job", "kind": "build", "works": "carry_w", "site": 1, "sites": [], "at": [0.0, 0.0], "stock": {"iron_ingot": 1}, "spare": {"lumber": 3}, "state": "working", "workers": []}
	wet.site_need = {"iron_band": 2}
	scan_town._step_job(st, carry_job)
	check(str(carry_job.get("go", {}).get("item", "")) == "iron_ingot", "an iron band made at the site: they walk to the yard for its bought iron ingot first (%s)" % str(carry_job.get("go", {})))
	scan_town._step_job(st, carry_job)
	check(int(carry_job["load"].get("iron_ingot", 0)) == 1 and int(carry_job["stock"]["iron_ingot"]) == 0, "at the yard they take the ingot")
	scan_town._step_job(st, carry_job)
	check(int(wet.site_need["iron_band"]) == 0 and int(carry_job["load"]["iron_ingot"]) == 0, "back at the site: 2 bands made from the carried ingot go in")
	var laid_cj: int = wet.goods_laid.size()
	check(not scan_town._step_job(st, carry_job) and bool(carry_job.get("go", {}).get("back", false)) and wet.goods_laid.size() == laid_cj, "built, with 3 lumber left over: they carry it back to the yard first")
	check(scan_town._step_job(st, carry_job) and wet.goods_laid.size() == laid_cj + 1 and int(wet.goods_laid.back()[1]) == 3, "at the yard the 3 lumber go on the goods piles, and the order ends")
	st.erase("carry_w")
	st["works"] = carry_works_was
	wet.piles[int(st["yard"]["piles"]["27"])] = int(wet.piles[int(st["yard"]["piles"]["27"])]) - 3   # the carried-back lumber: the checks below count the sawyer's
	# A load that covers part of a site-made part's input: the rest is walked for too, never taken from afar.
	st["carry_w"] = {"state": "build"}
	var part_job: Dictionary = {"id": "pj", "kind": "build", "works": "carry_w", "site": 1, "sites": [], "at": [0.0, 0.0], "stock": {"iron_ingot": 1}, "spare": {}, "load": {"iron_ingot": 1}, "state": "working", "workers": []}
	scan_town.cfg["part_recipes"]["iron_band"] = {"needs": [["iron_ingot", 2]], "gives": 2}
	wet.site_need = {"iron_band": 2}
	scan_town._step_job(st, part_job)
	check(int(part_job["load"]["iron_ingot"]) == 0 and str(part_job.get("go", {}).get("item", "")) == "iron_ingot" and int(part_job["stock"]["iron_ingot"]) == 1, "1 ingot carried of 2: the other is walked for, not taken from afar (%s)" % str(part_job.get("go", {})))
	scan_town.cfg["part_recipes"].erase("iron_band")
	# Walking back with leftovers after the last site: a left-out site does not bring the order back.
	var back_job: Dictionary = {"id": "bk", "kind": "build", "works": "carry_w", "site": 1, "sites": [], "built_n": 1, "at": [0.0, 0.0], "stock": {}, "spare": {"stone": 2}, "state": "working", "workers": [],
		"go": {"back": true, "item": "", "n": 0, "at": [0.0, 0.0, 0.0]}}
	wet.site_need = {"glass_pane": 3}   # the site asks again (a left-out site's needs)
	check(scan_town._step_job(st, back_job) and str(st["carry_w"]["state"]) == "built", "at the yard with the leftovers: the order ends, though the last site asks again")
	wet.site_need = {}
	st.erase("carry_w")
	(st["works"] as Array).erase("carry_w")
	# The sawyer carries in person (NPC same rules, Dave 23 Dec 2026): to the yard's log pile, a log back to the mill, sawn there, the lumber back to the yard.
	scan_town.cfg["works"]["sawmill"].get("by_hand", {}).merge({"logs_a_trip": 1, "mill_max_m": 1000.0, "sawyers": 1}, true)   # the one-log mill path (test_town_lumber_rate.gd: two logs, more sawyers, a far mill)
	wet.table = SoftTable.new()   # the mill saws softwood only (lumber rate, 28 Dec 2026)
	var saw_job: Dictionary = {"id": "sj_test", "kind": "saw", "at": [0.0, 0.0]}
	var log_pile: int = int(st["yard"]["piles"]["7"])
	var lumber_n: int = int(st["yard"]["piles"]["27"])
	scan_town._saw_step(st, saw_job)
	check(str(saw_job.get("go", {}).get("to", "")) == "pile" and int(wet.piles[log_pile]) == 3 and int(st.get("lumber_sawn", 0)) == 0, "at the mill with no log: he walks to the yard's log pile first (%s)" % str(saw_job.get("go", {})))
	scan_town._saw_step(st, saw_job)
	check(not saw_job.has("go") and int(saw_job.get("log", 0)) == 1 and int(wet.piles[log_pile]) == 2, "at the pile he takes one log and carries it to the mill")
	scan_town._saw_step(st, saw_job)
	check(int(saw_job.get("log", 0)) == 1 and int(st.get("lumber_sawn", 0)) == 0 and not saw_job.has("go"), "at the mill: the first cut of works.sawmill.cuts_a_log, no lumber yet")
	scan_town._saw_step(st, saw_job)
	scan_town._saw_step(st, saw_job)
	var goods_end: Vector3 = scan_town._goods_spot(st["yard"], 0)
	check(int(st.get("lumber_sawn", 0)) == 6 and int(saw_job.get("lumber", 0)) == 6 and str(saw_job.get("go", {}).get("to", "")) == "goods"
		and Vector2(float(saw_job["go"]["at"][0]), float(saw_job["go"]["at"][2])).distance_to(Vector2(goods_end.x, goods_end.z)) < 0.01 and int(wet.piles[lumber_n]) == 0,
		"at the mill he saws it into 6 lumber and carries them to the yard's goods end")
	scan_town._saw_step(st, saw_job)
	check(int(wet.piles[lumber_n]) == 6 and int(saw_job.get("lumber", 0)) == 0 and str(saw_job.get("go", {}).get("to", "")) == "pile" and int(wet.piles[log_pile]) == 2,
		"at the goods end the 6 lumber go down; then he walks on to the log pile (no log taken from afar)")
	wet.piles[log_pile] = 0   # someone took the logs while he walked
	scan_town._saw_step(st, saw_job)
	check(int(saw_job.get("log", 0)) == 0 and not saw_job.has("go"), "the pile emptied on the way: no log, back to the mill")
	scan_town._saw_step(st, saw_job)
	check(not saw_job.has("go"), "no log in the yard and no lumber in hand: he waits at the mill")
	wet.piles[log_pile] = 2   # the next log back on the pile: the checks below count the yard as before
	wet.table = null
	check(TownScript._job_role("saw") == "sawyer" and TownScript._job_role("mine") == "miner" and TownScript._job_role("build") == "worker", "the sawyer saws, the workers build")

	# The wagon hauler (Dave 20 Dec 2026): Pax lays the Small wagon in the yard; the workers make its parts from town stock (Tom buys the iron);
	# Tom buys a horse from the beast master and hires the carter; the miners pile at the dig; the carter drives out, loads a mix, unloads at the yard.
	wet.site_tries = 0
	wet.site_takes_at = 1
	st["wagon"] = {"state": "site"}
	scan_town._place_in_yard(st, "wagon")
	var wjobs: Array = (st["jobs"] as Array).filter(func(j): return str(j.get("works", "")) == "wagon")
	check(str(st["wagon"]["state"]) == "build" and int(st["wagon"]["id"]) == 777 and wjobs.size() == 1, "Pax lays the wagon site in the yard; one build order (%s)" % str(st["wagon"]))
	var hall_cfg: Dictionary = scan_town.cfg.get("works", {}).get("town_hall", {})
	check(not wjobs.is_empty() and int(wjobs[0]["prio"]) < int(hall_cfg.get("prio", 430)) - 5, "the wagon's build order comes before the town hall's lot and sites, so the hall never starves it (Lane A 21 Dec 2026: the wagon was never built)")
	var ladder: Dictionary = {}

	for wk in ["wagon", "town_hall", "inn", "warehouse", "sawmill", "blacksmith", "smithy_shop", "kiln", "smelter", "pavilion"]:
		ladder[wk] = int(scan_town.cfg.get("works", {}).get(wk, {}).get("prio", 0))

	check(ladder["blacksmith"] < ladder["smelter"] and ladder["smelter"] < ladder["wagon"] and ladder["wagon"] < ladder["town_hall"] - 5 and ladder["inn"] < ladder["sawmill"] and ladder["sawmill"] < ladder["warehouse"] - 5
		and ladder["warehouse"] < ladder["smithy_shop"] - 5 and ladder["smithy_shop"] < ladder["kiln"] and ladder["kiln"] < ladder["pavilion"] - 5,
		"build order (R-NPC-TOWN-BUILD-ORDER, Dave 26 Dec 2026): yard smithy, smelter, wagon, hall, inn, sawmill, warehouse, smithy shop, kiln, pavilion (%s)" % str(ladder))
	var saved_mill: Dictionary = {"id": "%s_sawmill" % st["id"], "kind": "build", "name": "the sawmill", "state": "stopped", "prio": 450}
	scan_town._works_prio(st, saved_mill)
	check(int(saved_mill["prio"]) == ladder["sawmill"], "a saved town's sawmill order takes the new prio on load (%d)" % int(saved_mill["prio"]))
	var saved_lot: Dictionary = {"id": "%s_pavilion_lot0" % st["id"], "kind": "lot", "state": "open", "prio": 435}
	var saved_camp: Dictionary = {"id": "%s_camp" % st["id"], "kind": "build", "works": "camp", "state": "open", "prio": -20}
	scan_town._works_prio(st, saved_lot)
	scan_town._works_prio(st, saved_camp)
	check(int(saved_lot["prio"]) == ladder["pavilion"] - 5 and int(saved_camp["prio"]) == -20, "a saved lot takes its works' prio minus 5; the camp keeps its own (%d, %d)" % [int(saved_lot["prio"]), int(saved_camp["prio"])])
	var wj: Dictionary = wjobs[0] if not wjobs.is_empty() else {}
	wet.site_need = {"wooden_cart_wheel": 1, "wooden_pin": 16}
	mill_trade.item_offers = {"iron_ingot": [["durgrim", "iron_ingot", 12, 1]]}
	st["funds_copper"] = 100
	wet.site_need["clay"] = 5
	scan_town._buy_for_builds(st, 0)
	wet.site_need.erase("clay")
	check(st.get("board", {}).get("jobs", []).any(func(j): return str(j["item"]) == "clay"), "Tom's buy posts a board job for a good no trader sells (%s)" % str((st["log"] as Array).slice(-4)))
	check(int(st["funds_copper"]) == 88 and int(wj["stock"].get("iron_ingot", 0)) == 1, "nobody sells a wheel: Tom buys its iron, one ingot for two bands (funds %d)" % int(st["funds_copper"]))
	var old_pav: Dictionary = {"id": "%s_pav_test" % st["id"], "kind": "build", "site": 777, "prio": ladder["pavilion"], "state": "open", "workers": [], "after": [], "stock": {}, "spare": {}}
	(st["jobs"] as Array).push_front(old_pav)   # an older order with a higher prio, first in the list
	wj["stock"]["iron_ingot"] = 0
	st["funds_copper"] = 12
	scan_town._buy_for_builds(st, 0)
	check(int(wj["stock"].get("iron_ingot", 0)) == 1 and int(old_pav["stock"].get("iron_ingot", 0)) == 0,
		"funds for one ingot: Tom buys for the lower prio order first, not the first in the list (build-order review)")
	(st["jobs"] as Array).erase(old_pav)
	st["funds_copper"] = 88
	var lumber_pile: int = int(st["yard"]["piles"]["27"])
	wj["state"] = "working"
	var wsteps: int = 0

	while not scan_town._step_job(st, wj) and wsteps < 10:
		wsteps += 1

	check(wsteps == 5 and (st["works"] as Array).has("wagon") and str(st["wagon"]["state"]) == "built" and int(wet.piles[lumber_pile]) == 2, "the workers make a wheel and pins from 4 yard lumber and the iron (walks for the ingot and back with the spare pins); the wagon stands (%d steps, %d lumber left)" % [wsteps, int(wet.piles[lumber_pile])])
	mill_trade.item_offers = {"beast_horse": [["wren", "beast_horse", 700, 1]]}
	scan_town._buy_horse(st, 0)
	check(int(st.get("horses", 0)) == 0, "no money for the horse: none bought")
	st["funds_copper"] = 1000
	scan_town._buy_horse(st, 0)
	scan_town._buy_horse(st, 0)
	check(int(st["horses"]) == 1 and int(st["funds_copper"]) == 300, "Tom buys one horse from the beast master (funds %d)" % int(st["funds_copper"]))
	var dig_job: Dictionary = mine_jobs[1]
	dig_job["pack"] = {"3": 20}
	scan_town._pack_off(st, dig_job)
	check(bool(dig_job.get("deliver", false)) and not dig_job.has("deliver_to"), "no carter yet: the miners still carry the pack to the yard")
	dig_job["deliver"] = false
	dig_job["pack"] = {}
	scan_town._start_carter(st)
	var wagon_job: Dictionary = (st["jobs"] as Array).filter(func(j): return str(j.get("kind", "")) == "wagon")[0]
	var carter: Dictionary = {}

	for id in st["staff"]:
		if str(scan_town.staff[str(id)]["role"]) == "carter":
			carter = scan_town.staff[str(id)]

	check(scan_town._wagon_runs(st) and scan_town.take_order(carter) == wagon_job and str(scan_town.take_order({"id": "w9", "town": st["id"], "role": "worker"}).get("kind", "")) != "wagon", "the carter takes the wagon, no worker does")
	# A drop-off site of its own for this check (area 99), its loop made.
	var dig_a: Vector2 = Vector2(float(dig_job["a"][0]), float(dig_job["a"][1]))
	scan_town._drop_site(st, scan_town._mountain_road(st), 1, dig_a + Vector2(0.0, 20.0), Vector2(1.0, 0.0), 1.0, 12.0, 99)
	var site: Dictionary = st["drops"][-1]
	dig_job["area"] = 99
	var site_job: Dictionary = (st["jobs"] as Array).filter(func(j): return str(j["id"]) == "%s_drop%d" % [st["id"], int(site["id"])])[0]
	check(int(site_job["prio"]) == int(scan_town.cfg["works"]["wagon"]["prio"]) + 1 and int(site_job["prio"]) < int(hall_cfg.get("prio", 430)) - 5,
		"with the wagon planned, a drop-off site comes right after the wagon, before the town buildings and the logging (Lane A #2761: prio 591 was never taken)")
	site_job["prio"] = 591   # a site order saved before the fix: the wagon's planning (and a load) lifts it
	scan_town._lift_drops(st)
	check(int(site_job["prio"]) == int(scan_town.cfg["works"]["wagon"]["prio"]) + 1, "an older site order is lifted to right after the wagon (%d)" % int(site_job["prio"]))
	dig_job["pack"] = {"3": 5}
	scan_town._pack_off(st, dig_job)
	check(not dig_job.has("deliver_to"), "a site whose loop is not made yet gets no pack: the miner carries it to the yard (the wagon fetches only from made sites)")
	dig_job["deliver"] = false
	dig_job["pack"] = {}
	site_job["state"] = "done"

	dig_job["pack"] = {"3": 100, "41": 20}
	scan_town._pack_off(st, dig_job)
	check(bool(dig_job.get("deliver", false)) and int(dig_job.get("deliver_to", 0)) == int(site["id"]), "with the wagon the miner carries his pack to his area's drop-off site")
	scan_town._deliver(st, dig_job)
	check(not bool(dig_job["deliver"]) and int(site["held"]["3"]) == 100 and int(site["held"]["41"]) == 20 and int(wet.piles[int(site["piles"]["3"])]) == 100, "the pack lies on the site's piles, one a kind (%s)" % str(site["held"]))
	var yard_stone: int = int(wet.piles[int(st["yard"]["piles"]["3"])])
	wet.wagon_pos = scan_town._v3(Vector2(float(st["wagon"]["home"][0]), float(st["wagon"]["home"][1])))
	site["res"] = {"0": 4242}   # a loading spot held under the wagon's old id
	st["wagon"]["id"] = 4242   # a restart gave the wagon another world id (Lane A #2785: the town built a new wagon after each restart)
	var found_id: int = scan_town._vehicle_live(st, "wagon")
	check(found_id == 777 and int(st["wagon"]["id"]) == 777 and str((st["log"] as Array).back()[2]).contains("found again"), "after a restart the town finds its own wagon again near where it stood; it builds no new one")
	check((site["res"] as Dictionary).is_empty(), "the loading spot held under the old id is free again")
	var old_site: Dictionary = {"id": "rs", "kind": "build", "works": "wagon", "name": "the wagon", "site": 4242}   # a site laid before its kind was kept, then a restart
	check(scan_town._site_live(st, old_site, "wagon") == 777 and str(old_site.get("site_kind", "")) == "small_wagon" and int(old_site["site"]) == 777,
		"an older save's works site: its kind from the blueprint and its place where Pax laid it, never from the old id; found again (%s)" % str(old_site))
	var cnpc: Dictionary = {"id": carter["id"], "pos": scan_town._v3(Vector2(float(st["x"]), float(st["z"])))}
	var trip: Array = []
	var follows_was: int = wet.follows

	for _n in 120:   # the loops (one-way, round the ring) give the drive many goals on the way: one "goal" a leg in `trip`
		if trip.size() >= 6:
			break

		var p: Dictionary = scan_town._drive(st, cnpc, wagon_job)

		if p.has("goal"):
			if trip.is_empty() or str(trip.back()) != "goal":
				trip.append("goal")

			cnpc["pos"] = p["goal"]
			wet.wagon_pos = p["goal"]   # the wagon came along behind him
		else:
			trip.append("work" if bool(p.get("work", false)) else "wait")

		if _n == 0:
			check(wet.follows == follows_was and not wagon_job.has("hitched"), "far from the wagon the carter walks up to it; it does not come to him")

		if trip.size() == 2 and str(trip.back()) == "work" and not bool(wagon_job.get("checked_load", false)):
			wagon_job["checked_load"] = true
			check(int(wagon_job["cargo"].get("3", 0)) == 100 and int(wagon_job["cargo"].get("41", 0)) == 10 and bool(wagon_job.get("full", false)) and (site["res"] as Dictionary).is_empty(),
				"one material a load: all 100 stones (200 kg) first, filled up with 10 copper ore to 300 kg; full, it leaves its spot (%s)" % str(wagon_job["cargo"]))

	wagon_job.erase("checked_load")
	check(trip == ["goal", "work", "goal", "work", "goal", "wait"] and int(st.get("wagon_loads", 0)) == 1 and int(wet.piles[int(st["yard"]["piles"]["3"])]) == yard_stone + 100
		and int(wagon_job["cargo"].get("41", 0)) == 10 and int(site["held"]["41"]) == 0 and (site["res"] as Dictionary).size() == 1,
		"to the wagon, out to the site, load, back to the yard, unload; out again: copper first this time, and with only 100 kg there it waits at its spot until full (%s)" % str(trip))
	# Dave 29 Dec 2026 (carter finishes his last load): past the shift end, a carter whose wagon holds goods stays on: _plan_of gives him his
	# drive step, not the off-shift plan (review of the carter patch: the overtime must run through _plan_of).
	var ot_clock: float = clock
	var ot_ends: float = float(scan_town.shift_hours(st)[1])
	clock = floorf(clock / scan_town.DAY_S) * scan_town.DAY_S + (ot_ends + 1.0) * 3600.0
	if not (wagon_job["workers"] as Array).has(str(carter["id"])):
		wagon_job["workers"] = [str(carter["id"])]
	var ot_plan: Dictionary = scan_town._plan_of(cnpc)
	check(not scan_town.on_shift(scan_town._now(), st, carter) and preload("res://src/stream/town_wagon_run.gd").overtime(scan_town, st, carter) and not ot_plan.has("sleep") and not ot_plan.has("away") and not ot_plan.has("sit"),
		"an hour past the shift, goods on the wagon: _plan_of keeps the carter driving (overtime), not asleep or at the fire (%s)" % str(ot_plan))
	clock = ot_clock
	if (st["yard"]["piles"] as Dictionary).has("41"):
		wet.piles[int(st["yard"]["piles"]["41"])] = 0   # the yard's copper ore from this load taken off again: the smith's checks below count their own
	wagon_job["cargo"] = {}

	var w2: Dictionary = {"id": "w2", "kind": "wagon", "wid": 778, "cargo": {}}   # a second wagon, 5 m behind the first (not on the board)
	var behind: Vector3 = wet.wagon_pos - Vector3(5.0, 0.0, 0.0)
	var on_way: Vector2 = Vector2(wet.wagon_pos.x + 50.0, wet.wagon_pos.z)
	var yields: bool = scan_town._wagon_yields(st, w2, 778, behind, on_way)
	var away: bool = scan_town._wagon_yields(st, w2, 778, behind, Vector2(wet.wagon_pos.x - 50.0, wet.wagon_pos.z))
	w2["full"] = true
	check(yields and not away and not scan_town._wagon_yields(st, w2, 778, behind, on_way), "traffic: a wagon waits 5 m behind another on its way, not when going the other way; a full wagon has the right of way")
	var ring: Array = [[Vector2(100.0, 100.0), 12.0]]   # one-way loops (Dave's staging design, 21 Dec 2026)
	var spot_far: Vector2 = Vector2(100.0, 100.0) + Vector2.from_angle(PI) * 12.0
	var in_at: Vector2 = TownScript._loop_way(ring, Vector2(100.0, 60.0), spot_far, 8.0)
	check(in_at.distance_to(Vector2(100.0, 88.0)) < 0.01, "a wagon drives in at the loop's ring point nearest it, not across the loop (%s)" % str(in_at))
	var next_at: Vector2 = TownScript._loop_way(ring, Vector2(100.0, 88.0), spot_far, 8.0)
	check(absf(next_at.distance_to(Vector2(100.0, 100.0)) - 12.0 / cos(8.0 / 12.0)) < 0.01 and (next_at - Vector2(100.0, 100.0)).angle() > -PI / 2.0,
		"on the ring it drives round one way, angle up (%s)" % str(next_at))
	check(TownScript._loop_way(ring, Vector2(100.0, 100.0) + Vector2.from_angle(PI - 0.3) * 12.0, spot_far, 8.0) == spot_far, "near the spot on the ring: to the spot")
	var out_at: Vector2 = TownScript._loop_way(ring, Vector2(100.0, 88.0), Vector2(100.0, 0.0), 8.0)
	check(out_at == Vector2(100.0, 0.0), "facing its goal away from the loop: it leaves")
	check(TownScript._loop_way(ring, Vector2(0.0, 0.0), Vector2(50.0, 0.0), 8.0) == Vector2(50.0, 0.0), "no loop on its way: straight on")
	check(TownScript._loop_way(ring, Vector2(100.0, 115.0), Vector2(200.0, 115.0), 8.0) == Vector2(200.0, 115.0), "a wagon passing 15 m from the middle (the road's lane) is not pulled onto the ring (review #2795)")
	for start_deg in [0.0, 90.0, 200.0, 300.0]:   # it walks round in 1 m steps and leaves within one lap, whichever side its goal is on (review #2795)
		var at: Vector2 = Vector2(100.0, 100.0) + Vector2.from_angle(deg_to_rad(start_deg)) * 12.0
		var goal: Vector2 = Vector2(100.0, 100.0) + Vector2.from_angle(deg_to_rad(start_deg + 45.0)) * 30.0
		var steps: int = 0
		while at.distance_to(goal) > 1.0 and steps < 400:
			var aim: Vector2 = TownScript._loop_way(ring, at, goal, 8.0)
			at += (aim - at).normalized() * minf(1.0, at.distance_to(aim))
			steps += 1
		check(steps < 120, "from %d deg on the ring it drives round and out to a goal 45 deg on, in %d 1 m steps (no endless laps)" % [int(start_deg), steps])
	var lap_at: Vector2 = Vector2(112.0, 100.0)   # half a lap in 0.16 m steps (a 10 Hz tick): it keeps to the ring, not spiralling in (review #2795)
	var lap_off: float = 0.0
	for _i in range(240):
		var aim2: Vector2 = TownScript._loop_way(ring, lap_at, Vector2(88.0, 100.0), 8.0)
		lap_at += (aim2 - lap_at).normalized() * 0.16
		lap_off = maxf(lap_off, absf(lap_at.distance_to(Vector2(100.0, 100.0)) - 12.0))
	check(lap_off < 0.7, "round the ring in 0.16 m steps it keeps within 0.7 m of it, the last 8 m chord to the spot included (%.2f m off at most)" % lap_off)
	var turn_cart: Dictionary = {"id": "c9", "kind": "cart", "at": [float(site["x"]) + 30.0, float(site["z"])], "a": [0.0, 0.0], "state": "working"}
	scan_town._cart_off(st, turn_cart)
	var turn_far: Dictionary = {"id": "c10", "kind": "cart", "at": [float(site["x"]) + 400.0, float(site["z"])], "a": [0.0, 0.0], "state": "working"}
	scan_town._cart_off(st, turn_far)
	check(bool(turn_cart["deliver"]) and turn_cart.has("turn") and bool(turn_far["deliver"]) and not turn_far.has("turn"), "a loaded sleigh turns round at the nearest drop-off site loop (30 m off), not one 400 m off")
	check(bool(wagon_job.get("hitched", false)), "at the wagon he leads it")
	var wpos_was: Variant = st["wagon"].get("pos")
	var stop_clock: float = clock
	clock = floorf(clock / scan_town.DAY_S) * scan_town.DAY_S + (float(scan_town.shift_hours(st)[1]) + 0.5) * 3600.0   # half an hour past the shift end (within overtime_h)
	st["wagon"]["pos"] = [float(st["yard"]["x"]) + float(scan_town.cfg["wagon_run"].get("halt_m", 10.0)) + 200.0, 0.0, float(st["yard"]["z"])]   # out at the site
	scan_town._stop_orders(st)
	check(bool(wagon_job.get("hitched", false)) and (wagon_job["workers"] as Array).has(str(carter["id"])), "the shift's end with the wagon out: he keeps his order and drives home first (Dave 29 Dec 2026)")
	st["wagon"]["pos"] = [float(st["yard"]["x"]), 0.0, float(st["yard"]["z"])]   # home in the yard
	wagon_job["cargo"] = {}
	for k in ["full", "supplies", "mill"]:
		wagon_job.erase(k)
	scan_town._stop_orders(st)
	check(not wagon_job.has("hitched"), "the shift's end, the wagon home and empty: the order is put down; tomorrow he walks up to the wagon again")
	clock = stop_clock
	if wpos_was == null:
		st["wagon"].erase("pos")
	else:
		st["wagon"]["pos"] = wpos_was
	check(wet.horse_calls > 0 and int(st["wagon"]["horse"]) == 55 and wet.follows > 0, "the town's horse stands at the wagon and the wagon follows the carter")

	# The smithy (stage 8 part 3): Pax lays the Primitive smithy in the yard; the workers build it (logs and stone from the yard, clay Tom buys);
	# the smith makes the copper tools the workers miss from ingots Tom buys; at the wage pay they take them before Tom buys any.
	wet.site_tries = 0
	wet.site_takes_at = 1
	st["blacksmith"] = {"state": "site"}
	scan_town._place_in_yard(st, "blacksmith")
	var spad: Array = (st["jobs"] as Array).filter(func(j): return str(j.get("kind", "")) == "lot" and str(j.get("id", "")).begins_with("%s_blacksmith_lot" % st["id"]))
	var sbuild_id: String = "%s_blacksmith_build" % st["id"]
	check(str(st["blacksmith"]["state"]) == "build" and spad.size() == 1 and spad[0]["after"] == [sbuild_id] and (spad[0]["patches"] as Array).all(func(p): return (p as Array).size() > 2)
		and is_equal_approx(float(spad[0]["rect"]["half_l"]), float(scan_town.cfg["works"]["blacksmith"].get("box_m", [3.0, 3.0])[0])),
		"the smithy site at once; its pad (box_m, levelled 10 m past and feathered, not under it) after it stands (Lane A d823b135: the pad first missed day 2) (%s)" % (str(spad[0]["rect"]) if not spad.is_empty() else "no pad"))
	if not spad.is_empty():
		var pad_said: bool = (st["log"] as Array).any(func(l): return str(l).contains("levelled round it once it stands"))
		var river_wait: bool = scan_town._paths_open(st) or scan_town._road_stage(st) in ["plan", "fresh"]
		var pad_vals: String = "pad_of %s, crew_wants %s, take_prio %d, waits %s, stage %s, log said %s" % [str(spad[0].get("pad_of", "")), str(TownScript.BuildOrder.crew_wants(scan_town, spad[0])),
			TownScript.BuildOrder.take_prio(scan_town, spad[0]), str(scan_town._waits_for_roads(st, spad[0])), scan_town._road_stage(st), str(pad_said)]
		check(str(spad[0].get("pad_of", "")) == "blacksmith" and TownScript.BuildOrder.crew_wants(scan_town, spad[0]) and TownScript.BuildOrder.take_prio(scan_town, spad[0]) == int(scan_town.cfg["works"]["blacksmith"].get("crew_prio", 50))
			and scan_town._waits_for_roads(st, spad[0]) == river_wait and pad_said,
			"the pad: waits for River Rd, then pad_crew hands at the crew prio (coordinator 27 Dec 2026: levelled by day 3-4) (%s)" % pad_vals)
		var pad_n: int = int(scan_town.cfg["works"]["blacksmith"].get("pad_crew", 1))
		spad[0]["workers"] = range(pad_n).map(func(k): return "pad_w%d" % k)
		check(not TownScript.BuildOrder.crew_wants(scan_town, spad[0]) and TownScript.BuildOrder.take_prio(scan_town, spad[0]) == int(spad[0]["prio"]), "with its pad_crew hands (%d) the rest stay on the roads" % pad_n)
		spad[0]["workers"] = []
	var sjobs: Array = (st["jobs"] as Array).filter(func(j): return str(j.get("works", "")) == "blacksmith" and str(j.get("kind", "")) == "build")
	var smithy_at: Vector2 = Vector2(float(st["blacksmith"]["home"][0]), float(st["blacksmith"]["home"][1]))
	check(str(st["blacksmith"]["state"]) == "build" and sjobs.size() == 1 and absf(smithy_at.distance_to(Vector2(20050.0, 5050.0)) - sqrt(164.0)) < 0.2, "Pax lays the smithy site in the yard, beside the wagon's place (%s)" % str(st["blacksmith"]))
	var sj: Dictionary = sjobs[0] if not sjobs.is_empty() else {}
	wet.site_need = {"log": 2, "stone": 4, "clay": 10}
	mill_trade.item_offers = {"clay": [["hob", "clay", 3, 10]]}
	st["funds_copper"] = 100
	scan_town._buy_for_builds(st, 0)
	check(int(st["funds_copper"]) == 97 and int(sj["stock"].get("clay", 0)) == 10, "Tom buys the clay; the yard has the logs and the stone (funds %d)" % int(st["funds_copper"]))
	sj["state"] = "working"
	var ssteps: int = 0

	while not scan_town._step_job(st, sj) and ssteps < 10:
		ssteps += 1

	check(ssteps == 5 and (st["works"] as Array).has("blacksmith") and str(st["blacksmith"]["state"]) == "built", "the smithy stands (%d steps)" % ssteps)
	var st_jobs: int = (st["jobs"] as Array).size()
	st["smelter"] = {"state": "site"}
	var refuse_was: int = wet.piece_refuse
	wet.piece_refuse = 0   # the fake refuses the first piece call: this check is the spot, not the refusal
	scan_town._place_beside(st, "smelter")
	wet.piece_refuse = refuse_was
	var yard_smelt: Array = wet.piece_calls.back() if not wet.piece_calls.is_empty() else [0, Vector3.ZERO]
	var ys_at: Vector3 = yard_smelt[1]
	check(str(st["smelter"]["state"]) == "build" and int(yard_smelt[0]) == 200 and is_nan(ys_at.y) and absf(Vector2(ys_at.x, ys_at.z).distance_to(smithy_at) - 3.5) < 0.01,
		"Pax lays the smelter on the ground 3.5 m beside the yard smithy (Dave 26 Dec 2026: the smithy with a smelter by day 2) (%s)" % str(ys_at))
	var smith_stand: Vector2 = Vector2(float(st["blacksmith"]["at"][0]), float(st["blacksmith"]["at"][1]))
	check(Vector2(ys_at.x, ys_at.z).distance_to(smith_stand) > 5.0, "the smelter stands on the side away from the smith's work spot (review #3113) (%s, smith at %s)" % [str(ys_at), str(smith_stand)])
	(st["jobs"] as Array).resize(st_jobs)
	st.erase("smelter")
	scan_town._start_smith(st)
	st["camp_piles"] = {"stick": 950}   # the sticks the smith gathered by hand (NPC same rules, Dave 23 Dec 2026)
	wet.piles[950] = 20
	var smith_job: Dictionary = (st["jobs"] as Array).filter(func(j): return str(j.get("kind", "")) == "smith")[0]
	var hand: Dictionary = scan_town._hire_role(st, "worker")
	hand["tools"] = []
	_smith_round(scan_town, st, smith_job)
	check(not str(smith_job.get("needs", [])).contains("copper_ingot") and int(st.get("tools_made", 0)) == 0,
		"no ingots: no tool, and nothing on Tom's list for it (Dave 23 Dec 2026: tools from the miners' ore only) (%s)" % str(smith_job.get("needs")))
	var stock_now: Dictionary = smith_job.get("stock", {})
	stock_now["copper_ingot"] = 8   # the town smelter's ingots from the miners' ore
	smith_job["stock"] = stock_now

	for _n in 5:
		_smith_round(scan_town, st, smith_job)

	check(int(st.get("tools_made", 0)) == 4 and (st["tool_store"] as Array).size() == 4 and int(smith_job["stock"]["copper_ingot"]) == 0, "the smith makes the 4 tools the worker misses, no more (%d)" % int(st.get("tools_made", 0)))
	mill_trade.offers = {"axe": [["hob", "stone_axe", 20, 900, 11]], "hoe": [["hob", "wooden_hoe", 20, 2025, 8]]}
	var sold_was: int = mill_trade.tools_sold
	scan_town._check_tools(st, hand, 0)
	check(scan_town.tools_of(hand, "axe") == 2 and scan_town.tools_of(hand, "hoe") == 2 and (st["tool_store"] as Array).is_empty() and mill_trade.tools_sold == sold_was, "the worker takes his tools from the smithy; Tom buys none")
	(hand["tools"] as Array).erase((hand["tools"] as Array).filter(func(tool): return str(tool["class"]) == "hoe").back())   # T2: shovels follow the hoes
	scan_town._check_tools(st, hand, 0)
	check(scan_town.tools_of(hand, "hoe") == 1 and mill_trade.tools_sold == sold_was, "one hoe left: he waits for the smith's next one")
	(hand["tools"] as Array).erase((hand["tools"] as Array).filter(func(tool): return str(tool["class"]) == "hoe").back())
	scan_town._check_tools(st, hand, 0)
	check(scan_town.tools_of(hand, "hoe") == 1 and mill_trade.tools_sold == sold_was, "no hoe at all: he makes his own wooden hoe so that he can work; Tom buys none")
	# Make before buy (Dave 20 Dec 2026): the smith smelts the mines' copper ore with the kiln's charcoal from yard logs and makes the nails the
	# building sites wait for, onto the yard's piles; Tom buys only buy_share of a good the town makes.
	st["works"] = ["blacksmith", "sawmill", "smelter", "kiln"]
	st["tool_store"] = [{"id": "copper_axe", "class": "axe", "uses": 1.0}, {"id": "copper_axe", "class": "axe", "uses": 1.0}, {"id": "copper_hoe", "class": "hoe", "uses": 1.0}, {"id": "copper_hoe", "class": "hoe", "uses": 1.0}]
	smith_job["stock"] = {}
	smith_job.erase("blocked_day")
	scan_town._yard_goods(st, "41", 10)
	wet.piles[int(st["yard"]["piles"]["7"])] = 3
	var nail_job: Dictionary = {"id": "nail_build", "kind": "build", "works": "inn", "name": "the inn", "state": "working", "site": 1, "sites": [], "at": [0.0, 0.0], "stock": {}, "spare": {}, "prio": 435, "after": [], "workers": []}
	var other_builds: Array = (st["jobs"] as Array).filter(func(j): return str(j.get("kind", "")) == "build" and str(j.get("state", "")) != "done")
	var other_states: Array = other_builds.map(func(j): return str(j["state"]))

	for j in other_builds:
		j["state"] = "done"   # the fake's one site need would count for them too

	(st["jobs"] as Array).append(nail_job)
	wet.site_need = {"copper_nails": 150}
	check(scan_town._smith_parts_wanted(st) == ["copper_nails"] and scan_town._town_makes(st, "copper_nails") and scan_town._town_makes(st, "copper_ingot") and scan_town._town_makes(st, "charcoal"), "the site waits for 150 copper nails; the town makes nails, copper ingots and charcoal")
	wet.item_pos[int(st["yard"]["piles"]["7"])] = Vector3(7.0, 0.0, 7.0)
	scan_town._smith_step(st, smith_job)
	check(str(smith_job.get("go", {}).get("item", "")) == "log" and int(wet.piles[int(st["yard"]["piles"]["7"])]) == 3, "no fuel: the smith walks to the yard's log pile for a log; the log stays there until he stands at it")
	scan_town._smith_step(st, smith_job)
	scan_town._smith_step(st, smith_job)
	check(int((smith_job.get("made", {}) as Dictionary).get("charcoal", 0)) == 100 and scan_town._yard_count(st, "charcoal") == 0 and smith_job.has("go"),
		"he burns it to 100 charcoal at the kiln and carries it: nothing on the yard before he lays it")
	_smith_round(scan_town, st, smith_job)
	check(scan_town._yard_count(st, "charcoal") == 100 and int(wet.piles[int(st["yard"]["piles"]["7"])]) == 2, "at the yard's goods end the 100 charcoal go down")
	wet.item_pos.erase(int(st["yard"]["piles"]["7"]))
	_smith_round(scan_town, st, smith_job)
	check(scan_town._yard_count(st, "copper_ingot") == 4 and scan_town._yard_count(st, "copper_ore") == 6 and scan_town._yard_count(st, "charcoal") == 96, "he smelts 4 copper ore into 4 ingots with 4 charcoal")
	_smith_round(scan_town, st, smith_job)
	_smith_round(scan_town, st, smith_job)
	check(scan_town._yard_count(st, "copper_nails") == 200 and scan_town._yard_count(st, "copper_ingot") == 2, "he makes 2 batches of 100 copper nails for the 150 the site needs")
	_smith_round(scan_town, st, smith_job)
	check(scan_town._yard_count(st, "copper_nails") == 200 and scan_town._yard_count(st, "copper_ingot") == 6, "enough nails: he smelts again while the yard holds under 20 ingots")
	check(scan_town._build_make(st, nail_job, "copper_nails", 0) == 0, "with a smith the site workers make no nails themselves")
	smith_job["needs"] = [["copper_ingot", 10]]
	mill_trade.item_offers = {"copper_ingot": [["durgrim", "copper_ingot", 1, 1]]}
	st["funds_copper"] = 200
	scan_town._buy_for_builds(st, 0)
	check(int(smith_job["stock"].get("copper_ingot", 0)) == 2, "the town smelts copper: Tom buys only a fifth of the 10 ingots from the traders (%d)" % int(smith_job["stock"].get("copper_ingot", 0)))
	(st["jobs"] as Array).erase(nail_job)
	# Until ore comes in, Tom buys copper ore for the smith when a trader offers it, else ingots.
	smith_job["needs"] = [["copper_ingot", 5]]
	smith_job["stock"] = {}
	var ore_pile: int = int(st["yard"]["piles"]["41"])
	wet.piles[ore_pile] = 0
	mill_trade.item_offers = {"copper_ore": [["durgrim", "copper_ore", 1, 1]], "copper_ingot": [["durgrim", "copper_ingot", 3, 1]]}
	mill_trade.item_offers["charcoal"] = [["durgrim", "charcoal", 1, 1]]
	var own_fuel: int = maxi(5 - scan_town._yard_count(st, "charcoal") - scan_town._yard_count(st, "coal"), 0)
	scan_town._buy_for_builds(st, 0)
	check(int(smith_job["stock"].get("copper_ore", 0)) == 5 and int(smith_job["stock"].get("copper_ingot", 0)) == 0, "no ore in the yard: Tom buys 5 copper ore, not ingots")
	check(int(smith_job["stock"].get("charcoal", 0)) >= mini(own_fuel, 1) and int(smith_job["stock"].get("charcoal", 0)) <= own_fuel, "and the charcoal for his own order's ore on the same round (Lane A b99f1056: a guard's bronze) (%d of %d)" % [int(smith_job["stock"].get("charcoal", 0)), own_fuel])
	mill_trade.item_offers.erase("charcoal")
	smith_job["stock"].erase("charcoal")
	scan_town._buy_for_builds(st, 0)
	check(int(smith_job["stock"].get("copper_ore", 0)) == 5, "the bought ore counts: no second buy")
	smith_job["stock"] = {}
	var offers_was: Dictionary = mill_trade.item_offers
	st["store"] = {"copper_ore": 5}   # bought ahead (StoreMaster.buy_ahead); no trader offers ore now
	mill_trade.item_offers = {"copper_ingot": [["durgrim", "copper_ingot", 3, 1]]}
	scan_town._buy_for_builds(st, 0)
	check(int(smith_job["stock"].get("copper_ore", 0)) == 5 and int(smith_job["stock"].get("copper_ingot", 0)) == 0 and int(st["store"]["copper_ore"]) == 0,
		"the ore Tom bought ahead goes to the smith's order, though no trader offers ore now (no ingots bought)")
	st.erase("store")
	mill_trade.item_offers = offers_was
	smith_job["blocked_day"] = 7
	scan_town._yard_goods(st, "41", 4)
	check(not smith_job.has("blocked_day"), "ore reaches the yard: the waiting smith tries again at once")
	# Tom buys the ore for all the nails the sites wait for, not only the smith's next ingot (coordinator 20 Dec 2026, Lane A #2726).
	(st["jobs"] as Array).append(nail_job)
	wet.site_need = {"copper_nails": 750}
	wet.piles[ore_pile] = 0
	wet.piles[int(st["yard"]["piles"]["42"])] = 0
	smith_job["needs"] = []
	smith_job["stock"] = {}
	check(int(scan_town._smith_ingot_demand(st).get("copper_ingot", 0)) == 6, "550 nails still wanted (200 on the yard): 6 copper ingots")
	mill_trade.item_offers["charcoal"] = [["durgrim", "charcoal", 1, 1]]
	var yard_fuel: int = scan_town._yard_count(st, "charcoal") + scan_town._yard_count(st, "coal")
	scan_town._buy_for_builds(st, 0)
	check(int(smith_job["stock"].get("copper_ore", 0)) == 6, "Tom buys 6 copper ore for them (%d)" % int(smith_job["stock"].get("copper_ore", 0)))
	check(int(smith_job["stock"].get("charcoal", 0)) >= mini(maxi(6 - yard_fuel, 0), 1) and int(smith_job["stock"].get("charcoal", 0)) <= maxi(6 - yard_fuel, 0),
		"and the charcoal to smelt it, on the same round (Lane A cc0a70c5: the fuel came the next morning) (%d, yard %d)" % [int(smith_job["stock"].get("charcoal", 0)), yard_fuel])
	mill_trade.item_offers.erase("charcoal")
	(st["jobs"] as Array).erase(nail_job)
	wet.site_need = {}
	# A lot bigger than the order's need: the rest goes to Tom's store for the next order (Lane A #2726: the smelter kept all 40 clay).
	var clay_a: Dictionary = {"id": "ca", "kind": "build", "name": "the smelter", "site": 1, "stock": {}, "spare": {}}
	var clay_b: Dictionary = {"id": "cb", "kind": "build", "name": "the kiln", "site": 2, "stock": {}, "spare": {}}
	var ct: Dictionary = {"id": "ct", "jobs": [clay_a, clay_b], "funds_copper": 1000, "yard": {"goods": [], "piles": {}}, "log": []}
	wet.site_need = {"clay": 24}
	mill_trade.item_offers = {"clay": [["durgrim", "clay", 5, 40]]}
	scan_town._buy_for_builds(ct, 0)
	check(int(clay_a["stock"].get("clay", 0)) == 24 and int(clay_b["stock"].get("clay", 0)) == 24 and int(ct["store"].get("clay", 0)) == 32, "each order holds only its 24 clay; the second takes the first lot's 16 first; 32 wait in Tom's store")
	wet.site_need = {}
	# The second tier (Dave 20 Dec 2026: "The second tier Forge and smelter can make iron stuff"): the Improved smithy and smelter.
	st["works"] = ["blacksmith", "sawmill", "smelter", "kiln", "blacksmithy", "improved_smelter"]
	check(not scan_town._town_makes(st, "glass_pane"), "no sand on the yard and no sand pit: no glass (sand is dug now, not free; Dave 22 Dec 2026)")
	scan_town._yard_goods(st, "49", 8)
	check(scan_town._smith_makes(st, "hinges") and scan_town._smith_makes(st, "metal_window") and scan_town._town_makes(st, "glass_pane") and not scan_town._town_makes(st, "iron_ingot"), "with the Improved smithy the smith makes iron hinges and windows; glass from the yard's sand; no iron ingots without iron ore")
	check(scan_town._keep_ore(st, "iron_ore") == 200 and scan_town._keep_ore(st, "copper_ore") == 200 and scan_town._keep_ore(st, "stone") == 0 and scan_town._keep_ore(st, "sand") == 200, "with a smithy Tom keeps 200 of each ore the smelters use off his sales (sand too)")
	scan_town._yard_goods(st, "45", 8)
	scan_town._yard_goods(st, "43", 100)
	wet.piles[int(st["yard"]["piles"]["42"])] = 300   # copper ingots in hand, over smelt.copper_ingot.keep (240): the copper smelt waits
	var smelt_needs: Array = []
	wet.item_pos[int(st["yard"]["piles"]["45"])] = Vector3(5.0, 0.0, 5.0)
	wet.item_pos[int(st["yard"]["piles"]["49"])] = Vector3(5.0, 0.0, 5.0)   # sand is dug now, not free: it lies on the yard's pile too
	check(scan_town._smelt_step(st, smith_job, smelt_needs) and (smith_job.get("smith_fetch", {}) as Dictionary).has("iron_ore") and not smith_job.has("fetch") and scan_town._yard_count(st, "iron_ore") == 8,
		"NPC same rules: the iron ore is on the yard's pile, not in his hands: a fetch (not the camp gatherer's \"fetch\" key), nothing smelted yet")
	scan_town._smith_go(st, smith_job)
	check(str(smith_job.get("go", {}).get("item", "")) == "iron_ore" and is_equal_approx(float(smith_job["go"]["at"][0]), 5.0) and scan_town._yard_count(st, "iron_ore") == 8,
		"he walks to the ore pile; the ore stays there until he stands at it (%s)" % str(smith_job.get("go", {})))
	check(_smelt_round(scan_town, st, smith_job, smelt_needs) and scan_town._yard_count(st, "iron_ingot") == 8 and scan_town._yard_count(st, "iron_ore") == 0, "he smelts the miners' 8 iron ore into 8 iron ingots")
	check(_smelt_round(scan_town, st, smith_job, smelt_needs) and scan_town._yard_count(st, "glass_pane") == 2 and scan_town._yard_count(st, "sand") == 0, "then fires the yard's 8 sand into 2 glass panes (4 a pane)")
	# NPC same rules (Dave 23 Dec 2026): a station works at its own pace, as a player's: smelt.ingot_s 20 real s an ingot (480 game s at 24x),
	# a kiln kilns.piece_s 3 real s a Charcoal (a log of 100: 7200 game s). The bank holds at most a full load (smelter input 20, kiln batch_logs 2).
	var StationTime = load("res://src/stream/town_station_time.gd")
	var sta: Dictionary = {}
	var sta_clock: float = clock
	check(StationTime.due(scan_town, sta, "smelter") == 20, "an idle smelter: a full load is due (%d)" % StationTime.due(scan_town, sta, "smelter"))
	StationTime.used(scan_town, sta, "smelter", 20)
	check(StationTime.due(scan_town, sta, "smelter") == 0, "20 ingots out: the smelter's time is spent")
	clock += 480.0
	check(StationTime.due(scan_town, sta, "smelter") == 1, "480 game s later: one more ingot (%d)" % StationTime.due(scan_town, sta, "smelter"))
	clock += 480.0 * 40.0
	check(StationTime.due(scan_town, sta, "smelter") == 20, "a long wait banks one load only (%d)" % StationTime.due(scan_town, sta, "smelter"))
	StationTime.used(scan_town, sta, "kiln", 2)
	check(StationTime.due(scan_town, sta, "kiln") == 0, "2 logs burnt: the kiln is busy")
	clock += 7200.0
	check(StationTime.due(scan_town, sta, "kiln") == 1, "a log burns in 2 game hours (%d)" % StationTime.due(scan_town, sta, "kiln"))
	var kiln_t: Dictionary = {"works": ["kiln"], "station_s": {"kiln": scan_town._now()}}
	var kiln_job: Dictionary = {"hold": {"log": 1}}
	check(not scan_town._kiln_step(kiln_t, kiln_job) and int(kiln_job["hold"]["log"]) == 1 and (kiln_job.get("smith_fetch", {}) as Dictionary).is_empty(), "the kiln still burns: he keeps his log and fetches no other")
	# A busy smelter with the ore in his hands: nothing smelted, and the order is marked station_busy (no blocked day, no buy for Tom: town_smith.gd).
	var busy_job: Dictionary = {"hold": {"iron_ore": 4, "charcoal": 4}}
	st["station_s"] = {"smelter": scan_town._now(), "improved_smelter": scan_town._now()}
	var smelted_was: int = int(st.get("ingots_smelted", 0))
	check(not scan_town._smelt_step(st, busy_job, []) and bool(busy_job.get("station_busy", false)) and int(st.get("ingots_smelted", 0)) == smelted_was and int(busy_job["hold"]["iron_ore"]) == 4,
		"the smelter still works on its last load: no ingot, he keeps the ore and waits (%s)" % str(busy_job))
	st.erase("station_s")
	busy_job.erase("station_busy")
	check(scan_town._smelt_step(st, busy_job, []) and int(st.get("ingots_smelted", 0)) == smelted_was + 4 and not busy_job.has("station_busy"), "an idle smelter smelts his 4 iron ore at once")
	wet.piles[int(st["yard"]["piles"]["42"])] = 40   # 40 copper ingots: over keep_ingots 20, under the copper keep 240
	var cu_job: Dictionary = {"hold": {"copper_ore": 4, "charcoal": 4}}
	var cu_was: int = int(st.get("ingots_smelted", 0))
	check(scan_town._smelt_step(st, cu_job, []) and int(st.get("ingots_smelted", 0)) == cu_was + 4 and int(cu_job["hold"]["copper_ore"]) == 0, "40 copper ingots on the yard: he still smelts copper for the hall (smelt.copper_ingot.keep 240)")
	wet.piles[int(st["yard"]["piles"]["42"])] = 300
	check(int(scan_town.cfg["works"]["smelter"]["smelt"]["copper_ingot"]["keep"]) >= 205 and scan_town.cfg["works"]["improved_smelter"]["smelt"].has("copper_ingot"),
		"the hall's 205 copper ingots: the smelter keeps smelting copper past 20, and the Improved smelter smelts copper too")
	clock = sta_clock
	wet.item_pos.erase(int(st["yard"]["piles"]["45"]))
	wet.item_pos.erase(int(st["yard"]["piles"]["49"]))
	(st["jobs"] as Array).append(nail_job)
	wet.site_need = {"hinges": 20}
	check(scan_town._smith_parts_wanted(st) == ["hinges"], "a site waits for 20 iron hinges: the smith wants them (Lane A #2728: the Improved smithy's list was not read)")
	smith_job["needs"] = []
	smith_job.erase("blocked_day")
	_smith_round(scan_town, st, smith_job)
	check(scan_town._yard_count(st, "hinges") == 20 and scan_town._yard_count(st, "iron_ingot") == 7, "he makes 20 iron hinges from 1 iron ingot")
	check(scan_town._keep_ore(st, "iron_ingot") == 200 and scan_town._keep_ore(st, "glass_pane") == 200 and scan_town._keep_ore(st, "hinges") == 200, "Tom keeps the ingots, glass and smith parts off his sales too")
	wet.site_need = {"wooden_cart_wheel": 2}
	check(scan_town._smith_parts_wanted(st).has("iron_band"), "a site waits for 2 cart wheels: the smith wants their iron bands (Lane A d23e9ba4: no band for 12 days, no handcart or wagon) (%s)" % str(scan_town._smith_parts_wanted(st)))
	(st["jobs"] as Array).erase(nail_job)
	wet.site_need = {}
	check(scan_town._no_source(st, [["hinges", 1]]) == "", "iron hinges now have a source")
	# Left-out sites go back to the builders once their good has a source.
	st["inn_test"] = {"state": "built", "left_out": [[71, 1.0, 2.0, 0.5, "horn_pane"], [72, 1.0, 3.0, 0.5, "tallow"]]}
	wet.site_need = {"glass_pane": 2}   # the lantern's cost is glass now (Dave 20 Dec 2026): the site's needs count, not the good it was left out for
	(st["works"] as Array).append("inn_test")
	var jobs_n: int = (st["jobs"] as Array).size()
	st.erase("left_out_h")   # a new game hour (once an hour)
	scan_town._reopen_left_out(st)
	var rest: Dictionary = (st["jobs"] as Array).back()
	check((st["jobs"] as Array).size() == jobs_n + 1 and bool(rest.get("rest", false)) and int(rest["site"]) == 71 and (rest["sites"] as Array).size() == 1 and not st["inn_test"].has("left_out"), "the lantern site (glass now) and the rest go back in one build order")
	st.erase("left_out_h")
	scan_town._reopen_left_out(st)
	check((st["jobs"] as Array).size() == jobs_n + 1, "nothing left out now: no second order")
	st["inn_test"]["left_out"] = [[73, 1.0, 4.0, 0.5, "horn_pane"]]
	scan_town._reopen_left_out(st)
	check((st["jobs"] as Array).size() == jobs_n + 1 and st["inn_test"].has("left_out"), "the same game hour: the left-out rows are not looked at again (once an hour)")
	st["inn_test"].erase("left_out")
	rest["blocked_day"] = 7
	scan_town._yard_goods(st, "47", 1)
	check(not rest.has("blocked_day"), "a good reaches the yard: the waiting builders try again the same day (Lane A #2728)")
	wet.site_need = {}
	(st["jobs"] as Array).erase(rest)
	(st["works"] as Array).erase("inn_test")
	st.erase("inn_test")
	st["works"] = ["blacksmith", "sawmill", "smelter", "kiln"]
	# Town guards (Dave 20 Dec 2026: "guards to maintain the peace and patrol the roads"; thread picks open to Dave).
	var g_need: int = scan_town._guards_needed(st)
	check(g_need >= 2 and not scan_town._upgrade_ok(st), "the town needs at least 2 guards; without them no upgrade stage starts (%d)" % g_need)
	var g_stage: int = int(st.get("stage", 0))
	var g_cfg: Dictionary = scan_town.cfg.get("guards", {})
	var g_staff: Array = st["staff"]
	st["staff"] = range(16).map(func(k): return "gs_w%d" % k)

	for k in 16:
		scan_town.staff["gs_w%d" % k] = {"id": "gs_w%d" % k, "town": str(st["id"]), "role": "worker"}

	st["stage"] = 0
	var g_settle: int = scan_town._guards_needed(st)
	st["stage"] = 1
	var g_hamlet: int = scan_town._guards_needed(st)
	check(g_settle == mini(maxi(int(g_cfg.get("min", 2)), ceili(16.0 / float(g_cfg.get("per_staff_settlement", g_cfg.get("per_staff", 4))))), scan_town._rows_of("guard").size()) and g_settle <= g_hamlet,
		"16 workers before the hamlet: guards by per_staff_settlement (%d), from the hamlet by per_staff (%d) (Lane A 7873c876: 4 guards held 4 beds)" % [g_settle, g_hamlet])

	for k in 16:
		scan_town.staff.erase("gs_w%d" % k)

	st["staff"] = g_staff
	st["stage"] = g_stage
	var g1: Dictionary = scan_town._hire_role(st, "guard")
	var g2: Dictionary = scan_town._hire_role(st, "guard")
	check(str(g1.get("role", "")) == "guard" and scan_town._role_count(st, "guard") == 2 and scan_town._guard_index(st, str(g1["id"])) == 0 and scan_town._guard_index(st, str(g2["id"])) == 1, "two guards hired: the first takes the day shift, the second the night")
	var g_stone: Vector2 = Vector2(float(st["centre"]["stone"][0]), float(st["centre"]["stone"][1]))
	var mountain_end: Array = (scan_town._mountain_road(st)["points"] as Array).back()

	for job in st["jobs"]:
		if str(job.get("kind", "")) == "road" and str(job["id"]).begins_with("%s_mountain_" % st["id"]):
			job["done"] = true

	var g_stops: Array = scan_town._patrol_stops(st, g_stone)
	check(g_stops.has(g_stone) and g_stops.has(Vector2(float(mountain_end[0]), float(mountain_end[1]))), "the day guard walks from the founding stone to the far end of finished Mountain Rd")
	# The warehouse site (Dave 20 Dec 2026): beside a main road, 40 to 160 m from the stone, the nearest first, its lot clear of the roads.
	var w_mids: Array = []
	var w_yaws: Array = []
	scan_town._warehouse_spots(st, scan_town.cfg["works"]["warehouse"], g_stone, w_mids, w_yaws)
	var w_spot: Dictionary = {}
	var w_k: int = 0

	while w_k < w_mids.size():
		w_spot = scan_town._plan_spot(st, "warehouse", w_k)

		if not bool(w_spot.get("taken", false)):
			break

		w_k += 1

	check(not w_mids.is_empty() and w_mids.size() == w_yaws.size() and g_stone.distance_to(w_mids[0]) < 175.0 and int(w_yaws[0]) % 90 == 0, "Pax finds warehouse spots beside the main roads (%d)" % w_mids.size())
	check(not w_spot.is_empty() and not bool(w_spot.get("taken", false)) and not scan_town._lot_on_road(st, w_spot["rect"], 3.0), "a warehouse spot whose lot is clear of the roads (spot %d)" % w_k)
	# The warehouse, part 2: once it stands the keeper sorts the small goods off the yard into the crates, one kind a crate, up to keep_ore;
	# bulk stays outside; the town's stock reads the crates first.
	var works_was: Array = (st.get("works", []) as Array).duplicate()
	wet.stores = {}
	var crate_ids: Array = []

	for c in 6:
		wet.stores[501 + c] = {}
		crate_ids.append(501 + c)

	st["warehouse"] = {"state": "built", "keep": {"234": crate_ids, "235": []}}   # as the layout keeps them (_place_plan keep_bps)
	st["works"] = works_was + ["warehouse"]
	scan_town._deliver(st, {"name": "test", "pack": {"44": 250, "3": 30}})   # 250 copper nails, 30 stone
	var keeper_rec: Dictionary = scan_town._hire_role(st, "keeper")
	keeper_rec["paid_day"] = scan_town._day(clock)
	var clock_was: float = clock
	clock = floor(clock / DAY) * DAY + 10.0 * 3600.0
	keeper_rec["paid_day"] = scan_town._day(clock)
	st.erase("keeper_hour")
	scan_town.cfg["works"]["warehouse"]["keeper_a_hour"] = 100000   # this check: all kinds in one hour
	var nails_before: int = scan_town._yard_count(st, "copper_nails")
	scan_town._keep_warehouse(st)
	var nail_crate: int = int(st.get("crates", {}).get("copper_nails", -1))
	check(nail_crate > 0 and int(wet.stores[nail_crate].get("copper_nails", 0)) == 200 and not st["crates"].has("stone") and scan_town._yard_count(st, "copper_nails") == nails_before, "the keeper puts 200 copper nails in their crate; the rest and the stone stay on the yard (%s)" % str(wet.stores))
	check(nail_crate > 0 and scan_town._yard_take(st, "copper_nails", 30) == 30 and int(wet.stores[nail_crate]["copper_nails"]) == 170, "the town takes from the crate first")
	clock = clock_was
	st["works"] = works_was
	st.erase("warehouse")
	st.erase("crates")
	(st["staff"] as Array).erase(str(keeper_rec["id"]))
	mill_trade.item_offers = {"bronze_mace": [["durgrim", "bronze_mace", 20, 1]]}
	st["funds_copper"] = 1000
	scan_town._arm_guard(st, g1, 0)
	check(str(g1.get("weapon", "")) == "bronze_mace", "no smith-made weapon in store: Tom buys the guard a bronze mace from an outside seller")
	st["works"] = ["blacksmith", "sawmill", "smelter", "kiln", "blacksmithy"]
	check(scan_town._weapon_wanted(st) == "iron_mace", "with the Improved smithy the smith makes iron maces for the guards")
	st["weapon_store"] = ["iron_mace"]
	scan_town._arm_guard(st, g1, 0)
	check(str(g1.get("weapon", "")) == "iron_mace" and (st["weapon_store"] as Array) == ["bronze_mace"], "the guard takes the smith's iron mace; his bronze one goes back to the store")
	st.erase("weapon_store")

	for g in [g1, g2]:
		(st["staff"] as Array).erase(str(g["id"]))
		scan_town.staff.erase(str(g["id"]))

	st["works"] = ["blacksmith", "sawmill", "smelter", "kiln"]
	wet.piles[int(st["yard"]["piles"]["46"])] = 0   # the iron ingots and glass off the yard: later checks need a good the yard lacks (Lane A #2728)
	wet.piles[int(st["yard"]["piles"]["47"])] = 0

	for n in other_builds.size():
		other_builds[n]["state"] = other_states[n]

	wet.site_need = {}
	st.erase("works")

	wet.ground_material = func(_x, z): return "sand" if z < 4900.0 else "loam"
	var piece_a: Vector2 = Vector2(19700.0, 5000.0)
	var piece_b: Vector2 = Vector2(19725.0, 5000.0)
	check(scan_town._in_strip(piece_a, piece_b, Vector2(19710.0, 5060.0)), "a tree 60 m off the road on dry loam is in the strip")
	check(not scan_town._in_strip(piece_a, piece_b, Vector2(19710.0, 4880.0)), "past the sand it is not (the strip ends at sand)")
	check(not scan_town._in_strip(Vector2(19620.0, 5000.0), Vector2(19620.0, 5025.0), Vector2(19560.0, 5010.0)), "past the water it is not")

	# Town buildings from blueprints (Dave 20 Dec 2026: the town hall and the inn first, the pavilion over the founding stone; every building a blueprint).
	var ht: Dictionary = st.duplicate(true)
	ht["town_hall"] = {"state": "site"}
	wet.site_need = {}
	wet.piece_calls = []
	wet.piece_refuse = 1
	scan_town._place_plan(ht, "town_hall")
	var lots: Array = (ht["jobs"] as Array).filter(func(j): return str(j.get("kind", "")) == "lot" and str(j.get("id", "")).contains("town_hall"))   # not the yard smithy's done pad
	check(lots.size() == 1 and wet.piece_calls.is_empty() and (lots[0]["patches"] as Array).size() >= 30 and float(lots[0]["rect"]["half_l"]) > 12.0, "Pax first has the hall's lot cleared and levelled (%d patches)" % ((lots[0]["patches"] as Array).size() if not lots.is_empty() else 0))
	scan_town._place_plan(ht, "town_hall")
	check(wet.piece_calls.is_empty(), "nothing is laid out until the lot is level")
	lots[0]["state"] = "done"
	scan_town._place_plan(ht, "town_hall")
	var hall_mid: Vector2 = Vector2(float(ht["centre"]["hall_site"][0]), float(ht["centre"]["hall_site"][1]))
	check(int(ht["town_hall"]["try"]) == 1 and wet.piece_calls.size() == 1 and is_nan((wet.piece_calls[0][1] as Vector3).y) and int(wet.piece_calls[0][3]) == 3, "the hall's first piece goes on the ground with the plan's lift; refused there, Pax tries the next spot")
	scan_town._place_plan(ht, "town_hall")

	for j in ht["jobs"]:
		if str(j.get("kind", "")) == "lot":
			j["state"] = "done"   # the next spot's lot

	scan_town._place_plan(ht, "town_hall")
	var hall_anchor: Vector3 = wet.piece_calls[1][1]
	check(str(ht["town_hall"]["state"]) == "placing" and absf(Vector2(hall_anchor.x, hall_anchor.z).distance_to(hall_mid) - Vector2(10.0, 9.7).length()) < 6.5, "taken 6 m further back: the rest follow (anchor %s, hall site %s)" % [str(hall_anchor), str(hall_mid)])
	var place_ticks: int = 0

	while str(ht["town_hall"]["state"]) == "placing" and place_ticks < 400:
		scan_town._place_plan(ht, "town_hall")
		place_ticks += 1

	var hall_job: Dictionary = {}

	for j in ht["jobs"]:
		if str(j.get("works", "")) == "town_hall":
			hall_job = j

	check(str(ht["town_hall"]["state"]) == "build" and wet.piece_calls.size() == 643 and (hall_job.get("sites", []) as Array).size() == 641, "all 642 pieces are laid out as sites (%d calls, %d ticks)" % [wet.piece_calls.size(), place_ticks])
	var hall_ys: Array = [float(wet.piece_y[int(hall_job["site"])])]   # structure first, then fittings; each from the ground up (R-NPC-TOWN-BUILD-PARTS)
	var fit_ys: Array = []
	var up_order: bool = true

	for r in hall_job.get("sites", []):
		if preload("res://src/stream/town_fit.gd").fitting_bp(int(wet.piece_calls[int(r[0]) - 5001][0])):   # the site's blueprint (site id 5000 + its crew_place_piece call)
			fit_ys.append(float(wet.piece_y[int(r[0])]))
		else:
			up_order = up_order and fit_ys.is_empty()   # no structure after a fitting
			hall_ys.append(float(wet.piece_y[int(r[0])]))

	for ys in [hall_ys, fit_ys]:
		for n in range(1, ys.size()):
			up_order = up_order and float(ys[n]) >= float(ys[n - 1]) - 0.06

	check(up_order and float(hall_ys[0]) == 30.0 and float(hall_ys.back()) > 40.0 and not fit_ys.is_empty(), "the order builds the structure from the ground up (%.1f m to %.1f m), then its %d fittings from the ground up"
		% [float(hall_ys[0]), float(hall_ys.back()), fit_ys.size()])
	hall_job["state"] = "working"
	var hall_steps: int = 0

	while not scan_town._step_job(ht, hall_job) and hall_steps < 700:
		hall_steps += 1

	check(hall_steps == 641 and (ht["works"] as Array).has("town_hall") and str(ht["town_hall"]["state"]) == "built", "site by site the town hall stands (%d steps)" % hall_steps)
	# A station by a plan building (Lane A #2726: the built state dropped the anchor, so no smelter was ever laid): from the plan's anchor and turn.
	check(ht["town_hall"].has("anchor"), "the built town hall keeps its plan anchor")
	# The kiln stands by the blacksmith on the centre's works ring, on the ground (root-cause plan R4, Dave 30 Dec 2026).
	var smith_was: Variant = ht.get("blacksmith", null)
	ht["blacksmith"] = (ht["town_hall"] as Dictionary).duplicate(true)
	ht["kiln"] = {"state": "site"}
	var jobs_before: int = (ht["jobs"] as Array).size()
	scan_town._place_beside(ht, "kiln")
	var hb: Vector3 = Vector3(float(ht["blacksmith"]["anchor"][0]), float(ht["blacksmith"]["anchor"][1]), float(ht["blacksmith"]["anchor"][2]))
	var kiln_call: Array = wet.piece_calls.back()
	var kiln_want: Vector3 = hb + Vector3(0.0, 0.0, -6.0).rotated(Vector3.UP, deg_to_rad(float(ht["blacksmith"]["yaw"])))
	var kiln_at: Vector3 = kiln_call[1]
	check(str(ht["kiln"]["state"]) == "build" and int(kiln_call[0]) == 150 and Vector2(kiln_at.x, kiln_at.z).distance_to(Vector2(kiln_want.x, kiln_want.z)) < 0.01 and is_nan(kiln_at.y) and (ht["jobs"] as Array).size() == jobs_before + 1, "Pax lays the kiln at the blacksmith's free spot, on the ground")
	ht["blacksmith"].erase("anchor")
	ht["kiln"] = {"state": "site"}
	scan_town._place_beside(ht, "kiln")
	check(str(ht["kiln"]["state"]) == "build" and ht["blacksmith"].has("anchor"), "a works saved without the anchor finds it from its home")
	(ht["jobs"] as Array).resize(jobs_before)

	if smith_was == null:
		ht.erase("blacksmith")
	else:
		ht["blacksmith"] = smith_was
	ht.erase("kiln")
	# A site that needs a good sold out for now (iron ingots: the smith test left copper ingots on the yard) waits; the next site goes on only if
	# it is no higher than layer_m over it (Lane A #2724: sites sent to the back let roofs go in before the walls under them). Sticks are gathered by hand.
	mill_trade.stocked = ["iron_ingot", "copper_ingot"]
	var stuck: Dictionary = {"id": "stuck_build", "kind": "build", "works": "inn", "name": "the inn", "state": "working", "site": 1, "y": 0.0, "sites": [[2, 0.0, 0.0, 0.0], [3, 0.0, 0.0, 5.0]], "at": [0.0, 0.0], "stock": {}, "spare": {}, "prio": 435, "after": [], "workers": []}
	wet.site_need = {"iron_ingot": 1}
	scan_town._step_job(ht, stuck)
	check(int(stuck["site"]) == 2 and int(stuck["waiting"][0][0]) == 1 and not stuck.has("blocked_day"), "iron ingots sold out: site 1 waits, site 2 at the same height goes on")
	scan_town._step_job(ht, stuck)
	check(int(stuck.get("blocked_day", -1)) >= 0 and int(stuck["site"]) == 1 and int(stuck["sites"][0][0]) == 2 and int(stuck["sites"][1][0]) == 3, "site 3 is 5 m higher: it waits for those under it; the order waits for Tom's next buy, the lowest first")
	stuck.erase("blocked_day")
	# A good on no shelf list that the town cannot make (a metal window) never blocks the building: the site is left out and the next goes on.
	var gap_job: Dictionary = {"id": "gap_build", "kind": "build", "works": "inn", "name": "the inn", "state": "working", "site": 1, "y": 0.0, "sites": [[2, 0.0, 0.0, 0.0], [3, 0.0, 0.0, 5.0]], "at": [0.0, 0.0], "stock": {}, "spare": {}, "prio": 435, "after": [], "workers": []}
	wet.site_need = {"metal_window": 1}
	scan_town._step_job(ht, gap_job)
	scan_town._step_job(ht, gap_job)
	check(int(gap_job["site"]) == 2 and str(gap_job["left_out"][0][4]) == "metal_window" and not gap_job.has("blocked_day"), "no metal window anywhere: site 1 is left out and site 2 goes on")
	# A kept world stalled like live 16460 (hall 217/642 since day 131): the Improved smithy stands, the hall's window site has waited days for a
	# metal window whose glass has no source. With the fix the window site is left out and the next site goes on (town_fit.gd inputs_ok).
	var hall_works_was: Array = (ht.get("works", []) as Array).duplicate()
	ht["works"] = hall_works_was + ["blacksmith", "blacksmithy"]
	var hall_stuck: Dictionary = {"id": "hall_stuck", "kind": "build", "works": "town_hall", "name": "the town hall", "state": "working", "site": 1, "y": 0.0, "sites": [[2, 0.0, 0.0, 0.0], [3, 0.0, 0.0, 0.5]],
		"waiting": [], "at": [0.0, 0.0], "stock": {}, "spare": {}, "prio": 430, "after": [], "workers": [], "blocked_day": scan_town._day(scan_town._now()) - 20}
	wet.site_need = {"metal_window": 1}
	scan_town._step_job(ht, hall_stuck)
	scan_town._step_job(ht, hall_stuck)
	check(int(hall_stuck["site"]) == 2 and str(hall_stuck.get("left_out", [[0, 0, 0, 0, ""]])[0][4]) == "metal_window" and int(hall_stuck.get("blocked_day", -1)) < scan_town._day(scan_town._now()),   # the old day does not block
		"a kept hall stalled on a metal window (smith stands, no glass anywhere): the window site is left out and the next site goes on (%s)" % str(hall_stuck))
	ht["works"] = hall_works_was
	check(scan_town._no_source(ht, [["bronze_ingot", 4]]) == "tin_ingot" and scan_town._no_source(ht, [["horn_pane", 1]]) == "horn_pane", "bronze ingots are made from copper and tin ingots (part_recipes): no tin on a shelf list, no bronze")
	mill_trade.stocked = ["iron_ingot", "copper_ingot", "tin_ingot"]
	check(scan_town._no_source(ht, [["bronze_ingot", 4], ["stick", 3]]) == "", "with tin on a shelf list the bronze has a source")
	ht.erase("camp_piles")
	check(scan_town._build_take(ht, stuck, "stick", 5) == 0 and str(stuck.get("fetch", "")) == "stick", "no sticks by the fire: none from nothing; a worker goes for them (Dave 23 Dec 2026)")
	stuck.erase("fetch")
	stuck["none_days"] = {"stick": scan_town._day(scan_town._now())}
	check(scan_town._build_take(ht, stuck, "stick", 5) == 0 and not stuck.has("fetch"), "none in reach today: nobody is sent for sticks again today (no endless loop)")
	stuck.erase("none_days")
	wet.site_need = {"stick": 5}
	ht["camp_piles"] = {"stick": 951}
	wet.piles[951] = 5
	scan_town._step_job(ht, stuck)
	check(int(wet.site_need["stick"]) == 0 and int(wet.piles[951]) == 0, "the 5 sticks the workers gathered come off their pile by the fire")
	town_twine_test(scan_town, ht, stuck)
	wet.site_need = {}

	# One wagon (Dave 20 Dec 2026): with 3 days of hauling backed up at the digs the miners build; below a day they mine again.
	ht["haul_day_kg"] = 1000.0
	(ht["works"] as Array).append("wagon")   # the wagon runs (the earlier tests took the works list away)
	(ht["jobs"] as Array).append({"id": "inn_test_build", "kind": "build", "works": "inn", "state": "open", "prio": 435, "after": [], "workers": [], "site": 5001, "at": [0.0, 0.0], "stock": {}, "spare": {}})

	ht["drops"] = [{"id": 1, "area": 1, "held": {"3": 1600}}]   # 3,200 kg of stone at a drop-off site: 3.2 days
	scan_town.cfg["roads_first"] = []   # the wagon switch, not the road rule (the switch counts only a build that can go on now)
	scan_town._miners_switch(ht)
	ht["id"] = "ht_test"   # its own town for take_order (town_of)
	var digger: Dictionary = {"id": "m9", "town": ht["id"], "role": "miner", "tools": [{"id": "stone_pickaxe", "class": "pick", "uses": 99}, {"id": "stone_hammer", "class": "hammer", "uses": 99}]}
	scan_town.towns.append(ht)
	var digger_order: Dictionary = scan_town.take_order(digger)
	check(bool(ht.get("miners_build", false)) and str(digger_order.get("kind", "")) == "build", "3.2 days of hauling at the digs: the miners build (%s)" % str(digger_order.get("id", "")))
	ht["drops"][0]["held"] = {"3": 700}
	scan_town._miners_switch(ht)
	check(bool(ht.get("miners_build", false)), "1.4 days: they keep building until the piles drop")
	ht["drops"][0]["held"] = {"3": 400}
	scan_town._miners_switch(ht)
	check(not bool(ht.get("miners_build", false)), "under a day: they mine again")
	var held_builds: Array = (ht["jobs"] as Array).filter(func(j): return str(j.get("kind", "")) == "build")
	for j in held_builds:
		j["blocked_day_was"] = j.get("blocked_day", -1)
		j["blocked_day"] = scan_town._day(scan_town._now())

	ht["drops"][0]["held"] = {"3": 3200}
	scan_town._miners_switch(ht)
	check(not bool(ht.get("miners_build", false)), "6.4 days at the digs but every build is blocked for the day: the miners keep mining (live 16460: the stalled hall held them 20 days)")
	for j in held_builds:
		j["blocked_day"] = j["blocked_day_was"]
		j.erase("blocked_day_was")

	scan_town.cfg["roads_first"] = roads_first
	scan_town._miners_switch(ht)
	check(not bool(ht.get("miners_build", false)), "6.4 days at the digs but every build waits for the main roads: the miners keep mining")

	scan_town.towns.erase(ht)
	var pav: Dictionary = scan_town._plan_spot(ht, "pavilion", 0)
	var stone_at: Vector2 = Vector2(float(ht["centre"]["stone"][0]), float(ht["centre"]["stone"][1]))
	check(not pav.is_empty() and absf((pav["anchor"] as Vector2).distance_to(stone_at) - 2.309) < 0.01, "the pavilion's hexagon middle stands on the founding stone")
	check(scan_town._plan_pieces(str(scan_town.cfg["works"]["smithy_shop"]["plan"])).size() == 216 and scan_town._plan_pieces(str(scan_town.cfg["works"]["inn"]["plan"])).size() == 661, "the smithy is the Blacksmith shop plan (216 pieces); the inn plan has 661")
	var inn_spot: Dictionary = scan_town._plan_spot(ht, "inn", 0)
	check(inn_spot.is_empty() or (inn_spot["anchor"] as Vector2).distance_to(stone_at) > float(ht["centre"]["half_m"]), "the inn goes beside the centre, off the square")
	# Lots never overlap (Lane A #2724: the smith's lot lay over the hall's, levelled 0.55 m apart); the pavilion's lot on the stone is free.
	var lot_t: Dictionary = {"id": "lt", "jobs": [{"id": "lt_town_hall_lot0", "kind": "lot", "rect": {"x": 0.0, "z": 0.0, "dir": 0.0, "half_l": 14.0, "half_w": 12.0}},
		{"id": "lt_pavilion_lot0", "kind": "lot", "rect": {"x": 40.0, "z": 0.0, "dir": 0.0, "half_l": 6.0, "half_w": 6.0}}]}
	check(scan_town._lot_taken(lot_t, "blacksmith", {"x": 20.0, "z": 10.0, "dir": PI * 0.5, "half_l": 8.0, "half_w": 6.0}), "a lot that meets the hall's lot is taken")
	check(not scan_town._lot_taken(lot_t, "blacksmith", {"x": 0.0, "z": 30.0, "dir": 0.0, "half_l": 8.0, "half_w": 6.0}), "a lot well clear of the hall's is free")
	check(not scan_town._lot_taken(lot_t, "town_hall", {"x": 1.0, "z": 0.0, "dir": 0.0, "half_l": 14.0, "half_w": 12.0}) and not scan_town._lot_taken(lot_t, "blacksmith", {"x": 40.0, "z": 0.0, "dir": 0.0, "half_l": 6.0, "half_w": 6.0}), "a building's own lot and the pavilion's never count")

	# The scan in parts (8 steps a tick here: the clock is looked at inside a heading): the same places as the whole scan, and the centre only once it is done.
	scan_town.cfg["scan"]["ms_per_tick"] = 0.0
	var part_t: Dictionary = scan_town.towns[0].duplicate(true)
	part_t.erase("places")
	var parts: int = 1

	while not scan_town._scan_some(part_t):
		parts += 1

	check(parts > 32 and part_t["places"] == places and not part_t.has("scan_run"), "the scan in %d parts finds the same places" % parts)

	_test_startup()
	_test_routines()
	_test_gather()
	_test_week()
	_test_inn()
	_test_evening()
	_test_plan_gate()
	_test_forage()
	_test_forage_day1()
	_test_quota()
	_test_ledger_pages()
	_test_town_list()
	_test_smithy_day2()
	_test_trade_quarter()
	_test_trades()
	_test_bake()
	_test_growth()
	_test_houses()
	_test_keeper_sale()
	_test_staff_growth()
	_test_temple()
	_test_board()
	_test_board_crews()
	_test_temple_gate()
	_test_reset()
	_test_walk_round()
	_test_veins()
	_test_shaft()
	_test_pit()
	_test_dev_mine_next()
	_test_front_camp()
	_test_fisher()
	_test_hunt()
	_test_hunt_pits()
	_test_hunt_scout()
	_test_butcher()
	_test_inn_rows()
	_test_tool_care()
	_test_knock_out()
	_test_inn_restock()
	_test_tanner()
	_test_start_funds()
	_test_raids()
	_test_mine_hand_tool()
	_test_road_rules()
	_test_rock_seek()
	_test_live_repair()
	_test_live_repair_lake()
	_test_road_order()
	_test_bridge_crossing()
	_test_dig_pit()
	_test_land_pay_in()
	_test_road_debris()
	_test_lot_off_road()
	_test_lot_pad()
	_test_road_lot_repair()
	_test_build_crews()
	_test_harvest_orders_later()
	print("test_town: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)


# Standing trees for the lot's feather patches (TownLots.under_tree): any tree listed is within reach.
class TreeItems extends FakeItems:
	var trees: Array = []

	func _standing_trees(_pos: Vector3, _r: float) -> Array:
		return trees


# Placed pieces near a lot (ServerItems.crew_piece_boxes, PlacementRules._box rows) and the ground's top as edited (_ground_top).
class PieceItems extends FakeItems:
	var boxes: Array = []
	var top: Callable

	func crew_piece_boxes(_pos: Vector3, _r: float) -> Array:
		return boxes

	func _ground_top(x: float, z: float) -> float:
		return float(top.call(x, z)) if top.is_valid() else NAN


# Pax's rock survey (R-NPC-TOWN-NEAREST-ROCK, Dave 28 Dec 2026): rings out from the camp for the nearest real pile of boulders a dry
# straight line reaches (town_rock_seek.gd); a town in the live repair keeps the 25 Dec rings round the mountains. A probe whose ground
# is not laid out waits.
class RockItems extends FakeItems:
	var rocks: Array = []   # [pos, boulders round it]
	var waits: int = 2
	var probes: int = 0

	func crew_rock_field(at: Vector3, reach: float, _cluster_m: float, min_n: int, _from: Vector3, _min_rocks: int = 3) -> Dictionary:
		if waits > 0:
			waits -= 1
			return {"wait": true}

		probes += 1
		var all: Array = []

		for r in rocks:
			var p: Vector3 = r[0]

			if int(r[1]) >= min_n and Vector2(at.x - p.x, at.z - p.z).length() <= reach:
				all.append([p, int(r[1])])

		if all.is_empty():
			return {}

		all.sort_custom(func(x, y): return (x[0] as Vector3).distance_to(_from) < (y[0] as Vector3).distance_to(_from))
		return {"pos": all[0][0], "n": int(all[0][1]), "all": all}


func _rock_run(town, t: Dictionary) -> int:
	var ticks: int = 0

	while not town._rock_seek(t) and ticks < 5000:
		ticks += 1

	return ticks


# Dave 28 Dec 2026 (replaces his 25 Dec rings round the mountains for a new survey): "find the nearest Boulderfield to the camp"; a straight
# line from the camp that stays between the rivers, so no bridge (TownRockSeek). "a real pile of boulders" (25 Dec) still holds.
func _test_rock_seek() -> void:
	var made: Array = _make()
	var town = made[0]
	var ri: RockItems = RockItems.new()
	ri.rocks = [[Vector3(0.0, 10.0, 100.0), 1], [Vector3(0.0, 10.0, 200.0), 12], [Vector3(0.0, 10.0, 650.0), 4], [Vector3(0.0, 10.0, 820.0), 12]]
	town.items = ri
	town.water_depth = func(p: Vector3): return 2.0 if p.x < -150.0 else 0.0   # water west of x = -150: no probes there
	check(int(town.cfg["quarry"]["field_min"]) >= 10, "a rock field is a real pile: %d boulders or more" % int(town.cfg["quarry"]["field_min"]))
	var t: Dictionary = {"id": "rk", "name": "Rock Town", "x": 0.0, "z": 0.0, "jobs": [], "log": [], "staff": [], "places": {"mountain": [0.0, 600.0, 600.0]}, "roads_todo": ["mountain"]}
	var ticks: int = _rock_run(town, t)
	var rock: Array = t["places"].get("rock", [])
	check(rock.size() == 3 and absf(float(rock[1]) - 200.0) < 0.1 and bool(t.get("rock_done", false)) and bool(t.get("rock_v2", false)) and bool(t.get("rock_near", false)),
		"Pax passes the lone boulder and finds the nearest pile, 200 m from the camp, not the pile near the mountains (%s, %d ticks)" % [str(rock), ticks])
	check(ri.probes > 6 and ri.waits == 0, "probes ring by ring after the ground was laid out (%d probes)" % ri.probes)
	ri.rocks = [[Vector3(0.0, 10.0, 200.0), 12], [Vector3(420.0, 10.0, 0.0), 12]]
	town.water_depth = func(p: Vector3): return 2.0 if p.x < -150.0 or (p.z > 100.0 and p.z < 120.0) else 0.0   # a river 100 m north of the camp
	var t2: Dictionary = {"id": "rk2", "name": "River Town", "x": 0.0, "z": 0.0, "jobs": [], "log": [], "staff": [], "places": {"mountain": [0.0, 600.0, 600.0]}}
	ticks = _rock_run(town, t2)
	check(absf(float(t2["places"].get("rock", [0.0, 0.0])[0]) - 420.0) < 0.1 and bool(t2.get("rock_near", false)),
		"the pile across the river needs a bridge: Pax takes the nearest pile a straight dry line reaches, 420 m east (%s)" % str(t2["places"].get("rock", [])))
	ri.rocks = [[Vector3(0.0, 10.0, 200.0), 12]]
	var t4: Dictionary = {"id": "rk4", "name": "Far Town", "x": 0.0, "z": 0.0, "jobs": [], "log": [], "staff": [], "places": {}}
	ticks = _rock_run(town, t4)
	check(not t4["places"].has("rock") and t4.has("rock_none") and str(t4["log"].back()).contains("no rock road yet"),
		"no pile a dry line reaches and no high ground: no rock road yet, never a pile over the water (coordinator 28 Dec 2026) (%d ticks)" % ticks)
	var t4w: Dictionary = {"id": "rk4w", "name": "Wet Town", "x": 0.0, "z": 0.0, "jobs": [], "log": [], "staff": [], "places": {"mountain": [0.0, 600.0, 600.0]}}
	_rock_run(town, t4w)
	check(not t4w["places"].has("rock") and t4w.has("rock_none") and str(t4w["log"].back()).contains("water lies between"),
		"the river between the camp and the high ground too: no rock road yet, and the log says why (%s)" % str(t4w["log"].back()))
	var t4d: Dictionary = {"id": "rk4d", "name": "Dry Town", "x": 0.0, "z": 0.0, "jobs": [], "log": [], "staff": [], "places": {"mountain": [600.0, 0.0, 600.0]}}
	_rock_run(town, t4d)
	check(not t4d["places"].has("rock") and not t4d.has("rock_none") and str(t4d["log"].back()).contains("Mountain Rd goes there"),
		"no dry pile but a dry line to the high ground: Mountain Rd goes there (%s)" % str(t4d["log"].back()))
	ri.rocks = [[Vector3(0.0, 10.0, -1200.0), 12]]
	var t4f: Dictionary = {"id": "rk4f", "name": "Far Pile Town", "x": 0.0, "z": 0.0, "jobs": [], "log": [], "staff": [], "places": {"mountain": [0.0, 1000.0, 1000.0]}}
	ticks = _rock_run(town, t4f)
	check(absf(float(t4f["places"].get("rock", [0.0, 0.0])[1]) + 1200.0) < 0.1 and t4f.has("rock_near"),
		"no 1000 m cap: with high ground 1000 m out Pax looks to 1400 m and finds the dry pile 1200 m south (Lane A 7873c876) (%d ticks)" % ticks)
	ri.rocks = [[Vector3(140.0, 10.0, 0.0), 12], [Vector3(0.0, 10.0, 500.0), 12]]
	town.water_depth = func(p: Vector3): return 2.0 if p.x > 150.0 and p.x < 170.0 else 0.0   # a river just past the pile: the probe that finds it is in the water
	var t5: Dictionary = {"id": "rk5", "name": "Bank Town", "x": 0.0, "z": 0.0, "jobs": [], "log": [], "staff": [], "places": {}}
	ticks = _rock_run(town, t5)
	check(absf(float(t5["places"].get("rock", [0.0, 0.0])[0]) - 140.0) < 0.1, "a pile on the camp side of a river is found from a probe in the water (review) (%s)" % str(t5["places"].get("rock", [])))
	# Lane A e65ee48e (d0 at x3: 3 probes a real frame): with plan_every_ms set, one probe each plan_every_ms of real time.
	var tg: Dictionary = {"id": "rkg", "name": "Gap Town", "x": 0.0, "z": 0.0, "jobs": [], "log": [], "staff": [], "places": {}}
	ri.waits = 0
	town.plan_every_ms = 60000
	town._rock_seek(tg)
	var k_first: int = int(tg.get("rock_run", {}).get("k", -1))
	town._rock_seek(tg)
	check(k_first == 1 and int(tg.get("rock_run", {}).get("k", -1)) == 1, "a second probe in the same real minute waits (k %d then %d)" % [k_first, int(tg.get("rock_run", {}).get("k", -1))])
	town.plan_every_ms = 0
	preload("res://src/stream/town_rock_seek.gd")._next_ms = 0
	# Coordinator 28 Dec 2026: a probe that sees a wet-line pile and a dry-line pile behind it keeps the dry one; one pile's boulders are one try.
	var seek = preload("res://src/stream/town_rock_seek.gd")
	town.water_depth = func(p: Vector3): return 2.0 if p.z > 40.0 and p.z < 60.0 and p.x < 20.0 else 0.0   # a pond north of the camp
	var qc: Dictionary = town.cfg["quarry"]
	check(float(qc.get("field_m", 0.0)) >= sqrt(2.0) * float(qc["ring_m"]) / 2.0, "a probe's reach covers the spot between four probes (field_m %s)" % str(qc.get("field_m")))
	var run: Dictionary = {}
	seek._pick(town, run, Vector2.ZERO, [[Vector3(0.0, 10.0, 100.0), 12], [Vector3(5.0, 10.0, 104.0), 12], [Vector3(50.0, 10.0, 95.0), 14]], qc)
	check(run.has("best") and absf(float(run["best"][0]) - 50.0) < 0.1 and int(run.get("n", 0)) == 14,
		"the nearest pile lies past the pond: Pax takes the dry pile the same probe saw (%s)" % str(run))
	var run2: Dictionary = {"best": [0.0, 30.0, 30.0]}
	seek._pick(town, run2, Vector2.ZERO, [[Vector3(50.0, 10.0, 95.0), 14]], qc)
	check(absf(float(run2["best"][2]) - 30.0) < 0.1, "a farther pile never beats the best one so far")
	var wet_piles: Array = []   # 10 piles 20 m apart, each line through the pond
	for k in 10:
		wet_piles.append([Vector3(0.0, 10.0, 100.0 + 20.0 * k), 12])
	var run3: Dictionary = {}
	seek._pick(town, run3, Vector2.ZERO, wet_piles + [[Vector3(200.0, 10.0, 400.0), 12]], qc)
	check(not run3.has("best") and int(qc.get("pile_tries", 0)) < 10, "at most pile_tries lines a probe (%d)" % int(qc.get("pile_tries", 0)))
	# Review: a pile within roads.same_way_deg of River Rd still gets its own Mountain Rd (TownRockSeek.own_road), straight to the pile, named Mountain Rd.
	town.water_depth = func(_p: Vector3): return 0.0
	var t6: Dictionary = {"id": "rk6", "name": "Near Town", "x": 0.0, "z": 0.0, "radius_m": 200.0, "centre": {"half_m": 20.0}, "jobs": [], "log": [], "staff": [], "rock_near": true,
		"places": {"mountain": [0.0, 600.0, 600.0], "rock": [300.0, 60.0, 306.0]},
		"roads": [{"name": "River Rd", "to": "fresh", "heading": 0.0, "points": [[20.0, 0.0], [45.0, 0.0], [70.0, 0.0], [95.0, 0.0]]}]}
	check(town._plan_road(t6, "mountain") and t6["roads"].size() == 2, "Mountain Rd is planned although River Rd lies the same way (%s)" % str(t6["log"]))
	var mr: Dictionary = t6["roads"].back()
	var mend: Array = (mr.get("points", [[0.0, 0.0]]) as Array).back()
	check(str(mr.get("name", "")) == "Mountain Rd" and Vector2(float(mend[0]), float(mend[1])).distance_to(Vector2(300.0, 60.0)) < 30.0,
		"it goes to the nearest pile, not the mountains, and keeps the name Mountain Rd (%s ends %s)" % [str(mr.get("name", "")), str(mend)])
	town.water_depth = func(p: Vector3): return 2.0 if p.x < -150.0 else 0.0
	ri.rocks = [[Vector3(0.0, 10.0, 100.0), 1], [Vector3(0.0, 10.0, 340.0), 12]]
	var t3: Dictionary = {"id": "rk3", "name": "Flat Town", "x": 0.0, "z": 0.0, "jobs": [], "log": [], "staff": [], "places": {}}
	ticks = _rock_run(town, t3)
	check(absf(float(t3["places"].get("rock", [0.0, 0.0])[1]) - 340.0) < 0.1, "no high ground: Pax rings out from the flag and finds the pile 340 m out (%d ticks)" % ticks)
	t3["roads"] = [{"name": "Quarry Rd", "to": "mountain", "heading": Vector2(0.0, 340.0).angle(), "points": []}]
	check(str(town._mountain_road(t3).get("name", "")) == "Quarry Rd" and str(town.cfg["roads"]["names"].get("quarry", "")) == "Quarry Rd", "no high ground: the rock road is Quarry Rd and the miners' road")


# TOWN_PLAN_REVIEW.md problem 12 and Dave 25 Dec 2026 (one road): once, a saved town's wages owed go onto the accounts; its old Quarry Rd
# comes off the plan; its short Mountain Rd goes on to the mountains; Pax finds the pile of boulders near the mountains and Quarry Rd is a
# branch off Mountain Rd to it, mined first.
func _test_live_repair() -> void:
	var made: Array = _make()
	var town = made[0]
	town.cfg["pay"]["account"] = true
	var ri: RockItems = RockItems.new()
	ri.rocks = [[Vector3(0.0, 10.0, 820.0), 12]]
	ri.waits = 0
	town.items = ri
	town.water_depth = func(_p: Vector3): return 0.0
	town.staff["lr_w"] = {"id": "lr_w", "town": "lr", "role": "worker", "name": "Ula", "owed_copper": 120, "tools": []}
	var t: Dictionary = {"id": "lr", "name": "Live Town", "x": 0.0, "z": 0.0, "radius_m": 200.0, "centre": {"half_m": 20.0}, "jobs": [], "log": [], "staff": ["lr_w"],
		"places": {"mountain": [0.0, 600.0, 600.0], "rock": [0.0, 100.0, 100.0]}, "rock_done": true,
		"roads": [{"name": "Mountain Rd", "to": "mountain", "heading": Vector2(0.0, 100.0).angle(), "points": [[0.0, 20.0], [0.0, 45.0], [0.0, 70.0], [0.0, 95.0]], "cross_tried": true},
			{"name": "Quarry Rd", "to": "quarry", "heading": 0.0, "points": [[20.0, 0.0], [45.0, 0.0]]}]}
	t["mining"] = true
	t["jobs"].append({"id": "lr_mine1", "kind": "mine", "name": "Mountain Rd mining 1", "state": "open", "prio": 700, "fallback": true, "workers": [], "after": [], "a": [0.0, 20.0], "b": [0.0, 45.0]})
	t["jobs"].append({"id": "lr_quarry_1", "kind": "road", "name": "Quarry Rd section 1", "state": "done", "prio": 200, "workers": [], "after": [], "a": [20.0, 0.0], "b": [45.0, 0.0]})
	t["jobs"].append({"id": "lr_quarry_1_haul", "kind": "haul", "name": "Quarry Rd logs", "state": "open", "prio": 200, "workers": [], "after": ["lr_quarry_1"]})
	t["jobs"].append({"id": "lr_quarrymine1", "kind": "mine", "name": "Quarry Rd mining 1", "state": "open", "prio": 600, "workers": [], "after": [], "a": [20.0, 0.0], "b": [45.0, 0.0]})
	var mine_cfg: Dictionary = town.cfg.get("mining", {}).duplicate()
	town.cfg["mining"] = mine_cfg.duplicate()
	town.cfg["mining"]["area_pieces"] = 0   # no drop sites in this check
	town._repair_live(t)
	var rec: Dictionary = town.staff["lr_w"]
	var left: Array = (t["jobs"] as Array).map(func(j): return str(j["id"]))
	check(int(rec.get("account_copper", 0)) == 120 and not rec.has("owed_copper") and t.has("repair_v1") and t.has("repair_v2") and bool(t.get("rock_fix", false)),
		"the repair: 120 copper owed goes onto the account; Pax starts the rock survey again (%s)" % str(rec))
	check(left == ["lr_mine1"] and int(t["jobs"][0]["prio"]) == 600 and not t["jobs"][0].has("fallback") and t["roads"].size() == 1 and not t["places"].has("rock"),
		"the old Quarry Rd comes off the plan (roads, hauls, mine orders); the old mine order loses its wait (%s)" % str(left))
	var ticks: int = 0

	while t.has("rock_fix") and ticks < 5000:
		if town._rock_seek(t):
			town._quarry_fix(t)

		ticks += 1

	var mtn: Dictionary = t["roads"][0]
	var quarry: Dictionary = {}

	for r in t["roads"]:
		if str(r["to"]) == "quarry":
			quarry = r

	var mp: Array = mtn["points"]
	var pts: Array = quarry.get("points", [])
	var ids: Array = (t["jobs"] as Array).filter(func(j): return str(j["kind"]) == "road").map(func(j): return str(j["id"]))
	check(Vector2(float(mp.back()[0]), float(mp.back()[1])).distance_to(Vector2(0.0, 600.0)) < 1.0 and ids.has("lr_mountain_4"), "Mountain Rd goes on to the mountains (%s)" % str(mp))
	check(not pts.is_empty() and str(quarry["name"]) == "Quarry Rd" and Vector2(float(pts.back()[0]), float(pts.back()[1])).distance_to(Vector2(0.0, 820.0)) < 1.0
		and Vector2(float(pts[0][0]), float(pts[0][1])).distance_to(Vector2(0.0, 600.0)) < 1.0 and ids.has("lr_quarry_1") and t["roads"].size() == 2,
		"Quarry Rd is a branch off Mountain Rd at the mountains to the pile (%s)" % str(pts))
	check(str(town._mountain_road(t).get("name", "")) == "Quarry Rd" and town._road_rank("quarry") == town._road_rank("mountain"), "Quarry Rd is the miners' road and takes the rock road's rank")
	var old_prio: int = -1
	var quarry_prio: int = 100000

	for jb in t["jobs"]:
		if str(jb["kind"]) == "mine":
			if str(jb["id"]) == "lr_mine1":
				old_prio = int(jb["prio"])
			else:
				quarry_prio = mini(quarry_prio, int(jb["prio"]))

	check(old_prio == 700 and quarry_prio < old_prio, "Quarry Rd's mining comes first; the old Mountain Rd mine order waits behind it (%d, %d)" % [quarry_prio, old_prio])
	var n_jobs: int = (t["jobs"] as Array).size()
	rec["owed_copper"] = 50
	town._repair_live(t)
	check((t["jobs"] as Array).size() == n_jobs and int(rec.get("owed_copper", 0)) == 50 and not t.has("rock_fix"), "the repair runs once")
	town.staff.erase("lr_w")
	town.cfg["mining"] = mine_cfg


# Live repair 3 (live 15950, 25 Dec 2026): Mountain Rd stopped at a lake shore short of the mountains, and the Quarry Rd branch from its end got
# one point and 0 pieces. A lake 40 m across (too wide to bridge) and 1200 m long: the shipped way-round ellipse (detour_x 2) finds no way;
# the far one (far_detour_x 4) goes round. Once, the one-point road comes off, Mountain Rd goes on round the lake to the mountains, and the
# boulder branch leaves it; a road with no piece is never planned.
func _test_live_repair_lake() -> void:
	var made: Array = _make()
	var town = made[0]
	var ri: RockItems = RockItems.new()
	ri.rocks = []
	ri.waits = 0
	town.items = ri
	town.water_depth = func(p: Vector3): return 3.0 if p.z >= 110.0 and p.z <= 150.0 and absf(p.x) <= 600.0 else 0.0
	town.cfg["roads"]["far_detour_x"] = 4.0
	town.cfg["roads"]["far_detour_cells"] = 12000
	var near: Array = town._route(Vector2(0.0, 95.0), Vector2(0.0, 600.0), false, true)
	var far: Array = town._route(Vector2(0.0, 95.0), Vector2(0.0, 600.0), false, true, true)
	check(far.size() > 2 and (far.back() as Vector2).distance_to(Vector2(0.0, 600.0)) < 1.0 and town._route_cross.is_empty(),
		"from the lake shore the far way round goes round to the mountains, no bridge (%d points; the shipped one by the bank walk: %d points)" % [far.size(), near.size()])
	var t: Dictionary = {"id": "lk", "name": "Lake Town", "x": 0.0, "z": 0.0, "radius_m": 200.0, "centre": {"half_m": 20.0}, "jobs": [], "log": [], "staff": [],
		"places": {"mountain": [0.0, 600.0, 600.0], "rock": [150.0, 650.0, 667.0]}, "rock_done": true, "rock_v2": true, "repair_v1": 1, "repair_v2": 1,
		"roads": [{"name": "Mountain Rd", "to": "mountain", "heading": Vector2(0.0, 100.0).angle(), "points": [[0.0, 20.0], [0.0, 45.0], [0.0, 70.0], [0.0, 95.0]], "cross_tried": true},
			{"name": "Quarry Rd", "to": "quarry", "heading": 0.0, "points": [[0.0, 95.0]]}]}
	town._repair_live(t)
	check(t.has("repair_v3") and bool(t.get("rock_fix", false)) and t["roads"].size() == 1, "repair 3: the one-point Quarry Rd comes off; Pax goes out again (%s)" % str(t["roads"].map(func(r): return r["name"])))
	# Review of #3102: the way on runs past roads.plan_ms: Pax surveys it, and Quarry Rd waits for the extended Mountain Rd (not its old end).
	town.cfg["roads"]["plan_ms"] = -1
	town.cfg["roads"]["survey_ms"] = 5

	if town._rock_seek(t):
		town._quarry_fix(t)

	check(t.has("rock_fix") and t["roads"].size() == 1 and t["roads"][0].has("extend_any") and TownRouteScript.surveys.has("lk_ext_mountain"),
		"a way on past its time: Pax surveys it; no Quarry Rd yet, the repair goes on next tick (%s)" % str(t["roads"].map(func(r): return r["name"])))
	town.cfg["roads"]["plan_ms"] = 1000000
	town.cfg["roads"]["survey_ms"] = 1000
	var ticks: int = 0

	while t.has("rock_fix") and ticks < 50:
		TownRouteScript.survey_tick(town)

		if town._rock_seek(t):
			town._quarry_fix(t)

		ticks += 1

	var mp: Array = t["roads"][0]["points"]
	var quarry: Dictionary = {}

	for r in t["roads"]:
		if str(r["to"]) == "quarry":
			quarry = r

	var qp: Array = quarry.get("points", [])
	check(Vector2(float(mp.back()[0]), float(mp.back()[1])).distance_to(Vector2(0.0, 600.0)) < 1.0 and mp.size() > 6, "Mountain Rd goes on round the lake to the mountains (%d points)" % mp.size())
	check(qp.size() >= 2 and Vector2(float(qp.back()[0]), float(qp.back()[1])).distance_to(Vector2(150.0, 650.0)) < 1.0, "the boulder branch leaves Mountain Rd to the pile (%s)" % str(qp))
	var n_jobs: int = (t["jobs"] as Array).size()
	town._repair_live(t)
	check((t["jobs"] as Array).size() == n_jobs and not t.has("rock_fix"), "repair 3 runs once")
	# Review #3102: a town that already has a real Quarry Rd never gets a second one; mining planned on no piece starts again.
	var t2: Dictionary = {"id": "lq", "name": "Branch Town", "x": 0.0, "z": 0.0, "radius_m": 200.0, "centre": {"half_m": 20.0}, "jobs": [], "log": [], "staff": [],
		"places": {"mountain": [0.0, 600.0, 600.0], "rock": [150.0, 650.0, 667.0]}, "rock_done": true, "rock_v2": true, "repair_v1": 1, "repair_v2": 1, "mining": true, "mining_end": true,
		"roads": [{"name": "Mountain Rd", "to": "mountain", "heading": Vector2(0.0, 100.0).angle(), "points": [[0.0, 20.0], [0.0, 45.0], [0.0, 70.0], [0.0, 95.0]], "cross_tried": true},
			{"name": "Quarry Rd", "to": "quarry", "heading": 0.0, "points": [[0.0, 95.0], [25.0, 95.0]]}]}
	town._repair_live(t2)
	ticks = 0

	while t2.has("rock_fix") and ticks < 50:
		if town._rock_seek(t2):
			town._quarry_fix(t2)

		ticks += 1

	var branches: int = (t2["roads"] as Array).filter(func(r): return str(r["to"]) == "quarry").size()
	check(branches == 1 and t2["roads"].size() == 2 and not t2.has("mining") and not t2.has("mining_end"),
		"with a Quarry Rd already, no second one; mining with no mine order is planned again (%d branches, %s)" % [branches, str(t2.keys())])
	var roads_before: int = t["roads"].size()
	town.water_depth = func(p: Vector3): return 3.0 if p.z >= 605.0 and p.z <= 700.0 else 0.0   # water from the mountains' foot as far as one sees: no way at all
	t["places"]["rock"] = [0.0, 900.0, 900.0]
	check(not town._plan_road(t, "quarry") and t["roads"].size() == roads_before, "a road with no piece is never planned")
	var said: bool = false

	for line in t["log"]:
		said = said or str(line).contains("found no way")

	check(said, "the town log says Pax found no way")


# R-NPC-TOWN-ROADS (Dave 24 Dec 2026) and review #3064: a road from a river bank moves out to 15 m from the water and keeps it; a live town's
# road pieces take ROAD_ORDER's rank; each main road piece gets one haul order to the yard.
func _test_road_rules() -> void:
	var made: Array = _make()
	var town = made[0]
	town.water_depth = func(p: Vector3): return 2.0 if p.x < 1000.0 else 0.0   # a river west of x = 1000, its bank running north
	var pts: Array = town._route(Vector2(1003.0, 5000.0), Vector2(1030.0, 4000.0), false)
	var out_ok: bool = pts.size() > 3
	var reached: bool = false

	for k in range(1, pts.size()):
		var x: float = (pts[k] as Vector2).x
		out_ok = out_ok and (x >= 1015.0 - 0.01 if reached else x > (pts[k - 1] as Vector2).x)
		reached = reached or x >= 1015.0 - 0.01

	check(out_ok and reached, "a road from the river bank moves away from the water first, then keeps 15 m from it (%s)" % str(pts.slice(0, 4)))
	var t: Dictionary = {"id": "rr", "x": 0.0, "z": 0.0, "radius_m": 200.0, "jobs": [
		{"id": "rr_sea_1", "kind": "road", "name": "Sea Lane section 1", "a": [50.0, 0.0], "b": [75.0, 0.0], "lanes": [-1.0, 1.0], "state": "open", "prio": 100, "after": [], "workers": []},
		{"id": "rr_fresh_1", "kind": "road", "name": "River Rd section 1", "a": [0.0, 50.0], "b": [0.0, 75.0], "lanes": [-1.0, 1.0], "state": "open", "prio": 200, "after": [], "workers": []},
		{"id": "rr_sea_9", "kind": "road", "name": "Sea Lane section 5", "a": [400.0, 0.0], "b": [425.0, 0.0], "lanes": [-1.0, 1.0], "state": "open", "prio": 804, "after": [], "workers": []},
		{"id": "rr_mountain_2", "kind": "road", "name": "Mountain Rd section 1", "a": [-50.0, 0.0], "b": [-75.0, 0.0], "lanes": [-1.0, 1.0], "state": "done", "prio": 300, "after": [], "workers": []}]}
	town._rerank_roads(t)
	check(int(t["jobs"][0]["prio"]) == 300 and int(t["jobs"][1]["prio"]) == 100 and int(t["jobs"][2]["prio"]) == 1004 and int(t["jobs"][3]["prio"]) == 300,
		"a live town's open road pieces take the new rank: River Rd 100, Sea Lane 300, a far Sea Lane piece 1004; a built piece is left (%s)" % str((t["jobs"] as Array).map(func(j): return j["prio"])))
	town._road_hauls(t)
	var hauls: Array = (t["jobs"] as Array).filter(func(j): return str(j["kind"]) == "haul")
	var by_id: Dictionary = {}
	for h in hauls:
		by_id[str(h["id"])] = h
	check(hauls.size() == 4 and by_id.has("rr_sea_1_haul") and by_id["rr_sea_1_haul"]["after"] == ["rr_sea_1", "rr_yard1"] and int(by_id["rr_sea_1_haul"]["prio"]) == 404 and int(by_id["rr_sea_9_haul"]["prio"]) == 1104,
		"one haul order a main road piece, after the piece and the yard; a far piece's haul after the town's work (%d)" % hauls.size())
	var stops: Array = by_id["rr_sea_1_haul"]["stops"]
	check(stops.size() == 12 and absf(absf(float(stops[0][1])) - 6.0) < 0.01, "its stops every 5 m along the piece, 6 m out each side (%d)" % stops.size())
	town._road_hauls(t)
	check((t["jobs"] as Array).filter(func(j): return str(j["kind"]) == "haul").size() == 4, "a second call adds none")


# R-NPC-TOWN-ROADS crossings (plan TOWN_ROADS_BRIDGES_PLAN.md D1, D2): a road with a 10 m river across its way crosses it at the narrowest,
# shallowest place with a players' bridge order; a river too wide for a bridge ends the road.
func _test_bridge_crossing() -> void:
	var made: Array = _make()
	var town = made[0]
	town.water_depth = func(p: Vector3): return 2.0 if p.x >= 1100.0 and p.x < 1110.0 else 0.0
	var pts: Array = town._route(Vector2(1000.0, 5000.0), Vector2(1300.0, 5000.0), false, true)
	check(town._route_cross.size() == 1, "one crossing found (%d)" % town._route_cross.size())

	if town._route_cross.size() != 1:
		return

	var c: Dictionary = town._route_cross[0]
	var k: int = int(c["k"])
	check(absf(float(c["span"]) - 10.0) < 1.01 and (pts[k] as Vector2).x < 1100.0 and (pts[k + 1] as Vector2).x >= 1110.0 and absf((pts[k] as Vector2).y - 5000.0) < 3.0,
		"it crosses straight over the 10 m river, bank to bank (%s to %s)" % [str(pts[k]), str(pts[k + 1])])
	check((pts.back() as Vector2).distance_to(Vector2(1300.0, 5000.0)) < 1.0, "the road goes on to its place past the river")
	var dry_ok: bool = true

	for i in pts.size():
		if i != k and i != k + 1 and i > 0:
			dry_ok = dry_ok and ((pts[i] as Vector2).x < 1100.0 - 15.0 + 0.01 or (pts[i] as Vector2).x >= 1110.0 or (pts[i] as Vector2).x >= 1110.0 + 15.0 - 0.01)

	check(dry_ok, "away from the crossing the road keeps off the water (%s)" % str(pts))
	var t: Dictionary = {"id": "br", "x": 1000.0, "z": 5000.0, "radius_m": 200.0, "jobs": []}
	var job: Dictionary = town._bridge_order(t, "br_fresh_4", "River Rd", pts[k], pts[k + 1], c, 103, ["br_fresh_3"])
	check(str(job["kind"]) == "build" and bool(job["bridge"]) and str(job["bp"]) == "rustic_log_bridge_20" and int(job["yaw"]) == 270 and int(job["prio"]) == 103 and int(job["site"]) == -1,
		"the bridge order: a rustic log bridge (20 m deck for the 14 m bank to bank), facing the far bank, the road piece's prio, its site laid when it starts (%s)" % str(job))
	check(not town._waits_for_roads(t, job), "the bridge does not wait for the roads (the roads past it wait for the bridge)")
	town.water_depth = func(p: Vector3): return 2.0 if p.x >= 1100.0 and p.x < 1140.0 else 0.0
	town._route(Vector2(1000.0, 5000.0), Vector2(1300.0, 5000.0), false, true)
	check(town._route_cross.is_empty(), "a 40 m river takes no bridge: no crossing, the road ends at the shore")
	# Review #3073 must-fix 1: a lake 60 m across with dry ground beside it: the road goes round it, no bridge.
	town.water_depth = func(p: Vector3): return 2.0 if p.x >= 1100.0 and p.x < 1160.0 and p.z >= 4960.0 and p.z < 5040.0 else 0.0
	var round_pts: Array = town._route(Vector2(1000.0, 5000.0), Vector2(1300.0, 5000.0), false, true)
	var round_dry: bool = true

	for i in range(1, round_pts.size()):
		var q: Vector2 = round_pts[i]
		round_dry = round_dry and not (q.x >= 1100.0 - 15.0 and q.x < 1160.0 + 15.0 and q.y >= 4960.0 - 15.0 and q.y < 5040.0 + 15.0)

	check(town._route_cross.is_empty() and (round_pts.back() as Vector2).distance_to(Vector2(1300.0, 5000.0)) < 1.0 and round_dry,
		"a lake with dry ground beside it: the road goes round it, 15 m off the water, with no bridge (%s)" % str(round_pts))
	# Dave 26 Dec 2026 ("roads can go over water if we can build a bridge over it"): a 10 m river 240 m long with dry ground past its ends:
	# the way round is far longer than the bridge, so the road takes the bridge; a 10 m pond 20 m long: the short way round, no bridge.
	town.water_depth = func(p: Vector3): return 2.0 if p.x >= 1100.0 and p.x < 1110.0 and p.z >= 4880.0 and p.z < 5120.0 else 0.0
	var long_pts: Array = town._route(Vector2(1000.0, 5000.0), Vector2(1300.0, 5000.0), false, true)
	check(town._route_cross.size() == 1 and (long_pts.back() as Vector2).distance_to(Vector2(1300.0, 5000.0)) < 1.0,
		"a river with a long way round: the road crosses it by a bridge (%d crossings, %s)" % [town._route_cross.size(), str(long_pts)])
	town.water_depth = func(p: Vector3): return 2.0 if p.x >= 1100.0 and p.x < 1110.0 and p.z >= 4990.0 and p.z < 5010.0 else 0.0
	var pond_pts: Array = town._route(Vector2(1000.0, 5000.0), Vector2(1300.0, 5000.0), false, true)
	check(town._route_cross.is_empty() and (pond_pts.back() as Vector2).distance_to(Vector2(1300.0, 5000.0)) < 1.0,
		"a small pond: the road goes round it, no bridge (%s)" % str(pond_pts))
	# Review of #3102: a long lake with a 10 m side stream running into it beside the road: no bridge over the side stream (it does not pass
	# the lake); the road goes round the lake. And the way round is held to the 8-way grid length, not the straight line.
	town.water_depth = func(p: Vector3): return 2.0 if (p.x >= 1100.0 and p.x < 1140.0 and p.z >= 4880.0 and p.z < 5250.0) or (p.x >= 900.0 and p.x < 1100.0 and p.z >= 5030.0 and p.z < 5040.0) else 0.0
	var side_pts: Array = town._route(Vector2(1000.0, 5000.0), Vector2(1300.0, 5000.0), false, true)
	check(town._route_cross.is_empty() and (side_pts.back() as Vector2).distance_to(Vector2(1300.0, 5000.0)) < 1.0,
		"a lake with a side stream: no bridge over the side stream, the road goes round the lake (%d crossings, %s)" % [town._route_cross.size(), str(side_pts)])
	# Dave 26 Dec 2026 ("make it just follow upriver until its narrow enough to bridge"): a river 40 m wide below z 5300 (too wide), 10 m
	# above it, the ground rising to +z (upstream): the road walks up the bank and bridges where it is narrow, then goes on to its place.
	var gh_was: Callable = town.ground_height
	town.ground_height = func(_x: float, z: float) -> float: return (z - 5000.0) * 0.02
	town.water_depth = func(p: Vector3): return 2.0 if (p.z < 5300.0 and p.x >= 1070.0 and p.x < 1110.0) or (p.z >= 5300.0 and p.x >= 1100.0 and p.x < 1110.0) else 0.0
	var up_pts: Array = town._route(Vector2(1000.0, 5000.0), Vector2(1300.0, 5000.0), false, true)
	var up_c: Dictionary = town._route_cross[0] if town._route_cross.size() == 1 else {}
	check(not up_c.is_empty() and (up_c["a"] as Vector2).y > 5290.0 and float(up_c["span"]) <= 16.0 and (up_pts.back() as Vector2).distance_to(Vector2(1300.0, 5000.0)) < 1.0,
		"a river too wide to bridge: the road follows it upstream and bridges where it is narrow (%s, %s)" % [str(up_c), str(up_pts)])
	town.ground_height = gh_was
	# Review of #3102: a river 40 m wide (z 4900 to 5300) and 10 m above it (to z 5450), with a way round its south end more than
	# bridge_over_m longer than the straight way. Still water (no flow): the road goes round. Running water: it walks up the bank to the bridge.
	town.ground_height = func(_x: float, z: float) -> float: return (z - 5000.0) * 0.02
	town.water_depth = func(p: Vector3): return 2.0 if (p.z >= 4900.0 and p.z < 5300.0 and p.x >= 1070.0 and p.x < 1110.0) or (p.z >= 5300.0 and p.z < 5450.0 and p.x >= 1100.0 and p.x < 1110.0) else 0.0
	var fi: FakeItems = FakeItems.new()
	town.items = fi
	var still_pts: Array = town._route(Vector2(1000.0, 5000.0), Vector2(1300.0, 5000.0), false, true)
	var still_cross: int = town._route_cross.size()
	fi.water_flow_at = func(p: Vector3) -> float: return 1.0 if float(town.water_depth.call(p)) > 0.0 else -1.0
	var run_pts: Array = town._route(Vector2(1000.0, 5000.0), Vector2(1300.0, 5000.0), false, true)
	var run_c: Dictionary = town._route_cross[0] if town._route_cross.size() == 1 else {}
	check(still_cross == 0 and (still_pts.back() as Vector2).distance_to(Vector2(1300.0, 5000.0)) < 1.0, "still water with a way round: the road goes round, no bridge (%s)" % str(still_pts))
	check(not run_c.is_empty() and (run_c["a"] as Vector2).y > 5290.0 and (run_pts.back() as Vector2).distance_to(Vector2(1300.0, 5000.0)) < 1.0,
		"running water too wide to bridge: the road walks up the bank and bridges where it is narrow (%s, %s)" % [str(run_c), str(run_pts)])
	# A river with no narrow place that ends (its source at z 5200): the bank walk goes round its end and the road goes on, no bridge.
	town.water_depth = func(p: Vector3): return 2.0 if p.z < 5200.0 and p.x >= 1070.0 and p.x < 1110.0 else 0.0
	var end_pts: Array = town._route(Vector2(1000.0, 5000.0), Vector2(1300.0, 5000.0), false, true)
	check(town._route_cross.is_empty() and (end_pts.back() as Vector2).distance_to(Vector2(1300.0, 5000.0)) < 1.0, "round a river's source on the bank walk, no bridge (%s)" % str(end_pts))
	town.items = null
	town.ground_height = gh_was
	# Review of #3102 (Lane A probe: a far plan read the water 126k times, 4.4 s on the tick): a capped plan stops at roads.plan_ms and says
	# so; Pax surveys the ground (a budget a call, the town tick goes on with it), then the plan from the survey finds the same bridge.
	# A 3 m stream lies between the survey's 4 m cells (x 1198 and 1202): each piece is checked on the world's reads and the stream gets its bridge.
	town.water_depth = func(p: Vector3): return 2.0 if (p.x >= 1100.0 and p.x < 1110.0) or (p.x >= 1198.5 and p.x < 1201.5) else 0.0
	var ra: Vector2 = Vector2(1000.0, 5000.0)
	var rb: Vector2 = Vector2(1300.0, 5000.0)
	town._route(ra, rb, false, true)
	var raw_reads: int = TownRouteScript.reads
	town.cfg["roads"]["plan_ms"] = -1
	town.cfg["roads"]["survey_ms"] = 0   # no reads in the call that starts it: survey_tick does them
	var capped_pts: Array = TownRouteScript.plan(town, ra, rb, false, false, "test_river")
	var was_late: bool = TownRouteScript.timed_out and TownRouteScript.pending(town, "test_river")
	town.cfg["roads"]["plan_ms"] = 1000000
	town.cfg["roads"]["survey_ms"] = 1000
	var survey_calls: int = 0

	while TownRouteScript.pending(town, "test_river") and survey_calls < 5000:
		TownRouteScript.survey_tick(town)
		survey_calls += 1

	var cell_m: float = float(TownRouteScript.surveys.get("test_river", {}).get("cell", 0.0))
	var grid_pts: Array = TownRouteScript.plan(town, ra, rb, false, false, "test_river")
	var grid_reads: int = TownRouteScript.reads
	var spans: Array = town._route_cross.map(func(rc): return snappedf(float(rc["span"]), 0.1))
	check(was_late and capped_pts.size() < 3 and survey_calls > 0 and not TownRouteScript.timed_out and absf(cell_m - 4.0) < 0.01 and spans.any(func(sp): return absf(sp - 10.0) < 1.01) and spans.any(func(sp): return absf(sp - 3.0) < 0.6)
		and _dry_pieces(town, grid_pts, town._route_cross) and (grid_pts.back() as Vector2).distance_to(rb) < 1.0 and grid_reads < raw_reads and not TownRouteScript.surveys.has("test_river"),
		"a plan past its time stops; from Pax's survey (%d calls) it bridges the river and the stream between cells (%s; raw reads %d, from the survey %d)" % [survey_calls, str(spans), raw_reads, grid_reads])
	check(absf(TownRouteScript._grid_len(Vector2.ZERO, Vector2(300.0, 100.0)) - (300.0 + 100.0 * (sqrt(2.0) - 1.0))) < 0.01, "the way round's base is the 8-way grid length")
	# Re-review of #3102: the survey's shore is a cell late (cells at x 1098.75 dry, 1102.75 wet; the river from 1099): the bridge's near end
	# moves back onto the world's dry ground, and the road crosses.
	town.water_depth = func(p: Vector3): return 2.0 if p.x >= 1099.0 and p.x < 1109.0 else 0.0
	town.cfg["roads"]["plan_ms"] = -1
	town.cfg["roads"]["survey_ms"] = 0
	TownRouteScript.plan(town, Vector2(1000.5, 5000.0), rb, false, false, "test_late")
	town.cfg["roads"]["plan_ms"] = 1000000
	town.cfg["roads"]["survey_ms"] = 1000

	while TownRouteScript.pending(town, "test_late"):
		TownRouteScript.survey_tick(town)

	var late_pts: Array = TownRouteScript.plan(town, Vector2(1000.5, 5000.0), rb, false, false, "test_late")
	var late_spans: Array = town._route_cross.map(func(rc): return snappedf(float(rc["span"]), 0.1))
	check(late_spans.size() == 1 and absf(float(late_spans[0]) - 10.0) < 1.01 and _dry_pieces(town, late_pts, town._route_cross) and (late_pts.back() as Vector2).distance_to(rb) < 1.0,
		"a survey shore a cell late: the bridge starts on dry ground and the road crosses (%s)" % str(late_spans))
	# Review #3073 must-fix 2: a saved road that ended at the shore plans on over the river; every piece past the bridge waits for it.
	town.water_depth = func(p: Vector3): return 2.0 if p.x >= 1100.0 and p.x < 1110.0 else 0.0
	var ts: Dictionary = {"id": "ex", "x": 1000.0, "z": 5000.0, "radius_m": 200.0, "jobs": [], "log": [], "places": {"fresh": [1400.0, 5000.0, 400.0]},
		"roads": [{"name": "River Rd", "to": "fresh", "heading": 0.0, "points": [[1000.0, 5000.0], [1080.0, 5000.0]]}]}
	town.cfg["roads"]["plan_ms"] = -1   # review of #3102: past its time the way on waits for Pax's survey, and is not tried again each call
	town.cfg["roads"]["survey_ms"] = 0
	town._extend_crossing(ts)
	var done_i: int = int(TownRouteScript.surveys.get("ex_ext_fresh", {}).get("i", -1))
	town._extend_crossing(ts)
	check(TownRouteScript.pending(town, "ex_ext_fresh") and not bool(ts["roads"][0].get("cross_tried", false)) and (ts["jobs"] as Array).is_empty()
		and int(TownRouteScript.surveys["ex_ext_fresh"]["i"]) == done_i, "a way on past its time waits for the survey; the next call does not plan it again")
	town.cfg["roads"]["plan_ms"] = 1000000
	town.cfg["roads"]["survey_ms"] = 1000

	while TownRouteScript.pending(town, "ex_ext_fresh"):
		TownRouteScript.survey_tick(town)

	town._extend_crossing(ts)
	var bridge_id: String = ""
	var past: int = 0
	var all_wait: bool = true

	for jb in ts["jobs"]:
		if bool(jb.get("bridge", false)):
			bridge_id = str(jb["id"])
		elif str(jb.get("kind", "")) == "road" and bridge_id != "":
			past += 1
			all_wait = all_wait and (jb["after"] as Array).has(bridge_id)

	check(bridge_id != "" and past >= 2 and all_wait, "the saved road goes on over the river: a bridge, and every road piece past it waits for the bridge (%d pieces)" % past)


# True when no piece of `pts` but a crossing's passes water (the world's own reads, every metre).
func _dry_pieces(town, pts: Array, crossings: Array) -> bool:
	var bridged: Array = crossings.map(func(c): return int(c["k"]))

	for k in pts.size() - 1:
		var d: float = 0.0

		while not bridged.has(k) and d <= (pts[k] as Vector2).distance_to(pts[k + 1]):
			if float(town.water_depth.call(town._v3((pts[k] as Vector2).move_toward(pts[k + 1], d)))) > 0.05:
				return false

			d += 1.0

	return true


# NPC same rules (Dave 23 Dec 2026): a miner's blow uses his own pick, the one _wear wears this step.
func _test_mine_hand_tool() -> void:
	var made: Array = _make()
	var town = made[0]
	town.staff = {"m1": {"id": "m1", "role": "miner", "tools": [{"class": "pick", "id": "stone_pickaxe", "uses": 0.0}, {"class": "pick", "id": "bronze_pickaxe", "uses": 50.0}]},
		"m2": {"id": "m2", "role": "miner", "tools": []}}
	var job: Dictionary = {"kind": "mine", "workers": ["m1", "m2"], "wear_i": 1}
	check(town._hand_tool(town._step_hand(job), "mine") == "bronze_pickaxe", "the step's hand is the one worn last; his first unbroken pick does the blow")
	job["wear_i"] = 2
	check(town._step_hand(job).get("id", "") == "m2" and town._hand_tool(town._step_hand(job), "mine") == "", "a hand with no pick has no tool for the blow")


# Dave 25 Dec 2026: one road at a time. River Rd first with all hands; then Mountain Rd to the boulders and the Quarry Rd branch; then
# mining, the road log hauls and the ground goods; Sea Lane and the town's building once 100 logs are in stock.
func _test_road_order() -> void:
	var town = _make()[0]
	town.items = FakeItems.new()
	var t: Dictionary = {"id": "ro", "name": "Order", "x": 0.0, "z": 0.0, "staff": [], "log": [], "funds_copper": 0, "works": [], "roads": []}
	var fresh: Dictionary = _order_job("ro_fresh_1", "road")
	var mtn: Dictionary = _order_job("ro_mountain_1", "road")
	var past: Dictionary = _order_job("ro_mountain_2", "road")
	past["beyond"] = true
	var quarry: Dictionary = _order_job("ro_quarry_1", "road")
	var sea: Dictionary = _order_job("ro_sea_1", "road")
	var haul: Dictionary = _order_job("ro_fresh_1_haul", "haul")
	var logj: Dictionary = _order_job("ro_log1", "log")
	var mine: Dictionary = _order_job("ro_mine1", "mine")
	var hall: Dictionary = _order_job("ro_hall", "build")
	var yard: Dictionary = _order_job("ro_yard1", "yard")
	t["jobs"] = [fresh, mtn, past, quarry, sea, haul, logj, mine, hall, yard]
	# With job titles (root-cause R2, Dave 30 Dec 2026) the loggers haul the road logs from day 1; the rest of this test reads the old order.
	check(not town._waits_for_roads(t, haul), "job titles on: the road log haul does not wait for the roads")
	var titles_was: Dictionary = town.cfg.get("titles", {})
	town.cfg["titles"] = {"on": false}
	check(town._road_stage(t) == "fresh" and not town._waits_for_roads(t, fresh) and not town._waits_for_roads(t, yard) and _all_wait(town, t, [mtn, quarry, sea, past, haul, logj, mine, hall]),
		"River Rd first: only River Rd and the yard are open")
	var forge: Dictionary = _order_job("ro_blacksmith_build", "build")
	forge["works"] = "blacksmith"
	var smelt: Dictionary = _order_job("ro_smelter_build", "build")
	smelt["works"] = "smelter"
	check(not town._waits_for_roads(t, forge) and not town._waits_for_roads(t, smelt) and town._waits_for_roads(t, hall),
		"the yard smithy and its smelter skip the roads hold and the yard road (Dave 26 Dec 2026: built by day 2; Lane A 8cc822eb); the hall still waits")
	fresh["blocked_day"] = town._day(town._now())
	check(_all_wait(town, t, [haul, logj, mine]), "River Rd not begun and its piece blocked today: the rest still waits (no piece built yet: road_stuck's guard)")
	fresh.erase("blocked_day")
	fresh["state"] = "done"
	check(town._road_stage(t) == "mountain" and not town._waits_for_roads(t, mtn) and not town._waits_for_roads(t, quarry) and _all_wait(town, t, [sea, past, haul, logj, mine, hall]),
		"then Mountain Rd to the boulders and the Quarry Rd branch; the rest waits")
	# Lane A 40-day 870be9a0 day 8: Mountain Rd built up to its bridge, and the bridge cannot be worked today (5 of 12 hands stood idle).
	var built: Dictionary = _order_job("ro_mountain_3", "road")
	built["state"] = "done"
	mtn["blocked_day"] = town._day(town._now())
	quarry["blocked_day"] = town._day(town._now())
	check(not town._waits_for_roads(t, haul) and not town._waits_for_roads(t, logj), "Mountain Rd's first piece blocked today (a bridge), River Rd done and no centre path open: the hauls and logging go ahead (review #3110)")
	var bridge_job: Dictionary = {"id": "ro_mountain_9", "kind": "build", "bridge": true, "site": -1, "state": "open", "workers": [], "after": [], "blocked_day": town._day(town._now())}
	var site_job: Dictionary = {"id": "ro_inn", "kind": "build", "site": 5, "state": "open", "workers": [], "after": [], "blocked_day": town._day(town._now())}
	t["jobs"].append_array([bridge_job, site_job])
	town._wake_smith(t)
	check(bridge_job.has("blocked_day") and not site_job.has("blocked_day"), "goods onto the yard wake a site that waited for them, not a bridge Pax could not lay today (review #3110)")
	t["jobs"].erase(bridge_job)
	t["jobs"].erase(site_job)
	(t["jobs"] as Array).append(built)
	check(not town._waits_for_roads(t, haul) and not town._waits_for_roads(t, logj) and not town._waits_for_roads(t, mine) and _all_wait(town, t, [sea, past, hall]),
		"no piece of Mountain Rd can be worked today: the road log hauls, the logging and the mining go ahead; Sea Lane and the hall still wait")
	mtn.erase("blocked_day")
	check(_all_wait(town, t, [haul, logj, mine]), "a piece can be worked again: all hands back on the road")
	quarry.erase("blocked_day")
	(t["jobs"] as Array).erase(built)
	mtn["state"] = "done"
	quarry["state"] = "done"
	check(town._road_stage(t) == "harvest" and not town._waits_for_roads(t, haul) and not town._waits_for_roads(t, logj) and not town._waits_for_roads(t, mine) and _all_wait(town, t, [sea, past, hall]),
		"then mining, logging and the road log hauls; Sea Lane and the hall wait for the log stock")
	town.items.piles[900] = 100
	t["yard"] = {"pile_order": ["log"], "piles": {"log": 900}}
	haul["after"] = ["ro_fresh_1"]
	check(town._road_stage(t) == "harvest" and not bool(t.get("sea_go", false)), "100 logs in stock but River Rd's felled logs still by the road (its haul open): the harvest goes on (Lane A 40-day d1d8c746)")
	t["harvest_s"] = town._now() - 3.0 * town.DAY_S
	check(town._road_stage(t) == "town", "a haul that never ends holds Sea Lane at most roads.harvest_most_days")
	t.erase("sea_go")
	t.erase("harvest_s")
	haul["state"] = "done"
	check(town._road_stage(t) == "town" and bool(t.get("sea_go", false)) and not town._waits_for_roads(t, sea) and not town._waits_for_roads(t, hall) and town._waits_for_roads(t, past),
		"100 logs in stock: Sea Lane and the hall start; Mountain Rd past the boulders waits for Sea Lane")
	sea["state"] = "done"
	check(not town._waits_for_roads(t, past), "then Mountain Rd goes on to the mountains")
	town.cfg["titles"] = titles_was


func _order_job(id: String, kind: String) -> Dictionary:
	var jb: Dictionary = {"id": id, "kind": kind, "state": "open", "prio": 100, "workers": [], "after": []}

	if kind == "road":
		jb["lanes"] = [0.0]

	return jb


func _all_wait(town, t: Dictionary, jobs: Array) -> bool:
	for jb in jobs:
		if not town._waits_for_roads(t, jb):
			return false

	return true


# R-NPC-TOWN-ROAD-CLEAR (Dave 26 Dec 2026: "anything the get for clearing the roads goes to the town stores"): from the harvest stage on, the
# gatherers clear each finished main road piece in turn, Sea Lane and a piece finished later too (t.cleared), of all the felling's debris.
func _test_road_debris() -> void:
	var town = _make()[0]
	town.items = FakeItems.new()
	var gat = preload("res://src/stream/town_gatherer.gd")
	var t: Dictionary = {"id": "rd", "name": "Debris", "x": 0.0, "z": 0.0, "staff": [], "log": [], "funds_copper": 0, "works": [], "roads": [], "sea_go": true}
	var fresh: Dictionary = {"id": "rd_fresh_1", "kind": "road", "state": "done", "a": [0.0, 0.0], "b": [20.0, 0.0], "n": 5, "i": 5, "lanes": [-1.0, 1.0]}
	var sea: Dictionary = {"id": "rd_sea_1", "kind": "road", "state": "done", "a": [0.0, 40.0], "b": [20.0, 40.0], "n": 5, "i": 5, "lanes": [-1.0, 1.0]}
	var path: Dictionary = {"id": "rd_road1", "kind": "road", "state": "done", "a": [0.0, 80.0], "b": [20.0, 80.0], "n": 5, "i": 5}
	t["jobs"] = [fresh, path, sea]
	var at: Vector3 = gat._clear_spot(town, t)
	check(is_equal_approx(at.x, 10.0) and is_equal_approx(at.z, 0.0) and str(t.get("clear_at", "")) == "rd_fresh_1", "the first finished main piece is cleared first (%s)" % str(at))
	t["cleared"] = {"rd_fresh_1": true}
	at = gat._clear_spot(town, t)
	check(is_equal_approx(at.z, 40.0) and str(t["clear_at"]) == "rd_sea_1", "then Sea Lane (no main road piece is left out); the yard's own road is not a main piece (%s)" % str(at))
	t["cleared"]["rd_sea_1"] = true
	check(gat._clear_spot(town, t) == Vector3.INF and not t.has("clear_at") and str(t["log"].back()).contains("cleared the roads"), "all clear: the usual foraging, one log line")
	var later: Dictionary = {"id": "rd_mountain_1", "kind": "road", "state": "done", "a": [0.0, 120.0], "b": [20.0, 120.0], "n": 5, "i": 5, "lanes": [-1.0, 1.0]}
	t["jobs"].append(later)
	check(is_equal_approx(gat._clear_spot(town, t).z, 120.0), "a piece finished later is cleared too")
	check(town.cfg["roads"]["clear_kinds"] == ["debris"], "the gatherers take all the felling's debris, of any kind (%s)" % str(town.cfg["roads"]["clear_kinds"]))


# Dave 27 Dec 2026 (live 15950, pictures): Pax's inn and smithy plans lay over the roads. Every building's lot keeps edge_clear_m from every
# road piece, the whole box tested (a road through the middle of a long side too); houses and shops also keep off the centre paths.
func _test_lot_off_road() -> void:
	var town = _make()[0]
	var box: Dictionary = {"x": 0.0, "z": 0.0, "dir": 0.0, "half_l": 10.0, "half_w": 5.0}
	check(not TownScript.TownRoute.rect_near(box, Vector2(-30.0, 9.0), Vector2(30.0, 9.0), 3.0) and TownScript.TownRoute.rect_near(box, Vector2(-30.0, 7.0), Vector2(30.0, 7.0), 3.0),
		"a road 4 m off the lot's long side is clear; 2 m off is too near (3 m)")
	check(TownScript.TownRoute.rect_near(box, Vector2(5.0, -30.0), Vector2(5.0, 30.0), 3.0) and TownScript.TownRoute.rect_near(box, Vector2(1.0, 1.0), Vector2(2.0, 1.0), 3.0),
		"a road across the long side between its corners and middle (the old 8-point test missed it), and a piece inside the lot, are on it")
	check(TownScript.TownRoute.rect_near({"x": 0.0, "z": 0.0, "dir": PI / 2.0, "half_l": 10.0, "half_w": 5.0}, Vector2(-30.0, 9.0), Vector2(30.0, 9.0), 3.0),
		"a lot turned a quarter: its long side now reaches the road")
	var t: Dictionary = {"id": "lr", "jobs": [{"id": "lr_fresh_1", "kind": "road", "a": [-30.0, 7.0], "b": [30.0, 7.0]}, {"id": "lr_path1", "kind": "path", "a": [-30.0, -7.0], "b": [30.0, -7.0]}]}
	check(town._lot_on_road(t, box, 3.0, false) and not town._lot_on_road({"id": "lr", "jobs": [t["jobs"][1]]}, box, 3.0, false) and town._lot_on_road({"id": "lr", "jobs": [t["jobs"][1]]}, box, 3.0),
		"the inn and the smithy keep off the roads; a centre path counts only for houses and shops")


# The lot's level pad (Dave 27 Dec 2026: "the leveling needs to extend out at least 10m past the entire building. preferably feathering the
# level into the surrounding terrain"): the box first at its mean height, then a flat pad lots.pad_m out, then a ring back to the ground.
func _test_lot_pad() -> void:
	var town = _make()[0]
	var rs_t: Dictionary = {"id": "rs", "jobs": [], "log": [], "centre": {"hall_site": [-25.0, 27.0]}}   # Lane A c0599170: the hall 36.8 m out, 4.8 m off Mountain Rd's line
	var rs_from: Vector2 = Vector2.ZERO
	var rs_to: Vector2 = Vector2(-500.0, 1100.0)
	var rs_begin: Vector2 = rs_from + (rs_to - rs_from).normalized() * 15.0
	var rs: Array = TownScript.TownLots.road_start(town, rs_t, rs_from, 15.0, rs_begin, rs_to)
	var rs_line: Array = rs + [rs.back() + (rs_to - rs.back()).normalized() * 120.0]
	check(TownScript.TownLots._clear_of(Vector2(-25.0, 27.0), 17.9, rs_line) and not TownScript.TownLots._clear_of(Vector2(-25.0, 27.0), 20.0, [rs_begin, rs_begin + (rs_to - rs_begin).normalized() * 120.0]),
		"a main road that would pass the hall site leaves the centre clear of it, or goes round it (%s)" % str(rs))
	rs_t["centre"]["hall_site"] = [-20.5, 20.5]   # Lane A 2ac87e11: the hall 29 m out on Mountain Rd's own way, the start 14 m from it
	var rs2_begin: Vector2 = Vector2(-10.6, 10.6)
	var rs2_to: Vector2 = rs2_begin + Vector2(-10.6, 22.7).normalized() * 1160.0
	var rs2: Array = TownScript.TownLots.road_start(town, rs_t, rs_from, 15.0, rs2_begin, rs2_to)
	check(rs2[0] != rs2_begin and TownScript.TownLots._clear_of(Vector2(-20.5, 20.5), 17.9, rs2 + [rs2.back() + (rs2_to - rs2.back()).normalized() * 120.0]) and str(rs_t["log"].back()).contains("hall site") and not str(rs_t["log"].back()).contains("no road start"),
		"a hall on the road's own way: the road leaves the centre turned (and round the hall site if need be), at least 18 m off (%s)" % str(rs2))
	var hc_t: Dictionary = {"id": "hc", "log": [], "staff": [], "hall": {"x": -20.5, "z": 20.5}, "centre": {"stone": [0.0, 0.0], "hall_site": [-20.5, 20.5]},
		"jobs": [{"kind": "road", "a": [-10.6, 10.6], "b": [-21.2, 33.3]}, {"kind": "road", "a": [-21.2, 33.3], "b": [-31.8, 56.0]}, {"kind": "path", "a": [-10.6, 10.6], "b": [10.6, 10.6]}]}
	TownScript.TownLots.hall_clear(town, hc_t)
	var hc_site: Vector2 = Vector2(float(hc_t["centre"]["hall_site"][0]), float(hc_t["centre"]["hall_site"][1]))
	check(TownScript.TownLots._off_roads(hc_t, hc_site, 20.0) and absf(hc_site.length() - 29.0) < 0.2 and is_equal_approx(float(hc_t["hall"]["x"]), hc_site.x),
		"Pax moves a hall site that lies on a main road round the stone, 20 m clear of every road piece; the hall follows (%s)" % str(hc_site))
	hc_t["centre"]["hall_site"] = [-20.5, 20.5]
	hc_t["jobs"].append({"id": "hc_town_hall_lot0", "kind": "lot", "rect": {"x": 60.0, "z": 0.0, "dir": 0.0, "half_l": 5.0, "half_w": 5.0}})
	TownScript.TownLots.hall_clear(town, hc_t)
	check(hc_t["centre"]["hall_site"] == [-20.5, 20.5], "the hall's lot laid out: the site stays")
	var rs_far: Array = TownScript.TownLots.road_start(town, rs_t, rs_from, 15.0, Vector2(15.0, 0.0), Vector2(900.0, 0.0))
	check(rs_far == [Vector2(15.0, 0.0)], "a road the other way keeps its start")
	# L2 (Dave 1 Jan 2027 23:20Z, the one levelling rule, src/shared/level_plan.gd; replaces his 27 Dec 10 m pad): the box level at its mean
	# height, then a buffer 3 m to 8 m wide by the height step, blended into the land; none on a road, in another lot or at a trunk.
	var TL = TownScript.TownLots
	town.ground_height = func(x, _z): return x * 0.1   # a slope along x
	var rect: Dictionary = {"x": 0.0, "z": 0.0, "dir": 0.0, "half_l": 6.0, "half_w": 4.0}
	var t: Dictionary = {"id": "lp", "jobs": [], "log": []}
	var made: Array = TL.level_patches(town, t, "inn", rect)
	var pts: Array = made[0]
	var ring: Array = pts.filter(func(p): return p.size() > 2)
	check(pts.size() - ring.size() == 6 and is_zero_approx(float(made[1])) and pts[0].size() == 2 and bool(made[2]), "the lot box first: 6 patches at its mean height (%d, %.2f)" % [pts.size() - ring.size(), float(made[1])])
	check(not ring.is_empty() and ring.all(func(p): return p.size() == 4 and int(p[3]) == 2 and is_zero_approx(float(p[2])) and TL.LevelPlan.gap(rect, Vector2(float(p[0]), float(p[1]))) < 8.0 + 2.9),
		"the buffer's patches: only the 4 m squares that hold a cell to change, none past 8 m (%d)" % ring.size())
	check(TL.level_patches(town, t, "farm", rect)[0].size() == 6, "the farm's field has no buffer")
	check(TL.clear_rect(town, "inn", rect) == rect, "the lot's tree rows cover the box alone: the buffer keeps its trees")
	var treed = TreeItems.new()
	var was_items = town.items
	town.items = treed
	treed.trees = [[Vector3(float(ring[0][0]), 0.0, float(ring[0][1])), "oak"]]
	check(TL.under_tree(town, [float(ring[0][0]), float(ring[0][1]), 0.0, 1]) and not TL.under_tree(town, ring[0]), "an old feather patch (flag 1) with a tree is left; the new buffer keeps trunks cell by cell")
	var lot_t: Dictionary = {"id": "lp_inn_lot0", "kind": "lot", "rect": rect, "y": 0.0}
	var tree_at: Vector2 = Vector2(8.0, 0.0)
	treed.trees = [[Vector3(tree_at.x, 0.0, tree_at.y), "oak"]]
	var grid_spots: Array = []

	for i in range(-2, 3):
		for j in range(-2, 3):
			grid_spots.append(Vector2(float(i), float(j)))

	var near_tree: Array = TL.spot_plan(town, t, lot_t, [8.0, 0.0, 0.0, 2], grid_spots)[0].filter(func(off): return (tree_at - Vector2(8.0, 0.0) - (off as Vector2)).length() < 0.5 + 1.2 + 0.5 - 0.001)
	check(near_tree.is_empty(), "no buffer sphere reaches a standing trunk (%d)" % near_tree.size())
	town.items = was_items
	t["jobs"] = [{"id": "lp_fresh_1", "kind": "road", "a": [-60.0, 12.0], "b": [60.0, 12.0], "lanes": [-1.5, 1.5]}, {"id": "lp_warehouse_lot0", "kind": "lot", "rect": {"x": -17.0, "z": 0.0, "dir": 0.0, "half_l": 3.0, "half_w": 3.0}}, lot_t]
	var ring_all: Array = TL.level_patches(town, t, "inn", rect)[0]
	var near_road: int = 0
	var in_lot: int = 0
	var old_spots: int = 0
	var new_spots: int = 0

	for p in ring_all:
		var per: Array = TL.spot_plan(town, t, lot_t, p, grid_spots)
		old_spots += grid_spots.size()
		new_spots += (per[0] as Array).size()
		check((per[1] as Array).is_empty() or (per[1] as Array).size() == (per[0] as Array).size(), "a patch gives one height a spot, or none")

		for n in (per[0] as Array).size():
			var at: Vector2 = Vector2(float(p[0]), float(p[1])) + (per[0][n] as Vector2)
			var r_n: float = float(per[2][n]) if not (per[2] as Array).is_empty() else 2.5

			if absf(at.y - 12.0) - 1.5 - 1.9 < r_n + 0.5 - 0.001:
				near_road += 1

			if TL.LevelPlan.gap(t["jobs"][1]["rect"], at) < 1.2:
				in_lot += 1

	check(near_road == 0 and in_lot == 0, "no cut or fill sphere reaches the road surface or another lot: they keep their height (%d road, %d lot)" % [near_road, in_lot])
	print("L2 lot spots edited on this test lot: %d in its patches, %d planned" % [old_spots, new_spots])
	var worst_step: float = 0.0
	var keep: Callable = TL.keep_fn(town, t, lot_t, Vector2.ZERO, 40.0)

	for xi in range(-20, 21):
		for zi in range(-16, 17):
			var a0: Vector2 = Vector2(float(xi), float(zi))
			var w0: float = TL.ring_want(town, t, lot_t, a0, a0.x * 0.1, keep)
			w0 = w0 if not is_nan(w0) else (0.0 if TL.LevelPlan.gap(rect, a0) <= 0.0 else a0.x * 0.1)

			for nb in [Vector2(1, 0), Vector2(0, 1)]:
				var a1: Vector2 = a0 + nb
				var w1: float = TL.ring_want(town, t, lot_t, a1, a1.x * 0.1, keep)
				w1 = w1 if not is_nan(w1) else (0.0 if TL.LevelPlan.gap(rect, a1) <= 0.0 else a1.x * 0.1)

				if absf(w1 - w0) > 0.1 + 0.05:   # steeper than the ground's own 0.1
					worst_step = maxf(worst_step, absf(w1 - w0))

	check(worst_step <= 0.45 + 0.001, "the box and its buffer change no more than an easy walk between 1 m neighbours, roads and lots round them (worst %.2f)" % worst_step)
	check(TL.spot_plan(town, t, {"id": "lp_yard1", "kind": "yard"}, [0.0, 0.0], grid_spots)[1].is_empty(), "the yard keeps its flat patches")
	t["jobs"] = [{"id": "lp_fresh_1", "kind": "road", "a": [-60.0, 9.0], "b": [60.0, 9.0], "lanes": [-1.5, 1.5]}]
	var drop_per: Array = TL.spot_plan(town, t, {"id": "lp_drop", "kind": "drop", "patch_y": 0.3}, [0.0, 4.0], grid_spots)
	var drop_bad: int = 0

	for n in (drop_per[0] as Array).size():
		var at_d: Vector2 = Vector2(0.0, 4.0) + (drop_per[0][n] as Vector2)
		var room: float = absf(at_d.y - 9.0) - 1.5 - 1.9 - 0.5

		if room < float(drop_per[2][n]) - 0.001 or not is_equal_approx(float(drop_per[1][n]), 0.3):
			drop_bad += 1

	check(not (drop_per[0] as Array).is_empty() and (drop_per[0] as Array).size() < grid_spots.size() and drop_bad == 0, "L1: the drop-off loop beside its road: no sphere reaches the road, smaller spheres near it (%d of %d spots)" % [(drop_per[0] as Array).size(), grid_spots.size()])
	# Refused: too steep for an 8 m buffer; Pax tries the next spot (the house lot is free again).
	town.ground_height = func(x, _z): return x * 0.6
	var st: Dictionary = {"id": "lp", "jobs": [], "log": [], "inn": {"state": "site", "try": 0}}
	TL.level_lot(town, st, "inn", 0, rect, "the inn", "first")
	check(st["jobs"].is_empty() and int(st["inn"]["try"]) == 1 and str(st["log"].back()).contains("too steep"), "a spot too steep to blend in 8 m is refused: no lot order, the next spot (%s)" % str(st["log"]))
	TL.level_lot(town, st, "inn", 0, rect, "the inn", "first")
	check(st["jobs"].size() == 1 and (st["lot_steep"] as Dictionary).is_empty(), "the next round of tries: a spot already refused as steep is levelled as far as it goes (never stuck)")
	st["jobs"] = []
	TL.level_lot(town, st, "inn", 1, rect, "the inn", "round it once it stands")
	check(st["jobs"].size() == 1, "an early works' pad after its build is never refused (best effort)")
	var steep_hall: Dictionary = {"id": "lp", "jobs": [], "log": [], "town_hall": {"state": "site", "try": 0}}
	TL.level_lot(town, steep_hall, "town_hall", 0, rect, "the town hall", "first")
	check(steep_hall["jobs"].size() == 1 and int(steep_hall["town_hall"]["try"]) == 0, "the hall's fixed place is never refused as too steep: levelled as far as it goes (Lane B 43750273: a town on a hill got no hall)")
	town.ground_height = func(x, _z): return x * 0.1
	var tr_items = TreeItems.new()
	town.items = tr_items
	tr_items.trees = [[Vector3(5.0, 0.0, 0.0), "oak"]]   # inside the box: cleared first, not kept
	var tt: Dictionary = {"id": "lp", "jobs": [], "log": [], "inn": {"state": "site", "try": 0}}
	TL.level_lot(town, tt, "inn", 0, rect, "the inn", "first")
	tr_items.trees = [[Vector3(6.3, 0.0, 0.0), "oak"]]   # 0.3 m outside the box: kept, the box patch beside it leaves its foot
	var by_tree: Array = TL.spot_plan(town, tt, {"id": "lp_inn_lot0", "kind": "lot", "rect": rect, "y": 0.0, "patch_y": 0.0}, [4.0, 0.0], grid_spots)
	var foot: int = 0

	for n in (by_tree[0] as Array).size():
		var r_t: float = float(by_tree[2][n]) if not (by_tree[2] as Array).is_empty() else 2.5

		if (Vector2(4.0, 0.0) + (by_tree[0][n] as Vector2)).distance_to(Vector2(6.3, 0.0)) - 0.5 < r_t + 0.5 - 0.001:
			foot += 1

	check(tt["jobs"].size() == 1 and foot == 0, "a tree in the box does not refuse the spot (its trees are cleared first); a box patch leaves a trunk's foot past the edge (%d)" % foot)
	town.items = was_items
	var yd: Dictionary = {"id": "lp", "jobs": [], "yard": {"x": 14.0, "z": 0.0, "dir": 0.0, "half_l": 4.0, "half_w": 4.0}}
	check(is_nan(TL.ring_want(town, yd, lot_t, Vector2(12.0, 0.0), 1.2)), "the work yard keeps its own levelling: no buffer or repair spot in it")
	# Repair 6: a lot levelled the old way (the flat 10 m pad that ran out to the road) blends into the land again, once.
	town.ground_height = func(x, _z): return x * 0.1
	var rp: Dictionary = {"id": "lp", "log": [], "jobs": [{"id": "lp_inn_lot0", "kind": "lot", "rect": rect, "y": 0.0, "state": "done", "prio": 425}, {"id": "lp_farm_lot0", "kind": "lot", "rect": rect.merged({"x": 60.0}, true), "state": "done"}, {"id": "lp_mill_lot0", "kind": "lot", "rect": rect.merged({"x": -60.0}, true)}]}
	TL.relevel_lots(town, rp)
	TL.relevel_lots(town, rp)
	var mends: Array = (rp["jobs"] as Array).filter(func(j): return j.has("of"))
	check(mends.size() == 1 and str(mends[0]["of"]) == "lp_inn_lot0" and int(mends[0]["rows"]) == 0 and int(mends[0]["prio"]) == 480 and TownScript.BuildOrder.works_of(rp, mends[0]) == "" and (mends[0]["patches"] as Array).all(func(p): return int(p[3]) == 3 and TL.LevelPlan.gap(rect, Vector2(float(p[0]), float(p[1]))) > 0.0),
		"repair 6: one mend order for the done building lot (not the farm's field, not an open lot), ring patches only, no tree rows, once (%d)" % mends.size())
	var far_p: Array = [16.0, 0.0, 0.0, 3]
	var far_per: Array = TL.spot_plan(town, rp, mends[0], far_p, grid_spots) if not mends.is_empty() else [[], [], []]
	var back: bool = not (far_per[0] as Array).is_empty()

	for n in (far_per[0] as Array).size():
		var at_f: Vector2 = Vector2(16.0, 0.0) + (far_per[0][n] as Vector2)
		back = back and is_equal_approx(float(far_per[1][n]), at_f.x * 0.1)

	var near_per: Array = TL.spot_plan(town, rp, mends[0], [8.0, 0.0, 0.0, 3], grid_spots) if not mends.is_empty() else [[], [], []]
	check((near_per[0] as Array).size() == 20, "repair 6: next to the box the buffer is re-blended too (its own lot's rect is not kept; %d spots)" % (near_per[0] as Array).size())
	town.items = tr_items
	tr_items.trees = [[Vector3(6.3, 0.0, 0.0), "oak"]]
	var edge_t: Dictionary = {"id": "lp", "jobs": [], "log": [], "inn": {"state": "site", "try": 0}}
	TL.level_lot(town, edge_t, "inn", 0, rect, "the inn", "first")
	check(edge_t["jobs"].size() == 1, "a trunk 0.3 m outside the box does not refuse the spot (%s)" % str(edge_t["log"]))
	town.items = was_items
	check(back, "repair 6: past the new buffer the old pad goes back to the generated ground (%d spots)" % (far_per[0] as Array).size())
	var pc = PieceItems.new()
	town.items = pc
	pc.top = func(_x, _z): return 0.0   # the old pad is still there
	var still: int = (TL.spot_plan(town, rp, mends[0], far_p, grid_spots)[0] as Array).size() if not mends.is_empty() else 0
	pc.top = func(_x, _z): return 0.9   # changed since (a later lot's buffer, a pit, a player's dig)
	var changed: int = (TL.spot_plan(town, rp, mends[0], far_p, grid_spots)[0] as Array).size() if not mends.is_empty() else -1
	check(still == 25 and changed == 0, "repair 6 mends only ground still at the old pad's height (%d on the pad, %d changed since)" % [still, changed])
	pc.top = func(_x, _z): return 0.0
	pc.boxes = [[Vector2(4.0, 0.0), Vector2(1.5, 1.0), 0.0]]   # the building's own wall, 0.5 m in from the box edge
	var own_n: int = (TL.spot_plan(town, rp, mends[0], [8.0, 0.0, 0.0, 3], grid_spots)[0] as Array).size() if not mends.is_empty() else 0
	check(own_n == 20, "repair 6: the building's own pieces do not flatten its buffer (%d spots of 20)" % own_n)
	pc.top = Callable()
	pc.boxes = [[Vector2(0.0, 0.0), Vector2(1.0, 1.0), 0.0]]   # a player's piece under the new lot's box
	var under: Array = TL.level_patches(town, {"id": "lp", "jobs": [], "log": []}, "inn", rect)
	check(not bool(under[2]) and str(under[3]) == "kept", "a placed piece under the lot's box refuses the spot as kept (%s)" % str(under[3]))
	var camp_t: Dictionary = {"id": "lp", "jobs": [], "log": [], "camp": {"state": "done"}, "centre": {"stone": [0.0, 0.0]}}
	pc.boxes = [[Vector2(0.0, 0.0), Vector2(0.5, 0.5), 0.0], [Vector2(4.6, 0.0), Vector2(1.0, 0.25), 0.0]]   # the camp fire and a bench of its ring
	check(bool(TL.level_patches(town, camp_t, "pavilion", rect)[2]), "the camp's fire and benches do not refuse the pavilion's spot (it goes over the fire)")
	var camp_per: Array = TL.spot_plan(town, camp_t, {"id": "lp_pavilion_lot0", "kind": "lot", "rect": rect, "y": 0.0, "patch_y": 0.0}, [2.0, 0.0], grid_spots)
	check((camp_per[0] as Array).is_empty(), "the crew never changes the ground under the camp's fire and bench ring (%d spots)" % (camp_per[0] as Array).size())
	check(str(TL.level_patches(town, camp_t, "town_hall", rect)[3]) == "kept", "the camp's pieces still refuse another building over them")
	town.items = was_items
	# A fixed place (the hall, pavilion, job board) refused as kept moves to the nearest free place; never refused without an end (coordinator 2 Jan 2027).
	var hall_t: Dictionary = {"id": "lp", "log": [], "town_hall": {"state": "site", "try": 0}, "jobs": [{"id": "lp_hall_rd", "kind": "road", "a": [-40.0, 0.0], "b": [40.0, 0.0], "lanes": [0.0]}]}
	TL.level_lot(town, hall_t, "town_hall", 0, rect, "the town hall", "first")
	var shift: Vector2 = TL.spot_shift(hall_t, "town_hall", 0)
	var moved: Dictionary = rect.merged({"x": shift.x, "z": shift.y}, true)
	check((hall_t["jobs"] as Array).size() == 1 and shift.length() > 0.0 and absf(shift.y) >= 6.9 and bool(TL.level_patches(town, hall_t, "town_hall", moved)[2]) and int(hall_t["town_hall"]["try"]) == 0,
		"a road through the hall's box: Pax moves the hall to the nearest free place that passes (%s; %s)" % [str(shift), str(hall_t["log"].back())])
	TL.level_lot(town, hall_t, "town_hall", 0, moved, "the town hall", "first")
	check((hall_t["jobs"] as Array).size() == 2 and str(hall_t["jobs"].back()["id"]) == "lp_town_hall_lot0", "at the moved place the hall's lot is laid")
	var pit_t: Dictionary = {"id": "lp", "log": [], "town_hall": {"state": "site", "try": 0}, "jobs": [hall_t["jobs"][0]], "pits": [{"box": [-20.0, 20.0, 5.0, 30.0]}]}
	TL.level_lot(town, pit_t, "town_hall", 0, rect, "the town hall", "first")
	check(TL.spot_shift(pit_t, "town_hall", 0).y < 0.0, "the hall's move skips a place another lot or a pit holds (%s)" % str(TL.spot_shift(pit_t, "town_hall", 0)))
	var ps_t: Dictionary = {"id": "lp", "jobs": [], "log": [], "lots": [], "centre": {"stone": [0.0, 0.0], "dir": 0.0, "hall_site": [30.0, 0.0], "half_m": 10.0}}
	var ps0: Dictionary = town._plan_spot(ps_t, "town_hall", 0)
	ps_t["lot_shift"] = {"town_hall": {"0": [0.0, 40.0]}}   # far enough that a yaw from the moved middle would turn (270 -> 180)
	var ps1: Dictionary = town._plan_spot(ps_t, "town_hall", 0)
	check(not ps0.is_empty() and int(ps1["yaw"]) == int(ps0["yaw"]) and is_equal_approx(float(ps1["rect"]["dir"]), float(ps0["rect"]["dir"])) and (ps1["anchor"] as Vector2).is_equal_approx(ps0["anchor"] + Vector2(0.0, 40.0))
		and is_equal_approx(float(ps1["rect"]["z"]), float(ps0["rect"]["z"]) + 40.0) and is_equal_approx(float(ps1["rect"]["x"]), float(ps0["rect"]["x"])), "a moved fixed place keeps its turn: the plan's anchor and lot box move by the shift alone (%s -> %s)" % [str(ps0), str(ps1)])
	town.water_depth = func(_p): return 1.0   # no free place anywhere near
	var wet_t: Dictionary = {"id": "lp", "log": [], "town_hall": {"state": "site", "try": 0}, "jobs": []}
	TL.level_lot(town, wet_t, "town_hall", 0, rect, "the town hall", "first")
	check((wet_t["jobs"] as Array).size() == 1 and str(wet_t["log"][0][2] if wet_t["log"][0] is Array else wet_t["log"][0]).contains("no free place"), "no free place near: the hall's lot is laid best effort, never refused without an end (%s)" % str(wet_t["log"]))
	town.water_depth = Callable()


# Live repair 5 (Dave 27 Dec 2026, live 15950: plans laid over the roads; "Really Pax should choose the town hall location").
func _test_road_lot_repair() -> void:
	var town = _make()[0]
	var fake = FakeItems.new()
	town.items = fake
	check(town.admin_act("admin", Vector3(1000.0, 0.0, 1000.0)).begins_with("Town flag planted") and town.admin_act("admin", Vector3(1020.0, 0.0, 1010.0)).contains("Pax picks the town hall site") and town.towns[0]["hall"] == null,
		"an admin press before Pax has his centre no longer sets the hall")
	var on_road: Dictionary = {"x": 0.0, "z": 5.0, "dir": 0.0, "half_l": 6.0, "half_w": 4.0}
	var t: Dictionary = {"id": "rp", "staff": [], "lots": [], "hall": {"x": 50.0, "z": 50.0}, "centre": {"hall_site": [80.0, 0.0]}, "log": [],
		"jobs": [{"id": "rp_fresh_1", "kind": "road", "a": [-60.0, 0.0], "b": [60.0, 0.0]},
			{"id": "rp_inn_lot0", "kind": "lot", "rect": on_road, "state": "done"}, {"id": "rp_inn_build", "kind": "build", "works": "inn", "site": 901, "sites": [[902, 0.0, 5.0, 10.0]], "built_n": 0},
			{"id": "rp_temple_lot0", "kind": "lot", "rect": on_road.merged({"x": 30.0}, true), "state": "done"}, {"id": "rp_temple_build", "kind": "build", "works": "temple", "site": 911, "sites": [], "built_n": 1},
			{"id": "rp_blacksmith_lot1", "kind": "lot", "rect": on_road.merged({"x": -30.0, "z": 30.0}, true)}],
		"inn": {"state": "build", "id": 901}, "temple": {"state": "build", "id": 911}, "blacksmith": {"state": "site", "try": 1}}
	TownScript.TownLots.repair_road_lots(town, t)
	var ids: Array = t["jobs"].map(func(j): return str(j["id"]))
	check(fake.sites_off == [901, 902] and str(t["inn"]["state"]) == "site" and int(t["inn"]["try"]) == 0 and not ids.has("rp_inn_build") and not ids.has("rp_inn_lot0"),
		"the inn's unbuilt plan over the road comes off: its sites, build and lot orders; Pax plans it again (%s, %s)" % [str(fake.sites_off), str(t["inn"])])
	check(ids.has("rp_temple_build") and str(t["temple"]["state"]) == "build", "the temple over the road has a piece built: it stays")
	check(ids.has("rp_blacksmith_lot1") and str(t["blacksmith"]["state"]) == "site", "the blacksmith's lot 30 m off the road stays")
	check(is_equal_approx(float(t["hall"]["x"]), 80.0) and is_equal_approx(float(t["hall"]["z"]), 0.0), "the admin's hall spot moves to Pax's hall site (%s)" % str(t["hall"]))
	fake.sites_off.clear()
	t["inn"] = {"state": "build", "id": 901}
	t["jobs"].append({"id": "rp_inn_lot1", "kind": "lot", "rect": on_road})
	TownScript.TownLots.repair_road_lots(town, t)
	check(fake.sites_off.is_empty() and str(t["inn"]["state"]) == "build", "the repair runs once (repair_v5)")


# Building crews after River Rd and staggered days off (coordinator picks 27 Dec 2026 under Dave's goal "let the town grow, and build the
# buildings it needs by itself"; Lane A 702c4c02: only the smithy and smelter stood by day 7, days 5 and 6 stopped the whole town).
# The harvest's orders are laid out when the harvest can start (coordinator 28 Dec 2026, Lane A 7873c876: 122 log, 122 cart and 141 haul
# orders stood open on the board for 7 days behind Mountain Rd).
func _test_harvest_orders_later() -> void:
	var town = _make()[0]
	var HO := preload("res://src/stream/town_harvest_orders.gd")
	var fresh: Dictionary = {"id": "ho_fresh_1", "kind": "road", "lanes": [-1.0, 1.0], "a": [0.0, 0.0], "b": [25.0, 0.0], "state": "done", "after": [], "workers": [], "n": 2, "i": 0, "prio": 101}
	var mtn: Dictionary = {"id": "ho_mountain_1", "kind": "road", "lanes": [-1.0, 1.0], "a": [25.0, 0.0], "b": [50.0, 0.0], "state": "open", "after": [], "workers": [], "n": 2, "i": 0, "prio": 201}
	var t: Dictionary = {"id": "ho", "x": 0.0, "z": 0.0, "log": [], "staff": [], "yard": {"x": 0.0, "z": 0.0}, "jobs": [fresh, mtn]}
	town._road_hauls(t)
	var hauls: Callable = func(): return (t["jobs"] as Array).filter(func(j): return str(j.get("kind", "")) == "haul").size()
	check(int(hauls.call()) == 2, "the road plan lays a haul a main road piece (%d)" % int(hauls.call()))
	HO.defer(town, t)
	check(HO.later(t) and int(hauls.call()) == 0, "at the end of the roads plan the hauls no one began come off; the harvest's orders wait")
	town.cfg["titles"]["on"] = false
	town._road_hauls(t)
	check(int(hauls.call()) == 0, "while they wait, _road_hauls lays none (the daily and extension calls too)")
	town.cfg["titles"]["on"] = true
	town._road_hauls(t)
	check(int(hauls.call()) == 2, "with job titles the loggers haul at once: _road_hauls lays them again (root-cause R2)")
	(t["jobs"] as Array).assign((t["jobs"] as Array).filter(func(j): return str(j.get("kind", "")) != "haul"))
	check(town._road_stage(t) == "mountain" and not HO.ready(town, t), "Mountain Rd open and workable: still waiting")
	HO.tick(town, t)
	check(HO.later(t) and int(hauls.call()) == 0, "the plan tick lays nothing yet")
	mtn["state"] = "done"
	check(town._road_stage(t) == "mountain" and HO.ready(town, t), "Mountain Rd done: the stage holds at mountain until the orders are laid (the harvest clock starts with its hauls)")
	HO.tick(town, t)
	check(not HO.later(t) and bool(t.get("harvest_laid", false)) and int(hauls.call()) == 2 and town._road_stage(t) != "mountain",
		"the next plan tick lays a haul for each built piece; the harvest goes on (%s)" % town._road_stage(t))
	HO.defer(town, t)
	check(not HO.later(t) and int(hauls.call()) == 2, "once laid, never held again")
	var saved: Dictionary = {"id": "hs", "jobs": [{"id": "hs_fresh_1_haul", "kind": "haul", "state": "open", "i": 0, "workers": []}]}
	check(not HO.later(saved), "a saved town (no lay_later) keeps its orders as they are")
	town.cfg["roads"]["harvest_orders_later"] = false
	var off: Dictionary = {"id": "of", "jobs": [{"id": "of_fresh_1_haul", "kind": "haul", "state": "open", "i": 0, "workers": []}]}
	HO.defer(town, off)
	check(not HO.later(off) and (off["jobs"] as Array).size() == 1, "roads.harvest_orders_later false: the old way")
	town.cfg["roads"]["harvest_orders_later"] = true


func _test_build_crews() -> void:
	var town = _make()[0]
	check(int(town.cfg.get("level_ops", 1)) == 4, "a crew lot step makes a player's Level stroke of edits (ServerItems.LEVEL_MAX_OPS 4), not 1 (NPC same rules)")
	check(float(town.cfg.get("lot_steps_per_hour", 30.0)) >= 100.0, "a lot levels at a player's Level pace, not the 30 default (Lane A 37bcd57a: the smithy pad took 76 hand-hours, levelled d7)")
	var today: int = town._day(town._now())
	var saw: Dictionary = {"id": "bc_saw", "kind": "build", "works": "sawmill", "prio": 438, "after": [], "workers": []}
	var hall_lot: Dictionary = {"id": "bc_town_hall_lot0", "kind": "lot", "prio": 425, "after": [], "workers": []}
	var inn: Dictionary = {"id": "bc_inn", "kind": "build", "works": "inn", "prio": 435, "after": [], "workers": [], "blocked_day": today}
	var pad: Dictionary = {"id": "bc_blacksmith_lot0", "kind": "lot", "prio": 400, "after": [], "workers": [], "pad_of": "blacksmith"}
	var bt: Dictionary = {"id": "bc", "jobs": [pad, inn, hall_lot, saw], "log": [], "staff": [], "sea_go": true, "yard": {"goods": [], "piles": {}}}
	TownScript.BuildOrder.pick_crews(town, bt)
	check(bool(saw.get("crew_now", false)) and not hall_lot.has("crew_now") and not inn.has("crew_now") and not pad.has("crew_now") and TownScript.BuildOrder.crew_wants(town, saw)
		and not town._waits_for_roads(bt, saw), "River Rd done, under 12 staff: one building crew, the sawmill first (the lumber for the hall and inn), no roads hold")
	saw.erase("crew_now")
	TownScript.BuildOrder.pick_crews(town, bt)
	check(not saw.has("crew_now"), "a second look within build_crews.every_h game hours changes nothing (not every tick)")
	bt["staff"] = range(12)
	bt.erase("crews_at")
	TownScript.BuildOrder.pick_crews(town, bt)
	check(bool(saw.get("crew_now", false)) and bool(hall_lot.get("crew_now", false)) and not inn.has("crew_now") and TownScript.BuildOrder.works_of(bt, hall_lot) == "town_hall",
		"12 staff: two crews, then the hall's lot by the ladder; the inn is blocked for goods today: no crew")
	saw["workers"] = ["a", "b"]
	check(not TownScript.BuildOrder.crew_wants(town, saw), "a crew of 2: the rest stay on the road")
	var yard: Dictionary = {"id": "bc_yard1", "kind": "yard", "prio": 300, "after": [], "workers": []}
	var yard_road: Dictionary = {"id": "bc_path1", "kind": "path", "state": "open"}
	bt["jobs"] = [pad, inn, hall_lot, saw, yard, yard_road]
	bt.erase("crews_at")
	TownScript.BuildOrder.pick_crews(town, bt)
	check(not yard.has("crew_now") and not saw.has("crew_now"), "a centre path or the yard's road still open: no crews yet, the yard's none either (river_done)")
	yard_road["state"] = "done"
	bt.erase("crews_at")
	TownScript.BuildOrder.pick_crews(town, bt)
	check(bool(yard.get("crew_now", false)) and bool(saw.get("crew_now", false)) and not hall_lot.has("crew_now") and not town._waits_for_roads(bt, yard),
		"its road built: the work yard gets the first crew, the sawmill the second (Lane A da20ac34: the yard waited for Mountain Rd till day 7)")
	bt["roads_todo"] = ["fresh"]
	bt.erase("crews_at")
	TownScript.BuildOrder.pick_crews(town, bt)
	check(not saw.has("crew_now") and not hall_lot.has("crew_now") and not yard.has("crew_now"), "before River Rd is done: no building crews")
	var mt: Dictionary = {"id": "mt", "jobs": [{"id": "mt_mountain_1", "kind": "road", "lanes": [-1.0, 1.0], "state": "open", "after": [], "workers": []},
		{"id": "mt_yard1", "kind": "yard", "prio": 300, "after": [], "workers": []}, {"id": "mt_sawmill", "kind": "build", "prio": 438, "after": [], "workers": []}], "log": [], "staff": [], "sea_go": true}

	for k in 6:
		town.staff["mt_w%d" % k] = {"id": "mt_w%d" % k, "town": "mt", "role": "worker"}
		mt["staff"].append("mt_w%d" % k)

	TownScript.BuildOrder.pick_crews(town, mt)
	var mt_crew: int = 6 - ceili(6.0 * float(town.cfg.get("build_crews", {}).get("road_share", 0.5)))
	check(town._road_stage(mt) == "mountain" and int(mt["jobs"][1].get("crew_n", 0)) == mt_crew and mt_crew <= 2 and not mt["jobs"][2].has("crew_now") and TownScript.BuildOrder.crew_wants(town, mt["jobs"][1]),
		"Mountain Rd open, 6 workers: the crews take %d at most, the rest stay on the road (Lane A 7873c876: 2-3 road hands built 21 of 119 pieces by d7) (%s)" % [mt_crew, str(mt["jobs"][1])])
	mt["jobs"][1]["workers"] = range(mt_crew).map(func(k): return "mt_w%d" % k)
	check(not TownScript.BuildOrder.crew_wants(town, mt["jobs"][1]), "%d hands on the yard: its crew is full" % mt_crew)

	var mbridge: Dictionary = {"id": "mt_mountain_9", "kind": "build", "bridge": true, "works": "bridge", "state": "open", "after": [], "workers": [], "prio": 209}
	mt["jobs"].append(mbridge)
	mt["jobs"].append({"id": "mt_handcart_build", "kind": "build", "works": "handcart", "prio": 466, "after": [], "workers": []})
	mt["jobs"][1]["state"] = "done"
	mt.erase("crews_at")
	TownScript.BuildOrder.pick_crews(town, mt)
	check(bool(mbridge.get("crew_now", false)) and int(mbridge.get("crew_n", 0)) == int(town.cfg.get("build_crews", {}).get("bridge_crew", 4)) and bool(mt["jobs"][2].get("crew_now", false)),
		"a Mountain Rd bridge gets its own crew past the budget; the sawmill keeps its crew (Lane A 8644956e: the bridge held the road d4-d7)")
	check(TownScript.BuildOrder.take_prio(town, mbridge) > TownScript.BuildOrder.take_prio(town, mt["jobs"][2]), "the bridge crew picks after the building crews (Lane A 656d3011: the hall lot's crew left for the bridge)")
	mt["jobs"][2]["state"] = "done"
	mt.erase("crews_at")
	TownScript.BuildOrder.pick_crews(town, mt)
	check(not (town.cfg.get("build_crews", {}).get("first", []) as Array).has("handcart") or bool(mt["jobs"][4].get("crew_now", false)),
		"the sawmill stands: the handcart is next (Lane A 8644956e: its iron in stock, no hands)")
	var mhall: Dictionary = {"id": "mt_town_hall_lot1", "kind": "lot", "i": 0, "prio": 425, "after": [], "workers": []}
	mt["jobs"].append(mhall)
	mt.erase("crews_at")
	TownScript.BuildOrder.pick_crews(town, mt)
	check(bool(mhall.get("crew_now", false)) and int(mhall.get("crew_n", 0)) >= 1, "the hall lot gets a crew before the lot begins (Lane A 6bcd5350: no crew till d4, levelled d8)")
	check(bool(mt["jobs"][4].get("crew_now", false)) and int(mt["jobs"][4].get("crew_n", 0)) == int(town.cfg.get("build_crews", {}).get("own_crew", {}).get("handcart", 0)) and TownScript.BuildOrder.crew_wants(town, mt["jobs"][4]),
		"and the handcart keeps its own hand past the budget (Lane A 37bcd57a: blueprinted d3, iron in stock, no hand in 7 days) (%s)" % str(mt["jobs"][4]))
	var mfarm: Dictionary = {"id": "mt_farm_lot0", "kind": "lot", "prio": 480, "after": [], "workers": []}
	mt["jobs"].append(mfarm)
	town.staff["mt_w6"] = {"id": "mt_w6", "town": "mt", "role": "worker"}
	mt["staff"].append("mt_w6")   # 7 workers: road_min 4 on Mountain Rd, 3 spare for the handcart, the farm lot and the hall lot
	mt.erase("crews_at")
	TownScript.BuildOrder.pick_crews(town, mt)
	check(bool(mfarm.get("crew_now", false)) and int(mfarm.get("crew_n", 0)) >= 1 and not town._waits_for_roads(mt, mfarm) and bool(mhall.get("crew_now", false)),
		"7 workers: the farm's field lot gets its own hand too, and the hall lot keeps its crew (Lane A 37bcd57a: laid d1, no hand in 7 days) (%s)" % str(mfarm))
	mt["staff"].pop_back()
	mt.erase("crews_at")
	TownScript.BuildOrder.pick_crews(town, mt)
	check(int(mt["jobs"][4].get("crew_n", 0)) + int(mfarm.get("crew_n", 0)) + int(mhall.get("crew_n", 0)) == 6 - int(town.cfg["build_crews"]["road_min"]),
		"6 workers: the own crews and the hall lot share only the hands past Mountain Rd's road_min (reviewer, #3143 0e4cbcf0: own crews came out of the road) (%s, %s, %s)" % [str(mt["jobs"][4]), str(mfarm), str(mhall)])
	# Coordinator pick 28 Dec 2026 (build_crews.own_seat): the Improved smithy keeps 1 road-spare hand before the softwood crew (its iron bands).
	var mseat_bs: Dictionary = {"id": "m3_blacksmithy_build", "kind": "build", "works": "blacksmithy", "prio": 477, "state": "open", "after": [], "workers": []}
	var mseat_soft: Array = [{"id": "m3_soft1", "kind": "log", "softwood": true, "state": "open", "after": [], "workers": []}, {"id": "m3_soft2", "kind": "log", "softwood": true, "state": "open", "after": [], "workers": []}]
	var mseat: Dictionary = {"id": "m3", "jobs": [{"id": "m3_mountain_1", "kind": "road", "lanes": [-1.0, 1.0], "state": "open", "after": [], "workers": []}, mseat_soft[0], mseat_soft[1], mseat_bs], "log": [], "staff": [], "sea_go": true}

	for k in int(town.cfg["build_crews"]["road_min"]) + 2:
		town.staff["mseat_w%d" % k] = {"id": "mseat_w%d" % k, "town": "mseat", "role": "worker"}
		mseat["staff"].append("mseat_w%d" % k)

	TownScript.BuildOrder.pick_crews(town, mseat)
	check(int(town.cfg["build_crews"].get("own_seat", {}).get("blacksmithy", 0)) == 1 and bool(mseat_bs.get("crew_now", false)) and int(mseat_bs.get("crew_n", 0)) == 1
		and mseat_soft.filter(func(j): return bool(j.get("budget_hold", false))).size() == 1,
		"Mountain Rd open, 2 spare hands: the Improved smithy keeps one before the softwood crew; one softwood order waits (%s, %s)" % [str(mseat_bs), str(mseat_soft)])
	var mb_bench: Dictionary = {"id": "mb_carpenter_bench_build", "kind": "build", "works": "carpenter_bench", "prio": 470, "state": "open", "after": [], "workers": []}
	var mb_bs: Dictionary = {"id": "mb_blacksmithy_build", "kind": "build", "works": "blacksmithy", "prio": 477, "state": "open", "after": [], "workers": []}
	var mb: Dictionary = {"id": "mb", "jobs": [{"id": "mb_mountain_1", "kind": "road", "lanes": [-1.0, 1.0], "state": "open", "after": [], "workers": []}, mb_bench, mb_bs], "log": [], "staff": [], "sea_go": true}

	for k in int(town.cfg["build_crews"]["road_min"]) + 1:
		town.staff["mb_w%d" % k] = {"id": "mb_w%d" % k, "town": "mb", "role": "worker"}
		mb["staff"].append("mb_w%d" % k)

	TownScript.BuildOrder.pick_crews(town, mb)
	check(int(mb_bs.get("crew_n", 0)) == 1 and not mb_bench.has("crew_now"), "1 spare hand, the bench's order first on the board: the Improved smithy's seat still comes first (its iron bands go into the wheels) (%s, %s)" % [str(mb_bs), str(mb_bench)])
	var m2pad: Dictionary = {"id": "m2_blacksmith_lot0", "kind": "lot", "pad_of": "blacksmith", "state": "open", "after": [], "workers": []}
	var m2saw: Dictionary = {"id": "m2_sawmill", "kind": "build", "prio": 438, "state": "open", "after": [], "workers": []}
	var m2hall: Dictionary = {"id": "m2_town_hall_lot0", "kind": "lot", "i": 40, "prio": 425, "state": "open", "after": [], "workers": []}
	var m2: Dictionary = {"id": "m2", "jobs": [{"id": "m2_mountain_1", "kind": "road", "lanes": [-1.0, 1.0], "state": "open", "after": [], "workers": []}, m2pad, m2hall, m2saw], "log": [], "staff": [], "sea_go": true}

	for k in 5:
		town.staff["m2_w%d" % k] = {"id": "m2_w%d" % k, "town": "m2", "role": "worker"}
		m2["staff"].append("m2_w%d" % k)

	TownScript.BuildOrder.pick_crews(town, m2)
	var m2road: int = ceili(5.0 * float(town.cfg.get("build_crews", {}).get("road_share", 0.5)))
	check(int(m2pad.get("crew_n", -1)) == 0 and bool(m2pad.get("budget_hold", false)) and int(m2saw.get("crew_n", 0)) == 1 and not m2hall.has("crew_now"),
		"Mountain Rd open, 5 workers: the one hand past road_min goes to the sawmill; the smithy pad waits (coordinator 28 Dec 2026: the sawmill matters more for the hall; Lane A 7873c876) (%s, %s)" % [str(m2pad), str(m2saw)])
	check(int(m2.get("hands_short", 0)) == int(town.cfg["works"]["blacksmith"].get("pad_crew", 1)) + int(town.cfg["build_crews"].get("crew", 2)) - 1,
		"the pad's pad_crew and the sawmill crew's missing hand count as hands short: Tom hires for them (Lane A 4a0f89ca) (%d)" % int(m2.get("hands_short", 0)))
	var m2haul: Dictionary = {"id": "m2_haul1", "kind": "haul", "prio": 403, "state": "open", "after": [], "workers": []}
	m2["jobs"].append(m2haul)
	m2.erase("crews_at")
	TownScript.BuildOrder.pick_crews(town, m2)
	check(5 - m2road <= 1 and bool(m2haul.get("budget_hold", false)) and town._waits_for_roads(m2, m2haul),
		"the pad holds the budget: the yard road's log haul waits and takes no road hand (Lane A 37bcd57a: road 2 of 5 on d3) (%s)" % str(m2haul))
	m2pad["state"] = "done"
	m2.erase("crews_at")
	TownScript.BuildOrder.pick_crews(town, m2)
	check(bool(m2haul.get("budget_hold", false)) and int(m2saw.get("crew_n", 0)) == 1, "the pad done, 5 workers: the one hand past road_min stays with the sawmill (its seat comes first); the haul still waits (%s)" % str(m2haul))
	m2haul["state"] = "done"
	m2.erase("crews_at")
	TownScript.BuildOrder.pick_crews(town, m2)
	check(int(m2saw.get("crew_n", 0)) == clampi(5 - m2road, 1, 2) and not m2hall.has("crew_now"), "the pad done: the sawmill's crew before the begun hall lot (Lane A 7873c876: the sawmill stopped d4 and never stood) (%s)" % str(m2hall))
	for k in range(5, 8):
		town.staff["m2_w%d" % k] = {"id": "m2_w%d" % k, "town": "m2", "role": "worker"}
		m2["staff"].append("m2_w%d" % k)

	m2saw["state"] = "done"
	m2.erase("crews_at")
	TownScript.BuildOrder.pick_crews(town, m2)
	check(int(m2hall.get("crew_n", 0)) == 4, "8 workers, the sawmill stands: the hall lot gets 4 hands, Mountain Rd keeps 4 (at least road_min 3) (%s)" % str(m2hall))
	m2["jobs"].append({"id": "m2_soft_log1", "kind": "log", "softwood": true, "state": "open", "after": [], "workers": []})
	m2["jobs"].append({"id": "m2_soft_log2", "kind": "log", "softwood": true, "state": "open", "after": [], "workers": []})
	m2.erase("crews_at")
	TownScript.BuildOrder.pick_crews(town, m2)
	check(int(m2hall.get("crew_n", 0)) == 8 - int(town.cfg["build_crews"]["road_min"]) - 2, "and 2 softwood orders open: their 2 hands come from the hall's, Mountain Rd keeps road_min (%s)" % str(m2hall))
	var m3saw: Dictionary = {"id": "m3_sawmill", "kind": "build", "prio": 438, "state": "open", "after": [], "workers": []}
	var m3hall: Dictionary = {"id": "m3_town_hall_lot0", "kind": "lot", "i": 29, "prio": 425, "state": "open", "after": [], "workers": []}
	var m3: Dictionary = {"id": "m3", "jobs": [{"id": "m3_mountain_1", "kind": "road", "lanes": [-1.0, 1.0], "state": "open", "after": [], "workers": []}, m3hall, m3saw], "log": [], "staff": [], "sea_go": true}

	for k in 4:
		m3["jobs"].append({"id": "m3_soft_log%d" % k, "kind": "log", "softwood": true, "state": "open", "after": [], "workers": []})

	for k in 12:
		town.staff["m3_w%d" % k] = {"id": "m3_w%d" % k, "town": "m3", "role": "worker"}
		m3["staff"].append("m3_w%d" % k)

	TownScript.BuildOrder.pick_crews(town, m3)
	check(int(m3saw.get("crew_n", 0)) >= 1 and int(m3hall.get("crew_n", 0)) >= 1, "4 softwood orders take the budget: the sawmill and the begun hall lot keep 1 hand each (Lane A 37bcd57a: the hall lot stopped d4 at 29 of 156) (%s, %s)" % [str(m3saw), str(m3hall)])
	# 21-day run 98ef17af (coordinator 30 Dec 2026, build_crews.hall_lot_seat): once the sawmill stands, the hall lot keeps a hand before the pad and the softwood crew.
	var m4hall: Dictionary = {"id": "m4_town_hall_lot0", "kind": "lot", "i": 0, "prio": 425, "state": "open", "after": [], "workers": []}
	var m4pad: Dictionary = {"id": "m4_blacksmith_lot0", "kind": "lot", "prio": 400, "state": "open", "after": [], "workers": [], "pad_of": "blacksmith"}
	var m4: Dictionary = {"id": "m4", "jobs": [{"id": "m4_mountain_1", "kind": "road", "lanes": [-1.0, 1.0], "state": "open", "after": [], "workers": []},
		{"id": "m4_sawmill", "kind": "build", "prio": 438, "state": "done", "after": [], "workers": []}, m4pad, m4hall,
		{"id": "m4_soft_log0", "kind": "log", "softwood": true, "state": "open", "after": [], "workers": []}], "log": [], "staff": [], "sea_go": true}

	for k in int(town.cfg["build_crews"]["road_min"]) + 1:
		town.staff["m4_w%d" % k] = {"id": "m4_w%d" % k, "town": "m4", "role": "worker"}
		m4["staff"].append("m4_w%d" % k)

	TownScript.BuildOrder.pick_crews(town, m4)
	check(int(town.cfg["build_crews"].get("hall_lot_seat", 0)) == 1 and town._road_stage(m4) == "mountain" and int(m4hall.get("crew_n", 0)) == 1 and int(m4pad.get("crew_n", 0)) == 0 and bool(m4["jobs"][4].get("budget_hold", false)),
		"Mountain Rd open, the sawmill stands, 1 hand past road_min: the hall lot takes it; the pad and the softwood crew wait (21-day run 98ef17af: hall lot no hand d2-d7) (%s, %s)" % [str(m4hall), str(m4pad)])
	check(int(town.cfg["build_crews"].get("own_seat", {}).get("carpenter_bench", 0)) == 1, "the carpenter's bench keeps 1 road-spare hand too (the handcart's wheels and axle)")
	var hb_hall: Dictionary = {"id": "hb_town_hall_build", "kind": "build", "works": "town_hall", "prio": 430, "state": "open", "after": [], "workers": []}
	var hb_inn: Dictionary = {"id": "hb_inn_lot0", "kind": "lot", "prio": 430, "state": "open", "after": [], "workers": []}
	var hb: Dictionary = {"id": "hb", "jobs": [{"id": "hb_sawmill", "kind": "build", "works": "sawmill", "state": "done", "after": [], "workers": []}, hb_inn, hb_hall], "log": [], "staff": range(20), "sea_go": true}
	TownScript.BuildOrder.pick_crews(town, hb)
	check(town._road_stage(hb) != "mountain" and int(hb_hall.get("crew_n", 0)) == int(town.cfg["build_crews"].get("hall_build_crew", 6)) and not hb_inn.has("crew_now"),
		"Mountain Rd done, the sawmill stands: the hall's sites get hall_build_crew hands and the only building crew; the inn waits (Lane A d23e9ba4: 2 hands, the inn took the rest, hall 81 of 642 by d21) (%s, %s)" % [str(hb_hall), str(hb_inn)])
	check(int(hb.get("hands_short", -1)) == int(hb_hall.get("crew_n", 0)), "no worker on staff: the hall's %d hands count as short, so hire by need goes on past Mountain Rd (coordinator 29 Dec 2026) (%s)" % [int(hb_hall.get("crew_n", 0)), str(hb.get("hands_short"))])
	# Part 4 B1 (TOWN_HALL_TO_DAY21_PART4; coordinator 1 Jan 2027): the hall stands, the inn (661 pieces, a big building) gets the hall's crew,
	# the warehouse (204) keeps crew 2; the big crew leaves big_keep workers for felling and hauls, and with fewer hands takes what there is.
	# An old saved town (the hall built, the inn laid, no crew keys) gets it at the next crew pick, with no reset.
	var bc4: Dictionary = town.cfg["build_crews"]
	var b4_inn: Dictionary = {"id": "b4_inn_build", "kind": "build", "works": "inn", "prio": 435, "state": "open", "after": [], "workers": []}
	var b4_wh: Dictionary = {"id": "b4_warehouse_build", "kind": "build", "works": "warehouse", "prio": 445, "state": "open", "after": [], "workers": []}
	var b4_ids: Array = []

	for k in 14:
		town.staff["b4_s%d" % k] = {"id": "b4_s%d" % k, "town": "b4", "role": "worker" if k < 8 else "gatherer"}
		b4_ids.append("b4_s%d" % k)

	var b4: Dictionary = {"id": "b4", "jobs": [{"id": "b4_sawmill", "kind": "build", "works": "sawmill", "state": "done", "after": [], "workers": []}, b4_inn, b4_wh],
		"log": [], "staff": b4_ids, "sea_go": true, "works": ["town_hall", "sawmill"], "town_hall": {"state": "built"}}
	TownScript.BuildOrder.pick_crews(town, b4)
	check(TownScript.BuildOrder.big_works(town, "inn") and not TownScript.BuildOrder.big_works(town, "warehouse") and int(bc4.get("big_sites", 0)) == 300,
		"the inn is a big building (%d pieces), the warehouse is not" % town._plan_pieces(str(town.cfg["works"]["inn"]["plan"])).size())
	check(int(b4_inn.get("crew_n", 0)) == int(bc4["hall_build_crew"]) and int(b4_inn.get("crew_cap", 0)) == 8 - int(bc4["big_keep"]) and int(b4_wh.get("crew_n", 0)) == int(bc4["crew"]) and not b4_wh.has("crew_cap"),
		"8 workers: the inn's crew is the hall's 6 (it takes at most 8 - big_keep 2), the warehouse crew 2 (%s, %s)" % [str(b4_inn), str(b4_wh)])

	for k in range(3, 8):
		town.staff["b4_s%d" % k]["role"] = "gatherer"   # 3 workers left

	b4.erase("crews_at")
	TownScript.BuildOrder.pick_crews(town, b4)
	check(int(b4_inn.get("crew_n", 0)) == int(bc4["hall_build_crew"]) and int(b4_inn.get("crew_cap", 0)) == int(bc4["crew"]) and int(b4.get("hands_short", 0)) > 0,
		"3 workers: the inn still wants 6 (hire by need: %d short) but takes at most 2 now, so 1 worker still fells and hauls (%s)" % [int(b4.get("hands_short", 0)), str(b4_inn)])
	b4_inn["workers"] = ["b4_s0"]
	check(TownScript.BuildOrder.crew_wants(town, b4_inn), "1 builder on it: the inn takes the next worker and does not wait for 6")
	b4_inn["workers"] = ["b4_s0", "b4_s1"]
	check(not TownScript.BuildOrder.crew_wants(town, b4_inn), "2 builders on it with 3 workers: the third stays free for felling and hauls (big_keep)")
	b4_inn["workers"] = []
	check((b4["log"] as Array).filter(func(l): return str(l[2]).begins_with("big crew day")).size() == 1, "one \"big crew day\" line a game day for the long-run pass lines (%s)" % str(b4["log"]))
	b4["works"].append("inn")   # the inn's structure stands: its fittings order keeps crew 2, the big crew is free
	b4.erase("crews_at")
	TownScript.BuildOrder.pick_crews(town, b4)
	check(int(b4_inn.get("crew_n", 0)) == int(bc4["crew"]) and not b4_inn.has("crew_cap"), "the inn stands: its fittings get crew 2, not 6 (R-NPC-TOWN-BUILD-PARTS) (%s)" % str(b4_inn))

	for k in 8:
		town.staff["hb_w%d" % k] = {"id": "hb_w%d" % k, "town": "hb", "role": "worker"}

	# Coordinator picks 1 Jan 2027 (Lane A 28f70c68): the wagon after the hall unless the sites run short for want of carrying; the morning tools
	# order is Tom's and Pax's once the sawmill stands, one worker only while someone is short of a tool.
	var hall_p: int = int(town.cfg["works"]["town_hall"]["prio"])
	var tw_wagon: Dictionary = {"id": "tw_wagon_build", "kind": "build", "works": "wagon", "prio": 420, "state": "open", "after": [], "workers": []}
	var tw: Dictionary = {"id": "tw", "jobs": [tw_wagon], "log": [], "staff": [], "sea_go": true, "town_hall": {"state": "site"}}
	TownScript.BuildOrder.pick_crews(town, tw)
	check(TownScript.BuildOrder.take_prio(town, tw_wagon) == hall_p + 1, "the hall not built: the wagon goes after it (%d)" % TownScript.BuildOrder.take_prio(town, tw_wagon))
	tw["wagon_short"] = [town._day(town._now())]
	tw.erase("crews_at")
	TownScript.BuildOrder.pick_crews(town, tw)
	check(not bool(tw_wagon.get("after_hall", true)) and TownScript.BuildOrder.take_prio(town, tw_wagon) < hall_p, "the sites ran short for want of carrying (wagon_short): the wagon comes forward (%d)" % TownScript.BuildOrder.take_prio(town, tw_wagon))
	tw["wagon_short"] = [town._day(town._now()) - 10]
	tw.erase("crews_at")
	TownScript.BuildOrder.pick_crews(town, tw)
	check(TownScript.BuildOrder.take_prio(town, tw_wagon) == hall_p + 1, "a short day long ago: the wagon after the hall again")
	tw["wagon_short"] = []
	tw["town_hall"]["state"] = "built"
	tw.erase("crews_at")
	TownScript.BuildOrder.pick_crews(town, tw)
	check(not bool(tw_wagon.get("after_hall", true)) and TownScript.BuildOrder.take_prio(town, tw_wagon) < hall_p, "the hall built: the wagon at its own prio")
	check(TownScript.BuildOrder.take_prio(town, {"id": "tw2_wagon2_build", "kind": "build", "works": "wagon2", "prio": 420}) == hall_p + 1, "a new wagon order, not yet seen by pick_crews: after the hall")
	var tt_tools: Dictionary = {"id": "tt_tools", "kind": "tools", "state": "claimed", "workers": [], "after": []}
	var tt: Dictionary = {"id": "tt", "jobs": [tt_tools], "log": [], "staff": ["tt_a", "tt_b"], "works": []}
	town.staff["tt_a"] = {"id": "tt_a", "town": "tt", "role": "worker", "name": "A", "tools": []}
	town.staff["tt_b"] = {"id": "tt_b", "town": "tt", "role": "worker", "name": "B", "tools": []}
	check(not TownScript.BuildOrder.tools_off(town, tt, town.staff["tt_a"], tt_tools), "no sawmill yet: every worker makes the morning tools")
	tt["works"] = ["sawmill"]
	check(town._tools_wanted(tt).values().any(func(n): return int(n) > 0), "(the two workers have no tools)")
	check(not TownScript.BuildOrder.tools_off(town, tt, town.staff["tt_a"], tt_tools), "the sawmill stands, a worker short of a tool: one worker still makes tools")
	tt_tools["workers"] = ["tt_a", "tt_b"]
	check(TownScript.BuildOrder.tools_off(town, tt, town.staff["tt_b"], tt_tools) and tt_tools["workers"] == ["tt_a"], "a second worker puts the tools order down (%s)" % str(tt_tools["workers"]))
	for k in ["tt_a", "tt_b"]:
		for cls in town._role_classes("worker"):
			for _n in int(town.cfg["tools"].get("keep", 2)):
				town.staff[k]["tools"].append({"id": "stone_axe", "class": cls, "uses": 50.0})

	check(TownScript.BuildOrder.tools_off(town, tt, town.staff["tt_a"], tt_tools) and tt_tools["workers"].is_empty(), "nobody short of a tool: the worker leaves the tools to Tom and Pax (%s)" % str(tt_tools["workers"]))
	town.staff["tt_a"]["tools"] = (town.staff["tt_a"]["tools"] as Array).filter(func(tool): return str(tool["class"]) != "shovel")
	check(TownScript.BuildOrder.tools_off(town, tt, town.staff["tt_a"], tt_tools), "short only of a shovel, which this order does not make: he still leaves it")
	town.staff["tt_a"]["broke_day"] = town._day(town._now())
	check(not TownScript.BuildOrder.tools_off(town, tt, town.staff["tt_a"], tt_tools), "an unpaid day (no coin for his wage): he keeps the tools order for the sales")
	check(not TownScript.BuildOrder.tools_off(town, tt, {"id": "tt_tom", "role": "manager"}, tt_tools), "Tom keeps the morning tools")
	# NPC same rules (Dave 23 Dec 2026): a felling or mining blow already has its tool's material (_wood_rate, _rock_rate), so the tier adds no pace
	# (a player's swing is the same with a bronze axe; its blows do more). Other tools keep the tier pace.
	var tier_items = town.items
	town.items = FakeItems.new()
	town.items.table = TierTable.new()
	var tier_rec: Dictionary = {"id": "tier_w", "role": "worker", "tools": [{"id": "bronze_axe", "class": "axe", "uses": 10.0}, {"id": "bronze_pickaxe", "class": "pick", "uses": 10.0}, {"id": "copper_hoe", "class": "hoe", "uses": 10.0}]}
	check(is_equal_approx(town._speed(tier_rec, "log"), TownScript.NpcSkills.factor(town, tier_rec, "log")) and is_equal_approx(town._speed(tier_rec, "mine"), TownScript.NpcSkills.factor(town, tier_rec, "mine")),
		"a bronze axe or pick: no tier pace on top of the blow's material (%.2f, %.2f)" % [town._speed(tier_rec, "log"), town._speed(tier_rec, "mine")])
	check(town._speed(tier_rec, "road") > TownScript.NpcSkills.factor(town, tier_rec, "road"), "a better hoe still works faster on a road (%.2f)" % town._speed(tier_rec, "road"))
	town.items = tier_items
	town.staff.erase("tt_a")
	town.staff.erase("tt_b")

	hb["staff"] = range(8).map(func(k): return "hb_w%d" % k)
	hb.erase("crews_at")
	TownScript.BuildOrder.pick_crews(town, hb)
	check(int(hb.get("hands_short", -1)) == 0, "8 workers for the hall's 6: none short (%s)" % str(hb.get("hands_short")))
	hb["town_hall"] = {"state": "built"}   # its structure stands; its fittings wait for goods (town_fit.gd stands)
	hb.erase("crews_at")

	for j in [hb_hall, hb_inn]:
		for key in ["crew_now", "crew_n"]:
			j.erase(key)

	TownScript.BuildOrder.pick_crews(town, hb)
	check(bool(hb_inn.get("crew_now", false)), "the hall's structure stands: it no longer takes the building crews alone; the inn gets a crew (R-NPC-TOWN-BUILD-PARTS) (%s, %s)" % [str(hb_hall), str(hb_inn)])
	hb.erase("town_hall")

	# The buyer (review #3135): Tom on his work day; on his day off the Store Master; both off: Pax.
	var bt2: Dictionary = {"id": "by", "staff": ["by_tom", "by_keep", "by_pax"]}
	town.staff["by_tom"] = {"id": "by_tom", "town": "by", "role": "manager"}
	town.staff["by_keep"] = {"id": "by_keep", "town": "by", "role": "keeper"}
	town.staff["by_pax"] = {"id": "by_pax", "town": "by", "role": "planner"}
	var Week := preload("res://src/stream/town_week.gd")
	var bday: int = town._day(town._now())

	for k in ["by_tom", "by_keep", "by_pax"]:
		town.staff[k]["paid_day"] = bday

	check(Week.buyer(town, bt2, town.staff["by_tom"]) and not Week.buyer(town, bt2, town.staff["by_keep"]) and not Week.buyer(town, bt2, town.staff["by_pax"]), "Tom works today: he buys, no backup")
	town.staff["by_tom"]["paid_day"] = bday - 1
	check(not Week.buyer(town, bt2, town.staff["by_tom"]) and Week.buyer(town, bt2, town.staff["by_keep"]) and not Week.buyer(town, bt2, town.staff["by_pax"]), "Tom's day off: the Store Master walks the round")
	town.staff["by_keep"]["paid_day"] = bday - 1
	check(Week.buyer(town, bt2, town.staff["by_pax"]) == (town.cfg.get("buy_backup", []) as Array).has("planner"), "Tom and the Store Master off: Pax walks it")

	for k in 6:
		town.staff.erase("mt_w%d" % k)

	for k in ["by_tom", "by_keep", "by_pax"]:
		town.staff.erase(k)

	check((town.cfg.get("fit_later", []) as Array).has("metal_window"), "town.json: metal windows are fitted later, Tom never buys them (coordinator 27 Dec 2026; review #3137)")
	check(TownScript.BuildOrder.works_of(bt, {"id": "bc_sawmill", "kind": "build"}) == "sawmill", "the sawmill site's build order is the sawmill's (Lane A 777b1b02: no works key, it never got a crew)")
	var lot4: Dictionary = {"id": "bc_inn_lot0", "kind": "lot", "crew_now": true, "workers": ["a", "b", "c"]}
	check(TownScript.BuildOrder.crew_wants(town, lot4) == (int(town.cfg.get("build_crews", {}).get("lot_crew", 2)) > 3), "a lot crew has build_crews.lot_crew hands (Lane A 777b1b02: the hall lot took d2-d6 with 2)")
	var st: Dictionary = {"id": "sl", "jobs": [{"id": "sl_yard1", "kind": "yard", "state": "done"}], "yard": {"goods": [], "piles": {}}}
	var sw: Dictionary = {}
	TownScript.BuildOrder.sleigh_want(town, st, sw)
	var hc: Dictionary = town.cfg.get("hauling", {})
	check(hc.get("sleigh_goods", []).is_empty() or (int(sw.get("plant_fibre", 0)) > 0 and int(sw.get("stick", 0)) > 0), "no log sleigh yet: the morning crew also gathers its sticks and the fibre for its twine (Lane A 777b1b02) (%s)" % str(sw))
	st["sleighs"] = int(hc.get("sleighs", 1))
	sw = {}
	TownScript.BuildOrder.sleigh_want(town, st, sw)
	check(sw.is_empty(), "the sleigh made: nothing more for it")
	var stag: bool = bool(town.cfg.get("stagger_days_off", false))
	town.cfg["stagger_days_off"] = true
	var wt: Dictionary = {"founded_s": 0.0}
	var off_a: Array = []
	var off_b: Array = []
	var town_open: bool = true

	for d in 7:
		var at: float = float(d) * town.DAY_S + 43200.0
		town_open = town_open and town._work_day(at, wt)

		if not town._work_day(at, wt, {"slot": 0}):
			off_a.append(d)

		if not town._work_day(at, wt, {"slot": 1}):
			off_b.append(d)

	var paid: int = 0
	var paid_keeper: int = 0
	var keeper_role: String = str((town.cfg.get("days_off_work", ["innkeeper"]) as Array)[0]) if not (town.cfg.get("days_off_work", []) as Array).is_empty() else "innkeeper"

	for d in 7:
		var at: float = float(d) * town.DAY_S + 43200.0
		paid += int(preload("res://src/stream/town_week.gd").pay_day(town, at, wt, {"slot": 3, "role": "worker"}))
		paid_keeper += int(preload("res://src/stream/town_week.gd").pay_day(town, at, wt, {"slot": 3, "role": keeper_role}))

	check(paid == 5 and (paid_keeper == 7 or (town.cfg.get("days_off_work", []) as Array).is_empty()), "7 days, staggered: a worker is paid on his 5 work days only, a days-off role all 7 (review #3128) (%d, %d)" % [paid, paid_keeper])
	var new_off: int = 0

	for d in 5:
		new_off += int(not town._work_day(float(d) * town.DAY_S + 43200.0, wt, {"slot": 2, "hired_s": 0.0}))

	check(new_off == 0 and (off_a.has(0) or off_a.has(1) or off_a.has(2) or off_a.has(3) or off_a.has(4) or off_b.has(0) or off_b.has(1) or off_b.has(2) or off_b.has(3) or off_b.has(4)),
		"a new hire works his first 5 days; his first day off comes after them (Lane A da20ac34: 2 of 3 workers off on day 0) (%d)" % new_off)
	var tom_off: Array = []

	for d in 14:
		if not town._work_day(float(d) * town.DAY_S + 43200.0, wt, {"slot": 0, "role": "manager"}):
			tom_off.append(d)

	var split_ok: bool = not (town.cfg.get("split_days_off", []) as Array).has("manager") or (tom_off.size() == 4 and not tom_off.any(func(d): return tom_off.has(d + 1)))
	check(split_ok, "Tom keeps 2 days off a week, never 2 in a row (Lane A 5b93b701) (%s)" % str(tom_off))
	var keep_off: Array = []

	for d in 14:
		if not town._work_day(float(d) * town.DAY_S + 43200.0, wt, {"slot": 2, "role": "keeper"}):
			keep_off.append(d)

	check((town.cfg.get("buy_backup", []) as Array).is_empty() or (keep_off.size() == 4 and not keep_off.any(func(d): return tom_off.has(d))),
		"the Store Master is never off on Tom's day off (Lane A 656d3011: Tom, Pax and he all off on d5) (%s, %s)" % [str(keep_off), str(tom_off)])
	check(town_open and off_a.size() == 2 and off_b.size() == 2 and off_a != off_b, "staggered: each worker keeps 2 days off in 7, on different days by his slot; the town works every day (%s, %s)" % [str(off_a), str(off_b)])
	town.cfg["stagger_days_off"] = stag
