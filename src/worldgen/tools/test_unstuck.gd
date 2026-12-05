extends SceneTree

# Unstuck and no walling in (Dave 5 Dec 2026, R-PLAYER-UNSTUCK, R-BUILD-NO-WALL-IN; src/stream/walk_out.gd, ServerItems.unstuck and
# _would_shut_in): /unstuck is refused on open ground, inside a house with a door and beside a low step; a player shut in by walls or a cliff
# pit is set down outside, never inside the closed house beside them; the last wall of a ring round a stranger is refused, round a clan mate
# or round nobody it goes up; "/unstuck" in chat reaches the server and is never said aloud.
#   godot --headless --path . --script res://src/worldgen/tools/test_unstuck.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const WalkOut := preload("res://src/stream/walk_out.gd")
const ClansScript := preload("res://src/stream/server_clans.gd")

var failures: int = 0
var said: Array = []
var moved: Array = []   # [peer, cause, Vector3]


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


# A wall 2 m long, 0.25 thick, as structure_grid keeps it.
func wall(x: float, z: float, yaw_deg: float, door: bool = false) -> Dictionary:
	var t: float = deg_to_rad(yaw_deg)
	return {"x": x, "z": z, "hx": 1.0, "hz": 0.125, "cos": cos(t), "sin": sin(t), "door": door}


# A closed 2 x 2 m square of walls round (x, z); `door_side` 0..3 makes that side a shut door, -1 none.
func box(x: float, z: float, door_side: int = -1) -> Array:
	return [wall(x, z - 1.0, 0.0, door_side == 0), wall(x, z + 1.0, 0.0, door_side == 1), wall(x - 1.0, z, 90.0, door_side == 2), wall(x + 1.0, z, 90.0, door_side == 3)]


func flat(_x: float, _z: float) -> float:
	return 10.0


func _init() -> void:
	# --- the search alone ---
	check(WalkOut.new([], [], flat).gets_out(Vector2(5.0, 5.0)), "open ground: out")
	check(not WalkOut.new(box(0.0, 0.0), [], flat).gets_out(Vector2.ZERO), "inside four walls: shut in")
	check(WalkOut.new(box(0.0, 0.0, 1), [], flat).gets_out(Vector2.ZERO), "a shut door is a way out (anyone may open it)")
	var shut = WalkOut.new(box(0.0, 0.0, 1), [], flat)
	shut.doors_open = false
	check(not shut.gets_out(Vector2.ZERO), "with doors counted shut the same house is closed (where nobody is set down)")
	var three: Array = box(0.0, 0.0)
	three.pop_back()
	check(WalkOut.new(three, [], flat).gets_out(Vector2.ZERO), "three walls: out by the open side")
	var pit: Callable = func(x: float, z: float) -> float: return 0.0 if Vector2(x, z).length() < 2.0 else 10.0
	check(not WalkOut.new([], [], pit).gets_out(Vector2.ZERO), "a pit with 10 m walls: shut in")
	var step: Callable = func(x: float, z: float) -> float: return 9.4 if Vector2(x, z).length() < 2.0 else 10.0
	check(WalkOut.new([], [], step).gets_out(Vector2.ZERO), "a 0.6 m step: out")
	var trees: Array = []

	for k in range(24):
		var a: float = TAU * float(k) / 24.0
		trees.append([cos(a) * 1.5, sin(a) * 1.5, 0.3])

	check(not WalkOut.new([], trees, flat).gets_out(Vector2.ZERO), "a ring of trunks closer than a body: shut in")

	# The way out from a ring beside a closed house: never inside the house, on the side the player came from.
	var rects: Array = box(0.0, 0.0) + box(3.0, 0.0, 3)   # a closed house (door shut) 3 m east
	var search = WalkOut.new(rects, [], flat)
	var always: Callable = func(_p: Vector2) -> bool: return true
	var out: Vector2 = search.way_out(Vector2.ZERO, Vector2(3.0, 0.0), always)
	check(out != Vector2.INF, "a way out is found")
	check(not (absf(out.x - 3.0) < 1.0 and absf(out.y) < 1.0), "never inside the closed house even though the player came from that side (%s)" % str(out))
	check(not (absf(out.x) < 1.0 and absf(out.y) < 1.0), "outside the ring (%s)" % str(out))
	var west: Vector2 = WalkOut.new(box(0.0, 0.0), [], flat).way_out(Vector2.ZERO, Vector2(-10.0, 0.0), always)
	check(west.x < -1.0, "set down on the side the player came from (%s)" % str(west))

	# --- the server ---
	var dir: String = "user://test_unstuck"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.ground_height = func(_x, _z): return 10.0
	items.send_notice = func(_p, text): said.append(text)
	items.send_died = func(p, cause, at): moved.append([p, cause, at])
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "unstuckkey1")
	items.peer_connected_hello(2, "unstuckkey2")
	var here: Vector3 = Vector3(300.0, 10.9, 300.0)
	items.report_position(1, here)
	items.report_position(2, here + Vector3(20.0, 0.0, 0.0))

	items.unstuck(1)
	check(moved.is_empty() and said.size() > 0 and str(said[-1]).begins_with("You are not stuck"), "open ground: refused with words (%s)" % str(said))

	# Walls round player 1, put up by player 2: the fourth is refused, the ring stays open.
	var number: int = items.table.number_of("stone_wall")
	var sides: Array = [[Vector3(0.0, -0.9, -1.0), 0], [Vector3(0.0, -0.9, 1.0), 0], [Vector3(-1.0, -0.9, 0.0), 90]]

	for s in sides:
		var id: int = items._next_id
		items._items[id] = {"number": number, "count": 1, "pos": here + s[0], "left": 1.0e9, "struct": {"kind": "stone_wall", "yaw": float(s[1]), "owner": "unstuckkey2"}}
		items._grid_add(id, items._items[id])
		items._next_id += 1

	var def: Dictionary = items._structures["stone_wall"]
	var last: Vector3 = here + Vector3(1.0, -0.9, 0.0)
	check(items._would_shut_in("unstuckkey2", def, last, 90.0) == 1, "the wall closing a ring round a stranger is refused")
	check(items._would_shut_in("unstuckkey1", def, last, 90.0) == -1, "a player may close a ring round themselves")
	items.same_clan = func(a: String, b: String) -> bool: return a != "" and b != ""
	check(items._would_shut_in("unstuckkey2", def, last, 90.0) == -1, "a clan mate may build round you")
	items.same_clan = Callable()
	items._wall_in_held["unstuckkey2|unstuckkey1"] = items._unix() - 130.0
	check(items._would_shut_in("unstuckkey2", def, last, 90.0) == -1, "one who stays two minutes in another's build no longer holds its last wall")
	items._wall_in_held.clear()
	items.report_position(1, here + Vector3(10.0, 0.0, 0.0))
	check(items._would_shut_in("unstuckkey2", def, last, 90.0) == -1, "nobody inside: the wall goes up")

	# Shut in anyway (the fourth wall stands): unstuck sets the player down outside.
	items.report_position(1, here)
	var id4: int = items._next_id
	items._items[id4] = {"number": number, "count": 1, "pos": last, "left": 1.0e9, "struct": {"kind": "stone_wall", "yaw": 90.0, "owner": "unstuckkey2"}}
	items._grid_add(id4, items._items[id4])
	items._next_id += 1
	said.clear()
	items._unstuck_ask_s.clear()   # the refusal above was under UNSTUCK_ASK_S ago
	items.unstuck(1)
	check(moved.size() == 1 and str(moved[0][1]) == "rescued", "shut in: moved (%s)" % str(said))

	if moved.size() == 1:
		var to: Vector3 = moved[0][2]
		check(Vector2(to.x - here.x, to.z - here.z).length() > 1.0 and Vector2(to.x - here.x, to.z - here.z).length() < 4.0, "set down just outside the ring (%s)" % str(to))
		check(items._peer_pos[1] == to, "the server's own position follows")

	said.clear()
	items.report_position(1, here)
	items._unstuck_ask_s.clear()
	items.unstuck(1)
	check(moved.size() == 1 and str(said[-1]).contains("short while ago"), "a second unstuck within the cooldown does nothing and says to wait")

	# A deep pit beside a closed roofless house on its rim: the house's walls are far over the feet but still count, so the player is
	# never set down inside it. The pit is 2.4 m in radius, 6 m deep, the house just east of it: the first ring on the rim (3 m) has its spot nearest where the player came from inside the house, so this fails if the rim walls are not counted, door shut, and the player came from it.
	items._unstuck_s.clear()
	items._unstuck_ask_s.clear()
	moved.clear()
	var rim: Vector3 = Vector3(600.0, 10.0, 600.0)
	items.ground_height = func(x: float, z: float) -> float: return 4.0 if Vector2(x - rim.x, z - rim.z).length() < 2.4 else 10.0
	var door_n: int = items.table.number_of("stone_wall")

	for s in [[Vector3(3.5, 0.0, -1.0), 0], [Vector3(3.5, 0.0, 1.0), 0], [Vector3(2.5, 0.0, 0.0), 90], [Vector3(4.5, 0.0, 0.0), 90]]:
		var hid: int = items._next_id
		items._items[hid] = {"number": door_n, "count": 1, "pos": rim + s[0], "left": 1.0e9, "struct": {"kind": "stone_wall", "yaw": float(s[1]), "owner": "unstuckkey2"}}
		items._grid_add(hid, items._items[hid])
		items._next_id += 1

	items.report_position(1, rim + Vector3(3.5, 0.9, 0.0))   # inside the house a few seconds ago (the trail)
	items._trail[1] = [[0, rim + Vector3(3.5, 0.9, 0.0)]]
	items.report_position(1, Vector3(rim.x, 4.9, rim.z))
	items.unstuck(1)
	check(moved.size() == 1, "in a deep pit: moved out (%s)" % str(said))

	if moved.size() == 1:
		var up: Vector3 = moved[0][2]
		check(not (absf(up.x - rim.x - 3.5) < 1.0 and absf(up.z - rim.z) < 1.0), "never inside the house on the rim (%s)" % str(up))

	# Chat: "/unstuck" goes to the server, not to anyone's chat.
	var heard: Array = []
	var asked: Array = []
	var c = ClansScript.new()
	c.key_of = func(peer): return "k%d" % peer
	c.name_of = func(_peer): return "Ann"
	c.online = func(): return [1, 2]
	c.position_of = func(_peer): return Vector3.ZERO
	c.send_chat = func(peer, channel, from_name, text): heard.append([peer, channel, from_name, text])
	c.send_page = func(_peer, _page): pass
	c.goal_event = func(_peer, _event): pass
	c.unstuck = func(peer): asked.append(peer)
	c.say(1, 0, " /Unstuck ")
	check(asked == [1] and heard.is_empty(), "/unstuck in chat asks the server and is not said aloud")

	print("test_unstuck: ", "PASS" if failures == 0 else "%d FAILURES" % failures)
	quit(1 if failures > 0 else 0)
