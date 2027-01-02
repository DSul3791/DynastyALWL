extends RefCounted

# The blacksmith's instruction set (Dave 25 Dec 2026, R-NPC-JOB-SETS: one set a job title, never combined): his day at the smithy (tools
# and parts by recipe), his fetch and lay walks and what the town wants from him. The mend, smelt and kiln steps stay in server_town.gd for now. Static functions; `town` is the ServerTown
# node. Moved out of server_town.gd as it was (no rule change). Tom's buys for the smith and the smithy building stay there.

# The smith's step (TOWN_ECONOMY.md town works; Dave 20 Dec 2026: "the minute we had a smithy he should've been making everything the town
# needs"). In this order, the first he can do:
# 0. mend one tool a worker handed in (_mend_step), into the tool store;
# 1. one tool a worker misses, by its recipe (works.blacksmithy.tools, the iron tier, once the Improved smithy stands and he has its inputs;
#    else works.blacksmith.tools_better, then works.blacksmith.tools: class -> item); it goes into the town's tool store (_check_tools). Tools
#    and mends use only the town's own metal (Dave 23 Dec 2026: the miners' copper and tin ore, smelted here); Tom buys none for them, and
#    until there is enough the workers make their own stone tools (_make_own);
# 2. one batch of a part the building sites wait for (works.blacksmith.makes: nails, hinges, the bronze for them), onto the yard's goods piles;
# 3. with the smelter: smelt_a_step ore off the yard's piles into ingots (works.smelter.smelt: 1 ore and 1 fuel an ingot, as the smelter's jobs)
#    while the yard holds fewer than keep_ingots of them;
# 4. with the kiln: one yard log to charcoal (works.kiln.charcoal_a_log) while the yard holds fewer than keep_charcoal.
# His ingots, fuel and the rest come off the yard's piles, then his order's stock (Tom buys them, _buy_for_builds); the sticks he gathers
# himself onto the pile by the fire (gather_goods, _gather_hand; NPC same rules, Dave 23 Dec 2026). Nothing to do with what he has: the order lists what he lacks for Tom ("needs") and waits for the day.
# NPC same rules (Dave 23 Dec 2026: no goods out of the air): he works only from what he holds (job "hold"). An input that is in the town's
# stock but not in his hands is a fetch (job "smith_fetch"; "fetch" is the camp gatherer's key): he walks to the spot of each (Tom's stock at the yard's goods end, the warehouse crate,
# the yard's goods pile, a log pile) and takes it there. What he makes (job "made") he carries to the yard's goods end and lays it there.
# The tools and weapons go into the town's stores as before.
# shortcut: a hand-gathered input (gather_goods: sticks) is taken at the make with no walk, from his stock, a crate, a yard pile or the pile
# by the fire, as the builders take theirs (_build_take).
# shortcut: inputs he fetched for a recipe that is no longer wanted (the ingots reached keep_ingots meanwhile) stay in his hands until a
# recipe uses them; Tom, the builders and the keeper do not see them. Each make is a fetch walk, the make and a lay walk, so the smith
# makes about a third as much an hour as before (smith_steps_per_hour 4 unchanged).
static func _smith_step(town, t: Dictionary, job: Dictionary) -> bool:
	if job.has("go"):   # at the spot he walked to
		_smith_arrive(town, t, job)
		return false

	_smith_work(town, t, job)
	_smith_go(town, t, job)
	return false


# At the walked-to spot: the made goods down at the goods end, or the fetch item taken from that one place; then the next walk.
static func _smith_arrive(town, t: Dictionary, job: Dictionary) -> void:
	var go: Dictionary = job["go"]
	job.erase("go")

	if str(go.get("to", "")) == "lay":
		_smith_lay(town, t, job, str(go.get("item", "")))
	else:
		var item: String = str(go.get("item", ""))
		var fetch: Dictionary = job.get("smith_fetch", {})
		town._smith_hold(job, item, _smith_take_at(town, t, job, item, int(fetch.get(item, 0)), str(go.get("from", "")), str(go.get("kind", ""))))
		fetch.erase(item)   # one stop an item: a short take (a player bought some) is decided again at the forge

	_smith_go(town, t, job)


# The smith's next walk: the made goods to the yard's goods end first, then the spot of the next fetch item. A spot the server cannot place
# (no yard yet, a test fake): taken in place, as the builders' carry (_fetch_spot). Nothing left: back to the forge (no "go").
static func _smith_go(town, t: Dictionary, job: Dictionary) -> void:
	var y: Dictionary = t.get("yard", {})

	var made: Dictionary = job.get("made", {})

	if not made.is_empty():
		if not y.has("half_l"):
			_smith_lay(town, t, job, "")
		else:
			var item: String = str(made.keys()[0])   # each kind at its own goods pile (_yard_goods lays kind k at _goods_spot k)
			var goods: Array = y.get("goods", [])
			var k: int = goods.find(str(town.items.town_item_number(item)))
			var g: Vector3 = town._goods_spot(y, k if k >= 0 else goods.size())
			job["go"] = {"to": "lay", "item": item, "at": [g.x, g.y, g.z]}
			town._dirty = true
			return

	var fetch: Dictionary = job.get("smith_fetch", {})

	for item in fetch.keys():
		var sp: Dictionary = _smith_spot(town, t, job, str(item))

		if sp.is_empty():
			fetch.erase(item)   # gone from the town's stock meanwhile
			continue

		if sp["at"] == Vector3.INF:
			town._smith_hold(job, str(item), _smith_take_at(town, t, job, str(item), int(fetch[item]), str(sp["from"]), str(sp["kind"])))
			fetch.erase(item)
			continue

		var at: Vector3 = sp["at"]
		job["go"] = {"to": "take", "item": str(item), "from": str(sp["from"]), "kind": str(sp["kind"]), "at": [at.x, at.y, at.z]}
		town._dirty = true
		return

	job.erase("smith_fetch")


# Where the smith takes `item`, in the order _smith_take_at reads: {from, kind, at}; {} when the town has none.
static func _smith_spot(town, t: Dictionary, job: Dictionary, item: String) -> Dictionary:
	var y: Dictionary = t.get("yard", {})
	var placed: bool = town.items.has_method("crew_item_pos")

	if item == "log":
		for kind in y.get("pile_order", []):
			var id: int = int(y.get("piles", {}).get(kind, -1))

			if int(town.items.crew_pile_count(id, str(t["id"]))) > 0:
				return {"from": "log", "kind": str(kind), "at": town.items.crew_item_pos(id) if placed else Vector3.INF}

		return {}

	if int(job.get("stock", {}).get(item, 0)) > 0:   # Tom's buys wait at the yard's goods end (carry limit a)
		return {"from": "stock", "kind": "", "at": town._goods_spot(y, 0) if y.has("half_l") else Vector3.INF}

	if town._crate_count(t, item) > 0:
		return {"from": "crate", "kind": "", "at": town.items.crew_item_pos(town._crate_of(t, item, false)) if placed else Vector3.INF}

	for kind in y.get("goods", []):
		if town.items.town_item_id(int(kind)) == item and int(town.items.crew_pile_count(int(y["piles"].get(kind, -1)), str(t["id"]))) > 0:
			return {"from": "pile", "kind": str(kind), "at": town.items.crew_item_pos(int(y["piles"][kind])) if placed else Vector3.INF}

	return {}


# Takes up to n of item from that one place only: how many it took.
static func _smith_take_at(town, t: Dictionary, job: Dictionary, item: String, n: int, from: String, kind: String) -> int:
	if n <= 0:
		return 0

	match from:
		"stock":
			return town._stock_take(job, item, n)
		"crate":
			return town._crate_take(t, item, n)
		"pile":
			return int(town.items.crew_pile_take(int(t.get("yard", {}).get("piles", {}).get(kind, -1)), str(t["id"]), n)[1])
		"log":
			return int(town.items.crew_pile_take(int(t.get("yard", {}).get("piles", {}).get(kind, -1)), str(t["id"]), n)[1])

	return 0


# Lays the made `item` (all made goods when ""; no yard spot) on the yard's goods piles.
static func _smith_lay(town, t: Dictionary, job: Dictionary, item: String) -> void:
	var made: Dictionary = job.get("made", {})

	for it in made.keys():
		if item == "" or str(it) == item:
			town._yard_goods(t, str(town.items.town_item_number(str(it))), int(made[it]))
			made.erase(it)

	if made.is_empty():
		job.erase("made")


static func _smith_work(town, t: Dictionary, job: Dictionary) -> void:
	var want: Dictionary = town._tools_wanted(t)
	var needs: Array = []

	if town._mend_step(t, job, []):   # tools: from the town's own ore only, nothing on Tom's buy list (Dave 23 Dec 2026)
		job.erase("needs")
		return

	for cls in want:
		var ids: Array = _smith_tool_ids(town, t, cls)

		for k in ids.size():
			var item: String = str(ids[k])
			var r: Dictionary = town.items.crew_recipe(item)

			if r.is_empty():
				continue

			if _smith_part_first(town, t, job, r, []):
				job.erase("needs")
				return   # this step made the bronze for it; the tool is the next step

			if not _smith_craft(town, t, job, r, [], 1):
				continue   # the best tier he has the town's own metal for (Dave 23 Dec 2026: the miners' copper and tin, smelted here; Tom buys none)

			var tool: Dictionary = town.items.town_tool(item)
			var store: Array = t.get("tool_store", [])
			store.append({"id": item, "class": cls, "uses": float(tool.get("uses", 0))})
			t["tool_store"] = store
			t["tools_made"] = int(t.get("tools_made", 0)) + 1

			job.erase("needs")

			town._log(t, "the smith made a %s (%d in the store)" % [item, store.size()])
			return

	for item in _smith_parts_wanted(town, t, job.get("hold", {})):   # the sites' parts before a guard's weapon (coordinator 28 Dec 2026, Lane A 6bcd5350: maces took the ore before the hall's nails)
		var r: Dictionary = town._part_recipe(item)

		if r.is_empty() or not _smith_craft(town, t, job, r, needs, 1):
			continue

		town._smith_out(job, item, int(r["gives"]))
		t["parts_made"] = int(t.get("parts_made", 0)) + int(r["gives"])
		job.erase("needs")
		town._log(t, "the smith made %d %s for the building sites" % [int(r["gives"]), item])
		return

	var weapon: String = town._weapon_wanted(t)   # a guard's weapon, after the workers' tools and any site part he can make now
	var wr: Dictionary = town.items.crew_recipe(weapon) if weapon != "" else {}

	for need in wr.get("needs", []):   # a part of his own in it (the bronze for a bronze mace): that first
		var part: Dictionary = town._part_recipe(str(need[0])) if _smith_makes(town, t, str(need[0])) and town._yard_count(t, str(need[0])) + int(job.get("hold", {}).get(str(need[0]), 0)) < int(need[1]) else {}

		if not part.is_empty() and _smith_craft(town, t, job, part, needs, 1):
			town._smith_out(job, str(need[0]), int(part["gives"]))
			job.erase("needs")
			town._log(t, "the smith made %d %s for a guard's weapon" % [int(part["gives"]), str(need[0])])
			return

	if not wr.is_empty() and _smith_craft(town, t, job, wr, needs, 1):
		var ws: Array = t.get("weapon_store", [])
		ws.append(weapon)
		t["weapon_store"] = ws
		job.erase("needs")
		town._log(t, "the smith made a %s for the guards" % weapon)

		for id in t["staff"]:   # straight to a guard who has none, not at the next pay
			if str(town.staff.get(str(id), {}).get("role", "")) == "guard" and str(town.staff[str(id)].get("weapon", "")) == "" and not town.staff[str(id)].has("store_due") and town._guard_buy_of(t, town.staff[str(id)]) == "":
				town._arm_guard(t, town.staff[str(id)], 0, true)   # from the store only: no buy
				break

		return

	job.erase("station_busy")

	if town._smelt_step(t, job, needs) or town._kiln_step(t, job):
		job.erase("needs")
		return

	if bool(job.get("station_busy", false)):
		job.erase("needs")   # the smelter or kiln is still at work on what he needs (town_station_time.gd): he waits, Tom buys nothing
		return

	if not (job.get("smith_fetch", {}) as Dictionary).is_empty():
		job.erase("needs")   # on his way to fetch: nothing for Tom
		return

	job["needs"] = needs

	if not needs.is_empty() and str(job.get("fetch", "")) == "":
		job["blocked_day"] = town._day(town._now())   # nothing to make it from until Tom's next buy (not while he is out gathering sticks)

		if bool(town.cfg.get("buy_in_person", true)) and int(t.get("buy_due", -1)) < town._day(town._now()):   # Tom goes for it now (Lane A 6908271a: the smith stood "no goods" 1.6 h before the buy)
			t["buy_due"] = town._day(town._now())
			t["buy_reserve"] = town._buy_reserve(t)

	return


# The tools of class `cls` the town's smiths make now, the best tier first: works.blacksmithy.tools (iron) once the Improved smithy stands,
# then works.blacksmith.tools_better (bronze, from the smith's own bronze), then works.blacksmith.tools (copper). NPC same rules (Dave
# 23 Dec 2026): iron ore needs a bronze or better pick, as a player's, so the smithy makes bronze picks.
static func _smith_tool_ids(town, t: Dictionary, cls: String) -> Array:
	var out: Array = []

	for wk in [["blacksmithy", "tools"], ["blacksmith", "tools_better"], ["blacksmith", "tools"]]:
		var item: String = str(town.cfg.get("works", {}).get(wk[0], {}).get(wk[1], {}).get(cls, ""))

		if item != "" and (t.get("works", []) as Array).has(wk[0]) and not out.has(item):
			out.append(item)

	return out


# A part of the smith's own in tool recipe `r` (the bronze for a bronze pick) that he lacks: one batch of it, by its recipe, into his
# order's stock. True when he made it. What the part needs and nobody holds goes on `needs` (Tom's buy list), for `times` of recipe `r`.
static func _smith_part_first(town, t: Dictionary, job: Dictionary, r: Dictionary, needs: Array, times: int = 1) -> bool:
	for need in r.get("needs", []):
		var nid: String = str(need[0])

		if not _smith_makes(town, t, nid) or int(job.get("hold", {}).get(nid, 0)) + int(job.get("stock", {}).get(nid, 0)) + town._yard_count(t, nid) >= int(need[1]):
			continue

		var part: Dictionary = town._part_recipe(nid)

		if part.is_empty() or not _smith_craft(town, t, job, part, needs, ceili(float(int(need[1]) * maxi(times, 1)) / float(maxi(int(part["gives"]), 1)))):
			return false

		var stock: Dictionary = job.get("stock", {})
		stock[nid] = int(stock.get(nid, 0)) + int(part["gives"])
		job["stock"] = stock
		town._log(t, "the smith made %d %s for a tool" % [int(part["gives"]), nid])
		return true

	return false


# Whether the town's smith makes `item` for the building sites (works.blacksmith.makes once the smithy stands; works.blacksmithy.makes, the
# iron goods, once the Improved smithy stands).
static func _smith_makes(town, t: Dictionary, item: String) -> bool:
	for w in ["blacksmith", "blacksmithy"]:
		if (t.get("works", []) as Array).has(w) and (town.cfg.get("works", {}).get(w, {}).get("makes", []) as Array).has(item) and preload("res://src/stream/town_stations.gd").ok(town, t, item):
			return true   # and its player station stands (bronze: the smelter by his forge; R-NPC-SAME-RULES, town.json part_station)

	return false


# Every part the town's smiths make now: works.blacksmith.makes, and works.blacksmithy.makes (iron goods) once the Improved smithy stands
# (Lane A #2728: the iron list was not read, so the smith saw no demand for hinges or windows).
static func _smith_makes_list(town, t: Dictionary) -> Array:
	var out: Array = []

	for w in ["blacksmith", "blacksmithy"]:
		if (t.get("works", []) as Array).has(w):
			out.append_array(town.cfg.get("works", {}).get(w, {}).get("makes", []))

	return out


# One craft of recipe r (times `times` for the needs list) from the smith's stock and the yard's piles: true when made (its needs taken). Short:
# what he lacks goes on `needs` for Tom (not a part he makes himself: that he makes first, _smith_parts_wanted).
static func _smith_craft(town, t: Dictionary, job: Dictionary, r: Dictionary, needs: Array, times: int) -> bool:
	if not (job.get("smith_fetch", {}) as Dictionary).is_empty():
		return false   # a fetch for an earlier recipe is under way: that recipe first

	var short: bool = false
	var hold: Dictionary = job.get("hold", {})
	var away: Dictionary = {}

	for need in r["needs"]:
		var nid: String = str(need[0])
		var by_hand: bool = town._hand_gathered(job, nid)
		var held: int = int(hold.get(nid, 0))
		var have: int = held + int(job.get("stock", {}).get(nid, 0)) + town._yard_count(t, nid) + (maxi(town._camp_has(t, nid), 0) if by_hand else 0)

		if have < int(need[1]):
			short = true

			if by_hand and t.has("centre") and not town._none_today(job, nid):
				job["fetch"] = nid   # he goes for the sticks himself (_gather_hand; NPC same rules, Dave 23 Dec 2026)
			elif by_hand:
				needs.append([nid, int(need[1])])   # none in reach today: he waits for the day (Tom buys no gathered goods)
			elif not _smith_makes(town, t, nid):
				needs.append([nid, int(need[1]) * maxi(times, 1) - town._yard_count(t, nid) - held])   # T2 review: Tom takes the order's stock off himself (_buy_for_builds)
		elif held < int(need[1]) and not by_hand:
			away[nid] = int(need[1]) - held

	if short:
		return false

	if not away.is_empty():
		job["smith_fetch"] = away   # NPC same rules: he walks for it (_smith_go)
		return false

	for need in r["needs"]:
		var nid2: String = str(need[0])
		var from_hold: int = mini(maxi(int(hold.get(nid2, 0)), 0), int(need[1]))
		hold[nid2] = int(hold.get(nid2, 0)) - from_hold

		if from_hold < int(need[1]):
			_smith_take(town, t, job, nid2, int(need[1]) - from_hold)   # a hand-gathered input: his stock, then the pile by the fire

	job["hold"] = hold
	return true


# Takes n of a hand-gathered item for the smith: his order's stock, then the yard's pile, then the pile by the fire.
static func _smith_take(town, t: Dictionary, job: Dictionary, item: String, n: int) -> void:
	var stock: Dictionary = job.get("stock", {})
	var from_stock: int = mini(int(stock.get(item, 0)), n)

	if from_stock > 0:
		stock[item] = int(stock[item]) - from_stock

	job["stock"] = stock
	var rest: int = n - from_stock - town._yard_take(t, item, n - from_stock)

	if rest > 0:
		town._camp_take(t, item, rest)   # the sticks he gathered, off their pile by the fire


# The smith's parts the building sites wait for, a part he makes from (the bronze for bronze nails) before it: each order's site, its waiting
# sites and the next look_ahead, less what the yard's piles hold.
static func _smith_parts_wanted(town, t: Dictionary, hold: Dictionary = {}) -> Array:   # hold: what the smith carries (counts as his)
	var makes: Array = _smith_makes_list(town, t)
	var demand: Dictionary = _smith_parts_demand(town, t)
	var out: Array = []

	for item in demand:
		if int(demand[item]) <= town._yard_count(t, item):
			continue

		for need in town._part_recipe(item).get("needs", []):   # its bronze first
			if makes.has(str(need[0])) and town._yard_count(t, str(need[0])) + int(hold.get(str(need[0]), 0)) < int(need[1]) and not out.has(str(need[0])):
				out.append(str(need[0]))

		if not out.has(item):
			out.append(item)

	return out


# How many of each smith part (works.blacksmith.makes) the open building orders wait for: each order's site, its waiting sites and the next
# look_ahead sites. A make_parts part the builders make counts the smith parts in its recipe (a cart wheel's iron band).
static func _smith_parts_demand(town, t: Dictionary) -> Dictionary:
	var makes: Array = _smith_makes_list(town, t)
	var demand: Dictionary = {}

	if makes.is_empty():
		return demand

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) != "build" or str(job.get("state", "")) == "done" or not job.has("site"):
			continue

		var ids: Array = [int(job["site"])]

		for r in job.get("waiting", []):
			ids.append(int(r[0]))

		for r in (job.get("sites", []) as Array).slice(0, int(town.cfg.get("works", {}).get(str(job.get("works", "")), {}).get("look_ahead", 20))):
			ids.append(int(r[0]))

		for id in ids:
			for row in town.items.crew_site_needs(id).get("needs", []):
				if makes.has(str(row[0])):
					demand[str(row[0])] = int(demand.get(str(row[0]), 0)) + int(row[1])
				elif (town.cfg.get("make_parts", []) as Array).has(str(row[0])):   # a part the builders make (a cart wheel, an axle): the smith part in it
					var pr: Dictionary = town._part_recipe(str(row[0]))   # (Lane A d23e9ba4: no iron band for 12 days; the handcart and the wagon never started)
					var crafts: int = ceili(float(row[1]) / float(maxi(int(pr.get("gives", 1)), 1)))

					for need in pr.get("needs", []):
						if makes.has(str(need[0])):
							demand[str(need[0])] = int(demand.get(str(need[0]), 0)) + int(need[1]) * crafts

	return demand


# The ingots the smith needs for the parts the open building orders wait for (_smith_parts_demand, less the yard's parts), a part he makes
# from (bronze) opened into its own ingots, less the ingots on the yard's piles. Tom buys the ore for them (coordinator 20 Dec 2026, Lane A
# #2726: the smith's order asked for 1 ingot, so Tom bought 1 ore).
static func _smith_ingot_demand(town, t: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var demand: Dictionary = _smith_parts_demand(town, t)

	for item in demand:
		town._part_ingots(t, item, int(demand[item]) - town._yard_count(t, item), out, 0)

	for ingot in out.keys():
		out[ingot] = maxi(int(out[ingot]) - town._yard_count(t, ingot), 0)

	return out
