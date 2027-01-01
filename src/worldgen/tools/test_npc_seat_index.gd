extends SceneTree

# The seated index of npc_friends.seated (lane2/perf/NPC_SCALE_AND_LONG_RUN.md A3): once a frame a town, not a walk of every staff member
# for each seated look. The index is only a list of candidates: each still needs his own seat place and time. Checks: two staff at the fire
# grow liking in the same frame; one seated in an earlier frame is met; one who moved to the inn, one who left the town and one of another town are not met.
#   godot --headless --path . --script res://src/worldgen/tools/test_npc_seat_index.gd

const Friends := preload("res://src/stream/npc_friends.gd")

var failures: int = 0


class FakeTown:
	var now_s: float = 100.0 * 86400.0 + 20.0 * 3600.0
	var staff: Dictionary = {}

	func _now() -> float:
		return now_s

	func _day(s: float) -> int:
		return int(s / 86400.0)

	func town_of(_id: String) -> Dictionary:
		return {"inn": {"state": ""}}   # no inn: every seat is the fire


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var ft := FakeTown.new()
	var a: Dictionary = {"id": "s_a", "town": "s", "traits": {}}
	var b: Dictionary = {"id": "s_b", "town": "s", "traits": {}}
	var moved: Dictionary = {"id": "s_m", "town": "s", "traits": {}}
	var gone: Dictionary = {"id": "s_g", "town": "s", "traits": {}}
	var other: Dictionary = {"id": "o_x", "town": "o", "traits": {}}
	var early: Dictionary = {"id": "s_e", "town": "s", "traits": {}, "sat": [100.0 * 86400.0 + 20.0 * 3600.0 - 60.0, "fire"]}   # seated a minute ago, in an earlier frame
	ft.staff = {"s_a": a, "s_b": b, "s_m": moved, "s_g": gone, "o_x": other, "s_e": early}
	Friends.seated(ft, moved, 0.25, false)   # seated at the fire, so in the index of this frame
	Friends.seated(ft, gone, 0.25, false)
	Friends.seated(ft, other, 0.25, false)
	moved["sat"] = [ft.now_s, "inn"]   # then he moved: his own seat says the inn
	ft.staff.erase("s_g")   # and this one left the town
	Friends.seated(ft, a, 0.25, false)
	Friends.seated(ft, b, 0.25, false)   # b seated after a in the same frame: the index has a, and b is added
	var known_a: Dictionary = a.get("known", {})
	var known_b: Dictionary = b.get("known", {})
	check(known_b.has("s_a") and not known_a.has("s_b"), "b meets a (a look in the same frame); a looked before b sat (a %s, b %s)" % [str(known_a.keys()), str(known_b.keys())])
	check(known_a.has("s_e") and known_b.has("s_e"), "both meet one seated in an earlier frame (the index reads every staff member's seat once)")
	check(not known_b.has("s_m") and not known_b.has("s_g") and not known_b.has("o_x"), "not met: one who moved, one who left, one of another town (%s)" % str(known_b.keys()))
	Friends.seated(ft, a, 0.25, false)
	check((a.get("known", {}) as Dictionary).has("s_b"), "a's next look meets b")

	print("test_npc_seat_index: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
