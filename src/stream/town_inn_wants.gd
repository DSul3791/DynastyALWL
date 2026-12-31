extends RefCounted
# The inn's want list and purse (food plan slice F2, /mnt/project-files/design/FOOD_SYSTEM_PLAN.md 3.6; Dave approved the plan 29 Dec 2026).
# - The list: once a day, at inn_wants.write_h, the innkeeper writes what his kitchen rows lack for a day: for each inn row (inn_staff.rows)
#   whose trade the town staffs, needs x the batches that fill its shelf once (shop.stock_rules high mark / gives), less the larder's stock.
#   One row a need group ("fruit", "perch"), any member of it fills it. A group a town market stall offered today is not listed, and an open
#   row of it drops that day (F4c: no buy at a stall at M to sell back at R). The day innkeeper buys at the stalls first (TownMarketFood).
# - A row stays open keep_days game days from its writing, or until filled. It can be filled in parts; each bringer is paid for his part at the door.
# - Pay: R (W x trades.markup) for the whole hand-in, rounded down once (a berry is 4 copper a lot of 250), from the funds above Tom's buy
#   reserve, out of the inn purse. Nothing is taken for less than a copper.
#   The goods go on the yard's goods piles (the larder); the inn rows cook from there.
# - Regular supplier: a player who fills supplier_rows rows (a part counts when it is at least part_share of its row) and has the most such
#   parts is named on the list. The first row of each new list is held for him hold_h game hours. Status only: no coin.
# - The purse (book money, the town account rule of 24 Dec 2026): a staff meal from the larder while the inn stands pays the meal charge
#   in and the larder food's W out (TownFood.eaten_w); the list's pay goes out. It can go below zero, as every trade purse.
# Shortcuts: a row nobody fills is dropped at keep_days (the plan's Store Master buy at R needs the reserve, F3; the larder lacked it anyway).
# The list is read from the innkeeper's talk; the plan's Sign by the inn's back door waits for a board piece. The larder count takes the camp
# piles too, though the kitchen cooks from the yard: the Store Master sells camp stock, so a listed good is not on his shelf when the list is
# written (a row open 2 days can meet new stock; bounded by the row). The innkeeper's first page can reach 10 choices when the friend gift and the job board word both show: the last is then cut.
# Thread picks, open to Dave.

const TownTrades := preload("res://src/stream/town_trades.gd")
const CHOICE := "Does the kitchen need anything?"
const GIVE := "I brought food for the kitchen."


static func _c(town) -> Dictionary:
	return town.cfg.get("inn_wants", {})


static func on(town, t: Dictionary) -> bool:
	return not bool(_c(town).get("off", false)) and str(t.get("inn", {}).get("state", "")) == "built"


static func _book(t: Dictionary) -> Dictionary:
	if not t.has("inn_wants"):
		t["inn_wants"] = {"day": -1, "at": 0.0, "rows": [], "parts": {}, "supplier": {}, "held": ""}

	return t["inn_wants"]


# The open rows, after today's list is written (once the hour is past write_h) and old rows dropped: [{"item", "n", "left", "day"}].
static func rows(town, t: Dictionary) -> Array:
	if not on(town, t):
		return []

	var book: Dictionary = _book(t)
	var now: float = town._now()
	var today: int = town._day(now)
	var keep_s: float = float(_c(town).get("keep_days", 2)) * 86400.0
	book["rows"] = (book.get("rows", []) as Array).filter(func(r): return now - float(r.get("at", now)) < keep_s and int(r.get("left", 0)) > 0 and not offered(town, t, str(r.get("item", ""))))   # a stall's good today: off the list (F4c)

	if int(book.get("day", -1)) != today and fposmod(now, 86400.0) >= float(_c(town).get("write_h", 13.0)) * 3600.0:
		_write(town, t, book, today, now)

	return book["rows"]


# What the staffed kitchen rows want for a day, by need group, in row order: [order, {group: items}] (the larder not taken off).
static func wants(town, t: Dictionary) -> Array:
	var ic: Dictionary = town.cfg.get("inn_staff", {})
	var rules: Dictionary = ic.get("shop", {}).get("stock_rules", {})
	var want: Dictionary = {}   # need group -> items for a day
	var order: Array = []

	for item in ic.get("rows", {}):
		var row: Dictionary = ic["rows"][item]

		if town._role_count(t, str(row.get("trade", ""))) <= 0:
			continue   # no staff of its trade: the row is not cooked

		var batches: int = ceili(float((rules.get(str(item), [10]) as Array)[0]) / float(maxi(int(row.get("gives", 1)), 1)))

		for need in row.get("needs", []):
			if not want.has(str(need[0])):
				order.append(str(need[0]))

			want[str(need[0])] = int(want.get(str(need[0]), 0)) + int(need[1]) * batches

	return [order, want]


# What the kitchen still lacks for a day: {group: items}, the larder's stock taken off (the innkeeper's market buy, food plan F4c).
static func short(town, t: Dictionary) -> Dictionary:
	var w: Array = wants(town, t)
	var out: Dictionary = {}

	for group in w[0]:
		var n: int = int(w[1][group]) - _larder(town, t, group)

		if n > 0:
			out[group] = n

	return out


# True when a town market stall offered a good of `group` today (TownMarketFood: t.market_offered): the list does not take it then, so a
# good bought at a stall at M is not sold to the kitchen at R the same day (food plan 3.6, F4c).
static func offered(town, t: Dictionary, group: String) -> bool:
	var today: int = town._day(town._now())
	var seen: Dictionary = t.get("market_offered", {})

	for id in town.items.town_fills(group):
		if int(seen.get(str(id), -1)) == today:
			return true

	return false


static func _write(town, t: Dictionary, book: Dictionary, today: int, now: float) -> void:
	var w: Array = wants(town, t)
	var want: Dictionary = w[1]
	var open: Array = (book["rows"] as Array).map(func(r): return str(r["item"]))
	var first: String = ""

	for group in w[0]:
		var n: int = int(want[group]) - _larder(town, t, group)

		if n <= 0 or open.has(group) or offered(town, t, group):
			continue

		book["rows"].append({"item": group, "n": n, "left": n, "day": today, "at": now})

		if first == "":
			first = group

	book["day"] = today
	book["at"] = now
	book["held"] = first if not (book.get("supplier", {}) as Dictionary).is_empty() else ""
	town._dirty = true


static func _larder(town, t: Dictionary, group: String) -> int:
	var n: int = 0

	for id in town.items.town_fills(group):
		n += town._yard_count(t, str(id)) + town._camp_has(t, str(id))

	return n


# The innkeeper's answer to CHOICE: the list, or why there is none.
static func line(town, t: Dictionary) -> String:
	if not on(town, t):
		return "Not now, friend."

	var open: Array = rows(town, t)
	var book: Dictionary = _book(t)
	var sup: String = str(book.get("supplier", {}).get("name", ""))
	var tail: String = (" Our supplier: %s." % sup) if sup != "" else ""
	var stores: String = preload("res://src/stream/town_inn_cache.gd").line(town, t)   # winter savings W3
	tail += (" " + stores) if stores != "" else ""

	if open.is_empty():
		if int(book.get("day", -1)) != town._day(town._now()):
			return "I write the list at %d:00, after the morning's buys. Come back then.%s" % [int(_c(town).get("write_h", 13.0)), tail]

		return "The kitchen has what it needs today. Thank you.%s" % tail

	var parts: Array = open.map(func(r): return "%d %s" % [int(r["left"]), str(r["item"]).replace("_", " ")])
	return "Wanted: %s. Bring them to me and I pay the shop price for each.%s" % [", ".join(parts), tail]


# The hand-in: every list item in the pack, up to each row's rest and what the funds above the buy reserve pay. Paid as one sum.
static func give(town, peer: int, t: Dictionary) -> String:
	if not on(town, t) or not t.has("yard"):
		return "Not now, friend."

	var open: Array = rows(town, t)

	if open.is_empty():
		return line(town, t)

	var book: Dictionary = _book(t)
	var key: String = str(town.items.key_of(peer))
	var sup: bool = str(book.get("supplier", {}).get("key", "")) == key
	var held: bool = str(book.get("held", "")) != "" and town._now() < float(book.get("at", 0.0)) + float(_c(town).get("hold_h", 1.0)) * 3600.0
	var avail: float = float(int(t.get("funds_copper", 0)) - town._buy_reserve(t))
	var markup: float = float(town.cfg.get("trades", {}).get("markup", 1.2))
	var plan: Array = []   # [row, item, n]
	var total: float = 0.0
	var blocked: bool = false
	var planned: Dictionary = {}   # item -> already planned (an item can fill two groups: mint is "mint" and "herbs")

	if avail < 1.0:
		return "The town has no coin to spare today. Come back tomorrow."

	for r in open:
		var got: int = 0

		for id in town.items.town_fills(str(r["item"])):
			var each: float = TownTrades._value(town, str(id)) * markup
			var n: int = mini(int(town.items.count_for(peer, str(id), true)) - int(planned.get(str(id), 0)), int(r["left"]) - got)

			if n > 0 and held and not sup and str(r["item"]) == str(book["held"]):
				blocked = true   # held for the regular supplier
				break

			n = mini(n, floori((avail - total) / maxf(each, 0.0001)))   # only what the funds still pay

			if n <= 0:
				continue

			plan.append([r, str(id), n])
			planned[str(id)] = int(planned.get(str(id), 0)) + n
			total += float(n) * each
			got += n

	if plan.is_empty():
		return ("I keep the first row for our supplier this hour. Come back soon." if blocked else "You have nothing on the list. %s" % line(town, t))

	if total < 1.0:
		return "That is worth less than a copper. Bring more."

	var said: Array = []
	var taken: float = 0.0
	var part: Dictionary = {}   # row index -> items taken

	for p in plan:
		var r: Dictionary = p[0]

		if not town.items.take_from(peer, str(p[1]), int(p[2]), true):
			continue

		town._yard_goods(t, str(town.items.table.number_of(str(p[1]))), int(p[2]))
		r["left"] = int(r["left"]) - int(p[2])
		part[open.find(r)] = int(part.get(open.find(r), 0)) + int(p[2])
		taken += float(p[2]) * TownTrades._value(town, str(p[1])) * markup
		said.append("%d %s" % [int(p[2]), str(p[1]).replace("_", " ")])

	var pay: int = floori(taken + 0.0001)   # a take that failed pays nothing

	if said.is_empty():
		return "You have nothing on the list."

	var counted: int = 0

	for i in part:
		if int(part[i]) >= ceili(float(open[i]["n"]) * float(_c(town).get("part_share", 0.25))):
			counted += 1

	t["funds_copper"] = int(t["funds_copper"]) - pay
	t["inn_purse"] = int(t.get("inn_purse", 0)) - pay
	town.items.add_coins(peer, pay, "reward")
	town._log(t, "The innkeeper bought %s from a player for %d copper" % [", ".join(said), pay])
	_count(town, book, peer, key, counted)
	book["rows"] = (book["rows"] as Array).filter(func(r): return int(r["left"]) > 0)
	town._dirty = true
	return "Good. That goes to the kitchen. %s: %d copper." % [", ".join(said), pay]


# Counts the player's parts; the one with the most, at least supplier_rows, is the regular supplier.
static func _count(town, book: Dictionary, peer: int, key: String, n: int) -> void:
	if n <= 0:
		return

	var parts: Dictionary = book.get("parts", {})
	parts[key] = int(parts.get(key, 0)) + n
	book["parts"] = parts
	var cur: Dictionary = book.get("supplier", {})

	if int(parts[key]) >= int(_c(town).get("supplier_rows", 10)) and str(cur.get("key", "")) != key and int(parts[key]) > int(parts.get(str(cur.get("key", "")), 0)):
		var name: String = str(town.items.maker_name.call(peer)) if town.items.maker_name.is_valid() else ""
		book["supplier"] = {"key": key, "name": name if name.strip_edges() != "" else "a traveller"}


# A staff meal charge on the account (ServerTown._account_meals): the charge in, the larder food's W (w) out, while the inn stands.
static func serve(town, t: Dictionary, meals: int, w: float) -> void:
	if w > 0.0 and on(town, t):
		t["inn_purse"] = int(t.get("inn_purse", 0)) + meals - ceili(w)


# The innkeeper's tree: CHOICE after "Something to eat, please.", and its page with GIVE.
static func add_choices(role: String, tree: Dictionary) -> void:
	var node: Dictionary = tree.get("nodes", {}).get("post", {})

	if role != "innkeeper" or node.is_empty():
		return

	var choices: Array = node.get("choices", [])
	var at: int = 0

	for i in choices.size():
		if str(choices[i].get("goto", "")) == "food":
			at = i + 1

	choices.insert(at, {"text": CHOICE, "goto": "inn_wants"})
	var after: Array = [{"text": "Anything else?", "goto": "post"}, {"text": "Goodbye.", "goto": "bye"}]
	tree["nodes"]["inn_wants"] = {"text": "Let me look.", "effects": [{"board": "inn_wants"}], "choices": [{"text": GIVE, "goto": "inn_give"}] + after}
	tree["nodes"]["inn_give"] = {"text": "Let me see.", "effects": [{"board": "inn_give"}], "choices": after}
	node["choices"] = choices


# town_board.gd effect: what the innkeeper says back.
static func effect(town, peer: int, t: Dictionary, what: String) -> String:
	return give(town, peer, t) if what == "inn_give" else line(town, t)
