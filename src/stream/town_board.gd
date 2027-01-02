extends RefCounted
# The Work Bulletin: the town's job board (TODO T6; DESIGN.md v0.4 in /mnt/project-files/work-bulletin; slice 1). Dave 22 Dec 2026: "there
# should be a real board and it will open a dialog like page where you can pick jobs/quests that say stuff like find such and such and tell
# them xyz ... or go speak to captain such and such"; "or it could have posters for the temple"; job pay "+5% is good".
# - The board is a Sign Pax lays beside the founding stone (works.job_board). Its sign carries the name cfg board.label; E on it (client:
#   inventory_view _probe_structure) opens its page in the talk window under the id "board:<sign id>" (ServerDialogue.board_talk).
# - Delivery jobs: each good in board.items that Tom could not buy today because no trader offers it, and the town holds none (post, at the
#   end of Tom's buy). Players hand them in to the warehouse keeper ("I have goods for a board job.", effect {"board": "deliver"}); the
#   goods go into the short order's stock. Pay floor(units x value x pay_mult / sell_lot) from the funds above a day of wages.
# - Word jobs: one every word_days days. Take it at the board, find that staff member, say "I bring word from the job board." (effect
#   {"board": "word"}); word_copper from the funds.
# - Listed givers (Hob, Edda) and posters (the temple, the inn) are lines on the page only.
# Town reputation: +1 under "town:<id>" (ServerItems.add_rep). The town never waits for players: jobs post only after Tom's own buys.
# Read by src/stream/server_town.gd. Numbers are the thread's picks, open to Dave.

const PACE_MSEC := 250
const FLAG := "board_word"
const MAX_CHOICES := 9   # the client's talk window (dialogue_view.gd MAX_CHOICES)
const TALK_PATH := "res://data/npcs/town_talk.json"   # as ServerTown.TALK_PATH
const TownNotice := preload("res://src/stream/town_notice.gd")   # the town notice (F3): on the Notices page after the news, and Tom's and Pax's answer
const TownAdminTalk := preload("res://src/stream/town_admin_talk.gd")   # Tom's ledger and work list pages (effect hands them over)
const TownYardBuy := preload("res://src/stream/town_yard_buy.gd")   # Tom buys logs and stone at the yard from day 1 (town founding review S4)
const TownHardTimes := preload("res://src/stream/town_hard_times.gd")   # Tom's "How is the town's food?" (food plan 3.15)

var _host: WeakRef   # ServerTown holds this helper: a weak link back, so the two never keep each other alive
var town:   # ServerTown
	get:
		return _host.get_ref()
var _pages: Dictionary = {}   # peer -> {"id": board talk id, "t": town id, "list": [entries], "at": -1 (the list) or the entry shown}
var _last: Dictionary = {}    # peer -> msec of the last request
var _named: Dictionary = {}   # sign id -> true: named this run (the name is not saved for a sign, so it is set again after a restart)
var _family = null   # the town's news lines (town_family.gd): ServerTown's own `family` when it has one, else this board's own reader


var yard_buy = TownYardBuy.new(self)   # Tom's "What does the town need?" and "I brought logs and stone." (town_yard_buy.gd)
var contests = null   # the town contests (server_contests.gd; NEW_LOOPS.md idea 2): an entry on the board while one is open, its results in the notices


func _init(host) -> void:
	_host = weakref(host)


func _bc() -> Dictionary:
	return town.cfg.get("board", {})


func _book(t: Dictionary) -> Dictionary:
	if typeof(t.get("board", null)) != TYPE_DICTIONARY:
		t["board"] = {"jobs": [], "rep_days": {}, "word_day": -1000}

	return t["board"]


# The sign's id of a built board, 0 before.
func sign_of(t: Dictionary) -> int:
	var b: Dictionary = t.get("job_board", {})

	if str(b.get("state", "")) != "built":
		return 0

	var ids: Array = b.get("keep", {}).get("160", [])
	return int(ids[0]) if not ids.is_empty() else int(b.get("id", 0))


# Each tick: the built board's sign carries the board's name (the client shows "read the town's job board" by it).
func tick(t: Dictionary) -> void:
	var sid: int = sign_of(t)

	if sid == 0 or _named.has(sid) or town.items == null or not town.items.has_method("name_town_piece"):
		return

	town.items.name_town_piece(sid, str(_bc().get("label", "Town job board")))
	_named[sid] = true


# --- Posting ---

# The end of Tom's buy: the delivery jobs, made again from this run's shortfalls [[item, units, order id]] (goods no trader offers).
func post(t: Dictionary, short: Array) -> void:
	var book: Dictionary = _book(t)
	var keep: Array = (book["jobs"] as Array).filter(func(j): return str(j.get("kind", "")) != "deliver")
	var wanted: Array = _bc().get("items", [])

	for row in short:
		var item: String = str(row[0])

		if not wanted.has(item) or _holds(t, item):
			continue

		keep.append({"id": "d_%s_%s" % [item, str(row[2])], "kind": "deliver", "item": item, "want": mini(int(row[1]), int(_bc().get("most_a_job", 100))), "got": 0, "order": str(row[2])})

	book["jobs"] = keep
	town._dirty = true


# The town holds some of this good (yard piles, crates, Tom's store): no job for it (a player must not hand back town stock).
func _holds(t: Dictionary, item: String) -> bool:
	return town._yard_count(t, item) > 0 or int(t.get("store", {}).get(item, 0)) > 0


# Once a day (the wage pay): word jobs older than word_days end (their flags go); a new one when none is open and word_days have passed.
func day(t: Dictionary) -> void:
	var book: Dictionary = _book(t)
	var today: int = town._day(town._now())
	var days: int = maxi(int(_bc().get("word_days", 2)), 1)
	var open: Array = []

	for j in book["jobs"]:
		if str(j.get("kind", "")) == "word" and today - int(j.get("day", today)) >= days:
			for key in j.get("takers", []):
				_clear_flag(str(key), str(j["npc"]))
		elif str(j.get("kind", "")) == "crew" and int(j.get("day", today)) != today:
			pass   # a crew job is for one day
		else:
			open.append(j)

	for crew in _crews():   # Dave 22 Dec 2026: "help the logging crew today or help the mining crew today" (one job a crew a day, Q4 pick)
		var cc: Dictionary = _crews()[crew]

		if not open.any(func(j): return str(j.get("kind", "")) == "crew" and str(j["crew"]) == crew) and town._has_role(t, str(cc.get("role", ""))) \
				and (t.get("jobs", []) as Array).any(func(o): return str(o.get("kind", "")) == crew and str(o.get("state", "")) != "done"):
			open.append({"id": "c_%s_%d" % [crew, today], "kind": "crew", "crew": crew, "day": today, "takers": []})

	book["jobs"] = open
	var ids: Dictionary = {}

	for j in open:
		ids[str(j["id"])] = true

	var cp: Dictionary = book.get("crew_paid", {})

	for pk in cp.keys():   # a crew job's pay so far, for its day only
		if not ids.has(str(pk).get_slice("|", 1)):
			cp.erase(pk)

	for key in (book["rep_days"] as Dictionary).keys():   # only the open jobs' days are kept
		var rows: Dictionary = book["rep_days"][key]

		for id in rows.keys():
			if not ids.has(str(id)):
				rows.erase(id)

		if rows.is_empty():
			book["rep_days"].erase(key)

	if not open.any(func(j): return str(j.get("kind", "")) == "word") and today - int(book.get("word_day", -1000)) >= days:
		var who: Array = _word_targets(t)
		var words: Array = _bc().get("words", [])

		if not who.is_empty() and not words.is_empty():
			var rng := RandomNumberGenerator.new()
			rng.seed = hash([str(t["id"]), today])
			var rec: Dictionary = town.staff[str(who[rng.randi() % who.size()])]   # luck-exempt: which townsperson posts the word, flavour only
			open.append({"id": "w_%d" % today, "kind": "word", "npc": str(rec["id"]), "name": str(rec.get("name", "")), "role": str(rec.get("role", "")),
				"text": str(words[rng.randi() % words.size()]), "reward": int(_bc().get("word_copper", 3)), "day": today, "takers": [], "paid": []})   # luck-exempt: which words, flavour only (the reward is fixed)
			book["word_day"] = today

	town._dirty = true


# Staff a word job may go to: those with a town talk tree (not guards; not the vendors who moved in: they keep their own talk).
func _word_targets(t: Dictionary) -> Array:
	var roles: Dictionary = town._talk

	if roles.is_empty() and FileAccess.file_exists(TALK_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TALK_PATH))
		roles = parsed.get("roles", {}) if typeof(parsed) == TYPE_DICTIONARY else {}

	return (t.get("staff", []) as Array).filter(func(id):
		var rec: Dictionary = town.staff.get(str(id), {})
		return not rec.is_empty() and str(rec.get("role", "")) != "guard" and not rec.has("vendor") and roles.has(str(rec.get("role", ""))))


# --- The staff talk ---

# Every staff tree gets "I bring word from the job board." (only with the flag); the keeper's also gets the hand-in.
func add_choices(role: String, tree: Dictionary) -> void:
	var node: Dictionary = tree.get("nodes", {}).get("post", {})

	if node.is_empty():
		return

	var choices: Array = node.get("choices", [])
	var after: Array = [{"text": "Anything else?", "goto": "post"}, {"text": "Goodbye.", "goto": "bye"}]

	_add_share(tree, choices, after, not role in ["innkeeper", "keeper", "temple_keeper"])   # their full first pages (review r36): no twin, Friends only

	var at: int = maxi(choices.size() - 1, 0)   # before "Goodbye."
	choices.insert(at, {"text": "I bring word from the job board.", "goto": "board_word", "if": {"flag": FLAG}})
	tree["nodes"]["board_word"] = {"text": "Thank you.", "effects": [{"board": "word"}], "choices": after}

	for crew in _crews():
		if role == str(_crews()[crew].get("role", "")):
			choices.insert(at, {"text": "I came to help the crew.", "goto": "board_crew"})
			tree["nodes"]["board_crew"] = {"text": "Let me see what you brought.", "effects": [{"board": "crew"}], "choices": after}
			break

	if role == "manager":
		node["choices"] = choices
		yard_buy.add_choices(tree)   # before "Goodbye." too
		choices = node["choices"]

	if role == "keeper":
		choices.insert(at, {"text": "Where are the town's goods?", "goto": "store_where"})   # the Store Master keeps track of every pile (Dave 25 Dec 2026)
		tree["nodes"]["store_where"] = {"text": "Let me tell you.", "effects": [{"board": "stores"}], "choices": after}
		choices.insert(at, {"text": "I have goods for a board job.", "goto": "board_deliver"})
		tree["nodes"]["board_deliver"] = {"text": "Shall the Notices thank you by name?", "choices": [{"text": "Yes.", "goto": "board_deliver_named"}, {"text": "No, leave my name off.", "goto": "board_deliver_quiet"}]}   # PR-A: deliver quietly (a second step: the keeper's list stays within MAX_CHOICES)
		tree["nodes"]["board_deliver_named"] = {"text": "Let me see.", "effects": [{"board": "deliver"}], "choices": after}
		tree["nodes"]["board_deliver_quiet"] = {"text": "As you wish. Let me see.", "effects": [{"board": "deliver_quiet"}], "choices": after}

	node["choices"] = choices


# PR-C E6: "How are you today?" then "Have some of my food." for every player. The Friend's "How are you today?" (friend_gift_ready, the
# G7 gift) gets a twin with friend_gift_ready false, so each player sees one of the two (Tom's page keeps its worst-case count). Both
# answers go on to the food gift. No twin for the innkeeper, the keeper or the temple keeper (full first pages): only their Friends share food.
func _add_share(tree: Dictionary, choices: Array, after: Array, twin: bool = true) -> void:
	var nodes: Dictionary = tree["nodes"]
	var food: Array = [{"text": "Have some of my food.", "goto": "share_food"}] + after

	for k in choices.size():
		var c: Dictionary = choices[k]

		if str(c.get("goto", "")) != "friend_gift" or not nodes.has("friend_gift"):
			continue

		if twin:
			var cond: Dictionary = (c.get("if", {}) as Dictionary).duplicate()
			cond["friend_gift_ready"] = false
			choices.insert(k + 1, {"text": str(c.get("text", "How are you today?")), "goto": "how_needs", "if": cond})
			nodes["how_needs"] = {"text": "Good, thank you.", "effects": [{"board": "how"}], "choices": food}

		nodes["friend_gift"].erase("end")
		nodes["friend_gift"]["choices"] = food
		nodes["share_food"] = {"text": "Oh?", "effects": [{"board": "share"}], "choices": after}
		return


# A staff member's board effect (ServerDialogue {"board": what}): what she or he says back.
func effect(peer: int, npc_id: String, what: String) -> String:
	if TownAdminTalk.handles(what):
		return town.admin_talk.effect(peer, npc_id, what)   # Tom's ledger and work list pages for an admin (town_admin_talk.gd)

	var rec: Dictionary = town.staff.get(npc_id, {})
	var t: Dictionary = town.town_of(str(rec.get("town", "")))

	if t.is_empty() or town.items == null:
		return "Not now, friend."

	if what == "stores":
		return town.keeper_where(npc_id)

	if what == "notice":
		return "\n".join(TownNotice.lines(town, t))   # "What is the town working on?" (F3)

	if what == "food":
		return TownHardTimes.tom_says(town, t)   # Tom: "How is the town's food?" (food plan 3.15)

	if what == "deliver" or what == "deliver_quiet":
		return _deliver(peer, t, npc_id, what == "deliver_quiet")

	if what == "word":
		return _word(peer, t, npc_id)

	if what == "how":
		return preload("res://src/stream/npc_player_friends.gd").how(town, peer, npc_id)   # PR-C: his needs in a word; a friend by name

	if what == "share":
		return preload("res://src/stream/npc_player_friends.gd").share(town, peer, npc_id)   # PR-C E6: "Have some of my food."

	if what == "crew":
		return _crew(peer, t, npc_id)

	if what.begins_with("inn_") and str(rec.get("role", "")) == "innkeeper":
		return preload("res://src/stream/town_inn_wants.gd").effect(town, peer, t, what)   # the inn want list (food plan F2)

	if what.begins_with("yard_") and str(rec.get("role", "")) == "manager":
		return yard_buy.effect(peer, t, what)

	return "Not now, friend."


# The hand-in at the keeper: every open delivery job the pack holds goods for, up to what it still wants and what the funds can pay.
func _deliver(peer: int, t: Dictionary, _npc_id: String, quiet: bool = false) -> String:
	var book: Dictionary = _book(t)
	var said: Array = []
	var reserve: int = town._wages_a_day(t)
	var key: String = str(town.items.key_of(peer))
	var today: int = town._day(town._now())
	var open: Array = []

	for j in book["jobs"]:
		if str(j.get("kind", "")) != "deliver":
			open.append(j)
			continue

		var item: String = str(j["item"])
		var order: Dictionary = {}

		for o in t.get("jobs", []):
			if str(o.get("id", "")) == str(j["order"]):
				order = o

		if order.is_empty() or str(order.get("state", "")) == "done" or _holds(t, item) or (town.trade != null and not town.trade.town_item_offers(item).is_empty()):
			continue   # its order is built, the town has some now, or a trader sells it: the job ends

		open.append(j)
		var n: int = mini(int(town.items.count_for(peer, item, true)), int(j["want"]) - int(j["got"]))

		if n <= 0:
			continue

		var each: float = unit_value(item) * float(_bc().get("pay_mult", 1.05))
		var avail: int = int(t.get("funds_copper", 0)) - reserve

		if floori(float(n) * each) > avail:
			n = floori(float(maxi(avail, 0)) / maxf(each, 0.0001))

		if n <= 0:
			said.append("The town cannot pay for %s today." % item.replace("_", " "))
			continue

		var pay: int = floori(float(n) * each)

		if pay <= 0:   # too few of a cheap good to be worth a copper: nothing is taken
			said.append("Bring more %s: %d are worth less than a copper." % [item.replace("_", " "), n])
			continue

		if not town.items.take_from(peer, item, n, true):
			continue

		t["funds_copper"] = int(t["funds_copper"]) - pay
		town.items.add_coins(peer, pay, "reward")
		order["stock"] = order.get("stock", {})
		order["stock"][item] = int(order["stock"].get(item, 0)) + n
		j["got"] = int(j["got"]) + n
		order.erase("blocked_day")   # its goods came: the order may go on today (as a Tom buy)
		said.append("%d %s: %d copper." % [n, item.replace("_", " "), pay])
		town._log(t, "Board: a player handed in %d %s for %d copper" % [n, item, pay])

		if not quiet and n >= int(_bc().get("thanks_min", 10)):
			_thank(t, peer, n, item, str(order.get("name", "the town")))   # the Notices name him (PR-A)

		if n >= mini(int(_bc().get("rep_min", 5)), int(j["want"])) and _rep_once(book, key, str(j["id"]), today):
			town.items.add_rep(peer, "town:%s" % str(t["id"]), 1)

	book["jobs"] = open.filter(func(j): return str(j.get("kind", "")) != "deliver" or int(j["got"]) < int(j["want"]))
	town._dirty = true

	if said.is_empty():
		return "You have nothing the board asks for. Read the board by the founding stone." if sign_of(t) != 0 else "You have nothing the town asks for now. Tom says at supper what it waits for."   # no Sign yet (it comes late: R-NPC-TOWN-BUILD-ORDER)

	return "Thank you. " + " ".join(said)


# A thank-you on the Notices (PR-A; TOWN_HALL_TO_DAY21_PLAN.md): t.thanks rows [day, character name, count, item, building], the last
# thanks_days game days only. The name is the player's shown character name (server_players.name_of, wired on the caravan), never his key;
# no name known: no row.
func _thank(t: Dictionary, peer: int, n: int, item: String, building: String) -> void:
	var name_of: Callable = town.caravan.name_of if town.get("caravan") != null and town.caravan.get("name_of") is Callable else Callable()
	var shown: String = str(name_of.call(peer)) if name_of.is_valid() else ""

	if shown == "":
		return

	var today: int = town._day(town._now())
	var keep: int = int(_bc().get("thanks_days", 2))
	var rows: Array = (t.get("thanks", []) as Array).filter(func(r): return int(r[0]) > today - keep)
	rows.append([today, shown, n, item, building])
	t["thanks"] = rows


# The word job: paid once to a player who took the open job for this staff member.
func _word(peer: int, t: Dictionary, npc_id: String) -> String:
	var book: Dictionary = _book(t)
	var key: String = str(town.items.key_of(peer))

	for j in book["jobs"]:
		if str(j.get("kind", "")) != "word" or str(j["npc"]) != npc_id or not (j["takers"] as Array).has(key) or (j["paid"] as Array).has(key):
			continue

		var reward: int = int(j.get("reward", 0))

		if int(t.get("funds_copper", 0)) - reward < town._wages_a_day(t):
			return "Thank you. The town has no coin to spare today. Come back tomorrow."

		_clear_flag(key, npc_id)
		t["funds_copper"] = int(t["funds_copper"]) - reward
		town.items.add_coins(peer, reward, "reward")
		town.items.add_rep(peer, "town:%s" % str(t["id"]), 1)
		(j["paid"] as Array).append(key)
		town._log(t, "Board: a word job to %s was done for %d copper" % [str(j.get("name", "")), reward])
		town._dirty = true
		return "So %s. Thank you. Here are %d copper for your walk." % [str(j["text"]), reward]

	_clear_flag(key, npc_id)
	return "I have no word from you today."


func _rep_once(book: Dictionary, key: String, job_id: String, today: int) -> bool:
	var rows: Dictionary = book["rep_days"].get(key, {})

	if int(rows.get(job_id, -1)) == today:
		return false

	rows[job_id] = today
	book["rep_days"][key] = rows
	return true


func _clear_flag(key: String, npc_id: String) -> void:
	if town.dialogue != null and town.dialogue.has_method("clear_flag"):
		town.dialogue.clear_flag(key, npc_id, FLAG)


# --- Crew jobs (slice 2): bring the crew's goods to any of its members; paid value x crew.pay_mult a unit (under every trader's lowest
# price: min_sell 1.05 x supply_min 0.85, so a bought log never pays back), at most crew.cap_copper a player a crew a day. ---

func _crews() -> Dictionary:
	return _bc().get("crew", {}).get("crews", {})


# The goods a crew takes: the log group's members for logging; crews.<kind>.items for the others.
func crew_goods(crew: String) -> Array:
	var cc: Dictionary = _crews().get(crew, {})

	if cc.has("group") and town.items != null and town.items.table != null:
		var out: Array = []

		for n in town.items.table.group_members(town.items.table.number_of(str(cc["group"]))):
			out.append(town.items.table.id_of(int(n)))

		return out

	return cc.get("items", [])


func _crew(peer: int, t: Dictionary, npc_id: String) -> String:
	var book: Dictionary = _book(t)
	var role: String = str(town.staff.get(npc_id, {}).get("role", ""))
	var key: String = str(town.items.key_of(peer))
	var today: int = town._day(town._now())
	var job: Dictionary = {}

	for j in book["jobs"]:
		if str(j.get("kind", "")) == "crew" and int(j.get("day", -1)) == today and str(_crews().get(str(j["crew"]), {}).get("role", "")) == role:
			job = j

	if job.is_empty():
		return "We need no help today."

	if not (job["takers"] as Array).has(key):
		return "Take the crew job at the town's job board first."

	var crew: String = str(job["crew"])
	var cfgc: Dictionary = _bc().get("crew", {})
	var paid: Dictionary = book.get("crew_paid", {})
	var pk: String = "%s|%s" % [key, str(job["id"])]
	var left: int = int(cfgc.get("cap_copper", 40)) - int(paid.get(pk, 0))
	var said: Array = []
	var total: int = 0
	var units: int = 0

	if crew == "log" and not t.has("yard"):
		return "We have no yard to stack them in yet."

	for item in crew_goods(crew):
		var have: int = int(town.items.count_for(peer, str(item), true))
		var each: float = unit_value(str(item)) * float(cfgc.get("pay_mult", 0.85))

		if have <= 0 or each <= 0.0:
			continue

		if left <= 0:
			break

		var funds: int = int(t.get("funds_copper", 0)) - town._buy_reserve(t)   # as the town's own buys: the start funds keep their pay days

		if funds <= 0:
			said.append("The town cannot pay for more today.")
			break

		var pay: int = mini(floori(float(have) * each), mini(left, funds))

		if pay <= 0:
			said.append("%d %s are worth less than a copper." % [have, str(item).replace("_", " ")])
			continue

		var n: int = mini(have, ceili(float(pay) / each - 0.0001))   # only the units the pay covers
		pay = mini(pay, floori(float(n) * each))

		if pay <= 0 or not town.items.take_from(peer, str(item), n, true):
			continue

		var number: int = town.items.table.number_of(str(item))

		if crew == "log":
			town._yard_logs(t, number, n)
		else:
			_crew_pile(t, npc_id, number, n)

		t["funds_copper"] = int(t["funds_copper"]) - pay
		town.items.add_coins(peer, pay, "reward")
		left -= pay
		total += pay
		units += n
		said.append("%d %s: %d copper." % [n, str(item).replace("_", " "), pay])
		town._log(t, "Board: a player helped the %s crew: %d %s for %d copper" % [crew, n, item, pay])

	if total > 0:
		paid[pk] = int(paid.get(pk, 0)) + total
		book["crew_paid"] = paid

		if units >= int(_bc().get("rep_min", 5)) and _rep_once(book, key, str(job["id"]), today):
			town.items.add_rep(peer, "town:%s" % str(t["id"]), 1)

	town._dirty = true

	if said.is_empty():
		return "You have nothing this crew takes." if left > 0 else "You have done your share today. Thank you."

	if total == 0 and left <= 0:
		return "You have done your share today. Thank you."

	return ("Good work. " if total > 0 else "") + " ".join(said)


# Mining goods go where the miner's own would: his order's drop when the wagon runs, else the yard's goods piles (ServerTown._pack_off).
func _crew_pile(t: Dictionary, npc_id: String, number: int, n: int) -> void:
	var d: Dictionary = {}

	if town._wagon_runs(t):
		for o in t.get("jobs", []):
			if str(o.get("kind", "")) == "mine" and (o.get("workers", []) as Array).has(npc_id) and o.has("a"):
				d = town._drop_for(t, o)

	if not d.is_empty():
		town._drop_goods(t, d, {str(number): n})
	else:
		town._yard_goods(t, str(number), n)


# One unit's worth: the item's value over its sell lot (items.json; value is a lot's price).
func unit_value(item: String) -> float:
	if town.items == null or town.items.table == null:
		return 0.0

	var row: Dictionary = town.items.table.entry(item)
	return float(row.get("value", 0)) / float(maxi(int(row.get("sell_lot", 1)), 1))


# --- The page (ServerDialogue.board_talk) ---

# A request on the board's page: choice -1 opens it, else the index of a choice on the line last shown.
func talk(peer: int, id: String, choice: int) -> void:
	var now: int = SimTime.msec()

	if now - int(_last.get(peer, -100000)) < PACE_MSEC:
		return

	_last[peer] = now
	var t: Dictionary = _town_by_board(id)
	var at: Variant = town.items.position_of(peer) if town.items != null else null

	if t.is_empty() or at == null or str(town.items.key_of(peer)) == "":
		_pages.erase(peer)
		return

	var home: Array = t["job_board"].get("home", [])

	if home.size() < 2 or Vector2(float(home[0]) - at.x, float(home[1]) - at.z).length() > float(_bc().get("near_m", 4.0)):
		_pages.erase(peer)
		return

	var page: Dictionary = _pages.get(peer, {})

	if choice < 0 or page.is_empty() or str(page.get("id", "")) != id:
		if town.get("caravan") != null:   # the member comes with the town hooks (caravan-guard/town_hooks.patch)
			town.caravan.claim(t, peer, str(town.items.key_of(peer)))   # kept wagon-guard pay (town_caravan.gd)

		page = {"id": id, "t": str(t["id"]), "list": _entries(t), "at": -1}
		_pages[peer] = page
		_show_list(peer, t, page)
		return

	var list: Array = page["list"]

	if int(page["at"]) < 0:   # on the list: a job, a poster, or Leave
		if choice >= list.size():
			_pages.erase(peer)
			_say(peer, id, "", [], true)
			return

		page["at"] = choice
		_show_entry(peer, t, page)
		return

	var entry: Dictionary = list[int(page["at"])]
	var acts: Array = page.get("acts", [])
	var take: bool = choice >= 0 and choice < acts.size() and str(acts[choice]) == "take"   # audit M7: act only on the choice this page showed
	page["acts"] = ["back"]

	if take and str(entry.get("kind", "")) == "guard" and not town.caravan.offer(t).is_empty() and int(town.caravan.offer(t)["left"]) > 0:
		_say(peer, id, town.caravan.take(t, peer, str(town.items.key_of(peer))), ["Back to the board"], false)   # the log shows his shown name, never the key
		return

	if take and str(entry.get("kind", "")) == "crew" and not _taken(t, entry, peer):
		var cj: Dictionary = _job(t, str(entry["job"]))

		if not cj.is_empty():
			(cj["takers"] as Array).append(str(town.items.key_of(peer)))
			town._dirty = true
			_say(peer, id, "You took the job. %s" % str(_crews().get(str(cj["crew"]), {}).get("text", "")), ["Back to the board"], false)
			return

	if take and str(entry.get("kind", "")) == "contest" and contests != null:
		_say(peer, id, contests.enter(peer, t), ["Back to the board"], false)
		page["list"][int(page["at"])] = {"kind": "said"}   # the next press ("Back to the board") goes back to the list, never enters again
		return

	if take and str(entry.get("kind", "")) == "word" and not _taken(t, entry, peer):
		var job: Dictionary = _job(t, str(entry["job"]))

		if not job.is_empty():
			var key: String = str(town.items.key_of(peer))
			(job["takers"] as Array).append(key)

			if town.dialogue != null:
				town.dialogue.set_flag(key, str(job["npc"]), FLAG)

			town._dirty = true
			_say(peer, id, "You took the job. Find %s and tell them %s." % [_who(job), str(job["text"])], ["Back to the board"], false)
			return

	page["list"] = _entries(t)
	page["at"] = -1
	_show_list(peer, t, page)


func _town_by_board(id: String) -> Dictionary:
	if not id.begins_with("board:"):
		return {}

	var sid: int = int(id.substr(6))

	for t in town.towns:
		if sid != 0 and sign_of(t) == sid:
			return t

	return {}


# The page's entries in order: the jobs (crew, word, delivery; at most page_jobs and room for the rest), the contest, the island records
# (G10 slice 4, while there are any), then one Notices entry (the listed givers, the tame-horse buyer, the posters).
func _entries(t: Dictionary) -> Array:
	var out: Array = []
	var contest: bool = contests != null and contests.open_for_entry(t)
	var records: bool = _records() != ""
	var room: int = mini(int(_bc().get("page_jobs", 6)), MAX_CHOICES - 2 - int(contest) - int(records))   # the talk window shows MAX_CHOICES: contest, records, Notices and Leave keep theirs
	var order: Array = ["crew", "word", "deliver"]
	var jobs: Array = (_book(t)["jobs"] as Array).duplicate()
	jobs.sort_custom(func(a, b): return order.find(str(a["kind"])) < order.find(str(b["kind"])))

	var today: int = town._day(town._now())

	if town.get("caravan") != null and not town.caravan.offer(t).is_empty():
		out.append({"kind": "guard"})   # Caravan guard (town_caravan.gd): the ore wagon's guard job, first

	for j in jobs:
		if out.size() < room and not _stale(j, today):
			out.append({"kind": str(j["kind"]), "job": str(j["id"])})

	if contest:
		out.append({"kind": "contest"})

	if records:
		out.append({"kind": "records"})

	out.append({"kind": "notices"})
	return out


# The notices, as one text: the town's news (town_family.gd t.news: houses paid off, later weddings and births), newest first; Hob's and
# Edda's work, the tame-horse buyer when her pen has room, the posters of built buildings.
func notices(t: Dictionary, peer: int) -> Array:
	var out: Array = _news(t) + TownNotice.lines(town, t)   # the news, then the town notice (F3: every player reads what the town does and needs)

	if town.get("items") != null and town.items != null and town.items.has_method("trophy_news"):
		out.append_array(town.items.trophy_news())   # new island records of the last notice_days game days (G10 slice 4)

	for row in _bc().get("listed", []):
		out.append(str(row.get("text", "")))

	var tame: String = _tame_line(peer)

	if tame != "":
		out.append(tame)

	if contests != null:
		out.append_array(contests.notice_lines(t))   # the open contest and the last results

	if town.get("walls") != null and town.walls.get("defence") != null:
		out.append_array(town.walls.defence.board_lines(t))   # the top defenders of the wall by raids held (town_defence.gd, Defend the town)

	for w in ["temple", "inn"]:
		if str(t.get(w, {}).get("state", "")) == "built" and _bc().get("posters", {}).has(w):
			out.append(str(_bc()["posters"][w]).replace("{town}", str(t.get("name", "the town"))))

	return out


# The island records page (server_items.trophy_page, G10 slice 4): "" while there are none.
func _records() -> String:
	return str(town.items.trophy_page()) if town.get("items") != null and town.items != null and town.items.has_method("trophy_page") else ""


func _news(t: Dictionary) -> Array:
	if _family == null:
		_family = town.get("family") if town.get("family") != null else preload("res://src/stream/town_family.gd").new(town)

	return _family.news_lines(t)


# Dave 22 Dec 2026: "tame a horse for such and such for x amount reward". The beast master buys a tame horse led to her (server_beasts.sell):
# her price for this player, shown while her pen has room and her purse covers it.
func _tame_line(peer: int) -> String:
	var tc: Dictionary = _bc().get("tame", {})
	var npc: String = str(tc.get("npc", ""))
	var item: String = str(tc.get("item", ""))
	var shop = town.trade

	if npc == "" or shop == null or not shop.has_method("has_shop") or not shop.has_shop(npc) or town.items == null or town.items.table == null:
		return ""

	if shop.stock_of(npc, item) >= int(shop._rule(npc, item)[0]):
		return ""

	var price: int = shop.price_to_get(int(town.items.table.entry(item).get("value", 0)), float(shop.multipliers(peer, npc)["get"]))

	if price <= 0 or shop.purse_of(npc) < price:
		return ""

	return str(tc.get("text", "")).replace("{price}", str(price))


func _show_list(peer: int, t: Dictionary, page: Dictionary) -> void:
	var labels: Array = []

	for e in page["list"]:
		labels.append(_label(t, e))

	labels.append("Leave")
	var jobs: int = (page["list"] as Array).filter(func(e): return not str(e["kind"]) in ["notices", "records"]).size()
	_say(peer, str(page["id"]), "The job board of %s. %s" % [str(t.get("name", "the town")), "Pick a job to read it." if jobs > 0 else "No town jobs today. Read the notices."], labels, false)


func _label(t: Dictionary, e: Dictionary) -> String:
	var kind: String = str(e["kind"])

	if kind == "deliver":
		var j: Dictionary = _job(t, str(e["job"]))
		return "Wanted: %d %s" % [int(j.get("want", 0)) - int(j.get("got", 0)), str(j.get("item", "")).replace("_", " ")]

	if kind == "guard":
		return "Guard the ore wagon (%d copper)" % int(town.caravan.offer(t).get("pay", 0))

	if kind == "word":
		return "Take word to %s" % _who(_job(t, str(e["job"])))

	if kind == "crew":
		return str(_crews().get(str(_job(t, str(e["job"])).get("crew", "")), {}).get("title", "Help a town crew today"))

	if kind == "contest":
		return "Town contest"

	if kind == "records":
		return str(_bc().get("records_label", "Island records"))

	return "Notices"


func _show_entry(peer: int, t: Dictionary, page: Dictionary) -> void:
	var e: Dictionary = page["list"][int(page["at"])]
	var kind: String = str(e["kind"])
	var id: String = str(page["id"])
	page["acts"] = ["back"]   # audit M7: what each shown choice does; a page with only "Back to the board" takes nothing

	if (kind in ["deliver", "word", "crew"] and _job(t, str(e["job"])).is_empty()) or (kind == "guard" and town.caravan.offer(t).is_empty()):   # the job ended while the page was open: the list again, as it is now
		page["list"] = _entries(t)
		page["at"] = -1
		_show_list(peer, t, page)
		return

	if kind == "records":
		var text: String = _records()
		_say(peer, id, text if text != "" else str(_bc().get("records_none", "No island records yet.")), ["Back to the board"], false)
		return

	if kind == "contest" and contests != null:
		page["acts"] = ["take", "back"]
		_say(peer, id, " ".join(contests.notice_lines(t)), ["Enter the contest (%d copper)" % contests.fee(), "Back to the board"], false)
		return

	if kind == "deliver":
		var j: Dictionary = _job(t, str(e["job"]))
		var item: String = str(j.get("item", ""))
		var left: int = int(j.get("want", 0)) - int(j.get("got", 0))
		_say(peer, id, "The town needs %d %s. Nobody sells it now. Pay: about %.1f copper each. Hand it in to the Store Master." % [left, item.replace("_", " "),
			unit_value(item) * float(_bc().get("pay_mult", 1.05))], ["Back to the board"], false)
	elif kind == "guard":
		var o: Dictionary = town.caravan.offer(t)
		var text: String = "Bandits watch the road near %d, %d. Walk beside the ore wagon from the yard to the drop-off site and home. Pay: %d copper, at the yard. Guards: %s." % [
			int(o["near"][0]), int(o["near"][1]), int(o["pay"]), ", ".join(o["names"]) if not (o["names"] as Array).is_empty() else "none yet"]
		page["acts"] = ["take", "back"] if int(o["left"]) > 0 else ["back"]
		_say(peer, id, text, ["Take this job", "Back to the board"] if int(o["left"]) > 0 else ["Back to the board"], false)
	elif kind == "word":
		var j: Dictionary = _job(t, str(e["job"]))

		if _taken(t, e, peer):
			_say(peer, id, "You took this job. Find %s and tell them %s." % [_who(j), str(j.get("text", ""))], ["Back to the board"], false)
		else:
			page["acts"] = ["take", "back"]
			_say(peer, id, "Find %s and tell them %s. Pay: %d copper." % [_who(j), str(j.get("text", "")), int(j.get("reward", 0))], ["Take this job", "Back to the board"], false)
	elif kind == "crew":
		var j: Dictionary = _job(t, str(e["job"]))
		var cc: Dictionary = _crews().get(str(j.get("crew", "")), {})
		var text: String = "%s Pay: %d%% of their worth, up to %d copper today." % [str(cc.get("text", "")), roundi(float(_bc().get("crew", {}).get("pay_mult", 0.85)) * 100.0),
			int(_bc().get("crew", {}).get("cap_copper", 40))]

		if _taken(t, e, peer):
			_say(peer, id, "You took this job. " + text, ["Back to the board"], false)
		else:
			page["acts"] = ["take", "back"]
			_say(peer, id, text, ["Take this job", "Back to the board"], false)
	else:
		var lines: Array = notices(t, peer)
		_say(peer, id, "\n".join(lines) if not lines.is_empty() else "No notices today.", ["Back to the board"], false)


func _job(t: Dictionary, job_id: String) -> Dictionary:
	var today: int = town._day(town._now())

	for j in _book(t)["jobs"]:
		if str(j["id"]) == job_id and not _stale(j, today):
			return j

	return {}


# A crew job from an earlier day (the board posts at the wage pay, so not on days off or before the shift): not shown, not taken.
func _stale(j: Dictionary, today: int) -> bool:
	return str(j.get("kind", "")) == "crew" and int(j.get("day", today)) != today


func _taken(t: Dictionary, e: Dictionary, peer: int) -> bool:
	return (_job(t, str(e.get("job", ""))).get("takers", []) as Array).has(str(town.items.key_of(peer)))


func _who(j: Dictionary) -> String:
	return "%s the %s" % [str(j.get("name", "")), str(j.get("role", "")).replace("_", " ")]


func _say(peer: int, id: String, text: String, choices: Array, ends: bool) -> void:
	if town.dialogue != null and town.dialogue.send_say.is_valid():
		town.dialogue.send_say.call(peer, id, str(_bc().get("label", "Town job board")), text, "", PackedStringArray(choices), ends)


func peer_left(peer: int) -> void:
	_pages.erase(peer)
	_last.erase(peer)
