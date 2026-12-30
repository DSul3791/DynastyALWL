extends RefCounted

# The fisher's instruction set (Dave 25 Dec 2026, R-NPC-JOB-SETS: one set a job title, never combined). Static functions; `town` is the
# ServerTown node. Moved out of server_town.gd as it was (no rule change).
# The town fisher (Town_Trades_Design.md v1.21 T6, s8 "Fisher": "Makes fish traps at his workbench. Sets them in River Rd's water. Checks
# them each morning. Smokes the catch."). Tobin moves in at the trades' T2 (move_vendor_to_staff); until then no staff row has the role.
# On shift, the first he can do: (1) a trap short of fisher.traps: he makes a Primitive fish trap from the yard's sticks and twine (or fibre)
# and sets it at the next trap spot; (2) a trap not looked at today: he walks to its shore spot and takes the catch out (the trap's hours
# are rolled as when a player opens it); (3) at the town smoker (t.fisher_smoker, laid by the stage that builds the shop's shed), each fish
# with one sea salt from the yard becomes smoked fish; (4) the rest to the yard's goods piles (the town larder). Thread picks, open to Dave:
# the trap's goods are taken at the yard and the trap made at a bench in fisher.make_s; each fish smoked in fisher.smoke_s (NPC same rules,
# Dave 23 Dec 2026); no bait.

const TownMarketFood := preload("res://src/stream/town_market_food.gd")   # own account and the market stall (food plan 3.8, F4c)
const TownTrades := preload("res://src/stream/town_trades.gd")

# Trap spots in the fresh water River Rd leads to (places.fresh): rings round it, fisher.depth_m deep at the spot itself (items.water_depth_at,
# else the water kind's cell depth), fisher.spacing_m apart, each with a dry shore spot within fisher.shore_m where the fisher stands.
# [[water x, z, shore x, z], ...], up to fisher.traps. Kept once found; none found: looked for again the next day.
static func _trap_spots(town, t: Dictionary) -> Array:
	if t.has("trap_spots") and (not (t["trap_spots"] as Array).is_empty() or int(t.get("trap_spots_day", -1)) >= town._day(town._now())):
		return t["trap_spots"]

	var fc: Dictionary = town.cfg.get("fisher", {})
	var kind_at: Callable = town.items.water_kind_at if town.items != null and "water_kind_at" in town.items else Callable()
	var out: Array = []

	if not kind_at.is_valid() or not t.get("places", {}).has("fresh"):
		return out

	var mid: Vector2 = Vector2(float(t["places"]["fresh"][0]), float(t["places"]["fresh"][1]))
	var rings: Array = fc.get("rings_m", [0.0, 30.0, 3.0])
	var depth: Array = fc.get("depth_m", [0.4, 2.5])
	var r: float = float(rings[0])

	while r <= float(rings[1]) and out.size() < int(fc.get("traps", 4)):
		var n: int = 1 if r <= 0.0 else int(fc.get("angles", 16))

		for k in n:
			var at: Vector2 = (mid + Vector2.from_angle(TAU * float(k) / float(n)) * r).snapped(Vector2(0.1, 0.1))   # spaced as stored
			var d: float = _water_m(town, kind_at, at, true)

			if d < float(depth[0]) or d > float(depth[1]) or out.any(func(o): return at.distance_to(Vector2(float(o[0]), float(o[1]))) < float(fc.get("spacing_m", 6.0))):
				continue

			var shore: Vector2 = _dry_beside(town, kind_at, at, float(fc.get("shore_m", 4.0)))

			if shore != Vector2.INF and out.size() < int(fc.get("traps", 4)):
				out.append([at.x, at.y, snappedf(shore.x, 0.1), snappedf(shore.y, 0.1)])

		r += float(rings[2])

	t["trap_spots"] = out
	t["trap_spots_day"] = town._day(town._now())
	return out


# Metres of water at `at`: the point's own depth when the items have water_depth_at, else the water kind's (fresh: river and lake only).
static func _water_m(town, kind_at: Callable, at: Vector2, fresh: bool) -> float:
	var w: Dictionary = kind_at.call(at.x, at.y)

	var kind: String = str(w.get("kind", ""))
	var point: bool = "water_depth_at" in town.items and (town.items.water_depth_at as Callable).is_valid()

	if not fresh and point:
		return maxf(float(town.items.water_depth_at.call(town._v3(at))), 0.0)   # the shore: any water at the point itself (a brook or pond too)

	if not (kind in ["river", "lake"] or (not fresh and kind.begins_with("sea"))):
		return 0.0

	if point:
		return maxf(float(town.items.water_depth_at.call(town._v3(at))), 0.0)

	return float(w.get("depth", 0.0))


# The nearest dry point to `at` within `reach` (8 headings, 1 m steps), Vector2.INF when all is water.
static func _dry_beside(town, kind_at: Callable, at: Vector2, reach: float) -> Vector2:
	var d: float = 1.0

	while d <= reach:
		for k in 8:
			var p: Vector2 = at + Vector2.from_angle(TAU * float(k) / 8.0) * d

			if _water_m(town, kind_at, p, false) <= 0.0:
				return p

		d += 1.0

	return Vector2.INF


# The fisher's shift, the first he can do, each in person: (1) a trap short: with no trap in hand he walks to the yard for its goods and makes
# it at a bench; with one he walks to the next free spot's shore and sets it; (2) a trap not looked at today: he walks to its shore and takes the
# catch; (3) with fish and salt in hand, at the town smoker he smokes them; (4) with a catch, at the yard he takes salt for the fish (when the
# town has a smoker) and puts down the rest.
static func _fisher_plan(town, t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	TownMarketFood.own_account(town, rec)   # he works for himself (Dave 29 Dec 2026)
	var market: Dictionary = TownMarketFood.stall_plan(town, t, rec, npc, (rec.get("catch", {}) as Dictionary).is_empty() and not rec.has("smoke_until"))   # his food at a stall in the morning

	if not market.is_empty():
		return market

	var traps: Array = (rec.get("traps", []) as Array).filter(func(trap): return town.items.crew_item_pos(int(trap["id"])) != Vector3.INF)   # one a player took or broke is set again
	rec["traps"] = traps
	var spots: Array = _trap_spots(town, t)
	var yard_at: Vector3 = town._goods_spot(t["yard"], 0) if t.has("yard") else Vector3.INF

	if traps.size() < spots.size() and int(rec.get("trap_fail_day", -1)) < town._day(town._now()):
		if int(rec.get("kits", 0)) <= 0 and bool(rec.get("trap_goods", false)):   # NPC same rules: the trap's goods in hand, made at a bench (a workbench recipe)
			var bench: Vector3 = town._bench_seat(t, rec) if t.has("centre") else yard_at

			if _fisher_far(town, npc, bench):
				return {"goal": town._via_road(rec, npc, bench), "mps": 1.3}

			if not rec.has("trap_until"):
				rec["trap_until"] = town._now() + float(town.cfg.get("fisher", {}).get("make_s", 1200.0))
				town._dirty = true
			elif town._now() >= float(rec["trap_until"]):
				rec.erase("trap_until")
				rec.erase("trap_goods")
				rec["kits"] = int(rec.get("kits", 0)) + 1
				town._dirty = true
				town._log(t, "%s made a fish trap at the bench" % str(rec.get("name", "")))

			return {"face": bench, "work": true}

		if int(rec.get("kits", 0)) <= 0 and yard_at != Vector3.INF:
			if _fisher_far(town, npc, yard_at):
				return {"goal": town._via_road(rec, npc, yard_at), "mps": 1.3}

			_fisher_make(town, t, rec)
			return {"face": yard_at, "work": true}

		for sp in spots:
			if int(rec.get("kits", 0)) <= 0 or traps.any(func(trap): return str(trap["spot"]) == str(sp)):
				continue

			var shore: Vector3 = town._v3(Vector2(float(sp[2]), float(sp[3])))

			if _fisher_far(town, npc, shore):
				return {"goal": town._via_road(rec, npc, shore), "mps": 1.3}

			_fisher_set(town, t, rec, sp)
			return {"face": town._v3(Vector2(float(sp[0]), float(sp[1]))), "work": true}

	for trap in traps:
		if int(trap.get("day", -1)) >= town._day(town._now()):
			continue

		var sp: Array = trap["spot"]
		var shore: Vector3 = town._v3(Vector2(float(sp[2]), float(sp[3])))

		if _fisher_far(town, npc, shore):
			return {"goal": town._via_road(rec, npc, shore), "mps": 1.3}

		_fisher_check(town, t, rec, trap)
		return {"face": town._v3(Vector2(float(sp[0]), float(sp[1]))), "work": true}

	var smoker: Vector3 = town.items.crew_item_pos(int(t.get("fisher_smoker", -1))) if t.has("fisher_smoker") else Vector3.INF

	if smoker != Vector3.INF and _fisher_fish(town, rec) > 0 and int(rec.get("salt", 0)) > 0:
		if _fisher_far(town, npc, smoker):
			return {"goal": town._via_road(rec, npc, smoker), "mps": 1.3}

		if not rec.has("smoke_until"):   # NPC same rules: the smoker's recipe time, each fish (fisher.smoke_s)
			rec["smoke_until"] = town._now() + float(town.cfg.get("fisher", {}).get("smoke_s", 300.0)) * float(mini(_fisher_fish(town, rec), int(rec.get("salt", 0))))
			town._dirty = true
		elif town._now() >= float(rec["smoke_until"]):
			rec.erase("smoke_until")
			_fisher_smoke(town, t, rec)

		return {"face": smoker, "work": true}

	if not (rec.get("catch", {}) as Dictionary).is_empty() and yard_at != Vector3.INF:
		if _fisher_far(town, npc, yard_at):
			return {"goal": town._via_road(rec, npc, yard_at), "mps": 1.3}

		_fisher_drop(town, t, rec, smoker != Vector3.INF)
		return {"face": yard_at, "work": true}

	return {}


static func _fisher_far(town, npc: Dictionary, at: Vector3) -> bool:
	return Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > float(town.cfg.get("fisher", {}).get("stand_m", 2.0))


# At the yard: one trap's goods (fisher.trap_kit's recipe: its twine, else twisted from plant fibre) from the yard's goods, into his hands
# (rec.trap_goods); he makes it at a bench in fisher.make_s (_fisher_plan).
# Short of the goods, he tries again the next day.
static func _fisher_make(town, t: Dictionary, rec: Dictionary) -> void:
	var needs: Array = town.items.crew_recipe(str(town.cfg.get("fisher", {}).get("trap_kit", "fish_trap"))).get("needs", [])

	for need in needs:
		var have: int = town._yard_count(t, str(need[0])) + (floori(float(town._yard_count(t, "plant_fibre")) / float(town._twine_fibre())) if str(need[0]) == "twine" else 0)

		if have < int(need[1]):
			rec["trap_fail_day"] = town._day(town._now())
			town._log(t, "%s cannot make a fish trap: the yard is short of %s" % [str(rec.get("name", "")), str(need[0])])
			return

	for need in needs:
		var n: int = town._yard_take(t, str(need[0]), int(need[1]))

		if str(need[0]) == "twine" and n < int(need[1]):
			town._yard_take(t, "plant_fibre", (int(need[1]) - n) * town._twine_fibre())   # he twists the rest from fibre

	rec["trap_goods"] = true   # in his hands: he makes the trap at a bench (_fisher_plan)
	town._dirty = true


# At the shore: the trap in his hands goes in at spot `sp` (the player's placing rules). Refused (the water there is too shallow, something
# stands there): the spot is dropped from the town's list and he keeps the trap for the next one; the ground not ready: tried again later.
static func _fisher_set(town, t: Dictionary, rec: Dictionary, sp: Array) -> void:
	var got: Dictionary = town.items.crew_fish_trap_set(str(town.cfg.get("fisher", {}).get("trap_kit", "fish_trap")), Vector3(float(sp[0]), NAN, float(sp[1])), 0, str(t["id"]))

	if not got.has("id"):
		if not str(got.get("why", "")).contains("not ready"):
			(t["trap_spots"] as Array).erase(sp)   # shortcut: a dropped spot is replaced only when the list is empty and looked for again
		else:
			rec["trap_fail_day"] = town._day(town._now())

		town._log(t, "%s could not set a fish trap at %d, %d: %s" % [str(rec.get("name", "")), int(sp[0]), int(sp[1]), str(got.get("why", ""))])
		return

	rec["kits"] = int(rec.get("kits", 0)) - 1
	var traps: Array = rec.get("traps", [])
	traps.append({"id": int(got["id"]), "spot": sp, "day": town._day(town._now())})   # set today: first looked at tomorrow morning
	rec["traps"] = traps
	town._dirty = true
	town._log(t, "%s set a fish trap at %d, %d" % [str(rec.get("name", "")), int(sp[0]), int(sp[1])])


# The morning look at one trap: its catch goes into his basket (rec.catch: item id -> count). Shortcut: a fish's own weight is not kept in
# the basket or on the yard's piles (counts only, as all yard goods).
static func _fisher_check(town, t: Dictionary, rec: Dictionary, trap: Dictionary) -> void:
	trap["day"] = town._day(town._now())
	var catch: Dictionary = rec.get("catch", {})
	var n: int = 0

	for row in town.items.crew_fish_trap_check(int(trap["id"])):
		catch[str(row[0])] = int(catch.get(str(row[0]), 0)) + int(row[1])
		n += int(row[1])

	rec["catch"] = catch
	town._dirty = true

	if n > 0:
		town._log(t, "%s took %d from a fish trap" % [str(rec.get("name", "")), n])


# The fish in his basket (the ingredient group "fish"; a crab or lobster is not smoked).
static func _fisher_fish(town, rec: Dictionary) -> int:
	var n: int = 0

	for id in rec.get("catch", {}):
		if town.items.crew_in_group("fish", str(id)):
			n += int(rec["catch"][id])

	return n


# At the smoker: each fish with one sea salt he carries becomes fisher.smoke_item (recipes.json smoked_fish: 1 fish, 1 sea salt).
static func _fisher_smoke(town, t: Dictionary, rec: Dictionary) -> void:
	var catch: Dictionary = rec["catch"]
	var made: int = 0

	for id in catch.keys():
		if not town.items.crew_in_group("fish", str(id)):
			continue

		var n: int = mini(int(catch[id]), int(rec.get("salt", 0)) - made)
		catch[id] = int(catch[id]) - n
		made += n

		if int(catch[id]) <= 0:
			catch.erase(id)

	rec["salt"] = int(rec.get("salt", 0)) - made

	if made > 0:
		var item: String = str(town.cfg.get("fisher", {}).get("smoke_item", "smoked_fish"))
		catch[item] = int(catch.get(item, 0)) + made
		town._dirty = true
		town._log(t, "%s smoked %d fish" % [str(rec.get("name", "")), made])


# At the yard: with a town smoker he keeps the fish and takes a sea salt for each that the yard has; the rest of the basket goes onto the
# goods piles (all of it when there is no smoker or no salt).
static func _fisher_drop(town, t: Dictionary, rec: Dictionary, smoker: bool) -> void:
	rec.erase("smoke_until")   # a smoke left unfinished (the smoker gone) starts again from the beginning
	var salt_id: String = str(town.cfg.get("fisher", {}).get("salt", "sea_salt"))
	var keep_fish: bool = smoker and int(rec.get("salt", 0)) == 0 and _fisher_fish(town, rec) > 0 and town._yard_count(t, salt_id) > 0

	if keep_fish:
		rec["salt"] = TownTrades.town_buy(town, t, rec, salt_id, _fisher_fish(town, rec)) if TownMarketFood.own_role(town, rec) else town._yard_take(t, salt_id, _fisher_fish(town, rec))   # own account: he buys it at R

	var catch: Dictionary = rec.get("catch", {})
	var goods: Dictionary = {}

	for id in catch.keys():
		if keep_fish and town.items.crew_in_group("fish", str(id)):
			continue

		goods[str(id)] = int(catch[id])
		catch.erase(id)

	TownMarketFood.drop_catch(town, t, rec, goods)   # own account: the town buys what it needs, his food waits for a stall; else onto the goods piles

	rec["catch"] = catch
	town._dirty = true
