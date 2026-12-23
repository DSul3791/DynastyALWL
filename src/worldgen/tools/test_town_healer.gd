extends SceneTree

# The healer's rounds (src/stream/town_healer.gd, data/npcs/healer.json): sickness at the wage pay up to the town's most, the cures each
# kind takes, doses by Cooking, the gap between doses, the split pay from the town funds, empty funds, getting well alone, the keeper's list.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_healer.gd

const NpcInspect := preload("res://src/client/npc_inspect.gd")
const Healer := preload("res://src/stream/town_healer.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


class FakeTable:
	func number_of(id: String) -> int:
		return {"willow_bark_tea": 35, "stomach_tea": 33, "chamomile_tea": 34, "bandage": 7, "poultice": 8, "herb_salve": 9}.get(id, 0)

	func name_of(number: int) -> String:
		return {35: "Willow bark tea", 33: "Stomach tea", 34: "Chamomile tea", 7: "Bandage", 8: "Poultice", 9: "Herb salve"}.get(number, "?")


class FakeItems:
	var table := FakeTable.new()
	var _peer_key: Dictionary = {1: "ada", 2: "ben"}
	var pack: Dictionary = {}       # peer -> {item id: n}
	var cooking: Dictionary = {}    # peer -> level
	var coins: Dictionary = {}
	var rep: Dictionary = {}
	var temple_rep: Dictionary = {}
	var practised: int = 0

	func key_of(peer: int) -> String:
		return str(_peer_key.get(peer, ""))

	func count_fill_for(peer: int, id: String) -> int:
		return int(pack.get(peer, {}).get(id, 0))

	func take(peer: int, number: int, count: int) -> bool:
		for id in pack.get(peer, {}):
			if table.number_of(id) == number and int(pack[peer][id]) >= count:
				pack[peer][id] = int(pack[peer][id]) - count
				return true

		return false

	func working_level(peer: int, _skill: String) -> float:
		return float(cooking.get(peer, 1))

	func practice(_peer: int, _action: String, _d: float = 1.0, _own: bool = false) -> float:
		practised += 1
		return 0.1

	func add_rep(peer: int, npc_id: String, points: int) -> void:
		rep["%d|%s" % [peer, npc_id]] = int(rep.get("%d|%s" % [peer, npc_id], 0)) + points

	func add_group_rep(peer: int, _group: String, points: int) -> void:
		temple_rep[peer] = int(temple_rep.get(peer, 0)) + points

	func add_coins(peer: int, copper: int, _source: String = "") -> void:
		coins[peer] = int(coins.get(peer, 0)) + copper

	func _coin_words(copper: int) -> String:
		return "%d copper" % copper


class FakeNpcs:
	var npcs: Dictionary = {}


class FakeFamily:
	var news: Array = []

	func add_news(_t: Dictionary, text: String) -> void:
		news.append(text)


class FakeTown:
	var npcs = FakeNpcs.new()
	var family = FakeFamily.new()
	var rosters: int = 0
	var roster_changed: Callable = func() -> void: rosters += 1
	var staff: Dictionary = {}
	var towns: Array = []
	var items = FakeItems.new()
	var now_s: float = 0.0
	var _dirty: bool = false
	var logged: Array = []

	func town_of(id: String) -> Dictionary:
		for t in towns:
			if str(t["id"]) == id:
				return t

		return {}

	func _now() -> float:
		return now_s

	func _day(seconds: float) -> int:
		return int(floor(seconds / 86400.0))

	func _log(_t: Dictionary, text: String) -> void:
		logged.append(text)


func _init() -> void:
	var town := FakeTown.new()
	var t: Dictionary = {"id": "t1", "staff": [], "funds_copper": 100, "temple": {"state": "built"}}
	town.towns.append(t)

	for i in 12:
		var id: String = "npc%d" % i
		town.staff[id] = {"id": id, "town": "t1", "name": "Person %d" % i, "role": "worker" if i > 0 else "temple_keeper"}
		t["staff"].append(id)
		town.npcs.npcs[id] = {"id": id}

	var healer := Healer.new(town)
	check(not healer.cfg.is_empty(), "healer.json loads")
	healer.roll = func() -> float: return 0.0   # everyone rolls sick
	var no_temple: Dictionary = {"id": "t0", "staff": ["npc1", "npc2"]}
	healer.day(no_temple)
	check(no_temple.get("sick", {}).is_empty(), "before the temple stands nobody falls sick")
	healer.day(t)
	check(town.family.news.size() == 2 and str(town.family.news[0]).contains("is sick with"), "the board's Notices say who fell sick")
	town.family.news.clear()
	check((t["sick"] as Dictionary).size() == 2, "at most 1 + 11 / 6 = 2 sick at once (%d)" % (t["sick"] as Dictionary).size())
	check(not (t["sick"] as Dictionary).has("npc0"), "the temple keeper never falls sick")
	check(healer.list_text(t).contains("Bring"), "the keeper's list says what to bring")

	var who: String = str((t["sick"] as Dictionary).keys()[0])
	check(town.rosters == 1 and str(town.npcs.npcs[who].get("sick", "")).contains("|"), "new sickness tags the walking NPC once and resends the roster")
	t["sick"][who]["kind"] = "fever"
	healer.sync_tags(t)
	check(str(town.npcs.npcs[who]["sick"]) == "fever|Willow bark tea", "the tag says the kind and the cure (%s)" % str(town.npcs.npcs[who]["sick"]))
	var rosters_now: int = town.rosters
	healer.sync_tags(t)
	check(town.rosters == rosters_now, "no change, no roster resend")
	check(NpcInspect.line("Bera", "fever|Willow bark tea", 10.0) == "Bera\n(sick: fever)", "Inspect below Cooking 24: the kind only")
	check(NpcInspect.line("Bera", "fever|Willow bark tea", 24.0).ends_with("Cure: Willow bark tea"), "Inspect from Cooking 24 names the cure")
	check(NpcInspect.line("Bera", "", 80.0) == "Bera", "Inspect on a well person: the name only")
	var feet := Vector3(0.0, 10.0, 0.0)
	check(NpcInspect.ray_hits(Vector3(0.0, 11.6, 1.5), Vector3(0.0, 0.0, -1.0), feet) > 0.0, "a level look at a person 1.5 m away names them (eye at 1.6 m)")
	check(NpcInspect.ray_hits(Vector3(0.0, 11.6, 1.0), Vector3(0.0, -0.8, -1.0), feet) > 0.0, "a look down at their chest names them")
	check(NpcInspect.ray_hits(Vector3(0.0, 11.6, 1.5), Vector3(0.6, 0.0, -1.0), feet) < 0.0, "a look past their side does not")
	check(NpcInspect.ray_hits(Vector3(0.0, 11.6, 1.5), Vector3(0.0, 0.0, 1.0), feet) < 0.0, "a person behind the player is not named")
	check(NpcInspect.ray_hits(Vector3(0.0, 11.6, 2.0), Vector3(0.0, 0.8, -1.0), feet) < 0.0, "a look over their head does not")
	check(healer.talk(1, who, -1)["text"].contains(str(healer.cfg["say_none"])), "with nothing that helps, the person says so")
	town.items.pack[1] = {"willow_bark_tea": 1}
	check(healer.talk(1, who, 1)["text"] == "" and int(town.items.pack[1]["willow_bark_tea"]) == 1, "a tea that came after the talk opened is not given by Goodbye (the list shown is kept)")
	check(healer.talk(1, who, 0).is_empty(), "a choice with no sick list open goes to the normal talk")
	healer.talk(1, who, -1)
	check(healer.talk(1, who, 1)["end"] and healer.talk(1, who, -1).is_empty(), "Something else: the next talk opens the normal tree (board word, goods)")
	check(not healer.talk(1, who, -1).is_empty(), "and the talk after that is the sick list again")
	check(healer.give(1, who, "bandage") == str(healer.cfg["say_none"]), "a bandage does not cure a fever")

	town.items.pack[1] = {"willow_bark_tea": 3}
	town.items.pack[2] = {"willow_bark_tea": 1}
	var opened: Dictionary = healer.talk(1, who, -1)
	check((opened["choices"] as Array).size() == 3 and str(opened["choices"][0]).contains("Willow bark tea"), "one choice for the tea in the pack, Something else and Goodbye")
	check(healer.talk(1, who, 0)["text"] == str(healer.cfg["say_dose"]), "the first dose at low Cooking helps, one more is needed")
	check(int(town.items.pack[1]["willow_bark_tea"]) == 2, "the dose came out of the pack")
	check(town._dirty, "a dose marks the town for saving")
	check(healer.give(2, who, "willow_bark_tea") == str(healer.cfg["say_wait"]), "a second dose too soon is refused, from anyone")
	town.now_s += 1.3 * 3600.0
	var said: String = healer.give(2, who, "willow_bark_tea")
	check(said.contains("6 copper"), "the second dose cures; the pay splits 12 between two healers (%s)" % said)
	check(int(town.items.coins.get(1, 0)) == 6 and int(town.items.coins.get(2, 0)) == 6 and int(t["funds_copper"]) == 88, "each healer got 6 copper from the town funds")
	check(healer.sick_kind(who) == "", "the person is well")
	check(str(town.npcs.npcs[who]["sick"]) == "", "the cure clears the Inspect tag")
	check(town.family.news.size() == 1 and str(town.family.news[0]).ends_with("tended %s." % str(town.staff[who]["name"])), "the board's Notices say who tended whom (%s)" % str(town.family.news))
	check(int(town.items.temple_rep.get(2, 0)) == 1 and int(town.items.rep.get("1|" + who, 0)) == 1, "the curer gains temple standing; each dose gave standing with the person")
	check(town.items.practised == 2, "each dose practised Cooking")

	var other: String = str((t["sick"] as Dictionary).keys()[0])
	t["sick"][other]["kind"] = "wound"
	t["funds_copper"] = 0
	town.items.cooking[1] = 50
	town.items.pack[1]["bandage"] = 1
	said = healer.give(1, other, "bandage")
	check(said == str(healer.cfg["say_cured_free"]), "at Cooking 49 one bandage cures; empty funds pay nothing (%s)" % said)

	t["healer_book"] = {"ada": 9}
	town.items.cooking[1] = 74
	check(healer.list_text(t, 1).begins_with(str(healer.cfg["say_healer"])) == false, "9 cures: no healer greeting yet")
	var third: String = "npc7"
	t["sick"][third] = {"kind": "wound", "day": int(town.now_s / 86400.0), "dose": {}, "last_s": -1.0e9}
	town.items.pack[1]["bandage"] = 1
	healer.give(1, third, "bandage")
	check(healer.list_text(t, 1).begins_with(str(healer.cfg["say_healer"])), "Cooking 74 and 10 cures: the keeper greets the healer")
	check(str(town.family.news.back()).ends_with("is the town healer."), "the board names the new town healer once")
	var count: int = town.family.news.size()
	t["sick"][third] = {"kind": "wound", "day": int(town.now_s / 86400.0), "dose": {}, "last_s": -1.0e9}
	town.items.pack[1]["bandage"] = 1
	healer.give(1, third, "bandage")
	check(town.family.news.size() == count + 1, "the healer line is not said again")
	healer.peer_left(1)
	check(healer._offers.is_empty() and healer._pass.is_empty(), "a player who leaves leaves no talk state")

	healer.roll = func() -> float: return 0.99   # nobody new falls sick
	t["sick"]["npc5"] = {"kind": "stomach", "day": 0, "dose": {}, "last_s": -1.0e9}
	t["sick"]["npc6"] = {"kind": "fever", "day": 0, "dose": {}, "last_s": -1.0e9}
	town.now_s = 3.0 * 86400.0
	check(healer.sick_kind("npc6") == "", "well alone on the third day with no wage day between (a day off)")
	healer.day(t)
	check(not (t["sick"] as Dictionary).has("npc5"), "after 3 game days a sick person is well alone")
	check(healer.list_text(t) == str(healer.cfg["say_list_none"]), "with nobody sick, the keeper says so")

	var old: Dictionary = {"id": "t2", "staff": ["npc3"]}
	check(Healer.new(town).sick_kind("npc3") == "", "a town saved before the healer's rounds has nobody sick")
	healer.day(old)
	check(old.get("sick", {}).is_empty(), "an old town loads and rolls with no fault")

	print("test_town_healer: %d fail" % failures)
	quit(1 if failures > 0 else 0)
