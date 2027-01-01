extends SceneTree

# Lit fixtures are drawn (Tyler 31 Oct 2026): the server tells the client "lit" in a fixture's world-item row (and sends it again when it changes), and the client's flame model for
# a wall torch, a chandelier and a fireplace has flame meshes and a light named "Light", which stays off until the nearest-lights pass switches it on.
#   godot --headless --path . --script res://src/worldgen/tools/test_lit_fixture.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const BuildingLook := preload("res://src/client/building_look.gd")
const FlameRules := preload("res://src/shared/flame_rules.gd")
const PieceLook := preload("res://src/client/piece_look.gd")
const Cover := preload("res://src/shared/cover.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var dir: String = "user://test_lit_fixture"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	var sent: Array = []
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, a, _r): sent.append_array(a)
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "litfixture0001")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	var id: int = items.dev_place("fireplace@3,0,0")
	items._sync_world_items()
	var row: Array = sent.filter(func(r): return r[0] == id)[-1]
	check(not bool((row[5] as Dictionary).get("lit", false)), "an unlit fireplace is sent without lit")
	sent.clear()
	items._items[id]["struct"]["lit"] = true
	items._items[id]["struct"]["fuel_left"] = 100.0
	items._sync_world_items()
	check(sent.size() == 1 and bool((sent[0][5] as Dictionary).get("lit", false)), "lighting it sends the row again with lit")
	sent.clear()
	items._items[id]["struct"]["lit"] = false
	items._sync_world_items()
	check(sent.size() == 1 and not bool((sent[0][5] as Dictionary).get("lit", false)), "putting it out sends the row again without lit")

	for kind in ["wall_torch", "chandelier", "fireplace"]:
		var model: Node3D = BuildingLook.lit_fixture(kind)
		var light: Light3D = model.get_node_or_null("Light")
		var flames: int = 0

		for child in model.get_children():
			if child is MeshInstance3D:
				flames += 1

		check(light != null and not light.visible and (kind == "fireplace" or not light.shadow_enabled) and flames >= 1, "%s: %d flame meshes and a warm light that starts off, no shadow" % [kind, flames])

	var torch_light: OmniLight3D = BuildingLook.lit_fixture("wall_torch").get_node("Light")
	check(torch_light.position.z > 0.35 and torch_light.position.y > 2.3, "the torch light is at the flame, a little out from the wall")

	# Short range with a real falloff and a base energy for the gentle flicker (Dave 31 Oct: the fireplace light was one huge even wash).
	var limits: Dictionary = {"wall_torch": 7.0, "chandelier": 6.0}

	for kind in limits:
		var l: OmniLight3D = BuildingLook.lit_fixture(kind).get_node("Light")
		check(l.omni_range <= float(limits[kind]) and l.omni_attenuation >= 2.0 and l.has_meta("base_energy"), "%s light: range %.1f m (max %.0f), falloff %.1f" % [kind, l.omni_range, float(limits[kind]), l.omni_attenuation])

	# QA #217: a standing torch gives the light of the torch in the hand (held_item: items.json torch light_m 12 x FlameRules.TORCH_REACH_MULT, its energy and falloff).
	var stood: OmniLight3D = BuildingLook.lit_fixture("standing_torch").get_node("Light")
	check(is_equal_approx(stood.omni_range, 12.0 * FlameRules.TORCH_REACH_MULT) and is_equal_approx(stood.light_energy, FlameRules.TORCH_LIGHT_ENERGY) and is_equal_approx(stood.omni_attenuation, FlameRules.TORCH_LIGHT_ATTENUATION), "standing torch light = the held torch's: range %.1f m, energy %.1f, falloff %.1f" % [stood.omni_range, stood.light_energy, stood.omni_attenuation])

	# The fireplace shines only out of its opening (Dave 31 Oct: light cannot go through the bricks; 9 Dec: the campfire's light, only forward, no glow
	# back through it): a shadow-casting spot cone facing +z with the medium campfire's reach, strength and falloff, and no other light.
	var place: Node3D = BuildingLook.lit_fixture("fireplace")
	var cone: SpotLight3D = place.get_node("Light")
	var facing: Vector3 = cone.transform.basis * Vector3(0.0, 0.0, -1.0)
	var camp_light: Array = BuildingLook.FIRE_LIGHT[2]
	check(facing.z > 0.99 and cone.shadow_enabled and cone.spot_angle < 90.0 and is_equal_approx(cone.spot_range, float(camp_light[0])) and is_equal_approx(cone.light_energy, float(camp_light[1])), "the fireplace light is the campfire's, a shadowed spot facing the front (z %.2f), %.0f degrees half angle, range %.1f m" % [facing.z, cone.spot_angle, cone.spot_range])
	check(cone.position.z > 0.0 and cone.position.z < 0.6 and cone.has_meta("base_energy") and cone.get_child_count() == 0, "placed at the hearth just inside the opening, with no glow behind")

	for tier in [1, 2, 3]:
		var camp: OmniLight3D = BuildingLook.fire(true, false, tier).get_node("Light")
		var want: Array = BuildingLook.FIRE_LIGHT[tier]   # tiers 1 and 2: 10 m x 2 per step, falloff 1.5 (QA #62); the large fire (3) is 20 m / 1.5 for BUG-002 (4x a torch), changed from "<= 3.5 x 2^(tier-1) and falloff >= 2" on 13 Nov 2026 (ledger)
		check(is_equal_approx(camp.omni_range, float(want[0])) and is_equal_approx(camp.omni_attenuation, float(want[2])) and camp.has_meta("base_energy"), "campfire tier %d light: range %.1f m, falloff %.1f" % [tier, camp.omni_range, camp.omni_attenuation])

		if tier < 3:
			check(camp.omni_range >= 10.0 and float(want[1]) >= 2.0, "campfire tier %d lights at least as much as a held torch (QA #62)" % tier)

	# The fireplace's own chimney clears a 1-storey house with a 45 degree roof (Dave 18 Dec 2026): 4 m walls, an 8 m wide house's ridge at 8 m.
	var hearth: Node3D = PieceLook.fireplace()
	PieceLook.fireplace_chimney(hearth)
	var stack: Node3D = hearth.get_node_or_null("Chimney") as Node3D
	var parts: int = stack.get_child_count() if stack != null else 0

	check(parts >= 2 and PieceLook.FIREPLACE_CHIMNEY_TOP_M >= 8.5, "the fireplace has its own chimney, %.1f m tall (an 8 m wide 45 degree roof peaks at 8 m)" % PieceLook.FIREPLACE_CHIMNEY_TOP_M)
	var view: String = FileAccess.get_file_as_string("res://src/client/inventory_view.gd")
	check(view.contains("PieceLook.fireplace_chimney(model") and view.contains("plume.position = Vector3(0.0, PieceLook.FIREPLACE_CHIMNEY_TOP_M + 0.2") and view.contains("tall.name = \"ForgeTall\"") and view.contains("\t\t\t\t_fireplace_smoke(node, state)"), "the chimney is on every fireplace look, and a lit fireplace smokes from its top")

	# Dynamic chimney (Dave 19 Dec 2026): it grows in whole sections past the highest roof or ceiling over it, never below the 1-storey height.
	check(is_equal_approx(PieceLook.fireplace_chimney_top(-INF), PieceLook.FIREPLACE_CHIMNEY_TOP_M), "with no roof over it the chimney keeps its 1-storey height")
	check(is_equal_approx(PieceLook.fireplace_chimney_top(5.0), PieceLook.FIREPLACE_CHIMNEY_TOP_M), "a 1-storey roof (eave panel middle 5 m up) keeps the 1-storey height")
	var two_storey: float = PieceLook.fireplace_chimney_top(9.0)   # 8 m of wall, the eave panel's middle 1 m above it
	check(two_storey >= 11.0 and two_storey < 12.0, "a 2-storey roof (panel middle 9 m up) takes the chimney to %.1f m, above its high edge" % two_storey)
	var index: Cover.Index = Cover.Index.new()
	index.add_roof(Cover.box_roof(Vector2(0.0, 0.0), 1.0, 1.0, 0.0, Cover.ROOF_FLOOR_Y, 4.0))   # a ceiling 4 m up
	index.add_roof(Cover.box_roof(Vector2(0.0, 0.0), 1.0, 1.0, 0.0, Cover.ROOF_FLOOR_Y, 9.0))   # the roof panel over the second storey
	index.add_roof(Cover.box_roof(Vector2(1.0, 0.0), 1.0, 1.0, 0.0, Cover.ROOF_FLOOR_Y, 1.0))   # a lean-to's low roof beside it
	check(is_equal_approx(index.highest_roof_over(0.2, 0.1, 2.6), 9.0) and is_inf(index.highest_roof_over(5.0, 5.0, 2.6)) and is_inf(index.highest_roof_over(1.8, 0.0, 2.6)), "the cover index gives the highest roof over a spot above the stack's foot")
	var tall: Node3D = PieceLook.fireplace()
	PieceLook.fireplace_chimney(tall, PieceLook.FIREPLACE_CHIMNEY_Z, two_storey)
	PieceLook.fireplace_chimney(tall, PieceLook.FIREPLACE_CHIMNEY_Z, two_storey)   # drawn again: the old stack goes
	var stacks: int = 0

	for child in tall.get_children():
		if str(child.name).begins_with("Chimney") and not child.is_queued_for_deletion():
			stacks += 1

	check(stacks == 1, "a chimney drawn again replaces the old one (%d stacks)" % stacks)
	check(view.contains("_fit_chimney(id)") and view.contains("_queue_chimney_refit()"), "the world fits each fireplace's chimney and fits it again when a roof near it changes")
	tall.free()
	hearth.free()

	print("lit fixture: %d failures" % failures)
	quit(1 if failures > 0 else 0)
