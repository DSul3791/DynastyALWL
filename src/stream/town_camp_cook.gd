extends RefCounted
# The camp cook (food plan F7a, /mnt/project-files/design/FOOD_SYSTEM_PLAN.md 3.10; Dave approved the plan 29 Dec 2026 19:48Z). His own job
# set (R-NPC-JOB-SETS): role camp_cook.
# - Hire (Tom's hire look, ServerTown beside the temple keeper's): a road camp (TownFrontCamp, t.road_camps) whose first fire stands, with
#   camp_cook.min_crew (6) or more workers who sleep there, gets a cook once the funds hold camp_cook.hire_days (3) days of his wage. One
#   hire a look; one cook a camp; the staff rows cap the cooks.
# - He lives at his camp (rec cook_camp; rec camp_drop and camp_at, so his nights follow the camp rules: ServerTown._front_camp). A camp with
#   no crew left: the next camp that needs a cook, else his town work spot (the plain plan) till one does.
# - His work week is his own (ServerTown._work_day); his day off (the evening before it too) hands him to the plain plan (home).
# - He cooks in the hour before breakfast and the hour before the shift ends: the camp's raw meat, fish and roots (cooking.json cooks_into) roasted
#   at the first fire, camp_cook.roast_s game seconds a piece, up to roast_most a time, back onto the camp's food piles as roast food (eaten by
#   kcal at the camp meal, TownFrontCamp.camp_eat). A roast starts fresh (R-FOOD-COOKED-FRESH).
# - Between the meals he keeps the camp supplied: under order_days of the crew's rations on the piles, he walks a fetch run (carry_kg) to the
#   yard's food that cooks (raw meat, fish, roots), else the larder food pile with the most kcal (TownFrontCamp._food_source), and piles it by the first fire.
#   The crew's own fetch (TownFrontCamp._order_food) still runs; his comes first. No food anywhere: he looks again the next day.
# Shortcuts: the fire is taken as lit (no fuel); no Campfire pot stew yet; the camp food stays in piles (no supply crate); road camps only
# (no mine camp yet); the day's meal charge (TownFrontCamp.camp_eat) takes the pile with the most kcal, raw food too, before a roast; a hot
# meal's warmth and the shared meal (social need) are not counted.
# - F7b (plan 3.10): a player at the camp buys a bowl from the cook ("A bowl, please.", add_choices; the talk effect {"temple": "camp_bowl"}
#   goes to TownTemple.talk, then bowl()): the cooked food (a cooks_into result) with the most kcal on the camp piles, eaten on
#   the spot, at R (W x trades.markup, the town's player price) into the town funds; only from food over 1 day of the crew's rations (the crew eats first); not when he is full.
#   shortcut: the bowl's warmth (dishes.json hot) is not given.
# Numbers: town.json camp_cook, thread picks, open to Dave.

const TownFood := preload("res://src/stream/town_food.gd")
const TownFrontCamp := preload("res://src/stream/town_front_camp.gd")

static var _cooking: Dictionary = {}


static func _c(town) -> Dictionary:
	return town.cfg.get("camp_cook", {})


static func cooks_into(item: String) -> String:
	if _cooking.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/cooking.json"))
		_cooking = parsed if typeof(parsed) == TYPE_DICTIONARY else {"none": true}

	return str(_cooking.get("cooks_into", {}).get(item, ""))


# Raw items one roast takes (cooking.json cooks_need; food plan N2): 8 radishes make one Roast roots, as at a player's campfire.
static func cooks_need(item: String) -> int:
	cooks_into(item)   # reads cooking.json once
	return maxi(int(_cooking.get("cooks_need", {}).get(item, 1)), 1)


# Roasts one raw item gives (cooking.json cooks_give; food plan N2): an unweighed cod gives 3 fish steaks.
static func cooks_give(item: String) -> int:
	cooks_into(item)   # reads cooking.json once
	return maxi(int(_cooking.get("cooks_give", {}).get(item, 1)), 1)


# Kcal one raw item gives once roasted: its roast's kcal x cooks_give / cooks_need (8 radishes share one Roast roots).
static func roast_kcal(town, item: String) -> int:
	@warning_ignore("integer_division")
	return TownFood.kcal_of(town, cooks_into(item)) * cooks_give(item) / cooks_need(item)


# The workers who sleep at each road camp: {camp key: [staff ids]} (rec camp_drop with a far front, rec camp_at; cooks left out).
static func crews(town, t: Dictionary) -> Dictionary:
	var out: Dictionary = {}

	for id in t.get("staff", []):
		var rec: Dictionary = town.staff.get(str(id), {})

		if rec.has("camp_drop") and rec.has("camp_at") and str(rec.get("role", "")) != "camp_cook":
			var key: String = str(int(rec["camp_drop"]))
			out[key] = (out.get(key, []) as Array) + [str(id)]

	return out


static func _cook_of(town, t: Dictionary, key: String) -> Dictionary:
	for id in t.get("staff", []):
		var rec: Dictionary = town.staff.get(str(id), {})

		if str(rec.get("role", "")) == "camp_cook" and str(rec.get("cook_camp", "")) == key:
			return rec

	return {}


static func _needs_cook(town, t: Dictionary, key: String, crew: Array) -> bool:
	return crew.size() >= int(_c(town).get("min_crew", 6)) and _cook_of(town, t, key).is_empty() and _fire_built(t, key)


# The camp's first fire stands (its pair's build order done).
static func _fire_built(t: Dictionary, key: String) -> bool:
	var pairs: Array = t.get("road_camps", {}).get(key, {}).get("pairs", [])
	return not pairs.is_empty() and str(t.get(str(pairs[0].get("works", "")), {}).get("state", "")) == "built"


# Tom's hire look (ServerTown, beside the temple keeper's hire; each plan tick): a camp that needs a cook, and the funds for hire_days of his wage.
static func hire(town, t: Dictionary) -> void:
	if _c(town).is_empty():
		return

	var by: Dictionary = crews(town, t)
	var rows: Array = town._rows_of("camp_cook")

	for key in by:
		if not _needs_cook(town, t, str(key), by[key]) or rows.is_empty():
			continue

		if int(t.get("funds_copper", 0)) < int(_c(town).get("hire_days", 3)) * int(rows[0].get("wage_copper", 0)):
			return

		var rec: Dictionary = town._hire_role(t, "camp_cook")

		if rec.is_empty():
			return   # every cook row is taken

		rec["cook_camp"] = str(key)
		town._log(t, "Tom hired %s to cook at the road camp (%d workers sleep there)" % [str(rec.get("name", "")), (by[key] as Array).size()])
		town._dirty = true

		if "roster_changed" in town and town.roster_changed.is_valid():
			town.roster_changed.call()

		return


# His camp now: his own while it has a crew, else the next one that needs a cook. "" none.
static func _camp_for(town, t: Dictionary, rec: Dictionary) -> String:
	var by: Dictionary = crews(town, t)
	var key: String = str(rec.get("cook_camp", ""))

	if by.has(key) and _fire_built(t, key):
		return key

	for other in by:
		if _needs_cook(town, t, str(other), by[other]):
			rec["cook_camp"] = str(other)
			town._dirty = true
			return str(other)

	return ""


# His whole day (before the shift check in ServerTown.plan). {} hands him to the plain plan (his town work spot, his days off at home).
static func plan(town, t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	if _c(town).is_empty() or t.is_empty() or town.items == null:
		return {}

	var key: String = _camp_for(town, t, rec)
	var now: float = town._now()
	var hour: float = fposmod(now, 86400.0) / 3600.0
	var shift: Array = town.shift_hours(t)
	var late: bool = hour >= float(shift[1]) + float(town.cfg.get("day", {}).get("dinner_h", 4.0))
	var night: bool = late or hour < float(shift[0]) - 2.0

	if key == "" or not town._work_day(now + (86400.0 if late else 0.0), t, rec):   # his own work week (the evening: tomorrow's), not the pay
		rec.erase("camp_at")
		rec.erase("camp_drop")
		return {}

	var camp: Dictionary = t["road_camps"][key]
	var fire: Vector2 = Vector2(float(camp["pairs"][0]["fire"][0]), float(camp["pairs"][0]["fire"][1]))
	rec["camp_drop"] = int(key)
	rec["camp_at"] = [fire.x, fire.y]   # his nights at the camp (ServerTown._front_camp)
	var b: Dictionary = rec.get("cook", {})
	rec["cook"] = b
	var cooking: bool = (hour >= float(shift[0]) - 2.0 and hour < float(shift[0]) - 1.0) or (hour >= float(shift[1]) - 1.0 and hour < float(shift[1]))

	if b.has("fetch") and not b.has("until"):
		var go: Dictionary = _fetch(town, t, rec, npc, camp, key)

		if not go.is_empty():
			return go

	if b.has("until") or (cooking and not _raw(town, t, camp).is_empty()):
		return _roast(town, t, rec, npc, camp, key, fire)

	if not cooking and hour >= float(shift[0]) and hour < float(shift[1]) - 1.0 and int(b.get("no_food_day", -1)) != town._day(now) and _short(town, t, camp, key):
		b["fetch"] = {"stage": "out"}
		town._dirty = true
		var run: Dictionary = _fetch(town, t, rec, npc, camp, key)

		if not run.is_empty():
			return run

	if night:
		return town._front_camp(t, rec, npc)   # the night: his bed at the camp

	var at: Vector3 = _fire_spot(town, fire)

	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > 0.6:
		return {"goal": town._via_road(rec, npc, at), "mps": 1.3}

	return {"face": town._v3(fire), "work": false}   # by his fire: the meals are eaten here


static func _fire_spot(town, fire: Vector2) -> Vector3:
	return town._v3(fire + Vector2(float(_c(town).get("fire_m", 1.5)), 0.0))


# The camp's first raw pile that cooks (cooking.json cooks_into): [item, pile id], [] none.
static func _raw(town, t: Dictionary, camp: Dictionary) -> Array:
	for item in camp.get("food", {}):
		if cooks_into(str(item)) != "" and town.items.crew_pile_count(int(camp["food"][item]), str(t["id"])) >= cooks_need(str(item)):
			return [str(item), int(camp["food"][item])]

	return []


static func _short(town, t: Dictionary, camp: Dictionary, key: String) -> bool:
	var eaters: int = (crews(town, t).get(key, []) as Array).size() + 1
	return TownFood.piles_kcal(town, t, camp.get("food", {})) < int(_c(town).get("order_days", 2)) * eaters * TownFood.day_kcal(town)


# At the fire: roast up to roast_most batches of a raw pile (a batch = cooks_need raw items), roast_s a batch, then the
# roasts (cooks_give a batch) onto the camp's piles.
static func _roast(town, t: Dictionary, rec: Dictionary, npc: Dictionary, camp: Dictionary, key: String, fire: Vector2) -> Dictionary:
	var at: Vector3 = _fire_spot(town, fire)

	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > 0.6:
		return {"goal": town._via_road(rec, npc, at), "mps": 1.3}

	var b: Dictionary = rec["cook"]

	if not b.has("until"):
		var raw: Array = _raw(town, t, camp)

		if raw.is_empty():
			return {"face": town._v3(fire), "work": false}

		var need: int = cooks_need(str(raw[0]))
		@warning_ignore("integer_division")
		var roasts: int = mini(town.items.crew_pile_count(int(raw[1]), str(t["id"])) / need, int(_c(town).get("roast_most", 12)))
		@warning_ignore("integer_division")
		roasts = int(town.items.crew_pile_take(int(raw[1]), str(t["id"]), roasts * need)[1]) / need   # _raw: the pile holds at least one batch

		b["item"] = str(raw[0])
		b["n"] = roasts
		b["until"] = town._now() + float(_c(town).get("roast_s", 240.0)) * float(roasts)
		town._dirty = true
		return {"face": town._v3(fire), "work": true}

	if town._now() < float(b["until"]):
		return {"face": town._v3(fire), "work": true}

	var roast: String = cooks_into(str(b["item"]))
	var food: Dictionary = camp.get("food", {})
	var spot: Vector3 = TownFrontCamp.food_spot(town, t, int(key), roast)
	food[roast] = town.items.crew_pile_goods(int(food.get(roast, -1)), spot, town.items.town_item_number(roast), int(b["n"]) * cooks_give(str(b["item"])), str(t["id"]))
	camp["food"] = food
	town._log(t, "%s roasted %d %s at the road camp" % [str(rec.get("name", "the cook")), int(b["n"]) * cooks_need(str(b["item"])), str(b["item"])])
	b.erase("until")
	b.erase("item")
	b.erase("n")
	town._dirty = true
	return {"face": town._v3(fire), "work": true}


# The yard's pile of food that cooks (cooking.json cooks_into) with the most kcal: [item, pile id, "yard", spot]; else the larder source (TownFrontCamp._food_source).
static func _source(town, t: Dictionary, rec: Dictionary) -> Array:
	var y: Dictionary = t.get("yard", {})
	var best: Array = []
	var best_n: int = 0

	for kind in y.get("goods", []):
		var item: String = str(town.items.town_item_id(int(kind)))
		var pile: int = int(y.get("piles", {}).get(kind, -1))
		var count: int = town.items.crew_pile_count(pile, str(t["id"])) if pile >= 0 and cooks_into(item) != "" else 0
		var n: int = count * TownFood.kcal_of(town, item) if count >= cooks_need(item) else 0

		if n > best_n:
			best_n = n
			best = [item, pile, "yard", town.items.crew_item_pos(pile)]

	return best if not best.is_empty() else TownFrontCamp._food_source(town, t, rec)


static func _fetch(town, t: Dictionary, rec: Dictionary, npc: Dictionary, _camp: Dictionary, key: String) -> Dictionary:
	var b: Dictionary = rec["cook"]
	var f: Dictionary = b["fetch"]
	var me: Vector2 = Vector2(npc["pos"].x, npc["pos"].z)
	var reach: float = float(town.cfg.get("road_camp", {}).get("take_m", 2.0))

	if str(f.get("stage", "")) == "out":
		var src: Array = _source(town, t, rec)

		if src.is_empty():
			b.erase("fetch")
			b["no_food_day"] = town._day(town._now())   # he looks again tomorrow; today he stays by his fire
			town._log(t, "%s found no food for the road camp" % str(rec.get("name", "the cook")))
			town._dirty = true
			return {}

		if me.distance_to(Vector2((src[3] as Vector3).x, (src[3] as Vector3).z)) > reach:
			return {"goal": town._via_road(rec, npc, src[3]), "mps": 1.6}

		var kg: float = maxf(float(town.items.crew_item_kg(str(src[0]))), 0.01)
		var took: int = int(town.items.crew_pile_take(int(src[1]), str(t["id"]), maxi(floori(float(_c(town).get("carry_kg", 25.0)) / kg), 1))[1])

		if took <= 0:
			return {"work": false}

		b["fetch"] = {"stage": "back", "item": str(src[0]), "n": took}
		town._dirty = true
		return {"work": false}

	var home: Vector3 = TownFrontCamp.food_spot(town, t, int(key), str(f.get("item", "")))

	if me.distance_to(Vector2(home.x, home.z)) > reach:
		return {"goal": town._via_road(rec, npc, home), "mps": 1.6}

	var camp: Dictionary = t["road_camps"][key]
	var food: Dictionary = camp.get("food", {})
	food[str(f["item"])] = town.items.crew_pile_goods(int(food.get(str(f["item"]), -1)), home, town.items.town_item_number(str(f["item"])), int(f["n"]), str(t["id"]))
	camp["food"] = food
	b.erase("fetch")
	town._log(t, "%s brought %d %s to the road camp" % [str(rec.get("name", "the cook")), int(f["n"]), str(f["item"])])
	town._dirty = true
	return {"work": false}


# --- F7b: the player's bowl at the camp ---

const BOWL_CHOICE := "A bowl, please."


# The camp cook's talk (no role of his own in town_talk.json: the worker's tree): "A bowl, please." on his first page.
static func add_choices(role: String, tree: Dictionary) -> void:
	var node: Dictionary = tree.get("nodes", {}).get("post", {})

	if role != "camp_cook" or node.is_empty():
		return

	var choices: Array = (node.get("choices", []) as Array).duplicate()
	choices.insert(0, {"text": BOWL_CHOICE, "goto": "camp_bowl"})
	tree["nodes"]["camp_bowl"] = {"text": "Let me see.", "effects": [{"temple": "camp_bowl"}], "choices": [{"text": "Anything else?", "goto": "post"}, {"text": "Goodbye.", "goto": "bye"}]}
	node["choices"] = choices


# True for a cooked food (a cooks_into result: roast meat, fish, roots): only what the cook made is sold as a bowl.
static func is_roast(item: String) -> bool:
	cooks_into(item)   # reads cooking.json once
	return (_cooking.get("cooks_into", {}) as Dictionary).values().has(item)


# A player buys a bowl from cook rec: what the cook says.
static func bowl(town, t: Dictionary, rec: Dictionary, peer: int) -> String:
	var items = town.items
	var key: String = str(rec.get("cook_camp", ""))

	if items == null or key == "" or not t.get("road_camps", {}).has(key):
		return "I have no camp to cook for yet."

	if TownFood.full(items, peer):
		return "You are not hungry, friend. Come back at mealtime."

	var food: Dictionary = t["road_camps"][key].get("food", {})
	var best: String = ""

	for item in food:
		var k: int = TownFood.kcal_of(town, str(item))

		if k > 0 and is_roast(str(item)) and items.crew_pile_count(int(food[item]), str(t["id"])) > 0 and (best == "" or k > TownFood.kcal_of(town, best)):
			best = str(item)

	if best == "":
		return "Nothing is cooked yet. Come back at mealtime."

	var eaters: int = (crews(town, t).get(key, []) as Array).size() + 1

	if TownFood.piles_kcal(town, t, food) - TownFood.kcal_of(town, best) < eaters * TownFood.day_kcal(town):
		return "The crew eats first. I have nothing to spare today."

	var price: int = maxi(1, ceili(TownFood._w(town, best) * float(town.cfg.get("trades", {}).get("markup", 1.2))))   # R: the town's player price (TownTrades.town_price)

	if not items.take_coins(peer, price):
		return "A bowl is %d copper, friend." % price

	if int(items.crew_pile_take(int(food[best]), str(t["id"]), 1)[1]) <= 0:
		items.add_coins(peer, price, "refund")   # the pile went between the look and the take: his coin back
		return "Nothing is cooked yet. Come back at mealtime."

	TownFood.feed_peer(items, peer, TownFood.kcal_of(town, best))
	t["funds_copper"] = int(t.get("funds_copper", 0)) + price
	town._book(t, "sell", "camp bowl", 1, "a visitor", price)
	town._dirty = true
	return "Here, eat it hot by the fire. That is %d copper." % price
