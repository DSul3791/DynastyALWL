extends RefCounted

# The character-discovered charcoal Map (docs/design/PLAYER_CARTOGRAPHY_MAP_DESIGN.md, WP-MAP; numbers in data/map.json, all provisional).
# Server-owned and per character: a sparse record of the map cells a character has surveyed by walking near them, each with what was
# seen there (ground height, water, trees) and q, the character's Mapping skill when it was seen. Only a character's own surveyed cells
# ever leave the server, to that character's own connections; nothing about unvisited ground is sent, save the landmarks seen within
# marks_radius_m of a survey (R-MAP-AUTO: they may sit just past the surveyed cells, in a block on this map) and the game trails of the 256 m
# trail blocks the character was near (protocol 152), which it was already sent for its grass and which the Map draws only on surveyed cells. A skill gain alone changes no
# cell: a cell is redrawn at the new skill only when the character comes back to it (improve_min_levels). Mapping practice comes only
# from cells never seen before. Saved per character in <store>/maps/, apart from characters.json (server_items owns that file).
# Map Scrolls (make, share, sell, inherit) are not designed yet: blocks_of() and cell_rows() are the read side a scroll would use.

const Codec := preload("res://src/shared/map_codec.gd")
const TrailCodecScript := preload("res://src/shared/trail_codec.gd")
const CONFIG_PATH := "res://data/map.json"
const Net := preload("res://src/stream/terrain_net.gd")   # the map_pin_act kinds (protocol 173)

var cfg: Dictionary = {}
var key_of: Callable          # (peer) -> the character key ("" when not in the game)
var skill_of: Callable        # (peer) -> Mapping working level 1..100 (server_items.working_level(peer, "mapping"))
var practice: Callable        # (peer) -> practice once at the "survey" action (server_items.practice(peer, "survey"))
var goal_event: Callable      # (peer, name) -> the goals' event counter (server_items._goal_event, which pauses in Admin mode): "map_surveyed" once per survey that
                              # found ground never seen before, "map_redrawn" once per survey that redrew known ground at a higher skill; unset: no goal events
var observe: Callable         # (x, z) -> [ground height m, water (map_codec WATER_*)], or [] where the ground is not loaded yet
var trees_near: Callable      # (Vector3, radius) -> Array of tree root positions (Vector3); unset: no trees are drawn
var in_cave: Callable         # (Vector3) -> true inside a cave (nothing to survey there); unset: never
var now_msec: Callable        # () -> msec clock for the speed check; unset: Time.get_ticks_msec (tests set their own)
var landmarks_near: Callable  # (Vector3, radius) -> Array of [kind, x, z, label] rows of what a person would mark on a map there (terrain_server
                              # _map_landmarks: campfires, caves, springs, bog iron, fruit trees, goblin and bandit camps, ore rocks started and
                              # left, fallen stars; and "path" / "road" rows, the cells a path or a surveyed road crosses), or null while that
                              # ground is not loaded; unset: no landmarks (Dave 23 Nov 2026, the map "should show the important stuff")

var _records: Dictionary = {} # character key -> {"blocks": {Vector2i: {"cells": {idx: [q, h, water, trees]}, "ver": int}}, "tally": int, "dirty": bool}
var _peer_key: Dictionary = {}   # peer -> the key its record is under (kept so a record can be unloaded when its last peer leaves)
var _last_at: Dictionary = {}    # peer -> Vector3 of its last survey (or of where it was first seen or landed)
var _last_ms: Dictionary = {}    # peer -> msec when _last_at was set
var _caved: Dictionary = {}      # peer -> true while the character is inside a cave (the cave goal counts each going in once)
var _sent: Dictionary = {}       # peer -> {Vector2i: [version sent, msec sent]}
var _trail_ver: int = 0             # counts every change to any record's trails (a block's version, for what each peer was sent)
var _trails_sent: Dictionary = {}  # peer -> {Vector2i trail block: the version of its routes sent}
var _pin_acts: Dictionary = {}     # peer -> [msec the current second began, mark changes in it] (data/map.json pin_acts_per_s)
var _dir: String = ""
var _save_acc: float = 0.0
var surveys: int = 0             # surveys run (the benchmark and the tests read it)
var take_bark: Callable       # (peer) -> true when one Bark was taken from the pack to draw a Bark map on (server_items.take)
var give_bark_map: Callable   # (peer, inst) -> gives one Bark map with this instance data (server_items.give)
var bark_map_inst: Callable   # (peer, slot) -> the instance data of the Bark map in that pack slot, {} for anything else
var name_of: Callable         # (peer) -> the player's name, kept on a Bark map as who drew it
var tell: Callable            # (peer, text) -> one line to the player
var _pages_sent: Dictionary = {}  # peer -> {"<map id> <block>": true}: the page blocks sent on this connection (a drawn copy never changes)
var _walls_sent: Dictionary = {}  # peer -> {"<wall id> <block>": block ver, "<wall id>": wall ver}: the clan wall map parts sent (R-MAP-CLAN-WALL slice 2)
var _wall_ids = null              # walls.json, read once: {"<world item id>": true} for every frame with a wall map
# Treasure maps (TODO.md G11, slice 1): a ruin ghost's dug-up pot may hold an old Bark map with an X; the first holder to dig at the X finds copper.
var observe_ground: Callable  # (x, z) -> [ground height m, water] from the terrain tile alone, or [] while it is not loaded (no flora gate: no trees drawn)
var spot_ok: Callable         # (x, z) -> true where a chest can lie: loaded dry ground, no building, no cave mouth near; unset: always
var chance: Callable          # (peer, p) -> bool, the luck-nudged roll (server_items.roll_chance)
var amount: Callable          # (peer, lo, hi) -> int, the luck-nudged amount (server_items.roll_amount)
var pay: Callable             # (peer, copper) -> the chest's copper goes into the purse
var _rng := RandomNumberGenerator.new()   # luck-exempt: where a treasure lies (world layout no player's luck takes part in)
const DRAWN := "drawn:"       # the record key of a Bark map's drawn copy, "drawn:<16 hex>"; saved in maps/ like a character's map
const DRAWN_INDEX := "drawn_index.json"   # in maps/: drawn copy id -> unix time made (a copy's file name is a hash, so only this names them)
const DRAWN_KEEP_S := 7 * 86400   # a drawn copy no save names is deleted at a start only once this old (a crash before the next item save keeps it)
var _hex16: RegEx = null   # _unnamed_in: finds the 16-hex copy ids a saved file names

const KEPT_KINDS := ["fishing"]  # marks a survey never takes off: they come from what the character did there (note_catch), not from what is seen


func setup(store_dir: String) -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	cfg = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	_dir = store_dir.path_join("maps") if store_dir != "" else ""

	if _dir != "":
		DirAccess.make_dir_recursive_absolute(_dir)
		sweep_drawn(store_dir)


func _per() -> int:
	return int(cfg.get("block_cells", 32))


func _cell_m() -> float:
	return float(cfg.get("cell_m", 16.0))


func _cell_of(x: float, z: float) -> Vector2i:
	return Vector2i(int(floor(x / _cell_m())), int(floor(z / _cell_m())))


func _block_of(cell: Vector2i) -> Vector2i:
	var per: int = _per()
	return Vector2i(int(floor(float(cell.x) / float(per))), int(floor(float(cell.y) / float(per))))


func _index_of(cell: Vector2i, block: Vector2i) -> int:
	return (cell.x - block.x * _per()) + (cell.y - block.y * _per()) * _per()


# The character's record, read from its file the first time it is asked for.
func _record(key: String) -> Dictionary:
	if key == "":
		return {}

	if not _records.has(key):
		_records[key] = _load(key)

	return _records[key]


# Called with every reported position: a survey once the character has walked survey_step_m from its last one.
func note_position(peer: int, pos: Vector3) -> void:
	var key: String = str(key_of.call(peer)) if key_of.is_valid() else ""

	if key == "":
		return

	_peer_key[peer] = key

	var now: int = int(now_msec.call()) if now_msec.is_valid() else Time.get_ticks_msec()

	if not _last_at.has(peer):
		_last_at[peer] = pos   # the first position of a connection only sets the start: the client chose it, nobody walked there
		_last_ms[peer] = now
		return

	var step: float = float(cfg.get("survey_step_m", 8.0))
	var moved: float = Vector2(pos.x, pos.z).distance_to(Vector2(_last_at[peer].x, _last_at[peer].z))

	if moved < step:
		return

	var seconds: float = maxf(float(now - int(_last_ms.get(peer, now))) / 1000.0, 0.001)

	if moved > step * float(cfg.get("jump_steps", 4.0)) or moved / seconds > float(cfg.get("max_speed_mps", 30.0)):
		_last_at[peer] = pos   # a jump or a dash no one can walk (respawn, teleport, or a client claiming one): nothing surveyed until it walks on
		_last_ms[peer] = now
		return

	if in_cave.is_valid() and bool(in_cave.call(pos)):
		if goal_event.is_valid() and not _caved.has(peer):
			_caved[peer] = true
			goal_event.call(peer, "cave_entered")   # the goal "Walk into a cave or an old mine": once each time the character goes in

		return   # no view of the land from inside a cave; the next step outside surveys

	_caved.erase(peer)
	_last_at[peer] = pos
	_last_ms[peer] = now
	survey(peer, pos)


# Records every cell whose centre lies within survey_radius_m of `pos`: a new cell at today's skill, a known one again only when the
# skill is now at least improve_min_levels above the skill it was drawn with. Returns how many cells were new.
func survey(peer: int, pos: Vector3) -> int:
	var key: String = str(_peer_key.get(peer, ""))
	var rec: Dictionary = _record(key)

	if rec.is_empty():
		return 0

	surveys += 1
	var q: int = clampi(int(round(float(skill_of.call(peer)))) if skill_of.is_valid() else 1, 1, 100)
	var radius: float = float(cfg.get("survey_radius_m", 40.0))
	var size: float = _cell_m()
	var lo: Vector2i = _cell_of(pos.x - radius, pos.z - radius)
	var hi: Vector2i = _cell_of(pos.x + radius, pos.z + radius)
	var trees: Dictionary = {}   # cell -> trees counted in it

	if trees_near.is_valid():
		for root in trees_near.call(pos, radius + size):
			var c: Vector2i = _cell_of(float(root.x), float(root.z))
			trees[c] = int(trees.get(c, 0)) + 1

	var fresh: int = 0
	var redrawn: int = 0
	var improve: int = int(cfg.get("improve_min_levels", 3))

	for cz in range(lo.y, hi.y + 1):
		for cx in range(lo.x, hi.x + 1):
			var centre: Vector2 = Vector2((float(cx) + 0.5) * size, (float(cz) + 0.5) * size)

			if centre.distance_to(Vector2(pos.x, pos.z)) > radius:
				continue

			var cell: Vector2i = Vector2i(cx, cz)
			var block: Vector2i = _block_of(cell)
			var idx: int = _index_of(cell, block)
			var row: Dictionary = rec["blocks"].get(block, {})
			var had: Array = row.get("cells", {}).get(idx, [])

			var seen: Array = []

			if not had.is_empty() and q < int(had[0]) + improve:
				# Known ground at no better skill: its drawing stays, but a block from a map saved before protocol 166 has its water put right
				# once per cell (a river it called a lake, a marsh it called dry ground): water is not accuracy, so this is no redraw and earns
				# nothing. Each old cell is looked at once ever (the cells looked at are saved, "water_seen"); when all of a block's cells have
				# been, the block is "water_ok" and known ground there costs no look again (gate review 23 Nov 2026: looking at every known cell
				# on every step was 8 times the work).
				if row.get("water_ok", false) or row.get("water_seen", {}).has(idx):
					continue

				seen = observe.call(centre.x, centre.y) if observe.is_valid() else []

				if seen.size() < 2:
					continue   # not loaded: looked at on a later step

				if int(seen[1]) != int(had[2]):
					had[2] = int(seen[1])
					row["ver"] = int(row["ver"]) + 1

				if not row.has("water_seen"):
					row["water_seen"] = {}

				row["water_seen"][idx] = true

				if row["water_seen"].size() >= row["cells"].size():
					row["water_ok"] = true
					row.erase("water_seen")

				rec["dirty"] = true
				continue

			seen = observe.call(centre.x, centre.y) if observe.is_valid() else []

			if seen.size() < 2:
				continue   # that ground is not loaded yet: it is surveyed on a later step

			if row.is_empty():
				row = {"cells": {}, "ver": 0, "water_ok": true}   # a new block's water is this protocol's
				rec["blocks"][block] = row

			row["cells"][idx] = [q, float(seen[0]), int(seen[1]), _density(int(trees.get(cell, 0)))]
			row["ver"] = int(row["ver"]) + 1
			rec["dirty"] = true

			if had.is_empty():
				fresh += 1
			else:
				redrawn += 1

	look_round(peer, pos, float(cfg.get("marks_radius_m", 60.0)), radius)

	if fresh > 0:
		var per_practice: int = maxi(int(cfg.get("cells_per_practice", 20)), 1)
		rec["tally"] = mini(int(rec.get("tally", 0)) + fresh, per_practice * int(cfg.get("bank_practices", 2)))   # a long flight over new ground banks only so much

		if int(rec["tally"]) >= per_practice:
			rec["tally"] = int(rec["tally"]) - per_practice

			if practice.is_valid():
				practice.call(peer)

	if goal_event.is_valid():
		if fresh > 0:
			goal_event.call(peer, "map_surveyed")   # the goal "Map new ground" (activity:map_survey) counts surveys of new ground

		if redrawn > 0:
			goal_event.call(peer, "map_redrawn")   # the goal "Redraw an old map area" (activity:map_redraw)

	return fresh


# What the character sees round `pos` goes on its map: every mark (but KEPT_KINDS) within `reach` and every path cell whose centre is within
# `path_reach` is replaced by what is there now, so a campfire put out, a rock broken to its last stone or a path dug up leaves the map, and a
# new one comes on. Only blocks this character has surveyed in carry marks (a mark may sit in a cell not yet surveyed, R-MAP-AUTO). One mark stands for its kind and label within data/map.json
# merge_m (a bog iron field, a stand of apple trees): a mark already there is kept, not doubled. Nothing changes while the ground there is
# not loaded (landmarks_near gives null).
func look_round(peer: int, pos: Vector3, reach: float, path_reach: float = -1.0) -> void:
	var key: String = str(_peer_key.get(peer, ""))
	var rec: Dictionary = _record(key)

	if rec.is_empty() or not landmarks_near.is_valid():
		return

	var rows: Variant = landmarks_near.call(pos, maxf(reach, path_reach))

	if typeof(rows) != TYPE_ARRAY:
		return

	var merge: float = float(cfg.get("merge_m", 40.0))
	var here: Vector2 = Vector2(pos.x, pos.z)
	var seen: Array = []          # [kind, x, z, label] within reach
	var paths: Dictionary = {}    # cell -> 1 path, 2 road

	for row in rows:
		if typeof(row) != TYPE_ARRAY or row.size() < 4:
			continue

		var at: Vector2 = Vector2(float(row[1]), float(row[2]))
		var kind: String = str(row[0])

		if kind == "path" or kind == "road":
			if path_reach >= 0.0 and at.distance_to(here) <= path_reach + _cell_m():
				var cell: Vector2i = _cell_of(at.x, at.y)
				paths[cell] = maxi(int(paths.get(cell, 0)), 2 if kind == "road" else 1)
		elif at.distance_to(here) <= reach:
			seen.append([kind, at.x, at.y, str(row[3])])

	# Path cells: each surveyed cell whose centre is within path_reach.
	if path_reach >= 0.0:
		var lo: Vector2i = _cell_of(pos.x - path_reach, pos.z - path_reach)
		var hi: Vector2i = _cell_of(pos.x + path_reach, pos.z + path_reach)
		var size: float = _cell_m()

		for cz in range(lo.y, hi.y + 1):
			for cx in range(lo.x, hi.x + 1):
				var cell: Vector2i = Vector2i(cx, cz)

				if Vector2((float(cx) + 0.5) * size, (float(cz) + 0.5) * size).distance_to(here) > path_reach:
					continue

				var block: Vector2i = _block_of(cell)
				var row: Dictionary = rec["blocks"].get(block, {})
				var idx: int = _index_of(cell, block)

				if row.is_empty() or not row["cells"].has(idx):
					continue

				var now: int = int(paths.get(cell, 0))
				var had: int = int(row.get("paths", {}).get(idx, 0))

				if now == had:
					continue

				if not row.has("paths"):
					row["paths"] = {}

				if now == 0:
					row["paths"].erase(idx)
				else:
					row["paths"][idx] = now

				row["ver"] = int(row["ver"]) + 1
				rec["dirty"] = true

	# Marks: the ones within reach that nothing seen now stands for go; what is seen and not yet marked comes on, in any cell of a block on this map.
	var lo_b: Vector2i = _block_of(_cell_of(pos.x - reach - merge, pos.z - reach - merge))
	var hi_b: Vector2i = _block_of(_cell_of(pos.x + reach + merge, pos.z + reach + merge))
	var existing: Array = []   # [block, mark key, row]

	for bz in range(lo_b.y, hi_b.y + 1):
		for bx in range(lo_b.x, hi_b.x + 1):
			var block: Vector2i = Vector2i(bx, bz)

			var block_marks: Dictionary = rec["blocks"].get(block, {}).get("marks", {})

			for mkey in block_marks:
				var mark: Array = block_marks[mkey]

				if Vector2(float(mark[1]), float(mark[2])).distance_to(here) <= reach + merge:
					existing.append([block, mkey, mark])

	for old in existing:
		var mark: Array = old[2]
		var at: Vector2 = Vector2(float(mark[1]), float(mark[2]))

		if KEPT_KINDS.has(str(mark[0])) or at.distance_to(here) > reach:
			continue

		var stands: bool = false

		for row in seen:
			if str(row[0]) == str(mark[0]) and Vector2(float(row[1]), float(row[2])).distance_to(at) <= _merge_for(str(mark[0]), merge):
				stands = true

				if str(row[3]) != str(mark[3]) and _label_rank(str(row[3])) > _label_rank(str(mark[3])):
					mark[3] = str(row[3])   # more of them seen now: "Apple trees" becomes "Apple orchard"
					_touch(rec, old[0])

				break

		if not stands:
			rec["blocks"][old[0]]["marks"].erase(old[1])
			_touch(rec, old[0])

	for row in seen:
		var at: Vector2 = Vector2(float(row[1]), float(row[2]))
		var marked: bool = false

		for old in existing:
			var mark: Array = old[2]

			if str(mark[0]) == str(row[0]) and Vector2(float(mark[1]), float(mark[2])).distance_to(at) <= _merge_for(str(row[0]), merge) and rec["blocks"][old[0]].get("marks", {}).has(old[1]):
				marked = true
				break

		if not marked:
			marked = not _add_mark(rec, row, true).is_empty()

			if marked:
				existing.append([_block_of(_cell_of(at.x, at.y)), _mark_key(row), row])


# How far apart two of one kind are still one mark: merge_m for the kinds that stand for a spread of things (data/map.json merge_kinds: a stand
# of fruit trees, a bog iron field), and point_merge_m for one thing in one place (a campfire, a cave, a rock), so two fires side by side are two.
func _merge_for(kind: String, merge: float) -> float:
	if (cfg.get("merge_kinds", ["fruit", "bog_iron"]) as Array).has(kind.get_slice(":", 0)):
		return merge

	return float(cfg.get("point_merge_m", 1.5))


# A mark's key in its block: its kind and its spot to the metre.
static func _mark_key(row: Array) -> String:
	return "%s@%d,%d" % [str(row[0]), int(round(float(row[1]))), int(round(float(row[2])))]


# Puts a mark in the block of its spot when that cell is surveyed: [its block], or [] with nothing added. any_cell (the look round, Dave 23 Nov
# 2026 R-MAP-AUTO: "automap it for you as you run within 50m-100m of it"): a cell not surveyed yet takes it too, when its 512 m block is already
# on this map (the survey reaches survey_radius_m 40 m, the marks marks_radius_m 60 m); no block is ever made for a mark alone.
func _add_mark(rec: Dictionary, row: Array, any_cell: bool = false) -> Array:
	var cell: Vector2i = _cell_of(float(row[1]), float(row[2]))
	var block: Vector2i = _block_of(cell)
	var brow: Dictionary = rec["blocks"].get(block, {})

	if brow.is_empty() or (not any_cell and not brow["cells"].has(_index_of(cell, block))):
		return []

	if not brow.has("marks"):
		brow["marks"] = {}

	brow["marks"][_mark_key(row)] = [str(row[0]), snappedf(float(row[1]), 0.1), snappedf(float(row[2]), 0.1), str(row[3])]
	_touch(rec, block)
	return [block]


func _touch(rec: Dictionary, block: Vector2i) -> void:
	rec["blocks"][block]["ver"] = int(rec["blocks"][block]["ver"]) + 1
	rec["dirty"] = true


# Fruit tree labels grow with what is seen: one tree, then trees, then an orchard.
static func _label_rank(label: String) -> int:
	if label.ends_with(" orchard") or label.ends_with(" grove"):
		return 2   # map.json fruit_groups "many": an orchard, or a grove of olives or dates

	return 1 if label.ends_with("s") else 0


# Something changed right where a character is working (a blow on a rock, the rock gone): the marks close by are looked at again now, not at
# the next survey step.
func look_now(peer: int, pos: Vector3) -> void:
	var key: String = str(key_of.call(peer)) if key_of.is_valid() else ""

	if key == "":
		return

	_peer_key[peer] = key
	look_round(peer, pos, float(cfg.get("look_now_m", 10.0)))


# A fish this character caught from `pos` (server_items fish_caught): data/map.json fishing_good catches within one fishing_cell_m square
# mark a good fishing spot there, at the average of where they were caught from. It stays: a survey never takes it off.
func note_catch(peer: int, pos: Vector3) -> void:
	var key: String = str(key_of.call(peer)) if key_of.is_valid() else ""
	var rec: Dictionary = _record(key)

	if rec.is_empty():
		return

	var size: float = float(cfg.get("fishing_cell_m", 32.0))
	var name: String = "%d,%d" % [int(floor(pos.x / size)), int(floor(pos.z / size))]

	if not rec.has("fish"):
		rec["fish"] = {}

	var tally: Array = rec["fish"].get(name, [0, 0.0, 0.0])
	tally = [int(tally[0]) + 1, float(tally[1]) + pos.x, float(tally[2]) + pos.z]
	rec["fish"][name] = tally
	rec["dirty"] = true

	if int(tally[0]) != int(cfg.get("fishing_good", 3)):
		return

	var row: Array = ["fishing", float(tally[1]) / float(tally[0]), float(tally[2]) / float(tally[0]), "Good fishing"]

	if _add_mark(rec, row).is_empty():
		_add_mark(rec, ["fishing", pos.x, pos.z, "Good fishing"])   # the average fell on ground never walked (out on the water): where the last one was caught from


# A tile's water class (data/tables/water_classes.json) as the Map draws it: ocean and estuary are sea, a lake inland water, a river
# its own (drawn as a line where it is narrow), the wetlands marsh, and the seasonal beds dry ground.
static func water_kind(water_class: int) -> int:
	if water_class == 1 or water_class == 5:
		return Codec.WATER_SEA

	if water_class == 3:
		return Codec.WATER_RIVER

	if water_class in [4, 6, 7, 8, 11]:
		return Codec.WATER_MARSH   # marsh, swamp, fen, bog and salt marsh: wet ground, drawn with reed tufts

	return Codec.WATER_INLAND if water_class == 2 else Codec.WATER_NONE


static func _density(count: int) -> int:
	if count <= 0:
		return 0

	if count <= 2:
		return 1

	return 2 if count <= 6 else 3


# The rounding step for a cell drawn at skill q: coarse at 1, fine at 100.
func height_step(q: int) -> float:
	var t: float = clampf(float(q - 1) / 99.0, 0.0, 1.0)
	return lerpf(float(cfg.get("height_step_coarse_m", 10.0)), float(cfg.get("height_step_fine_m", 1.0)), t)


# A block as its character may see it: heights rounded to the step of each cell's own q, trees only there/not below tree_detail_from.
func cell_rows(cells: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var detail: int = int(cfg.get("tree_detail_from", 25))

	for idx in cells:
		var c: Array = cells[idx]
		var step: float = height_step(int(c[0]))
		out[idx] = [int(c[0]), round(float(c[1]) / step) * step, int(c[2]), int(c[3]) if int(c[0]) >= detail else mini(int(c[3]), 1)]

	return out


# The blocks to send this peer now, [[bx, bz, bytes, marks, paths], ...] (marks: the block's [kind, x, z, label] rows; paths: index * 4 +
# 1 path or 2 road, protocol 166): every block of its character's record that it has not been sent at its
# current version, at most send_per_pass a call (a joining character gets its whole map over a few passes); a block it already has
# goes again at most every resend_s, so walking about in one block does not deflate it on every survey.
func updates_for(peer: int, at_msec: int = -1) -> Array:
	var key: String = str(_peer_key.get(peer, key_of.call(peer) if key_of.is_valid() else ""))

	if key == "":
		return []

	_peer_key[peer] = key
	var rec: Dictionary = _record(key)
	var known: Dictionary = _sent.get(peer, {})
	var out: Array = []
	var limit: int = maxi(int(cfg.get("send_per_pass", 4)), 1)
	var now: int = at_msec if at_msec >= 0 else Time.get_ticks_msec()
	var resend_ms: int = int(float(cfg.get("resend_s", 2.0)) * 1000.0)

	for block in rec.get("blocks", {}):
		var ver: int = int(rec["blocks"][block]["ver"])
		var had: Array = known.get(block, [])

		if not had.is_empty() and (int(had[0]) == ver or now - int(had[1]) < resend_ms):
			continue

		known[block] = [ver, now]
		var brow: Dictionary = rec["blocks"][block]
		var paths: PackedInt32Array = PackedInt32Array()

		for idx in brow.get("paths", {}):
			paths.append(int(idx) * 4 + int(brow["paths"][idx]))

		out.append([block.x, block.y, Codec.encode(cell_rows(brow["cells"])), brow.get("marks", {}).values(), paths])

		if out.size() >= limit:
			break

	_sent[peer] = known
	return out


# The game trails of a 256 m trail block the character was near (server_trails.updates_for sent them, ranges.wire bytes, protocol 149), kept
# in its map record so the Map can draw them (Dave 23 Nov 2026: trails "auto added to the map once you get to a certain skill level";
# the client draws them only at data/map.json trails_tracking and up, and only inside the cells this character has surveyed).
func note_trails(peer: int, block: Vector2i, routes: PackedByteArray) -> void:
	var key: String = str(_peer_key.get(peer, key_of.call(peer) if key_of.is_valid() else ""))

	if key == "" or routes.is_empty() or routes == TrailCodecScript.ROUTES_SAME:
		return   # not worked out right now (nobody near long enough): the last routes known are kept

	var rec: Dictionary = _record(key)

	if not rec.has("trails"):
		rec["trails"] = {}

	if rec["trails"].get(block, PackedByteArray()) == routes:
		return

	rec["trails"][block] = routes
	_trail_ver += 1
	rec["trail_ver"] = rec.get("trail_ver", {})
	rec["trail_ver"][block] = _trail_ver
	rec["dirty"] = true


# The trail blocks this peer has not been sent yet (or that changed since), at most send_per_pass a call: [[bx, bz, routes], ...].
func trail_updates_for(peer: int) -> Array:
	var key: String = str(_peer_key.get(peer, key_of.call(peer) if key_of.is_valid() else ""))

	if key == "":
		return []

	_peer_key[peer] = key

	var rec: Dictionary = _record(key)
	var known: Dictionary = _trails_sent.get(peer, {})
	var out: Array = []
	var limit: int = maxi(int(cfg.get("send_per_pass", 4)), 1)

	var vers: Dictionary = rec.get("trail_ver", {})

	for block in rec.get("trails", {}):
		var ver: int = int(vers.get(block, -1))

		if known.has(block) and int(known[block]) == ver:
			continue

		known[block] = ver
		out.append([block.x, block.y, rec["trails"][block]])

		if out.size() >= limit:
			break

	_trails_sent[peer] = known
	return out


# Read side for later Map Scroll work and the tests: {Vector2i block: {idx: [q, h, water, trees]}} of a character, unrounded.
func blocks_of(key: String) -> Dictionary:
	var out: Dictionary = {}
	var rec: Dictionary = _record(key)

	for block in rec.get("blocks", {}):
		out[block] = rec["blocks"][block]["cells"]

	return out


# A change to this character's own map marks from the Map page (tester idea QA #36, protocol 173; Net.PIN_* kinds): add one at x, z
# named `text`, rename `id` or remove `id`. Marks are on the map only, never a HUD pointer (R-MAP-NO-GPS). Everything is checked here; false when refused.
func pin_act(peer: int, kind: int, id: int, x: float, z: float, text: String) -> bool:
	var key: String = str(key_of.call(peer)) if key_of.is_valid() else ""

	if key == "":
		return false

	var now: int = int(now_msec.call()) if now_msec.is_valid() else Time.get_ticks_msec()
	var pace: Array = _pin_acts.get(peer, [now, 0])

	if now - int(pace[0]) >= 1000:
		pace = [now, 0]

	if int(pace[1]) >= int(cfg.get("pin_acts_per_s", 8)):
		return false   # a client sending more than a hand can click

	pace[1] = int(pace[1]) + 1
	_pin_acts[peer] = pace
	_peer_key[peer] = key

	if kind >= Net.MAP_DRAW:
		return _page_act(peer, key, kind, id, x, z)

	var rec: Dictionary = _record(key)

	if not rec.has("pins"):
		rec["pins"] = []
		rec["pin_next"] = 1

	var pins: Array = rec["pins"]
	var at: int = _pin_index(pins, id)
	var name: String = clean_pin_name(text, int(cfg.get("pin_name_max", 24)))

	match kind:
		Net.PIN_ADD:
			if pins.size() >= int(cfg.get("pins_max", 50)) or not is_finite(x) or not is_finite(z) or absf(x) > 1.0e7 or absf(z) > 1.0e7:
				return false

			pins.append([int(rec["pin_next"]), x, z, name if name != "" else "Mark"])
			rec["pin_next"] = int(rec["pin_next"]) + 1

			if goal_event.is_valid():
				goal_event.call(peer, "map_marked")   # the goal "Put a mark on your map"
		Net.PIN_RENAME:
			if at < 0 or name == "":
				return false

			pins[at][3] = name
		Net.PIN_REMOVE:
			if at < 0:
				return false

			pins.remove_at(at)
		_:
			return false

	rec["pins_ver"] = int(rec.get("pins_ver", 0)) + 1
	rec["dirty"] = true
	return true


# Bark maps (Dave 15 and 17 Dec 2026, R-MAP-BARK-SHARE, protocol 191): maps are shared only on bark, never by clan. MAP_DRAW draws the
# bark_map_m square of your map centred on x, z (the window on the Map page) on one Bark; MAP_READ puts the Bark map in pack slot `id` in
# your map book as its own page; MAP_MERGE joins page `id` (1 = the first after your own) to your own map; MAP_DROP takes the page out.
func _page_act(peer: int, key: String, kind: int, id: int, x: float, z: float) -> bool:
	var rec: Dictionary = _record(key)
	var pages: Array = rec.get("pages", [])

	match kind:
		Net.MAP_DRAW:
			return draw(peer, key, x, z)
		Net.MAP_READ:
			return read(peer, key, id)
		Net.MAP_MERGE, Net.MAP_DROP:
			if id < 1 or id > pages.size():
				return false

			var map_id: String = str(pages[id - 1][0])
			var from_wall: bool = (pages[id - 1] as Array).size() > 2 and str(pages[id - 1][2]).begins_with(WALL)

			if kind == Net.MAP_MERGE:
				merge_into(rec, map_id)
				_say(peer, "You copy the map of %s into your own map." % _by_text(str(pages[id - 1][1])))

			pages.remove_at(id - 1)

			if from_wall:
				forget_key(DRAWN + map_id)   # a clan map copy was made for this book alone: nobody else reads it (review 24 Dec: no copies left behind)
			rec["pages"] = pages
			_pages_changed(rec)

			for other in _pages_sent:
				if str(_peer_key.get(other, "")) == key:
					for sent in (_pages_sent[other] as Dictionary).keys():
						if str(sent).begins_with(map_id):
							_pages_sent[other].erase(sent)   # read again later: sent again

			return true

	return false


# Draws the bark_map_m square of this character's map centred on x, z on one Bark from the pack: a Bark map whose instance names the
# drawn copy (saved as its own record). It keeps the cells as drawn (each with its own Mapping skill), the landmarks, paths and the
# player's own marks inside the square. Refused, with nothing taken, where no mapped ground lies in the square.
func draw(peer: int, key: String, x: float, z: float) -> bool:
	var rec: Dictionary = _record(key)

	if rec.is_empty() or not is_finite(x) or not is_finite(z) or absf(x) > 1.0e7 or absf(z) > 1.0e7:
		return false

	var half: float = float(cfg.get("bark_map_m", 512.0)) * 0.5
	var area: Rect2 = Rect2(x - half, z - half, half * 2.0, half * 2.0)
	var copy: Dictionary = {"blocks": {}, "tally": 0, "dirty": true, "pins": [], "pin_next": 1}
	var size: float = _cell_m()
	var lo: Vector2i = _cell_of(area.position.x, area.position.y)
	var hi: Vector2i = _cell_of(area.end.x, area.end.y)

	for block in rec.get("blocks", {}):
		var brow: Dictionary = rec["blocks"][block]
		var b_lo: Vector2i = block * _per()

		if b_lo.x > hi.x or b_lo.y > hi.y or b_lo.x + _per() - 1 < lo.x or b_lo.y + _per() - 1 < lo.y:
			continue   # the block lies wholly outside the square

		var row: Dictionary = {"cells": {}, "ver": 1, "water_ok": true, "marks": {}, "paths": {}}

		for idx in brow["cells"]:
			var cell: Vector2i = b_lo + Vector2i(int(idx) % _per(), floori(float(idx) / float(_per())))

			if area.has_point(Vector2((float(cell.x) + 0.5) * size, (float(cell.y) + 0.5) * size)):
				row["cells"][idx] = (brow["cells"][idx] as Array).duplicate()

				if brow.get("paths", {}).has(idx):
					row["paths"][idx] = brow["paths"][idx]

		if row["cells"].is_empty():
			continue

		for mk in brow.get("marks", {}):
			var mark: Array = brow["marks"][mk]

			if area.has_point(Vector2(float(mark[1]), float(mark[2]))):   # by its spot, as the pins: a mark may sit in a cell not surveyed (R-MAP-AUTO)
				row["marks"][mk] = mark.duplicate()

		copy["blocks"][block] = row

	if copy["blocks"].is_empty():
		_say(peer, "You have not mapped any ground in that square. Move the window over ground you have walked.")
		return false

	for pin in rec.get("pins", []):
		if area.has_point(Vector2(float(pin[1]), float(pin[2]))):
			copy["pins"].append([int(copy["pin_next"]), float(pin[1]), float(pin[2]), str(pin[3])])
			copy["pin_next"] = int(copy["pin_next"]) + 1

	if not take_bark.is_valid() or not bool(take_bark.call(peer)):
		_say(peer, "You need a piece of Bark in your pack to draw a map on.")
		return false

	var map_id: String = "%08x%08x" % [randi(), randi()]   # luck-exempt: a map id, not a roll
	_records[DRAWN + map_id] = copy
	_save_one(DRAWN + map_id)
	_note_drawn(map_id)

	if not bool(copy["dirty"]):
		_records.erase(DRAWN + map_id)   # saved: loaded again when someone reads it

	var by: String = str(name_of.call(peer)) if name_of.is_valid() else ""

	if give_bark_map.is_valid():
		give_bark_map.call(peer, {"map": map_id, "by": by.left(32)})

	if goal_event.is_valid():
		goal_event.call(peer, "bark_map_drawn")   # the goal "Make a Bark map"

	_say(peer, "You draw that part of your map on the bark in charcoal: a Bark map. Give it or sell it; whoever uses it gets it in their map book.")
	return true


# Puts the Bark map in pack slot `slot` in this character's map book as its own page, after its own map. The Bark map is kept.
func read(peer: int, key: String, slot: int) -> bool:
	var inst: Dictionary = bark_map_inst.call(peer, slot) if bark_map_inst.is_valid() else {}
	var map_id: String = str(inst.get("map", ""))

	if map_id == "":
		return false

	var rec: Dictionary = _record(key)
	var pages: Array = rec.get("pages", [])

	for i in range(pages.size()):
		if str(pages[i][0]) == map_id:
			_say(peer, "That map is already page %d of your map book (M)." % (i + 2))
			return false

	if _record(DRAWN + map_id).get("blocks", {}).is_empty():
		_records.erase(DRAWN + map_id)
		_say(peer, "The charcoal on this bark is too smudged to read.")
		return false

	if pages.size() >= int(cfg.get("pages_max", 8)):
		_say(peer, "Your map book is full. Merge or take out a page first (M, arrow keys).")
		return false

	pages.append([map_id, str(inst.get("by", ""))])
	rec["pages"] = pages
	var chest: Array = _record(DRAWN + map_id).get("treasure", [])

	if chest.size() == 3 and not bool(chest[2]) and not (rec.get("hunts", []) as Array).has(map_id):
		rec["hunts"] = (rec.get("hunts", []) as Array) + [map_id]   # kept after a merge or a page taken out: the chest is dug by whoever learned the X
	_pages_changed(rec)
	_say(peer, "You study the map of %s. It is page %d of your map book now (M, then the arrow keys)." % [_by_text(str(inst.get("by", ""))), pages.size() + 1])
	return true


# The page's cells, landmarks, paths and marks join this character's own map: a cell it does not know, or knows from a lower Mapping
# skill than the page's, takes the page's. No Mapping practice: nobody walked there.
func merge_into(rec: Dictionary, map_id: String) -> void:
	_merge_rec(rec, _record(DRAWN + map_id), int(cfg.get("pins_max", 50)), false)


# The core of a merge: `page`'s cells (the higher Mapping skill wins), landmarks, paths and marks join `rec`. Marks past `pins_cap`: a map book
# merge stops there; a clan wall map (`wall` true) lets its oldest marks fall off and skips a mark it already has (same spot and name).
func _merge_rec(rec: Dictionary, page: Dictionary, pins_cap: int, wall: bool) -> void:
	if not rec.has("blocks"):
		rec["blocks"] = {}

	for block in page.get("blocks", {}):
		var prow: Dictionary = page["blocks"][block]

		if not rec["blocks"].has(block):
			rec["blocks"][block] = {"cells": {}, "ver": 0, "water_ok": true}

		var row: Dictionary = rec["blocks"][block]
		var changed: bool = false   # only a block that changed is sent again (clan map review nit: an Add sent every block)

		for idx in prow["cells"]:
			var had: Array = row["cells"].get(idx, [])

			if had.is_empty() or int(had[0]) < int(prow["cells"][idx][0]):
				row["cells"][idx] = (prow["cells"][idx] as Array).duplicate()
				changed = true

		if not prow.get("marks", {}).is_empty() and not row.has("marks"):
			row["marks"] = {}

		for mk in prow.get("marks", {}):
			if row["marks"].get(mk) != prow["marks"][mk]:
				row["marks"][mk] = (prow["marks"][mk] as Array).duplicate()
				changed = true

		if not prow.get("paths", {}).is_empty() and not row.has("paths"):
			row["paths"] = {}

		for idx in prow.get("paths", {}):
			if row["paths"].get(idx) != prow["paths"][idx]:
				row["paths"][idx] = prow["paths"][idx]
				changed = true

		if changed:
			_touch(rec, block)

	if not rec.has("pins"):
		rec["pins"] = []

	var pins: Array = rec["pins"]

	for pin in page.get("pins", []):
		if wall and pins.any(func(p): return is_equal_approx(float(p[1]), float(pin[1])) and is_equal_approx(float(p[2]), float(pin[2])) and str(p[3]) == str(pin[3])):
			continue   # added before: one mark on the sheet

		if wall and pins.size() >= pins_cap:
			pins.remove_at(0)   # the sheet is full: the oldest note gives way
		elif pins.size() >= pins_cap:
			break

		var same: bool = false

		for mine in pins:   # client audit 23 Dec 2026: a mark already on the map (own marks drawn onto the bark, or a second merge) is not added twice
			if str(mine[3]) == str(pin[3]) and Vector2(float(mine[1]) - float(pin[1]), float(mine[2]) - float(pin[2])).length() <= 1.0:
				same = true
				break

		if same:
			continue

		var next_id: int = int(rec.get("pin_next", 1))
		pins.append([next_id, float(pin[1]), float(pin[2]), str(pin[3])])
		rec["pin_next"] = next_id + 1

	rec["pins_ver"] = int(rec.get("pins_ver", 0)) + 1
	rec["dirty"] = true


# --- Clan maps on the wall (QA #211, Dave 24 Dec 2026, R-MAP-CLAN-WALL; plan design/CLAN_MAP_PLAN.md) ---
# The one clan exception to R-MAP-BARK-SHARE, in person at the frame: a wall map is a record "wall:<world item id>", saved in maps/ as a
# drawn copy is. clan_map.gd checks who stands there and may use it; these only change the records. walls.json lists the frames that have one.

const WALL := "wall:"


# True when this character has mapped any ground (something to add to a wall map).
func has_ground(key: String) -> bool:
	return not _record(key).get("blocks", {}).is_empty()


# The character's whole map joins the wall map of frame `wall_id` (the Bark map merge rule: the higher Mapping skill wins per cell). No
# Mapping practice: nobody walked there.
func wall_add(key: String, wall_id: int) -> bool:
	var own: Dictionary = _record(key)

	if own.get("blocks", {}).is_empty():
		return false

	var wall: Dictionary = _record(WALL + str(wall_id))
	_merge_rec(wall, own, int(cfg.get("wall_pins_max", 100)), true)
	wall["ver"] = int(wall.get("ver", 0)) + 1   # the frame's picture redraws (slice 2)
	_note_wall(wall_id, true)
	return true


# A snapshot of the wall map of frame `wall_id` becomes a page of this character's map book, called "the map of <by>". A copy made before from
# the same frame is replaced in its place. "" when done, else why not.
func wall_copy(_peer: int, key: String, wall_id: int, by: String) -> String:
	var wall: Dictionary = _record(WALL + str(wall_id))

	if wall.get("blocks", {}).is_empty():
		return "The clan map is still blank. Add your own map to it first."

	var rec: Dictionary = _record(key)
	var pages: Array = rec.get("pages", [])
	var at: int = -1

	for i in range(pages.size()):
		if (pages[i] as Array).size() > 2 and str(pages[i][2]) == WALL + str(wall_id):
			at = i

	if at < 0 and pages.size() >= int(cfg.get("pages_max", 8)):
		return "Your map book is full. Merge or take out a page first (M, arrow keys)."

	var copy: Dictionary = {"blocks": {}, "tally": 0, "dirty": true, "pins": [], "pin_next": 1}

	for block in wall["blocks"]:
		var brow: Dictionary = wall["blocks"][block]
		copy["blocks"][block] = {"cells": (brow["cells"] as Dictionary).duplicate(true), "ver": 1, "water_ok": true,
			"marks": (brow.get("marks", {}) as Dictionary).duplicate(true), "paths": (brow.get("paths", {}) as Dictionary).duplicate(true)}

	for pin in wall.get("pins", []):
		copy["pins"].append([int(copy["pin_next"]), float(pin[1]), float(pin[2]), str(pin[3])])
		copy["pin_next"] = int(copy["pin_next"]) + 1

	var map_id: String = "%08x%08x" % [randi(), randi()]   # luck-exempt: a map id, not a roll
	_records[DRAWN + map_id] = copy
	_save_one(DRAWN + map_id)
	var row: Array = [map_id, by.left(32), WALL + str(wall_id)]

	if at >= 0:
		var old: String = str(pages[at][0])
		pages[at] = row
		forget_key(DRAWN + old)   # nobody else reads a wall copy: it was made for this book

		for other in _pages_sent:
			for sent in (_pages_sent[other] as Dictionary).keys():
				if str(sent).begins_with(old):
					_pages_sent[other].erase(sent)
	else:
		pages.append(row)

	rec["pages"] = pages
	_pages_changed(rec)
	return ""


# The frame was taken down: its wall map goes with the bark sheet. Copies in map books stay.
func wall_drop(wall_id: int) -> void:
	forget_key(WALL + str(wall_id))
	_note_wall(wall_id, false)

	for peer in _walls_sent:
		for sent in (_walls_sent[peer] as Dictionary).keys():
			if str(sent) == str(wall_id) or str(sent).begins_with("%d " % wall_id):
				_walls_sent[peer].erase(sent)


# What peer was sent of frame `wall_id` is forgotten (the player went far; the client forgot the wall map too).
func wall_forget(peer: int, wall_id: int) -> void:
	var sent: Dictionary = _walls_sent.get(peer, {})

	if sent.is_empty():
		return

	for key in sent.keys():
		if str(key) == str(wall_id) or str(key).begins_with("%d " % wall_id):
			sent.erase(key)


# The world item ids of the frames that have a wall map (slice 2: the send loop looks for the ones near each player).
func wall_ids() -> Array:
	return _walls().keys().map(func(id): return int(id))


# What a peer near frame `wall_id` has not been sent yet (slice 2: the picture on the frame and Look closely): the wall map's blocks that are
# new or changed since, as page blocks ["block", "wall:<id>", bx, bz, bytes, marks, paths], at most send_per_pass a call; then, when its
# marks changed, ["pins", wall id, [[id, x, z, name], ...]].
func wall_updates_for(peer: int, wall_id: int) -> Array:
	if not _walls().has(str(wall_id)):
		return []   # no wall map there (never drawn on, or taken down): nothing loaded for it

	var wall: Dictionary = _record(WALL + str(wall_id))

	if wall.get("blocks", {}).is_empty():
		return []

	if not _walls_sent.has(peer):
		_walls_sent[peer] = {}

	var known: Dictionary = _walls_sent[peer]
	var out: Array = []
	var limit: int = maxi(int(cfg.get("send_per_pass", 4)), 1)

	for block in wall["blocks"]:
		var brow: Dictionary = wall["blocks"][block]
		var name: String = "%d %d,%d" % [wall_id, block.x, block.y]

		if int(known.get(name, -1)) == int(brow.get("ver", 0)):
			continue

		known[name] = int(brow.get("ver", 0))
		var paths: PackedInt32Array = PackedInt32Array()

		for idx in brow.get("paths", {}):
			paths.append(int(idx) * 4 + int(brow["paths"][idx]))

		out.append(["block", WALL + str(wall_id), block.x, block.y, Codec.encode(cell_rows(brow["cells"])), brow.get("marks", {}).values(), paths])

		if out.size() >= limit:
			return out

	if int(known.get(str(wall_id), -1)) != int(wall.get("ver", 0)):
		known[str(wall_id)] = int(wall.get("ver", 0))
		out.append(["pins", wall_id, wall.get("pins", [])])

	return out


# At the start, after the world items loaded: drops the wall maps of frames that are gone (`alive`: (world item id) -> true while it hangs).
func prune_walls(alive: Callable) -> void:
	for id in _walls().keys():
		if not bool(alive.call(int(id))):
			wall_drop(int(id))


func _walls() -> Dictionary:
	if _wall_ids != null:
		return _wall_ids

	var path: String = _dir.path_join("walls.json") if _dir != "" else ""
	_wall_ids = {}

	if path != "" and FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))

		if typeof(parsed) == TYPE_DICTIONARY:
			_wall_ids = parsed

	return _wall_ids


func _note_wall(wall_id: int, on: bool) -> void:
	var walls: Dictionary = _walls()

	if walls.has(str(wall_id)) == on:
		return

	if on:
		walls[str(wall_id)] = true
	else:
		walls.erase(str(wall_id))

	if _dir == "":
		return

	var file: FileAccess = FileAccess.open(_dir.path_join("walls.json"), FileAccess.WRITE)

	if file != null:
		file.store_string(JSON.stringify(walls))
		file.close()


# A ruin ghost's dug-up pot (server_ruins.dug, `from` = the pot) holds an old treasure map at data/map.json treasure.map_chance: a Bark map
# whose page is the ground round the pot and a spot treasure.from_m away, coarse (Mapping 1, no trees, so merged it never overwrites a
# better drawing), with a "Ruin" mark at the pot and an "X" where the chest lies. No spot on loaded dry ground: no map. True when given.
func make_treasure(peer: int, from: Vector3) -> bool:
	var t: Dictionary = cfg.get("treasure", {})
	var span: Array = t.get("from_m", [150.0, 400.0])

	if t.is_empty() or not observe_ground.is_valid() or not give_bark_map.is_valid():
		return false

	if chance.is_valid() and not bool(chance.call(peer, float(t.get("map_chance", 0.5)))):
		return false

	var spot: Vector2 = Vector2(INF, INF)

	for _try in int(t.get("tries", 16)):
		var angle: float = _rng.randf() * TAU   # luck-exempt: where the chest lies is world layout
		var at: Vector2 = Vector2(from.x, from.z) + Vector2.from_angle(angle) * _rng.randf_range(float(span[0]), float(span[1]))   # luck-exempt: as above
		var seen: Array = observe_ground.call(at.x, at.y)

		if seen.size() >= 2 and int(seen[1]) == Codec.WATER_NONE and (not spot_ok.is_valid() or bool(spot_ok.call(at.x, at.y))):
			spot = at
			break

	if not spot.is_finite():
		return false

	var half: float = float(cfg.get("bark_map_m", 512.0)) * 0.5
	var mid: Vector2 = (Vector2(from.x, from.z) + spot) * 0.5
	var size: float = _cell_m()
	var lo: Vector2i = _cell_of(mid.x - half, mid.y - half)
	var hi: Vector2i = _cell_of(mid.x + half, mid.y + half)
	var copy: Dictionary = {"blocks": {}, "tally": 0, "dirty": true, "pins": [[1, from.x, from.z, "Ruin"], [2, spot.x, spot.y, "X"]], "pin_next": 3,
		"treasure": [spot.x, spot.y, false]}

	for cz in range(lo.y, hi.y):
		for cx in range(lo.x, hi.x):
			var centre: Vector2 = Vector2((float(cx) + 0.5) * size, (float(cz) + 0.5) * size)
			var seen: Array = observe_ground.call(centre.x, centre.y)

			if seen.size() < 2:
				continue   # not loaded: a hole in the old map

			var cell: Vector2i = Vector2i(cx, cz)
			var block: Vector2i = _block_of(cell)

			if not copy["blocks"].has(block):
				copy["blocks"][block] = {"cells": {}, "ver": 1, "water_ok": true, "marks": {}, "paths": {}}

			copy["blocks"][block]["cells"][_index_of(cell, block)] = [1, float(seen[0]), int(seen[1]), 0]

	var map_id: String = "%08x%08x" % [_rng.randi(), _rng.randi()]   # luck-exempt: a name
	_records[DRAWN + map_id] = copy
	_save_one(DRAWN + map_id)
	_note_drawn(map_id)

	if not bool(copy["dirty"]):
		_records.erase(DRAWN + map_id)   # saved: loaded again when someone reads it

	give_bark_map.call(peer, {"map": map_id, "by": "an old hand"})
	_say(peer, "An old map lies in the pot, scratched on bark, with an X on it. Use it to put it in your map book (M).")
	return true


# A shovel dig at `at` (server_items dug_at): the first character who read a treasure map and digs within treasure.find_m of its X finds
# the chest. The find is saved before the copper is paid, so a crash cannot leave it to be dug again.
func dug(peer: int, at: Vector3) -> void:
	var rec: Dictionary = _record(str(_peer_key.get(peer, "")))
	var hunts: Array = rec.get("hunts", [])
	var reach: float = float(cfg.get("treasure", {}).get("find_m", 3.0))

	for map_id in hunts.duplicate():
		var page: Dictionary = _record(DRAWN + str(map_id))
		var chest: Array = page.get("treasure", [])

		if chest.size() != 3 or Vector2(at.x, at.z).distance_to(Vector2(float(chest[0]), float(chest[1]))) > reach:
			continue

		hunts.erase(map_id)
		rec["dirty"] = true

		if bool(chest[2]):
			_say(peer, "Someone has dug here before you. The hole is empty.")
			return

		chest[2] = true
		page["dirty"] = true
		_save_one(DRAWN + str(map_id))
		var span: Array = cfg["treasure"].get("copper", [60, 150])
		var copper: int = int(amount.call(peer, int(span[0]), int(span[1]))) if amount.is_valid() else int(span[0])

		if pay.is_valid():
			pay.call(peer, copper)

		_say(peer, "You dig up an old iron-bound box: %d copper." % copper)
		return


func _pages_changed(rec: Dictionary) -> void:
	rec["pages_ver"] = int(rec.get("pages_ver", 0)) + 1
	rec["dirty"] = true


static func _by_text(by: String) -> String:
	return by if by != "" else "an unknown hand"


func _say(peer: int, text: String) -> void:
	if tell.is_valid():
		tell.call(peer, text)


# A number that changes when this peer's map book pages do (the send loop compares it): -1 while not in the game.
func pages_sig(peer: int) -> int:
	var key: String = str(key_of.call(peer)) if key_of.is_valid() else ""

	if key == "":
		return -1

	_peer_key[peer] = key
	return int(_record(key).get("pages_ver", 0))


# The map book's pages after the character's own, for map_pages: [[map id, by, the drawer's marks [[id, x, z, name], ...]], ...].
func pages_of(peer: int) -> Array:
	var out: Array = []

	for page in _record(str(key_of.call(peer)) if key_of.is_valid() else "").get("pages", []):
		out.append([str(page[0]), str(page[1]), _record(DRAWN + str(page[0])).get("pins", [])])

	return out


# The page blocks to send this peer now, [[map id, bx, bz, bytes, marks, paths], ...], at most send_per_pass a call. A drawn copy never
# changes, so each block goes once a connection.
func page_updates_for(peer: int) -> Array:
	var key: String = str(_peer_key.get(peer, key_of.call(peer) if key_of.is_valid() else ""))

	if key == "":
		return []

	if not _pages_sent.has(peer):
		_pages_sent[peer] = {}

	var known: Dictionary = _pages_sent[peer]
	var out: Array = []
	var limit: int = maxi(int(cfg.get("send_per_pass", 4)), 1)

	for page in _record(key).get("pages", []):
		var map_id: String = str(page[0])
		var drawn: Dictionary = _record(DRAWN + map_id)

		for block in drawn.get("blocks", {}):
			var name: String = "%s %d,%d" % [map_id, block.x, block.y]

			if known.has(name):
				continue

			known[name] = true
			var brow: Dictionary = drawn["blocks"][block]
			var paths: PackedInt32Array = PackedInt32Array()

			for idx in brow.get("paths", {}):
				paths.append(int(idx) * 4 + int(brow["paths"][idx]))

			out.append([map_id, block.x, block.y, Codec.encode(cell_rows(brow["cells"])), brow.get("marks", {}).values(), paths])

			if out.size() >= limit:
				return out

	return out


# This peer's character's marks for its Map page: [[id, x, z, name], ...].
func pins_of(peer: int) -> Array:
	var rec: Dictionary = _record(str(key_of.call(peer)) if key_of.is_valid() else "")
	return rec.get("pins", [])


# A number that changes when this peer's marks do (the send loop compares it): -1 while not in the game.
func pins_sig(peer: int) -> int:
	var key: String = str(key_of.call(peer)) if key_of.is_valid() else ""

	if key == "":
		return -1

	_peer_key[peer] = key   # so forget_peer saves and unloads the record this loads
	return int(_record(key).get("pins_ver", 0))


static func _pin_index(pins: Array, id: int) -> int:
	for i in range(pins.size()):
		if int(pins[i][0]) == id:
			return i

	return -1


# A mark's name as typed: one line, no control characters, at most `most` letters, spaces trimmed.
static func clean_pin_name(text: String, most: int) -> String:
	var out: String = ""
	var head: String = text.left(most * 4)   # a client sending a huge string costs no more than a long name

	for i in range(head.length()):
		var c: int = head.unicode_at(i)

		if c >= 32 and c != 127:
			out += String.chr(c)

	return out.strip_edges().left(most).strip_edges()


func tick(delta: float) -> void:
	_save_acc += delta

	if _save_acc >= float(cfg.get("save_every_s", 120.0)):
		_save_acc = 0.0
		save()


# A peer left: its record is written now and unloaded when no other connection plays that character.
func forget_peer(peer: int) -> void:
	var key: String = str(_peer_key.get(peer, ""))
	_peer_key.erase(peer)
	_last_at.erase(peer)
	_caved.erase(peer)
	_last_ms.erase(peer)
	_sent.erase(peer)
	_trails_sent.erase(peer)
	_pin_acts.erase(peer)
	_pages_sent.erase(peer)
	_walls_sent.erase(peer)

	if key == "" or not _records.has(key):
		return

	_save_one(key)

	if not _peer_key.values().has(key):
		_records.erase(key)

	var still_read: Dictionary = {}   # the drawn copies a loaded character's map book still shows

	for other in _records:
		for page in (_records[other] as Dictionary).get("pages", []):
			still_read[DRAWN + str(page[0])] = true

	for other in _records.keys():
		if str(other).begins_with(DRAWN) and not still_read.has(other) and not bool(_records[other].get("dirty", false)):
			_records.erase(other)


# Drawn copy cleanup: a Bark map's drawn copy is a file in maps/ that only its Bark map items and map book pages name. Each new copy
# goes in maps/drawn_index.json. At each start, a copy at least DRAWN_KEEP_S old whose id no saved .json file under the store names
# (packs, chests, ground, shops, map books) is deleted. Text search: whatever system saves the item, an id still written anywhere keeps it.
func _note_drawn(map_id: String) -> void:
	if _dir == "":
		return

	var index: Dictionary = _drawn_index()
	index[map_id] = int(Time.get_unix_time_from_system())
	_write_drawn_index(index)


func _drawn_index() -> Dictionary:
	var path: String = _dir.path_join(DRAWN_INDEX) if _dir != "" else ""
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if path != "" and FileAccess.file_exists(path) else null
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


func _write_drawn_index(index: Dictionary) -> void:
	var path: String = _dir.path_join(DRAWN_INDEX)
	var file: FileAccess = FileAccess.open(path + ".tmp", FileAccess.WRITE)

	if file == null:
		return

	file.store_string(JSON.stringify(index))
	file.close()
	DirAccess.rename_absolute(path + ".tmp", path)


# Returns the number of drawn copies deleted. Run once at setup, before any record loads.
func sweep_drawn(store_dir: String) -> int:
	var index: Dictionary = _drawn_index()
	var now: int = int(Time.get_unix_time_from_system())
	var old: Array = index.keys().filter(func(id) -> bool: return now - int(index[id]) >= DRAWN_KEEP_S)

	if old.is_empty():
		return 0

	var unnamed: Array = _unnamed_in(store_dir, old)

	for id in unnamed:
		var path: String = _path_of(DRAWN + str(id))

		if path != "" and FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)

		index.erase(id)

	if not unnamed.is_empty():
		_write_drawn_index(index)

	return unnamed.size()


# The ids of `ids` that no .json file (or its .tmp/.prev copy) under `dir` and its folders names; the index itself does not count.
# shortcut: the sweep reads every .json file under the store once a start (one RegEx pass a file, review 24 Dec); fine while the store's
# JSON is a few hundred MB.
func _unnamed_in(dir: String, ids: Array) -> Array:
	var left: Array = ids.duplicate()
	var own: String = _dir.path_join(DRAWN_INDEX)

	if _hex16 == null:
		_hex16 = RegEx.create_from_string("(?<![0-9a-f])[0-9a-f]{16}(?![0-9a-f])")   # a copy id as saves write it ("map": "<16 hex>")

	for file in DirAccess.get_files_at(dir):
		var path: String = dir.path_join(file)

		if left.is_empty():
			return left

		if path == own or path == own + ".tmp" or not file.contains(".json"):   # .json, .json.tmp, .json.prev: an older copy may be the one that loads
			continue

		var text: String = FileAccess.get_file_as_string(path)

		if text == "" and FileAccess.get_open_error() != OK:
			return []   # a file that could not be read may name any of them: delete nothing this start

		var named: Dictionary = {}

		for found in _hex16.search_all(text):   # one pass over the file, whatever the number of ids (review 24 Dec: not one scan an id)
			named[found.get_string()] = true

		left = left.filter(func(id) -> bool: return not named.has(str(id)))

	for sub in DirAccess.get_directories_at(dir):
		if left.is_empty():
			break

		left = _unnamed_in(dir.path_join(sub), left)

	return left


# A deleted character (server_items.forget_key): its map goes with it.
func forget_key(key: String) -> void:
	_records.erase(key)
	var path: String = _path_of(key)

	if path != "" and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func save() -> void:
	for key in _records:
		_save_one(str(key))


func _path_of(key: String) -> String:
	return _dir.path_join(key.sha256_text().substr(0, 32) + ".json") if _dir != "" and key != "" else ""   # the key is a secret: never a file name


func _save_one(key: String) -> void:
	var rec: Dictionary = _records.get(key, {})
	var path: String = _path_of(key)

	if path == "" or rec.is_empty() or not bool(rec.get("dirty", false)):
		return

	var rows: Dictionary = {}

	for block in rec["blocks"]:
		rows["%d,%d" % [block.x, block.y]] = _encoded(rec["blocks"][block])

	var file: FileAccess = FileAccess.open(path + ".tmp", FileAccess.WRITE)

	if file == null:
		return

	var trail_rows: Dictionary = {}

	for block in rec.get("trails", {}):
		trail_rows["%d,%d" % [block.x, block.y]] = Marshalls.raw_to_base64(rec["trails"][block])

	var mark_rows: Dictionary = {}   # the landmarks and path cells of a block (Dave 23 Nov 2026); a save without them loads with none
	var path_rows: Dictionary = {}
	var water_ok: Array = []   # blocks whose every cell's water is this protocol's (a map saved before 166 has none: each cell is looked at once)
	var water_seen: Dictionary = {}   # the other old blocks: their cells already looked at

	for block in rec["blocks"]:
		var brow: Dictionary = rec["blocks"][block]

		if brow.get("water_ok", false):
			water_ok.append("%d,%d" % [block.x, block.y])
		elif not brow.get("water_seen", {}).is_empty():
			water_seen["%d,%d" % [block.x, block.y]] = (brow["water_seen"] as Dictionary).keys()

		if not brow.get("marks", {}).is_empty():
			mark_rows["%d,%d" % [block.x, block.y]] = brow["marks"].values()

		if not brow.get("paths", {}).is_empty():
			var flat: Array = []

			for idx in brow["paths"]:
				flat.append(int(idx) * 4 + int(brow["paths"][idx]))

			path_rows["%d,%d" % [block.x, block.y]] = flat

	file.store_string(JSON.stringify({"version": int(cfg.get("version", 1)), "tally": int(rec.get("tally", 0)), "blocks": rows, "trails": trail_rows,
		"marks": mark_rows, "paths": path_rows, "fish": rec.get("fish", {}), "water_ok": water_ok, "water_seen": water_seen,
		"pins": rec.get("pins", []), "pin_next": int(rec.get("pin_next", 1)), "pages": rec.get("pages", []), "hunts": rec.get("hunts", []), "treasure": rec.get("treasure", [])}))
	file.close()

	if DirAccess.rename_absolute(path + ".tmp", path) == OK:
		rec["dirty"] = false


func _load(key: String) -> Dictionary:
	var rec: Dictionary = {"blocks": {}, "tally": 0, "dirty": false}
	var path: String = _path_of(key)

	if path == "" or not FileAccess.file_exists(path):
		return rec

	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))

	if typeof(parsed) != TYPE_DICTIONARY:
		DirAccess.rename_absolute(path, path + ".bad")   # kept for a look, never overwritten by the next save
		push_warning("server map: %s did not parse, set aside as .bad" % path)
		return rec

	rec["tally"] = int(parsed.get("tally", 0))
	rec["trails"] = {}

	for name in parsed.get("trails", {}):
		var at: PackedStringArray = str(name).split(",")
		var routes: PackedByteArray = Marshalls.base64_to_raw(str(parsed["trails"][name]))

		if at.size() == 2 and not routes.is_empty():
			rec["trails"][Vector2i(int(at[0]), int(at[1]))] = routes

	var water_ok: Dictionary = {}   # block name -> true
	var water_seen: Variant = parsed.get("water_seen", {})

	var ok_names: Variant = parsed.get("water_ok", [])

	if typeof(ok_names) == TYPE_ARRAY:
		for name in ok_names:
			water_ok[str(name)] = true

	if typeof(water_seen) != TYPE_DICTIONARY:
		water_seen = {}

	for name in parsed.get("blocks", {}):
		var parts: PackedStringArray = str(name).split(",")

		if parts.size() != 2:
			continue

		var cells: Dictionary = Codec.decode(Marshalls.base64_to_raw(str(parsed["blocks"][name])))

		if not cells.is_empty():
			var brow: Dictionary = {"cells": cells, "ver": 1, "water_ok": water_ok.has(str(name))}

			if not brow["water_ok"] and typeof(water_seen.get(name, null)) == TYPE_ARRAY:
				brow["water_seen"] = {}

				for idx in water_seen[name]:
					brow["water_seen"][int(idx)] = true

			rec["blocks"][Vector2i(int(parts[0]), int(parts[1]))] = brow

	for name in parsed.get("marks", {}):
		var brow: Dictionary = rec["blocks"].get(_block_name(str(name)), {})

		if brow.is_empty() or typeof(parsed["marks"][name]) != TYPE_ARRAY:
			continue

		brow["marks"] = {}

		for mark in parsed["marks"][name]:
			if typeof(mark) == TYPE_ARRAY and mark.size() >= 4:
				var row: Array = [str(mark[0]), float(mark[1]), float(mark[2]), str(mark[3])]
				brow["marks"][_mark_key(row)] = row

	for name in parsed.get("paths", {}):
		var brow: Dictionary = rec["blocks"].get(_block_name(str(name)), {})

		if brow.is_empty() or typeof(parsed["paths"][name]) != TYPE_ARRAY:
			continue

		brow["paths"] = {}

		for v in parsed["paths"][name]:
			brow["paths"][int(v) >> 2] = int(v) & 3

	if typeof(parsed.get("fish", {})) == TYPE_DICTIONARY and not parsed.get("fish", {}).is_empty():
		rec["fish"] = parsed["fish"]

	# The player's own marks (protocol 173); a map saved before them loads with none.
	var pins: Array = []
	var numbers: Array = [TYPE_INT, TYPE_FLOAT]
	var next_id: int = maxi(int(parsed["pin_next"]), 1) if typeof(parsed.get("pin_next")) in numbers else 1

	var saved_pins: Variant = parsed.get("pins", [])   # absent in a map saved before 173: never index parsed["pins"] directly

	if typeof(saved_pins) == TYPE_ARRAY:
		for row in saved_pins:
			if typeof(row) == TYPE_ARRAY and row.size() >= 4 and typeof(row[0]) in numbers and typeof(row[1]) in numbers and typeof(row[2]) in numbers \
					and pins.size() < int(cfg.get("pins_max", 50)):
				pins.append([int(row[0]), float(row[1]), float(row[2]), str(row[3])])
				next_id = maxi(next_id, int(row[0]) + 1)

	rec["pins"] = pins
	rec["pages"] = []   # the Bark maps read into the map book (protocol 191); a map saved before has none

	if typeof(parsed.get("pages", [])) == TYPE_ARRAY:
		for row in parsed.get("pages", []):
			if typeof(row) == TYPE_ARRAY and row.size() >= 2 and str(row[0]).length() == 16 and str(row[0]).is_valid_hex_number() \
					and rec["pages"].size() < int(cfg.get("pages_max", 8)):
				var page: Array = [str(row[0]), str(row[1]).left(32)]

				if row.size() > 2 and str(row[2]).begins_with(WALL):
					page.append(str(row[2]).left(48))   # a clan map copy keeps its wall: a new copy replaces it

				rec["pages"].append(page)

	rec["pin_next"] = next_id   # a "pin_on" saved by dev builds before R-MAP-NO-GPS is ignored
	rec["hunts"] = []   # treasure maps (G11) this character has read and not yet dug up

	if typeof(parsed.get("hunts", [])) == TYPE_ARRAY:
		for map_id in parsed.get("hunts", []):
			if str(map_id).length() == 16 and str(map_id).is_valid_hex_number():
				rec["hunts"].append(str(map_id))

	var chest: Variant = parsed.get("treasure", [])

	if typeof(chest) == TYPE_ARRAY and chest.size() == 3:
		rec["treasure"] = [float(chest[0]), float(chest[1]), bool(chest[2])]   # a treasure map's drawn copy: where its chest lies, found or not

	return rec


# "x,z" -> Vector2i, or a block no record has for anything else.
static func _block_name(name: String) -> Vector2i:
	var parts: PackedStringArray = name.split(",")
	return Vector2i(int(parts[0]), int(parts[1])) if parts.size() == 2 else Vector2i(-2147483648, -2147483648)


# A block's saved text, encoded again only when it changed since the last save ("ver" counts every change): a save costs the blocks that
# changed, not every block ever recorded (audit 18 Nov 2026, docs/ai-team/audits/2026-11-18_oversized_reactions_audit.md finding 11).
static func _encoded(row: Dictionary) -> String:
	var kept: Array = row.get("saved", [])

	if kept.size() == 2 and int(kept[0]) == int(row["ver"]):
		return str(kept[1])

	var text: String = Marshalls.raw_to_base64(Codec.encode(row["cells"]))
	row["saved"] = [int(row["ver"]), text]
	return text
