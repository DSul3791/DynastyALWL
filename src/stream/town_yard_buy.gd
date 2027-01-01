extends RefCounted
# Tom buys logs and stone from players (town founding review S4 / F4, 23 Dec 2026; plan /mnt/project-files/design/TOWN_FOUNDING_AUTOBUILD_PLAN.md
# section 12). Before this, a player could not help a new town until the warehouse (prio 445) and the job board (499) stood.
# - Tom's talk gets two choices: "What does the town need?" (the need and the price) and "I brought logs and stone." (the hand-in).
# - Need: the yard keeps a stock (cfg yard_buy.logs logs, yard_buy.stone stone). Tom takes what the yard is short of that stock. Logs go on
#   the yard's log piles (any member of the log group); stone on the yard's goods pile. Before Pax lays out the yard: stone only, onto the
#   camp's stone pile by the fire (the stone tools use it); logs wait for the yard.
# - Pay: the unit's value x the board's crew pay_mult (0.85: under every trader's lowest price, so a bought log never pays back), floor of
#   the hand-in's sum, from the funds above Tom's buy reserve (ServerTown._buy_reserve: the start funds keep their pay days).
# - +1 town reputation once a game day for a paid hand-in of at least board.rep_min units.
# Natural limits only: the yard's shortfall, the funds, and what a player can carry. No day cap. Thread picks, open to Dave.
# Held by town_board.gd (its add_choices and effect); reads ServerTown through the board.

const CHOICE_NEED := "What does the town need?"
const CHOICE_GIVE := "I brought logs and stone."

var _board: WeakRef   # town_board.gd

var board:
	get:
		return _board.get_ref()

var town:   # ServerTown
	get:
		return board.town


func _init(host_board) -> void:
	_board = weakref(host_board)


func _yc() -> Dictionary:
	return town.cfg.get("yard_buy", {})


# The manager's tree (role "manager"): the two choices before "Goodbye.", and their nodes.
func add_choices(tree: Dictionary) -> void:
	var node: Dictionary = tree.get("nodes", {}).get("post", {})

	if node.is_empty() or bool(_yc().get("off", false)):
		return

	var choices: Array = node.get("choices", [])
	var at: int = maxi(choices.size() - 1, 0)   # before "Goodbye."
	var after: Array = [{"text": "Anything else?", "goto": "post"}, {"text": "Goodbye.", "goto": "bye"}]
	choices.insert(at, {"text": CHOICE_GIVE, "goto": "yard_give"})
	choices.insert(at, {"text": CHOICE_NEED, "goto": "yard_need"})
	tree["nodes"]["yard_need"] = {"text": "Let me think.", "effects": [{"board": "yard_need"}], "choices": after}
	tree["nodes"]["yard_give"] = {"text": "Let me see.", "effects": [{"board": "yard_give"}], "choices": after}
	node["choices"] = choices


# ServerDialogue {"board": "yard_need" or "yard_give"} at Tom: what he says back.
func effect(peer: int, t: Dictionary, what: String) -> String:
	if what == "yard_need":
		return need_line(t)

	if what == "yard_give":
		return give(peer, t)

	return "Not now, friend."


# How many of each the town takes now: {"log": n, "stone": n}. Logs only once the yard is laid out.
func wants(t: Dictionary) -> Dictionary:
	var out: Dictionary = {"log": 0, "stone": 0}

	if t.has("yard"):
		out["log"] = maxi(int(_yc().get("logs", 40)) - yard_logs(t), 0)
		out["stone"] = maxi(int(_yc().get("stone", 200)) - town._yard_count(t, "stone"), 0)
	elif t.has("centre"):
		out["stone"] = maxi(int(_yc().get("stone", 200)) - town._camp_has(t, "stone"), 0)

	return out


# The logs on the yard's log piles, all kinds.
func yard_logs(t: Dictionary) -> int:
	var y: Dictionary = t.get("yard", {})
	var n: int = 0

	for kind in y.get("pile_order", []):
		n += int(town.items.crew_pile_count(int(y.get("piles", {}).get(kind, -1)), str(t["id"])))

	return n


func _each(item: String) -> float:
	return board.unit_value(item) * float(town.cfg.get("board", {}).get("crew", {}).get("pay_mult", 0.85))


# First-hour review cure 2 (town-health/FIRST_HOUR.md): with the yard full, where else a player can help. The chalk square only once it is
# marked and the Store Master has coin in his till; else the job board only once its Sign stands and the town has coin; else "".
func _elsewhere(t: Dictionary) -> String:
	var keeper: String = ""

	for id in t.get("staff", []):
		if str(town.staff.get(str(id), {}).get("role", "")) == "keeper":
			keeper = str(id)

	if keeper != "" and bool(town.cfg.get("deposit", {}).get("on", false)) and t.get("zones", {}).has("dropoff") and preload("res://src/stream/town_store_master.gd").till(town, keeper) >= 1:
		return " The Store Master buys goods you leave in the chalk square by the road."

	if board != null and board.sign_of(t) != 0 and _funds(t) > 0:
		return " Or look at the job board."

	return ""


func _funds(t: Dictionary) -> int:
	return int(t.get("funds_copper", 0)) - town._buy_reserve(t)


# "We need 40 logs and 200 stone. I pay 25 copper for 10 logs, 1 copper for 71 stone."
func need_line(t: Dictionary) -> String:
	if town.items == null or town.items.table == null:
		return "Not now, friend."

	var w: Dictionary = wants(t)
	var parts: Array = []
	var prices: Array = []

	if int(w["log"]) > 0:
		parts.append("%d logs" % int(w["log"]))
		prices.append("%d copper for 10 logs" % floori(10.0 * _each("log")))

	if int(w["stone"]) > 0:
		parts.append("%d stone" % int(w["stone"]))
		prices.append(_stone_price())

	var no_yard: String = "" if t.has("yard") else " We have no yard for logs yet. Pax lays it out soon."

	if parts.is_empty():
		return "The yard is full for now. Come back when we have built some of it." + no_yard + _elsewhere(t)

	var line: String = "We need %s. Bring them to me and I pay: %s." % [" and ".join(parts), ", ".join(prices)]

	if _funds(t) <= 0:
		line += " But the town has no coin to spare today. Come back tomorrow."

	return line + no_yard


func _stone_price() -> String:
	var each: float = _each("stone")

	if each <= 0.0:
		return "nothing for stone"

	if each >= 1.0:
		return "%d copper a stone" % floori(each)

	return "1 copper for %d stone" % ceili(1.0 / each - 0.0001)


# The hand-in: every log and stone in the pack the yard is short of, up to what the funds above the reserve pay. Paid as one sum.
func give(peer: int, t: Dictionary) -> String:
	if town.items == null or town.items.table == null:
		return "Not now, friend."

	var w: Dictionary = wants(t)
	var avail: int = _funds(t)
	var plan: Array = []   # [item, n, kind number]
	var total: float = 0.0

	if int(w["log"]) <= 0 and int(w["stone"]) <= 0:
		return "The yard is full for now. Thank you, friend."

	if avail <= 0:
		return "The town has no coin to spare today. Come back tomorrow."

	var log_left: int = int(w["log"])

	for item in board.crew_goods("log"):
		var have: int = int(town.items.count_for(peer, str(item), true))
		var n: int = mini(have, log_left)

		if n <= 0:
			continue

		var each: float = _each(str(item))
		n = mini(n, floori((float(avail) - total) / maxf(each, 0.0001)))   # only what the funds still pay

		if n <= 0:
			break

		plan.append([str(item), n])
		total += float(n) * each
		log_left -= n

	var stones: int = mini(int(town.items.count_for(peer, "stone", true)), int(w["stone"]))

	if stones > 0:
		var each_s: float = _each("stone")
		stones = mini(stones, floori((float(avail) - total) / maxf(each_s, 0.0001)))

		if stones > 0:
			plan.append(["stone", stones])
			total += float(stones) * each_s

	if plan.is_empty():
		return "You have nothing the yard needs. %s" % need_line(t)

	var pay: int = floori(total + 0.0001)

	if pay <= 0:
		return "That is worth less than a copper. Bring more: %s." % _stone_price()

	var said: Array = []
	var units: int = 0
	var taken: float = 0.0

	for row in plan:
		if not town.items.take_from(peer, str(row[0]), int(row[1]), true):
			continue

		_put(t, str(row[0]), int(row[1]))
		said.append("%d %s" % [int(row[1]), str(row[0]).replace("_", " ")])
		units += int(row[1])
		taken += float(row[1]) * _each(str(row[0]))

	pay = floori(taken + 0.0001)   # a take that failed pays nothing

	if units <= 0 or pay <= 0:
		return "You have nothing the yard needs."

	t["funds_copper"] = int(t["funds_copper"]) - pay
	town.items.add_coins(peer, pay, "reward")
	town._log(t, "Tom bought %s from a player for %d copper" % [", ".join(said), pay])

	if units >= int(town.cfg.get("board", {}).get("rep_min", 5)) and _rep_once(t, str(town.items.key_of(peer))):
		town.items.add_rep(peer, "town:%s" % str(t["id"]), 1)

	town._dirty = true
	var where: String = "on the yard" if t.has("yard") else "by the fire"
	return "Good. Put them %s. %s: %d copper." % [where, ", ".join(said), pay]


# Logs onto the yard's log pile of their kind; stone onto the yard's goods pile, or the camp's stone pile before the yard.
func _put(t: Dictionary, item: String, n: int) -> void:
	var number: int = town.items.table.number_of(item)

	if item == "stone":
		if t.has("yard"):
			town._yard_goods(t, str(number), n)
		else:
			town._camp_put(t, "stone", n)
	else:
		town._yard_logs(t, number, n)


func _rep_once(t: Dictionary, key: String) -> bool:
	var book: Dictionary = t.get("yard_buy", {})
	var today: int = town._day(town._now())
	var days: Dictionary = book.get("rep_day", {})

	if int(days.get(key, -1)) == today:
		return false

	for k in days.keys():   # only today's are kept
		if int(days[k]) != today:
			days.erase(k)

	days[key] = today
	book["rep_day"] = days
	t["yard_buy"] = book
	return true
