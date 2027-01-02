extends SceneTree

# The one levelling rule (src/shared/level_plan.gd; Dave 1 Jan 2027 23:20Z: level ground under the whole blueprint, stairs and doors on
# reasonable land, a blended buffer round it; coordinator picks: 3 m to 8 m wide by the height step, refused past that; roads, other
# buildings and trunks keep their height). Pure: fake ground and keep Callables.
#   godot --headless --path . --script res://src/worldgen/tools/test_level_plan.gd

const LevelPlan := preload("res://src/shared/level_plan.gd")

var failures: int = 0
var slope: float = 0.1
var road_z: float = INF


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func ground(x: float, _z: float) -> float:
	return x * slope


func keep(p: Vector2) -> float:
	return absf(p.y - road_z) - 3.4 if road_z != INF else INF   # a road along x: 1.5 m lanes + 1.9 m surface


func _init() -> void:
	var box: Dictionary = {"x": 0.0, "z": 0.0, "dir": 0.0, "half_l": 6.0, "half_w": 4.0}
	var g: Callable = ground
	var k: Callable = keep
	var plan: Dictionary = LevelPlan.targets(box, 0.0, g, k)
	var spots: Array = plan["spots"]
	check(bool(plan["ok"]) and not spots.is_empty(), "a 0.1 slope: the plan is taken (%s, %d spots)" % [str(plan["why"]), spots.size()])
	var out_of: int = 0
	var box_off: int = 0
	var door_bad: int = 0

	for sp in spots:
		var at: Vector2 = Vector2(float(sp[0]), float(sp[1]))
		var gap: float = LevelPlan.gap(box, at)

		if gap >= 8.0:
			out_of += 1

		if gap <= 0.0 and not is_zero_approx(float(sp[2])):
			box_off += 1

		if gap > 0.0 and gap <= 1.0 and absf(float(sp[2])) > 0.35 + 0.001:
			door_bad += 1

	check(out_of == 0, "every changed cell lies inside the footprint plus the 8 m buffer (%d outside)" % out_of)
	check(box_off == 0, "the whole footprint is at the level height (%d off)" % box_off)
	check(door_bad == 0, "the first metre past the footprint (stairs and doors) is within an easy step of the level (%d off)" % door_bad)
	check(_worst(box, spots) <= 0.35 + 0.1 + 0.001, "no buffer step between 1 m neighbours is steeper than an easy walk (worst %.2f)" % _worst(box, spots))
	var flat_g: Callable = func(_x: float, _z: float) -> float: return 0.5
	var flat_w: Array = LevelPlan.reach(box, 0.0, Vector2(8.0, 0.0), flat_g)
	var step_g: Callable = func(_x: float, _z: float) -> float: return 1.4
	var step_w: Array = LevelPlan.reach(box, 0.0, Vector2(8.0, 0.0), step_g)
	var deep_g: Callable = func(_x: float, _z: float) -> float: return 2.0
	check(is_equal_approx(float(flat_w[0]), 3.0) and bool(flat_w[1]) and is_equal_approx(float(step_w[0]), 6.0) and not bool(LevelPlan.reach(box, 0.0, Vector2(8.0, 0.0), deep_g)[1]),
		"the buffer: 3 m at least, as wide as the height step needs (1.4 m: 6 m), refused past 8 m")
	var slope_w: Array = LevelPlan.reach(box, 0.0, Vector2(8.0, 0.0), g)
	var far: Array = spots.filter(func(sp): return float(sp[0]) > 6.0 + float(slope_w[0]) + 0.5)
	check(float(slope_w[0]) > 3.5 and float(slope_w[0]) < 4.5 and far.is_empty(), "on a slope the buffer widens for the ground still rising past it (%.2f m; %d cells past it)" % [float(slope_w[0]), far.size()])

	road_z = 12.0
	var by_road: Dictionary = LevelPlan.targets(box, 0.0, g, k)
	var on_road: int = 0

	for sp in by_road["spots"]:
		if keep(Vector2(float(sp[0]), float(sp[1]))) < float(sp[3]) + 0.5 - 0.001:
			on_road += 1

	check(bool(by_road["ok"]) and on_road == 0, "beside a road: no cut or fill sphere reaches the road surface, so the road keeps its height (%d)" % on_road)
	check(_worst(box, by_road["spots"]) <= 0.35 + 0.1 + 0.001, "beside a road the buffer eases back to the ground: no step at the road's edge (worst %.2f)" % _worst(box, by_road["spots"]))
	road_z = 2.0
	check(LevelPlan.targets(box, 0.0, g, k)["why"] == "kept", "a road under the footprint: refused")
	road_z = INF

	slope = 0.6
	var steep: Dictionary = LevelPlan.targets(box, 0.0, g, k)
	check(not bool(steep["ok"]) and steep["why"] == "steep", "a 0.6 slope (a 3.6 m step at the ends) needs more than 8 m: refused (%s)" % str(steep["why"]))
	slope = 0.1

	var turned: Dictionary = {"x": 10.0, "z": 5.0, "dir": PI / 2.0, "half_l": 6.0, "half_w": 4.0}
	check(is_zero_approx(LevelPlan.gap(turned, Vector2(10.0, 10.9))) and absf(LevelPlan.gap(turned, Vector2(14.9, 5.0)) - 0.9) < 0.001, "a box turned a quarter: its length runs along z")
	var piece: Array = [Vector2(0.0, 0.0), Vector2(2.0, 1.0), PI / 2.0, 0.0, 3.0]   # PlacementRules._box: yaw 90 degrees puts the 2 m half along z
	check(is_zero_approx(LevelPlan.boxes_gap([piece], Vector2(0.0, 1.9))) and absf(LevelPlan.boxes_gap([piece], Vector2(1.9, 0.0)) - 0.9) < 0.001 and LevelPlan.boxes_gap([], Vector2.ZERO) == INF,
		"a piece's footprint by its yaw, as PlacementRules._boxes_meet reads it")

	print("test_level_plan: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)


# The steepest step between 1 m grid neighbours in the box's frame, where at least one of the two is changed (the rest keep the ground).
func _worst(box: Dictionary, spots: Array) -> float:
	var h: Dictionary = {}

	for sp in spots:
		var d: Vector2 = LevelPlan.local(box, Vector2(float(sp[0]), float(sp[1])))
		h[Vector2i(roundi(d.x), roundi(d.y))] = float(sp[2])

	var worst: float = 0.0

	for key in h:
		for nb in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
			var other: Vector2i = key + nb
			var at: Vector2 = Vector2(float(box["x"]), float(box["z"])) + Vector2(other).rotated(float(box["dir"]))
			var y1: float = float(h.get(other, ground(at.x, at.y)))
			var y0: float = float(h[key])
			var g0: float = ground(float(box["x"]) + Vector2(key).rotated(float(box["dir"])).x, 0.0)
			var step: float = absf(y1 - y0)

			if step > absf(ground(at.x, at.y) - g0) + 0.05:
				worst = maxf(worst, step)

	return worst
