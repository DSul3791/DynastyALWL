extends RefCounted

# PR-D (plan TOWN_HALL_TO_DAY21_PLAN.md in the project files, design/, E3; coordinator picks 1 Jan 2027: a player can say no to a game,
# an NPC asks at most once an evening; money stakes stay small, so a game with the town never beats a day's wage on average).
# The money rule for every table game with a townsman (inn_cards.gd Twenty-one, dice, arm wrestling; inn_games.gd a townsman who joins
# a player's dice offer). Numbers are inn_games.json "cards" "npc_rule"; on false gives the old rule (any stake his purse covers).
# - He plays only with sociability social_min (50) or more, while he sits out this evening: an inn seat (TownEvening) or the town fire.
# - The player sits (stance 2) within near_m (3 m) of him. At a dice table (inn_games) the table's own reach (npc_m) counts instead.
# - The stake is his, not the player's: stake (1 copper), stake_rich (2) when his purse holds rich_at (100) or more.
# - One game a player a townsman each evening (rec.dice_day: player key -> game day; saved with the town).
# - Only while his purse and town account hold floor (20) copper above his winter need after the stake (TownWinterSave.need; 0 when off).
#   The need counts in winter_seasons (autumn, winter: when the notice shows it). Thread pick: out of them the floor is 20 alone, as the
#   need is food.winter_days (91) of meals, more than a worker holds in his first season; with it all year no townsman would ever play.
# - Once an evening he may ask one seated player within near_m: one spoken line (ask). Saying no, or nothing, costs no liking: no code
#   here or in npc_friends touches liking for a game or a no.
# A day's wage is pay.base_copper (16). From one seat about 6 townsmen sit within 3 m: 12 copper at risk, and the even dice game (luck
# only nudges) wins about nothing on average. shortcut: a player who changes seats can play more townsmen, and arm wrestling is not even
# odds for a very strong player; each game is still 1 or 2 copper and once a night.
# A player-rule call for an LLM later: "throw dice" is the same game a player plays with a player.

const TownWinterSave := preload("res://src/stream/town_winter_save.gd")
const TownFood := preload("res://src/stream/town_food.gd")

static var _rule: Dictionary = {}


# inn_games.json "cards" "npc_rule", read once (npc_needs.observe has no dialogue; inn_cards reads its own copy, which a test can change).
static func rule_data() -> Dictionary:
	if _rule.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/inn_games.json"))
		_rule = parsed.get("cards", {}).get("npc_rule", {}) if typeof(parsed) == TYPE_DICTIONARY else {}

	return _rule


static func on(rule: Dictionary) -> bool:
	return bool(rule.get("on", false))


# The one stake he plays for tonight.
static func stake(rule: Dictionary, purse: int) -> int:
	return int(rule.get("stake_rich", 2)) if purse >= int(rule.get("rich_at", 100)) else int(rule.get("stake", 1))


static func _day(town) -> int:
	return int(town._day(town._now())) if town.has_method("_day") else 0


# True while townsman npc_id sits out this evening at the town fire (TownEvening.sat_down at the fire: out_day today, out_until not past,
# within fire_m of the founding stone). The inn seats are town.evening_seats (inn_cards.seated reads them first).
static func at_fire(town, npcs, npc_id: String) -> bool:
	var rec: Dictionary = town.staff.get(npc_id, {})

	if rec.is_empty() or not town.has_method("_now") or int(rec.get("out_day", -1)) != _day(town) or float(rec.get("out_until", 0.0)) < float(town._now()):
		return false

	var t: Dictionary = town.town_of(str(rec.get("town", "")))
	var npc: Dictionary = npcs.npcs.get(npc_id, {}) if npcs != null else {}

	if not t.has("centre") or npc.is_empty():
		return false

	var stone: Array = t["centre"]["stone"]
	var ring: float = float(town.cfg.get("day", {}).get("fire_ring_m", 4.0)) + 4.0   # rings 4, 5.2, 6.4 and 7.6 m out (fire_spot: nine a ring, the next 1.2 m further)
	return Vector2(npc["pos"].x - float(stone[0]), npc["pos"].z - float(stone[1])).length() <= ring


static func played(town, npc_id: String, key: String) -> bool:
	return int(town.staff.get(npc_id, {}).get("dice_day", {}).get(key, -1)) == _day(town)


# After a game: this player's one game with him tonight is played. Older days are dropped.
static func note_game(town, npc_id: String, key: String) -> void:
	var rec: Dictionary = town.staff.get(npc_id, {})

	if rec.is_empty():
		return

	var day: int = _day(town)
	var book: Dictionary = {}

	for k in rec.get("dice_day", {}):
		if int(rec["dice_day"][k]) == day:
			book[k] = day

	book[key] = day
	rec["dice_day"] = book
	town._dirty = true


# Why he will not play this player for `stake` now, as his line; "" when he will. seat false: the player's seat is not checked (inn_games
# checks the table's own reach). The seat test reads the player's stance (2 = seated) and position (ServerItems).
static func why_not(rule: Dictionary, town, npcs, items, peer: int, npc_id: String, amount: int, seat: bool = true) -> String:
	if not on(rule):
		return ""

	var rec: Dictionary = town.staff.get(npc_id, {})
	var lines: Dictionary = rule.get("lines", {})

	if int(rec.get("traits", {}).get("sociability", 50)) < int(rule.get("social_min", 50)):
		return str(lines.get("shy", "Not tonight, friend. I keep to my own meal."))

	if seat and not _seated_near(rule, npcs, items, peer, npc_id):
		return str(lines.get("sit", "Sit down by me first, friend, and we can throw."))

	if amount > stake(rule, int(rec.get("purse", 0))) or amount < 1:   # his one stake or less (a table offer of 1 copper suits a rich townsman too)
		return str(lines.get("stake", "I play for %d copper, friend, no more.")) % stake(rule, int(rec.get("purse", 0)))

	if played(town, npc_id, str(items.key_of(peer))):
		return str(lines.get("once", "One game a night with a friend. Tomorrow, maybe."))

	var t: Dictionary = town.town_of(str(rec.get("town", ""))) if town.has_method("town_of") else {}
	var need: int = TownWinterSave.need(town, t, rec) if not t.is_empty() and (rule.get("winter_seasons", ["autumn", "winter"]) as Array).has(TownFood.season(town, t)) else 0   # thread pick: the whole winter need is 91 days of meals, more than a new worker holds, so it counts from autumn (as the notice)

	if TownWinterSave.money(rec) - amount < need + int(rule.get("floor", 20)) or int(rec.get("purse", 0)) < amount:
		return str(lines.get("winter", "I keep my coin for the winter, friend."))

	return ""


static func _seated_near(rule: Dictionary, npcs, items, peer: int, npc_id: String) -> bool:
	var stance: Variant = items.get("_stance")
	var p: Variant = items.position_of(peer)
	var npc: Dictionary = npcs.npcs.get(npc_id, {}) if npcs != null else {}

	if not stance is Dictionary or int((stance as Dictionary).get(peer, 0)) != 2 or not p is Vector3 or npc.is_empty():
		return false

	return Vector2(p.x - npc["pos"].x, p.z - npc["pos"].z).length() <= float(rule.get("near_m", 3.0))


# Once an evening (rec.dice_ask = game day) a townsman out at the inn or the fire asks one seated player within near_m who he would play.
# npc_needs.observe calls it with the seated look. seated_now: he holds an inn seat or sits at the fire (the caller knows).
static func ask(rule: Dictionary, town, rec: Dictionary) -> void:
	var items = town.get("items")
	var npcs = town.get("npcs")
	var id: String = str(rec.get("id", ""))

	if not on(rule) or not bool(rule.get("ask", true)) or items == null or npcs == null or not items.has_method("peer_ids") or int(rec.get("dice_ask", -1)) == _day(town):
		return

	if int(rec.get("out_day", -1)) != _day(town) or float(rec.get("out_until", 0.0)) < float(town._now()) or str(rec.get("role", "")) in rule.get("no_ask_roles", ["guard", "temple_keeper", "innkeeper"]):
		return   # only out tonight (TownEvening.sat_down sets both, in the evening, at the inn or the fire); not a role whose talk has no game

	var amount: int = stake(rule, int(rec.get("purse", 0)))

	for peer in items.peer_ids():
		if why_not(rule, town, npcs, items, int(peer), id, amount) != "":
			continue

		rec["dice_ask"] = _day(town)
		town._dirty = true
		var line: String = str(rule.get("lines", {}).get("ask", "A throw of dice, friend? %d copper. Ask me for a game if you like.")) % amount
		items._say(int(peer), "%s: %s" % [str(rec.get("name", "")), line])
		return
