extends SceneTree

# The town notice (TOWN_FOUNDING_AUTOBUILD_PLAN.md S3; src/stream/town_notice.gd): the text names the town, its stage, the order in hand with
# its pieces, the next building on the ladder, the goods the site waits for, what the next stage needs and Tom's last callback; no funds.
# Tom says it ({"notice": "say"}); the sign's page opens only near it and only once it is built; the talk request for "notice:" goes there.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_notice.gd

const TownScript := preload("res://src/stream/server_town.gd")
const DialogueScript := preload("res://src/stream/server_dialogue.gd")
const DIR := "user://test_town_notice"

var failures: int = 0


class FakeItems:
	var at: Vector3 = Vector3(100.0, 0.0, 92.0)

	func crew_site_needs(_id: int) -> Dictionary:
		return {"needs": [["lumber", 12], ["stone", 30]]}

	func position_of(_peer: int) -> Variant:
		return at

	func name_town_piece(_id: int, _text: String) -> void:
		pass


class FakeTalk:
	var said: Array = []
	var send_say: Callable


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var town = TownScript.new()
	town.setup(DIR)
	town.towns = []
	town.staff = {}
	town.items = FakeItems.new()
	var talk := FakeTalk.new()
	talk.send_say = func(peer, id, name, text, _voice, choices, ends): talk.said.append({"peer": peer, "id": id, "name": name, "text": text, "choices": choices, "ends": ends})
	town.dialogue = talk
	var t: Dictionary = {"id": "town_1", "name": "Riverholt", "funds_copper": 1794, "stage": 0, "staff": ["tom"], "jobs": []}
	town.towns.append(t)
	town.staff["tom"] = {"id": "tom", "town": "town_1", "name": "Tom", "role": "manager"}

	var early: String = town.notice.text(t)
	check(early.contains("Riverholt") and early.contains("looking over the land"), "before Pax's plan: name and 'looking over the land' (%s)" % early)

	t["centre"] = {"stone": [100.0, 100.0], "dir": 0.0, "hall_site": [114.0, 100.0], "half_m": 15.0}
	t["town_hall"] = {"state": "placing"}
	t["jobs"] = [
		{"id": "r1", "kind": "road", "name": "Sea Lane", "state": "done", "workers": [], "prio": 100},
		{"id": "b1", "kind": "build", "works": "town_hall", "name": "the town hall", "state": "working", "workers": ["bran"], "prio": 430, "site": 5, "built_n": 9, "sites": [[6, 0, 0], [7, 0, 0]], "waiting": [], "stock": {"stone": 10}},
		{"id": "b2", "kind": "build", "works": "camp", "camp": true, "name": "the town camp", "state": "open", "workers": [], "prio": -20}]
	t["stage_short"] = "hamlet needs 10 residents (7)"
	t["checks"] = [{"hour": 9, "worker": "Bran", "order": "the inn site", "reason": "no progress in an hour"}]
	var said: String = town.notice.text(t)
	check(said.contains("a settlement"), "the stage (%s)" % said)
	check(said.contains("Building now: the town hall (9 of 12 pieces up)"), "the order in hand with its pieces")
	check(said.contains("Next: the inn"), "the next building on the ladder")
	check(said.contains("12 lumber") and said.contains("20 stone"), "the goods the site waits for, less the stock in hand")
	check(said.contains("To grow: the hamlet needs 10 residents (7)"), "what the next stage needs")
	check(said.contains("Tom called Bran back from the inn site at 9 AM: no progress in an hour."), "Tom's last callback")
	check(not said.contains("1794") and not said.to_lower().contains("funds"), "no funds on the notice")
	check(town.notice.effect(1, "tom") == said, "Tom says the same notice")
	check(town.notice.effect(1, "nobody") == "The town has no news yet.", "a stranger's id: no news")

	town.notice.talk(7, "notice:55", -1)
	check(talk.said.is_empty(), "the sign is not built yet: no page")
	t["town_notice"] = {"state": "built", "id": 55, "spot": [100.0, 92.0]}
	town.notice._last.clear()
	town.notice.talk(7, "notice:55", -1)
	check(talk.said.size() == 1 and str(talk.said[0]["text"]) == said and str(talk.said[0]["name"]) == "Town notice", "near the built sign: the page with the notice")
	town.notice._last.clear()
	town.notice.talk(7, "notice:55", 0)
	check(talk.said.size() == 2 and bool(talk.said[1]["ends"]), "Leave closes the page")
	(town.items as FakeItems).at = Vector3(100.0, 0.0, 80.0)
	town.notice._last.clear()
	town.notice.talk(7, "notice:55", -1)
	check(talk.said.size() == 2, "12 m from the sign: no page")

	var dlg = DialogueScript.new()
	var opened: Array = []
	dlg.notice_talk = func(peer, id, choice): opened.append([peer, id, choice])
	dlg.talk(7, "notice:55", -1)
	check(opened == [[7, "notice:55", -1]], "the talk request for a notice goes to the notice's page (%s)" % str(opened))

	var talk_cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town_talk.json"))

	for role in ["manager", "planner"]:
		var nodes: Dictionary = talk_cfg["roles"][role]["nodes"]
		var texts: Array = (nodes["post"]["choices"] as Array).map(func(c): return str(c["text"]))
		check(texts.has("What is the town working on?") and nodes.has("notice") and str(nodes["notice"]["effects"][0].get("notice", "")) == "say", "%s asks for the notice" % role)

	print("test_town_notice: %d failures" % failures)
	quit(1 if failures > 0 else 0)
