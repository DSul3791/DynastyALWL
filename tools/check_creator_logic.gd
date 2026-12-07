extends SceneTree

# Headless check of src/client/character/creator_logic.gd (Sonny, plan 14): locks, section dice, global dice, undo and redo, the 3/4 slider range, reset and the share code.
#   godot --headless --path . --script res://tools/check_creator_logic.gd
# Exit code 1 on any failure.

const Logic := preload("res://src/client/character/creator_logic.gd")
const Generator := preload("res://src/client/character/body_generator.gd")
const HairModels := preload("res://src/client/character/hair_models.gd")
const Cultures := preload("res://src/client/character/cultures.gd")
const BodyModels := preload("res://src/client/character/body_models.gd")
const Proportions := preload("res://src/client/character/dynasty_proportions.gd")
const DynastyBody := preload("res://src/client/character/dynasty_body.gd")

var _fails: int = 0
var _checked: int = 0


func _initialize() -> void:
	_check_locks_and_sections()
	_check_ranges_and_wild()
	_check_undo()
	_check_reset()
	_check_code()
	_check_seed()
	_check_frames()
	_check_hair_style()
	_check_cultures()
	print("checked %d cases, %d failures" % [_checked, _fails])
	quit(1 if _fails > 0 else 0)


func _ok(ok: bool, what: String) -> void:
	_checked += 1

	if not ok:
		_fails += 1
		print("FAIL  " + what)


func _check_locks_and_sections() -> void:
	var c: RefCounted = Logic.new({}, 1)
	c.set_slider("height", 0.5)
	c.set_slider("jaw", -0.3)
	c.set_lock("height", true)
	_ok(c.is_locked("height") and not c.is_locked("jaw"), "a lock is remembered")

	for _i in range(20):
		c.dice_all()
		_ok(is_equal_approx(float(c.genome["height"]), 0.5), "the global dice never changes a locked slider")

	var before: Dictionary = c.genome.duplicate(true)
	var changed: Array = c.dice_section("Head and face")

	for key in Logic.SECTIONS["Body"]:
		_ok(is_equal_approx(float(c.genome[key]), float(before[key])), "the face dice does not touch the body slider " + key)

	for key in Logic.SECTIONS["Hands and feet"]:
		_ok(is_equal_approx(float(c.genome[key]), float(before[key])), "the face dice does not touch " + key)

	_ok((c.genome["skin"] as Color) == (before["skin"] as Color), "the face dice does not touch the skin colour")
	_ok(changed.size() == Logic.SECTIONS["Head and face"].size(), "the face dice changes every unlocked face slider (%d)" % changed.size())
	# The skin dice changes only the skin colour.
	var skin_before: Dictionary = c.genome.duplicate(true)
	var skin_changed: Array = c.dice_section("Skin")
	_ok(skin_changed == ["skin"], "the skin dice changes only the skin colour")

	for key in Generator.SLIDERS:
		_ok(is_equal_approx(float(c.genome[key]), float(skin_before[key])), "the skin dice does not touch slider " + key)

	# Everything locked: no change and no undo step.
	var all: RefCounted = Logic.new({}, 2)

	for key in Generator.SLIDERS:
		all.set_lock(key, true)

	for key in Logic.COLOR_NAMES:
		all.set_lock(key, true)

	all.set_lock("hair_model", true)

	var h: Dictionary = all.genome.duplicate(true)
	var undo_before: bool = all.can_undo()
	all.dice_all()
	_ok(all.genome.hash() == h.hash(), "with everything locked the dice change nothing")
	_ok(all.can_undo() == undo_before, "and make no undo step")


func _check_ranges_and_wild() -> void:
	var gentle: RefCounted = Logic.new({}, 3)
	var wild: RefCounted = Logic.new({}, 3)
	wild.wild = true
	var gentle_sum: float = 0.0
	var wild_sum: float = 0.0

	for _i in range(300):
		gentle.dice_section("Body")
		wild.dice_section("Body")

		for key in Logic.SECTIONS["Body"]:
			var gv: float = float(gentle.genome[key])
			var wv: float = float(wild.genome[key])
			_ok(gv >= Logic.low(key) and gv <= Logic.high(key) and wv >= Logic.low(key) and wv <= Logic.high(key), "dice values stay inside the slider range")
			gentle_sum += absf(gv)
			wild_sum += absf(wv)

	_ok(gentle_sum < wild_sum * 0.7, "gentle dice stay closer to the neutral body than wild dice (%.0f vs %.0f)" % [gentle_sum, wild_sum])
	var c: RefCounted = Logic.new({}, 4)
	c.set_slider("height", 5.0)
	_ok(is_equal_approx(float(c.genome["height"]), 0.75), "a slider value is clamped to 3/4 of the old reach (Dave 28 Nov 2026)")
	c.set_slider("height", -5.0)
	_ok(is_equal_approx(float(c.genome["height"]), -0.75), "and to -3/4 the other way")
	c.set_slider("bust", -1.0)
	_ok(float(c.genome["bust"]) == Generator.BUST_NONE, "the bust can still go to none")
	var wide: Dictionary = Generator.make_genome("average")
	wide["height"] = 1.0
	_ok(c.load_code(Generator.encode(wide)) and float(c.genome["height"]) <= 0.75, "an old code's slider past the range loads at the range's end")
	c.set_slider("no_such_slider", 0.3)
	_ok(not c.genome.has("no_such_slider"), "an unknown slider name is ignored")


func _check_undo() -> void:
	var c: RefCounted = Logic.new({}, 5)
	var start: Dictionary = c.genome.duplicate(true)
	c.set_slider("build", 0.6)
	c.dice_all()
	var after_dice: Dictionary = c.genome.duplicate(true)
	c.dice_section("Body")
	_ok(c.undo(), "undo works")
	_ok(c.genome.hash() == after_dice.hash(), "one undo undoes only the last dice")
	_ok(c.can_redo() and c.redo(), "redo works")
	c.undo()
	c.undo()
	_ok(is_equal_approx(float(c.genome["build"]), 0.6), "undoing the global dice is one step (back to the slider edit)")
	c.undo()
	_ok(c.genome.hash() == start.hash(), "undo all the way gives the starting body")
	_ok(not c.undo(), "nothing left to undo")
	c.set_slider("legs", 0.2)
	_ok(not c.can_redo(), "a new edit clears redo")

	for i in range(Logic.UNDO_LIMIT + 20):
		c.set_slider("arms", float(i % 10) / 10.0)

	var steps: int = 0

	while c.undo():
		steps += 1

	_ok(steps == Logic.UNDO_LIMIT, "the undo history is limited to %d steps (%d)" % [Logic.UNDO_LIMIT, steps])


func _check_reset() -> void:
	var c: RefCounted = Logic.new({}, 6)
	c.apply_frame("feminine")
	c.set_slider("height", -0.6)
	c.set_lock("height", true)
	c.set_color("skin", Color(0.3, 0.2, 0.1))
	c.reset("feminine")
	_ok(float(c.genome["height"]) == 0.0 and float(c.genome["hips"]) == float(Generator.FRAMES["feminine"]["hips"]), "reset goes back to the plain body with the frame")
	_ok(not c.is_locked("height") and (c.genome["skin"] as Color).is_equal_approx(Generator.make_genome("average")["skin"]), "reset clears the locks and the colours")
	c.undo()
	_ok(is_equal_approx(float(c.genome["height"]), -0.6), "reset is one undo step")


func _check_code() -> void:
	var c: RefCounted = Logic.new({}, 7)
	c.dice_all()
	var text: String = c.code()
	var d: RefCounted = Logic.new({}, 8)
	_ok(d.load_code(text), "a share code loads")

	for key in Generator.SLIDERS:
		_ok(absf(float(d.genome[key]) - float(c.genome[key])) < 0.008, "the share code keeps slider " + key)

	_ok(absf((d.genome["skin"] as Color).r - (c.genome["skin"] as Color).r) < 0.005, "the share code keeps the skin colour")
	var before: Dictionary = d.genome.duplicate(true)
	_ok(not d.load_code("nonsense"), "a bad code is refused")
	_ok(d.genome.hash() == before.hash(), "and changes nothing")
	var e: RefCounted = Logic.new({}, 9)
	var e_start: Dictionary = e.genome.duplicate(true)
	e.load_code(text)
	_ok(e.genome.hash() != e_start.hash(), "loading a code changes the body")
	e.undo()
	_ok(e.genome.hash() == e_start.hash(), "loading a code is one undo step")


func _check_seed() -> void:
	var a: RefCounted = Logic.new({}, 99)
	var b: RefCounted = Logic.new({}, 99)
	a.dice_all()
	b.dice_all()
	_ok(a.genome.hash() == b.genome.hash(), "the same seed gives the same dice")
	var c: RefCounted = Logic.new({}, 100)
	c.dice_all()
	_ok(a.genome.hash() != c.genome.hash(), "a different seed gives a different result")


# Frames (Generator.FRAMES): starting values only; locks, undo and every slider and colour keep working; a version 1 share code still loads and its body has no chest.
func _check_frames() -> void:
	var Record = load("res://src/client/character/character_record.gd")

	for frame in ["feminine", "masculine", "neutral"]:
		var a: RefCounted = Logic.new({}, 5)
		a.apply_frame(frame)

		for key in Generator.FRAMES[frame]:
			_ok(a.genome[key] == Generator.FRAMES[frame][key], "frame %s sets %s" % [frame, key])

		_ok(a.can_undo(), "frame %s is one undo step" % frame)
		a.undo()
		_ok(float(a.genome["hips"]) == 0.0 and float(a.genome["bust"]) == Generator.BUST_NONE, "undo takes frame %s back" % frame)

		a.apply_frame(frame)
		a.set_slider("hips", -0.7)
		a.set_color("tunic", Color(0.1, 0.2, 0.3))
		_ok(float(a.genome["hips"]) == -0.7 and (a.genome["tunic"] as Color).is_equal_approx(Color(0.1, 0.2, 0.3)), "after frame %s every slider and clothing colour can still be changed" % frame)
		a.dice_section("Body")
		_ok(float(a.genome["hips"]) != -0.7, "and the dice still work after frame %s" % frame)

	var locked: RefCounted = Logic.new({}, 6)
	locked.set_slider("hips", 0.2)
	locked.set_lock("hips", true)
	locked.set_lock("tunic", true)
	var tunic_before: Color = locked.genome["tunic"]
	locked.apply_frame("feminine")
	_ok(float(locked.genome["hips"]) == 0.2 and (locked.genome["tunic"] as Color).is_equal_approx(tunic_before) and float(locked.genome["bust"]) == 0.3, "a frame leaves locked values alone and sets the rest")
	_ok(Generator.FRAMES.keys().size() == 3 and Record.FRAMES.size() == 3, "three frames")

	# The chest: an old genome has none and its body does not change; a feminine frame adds a visible bump.
	var plain: Dictionary = Generator.make_genome("average")
	var bust: Dictionary = plain.duplicate(true)
	bust["bust"] = 0.6
	var rg: Dictionary = Generator.rig(plain)
	_ok(Generator.primitives(plain, rg, false).size() + 4 == Generator.primitives(bust, Generator.rig(bust), false).size(), "a bust value adds two primitives and their cloth and none leaves the body as it was")

	# Version 1 code: 18 sliders, no chest.
	var bytes: PackedByteArray = PackedByteArray()
	bytes.append(1)

	for i in range(Generator.SLIDERS_V1):
		bytes.append(128)

	for i in range(15):
		bytes.append(100)

	bytes.append(Generator._crc8(bytes))
	var old: Dictionary = Generator.decode(Marshalls.raw_to_base64(bytes))
	_ok(not old.is_empty() and float(old["bust"]) == Generator.BUST_NONE and float(old["chest"]) == 0.0 and absf(float(old["height"])) < 0.01, "a version 1 share code still loads, with no chest")
	var again: Dictionary = Generator.decode(Generator.encode(Generator.make_genome("average")))
	_ok(not again.is_empty() and float(again["bust"]) == Generator.BUST_NONE and absf(float(again["chest"])) < 0.01, "a version 3 code carries the chest and bust")
	bust["bust"] = 0.6
	_ok(absf(float(Generator.decode(Generator.encode(bust))["bust"]) - 0.6) < 0.01, "and keeps its value")


# Hair style (hair_models.gd): one undo step, the dice roll it unless locked, the share code keeps it.
func _check_hair_style() -> void:
	var a: RefCounted = Logic.new({}, 21)
	_ok(str(a.genome["hair_model"]) == "", "a new body starts with no hair")
	a.set_hair_model("short_curly")
	_ok(str(a.genome["hair_model"]) == "short_curly" and a.can_undo(), "set_hair_model changes it, as an undo step")
	a.undo()
	_ok(str(a.genome["hair_model"]) == "", "and undo takes it back")
	a.set_hair_model("mohawk_from_nowhere")
	_ok(str(a.genome["hair_model"]) == "", "a style that is not in the lineup is ignored")
	var seen: Dictionary = {}
	var lineup: Array = HairModels.lineup()

	for i in range(200):
		a.dice_section("Hair")
		seen[str(a.genome["hair_model"])] = true

	_ok(seen.size() == lineup.size(), "the Hair dice reach every style and no hair (%d of %d)" % [seen.size(), lineup.size()])
	a.set_hair_model("crew_cut")
	a.set_lock("hair_model", true)

	for i in range(20):
		a.dice_section("Hair")
		a.dice_all()

	_ok(str(a.genome["hair_model"]) == "crew_cut", "a locked hair style survives every dice")
	_ok(str(Generator.decode(a.code())["hair_model"]) == "crew_cut", "and the share code keeps it")


# Dave 6 Dec 2026 (R-CHAR-STYLES): cultures with their own skin presets, grey bodies tinted by the skin colour, and arms, legs, torso and build about 20 percent either way.
func _check_cultures() -> void:
	# Dave 7 Dec 2026: "We should also remove SlayerSteve": not offered, but a character saved on him still loads on him.
	_ok(not BodyModels.ids().has("body_3") and BodyModels.pickable("body_3"), "Slayer Steve is not offered in the creator, and a saved character still wears him")

	for id in BodyModels.ids():
		_ok(Cultures.has(BodyModels.culture(str(id))), "player body %s belongs to a known culture (%s)" % [id, BodyModels.culture(str(id))])

	for culture in Cultures.ids():
		_ok(Cultures.skins(culture).size() >= 4, "%s has a few skin presets" % culture)

	var c: RefCounted = Logic.new({}, 21)
	c.culture = "goblins"

	for i in range(20):
		c.dice_section("Skin")
		_ok(Cultures.is_preset("goblins", c.genome["skin"]), "a goblin's skin dice draws a goblin colour")

	c.culture = "humans"
	c.set_lock("skin", true)
	var kept: Color = c.genome["skin"]
	c.dice_section("Skin")
	_ok(c.genome["skin"] == kept, "a locked skin stays when the skin dice is rolled")
	c.set_lock("skin", false)

	for key in Logic.WIDE:
		c.set_slider(key, 5.0)
		_ok(is_equal_approx(float(c.genome[key]), 1.0), "%s reaches +1" % key)
		c.set_slider(key, -5.0)
		_ok(is_equal_approx(float(c.genome[key]), -1.0), "%s reaches -1" % key)

	for key in ["arms", "legs", "torso"]:
		_ok(absf(Proportions.factor({key: 1.0}, key) - 1.2) < 0.001 and absf(Proportions.factor({key: -1.0}, key) - 0.8) < 0.001, "%s is 20 percent longer or shorter at the ends" % key)

	# R-CHAR-UPGRADE-OLD: a code from before version 6 keeps its lengths. Old ranges: arms 0.88 to 1.15, legs and torso 0.9 to 1.12.
	var old: Dictionary = Generator.make_genome("average")
	old["arms"] = 1.0
	old["legs"] = -1.0
	old["torso"] = 0.5
	var bytes: PackedByteArray = Marshalls.base64_to_raw(Generator.encode(old))
	bytes[0] = 5
	bytes[bytes.size() - 1] = Generator._crc8(bytes.slice(0, bytes.size() - 1))
	var back: Dictionary = Generator.decode(Marshalls.raw_to_base64(bytes))
	_ok(not back.is_empty(), "a version 5 code still loads")
	_ok(absf(Proportions.factor(back, "arms") - 1.15) < 0.005, "its arms are as long as before (%.3f)" % Proportions.factor(back, "arms"))
	_ok(absf(Proportions.factor(back, "legs") - 0.9) < 0.005, "its legs are as short as before (%.3f)" % Proportions.factor(back, "legs"))
	_ok(absf(Proportions.factor(back, "torso") - 1.06) < 0.005, "its torso is as long as before (%.3f)" % Proportions.factor(back, "torso"))
	var now: Dictionary = Generator.decode(Generator.encode(old))
	_ok(absf(float(now["arms"]) - 1.0) < 0.01, "a version 6 code is read as it is")

	# Skin tint: Dave's painted bodies as before; a body drawn from grey is tinted by colour / its grey, brightened more so a pale skin reaches it.
	_ok(DynastyBody.skin_tint(DynastyBody.DEFAULT_SKIN, "body_1").is_equal_approx(Color(1, 1, 1)), "Body A in the default skin is drawn as painted")
	_ok(not BodyModels.grey_skin("body_1"), "Body A is a painted body, not a grey one")

	# The Meshy culture bodies (6 Dec 2026): grey, with an untinted mask, playing body_1's clips; goblins playable as men and women.
	var goblins: int = 0

	for id in BodyModels.ids():
		if not BodyModels.grey_skin(str(id)):
			continue

		var grey: Color = BodyModels.painted_skin(str(id))
		_ok(absf(grey.r - grey.b) < 0.05 and grey.r > 0.5, "%s is painted a light grey (%s)" % [id, grey])
		_ok(BodyModels.untinted_mask(str(id)) != "" and BodyModels.borrow(str(id)) == "body_1" and BodyModels.borrow_all(str(id)), "%s has its untinted mask and plays body_1's clips" % id)
		_ok(DynastyBody.skin_tint(grey, str(id)).is_equal_approx(Color(1, 1, 1)), "%s in its own grey is drawn as painted" % id)
		var pale: Color = DynastyBody.skin_tint(Color(0.93, 0.78, 0.66), str(id))
		_ok(pale.r > 1.3 and pale.r <= DynastyBody.GREY_TINT_MAX, "%s reaches a pale skin (tint %s)" % [id, pale])
		goblins += 1 if BodyModels.culture(str(id)) == "goblins" else 0

	_ok(goblins >= 4, "goblins are playable: %d goblin bodies" % goblins)
