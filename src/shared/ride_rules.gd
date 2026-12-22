extends RefCounted

# Riding a tame horse or donkey (G1 riding slice 2, 22 Dec 2026; /mnt/project-files/lane5/riding/PLAN.md rules 3 and 6). The rider's client
# moves the body at the animal's pace (terrain_client _move_player); A and D turn it, so it never goes sideways; the animal is drawn under the
# body and the avatar sits on its back with the chair clip. Every number is the thread's pick, open to Dave's change.

const PACE := {"horse": [4.0, 11.0], "donkey": [3.5, 7.0]}   # [walk (W), canter (Shift + W)] m/s; on foot it is 3.2 and 9.0
const BACK_M := {"horse": 1.45, "donkey": 1.1}                # the saddle's top above the ground
const BACK_SHARE := 0.4        # S walks it back at this share of its walk
const TURN_RAD_S := 2.0        # A and D turn it this fast
const CHAIR_SEAT_M := 0.45     # the sit_chair clip's seat height (terrain_client SEAT_TOP_M): the avatar is lifted by the back minus this
const SIT_CLIP := "sit_chair"


# The pace for kind `kind`: forward (canter with Shift), back slowly, standing 0.
static func pace(kind: String, forward: float, canter: bool) -> float:
	var p: Array = PACE.get(kind, PACE["horse"])

	if forward > 0.0:
		return float(p[1]) if canter else float(p[0])

	if forward < 0.0:
		return float(p[0]) * BACK_SHARE

	return 0.0


# How far to lift a sitting avatar (feet at the ground under the body) so it sits on kind `kind`'s saddle.
static func lift(kind: String) -> float:
	return float(BACK_M.get(kind, BACK_M["horse"])) - CHAIR_SEAT_M
