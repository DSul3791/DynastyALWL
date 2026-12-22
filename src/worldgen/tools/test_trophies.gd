extends SceneTree

# Island records (TODO G10 slice 1, data/items/trophies.json, server_trophies.gd): a heavier fish takes the record, a lighter one does not;
# hunting kills tell a new leader once, from hunt_min, once a species a game day; the records survive the world save set; Tobin and Cadoc
# tell them (dialogue effect "records").
#   godot --headless --path . --script res://src/worldgen/tools/test_trophies.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Trophies := preload("res://src/stream/server_trophies.gd")

var failures: int = 0
var said: Array = []


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func make(dir: String):
	var it = ItemsScript.new()
	it.send_full = func(_p, _b): pass
	it.send_slots = func(_p, _b): pass
	it.send_world_items = func(_p, _a, _r): pass
	it.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	it.send_notice = func(p, t): said.append([p, str(t)])
	it.game_seconds = func(): return 100.0 * 86400.0
	it.ground_height = func(_x, _z): return 10.0
	it.maker_name = func(p): return "Ann" if p == 1 else ("Bo" if p == 2 else "")
	it.setup(ItemTableScript.load_default(), dir)
	it.peer_connected_hello(1, "trophy-key-0001")
	it.peer_connected_hello(2, "trophy-key-0002")
	return it


func _init() -> void:
	# The record rules, pure.
	var t = Trophies.new()
	check(t.fish("k1", "Ann", "trout", 640, 3, "640 g trout") == "Ann caught a 640 g trout, a new island record.", "a first trout is a record")
	check(t.fish("k2", "Bo", "trout", 500, 3, "500 g trout") == "" and t.fish("k2", "Bo", "trout", 640, 3, "640 g trout") == "", "a lighter or equal trout is not")
	check(t.fish("k2", "Bo", "trout", 900, 3, "900 g trout") != "" and str(t.fish_best["trout"][2]) == "Bo", "a heavier one takes it")
	check(t.fish("", "X", "trout", 9000, 3, "") == "", "a catch with no character never counts")
	var told: Array = []

	for i in 6:
		told.append(t.kill("k1", "Ann", "deer", "deer", 3))

	check(told.slice(0, 4).all(func(s): return s == "") and told[4] == "Ann is the island's top deer hunter, with 5 kills." and told[5] == "", "a hunt leader is told once, at 5 kills (%s)" % str(told))

	for i in 7:
		told.append(t.kill("k2", "Bo", "deer", "deer", 3))

	check(told.slice(6).all(func(s): return s == ""), "Bo passes Ann the same game day: not told again that day")
	check(t.kill("k2", "Bo", "deer", "deer", 4) == "Bo is the island's top deer hunter, with 8 kills.", "the next day Bo's lead is told")
	check(t.kill("k1", "Ann", "rabbit", "rabbit", 4) == "", "one rabbit is not worth telling")
	for i in 4:
		t.kill("k3", "Cy", "wolf", "wolf", 5)
	check(t.kill("k3", "Cy", "wolf", "wolf", 5) == "Cy is the island's top wolf hunter, with 5 kills.", "a wolf leader reads right (no plural)")
	var back = Trophies.new()
	back.load_state(JSON.parse_string(JSON.stringify(t.save_state())))
	check(JSON.stringify(back.save_state()) == JSON.stringify(JSON.parse_string(JSON.stringify(t.save_state()))).replace("\"version\":1.0", "\"version\":1") and back.kill("k2", "Bo", "deer", "deer", 4) == "", "the records survive a save and load (Bo, told today, is not told again)")
	var said_fish: String = back.lines("fish", func(sp): return sp)
	check(said_fish.begins_with("The biggest fish on the island:") and said_fish.contains("Trout: 900 g, Bo"), "Tobin's lines (%s)" % said_fish)
	check(back.lines("hunt", func(sp): return sp).contains("Deer: Bo, 9") and not back.lines("hunt", func(sp): return sp).contains("Rabbit"), "Cadoc's lines: only leaders from 5 kills")
	check(Trophies.new().lines("hunt", func(sp): return sp) == "Nobody has hunted enough to brag about yet.", "nothing yet: Cadoc says so")

	# In the server: a hand catch is told to every player, saved with the world set.
	var dir: String = "user://test_trophies"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = make(dir)
	said.clear()
	items._trophy_fish(1, "trout", {"g": 1200})
	var to_all: Array = said.filter(func(row): return str(row[1]).contains("new island record"))
	check(to_all.size() == 2 and str(to_all[0][1]).begins_with("Ann caught a 1.20 kg"), "a record catch is told to both players (%s)" % str(said))
	check(items.trophy_lines("fish").contains("1.20 kg, Ann") and not items.trophy_lines("fish").contains("trophy-key"), "Tobin names Ann, never the character key")
	check(items.set_extras.has("trophies.json"), "the records are in the world save set")
	items._dirty = true
	items.save()
	items._finish_writer()
	var again = make(dir)
	check(again.trophy_lines("fish").contains("1.20 kg, Ann"), "after a restart the record is still there")

	print("trophies: %d failures" % failures)
	quit(1 if failures > 0 else 0)
