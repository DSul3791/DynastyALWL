extends SceneTree

# A broke town has a way back (town founding review S5, 23 Dec 2026; src/stream/server_town.gd _crew_can_go_unpaid, _broke_crew): on a pay
# day with no coin, every staff member works on (Dave 24 Dec 2026: "they should never be without jobs"), and the town owes the wage
# (owed_copper), paid back from the funds above the reserve (_pay_owed).
#   godot --headless --path . --script res://src/worldgen/tools/test_town_broke_crew.gd

const TownScript := preload("res://src/stream/server_town.gd")
const DIR := "user://test_town_broke_crew"
const DAY := 86400.0

var failures: int = 0
var clock: float = 0.0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for f in ["town.json", "town.json.prev", "town.json.tmp"]:
		DirAccess.remove_absolute(DIR.path_join(f))

	clock = 300.0 * DAY + 9.0 * 3600.0
	var town = TownScript.new()
	town.game_seconds = func(): return clock
	town.ground_height = func(_x, _z): return 10.0
	town.setup(DIR)
	town.cfg["days_off"] = []   # every day a work day here (the meal and pay checks)
	town.cfg["pay"]["account"] = false   # the cash wage path (unpaid days, owed wages); the town account: test_town_account.gd
	var today: int = town._day(clock)
	var t: Dictionary = {"id": "bk", "name": "Ashby", "staff": ["bk_w", "bk_m", "bk_tom"], "funds_copper": 0, "log": [], "hall": null, "x": 0.0, "z": 0.0, "startup": true,
		"jobs": [{"id": "bk_road1", "kind": "road", "name": "Sea Lane", "state": "open", "workers": [], "after": [], "prio": 100},
			{"id": "bk_tools", "kind": "tools", "name": "stone tools to sell", "state": "open", "workers": [], "after": [], "prio": -10, "picks_made": 0}]}
	town.towns = [t]
	town.staff = {"bk_w": {"id": "bk_w", "town": "bk", "name": "Ivo", "role": "worker", "wage_copper": 20, "paid_day": today - 1},
		"bk_m": {"id": "bk_m", "town": "bk", "name": "Dag", "role": "miner", "wage_copper": 20, "paid_day": today - 1},
		"bk_tom": {"id": "bk_tom", "town": "bk", "name": "Tom", "role": "manager", "wage_copper": 27, "paid_day": today - 1}}
	var w: Dictionary = town.staff["bk_w"]
	var m: Dictionary = town.staff["bk_m"]
	check(town._crew_can_go_unpaid(t, w) and town._crew_can_go_unpaid(t, town.staff["bk_tom"]) and town._crew_can_go_unpaid(t, m), "workers, Tom and the miner all work on unpaid (never without a job)")
	t.erase("startup")
	check(town._crew_can_go_unpaid(t, w), "an older town with no startup orders too")
	t["startup"] = true
	town.cfg["startup"]["broke_crew"] = false
	check(not town._crew_can_go_unpaid(t, w), "switched off in town.json: no unpaid work")
	town.cfg["startup"]["broke_crew"] = true
	check(not town._working_today(w), "unpaid and not marked: he stays home")
	w["broke_day"] = today
	check(town._broke_crew(w) and town._working_today(w), "marked today: he works")
	var got: Dictionary = town.take_order(w)
	check(str(got.get("kind", "")) == "tools", "his order is the stone tools (%s)" % str(got.get("id", "")))
	t["jobs"][1]["state"] = "done"
	t["jobs"][1]["workers"] = []
	got = town.take_order(w)
	check(str(got.get("id", "")) == "bk_road1", "the tools done for the day: the unpaid worker takes the road order (never without a job) (%s)" % str(got.get("id", "")))
	check(town._counts_as_hand(w, t["jobs"][1]) and town._counts_as_hand(w, t["jobs"][0]), "his hands count on every order")
	var tom: Dictionary = town.staff["bk_tom"]
	tom["broke_day"] = today
	t["yard"] = {"x": 0.0, "z": 0.0}
	town.trade = RefCounted.new()
	town.items = RefCounted.new()
	town._sell(today * DAY + 11.0 * 3600.0, [t])
	check(int(t.get("sold_day", -1)) == today and int(t.get("lot_due", -1)) == today, "an unpaid Tom still walks the yard goods to the traders")
	tom.erase("broke_day")   # Tom's day off (unpaid, not marked: he stays home); the Store Master works
	town.staff["bk_keep"] = {"id": "bk_keep", "town": "bk", "name": "Wenna", "role": "keeper", "wage_copper": 20, "paid_day": today}
	t["staff"].append("bk_keep")
	t.erase("sold_day")
	t.erase("lot_due")
	town._sell(today * DAY + 11.0 * 3600.0, [t])
	check(not town._working_today(tom) and int(t.get("sold_day", -1)) == today and int(t.get("lot_due", -1)) == today, "Tom's day off: the Store Master walks the yard lot to the traders (Lane A 37bcd57a d5: no food sold)")
	t["staff"].erase("bk_keep")
	town.staff.erase("bk_keep")
	tom["broke_day"] = today
	town.trade = null
	town.items = null
	check(town._meal_now(w, today * DAY + 18.5 * 3600.0) == "dinner" and town._meal_now(m, today * DAY + 18.5 * 3600.0) == "", "the unpaid crew eats dinner at the fire; the unmarked miner does not")
	clock += DAY
	check(not town._broke_crew(w), "the mark is for one day")
	w["paid_day"] = town._day(clock)
	check(town._working_today(w) and not town._broke_crew(w), "paid again: a normal day")

	# The wages owed are paid back from the funds above the tools reserve, one wage a day at most, the most owed first.
	w["owed_copper"] = 50
	m["owed_copper"] = 10
	var wd: int = town._wage_due(w)
	t["funds_copper"] = town._buy_reserve(t) + wd + 4
	town._pay_owed(t)
	check(int(w["owed_copper"]) == 50 - wd and int(m["owed_copper"]) == 6 and int(t["funds_copper"]) == town._buy_reserve(t), "owed paid back: Ivo a day's wage (%d) first, Dag the 4 left above the reserve" % wd)
	town._pay_owed(t)
	check(int(m["owed_copper"]) == 6, "nothing above the reserve: no pay back")

	# The town in debt is told: a Notices news line, and "How is Ashby doing?" from Tom while in debt; both change back when wages are paid.
	town.dialogue = TreeSink.new()
	town._talk = {"manager": {"roots": [{"node": "post"}], "nodes": {"post": {"text": "Hi.", "choices": [{"text": "Goodbye.", "goto": "bye"}]}, "funds": {"text": "Thin.", "choices": []}, "bye": {"text": "Bye.", "end": true}}}}
	town._debt_notice(t, true)
	check(bool(t.get("in_debt", false)) and town.family.news_lines(t).any(func(l): return str(l).contains("cannot pay wages")), "in debt: the board's Notices say so")
	check(_asks_funds(town.dialogue.trees.get("bk_tom", {})), "Tom offers \"How is Ashby doing?\" while the town is in debt")
	town._debt_notice(t, true)
	check(town.family.news_lines(t).filter(func(l): return str(l).contains("cannot pay wages")).size() == 1, "one news line, not one a day")
	town._talk = {}   # the real town_talk.json: an in-debt Tom's first page fits the client's 9 choices (dialogue_view.gd MAX_CHOICES)
	town._add_talk(town.staff["bk_tom"])
	var tom_post: Array = town.dialogue.trees["bk_tom"]["nodes"]["post"]["choices"]
	var owes: bool = tom_post.any(func(c): return bool((c.get("if", {}) as Dictionary).get("amends_owed", false)))
	var shown: int = tom_post.filter(func(c): return not (owes and (c.get("if", {}) as Dictionary).get("amends_owed", true) == false)).size()   # a choice only for no amends owed never shows beside the amends choice (G7 slice 4 friend gift)
	check(shown <= 9 and str(tom_post.back().get("text", "")) == "Goodbye." and _asks_funds(town.dialogue.trees["bk_tom"]),
		"in debt with the real talk file: Tom's first page shows %d choices at most (9 at most), Goodbye last, the funds ask kept" % shown)
	town._debt_notice(t, false)
	check(not _asks_funds(town.dialogue.trees.get("bk_tom", {})) and town.family.news_lines(t).any(func(l): return str(l).contains("pays its wages again")), "wages paid again: the choice goes, the news says so")
	print("test_town_broke_crew: %d failures" % failures)
	quit(1 if failures > 0 else 0)


func _asks_funds(tree: Dictionary) -> bool:
	for node in ["post", "yard_need"]:   # Tom asks it after "What does the town need?" (his first page is at the client's 9 choices)
		if (tree.get("nodes", {}).get(node, {}).get("choices", []) as Array).any(func(c): return str(c.get("goto", "")) == "funds"):
			return true

	return false


class TreeSink:   # a dialogue server that keeps the trees added
	var trees: Dictionary = {}

	func add_tree(npc_id: String, tree: Dictionary) -> void:
		trees[npc_id] = tree
