extends SceneTree

# Town names (town founding review S6, 23 Dec 2026; ServerTown.rename, "/townname" in chat): the founder names his town once, an admin any
# time; only inside the circle; 3 to 24 kept letters; no two towns share a name; the staff's talk is made again.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_name.gd

const TownScript := preload("res://src/stream/server_town.gd")
const DIR := "user://test_town_name"

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for f in ["town.json", "town.json.prev", "town.json.tmp"]:
		DirAccess.remove_absolute(DIR.path_join(f))

	var town = TownScript.new()
	town.game_seconds = func(): return 1000.0
	town.setup(DIR)
	var a: Dictionary = {"id": "town_1", "name": "Town 1", "x": 0.0, "z": 0.0, "radius_m": 200.0, "founded_by": "char_1", "staff": [], "log": []}
	var b: Dictionary = {"id": "town_2", "name": "Town 2", "x": 5000.0, "z": 0.0, "radius_m": 200.0, "founded_by": "char_9", "staff": [], "log": []}
	town.towns = [a, b]
	var inside := Vector3(10.0, 0.0, 10.0)
	check(town.rename("char_1", null, "Riverholt", false) == "", "no position: nothing said")
	check(town.rename("char_1", Vector3(1000.0, 0.0, 0.0), "Riverholt", false).begins_with("Stand inside"), "outside every circle: refused")
	check(town.rename("char_2", inside, "Riverholt", false).begins_with("Only the founder") and str(a["name"]) == "Town 1", "not the founder: refused")
	check(town.rename("char_1", inside, "R!", false).begins_with("A town's name needs") and str(a["name"]) == "Town 1", "too short after cleaning: refused")
	check(town.rename("char_1", inside, "Town 2", false).begins_with("There is already") and str(a["name"]) == "Town 1", "a name another town has: refused")
	var said: String = town.rename("char_1", inside, "  River<holt>   on   Sea ", false)
	check(str(a["name"]) == "Riverholt on Sea" and bool(a["named"]) and said.contains("Riverholt on Sea"), "the founder names it; odd characters and spaces go (%s)" % said)
	check(town.rename("char_1", inside, "Lakeside", false).contains("already has its name") and str(a["name"]) == "Riverholt on Sea", "the founder names it once")
	said = town.rename("char_5", inside, "Lakeside", true)
	check(str(a["name"]) == "Lakeside", "an admin may rename it (%s)" % said)
	check(TownScript.clean_town_name("Ölberg-Øst 'Nord'") == "Ölberg-Øst 'Nord'", "accented letters, - and ' kept")
	check(TownScript.clean_town_name("abcdefghijklmnopqrstuvwxyz0123").length() == 24, "at most 24 letters")
	print("test_town_name: %d failures" % failures)
	quit(1 if failures > 0 else 0)
