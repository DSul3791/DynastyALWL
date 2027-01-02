extends Node3D

const FrameProbe := preload("res://src/debug/frame_probe.gd")
const FreezeWatchScript := preload("res://src/debug/freeze_watch.gd")

# Classic NPCs on the client (protocol 45). Each is the player's rounded ragdoll (ragdoll_body.gd), dressed in a coat, trousers
# and shoes by outfit with a small colour variation per NPC, a name above, and the clips idle / walk / jog / run / sit / lie chosen
# from the server state and the measured speed. The server sends rows about four times a second; the view glides to each.
# Animation by distance from the camera (Tyler Report 17, Dave: full within 15 m, reduced beyond, frozen past 70 m): every frame
# to 15 m, every 2nd frame to 40 m, every 4th to 70 m, a held pose beyond. At most MAX_DRAWN are drawn (the nearest).

const MAX_DRAWN := 20
const EDGE_SLACK_M := 5.0   # a drawn body gives its slot to a nearer row only when it is this much farther (no churn at the edge)
const MAKE_BUDGET_US := 8000   # on_rows makes new bodies for at most this long (at least 1 a call); the rest wait in _waiting, one a frame.
                               # The camp's first rows made every body in one poll: a 657 ms join frame (camp_dusk, 22 Dec 2026).
const STAND := 0
const WALK := 1
const SIT := 2
const SLEEP := 3
const WORK := 4                          # protocol 146: a goblin tribe member at a chore (its "work" clip: gathering, feeding the fire)
const GUARD := 5                         # protocol 146: standing its ground at a weapon in hand, spear forward (its guard clip, models.json "10")
const SPEAR_GUARD_DEG := 15.0            # the spear's angle above level in the guard stance
const CHITTER_S := [2.0, 4.0]            # seconds between a guarding goblin's angry calls
const HISS_GAP_S := 9.0                   # at most one squaring-up hiss per goblin this often
const SEAT_TOP_M := 0.45                 # the chair's seat top above its feet (building_look.gd chair: slats at 0.43, 0.045 thick)
const SEAT_HIPS_ABOVE_M := 0.07          # the hips joint over the seat top, as the player sits (terrain_client.gd, #517)
const SEAT_LIFT_MAX_M := 0.6             # never move the body more than this to meet the seat
const MotionBuffer := preload("res://src/client/motion_buffer.gd")   # goblins are drawn between sent points, as the animals are (Dave 20 Nov 2026: "keep their motions fluid and smooth")
const GeneratedBodyScript := preload("res://src/client/character/generated_body.gd")
const BodyGenerator := preload("res://src/client/character/body_generator.gd")
const DynastyBodyScript := preload("res://src/client/character/dynasty_body.gd")
const BodyModels := preload("res://src/client/character/body_models.gd")
const VARIANTS := 8                  # with --generated-body: this many body types, built once each and shared (see _make_body)
const BuildingLook := preload("res://src/client/building_look.gd")
const WornSync := preload("res://src/client/worn_sync.gd")
const OUTFITS_PATH := "res://data/npcs/outfits.json"
const TITLES_PATH := "res://data/npcs/job_titles.json"   # a town NPC's job title on its name plate (NPC_NEEDS_PLAN N1)
static var _titles: Dictionary = {}
# A town worker at his work spot plays his tool's work clip, a new one every few seconds (Dave 26 Dec 2026: "when they get there they pause a
# lot and stand around a lot"; NPC_NEEDS_PLAN 3.13). Key: the roster's hold_class (server_town.gd _hold_for); "" = no tool (sawing, smithing,
# hauling). DynastyBody CLIP_MAP names only.
const WORK_CLIPS := {"axe": ["chop"], "pick": ["pick_overhead"], "hoe": ["pick_overhead", "crouch"], "shovel": ["crouch", "use"],
	"hammer": ["swing", "use"], "sickle": ["crouch"], "": ["use", "crouch"]}
const HeldItem := preload("res://src/client/held_item.gd")   # look_tool_node: the Wooden spear a camp goblin carries (Dave 20 Nov 2026)
const GOBLIN_SPEAR := "wooden_spear"
const SPEAR_STAFF_DEG := 90.0     # a goblin at rest or at work holds its spear upright, butt down, like a staff
const SPEAR_HOLD_M := 0.3         # the hand holds it this far below the spear's middle (toward the butt)
const GHOST_ALPHA := 0.5           # a ruin's ghost (outfit "ghost" or "ghost:<story>", docs/design/RUIN_GHOSTS.md): its edges at their fullest; its middle about half that
const GHOST_STORIES := "res://data/npcs/ruins.json"   # each story's ghost body, height and width (server_ruins.gd story_index)
const GhostPoint := preload("res://src/client/ghost_point.gd")
const POINT := 6                   # a ghost pointing where its thing lies (server_npcs.gd POINT): it raises its right arm along its heading
const POINT_DOWN_DEG := 25.0       # at the ground over its cache, point_m (3 m) ahead of it
# Cold blue and see-through, like a film ghost (Dave 6 Dec 2026: "I expect them to be a cold ghostly blue translucent. Like a normal movie ghost"):
# a pale rim, fading out toward the feet, its hem rippling (a cheap sway by height, strongest low down: no cloth simulation, works on Low).
# `feet_y` is the ghost's feet (set each frame), `tall_m` its height; `fade` its alpha. Unshaded: its own faint light, seen in the dark.
const GHOST_SHADER := """shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled, world_vertex_coords;
uniform float fade = 0.0;
uniform float feet_y = 0.0;
uniform float tall_m = 1.8;
uniform vec3 cold : source_color = vec3(0.42, 0.66, 1.0);
uniform vec3 rim : source_color = vec3(0.82, 0.93, 1.0);
varying float up;
void vertex() {
	up = clamp((VERTEX.y - feet_y) / tall_m, 0.0, 1.0);
	float low = 1.0 - smoothstep(0.0, 0.55, up);
	float t = TIME * 1.6 + VERTEX.y * 4.0;
	VERTEX.x += sin(t + VERTEX.z * 3.0) * 0.04 * low;
	VERTEX.z += cos(t * 0.8 + VERTEX.x * 3.0) * 0.04 * low;
}
void fragment() {
	float edge = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 2.0);
	ALBEDO = mix(cold, rim, edge);
	ALPHA = fade * (0.92 + 0.08 * sin(TIME * 3.1 + up * 9.0)) * smoothstep(0.02, 0.45, up) * (0.5 + 0.5 * edge);
}
"""
const ShaderPool := preload("res://src/client/shader_pool.gd")
const GHOST_IN_S := 3.0            # it fades in over this when it is first sent (dusk, or back in its ruin)
const GHOST_OUT_S := 10.0          # and out over this when it stops being sent (dawn, or where it led a player)
const FULL_M := 15.0
const HALF_M := 40.0
const QUARTER_M := 70.0
const HURT_BIT := 16                  # protocol 175: on a row's state while the NPC is hurt (server_npcs.gd): it limps, slower, with blood on it
const BEDROLL_BIT := 32               # protocol 209: asleep in the open: the open bedroll under it (server_npcs.gd, QA #214)
const IN_BED_BIT := 64                # protocol 209: asleep in a real bed: on that bed, no bedroll
const ROW_BITS := HURT_BIT | BEDROLL_BIT | IN_BED_BIT
const CAMP_WEAPON := "wooden_club"    # what a camp fighter grabs when the camp is attacked (R-NPC-CAMP-LIFE); held only while it stands its ground
const SHOUTS := ["To arms!", "Hold the line!", "Shoulder to shoulder!", "Drive them off!", "Get back, you brutes!"]
const SHOUT_S := [3.0, 6.0]           # seconds between a camp fighter's shouts

var roster: Dictionary = {}      # id -> {name, role, outfit}
var _outfits: Dictionary = {}    # outfit name -> item ids worn on top of the ragdoll (data/npcs/outfits.json)
var _bodies: Dictionary = {}     # id -> {node, target Vector3, heading, state}
var _fading: Dictionary = {}     # ghost id -> {node, fade}: a ghost no longer sent, fading out before it is freed
signal goblin_called(at: Vector3, mood: String, body: Node3D)   # a camp goblin (its drawn body: the call moves with it)'s angry call (creature_sounds.gd "goblin"): chitter on guard, hiss as it starts
var goblin_maker: Callable       # (variant, look_seed) -> Node3D or null: a goblin tribe member's body (AnimalView.make_goblin), set by the client
var _gap: float = 0.25           # recent seconds between rows, for MotionBuffer
var _rows_at: float = -1.0       # when the last rows came
var make_budget_us: int = MAKE_BUDGET_US   # 0 = no limit (tests that check every body after one call)
var _waiting: Dictionary = {}    # id -> its last row: over this call's make budget, made one a frame in _process (nearest the camera first)


func _exit_tree() -> void:
	BodyGenerator.wait_for_jobs()      # no prewarm job may still be running when the program quits


func _ready() -> void:
	# Dave's body (the default): start reading its file on a loader thread, so the first NPC does not wait for it.
	# (ResourceLoader.exists, not available(): available() loads the 28 MB file on this thread.)
	if ResourceLoader.exists(DynastyBodyScript.GLB):
		var models: Array = []
		var hairs: Array = []

		look_of("")   # reads the table

		for look in _looks.values():
			for wears in [look.get("body", BodyModels.DEFAULT), BodyModels.stand_in(str(look.get("body", "")))]:   # an NPC's own body and the one it wears until that is imported
				if wears != "" and not models.has(wears):
					models.append(wears)

			hairs.append(look.get("hair", ""))

		var town_cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town.json"))   # the town women's hair (server_town.gd _hire)

		if town_cfg is Dictionary:
			hairs.append_array((town_cfg as Dictionary).get("women_hair", []))

		ghost_of("")   # reads the ruin stories

		for story in _ghost_rows:   # the ghosts' own bodies, so the first ghost seen does not wait for its file
			if str(story.get("body", "")) != "" and not models.has(str(story["body"])):
				models.append(str(story["body"]))

		DynastyBodyScript.warm(models.filter(func(m: Variant) -> bool: return BodyModels.pickable(str(m))), hairs)   # the bodies NPCs share and their hair now
		DynastyBodyScript.warm_later(models.filter(func(m: Variant) -> bool: return not BodyModels.pickable(str(m))))   # their own bodies one at a time after the first draw (dynasty_body.gd)
	# The generated body (only when the glb is not there): start building the body types on worker threads now, so no NPC waits for its mesh when it first appears.
	else:
		for variant in range(VARIANTS):
			BodyGenerator.prewarm(BodyGenerator.genome_from_seed(variant), 0.045, false)
			BodyGenerator.prewarm(BodyGenerator.genome_from_seed(variant), BodyGenerator.lod_voxel(2), false)     # the far level (Plan 18)


func on_roster(rows: Array) -> void:
	roster.clear()
	_town_looks.clear()   # a town id comes again after a reset or on another server: never keep an old row's body

	for row in rows:
		roster[str(row[0])] = {"name": str(row[1]), "role": str(row[2]), "outfit": str(row[3]), "hold": str(row[4]) if row.size() > 5 else "", "hold_class": str(row[5]) if row.size() > 5 else "",
			"sick": str(row[8]) if row.size() > 8 else ""}   # "tag|cures" while sick (the healer's rounds; npc_inspect.gd)

		_refresh_plate(str(row[0]))   # a body made before its roster row showed no name; now it gets it (Dave 26 Dec 2026: no raw ids)

		if row.size() > 7 and str(row[6]) != "":   # a town woman (Dave 20 Dec 2026: "even men/women"): her body and hair, as npcs.json gives the camp's
			_town_looks[str(row[0])] = {"body": str(row[6]), "hair": str(row[7]), "busy": ["idle"]}


# The name plate: the NPC's name, and for a town NPC its job title on a second line ("Corin Ashvale" / "Sawyer"). Never the raw id
# (Dave 26 Dec 2026: "actual Names not like logger_One_TownWorker"): with no roster row yet the plate is empty until on_roster fills it.
static func plate_text(id: String, info: Dictionary) -> String:
	var shown: String = str(info.get("name", ""))
	var title: String = job_title(id, str(info.get("role", "")), str(info.get("outfit", "")))

	if title == "" or shown == "":
		return shown if shown != "" else title

	return "%s\n%s" % [shown, title]


# A town NPC's job title from data/npcs/job_titles.json (role:outfit first, then role); "" for the camp, ghosts and creatures.
static func job_title(id: String, role: String, outfit: String) -> String:
	if not id.begins_with("town_"):
		return ""

	if _titles.is_empty():
		var file: FileAccess = FileAccess.open(TITLES_PATH, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(file.get_as_text()) if file != null else null
		_titles = (parsed as Dictionary).get("titles", {"-": ""}) if parsed is Dictionary else {"-": ""}

	return str(_titles.get("%s:%s" % [role, outfit], _titles.get(role, "")))


func _refresh_plate(id: String) -> void:
	if not _bodies.has(id):
		return

	var plate: Label3D = (_bodies[id]["node"] as Node3D).get_node_or_null("Plate") as Label3D

	if plate != null:
		plate.text = plate_text(id, roster.get(id, {}))


func on_rows(rows: Array) -> void:
	var seen: Dictionary = {}
	var now_s: float = float(Time.get_ticks_usec()) / 1.0e6

	if _rows_at >= 0.0:
		_gap = lerpf(_gap, clampf(now_s - _rows_at, 0.05, 0.5), 0.2)

	_rows_at = now_s
	rows = _nearest_first(rows)
	var make_from: int = Time.get_ticks_usec()
	var made: int = 0
	_waiting.clear()   # these rows replace the last ones: an id no longer sent is not made

	for rank in rows.size():
		var row: Array = rows[rank]
		var id: String = str(row[0])
		seen[id] = true

		if not _bodies.has(id) and _fading.has(id):   # a ghost sent again while it faded: it fades back in from where it was
			_bodies[id] = {"node": _fading[id]["node"], "target": row[1], "heading": float(row[2]), "state": int(row[3]) & ~ROW_BITS, "samples": [], "fade": float(_fading[id]["fade"])}
			_fading.erase(id)

		if not _bodies.has(id):
			if rank >= MAX_DRAWN or _bodies.size() >= MAX_DRAWN or (not BodyModels.pickable(_body_model(id)) and not DynastyBodyScript.ready_to_make(_body_model(id))):
				continue   # its own body still loading: it is drawn once its file is read, never by the main thread waiting for it

			if made > 0 and make_budget_us > 0 and Time.get_ticks_usec() - make_from > make_budget_us:
				_waiting[id] = row   # this call's time to make bodies is used: _process makes it in a later frame
				continue

			made += 1
			_add_body(id, row)

		_bodies[id]["target"] = row[1]
		_bodies[id]["heading"] = float(row[2])
		_bodies[id]["state"] = int(row[3]) & ~ROW_BITS
		_bodies[id]["hurt"] = (int(row[3]) & HURT_BIT) != 0
		_bodies[id]["bed"] = 1 if (int(row[3]) & BEDROLL_BIT) != 0 else (2 if (int(row[3]) & IN_BED_BIT) != 0 else 0)
		MotionBuffer.push(_bodies[id]["samples"], row[1], float(row[2]), now_s, _gap)

	for id in _bodies.keys():
		if not seen.has(id):
			if (_bodies[id]["node"] as Node3D).has_meta("ghost"):
				_fading[id] = {"node": _bodies[id]["node"], "fade": float(_bodies[id].get("fade", 1.0))}
			else:
				_bodies[id]["node"].queue_free()

			_bodies.erase(id)


# The rows nearest the camera first, and room made for them (busy town audit 23 Dec 2026: the server sends every NPC within 120 m unsorted,
# and the first MAX_DRAWN rows took the slots, so one next to the player could go undrawn). A drawn body outside the nearest MAX_DRAWN is
# freed only when a nearer row needs its slot and the body is EDGE_SLACK_M farther than that row: one at the edge is not freed and made again every send.
func _nearest_first(rows: Array) -> Array:
	var camera: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null

	if camera == null or rows.size() <= 1:
		return rows

	var eye: Vector3 = camera.global_position
	var sorted: Array = rows.duplicate()
	sorted.sort_custom(func(x, y): return _flat_d2(x[1], eye) < _flat_d2(y[1], eye))
	var wanted: Dictionary = {}
	var needs: Array = []   # flat distances of the nearest rows with no body, nearest first

	for i in mini(sorted.size(), MAX_DRAWN):
		var id: String = str(sorted[i][0])
		wanted[id] = true

		if not _bodies.has(id):
			needs.append(sqrt(_flat_d2(sorted[i][1], eye)))

	var room: int = MAX_DRAWN - _bodies.size()

	if needs.size() <= room:
		return sorted

	var spare: Array = []   # [flat distance, id] of drawn bodies outside the nearest, farthest first

	for id in _bodies:
		if not wanted.has(id):
			spare.append([sqrt(_flat_d2((_bodies[id]["node"] as Node3D).position, eye)), id])

	spare.sort_custom(func(x, y): return float(x[0]) > float(y[0]))
	var freed: int = 0

	for need_m in needs.slice(maxi(room, 0)):   # the free slots go to the nearest needs (on_rows makes in this order); these need a freed one
		if freed >= spare.size() or float(spare[freed][0]) <= float(need_m) + EDGE_SLACK_M:
			break   # no drawn body clearly farther: nothing swaps at the edge

		var id: String = str(spare[freed][1])
		(_bodies[id]["node"] as Node3D).queue_free()   # a ghost too: sent again, a faded ghost would take its slot back (on_rows)
		_bodies.erase(id)
		freed += 1

	return sorted


static func _flat_d2(at: Vector3, eye: Vector3) -> float:
	return Vector2(at.x - eye.x, at.z - eye.z).length_squared()


# A new body for `id` at its row's place, drawn from the next frame.
func _add_body(id: String, row: Array) -> void:
	var t0: int = Time.get_ticks_msec()
	var node: Node3D = _make_body(id)

	if Time.get_ticks_msec() - t0 >= 100:   # the join's first NPC (#2791 Lane A: "npcs 941"): which body, so a slow one can be found
		FreezeWatchScript.printer.line("NPC view: the body of %s (%s) took %d ms to make" % [id, _body_model(id), Time.get_ticks_msec() - t0])
	node.position = row[1]
	add_child(node)
	_bodies[id] = {"node": node, "target": row[1], "heading": float(row[2]), "state": int(row[3]) & ~ROW_BITS, "samples": [], "fade": 0.0}


# One waiting body a frame (see MAKE_BUDGET_US), the one nearest the camera first.
func _make_waiting() -> void:
	if _waiting.is_empty():
		return

	if _bodies.size() >= MAX_DRAWN:
		_waiting.clear()
		return

	var camera: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	var eye: Vector3 = camera.global_position if camera != null else Vector3.ZERO
	var pick: String = ""
	var pick_d: float = INF

	for id in _waiting:
		var d: float = eye.distance_squared_to(_waiting[id][1])

		if d < pick_d:
			pick_d = d
			pick = id

	var row: Array = _waiting[pick]
	_waiting.erase(pick)

	if _bodies.has(pick):
		return

	_add_body(pick, row)
	_bodies[pick]["hurt"] = (int(row[3]) & HURT_BIT) != 0
	_bodies[pick]["bed"] = 1 if (int(row[3]) & BEDROLL_BIT) != 0 else (2 if (int(row[3]) & IN_BED_BIT) != 0 else 0)
	MotionBuffer.push(_bodies[pick]["samples"], row[1], float(row[2]), _rows_at, _gap)   # stamped when its row came, as on_rows does


# Every body within `reach` (flat) of `point`, nearest first, as nearest() gives one: [{"id", "name", "pos"}].
func within(point: Vector3, reach: float) -> Array:
	var out: Array = []

	for id in _bodies:
		var at: Vector3 = _bodies[id]["target"]
		var d: float = Vector2(at.x - point.x, at.z - point.z).length()

		if d <= reach:
			out.append({"id": id, "name": str(roster.get(id, {}).get("name", id)), "pos": at, "d": d})

	out.sort_custom(func(x, y): return float(x["d"]) < float(y["d"]))
	return out


# The nearest NPC within reach of a point: {"id", "name", "pos"} or {}.
func nearest(point: Vector3, reach: float) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = reach

	for id in _bodies:
		var d: float = Vector2(_bodies[id]["target"].x - point.x, _bodies[id]["target"].z - point.z).length()

		if d <= best_d:
			best_d = d
			best = {"id": id, "name": str(roster.get(id, {}).get("name", id)), "pos": _bodies[id]["target"]}

	return best


# Where this view's bodies walked since the last call (grass trails, Dave 2026-10-21): a point a little behind each one that moved, within
# max_m of `from`, so no blade drops flat in front of anyone. Costs one distance test per body.
func trail_points(from: Vector3, max_m: float) -> Array:
	var out: Array = []

	for id in _bodies:
		var b: Dictionary = _bodies[id]
		var at: Vector3 = b["node"].position
		var last: Vector3 = b.get("trail_at", at)
		var step: Vector3 = Vector3(at.x - last.x, 0.0, at.z - last.z)

		if step.length() < 0.5 or from.distance_to(at) > max_m:
			continue

		b["trail_at"] = at
		out.append(at - step.normalized() * 0.6)

	return out


func drawn_count() -> int:
	return _bodies.size()


func _process(delta: float) -> void:
	var t: int = FrameProbe.start()
	DynastyBodyScript.pump()
	_make_waiting()
	_process_body(delta)
	FrameProbe.stop("npcs", t)


# A ghost's look: every mesh of its body drawn with its one cold blue see-through material (GHOST_SHADER), no shadow; `fade` 0..1 of GHOST_ALPHA.
static func ghost_look(root: Node3D, fade: float, meshes: bool = true) -> void:
	var mat: ShaderMaterial = root.get_meta("ghost_mat") if root.has_meta("ghost_mat") else null

	if mat == null:
		mat = ShaderMaterial.new()
		mat.shader = ShaderPool.shared(GHOST_SHADER)
		mat.set_shader_parameter("tall_m", 1.8 * float(root.get_meta("ghost_tall", 1.0)))
		root.set_meta("ghost_mat", mat)

	mat.set_shader_parameter("fade", GHOST_ALPHA * clampf(fade, 0.0, 1.0))
	mat.set_shader_parameter("feet_y", root.global_position.y if root.is_inside_tree() else root.position.y)

	if not meshes:
		return   # a frame's fade: the meshes have the material (given when made and at the once-a-second dress check)

	for mesh in root.find_children("*", "MeshInstance3D", true, false):
		if (mesh as MeshInstance3D).material_override != mat:
			(mesh as MeshInstance3D).material_override = mat
			(mesh as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _process_body(delta: float) -> void:
	for id in _fading.keys():
		_fading[id]["fade"] = float(_fading[id]["fade"]) - delta / GHOST_OUT_S

		if float(_fading[id]["fade"]) <= 0.0:
			_fading[id]["node"].queue_free()
			_fading.erase(id)
		else:
			ghost_look(_fading[id]["node"], float(_fading[id]["fade"]), false)

	var camera: Camera3D = get_viewport().get_camera_3d()
	var eye: Vector3 = camera.global_position if camera != null else Vector3.ZERO
	var frame: int = Engine.get_process_frames()

	for id in _bodies:
		var body: Dictionary = _bodies[id]
		var node: Node3D = body["node"]
		var state: int = body["state"]

		if node.has_meta("goblin"):
			_process_goblin(node, body, delta)
			continue

		if node.has_meta("ghost"):
			if float(body.get("fade", 1.0)) < 1.0:
				body["fade"] = minf(float(body.get("fade", 0.0)) + delta / GHOST_IN_S, 1.0)

			ghost_look(node, float(body["fade"]), false)   # its feet move with it: the fade toward them follows
			_ghost_point(node, body, delta)

		var before: Vector3 = node.position
		node.position = node.position.lerp(body["target"], clampf(delta * 6.0, 0.0, 1.0))
		node.rotation.y = lerp_angle(node.rotation.y, -float(body["heading"]) - PI * 0.5, clampf(delta * 8.0, 0.0, 1.0))
		if not body.has("rig"):   # the body's parts, found once (client loops audit item 6: three node lookups a frame an NPC)
			body["rig"] = node.get_node("Rig")
			body["bed_node"] = node.get_node("Bed")
			node.get_node("Chair").visible = false   # a sitter sits on the camp's own fixed chairs (caravan_wagons.gd, R-NPC-CAMP-WAGONS): no chair comes out with it

		var ragdoll: Node3D = body["rig"]
		(body["bed_node"] as Node3D).visible = state == SLEEP and int(body.get("bed", 0)) == 1   # the open bedroll only in the open, never over a real bed (QA #214)
		var pace: float = lerpf(float(body.get("pace", 0.0)), Vector2(node.position.x - before.x, node.position.z - before.z).length() / maxf(delta, 0.001), clampf(delta * 5.0, 0.0, 1.0))
		body["pace"] = pace
		# On the chair, not on the ground inside it (Dave 10 Nov 2026: "Edda is still sitting on the ground"): the chair clip, hips on the seat.
		var clip: String = "lie" if state == SLEEP else (_sit_clip(ragdoll) if state == SIT else "idle")   # a pointing ghost (POINT) stands in its idle, its arm raised over it

		if state == WORK:
			clip = _busy_clip(id, body, delta)

		if state == WALK or ((state == STAND or state == WORK) and pace > 0.5):
			clip = "run" if pace > 5.0 else ("jog" if pace > 2.2 else ("walk" if pace > 0.4 else "idle"))

		if ragdoll.current() != clip and not ragdoll.is_one_shot_playing():
			ragdoll.play(clip, 1.0, 0.25)

		_camp_fight(node, ragdoll, body, state == GUARD, delta)
		_town_tool(node, ragdoll, str(id))
		_hurt_look(node, ragdoll, bool(body.get("hurt", false)), clip, delta)

		var lift: float = ([0.02, 0.06, 0.25][clampi(int(body.get("bed", 0)), 0, 2)] if state == SLEEP else (seat_lift(node, ragdoll) if state == SIT else 0.0))   # lying on the ground, on the open bedroll, on a real bed; sitting on the chair
		ragdoll.position.y = lerpf(ragdoll.position.y, lift, clampf(delta * 4.0, 0.0, 1.0))
		var player: AnimationPlayer = ragdoll.animation_player
		player.speed_scale = (clampf(pace / 1.4, 0.5, 1.7) * (0.7 if bool(body.get("hurt", false)) else 1.0)) if clip == "walk" else (clampf(pace / 3.2, 0.8, 1.6) if clip == "jog" else (clampf(pace / 8.6, 0.55, 2.0) if clip == "run" else 1.0))   # run: the clip at its toes' own 8.6 m/s, as the player (avatar_driver RUN_CLIP_PACE, R-MOVE-RUN-STRIDE)
		var distance: float = eye.distance_to(node.global_position)
		body["far_t"] = float(body.get("far_t", randf())) - delta

		if float(body["far_t"]) <= 0.0:
			# One look a second: dress the body for its distance (far bodies skip the detail parts; a few metres of hysteresis).
			body["far_t"] = 1.0
			var far: bool = WornSync.far_after(distance, bool(body.get("far", false)))
			body["far"] = far

			if ragdoll.has_method("set_far"):
				ragdoll.set_far(far)

			if not BodyModels.own_clothes(str(ragdoll.get("model"))):   # a trainer's own body is clothed in its mesh
				WornSync.apply(ragdoll, _worn_of(str(roster.get(id, {}).get("outfit", ""))), far)

			if node.has_meta("ghost"):
				ghost_look(node, float(body.get("fade", 1.0)))   # a far or near swap may have made new meshes

		var every: int = 1 if distance <= FULL_M else (2 if distance <= HALF_M else (4 if distance <= QUARTER_M else 0))
		body["owed"] = float(body.get("owed", 0.0)) + delta

		if every > 0 and (frame + int(id.hash() & 3)) % every == 0:
			player.advance(float(body["owed"]))
			body["owed"] = 0.0
		elif every == 0:
			body["owed"] = 0.0


# A camp NPC at work (state WORK, Dave 6 Dec 2026, R-NPC-CAMP-LIFE: "Look like they are working on stuff"): one of its own npcs.json busy
# clips (DynastyBody CLIP_MAP names: use, crouch, chop, pick_overhead, drink, jab, swing, idle), a new one every few seconds. A one-shot clip
# plays again each time it ends, so the work goes on.
func _busy_clip(id: String, body: Dictionary, delta: float) -> String:
	body["busy_t"] = float(body.get("busy_t", 0.0)) - delta

	if float(body["busy_t"]) <= 0.0 or not body.has("busy_clip"):
		var clips: Array = work_clips(str(roster.get(id, {}).get("hold_class", ""))) if id.begins_with("town_") else look_of(id).get("busy", ["idle"])
		body["busy_t"] = randf_range(5.0, 10.0)
		body["busy_clip"] = str(clips[randi() % clips.size()]) if not clips.is_empty() else "idle"

	return str(body["busy_clip"])


# The work clips of a town worker who holds a tool of this class (WORK_CLIPS; an unknown class: the no-tool clips). Never "idle".
static func work_clips(hold_class: String) -> Array:
	return WORK_CLIPS.get(hold_class, WORK_CLIPS[""])


# A town worker's tool in his right hand (server_town.gd _hold_for, in the roster; Dave 21 Dec 2026: the path maker holds a wooden hoe, the
# one who clears trees and stumps an axe). Swapped when the roster says another tool; none when the roster says none.
func _town_tool(node: Node3D, ragdoll: Node3D, id: String) -> void:
	var want: String = str(roster.get(id, {}).get("hold", ""))

	if str(node.get_meta("tool_id", "")) == want:
		return

	node.set_meta("tool_id", want)

	if node.has_meta("tool"):
		var old: Node3D = node.get_meta("tool") as Node3D

		if is_instance_valid(old):
			old.queue_free()

		node.remove_meta("tool")

	var mount: Node3D = ragdoll.get("hand_mount_r") as Node3D

	if want == "" or mount == null:
		return

	var tool: Node3D = HeldItem.look_tool_node(want)

	if tool == null:
		return

	var cls: String = str(roster.get(id, {}).get("hold_class", ""))
	mount.add_child(tool)
	HeldItem.third_hold(tool, "axe" if cls in ["axe", "pick"] else "other", HeldItem.third_carry(want, cls))
	node.set_meta("tool", tool)


# A camp NPC standing its ground at a raid (state GUARD from a human, server_npcs.gd _defend; Dave 6 Dec 2026, R-NPC-CAMP-LIFE: "grab weapons and
# fight off the Goblins, shouting at them and attacking them"): a club in the right hand, a swing now and then, and a shout over its head.
# shortcut: words only, no shout sound yet; the swing is the hammer swing clip.
func _camp_fight(node: Node3D, ragdoll: Node3D, body: Dictionary, guarding: bool, delta: float) -> void:
	var club: Node3D = null

	if node.has_meta("club"):
		club = node.get_meta("club") as Node3D

	if not guarding and club == null and not node.has_node("Shout"):
		return   # never in a fight: nothing to do

	if guarding and club == null and not node.has_meta("no_club") and ragdoll.get("hand_mount_r") != null:
		club = HeldItem.look_tool_node(CAMP_WEAPON)
		node.set_meta("no_club", club == null)   # no look: it fights bare-handed, and is not asked again

		if club != null:
			(ragdoll.get("hand_mount_r") as Node3D).add_child(club)
			HeldItem.third_hold(club, "other", HeldItem.third_carry(CAMP_WEAPON, ""))
			node.set_meta("club", club)

	if club != null:
		club.visible = guarding

	var shout: Label3D = node.get_node_or_null("Shout") as Label3D

	if not guarding:
		if shout != null:
			shout.visible = false
		return

	if shout == null:
		shout = Label3D.new()
		shout.name = "Shout"
		shout.font_size = 56
		shout.pixel_size = 0.008
		shout.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		shout.position = Vector3(0.0, 2.4, 0.0)
		shout.modulate = Color(1.0, 0.55, 0.4)
		shout.outline_size = 10
		node.add_child(shout)

	body["shout_t"] = float(body.get("shout_t", 0.0)) - delta

	if float(body["shout_t"]) <= 0.0:
		body["shout_t"] = randf_range(SHOUT_S[0], SHOUT_S[1])
		shout.text = str(SHOUTS[randi() % SHOUTS.size()])
		shout.visible = true

		if not ragdoll.is_one_shot_playing():
			ragdoll.play("swing", 1.0, 0.1)
	elif float(body["shout_t"]) < 1.0:
		shout.visible = false


# A hurt NPC (HURT_BIT; Dave: "If they get hurt they should limp, move slow and have blood stains on them"): the server walks it at half speed,
# its walk sways side to side in a limp, and dark red stains show on its body. shortcut: the stains are blotches on the body, not a decal on the clothes.
func _hurt_look(_node: Node3D, ragdoll: Node3D, hurt: bool, clip: String, delta: float) -> void:
	var stains: Node3D = ragdoll.get_node_or_null("Blood") as Node3D   # the stains hang on the rig (below): a look on the body node never found them, so a hurt NPC got new stains every frame and kept them once healed

	if not hurt and stains == null and ragdoll.rotation.z == 0.0:
		return   # never hurt: nothing to do

	if hurt and stains == null:
		stains = Node3D.new()
		stains.name = "Blood"
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.albedo_color = Color(0.38, 0.03, 0.03)
		mat.roughness = 0.6

		for spot in [Vector3(0.12, 1.15, -0.13), Vector3(-0.1, 0.95, -0.14), Vector3(0.09, 0.55, -0.09), Vector3(-0.15, 1.3, 0.1)]:
			var blot: MeshInstance3D = MeshInstance3D.new()
			var shape: SphereMesh = SphereMesh.new()
			shape.radius = 0.06
			shape.height = 0.05
			blot.mesh = shape
			blot.material_override = mat
			blot.position = spot
			stains.add_child(blot)

		ragdoll.add_child(stains)

	if stains != null:
		stains.visible = hurt

	var sway: float = sin(float(Time.get_ticks_msec()) / 1000.0 * 4.5) * 0.09 if hurt and clip == "walk" else 0.0
	ragdoll.rotation.z = lerpf(ragdoll.rotation.z, sway, clampf(delta * 8.0, 0.0, 1.0))


# A goblin tribe member (outfit "goblin:<variant>"): drawn a little in the past on the line between its sent points (MotionBuffer, as the
# animals since animals part 2), so it walks at a steady speed with no lunge after each send; its turn is eased, and it plays its model's idle,
# walk or run clip by the measured speed (data/animals/models.json goblin clips "0", "walk", "run"), cross-faded, on the model's own player.
func _process_goblin(node: Node3D, body: Dictionary, delta: float) -> void:
	var before: Vector3 = node.position
	var drawn: Array = MotionBuffer.at(body["samples"], float(Time.get_ticks_usec()) / 1.0e6 - MotionBuffer.delay_s(_gap)) if not (body["samples"] as Array).is_empty() else [body["target"], body["heading"]]
	node.position = drawn[0]
	node.rotation.y = lerp_angle(node.rotation.y, -float(drawn[1]) - PI * 0.5, clampf(delta * 8.0, 0.0, 1.0))
	var pace: float = lerpf(float(body.get("pace", 0.0)), Vector2(node.position.x - before.x, node.position.z - before.z).length() / maxf(delta, 0.001), clampf(delta * 5.0, 0.0, 1.0))
	body["pace"] = pace
	var model: Node3D = node.get_node_or_null("Goblin")
	var player: AnimationPlayer = model.get_meta("player") as AnimationPlayer if model != null and model.has_meta("player") else null

	if player == null:
		return

	var roles: Dictionary = player.get_meta("roles", {})
	var role: String = "run" if pace > 2.2 else ("walk" if pace > 0.4 else "0")
	var state: int = int(body["state"])

	if role == "0" and state == WORK and roles.has("work"):
		role = "work"   # at a chore: gathering, kneeling at the fire, at the chest or a rack
	elif role == "0" and state == GUARD and roles.has("10"):
		role = "10"     # its guard stance (Skritch's Combat_Stance, Rukz's Alert)

	node.set_meta("spear_deg", SPEAR_GUARD_DEG if state == GUARD else SPEAR_STAFF_DEG)
	_chitter(node, body, state, delta)
	var clip: String = str(roles.get(role, roles.get("0", "")))

	if clip != "" and player.current_animation != clip:
		player.play(clip, 0.3)

	var ref: float = float(player.get_animation(clip).get_meta("travel_mps", 0.0)) if clip != "" and player.has_animation(clip) and role != "0" else 0.0
	player.speed_scale = clampf(pace / ref, 0.5, 2.0) if ref > 0.0 else 1.0
	_hold_spear(node, delta)


# A guarding goblin calls angrily every CHITTER_S (a hiss as it first squares up), through the creature voices (rate limited there).
func _chitter(node: Node3D, body: Dictionary, state: int, delta: float) -> void:
	if state != GUARD:
		body["chitter"] = -1.0
		return

	var wait: float = float(body.get("chitter", -1.0))

	if wait < 0.0:
		var now: float = Time.get_ticks_msec() / 1000.0

		if now - float(body.get("hissed", -INF)) >= HISS_GAP_S:   # one hiss as it squares up, not one per flicker at the edge of spook_m
			body["hissed"] = now
			goblin_called.emit(node.global_position, "threat", node)

		wait = randf_range(CHITTER_S[0], CHITTER_S[1])

	wait -= delta

	if wait <= 0.0:
		goblin_called.emit(node.global_position, "alert", node)
		wait = randf_range(CHITTER_S[0], CHITTER_S[1])

	body["chitter"] = wait


# The spear rides the right hand (its bone moves it with every clip) but keeps its own steady angle from the body's facing, as the player's spear
# does (held_item.gd _aim_spear): upright like a staff, eased toward `spear_deg` (a later guard stance points it ahead), so no clip twists it into
# the fist. Its size follows the goblin's.
func _hold_spear(node: Node3D, delta: float) -> void:
	var spear: Node3D = node.get_meta("spear", null) as Node3D

	if spear == null or not spear.is_inside_tree():
		return

	var want: float = float(node.get_meta("spear_deg", SPEAR_STAFF_DEG))
	var deg: float = lerpf(float(node.get_meta("spear_now", want)), want, clampf(delta * 4.0, 0.0, 1.0))
	node.set_meta("spear_now", deg)
	var size: float = (node.get_node("Goblin") as Node3D).global_basis.get_scale().y
	var turn: Basis = node.global_basis.orthonormalized() * Basis(Vector3.RIGHT, deg_to_rad(deg))   # the spear's point (-Z) turned up from the body's front
	var hand: Vector3 = (spear.get_parent() as Node3D).global_position
	spear.global_transform = Transform3D(turn.scaled(Vector3.ONE * size), hand + turn * Vector3(0.0, 0.0, -SPEAR_HOLD_M * size))


# The sitting clip: on the chair (the clip the player sits on a seat with) when the body has it, else the ground sit.
static func _sit_clip(ragdoll: Node3D) -> String:
	var player: AnimationPlayer = ragdoll.get("animation_player") as AnimationPlayer
	return "sit_chair" if player != null and player.has_animation("sit_chair") else "sit"


# How high the rig must stand in its NPC node so the posed hips joint rests SEAT_HIPS_ABOVE_M over the chair's seat (the chair stands
# on the node's ground): measured from the skeleton, so it holds for any body, clip or bone lengths, as terrain_client.gd does for
# the player. The rig's current lift is part of the measurement, so the answer is where it should be, not a step.
static func seat_lift(node: Node3D, ragdoll: Node3D) -> float:
	var skel: Skeleton3D = ragdoll.get("skeleton") as Skeleton3D

	if skel == null or not skel.is_inside_tree():
		return 0.0

	var hips: int = skel.find_bone("mixamorig_Hips")

	if hips < 0:
		return 0.0

	var hips_y: float = (node.global_transform.affine_inverse() * (skel.global_transform * skel.get_bone_global_pose(hips).origin)).y
	return clampf(ragdoll.position.y + SEAT_TOP_M + SEAT_HIPS_ABOVE_M - hips_y, -SEAT_LIFT_MAX_M, SEAT_LIFT_MAX_M)


# The worn items of an outfit name (data/npcs/outfits.json), read once.
func _worn_of(outfit: String) -> Array:
	if outfit.begins_with("ghost"):
		outfit = "ghost"   # a story's ghost ("ghost:<n>") on a stand-in body wears the ghost outfit

	if _outfits.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(OUTFITS_PATH))
		_outfits = parsed if typeof(parsed) == TYPE_DICTIONARY else {"": []}

	return WornSync.known_ids(_outfits.get(outfit, []))


# The body an NPC wears (Dave 4 Nov 2026: "NPCs can use your body by randomizing all the sliders"): Dave's own Dynasty body, the same one the player wears, with every creator
# slider (body, width and face) and the skin drawn at random from the NPC's id, so each townsperson looks different and keeps the same look every visit. The shaped mesh with
# the width and face blend shapes is shared by every Dynasty body; each NPC only sets its own weights and bone lengths. When the glb is not
# imported the NPCs wear the generated body (a few shared body types).
static func genome_of(id: String) -> Dictionary:
	var g: Dictionary = BodyGenerator.genome_from_seed(id.hash())
	g["bust"] = BodyGenerator.BUST_NONE      # no bust slider on an NPC: Body A has none, Body B's own mesh has her shape (20 Nov 2026)
	g["hair_model"] = str(look_of(id).get("hair", ""))   # npcs.json "hair": a hair_models.gd style, fitted to the body as a player's is
	return g


const ROSTER_PATH := "res://data/npcs/npcs.json"
static var _looks: Dictionary = {}       # npc id -> {"body", "hair"} from data/npcs/npcs.json (client only: the server never sends them)
static var _town_looks: Dictionary = {}  # town NPC id -> {"body", "hair"} from the last roster (server_town.gd: a town woman), read before _looks


# An NPC's own body model and hair (Dave 1 Dec 2026: "We should change Edda's model to a female now"): npcs.json "body" (a body_models.gd id,
# Body A when left out) and "hair" (none when left out).
static func look_of(id: String) -> Dictionary:
	if _town_looks.has(id):
		return _town_looks[id]

	if _looks.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ROSTER_PATH))
		_looks[""] = {}

		for row in (parsed as Dictionary).get("npcs", []) if parsed is Dictionary else []:
			_looks[str(row.get("id", ""))] = {"body": str(row.get("body", BodyModels.DEFAULT)), "hair": str(row.get("hair", "")), "busy": row.get("busy", ["idle"])}

	return _looks.get(id, {})


static func make_rig(id: String, model: String = "") -> Node3D:
	if DynastyBodyScript.available():
		var body: Node3D = DynastyBodyScript.new(model if model != "" else str(look_of(id).get("body", BodyModels.DEFAULT)))   # an unknown or unimported model wears its stand-in or Body A

		if not BodyModels.own_clothes(str(body.get("model"))):   # a trainer's own body keeps the shape it was made with
			body.set_proportions(genome_of(id))

		return body

	return GeneratedBodyScript.new(BodyGenerator.genome_from_seed(id.hash() % VARIANTS), 0.045, false, true)


# The body model an NPC wears (make_rig): a ghost's from its story, else its own (npcs.json), "" for the default.
func _body_model(id: String) -> String:
	var outfit: String = str(roster.get(id, {}).get("outfit", ""))

	if outfit.begins_with("ghost") and str(ghost_of(outfit).get("body", "")) != "":
		return str(ghost_of(outfit)["body"])

	return str(look_of(id).get("body", BodyModels.DEFAULT))


func _make_body(id: String) -> Node3D:
	var info: Dictionary = roster.get(id, {})
	var goblin: Node3D = _make_goblin(id, str(info.get("outfit", "")), str(info.get("name", id)))

	if goblin != null:
		return goblin

	var root: Node3D = Node3D.new()
	var outfit: String = str(info.get("outfit", ""))
	var ghost: Dictionary = ghost_of(outfit) if outfit.begins_with("ghost") else {}
	var ragdoll: Node3D = make_rig(id, str(ghost.get("body", "")))
	ragdoll.name = "Rig"
	ragdoll.rotation.y = 0.0
	root.add_child(ragdoll)

	if outfit.begins_with("ghost"):
		outfit = "ghost"   # a stand-in body wears the ghost outfit (outfits.json)
		var tall: float = float(ghost.get("height", 1.0))
		var wide: float = float(ghost.get("width", 1.0))
		ragdoll.scale = Vector3(wide, tall, wide)   # each story's ghost its own height and build (ruins.json)
		root.set_meta("ghost_tall", tall)
	var coat: Color = Color(0.36, 0.3, 0.22) if outfit == "merchant" else (Color(0.3, 0.32, 0.38) if outfit == "guard" else Color(0.4, 0.34, 0.28))
	var trousers: Color = Color(0.22, 0.2, 0.19) if outfit == "guard" else Color(0.27, 0.22, 0.17)
	var h: int = id.hash()
	var shade: float = 1.0 + (float(h & 255) / 255.0 - 0.5) * 0.35
	var skin: Color = Color(0.78, 0.62, 0.5).lerp(Color(0.5, 0.36, 0.28), float((h >> 8) & 255) / 255.0 * 0.6)

	if not BodyModels.own_clothes(str(ragdoll.get("model"))):   # a trainer's own body is clothed and coloured in its mesh
		ragdoll.dress(skin, Color(coat.r * shade, coat.g * shade, coat.b * shade), Color(trousers.r * shade, trousers.g * shade, trousers.b * shade))
		WornSync.apply(ragdoll, _worn_of(outfit), false)

	ragdoll.animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	ragdoll.play("idle")
	# A bed under a sleeper out in the open (shown by state); a camp NPC sleeps in its wagon, unseen, and sits on the camp's fixed chairs, so
	# its Chair stays hidden (R-NPC-CAMP-WAGONS, Dave 11 Dec 2026: chairs "permanently set by the fires", never pulled out).
	var chair: Node3D = BuildingLook.chair()
	chair.name = "Chair"
	chair.visible = false
	root.add_child(chair)
	var bed: Node3D = BuildingLook.open_bedroll()   # an open bedroll, not a wooden bed frame out in a field (QA #214: sleepers looked dead on the bare ground)
	bed.name = "Bed"
	bed.visible = false
	root.add_child(bed)
	var label: Label3D = Label3D.new()
	label.name = "Plate"
	label.text = plate_text(id, info)
	plate_look(label)
	label.no_depth_test = false           # Dave, build 612: names showed through the walls of a hole
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = Vector3(0.0, 2.05 * float(root.get_meta("ghost_tall", 1.0)), 0.0)
	label.modulate = Color(1.0, 0.95, 0.8)
	label.outline_size = 8
	root.add_child(label)

	if outfit == "ghost":
		root.set_meta("ghost", true)
		label.modulate = Color(0.85, 0.9, 1.0, 0.6)
		ghost_look(root, 0.0)

	return root


# Name plates (WORST_TEN item 5, 1 Jan 2027): 48 px at 0.008 m a pixel made a line about 0.38 m tall, taller than a head, printed over the next
# name and over far trees. Half size now, and gone by about 20 m: Godot fades over PLATE_FADE_M +- PLATE_FADE_MARGIN_M (16 to 20 m).
const PLATE_PIXEL_M := 0.004
const PLATE_FADE_M := 18.0
const PLATE_FADE_MARGIN_M := 2.0


static func plate_look(label: Label3D) -> void:
	label.font_size = 48
	label.pixel_size = PLATE_PIXEL_M
	label.visibility_range_end = PLATE_FADE_M
	label.visibility_range_end_margin = PLATE_FADE_MARGIN_M
	label.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


# A ghost's story row (ruins.json "stories"): {"body", "height", "width"}; {} for a plain "ghost" outfit or an unknown story.
static var _ghost_rows: Array = []


static func ghost_of(outfit: String) -> Dictionary:
	if _ghost_rows.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(GHOST_STORIES))
		_ghost_rows = (parsed as Dictionary).get("stories", []) if parsed is Dictionary else []

	var n: int = int(outfit.substr(6)) if outfit.begins_with("ghost:") else -1
	return _ghost_rows[n] if n >= 0 and n < _ghost_rows.size() else {}


# A ghost's pointing arm (ghost_point.gd): added to its skeleton the first time, raised while the server says it points, lowered after.
func _ghost_point(node: Node3D, body: Dictionary, delta: float) -> void:
	var point: Variant = node.get_meta("ghost_point") if node.has_meta("ghost_point") else null

	if point == null:
		var sk: Skeleton3D = node.get_node("Rig").get("skeleton") as Skeleton3D if node.has_node("Rig") else null

		if sk == null:
			return

		point = GhostPoint.new()

		if not (point as GhostPoint).setup(sk):   # no Mixamo arm (the --generated-body stand-in): it stands, never points
			(point as GhostPoint).free()
			node.set_meta("ghost_point", false)
			return

		sk.add_child(point)
		node.set_meta("ghost_point", point)

	if not (point is GhostPoint):
		return

	var h: float = float(body["heading"])
	var down: float = deg_to_rad(POINT_DOWN_DEG)
	(point as GhostPoint).dir_world = Vector3(cos(h) * cos(down), -sin(down), sin(h) * cos(down))
	(point as GhostPoint).want = 1.0 if int(body["state"]) == POINT else 0.0
	(point as GhostPoint).steer(delta)


# A goblin tribe member's body (data/creatures/goblin_tribes.json "body" sent as outfit "goblin:<variant>"), the wild goblin's model, with the
# name above its head; null for anyone else, or when the model cannot be made (then the ordinary body stands in).
func _make_goblin(id: String, outfit: String, title: String) -> Node3D:
	if not outfit.begins_with("goblin:") or not goblin_maker.is_valid():
		return null

	var model: Node3D = goblin_maker.call(int(outfit.substr(7)), id.hash()) as Node3D

	if model == null:
		return null

	var root: Node3D = Node3D.new()
	root.set_meta("goblin", true)
	model.name = "Goblin"
	root.add_child(model)
	var spear: Node3D = _goblin_spear(model)

	if spear != null:
		root.set_meta("spear", spear)
	var label: Label3D = Label3D.new()
	label.text = title
	plate_look(label)
	label.no_depth_test = false
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = Vector3(0.0, 1.75, 0.0)   # over a goblin's head (0.6-1.6 m tall)
	label.modulate = Color(1.0, 0.95, 0.8)
	label.outline_size = 8
	root.add_child(label)
	return root


# A camp goblin's Wooden spear (Dave 20 Nov 2026: "they should carry spears for weapons"), the same look as the player's, on a bone attachment of
# the model's right hand (Mixamo "RightHand"); null when the model has no such bone or the spear has no look. _hold_spear angles it every frame.
static func _goblin_spear(model: Node3D) -> Node3D:
	var skeletons: Array = model.find_children("*", "Skeleton3D", true, false)

	if skeletons.is_empty():
		return null

	var skel: Skeleton3D = skeletons[0] as Skeleton3D
	var bone: String = ""

	for i in skel.get_bone_count():
		if skel.get_bone_name(i).ends_with("RightHand"):
			bone = skel.get_bone_name(i)
			break

	if bone == "" or not HeldItem.BasicLook.has_look(GOBLIN_SPEAR):
		return null

	var mount: BoneAttachment3D = BoneAttachment3D.new()
	mount.name = "SpearHand"
	mount.bone_name = bone
	skel.add_child(mount)
	var spear: Node3D = HeldItem.look_tool_node(GOBLIN_SPEAR)
	spear.name = "Spear"
	mount.add_child(spear)
	return spear
