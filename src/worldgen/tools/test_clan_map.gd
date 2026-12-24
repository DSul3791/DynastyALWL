extends SceneTree

# The Clan map on the wall (QA #211, R-MAP-CLAN-WALL; plan design/CLAN_MAP_PLAN.md), on the real ServerMap and ClanMap: a member adds their
# map (the higher Mapping skill wins, marks join once, 1 Charcoal); no Charcoal or no ground: refused, nothing changed; a stranger is told
# whose it is and can do nothing; copy makes one map book page, copy again replaces it; a full book refuses; the 101st mark drops the oldest;
# out of reach: nothing; a frame gone at the start loses its wall map; the wall map is saved and loaded.
#   godot --headless --path . --script res://src/worldgen/tools/test_clan_map.gd

const MapScript := preload("res://src/stream/server_map.gd")
const ClanMapScript := preload("res://src/stream/clan_map.gd")
const Net := preload("res://src/stream/terrain_net.gd")

var failures: int = 0
var said: Array = []        # [peer, page id, name, text, choices, ends]
var charcoal: Dictionary = {1: 2, 2: 5, 3: 0}


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _own(map, key: String, q: int, pins: Array) -> void:
	var rec: Dictionary = map._record(key)
	rec["blocks"] = {Vector2i(0, 0): {"cells": {0: [q, 10, 0, 0], 1: [q, 11, 0, 0]}, "ver": 1, "water_ok": true, "marks": {}, "paths": {}}}
	rec["pins"] = pins
	rec["pin_next"] = pins.size() + 1


func _press(cm, peer: int, choice: int) -> Array:
	said.clear()
	cm._last.erase(peer)   # the pace check: each test press is a fresh one
	cm.talk(peer, "clanmap:7", choice)
	return said.back() if not said.is_empty() else []


func _init() -> void:
	var dir: String = "user://test_clan_map"
	DirAccess.make_dir_recursive_absolute(dir.path_join("maps"))

	for f in DirAccess.get_files_at(dir.path_join("maps")):
		DirAccess.remove_absolute(dir.path_join("maps").path_join(f))

	var map = MapScript.new()
	map.setup(dir)
	var keys: Dictionary = {1: "ann", 2: "bob", 3: "cid"}   # ann owns the frame; bob is her clan mate; cid is a stranger
	map.key_of = func(p): return keys.get(p, "")
	var cm = ClanMapScript.new()
	cm.map = map
	var frames: Dictionary = {7: {"pos": Vector3(0.0, 0.0, 0.0), "owner": "ann"}}
	cm.frame_of = func(id): return frames.get(id, {})
	cm.key_of = func(p): return keys.get(p, "")
	var spots: Dictionary = {1: Vector3(1.0, 0.0, 0.0), 2: Vector3(0.0, 0.0, 2.0), 3: Vector3(1.0, 0.0, 1.0)}
	cm.position_of = func(p): return spots.get(p, null)
	cm.same_side = func(owner, key): return owner == key or (owner in ["ann", "bob"] and key in ["ann", "bob"])
	cm.clan_name = func(key): return "Oakhands" if key in ["ann", "bob"] else ""
	cm.take_charcoal = func(p):
		if int(charcoal.get(p, 0)) < 1:
			return false
		charcoal[p] = int(charcoal[p]) - 1
		return true
	cm.send_say = func(p, id, name, text, _v, choices, ends): said.append([p, id, name, text, Array(choices), ends])

	var opened: Array = []   # [peer, wall id] of each Look closely
	cm.open_view = func(p, id, title): opened.append([p, id, title])

	# The page: a member sees the choices, a stranger only Look closely and Leave.
	var line: Array = _press(cm, 2, -1)
	check(line.size() == 6 and str(line[2]) == "The Oakhands clan map" and (line[4] as Array) == ["Add my map (1 Charcoal)", "Copy the clan map", "Look closely", "Leave"], "a member gets Add, Copy, Look closely, Leave (%s)" % str(line))
	line = _press(cm, 3, -1)
	check((line[4] as Array) == ["Look closely", "Leave"] and str(line[3]).contains("belongs to its clan"), "a stranger is told whose it is, and may look (%s)" % str(line))
	line = _press(cm, 3, 1)
	check(bool(line[5]) and opened.is_empty(), "the stranger's Leave ends the page")
	line = _press(cm, 3, 0)
	check(bool(line[5]) and opened == [[3, 7, "The Oakhands clan map"]], "Look closely: the page ends and the Map opens on wall map 7 (%s)" % str(opened))
	line = _press(cm, 2, 3)
	check(bool(line[5]) and opened.size() == 1, "a member's Leave is the 4th choice")
	charcoal[3] = 3
	_own(map, "cid", 90, [])

	for c in [0, 1, 5]:
		_press(cm, 3, c)

	check(map._record("wall:7").get("blocks", {}).is_empty() and int(charcoal[3]) == 3, "a stranger can't add or copy with any choice, nothing taken")

	# Add: no ground; then Ann's rough map; then Bob's sharper one wins; marks join once.
	line = _press(cm, 1, 0)
	check(str(line[3]).contains("not mapped") and int(charcoal[1]) == 2, "no ground: refused, no Charcoal taken")
	_own(map, "ann", 10, [[1, 5.0, 5.0, "Bear den"]])
	_press(cm, 1, 0)
	var wall: Dictionary = map._record("wall:7")
	check(int(wall["blocks"][Vector2i(0, 0)]["cells"][0][0]) == 10 and int(charcoal[1]) == 1 and (wall["pins"] as Array).size() == 1, "Ann adds: her cells and mark, 1 Charcoal")
	_press(cm, 1, 0)
	check((wall["pins"] as Array).size() == 1 and int(charcoal[1]) == 0, "added again: the mark is not doubled")
	line = _press(cm, 1, 0)
	check(str(line[3]).contains("Charcoal") and int(charcoal[1]) == 0, "no Charcoal: refused")
	_own(map, "bob", 60, [[1, 5.0, 5.0, "Bear den"], [2, 9.0, 9.0, "Ford"]])
	_press(cm, 2, 0)
	check(int(wall["blocks"][Vector2i(0, 0)]["cells"][0][0]) == 60 and (wall["pins"] as Array).size() == 2, "Bob's sharper drawing wins; his new mark joins")
	_own(map, "ann", 10, [])
	charcoal[1] = 1
	_press(cm, 1, 0)
	check(int(wall["blocks"][Vector2i(0, 0)]["cells"][0][0]) == 60 and int(charcoal[1]) == 0, "Ann's rougher drawing never replaces Bob's better one")

	# Copy: one page; again replaces it; a full book refuses.
	line = _press(cm, 1, 1)
	var pages: Array = map._record("ann").get("pages", [])
	check(pages.size() == 1 and str(pages[0][2]) == "wall:7" and str(pages[0][1]) == "the Oakhands clan" and str(line[3]).contains("map book"), "copy: a page of the map book (%s)" % str(pages))
	var first: String = str(pages[0][0])
	check(int(map._record("drawn:" + first)["blocks"][Vector2i(0, 0)]["cells"][0][0]) == 60 and (map._record("drawn:" + first)["pins"] as Array).size() == 2, "the page is the wall map as it was")
	_press(cm, 1, 1)
	pages = map._record("ann")["pages"]
	check(pages.size() == 1 and str(pages[0][0]) != first and not map._records.has("drawn:" + first), "copy again: the same page, a fresh copy, the old one gone")
	wall["blocks"][Vector2i(0, 0)]["cells"][1] = [99, 1, 0, 0]
	check(int(map._record("drawn:" + str(pages[0][0]))["blocks"][Vector2i(0, 0)]["cells"][1][0]) == 60, "a copy is a snapshot: a later wall change is not in it")
	var bob_rec: Dictionary = map._record("bob")
	bob_rec["pages"] = []

	for i in range(int(map.cfg.get("pages_max", 8))):
		bob_rec["pages"].append(["x%d" % i, "someone"])

	line = _press(cm, 2, 1)
	check(str(line[3]).contains("full") and (bob_rec["pages"] as Array).size() == int(map.cfg.get("pages_max", 8)), "a full map book refuses the copy")

	# The sheet holds wall_pins_max marks: the oldest gives way.
	var many: Array = []

	for i in range(int(map.cfg.get("wall_pins_max", 100)) + 1):
		many.append([i + 1, float(100 + i), 0.0, "m%d" % i])

	_own(map, "bob", 60, many)
	_press(cm, 2, 0)
	check((wall["pins"] as Array).size() == int(map.cfg.get("wall_pins_max", 100)) and str(wall["pins"].back()[3]) == "m100", "a full sheet: the oldest marks fall off")

	# Out of reach, a frame that is not a Clan map: nothing.
	spots[2] = Vector3(10.0, 0.0, 0.0)
	check(_press(cm, 2, -1).is_empty(), "out of reach: no page")
	spots[2] = Vector3(0.0, 0.0, 2.0)
	said.clear()
	cm.talk(2, "clanmap:8", -1)
	check(said.is_empty(), "no Clan map there: no page")

	# Saved and loaded; a frame gone at the start loses its wall map.
	map.save()
	var again = MapScript.new()
	again.setup(dir)
	check(int(again._record("wall:7")["blocks"][Vector2i(0, 0)]["cells"][0][0]) == 60, "the wall map is saved and loaded")
	var kept: Array = again._record("ann").get("pages", [])
	check(kept.size() == 1 and (kept[0] as Array).size() == 3 and str(kept[0][2]) == "wall:7" and str(kept[0][0]) == str(pages[0][0]), "the copied page keeps its wall after a save and load (%s)" % str(kept))
	var ok_again: String = again.wall_copy(1, "ann", 7, "the Oakhands clan")
	check(ok_again == "" and (again._record("ann")["pages"] as Array).size() == 1, "after a load, copy again still replaces the page (%s)" % ok_again)
	again._records.clear()
	again.prune_walls(func(_id): return false)
	check(again._record("wall:7").get("blocks", {}).is_empty(), "the frame is gone: its wall map goes too")

	# Slice 2: what a player near the frame is sent (the picture and Look closely).
	var dir2: String = "user://test_clan_map_view"
	DirAccess.make_dir_recursive_absolute(dir2.path_join("maps"))

	for f in DirAccess.get_files_at(dir2.path_join("maps")):
		DirAccess.remove_absolute(dir2.path_join("maps").path_join(f))

	var view = MapScript.new()
	view.setup(dir2)
	view.cfg["send_per_pass"] = 1
	var far: Dictionary = view._record("ann")
	_own(view, "ann", 40, [[1, 5.0, 5.0, "Camp"]])
	far["blocks"][Vector2i(1, 0)] = {"cells": {0: [40, 12, 0, 0]}, "ver": 1, "water_ok": true, "marks": {}, "paths": {}}
	view.wall_add("ann", 9)
	check(view.wall_ids() == [9], "the frame with a wall map is listed (%s)" % str(view.wall_ids()))
	var got: Array = view.wall_updates_for(4, 9)
	check(got.size() == 1 and str(got[0][0]) == "block" and str(got[0][1]) == "wall:9", "send_per_pass 1: one block a call (%s)" % str(got))
	got = view.wall_updates_for(4, 9)
	check(got.size() == 1 and str(got[0][0]) == "block", "the next call: the other block")
	got = view.wall_updates_for(4, 9)
	check(got.size() == 1 and str(got[0][0]) == "pins" and int(got[0][1]) == 9 and (got[0][2] as Array).size() == 1 and str(got[0][2][0][3]) == "Camp", "then the marks (%s)" % str(got))
	check(view.wall_updates_for(4, 9).is_empty(), "nothing changed: nothing sent")
	_own(view, "bob", 80, [])
	view.wall_add("bob", 9)
	got = view.wall_updates_for(4, 9)
	check(got.size() == 1 and int(got[0][2]) == 0 and int(got[0][3]) == 0, "an add changes block 0,0: only it is sent again (%s)" % str(got))
	got = view.wall_updates_for(4, 9)
	check(got.size() == 1 and str(got[0][0]) == "pins", "and the marks again, the wall changed")
	check(view.wall_updates_for(5, 9).size() == 1, "another player gets it all from the start")
	view.forget_peer(4)
	check(view.wall_updates_for(4, 9).size() == 1, "a new connection gets it all again")
	view.cfg["send_per_pass"] = 4
	view.wall_updates_for(4, 9)
	view.wall_updates_for(4, 9)
	view.wall_add("ann", 9)
	got = view.wall_updates_for(4, 9)
	check(got.size() == 1 and str(got[0][0]) == "pins", "an add with nothing new: no block sent again, only the marks (%s)" % str(got))
	view.wall_forget(4, 9)
	check(view.wall_updates_for(4, 9).filter(func(r): return str(r[0]) == "block").size() == 2, "wall_forget: the player far away gets every block again when back")
	view.wall_forget(77, 9)   # a peer never sent anything: no fault
	view.cfg["send_per_pass"] = 1

	# A wall copy page that is merged or taken out leaves no drawn copy behind.
	view.cfg["send_per_pass"] = 4
	check(view.wall_copy(1, "ann", 9, "the Oakhands clan") == "", "ann copies wall map 9")
	var copy_id: String = str(view._record("ann")["pages"][0][0])
	check(view._records.has("drawn:" + copy_id), "the copy exists")
	view._page_act(1, "ann", Net.MAP_DROP, 1, 0.0, 0.0)
	check(not view._records.has("drawn:" + copy_id) and (view._record("ann")["pages"] as Array).is_empty(), "taken out: the copy is gone")
	view.wall_copy(1, "ann", 9, "the Oakhands clan")
	copy_id = str(view._record("ann")["pages"][0][0])
	view._page_act(1, "ann", Net.MAP_MERGE, 1, 0.0, 0.0)
	check(not view._records.has("drawn:" + copy_id), "merged: the copy is gone")

	# Taken down in the session: the record, the list and the sent notes go.
	view.wall_updates_for(6, 9)
	view.wall_drop(9)
	check(view.wall_ids().is_empty() and view.wall_updates_for(6, 9).is_empty() and not (view._walls_sent.get(6, {}) as Dictionary).keys().any(func(k): return str(k).begins_with("9")), "wall_drop: no wall map, nothing to send, no sent notes")

	print("test_clan_map: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(0 if failures == 0 else 1)
