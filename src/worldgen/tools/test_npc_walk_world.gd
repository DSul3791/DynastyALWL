extends SceneTree

# NPCs walk in the solid world (Dave 31 Dec 2026; /mnt/project-files/design/NPC_PATHING_PLAN.md slices S1 and S2): walls, trunks, log piles,
# fires and high foundation sides block; foundations, single logs and stairs are stood on; a route goes round a wall and through a gap; a town
# NPC's chore walk reaches its goal round a wall without ever standing inside it.
#   godot --headless --path . --script res://src/worldgen/tools/test_npc_walk_world.gd

const WalkWorld := preload("res://src/stream/npc_walk_world.gd")
const NpcsScript := preload("res://src/stream/server_npcs.gd")

const G := 10.0   # the flat ground's height
var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func world(shapes: Array) -> RefCounted:
	var w = WalkWorld.new()
	w.ground = func(_x, _z): return G
	w.extra_shapes = shapes
	return w


# Walks `w` from `from` to `to` by its routes, as server_npcs._way_walk does; returns [end position, steps inside a solid shape].
func walk_route(w, from: Vector3, to: Vector3, town: bool = false, seconds: float = 120.0, dt: float = 0.1) -> Array:
	var pos: Vector3 = from
	var heading: float = 0.0
	var inside: int = 0
	var route: Array = []
	var t: float = 0.0

	while t < seconds and Vector2(to.x - pos.x, to.z - pos.z).length() > 0.5:
		w.frame_start()

		if route.is_empty():
			var got: Variant = w.way(pos, to, to, town)

			if got == null or (got as Array).is_empty():
				break

			route = got

		var r: Dictionary = w.step(pos, route[0], 1.1, dt, 0.4, heading, to, town)
		pos = r["pos"]
		heading = float(r["heading"])

		if r["arrived"] or Vector2((route[0] as Vector3).x - pos.x, (route[0] as Vector3).z - pos.z).length() < 0.6:
			route.pop_front()

		if w._shape_solid(w.shapes_near(pos), pos.x, pos.z, pos.y, to, town):
			inside += 1

		t += dt

	return [pos, inside]


func _init() -> void:
	# Shape reads.
	var box: Dictionary = WalkWorld.rect(0.0, 0.0, 90.0, 2.0, 0.5, G, G + 3.0)
	check(WalkWorld.outside(box, 0.0, 1.9) == 0.0 and WalkWorld.outside(box, 0.0, 2.5) > 0.4, "a turned rectangle covers its own long side (turn 90: local x along world z)")
	check(WalkWorld.meets(box, -3.0, 0.0, 3.0, 0.0, 0.0) and not WalkWorld.meets(box, -3.0, 3.0, 3.0, 3.0, 0.3), "a segment across it meets it; one 3 m off does not")
	var stair: Dictionary = WalkWorld.rect(0.0, 0.0, 0.0, 0.5, 2.0, G, G + 4.0)
	stair["top_kind"] = WalkWorld.Top.RAMP
	stair["rise"] = 4.0
	check(absf(WalkWorld.top_at(stair, 0.0, 2.0) - G) < 0.01 and absf(WalkWorld.top_at(stair, 0.0, -2.0) - (G + 4.0)) < 0.01, "a stair rises from its foot end (+z) to its top end (-z)")

	# A wall: the straight walk stops at it, never inside; a route goes round it.
	var wall: Dictionary = WalkWorld.rect(5.0, 0.0, 0.0, 0.15, 6.0, G, G + 3.0)   # 0.3 m thick, 12 m long, across the line
	var w = world([wall])
	var pos: Vector3 = Vector3(0.0, G, 0.0)

	for i in 200:
		pos = w.step(pos, Vector3(10.0, G, 0.0), 1.1, 0.1, 0.4, 0.0)["pos"]
		check(WalkWorld.outside(wall, pos.x, pos.z) > 0.0, "the straight walk never enters the wall (step %d at %s)" % [i, str(pos)])

		if failures > 0:
			break

	var stride: Dictionary = w.step(Vector3(4.0, G, 0.0), Vector3(10.0, G, 0.0), 1.1, 2.0, 0.4, 0.0)
	check(stride["pos"].x < 5.0, "a 2.2 m stride at 0.5 Hz does not jump the wall (%s)" % str(stride["pos"]))
	var done: Array = walk_route(w, Vector3(0.0, G, 0.0), Vector3(10.0, G, 0.0))
	check(Vector2(done[0].x - 10.0, done[0].z).length() < 0.6 and int(done[1]) == 0, "a route goes round the wall to the goal, never inside (%s, %d steps inside)" % [str(done[0]), int(done[1])])

	# A wall with a 1.2 m gap: the route goes through the gap, not round the far end.
	var left: Dictionary = WalkWorld.rect(5.0, -10.6, 0.0, 0.15, 10.0, G, G + 3.0)
	var right: Dictionary = WalkWorld.rect(5.0, 10.6, 0.0, 0.15, 10.0, G, G + 3.0)
	var gap = world([left, right])
	var way: Array = gap.way(Vector3(0.0, G, 3.0), Vector3(10.0, G, 3.0))
	var far: float = 0.0

	for p in way:
		far = maxf(far, absf((p as Vector3).z))

	check(not way.is_empty() and far < 3.5, "the route takes the 1.2 m gap (widest |z| %.1f, %d points)" % [far, way.size()])
	done = walk_route(gap, Vector3(0.0, G, 3.0), Vector3(10.0, G, 3.0))
	check(Vector2(done[0].x - 10.0, done[0].z - 3.0).length() < 0.6 and int(done[1]) == 0, "and walks it (%s)" % str(done[0]))

	# A foundation 0.3 m high is stepped onto; a foundation side 1.4 m over the ground (on a slope) is a wall.
	var low = world([WalkWorld.rect(3.0, 0.0, 0.0, 2.0, 2.0, G, G + 0.3)])
	pos = Vector3(0.0, G, 0.0)

	for i in 40:
		pos = low.step(pos, Vector3(3.0, G, 0.0), 1.1, 0.1, 0.2, 0.0)["pos"]

	check(absf(pos.x - 3.0) < 0.3 and absf(pos.y - (G + 0.3)) < 0.01, "a walker steps up onto a 0.3 m foundation and stands on its top (%s)" % str(pos))
	var high_f: Dictionary = WalkWorld.rect(3.0, 0.0, 0.0, 2.0, 2.0, G - 0.5, G + 1.4)
	var high = world([high_f])
	pos = Vector3(0.0, G, 0.0)

	for i in 40:
		pos = high.step(pos, Vector3(3.0, G, 0.0), 1.1, 0.1, 0.2, 0.0)["pos"]

	check(WalkWorld.outside(high_f, pos.x, pos.z) > 0.0 and absf(pos.y - G) < 0.01, "a 1.4 m foundation side is not climbed (%s)" % str(pos))

	# Stairs: climbed from the foot end to the top; from the side the 4 m edge is a wall.
	var stairs = world([stair])
	pos = Vector3(0.0, G, 3.0)

	for i in 100:
		pos = stairs.step(pos, Vector3(0.0, G, -2.5), 1.1, 0.1, 0.2, 0.0)["pos"]

	check(pos.y > G + 3.5, "a walker climbs the stairs to the top (%s)" % str(pos))
	pos = Vector3(3.0, G, -1.5)

	for i in 60:
		pos = stairs.step(pos, Vector3(0.0, G, -1.5), 1.1, 0.1, 0.2, 0.0)["pos"]

	check(WalkWorld.outside(stair, pos.x, pos.z) > 0.0 and absf(pos.y - G) < 0.01, "the high side of the stairs is not climbed (%s)" % str(pos))

	# A single log is stepped over (a player steps over it); a log pile is gone round; a fire is never walked through.
	var log_one: Dictionary = WalkWorld.rect(3.0, 0.0, 90.0, 1.5, 0.25, G, G + 0.5)
	var logs = world([log_one])
	pos = Vector3(0.0, G, 0.0)

	for i in 80:
		pos = logs.step(pos, Vector3(6.0, G, 0.0), 1.1, 0.1, 0.2, 0.0)["pos"]

	check(pos.x > 5.5, "a walker steps over a single 0.5 m log (%s)" % str(pos))
	var pile: Dictionary = WalkWorld.rect(3.0, 0.0, 90.0, 1.5, 1.2, G, G + 1.6)
	var piles = world([pile])
	pos = Vector3(0.0, G, 0.0)

	for i in 80:
		pos = piles.step(pos, Vector3(6.0, G, 0.0), 1.1, 0.1, 0.2, 0.0)["pos"]
		check(WalkWorld.outside(pile, pos.x, pos.z) > 0.0, "never into a log pile (%s)" % str(pos))

		if failures > 0:
			break

	var fire: Dictionary = WalkWorld.circle(3.0, 0.0, WalkWorld.FIRE_R, G - 0.2, G + 0.4)
	fire["fire"] = true
	done = walk_route(world([fire]), Vector3(0.0, G, 0.0), Vector3(6.0, G, 0.0))
	check(Vector2(done[0].x - 6.0, done[0].z).length() < 0.6 and int(done[1]) == 0, "a walker goes round a camp fire (%s)" % str(done[0]))

	# A trunk blocks, but a walk to the tree itself (a feller) is not blocked by it.
	var trunk: Dictionary = WalkWorld.circle(3.0, 0.0, 0.4, G - 0.5, G + 15.0)
	var tree = world([trunk])
	check(tree.solid([trunk], 3.0, 0.5, G) and not tree.solid([trunk], 3.0, 0.5, G, Vector3(3.0, G, 0.0)), "a trunk is solid, except for a walk to that tree")
	pos = Vector3(0.0, G, 0.0)

	for i in 60:
		pos = tree.step(pos, Vector3(3.0, G, 0.0), 1.1, 0.1, 2.0, 0.0)["pos"]

	check(Vector2(pos.x - 3.0, pos.z).length() <= 2.05, "the feller reaches 2 m of his tree (%s)" % str(pos))

	# A town's shut door: a town walker passes, anyone else goes round.
	var door: Dictionary = WalkWorld.rect(5.0, 0.0, 0.0, 0.1, 0.6, G, G + 2.2)
	door["town_door"] = true
	var doors = world([left, right, door])
	check(doors.solid([door], 5.0, 0.0, G) and not doors.solid([door], 5.0, 0.0, G, Vector3.INF, true), "a town door is shut to others, open to a town walker")
	done = walk_route(doors, Vector3(0.0, G, 0.0), Vector3(10.0, G, 0.0), true)
	check(Vector2(done[0].x - 10.0, done[0].z).length() < 0.6, "a town walker goes through the town door (%s)" % str(done[0]))

	# Path time: none left this frame, no route now (null), one next frame.
	w.path_budget_usec = 0
	w.frame_start()
	check(w.way(Vector3(0.0, G, 0.0), Vector3(10.0, G, 0.0)) == null, "no path time left: the route waits for the next frame")
	w.path_budget_usec = 4000
	w.frame_start()
	check(w.way(Vector3(0.0, G, 0.0), Vector3(10.0, G, 0.0)) != null, "and comes the next frame")

	# A town NPC's chore walk (server_npcs) goes round a wall to its goal and never stands inside it.
	DirAccess.make_dir_recursive_absolute("user://test_npc_walk_world")
	var npcs = NpcsScript.new()
	NpcsScript.test_hold_off = true
	npcs.hour_now = func(): return 12.0
	npcs.ground_height = func(_x, _z): return G
	npcs.player_positions = func(): return []
	npcs.setup("user://test_npc_walk_world")
	npcs.walk = world([WalkWorld.rect(105.0, 100.0, 0.0, 0.15, 6.0, G, G + 3.0)])
	npcs.add_town_npc("walker", "Wynn Ashdown", "labourer", "", Vector3(100.0, G, 100.0))
	npcs.npcs["walker"]["pos"] = Vector3(100.0, G, 100.0)
	npcs.npcs["walker"]["placed"] = true
	var goal: Vector3 = Vector3(110.0, G, 100.0)
	npcs.town_plan = func(_npc): return {"goal": goal, "mps": 1.1}
	var in_wall: int = 0

	for i in 600:
		npcs.tick(0.1)
		var at: Vector3 = npcs.npcs["walker"]["pos"]

		if absf(at.x - 105.0) < 0.15 and absf(at.z - 100.0) < 6.0:
			in_wall += 1

	var end: Vector3 = npcs.npcs["walker"]["pos"]
	check(Vector2(end.x - goal.x, end.z - goal.z).length() < 0.6 and in_wall == 0, "the town walker reaches its goal round the wall (%s, %d ticks in the wall, %d routes)" % [str(end), in_wall, npcs.walk.paths_made])

	print("npc walk world: %d failures" % failures)
	quit(1 if failures > 0 else 0)
