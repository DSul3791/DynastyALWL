extends SceneTree

# Headless check (Sonny, 30 Oct 2026): the local character store (src/client/character/character_store.gd), the active-character genome of my_character.gd and the
# character select page's list, selection, rename and delete. Uses user://characters_test, never the real characters.
#   godot --headless --path . --script res://tools/check_character_store.gd
# Exit code 1 on any failure.

const Store := preload("res://src/client/character/character_store.gd")
const MyCharacter := preload("res://src/client/character/my_character.gd")
const Generator := preload("res://src/client/character/body_generator.gd")
const Select := preload("res://scenes/character_select/character_select.tscn")
const TEST_DIR := "user://characters_test"

var _fails: int = 0
var _checked: int = 0


func _initialize() -> void:
	_run()


func _run() -> void:
	Store.dir = TEST_DIR
	_wipe()
	_check_store()
	_check_old_files()
	await _check_page()
	_wipe()
	print("checked %d cases, %d failures" % [_checked, _fails])
	quit(1 if _fails > 0 else 0)


func _ok(ok: bool, what: String) -> void:
	_checked += 1

	if not ok:
		_fails += 1
		print("FAIL  " + what)


func _wipe() -> void:
	if DirAccess.dir_exists_absolute(TEST_DIR):
		for file in DirAccess.get_files_at(TEST_DIR):
			DirAccess.remove_absolute(TEST_DIR + "/" + file)


func _code(preset: String) -> String:
	return Generator.encode(Generator.make_genome(preset))


func _check_store() -> void:
	_ok(Store.list().is_empty() and Store.count() == 0 and Store.active().is_empty(), "an empty store has no characters and no active one")
	_ok(Store.add("", _code("average")) == "" and Store.add(" Hob", _code("average")) == "" and Store.add("X".repeat(25), _code("average")) == "", "empty, padded and too long names are refused")
	_ok(Store.add("Hob", "not a code") == "", "a broken body code is refused")
	_ok(Store.count() == 0, "refused characters are not saved")
	var a: String = Store.add("Hob Fennel", _code("average"))
	var b: String = Store.add("Wren", _code("lean"))
	var c: String = Store.add("Brock", _code("broad"))
	_ok(a != "" and b != "" and c != "" and a != b and b != c, "three characters save with different ids")
	var names: Array = []

	for one in Store.list():
		names.append(one["name"])

	_ok(names == ["Hob Fennel", "Wren", "Brock"], "the list is oldest first (%s)" % str(names))
	_ok(Store.get_character(b)["code"] == _code("lean") and not Store.get_character(b)["genome"].is_empty(), "a character keeps its share code and decodes")
	_ok(Store.active()["name"] == "Brock", "with no choice made the newest character is active")
	_ok(Store.set_active(a) and Store.active_id() == a and Store.active()["name"] == "Hob Fennel", "set_active picks one")
	_ok(not Store.set_active("nope"), "an unknown id cannot be made active")
	var genome: Dictionary = MyCharacter.genome()
	_ok(not genome.is_empty() and Generator.encode(genome) == _code("average"), "my_character.genome() is the active character's genome")
	Store.set_active(c)
	_ok(Generator.encode(MyCharacter.genome()) == _code("broad"), "and follows a change of active character")
	_ok(Store.rename(b, "Wren Ash") and Store.get_character(b)["name"] == "Wren Ash" and Store.get_character(b)["code"] == _code("lean"), "rename changes the name and keeps the body")
	_ok(not Store.rename(b, "") and not Store.rename("nope", "Zed") and Store.get_character(b)["name"] == "Wren Ash", "a bad rename changes nothing")
	var junk := FileAccess.open(TEST_DIR + "/junk.json", FileAccess.WRITE)
	junk.store_string("{not a character")
	junk.close()
	var broken := FileAccess.open(TEST_DIR + "/5.json", FileAccess.WRITE)
	broken.store_string("{\"name\": \"Ghost\", \"genome_code\": \"bad\", \"base\": {}}")
	broken.close()
	_ok(Store.count() == 3, "files that are not characters are skipped")
	_ok(Store.delete(c) and Store.count() == 2 and Store.get_character(c).is_empty(), "delete removes the character")
	_ok(Store.active_id() == "" and Store.active()["name"] == "Wren Ash", "deleting the active character falls back to the newest")
	_ok(not Store.delete(c), "deleting twice says no")
	_ok(Store.delete(a) and Store.delete(b) and Store.active().is_empty(), "deleting the rest empties the store")
	_check_identity()
	Store.add("Name with 24 characters ok", _code("average"))
	_ok(Store.count() == 0, "a 26 character name is refused")
	_ok(Store.add("Name with 24 characters.", _code("average")) != "", "a 24 character name is accepted")
	_wipe()


func _check_identity() -> void:
	_wipe()
	var w: String = Store.add("Wren", _code("lean"), "body_1", "feminine")
	var p: String = Store.add("Quill", _code("average"))
	var one: Dictionary = Store.get_character(w)
	_ok(one["body"] == "body_1" and one["frame"] == "feminine" and not one.has("gender") and not one.has("pronouns"), "a character keeps its body model and frame and has no gender")
	one = Store.get_character(p)
	_ok(one["body"] == "body_1" and one["frame"] == "neutral", "the first body model and the even frame by default")
	_ok(Store.add("Zed", _code("average"), "robot") == "" and Store.add("Zed", _code("average"), "body_1", "round") == "", "an unknown body model or frame is refused")
	_ok(Store.rename(w, "Wren Ash") and Store.get_character(w)["body"] == "body_1" and Store.get_character(w)["frame"] == "feminine", "rename keeps the body model and frame")
	# The hair style rides in the share code, so a saved character keeps it.
	var styled: Dictionary = Generator.make_genome("average")
	styled["hair_style"] = 7
	var sid: String = Store.add("Braida", Generator.encode(styled))
	_ok(int(Store.get_character(sid)["genome"]["hair_style"]) == 7, "a saved character keeps its hair style")
	# A version 2 file with a gender and pronouns still loads and wears a body.
	var two := FileAccess.open(TEST_DIR + "/2.json", FileAccess.WRITE)
	two.store_string(JSON.stringify({"version": 2, "gender": "man", "pronouns": "he_him", "frame": "masculine", "name": "Old Brock", "genome_code": _code("broad"), "ancestry": "", "background": "", "fear": 1, "method": "points", "roll_seed": 0, "rerolls": 0, "base": {"luck": 0, "fitness": 0, "strength": 0, "dexterity": 0, "memory": 0, "wisdom": 0, "courage": 0}}))
	two.close()
	one = Store.get_character("2")
	_ok(not one.is_empty() and one["body"] == "body_1" and one["frame"] == "masculine" and not one.has("gender"), "a version 2 file loads on the first body model without its gender")
	# A version 1 file (before frames and body models).
	var legacy := FileAccess.open(TEST_DIR + "/1.json", FileAccess.WRITE)
	legacy.store_string(JSON.stringify({"name": "Old Hob", "genome_code": _code("average"), "ancestry": "", "background": "", "fear": 1, "method": "points", "roll_seed": 0, "rerolls": 0, "base": {"luck": 0, "fitness": 0, "strength": 0, "dexterity": 0, "memory": 0, "wisdom": 0, "courage": 0}}))
	legacy.close()
	one = Store.get_character("1")
	_ok(not one.is_empty() and one["body"] == "body_1" and one["frame"] == "neutral", "a version 1 file loads with the plain defaults")
	_wipe()


# Characters saved by older games load (Dave 1 Dec 2026: "if we change code that effects the characters then we need to have code in the new game that upgrades the old
# characters", R-CHAR-UPGRADE-OLD): a file as build 10587 saved it (record version 3, share code version 5 with a hair style), a version 1 file (no frame, no body model,
# a version 1 code) and a version 2 one (a gender instead of a body model). A damaged file is listed as unreadable, not skipped silently.
const SAVED_10587 := "{\"version\":3,\"body\":\"body_2\",\"frame\":\"neutral\",\"name\":\"Build 10587\",\"ancestry\":\"\",\"genome_code\":\"BZnMpoCAgICAgICygIC/gMzfgIAz0Z56QCkXXHNMTD0uUjYfAAptZWRpdW1fYm9i8A==\",\"background\":\"\",\"fear\":1,\"method\":\"points\",\"roll_seed\":0,\"rerolls\":0,\"base\":{\"luck\":0,\"fitness\":0,\"strength\":0,\"dexterity\":0,\"memory\":0,\"wisdom\":0,\"courage\":0}}"
const SAVED_V1 := "{\"version\":1,\"name\":\"Version one\",\"ancestry\":\"\",\"genome_code\":\"AZnMpoCAgICAgICygIC/gMzfgNGeekApF1xzTEw9LlI2H+s=\",\"background\":\"\",\"fear\":1,\"method\":\"points\",\"roll_seed\":0,\"rerolls\":0,\"base\":{\"luck\":0,\"fitness\":0,\"strength\":0,\"dexterity\":0,\"memory\":0,\"wisdom\":0,\"courage\":0}}"
const SAVED_V2 := "{\"version\":2,\"gender\":\"male\",\"pronouns\":\"he\",\"frame\":\"masculine\",\"name\":\"Version two\",\"ancestry\":\"\",\"genome_code\":\"ApnMpoCAgICAgICygIC/gMzfgIDRnnpAKRdcc0xMPS5SNh8s\",\"background\":\"\",\"fear\":1,\"method\":\"points\",\"roll_seed\":0,\"rerolls\":0,\"base\":{\"luck\":0,\"fitness\":0,\"strength\":0,\"dexterity\":0,\"memory\":0,\"wisdom\":0,\"courage\":0}}"


func _put(id: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(TEST_DIR)
	var f: FileAccess = FileAccess.open("%s/%s.json" % [TEST_DIR, id], FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _check_old_files() -> void:
	_wipe()
	_put("1", SAVED_10587)
	_put("2", SAVED_V1)
	_put("3", SAVED_V2)
	var now: Dictionary = Store.get_character("1")
	_ok(not now.is_empty() and now["name"] == "Build 10587" and now["body"] == "body_2", "a character saved by build 10587 loads with its body model")
	_ok(not now.is_empty() and str(now["genome"].get("hair_model", "")) == "medium_bob" and absf(float(now["genome"]["ears"]) - 0.75) < 0.01, "and keeps its hair style and sliders")
	var one: Dictionary = Store.get_character("2")
	_ok(not one.is_empty() and one["body"] == Store.BodyModels.DEFAULT and one["frame"] == "neutral" and str(one["genome"]["hair_model"]) == "", "a version 1 file loads with the first body, the even frame and no hair")
	var two: Dictionary = Store.get_character("3")
	_ok(not two.is_empty() and two["body"] == Store.BodyModels.DEFAULT and absf(float(two["genome"]["bust"])) < 0.01, "a version 2 file loads, its soft bump as the bust")
	_ok(Store.list().size() == 3 and Store.unreadable().is_empty(), "all three are listed")
	_put("4", "{\"version\":3,\"name\":\"Broken\",\"genome_code\":\"not a code\",\"base\":{}}")
	_ok(Store.list().size() == 3 and Store.unreadable() == ["4"], "a damaged file is reported as unreadable")
	_wipe()


func _check_page() -> void:
	var a: String = Store.add("Hob", _code("average"))
	var b: String = Store.add("Wren", _code("lean"))
	Store.set_active(b)
	var page: Control = Select.instantiate()
	page.auto_creator = false
	root.add_child(page)
	await process_frame
	_ok(page._rows.get_child_count() == 2, "the page lists two characters")
	_ok(page._rows.get_child(1).find_child("AboutLabel", true, false) == null, "the page shows no body name or frame under the name (R-CHAR-CREATOR-PAGES)")
	_ok(page.selected_id == b and not page._play.disabled, "the active character starts selected and Play is ready")
	_ok(not page._status.text.contains("Could not read"), "no unreadable line when every file reads")
	_put("9", "{}")
	page.refresh()
	_ok(page._status.text.contains("Could not read 1 saved character."), "a file that cannot be read is said plainly on the page (%s)" % page._status.text)
	DirAccess.remove_absolute(TEST_DIR + "/9.json")
	page.refresh()
	(page._rows.get_child(0) as Button).button_pressed = true
	(page._rows.get_child(0) as Button).pressed.emit()
	_ok(page.selected_id == a, "picking a row selects that character")
	page._rename_edit.text = "Hob Long"
	page._rename_selected()
	await process_frame
	_ok(Store.get_character(a)["name"] == "Hob Long" and page._rows.get_child_count() == 2, "rename from the page works and the list is rebuilt")
	_ok(page.selected_id == a, "the selection survives a rename")
	page._delete_selected()
	await process_frame
	_ok(Store.count() == 1 and page._rows.get_child_count() == 1 and page.selected_id == b, "delete from the page removes it and selects the one left")
	page._delete_selected()
	await process_frame
	_ok(Store.count() == 0 and page._play.disabled and page.selected_id == "", "with none left Play is disabled")
	page.queue_free()
	_wipe()
