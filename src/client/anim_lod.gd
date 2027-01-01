extends RefCounted

# Animation steps by distance for the bodies the client draws (animals, NPCs): how often a body's clip and its skeleton modifiers are
# stepped, and the step itself. Drawing only: a body's position, facing, state, hits and the server are untouched, and a skipped frame
# is owed, so a clip keeps its own time. Client loop search, 1 Jan 2027 (/mnt/project-files/audit/perf/CLIENT_LOOPS_1JAN.md items 1 and 5).
# The distances are npc_view's own (Tyler Report 17, Dave: full within 15 m, reduced beyond, frozen past 70 m); an animal in view is never frozen.

const FULL_M := 15.0      # every frame within this
const HALF_M := 40.0      # every 2nd frame within this
const BEHIND_M := 6.0     # a body this far behind the camera (outside any view cone) is stepped every BEHIND_EVERY frames
const BEHIND_DOT := -0.5  # behind: its way from the camera is more than 120 degrees off the camera's look
const BEHIND_EVERY := 8


# Every how many frames an animal's clip is stepped: 1 near, 2 to HALF_M, 4 beyond (never 0: an animal in view always moves its legs),
# BEHIND_EVERY behind the camera. No camera or no player spot (eye INF, the tests): every frame, as before.
static func animal_every(eye: Vector3, look: Vector3, at: Vector3) -> int:
	if eye == Vector3.INF:
		return 1

	var way: Vector3 = at - eye
	var d: float = way.length()

	if d <= FULL_M:
		return 1

	if d > BEHIND_M and look != Vector3.ZERO and way.dot(look) < BEHIND_DOT * d * look.length():
		return BEHIND_EVERY

	return 2 if d <= HALF_M else 4


# True on the frames a body is stepped: `every` frames apart, staggered by `key` so a herd does not step on one frame.
static func due(frame: int, key: int, every: int) -> bool:
	return every <= 1 or posmod(frame + key, every) == 0


# The body's skeleton modifiers (proportions, breath, legs, grip, head look, bone fixes) step with its clip: the first call turns the skeleton
# to manual steps. In the engine's own idle mode they ran every frame, and so the skin was sent again every frame, whatever the clip's steps.
# A frame that changes a bone some other way still runs them (Skeleton3D does, with no time passed).
static func skel_step(body: Node, delta: float) -> void:
	var sk: Variant = body.get_meta("lod_skel") if body.has_meta("lod_skel") else null

	if sk == null or not is_instance_valid(sk):
		var found: Array = body.find_children("*", "Skeleton3D", true, false)

		if found.is_empty():
			return

		sk = found[0]
		(sk as Skeleton3D).modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
		body.set_meta("lod_skel", sk)

	(sk as Skeleton3D).advance(delta)


# A body given back to the engine's own steps every frame (an animal that fell: its death clip and its carcass are drawn as before).
static func release(body: Node, player: AnimationPlayer) -> void:
	if player != null and is_instance_valid(player):
		player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE

	var sk: Variant = body.get_meta("lod_skel") if body.has_meta("lod_skel") else null

	if sk != null and is_instance_valid(sk):
		(sk as Skeleton3D).modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_IDLE

	body.remove_meta("lod_skel")
	body.remove_meta("lod_owed")
