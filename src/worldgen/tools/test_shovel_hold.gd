extends SceneTree

# Dave 6 Dec 2026: "using a shovel should be able to hold down the mouse button and keep shoveling". Holding the button repeats the stroke at
# the server's own pace for that shovel (server_items DIG_COOLDOWN_MS times the cube root of its pieces), a little after it, never before it.
#   godot --headless --path . --script res://src/worldgen/tools/test_shovel_hold.gd

const HeldItem := preload("res://src/client/held_item.gd")
const ServerItems := preload("res://src/stream/server_items.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print("%s: %s" % ["pass" if ok else "FAIL", what])
	failures += 0 if ok else 1


func _init() -> void:
	check(int(round(HeldItem.DIG_STROKE_S * 1000.0)) == ServerItems.DIG_COOLDOWN_MS, "the hold's stroke is the server's dig pace (%d ms)" % ServerItems.DIG_COOLDOWN_MS)
	check(is_equal_approx(HeldItem.DIG_RING_M, ServerItems.DIG_RADIUS_M) and is_equal_approx(HeldItem.DIG_RING_M, ServerItems.FILL_RADIUS_M), "the dig ring is the server's dig and fill radius (QA #159)")
	var sizes: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/items/digging.json")) as Dictionary).get("shovel_sizes", {})
	check(sizes.size() >= 3, "digging.json has the shovel sizes")

	for size in sizes:
		var pieces: int = int((sizes[size] as Dictionary).get("pieces", 1))
		var server_s: float = float(ServerItems.DIG_COOLDOWN_MS) / 1000.0 * pow(float(pieces), 1.0 / 3.0)
		var hold_s: float = HeldItem.shovel_repeat_s(pieces)
		check(hold_s > server_s and hold_s <= server_s + 0.1, "%s shovel: a stroke every %.2f s held, the server takes one every %.2f s" % [size, hold_s, server_s])

	print("shovel hold: %d failures" % failures)
	quit(1 if failures > 0 else 0)
