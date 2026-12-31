extends RefCounted
# The town's food reserve (food plan slice F3, /mnt/project-files/design/FOOD_SYSTEM_PLAN.md 3.4; Dave approved the plan 29 Dec 2026; Dave
# 29 Dec 19:49Z: "the granary can stay as crates in the warehouse ... unless it becomes over full and then we can expand to another warehouse").
# - Where: warehouse crates marked for the reserve (t.reserve.crates, one food a crate), reserve.crates of them and one more a growth stage.
#   They are not the larder's crates (t.crates): the larder does not eat them and the Store Master does not sell them.
# - Foods: reserve.foods (the plan's stores: dried, smoked, salted, pickled, cheese, jam, keeping roots) with kcal that keep min_days game
#   days or more (spoilage.json shelf x gentle_mult; a food with no shelf never spoils). They are larder foods too (ServerTown._larder_foods),
#   so a rotated lot is eaten.
# - Target: the staff x a staff day of kcal (TownFood.day_kcal) x reserve.days.
# - Filling: the keeper, in his hourly sort, moves reserve foods from the yard into the reserve crates, only out of the larder's kcal over its
#   keep (TownFood.surplus_kcal), up to the target. In buy_seasons the town also buys the reserve's gap at the full buy price (by kcal, under the day's food cap; TownMoney.wants), less the
#   larder's surplus already waiting, and only a food with a crate for it. An empty crate with no lot is freed for another food.
# - Rotation: first in, first out by lot (t.reserve.lots[item] = [[seconds in, n], ...]). A lot past half its shelf life goes back to the
#   larder (the yard's goods pile) and is eaten there; that food is not filled again for back_days. Nothing rots in the reserve.
#   Winter savings W4 (plan 3.6, proper storage): with the item server's crew_store_take_old, half life is the crate's real age (its stacks'
#   freshness: the warehouse crate's place_mult 0.6 times the season), so against the clock rule the stores last about 1.7 times as long in
#   spring and autumn, 1.1 times in summer and 3.3 times in winter. The lots then keep only the record's order: a take (release, by hand)
#   leaves the crate from its last slots, and the record is cut oldest first by the units that left. Without it (a test's fake), the clock rule.
# - Over full: no free crate for a food the reserve wants. The town logs it once (t.reserve.full); the second warehouse is a later slice.
# - The notice: "Reserve n% full." and, in buy_seasons, what the reserve wants. The town buys it from its traders (TownMoney.wants);
#   a player's sale at M (plan 3.4) waits for Tom's "I brought food." (plan 3.3).
# Shortcuts: eaters = the staff (households cook at home from F5). Hard times (F8a, TownHardTimes) release it to the larder (release()).
# The lots are the town's own record; the crate keeps the items' real age. Givers on the notice wait for goodwill (F6). Thread picks.

const TownFood := preload("res://src/stream/town_food.gd")

static var _spoil: Dictionary = {}   # spoilage.json, read once when the item table gives none (a test's fake)


static func _c(town) -> Dictionary:
	return town.cfg.get("reserve", {})


static func _spoilage(town) -> Dictionary:
	if town.items != null and "table" in town.items and town.items.table != null and town.items.table.has_method("spoilage"):
		return town.items.table.spoilage()

	if _spoil.is_empty() and FileAccess.file_exists("res://data/items/spoilage.json"):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/spoilage.json"))
		_spoil = parsed if typeof(parsed) == TYPE_DICTIONARY else {"none": true}

	return _spoil


# The game hours item keeps in a pack (shelf x gentle_mult); -1 when it never spoils.
static func shelf_h(town, item: String) -> float:
	var sp: Dictionary = _spoilage(town)
	var by_id: Dictionary = sp.get("by_id", {})
	var base: float = -1.0

	if by_id.has(item):
		base = float(by_id[item])
	else:
		for suffix in sp.get("by_suffix", {}):
			if item.ends_with(str(suffix)):
				base = float(sp["by_suffix"][suffix])
				break

	return -1.0 if base <= 0.0 else base * float(sp.get("gentle_mult", 1.0))


static func is_food(town, item: String) -> bool:
	if TownFood.kcal_of(town, item) <= 0:
		return false

	var h: float = shelf_h(town, item)
	return h < 0.0 or h >= float(_c(town).get("min_days", 60)) * 24.0


static func foods(town) -> Array:
	return (_c(town).get("foods", []) as Array).filter(func(f): return is_food(town, str(f)))


static func target_kcal(town, t: Dictionary) -> int:
	return (t.get("staff", []) as Array).size() * TownFood.day_kcal(town) * int(_c(town).get("days", 30))


static func _book(t: Dictionary) -> Dictionary:
	if not t.has("reserve"):
		t["reserve"] = {"crates": {}, "lots": {}}

	return t["reserve"]


static func kcal(town, t: Dictionary) -> int:
	var n: int = 0
	var crates: Dictionary = t.get("reserve", {}).get("crates", {})

	for item in crates:
		n += maxi(town.items.crew_store_count(int(crates[item]), str(item)), 0) * TownFood.kcal_of(town, str(item))

	return n


static func most_crates(town, t: Dictionary) -> int:
	return int(_c(town).get("crates", 4)) + int(t.get("stage", 0))


# The reserve crate for item, a free warehouse crate when `make` (not a larder crate, not past most_crates); -1 none.
static func crate_of(town, t: Dictionary, item: String, make: bool) -> int:
	var book: Dictionary = _book(t)
	var crates: Dictionary = book["crates"]

	if crates.has(item):
		return int(crates[item])

	if not make or crates.size() >= most_crates(town, t):
		return -1

	var used: Array = ((t.get("crates", {}) as Dictionary).values() + crates.values()).map(func(v): return int(v))   # saved ids load as floats

	for id in town._crate_ids(t, int(town.cfg.get("works", {}).get("warehouse", {}).get("crate_bp", 234))):
		if not used.has(int(id)) and town.items.crew_store_count(int(id), item) >= 0:
			crates[item] = int(id)
			book.erase("full")   # a crate again: the next over-full is logged again
			return int(id)

	return -1


# The reserve crate ids (ServerTown._crate_of passes over them).
static func ids(t: Dictionary) -> Array:
	return (t.get("reserve", {}).get("crates", {}) as Dictionary).values()


# The keeper's hourly part (ServerTown._keep_warehouse): rotation, then filling. left: the units he may still move. Returns the units moved.
static func keep(town, t: Dictionary, left: int, moved: Array) -> int:
	if bool(_c(town).get("off", false)) or not (t.get("works", []) as Array).has("warehouse"):
		return 0

	var back: Array = []
	var used: int = rotate(town, t, moved, back)
	var held: Dictionary = _book(t).get("back", {})   # item -> when a lot last rotated out: held back_days, so the larder eats it

	for item in held.keys():
		if town._now() - float(held[item]) >= float(_c(town).get("back_days", 3)) * 86400.0:
			held.erase(item)
		elif not back.has(str(item)):
			back.append(str(item))
	var gap: int = target_kcal(town, t) - kcal(town, t)
	var spare: int = TownFood.surplus_kcal(town, t)

	if spare < 0:
		spare = gap   # no larder keep (no forage block): the reserve takes up to its gap

	for item in foods(town):
		var k: int = TownFood.kcal_of(town, str(item))
		var n: int = mini(mini(left - used, town._yard_count(t, str(item))), floori(float(mini(gap, spare)) / float(k)))

		if n <= 0 or back.has(str(item)):
			continue   # a lot rotated out is not put back for back_days

		var crate: int = crate_of(town, t, str(item), true)

		if crate < 0:
			_full(town, t, str(item))
			continue

		var got: int = town._yard_take(t, str(item), n)
		var put: int = town.items.crew_store_add(crate, str(item), got) if got > 0 else 0

		if got > put:
			town._yard_goods(t, str(town.items.table.number_of(str(item))), got - put)   # the crate is full: back on the pile
			_full(town, t, str(item))

		if put > 0:
			var lots: Dictionary = _book(t)["lots"]
			lots[str(item)] = (lots.get(str(item), []) as Array) + [[town._now(), put]]
			used += put
			gap -= put * k
			spare -= put * k
			moved.append("%d %s to the reserve" % [put, str(item)])
			town._dirty = true

	return used


# Lots past half their shelf life go back to the larder, the oldest first. Returns the units moved.
static func rotate(town, t: Dictionary, moved: Array, back: Array = []) -> int:
	var book: Dictionary = _book(t)
	var lots: Dictionary = book["lots"]
	var n: int = 0
	var real: bool = town.items.has_method("crew_store_take_old")   # W4: the crate's real age

	for item in lots.keys():
		var h: float = shelf_h(town, str(item))
		var rows: Array = lots[item]
		var crate: int = crate_of(town, t, str(item), false)

		if real:
			var old: int = town.items.crew_store_take_old(crate, str(item), 0.5) if h > 0.0 and crate >= 0 else 0
			_back(town, t, book, str(item), old, moved, back)
			n += old
			var left: int = maxi(town.items.crew_store_count(crate, str(item)), 0) if crate >= 0 else 0
			var kept: int = 0

			for row in rows:
				kept += int(row[1])

			while kept > left and not rows.is_empty():   # the units taken (the oldest lots first) or gone by hand leave the record
				var cut: int = mini(int(rows[0][1]), kept - left)
				rows[0][1] = int(rows[0][1]) - cut
				kept -= cut

				if int(rows[0][1]) <= 0:
					rows.pop_front()
		else:
			while h > 0.0 and not rows.is_empty() and town._now() - float(rows[0][0]) >= h * 1800.0:   # half the shelf, in seconds
				var got: int = town.items.crew_store_take(crate, str(item), int(rows[0][1])) if crate >= 0 else 0
				_back(town, t, book, str(item), got, moved, back)
				n += got
				rows.pop_front()   # a lot the crate no longer holds (taken by hand) is dropped from the record

		if rows.is_empty():
			lots.erase(item)

	var crates: Dictionary = book["crates"]

	for item in crates.keys():
		if not lots.has(item) and town.items.crew_store_count(int(crates[item]), str(item)) <= 0:
			crates.erase(item)   # empty: free for another food

	if n > 0:
		town._dirty = true

	return n


# got units of item from the reserve onto the larder's pile, logged, and held back back_days.
static func _back(town, t: Dictionary, book: Dictionary, item: String, got: int, moved: Array, back: Array) -> void:
	if got <= 0:
		return

	town._yard_goods(t, str(town.items.table.number_of(item)), got)
	moved.append("%d %s from the reserve to the larder" % [got, item])
	back.append(item)
	var hb: Dictionary = book.get("back", {})
	hb[item] = town._now()
	book["back"] = hb


# Hard times (food plan F8a, TownHardTimes): up to want_kcal of reserve food to the larder (the yard's goods pile), the oldest lot first. Returns
# the kcal moved.
static func release(town, t: Dictionary, want_kcal: int) -> int:
	var book: Dictionary = _book(t)
	var lots: Dictionary = book["lots"]
	var hb: Dictionary = book.get("back", {})
	var rows: Array = []

	for item in lots:
		for lot in lots[item]:
			rows.append([float(lot[0]), str(item), lot])

	rows.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var moved: int = 0

	for row in rows:
		if moved >= want_kcal:
			break

		var item: String = str(row[1])
		var k: int = maxi(TownFood.kcal_of(town, item), 1)
		var crate: int = crate_of(town, t, item, false)
		var want: int = mini(int(row[2][1]), ceili(float(want_kcal - moved) / float(k)))
		var got: int = town.items.crew_store_take(crate, item, want) if crate >= 0 and want > 0 else 0

		if got > 0:
			town._yard_goods(t, str(town.items.table.number_of(item)), got)
			row[2][1] = int(row[2][1]) - got
			moved += got * k
			hb[item] = town._now()   # held back_days, as a rotated lot: keep() does not fill it again from the larder at once

	for item in lots.keys():
		lots[item] = (lots[item] as Array).filter(func(x): return int(x[1]) > 0)

		if (lots[item] as Array).is_empty():
			lots.erase(item)

	if moved > 0:
		book["back"] = hb
		town._dirty = true

	return moved


static func _full(town, t: Dictionary, item: String) -> void:
	var book: Dictionary = _book(t)

	if not bool(book.get("full", false)):
		book["full"] = true
		town._log(t, "The reserve has no free crate for %s: the town needs another warehouse" % item)


# The reserve's gap in items of item, for the town's buy (TownMoney.wants): only a reserve food, in buy_seasons, with a warehouse.
static func buy_gap(town, t: Dictionary, item: String) -> int:
	if bool(_c(town).get("off", false)) or not (t.get("works", []) as Array).has("warehouse") or not is_food(town, item) or not (_c(town).get("buy_seasons", ["summer", "autumn"]) as Array).has(_season(town, t)):
		return 0

	var book: Dictionary = _book(t)

	if not (book["crates"] as Dictionary).has(item) and (book["crates"] as Dictionary).size() >= most_crates(town, t):
		return 0   # no crate for it

	var gap: int = target_kcal(town, t) - kcal(town, t) - maxi(TownFood.surplus_kcal(town, t), 0)   # the larder's surplus fills it first
	return maxi(ceili(float(gap) / float(TownFood.kcal_of(town, item))), 0)


static func _season(town, t: Dictionary) -> String:
	if town.items == null or not town.items.has_method("_season_of"):
		return ""

	return str(town.items._season_of(Vector3(float(t.get("x", 0.0)), 0.0, float(t.get("z", 0.0)))))


# The notice lines (TownNotice.lines): "The larder holds 6.2 days of food (running low).", "Reserve 40% full." and, in buy_seasons, what the town
# buys. No reserve lines before the warehouse.
const LEVEL_SAID := {"green": "plenty", "yellow": "running low", "red": "short", "black": "none left"}   # TownHardTimes levels, as a player reads them

static func lines(town, t: Dictionary) -> Array:
	var short: Array = ["Food is short."] if bool(t.get("food_short", false)) else []   # hard times (food plan F8a): red or black today

	var lvl: String = str(t.get("food_level", "green"))

	if t.has("food_days"):   # food plan 3.15: the larder's days and how it stands, from TownHardTimes.day (none before its first day)
		if short.is_empty() or lvl == "red" or lvl == "black":
			short.append("The larder holds %.1f days of food (%s)." % [float(t["food_days"]), LEVEL_SAID.get(lvl, "plenty")])
		else:   # a short day the reserve or the pantry lifted out of red: said once, not as a second, happier line
			short = ["Food is short today. With the town's help the larder holds %.1f days of food." % float(t["food_days"])]

	return short + _reserve_lines(town, t) + preload("res://src/stream/town_winter_save.gd").lines(town, t)   # "Ready for winter: ..." (winter savings W1)


static func _reserve_lines(town, t: Dictionary) -> Array:
	var target: int = target_kcal(town, t)

	if bool(_c(town).get("off", false)) or not (t.get("works", []) as Array).has("warehouse") or target <= 0:
		return []

	var pct: int = mini(floori(100.0 * float(kcal(town, t)) / float(target)), 100)
	var out: Array = ["Reserve %d%% full." % pct]

	if pct < 100 and (_c(town).get("buy_seasons", ["summer", "autumn"]) as Array).has(_season(town, t)):
		var names: Array = foods(town).slice(0, int(_c(town).get("list_most", 5))).map(func(f): return str(f).replace("_", " "))
		out.append("The reserve wants: %s." % ", ".join(names))

	return out
