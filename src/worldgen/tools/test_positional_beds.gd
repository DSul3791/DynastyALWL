extends SceneTree

# Positional ambience beds keep to their slot's reach (QA #40, 6 Dec 2026: the pond bed, meant to be gone at 40 m, played with a fixed 90 m reach
# and was heard 64 m from a brook). ambience_slots.gd positional_reach reads data/sound/batch2_slots.json "positional".
#   godot --headless --path . --script res://src/worldgen/tools/test_positional_beds.gd

const AmbienceSlots := preload("res://src/client/ambience_slots.gd")
const SoundStage := preload("res://src/client/sound_stage.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _initialize() -> void:
	var slots: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(AmbienceSlots.SLOTS_PATH))
	slots = slots.get("slots", slots)
	var pond: Vector2 = AmbienceSlots.positional_reach(slots["bed_pond"])
	check(is_equal_approx(pond.y, 40.0) and is_equal_approx(pond.x, 7.5), "the pond bed: gone at 40 m, half at 15 m (unit 7.5 m): %s" % str(pond))
	var lava: Vector2 = AmbienceSlots.positional_reach(slots["bed_lava_hiss"])
	check(is_equal_approx(lava.y, 60.0) and is_equal_approx(lava.x, 10.0), "the lava hiss: gone at 60 m, half at 20 m: %s" % str(lava))
	var rumble: Vector2 = AmbienceSlots.positional_reach(slots["bed_volcano_rumble"])
	check(is_equal_approx(rumble.y, 90.0) and is_equal_approx(rumble.x, 10.0), "the volcano rumble: never farther or louder than the old 10 m unit and 90 m reach: %s" % str(rumble))
	check(AmbienceSlots.positional_reach({}) == Vector2(10.0, 90.0), "a slot with no positional row keeps the old 10 m unit and 90 m reach")

	for slot in slots:
		if slots[slot] is Dictionary and str(slots[slot].get("layer", "")) == "positional":
			var r: Vector2 = AmbienceSlots.positional_reach(slots[slot])
			check(r.x > 0.0 and r.x <= 10.0 and r.y > 0.0 and r.y <= 90.0, "%s: unit %.1f m, reach %.0f m within the old bounds" % [slot, r.x, r.y])

	# A copied (looped) stream has no file path: the sound log names the player instead.
	var stage: Node = Node.new()
	root.add_child(stage)
	var player: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	player.name = "bed_pond"
	var stream: AudioStream = load(str(slots["bed_pond"]["files"][0]))
	player.stream = stream.duplicate() if stream != null else AudioStreamOggVorbis.new()
	stage.add_child(player)
	await process_frame
	SoundStage.assume_playing = true
	var lines: Array = []
	SoundStage.collect_players(stage, Vector3.ZERO, 1, lines)
	SoundStage.assume_playing = false
	check(lines.size() == 1 and str(lines[0]).contains("name=bed_pond ("), "a sound with no file path is named by its player in the sound log: %s" % str(lines))
	print("positional beds: %d failures" % failures)
	quit(1 if failures > 0 else 0)
