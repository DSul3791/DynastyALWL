extends RefCounted
# The inn's own cache (winter savings slice W3, /mnt/project-files/design/WINTER_SAVINGS_PLAN.md 3.4; Dave 30 Dec 2026 21:46Z: "the inn needs to
# keep some of its own stores like a cache of food and firewood for resilience even though they can still buy from the town").
# - What: the kitchen's need items that keep (inn_cache.min_days or more, or never spoil) and logs for the kitchen fire. The cache is the inn's
#   own stock (t.inn.cache {item: [[seconds in, n], ...]}, t.inn.cache_logs), taken out of the town's larder and yard.
# - Size: inn_cache.days (14) x the inn's average day: what the kitchen took of each need group, and the fire batches, a day (a 7-day running
#   mean, t.inn.use). A group with no keeping member is not cached.
# - Filling: once a day, while the innkeeper is on shift, he buys the gap from the town: food only out of the larder's kcal surplus
#   (TownFood.surplus_kcal, so the staff never go short; a food with no kcal only past one day's use left in the larder), logs only from the
#   piles Tom may sell (TownHomeWood.sale_order: no hardwood while a house wants logs) and past the logs he keeps (the next builds' logs,
#   at least inn_cache.yard_logs_left). He pays R (W x trades.markup) for the lot, out of the inn purse (book money: the coin stays in the
#   town). Not in hard times red or black. A stock item that fills two need groups (mint: mint and herbs) counts once, for the first group.
# - Use: the kitchen takes a cache lot past half its shelf life first, then the larder, then the rest of the cache (first in, first out).
#   The fire takes a cache log only when the yard has no log.
# - Shown: the innkeeper's want list line "Our own stores: n days of food, m days of firewood." (food: all held over all a day's use).
# Shortcuts: the cache is data in the inn (no store room chest, no carry walk); he does not buy for the cache at the market stalls (the day's
# market buy stays for the day's lack); the shop's ready goods (cheese, trail bread) are not cached, only the kitchen's needs (thread pick,
# plan 3.4); a lot of a row no longer cooked stays until a row uses it (nothing rots in the cache, as the larder). Thread picks, open to Dave.

const TownFood := preload("res://src/stream/town_food.gd")
const TownReserve := preload("res://src/stream/town_reserve.gd")
const TownTrades := preload("res://src/stream/town_trades.gd")
const TownHardTimes := preload("res://src/stream/town_hard_times.gd")


static func _c(town) -> Dictionary:
	return town.cfg.get("inn_cache", {})


static func on(town, t: Dictionary) -> bool:
	return bool(_c(town).get("on", false)) and str(t.get("inn", {}).get("state", "")) == "built"


static func _inn(t: Dictionary) -> Dictionary:
	if not t.has("inn"):
		t["inn"] = {}

	return t["inn"]


# True when the item keeps long enough to sit in the cache: inn_cache.min_days or more, or it never spoils.
static func keeps(town, item: String) -> bool:
	var h: float = TownReserve.shelf_h(town, item)
	return h < 0.0 or h >= float(_c(town).get("min_days", 28)) * 24.0


# How many of item the cache holds.
static func count(t: Dictionary, item: String) -> int:
	var n: int = 0

	for lot in t.get("inn", {}).get("cache", {}).get(item, []):
		n += int(lot[1])

	return n


# The kitchen's use (call on each take): `n` of need group `group` today.
static func used(town, t: Dictionary, group: String, n: int) -> void:
	if not on(town, t) or n <= 0:
		return

	var use: Dictionary = _use(_inn(t))
	use["today"][group] = int(use["today"].get(group, 0)) + n


# One fire batch today (call when the inn's fire takes fuel).
static func burned(town, t: Dictionary) -> void:
	if on(town, t):
		var use: Dictionary = _use(_inn(t))
		use["today"]["_fire"] = int(use["today"].get("_fire", 0)) + 1


static func _use(inn: Dictionary) -> Dictionary:
	if not inn.has("use"):
		inn["use"] = {"day": -1, "today": {}, "mean": {}}

	return inn["use"]


# Takes up to n of item from the cache: `old` only the lots past half their shelf life, else the oldest lots first. How many it took.
static func take(town, t: Dictionary, item: String, n: int, old: bool) -> int:
	var lots: Array = t.get("inn", {}).get("cache", {}).get(item, [])

	if lots.is_empty() or n <= 0:
		return 0   # nothing cached (or the cache off): no shelf read

	var h: float = TownReserve.shelf_h(town, item)
	var got: int = 0

	while n > got and not lots.is_empty():
		if old and (h < 0.0 or town._now() - float(lots[0][0]) < h * 1800.0):   # half the shelf, in seconds
			break

		var k: int = mini(int(lots[0][1]), n - got)
		lots[0][1] = int(lots[0][1]) - k
		got += k

		if int(lots[0][1]) <= 0:
			lots.pop_front()

	if got > 0:
		town._dirty = true

	return got


# Takes one log for the kitchen fire from the cache: true when it had one.
static func take_log(town, t: Dictionary) -> bool:
	if int(t.get("inn", {}).get("cache_logs", 0)) <= 0:
		return false

	t["inn"]["cache_logs"] = int(t["inn"]["cache_logs"]) - 1
	town._dirty = true
	return true


# The day's roll and fill, once a game day (the innkeeper on shift). Returns the copper paid.
static func day(town, t: Dictionary) -> int:
	if not on(town, t):
		return 0

	var inn: Dictionary = _inn(t)
	var use: Dictionary = _use(inn)
	var today: int = town._day(town._now())

	if int(use["day"]) == today:
		return 0

	if int(use["day"]) >= 0:   # yesterday's use into the 7-day mean
		var mean: Dictionary = use["mean"]
		var keys: Array = mean.keys()

		for k in use["today"]:
			if not keys.has(k):
				keys.append(k)

		for k in keys:   # a new key starts at its first day's use (not a seventh of it)
			mean[k] = (float(mean[k]) * 6.0 + float(use["today"].get(k, 0))) / 7.0 if mean.has(k) else float(use["today"][k])

	use["day"] = today
	use["today"] = {}
	town._dirty = true

	if ["red", "black"].has(TownHardTimes.level(town, t)):
		return 0

	return _fill_food(town, t, inn) + _fill_logs(town, t, inn)


# The days the cache would feed the kitchen: [food days, firewood days] (-1: nothing used, so no figure). Food: all held over all a day's use
# of the groups that have a keeping member.
static func days_held(town, t: Dictionary) -> Array:
	var inn: Dictionary = t.get("inn", {})
	var mean: Dictionary = inn.get("use", {}).get("mean", {})
	var held: Dictionary = _held(town, t, mean)
	var have: int = 0
	var use: float = 0.0

	for group in held:
		have += int(held[group])
		use += float(mean[group])

	var fire: float = float(mean.get("_fire", 0.0))
	var log_batches: int = int(town.cfg.get("inn_staff", {}).get("kitchen", {}).get("log_batches", 4))
	return [floori(float(have) / use + 1e-6) if use > 0.0 else -1, floori(float(int(inn.get("cache_logs", 0)) * log_batches) / fire + 1e-6) if fire > 0.0 else -1]   # 1e-6: 14 days not read as 13.999


# What the cache holds for each cached need group (used, with a keeping member), in the mean's order: a stock item that fills two groups
# counts once, for the first.
static func _held(town, t: Dictionary, mean: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var claimed: Dictionary = {}

	for group in mean:
		if str(group) == "_fire" or float(mean[group]) <= 0.0 or _keepers(town, str(group)).is_empty():
			continue

		var want: int = ceili(float(_c(town).get("days", 14)) * float(mean[group]) - 1e-6)
		var have: int = 0

		for id in _keepers(town, str(group)):
			var k: int = mini(maxi(count(t, str(id)) - int(claimed.get(id, 0)), 0), want - have)
			claimed[id] = int(claimed.get(id, 0)) + k
			have += k

		out[group] = have

	return out


# The want list's line, or "" (off, or nothing used yet).
static func line(town, t: Dictionary) -> String:
	if not on(town, t):
		return ""

	var d: Array = days_held(town, t)
	var parts: Array = []

	if int(d[0]) >= 0:
		parts.append("%d days of food" % int(d[0]))

	if int(d[1]) >= 0:
		parts.append("%d days of firewood" % int(d[1]))

	return ("Our own stores: %s." % ", ".join(parts)) if not parts.is_empty() else ""


# The members of a need group that keep.
static func _keepers(town, group: String) -> Array:
	return (town.items.town_fills(group) as Array).filter(func(id): return keeps(town, str(id)))


static func _price(town, item: String, n: int) -> int:
	return maxi(1, ceili(TownTrades._value(town, item) * float(town.cfg.get("trades", {}).get("markup", 1.2)) * float(n)))


static func _fill_food(town, t: Dictionary, inn: Dictionary) -> int:
	var mean: Dictionary = inn["use"]["mean"]
	var room: int = TownFood.surplus_kcal(town, t)
	var paid: int = 0

	if not inn.has("cache"):
		inn["cache"] = {}

	for group in mean:
		var held: Dictionary = _held(town, t, mean)   # again each group: a buy for one group is not counted for the next

		if not held.has(group):
			continue

		var day_n: float = float(mean[group])
		var gap: int = ceili(float(_c(town).get("days", 14)) * day_n - 1e-6) - int(held[group])   # 1e-6: 14 x 3/7 is 6, not 7

		for id in _keepers(town, str(group)):
			if gap <= 0:
				break

			var kcal: int = TownFood.kcal_of(town, str(id))
			var n: int = mini(gap, town._yard_count(t, str(id)) - (0 if kcal > 0 else ceili(day_n)))   # a food with no kcal: one day's use stays

			if kcal > 0:
				n = mini(n, floori(float(room) / float(kcal)) if room >= 0 else 0)

			if n <= 0:
				continue

			n = town._yard_take(t, str(id), n)

			if n <= 0:
				continue

			if not inn["cache"].has(str(id)):
				inn["cache"][str(id)] = []

			inn["cache"][str(id)].append([town._now(), n])
			room -= n * kcal
			gap -= n
			var cost: int = _price(town, str(id), n)
			t["inn_purse"] = int(t.get("inn_purse", 0)) - cost
			paid += cost
			town._log(t, "The inn put %d %s by in its own stores" % [n, str(id)])

	return paid


static func _fill_logs(town, t: Dictionary, inn: Dictionary) -> int:
	var fire: float = float(inn["use"]["mean"].get("_fire", 0.0))
	var log_batches: int = maxi(int(town.cfg.get("inn_staff", {}).get("kitchen", {}).get("log_batches", 4)), 1)
	var gap: int = ceili(float(_c(town).get("days", 14)) * fire / float(log_batches) - 1e-6) - int(inn.get("cache_logs", 0))

	if gap <= 0 or not t.has("yard"):
		return 0

	var builds: int = int(town._builds_need(t, 3).get("log", 0)) if town.has_method("_builds_need") else 0
	var spare: int = -maxi(int(_c(town).get("yard_logs_left", 6)), builds)   # the next builds' logs stay, at least yard_logs_left
	var order: Array = preload("res://src/stream/town_home_wood.gd").sale_order(town, t)   # no hardwood while a house wants logs
	var y: Dictionary = t["yard"]

	for kind in order:
		spare += town.items.crew_pile_count(int(y["piles"].get(kind, -1)), str(t["id"]))

	var paid: int = 0

	for kind in order:
		if gap <= 0 or spare <= 0:
			break

		var pile: int = int(y["piles"].get(kind, -1))
		var n: int = int((town.items.crew_pile_take(pile, str(t["id"]), mini(gap, spare)) as Array)[1]) if pile >= 0 else 0

		if n <= 0:
			continue

		inn["cache_logs"] = int(inn.get("cache_logs", 0)) + n
		gap -= n
		spare -= n
		var cost: int = _price(town, town.items.town_item_id(int(kind)), n)
		t["inn_purse"] = int(t.get("inn_purse", 0)) - cost
		paid += cost
		town._log(t, "The inn put %d logs by for its kitchen fire" % n)
		town._dirty = true

	return paid
