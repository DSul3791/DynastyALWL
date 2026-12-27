extends RefCounted

# N5b (NPC_NEEDS_PLAN N5): the brain drives free time. Off shift, in an evening or a day-off block, the decision step (npc_brain.gd) picks
# the activity from his needs: company (a seat at the inn or the fire) or an early bed. R0 (town_free_time.gd, his traits) still picks the
# place for company. The same block always gives the same pick (kept on rec.brain: block, pick, mood), so a frame never changes his mind.
# The Situation and reply are format v1, so an LLM can later answer in RuleBrain's place (the reply goes through Brain.validate).

const Brain := preload("res://src/stream/npc_brain.gd")
const Needs := preload("res://src/stream/npc_needs.gd")
const Friends := preload("res://src/stream/npc_friends.gd")


# "inn", "fire" or "bed" for this block. place: R0's pick for company (inn or fire).
static func pick(town, rec: Dictionary, block: String, place: String, hour: float) -> String:
	if block.ends_with(":day"):
		block += ":%d" % floori(hour / 2.0)   # a day off asks again every 2 game h (review 6908271a: a tired worker slept all daylight)

	var held: Dictionary = rec.get("brain", {}) if rec.get("brain") is Dictionary else {}

	if str(held.get("block", "")) == block:
		return str(held.get("pick", place))

	var sit: Dictionary = situation(town, rec, place, hour, block)
	var reply: Dictionary = Brain.rule_choose(sit)
	var verb: String = ""

	for o in sit["options"]:
		if str(o["id"]) == str(reply.get("pick", "")):
			verb = str(o["verb"])

	var out: String = "bed" if verb == "sleep" else place
	rec["brain"] = {"block": block, "pick": out, "mood": str(reply.get("mood", "content"))}
	return out


# The Situation v1 for his free time: company at R0's place, an early bed, or a short rest where he stands.
static func situation(town, rec: Dictionary, place: String, hour: float, block: String = "") -> Dictionary:
	var opts: Array = Brain.options_for({"shift": false, "seat": place, "friend_at_seat": Friends.at_place(town, rec, block, place) if town != null else "", "bed": {"house": "own house", "inn": "inn bed"}.get(Needs._bed(town, rec), "bedroll") if town != null else "bedroll"})
	var fr: Array = (Friends.friends(town, rec) if town != null else []).map(func(f): return {"name": f["name"], "job": str(town.staff[f["id"]].get("role", "")), "near": false})
	return Brain.situation(rec, str(rec.get("role", "")), Needs.all_of(rec), {}, fr, {"day": 0, "hour": snappedf(hour, 0.1), "shift": false}, opts)
