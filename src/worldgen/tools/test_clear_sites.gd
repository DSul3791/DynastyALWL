extends SceneTree

# The hammer's "Remove blueprints" (Dave 18 Dec 2026: "is there anyway to remove standing blueprints all at once", "I cant reach the second floor"):
# - the aimed blueprint and every blueprint of the player's own joined to it come down, from up to the plan reach away;
# - a built piece among them and a lone blueprint farther off stay (another player cannot set a blueprint this close: R-BUILD-CLAN-OWN);
# - farther than the plan reach, nothing comes down.
#   godot --headless --path . --script res://src/worldgen/tools/test_clear_sites.gd

const HeldTool := preload("res://src/worldgen/tools/held_tool.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Rules := preload("res://src/shared/placement_rules.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const PipeRules := preload("res://src/shared/pipe_rules.gd")

var failures: int = 0
var items
var said: Array = []
var blueprints: Dictionary


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func place(peer: int, bp: String, at: Vector3) -> int:
	said.clear()
	var next: int = items._next_id
	items.report_position(peer, Vector3(at.x, 10.0, at.z + 2.0))
	items.action(peer, Net.ACT_PLACE_BLUEPRINT, int(blueprints[bp]["number"]), 0, 0, at)
	return next if items._items.has(next) and items._items[next].has("struct") and items._items[next]["struct"].has("site") else -1


func site(id: int) -> bool:
	return items._items.has(id) and items._items[id].has("struct") and items._items[id]["struct"].has("site")


func _init() -> void:
	var dir: String = "user://test_clear_sites"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	blueprints = (JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json")) as Dictionary)["blueprints"]
	items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, t): said.append(str(t))
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "clearsites00001")
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("stone_hammer"), 0, 1, Vector3.ZERO)

	var x: float = 400.0
	var z: float = 400.0
	var a: int = place(1, "log_foundation", Vector3(x, 10.0, z))
	var b: int = place(1, "log_foundation", Vector3(x + 4.0, 10.0, z))
	var c: int = place(1, "log_foundation", Vector3(x + 8.0, 10.0, z))
	var built: int = place(1, "log_foundation", Vector3(x, 10.0, z + 4.0))
	var far: int = place(1, "log_foundation", Vector3(x + 30.0, 10.0, z))
	check(a > 0 and b > 0 and c > 0 and built > 0 and far > 0, "five foundation blueprints set down (%s)" % str(said))

	if failures > 0:
		quit(1)
		return

	for need in blueprints["log_foundation"]["cost"]:
		items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of(str(need[0])), 0, int(need[1]), Vector3.ZERO)

	items.report_position(1, Vector3(x, 10.0, z + 6.0))
	HeldTool.hit_site(items, built)
	check(items._items.has(built) and not site(built), "one of them is built")

	items.report_position(1, Vector3(x + 50.0, 10.0, z))
	said.clear()
	items.action(1, Net.ACT_CLEAR_SITES, a, 0, 0, Vector3.ZERO)
	check(site(a) and site(b), "50 m off, past the plan reach, nothing comes down (%s)" % str(said))

	items.report_position(1, Vector3(x - 20.0, 10.0, z + 20.0))
	said.clear()
	items.action(1, Net.ACT_CLEAR_SITES, a, 0, 0, Vector3.ZERO)
	check(not items._items.has(a) and not items._items.has(b) and not items._items.has(c), "about 28 m off, the aimed blueprint and the two joined to it come down (%s)" % str(said))
	check(items._items.has(built) and not site(built), "the built foundation beside them stays")
	check(site(far), "the lone blueprint 22 m on stays")
	check(said.has("Removed 3 blueprints."), "one notice says how many came down")

	# Dave 31 Dec 2026: "I just had two sets of blueprints down and when I tried to delete one it deleted both including the house beside it that
	# was half built". Two plans set down side by side, and a hand-placed blueprint against them: removing a piece of one plan takes that plan only.
	var z2: float = z + 60.0
	items.report_position(1, Vector3(x, 10.0, z2 + 2.0))
	var plan_a: Array = []
	var plan_b: Array = []

	for k in 2:
		var next: int = items._next_id
		items.action(1, Net.ACT_PLACE_BLUEPRINT, int(blueprints["log_foundation"]["number"]), Rules.PLAN_PLACE_FLAG, 0, Vector3(x + 4.0 * k, 10.0, z2))
		plan_a.append(next if site(next) else -1)

	var pipe_next: int = items._next_id   # plan A's pipe run (Net.ACT_PLAN_PIPE, as held_item._plan_step packs it): one of its pieces
	var pose: Dictionary = PipeRules.pose(Vector3(x, 10.5, z2 - 3.0), Vector3(x + 4.0, 10.5, z2 - 3.0))
	items.action(1, Net.ACT_PLAN_PIPE, int(blueprints["copper_pipe_plan"]["number"]), int(round(float(pose["len"]) * 1000.0)) + 100000 * int(round((float(pose["pitch"]) + 90.0) * 100.0)), int(round(float(pose["yaw"]) * 100.0)) % 36000, pose["pos"])
	var pipe: int = pipe_next if site(pipe_next) else -1

	for k in 2:   # plan B straight after: its first piece says so (PLAN_FIRST_FLAG), no pause needed
		var next: int = items._next_id
		items.action(1, Net.ACT_PLACE_BLUEPRINT, int(blueprints["log_foundation"]["number"]), Rules.PLAN_PLACE_FLAG + (Rules.PLAN_FIRST_FLAG if k == 0 else 0), 0, Vector3(x + 8.0 + 4.0 * k, 10.0, z2))
		plan_b.append(next if site(next) else -1)

	var hand: int = place(1, "log_foundation", Vector3(x, 10.0, z2 + 4.0))
	check(not plan_a.has(-1) and not plan_b.has(-1) and hand > 0 and pipe > 0, "two plans of two pieces (one with a pipe run) and a hand blueprint set down side by side (%s)" % str(said))
	check(not plan_a.has(-1) and not plan_b.has(-1) and items._plan_batch_id(items._items[plan_a[0]]) == plan_a[0] and items._plan_batch_id(items._items[plan_a[1]]) == plan_a[0] and items._plan_batch_id(items._items[plan_b[1]]) == plan_b[0] and pipe > 0 and items._plan_batch_id(items._items[pipe]) == plan_a[0], "each plan's pieces, its pipe too, carry their own batch")

	if not plan_a.has(-1) and not plan_b.has(-1) and hand > 0 and pipe > 0:
		said.clear()
		items.action(1, Net.ACT_CLEAR_SITES, plan_a[1], 0, 0, Vector3.ZERO)
		check(not items._items.has(plan_a[0]) and not items._items.has(plan_a[1]) and not items._items.has(pipe), "the aimed plan comes down, its pipe run too (%s)" % str(said))
		check(site(plan_b[0]) and site(plan_b[1]), "the plan beside it stays")
		check(site(hand), "the hand-placed blueprint against it stays")
		check(said.has("Removed 3 blueprints."), "the notice counts the aimed plan only")

	print("test_clear_sites: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
