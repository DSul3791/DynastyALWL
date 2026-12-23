extends SceneTree

# Mentor and apprentice (server_mentors.gd, docs/design/SKILL_TRAINING.md "Mentors"): practice beside a much better player who works the same
# skill counts x1.5 and 2/3 toward the day cap; the mentor gets a fifth of what the work would teach them; never for body skills, never
# close to the gate, never from an idle, far or not-far-enough-ahead mentor; the best mentor only; a notice to both, not spammed.
#   godot --headless --path . --script res://src/worldgen/tools/test_mentors.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const Mentors := preload("res://src/stream/server_mentors.gd")
const Web := preload("res://src/shared/skill_web.gd")

var failures: int = 0
var clock: Array = [5.0 * 86400.0]
var said: Array = []


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func skills_of(items, key: String) -> Dictionary:
	return items._characters[key]["skills"]


# Sets `skill` of character `key` to `value` with `t` trainings passed.
func set_skill(items, key: String, skill: String, value: float, t: int) -> void:
	var units: float = Web.units_for(items._skills_cfg, skill, value)
	skills_of(items, key)[skill] = {"p": units, "peak": units, "t": t}


# One counted practice of `action` by peer 2 (the apprentice) from a fresh skill: its own pace and day record cleared first.
func fresh_practice(items, action: String, skill: String) -> float:
	items._last_practice[2] = {}
	skills_of(items, "apprentice-0002").erase(skill)
	return items.practice(2, action, 1.0)


func working(items, peer: int, skill: String, ago_s: float = 0.0) -> void:
	items._last_practice[peer] = {skill: Time.get_ticks_msec() - int(ago_s * 1000.0)}


func _init() -> void:
	var dir: String = "user://test_mentors"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_skills = func(_p, _a, _r): pass
	items.send_notice = func(p, text): said.append([p, str(text)])
	items.maker_name = func(p): return {1: "Kel", 2: "Ben", 3: "Mara"}.get(p, "")
	items.game_seconds = func(): return clock[0]
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "mentor-0001")
	items.peer_connected_hello(2, "apprentice-0002")
	items.peer_connected_hello(3, "second-0003")

	for p in [1, 2, 3]:
		items.set_fitness(p, 50)

	items.report_position(1, Vector3(105.0, 10.0, 100.0))
	items.report_position(2, Vector3(100.0, 10.0, 100.0))
	items.report_position(3, Vector3(400.0, 10.0, 100.0))
	set_skill(items, "mentor-0001", "woodcutting", 40.0, 1)   # trained once (cap 50): 40 is the apprentice's cap 25 + 10 and more

	# Alone (the mentor not working): the plain gain.
	said.clear()
	items._last_practice[1] = {}
	var alone: float = fresh_practice(items, "fell_tree", "woodcutting")
	check(alone > 0.0, "alone, a chop practises (%.3f)" % alone)
	check(said.is_empty(), "alone: no notice")

	# The mentor chops 5 m off: x1.5, 2/3 toward the day cap, a fifth of the work to the mentor, a notice to both.
	working(items, 1, "woodcutting")
	var mentor_before: float = float(skills_of(items, "mentor-0001")["woodcutting"]["p"])
	var taught: float = fresh_practice(items, "fell_tree", "woodcutting")
	check(absf(taught / maxf(alone, 0.0001) - Mentors.BOOST) < 0.01, "beside a working mentor: x%.2f (%.3f against %.3f)" % [taught / maxf(alone, 0.0001), taught, alone])
	var rec: Dictionary = skills_of(items, "apprentice-0002")["woodcutting"]
	check(absf(float(rec["dgain"]) - taught * Mentors.CAP_SHARE) < 0.001, "it counts 2/3 toward the day cap (%.3f of %.3f)" % [float(rec["dgain"]), taught])
	var mentor_gain: float = float(skills_of(items, "mentor-0001")["woodcutting"]["p"]) - mentor_before
	var share_want: float = Mentors.MENTOR_SHARE * 0.8 * 7.0 * 1.2   # a fifth of the specific share x gain_units x train_speed^1 (mentor trained once, average traits)
	check(absf(mentor_gain - share_want) < 0.01, "the mentor gets a fifth of what the chop would teach them (%.3f, want %.3f)" % [mentor_gain, share_want])
	check(said.size() == 2 and said.has([2, "You learn from watching Kel work."]) and said.has([1, "Ben learns from your work."]), "a notice to both (%s)" % str(said))

	# Again 5 real minutes on: no new notice; 11 real minutes on: again (24 game s a real s).
	clock[0] += 7200.0
	working(items, 1, "woodcutting")
	fresh_practice(items, "fell_tree", "woodcutting")
	check(said.size() == 2, "no new notice inside 10 real minutes")
	clock[0] += 8640.0
	working(items, 1, "woodcutting")
	fresh_practice(items, "fell_tree", "woodcutting")
	check(said.size() == 4, "a notice again after 10 real minutes")

	# No boost: 9 m off; idle 61 s; not 10 over the apprentice's cap; close to the gate; a Fighting skill.
	items.report_position(1, Vector3(109.0, 10.0, 100.0))
	working(items, 1, "woodcutting")
	check(absf(fresh_practice(items, "fell_tree", "woodcutting") - alone) < 0.001, "a mentor 9 m off: no boost")
	items.report_position(1, Vector3(105.0, 10.0, 100.0))
	working(items, 1, "woodcutting", 61.0)
	check(absf(fresh_practice(items, "fell_tree", "woodcutting") - alone) < 0.001, "a mentor idle for 61 s: no boost")
	set_skill(items, "mentor-0001", "woodcutting", 34.0, 1)
	working(items, 1, "woodcutting")
	check(absf(fresh_practice(items, "fell_tree", "woodcutting") - alone) < 0.001, "a mentor at 34 (the apprentice's cap 25 + 10 = 35): no boost")
	set_skill(items, "mentor-0001", "woodcutting", 40.0, 1)
	set_skill(items, "apprentice-0002", "woodcutting", 20.0, 0)
	working(items, 1, "woodcutting")
	check(Mentors.mentor_of(items, 2, "woodcutting") == -1, "an apprentice at 20 (the gate's slow last part from 19): no mentor, a trainer is the answer")
	set_skill(items, "mentor-0001", "archery", 60.0, 2)
	working(items, 1, "archery")
	check(Mentors.mentor_of(items, 2, "archery") == -1, "a Fighting skill (archery): never mentored")
	set_skill(items, "mentor-0001", "swimming", 60.0, 2)
	working(items, 1, "swimming")
	check(Mentors.mentor_of(items, 2, "swimming") == -1, "a body skill (swimming: treading water side by side): never mentored")
	skills_of(items, "apprentice-0002").erase("woodcutting")
	working(items, 1, "woodcutting")
	check(Mentors.mentor_of(items, 2, "woodcutting") == 1, "back to a fresh apprentice: Kel mentors again")
	items.report_position(1, Vector3(NAN, NAN, NAN))
	working(items, 1, "woodcutting")
	check(Mentors.mentor_of(items, 2, "woodcutting") == -1, "a mentor at a NaN position is not near")
	items.report_position(1, Vector3(105.0, 10.0, 100.0))

	# Two mentors near: the better one counts, once.
	skills_of(items, "apprentice-0002").erase("woodcutting")
	set_skill(items, "second-0003", "woodcutting", 60.0, 2)
	items.report_position(3, Vector3(100.0, 10.0, 104.0))
	working(items, 1, "woodcutting")
	working(items, 3, "woodcutting")
	check(Mentors.mentor_of(items, 2, "woodcutting") == 3, "two mentors near: the better one (Mara, 60)")
	items._last_practice[2] = {}
	var two: float = items.practice(2, "fell_tree", 1.0)
	check(absf(two / maxf(alone, 0.0001) - Mentors.BOOST) < 0.01, "and the boost does not stack (x%.2f)" % (two / maxf(alone, 0.0001)))

	print("test_mentors: %s" % ("PASS" if failures == 0 else "%d FAILED" % failures))
	quit(0 if failures == 0 else 1)
