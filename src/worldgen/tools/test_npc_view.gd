extends SceneTree

# The client draws the NPCs the server lists (Mandy, 2026-10-21, after "No NPC drawn (roster 2, drawn 0)"): the roster and rows of
# the two spawn NPCs must give two drawn bodies next to spawn, in every state, and survive running frames. Fails if the roster has
# NPCs but none is drawn.
#   godot --headless --path . --script res://src/worldgen/tools/test_npc_view.gd

const BodyModelsScript := preload("res://src/client/character/body_models.gd")
const NpcViewScript := preload("res://src/client/npc_view.gd")
const DynastyBodyScript := preload("res://src/client/character/dynasty_body.gd")
const Shapes := preload("res://src/client/character/dynasty_shapes.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


# Dave 4 Nov 2026: the NPCs wear his body with every creator slider randomized. Each one is a Dynasty body whose genome comes from its id (the same look every visit),
# no two of the listed NPCs share a genome, and the width and face sliders reach the mesh as blend shape weights.
func _check_bodies(view: Node3D) -> void:
	if not DynastyBodyScript.available():
		print("test_npc_view: the Dynasty glb is not imported here, the NPC body checks are skipped")
		return

	var seen: Dictionary = {}
	var shaped: int = 0

	for id in view._bodies:
		var rig: Node3D = (view._bodies[id]["node"] as Node3D).get_node("Rig")
		check(rig.get_script() == DynastyBodyScript, "NPC %s wears Dave's body" % id)

		if rig.get_script() != DynastyBodyScript:
			continue

		if BodyModelsScript.own_clothes(str(rig.model)):   # a trainer's own model (body_models.gd own_clothes): its own shape and hair, no sliders or hair style
			check(rig.proportions == null and rig.hair == null, "NPC %s wears its own model as made (%s)" % [id, rig.model])
			continue

		var g: Dictionary = rig.genome
		check(g == NpcViewScript.genome_of(id), "NPC %s has the genome drawn from its id" % id)
		check(rig.proportions != null, "NPC %s has its bone lengths set" % id)
		var look: Dictionary = NpcViewScript.look_of(str(id))
		check(rig.model == str(look.get("body", "body_1")) or not DynastyBodyScript.available(str(look.get("body", "body_1"))), "NPC %s wears its own body model from npcs.json (%s)" % [id, rig.model])
		check((rig.hair != null) == (str(look.get("hair", "")) != ""), "NPC %s wears the hair npcs.json gives it (%s)" % [id, str(look.get("hair", ""))])
		var key: String = JSON.stringify([g.get("height"), g.get("build"), g.get("jaw"), g.get("nose"), g.get("skin")])
		check(not seen.has(key), "NPC %s does not share its sliders with NPC %s" % [id, seen.get(key, "")])
		seen[key] = id
		var mesh: MeshInstance3D = rig.body_mesh

		for name in Shapes.NAMES:
			var i: int = mesh.find_blend_shape_by_name(name)

			if i >= 0 and absf(mesh.get_blend_shape_value(i) - Shapes.shape_weight(g, name)) < 0.001 and absf(float(g.get(name, 0.0))) > 0.001:
				shaped += 1

	check(shaped > 0, "the width and face sliders reach the NPC meshes as blend shape weights (%d)" % shaped)


# Dave 10 Nov 2026, "Edda is still sitting on the ground": a seated NPC plays the chair clip (the player's), and the rig is lifted so its hips
# joint rests 0.07 m over the chair's 0.45 m seat, not the ground sit inside the chair.
func _check_chair_sit() -> void:
	if not DynastyBodyScript.available():
		print("test_npc_view: the Dynasty glb is not imported here, the chair sit check is skipped")
		return

	var node: Node3D = Node3D.new()
	node.position = Vector3(53267.0, 29.9, 68073.0)
	get_root().add_child(node)
	var rig: Node3D = NpcViewScript.make_rig("edda")   # her own body (Body B since 1 Dec 2026) on her own chair
	node.add_child(rig)
	check(NpcViewScript._sit_clip(rig) == "sit_chair", "a seated NPC plays the chair clip, not the ground sit")
	var s: Skeleton3D = rig.skeleton
	var hips_at = func() -> float: return (node.global_transform.affine_inverse() * (s.global_transform * s.get_bone_global_pose(s.find_bone("mixamorig_Hips")).origin)).y

	for clip in ["sit", "sit_chair"]:
		rig.position.y = 0.0
		rig.play(clip, 1.0, 0.0)
		rig.animation_player.seek(0.0, true)
		await process_frame
		await process_frame
		rig.position.y = NpcViewScript.seat_lift(node, rig)
		await process_frame
		var hips: float = hips_at.call()
		check(absf(hips - 0.52) < 0.03, "%s: lifted %.2f m, the hips rest on the seat (%.2f m, want 0.52)" % [clip, rig.position.y, hips])

	check(absf(rig.position.y) < 0.15, "the chair clip needs little lift (%.2f m): the body sits on the chair by itself" % rig.position.y)
	node.queue_free()


# Dave 6 Dec 2026, the ghosts: each story's ghost wears its own body at its own height and build (ruins.json), cold blue and see-through,
# fading toward the feet (npc_view.gd GHOST_SHADER), and raises its right arm along its heading while the server says it points.
func _check_ghost() -> void:
	var view: Node3D = NpcViewScript.new()
	get_root().add_child(view)
	var story: Dictionary = NpcViewScript.ghost_of("ghost:5")
	check(str(story.get("body", "")).begins_with("ghost_") and BodyModelsScript.has(str(story["body"])), "a story names a ghost body in body_models.gd (%s)" % str(story.get("body", "")))
	check(NpcViewScript.ghost_of("ghost").is_empty() and NpcViewScript.ghost_of("ghost:99").is_empty(), "a plain or unknown ghost outfit has no story look")
	view.on_roster([["town_1_npc3", "Ada", "worker", "woodsman", "", "", "body_2", "single_braid"], ["town_1_npc4", "Bram", "worker", "miner", "", "", "", ""]])
	check(str(NpcViewScript.look_of("town_1_npc3").get("body", "")) == "body_2" and str(NpcViewScript.look_of("town_1_npc3").get("hair", "")) == "single_braid" and NpcViewScript.look_of("town_1_npc4").is_empty(), "a town woman's roster row gives her body and hair; a man's gives none")
	check(NpcViewScript.plate_text("town_1_npc3", view.roster["town_1_npc3"]) == "Ada\nLogger" and NpcViewScript.plate_text("town_1_npc4", view.roster["town_1_npc4"]) == "Bram\nRoad Builder", "a town plate shows the name and the job title (NPC_NEEDS_PLAN N1)")
	check(NpcViewScript.plate_text("town_1_npc9", {}) == "" and NpcViewScript.plate_text("hob", {"name": "Hob", "role": "shopkeeper"}) == "Hob", "no roster row: no raw id; a camp NPC: its name only")
	check(NpcViewScript.work_clips("axe") == ["chop"] and NpcViewScript.work_clips("pick") == ["pick_overhead"] and not NpcViewScript.work_clips("").has("idle")
		and NpcViewScript.work_clips("wand") == NpcViewScript.work_clips(""), "a town worker at his spot plays his tool's work clip, never idle (NPC_NEEDS_PLAN 3.13)")
	view.on_roster([["ghost_1_2", "Pale figure", "ghost", "ghost:5"]])
	check(NpcViewScript.look_of("town_1_npc3").is_empty(), "a new roster forgets the old town looks (a reset reuses the ids)")
	var at: Vector3 = Vector3(53301.0, 29.9, 68427.0)
	view.on_rows([["ghost_1_2", at, 0.0, NpcViewScript.STAND]])
	var node: Node3D = view._bodies["ghost_1_2"]["node"]
	var rig: Node3D = node.get_node("Rig")
	check(node.has_meta("ghost") and node.get_meta("ghost_mat") is ShaderMaterial, "the ghost is drawn with the ghost shader")
	check(rig.scale.is_equal_approx(Vector3(float(story["width"]), float(story["height"]), float(story["width"]))), "the ghost has its story's height and width (%s)" % str(rig.scale))
	check(not DynastyBodyScript.available() or rig.model == str(story["body"]) or not DynastyBodyScript.available(str(story["body"])), "the ghost wears its story's body when imported (%s)" % str(rig.get("model")))

	for i in range(5):
		await process_frame

	view.on_rows([["ghost_1_2", at, 0.0, NpcViewScript.POINT]])

	var since: int = Time.get_ticks_msec()

	while Time.get_ticks_msec() - since < 5000 and not (node.get_meta("ghost_point", null) is Node and float(node.get_meta("ghost_point").weight) > 0.95):
		await process_frame

	await process_frame

	if node.get_meta("ghost_point", null) is Node:
		var point: Node = node.get_meta("ghost_point")
		check(float(point.weight) > 0.5, "pointing, its arm is raised (weight %.2f)" % float(point.weight))
		# The modifiers' pose is only there in skeleton_updated (Skeleton3D puts the clip's pose back after), as test_dynasty_body_2.gd reads it.
		var s: Skeleton3D = rig.skeleton
		var seen: Array = []
		var grab: Callable = func() -> void:
			seen.append((s.get_bone_global_pose(s.find_bone("mixamorig_RightHand")).origin - s.get_bone_global_pose(s.find_bone("mixamorig_RightArm")).origin))
		s.skeleton_updated.connect(grab)

		for i in range(5):
			await process_frame

		s.skeleton_updated.disconnect(grab)
		var along: Vector3 = s.global_transform.basis.orthonormalized() * (seen[seen.size() - 1] as Vector3) if not seen.is_empty() else Vector3.ZERO
		check(along.length() > 0.0 and along.normalized().dot(point.dir_world.normalized()) > 0.9, "the arm lies along its heading toward the ground ahead (%.2f)" % (along.normalized().dot(point.dir_world.normalized()) if along.length() > 0.0 else -9.0))
	else:
		print("test_npc_view: no Mixamo arm on this body here, the point check is skipped")

	view.queue_free()


func _init() -> void:
	var view: Node3D = NpcViewScript.new()
	get_root().add_child(view)
	var text: String = FileAccess.get_file_as_string("res://data/npcs/npcs.json")
	var data: Variant = JSON.parse_string(text)
	var list: Array = data["npcs"] if data is Dictionary and data.has("npcs") else (data if data is Array else [])
	check(list.size() >= 2, "data/npcs/npcs.json lists at least two NPCs (%d)" % list.size())
	var roster: Array = []
	var rows: Array = []
	var spawn: Vector3 = Vector3(53301.0, 29.9, 68427.0)
	var n: int = 0

	for entry in list:
		roster.append([str(entry.get("id", "npc%d" % n)), str(entry.get("name", "?")), str(entry.get("role", "")), str(entry.get("outfit", ""))])
		rows.append([str(entry.get("id", "npc%d" % n)), spawn + Vector3(3.0 * float(n), 0.0, 4.0), 0.0, n % 4])
		n += 1

	view.on_roster(roster)
	view.make_budget_us = 0   # every body in one call: the checks below count them at once
	view.on_rows(rows)
	check(view.roster.size() == roster.size(), "roster kept (%d of %d)" % [view.roster.size(), roster.size()])
	check(view.drawn_count() == mini(rows.size(), view.MAX_DRAWN), "every listed NPC drawn: %d of %d" % [view.drawn_count(), rows.size()])
	# The width and face shapes are made on a worker (dynasty_shapes.gd) and reach a body in a later frame: wait for them, not a fixed
	# number of frames (under a loaded machine the worker finished after the check and the test failed; it passed alone).
	var shapes_since: int = Time.get_ticks_msec()
	while not Shapes.ready() and Time.get_ticks_msec() - shapes_since < 10000:
		await process_frame
	var settle_frames: int = 0
	while settle_frames < 3:
		await process_frame
		settle_frames += 1
	_check_bodies(view)
	var near: Dictionary = view.nearest(spawn, 20.0)
	check(not near.is_empty(), "an NPC is within 20 m of spawn")

	# Rows with no roster entry yet (the packet order is not guaranteed) must still draw, and a resend must not duplicate.
	view.on_rows(rows)
	check(view.drawn_count() == mini(rows.size(), view.MAX_DRAWN), "a resend keeps the same bodies: %d" % view.drawn_count())

	for state in range(4):
		var again: Array = []

		for row in rows:
			again.append([row[0], row[1], row[2], state])

		view.on_rows(again)

		for i in range(5):
			await process_frame

		check(view.drawn_count() > 0, "drawn after frames in state %d" % state)

	var fresh: Node3D = NpcViewScript.new()
	get_root().add_child(fresh)
	fresh.make_budget_us = 0
	fresh.on_rows(rows)
	check(fresh.drawn_count() == mini(rows.size(), fresh.MAX_DRAWN), "rows before the roster still draw: %d" % fresh.drawn_count())

	# The make budget (MAKE_BUDGET_US): one call over its time makes 1 body; the rest are made one a frame, without more rows.
	var paced: Node3D = NpcViewScript.new()
	get_root().add_child(paced)
	paced.make_budget_us = 1
	paced.on_rows(rows)
	check(paced.drawn_count() == 1, "a call over its make budget draws 1 body (%d)" % paced.drawn_count())
	var paced_frames: int = 0

	while paced.drawn_count() < mini(rows.size(), paced.MAX_DRAWN) and paced_frames < rows.size() + 5:
		await process_frame
		paced_frames += 1

	check(paced.drawn_count() == mini(rows.size(), paced.MAX_DRAWN), "the waiting bodies are made one a frame: %d of %d after %d frames" % [paced.drawn_count(), rows.size(), paced_frames])
	paced.queue_free()
	var dropped: Node3D = NpcViewScript.new()   # new rows replace the waiting ones: an id no longer sent is never made
	get_root().add_child(dropped)
	dropped.make_budget_us = 1
	dropped.on_rows(rows)
	dropped.on_rows([])

	for i in range(3):
		await process_frame

	check(dropped.drawn_count() == 0, "waiting bodies not sent again are not made (%d)" % dropped.drawn_count())
	dropped.queue_free()

	# A busy town (audit 23 Dec 2026): more rows than MAX_DRAWN, unsorted. The nearest are drawn, and a far body gives up its slot to a near one.
	var eye: Camera3D = Camera3D.new()
	get_root().add_child(eye)
	eye.global_position = spawn
	eye.current = true
	var busy: Node3D = NpcViewScript.new()
	get_root().add_child(busy)
	busy.make_budget_us = 0
	var far_rows: Array = []
	var near_ids: Array = []

	for i in busy.MAX_DRAWN:
		far_rows.append(["busy_far_%d" % i, spawn + Vector3(100.0, 0.0, 2.0 * float(i)), 0.0, 0])

	busy.on_rows(far_rows)
	check(busy.drawn_count() == busy.MAX_DRAWN, "a busy town: %d far bodies drawn" % busy.drawn_count())
	var mixed: Array = far_rows.duplicate()

	for i in 6:
		near_ids.append("busy_near_%d" % i)
		mixed.append([near_ids[i], spawn + Vector3(2.0 * float(i), 0.0, 3.0), 0.0, 0])   # sent last, as the server's unsorted rows can be

	busy.on_rows(mixed)
	var near_drawn: int = 0

	for id in near_ids:
		near_drawn += 1 if busy._bodies.has(id) else 0

	check(near_drawn == near_ids.size(), "a busy town: the NPCs next to the player are drawn (%d of %d)" % [near_drawn, near_ids.size()])
	check(busy.drawn_count() <= busy.MAX_DRAWN, "a busy town: never more than MAX_DRAWN bodies (%d)" % busy.drawn_count())
	busy.on_rows(mixed)
	check(busy.drawn_count() == busy.MAX_DRAWN, "a busy town: a resend changes nothing (%d)" % busy.drawn_count())
	busy.queue_free()
	# A crowded square: all 20 drawn bodies within 36 m (inside HALF_M), and one more NPC comes 2 m from the player. It still gets a slot.
	var crowd: Node3D = NpcViewScript.new()
	get_root().add_child(crowd)
	crowd.make_budget_us = 0
	var crowd_rows: Array = []

	for i in crowd.MAX_DRAWN:
		crowd_rows.append(["crowd_%d" % i, spawn + Vector3(15.0 + float(i), 0.0, 10.0), 0.0, 0])

	crowd.on_rows(crowd_rows)
	var close_row: Array = ["crowd_close", spawn + Vector3(2.0, 0.0, 0.0), 0.0, 0]
	crowd.on_rows(crowd_rows + [close_row])
	check(crowd._bodies.has("crowd_close"), "a crowded square: an NPC 2 m away is drawn (%d bodies)" % crowd.drawn_count())
	check(crowd.drawn_count() == crowd.MAX_DRAWN, "a crowded square: still MAX_DRAWN bodies (%d)" % crowd.drawn_count())
	crowd.queue_free()
	eye.queue_free()

	await _check_chair_sit()
	await _check_ghost()
	print("test_npc_view: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(1 if failures > 0 else 0)
