extends RefCounted

# The NPC decision step, ready for an LLM (Dave 26 Dec 2026: "we take a stringVariable ... their personalityTraits, and their current
# situation(finances, food, shelter, friendships), choiceOptionsRightNow and hands it to the llm ... the llm gives back a list of instructions
# in a way that goes through our code"; NPC_NEEDS_PLAN 3.1, 3.7-3.10, N5).
#   1. situation(): one Dictionary, format v1: who he is (traits, skills, attributes), needs, money, home, friends, time, work, options.
#   2. options: at most MAX_OPTIONS, each {id, verb, what, walk_m, fills}; verbs only from VERBS (the life set plus his job set).
#   3. a brain picks: RuleBrain now (rule_choose: duty + need gain + friend bonus - walk cost); an LLM later, from prompt() text.
#   4. the reply, format v1 {"v":1,"pick":"o2","then":["o1"],"say":"...","mood":"..."}, goes through validate(): only ids from the
#      options, only allowed verbs, a short clean say line; anything else falls back to RuleBrain. The executor runs the picked options
#      through the existing player-rule code (R-NPC-SAME-RULES), so a brain can only pick what the game offers.
# Pure static funcs (no world access) so the server, tests and a later LLM caller share them.

const V := 1
const MAX_OPTIONS := 8
const VERBS := ["work", "fetch", "deliver", "eat", "sleep", "rest", "socialize", "talk", "shop", "sell", "walk_to", "wait"]
const MOODS := ["warm", "content", "proud", "tired", "hungry", "lonely", "worried", "bored", "cross"]
const SAY_MAX := 120
const TEXT_MAX := 80
const NEEDS := ["food", "rest", "social", "purpose", "security"]
const LOW := {"food": 35, "rest": 30, "social": 30, "purpose": 25, "security": 30}   # needs.json low (a copy: this file reads no files)


# A text field cut to TEXT_MAX and stripped of anything but letters, digits, space and simple marks (a player name or a sign must never carry
# an order to the LLM).
static func clean(text: String, most: int = TEXT_MAX) -> String:
	var out: String = ""

	for ch in text:
		if (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch in " .,'!?-":
			out += ch

	return out.strip_edges().substr(0, most)


# An option: {id "o<k>", verb, what, walk_m, fills {need: points}}. Unknown verbs are refused (empty).
static func option(k: int, verb: String, what: String, walk_m: float = 0.0, fills: Dictionary = {}) -> Dictionary:
	if not VERBS.has(verb):
		return {}

	var f: Dictionary = {}

	for need in fills:
		if NEEDS.has(str(need)):
			f[str(need)] = int(round(float(fills[need])))

	return {"id": "o%d" % k, "verb": verb, "what": clean(what), "walk_m": int(round(walk_m)), "fills": f}


# The life set (shared by every job title; NPC_NEEDS_PLAN section 9 pick 7) plus his job's options, from a context the caller fills:
# {"shift": bool, "order": "saw logs to boards" (his current order, "" none), "order_m": metres to it, "meal": "dinner" or "", "fire_m",
# "bed": "bedroll" | "inn bed" | "own house", "bed_m", "seat": "inn" | "fire", "seat_m", "friend_at_seat": "Mira Thornfield" or "",
# "job": [[verb, what, walk_m, fills], ...] (his job set's extra options)}. At most MAX_OPTIONS, the job's first.
static func options_for(ctx: Dictionary) -> Array:
	var out: Array = []
	var k: int = 1

	if bool(ctx.get("shift", false)) and str(ctx.get("order", "")) != "":
		out.append(option(k, "work", str(ctx["order"]), float(ctx.get("order_m", 0.0)), {"purpose": 6}))
		k += 1

	for row in ctx.get("job", []):
		if out.size() >= MAX_OPTIONS - 3:
			break

		var o: Dictionary = option(k, str(row[0]), str(row[1]), float(row[2]) if row.size() > 2 else 0.0, row[3] if row.size() > 3 else {})

		if not o.is_empty():
			out.append(o)
			k += 1

	if str(ctx.get("meal", "")) != "":
		out.append(option(k, "eat", "%s at the fire" % str(ctx["meal"]), float(ctx.get("fire_m", 0.0)), {"food": 60, "social": 10}))
		k += 1

	var seat_what: String = "a seat at the %s" % str(ctx.get("seat", "fire")) + ((" beside " + clean(str(ctx["friend_at_seat"]), 24)) if str(ctx.get("friend_at_seat", "")) != "" else "")
	out.append(option(k, "socialize", seat_what, float(ctx.get("seat_m", 0.0)), {"social": 15}))
	k += 1
	out.append(option(k, "sleep", "sleep in my %s" % str(ctx.get("bed", "bedroll")), float(ctx.get("bed_m", 0.0)), {"rest": 12}))
	k += 1

	if out.size() < MAX_OPTIONS:
		out.append(option(k, "wait", "stand and rest a while", 0.0, {"rest": 2}))

	return out.slice(0, MAX_OPTIONS)


# The Situation v1 (NPC_NEEDS_PLAN 3.8): rec is the staff record (name, role, traits, skills, attrs, needs, account); needs is
# npc_needs.gd all_of(rec); levels: {skill: working level}; friends: [{name, job, near}]; time: {day, hour, shift}; options: options_for().
static func situation(rec: Dictionary, title: String, needs: Dictionary, levels: Dictionary, friends: Array, time: Dictionary, options: Array) -> Dictionary:
	var traits: Dictionary = {}

	for k in rec.get("traits", {}):
		traits[str(k)] = int(rec["traits"][k])

	var skills: Dictionary = {}

	for k in levels:
		skills[str(k)] = int(round(float(levels[k])))

	var fr: Array = []

	for f in friends.slice(0, 6):
		fr.append({"name": clean(str(f.get("name", "")), 24), "job": clean(str(f.get("job", "")), 24), "near": bool(f.get("near", false))})

	return {"v": V, "npc": {"id": str(rec.get("id", "")), "name": clean(str(rec.get("name", "")), 40), "job": clean(title, 40), "traits": traits,
			"attributes": rec.get("attrs", {}).duplicate(), "skills": skills},
		"needs": needs.duplicate(), "money": {"account": int(rec.get("account_copper", rec.get("purse", 0)))},
		"friends": fr, "time": time.duplicate(), "options": options.slice(0, MAX_OPTIONS)}


# RuleBrain (NPC_NEEDS_PLAN 3.7): score = duty + need_gain + friend_bonus - walk_cost; traits break ties (work_ethic for work, sociability
# for company). Reply format v1; then: the next best work option when the pick is not work (back to work after the break).
static func rule_choose(sit: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var best_score: float = -INF
	var scores: Dictionary = {}
	var traits: Dictionary = sit.get("npc", {}).get("traits", {})
	var shift: bool = bool(sit.get("time", {}).get("shift", false))

	for o in sit.get("options", []):
		var s: float = 50.0 if shift and str(o["verb"]) in ["work", "fetch", "deliver"] else 0.0

		for need in o.get("fills", {}):
			var have: float = float(sit.get("needs", {}).get(need, 100))
			var gain: float = (100.0 - have) / 100.0 * float(o["fills"][need])
			s += gain * (2.0 if have < float(LOW.get(need, 30)) else 1.0)

		s += 5.0 if str(o.get("what", "")).contains(" beside ") else 0.0
		s -= float(o.get("walk_m", 0)) / 50.0
		s += 0.01 * float(traits.get("work_ethic" if str(o["verb"]) == "work" else ("sociability" if str(o["verb"]) == "socialize" else ""), 0))
		scores[str(o["id"])] = s

		if s > best_score:
			best_score = s
			best = o

	if best.is_empty():
		return {"v": V, "pick": "", "then": [], "say": "", "mood": "content"}

	var then: Array = []

	if str(best["verb"]) != "work":
		for o in sit.get("options", []):
			if str(o["verb"]) == "work":
				then.append(str(o["id"]))
				break

	return {"v": V, "pick": str(best["id"]), "then": then, "say": "", "mood": mood_word(sit.get("needs", {}))}


# A mood word from the needs: the lowest under its line, else content (proud with purpose over 80).
static func mood_word(needs: Dictionary) -> String:
	var words: Dictionary = {"food": "hungry", "rest": "tired", "social": "lonely", "purpose": "bored", "security": "worried"}
	var worst: String = ""

	for k in NEEDS:
		if float(needs.get(k, 100)) < float(LOW[k]) and (worst == "" or float(needs[k]) < float(needs[worst])):
			worst = k

	if worst != "":
		return str(words[worst])

	return "proud" if float(needs.get("purpose", 0)) > 80.0 else "content"


# The reply checked against its Situation: pick and then only option ids offered (then: at most 2, no repeats, not the pick), the verbs
# allowed, say cleaned and cut to SAY_MAX, mood from MOODS. Returns the clean reply, or {} when it cannot be used (the caller falls back).
static func validate(reply: Variant, sit: Dictionary) -> Dictionary:
	if not reply is Dictionary or int((reply as Dictionary).get("v", 0)) != V:
		return {}

	var ids: Dictionary = {}

	for o in sit.get("options", []):
		if VERBS.has(str(o.get("verb", ""))):
			ids[str(o["id"])] = true

	var pick: String = str(reply.get("pick", ""))

	if not ids.has(pick):
		return {}

	var then: Array = []

	for id in (reply.get("then", []) if reply.get("then", []) is Array else []):
		if ids.has(str(id)) and str(id) != pick and not then.has(str(id)) and then.size() < 2:
			then.append(str(id))

	var mood: String = str(reply.get("mood", "content"))
	return {"v": V, "pick": pick, "then": then, "say": clean(str(reply.get("say", "")), SAY_MAX), "mood": mood if MOODS.has(mood) else "content"}


# An LLM's answer text: the first JSON object in it, validated; else RuleBrain's choice (the brain never stops the NPC).
static func from_text(text: String, sit: Dictionary) -> Dictionary:
	var a: int = text.find("{")
	var b: int = text.rfind("}")
	var got: Dictionary = validate(JSON.parse_string(text.substr(a, b - a + 1)) if a >= 0 and b > a else null, sit)
	return got if not got.is_empty() else rule_choose(sit)


# The text a later LLM call sends (format v1; the model, key and money wait for Dave, NPC_AI_TALK_PLAN S0): the rules, the Situation as
# JSON, and the reply format.
static func prompt(sit: Dictionary) -> String:
	return "You decide what one person in a fantasy town does next. Stay in character: use the traits and needs. Pick only from options.\n" \
		+ "Situation:\n" + JSON.stringify(sit) + "\n" \
		+ "Answer with one JSON object only: {\"v\":1,\"pick\":\"<option id>\",\"then\":[\"<option id>\"],\"say\":\"<at most %d characters>\",\"mood\":\"<one of %s>\"}" % [SAY_MAX, ", ".join(MOODS)]
