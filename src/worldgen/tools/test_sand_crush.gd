extends SceneTree

# Sand from gravel and stone (QA #199; plan /mnt/project-files/design/SAND_FROM_STONE_PLAN.md, coordinator picks 1 Jan 2027): a gravel crushed
# by hand with a hammer stone kept, or three stones ground at the Mortar and pestle, make one sand; neither sells for more than it spends, so
# crushing makes no money from nothing; nothing turns sand back into stone or gravel; the encyclopedia says where sand and gravel are dug.
#   godot --headless --path . --script res://src/worldgen/tools/test_sand_crush.gd

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	failures += 0 if ok else 1


func json(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func _init() -> void:
	var items: Dictionary = json("res://data/items/items.json")["items"]
	var gathered: Dictionary = json("res://data/items/gathered.json")["items"]
	var recipes: Dictionary = json("res://data/items/recipes.json")["recipes"]
	var ency: Dictionary = json("res://data/items/encyclopedia.json")["items"]
	var sold := func(id: String, n: float) -> float:   # what selling n brings: value a unit over its lot (test_economy_guard's rule)
		var entry: Dictionary = items.get(id, gathered.get(id, {}))
		return float(entry.get("value", 2)) * n / float(maxi(int(entry.get("sell_lot", 1)), 1))

	var crush: Dictionary = recipes.get("crush_sand", {})
	check(crush.get("needs", []) == [["gravel", 1.0]] and crush.get("gives", []) == ["sand", 1.0], "1 gravel crushes into 1 sand")
	check(crush.get("keeps", []) == [["stone", 1.0]] and not crush.has("station") and bool(crush.get("known", false)), "by hand, with a Stone kept as the hammer stone, known from the start")
	var grind: Dictionary = recipes.get("grind_sand_stone", {})
	check(grind.get("needs", []) == [["stone", 3.0]] and grind.get("gives", []) == ["sand", 1.0], "3 stone grind into 1 sand")
	check(str(grind.get("station", "")) == "mortar_pestle" and bool(grind.get("known", false)), "at the Mortar and pestle, known from the start")

	for rid in ["crush_sand", "grind_sand_stone"]:
		var r: Dictionary = recipes.get(rid, {})

		if r.is_empty():
			continue

		var spent: float = 0.0

		for row in r["needs"]:
			spent += sold.call(str(row[0]), float(row[1]))

		var made: float = sold.call(str(r["gives"][0]), float(r["gives"][1]))
		check(made <= spent + 0.0001, "%s sells for no more than it spends (%.4f for %.4f copper): no money from nothing" % [rid, made, spent])

	var backs: Array = []

	for rid in recipes:
		var row_r = recipes[rid]

		if typeof(row_r) != TYPE_DICTIONARY or bool(row_r.get("retired", false)):
			continue

		if str(row_r["gives"][0]) in ["stone", "gravel"] and (row_r["needs"] as Array).any(func(row): return str(row[0]) == "sand"):
			backs.append(rid)

	check(backs.is_empty(), "no recipe turns sand back into stone or gravel (%s)" % str(backs))

	check(not (ency["sand"]["how_to_get"] as Array).filter(func(h): return "beach" in str(h)).is_empty(), "the encyclopedia says sand is dug on a beach")
	check(not (ency["gravel"]["how_to_get"] as Array).filter(func(h): return "Dig" in str(h)).is_empty(), "the encyclopedia says gravel is dug")
	print("sand crush: %d failures" % failures)
	quit(1 if failures > 0 else 0)
