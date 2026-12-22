extends SceneTree

# Ghosts in ruins (Dave 30 Nov 2026; docs/design/RUIN_GHOSTS.md, data/npcs/ruins.json, src/stream/server_ruins.gd). Checks:
# - candidates are fixed by the seed, about share of the cells, none in the start area round the town point;
# - a ruin's pieces are the same twice, always have the doorway, and every kind is a stone structure in structures.json;
# - the ground tests: flat dry ground fits; steep ground, water, a trunk in a wall or unread ground do not;
# - a player within lay_m lays the ruin (its spot saved, its pieces handed to the world) and adds its ghost to the NPCs and the roster;
# - the ghost is hidden by day and shown by night; its talk opens on its story, then where to dig once led, then its thanks once found;
# - Show me: it glides to its cache, waits for a player who falls behind, stops 3 m short and points at it, then fades with a notice;
# - a dig within find_m of the cache by a player it led pays the story's copper once, with the goal event; others pay nothing;
# - a ghost at rest for a player is left out of the rows sent to them; the placed spots are saved and read back; Edda's line says which way.
#   godot --headless --path . --script res://src/worldgen/tools/test_ruin_ghosts.gd

const RuinsScript := preload("res://src/stream/server_ruins.gd")
const NpcsScript := preload("res://src/stream/server_npcs.gd")
const DialogueScript := preload("res://src/stream/server_dialogue.gd")
const STORE := "user://test_ruin_ghosts"

var failures: int = 0
var clock: Array = [12.0 * 3600.0]
var said: Array = []
var paid: Array = []
var events: Array = []
var laid: Array = []
var rosters: Array = [0]
var player: Array = [Vector3.ZERO]


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(STORE)

	if FileAccess.file_exists(STORE + "/ruins.json"):
		DirAccess.remove_absolute(STORE + "/ruins.json")

	_seeded()
	_pieces()
	_ground()
	_ghost_life()
	print("ruin ghosts: %d failures" % failures)
	quit(1 if failures > 0 else 0)


func _ruins(flat: bool = true) -> RefCounted:
	var r: RefCounted = RuinsScript.new()
	r.setup("")
	r.world_seed = 1234
	r.town = Vector2(0.0, 0.0)
	r.game_seconds = func(): return clock[0]
	r.ground_height = func(x, _z): return 10.0 if flat else x * 0.5
	r.in_water = func(_x, _z): return false
	return r


func _first_cell(r: RefCounted) -> Vector2i:
	for cx in range(1, 40):
		var cell: Vector2i = Vector2i(cx, 3)

		if r.candidate(cell).x != INF:
			return cell

	return Vector2i(-999, -999)


func _seeded() -> void:
	var r: RefCounted = _ruins()
	var found: int = 0

	for cx in range(-20, 20):
		for cz in range(-20, 20):
			var at: Vector2 = r.candidate(Vector2i(cx, cz))
			check(at == r.candidate(Vector2i(cx, cz)), "a candidate is the same twice")

			if at.x != INF:
				found += 1
				var size: float = float(r.cfg["cell_m"])
				check(at.x >= cx * size and at.x < (cx + 1) * size and at.y >= cz * size and at.y < (cz + 1) * size, "a candidate lies in its cell")
				check(at.distance_to(r.town) >= float(r.cfg["start_clear_m"]), "no ruin in the start area")

	var share: float = float(found) / 1600.0
	check(share > 0.2 and share < 0.45, "about a third of the cells have a ruin (%.2f)" % share)


func _pieces() -> void:
	var r: RefCounted = _ruins()
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))
	var structures: Dictionary = parsed["structures"]
	var cell: Vector2i = _first_cell(r)
	var a: Array = r.pieces_of(cell, Vector2(100.0, 100.0), 30.0)
	var b: Array = r.pieces_of(cell, Vector2(100.0, 100.0), 30.0)
	check(str(a) == str(b), "the pieces are the same twice")
	check(a.any(func(p): return p[0] == "stone_arched_doorway"), "every ruin has its doorway")
	check(a.size() >= 5, "a ruin has some walls standing (%d pieces)" % a.size())

	for p in a:
		check(structures.has(str(p[0])) and str(structures[str(p[0])].get("material", "")) == "stone", "%s is a stone structure" % str(p[0]))
		check((p[1] as Vector2).distance_to(Vector2(100.0, 100.0)) < 6.0, "a piece stands round the middle")


func _ground() -> void:
	var r: RefCounted = _ruins()
	var cell: Vector2i = _first_cell(r)
	check(r.refusal(cell, Vector2(100.0, 100.0), 0.0) == "", "flat dry ground fits")
	var steep: RefCounted = _ruins(false)
	check(steep.refusal(cell, Vector2(100.0, 100.0), 0.0) == "steep", "steep ground does not")
	r.in_water = func(x, _z): return x > 103.0
	check(r.refusal(cell, Vector2(100.0, 100.0), 0.0) == "water", "a corner in water does not")
	r.in_water = func(_x, _z): return false
	var wall: Array = r.pieces_of(cell, Vector2(100.0, 100.0), 0.0).filter(func(p): return p[0] != "stone_pillar")[0]
	r.trees_at = func(_at, _reach): return [[wall[1], 0.3]]
	check(r.refusal(cell, Vector2(100.0, 100.0), 0.0) == "trunk", "a trunk through a wall does not")
	r.trees_at = func(_at, _reach): return null
	check(r.refusal(cell, Vector2(100.0, 100.0), 0.0) == "unloaded", "unmade flora waits")
	r.trees_at = Callable()
	r.ground_ready = func(_x, _z): return false
	check(r.refusal(cell, Vector2(100.0, 100.0), 0.0) == "unloaded", "unread ground waits")


func _ghost_life() -> void:
	var r: RefCounted = _ruins()
	var npcs: RefCounted = NpcsScript.new()
	var dialogue: RefCounted = DialogueScript.new()
	dialogue.setup("")
	r.npcs = npcs
	r.dialogue = dialogue
	r.lay_ruin = func(key, rows):
		laid.append([key, rows.size()])
		return [1, 2, 3]
	r.roster_changed = func(): rosters[0] += 1
	r.tell = func(_peer, text): said.append(text)
	r.key_of = func(_peer): return "dana"
	r.player_at = func(_peer): return player[0]
	r.pay = func(_peer, copper): paid.append(copper)
	r.goal_event = func(_peer, name): events.append(name)
	var cell: Vector2i = _first_cell(r)
	var spot: Vector2 = r.candidate(cell)
	var id: String = RuinsScript.ghost_id(cell)

	player[0] = Vector3(spot.x + 1000.0, 10.0, spot.y)
	r.tick(1.0, [player[0]])
	check(not laid.any(func(l): return str(l[0]) == RuinsScript.ruin_key(cell)), "nothing is laid with no player near")

	player[0] = Vector3(spot.x + 100.0, 10.0, spot.y)
	r.tick(1.0, [player[0]])
	check(r.placed.has(cell) and laid.any(func(l): return str(l[0]) == RuinsScript.ruin_key(cell)), "a player near lays the ruin")
	check(npcs.npcs.has(id) and npcs.npcs[id].has("ghost") and rosters[0] >= 1, "its ghost joins the NPCs and the roster goes out")
	check(bool(npcs.npcs[id]["hidden"]), "by day the ghost is not there")

	clock[0] = 23.0 * 3600.0
	r.tick(1.0, [player[0]])
	check(not bool(npcs.npcs[id]["hidden"]), "at night it stands in its ruin")
	npcs.npcs[id]["placed"] = true
	npcs.npcs[id]["dormant"] = false
	npcs.npcs[id]["pos"] = Vector3(spot.x, 10.0, spot.y)
	check(npcs.rows_near(player[0]).size() == 1, "it is sent to a player near")

	var ctx: Dictionary = {"flags": dialogue.flags_of("dana", id)}
	var line: Dictionary = dialogue.static_provider.open(id, ctx)
	check(str(line.get("text", "")) == str(r.story_of(cell)["who"]), "its talk opens on who it was")

	check(str(dialogue.static_provider.trees[id]["nodes"]["who"]["effects"]).contains("ghost_met"), "hearing who it was is the goal's event")
	r.met(7)
	check(events.has("ghost_met"), "meeting it counts for the goal")

	player[0] = Vector3(spot.x + 2.0, 10.0, spot.y)
	r.lead(7, id)
	check(dialogue.flags_of("dana", id).has("led"), "Show me marks the player led")
	var cache: Vector2 = Vector2(float(r.placed[cell]["cx"]), float(r.placed[cell]["cz"]))
	var start: float = cache.distance_to(Vector2(spot.x, spot.y))
	check(start >= 19.0 and start <= 51.0, "its thing is buried 20 to 50 m off (%.1f)" % start)

	player[0] = Vector3(spot.x - 200.0, 10.0, spot.y)
	r.tick(0.5, [player[0]])
	check(Vector2(npcs.npcs[id]["pos"].x, npcs.npcs[id]["pos"].z).distance_to(Vector2(spot.x, spot.y)) < 0.01, "it waits for a player who falls behind")

	var pointed: int = 0
	var aimed: bool = true

	for n in 200:
		var g: Vector3 = npcs.npcs[id]["pos"]
		player[0] = g + Vector3(1.0, 0.0, 0.0)
		r.tick(0.5, [player[0]])

		if int(npcs.npcs[id]["state"]) == npcs.POINT:
			pointed += 1
			var at: Vector2 = Vector2(npcs.npcs[id]["pos"].x, npcs.npcs[id]["pos"].z)
			aimed = aimed and absf(angle_difference(float(npcs.npcs[id]["heading"]), (cache - at).angle())) < 0.05

		if bool(npcs.npcs[id]["hidden"]):
			break

	check(pointed >= 10 and aimed, "near its cache it stops and points at it for a few seconds (%d ticks of 0.5 s)" % pointed)
	check(bool(npcs.npcs[id]["hidden"]) and said.any(func(t): return str(t).contains("Dig there")), "then it fades and tells the player to dig")
	var left_at: float = Vector2(npcs.npcs[id]["pos"].x, npcs.npcs[id]["pos"].z).distance_to(cache)
	check(left_at > 2.5 and left_at < 3.2, "it pointed from about 3 m off its thing (%.2f m)" % left_at)
	check(str(npcs.roster().filter(func(row): return row[0] == id)[0][3]) == "ghost:%d" % r.story_index(cell), "its roster outfit names its story, so it is drawn as that story's ghost")
	ctx = {"flags": dialogue.flags_of("dana", id)}
	check(str(dialogue.static_provider.open(id, ctx).get("node", "")) == "waiting", "led, it says where to dig")

	var maps: Array = []
	r.treasure_map = func(peer: int, pot: Vector3) -> void: maps.append([peer, pot])
	r.dug(7, Vector3(cache.x + 10.0, 9.0, cache.y))
	check(paid.is_empty(), "a dig away from the spot finds nothing")
	r.dug(7, Vector3(cache.x + 1.0, 9.0, cache.y))
	check(paid.size() == 1 and int(paid[0]) == int(r.story_of(cell)["copper"]) and events.has("ghost_dug"), "a dig on the spot pays the story's copper and counts")
	check(maps.size() == 1 and int(maps[0][0]) == 7 and Vector2(maps[0][1].x, maps[0][1].z).distance_to(cache) < 0.01, "the pot may hold a treasure map, made at the pot (G11)")
	r.dug(7, Vector3(cache.x, 9.0, cache.y))
	check(paid.size() == 1 and maps.size() == 1, "it pays once")
	r.key_of = func(_peer): return "other"
	r.dug(8, Vector3(cache.x, 9.0, cache.y))
	check(paid.size() == 1, "a player it never led finds nothing")
	r.key_of = func(_peer): return "dana"

	ctx = {"flags": dialogue.flags_of("dana", id)}
	line = dialogue.static_provider.open(id, ctx)
	check(str(line.get("node", "")) == "thanks", "found, it thanks the player")
	dialogue.set_flag("dana", id, "rest")
	check(r.rested("dana").has(id) and not r.rested("other").has(id), "at rest for that player only")
	npcs.npcs[id]["hidden"] = false
	check(npcs.rows_near(player[0], r.rested("dana")).is_empty() and npcs.rows_near(player[0], r.rested("other")).size() == 1, "a ghost at rest is not sent to that player")

	clock[0] = 9.0 * 3600.0
	r._gone.clear()
	r.tick(1.0, [player[0]])
	check(bool(npcs.npcs[id]["hidden"]), "at dawn it is gone")

	var line_edda: String = r.where_line(Vector3(spot.x + 300.0, 0.0, spot.y))
	var nearest_west: bool = true

	for cx in range(cell.x - 5, cell.x + 6):   # another ruin nearer that point would be named instead
		for cz in range(cell.y - 5, cell.y + 6):
			var other: Vector2 = r.candidate(Vector2i(cx, cz))

			if Vector2i(cx, cz) != cell and other.x != INF and other.distance_to(Vector2(spot.x + 300.0, spot.y)) < 300.0:
				nearest_west = false

	check(line_edda.contains("km") and (line_edda.contains("west") or not nearest_west), "Edda says which way and how far (%s)" % line_edda)

	var saved: RefCounted = RuinsScript.new()
	saved.setup("")
	saved._path = STORE + "/ruins.json"
	saved.placed = r.placed.duplicate(true)
	saved.save()
	var back: RefCounted = RuinsScript.new()
	back.setup(STORE)
	check(back.placed.has(cell) and is_equal_approx(float(back.placed[cell]["x"]), float(r.placed[cell]["x"])), "the placed spots are saved and read back")
