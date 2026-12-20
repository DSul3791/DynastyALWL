extends SceneTree

# Press E opens or shuts a door anywhere on it (Dave 5 Dec 2026: "when looking at a door it only wants to give me the hold E to take it down and rarely
# it will say press E to open or close. it should be the opposite and it should work anytime I am looking at it anywhere from any angle. it should be
# super easy to open and close a door"). Every door of every tier and opening, and every fence gate, shut and open, turned three ways, with a
# foundation under the player and walls beside the frame (the pieces that used to win): aimed at many points across it from both sides, straight
# on and at shallow angles, E's prompt is open or close and a tap sends the door's use; hold E still takes it down.
#   godot --headless --path . --script res://src/worldgen/tools/test_door_aim.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ViewScript := preload("res://src/client/inventory_view.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const PieceLook := preload("res://src/client/piece_look.gd")
const LookTable := preload("res://src/client/look_table.gd")

const AT := Vector3(10.0, 0.0, -4.0)   # where the door hangs
const DOOR_ID := 1
const FRAME_ID := 2

var failures: int = 0
var aims: int = 0
var old_pick_door: int = 0


class Rec:
	extends RefCounted
	var calls: Array = []

	func rpc_id(_peer, kind, a, _b, _c, _v) -> void:
		calls.append([kind, a])


class NetStub:
	extends RefCounted
	var inventory_action: Rec = Rec.new()


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1

		if failures <= 40:
			print("FAIL ", what)


func _init() -> void:
	var table = ItemTableScript.load_default()
	var view = ViewScript.new()
	var net = NetStub.new()
	view.net = net
	view.table = table
	var feet: Array = [Vector3.ZERO]
	var facing: Array = [Vector3.FORWARD]
	view._player_position = func(): return feet[0]
	view.view_direction = func(): return facing[0]
	view._register_builtin_interactables()
	var structures: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))["structures"]
	var frames: Dictionary = {}

	for kind in structures:
		var row: Dictionary = structures[kind]

		if str(row.get("opening", "")) != "" and str(row.get("piece_kind", "")) == "wall" and not frames.has(str(row["opening"])):
			frames[str(row["opening"])] = row

	var doors: int = 0
	var gates: int = 0

	for kind in structures:
		var def: Dictionary = structures[kind]

		if str(def.get("use", "")) != "door" or str(kind).begins_with("window_shutters"):   # shutters (QA #173) hang high on a wall, with their own prompt
			continue

		var is_door: bool = str(def.get("piece_kind", "")) == "door"
		doors += 1 if is_door else 0
		gates += 0 if is_door else 1

		for yaw in [0.0, 90.0, 217.0]:
			view._world.clear()
			view._world[DOOR_ID] = _row(table, def, AT, yaw)

			if is_door:
				var frame: Dictionary = frames.get(str(def["opening"]), {})
				check(not frame.is_empty(), "%s: a frame for its opening" % kind)

				if not frame.is_empty():
					view._world[FRAME_ID] = _row(table, frame, AT, yaw)
					var wall: Dictionary = structures["wall_section"]
					var side: float = float(frame.get("footprint_x", 2.0)) * 0.5 + 1.0

					for n in [3, 4]:   # a wall each side of the frame
						view._world[n] = _row(table, wall, _world_at(Vector3(side if n == 3 else -side, 0.0, 0.0), yaw), yaw)

			_aim_all(view, net, str(kind), def, is_door, yaw, feet, facing, structures)

	check(doors == 58, "every door of the seven tiers and the barn doors is checked (%d)" % doors)
	check(gates >= 9, "every fence gate is checked (%d)" % gates)
	print("%d aims; before the fix the old pick chose the door on %d of them" % [aims, old_pick_door])

	_special_cases(view, net, table, structures, feet, facing)
	view.free()
	print("%d failures" % failures)
	quit(1 if failures > 0 else 0)


func _row(table, def: Dictionary, pos: Vector3, yaw: float) -> Dictionary:
	return {"node": null, "number": table.number_of(str(def.get("item", ""))), "count": 1, "pos": pos, "state": int(def["state"]), "yaw": yaw, "light": null}


func _world_at(local: Vector3, yaw: float) -> Vector3:
	return AT + Basis(Vector3.UP, deg_to_rad(yaw)) * local


# The points on the door a player may look at, in the door's own space (+z is the side an open leaf swings to), and where they stand.
func _targets(def: Dictionary, is_door: bool) -> Array:
	var open: bool = not bool(def.get("blocks_walk", false))
	var out: Array = []

	if is_door:
		var gap: float = float(def.get("footprint_x", 1.0))
		var half: float = gap * 0.5
		var lw: float = gap / (2.0 if gap > 1.5 else 1.0)

		if not open:
			for fx in [-0.4, -0.2, 0.0, 0.2, 0.4]:
				for y in [0.15, 0.6, 1.0, 1.4]:
					out.append(Vector3(fx * gap, y, 0.0))
		else:
			for hx in ([half - 0.05] if gap < 1.5 else [half - 0.05, -half + 0.05]):
				for fz in [0.15, 0.5, 0.85]:
					for y in [0.3, 1.0, 1.4]:
						out.append(Vector3(hx, y, fz * lw))
	else:   # a gate: its leaf w across between the posts, hung at -w/2 (PieceLook.gate, fortified_gate); open, the leaf lies along +z from the hinge
		var look: String = str(def.get("look", ""))
		var w: float = 1.22

		if not look.begins_with("fortified"):
			var spec: Array = PieceLook.FENCE_SPEC.get(str(LookTable.LOOKS[look]["args"][0]) + "_gate", PieceLook.FENCE_SPEC[str(LookTable.LOOKS[look]["args"][0])])
			w = 2.0 - 2.0 * float(spec[1]) - 0.04

		for f in [0.15, 0.5, 0.85]:
			for y in [0.3, 0.6]:
				out.append(Vector3(-w * 0.5, y, f * w) if open else Vector3((f - 0.5) * w, y, 0.0))

	return out


func _spots(def: Dictionary, is_door: bool) -> Array:
	# Shallow spots stand before the doorway frame (twice the door's width), not before the walls beside it, which rightly hide the door.
	var half: float = minf(float(def.get("footprint_x", 1.0)) - 1.0, 1.0) if is_door else 1.0   # the barn doors (3.2 m) keep inside their 4 m frame, as the doubles
	var out: Array = []

	for side in [1.0, -1.0]:
		out.append(Vector3(0.0, 0.0, 1.3 * side))           # straight on, close
		out.append(Vector3(0.3, 0.0, 2.2 * side))           # a step back
		out.append(Vector3(-0.5, 0.0, 1.2 * side))          # off to one side
		out.append(Vector3(half + 0.9, 0.0, 0.5 * side))    # at a shallow angle, before the frame's edge
		out.append(Vector3(-half - 0.9, 0.0, 0.6 * side))   # and the other way

	return out


func _aim_all(view, net, kind: String, def: Dictionary, is_door: bool, yaw: float, feet: Array, facing: Array, structures: Dictionary) -> void:
	var open: bool = not bool(def.get("blocks_walk", false))
	var want: String = ("Press E to close the %s" if open else "Press E to open the %s") % ("door" if is_door else "gate")
	var foundation: Dictionary = structures["foundation_section"]

	for spot in _spots(def, is_door):
		feet[0] = _world_at(spot, yaw)
		view._world[9] = _row(view.table, foundation, feet[0] + Vector3(0.0, -0.05, 0.0), yaw)   # the floor under the player
		var eye: Vector3 = feet[0] + Vector3(0.0, 1.6, 0.0)

		for local in _targets(def, is_door):
			var target: Vector3 = _world_at(local, yaw)

			if eye.distance_to(target) > 3.2:
				continue   # past E's reach from here

			facing[0] = (target - eye).normalized()
			aims += 1
			old_pick_door += 1 if view._nearest_struct(true) == DOOR_ID else 0
			var found: Dictionary = view.current_interaction()
			var where: String = "%s yaw %d, standing %s, aimed at %s" % [kind, int(yaw), str(spot), str(local)]
			check(str(found.get("prompt", "")) == want and bool(found.get("aimed", false)), "%s: '%s' (got '%s')" % [where, want, str(found.get("prompt", ""))])

			if str(found.get("prompt", "")) != want:
				continue

			net.inventory_action.calls.clear()
			found["tap"].call()
			check(net.inventory_action.calls == [[Net.ACT_USE_STRUCT, DOOR_ID]], "%s: a tap opens or shuts this door (%s)" % [where, str(net.inventory_action.calls)])
			check(found.has("hold"), "%s: hold E still takes it down" % where)


func _special_cases(view, _net, table, structures: Dictionary, feet: Array, facing: Array) -> void:
	var door: Dictionary = structures["crude_door_open"]
	var frame: Dictionary = structures["doorway_section"]
	view._world.clear()
	view._world[DOOR_ID] = _row(table, door, AT, 0.0)
	view._world[FRAME_ID] = _row(table, frame, AT, 0.0)
	feet[0] = _world_at(Vector3(0.0, 0.0, -1.5), 0.0)
	var eye: Vector3 = feet[0] + Vector3(0.0, 1.6, 0.0)

	# The frame beside the opening of a doorway that holds a door: the door's use.
	facing[0] = (_world_at(Vector3(0.75, 1.0, 0.0), 0.0) - eye).normalized()
	check(str(view.current_interaction().get("prompt", "")) == "Press E to close the door", "aimed at the doorway's wall beside the open door: close it (%s)" % str(view.current_interaction().get("prompt", "")))

	# Looking away from it, up at the sky: no door.
	facing[0] = Vector3.UP
	check(view.door_on_ray(eye, facing[0], ViewScript.DOOR_AIM_REACH_M).is_empty(), "looking at the sky: the door is not aimed at")

	# Out of reach (5 m away, looking straight at it): no door.
	feet[0] = _world_at(Vector3(0.0, 0.0, -5.0), 0.0)
	facing[0] = (_world_at(Vector3(0.0, 1.0, 0.0), 0.0) - (feet[0] + Vector3(0.0, 1.6, 0.0))).normalized()
	check(view.door_on_ray(feet[0] + Vector3(0.0, 1.6, 0.0), facing[0], ViewScript.DOOR_AIM_REACH_M).is_empty(), "a door 5 m away is out of reach")

	# A chest the reticle is on, standing in front of a shut door: the chest.
	view._world[DOOR_ID] = _row(table, structures["crude_door"], AT, 0.0)
	view._world[5] = _row(table, structures["chest"], _world_at(Vector3(0.0, 0.0, -0.6), 0.0), 0.0)
	feet[0] = _world_at(Vector3(0.0, 0.0, -2.6), 0.0)
	eye = feet[0] + Vector3(0.0, 1.6, 0.0)
	facing[0] = (view.aim_point(5, feet[0]) - eye).normalized()
	check(not view.door_on_ray(eye, facing[0], ViewScript.DOOR_AIM_REACH_M).is_empty(), "the aim at the chest goes on to the door behind it")
	check(str(view.current_interaction().get("prompt", "")).begins_with("Press E to open (hold E"), "a chest in front of the door, aimed at: the chest (%s)" % str(view.current_interaction().get("prompt", "")))
	view._world.erase(5)

	# A loose item lying on a table in front of the shut door, aimed at: the item, not the door behind it.
	var stick: int = table.number_of("stick")
	view._world[6] = {"node": null, "number": stick, "count": 1, "pos": _world_at(Vector3(0.0, 0.8, -0.6), 0.0), "state": 0, "light": null}
	feet[0] = _world_at(Vector3(0.0, 0.0, -2.4), 0.0)
	eye = feet[0] + Vector3(0.0, 1.6, 0.0)
	facing[0] = (view._world[6]["pos"] - eye).normalized()
	check(not view.door_on_ray(eye, facing[0], ViewScript.DOOR_AIM_REACH_M).is_empty(), "the aim at the item goes on to the door behind it")
	check(str(view.current_interaction().get("kind", "")) == "pickup", "an item in front of the door, aimed at: the item (%s)" % str(view.current_interaction().get("prompt", "")))
	view._world.erase(6)

	# A wall between the player and the door: no door through the wall.
	view._world[7] = _row(table, structures["wall_section"], _world_at(Vector3(0.0, 0.0, -1.2), 0.0), 0.0)
	facing[0] = (_world_at(Vector3(0.0, 1.0, 0.0), 0.0) - eye).normalized()
	check(view.door_on_ray(eye, facing[0], ViewScript.DOOR_AIM_REACH_M).is_empty(), "a wall in front of the door hides it")
	check(not view.wall_hit.is_empty() and int(view.wall_hit[0]) == 7, "the wall itself is what the crosshair is on (%s)" % str(view.wall_hit))
	# QA #122 (Dave 9 Dec 2026): a stick lying in front of the wall, off to the side of the crosshair: E aims at the wall, not the stick.
	view._world[6] = {"node": null, "number": stick, "count": 1, "pos": _world_at(Vector3(0.3, 1.6, -1.6), 0.0), "state": 0, "light": null}   # in view (in_view, from the feet) and 21 degrees off the crosshair
	facing[0] = (_world_at(Vector3(0.0, 1.4, 0.0), 0.0) - eye).normalized()
	check(str(view.current_interaction().get("kind", "")) == "structure", "a wall on the crosshair beats a stick beside the aim (%s)" % str(view.current_interaction().get("prompt", "")))
	facing[0] = (view._world[6]["pos"] - eye).normalized()
	check(str(view.current_interaction().get("kind", "")) == "pickup", "the stick itself on the crosshair, in front of the wall: the stick (%s)" % str(view.current_interaction().get("prompt", "")))
	view._world.erase(6)
	view._world[5] = _row(table, structures["chest"], _world_at(Vector3(0.0, 0.0, -1.5), 0.0), 0.0)   # a chest pushed against the wall
	facing[0] = (view.aim_point(5, feet[0]) - eye).normalized()
	check(str(view.current_interaction().get("prompt", "")).begins_with("Press E to open (hold E"), "a chest against the wall, aimed at: the chest (%s)" % str(view.current_interaction().get("prompt", "")))
	view._world.erase(5)
	facing[0] = (_world_at(Vector3(0.0, 1.0, 0.0), 0.0) - eye).normalized()
	view._world.erase(7)
	check(not view.door_on_ray(eye, facing[0], ViewScript.DOOR_AIM_REACH_M).is_empty(), "with the wall gone, the door is aimed at again")

	# An empty doorway (no door in it): still taken down, nothing to open.
	view._world.erase(DOOR_ID)
	feet[0] = _world_at(Vector3(0.0, 0.0, -1.5), 0.0)
	eye = feet[0] + Vector3(0.0, 1.6, 0.0)
	facing[0] = (_world_at(Vector3(0.75, 1.0, 0.0), 0.0) - eye).normalized()
	check(view.door_on_ray(eye, facing[0], ViewScript.DOOR_AIM_REACH_M).is_empty(), "an empty doorway has no door to open")
