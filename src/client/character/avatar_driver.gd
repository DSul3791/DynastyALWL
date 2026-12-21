extends RefCounted

# The rules that choose the player avatar's clip, its playback speed, its slope tilt and its clothes colours (Sonny, plan 4 of CHARACTER_DESIGN_VISION.md Part 8).
# These were inline in scenes/terrain_client/terrain_client.gd (`_update_view`, `_dress_avatar`); they are moved here unchanged in behaviour so the avatar
# logic has one home and can be tested without the game (tools/check_avatar_driver.gd). The client still owns the camera, the avatar node and the held item.

const StanceScript := preload("res://src/client/stance.gd")
const BasicLookScript := preload("res://src/client/basic_look.gd")
const WornSync := preload("res://src/client/worn_sync.gd")
const SwimRules := preload("res://src/shared/swim.gd")

const WALK_MIN_PACE := 0.6              # below this horizontal speed (m/s) the body stands still
const JOG_FROM := 2.2                   # walk to jog (m/s); 1.8 when already jogging or running, so the clip does not flicker at the limit
const JOG_HOLD := 1.8
const RUN_FROM := 5.0                   # jog to run; 4.4 when already running
const RUN_HOLD := 4.4
# The run clip's own ground speed (R-MOVE-RUN-STRIDE, Dave 4 Dec 2026: "the running cadence is still way to fast like I have little short legs"): a run lands on the
# ball of the foot, and RunFast's toes move back under the body at 8.9 m/s (Body A) and 8.0 m/s (Body B) as retimed (dynasty_body.gd CLIP_MAP), measured offline from
# the glbs. The old 6 m/s was the ankle's speed, which made the game play the clip 1.5 times too fast. At 8.6 m/s, the 9 m/s run is about 3.7 steps a second of 2.45 m.
const RUN_CLIP_PACE := 8.6
const JUMP_UP := 1.0                    # vertical speed (m/s) above which the airborne clip is the jump (rising); below it the fall
const AIR_DELAY := 0.15                 # seconds without a floor before the body counts as in the air
const LAND_AFTER := 0.4                 # a fall at least this long ends in the land clip
const LAND_HOLD := 0.3                  # how long the land clip is asked for (a little under its length, 0.35 s, so it is not restarted when it ends)
const LAND_MAX_PACE := 1.5              # QA #15 (25 Nov 2026, "no running jump"): landing faster than this the gait goes on at once; the land clip keeps both feet
                                        # planted, so at a walk or a run it slid them along the ground and stopped the run for a third of a second
const SKIN := Color(0.78, 0.62, 0.5)
const COAT := Color(0.4, 0.34, 0.28)
const TROUSERS := Color(0.25, 0.22, 0.2)
const SHOES := Color(0.14, 0.11, 0.09)


# The clip for a stance and a horizontal speed. `current` is the clip playing now (it sets the hysteresis margins).
static func choose_clip(stance: int, pace: float, current: String, carrying: bool) -> String:
	var clip: String = ["idle", "crouch", "sit", "lie"][stance]

	if stance == StanceScript.STAND and pace > WALK_MIN_PACE:
		var jog_from: float = JOG_FROM if current != "jog" and current != "run" else JOG_HOLD
		var run_from: float = RUN_FROM if current != "run" else RUN_HOLD
		clip = "run" if pace > run_from else ("jog" if pace > jog_from else "walk")

	# A large log on the shoulder (Dave 2026-10-21): the carry clips replace idle and the gaits while standing.
	if carrying and stance == StanceScript.STAND:
		clip = "carry_walk" if pace > WALK_MIN_PACE else "carry_idle"

	return clip


# Plan 19: the clip for a body that may be in the air or moving sideways or backwards (the clips of motion_extra.gd; the old body has no such clips and ignores the
# names, so ask a generated body only). `velocity_local` is the horizontal velocity in the body's own frame (x right, y the world z, so forward is -y), `vertical` the
# vertical speed (m/s, up positive), `airborne` true when not on the floor. Everything else falls back to choose_clip.
static func choose_clip_moving(stance: int, velocity_local: Vector2, vertical: float, airborne: bool, current: String, carrying: bool) -> String:
	if airborne and stance == StanceScript.STAND:
		return "jump" if vertical > JUMP_UP and current != "fall" else "fall"

	var pace: float = velocity_local.length()
	var forward: float = -velocity_local.y

	if stance == StanceScript.CROUCH and pace > WALK_MIN_PACE:
		return "crouch_walk"

	# Up to a run (not only up to the old jog limit: since 10 Nov 2026 the walk is 3.2 m/s, Dave "lets get rid of jogging", so walking backwards or sideways is
	# above JOG_FROM and played the forward jog).
	if stance == StanceScript.STAND and not carrying and pace > WALK_MIN_PACE and pace <= RUN_FROM:
		if forward < -0.5 * pace:
			return "walk_back"

		if absf(velocity_local.x) > 0.8 * pace:
			return "strafe_right" if velocity_local.x > 0.0 else "strafe_left"

	return choose_clip(stance, pace, current, carrying)


# Plan 20: the one call the client makes each frame. A body that has the plan 19 clips (a generated body) gets choose_clip_moving with its local velocity, the air time
# (the floor must be lost for AIR_DELAY seconds before it counts as in the air, so steps and slope edges do not flicker) and a landing: after a fall of LAND_AFTER
# seconds or more, at LAND_MAX_PACE or slower, the `land` clip is asked for until it is over (faster, even off a high drop, the gait goes on: the land clip
# plants both feet, so moving it slid them). The jump clip (0.15 s) starts after AIR_DELAY and ends near the top of a 7 m/s jump, where the fall takes over. Any other body (the old ragdoll) gets exactly choose_clip. The timers live in meta on the avatar.
static func clip_for(avatar, stance: int, velocity: Vector3, basis: Basis, on_floor: bool, pace: float, current: String, carrying: bool, delta: float) -> String:
	var player: AnimationPlayer = avatar.get("animation_player") as AnimationPlayer

	# The Dynasty body (dynasty_body.gd) has crouched walking clips and the air clips (jump, fall, land) but not the sideways and backward ones (the generated body's set): crouched and moving it
	# walks bent, in the direction of the velocity.
	var dynasty: bool = player != null and player.has_animation("crouch_walk_back")

	# Its legs turn toward the travel (dynasty_leg_turn.gd reads this): the horizontal velocity in the body's own frame (x right, y the world z, so forward is -y).
	if dynasty:
		var leg_local: Vector3 = basis.inverse() * velocity
		avatar.set_meta("leg_local", Vector2(leg_local.x, leg_local.z))

	if dynasty and stance == StanceScript.CROUCH and pace > WALK_MIN_PACE:
		var crouch_local: Vector3 = basis.inverse() * velocity
		var crouch_clip: String = crouch_walk_clip(Vector2(crouch_local.x, crouch_local.z))

		# A torch in the hand (the client sets the meta `torch_in_hand` each frame) uses Dave's crouched torch walks; backwards has none.
		if bool(avatar.get_meta("torch_in_hand", false)) and crouch_clip != "crouch_walk_back" and player.has_animation(crouch_clip + "_torch"):
			return crouch_clip + "_torch"

		return crouch_clip

	# Lying off a bed and awake (meta `lie_rest` false, set by the client and player_view): the low stealthy crawl, not the sleep pose (Dave, QA #10, 25 Nov 2026).
	if stance == StanceScript.LIE and player != null and player.has_animation("prone") and not bool(avatar.get_meta("lie_rest", false)):
		var crawl_local: Vector3 = basis.inverse() * velocity
		return crawl_clip(Vector2(crawl_local.x, crawl_local.z))

	if player == null or not player.has_animation("jump"):
		return choose_clip(stance, pace, current, carrying)

	current = gait_of(current.trim_suffix("_torch"))   # the gait thresholds read the plain names
	current = "run" if current.begins_with("run_") else ("walk" if current in ["walk_back", "walk_left", "walk_right"] else current)   # and the directional gaits' (QA #58)

	var panic_t: float = maxf(float(avatar.get_meta("panic_t", 0.0)) - delta, 0.0)
	avatar.set_meta("panic_t", panic_t)

	if panic_t > 0.0 and player.has_animation("panic_run"):
		return "panic_run"

	var air_t: float = float(avatar.get_meta("air_t", 0.0))
	var land_t: float = maxf(float(avatar.get_meta("land_t", 0.0)) - delta, 0.0)

	if on_floor:
		if air_t >= LAND_AFTER and stance == StanceScript.STAND and pace <= LAND_MAX_PACE:
			land_t = LAND_HOLD

		air_t = 0.0
	else:
		air_t += delta

	avatar.set_meta("air_t", air_t)
	avatar.set_meta("land_t", land_t)

	if land_t > 0.0 and stance == StanceScript.STAND and not carrying and pace <= LAND_MAX_PACE:
		return "land"

	# The Dynasty body has the air clips but no walk_back or strafe clips: standing on the floor it gets the plain clip. Moving backwards (more back than
	# sideways), the gait clip plays in reverse (meta `backward`, read by the client with backward_sign), so the feet step back instead of walking forward.
	if dynasty and (on_floor or stance != StanceScript.STAND):
		var plain: String = choose_clip(stance, pace, current, carrying)
		var mine: Vector3 = basis.inverse() * velocity

		# Its own backward and sideways gaits when the body has them (QA #58: never a reversed forward run); without them the old way below.
		var directional: String = gait_dir_clip(player, plain, Vector2(mine.x, mine.z)) if plain in ["walk", "jog", "run"] else ""

		avatar.set_meta("backward", directional == "" and stance == StanceScript.STAND and not carrying and pace > WALK_MIN_PACE and mine.z > 0.5 * pace)

		if directional != "":
			plain = directional      # its torch, bow and shield copies below as for the forward gaits

		# A torch in the left hand (Dave's torch carry infographic, 6 Nov 2026): standing still, walking, jogging or running, the same gait with the left arm up in
		# the carry pose (dynasty_body.gd _torch_carry). The client sets the meta `torch_left` each frame.
		if stance == StanceScript.STAND and bool(avatar.get_meta("torch_left", false)) and player.has_animation(plain + "_torch"):
			return plain + "_torch"

		# The bow raised or drawn, or the shield up (meta `bow_pose` "bow_raised" / "bow_drawn" / "shield_up", set by player_view for another player;
		# dynasty_body.gd _bow_aim, _shield_up): the variants that exist for the gait.
		var bow_pose: String = str(avatar.get_meta("bow_pose", ""))

		if stance == StanceScript.STAND and bow_pose != "" and not carrying and player.has_animation(plain + "_" + bow_pose):
			return plain + "_" + bow_pose

		return plain

	var local: Vector3 = basis.inverse() * velocity
	return choose_clip_moving(stance, Vector2(local.x, local.z), velocity.y, air_t > AIR_DELAY, current, carrying)


# The state hooks of the Dynasty body (docs/DYNASTY_BODY.md): swimming, drinking, sitting down, standing up and waking, each a clip the game asks for
# when its state says so. `ctx` is {swimming, asleep, stance (what choose_clip sees), drink_stamp (msec of the latest drink; 0 = never)}.
# Picking up plays no clip (Dave 17 Nov 2026: "stop waving his arms when picking up stuff").
# Returns the clip to play instead of the usual one, "" for none. A body without these clips (the generated body, the old ragdoll) always gets "". The one-shots
# play for the clip's own length; swimming holds for as long as it lasts. State between frames lives in meta on the avatar.
const HOOK_CLIPS := ["swim", "swim_idle", "drink", "sit_down", "stand_up", "wake_up"]

# Swimming head (Dave 21 Dec 2026, R-PLAYER-SWIM-REST): every body, any culture or size (a 1.32 m dwarf, a 1.88 m elf), swims with its head just above
# the water. swim.gd floats the 1.8 m capsule; the drawn body is moved up or down so its head mount (about eye level) rides SWIM_HEAD_ABOVE_WATER_M
# over the surface at the float line: chin at the water, eyes and crown out. The first-person eye rides 0.25 m clear (swim.gd HEAD_ABOVE_M).
const SWIM_HEAD_ABOVE_WATER_M := 0.17
const SWIM_LIFT_RATE := 6.0             # per second, how fast the lift follows (the swim clip's own small head bob stays)
const SWIM_LIFT_MAX_M := 1.5             # room for a flat swim pose (head low over the feet) on the smallest body


# The height (m) to add to the drawn body's feet-on-the-ground position while `swimming`; 0 on land. `avatar` is the drawn body (head_mount), its
# parent the capsule's centre (the player's body, or a remote player's node). The head is read from the pose as drawn, so any clip or size fits.
static func swim_lift(avatar: Node3D, swimming: bool, delta: float) -> float:
	var lift: float = float(avatar.get_meta("swim_lift", 0.0))
	var want: float = 0.0
	var head: Variant = avatar.get("head_mount")
	var parent: Node3D = avatar.get_parent() as Node3D

	if swimming and head is Node3D and parent != null and (head as Node3D).is_inside_tree():
		var head_y: float = parent.to_local((head as Node3D).global_position).y - avatar.position.y   # head over the body's own origin (its feet)
		var foot_y: float = -SwimRules.BODY_HEIGHT_M * 0.5   # the drawn body's origin without a lift: the capsule's bottom
		var water_y: float = SwimRules.BODY_HEIGHT_M * 0.5 - SwimRules.HEAD_ABOVE_M   # the surface over the capsule's centre at the float line
		want = clampf(water_y + SWIM_HEAD_ABOVE_WATER_M - foot_y - head_y, -SWIM_LIFT_MAX_M, SWIM_LIFT_MAX_M)

	lift = want if absf(want - lift) < 0.002 else lerpf(lift, want, clampf(SWIM_LIFT_RATE * delta, 0.0, 1.0))
	avatar.set_meta("swim_lift", lift)
	return lift


static func hook_clip(avatar, ctx: Dictionary, pace: float, delta: float) -> String:
	if avatar == null:
		return ""

	var player: AnimationPlayer = avatar.get("animation_player") as AnimationPlayer

	if player == null or not HOOK_CLIPS.all(func(name): return player.has_animation(name)):
		return ""

	var left: float = maxf(float(avatar.get_meta("hook_t", 0.0)) - delta, 0.0)
	var held: String = str(avatar.get_meta("hook_clip", ""))
	var stance: int = int(ctx.get("stance", StanceScript.STAND))
	var seen: Dictionary = avatar.get_meta("hook_seen", {"stance": stance, "asleep": bool(ctx.get("asleep", false)), "drink": int(ctx.get("drink_stamp", 0))})
	var start: String = ""

	# The latest event wins; each is noticed once, when its state changes.
	# sit_down and stand_up are not started (5 Nov 2026): Dave's transitions are to and from a chair, so the body sank to chair height and hung there, leaning forward, before it dropped
	# into the ground sit (BUG-020). The stance change blends straight into the cross-legged sit and back; the clips stay in the library for a chair later.
	if bool(seen["asleep"]) and not bool(ctx.get("asleep", false)):
		start = "wake_up"

	if int(ctx.get("drink_stamp", 0)) != int(seen["drink"]) and int(ctx.get("drink_stamp", 0)) > 0:
		start = "drink"

	avatar.set_meta("hook_seen", {"stance": stance, "asleep": bool(ctx.get("asleep", false)), "drink": int(ctx.get("drink_stamp", 0))})

	if bool(ctx.get("swimming", false)):
		avatar.set_meta("hook_t", 0.0)
		avatar.set_meta("hook_clip", "")
		return "swim" if pace > WALK_MIN_PACE * 0.5 else "swim_idle"

	if start != "":
		held = start
		left = player.get_animation(start).length

	if pace > WALK_MIN_PACE:   # moving ends a one-shot: the legs walk, never a drink played while the body glides on (QA #32)
		left = 0.0

	avatar.set_meta("hook_t", left)
	avatar.set_meta("hook_clip", held if left > 0.0 else "")
	return held if left > 0.0 else ""


# How far Dave's body turns its legs toward the travel (dynasty_leg_turn.gd; foot slide, 26 Nov 2026): the angle in radians, + to the body's left, between the
# playing clip's own direction (forward; backward when the gait plays in reverse, `backward`; each crouched walk its own way) and the velocity in the body's frame
# (`velocity_local`, as crouch_walk_clip), at most LEG_TURN_MAX standing and LEG_TURN_CROUCH_MAX crouched. 0 standing still and in every other clip.
const LEG_TURN_MAX := deg_to_rad(80.0)          # sideways: further would twist the waist past 80 degrees (offline: 17 cm of slide left a step at 80, 62 at none)
const LEG_TURN_CROUCH_MAX := deg_to_rad(60.0)   # a crouched walk is never more than 60 degrees off its clip (crouch_walk_clip)
const LEG_CLIP_WAY := {"crouch_walk": 0.0, "crouch_walk_left": PI * 0.5, "crouch_walk_right": -PI * 0.5, "crouch_walk_back": PI,
	"walk_back": PI, "walk_left": PI * 0.5, "walk_right": -PI * 0.5, "run_back": PI, "run_left": PI * 0.5, "run_right": -PI * 0.5}   # QA #58: the standing directional gaits


static func leg_turn(clip: String, velocity_local: Vector2, backward: bool) -> float:
	if velocity_local.length() <= WALK_MIN_PACE:
		return 0.0

	var way: float = atan2(-velocity_local.x, -velocity_local.y)      # the travel, + to the left of forward
	var gait: String = gait_of(clip).trim_suffix("_torch")

	if gait in ["walk", "jog", "run"]:
		return clampf(wrapf(way - (PI if backward else 0.0), -PI, PI), -LEG_TURN_MAX, LEG_TURN_MAX)

	if LEG_CLIP_WAY.has(gait):
		return clampf(wrapf(way - float(LEG_CLIP_WAY[gait]), -PI, PI), -LEG_TURN_CROUCH_MAX, LEG_TURN_CROUCH_MAX)

	return 0.0


# Which crouched walking clip for a velocity in the body's own frame (x right, y the world z, so forward is -y): back, sideways or forward.
static func crouch_walk_clip(velocity_local: Vector2) -> String:
	var pace: float = velocity_local.length()
	var forward: float = -velocity_local.y

	if forward < -0.5 * pace:
		return "crouch_walk_back"

	if absf(velocity_local.x) > 0.8 * pace:
		return "crouch_walk_right" if velocity_local.x > 0.0 else "crouch_walk_left"

	return "crouch_walk"


# Directional running (QA #58, Dave 8 Dec 2026): the run's speed by the travel's angle to the facing. Forward is the fastest, sideways RUN_SIDE of it, backwards RUN_BACK;
# a diagonal lies on the ellipse between them, so it is never faster than straight ahead. `input_local` is the move keys in the body's frame (x right, z back).
const RUN_SIDE := 0.8        # 9.0 -> 7.2 m/s
const BACK_RUN_FROM := 4.3   # going back, above this the back run plays: between the 3.2 m/s walk and the 5.4 m/s back run
const RUN_BACK := 0.6        # 9.0 -> 5.4 m/s


static func run_pace_factor(input_local: Vector3) -> float:
	var flat: Vector2 = Vector2(input_local.x, input_local.z)

	if flat.length() < 0.001:
		return 1.0

	flat = flat.normalized()
	var ahead: float = 1.0 if flat.y <= 0.0 else RUN_BACK
	return 1.0 / sqrt(pow(flat.y / ahead, 2.0) + pow(flat.x / RUN_SIDE, 2.0))


# The standing gait's clip for the travel's direction (QA #58), like crouch_walk_clip: `gait` is "walk", "jog" or "run"; more back than sideways is its "_back" clip,
# mostly sideways its "_left" / "_right" clip (walk and jog share the walk's), else the forward one. A body without the directional clip gets "" (the caller falls back).
static func gait_dir_clip(player: AnimationPlayer, gait: String, velocity_local: Vector2) -> String:
	var pace: float = velocity_local.length()
	var base: String = "run" if gait == "run" else "walk"
	var name: String = ""

	if -velocity_local.y < -0.5 * pace:
		name = ("run" if pace > BACK_RUN_FROM else "walk") + "_back"     # the back run (5.4 m/s) is under the forward run's RUN_FROM: its own limit
	elif absf(velocity_local.x) > 0.8 * pace:
		name = base + ("_right" if velocity_local.x > 0.0 else "_left")

	return name if name != "" and player != null and player.has_animation(name) else ""


# The crawl for a velocity in the body's own frame (x right, y the world z, so forward is -y): still ("prone", flat on the belly: dynasty_body.gd CLIP_MAP), backward
# ("crawl_back", more back than forward) or forward ("crawl", also sideways: the rig has no sideways crawl).
const CRAWL_MIN_PACE := 0.1            # below this the crawler lies still (the crawl is 0.4 m/s, stance.gd CRAWL_MPS)


static func crawl_clip(velocity_local: Vector2) -> String:
	var pace: float = velocity_local.length()

	if pace <= CRAWL_MIN_PACE:
		return "prone"

	return "crawl_back" if -velocity_local.y < -0.5 * pace else "crawl"


# The far pose of a body (player_view.gd far off: not animated, held in its stance's clip): a crawler lies prone, a sleeper or a body on a bed lies asleep.
static func far_lie_clip(avatar, clip: String) -> String:
	if clip != "lie" or avatar == null:
		return clip

	var player: AnimationPlayer = avatar.get("animation_player") as AnimationPlayer

	if player != null and player.has_animation("prone") and not bool(avatar.get_meta("lie_rest", false)):
		return "prone"

	return clip


# The AnimationPlayer's speed scale that keeps the stride on the ground (natural speeds 1.4, 3.2 and 6.0 m/s, see ragdoll_body.gd).
# -1 while the avatar's gait clip is played in reverse (walking backwards on a body without a walk_back clip: clip_for sets the meta), else 1. The client
# multiplies the clip's speed_scale by it.
static func backward_sign(avatar, clip: String) -> float:
	return -1.0 if avatar != null and gait_of(clip) in ["walk", "jog", "run"] and bool(avatar.get_meta("backward", false)) else 1.0


# A carry variant's own gait: the torch carry and the bow aim (walk_torch, walk_bow_raised, idle_bow_drawn...) keep their gait's stride;
# the crouched torch walks keep their own names.
static func gait_of(clip: String) -> String:
	if clip.begins_with("crouch_walk"):
		return clip

	for suffix in ["_torch", "_bow_raised", "_bow_drawn", "_shield_up"]:
		if clip.ends_with(suffix):
			return clip.trim_suffix(suffix)

	return clip


const RUN_DIR_CLIP_PACE := {"run_back": 5.4, "run_left": 7.2, "run_right": 7.2}   # the full run's pace that way (run_pace_factor), so the clip plays at 1 there
const CROUCH_CLIP_PACE := 0.9   # m/s the crouched walking clips cover at speed_scale 1 (dynasty_body.gd CLIP_MAP retimes them to it)


static func speed_scale(clip: String, pace: float) -> float:
	clip = gait_of(clip)

	if clip == "panic_run":
		return 1.0

	if RUN_DIR_CLIP_PACE.has(clip):   # QA #58: the Dynasty body's directional runs, retimed in dynasty_body.gd CLIP_MAP to these paces
		return clampf(pace / float(RUN_DIR_CLIP_PACE[clip]), 0.55, 1.6)

	if clip == "walk_left" or clip == "walk_right":
		return clampf(pace / 1.4, 0.5, 2.6)

	if clip == "walk_back":
		return clampf(pace / 1.1, 0.5, 3.0)      # up to the 3.2 m/s walk (10 Nov 2026), so the feet keep up

	if clip == "strafe_left" or clip == "strafe_right":
		return clampf(pace / 1.3, 0.5, 2.6)

	if clip.begins_with("crouch_walk"):   # includes the _torch variants; up to 3.6x so the feet keep up with the 2.8 m/s crouch (R-MOVE-CROUCH-PACE) and a little over
		return clampf(pace / CROUCH_CLIP_PACE, 0.5, 3.6)

	if clip == "crawl" or clip == "crawl_back":   # retimed to the crawl's pace (dynasty_body.gd CLIP_MAP), so the hands and knees stay put
		return clampf(pace / StanceScript.CRAWL_MPS, 0.5, 1.6)

	if clip == "carry_walk":
		return clampf(pace / 1.1, 0.6, 1.5)

	if clip == "walk":
		return clampf(pace / 1.4, 0.5, 1.7)

	if clip == "jog":
		return clampf(pace / 3.2, 0.8, 1.6)

	if clip == "run":
		return clampf(pace / RUN_CLIP_PACE, 0.55, 1.6)   # 1.05x at the 9 m/s run: about 3.7 steps a second of 2.45 m, the planted toes keep up

	return 1.0


# Lean into a slope: uphill by the slope angle (up to 25 degrees), downhill a little back (Tyler's table). `local_normal` is the floor normal in the
# body's own frame. Returns the tilt in radians (0 when not on the floor, nearly still or idle).
static func slope_tilt(on_floor: bool, local_normal: Vector3, pace: float, clip: String) -> float:
	if not on_floor or pace <= WALK_MIN_PACE or gait_of(clip) == "idle":
		return 0.0

	var angle: float = atan2(local_normal.z, maxf(local_normal.y, 0.1))
	return clampf(angle, -0.1, 0.44) if angle > 0.0 else clampf(angle * 0.4, -0.1, 0.0)


# The clothes colours of the worn items: body colours the coat, legs the trousers, feet the shoes (stage-one clothing, art/MODEL_PLAN.md). Only the
# layer that is the body's own garment tints it (body and legs base, feet footwear); cloaks, armour and socks hang as their own pieces.
static func outfit_colors(worn_numbers: Array, table, base: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"coat": base.get("coat", COAT), "trousers": base.get("trousers", TROUSERS), "shoes": base.get("shoes", SHOES)}

	for number in worn_numbers:
		if int(number) == 0:
			continue

		var id: String = table.id_of(int(number))
		var slot: String = str(table.entry(id).get("slot", ""))
		var def: Dictionary = BasicLookScript.entry(id)

		if def.is_empty() or not str(table.entry(id).get("wear_layer", "base")) in ["base", "footwear"]:
			continue

		var tint: Color = Color.html(str(def.get("color", "#808080")))

		if slot == "body":
			out["coat"] = tint
		elif slot == "legs":
			out["trousers"] = tint
		elif slot == "feet":
			out["shoes"] = tint

	return out


# Paints the avatar and hangs the worn pieces (Kathleen's worn_look builders through WornSync).
static func dress(avatar, items) -> void:
	if avatar == null or items == null:
		return

	dress_worn(avatar, items.worn, items.table)


# The same for any body and worn list: the player's own (dress), or another player's as the server sent it (player_view.gd, protocol 151).
static func dress_worn(avatar, worn_numbers, table) -> void:
	if avatar == null or table == null:
		return

	# A generated body wears the clothes and skin the player chose in the creator unless an item is worn over them; the old body keeps the fixed colours.
	var genome: Variant = avatar.get("genome")
	var base: Dictionary = {}
	var skin: Color = SKIN

	if typeof(genome) == TYPE_DICTIONARY and (genome as Dictionary).has("tunic") and (genome as Dictionary).has("skin"):
		skin = (genome as Dictionary)["skin"]
		base = {"coat": (genome as Dictionary)["tunic"], "trousers": (genome as Dictionary)["trousers"], "shoes": (genome as Dictionary)["boots"]}

	var colors: Dictionary = outfit_colors(worn_numbers, table, base)
	avatar.dress(skin, colors["coat"], colors["trousers"], colors["shoes"])
	WornSync.apply(avatar, WornSync.ids_of(worn_numbers, table), false)   # the own avatar shows in third person only, so no first-person clipping (worn_look.gd maps the old bone names to the generated body)
