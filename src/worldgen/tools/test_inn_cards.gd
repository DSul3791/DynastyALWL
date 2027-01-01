extends SceneTree

# G17 inn life, slice 3b (22 Dec 2026): Twenty-one and dice with a townsman seated at the inn (src/stream/inn_cards.gd, effect
# table_game in data/npcs/town_talk.json). Seat and purse checks, stakes moved both ways, a bust, a stand, a tie, a hand left open
# played out as Stand, and the player's cards through luck.
#   godot --headless --path . --script res://src/worldgen/tools/test_inn_cards.gd

const InnCardsScript := preload("res://src/stream/inn_cards.gd")
const InnWeekScript := preload("res://src/stream/inn_week.gd")
const InnGamesScript := preload("res://src/stream/inn_games.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeItems:
	extends RefCounted
	var copper: int = 0
	var force: int = 0   # > 0: every roll_amount of the player's gives this (clamped into lo..hi), stands in for luck's nudge
	var chance: int = -1   # 0 or 1 forces roll_chance; -1 rolls
	var lucky_calls: int = 0
	var notices: Array = []
	var _peer_key: Dictionary = {7: "p_a"}

	func key_of(peer: int) -> String:
		return str(_peer_key.get(peer, ""))

	func _shown_name(_peer: int) -> String:
		return "Ada"

	var day: int = 1
	var strength: int = 50
	var set_extras: Dictionary = {}
	var saved_set: Variant = null   # what read_set_file gives (the last save's inn_hands.json)

	func read_set_file(_name: String, _version: int) -> Variant:
		return saved_set

	func _game_day() -> int:
		return day

	func attributes_of(_peer: int) -> Dictionary:
		return {"strength": float(strength)}

	func item_pos_of(_id: int) -> Variant:
		return Vector3.ZERO

	func position_of(_peer: int) -> Variant:
		return Vector3.ZERO

	func roll_amount(_peer: int, rng: RandomNumberGenerator, lo: int, hi: int) -> int:
		lucky_calls += 1
		return clampi(force, lo, hi) if force > 0 else rng.randi_range(lo, hi)

	func roll_chance(_peer: int, rng: RandomNumberGenerator, p: float) -> bool:
		lucky_calls += 1
		return chance == 1 if chance >= 0 else rng.randf() < p

	func take_coins(_peer: int, n: int) -> bool:
		if n < 0 or copper < n:
			return false

		copper -= n
		return true

	var paid_to: Array = []   # the connections that got coins
	var asked: Array = []   # every connection a payment was made to, with a character or not

	func add_coins(peer: int, n: int, _source: String = "pickup") -> void:
		asked.append(peer)

		if _peer_key.has(peer):   # as ServerItems: a connection with no character gets nothing
			copper += n
			paid_to.append(peer)

	func _say(_peer: int, text: String) -> void:
		notices.append(text)


class FakeTown:
	extends RefCounted
	var evening_seats: Dictionary = {}
	var staff: Dictionary = {}
	var _dirty: bool = false


class FakeNpcs:
	extends RefCounted
	var npcs: Dictionary = {"tomas": {"name": "Tomas", "voice": "tomas", "pos": Vector3(2, 0, 0)}}


class FakeDlg:
	extends RefCounted
	var items: FakeItems = FakeItems.new()
	var town: FakeTown = FakeTown.new()
	var npcs: FakeNpcs = FakeNpcs.new()
	var inn_week = InnWeekScript.new()   # no folder: nothing saved
	var inn_cards = null   # set by the test (inn_games.gd reads the townsman's purse through it)
	var send_say: Callable   # not set: inn_games.gd pages go nowhere
	var said: Array = []   # [text, choices, ends]

	func _say(_peer: int, _npc: Dictionary, text: String, _voice: String, choices: Array, ends: bool) -> void:
		said.append([text, choices, ends])

	func last() -> Array:
		if said.is_empty():
			return ["", [], true]

		return said[-1]


func choice_of(dlg: FakeDlg, text: String) -> int:
	return (dlg.last()[1] as Array).find(text)


func _init() -> void:
	var cards = InnCardsScript.new()
	cards.cfg()["npc_rule"] = {"on": false}   # the old rule in this test (any stake his purse covers); the PR-D E3 rule: test_npc_dice.gd
	var dlg: FakeDlg = FakeDlg.new()
	cards.rng.seed = 2312
	dlg.town.staff["tomas"] = {"purse": 30}

	cards.open(dlg, 7, "p_a", "tomas")
	check(str(dlg.last()[0]).contains("not at the table") and bool(dlg.last()[2]) and not cards.active(7, "tomas"), "not seated: he says where to find him and the talk ends")

	dlg.town.evening_seats = {"t1": {0: "tomas"}}
	cards.open(dlg, 7, "p_a", "tomas")
	check(cards.active(7, "tomas") and choice_of(dlg, "Twenty-one.") == 0 and choice_of(dlg, "Dice.") == 1, "seated: the pick page offers Twenty-one and dice")

	cards.pick(dlg, 7, "tomas", 0)
	var stake_texts: Array = dlg.last()[1]
	check(stake_texts.has("1 copper.") and stake_texts.has("5 copper.") and stake_texts.has("10 copper."), "the stake page offers 1, 5 and 10 copper")

	dlg.items.copper = 2
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "5 copper."))
	check(str(dlg.last()[0]).contains("Come back with 5 copper") and dlg.items.copper == 2 and int(dlg.town.staff["tomas"]["purse"]) == 30, "too few coins: no game, nothing moved")

	# A bust: the player's cards forced to 10 (10 + 10, then a card that cannot keep the total at 21 or under).
	dlg.items.copper = 20
	dlg.items.force = 10
	dlg.items.chance = 0
	cards.open(dlg, 7, "p_a", "tomas")
	cards.pick(dlg, 7, "tomas", 0)
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "5 copper."))
	check(str(dlg.last()[0]).contains("Your cards: 10, 10 (20)") and dlg.items.copper == 15 and int(dlg.town.staff["tomas"]["purse"]) == 25, "the deal: both stakes on the table, two cards shown")
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "Take a card."))
	check(str(dlg.last()[0]).contains("Over 21. I win 5") and dlg.items.copper == 15 and int(dlg.town.staff["tomas"]["purse"]) == 35 and dlg.town._dirty, "over 21: he takes both stakes into his purse")
	check(choice_of(dlg, "Again, 5 copper.") == 0 and choice_of(dlg, "Dice instead.") == 1, "after a hand: again, the other game, or good night")

	# Stand at 20 again and again: the player wins unless he draws to 20 or 21.
	var bad: int = 0
	var wins: int = 0
	var ties: int = 0
	var losses: int = 0

	for _n in 200:
		dlg.items.copper = 100
		dlg.town.staff["tomas"]["purse"] = 100
		cards.pick(dlg, 7, "tomas", choice_of(dlg, "Again, 5 copper."))
		cards.pick(dlg, 7, "tomas", choice_of(dlg, "Stand."))
		var t: String = str(dlg.last()[0])

		if t.contains("You win 5"):
			wins += 1
			bad += 0 if dlg.items.copper == 105 and int(dlg.town.staff["tomas"]["purse"]) == 95 else 1
		elif t.contains("A tie"):
			ties += 1
			bad += 0 if dlg.items.copper == 100 and int(dlg.town.staff["tomas"]["purse"]) == 100 else 1
		elif t.contains("I win 5"):
			losses += 1
			bad += 0 if dlg.items.copper == 95 and int(dlg.town.staff["tomas"]["purse"]) == 105 else 1
		else:
			bad += 1

	check(bad == 0, "standing at 20: each win, tie and loss moves the right copper (%d wrong)" % bad)
	check(wins > ties and wins > losses and ties > 0 and losses > 0, "standing at 20, 200 hands: %d wins, %d ties, %d losses" % [wins, ties, losses])

	# Every coin stays: what the player and the townsman hold together never changes.
	dlg.items.force = 0
	dlg.items.chance = -1
	var lost: int = 0

	for _n in 300:
		dlg.items.copper = 50
		dlg.town.staff["tomas"]["purse"] = 50
		cards.pick(dlg, 7, "tomas", choice_of(dlg, "Again, 5 copper."))

		while choice_of(dlg, "Take a card.") >= 0:
			var mine: int = 0

			for c in cards._games[7]["mine"]:
				mine += int(c)

			cards.pick(dlg, 7, "tomas", choice_of(dlg, "Take a card." if mine < 16 else "Stand."))

		lost += absi(dlg.items.copper + int(dlg.town.staff["tomas"]["purse"]) - 100)

	check(lost == 0, "300 hands played: no copper made or lost between the two (%d off)" % lost)

	# The player's cards go through luck; the townsman's do not.
	dlg.items.lucky_calls = 0
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "Again, 5 copper."))
	check(dlg.items.lucky_calls == 2, "the player's two cards go through luck (%d calls)" % dlg.items.lucky_calls)

	# A hand left open is played out as Stand when the player walks off; the result goes to the feed.
	var before: int = dlg.items.copper + int(dlg.town.staff["tomas"]["purse"])
	cards.walked_off(dlg, 7)
	check(not cards.active(7, "tomas") and dlg.items.notices.size() == 1 and str(dlg.items.notices[0]).begins_with("You stand at"), "walked off: the open hand is played out as Stand and told")
	check(dlg.items.copper + int(dlg.town.staff["tomas"]["purse"]) == before + 10, "walked off: both stakes paid out")

	# A choice for another NPC settles the old hand first and lets the talk go on as usual.
	cards.open(dlg, 7, "p_a", "tomas")
	cards.pick(dlg, 7, "tomas", 0)
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "1 copper."))
	check(cards.takes(dlg, 7, "tomas", 0), "a choice for the same townsman goes to the table page")
	check(not cards.takes(dlg, 7, "marga", 0) and not cards.active(7, "tomas") and dlg.items.notices.size() == 2, "a choice for someone else: the old hand is settled first")

	# Dice: both stakes, the high total takes them.
	dlg.items.copper = 10
	dlg.town.staff["tomas"]["purse"] = 10
	dlg.items.force = 6
	cards.open(dlg, 7, "p_a", "tomas")
	cards.pick(dlg, 7, "tomas", 1)
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "1 copper."))
	var dt: String = str(dlg.last()[0])
	check(dt.begins_with("You throw 12.") and (dt.contains("You win 1") and dlg.items.copper == 11 or dt.contains("A tie") and dlg.items.copper == 10), "dice: a 12 wins or ties, and the copper moves to match")

	check(dlg.inn_week.board_line().begins_with("This week at the tables: 1. Ada"), "wins at the table go to the week's winners: %s" % dlg.inn_week.board_line())

	# His purse runs dry: he says so.
	dlg.town.staff["tomas"]["purse"] = 4
	cards.open(dlg, 7, "p_a", "tomas")
	cards.pick(dlg, 7, "tomas", 0)
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "5 copper."))
	check(str(dlg.last()[0]).contains("short of coin") and bool(dlg.last()[2]) and int(dlg.town.staff["tomas"]["purse"]) == 4, "his purse short of the stake: he says so, no game")

	# A choice index not on the hand page: the hand is played out as Stand, never dropped.
	dlg.town.staff["tomas"]["purse"] = 50
	dlg.items.copper = 50
	cards.open(dlg, 7, "p_a", "tomas")
	cards.pick(dlg, 7, "tomas", 0)
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "1 copper."))
	cards.pick(dlg, 7, "tomas", 5)
	check(not cards.active(7, "tomas") and str(dlg.last()[0]).begins_with("You stand at") and bool(dlg.last()[2]) and dlg.items.copper + int(dlg.town.staff["tomas"]["purse"]) == 100, "a choice not on the page: the hand is played out, no copper lost")

	# The same character joins again on a new connection (the key moves first): the old hand pays the new connection.
	var notes_before: int = dlg.items.notices.size()
	dlg.items.force = 10   # 10 + 10: the player stands at 20 and mostly wins or ties, so coins go back to the player
	cards.open(dlg, 7, "p_a", "tomas")
	cards.pick(dlg, 7, "tomas", 0)
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "1 copper."))
	dlg.items._peer_key = {9: "p_a"}
	dlg.items.paid_to.clear()
	dlg.items.asked.clear()
	cards.walked_off(dlg, 7)
	var told: String = str(dlg.items.notices[-1])
	check(not dlg.items.asked.has(7) and (dlg.items.paid_to.has(9) or told.contains("I win")), "joined again: coins go to the new connection 9, never the old 7 (%s)" % told)
	check(dlg.items.copper + int(dlg.town.staff["tomas"]["purse"]) == 100 and dlg.items.notices.size() == notes_before + 1, "joined again: the old hand is paid to the new connection, no copper lost")

	# Gone with no connection: both stakes go to the townsman, no coin made or lost.
	dlg.items._peer_key = {7: "p_a"}
	cards.open(dlg, 7, "p_a", "tomas")
	cards.pick(dlg, 7, "tomas", 0)
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "1 copper."))
	var held: int = dlg.items.copper
	dlg.items._peer_key = {}
	cards.walked_off(dlg, 7)
	check(dlg.items.copper == held and dlg.items.copper + int(dlg.town.staff["tomas"]["purse"]) == 100, "gone with no connection: both stakes to the townsman")

	# The server closes mid-hand: settle_all plays it out before the saves.
	dlg.items._peer_key = {7: "p_a"}
	cards.open(dlg, 7, "p_a", "tomas")
	cards.pick(dlg, 7, "tomas", 0)
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "1 copper."))
	cards.settle_all(dlg)
	check(not cards.active(7, "tomas") and dlg.items.copper + int(dlg.town.staff["tomas"]["purse"]) == 100, "server close: the open hand is played out, no copper lost")

	# A townsman seated near a table takes a player's open dice offer (inn_games.gd).
	var games = InnGamesScript.new()
	dlg.inn_cards = cards
	dlg.town.staff["tomas"]["purse"] = 50
	dlg.items.copper = 50
	dlg.items._peer_key = {7: "p_a"}
	games._offers[5] = {"key": "p_a", "peer": 7, "name": "Ada", "stake": 5, "until": Time.get_ticks_msec() + 60000}
	check(games._townsman(dlg, 5, 5) == "tomas", "a seated townsman 2 m from the table with the stake in his purse is offered")
	check(games._townsman(dlg, 5, 60) == "", "his purse short of the stake: not offered")
	dlg.npcs.npcs["tomas"]["pos"] = Vector3(20, 0, 0)
	check(games._townsman(dlg, 5, 5) == "", "too far from the table: not offered")
	dlg.npcs.npcs["tomas"]["pos"] = Vector3(2, 0, 0)
	var heard: int = dlg.items.notices.size()
	games._townsman_join(dlg, 7, 5, 5, "tomas")
	check(not games._offers.has(5) and dlg.items.copper + int(dlg.town.staff["tomas"]["purse"]) == 100 and dlg.items.notices.size() == heard + 1, "he joins: the game is played, no copper made or lost, the table hears it")
	games._townsman_join(dlg, 7, 5, 5, "tomas")
	check(dlg.items.copper + int(dlg.town.staff["tomas"]["purse"]) == 100, "the offer is gone: a second ask moves nothing")
	dlg.items.force = 1   # the player throws 2: the townsman wins or ties
	dlg.items.copper = 50
	dlg.town.staff["tomas"]["purse"] = 50
	games._offers[5] = {"key": "p_a", "peer": 7, "name": "Ada", "stake": 5, "until": Time.get_ticks_msec() + 60000}
	games._townsman_join(dlg, 7, 5, 5, "tomas")
	var pr: int = int(dlg.town.staff["tomas"]["purse"])
	check((dlg.items.copper == 45 and pr == 55) or (dlg.items.copper == 50 and pr == 50), "a throw of 2: he takes both stakes into his purse, or a tie (copper %d, purse %d)" % [dlg.items.copper, pr])
	dlg.items.force = 10
	dlg.town.evening_seats = {}
	games._offers[5] = {"key": "p_a", "peer": 7, "name": "Ada", "stake": 5, "until": Time.get_ticks_msec() + 60000}
	check(games._townsman(dlg, 5, 5) == "", "not seated this evening: not offered")
	dlg.town.evening_seats = {"t1": {0: "tomas"}}

	# Arm wrestling (slice 4): strength plus a pull; 3 bouts a townsman a game day.
	dlg.town.staff["tomas"]["role"] = "miner"
	dlg.town.staff["tomas"]["purse"] = 100
	dlg.items.copper = 100
	dlg.items.force = 0
	var arm: int = cards.arm_strength(dlg, "tomas")
	check(arm >= 52 and arm <= 72 and arm == cards.arm_strength(dlg, "tomas"), "a miner's arm: 62 +- 10, the same each time (%d)" % arm)
	dlg.town.staff["clerk"] = {"role": "manager", "purse": 0}
	check(cards.arm_strength(dlg, "clerk") <= 54, "a manager's arm is weaker (%d)" % cards.arm_strength(dlg, "clerk"))
	cards.open(dlg, 7, "p_a", "tomas")
	check(choice_of(dlg, "Arm wrestling.") == 2 and choice_of(dlg, "Not now.") == 3, "the pick page offers arm wrestling")
	dlg.items.strength = 100
	dlg.items.force = 40   # the strongest arm and the best pull: 140 beats any townsman (at most 72 + 40)
	dlg.items.lucky_calls = 0
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "Arm wrestling."))
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "5 copper."))
	check(str(dlg.last()[0]).begins_with("You pull 140.") and str(dlg.last()[0]).contains("You win 5") and dlg.items.copper == 105 and int(dlg.town.staff["tomas"]["purse"]) == 95, "a strong pull wins both stakes: %s" % str(dlg.last()[0]))
	check(dlg.items.lucky_calls == 1, "the player's pull goes through luck")
	check(choice_of(dlg, "Again, 5 copper.") == 0 and choice_of(dlg, "Twenty-one instead.") == 1, "after a bout: again, Twenty-one, or good night")
	dlg.items.strength = 0
	dlg.items.force = 1   # the weakest arm and the worst pull: 1 loses to any townsman (at least 52 + 1)
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "Again, 5 copper."))
	check(str(dlg.last()[0]).contains("I win 5") and dlg.items.copper == 100 and int(dlg.town.staff["tomas"]["purse"]) == 100, "a weak pull loses both stakes: %s" % str(dlg.last()[0]))
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "Again, 5 copper."))
	check(dlg.items.copper == 95, "third bout played")
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "Again, 5 copper."))
	check(str(dlg.last()[0]).contains("arm is done") and bool(dlg.last()[2]) and dlg.items.copper == 95 and int(dlg.town.staff["tomas"]["purse"]) == 105, "the fourth bout in a game day: his arm is done, no coin taken")
	dlg.items.day = 2
	dlg.items.strength = 50
	dlg.items.force = 0
	var conserved: int = 0

	for _n in 2:
		cards.open(dlg, 7, "p_a", "tomas")
		cards.pick(dlg, 7, "tomas", choice_of(dlg, "Arm wrestling."))
		cards.pick(dlg, 7, "tomas", choice_of(dlg, "1 copper."))
		conserved += absi(dlg.items.copper + int(dlg.town.staff["tomas"]["purse"]) - 200)

	check(conserved == 0 and not str(dlg.last()[0]).contains("arm is done"), "a new game day: he wrestles again, no copper made or lost")
	cards.cfg()["pull_die"] = 1   # both pulls are 1: the same arm gives a tie
	dlg.items.strength = arm
	dlg.items.force = 0
	cards.open(dlg, 7, "p_a", "tomas")
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "Arm wrestling."))
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "5 copper."))
	check(str(dlg.last()[0]).contains("Neither arm moves") and dlg.items.copper + int(dlg.town.staff["tomas"]["purse"]) == 200, "equal pulls: neither arm moves, each stake back: %s" % str(dlg.last()[0]))
	cards.cfg()["pull_die"] = 40

	# Restart audit R1: an open hand is in the save; after a crash the next start calls it off and gives each stake back.
	dlg.items.strength = 50
	dlg.items.force = 0
	dlg.items.copper = 50
	dlg.town.staff["tomas"]["purse"] = 50
	cards.open(dlg, 7, "p_a", "tomas")
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "Twenty-one."))
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "5 copper."))
	var state: Dictionary = cards.save_state()
	check(state["open"] == [["p_a", "tomas", 5]] and dlg.items.copper == 45 and int(dlg.town.staff["tomas"]["purse"]) == 45, "an open hand is in the save with its stake")
	var after = InnCardsScript.new()   # the server after a crash: the pack and the purse as saved, stakes out
	after.cfg()["npc_rule"] = {"on": false}
	dlg.items.saved_set = JSON.parse_string(JSON.stringify(state))   # through JSON, as the file is read
	dlg.items.set_extras = {}
	after.in_save_set(dlg.items)
	check(dlg.items.set_extras.has("inn_hands.json") and (after.save_state()["owed"] as Dictionary).get("p_a", 0) == 5, "on load the open hand is called off and held: %s" % str(after.save_state()))
	after.pay_owed(dlg, 7, "p_a")
	check(dlg.items.copper == 50 and int(dlg.town.staff["tomas"]["purse"]) == 50 and str(dlg.items.notices[-1]).contains("kept 5 copper"), "at the next talk each stake goes back and the player is told")
	after.pay_owed(dlg, 7, "p_a")
	check(dlg.items.copper == 50 and int(dlg.town.staff["tomas"]["purse"]) == 50 and (after.save_state()["owed"] as Dictionary).is_empty(), "paid once only")
	cards.walked_off(dlg, 7)   # the first server's open hand, so later checks start clean
	dlg.items.copper = 50
	dlg.town.staff["tomas"]["purse"] = 50

	# Good night ends the talk.
	cards.open(dlg, 7, "p_a", "tomas")
	cards.pick(dlg, 7, "tomas", choice_of(dlg, "Not now."))
	check(str(dlg.last()[0]).contains("Good night") and bool(dlg.last()[2]) and not cards.active(7, "tomas"), "not now: good night, the talk ends")

	# town_talk.json: the evening choice on the staff roles, not on the innkeeper, guard or temple keeper.
	var talk: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town_talk.json"))
	var roles_with: Array = []

	for role in talk["roles"]:
		if (talk["roles"][role]["nodes"] as Dictionary).has("table_game"):
			roles_with.append(str(role))

	check(roles_with.has("worker") and roles_with.has("smith") and not roles_with.has("innkeeper") and not roles_with.has("guard") and not roles_with.has("temple_keeper"), "town_talk: staff roles offer a game at the table (%s)" % ", ".join(roles_with))

	print("test_inn_cards: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
