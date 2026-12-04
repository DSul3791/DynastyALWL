extends RefCounted

# A blow felt (R-COMBAT-HIT-FELT, Dave 3 Dec 2026: a friend fought a moose to its death and only then saw his health at a quarter; "knock
# players down knock them backwards make sounds"). Every animal, wolf, goblin and bandit blow that lands on a player (server_items.gd
# hurt_player, with the attacker's position) comes here. The server decides, by the attacker's size (data/animals/knock.json): big ones push
# the player back and knock them down for a moment, medium ones stagger them back, small ones only nip. The push is cut short before a wall,
# deep water, a bank or a drop; the victim's client moves it with its own collision (never into the ground), and the others see it in the
# player rows (a knockdown is drawn lying, as a faint). After it, safe_s passes before another push or knockdown (no stun-lock,
# R-CORE-NO-DEATH). The damage itself is not changed here.
# The victim is told by send (peer, from, push, down_ms): every landed blow, a nip with no push too, so its screen shows the blow's side.

const CFG_PATH := "res://data/animals/knock.json"
const Swim := preload("res://src/shared/swim.gd")

var cfg: Dictionary = {}
var blocked: Callable          # (from, to) -> bool: a wall or structure between (server_animals.gd blow_blocked); unset: none
var ground_height: Callable    # (x, z) -> ground height, or NAN (server_items.ground_height)
var water_depth_at: Callable   # (position) -> metres of water there (server_items.water_depth_at); unset: not checked
var send: Callable             # (peer, from: Vector3, push: Vector3, down_ms: int)
var now_ms: Callable = func() -> int: return Time.get_ticks_msec()

var _down: Dictionary = {}     # peer -> server ms the knockdown ends
var _safe: Dictionary = {}     # peer -> server ms before which no new push or knockdown


func _init() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CFG_PATH)) if FileAccess.file_exists(CFG_PATH) else null
	cfg = parsed if typeof(parsed) == TYPE_DICTIONARY else {}


# "big", "medium" or "small" for an attacker (the cause hurt_player was given: a species, "wolves" or "bandit").
func size_of(cause: String) -> String:
	var kinds: Dictionary = cfg.get("kinds", {})

	for size in kinds:
		if cause in (kinds[size] as Array):
			return str(size)

	return str(cfg.get("default_size", "small"))


# The size's row: push_m, push_s, down_s.
func row_of(cause: String) -> Dictionary:
	return (cfg.get("sizes", {}) as Dictionary).get(size_of(cause), {})


func down(peer: int) -> bool:
	return int(now_ms.call()) < int(_down.get(peer, 0))


# A blow from `cause` at `from` landed on `peer` at `at` (the reported capsule middle, as every player position). `free`: false while swimming or on a ladder (no push, no
# knockdown, the side is still sent). Returns {"push": Vector3, "down_s": float}: what was decided.
func blow(peer: int, cause: String, from: Vector3, at: Vector3, free: bool = true) -> Dictionary:
	var row: Dictionary = row_of(cause)
	var now: int = int(now_ms.call())
	var push: Vector3 = Vector3.ZERO
	var down_s: float = 0.0

	if free and now >= int(_safe.get(peer, 0)) and not down(peer):
		push = path(from, at, float(row.get("push_m", 0.0)))
		down_s = float(row.get("down_s", 0.0))

		if push != Vector3.ZERO or down_s > 0.0:
			_safe[peer] = now + int((down_s + float(cfg.get("safe_s", 3.0))) * 1000.0)

		if down_s > 0.0:
			_down[peer] = now + int(down_s * 1000.0)

	if send.is_valid() and from.is_finite():
		send.call(peer, from, push, int(down_s * 1000.0))

	return {"push": push, "down_s": down_s}


# The push away from `from` for a player at `at`, `want_m` long, flat, cut short at the last step that is clear (no wall or structure
# between, no deep water, no bank above climb_m or drop below drop_m). Zero when the first step is not clear.
func path(from: Vector3, at: Vector3, want_m: float) -> Vector3:
	var away: Vector2 = Vector2(at.x - from.x, at.z - from.z)

	if want_m <= 0.0 or not from.is_finite():
		return Vector3.ZERO

	if away.length() < 0.01:
		away = Vector2(1.0, 0.0)   # on top of the player: any way out

	var dir: Vector3 = Vector3(away.x, 0.0, away.y).normalized()
	var step: float = maxf(float(cfg.get("step_m", 0.25)), 0.05)
	var got: float = 0.0

	while got < want_m - 0.001:
		var d: float = minf(got + step, want_m)   # the last step lands on want_m itself

		if not _clear(at, at + dir * d):
			break

		got = d

	return dir * got


func _clear(at: Vector3, to: Vector3) -> bool:
	if blocked.is_valid() and bool(blocked.call(at, to)):
		return false

	var feet: float = at.y - Swim.BODY_HEIGHT_M * 0.5

	if ground_height.is_valid():
		var g: float = float(ground_height.call(to.x, to.z))

		if not is_nan(g) and (g - feet > float(cfg.get("climb_m", 0.6)) or feet - g > float(cfg.get("drop_m", 1.5))):
			return false

	if water_depth_at.is_valid() and float(water_depth_at.call(Vector3(to.x, feet, to.z))) > float(cfg.get("deep_water_m", 0.9)):
		return false

	return true


# Each strain look: true once when `peer`'s knockdown is over (the caller stands them up).
func ended(peer: int) -> bool:
	if not _down.has(peer) or down(peer):
		return false

	_down.erase(peer)
	return true


func forget(peer: int) -> void:
	_down.erase(peer)
	_safe.erase(peer)
