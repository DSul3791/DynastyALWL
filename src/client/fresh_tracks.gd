extends Node3D

# Fresh tracks (hunting thread, 23 Nov 2026; Dave: "making game trails actually visible with signs of game ... extrapolate from them and see
# what would make for a fun hunting game"): a live animal walking near the player leaves marks where its feet land, fading over life_s,
# so a hunter can follow the animal itself, not only its trail. Client only: each print comes from animal_view's `stepped` signal (a
# footfall of a drawn animal, read only; the animals thread's hook), so there is no message, no server work and no protocol change. Every
# client near the animal draws the same animal's steps. A higher Tracking keeps them in sight longer (life_s x up to life_mult at 100).
# One MultiMesh per print shape (hoof, paw, hop, boot), at most max_prints in all, rebuilt at most twice a second and only while marks change.
# Tracks in snow (winter life plan, 22 Dec 2026, /mnt/project-files/design/WINTER_LIFE_PLAN.md; fresh_tracks.json "snow"): on lying snow a
# print lasts snow.life_s, shows from snow.draw_m, is drawn as a blue-grey dent, and falling snow fills it snow.fill_x times faster; people
# walking on snow leave boot prints (on_walk). A print's age runs on its own clock (_vclock): real time off snow, slower on snow, faster in a
# snowfall, so a print laid on bare ground and then snowed over still fades in order (the oldest first).

const CONFIG := "res://data/look/fresh_tracks.json"
const TrailSigns := preload("res://src/client/trail_signs.gd")   # compass words
const PRINT_COLOR := Color(0.17, 0.13, 0.09)
const BOOT_FILL_MAX := 16   # boot prints laid for one long step at most (a run at a slow frame); past it the line skips

var cfg: Dictionary = {}
var shape_of: Dictionary = {}      # animal kind -> "hoof", "paw" or "hop" (data/look/fresh_tracks.json kinds)
var marks: Array = []             # [Vector3 at, yaw, born msec, shape, kind, born on _vclock], oldest first
var ground_snow: float = 0.0       # the lying snow at the player, 0..1 (weather_look.gd sets it each frame)
var snowing: float = 0.0           # falling snow, 0..1 (weather_look.gd)
var _vclock: float = NAN           # the prints' age clock, msec: real time off snow, slower on snow, faster while snow falls on it
var _v_real: int = 0               # the real msec _vclock was last moved at
var _walkers: Dictionary = {}      # walker key -> [Vector3 last boot print, msec]: one boot print every snow.boot_gap_m
var _boots: int = 0                # boot prints among the marks (at most snow.boot_max, so walkers never crowd out the animals' lines)
var _side_n: int = 0               # counts prints laid: the left and right foot alternate (marks.size() stops changing at the cap)
var tracking: int = 0              # the player's Tracking (terrain_client sets it each frame with the trail signs)
var player_at: Callable            # () -> the player's position: marks farther than draw_m are not laid
var _recent: Array = []            # [kind, Vector3, msec, index of its print, followed] of the footfalls of the last 2 s, for the heading of the next
var _nodes: Dictionary = {}        # shape -> MultiMeshInstance3D
var _dirty: bool = false
var _next_msec: int = 0


func _init() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG))
	cfg = parsed if typeof(parsed) == TYPE_DICTIONARY else {}

	for shape in (cfg.get("kinds", {}) as Dictionary):
		for kind in cfg["kinds"][shape]:
			shape_of[str(kind)] = str(shape)


# How long a print stays at a Tracking level, in real seconds.
static func life_s(level: int, c: Dictionary) -> float:
	return float(c.get("life_s", 600.0)) * lerpf(1.0, float(c.get("life_mult", 2.0)), clampf(float(level) / 100.0, 0.0, 1.0))


# Is the ground white enough here for snow prints (fresh_tracks.json snow.from)?
func on_snow() -> bool:
	return ground_snow >= float(_snow().get("from", 0.5))


func _snow() -> Dictionary:
	return cfg.get("snow", {})


# The prints' age clock at `now`: moves at real speed off snow, life_s / snow.life_s on snow, and snow.fill_x times that while snow falls.
func _vnow(now: int) -> float:
	if is_nan(_vclock):
		_vclock = float(now)
	else:
		var rate: float = 1.0

		if on_snow():
			rate = float(cfg.get("life_s", 600.0)) / maxf(float(_snow().get("life_s", 1800.0)), 1.0)

			if snowing >= float(_snow().get("fill_from", 0.1)):
				rate *= float(_snow().get("fill_x", 6.0))

		_vclock += float(now - _v_real) * rate

	_v_real = now
	return _vclock


func _max_prints() -> int:
	return int(_snow().get("max_prints", 1500)) if on_snow() else int(cfg.get("max_prints", 480))


# A footfall of a drawn animal (animal_view.stepped). Kinds with no print shape (birds, frogs) and steps far from the player leave nothing.
func on_step(kind: String, at: Vector3, now_msec: int = -1) -> void:
	var shape: String = str(shape_of.get(kind, ""))

	if shape == "":
		return

	var now: int = Time.get_ticks_msec() if now_msec < 0 else now_msec
	var reach: float = float(_snow().get("draw_m", 60.0)) if on_snow() else float(cfg.get("draw_m", 30.0))

	if player_at.is_valid() and (player_at.call() as Vector3).distance_to(at) > reach:
		return

	_recent = _recent.filter(func(r): return now - int(r[2]) < 2000)
	var yaw: float = NAN   # unknown until a second footfall of the same walk says which way it goes (never guessed: the reading would lie)
	var stride: float = float(cfg.get("stride_m", 1.6))
	var newest: Array = []  # the same kind's last footfall
	var ends: Array = []    # the same kind's footfalls of the last 2 s within two strides that no later step has followed: the walks it may go on

	for r in _recent:
		if str(r[0]) != kind:
			continue

		newest = r

		if not bool(r[4]) and Vector2(at.x - (r[1] as Vector3).x, at.z - (r[1] as Vector3).z).length() <= stride * 2.0:
			ends.append(r)

	if not newest.is_empty() and Vector2(at.x - (newest[1] as Vector3).x, at.z - (newest[1] as Vector3).z).length() < float(cfg.get("min_gap_m", 0.6)):
		return   # a gait count that barely moved (turning, a shuffle): no new print, so the list holds a walk of minutes, not seconds

	# The heading only when one walk can be going on here: exactly one unfollowed footfall of the kind within two strides, and it within one.
	# Two (animals grazing close, a herd pressed together) could be either: no heading rather than a wrong one (review 23 Nov). The signal
	# carries no animal, so two of a kind closer than a stride are still told apart only by this.
	if ends.size() == 1 and Vector2(at.x - (ends[0][1] as Vector3).x, at.z - (ends[0][1] as Vector3).z).length() <= stride:
		var last: Array = ends[0]
		last[4] = true
		yaw = Vector2(at.x - (last[1] as Vector3).x, at.z - (last[1] as Vector3).z).angle()

		if int(last[3]) >= 0 and int(last[3]) < marks.size() and is_nan(float(marks[int(last[3])][1])):
			marks[int(last[3])][1] = yaw   # the first print of the walk learns its heading from the second

	var side_yaw: float = 0.0 if is_nan(yaw) else yaw
	_side_n += 1
	var side: Vector2 = Vector2(cos(side_yaw), sin(side_yaw)).orthogonal() * float(cfg.get("side_m", 0.07)) * (1.0 if _side_n % 2 == 0 else -1.0)
	marks.append([Vector3(at.x + side.x, at.y, at.z + side.y), yaw, now, shape, kind, _vnow(now)])
	_recent.append([kind, at, now, marks.size() - 1, false])

	if marks.size() > _max_prints():
		_cut_front(marks.size() - _max_prints())

	_dirty = true


# A person walking (the player or another drawn player, weather_look.gd, feet on the ground): on snow only, one boot print every
# snow.boot_gap_m, alternating sides, along the way they walk. `key` tells walkers apart. The reading names no one (a print says whose
# kind, not whose name: no tracking a player down to rob them).
func on_walk(key: String, at: Vector3, now_msec: int = -1) -> void:
	if not on_snow():
		_walkers.erase(key)
		return

	var now: int = Time.get_ticks_msec() if now_msec < 0 else now_msec

	if player_at.is_valid() and (player_at.call() as Vector3).distance_to(at) > float(_snow().get("draw_m", 60.0)):
		_walkers.erase(key)
		return   # a walker drawn far off: no print out of the player's sight

	var last: Array = _walkers.get(key, [])
	# A jump (a teleport, a respawn) is a step faster than boot_jump_mps, and at least boot_jump_m: a slow frame at a run is no jump.
	var since_s: float = minf(float(now - int(last[1])) / 1000.0, 1.0) if not last.is_empty() else 0.0   # a walker not seen for a while: no long fill
	var jump_m: float = maxf(float(_snow().get("boot_jump_m", 4.0)), float(_snow().get("boot_jump_mps", 20.0)) * since_s)

	if last.is_empty() or (last[0] as Vector3).distance_to(at) > jump_m:
		_walkers[key] = [at, now]   # the first step seen, or a jump: no print until the next step
		return

	var from: Vector3 = last[0]
	var step: Vector2 = Vector2(at.x - from.x, at.z - from.z)
	var gap: float = float(_snow().get("boot_gap_m", 0.75))

	if step.length() < gap:
		last[1] = now   # the sample time, so standing still does not stretch the next jump limit
		return

	# Lane B 23 Dec: at a run with a slow frame the samples are metres apart; the prints fill the step, one every gap, so the line has no holes.
	var yaw: float = step.angle()
	var count: int = mini(floori(step.length() / gap), BOOT_FILL_MAX)

	for n in count:
		var spot: Vector3 = from.lerp(at, float(n + 1) * gap / step.length())
		_side_n += 1
		var side: Vector2 = Vector2(cos(yaw), sin(yaw)).orthogonal() * float(_snow().get("boot_side_m", 0.1)) * (1.0 if _side_n % 2 == 0 else -1.0)
		marks.append([Vector3(spot.x + side.x, spot.y, spot.z + side.y), yaw, now, "boot", "person", _vnow(now)])
		_boots += 1

	_walkers[key] = [from.lerp(at, float(count) * gap / step.length()) if count < BOOT_FILL_MAX else at, now]   # the rest of the step counts to the next print

	while _boots > int(_snow().get("boot_max", 250)) and _first_boot() >= 0:
		_drop_at(_first_boot())   # the oldest boot prints go, not an animal's line

	if marks.size() > _max_prints():
		_cut_front(marks.size() - _max_prints())

	_dirty = true


# Called each frame: drops marks past their life and redraws, at most twice a second, only when something changed or is fading.
func update(now_msec: int = -1) -> void:
	var now: int = Time.get_ticks_msec() if now_msec < 0 else now_msec

	if now < _next_msec:
		return

	_next_msec = now + 500

	if marks.is_empty() and not _dirty:
		return

	var life: float = life_s(tracking, cfg) * 1000.0
	var vnow: float = _vnow(now)
	var gone: int = 0   # marks are oldest first, so the expired ones are at the front

	while gone < marks.size() and vnow - float(marks[gone][5]) >= life:
		gone += 1

	_dirty = _dirty or not marks.is_empty()   # marks fade as they age
	_cut_front(gone)

	if not _dirty:
		return

	_dirty = false
	var rows: Dictionary = {"hoof": [], "paw": [], "hop": [], "boot": []}

	for p in marks:
		var age: float = (vnow - float(p[5])) / life
		(rows[str(p[3])] as Array).append([p[0], 0.0 if is_nan(float(p[1])) else float(p[1]), clampf(1.0 - age * age, 0.0, 1.0)])   # strong while fresh, fading out at the end

	var tint: Color = PRINT_COLOR

	if on_snow():
		var c: Array = _snow().get("color", [0.4, 0.45, 0.55])
		tint = Color(float(c[0]), float(c[1]), float(c[2]))   # a dent in snow is a blue-grey shadow, not a mud mark

	for shape in rows:
		_fill(shape, rows[shape], tint)


# Reading a fresh print (hunting thread, 23 Nov 2026): the newest print of each animal kind within read_m, as [index, point] for the aim.
func readable(player: Vector3, now_msec: int = -1) -> Array:
	var now: int = Time.get_ticks_msec() if now_msec < 0 else now_msec
	var out: Array = []
	var seen: Dictionary = {}
	var life: float = life_s(tracking, cfg) * 1000.0

	if marks.is_empty():
		return out

	var vnow: float = _vnow(now)

	for n in range(marks.size() - 1, -1, -1):
		var m: Array = marks[n]

		if vnow - float(m[5]) >= life * 0.9 or Vector2((m[0] as Vector3).x - player.x, (m[0] as Vector3).z - player.z).length() > float(cfg.get("read_m", 3.0)):
			continue   # flat, as the trail signs; not the last tenth of its life, when it has faded out of sight

		var tag: String = "%s %d %d" % [str(m[4]), roundi((m[0] as Vector3).x), roundi((m[0] as Vector3).z)]

		if not seen.has(tag):
			seen[tag] = true
			out.append([n, (m[0] as Vector3) + Vector3(0.0, 0.03, 0.0)])

	return out


# What a fresh print says (data/look/fresh_tracks.json "read"): whose it is and how old for anyone, a warning for a predator's; from
# read_way_level which way it was heading.
static func read_text(mark: Array, level: int, now_msec: int, c: Dictionary) -> String:
	var lines: Dictionary = c.get("read", {})
	var kind: String = str(mark[4])
	var who: String = str((lines.get("names", {}) as Dictionary).get(kind, kind.replace("_", " ")))
	var age_s: float = float(now_msec - int(mark[2])) / 1000.0
	var ages: Dictionary = lines.get("ages", {})
	var age: String = str(ages.get("now", "made just now")) if age_s < 60.0 else (str(ages.get("minutes", "made minutes ago")) if age_s < 300.0 else str(ages.get("older", "made a while ago")))
	var text: String = str(lines.get("what", "%s prints, %s.")) % [who.substr(0, 1).to_upper() + who.substr(1), age]

	if (lines.get("predators", []) as Array).has(kind):
		text += " " + str(lines.get("warning", "Something dangerous is about."))

	if level >= int(c.get("read_way_level", 10)) and not is_nan(float(mark[1])):   # a heading only when its steps told it
		var yaw: float = float(mark[1])
		text += " " + str(lines.get("way", "It was heading %s.")) % TrailSigns.compass(Vector2(cos(yaw), sin(yaw)))

	return text


# Drops the n oldest marks; the recent footfalls' print indexes move with them (an index under 0 is a print gone).
func _cut_front(n: int) -> void:
	if n <= 0:
		return

	for m in marks.slice(0, n):
		_boots -= 1 if str(m[3]) == "boot" else 0

	marks = marks.slice(n)

	for r in _recent:
		r[3] = int(r[3]) - n


# The index of the oldest boot print (-1 when none).
func _first_boot() -> int:
	for n in marks.size():
		if str(marks[n][3]) == "boot":
			return n

	return -1


# Drops one mark from the middle; the recent footfalls' print indexes past it move down, its own goes to -1 (gone).
func _drop_at(index: int) -> void:
	if index < 0 or index >= marks.size():
		return

	_boots -= 1 if str(marks[index][3]) == "boot" else 0
	marks.remove_at(index)

	for r in _recent:
		r[3] = -1 if int(r[3]) == index else (int(r[3]) - 1 if int(r[3]) > index else int(r[3]))

	_dirty = true


func mark_at(index: int) -> Array:
	return marks[index] if index >= 0 and index < marks.size() else []


func shown() -> int:
	return marks.size()


func _fill(shape: String, rows: Array, tint: Color = PRINT_COLOR) -> void:
	if rows.is_empty() and not _nodes.has(shape):
		return

	if not _nodes.has(shape):
		var node: MultiMeshInstance3D = MultiMeshInstance3D.new()
		node.name = "FreshTracks_" + shape
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var multi: MultiMesh = MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.use_colors = true
		multi.mesh = _mesh(shape)
		node.multimesh = multi
		add_child(node)
		_nodes[shape] = node

	var mm: MultiMesh = (_nodes[shape] as MultiMeshInstance3D).multimesh

	if mm.instance_count != rows.size():
		mm.instance_count = rows.size()

	if not rows.is_empty():
		mm.buffer = pack(rows, tint, float(cfg.get("alpha", 0.85)))   # one write for every print, not two a print (CLIENT_LOOPS_1JAN.md item 9: up to 1,500 prints twice a second)


# The prints as a MultiMesh buffer (TRANSFORM_3D with colours: 12 floats of the transform by rows, then 4 of the colour, a print): each turned so
# its long side (z) lies along its heading, just over the ground, its colour `tint` at `alpha` times its fade.
static func pack(rows: Array, tint: Color, alpha: float) -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(rows.size() * 16)

	for n in rows.size():
		var row: Array = rows[n]
		var b: Basis = Basis(Vector3.UP, PI * 0.5 - float(row[1]))
		var at: Vector3 = (row[0] as Vector3) + Vector3(0.0, 0.012, 0.0)
		var i: int = n * 16
		out[i] = b.x.x
		out[i + 1] = b.y.x
		out[i + 2] = b.z.x
		out[i + 3] = at.x
		out[i + 4] = b.x.y
		out[i + 5] = b.y.y
		out[i + 6] = b.z.y
		out[i + 7] = at.y
		out[i + 8] = b.x.z
		out[i + 9] = b.y.z
		out[i + 10] = b.z.z
		out[i + 11] = at.z
		out[i + 12] = tint.r
		out[i + 13] = tint.g
		out[i + 14] = tint.b
		out[i + 15] = alpha * float(row[2])

	return out


func _mesh(shape: String) -> Mesh:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.roughness = 1.0
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var box: BoxMesh = BoxMesh.new()
	var size: Array = (cfg.get("size_m", {}) as Dictionary).get(shape, [0.07, 0.09])
	box.size = Vector3(float(size[0]), 0.006, float(size[1]))
	box.material = material
	return box
