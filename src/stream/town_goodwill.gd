extends RefCounted
# Goodwill (food plan F6a, /mnt/project-files/design/FOOD_SYSTEM_PLAN.md 3.9; Dave 29 Dec 2026 19:45Z: "everyone gives something in the
# way of charity to the temple when they can"):
# - Each adult NPC has a goodwill share from goodwill.share_lo to share_hi (7.5% to 12.5%), fixed by his id (share).
# - In kind (give_kind): a producer gives his share of each catch or harvest food to the temple pantry, from what is left after his own
#   winter keep (the farmer). Whole items; the part of an item carries to the next gift (rec.gw_frac). Callers: TownMarketFood.drop_catch
#   (the hunter, the fisher), TownFarmer._farm_sell.
# - Coin (day, at the trades ledger after the wage pay): every NPC who does not give in kind (the producers: _gives_kind) gives his share of
#   the day's gain of his purse plus his town account, only while the sum is above 0 (an overdraft gives nothing); the part of a copper
#   carries (rec.gw_coin). A wage of 21 with meals 16 and bed 5 leaves nothing, so nothing goes. The baker and other makers give coin
#   (a thread pick: plan 3.9 says "harvest, catch or bake" in kind, but the waged baker's bake is town stock, not his).
#   The coin goes into the temple alms (t.temple_alms), the temple's share held in the town funds: a purse gift moves coin from the purse
#   into the funds; an account gift lowers his credit (a debt of the town; account_out). The temple keeper spends them on pantry food at
#   the market (TownMarketFood.temple_plan, F6b). Shortcut: the funds do not ring-fence them (Tom's buys can use that coin).
# - The pantry (t.temple_pantry.lots [[item, n, day]], oldest first) feeds the free bowl first (take_bowl; then TownFood.take_bowl off the
#   larder at green, town_temple.gd). Each day: a lot past goodwill.rotate_share of its shelf life goes to the yard's goods (a larder food
#   is eaten by the staff; raw meat and fish are the town's stock, for the butcher and Tom's sale);
#   food over pantry_days of bowls_a_day bowls goes to the yard, oldest first (in good years goodwill feeds the town and its reserve).
# - Before the temple stands, the gifts wait as the temple's share (plan 3.9): the pantry and the alms fill, and the daily rotation still
#   moves old pantry lots to the yard. Tom's camp-fire bowl before the temple: later.
# Shortcuts: the pantry is a record at the temple (no pantry chest) and its moves to the yard are not carried (R-NPC-SAME-RULES shortcut,
# as the farm's own store). Player food gifts and the board's week line: later.
# Numbers are thread picks, open to Dave.

const TownFood := preload("res://src/stream/town_food.gd")
const TownReserve := preload("res://src/stream/town_reserve.gd")


static func _c(town) -> Dictionary:
	return town.cfg.get("goodwill", {})


# His goodwill share, fixed by his id (as his other seeded traits).
static func share(town, rec: Dictionary) -> float:
	var lo: float = float(_c(town).get("share_lo", 0.075))
	var hi: float = float(_c(town).get("share_hi", 0.125))
	return lo + (hi - lo) * float(absi(hash([str(rec.get("id", "")), "goodwill"])) % 1001) / 1000.0   # mixed as town_family._rng (a plain String hash gives near ids near shares)


# His share of n of a food from a catch or harvest: to the temple pantry. Returns how many he gave.
static func give_kind(town, t: Dictionary, rec: Dictionary, item: String, n: int) -> int:
	if n <= 0 or _c(town).is_empty() or rec.is_empty() or TownFood.kcal_of(town, item) <= 0:
		return 0

	var frac: Dictionary = rec.get("gw_frac", {})
	var due: float = float(frac.get(item, 0.0)) + float(n) * share(town, rec)
	var give: int = mini(floori(due + 0.0001), n)
	frac[item] = maxf(due - float(give), 0.0)
	rec["gw_frac"] = frac

	if give <= 0:
		return 0

	pantry_add(town, t, item, give)

	var week: Dictionary = t.get("goodwill_day", {})
	week["kcal"] = int(week.get("kcal", 0)) + give * TownFood.kcal_of(town, item)
	t["goodwill_day"] = week
	town._dirty = true
	return give


# The admin report's week of food giving (food plan 3.15; TownHardTimes.said): t.food_book {"days", "alms_in", "pantry_in", "pantry_out", "sold": {name: copper}}.
# roll_book (TownGoodwill.day) counts the pay days and starts a new book after book_days. No clock read here (the test fakes need none).
static func book(t: Dictionary, key: String, n: int, who: String = "") -> void:
	if n <= 0:
		return

	var b: Dictionary = t.get("food_book", {"days": 0})

	if key == "sold":
		var sold: Dictionary = b.get("sold", {})
		sold[who] = int(sold.get(who, 0)) + n
		b["sold"] = sold
	else:
		b[key] = int(b.get(key, 0)) + n

	t["food_book"] = b


# Once a day, before the day's gifts (TownGoodwill.day, from TownTrades.ledger_day): a day more on the book; a new book after food.book_days.
static func roll_book(town, t: Dictionary) -> void:
	var b: Dictionary = t.get("food_book", {"days": 0})
	t["food_book"] = {"days": 1} if int(b.get("days", 0)) >= int(town.cfg.get("food", {}).get("book_days", 7)) else b.merged({"days": int(b.get("days", 0)) + 1}, true)


static func pantry_add(town, t: Dictionary, item: String, n: int) -> void:
	book(t, "pantry_in", n * TownFood.kcal_of(town, item))
	var p: Dictionary = t.get("temple_pantry", {})
	var lots: Array = p.get("lots", [])
	var today: int = town._day(town._now())

	if not lots.is_empty() and str(lots[-1][0]) == item and int(lots[-1][2]) == today:
		lots[-1][1] = int(lots[-1][1]) + n
	else:
		lots.append([item, n, today])

	p["lots"] = lots
	t["temple_pantry"] = p


static func pantry_kcal(town, t: Dictionary) -> int:
	var k: int = 0

	for lot in t.get("temple_pantry", {}).get("lots", []):
		k += int(lot[1]) * TownFood.kcal_of(town, str(lot[0]))

	return k


# One free bowl (TownFood.bowl_kcal) off the pantry, oldest lots first, in whole items. False when the pantry holds less than a bowl.
static func take_bowl(town, t: Dictionary) -> bool:
	var bowl: int = TownFood.bowl_kcal(town)

	if pantry_kcal(town, t) < bowl:
		return false

	var lots: Array = t["temple_pantry"]["lots"]
	var left: int = bowl

	while left > 0 and not lots.is_empty():
		var k: int = maxi(TownFood.kcal_of(town, str(lots[0][0])), 1)
		var take: int = mini(ceili(float(left) / float(k)), int(lots[0][1]))
		lots[0][1] = int(lots[0][1]) - take
		left -= take * k
		book(t, "pantry_out", take * k)

		if int(lots[0][1]) <= 0:
			lots.pop_front()

	var week: Dictionary = t.get("goodwill_day", {})
	week["bowls"] = int(week.get("bowls", 0)) + 1
	t["goodwill_day"] = week
	town._dirty = true
	return true


# Once a day (TownTrades.ledger_day, after the wage pay): the coin gifts, then the pantry's old lots and its overflow to the yard.
static func day(town, t: Dictionary) -> void:
	roll_book(town, t)   # first: today's alms go in the new book

	if _c(town).is_empty():
		return

	var coin: int = 0

	for id in t.get("staff", []):
		coin += _give_coin(town, t, town.staff.get(str(id), {}))

	var moved: int = _rotate(town, t)
	var week: Dictionary = t.get("goodwill_day", {})

	if coin > 0 or int(week.get("kcal", 0)) > 0 or moved > 0:
		town._log(t, "goodwill: %d copper to the temple alms, %d kcal of food given%s%s" % [coin, int(week.get("kcal", 0)),
			", %d bowls served" % int(week["bowls"]) if int(week.get("bowls", 0)) > 0 else "", ", %d items from the pantry to the larder" % moved if moved > 0 else ""])

	t.erase("goodwill_day")


static func _give_coin(town, t: Dictionary, rec: Dictionary) -> int:
	if rec.is_empty():
		return 0

	var bal: int = int(rec.get("purse", 0)) + int(rec.get("account_copper", 0))

	if _gives_kind(town, rec):
		rec["gw_bal"] = bal   # a producer gives in kind (give_kind), not again in coin from the sales (plan 3.9)
		return 0

	if not rec.has("gw_bal"):
		rec["gw_bal"] = bal   # the first day: the mark only
		return 0

	var gain: int = mini(bal - int(rec["gw_bal"]), bal)
	var due: float = float(rec.get("gw_coin", 0.0)) + float(maxi(gain, 0)) * share(town, rec)
	var give: int = mini(floori(due + 0.0001), maxi(bal, 0))
	rec["gw_coin"] = maxf(due - float(give), 0.0)   # the part of a copper carries to the next day (a small gain gives too, in time)

	if give > 0:
		var from_purse: int = clampi(int(rec.get("purse", 0)), 0, give)
		rec["purse"] = int(rec.get("purse", 0)) - from_purse
		t["funds_copper"] = int(t.get("funds_copper", 0)) + from_purse   # the account part: his credit (a debt of the town) goes down instead
		rec["account_copper"] = int(rec.get("account_copper", 0)) - (give - from_purse)
		rec["account_out"] = int(rec.get("account_out", 0)) + give - from_purse   # Tom's accounts page: credited, spent, cashed out
		t["temple_alms"] = int(t.get("temple_alms", 0)) + give
		book(t, "alms_in", give)
		town._dirty = true

	rec["gw_bal"] = bal - give
	return give


# The producers who give in kind: the own-account roles (market.own_roles) and the farmer.
static func _gives_kind(town, rec: Dictionary) -> bool:
	var role: String = str(rec.get("role", ""))
	return role == "farmer" or (town.cfg.get("market", {}).get("own_roles", []) as Array).has(role)


static func _rotate(town, t: Dictionary) -> int:
	var lots: Array = t.get("temple_pantry", {}).get("lots", [])
	var today: int = town._day(town._now())
	var moved: int = 0
	var keep: Array = []

	for lot in lots:
		var shelf: float = TownReserve.shelf_h(town, str(lot[0]))

		if shelf >= 0.0 and float(today - int(lot[2])) * 24.0 >= shelf * float(_c(town).get("rotate_share", 0.5)):
			town._yard_goods(t, str(town.items.town_item_number(str(lot[0]))), int(lot[1]))
			moved += int(lot[1])
			book(t, "pantry_out", int(lot[1]) * TownFood.kcal_of(town, str(lot[0])))   # rotated to the larder: out of the pantry too
		else:
			keep.append(lot)

	var cap: int = int(_c(town).get("pantry_days", 30)) * int(_c(town).get("bowls_a_day", 4)) * TownFood.bowl_kcal(town)
	var held: int = 0

	for lot in keep:
		held += int(lot[1]) * TownFood.kcal_of(town, str(lot[0]))

	while held > cap and not keep.is_empty():   # the oldest first
		var k: int = maxi(TownFood.kcal_of(town, str(keep[0][0])), 1)
		var n: int = mini(ceili(float(held - cap) / float(k)), int(keep[0][1]))
		town._yard_goods(t, str(town.items.town_item_number(str(keep[0][0]))), n)
		keep[0][1] = int(keep[0][1]) - n
		held -= n * k
		book(t, "pantry_out", n * k)
		moved += n

		if int(keep[0][1]) <= 0:
			keep.pop_front()

	if not keep.is_empty() or t.has("temple_pantry"):
		t["temple_pantry"] = {"lots": keep}

	return moved
