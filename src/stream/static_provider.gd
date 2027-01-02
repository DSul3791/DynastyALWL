extends "res://src/stream/dialogue_provider.gd"

# Answers from data/npcs/dialogue/<npc>.json: barks and trees of nodes {text, choices, effects, end} with conditions on the
# player's flags with this NPC, the hour and the pack. No randomness except picking one of several texts, never one shown within
# the last five (ctx.recent). Everything it returns is data the server then applies.

const VOICE_RECENT := 5
const Trainers := preload("res://src/shared/trainers.gd")

var trees: Dictionary = {}    # npc id -> parsed file
var role_pools: Dictionary = {}   # role -> bark kind -> lines
var roles: Dictionary = {}        # npc id -> role
var trainers: Dictionary = {}     # npc id -> its trainer row (Trainers.by_npc): type, title, level, skills, cost


func load_dir(path: String = "res://data/npcs/dialogue") -> void:
	trees.clear()
	load_roles()

	for file in DirAccess.get_files_at(path):
		if file.ends_with(".json"):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path + "/" + file))

			if typeof(parsed) == TYPE_DICTIONARY and str(parsed.get("npc", "")) != "":
				trees[str(parsed["npc"])] = parsed

	_add_lessons(Trainers.load_cfg())


# Each trainer's lessons from data/npcs/trainers.json (R-SKILLS-TRAINERS): a "lessons" node with one choice per skill of its type, shown only when
# that lesson can be given now (can_train), and a "teach_<skill>" node that gives it. The NPC's own file asks for them (condition trainer).
# shortcut: the talk panel shows 9 answers; a type of 9 or more skills all ready at once would hide the last; revisit if a type grows that big.
func _add_lessons(cfg: Dictionary) -> void:
	trainers = Trainers.by_npc(cfg)
	var skills: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/skills.json"))
	var defs: Dictionary = skills.get("skills", {}) if typeof(skills) == TYPE_DICTIONARY else {}

	for npc_id in trainers:
		if not trees.has(npc_id):
			continue

		var t: Dictionary = trainers[npc_id]
		var nodes: Dictionary = trees[npc_id]["nodes"]
		var lessons: Array = []

		for skill in t["skills"]:
			var args: Array = [str(skill), int(t["level"])] + ([t["cost_id"], int(t["cost_n"])] if str(t["cost_id"]) != "" else [])
			lessons.append({"text": str(defs.get(str(skill), {}).get("name", skill)) + ".", "goto": "teach_" + str(skill), "if": {"can_train": args}})
			nodes["teach_" + str(skill)] = {"text": t["teach_line"], "effects": [{"train_skill": args}], "choices": [{"text": "Thank you.", "goto": "bye"}]}

		lessons.append({"text": "Never mind.", "goto": t["back"] if str(t["back"]) != "" else "bye"})
		nodes["lessons"] = {"text": str(cfg.get("ask_line", "What shall I teach you?")), "choices": lessons}


# Role pools (data/npcs/role_barks.json) and each NPC's role (data/npcs/npcs.json) for the barks a dialogue file does not have.
func load_roles() -> void:
	var pools: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/role_barks.json"))
	role_pools = pools.get("roles", {}) if typeof(pools) == TYPE_DICTIONARY else {}
	var npc_cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/npcs.json"))
	roles.clear()

	if typeof(npc_cfg) == TYPE_DICTIONARY:
		for npc in npc_cfg.get("npcs", []):
			roles[str(npc.get("id", ""))] = str(npc.get("role", ""))


func has_npc(npc_id: String) -> bool:
	return trees.has(npc_id)


func test(cond: Dictionary, ctx: Dictionary) -> bool:
	var flags: Dictionary = ctx.get("flags", {})

	for key in cond:
		var want: Variant = cond[key]

		if key == "flag":
			for f in (want if typeof(want) == TYPE_ARRAY else [want]):
				if not flags.has(str(f)):
					return false
		elif key == "flag_not":
			for f in (want if typeof(want) == TYPE_ARRAY else [want]):
				if flags.has(str(f)):
					return false
		elif key == "hour_between":
			var h: float = float(ctx.get("hour", 12.0))
			var a: float = float(want[0])
			var b: float = float(want[1])

			if not ((h >= a and h < b) if a <= b else (h >= a or h < b)):
				return false
		elif key == "has_item":
			var has: Callable = ctx.get("has_item", Callable())

			if not has.is_valid() or not bool(has.call(str(want[0]), int(want[1]))):
				return false
		elif key == "min_rep":
			if int(ctx.get("rep", 0)) < int(want):
				return false
		elif key == "amends_owed":   # true: the player owes this NPC's town amends (G7 slice 3, town_standing.gd); false: owes none
			var owes: Callable = ctx.get("amends_owed", Callable())

			if (owes.is_valid() and bool(owes.call())) != bool(want):
				return false
		elif key == "coins_at_least":   # the player's purse is worth this much copper or more (first-hour cure 8: the town hire choice)
			var coins: Callable = ctx.get("coins", Callable())

			if not coins.is_valid() or int(coins.call()) < int(want):
				return false
		elif key == "inn_seated":   # true: this townsperson holds an inn seat now, so a table game can start (first-hour cure 11; inn_cards.seated)
			var seat: Callable = ctx.get("inn_seated", Callable())

			if (seat.is_valid() and bool(seat.call())) != bool(want):
				return false
		elif key == "friend_gift_ready":   # true: this Friend has a gift for the player today (G7 slice 4, town_standing.gd gift_ready)
			var ready: Callable = ctx.get("friend_gift_ready", Callable())

			if (ready.is_valid() and bool(ready.call())) != bool(want):
				return false
		elif key == "admin":   # true: the player's key is a server admin (admin.json): Tom's ledger and work list (town_admin_talk.gd, Dave 24 Dec 2026)
			var is_admin: Callable = ctx.get("admin", Callable())

			if (is_admin.is_valid() and bool(is_admin.call())) != bool(want):
				return false
		elif key == "rank":
			var reached: Callable = ctx.get("rank_reached", Callable())

			if not reached.is_valid() or not bool(reached.call(str(want))):
				return false
		elif key == "not_ready":   # [skill, max_level]: a trainer's lesson the player has not earned yet (Dave 3 Dec 2026: "you must reach 24")
			var early: Callable = ctx.get("not_ready", Callable())

			if not early.is_valid() or not bool(early.call(str(want[0]), int(want[1]))):
				return false
		elif key == "trainer":   # "ready": a lesson of this NPC's type can be given now; "not_ready": none can, and one waits on the player reaching 24, 49 or 74
			var state: Callable = ctx.get("trainer", Callable())

			if not state.is_valid() or str(state.call()) != str(want):
				return false
		elif key == "napping":   # a talking dragon asleep in the open (Dave 11 Dec 2026: the Gold talks mostly when found napping)
			if bool(ctx.get("napping", false)) != bool(want):
				return false
		elif key == "can_train":
			var can: Callable = ctx.get("can_train", Callable())

			if not can.is_valid() or not bool(can.call(str(want[0]), int(want[1]), str(want[2]) if want.size() > 3 else "", int(want[3]) if want.size() > 3 else 0)):
				return false
		else:
			return false   # an unknown condition never holds (the validator rejects it)

	return true


func _pick(options: Array, ctx: Dictionary) -> String:
	var recent: Array = ctx.get("recent", [])
	var fresh: Array = []

	for o in options:
		if not recent.has(hash(str(o))):
			fresh.append(str(o))

	var pool: Array = fresh if not fresh.is_empty() else options
	var text: String = str(pool[randi() % pool.size()])   # luck-exempt: which wording of a line, no outcome
	recent.append(hash(text))

	while recent.size() > VOICE_RECENT:
		recent.pop_front()

	ctx["recent"] = recent
	return text


func bark(npc_id: String, kind: String, ctx: Dictionary) -> String:
	# A rank-specific bark (greeting_friend) is preferred once the player has earned the rank: from the NPC's own file, its role pool or the
	# default pool, before any plain kind (G7 slice 2: a Disliked or Hated player gets the default pool's cold greeting from everyone).
	var pools: Array = [trees.get(npc_id, {}).get("barks", {}), role_pools.get(str(roles.get(npc_id, "")), {}), role_pools.get("default", {})]
	var rank_kind: String = "%s_%s" % [kind, str(ctx.get("rank", "")).to_lower()]

	for want in [rank_kind, kind]:
		for pool in pools:
			var options: Array = (pool as Dictionary).get(want, [])

			if not options.is_empty():
				return _pick(options, ctx)

	return ""


func _line(npc_id: String, node_id: String, ctx: Dictionary) -> Dictionary:
	var tree: Dictionary = trees.get(npc_id, {})
	var node: Dictionary = tree.get("nodes", {}).get(node_id, {})

	if node.is_empty():
		return {}

	var raw: Variant = node.get("text", "")
	var text: String = ""

	if typeof(raw) == TYPE_ARRAY:
		text = _pick(raw, ctx)
	elif str(raw).begins_with("$"):
		text = bark(npc_id, str(raw).substr(1), ctx)
	else:
		text = str(raw)

	var choices: Array = []
	var map: Array = []

	for c in node.get("choices", []):
		if c.has("if") and not test(c["if"], ctx):
			continue

		choices.append(str(c.get("text", "")))
		map.append(str(c.get("goto", "end")))

	var ends: bool = bool(node.get("end", false)) or choices.is_empty()
	return {"text": text, "source": "static", "voice_id": str(tree.get("voice", npc_id)), "choices": choices, "map": map, "node": node_id, "end": ends, "effects": node.get("effects", [])}


func open(npc_id: String, ctx: Dictionary) -> Dictionary:
	var tree: Dictionary = trees.get(npc_id, {})

	for root in tree.get("roots", []):
		if not root.has("if") or test(root["if"], ctx):
			return _line(npc_id, str(root["node"]), ctx)

	return {}


func choose(npc_id: String, node: String, choice: int, map: Array, ctx: Dictionary) -> Dictionary:
	if choice < 0 or choice >= map.size() or str(map[choice]) == "end":
		return {}

	if not _still_open(npc_id, node, str(map[choice]), ctx):
		return {}   # its condition no longer holds (the firewood was dropped or sold while the talk stood open): the talk ends, nothing is paid for goods not there

	return _line(npc_id, str(map[choice]), ctx)


# Whether a choice leading to `goto` on node `node_id` is still offered now: a choice's `if` is checked again when it is picked, not only when
# the line was shown (a reward for goods the player no longer holds was paid otherwise). The node's own effects have been applied by then, so a
# node must not offer a choice whose condition its own effects turn false (a set_flag X beside an if flag_not X): it would be refused when picked.
func _still_open(npc_id: String, node_id: String, goto: String, ctx: Dictionary) -> bool:
	var node: Dictionary = trees.get(npc_id, {}).get("nodes", {}).get(node_id, {})

	if node.is_empty():
		return true   # a line this provider did not write (another provider's): nothing to check here

	for c in node.get("choices", []):
		if str(c.get("goto", "end")) == goto and (not c.has("if") or test(c["if"], ctx)):
			return true

	return false
