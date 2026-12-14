extends RefCounted
# Reach and aim numbers for picking up and gathering (data/items/interact.json), shared by the client prompt and the server checks.

const PATH := "res://data/items/interact.json"

static var _cfg: Dictionary = {}


static func _load() -> void:
	if not _cfg.is_empty():
		return

	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	_cfg = parsed if typeof(parsed) == TYPE_DICTIONARY else {"none": true}


static func prompt_reach_m() -> float:
	_load()
	return float(_cfg.get("prompt_reach_m", 2.0))


static func aim_cos() -> float:
	_load()
	return float(_cfg.get("aim_cos", 0.9))


static func reach_m() -> float:
	_load()
	return float(_cfg.get("reach_m", 2.5))


# How far the hammer reaches a blueprint it is aimed at, from the eyes along the crosshair to the blueprint's drawn face (R-BUILD-BLUEPRINT-AIM,
# Dave 5 Dec 2026: "we can adjust the hammer to blueprint range over time"). The server allows a metre more for lag, plus half the piece's footprint
# (it measures to the piece's middle).
static func site_hit_m() -> float:
	_load()
	return float(_cfg.get("site_hit_m", 4.0))


# How far inspection mode names things, flat from the player (R-HUD-INSPECT-PLUS: Dave 2 Dec 2026, "within 2m maybe as a starting point").
# R-CTRL-GATHER-FROM-VIEW: how far round the view's ground point (or the feet) held E and auto pickup gather.
static func gather_radius_m() -> float:
	_load()
	return float(_cfg.get("gather_radius_m", 2.0))


static func inspect_reach_m() -> float:
	_load()
	return float(_cfg.get("inspect_reach_m", 2.0))


# The most a server accepts for a pick or gather request: the client reach plus a metre for lag.
static func server_reach_m() -> float:
	return reach_m() + 1.0


# How far a placed piece is from a player's body: from the nearest point between the feet and the eyes (EYE_UP_M above them), so a roof panel
# overhead is reached from the floor beneath it (IDEAS 5 Dec 2026 line 7: take-down and repair reach from the eye). Never farther than from the feet.
const EYE_UP_M := 1.6

static func body_distance(feet: Vector3, point: Vector3) -> float:
	return point.distance_to(Vector3(feet.x, clampf(point.y, feet.y, feet.y + EYE_UP_M), feet.z))


# A fish trap under the water is worked by its rope from the surface over it (TODO F1: from a boat's deck): the point measured is level with
# the body, straight over the trap, when the trap lies below the body by at most TRAP_ROPE_M. The server (_chest_of) and the client E prompt
# (inventory_view.reach_pos) both measure from it.
const TRAP_ROPE_M := 12.0


static func trap_reach_point(trap: Vector3, body: Vector3, rope_m: float = TRAP_ROPE_M) -> Vector3:
	return Vector3(trap.x, body.y, trap.z) if trap.y < body.y and body.y - trap.y <= rope_m else trap


# How much rope a placed fish trap of `def` has: a trap on a rope (structures.json "on_rope") pays out as much as the water is deep (Dave 14 Dec
# 2026: "The rope length for the fish trap should be Unlimited"); any other fish trap TRAP_ROPE_M.
static func rope_of(def: Dictionary) -> float:
	return INF if bool(def.get("on_rope", false)) else TRAP_ROPE_M


# A trap on a rope (structures.json "on_rope", the Quality fish trap, R-FISH-TRAP-ROPE): lowered to the bed from the shore, a boat or swimming
# at the surface. Placing it is measured like working it: from straight over it (trap_reach_point), at any depth (rope_of).
static func place_reach_point(def: Dictionary, spot: Vector3, body: Vector3) -> Vector3:
	return trap_reach_point(spot, body, rope_of(def)) if bool(def.get("on_rope", false)) else spot


# How far out a piece may be placed: a trap on a rope only as far as E reaches its float again (inventory_view PIECE_REACH_M, 3 m), so a trap
# lowered from the bank is hauled up from the same spot (Dave 14 Dec 2026: "so we can pull it back up to check it").
const ROPE_HAUL_M := 3.0

static func place_reach_m(def: Dictionary, normal_m: float) -> float:
	return minf(normal_m, ROPE_HAUL_M) if bool(def.get("on_rope", false)) else normal_m
