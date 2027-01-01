extends SceneTree

# PR-D (TOWN_HALL_TO_DAY21_PLAN.md E3; src/stream/npc_dice.gd): the money rule for a table game with a townsman. His one stake (1, or 2
# with 100+ copper), sociability 50+, the player seated within 3 m, one game a player an evening, 20 copper kept above his winter need
# (the need counts in autumn and winter), the town fire counts as a seat, one ask an evening, and a no costs no liking. Also the
# townsman who joins a player's dice offer (inn_games.gd) and the data check that an evening's stakes stay under a day's wage.
#   godot --headless --path . --script res://src/worldgen/tools/test_npc_dice.gd

const NpcDice := preload("res://src/stream/npc_dice.gd")
const InnCardsScript := preload("res://src/stream/inn_cards.gd")
const InnGamesScript := preload("res://src/stream/inn_games.gd")
const InnWeekScript := preload("res://src/stream/inn_week.gd")

const DAY_S := 86400.0

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeItems:
	extends RefCounted
	var copper: int = 100
	var force: int = 0   # > 0: each throw of the player's gives this
	var notices: Array = []
	var _peer_key: Dictionary = {7: "p_a", 8: "p_b"}
	var _stance: Dictionary = {7: 2, 8: 2}   # 2 = seated
	var pos: Dictionary = {7: Vector3(1, 0, 0), 8: Vector3(1, 0, 0)}
	var season: String = "summer"
	var day: int = 3

	func peer_ids() -> Array:
		return _peer_key.keys()

	func key_of(peer: int) -> String:
		return str(_peer_key.get(peer, ""))

	func _shown_name(_peer: int) -> String:
		return "Ada"

	func _game_day() -> int:
		return day

	func position_of(peer: int) -> Variant:
		return pos.get(peer, null)

	func item_pos_of(_id: int) -> Variant:
		return Vector3.ZERO

	func _season_of(_at: Vector3) -> String:
		return season

	func attributes_of(_peer: int) -> Dictionary:
		return {"strength": 50.0}

	func roll_amount(_peer: int, rng: RandomNumberGenerator, lo: int, hi: int) -> int:
		return clampi(force, lo, hi) if force > 0 else rng.randi_range(lo, hi)

	func roll_chance(_peer: int, rng: RandomNumberGenerator, p: float) -> bool:
		return rng.randf() < p

	func take_coins(_peer: int, n: int) -> bool:
		if n < 0 or copper < n:
			return false

		copper -= n
		return true

	func add_coins(_peer: int, n: int, _source: String = "pickup") -> void:
		copper += n

	func _say(peer: int, text: String) -> void:
		notices.append([peer, text])


class FakeNpcs:
	extends RefCounted
	var npcs: Dictionary = {"kel": {"name": "Kellan", "voice": "kel", "pos": Vector3(0, 0, 0)}}


class FakeTown:
	extends RefCounted
	var evening_seats: Dictionary = {}
	var staff: Dictionary = {}
	var _dirty: bool = false
	var now: float = 3.0 * DAY_S + 19.0 * 3600.0
	var cfg: Dictionary = {"winter_save": {"on": true}, "day": {"meals_copper": 16, "fire_ring_m": 4.0}, "food": {"winter_days": 91}}
	var t: Dictionary = {"id": "t1", "x": 0.0, "z": 0.0, "works": [], "homes": {}, "centre": {"stone": [10.0, 0.0]}}
	var items = null
	var npcs = null

	func _now() -> float:
		return now

	func _day(s: float) -> int:
		return int(floor(s / DAY_S))

	func town_of(_id: String) -> Dictionary:
		return t

	func _home_of(_t: Dictionary, _id: String) -> String:
		return ""

	func _on_output(_rec: Dictionary) -> bool:
		return false


class FakeDlg:
	extends RefCounted
	var items: FakeItems = FakeItems.new()
	var town: FakeTown = FakeTown.new()
	var npcs: FakeNpcs = FakeNpcs.new()
	var inn_week = InnWeekScript.new()
	var inn_cards = null
	var send_say: Callable
	var said: Array = []

	func _say(_peer: int, _npc: Dictionary, text: String, _voice: String, choices: Array, ends: bool) -> void:
		said.append([text, choices, ends])

	func last() -> Array:
		return ["", [], true] if said.is_empty() else said[-1]


func choice_of(dlg: FakeDlg, text: String) -> int:
	return (dlg.last()[1] as Array).find(text)


func _fresh() -> FakeDlg:
	var dlg: FakeDlg = FakeDlg.new()
	dlg.town.items = dlg.items
	dlg.town.npcs = dlg.npcs
	dlg.town.staff["kel"] = {"id": "kel", "name": "Kellan", "town": "t1", "purse": 50, "traits": {"sociability": 60}}
	dlg.town.evening_seats = {"t1": {0: "kel"}}
	return dlg


# Opens his table page, picks `game`, and stakes the first stake offered. What he says last.
func _play(cards, dlg: FakeDlg, peer: int, game: String) -> String:
	cards.open(dlg, peer, dlg.items.key_of(peer), "kel")
	cards.pick(dlg, peer, "kel", choice_of(dlg, game))

	if (dlg.last()[1] as Array).size() >= 2:
		cards.pick(dlg, peer, "kel", 0)

	return str(dlg.last()[0])


func _init() -> void:
	var rule: Dictionary = NpcDice.rule_data()
	check(NpcDice.on(rule) and int(rule.get("stake", 0)) == 1 and int(rule.get("stake_rich", 0)) == 2 and int(rule.get("social_min", 0)) == 50, "inn_games.json: the E3 rule is on, 1 or 2 copper, sociability 50")

	# A day's wage against the most a player can stake in one evening: about 6 townsmen within 3 m of one seat, each one game.
	var town_cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town.json"))
	var wage: int = int(town_cfg.get("pay", {}).get("base_copper", 16)) if typeof(town_cfg) == TYPE_DICTIONARY else 16
	check(int(rule["stake_rich"]) * 6 < wage, "an evening's stakes (%d) stay under a day's wage (%d)" % [int(rule["stake_rich"]) * 6, wage])

	check(NpcDice.stake(rule, 99) == 1 and NpcDice.stake(rule, 100) == 2, "his stake: 1 copper, 2 with 100 in his purse")

	var cards = InnCardsScript.new()
	cards.rng.seed = 101
	var dlg: FakeDlg = _fresh()

	# The stake page offers only his stake.
	cards.open(dlg, 7, "p_a", "kel")
	cards.pick(dlg, 7, "kel", choice_of(dlg, "Dice."))
	check(dlg.last()[1] == ["1 copper.", "Not now."], "the stake page offers only his 1 copper (%s)" % str(dlg.last()[1]))
	cards.pick(dlg, 7, "kel", 0)
	var line: String = str(dlg.last()[0])
	check(line.begins_with("You throw") and dlg.items.copper + int(dlg.town.staff["kel"]["purse"]) == 150, "a game for 1 copper: no copper made or lost between them (%s)" % line)
	check(dlg.last()[1] == ["Good night."], "after the game: no \"Again\", only good night")
	check(NpcDice.played(dlg.town, "kel", "p_a") and int(dlg.town.staff["kel"]["dice_day"]["p_a"]) == 3, "the game is noted for tonight")

	# One game a player an evening; another player may still play; the next evening again.
	var money: int = dlg.items.copper + int(dlg.town.staff["kel"]["purse"])
	check(_play(cards, dlg, 7, "Twenty-one.").contains("One game a night") and dlg.items.copper + int(dlg.town.staff["kel"]["purse"]) == money, "a second game tonight (even another kind): he says no, nothing moves")
	check(_play(cards, dlg, 8, "Dice.").begins_with("You throw"), "another seated player may play him tonight")
	dlg.town.now += DAY_S
	check(_play(cards, dlg, 7, "Dice.").begins_with("You throw"), "the next evening: a game again")
	check((dlg.town.staff["kel"]["dice_day"] as Dictionary).size() == 1, "older days are dropped from his book")

	# Sociability under 50.
	dlg = _fresh()
	dlg.town.staff["kel"]["traits"]["sociability"] = 49
	check(_play(cards, dlg, 7, "Dice.").contains("keep to my own meal") and dlg.items.copper == 100, "sociability 49: he does not play")

	# The player must sit within 3 m.
	dlg = _fresh()
	dlg.items._stance[7] = 0
	check(_play(cards, dlg, 7, "Dice.").contains("Sit down by me") and dlg.items.copper == 100, "a player standing: sit first")
	dlg.items._stance[7] = 2
	dlg.items.pos[7] = Vector3(3.5, 0, 0)
	check(_play(cards, dlg, 7, "Dice.").contains("Sit down by me"), "a player seated 3.5 m away: too far")
	dlg.items.pos[7] = Vector3(2.9, 0, 0)
	check(_play(cards, dlg, 7, "Dice.").begins_with("You throw"), "seated 2.9 m away: he plays")

	# His winter coin: 20 copper above the need after the stake. In summer the need does not count.
	dlg = _fresh()
	dlg.town.staff["kel"]["purse"] = 20
	check(_play(cards, dlg, 7, "Dice.").contains("for the winter") and int(dlg.town.staff["kel"]["purse"]) == 20, "summer, 20 copper: the stake would leave 19, he keeps it")
	dlg.town.staff["kel"]["purse"] = 21
	check(_play(cards, dlg, 7, "Dice.").begins_with("You throw"), "summer, 21 copper: he plays")
	dlg = _fresh()
	dlg.items.season = "autumn"
	dlg.town.staff["kel"]["purse"] = 200
	check(_play(cards, dlg, 7, "Dice.").contains("for the winter"), "autumn: 91 days of meals (1456) not saved, he keeps his coin")
	dlg.town.staff["kel"]["account_copper"] = 1456 + 20
	check(_play(cards, dlg, 7, "Dice.").begins_with("You throw") and str(dlg.said[-2][1]) == str(["2 copper.", "Not now."]), "autumn, the need saved: he plays, for 2 copper with 200 in his purse")

	# The town fire counts as a seat (TownEvening.sat_down at the fire: out_day, out_until; near the founding stone).
	dlg = _fresh()
	dlg.town.evening_seats = {}
	check(not cards.seated(dlg, "kel"), "no inn seat and not out tonight: not at the table")
	dlg.town.staff["kel"]["out_day"] = 3
	dlg.town.staff["kel"]["out_until"] = dlg.town.now + 3600.0
	dlg.npcs.npcs["kel"]["pos"] = Vector3(6, 0, 0)   # 4 m from the stone at (10, 0)
	check(cards.seated(dlg, "kel"), "out tonight on the fire ring: at the table")
	dlg.npcs.npcs["kel"]["pos"] = Vector3(-10, 0, 0)
	check(not cards.seated(dlg, "kel"), "out tonight but 20 m from the fire: not at the table")
	dlg.npcs.npcs["kel"]["pos"] = Vector3(6, 0, 0)
	dlg.town.staff["kel"]["out_until"] = dlg.town.now - 1.0
	check(not cards.seated(dlg, "kel"), "his evening is over: not at the table")

	# He asks once an evening, one seated player near him; a no moves no liking.
	dlg = _fresh()
	var rec: Dictionary = dlg.town.staff["kel"]
	rec["out_day"] = 3
	rec["out_until"] = dlg.town.now + 3600.0
	dlg.town.now -= 12.0 * 3600.0   # 07:00, breakfast at the inn: seated, but not out tonight
	rec["out_until"] = 0.0
	NpcDice.ask(rule, dlg.town, rec)
	check(dlg.items.notices.is_empty() and not rec.has("dice_ask"), "at breakfast: no ask, and the evening's ask is kept")
	dlg.town.now += 12.0 * 3600.0
	rec["out_until"] = dlg.town.now + 3600.0
	rec["role"] = "guard"
	NpcDice.ask(rule, dlg.town, rec)
	check(dlg.items.notices.is_empty(), "a guard (no game in his talk) does not ask")
	rec["role"] = "worker"
	rec["players"] = {"p_a": [42.0, 3, 0.0, 3]}   # his liking of p_a (npc_player_friends.gd rows)
	var liking_before: String = JSON.stringify(rec["players"]) + JSON.stringify(rec.get("known", {}))
	NpcDice.ask(rule, dlg.town, rec)
	check(dlg.items.notices.size() == 1 and str(dlg.items.notices[0][1]).begins_with("Kellan: A throw of dice, friend? 1 copper."), "he asks one seated player near him (%s)" % str(dlg.items.notices))
	NpcDice.ask(rule, dlg.town, rec)
	check(dlg.items.notices.size() == 1, "at most once an evening")
	cards.open(dlg, 7, "p_a", "kel")
	cards.pick(dlg, 7, "kel", choice_of(dlg, "Not now."))
	check(str(dlg.last()[0]).contains("Good night") and dlg.items.copper == 100 and JSON.stringify(rec["players"]) + JSON.stringify(rec.get("known", {})) == liking_before, "the player says no: nothing moves, no liking lost")
	dlg.town.now += DAY_S
	rec["out_day"] = 4
	rec["out_until"] = dlg.town.now + 3600.0
	dlg.items._stance = {7: 0, 8: 0}
	NpcDice.ask(rule, dlg.town, rec)
	check(dlg.items.notices.size() == 1, "nobody seated near him: no ask")
	rec["traits"]["sociability"] = 40
	dlg.items._stance = {7: 2, 8: 2}
	NpcDice.ask(rule, dlg.town, rec)
	check(dlg.items.notices.size() == 1, "a shy townsman does not ask")

	# A townsman who joins a player's dice offer (inn_games.gd): the same rule, with the table's own reach for the seat.
	dlg = _fresh()
	cards = InnCardsScript.new()
	dlg.inn_cards = cards
	var games = InnGamesScript.new()
	check(games._townsman(dlg, 5, 1, 7) == "kel", "a 1-copper offer: he joins")
	check(games._townsman(dlg, 5, 5, 7) == "", "a 5-copper offer: over his stake, not offered")
	NpcDice.note_game(dlg.town, "kel", "p_a")
	check(games._townsman(dlg, 5, 1, 7) == "" and games._townsman(dlg, 5, 1, 8) == "kel", "played p_a tonight: not offered to p_a, still to p_b")

	# The rule off: the old stakes.
	dlg = _fresh()
	cards = InnCardsScript.new()
	cards.cfg()["npc_rule"] = {"on": false}
	cards.open(dlg, 7, "p_a", "kel")
	cards.pick(dlg, 7, "kel", choice_of(dlg, "Dice."))
	check(dlg.last()[1] == ["1 copper.", "5 copper.", "10 copper.", "Not now."], "the rule off: 1, 5 and 10 copper as before")

	print("test_npc_dice: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
