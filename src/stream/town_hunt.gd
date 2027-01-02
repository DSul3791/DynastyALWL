extends RefCounted

# The town hunter (Town trades design T4a, Dave 22 Dec 2026 05:23Z: "hunters ... may hunt everywhere outside the town; daylight and sleep
# limit him; he tracks and watches game; he goes no more than a day away"). All in person, on the server: he makes his snares at the town
# bench from the town's twine and sticks, walks his snare line on the worn game trails outside the town circle, sets the snares, checks them
# (the come-back roll, traps.json away_note), takes each whole catch and carries it to the yard. On his own account (food plan 3.8) the town
# buys what it needs there and he sells the rest of his food at a market stall (town_market_food.gd). Numbers: town.json "hunt",
# the thread's picks, open to Dave. Plan: /mnt/project-files/town-trades/T4_Hunter_Butcher_Plan.md.

const NpcSkills := preload("res://src/stream/npc_skills.gd")   # his Tracking, a player's record (NPC_NEEDS_PLAN N3)
const TownMarketFood := preload("res://src/stream/town_market_food.gd")   # own account and the market stall (food plan 3.8, F4c)
const SNARE_NEEDS := {"twine": 3, "stick": 2}   # recipes.json snare (number 177): 3 twine, 2 sticks at the workbench
const PIT_ITEM := "pit_spiked"   # recipes.json 766 Spiked small pit trap: a wooden shovel (2 sticks by hand), 30 sticks, 10 twine, 2000 leaves
const PIT_NEEDS := {"twine": 10, "stick": 32}
const KNIFE_NEEDS := {"stone": 1, "stick": 1}   # recipes.json stone_knife by hand: the pit trap and the shovel keep a knife and a stone; he dresses with it
const PIT_LEAVES := 2000
const CARCASS_PATH := "res://data/items/carcass.json"
const CarryRules := preload("res://src/shared/carry_rules.gd")
const LEFT_OFF_M := 2.0   # the pile of parts he could not carry lies this far off the pit's middle (not on its floor, under the new cover)

var town_ref: WeakRef   # the ServerTown (weak: no RefCounted cycle)
var town:
	get:
		return town_ref.get_ref() if town_ref != null else null

var _carcass: Dictionary = {}   # species -> carcass.json row, read once
var _knife_speed: Dictionary = {}   # carcass.json knife_speed: material -> speed, read with _carcass
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _leaf_at: Dictionary = {}   # hunter id -> the leaf litter he walks to (crew_gather_find's answer: a Vector3 and a Vector2i, so never saved in town.json)


# The hunter's plan on shift (paid): make the missing snares, then the round of his line, then the catch to the yard. Off shift: the town's
# usual night (server_town _plan_of).
func plan(t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var hc: Dictionary = town.cfg.get("hunt", {})
	var h: Dictionary = rec.get("hunt", {})
	rec["hunt"] = h
	TownMarketFood.own_account(town, rec)   # he works for himself (Dave 29 Dec 2026): no wage, no piece pay
	var market: Dictionary = TownMarketFood.stall_plan(town, t, rec, npc, int(h.get("i", 0)) == 0 and (h.get("pack", {}) as Dictionary).is_empty())   # his food at a stall in the morning, between rounds

	if not market.is_empty():
		return market

	if not h.has("line") or ((h["line"] as Array).is_empty() and int(h.get("line_day", -1)) != town._day(town._now())):
		h["line"] = line_spots(t)   # [[x, z, snare id or 0], ...]; none yet (no worn trail): looked for again the next day
		h["line_day"] = town._day(town._now())
		h["i"] = 0
		town._dirty = true

	_regrown(t, h, hc)   # the town grew: his spots inside it leave the line (before `pits` is read)
	var pits: Array = h.get("pits", [])   # [[x, z, cover id or 0, rim y], ...] on deer runs (T4c)
	var pits_want: int = int(hc.get("pits", 1)) + (1 if NpcSkills.level(town, rec, "tracking") >= float(hc.get("track_more_pit", 20.0)) else 0)

	if pits.size() < pits_want and int(h.get("pits_day", -1)) != town._day(town._now()):
		pits.append_array(pit_spots(t, (h["line"] as Array) + pits + (h.get("no_run", []) as Array), pits_want - pits.size()))   # looked for once a game day until he has them
		h["pits"] = pits
		h["pits_day"] = town._day(town._now())
		town._dirty = true

	var taking: Dictionary = _take_up(t, rec, npc, h)

	if not taking.is_empty():
		return taking

	var making: Dictionary = _make_snares(t, rec, npc, h, hc)

	if not making.is_empty():
		return making

	var digging: Dictionary = _make_pit(t, rec, npc, h, hc)

	if not digging.is_empty():
		return digging

	var stops: Array = (h["line"] as Array) + pits   # the snares, then the pits

	if (h["line"] as Array).is_empty() and int(h.get("round_day", -1)) != town._day(town._now()):
		var scouting: Dictionary = _scout(t, rec, npc, h, hc, pits_want)   # no worn trail near the town: he goes out to find the game trails (then his round)

		if not scouting.is_empty():
			return scouting

	if int(h.get("round_day", -1)) == town._day(town._now()) or stops.is_empty():
		return _home(t, rec, npc, h)   # the round is done today (or no trail to hunt): the catch to the yard, then by the town

	var spot: Array = stops[mini(int(h["i"]), stops.size() - 1)]
	var at: Vector3 = town._v3(Vector2(float(spot[0]), float(spot[1])))
	town.run_watch[str(rec["id"])] = npc["pos"]   # out on his round: the animal runs round him are worked out as round a player (ServerRanges.tick)

	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > 1.5:
		return {"goal": town._via_road(rec, npc, at), "mps": 1.6}

	if not _runs_known(h, at, hc, 1 if spot.size() > 4 else -1):   # a spot to look at: its deer runs (kind 1)
		return {"work": true}   # he looks round for signs while the runs here are worked out

	if int(h["i"]) < (h["line"] as Array).size():
		_at_spot(t, rec, h, spot, at)
	else:
		_at_pit(t, rec, h, spot, at)

	_track(rec, at, hc)
	h["i"] = int(h["i"]) + 1

	if int(h["i"]) >= stops.size():
		h["i"] = 0
		h["round_day"] = town._day(town._now())
		h["pits"] = pits.filter(func(p): return (p as Array).size() < 5 or int(p[4]) != 2)

	town._dirty = true
	return {"work": true}


# The town grew (radius_m, town audit 22 Dec 2026 #4): his snare and pit spots inside the new circle leave his line. A set trap there goes on
# his take-up list (h.up); new snare spots outside the circle fill the line again (line_spots, apart_m from the snares and pits he keeps); the pits are
# looked for again by plan's own pit step.
func _regrown(t: Dictionary, h: Dictionary, hc: Dictionary) -> void:
	var r: float = float(t.get("radius_m", town.cfg.get("radius_m", 200.0)))

	if not t.has("centre") or is_equal_approx(float(h.get("line_r", -1.0)), r):
		return

	h["line_r"] = r
	var stone: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var up: Array = h.get("up", [])
	var inside: Callable = func(q): return Vector2(float(q[0]), float(q[1])).distance_to(stone) < r
	var gone: int = 0

	for key in ["line", "pits"]:
		var kept: Array = []

		for s in h.get(key, []):
			if not inside.call(s):
				kept.append(s)
				continue

			gone += 1

			if int(s[2]) > 0:
				up.append([s[0], s[1], s[2], key])

		h[key] = kept

	if gone == 0:
		return

	h["up"] = up
	h["i"] = 0
	h["pits_day"] = -1
	var line: Array = h["line"]

	for s in line_spots(t):
		if line.size() >= int(hc.get("snares", 6)):
			break

		if not (line + (h["pits"] as Array)).any(func(q): return Vector2(float(q[0]), float(q[1])).distance_to(Vector2(float(s[0]), float(s[1]))) < float(hc.get("apart_m", 15.0))):
			line.append(s)

	town._log(t, "The town grew: %d trap spots are inside it now; the hunter takes up the traps there" % gone)
	town._dirty = true


# His take-up list (_regrown), in person: he walks to each trap, takes a snare's catch first (as on his round), then takes the trap up by hand
# (ServerItems.crew_trap_take, a player's take-down). A snare or a cover set over an old hole goes back to his hands; a cover that dug its pit gives none, as for a player.
func _take_up(t: Dictionary, rec: Dictionary, npc: Dictionary, h: Dictionary) -> Dictionary:
	var up: Array = h.get("up", [])

	if up.is_empty() or town.items == null:
		return {}

	var s: Array = up[0]
	var at: Vector3 = town._v3(Vector2(float(s[0]), float(s[1])))

	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > 1.5:
		return {"goal": town._via_road(rec, npc, at), "mps": 1.6}

	_pick_left(t, rec, h, at)   # what he left on a pile here goes with him

	if str(s[3]) == "line":
		var got: int = town.items.crew_snare_check(int(s[2]))

		if got > 0:
			_carry_or_leave(t, rec, h, str(town.items.town_item_id(got)), got, 1, at)
			h["caught"] = int(h.get("caught", 0)) + 1
			rec["earned"] = float(rec.get("earned", 0.0)) + float(town.cfg.get("hunt", {}).get("catch_copper", 4.0))   # pay by output, as on his round
			town._log(t, "%s took a %s from a snare" % [str(rec.get("name", "")), str(town.items.town_item_id(got)).replace("_", " ")])

	if int(town.items.crew_trap_take(int(s[2]), str(t["id"]))) > 0:
		var k: String = "held" if str(s[3]) == "line" else "pit_kits"
		h[k] = int(h.get(k, 0)) + 1   # the snare, or a pit cover set over an old hole (not dug), back in his hands

	up.remove_at(0)
	town._dirty = true
	return {"work": true}


# At a line spot: a set snare is checked (a catch goes in his pack); an empty spot gets a snare from his hands.
func _at_spot(t: Dictionary, rec: Dictionary, h: Dictionary, spot: Array, at: Vector3) -> void:
	var hc: Dictionary = town.cfg.get("hunt", {})
	rec["earned"] = float(rec.get("earned", 0.0)) + float(hc.get("spot_copper", 1.0))   # pay by output: each spot of the round worked
	_pick_left(t, rec, h, at)

	if int(spot[2]) > 0:
		var got: int = town.items.crew_snare_check(int(spot[2]))

		if got > 0:
			_carry_or_leave(t, rec, h, str(town.items.town_item_id(got)), got, 1, at)   # a catch too heavy for his pack waits on a pile by the snare
			h["caught"] = int(h.get("caught", 0)) + 1
			rec["earned"] = float(rec.get("earned", 0.0)) + float(hc.get("catch_copper", 4.0))
			town._log(t, "%s took a %s from a snare" % [str(rec.get("name", "")), str(town.items.town_item_id(got)).replace("_", " ")])

		if got >= 0:
			return

		spot[2] = 0   # gone (broken on a catch, or taken): a new one from his hands

	if int(h.get("held", 0)) <= 0:
		return

	var placed: Dictionary = town.items.crew_snare_set(at, str(t["id"]))

	if placed.has("id"):
		spot[2] = int(placed["id"])
		h["held"] = int(h["held"]) - 1


# Whether the animal runs round `at` are worked out (ServerRanges: a trap's come-back roll needs its run; INF = not known yet). He waits at
# the spot up to hunt.runs_wait_s game seconds, then works it as it is.
func _runs_known(h: Dictionary, at: Vector3, hc: Dictionary, kind: int = -1) -> bool:
	if town.items == null or not town.items.run_distance.is_valid() or float(town.items.run_distance.call(at.x, at.z, kind)) < INF:
		h.erase("runs_wait")
		return true

	if not h.has("runs_wait"):
		h["runs_wait"] = town._now() + float(hc.get("runs_wait_s", 600.0))

	if town._now() < float(h["runs_wait"]):
		return false

	h.erase("runs_wait")
	return true


# Scouting (Lane A #2815: no worn grass near the town, so no line and the hunter stood all day). No worn trail cell: he walks out to a scout
# point (hunt.scout_m past the town circle, at most day_m from the stone, one of 8 headings in turn; a wet point or one not reached in
# hunt.scout_walk_s is passed over), the animal runs round him worked out
# (run_watch), and takes his snare spots from the rabbit runs (kind 0) and his pit spots from the deer runs (kind 1) within hunt.look_m.
# Nothing there: the next heading; hunt.scout_tries a day, then home. {} when he is not scouting.
func _scout(t: Dictionary, rec: Dictionary, npc: Dictionary, h: Dictionary, hc: Dictionary, pits_want: int) -> Dictionary:
	if not t.has("centre") or town.items == null or not ("run_points" in town.items) or not (town.items.run_points as Callable).is_valid():
		return {}

	var today: int = town._day(town._now())

	if int(h.get("scout_day", -1)) != today:
		h["scout_day"] = today
		h["scout_n"] = 0
		h.erase("scout_at")

	if int(h["scout_n"]) >= int(hc.get("scout_tries", 3)):
		return {}

	var stone: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var r_out: float = float(t.get("radius_m", town.cfg.get("radius_m", 200.0)))
	var day_m: float = float(hc.get("day_m", 600.0))

	if r_out >= day_m:
		return {}   # the town circle reaches a day's walk: nowhere outside it within a day (Dave 22 Dec 2026: no more than a day away)

	if not h.has("scout_at"):
		var k: int = int(h.get("scout_k", 0))
		h["scout_k"] = k + 1
		var p: Vector2 = stone + Vector2.from_angle(TAU * float(posmod(k, 8)) / 8.0) * minf(r_out + float(hc.get("scout_m", 150.0)), day_m)
		h.erase("runs_wait")   # a wait left from another spot does not count here

		if _wet(p):
			h["scout_n"] = int(h["scout_n"]) + 1   # water there: the next heading
			return {"work": true}

		h["scout_at"] = [snappedf(p.x, 0.1), snappedf(p.y, 0.1)]
		h["scout_until"] = town._now() + float(hc.get("scout_walk_s", 3600.0))
		town._dirty = true

	var at: Vector3 = town._v3(Vector2(float(h["scout_at"][0]), float(h["scout_at"][1])))
	town.run_watch[str(rec["id"])] = npc["pos"]   # the runs round him worked out as he goes

	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > 3.0:
		if town._now() > float(h.get("scout_until", INF)):
			h["scout_n"] = int(h["scout_n"]) + 1   # not reached in time (a cliff, a bog): the next heading
			h.erase("scout_at")
			town._dirty = true
			return {"work": true}

		return {"goal": town._via_road(rec, npc, at), "mps": 1.6}

	if not _runs_known(h, at, hc):
		return {"work": true}   # he looks round for signs

	var look: float = float(hc.get("look_m", 120.0))
	var near: Vector2 = Vector2(at.x, at.z)
	var keep: Callable = func(q: Vector2, taken: Array) -> bool:
		return q.distance_to(stone) >= r_out and q.distance_to(stone) <= day_m and not town._near_road(t, q, float(hc.get("clear_m", 20.0))) \
			and not taken.any(func(o): return Vector2(float(o[0]), float(o[1])).distance_to(q) < float(hc.get("apart_m", 15.0)))
	var line: Array = []

	for q in town.items.run_points.call(near, look, 0):
		if line.size() < int(hc.get("snares", 6)) and keep.call(q, line):
			line.append([snappedf(q.x, 0.1), snappedf(q.y, 0.1), 0])

	var pits: Array = h.get("pits", [])
	var want: int = pits_want - pits.size()   # the extra pit at Tracking hunt.track_more_pit too

	for q in town.items.run_points.call(near, look, 1):
		if want > 0 and keep.call(q, line + pits + (h.get("no_run", []) as Array)):
			pits.append([snappedf(q.x, 0.1), snappedf(q.y, 0.1), 0, 0.0])
			want -= 1

	_track(rec, at, hc)   # reading the runs trains Tracking
	h["scout_n"] = int(h["scout_n"]) + 1
	h.erase("scout_at")
	h["pits"] = pits
	town._dirty = true

	if not line.is_empty():
		h["line"] = _ordered(line, stone)
		h["i"] = 0
		town._log(t, "%s found game trails %d m out: %d snare spots%s" % [str(rec.get("name", "")), int(near.distance_to(stone)), line.size(), ", a pit spot" if not pits.is_empty() else ""])

	return {"work": true}


# The spots in round order: the nearest to the stone first, then each the nearest to the last (as line_spots).
func _ordered(spots: Array, from: Vector2) -> Array:
	var left: Array = spots.duplicate()
	var out: Array = []

	while not left.is_empty():
		var k: int = 0

		for j in left.size():
			if Vector2(float(left[j][0]), float(left[j][1])).distance_to(from) < Vector2(float(left[k][0]), float(left[k][1])).distance_to(from):
				k = j

		from = Vector2(float(left[k][0]), float(left[k][1]))
		out.append(left[k])
		left.remove_at(k)

	return out


# Whether point p is in water (items.water_depth_at; none known: dry).
func _wet(p: Vector2) -> bool:
	return "water_depth_at" in town.items and (town.items.water_depth_at as Callable).is_valid() and float(town.items.water_depth_at.call(town._v3(p))) > 0.0


# The round is done: to the yard with the pack (its catch on the goods piles), then by the town for the rest of the shift.
func _home(t: Dictionary, rec: Dictionary, npc: Dictionary, h: Dictionary) -> Dictionary:
	town.run_watch.erase(str(rec["id"]))
	if not (h.get("pack", {}) as Dictionary).is_empty() and t.has("yard"):
		var y: Vector3 = town._v3(Vector2(float(t["yard"]["x"]), float(t["yard"]["z"])))

		if Vector2(y.x - npc["pos"].x, y.z - npc["pos"].z).length() > 4.0:
			return {"goal": town._via_road(rec, npc, y), "mps": 1.6}

		var paid: int = 0

		if TownMarketFood.own_role(town, rec):
			var catch: Dictionary = {}

			for number in h["pack"]:
				catch[str(town.items.town_item_id(int(number)))] = int(h["pack"][number])

			paid = TownMarketFood.drop_catch(town, t, rec, catch)   # own account: the town buys what it needs, his food waits for a stall
		else:
			for number in h["pack"]:
				town._yard_goods(t, str(number), int(h["pack"][number]))

		town._log(t, "%s brought in %s%s" % [str(rec.get("name", "")), ", ".join((h["pack"] as Dictionary).keys().map(func(n): return "%d %s" % [int(h["pack"][n]), str(town.items.town_item_id(int(n))).replace("_", " ")])), "; the town paid %d copper" % paid if paid > 0 else ""])
		h["pack"] = {}
		town._dirty = true
		return {"work": true}

	var spot: Vector3 = town.stand_spot(rec)

	if spot == Vector3.INF:
		return {}

	if Vector2(spot.x - npc["pos"].x, spot.z - npc["pos"].z).length() > 0.6:
		return {"goal": town._via_road(rec, npc, spot), "mps": 1.3}

	return {"work": false}


# Snares to make: the line's size less those set and in his hands. He makes them one at a time at a camp bench, hunt.make_s game seconds
# each, from the town's twine (kit) and sticks (the camp's pile). {} when none is to be made now (enough, or no stock).
func _make_snares(t: Dictionary, rec: Dictionary, npc: Dictionary, h: Dictionary, hc: Dictionary) -> Dictionary:
	var set_n: int = (h["line"] as Array).filter(func(s): return int(s[2]) > 0).size()
	var want: int = mini(int(hc.get("snares", 6)), maxi((h["line"] as Array).size(), 0)) - set_n - int(h.get("held", 0))

	if (want <= 0 and not h.has("make_until") and _fetch_for(h) != "snare") or (_fetch_for(h) != "" and _fetch_for(h) != "snare"):
		return {}   # enough, or the goods for another make are being fetched

	if not h.has("make_until"):
		if _fetch_for(h) == "":
			for item in SNARE_NEEDS:
				if _have(t, item) < int(SNARE_NEEDS[item]):
					return {}   # no stock: the line goes on with what he has

		var got: Variant = _fetch(t, rec, npc, h, SNARE_NEEDS, "snare")

		if got is Dictionary:
			return got   # to the piles by the fire

		if not bool(got):
			return {}   # a pile ran short: the line goes on with what he has

		h["make_until"] = town._now() + float(hc.get("make_s", 1200.0))
		town._dirty = true

	var bench: Vector3 = town._bench_seat(t, rec) if t.has("centre") else town.stand_spot(rec)

	if Vector2(bench.x - npc["pos"].x, bench.z - npc["pos"].z).length() > 0.6:
		return {"goal": town._via_road(rec, npc, bench), "mps": 1.3}

	if town._now() >= float(h["make_until"]):
		h.erase("make_until")
		h["held"] = int(h.get("held", 0)) + 1
		town._dirty = true

	return {"work": true}


# What make (snare, pit, knife) the goods being fetched are for: "" none.
func _fetch_for(h: Dictionary) -> String:
	return str(h.get("fetch", {}).get("for", ""))


# The goods `needs` taken in person (NPC same rules, Dave 23 Dec 2026: nothing from afar): twine from the town's kit at once, the rest at the
# piles by the fire (twine twisted there from plant fibre), one pile at a time. A walk goal while he goes; true when all are in hand; false
# when a pile ran short (what he took goes back). Call _have first: the stock is checked when the fetch starts, not again.
func _fetch(t: Dictionary, rec: Dictionary, npc: Dictionary, h: Dictionary, needs: Dictionary, what: String) -> Variant:
	if not h.has("fetch"):
		var rows: Array = []
		var kit: Dictionary = t.get("kit", {})
		var from_kit: int = 0

		for item in needs:
			var n: int = int(needs[item])
			var pile: String = str(item)

			if pile == "twine":
				from_kit = mini(int(kit.get("twine", 0)), n)
				kit["twine"] = int(kit.get("twine", 0)) - from_kit
				t["kit"] = kit
				n = (n - from_kit) * town._twine_fibre()
				pile = "plant_fibre"

			if n > 0:
				rows.append([pile, n])

		h["fetch"] = {"for": what, "rows": rows, "got": [], "kit": from_kit}
		town._dirty = true

	var f: Dictionary = h["fetch"]

	while not (f["rows"] as Array).is_empty():
		var row: Array = f["rows"][0]
		var at: Vector3 = town._camp_pile_spot(t, str(row[0]))

		if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > 2.0:
			return {"goal": town._via_road(rec, npc, at), "mps": 1.3}

		var took: int = town._camp_take(t, str(row[0]), int(row[1]))
		(f["rows"] as Array).pop_front()
		(f["got"] as Array).append([str(row[0]), took])
		town._dirty = true

		if took < int(row[1]):
			for g in f["got"]:   # short: all he took goes back on its pile, the kit's twine back to the kit
				if int(g[1]) > 0:
					town._camp_put(t, str(g[0]), int(g[1]))

			var kit2: Dictionary = t.get("kit", {})
			kit2["twine"] = int(kit2.get("twine", 0)) + int(f["kit"])
			t["kit"] = kit2
			h.erase("fetch")
			town._log(t, "%s found the pile by the fire short of %s" % [str(rec.get("name", "")), str(row[0]).replace("_", " ")])
			return false

	h.erase("fetch")
	return true


# A raw good on its camp pile; twine from the town's kit, or twisted at the bench from the fibre pile (recipes.json twine: 3 plant fibre).
func _have(t: Dictionary, item: String) -> int:
	if town.RAW.has(item):
		return town._camp_has(t, item)

	var n: int = int(t.get("kit", {}).get(item, 0))
	return n + floori(float(town._camp_has(t, "plant_fibre")) / float(town._twine_fibre())) if item == "twine" else n


# The snare line: the most worn trail cells (hunt.trail_min and over, as traps.json on_trail_min) outside the town circle (radius_m) and within hunt.day_m of the
# founding stone; none within hunt.clear_m of a road or path (Town trades design 8, Hunter rule 4), at least hunt.apart_m apart; up to
# hunt.snares, in walking order (each the nearest to the one before, from the stone).
func line_spots(t: Dictionary) -> Array:
	var hc: Dictionary = town.cfg.get("hunt", {})

	if not t.has("centre") or town.items == null or not town.items.trail_cells.is_valid():
		return []

	var stone: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var min_s: float = float(hc.get("trail_min", 0.3))
	var picked: Array = []

	for cell in town.items.trail_cells.call(stone, float(hc.get("day_m", 600.0)), min_s):
		var p: Vector2 = cell[0]

		if p.distance_to(stone) < float(t.get("radius_m", town.cfg.get("radius_m", 200.0))) or town._near_road(t, p, float(hc.get("clear_m", 20.0))):
			continue

		if picked.any(func(q): return (q as Vector2).distance_to(p) < float(hc.get("apart_m", 15.0))):
			continue

		picked.append(p)

		if picked.size() >= int(hc.get("snares", 6)):
			break

	var out: Array = []
	var from: Vector2 = stone

	while not picked.is_empty():
		var k: int = 0

		for j in picked.size():
			if (picked[j] as Vector2).distance_to(from) < (picked[k] as Vector2).distance_to(from):
				k = j

		from = picked[k]
		out.append([snappedf(from.x, 0.1), snappedf(from.y, 0.1), 0])
		picked.remove_at(k)

	return out


# --- Spiked pits and tracking (Town trades design T4c, Dave 22 Dec 2026 05:23Z: "they will probably take up tracking and monitoring game") ---

# At a pit spot: a set pit is looked at (the come-back roll; a body on its floor dressed where it lies, its parts in his pack); a pit with no
# cover gets a new spiked pit trap from his hands (set over the same hole, it digs nothing).
func _at_pit(t: Dictionary, rec: Dictionary, h: Dictionary, spot: Array, at: Vector3) -> void:
	var hc: Dictionary = town.cfg.get("hunt", {})
	rec["earned"] = float(rec.get("earned", 0.0)) + float(hc.get("spot_copper", 1.0))
	_pick_left(t, rec, h, at)

	if spot.size() > 4:   # a spot to look at: the runs round him are worked out now (_runs_known); a deer run near it keeps it, else it goes
		var run: float = float(town.items.run_distance.call(at.x, at.z, 1))

		if run <= float(hc.get("pit_run_m", 4.0)):
			spot.resize(4)
		elif run < INF:
			spot[4] = 2   # no deer run here: dropped at the round's end, a new spot looked for
			var no_run: Array = h.get("no_run", [])
			no_run.append([spot[0], spot[1]])   # never looked for again (fix-check #2815: the runs are forgotten away from him and read INF again)
			h["no_run"] = no_run.slice(-int(hc.get("no_run_keep", 20)))
			h["pits_day"] = -1

		return

	if int(spot[2]) > 0 and not rec.has("knife"):
		return   # NPC same rules: no knife in hand, the body stays in the pit (and no second cover over a set one); he makes one in town (_make_pit)

	if int(spot[2]) > 0:
		var look: Dictionary = town.items.crew_pit_check(int(spot[2]), Vector3(at.x, float(spot[3]), at.z))

		if str(look.get("species", "")) != "":
			knife_blows(town, rec, int(_row(str(look["species"])).get("blows", 4)), _knife_speed)

			for part in dress(str(look["species"])):
				_carry_or_leave(t, rec, h, str(part[0]), int(town.items.town_item_number(str(part[0]))), int(part[1]), at)

			h["caught"] = int(h.get("caught", 0)) + 1
			rec["earned"] = float(rec.get("earned", 0.0)) + float(hc.get("pit_copper", 12.0))
			town._log(t, "%s dressed a %s from a pit" % [str(rec.get("name", "")), str(look["species"]).replace("_", " ")])

		if bool(look.get("cover", false)):
			return

		spot[2] = 0   # the cover broke as it fell in: a new one from his hands

	if int(h.get("pit_kits", 0)) <= 0:
		return

	var placed: Dictionary = town.items.crew_trap_set(PIT_ITEM, at, str(t["id"]))

	if placed.has("id"):
		spot[2] = int(placed["id"])
		spot[3] = snappedf(at.y, 0.01)   # the rim: the ground before the dig
		h["pit_kits"] = int(h["pit_kits"]) - 1


# The carry figures (weights.json), read once.
var _carry: Dictionary = {}


func _carry_cfg() -> Dictionary:
	if _carry.is_empty():
		_carry = CarryRules.load_config()

	return _carry


# The body weight his carry limit is worked out from: a staff member has no vitals row, so the player's default body (75 kg, thread pick).
func _body_kg(rec: Dictionary) -> float:
	return float(rec.get("weight", 75.0))


# `count` of `item` into his pack as far as a player's carry limit allows (as a player's _take_in, NPC same rules); the rest laid on a pile
# LEFT_OFF_M off the spot (a player's drops at his feet), listed in h.left, taken on a later visit (_pick_left).
func _carry_or_leave(t: Dictionary, rec: Dictionary, h: Dictionary, item: String, number: int, count: int, at: Vector3) -> void:
	var cc: Dictionary = _carry_cfg()
	var pack: Dictionary = h.get("pack", {})
	var n: String = str(number)
	var fit: int = CarryRules.fit_count(item, count, _pack_kg(pack, cc), _body_kg(rec), cc)

	if fit > 0:
		pack[n] = int(pack.get(n, 0)) + fit

	h["pack"] = pack

	if fit < count:
		var by: Vector3 = at + Vector3(LEFT_OFF_M, 0.0, 0.0)
		var pile: int = int(town.items.crew_pile_goods(-1, by, int(n), count - fit, str(t["id"])))
		var left: Array = h.get("left", [])
		var row: Array = [pile, int(n), snappedf(by.x, 0.1), snappedf(by.z, 0.1)]

		if not left.has(row):   # a second overflow of the same item joins its pile
			left.append(row)

		h["left"] = left

	town._dirty = true


# Kilograms in his pack (item number -> count).
func _pack_kg(pack: Dictionary, cc: Dictionary) -> float:
	var kg: float = 0.0

	for n in pack:
		kg += float(pack[n]) * CarryRules.weight_of(str(town.items.town_item_id(int(n))), cc)

	return kg


# At a spot: the parts he left on a pile there (too heavy for his pack then) into his pack, as far as his carry limit allows. A pile gone
# (taken, rotted) drops off his list.
func _pick_left(t: Dictionary, rec: Dictionary, h: Dictionary, at: Vector3) -> void:
	var left: Array = h.get("left", [])

	if left.is_empty():
		return

	var cc: Dictionary = _carry_cfg()
	var pack: Dictionary = h.get("pack", {})

	for row in left.duplicate():
		var by: Vector3 = Vector3(float(row[2]), at.y, float(row[3]))

		if Vector2(by.x - at.x, by.z - at.z).length() > LEFT_OFF_M + 1.0:
			continue

		var pile: int = int(town.items.crew_pile_find(int(row[0]), by, int(row[1]), str(t["id"])))   # -1 when gone or turned to another item (rotted)

		if pile < 0:
			left.erase(row)
			continue

		var id: String = str(town.items.town_item_id(int(row[1])))
		var fit: int = CarryRules.fit_count(id, int(town.items.crew_pile_count(pile, str(t["id"]))), _pack_kg(pack, cc), _body_kg(rec), cc)
		var got: int = int(town.items.crew_pile_take(pile, str(t["id"]), fit)[1]) if fit > 0 else 0

		if got > 0:
			pack[str(int(row[1]))] = int(pack.get(str(int(row[1])), 0)) + got

		if int(town.items.crew_pile_count(pile, str(t["id"]))) <= 0:
			left.erase(row)

	h["pack"] = pack
	h["left"] = left
	town._dirty = true


# A spiked pit trap to make when a pit has no cover and none is in his hands: first the leaves, picked by hand off the forest floor near the
# pit (2000; no town stock holds them), then the kit at a camp bench from the town's twine and sticks (the shovel too: 2 sticks by hand) in
# hunt.pit_make_s game seconds. {} when none is wanted now or the town lacks the stock.
func _make_pit(t: Dictionary, rec: Dictionary, npc: Dictionary, h: Dictionary, hc: Dictionary) -> Dictionary:
	var pits: Array = h.get("pits", [])
	var want: bool = pits.any(func(p): return int(p[2]) <= 0 and (p as Array).size() < 5) and int(h.get("pit_kits", 0)) <= 0   # not for a spot still to look at

	var knife_only: bool = _fetch_for(h) == "knife" or (_fetch_for(h) == "" and not rec.has("knife") and pits.any(func(p): return int(p[2]) > 0))   # a set pit, no knife: a stone knife by hand first, the kit later
	var mine: bool = _fetch_for(h) == "pit" or _fetch_for(h) == "knife"

	if (not want and not knife_only and not h.has("pit_until") and not mine) or (_fetch_for(h) != "" and not mine):
		return {}

	if not h.has("pit_until"):
		var needs: Dictionary = {} if knife_only else PIT_NEEDS.duplicate()

		if not rec.has("knife"):
			for item in KNIFE_NEEDS:
				needs[item] = int(needs.get(item, 0)) + int(KNIFE_NEEDS[item])

		if not mine:
			var keep: Dictionary = needs.duplicate()

			if not knife_only:
				keep["stone"] = int(keep.get("stone", 0)) + 1   # the shovel recipe keeps a stone: one more on the pile, not taken

			for item in keep:
				if _have(t, item) < int(keep[item]):
					return {}

			if not knife_only and int(h.get("leaves", 0)) < PIT_LEAVES:
				return _pick_leaves(rec, npc, h, pits, hc)

		var got: Variant = _fetch(t, rec, npc, h, needs, "knife" if knife_only else "pit")

		if got is Dictionary:
			return got   # to the piles by the fire

		if not bool(got):
			return {}   # a pile ran short

		if not rec.has("knife"):
			rec["knife"] = "stone_knife"   # his own, kept: the kit and the dressing need it

		if knife_only:
			town._log(t, "%s made a stone knife by the fire" % str(rec.get("name", "")))
			return {}

		h["leaves"] = int(h["leaves"]) - PIT_LEAVES
		h["pit_until"] = town._now() + float(hc.get("pit_make_s", 3600.0))
		town._dirty = true

	var bench: Vector3 = town._bench_seat(t, rec) if t.has("centre") else town.stand_spot(rec)

	if Vector2(bench.x - npc["pos"].x, bench.z - npc["pos"].z).length() > 0.6:
		return {"goal": town._via_road(rec, npc, bench), "mps": 1.3}

	if town._now() >= float(h["pit_until"]):
		h.erase("pit_until")
		h["pit_kits"] = int(h.get("pit_kits", 0)) + 1
		town._dirty = true

	return {"work": true}


# The leaves for a pit trap, picked in person from the world's leaf litter within hunt.leaves_m of the pit with no cover. {} when none lies there.
func _pick_leaves(rec: Dictionary, npc: Dictionary, h: Dictionary, pits: Array, hc: Dictionary) -> Dictionary:
	var open: Array = pits.filter(func(p): return int(p[2]) <= 0 and (p as Array).size() < 5)
	var near: Vector3 = town._v3(Vector2(float(open[0][0]), float(open[0][1])))
	var found: Dictionary = _leaf_at.get(str(rec["id"]), {})
	h.erase("leaf_at")   # a town saved before (town audit 22 Dec 2026): JSON made its Vector3 a String, and the plan stopped at it after each restart

	if found.is_empty():
		found = town.items.crew_gather_find(near, float(hc.get("leaves_m", 40.0)), "leaves", [])

		if found.has("wait"):
			return {"goal": town._via_road(rec, npc, near), "mps": 1.6}

		if not found.has("pos"):
			return {}   # no litter near the pit: the snares go on

		_leaf_at[str(rec["id"])] = found

	var pos: Vector3 = found["pos"]

	if Vector2(pos.x - npc["pos"].x, pos.z - npc["pos"].z).length() > 1.5:
		return {"goal": town._via_road(rec, npc, pos), "mps": 1.6}

	h["leaves"] = int(h.get("leaves", 0)) + town.items.crew_gather_take(found, PIT_LEAVES - int(h.get("leaves", 0)))
	_leaf_at.erase(str(rec["id"]))
	town._dirty = true
	return {"work": true}


# Tracking (Hunter rule 2): a spot of his round within hunt.track_m of an animal run is one practice of skills.json "track", as a player's
# (NPC_NEEDS_PLAN N3: the player skill code, day cap, 24 by use).
func _track(rec: Dictionary, at: Vector3, hc: Dictionary) -> void:
	if not town.items.run_distance.is_valid() or float(town.items.run_distance.call(at.x, at.z, -1)) > float(hc.get("track_m", 6.0)):
		return

	NpcSkills.practice_skill(town, rec, "tracking", float(NpcSkills.web().get("actions", {}).get("track", {}).get("difficulty", 1.0)), town._now())


# Up to n new pit spots: worn trail cells on a deer run (ranges.json deer kind 1: within hunt.pit_run_m), with the snare line's rules (outside
# the circle, within day_m, clear_m of roads) and apart_m from every spot in `avoid` (the snares and the pits he has). He keeps hunt.pits
# pits, one more at Tracking hunt.track_more_pit or over.
func pit_spots(t: Dictionary, avoid: Array, n: int) -> Array:
	var hc: Dictionary = town.cfg.get("hunt", {})

	if n <= 0 or not t.has("centre") or town.items == null or not town.items.trail_cells.is_valid() or not town.items.run_distance.is_valid():
		return []

	var stone: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var taken: Array = avoid.map(func(s): return Vector2(float(s[0]), float(s[1])))
	var out: Array = []

	for cell in town.items.trail_cells.call(stone, float(hc.get("day_m", 600.0)), float(hc.get("trail_min", 0.3))):
		var p: Vector2 = cell[0]

		if p.distance_to(stone) < float(t.get("radius_m", town.cfg.get("radius_m", 200.0))) or town._near_road(t, p, float(hc.get("clear_m", 20.0))):
			continue

		if taken.any(func(q): return (q as Vector2).distance_to(p) < float(hc.get("apart_m", 15.0))):
			continue

		var run: float = float(town.items.run_distance.call(p.x, p.y, 1))

		if run > float(hc.get("pit_run_m", 4.0)) and run < INF:
			continue

		taken.append(p)
		out.append([snappedf(p.x, 0.1), snappedf(p.y, 0.1), 0, 0.0] + ([1] if run == INF else []))   # INF: the runs there not worked out yet (no player near): he goes to look first (gate review #2815)

		if out.size() >= n:
			break

	return out


func _row(species: String) -> Dictionary:   # carcass.json, read once
	if _carcass.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CARCASS_PATH))
		_carcass = parsed.get("species", {}) if typeof(parsed) == TYPE_DICTIONARY else {}
		_knife_speed = parsed.get("knife_speed", {}) if typeof(parsed) == TYPE_DICTIONARY else {}

	return _carcass.get(species, {})


# NPC same rules (Dave 23 Dec 2026): a carcass is dressed with a knife in hand, as a player's (server_items _process_carcass): the species'
# blows divided by the knife's speed (carcass.json knife_speed by the knife's material), each blow wears the knife one use (drops.json
# tool_wear: knife "carcass" 1). -> the blows; 0 with no knife (nothing dressed). A worn-out knife is gone (rec.knife erased).
# shortcut: no skill or luck on the parts (the town staff have no skills yet); the knife does not dull (a player's dulls, then wears twice as fast).
static func knife_blows(of_town, rec: Dictionary, base_blows: int, speeds: Dictionary) -> int:
	var knife: String = str(rec.get("knife", ""))

	if knife == "":
		return 0

	if not rec.has("knife_uses"):
		var uses: float = float(of_town.items.town_tool(knife).get("uses", 0)) if of_town.items != null and of_town.items.has_method("town_tool") else 0.0
		rec["knife_uses"] = uses if uses > 0.0 else 1.0e9   # a knife with no durability row does not wear

	var blows: int = maxi(ceili(float(maxi(base_blows, 1)) / maxf(float(speeds.get(knife.get_slice("_", 0), 1.0)), 0.1)), 1)
	rec["knife_uses"] = float(rec["knife_uses"]) - float(blows)

	if float(rec["knife_uses"]) <= 0.0:
		rec.erase("knife")
		rec.erase("knife_uses")

	return blows


# The parts a carcass of `species` gives (carcass.json: each part a roll between its min and max, as a player's knife gets them).
func dress(species: String) -> Array:
	var out: Array = []

	for part in _row(species).get("parts", []):
		var n: int = _rng.randi_range(int(part[1]), int(part[2]))   # luck-exempt: an NPC\'s own work, no player takes part

		if n > 0:
			out.append([str(part[0]), n])

	return out
