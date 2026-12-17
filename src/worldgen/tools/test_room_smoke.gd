extends SceneTree

# Smoke in a closed room (QA #172; src/shared/room_smoke.gd): the room trace finds a closed room, a window, a gap in the walls and a gap in the
# roof; a spot is inside or outside the walls; the smoke fills and clears at its pace; and the server and client are wired to it.
#   godot --headless --path . --script res://src/worldgen/tools/test_room_smoke.gd

const RoomSmoke := preload("res://src/shared/room_smoke.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


# A 4 x 4 m room of eight 2 m wall pieces round the origin, 4 m tall. `open_at`: the piece made a window; `drop`: the piece left out.
func _room(open_at: int = -1, drop: int = -1) -> Array:
	var rows: Array = []

	for x in [-1.0, 1.0]:
		rows.append(RoomSmoke.wall_row(Vector3(x, 0.0, -2.0), 0.0, 2.0, 4.0, false))
		rows.append(RoomSmoke.wall_row(Vector3(x, 0.0, 2.0), 0.0, 2.0, 4.0, false))

	for z in [-1.0, 1.0]:
		rows.append(RoomSmoke.wall_row(Vector3(2.0, 0.0, z), 90.0, 2.0, 4.0, false))
		rows.append(RoomSmoke.wall_row(Vector3(-2.0, 0.0, z), 90.0, 2.0, 4.0, false))

	if open_at >= 0:
		rows[open_at][6] = true

	if drop >= 0:
		rows.remove_at(drop)

	return rows


func _init() -> void:
	var fire: Vector3 = Vector3(0.3, 0.0, 0.2)
	var roofed: Callable = func(p: Vector3) -> bool: return absf(p.x) < 2.1 and absf(p.z) < 2.1
	var holed: Callable = func(p: Vector3) -> bool: return roofed.call(p) and not (p.x > 0.5 and p.z > 0.5)

	check(RoomSmoke.vent(fire, _room(), roofed) == "", "four walls and a whole roof: the room is closed")
	check(RoomSmoke.vent(fire, _room(3), roofed) == "window", "a window (or an open doorway) lets the smoke out")
	check(RoomSmoke.vent(fire, _room(-1, 5), roofed) == "side", "a wall piece left out lets the smoke out")
	check(RoomSmoke.vent(fire, _room(), holed) == "roof", "a gap in the roof lets the smoke out")

	var high: Array = _room()
	high[2] = RoomSmoke.wall_row(Vector3(2.0, 0.0, -1.0), 90.0, 2.0, 2.0, false)
	high.append(RoomSmoke.wall_row(Vector3(2.0, 2.0, -1.0), 90.0, 2.0, 2.0, true))
	check(RoomSmoke.vent(fire, high, roofed) == "window", "a Window 2x2 stacked on a Wall 2x2 lets the smoke out")

	var upstairs: Array = _room()
	upstairs[0] = RoomSmoke.wall_row(Vector3(-1.0, 4.0, -2.0), 0.0, 2.0, 4.0, false)
	check(RoomSmoke.vent(fire, upstairs, roofed) == "side", "a wall on the storey above does not close this one")

	var rows: Array = _room()
	check(RoomSmoke.inside(fire, Vector3(-1.5, 0.0, -1.5), rows), "a spot in the room is inside")
	check(not RoomSmoke.inside(fire, Vector3(3.0, 0.0, 0.0), rows), "a spot past the wall is not inside")
	check(not RoomSmoke.inside(fire, Vector3(0.0, 5.0, 0.0), rows), "a spot on the storey above is not inside")

	var level: float = 0.0

	for n in 60:
		level = RoomSmoke.step(level, true, 1.0)

	check(absf(level - 60.0 / RoomSmoke.FILL_S) < 0.001 and RoomSmoke.shown(level) == 2, "a closed room is half full after a minute")
	level = RoomSmoke.step(1.0, false, RoomSmoke.CLEAR_S)
	check(level == 0.0 and RoomSmoke.shown(level) == 0, "an opened room clears in CLEAR_S")
	check(RoomSmoke.shown(1.0) == RoomSmoke.SHOWN_STEPS, "a full room is sent as the top step")

	var server: String = FileAccess.get_file_as_string("res://src/stream/server_items.gd")
	check(server.contains("_room_smoke(id, it, fire, delta)") and server.contains("_room_smoke_tick(peer, v, spent)") and server.contains('think(peer, "smoke")'), "the server traces each fire's room and tells and hurts the players in it")
	var client: String = FileAccess.get_file_as_string("res://scenes/terrain_client/terrain_client.gd")
	check(client.contains("smoke_haze.set_level(items.room_smoke_at("), "the client hazes the screen inside a smoky room")
	var voice: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/inner_voice.json"))
	check(typeof(voice) == TYPE_DICTIONARY and not (voice as Dictionary).get("smoke", []).is_empty(), "the inner voice has smoke lines")

	print("test_room_smoke: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
