extends SceneTree
# Headless check of firelight in fog, rain and snow (docs/design/firelight_weather_design.md, Jamie #645 never-see checks).

const FireWeather := preload("res://src/client/fire_weather.gd")
const BuildingLook := preload("res://src/client/building_look.gd")

var failures: int = 0


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok   ", what)
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	_check(is_equal_approx(FireWeather.reach(0.0, 0.0, 0.0), 1.0), "clear air, or rain: the reach is unchanged")
	_check(is_equal_approx(FireWeather.reach(1.0, 0.0, 0.0), 0.5), "dense fog halves the reach (never-see 1)")
	_check(absf(FireWeather.reach(0.6, 0.0, 0.0) - 0.7) < 0.001 and absf(FireWeather.reach(0.3, 0.0, 0.0) - 0.85) < 0.001, "thick fog -30 %, fog -15 %")
	_check(absf(FireWeather.reach(0.0, 1.0, 0.0) - 0.8) < 0.001, "heavy falling snow -20 %")
	_check(absf(FireWeather.reach(0.0, 0.0, 1.0) - 1.6) < 0.001, "fresh lying snow: 1.6 times the reach (never-see 4)")
	_check(FireWeather.reach(0.0, 0.0, 5.0) <= FireWeather.REACH_MAX and FireWeather.reach(5.0, 5.0, 0.0) >= FireWeather.REACH_MIN, "the reach stays within 0.4 to 1.8 (never-see 5)")
	_check(FireWeather.heavy_snow(0.3) == 0.0 and is_equal_approx(FireWeather.heavy_snow(1.0), 1.0), "light snow is not heavy")

	var thick: float = FireWeather.halo_strength(0.6, 0.0)
	_check(FireWeather.halo_alpha(thick, 0.0) > 0.3, "a halo through thick fog at night (never-see 2): alpha %.2f" % FireWeather.halo_alpha(thick, 0.0))
	_check(FireWeather.halo_alpha(FireWeather.halo_strength(0.0, 0.0), 0.0) == 0.0, "no halo in clear air")
	_check(FireWeather.halo_alpha(thick, 1.0) < 0.1, "faint by day")
	_check(absf(FireWeather.halo_diameter(0.2) - 1.5) < 0.001 and absf(FireWeather.halo_diameter(1.0) - 5.0) < 0.001, "the halo is 1.5 m in a light fog, 5 m in a dense one")
	_check(FireWeather.halo_strength(0.0, 1.0) > 0.5, "heavy snow lights a glowing sphere too")

	# Register and update: the base range is kept and scaled.
	var torch: OmniLight3D = OmniLight3D.new()
	torch.omni_range = 9.0
	root.add_child(torch)
	FireWeather.register(torch)
	_check(torch.has_meta("base_range") and torch.get_node_or_null("Halo") != null, "the torch keeps its base range and gets a halo")
	FireWeather.update(self, 1.0, 0.0, 0.0, 0.0)
	_check(absf(torch.omni_range - 4.5) < 0.01, "dense fog: a 9 m torch reaches 4.5 m (%.2f)" % torch.omni_range)
	FireWeather.update(self, 0.0, 0.0, 0.0, 0.0)
	_check(absf(torch.omni_range - 9.0) < 0.01, "clear again: back to 9 m, never drifting")
	torch.queue_free()

	# The volumetric fog halo (Dave 24 Nov 2026: an orange haze round a lit torch on a clear night "makes it actually hard to see"): a fire lights
	# the volumetric fog only in real fog at the eye; a torch or lantern in the hand never does.
	var fire: OmniLight3D = OmniLight3D.new()
	var held: OmniLight3D = OmniLight3D.new()
	root.add_child(fire)
	root.add_child(held)
	FireWeather.register(fire, 1.5)
	FireWeather.register(held, 1.0, true)
	_check(is_zero_approx(fire.light_volumetric_fog_energy) and is_zero_approx(held.light_volumetric_fog_energy), "made: no light in the volumetric fog yet")
	for veil in [0.0, 0.05, 0.1]:
		FireWeather.update(self, veil, 0.0, 0.0, 0.0)
		_check(is_zero_approx(fire.light_volumetric_fog_energy) and is_zero_approx(held.light_volumetric_fog_energy), "a clear night or a trace of valley fog (%.2f at the eye): no haze round a fire or the torch in hand" % veil)
	FireWeather.update(self, 0.25, 0.0, 0.0, 0.0)
	_check(is_equal_approx(fire.light_volumetric_fog_energy, FireWeather.FIRE_FOG_SHARE * 0.5), "a light fog: half the share (%.2f)" % fire.light_volumetric_fog_energy)
	FireWeather.update(self, 0.6, 0.0, 0.0, 0.0)
	_check(is_equal_approx(fire.light_volumetric_fog_energy, FireWeather.FIRE_FOG_SHARE) and is_zero_approx(held.light_volumetric_fog_energy), "thick fog: a fire has its soft halo in the fog (%.2f), the torch in hand still none" % fire.light_volumetric_fog_energy)
	FireWeather.update(self, 0.0, 0.0, 0.0, 0.0)
	_check(is_zero_approx(fire.light_volumetric_fog_energy), "the fog gone: the halo goes with it")
	# A fixture fire (a brazier, a fireplace) follows the same fog share.
	var sconce: OmniLight3D = OmniLight3D.new()
	root.add_child(sconce)
	FireWeather.fog_light(sconce)
	var fire_halo: MeshInstance3D = fire.get_node("Halo")
	FireWeather.update(self, 0.2, 0.0, 0.0, 0.0)
	var light_fog: Array = [sconce.light_volumetric_fog_energy, (fire_halo.material_override as StandardMaterial3D).albedo_color.a]
	FireWeather.update(self, 0.0, 0.0, 0.0, 0.0)
	_check(is_zero_approx(sconce.light_volumetric_fog_energy) and float(light_fog[0]) > 0.0, "a fixture fire: none on a clear night, some in a light fog (%.2f)" % float(light_fog[0]))
	_check(float(light_fog[1]) > 0.0, "a light fog (0.2 at the eye): a fire's halo shows (%.2f)" % float(light_fog[1]))
	# Dave 3 Dec 2026 (R-LOOK-TORCH-NO-HAZE): "the torches give off a weird haze that obscures vision. that shouldnt be." No halo on a torch or
	# lantern in the hand, even on a foggy night, and a placed torch lights no fog.
	FireWeather.update(self, 0.8, 0.0, 0.0, 0.0)
	_check(held.get_node_or_null("Halo") == null and is_zero_approx(held.light_volumetric_fog_energy), "a foggy night (0.8): the torch in hand has no halo and lights no fog")
	# Built and checked in the fog, not read as source text (a Windows clone has CRLF line ends, so a "\n" source match failed on Lane A).
	for kind in ["standing_torch", "wall_torch"]:
		var placed: Node3D = BuildingLook.lit_fixture(kind)
		root.add_child(placed)
		FireWeather.update(self, 0.8, 0.0, 0.0, 0.0)
		var placed_light: OmniLight3D = placed.get_node("Light")
		_check(is_zero_approx(placed_light.light_volumetric_fog_energy), "a foggy night (0.8): a placed %s's light stays out of the fog (%.2f)" % [kind, placed_light.light_volumetric_fog_energy])
		placed.queue_free()
	sconce.queue_free()
	var src: String = FileAccess.get_file_as_string("res://src/client/held_item.gd")
	_check(src.count("FireWeather.register(light, 1.0, true)") == 2, "held_item: the torch and the lantern register as held")
	fire.queue_free()
	held.queue_free()

	print("firelight weather: %s" % ("PASS" if failures == 0 else "%d FAIL" % failures))
	quit(1 if failures > 0 else 0)
