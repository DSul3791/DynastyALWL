extends SceneTree

# Bear cave finds (docs/TODO.md G5 slice 3; plan /mnt/project-files/fun-stuff/G5_SLICE3_PLAN.md): a bear cave whose den is joined to its
# mouth lists one find at the den spot (laid by the server as old remains) and shows a human skull near the mouth; a wolf or fox cave lists
# none. HeirloomRules: the tier follows the distance from the start area; a find's piece and quality come from its key and are real items.
# Plain data, no world.
#   godot --headless --path . --script res://src/worldgen/tools/test_cave_finds.gd

const TileTerrainData := preload("res://src/worldgen/runtime/tile_terrain_data.gd")
const HeirloomRules := preload("res://src/shared/heirloom_rules.gd")
const NpcCamp := preload("res://src/shared/npc_camp.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


# A spring cave (test_cave_animal_dens.gd's): mouth at x x0 (floor 10), a stream passage east, a dry branch north ending in a den.
func cave(id: String, size: String, x0: float = 0.0) -> Dictionary:
	return {
		"id": id, "cave_kind": "spring_cave", "size": size,
		"nodes": [[x0, 11.0, 0.0, 4.0, 2.0], [x0 + 8.0, 11.4, 0.0, 4.0, 2.0], [x0 + 16.0, 11.8, 0.0, 4.0, 2.0], [x0 + 8.0, 12.0, 10.0, 3.0, 2.0]],
		"segments": [[0, 1, "water"], [1, 2, "water"], [1, 3, "passage"]],
		"chambers": [], "entrances": [0], "dens": [{"node": 3, "where": "branch", "tier": 1}],
	}


# The first id from a prefix whose hashes give an animal den (or not) and keep goblins out (test_cave_animal_dens.gd's rule).
func id_with(prefix: String, want_animal: bool) -> String:
	for n in 400:
		var id: String = "%s%d" % [prefix, n]
		var animal: bool = absi(hash(id + "/animal_den")) % 100 < TileTerrainData.ANIMAL_DEN_PERCENT
		var goblin: bool = absi(hash(id)) % 100 < TileTerrainData.GOBLIN_DEN_PERCENT

		if animal == want_animal and not goblin:
			return id

	return ""


func skulls(data) -> Array:
	var out: Array = []

	for n in range(0, data.cave_bones.size(), 5):
		if int(data.cave_bones[n + 3]) == 1:
			out.append(Vector3(data.cave_bones[n], data.cave_bones[n + 1], data.cave_bones[n + 2]))

	return out


func _init() -> void:
	var yes: String = id_with("den_", true)
	var no: String = id_with("none_", false)
	var floor_cave: Dictionary = cave(no, "small", 500.0)   # a tile's first spring cave with a dry branch holds goblins (goblin_den_nodes)

	# A bear cave: one find at the den spot, a human skull near the mouth.
	var data = TileTerrainData.new()
	data._load_caves([floor_cave, cave(yes, "large")])
	check(data.cave_finds.size() == 1, "a bear cave lists one find (%d)" % data.cave_finds.size())

	if data.cave_finds.size() == 1:
		check(data.cave_finds[0].is_equal_approx(Vector3(8.0, 11.0, 10.0)), "the find lies at the den spot's floor (%s)" % str(data.cave_finds[0]))

	var bear_skulls: Array = skulls(data)
	check(bear_skulls.size() == 1 and Vector2(bear_skulls[0].x, bear_skulls[0].z).length() < 9.0, "one human skull near the mouth (%s)" % str(bear_skulls))

	# A wolf or fox cave: no find, no skull.
	for size in ["medium", "small"]:
		var other = TileTerrainData.new()
		other._load_caves([floor_cave, cave(yes, size)])
		check(other.cave_finds.is_empty() and skulls(other).is_empty(), "a %s cave (wolf or fox) has no find and no skull" % size)

	# A bear cave whose den is not joined to its mouth: no find.
	var cut: Dictionary = cave(yes, "large")
	cut["segments"] = [[0, 1, "water"], [1, 2, "water"]]
	var lone = TileTerrainData.new()
	lone._load_caves([floor_cave, cut])
	check(lone.cave_finds.is_empty(), "a den not joined to its mouth: no find")

	# HeirloomRules: tier by distance from the start area; the same key gives the same piece; every piece is a real item; quality 60 to 100.
	var start: Vector2 = NpcCamp.tree_spot()
	check(start.is_finite(), "the start camp has a spot (camp.json tree or fire)")
	check(HeirloomRules.tier_at(start.x + 1000.0, start.y) == 0 and HeirloomRules.tier_at(start.x + 4000.0, start.y) == 1 and HeirloomRules.tier_at(start.x, start.y + 9000.0) == 2, "copper near the start, bronze half way, iron far out")
	check(str(HeirloomRules.pick("k1", 1)) == str(HeirloomRules.pick("k1", 1)), "the same find gives the same piece")
	var table = ItemTableScript.load_default()
	var bad: Array = []
	var quals: Vector2i = Vector2i(1000, -1000)

	for tier in 3:
		for n in 100:
			var heir: Array = HeirloomRules.pick("find_%d" % n, tier)

			if table.number_of(str(heir[0])) <= 0 or not HeirloomRules.KINDS[tier].has(str(heir[0])):
				bad.append(heir[0])

			quals = Vector2i(mini(quals.x, int(heir[1])), maxi(quals.y, int(heir[1])))

	for tier in 3:
		for item in HeirloomRules.KINDS[tier]:
			if table.number_of(str(item)) <= 0 or int(table.entry(str(item)).get("durability", 0)) <= 0:
				bad.append(item)

	check(bad.is_empty(), "every heirloom piece is a real item that wears (%s)" % str(bad))
	check(quals.x >= 60 and quals.y <= 100 and quals.y >= 90, "quality from 60 to 100 %% (%d to %d)" % [quals.x, quals.y])

	print("test_cave_finds: %s" % ("PASS" if failures == 0 else "%d FAILED" % failures))
	quit(0 if failures == 0 else 1)
