extends RefCounted
# Defend the town (plan /mnt/project-files/design/DEFEND_TOWN_PLAN.md, coordinator picks 22 Dec 2026, open to Dave): players inside the
# town wall help hold a battered gate in a goblin town raid (town_walls.gd hit_gate).
# - Brace: players inside the ring within brace_m of the gate when a blow lands: it counts 1 / (1 + bracers), at most brace_max of them.
# - Mend: a bracer with a hammer in hand and a log in his pack takes mend_blows (by crafting level) off the count, one log, every mend_s.
# - Alarm: the first blow on a gate in a raid tells the players near the town what to do; bracers hear the count every say_every blows.
# - Thanks (the raid held, or won): Tom pays a pool of thanks_per_goblin a goblin from the town funds, split by points (presence, bracing,
#   mends, hits), town standing, a news line naming them, titles at the raids-held marks.
# Raid record in t.defence {pts {key: [points, peer]}, blows, hits, alarm [gate ids], said {gate id: count}, mend {key: game s}, start};
# raids held by player key in t.defenders. Numbers: data/npcs/town_walls.json "defence". Held by TownWalls as `defence`.

var name_of: Callable   # (peer) -> the player's shown name (server_players.name_of; terrain_server sets it); never the character key
var _host: WeakRef   # ServerTown
var _walls: WeakRef  # TownWalls (its numbers and the ring)
var town:
	get:
		return _host.get_ref()


func _init(host, walls) -> void:
	_host = weakref(host)
	_walls = weakref(walls)


func cfg() -> Dictionary:
	var w = _walls.get_ref()
	return w.cfg().get("defence", {}) if w != null else {}


func _rec(t: Dictionary) -> Dictionary:
	var now: float = town._now()

	if t.has("defence") and now - float(t["defence"].get("start", now)) > town.DAY_S * 0.5:
		t.erase("defence")   # a raid that never ended (a restart): forgotten after half a day

	if not t.has("defence"):
		t["defence"] = {"pts": {}, "blows": 0, "hits": 0, "alarm": [], "said": {}, "mend": {}, "start": now}

	return t["defence"]


func _add(rec: Dictionary, peer: int, pts: float) -> void:
	var key: String = str(town.items.key_of(peer))

	if key == "":
		return

	var row: Array = rec["pts"].get(key, [0.0, peer])
	rec["pts"][key] = [float(row[0]) + pts, peer]


# The players on line inside the ring (c, r_mid): [[peer, Vector3]].
func _inside(t: Dictionary) -> Array:
	var ring: Dictionary = t.get("wall_ring", {})
	var out: Array = []

	if ring.is_empty() or town.items == null:
		return out

	var c: Vector2 = Vector2(float(ring["c"][0]), float(ring["c"][1]))

	for peer in town.items.peer_ids():
		var at: Variant = town.items.position_of(int(peer))

		if at is Vector3 and Vector2(at.x, at.z).distance_to(c) < float(ring["r_in"]) and not town.items.fainted_of(int(peer)) and not town.items.sleeping_of(int(peer)):
			out.append([int(peer), at])   # inside as the goblins reckon it (r_in), awake

	return out


# A goblin blow on the shut gate `g` (gates() row): what it adds to the gate's count (bracing makes it less; mends take blows off: may be
# below zero).
func blow(t: Dictionary, g: Dictionary, have: float) -> float:
	var dc: Dictionary = cfg()

	if dc.is_empty():
		return 1.0

	var rec: Dictionary = _rec(t)
	rec["blows"] = int(rec["blows"]) + 1
	var gid: String = str(int(g["id"]))
	_alarm(t, rec, g, gid)
	var gate: Vector2 = Vector2(g["pos"].x, g["pos"].z)
	var near: Array = _inside(t).filter(func(p): return Vector2(p[1].x, p[1].z).distance_to(gate) <= float(dc.get("brace_m", 3.0)))
	near.sort_custom(func(a, b): return Vector2(a[1].x, a[1].z).distance_to(gate) < Vector2(b[1].x, b[1].z).distance_to(gate))
	near = near.slice(0, int(dc.get("brace_max", 3)))
	var guards: int = _guards_at(t, gate, int(dc.get("brace_max", 3)) - near.size())   # the town guards by the gate brace too, after the players (design/GATE_GUARDS_PLAN.md)
	var counts: float = 1.0 / (1.0 + near.size() + guards)

	if near.is_empty():
		return counts   # guards only: no points, no mend (weapon in hand, no hammer), nobody to tell

	for p in near:
		_add(rec, int(p[0]), (1.0 - counts) / (near.size() + guards))   # a player's per-head share of what the bracers save

	var mended: float = 0.0
	var now: float = town._now()

	for p in near:
		if have + counts - mended >= 1.0:   # a mend only where a blow's damage is there to mend
			mended += minf(_mend(rec, int(p[0]), now), have + counts - mended)

	var said: int = int(rec["said"].get(gid, 0)) + 1
	rec["said"][gid] = said

	if said % maxi(int(dc.get("say_every", 4)), 1) == 0:
		var w = _walls.get_ref()
		for p in near:
			town.items._say(int(p[0]), "The gate holds: %d of %d." % [maxi(int(have + counts - mended), 0), int(w.cfg().get("gate_blows", 24)) if w != null else 24])

	return counts - mended


# The town guards standing (not knocked out) within brace_m of the gate, at most room (the gate guards at night, town_walls.gd gate_post). A
# guard braces as a player does (the same 1 / (1 + bracers)); he earns no thanks points (wages pay him).
func _guards_at(t: Dictionary, gate: Vector2, room: int) -> int:
	if room <= 0 or town.npcs == null:
		return 0

	var reach: float = float(cfg().get("brace_m", 3.0))
	var ring: Dictionary = t.get("wall_ring", {})
	var c: Vector2 = Vector2(float(ring.get("c", [0.0, 0.0])[0]), float(ring.get("c", [0.0, 0.0])[1]))
	var r_in: float = float(ring.get("r_in", 0.0))
	var n: int = 0

	for sid in t.get("staff", []):
		if str(town.staff.get(str(sid), {}).get("role", "")) != "guard" or not (town.npcs.npcs as Dictionary).has(str(sid)):
			continue

		var npc: Dictionary = town.npcs.npcs[str(sid)]

		var at: Vector2 = Vector2(npc["pos"].x, npc["pos"].z)

		if float(npc.get("out_s", 0.0)) <= 0.0 and at.distance_to(gate) <= reach and at.distance_to(c) < r_in:   # inside the ring, as players (_inside): one fighting outside does not brace
			n += 1

	return mini(n, room)


# A bracer's mend: hammer in hand, a log in his pack, not in the last mend_s. The blows it takes off.
func _mend(rec: Dictionary, peer: int, now: float) -> float:
	var dc: Dictionary = cfg()
	var key: String = str(town.items.key_of(peer))

	if now - float(rec["mend"].get(key, -1.0e12)) < float(dc.get("mend_s", 5.0)) * 24.0:   # real seconds; the game clock runs 24:1
		return 0.0

	var number: int = town.items.held_number(peer)

	if number <= 0 or str(town.items.table.entry(town.items.table.id_of(number)).get("tool_class", "")) != "hammer":
		return 0.0

	var log_n: int = town.items.table.number_of(str(dc.get("mend_item", "log")))

	if town.items.count_for(peer, str(dc.get("mend_item", "log"))) <= 0 or not town.items.take(peer, log_n, 1):
		return 0.0

	rec["mend"][key] = now
	var level: float = town.items.working_level(peer, str(dc.get("mend_skill", "crafting")))
	var steps: Array = dc.get("mend_blows", [[0, 2], [24, 3], [49, 4], [74, 5]])
	var off: float = 0.0

	for row in steps:
		if level >= float(row[0]):
			off = float(row[1])

	town.items.practice(peer, str(dc.get("mend_action", "tool_care")))
	_add(rec, peer, float(dc.get("mend_pts", 1.0)))
	return off


# The first blow on this gate in the raid: the players near the town are told where and what to do.
func _alarm(t: Dictionary, rec: Dictionary, g: Dictionary, gid: String) -> void:
	if (rec["alarm"] as Array).has(gid):
		return

	rec["alarm"].append(gid)
	var out: Vector2 = g["out"]
	var side: String = ["east", "south", "west", "north"][posmod(roundi(out.angle() / (PI * 0.5)), 4)]   # +x east, +z south
	var stone: Vector2 = Vector2(float(t["x"]), float(t["z"]))
	var near_m: float = float(cfg().get("alarm_m", 120.0))

	for peer in town.items.peer_ids():
		var at: Variant = town.items.position_of(int(peer))

		if at is Vector3 and Vector2(at.x, at.z).distance_to(stone) <= near_m:
			town.items._say(int(peer), "Goblins batter the %s gate! Stand against it to hold it." % side)


# A band goblin hurt (or killed) by a player in a raid on this town (slice 2: server_raiders.gd hook).
func hit(t: Dictionary, peer: int, kill: bool) -> void:
	var rec: Dictionary = _rec(t)
	rec["hits"] = int(rec["hits"]) + 1
	_add(rec, peer, float(cfg().get("kill_pts" if kill else "hit_pts", 3.0 if kill else 2.0)))


# The raid held (or won): Tom thanks the defenders. The copper paid in all.
func thank(t: Dictionary, n: int, won: bool) -> int:
	var dc: Dictionary = cfg()

	if dc.is_empty():
		return 0

	var rec: Dictionary = _rec(t)

	for p in _inside(t):
		_add(rec, int(p[0]), float(dc.get("present_pts", 1.0)))

	var online: Dictionary = {}

	if town.items != null:   # no item server (tests, early start): nobody on line is paid
		for peer in town.items.peer_ids():
			online[str(town.items.key_of(int(peer)))] = int(peer)

	var rows: Dictionary = {}

	for key in rec["pts"]:
		if online.has(key):
			rows[key] = [float(rec["pts"][key][0]), online[key]]   # on line now (a new peer after a rejoin); one who left is not paid

	t.erase("defence")

	if rows.is_empty():
		return 0

	var minimum: int = int(dc.get("thanks_min", 2))
	var struck: bool = int(rec["blows"]) > 0 or int(rec["hits"]) > 0
	var pool: int = mini(n * int(dc.get("thanks_per_goblin", 6)) if struck else minimum * rows.size(), int(t["funds_copper"]))
	var total: float = 0.0

	for key in rows:
		total += float(rows[key][0])

	var even: bool = pool < minimum * rows.size()
	var share: Dictionary = {}
	var given: int = 0
	var top: String = ""

	for key in rows:
		share[key] = floori(float(pool) / rows.size()) if even else floori(float(pool - minimum * rows.size()) * float(rows[key][0]) / maxf(total, 0.001)) + minimum
		given += int(share[key])
		top = key if top == "" or float(rows[key][0]) > float(rows[top][0]) else top

	if not even:
		share[top] = int(share[top]) + pool - given   # what rounding left goes to the best defender

	var paid: int = 0
	var names: Array = []
	var held: Dictionary = t.get("defenders", {})
	var shown_of: Dictionary = t.get("defender_names", {})   # key -> shown name, for the board (never the key itself on show)

	for key in rows:
		var peer: int = int(rows[key][1])
		var pts: float = float(rows[key][0])
		var copper: int = mini(int(share[key]), pool - paid)
		paid += copper
		held[key] = int(held.get(key, 0)) + 1
		var title: String = _title(int(held[key]))
		var line: String = "Tom: \"You held the wall. The town thanks you.\" %d copper.%s" % [copper, (" You are %s of %s." % [title, str(t.get("name", "the town"))]) if title != "" else ""]

		if copper > 0:
			town.items.add_coins(peer, copper, "trade")

		town.items.add_rep(peer, "town:%s" % str(t["id"]), 2 if pts >= float(dc.get("star_pts", 5.0)) else 1)
		town.items._say(peer, line)
		var shown: String = str(name_of.call(peer)) if name_of.is_valid() else ""

		if shown != "":
			shown_of[key] = shown
		names.append((shown if shown != "" else "a defender") + (" (%s)" % title if title != "" else ""))

	t["defenders"] = held
	t["defender_names"] = shown_of
	t["funds_copper"] = int(t["funds_copper"]) - paid
	town._dirty = true
	town._log(t, "%s %s the wall against %d goblins; the town thanks them with %d copper" % [", ".join(names), "defended" if won else "held", n, paid])
	return paid


# The job board's Notices (town_board.gd notices): the board_top defenders by raids held, by shown name (one with no shown name is left out).
func board_lines(t: Dictionary) -> Array:
	var held: Dictionary = t.get("defenders", {})
	var shown_of: Dictionary = t.get("defender_names", {})
	var keys: Array = held.keys().filter(func(k): return str(shown_of.get(k, "")) != "")
	keys.sort_custom(func(a, b): return int(held[a]) > int(held[b]) or (int(held[a]) == int(held[b]) and str(shown_of[a]) < str(shown_of[b])))
	var rows: Array = []

	for k in keys.slice(0, int(cfg().get("board_top", 3))):
		var title: String = _title(int(held[k]))
		rows.append("%s%s, %d %s" % [str(shown_of[k]), (" (%s)" % title) if title != "" else "", int(held[k]), "raid" if int(held[k]) == 1 else "raids"])

	return [] if rows.is_empty() else ["Defenders of the wall: " + "; ".join(rows) + "."]


# The title for this many raids held: [[raids, title]] in titles, the highest reached; "" below the first.
func _title(raids: int) -> String:
	var out: String = ""

	for row in cfg().get("titles", []):
		if raids >= int(row[0]):
			out = str(row[1])

	return out
