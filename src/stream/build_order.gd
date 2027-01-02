extends RefCounted

# The smithy sites and saved towns' build orders (R-NPC-TOWN-BUILD-ORDER; Dave 22 Dec 2026, and 26 Dec 2026: "the smithy with a smelter to be
# built by day 2"). Static funcs on the town (server_town.gd keeps thin wrappers). Moved out of server_town.gd to keep its line count under
# tools/check_job_sets.py MAX_LINES (review of PR #3113).

# The yard smithy as soon as the yard is set (works.blacksmith.early; without it, once the sawmill stands); the Blacksmith shop plan (works.smithy_shop) once the smithy and the sawmill stand. Places the
# smithy shop when no other site was placed this tick. Returns placed (true when a site was placed now or before in this tick).
static func smithy_sites(town, t: Dictionary, placed: bool) -> bool:
	var go_early: bool = bool(town.cfg.get("works", {}).get("blacksmith", {}).get("early", false)) or (t.get("works", []) as Array).has("sawmill")   # no early flag: after the sawmill, as before
	var can_lay: bool = town.items != null and town.items.has_method("crew_place_site")

	if go_early and can_lay and (t.has("yard") or preload("res://src/stream/town_zones.gd").ring_ok(town, t, "blacksmith")) and not t.has("blacksmith") and str(t.get("camp", {}).get("state", "built")) == "built" and town._near_lot_ready(t, "blacksmith"):   # after the camp: both draw on the fire's stone pile (Lane A 9572333c: the smithy took it, the camp stood still)
		t["blacksmith"] = {"state": "site"}   # the Primitive smithy on the centre's works ring (root-cause plan R4), else in the yard (Dave 26 Dec 2026: by day 2)
		town._dirty = true

	if (t.get("works", []) as Array).has("blacksmith") and (t.get("works", []) as Array).has("sawmill") and not t.has("smithy_shop") \
			and town.cfg.get("works", {}).has("smithy_shop") and town._near_lot_ready(t, "smithy_shop"):
		t["smithy_shop"] = {"state": "site"}   # the Blacksmith shop plan (house, shop, store) where the ladder had the smithy: after the warehouse
		town._dirty = true

	if not placed and str(t.get("smithy_shop", {}).get("state", "")) in ["site", "placing"] and town._day(town._now()) >= int(t["smithy_shop"].get("retry_day", 0)):
		placed = town._place_plan(t, "smithy_shop")
		town._dirty = true

	return placed


# Dave 26 Dec 2026: the smithy is the Primitive smithy in the yard; the Blacksmith shop plan is works.smithy_shop. A town saved with the shop
# plan as works.blacksmith (it has "keep" once built, "sites" while laid): built, it stands as both (the smith keeps working there);
# being laid, it becomes the smithy shop with its build orders, and the yard smithy is laid fresh.
static func smithy_shop_split(town, t: Dictionary) -> void:
	var b: Dictionary = t.get("blacksmith", {}) if t.get("blacksmith") is Dictionary else {}

	if t.has("smithy_shop") or not (b.has("keep") or b.has("sites")) or not town.cfg.get("works", {}).has("smithy_shop"):
		return

	t["smithy_shop"] = b.duplicate(true)

	if (t.get("works", []) as Array).has("blacksmith"):
		(t["works"] as Array).append("smithy_shop")
		return

	t.erase("blacksmith")

	for job in t.get("jobs", []):
		if str(job.get("works", "")) == "blacksmith":
			job["works"] = "smithy_shop"


# A town's build or lot order for one of its works, saved before the build order ladder changed (Dave 22 Dec 2026, R-NPC-TOWN-BUILD-ORDER): it
# takes its prio from works.<w>.prio again (a lot 5 less, as _level_lot), so a saved town builds in the new order too. The sawmill's order has
# no "works" key and a lot none either: their ids name the works.
static func works_prio(town, t: Dictionary, job: Dictionary) -> void:
	var kind: String = str(job.get("kind", ""))

	if not kind in ["build", "lot"] or str(job.get("state", "")) == "done":
		return

	var id: String = str(job.get("id", ""))
	var w: String = str(job.get("works", ""))

	if kind == "lot":
		w = id.trim_prefix("%s_" % t["id"]).get_slice("_lot", 0)
	elif id == "%s_sawmill" % t["id"]:
		w = "sawmill"

	var wc: Dictionary = town.cfg.get("works", {}).get(w, {})

	if wc.has("prio"):
		job["prio"] = int(wc["prio"]) - (5 if kind == "lot" else 0)


# An early works' build or lot order (works.<w>.early: the day-2 yard smithy and its smelter). Its loose stone is gathered by hand and its
# logs come from the centre clearing, as the camp's (Lane A 13dca56b: no stone for sale, the smithy waited all day 3).
static func early(town, job: Dictionary) -> bool:
	return str(job.get("kind", "")) in ["build", "lot"] and bool(town.cfg.get("works", {}).get(str(job.get("works", "")), {}).get("early", false))


# An early works' hand-gathering happens at its own site (Lane A 8cc822eb: the yard smithy stood 180 m from the fire; each carry to the fire's
# pile and back took more than Tom's crew-check hour): the search starts at the order's spot and the carry goes into the site's stock, which
# _build_take reads first. Every other order keeps the fire: the search round the centre stone, the carry to the fire's piles.
# A road camp's own order (town_front_camp.gd: works "rcamp<site>_<k>", its beds "..._beds") gathers at its camp too (live 16460 d148-151: the
# beds' straw was looked for round the town fire 900 m away; each trip timed out on the walk, so 6 hands made no progress and Sea Lane had none).
static func own_site(town, job: Dictionary) -> bool:
	return job.has("at") and (early(town, job) or (str(job.get("kind", "")) == "build" and str(job.get("works", "")).begins_with("rcamp")))


static func gather_mid(town, t: Dictionary, job: Dictionary) -> Vector2:
	if own_site(town, job):
		return Vector2(float(job["at"][0]), float(job["at"][1]))

	return Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))


static func drop_spot(town, t: Dictionary, job: Dictionary, item: String) -> Vector3:
	return town._v3(gather_mid(town, t, job)) if own_site(town, job) else town._camp_pile_spot(t, item)


static func drop(town, t: Dictionary, job: Dictionary, item: String, n: int) -> void:
	if not own_site(town, job):
		town._camp_put(t, item, n)
		return

	var store: String = "stock" if early(town, job) else "spare"   # a road camp's: on its site (spare; stock is Tom's buys at the yard, _fetch_spot)
	var held: Dictionary = job.get(store, {})
	held[item] = int(held.get(item, 0)) + n
	job[store] = held


# An early works' goods are bought the day Pax lays it (Lane A 739f1cb2: the smithy was laid after Tom's buy of the day, its clay came two days
# later and it stood on day 3): Tom's buy is due again today, so his next round today goes to the stalls for it (_sell_round, _buy_for_builds).
static func buy_now(town, t: Dictionary, job: Dictionary) -> void:
	if early(town, job) and bool(town.cfg.get("buy_in_person", true)):
		t["buy_due"] = town._day(town._now())
		t["buy_reserve"] = town._buy_reserve(t)


# Tom's walk to the yard for the day's lot (_sell_round) gives up after startup.yard_walk_h game hours (Lane A 739f1cb2 and 268b151c: each round
# set out at 10:00, after the morning's sale at the stalls, and sold only at 09:00 the next morning, so a buy waited a day; 600 real s of walk_s
# never ran out in a shift): he goes on to the stalls without the lot; the next round takes it. True while he still walks to the yard.
static func yard_walk_on(town, t: Dictionary, walk: Dictionary) -> bool:
	if not walk.has("yard_s") or town._now() < float(walk["yard_s"]):
		walk["yard_s"] = town._now()   # first step of the walk

	if town._now() - float(walk["yard_s"]) <= float(town.cfg.get("startup", {}).get("yard_walk_h", 2.0)) * 3600.0:
		return true

	walk["yard"] = false
	walk["lot"] = []
	town._log(t, "Tom cannot get to the yard's goods; he goes on to the vendors without the lot")
	return false


# A hand-gathering trip (_gather_hand) is work: a pick-up or a drop at the fire's pile marks the order and the worker for Tom's crew check
# (Lane A 9572333c: a smithy builder out for stone was called back for "no progress in an hour").
static func trip_mark(town, job: Dictionary, rec: Dictionary) -> void:
	job["step_s"] = town._now()
	rec["at_s"] = town._now()


# A site's or the stone tools order's hand-gathering reach (_gather_reach: startup.gather_m first, fewer scatter cells to lay out; Lane A
# 420f4d7b) doubles when nothing is found, up to startup.fuel_gather_m (Lane B 7873c876: the sticks within 60 m were gone by d1 and the tools
# order ended at 06:10 each day). True when it widened (search again); false at the full reach (none today).
static func widen(town, job: Dictionary) -> bool:
	var most: float = float(town.cfg.get("startup", {}).get("fuel_gather_m", 150.0))

	if not str(job.get("kind", "")) in ["build", "tools"] or town._gather_reach(job) >= most:
		return false

	job["reach_m"] = minf(town._gather_reach(job) * 2.0, most)
	return true


# The day-2 smithy's own crew (Dave 26 Dec 2026: "the smithy with a smelter to be built by day 2"; Lane A cd7d6bb5: with one River Rd piece
# a worker it got no hand till day 3). Thread pick inside Dave's road rule (one road at a time, all the other workers): an early works' build
# order takes up to works.<w>.crew workers ahead of the roads, at crew_prio (after the centre paths and the camp, before River Rd at 100).
static func crew_wants(town, job: Dictionary) -> bool:
	if bool(job.get("crew_now", false)) and str(job.get("state", "")) != "done":   # a building crew (pick_crews): build_crew hands at the crew prio
		var bc: Dictionary = town.cfg.get("build_crews", {})
		return (job.get("workers", []) as Array).size() < mini(int(job.get("crew_n", bc.get("lot_crew" if str(job.get("kind", "")) in ["lot", "yard"] else "crew", bc.get("crew", 2)))), int(job.get("crew_cap", 999)))

	if job.has("pad_of"):   # an early works' pad (yard_pad): after River Rd (_waits_for_roads) works.<w>.pad_crew hands (default 1) at the crew prio
		return str(job.get("state", "")) != "done" and (job.get("workers", []) as Array).size() < int(job.get("crew_n", town.cfg.get("works", {}).get(str(job["pad_of"]), {}).get("pad_crew", 1)))

	return early(town, job) and str(job.get("kind", "")) in ["build", "lot"] and (job.get("workers", []) as Array).size() < int(town.cfg.get("works", {}).get(str(job.get("works", "")), {}).get("crew", 0))


# The prio a worker picks a free order by: crew_prio for an early works short of its crew, else the order's own.
static func take_prio(town, job: Dictionary) -> int:
	if bool(job.get("after_hall", str(job.get("kind", "")) == "build" and str(job.get("works", "")).begins_with("wagon"))):   # the wagon after the hall (pick_crews sets it; a new wagon order is after the hall until then)
		return maxi(int(job.get("prio", 0)), int(town.cfg.get("works", {}).get("town_hall", {}).get("prio", 430)) + 1)

	var loose: int = preload("res://src/stream/town_titles.gd").loose_prio(town, job)

	if loose >= 0:
		return loose   # felled logs in before new felling (titles on)

	if not crew_wants(town, job):
		return int(job.get("prio", 0))

	if bool(job.get("bridge", false)):
		return int(town.cfg.get("build_crews", {}).get("bridge_prio", 60))   # after the building crews: the road's hands go to its bridge (Lane A 656d3011: the hall lot's crew left it at 211 of 227 for the bridge)

	return int(town.cfg.get("works", {}).get(str(job.get("pad_of", job.get("works", ""))), {}).get("crew_prio", 50))


# An early works laid in the yard (_place_in_yard; or one with box_m) gets its pad after its build (Lane A d823b135: the pad first took the
# crew of 2 until day 4 and the smithy missed day 2; laptop 2ac87e11: a 6 m strip; the buffer by the one levelling rule, Dave 1 Jan 2027,
# which replaced his 27 Dec "10 m past the whole building"). The box works.<w>.box_m [half_l, half_w] (default [3, 3]) round the spot holds the building (and the smelter beside the smithy);
# only the pad round it is levelled, at the box's mean height, once the build is done (the box itself is not dug under the building). A lot
# order (_level_lot) that waits for River Rd, then pad_crew hands (default 1) take it at the crew prio (coordinator 27 Dec 2026: levelled by
# day 3-4; Lane A 79f53d48: with one hand on it from day 1 the yard road came 4.5 h later and River Rd 1 section by day 3, not 4).
static func yard_pad(town, t: Dictionary, w: String, k: int, at: Vector2, dir: Vector2, what: String) -> void:
	var wc: Dictionary = town.cfg.get("works", {}).get(w, {})

	if not bool(wc.get("early", false)) and not wc.has("box_m"):
		return   # the wagon: a cart, no pad

	var build: Dictionary = t["jobs"].back()
	var box: Array = wc.get("box_m", [3.0, 3.0])
	town._level_lot(t, w, k, {"x": at.x, "z": at.y, "dir": dir.angle(), "half_l": float(box[0]), "half_w": float(box[1])}, what, "round it once it stands")
	var pad: Dictionary = t["jobs"].back()
	pad["patches"] = (pad["patches"] as Array).filter(func(p): return (p as Array).size() > 2)   # the pad and its feather only
	pad["after"] = [str(build["id"])]
	pad["name"] = "%s's pad" % what
	pad["pad_of"] = w   # River Rd first, then pad_crew hands (crew_wants, _waits_for_roads)


# The smith's fuel with his ore (Lane A cc0a70c5: Tom bought the ore at h17 but the charcoal only on the next morning's round; the smith stood
# "no goods" all evening; Lane A b99f1056: the ore for a guard's bronze came from his own order, not the sites' demand, so the ingots are all
# his raw needs): for each ingot the smith must make from ore (a smelter's ore and fuel row), Tom's buy list
# (_buy_for_builds, the smith's raw needs) also holds its fuel (charcoal) less what the yard holds of charcoal and coal: only for an ore a
# trader offers (else Tom buys the ingot, no fuel).
static func smith_fuel(town, t: Dictionary, ingots: Dictionary, raw: Dictionary) -> void:
	var fuel: int = 0

	for ingot in ingots:
		var sm: Dictionary = town._smelt_cfg(t, str(ingot))

		var ore: String = str(sm.get("ore", ""))

		if ore != "" and not (town.cfg.get("free_goods", []) as Array).has(ore) and town.trade != null and not town.trade.town_item_offers(ore).is_empty():   # Tom buys the ore, not the ingot
			fuel += int(ingots[ingot]) * maxi(int(sm.get("per", 1)), 1) * int(sm.get("fuel", 1))

	fuel -= int(town._yard_count(t, "charcoal")) + int(town._yard_count(t, "coal"))

	if fuel > 0:
		raw["charcoal"] = maxi(int(raw.get("charcoal", 0)), fuel)


# River Rd is done (and the centre paths and the yard's road): the ladder's blueprints may be laid, and building crews start (pick_crews).
static func river_done(town, t: Dictionary) -> bool:
	return not town._paths_open(t) and not town._road_stage(t) in ["plan", "fresh"]


# Building crews (coordinator pick 27 Dec 2026 under Dave's goal "let the town grow, and build the buildings it needs by itself"; Lane A
# 702c4c02: with every lot and build behind all the main roads, only the smithy and smelter stood by day 7). Once River Rd is done, the next
# ready buildings (a lot or build order whose orders before it are done and that is not blocked for goods today) get a crew of
# build_crews.crew hands at the crew prio ahead of Mountain Rd: build_crews.first (the sawmill: the lumber for the hall and inn) first, then
# by prio (Dave's ladder); one crew, two once the town has build_crews.two_at staff. The other hands stay on the road. Marks job.crew_now;
# run each plan tick.
static func pick_crews(town, t: Dictionary) -> void:
	var bc: Dictionary = town.cfg.get("build_crews", {})
	var now: float = town._now()

	if t.has("crews_at") and now - float(t["crews_at"]) < float(bc.get("every_h", 0.25)) * 3600.0 and now >= float(t["crews_at"]):
		return   # every_h game hours, not every tick (Lane A da20ac34: town tick p99 36 ms with 300 orders on the board)

	t["crews_at"] = now
	var on: bool = bool(bc.get("on", true)) and river_done(town, t)
	var today: int = town._day(now)
	var cands: Array = []
	var own: Array = []
	var bridges: Array = []

	var short_from: int = town._day(now) - int(town.cfg.get("wagon_run", {}).get("short_days_look", 3))
	var wagon_later: bool = str(t.get("town_hall", {}).get("state", "")) != "built" and not (t.get("wagon_short", []) as Array).any(func(d): return int(d) > short_from)   # the wagon after the hall, unless the handcart and sleighs leave the sites short (wagon_short, TownWagonRun.note_short; coordinator pick 1 Jan 2027: Lane A 28f70c68, the wagon took a builder d7 as the hall was laid)

	for j in t.get("jobs", []):
		j.erase("crew_now")
		j.erase("crew_n")
		j.erase("crew_cap")
		j.erase("budget_hold")

		if str(j.get("kind", "")) == "build" and str(j.get("works", "")).begins_with("wagon"):
			j["after_hall"] = wagon_later
		var kind: String = str(j.get("kind", ""))

		if on and bool(j.get("bridge", false)) and str(j.get("state", "")) != "done" and not town._waits_for_roads(t, j) and (j.get("after", []) as Array).all(func(id): return town._done(t, str(id))):
			bridges.append(j)   # a main road's bridge: its own crew, past the budget (Lane A 8644956e: Mountain Rd's bridge took d4-d7 and held the road)
			continue

		if not on or not kind in ["lot", "build", "yard"] or str(j.get("state", "")) == "done" or j.has("pad_of") or bool(j.get("bridge", false)):
			continue

		if kind == "yard":
			if not town._paths_open(t):
				cands.append(j)   # the work yard first (Lane A da20ac34: its road came with River Rd, then Mountain Rd took every hand; levelled day 7, not 3)

			continue

		var w: String = works_of(t, j)

		if w == "" or bool(town.cfg.get("works", {}).get(w, {}).get("early", false)):
			continue

		if int(j.get("blocked_day", -1)) >= today or bool(j.get("parked", false)) or int(j.get("day_hold", -1)) >= today or not (j.get("after", []) as Array).all(func(id): return town._done(t, str(id))):
			continue   # a held or parked order takes no crew (review 3153 #3)

		if (bc.get("own_crew", {}) as Dictionary).has(w):   # a small job: its own hands past the budget and the two crews (Lane A 37bcd57a: the handcart, its iron in stock, and the farm's field lot, laid d1, had no hand in 7 days)
			own.append(j)   # its hand is given below, inside the road's spare (road_min)
			continue

		cands.append(j)

	var first: Array = bc.get("first", ["sawmill"])
	cands.sort_custom(func(a, b): return [_crew_rank(t, a, first), int(a.get("prio", 0))] < [_crew_rank(t, b, first), int(b.get("prio", 0))])

	if str(t.get("town_hall", {}).get("state", "")) == "built":   # its structure stands: its fittings go after the next building (R-NPC-TOWN-BUILD-PARTS; Lane B dbd4d0d6)
		for j in cands.filter(func(c): return works_of(t, c) == "town_hall"):
			cands.erase(j)
			cands.append(j)

	var n: int = 2 if (t.get("staff", []) as Array).size() >= int(bc.get("two_at", 12)) else 1

	var hands: int = 0

	for id in t.get("staff", []):
		hands += int(str(town.staff.get(str(id), {}).get("role", "")) == "worker")

	var saw_up: bool = _job_state(t, "%s_sawmill" % str(t.get("id", ""))) == "done"   # the sawmill stands: the hall lot gets more hands (Lane A 8644956e: 215 of 224 patches in 5 days with 3)
	var share: float = float(bc.get("road_share_after_saw", bc.get("road_share", 0.5))) if saw_up else float(bc.get("road_share", 0.5))
	var budget: int = hands - ceili(float(hands) * share) if town._road_stage(t) == "mountain" else 999   # the road crew stays on Mountain Rd (Lane A 5b93b701: 6 workers, crews of 4 and 2, the road stood d3-d7)

	var pads: int = 0
	var short: int = 0   # hands the work below wanted and did not get (t.hands_short: Tom hires for it, ServerTown._grow_staff)
	var spare: int = hands - mini(int(bc.get("road_min", 3)), hands) if budget < 999 else 999   # Mountain Rd keeps road_min hands whatever the "at least 1" rules below add (Lane A 37bcd57a: pad, softwood, first crew and own crews left it 0-2)
	var saw_seat: int = 1 if spare < 999 and spare >= 1 and cands.slice(0, n).any(func(j): return works_of(t, j) == "sawmill") else 0   # the sawmill's first hand before the pad's (coordinator 28 Dec 2026: 5 workers, the pad took the only spare hand)
	spare -= saw_seat
	var hall_lot: Array = cands.filter(func(j): return works_of(t, j) == "town_hall" and str(j.get("kind", "")) == "lot")
	var hall_seat: int = mini(int(bc.get("hall_lot_seat", 0)), maxi(spare, 0)) if spare < 999 and saw_up and not hall_lot.is_empty() else 0   # the hall lot's hand before the pad and the softwood crew (21-day run 98ef17af: no hand d2-d7; coordinator 30 Dec 2026)
	spare -= hall_seat
	budget -= hall_seat

	for j in t.get("jobs", []):   # an early works' pad takes its hands from the budget (Lane A 7873c876: the smithy pad's 3 hands left Mountain Rd none on d3-d4)
		if j.has("pad_of") and str(j.get("state", "")) != "done" and not town._waits_for_roads(t, j):
			j["crew_n"] = mini(clampi(budget, 1, int(town.cfg.get("works", {}).get(str(j["pad_of"]), {}).get("pad_crew", 1))), spare)
			j["budget_hold"] = int(j["crew_n"]) <= 0   # server_town _waits_for_roads
			short += maxi(int(town.cfg.get("works", {}).get(str(j["pad_of"]), {}).get("pad_crew", 1)) - int(j["crew_n"]), 0)
			spare -= int(j["crew_n"])
			budget -= int(j["crew_n"])
			pads += int(j["crew_n"])

	var seats: Dictionary = {}   # job id -> hands held for it before the softwood crew (build_crews.own_seat; coordinator 28 Dec 2026: the Improved smithy's iron bands for the handcart and wagon)

	var seat_order: Array = (bc.get("own_seat", {}) as Dictionary).keys()   # the Improved smithy's seat before the bench's (its iron bands go into the bench's wheels; review)
	var by_seat: Array = own.duplicate()
	by_seat.sort_custom(func(a, b): return seat_order.find(works_of(t, a)) < seat_order.find(works_of(t, b)))

	for j in by_seat:
		var seat: int = mini(int(bc.get("own_seat", {}).get(works_of(t, j), 0)), spare) if spare < 999 else 0

		if seat > 0:
			seats[str(j["id"])] = seat
			spare -= seat

	var carts: int = 0
	var by_id: Dictionary = {}

	for j in t.get("jobs", []):
		by_id[str(j.get("id", ""))] = j

	for j in t.get("jobs", []):   # a spoke haul put down with empty piles: free again once its spoke has felled another tree (review 3153 #1)
		if str(j.get("id", "")).contains("_soft_cart") and int(j.get("blocked_day", -1)) >= today and int(by_id.get(str(j.get("src", "")), {}).get("felled", 0)) > int(j.get("blocked_felled", 0)):
			j.erase("blocked_day")

	var soft: Array = (t.get("jobs", []) as Array).filter(func(j): return bool(j.get("softwood", false)))   # the felling hands first, then the hauls
	soft.append_array((t.get("jobs", []) as Array).filter(func(j): return not bool(j.get("softwood", false))))

	for j in soft:   # the softwood crew (prio 45) takes its hands first: they come out of the budget, not Mountain Rd's (coordinator 28 Dec 2026)
		if soft_hand(town, t, j, carts) and budget < 999:   # its sleigh haulers too, beside the felling (review 3153 #2)
			if spare <= 0:
				j["budget_hold"] = true
				short += 1
				continue

			carts += int(str(j.get("kind", "")) == "cart")   # a held haul holds no sleigh
			spare -= 1
			budget -= 1
			pads += 1

	for j in t.get("jobs", []):   # the yard road's log haul (prio 403, ahead of every road piece): one hand from the budget, or it waits (Lane A 37bcd57a: it took a road hand of 5 on d3)
		if budget < 999 and str(j.get("id", "")) == "%s_haul1" % str(t.get("id", "")) and str(j.get("state", "")) != "done" and (j.get("after", []) as Array).all(func(id): return town._done(t, str(id))):   # review 0e4cbcf0: no hand before its after-jobs
			if budget >= 1 and spare >= 1:
				spare -= 1
				budget -= 1
				pads += 1
			else:
				j["budget_hold"] = true   # server_town _waits_for_roads
				short += 1

	for j in bridges:
		j["crew_now"] = true
		j["crew_n"] = int(bc.get("bridge_crew", 4))

	for j in own:   # the small jobs' own hands, before the building crews, inside the road's spare
		spare += int(seats.get(str(j["id"]), 0))   # its held seat back into the spare: taken first below
		var own_n: int = mini(int(bc["own_crew"][works_of(t, j)]), spare)
		short += int(bc["own_crew"][works_of(t, j)]) - maxi(own_n, 0)

		if own_n > 0:
			spare -= own_n
			j["crew_now"] = true
			j["crew_n"] = own_n

	var hall: Array = cands.filter(func(j): return works_of(t, j) == "town_hall" and str(t.get("town_hall", {}).get("state", "")) != "built" and not bool(j.get("parked", false)) and int(j.get("day_hold", -1)) < town._day(town._now()))   # a held or parked hall stops no crew (review 3153 #3); nor one whose structure stands (town_fit.gd)
	var road_on: bool = town._road_stage(t) == "mountain"   # Mountain Rd open: the hall's crew stays within hall_crew_after_saw (a pad is not the road: review 3153 #10)

	if saw_up and not hall.is_empty():   # the sawmill stands: the hall first and alone among the building crews till it stands (coordinator 28 Dec 2026; Lane A d23e9ba4: the inn's crew took 2-3 of the hall's hands from d13, hall 81 of 642 by d21)
		cands.erase(hall[0])
		cands.push_front(hall[0])
		n = 1

		if road_on:
			budget = maxi(budget, mini(int(bc.get("hall_crew_after_saw", 4)), hands - int(bc.get("road_min", 3)) - pads))

	var big_cap: int = clampi(hands - int(bc.get("big_keep", 2)), int(bc.get("crew", 2)), int(bc.get("hall_build_crew", 6)))   # a big building's crew takes no more than leaves big_keep workers for felling and hauls (part 4 B1)
	var big_free: bool = true   # one big crew at a time: the first big building in the ladder

	for j in cands.slice(0, n):
		if saw_seat > 0 and works_of(t, j) == "sawmill":
			spare += saw_seat
			saw_seat = 0

		if hall_seat > 0 and j == hall_lot[0]:
			spare += hall_seat   # its held seat back: taken first below (the first crew keeps 1 hand)
			budget += hall_seat
			hall_seat = 0

		var lot_size: int = int(bc.get("lot_crew_after_saw", bc.get("lot_crew", 4))) if saw_up else int(bc.get("lot_crew", 4))
		var big: bool = big_free and not str(j.get("kind", "")) in ["lot", "yard"] and not (t.get("works", []) as Array).has(works_of(t, j)) and big_works(town, works_of(t, j))   # a standing building's fittings: crew 2 (R-NPC-TOWN-BUILD-PARTS)
		big_free = big_free and not big
		var size: int = lot_size if str(j.get("kind", "")) in ["lot", "yard"] else (int(bc.get("hall_build_crew", 6)) if big else int(bc.get("crew", 2)))   # crew_n is the want (hire by need); crew_cap is what it takes now   # the hall's sites: 561 in 10 days at ~11 a hand-day (Lane A d23e9ba4 d12-d13: 44 sites with 2 hands) wants 6 hands
		var begun: bool = str(j.get("kind", "")) == "lot" and int(j.get("i", 0)) > 0   # a lot half levelled keeps 1 hand (Lane A 37bcd57a: two softwood crews took the budget d4, the hall lot stopped at 29 of 156)
		var take: int = mini(size, budget) if j != cands[0] and not begun else clampi(budget, 1, size)   # the first crew keeps 1 hand (coordinator 28 Dec 2026, Lane B bbf70579: road_share 0.67 left it none)

		var hall_cap: bool = road_on and saw_up and not hall.is_empty() and j == hall[0]

		if hall_cap:
			take = mini(take, int(bc.get("hall_crew_after_saw", 4)))

		take = mini(take, spare)
		short += (mini(size, int(bc.get("hall_crew_after_saw", 4))) if hall_cap else size) - maxi(take, 0)

		if take <= 0:
			for r in cands.slice(cands.find(j) + 1, n):   # the crews after it get no hand either
				short += lot_size if str(r.get("kind", "")) in ["lot", "yard"] else int(bc.get("crew", 2))

			break

		budget -= take
		spare -= take
		j["crew_now"] = true
		j["crew_n"] = take

		if big:
			j["crew_cap"] = big_cap

			if t.has("log") and int(t.get("big_crew_day", -1)) != town._day(town._now()):   # once a game day, for the long-run pass lines (part 4 section 8b)
				t["big_crew_day"] = town._day(town._now())
				town._log(t, "big crew day %d: %s wants %d, given %d, takes up to %d of %d workers, has %d now" % [town._day(town._now()), works_of(t, j), size, take, big_cap, hands, (j.get("workers", []) as Array).size()])

	if town._road_stage(t) != "mountain":   # past Mountain Rd every crew is given its size: short is what the crews and the softwood orders want past the town's workers (coordinator 29 Dec 2026: the hall's 6 keep hire by need going)
		var want: int = 0
		var n_carts: int = 0

		for j in t.get("jobs", []):
			var hand: bool = not bool(j.get("crew_now", false)) and soft_hand(town, t, j, n_carts)
			n_carts += int(hand and str(j.get("kind", "")) == "cart")
			want += int(j.get("crew_n", 0)) if bool(j.get("crew_now", false)) else int(hand)

		short = maxi(want - hands, 0)

	t["hands_short"] = short


# One hand for a softwood spoke's order: its felling, or its sleigh haul while a sleigh is free for it (`carts`: the spoke hauls counted so far)
# and the haul is not put down for today (server_town._cart_step).
static func soft_hand(town, t: Dictionary, j: Dictionary, carts: int) -> bool:
	if str(j.get("state", "")) == "done":
		return false

	if bool(j.get("softwood", false)):
		return true

	return str(j.get("kind", "")) == "cart" and str(j.get("id", "")).contains("_soft_cart") and int(j.get("blocked_day", -1)) < town._day(town._now()) and carts < preload("res://src/stream/town_sleigh_run.gd").count(t)


# The morning crew also gathers what the log sleigh still waits for (hauling.sleigh_goods; Lane A 777b1b02: "the log sleigh waits for twine"
# d4-d7: 8 twine is 24 plant fibre, the town had 10, and the gather orders wait for Mountain Rd). Adds to `out` (_tools_want: good -> count by
# the fire): sticks as sticks, twine as its plant fibre; nothing once the town has its sleighs.
# True while the town should get its log sleigh (Lane A 37bcd57a: made only d5 05.89; it waited for carting, set d4 05.89 with the yard
# levelled d3, once a day, and for sticks): fewer than hauling.sleighs, and the yard done or laid out with River Rd done (the softwood spokes
# start then too). Carting needs the yard done, so it is covered.
static func sleigh_due(town, t: Dictionary) -> bool:
	return int(t.get("sleighs", 0)) < preload("res://src/stream/town_sleigh_run.gd").want(town, t) and (town._yard_done(t) or ((t.get("yard", {}) as Dictionary).has("half_l") and river_done(town, t)))


# True while the sleigh's goods are got for it apart from a build order: due, and no sleigh site in build yet (its build order then buys and
# fetches them; review xp6pna f40b1d69: bought and gathered twice).
static func sleigh_goods_due(town, t: Dictionary) -> bool:
	return sleigh_due(town, t) and str(t.get("sleigh", {}).get("state", "") if t.get("sleigh") is Dictionary else "") != "build"


static func sleigh_want(town, t: Dictionary, out: Dictionary) -> void:
	var hc: Dictionary = town.cfg.get("hauling", {})

	if not sleigh_goods_due(town, t):
		return   # the first tools and River Rd come first

	for g in hc.get("sleigh_goods", []):
		var item: String = str(g[0])
		var short: int = int(g[1]) - town._town_has(t, item)

		if short > 0:
			var raw: String = "plant_fibre" if item == "twine" else item
			out[raw] = int(out.get(raw, 0)) + short * (town._twine_fibre() if item == "twine" else 1)


# The state of the board's order with this id; "" when there is none (or it has no state yet).
static func _job_state(t: Dictionary, id: String) -> String:
	for j in t.get("jobs", []):
		if str(j.get("id", "")) == id:
			return str(j.get("state", ""))

	return ""


# A crew candidate's rank: the yard and a lot already begun 0 (a started lot keeps its crew till done: Lane A 656d3011), the build_crews.first
# works by their place in it (1, 2, ...), the rest after them.
static func _crew_rank(t: Dictionary, job: Dictionary, first: Array) -> int:   # a started lot goes ahead of others of its rank (Lane A 7873c876: rank 0 put the hall lot before the sawmill, which stopped d4 and never stood)
	return 0 if str(job.get("kind", "")) == "yard" else 2 * (first.find(works_of(t, job)) + 1 if first.has(works_of(t, job)) else first.size() + 1) - int(str(job.get("kind", "")) == "lot" and int(job.get("i", 0)) > 0)


# The works an order is for: its works key, else a lot order's id "<town>_<works>_lot<k>" (TownLots.level_lot); "" none.
static func works_of(t: Dictionary, job: Dictionary) -> String:
	if job.has("works"):
		return str(job["works"])

	var id: String = str(job.get("id", ""))
	var head: String = str(t.get("id", "")) + "_"

	if id == head + "sawmill":
		return "sawmill"   # the sawmill site's build order (no works key; Lane A 777b1b02: it never got a crew)

	if str(job.get("kind", "")) != "lot" or not id.begins_with(head) or id.rfind("_lot") < 0:
		return ""

	return id.substr(head.length(), id.rfind("_lot") - head.length())


# Whether a good reaching the town's store wakes this blocked build or smith order before the next day (GATE_3210 follow-up a; live 16460:
# the town hall "waits for 1 metal_window" was woken by every log haul, 77 times, and held its crew). `item` "" wakes all, as before. An
# build wakes for a good it waits on (blocked_on), a member of that group (a substitute: log_oak for log) or a log for lumber; a smith
# wakes for any arrival (his ore, logs for charcoal).
# An order with no list (an old save, or blocked for another reason) wakes as before. Every blocked_day ends with its day: the daily
# check stays, so no order sleeps for ever.
static func wakes(town, job: Dictionary, item: String) -> bool:
	if item == "" or str(job.get("kind", "")) != "build":
		return true   # a smith turns ore into the ingot he listed and logs into charcoal: any arrival may serve him (review r9)

	var wait: Array = job.get("blocked_on", [])

	if wait.is_empty():
		return true

	var table = town.items.get("table") if town.items != null else null

	if table != null and not (table.has_method("number_of") and table.has_method("group_members")):
		table = null   # a test table with no id map (Lane B 66a11786): match by name only

	var n: int = int(table.number_of(item)) if table != null else 0

	for w in wait:
		if str(w) == item or (str(w) == "lumber" and (item == "log" or item.begins_with("log_"))):
			return true   # the builders saw lumber from any yard log (_build_take)

		if table != null and n > 0 and table.group_members(int(table.number_of(str(w)))).has(n):
			return true   # a member of the group it waits for (a substitute)

	return false


# What a blocked build waits for (blocked_on, read by wakes): the needs of every site that went to the waiting list since the last block
# (job.wait_on) and of this one, each with the goods a part the builders make is made from (_raw_needs), so an input's arrival wakes it too.
static func wait_on(town, t: Dictionary, job: Dictionary, rows: Array) -> Array:
	var out: Array = (job.get("wait_on", []) as Array).duplicate()

	for r in rows:
		var raw: Dictionary = {}
		town._raw_needs(str(r[0]), int(r[1]), raw, 0, t, false)

		for item in [str(r[0])] + raw.keys():
			if not out.has(str(item)):
				out.append(str(item))

	return out


# The morning tools order (ServerTown._take_order): once the sawmill stands, a worker leaves it to Tom and Pax and goes to his duties
# (coordinator pick 1 Jan 2027: Lane A 28f70c68, 14-15 worker-hours a morning on d6-d7). Guard: while a staff member is short of a tool he
# needs and this order makes (an axe or a pick, ServerTown._tools_wanted), one worker may still make tools. A worker on an unpaid day
# (_broke_crew) keeps the order: he works it unpaid for the sales. True: this worker skips the order.
static func tools_off(town, t: Dictionary, rec: Dictionary, job: Dictionary) -> bool:
	if str(rec.get("role", "")) != "worker" or not (t.get("works", []) as Array).has("sawmill") or town._broke_crew(rec):
		return false

	var id: String = str(rec.get("id", ""))
	var others: Array = (job.get("workers", []) as Array).filter(func(w): return str(w) != id and str(town.staff.get(str(w), {}).get("role", "")) == "worker")

	var wanted: Dictionary = town._tools_wanted(t)

	if others.is_empty() and (int(wanted.get("axe", 0)) > 0 or int(wanted.get("pick", 0)) > 0):
		return false

	if (job.get("workers", []) as Array).has(id):
		town._put_down(t, job, id, "the sawmill stands: his own duties")

	return true


# The soil walk of a lot's crew (ServerTown's lot step): {"n", "at"}, and with store_master.by_kg on {"per", "hands", "s"} as a builders' walk
# (town_haul_kg.gd go, take_n): each hand at the patch carries a player's free load by weight (hand_kg 42 kg: 420 Soil at 0.1 kg), and at
# the yard each hand who came takes his own load (NPC same rules, Dave 23 Dec 2026). Before, the crew brought yard.soil_carry (20 Soil,
# 2 kg) a walk (Lane A 28f70c68: the hall lot 93 hand-hours). A load is never less than yard.soil_carry.
static func soil_go(town, job: Dictionary, at: Vector3) -> Dictionary:
	var per: int = int(town.cfg.get("yard", {}).get("soil_carry", 20))
	var out: Dictionary = {"n": per, "at": [at.x, at.y, at.z]}
	var bc: Dictionary = town.cfg.get("store_master", {}).get("by_kg", {})

	if not bool(bc.get("on", false)) or town.items == null or not town.items.has_method("crew_item_kg"):
		return out

	per = maxi(floori(float(bc.get("hand_kg", 42.0)) / maxf(float(town.items.crew_item_kg("soil")), 0.001)), per)
	var hands: int = maxi(preload("res://src/stream/town_haul_kg.gd")._here(town, job), 1)
	out["n"] = per * hands
	out["per"] = per
	out["hands"] = hands
	out["s"] = town._now()
	return out


# A big building (TOWN_HALL_TO_DAY21_PART4 B1): the hall, or a works whose plan has build_crews.big_sites (300) pieces or more (the inn, 661).
# It gets the hall's crew (hall_build_crew 6) less build_crews.big_keep hands for felling and hauls, not crew 2 (build_order.gd pick_crews).
static func big_works(town, w: String) -> bool:
	if w == "town_hall":
		return true

	var plan: String = str(town.cfg.get("works", {}).get(w, {}).get("plan", ""))
	return plan != "" and town.has_method("_plan_pieces") and (town._plan_pieces(plan) as Array).size() >= int(town.cfg.get("build_crews", {}).get("big_sites", 300))
