class_name InnerVoiceProfile
extends RefCounted

# Which voice a character's inner voice speaks with (Dave 2026-10-21): compiled from the character's body model and traits. Since QA #219
# (Dave 27 Dec 2026) the player may pick a set instead, at character creation and under Esc > Settings > Inner voice (chosen() below). DESIGN_IDEAS 6.14: a veteran steadies themselves or jokes, a nervous apprentice thinks differently; heirs do not inherit it.
# The set id is "<family>_<temperament>_<n>":
#   family       masculine or feminine voice timbre, from the body model the character creator stores (body_families in
#                inner_voice_sets.json; a model not listed there takes one of the two by the character id, so it stays the same for that
#                character). The character has no gender (Dave 17 Nov 2026).
#   temperament  steady when the mean of the traits named in inner_voice_sets.json (boldness, wisdom; 0..1) reaches steady_at,
#                nervous below it
#   n            which of the family's voices, from the character id, so two bold characters on the same body do not sound the same
# The audio for a set lives in assets/audio/inner_voice/<set id>/<line id>.ogg (tools/gen_inner_voice.py).
# Pure and deterministic: the same character always gets the same set, on the server and on every client.

const SETS_PATH := "res://data/items/inner_voice_sets.json"
const DEFAULT_SET := "masculine_steady_0"

static var _config: Dictionary = {}


static func _cfg() -> Dictionary:
	if _config.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SETS_PATH))
		_config = parsed if typeof(parsed) == TYPE_DICTIONARY else {"families": {}}

	return _config


static func _hash(character_id: String) -> int:
	return character_id.md5_text().substr(0, 6).hex_to_int()


# traits: trait name -> 0..1 (missing traits count as 0.5). body: the body model id (src/client/character/body_models.gd).
static func set_id(body: String, traits: Dictionary, character_id: String) -> String:
	var cfg: Dictionary = _cfg()
	var families: Dictionary = cfg.get("families", {})

	if families.is_empty():
		return DEFAULT_SET

	var family_map: Dictionary = cfg.get("body_families", {})
	var h: int = _hash(character_id)
	var family: String = str(family_map.get(body, "masculine" if h % 2 == 0 else "feminine"))

	if not families.has(family):
		family = "masculine"

	var names: Array = cfg.get("temperament", {}).get("traits", [])
	var sum: float = 0.0

	for trait_name in names:
		sum += clampf(float(traits.get(trait_name, 0.5)), 0.0, 1.0)

	var level: float = sum / float(names.size()) if not names.is_empty() else 0.5
	var temperament: String = "steady" if level >= float(cfg.get("temperament", {}).get("steady_at", 0.5)) else "nervous"
	var voices: Array = families[family][temperament]
	return "%s_%s_%d" % [family, temperament, (h / 2) % voices.size()]


# Every set id the data defines (the generator and the checks walk these).
static func all_set_ids() -> PackedStringArray:
	var ids: PackedStringArray = PackedStringArray()
	var families: Dictionary = _cfg().get("families", {})

	for family in families:
		for temperament in families[family]:
			for n in range((families[family][temperament] as Array).size()):
				ids.append("%s_%s_%d" % [family, temperament, n])

	return ids


# The voice the player picked (QA #219, Dave 27 Dec 2026: "under inner voice in settings let people pick what they like", and "should be a part
# of character creation"): a character record's "inner_voice" (character_record.gd) is a set id, or "" for the voice compiled from the body.
# The pick wins when the data still defines it; else the compiled voice (body model and character id; the creator keeps no traits yet).
static func chosen(record: Dictionary) -> String:
	var picked: String = str(record.get("inner_voice", ""))

	if picked != "" and all_set_ids().has(picked):
		return picked

	return set_id(str(record.get("body", "")), {}, str(record.get("id", "")))


# A name for a set in the voice lists, with no gender word (the character has no gender, Dave 17 Nov 2026): "Deeper, calm 1" and so on.
static func label(set_id_value: String) -> String:
	var parts: PackedStringArray = set_id_value.split("_")

	if parts.size() != 3:
		return set_id_value

	var pitch: String = "Deeper" if parts[0] == "masculine" else "Lighter"
	var mood: String = "calm" if parts[1] == "steady" else "lively"
	return "%s, %s %d" % [pitch, mood, int(parts[2]) + 1]


# The sound file a voice list plays as a sample: the first hello line ("Hello, and welcome to Dynasty. I'm your inner voice.") in that set.
static func sample_path(set_id_value: String) -> String:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/inner_voice.json"))
	var hello: Array = (parsed as Dictionary).get("hello", []) if parsed is Dictionary else []

	if hello.is_empty():
		return ""

	return "res://assets/audio/inner_voice/%s/%s.ogg" % [set_id_value, str(hello[0]).md5_text().substr(0, 8)]
