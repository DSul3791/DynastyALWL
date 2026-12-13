extends RefCounted
# Server check of running speed (docs/TODO.md Piece 0b; ideas triage 5 Dec 2026 line 11). The server notes how fast each player really moves,
# measured flat over SPEED_WINDOW_S of reported positions, and writes one "Speed:" log line when a player outruns every gait by far. It only
# watches: nothing is pulled back or refused, so an honest player never feels it (a lag burst, a knock or a slide is averaged out over the
# window, and a false line costs nothing). What to do with a fast mover (pull back, refuse) is Dave's decision once player versus player matters.
# One rule acts (TODO 12): the server reads a raised shield only at a walking pace (walking(), from the last RECENT_S of reports).

const SPEED_WINDOW_S := 2.0      # the pace is judged over this much reported movement
const TOP_MPS := 13.5            # 1.5 x the client's RUN_SPEED (9.0 m/s, scenes/terrain_client/terrain_client.gd); SCALE_PLAN "max about 1.5x run speed"
const JUMP_M := 30.0             # one step this long is a teleport (respawn, a rescue, a resume spot): the window starts again, no line
const SAY_EVERY_MS := 30000      # one line a player at most this often

var _win: Dictionary = {}        # peer -> [last position, last ms, metres in the window, window start ms]
var _said_ms: Dictionary = {}    # peer -> when its last line was written
var _recent: Dictionary = {}     # peer -> [[flat position, ms], ...]: the reports of the last RECENT_S, oldest first

const RECENT_S := 0.6            # recent_mps looks back this far (3 position reports at 0.2 s)
const WALK_TOP_MPS := 5.6        # faster than this is not a walk (a raised shield walks: protection.json note_shield): over the 3.7 m/s path walk and a walking dodge (about 5.2 over 0.6 s), under the 7.2 m/s side run


# A position report: "" or the log line for a player who outran TOP_MPS over a whole window. `exempt`: admin mode (flying is allowed there).
func note(peer: int, position: Vector3, now_ms: int, exempt: bool = false) -> String:
	_note_recent(peer, position, now_ms, exempt)
	var w: Array = _win.get(peer, [])

	if exempt or w.is_empty() or not position.is_finite():
		_win[peer] = [position, now_ms, 0.0, now_ms]
		return ""

	var step: float = Vector2(position.x - (w[0] as Vector3).x, position.z - (w[0] as Vector3).z).length()

	if step > JUMP_M or now_ms < int(w[1]):
		_win[peer] = [position, now_ms, 0.0, now_ms]
		return ""

	w[0] = position
	w[1] = now_ms
	w[2] = float(w[2]) + step
	var span_s: float = float(now_ms - int(w[3])) / 1000.0

	if span_s < SPEED_WINDOW_S:
		return ""

	var mps: float = float(w[2]) / span_s
	_win[peer] = [position, now_ms, 0.0, now_ms]

	if mps <= TOP_MPS or now_ms - int(_said_ms.get(peer, -SAY_EVERY_MS)) < SAY_EVERY_MS:
		return ""

	_said_ms[peer] = now_ms
	return "Speed: peer %d moved %.0f m in %.1f s (%.1f m/s, the top is %.1f): watched only" % [peer, mps * span_s, span_s, mps, TOP_MPS]


func forget(peer: int) -> void:
	_win.erase(peer)
	_said_ms.erase(peer)
	_recent.erase(peer)


# How fast this player moved flat over the last RECENT_S of reports (0.0 when unknown). TODO 12: the server reads the raised-shield flag only
# at a walking pace or slower (`walking`), so a client cannot run with its shield up.
func recent_mps(peer: int) -> float:
	var r: Array = _recent.get(peer, [])

	if r.size() < 2 or int(r[-1][1]) <= int(r[0][1]):
		return 0.0

	return (r[-1][0] as Vector2).distance_to(r[0][0]) / (float(int(r[-1][1]) - int(r[0][1])) / 1000.0)


func walking(peer: int) -> bool:
	return recent_mps(peer) <= WALK_TOP_MPS


func _note_recent(peer: int, position: Vector3, now_ms: int, exempt: bool) -> void:
	var r: Array = _recent.get(peer, [])
	var flat: Vector2 = Vector2(position.x, position.z)

	if exempt or not position.is_finite() or (not r.is_empty() and (now_ms < int(r[-1][1]) or flat.distance_to(r[-1][0]) > JUMP_M)):
		r = []   # admin flying or a teleport: start again

	if position.is_finite():
		r.append([flat, now_ms])

	while r.size() > 2 and now_ms - int(r[1][1]) >= int(RECENT_S * 1000.0):
		r.pop_front()   # keep the newest report that is at least RECENT_S old as the first

	_recent[peer] = r
