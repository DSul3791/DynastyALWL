extends SceneTree

# Item looks (src/client/basic_look.gd) are built in GDScript part by part. Lag check (3 Nov 2026): every look is timed once; a look is built once per
# run and shared, so taking a tool or food in hand again costs nothing. Prints the five slowest looks.
# The model looks' files are read first, as the client does at the join (BasicLook.warm_models, 20 Nov 2026: the handsaws' first builds took 56 ms
# and 248 ms on Dave's PC and 9 to 11 ms on later runs, most likely the .glb read inside the build; not measured apart). That read is timed and
# printed on its own (no bar). It runs in the serial lane.
#   godot --headless --path . --script res://src/worldgen/tools/test_look_build_cost.gd

const BasicLook := preload("res://src/client/basic_look.gd")
const ModelFiles := preload("res://src/client/model_files.gd")
const FIRST_BAR_MS := 40.0     # one look's first build
const AGAIN_BAR_MS := 0.2      # any later ask for it

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var t_read: int = Time.get_ticks_usec()
	BasicLook.warm_models()   # loads looks.json too
	print("model look files read ahead in %.1f ms (%d files)" % [float(Time.get_ticks_usec() - t_read) / 1000.0, BasicLook._models_here.size()])
	var model_files: Dictionary = {}

	for id in BasicLook._table.keys() + BasicLook.ART_OVERRIDES.keys():
		var path: String = str(BasicLook.base_entry(str(id)).get("model", ""))

		if path != "" and ResourceLoader.exists(path) and not ModelFiles.is_item_model(str(id)):   # looks.json's own model looks; tool, weapon and dropped things' models load by need (Dave 12 Dec 2026)
			model_files[path] = true

	check(BasicLook._models_here.size() == model_files.size(), "every model look's file is read ahead (%d of %d)" % [BasicLook._models_here.size(), model_files.size()])
	var ids: Array = BasicLook._table.keys() + BasicLook.ART_OVERRIDES.keys()
	var times: Array = []
	var worst_again: float = 0.0

	for id in ids:
		if BasicLook._built.has(id) or ModelFiles.is_item_model(str(id)) or not ModelFiles.held_look(str(id)).is_empty():   # a model's first draw reads its file (by need): timed in play (the prewarm and slow lines), not here
			continue

		var t0: int = Time.get_ticks_usec()
		var first: Mesh = BasicLook.mesh_for(str(id))
		var first_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
		t0 = Time.get_ticks_usec()
		var again: Mesh = BasicLook.mesh_for(str(id))
		var again_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
		worst_again = maxf(worst_again, again_ms)
		times.append([first_ms, str(id)])

		if first != null and again != first:
			check(false, "%s: the second ask returns the same mesh" % id)

	times.sort_custom(func(a, b): return a[0] > b[0])
	print("look build: %d looks; slowest: %s" % [times.size(), ", ".join(times.slice(0, 5).map(func(t): return "%s %.1f ms" % [t[1], t[0]]))])
	check(times.is_empty() or float(times[0][0]) < FIRST_BAR_MS, "no look takes over %.0f ms to build (%s)" % [FIRST_BAR_MS, "none" if times.is_empty() else "%s %.1f ms" % [times[0][1], times[0][0]]])
	check(worst_again < AGAIN_BAR_MS, "asking again is free (worst %.3f ms)" % worst_again)
	print("test_look_build_cost: %d failures" % failures)
	quit(1 if failures > 0 else 0)
