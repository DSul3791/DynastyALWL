extends RefCounted
# The town camp round the founding stone (Dave 21 Dec 2026: a campfire at the centre, benches round it, beds round them until the inn).
# Static funcs; `town` is the ServerTown.


# True while the staff's place is the camp: the centre is set and the town hall does not stand yet (Dave 26 Dec 2026, live 15950: "Tom
# Lena and Pax are all standing out in a field when they have benches next to the fire to sit on"). Idle staff sit on the camp benches.
static func camp_days(t: Dictionary) -> bool:
	return t.has("centre") and str(t.get("town_hall", {}).get("state", "")) != "built"


# A worker's seat on a camp bench, by his place on the staff list: bench k (as _plan_camp lays them), two seats a bench.
static func _bench_seat(town, t: Dictionary, rec: Dictionary) -> Vector3:
	var mid: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var cc: Dictionary = town.cfg.get("camp", {})
	var n_b: int = maxi(int(cc.get("benches", 4)), 1)
	var k: int = maxi((t.get("staff", []) as Array).find(str(rec.get("id", ""))), 0)
	var a: float = TAU * float(k % n_b) / float(n_b) + 0.4
	var along: float = 0.5 if posmod(floori(float(k) / float(n_b)), 2) == 0 else -0.5
	return town._v3(mid + Vector2.from_angle(a) * float(cc.get("bench_m", 3.5)) + Vector2.from_angle(a + PI * 0.5) * along)
