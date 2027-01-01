extends SceneTree

# World looks slices W2 and W3 (WORLD_LOOKS_PLAN.md, Dave 31 Dec 2026): hardwoods turn colour by stand, the same for every player, and every
# player's clouds drift on the shared game clock; the ground keeps or raises its texture size on every tier.
#   godot --headless --path . --script res://src/worldgen/tools/test_world_looks.gd

const FloraView := preload("res://src/flora/flora_view.gd")
const SkyClouds := preload("res://src/client/sky_clouds.gd")
const GroundMaterial := preload("res://src/client/ground_material.gd")
const GROUND_PX_BASELINE := [256, 512, 1024, 1024]   # ground texture size per tier at the W1 baseline (f724d704e): never lower (Dave: never downgrade textures)

var _failures: int = 0


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	_failures += 0 if ok else 1


# True when colour c is the stand's base colour times one tree shade (1 +- STAND_SHADE, each channel clamped at 1).
func _is_shade_of(c: Color, base: Color) -> bool:
	var ratio: float = -1.0

	for k in range(3):
		var have: float = [c.r, c.g, c.b][k]
		var was: float = [base.r, base.g, base.b][k]

		if have >= 0.999:
			if was * (1.0 + FloraView.STAND_SHADE) < 0.999:
				return false

			continue

		var r: float = have / maxf(was, 0.0001)

		if r < 1.0 - FloraView.STAND_SHADE - 0.001 or r > 1.0 + FloraView.STAND_SHADE + 0.001:
			return false

		if ratio >= 0.0 and absf(r - ratio) > 0.003:
			return false

		ratio = r

	return true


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

	# Trees across one stand: most show its one colour; about one in ten is a loner.
	var stands_checked: int = 0
	var stands_ok: int = 0
	var bases: Dictionary = {}

	for sx in range(6):
		for sz in range(6):
			var centre: Vector3 = Vector3(52000.0 + sx * 400.0, 10.0, 67000.0 + sz * 400.0)
			var stand: Vector2i = FloraView.autumn_stand(centre)
			var base: Color = FloraView.stand_base_color(centre)
			var same: int = 0
			var total: int = 0

			for n in range(120):
				var p: Vector3 = centre + Vector3(float(n % 11) * 3.0 - 15.0, 0.0, floorf(float(n) / 11.0) * 3.0 - 15.0)

				if FloraView.autumn_stand(p) != stand:
					continue

				total += 1
				same += 1 if _is_shade_of(FloraView.stand_autumn_color(sx * 100000 + sz * 1000 + n, p), base) else 0

			if total < 30:
				continue

			stands_checked += 1
			bases[base] = true

			if float(same) / float(total) >= 0.85:
				stands_ok += 1

	_check(stands_checked >= 20, "enough stands sampled (%d)" % stands_checked)
	_check(stands_ok == stands_checked, "every stand shows its one colour on 85 %% or more of its trees (%d of %d)" % [stands_ok, stands_checked])
	_check(bases.size() >= 3, "stands differ: %d stand colours seen across the woods" % bases.size())

	# A species with its own palette (birch gold) keeps to it.
	var gold: Array[Color] = [Color(0.95, 0.80, 0.20), Color(0.90, 0.72, 0.15)]
	var own_ok: bool = true

	for n in range(50):
		var c: Color = FloraView.stand_autumn_color(900 + n, spot + Vector3(float(n), 0.0, 0.0), gold)
		own_ok = own_ok and c.r > 0.75 and c.g > 0.6 and c.b < 0.3

	_check(own_ok, "a species palette stays its own colour")

	# The per-chunk stand cache changes nothing: 400 trees over several stands, with and without one cache, default and species palette.
	var cache: Dictionary = FloraView.stand_cache()
	var cache_ok: bool = true

	for n in range(400):
		var p: Vector3 = spot + Vector3(float(n % 20) * 13.0 - 130.0, 0.0, floorf(float(n) / 20.0) * 13.0 - 130.0)
		cache_ok = cache_ok and FloraView.stand_autumn_color(n, p, FloraView.AUTUMN, cache) == FloraView.stand_autumn_color(n, p)
		cache_ok = cache_ok and FloraView.stand_autumn_color(n, p, gold, cache) == FloraView.stand_autumn_color(n, p, gold)

	_check(cache_ok and cache.size() > 30, "the stand cache gives the same colours as no cache (%d entries)" % cache.size())

	# Two clients that started at different times see the clouds at the same place: TIME + offset (wrapped at 3600) agree.
	var hour: float = 14.25
	var a_ticks: int = 123456
	var b_ticks: int = 2987654
	var a_time: float = fposmod(float(a_ticks) / 1000.0, 3600.0)
	var b_time: float = fposmod(float(b_ticks) / 1000.0, 3600.0)
	var a_cloud: float = fposmod(a_time + SkyClouds.cloud_clock_offset(hour, a_ticks), 3600.0)
	var b_cloud: float = fposmod(b_time + SkyClouds.cloud_clock_offset(hour, b_ticks), 3600.0)
	_check(absf(a_cloud - b_cloud) < 0.01 and absf(a_cloud - hour * 150.0) < 0.01, "two clients' cloud clocks agree (%.2f, %.2f)" % [a_cloud, b_cloud])

	# W3 ground: no tier's ground texture is smaller than the baseline, and Low is 512 px (G5).
	var px_ok: bool = GroundMaterial.TEXTURE_PX.size() == GROUND_PX_BASELINE.size()

	for q in range(GROUND_PX_BASELINE.size()):
		px_ok = px_ok and int(GroundMaterial.TEXTURE_PX[q]) >= int(GROUND_PX_BASELINE[q])

	_check(px_ok and int(GroundMaterial.TEXTURE_PX[0]) >= 512, "ground textures never below the baseline; Low 512 px (%s)" % str(GroundMaterial.TEXTURE_PX))
	var shader: String = GroundMaterial.SHADER
	_check(shader.contains("texture(ground_detail, vec3(uv_wide, float(k))), WIDE_SHARE)"), "ground shader samples the 13 m tile on Medium and up (G1)")
	_check(shader.contains("t = mix(t, texture(ground_detail, vec3(uv_wide, float(k))), wide_w)"), "ground shader samples the 13 m tile near the eye on Low (G1)")
	_check(shader.contains("if (closeness > 0.0) {"), "ground shader reads no photo past the detail range")
	_check(shader.contains("if (ground_triplanar) {\n\t\t\tuv_top +="), "ground shader warps the 3 m tile on Medium and up (G2)")
	_check(shader.contains("HEIGHT_BLEND * (dk[k] - layer_mean[k]) - h_top"), "ground shader blends layers by height (G4)")
	_check(shader.contains("(1.0 + mix(VAST_SHADE, VAST_FAR, vast_far) * (1.0 - 2.0 * vast))"), "ground shader draws the 300 m patches (G3)")
	# W4 cliffs (W4_CLIFFS_PLAN.md): each part has its switch bit, all on by default, and Low stays at one tap a layer.
	for bit in ["CLIFF_STRETCH", "CLIFF_SEAMS", "CLIFF_LEDGES", "CLIFF_MOSS", "CLIFF_VALUE", "CLIFF_CRACKS"]:
		_check(shader.contains("const int %s = " % bit) and shader.contains("(cliff_parts & %s)" % bit), "cliff part %s has a switch" % bit)
	_check(shader.contains("uniform int cliff_parts = 63;") and GroundMaterial.cliff_parts_arg() == 63, "every cliff part is on unless a picture job turns one off")
	var low_path: String = shader.substr(shader.find("if (!ground_triplanar) {"), shader.find("} else {\n\t\t\tvec4 tk[6];") - shader.find("if (!ground_triplanar) {"))
	_check(low_path.count("texture(ground_detail") == 2 and low_path.contains("uv_top = side_x ? uv_x : uv_z;"), "Low reads a steep face from its side with the same taps (C1)")
	_check(shader.contains("float px = fwidth(b);") and shader.contains("BED_M = 2.75") and shader.contains("BED_JIT = 0.45"), "rock beds 1.5 to 4 m, faded by pixel size (C3)")
	_check(shader.find("color *= mix(1.0, ROCK_VALUE, steep_rock);") > 0 and shader.find("color *= mix(1.0, ROCK_VALUE, steep_rock);") < shader.find("snow whitens level ground"), "rock value is set before the snow (C6)")
	var moss_at: int = shader.find("color = mix(color, MOSS_C")
	_check(moss_at > 0 and moss_at < shader.find("Sea bed and shallows"), "moss sits on the rock before the sea bed and snow (C5)")

	print("test_world_looks: %s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	quit(1 if _failures > 0 else 0)
