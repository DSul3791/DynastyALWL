extends RefCounted

# The stone tools order's goods from the yard (thread "Stop the town running out of money", 28 Dec 2026). Lane B 7873c876 and Lane A
# 6bcd5350: from d1 the tools order ended each morning at about 06:10 with "no more loose stick within 60 m of the fire", so the town sold
# 7 tools (66 copper) in 7 days. The yard held 238 sticks, 515 plant fibre and 1,082 stone (the gatherers' goods). The same crew now walks
# to the yard for the goods the yard holds over its quota (t.inventory), carries a load to its pile by the fire and drops it there
# (_gather_hand's carry leg); with none spare there, it gathers loose goods on the ground as before, the reach widening to
# startup.fuel_gather_m (BuildOrder.widen). Static funcs with the town (ServerTown) as the first argument (R-NPC-JOB-SETS).
# shortcut: the crew takes from the yard's goods piles only, not the warehouse crates.


# A tools hand's trip for `want`: from the yard while it holds `want` over its quota, else on the ground (ServerTown._gather_hand).
static func hand(town, t: Dictionary, rec: Dictionary, npc: Dictionary, job: Dictionary, want: String) -> Dictionary:
	var id: String = str(rec["id"])
	var trips: Dictionary = job.get("trips", {})
	job["trips"] = trips
	var trip: Dictionary = trips.get(id, {})

	if trip.is_empty() and want != "" and yard_spare(town, t, want) > 0:
		trip = {"kind": want, "yard": true, "ms": SimTime.msec()}
		trips[id] = trip
		town._dirty = true

	if not bool(trip.get("yard", false)) or trip.has("carry"):
		return town._gather_hand(t, rec, npc, job, want)   # on the ground, or the load on its way to the fire

	var kind: String = str(trip["kind"])
	var y: Dictionary = t["yard"]
	var at: Vector3 = town._goods_spot(y, town._goods_slot(y, str(town.items.town_item_number(kind))))

	if SimTime.msec() - int(trip.get("ms", 0)) > int(float(town.cfg.get("startup", {}).get("trip_s", 120.0)) * 3.0 * 1000.0) or SimTime.msec() < int(trip.get("ms", 0)):
		trips.erase(id)   # no way to the yard in time (or a restart): the next trip looks again
		return {"work": false}

	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > 1.2:
		return {"goal": town._via_road(rec, npc, at), "mps": 1.6}

	var n: int = town._pile_take(t, kind, mini(town._carry_most(kind), yard_spare(town, t, kind)))

	if n <= 0:
		trips.erase(id)   # someone took it first
		return {"work": false}

	trip["carry"] = n
	var took: Dictionary = t.get("tools_yard", {})   # today's count for the admin report (TownMoney.report)

	if int(took.get("day", -1)) != town._day(town._now()):
		took = {"day": town._day(town._now()), "goods": {}}

	took["goods"][kind] = int(took["goods"].get(kind, 0)) + n
	t["tools_yard"] = took
	town._dirty = true
	return {"work": true}   # he picks up the load at the yard


# How many of `item` the yard's goods piles hold over the town's quota for it (Tom's count, t.inventory [have, quota]); 0 before the yard
# is done or before the first count.
static func yard_spare(town, t: Dictionary, item: String) -> int:
	var row: Array = t.get("inventory", {}).get(item, [])

	if row.size() < 2 or not t.has("yard") or not town._yard_done(t):
		return 0

	var over: int = town._yard_count(t, item) + town._camp_has(t, item) - int(row[1])
	return clampi(over, 0, town._pile_count(t, item))
