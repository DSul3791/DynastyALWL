extends SceneTree

# QA #204 (DungeonMaster: "campfire and hearth look alot alike, hard to tell if you miss clicked on a nearby bench. Maybe highlight the
# workbench you've selected?"): the window's Craft plate names the open station or fire, and its name floats over it in the world.
# Plan: /mnt/project-files/design/STATION_OPEN_MARK_PLAN.md.
#   godot --headless --path . --script res://src/worldgen/tools/test_station_mark.gd

const InventoryViewScript := preload("res://src/client/inventory_view.gd")
const InventoryScript := preload("res://src/shared/inventory.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var view = InventoryViewScript.new()
	view.table = ItemTableScript.load_default()
	view.inventory = InventoryScript.new(view.table)
	view._player_position = func() -> Vector3: return Vector3.ZERO
	var kinds: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))["structures"]
	view._world = {}

	for at in [["workbench", 1], ["clay_hearth", 2], ["chest", 3]]:
		view._world[at[1]] = {"node": null, "number": 0, "count": 1, "pos": Vector3(float(at[1]) * 20.0, 0.0, 0.0), "state": int(kinds[at[0]]["state"]), "light": null}

	view._world[4] = {"node": null, "number": 0, "count": 1, "pos": Vector3(80.0, 0.0, 0.0), "state": 1, "light": null}   # a lit campfire
	view._world[5] = {"node": null, "number": 0, "count": 1, "pos": Vector3(100.0, 0.0, 0.0), "state": int(kinds["chest"]["state"]), "light": null, "label": "Tools"}
	var bench_name: String = view.table.name_of(view.table.number_of(str(kinds["workbench"]["item"])))
	check(bench_name != "", "the workbench row names an item")

	view._station_screen = 0
	check(view.station_title() == "CRAFT", "your own inventory: the plate says CRAFT")
	view._station_screen = 1
	check(view.station_title() == bench_name.to_upper(), "a workbench: the plate names it (%s)" % view.station_title())
	view._station_screen = 2
	check(view.open_station_name() == view.table.name_of(view.table.number_of("clay_hearth")), "a clay hearth names itself, not 'fire' (%s)" % view.open_station_name())
	view._station_screen = 4
	check(view.open_station_name() == view.table.name_of(view.table.number_of("campfire_kit")), "a campfire names itself (%s)" % view.open_station_name())
	check(view.open_station_name() != view.table.name_of(view.table.number_of("clay_hearth")), "campfire and clay hearth read differently")
	view._world[6] = {"node": null, "number": 0, "count": 1, "pos": Vector3(120.0, 0.0, 0.0), "state": 1, "light": null, "hearth": true}   # a Fireplace's hearth fire
	view._station_screen = 6
	check(view.open_station_name() == view.table.name_of(view.table.number_of("fireplace")), "a Fireplace's hearth fire names the Fireplace (%s)" % view.open_station_name())
	view._station_screen = 5
	check(view.open_station_name() == "Tools", "a chest's own label wins")
	view._station_screen = 99
	check(view.station_title() == "CRAFT", "a station gone from the world: CRAFT")

	# The name tag over the open station: one tag, over the open one, gone when the window shuts or the station goes.
	var root := Node3D.new()
	view._root = root
	view.open = true
	view._station_screen = 1
	view._mark_open_station()
	var tag: Label3D = root.get_node_or_null("OpenStationTag")
	check(tag != null and tag.visible, "an open workbench shows a name tag")

	if tag != null:
		check(tag.text == bench_name, "the tag names the workbench")
		check(tag.position.distance_to(Vector3(20.0, InventoryViewScript.OPEN_TAG_UP_M, 0.0)) < 0.01, "the tag floats over the workbench")
		view._station_screen = 4
		view._mark_open_station()
		check(root.get_child_count() == 1, "one tag only: it moves to the next open station")
		check(tag.position.x == 80.0 and tag.text == view.open_station_name(), "the tag is over the campfire now")
		view._world.erase(4)
		view._mark_open_station()
		check(not tag.visible, "the station is gone: the tag goes")
		view._station_screen = 1
		view._mark_open_station()
		check(tag.visible, "open again: the tag shows")
		view.open = false
		view._mark_open_station()
		check(not tag.visible, "the window shut: the tag goes")

	root.free()
	print("station mark: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(1 if failures > 0 else 0)
