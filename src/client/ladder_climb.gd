extends RefCounted
# Climbing a placed ladder (structure `ladder`, 4.0 m tall: one storey, newWallPlan.md, set flat against a wall; Sal's building items, Steve's climb).
# Walk up to it facing it and hold W: you grab on, W climbs, S goes down (off the bottom you step away), Space lets go
# backwards. Off the top you step forward onto the edge. Gravity is off while you hold on. The ladder has no collider, so
# this is pure maths on the ladder rows the inventory view keeps ({"pos", "yaw"} in degrees); `step` returns what to do.

const HEIGHT_M := 4.0
const REACH_M := 0.7              # how far in front of the ladder a hand reaches
const HALF_WIDTH_M := 0.45
const HOLD_M := 0.4               # the body hangs this far in front of the rails
const SPEED := 1.1                # climbing speed, m/s
const TOP_STEP_M := 0.9           # the step forward onto the edge at the top
const LET_GO_PUSH := 2.0

var _row: Dictionary = {}         # the ladder being held, {} when free
var _side: float = 1.0            # +1 when hanging on the +Z side of the rails, -1 on the other


func climbing() -> bool:
	return not _row.is_empty()


func let_go() -> void:
	_row = {}


# rows: ladder rows. feet: the position of the player's feet. forward: the horizontal way the player looks. `clear`: Callable(from, to) -> bool,
# true when nothing solid lies between the two points; a ladder flat against a wall is taken only from its open side, never through the wall
# (R-BUILD-SNAP-ALL, 31 Dec 2026). Left out, every ladder in reach counts.
# Returns {"active": bool, "velocity": Vector3, "position": Vector3 (where to be, x/z hold-on snap; INF if none)}.
func step(rows: Array, feet: Vector3, forward: Vector3, up: bool, down: bool, jump: bool, delta: float, clear: Callable = Callable()) -> Dictionary:
	var none: Dictionary = {"active": false, "velocity": Vector3.ZERO, "position": Vector3.INF}

	if _row.is_empty():
		if not up:
			return none

		_row = _grab(rows, feet, forward, clear)

		if _row.is_empty():
			return none

	var basis: Basis = Basis(Vector3.UP, deg_to_rad(float(_row["yaw"])))
	var across: Vector3 = basis.z * _side                  # from the rails toward the player
	var base: Vector3 = _row["pos"]
	var top_y: float = base.y + HEIGHT_M

	if jump:
		_row = {}
		return {"active": false, "velocity": across * LET_GO_PUSH + Vector3(0.0, 2.0, 0.0), "position": Vector3.INF}

	var rise: float = float(up) - float(down)

	if rise > 0.0 and feet.y >= top_y - 0.1:
		_row = {}
		return {"active": false, "velocity": Vector3.ZERO, "position": Vector3(base.x - across.x * TOP_STEP_M, top_y + 0.1, base.z - across.z * TOP_STEP_M)}

	if rise < 0.0 and feet.y <= base.y + 0.05:
		_row = {}
		return {"active": false, "velocity": across * 0.8, "position": Vector3.INF}

	var hold: Vector3 = base + across * HOLD_M
	var target: Vector3 = Vector3(hold.x, feet.y + rise * SPEED * delta, hold.z)
	return {"active": true, "velocity": Vector3.ZERO, "position": target}


# The ladder a player at `feet` facing `forward` can take hold of, else {}.
func _grab(rows: Array, feet: Vector3, forward: Vector3, clear: Callable = Callable()) -> Dictionary:
	var flat: Vector3 = Vector3(forward.x, 0.0, forward.z).normalized()

	for row in rows:
		var base: Vector3 = row["pos"]

		if feet.y < base.y - 0.3 or feet.y > base.y + HEIGHT_M - 0.2:
			continue

		var basis: Basis = Basis(Vector3.UP, deg_to_rad(float(row["yaw"])))
		var local: Vector3 = basis.inverse() * (feet - base)

		if absf(local.x) > HALF_WIDTH_M or absf(local.z) > REACH_M + HOLD_M:
			continue

		var side: float = 1.0 if local.z >= 0.0 else -1.0
		var toward: Vector3 = -basis.z * side

		if flat.dot(toward) < 0.5:
			continue

		if clear.is_valid() and not _open_to(base, basis, local.x, feet, clear):
			continue

		_side = side
		return row

	return {}


# Whether nothing solid lies between the body and the rails: at the knee and the chest, and from the chest up to near the ladder's top (a low wall,
# a window or a doorway lets one ray through, not all three).
func _open_to(base: Vector3, basis: Basis, across_x: float, feet: Vector3, clear: Callable) -> bool:
	var x: float = clampf(across_x, -HALF_WIDTH_M, HALF_WIDTH_M)
	var chest: Vector3 = feet + Vector3(0.0, 1.2, 0.0)

	for pair in [[feet + Vector3(0.0, 0.5, 0.0), 0.5], [chest, 1.2], [chest, HEIGHT_M - 0.5]]:
		var from: Vector3 = pair[0]
		var rail: Vector3 = base + basis * Vector3(x, clampf(from.y - base.y if float(pair[1]) < 2.0 else float(pair[1]), 0.3, HEIGHT_M - 0.3), 0.0)

		if not bool(clear.call(from, rail)):
			return false

	return true
