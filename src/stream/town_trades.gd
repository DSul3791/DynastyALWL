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
const CSV_HEAD := "day,name,trade,income,costs,net,balance"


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


# rec sells n of item to the town at W: the goods onto the yard's piles, the copper from the funds to rec's purse (the town pays only what it has
# above one day's wages, so a big sale never leaves the next wage pay unpaid). The goods are handed over in person by the caller (at the warehouse). Returns the copper paid.
static func town_sell(town, t: Dictionary, rec: Dictionary, item: String, n: int) -> int:
	if n <= 0 or not t.has("yard"):
		return 0

	town._yard_goods(t, str(town.items.town_item_number(item)), n)
	var pay: int = mini(floori(_value(town, item) * float(n)), maxi(int(t.get("funds_copper", 0)) - town._wages_a_day(t), 0))   # never the next day's wages
	t["funds_copper"] = int(t.get("funds_copper", 0)) - pay
	purse_add(rec, pay)
	return pay


# rec buys up to n of item from the town's stock at the town price, on the overdraft if need be (never refused for money). Returns how many.
static func town_buy(town, t: Dictionary, rec: Dictionary, item: String, n: int) -> int:
	var got: int = town._yard_take(t, item, n)
	var cost: int = ceili(_value(town, item) * float(got) * float(town.cfg.get("trades", {}).get("markup", 1.2))) if got > 0 else 0   # on the total: seeds sold by the thousand
	t["funds_copper"] = int(t.get("funds_copper", 0)) + cost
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
		lines.append(",".join(row.slice(0, 7).map(func(v): return str(v).replace(",", " "))))
		rec["day_in"] = 0
		rec["ledger_purse"] = purse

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
		out.append("%s (%s): income %d, costs %d, net %d, balance %d%s" % [n, sums[n][0], sums[n][1], sums[n][2], sums[n][3], sums[n][4], lease])

	return "\nTrades ledger, last %d days (Name (trade): income, costs, net, balance):\n%s" % [int(town.cfg.get("trades", {}).get("ledger_days", 7)), "\n".join(out)]
