extends SceneTree

# The inner voice guides (Dave 5 Dec 2026, R-HUD-INNER-VOICE-GUIDE: "it should be the voice telling me what I should do"; "it should have
# started from the beginning"): server_items.gd _guide_check says the next goal in the character's words (inner_voice.json "guide") from the
# start, again when the goal changes, a reminder at most twice, never over another thought; every goal has a line and every line its audio.
#   godot --headless --path . --script res://src/worldgen/tools/test_inner_voice_guide.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const SettingsScript := preload("res://src/client/inner_voice_settings.gd")

var passes: int = 0
var failures: int = 0
var thoughts: Array = []
var now_s: float = 0.0


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func _said_at(items, at: float) -> bool:
	now_s = at
	return items._guide_check(1)


func _initialize() -> void:
	var dir: String = "user://test_inner_voice_guide"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var voice: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/inner_voice.json"))
	var guide: Dictionary = voice.get("guide", {})

	# Every goal has a line, every line its audio in every voice set, and no line names a key (the audio cannot follow a rebound key).
	var ids: Array = []

	for path in ["res://data/items/starter_goals.json", "res://data/items/camp_goals.json"]:
		for goal in (JSON.parse_string(FileAccess.get_file_as_string(path)) as Dictionary).get("goals", []):
			ids.append(str(goal["id"]))

	var missing: Array = []
	var keyed: Array = []
	var unheard: Array = []
	var sets: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/inner_voice_sets.json"))
	var set_ids: Array = []

	for family in sets["families"]:
		for temperament in sets["families"][family]:
			for n in (sets["families"][family][temperament] as Array).size():
				set_ids.append("%s_%s_%d" % [family, temperament, n])

	for id in ids:
		var line: String = str(guide.get(id, ""))

		if line == "":
			missing.append(id)
			continue

		if line.to_lower().contains("press ") or RegEx.create_from_string("\\(([A-Z])\\)").search(line) != null:
			keyed.append(id)

		var line_id: String = line.md5_text().substr(0, 8)

		for set_id in set_ids:
			if not FileAccess.file_exists("res://assets/audio/inner_voice/%s/%s.ogg" % [set_id, line_id]):
				unheard.append("%s/%s" % [set_id, id])

	check(missing.is_empty(), "every goal has a guide line (missing %s)" % str(missing))
	check(guide.size() == ids.size(), "no guide line for a goal that does not exist (%d lines, %d goals)" % [guide.size(), ids.size()])
	check(keyed.is_empty(), "no guide line names a key (%s)" % str(keyed))
	check(set_ids.size() == 8 and unheard.is_empty(), "every guide line is voiced in all %d voice sets (missing %d, first %s)" % [set_ids.size(), unheard.size(), str(unheard.slice(0, 3))])
	check(SettingsScript.new("user://test_inner_voice_guide/iv.cfg").class_of(ItemsScript.GUIDE_KIND) == "hint", "the guide is a hint: the Hints switch silences it")

	# The timing, on a test clock.
	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, _text): pass
	items.send_thought = func(_p, id, text, kind): thoughts.append([id, text, kind])
	items.guide_clock = func(): return now_s
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "guide-key-00001")
	check(not _said_at(items, 0.0), "not placed in the world yet: quiet")
	items.report_position(1, Vector3(10.0, 0.0, 10.0))
	check(not _said_at(items, 1.0) and not _said_at(items, 15.0), "quiet for the first seconds in the world (the welcome card)")
	var first: String = str(items._goal_next(items._goal_state_of(1)).get("id", ""))
	# The first hello (R-HUD-INNER-VOICE-HELLO): its parts in order, HELLO_GAP_S apart, before the first goal.
	var hello: Array = voice.get("hello", [])
	check(hello.size() >= 3, "the hello has its parts (%d)" % hello.size())
	var at: float = 16.5

	for n in hello.size():
		check(_said_at(items, at) and thoughts.back()[1] == hello[n] and thoughts.back()[2] == ItemsScript.HELLO_KIND, "hello part %d at %.1f s" % [n + 1, at])
		check(not _said_at(items, at + ItemsScript.HELLO_GAP_S - 1.0), "never over the part before it (%d)" % (n + 1))
		at += ItemsScript.HELLO_GAP_S

	check(items._goal_state_of(1)["hints_seen"].has(ItemsScript.HELLO_KEY), "the hello is kept with the character: once ever")
	thoughts.clear()
	check(_said_at(items, at) and thoughts.size() == 1, "then the first goal, %d s after the hello" % int(ItemsScript.HELLO_GAP_S))
	check(thoughts.back()[1] == guide[first] and thoughts.back()[2] == ItemsScript.GUIDE_KIND and thoughts.back()[0] == items.voice_line_id(guide[first]), "the first goal, in the character's words, with its audio id (%s)" % str(thoughts.back()))
	check(not _said_at(items, at + 30.0) and not _said_at(items, 500.0), "the same goal is not said again soon")

	items._goal_state_of(1)["goals_done"][first] = true
	var second: String = str(items._goal_next(items._goal_state_of(1)).get("id", ""))
	check(second != first and _said_at(items, 501.0) and thoughts.back()[1] == guide[second], "a goal done: the next one is said at once (%s)" % second)

	items.think(1, "vomit")
	items._goal_state_of(1)["goals_done"][second] = true
	check(not _said_at(items, 520.0), "never within %d s of another thought" % int(ItemsScript.GUIDE_GAP_S))
	check(_said_at(items, 532.0) and thoughts.back()[2] == ItemsScript.GUIDE_KIND, "then the new goal is said")

	var count: int = thoughts.size()
	check(not _said_at(items, 532.0 + ItemsScript.GUIDE_AGAIN_S - 1.0), "no reminder before %d s" % int(ItemsScript.GUIDE_AGAIN_S))
	check(_said_at(items, 532.0 + ItemsScript.GUIDE_AGAIN_S), "a reminder while the goal stays open")
	check(_said_at(items, 532.0 + ItemsScript.GUIDE_AGAIN_S * 2.0), "a second reminder")
	check(not _said_at(items, 532.0 + ItemsScript.GUIDE_AGAIN_S * 3.0) and not _said_at(items, 532.0 + ItemsScript.GUIDE_AGAIN_S * 9.0), "then it lets the player be")
	check(thoughts.size() == count + 2, "two reminders in all (%d)" % (thoughts.size() - count))

	for id in ids:
		items._goal_state_of(1)["goals_done"][id] = true

	check(not _said_at(items, 99999.0), "every goal done: nothing to say")

	# Body-state hints (R-HUD-INNER-VOICE-HINTS): every line voiced, said once as the state is crossed, again only after it clears.
	var body_unheard: Array = []

	for kind in voice:
		if (str(kind).begins_with("hint_") or kind == "burn") and typeof(voice[kind]) == TYPE_ARRAY:
			for line in voice[kind]:
				for set_id in set_ids:
					if not FileAccess.file_exists("res://assets/audio/inner_voice/%s/%s.ogg" % [set_id, str(line).md5_text().substr(0, 8)]):
						body_unheard.append("%s/%s" % [set_id, kind])

	check(body_unheard.is_empty() and voice.has("hint_thirst") and voice.has("burn"), "every body hint is voiced in every set (missing %s)" % str(body_unheard.slice(0, 3)))
	var v: Dictionary = items.vitals_of(1)
	v.merge({"health": 100.0, "fed": 2400.0, "warmth": 100.0, "energy": 100.0, "soak": 0.0, "sick": 0.0}, true)
	v["wet"] = 0.0
	thoughts.clear()
	now_s = 300000.0
	check(items._body_check(1) and thoughts.back()[2] == "hint_thirst", "thirsty: the voice says so (%s)" % str(thoughts))
	now_s += 1000.0
	check(not items._body_check(1), "still thirsty: not said again")
	v["wet"] = 99999.0
	now_s += 1000.0
	items._body_check(1)
	v["wet"] = 0.0
	now_s += 1000.0
	check(items._body_check(1) and thoughts.back()[2] == "hint_thirst", "had a drink, thirsty again: said again")
	v["fed"] = 0.0
	now_s += ItemsScript.BODY_GAP_S - 1.0
	check(not items._body_check(1), "never within %d s of the last body thought" % int(ItemsScript.BODY_GAP_S))
	now_s += 2.0
	check(items._body_check(1) and thoughts.back()[2] == "hint_hunger", "then the next one (hunger)")

	items.peer_left(1)
	check(not items._guide.has(1) and not items._body.has(1) and not items._voice_at.has(1), "forgotten when the player leaves")

	# The same character back: no hello again.
	items.peer_connected_hello(2, "guide-key-00001")
	items.report_position(2, Vector3(10.0, 0.0, 10.0))
	thoughts.clear()
	now_s = 200000.0
	items._guide_check(2)
	now_s = 200000.0 + ItemsScript.GUIDE_FIRST_S + 60.0
	items._guide_check(2)
	var kinds: Array = thoughts.map(func(t: Array) -> String: return str(t[2]))
	check(not kinds.has(ItemsScript.HELLO_KIND), "a returning character hears no hello (%s)" % str(kinds))

	# New features after an update (R-RELEASE-NEW-FEATURES): the voiced opening line, then the build's lines, once per character per build.
	var intro: String = str(voice.get("features_intro", [""])[0])
	var intro_unheard: Array = set_ids.filter(func(set_id: String) -> bool: return not FileAccess.file_exists("res://assets/audio/inner_voice/%s/%s.ogg" % [set_id, intro.md5_text().substr(0, 8)]))
	check(intro.begins_with("Welcome back") and intro_unheard.is_empty(), "the opening line is voiced in every set (missing %s)" % str(intro_unheard))
	var history: String = JSON.stringify({"builds": [{"build": "next", "new_features": ["N"]}, {"build": 13000, "new_features": ["A", "B"]}, {"build": 12900}]})
	check(ItemsScript.features_of(history, 13000) == ["A", "B"] and ItemsScript.features_of(history, 13100) == ["N"], "its own build's lines, else the next build's")
	check(ItemsScript.features_of("nope", 13000).is_empty(), "a broken history: nothing to say")
	# The newest build with lines: "next" between releases; at a release "next" is empty and the new build has them.
	var shipped_text: String = FileAccess.get_file_as_string(ItemsScript.FEATURES_PATH)
	var shipped: Array = ItemsScript.features_of(shipped_text, 1)
	var shipped_rows: Variant = (JSON.parse_string(shipped_text) as Dictionary).get("builds", []) if JSON.parse_string(shipped_text) is Dictionary else []
	for row: Variant in shipped_rows:
		var row_build: String = str((row as Dictionary).get("build")).trim_suffix(".0") if row is Dictionary else ""
		if shipped.is_empty() and row_build.is_valid_int():
			shipped = ItemsScript.features_of(shipped_text, int(row_build))
	check(not shipped.is_empty() and shipped.all(func(t: Variant) -> bool: return t is String and str(t).length() <= 120), "the game's history has short new-feature lines (%d)" % shipped.size())
	thoughts.clear()
	now_s = 300000.0
	check(not items._guide_check(2) or thoughts.back()[2] != ItemsScript.FEATURES_KIND, "an editor or test build (no stamp) says no features")
	items.features_build = 13000
	items.features_lines = ["A", "B"]
	thoughts.clear()
	now_s = 400000.0
	var said: Array = []

	for n in 3:
		check(items._guide_check(2), "feature part %d said" % (n + 1))
		check(not items._guide_check(2) and not _said_at(items, now_s + ItemsScript.HELLO_GAP_S - 1.0), "never over the part before it (%d)" % (n + 1))
		said.append(thoughts.back()[1])
		check(thoughts.back()[2] == ItemsScript.FEATURES_KIND, "kind %s" % ItemsScript.FEATURES_KIND)
		now_s += ItemsScript.HELLO_GAP_S

	check(said == [intro, "A", "B"], "the opening line, then each new feature (%s)" % str(said))
	check(int(items._goal_state_of(2)["hints_seen"].get(ItemsScript.FEATURES_KEY, 0)) == 13000, "kept with the character: once per build")
	var before: int = thoughts.size()
	now_s += 1000.0
	items._guide_check(2)
	check(not thoughts.slice(before).map(func(t: Array) -> String: return str(t[2])).has(ItemsScript.FEATURES_KIND), "then no more features")
	items.peer_left(2)
	items.peer_connected_hello(3, "guide-key-00001")
	items.report_position(3, Vector3(10.0, 0.0, 10.0))
	thoughts.clear()
	now_s = 500000.0
	items._guide_check(3)
	now_s += 100.0
	items._guide_check(3)
	check(not thoughts.map(func(t: Array) -> String: return str(t[2])).has(ItemsScript.FEATURES_KIND), "the same build again: no features")

	# A new character on a newer build hears the hello, not "welcome back".
	items.peer_connected_hello(4, "guide-key-00002")
	items.report_position(4, Vector3(20.0, 0.0, 20.0))
	thoughts.clear()
	now_s = 600000.0
	items._guide_check(4)

	for n in hello.size() + 3:
		now_s += ItemsScript.GUIDE_GAP_S
		items._guide_check(4)

	var new_kinds: Array = thoughts.map(func(t: Array) -> String: return str(t[2]))
	check(new_kinds.has(ItemsScript.HELLO_KIND) and not new_kinds.has(ItemsScript.FEATURES_KIND), "a new character: the hello, no features (%s)" % str(new_kinds))
	check(int(items._goal_state_of(4)["hints_seen"].get(ItemsScript.FEATURES_KEY, 0)) == 13000, "a new character counts as having heard this build")

	# A craft or a build short of something (Dave 18 Dec 2026, R-HUD-INNER-VOICE-MISSING): "I'm missing the <item> for that recipe.", for every
	# ingredient, tool kept and building material, the same text as inner_voice.json "missing" (tools/gen_missing_lines.py) and voiced in every set.
	var short_lines: Dictionary = voice.get("missing", {})
	var short_ids: Dictionary = {}
	var recipes_all: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/items/recipes.json")) as Dictionary)["recipes"]
	var blueprints_all: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json")) as Dictionary)["blueprints"]

	for r in recipes_all.values():
		if not bool(r.get("retired", false)):
			for n in (r.get("needs", []) as Array) + (r.get("keeps", []) as Array):
				short_ids[str(n[0])] = true

	for b in blueprints_all.values():
		if not bool(b.get("retired", false)):
			for n in b.get("cost", []):
				short_ids[str(n[0])] = true

	var short_wrong: Array = []
	var short_unheard: Array = []

	for id in short_ids:
		var number: int = items.table.number_of(str(id))

		if number <= 0:
			continue

		var line: String = items.missing_line(number)

		if str(short_lines.get(id, "")) != line:
			short_wrong.append("%s: %s" % [id, line])

		for set_id in set_ids:
			if not FileAccess.file_exists("res://assets/audio/inner_voice/%s/%s.ogg" % [set_id, line.md5_text().substr(0, 8)]):
				short_unheard.append("%s/%s" % [set_id, id])

	check(short_wrong.is_empty(), "every missing-item line matches inner_voice.json (run tools/gen_missing_lines.py; %d wrong, first %s)" % [short_wrong.size(), str(short_wrong.slice(0, 3))])
	check(short_unheard.is_empty(), "every missing-item line is voiced in every set (missing %d, first %s)" % [short_unheard.size(), str(short_unheard.slice(0, 3))])
	check(items.missing_line(items.table.number_of("knife")) == "I'm missing the knife for that recipe.", "\"Any knife\" reads \"the knife\" (%s)" % items.missing_line(items.table.number_of("knife")))
	thoughts.clear()
	items._think_missing(5, items.table.number_of("twine"))
	items._think_missing(5, items.table.number_of("twine"))
	check(thoughts.size() == 1 and str(thoughts[0][1]) == "I'm missing the twine for that recipe." and str(thoughts[0][2]) == "hint_missing", "short of twine: said once (%s)" % str(thoughts))
	items._think_missing(5, items.table.number_of("stone"))
	check(thoughts.size() == 2, "short of something else: said")
	check(SettingsScript.new("user://test_inner_voice_guide/iv.cfg").class_of("hint_missing") == "hint", "a hint: the Hints switch silences it")

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)
