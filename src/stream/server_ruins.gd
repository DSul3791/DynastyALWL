extends RefCounted

# Ghosts in ruins (Dave 30 Nov 2026: "watching for ghosts or exploring ruins only at night to meet the ghostly inhabitants"; docs/design/RUIN_GHOSTS.md,
# numbers in data/npcs/ruins.json). Ruins are seeded spots, laid from existing stone pieces when a player comes near (never saved: the spot is).
# Each ruin has one ghost, an NPC (server_npcs.gd add_ghost) seen only at night. Talked to, it tells who it was and leads the player to where
# something of its own is buried; dug up with a shovel there, the copper is the player's; told the next time, the ghost is at rest for that player.
# Its talk is a dialogue tree made here from the template and its story (one of ruins.json stories, by the seed); its per-player steps are dialogue
# flags (npc_flags.json): led, found, rest. Ghosts never fight, hurt or block anyone.

const ItemsScript := preload("res://src/stream/server_items.gd")   # _write_file: whole-file writes
const SAVE_VERSION := 1
const NONE := "none"   # a cell whose ruin found no spot that fits (saved, never tried again)
# The walls of the ruin round its middle, local [x, z, yaw]: an 8 x 6 m stone house, long sides along x. The doorway stays; the rest are seeded.
const FRONT_DOOR := Vector2(-1.0, 3.0)
const SIDES := [[-3.0, 3.0, 0.0], [1.0, 3.0, 0.0], [3.0, 3.0, 0.0], [-3.0, -3.0, 0.0], [-1.0, -3.0, 0.0], [1.0, -3.0, 0.0], [3.0, -3.0, 0.0],
	[-4.0, -2.0, 90.0], [-4.0, 0.0, 90.0], [-4.0, 2.0, 90.0], [4.0, -2.0, 90.0], [4.0, 0.0, 90.0], [4.0, 2.0, 90.0]]
const CORNERS := [Vector2(-4.0, -3.0), Vector2(4.0, -3.0), Vector2(-4.0, 3.0), Vector2(4.0, 3.0)]
const PICKS := ["stone_wall", "stone_wall", "stone_window", "stone_fence", "stone_fence", ""]   # a gap: that stretch has fallen
const HALF := Vector2(4.5, 3.5)       # the ground read round the middle (the walls' outer edge)
const TRUNK_CLEAR_M := 0.6            # a wall piece's middle at least this far past a trunk's edge

var cfg: Dictionary = {}
var world_seed: int = 0
var town: Vector2 = Vector2(INF, INF)
var game_seconds: Callable     # () -> game clock seconds
var ground_height: Callable    # (x, z) -> metres, or NAN
var ground_ready: Callable     # (x, z) -> bool: readable now without a tile read stalling the server (unset: always)
var in_water: Callable         # (x, z) -> bool
var building_near: Callable    # (Vector3, r) -> bool
var cave_mouths_at: Callable   # (x, z) -> Array of Vector2 mouths on that tile, or null while not loaded
var tribe_camps: Callable      # () -> Array of Vector2
var trees_at: Callable         # (Vector2, r) -> Array of [Vector2 foot, trunk radius], or null while the flora there is not made
var lay_ruin: Callable         # (key, Array of [kind, Vector3, yaw degrees]) -> Array of world ids (server_items lay_ruin)
var npcs = null                # ServerNpcs: the ghosts are NPCs
var dialogue = null            # ServerDialogue: the ghosts' talk trees and per-player flags
var roster_changed: Callable   # () -> void: a ghost was added, the roster goes to every player again
var tell: Callable             # (peer, text) -> a notice to one player
var key_of: Callable           # (peer) -> character key
var player_at: Callable        # (peer) -> Vector3, or null when not in the game
var pay: Callable              # (peer, copper) -> the dug-up copper goes in the purse
var treasure_map: Callable     # (peer, Vector3 pot) -> the pot may also hold an old treasure map (server_map.make_treasure, TODO.md G11); unset: never
var goal_event: Callable       # (peer, name) -> the goals' event counter

var placed: Dictionary = {}    # Vector2i cell -> {"x", "z", "yaw", "cx", "cz"} (its cache spot) or {NONE: true}: saved
var _laid: Dictionary = {}     # cell -> world ids laid this run
var _ghost_of: Dictionary = {} # ghost npc id -> cell
var _leads: Dictionary = {}    # ghost npc id -> {"peer": int}: a ghost leading a player to its cache
var _gone: Dictionary = {}     # ghost npc id -> msec until it stands in its ruin again (faded where it led)
var _next_try: Dictionary = {} # cell -> the next slide spot to try this run
var _acc: float = 0.0
var _path: String = ""
var _dirty: bool = false


func setup(store_dir: String) -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/ruins.json"))
	cfg = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	_path = store_dir.path_join("ruins.json") if store_dir != "" else ""
	load_file()


func _hour() -> float:
	return fmod((float(game_seconds.call()) if game_seconds.is_valid() else 43200.0) / 3600.0, 24.0)


func is_night(hour: float = NAN) -> bool:
	var h: float = _hour() if is_nan(hour) else hour
	return h >= float(cfg.get("night_from_hour", 20.5)) or h < float(cfg.get("night_to_hour", 5.0))


# The seeded spot of the ruin in a cell, Vector2(INF, INF) for a cell with none or in the start area.
func candidate(cell: Vector2i) -> Vector2:
	var h: int = absi(hash([cell.x, cell.y, world_seed, "ruin"]))

	if h % 100 >= int(float(cfg.get("share", 0.35)) * 100.0):
		return Vector2(INF, INF)

	var size: float = float(cfg.get("cell_m", 1500.0))
	var at: Vector2 = Vector2((float(cell.x) + float(floori(float(h) / 100.0) % 1000) / 1000.0) * size, (float(cell.y) + float(floori(float(h) / 100000.0) % 1000) / 1000.0) * size)

	if town.x != INF and at.distance_to(town) < float(cfg.get("start_clear_m", 800.0)):
		return Vector2(INF, INF)

	for camp in (tribe_camps.call() if tribe_camps.is_valid() else []):
		if at.distance_to(camp) < float(cfg.get("tribe_clear_m", 400.0)):
			return Vector2(INF, INF)

	return at


func _cell_of(at: Vector2) -> Vector2i:
	var size: float = float(cfg.get("cell_m", 1500.0))
	return Vector2i(floori(at.x / size), floori(at.y / size))


func _seed_of(cell: Vector2i, what: String) -> int:
	return absi(hash([cell.x, cell.y, world_seed, what]))


# The ruin's pieces at `spot` turned `yaw` degrees: [kind, Vector2 world middle, yaw degrees], the seed choosing which stretches stand.
func pieces_of(cell: Vector2i, spot: Vector2, yaw: float) -> Array:
	var out: Array = []
	var turn: float = -deg_to_rad(yaw)   # as PlacementRules.steep turns a footprint
	out.append(["stone_arched_doorway", spot + FRONT_DOOR.rotated(turn), yaw])
	for k in SIDES.size():
		var kind: String = PICKS[_seed_of(cell, "wall%d" % k) % PICKS.size()]   # each stretch its own seed (hash() is 32 bits)

		if kind != "":
			out.append([kind, spot + Vector2(float(SIDES[k][0]), float(SIDES[k][1])).rotated(turn), fposmod(yaw + float(SIDES[k][2]), 360.0)])

	for k in CORNERS.size():
		if (_seed_of(cell, "pillars") >> k) & 1 == 0:
			out.append(["stone_pillar", spot + (CORNERS[k] as Vector2).rotated(turn), yaw])

	return out


# Why a ruin cannot stand at `spot` turned `yaw` ("" when it can): unloaded ground, water, steep, a cave mouth, a building, a trunk in a wall.
func refusal(cell: Vector2i, spot: Vector2, yaw: float) -> String:
	var corners: Array = [Vector2.ZERO, HALF, Vector2(-HALF.x, HALF.y), Vector2(HALF.x, -HALF.y), -HALF]

	if ground_ready.is_valid():
		for c in corners:
			var turned: Vector2 = spot + (c as Vector2).rotated(-deg_to_rad(yaw))

			if not bool(ground_ready.call(turned.x, turned.y)):
				return "unloaded"

	var low: float = INF
	var high: float = -INF

	for c in corners:
		var at: Vector2 = spot + (c as Vector2).rotated(-deg_to_rad(yaw))
		var h: float = float(ground_height.call(at.x, at.y)) if ground_height.is_valid() else 0.0

		if is_nan(h) or (in_water.is_valid() and bool(in_water.call(at.x, at.y))):
			return "water"

		low = minf(low, h)
		high = maxf(high, h)

	if high - low > float(cfg.get("rise_max_m", 1.2)):
		return "steep"

	var mouth_clear: float = float(cfg.get("cave_clear_m", 60.0))

	if cave_mouths_at.is_valid():
		var mouths: Variant = cave_mouths_at.call(spot.x, spot.y)

		if mouths == null:
			return "unloaded"

		for mouth in mouths:
			if spot.distance_to(mouth) < mouth_clear:
				return "cave near"

	if building_near.is_valid() and bool(building_near.call(Vector3(spot.x, low, spot.y), float(cfg.get("building_clear_m", 60.0)))):
		return "buildings near"

	if trees_at.is_valid():
		var trees: Variant = trees_at.call(spot, HALF.length() + 2.0)

		if trees == null:
			return "unloaded"

		for piece in pieces_of(cell, spot, yaw):
			for t in trees:
				if (piece[1] as Vector2).distance_to(t[0]) < float(t[1]) + (1.0 if str(piece[0]) != "stone_pillar" else 0.25) + TRUNK_CLEAR_M:
					return "trunk"   # a tree may grow inside the ruin, never through a wall

	return ""


# The buried thing's spot: cache_m from the middle at a seeded bearing, the first of 8 bearings on dry ground (else the first bearing).
func cache_of(cell: Vector2i, spot: Vector2) -> Vector2:
	var reach: Array = cfg.get("cache_m", [20.0, 50.0])
	var h: int = _seed_of(cell, "cache")
	var r: float = lerpf(float(reach[0]), float(reach[1]), float(h % 1000) / 1000.0)

	for k in 8:
		var at: Vector2 = spot + Vector2.from_angle(float((h >> 10) % 360) * PI / 180.0 + PI / 4.0 * float(k)) * r

		if ground_ready.is_valid() and not bool(ground_ready.call(at.x, at.y)):
			return at   # never read a tile from disk here: unread ground is taken as it is

		if not (in_water.is_valid() and bool(in_water.call(at.x, at.y))) and not is_nan(float(ground_height.call(at.x, at.y)) if ground_height.is_valid() else 0.0):
			return at

	return spot + Vector2(r, 0.0)


# Once a second (and every frame while a ghost leads): ruins near players are laid, ghosts show by night only, leading ghosts glide.
func tick(delta: float, players: Array) -> void:
	_step_leads(delta)
	_acc += delta

	if _acc < 1.0:
		return

	_acc = 0.0
	_lay_near(players)
	var night: bool = is_night()
	var now: int = Time.get_ticks_msec()

	for id in _ghost_of:
		if not npcs.npcs.has(id):
			continue

		var npc: Dictionary = npcs.npcs[id]

		if _gone.has(id) and now >= int(_gone[id]):
			_gone.erase(id)
			npc["placed"] = false   # back in its ruin (_activate places it at home)
			npc["dormant"] = true

		var shown: bool = night and not _gone.has(id)

		if not shown and _leads.has(id):
			_leads.erase(id)
			npc["placed"] = false
			npc["dormant"] = true
			npc["state"] = npcs.STAND   # not still pointing when it shows again at dusk

		npc["hidden"] = not shown

	if _dirty:
		save()


func _lay_near(players: Array) -> void:
	var reach: float = float(cfg.get("lay_m", 400.0))
	var budget: int = int(cfg.get("tries_per_s", 8))

	for p in players:
		var here: Vector2 = Vector2((p as Vector3).x, (p as Vector3).z)
		var mid: Vector2i = _cell_of(here)

		for cx in range(mid.x - 1, mid.x + 2):
			for cz in range(mid.y - 1, mid.y + 2):
				var cell: Vector2i = Vector2i(cx, cz)

				if _laid.has(cell) or bool(placed.get(cell, {}).get(NONE, false)):
					continue

				var spot: Vector2 = candidate(cell)

				if spot.x == INF or spot.distance_to(here) > reach:
					continue

				if placed.has(cell):
					_lay(cell)
					continue

				budget = _try_spots(cell, spot, budget)

				if budget <= 0:
					return


# Slide spots round the candidate (rings of slide_m, 8 each), each at 4 turns, until one fits; budget spots a second.
func _try_spots(cell: Vector2i, spot: Vector2, budget: int) -> int:
	var spots: Array = [spot]

	for ring in cfg.get("slide_m", [30.0, 60.0, 90.0]):
		for k in 8:
			spots.append(spot + Vector2.from_angle(PI / 4.0 * float(k)) * float(ring))

	var turn0: float = float(_seed_of(cell, "turn") % 360)
	var n: int = int(_next_try.get(cell, 0))

	while n < spots.size() and budget > 0:
		budget -= 1
		var unloaded: bool = false

		for t in 4:
			var yaw: float = fposmod(turn0 + 90.0 * float(t), 360.0)
			var why: String = refusal(cell, spots[n], yaw)

			if why == "":
				var at: Vector2 = spots[n]
				var cache: Vector2 = cache_of(cell, at)
				placed[cell] = {"x": at.x, "z": at.y, "yaw": yaw, "cx": cache.x, "cz": cache.y}
				_dirty = true
				_next_try.erase(cell)
				_lay(cell)
				return budget

			if why == "unloaded":
				unloaded = true
				break

		if unloaded:
			_next_try[cell] = n
			return budget   # tried again next second, when more of the ground is read

		n += 1

	_next_try[cell] = n

	if n >= spots.size():
		placed[cell] = {NONE: true}   # nowhere round it fits: no ruin in this cell
		_dirty = true
		_next_try.erase(cell)

	return budget


func _lay(cell: Vector2i) -> void:
	var row: Dictionary = placed[cell]
	var spot: Vector2 = Vector2(float(row["x"]), float(row["z"]))
	var rows: Array = []

	if ground_ready.is_valid() and not bool(ground_ready.call(spot.x, spot.y)):
		return   # a saved ruin waits for its ground to be read (tried again next second)

	for piece in pieces_of(cell, spot, float(row["yaw"])):
		var at: Vector2 = piece[1]
		var h: float = float(ground_height.call(at.x, at.y)) if ground_height.is_valid() else 0.0
		rows.append([piece[0], Vector3(at.x, (0.0 if is_nan(h) else h) - 0.15, at.y), piece[2]])   # set a little into the ground, as old walls sink

	_laid[cell] = lay_ruin.call(ruin_key(cell), rows) if lay_ruin.is_valid() else []
	_add_ghost(cell, spot)


static func ruin_key(cell: Vector2i) -> String:
	return "%d,%d" % [cell.x, cell.y]


static func ghost_id(cell: Vector2i) -> String:
	return "ghost_%d_%d" % [cell.x, cell.y]


func story_of(cell: Vector2i) -> Dictionary:
	var stories: Array = cfg.get("stories", [])
	return stories[story_index(cell)] if not stories.is_empty() else {}


# Which story (ruins.json "stories") a ruin's ghost tells; the client draws the ghost by the same row's body, height and width (outfit "ghost:<n>").
func story_index(cell: Vector2i) -> int:
	return _seed_of(cell, "story") % maxi((cfg.get("stories", []) as Array).size(), 1)


func _add_ghost(cell: Vector2i, spot: Vector2) -> void:
	var id: String = ghost_id(cell)
	_ghost_of[id] = cell

	if npcs == null or npcs.npcs.has(id):
		return

	npcs.add_ghost(id, str(cfg.get("ghost_name", "Pale figure")), Vector3(spot.x, 0.0, spot.y), story_index(cell))
	npcs.npcs[id]["hidden"] = not is_night()

	if dialogue != null:
		dialogue.add_tree(id, tree_of(story_of(cell)))

	if roster_changed.is_valid():
		roster_changed.call()


# The ghost's talk (static_provider format): the story, then follow me; after leading, where to dig; after the find, its thanks and rest.
static func tree_of(story: Dictionary) -> Dictionary:
	var bye: Array = [{"text": "Goodbye.", "goto": "bye"}]
	return {"npc": "ghost", "voice": "ghost", "roots": [{"if": {"flag": "found"}, "node": "thanks"}, {"if": {"flag": "led"}, "node": "waiting"}, {"node": "who"}],
		"nodes": {
			"who": {"text": str(story.get("who", "")), "effects": [{"ghost_met": true}], "choices": [{"text": "What keeps you here?", "goto": "want"}] + bye},
			"want": {"text": str(story.get("want", "")) + " Follow me and I will show you where.", "choices": [{"text": "Show me.", "goto": "lead"}, {"text": "Not tonight.", "goto": "bye"}]},
			"lead": {"text": "Come. Keep close.", "effects": [{"ghost_lead": true}], "end": true},
			"waiting": {"text": "It lies where I pointed. Dig there with a shovel.", "choices": [{"text": "Show me again.", "goto": "lead"}] + bye},
			"thanks": {"text": str(story.get("thanks", "")), "effects": [{"set_flag": "rest"}], "end": true},
			"bye": {"text": "...", "end": true}}}


# The talk's "Show me": the ghost glides to its cache with this player (dialogue effect ghost_lead).
func lead(peer: int, id: String) -> void:
	if not _ghost_of.has(id) or not npcs.npcs.has(id) or bool(npcs.npcs[id].get("hidden", false)):
		return

	if _leads.has(id) and int(_leads[id]["peer"]) != peer and player_at.is_valid() and player_at.call(int(_leads[id]["peer"])) != null:
		if tell.is_valid():
			tell.call(peer, "The pale figure is leading someone else. Ask it again when it comes back.")

		return

	_leads[id] = {"peer": peer}

	if dialogue != null and key_of.is_valid():
		dialogue.set_flag(str(key_of.call(peer)), id, "led")


func met(peer: int) -> void:
	if goal_event.is_valid():
		goal_event.call(peer, "ghost_met")


func _step_leads(delta: float) -> void:
	for id in _leads.keys():
		var npc: Dictionary = npcs.npcs.get(id, {})
		var row: Dictionary = placed.get(_ghost_of.get(id, Vector2i.ZERO), {})
		var peer: int = int(_leads[id]["peer"])
		var by: Variant = player_at.call(peer) if player_at.is_valid() else null

		if npc.is_empty() or row.is_empty() or by == null:
			_leads.erase(id)

			if not npc.is_empty():   # its player left: back in its ruin, not stranded on the way
				npc["placed"] = false
				npc["dormant"] = true
				npc["state"] = npcs.STAND

			continue

		var to: Vector2 = Vector2(float(row["cx"]), float(row["cz"]))
		var at: Vector2 = Vector2(npc["pos"].x, npc["pos"].z)
		var them: Vector2 = Vector2((by as Vector3).x, (by as Vector3).z)

		# Near its cache it stops, turns and points at the ground over it for point_s (Dave 6 Dec 2026: "its always spooky but effective when a
		# ghost just points at something it wants you to investigate"; the client raises its arm, ghost_point.gd), then fades where it stood.
		if at.distance_to(to) <= float(cfg.get("point_m", 3.0)) + 0.05:
			npc["state"] = npcs.POINT
			npc["heading"] = (to - at).angle()
			_leads[id]["point_s"] = float(_leads[id].get("point_s", 0.0)) + delta

			if float(_leads[id]["point_s"]) < float(cfg.get("point_s", 6.0)):
				continue

			_leads.erase(id)
			_gone[id] = Time.get_ticks_msec() + int(float(cfg.get("gone_s", 60.0)) * 1000.0)
			npc["hidden"] = true   # it fades where it stood (the client fades a ghost out)
			npc["state"] = npcs.STAND

			if tell.is_valid():
				tell.call(peer, "The pale figure points at the ground and fades. Dig there with a shovel.")

			continue

		if at.distance_to(them) > float(cfg.get("wait_m", 15.0)):
			npc["state"] = npcs.STAND   # waits for the player, facing them
			npc["heading"] = (them - at).angle()
			continue

		var step: Vector2 = at.move_toward(to, minf(float(cfg.get("glide_mps", 1.0)) * delta, at.distance_to(to) - float(cfg.get("point_m", 3.0))))
		var h: float = float(ground_height.call(step.x, step.y)) if ground_height.is_valid() and (not ground_ready.is_valid() or bool(ground_ready.call(step.x, step.y))) else npc["pos"].y
		npc["pos"] = Vector3(step.x, npc["pos"].y if is_nan(h) else h, step.y)
		npc["heading"] = (to - at).angle()
		npc["state"] = npcs.WALK


# A dig at `at` (server_items _dig, after the ground changed): within find_m of a cache this player was led to and has not dug up, the copper.
func dug(peer: int, at: Vector3) -> void:
	if dialogue == null or not key_of.is_valid():
		return

	var key: String = str(key_of.call(peer))

	for id in _ghost_of:
		var cell: Vector2i = _ghost_of[id]
		var row: Dictionary = placed.get(cell, {})

		if row.is_empty() or Vector2(at.x, at.z).distance_to(Vector2(float(row["cx"]), float(row["cz"]))) > float(cfg.get("find_m", 2.5)):
			continue

		var flags: Dictionary = dialogue.flags_of(key, id)

		if not flags.has("led") or flags.has("found"):
			continue

		var story: Dictionary = story_of(cell)
		dialogue.set_flag(key, id, "found")

		if pay.is_valid():
			pay.call(peer, int(story.get("copper", 20)))

		if tell.is_valid():
			tell.call(peer, "You dig up %s: %d copper. Tell the pale figure you found it." % [str(story.get("thing", "a buried pot")), int(story.get("copper", 20))])

		if goal_event.is_valid():
			goal_event.call(peer, "ghost_dug")

		if treasure_map.is_valid():
			treasure_map.call(peer, Vector3(float(row["cx"]), at.y, float(row["cz"])))

		return


# The ghosts at rest for a character (the rows sent to them leave these out).
func rested(key: String) -> Dictionary:
	var out: Dictionary = {}

	if dialogue == null:
		return out

	var mine: Dictionary = dialogue._flags.get(key, {})   # this player's own NPCs only, not every ghost laid

	for id in mine:
		if str(id).begins_with("ghost_") and (mine[id] as Dictionary).has("rest"):
			out[id] = true

	return out


# Edda's "Any old ruins about?": which way and how far the nearest ruin lies, laid or not (the seed knows them all).
func where_line(from: Vector3) -> String:
	var here: Vector2 = Vector2(from.x, from.z)
	var far: float = float(cfg.get("far_m", 6000.0))
	var size: float = float(cfg.get("cell_m", 1500.0))
	var best: Vector2 = Vector2(INF, INF)

	for cx in range(floori((here.x - far) / size), floori((here.x + far) / size) + 1):
		for cz in range(floori((here.y - far) / size), floori((here.y + far) / size) + 1):
			var cell: Vector2i = Vector2i(cx, cz)

			if bool(placed.get(cell, {}).get(NONE, false)):
				continue

			var spot: Vector2 = Vector2(float(placed[cell]["x"]), float(placed[cell]["z"])) if placed.has(cell) else candidate(cell)

			if spot.x != INF and spot.distance_to(here) <= far and spot.distance_to(here) < best.distance_to(here):
				best = spot

	if best.x == INF:
		return "I know of no ruins within a day's walk."

	return "An old ruin stands %s of here. Folk say someone walks there after dark, from dusk till dawn." % way_words(here, best)


# "about 1.5 km south" (as server_bandits.gd way_words: +x east, +z south).
static func way_words(here: Vector2, at: Vector2) -> String:
	var dir: Vector2 = here.direction_to(at)
	var compass: String = ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"][posmod(int(round(atan2(dir.y, dir.x) / (PI / 4.0))), 8)]
	var km: float = maxf(roundf(here.distance_to(at) / 500.0) * 0.5, 0.5)
	return "about %s km %s" % [str(int(km)) if km == floorf(km) else String.num(km), compass]


# The laid ruins for the map's landmarks: [middle Vector2] within radius of here.
func ruins_near(here: Vector2, radius: float) -> Array:
	var out: Array = []

	for cell in _laid:
		var row: Dictionary = placed.get(cell, {})

		if not row.is_empty() and Vector2(float(row["x"]), float(row["z"])).distance_to(here) <= radius:
			out.append(Vector2(float(row["x"]), float(row["z"])))

	return out


func save() -> void:
	_dirty = false

	if _path == "":
		return

	var rows: Dictionary = {}

	for cell in placed:
		rows[ruin_key(cell)] = placed[cell]

	ItemsScript._write_file(_path, JSON.stringify({"version": SAVE_VERSION, "placed": rows}), false)


func load_file() -> void:
	placed.clear()

	if _path != "":
		ItemsScript.restore_missing(_path)   # a hard stop between the .tmp and the move

	if _path == "" or not FileAccess.file_exists(_path):
		return

	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(_path))

	if typeof(parsed) != TYPE_DICTIONARY or int(parsed.get("version", 0)) != SAVE_VERSION:
		return

	for k in (parsed.get("placed", {}) as Dictionary):
		var parts: PackedStringArray = str(k).split(",")

		if parts.size() == 2 and typeof(parsed["placed"][k]) == TYPE_DICTIONARY:
			placed[Vector2i(int(parts[0]), int(parts[1]))] = parsed["placed"][k]
