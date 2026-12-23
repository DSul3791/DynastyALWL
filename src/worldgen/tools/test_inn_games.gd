extends SceneTree

# G17 inn life, slice 3a (22 Dec 2026): dice between players at a table (src/stream/inn_games.gd, plan fun-stuff/G17_INN_GAMES_2_PLAN.md).
#   godot --headless --path . --script res://src/worldgen/tools/test_inn_games.gd

const InnGamesScript := preload("res://src/stream/inn_games.gd")
const DialogueScript := preload("res://src/stream/server_dialogue.gd")

const TABLE := 40
const CHEST := 41

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeItems:
	extends RefCounted
	var _peer_key: Dictionary = {1: "ada", 2: "bran", 3: "cai"}
	var _structures: Dictionary = {"table": {"comfort": "table"}, "chest": {}}
	var pos: Dictionary = {1: Vector3(1, 0, 0), 2: Vector3(-1, 0, 0), 3: Vector3(0, 0, 10)}
	var purse: Dictionary = {1: 20, 2: 20, 3: 0}
	var heard: Array = []   # [peer, line]
	var rolled: Array = []  # peers whose throw went through roll_amount
	var force: Dictionary = {}   # peer -> the face every throw of theirs shows

	func key_of(peer: int) -> String:
		return str(_peer_key.get(peer, ""))

	func position_of(peer: int) -> Variant:
		return pos.get(peer, null)

	func item_pos_of(id: int) -> Variant:
		if id == 40 or id == 41:   # TABLE, CHEST
			return Vector3.ZERO

		return null

	func struct_kind_of(id: int) -> String:
		return "table" if id == 40 else ("chest" if id == 41 else "")   # TABLE, CHEST

	func coins_of(peer: int) -> int:
		return int(purse.get(peer, 0))

	func take_coins(peer: int, n: int) -> bool:
		if coins_of(peer) < n:
			return false

		purse[peer] = coins_of(peer) - n
		return true

	func add_coins(peer: int, n: int, _source: String = "pickup") -> void:
		purse[peer] = coins_of(peer) + n

	func roll_amount(peer: int, rng: RandomNumberGenerator, lo: int, hi: int) -> int:
		rolled.append(peer)
		return int(force[peer]) if force.has(peer) else rng.randi_range(lo, hi)

	func _shown_name(peer: int) -> String:
		return key_of(peer).capitalize()

	func _say(peer: int, text: String) -> void:
		heard.append([peer, text])


class FakeDialogue:
	extends RefCounted
	var items = null
	var said: Array = []   # [peer, id, text, choices, ends]
	var send_say: Callable

	func _init() -> void:
		send_say = say

	func say(peer: int, id: String, _label: String, text: String, _voice: String, choices: PackedStringArray, ends: bool) -> void:
		said.append([peer, id, text, Array(choices), ends])


var games
var dlg: FakeDialogue


func last(peer: int) -> Array:
	for n in range(dlg.said.size() - 1, -1, -1):
		if int(dlg.said[n][0]) == peer:
			return dlg.said[n]

	return []


func ask(peer: int, choice: int, id: int = TABLE) -> Array:
	games._last.clear()   # no pace wait in a test
	games.talk(dlg, peer, "dice:%d" % id, choice)
	return last(peer)


func _init() -> void:
	var items: FakeItems = FakeItems.new()
	dlg = FakeDialogue.new()
	dlg.items = items
	games = InnGamesScript.new()
	games.rng.seed = 2212
	check((games.cfg().get("stakes", []) as Array).map(func(v): return int(v)) == [1, 5, 10] and float(games.cfg().get("offer_s", 0)) > 0.0, "data/npcs/inn_games.json is read")

	var opened: Array = ask(1, -1)
	check(not opened.is_empty() and (opened[3] as Array).size() == 4 and str(opened[3][1]).contains("5 copper"), "E on a table: offer 1, 5 or 10 copper, or Goodbye (%s)" % str(opened))
	var before: int = dlg.said.size()
	ask(1, -1, CHEST)
	check(dlg.said.size() == before, "a chest is no dice table: no page")

	ask(1, -1)   # the chest probe closed the page
	ask(1, 1)   # offer 5
	check(items.purse[1] == 20 and games._offers.has(TABLE), "an offer takes no coin")
	check(str(ask(1, -1)[3][0]).contains("Take back"), "the offerer sees \"Take back my offer\"")
	var seen: Array = ask(2, -1)
	check(str(seen[3][0]).contains("Join Ada's game for 5 copper"), "another player sees the offer: %s" % str(seen[3]))
	before = dlg.said.size()
	ask(3, -1)
	check(dlg.said.size() == before, "a player 10 m off gets no page")

	items.force = {1: 6, 2: 1}
	items.heard.clear()
	var result: Array = ask(2, 0)   # Bran joins
	check(items.purse[1] == 25 and items.purse[2] == 15, "the high total takes both stakes (Ada 25, Bran 15: %s)" % str(items.purse))
	check(str(result[2]).contains("Ada wins 5") and bool(result[4]), "the joiner reads the result: %s" % str(result[2]))
	check(items.heard.any(func(h): return int(h[0]) == 1 and str(h[1]).contains("Ada wins")), "the offerer hears the result in the feed")
	check(items.rolled.has(1) and items.rolled.has(2), "each throw goes through the thrower's own luck (roll_amount)")
	check(not games._offers.has(TABLE), "the offer ends with the game")

	items.force = {1: 3, 2: 3}
	ask(1, -1)
	ask(1, 0)   # offer 1
	ask(2, -1)
	ask(2, 0)
	check(items.purse[1] == 25 and items.purse[2] == 15, "a tie gives each stake back")

	ask(1, -1)
	ask(1, 2)   # offer 10
	items.purse[1] = 4   # spent it meanwhile
	ask(2, -1)
	var short: Array = ask(2, 0)
	check(str(short[2]).contains("cannot cover") and items.purse[1] == 4 and items.purse[2] == 15, "the offerer without the stake at the join: nothing taken")

	items.purse[1] = 25
	ask(1, -1)
	ask(1, 0)
	games._offers[TABLE]["until"] = 0
	check(str(ask(2, -1)[3][0]).contains("Offer a game"), "an offer past offer_s is gone")

	ask(1, -1)
	ask(1, 0)
	games.peer_left(1)
	check(not games._offers.has(TABLE), "a player who leaves the game takes the offer with them")

	ask(2, -1)
	ask(2, 0)   # Bran offers 1 at the table
	ask(2, -1)
	check(str(ask(2, 0)[2]).contains("take back") and not games._offers.has(TABLE), "the offerer takes the offer back")
	ask(1, -1)
	ask(1, 0)
	var own: Array = ask(1, -1)
	check(not str(own[3]).contains("Join"), "the offerer is never offered to join his own game")
	ask(2, -1)
	ask(2, 0)
	var stale: Array = ask(1, 0)   # Ada's page still shows "Take back", but Bran has joined
	check(str(stale[2]).contains("gone"), "take back after the game was played: \"That offer is gone.\" (%s)" % str(stale[2]))
	items._structures["table"] = {"comfort": "fine_table"}   # an iron table's comfort
	check(games.is_table(items, TABLE), "every table kind counts (comfort ends with \"table\")")
	items._structures["table"] = {"comfort": "table", "use": "work"}
	check(not games.is_table(items, TABLE), "a work table (a station with a use) is no dice table")
	items._structures["table"] = {"comfort": "table"}

	var real = DialogueScript.new()
	real.items = items
	real.send_say = dlg.send_say
	dlg.said.clear()
	real.talk(1, "dice:%d" % TABLE, -1)
	check(not last(1).is_empty() and str(last(1)[1]) == "dice:%d" % TABLE, "ServerDialogue.talk routes \"dice:\" ids to the dice table")

	print("inn games: %d failures" % failures)
	quit(1 if failures > 0 else 0)
