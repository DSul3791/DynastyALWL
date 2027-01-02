extends SceneTree

# Town reset, slice 1 (design/TOWN_RESET_PLAN.md 4.1, 4.2): a town's new work carries its mark, so a reset can take out that town's work only.
# With the real ServerItems on flat ground (ground_ops.gd's maker byte is checked in test_ground_ops.gd):
# - town_number reads "town_<n>" and "town:town_<n>", and nothing else.
# - A road crew's digs and fills under with_town_maker carry the town's number, and ground_maker is 0 again after it; its path patches are the
#   town's (owner); the same road with no town (a player's rule, ground_maker 0) makes unowned patches and maker 0 edits.
# - The town's own road patch still keeps its fields off (crew_built_near), as before it had an owner.
# - The drop-off mark is the town's.
# Slice 2 (plan 4.3-4.6):
# - ground_ops plan_removal takes only the town's edits, never maker 0, and holds back those `keep` keeps; remove() keeps the others in
#   order with their makers, seq = new position, the old log kept beside it; the log reopens and appends; a stop after the swap (header
#   count above the log) keeps every record at the next open.
# - town_reset_rows counts without change, then takes the town's pieces, road patches, mark and piles; town_3's piece, the player's piece and
#   pile, a tree and the unowned road stay; player_pieces_keep holds the ground by a player's piece.
# - settle_after_reset: a pile left in the air by a removed town fill comes down; one left in the ground by a removed town dig comes up.
# - remove() stops with nothing changed when the old log cannot be kept or the .tmp cannot be written.
# - remove_town_edits bumps the touched tiles past CATCH_UP_MAX (written before the swap), leaves others, files the log again, writes
#   "_ops" = the new count, drops the settled copies before and after the swap (new file round) and keeps the generated cache's generation.
# - ACT_TOWN_RESET: outside every town's land it refuses; a player is refused; the admin's first press only asks, a second press for another town asks again, the same press within
#   the time resets, a late press asks again.
# - reset_one: the town keeps its id, name, flag, land and founder and what it owes players off line; hall, funds, staff and log are fresh;
#   its staff go, the other town's stay; the manager is hired again; the old record is kept beside town.json; a player-hired worker's
#   contract ends first and the part not done is owed back to the hirer; the hirers' kept piles stay.
# Not here: terrain_server _reset_town (the server scene needs the world); its order is the steps above, checked on Lane A's play check.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_reset.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const GroundOps := preload("res://src/stream/ground_ops.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const TownScript := preload("res://src/stream/server_town.gd")
const BlockStore := preload("res://src/stream/server_block_store.gd")
const DIR := "user://test_town_reset"

var failures: int = 0
var edits: Array = []   # [centre, maker]
var items


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)
	else:
		print("ok ", what)


# A 1 m bump round x = 0, so a road digs and fills there.
func _ground(x: float, _z: float) -> float:
	return 11.0 if absf(x) < 1.0 else 10.0


func _road_patches(z: float) -> Array:
	var out: Array = []

	for id in items._items:
		var it: Dictionary = items._items[id]

		if it.has("struct") and str(it["struct"].get("kind", "")) == "path_patch" and absf((it["pos"] as Vector3).z - z) < 1.0:
			out.append(it)

	return out


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	check(ItemsScript.town_number("town_3") == 3 and ItemsScript.town_number("town:town_12") == 12, "town_number reads a town id and a snare's town owner")
	check(ItemsScript.town_number("player0001") == 0 and ItemsScript.town_number("town_") == 0 and ItemsScript.town_number("hire:town_2") == 0, "town_number is 0 for any other key")

	items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = _ground
	items.dig_ground = func(at: Vector3, _r: float): edits.append([at, items.ground_maker])
	items.fill_ground = func(at: Vector3, _r: float, _soil: int): edits.append([at, items.ground_maker])
	items.setup(ItemTableScript.load_default(), DIR)

	# A town's road.
	var seg: Dictionary = {"a": Vector3(-20.0, 10.0, 0.0), "b": Vector3(20.0, 10.0, 0.0), "n": 41}

	for i in 41:
		for k in 6:
			if items.with_town_maker("town_2", func() -> bool: return items.crew_road_station(seg, i, 3)):
				break

	check(not edits.is_empty() and edits.all(func(e): return int(e[1]) == 2), "a town road's digs and fills carry its number (%d edits)" % edits.size())
	check(items.ground_maker == 0, "ground_maker is 0 again after the town's step")
	var town_patches: Array = _road_patches(0.0)
	check(not town_patches.is_empty() and town_patches.all(func(it): return str(it["struct"].get("owner", "")) == "town_2" and bool(it["struct"].get("road", false))), "a town road's patches are the town's (%d)" % town_patches.size())
	check(items.crew_built_near(Vector3(0.0, 10.0, 0.0), 3.0, "town_2"), "the town's own road still keeps its fields off")

	# The same road with no town: the player's rule, no maker, no owner.
	edits.clear()
	var free: Dictionary = {"a": Vector3(-20.0, 10.0, 40.0), "b": Vector3(20.0, 10.0, 40.0), "n": 41}

	for i in 41:
		for k in 6:
			if items.crew_road_station(free, i, 3):
				break

	check(not edits.is_empty() and edits.all(func(e): return int(e[1]) == 0), "a road with no town saves maker 0 (%d edits)" % edits.size())
	var free_patches: Array = _road_patches(40.0)
	check(not free_patches.is_empty() and free_patches.all(func(it): return not it["struct"].has("owner")), "and its patches have no owner (%d)" % free_patches.size())

	# The drop-off mark.
	if items.table.number_of("town_dropoff") > 0:
		var mark: int = items.crew_place_mark("town_dropoff", Vector3(60.0, 0.0, 60.0), 0.0, "town_2")
		check(mark >= 0 and str(items._items[mark]["struct"].get("owner", "")) == "town_2", "the drop-off mark is the town's")
	else:
		check(false, "setup: structures.json has town_dropoff")

	_ground_ops_removal()
	_remove_aborts()
	_store_removal()
	_world_rows()
	_settle()
	_press()
	_town_record()
	print("town reset: %d failures" % failures)
	quit(1 if failures > 0 else 0)


# Slice 2: the log without town 1's edits (plan 4.5 steps 2 and 4).
func _ground_ops_removal() -> void:
	var path: String = DIR + "/ops_digs.dat"
	var ops = GroundOps.new()
	check(ops.open(path) == "", "setup: a fresh log opens")
	var makers: Array = [0, 1, 2, 1, 0, 1]

	for n in makers.size():
		ops.add(GroundOps.KIND_FILL, 3, Vector3(float(n) * 20.0, 10.0, 0.0), 1.0, int(makers[n]))   # fills: never coalesced

	var near_player: Vector3 = Vector3(100.0, 10.0, 0.0)   # edit 5 (town 1) lies under a player's piece
	var keep: Callable = func(centre: Vector3, radius: float) -> bool: return centre.distance_to(near_player) <= radius + 1.0
	check(ops.plan_removal(GroundOps.MAKER_NONE, Callable()).is_empty(), "plan_removal never takes maker 0 (players and old edits)")
	var plan: PackedInt32Array = ops.plan_removal(1, keep)
	check(plan == PackedInt32Array([1, 3]), "plan_removal takes town 1's edits and keeps the one under the player's piece (%s)" % str(plan))
	var whole: int = FileAccess.get_file_as_bytes(path).size()
	check(ops.remove(plan, "town_1_7") == "", "remove() takes them out")
	check(ops.count == 4 and [ops.maker_of(0), ops.maker_of(1), ops.maker_of(2), ops.maker_of(3)] == [0, 2, 0, 1], "the kept edits keep their order and makers")
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	var head: int = GroundOps.MAGIC.length()
	check(bytes.size() == head + 4 * GroundOps.RECORD_BYTES and range(4).all(func(at): return bytes.decode_u32(head + at * GroundOps.RECORD_BYTES) == at), "each kept record's seq is its new position")
	check(is_equal_approx(bytes.decode_float(head + 1 * GroundOps.RECORD_BYTES + 8), 40.0), "the second kept record is the town 2 edit")
	check(FileAccess.get_file_as_bytes(path + ".before_reset_town_1_7").size() == whole, "the whole old log is kept beside it")
	check(not FileAccess.file_exists(path + ".tmp"), "no .tmp is left")
	check(ops.ops_in(Vector3i(1, 0, 0)) == 0 and ops.ops_in(Vector3i(2, 0, 0)) == 1, "the block lists follow (edit 1 at x 20 gone, edit 2 at x 40 kept)")
	ops.add(GroundOps.KIND_DIG, 0, Vector3(300.0, 10.0, 0.0), 1.0, 0)
	var again = GroundOps.new()
	check(again.open(path) == "" and again.count == 5 and again.maker_of(3) == 1, "the log reopens with the kept edits and the next one appended")
	var crash = GroundOps.new()
	check(crash.open(path, 7) == "" and crash.count == 5 and crash.dropped.is_empty(), "a stop after the swap (header 7 over a log of 5) keeps every record")


# Slice 2: the world rows of a town (plan 4.3 part 3).
func _add(entry: Dictionary) -> int:
	var id: int = items._next_id
	items._items[id] = entry
	items._next_id += 1

	if entry.has("struct"):
		items._grid_add(id, entry)
	else:
		items._zone_add(id)

	return id


func _world_rows() -> void:
	var chest: int = items.table.number_of("chest")
	var stone: int = items.table.number_of("stone")
	var town_piece: int = _add({"number": chest, "count": 1, "pos": Vector3(80.0, 10.0, 80.0), "left": 1.0e9, "struct": {"kind": "chest", "yaw": 0.0, "owner": "town_2", "uid": 9901}})
	var snare: int = _add({"number": chest, "count": 1, "pos": Vector3(84.0, 10.0, 80.0), "left": 1.0e9, "struct": {"kind": "chest", "yaw": 0.0, "owner": "town:town_2"}})
	var other_town: int = _add({"number": chest, "count": 1, "pos": Vector3(88.0, 10.0, 80.0), "left": 1.0e9, "struct": {"kind": "chest", "yaw": 0.0, "owner": "town_3"}})
	var player_piece: int = _add({"number": chest, "count": 1, "pos": Vector3(92.0, 10.0, 80.0), "left": 1.0e9, "struct": {"kind": "chest", "yaw": 0.0, "owner": "player0001"}})
	var town_pile: int = _add({"number": stone, "count": 4, "pos": Vector3(80.0, 10.0, 84.0), "left": 1.0e9, "by": "town_2"})
	var player_pile: int = _add({"number": stone, "count": 4, "pos": Vector3(84.0, 10.0, 84.0), "left": 1.0e9, "by": "player0001"})
	var tree: int = _add({"number": stone, "count": 1, "pos": Vector3(88.0, 10.0, 84.0), "left": 1.0e9, "by": "town_2", "tree": {}})   # a tree or stump is never the town's to take
	items._chests[9901] = null   # the town piece's store (the value is not read: the row goes with it)
	var patches: int = _road_patches(0.0).size()
	var free_patches: int = _road_patches(40.0).size()
	var size: int = items._items.size()
	var counts: Dictionary = items.town_reset_rows("town_2", false)
	check(items._items.size() == size, "a count changes nothing")
	check(int(counts["structures"]) == 2 and int(counts["patches"]) == patches and int(counts["marks"]) == 1 and int(counts["piles"]) >= 1 and int(counts["player_pieces"]) == 1, "the count: 2 pieces, %d road patches, the mark, the piles, 1 player piece kept (%s)" % [patches, str(counts)])
	var keep: Callable = items.player_pieces_keep()
	check(keep.call(Vector3(92.0, 9.0, 80.0), 0.5) and not keep.call(Vector3(80.0, 9.0, 80.0), 0.5), "player_pieces_keep holds the ground by a player's piece, not by a town's")
	check(keep.call(Vector3(93.8, 10.0, 80.0), 0.5) and keep.call(Vector3(92.0, 4.0, 80.0), 0.5) and not keep.call(Vector3(94.5, 10.0, 80.0), 0.5), "it reaches 1 m past the piece's footprint across the ground, at any depth, and no further")
	var unowned_piece: int = _add({"number": chest, "count": 1, "pos": Vector3(60.0, 10.0, 140.0), "left": 1.0e9, "struct": {"kind": "chest", "yaw": 0.0}})
	var unowned_keep: Callable = items.player_pieces_keep()
	check(unowned_keep.call(Vector3(60.0, 9.0, 140.0), 0.5), "a piece with no owner (an old save) counts as a player's: its ground stays")
	check(not unowned_keep.call(Vector3(-20.0, 9.0, 40.0), 0.5), "an unowned road patch keeps no town ground")
	var old_mark: int = _add({"number": chest, "count": 1, "pos": Vector3(60.0, 10.0, 170.0), "left": 1.0e9, "struct": {"kind": "town_dropoff", "yaw": 0.0}})
	var camp_piece: int = _add({"number": chest, "count": 1, "pos": Vector3(60.0, 10.0, 200.0), "left": 1.0e9, "world": true, "struct": {"kind": "chest", "yaw": 0.0}})
	var mark_keep: Callable = items.player_pieces_keep()
	check(not mark_keep.call(Vector3(60.0, 9.0, 170.0), 0.5) and not mark_keep.call(Vector3(60.0, 9.0, 200.0), 0.5), "an unowned drop-off mark (before S1) and a piece the server laid keep no town ground")
	items._items.erase(old_mark)
	items._items.erase(camp_piece)
	items.town_reset_rows("town_2")
	check(not items._items.has(town_piece) and not items._items.has(snare) and not items._items.has(town_pile), "the town's piece, snare and pile are gone")
	check(items._items.values().filter(func(it): return str(it.get("by", "")) == "town_2" and not it.has("tree")).is_empty(), "no pile the town laid is left")
	check(_road_patches(0.0).is_empty(), "the town's road patches are gone")
	check(items._items.values().filter(func(it): return it.has("struct") and str(it["struct"]["kind"]) == "town_dropoff").is_empty(), "the town's mark is gone")
	check(items._items.has(other_town) and items._items.has(player_piece) and items._items.has(player_pile) and items._items.has(tree) and items._items.has(unowned_piece), "town_3's piece, the unowned piece, the player's piece and pile and the tree stay")
	check(_road_patches(40.0).size() == free_patches, "the road with no owner stays")
	check(not items._chests.has(9901), "the town piece's store goes with it")


# Slice 2: who may press, and the second press (plan 4.6).
func _press() -> void:
	var said: Array = []
	var resets: Array = []
	var town: Array = ["town_2"]
	items.send_notice = func(p, t): said.append([p, t])
	items.admin_ok = func(peer: int) -> bool: return peer == 1
	items.town_reset_find = func(_pos: Vector3) -> Dictionary: return {"id": town[0], "name": "Riverford"}
	items.town_reset_preview = func(_id: String) -> String: return "It takes 3 ground edits."
	items.reset_town = func(id: String) -> String:
		resets.append(id)
		return ""
	items.peer_connected_hello(1, "townresetadmin")
	items.peer_connected_hello(2, "townresetplayer")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	items.report_position(2, Vector3(0.0, 10.0, 0.0))
	items.town_reset_find = func(_pos: Vector3) -> Dictionary: return {}
	items.action(1, Net.ACT_TOWN_RESET, 0, 0, 0, Vector3.ZERO)
	check(resets.is_empty() and said.any(func(r): return int(r[0]) == 1 and str(r[1]).contains("Stand inside a town's land")), "outside every town's land the press is refused")
	items.town_reset_find = func(_pos: Vector3) -> Dictionary: return {"id": town[0], "name": "Riverford"}
	items.action(2, Net.ACT_TOWN_RESET, 0, 0, 0, Vector3.ZERO)
	items.action(2, Net.ACT_TOWN_RESET, 0, 0, 0, Vector3.ZERO)
	check(resets.is_empty() and said.any(func(r): return int(r[0]) == 2 and str(r[1]).contains("for admins")), "a player cannot reset a town")
	items.action(1, Net.ACT_TOWN_RESET, 0, 0, 0, Vector3.ZERO)
	check(resets.is_empty() and said.any(func(r): return int(r[0]) == 1 and str(r[1]).contains("Riverford") and str(r[1]).contains("Older ground and roads of this town stay")), "the first press only asks, and says the older ground and roads stay")
	town[0] = "town_3"
	items.action(1, Net.ACT_TOWN_RESET, 0, 0, 0, Vector3.ZERO)
	check(resets.is_empty(), "a second press for another town only asks again")
	items.action(1, Net.ACT_TOWN_RESET, 0, 0, 0, Vector3.ZERO)
	check(resets == ["town_3"], "the same press again resets that town")
	items.action(1, Net.ACT_TOWN_RESET, 0, 0, 0, Vector3.ZERO)
	items._town_reset_asked[1][1] = 0   # the 60 s are over
	items.action(1, Net.ACT_TOWN_RESET, 0, 0, 0, Vector3.ZERO)
	check(resets.size() == 1, "a press after the time only asks again")


# Slice 2: the town record (plan 4.4).
func _town_record() -> void:
	var dir: String = DIR + "/town"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var town = TownScript.new()
	town.game_seconds = func(): return 5000.0
	town.setup(dir)
	var a: Dictionary = {"id": "town_1", "name": "Riverford", "x": 10.0, "z": 20.0, "reserve_m": 1500.0, "radius_m": 200.0, "founded_by": "char_1", "founded_s": 0.0,
		"funds_copper": 7, "hall": {"x": 12.0, "z": 22.0}, "staff": ["npc_a", "npc_h"], "paid_day": 0, "log": [], "hire_credit": {"char_4": 9}, "hire_piles": [[1, "hire:char_4"]], "board": {"jobs": [{"takers": ["char_5", "char_6"]}]}}
	var b: Dictionary = {"id": "town_2", "name": "Lakeside", "x": 5000.0, "z": 0.0, "reserve_m": 1500.0, "radius_m": 200.0, "founded_by": "char_9", "staff": ["npc_b"], "log": []}
	town.towns = [a, b]
	town.staff = {"npc_a": {"id": "npc_a", "town": "town_1", "role": "worker"}, "npc_b": {"id": "npc_b", "town": "town_2", "role": "worker"},
		"npc_h": {"id": "npc_h", "town": "town_1", "role": "worker", "hired": {"kind": "cut", "key": "char_4", "paid": 30, "cut": 0, "ordered": 10, "since": 5000.0}}}
	var hired_rec: Dictionary = town.staff["npc_h"]
	check(town.town_on_land(Vector3(900.0, 0.0, 20.0)).get("id", "") == "town_1" and town.town_on_land(Vector3(9000.0, 0.0, 0.0)).is_empty(), "town_on_land finds the town whose reserve holds the point")
	check(town.reset_said("town_1").contains("2 staff") and town.reset_said("town_1").contains("2 players"), "the first press counts the staff and the players with open board orders")
	check(town.reset_one("town_1") == "", "reset_one resets the town")
	var fresh: Dictionary = town.town_of("town_1")
	check(str(fresh["name"]) == "Riverford" and float(fresh["x"]) == 10.0 and float(fresh["z"]) == 20.0 and float(fresh["reserve_m"]) == 1500.0 and str(fresh["founded_by"]) == "char_1", "it keeps its id, name, flag, land and founder")
	check(fresh["hall"] == null and int(fresh["funds_copper"]) == town.start_funds() and not fresh.has("board"), "its hall, funds and board orders are fresh")
	check(not hired_rec.has("hired") and int((fresh.get("hire_credit", {}) as Dictionary).get("char_4", 0)) == 16, "the hired worker's contract ended first: the 7 copper the town had of the 30 owed join the 9 it still owes (%s)" % str(fresh.get("hire_credit", {})))
	check(fresh.get("hire_piles", []) == [[1, "hire:char_4"]], "the hirers' kept piles stay")
	check(not town.staff.has("npc_a") and town.staff.has("npc_b") and town.town_of("town_2")["staff"] == ["npc_b"], "its staff go; the other town's stay")
	check((fresh["staff"] as Array).all(func(id): return str(town.staff.get(str(id), {}).get("role", "")) == "manager") and (fresh["staff"] as Array).size() == 1, "the manager is hired again")
	check(Array(DirAccess.get_files_at(dir)).any(func(f): return str(f).begins_with("town.json.before_reset_town_1_")), "the old record is kept beside town.json")


# remove()'s stops: nothing changed when the old log cannot be kept or the .tmp cannot be written (a folder in the way stands for a full disk).
func _remove_aborts() -> void:
	var path: String = DIR + "/abort_digs.dat"
	var ops = GroundOps.new()
	ops.open(path)

	for n in 3:
		ops.add(GroundOps.KIND_FILL, 3, Vector3(float(n) * 20.0, 10.0, 0.0), 1.0, 1)

	var whole: PackedByteArray = FileAccess.get_file_as_bytes(path)
	DirAccess.make_dir_recursive_absolute(path + ".before_reset_bad")
	check(ops.remove(PackedInt32Array([1]), "bad") != "" and ops.count == 3 and FileAccess.get_file_as_bytes(path) == whole, "the old log cannot be kept: nothing changes")
	DirAccess.remove_absolute(path + ".before_reset_bad")
	DirAccess.make_dir_recursive_absolute(path + ".tmp")
	check(ops.remove(PackedInt32Array([1]), "tmp") != "" and ops.count == 3 and FileAccess.get_file_as_bytes(path) == whole, "the .tmp cannot be written: nothing changes")
	DirAccess.remove_absolute(path + ".tmp")
	ops.add(GroundOps.KIND_FILL, 3, Vector3(80.0, 10.0, 0.0), 1.0, 0)
	var reopened = GroundOps.new()
	check(reopened.open(path) == "" and reopened.count == 4, "and the log still appends")


# The store's side: tiles bumped, the log filed again, revisions written (a 100 m tile world, as test_edits_since_index).
class TileWorld:
	extends RefCounted

	func tile_of(x: float, z: float) -> Vector2i:
		return Vector2i(int(floor(x / 100.0)), int(floor(z / 100.0)))


func _store_removal() -> void:
	var dir: String = DIR + "/store"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var store = BlockStore.new()
	store.generator = TileWorld.new()
	store.settle_enabled = false
	store._store_dir = dir
	store.ops.open(ProjectSettings.globalize_path(dir) + "/digs.dat")
	check(store._open_settle() == "" and FileAccess.file_exists(dir + "/settled_g0.idx"), "setup: the settled copies open")
	store._load_revisions(dir + "/revisions.json")
	store.fill_sphere(Vector3(50.0, 10.0, 50.0), 1.0, 3, 0)    # a player's, tile 0,0
	store.fill_sphere(Vector3(250.0, 10.0, 50.0), 1.0, 3, 1)   # town 1's, tile 2,0
	store.fill_sphere(Vector3(255.0, 10.0, 50.0), 1.0, 3, 1)
	store.edits_since(Vector2i(2, 0), 1)   # files the log
	var player_rev: int = store.revision_of(Vector2i(0, 0))
	var town_rev: int = store.revision_of(Vector2i(2, 0))
	var plan: PackedInt32Array = store.town_edit_plan(1, Callable())
	check(store.remove_town_edits(plan, "town_1_1") == "" and store.ops.count == 1, "remove_town_edits takes the town's two edits")
	check(store.revision_of(Vector2i(2, 0)) == town_rev + BlockStore.CATCH_UP_MAX + 1 and store.revision_of(Vector2i(0, 0)) == player_rev, "the town's tile jumps past CATCH_UP_MAX once; the player's tile does not move")
	check(store._tile_edits_upto == 0, "the log is filed again")
	check(store._generation == 0 and not FileAccess.file_exists(dir + "/generated_generation.txt"), "the generated-ground cache and its generation stay")
	check(store._settle_round == 2 and FileAccess.get_file_as_string(dir + "/settled_round.txt").strip_edges() == "2" and FileAccess.file_exists(dir + "/settled_g0_r2.idx") and not FileAccess.file_exists(dir + "/settled_g0.idx"), "the settled copies are dropped before and after the swap and start under a new name (round 2)")
	var restarted = BlockStore.new()
	restarted._store_dir = dir
	restarted._load_settle_round()
	check(restarted._settled_name() == "settled_g0_r2", "a restart opens the settled copies of round 2 (%s)" % restarted._settled_name())
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir + "/revisions.json"))
	check(typeof(saved) == TYPE_DICTIONARY and int(saved.get(BlockStore.OPS_KEY, -1)) == 1 and int(saved.get("2,0", 0)) == store.revision_of(Vector2i(2, 0)), "revisions.json holds the bump and \"_ops\" = the new count")
	check(bool(store.edits_since(Vector2i(2, 0), town_rev)["whole"]), "a client's old copy of the town's tile is dropped whole")


# Slice 2: goods on removed town ground (plan 4.5 step 6). The ground here is flat at 10 m: the fill and the dig are already gone from it.
func _settle() -> void:
	var stone: int = items.table.number_of("stone")
	var on_fill: int = _add({"number": stone, "count": 3, "pos": Vector3(120.0, 12.0, 120.0), "left": 1.0e9})
	var in_dig: int = _add({"number": stone, "count": 3, "pos": Vector3(140.0, 8.0, 120.0), "left": 1.0e9})
	items.floor_below = func(_p: Vector3) -> float: return 10.0   # as terrain_server _floor_below on flat ground at 10 m
	items.settle_after_reset([[GroundOps.KIND_FILL, Vector3(120.0, 10.5, 120.0), 1.5], [GroundOps.KIND_DIG, Vector3(140.0, 9.0, 120.0), 1.5]])
	var down: float = (items._items[on_fill]["pos"] as Vector3).y
	var up: float = (items._items[in_dig]["pos"] as Vector3).y
	items.floor_below = Callable()
	check(absf(down - 10.0) < 0.3, "a pile on a removed town fill comes down onto the ground (y %.2f)" % down)
	check(absf(up - 10.0) < 0.3, "a pile in a removed town dig comes up onto the ground (y %.2f)" % up)
