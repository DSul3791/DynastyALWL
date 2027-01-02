extends SceneTree

# The inspection + (Dave 26 Nov 2026, src/client/inspect_reticle.gd): a white + at the middle of the screen only while inspection mode is on,
# never at the same time as the bow or spear cross, and not while a menu has the mouse; the client builds it on its HUD layer and the held
# item says when its cross is up.
#   godot --headless --path . --script res://src/worldgen/tools/test_inspect_reticle.gd

const InspectReticle := preload("res://src/client/inspect_reticle.gd")
const Horizon := preload("res://src/client/horizon_indicator.gd")
const Bindings := preload("res://src/client/key_bindings.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	check(InspectReticle.shown(true, false, true), "inspection on: the + shows")
	check(not InspectReticle.shown(false, false, true), "inspection off: no +")
	check(not InspectReticle.shown(true, true, true), "the bow or spear cross up: no + (never both)")
	check(not InspectReticle.shown(true, false, false), "a menu has the mouse or the photo camera is on: no +")
	var plus = InspectReticle.new()
	check(not plus.visible, "the + starts hidden")
	check(plus.mouse_filter == Control.MOUSE_FILTER_IGNORE, "the + never takes a click")
	var white: Color = InspectReticle.WHITE
	check(white.r > 0.9 and white.g > 0.9 and white.b > 0.9, "the + is white (%s, Dave 2 Dec 2026)" % str(white))
	check(InspectReticle.ARM_PX <= 10.0 and InspectReticle.WIDTH_PX <= 3.0, "the + is small (arms %d px, %d px wide)" % [int(InspectReticle.ARM_PX), int(InspectReticle.WIDTH_PX)])
	plus.free()
	var client: String = FileAccess.get_file_as_string("res://scenes/terrain_client/terrain_client.gd")
	# The / key's reticle (Dave 13 Dec 2026, R-HUD-RETICLE-KEY): / turns the + on outside inspection, ? (Shift+/) is inspection; default on (1 Jan 2027), saved.
	var cfg: String = "user://test_reticle_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(cfg))
	check(InspectReticle.saved_on(cfg), "the reticle starts on (no settings file; QA #240/#242, 1 Jan 2027)")
	var other_only: ConfigFile = ConfigFile.new()
	other_only.set_value("feel", "intensity", 1.0)
	other_only.save(cfg)
	check(InspectReticle.saved_on(cfg), "the reticle starts on (a settings file with no reticle choice)")
	InspectReticle.save_on(false, cfg)
	check(not InspectReticle.saved_on(cfg) and _cfg_value(cfg, "feel", "intensity") == 1.0, "a saved off stays off, and the other settings stay")
	InspectReticle.save_on(true, cfg)
	check(InspectReticle.saved_on(cfg), "the reticle choice is kept")
	InspectReticle.save_on(false, cfg)
	check(not InspectReticle.saved_on(cfg), "the reticle turns off and stays off")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(cfg))
	var keys: String = "user://test_reticle_keys.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(keys))
	Bindings.use_path(keys)   # the defaults, never the player's own file
	var plain := InputEventKey.new()
	plain.keycode = KEY_SLASH
	plain.pressed = true
	var question := InputEventKey.new()
	question.keycode = KEY_SLASH
	question.shift_pressed = true
	question.pressed = true
	check(Bindings.matches(plain, "reticle") and not Bindings.matches(plain, "inspect"), "/ is the reticle, not inspection")
	check(Bindings.matches(question, "inspect") and not Bindings.matches(question, "reticle"), "? (Shift+/) is inspection, not the reticle")
	check(Bindings.conflict("reticle", KEY_SLASH, false, false) == "" and Bindings.conflict("inspect", KEY_SLASH, false, true) == "", "/ and Shift+/ clash with no other action")
	check(client.contains('KeyBindings.matches(event, "reticle")') and client.contains("InspectReticleScript.save_on(reticle_on)"), "the client flips and saves the reticle on /")
	check(client.contains("InspectReticleScript.shown(inspecting or reticle_on, held != null and held.aim_cross_shown()"), "the client shows the + by inspection mode or the / key and hides it under the weapon cross")
	check(client.contains("layer.add_child(_inspect_plus)"), "the client puts the + on its HUD layer")
	var held: String = FileAccess.get_file_as_string("res://src/client/held_item.gd")
	check(held.contains("func aim_cross_shown() -> bool:"), "the held item says when its cross is up")
	# The look-angle ruler (Dave 6 Dec 2026, R-HUD-ANGLE-INSPECT): only with Inspect mode on, in water, underground or flying.
	check(not Horizon.shown(false, true, false, false) and not Horizon.shown(false, false, true, false) and not Horizon.shown(false, false, false, true), "Inspect off: no angle ruler in water, in a cave or flying")
	check(Horizon.shown(true, true, false, false) and Horizon.shown(true, false, true, false) and Horizon.shown(true, false, false, true), "Inspect on: the ruler in water, in a cave and flying")
	check(not Horizon.shown(true, false, false, false), "Inspect on out in the open: no ruler")
	check(client.contains("func() -> bool: return inspecting, func() -> bool: return flying)"), "the client gives the ruler Inspect mode and flight")
	print("Test done: %d failures" % failures)
	quit(1 if failures > 0 else 0)


func _cfg_value(path: String, section: String, key: String) -> Variant:
	var file: ConfigFile = ConfigFile.new()
	file.load(path)
	return file.get_value(section, key, null)
