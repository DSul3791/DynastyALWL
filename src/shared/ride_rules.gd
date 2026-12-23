extends RefCounted

# Riding a tame horse or donkey (G1 riding slice 2, 22 Dec 2026; /mnt/project-files/lane5/riding/PLAN.md rules 3 and 6). The rider's client
# moves the body at the animal's pace (terrain_client _move_player); A and D turn it, so it never goes sideways; the animal is drawn under the
# body and the avatar sits on its back with the chair clip. Every number is the thread's pick, open to Dave's change.

const PACE := {"horse": [4.0, 11.0], "donkey": [3.5, 7.0]}   # [walk (W), canter (Shift + W)] m/s; on foot it is 3.2 and 9.0
const BACK_M := {"horse": 1.45, "donkey": 1.1}                # the saddle's top above the ground, until the drawn tack measures it (saddle_top)
const BACK_SHARE := 0.4        # S walks it back at this share of its walk
const TURN_RAD_S := 2.0        # A and D turn it this fast
const CHAIR_SEAT_M := 0.45     # the sit_chair clip's seat height (terrain_client SEAT_TOP_M): the avatar is lifted by the back minus this
const SIT_CLIP := "ride"       # astride (dynasty_body.gd _ride_aim); a body without it uses CHAIR_CLIP
const CHAIR_CLIP := "sit_chair"
const EYE_DROP_M := 0.4        # a seated eye is this much lower over the seat than a standing one over the feet (standing eye 1.6 m, seated 0.75 m
                               # over a 0.45 m seat): the first-person camera rises by lift() less this, so the animal's head and neck are in view


const MOUNT_PITCH := -0.3      # on mounting, a first-person view looking higher than this tips down to it (about 17 degrees): the mount's head
                               # and neck are in view, not only its ear tips (Lane B on #2842); the player looks anywhere after
static var saddle_top := {}    # kind -> the drawn saddle's top above the ground (animal_view _add_tack, from the model's own back): wins over BACK_M


# The clip a sitting rider plays on `player` (an AnimationPlayer): astride, else the chair sit; "" when it has neither.
static func clip_for(player: AnimationPlayer) -> String:
	if player == null:
		return ""

	if player.has_animation(SIT_CLIP):
		return SIT_CLIP

	return CHAIR_CLIP if player.has_animation(CHAIR_CLIP) else ""


# How far the first-person camera rises in the saddle of kind `kind`.
static func eye_lift(kind: String) -> float:
	return lift(kind) - EYE_DROP_M


# This client's ridden animal is blown (G1 riding 2, protocol 200 ride_wind): it walks, Shift or not. inventory_view sets it from the server.
static var blown: bool = false

const SADDLEBAG_ID := -1000     # G1 riding 2 S3: the container id of the saddlebags a player opened (worn bags are -1 - position, at most ~20)


# The pace for kind `kind`: forward (canter with Shift, none while blown), back slowly, standing 0.
static func pace(kind: String, forward: float, canter: bool) -> float:
	var p: Array = PACE.get(kind, PACE["horse"])

	if forward > 0.0:
		return float(p[1]) if canter and not blown else float(p[0])

	if forward < 0.0:
		return float(p[0]) * BACK_SHARE

	return 0.0


# How far to lift a sitting avatar (feet at the ground under the body) so it sits on kind `kind`'s saddle.
static func lift(kind: String) -> float:
	return float(saddle_top.get(kind, BACK_M.get(kind, BACK_M["horse"]))) - CHAIR_SEAT_M
