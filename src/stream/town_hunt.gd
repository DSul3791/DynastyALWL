extends RefCounted

# The town hunter (Town trades design T4a, Dave 22 Dec 2026 05:23Z: "hunters ... may hunt everywhere outside the town; daylight and sleep
# limit him; he tracks and watches game; he goes no more than a day away"). All in person, on the server: he makes his snares at the town
# bench from the town's twine and sticks, walks his snare line on the worn game trails outside the town circle, sets the snares, checks them
# (the come-back roll, traps.json away_note), takes each whole catch and carries it to the yard's goods piles. Numbers: town.json "hunt",
# the thread's picks, open to Dave. Plan: /mnt/project-files/town-trades/T4_Hunter_Butcher_Plan.md.

const SNARE_NEEDS := {"twine": 3, "stick": 2}   # recipes.json snare (number 177): 3 twine, 2 sticks at the workbench

var town_ref: WeakRef   # the ServerTown (weak: no RefCounted cycle)
var town:
	get:
		return town_ref.get_ref() if town_ref != null else null


# The hunter's plan on shift (paid): make the missing snares, then the round of his line, then the catch to the yard. Off shift: the town's
# usual night (server_town _plan_of).
func plan(t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var hc: Dictionary = town.cfg.get("hunt", {})
	var h: Dictionary = rec.get("hunt", {})
	rec["hunt"] = h

	if not h.has("line") or ((h["line"] as Array).is_empty() and int(h.get("line_day", -1)) != town._day(town._now())):
		h["line"] = line_spots(t)   # [[x, z, snare id or 0], ...]; none yet (no worn trail): looked for again the next day
		h["line_day"] = town._day(town._now())
		h["i"] = 0
		town._dirty = true

	var making: Dictionary = _make_snares(t, rec, npc, h, hc)

	if not making.is_empty():
		return making

	if int(h.get("round_day", -1)) == town._day(town._now()) or (h["line"] as Array).is_empty():
		return _home(t, rec, npc, h)   # the round is done today (or no trail to hunt): the catch to the yard, then by the town

	var spot: Array = h["line"][int(h["i"])]
	var at: Vector3 = town._v3(Vector2(float(spot[0]), float(spot[1])))
	town.run_watch[str(rec["id"])] = npc["pos"]   # out on his round: the animal runs round him are worked out as round a player (ServerRanges.tick)

	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > 1.5:
		return {"goal": town._via_road(rec, npc, at), "mps": 1.6}

	if not _runs_known(h, at, hc):
		return {"work": true}   # he looks round for signs while the runs here are worked out

	_at_spot(t, rec, h, spot, at)
	h["i"] = int(h["i"]) + 1

	if int(h["i"]) >= (h["line"] as Array).size():
		h["i"] = 0
		h["round_day"] = town._day(town._now())

	town._dirty = true
	return {"work": true}


# At a line spot: a set snare is checked (a catch goes in his pack); an empty spot gets a snare from his hands.
func _at_spot(t: Dictionary, rec: Dictionary, h: Dictionary, spot: Array, at: Vector3) -> void:
	var hc: Dictionary = town.cfg.get("hunt", {})
	rec["earned"] = float(rec.get("earned", 0.0)) + float(hc.get("spot_copper", 1.0))   # pay by output: each spot of the round worked

	if int(spot[2]) > 0:
		var got: int = town.items.crew_snare_check(int(spot[2]))

		if got > 0:
			var pack: Dictionary = h.get("pack", {})
			pack[str(got)] = int(pack.get(str(got), 0)) + 1
			h["pack"] = pack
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
func _runs_known(h: Dictionary, at: Vector3, hc: Dictionary) -> bool:
	if town.items == null or not town.items.run_distance.is_valid() or float(town.items.run_distance.call(at.x, at.z, -1)) < INF:
		h.erase("runs_wait")
		return true

	if not h.has("runs_wait"):
		h["runs_wait"] = town._now() + float(hc.get("runs_wait_s", 600.0))

	if town._now() < float(h["runs_wait"]):
		return false

	h.erase("runs_wait")
	return true


# The round is done: to the yard with the pack (its catch on the goods piles), then by the town for the rest of the shift.
func _home(t: Dictionary, rec: Dictionary, npc: Dictionary, h: Dictionary) -> Dictionary:
	town.run_watch.erase(str(rec["id"]))
	if not (h.get("pack", {}) as Dictionary).is_empty() and t.has("yard"):
		var y: Vector3 = town._v3(Vector2(float(t["yard"]["x"]), float(t["yard"]["z"])))

		if Vector2(y.x - npc["pos"].x, y.z - npc["pos"].z).length() > 4.0:
			return {"goal": town._via_road(rec, npc, y), "mps": 1.6}

		for number in h["pack"]:
			town._yard_goods(t, str(number), int(h["pack"][number]))

		town._log(t, "%s brought in %s" % [str(rec.get("name", "")), ", ".join((h["pack"] as Dictionary).keys().map(func(n): return "%d %s" % [int(h["pack"][n]), str(town.items.town_item_id(int(n))).replace("_", " ")]))])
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

	if want <= 0 and not h.has("make_until"):
		return {}

	if not h.has("make_until"):
		for item in SNARE_NEEDS:
			if _have(t, item) < int(SNARE_NEEDS[item]):
				return {}   # no stock: the line goes on with what he has

		for item in SNARE_NEEDS:
			_take(t, item, int(SNARE_NEEDS[item]))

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


# A raw good on its camp pile; twine from the town's kit, or twisted at the bench from the fibre pile (recipes.json twine: 3 plant fibre).
func _have(t: Dictionary, item: String) -> int:
	if town.RAW.has(item):
		return town._camp_has(t, item)

	var n: int = int(t.get("kit", {}).get(item, 0))
	return n + floori(float(town._camp_has(t, "plant_fibre")) / float(town._twine_fibre())) if item == "twine" else n


func _take(t: Dictionary, item: String, n: int) -> void:
	if town.RAW.has(item):
		town._camp_take(t, item, n)
		return

	var kit: Dictionary = t.get("kit", {})
	var got: int = mini(int(kit.get(item, 0)), n)
	kit[item] = int(kit.get(item, 0)) - got
	t["kit"] = kit

	if item == "twine" and got < n:
		town._camp_take(t, "plant_fibre", (n - got) * town._twine_fibre())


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
