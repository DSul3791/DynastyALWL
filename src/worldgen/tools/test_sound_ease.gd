extends SceneTree

# The 20 Hz easing of world voices (sound_occlusion.gd; client loops audit item 10) walks only the voices the last scan gave a target, and
# stops writing a voice once it is at its target. Checks: a voice eases to its cutoff and stops there exactly; a voice with no target is not
# touched; a freed voice is skipped.
#   godot --headless --path . --script res://src/worldgen/tools/test_sound_ease.gd

const Occlusion := preload("res://src/client/sound_occlusion.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var occ = Occlusion.new()
	occ._scan_left = 1.0e9   # no scan in this test: the targets are set by hand
	var eased := AudioStreamPlayer3D.new()
	var other := AudioStreamPlayer3D.new()
	var gone := AudioStreamPlayer3D.new()
	eased.attenuation_filter_cutoff_hz = 9000.0
	other.attenuation_filter_cutoff_hz = 5000.0
	occ._targets[eased.get_instance_id()] = 701.37   # not a 32-bit float: the cutoff reads back a little off
	occ._targets[gone.get_instance_id()] = 700.0
	occ._air_targets[eased.get_instance_id()] = -4.0
	occ._eased = [gone, eased]   # the freed voice first: without the check the loop stops with a script error
	gone.free()

	for _k in 200:   # 10 s at 20 Hz
		occ.update(0.05, null, false)

	check(is_equal_approx(eased.attenuation_filter_cutoff_hz, 701.37), "the voice eases to its cutoff and is left there (%.3f)" % eased.attenuation_filter_cutoff_hz)
	check(is_equal_approx(float(eased.get_meta("air_db", 0.0)), -4.0), "its open-air level reaches the target (%.3f)" % float(eased.get_meta("air_db", 0.0)))
	check(other.attenuation_filter_cutoff_hz == 5000.0 and not other.has_meta("air_db"), "a voice the scan gave no target is not touched")
	eased.unit_size = 9.0   # a pooled voice reused with its own new size (water_sounds.gd), same air target
	occ.update(0.05, null, false)
	check(is_equal_approx(eased.unit_size, 9.0 * db_to_linear(-4.0)), "a reused voice's new size takes the open-air level again (%.3f)" % eased.unit_size)
	occ._targets[eased.get_instance_id()] = 3000.0
	occ.update(0.05, null, false)
	var first: float = eased.attenuation_filter_cutoff_hz
	check(first > 702.0 and first < 3000.0, "a new target: it eases again (%.1f)" % first)

	eased.free()
	other.free()
	occ.free()
	print("test_sound_ease: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
