extends SceneTree

# The town notice every player reads (town founding review F3, slice S3; src/stream/town_notice.gd): its lines, Tom's and Pax's choice,
# the {"board": "notice"} answer, and the line on the job board's Notices page.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_notice.gd

const TownScript := preload("res://src/stream/server_town.gd")
const Notice := preload("res://src/stream/town_notice.gd")
const DIR := "user://test_town_notice"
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
	var today: int = town._day(clock)
	var t: Dictionary = {"id": "nt", "name": "Riverholt", "staff": ["nt_tom", "nt_pax", "nt_w"], "funds_copper": 0, "log": [], "hall": null, "x": 0.0, "z": 0.0, "stage": 0,
		"radius_m": 200.0, "reserve_m": 1500.0, "jobs": [], "works": []}
	town.towns = [t]
	town.staff = {"nt_tom": {"id": "nt_tom", "town": "nt", "name": "Tom", "role": "manager"}, "nt_pax": {"id": "nt_pax", "town": "nt", "name": "Pax", "role": "planner"},
		"nt_w": {"id": "nt_w", "town": "nt", "name": "Bran", "role": "worker"}}

	# 1. A new town: its name and stage, the first orders, what the next stage needs.
	var lines: Array = Notice.lines(town, t)
	var short: String = town.growth.short_of(t)
	check(str(lines[0]) == "Riverholt, a settlement." and str(lines[1]) == "Work now: the town's first orders.", "a new town: name, stage, first orders (%s)" % str(lines))
	check(short != "" and lines.size() > 2 and str(lines[2]) == short.left(1).to_upper() + short.substr(1) + ".", "what the next stage needs (%s)" % str(lines))

	# 2. Orders: the first not-done order; with build orders, the first with its pieces and the next one; a done order left out.
	t["jobs"] = [{"id": "nt_road1", "kind": "road", "name": "Sea Lane", "state": "open", "workers": [], "prio": 100}]
	check(str(Notice.lines(town, t)[1]) == "Work now: Sea Lane.", "no build order: the first order")
	t["jobs"].append({"id": "nt_hall_build", "kind": "build", "name": "the town hall", "state": "working", "workers": ["nt_w"], "prio": 430, "site": 5, "sites": [[6], [7], [8]], "built_n": 2})
	t["jobs"].append({"id": "nt_inn_build", "kind": "build", "name": "the inn", "state": "open", "workers": [], "prio": 431, "sites": [], "site": 9, "built_n": 0})
	t["jobs"].append({"id": "nt_pav_build", "kind": "build", "name": "the pavilion", "state": "done", "workers": [], "prio": 1})
	lines = Notice.lines(town, t)
	check(str(lines[1]) == "Building now: the town hall (2 of 6 pieces)." and str(lines[2]) == "Next: the inn.", "building now with its pieces, and next; a done order not shown (%s)" % str(lines))
	t["jobs"].append({"id": "nt_mill", "kind": "build", "name": "the sawmill", "state": "open", "workers": [], "prio": 400, "site": 3})
	check(str(Notice.lines(town, t)[1]) == "Building now: the sawmill.", "a one-site building: no piece count, low prio first")
	t["jobs"].pop_back()
	t["jobs"][1]["go"] = {"back": true}   # the last piece built, leftovers carried back: the site is not counted again
	t["jobs"][1]["sites"] = []
	t["jobs"][1]["built_n"] = 6
	check(str(Notice.lines(town, t)[1]) == "Building now: the town hall (6 of 6 pieces).", "leftovers carried back: no extra piece (%s)" % str(Notice.lines(town, t)[1]))
	t["jobs"][1].erase("go")
	t["jobs"][1]["sites"] = [[6], [7], [8]]
	t["jobs"][1]["built_n"] = 2
	t["jobs"][1]["parked"] = true
	check(str(Notice.lines(town, t)[1]).begins_with("Building now: the inn") and str(Notice.lines(town, t)[2]) == "Next: the town hall.", "a parked building goes after the one going up (%s)" % str(Notice.lines(town, t)))
	t["jobs"][2]["day_hold"] = today   # the inn held today as well
	check(str(Notice.lines(town, t)[1]) == "Building paused: the town hall (2 of 6 pieces).", "every building parked or held: paused (%s)" % str(Notice.lines(town, t)[1]))
	t["jobs"][1].erase("parked")
	check(str(Notice.lines(town, t)[1]).begins_with("Building now: the town hall") and str(Notice.lines(town, t)[2]) == "Next: the inn.", "a building held today goes after the one going up")
	t["jobs"][2].erase("day_hold")
	var road_only: Dictionary = {"id": "nt", "name": "Riverholt", "jobs": [{"id": "nt_road1", "kind": "road", "prio": 401}], "staff": [], "works": []}
	check(str(Notice.lines(town, road_only)[1]) == "Work now: the road to the storage yard.", "an order with no name: words for it")

	# 3. The last callback: today's or yesterday's, never older; no funds or ledger in the notice.
	t["checks"] = [[today, 9, "nt_inn_build", "build", "Bran", 10.0, 20.0, "no progress in an hour"]]
	lines = Notice.lines(town, t)
	check(str(lines.back()) == "Last callback: Tom called Bran back from the inn: no progress in an hour (day %d, 9:00)." % (today + 1), "the callback line (%s)" % str(lines.back()))
	t["checks"] = [[today - 3, 9, "nt_inn_build", "build", "Bran", 10.0, 20.0, "no progress in an hour"]]
	t["funds_copper"] = 777
	lines = Notice.lines(town, t)
	check(not str(lines.back()).begins_with("Last callback") and not "\n".join(lines).contains("777"), "an old callback not shown; no funds")

	# 4. Tom and Pax have the choice; a worker does not. The answer is the notice; the board's Notices page has it.
	town.dialogue = TreeSink.new()
	var tree: Dictionary = {"roots": [{"node": "post"}], "nodes": {"post": {"text": "Hi.", "choices": [{"text": "About?", "goto": "post"}, {"text": "Goodbye.", "goto": "bye"}]}, "bye": {"text": "Bye.", "end": true}}}
	town._talk = {"manager": tree.duplicate(true), "planner": tree.duplicate(true), "worker": tree.duplicate(true)}

	for id in ["nt_tom", "nt_pax", "nt_w"]:
		town._add_talk(town.staff[id])

	var pax_post: Array = town.dialogue.trees["nt_pax"]["nodes"]["post"]["choices"]
	check(str(pax_post[pax_post.size() - 2]["text"]) == Notice.CHOICE and str(pax_post.back()["text"]) == "Goodbye." and not pax_post[pax_post.size() - 2].has("if")
		and (town.dialogue.trees["nt_pax"]["nodes"]["town_notice"]["effects"] as Array).has({"board": "notice"}), "Pax: the choice before Goodbye, for every player")
	var tom_nodes: Dictionary = town.dialogue.trees["nt_tom"]["nodes"]
	var tom_has := func(node: String) -> bool: return (tom_nodes.get(node, {}).get("choices", []) as Array).any(func(c): return str(c["text"]) == Notice.CHOICE)
	check(tom_nodes.has("yard_need") and str(tom_nodes["yard_need"]["choices"][0]["text"]) == Notice.CHOICE and not tom_nodes["yard_need"]["choices"][0].has("if")
		and not tom_has.call("post") and not tom_has.call("yard_give") and (tom_nodes["town_notice"]["effects"] as Array).has({"board": "notice"}),
		"Tom: the choice after \"What does the town need?\" (his first page is at the client's 9), not on yard_give")

	check(not (town.dialogue.trees["nt_w"]["nodes"]["post"]["choices"] as Array).any(func(c): return str(c["text"]) == Notice.CHOICE), "a worker: no such choice")
	town.items = RefCounted.new()
	var said: String = town.board.effect(3, "nt_tom", "notice")
	check(said == "\n".join(Notice.lines(town, t)) and said.contains("Building now: the town hall"), "Tom's answer is the notice (%s)" % said)
	check(town.board.notices(t, 3).has("Riverholt, a settlement."), "the board's Notices page has it")
	check(str(tom_nodes["yard_need"]["choices"][1]["text"]) == Notice.FOOD_CHOICE and (tom_nodes["town_food"]["effects"] as Array).has({"board": "food"}),
		"Tom: \"How is the town's food?\" after the notice (food plan 3.15)")
	check(town.board.effect(3, "nt_tom", "food") == "I have not counted the larder yet. Ask me again tomorrow.", "before the first day's count: he says so")
	t["food_days"] = 6.2
	t["food_level"] = "yellow"
	check(town.board.effect(3, "nt_tom", "food").begins_with("The larder holds 6.2 days of food (running low)."), "then the larder's days and how it stands (%s)" % town.board.effect(3, "nt_tom", "food"))

	print("test_town_notice: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


class TreeSink:   # a dialogue server that keeps the trees added
	var trees: Dictionary = {}

	func add_tree(npc_id: String, tree: Dictionary) -> void:
		trees[npc_id] = tree
