extends SceneTree

# Town NPC skills like a player's (Dave 26 Dec 2026; NPC_NEEDS_PLAN 3.12, N3; src/stream/npc_skills.gd): attributes rolled at hire; player
# skill records at a start level of at most 24; an old save's numbers move once; each work step practises its action; use alone stops at 24
# (R-SKILLS); a speed action's skill speeds the hand.
#   godot --headless --path . --script res://src/worldgen/tools/test_npc_skills.gd

const TownScript := preload("res://src/stream/server_town.gd")
const NpcSkills := preload("res://src/stream/npc_skills.gd")
const DIR := "user://test_npc_skills"
const DAY := 86400.0

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var town = TownScript.new()
	var clock: Array = [100.0 * DAY]
	town.game_seconds = func(): return clock[0]
	town.setup(DIR)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	var rec: Dictionary = {"id": "ns_npc3", "role": "worker"}
	NpcSkills.start(town, rec, rng, town.cfg["role_weights"]["worker"])
	var attrs: Dictionary = rec.get("attrs", {})
	check(attrs.size() == 6 and attrs.values().all(func(v): return int(v) >= 0 and int(v) <= 100), "six player attributes rolled at hire (%s)" % str(attrs))
	check((rec["skills"] as Dictionary).has("woodcutting") and (rec["skills"] as Dictionary).has("digging") and not (rec["skills"] as Dictionary).has("strength"), "worker skills are player records; strength is an attribute (%s)" % str((rec["skills"] as Dictionary).keys()))
	var wood: float = NpcSkills.level(town, rec, "woodcutting")
	check(wood >= 1.0 and wood <= 24.5, "a hire starts at most at 24 in his trade (R-SKILLS) (%.1f)" % wood)

	var old: Dictionary = {"id": "ns_npc2", "role": "planner", "skills": {"mapping": 75, "building": 70, "trading": 60, "charisma": 55}}
	NpcSkills.records(town, old)
	check(old["skills"] is Dictionary and (old["skills"] as Dictionary).has("mapping") and (old["skills"] as Dictionary).has("crafting") and not (old["skills"] as Dictionary).has("trading")
		and not (old["skills"] as Dictionary).has("charisma") and old.has("attrs"), "an old save's numbers move once: building -> crafting, trading and charisma dropped, attributes rolled (%s)" % str(old["skills"]))
	check(absf(NpcSkills.level(town, old, "mapping") - 24.0) < 0.6, "an old 75 starts at the use cap 24 (%.1f)" % NpcSkills.level(town, old, "mapping"))

	var fast: float = NpcSkills.factor(town, rec, "log")
	check(fast >= 0.25 and fast <= 4.0 and is_equal_approx(NpcSkills.factor(town, rec, "build"), 1.0), "felling is a speed action (%.2f); building is not (1.0)" % fast)
	var before: float = NpcSkills.level(town, rec, "woodcutting")
	var gained: float = 0.0

	for _n in 50:
		gained += NpcSkills.practice_skill(town, rec, "woodcutting", 1.0, clock[0])

	check(gained > 0.0 and NpcSkills.level(town, rec, "woodcutting") > before, "felling practice raises Woodcutting (%.1f -> %.1f)" % [before, NpcSkills.level(town, rec, "woodcutting")])
	var day_gain: float = float(rec["skills"]["woodcutting"].get("dgain", 0.0))
	check(day_gain <= float(NpcSkills.web()["system"]["day_cap_units"]) + 0.01, "the player day cap holds (%.0f units today)" % day_gain)

	var raw_before: float = NpcSkills.SkillWeb.raw_value(NpcSkills.web(), "woodcutting", rec["skills"]["woodcutting"])

	for d in 60:
		clock[0] += DAY

		for _n in 200:
			NpcSkills.practice_skill(town, rec, "woodcutting", 1.0, clock[0])

	var raw: float = NpcSkills.SkillWeb.raw_value(NpcSkills.web(), "woodcutting", rec["skills"]["woodcutting"])
	var use_cap: float = float(NpcSkills.SkillWeb.cap_of(NpcSkills.web(), "woodcutting", rec["skills"]))
	check(raw >= minf(raw_before + 0.5, use_cap - 0.01), "60 days of felling raise his own value (%.2f -> %.2f), or take it to the cap (review #3121)" % [raw_before, raw])
	check(raw <= use_cap + 0.01 and use_cap <= 25.0, "use alone stops at the player's class top (own value %.2f, cap %.0f; the working value adds the parents' bonus, as a player's): a trainer opens the next class" % [raw, use_cap])
	var job: Dictionary = {"kind": "log", "workers": ["ns_npc3", "ns_npc9"]}
	town.staff["ns_npc3"] = rec
	NpcSkills.practice_step(town, job)
	NpcSkills.practice_step(town, job)
	check(int(job.get("skill_turn", 0)) == 2, "each step goes to the next hand in turn")
	print("test_npc_skills: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
