extends SceneTree

# Finding south by the stars (Dave 30 Nov 2026; docs/design/STARS.md). Checks:
# - the star sphere: the sky's south pole stands 57 degrees up in the south (+z) at the starter latitude, and the Southern Cross never sets there;
# - the Cross's long arm (Gacrux to Acrux) points toward that pole at every hour, and the whole sky turns round it through the night;
# - looking at the Cross on a clear night for READ_S counts once a night; clouds, looking away or the Cross too low do not;
# - the server counts ACT_STARS for the goal only by night, under a clear sky, out from under rock, once a night.
#   godot --headless --path . --script res://src/worldgen/tools/test_stars.gd

const DayCycle := preload("res://src/client/day_cycle.gd")
const StarReading := preload("res://src/client/star_reading.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const DIR := "user://test_stars"

var failures: int = 0
var clock: Array = [0.0]
var cloud: Array = [0.1]


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	_sphere()
	_reading()
	_server()
	print("stars: %d failures" % failures)
	quit(1 if failures > 0 else 0)


func _sphere() -> void:
	var phi: float = deg_to_rad(-57.0)
	var pole: Vector3 = -DayCycle.star_sphere(phi, 0.0).z   # the sky's south pole
	check(absf(rad_to_deg(asin(pole.y)) - 57.0) < 0.5 and pole.z > 0.5, "the south pole of the sky stands 57 degrees up in the south (%s)" % str(pole))

	for step in 24:
		var turn: Basis = DayCycle.star_sphere(phi, TAU * float(step) / 24.0)
		var acrux: Vector3 = turn * DayCycle.on_sphere(float(DayCycle.NAMED_STARS[0][0]), float(DayCycle.NAMED_STARS[0][1]))
		var gacrux: Vector3 = turn * DayCycle.on_sphere(float(DayCycle.NAMED_STARS[2][0]), float(DayCycle.NAMED_STARS[2][1]))
		check(acrux.y > 0.3 and gacrux.y > 0.3, "the Cross never sets at 57 S (hour %d: %.2f, %.2f)" % [step, acrux.y, gacrux.y])
		var off_line: float = absf(gacrux.cross(acrux).normalized().dot(-turn.z))   # the pole's distance from the great circle through the long arm
		check(off_line < 0.08 and acrux.dot(-turn.z) > gacrux.dot(-turn.z), "its long arm points to the pole at hour %d (%.3f)" % [step, off_line])
		check(is_equal_approx((-turn.z).dot(pole), 1.0), "the pole stays put while the sky turns")

	var day = DayCycle.new()
	day.update(23.0, 120, 120.0)
	var early: Vector3 = day.cross_toward()
	day.update(2.0, 121, 121.0)
	check(early.angle_to(day.cross_toward()) > deg_to_rad(15.0), "the Cross moves round the pole through the night")


func _reading() -> void:
	check(StarReading.ACT_STARS == Net.ACT_STARS, "the star reading sends the server's ACT_STARS")
	var r = StarReading.new()
	var cross: Vector3 = Vector3(0.0, 0.6, 0.8).normalized()
	var away: Vector3 = Vector3(0.0, 0.6, -0.8).normalized()
	check(not r.step(1.0, cross, cross, 1.0, 10.2), "one second is not enough")
	check(r.step(1.0, cross, cross, 1.0, 10.2), "two seconds on the Cross read it")
	check(not r.step(1.0, cross, cross, 1.0, 10.3) and not r.step(1.0, cross, cross, 1.0, 10.3), "once a night")
	check(r.step(1.0, cross, cross, 1.0, 11.2) or r.step(1.0, cross, cross, 1.0, 11.2), "again the next night")
	var fresh = StarReading.new()
	fresh.step(1.0, cross, cross, 1.0, 20.2)
	fresh.step(1.0, away, cross, 1.0, 20.2)
	check(not fresh.step(1.0, cross, cross, 1.0, 20.2), "looking away starts the count again")
	check(fresh.step(1.0, cross, cross, 1.0, 20.2), "then two whole seconds read it")
	check(not StarReading.looking_at_cross(cross, cross, 0.2), "no reading through cloud")
	check(not StarReading.looking_at_cross(Vector3(0.0, 0.02, 1.0), Vector3(0.0, 0.02, 1.0).normalized(), 1.0), "not with the Cross on the horizon")


func _server() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = func(_x, _z): return 10.0
	items.game_seconds = func(): return clock[0]
	items.weather_now = func(): return {"cloud": cloud[0]}
	items.setup(ItemTableScript.load_default(), DIR)
	items.peer_connected_hello(1, "starsreader01")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	var counted: Callable = func() -> int: return int(items._goal_state_of(1)["goal_counts"].get("event:stars_south", 0))

	clock[0] = 86400.0 * 10.0 + 13.0 * 3600.0
	items.action(1, Net.ACT_STARS, 0, 0, 0, Vector3.ZERO)
	check(counted.call() == 0, "by day it counts nothing")

	clock[0] = 86400.0 * 10.0 + 23.0 * 3600.0
	cloud[0] = 0.9
	items.action(1, Net.ACT_STARS, 0, 0, 0, Vector3.ZERO)
	check(counted.call() == 0, "under an overcast it counts nothing")

	cloud[0] = 0.1
	items.player_under_rock = func(_p): return true
	items.action(1, Net.ACT_STARS, 0, 0, 0, Vector3.ZERO)
	check(counted.call() == 0, "in a cave it counts nothing")

	items.player_under_rock = func(_p): return false
	items.action(1, Net.ACT_STARS, 0, 0, 0, Vector3.ZERO)
	check(counted.call() == 1, "a clear night out under the sky counts")
	clock[0] += 3.0 * 3600.0
	items.action(1, Net.ACT_STARS, 0, 0, 0, Vector3.ZERO)
	check(counted.call() == 1, "once a night")
