extends SceneTree

# Rain gear is told to the player (QA #196; plan /mnt/project-files/design/RAIN_OUTFIT_PLAN.md, coordinator picks 1 Jan 2027): every worn piece
# that sheds rain (items.json rain_shed) says so in the item tooltip and on the craft card (src/shared/rain_gear_text.gd), says so in its
# description, and has an encyclopedia entry; a piece that sheds none says nothing; the soaked hint names a cloak, with its voice files.
#   godot --headless --path . --script res://src/worldgen/tools/test_rain_gear_text.gd

const RainGearText := preload("res://src/shared/rain_gear_text.gd")
const CLOAK_LINE := "A hide cloak would keep most of the rain off."

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	failures += 0 if ok else 1


func json(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func _init() -> void:
	var items: Dictionary = json("res://data/items/items.json")["items"]
	var ency: Dictionary = json("res://data/items/encyclopedia.json")["items"]
	var shedding: int = 0

	for id in items:
		var entry = items[id]

		if typeof(entry) != TYPE_DICTIONARY or bool(entry.get("retired", false)):
			continue

		var shed: float = float(entry.get("rain_shed", 0.0))

		if shed <= 0.0:
			continue

		shedding += 1
		var pct: int = int(round(shed * 100.0))
		check(str(entry.get("slot", "")) == "body", "%s sheds rain and is a body piece (rain_shed counts the body slot only)" % id)
		check(RainGearText.shed_percent(entry) == pct, "%s craft card shows %d %% (%d)" % [id, pct, RainGearText.shed_percent(entry)])
		check(RainGearText.shed_line(entry) == " Sheds %d%% of the rain." % pct, "%s tooltip says it sheds %d%% of the rain: %s" % [id, pct, RainGearText.shed_line(entry)])
		check("rain" in str(entry.get("description", "")), "%s description names the rain: %s" % [id, entry.get("description", "")])
		check(ency.has(id), "%s has an encyclopedia entry" % id)

	check(shedding >= 6, "the 5 cloaks and the coat shed rain (%d pieces)" % shedding)
	check(RainGearText.shed_line(items["leather_jerkin"]) == "" and RainGearText.shed_percent(items["leather_jerkin"]) == 0, "a leather jerkin sheds no rain and says nothing")
	check(RainGearText.shed_line({"rain_shed": 1.5}) == " Sheds 100% of the rain.", "a share over 1 is shown as 100%")

	var lines: Array = json("res://data/items/inner_voice.json").get("hint_wet", [])
	check(CLOAK_LINE in lines, "the soaked hint names a cloak")
	check(items.has("hide_cloak") and float(items["hide_cloak"].get("rain_shed", 0.0)) >= 0.5, "the Hide cloak the hint names sheds most of the rain")
	var line_id: String = CLOAK_LINE.md5_text().substr(0, 8)   # server_items.gd voice_line_id
	var sets: Dictionary = json("res://data/items/inner_voice_sets.json")["families"]

	for family in sets:
		for temperament in sets[family]:
			for n in (sets[family][temperament] as Array).size():
				var path: String = "res://assets/audio/inner_voice/%s_%s_%d/%s.ogg" % [family, temperament, n, line_id]
				check(FileAccess.file_exists(path), "voice file %s" % path)

	print("rain gear text: %d failures" % failures)
	quit(1 if failures > 0 else 0)
