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

var _host: WeakRef   # ServerTown holds this helper: a weak link back, so the two never keep each other alive
var town:   # ServerTown
	get:
		return _host.get_ref()
var _pages: Dictionary = {}   # peer -> {"id": board talk id, "t": town id, "list": [entries], "at": -1 (the list) or the entry shown}
var _last: Dictionary = {}    # peer -> msec of the last request
var _named: Dictionary = {}   # sign id -> true: named this run (the name is not saved for a sign, so it is set again after a restart)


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
		else:
			open.append(j)

	book["jobs"] = open
	var ids: Dictionary = {}

	for j in open:
		ids[str(j["id"])] = true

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
			var rec: Dictionary = town.staff[str(who[rng.randi() % who.size()])]
			open.append({"id": "w_%d" % today, "kind": "word", "npc": str(rec["id"]), "name": str(rec.get("name", "")), "role": str(rec.get("role", "")),
				"text": str(words[rng.randi() % words.size()]), "reward": int(_bc().get("word_copper", 3)), "day": today, "takers": [], "paid": []})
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
	var at: int = maxi(choices.size() - 1, 0)   # before "Goodbye."
	var after: Array = [{"text": "Anything else?", "goto": "post"}, {"text": "Goodbye.", "goto": "bye"}]
	choices.insert(at, {"text": "I bring word from the job board.", "goto": "board_word", "if": {"flag": FLAG}})
	tree["nodes"]["board_word"] = {"text": "Thank you.", "effects": [{"board": "word"}], "choices": after}

	if role == "keeper":
		choices.insert(at, {"text": "I have goods for a board job.", "goto": "board_deliver"})
		tree["nodes"]["board_deliver"] = {"text": "Let me see.", "effects": [{"board": "deliver"}], "choices": after}

	node["choices"] = choices


# A staff member's board effect (ServerDialogue {"board": what}): what she or he says back.
func effect(peer: int, npc_id: String, what: String) -> String:
	var rec: Dictionary = town.staff.get(npc_id, {})
	var t: Dictionary = town.town_of(str(rec.get("town", "")))

	if t.is_empty() or town.items == null:
		return "Not now, friend."

	if what == "deliver":
		return _deliver(peer, t, npc_id)

	if what == "word":
		return _word(peer, t, npc_id)

	return "Not now, friend."


# The hand-in at the keeper: every open delivery job the pack holds goods for, up to what it still wants and what the funds can pay.
func _deliver(peer: int, t: Dictionary, _npc_id: String) -> String:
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

		if n >= mini(int(_bc().get("rep_min", 5)), int(j["want"])) and _rep_once(book, key, str(j["id"]), today):
			town.items.add_rep(peer, "town:%s" % str(t["id"]), 1)

	book["jobs"] = open.filter(func(j): return str(j.get("kind", "")) != "deliver" or int(j["got"]) < int(j["want"]))
	town._dirty = true

	if said.is_empty():
		return "You have nothing the board asks for. Read the board by the founding stone."

	return "Thank you. " + " ".join(said)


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


# One unit's worth: the item's value over its sell lot (items.json; value is a lot's price).
func unit_value(item: String) -> float:
	if town.items == null or town.items.table == null:
		return 0.0

	var row: Dictionary = town.items.table.entry(item)
	return float(row.get("value", 0)) / float(maxi(int(row.get("sell_lot", 1)), 1))


# --- The page (ServerDialogue.board_talk) ---

# A request on the board's page: choice -1 opens it, else the index of a choice on the line last shown.
func talk(peer: int, id: String, choice: int) -> void:
	var now: int = Time.get_ticks_msec()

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

	if choice == 0 and str(entry.get("kind", "")) == "word" and not _taken(t, entry, peer):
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


# The page's entries in order: delivery and word jobs (at most page_jobs), then the listed givers, then the posters.
func _entries(t: Dictionary) -> Array:
	var out: Array = []

	var rest: Array = []

	for row in _bc().get("listed", []):
		rest.append({"kind": "listed", "text": str(row.get("text", ""))})

	for w in ["temple", "inn"]:
		if str(t.get(w, {}).get("state", "")) == "built" and _bc().get("posters", {}).has(w):
			rest.append({"kind": "poster", "text": str(_bc()["posters"][w]).replace("{town}", str(t.get("name", "the town")))})

	var room: int = mini(int(_bc().get("page_jobs", 6)), MAX_CHOICES - 1 - rest.size())   # the talk window shows MAX_CHOICES (Leave is one)

	for j in _book(t)["jobs"]:
		if out.size() < room:
			out.append({"kind": str(j["kind"]), "job": str(j["id"])})

	out.append_array(rest.slice(0, MAX_CHOICES - 1 - out.size()))
	return out


func _show_list(peer: int, t: Dictionary, page: Dictionary) -> void:
	var labels: Array = []

	for e in page["list"]:
		labels.append(_label(t, e))

	labels.append("Leave")
	var jobs: int = (page["list"] as Array).filter(func(e): return str(e["kind"]) in ["deliver", "word"]).size()
	_say(peer, str(page["id"]), "The job board of %s. %s" % [str(t.get("name", "the town")), "Pick a job to read it." if jobs > 0 else "No town jobs today. Read the notices."], labels, false)


func _label(t: Dictionary, e: Dictionary) -> String:
	var kind: String = str(e["kind"])

	if kind == "deliver":
		var j: Dictionary = _job(t, str(e["job"]))
		return "Wanted: %d %s" % [int(j.get("want", 0)) - int(j.get("got", 0)), str(j.get("item", "")).replace("_", " ")]

	if kind == "word":
		return "Take word to %s" % _who(_job(t, str(e["job"])))

	if kind == "listed":
		return str(e["text"]).get_slice(".", 0)

	return "Notice: " + str(e["text"]).get_slice(".", 0)


func _show_entry(peer: int, t: Dictionary, page: Dictionary) -> void:
	var e: Dictionary = page["list"][int(page["at"])]
	var kind: String = str(e["kind"])
	var id: String = str(page["id"])

	if kind in ["deliver", "word"] and _job(t, str(e["job"])).is_empty():   # the job ended while the page was open: the list again, as it is now
		page["list"] = _entries(t)
		page["at"] = -1
		_show_list(peer, t, page)
		return

	if kind == "deliver":
		var j: Dictionary = _job(t, str(e["job"]))
		var item: String = str(j.get("item", ""))
		var left: int = int(j.get("want", 0)) - int(j.get("got", 0))
		_say(peer, id, "The town needs %d %s. Nobody sells it now. Pay: about %.1f copper each. Hand it in to the warehouse keeper." % [left, item.replace("_", " "),
			unit_value(item) * float(_bc().get("pay_mult", 1.05))], ["Back to the board"], false)
	elif kind == "word":
		var j: Dictionary = _job(t, str(e["job"]))

		if _taken(t, e, peer):
			_say(peer, id, "You took this job. Find %s and tell them %s." % [_who(j), str(j.get("text", ""))], ["Back to the board"], false)
		else:
			_say(peer, id, "Find %s and tell them %s. Pay: %d copper." % [_who(j), str(j.get("text", "")), int(j.get("reward", 0))], ["Take this job", "Back to the board"], false)
	else:
		_say(peer, id, str(e["text"]), ["Back to the board"], false)


func _job(t: Dictionary, job_id: String) -> Dictionary:
	for j in _book(t)["jobs"]:
		if str(j["id"]) == job_id:
			return j

	return {}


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
