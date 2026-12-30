extends RefCounted
# Town trades, stage T2a (Town_Trades_Design.md v1.21, approved by Dave 22 Dec 2026: "continue when ready"). Static functions; `town` is
# the ServerTown node (server_town.gd), `t` its town record, `rec` a staff record.
# - A beach vendor moves into the town as its tradesperson once the trade's shop stands (Dave 22 Dec 2026 05:23Z: "the Beach vendors could
#   move into town. also if we still need people when one is needed the server makes up a new npc for now"): the vendor keeps the NPC (name,
#   look, voice, talk, trainer role, shop); the town's plan moves it from then on.
# - Each tradesperson has a purse that may go below zero with no limit (Dave 22 Dec 2026 05:34Z: "for now all trades people including
#   hunters, farmers etc get an unlimited overdraft limit until we can see how the town ledgers work out"), and buys from and sells to the
#   town (Dave 05:34Z: "they can buy whatever they need from the town and sell whatever they have to the town").
# - The trades ledger (design section 9): a row a tradesperson a game day, in the admin town report and in town_ledger.csv.

const CSV := "town_ledger.csv"
const CSV_HEAD := "day,name,trade,income,costs,net,balance,barter"   # barter: only on a day he bartered (food plan F5b)


static func roles(town) -> Array:
	return town.cfg.get("trades", {}).get("roles", [])


static func is_trade(town, rec: Dictionary) -> bool:
	return roles(town).has(str(rec.get("role", "")))


# Moves the beach vendor vendor_id into town t as its `role` (row: the works row's "staff": wage_copper, outfit). The NPC stays the vendor's
# own; its staff record has "vendor". No such vendor: {} (the caller hires a new NPC instead).
static func move_vendor_to_staff(town, t: Dictionary, vendor_id: String, role: String, row: Dictionary = {}) -> Dictionary:
	if vendor_id == "" or town.staff.has(vendor_id) or town.npcs == null or not (town.npcs.npcs as Dictionary).has(vendor_id):
		return {}   # gone, or already another town's: the caller hires a new NPC

	var npc: Dictionary = town.npcs.npcs[vendor_id]
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([vendor_id, int(t.get("founded_unix", 0))])
	var weights: Dictionary = town.cfg.get("role_weights", {}).get(role, {})
	var traits: Dictionary = {}

	for trait_id in town.cfg.get("traits", []):   # kept for the later step: a happy tradesperson may buy the shop (Dave 22 Dec 2026 05:20Z)
		traits[str(trait_id)] = town._rolled(rng, int(weights.get("traits", {}).get(str(trait_id), 0)))

	var rec: Dictionary = {"id": vendor_id, "town": t["id"], "name": str(npc.get("name", vendor_id)), "role": role, "outfit": str(row.get("outfit", npc.get("outfit", ""))),
		"vendor": true, "traits": traits, "skills": {}, "wage_copper": int(row.get("wage_copper", 0)), "hired_s": town._now(), "paid_day": town._day(town._now()),
		"slot": (t["staff"] as Array).size(), "purse": 0}
	town._start_tools(rec)
	town.staff[vendor_id] = rec
	(t["staff"] as Array).append(vendor_id)
	town.npcs.make_town_npc(vendor_id, town.stand_spot(rec))
	_retire_stand_in(town, t, rec)
	town._log(t, "%s moves from the beach into the town as its %s" % [rec["name"], role])
	return rec


# The made-up NPC who worked the role before the vendor moved in (the gatherer hired at the yard, #2806) becomes a town worker: one person
# a trade, one wage for it, one handcart driver (Town_Trades_Design.md 3.3: Kesska is the gatherer).
static func _retire_stand_in(town, t: Dictionary, rec: Dictionary) -> void:
	for id in t["staff"]:
		var other: Dictionary = town.staff.get(str(id), {})

		if str(id) != str(rec["id"]) and str(other.get("role", "")) == str(rec["role"]) and not other.has("vendor") and not other.has("shop"):
			other["role"] = "worker"

			if town.npcs != null and (town.npcs.npcs as Dictionary).has(str(id)):
				town.npcs.npcs[str(id)]["role"] = "worker"

			town._log(t, "%s moves from gathering to the town's other work" % str(other.get("name", id)))
			return


# A purse change for a tradesperson beside the wage, meals and inn (a sale, a supply buy, a lease payment): what > 0 is income, < 0 a cost.
# The purse may go below zero (the overdraft).
static func purse_add(rec: Dictionary, copper: int) -> void:
	rec["purse"] = int(rec.get("purse", 0)) + copper

	if copper > 0:
		rec["day_in"] = int(rec.get("day_in", 0)) + copper


# The town's price for a good: its value W x trades.markup (TOWN_ECONOMY.md retail R = W x 1.2). At least 1.
static func town_price(town, item: String) -> int:
	return maxi(1, ceili(_value(town, item) * float(town.cfg.get("trades", {}).get("markup", 1.2))))


# W for ONE item, in copper (a fraction for goods sold by the lot).
static func _value(town, item: String) -> float:
	if town.items == null or not ("table" in town.items) or town.items.table == null:
		return 0.0

	var row: Dictionary = town.items.table.entry(item)
	return float(row.get("value", 0)) / maxf(float(row.get("sell_lot", 1)), 1.0)   # items.json value is the price of one sell_lot (wheat 1 for 1000)


# What the town pays for one item it buys (town_sell): a larder food by its kcal, food.copper_per_1000kcal (21-day run 98ef17af: crops
# are 3 copper each at W, a carrot's 30 kcal 100 copper the 1,000, a staff day of carrots 240 copper against a 20 copper wage; two
# harvests took the funds from 2,788 to 732). Any other good: W. Stalls, traders and players keep W (coordinator pick A, 30 Dec 2026).
static func buy_value(town, item: String) -> float:
	var per: float = float(town.cfg.get("food", {}).get("copper_per_1000kcal", 0.0))
	return float(preload("res://src/stream/town_food.gd").kcal_of(town, item)) * per / 1000.0 if by_kcal(town, item) else _value(town, item)


# A larder food with kcal, while food.copper_per_1000kcal is set: the town pays it by kcal, under the day's food cap (food_room).
static func by_kcal(town, item: String) -> bool:
	return float(town.cfg.get("food", {}).get("copper_per_1000kcal", 0.0)) > 0.0 and (town._larder_foods() as Array).has(item) and preload("res://src/stream/town_food.gd").kcal_of(town, item) > 0


# Copper the town may still pay today at the full price for larder food: food.buy_wage_days of a day's wages, less what it paid
# for food today (t.food_buy {day, spent}; the surplus share counts too). Over it a sale pays the surplus share (21-day run 98ef17af:
# the summer reserve gap and the winter keep asked more than the funds held; coordinator pick 30 Dec 17:33Z).
static func food_room(town, t: Dictionary) -> float:
	var today: int = town._day(town._now())

	if int(t.get("food_buy", {}).get("day", -1)) != today:
		t["food_buy"] = {"day": today, "spent": 0}

	return maxf(float(town._wages_a_day(t)) * float(town.cfg.get("food", {}).get("buy_wage_days", 1.0)) - float(t["food_buy"]["spent"]), 0.0)


# How many of n of `item` the town needs at the full price (TownMoney.wants): a larder food only to its keep and the larder's need in
# portions; a good with a keep (leather) to that keep; any other good all of it. The town still takes the rest (the farmer sells
# whatever he has to the town), at trades.surplus_share of the buy price (buy_value). Lane A da20ac34 day 8: the farmer sold 420 turnips for 1,265 copper while the
# larder held far more than the staff ate, and the funds fell from 1,971 to 692 (town thread pick, open to Dave).
static func town_wants(town, t: Dictionary, item: String, n: int) -> int:
	return preload("res://src/stream/town_money.gd").wants(town, t, item, n)   # F2/F3 (MONEY_MODEL.md s7): a food to the larder's need and keep; leather to its keep


# rec sells n of item to the town at its buy price (buy_value; a larder food by kcal, else W): the goods onto the yard's piles, the copper from the funds to rec's purse (the town pays only what it has
# above one day's wages, so a big sale never leaves the next wage pay unpaid). A food sale pays at least 1 copper while the funds allow (review: 1 carrot is 0.36 by kcal). The goods are handed over in person by the caller (at the warehouse). Returns the copper paid.
static func town_sell(town, t: Dictionary, rec: Dictionary, item: String, n: int, share: float = 1.0) -> int:   # share: of the buy price (a surplus, town_wants)
	if n <= 0 or not t.has("yard"):
		return 0

	var full: int = town_wants(town, t, item, n) if share >= 1.0 else n   # the caller's share (the farmer's surplus) as given; else the full buy price only for the need (F3)
	var bv: float = buy_value(town, item)
	var food: bool = by_kcal(town, item)

	if food and share >= 1.0:
		full = mini(full, floori(food_room(town, t) / bv))   # over the day's food cap: the surplus share

	town._yard_goods(t, str(town.items.town_item_number(item)), n)
	var pay: int = mini(maxi(floori(bv * (float(full) * share + float(n - full) * float(town.cfg.get("trades", {}).get("surplus_share", 0.25)))), 1 if food else 0), maxi(int(t.get("funds_copper", 0)) - town.growth.spend_floor(t, 1), 0))   # never the next day's wage coin

	if food:
		food_room(town, t)   # rolls the day
		t["food_buy"]["spent"] = int(t["food_buy"]["spent"]) + pay
	t["funds_copper"] = int(t.get("funds_copper", 0)) - pay
	town._book(t, "buy", item, n, str(rec.get("name", rec.get("id", ""))), -pay)   # Tom's ledger: the town buys a tradesperson's goods (#3070)
	purse_add(rec, pay)
	return pay


# rec buys up to n of item from the town's stock at the town price, on the overdraft if need be (never refused for money). Returns how many.
static func town_buy(town, t: Dictionary, rec: Dictionary, item: String, n: int) -> int:
	var got: int = town._yard_take(t, item, n)
	var cost: int = ceili(_value(town, item) * float(got) * float(town.cfg.get("trades", {}).get("markup", 1.2))) if got > 0 else 0   # on the total: seeds sold by the thousand
	t["funds_copper"] = int(t.get("funds_copper", 0)) + cost
	town._book(t, "sale", item, got, str(rec.get("name", rec.get("id", ""))), cost)   # Tom's ledger: town stock sold to a tradesperson (#3070)
	purse_add(rec, -cost)
	return got


# The day's ledger row for every tradesperson in t (at the wage pay, for the day worked): Day, Name, Trade, Income (the wage and purse_add
# income), Costs (meals, the inn, supplies), Net (the purse change), Balance (the purse; below zero = the overdraft). The farmer's lease
# columns come from rec "ledger_extra". Kept trades.ledger_days days in t, every row also appended to town_ledger.csv.
static func ledger_day(town, t: Dictionary, day: int) -> void:
	var book: Array = t.get("trades_ledger", [])
	var lines: Array = []

	for id in t["staff"]:
		var rec: Dictionary = town.staff.get(str(id), {})

		if not is_trade(town, rec):
			continue

		var purse: int = int(rec.get("purse", 0))
		var income: int = int(rec.get("day_in", 0)) + (int(rec.get("last_wage", 0)) if int(rec.get("paid_day", -1)) == day + 1 else 0)
		var net: int = purse - int(rec.get("ledger_purse", 0))
		var row: Array = [day, str(rec.get("name", id)), str(rec["role"]), income, income - net, net, purse]

		if rec.has("ledger_extra"):
			row.append(rec["ledger_extra"].duplicate())

		book.append(row)
		var line: String = ",".join(row.slice(0, 7).map(func(v): return str(v).replace(",", " ")))
		var bt: Array = rec.get("ledger_extra", {}).get("barter", [])

		if bt.size() >= 4 and int(bt[0]) == day:   # the day's barter (TownHomeFood.barter): got / gave / coin
			line += "," + ("got %s / gave %s / coin %d" % [bt[1], bt[2], int(bt[3])]).replace(",", ";")

		lines.append(line)
		rec["day_in"] = 0
		rec["ledger_purse"] = purse

	preload("res://src/stream/town_goodwill.gd").day(town, t)   # the day's goodwill coin to the temple alms; the pantry's old lots (food plan F6a)
	preload("res://src/stream/town_hard_times.gd").day(town, t)   # the food level: the reserve and the soup line in hard times (food plan F8a)
	var keep: int = int(town.cfg.get("trades", {}).get("ledger_days", 7))
	t["trades_ledger"] = book.filter(func(r): return int(r[0]) > day - keep)
	_csv(town, lines)


# shortcut: the csv grows a row a tradesperson a day with no monthly roll-up yet (design s9 thread pick); add it if the file gets big.
static func _csv(town, lines: Array) -> void:
	if lines.is_empty() or str(town.store_dir) == "":
		return

	var path: String = str(town.store_dir) + "/" + CSV
	var new_file: bool = not FileAccess.file_exists(path)
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE if new_file else FileAccess.READ_WRITE)

	if f == null:
		return

	f.seek_end()

	if new_file:
		f.store_line(CSV_HEAD)

	for line in lines:
		f.store_line(str(line))

	f.close()


# The admin town report's part: each tradesperson's last trades.ledger_days days, totals (Dave can see whether each trade makes money).
static func said(town, t: Dictionary) -> String:
	var sums: Dictionary = {}

	for row in t.get("trades_ledger", []):
		var s: Array = sums.get(str(row[1]), [str(row[2]), 0, 0, 0, 0, {}])
		sums[str(row[1])] = [s[0], int(s[1]) + int(row[3]), int(s[2]) + int(row[4]), int(s[3]) + int(row[5]), int(row[6]), row[7] if row.size() > 7 else {}]   # the newest row's ledger_extra

	if sums.is_empty():
		return ""

	var out: Array = []

	for n in sums:
		var ex: Dictionary = sums[n][5]
		var lease: String = ", lease paid %d of %d" % [int(ex.get("lease_paid", 0)), int(ex.get("lease_price", 0))] if ex.has("lease_price") else ""   # the farmer's lease (T3b)
		var bt: Array = ex.get("barter", [])
		var barter: String = ", last barter day %d: got %s, gave %s, coin %d" % [int(bt[0]), bt[1], bt[2], int(bt[3])] if bt.size() >= 4 else ""   # food plan F5b
		out.append("%s (%s): income %d, costs %d, net %d, balance %d%s%s" % [n, sums[n][0], sums[n][1], sums[n][2], sums[n][3], sums[n][4], lease, barter])

	return "\nTrades ledger, last %d days (Name (trade): income, costs, net, balance):\n%s" % [int(town.cfg.get("trades", {}).get("ledger_days", 7)), "\n".join(out)]


# --- The baker (Town_Trades_Design.md 3.2, 8 "Baker", T2b): Marga moves in at the baker's shop (works.baker_shop.staff); Pax lays her quern,
# food preparation table, clay hearth and oven at the shop (works rows with "station": "near": "baker_shop"); her one order "bake" makes, a
# step at a time, the first of trades.bake whose station stands and whose product the town holds under bake_keep, from the town's stock
# (water free: the well). What she lacks of trades.bake_buy (flour) goes on the order's "needs" for Tom (_buy_for_builds). The bread
# goes on the yard's piles: the larder (forage.foods), so the staff's meals come from it. Thread picks, open to Dave.

static var _recipe_rows: Dictionary = {}


static func recipe(id: String) -> Dictionary:
	if _recipe_rows.is_empty() and FileAccess.file_exists("res://data/items/recipes.json"):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/recipes.json"))
		_recipe_rows = parsed.get("recipes", {}) if parsed is Dictionary else {}

	return _recipe_rows.get(id, {})


# A trade station of this kind (structures.json station, e.g. "quern") stands in town t: a works row with that "station", built.
static func station_up(town, t: Dictionary, station: String) -> bool:
	for w in town._trade_stations():
		if str(town.cfg["works"][w]["station"]) == station and (t.get("works", []) as Array).has(w):
			return true

	return false


# Fuel for one fire bake (review #2828): the baker's fire left from its last log (t.bake_fuel batches), else the log she carried in
# (job.hold "log", trades.bake_log_batches batches), else one spare camp stick (one batch). False: no fuel, nothing taken.
static func _bake_fuel_take(town, t: Dictionary, job: Dictionary) -> bool:
	if int(t.get("bake_fuel", 0)) > 0:
		t["bake_fuel"] = int(t["bake_fuel"]) - 1
		return true

	var hold: Dictionary = job.get("hold", {})

	if int(hold.get("log", 0)) > 0:
		hold["log"] = int(hold["log"]) - 1
		t["bake_fuel"] = int(town.cfg.get("trades", {}).get("bake_log_batches", 4)) - 1
		return true

	return town._camp_has(t, "stick") > town._sticks_kept(t) and town._camp_take(t, "stick", 1) > 0


# NPC same rules (Dave 23 Dec 2026: no goods out of the air): the baker works only from what she holds (job "hold"). Her inputs, and a yard
# log for a cold hearth or oven, are fetched in person (job "smith_fetch", the smith's carry: server_town _smith_go, _smith_arrive); what she
# makes she carries to its goods pile on the yard. shortcut: a spare camp stick for the fire is still taken from the camp from afar;
# inputs she fetched for a bake no longer wanted stay in her hands until a bake uses them.
static func bake_step(town, t: Dictionary, job: Dictionary) -> bool:
	if job.has("go"):   # at the spot she walked to
		town._smith_arrive(t, job)
		return false

	var tc: Dictionary = town.cfg.get("trades", {})
	var free: Array = tc.get("free", ["water"])
	var wanted: Array = []
	var hold: Dictionary = job.get("hold", {})

	for rid in tc.get("bake", []):
		var r: Dictionary = recipe(str(rid))

		if r.is_empty() or not station_up(town, t, str(r.get("station", ""))):
			continue

		var item: String = str(r["gives"][0])

		if town._yard_count(t, item) >= int(tc.get("bake_keep", 40)):
			continue   # enough of it on the larder piles

		var short: bool = false
		var away: Dictionary = {}

		for need in r["needs"]:
			var nid: String = str(need[0])

			if free.has(nid):
				continue

			var held: int = int(hold.get(nid, 0))

			if held + int(job.get("stock", {}).get(nid, 0)) + town._yard_count(t, nid) < int(need[1]):
				short = true

				if (tc.get("bake_buy", []) as Array).has(nid) and not wanted.any(func(w): return str(w[0]) == nid):
					wanted.append([nid, int(need[1])])   # Tom buys only bake_buy (flour, when no seeds are left); the rest she makes, or waits for the gatherer and the butcher
			elif held < int(need[1]):
				away[nid] = int(need[1]) - held

		if short:
			continue

		var fire: bool = (tc.get("bake_fires", ["clay_hearth", "oven"]) as Array).has(str(r.get("station", "")))
		var log_in: bool = int(t.get("bake_fuel", 0)) > 0 or int(hold.get("log", 0)) > 0

		if fire and not log_in:
			if not town._smith_spot(t, job, "log").is_empty():
				away["log"] = 1   # a yard log for the fire, carried in
			elif not (town._camp_has(t, "stick") > town._sticks_kept(t)):
				continue   # no yard log, no spare stick: no fire bake (design 8: "All: the fires burn yard logs")

		if not away.is_empty():
			job["smith_fetch"] = away
			job.erase("needs")
			town._smith_go(t, job)
			return false

		if fire and not _bake_fuel_take(town, t, job):
			continue

		for need in r["needs"]:
			if not free.has(str(need[0])):
				hold[str(need[0])] = int(hold.get(str(need[0]), 0)) - int(need[1])

		job["hold"] = hold
		town._smith_out(job, item, int(r["gives"][1]))
		t["baked"] = int(t.get("baked", 0)) + int(r["gives"][1])
		job.erase("needs")
		town._smith_go(t, job)   # to the yard with it
		return false

	job["needs"] = wanted
	return false


# --- The shop shelves (Town_Trades_Design.md 3.3: "After the move the vendor's shop is a town shop: its shelf holds what the trade makes, with
# no refill from nothing"). At each wage pay (and on the first tick after a start), for every vendor who moved into t: no shelf row restocks
# from nothing (ServerTrade set_refill, T5; NPC same rules item 9, coordinator 24 Dec 2026). The vendor fills her shelf in person from the
# yard, or buys what the town lacks from an outside seller (town_restock.gd). No ServerTrade with set_refill (before #2816): the shelves stay
# as they were. Shortcut: a player's coin for a shelf sale stays in the shop's purse (the vendor purse rules), not the town funds; revisit
# with the shop-ownership step.
# The vendor `id`'s shelves restock from nothing again (the admin reset sends her back to the beach).
static func shelves_refill_on(town, id: String) -> void:
	var trade = town.trade

	if trade == null or not trade.has_method("set_refill") or not ("_shops" in trade) or not trade.has_shop(id):
		return

	for item in trade._shops[id].get("stock", []):
		trade.set_refill(id, str(item), true)


static func stock_shelves(town, t: Dictionary) -> void:
	var trade = town.trade

	if trade == null or not trade.has_method("set_refill") or not ("_shops" in trade):
		return

	for id in t["staff"]:
		var rec: Dictionary = town.staff.get(str(id), {})

		if not rec.has("vendor") or not trade.has_shop(str(id)):
			continue

		for item in trade._shops[str(id)].get("stock", []):
			trade.set_refill(str(id), str(item), false)   # real goods only: what she carries in from the yard or buys outside (town_restock.gd)
