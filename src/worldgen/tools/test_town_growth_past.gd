extends SceneTree

# Growth past the hamlet, slice G1 (plan /mnt/project-files/design/TOWN_GROWTH_PAST_HAMLET_PLAN.md; town_growth.gd): the town's people
# count as residents and the stage line shows the split; the house limit by stage (houses.max when a stage has none); the settler wait
# (from the hamlet, a free bed on settler_days pay days, residents below the next stage).
#   godot --headless --path . --script res://src/worldgen/tools/test_town_growth_past.gd

const TownScript := preload("res://src/stream/server_town.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var town = TownScript.new()
	town.game_seconds = func(): return 100.0 * 86400.0
	town.ground_height = func(_x, _z): return 10.0
	town.setup("")
	var g = town.growth
	var t: Dictionary = {"id": "gp", "stage": 1, "staff": ["a", "b", "c"], "works": [], "funds_copper": 0}
	check(g.residents(t) == 3 and g.short_of(t).contains("100 residents (3)"), "staff only: the old line (%s)" % g.short_of(t))
	t["people"] = {"k1": {}, "k2": {}}
	check(g.residents(t) == 5 and g.short_of(t).contains("100 residents (5: 3 staff, 2 family)"), "families count, and the line shows the split (%s)" % g.short_of(t))
	check(g.residents_needed(t) == 100 and g.residents_needed({"stage": 99}) == 0, "the next stage's need; none past the last")

	var stages: Array = town.cfg["expand"]["stages"]
	var base: int = int(town.cfg["houses"]["max"])
	stages[1]["houses"] = 25
	stages[0].erase("houses")
	check(g.houses_max(t) == 25 and g.houses_max({"stage": 0}) == base and g.houses_max({"stage": 99}) == base, "the stage's house limit; houses.max where a stage has none")

	check(not g.settler_due(t, true) and g.settler_due(t, true), "a free bed on two pay days: a settler is due")
	g.settled(t)
	check(not t.has("settler_wait"), "settled clears the wait")
	g.settler_due(t, true)
	check(not g.settler_due(t, false) and not t.has("settler_wait") and not g.settler_due(t, true), "no free bed: the wait starts again")
	check(not g.settler_due({"stage": 0, "staff": []}, true) and not g.settler_due({"stage": 0, "staff": []}, true), "a settlement grows by its work only")
	var full: Dictionary = {"stage": 1, "staff": [], "people": {}}

	for n in 100:
		full["people"]["p%d" % n] = {}

	check(not g.settler_due(full, true) and not g.settler_due(full, true), "residents enough for the next stage: no settler")
	print("test_town_growth_past: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
