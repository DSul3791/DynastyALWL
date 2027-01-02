extends SceneTree

# The first hour of a new player with the town (town-health/FIRST_HOUR.md cures 2, 3, 4, 5, 8, 11; coordinator 1 Jan 2027):
# - Tom's "What does the town need?" with the yard full names the chalk square only once it is marked and the Store Master has coin, else
#   the job board only once its Sign stands and the town has coin, else nothing more.
# - "Will you work for me?" only with 2 copper or more in the purse; "A game at the table?" only while he holds an inn seat.
# - The guard on night watch answers "Where can I sleep tonight?" (20:00-06:00); asleep barks say when the town wakes.
# - Greetings and Tom's advice say nothing false on day 1.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_first_hour.gd

const TownScript := preload("res://src/stream/server_town.gd")
const TownYardBuy := preload("res://src/stream/town_yard_buy.gd")
const StaticProvider := preload("res://src/stream/static_provider.gd")
const DIR := "user://test_town_first_hour"
const DAY := 86400.0

var failures: int = 0
var clock: float = 300.0 * DAY + 9.0 * 3600.0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FullTable:
	func number_of(id: String) -> int:
		return 4 if id == "log" else (1 if id == "stone" else 0)

	func id_of(number: int) -> String:
		return "log" if number == 4 else ("stone" if number == 1 else "")

	func group_members(_number: int) -> PackedInt32Array:
		return PackedInt32Array()

	func entry(item: String) -> Dictionary:
		return {"value": 1, "sell_lot": 60} if item == "stone" else {"value": 3, "sell_lot": 1}


# A full yard: every pile holds 500.
class FullItems:
	var table := FullTable.new()

	func crew_pile_count(_pile: int, _town: String) -> int:
		return 500

	func town_item_id(number: int) -> String:
		return table.id_of(number)


func _make() -> Array:
	var town = TownScript.new()
	town.game_seconds = func(): return clock
	town.ground_height = func(_x, _z): return 10.0
	town.setup(DIR)
	town.items = FullItems.new()
	town.cfg["yard_buy"] = {"logs": 40, "stone": 200}
	var t: Dictionary = {"id": "fh", "name": "Ashby", "staff": ["fh_tom", "fh_alys"], "funds_copper": 5000, "log": [], "jobs": [], "hall": null, "x": 0.0, "z": 0.0,
		"centre": {"stone": [0.0, 0.0]}, "goods_sold": true, "yard": {"x": 0.0, "z": 0.0, "dir": 0.0, "half_w": 15.0, "half_l": 20.0, "piles": {"4": 4, "1": 1}, "pile_order": ["4"], "goods": ["1"]}}
	town.towns = [t]
	town.staff = {"fh_tom": {"id": "fh_tom", "town": "fh", "name": "Tom", "role": "manager", "wage_copper": 27},
		"fh_alys": {"id": "fh_alys", "town": "fh", "name": "Alys", "role": "keeper", "wage_copper": 30}}
	return [town, t]


func _test_tom_points() -> void:
	var made: Array = _make()
	var town = made[0]
	var t: Dictionary = made[1]
	var yb = TownYardBuy.new(town.board)
	var said: String = yb.effect(7, t, "yard_need")
	check(said.begins_with("The yard is full") and not said.contains("chalk") and not said.contains("job board"), "yard full, no square, no Sign: nothing more is named (%s)" % said)
	town.cfg["deposit"] = {"on": true}
	t["zones"] = {"dropoff": {"x": 5.0, "z": 5.0}}
	said = yb.effect(7, t, "yard_need")
	check(said.contains("chalk square"), "the square is marked and the Store Master has coin: Tom names it (%s)" % said)
	t["funds_copper"] = 0
	said = yb.effect(7, t, "yard_need")
	check(not said.contains("chalk square") and not said.contains("job board"), "no coin in the till: no promise (%s)" % said)
	t["funds_copper"] = 5000
	t.erase("zones")
	t["job_board"] = {"state": "built", "id": 77}
	said = yb.effect(7, t, "yard_need")
	check(said.contains("job board") and not said.contains("chalk"), "no square, the Sign stands, coin: the job board (%s)" % said)
	t["job_board"]["state"] = "site"
	said = yb.effect(7, t, "yard_need")
	check(not said.contains("job board"), "a Sign not yet built is never named (%s)" % said)


func _test_conditions() -> void:
	var sp = StaticProvider.new()
	var dlg_src: String = FileAccess.get_file_as_string("res://src/stream/server_dialogue.gd")   # the live talk builds these hooks; a missing one hides the choice for all
	check(dlg_src.contains("\"coins\": func() -> int: return int(items.coins_of(peer))") and dlg_src.contains("\"inn_seated\": func() -> bool: return inn_cards.seated(self, npc_id)"), "server_dialogue gives the talk its purse and inn seat hooks")
	check(not sp.test({"coins_at_least": 2}, {"coins": func() -> int: return 1}), "1 copper: the hire choice is hidden")
	check(sp.test({"coins_at_least": 2}, {"coins": func() -> int: return 2}), "2 copper: the hire choice shows")
	check(not sp.test({"coins_at_least": 2}, {}), "no purse hook: hidden")
	check(sp.test({"inn_seated": true}, {"inn_seated": func() -> bool: return true}) and not sp.test({"inn_seated": true}, {"inn_seated": func() -> bool: return false}), "the table game shows only while he holds an inn seat")
	check(sp.test({"hour_between": [20, 6]}, {"hour": 23.0}) and sp.test({"hour_between": [20, 6]}, {"hour": 3.0}) and not sp.test({"hour_between": [20, 6]}, {"hour": 12.0}), "the night choice: 20:00 to 06:00")


# World-looks item 2: every outfit the town roster names is a real row with clothes on the body, not only boots and a pack.
func _test_outfits() -> void:
	var outfits: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/outfits.json"))
	var town_src: String = FileAccess.get_file_as_string("res://data/npcs/town.json")
	var rx := RegEx.create_from_string("\"outfit\": \"([a-z_]+)\"")
	var names: Dictionary = {}

	for m in rx.search_all(town_src):
		names[m.get_string(1)] = true

	for o in names:
		var worn: Array = outfits.get(o, [])
		check(worn.size() >= 3 and worn.any(func(i): return str(i).contains("shirt") or str(i).contains("tunic") or str(i).contains("dress") or str(i).contains("jerkin") or str(i).contains("apron")), "outfit %s is dressed: %s" % [o, str(worn)])


func _test_talk_data() -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town_talk.json"))
	var roles: Dictionary = d["roles"]
	var hires: int = 0
	var games: int = 0

	for r in roles:
		var zz: Array = roles[r]["barks"].get("asleep", [])
		check(zz.size() > 0 and zz.all(func(l): return not str(l).contains("dawn") and not str(l).contains("start work")), "%s: asleep lines are true at any hour (a night guard sleeps by day): %s" % [r, str(zz)])

		for c in roles[r]["nodes"]["post"]["choices"]:
			if str(c["text"]) == "Will you work for me?":
				hires += 1
				check(int(c.get("if", {}).get("coins_at_least", 0)) == 2, "%s: the hire choice needs 2 copper" % r)

			if str(c["text"]) == "A game at the table?":
				games += 1
				check(bool(c.get("if", {}).get("inn_seated", false)), "%s: the table game needs an inn seat" % r)

	check(hires >= 2 and games >= 9, "hire and table choices found (%d, %d)" % [hires, games])
	var guard: Dictionary = roles["guard"]["nodes"]
	var night: Array = (guard["post"]["choices"] as Array).filter(func(c): return str(c.get("goto", "")) == "night_sleep")
	check(night.size() == 1 and (night[0]["if"]["hour_between"] as Array).map(func(x): return int(x)) == [20, 6] and guard.has("night_sleep") and str(guard["post"]["choices"].back()["text"]) == "Goodbye.", "the guard: a night choice before Goodbye")
	var greet: Array = roles["manager"]["barks"]["greeting"] + roles["keeper"]["barks"]["greeting"]
	check(not str(greet).contains("Business is good") and not str(greet).contains("crates"), "no false greeting on day 1 (%s)" % str(greet))
	check(not str(roles["manager"]["nodes"]["advice"]["text"]).contains("stone tools each morning"), "Tom's advice points to the town's needs")


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for f in ["town.json", "town.json.prev", "town.json.tmp"]:
		DirAccess.remove_absolute(DIR.path_join(f))

	_test_tom_points()
	_test_conditions()
	_test_talk_data()
	_test_outfits()
	print("test_town_first_hour: %d failures" % failures)
	quit(1 if failures > 0 else 0)
