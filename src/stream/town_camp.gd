extends RefCounted
# The town camp round the founding stone (Dave 21 Dec 2026: a campfire at the centre, benches round it, beds round them until the inn).
# Static funcs; `town` is the ServerTown.


# True while the staff's place is the camp: the founding stone is set and the town hall does not stand yet (Dave 26 Dec 2026, live 15950:
# "Tom Lena and Pax are all standing out in a field when they have benches next to the fire to sit on"). Idle staff wait at their bench seat.
static func camp_days(t: Dictionary) -> bool:
	return (t.get("centre", {}) as Dictionary).has("stone") and str(t.get("town_hall", {}).get("state", "")) != "built"


# True in camp days once the camp's benches are built: idle staff, meals and days off sit on them (no bench yet: they stand by its spot).
static func camp_seats(t: Dictionary) -> bool:
	return camp_days(t) and str(t.get("camp", {}).get("state", "")) == "built" and not (t["camp"].get("benches", [0]) as Array).is_empty()   # a camp laid before 26 Dec 2026 has no list: its benches stand where aimed


# A worker's seat on a camp bench, by his place on the staff list: bench k, two seats a bench. The benches where _plan_camp really laid them
# (t.camp.benches: a refused bench left out, a nudged one where it went); an older camp with no list: where _plan_camp aims them.
static func _bench_seat(town, t: Dictionary, rec: Dictionary) -> Vector3:
	var mid: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var cc: Dictionary = town.cfg.get("camp", {})
	var laid: Array = t.get("camp", {}).get("benches", [])
	var n_b: int = laid.size() if not laid.is_empty() else maxi(int(cc.get("benches", 4)), 1)
	var k: int = maxi((t.get("staff", []) as Array).find(str(rec.get("id", ""))), 0)
	var along: float = 0.5 if posmod(floori(float(k) / float(n_b)), 2) == 0 else -0.5
	var at: Vector2 = Vector2(float(laid[k % n_b][0]), float(laid[k % n_b][1])) if not laid.is_empty() else mid + Vector2.from_angle(TAU * float(k % n_b) / float(n_b) + 0.4) * float(cc.get("bench_m", 3.5))
	var a: float = (at - mid).angle()
	return town._v3(at + Vector2.from_angle(a + PI * 0.5) * along)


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
	var rows: Array = []
	var benches: Array = []
	var want: Array = [["campfire", mid, 0]]
	var n_b: int = int(cc.get("benches", 4))

	for k in n_b:
		var a: float = TAU * float(k) / float(maxi(n_b, 1)) + 0.4
		want.append(["log_bench", mid + Vector2.from_angle(a) * float(cc.get("bench_m", 3.5)), int(round(rad_to_deg(-a - PI * 0.5)))])   # each bench side-on to the fire

	for w in want:
		var got: Dictionary = {}
		var at: Vector2 = w[1]

		for nudge in [Vector2.ZERO, Vector2(1.5, 0.0), Vector2(-1.5, 0.0), Vector2(0.0, 1.5), Vector2(0.0, -1.5)]:   # a tree in the way (Lane A #2738): a step aside
			at = (w[1] as Vector2) + nudge
			got = town.items.crew_place_site(str(w[0]), town._v3(at), int(w[2]), str(t["id"]))

			if got.has("id") or str(w[0]) == "campfire":
				break

		if got.has("id"):
			rows.append([int(got["id"]), at.x, at.y, float(got.get("y", 0.0))])

			if str(w[0]) == "log_bench":
				benches.append([at.x, at.y])   # where it really went (a step aside round a tree): the seats are taken from it (_bench_seat)
		else:
			town._log(t, "Pax could not lay the camp's %s: %s" % [str(w[0]), str(got.get("why", "refused"))])

	if rows.is_empty():
		return

	var first: Array = rows.pop_front()
	t["camp"] = {"state": "placing", "benches": benches}
	t["jobs"].append({"id": "%s_camp" % t["id"], "kind": "build", "works": "camp", "camp": true, "name": "the town camp", "state": "open", "workers": [], "after": [],
		"prio": -20, "site": int(first[0]), "at": [float(first[1]), float(first[2])], "y": float(first[3]), "sites": rows, "stock": {}, "spare": {}})
