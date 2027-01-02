extends RefCounted
# The town camp round the founding stone (Dave 21 Dec 2026: a campfire at the centre, benches round it, beds round them until the inn).
# Static funcs; `town` is the ServerTown.


# True while the staff's place is the camp: the founding stone is set and the town hall does not stand yet (Dave 26 Dec 2026, live 15950:
# "Tom Lena and Pax are all standing out in a field when they have benches next to the fire to sit on"). Idle staff wait at their bench seat.
static func camp_days(t: Dictionary) -> bool:
	return (t.get("centre", {}) as Dictionary).has("stone") and str(t.get("town_hall", {}).get("state", "")) != "built"


# True in camp days once the camp's benches are built: idle staff, meals and days off sit on them (no bench yet: they stand by its spot).
static func camp_seats(t: Dictionary) -> bool:
	_ring_ready(t)
	return camp_days(t) and str(t.get("camp", {}).get("state", "")) == "built" and not (t["camp"].get("benches", [0]) as Array).is_empty()   # a camp laid before 26 Dec 2026 has no list: its benches stand where aimed


# A worker's seat on a camp bench, by his place on the staff list (Dave 2 Jan 2027: 20 benches round the fire, "Maximum two people per bench.
# when you sit on one you take either the left or the right side. start with the left side"): bench k mod n; the first n staff sit on the
# left side (left hand when facing the fire), the next n on the right. The benches where _plan_camp really laid them (t.camp.benches: a
# refused bench left out, a nudged one where it went); an older camp with no list: where _plan_camp aims them.
# shortcut: the seat is fixed by the staff list; a player sitting there first is not looked at (the client keeps players off NPCs' seats); revisit if NPCs ever pick seats themselves.
static func _bench_seat(town, t: Dictionary, rec: Dictionary) -> Vector3:
	_ring_ready(t)
	var mid: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var cc: Dictionary = town.cfg.get("camp", {})
	var laid: Array = t.get("camp", {}).get("benches", [])
	var n_b: int = laid.size() if not laid.is_empty() else maxi(int(cc.get("benches", 20)), 1)
	var k: int = maxi((t.get("staff", []) as Array).find(str(rec.get("id", ""))), 0)
	var at: Vector2 = Vector2(float(laid[k % n_b][0]), float(laid[k % n_b][1])) if not laid.is_empty() else ring_spot(mid, k % n_b, n_b, float(cc.get("bench_m", 4.6)))
	var face: Vector2 = (mid - at).normalized() if at.distance_to(mid) > 0.01 else Vector2.UP
	var left: Vector2 = Vector2(face.y, -face.x)   # Vector3.UP.cross(facing) on the ground: the sitter's left hand
	var side: float = 1.0 if posmod(floori(float(k) / float(n_b)), 2) == 0 else -1.0
	return town._v3(at + left * side * float(cc.get("seat_off_m", 0.3)))


# An old world's ring (ring_fix) is built: its benches become the seats. Its order done or gone: built.
static func _ring_ready(t: Dictionary) -> void:
	var c: Dictionary = t.get("camp", {})

	if not c.has("next"):
		return

	for job in t.get("jobs", []):
		if str(job.get("id", "")) == str(c.get("next_job", "")) and str(job.get("state", "")) != "done":
			return

	c["old"] = c.get("benches", [])   # the old benches the town takes away (old_benches_off)
	c["benches"] = c["next"]
	c.erase("next")
	c.erase("next_job")


# Bench k of n on the camp ring round the fire (evenly spaced; Dave 2 Jan 2027).
static func ring_spot(mid: Vector2, k: int, n: int, r: float) -> Vector2:
	return mid + Vector2.from_angle(TAU * float(k) / float(maxi(n, 1)) + 0.4) * r


# The town camp (Dave 21 Dec 2026: "Start by placing a campfire and have the workers put firewood and sticks and logs in the campfire and always
# keep enough fuel in the fire to keep it going for a couple of days Then build some seats chairs and benches around the fire and in the beginning
# before they have an in they can put bedrolls around the fire... Once they get INN set up they can pick up the bedrolls but leave the bonfire
# And they could put the pavilion over top of the bonfire"; "then when we are ready we can put a founding stone right next to the pavilion").
# The fire at the centre point (where the pavilion goes) and camp.benches Log benches round it; the beds are each staff member's own Bedroll,
# laid out at his camp ring spot (_camp_night). One build order (works "camp") fills the sites from town stock; it does not wait for the
# roads. Thread picks, open to Dave: the counts, the distances.
static func _plan_camp(town, t: Dictionary) -> void:
	var cc: Dictionary = town.cfg.get("camp", {})

	if cc.is_empty() or town.items == null:
		return

	var mid: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var want: Array = [["campfire", mid, 0, [Vector2.ZERO]]] + _ring_want(cc, mid)
	var laid: Array = _lay(town, t, want)
	var rows: Array = laid[0]

	if rows.is_empty():
		return

	var first: Array = rows.pop_front()
	t["camp"] = {"state": "placing", "benches": laid[1], "ring": int(cc.get("benches", 20))}
	t["jobs"].append(_camp_job(t, "%s_camp" % t["id"], "the town camp", first, rows))


# The ring of benches round the fire: [blueprint, spot, yaw, nudges], each bench side-on to the fire. A tree in the way (Lane A #2738): a
# step in (nearer the heat) or out along its own spoke, never sideways into the next bench (placement lets two benches overlap: gap_exempt).
static func _ring_want(cc: Dictionary, mid: Vector2) -> Array:
	var want: Array = []
	var n_b: int = int(cc.get("benches", 20))

	for k in n_b:
		var a: float = TAU * float(k) / float(maxi(n_b, 1)) + 0.4
		var out: Vector2 = Vector2.from_angle(a)
		want.append(["log_bench", ring_spot(mid, k, n_b, float(cc.get("bench_m", 4.6))), int(round(rad_to_deg(-a - PI * 0.5))), [Vector2.ZERO, -out * 0.6, out * 0.6]])

	return want


# Lays the sites of `want`, each at its spot or at one of its nudges. -> [[site id, x, z, y] rows, bench spots].
static func _lay(town, t: Dictionary, want: Array) -> Array:
	var rows: Array = []
	var benches: Array = []

	for w in want:
		var got: Dictionary = {}
		var at: Vector2 = w[1]

		for nudge in w[3]:
			at = (w[1] as Vector2) + nudge
			got = town.items.crew_place_site(str(w[0]), town._v3(at), int(w[2]), str(t["id"]))

			if got.has("id"):
				break

		if got.has("id"):
			rows.append([int(got["id"]), at.x, at.y, float(got.get("y", 0.0))])

			if str(w[0]) == "log_bench":
				benches.append([at.x, at.y])   # where it really went (a step aside round a tree): the seats are taken from it (_bench_seat)
		else:
			town._log(t, "Pax could not lay the camp's %s: %s" % [str(w[0]), str(got.get("why", "refused"))])

	return [rows, benches]


static func _camp_job(t: Dictionary, id: String, name: String, first: Array, rows: Array) -> Dictionary:
	return {"id": id, "kind": "build", "works": "camp", "camp": true, "name": name, "state": "open", "workers": [], "after": [],
		"prio": -20, "site": int(first[0]), "at": [float(first[1]), float(first[2])], "y": float(first[3]), "sites": rows, "stock": {}, "spare": {}}


# Old worlds (Dave 2 Jan 2027: "there needs to be 20 benches evenly spaced around the fire for now"): once, a town still in camp days whose
# camp has no ring (laid before this rule: 4 benches at 3.5 m, or none listed) gets the ring's bench sites as a new camp order. Until the
# ring stands the staff keep their old benches (_ring_ready); then the town takes the old ones away (old_benches_off, design Q3); a camp with no bench list has none to keep, so its staff wait at the fire ring. Called each morning (town_repair.gd).
static func ring_fix(town, t: Dictionary) -> void:
	var cc: Dictionary = town.cfg.get("camp", {})

	if cc.is_empty() or town.items == null or not town.items.has_method("crew_place_site") or not camp_days(t) or not t.has("camp") or (t["camp"] as Dictionary).has("ring"):
		return

	var mid: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var laid: Array = _lay(town, t, _ring_want(cc, mid))
	var rows: Array = laid[0]
	t["camp"]["ring"] = int(cc.get("benches", 20))   # once, whatever was laid
	town._dirty = true

	if rows.is_empty():
		return

	var first: Array = rows.pop_front()

	if not (t["camp"] as Dictionary).has("benches"):
		t["camp"]["benches"] = []   # laid before 26 Dec 2026: no list to keep (camp_seats is false until the ring stands)

	t["camp"]["next"] = laid[1]   # the seats move to the ring when its order is done (_ring_ready); the camp stays "built" (its fire is a station)
	t["camp"]["next_job"] = "%s_camp_ring" % t["id"]
	t["jobs"].append(_camp_job(t, str(t["camp"]["next_job"]), "the benches round the camp fire", first, rows))
	town._log(t, "Pax lays %d benches round the camp fire, two seats each" % (laid[1] as Array).size())


# The ring stands (coordinator 2 Jan 2027: Dave asked for 20 benches, evenly spaced; an old world would show 24): each morning the town takes
# away the benches of its old camp, where they were laid (camp.old) or, for a camp laid before 26 Dec 2026, where they were aimed (4 at 3.5 m).
# Only the camp's own benches (crew_take_down refuses a player's) and never one with a person by it: that one waits for the next morning.
# Called each morning (town_repair.gd).
static func old_benches_off(town, t: Dictionary) -> void:
	var c: Dictionary = t.get("camp", {})

	if not c.has("old") or c.has("next") or town.items == null or not town.items.has_method("crew_take_down"):
		return

	var mid: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var spots: Array = c["old"]

	if spots.is_empty():
		for k in 4:
			var aimed: Vector2 = ring_spot(mid, k, 4, 3.5)   # the old camp's aim (4 benches at 3.5 m)
			spots.append([aimed.x, aimed.y])

	var left: Array = []
	var ring: Array = []   # the ring's own benches: never taken (a ring bench stepped in round a tree can stand 0.5 m from an old one)

	for b in c.get("benches", []):
		ring.append_array(town.items.crew_find_kind(town._v3(Vector2(float(b[0]), float(b[1]))), 0.3, "log_bench"))

	var fire: int = int(town.items.crew_fire_near(town._v3(mid), 3.0)) if town.items.has_method("crew_fire_near") else -1

	for spot in spots:
		var at: Vector2 = Vector2(float(spot[0]), float(spot[1]))
		var wait: bool = false

		for id in town.items.crew_find_kind(town._v3(at), 0.9, "log_bench"):
			if ring.has(id):
				continue

			var got: Array = town.items.crew_take_down(int(id), str(t["id"]))
			wait = wait or int(got[0]) == 0

			for row in got[1]:   # its log goes on the camp fire (a loose pile in the ring is not in the town's stock); what the fire cannot take lies by the fire
				var n: int = int(row[1])

				if fire >= 0 and str(row[0]) == "log":
					n -= maxi(int(town.items.crew_fire_tend(fire, "log", n, str(t["id"]))), 0)

				if n > 0 and town.items.has_method("crew_pile_logs"):
					var by: Vector3 = town._v3(mid + Vector2(1.2, 0.0))
					var number: int = int(town.items.table.number_of(str(row[0])))

					if str(row[0]) == "log":
						town.items.crew_pile_logs(-1, by, number, n, 0.0, str(t["id"]))
					else:
						town.items.crew_pile_goods(-1, by, number, n, str(t["id"]))

		if wait:
			left.append(spot)

	if left.is_empty():
		c.erase("old")
		town._log(t, "Pax had the old camp benches taken away: the 20 round the fire stand")
	else:
		c["old"] = left

	town._dirty = true
