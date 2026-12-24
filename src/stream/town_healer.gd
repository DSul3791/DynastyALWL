extends RefCounted
# The healer's rounds (design /mnt/project-files/design/HEALER_PLAN.md, 22 Dec 2026; numbers in data/npcs/healer.json, open to Dave).
# - Once a game day (the wage pay, server_town.gd), once the town's temple stands, each town staff member may fall sick: fever, stomach or wound. At most
#   most_base + staff / per_staff are sick at once. A sick person sits on their bed and does not work or trade.
# - A player talks to a sick person (E): they say what they need. The player gives one dose of a cure from the pack. A dose counts 1,
#   or 2 from Cooking 49; cure_points cure. Doses to one person are cup_gap_h game hours apart. Each dose practises Cooking and adds
#   rep_a_dose standing with that person (word reaches the town through add_rep).
# - On the cure the town funds pay pay_copper, split by the doses each player gave; empty funds pay nothing. The curer gains temple standing
#   once a game day. Nobody gets help: well after alone_days game days. Nobody dies of it.
# - The temple keeper (town_temple.gd "sick") answers "Is anyone sick?" with list_text. Sickness starts once the temple stands.
# - Slice 2: Inspect on a sick person shows "(sick: fever)" and, from Cooking 24, the cure (the roster's sick tag, server_npcs.gd roster,
#   client npc_inspect.gd). The board's Notices say who tended whom, and name a new town healer (town_family.gd add_news). The keeper
#   greets a healer (Cooking 74 and 10 cures in that town) before the list.
# Saved in the town: t.sick = {npc id: {"kind", "day", "dose": {character key: points}, "last_s"}}, t.healer_book = {character key: cures}.

const CFG_PATH := "res://data/npcs/healer.json"

var _host: WeakRef   # ServerTown holds this helper: a weak link back
var town:   # ServerTown
	get:
		return _host.get_ref()
var cfg: Dictionary = {}
var roll: Callable = Callable()   # () -> 0..1; tests set it. Default randf
var _offers: Dictionary = {}       # peer -> {"npc", "items"}: the cures shown when the talk opened (a choice reads this, never the pack now)
var _pass: Dictionary = {}         # peer -> npc id: "Something else." chosen; their next talk opens the normal tree (board word, goods, crew help)


func _init(host) -> void:
	_host = weakref(host)
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CFG_PATH))
	cfg = parsed if parsed is Dictionary else {}


func _roll() -> float:
	return float(roll.call()) if roll.is_valid() else randf()   # luck-exempt: the town's own sickness, no player's outcome


# The kind this staff member is sick with, "" when well.
func sick_kind(npc_id: String) -> String:
	var rec: Dictionary = town.staff.get(npc_id, {})

	if rec.is_empty():
		return ""

	var t: Dictionary = town.town_of(str(rec.get("town", "")))
	var row: Dictionary = t.get("sick", {}).get(npc_id, {})

	if not row.is_empty() and town._day(town._now()) - int(row.get("day", 0)) >= int(cfg.get("alone_days", 3)):
		(t["sick"] as Dictionary).erase(npc_id)   # well alone on time, also when no wage day came between (days off)
		town._dirty = true
		sync_tags(t)
		return ""

	return str(row.get("kind", ""))


# Once a game day, at the wage pay: the long sick get well alone, then new sickness, up to the town's most.
func day(t: Dictionary) -> void:
	if cfg.is_empty():
		return

	var sick: Dictionary = t.get("sick", {})
	var today: int = town._day(town._now())

	for id in sick.keys():
		if not town.staff.has(str(id)) or today - int(sick[id].get("day", today)) >= int(cfg.get("alone_days", 3)):
			if town.staff.has(str(id)):
				town._log(t, "%s is well again" % str(town.staff[str(id)].get("name", id)))

			sick.erase(id)

	if str(t.get("temple", {}).get("state", "")) != "built":
		if not sick.is_empty():
			t["sick"] = sick

		return   # sickness comes once the temple stands: its keeper hands out the list (a hamlet's town has none yet)

	var people: Array = (t.get("staff", []) as Array).filter(func(id): return not str(town.staff.get(str(id), {}).get("role", "")) in cfg.get("exempt", []))
	var most: int = int(cfg.get("most_base", 1)) + floori(float(people.size()) / float(maxi(int(cfg.get("per_staff", 6)), 1)))
	var kinds: Array = (cfg.get("kinds", {}) as Dictionary).keys()

	for id in people:
		if sick.size() >= most:
			break

		if sick.has(str(id)) or _roll() >= float(cfg.get("chance", 0.08)):
			continue

		var kind: String = str(kinds[mini(floori(_roll() * kinds.size()), kinds.size() - 1)])
		sick[str(id)] = {"kind": kind, "day": today, "dose": {}, "last_s": -1.0e9}
		town._log(t, "%s is sick with %s" % [str(town.staff[str(id)].get("name", id)), str(cfg["kinds"][kind].get("name", kind))])
		_news(t, str(cfg.get("news_sick", "%s is sick with %s.")) % [str(town.staff[str(id)].get("name", id)), str(cfg["kinds"][kind].get("name", kind))])

	if not sick.is_empty() or t.has("sick"):
		t["sick"] = sick

	town._dirty = true
	sync_tags(t)


# What Inspect shows on each town staff member: "tag|cure or cure" while sick, else "". Kept on the walking NPC (server_npcs.gd roster row 8);
# every client hears the roster again only when a tag changed (a few times a game day at most). After a server restart the tags come back
# at the next game day (shortcut: no tag for up to one game day after a restart).
func sync_tags(t: Dictionary) -> void:
	if town.get("npcs") == null or town.npcs == null:
		return

	var sick: Dictionary = t.get("sick", {})
	var changed: bool = false

	for id in t.get("staff", []):
		var npc: Dictionary = (town.npcs.npcs as Dictionary).get(str(id), {})

		if npc.is_empty():
			continue

		var tag: String = ""

		if sick.has(str(id)):
			var kind: Dictionary = cfg.get("kinds", {}).get(str(sick[str(id)].get("kind", "")), {})
			tag = "%s|%s" % [str(kind.get("tag", "")), " or ".join(_cure_names(kind))]

		if str(npc.get("sick", "")) != tag:
			npc["sick"] = tag
			changed = true

	if changed and town.get("roster_changed") != null and (town.roster_changed as Callable).is_valid():
		town.roster_changed.call()


func _cure_names(kind: Dictionary) -> Array:
	return (kind.get("cures", []) as Array).map(func(c): return town.items.table.name_of(town.items.table.number_of(str(c))) if town.items != null else str(c))


# The keeper's answer to "Is anyone sick?": who, where and what they need. A healer (`peer`) is greeted first.
func list_text(t: Dictionary, peer: int = -1) -> String:
	var sick: Dictionary = t.get("sick", {})
	var hello: String = healer_greeting(peer, t) if peer >= 0 else ""
	var first: String = "" if hello == "" else hello + "\n"

	if sick.is_empty():
		return first + str(cfg.get("say_list_none", "Nobody is sick today."))

	var lines: Array = [first + str(cfg.get("say_list_head", "These people are sick:"))]

	for id in sick:
		var rec: Dictionary = town.staff.get(str(id), {})
		var kind: Dictionary = cfg.get("kinds", {}).get(str(sick[id]["kind"]), {})
		var cures: Array = _cure_names(kind)
		lines.append("%s the %s has %s. Bring %s." % [str(rec.get("name", id)), str(rec.get("role", "worker")).replace("_", " "), str(kind.get("name", "")), " or ".join(cures)])

	return "\n".join(lines)


# The keeper's greeting to a healer: "" for anyone else.
func healer_greeting(peer: int, t: Dictionary) -> String:
	return str(cfg.get("say_healer", "")) if is_healer(peer, t) else ""


# The healer title: Cooking 74 and 10 cures in this town (healer.json title).
func is_healer(peer: int, t: Dictionary) -> bool:
	var key: String = str(town.items.key_of(peer)) if town.items != null else ""
	var title: Dictionary = cfg.get("title", {})
	return key != "" and int(t.get("healer_book", {}).get(key, 0)) >= int(title.get("cures", 10)) and town.items.working_level(peer, "cooking") >= float(title.get("cooking", 74))


# Talk with a sick person (server_dialogue.gd sick_talk). choice < 0 opens: they say what they need, with a choice per cure in the pack,
# "Something else." and Goodbye. A choice reads the list shown when the talk opened. {} when this NPC is not sick, when the open talk is not
# this list (a normal talk left open), or after "Something else." (the normal talk goes on: board word, goods, crew help).
func talk(peer: int, npc_id: String, choice: int) -> Dictionary:
	if choice < 0:
		_offers.erase(peer)

		if str(_pass.get(peer, "")) == npc_id:
			_pass.erase(peer)
			return {}

	var kind_id: String = sick_kind(npc_id)

	if kind_id == "" or town.items == null:
		_offers.erase(peer)
		return {}

	var kind: Dictionary = cfg["kinds"][kind_id]

	if choice >= 0:
		var offer: Dictionary = _offers.get(peer, {})
		_offers.erase(peer)

		if offer.is_empty() or str(offer["npc"]) != npc_id:
			return {}

		var shown: Array = offer["items"]

		if choice < shown.size():
			return {"text": give(peer, npc_id, str(shown[choice])), "choices": [], "end": true}

		if choice == shown.size():
			_pass[peer] = npc_id
			return {"text": "Yes? Ask me, then.", "choices": [], "end": true}

		return {"text": "", "choices": [], "end": true}

	var have: Array = (kind.get("cures", []) as Array).filter(func(c): return town.items.count_fill_for(peer, str(c)) > 0)
	_offers[peer] = {"npc": npc_id, "items": have}
	var choices: Array = have.map(func(c): return (str(kind.get("give", "%s")) % town.items.table.name_of(town.items.table.number_of(str(c)))) if str(kind.get("give", "")).contains("%s") else str(kind.get("give", "")))
	choices.append("Something else.")
	choices.append("Goodbye.")
	return {"text": str(kind.get("ask", "")) + ("" if not have.is_empty() else " " + str(cfg.get("say_none", ""))), "choices": choices, "end": false}


func peer_left(peer: int) -> void:
	_offers.erase(peer)
	_pass.erase(peer)


# One dose of `item_id` from the player's pack to the sick person. What the person says.
func give(peer: int, npc_id: String, item_id: String) -> String:
	var rec: Dictionary = town.staff.get(npc_id, {})
	var t: Dictionary = town.town_of(str(rec.get("town", "")))
	var row: Dictionary = t.get("sick", {}).get(npc_id, {})
	var items = town.items
	var key: String = str(items.key_of(peer))

	if row.is_empty() or key == "":
		return ""

	if not (cfg["kinds"][str(row["kind"])].get("cures", []) as Array).has(item_id) or items.count_fill_for(peer, item_id) <= 0:
		return str(cfg.get("say_none", ""))

	if town._now() - float(row.get("last_s", -1.0e9)) < float(cfg.get("cup_gap_h", 1.2)) * 3600.0:
		return str(cfg.get("say_wait", ""))

	if not items.take(peer, items.table.number_of(item_id), 1):
		return str(cfg.get("say_none", ""))

	var points: int = 1

	for step in cfg.get("strength", [[0, 1]]):
		if items.working_level(peer, "cooking") >= float(step[0]):
			points = int(step[1])

	row["last_s"] = town._now()
	row["dose"][key] = int(row["dose"].get(key, 0)) + points
	items.practice(peer, "cook")
	items.add_rep(peer, npc_id, int(cfg.get("rep_a_dose", 1)))
	town._dirty = true
	var total: int = 0

	for k in row["dose"]:
		total += int(row["dose"][k])

	if total < int(cfg.get("cure_points", 2)):
		return str(cfg.get("say_dose", ""))

	return _cure(peer, t, npc_id, row, total)


# The cure: the person is well, the town funds pay by doses given, the curer counts a cure and gains temple standing once a day.
func _cure(peer: int, t: Dictionary, npc_id: String, row: Dictionary, total: int) -> String:
	var items = town.items
	var pay: int = mini(int(cfg.get("pay_copper", 12)), int(t.get("funds_copper", 0)))
	var paid_here: int = 0

	(t["sick"] as Dictionary).erase(npc_id)

	for key in row["dose"]:
		var share: int = floori(float(pay) * float(row["dose"][key]) / float(maxi(total, 1)))

		if share <= 0:
			continue

		for p in _peers_of(str(key)):
			items.add_coins(p, share, "healer")
			t["funds_copper"] = int(t["funds_copper"]) - share

			if p == peer:
				paid_here = share

			break

	var book: Dictionary = t.get("healer_book", {})
	var key_me: String = str(items.key_of(peer))
	book[key_me] = int(book.get(key_me, 0)) + 1
	t["healer_book"] = book

	if int(t.get("temple_book", {}).get(key_me, {}).get("heal_day", -1)) != town._day(town._now()):
		var temple_book: Dictionary = t.get("temple_book", {})
		var temple_row: Dictionary = temple_book.get(key_me, {})
		temple_row["heal_day"] = town._day(town._now())
		temple_book[key_me] = temple_row
		t["temple_book"] = temple_book
		items.add_group_rep(peer, "temple:" + str(t["id"]), int(cfg.get("rep_temple", 1)))

	var person: String = str(town.staff.get(npc_id, {}).get("name", npc_id))
	town._log(t, "a healer made %s well" % person)
	town._dirty = true
	sync_tags(t)
	var me: String = str(items._shown_name(peer)) if items.has_method("_shown_name") else "A traveller"
	_news(t, str(cfg.get("news_tended", "%s tended %s.")) % [me, person])

	if is_healer(peer, t) and not (t.get("healer_named", {}) as Dictionary).has(key_me):   # once: the board names the new town healer
		var named: Dictionary = t.get("healer_named", {})
		named[key_me] = true
		t["healer_named"] = named
		_news(t, str(cfg.get("news_healer", "%s is the town healer.")) % me)

	if paid_here > 0:
		return str(cfg.get("say_cured", "")) % items._coin_words(paid_here)

	return str(cfg.get("say_cured_free", ""))


func _news(t: Dictionary, text: String) -> void:
	if town.get("family") != null:
		town.family.add_news(t, text)   # the job board's Notices (town_board.gd), newest first


# The peers playing this character now (one, or none when they left before the cure).
func _peers_of(key: String) -> Array:
	var out: Array = []

	for p in town.items._peer_key:
		if str(town.items._peer_key[p]) == key:
			out.append(p)

	return out
