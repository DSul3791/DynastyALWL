extends SceneTree

# Log piles (Dave 4 Dec 2026, R-RES-LOG-PILES: "the same way when we drop stones they join in a pile it would be nice if logs did the same thing";
# "they should line up with wherever the first log is"). server_items._join_aimed_log, src/shared/log_pile.gd, drops.json log_pile.
# Dave 12 Dec 2026: a log a player sets down with the reticle on a log or pile of its kind joins it, nothing else counts: the record counts them
# and leaves the log physics; the pile lies along the first log, which never moves; on a slope and a log still rolling join too; aimed at
# nothing, another kind, a felled tree's logs and a far target do not join; past
# 15 (5 tiers) the run grows on one end, a column of 5 from the ground up, without end (Dave 10 Dec 2026); taking gives one at a time, the last
# laid first, from anywhere along the run, and the last is a loose log again.
#   godot --headless --path . --script res://src/worldgen/tools/test_log_piles.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const LogPile := preload("res://src/shared/log_pile.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const View := preload("res://src/client/inventory_view.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func make(dir: String, ground: Callable):
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_carry = func(_p, _id): pass
	items.send_notice = func(_p, _text): pass
	items.ground_height = ground
	items.game_seconds = func(): return 5000.0
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "logpiles01")
	items.report_position(1, Vector3(0.0, 10.0, 2.0))
	return items


# A log a player drops from the pack at `at`, the reticle on record `aim` (0: on nothing), as the client's drop key does. Returns the record it is in.
func set_down(w, item: String, at: Vector3, aim: int = 0) -> int:
	var before: Dictionary = {}

	for id in w._items:
		before[id] = int(w._items[id]["count"])

	var inv = w.inventory_of(1)
	var n: int = w.table.number_of(item)
	inv.add(n, 1)
	w.action(1, Net.ACT_DROP, inv.numbers.find(n), aim, 1, at)

	for id in w._items:
		if not before.has(id) or int(w._items[id]["count"]) != int(before[id]):
			return int(id)

	return 0


# The first log, as it lies once physics has settled it: out of the space (asleep, nothing awake near), turned `turn`.
func first_log(w, item: String, at: Vector3, turn: float) -> int:
	var id: int = w._next_id
	w.drop_in_world(w.table.number_of(item), 1, at, 0, 0.0, turn)

	if w._logs.has(id):
		w._logs.remove(id)

	return id


func _initialize() -> void:
	# --- 1. The layout: the first log stays in its slot; rows fill from the middle out; a row above nests in the one below ---
	var r: float = 0.25
	var slots: Array = []

	var many_n: int = 40

	for i in range(many_n):
		slots.append(LogPile.slot(i, r))

	check((slots[0] as Vector3).is_equal_approx(Vector3(0.0, r, 0.0)), "the first log lies where it lay (slot 0 is its own spot)")
	check(is_equal_approx((slots[1] as Vector3).z, 2.0 * r) and is_equal_approx((slots[2] as Vector3).z, 4.0 * r), "the next ones lie beside it, all to one side")
	var on_ground: bool = true

	for i in range(LogPile.ROW):
		on_ground = on_ground and is_equal_approx((slots[i] as Vector3).y, r)

	check(on_ground and (slots[LogPile.ROW] as Vector3).y > r * 2.5 and is_equal_approx(absf((slots[LogPile.ROW] as Vector3).z), r), "a full bottom row of %d, then the next row nests in its grooves" % LogPile.ROW)
	var apart: bool = true

	for i in range(many_n):
		for j in range(i + 1, many_n):
			apart = apart and (slots[i] as Vector3).distance_to(slots[j]) >= 2.0 * r - 0.001

	check(apart, "no two of the %d logs overlap" % many_n)
	check(is_equal_approx(LogPile.height(1, r), 2.0 * r) and LogPile.height(LogPile.PYRAMID, r) > LogPile.height(LogPile.ROW, r), "the pile grows taller as rows go on")
	# Dave 10 Dec 2026: past 5 tiers each log goes on the end, a column from the ground up to 5 high, then the next column.
	var col: Vector3 = slots[LogPile.PYRAMID]
	check(is_equal_approx(col.y, r) and col.z > (slots[LogPile.ROW - 1] as Vector3).z, "log 16 starts a new column on the ground at the end of the run")
	check(is_equal_approx((slots[LogPile.PYRAMID + 4] as Vector3).y, (slots[LogPile.PYRAMID - 1] as Vector3).y) and is_equal_approx(LogPile.height(many_n, r), LogPile.height(LogPile.PYRAMID, r)), "the column climbs to the same 5 tiers and the run never grows taller")
	check(LogPile.span(many_n, r).y > LogPile.span(LogPile.PYRAMID, r).y + 6.0 * r, "it grows longer instead")
	var far_end: Vector3 = LogPile.nearest(Vector3.ZERO, 0.0, many_n, r, Vector3(0.0, 0.0, 50.0))
	check(far_end.z > LogPile.span(many_n, r).y - 2.0 * r, "E is measured to the nearest point along the run, out to its far end (%.2f)" % far_end.z)

	# The client's reticle test (inventory_view._aimed_log): a line from the camera meets a log's box, or misses it.
	check(is_equal_approx(View._ray_box(Vector3(0.0, 0.5, -5.0), Vector3(0.0, 0.0, 1.0), Vector3(-1.5, 0.0, -0.45), Vector3(1.5, 0.7, 0.45)), 4.55), "the reticle line meets a log 4.55 m ahead")
	check(View._ray_box(Vector3(3.0, 0.5, -5.0), Vector3(0.0, 0.0, 1.0), Vector3(-1.5, 0.0, -0.45), Vector3(1.5, 0.7, 0.45)) < 0.0, "a line past the log's end misses it")

	# --- 2. A log set down by a log of its kind lying still on level ground joins it ---
	var flat = make("user://test_log_piles_flat", func(_x, _z): return 10.0)
	var turn: float = 0.7
	var first: int = first_log(flat, "log_oak", Vector3(0.0, 10.0, 0.0), turn)
	var into: int = set_down(flat, "log_oak", Vector3(1.0, 10.0, 1.0), first)
	check(into == first and int(flat._items[first]["count"]) == 2, "a second oak log set down with the reticle on the first joins it (count %d)" % int(flat._items.get(first, {}).get("count", 0)))
	check(not flat._logs.has(first) and not flat._free_log(flat._items[first]) and flat._is_log_pile(flat._items[first]), "the pile is out of the log physics and does not roll")
	check(is_equal_approx(float(flat._items[first]["rot_y"]), turn) and (flat._items[first]["pos"] as Vector3).is_equal_approx(Vector3(0.0, 10.0, 0.0)), "it lies along the first log, where the first log lay")
	check(not flat._wake_log(first), "a push or a strike does not wake a pile")

	var beside: int = set_down(flat, "log_oak", Vector3(0.5, 10.0, 0.5))
	check(beside != first and int(flat._items[first]["count"]) == 2, "aimed at nothing, an oak log set down beside the pile lies loose")
	var birch: int = set_down(flat, "log_birch", Vector3(-1.0, 10.0, 0.0), first)
	check(birch != first and int(flat._items[first]["count"]) == 2, "a birch log aimed at an oak pile does not join it")
	var far_log: int = first_log(flat, "log_oak", Vector3(40.0, 10.0, 0.0), 0.0)
	var far_drop: int = set_down(flat, "log_oak", Vector3(0.0, 10.0, 3.0), far_log)
	check(far_drop != far_log and int(flat._items[far_log]["count"]) == 1, "a log 40 m off, past the reticle's reach, takes nothing")

	for n in range(30):
		set_down(flat, "log_oak", Vector3(0.5, 10.0, -0.5), first)

	check(int(flat._items[first]["count"]) == 32, "the pile keeps taking logs past 15 (%d)" % int(flat._items[first]["count"]))

	var felled: int = flat._next_id
	flat.drop_in_world(flat.table.number_of("log_oak"), 1, Vector3(-20.0, 10.0, 0.0), 0, 0.0, 0.0)
	flat._logs.remove(felled)
	var felled_next: int = flat._next_id
	flat.drop_in_world(flat.table.number_of("log_oak"), 1, Vector3(-20.0, 10.0, 0.6), 0, 0.0, 0.0)
	check(flat._items.has(felled_next) and int(flat._items[felled]["count"]) == 1, "a felled tree's logs (laid with their turn) do not pile")

	var plain: int = flat._next_id
	flat.drop_in_world(flat.table.number_of("log"), 5, Vector3(30.0, 10.0, 0.0))
	check(flat._items.has(plain) and int(flat._items[plain]["count"]) == 5 and flat._is_log_pile(flat._items[plain]) and not flat._logs.has(plain), "five plain Logs dropped at once lie as one pile")

	var many: int = flat._next_id
	flat.drop_in_world(flat.table.number_of("log"), 20, Vector3(60.0, 10.0, 0.0))
	check(flat._items.has(many) and int(flat._items[many]["count"]) == 20 and not flat._items.has(many + 1), "twenty plain Logs at once lie as one pile of 20")
	var worn: int = flat._next_id
	flat.drop_in_world(flat.table.number_of("log_oak"), 1, Vector3(0.0, 10.0, 0.4), 40)
	check(flat._items.has(worn) and int(flat._items[worn]["wear"]) == 40, "a worn log keeps its wear: it does not join a pile")

	# --- 3. Taking: one log at a time, the last a loose log again ---
	flat.report_position(1, Vector3(0.0, 10.0, 1.0))
	flat.action(1, Net.ACT_PICKUP, first, 0, 0, Vector3.ZERO)
	check(int(flat._items[first]["count"]) == 31 and flat.shoulder_count(1) == 1, "E on the pile takes one log onto the shoulder")
	flat._items[first]["count"] = 2
	flat.lay_down_shoulder(1, Vector3.ZERO, first)
	check(int(flat._items[first]["count"]) == 3, "laid down from the shoulder with the reticle on the pile, it goes back on the pile")
	flat._items[first]["count"] = 1
	check(flat._free_log(flat._items[first]), "the last log left is a loose log again")

	# --- 4. Dave 12 Dec 2026: no slope limit, and a log still moving joins too (it stops and becomes the pile's first log) ---
	var hill = make("user://test_log_piles_hill", func(x, _z): return 10.0 + x * 0.4)
	var low: int = first_log(hill, "log_oak", Vector3(0.0, 10.0, 0.0), 0.0)
	var other: int = set_down(hill, "log_oak", Vector3(0.0, 10.0, 1.0), low)
	check(other == low and int(hill._items[low]["count"]) == 2, "on a slope, aimed at the log, it joins it")
	var slope_stack: int = hill._next_id
	hill.drop_in_world(hill.table.number_of("log"), 3, Vector3(10.0, 14.0, 0.0))
	check(hill._items.has(slope_stack) and int(hill._items[slope_stack]["count"]) == 3, "three plain Logs dropped at once on a slope lie as one pile")

	var moving = make("user://test_log_piles_moving", func(_x, _z): return 10.0)
	var rolling: int = moving._next_id
	moving.drop_in_world(moving.table.number_of("log_oak"), 1, Vector3(0.0, 10.0, 0.0), 0, 0.0, 0.0)
	var second: int = set_down(moving, "log_oak", Vector3(0.0, 10.0, 1.0), rolling)
	check(second == rolling and not moving._logs.has(rolling) and int(moving._items[rolling]["count"]) == 2, "a log still moving joins too: the pile leaves the log physics")

	for w in [flat, hill, moving]:
		w._logs.clear()
		w._finish_writer()

	# --- QA #123 idea (9 Dec 2026): a hammer-built Log pile takes in the loose logs near it, any kind, up to its slots ---
	var yard = make("user://test_log_piles_yard", func(_x, _z): return 10.0)
	var pile_id: int = yard.dev_place("log_pile_12@40,40")
	yard.report_position(1, Vector3(43.0, 10.0, 40.0))   # a drop lands within 6 m of the player
	set_down(yard, "log_oak", Vector3(43.0, 10.0, 40.0))
	yard.report_position(1, Vector3(40.0, 10.0, 45.0))   # a drop lands within 6 m of the player
	set_down(yard, "log_spruce", Vector3(40.0, 10.0, 45.0))
	yard.report_position(1, Vector3(70.0, 10.0, 40.0))   # a drop lands within 6 m of the player
	set_down(yard, "log_oak", Vector3(70.0, 10.0, 40.0))   # 30 m off: stays
	var pulled: int = yard._pull_logs_in(yard._items[pile_id], float(yard._structures["log_pile_12"]["pulls_logs_m"])) if pile_id > 0 else -1
	var box = yard._chests.get(int(yard._items[pile_id]["struct"].get("uid", -1))) if pile_id > 0 else null
	check(pulled == 2 and box != null and box.count_of(yard.table.number_of("log_oak")) + box.count_of(yard.table.number_of("log_spruce")) == 2, "a Log pile 12 pulls in the two logs near it, oak and spruce, and leaves the far one (%d)" % pulled)

	# --- A town's pile stays the town's: a player's log or stone added to it never takes it over (Work Bulletin design B0, 22 Dec 2026) ---
	var town = make("user://test_log_piles_town", func(_x, _z): return 10.0)
	var oak: int = town.table.number_of("log_oak")
	var town_logs: int = town.crew_pile_logs(-1, Vector3(0.0, 10.0, 0.0), oak, 3, 0.0, "town_1")
	var onto: int = set_down(town, "log_oak", Vector3(1.0, 10.0, 1.0), town_logs)
	check(onto != town_logs and int(town._items[town_logs]["count"]) == 3 and town.crew_pile_count(town_logs, "town_1") == 3 and str(town._items.get(onto, {}).get("by", "")) != "town_1", "a player's log aimed at the town's log pile lies loose beside it, still the player's; the pile stays the town's (by %s)" % str(town._items.get(town_logs, {}).get("by", "")))
	var own_log: int = first_log(town, "log_oak", Vector3(20.0, 10.0, 0.0), 0.0)
	town.report_position(1, Vector3(20.0, 10.0, 2.0))
	set_down(town, "log_oak", Vector3(21.0, 10.0, 1.0), own_log)
	check(str(town._items[own_log].get("by", "")) == "logpiles01", "a log pile of no town's is still the last player's to add to it")
	var stone: int = town.table.number_of("stone")
	town.report_position(1, Vector3(40.0, 10.0, 2.0))
	var town_stones: int = town.crew_pile_goods(-1, Vector3(40.0, 10.0, 0.0), stone, 10, "town_1")
	var own_stone: int = set_down(town, "stone", Vector3(40.2, 10.0, 0.2))
	check(own_stone != town_stones and int(town._items[town_stones]["count"]) == 10 and town.crew_pile_count(town_stones, "town_1") == 10, "a player's stone dropped by the town's stone pile starts the player's own pile; the town's stays the town's (by %s)" % str(town._items.get(town_stones, {}).get("by", "")))
	town.crew_pile_goods(town_stones, Vector3(40.0, 10.0, 0.0), stone, 1, "town_1")
	check(town.crew_pile_count(town_stones, "town_1") == 11, "the town still adds to its own pile (11)")
	# The drop-off (coordinator 1 Jan 2027: a nearly broken tool sold at the new price): a worn tool is priced by its wear, as a shop prices
	# it (ServerItems._ground_worth), kept whole (_keeps_self): a new one of its kind never merges into it, and a carry keeps its wear.
	var pick: int = town.table.number_of("stone_pickaxe")
	var worn_pick: int = town.crew_pile_goods(-1, Vector3(60.0, 10.0, 0.0), pick, 1, "town_1")
	town._items[worn_pick]["wear"] = 4050   # 90 % of its 4500 uses
	var pad_rows: Array = town.crew_pad_goods(func(_x, _z): return true, Vector3(60.0, 10.0, 0.0), 3.0, "town_1").filter(func(row): return int(row[0]) == worn_pick)
	check(pad_rows.size() == 1 and absf(float(pad_rows[0][3]) - 0.1) < 0.01 and bool(pad_rows[0][4]), "a worn pickaxe on the drop-off is worth a tenth of a new one and is kept whole (%s)" % str(pad_rows))
	var new_pick: int = town.crew_pile_goods(-1, Vector3(60.0, 10.0, 0.0), pick, 1, "town_1")
	check(new_pick != worn_pick and int(town._items[worn_pick]["count"]) == 1 and int(town._items[worn_pick]["wear"]) == 4050, "a new pickaxe laid on its spot starts its own pile: it never takes the worn one's wear")
	var carried: int = town.crew_carry_item(worn_pick, "town_1", Vector3(64.0, 10.0, 0.0))
	check(carried >= 0 and not town._items.has(worn_pick) and int(town._items[carried]["wear"]) == 4050 and str(town._items[carried]["by"]) == "town_1", "the carry moves it whole, its wear kept")
	# Dave 22 Dec 2026: "players may not take stuff from town stores" (they buy from the warehouse keeper, test_trade)
	var stones_held: int = town.inventory_of(1).count_of(stone)
	town.action(1, Net.ACT_PICKUP, town_stones, 0, 0, Vector3.ZERO)
	check(int(town._items[town_stones]["count"]) == 11 and town.inventory_of(1).count_of(stone) == stones_held, "E on the town's stone pile takes nothing")
	town.report_position(1, Vector3(0.0, 10.0, 2.0))
	town.action(1, Net.ACT_PICKUP, town_logs, 0, 0, Vector3.ZERO)
	check(int(town._items[town_logs]["count"]) == 3 and town.shoulder_count(1) == 0, "E on the town's log pile takes no log")
	var ground_took: int = town._ground_take(stone, 99, Vector3(40.0, 10.0, 0.0), 3.0)
	check(not town._is_loose(town._items[town_stones]) and ground_took <= 1 and int(town._items.get(town_stones, {}).get("count", 0)) == 11, "crafting, building and repair stock never take from a town's pile (took %d, the player's own 1 at most)" % ground_took)
	check(not town._may_access(1, {"struct": {"kind": "warehouse_crate", "owner": "town_1"}}) and town._may_access(1, {"struct": {"kind": "warehouse_crate", "owner": "logpiles01"}}), "a town's crate is closed to a player; a player's own crate is not")
	town._logs.clear()
	town._finish_writer()

	# --- Dave 15 Dec 2026: a log pile is solid; the player jumps on it, stands and walks on it (inventory_view._dress_log_pile) ---
	var view: Node = View.new()
	view.table = ItemTableScript.load_default()
	var pile_node: MeshInstance3D = MeshInstance3D.new()
	var shown: Dictionary = {"node": pile_node, "count": 7, "number": view.table.number_of("log_oak"), "girth": 1.0, "pile_yaw": 0.0}
	view._dress_log_pile(shown)
	shown["count"] = 8
	view._dress_log_pile(shown)   # one more log laid: the body is made again, not doubled
	var solid: StaticBody3D = pile_node.get_node_or_null("PileSolid") as StaticBody3D
	var solids: int = 0

	for child in pile_node.get_children():
		solids += 1 if child is StaticBody3D else 0

	var fits: bool = solid != null and solid.get_child_count() == 8

	if fits:
		for i in range(8):
			var cs: CollisionShape3D = solid.get_child(i) as CollisionShape3D
			var cyl: CylinderShape3D = cs.shape as CylinderShape3D if cs != null else null
			fits = fits and cyl != null and is_equal_approx(cyl.radius, r) and cs.position.is_equal_approx(LogPile.slot(i, r)) and (cs.basis * Vector3.UP).is_equal_approx(Vector3(-1.0, 0.0, 0.0))

	check(fits and solids == 1 and solid.collision_layer == 1, "a pile of 8 has one solid body: a log-sized cylinder in each log's slot, along the logs, on the walker's layer")
	pile_node.free()
	view.free()

	print("log piles: %d failures" % failures)
	quit(1 if failures > 0 else 0)
