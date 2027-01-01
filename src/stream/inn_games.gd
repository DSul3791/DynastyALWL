extends RefCounted

# G17 inn life, slice 3a (plan /mnt/project-files/fun-stuff/G17_INN_GAMES_2_PLAN.md section 3; coordinator picks 22 Dec 2026, open to Dave):
# dice between players at any table (a structure whose comfort ends with "table" and has no use). E on the table opens page "dice:<table id>" in the talk window.
# A player offers a game for a stake; the offer holds offer_s seconds and takes no coin. Another player joins: both stakes are taken, each
# throws two dice through their own luck, the high total takes both stakes, a tie gives each back. The result goes to both players and to
# every other player within hear_m. No tick: an old offer is dropped when someone next opens the page. No daily limit: the copper only moves
# between players. ServerDialogue owns this and routes the "dice:" ids here (talk, peer_left).
# Slice 3b (plan section 12 row 2): while a player's offer is open, a townsman seated at the inn this evening (TownEvening) within npc_m of
# the table and with the stake in his purse is shown: "Ask <name> to play". He stakes from his purse; his throw is luck-exempt.
# shortcut: offers live in memory; a server stop forgets them (no coin is held by an offer, so nothing is lost).

const LABEL := "Dice table"
const PACE_MSEC := 250
const NpcDice := preload("res://src/stream/npc_dice.gd")   # PR-D E3: a townsman joins only for his one stake, once a player an evening

var rng: RandomNumberGenerator = RandomNumberGenerator.new()   # the dice; every throw goes through the thrower's luck (items.roll_amount)
var _cfg: Dictionary = {}
var _offers: Dictionary = {}   # table id -> {"key", "peer", "name", "stake", "until" (msec)}
var _pages: Dictionary = {}    # peer -> {"id": table id, "acts": [[what, stake], ...]} for the choices last shown
var _last: Dictionary = {}     # peer -> msec of the last page request


func cfg() -> Dictionary:
	if _cfg.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/inn_games.json"))

		if typeof(parsed) == TYPE_DICTIONARY:
			_cfg = parsed

	return _cfg


# True when world item `id` is a table: every table kind's structures.json comfort ends with "table" (table, fine_table, crude_table, ...).
func is_table(items, id: int) -> bool:
	var kind: String = items.struct_kind_of(id)
	return kind != "" and str(items._structures.get(kind, {}).get("comfort", "")).ends_with("table") and str(items._structures.get(kind, {}).get("use", "")) == ""


func _near(items, peer: int, id: int) -> bool:
	var at: Variant = items.position_of(peer)
	var spot: Variant = items.item_pos_of(id)
	return at != null and spot != null and Vector2(at.x - spot.x, at.z - spot.z).length() <= float(cfg().get("table_m", 4.5))


# A page request from the talk window: choice -1 opens the page, otherwise the index of a choice last shown.
func talk(dlg, peer: int, talk_id: String, choice: int) -> void:
	var now: int = SimTime.msec()

	if now - int(_last.get(peer, -100000)) < PACE_MSEC:
		return

	_last[peer] = now
	var items = dlg.items
	var num: String = talk_id.trim_prefix("dice:")
	var id: int = int(num) if num.is_valid_int() else 0

	if items == null or str(items.key_of(peer)) == "" or id <= 0 or not is_table(items, id) or not _near(items, peer, id):
		_pages.erase(peer)

		if choice >= 0:
			_say(dlg, peer, talk_id, "", [], true)

		return

	_expire(items, id, now)
	var page: Dictionary = _pages.get(peer, {})

	if choice < 0 or page.is_empty() or int(page["id"]) != id:
		_show(dlg, peer, id)
		return

	var acts: Array = page["acts"]
	var act: Array = acts[choice] if choice < acts.size() else ["bye", 0]

	if str(act[0]) == "offer":
		_offer(dlg, peer, id, int(act[1]), now)
	elif str(act[0]) == "take_back":
		if str(_offers.get(id, {}).get("key", "")) == str(items.key_of(peer)):
			_offers.erase(id)
			_end(dlg, peer, id, "You take back your offer.")
		else:
			_end(dlg, peer, id, "That offer is gone.")   # someone joined and the game was played, or it ran out
	elif str(act[0]) == "join":
		_join(dlg, peer, id, int(act[1]), str(act[2]))
	elif str(act[0]) == "townsman":
		_townsman_join(dlg, peer, id, int(act[1]), str(act[2]))
	else:
		_end(dlg, peer, id, "")


func _show(dlg, peer: int, id: int) -> void:
	var offer: Dictionary = _offers.get(id, {})
	var key: String = str(dlg.items.key_of(peer))
	var acts: Array = []
	var choices: Array = []
	var text: String = ""

	if offer.is_empty():
		text = "Two dice each. The high total takes both stakes. A tie gives each stake back. Offer a game:"

		for stake in cfg().get("stakes", [1, 5, 10]):
			acts.append(["offer", int(stake)])
			choices.append("Offer a game for %d copper" % int(stake))
	elif str(offer["key"]) == key:
		text = "You offer a game for %d copper. Stay at the table: a player can join for %d s." % [int(offer["stake"]), int(cfg().get("offer_s", 60))]
		acts.append(["take_back", 0])
		choices.append("Take back my offer")
		var npc_id: String = _townsman(dlg, id, int(offer["stake"]), int(offer.get("peer", -1)))

		if npc_id != "":
			acts.append(["townsman", int(offer["stake"]), npc_id])
			choices.append("Ask %s to play" % str(dlg.npcs.npcs[npc_id]["name"]))
	else:
		text = "%s offers a game of dice for %d copper. Two dice each, the high total takes both stakes." % [str(offer["name"]), int(offer["stake"])]
		acts.append(["join", int(offer["stake"]), str(offer["key"])])
		choices.append("Join %s's game for %d copper" % [str(offer["name"]), int(offer["stake"])])

	acts.append(["bye", 0])
	choices.append("Goodbye")
	_pages[peer] = {"id": id, "acts": acts}
	_say(dlg, peer, "dice:%d" % id, text, choices, false)


func _offer(dlg, peer: int, id: int, stake: int, now: int) -> void:
	var items = dlg.items

	if not _offers.get(id, {}).is_empty():   # another player offered first: show that offer
		_show(dlg, peer, id)
		return

	if int(items.coins_of(peer)) < stake:
		_end(dlg, peer, id, "Come back with %d copper for the stake." % stake)
		return

	var key: String = str(items.key_of(peer))

	for other in _offers.keys():   # one open offer a player: a new one replaces the old
		if str(_offers[other]["key"]) == key:
			_offers.erase(other)

	_offers[id] = {"key": key, "peer": peer, "name": str(items._shown_name(peer)), "stake": stake, "until": now + int(float(cfg().get("offer_s", 60)) * 1000.0)}
	_show(dlg, peer, id)


func _join(dlg, peer: int, id: int, stake: int, offer_key: String) -> void:
	var items = dlg.items
	var offer: Dictionary = _offers.get(id, {})

	if offer.is_empty() or int(offer["stake"]) != stake or str(offer["key"]) != offer_key or offer_key == str(items.key_of(peer)):
		_end(dlg, peer, id, "That offer is gone.")
		return

	var other: int = int(offer["peer"])

	if str(items.key_of(other)) != str(offer["key"]) or not _near(items, other, id):
		_offers.erase(id)
		_end(dlg, peer, id, "%s has left the table." % str(offer["name"]))
		return

	if int(items.coins_of(other)) < stake:
		_offers.erase(id)
		_end(dlg, peer, id, "%s cannot cover the stake." % str(offer["name"]))
		return

	if int(items.coins_of(peer)) < stake:
		_end(dlg, peer, id, "Come back with %d copper for the stake." % stake)
		return

	_offers.erase(id)

	if not items.take_coins(other, stake):
		_end(dlg, peer, id, "%s cannot cover the stake." % str(offer["name"]))
		return

	if not items.take_coins(peer, stake):
		items.add_coins(other, stake, "reward")   # give the offerer's stake back
		_end(dlg, peer, id, "Come back with %d copper for the stake." % stake)
		return

	var mine: int = int(items.roll_amount(peer, rng, 1, 6)) + int(items.roll_amount(peer, rng, 1, 6))
	var theirs: int = int(items.roll_amount(other, rng, 1, 6)) + int(items.roll_amount(other, rng, 1, 6))
	var me: String = str(items._shown_name(peer))
	var line: String = "Dice: %s throws %d, %s throws %d." % [str(offer["name"]), theirs, me, mine]

	if mine > theirs:
		items.add_coins(peer, stake * 2, "reward")
		_note_win(dlg, peer, stake)
		line += " %s wins %d copper." % [me, stake]
	elif theirs > mine:
		items.add_coins(other, stake * 2, "reward")
		_note_win(dlg, other, stake)
		line += " %s wins %d copper." % [str(offer["name"]), stake]
	else:
		items.add_coins(peer, stake, "reward")
		items.add_coins(other, stake, "reward")
		line += " A tie: each keeps the stake."

	_tell_near(items, id, line)
	_end(dlg, peer, id, line)


# A win for the week's winners at the tables (inn_week.gd; a test's stand-in dialogue may have none).
func _note_win(dlg, peer: int, copper: int) -> void:
	if dlg.get("inn_week") != null:
		dlg.inn_week.note_win(dlg.items, peer, copper)


# The nearest townsman seated at the inn this evening within npc_m of table `id`, with `stake` in his purse; "" = none.
func _townsman(dlg, id: int, stake: int, peer: int = -1) -> String:   # peer: the offer's player (E3 one game each)
	if dlg.get("town") == null or dlg.town == null or dlg.get("inn_cards") == null:
		return ""

	var spot: Variant = dlg.items.item_pos_of(id)

	if spot == null:
		return ""

	var best: String = ""
	var best_d: float = float(cfg().get("npc_m", 6.0))

	for held in dlg.town.evening_seats.values():
		for npc_id in (held as Dictionary).values():
			var d: float = _townsman_m(dlg, spot, stake, str(npc_id), peer)

			if d <= best_d:
				best_d = d
				best = str(npc_id)

	return best


# How far townsman npc_id is from the table at `spot`, or INF when he cannot cover `stake`.
func _townsman_m(dlg, spot: Vector3, stake: int, npc_id: String, peer: int = -1) -> float:
	var npc: Dictionary = dlg.npcs.npcs.get(npc_id, {})

	if npc.is_empty() or int(dlg.inn_cards.purse(dlg, npc_id)) < stake:
		return INF

	if dlg.inn_cards.has_method("rule") and NpcDice.why_not(dlg.inn_cards.rule(), dlg.town, dlg.npcs, dlg.items, peer, npc_id, stake, false) != "":
		return INF   # PR-D E3: his one stake, sociability, winter coin, one game with this player tonight

	return Vector2(npc["pos"].x - spot.x, npc["pos"].z - spot.z).length()


# The townsman takes the player's open offer: both stakes, both throw, the high total takes both. The player's throw goes through luck.
func _townsman_join(dlg, peer: int, id: int, stake: int, npc_id: String) -> void:
	var items = dlg.items
	var offer: Dictionary = _offers.get(id, {})

	if offer.is_empty() or str(offer["key"]) != str(items.key_of(peer)) or int(offer["stake"]) != stake:
		_end(dlg, peer, id, "That offer is gone.")
		return

	var spot: Variant = items.item_pos_of(id)

	if spot == null or not dlg.inn_cards.seated(dlg, npc_id) or _townsman_m(dlg, spot, stake, npc_id) > float(cfg().get("npc_m", 6.0)):
		_show(dlg, peer, id)   # he left or cannot cover it now: the page again (the offer stays open)
		return

	if dlg.inn_cards.has_method("rule") and NpcDice.why_not(dlg.inn_cards.rule(), dlg.town, dlg.npcs, items, peer, npc_id, stake, false) != "":
		_show(dlg, peer, id)   # PR-D E3: he already played this player tonight: the page again (the offer stays open)
		return

	if not items.take_coins(peer, stake):
		_end(dlg, peer, id, "Come back with %d copper for the stake." % stake)
		return

	_offers.erase(id)
	dlg.inn_cards._pay_npc(dlg, npc_id, -stake)

	if dlg.inn_cards.has_method("rule") and NpcDice.on(dlg.inn_cards.rule()):
		NpcDice.note_game(dlg.town, npc_id, str(items.key_of(peer)))
	var name: String = str(dlg.npcs.npcs[npc_id]["name"])
	var mine: int = int(items.roll_amount(peer, rng, 1, 6)) + int(items.roll_amount(peer, rng, 1, 6))
	var his: int = rng.randi_range(1, 6) + rng.randi_range(1, 6)   # luck-exempt: a townsman's own throw
	var line: String = "Dice: %s throws %d, %s throws %d." % [str(offer["name"]), mine, name, his]

	if mine > his:
		items.add_coins(peer, stake * 2, "reward")
		_note_win(dlg, peer, stake)
		line += " %s wins %d copper." % [str(offer["name"]), stake]
	elif his > mine:
		dlg.inn_cards._pay_npc(dlg, npc_id, stake * 2)
		line += " %s wins %d copper." % [name, stake]
	else:
		items.add_coins(peer, stake, "reward")
		dlg.inn_cards._pay_npc(dlg, npc_id, stake)
		line += " A tie: each keeps the stake."

	_tell_near(items, id, line)
	_end(dlg, peer, id, line)


# The result as a feed line to every player within hear_m of the table (both players too: the offerer's window may be closed).
func _tell_near(items, id: int, line: String) -> void:
	var spot: Variant = items.item_pos_of(id)
	var reach: float = float(cfg().get("hear_m", 15.0))

	for p in items._peer_key.keys():
		var at: Variant = items.position_of(int(p))

		if spot != null and at != null and Vector2(at.x - spot.x, at.z - spot.z).length() <= reach:
			items._say(int(p), line)


func _expire(items, id: int, now: int) -> void:
	var offer: Dictionary = _offers.get(id, {})

	if not offer.is_empty() and (now > int(offer["until"]) or str(items.key_of(int(offer["peer"]))) != str(offer["key"])):
		_offers.erase(id)


func _end(dlg, peer: int, id: int, text: String) -> void:
	_pages.erase(peer)
	_say(dlg, peer, "dice:%d" % id, text, [], true)


func _say(dlg, peer: int, talk_id: String, text: String, choices: Array, ends: bool) -> void:
	if dlg.send_say.is_valid():
		dlg.send_say.call(peer, talk_id, LABEL, text, "", PackedStringArray(choices), ends)


func peer_left(peer: int) -> void:
	_pages.erase(peer)
	_last.erase(peer)

	for id in _offers.keys():
		if int(_offers[id]["peer"]) == peer:
			_offers.erase(id)
