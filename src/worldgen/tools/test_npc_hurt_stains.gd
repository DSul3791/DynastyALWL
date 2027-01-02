extends SceneTree

# A hurt NPC's blood stains (npc_view.gd _hurt_look). The stains hang on the rig, but the look for them was on the body node, so it never
# found them: a hurt NPC got four new blotches every frame and kept them shown once healed. Checks: one stains node after many hurt frames,
# hidden once healed.
#   godot --headless --path . --script res://src/worldgen/tools/test_npc_hurt_stains.gd

const NpcView := preload("res://src/client/npc_view.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var view = NpcView.new()
	var node := Node3D.new()
	var rig := Node3D.new()
	rig.name = "Rig"
	node.add_child(rig)

	for _k in 30:
		view._hurt_look(node, rig, true, "walk", 0.016)

	var stains: Array = rig.get_children()   # only stains go on this bare rig (a second one would get a made-up name, so count them all)
	check(stains.size() == 1, "30 hurt frames: one stains node on the rig (%d)" % stains.size())

	for _k in 30:
		view._hurt_look(node, rig, false, "idle", 0.016)

	check(stains.size() == 1 and not (stains[0] as Node3D).visible, "healed: the stains are hidden")
	node.free()
	view.free()
	print("test_npc_hurt_stains: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
