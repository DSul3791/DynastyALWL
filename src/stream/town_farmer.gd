extends RefCounted

const TownTrades := preload("res://src/stream/town_trades.gd")
const TownFood := preload("res://src/stream/town_food.gd")   # kcal of food, the winter keep (food plan F1)
const TownMarketFood := preload("res://src/stream/town_market_food.gd")   # the morning market stall (food plan F4b)
const TownGoodwill := preload("res://src/stream/town_goodwill.gd")   # the goodwill share of a harvest (food plan F6a)
const TownFarmMore := preload("res://src/stream/town_farm_more.gd")   # more fields by need (food plan F8b-1)

# The farmer's instruction set (Dave 25 Dec 2026, R-NPC-JOB-SETS: one set a job title, never combined). Static functions; `town` is the
# ServerTown node. Moved out of server_town.gd as it was (no rule change).
# The farm (trade stage T3a, Town_Trades_Design.md 3.4; Dave 22 Dec 2026: "farmers once told by pax where to build their farms and how
# much land they can use ... grow large gardens planted and rotating crops from each season appropriately ... when they harvest they should use
# the right tools"). Build plan: /mnt/project-files/town-trades/T3_Farm_Plan.md (T3a: no money yet; T3b the lease and sales, T3c the
# farmstead and the food store, T3d bees).
# The farm's money (trade stage T3b; Dave 22 Dec 2026: "they get a lease for the land from the town and after each harvest they can sell
# what they will to the town and then they can make payments towards the lease"; "all trades people including hunters, farmers etc get an
# unlimited overdraft limit"). His purse is a trades purse (town_trades.gd): his meals come out of it, below zero if need be.
# The farmstead (trade stage T3c; Dave 22 Dec 2026: "the town will build their houses, barns and fences for them. this is all calculated
# into the price of the lease"; "they can also keep enough for their own stores for the winter"). Once the farmer is hired, Pax lays out the
# farmhouse (works.farmhouse, a plan, beside the field), then the field's fence (farm.farmstead.fence: one piece a fence_m round the field,
# a gap for the way in on the road's side), then the root cellar by the farmhouse (farm.farmstead.cellar_bp). The workers build them as any
# town building. Once the farmhouse stands, the barn (works.barn, Barn (rustic), T3e) beside the field. Each one's goods' W, when it stands,
# goes onto the lease. The farmer's winter store goes into the root cellar.

# Pax's farm and its farmer, from _hire_next (settings: town.json farm): once farm.after_works stand, Pax looks for a field (a few spots a tick); the workers clear
# and level it as a building's lot; then Tom hires the farmer, who brings his start seed (the town pays its value from the funds).
static func _farm_tick(town, t: Dictionary) -> void:
	var fc: Dictionary = town.cfg.get("farm", {})

	if fc.is_empty() or not town._has_role(t, "planner") or town._rows_of("farmer").is_empty() or town.items == null or not town.items.has_method("crew_till_block"):
		return   # (a test's fake item server without the field calls: no farm)

	for need in fc.get("after_works", ["blacksmith"]):
		if not (t.get("works", []) as Array).has(str(need)):
			return

	var farms: Array = t.get("farms", [])

	if farms.is_empty() or TownFarmMore.wants_farm(town, t):   # the first farm, or the next farmer's (F8b-2)
		var seek: Dictionary = t.get("farm_seek", {})

		if town._day(town._now()) >= int(seek.get("retry_day", 0)):   # a failed seek waits retry_days; the farms' own work goes on (review F8b-2 #1)
			seek["tick"] = int(seek.get("tick", 0)) + 1
			t["farm_seek"] = seek

			if posmod(int(seek["tick"]), maxi(int(fc.get("seek_every_ticks", 3)), 1)) == 0:
				_seek_farm(town, t, fc)

		if farms.is_empty():
			return

	var hired: int = town._role_count(t, "farmer")

	if hired < farms.size() and town._done(t, "%s_farm_lot%d" % [t["id"], hired]):
		_start_farmer(town, t, fc, hired)   # farm k's farmer once its field is ready (k: the farmers hired so far)

	if town._has_role(t, "farmer"):
		_farmstead_tick(town, t, fc)

		for fk in range(1, mini(farms.size(), town._role_count(t, "farmer"))):
			_farmstead_more(town, t, fc, fk)   # a later farm's farmhouse, barn, fence and root cellar (after F8b-2)
		TownFarmMore.tick(town, t)   # one more field when the town's eaters want it (food plan F8b-1)

	for k in farms.size():   # a bee errand he never reached in a day (a hive across water): dropped, so the field is worked again
		var job: Dictionary = _farm_job(town, t, k)

		if job.has("bee_go") and town._day(town._now()) > int(job.get("bee_go_day", 0)) + 1:
			if job.has("bee_hive"):
				job["bee_skip"] = ((job.get("bee_skip", []) as Array) + [int(job["bee_hive"][0])]).slice(-8)   # not that hive again

			if str(job["bee_go"]) == "honey":
				job["honey_day"] = town._day(town._now()) + int(town.cfg.get("farm", {}).get("bees", {}).get("collect_days", 2))

			for key in ["bee_go", "bee_go_day", "bee_hive", "spot"]:
				job.erase(key)

			job["bee_day"] = town._day(town._now())
			town._log(t, "the farmer could not reach his bee errand; he leaves the bees till tomorrow")


# The field's spots: beside each main road's points belt_m from the founding stone (River Rd first: water for a trench later), side_m off the
# road, its long side along the road on a quarter turn (axis-aligned, as a tilled block). First fit, looks_a_tick a tick; none: again after retry_days.
static func _seek_farm(town, t: Dictionary, fc: Dictionary) -> void:
	var seek: Dictionary = t["farm_seek"]

	if not seek.has("spots"):
		var spots: Array = []
		var stone: Vector2 = Vector2(float(t["x"]), float(t["z"]))
		var roads: Array = (t.get("roads", []) as Array).duplicate()
		roads.sort_custom(func(a, b): return str(a.get("to", "")) == "fresh" and str(b.get("to", "")) != "fresh")

		for road in roads:
			var pts: Array = road.get("points", [])

			for k in range(1, pts.size()):
				var p: Vector2 = Vector2(float(pts[k][0]), float(pts[k][1]))
				var d: float = p.distance_to(stone)

				if d < float((fc.get("belt_m", [120, 250]) as Array)[0]) or d > float((fc.get("belt_m", [120, 250]) as Array)[1]):
					continue

				var along: Vector2 = (p - Vector2(float(pts[k - 1][0]), float(pts[k - 1][1]))).normalized()
				var dir: float = 0.0 if absf(along.x) >= absf(along.y) else PI * 0.5   # the long side along the road, on a quarter turn

				for side in [1.0, -1.0]:
					for off in fc.get("side_m", [15.0, 22.0, 30.0]):
						var mid: Vector2 = p + along.orthogonal() * side * float(off)
						spots.append([mid.x, mid.y, dir])

		seek["spots"] = spots
		seek["i"] = 0

	var spots_all: Array = seek["spots"]
	var size: Array = fc.get("field_m", [20, 10])

	for _n in int(fc.get("looks_a_tick", 3)):
		if int(seek["i"]) >= spots_all.size():
			seek.erase("spots")
			seek["retry_day"] = town._day(town._now()) + int(fc.get("retry_days", 2))
			town._log(t, "Pax found no place for the farm's field (%d spots looked at); he looks again on day %d" % [spots_all.size(), int(seek["retry_day"]) + 1])
			return

		var sp: Array = spots_all[int(seek["i"])]
		seek["i"] = int(seek["i"]) + 1
		var rect: Dictionary = {"x": float(sp[0]), "z": float(sp[1]), "dir": float(sp[2]), "half_l": float(size[0]) * 0.5, "half_w": float(size[1]) * 0.5}
		var why: String = _farm_spot_refusal(town, t, fc, rect)

		if why != "":
			continue

		var k: int = (t.get("farms", []) as Array).size()
		var farms: Array = t.get("farms", [])
		farms.append({"rect": rect, "blocks": [], "last": {}})
		t["farms"] = farms
		town._level_lot(t, "farm", k, rect, "the farm's field")
		t["jobs"].back()["prio"] = int(fc.get("prio", 485)) - 5   # the field is no town works: its lot takes the farm's own prio
		t["jobs"].append({"id": "%s_farm%d" % [t["id"], k], "kind": "farm", "name": "the farm", "farm": k, "at": [rect["x"], rect["z"]], "prio": int(fc.get("prio", 485)),
			"after": ["%s_farm_lot%d" % [t["id"], k]], "stock": {}, "pack": {}})
		town._order_ready(t["jobs"].back())
		t.erase("farm_seek")
		town._dirty = true
		town._log(t, "Pax laid out the farm's field at %d, %d (%d x %d m)" % [int(rect["x"]), int(rect["z"]), int(size[0]), int(size[1])])
		return


# Why a field rect will not do ("" when it does): the cheap tests first.
static func _farm_spot_refusal(town, t: Dictionary, fc: Dictionary, rect: Dictionary) -> String:
	if town._lot_on_road(t, rect, float(fc.get("road_clear_m", 4.0))):
		return "road"

	var mine: Rect2 = town._lot_box(rect).grow(float(fc.get("clear_m", 30.0)))   # 30 m from the other lots, the yard and the other farms

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) == "lot" and job.has("rect") and mine.intersects(town._lot_box(job["rect"])):
			return "lot"

	var dug: String = TownFarmMore.pit_or_drop(t, mine)   # a pit or drop-off site (review F8b-2 #3)

	if dug != "":
		return dug

	for l in t.get("lots", []):
		if mine.intersects(town._lot_box(l["rect"])):
			return "house lot"

	if t.has("yard") and mine.intersects(town._lot_box(t["yard"])):
		return "yard"

	var c: Vector2 = Vector2(float(rect["x"]), float(rect["z"]))

	if c.distance_to(Vector2(float(t["x"]), float(t["z"]))) < float(t.get("radius_m", town.cfg.get("radius_m", 100.0))) + maxf(float(rect["half_l"]), float(rect["half_w"])):
		return "in town"

	var hr: Array = town._height_range(c, maxf(float(rect["half_l"]), float(rect["half_w"])))

	if float(hr[1]) - float(hr[0]) > float(fc.get("max_slope_m", 1.5)):
		return "steep"

	return town._wet_or_built(t, rect)


# Tom hires the farmer once the field is cleared and level. He brings his start seed (farm.start_seed); the town pays its value from the
# funds (bought from outside sellers, not free: no vendor shelf holds a sale lot of seed; T3b puts it on his lease).
static func _start_farmer(town, t: Dictionary, fc: Dictionary, k: int = 0) -> void:
	var cost: int = 0
	var bag: Dictionary = town.cfg.get("farm", {}).get("start_seed", {})

	for item in bag:
		cost += town._lot_value(str(item), int(bag[item]))

	if int(t.get("funds_copper", 0)) < cost + town.growth.spend_floor(t, int(fc.get("hire_days", 1))):
		return

	var rec: Dictionary = town._hire_role(t, "farmer")

	if rec.is_empty():
		return

	t["funds_copper"] = int(t.get("funds_copper", 0)) - cost
	var job: Dictionary = _farm_job(town, t, k)
	var lc: Dictionary = fc.get("lease", {})
	var price: int = int(lc.get("field_copper", 0)) + cost   # T3b (Dave 22 Dec 2026: "they get a lease for the land from the town"): the land and the start seed
	rec["ledger_extra"] = {"lease_price": price, "lease_paid": 0, "lease_left": price}

	for item in bag:
		job["stock"][str(item)] = int(job["stock"].get(str(item), 0)) + int(bag[item])

	if town.roster_changed.is_valid():
		town.roster_changed.call()

	town._dirty = true
	town._log(t, "%s brought his start seed (%s) for %d copper from the funds; his lease is %d copper" % [str(rec["name"]), ", ".join(bag.keys().map(func(s): return "%d %s" % [int(bag[s]), str(s)])), cost, price])


# From ServerTown._take_order for a farm order: true when it is another farmer's farm (F8b-2: farm k is the k-th farmer's, hire order),
# so his sales, seed and lease stay his own. He puts it down if he holds it. One farm (or a farmer not on the staff: tests): false.
static func other_farm(town, t: Dictionary, rec: Dictionary, job: Dictionary) -> bool:
	if (t.get("farms", []) as Array).size() < 2 or str(rec.get("role", "")) != "farmer":
		return false

	var n: int = 0
	var me: int = -1   # his place among the staff farmers (hire order)

	for id in t.get("staff", []):
		if str(town.staff.get(str(id), {}).get("role", "")) == "farmer":
			me = n if str(id) == str(rec.get("id", "")) else me
			n += 1

	if me < 0 or me == int(job.get("farm", 0)):
		return false   # his own farm (a farm whose farmer is not hired yet is not his either)

	if (job.get("workers", []) as Array).has(str(rec["id"])):
		town._put_down(t, job, str(rec["id"]), "not his farm")

	return true


static func _farm_job(_town, t: Dictionary, k: int) -> Dictionary:
	var id: String = "%s_farm%d" % [t.get("id", ""), k]   # made once, not once a board order (Lane A f724d704: the board holds every done order)

	for job in t.get("jobs", []):
		if str(job["id"]) == id:
			return job

	return {}


# The fields' 10 x 10 m blocks (two a field): their middles along each field's long side; the first field, then each extra field with its lot
# done (TownFarmMore.rects, food plan F8b-1), so a block keeps its number.
static func _farm_centres(town, t: Dictionary, k: int) -> Array:
	var out: Array = []

	for r in TownFarmMore.rects(town, t, k):
		var dir: Vector2 = Vector2.from_angle(float(r["dir"]))
		var c: Vector2 = Vector2(float(r["x"]), float(r["z"]))

		for i in maxi(int(round(float(r["half_l"]) * 2.0 / 10.0)), 1):
			out.append(c + dir * (-float(r["half_l"]) + 5.0 + 10.0 * float(i)))

	return out


# One step of the farmer (no saved phases: each step reads the field and his pack, so a restart, a night or a day off changes nothing). The
# first that applies: till a missing block; thresh the sheaves in his pack; carry a full pack to the yard; harvest up to cells_a_step ripe
# square metres; sow empty ones in season; carry what is left. Nothing to do: the order waits for the next day. The step is never "done".
static func _farm_step(town, t: Dictionary, job: Dictionary) -> bool:
	var farms: Array = t.get("farms", [])
	var k: int = int(job.get("farm", 0))

	if town.items == null or k >= farms.size() or bool(job.get("deliver", false)) or int(job.get("blocked_day", -1)) >= town._day(town._now()):
		return false   # the pack is on its way to the yard, or nothing to do today (more steps of this tick wait)

	if TownMarketFood.farm_busy(town, t, job, _farm_holder(town, job), _cellar_of(town, t, job)):
		return true   # at the morning market: to his stall, or at it till close (food plan F4b)

	for num in job.get("held", {}):   # back from the yard: the sheaves he kept to thresh
		job["pack"][num] = int(job["pack"].get(num, 0)) + int(job["held"][num])

	job.erase("held")
	var f: Dictionary = farms[k]
	var fc: Dictionary = town.cfg.get("farm", {})
	var tid: String = str(t["id"])
	var most: int = int(fc.get("cells_a_step", 10))
	var blocks: Array = f.get("blocks", [])
	var centres: Array = _farm_centres(town, t, k)

	for i in centres.size():   # 1. till
		while blocks.size() <= i:
			blocks.append(0)

		f["blocks"] = blocks

		if (int(blocks[i]) != 0 and not town.items.crew_cells(int(blocks[i]), tid).is_empty()) or int(job.get("till_day", -1)) >= town._day(town._now()):
			continue   # tilled, or it could not be tilled today: the other block's work goes on

		var c: Vector2 = centres[i]
		job["spot"] = [c.x, c.y]

		if i >= 2 and _farm_stand(town, job).distance_to(c) > float(fc.get("reach_m", 4.5)):
			town._dirty = true
			return false   # an extra field's block (F8b-1): he walks there first (NPC same rules). shortcut: the first field's 2 blocks keep the old till from near

		var id: int = town.items.crew_till_block(c, float(town.ground_height.call(c.x, c.y)) if town.ground_height.is_valid() else 0.0, 0, tid)

		if id != 0:
			town._wear(t, job, float(fc.get("till_wear", 1.0)))   # NPC same rules: a player's block till wears the hoe once (_till_block, "dig")

		for found in (town.items.crew_find_kind(town._v3(c), 1.0, "tilled_block") if id == 0 else []):   # tilled before a restart that lost the town's record
			if not town.items.crew_cells(int(found), tid).is_empty():
				id = int(found)

		if id == 0:
			job["till_day"] = town._day(town._now())
			town._log(t, "the farm's field block %d cannot be tilled (a bed or building in the way, or the ground); the farmer tries again tomorrow" % (i + 1))
			return false

		blocks[i] = id
		town._dirty = true
		town._log(t, "the farmer tilled the farm's field block %d" % (i + 1))
		return false

	if _farm_thresh(town, t, job):   # 2. thresh the sheaves he cut
		return false

	if _farm_pack_kg(town, job) >= float(fc.get("carry_kg", 40.0)):   # 3. a full pack to the yard
		if _farm_to_yard(town, job):
			return false

	var did: int = 0
	var tools: Array = _farmer_tools(town, job)
	var stand: Vector2 = _farm_stand(town, job)   # NPC same rules: he works only the square metres within a player's reach (farm.reach_m) of where he stands
	var reach: float = float(fc.get("reach_m", 4.5))
	var walk_to: Array = []
	var swung: String = ""

	for i in blocks.size():   # 4. harvest
		var cells: Array = town.items.crew_cells(int(blocks[i]), tid)

		for c in cells.size():
			if did >= most:
				break

			if str(cells[c][0]) != "" and int(cells[c][1]) >= 3:
				if Vector2(cells[c][2].x, cells[c][2].z).distance_to(stand) > reach:
					if walk_to.is_empty():
						walk_to = [cells[c][2].x, cells[c][2].z]

					continue

				var tool_cls: String = str(town.items.crew_harvest_tool(str(cells[c][0]))) if town.items.has_method("crew_harvest_tool") else "hand"

				for got in town.items.crew_harvest(int(blocks[i]), c, tools, tid):
					_farm_keep(town, t, job, str(got[0]), int(got[1]))

				if tool_cls != "hand" and swung == "":
					swung = tool_cls if tools.has(tool_cls) else ("scythe" if tool_cls == "sickle" and tools.has("scythe") else "")

				did += 1

	if did > 0:
		job["harvested"] = int(job.get("harvested", 0)) + did

		if swung != "":
			town._wear(t, job, 1.0, swung)   # one sickle or scythe swing for the step's square metres, as a player's swath swing (harvest: once for the circle)

		return false

	if not walk_to.is_empty():
		job["spot"] = walk_to   # he walks to the next ripe square metre
		town._dirty = true
		return false

	var waits: String = "the crops grow"

	for i in blocks.size():   # 5. sow
		var cells: Array = town.items.crew_cells(int(blocks[i]), tid)
		var empty: int = cells.filter(func(cell): return str(cell[0]) == "").size()

		if empty == 0:
			continue

		var at: Vector3 = town._v3(centres[mini(i, centres.size() - 1)])
		var pick: Array = _farm_seed(town, job, f, i, empty == cells.size(), at)
		var sow_id: String = str(pick[1]) if not pick.is_empty() else ""

		if sow_id == "":
			if _farm_buy_seed(town, t, job, f, i, empty, empty == cells.size(), at):
				return false   # to the yard for seed, or bought it

			waits = "not the season to sow" if not _farm_seed(town, job, f, i, empty == cells.size(), Vector3.INF).is_empty() else "no seed for the empty ground"
			continue

		var need: int = maxi(int(town.items.crew_sow_count(sow_id)), 1)
		var walk_here: bool = false

		for c in cells.size():
			if did >= most or int(job["stock"].get(sow_id, 0)) < need:
				break

			if str(cells[c][0]) != "":
				continue

			if Vector2(cells[c][2].x, cells[c][2].z).distance_to(stand) > reach:
				if walk_to.is_empty():
					walk_to = [cells[c][2].x, cells[c][2].z]
					walk_here = true

				continue

			var why: String = town.items.crew_sow(int(blocks[i]), c, sow_id, tid)

			if why == "season":
				waits = "not the season to sow"

				if walk_here:
					walk_to = []   # this block cannot be sown now: no walk for it

				break

			if why == "":
				job["stock"][sow_id] = int(job["stock"][sow_id]) - need
				f["last"][str(i)] = str(pick[0])   # the block's crop now (the next empty block turns to another)
				did += 1

		if did > 0 or not walk_to.is_empty():
			break   # one block at a time: its own crop on all of it before the next block takes its turn

	if did > 0:
		job["sown"] = int(job.get("sown", 0)) + did
		town._wear(t, job, 1.0)   # NPC same rules: a player's Plant grid click wears the hoe once (plant_grid)
		return false

	if not walk_to.is_empty():
		job["spot"] = walk_to   # he walks to the next empty square metre
		town._dirty = true
		return false

	if _farm_bees(town, t, job, f):   # 6. the bees: a smoker, wild hives, Wooden beehives at the field's edge, their honey (T3d)
		return false

	if not (job.get("pack", {}) as Dictionary).is_empty():   # 7. nothing else to do: the rest of the pack to the yard
		if _farm_to_yard(town, job):
			return false

	if TownMarketFood.waits(town, t, job, _farm_holder(town, job), _cellar_of(town, t, job)):
		return false   # nothing in the field before the market opens: he waits for it, the day not blocked (food plan F4b)

	job["blocked_day"] = town._day(town._now())   # 8. nothing to do today: the crop grows, the season is wrong, or no seed
	job.erase("spot")
	town._log(t, "the farm waits: %s" % waits)
	return false


# The farmer's bees (trade stage T3d; Dave 22 Dec 2026: "if they can find any be hives around they should gather them up using the smoker and
# build some be hives around their gardens to improve yeilds"), when the field has no other work. In order: he makes his Bee smoker by hand
# (its recipe: a clay pot from the town's clay, bark and twine he gathers); he looks for a wild hive within reach (bees.seek_m of the field),
# walks there and takes it with the lit smoker (a plant fibre burnt): Honeycomb and its Queen bee, as a player gets (Dave 29 Dec 2026,
# R-FOOD-ONE-HONEY); he builds a Homemade beehive at the field's edge (its blueprint: a honeycomb and the queen, and bees.cost, lumber and
# copper nails, from the town's stock) until bees.hives stand. Every bees.collect_days he takes their honey and wax to the yard.
# Nothing of it to do today (no clay, no wild hive near): false, and bees wait till tomorrow. -> true when he did a bee step.
static func _farm_bees(town, t: Dictionary, job: Dictionary, f: Dictionary) -> bool:
	var bc: Dictionary = town.cfg.get("farm", {}).get("bees", {})
	var today: int = town._day(town._now())

	if bc.is_empty() or not town.items.has_method("crew_find_wild_hive"):
		return false

	var hives: Array = (f.get("hives", []) as Array).filter(func(id): return town.items.crew_site_needs(int(id)).has("built"))
	f["hives"] = hives

	if not hives.is_empty() and today >= int(job.get("honey_day", 0)):   # the honey
		if not _farm_go(town, job, "honey", town.items.crew_item_pos(int(hives[0]))):
			return true

		var got: Array = []

		for id in hives:
			for row in town.items.crew_hive_collect(int(id), str(t["id"])):
				job["pack"][str(town.items.town_item_number(str(row[0])))] = int(job["pack"].get(str(town.items.town_item_number(str(row[0]))), 0)) + int(row[1])
				got.append("%d %s" % [int(row[1]), str(row[0])])

		job["honey_day"] = today + int(bc.get("collect_days", 2))
		town._log(t, "the farmer took %s from the beehives" % (", ".join(got) if not got.is_empty() else "nothing (no honey yet)"))
		return true

	if hives.size() >= int(bc.get("hives", 2)) or int(job.get("bee_day", -1)) >= today:
		return false

	var farmer: Dictionary = town.staff.get(str((job.get("workers", []) as Array).front()) if not (job.get("workers", []) as Array).is_empty() else "", {})

	if town.tools_of(farmer, "smoker") <= 0:   # 1. his smoker, made by hand
		var was: int = town._bench_size(job)
		var made: int = town._build_make(t, job, str(bc.get("smoker", "bee_smoker_dark")), 0)

		if made > 0 and not farmer.is_empty():
			(farmer["tools"] as Array).append({"id": str(bc.get("smoker", "bee_smoker_dark")), "class": "smoker", "uses": 1.0e6})
			town._log(t, "%s made a Bee smoker" % str(farmer.get("name", "the farmer")))
			return true

		if made <= 0 and town._bench_size(job) == was:
			job["bee_day"] = today
			town._log(t, "the farmer cannot make a Bee smoker yet (no clay pot or clay in the town's stock)")
			return false

		return true

	if int(job["stock"].get("queen_bee", 0)) <= 0 or int(job["stock"].get("honeycomb", 0)) <= 0:   # 2. a wild hive: its queen and comb
		if not job.has("bee_hive"):
			var c: Dictionary = f["rect"]
			var found: Array = town.items.crew_find_wild_hive(town._v3(Vector2(float(c["x"]), float(c["z"]))), float(bc.get("seek_m", 250.0)), float(bc.get("reach_m", 2.5)), job.get("bee_skip", []))

			if found.is_empty():
				job["bee_day"] = today
				town._log(t, "the farmer found no wild hive within reach (%d m); he looks again tomorrow" % int(bc.get("seek_m", 250.0)))
				return false

			job["bee_hive"] = [int(found[0]), found[1].x, found[1].y, found[1].z]

		var h: Array = job["bee_hive"]

		if not _farm_go(town, job, "hive", Vector3(float(h[1]), float(h[2]), float(h[3]))):
			return true

		job.erase("bee_hive")

		if town._build_take(t, job, "plant_fibre", 1) > 0 and town.items.crew_take_hive(int(h[0])):   # the smoker's fill
			job["stock"]["queen_bee"] = int(job["stock"].get("queen_bee", 0)) + 1
			job["stock"]["honeycomb"] = int(job["stock"].get("honeycomb", 0)) + int(town.items._hive_cfg().get("comb_taken", 3))
			town._log(t, "the farmer smoked a wild hive calm and took its comb and queen")

		return true

	if town.tools_of(farmer, "hammer") <= 0 and not farmer.is_empty():   # NPC same rules: a blueprint is built with a hammer in hand
		job["bee_day"] = today
		town._log(t, "the farmer has no hammer to build a beehive")
		return false

	for row in bc.get("cost", [["lumber", 4], ["copper_nails", 8]]):   # 3. the beehive's goods: in his hands before he goes to its spot
		var item: String = str(row[0])
		var have: int = int(job["stock"].get(item, 0))

		if have >= int(row[1]):
			continue

		if (town.cfg.get("free_goods", []) as Array).has(item):
			job["stock"][item] = int(row[1])   # a free good (row 19 of the same-rules audit, its own fix)
			continue

		var sp: Dictionary = town._smith_spot(t, {}, item)   # NPC same rules: fetched in person from its place (a crate or a goods pile)

		if sp.is_empty():
			var made: int = town._build_make(t, job, item, 0)   # none in store: a part made by its recipe (twine from his own fibre, farm.bees.gather)

			if made > 0:
				job["stock"][item] = have + made
				return true

			job["bee_day"] = today
			town._log(t, "the farmer waits for %s to build a beehive" % item)
			return false

		if sp["at"] != Vector3.INF and not _farm_go(town, job, "get_" + item, sp["at"]):
			return true

		job["stock"][item] = have + town._smith_take_at(t, {}, item, int(row[1]) - have, str(sp["from"]), str(sp["kind"]))
		return true

	var spot: Vector2 = _farm_hive_spot(town, f, int(f.get("hive_try", 0)))   # 4. a Homemade beehive at the field's edge

	if not _farm_go(town, job, "build", town._v3(spot)):
		return true

	var placed: Dictionary = town.items.crew_place_site("wooden_beehive", town._v3(spot), 0, str(t["id"]))

	if not placed.has("id"):
		f["hive_try"] = int(f.get("hive_try", 0)) + 1

		if int(f["hive_try"]) >= 8:
			f["hive_try"] = 0
			job["bee_day"] = today

		return true

	for row in [["honeycomb", 1], ["queen_bee", 1]] + (bc.get("cost", [["lumber", 4], ["copper_nails", 8]]) as Array):
		var put: int = town.items.crew_site_add(int(placed["id"]), str(row[0]), int(row[1]))
		job["stock"][str(row[0])] = int(job["stock"].get(str(row[0]), 0)) - put

	if town.items.crew_site_needs(int(placed["id"])).has("built"):
		hives.append(int(placed["id"]))
		f["hives"] = hives
		f["hive_try"] = int(f.get("hive_try", 0)) + 1

		if hives.size() == 1:
			job["honey_day"] = today + int(bc.get("collect_days", 2))   # the first hive's first honey

		town._log(t, "the farmer built a Homemade beehive by the field (%d of %d)" % [hives.size(), int(bc.get("hives", 2))])

	return true


# Where a farm errand takes the farmer: the first step sets the spot and he walks there (steps add only at his work spot, _at_work); the next
# step, with him there, does it. -> true when he is there.
static func _farm_go(town, job: Dictionary, what: String, at: Vector3) -> bool:
	if str(job.get("bee_go", "")) == what and job.get("spot", []) == [at.x, at.z] and _farmer_at(town, job):
		job.erase("bee_go")
		return true

	if str(job.get("bee_go", "")) != what:
		job["bee_go_day"] = town._day(town._now())

	job["bee_go"] = what
	job["spot"] = [at.x, at.z]
	return false


# Where the farmer stands for his field work: his work spot (job.spot, where work_spot sends him), else the field's middle. Not there yet
# (a walk under way): a spot no square metre is near.
static func _farm_stand(town, job: Dictionary) -> Vector2:
	if not _farmer_at(town, job):
		return Vector2(INF, INF)

	for id in job.get("workers", []):   # his body where it is (work_spot puts him a little off the spot)
		if town.npcs != null and (town.npcs.npcs as Dictionary).has(str(id)):
			var pos: Vector3 = town.npcs.npcs[str(id)]["pos"]
			return Vector2(pos.x, pos.z)

	var at: Array = job.get("spot", job.get("at", [0.0, 0.0]))
	return Vector2(float(at[0]), float(at[1]))


static func _farmer_at(town, job: Dictionary) -> bool:
	for id in job.get("workers", []):
		if town._at_work(town.staff.get(str(id), {}), job):
			return true

	return (job.get("workers", []) as Array).is_empty()


# The beehive spots: outside the field's long sides (bees.edge_m out), at a quarter and three quarters of its length; n wraps round them.
static func _farm_hive_spot(town, f: Dictionary, n: int) -> Vector2:
	var r: Dictionary = f["rect"]
	var dir: Vector2 = Vector2.from_angle(float(r["dir"]))
	var c: Vector2 = Vector2(float(r["x"]), float(r["z"]))
	var edge: float = float(r["half_w"]) + float(town.cfg.get("farm", {}).get("bees", {}).get("edge_m", 2.0))
	var k: int = posmod(n, 8)
	var along: float = float(r["half_l"]) * [-0.5, 0.5, -0.5, 0.5, -0.25, 0.25, -0.75, 0.75][k]
	var side: float = 1.0 if k % 4 < 2 else -1.0
	return c + dir * along + dir.orthogonal() * side * edge


# The farmer who holds the farm order ({} when none).
static func _farm_holder(town, job: Dictionary) -> Dictionary:
	for id in job.get("workers", []):
		var rec: Dictionary = town.staff.get(str(id), {})

		if str(rec.get("role", "")) == "farmer":
			return rec

	return {}


# At the yard: first his own winter store (TownFood.farmer_keep_kcal: his household's rations for the winter and his winter market stock
# (F8c-1), in kcal; food plan F1, was a fixed
# count of each crop, 60 turnips = 1.4 days of a 91-day winter; kept in job.own; T3c moves it to his root cellar), then the rest sold to the
# town at its buy price (TownTrades.buy_value: a larder food by kcal, else W; TownTrades.town_sell: onto the yard's piles, the copper from the funds; a food over the larder's need at trades.surplus_share of
# the buy price, TownTrades.town_wants, only while the yard holds under trades.surplus_most of it; the rest stays his), then a lease payment from his purse.
static func _farm_sell(town, t: Dictionary, job: Dictionary) -> void:
	var rec: Dictionary = _farm_holder(town, job)
	var lc: Dictionary = town.cfg.get("farm", {}).get("lease", {})
	var own: Dictionary = job.get("own", {})
	var said: Array = []
	var paid_in: int = 0
	var need: int = TownFood.farmer_keep_kcal(town, t, rec, false)   # his household's winter and his winter market stock (F8c-1)
	var have: int = TownFood.store_kcal(town, own) + _cellar_of(town, t, job)   # in his pack or his root cellar (T3c)

	for num in job.get("pack", {}):
		var item: String = town.items.town_item_id(int(num))
		var n: int = int(job["pack"][num])
		var split: Array = TownFood.keep_of(town, item, n, int(own.get(item, 0)), need - have)   # [keep, extra, kcal short after]
		var keep: int = int(split[0])
		var extra: int = int(split[1])   # surplus he kept before is offered again (review 3153 #8)
		have = need - int(split[2])
		own[item] = int(own.get(item, 0)) + keep - extra
		n += extra - keep
		n -= TownGoodwill.give_kind(town, t, rec, item, n - extra)   # his goodwill share of the new harvest over his winter keep (food plan F6a)

		if n > 0:
			var full: int = TownTrades.town_wants(town, t, item, n)   # over the larder's need: trades.surplus_share of the buy price (Lane A da20ac34)
			var take: int = mini(n - full, maxi(int(town.cfg.get("trades", {}).get("surplus_most", 500)) - town._yard_count(t, item) - full, 0))   # the yard holds surplus_most at most, the need included (review 3153 #7)
			paid_in += TownTrades.town_sell(town, t, rec, item, full) + TownTrades.town_sell(town, t, rec, item, take, float(town.cfg.get("trades", {}).get("surplus_share", 0.25)))
			own[item] = int(own.get(item, 0)) + n - full - take   # the rest he keeps (Lane A d23e9ba4: 2,622 copper of carrots and turnips in one morning, food 136,656 of 300)
			said.append("%d %s" % [full + take, item])

	job["own"] = own
	job["pack"] = {}
	job["deliver"] = false
	job.erase("deliver_to")
	town._dirty = true
	var ex: Dictionary = rec.get("ledger_extra", {})
	var pay: int = 0

	if int(ex.get("lease_left", 0)) > 0:
		pay = mini(int(ex["lease_left"]), floori(float(maxi(int(rec.get("purse", 0)) - int(lc.get("purse_keep", 20)), 0)) * float(lc.get("pay_share", 0.5))))

	if pay > 0:
		TownTrades.purse_add(rec, -pay)
		t["funds_copper"] = int(t.get("funds_copper", 0)) + pay
		ex["lease_paid"] = int(ex.get("lease_paid", 0)) + pay
		ex["lease_left"] = int(ex["lease_left"]) - pay

	town._log(t, "%s sold %s to the town for %d copper%s; purse %d copper" % [str(rec.get("name", "the farmer")), ", ".join(said) if not said.is_empty() else "nothing", paid_in,
		"; %d paid on the lease (%d left)" % [pay, int(ex.get("lease_left", 0))] if pay > 0 else "", int(rec.get("purse", 0))])


# No seed for block i's `empty` square metres in season: he walks to the yard and buys their sowing of a crop the block may take (_farm_seed's
# list: a block with a crop on it, more of that crop; an empty one, farm.crops, its last crop last) that the town holds seed for
# (TownTrades.town_buy, at the town price, on the overdraft if need be; Dave: "will buy seeds from the warehouse"). -> true when it is a step.
static func _farm_buy_seed(town, t: Dictionary, job: Dictionary, f: Dictionary, i: int, empty: int, all_empty: bool, at: Vector3) -> bool:
	var rec: Dictionary = _farm_holder(town, job)

	var seed_days: Dictionary = job.get("seed_days", {})   # one a block (gate review #2838: one day for all held back an empty block)

	if rec.is_empty() or not t.has("yard") or int(seed_days.get(str(i), -1)) >= town._day(town._now()):
		return false

	var want: Array = []
	var last: String = str(f.get("last", {}).get(str(i), ""))
	var crops: Array = (town.cfg.get("farm", {}).get("crops", []) as Array).filter(func(c): return str(c) != last) + ([last] if last != "" else [])

	for crop in ([last] if not all_empty and last != "" else crops):
		for sow_id in town.items.crew_crop_seeds(str(crop)):
			var need: int = maxi(int(town.items.crew_sow_count(str(sow_id))), 1)

			if town.items.crew_sowable_now(str(sow_id), at) and town._yard_count(t, str(sow_id)) >= need:
				want = [str(sow_id), need * empty]
				break

		if not want.is_empty():
			break

	if want.is_empty():
		seed_days[str(i)] = town._day(town._now())
		job["seed_days"] = seed_days
		return false

	if not _farm_go(town, job, "seed", town._goods_spot(t["yard"], 0)):
		return true

	var got: int = TownTrades.town_buy(town, t, rec, str(want[0]), int(want[1]))
	job["stock"][str(want[0])] = int(job["stock"].get(str(want[0]), 0)) + got
	town._log(t, "%s bought %d %s from the town; purse %d copper" % [str(rec.get("name", "the farmer")), got, str(want[0]), int(rec.get("purse", 0))])
	return true


static func _farmstead_tick(town, t: Dictionary, fc: Dictionary) -> void:
	var sc: Dictionary = fc.get("farmstead", {})

	if sc.is_empty() or t.get("farms", []).is_empty() or not t.has("centre"):
		return

	_farmstead_lease(town, t, sc)   # first: placing below may end the tick

	if not t.has("farmhouse"):
		t["farmhouse"] = {"state": "site"}
		town._dirty = true

	if str(t["farmhouse"].get("state", "")) in ["site", "placing"] and town._day(town._now()) >= int(t["farmhouse"].get("retry_day", 0)):
		town._place_plan(t, "farmhouse")
		return

	if (t.get("works", []) as Array).has("farmhouse") and town.cfg.get("works", {}).has("barn"):
		if not t.has("barn"):
			t["barn"] = {"state": "site"}   # the barn once the farmhouse stands (T3e)
			town._dirty = true

		if str(t["barn"].get("state", "")) in ["site", "placing"] and town._day(town._now()) >= int(t["barn"].get("retry_day", 0)):
			if town._place_plan(t, "barn"):   # a lot being levelled lets the fence and cellar be laid
				return

	if (not t.has("farm_fence") or str(t["farm_fence"].get("state", "")) == "laying") and str(t["farmhouse"].get("state", "")) in ["build", "built"]:
		_lay_farm_fence(town, t, sc)

	if not t.has("root_cellar") and (t.get("works", []) as Array).has("farmhouse"):
		_lay_root_cellar(town, t, sc)


# Each farmstead building that stands puts its goods' W onto the farmer's lease; then his winter store into the root cellar. A building
# stands before its fittings are in (R-NPC-TOWN-BUILD-PARTS: a lantern can wait), so the goods built in later go onto the lease too
# (f.lease_v: works id -> the copper leased so far). A save leased before lease_v counts as fully leased at its value now.
static func _farmstead_lease(town, t: Dictionary, sc: Dictionary, fk: int = 0) -> void:
	var f: Dictionary = t["farms"][fk]
	var leased: Array = f.get("leased", [])
	var lease_v: Dictionary = f.get("lease_v", {})
	var rec: Dictionary = TownFarmMore.farmer_of(town, t, fk)   # farm fk's farmer (hire order)
	var sfx: String = sfx_of(fk)   # farm fk's keys: farmhouse_2, barn_2, farm_fence_2, root_cellar_2

	for w in ["farmhouse" + sfx, "barn" + sfx, "farm_fence" + sfx, "root_cellar" + sfx]:
		if not (t.get("works", []) as Array).has(w) or rec.is_empty():
			continue

		var built: Dictionary = {}
		var build_id: String = "%s_%s_build" % [t["id"], w]
		var rest: int = 0   # a left-out part built later under its own order (ServerTown._reopen_left_out: <t>_<w>_rest<n>)

		for job in t["jobs"]:
			if str(job["id"]) == build_id:
				built = job
			elif str(job["id"]).begins_with("%s_%s_rest" % [t["id"], w]):
				rest += int(job.get("value_in", 0))

		var value: int = int(built.get("value_in", 0)) + rest

		if leased.has(w) and not lease_v.has(w):
			lease_v[w] = value   # an old save: leased once already
			f["lease_v"] = lease_v
			continue

		var add: int = value - int(lease_v.get(w, 0))

		if leased.has(w) and add <= 0:
			continue

		var ex: Dictionary = rec.get("ledger_extra", {"lease_price": 0, "lease_paid": 0, "lease_left": 0})
		ex["lease_price"] = int(ex.get("lease_price", 0)) + add
		ex["lease_left"] = int(ex.get("lease_left", 0)) + add
		rec["ledger_extra"] = ex
		var said: String = "stands; its" if not leased.has(w) else "has more goods built in; their"

		if not leased.has(w):
			leased.append(w)

		lease_v[w] = value
		f["leased"] = leased
		f["lease_v"] = lease_v
		town._dirty = true
		town._log(t, "%s %s %d copper of goods go onto %s's lease (now %d copper, %d left)" % [str(town.cfg.get("works", {}).get(w, {}).get("name", sc.get("names", {}).get(w, w))), said, add, str(rec.get("name", "the farmer")), int(ex["lease_price"]), int(ex["lease_left"])])

	_cellar_store(town, t, fk)


# Spots for the farmhouse or the barn (works.farmhouse / works.barn farm_off_m: [along, across] from the field's middle in the field's own axes; the plan's middle
# there), its front to the field.
static func _farm_house_spots(_town, t: Dictionary, wc: Dictionary, mids: Array, yaws: Array) -> void:
	var farms: Array = t.get("farms", [])

	if farms.is_empty():
		return

	var fk: int = int(wc.get("farm_k", 0))   # works farmhouse_2: the second farm's (gap after F8b-2)

	if fk >= farms.size():
		return

	var r: Dictionary = farms[fk]["rect"]
	var dir: Vector2 = Vector2.from_angle(float(r["dir"]))
	var c: Vector2 = Vector2(float(r["x"]), float(r["z"]))

	for off in wc.get("farm_off_m", [[22.0, 0.0], [-22.0, 0.0], [0.0, 17.0], [0.0, -17.0]]):
		var mid: Vector2 = c + dir * float(off[0]) + dir.orthogonal() * float(off[1])
		var face: Vector2 = (c - mid).normalized()
		mids.append(mid)
		yaws.append(posmod(int(round(rad_to_deg(atan2(face.x, face.y)) / 90.0)) * 90, 360))


# The field's fence: log fence pieces (fence_bp, fence_m long) along a rect fence_out_m outside the field, laid as one build order of sites
# (as a plan building). The middle piece of the side nearest a road is left out: the way in. The spots are worked out once; Pax places
# fence_a_tick of them a tick (gate review #2846: all 33 in one tick was a lag risk), then the order is made.
static func _lay_farm_fence(town, t: Dictionary, sc: Dictionary, fk: int = 0) -> void:
	var fence: String = "farm_fence" + sfx_of(fk)   # farm fk's fence: farm_fence, farm_fence_2

	if not t.has(fence) or str(t[fence].get("state", "")) == "site":   # "site": a farm 2 fence whose site was taken down (ServerTown resets it)
		t[fence] = {"state": "laying", "todo": _farm_fence_spots(town, t, sc, fk), "sites": []}
		town._dirty = true

	var ff: Dictionary = t[fence]
	var todo: Array = ff["todo"]
	var sites: Array = ff["sites"]
	var n: int = mini(maxi(int(sc.get("fence_a_tick", 6)), 1), todo.size())

	if n > 0:
		var r: Dictionary = t["farms"][fk]["rect"]
		town.items.crew_batch(true, town._v3(Vector2(float(r["x"]), float(r["z"]))), maxf(float(r["half_l"]), float(r["half_w"])) + 10.0)   # the rows near the field read once (Lane A #2724)

		for k in n:
			var sp: Array = todo.pop_front()
			var at: Vector2 = Vector2(float(sp[0]), float(sp[1]))
			var got: Dictionary = town.items.crew_place_site(str(sc.get("fence_bp", "log_fence")), town._v3(at), int(sp[2]), str(t["id"]))

			if got.has("id"):
				sites.append([int(got["id"]), snappedf(at.x, 0.1), snappedf(at.y, 0.1), snappedf(town._v3(at).y, 0.1)])

		town.items.crew_batch(false)
		town._dirty = true

	if not todo.is_empty():
		return

	if sites.is_empty():
		t[fence] = {"state": "built"}
		town._log(t, "Pax: no fence piece goes round the field")
		return

	var first: Array = sites.pop_front()
	t[fence] = {"state": "build", "id": int(first[0]), "home": [first[1], first[2]], "at": [first[1], first[2]]}
	t["jobs"].append({"id": "%s_%s_build" % [t["id"], fence], "kind": "build", "works": fence, "name": "the field's fence" if fk == 0 else "the second farm's fence", "site": int(first[0]), "at": [first[1], first[2]],
		"sites": sites, "y": float(first[3]), "built_n": 0, "prio": int(sc.get("prio", 495)), "after": [], "stock": {}, "spare": {}})
	town._order_ready(t["jobs"].back())
	town._dirty = true
	town._log(t, "Pax: a fence round the field, %d pieces; the workers build it" % (sites.size() + 1))


# The fence's piece spots round the field: [x, z, yaw] each, the way in left out.
static func _farm_fence_spots(town, t: Dictionary, sc: Dictionary, fk: int = 0) -> Array:
	var r: Dictionary = t["farms"][fk]["rect"]
	var dir: Vector2 = Vector2.from_angle(float(r["dir"]))
	var side: Vector2 = dir.orthogonal()
	var c: Vector2 = Vector2(float(r["x"]), float(r["z"]))
	var out: float = float(sc.get("fence_out_m", 1.0))
	var piece: float = float(sc.get("fence_m", 2.0))
	var hl: float = float(r["half_l"]) + out
	var hw: float = float(r["half_w"]) + out
	var gate: float = 1.0 if _near_road_d(town, t, c + side * hw) < _near_road_d(town, t, c - side * hw) else -1.0   # the long side toward the road
	var yaw_l: int = posmod(int(round(rad_to_deg(atan2(dir.x, dir.y)))) - 90, 360)   # a piece's long side (its x) along the field's length
	var spots: Array = []

	for s in [1.0, -1.0]:
		var n: int = maxi(int(round(2.0 * hl / piece)), 1)

		for i in n:
			if s == gate and i == n >> 1:
				continue   # the way in

			var at: Vector2 = c + dir * (-hl + piece * (float(i) + 0.5)) + side * s * hw
			spots.append([snappedf(at.x, 0.01), snappedf(at.y, 0.01), yaw_l])

		var m: int = maxi(int(round(2.0 * hw / piece)), 1)

		for i in m:
			var at2: Vector2 = c + dir * s * hl + side * (-hw + piece * (float(i) + 0.5))
			spots.append([snappedf(at2.x, 0.01), snappedf(at2.y, 0.01), posmod(yaw_l + 90, 360)])

	return spots


static func _near_road_d(_town, t: Dictionary, p: Vector2) -> float:
	var best: float = INF

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) in ["road", "path"] and job.has("a"):
			best = minf(best, Geometry2D.get_closest_point_to_segment(p, Vector2(float(job["a"][0]), float(job["a"][1])), Vector2(float(job["b"][0]), float(job["b"][1]))).distance_to(p))

	return best


# The root cellar (cellar_bp) cellar_m beside the farmhouse, on its side away from the field; one site, built as any town works.
static func _lay_root_cellar(town, t: Dictionary, sc: Dictionary, fk: int = 0) -> void:
	var sfx: String = sfx_of(fk)   # farm fk's keys: "" for the first farm, "_2" for the second

	if town._day(town._now()) < int(t.get("cellar_day" + sfx, 0)):
		return

	var lot: Dictionary = town._lot_rect(t, "farmhouse" + sfx)
	var home: Vector2 = Vector2(float(lot["x"]), float(lot["z"])) if not lot.is_empty() else Vector2(float(t["farmhouse" + sfx]["home"][0]), float(t["farmhouse" + sfx]["home"][1]))
	var r: Dictionary = t["farms"][fk]["rect"]
	var away: Vector2 = (home - Vector2(float(r["x"]), float(r["z"]))).normalized()
	var k: int = int(t.get("cellar_try" + sfx, 0))
	var a: float = [0.0, 90.0, -90.0][k % 3]   # behind the house or to a side, never toward the field
	var at: Vector2 = home + away.rotated(deg_to_rad(a)) * float(sc.get("cellar_m", 14.0))
	var got: Dictionary = town.items.crew_place_site(str(sc.get("cellar_bp", "root_cellar")), town._v3(at), 0, str(t["id"]))   # one try a tick (about 10 ms, Lane A #2716)

	if got.has("id"):
		t["root_cellar" + sfx] = {"state": "build", "id": int(got["id"]), "home": [snappedf(at.x, 0.1), snappedf(at.y, 0.1)], "at": [snappedf(at.x, 0.1), snappedf(at.y, 0.1)]}
		t["jobs"].append({"id": "%s_root_cellar%s_build" % [t["id"], sfx], "kind": "build", "works": "root_cellar" + sfx, "name": "the farm's root cellar" if fk == 0 else "farm %d's root cellar" % (fk + 1), "site": int(got["id"]),
			"at": t["root_cellar" + sfx]["at"], "prio": int(sc.get("prio", 495)), "after": [], "stock": {}, "spare": {}})
		town._order_ready(t["jobs"].back())
		town._mark_site(t["jobs"].back())   # its kind and place: _site_live finds the site again after a restart (no works row to read them from)
		town._dirty = true
		town._log(t, "Pax: the root cellar by the farmhouse; the workers build it")
		return

	t["cellar_try" + sfx] = k + 1

	if (k + 1) % 3 == 0:
		t["cellar_day" + sfx] = town._day(town._now()) + 1   # all spots refused: look again tomorrow
		town._dirty = true


# The farmer's winter store (job.own, T3b) into the root cellar once it stands, up to his winter keep in kcal (TownFood.winter_kcal). In
# spring and summer (no keep) the cellar's food goes back into job.own, offered again at his next sale.
static func _cellar_store(town, t: Dictionary, fk: int = 0) -> void:
	var cellar: String = "root_cellar" + sfx_of(fk)

	if not (t.get("works", []) as Array).has(cellar):
		return

	var job: Dictionary = _farm_job(town, t, fk)
	var left: int = TownFood.winter_kcal(town, t, _farm_holder(town, job)) - _cellar_kcal(town, t, fk)

	if TownFood.winter_kcal(town, t, _farm_holder(town, job)) <= 0 and not job.is_empty():   # spring and summer: last winter's store back to his sale (food plan F1)
		var own: Dictionary = job.get("own", {})

		for item in TownFood.foods(town):
			var got: int = town.items.crew_store_take(_cellar_id(town, t, fk), item, _cellar_count(town, t, item, fk)) if _cellar_count(town, t, item, fk) > 0 else 0

			if got > 0:
				own[item] = int(own.get(item, 0)) + got

		job["own"] = own
		return

	for item in (job.get("own", {}) as Dictionary).keys():   # his winter store only: a kept surplus stays in job.own and is offered again (review 3153 #3)
		var k: int = TownFood.kcal_of(town, str(item)) if TownFood.keeps(town, str(item)) else 0   # only a food that keeps (radish, lettuce stay in job.own)
		var room: int = clampi(ceili(float(left) / float(k)), 0, int(job["own"][item])) if k > 0 else 0
		var put: int = town.items.crew_store_add(_cellar_id(town, t, fk), str(item), room) if room > 0 else 0
		left -= put * k
		job["own"][item] = int(job["own"][item]) - put

		if int(job["own"][item]) <= 0:
			job["own"].erase(item)


# Kcal of the larder foods in the farm's root cellar now (0 before it stands).
static func _cellar_kcal(town, t: Dictionary, fk: int = 0) -> int:
	var n: int = 0

	for item in TownFood.foods(town):
		n += _cellar_count(town, t, item, fk) * TownFood.kcal_of(town, item)

	return n


# The root cellar's kcal for a farm order: its own farm's cellar (root_cellar, root_cellar_2).
static func _cellar_of(town, t: Dictionary, job: Dictionary) -> int:
	return _cellar_kcal(town, t, int(job.get("farm", 0)))


# How many of item are in the farm's root cellar now (0 before it stands).
static func _cellar_count(town, t: Dictionary, item: String, fk: int = 0) -> int:
	var cellar: String = "root_cellar" + sfx_of(fk)

	if not (t.get("works", []) as Array).has(cellar) or not t.has(cellar):
		return 0

	return maxi(town.items.crew_store_count(_cellar_id(town, t, fk), item), 0)


# Farm fk's standing root cellar's world id now. World ids are given again at each server start, so the saved id may name another item or
# none: the town's own standing cellar within works_refind_m of where Pax laid it (as server_town._vehicle_live). -1: none there.
static func _cellar_id(town, t: Dictionary, fk: int = 0) -> int:
	var rc: Dictionary = t["root_cellar" + sfx_of(fk)]
	var old: int = int(rc.get("id", -1))
	var home: Array = rc.get("home", [])
	var kind: String = str(rc.get("kind", ""))

	if kind == "":   # the blueprint's structure kind, looked up once (crew_bp_kind walks the blueprint list)
		kind = town.items.crew_bp_kind(str(town.cfg.get("farm", {}).get("farmstead", {}).get("cellar_bp", "root_cellar")))

		if kind != "":
			rc["kind"] = kind

	if home.size() < 2 or kind == "":
		return old

	var live: int = town.items.crew_refind(old, kind, str(t["id"]), town._v3(Vector2(float(home[0]), float(home[1]))), float(town.cfg.get("works_refind_m", 2.0)), 1)

	if live >= 0 and live != old:
		rc["id"] = live
		town._dirty = true

	return live


# Farm fk's farmstead keys: "" for the first farm (farmhouse, root_cellar), "_2" for the second (farmhouse_2, root_cellar_2).
static func sfx_of(fk: int) -> String:
	return "" if fk == 0 else "_%d" % (fk + 1)


# A later farm's farmstead (gap after F8b-2; coordinator 30 Dec 2026): once its farmer is hired, Pax places its farmhouse (works
# farmhouse_<k+1>, beside its field) and then its root cellar by the house, as the first farm's. Their W goes onto that farmer's lease;
# his winter store goes into his own cellar. Then its barn and the fence round its first field, as the first farm's.
static func _farmstead_more(town, t: Dictionary, fc: Dictionary, fk: int) -> void:
	var sc: Dictionary = fc.get("farmstead", {})
	var house: String = "farmhouse" + sfx_of(fk)
	var cellar: String = "root_cellar" + sfx_of(fk)

	if sc.is_empty() or not town.cfg.get("works", {}).has(house) or not t.has("centre"):
		return

	_farmstead_lease(town, t, sc, fk)

	if not t.has(house):
		t[house] = {"state": "site"}
		town._dirty = true

	if str(t[house].get("state", "")) in ["site", "placing"] and town._day(town._now()) >= int(t[house].get("retry_day", 0)):
		town._place_plan(t, house)
		return

	var barn: String = "barn" + sfx_of(fk)
	var fence: String = "farm_fence" + sfx_of(fk)

	if (t.get("works", []) as Array).has(house) and town.cfg.get("works", {}).has(barn):
		if not t.has(barn):
			t[barn] = {"state": "site"}   # its barn once its farmhouse stands, as the first farm's
			town._dirty = true

		if str(t[barn].get("state", "")) in ["site", "placing"] and town._day(town._now()) >= int(t[barn].get("retry_day", 0)):
			if town._place_plan(t, barn):
				return

	if (not t.has(fence) or str(t[fence].get("state", "")) in ["laying", "site"]) and str(t[house].get("state", "")) in ["build", "built"]:
		_lay_farm_fence(town, t, sc, fk)

	if (t.get("works", []) as Array).has(house) and (not t.has(cellar) or str(t[cellar].get("state", "")) == "site"):
		_lay_root_cellar(town, t, sc, fk)   # a site taken down comes back as {"state": "site"} (ServerTown: only root_cellar is erased)


# The farmer's tool classes that are not broken (a harvest without its tool gives half, as for a player).
static func _farmer_tools(town, job: Dictionary) -> Array:
	var out: Array = []

	for id in job.get("workers", []):
		var rec: Dictionary = town.staff.get(str(id), {})

		for cls in town._role_classes("farmer"):
			if town.tools_of(rec, cls) > 0 and not out.has(cls):
				out.append(cls)

	return out


# The crop and seed the farmer sows on block i, at `at` (Vector3.INF: in any season). A block with a crop on it: more of that crop. An empty
# block (rotation, for variety: the game has no soil fertility): the first crop of farm.crops he holds seed for (enough for one square metre)
# that can be sown there now and differs from the block's last crop, else that same crop again. -> [crop, seed], [] for none.
static func _farm_seed(town, job: Dictionary, f: Dictionary, i: int, empty: bool, at: Vector3) -> Array:
	var last: String = str(f.get("last", {}).get(str(i), ""))
	var again: Array = []

	for crop in ([last] if not empty and last != "" else town.cfg.get("farm", {}).get("crops", [])):
		for sow_id in town.items.crew_crop_seeds(str(crop)):
			if int(job["stock"].get(str(sow_id), 0)) < maxi(int(town.items.crew_sow_count(str(sow_id))), 1):
				continue

			if at != Vector3.INF and not town.items.crew_sowable_now(str(sow_id), at):
				continue   # out of season here (autumn: wheat or turnips, not carrots)

			if str(crop) != last:
				return [str(crop), str(sow_id)]

			if again.is_empty():
				again = [str(crop), str(sow_id)]

	return again


# A harvest's goods: seed and grain the fields need for their next sowing stay in the order's stock (farm.keep_cells square metres of each
# for each field, F8c-1);
# the rest goes in the pack for the yard.
static func _farm_keep(town, t: Dictionary, job: Dictionary, item: String, n: int) -> void:
	var per: int = int(town.items.crew_sow_count(item))
	var keep: int = 0

	if per > 0:
		var fields: int = maxi(TownFarmMore.rects(town, t, int(job.get("farm", 0))).size(), 1)   # seed for a sowing of every field of his farm (F8c-1)
		keep = maxi(per * int(town.cfg.get("farm", {}).get("keep_cells", 200)) * fields - int(job["stock"].get(item, 0)), 0)

	var kept: int = mini(keep, n)

	if kept > 0:
		job["stock"][item] = int(job["stock"].get(item, 0)) + kept

	if n - kept > 0:
		var num: String = str(town.items.town_item_number(item))
		job["pack"][num] = int(job["pack"].get(num, 0)) + n - kept


# Threshing by hand (recipes thresh_*: farm.thresh {sheaf: [grain, sheaves, grain out]}): up to thresh_a_step a step. -> true when any.
static func _farm_thresh(town, t: Dictionary, job: Dictionary) -> bool:
	var left: int = int(town.cfg.get("farm", {}).get("thresh_a_step", 20))
	var did: bool = false

	for sheaf in town.cfg.get("farm", {}).get("thresh", {}):
		var row: Array = town.cfg["farm"]["thresh"][sheaf]
		var num: String = str(town.items.town_item_number(str(sheaf)))

		while left > 0 and int(job["pack"].get(num, 0)) >= int(row[1]):
			job["pack"][num] = int(job["pack"][num]) - int(row[1])

			if int(job["pack"][num]) <= 0:
				job["pack"].erase(num)

			_farm_keep(town, t, job, str(row[0]), int(row[2]))
			left -= 1
			did = true

	return did


# The pack to the yard. Sheaves short of a threshing lot stay with him (job.held, back in the pack when he returns): he threshes them by hand
# later, never sells them (Lane C #2833: 11 sheaves carried in small rests).
static func _farm_to_yard(town, job: Dictionary) -> bool:
	for sheaf in town.cfg.get("farm", {}).get("thresh", {}):
		var num: String = str(town.items.town_item_number(str(sheaf)))

		if job["pack"].has(num):
			job["held"] = job.get("held", {})
			job["held"][num] = int(job["held"].get(num, 0)) + int(job["pack"][num])
			job["pack"].erase(num)

	job.erase("spot")

	if (job["pack"] as Dictionary).is_empty():
		return false   # only sheaves: nothing to carry

	town._to_yard(job)
	return true


# The weight of the farmer's pack (kg).
static func _farm_pack_kg(town, job: Dictionary) -> float:
	var kg: float = 0.0

	for num in job.get("pack", {}):
		kg += float(town.items.crew_item_kg(town.items.town_item_id(int(num)))) * float(job["pack"][num])

	return kg
