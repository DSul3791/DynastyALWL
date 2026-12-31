extends SceneTree

# World looks slice W2 (WORLD_LOOKS_PLAN.md, Dave 31 Dec 2026): hardwoods turn colour by stand, the same for every player, and every
# player's clouds drift on the shared game clock.
#   godot --headless --path . --script res://src/worldgen/tools/test_world_looks.gd

const FloraView := preload("res://src/flora/flora_view.gd")
const SkyClouds := preload("res://src/client/sky_clouds.gd")

var _failures: int = 0


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	_failures += 0 if ok else 1


# The AUTUMN family (index in AUTUMN_FAMILIES) a colour comes from, by its nearest palette entry; -1 if none is close.
func _family_of(c: Color) -> int:
	var best: int = -1
	var best_d: float = INF

	for f in range(FloraView.AUTUMN_FAMILIES.size()):
		for i in FloraView.AUTUMN_FAMILIES[f][1]:
			var a: Color = FloraView.AUTUMN[int(i)]

			for shade in [1.0 - FloraView.STAND_SHADE, 1.0, 1.0 + FloraView.STAND_SHADE]:
				var d: float = Vector3(a.r * shade - c.r, a.g * shade - c.g, a.b * shade - c.b).length()

				if d < best_d:
					best_d = d
					best = f

	return best


func _init() -> void:
	# Every AUTUMN entry is in exactly one family, and the weights add to 100.
	var seen: Dictionary = {}
	var weight: int = 0

	for f in FloraView.AUTUMN_FAMILIES:
		weight += int(f[0])

		for i in f[1]:
			seen[int(i)] = int(seen.get(int(i), 0)) + 1

	_check(weight == 100, "family weights add to 100 (got %d)" % weight)
	_check(seen.size() == FloraView.AUTUMN.size() and seen.values().max() == 1, "each autumn colour is in one family")

	# Same tree, same spot: the same colour on every call (every player sees the same wood).
	var spot: Vector3 = Vector3(53310.0, 12.0, 68440.0)
	_check(FloraView.stand_autumn_color(4711, spot) == FloraView.stand_autumn_color(4711, spot), "same id and spot give the same colour")

	# Trees across one stand: most share its colour family; about one in ten is a loner.
	var stands_checked: int = 0
	var stands_ok: int = 0
	var families: Dictionary = {}

	for sx in range(6):
		for sz in range(6):
			var centre: Vector3 = Vector3(52000.0 + sx * 400.0, 10.0, 67000.0 + sz * 400.0)
			var stand: Vector2i = FloraView.autumn_stand(centre)
			var counts: Dictionary = {}
			var total: int = 0

			for n in range(120):
				var p: Vector3 = centre + Vector3(float(n % 11) * 3.0 - 15.0, 0.0, floorf(float(n) / 11.0) * 3.0 - 15.0)

				if FloraView.autumn_stand(p) != stand:
					continue

				var fam: int = _family_of(FloraView.stand_autumn_color(sx * 100000 + sz * 1000 + n, p))
				counts[fam] = int(counts.get(fam, 0)) + 1
				total += 1

			if total < 30:
				continue

			stands_checked += 1
			var top: int = counts.values().max()
			families[counts.keys()[counts.values().find(top)]] = true

			if float(top) / float(total) >= 0.85:
				stands_ok += 1

	_check(stands_checked >= 20, "enough stands sampled (%d)" % stands_checked)
	_check(stands_ok == stands_checked, "every stand has one colour family for 85 %% or more of its trees (%d of %d)" % [stands_ok, stands_checked])
	_check(families.size() >= 2, "stands differ: %d colour families seen across the woods" % families.size())

	# A species with its own palette (birch gold) keeps to it.
	var gold: Array[Color] = [Color(0.95, 0.80, 0.20), Color(0.90, 0.72, 0.15)]
	var own_ok: bool = true

	for n in range(50):
		var c: Color = FloraView.stand_autumn_color(900 + n, spot + Vector3(float(n), 0.0, 0.0), gold)
		own_ok = own_ok and c.r > 0.75 and c.g > 0.6 and c.b < 0.3

	_check(own_ok, "a species palette stays its own colour")

	# Two clients that started at different times see the clouds at the same place: TIME + offset (wrapped at 3600) agree.
	var hour: float = 14.25
	var a_ticks: int = 123456
	var b_ticks: int = 2987654
	var a_time: float = fposmod(float(a_ticks) / 1000.0, 3600.0)
	var b_time: float = fposmod(float(b_ticks) / 1000.0, 3600.0)
	var a_cloud: float = fposmod(a_time + SkyClouds.cloud_clock_offset(hour, a_ticks), 3600.0)
	var b_cloud: float = fposmod(b_time + SkyClouds.cloud_clock_offset(hour, b_ticks), 3600.0)
	_check(absf(a_cloud - b_cloud) < 0.01 and absf(a_cloud - hour * 150.0) < 0.01, "two clients' cloud clocks agree (%.2f, %.2f)" % [a_cloud, b_cloud])

	print("test_world_looks: %s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	quit(1 if _failures > 0 else 0)
