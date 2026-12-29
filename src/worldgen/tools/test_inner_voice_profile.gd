extends SceneTree

# The inner voice's voice set is compiled from the body model and traits (data/items/inner_voice_sets.json, src/shared/inner_voice_profile.gd).
#   godot --headless --path . --script res://src/worldgen/tools/test_inner_voice_profile.gd

const Profile := preload("res://src/shared/inner_voice_profile.gd")
const Store := preload("res://src/client/character/character_store.gd")
const Generator := preload("res://src/client/character/body_generator.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var bold: Dictionary = {"boldness": 0.9, "wisdom": 0.7}
	var shy: Dictionary = {"boldness": 0.1, "wisdom": 0.2}
	check(Profile.set_id("body_1", bold, "a").begins_with("masculine_steady_"), "a bold, wise character on Body 1 gets a steady voice of Body 1's timbre")
	check(Profile.set_id("body_1", shy, "b").begins_with("masculine_nervous_"), "a shy, unsure character gets a nervous voice")
	check(Profile.set_id("body_1", {}, "c").begins_with("masculine_steady_"), "no traits count as middling (steady)")
	check(Profile.set_id("body_1", bold, "same") == Profile.set_id("body_1", bold, "same"), "the same character always gets the same set")

	var seen: Dictionary = {}
	var families: Dictionary = {}

	for n in 200:
		var id: String = Profile.set_id("other", bold, "character %d" % n)
		seen[id] = true
		families[id.split("_")[0]] = true

	check(families.size() == 2, "a body model not in body_families takes either family, by character id")
	check(seen.size() >= 4, "different characters spread over the voices of a family")

	var all: PackedStringArray = Profile.all_set_ids()
	check(all.size() == 8, "eight voice sets are defined")

	for id in seen:
		check(all.has(id), "chosen set %s exists in the data" % id)

	# QA #219 (Dave 27 Dec 2026): the player picks a voice at character creation or under Esc > Settings > Inner voice.
	check(Profile.chosen({"inner_voice": "feminine_nervous_1", "body": "body_1", "id": "x"}) == "feminine_nervous_1", "a picked voice wins over the body")
	check(Profile.chosen({"inner_voice": "", "body": "body_1", "id": "x"}) == Profile.set_id("body_1", {}, "x"), "no pick: the voice compiled from the body")
	check(Profile.chosen({"inner_voice": "gone_set_9", "body": "body_2", "id": "y"}) == Profile.set_id("body_2", {}, "y"), "a pick the data no longer has falls back to the body's voice")
	var labels: Dictionary = {}

	for id in all:
		labels[Profile.label(id)] = true
		check(not Profile.label(id).to_lower().contains("male") and not Profile.label(id).to_lower().contains("fem"), "the voice name %s has no gender word" % Profile.label(id))
		check(ResourceLoader.exists(Profile.sample_path(id)), "the sample line plays in set %s (%s)" % [id, Profile.sample_path(id)])

	check(labels.size() == all.size(), "every voice has its own name in the lists")

	# The pick is kept in the character's own file and survives a rename.
	Store.dir = "user://test_inner_voice_profile"
	var cid: String = Store.add("Voice Test", Generator.encode(Generator.make_genome()), "body_1", "neutral", "masculine_nervous_0")
	check(cid != "" and str(Store.get_character(cid).get("inner_voice", "")) == "masculine_nervous_0", "a new character keeps the voice picked at creation")
	check(Store.set_inner_voice(cid, "feminine_steady_1") and str(Store.get_character(cid)["inner_voice"]) == "feminine_steady_1", "Settings changes the character's voice")
	check(Store.rename(cid, "Voice Test Two") and str(Store.get_character(cid)["inner_voice"]) == "feminine_steady_1", "a rename keeps the voice")
	Store.delete(cid)

	quit(1 if failures > 0 else 0)
