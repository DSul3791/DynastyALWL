extends SceneTree

# Kathleen's sound slots through SlotSounds: every slot has a clip, no clip twice in a row, cooldown and priority under the voice cap, and the call
# sites and the JSON agree both ways (a slot name used in code must exist; a door material in structures.json must have its open and close slots).

const SlotSounds := preload("res://src/client/slot_sounds.gd")
const Ambience := preload("res://src/client/ambience_slots.gd")
const AmbientLife := preload("res://src/client/ambient_life.gd")
const AnimalView := preload("res://src/client/animal_view.gd")
const StructureLook := preload("res://src/shared/structure_look.gd")
const SOURCES := ["res://scenes/terrain_client/terrain_client.gd", "res://src/client/placed_sounds.gd", "res://src/client/animal_view.gd", "res://src/client/sound_test_menu.gd"]

var failures: int = 0


class StubStage extends Node:
	var voice_cap: int = 3
	var playing: int = 0

	func has_room() -> bool:
		return playing < voice_cap

	func voices_playing() -> int:
		return playing


func check(ok: bool, what: String) -> void:
	print("%s: %s" % ["pass" if ok else "FAIL", what])
	failures += 0 if ok else 1


func _init() -> void:
	var stage: StubStage = StubStage.new()
	root.add_child(stage)
	var slots: SlotSounds = SlotSounds.new()
	stage.add_child(slots)
	slots.setup(stage)
	var names: Array = slots.slot_names()
	check(names.size() >= 18, "the JSON lists the batch 1 slots (%d)" % names.size())
	var clips: int = 0

	var all_rows: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SlotSounds.SLOTS_PATH))["slots"].duplicate()

	for extra in SlotSounds.EXTRA_PATHS:   # the slots merged in from the other files (batch 3: bed, net, thatch, twine)
		all_rows.merge(JSON.parse_string(FileAccess.get_file_as_string(str(extra)))["slots"])

	for slot in names:
		var parsed: Dictionary = all_rows[slot]
		var found: int = 0

		for path in parsed["files"]:
			found += 1 if FileAccess.file_exists(str(path)) else 0        # the file is in the project (git); whether the editor has imported it yet is checked below

		clips += found
		check(found >= 1, "slot %s has a clip (%d of %d files exist)" % [slot, found, parsed["files"].size()])

	# No clip twice in a row, whatever the draws are.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var last: int = -1
	var repeats: int = 0

	for n in 1000:
		var pick: int = SlotSounds.pick_index(3, last, rng.randi())
		repeats += 1 if pick == last else 0
		last = pick

	check(repeats == 0, "1000 draws of 3 clips never repeat back to back")

	# Playing needs the clips imported by the editor (a fresh clone has none until the project is opened once): skip the play checks with a clear line, never fail them.
	var imported: bool = ResourceLoader.exists("res://assets/audio/batch1/door_wood_open_0.ogg")

	if not imported:
		print("SKIP play checks: the batch 1 clips are not imported yet (open the project in the Godot editor once, then rerun)")
		_check_sites(names)
		return

	# One-shots: play, cooldown on the table group, skip beyond 30 m (an animal step 60 m), voice cap and priority.
	var origin: Vector3 = Vector3.ZERO
	check(slots.play("door_wood_open", Vector3(2, 0, 0), origin), "a near door plays")
	check(not slots.play("door_wood_open", Vector3(40, 0, 0), origin), "a source beyond 30 m is skipped, not played quietly")
	check(slots.play("table_plane", Vector3(2, 0, 0), origin) and not slots.play("table_plane", Vector3(2, 0, 0), origin), "the table cooldown stops a second plane at once")
	stage.playing = 3
	check(not slots.play("wolf_step", Vector3(2, 0, 0), origin), "a creature step (low priority) waits when the voices are full")
	check(slots.play("door_iron_close", Vector3(2, 0, 0), origin), "a door (high priority) still plays when the voices are full")
	stage.playing = 0
	var before: int = slots.get_child_count()
	check(slots.play("wolf_step", Vector3(45, 0, 0), origin), "an animal's step 45 m off still plays (creature steps reach %.0f m)" % SlotSounds.CREATURE_STEP_REACH_M)
	var step_voice: Node = slots.get_child(slots.get_child_count() - 1) if slots.get_child_count() > before else null
	check(step_voice is AudioStreamPlayer3D and is_equal_approx((step_voice as AudioStreamPlayer3D).max_distance, SlotSounds.CREATURE_STEP_REACH_M) and is_equal_approx((step_voice as AudioStreamPlayer3D).unit_size, SlotSounds.CREATURE_STEP_UNIT_M),
			"its voice has the creature step unit and reach (level pass 23 Nov 2026)")
	check(not slots.play("wolf_step", Vector3(SlotSounds.CREATURE_STEP_REACH_M + 5.0, 0, 0), origin), "past that reach it is skipped")
	var herd: int = 0

	for kind in ["deer", "duck", "fox", "horse", "donkey", "lynx", "elk", "bighorn"]:
		herd += 1 if slots.play(kind + "_step", Vector3(5, 0, 0), origin) else 0

	check(herd == SlotSounds.CREATURE_STEP_VOICES and slots._step_voices.size() == SlotSounds.CREATURE_STEP_VOICES
			and not slots._step_voices.any(func(v) -> bool: return is_equal_approx((v.get_meta("at") as Vector3).x, 45.0)),
			"a herd's steps sound at most %d at once, and a near one took the place of the wolf 45 m off (%d of 8 played)" % [SlotSounds.CREATURE_STEP_VOICES, herd])
	check(slots.play("chamois_step", Vector3(2, 0, 0), origin) and slots._step_voices.size() == SlotSounds.CREATURE_STEP_VOICES, "at the cap a nearer step still gets in")
	check(not slots.play("goat_step", Vector3(30, 0, 0), origin), "a step farther than every one sounding still waits")
	var sounding: Array = slots._step_voices.duplicate()
	slots._cooldown_until["chamois_step"] = Time.get_ticks_msec() + 60000   # still in its cooldown at the next line on any machine (0.12 s ran out on a slow Windows run)
	check(not slots.play("chamois_step", Vector3(1, 0, 0), origin) and slots._step_voices == sounding, "a nearer step refused by its cooldown cuts nothing short")

	for voice in slots._step_voices:
		voice.queue_free()   # they end: the footfall checks below start with room

	slots._step_voices.clear()
	check(slots.loaded_clips > 0 and slots.loaded_bytes > 0, "clips load on first use (%d clips, %.2f MB)" % [slots.loaded_clips, float(slots.loaded_bytes) / 1048576.0])
	check(slots.loaded_clips < clips, "not every clip was loaded by touching a few slots (lazy)")

	# Ground-aware animal steps (footfall hook): hoofed or paw layer by ground, nothing on dust, louder for a bigger animal and at a run.
	check(SlotSounds.footfall_slot("hoofed", "mud") == "hoof_mud" and SlotSounds.footfall_slot("clawed", "snow") == "paw_snow" and SlotSounds.footfall_slot("pawed", "puddle") == "paw_water" and SlotSounds.footfall_slot("hoofed", "dust") == "", "a hoof in mud, a paw in snow or a puddle pick their ground layer; dust adds none")
	check(names.has("hoof_mud") and names.has("hoof_snow") and names.has("hoof_water") and names.has("paw_mud") and names.has("paw_snow") and names.has("paw_water"), "the six ground layers exist")
	check(SlotSounds.footfall_strength(-12.0, 6.0) > SlotSounds.footfall_strength(-12.0, 1.0) and SlotSounds.footfall_strength(-12.0, 1.0) > SlotSounds.footfall_strength(-26.0, 1.0), "a run lands louder than a walk, a horse louder than a rat")
	check(slots.sign_group("deer") == "hoofed" and slots.sign_group("young_wolf") == "clawed", "the sign groups come from animal_sign.json (a young animal as its species)")
	check(slots.footfall("deer", Vector3(3, 0, 0), "mud", 4.0, origin) and not slots.footfall("deer", Vector3(3, 0, 0), "dust", 4.0, origin), "a deer in mud plays its layer; on dust nothing extra")

	# Loop hysteresis: starts inside 40 m, stays on until 45 m.
	slots.loop_near("water_wheel_loop", 1, Vector3(39, 0, 0), origin)
	check(slots.loops_playing() == 1, "the wheel loop starts at 39 m")
	slots.loop_near("water_wheel_loop", 1, Vector3(43, 0, 0), origin)
	check(slots.loops_playing() == 1, "and stays on at 43 m (hysteresis)")
	slots.loop_near("water_wheel_loop", 1, Vector3(46, 0, 0), origin)
	check(slots.loops_playing() == 0, "and stops past 45 m")
	slots.loop_near("water_wheel_loop", 2, Vector3(43, 0, 0), origin)
	check(slots.loops_playing() == 0, "a wheel first met at 43 m does not start")

	_check_sites(names)


func _check_sites(names: Array) -> void:
	var animals_script = preload("res://src/client/animal_view.gd")
	var hit_list: Array = [[Vector3(10, 0, 10), 1000]]
	check(names.has("animal_fall") and animals_script.killed_by_hit(Vector3(11, 0, 10), hit_list, 2000) and not animals_script.killed_by_hit(Vector3(20, 0, 10), hit_list, 2000) and not animals_script.killed_by_hit(Vector3(11, 0, 10), hit_list, 4000), "an animal gone right after a hit near it falls with a thud; one walking off far from a hit, or long after, does not")
	check(animals_script.near_blood(Vector3(5, 0, 5), PackedVector3Array([Vector3(6, 0, 5)])) and not animals_script.near_blood(Vector3(5, 0, 5), PackedVector3Array([Vector3(15, 0, 5)])), "an animal that bleeds out on its trail falls too")
	var bow_cfg = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/bow.json"))
	var held_script = preload("res://src/client/held_item.gd")
	check(bow_cfg is Dictionary and is_equal_approx(held_script.bow_power(100, bow_cfg), float(bow_cfg["weak_power"])) and is_equal_approx(held_script.bow_power(5000, bow_cfg), 1.0) and is_equal_approx(held_script.bow_power(int(bow_cfg["draw_min_ms"]), bow_cfg), float(bow_cfg["min_power"])), "the arrow sound follows the server's shot power from the draw time")
	check(bow_cfg is Dictionary and Array(bow_cfg.get("ammo", [])) == Array(preload("res://src/client/held_item.gd").BOW_AMMO) and names.has("bow_draw") and names.has("bow_loose"), "the bow's draw and loose slots exist and its arrow list matches bow.json")
	check(SlotSounds.net_cue("Something bites! Click now.") == "fish_bite" and SlotSounds.net_cue("You land a trout.") == "fish_land" and names.has("fish_bite") and names.has("fish_land"), "the rod's bite and catch lines play fish_bite and fish_land")
	var gear_script = preload("res://src/client/gear_sounds.gd")
	check(gear_script.layers_for(["hide_tunic", "grass_skirt", "mail_shirt", "iron_helm"]) == ["leather", "cloth", "chain", "plate"] and gear_script.layer_of("") == "", "worn clothing gives the step layers (hide creaks, grass rustles, mail clinks, a helm clanks)")
	check(gear_script.layer_of("hide_boots") == "soft" and gear_script.layer_of("hobnail_boots") == "hobnail" and gear_script.SOFT_SOLE_DB <= -6.0 and "leather" in gear_script.NO_STEP_LAYERS, "bare feet, boots and shoes are soft and very quiet, and leather or hide never creaks on a step (QA #76, Dave 9 Dec)")
	check(names.has("respawn_gasp"), "coming back after a death has its gasp slot")
	check(names.has("player_hurt"), "a blow on the player has its slot")
	var structure_look = preload("res://src/shared/structure_look.gd")
	check(structure_look.step_surface(42) == "thatch" and structure_look.step_surface(54) == "slab" and structure_look.step_surface(51) == "plank" and structure_look.step_surface(32) == "path" and structure_look.step_surface(47) == "", "steps on a thatch, stone or log floor and a trodden path sound as that floor; a tilled bed does not")
	check(FileAccess.file_exists("res://assets/audio/spear/spear_hit_flesh_0.ogg"), "the flesh clip a hit on an animal plays exists")
	var inv_script = preload("res://src/client/inventory_view.gd")
	check(names.has("skill_tock") and float(SlotSounds.COOLDOWN_S.get("skill", 0.0)) >= 20.0 and inv_script.skill_rose([[3, 10, 0]], [[3, 11, 0]]) and not inv_script.skill_rose([[3, 10, 0]], [[3, 9, 1]]) and not inv_script.skill_rose([[3, 10, 0]], [[3, 10, 0], [4, 5, 0]]), "a skill rising plays the wooden tock at most once every 20 s; rust and new rows stay silent")
	var weather_script = preload("res://src/client/weather_sounds.gd")
	var fire_script = preload("res://src/client/fire_sounds.gd")
	check(weather_script.calls_for("drizzle", 0.3) == 0.0 and weather_script.calls_for("rain", 0.5) == 0.0 and weather_script.calls_for("storm", 1.0) == 0.0 and weather_script.calls_for("clear", 1.0) == 1.0 and weather_script.calls_for("fog", 1.0) > 0.5, "birds and insects stop for any rain, even light drizzle, and call in clear weather (BUG-004)")
	check(Ambience.rained_out("bed_crickets", {"calls": 0.0}) and Ambience.rained_out("bird_tweet", {"calls": 0.0}) and not Ambience.rained_out("bed_crickets", {"calls": 1.0}) and not Ambience.rained_out("bed_crickets", {}) and not Ambience.rained_out("bed_surf", {"calls": 0.0}), "the cricket bed and bird one-shots drop out in rain; surf and other beds stay")
	check(AmbientLife.near_wet([Vector3(10, 0, 0), Vector3(50, 0, 0)], Vector3.ZERO, 22.0).size() == 1 and AmbientLife.near_wet([Vector3(50, 0, 0)], Vector3.ZERO, 22.0).is_empty(), "a fish plop comes only from water within its 22 m, not from a stream 50 m off through the trees (BUG-003)")
	check(fire_script.layer_db("large", 0.05) == -80.0 and fire_script.layer_db("small", 0.95) == -80.0 and fire_script.layer_db("small", 0.05) > -20.0 and fire_script.layer_db("large", 0.5) > -20.0 and fire_script.layer_db("small", 0.5) > -20.0, "a small fire plays only its small crackle, a big one only the large; a middle fire crossfades both (BUG-002)")
	_check_ambience()
	_check_zone()
	# Call sites and JSON agree. Literal slot names in code must exist; computed names are checked from their data.
	var used: Dictionary = {}
	var pattern: RegEx = RegEx.new()
	pattern.compile("slots\\.play\\(\"([a-z_]+)\"")

	for path in SOURCES:
		for hit in pattern.search_all(FileAccess.get_file_as_string(path)):
			used[hit.get_string(1)] = true

	for slot in used:
		check(names.has(slot), "code plays slot %s: it is in the JSON" % slot)

	var doors: Dictionary = {}

	for state in StructureLook.table():
		if str(StructureLook.table().get(state, {}).get("piece_kind", "")) == "door":
			doors[StructureLook.material_of(int(state))] = true

	for material in doors:
		check(material != "" and names.has("door_%s_open" % material) and names.has("door_%s_close" % material), "door material '%s' has open and close slots" % material)

	var no_clips_yet: Array = ["bandit"]   # kinds mapped without a step slot yet (a camp bandit, drawn as the human ragdoll: its steps come with stage 3)

	var rows: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/animals/animals.json"))
	var species: Dictionary = (rows as Dictionary).get("species", {}) if rows is Dictionary else {}

	for kind in AnimalView.KIND_OF_SPECIES.values():
		var slot: String = "rabbit_hop" if kind == "rabbit" else "%s_step" % kind

		if no_clips_yet.has(kind) or (species.get(kind, {}).get("soar", {}) as Dictionary).has("depth_m"):
			continue   # sea life (soar depth_m, 6 Dec 2026) only swims: no footsteps

		check(names.has(slot), "animal kind %s maps to slot %s" % [kind, slot])

	var unused: Array = []

	for slot in names:
		if not used.has(slot) and not str(slot).begins_with("door_") and not str(slot).ends_with("_step") and slot != "rabbit_hop":
			unused.append(slot)

	print("slots with no call site yet (no event in the game): %s" % ", ".join(PackedStringArray(unused)))
	print("slot sounds test: %d failures" % failures)
	quit(1 if failures > 0 else 0)


# Batch 2 (data/sound/batch2_slots.json): every slot has files that exist, the tag rules pick the right bed and one-shots, and the tag words are ones the rules know.
func _check_ambience() -> void:
	var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Ambience.SLOTS_PATH))
	var slots: Dictionary = parsed["slots"]
	check(slots.size() >= 17, "the JSON lists the batch 2 slots (%d)" % slots.size())
	var known_layers: Array = ["weather_bed", "time_bed", "shore_bed", "positional", "oneshot"]
	var known_near: Array = ["any", "pond", "sea_edge", "lava"]
	var known_altitude: Array = ["any", "below_800m", "below_1500m", "above_300m", "sea_level"]
	var known_time: Array = ["day", "night", "day_and_night", "dusk_and_night"]

	for slot in slots:
		var row: Dictionary = slots[slot]
		var found: int = 0

		for path in row["files"]:
			found += 1 if FileAccess.file_exists(str(path)) else 0

		check(found >= 1 and found == row["files"].size(), "batch 2 slot %s: all %d files exist" % [slot, row["files"].size()])
		var tags: Dictionary = row["tags"]
		check(known_layers.has(row["layer"]) and known_near.has(tags["near_water"]) and known_altitude.has(tags["altitude"]) and known_time.has(tags["time"]), "batch 2 slot %s: layer and tag words are known to the rules" % slot)

	var summer_forest: Dictionary = {"season": "summer", "time": "day", "biomes": ["temperate_forest", "woodland"], "water": 0.0, "height": 40.0}
	check(Ambience.choose_bed(slots, "weather_bed", summer_forest) == "", "a summer forest day gets no bed (the forest day bed is switched off, Dave 7 Nov)")
	var winter_forest: Dictionary = summer_forest.duplicate()
	winter_forest["season"] = "winter"
	check(Ambience.choose_bed(slots, "weather_bed", winter_forest) == "bed_forest_winter", "winter gets the winter forest bed")
	var night: Dictionary = summer_forest.duplicate()
	night["time"] = "night"
	check(Ambience.choose_bed(slots, "time_bed", night) == "bed_crickets", "a warm night over trees or grass gets crickets (the narrower slot)")
	night["season"] = "winter"
	check(Ambience.choose_bed(slots, "time_bed", night) == "bed_night", "a winter night gets the general night bed")
	check(float(Ambience.BED_TRIM_DB["bed_night"]) <= -32.0, "the night bed sits at -32 dB or lower (Dave 4 Nov: still always too loud at -18)")
	check(float(Ambience.BED_TRIM_DB.get("bed_crickets", 0.0)) <= -14.0 and float(Ambience.BED_TRIM_DB.get("bed_desert_wind", 0.0)) <= -11.0,
			"the cricket and desert wind beds sit under an animal's step at 20 m (level pass 23 Nov 2026: -14 and -11 dB)")
	var item_fx: GDScript = load("res://src/client/item_sounds.gd")
	check(item_fx.get_script_method_list().all(func(m): return m["name"] != "watch_vitals") and not FileAccess.file_exists("res://assets/audio/cooking/stomach_growl_0.ogg"), "the stomach growl is gone (Dave 4 Nov: the odd repeating noise)")
	check(Ambience.choose_bed(slots, "time_bed", summer_forest) == "", "no time bed by day")
	var beach: Dictionary = {"season": "summer", "time": "day", "biomes": ["beach"], "water": 0.8, "height": 2.0}
	check(Ambience.choose_bed(slots, "shore_bed", beach) == "bed_surf", "a beach at sea level gets the surf bed")
	beach["height"] = 30.0
	check(Ambience.choose_bed(slots, "shore_bed", beach) != "bed_surf", "and not the same water 30 m up")
	# Dave 1 Nov: a forest next to the sea kept only the surf. Surf no longer replaces the forest bed, and fades out inland and under trees.
	var wooded_shore: Dictionary = {"season": "summer", "time": "day", "biomes": ["temperate_forest", "woodland", "beach"], "water": 0.6, "height": 2.0, "wind": 0.8}
	check(Ambience.choose_bed(slots, "weather_bed", wooded_shore) == "", "trees near the sea get no forest day bed (switched off); surf is its own layer")
	check(Ambience.surf_scale(1.0, 0.0) > 0.99, "on the beach the surf is full")
	check(Ambience.surf_scale(0.4, 0.0) < 0.01 and Ambience.surf_scale(0.0, 0.0) == 0.0, "36 m or more from the sea the surf is silent")
	check(Ambience.surf_scale(0.6, 1.0) < 0.05 and Ambience.surf_scale(1.0, 1.0) < 0.15, "deep forest keeps the surf under 15 percent even at the shore")
	check(Ambience.surf_scale(0.7, 0.0) > Ambience.surf_scale(0.5, 0.0), "and it rises toward the water")
	check(Ambience.surf_scale(1.0, 0.0) > Ambience.surf_scale(1.0, 0.5) and Ambience.surf_scale(1.0, 0.5) > Ambience.surf_scale(1.0, 1.0), "and falls as the trees thicken")
	# Dave 2 Nov: a forest pond near sea level is not the sea. Surf follows the sea weight only.
	var forest_pond: Dictionary = {"season": "summer", "time": "day", "biomes": ["temperate_forest", "woodland"], "water": 0.9, "sea": 0.0, "height": 2.0, "wind": 0.8}
	check(Ambience.choose_bed(slots, "shore_bed", forest_pond) != "bed_surf", "a pond with no sea near gives no surf")
	var sea_shore: Dictionary = {"season": "summer", "time": "day", "biomes": ["beach"], "water": 0.9, "sea": 0.9, "height": 2.0, "wind": 0.8}
	check(Ambience.choose_bed(slots, "shore_bed", sea_shore) == "bed_surf", "the sea at the shore still gives surf")
	var SoundStageScript = load("res://src/client/sound_stage.gd")
	check(SoundStageScript.fire_duck_target(INF) == 0.0 and SoundStageScript.fire_duck_target(2.0) <= -8.9 and SoundStageScript.fire_duck_target(40.0) == 0.0, "wind and surf duck near a lit fire and not far from one")
	var canyon: Dictionary = {"season": "summer", "time": "day", "biomes": ["canyon"], "water": 0.0, "height": 120.0}
	check(Ambience.choose_bed(slots, "weather_bed", canyon) == "bed_canyon_wind" and Ambience.matching(slots, "oneshot", canyon).has("canyon_echo"), "a forced canyon gets its wind and its echo")
	var day_birds: Array = Ambience.matching(slots, "oneshot", summer_forest)
	check(day_birds.has("bird_tweet") and day_birds.has("bird_whistle") and not day_birds.has("owl_hoot") and not day_birds.has("frog_croak"), "day in a summer forest: birds, no owls, no frogs")
	var pond_dusk: Dictionary = {"season": "summer", "time": "dusk", "biomes": ["grassland"], "water": 0.9, "height": 20.0}
	check(Ambience.matching(slots, "oneshot", pond_dusk).has("frog_croak") and Ambience.matching(slots, "positional", pond_dusk).has("bed_pond"), "dusk by a pond: frogs and the pond bed")
	var autumn_pond: Dictionary = pond_dusk.duplicate()
	autumn_pond["season"] = "winter"
	check(not Ambience.matching(slots, "positional", autumn_pond).has("bed_pond"), "a frozen winter pond has no pond bed")
	check(Ambience.time_class(12.0, "summer") == "day" and Ambience.time_class(20.5, "summer") == "dusk" and Ambience.time_class(23.0, "summer") == "night" and Ambience.time_class(3.0, "winter") == "night", "time classes follow the season's sunrise and sunset")
	check(Ambience.biomes_for(0.8, 0.1, 0.0, 50.0).has("woodland") and Ambience.biomes_for(0.0, 0.9, 0.0, 50.0) == ["grassland"] and Ambience.biomes_for(0.0, 0.0, 0.9, 2.0).has("beach") and Ambience.biomes_for(0.0, 0.0, 0.0, 50.0, "canyon") == ["canyon"], "biomes the client can read from trees, grass and water, plus a forced one")
	for call_name in Ambience.REPLACES:
		check(slots.has(call_name), "ambient call %s that the slots take over has a slot" % call_name)

	var layers_seen: Dictionary = {}

	for slot in slots:
		layers_seen[slots[slot]["layer"]] = true

	check(layers_seen.size() == 5, "all five layers are used by the batch")

	# Doubling guard: the four old AmbientLife calls make no voices once the slots take them over; the others still run. 60 simulated seconds per place.
	for call_name in Ambience.REPLACES:
		check(not AmbientLife.runs(call_name, Ambience.REPLACES), "old call %s runs 0 voices while the slots have it" % call_name)

	check(AmbientLife.runs("bird_feebee", Ambience.REPLACES) and AmbientLife.runs("crow_caw", Ambience.REPLACES), "the calls with no slot (feebee, crow) still run")
	var places: Dictionary = {"summer forest day": summer_forest, "summer pond dusk": pond_dusk, "summer forest night": night, "beach": beach}
	var busiest: int = 0

	for place in places:
		var run: Dictionary = Ambience.simulate(slots, places[place], 60.0, 12)
		busiest = maxi(busiest, int(run["voices_busiest"]))
		check(int(run["shots_busiest"]) <= Ambience.MAX_SHOTS and int(run["repeats"]) == 0, "%s, 60 s: %d one-shots, at most %d together, no repeated clip" % [place, _sum(run["counts"]), run["shots_busiest"]])
		check(int(run["voices_busiest"]) <= int(parsed["voice_plan"]["max_simultaneous"]), "%s: %d ambience voices at the busiest moment (plan %d)" % [place, run["voices_busiest"], parsed["voice_plan"]["max_simultaneous"]])

	print("busiest ambience voice count over the test places: %d" % busiest)

	# Determinism: the same day gives the same run; another day another one; no clip repeats over an hour or across a change of place.
	var first: Dictionary = Ambience.simulate(slots, summer_forest, 600.0, 7)
	var second: Dictionary = Ambience.simulate(slots, summer_forest, 600.0, 7)
	var other_day: Dictionary = Ambience.simulate(slots, summer_forest, 600.0, 8)
	check(first == second, "the same day reproduces the same one-shots")
	check(first != other_day, "another day gives another run")
	check(int(Ambience.simulate(slots, summer_forest, 3600.0, 3)["repeats"]) == 0, "an hour of one-shots never repeats a clip back to back")
	var owls: int = int((Ambience.simulate(slots, night, 3600.0, 3)["counts"] as Dictionary).get("owl_hoot", 0))
	check(owls > 0 and owls <= 80, "a night hour in the forest has %d owl hoots (rests 45 to 120 s between hoots, at most 80)" % owls)
	var rng: RandomNumberGenerator = Ambience.shot_rng(1, 1)
	var last_clip: String = ""
	var repeats: int = 0
	var mixed: Array = Ambience.matching(slots, "oneshot", summer_forest) + Ambience.matching(slots, "oneshot", pond_dusk)

	for n in 1000:
		var shot: Dictionary = Ambience.pick_shot(slots, mixed, last_clip, rng)
		repeats += 1 if str(shot["clip"]) == last_clip else 0
		last_clip = str(shot["clip"])

	check(repeats == 0, "1000 picks across two places (a change of place in between) never repeat a clip")

	# Crossfade: A to B with the hour going back and forth; two beds never exceed constant power and a returning bed resumes from its level.
	var beds: Array = []
	Ambience.retarget(beds, "bed_night")
	Ambience.advance(beds, 2.0)
	check(beds.size() == 1 and is_equal_approx(float(beds[0]["level"]), 1.0), "one bed fades in to full in FADE_S")
	var worst_power: float = 0.0
	var wanted: Array = ["bed_crickets", "bed_night", "bed_crickets", "bed_crickets", "bed_night", "", "bed_night", "bed_night", "bed_night", "bed_night"]

	for step in wanted.size():
		var level_before: Dictionary = {}

		for entry in beds:
			level_before[entry["slot"]] = float(entry["level"])

		Ambience.retarget(beds, wanted[step])

		for entry in beds:
			if level_before.has(entry["slot"]):
				check(is_equal_approx(float(entry["level"]), float(level_before[entry["slot"]])), "step %d: bed %s resumes from its level, not from 0" % [step, entry["slot"]])

		Ambience.advance(beds, 0.5)
		var power: float = 0.0

		for entry in beds:
			power += pow(Ambience.fade_gain(float(entry["level"])), 2.0)

		worst_power = maxf(worst_power, power)

	check(worst_power <= 1.0001, "constant power through a back-and-forth change of bed (worst %.4f)" % worst_power)
	Ambience.advance(beds, 3.0)
	check(beds.size() == 0 or (beds.size() == 1 and str(beds[0]["slot"]) == "bed_night" and is_equal_approx(float(beds[0]["level"]), 1.0)), "after the change settles one bed (or none) is left")
	check(Ambience.fade_gain(0.0) == 0.0 and is_equal_approx(Ambience.fade_gain(1.0), 1.0) and is_equal_approx(pow(Ambience.fade_gain(0.3), 2.0) + pow(Ambience.fade_gain(0.7), 2.0), 1.0), "the gain curve is equal power")

	# The wet-point lookup is cached: not within 2 s and 10 m, again after either.
	check(not Ambience.wet_needs_refresh(1.5, 3.0) and Ambience.wet_needs_refresh(2.0, 0.0) and Ambience.wet_needs_refresh(0.5, 10.0), "the nearest water point is looked up again only after 2 s or 10 m")

	# Slots whose place has no data source yet (canyon, volcano vent, lava) are marked test-only (and only those); desert, dry scrub, polar and ice come from the zone.
	var unreadable: Array = ["canyon", "volcano"]

	for slot in slots:
		var biome_tags: Array = slots[slot]["tags"]["biome"]
		var all_unreadable: bool = true

		for biome in biome_tags:
			all_unreadable = all_unreadable and unreadable.has(biome)

		# The volcano rumble has its anchor from the server (protocol 77, set_vent), so it is not test-only.
		var expect_test_only: bool = (all_unreadable and slot != "bed_volcano_rumble") or str(slots[slot]["tags"]["near_water"]) == "lava"
		check(bool(slots[slot].get("test_only", false)) == expect_test_only, "slot %s: test_only is %s" % [slot, expect_test_only])


func _sum(counts: Dictionary) -> int:
	var total: int = 0

	for slot in counts:
		total += int(counts[slot])

	return total


# Zone (protocol 76): every biome in biomes.json has a tag row, the rows use only words the slots know, ids map to names, and the right slots wake up.
func _check_zone() -> void:
	var names: Dictionary = Ambience.biome_names("res://data/tables/biomes.json")
	var rows: Dictionary = Ambience.zone_rows(Ambience.ZONE_TAGS_PATH)
	check(names.size() >= 19 and rows.size() >= 19, "biomes and zone tag rows are read (%d, %d)" % [names.size(), rows.size()])

	for id in names:
		check(rows.has(names[id]), "biome %s has a zone tag row" % names[id])

	for row_name in rows:
		check(names.values().has(row_name), "zone row %s is a biome in biomes.json" % row_name)

	var slots: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Ambience.SLOTS_PATH))["slots"]
	var known: Dictionary = {"any": true, "any_except_desert_polar": true}

	for slot in slots:
		for tag in slots[slot]["tags"]["biome"]:
			known[tag] = true

	for row_name in rows:
		for tag in rows[row_name]:
			check(known.has(tag), "zone tag %s (biome %s) is a biome word some slot uses" % [tag, row_name])

	check(Ambience.zone_tags_for(999, names, rows) == [] and Ambience.zone_tags_for(-1, names, rows) == [], "an unknown biome id gives no tags")
	var desert: Dictionary = {"season": "summer", "time": "day", "biomes": Ambience.biomes_for(0.0, 0.0, 0.0, 40.0, "", Ambience.zone_tags_for(2, names, rows)), "water": 0.0, "height": 40.0}
	check(Ambience.choose_bed(slots, "weather_bed", desert) == "bed_desert_wind", "hot desert (biome 2) wakes the desert wind")
	var polar: Dictionary = {"season": "winter", "time": "day", "biomes": Ambience.biomes_for(0.0, 0.0, 0.0, 40.0, "", Ambience.zone_tags_for(17, names, rows)), "water": 0.0, "height": 40.0}
	check(Ambience.matching(slots, "oneshot", polar).has("ice_crack"), "glacier (biome 17) wakes the ice crack")
	var forest: Dictionary = {"season": "summer", "time": "day", "biomes": Ambience.biomes_for(0.0, 0.0, 0.0, 40.0, "", Ambience.zone_tags_for(8, names, rows)), "water": 0.0, "height": 40.0}
	check(Ambience.choose_bed(slots, "weather_bed", forest) == "", "temperate forest (biome 8) plays no forest day bed (switched off, Dave 7 Nov)")

	# Wire agreement: the version in terrain_net.gd has its row in PROTOCOL.md, and the message is sent by the server and received by the client.
	var net_text: String = FileAccess.get_file_as_string("res://src/stream/terrain_net.gd")
	var version_hit: RegExMatch = RegEx.create_from_string("const PROTOCOL_VERSION := (\\d+)").search(net_text)
	var version: String = version_hit.get_string(1) if version_hit != null else ""
	check(version != "" and FileAccess.get_file_as_string("res://PROTOCOL.md").contains("\n- %s: " % version), "PROTOCOL.md has a row for PROTOCOL_VERSION %s" % version)
	check(net_text.contains("func zone(biome_id: int)") and net_text.contains("signal zone_received(biome_id: int)"), "terrain_net declares zone and zone_received")
	check(FileAccess.get_file_as_string("res://scenes/terrain_server/terrain_server.gd").contains("net.zone.rpc_id(peer, biome_id)"), "the server sends zone")
	check(FileAccess.get_file_as_string("res://scenes/terrain_client/terrain_client.gd").contains("net.zone_received.connect") and FileAccess.get_file_as_string("res://scenes/terrain_client/terrain_client.gd").contains("sound.ambience.set_zone"), "the client receives zone and gives it to the ambience layer")
