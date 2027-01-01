extends RefCounted

# Town NPC needs (Dave 26 Dec 2026: "all npcs need food, shelter, socializing/companionship and a sense of purpose"; NPC_NEEDS_PLAN 3.2, N4).
# Five needs, 0 to 100 (100 = met): food, rest, social, purpose and security (money). Saved on the staff record ("needs") with the game time
# of the last look; each look moves them by what the NPC did since (its plan: asleep, eating, seated, at work), at most needs.json clamp_h
# hours, so a restart or a clock jump never empties them. Needs change choices and talk only: they never hurt, kill or slow work (R-CORE-NO-DEATH
# reading). Read by npc_brain.gd (the Situation) and the talk. Numbers: data/npcs/needs.json (thread picks).

const Friends := preload("res://src/stream/npc_friends.gd")
const PATH := "res://data/npcs/needs.json"
const NAMES := ["food", "rest", "social", "purpose", "security"]

static var _cfg: Dictionary = {}


static func cfg() -> Dictionary:
	if _cfg.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_cfg = parsed if parsed is Dictionary else {"start": {}, "fall": {}, "fill": {}}

	return _cfg


# The saved needs, started from needs.json start the first time.
static func of(rec: Dictionary) -> Dictionary:
	if not rec.get("needs") is Dictionary:
		var start: Dictionary = cfg().get("start", {})
		rec["needs"] = {"food": float(start.get("food", 80)), "rest": float(start.get("rest", 80)), "social": float(start.get("social", 60)), "purpose": float(start.get("purpose", 60))}

	return rec["needs"]


# The bed he sleeps in: his own house, the inn once it stands, else his camp bedroll.
static func _bed(town, rec: Dictionary) -> String:
	if rec.has("house"):
		return "house"

	return "inn" if str(town.town_of(str(rec.get("town", ""))).get("inn", {}).get("state", "")) == "built" else "camp"


# One look at an NPC's plan (ServerTown.plan): the needs since the last look. out: the plan ({"sleep"}, {"sit"}, {"work"}, {"goal"}).
static func observe(town, rec: Dictionary, out: Dictionary) -> void:
	if rec.is_empty():
		return

	var n: Dictionary = of(rec)
	var now_s: float = town._now()
	var c: Dictionary = cfg()
	var dt_h: float = clampf((now_s - float(n.get("t", now_s))) / 3600.0, 0.0, float(c.get("clamp_h", 0.25)))
	n["t"] = now_s

	if dt_h <= 0.0:
		return

	var fall: Dictionary = c.get("fall", {})
	var fill: Dictionary = c.get("fill", {})
	var asleep: bool = bool(out.get("sleep", false))
	var working: bool = bool(out.get("work", false)) and not bool(out.get("sit", false))
	var seated: bool = bool(out.get("sit", false)) and not working
	var on_job: bool = working or (not asleep and not seated and town.has_method("on_shift") and bool(town.on_shift(now_s, town.town_of(str(rec.get("town", ""))))))   # on shift, walking or at his post
	n["food"] = float(n["food"]) - float(fall.get("food_work" if working else "food_rest", 3.0)) * dt_h

	if asleep:
		n["rest"] = float(n["rest"]) + float(fill.get("sleep", 12.0)) * float(c.get("beds", {}).get(_bed(town, rec), 1.0)) * dt_h
	else:
		n["rest"] = float(n["rest"]) - float(fall.get("rest_awake", 4.0)) * dt_h
		n["purpose"] = float(n["purpose"]) - float(fall.get("purpose", 2.0)) * dt_h + (float(fill.get("work_h", 3.0)) * dt_h if on_job else 0.0)   # on the job: pride (Lane A 6908271a: Tom, Pax and the innkeeper take no work steps, purpose fell to 0)

	n["social"] = float(n["social"]) + (float(fill.get("seat_social", 15.0)) if seated else -float(fall.get("social", 3.0))) * dt_h
	var meal: String = town._meal_now(rec, now_s)
	var meal_key: String = "%d:%s" % [town._day(now_s), meal]

	var shared: bool = meal != "" and seated and str(n.get("ate", "")) != meal_key and preload("res://src/stream/town_food.gd").fed(town, rec)   # food plan F1: a seat fills the need only when the day's meals were served

	if shared:
		n["ate"] = meal_key   # one meal fills once
		n["food"] = float(n["food"]) + float(fill.get("meal", 60.0))
		n["social"] = float(n["social"]) + float(fill.get("meal_social", 10.0))

	Friends.fade(rec, town._day(now_s))   # N7: liking fades a day with no contact
	preload("res://src/stream/npc_player_friends.gd").town_hint(town, rec)   # first-hour cure 1: the manager, near a new player

	if seated or (bool(out.get("at_fire", false)) and not working):   # PR-C: at the fire with no bench yet (after the hall) counts too
		Friends.seated(town, rec, dt_h, shared)   # N7: liking rises with the others seated at the same place
		preload("res://src/stream/npc_player_friends.gd").company(town, rec, dt_h)   # PR-C E5: and with the players seated beside him
		preload("res://src/stream/npc_dice.gd").ask(preload("res://src/stream/npc_dice.gd").rule_data(), town, rec)   # PR-D E3: once an evening, a game to a seated player near him

	for k in ["food", "rest", "social", "purpose"]:
		n[k] = clampf(float(n[k]), 0.0, 100.0)


# A work step done (npc_skills.gd practice_step): a little pride.
static func on_step(rec: Dictionary) -> void:
	if rec.is_empty():
		return

	var n: Dictionary = of(rec)
	n["purpose"] = clampf(float(n["purpose"]) + float(cfg().get("fill", {}).get("step_points", 0.1)), 0.0, 100.0)


# Security: his account (or purse) against security_days of day_cost_copper (food and bed). 0 to 100.
static func security(rec: Dictionary) -> float:
	var c: Dictionary = cfg()
	var money: float = float(rec.get("account_copper", rec.get("purse", 0)))
	return clampf(100.0 * money / maxf(float(c.get("day_cost_copper", 21)) * float(c.get("security_days", 3.0)), 1.0), 0.0, 100.0)


# All five needs, rounded (the Situation's "needs").
static func all_of(rec: Dictionary) -> Dictionary:
	var n: Dictionary = of(rec)
	var out: Dictionary = {}

	for k in ["food", "rest", "social", "purpose"]:
		out[k] = int(round(float(n[k])))

	out["security"] = int(round(security(rec)))
	return out


# Mood: the mean of the five needs, 0 to 100.
static func mood(rec: Dictionary) -> int:
	var a: Dictionary = all_of(rec)
	var sum: float = 0.0

	for k in NAMES:
		sum += float(a[k])

	return int(round(sum / float(NAMES.size())))


# The lowest need under its low line, or "" when all are above.
static func lowest(rec: Dictionary) -> String:
	var a: Dictionary = all_of(rec)
	var low: Dictionary = cfg().get("low", {})
	var worst: String = ""

	for k in NAMES:
		if float(a[k]) < float(low.get(k, 30)) and (worst == "" or float(a[k]) < float(a[worst])):
			worst = k

	return worst


# "How are you?": a word for his lowest need, else content (talk; the dialogue owner wires the choice).
static func how_are_you(rec: Dictionary, town = null) -> String:
	var words: Dictionary = cfg().get("words", {})
	var worst: String = lowest(rec)
	var best: Array = Friends.friends(town, rec) if town != null else []   # N7: he names his best friend
	return str(words.get(worst if worst != "" else "fine", "Content")) + "." + ((" I keep company with %s." % str(best[0]["name"])) if not best.is_empty() else "")
