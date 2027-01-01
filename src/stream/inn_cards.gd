extends RefCounted

# G17 inn life, slice 3b (plan /mnt/project-files/fun-stuff/G17_INN_GAMES_2_PLAN.md section 4 and 12 row 2; coordinator picks, open to Dave):
# table games with a townsman who sits at the inn in the evening (TownEvening holds his seat: town.evening_seats). His talk offers
# "A game at the table?" in the evening; the effect {"table_game": true} opens this page in his talk window. Three games:
# - Twenty-one: cards 1 to 10. The player gets two, then takes cards or stands; over 21 loses at once. The townsman then draws to
#   npc_stand (16). Nearer 21 wins both stakes; a tie gives each stake back. Every card the player gets goes through the player's luck
#   (items.roll_amount / roll_chance: a card that keeps the total at 21 or less comes with the true chance, nudged by luck).
# - Arm wrestling (slice 4, plan fun-stuff/G17_INN_LIFE_4_PLAN.md): the player's strength plus a pull 1 to pull_die (through luck) against
#   his arm_strength plus his own pull; the higher takes both stakes. A townsman wrestles bouts_per_evening bouts a game day.
# - Dice: two dice each, the high total takes both stakes (as the innkeeper's dice), the player's throw through luck.
# The townsman stakes from his own purse (town.staff[id].purse): short of the stake, he says so. No hand cap: his purse and his bedtime end
# the games (coordinator 22 Dec 2026). A hand left open is played out as "Stand" when the player walks off, leaves the game, the server
# closes, or after hand_s seconds (no timer: settled on the next talk or when the player leaves). ServerDialogue owns this; `dlg.town` is the ServerTown (terrain_server wires it).
# Restart audit R1 (coordinator pick 23 Dec 2026): open hands are written in the world save set (inn_hands.json, set_extras), with the packs
# and town.json. On load each saved open hand is called off: the townsman's stake goes back to his purse and the player's is held and paid
# at that character's next talk (the player is not online at load). The take stays at the deal: a pack emptied mid-hand cannot dodge a bust.

const PACE_MSEC := 250
const NpcDice := preload("res://src/stream/npc_dice.gd")   # PR-D E3: the money rule for a game with a townsman (inn_games.json cards.npc_rule)

var rng: RandomNumberGenerator = RandomNumberGenerator.new()   # cards and dice; the player's through luck, the townsman's luck-exempt
var _cfg: Dictionary = {}
var _bouts: Dictionary = {}   # npc id -> [game day, arm-wrestling bouts that day] (slice 4: his arm tires; not saved)
var _owed: Dictionary = {}       # player key -> copper held from hands called off at load, paid at the next talk (pay_owed)
var _owed_npc: Dictionary = {}   # npc id -> copper for his purse from hands called off at load, paid once the town is there
var _games: Dictionary = {}   # peer -> {"npc", "key", "phase" ("pick", "stake", "hand"), "game" ("cards"/"dice"), "stake", "mine": [cards], "at" msec, "acts"}


func cfg() -> Dictionary:
	if _cfg.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/inn_games.json"))

		if typeof(parsed) == TYPE_DICTIONARY:
			_cfg = parsed.get("cards", {})

	return _cfg


# Joins the world save set (call after setup, with the items loaded): open hands from the last save are called off (see the header).
func in_save_set(items) -> void:
	var saved: Variant = items.read_set_file("inn_hands.json", 1)

	if typeof(saved) == TYPE_DICTIONARY:
		for key in saved.get("owed", {}):
			_owed[str(key)] = int(_owed.get(str(key), 0)) + int(saved["owed"][key])

		for npc_id in saved.get("owed_npc", {}):
			_owed_npc[str(npc_id)] = int(_owed_npc.get(str(npc_id), 0)) + int(saved["owed_npc"][npc_id])

		for row in saved.get("open", []):   # [player key, npc id, stake]
			_owed[str(row[0])] = int(_owed.get(str(row[0]), 0)) + int(row[2])
			_owed_npc[str(row[1])] = int(_owed_npc.get(str(row[1]), 0)) + int(row[2])

	items.set_extras["inn_hands.json"] = save_state


func save_state() -> Dictionary:
	var rows: Array = []

	for peer in _games:
		var g: Dictionary = _games[peer]

		if str(g.get("phase", "")) == "hand":
			rows.append([str(g.get("key", "")), str(g["npc"]), int(g.get("stake", 0))])

	return {"version": 1, "open": rows, "owed": _owed.duplicate(), "owed_npc": _owed_npc.duplicate()}


# Pays what hands called off at load hold: this player's stakes (by character key) and the townsmen's, once the town is there.
func pay_owed(dlg, peer: int, key: String) -> void:
	if _owed.has(key):
		var copper: int = int(_owed[key])
		_owed.erase(key)
		dlg.items.add_coins(peer, copper, "reward")
		dlg.items._say(peer, "The inn kept %d copper for you from a game left open. Here it is." % copper)

	if not _owed_npc.is_empty() and dlg.town != null:
		for npc_id in _owed_npc.keys():
			if dlg.town.staff.has(npc_id):
				_pay_npc(dlg, str(npc_id), int(_owed_npc[npc_id]))

			_owed_npc.erase(npc_id)   # a townsman no longer on the staff: his stake has no purse to go back to


func active(peer: int, npc_id: String) -> bool:
	return str(_games.get(peer, {}).get("npc", "")) == npc_id


# PR-D E3: the money rule ({} with no rule: off).
func rule() -> Dictionary:
	return cfg().get("npc_rule", {})


# True while this town staff member holds a seat at an inn this evening (TownEvening), or, with the E3 rule on, sits out at the town fire.
func seated(dlg, npc_id: String) -> bool:
	if dlg.town == null:
		return false

	for held in dlg.town.evening_seats.values():
		if (held as Dictionary).values().has(npc_id):
			return true

	return NpcDice.on(rule()) and NpcDice.at_fire(dlg.town, dlg.get("npcs"), npc_id)


func purse(dlg, npc_id: String) -> int:
	return int(dlg.town.staff.get(npc_id, {}).get("purse", 0)) if dlg.town != null else 0


func _pay_npc(dlg, npc_id: String, copper: int) -> void:
	if dlg.town != null and dlg.town.staff.has(npc_id):
		dlg.town.staff[npc_id]["purse"] = purse(dlg, npc_id) + copper
		dlg.town._dirty = true


# The effect {"table_game": true}: the first page (cards or dice), or why not.
func open(dlg, peer: int, key: String, npc_id: String) -> void:
	_settle(dlg, peer)

	if not seated(dlg, npc_id):
		_end(dlg, peer, npc_id, str(cfg().get("line_not_seated", "I am not at the table now. Find me at the inn or the town fire in the evening.")))
		return

	_games[peer] = {"npc": npc_id, "key": key, "phase": "pick", "at": SimTime.msec()}
	_page(dlg, peer, str(cfg().get("line_pick", "A game? Twenty-one with the cards, dice, or arm wrestling?")), [["cards", 0], ["dice", 0], ["arm", 0], ["bye", 0]], ["Twenty-one.", "Dice.", "Arm wrestling.", "Not now."])


# A choice on this page: the index of a choice last shown.
func pick(dlg, peer: int, npc_id: String, choice: int) -> void:
	var g: Dictionary = _games.get(peer, {})
	var acts: Array = g.get("acts", [])
	var act: Array = acts[choice] if choice >= 0 and choice < acts.size() else ["bye", 0]
	g["at"] = SimTime.msec()

	match str(act[0]):
		"cards", "dice", "arm":
			g["game"] = str(act[0])
			g["phase"] = "stake"
			var stakes: Array = [NpcDice.stake(rule(), purse(dlg, npc_id))] if NpcDice.on(rule()) else cfg().get("stakes", [1, 5, 10])   # E3: his one stake
			var a: Array = []
			var c: Array = []

			for s in stakes:
				a.append(["stake", int(s)])
				c.append("%d copper." % int(s))

			a.append(["bye", 0])
			c.append("Not now.")
			_page(dlg, peer, str(cfg().get("line_" + str(act[0]), "Your stake?")), a, c)
		"stake":
			_deal(dlg, peer, npc_id, int(act[1]))
		"again":
			_deal(dlg, peer, npc_id, int(g.get("stake", 1)))
		"hit":
			_hit(dlg, peer, npc_id)
		"stand":
			_page_end(dlg, peer, npc_id, _stand(dlg, peer))
		_:   # "Not now", "Good night" or a choice index not on this page: an open hand is played out as Stand first, never dropped
			var said: String = _settle(dlg, peer, false)
			_end(dlg, peer, npc_id, (said + " " if said != "" else "") + str(cfg().get("line_bye", "Good night, friend.")))


func _deal(dlg, peer: int, npc_id: String, stake: int) -> void:
	var g: Dictionary = _games[peer]
	var items = dlg.items

	if not seated(dlg, npc_id):
		_games.erase(peer)
		_end(dlg, peer, npc_id, str(cfg().get("line_not_seated", "")))
		return

	if purse(dlg, npc_id) < stake:
		_games.erase(peer)
		_end(dlg, peer, npc_id, str(cfg().get("line_short", "I am short of coin tonight, friend.")))
		return

	var day: int = int(items._game_day())
	var bouts: Array = _bouts.get(npc_id, [day, 0])

	if str(g.get("game", "")) == "arm" and int(bouts[0]) == day and int(bouts[1]) >= int(cfg().get("bouts_per_evening", 3)):
		_games.erase(peer)
		_end(dlg, peer, npc_id, str(cfg().get("line_arm_tired", "My arm is done for tonight, friend.")))
		return

	var no: String = NpcDice.why_not(rule(), dlg.town, dlg.npcs, items, peer, npc_id, stake)   # E3: his sociability, the player's seat, one game, his winter coin

	if no != "":
		_games.erase(peer)
		_end(dlg, peer, npc_id, no)
		return

	if not items.take_coins(peer, stake):
		_games.erase(peer)
		_end(dlg, peer, npc_id, "Come back with %d copper, friend." % stake)
		return

	_pay_npc(dlg, npc_id, -stake)

	if NpcDice.on(rule()):
		NpcDice.note_game(dlg.town, npc_id, str(items.key_of(peer)))
	g["stake"] = stake

	if str(g.get("game", "")) == "arm":   # slice 4: strength plus a pull; the bout ends at once, nothing is left open
		_bouts[npc_id] = [day, (int(bouts[1]) if int(bouts[0]) == day else 0) + 1]
		var die: int = int(cfg().get("pull_die", 40))
		var mine: int = int(items.attributes_of(peer).get("strength", 50)) + int(items.roll_amount(peer, rng, 1, die))
		var his: int = arm_strength(dlg, npc_id) + rng.randi_range(1, die)   # luck-exempt: the townsman's own pull
		var said: String = "You pull %d. I pull %d. " % [mine, his] + ("Neither arm moves. " if mine == his else "")

		_page_end(dlg, peer, npc_id, said + _settle_pay(dlg, peer, npc_id, stake, mine, his))
		return

	if str(g.get("game", "")) == "dice":
		var m: int = int(items.roll_amount(peer, rng, 1, 6)) + int(items.roll_amount(peer, rng, 1, 6))
		var h: int = rng.randi_range(1, 6) + rng.randi_range(1, 6)   # luck-exempt: the townsman's own throw
		var line: String = "You throw %d. I throw %d. " % [m, h] + _settle_pay(dlg, peer, npc_id, stake, m, h)
		_page_end(dlg, peer, npc_id, line)
		return

	g["mine"] = [int(items.roll_amount(peer, rng, 1, 10)), int(items.roll_amount(peer, rng, 1, 10))]
	g["phase"] = "hand"
	_show_hand(dlg, peer, "")


# A townsman's arm: role_strength[role] plus a fixed spread of -10 to +10 from his id (the same every evening, not saved).
func arm_strength(dlg, npc_id: String) -> int:
	var role: String = str(dlg.town.staff.get(npc_id, {}).get("role", "")) if dlg.town != null else ""
	return int(cfg().get("role_strength", {}).get(role, 50)) + posmod(hash(npc_id), 21) - 10


func _total(cards: Array) -> int:
	var t: int = 0

	for c in cards:
		t += int(c)

	return t


func _show_hand(dlg, peer: int, before: String) -> void:
	var mine: Array = _games[peer]["mine"]
	var words: PackedStringArray = PackedStringArray()

	for c in mine:
		words.append(str(int(c)))

	_page(dlg, peer, before + "Your cards: %s (%d)." % [", ".join(words), _total(mine)], [["hit", 0], ["stand", 0]], ["Take a card.", "Stand."])


func _hit(dlg, peer: int, npc_id: String) -> void:
	var g: Dictionary = _games[peer]

	if str(g.get("phase", "")) != "hand":
		return

	var items = dlg.items
	var bust: int = int(cfg().get("bust", 21))
	var room: int = clampi(bust - _total(g["mine"]), 0, 10)   # the highest card that keeps the total at bust or under
	var card: int = 10

	if room >= 1 and bool(items.roll_chance(peer, rng, float(room) / 10.0)):
		card = int(items.roll_amount(peer, rng, 1, room))
	elif room < 10:
		card = int(items.roll_amount(peer, rng, room + 1, 10))

	(g["mine"] as Array).append(card)

	if _total(g["mine"]) > bust:
		var stake: int = int(g["stake"])
		_pay_npc(dlg, npc_id, stake * 2)
		g["phase"] = "done"
		_page_end(dlg, peer, npc_id, "You draw %d: %d. Over %d. I win %d copper." % [card, _total(g["mine"]), bust, stake])
		return

	_show_hand(dlg, peer, "You draw %d. " % card)


# The townsman draws to npc_stand and the hand is settled; the player's coins go to `payee` (-1: peer). What he says.
func _stand(dlg, peer: int, payee: int = -1) -> String:
	var g: Dictionary = _games.get(peer, {})

	if str(g.get("phase", "")) != "hand":
		return ""

	g["phase"] = "done"
	var bust: int = int(cfg().get("bust", 21))
	var his: int = 0

	while his < int(cfg().get("npc_stand", 16)):
		his += rng.randi_range(1, 10)   # luck-exempt: the townsman's own cards

	var line: String = "You stand at %d. I draw to %d. " % [_total(g["mine"]), his]
	return line + _settle_pay(dlg, peer if payee == -1 else payee, str(g["npc"]), int(g["stake"]), _total(g["mine"]), his if his <= bust else -1)


# Both stakes are on the table: the higher score takes them, a tie gives each back. -1 = over 21.
func _settle_pay(dlg, peer: int, npc_id: String, stake: int, mine: int, his: int) -> String:
	if peer < 0:   # the player is gone (no connection holds the character): both stakes stay with the townsman, no coin lost
		_pay_npc(dlg, npc_id, stake * 2)
		return ""

	if mine > his:
		dlg.items.add_coins(peer, stake * 2, "reward")

		if dlg.get("inn_week") != null:   # the week's winners at the tables (inn_week.gd)
			dlg.inn_week.note_win(dlg.items, peer, stake)

		return "You win %d copper." % stake

	if mine == his:
		dlg.items.add_coins(peer, stake, "reward")
		_pay_npc(dlg, npc_id, stake)
		return "A tie. Keep your stake."

	_pay_npc(dlg, npc_id, stake * 2)
	return "I win %d copper." % stake


# A hand left open is played out as "Stand" (walked off, left the game, a choice not on the page, the server closing, or sat hand_s seconds
# and then touched); with tell the result goes to the feed.
func _settle(dlg, peer: int, tell: bool = true) -> String:
	var g: Dictionary = _games.get(peer, {})
	var said: String = ""

	if str(g.get("phase", "")) == "hand":
		var payee: int = _payee(dlg, peer, str(g.get("key", "")))
		said = _stand(dlg, peer, payee)

		if tell and said != "" and payee >= 0:
			dlg.items._say(payee, said)

	_games.erase(peer)
	return said


# Called by ServerDialogue before a talk with npc_id is handled: an old open hand is settled first. True when this page handles the pick.
func takes(dlg, peer: int, npc_id: String, choice: int) -> bool:
	var g: Dictionary = _games.get(peer, {})

	if g.is_empty():
		return false

	if str(g["npc"]) != npc_id or choice < 0:
		_settle(dlg, peer)
		return false

	if SimTime.msec() - int(g.get("at", 0)) > int(float(cfg().get("hand_s", 60)) * 1000.0):   # left too long: played out as Stand, said here
		var said: String = _settle(dlg, peer, false)
		_end(dlg, peer, npc_id, said if said != "" else str(cfg().get("line_bye", "Good night, friend.")))

	return true


func walked_off(dlg, peer: int) -> void:
	_settle(dlg, peer)


# The server closes: every open hand is played out as Stand before the pack and the town are saved (terrain_server _exit_tree).
func settle_all(dlg) -> void:
	for peer in _games.keys():
		_settle(dlg, int(peer), false)


# Who gets the player's coins: this connection while it still holds the character, else the connection that took it over (the same
# character joined again: ServerItems.peer_connected_hello moves the key before the old connection is dropped). -2: no connection holds
# it; both stakes go to the townsman's purse (_settle_pay), so no coin is made or lost.
func _payee(dlg, peer: int, key: String) -> int:
	if key == "" or dlg.items.key_of(peer) == key:
		return peer

	for other in dlg.items._peer_key.keys():
		if str(dlg.items._peer_key[other]) == key:
			return int(other)

	return -2


func _page(dlg, peer: int, text: String, acts: Array, choices: Array) -> void:
	var g: Dictionary = _games[peer]
	g["acts"] = acts
	var npc: Dictionary = dlg.npcs.npcs.get(str(g["npc"]), {})
	dlg._say(peer, npc, text, str(npc.get("voice", "")), choices, false)


func _page_end(dlg, peer: int, _npc_id: String, text: String) -> void:
	var g: Dictionary = _games.get(peer, {})
	g["phase"] = "done"
	var stake: int = int(g.get("stake", 1))
	var cards: bool = str(g.get("game", "")) == "cards"

	if NpcDice.on(rule()):   # E3: one game a night with him, so no "Again"
		_page(dlg, peer, text, [["bye", 0]], ["Good night."])
		return

	_page(dlg, peer, text, [["again", stake], ["dice" if cards else "cards", 0], ["bye", 0]], ["Again, %d copper." % stake, "Dice instead." if cards else "Twenty-one instead.", "Good night."])


func _end(dlg, peer: int, npc_id: String, text: String) -> void:
	var npc: Dictionary = dlg.npcs.npcs.get(npc_id, {})

	if not npc.is_empty():
		dlg._say(peer, npc, text, str(npc.get("voice", "")), [], true)
