extends SceneTree

# Nothing the world lays on the ground is under it (Dave 3 Dec 2026, R-WORLD-ON-GROUND: "anything that's supposed to spawn on top of the ground
# does not spawn under the ground that should be a regular check ... Nothing should be hidden from players they should always be able to find
# stuff"). Every row a scatter cell lays (server_items _lay_out_cell: stones, heaps, sticks, leaf piles, bank stones, boulders, ore rocks and
# their loose pieces, rocky ground, and any kind added there later: the check walks every row, not a list of kinds) is checked against the
# ground three times: as laid on untouched ground; after digs and fills made on the spots where pieces lie (settle_loose_near); and laid out
# again from the seed over those saved digs and fills, as after a restart or a player coming back (_seat_cell_on_edits). A loose piece lies on
# the ground (not under it, not left in the air over a pit); a boulder's top shows over it. Cave floor pieces lie under the hill on purpose and
# are not laid here (no cave_scatter). The other spawn paths have their own tests, run with this one: carcasses, drops, thrown things, arrows,
# tree litter, saplings (test_ground_landing), animals (test_animals_dug_ground), nests (test_animal_spawn_wiring).
#   godot --headless --path . --script res://src/worldgen/tools/test_on_the_ground.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")

const CELL_M := 32.0
const CELLS_X := [-3, 3]   # the cells laid: a valley, a cliff face 1.5 m a metre (rocky ground at its foot) and a plateau
const CELLS_Z := [0, 7]
const EDIT_R := 1.2         # each dig or fill sphere
const UNDER_M := 0.1        # a loose piece this far under the ground is buried
const ON_M := 0.15          # ...and one this far over the edited ground at its spot was left in the air over a pit
const TARGETS := 40         # pieces dug under or filled over

var failures: int = 0
var edits: Array = []   # [kind 0 dig / 1 fill, centre, radius], oldest first (ground_ops.gd)


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func gen(x: float, z: float) -> float:
	return 100.0 + clampf(x, 0.0, 60.0) * 1.5 + 2.0 * sin(z / 23.0)


func edits_at(x: float, z: float) -> Array:
	return edits.filter(func(op): return Vector2(op[1].x - x, op[1].z - z).length() < float(op[2]))


func solid_at(p: Vector3, near: Array) -> bool:
	var solid: bool = p.y < gen(p.x, p.z)

	for op in near:
		if p.distance_to(op[1]) <= float(op[2]):
			solid = int(op[0]) == 1

	return solid


# edited_ground.height: the top of the highest solid span.
func top_at(x: float, z: float) -> float:
	var near: Array = edits_at(x, z)
	var base: float = gen(x, z)

	if near.is_empty():
		return base

	var y: float = base + EDIT_R * 2.0 + 0.5

	while y > base - EDIT_R * 2.0 - 0.5:
		if solid_at(Vector3(x, y, z), near):
			return y + 0.01

		y -= 0.02

	return NAN


# terrain_generator.floor_below over this ground: down through the air to the first solid.
func floor_at(from: Vector3) -> float:
	var near: Array = edits_at(from.x, from.z)

	if near.is_empty():
		return minf(gen(from.x, from.z), from.y + 0.05)

	var y: float = from.y + 0.05

	for step in 600:
		if solid_at(Vector3(from.x, y, from.z), near):
			return y + 0.01

		y -= 0.02

	return NAN


func make(dir: String):
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, _t): pass
	items.setup(ItemTableScript.load_default(), dir)
	items.ground_height = gen
	items.ground_now = top_at
	items.floor_below = floor_at
	items.edits_near = func(point: Vector3, radius: float) -> Array: return edits.filter(func(op): return op[1].distance_to(point) <= radius + float(op[2]))
	return items


func lay(items) -> void:
	var cfg: Dictionary = items._drops.get("ground_scatter", {})

	for cx in range(CELLS_X[0], CELLS_X[1] + 1):
		for cz in range(CELLS_Z[0], CELLS_Z[1] + 1):
			items._lay_out_cell(Vector2i(cx, cz), CELL_M, cfg)


func kind_of(items, it: Dictionary) -> String:
	return "boulder" if it.has("boulder") else items.table.id_of(int(it["number"]))


# Every row against the ground as it is now: [buried count, worst text]. A loose piece lies on it; a boulder's drawn top shows over it.
func buried(items) -> Array:
	var bad: int = 0
	var worst: String = ""

	for id in items._items:
		var it: Dictionary = items._items[id]
		var p: Vector3 = it["pos"]
		var ground: float = top_at(p.x, p.z)
		var off: float = p.y - ground

		if it.has("boulder"):
			off += items._rock_share_of(it["boulder"], float(it["boulder"]["radius"])) * float(it["boulder"]["radius"])

		if is_nan(ground) or off < -UNDER_M:
			bad += 1
			worst = "%s at (%.1f, %.1f, %.1f), ground %.2f" % [kind_of(items, it), p.x, p.y, p.z, ground]

	return [bad, worst]


# The targeted loose pieces lie on the ground as dug or filled (keys -> [pos]); boulders under a fill show over it.
func targets_on(items, keys: Dictionary) -> Array:
	var found: int = 0
	var off: int = 0
	var worst: String = ""

	for id in items._items:
		var it: Dictionary = items._items[id]

		if not it.has("scatter") or not keys.has(int(it["scatter"])):
			continue

		found += 1
		var p: Vector3 = it["pos"]
		var ground: float = top_at(p.x, p.z)
		var gap: float = (p.y + items._rock_share_of(it["boulder"], float(it["boulder"]["radius"])) * float(it["boulder"]["radius"]) - ground) if it.has("boulder") else absf(p.y - ground)
		var wrong: bool = (gap < 0.0) if it.has("boulder") else (gap > ON_M)

		if is_nan(ground) or wrong:
			off += 1
			worst = "%s at (%.1f, %.2f, %.1f), ground %.2f" % [kind_of(items, it), p.x, p.y, p.z, ground]

	return [found, off, worst]


func _init() -> void:
	# 1. Laid on untouched ground.
	var items = make("user://test_on_the_ground")
	lay(items)
	var kinds: Dictionary = {}

	for id in items._items:
		var k: String = kind_of(items, items._items[id])
		kinds[k] = int(kinds.get(k, 0)) + 1

	print("on_the_ground: laid %s" % str(kinds))
	check(kinds.has("stone") and kinds.has("stick") and kinds.has("boulder"), "stones, sticks and boulders are laid (%d rows in %d kinds)" % [items._items.size(), kinds.size()])
	var first: Array = buried(items)
	check(int(first[0]) == 0, "on untouched ground nothing is laid under it (%d buried; %s)" % [int(first[0]), first[1]])

	# 2. Digs and fills made where pieces lie, each settled as the server does after it (settle_loose_near), loose pieces and boulders taking turns.
	var keys: Dictionary = {}
	var taken: Array = []
	var fills: int = 0
	var digs: int = 0

	for id in items._items.keys():
		if keys.size() >= TARGETS:
			break

		var it: Dictionary = items._items[id]
		var p: Vector3 = it["pos"]

		var rise: float = absf(gen(p.x + 1.0, p.z) - gen(p.x - 1.0, p.z)) * 0.5

		if rise > 0.2:
			continue   # on gentle ground: a sphere on the cliff face would leave an overhang over its downhill side (a fill on a face is not this test)

		if not it.has("scatter") or (it.has("boulder") and float(it["boulder"]["radius"]) > EDIT_R) or taken.any(func(q): return Vector2(q.x - p.x, q.z - p.z).length() < 6.0):
			continue

		var fill: bool = keys.size() % 2 == 0 or it.has("boulder")   # a boulder dug under already came down (settle_loose_near)
		var ground: float = gen(p.x, p.z)
		var centre: Vector3 = Vector3(p.x, ground - 0.3, p.z) if fill else Vector3(p.x, ground + 0.2, p.z)
		edits.append([1 if fill else 0, centre, EDIT_R])
		items.settle_loose_near(centre, EDIT_R, fill)
		keys[int(it["scatter"])] = true
		taken.append(p)
		fills += 1 if fill else 0
		digs += 0 if fill else 1

	check(fills >= 5 and digs >= 5, "pieces were filled over (%d) and dug under (%d)" % [fills, digs])
	var live: Array = targets_on(items, keys)
	check(int(live[0]) == keys.size() and int(live[1]) == 0, "right after a dig or fill every piece on that spot lies on the ground as it is now (%d of %d off; %s)" % [int(live[1]), int(live[0]), live[2]])
	var after: Array = buried(items)
	check(int(after[0]) == 0, "after the digs and fills nothing is under the ground (%d buried; %s)" % [int(after[0]), after[1]])

	# 3. Laid out again from the seed over the saved digs and fills (a restart, or a player coming back to the cells).
	var again = make("user://test_on_the_ground_again")
	lay(again)
	var relaid: Array = targets_on(again, keys)
	check(int(relaid[0]) == keys.size() and int(relaid[1]) == 0, "laid out again over the saved digs and fills, every piece there lies on the ground as it is now (%d of %d off; %s)" % [int(relaid[1]), int(relaid[0]), relaid[2]])
	var restart: Array = buried(again)
	check(int(restart[0]) == 0, "laid out again, nothing is under the ground (%d buried; %s)" % [int(restart[0]), restart[1]])

	# Source guards: every scatter cell goes through the seat, and the scatter's own rows follow a dig or fill.
	var src: String = FileAccess.get_file_as_string("res://src/stream/server_items.gd")
	check(src.contains("_seat_cell_on_edits(cell, cell_m, _cell_first_id)"), "_lay_out_cell seats its rows on the saved digs and fills")
	check(src.contains("elif _loose_scatter(it):"), "settle_loose_near moves the world's loose pieces too")

	print("test_on_the_ground: %s" % ("PASS" if failures == 0 else "%d FAIL" % failures))
	quit(1 if failures > 0 else 0)
