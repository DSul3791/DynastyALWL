extends RefCounted

# A trader's prices, the same sums on the server (server_trade.gd prices every deal) and in the shop window (dialogue_view.gd shows them), so
# the window says what the server will really charge and pay (coordinator ruling for Dave, 23 Nov 2026). Cheap goods go by the lot (items.json
# sell_lot: 60 stones pay 1 copper, Dave 1 and 19 Nov 2026), both ways: the trader sells them by the lot too, so a stack bought off his shelf
# costs its share of the lot's price, never a copper a stone. A trader's own buy rule (shops.json buy_rules: lot, lot_value) sets the lot and
# its value for what he buys. Charged prices round up and paid prices down, and what is charged is never under what is paid for the same
# goods: the cheapest a shelf charges (min_sell x supply_min, 0.8925 of value) stays above the most any reachable standing is paid (top rank,
# charisma and luck: 0.87), so nothing is bought and sold straight back at a gain. The margin is small; test_town_trade_loop guards it.


# The lot and the value of one lot for the trader buying `entry` (an items.json row) under his buy rule `rule` (shops.json buy_rules, or {}),
# the value raised by craftsmanship `value_mult`. -> [lot, value of a lot].
static func sell_terms(entry: Dictionary, rule: Dictionary, value_mult: float = 1.0) -> Array:
	var lot: int = maxi(int(entry.get("sell_lot", 1)), 1)
	var value: int = int(round(float(entry.get("value", 0)) * value_mult))

	if not rule.is_empty():
		lot = maxi(int(rule.get("lot", lot)), 1)
		value = int(rule.get("lot_value", value))

	return [lot, value]


# The Harvest Festival (G9, data/creatures/world_events.json harvest): on its game day of the year the value multiple of food (kinds) is
# harvest.mult, both what a trader pays and what he asks; 1.0 on any other day or for anything else. One sum on the server and in the window.
static var _harvest: Dictionary = {}

static func festival_mult(entry: Dictionary, game_s: float) -> float:
	if _harvest.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/creatures/world_events.json"))
		_harvest = parsed.get("harvest", {"day_of_year": -1}) if parsed is Dictionary else {"day_of_year": -1}

	if int(fposmod(game_s / 86400.0, 365.0)) != int(_harvest.get("day_of_year", -1)) or not (_harvest.get("kinds", []) as Array).has(str(entry.get("kind", ""))):   # starter-calendar: the festival is one island-wide calendar date, not a season by place (open to Dave)
		return 1.0

	return float(_harvest.get("mult", 1.0))


# The festival multiple on what a trader PAYS for `entry` (town audit 2 T3, 24 Dec 2026): festival_mult, but never so high that the pay
# multiple `get_mult` (before demand and wear) times it reaches the cheapest any shelf asks on a normal day (coins.json min_sell x stock.supply_min,
# less 0.0125, as the G12 port cap in server_trade.gd multipliers). So food bought off a shelf the day before never sells back at a gain on the
# festival day; a player at a lower standing still gets the festival's raise up to that cap. What a trader ASKS keeps festival_mult.
static var _floor_ask: float = -1.0


static func festival_get_mult(entry: Dictionary, game_s: float, get_mult: float) -> float:
	var f: float = festival_mult(entry, game_s)

	if f <= 1.0 or get_mult <= 0.0:
		return f

	if _floor_ask < 0.0:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/coins.json"))
		var tc: Dictionary = parsed.get("trade", {}) if parsed is Dictionary else {}
		_floor_ask = float(tc.get("min_sell", 1.05)) * float(tc.get("stock", {}).get("supply_min", 0.85)) - 0.0125

	return clampf(_floor_ask / get_mult, 1.0, f)


# The value multiple of `entry` in `season`: out of its own season (the row's "seasons", berries) stored fruit is worth `off_mult` times
# its value, both what the trader pays and what he asks (Dave 2 Dec 2026: "if someone has stored fruit and will sell it off season he might
# pay a little more but he will sell it for more also"; coins.json trade.off_season). 1.0 for anything without seasons.
# Winter fuel (winter life plan, 22 Dec 2026, /mnt/project-files/design/WINTER_LIFE_PLAN.md): a row's "winter_mult" (Firewood and Log:
# 1.5; not Charcoal, whose lot of 8 at value 1 cannot pay more) is its multiple in winter at the trader's place, both what he pays and what he asks.
static func season_mult(entry: Dictionary, season: String, off_mult: float) -> float:
	if season == "winter" and entry.has("winter_mult"):
		return float(entry["winter_mult"])

	var seasons: Array = entry.get("seasons", [])
	return off_mult if not seasons.is_empty() and season != "" and not seasons.has(season) else 1.0


# What one lot of `entry` on the shelf is worth at the value multiple `mult` (season_mult), rounded as sell_terms rounds. Winter fuel is
# asked at its winter price all year (never under winter_mult): bought off a shelf in summer at 1x and sold back in winter at 1.5x would
# be money for nothing (coordinator 22 Dec 2026). Wood a player cuts himself still earns the winter price.
static func shelf_value(entry: Dictionary, mult: float = 1.0) -> int:
	return int(round(float(entry.get("value", 0)) * maxf(mult, float(entry.get("winter_mult", 0.0)))))


# The lot `entry` is sold from the trader's shelf in (items.json sell_lot; 1 for anything not cheap).
static func shelf_lot(entry: Dictionary) -> int:
	return maxi(int(entry.get("sell_lot", 1)), 1)


# What the trader charges for one lot worth `value` at `mult` (his markup times the shelf's supply): rounded up, at least 1 copper.
static func lot_to_pay(value: int, mult: float) -> int:
	return maxi(int(ceil(float(value) * mult - 0.0001)), 1) if value > 0 else 0


# What `count` units cost when a lot of `lot` costs `each`: their share of the lot price, rounded up, at least 1 copper for anything priced.
static func total_to_pay(each: int, lot: int, count: int) -> int:
	if each <= 0 or count <= 0:
		return 0

	return maxi(int(ceil(float(each) * float(count) / float(maxi(lot, 1)) - 0.0001)), 1)


# What the trader pays for one lot worth `value` at `mult` (his discount times his demand) and `life` (a worn tool, old food): rounded down,
# at least 1 copper for anything with life left.
static func lot_to_get(value: int, mult: float, life: float = 1.0) -> int:
	if value <= 0 or life <= 0.0:
		return 0

	return maxi(int(floor(float(value) * mult * life + 0.0001)), 1)


# One sale of `count` units of a thing the trader pays `value` a lot for (lots of `lot`), as the server makes it and the window estimates it
# (Dave 24 Nov 2026: the sell-all line said "about 9 silver" and the purse held far less). Each lot sold lowers the next one's price by
# `drop` of the base, from `base_demand` down to `floor_d` (coins.json trade.demand); a lot's copper is paid with its last unit; and the trader
# stops once the next price would take more than `till`, his purse. -> [units bought, copper paid]: units he cannot pay for stay with the seller.
# The lots' prices are added as fractions and the deal is rounded down once; under a copper it is 1 from half a copper (audit 22 Dec 2026: rounding each lot up to
# 1 copper paid 50 copper for 50 Rivets at any demand, so demand never fell for cheap goods sold one at a time).
static func sale(value: int, lot: int, count: int, get_mult: float, base_demand: float, drop: float, floor_d: float, life: float, till: int) -> Array:
	var total: float = 0.0
	var paid_for: int = 0
	lot = maxi(lot, 1)

	if value <= 0 or life <= 0.0 or till < 1:
		return [0, 0]

	for k in count:
		var each_k: float = float(value) * get_mult * maxf(base_demand - drop * float(floori(float(k) / float(lot))), floor_d) * life   # demand falls a lot at a time

		if lot > 1:   # a sell_lot good (stone, clay: Dave's first-day wage) pays at least 1 copper a whole lot; single goods round once per deal (review of #2887)
			each_k = float(lot_to_get(value, get_mult * maxf(base_demand - drop * float(floori(float(k) / float(lot))), floor_d), life))

		if floori(total + each_k + 0.0001) > till:
			break

		if (k + 1) % lot == 0:   # the lot's copper is paid with its last unit
			total += each_k

		paid_for += 1

	var units: int = paid_for - paid_for % lot
	var copper: int = floori(total + 0.0001)

	if units > 0 and copper == 0:   # a deal worth under a copper: 1 from half a copper up, else he does not buy (one Rivet a click is no loop)
		return [units, 1] if total >= 0.5 else [0, 0]

	return [units, copper]
