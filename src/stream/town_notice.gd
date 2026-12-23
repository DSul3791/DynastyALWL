extends RefCounted
# The town notice (TOWN_FOUNDING_AUTOBUILD_PLAN.md slice S3, F3; coordinator 23 Dec 2026). One short text that every player can read:
# the town's name and stage, what the crew builds now, what comes next, the goods the work waits on, what the next stage needs and Tom's
# last callback (slice S8, when it is built). No funds, no ledger: those stay in the admin report.
# - Tom and Pax say it: the talk choice "What is the town working on?" (town_talk.json, effect {"notice": "say"}; ServerDialogue.notice_effect).
# - The notice sign: one Sign Pax lays with the camp by the founding stone (works "town_notice", server_town.gd _plan_camp). Once built it
#   carries the name LABEL; E on it (client: inventory_view _probe_structure) opens the text in the talk window under the id
#   "notice:<sign id>" (ServerDialogue.notice_talk).
# Read by src/stream/server_town.gd. Thread picks, open to Dave: the words, the reach, what the notice shows.

const LABEL := "Town notice"   # the sign's name (the client matches it: inventory_view TOWN_NOTICE_LABEL)
const NEAR_M := 4.0            # a reader stands this near the sign (as the job board's board.near_m)
const PACE_MSEC := 250
const NOW_KINDS := ["build", "road", "path", "yard", "lot", "clear"]   # orders a player can see go up
const LADDER := ["town_hall", "inn", "warehouse", "pavilion", "job_board", "temple"]   # server_town.gd: the buildings Pax lays in this order

var _host: WeakRef   # ServerTown holds this helper: a weak link back, so the two never keep each other alive
var town:   # ServerTown
	get:
		return _host.get_ref()
var _last: Dictionary = {}    # peer -> msec of the last request
var _named: Dictionary = {}   # sign id -> true: named this run (a sign's name is set again after a restart)


func _init(host) -> void:
	_host = weakref(host)


# --- The text ---

# The notice of town t, a few short lines.
func text(t: Dictionary) -> String:
	var lines: Array = []
	var stage: String = town.growth.stage_name(t) if town.get("growth") != null else "settlement"
	lines.append("%s, a %s." % [str(t.get("name", "The town")), stage])

	if not t.has("centre"):
		lines.append("Pax is still looking over the land. The work starts when he has a plan.")
	else:
		var now: Dictionary = _now_order(t)
		lines.append("Building now: %s." % _order_said(now) if not now.is_empty() else "Building now: nothing. The crew makes tools and gathers.")
		var next: String = _next_said(t, now)

		if next != "":
			lines.append("Next: %s." % next)

		var needs: String = _needs_said(now)

		if needs != "":
			lines.append("The work waits for: %s." % needs)

	var short: String = str(t.get("stage_short", ""))

	if short != "" and short != "the last stage":
		lines.append("To grow: the %s." % short)

	var back: String = last_callback(t)

	if back != "":
		lines.append(back)

	return "\n".join(lines)


# The unfinished order the crew works first (lowest prio) of the kinds a player sees go up; one with a worker on it before an open one.
func _now_order(t: Dictionary) -> Dictionary:
	var best: Dictionary = {}

	for job in t.get("jobs", []):
		if not NOW_KINDS.has(str(job.get("kind", ""))) or str(job.get("state", "")) in ["done", "stopped", "held"] or bool(job.get("camp", false)):
			continue

		var busy: bool = not (job.get("workers", []) as Array).is_empty()
		var best_busy: bool = not best.is_empty() and not (best.get("workers", []) as Array).is_empty()

		if best.is_empty() or (busy and not best_busy) or (busy == best_busy and int(job.get("prio", 0)) < int(best.get("prio", 0))):
			best = job

	return best


func _order_said(job: Dictionary) -> String:
	var name: String = str(job.get("name", job.get("kind", "work")))

	if str(job.get("kind", "")) != "build" or not job.has("sites"):
		return name

	var built: int = int(job.get("built_n", 0))
	var all: int = built + (job.get("sites", []) as Array).size() + (job.get("waiting", []) as Array).size() + 1   # + the site in hand

	return "%s (%d of %d pieces up)" % [name, built, all] if all > 1 else name


# The next building on the ladder that is not up and not the one in hand.
func _next_said(t: Dictionary, now: Dictionary) -> String:
	var works: Dictionary = town.cfg.get("works", {})

	for w in LADDER:
		if str(t.get(w, {}).get("state", "") if t.get(w) is Dictionary else "") == "built" or str(now.get("works", "")) == w:
			continue

		if w == "temple" and town.get("temple") != null and not town.temple.due(t):
			continue

		return str(works.get(w, {}).get("name", w.replace("_", " ")))

	return ""


# The goods the site in hand still waits for ("12 lumber, 30 stone"), "" for none or not a building site.
func _needs_said(job: Dictionary) -> String:
	if job.is_empty() or str(job.get("kind", "")) != "build" or town.items == null or not town.items.has_method("crew_site_needs"):
		return ""

	var parts: Array = []

	for need in town.items.crew_site_needs(int(job.get("site", 0))).get("needs", []):
		var have: int = int(job.get("stock", {}).get(str(need[0]), 0))
		var left: int = int(need[1]) - have

		if left > 0:
			parts.append("%d %s" % [left, str(need[0]).replace("_", " ")])

		if parts.size() >= 4:
			break

	return ", ".join(parts)


# Tom's last callback (slice S8: rows in t.checks): "Tom called Bran back from the inn site at 9 AM: no progress in an hour.", "" for none.
# A row: {"hour", "worker", "order" (its name), "reason"}; another shape is skipped.
func last_callback(t: Dictionary) -> String:
	var rows: Array = t.get("checks", [])

	if rows.is_empty() or typeof(rows.back()) != TYPE_DICTIONARY:
		return ""

	var r: Dictionary = rows.back()
	var h: int = int(r.get("hour", -1))
	var at: String = " at %d %s" % [12 if h % 12 == 0 else h % 12, "AM" if h < 12 else "PM"] if h >= 0 and h < 24 else ""
	var why: String = str(r.get("reason", ""))
	return "Tom called %s back from %s%s%s." % [str(r.get("worker", "a worker")), str(r.get("order", "a job")), at, ": " + why if why != "" else ""]


# --- Tom and Pax (ServerDialogue.notice_effect) ---

# What a town staff member says for the effect {"notice": "say"}: his own town's notice.
func effect(_peer: int, npc_id: String) -> String:
	var rec: Dictionary = town.staff.get(npc_id, {})
	var t: Dictionary = town.town_of(str(rec.get("town", "")))
	return text(t) if not t.is_empty() else "The town has no news yet."


# --- The sign ---

# The sign's id of a built notice, 0 before.
func sign_of(t: Dictionary) -> int:
	var n: Variant = t.get("town_notice", {})
	return int(n.get("id", 0)) if n is Dictionary and str(n.get("state", "")) == "built" else 0


# Each tick: the built notice sign carries its name (the client shows "read the town notice" by it).
func tick(t: Dictionary) -> void:
	var sid: int = sign_of(t)

	if sid == 0 or _named.has(sid) or town.items == null or not town.items.has_method("name_town_piece"):
		return

	town.items.name_town_piece(sid, LABEL)
	_named[sid] = true


# ServerDialogue.notice_talk: "notice:<sign id>"; choice -1 opens the notice, any choice closes it. The reader stands within NEAR_M of it.
func talk(peer: int, id: String, choice: int) -> void:
	var now_ms: int = Time.get_ticks_msec()

	if now_ms - int(_last.get(peer, -100000)) < PACE_MSEC:
		return

	_last[peer] = now_ms

	if town.items == null or town.dialogue == null:
		return

	if choice >= 0:
		_say(peer, id, "", [], true)
		return

	var t: Dictionary = town_by_sign(id)
	var at: Variant = town.items.position_of(peer)
	var spot: Array = t.get("town_notice", {}).get("spot", []) if not t.is_empty() else []

	if t.is_empty() or at == null or spot.size() < 2 or Vector2(float(spot[0]) - (at as Vector3).x, float(spot[1]) - (at as Vector3).z).length() > NEAR_M:
		return

	_say(peer, id, text(t), ["Leave"], false)


func town_by_sign(id: String) -> Dictionary:
	if not id.begins_with("notice:"):
		return {}

	var sid: int = int(id.substr(7))

	for t in town.towns:
		if sid != 0 and sign_of(t) == sid:
			return t

	return {}


func _say(peer: int, id: String, text_said: String, choices: Array, ends: bool) -> void:
	if town.dialogue != null and town.dialogue.send_say.is_valid():
		town.dialogue.send_say.call(peer, id, LABEL, text_said, "", PackedStringArray(choices), ends)
