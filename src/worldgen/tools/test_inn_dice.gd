extends SceneTree

# G17 inn life, slice 2 (22 Dec 2026): a game of dice with the innkeeper (town_talk.json innkeeper nodes "dice", "dice_1/5/10",
# effect inn_dice): two dice each, the higher total takes the stake, a tie gives the stake back, DICE_PER_DAY games a game day,
# the player's throw through luck (ServerDialogue.inn_dice).
#   godot --headless --path . --script res://src/worldgen/tools/test_inn_dice.gd

const DialogueScript := preload("res://src/stream/server_dialogue.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeItems:
	extends RefCounted
	var copper: int = 0
	var day: int = 3
	var lucky: bool = false   # true: every throw of the player's is a 6 (stands in for luck's nudge, server_items.gd roll_amount)

	func _game_day() -> int:
		return day

	func key_of(_peer: int) -> String:
		return "p_test"

	func _shown_name(_peer: int) -> String:
		return "Tester"

	func roll_amount(_peer: int, rng: RandomNumberGenerator, lo: int, hi: int) -> int:
		return hi if lucky else rng.randi_range(lo, hi)

	func take_coins(_peer: int, n: int) -> bool:
		if n < 0 or copper < n:
			return false

		copper -= n
		return true

	func add_coins(_peer: int, n: int, _source: String = "pickup") -> void:
		copper += n


func _init() -> void:
	var fake: FakeItems = FakeItems.new()
	var dlg = DialogueScript.new()
	dlg.items = fake
	dlg.dice_rng.seed = 2212

	fake.copper = 3
	check(dlg.inn_dice(7, "p_poor", 5).contains("Come back with 5 copper") and fake.copper == 3, "no stake in the purse: no game, no coin taken")

	var wins: int = 0
	var losses: int = 0
	var ties: int = 0
	var bad: int = 0

	for _n in 400:
		fake.copper = 50
		fake.day = _n   # a new game day each game: the daily limit is tested below
		var said: String = dlg.inn_dice(7, "p_many", 5)

		if said.contains("You win 5"):
			wins += 1
			bad += 0 if fake.copper == 55 else 1
		elif said.contains("A tie"):
			ties += 1
			bad += 0 if fake.copper == 50 else 1
		elif said.contains("I win 5"):
			losses += 1
			bad += 0 if fake.copper == 45 else 1
		else:
			bad += 1

	check(bad == 0, "each win, tie and loss moves the right copper, every answer has a result (%d wrong)" % bad)
	check(wins + ties + losses == 400 and wins > 100 and losses > 100 and ties > 10, "400 games: %d wins, %d ties, %d losses" % [wins, ties, losses])
	check(absi(wins - losses) < 80, "the odds are fair (wins %d, losses %d)" % [wins, losses])

	fake.day = 1000
	fake.copper = 1000
	var stopped: int = 0

	for _g in dlg.DICE_PER_DAY + 3:
		stopped += 1 if dlg.inn_dice(7, "p_day", 1).contains("enough dice for today") else 0

	check(stopped == 3, "DICE_PER_DAY games a game day, then the innkeeper stops (%d refused)" % stopped)
	fake.day = 1001
	check(dlg.inn_dice(7, "p_day", 1).begins_with("You throw"), "a new game day: dice again")

	fake.lucky = true
	fake.copper = 50
	var lucky_said: String = dlg.inn_dice(7, "p_lucky", 5)
	check(lucky_said.begins_with("You throw 6 and 6"), "the player's throw goes through roll_amount (luck): %s" % lucky_said)
	fake.lucky = false

	fake.copper = 100
	dlg._line_over = ""
	dlg._apply(7, "player_x", "inn_a", [{"inn_dice": 500}])
	check(str(dlg._line_over).begins_with("You throw") and absi(fake.copper - 100) <= dlg.MAX_STAKE, "the effect plays one game, stake at most MAX_STAKE (%d copper left)" % fake.copper)

	var talk: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town_talk.json"))
	var inn: Dictionary = talk["roles"]["innkeeper"]["nodes"]
	check((inn["post"]["choices"] as Array).any(func(c): return str(c.get("goto", "")) == "dice"), "the innkeeper offers \"A game of dice?\"")

	for stake in [1, 5, 10]:
		var node: Dictionary = inn.get("dice_%d" % stake, {})
		var plays: bool = (node.get("effects", []) as Array).any(func(e): return int(e.get("inn_dice", 0)) == stake)
		var again: bool = (node.get("choices", []) as Array).any(func(c): return str(c.get("goto", "")) == "dice_%d" % stake)
		check(plays and again and (inn["dice"]["choices"] as Array).any(func(c): return str(c.get("goto", "")) == "dice_%d" % stake), "the %d copper stake plays and offers \"Again.\"" % stake)

	print("inn dice: %d failures" % failures)
	quit(1 if failures > 0 else 0)
