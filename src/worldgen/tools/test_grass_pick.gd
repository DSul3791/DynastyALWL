extends SceneTree

# Picked grass goes from view (Dave 1 Jan 2027: "I expect to always be able to pick grass if its there and visible and it should just disappear if
# I pick it"). Thatching grass is a harvest plant: the server keeps it standing, bare until the season changes. The client must not draw it, and
# the pick prompt, Inspect and a sickle swing must skip it. Berry bushes stay drawn (bare).
#   godot --headless --path . --script res://src/worldgen/tools/test_grass_pick.gd

const FloraView := preload("res://src/flora/flora_view.gd")
const GatherRules := preload("res://src/shared/gather_rules.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var drops: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/drops.json"))
	var grasses: Array = (drops.get("swath", {}) as Dictionary).get("grasses", [])
	var rows: Dictionary = {}

	for entry in JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/flora.json")).get("entries", []):
		rows[str(entry["name"])] = entry

	var gone: Dictionary = {}

	for grass in grasses:
		gone[str(grass)] = true

	# Every grass that a pick leaves standing (a harvest row) is hidden once picked.
	var standing: int = 0

	for grass in grasses:
		if GatherRules.harvest_row(drops, str(grass)).is_empty() or not rows.has(str(grass)):
			continue

		standing += 1
		var row: Dictionary = rows[str(grass)]
		check(str(row.get("kind", "")) == "plant", "%s is a plant (kind plant)" % str(grass))
		check(FloraView.hidden_when_picked(FloraView.KIND_PLANT, str(row.get("shape", "")), str(grass), gone), "%s is not drawn once picked" % str(grass))

	check(standing >= 1, "thatching grass (a harvest row) is in the swath grasses (%d)" % standing)
	check(FloraView.hidden_when_picked(FloraView.KIND_PLANT, "mushroom", "morel", gone), "a picked mushroom is still not drawn (#195)")
	check(not FloraView.hidden_when_picked(1, "bush", "raspberry", gone), "a picked berry bush stays drawn, bare")
	check(not FloraView.hidden_when_picked(FloraView.KIND_PLANT, "herb", "wild_thyme", gone), "a picked herb stays drawn (not a grass)")

	# picked_gone: only a picked (stripped) listed grass.
	var view = FloraView.new()
	var thatch_id: int = int(rows["thatch_grass"]["id"])
	var berry_id: int = int(rows["raspberry"]["id"])
	view._species[thatch_id] = {"kind": FloraView.KIND_PLANT, "name": "thatch_grass", "shape": str(rows["thatch_grass"]["shape"])}
	view._species[berry_id] = {"kind": 1, "name": "raspberry", "shape": str(rows["raspberry"]["shape"])}
	view.set_gone_when_picked(grasses)
	var chunk := Vector2i(3, 4)
	var grass_plant: int = (thatch_id << 16) | 7
	var bush_plant: int = (berry_id << 16) | 8
	check(not view.picked_gone(chunk, grass_plant), "thatching grass not yet picked is there to pick")
	view.stripped[chunk] = {grass_plant: true, bush_plant: true}
	check(view.picked_gone(chunk, grass_plant), "thatching grass picked is gone (no prompt, no Inspect line, no swing)")
	check(not view.picked_gone(chunk, bush_plant), "a picked berry bush is not gone")
	view.stripped = {}   # the season changes: the bare set clears
	check(not view.picked_gone(chunk, grass_plant), "the new season brings the grass back, drawn and pickable together")
	view.free()

	print("test_grass_pick: %d failures" % failures)
	quit(1 if failures > 0 else 0)
