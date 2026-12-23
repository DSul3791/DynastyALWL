extends SceneTree

# Riding tack on a model with no saddle of its own (the donkey; Lane B on #2842: the tack stood above the donkey on a post and the rider's leg
# sank into it): the saddle lies on the model's own back at any size, and the rider sits on the saddle drawn (RideRules.saddle_top).
#   godot --headless --path . --script res://src/worldgen/tools/test_ride_tack.gd

const AnimalViewScript := preload("res://src/client/animal_view.gd")
const RideRules := preload("res://src/shared/ride_rules.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _initialize() -> void:
	var v = AnimalViewScript.new()
	root.add_child.call_deferred(v)
	await process_frame
	var tops: Array = []

	for size in [1.0, 1.3]:
		var node: Node3D = v._make_species_body(15, 7)   # a donkey
		v.add_child(node)
		node.scale *= size
		await process_frame
		var to_node: Transform3D = node.global_transform.affine_inverse()
		var box: AABB = AABB()
		var any: bool = false

		for mi in node.find_children("*", "MeshInstance3D", true, false):
			if (mi as MeshInstance3D).mesh != null:
				var b: AABB = to_node * (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
				box = b if not any else box.merge(b)
				any = true

		var back: Vector2 = v._back_top(node, to_node, box)
		check(is_finite(back.x) and back.x > box.position.y + box.size.y * 0.3 and back.x <= box.end.y, "x%.1f: its back is found on the body (%.2f of %.2f..%.2f)" % [size, back.x, box.position.y, box.end.y])
		check(v._add_tack(node, "donkey") and node.has_node("RideTack"), "x%.1f: the tack is made" % size)
		var seat_top: float = float(RideRules.saddle_top.get("donkey", 0.0))
		var up: float = node.global_transform.basis.get_scale().y
		check(absf(seat_top - (back.x + v.TACK_SEAT_H) * up) < 0.001, "x%.1f: the saddle's top is on its back (%.2f m)" % [size, seat_top])
		var lowest: float = INF

		for mi in node.get_node("RideTack").get_children():
			var b: AABB = (mi as MeshInstance3D).transform * (mi as MeshInstance3D).get_aabb()

			if absf(b.get_center().x) < 0.01:   # the pieces on the middle line (blanket, seat, pommel, cantle)
				lowest = minf(lowest, b.position.y)

		check(lowest >= back.x - 0.001 and lowest <= back.x + 0.02, "x%.1f: the blanket lies on the back, not above it (%.3f over %.3f)" % [size, lowest, back.x])
		check(is_equal_approx(RideRules.lift("donkey"), seat_top - RideRules.CHAIR_SEAT_M), "x%.1f: the rider sits on that saddle" % size)
		tops.append(seat_top)
		node.queue_free()

	check(tops.size() == 2 and absf(float(tops[1]) / float(tops[0]) - 1.3) < 0.01, "a bigger donkey: the saddle rides higher with it (%s)" % str(tops))
	RideRules.saddle_top.clear()
	check(is_equal_approx(RideRules.lift("donkey"), float(RideRules.BACK_M["donkey"]) - RideRules.CHAIR_SEAT_M), "no tack drawn yet: the rule's back height")
	print("test_ride_tack: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
