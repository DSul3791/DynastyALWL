extends RefCounted
# Town contests (NEW_LOOPS.md idea 2, /mnt/project-files/design/FAIR_CONTESTS_PLAN.md v2; Claude's picks, open to Dave). Each town whose job
# board stands posts a contest every period_s of real time, start_after_s before it starts: a road race (out along the town's road to its
# farthest finished point within road_max_m and back to the board) or a fishing match (the heaviest one fish within fish_m of the board).
# Players enter at the board for a fee; two town workers take part with set scores by the town's growth stage. The pot is the fees + purse
# copper from the town funds, paid 60/30/10 among players and town workers; a town worker's share and the rest go back to the funds, so a
# player behind both town workers gets nothing. All times are real seconds (a game hour is only 2.5 real minutes). Only the player's own
# things are used (R-NPC-TOWN-STORES). Saved with the items save set (save_state, load_state); a restart during a contest pays each fee back
# when that character next comes in.

const RACE := "race"
const FISH := "fish"
const CFG_PATH := "res://data/npcs/contests.json"
const TICK_S := 0.25

var cfg: Dictionary = {"period_s": 25200.0, "start_after_s": 3600.0, "warn_s": 600.0, "fee": 5, "purse": 20, "shares": [0.6, 0.3, 0.1],
	"start_m": 15.0, "turn_m": 6.0, "road_max_m": 300.0, "road_min_m": 60.0, "race_s": 600.0, "fish_s": 1800.0, "fish_m": 1000.0,
	"jump_m": 15.0, "keep": 5, "workers": {}}
var towns: Callable          # () -> Array of town Dictionaries (server_town.towns): read only, but for funds through add_funds
var board_at: Callable       # (town) -> Vector3 or null: where the town's job board sign stands (built only)
var stage_of: Callable       # (town) -> String: the town's growth stage name (town_growth.stage_name)
var day_wages: Callable      # (town) -> int: copper the town pays its staff a day
var add_funds: Callable      # (town, copper): adds to (or, below 0, takes from) the town funds and marks the town for saving
var online: Callable         # () -> Array of peers in the game
var key_of: Callable         # (peer) -> character key, "" none
var name_of: Callable        # (key) -> the name to show
var position_of: Callable    # (peer) -> Vector3 or null
var say: Callable            # (peer, text)
var take_coins: Callable     # (peer, copper) -> bool, all or nothing
var add_coins: Callable      # (peer, copper)
var riding: Callable         # (peer) -> bool: on an animal or pulling a cart (out of a race)
var admin_on: Callable       # (peer) -> bool: admin mode is on (out of a contest)
var rep_step: Callable       # (peer, town): one town reputation step (G7), for beating both town workers
var now_s: Callable = func() -> float: return Time.get_unix_time_from_system()
var save_soon: Callable      # () -> void

var state: Dictionary = {}   # town id -> {"next": unix s of the next posting, "n": contests posted, "on": the contest or {}, "results": [last keep]}
var owed: Dictionary = {}    # character key -> copper paid back on joining (fees of a contest a restart cut off)
var _tick_in: float = 0.0
var _last_at: Dictionary = {}   # peer -> Vector3 at the last race look (a jump in place is out)


func _init() -> void:
	if FileAccess.file_exists(CFG_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CFG_PATH))

		if parsed is Dictionary:
			for k in parsed:
				if cfg.has(k):
					cfg[k] = parsed[k]


func tick(real_dt: float) -> void:
	_tick_in -= real_dt

	if _tick_in > 0.0 or not towns.is_valid():
		return

	_tick_in = TICK_S
	var now: float = float(now_s.call())

	for t in towns.call():
		var spot: Variant = board_at.call(t) if board_at.is_valid() else null

		if spot == null:
			continue

		var st: Dictionary = _state(t)
		var on: Dictionary = st["on"]

		if on.is_empty():
			if now >= float(st["next"]):
				_post(t, st, spot, now)
		elif str(on["phase"]) == "posted":
			if not bool(on.get("warned", false)) and now >= float(on["start"]) - float(cfg["warn_s"]):
				on["warned"] = true
				_tell_circle(t, "The %s at the %s job board starts in %d minutes." % [_kind_name(on), str(t.get("name", "town")), int(cfg["warn_s"] / 60.0)])

			if now >= float(on["start"]):
				_start(t, st, spot, now)
		elif str(on["phase"]) == "running":
			if str(on["kind"]) == RACE:
				_race_look(t, on, spot, now)

			if now >= float(on["end"]) or (str(on["kind"]) == RACE and _all_done(on)):
				_finish(t, st, now)


func _state(t: Dictionary) -> Dictionary:
	var id: String = str(t.get("id", ""))

	if not state.has(id):
		state[id] = {"next": float(now_s.call()), "n": 0, "on": {}, "results": []}   # a town whose board stands posts its first contest now

	return state[id]


# --- Posting and entry ---

func _post(t: Dictionary, st: Dictionary, spot: Vector3, now: float) -> void:
	st["next"] = now + float(cfg["period_s"])

	if day_wages.is_valid() and int(t.get("funds_copper", 0)) < maxi(int(day_wages.call(t)), int(cfg["purse"])):
		return   # the town cannot put up the purse: no contest this time

	var turn: Variant = road_turn(t, spot)
	var kind: String = RACE if turn != null and int(st["n"]) % 2 == 0 else FISH   # the kinds take turns; no road long enough: a fishing match
	st["n"] = int(st["n"]) + 1
	st["on"] = {"kind": kind, "phase": "posted", "start": now + float(cfg["start_after_s"]), "entrants": {}, "fees": 0}

	if turn != null:
		st["on"]["turn"] = [(turn as Vector3).x, (turn as Vector3).z]
		st["on"]["leg_m"] = Vector2((turn as Vector3).x - spot.x, (turn as Vector3).z - spot.z).length()

	_tell_circle(t, "The %s job board posts a %s: it starts in about %d minutes. Enter at the board for %d copper." % [str(t.get("name", "town")), _kind_name(st["on"]), int(cfg["start_after_s"] / 60.0), int(cfg["fee"])])
	_save()


# The farthest finished road point within road_max_m of the board (and at least road_min_m away), or null.
func road_turn(t: Dictionary, spot: Vector3) -> Variant:
	var best: Variant = null
	var best_d: float = float(cfg["road_min_m"])

	for j in t.get("jobs", []):
		if str(j.get("kind", "")) != "road" or str(j.get("state", "")) != "done":
			continue

		for end in [j.get("a", []), j.get("b", [])]:
			if (end as Array).size() < 2:
				continue

			var d: float = Vector2(float(end[0]) - spot.x, float(end[1]) - spot.z).length()

			if d >= best_d and d <= float(cfg["road_max_m"]):
				best_d = d
				best = Vector3(float(end[0]), spot.y, float(end[1]))

	return best


# A player's entry at the board ("Enter the contest"): the line said back.
func enter(peer: int, t: Dictionary) -> String:
	var on: Dictionary = _state(t)["on"]
	var key: String = str(key_of.call(peer)) if key_of.is_valid() else ""

	if on.is_empty() or str(on["phase"]) != "posted":
		return "No contest is open for entry now. The board posts the next one an hour before it starts."

	if key == "" or (on["entrants"] as Dictionary).has(key):
		return "You have entered this %s already." % _kind_name(on)

	if admin_on.is_valid() and bool(admin_on.call(peer)):
		return "Turn admin mode off to enter a contest."

	if not take_coins.is_valid() or not bool(take_coins.call(peer, int(cfg["fee"]))):
		return "The entry costs %d copper." % int(cfg["fee"])

	on["entrants"][key] = {"score": -1.0, "out": false, "leg": 0}
	on["fees"] = int(on["fees"]) + int(cfg["fee"])
	_save()
	return "You enter the %s. Be here at the board when it starts, in about %d minutes." % [_kind_name(on), maxi(1, ceili((float(on["start"]) - float(now_s.call())) / 60.0))] if str(on["kind"]) == RACE else "You enter the fishing match. It starts in about %d minutes; then the heaviest fish you catch within %d m of the board counts." % [maxi(1, ceili((float(on["start"]) - float(now_s.call())) / 60.0)), int(cfg["fish_m"])]


# A contest is open for entry at this town's board now.
func open_for_entry(t: Dictionary) -> bool:
	var on: Dictionary = _state(t)["on"]
	return not on.is_empty() and str(on["phase"]) == "posted"


func fee() -> int:
	return int(cfg["fee"])


# The board's notice lines: the open contest, then the last results.
func notice_lines(t: Dictionary) -> Array:
	var st: Dictionary = _state(t)
	var on: Dictionary = st["on"]
	var out: Array = []

	if not on.is_empty() and str(on["phase"]) == "posted":
		out.append("Contest: a %s starts in about %d minutes. Enter here for %d copper; the pot is the fees and %d copper from the town." % [_kind_name(on), maxi(1, ceili((float(on["start"]) - float(now_s.call())) / 60.0)), int(cfg["fee"]), int(cfg["purse"])])
	elif not on.is_empty():
		out.append("Contest: a %s is on now." % _kind_name(on))

	for r in st["results"]:
		out.append(str(r))

	return out


func _kind_name(on: Dictionary) -> String:
	return "road race" if str(on.get("kind", "")) == RACE else "fishing match"


# --- Running ---

func _start(_t: Dictionary, st: Dictionary, spot: Vector3, now: float) -> void:
	var on: Dictionary = st["on"]

	if (on["entrants"] as Dictionary).is_empty():
		st["on"] = {}   # nobody entered: nothing happens
		_save()
		return

	on["phase"] = "running"
	on["end"] = now + float(cfg["race_s"] if str(on["kind"]) == RACE else cfg["fish_s"])

	for key in on["entrants"]:
		var peer: int = _peer_of(key)
		var at: Variant = position_of.call(peer) if peer != 0 and position_of.is_valid() else null

		if str(on["kind"]) == RACE and (at == null or (at as Vector3).distance_to(spot) > float(cfg["start_m"])):
			on["entrants"][key]["out"] = true

			if peer != 0:
				say.call(peer, "You were not at the job board when the road race started, so you are out of it.")

			continue

		if peer != 0:
			_last_at[peer] = at
			say.call(peer, "Go! Run to the end of the town's road and back to the job board." if str(on["kind"]) == RACE else "The fishing match starts now: %d minutes. The heaviest fish within %d m of the board counts." % [int(float(cfg["fish_s"]) / 60.0), int(cfg["fish_m"])])

	_save()


func _race_look(_t: Dictionary, on: Dictionary, spot: Vector3, now: float) -> void:
	var turn: Vector3 = Vector3(float(on["turn"][0]), spot.y, float(on["turn"][1]))

	for key in on["entrants"]:
		var e: Dictionary = on["entrants"][key]

		if bool(e["out"]) or float(e["score"]) >= 0.0:
			continue

		var peer: int = _peer_of(key)
		var at: Variant = position_of.call(peer) if peer != 0 and position_of.is_valid() else null

		if at == null:
			e["out"] = true   # left the game during the race
			continue

		var here: Vector3 = at
		var why: String = ""

		if admin_on.is_valid() and bool(admin_on.call(peer)):
			why = "admin mode"
		elif riding.is_valid() and bool(riding.call(peer)):
			why = "riding or pulling a cart"
		elif _last_at.has(peer) and Vector2(here.x - (_last_at[peer] as Vector3).x, here.z - (_last_at[peer] as Vector3).z).length() > float(cfg["jump_m"]):
			why = "a jump in place"

		_last_at[peer] = here

		if why != "":
			e["out"] = true
			say.call(peer, "You are out of the road race (%s)." % why)
			continue

		if int(e["leg"]) == 0 and Vector2(here.x - turn.x, here.z - turn.z).length() <= float(cfg["turn_m"]):
			e["leg"] = 1
			say.call(peer, "The turn! Now back to the job board.")
		elif int(e["leg"]) == 1 and Vector2(here.x - spot.x, here.z - spot.z).length() <= float(cfg["turn_m"]):
			e["score"] = now - (float(on["end"]) - float(cfg["race_s"]))
			say.call(peer, "You are home in %d seconds." % roundi(float(e["score"])))


func _all_done(on: Dictionary) -> bool:
	for key in on["entrants"]:
		var e: Dictionary = on["entrants"][key]

		if not bool(e["out"]) and float(e["score"]) < 0.0:
			return false

	return true


# A caught fish (server_items, beside trophies.fish): counts in a running fishing match when caught within fish_m of the board.
func fish_caught(peer: int, grams: int, at: Vector3) -> void:
	var key: String = str(key_of.call(peer)) if key_of.is_valid() else ""

	if key == "" or not towns.is_valid() or (admin_on.is_valid() and bool(admin_on.call(peer))):
		return

	for t in towns.call():
		var on: Dictionary = _state(t)["on"]
		var spot: Variant = board_at.call(t) if board_at.is_valid() else null

		if on.is_empty() or str(on["kind"]) != FISH or str(on["phase"]) != "running" or spot == null or not (on["entrants"] as Dictionary).has(key):
			continue

		if Vector2(at.x - (spot as Vector3).x, at.z - (spot as Vector3).z).length() > float(cfg["fish_m"]):
			continue

		var e: Dictionary = on["entrants"][key]

		if grams > int(e["score"]):
			e["score"] = float(grams)
			say.call(peer, "Your best fish in the match: %.1f kg." % (grams / 1000.0))


# --- The end and the prizes ---

func _finish(t: Dictionary, st: Dictionary, _now: float) -> void:
	var on: Dictionary = st["on"]
	var race: bool = str(on["kind"]) == RACE
	var rows: Array = []   # [name, score, key ("" = a town worker)]
	var workers: Dictionary = cfg["workers"].get(stage_of.call(t) if stage_of.is_valid() else "", cfg["workers"].get("settlement", {}))

	for w in workers.get(str(on["kind"]), []):   # race: [name, pace m/s] (time = out and back at that pace); fish: [name, grams]
		rows.append([str(w[0]), 2.0 * float(on.get("leg_m", 0.0)) / maxf(float(w[1]), 0.1) if race else float(w[1]), ""])

	for key in on["entrants"]:
		var e: Dictionary = on["entrants"][key]

		if not bool(e["out"]) and float(e["score"]) > 0.0:
			rows.append([str(name_of.call(key)) if name_of.is_valid() else "A player", float(e["score"]), key])

	rows.sort_custom(func(a, b) -> bool: return float(a[1]) < float(b[1]) if race else float(a[1]) > float(b[1]))
	var pot: int = int(on["fees"]) + int(cfg["purse"])

	var paid: int = 0
	var lines: Array = []

	for i in mini(rows.size(), (cfg["shares"] as Array).size()):
		var prize: int = floori(pot * float(cfg["shares"][i]))
		var row: Array = rows[i]
		lines.append("%s %s (%s)" % [["1st", "2nd", "3rd"][mini(i, 2)], row[0], ("%d s" % roundi(float(row[1]))) if race else ("%.1f kg" % (float(row[1]) / 1000.0))])

		if str(row[2]) == "" or not rows.slice(i + 1).any(func(r) -> bool: return str(r[2]) == ""):
			continue   # a town worker's prize, and a player's behind both town workers, stays with the town

		paid += prize
		_pay(str(row[2]), prize)

	if add_funds.is_valid():
		add_funds.call(t, int(on["fees"]) - paid)   # the purse came from the funds: the town gets the fees less the players' prizes

	_rep_beaters(t, rows)   # a player ahead of both town workers gets a reputation step
	var said: String = "%s %s: %s." % [str(t.get("name", "town")), _kind_name(on), ", ".join(lines) if not lines.is_empty() else "nobody finished"]
	st["results"].push_front(said)

	while (st["results"] as Array).size() > int(cfg["keep"]):
		(st["results"] as Array).pop_back()

	_tell_circle(t, said)
	st["on"] = {}
	_save()


# Each player ranked ahead of every town worker gets one town reputation step.
func _rep_beaters(t: Dictionary, rows: Array) -> void:
	if not rep_step.is_valid():
		return

	for row in rows:
		if str(row[2]) == "":
			return   # the first town worker in the ranking: the players after it did not beat both

		var peer: int = _peer_of(str(row[2]))

		if peer != 0:
			rep_step.call(peer, t)


func _pay(key: String, copper: int) -> void:
	if copper <= 0:
		return

	var peer: int = _peer_of(key)

	if peer != 0 and add_coins.is_valid():
		add_coins.call(peer, copper)
		say.call(peer, "You win %d copper in the contest." % copper)
	else:
		owed[key] = int(owed.get(key, 0)) + copper


# A character came into the game: copper owed to them (a prize while away, a fee a restart cut off).
func joined(peer: int) -> void:
	var key: String = str(key_of.call(peer)) if key_of.is_valid() else ""
	var at: Variant = position_of.call(peer) if position_of.is_valid() else null

	if at != null and towns.is_valid() and say.is_valid():   # a player who comes in inside a town's circle hears its open contest
		for t in towns.call():
			if open_for_entry(t) and Vector2((at as Vector3).x - float(t.get("x", 0.0)), (at as Vector3).z - float(t.get("z", 0.0))).length() <= float(t.get("radius_m", 200.0)):
				say.call(peer, str(notice_lines(t)[0]))

	if key == "" or not owed.has(key):
		return

	var copper: int = int(owed[key])
	owed.erase(key)

	if add_coins.is_valid():
		add_coins.call(peer, copper)
		say.call(peer, "You get %d copper owed to you from a town contest." % copper)

	_save()


func forget_peer(peer: int) -> void:
	_last_at.erase(peer)


func _peer_of(key: String) -> int:
	if not online.is_valid():
		return 0

	for peer in online.call():
		if str(key_of.call(peer)) == key:
			return int(peer)

	return 0


func _tell_circle(t: Dictionary, text: String) -> void:
	if not online.is_valid() or not say.is_valid():
		return

	for peer in online.call():
		var at: Variant = position_of.call(peer) if position_of.is_valid() else null

		if at != null and Vector2((at as Vector3).x - float(t.get("x", 0.0)), (at as Vector3).z - float(t.get("z", 0.0))).length() <= float(t.get("radius_m", 200.0)):
			say.call(peer, text)


# A world reset (the towns go): the contests go too; an open contest's fees are owed back.
func reset() -> void:
	for id in state:
		for key in state[id].get("on", {}).get("entrants", {}):
			owed[key] = int(owed.get(key, 0)) + int(cfg["fee"])

	state.clear()
	_save()


# --- Saving ---

func _save() -> void:
	if save_soon.is_valid():
		save_soon.call()


func save_state() -> Dictionary:
	return {"version": 1, "state": state, "owed": owed}


# A contest that a restart cut off is called off: each entrant's fee is owed back (paid on joining); the next posting stays.
func load_state(saved: Variant) -> void:
	if not (saved is Dictionary):
		return

	state = saved.get("state", {}) if saved.get("state", {}) is Dictionary else {}
	owed = saved.get("owed", {}) if saved.get("owed", {}) is Dictionary else {}

	for id in state:
		var on: Dictionary = state[id].get("on", {})

		for key in on.get("entrants", {}):
			owed[key] = int(owed.get(key, 0)) + int(cfg["fee"])

		state[id]["on"] = {}
		state[id]["results"] = state[id].get("results", []) if state[id].get("results", []) is Array else []
