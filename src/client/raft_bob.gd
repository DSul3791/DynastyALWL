extends Node3D

# A boat riding the waves (Dave 13 Dec 2026: "it should still ride up and down with the waves", also at anchor). Look only; the server's boat
# stays level at the waterline. On the sea (its waterline at 0 m) it rides the swell the sea is drawn with (sea_height: terrain_client
# _sea_height_at, the swell times the storm waves plus the surge), tilted by the swell's slope under its bow, stern and sides, at most
# SEA_TILT_DEG (LOG_RAFT.md A-22). Dave 18 Dec 2026: a raft blueprint drawn at 0 m sat "half underwater" in a swell up to 0.44 m. Elsewhere (a
# lake, a river, a test with no sea) a slow gentle rise and fall.
# `tilt` false: it only rises and falls (the Log raft's deck and mast solids, so a player on the deck stands on the drawn deck).

static var sea_height: Callable = Callable()   # (world point) -> the drawn sea's height there; set by the client scene

const RISE_M := 0.04
const TILT_DEG := 1.5
const SEA_NEAR_M := 0.05     # the server sets a boat on the sea at exactly 0 m; a lake or river near sea level keeps the gentle bob
const SEA_TILT_DEG := 4.0
const SLOPE_M := 2.0          # how far fore, aft and to each side the swell is read for the tilt

var tilt: bool = true


func _process(_delta: float) -> void:
	var base: Node3D = get_parent() as Node3D
	var at: Vector3 = base.global_position if base != null and base.is_inside_tree() else Vector3.ZERO
	if sea_height.is_valid() and base != null and absf(at.y) < SEA_NEAR_M:
		position.y = float(sea_height.call(at)) - at.y

		if tilt:
			var frame: Basis = (base.global_basis if base.is_inside_tree() else base.basis).orthonormalized()
			var fore: Vector3 = frame.z * SLOPE_M
			var side: Vector3 = frame.x * SLOPE_M
			var pitch: float = atan2(float(sea_height.call(at - fore)) - float(sea_height.call(at + fore)), SLOPE_M * 2.0)   # bow (+Z) up: rotation.x negative
			var roll: float = atan2(float(sea_height.call(at + side)) - float(sea_height.call(at - side)), SLOPE_M * 2.0)
			rotation.x = clampf(pitch, -deg_to_rad(SEA_TILT_DEG), deg_to_rad(SEA_TILT_DEG))
			rotation.z = clampf(roll, -deg_to_rad(SEA_TILT_DEG), deg_to_rad(SEA_TILT_DEG))

		return

	var t: float = float(Time.get_ticks_msec()) * 0.001 + fposmod(at.x * 0.37 + at.z * 0.61, TAU)   # one clock for every part of a boat; boats side by side differ
	position.y = sin(t * 0.9) * RISE_M

	if tilt:
		rotation.x = deg_to_rad(sin(t * 0.7) * TILT_DEG)
		rotation.z = deg_to_rad(sin(t * 0.55 + 1.3) * TILT_DEG)
