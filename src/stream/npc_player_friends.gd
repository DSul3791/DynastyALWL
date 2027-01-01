extends RefCounted

# PR-C (TOWN_HALL_TO_DAY21_PLAN.md E5, E6; coordinator 1 Jan 2027): players become NPC friends as NPCs do (npc_friends.gd).
# - Company (E5): a staff member seated at the fire or the inn likes each player who sits (stance 2) within players.company_m of him
#   players.company_h more a game hour (+1), at most players.day_max (+5) a day from company.
# - A food gift (E6): "Have some of my food." (after "How are you today?", which every player now sees) gives a seated NPC food from the pack worth players.gift_kcal (200) or more: once a game day for each NPC,
#   from any player. He eats it: his food need fills by the kcal (players.kcal_a_point), and he likes the giver players.gift_pts (+3) more.
#   Never a food that harms (Dave, via the coordinator): not rotten, not a food that must be cooked (raw meat, fish, unripe fruit: the
#   cooking raw_sick rows), not medicine, not stale past players.fresh_min. He refuses when he is full (food need players.full_at or more).
# - rec.players: {character key: [liking 0-100, last day met, company points today, that day]}. It fades 1 a day apart, never below FLOOR,
#   as npc_friends fade. Kept apart from rec.known, so a player never pushes an NPC friend out of MOST.
# Player-rule calls only: a seat, a hand-over from the pack and a spoken line; an LLM can later drive the same calls.
# shortcut: the larder's daily meal charge (TownFood.eat_day) does not fall by a gift's kcal; the gift fills the need only (plan E6 said both).

const Inventory := preload("res://src/shared/inventory.gd")   # HOTBAR_KEYS
const VitalsRules := preload("res://src/shared/vitals_rules.gd")
const FLOOR := 10.0
const START := 30.0


static var _cfg: Dictionary = {}


# needs.json "players" (read here, not through npc_needs.gd, which preloads this file: how() loads npc_needs at call time, so no preload cycle).
static func cfg() -> Dictionary:
	if _cfg.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/needs.json"))
		_cfg = parsed.get("players", {}) if parsed is Dictionary else {}

	return _cfg


static func _row(rec: Dictionary, key: String, day: int) -> Array:
	var p: Dictionary = rec.get("players", {}) if rec.get("players") is Dictionary else {}

	if not p.has(key):
		p[key] = [START, day, 0.0, day]

	var row: Array = p[key]

	if int(row[1]) < day:
		row[0] = maxf(float(row[0]) - float(day - int(row[1])), FLOOR)   # apart since the last meeting: 1 a day

	if int(row[3]) != day:
		row[2] = 0.0
		row[3] = day

	row[1] = day
	rec["players"] = p
	return row


# His liking of the player with this character key (0 when they never met); with today's day, less the days apart since (the fade).
static func liking(rec: Dictionary, key: String, day: int = -1) -> float:
	var p: Variant = rec.get("players")

	if not p is Dictionary or not p.has(key):
		return 0.0

	var row: Array = p[key]
	return maxf(float(row[0]) - float(maxi(day - int(row[1]), 0)), FLOOR) if day >= 0 else float(row[0])


# One seated look (npc_needs.observe): each player seated within company_m of him adds liking for dt_h game hours.
static func company(town, rec: Dictionary, dt_h: float) -> void:
	var items = town.get("items")   # get: test towns may have no items or npcs (test_npc_needs)

	if items == null or town.get("npcs") == null or not items.has_method("peer_ids") or not (town.npcs.npcs as Dictionary).has(str(rec.get("id", ""))):
		return

	var at: Vector3 = town.npcs.npcs[str(rec["id"])]["pos"]
	var stance: Variant = items.get("_stance")
	var c: Dictionary = cfg()
	var day: int = town._day(town._now())

	for peer in items.peer_ids():
		var p: Variant = items.position_of(int(peer))
		var key: String = str(items.key_of(int(peer)))

		if key == "" or not p is Vector3 or not stance is Dictionary or int(stance.get(peer, 0)) != 2:
			continue

		if (p as Vector3).distance_to(at) > float(c.get("company_m", 2.0)):
			continue

		var row: Array = _row(rec, key, day)
		var add: float = minf(dt_h * float(c.get("company_h", 1.0)), float(c.get("day_max", 5.0)) - float(row[2]))

		if add > 0.0:
			row[2] = float(row[2]) + add
			row[0] = minf(float(row[0]) + add, 100.0)


# True when this food is safe to give: it feeds, needs no cooking, is not rotten, not poisonous, not medicine, not stale past fresh_min.
static func safe(items, number: int, wear: int) -> bool:
	var table = items.table
	var id: String = str(table.id_of(number))
	var spoil: Dictionary = table.spoilage() if table.has_method("spoilage") else {}

	if id == "" or id == str(spoil.get("rotten_item", "rotten_food")) or (items.get("_unfit") is Dictionary and items._unfit.has(id)):
		return false   # rotten food; a poisonous plant's yield (wolfsbane roots have kcal). Not kind "food" only: berries, nuts and roots are material

	if VitalsRules.food_value(id, items._vitals_cfg) <= 0 or not VitalsRules.medicine(id, items._vitals_cfg).is_empty():
		return false

	if items.has_method("_raw_hours") and float(items._raw_hours(id)) > 0.0:
		return false   # raw meat or fish, unripe fruit, crab apples: they make the eater sick (_raw_sickness)

	return not table.has_method("freshness") or float(table.freshness(number, wear)) >= float(cfg().get("fresh_min", 0.25))


# The pack slot and count to give: the first safe stack (past the hotbar first, as InnFeast.food_slot; never a favourite) that holds
# gift_kcal; [-1, 0] none.
static func pick(items, inv) -> Array:
	if inv == null:
		return [-1, 0]

	var n: int = inv.numbers.size()
	var want: int = int(cfg().get("gift_kcal", 200))

	for k in n:
		var i: int = (k + Inventory.HOTBAR_KEYS) % n

		if int(inv.numbers[i]) == 0 or int(inv.counts[i]) <= 0 or inv.maturing_at(i) or inv.is_fav(i) or not safe(items, int(inv.numbers[i]), int(inv.wear[i])):
			continue

		var kcal: int = VitalsRules.food_value(str(items.table.id_of(int(inv.numbers[i]))), items._vitals_cfg)
		var count: int = ceili(float(want) / float(kcal))

		if count <= int(inv.counts[i]):
			return [i, count]

	return [-1, 0]


# First-hour review cure 1 (town-health/FIRST_HOUR.md): once per character, a player within players.hint_m of the town manager hears one
# inner-voice thought (kind hint_guide, so the Hints switch mutes it) that there is a town and who runs it; it promises pay only while the
# town has coin over its buy reserve. After the hello. No goal: a player with no town near never hears it, and the survival goals keep their order.
static func town_hint(town, rec: Dictionary) -> void:
	var items = town.get("items")

	if str(rec.get("role", "")) != "manager" or items == null or not items.has_method("_goal_state_of") or town.get("npcs") == null or not (town.npcs.npcs as Dictionary).has(str(rec.get("id", ""))):
		return

	var at: Vector3 = town.npcs.npcs[str(rec["id"])]["pos"]
	var t: Dictionary = town.town_of(str(rec.get("town", "")))
	var c: Dictionary = cfg()
	var lines: Dictionary = c.get("lines", {})

	for peer in items.peer_ids():
		var p: Variant = items.position_of(int(peer))

		if not p is Vector3 or (p as Vector3).distance_to(at) > float(c.get("hint_m", 30.0)):
			continue

		var st: Dictionary = items._goal_state_of(int(peer))

		if st.is_empty() or not st.get("hints_seen") is Dictionary or not st["hints_seen"].has("inner_voice_hello") or st["hints_seen"].has("town_near"):
			continue

		# Not over the last hello line (the client shows one thought at a time), and not to a sleeping player (the guide waits too).
		if Time.get_unix_time_from_system() - float(st["hints_seen"]["inner_voice_hello"]) < float(c.get("hint_after_hello_s", 30.0)) or (items.get("_asleep") is Dictionary and (items._asleep as Dictionary).has(int(peer))):
			continue

		if items.get("_voice_at") is Dictionary and items.has_method("_guide_now") and float(items._guide_now()) - float((items._voice_at as Dictionary).get(int(peer), -1.0e9)) < float(c.get("hint_gap_s", 12.0)):
			continue   # another thought (a "new features" line) went out just now: not over it

		st["hints_seen"]["town_near"] = Time.get_unix_time_from_system()   # saved with the character: once ever
		items._dirty = true
		var paid: bool = false   # he buys stone or logs today, with coin for them (Tom's own "What does the town need?" rules)

		if town.get("board") != null and town.board.get("yard_buy") != null and town.has_method("_buy_reserve"):
			var w: Dictionary = town.board.yard_buy.wants(t)
			paid = int(t.get("funds_copper", 0)) - int(town._buy_reserve(t)) > 0 and int(w.get("log", 0)) + int(w.get("stone", 0)) > 0

		items._send_thought(int(peer), str(lines.get("town_pay" if paid else "town", "There's a town here. I could ask %s, its manager, what the town needs.")) % str(rec.get("name", "the manager")), "hint_guide")


# "How are you today?" for every player (town_board.gd effect "how"): his needs in a word (npc_needs.how_are_you), and a player he likes
# players.friend_at (60) or more is greeted by name first.
static func how(town, peer: int, npc_id: String) -> String:
	var rec: Dictionary = town.staff.get(npc_id, {})

	if rec.is_empty():
		return "Good, thank you."

	var said: String = load("res://src/stream/npc_needs.gd").how_are_you(rec, town)   # load, not preload: npc_needs.gd preloads this file
	var key: String = str(town.items.key_of(peer)) if town.items != null else ""

	if key != "" and liking(rec, key, town._day(town._now())) >= float(cfg().get("friend_at", 60.0)):
		said = str(cfg().get("lines", {}).get("friend", "Good to see you, %s.")) % str(town.items._shown_name(peer)) + " " + said

	return said


# "Have some of my food." (town_board.gd effect "share"): what he says back.
static func share(town, peer: int, npc_id: String) -> String:
	var rec: Dictionary = town.staff.get(npc_id, {})
	var items = town.items
	var c: Dictionary = cfg()
	var lines: Dictionary = c.get("lines", {})
	var day: int = town._day(town._now())

	if rec.is_empty() or items == null:
		return "Not now, friend."

	var sat: Variant = rec.get("sat")

	if not sat is Array or town._now() - float(sat[0]) > 1200.0:
		return str(lines.get("busy", "Thank you, but I eat with the others in the evening. Come and sit with us then."))   # plan E6: a seated NPC

	if int(rec.get("gift_day", -1)) == day:
		return str(lines.get("had", "Someone shared food with me today already. Thank you all the same."))

	var n: Dictionary = rec.get("needs", {}) if rec.get("needs") is Dictionary else {}

	if float(n.get("food", 80.0)) >= float(c.get("full_at", 80.0)):
		return str(lines.get("full", "Thank you, but I am full. Keep it for yourself."))

	var inv = items.inventory_of(peer)
	var got: Array = pick(items, inv)

	if int(got[0]) < 0:
		return str(lines.get("none", "That is kind, but you have nothing filling that is safe to eat."))

	var before: Array = items._snapshot(inv)
	var took: Dictionary = inv.take_from_slot(int(got[0]), int(got[1]))
	items._send_changes(peer, inv, before)
	var id: String = str(items.table.id_of(int(took.get("number", 0))))
	var kcal: int = VitalsRules.food_value(id, items._vitals_cfg) * int(took.get("count", 0))

	if "_dirty" in items:
		items._dirty = true

	rec["needs"] = n
	n["food"] = clampf(float(n.get("food", 80.0)) + float(kcal) / float(c.get("kcal_a_point", 20.0)), 0.0, 100.0)
	rec["gift_day"] = day
	var key: String = str(items.key_of(peer))

	if key != "":
		var row: Array = _row(rec, key, day)
		row[0] = minf(float(row[0]) + float(c.get("gift_pts", 3.0)), 100.0)

	var t: Dictionary = town.town_of(str(rec.get("town", "")))
	t["gifts_shared"] = int(t.get("gifts_shared", 0)) + 1   # the daily log counter (plan: each PR adds its own)
	town._dirty = true
	return str(lines.get("thanks", "Thank you, %s. That is kind of you.")) % str(items._shown_name(peer))
