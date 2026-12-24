extends RefCounted

# Lost travellers (/mnt/project-files/design/LOST_TRAVELLERS_PLAN.md v2, Claude's picks open to Dave): now and then a man from a home (slice 1:
# the starter camp) is lost out in the land. Edda says so; boot prints lead from the home's edge to him; near him a player hears his call. A player
# says "Follow me" and leads him home; he walks or jogs after the leader's path, never swims, and rests when the lead goes nowhere. At home the
# leader and those who said "I am with ..." on the way share a pay fixed at the start. Nothing is saved: a restart ends a search quietly.
#
# The traveller is a plain NPC (server_npcs.gd) flagged "ghost" so the schedule, the AI-down sit and sleep and the save all leave him alone.
# shortcut: the "ghost" flag stands in for an own "lost" flag; one NPC id per slot is kept for the run and hidden between searches.
# shortcut: his spot is not checked against trunks or boulders (the server has no flora there); he may stand in a bush.

const CONFIG := "res://data/npcs/lost.json"
const TOWN := "res://data/npcs/town.json"
const COMPASS := ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]   # angle of (dx, dz): +x east, +z south
const STEP_S := 0.2

var cfg: Dictionary = {}
var names: Array = []
var npcs                       # ServerNpcs (its npcs table, _add_npc, _chore_walk, blocked)
var dialogue                   # ServerDialogue (add_tree, flags_of, clear_flag)
var homes: Callable            # () -> [{"id", "x", "z", "r", "teller", "place", "rep"}]: the starter camp, and each town with an inn (slice 2)
var rep_step: Callable         # (peer, rep key): one step of standing ("town:<id>"; a home with no "rep" gives none)
var online: Callable           # () -> peers in the game
var key_of: Callable           # (peer) -> character key
var name_of: Callable          # (peer) -> the name other players see
var position_of: Callable      # (peer) -> Vector3 or null
var say: Callable              # (peer, text): one line in the player's notices
var add_coins: Callable        # (peer, copper)
var practice: Callable         # (peer, action)
var ground_ready: Callable     # (x, z) -> bool: the ground there is read (never a disk read on the main thread)
var prefetch: Callable         # (x, z): read that ground on a worker thread
var height: Callable           # (x, z) -> float
var wet: Callable              # (x, z) -> bool: any water there
var no_go: Callable            # (x, z) -> bool: a town, clan land, a cave mouth, or near goblin or bandit sites
var lay_marks: Callable        # (key, [[anchor Vector3, [[dx, dy, dz, yaw deg], ...]], ...]): boot prints as world marks (server_items)
var clear_marks: Callable      # (key)
var roster_changed: Callable   # (): the NPC roster goes out again (a new name)
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

var searches: Dictionary = {}  # npc id -> search record
var _wait: Dictionary = {}     # home id -> seconds waited with a player in the game since its last search ended
var _acc: float = 0.0
var _t: float = 0.0
var _practice_at: Dictionary = {}   # peer -> [position at the last check, time]


func setup() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG)) if FileAccess.file_exists(CONFIG) else null
	cfg = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	var town: Variant = JSON.parse_string(FileAccess.get_file_as_string(TOWN)) if FileAccess.file_exists(TOWN) else null
	names = (town as Dictionary).get("worker_names", ["Aldo"]) if typeof(town) == TYPE_DICTIONARY else ["Aldo"]
	rng.randomize()   # luck-exempt: where and how far a lost man wanders, no player outcome


func _f(name: String, fallback: float) -> float:
	return float(cfg.get(name, fallback))


static func compass(from: Vector2, to: Vector2) -> String:
	var d: Vector2 = to - from
	return COMPASS[posmod(roundi(d.angle() / (PI / 4.0)), 8)]


func tick(delta: float) -> void:
	_acc += delta

	if _acc < STEP_S:
		return

	var dt: float = _acc
	_acc = 0.0
	_t += dt
	var peers: Array = online.call() if online.is_valid() else []

	for home in (homes.call() if homes.is_valid() else []):
		_start_if_due(home, peers, dt)

	for id in searches.keys():
		_step(searches[id], peers, dt)

	_hear_edda(peers)
	_practice(peers)


# --- Start: one traveller a home (two on a busy evening), gap_s after the last one, counted only while a player is in the game ---

func _start_if_due(home: Dictionary, peers: Array, dt: float) -> void:
	var hid: String = str(home.get("id", ""))

	if peers.is_empty():
		return

	var open: Array = searches.values().filter(func(s: Dictionary) -> bool: return str(s["home"]["id"]) == hid and not ["done", "leaving"].has(str(s["state"])))   # one home again is no search
	var slots: int = 2 if peers.size() >= int(_f("crowd", 4)) else 1

	if open.size() >= slots:
		return

	_wait[hid] = float(_wait.get(hid, 0.0)) + dt

	if float(_wait[hid]) < _f("gap_s", 1800.0):
		return

	var id: String = ""

	for n in 2:
		var try: String = "lost_%s_%d" % [hid, n + 1]

		if not searches.has(try) or str(searches[try]["state"]) == "done":
			id = try
			break

	if id == "":
		return   # both still in sight of players at home: the next tick tries again

	_wait[hid] = 0.0

	var bearing: float = rng.randf() * TAU   # luck-exempt: where a man went, no player roll

	for s in open:   # a second traveller goes another way
		if absf(angle_difference(bearing, float(s["bearing"]))) < PI / 2.0:
			bearing = float(s["bearing"]) + PI

	var edge: Vector2 = Vector2(float(home["x"]), float(home["z"])) + Vector2.from_angle(bearing) * (float(home["r"]) + 2.0)
	var goal_m: float = rng.randf_range(_f("min_m", 250.0), _f("max_m", 700.0))   # luck-exempt: how far he strays (world layout, no player roll; the pay follows the walk)
	var man: String = str(names[rng.randi() % names.size()])   # luck-exempt: his name
	searches[id] = {"id": id, "home": home, "state": "route", "bearing": bearing, "want": bearing, "route": PackedVector2Array([edge]),
		"goal_m": goal_m, "name": man, "started": _t,
		"asked": {}, "with": {}, "leader": 0, "path": [], "said": -INF, "called": -INF, "progress": _t, "best": INF}


# The route grows one step at a time over ticks: a step waits (and asks for the ground) when its ground is not read yet. Dry, not steep,
# never into a town, clan land or near goblins or bandits; it wanders a little off the first bearing, as a lost man does.
func _grow(s: Dictionary) -> void:
	var route: PackedVector2Array = s["route"]
	var at: Vector2 = route[route.size() - 1]
	var step: float = _f("step_m", 9.0)

	for _n in 8:   # at most 8 steps a tick
		if float(route.size() - 1) * step >= float(s["goal_m"]):
			_place(s)
			return

		if ground_ready.is_valid() and not bool(ground_ready.call(at.x, at.y)):
			if prefetch.is_valid():
				prefetch.call(at.x, at.y)

			return

		var wander: float = deg_to_rad(rng.randf_range(-_f("wander_deg", 15.0), _f("wander_deg", 15.0)))   # luck-exempt: his route's wander, no player outcome
		s["want"] = clampf(angle_difference(float(s["bearing"]), float(s["want"]) + wander), \
				-deg_to_rad(_f("max_off_deg", 45.0)), deg_to_rad(_f("max_off_deg", 45.0))) + float(s["bearing"])
		var y0: float = float(height.call(at.x, at.y)) if height.is_valid() else 0.0
		var best: Vector2 = Vector2.INF
		var best_cost: float = INF

		for k in range(-3, 4):
			var turn: float = deg_to_rad(_f("turn_deg", 20.0)) * float(k)
			var next: Vector2 = at + Vector2.from_angle(float(s["want"]) + turn) * step

			if ground_ready.is_valid() and not bool(ground_ready.call(next.x, next.y)):
				if prefetch.is_valid():
					prefetch.call(next.x, next.y)

				return

			var own: bool = next.distance_to(Vector2(float(s["home"]["x"]), float(s["home"]["z"]))) <= float(s["home"]["r"]) + 40.0   # his own town's ring is no bar (shortcut: no_go is skipped whole there; his end spot is always checked)

			if (wet.is_valid() and bool(wet.call(next.x, next.y))) or (not own and no_go.is_valid() and bool(no_go.call(next.x, next.y))):
				continue

			var rise: float = absf((float(height.call(next.x, next.y)) if height.is_valid() else 0.0) - y0) / step

			if rise > _f("max_rise", 0.5):
				continue

			var cost: float = rise + absf(turn) * 0.3

			if cost < best_cost:
				best_cost = cost
				best = next

		if best == Vector2.INF:   # boxed in: a short route ends here; a too short one is dropped and the next try goes another way
			if float(route.size() - 1) * step >= _f("min_m", 250.0):
				_place(s)
			else:
				s["state"] = "done"
				_wait[str(s["home"]["id"])] = _f("gap_s", 1800.0) - 60.0

			return

		route.append(best)
		s["route"] = route
		at = best


# The route is whole: he is put at its end once no player can see the spot, the prints are laid and the home is told.
func _place(s: Dictionary, peers: Array = []) -> void:
	var route: PackedVector2Array = s["route"]
	var end: Vector2 = route[route.size() - 1]
	var home_at: Vector2 = Vector2(float(s["home"]["x"]), float(s["home"]["z"]))

	if end.distance_to(home_at) <= _f("see_m", 120.0) + float(s["home"]["r"]) or (str(s["state"]) == "fix" and _t - float(s["started"]) > _f("fix_s", 600.0)):
		s["state"] = "done"   # the route bent back near home, or a player stays at its end: dropped; the next try goes another way soon
		_wait[str(s["home"]["id"])] = _f("gap_s", 1800.0) - 60.0
		return

	for p in (online.call() if online.is_valid() else peers):
		var at: Variant = position_of.call(p) if position_of.is_valid() else null

		if at != null and Vector2((at as Vector3).x - end.x, (at as Vector3).z - end.y).length() <= _f("see_m", 120.0):
			s["state"] = "fix"   # someone stands there: wait (checked each tick)
			return

	var id: String = str(s["id"])
	var spot: Vector3 = Vector3(end.x, float(height.call(end.x, end.y)) if height.is_valid() else 0.0, end.y)

	if not npcs.npcs.has(id):
		npcs._add_npc({"id": id, "name": s["name"], "role": "traveller", "voice": "", "outfit": ""}, spot)
		npcs.npcs[id]["ghost"] = true   # shortcut: no schedule, no AI-down sit, not saved (see the header)

	var npc: Dictionary = npcs.npcs[id]
	npc["name"] = s["name"]
	npc["home"] = spot
	npc["pos"] = spot
	npc["placed"] = true
	npc["hidden"] = false
	npc["speed"] = 0.0
	for k in ["detour", "best_d", "sides", "slow_s", "goal_was", "detour_s"]:
		npc.erase(k)

	s["pay"] = int(_f("pay_base", 15.0)) + int(float(route.size() - 1) * _f("step_m", 9.0) / _f("pay_per_m", 25.0))   # fixed now, from the route
	s["best"] = end.distance_to(home_at)
	s["state"] = "out"
	s["started"] = _t
	s["progress"] = _t

	if dialogue != null:
		dialogue.add_tree(id, _tree())

	if lay_marks.is_valid():
		lay_marks.call(id, _marks(route))

	if roster_changed.is_valid():
		roster_changed.call()

	var teller: String = str(s["home"].get("teller", "Edda"))

	for p in (online.call() if online.is_valid() else []):
		var at: Variant = position_of.call(p) if position_of.is_valid() else null

		if at != null and Vector2((at as Vector3).x, (at as Vector3).z).distance_to(home_at) <= float(s["home"]["r"]) + 30.0 and say.is_valid():
			say.call(p, "%s: %s went out at dawn and is not back." % [teller, s["name"]])


# Two boot prints every step_m along the route, mark_spots steps to a mark (a mark's prints sit near it, so it is sent with them).
func _marks(route: PackedVector2Array) -> Array:
	var rows: Array = []
	var spots: int = maxi(int(_f("mark_spots", 15.0)), 1)

	for first in range(0, route.size(), spots):
		var a: Vector2 = route[mini(first + floori(spots / 2.0), route.size() - 1)]   # the middle: every print within 100 m of its mark (server_items NEAR_M)
		var anchor: Vector3 = Vector3(a.x, float(height.call(a.x, a.y)) if height.is_valid() else 0.0, a.y)
		var tracks: Array = []

		for i in range(first, mini(first + spots, route.size())):
			var p: Vector2 = route[i]
			var way: Vector2 = (route[mini(i + 1, route.size() - 1)] - route[maxi(i - 1, 0)]).normalized()
			var yaw: float = rad_to_deg(atan2(way.x, way.y))

			for side in [-1.0, 1.0]:
				var q: Vector2 = p + way.orthogonal() * 0.15 * side + way * (0.35 * side)
				var y: float = float(height.call(q.x, q.y)) if height.is_valid() else 0.0
				tracks.append([snappedf(q.x - anchor.x, 0.01), snappedf(y - anchor.y, 0.01), snappedf(q.y - anchor.z, 0.01), snappedf(yaw, 1.0)])

		rows.append([anchor, tracks])

	return rows


func _tree() -> Dictionary:
	return {"npc": "traveller", "voice": "", "roots": [{"node": "hello"}],
		"nodes": {
			"hello": {"text": "Thank the gods. I lost my way, and my legs are done in.", "choices": [{"text": "Follow me.", "goto": "lead"},
				{"text": "I am with the one leading you.", "goto": "with"}, {"text": "Goodbye.", "goto": "bye"}]},
			"lead": {"text": "Lead on. I am right behind you.", "effects": [{"set_flag": "lead"}], "end": true},
			"with": {"text": "Good. The more of us, the better.", "effects": [{"set_flag": "with"}], "end": true},
			"bye": {"text": "Do not leave me out here long.", "end": true}}}


# --- One search ---

func _step(s: Dictionary, peers: Array, dt: float) -> void:
	match str(s["state"]):
		"route":
			_grow(s)
		"fix":
			_place(s, peers)
		"out":
			_out(s, peers, dt)
		"leaving":   # home or given up: he goes from the game once nobody can see him
			_leave_if_unseen(s, peers)


func _npc(s: Dictionary) -> Dictionary:
	return npcs.npcs.get(str(s["id"]), {})


func _near(peer: int, at: Vector3, m: float) -> bool:
	var p: Variant = position_of.call(peer) if position_of.is_valid() else null
	return p != null and Vector2((p as Vector3).x - at.x, (p as Vector3).z - at.z).length() <= m


func _out(s: Dictionary, peers: Array, dt: float) -> void:
	var npc: Dictionary = _npc(s)

	if npc.is_empty():
		s["state"] = "done"
		return

	var id: String = str(s["id"])
	var leader: int = int(s["leader"])

	for p in peers:   # his talk: "Follow me" and "I am with ..." (flags, read and cleared here; only from beside him, so an old flag does nothing)
		var key: String = str(key_of.call(p)) if key_of.is_valid() else ""
		var flags: Dictionary = dialogue.flags_of(key, id) if dialogue != null and key != "" else {}

		if flags.is_empty():
			continue

		var here: bool = _near(p, npc["pos"], _f("talk_m", 12.0))

		if flags.has("lead"):
			dialogue.clear_flag(key, id, "lead")

			if here and (leader == 0 or not peers.has(leader)):
				if str(s.get("led_by", "")) != key:
					s["with"] = {}   # a new leader: those who walked with the last one say so again
					s["led_by"] = key

				leader = p
				s["leader"] = p
				s["path"] = []
				s["progress"] = _t
				s["best"] = Vector2(npc["pos"].x - float(s["home"]["x"]), npc["pos"].z - float(s["home"]["z"])).length()
			elif here and leader != p and say.is_valid():
				say.call(p, "%s leads him already. Tell him you are with them to share the pay." % _name(leader))

		if flags.has("with"):
			dialogue.clear_flag(key, id, "with")
			var home_d: float = Vector2(npc["pos"].x - float(s["home"]["x"]), npc["pos"].z - float(s["home"]["z"])).length()

			if here and leader != 0 and p != leader and home_d - float(s["home"]["r"]) >= _f("with_min_home_m", 100.0):   # out past the home's edge, not at it
				s["with"][key] = true
			elif here and say.is_valid():
				say.call(p, "Somebody must lead him first, and far from home." if leader == 0 or p == leader else "Walk out to him from farther away to share the pay.")

	if leader != 0 and (not peers.has(leader) or position_of.call(leader) == null):
		leader = 0   # the leader left the game: he waits where he is
		s["leader"] = 0

	if leader == 0:
		_call(s, npc, peers)

		if _t - float(s["started"]) > _f("limit_s", 5400.0):   # the whole search is too long and nobody leads him now: he finds his own way back
			_end(s, peers, false)

		return

	_follow(s, npc, leader, dt)
	var home_at: Vector2 = Vector2(float(s["home"]["x"]), float(s["home"]["z"]))
	var d: float = Vector2(npc["pos"].x, npc["pos"].z).distance_to(home_at)

	if d <= float(s["home"]["r"]):
		_end(s, peers, true)
		return

	if d < float(s["best"]) - _f("rest_progress_m", 20.0):
		s["best"] = d
		s["progress"] = _t
	elif _t - float(s["progress"]) > _f("rest_s", 600.0):   # the lead goes nowhere: he sits down; anyone may lead him again
		_tell(leader, s, "I must rest. Come back for me.")
		npc["speed"] = 0.0
		npc["state"] = npcs.STAND
		s["leader"] = 0
		s["path"] = []
		s["progress"] = _t
		s["best"] = d


func _call(s: Dictionary, npc: Dictionary, peers: Array) -> void:
	if _t - float(s["called"]) < _f("call_s", 60.0):
		return

	s["called"] = _t

	for p in peers:
		var at: Variant = position_of.call(p) if position_of.is_valid() else null

		if at != null and _near(p, npc["pos"], _f("call_m", 120.0)) and say.is_valid():
			say.call(p, "You hear a call for help to the %s." % compass(Vector2((at as Vector3).x, (at as Vector3).z), Vector2(npc["pos"].x, npc["pos"].z)))


# He walks the leader's own path (points point_m apart), so he goes where the leader went: round water and rocks. He jogs when the leader is
# ahead, stops when the leader is far, and never steps into deep water: he then makes for the leader straight, or waits and says why.
func _follow(s: Dictionary, npc: Dictionary, leader: int, dt: float) -> void:
	var by: Vector3 = position_of.call(leader)
	var path: Array = s["path"]

	if path.is_empty() or (path[path.size() - 1] as Vector3).distance_to(by) >= _f("point_m", 2.0):
		path.append(by)

		if path.size() > 400:
			path.pop_front()

	var gap: float = Vector2(by.x - npc["pos"].x, by.z - npc["pos"].z).length()

	if gap > _f("far_m", 40.0):
		npc["speed"] = 0.0
		npc["state"] = npcs.STAND
		_tell_every(leader, s, "Wait!")
		return

	if gap <= _f("close_m", 2.5):
		npc["speed"] = 0.0
		npc["state"] = npcs.STAND
		path.clear()
		return

	while not path.is_empty() and Vector2((path[0] as Vector3).x - npc["pos"].x, (path[0] as Vector3).z - npc["pos"].z).length() < 1.5:
		path.pop_front()

	var goal: Vector3 = path[0] if not path.is_empty() else by

	if _deep(goal):
		path.clear()
		goal = by

		if _deep(goal):
			npc["speed"] = 0.0
			npc["state"] = npcs.STAND
			_tell_every(leader, s, "I cannot swim. Find a shallow place.")
			return

	var top: float = _f("follow_mps", 3.2) if gap > _f("jog_after_m", 8.0) else _f("walk_mps", 1.4)
	npcs._chore_walk(npc, goal, top, dt)
	npc["home"] = npc["pos"]   # a player gone and back: he is woken where he stands


func _deep(at: Vector3) -> bool:
	return npcs.blocked.is_valid() and bool(npcs.blocked.call(at.x, at.z))


func _name(peer: int) -> String:
	return str(name_of.call(peer)) if name_of.is_valid() else "Someone"


func _tell(peer: int, s: Dictionary, text: String) -> void:
	if say.is_valid():
		say.call(peer, "%s: %s" % [s["name"], text])


func _tell_every(peer: int, s: Dictionary, text: String) -> void:
	if _t - float(s["said"]) >= _f("say_s", 20.0):
		s["said"] = _t
		_tell(peer, s, text)


# Home (paid) or given up (nobody led him in time). The prints go; those who asked hear how it ended.
func _end(s: Dictionary, peers: Array, home: bool) -> void:
	var npc: Dictionary = _npc(s)
	var teller: String = str(s["home"].get("teller", "Edda"))
	var line: String = "%s: %s found his way back by himself, cold and cross." % [teller, s["name"]]

	if home:
		var leader: int = int(s["leader"])
		var payees: Array = [leader]

		for p in peers:
			var key: String = str(key_of.call(p)) if key_of.is_valid() else ""

			if p != leader and s["with"].has(key) and not npc.is_empty() and _near(p, npc["pos"], _f("share_m", 40.0)):
				payees.append(p)

		var share: int = maxi(floori(float(s["pay"]) / float(payees.size())), 1)

		for p in payees:
			if add_coins.is_valid():
				add_coins.call(p, share)

			_tell(p, s, "Thank you. Here is %d copper for your trouble." % share)

			if rep_step.is_valid() and str(s["home"].get("rep", "")) != "":
				rep_step.call(p, str(s["home"]["rep"]))   # the town remembers who brought its man home

		line = "%s: %s is home. %s brought him." % [teller, s["name"], _name(leader)]
		s["asked"][str(key_of.call(leader)) if key_of.is_valid() else ""] = true

	for p in peers:
		var key: String = str(key_of.call(p)) if key_of.is_valid() else ""

		if s["asked"].has(key) and say.is_valid():
			say.call(p, line)

	if clear_marks.is_valid():
		clear_marks.call(str(s["id"]))

	if dialogue != null:   # home or gone: no more "Follow me"
		dialogue.add_tree(str(s["id"]), {"npc": "traveller", "voice": "", "roots": [{"node": "done"}], "nodes": {"done": {"text": "I am going home to sleep for a week.", "end": true}}})

	if not npc.is_empty():
		npc["speed"] = 0.0
		npc["state"] = npcs.STAND

	s["leader"] = 0
	s["state"] = "leaving"


func _leave_if_unseen(s: Dictionary, peers: Array) -> void:
	var npc: Dictionary = _npc(s)

	if not npc.is_empty():
		for p in peers:
			if _near(p, npc["pos"], _f("see_m", 120.0)):
				return

		npc["hidden"] = true

	s["state"] = "done"


# --- Edda: "Anyone lost out there?" (edda.json sets lost_ask; read and cleared here) ---

func _hear_edda(peers: Array) -> void:
	if dialogue == null:
		return

	var edda: String = str(cfg.get("edda", "edda"))

	for p in peers:
		var key: String = str(key_of.call(p)) if key_of.is_valid() else ""

		if key == "" or not dialogue.flags_of(key, edda).has("lost_ask"):
			continue

		dialogue.clear_flag(key, edda, "lost_ask")
		var told: bool = false

		for s in searches.values():
			if str(s["state"]) != "out" or str(s["home"].get("teller", "Edda")).to_lower() != edda:
				continue

			s["asked"][key] = true
			told = true

			if say.is_valid():
				say.call(p, "Edda: " + _where_line(s))

		if not told and say.is_valid():
			say.call(p, "Edda: Nobody is missing now.")


func _where_line(s: Dictionary) -> String:
	var way: String = COMPASS[posmod(roundi(float(s["bearing"]) / (PI / 4.0)), 8)]
	return "%s left by the %s side. Look for boot prints at the %s's %s edge." % [s["name"], way, str(s["home"].get("place", "camp")), way]


# The innkeeper's "Any news?" (server_dialogue.gd inn_rumour asks here first): a man lost from this town comes before any rumour. "" = none.
func word_at(key: String, post: Vector3) -> String:
	var lines: Array = []

	for s in searches.values():
		if str(s["state"]) != "out" or str(s["home"].get("place", "camp")) == "camp":
			continue

		if Vector2(post.x - float(s["home"]["x"]), post.z - float(s["home"]["z"])).length() <= float(s["home"]["r"]) + 50.0:
			s["asked"][key] = true
			lines.append(_where_line(s))   # two lost on a busy evening: both told

	return " ".join(lines)


# --- Tracking practice at the game-trail rate: each practice_s, practice_walk_m walked, within practice_near_m of a laid trail ---

func _practice(peers: Array) -> void:
	for p in peers:
		var at: Variant = position_of.call(p) if position_of.is_valid() else null

		if at == null:
			continue

		var last: Array = _practice_at.get(p, [at, _t])

		if not _practice_at.has(p):
			_practice_at[p] = last

		if _t - float(last[1]) < _f("practice_s", 30.0):
			continue

		_practice_at[p] = [at, _t]

		if (at as Vector3).distance_to(last[0]) < _f("practice_walk_m", 10.0) or not _on_trail(at):
			continue

		if practice.is_valid():
			practice.call(p, "track_follow")

	for p in _practice_at.keys():
		if not peers.has(p):
			_practice_at.erase(p)


func _on_trail(at: Vector3) -> bool:
	var here: Vector2 = Vector2(at.x, at.z)
	var near_m: float = _f("practice_near_m", 6.0)

	for s in searches.values():
		if str(s["state"]) != "out":
			continue

		var route: PackedVector2Array = s["route"]

		for i in range(1, route.size()):
			if Geometry2D.get_closest_point_to_segment(here, route[i - 1], route[i]).distance_to(here) <= near_m:
				return true

	return false


func forget_peer(peer: int) -> void:
	_practice_at.erase(peer)
