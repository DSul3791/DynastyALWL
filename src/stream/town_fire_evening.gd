extends RefCounted
# The evening at the town fire, and "Today in town" (plan TOWN_HALL_TO_DAY21_PLAN.md in the project files, design/, E1 and E2; PR-B).
# Dave 23 Dec 2026: "a world filled with npcs that feels alive". Coordinator picks for Dave (1 Jan 2027 21:20Z):
# - Nobody sits at the town fire in rain or a storm: the staff go to the camp, as at night (wet). The stay at the fire keeps the evening window
#   (TownEvening.sat_down), so no one is late to bed, and the fire burns on its own fuel order (ServerTown._fuel_step).
# - Once a game day, the first of the manager (Tom) or the planner (Pax) to sit down for the evening meal, at the fire or at the inn, says one
#   line to the players within evening.news_m: what rose today, else what the town waits for and one good a player can bring (news).
#   It never says the same sentence two evenings running (t.news_last). The line is kept as t.news [day, text] for the Notices.
# A player-rule call: one spoken line, as a player's chat reaches those near him. An LLM can later write the line from the same facts (facts).

const DAY_S := 86400.0
const SPEAKERS := ["manager", "planner"]


static func _cfg(town) -> Dictionary:
	return town.cfg.get("evening", {})


# True in rain or a storm at the town's founding stone (the weather a player there has). No weather in the world (tests): false.
static func wet(town, t: Dictionary) -> bool:
	if town.items == null or not town.items.has_method("_weather_here") or not t.has("centre"):
		return false

	var stone: Array = t["centre"]["stone"]
	var y: float = float(town.ground_height.call(float(stone[0]), float(stone[1]))) if town.get("ground_height") is Callable and town.ground_height.is_valid() else 0.0
	var w: Dictionary = town.items._weather_here(Vector3(float(stone[0]), y, float(stone[1])))   # at the ground: a highland town's own weather
	return float(w.get("rain", 0.0)) >= float(_cfg(town).get("rain_from", 0.4)) or float(w.get("storm", 0.0)) >= float(_cfg(town).get("storm_from", 0.5))


# Today's facts from the town log: [things built or standing today, goods waited for today], each without repeats, in log order.
static func facts(town, t: Dictionary) -> Array:
	var day: int = town._day(town._now())
	var built: Array = []
	var waits: Array = []

	for row in t.get("log", []):
		if int(floor(float(row[1]) / DAY_S)) != day:
			continue

		var text: String = str(row[2])
		var cut: int = text.find(" waits for ")

		if cut > 0:
			var words: PackedStringArray = text.substr(cut + 11).get_slice(",", 0).get_slice(";", 0).split(" ", false)   # "60 lumber, 4 glass_pane" (ServerTown._build_step)
			var good: String = "" if words.is_empty() else (words[1] if words[0].is_valid_int() and words.size() > 1 else words[0])

			if good != "" and not ["its", "the", "a", "an", "roads", "more", "his", "her"].has(good) and not waits.has(good):   # a good's id, not "waits for its ground to load"
				waits.append(good)
		elif text.ends_with(" built") or text.find(" stands") > 0:
			var what: String = text.trim_suffix(" built").get_slice(" stands", 0)

			if not built.has(what) and what.find(":") < 0:   # not a hire note or a put-down ("<job> stopped: the sawmill stands: ...")
				built.append(what)

	return [built, waits]


# The first good a site of the first open build order still needs ("" for none): what a player can bring when nothing was waited for.
static func _site_need(town, t: Dictionary) -> String:
	var best: Dictionary = {}

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) == "build" and str(job.get("state", "")) != "done" and job.has("site") and (best.is_empty() or int(job.get("prio", 0)) < int(best.get("prio", 0))):
			best = job

	if best.is_empty() or town.items == null or not town.items.has_method("crew_site_needs"):
		return ""

	var need: Dictionary = town.items.crew_site_needs(int(best["site"]))

	for row in need.get("needs", []):
		if not town.has_method("_yard_count") or town._yard_count(t, str(row[0])) < int(row[1]):
			return str(row[0])   # short at the yard: a player's goods are wanted

	return ""


# The next building on Dave's ladder (town.json town_list, by prio) that is not built and has no build order yet: its name ("" for none).
# Part 4 P4-3 (TOWN_HALL_TO_DAY21_PART4_TOWN_WORK.md): with nothing built or waited for, Tom names what comes next.
static func next_building(town, t: Dictionary) -> String:
	var rows: Array = (town.cfg.get("town_list", {}).get("rows", []) as Array).duplicate()
	rows.sort_custom(func(a, b): return int(a[1]) < int(b[1]))
	var laid: Dictionary = {}

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) in ["build", "lot"] and str(job.get("state", "")) != "done":
			laid[preload("res://src/stream/build_order.gd").works_of(t, job)] = true   # a lot order has no works key, only its id (town_lots.gd)

	for row in rows:
		var w: String = str(row[0])
		var name: String = str(town.cfg.get("works", {}).get(w, {}).get("name", ""))

		if name != "" and not (t.get("works", []) as Array).has(w) and not laid.has(w):
			return name

	return ""


# The sentences for today, in the order tried: the first one that is not yesterday's is said.
static func sentences(town, t: Dictionary) -> Array:
	var f: Array = facts(town, t)
	var built: Array = f[0]
	var waits: Array = f[1]
	var out: Array = []

	if not built.is_empty():
		var list: String = ", ".join(PackedStringArray(built.slice(0, 3)))
		out.append("Today in town: %s." % list)
		out.append("Good work today: %s." % list)

	var good: String = str(waits[0]) if not waits.is_empty() else _site_need(town, t)

	if good != "":
		var g: String = good.replace("_", " ")
		out.append("The town waits for %s. Anyone who brings %s to the Store Master is paid for it." % [g, g])
		out.append("We are short of %s. Bring %s to the drop-off square and the town pays." % [g, g])
	else:
		var next: String = next_building(town, t)

		if next != "":
			out.append("A steady day. Next the town builds %s." % next)   # part 4 P4-3: the next building named before it starts

		out.append("A steady day. The crews go on tomorrow where they stopped.")
		out.append("Nothing new stands today. Tomorrow the crews go on.")

	return out


# Called when a staff member sits down for the evening meal (ServerTown._plan_of: at the fire or at the inn). Once a game day a town.
# Returns the line said, "" for none.
static func news(town, t: Dictionary, rec: Dictionary, at: Vector3) -> String:
	var day: int = town._day(town._now())

	if not SPEAKERS.has(str(rec.get("role", ""))) or int(t.get("news_day", -1)) == day or preload("res://src/stream/town_evening.gd").since_end(town, t) < 0.0:
		return ""

	var last: String = str(t.get("news_last", ""))
	var text: String = ""

	for s in sentences(town, t):
		if str(s) != last:
			text = str(s)
			break

	if text == "":
		return ""

	t["news_day"] = day
	t["news_last"] = text
	t["news"] = [day, text]
	town._dirty = true
	var line: String = "%s: %s" % [str(rec.get("name", "Tom")), text]

	if town.items != null and town.items.has_method("peer_ids"):
		for peer in town.items.peer_ids():
			var p: Variant = town.items.position_of(int(peer))

			if p is Vector3 and Vector2(p.x - at.x, p.z - at.z).length() <= float(_cfg(town).get("news_m", 15.0)):
				town.items._say(int(peer), line)

	return line


# The Notices' first lines today ("" when none): today's news, then the thank-you lines (PR-A). town_notice.gd lines().
static func notice_line(town, t: Dictionary) -> String:
	var n: Array = t.get("news", [])
	var out: Array = [str(n[1])] if n.size() == 2 and int(n[0]) == town._day(town._now()) else []
	out.append_array(thanks_lines(town, t))   # PR-A: the players who brought the board's goods
	return "\n".join(PackedStringArray(out))


# The Notices' thank-you lines (rows written by town_board.gd _thank): one a building, the givers' names joined, newest first.
static func thanks_lines(town, t: Dictionary) -> Array:
	var today: int = town._day(town._now())
	var keep: int = int(town.cfg.get("board", {}).get("thanks_days", 2))
	var by: Dictionary = {}   # building -> [names, items]
	var order: Array = []

	for r in t.get("thanks", []):
		if int(r[0]) <= today - keep:
			continue

		var b: String = str(r[4])

		if not by.has(b):
			by[b] = [[], []]

		order.erase(b)
		order.push_front(b)   # the building with the newest row first

		if not (by[b][0] as Array).has(str(r[1])):
			by[b][0].append(str(r[1]))

		if not (by[b][1] as Array).has(str(r[3]).replace("_", " ")):
			by[b][1].append(str(r[3]).replace("_", " "))

	var out: Array = []

	for b in order:
		var names: Array = by[b][0]
		var who: String = str(names[0]) if names.size() == 1 else "%s and %s" % [", ".join(PackedStringArray(names.slice(0, names.size() - 1))), str(names.back())]
		out.append("Thanks to %s: %s for %s." % [who, " and ".join(PackedStringArray(by[b][1])), b])

	return out
