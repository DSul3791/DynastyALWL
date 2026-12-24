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


# The notice's lines for town t (town: ServerTown).
static func lines(town, t: Dictionary) -> Array:
	var out: Array = ["%s, a %s." % [str(t.get("name", "The town")), town.growth.stage_name(t)]]
	var builds: Array = []
	var first: Dictionary = {}

	for job in t.get("jobs", []):
		if str(job.get("state", "open")) == "done":
			continue

		if str(job.get("kind", "")) == "build":
			builds.append(job)

		if first.is_empty() or _prio(job) < _prio(first):
			first = job

	builds.sort_custom(func(x, y): return _prio(x) < _prio(y))

	if not builds.is_empty():
		out.append("Building now: %s%s." % [str(builds[0].get("name", "a building")), _pieces(builds[0])])

		if builds.size() > 1:
			out.append("Next: %s." % str(builds[1].get("name", "a building")))
	elif not first.is_empty():
		out.append("Work now: %s." % str(first.get("name", first.get("kind", "the town's orders"))))
	else:
		out.append("Work now: the town's first orders.")

	var short: String = town.growth.short_of(t)

	if short != "" and short != "the last stage":
		out.append(short.left(1).to_upper() + short.substr(1) + ".")   # "Hamlet needs 10 residents (7)."

	var checks: Array = t.get("checks", [])

	if not checks.is_empty():
		var row: Array = checks.back()

		if int(row[0]) >= town._day(town._now()) - 1:
			var jname: String = str(row[2])

			for job in t.get("jobs", []):
				if str(job.get("id", "")) == str(row[2]):
					jname = str(job.get("name", jname))
					break

			out.append("Last callback: Tom called %s back from %s: %s (day %d, %d:00)." % [str(row[4]), jname, str(row[7]), int(row[0]) + 1, int(row[1])])

	return out


# " (120 of 642 pieces)" for a plan building's order (its built sites, of all); "" for a one-site order.
static func _pieces(job: Dictionary) -> String:
	if not job.has("sites"):
		return ""

	var left: int = (job.get("sites", []) as Array).size() + (job.get("waiting", []) as Array).size() + (1 if job.has("site") else 0)
	var built: int = int(job.get("built_n", 0))
	return " (%d of %d pieces)" % [built, built + left]


static func _prio(job: Dictionary) -> int:
	return int(job.get("prio", {"path": 0, "road": 1, "yard": 2, "haul": 3}.get(str(job.get("kind", "")), 9)))   # as ServerTown._order_ready


# Tom's and Pax's choice (before "Goodbye."), for every player.
static func add_choices(role: String, tree: Dictionary) -> void:
	var node: Dictionary = tree.get("nodes", {}).get("post", {})

	if not (role in ["manager", "planner"]) or node.is_empty():
		return

	var choices: Array = node.get("choices", [])
	choices.insert(maxi(choices.size() - 1, 0), {"text": CHOICE, "goto": "town_notice"})
	node["choices"] = choices
	tree["nodes"]["town_notice"] = {"text": "Here is how we stand.", "effects": [{"board": "notice"}],
		"choices": [{"text": "Anything else?", "goto": "post"}, {"text": "Goodbye.", "goto": "bye"}]}
