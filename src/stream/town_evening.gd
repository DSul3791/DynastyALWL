extends RefCounted
# The town's evening (G3 plan stage E1, /mnt/project-files/fun-stuff/G3_PLAYER_SHOPS_PLAN.md section 7). Dave 22 Dec 2026: "The vendor simply
# stays in their shop during the day and probably eats a meal after work and might go to bed or off to the inn for a Beer every evening. the
# inn should become a busy place filled with conversaton at night."; "this should follow a natural pattern. people come out for an hour or two
# at night then home to bed so they can work tomorrow."; "for now they just find empty seats at the in and sit down. in the future this will
# be controlled more by ai".
# - The evening starts at the shift's end (shift_hours, it follows the sun) and lasts at most evening.out_max_h game hours.
# - Once seated, a staff member stays day.dinner_h (the meal) plus 0, 1 or 2 more game hours, rolled each game day from sociability
#   (evening.odds; seed: id and day, so the same after a restart), then goes home to bed.
# - Each walks to the nearest free seat at the inn's tables and holds it until leaving (town.evening_seats, not saved). No free seat: home.
# - Once an evening, seated at the inn, one drink off the inn kitchen's shelf (evening.drinks, only while the row holds more than
#   evening.drink_min_share of its most, so players still find drinks), paid from the purse into the town funds at the town price.
# Static functions; `town` is the ServerTown node, `t` its town record, `rec` a staff record. Numbers are the thread's picks, open to Dave.

const TownTrades := preload("res://src/stream/town_trades.gd")
const DAY_S := 86400.0
const InnFeast := preload("res://src/stream/inn_feast.gd")   # the Midwinter Feast days: everyone stays out late (MIDWINTER_FEAST_PLAN.md 3.4)

static var _feast = null   # one InnFeast for the feast dates: its file is read once, not on each call


static func _cfg(town) -> Dictionary:
	return town.cfg.get("evening", {})


# Game hours since the shift's end, or -1 outside the evening (before the shift's end, or evening.out_max_h after it).
static func since_end(town, t: Dictionary = {}) -> float:
	var hour: float = fposmod(town._now(), DAY_S) / 3600.0
	var since: float = hour - float(town.shift_hours(t)[1])   # the town's own sun
	return since if since >= 0.0 and since < float(_cfg(town).get("out_max_h", 4.0)) else -1.0


# True while this staff member is out for the evening: in the window, paid today on a work day (the unpaid stay home, as before), and not
# yet past the end of the stay that began when they sat down.
static func out_now(town, t: Dictionary, rec: Dictionary) -> bool:
	if since_end(town, t) < 0.0:
		return false

	if town._work_day(town._now(), t) and not town.paid_today(str(rec["id"])):
		return false

	if int(rec.get("out_day", -1)) == town._day(town._now()) and rec.has("out_until"):
		return town._now() < float(rec["out_until"])

	return true


# The extra hours after the meal this game day: 0, 1 or 2 by the sociability trait (20 to 80 from _rolled). evening.odds: [[below, [p0, p1, p2]], ...].
static func extra_hours(town, rec: Dictionary, day: int) -> int:
	if _feast == null:
		_feast = InnFeast.new()

	if _feast.feast_day(day):
		return 2   # the Midwinter Feast: the inn is full; the stay still ends at the window's end (sat_down)

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([str(rec.get("id", "")), day])
	var social: int = int(rec.get("traits", {}).get("sociability", 50))
	var odds: Array = [0.25, 0.5, 0.25]

	for row in _cfg(town).get("odds", []):
		if social < int(row[0]):
			odds = row[1]
			break

	var r: float = rng.randf()   # luck-exempt: an NPC's evening, no player takes part
	var acc: float = 0.0

	for i in odds.size():
		acc += float(odds[i])

		if r < acc:
			return i

	return odds.size() - 1


# First seat of the evening: the stay is set (the meal plus the extra hours, never past the window's end) and the drink bought.
static func sat_down(town, t: Dictionary, rec: Dictionary, at_inn: bool = true) -> void:   # at_inn false: at the town fire (no inn drink)
	var since: float = since_end(town, t)
	var day: int = town._day(town._now())

	if since < 0.0 or int(rec.get("out_day", -1)) == day:
		return

	var hours: float = float(town.cfg.get("day", {}).get("dinner_h", 1.0)) + float(extra_hours(town, rec, day))
	var latest: float = town._now() + (float(_cfg(town).get("out_max_h", 4.0)) - since) * 3600.0
	rec["out_day"] = day
	rec["out_until"] = minf(town._now() + hours * 3600.0, latest)
	town._dirty = true

	if at_inn and str(t.get("inn", {}).get("state", "")) == "built":
		drink(town, t, rec)


# The innkeeper on shift now ("" when none). A keeper on leave (NPC families F2, family.on_leave) is at home: no drinks from her.
static func _keeper_now(town, t: Dictionary) -> String:
	var fam = town.get("family")
	var leave_check: bool = fam != null and fam.has_method("on_leave")

	for sid in t.get("staff", []):
		var rec: Dictionary = town.staff.get(str(sid), {})

		if str(rec.get("role", "")) == "innkeeper" and town.inn_shift_now(t, str(sid), town._now()) and not (leave_check and fam.on_leave(rec)):
			return str(sid)

	return ""


# One drink off the inn kitchen's shelf. Nothing when no keeper is on shift, no drink row is above its share, or the purse cannot pay (a
# tradesperson's purse may go below zero: Dave's overdraft). Returns the drink's item id, "" for none.
static func drink(town, t: Dictionary, rec: Dictionary) -> String:
	var keeper: String = _keeper_now(town, t)

	if keeper == "" or town.trade == null or not town.trade.has_method("shelf_take"):
		return ""

	var drinks: Array = _cfg(town).get("drinks", [])
	var share: float = float(_cfg(town).get("drink_min_share", 0.5))
	var start: int = posmod(hash([str(rec.get("id", "")), town._day(town._now())]), maxi(drinks.size(), 1))

	for k in drinks.size():
		var item: String = str(drinks[(start + k) % drinks.size()])

		if float(town.trade.stock_of(keeper, item)) <= float(town.trade.shelf_most(keeper, item)) * share:
			continue

		var price: int = TownTrades.town_price(town, item)

		if int(rec.get("purse", 0)) < price and not TownTrades.is_trade(town, rec):
			return ""

		if town.trade.shelf_take(keeper, item, 1) < 1:
			continue

		rec["purse"] = int(rec.get("purse", 0)) - price   # a cost, not income: no ledger "day_in" (TownTrades.purse_add counts income only)
		t["funds_copper"] = int(t.get("funds_copper", 0)) + price
		return item

	return ""


# --- Seats at the inn: the nearest free one (Dave: "they just find empty seats at the in and sit down") ---

# The held seat of staff `id`, or the nearest free one to `pos`, held from now: [seat, the table's middle to face], or [] (no inn, or full).
static func take_seat(town, t: Dictionary, rec: Dictionary, pos: Vector3) -> Array:
	var n: int = (town.cfg.get("inn_staff", {}).get("tables", []) as Array).size() * 4

	if n == 0 or str(t.get("inn", {}).get("state", "")) != "built":
		return []

	var held: Dictionary = town.evening_seats.get(str(t["id"]), {})
	var id: String = str(rec["id"])

	for i in held:
		if str(held[i]) == id:
			return town.seat_spot(t, int(i))

	var best: int = -1
	var best_d: float = INF

	for i in n:
		if held.has(i):
			continue

		var seat: Array = town.seat_spot(t, i)

		if seat.is_empty():
			continue

		var d: float = pos.distance_to(seat[0])

		if d < best_d:
			best_d = d
			best = i

	if best < 0:
		return []

	held[best] = id
	town.evening_seats[str(t["id"])] = held
	return town.seat_spot(t, best)


static func leave_seat(town, t: Dictionary, id: String) -> void:
	var held: Dictionary = town.evening_seats.get(str(t.get("id", "")), {})

	for i in held.keys():
		if str(held[i]) == id:
			held.erase(i)
