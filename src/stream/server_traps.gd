extends RefCounted

const SpawnZones := preload("res://src/stream/spawn_zones.gd")

# Snares (Steve 2026-10-25; data/animals/traps.json): a set snare_trap struct catches small game. The items module owns the records;
# the animals and trails come in through its hooks (animal_snare, trail_strength, run_distance). A catch lays the species' carcass
# in the snare, so the knife flow, parts and rot are the carcass module's; E on the snare takes it whole and sets the snare again (collect). Other trap kinds (traps.json "kinds", the Bird trap of
# Part C plan 3) work the same way with their own numbers laid over the snare's.
# Dave 22 Nov 2026: once a snare is out the server does no work for it. A set snare is only looked at when:
#   - an animal that can be caught steps within lure_m of it (on_pass, called by the animals' own step, which runs only near players):
#     one roll for that pass;
#   - a player comes within active_m after a game hour or more with nobody near: one lazy roll for the time away (check_away), with
#     no animal tracked. A snare off any animal trail never catches (needs_trail), so it never costs a roll.
# Snares sit in a grid of GRID_M cells, so a pass or a player's sweep reads only the cells round it, whatever the number of snares.

var cfg: Dictionary = {}           # the snare's numbers (traps.json top level)
var kinds_cfg: Dictionary = {}     # struct kind -> the snare's numbers with that kind's laid over them
var host = null                    # the items module (server_items.gd)
var _acc: float = 0.0
var _grid: Dictionary = {}         # Vector2i cell -> Array of set trap ids (stale ids are dropped when read)
var _grid_built: bool = false
var _catch_sp: Dictionary = {}     # species any trap kind can catch: a pass by any other animal returns at once
var _lure_max: float = 0.0         # the widest lure_m of any kind
var _catch_any: bool = false       # a kind every animal falls into (a pit trap, falls_in): every pass is looked at
var _pit_big: Dictionary = {}      # the big game of any pit trap size (species_weight): too big for a smaller size's hole
var _pit_cells: Dictionary = {}   # Vector2i FINE_M cell -> Array of set pit trap ids there (stale ids dropped when read): a step by an animal no other trap takes looks here only
var _pit_light: Dictionary = {}    # small game (traps.json light_species): falls through a pit's cover and leaves it set
var _owned: Dictionary = {}        # owner key -> Array of that owner's set trap ids, oldest first, for their Map (protocol 150)
var _owned_built: bool = false     # false until the first ask (a loaded save's traps are found once, then kept by on_placed)

var _fine: Dictionary = {}         # Vector2i FINE_M cell -> Array of set trap ids, for passes (stale ids are dropped a few at a time)
var _marks_cache: Dictionary = {}  # owner key -> [game-free ms it was made, rows]: marks_of is asked every send, rebuilt at most every marks_refresh_s

var _follow_at: Dictionary = {}    # peer -> where it stood at the last check_s look (Tracking: following a trail)
var _sign_xp: Dictionary = {}      # owner key -> [[x, z, game s], ...]: the trail signs that character found (Tracking), kept sign_spot_s; saved (tracking_marks.json)
var _sign_levels: Dictionary = {}  # data/look/trail_signs.json, read once: the level a sign shows from
var _snare_xp: Dictionary = {}     # owner key -> [[x, z, game s], ...]: where a snare set on a trail last trained its Tracking; saved too
const GRID_M := 32.0               # the sweeps round players
const FINE_M := 4.0                # passes: a step reads the few 4 m cells round it
const PASS_LOOK_MAX := 16          # at most this many trap ids read per step, however many are packed into the cells round it


func _init() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/animals/traps.json"))
	cfg = parsed if typeof(parsed) == TYPE_DICTIONARY else {}

	for kind in cfg.get("kinds", {}):
		var own: Dictionary = cfg.duplicate(true)
		own.erase("kinds")
		var chain: Array = [str(kind)]   # a kind "like" another starts from that one's numbers, and so on up (Spiked huge, Huge, Small pit trap)

		while chain.size() < 8 and cfg["kinds"].has(str(cfg["kinds"][chain[0]].get("like", ""))) and not chain.has(str(cfg["kinds"][chain[0]]["like"])):
			chain.push_front(str(cfg["kinds"][chain[0]]["like"]))

		for step in chain:
			own.merge(cfg["kinds"][step], true)

		own.erase("like")
		own["kind"] = str(kind)
		kinds_cfg[str(kind)] = own

	for c in [cfg] + kinds_cfg.values():
		for sp in (c as Dictionary).get("species_weight", {}):
			_catch_sp[str(sp)] = true

		_lure_max = maxf(_lure_max, float((c as Dictionary).get("lure_m", 2.5)))
		_catch_any = _catch_any or bool((c as Dictionary).get("falls_in", false))
		_lure_max = maxf(_lure_max, float((c as Dictionary).get("pit_w_m", 0.0)) * 0.5 * sqrt(2.0))   # a square pit cover is stepped onto at its corners too

		if str((c as Dictionary).get("hold", "")) == "pit":
			for sp in (c as Dictionary).get("species_weight", {}):
				_pit_big[str(sp)] = true

			for sp in (c as Dictionary).get("light_species", []):
				_pit_light[str(sp)] = true

	if float(cfg.get("test_chance", 0.0)) > 0.0:
		print("server traps: TEST CHANCE IS ON (%.2f a look, a rabbit is imagined beside every snare): for smoke runs only" % float(cfg["test_chance"]))


func is_kind(kind: String) -> bool:
	return kind == str(cfg.get("kind", "snare_trap")) or kinds_cfg.has(kind)


# True for any set trap (a snare or another kind).
func is_snare(it: Dictionary) -> bool:
	return it.has("struct") and is_kind(str(it["struct"].get("kind", "")))


# The numbers of a trap kind: the snare's own, or the kind's laid over them.
func of(kind: String) -> Dictionary:
	return kinds_cfg.get(kind, cfg)


func _of_item(it: Dictionary) -> Dictionary:
	return of(str(it.get("struct", {}).get("kind", "")))


# The worn-trail curve: [[strength, factor], ...] read linearly between points.
func trail_factor(strength: float, c: Dictionary = {}) -> float:
	var curve: Array = (c if not c.is_empty() else cfg).get("trail_factor", [[0.0, 1.0]])

	if strength <= float(curve[0][0]):
		return float(curve[0][1])

	for i in range(1, curve.size()):
		if strength <= float(curve[i][0]):
			var lo: Array = curve[i - 1]
			var hi: Array = curve[i]
			return lerpf(float(lo[1]), float(hi[1]), (strength - float(lo[0])) / maxf(float(hi[0]) - float(lo[0]), 0.0001))

	return float(curve[curve.size() - 1][1])


func is_night(c: Dictionary = {}) -> bool:
	var use: Dictionary = c if not c.is_empty() else cfg
	var hour: float = fmod(host._now_game_s() / 3600.0, 24.0)
	var from: float = float(use.get("night_from_hour", 20.0))
	var to: float = float(use.get("night_to_hour", 5.0))
	return hour >= from or hour < to


# The weight of an animal for a snare at `at`: 0 when this species is never caught (deer and bigger) or a duck is away from water.
func animal_weight(row: Dictionary, c: Dictionary = {}) -> float:
	var use: Dictionary = c if not c.is_empty() else cfg
	var w: float = 1.0 if bool(use.get("falls_in", false)) else float(use.get("species_weight", {}).get(str(row["sp"]), 0.0))   # Dave 3 Dec 2026: "any animal that steps on it falls in it"

	if w > 0.0 and not host._carcass_cfg.get("species", {}).has(str(row["sp"])):
		return 0.0   # no carcass row: a catch would leave nothing, so it is never caught

	if w > 0.0 and str(row["sp"]) == "duck" and bool(use.get("duck_needs_water", true)) and host.water_depth_at.is_valid() and float(host.water_depth_at.call(row["pos"])) <= 0.0:
		return 0.0

	return w


# The nearest catchable animal near a snare: its row, or {}.
func lured(at: Vector3, c: Dictionary = {}) -> Dictionary:
	var use: Dictionary = c if not c.is_empty() else cfg

	if float(use.get("test_chance", 0.0)) > 0.0:
		return {"id": 0, "sp": str(use.get("test_species", "rabbit")), "pos": at}   # the smoke knob: no animal needed, none is taken from the world

	if not host.animals_near.is_valid():
		return {}

	var best: Dictionary = {}
	var best_d: float = 1.0e9

	for row in host.animals_near.call(at, float(use.get("lure_m", 2.5))):
		var d: float = Vector2(row["pos"].x - at.x, row["pos"].z - at.z).length()

		if animal_weight(row, use) > 0.0 and d < best_d:
			best = row
			best_d = d

	return best


func _bait_id(at: Vector3, c: Dictionary = {}) -> int:
	for row in host.loose_food_near(at, float((c if not c.is_empty() else cfg).get("bait_m", 1.0))):
		return int(row[0])

	return -1


# The chance this look catches `row`, without the bait (see check_one): 0 for a snare that cannot catch.
func chance_at(at: Vector3, row: Dictionary, baited: bool, c: Dictionary = {}) -> float:
	var use: Dictionary = c if not c.is_empty() else cfg

	if float(use.get("test_chance", 0.0)) > 0.0:
		return clampf(float(use["test_chance"]), 0.0, 1.0)

	if bool(use.get("falls_in", false)):
		return 1.0 if animal_weight(row, use) > 0.0 else 0.0   # a pit trap: no roll, whatever steps on it falls in (Dave 3 Dec 2026)

	var p: float = float(use.get("base_chance", 0.3)) * animal_weight(row, use)

	if p <= 0.0:
		return 0.0

	var trail: float = trail_at(at)

	if bool(use.get("needs_trail", false)) and trail < float(use.get("on_trail_min", 0.1)):
		return 0.0   # off any animal trail nothing comes by (Dave 22 Nov 2026)

	p *= trail_factor(trail, use)

	if baited:
		p *= float(use.get("bait_mult", 2.0))

	if is_night(use):
		p *= float(use.get("night_mult", 1.0))

	if host._rain_here(at) >= float(use.get("storm_rain", 0.6)):   # the rain over the snare itself (not the starter row's)
		p *= float(use.get("storm_mult", 1.0))

	return clampf(p, 0.0, 1.0)


# How much of a trail a snare sits on, 0 to 1: the worn grass there, or a trail between animal places (server_ranges.gd) the snare is
# set right on (run_full_m of its line; Dave 22 Nov 2026, "set traps or snares" on game trails), falling to nothing at run_none_m.
func trail_at(at: Vector3) -> float:
	var worn: float = float(host.trail_strength.call(at.x, at.z)) if host.trail_strength.is_valid() else 0.0
	return maxf(worn, run_share(at, -1))


# How squarely a spot is on a trail of a kind (0 rabbit run, 1 deer trail, -1 either): 1 within run_full_m of its line, 0 past run_none_m.
func run_share(at: Vector3, kind: int) -> float:
	if not host.run_distance.is_valid():
		return 0.0

	return _share(float(host.run_distance.call(at.x, at.z, kind)))


func _share(d: float) -> float:
	var full: float = float(cfg.get("run_full_m", 0.5))
	var none: float = float(cfg.get("run_none_m", 2.0))
	return clampf((none - d) / maxf(none - full, 0.01), 0.0, 1.0)


func _owner_peer(st: Dictionary) -> int:
	for peer in host._peer_key:
		if str(host._peer_key[peer]) == str(st.get("owner", "")):
			return int(peer)

	return -1


func _durability(c: Dictionary = {}) -> int:
	var use: Dictionary = c if not c.is_empty() else cfg
	var d: int = int(host.table.entry(str(use.get("item", "snare"))).get("durability", 0))
	return d if d > 0 else int(use.get("default_durability", 20))


# Every check_s: the set traps within active_m of a player (read from the grid round each player, so a trap nobody is near costs
# nothing). One that has had nobody near for a game hour or more rolls once for that time (check_away); its away clock is then kept
# at now while someone is near. Live catches come from passes (on_pass), not from here.
func tick(delta: float) -> void:
	_acc += delta

	if _acc < float(cfg.get("check_s", 30.0)):
		return

	_acc = 0.0

	if host._peer_pos.is_empty():
		return

	_follow_checks()
	_ensure_grid()

	if _grid.is_empty():
		return

	var active: float = float(cfg.get("active_m", 200.0))
	var now: float = host._now_game_s()
	var seen: Dictionary = {}

	for peer in host._peer_pos:
		var p: Vector3 = host._peer_pos[peer]

		for id in _ids_in(p, active):
			var it: Dictionary = host._items[id]

			if seen.has(id) or Vector2(p.x - it["pos"].x, p.z - it["pos"].z).length() > active:
				continue

			seen[id] = true
			_came_near(id, now)


func _came_near(id: int, now: float) -> void:
	var it: Dictionary = host._items[id]
	var st: Dictionary = it["struct"]

	if float(_of_item(it).get("test_chance", 0.0)) > 0.0:
		check_one(id)   # the smoke knob: an imagined animal every look

		if not host._items.has(id):
			return   # broke on its catch

	if not st.has("run") or now - float(st.get("away_at", now)) >= 3600.0:
		_note_run(it)   # the places round it are worked out now that someone is near

		if not st.has("run"):
			return   # not worked out yet (the player has just come back): the time away is kept for the next look, not rolled as off a run

		check_away(id)

	if not host._items.has(id) or bool(_of_item(it).get("hourly", false)):
		return   # broke on its catch; an hourly trap (the bird trap) keeps its own clock and rolls each game hour, near or not

	st["away_at"] = now


# What a restart keeps of a set trap beyond its owner and wear (server_items world row 24, JSON; "" for nothing): how squarely it sits on
# a run and by a fox earth or a choke, and its away clock and quiet time. The catch it holds is a carcass, saved itself; after_load
# finds it again. The coordinator, 23 Nov 2026: a restart while the player was away lost the run
# note, so the time away rolled as off a run and nothing was caught; a catch waiting in its snare was lost.
const SAVED_KEYS := ["run", "fox", "choke", "away_at", "quiet", "bait", "live", "dug"]   # bait: what a bird trap was set with (Dave 1 Dec 2026); live: a live chicken in it (Dave 2 Dec 2026); dug: a pit trap that dug its own pit (Dave 3 Dec 2026)


func saved_state(it: Dictionary) -> String:
	var st: Dictionary = it["struct"]
	var out: Dictionary = {}

	for k in SAVED_KEYS:
		if st.has(k):
			out[k] = st[k]

	return "" if out.is_empty() else JSON.stringify(out)


func restore_state(entry: Dictionary, text: String) -> void:
	var parsed: Variant = JSON.parse_string(text)

	if typeof(parsed) != TYPE_DICTIONARY:
		return

	for k in SAVED_KEYS:
		if (parsed as Dictionary).has(k):
			entry["struct"][k] = parsed[k]

	if typeof(parsed.get("held", null)) == TYPE_ARRAY and (parsed["held"] as Array).size() == 2:
		entry["struct"]["held"] = parsed["held"]


# After a load: each trap holds its catch again. The carcass is saved itself (server_items _kept_transient), with new ids after a load, so
# the trap finds the snared carcass lying at its spot. A save from before carcasses were kept has the catch's species and life ("held")
# instead: it is laid again, still marked as snared (no Tracking or Hunting for it again).
func after_load() -> void:
	var bodies: Array = []

	for id in host._items:
		if str(host._items[id].get("struct", {}).get("kind", "")) == "carcass" and bool(host._items[id]["struct"].get("snared", false)):
			bodies.append(id)

	for id in host._items.keys():
		var it: Dictionary = host._items[id]

		if not it.has("struct") or not is_kind(str(it["struct"].get("kind", ""))):
			continue

		var spot: Vector3 = it["pos"] + Vector3(float(_of_item(it).get("carcass_offset_m", 0.7)), 0.0, 0.0)
		var found: int = _body_at(bodies, spot)

		if found == 0:
			found = _body_at(bodies, it["pos"] + Vector3(LEGACY_OFFSET_M, 0.0, 0.0))   # a world saved before the catch lay in the snare (0.7 m beside it)

		if found != 0:
			it["struct"]["catch"] = found
			bodies.erase(found)

		if not it["struct"].has("held"):
			continue

		var held: Array = it["struct"]["held"]
		it["struct"].erase("held")

		if host._items.has(int(it["struct"].get("catch", 0))):
			continue

		var c: int = host.make_carcass(str(held[0]), spot, -1)

		if host._items.has(c):
			host._items[c]["struct"]["snared"] = true
			host._items[c]["left"] = float(held[1])
			it["struct"]["catch"] = c


# An animal stepped from `from` to `to` (server_animals.gd, only for animals near a player). A trap it has just come within lure_m of
# gets one roll for it: a pass. One already beside it rolls nothing more until it leaves and comes back.
func on_pass(animal_id: int, sp: String, from: Vector3, to: Vector3) -> void:
	if not _catch_sp.has(sp) and not _catch_any:
		return

	_ensure_grid()

	if not _catch_sp.has(sp) and not _pit_near(to):
		return   # only a pit trap takes this one, and none is set round here: no grid look (Lane B, 3 Dec 2026: the animal tests sat at the top of their times)

	if _grid.is_empty():
		return

	var a2: Vector2 = Vector2(from.x, from.z)
	var b2: Vector2 = Vector2(to.x, to.z)
	var row: Dictionary = {"id": animal_id, "sp": sp, "pos": to}

	for id in _pass_candidates((from + to) * 0.5, _lure_max + a2.distance_to(b2) * 0.5, animal_id):
		var it: Dictionary = host._items[id]
		var c: Dictionary = _of_item(it)
		var at: Vector2 = Vector2(it["pos"].x, it["pos"].z)
		var lure: float = float(c.get("lure_m", 2.5))

		if c.has("pit_w_m"):   # a pit's cover is square: a step from off it onto it, corners too (no roll since 3 Dec 2026, so the edge decides)
			if _on_cover(it, c, a2) or not _on_cover(it, c, b2) or animal_weight(row, c) <= 0.0:
				continue
		elif at.distance_to(a2) <= lure or at.distance_to(Geometry2D.get_closest_point_to_segment(at, a2, b2)) > lure or animal_weight(row, c) <= 0.0:
			continue

		if check_one(id, row):
			return   # caught: the animal has left the world


# One roll at a trap for `row` (an animal passing), or for the nearest animal within lure_m when no row is given (the smoke knob and
# the tests). Returns true on a catch.
func check_one(id: int, row: Dictionary = {}) -> bool:
	var it: Dictionary = host._items.get(id, {})

	if not is_snare(it):
		return false

	var st: Dictionary = it["struct"]
	var c: Dictionary = _of_item(it)

	if _quiet(st) or (holds(st) and str(c.get("hold", "")) != "pit") or bool(st.get("sprung", false)) or _unbaited(st, c):
		return false   # sprung: its carcass still lies there, or a net is up (reset with E); a bird trap not set with bait catches nothing; a pit with small game in it still takes what steps on it

	if float(c.get("base_chance", 0.3)) <= 0.0 and float(c.get("test_chance", 0.0)) <= 0.0 and not bool(c.get("falls_in", false)):
		return false   # a kind that catches only on its hourly roll (the bird trap): a passing animal is no roll

	if row.is_empty():
		row = lured(it["pos"], c)

	if row.is_empty():
		return false

	var bait: int = _bait_id(it["pos"], c)

	if not host.fate(_owner_peer(st), "snare", clampf(chance_at(it["pos"], row, bait >= 0 or st.has("bait"), c) * _choke_mult(st, c), 0.0, 1.0)):
		return false

	if c.has("hold"):   # a pit or net trap: the animal is taken alive and stays there; an imagined one (the smoke knob) is never held
		if int(row["id"]) == 0:
			return false

		var took: int = _hold(id, int(row["id"]), str(row["sp"]), c)

		if took < 0:
			return false

		if took > 0:
			_eat_bait(bait)

		return true

	if int(row["id"]) != 0 and (not host.animal_snare.is_valid() or not bool(host.animal_snare.call(int(row["id"])))):
		return false

	_eat_bait(bait)
	st.erase("bait")   # Dave 1 Dec 2026: "any bird in the trap will eat all the bait"
	_lay_catch(id, str(row["sp"]), c)
	return true


# A pit or net trap `id` takes animal `animal_id` of species `sp` alive. Too heavy for it (mass_kg over max_kg: a moose in a net), the
# trap tears and is gone and the animal goes on (0). Taken: a pit's cover falls in (gone), a net goes up sprung and full, and the owner's
# goal counts (1). Not taken (a companion, a pup): -1, nothing changes.
func _hold(id: int, animal_id: int, sp: String, c: Dictionary) -> int:
	var st: Dictionary = host._items[id]["struct"]

	if float((c.get("mass_kg", {}) as Dictionary).get(sp, 0.0)) > float(c.get("max_kg", INF)):
		host._items.erase(id)
		host._dirty = true

		if _owner_peer(st) >= 0:
			host._say(_owner_peer(st), str(c.get("say_torn", "")))

		return 0

	var pit: bool = str(c["hold"]) == "pit"
	var big: bool = not pit or not _pit_light.has(sp)   # a pit: small game (light_species) falls through and the cover stays set; anything heavier breaks it

	if pit and _pit_big.has(sp) and not (c.get("species_weight", {}) as Dictionary).has(sp):   # too big for this hole (a moose on a Small pit): the cover breaks, it stumbles on out
		if not host.animal_clear.is_valid() or not bool(host.animal_clear.call(animal_id, host._items[id]["pos"], float(c.get("pit_w_m", 1.6)) * 0.5)):
			return -1

		host._items.erase(id)
		host._dirty = true

		if _owner_peer(st) >= 0:
			host._say(_owner_peer(st), str(c.get("say_too_big", "")) % sp.replace("_", " "))

		return 0

	var held: Dictionary = c.duplicate()
	held["trap_id"] = id   # a net it tears out of, or dies in, is told (trap_freed)
	held["killer"] = _owner_peer(st)   # a spiked pit's kill is its owner's (server_animals.hold): the body, and the Hunting practice when they are on

	if not host.animal_hold.is_valid() or not bool(host.animal_hold.call(animal_id, host._items[id]["pos"], held)):
		return -1

	if str(c["hold"]) == "net":
		st["sprung"] = true   # up in the tree with the animal in it: E sets it again once it is empty (collect)
		st["full"] = true
	elif big:
		host._items.erase(id)   # the cover breaks under it and falls in: a new one sets the pit again
	else:
		st["live"] = sp   # small game falls through the cover and is held in the pit (or killed by the stakes); the cover stays set, the big-game goal is not counted; E takes it out (collect)
		host._dirty = true
		return 1

	host._dirty = true

	if _owner_peer(st) >= 0:
		var events: Variant = c.get("goal_event", "pit_catch")   # Dave 30 Nov 2026: a goal for each big trap; a large or spiked pit counts for more than one

		for event in (events if typeof(events) == TYPE_ARRAY else [events]):
			host._goal_what[_owner_peer(st)] = sp.replace("_", " ")   # the done line names the animal
			host._goal_event(_owner_peer(st), str(event))

	return 1


func _eat_bait(bait: int) -> void:
	if bait < 0:
		return

	var food: Dictionary = host._items.get(bait, {})

	if int(food.get("count", 1)) > 1:
		food["count"] = int(food["count"]) - 1
	else:
		host._items.erase(bait)


# Whether a trap holds its catch: a carcass lying in it or a live chicken kept in it (struct live).
func holds(st: Dictionary) -> bool:
	return st.has("live") or host._items.has(int(st.get("catch", 0)))


# Quiet after a catch until a game second ("quiet", saved with the trap: saved_state).
func _quiet(st: Dictionary) -> bool:
	return host._now_game_s() < float(st.get("quiet", 0.0))


# The grid of set traps, built once from the records (a load) and kept by on_placed; ids that are no longer a set trap drop out when read.
func _ensure_grid() -> void:
	if _grid_built:
		return

	_grid_built = true

	for id in host._items:
		if is_snare(host._items[id]):
			_grid_add(int(id))


func _cell(at: Vector3) -> Vector2i:
	return Vector2i(floori(at.x / GRID_M), floori(at.z / GRID_M))


func _grid_add(id: int) -> void:
	var at: Vector3 = host._items[id]["pos"]
	var key: Vector2i = _cell(at)
	var ids: Array = _grid.get(key, [])
	ids.append(id)   # each id once: from the one build (_ensure_grid) or from on_placed after it, never both
	_grid[key] = ids
	var fine_key: Vector2i = Vector2i(floori(at.x / FINE_M), floori(at.z / FINE_M))
	var fine: Array = _fine.get(fine_key, [])
	fine.append(id)
	_fine[fine_key] = fine

	if str(_of_item(host._items[id]).get("hold", "")) == "pit":
		var pits: Array = _pit_cells.get(fine_key, [])
		pits.append(id)
		_pit_cells[fine_key] = pits


# Whether a set pit trap may lie within reach of `at` (the FINE_M cells round it; a Huge cover's corner, 2.75*sqrt(2) = 3.9 m, is within one cell of its middle's). A pit wider than 5.6 m would need FINE_M raised or a 5x5 look.
# Stale ids are dropped here, so with no pit set anywhere this is one look at an empty dictionary.
func _pit_near(at: Vector3) -> bool:
	if _pit_cells.is_empty():
		return false

	var home: Vector2i = Vector2i(floori(at.x / FINE_M), floori(at.z / FINE_M))

	for gx in range(home.x - 1, home.x + 2):
		for gz in range(home.y - 1, home.y + 2):
			var key: Vector2i = Vector2i(gx, gz)

			if not _pit_cells.has(key):
				continue

			var ids: Array = _pit_cells[key]

			for i in range(ids.size() - 1, -1, -1):
				if not is_snare(host._items.get(ids[i], {})):
					ids.remove_at(i)

			if ids.is_empty():
				_pit_cells.erase(key)
			else:
				return true

	return false


# The set traps a step may come up to: from the FINE_M cells within r of a point, each cell its share of PASS_LOOK_MAX ids (at least 2,
# at most twice PASS_LOOK_MAX in all), starting at a place in each cell turned by the animal's id (so in a pile of traps each animal
# meets its own few). Stale ids met are dropped.
func _pass_candidates(at: Vector3, r: float, turn: int) -> Array:
	var out: Array = []
	var looked: int = 0
	var lo: Vector2i = Vector2i(floori((at.x - r) / FINE_M), floori((at.z - r) / FINE_M))
	var hi: Vector2i = Vector2i(floori((at.x + r) / FINE_M), floori((at.z + r) / FINE_M))
	var share: int = maxi(2, int(float(PASS_LOOK_MAX) / float(maxi((hi.x - lo.x + 1) * (hi.y - lo.y + 1), 1))))   # each cell its share, so a pile in one cell cannot starve its neighbours

	for gx in range(lo.x, hi.x + 1):
		for gz in range(lo.y, hi.y + 1):
			var key: Vector2i = Vector2i(gx, gz)

			if not _fine.has(key):
				continue

			var ids: Array = _fine[key]
			var start: int = posmod(turn, ids.size())
			var n: int = mini(ids.size(), mini(share, PASS_LOOK_MAX * 2 - looked))
			var stale: Array = []

			for k in n:
				var id: int = int(ids[(start + k) % ids.size()])
				looked += 1

				if is_snare(host._items.get(id, {})):
					out.append(id)
				else:
					stale.append(id)

			for id in stale:
				ids.erase(id)

			if ids.is_empty():
				_fine.erase(key)

			if looked >= PASS_LOOK_MAX * 2:
				return out

	return out


# The set trap ids in the cells within r of a point (the caller measures the distance itself).
func _ids_in(at: Vector3, r: float) -> Array:
	var out: Array = []
	var lo: Vector2i = _cell(at - Vector3(r, 0.0, r))
	var hi: Vector2i = _cell(at + Vector3(r, 0.0, r))

	for gx in range(lo.x, hi.x + 1):
		for gz in range(lo.y, hi.y + 1):
			var key: Vector2i = Vector2i(gx, gz)

			if not _grid.has(key):
				continue

			var ids: Array = _grid[key]

			for i in range(ids.size() - 1, -1, -1):
				if is_snare(host._items.get(ids[i], {})):
					out.append(ids[i])
				else:
					ids.remove_at(i)

			if ids.is_empty():
				_grid.erase(key)

	return out


# A catch: the species' carcass beside the snare (marked as snared, for the "Snare a rabbit" goal), the snare quiet a while, worn, and
# broken at its durability.
func _lay_catch(id: int, sp: String, c: Dictionary) -> void:
	var it: Dictionary = host._items[id]
	var st: Dictionary = it["struct"]
	var spot: Vector3 = it["pos"] + Vector3(float(c.get("carcass_offset_m", 0.7)), 0.0, 0.0)

	if (c.get("live_items", {}) as Dictionary).has(sp):
		st["live"] = sp   # Dave 2 Dec 2026: a wild chicken is kept alive in the stick trap, taken out as a Live chicken (collect)
	else:
		st["catch"] = host.make_carcass(sp, spot, _owner_peer(st))

	if host._items.has(int(st.get("catch", 0))):
		host._items[int(st["catch"])]["struct"]["snared"] = true

	st["quiet"] = host._now_game_s() + float(c.get("avoid_s", 600.0))

	if c.has("goal_event") and _owner_peer(st) >= 0:   # the Stick trap's goal (Dave: every new thing gets a goal)
		host._goal_what[_owner_peer(st)] = sp.replace("_", " ")
		host._goal_event(_owner_peer(st), str(c["goal_event"]))

	it["wear"] = int(it.get("wear", 0)) + int(c.get("wear_per_catch", 1))
	host._dirty = true

	if int(it["wear"]) >= _durability(c):
		host._items.erase(id)

		if st.has("live"):   # the trap broke on a live chicken: it gets out, into a coop within 10 m or off wild (server_coops set_down)
			host.drop_in_world(host.table.number_of(_wild_live(str((c.get("live_items", {}) as Dictionary).get(str(st["live"]), "")))), 1, it["pos"])

		if _owner_peer(st) >= 0:
			host._say(_owner_peer(st), str(c.get("say_broke", "")))


# A wild bird's live item: a hen, or at coops.json male_share the male of its kind (R-ANIMAL-COOP-BREEDING).
func _wild_live(key: String) -> String:
	return host.coops.wild_live(key) if host.coops != null and key != "" else key


const LEGACY_OFFSET_M := 0.7   # where a catch lay before 25 Nov 2026 (beside its snare)


# The nearest of `bodies` within 0.5 m of a spot (x and z only: the carcass sits on the ground, which a slope lifts), 0 for none.
func _body_at(bodies: Array, spot: Vector3) -> int:
	var best: int = 0
	var best_d: float = 0.5

	for b in bodies:
		var at: Vector3 = host._items[b]["pos"]
		var d: float = Vector2(at.x - spot.x, at.z - spot.z).length()

		if d < best_d:
			best_d = d
			best = int(b)

	return best


# Dave 25 Nov 2026: "they should lay in the snare and if you press E on the snare with an animal in it you collect the animal and reset
# the snare". E on a trap whose uncut catch lies in it: the catch goes to the pack whole (traps.json whole_items, give: the usual carry
# rules, what the pack cannot take lies at the feet as the carcass again) and the trap is set again where it stands (its quiet avoid_s
# still runs). A catch someone has begun to cut stays for the knife. False when the trap holds no catch (E does what it did before).
func collect(peer: int, id: int) -> bool:
	var it: Dictionary = host._items.get(id, {})

	if not is_snare(it):
		return false

	if str(_of_item(it).get("hold", "")) == "net":
		return _reset_net(peer, id)

	if str(_of_item(it).get("hold", "")) == "pit":
		return _take_from_pit(peer, id)

	var st: Dictionary = it["struct"]
	var body: Dictionary = host._items.get(int(st.get("catch", 0)), {})
	var c: Dictionary = _of_item(it)

	if st.has("live"):   # a live chicken (Dave 2 Dec 2026): into the pack as a Live chicken, the usual carry rules; the trap is baited again with E
		var live: int = host.table.number_of(_wild_live(str((c.get("live_items", {}) as Dictionary).get(str(st["live"]), ""))))   # a hen, or at male_share a male (R-ANIMAL-COOP-BREEDING)

		if live <= 0 or not host.can_take_whole(peer, live, 0):
			return true   # too heavy or no room: said, and it stays in the trap

		var sp_taken: String = str(st["live"])
		st.erase("live")
		host._dirty = true
		host.give(peer, live, 1)
		host._save_now(id)   # in the same save as the pack (a hard stop must not give it twice)
		host._say(peer, str(c.get("say_live_taken_hen", "")) if sp_taken == "chicken" and c.has("say_live_taken_hen") else str(c.get("say_live_taken", "")).replace("%s", sp_taken.replace("_", " ")))
		return true

	if str(body.get("struct", {}).get("kind", "")) != "carcass":
		return _set_bait(peer, id) if bool(c.get("bait_needed", false)) else false

	if int(body["struct"].get("blows", 0)) > 0:
		host._say(peer, str(c.get("say_half_cut", "")))
		return true

	var number: int = host.table.number_of(str((c.get("whole_items", {}) as Dictionary).get(str(body["struct"].get("species", "")), "")))

	if number <= 0:
		return false   # a species with no whole item: the knife works it where it lies

	var age: int = host.whole_age(number, float(body.get("left", 0.0)))   # how far it has gone off (a carcass rots in 2 game days, the whole item about as fast)

	if not host.can_take_whole(peer, number, age):
		return true   # too heavy or no room: said, and the catch stays in the trap

	var catch_id: int = int(st["catch"])
	host._items.erase(catch_id)
	st.erase("catch")
	host._dirty = true
	host.give(peer, number, 1, {}, age)
	host._save_now(catch_id)   # in the same save as the pack or store that gained the goods (a hard stop must not give them twice)
	host._save_now(id)
	return true


# Dave 1 Dec 2026: "without bait there should be zero chance"; "when you place a trap you should have to set it and you need berries or seeds
# in your inventory to set the trap. if you get a bird in the trap you press E to gather the bird. then you have to press E again to set the
# trap and it will pull the preffered bait out of your inventory." A bait_needed trap (the bird trap) catches nothing until set.
func _unbaited(st: Dictionary, c: Dictionary) -> bool:
	return bool(c.get("bait_needed", false)) and not st.has("bait")


# Dave 1 Dec 2026: "at 30m they get the full 5% per hour. if they are closer than 30m the chance drops by 1% per 5 meters". The nearest thing
# a player made (another trap, a fire, a building piece; not a worn path or a catch) within shy_full_m of trap `id`: [metres, world id], or
# [shy_full_m, 0] for none.
func _nearest_made(id: int, c: Dictionary) -> Array:
	var full: float = float(c.get("shy_full_m", 0.0))
	var at: Vector3 = host._items[id]["pos"]
	var best: Array = [full, 0]

	for other in host._ids_near(at, full):
		var o: Dictionary = host._items.get(other, {})

		if int(other) == id or o.is_empty() or not (is_snare(o) or SpawnZones.counts(o)) or str(o.get("struct", {}).get("kind", "")) == "path_patch" or (o.get("fire", {}) as Dictionary).has("marks"):
			continue   # what a player made (as spawning reads it, traps too); not a worn path, a body's remains or a bandit camp's fire

		var d: float = Vector2(o["pos"].x - at.x, o["pos"].z - at.z).length()

		if d < float(best[0]):
			best = [d, int(other)]

	return best


# The share of its hourly chance a trap keeps for what is built near it: 1 at shy_full_m or more; nearer, shy_step_drop (1%) off the
# chance for each shy_step_m (5 m) or part of it, so 25-30 m 4%, 20-25 m 3% ... under 10 m none. 1 for a kind without shy_full_m.
func shy_factor(id: int, c: Dictionary) -> float:
	var full: float = float(c.get("shy_full_m", 0.0))
	var per_hour: float = float(c.get("away_per_hour", 0.0))

	if full <= 0.0 or per_hour <= 0.0:
		return 1.0

	var d: float = float(_nearest_made(id, c)[0])

	if d >= full:
		return 1.0

	var steps: float = ceilf((full - d) / maxf(float(c.get("shy_step_m", 5.0)), 0.1) - 0.0001)
	return clampf(1.0 - steps * float(c.get("shy_step_drop", 0.01)) / per_hour, 0.0, 1.0)


# Placing one: how near the nearest made thing is and the chance it leaves (Dave: "when you place them it should tell you how close the
# closes player made thing is").
func _say_nearest(peer: int, id: int, c: Dictionary) -> void:
	var near: Array = _nearest_made(id, c)
	var pct: int = int(round(float(c.get("away_per_hour", 0.0)) * shy_factor(id, c) * 100.0))

	if int(near[1]) == 0:
		host._say(peer, str(c.get("say_clear", "")) % pct)
		return

	var o: Dictionary = host._items[int(near[1])]
	var what: String = "Fire" if o.has("fire") else host.table.name_of(int(o.get("number", 0)))
	host._say(peer, str(c.get("say_nearest", "")) % [what, int(round(float(near[0]))), pct])


# E on an empty bait_needed trap: set already says so; else one of the first bait in bait_items order the pack holds (any other seed last)
# is taken and the trap is set, its away clock from now; no bait in the pack: said how. Always true (E did its job).
func _set_bait(peer: int, id: int) -> bool:
	var st: Dictionary = host._items[id]["struct"]
	var c: Dictionary = _of_item(host._items[id])

	if st.has("bait"):
		host._say(peer, str(c.get("say_baited", "")))
		return true

	var inv = host.inventory_of(peer)

	if inv == null:
		return true

	var order: Array = (c.get("bait_items", []) as Array).duplicate()

	for i in inv.slot_count:   # any other seed in the pack, after the listed bait (sowing seeds are worth more than wild grain)
		var key: String = str(host.table.id_of(inv.numbers[i])) if inv.numbers[i] != 0 else ""

		if (key.ends_with("_seed") or key.ends_with("_seeds")) and not order.has(key):
			order.append(key)

	for key in order:
		var number: int = host.table.number_of(str(key))

		if number > 0 and inv.count_of(number) > 0 and host.take(peer, number, 1):
			st["bait"] = str(key)
			st["away_at"] = host._now_game_s()   # the hours before it was set are not rolled
			host._dirty = true
			host._save_now(id)   # the bait in the trap in the same save as the pack it left (a hard stop must not lose it)
			host._say(peer, str(c.get("say_set_bait", "%s")) % host.table.in_sentence(host.table.name_of(number)))

			return true

	host._say(peer, str(c.get("say_no_bait", "")))
	return true


# The coordinator, 3 Dec 2026 ("nothing should be hidden from players"): E on a set pit trap's cover takes out the small game under it (struct
# live, set by _hold), as E on a snare takes its catch: one still alive is taken (a Live chicken alive, as from the stick trap; anything else
# whole, as a snared catch is), one dead (left a day, shot, or the stakes) whole if uncut; one with no whole item is laid at the taker's feet.
# The cover stays set. False when the pit holds nothing (E does what it did before: nothing on a cover).
func _take_from_pit(peer: int, id: int) -> bool:
	var it: Dictionary = host._items[id]
	var st: Dictionary = it["struct"]
	var c: Dictionary = _of_item(it)

	if not st.has("live"):
		return false

	var deep: float = float(it["pos"].y) - 0.5   # the floor: well under the cover
	var found: Array = _in_pit(it, c, deep)

	if found.is_empty():
		st.erase("live")   # gone (cut up, rotted, or a restart lost a live one): nothing left in it
		host._dirty = true
		host._say(peer, str(c.get("say_pit_empty", "")))
		return true

	var sp: String = str(found[1])
	var feet: Vector3 = host._peer_pos.get(peer, it["pos"])

	if str(found[0]) == "animal":
		var live_n: int = 0

		for k in (kinds_cfg if sp == "chicken" else {}):   # only a hen comes out of a pit alive (R-ANIMAL-CHICKEN-COOP); other game is taken whole (R-HUNT-STICK-LIVE is the stick trap's)
			live_n = maxi(live_n, host.table.number_of(str((kinds_cfg[k].get("live_items", {}) as Dictionary).get(sp, ""))))

		live_n = host.table.number_of(_wild_live(str(host.table.id_of(live_n)))) if live_n > 0 else 0   # a hen, or at male_share a rooster
		var take: int = live_n if live_n > 0 else host.table.number_of(str((cfg.get("whole_items", {}) as Dictionary).get(sp, "")))

		if take > 0 and not host.can_take_whole(peer, take, 0):
			return true   # too heavy or no room: said, and it stays in the pit

		if not host.animal_snare.is_valid() or not bool(host.animal_snare.call(int(found[2]))):
			return true

		if take > 0:
			host.give(peer, take, 1)
		else:
			var laid: int = host.make_carcass(sp, feet, -1)   # no whole item: its body at the taker's feet, for the knife (a trap's catch, as a snare's: no kill for the taker)

			if host._items.has(laid):
				host._items[laid]["struct"]["snared"] = true
	else:
		var body: Dictionary = host._items[int(found[2])]
		var number: int = host.table.number_of(str((cfg.get("whole_items", {}) as Dictionary).get(sp, "")))

		if number > 0 and int(body["struct"].get("blows", 0)) == 0:
			var age: int = host.whole_age(number, float(body.get("left", 0.0)))

			if not host.can_take_whole(peer, number, age):
				return true

			host._items.erase(int(found[2]))
			host.give(peer, number, 1, {}, age)
			host._save_now(int(found[2]))   # in the same save as the pack or store that gained the goods (a hard stop must not give them twice)
		else:
			body["pos"] = feet   # out of the pit onto the rim at the taker's feet, for the knife

	var more: Array = _in_pit(it, c, deep)

	if more.is_empty():
		st.erase("live")
	else:
		st["live"] = str(more[1])   # another one is still down there

	host._dirty = true
	return true


# What lies or stands on a pit's floor under its cover: ["animal", species, animal id] for a live small one (first), ["body", species, item id]
# for a carcass, [] for none.
func _in_pit(it: Dictionary, c: Dictionary, below: float) -> Array:
	var reach: float = float(c.get("pit_w_m", 1.6)) * 0.75

	if host.animals_near.is_valid():
		for row in host.animals_near.call(it["pos"], reach):
			if _pit_light.has(str(row["sp"])) and float(row["pos"].y) < below and _on_cover(it, c, Vector2(row["pos"].x, row["pos"].z)):
				return ["animal", str(row["sp"]), int(row["id"])]

	for other in host._ids_near(it["pos"], reach):
		var o: Dictionary = host._items.get(other, {})

		if str(o.get("struct", {}).get("kind", "")) == "carcass" and _pit_light.has(str(o["struct"].get("species", ""))) and float(o["pos"].y) < below and _on_cover(it, c, Vector2(o["pos"].x, o["pos"].z)):
			return ["body", str(o["struct"].get("species", "")), int(other)]

	return []


# E on a net trap: one still up with a live animal in it waits ("kill it first"); an empty one that was sprung is lowered and set again,
# worn by one (wear_per_catch), and breaks at its durability; a set one says so. Always true (E on a net does nothing else).
func _reset_net(peer: int, id: int) -> bool:
	var it: Dictionary = host._items[id]
	var st: Dictionary = it["struct"]
	var c: Dictionary = _of_item(it)

	if not bool(st.get("sprung", false)):
		host._say(peer, str(c.get("say_set", "")))
		return true

	if bool(st.get("full", false)):
		host._say(peer, str(c.get("say_full", "")))
		return true

	st.erase("sprung")
	it["wear"] = int(it.get("wear", 0)) + int(c.get("wear_per_catch", 1))
	host._dirty = true

	if int(it["wear"]) >= _durability(c):
		host._items.erase(id)
		host._say(peer, str(c.get("say_broke", "")))

	return true


# The animal held in trap `id` has died (it hangs empty now) or tore out of it (`torn`: the net is gone). From server_animals.
func trap_freed(id: int, torn: bool) -> void:
	var it: Dictionary = host._items.get(id, {})

	if not is_snare(it):
		return

	if torn:
		host._items.erase(id)
	else:
		it["struct"].erase("full")

	host._dirty = true


# How squarely a snare sits on a rabbit run, noted on the snare while a player is near (the places round it are worked out only then),
# for its looks while nobody is.
func _note_run(it: Dictionary) -> void:
	if bool(_of_item(it).get("away_any_ground", false)):   # birds keep to no runs: a set bird trap anywhere fishes its hours away (Dave 1 Dec 2026)
		it["struct"]["run"] = 1.0
		return

	if not host.run_distance.is_valid():
		return

	var d: float = float(host.run_distance.call(it["pos"].x, it["pos"].z, int(_of_item(it).get("away_run_kind", 0))))

	if not is_inf(d):   # INF: the ground round it is not worked out yet, keep what was noted. shortcut: a trail found while a nearer one's block is not worked out notes the farther one (a lower share) until the player walks on; narrow, and only ever fewer catches
		it["struct"]["run"] = _share(d)

		if host.fox_near.is_valid():   # a fox earth near enough that its rounds pass the runs here (TR-10)
			it["struct"]["fox"] = bool(host.fox_near.call(it["pos"].x, it["pos"].z, float(_of_item(it).get("away_fox_m", 0.0))))

	it["struct"]["choke"] = _choke_at(it["pos"], _of_item(it))


# Whether something narrows the run at a snare (stage 2c, TR-12): a tree's root or a boulder's edge within choke_m. Real snarers set
# where the run squeezes between stems or past a rock, where the animal cannot step round the noose. Read while someone is near
# (the trees from chunks already made only), noted on the snare for its looks while nobody is. A placed log or fence would settle the
# ground (the animals leave it), so only what grows or lies there counts.
func _choke_at(at: Vector3, c: Dictionary) -> bool:
	var m: float = float(c.get("choke_m", 0.0))

	if m <= 0.0:
		return false

	if host.trees_near_cached.is_valid() and not (host.trees_near_cached.call(at, m) as Array).is_empty():
		return true

	for id in host._ids_near(at, m + 3.0):
		var other: Dictionary = host._items.get(id, {})

		if other.has("boulder") and Vector2(other["pos"].x - at.x, other["pos"].z - at.z).length() <= float((other["boulder"] as Dictionary).get("radius", 0.5)) + m:
			return true

	return false


# The choke point's lift on a snare's chance: choke_mult when it sits on a run (a choke off any run channels nothing), else 1.
func _choke_mult(st: Dictionary, c: Dictionary) -> float:
	return float(c.get("choke_mult", 1.0)) if bool(st.get("choke", false)) and float(st.get("run", 0.0)) > 0.0 else 1.0


# A snare that had nobody near (Dave 22 Nov 2026, D-TRAP-1: set at dusk, checked at dawn), worked out once when a player comes back
# within active_m (tick), for the whole game hours since its away clock, with no animal simulated or taken. Only a snare on a rabbit
# run fishes this way (within run_none_m of its line, noted while someone was near; a snare in open grass has no run of rabbits coming
# by), at away_per_hour a game hour x how squarely it sits on the run x the rabbits' activity that hour x bait x storm. A sprung snare
# holds its one catch until it is taken. Cost: one call when a player comes back, a short loop over the hours; nothing while away.
func check_away(id: int) -> bool:
	var it: Dictionary = host._items.get(id, {})

	if not is_snare(it):
		return false

	var st: Dictionary = it["struct"]
	var c: Dictionary = _of_item(it)
	var per_hour: float = float(c.get("away_per_hour", 0.0))
	var now: float = host._now_game_s()

	if per_hour <= 0.0:
		return false

	if not st.has("away_at"):
		st["away_at"] = now
		return false

	var hours: int = int(floor((now - float(st["away_at"])) / 3600.0))

	if hours < 1:
		return false

	st["away_at"] = float(st["away_at"]) + float(hours) * 3600.0   # the end of the time rolled for (the hours below run up to it)

	if _quiet(st) or (holds(st) and str(c.get("hold", "")) != "pit") or bool(st.get("sprung", false)) or _unbaited(st, c):
		return false   # sprung: its catch still lies there, or a net is up; a bird trap not set with bait catches nothing

	var shy: float = shy_factor(id, c)

	if shy <= 0.0:
		return false   # right beside something built: the birds keep away

	var kinds: Variant = c.get("away_species", "rabbit")   # a list (the bird trap's pheasant and grouse): one of them, picked now
	var sp: String = str(kinds[randi() % (kinds as Array).size()]) if kinds is Array else str(kinds)   # luck-exempt: which bird kind, neither better nor worse for the player
	var on_run: float = float(st.get("run", 0.0))   # noted while someone was near (the places round it are only worked out then)

	if on_run <= 0.0:
		return false

	var worn: float = float(host.trail_strength.call(it["pos"].x, it["pos"].z)) if host.trail_strength.is_valid() else 0.0
	var p: float = per_hour * trail_factor(maxf(on_run, worn), c) * shy
	var fox_share: float = float(c.get("away_fox_share", 0.0)) if bool(st.get("fox", false)) else 0.0   # a fox hunting along the runs near its earth (stage 2b, TR-10)
	var mult: float = _choke_mult(st, c)
	var bait: int = _bait_id(it["pos"], c) if not bool(c.get("bait_needed", false)) else -1   # a bird trap's bait is in it (st.bait)

	if bait >= 0 or st.has("bait"):
		mult *= float(c.get("bait_mult", 2.0))

	if host._rain_here(it["pos"]) >= float(c.get("storm_rain", 0.6)):   # the rain over the snare itself
		mult *= float(c.get("storm_mult", 1.0))

	# Each game hour of the time away (the latest away_max_hours) at that hour's activity of the rabbits (and the fox): worked out once,
	# here, with nothing done while nobody was near.
	var n: int = mini(hours, int(c.get("away_max_hours", 24)))
	var from_s: float = float(st["away_at"]) - float(n) * 3600.0
	var miss: float = 1.0
	var sum_p: float = 0.0
	var sum_fox: float = 0.0

	for h in n:
		var hour: float = fmod((from_s + (float(h) + 0.5) * 3600.0) / 3600.0, 24.0)
		var ph: float = p * (_active_at(sp, hour, it["pos"].z) if not bool(c.get("hourly", false)) else 1.0) * mult
		var pf: float = p * fox_share * _active_at("fox", hour, it["pos"].z) * mult if fox_share > 0.0 else 0.0
		miss *= 1.0 - clampf(ph + pf, 0.0, 1.0)
		sum_p += ph
		sum_fox += pf

	var over: float = 1.0 - miss
	var p_fox: float = sum_fox
	p = sum_p

	if not host.fate(_owner_peer(st), "snare", over):
		return false

	if p_fox > 0.0 and host.fate(_owner_peer(st), "snare", p_fox / (p + p_fox)):   # which animal it was, in proportion to their chances (the bigger catch, so luck helps)
		sp = "fox"

	if c.has("hold"):   # a pit or net: the deer that came along its trail in the night is in it, alive (Dave 30 Nov 2026: night matters)
		var animal: int = int(host.animal_put.call(sp, it["pos"])) if host.animal_put.is_valid() else 0

		if animal == 0 or _hold(id, animal, sp, c) < 0:
			return false

		_eat_bait(bait)
		return true

	_eat_bait(bait)
	st.erase("bait")
	_lay_catch(id, sp, c)
	return true


# How active a species is at a game hour (0..1) at ground z (its row's sun): the animals' own rows (species_active_at), else how active it is
# now, else 1.
func _active_at(sp: String, hour: float, z: float = NAN) -> float:
	if host.species_active_at.is_valid():
		return float(host.species_active_at.call(sp, hour, z))

	return float(host.species_active.call(sp)) if host.species_active.is_valid() else 1.0


# Before a trap of `kind` goes down: false (with a word) on ground near a building or fire.
func allow_place(peer: int, spot: Vector3, kind: String = "") -> bool:
	var c: Dictionary = of(kind)
	var gap: float = float(c.get("gap_m", 8.0))

	for id in host._items:
		var other: Dictionary = host._items[id]

		if (other.has("fire") or (other.has("struct") and not is_snare(other) and str(other["struct"].get("kind", "")) != "carcass")) and Vector2(other["pos"].x - spot.x, other["pos"].z - spot.z).length() < gap:
			host._say(peer, str(c.get("say_near", "")))
			return false

	return true


# A net trap goes only within tree_m of a standing tree (traps.json). A pit cover goes only over a hole dug deep enough (traps.json depth_min_m): the ground under the middle at least that far below the
# ground round its rim (rim_m out, eight points), and no deeper than depth_max_m. It is said why when not. Kinds with no depth_min_m always pass.
func pit_ok(peer: int, spot: Vector3, kind: String) -> bool:
	var c: Dictionary = of(kind)

	if c.has("tree_m") and not _tree_near(spot, float(c["tree_m"])):
		host._say(peer, str(c.get("say_tree", "")))   # a net trap hangs from a tree's branch
		return false

	if not c.has("depth_min_m"):
		return true

	var rim: float = rim_height(spot, c)

	if is_nan(rim) or (rim - _ground(spot.x, spot.z) < float(c["depth_min_m"]) and not c.has("pit_w_m")):
		host._say(peer, str(c.get("say_shallow", "")))   # a cover that digs no hole of its own (pit_w_m: it digs one, needs_dig)
		return false

	if rim - _ground(spot.x, spot.z) > float(c.get("depth_max_m", INF)):
		host._say(peer, str(c.get("say_deep", "")))   # the pit trap's hole is 1.5 to 2 m (traps.json depth_note)
		return false

	return true


# Dave 3 Dec 2026: a pit trap set down digs its own hole (traps.json pit_note; server_items.gd _dig_pit). True when the trap of `kind` at `spot`
# (its rim) has to: it digs (pit_w_m) and no hole depth_min_m deep is there already across most of its width (an old hole, or one a caught
# animal left, is only covered; a small hand-dug hole under a Huge cover is not enough).
func needs_dig(spot: Vector3, kind: String) -> bool:
	var c: Dictionary = of(kind)

	if not c.has("pit_w_m"):
		return false

	var rim: float = rim_height(spot, c)
	var reach: float = float(c["pit_w_m"]) * 0.3

	if is_nan(rim):
		return true

	for at in [Vector2.ZERO, Vector2(reach, 0.0), Vector2(-reach, 0.0), Vector2(0.0, reach), Vector2(0.0, -reach)]:
		if rim - _ground(spot.x + at.x, spot.z + at.y) < float(c.get("depth_min_m", 1.5)):
			return true

	return false


# The top of a set pit trap's cover over (x, z), NAN where there is none: an animal that steps onto a cover and is not taken (a tame
# companion, a pup at a den: server_animals hold) walks over it on top (server_animals walk_step) instead of dropping into the pit under it, where a
# 1.8 m wall is past its climb and it was stuck. Read only where the ground is dug: the FINE_M cells round the point (a Huge cover's
# corner lies within one cell of its middle's).
# Whether (x, z) lies on the square cover of set pit trap `it` (turned with it, as cover_top reads it).
func _on_cover(it: Dictionary, c: Dictionary, p: Vector2) -> bool:
	var half: float = float(c.get("pit_w_m", 1.6)) * 0.5
	var local: Vector2 = Vector2(p.x - it["pos"].x, p.y - it["pos"].z).rotated(deg_to_rad(float(it["struct"].get("yaw", 0.0))))
	return absf(local.x) <= half and absf(local.y) <= half


func cover_top(x: float, z: float) -> float:
	_ensure_grid()
	var home: Vector2i = Vector2i(floori(x / FINE_M), floori(z / FINE_M))

	for gx in range(home.x - 1, home.x + 2):
		for gz in range(home.y - 1, home.y + 2):
			for id in _pit_cells.get(Vector2i(gx, gz), []):
				var it: Dictionary = host._items.get(id, {})

				if not is_snare(it):
					continue

				if _on_cover(it, _of_item(it), Vector2(x, z)):
					return float(it["pos"].y)

	return NAN


# Dave 3 Dec 2026: "if we want to put another cover over the same hole, we don't have to dig a new hole so the pit trap kit should look for a
# hole nearby and if there is one attached to it if there is not one dig a new one". A pit trap of `kind` set down at `spot`: the middle of an
# open hole deep enough for it (needs_dig false: a sprung pit, or one dug by hand) within HOLE_FIND_M, read every HOLE_STEP_M; `spot` itself
# when it is over one already, or when none is near (then the trap digs its own). A hole under a set cover is not taken.
const HOLE_FIND_M := 3.0
const HOLE_STEP_M := 0.25   # a Small hole fits a cover over a spot about half a metre across: read finer than that


func find_hole(spot: Vector3, kind: String) -> Vector3:
	var c: Dictionary = of(kind)

	if not c.has("pit_w_m") or not needs_dig(spot, kind):
		return spot

	var n: int = int(HOLE_FIND_M / HOLE_STEP_M)
	var fits: Array = []   # the offsets a cover would lie over a hole deep enough
	var nearest: Vector2 = Vector2.INF

	for i in range(-n, n + 1):
		for j in range(-n, n + 1):
			var off: Vector2 = Vector2(float(i), float(j)) * HOLE_STEP_M

			if off.length() > HOLE_FIND_M:
				continue

			var at: Vector3 = spot + Vector3(off.x, 0.0, off.y)

			if not is_nan(cover_top(at.x, at.z)) or needs_dig(at, kind):
				continue

			fits.append(off)

			if off.length() < nearest.length():
				nearest = off

	if fits.is_empty():
		return spot

	var sum: Vector2 = Vector2.ZERO   # the middle of the nearest hole: the centre of the spots over it (a second hole farther off is left out)
	var count: int = 0

	for off in fits:
		if (off as Vector2).distance_to(nearest) <= float(c["pit_w_m"]) * 0.5:
			sum += off
			count += 1

	var mid: Vector2 = sum / float(count)
	return spot + Vector3(mid.x, 0.0, mid.y)


# Where a set trap of `kind` lies: a pit cover on its hole's rim, over the hole; any other kind where it was put.
func placed_spot(spot: Vector3, kind: String) -> Vector3:
	var c: Dictionary = of(kind)

	if not c.has("depth_min_m"):
		return spot

	var rim: float = rim_height(spot, c)
	return spot if is_nan(rim) else Vector3(spot.x, rim, spot.z)


# The mean ground height round a pit's rim (rim_m from the middle, eight points); NAN where the ground is not known.
func rim_height(spot: Vector3, c: Dictionary) -> float:
	var sum: float = 0.0
	var r: float = float(c.get("rim_m", 1.2))

	for k in 8:
		var h: float = _ground(spot.x + cos(TAU * k / 8.0) * r, spot.z + sin(TAU * k / 8.0) * r)

		if is_nan(h):
			return NAN

		sum += h

	return sum / 8.0


func _tree_near(at: Vector3, m: float) -> bool:
	var trees: Callable = host.trees_near_cached if host.trees_near_cached.is_valid() else host.trees_near
	return trees.is_valid() and not (trees.call(at, m) as Array).is_empty()


func _ground(x: float, z: float) -> float:
	var at: Callable = host.ground_now if host.ground_now.is_valid() else host.ground_height
	return float(at.call(x, z)) if at.is_valid() else NAN


# Bait in a pit trap draws the kinds that keep to no trails (traps.json bait_draw: the bears) from smell_m: the nearest baited pit trap
# within reach of `at` for an animal of species `sp` picking where to wander next, or Vector3.INF. Costs a look at the trap grid round it.
func bait_draw(sp: String, at: Vector3) -> Vector3:
	var best: Vector3 = Vector3.INF
	var best_d: float = INF

	for kind in kinds_cfg:
		var c: Dictionary = kinds_cfg[kind]
		var draw: Dictionary = c.get("bait_draw", {})

		if not (draw.get("species", []) as Array).has(sp):
			continue

		_ensure_grid()

		var smell: float = float(draw.get("smell_m", 150.0))

		for id in _ids_in(at, smell):
			var it: Dictionary = host._items[id]
			var d: float = Vector2(it["pos"].x - at.x, it["pos"].z - at.z).length()

			if str(it["struct"].get("kind", "")) == kind and d <= smell and d < best_d and _bait_id(it["pos"], c) >= 0:
				best = it["pos"]
				best_d = d

	return best


# A trap has just been set by `peer`: stamps the owner. There is no limit on how many a player sets (Dave 22 Nov 2026): a set trap costs
# nothing until an animal passes it or a player comes back near it.
func on_placed(peer: int, id: int) -> void:
	var st: Dictionary = host._items[id]["struct"]
	st["owner"] = str(host._peer_key.get(peer, ""))
	st["set_at"] = host._now_game_s()
	st["away_at"] = host._now_game_s()
	st["seq"] = host._next_uid
	host._next_uid += 1
	_note_run(host._items[id])

	if _grid_built:
		_grid_add(id)
	else:
		_ensure_grid()   # the first build takes in this one too

	_own(str(st["owner"]), id)
	_snare_practice(peer, host._items[id])

	if str(st.get("kind", "")) == str(cfg.get("kind", "snare_trap")):
		host._goal_event(peer, "snare_set")   # ADD-08: a snare, not the Bird trap kind

	if float(_of_item(host._items[id]).get("shy_full_m", 0.0)) > 0.0:
		_say_nearest(peer, id, _of_item(host._items[id]))


# The Map's marks for the traps the character `key` has set: [[x, z, kind], ...], oldest first; [] for none or no character. Reads only
# that owner's own list: a trap taken up or broken drops out here, at once, with no pass over the world.
func marks_of(key: String) -> Array:
	_ensure_owned()

	if not _owned.has(key):
		return []

	var now_ms: int = SimTime.msec()
	var cached: Array = _marks_cache.get(key, [])

	if not cached.is_empty() and now_ms - int(cached[0]) < int(float(cfg.get("marks_refresh_s", 2.0)) * 1000.0):
		return cached[1]

	var rows: Array = _marks_rows(key)
	_marks_cache[key] = [now_ms, rows, hash(rows)]
	return rows


# A number that changes when the owner's marks do (the server sends them only then), without hashing the rows on every send.
func marks_sig(key: String) -> int:
	marks_of(key)
	return int(_marks_cache[key][2]) if _marks_cache.has(key) else 0


# The owner's marks, read from their own list; traps that sit within a metre of each other and are of one kind are one mark (the Map
# draws one there anyway), so a pile of traps in one spot costs one row to send.
func _marks_rows(key: String) -> Array:
	var ids: Array = _owned[key]
	var out: Array = []

	for i in range(ids.size() - 1, -1, -1):
		var it: Dictionary = host._items.get(ids[i], {})

		if is_snare(it) and str(it["struct"].get("owner", "")) == key:
			out.append([snappedf(float(it["pos"].x), 0.1), snappedf(float(it["pos"].z), 0.1), str(_of_item(it).get("map_kind", it["struct"].get("kind", "")))])   # every pit size is the Map's one pit mark
		else:
			ids.remove_at(i)

	if ids.is_empty():
		_owned.erase(key)

	out.reverse()   # read newest first (so a stale id comes out in place), sent oldest first

	var spots: Dictionary = {}
	var kept: Array = []

	for row in out:
		var spot: String = "%d,%d,%s" % [roundi(float(row[0])), roundi(float(row[1])), str(row[2])]

		if not spots.has(spot):
			spots[spot] = true
			kept.append(row)

	return kept


# Each owner's set traps by their order of setting: one pass over the world items, once (a load); on_placed keeps it after that.
func _ensure_owned() -> void:
	if _owned_built:
		return

	_owned_built = true
	var seqs: Dictionary = {}   # owner key -> [[seq, id], ...]

	for id in host._items:
		var it: Dictionary = host._items[id]

		if not is_snare(it) or str(it["struct"].get("owner", "")) == "":
			continue

		var key: String = str(it["struct"]["owner"])

		if not seqs.has(key):
			seqs[key] = []

		seqs[key].append([float(it["struct"].get("seq", 0)), int(id)])

	for key in seqs:
		var rows: Array = seqs[key]
		rows.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
		_owned[key] = rows.map(func(row): return row[1])


func _own(key: String, id: int) -> void:
	if not _owned_built:
		_ensure_owned()   # the first build takes in this one too
	elif key != "":
		var ids: Array = _owned.get(key, [])
		ids.append(id)
		_owned[key] = ids

	_marks_cache.erase(key)   # a trap just set is on the Map at the next send


# Tracking practice (Dave 23 Nov 2026, "you should get xp for placing snares on trails"; coordinator pick, recorded for his review: Tracking
# grows by tracking, not only by kills). The numbers are traps.json "tracking". A snare set on a trail (trail_at over snare_min) trains
# it, but only away from the spots where that character's snares trained it within snare_spot_s: taking one up and setting it again
# there trains nothing. And every check_s, a player standing on a trail who has walked follow_m since the last look is following it.
# One run_distance read per player per check_s; no work for set snares.
func _snare_practice(peer: int, it: Dictionary) -> void:
	var tc: Dictionary = cfg.get("tracking", {})

	if tc.is_empty() or str(it["struct"].get("kind", "")) != str(cfg.get("kind", "snare_trap")) or trail_at(it["pos"]) < float(tc.get("snare_min", 0.5)):
		return

	var key: String = str(host._peer_key.get(peer, ""))
	var now: float = host._now_game_s()
	var kept: Array = []
	var near: bool = false

	for spot in _snare_xp.get(key, []):
		if now - float(spot[2]) < float(tc.get("snare_spot_s", 86400.0)):
			kept.append(spot)
			near = near or Vector2(float(spot[0]) - it["pos"].x, float(spot[1]) - it["pos"].z).length() < float(tc.get("snare_spot_m", 15.0))

	if not near and host.practice(peer, "track_snare") > 0.0:
		kept.append([it["pos"].x, it["pos"].z, now])

	_snare_xp[key] = kept.slice(maxi(kept.size() - 64, 0))


func _follow_checks() -> void:
	var tc: Dictionary = cfg.get("tracking", {})

	if tc.is_empty() or not host.run_distance.is_valid():
		return

	for peer in _follow_at.keys():
		if not host._peer_pos.has(peer):
			_follow_at.erase(peer)

	for peer in host._peer_pos:
		var p: Vector3 = host._peer_pos[peer]
		var last: Vector3 = _follow_at.get(peer, p)

		if Vector2(p.x - last.x, p.z - last.z).length() < float(tc.get("follow_m", 10.0)) and _follow_at.has(peer):
			continue   # standing about: not following anything (the spot to measure from is kept)

		_follow_at[peer] = p

		if last != p and trail_at(p) >= float(tc.get("follow_min", 0.5)):
			host.practice(int(peer), "track_follow")


# What a restart keeps of Tracking's memory (server_items writes it as tracking_marks.json): the signs each character found and where their
# snares trained it, so a restart never trains the same sign or snare spot again before its time is up.
func saved_marks() -> Dictionary:
	return {"version": 1, "signs": _sign_xp, "snares": _snare_xp}


func load_marks(parsed: Variant) -> void:
	if typeof(parsed) != TYPE_DICTIONARY:
		return

	for part in [["signs", _sign_xp], ["snares", _snare_xp]]:
		var rows: Variant = parsed.get(part[0], {})

		if typeof(rows) != TYPE_DICTIONARY:
			continue

		for key in rows:
			if typeof(rows[key]) != TYPE_ARRAY:
				continue

			var spots: Array = []

			for spot in rows[key]:
				if typeof(spot) == TYPE_ARRAY and (spot as Array).size() >= 3:
					spots.append([float(spot[0]), float(spot[1]), float(spot[2])])

			(part[1] as Dictionary)[str(key)] = spots


# A trail sign the player at `peer` has just spotted (protocol 153; Dave 23 Nov 2026, "spotting animal markings should highlight the
# markings, make a slight sound and give xp for finding them"). The client works the signs out from the routes and plays the highlight
# and sound; this trains Tracking once per sign per character in sign_spot_s, and only for a spot the player is near (sign_reach_m), with
# a trail within sign_trail_m (every sign lies on or beside one) and the Tracking to see the first signs (trail_signs.json see_level: 0 since
# Dave's 23 Nov 2026 ruling that signs are there for everyone, so this gate stays only as a knob).
# Work only when a player spots one: nothing per sign. Returns whether it trained.
func sign_found(peer: int, at: Vector2) -> bool:
	var tc: Dictionary = cfg.get("tracking", {})

	if tc.is_empty() or not host._peer_pos.has(peer) or not host.run_distance.is_valid():
		return false

	var p: Vector3 = host._peer_pos[peer]

	if Vector2(p.x, p.z).distance_to(at) > float(tc.get("sign_reach_m", 12.0)):
		return false

	if _sign_levels.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/look/trail_signs.json"))
		_sign_levels = parsed if typeof(parsed) == TYPE_DICTIONARY else {"see_level": 5}

	if host.working_level(peer, "tracking") < float(_sign_levels.get("see_level", 5)) - 0.5:   # the client shows the whole level; a little rust does not refuse it
		return false

	if float(host.run_distance.call(at.x, at.y, -1)) > float(tc.get("sign_trail_m", 6.0)):
		return false   # INF too: the ground there is not worked out

	var key: String = str(host._peer_key.get(peer, ""))
	var now: float = host._now_game_s()
	var kept: Array = []
	var known: bool = false

	for spot in _sign_xp.get(key, []):
		if now - float(spot[2]) < float(tc.get("sign_spot_s", 259200.0)):
			kept.append(spot)
			known = known or Vector2(float(spot[0]), float(spot[1])).distance_to(at) < float(tc.get("sign_same_m", 2.0))

	var trained: bool = not known and host.practice(peer, "track_sign", 1.0, true) > 0.0   # its own 2 s cooldown: a follow or snare look just before does not eat it

	if trained:
		kept.append([at.x, at.y, now])

	_sign_xp[key] = kept.slice(maxi(kept.size() - 256, 0))
	return trained
