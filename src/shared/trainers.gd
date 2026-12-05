extends RefCounted

# Skill trainers by type and rank (Dave 5 Dec 2026, R-SKILLS-TRAINERS): data/npcs/trainers.json read once. Client-safe (JSON only): the server's
# static provider makes each trainer's lesson nodes from it, the Journal and character screen say who teaches a skill.

const PATH := "res://data/npcs/trainers.json"


static func load_cfg(path: String = PATH) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


# npc id -> {type, title (the rank's name for that type), level (trainings it teaches through), skills, cost_id, cost_n, back, teach_line}.
static func by_npc(cfg: Dictionary) -> Dictionary:
	var levels: Dictionary = {}
	var out: Dictionary = {}

	for i in cfg.get("ranks", []).size():
		levels[str(cfg["ranks"][i].get("id", ""))] = i

	for npc in cfg.get("npcs", {}):
		var row: Dictionary = cfg["npcs"][npc]
		var type: Dictionary = cfg.get("types", {}).get(str(row.get("type", "")), {})
		var rank: int = int(levels.get(str(row.get("rank", "")), -1))

		if type.is_empty() or rank < 0:
			continue

		var cost: Array = row.get("cost", [])
		out[str(npc)] = {"type": str(row["type"]), "title": str(type.get("names", [])[rank]) if rank < type.get("names", []).size() else "",
			"level": int(cfg["ranks"][rank].get("level", rank + 1)), "skills": type.get("skills", []), "cost_id": str(cost[0]) if cost.size() > 1 else "",
			"cost_n": int(cost[1]) if cost.size() > 1 else 0, "back": str(row.get("back", "")), "teach_line": str(type.get("teach_line", ""))}

	return out


# What is wrong with the file against skills.json (empty when nothing). A taught skill must exist and sit in one type only; a general skill
# (no parents) with skills under it is never taught, and no taught skill has a skill under it that another type teaches, because a training
# lifts the whole family (SKILL_TRAINING.md) and would skip that type's trainers.
static func problems(cfg: Dictionary, skills_cfg: Dictionary) -> Array:
	var skills: Dictionary = skills_cfg.get("skills", {})
	var owner: Dictionary = {}
	var out: Array = []

	for t in cfg.get("types", {}):
		var type: Dictionary = cfg["types"][t]

		if type.get("names", []).size() != cfg.get("ranks", []).size():
			out.append("%s has a name for each rank" % t)

		for s in type.get("skills", []):
			if not skills.has(str(s)):
				out.append("%s teaches %s, not in skills.json" % [t, s])
			elif owner.has(str(s)):
				out.append("%s is taught by %s and %s" % [s, owner[s], t])
			else:
				owner[str(s)] = str(t)

	for s in owner:
		if (skills[s].get("parents", {}) as Dictionary).is_empty() and not _children(skills, s).is_empty():
			out.append("%s is a general skill (rises by use), not taught" % s)

		for d in _descendants(skills, s):
			if owner.has(d) and owner[d] != owner[s]:
				out.append("%s (%s) lifts %s, which %s teaches" % [s, owner[s], d, owner[d]])

	for i in cfg.get("ranks", []).size():
		if int(cfg["ranks"][i].get("level", 0)) != i + 1:
			out.append("rank %d teaches through training %d" % [i, i + 1])

	for npc in cfg.get("npcs", {}):
		var row: Dictionary = cfg["npcs"][npc]

		if not cfg.get("types", {}).has(str(row.get("type", ""))) or not by_npc(cfg).has(str(npc)):
			out.append("%s has a known type and rank" % npc)

	return out


static func _children(skills: Dictionary, skill: String) -> Array:
	var out: Array = []

	for k in skills:
		if (skills[k].get("parents", {}) as Dictionary).has(skill):
			out.append(str(k))

	return out


static func _descendants(skills: Dictionary, skill: String) -> Array:
	var out: Array = []
	var queue: Array = _children(skills, skill)

	while not queue.is_empty():
		var s: String = queue.pop_back()

		if not out.has(s):
			out.append(s)
			queue.append_array(_children(skills, s))

	return out
