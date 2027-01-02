extends RefCounted

# N7 friendships (NPC_NEEDS_PLAN 3.14). Each staff member keeps up to MOST known people (rec.known: {id: [liking 0-100, last day met]}).
# Liking starts from how alike their traits are (town_free_time.gd liking) and rises with time seated at the same place in the same block
# (an evening at the inn or the fire: +3 a game hour) and with a shared meal (+2). It falls 1 a day with no contact, never below 10 once met.
# A friend is liking 60 or more: the free-time brain offers a seat beside him (friend_bonus), and "How are you?" names him.

const FreeTime := preload("res://src/stream/town_free_time.gd")
const MOST := 8
const FRIEND := 60.0
const FLOOR := 10.0
const SEAT_H := 3.0
const MEAL := 2.0

# NPC scale A3: the staff seated at each place, by town, made once a frame (seated() walked every staff member of every town for each
# seated look). Values are id sets (staff order, then who sat down later in the frame); a look that seats someone new adds him. An entry is only a candidate: seated() still
# checks the rec's own "sat" place and time, so a stale entry (he moved, or left the town) changes nothing.
static var _seat_frame: int = -1
static var _seat_ix: Dictionary = {}   # "<town instance id>|<town id>" -> {place: {staff id: true}}


# Where he sits now: the free-time brain's pick (inn or fire) for a block of today; else (a meal such as breakfast, a stale pick from last
# night) the inn once it stands, else the fire.
static func place_of(town, rec: Dictionary) -> String:
	var b: Variant = rec.get("brain")

	if b is Dictionary and str(b.get("pick", "")) in ["inn", "fire"] and str(b.get("block", "")).begins_with("%d:" % town._day(town._now())):
		return str(b["pick"])

	return "inn" if str(town.town_of(str(rec.get("town", ""))).get("inn", {}).get("state", "")) == "built" else "fire"


# One seated look (npc_needs.observe): marks him seated now, and adds liking for each other staff member of his town seated at the same place
# within the last look window. meal: a meal shared this look.
static func seated(town, rec: Dictionary, dt_h: float, meal: bool) -> void:
	var now_s: float = town._now()
	rec["sat"] = [now_s, place_of(town, rec)]
	var day: int = town._day(now_s)
	var here: Dictionary = _seated_at(town, str(rec.get("town", "")))
	var place: String = str(rec["sat"][1])

	if not here.has(place):
		here[place] = {}

	here[place][str(rec.get("id", ""))] = true   # seated now: the next looks in this frame find him

	for id in here[place]:
		var o: Dictionary = town.staff.get(id, {})

		if str(id) == str(rec.get("id", "")) or str(o.get("town", "")) != str(rec.get("town", "")) or not o.get("sat") is Array:
			continue

		var sat: Array = o["sat"]

		if now_s - float(sat[0]) > 1200.0 or str(sat[1]) != str(rec["sat"][1]):   # seated within the last 20 game min (a look is at most clamp_h)
			continue

		add(rec, o, dt_h * SEAT_H + (MEAL if meal else 0.0), day)


# The seated index of one town for this frame: {place: {staff id: true}} (NPC scale A3).
static func _seated_at(town, tid: String) -> Dictionary:
	var frame: int = Engine.get_process_frames()

	if frame != _seat_frame:
		_seat_frame = frame
		_seat_ix = {}

	var key: String = "%d|%s" % [town.get_instance_id(), tid]

	if not _seat_ix.has(key):
		var by_place: Dictionary = {}

		for id in town.staff:
			var o: Dictionary = town.staff[id]

			if str(o.get("town", "")) == tid and o.get("sat") is Array:
				if not by_place.has(str(o["sat"][1])):
					by_place[str(o["sat"][1])] = {}

				by_place[str(o["sat"][1])][id] = true

		_seat_ix[key] = by_place

	return _seat_ix[key]


# Liking for o rises by pts (met today); a new acquaintance starts from trait likeness; past MOST known, the least liked is forgotten.
static func add(rec: Dictionary, o: Dictionary, pts: float, day: int) -> void:
	var known: Dictionary = rec.get("known", {}) if rec.get("known") is Dictionary else {}
	var id: String = str(o.get("id", ""))

	if not known.has(id):
		known[id] = [30.0 + 0.2 * FreeTime.liking(rec.get("traits", {}), o.get("traits", {})), day]

	var row: Array = known[id]
	known[id] = [minf(float(row[0]) + pts, 100.0), day]

	while known.size() > MOST:
		var worst: String = ""

		for k in known:
			if k != id and (worst == "" or float(known[k][0]) < float(known[worst][0])):
				worst = k

		known.erase(worst)

	rec["known"] = known


# Once a day: liking falls 1 a day since they last met, never below FLOOR.
static func fade(rec: Dictionary, day: int) -> void:
	if not rec.get("known") is Dictionary or int(rec.get("known_day", -1)) == day:
		return

	var prev: int = int(rec.get("known_day", day))
	rec["known_day"] = day

	for k in rec["known"]:
		var row: Array = rec["known"][k]
		var apart: int = mini(day - prev, day - int(row[1]))   # the days since the last fade that they did not meet

		if apart > 0:
			rec["known"][k] = [maxf(float(row[0]) - float(apart), FLOOR), int(row[1])]


# His friends (liking FRIEND or more), best first: [{id, name, liking}].
static func friends(town, rec: Dictionary) -> Array:
	var out: Array = []

	for k in (rec["known"] if rec.get("known") is Dictionary else {}):
		var o: Dictionary = town.staff.get(k, {}) if town != null else {}

		if float(rec["known"][k][0]) >= FRIEND and not o.is_empty():
			out.append({"id": str(k), "name": str(o.get("name", "")), "liking": float(rec["known"][k][0])})

	out.sort_custom(func(a, b): return float(a["liking"]) > float(b["liking"]))
	return out


# A friend of his whose free-time pick for this block is the place (the brain's seat beside him); "" none.
static func at_place(town, rec: Dictionary, block: String, place: String) -> String:
	for f in friends(town, rec):
		var b: Variant = town.staff[f["id"]].get("brain")

		if b is Dictionary and str(b.get("block", "")) == block and str(b.get("pick", "")) == place:
			return str(f["name"])

	return ""
