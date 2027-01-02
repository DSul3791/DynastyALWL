extends RefCounted

# The server side of talking to an NPC (items/NPC_DESIGN.md steps B): checks range and pace, asks the provider for the line,
# applies the line's effects itself (flags, items) and keeps each player's flags with each NPC. Step C puts a Router with a
# health breaker between this and the providers; until an AI provider exists it only ever has the static one.

const StaticProvider := preload("res://src/stream/static_provider.gd")
const Router := preload("res://src/stream/dialogue_router.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")   # _write_file and restore_missing: whole-file saves (a hard stop never tears one)
const SkillWeb := preload("res://src/shared/skill_web.gd")   # NOT_READY: a trainer's "not ready yet"
const BanditsScript := preload("res://src/stream/server_bandits.gd")   # way_words: "about 1.5 km north" (inn_rumour)
const InnGamesScript := preload("res://src/stream/inn_games.gd")   # dice between players at a table ("dice:<table id>" pages)
const InnFeastScript := preload("res://src/stream/inn_feast.gd")   # the Midwinter Feast at the inn (effect inn_feast)
const InnWeekScript := preload("res://src/stream/inn_week.gd")   # the week's winners at the inn's tables (effect inn_week)
const InnCardsScript := preload("res://src/stream/inn_cards.gd")   # Twenty-one and dice with a townsman seated at the inn (effect table_game)

const TALK_RANGE_M := 4.5
const PACE_MSEC := 250
const MAX_FLAGS := 64
const MAX_GIVE := 5
const MAX_STAKE := 10   # the most copper one dice game at the inn can win or lose (inn_dice)
const DICE_PER_DAY := 20   # dice games one player may play a game day (inn_dice): luck tilts the throw, so the inn stops a lucky player

var items                   # ServerItems: positions, keys and the pack
var npcs                    # ServerNpcs
var provider                # the Router (a DialogueProvider) in front of the static provider and, later, an AI provider
var router
var trade                    # ServerTrade: {"open_shop": true} opens the NPC's shop
var amends: Callable         # (peer, npc id, what) -> what the town manager says: {"amends": "quote"} names the price, {"amends": "pay"} pays it (TownStanding.amends, G7 slice 3)
var amends_owed: Callable    # (peer, npc id) -> true while the player owes this NPC's town amends (condition amends_owed)
var news: Callable           # (peer, npc id) -> the town news line this townsperson adds after its greeting, "" for none (TownStanding.news_line, G7 slice 5)
var friend_gift: Callable    # (peer, npc id) -> what a Friend says: {"friend_gift": true} gives the day's gift (TownStanding.gift, G7 slice 4)
var friend_gift_ready: Callable   # (peer, npc id) -> true while that Friend has a gift for the player today (condition friend_gift_ready)
var inn_room: Callable       # (peer, npc id) -> what the innkeeper says: {"inn_room": true} rents a bed at the town's inn (ServerTown.inn_room)
var deposit: Callable        # (peer, npc id) -> what the Store Master says: {"deposit": true} buys the player's goods in the drop-off (town_deposit.gd deal)
var temple: Callable         # (peer, npc id, what) -> what the temple keeper says: {"temple": "meal" or "give"} (town_temple.gd talk)
var sick_talk: Callable      # (peer, npc id, choice) -> {"text", "choices", "end"} while that town person is sick, else {} (town_healer.gd talk)
var board_talk: Callable     # (peer, "board:<sign id>", choice): the town job board's page (town_board.gd talk); it sends its own lines
var board_effect: Callable   # (peer, npc id, what) -> what a staff member says: {"board": "deliver" or "word"} (town_board.gd effect)
var lost_word: Callable      # (key, post) -> a man lost from this town, said first at the inn (server_lost.gd word_at); "" = none
var family: Callable   # (peer, npc id, what) -> what a staff member says: {"family": "talk" or "gift"} (town_family.gd effect, NPC families F3)
var _line_over: String = ""  # an effect's own answer, said in place of the node's text (_apply)
var _rumours: Dictionary = {}   # town.json inn_staff.rumours, read once (inn_rumour)
var dice_rng: RandomNumberGenerator = RandomNumberGenerator.new()   # the inn's dice (inn_dice); a test seeds it
var inn_feast = InnFeastScript.new()   # the Midwinter Feast: a dish for the table, a hot plate back (inn_feast.gd)
var inn_games = InnGamesScript.new()   # dice between players at a table: its own pages in the talk window (inn_games.gd)
var inn_week = InnWeekScript.new()   # the week's winners at the tables, saved in dice_week.json (inn_week.gd)
var inn_cards = InnCardsScript.new()   # table games with a seated townsman: its own pages in his talk window (inn_cards.gd)
var town = null             # ServerTown (evening seats, staff purses) for inn_cards; terrain_server wires it, may be null
var _own_page: bool = false   # an effect sent its own page (table_game): the node line is not sent
var _dice_games: Dictionary = {}   # player key -> [game day, games played that day] (inn_dice; not saved)
var hour_now: Callable
var send_say: Callable      # (peer, npc_id, name, text, voice_id, choices PackedStringArray, ends bool)
var refuse: Callable        # (peer, npc id, strict) -> "" or what a goblin tribe member says instead of talking (server_tribes.gd refuse; may be invalid)
var bandit_camp: Callable   # (Vector3 the NPC's post) -> where the nearest bandit camp is, in words (server_bandits.gd where_line; may be invalid)
var goblin_camp: Callable   # (Vector3 the NPC's post) -> where the goblin camps and the nearest wild goblin cave are, in words (server_tribes.gd where_line; may be invalid)
var hire_talk: Callable     # (peer, npc id, what) -> what a town worker says to {"hire": "ask", "pay_25", "pay_50", "follow", "cut" or "home"} (town_hire.gd talk, G14; may be invalid)
var ruins = null            # ServerRuins: where the nearest ruin is (effect ruin_place), a ghost met (ghost_met) and leading (ghost_lead); may be null
var static_provider         # the static provider: a ruin's ghost gets its talk tree here (add_tree)

var _dir: String = ""
var _flags: Dictionary = {}     # player key -> npc id -> flag -> true
var _sessions: Dictionary = {}  # peer -> {npc, node, map}
var _recent: Dictionary = {}    # "key|npc" -> Array of recent line hashes
var _last_msec: Dictionary = {}


func setup(store_dir: String) -> void:
	_dir = store_dir
	inn_week.setup(_dir)

	if items != null and items.has_method("read_set_file") and _dir != "":
		inn_cards.in_save_set(items)   # open table hands are saved with the packs; those from before a crash are called off (restart audit R1)
	static_provider = StaticProvider.new()
	static_provider.load_dir()
	router = Router.new()
	router.setup(static_provider)
	provider = router

	if _dir != "":
		ItemsScript.restore_missing(_dir + "/npc_flags.json")

	if _dir != "" and FileAccess.file_exists(_dir + "/npc_flags.json"):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(_dir + "/npc_flags.json"))

		if typeof(parsed) == TYPE_DICTIONARY and int(parsed.get("version", 0)) == 1:
			_flags = parsed.get("players", {})


func flags_of(key: String, npc_id: String) -> Dictionary:
	return _flags.get(key, {}).get(npc_id, {})


# A talk tree made at run time (a ruin's ghost, server_ruins.gd tree_of), in the static provider's format.
func add_tree(npc_id: String, tree: Dictionary) -> void:
	if static_provider != null:
		static_provider.trees[npc_id] = tree


# Sets a player's flag with an NPC (as a line's set_flag effect does), for the server's own steps (a ghost's cache dug up).
func set_flag(key: String, npc_id: String, flag: String) -> void:
	if key == "" or flags_of(key, npc_id).has(flag) or flags_of(key, npc_id).size() >= MAX_FLAGS:
		return

	if not _flags.has(key):
		_flags[key] = {}

	if not _flags[key].has(npc_id):
		_flags[key][npc_id] = {}

	_flags[key][npc_id][flag] = true
	_save()


# Clears a player's flag with an NPC (as a line's clear_flag effect does), for the server's own steps (a board word job that ended).
func clear_flag(key: String, npc_id: String, flag: String) -> void:
	if _flags.get(key, {}).get(npc_id, {}).erase(flag):
		_save()


# The server closes: open table-game hands are played out before the pack and the town are saved (terrain_server _exit_tree).
func settle_tables() -> void:
	inn_cards.settle_all(self)


func peer_left(peer: int) -> void:
	_sessions.erase(peer)
	_last_msec.erase(peer)
	inn_games.peer_left(peer)
	inn_cards.walked_off(self, peer)


# A talk request: choice -1 opens, otherwise the index of a choice in the line last shown. Anything out of range, too fast, for
# an unknown NPC, or from someone not near is ignored.
func talk(peer: int, npc_id: String, choice: int) -> void:
	if npc_id.begins_with("board:"):   # a town's job board, not a person: its own page (key, distance and pace checked there)
		if board_talk.is_valid():
			board_talk.call(peer, npc_id, choice)

		return

	if npc_id.begins_with("dice:"):   # a table, not a person: dice between players (inn_games.gd; distance and pace checked there)
		inn_games.talk(self, peer, npc_id, choice)
		return

	var key: String = items.key_of(peer)
	var at: Variant = items.position_of(peer)

	if key != "":
		inn_cards.pay_owed(self, peer, key)   # stakes held from a table game a crash left open (restart audit R1)

	if key == "" or at == null or not npcs.npcs.has(npc_id):
		return

	var npc: Dictionary = npcs.npcs[npc_id]

	if npc["dormant"] or not npc["placed"] or bool(npc.get("away", false)) or (npc.has("ghost") and bool(npc.get("hidden", false))) or Vector2(npc["pos"].x - at.x, npc["pos"].z - at.z).length() > float(npc.get("talk_m", TALK_RANGE_M)):   # a ghost by day is not there; a dragon is talked to from beside its great body
		var was_talking: bool = choice >= 0 and (str(_sessions.get(peer, {}).get("npc", "")) == npc_id or inn_cards.active(peer, npc_id))
		_sessions.erase(peer)
		inn_cards.walked_off(self, peer)   # an open hand is played out as "Stand"

		if was_talking:   # the NPC walked off (town staff keep their rounds) or the player was moved: say so and end the talk, never a dead window
			_say(peer, npc, "%s is too far away to hear you." % str(npc["name"]), str(npc["voice"]), [], true)

		return

	var now: int = SimTime.msec()

	if now - int(_last_msec.get(peer, -100000)) < PACE_MSEC:
		return

	_last_msec[peer] = now

	if inn_cards.takes(self, peer, npc_id, choice):   # a choice on a table game page (an old hand with someone else is settled first)
		inn_cards.pick(self, peer, npc_id, choice)
		return

	var no: String = str(refuse.call(peer, npc_id, true)) if refuse.is_valid() else ""

	if no != "":   # a goblin tribe member that will not talk now (angry, hidden, a weapon on show, rushed): it says why, and the talk ends
		_sessions.erase(peer)
		_say(peer, npc, no, str(npc["voice"]), [], true)
		return

	var points: int = items.rep_points(peer, npc_id)
	var ctx: Dictionary = {"flags": flags_of(key, npc_id), "rep": points, "rank": items.rank_of(points), "rank_reached": func(rank: String) -> bool: return items.rank_reached(points, rank), "hour": float(hour_now.call()) if hour_now.is_valid() else 12.0,
		"has_item": func(id: String, n: int) -> bool: return items.count_fill_for(peer, id) >= n, "recent": _recent.get("%s|%s" % [key, npc_id], []), "rest_key": npc_id,
		"can_train": func(skill: String, max_level: int, cost_id: String, cost_n: int) -> bool: return items.npc_train(peer, skill, max_level, cost_id, items.price_for(peer, npc_id, cost_n), true) == "",
		"not_ready": func(skill: String, max_level: int) -> bool: return items.npc_train(peer, skill, max_level, "", 0, true) == SkillWeb.NOT_READY,
		"trainer": func() -> String: return trainer_state(peer, npc_id), "napping": bool(npc.get("napping", false)),
		"amends_owed": func() -> bool: return amends_owed.is_valid() and bool(amends_owed.call(peer, npc_id)),
		"friend_gift_ready": func() -> bool: return friend_gift_ready.is_valid() and bool(friend_gift_ready.call(peer, npc_id)),
		"coins": func() -> int: return int(items.coins_of(peer)) if items.has_method("coins_of") else 0, "inn_seated": func() -> bool: return inn_cards.seated(self, npc_id),   # first-hour cures 8, 11
		"admin": func() -> bool: return _admin(peer)}
	var line: Dictionary = {}

	if int(npc["state"]) == npcs.SLEEP:
		_sessions.erase(peer)

		if choice < 0:
			var mumble: Dictionary = provider.asleep_line(npc_id, ctx)

			if str(mumble.get("text", "")) != "":
				_recent["%s|%s" % [key, npc_id]] = ctx["recent"]
				_say(peer, npc, str(mumble["text"]), str(mumble.get("voice_id", npc_id)), [], true)

		return

	var sick: Dictionary = sick_talk.call(peer, npc_id, choice) if sick_talk.is_valid() else {}

	if not sick.is_empty():   # a sick town person says what they need; a choice gives that cure (the healer's rounds)
		if bool(sick["end"]):
			_sessions.erase(peer)
		else:
			_sessions[peer] = {"npc": npc_id, "node": "sick", "map": []}

		_say(peer, npc, str(sick["text"]), str(npc["voice"]), sick["choices"], bool(sick["end"]))
		return

	if choice < 0:
		line = provider.open(npc_id, ctx)
		items.note_talked(peer, npc_id)   # camp goals: a conversation with this NPC began (talked)

		var heard: String = str(news.call(peer, npc_id)) if news.is_valid() and not line.is_empty() else ""

		if heard != "":
			line["text"] = "%s %s" % [str(line.get("text", "")), heard]   # G7 slice 5: word gets round, after the greeting

		if trade != null and trade.has_shop(npc_id):
			items.redenominate(peer)   # talking to a trader changes the purse into the fewest coins (Dave, 14 Nov 2026)
	else:
		var session: Dictionary = _sessions.get(peer, {})

		if session.is_empty() or str(session["npc"]) != npc_id:
			return

		line = provider.choose(npc_id, str(session["node"]), choice, session["map"], ctx)

		if line.is_empty():
			_sessions.erase(peer)
			_say(peer, npc, "", "", [], true)
			return

	_recent["%s|%s" % [key, npc_id]] = ctx["recent"]

	if line.is_empty():
		return

	_line_over = ""
	_own_page = false
	_apply(peer, key, npc_id, line.get("effects", []))

	if _own_page:   # table_game sent its own page in this talk window
		_own_page = false
		_sessions.erase(peer)
		return

	if _line_over != "":
		line["text"] = _line_over
		_line_over = ""

	if bool(line["end"]):
		_sessions.erase(peer)
	else:
		_sessions[peer] = {"npc": npc_id, "node": line["node"], "map": line["map"]}

	_say(peer, npc, str(line["text"]), str(line.get("voice_id", npc_id)), line["choices"], bool(line["end"]))


# Whether the peer's key is a server admin (ServerItems.admin_ok, admin.json): condition admin (Tom's ledger and work list, town_admin_talk.gd).
func _admin(peer: int) -> bool:
	var ok: Variant = items.get("admin_ok") if items != null else null
	return ok is Callable and (ok as Callable).is_valid() and bool((ok as Callable).call(peer))


# A trainer NPC's lessons for this player (data/npcs/trainers.json): "ready" when one of its type's skills can be trained now (paid for too),
# "not_ready" when none can and one waits on the player earning 24, 49 or 74 (Dave 3 Dec 2026: "you must reach 24"), "" otherwise.
func trainer_state(peer: int, npc_id: String) -> String:
	var t: Dictionary = static_provider.trainers.get(npc_id, {}) if static_provider != null else {}
	var early: bool = false

	for skill in t.get("skills", []):
		var why: String = items.npc_train(peer, str(skill), int(t["level"]), str(t["cost_id"]), items.price_for(peer, npc_id, int(t["cost_n"])), true)

		if why == "":
			return "ready"

		early = early or why == SkillWeb.NOT_READY

	return "not_ready" if early else ""


# A line a talking creature says unasked (server_talkers.gd: a dragon's hello, its scolding): one of its file's barks of `kind`, the talk not opened.
func beast_say(peer: int, npc_id: String, kind: String) -> void:
	if not npcs.npcs.has(npc_id):
		return

	var key: String = items.key_of(peer)
	var ctx: Dictionary = {"flags": flags_of(key, npc_id) if key != "" else {}, "recent": _recent.get("%s|%s" % [key, npc_id], []), "hour": float(hour_now.call()) if hour_now.is_valid() else 12.0}
	var text: String = str(provider.bark(npc_id, kind, ctx))
	_recent["%s|%s" % [key, npc_id]] = ctx["recent"]

	if text != "":
		_say(peer, npcs.npcs[npc_id], text, str(npcs.npcs[npc_id]["voice"]), [], true)


func _say(peer: int, npc: Dictionary, text: String, voice: String, choices: Array, ends: bool) -> void:
	if send_say.is_valid():
		send_say.call(peer, str(npc["id"]), str(npc.get("said_name", npc["name"])), text, voice, PackedStringArray(choices), ends)   # said_name: a town NPC's "Bryn Miller, 27, young adult" (town_family.gd tag, NPC families F1)


# The only things a line can do. Authored effects only; a provider that sends anything else is ignored.
func _apply(peer: int, key: String, npc_id: String, effects: Array) -> void:
	for e in effects:
		if e.has("set_flag"):
			var mine: Dictionary = _flags.get(key, {}).get(npc_id, {})

			if mine.size() < MAX_FLAGS:
				if not _flags.has(key):
					_flags[key] = {}

				if not _flags[key].has(npc_id):
					_flags[key][npc_id] = {}

				_flags[key][npc_id][str(e["set_flag"])] = true
				_save()
		elif e.has("clear_flag"):
			if _flags.get(key, {}).get(npc_id, {}).erase(str(e["clear_flag"])):
				_save()
		elif e.has("open_shop"):
			if trade != null:
				trade.open(peer, npc_id)
		elif e.has("amends"):
			if amends.is_valid():
				_line_over = str(amends.call(peer, npc_id, str(e["amends"])))   # the manager says the price, or what came of it, in place of the node's text
		elif e.has("friend_gift"):
			if friend_gift.is_valid():
				_line_over = str(friend_gift.call(peer, npc_id))   # the Friend's answer, with or without the gift, in place of the node's text
		elif e.has("inn_room"):
			if inn_room.is_valid():
				_line_over = str(inn_room.call(peer, npc_id))   # the innkeeper says what came of it in place of the node's text
		elif e.has("deposit"):
			if deposit.is_valid():
				_line_over = str(deposit.call(peer, npc_id))   # he says what he bought and what he paid
		elif e.has("temple"):
			if temple.is_valid():
				_line_over = str(temple.call(peer, npc_id, str(e["temple"])))   # the temple keeper says what came of it
		elif e.has("board"):
			if board_effect.is_valid():
				_line_over = str(board_effect.call(peer, npc_id, str(e["board"])))   # a board job handed in or a word brought
		elif e.has("family"):
			if family.is_valid():
				_line_over = str(family.call(peer, npc_id, str(e["family"])))   # the NPC's family line, or a gift given (town_family.gd)
		elif e.has("inn_rumour"):   # G17 inn life: the innkeeper's "Any news?" (inn_rumour)
			if npcs.npcs.has(npc_id):
				var heard: String = inn_rumour(key, npcs.npcs[npc_id]["pos"])

				if heard != "":
					_line_over = heard   # else the node's own "No news today."
		elif e.has("inn_week"):   # G17 slice 3c: the innkeeper names the week's winners at the tables (inn_week.gd)
			_line_over = inn_week.board_line()
		elif e.has("table_game"):   # G17 slice 3b: Twenty-one or dice with a townsman seated at the inn (inn_cards.gd)
			inn_cards.open(self, peer, key, npc_id)
			_own_page = true
		elif e.has("inn_feast"):   # the Midwinter Feast: the innkeeper takes a dish and gives a hot plate (inn_feast.gd)
			_line_over = inn_feast.serve(self, peer, key, npc_id)
		elif e.has("inn_dice"):   # G17 inn life slice 2: a game of dice with the innkeeper for a copper stake (inn_dice)
			_line_over = inn_dice(peer, key, clampi(int(e["inn_dice"]), 1, MAX_STAKE))
		elif e.has("wanted_order"):   # today's jobs (shops.json or bounties.json wanted_orders): fill those the pack holds, hear the rest
			if trade != null:
				for said in trade.wanted_order(peer, npc_id):
					items._say(peer, str(said))
		elif e.has("named_beast"):   # a guard's named beast: pay owed for one killed, else where it was seen (server_named_beasts.gd ask)
			if trade != null and trade.named_beasts != null:
				for said in trade.named_beasts.ask(peer, npc_id):
					items._say(peer, str(said))
		elif e.has("thief_reward"):   # a trader pays for goblin thieves the player caught (server_trade.gd thief_reward)
			if trade != null:
				for said in trade.thief_reward(peer, npc_id):
					items._say(peer, str(said))
		elif e.has("beast_sell"):   # the beast master buys the player's tame animal led up to her (server_beasts.gd sell)
			if trade != null and trade.beasts != null and npcs.npcs.has(npc_id):
				items._say(peer, "%s: %s" % [str(npcs.npcs[npc_id]["name"]), trade.beasts.sell(peer, npc_id)])
		elif e.has("night_watch"):   # a guard takes the player on night watch (server_trade.gd start_watch)
			if trade != null and npcs.npcs.has(npc_id):
				items._say(peer, "%s: %s" % [str(npcs.npcs[npc_id]["name"]), trade.start_watch(peer, npc_id)])
		elif e.has("bandit_camp"):   # a guard says where a bandit camp is (it wakes when a player comes near)
			if bandit_camp.is_valid() and npcs.npcs.has(npc_id):
				items._say(peer, "%s: %s" % [str(npcs.npcs[npc_id]["name"]), str(bandit_camp.call(npcs.npcs[npc_id]["pos"]))])
		elif e.has("goblin_camp"):   # a guard says where the goblins are
			if goblin_camp.is_valid() and npcs.npcs.has(npc_id):
				items._say(peer, "%s: %s" % [str(npcs.npcs[npc_id]["name"]), str(goblin_camp.call(npcs.npcs[npc_id]["pos"]))])
		elif e.has("ruin_place"):   # a guard says where the nearest ruin is
			if ruins != null and npcs.npcs.has(npc_id):
				items._say(peer, "%s: %s" % [str(npcs.npcs[npc_id]["name"]), str(ruins.where_line(npcs.npcs[npc_id]["pos"]))])
		elif e.has("ghost_met"):   # the goal "Meet a ghost in a ruin at night"
			if ruins != null:
				ruins.met(peer)
		elif e.has("ghost_lead"):   # the ghost glides to where its thing is buried, this player following
			if ruins != null:
				ruins.lead(peer, npc_id)
		elif e.has("hire"):   # G14: hire a town worker by the log, and his orders; his line replaces the node's text
			if hire_talk.is_valid():
				_line_over = str(hire_talk.call(peer, npc_id, str(e["hire"])))
		elif e.has("records"):   # Tobin or Cadoc tells the island records (G10) in place of the node's text
			_line_over = str(items.trophy_lines(str(e["records"])))
		elif e.has("add_rep"):
			items.add_rep(peer, npc_id, clampi(int(e["add_rep"]), -5, 5))
		elif e.has("give_item"):
			items.give_to(peer, str(e["give_item"][0]), clampi(int(e["give_item"][1]), 1, MAX_GIVE))
		elif e.has("train_skill"):
			var t: Array = e["train_skill"]
			items.npc_train(peer, str(t[0]), int(t[1]), str(t[2]) if t.size() > 3 else "", items.price_for(peer, npc_id, clampi(int(t[3]), 1, MAX_GIVE)) if t.size() > 3 else 0)
		elif e.has("take_item"):
			items.take_fill_from(peer, str(e["take_item"][0]), clampi(int(e["take_item"][1]), 1, MAX_GIVE))


func _save() -> void:
	if _dir == "":
		return

	ItemsScript._write_file(_dir + "/npc_flags.json", JSON.stringify({"version": 1, "players": _flags}), false)   # whole to a .tmp, then moved over


# G17 inn life, slice 1 (TODO.md Gameplay loops G17, 22 Dec 2026; Dave 22 Dec 2026 "start on the new fun stuff ... you make all decisions
# for me"; not the G-19 AI rumour rail, which waits for Dave). The innkeeper at `post` tells player `key` one rumour a game day, from the
# rumours known there: town.json inn_staff.rumours metals (the nearest source of that ore within ore_far_m, not nearer than ore_near_m) and
# the nearest ruin. The day's one is (game day + the key's hash) mod how many are known, so each day moves on to the next. Nothing is saved
# (the bandit camp is left out: naming one claims its site, server_bandits.gd point_out). "" = no news.
func inn_rumour(key: String, post: Vector3) -> String:
	var lost: String = str(lost_word.call(key, post)) if lost_word.is_valid() else ""

	if lost != "":
		return lost   # a lost traveller (LOST_TRAVELLERS_PLAN.md slice 2) comes before any rumour

	var cfg: Dictionary = _rumour_cfg()
	var known: Array = []

	for metal in cfg.get("metals", []):
		known.append(_ore_rumour(cfg, str(metal), post))

	known.append(_ruin_rumour(post))
	known.append(_board_rumour(cfg, post))   # G17 quest hints: an open job on this town's board takes its turn with the rest
	known = known.filter(func(line): return line != "")

	if known.is_empty():
		return ""

	var day: int = int(items._game_day()) if items != null else 0
	return str(known[posmod(day + key.hash(), known.size())])


func _ore_rumour(cfg: Dictionary, metal: String, post: Vector3) -> String:
	var rc = items.resource_context if items != null else null

	if rc == null:
		return ""

	var here: Vector2 = Vector2(post.x, post.z)
	var near: float = float(cfg.get("ore_near_m", 150.0))
	var deposits: Array = rc.get("deposits")
	var best: Vector2 = Vector2(INF, INF)

	for n in rc.call("deposits_near", post.x, post.z, float(cfg.get("ore_far_m", 3000.0))):
		var d: Dictionary = deposits[n]
		var at: Vector2 = Vector2(float(d["x"]), float(d["z"]))

		if str(d["metal"]) == metal and here.distance_to(at) >= near and here.distance_to(at) < here.distance_to(best):
			best = at

	if best.x == INF:
		return ""

	return str(cfg.get("ore_line", "Miners at the bar say there is %s ore %s.")) % [metal, BanditsScript.way_words(here, best)]


# G17 inn life, quest hints (24 Dec 2026, plan /mnt/project-files/fun-stuff/G17_QUEST_HINTS_PLAN.md): the first open job on the job board
# of the town whose circle (radius_m + board_near_m) holds the inn (town_board.gd: its page order and its own label), as one rumour. "" when
# there is no town, board or job (the camp inn has none).
func _board_rumour(cfg: Dictionary, post: Vector3) -> String:
	if town == null or town.get("board") == null or town.get("towns") == null:
		return ""

	var here: Vector2 = Vector2(post.x, post.z)
	var best: Dictionary = {}
	var best_d: float = INF

	for t in town.towns:   # the inn's own town: the nearest town whose circle holds it (review: never just the first town)
		var d: float = Vector2(float(t.get("x", 0.0)), float(t.get("z", 0.0))).distance_to(here)

		if d <= float(t.get("radius_m", 200.0)) + float(cfg.get("board_near_m", 50.0)) and d < best_d:
			best = t
			best_d = d

	if best.is_empty():
		return ""

	for e in town.board._entries(best):
		if str(e.get("kind", "")) != "notices" and str(e.get("kind", "")) != "contest":
			return str(cfg.get("board_line", "Folk say the town's job board has work: %s.")) % str(town.board._label(best, e))

	return ""


func _ruin_rumour(post: Vector3) -> String:
	if ruins == null:
		return ""

	var line: String = str(ruins.where_line(post))
	return "" if line.begins_with("I know of no") else line


func _rumour_cfg() -> Dictionary:
	if _rumours.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town.json"))

		if typeof(parsed) == TYPE_DICTIONARY:
			_rumours = parsed.get("inn_staff", {}).get("rumours", {})

	return _rumours



# G17 inn life, slice 2 (TODO.md G17 "dice or card games", 22 Dec 2026, coordinator pick under Dave's "start on the new fun stuff").
# A game of dice with the innkeeper: each throws two dice, the higher total takes `stake` copper from the other, a tie gives no coin.
# The player's throw is nudged by luck (R: every roll goes through luck); the innkeeper's is not. DICE_PER_DAY games a game day per player,
# so a lucky player cannot farm the inn. The stake is paid first and paid back with the win. Nothing saved.
func inn_dice(peer: int, key: String, stake: int) -> String:
	var day: int = int(items._game_day()) if items != null else 0
	var played: Array = _dice_games.get(key, [day, 0])

	if int(played[0]) != day:
		played = [day, 0]

	if int(played[1]) >= DICE_PER_DAY:
		return "That is enough dice for today, friend. Come back tomorrow."

	if items == null or not items.take_coins(peer, stake):
		return "Come back with %d copper for the stake, friend." % stake

	_dice_games[key] = [day, int(played[1]) + 1]
	var m1: int = items.roll_amount(peer, dice_rng, 1, 6)
	var m2: int = items.roll_amount(peer, dice_rng, 1, 6)
	var h1: int = dice_rng.randi_range(1, 6)   # luck-exempt: the innkeeper's own throw
	var h2: int = dice_rng.randi_range(1, 6)   # luck-exempt: the innkeeper's own throw
	var a: int = m1 + m2
	var b: int = h1 + h2
	var throws: String = "You throw %d and %d: %d. I throw %d and %d: %d." % [m1, m2, a, h1, h2, b]

	if a > b:
		items.add_coins(peer, stake * 2, "reward")
		inn_week.note_win(items, peer, stake)
		return throws + " You win %d copper. Well thrown!" % stake

	if a == b:
		items.add_coins(peer, stake, "reward")
		return throws + " A tie. Keep your stake."

	return throws + " I win %d copper. Better luck next time." % stake
