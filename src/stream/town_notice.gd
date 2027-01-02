extends RefCounted
# The town notice (town founding review F3, slice S3; plan TOWN_NOTICE_F3_PLAN.md in the project files, design/): one short text every
# player can read, of what the town does and needs. No ledger, no funds (the admin report keeps those).
#   Riverholt, a settlement.
#   Building now: the town hall (120 of 642 pieces).
#   Next: the inn.
#   Hamlet needs 10 residents (7).
#   Last callback: Tom called Bran back from the inn site: no progress in an hour (day 12, 9:00).
# Read at Tom and Pax ("What is the town working on?", effect {"board": "notice"} through town_board.gd effect) and on the job board's
# Notices page, after the news. Thread picks, open to Dave: the board's page, not E on the founding stone (no client change); the callback line only from
# today or yesterday.

const CHOICE := "What is the town working on?"
const FOOD_CHOICE := "How is the town's food?"   # Tom only, after the notice (food plan 3.15): TownHardTimes.tom_says


# The notice's lines for town t (town: ServerTown).
static func lines(town, t: Dictionary) -> Array:
	var out: Array = ["%s, a %s." % [str(t.get("name", "The town")), town.growth.stage_name(t)]] + ([preload("res://src/stream/town_fire_evening.gd").notice_line(town, t)] if preload("res://src/stream/town_fire_evening.gd").notice_line(town, t) != "" else [])   # Tom's "Today in town" (NPC thread TEMP, PR-B)
	var builds: Array = []
	var first: Dictionary = {}

	for job in t.get("jobs", []):
		if str(job.get("state", "open")) == "done":
			continue

		if str(job.get("kind", "")) == "build":
			builds.append(job)

		if first.is_empty() or _prio(job) < _prio(first):
			first = job

	builds.sort_custom(func(x, y): return _stuck(town, x) < _stuck(town, y) or (_stuck(town, x) == _stuck(town, y) and _prio(x) < _prio(y)))   # a parked or held building after the ones going up

	if not builds.is_empty():
		out.append("%s: %s%s." % ["Building paused" if _stuck(town, builds[0]) == 1 else "Building now", _name(builds[0]), _pieces(builds[0])])   # every building parked or held: said so

		if builds.size() > 1:
			out.append("Next: %s." % _name(builds[1]))
	elif not first.is_empty():
		out.append("Work now: %s." % _name(first))
	else:
		out.append("Work now: the town's first orders.")

	var short: String = town.growth.short_of(t)

	if short != "" and short != "the last stage":
		out.append(short.left(1).to_upper() + short.substr(1) + ".")   # "Hamlet needs 10 residents (7)."

	out.append_array(preload("res://src/stream/town_reserve.gd").lines(town, t))   # "Reserve 40% full." (food plan F3)

	var checks: Array = t.get("checks", [])

	if not checks.is_empty():
		var row: Array = checks.back()

		if int(row[0]) >= town._day(town._now()) - 1:
			var jname: String = str(row[2])

			for job in t.get("jobs", []):
				if str(job.get("id", "")) == str(row[2]):
					jname = _name(job)
					break

			out.append("Last callback: Tom called %s back from %s: %s (day %d, %d:00)." % [str(row[4]), jname, str(row[7]), int(row[0]) + 1, int(row[1])])

	return out


# " (120 of 642 pieces)" for a plan building's order (its built sites, of all); "" for a one-site order.
static func _pieces(job: Dictionary) -> String:
	if not job.has("sites"):
		return ""

	var back: bool = typeof(job.get("go")) == TYPE_DICTIONARY and bool(job["go"].get("back", false))   # the last piece built, its leftovers carried back: site is still set
	var left: int = (job.get("sites", []) as Array).size() + (job.get("waiting", []) as Array).size() + (1 if job.has("site") and not back else 0)
	var built: int = int(job.get("built_n", 0))
	return " (%d of %d pieces)" % [built, built + left]


# An order's name for players: its name, else words for the orders that have none (the storage yard's road, the yard, the haul).
static func _name(job: Dictionary) -> String:
	var kind: String = str(job.get("kind", ""))
	return str(job.get("name", {"road": "the road to the storage yard", "yard": "the storage yard", "haul": "hauling logs to the yard", "build": "a building"}.get(kind, kind.replace("_", " "))))


# 1 for an order parked or held today (ServerTown's crew check), else 0.
static func _stuck(town, job: Dictionary) -> int:
	return 1 if bool(job.get("parked", false)) or int(job.get("day_hold", -1)) >= town._day(town._now()) else 0


static func _prio(job: Dictionary) -> int:
	return int(job.get("prio", {"path": 0, "road": 1, "yard": 2, "haul": 3}.get(str(job.get("kind", "")), 9)))   # as ServerTown._order_ready


# Tom's and Pax's choice, for every player: Pax before "Goodbye."; Tom after "What does the town need?" (his first page is full).
static func add_choices(role: String, tree: Dictionary) -> void:
	var node: Dictionary = tree.get("nodes", {}).get("post", {})

	if not (role in ["manager", "planner"]) or node.is_empty():
		return

	var need: Dictionary = tree.get("nodes", {}).get("yard_need", {})

	if role == "manager" and need.has("choices"):   # Tom's first page is full (the client shows MAX_CHOICES 9): his notice follows "What does the town need?"
		need["choices"] = [{"text": CHOICE, "goto": "town_notice"}, {"text": FOOD_CHOICE, "goto": "town_food"}] + (need["choices"] as Array)   # a new array: yard_give shares the old one
		tree["nodes"]["town_food"] = {"text": "Let me see.", "effects": [{"board": "food"}],
			"choices": [{"text": "Anything else?", "goto": "post"}, {"text": "Goodbye.", "goto": "bye"}]}
	else:
		var choices: Array = node.get("choices", [])
		choices.insert(maxi(choices.size() - 1, 0), {"text": CHOICE, "goto": "town_notice"})
		node["choices"] = choices

	tree["nodes"]["town_notice"] = {"text": "Here is how we stand.", "effects": [{"board": "notice"}],
		"choices": [{"text": "Anything else?", "goto": "post"}, {"text": "Goodbye.", "goto": "bye"}]}
