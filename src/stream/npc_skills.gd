extends RefCounted

# Town NPC skills and attributes like a player's (Dave 26 Dec 2026: "they all should have skills just like players and they should level up
# those skills through use just like players. they also have randomly rolled attributes"; NPC_NEEDS_PLAN 3.12, N3). The player skill code
# (src/shared/skill_web.gd): records on the staff record ("skills", player records), the same gain, day cap, decay and caps (R-SKILLS: use
# alone reaches 24, a trainer is needed past it). Each work step practises its order kind's skills.json action (town.json npc_skills.actions);
# a "speed" action's factor speeds the hand (ServerTown._speed). The six player attributes are rolled at hire (20 to 80, with the role
# weights) and kept for the later LLM (personality) and the skill math. Static funcs on the town.

const SkillWeb := preload("res://src/shared/skill_web.gd")
const Attributes := preload("res://src/shared/attributes.gd")
const NpcNeeds := preload("res://src/stream/npc_needs.gd")

static var _web: Dictionary = {}


static func web() -> Dictionary:
	if _web.is_empty():
		_web = SkillWeb.config()

	return _web


static func _cfg(town) -> Dictionary:
	return town.cfg.get("npc_skills", {})


# One attribute roll: the town's creation roll (two 20-80 rolls averaged) plus the role weight. Luck-exempt: the creation roll of a town NPC.
static func _roll(rng: RandomNumberGenerator, weight: int) -> int:
	return clampi(int(round((rng.randf_range(20.0, 80.0) + rng.randf_range(20.0, 80.0)) * 0.5)) + weight, Attributes.MIN, Attributes.MAX)


# A new hire's attributes and skill records from the role weights (town.json role_weights[role].skills). A weight key that is an attribute
# (strength, charisma) raises that attribute; a mapped key (npc_skills.map: building -> crafting) trains the skill it names; a key that is
# neither (trading) is dropped. Start level: the old roll x start_share, at most start_max (R-SKILLS: 24 by use).
static func start(town, rec: Dictionary, rng: RandomNumberGenerator, weights: Dictionary) -> void:
	var c: Dictionary = _cfg(town)
	var w: Dictionary = weights.get("skills", {})
	var attrs: Dictionary = {}

	for a in web().get("traits", []):
		attrs[str(a)] = _roll(rng, int(w.get(str(a), 0)))

	rec["attrs"] = attrs
	var skills: Dictionary = {}

	for key in w:
		var skill: String = str(c.get("map", {}).get(str(key), key))

		if web().get("skills", {}).has(skill):
			skills[skill] = _record(town, skill, float(_roll(rng, int(w[key]))))

	rec["skills"] = skills


# A record at the start level for an old 0-100 roll (start_share, at most start_max, at least 1).
static func _record(town, skill: String, old_roll: float) -> Dictionary:
	var c: Dictionary = _cfg(town)
	var value: float = clampf(old_roll * float(c.get("start_share", 0.4)), 1.0, float(c.get("start_max", 24)))
	return {"p": SkillWeb.units_for(web(), skill, value)}


# The staff record's skill records, in the player shape. A record saved before N3 (plain numbers, old keys) is moved once: numbers become
# records at the start level, mapped keys move, attribute keys and unknown keys are dropped; missing attributes are rolled from the id.
static func records(town, rec: Dictionary) -> Dictionary:
	var skills: Dictionary = rec.get("skills", {})

	if not rec.has("attrs"):
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = hash([str(rec.get("id", "")), "attrs"])
		var attrs: Dictionary = {}

		for a in web().get("traits", []):
			attrs[str(a)] = _roll(rng, int(town.cfg.get("role_weights", {}).get(str(rec.get("role", "")), {}).get("skills", {}).get(str(a), 0)))

		rec["attrs"] = attrs

	if skills.values().all(func(v): return v is Dictionary):
		rec["skills"] = skills
		return skills

	var moved: Dictionary = {}

	for key in skills:
		var skill: String = str(_cfg(town).get("map", {}).get(str(key), key))

		if not web().get("skills", {}).has(skill):
			continue

		moved[skill] = skills[key] if skills[key] is Dictionary else _record(town, skill, float(skills[key]))

	rec["skills"] = moved
	return moved


# The working level of a skill (1 to 100), as a player's.
static func level(town, rec: Dictionary, skill: String) -> float:
	return SkillWeb.working(web(), skill, records(town, rec))


# The speed factor for one order kind: its action's skill factor when the action's effect is "speed" (clamped 0.25 to 4, as a player's
# skill_factor), else 1.
static func factor(town, rec: Dictionary, kind: String) -> float:
	var action: Dictionary = web().get("actions", {}).get(str(_cfg(town).get("actions", {}).get(kind, "")), {})

	if rec.is_empty() or str(action.get("effect", "")) != "speed":
		return 1.0

	var skill: String = str(action.get("skill", ""))
	return clampf(SkillWeb.factor(web(), skill, level(town, rec, skill), rec.get("attrs", {})), 0.25, 4.0)


# One practice of a skill (a player's practice without the cooldown: the day cap is the limit). Returns the units gained.
static func practice_skill(town, rec: Dictionary, skill: String, difficulty: float, now_s: float) -> float:
	var records_of: Dictionary = records(town, rec)
	var trains: String = SkillWeb.trainable(web(), skill, records_of)

	if trains == "":
		return 0.0

	return SkillWeb.practice(web(), trains, rec.get("attrs", {}), records_of, difficulty, now_s)


# One work step of an order: one of its hands at the spot practises the kind's action (each step to the next hand in turn, so each hand
# practises his own share of the steps).
static func practice_step(town, job: Dictionary) -> void:
	var action_name: String = str(_cfg(town).get("actions", {}).get(str(job.get("kind", "")), ""))
	var workers: Array = job.get("workers", [])

	if action_name == "" or workers.is_empty():
		return

	var turn: int = int(job.get("skill_turn", 0))
	job["skill_turn"] = turn + 1
	var rec: Dictionary = town.staff.get(str(workers[turn % workers.size()]), {})
	var action: Dictionary = web().get("actions", {}).get(action_name, {})

	if rec.is_empty() or not town._at_work(rec, job):
		return

	NpcNeeds.on_step(rec)   # a work step: a little pride (purpose)
	practice_skill(town, rec, str(action.get("skill", "")), float(action.get("difficulty", 1.0)), town._now())
