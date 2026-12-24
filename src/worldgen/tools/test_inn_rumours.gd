extends SceneTree

# G17 inn life, slice 1 (22 Dec 2026): the innkeeper's "Any news?" (town_talk.json innkeeper node "news", effect inn_rumour) tells one
# rumour a game day: the nearest copper, tin or iron source within reach, or the nearest ruin (ServerDialogue.inn_rumour).
#   godot --headless --path . --script res://src/worldgen/tools/test_inn_rumours.gd

const DialogueScript := preload("res://src/stream/server_dialogue.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeContext:
	extends RefCounted
	var deposits: Array = []

	func deposits_near(x: float, z: float, reach: float) -> PackedInt32Array:
		var out: PackedInt32Array = PackedInt32Array()

		for n in deposits.size():
			if Vector2(float(deposits[n]["x"]), float(deposits[n]["z"])).distance_to(Vector2(x, z)) <= reach:
				out.append(n)

		return out


class FakeItems:
	extends RefCounted
	var day: int = 10
	var resource_context = null

	func _game_day() -> int:
		return day


class FakeRuins:
	extends RefCounted
	var line: String = "An old ruin stands about 2 km north of here."

	func where_line(_from: Vector3) -> String:
		return line


class FakeNpcs:
	extends RefCounted
	var npcs: Dictionary = {"inn_a": {"id": "inn_a", "pos": Vector3.ZERO}}


func _init() -> void:
	var rc: FakeContext = FakeContext.new()
	rc.deposits = [
		{"metal": "copper", "x": 1000.0, "z": 0.0},    # 1 km east
		{"metal": "copper", "x": 0.0, "z": 2500.0},    # farther: not named
		{"metal": "tin", "x": 50.0, "z": 0.0},         # too near the inn: not a rumour
		{"metal": "iron", "x": 0.0, "z": -9000.0},     # past ore_far_m
	]
	var fake: FakeItems = FakeItems.new()
	fake.resource_context = rc
	var dlg = DialogueScript.new()
	dlg.items = fake
	dlg.ruins = FakeRuins.new()
	dlg.npcs = FakeNpcs.new()
	var cfg: Dictionary = dlg._rumour_cfg()
	check(float(cfg.get("ore_far_m", 0.0)) > 0.0 and (cfg.get("metals", []) as Array).has("copper"), "town.json inn_staff.rumours is read")

	var copper: String = dlg._ore_rumour(cfg, "copper", Vector3.ZERO)
	check(copper.contains("copper") and copper.contains("1 km east"), "the nearest copper source, with its way: %s" % copper)
	check(dlg._ore_rumour(cfg, "tin", Vector3.ZERO) == "", "a source next to the inn is no rumour")
	check(dlg._ore_rumour(cfg, "iron", Vector3.ZERO) == "", "a source past ore_far_m is no rumour")

	var heard: Dictionary = {}

	for day in 8:
		fake.day = day
		var said: String = dlg.inn_rumour("player_x", Vector3.ZERO)
		check(said != "" and said == dlg.inn_rumour("player_x", Vector3.ZERO), "day %d: one rumour all day: %s" % [day, said])
		heard[said] = true

	check(heard.size() == 2, "the known rumours take turns by day: copper and the ruin (%d kinds)" % heard.size())

	dlg.ruins.line = "I know of no ruins within a day's walk."
	rc.deposits = []
	check(dlg.inn_rumour("player_x", Vector3.ZERO) == "", "nothing known: no rumour (the node's own \"No news today.\")")
	dlg.lost_word = func(_key: String, _post: Vector3) -> String: return "Aldo left by the east side."
	check(dlg.inn_rumour("player_x", Vector3.ZERO) == "Aldo left by the east side.", "a man lost from the town comes before any rumour (server_lost.gd word_at)")
	dlg.lost_word = Callable()

	rc.deposits = [{"metal": "copper", "x": 1000.0, "z": 0.0}]
	dlg._line_over = ""
	dlg._apply(7, "player_x", "inn_a", [{"inn_rumour": true}])
	check(str(dlg._line_over).contains("copper"), "the inn_rumour effect says the rumour in place of the node's text")

	var talk: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town_talk.json"))
	var inn: Dictionary = talk["roles"]["innkeeper"]["nodes"]
	var asks: bool = (inn["post"]["choices"] as Array).any(func(c): return str(c.get("goto", "")) == "news")
	check(asks and (inn["news"]["effects"] as Array).any(func(e): return e.has("inn_rumour")), "the innkeeper has \"Any news?\" with the inn_rumour effect")

	print("inn rumours: %d failures" % failures)
	quit(1 if failures > 0 else 0)
