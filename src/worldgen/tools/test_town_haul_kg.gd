extends SceneTree

# A builders' trip by weight (town_haul_kg.gd; coordinator 28 Dec 2026, the hall laid by day 7): by hand hand_kg a builder, by cart cart_kg,
# by wagon works.wagon.load_kg, for at most sites_most sites; logs and the switch off keep StoreMaster.fetch_size.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_haul_kg.gd

const Haul := preload("res://src/stream/town_haul_kg.gd")
const StoreMaster := preload("res://src/stream/town_store_master.gd")

var failures: int = 0


class FakeItems:
	extends RefCounted
	var kg: Dictionary = {"copper_nails": 0.01, "lumber": 3.0, "stone": 0.5}

	func crew_item_kg(item: String) -> float:
		return float(kg.get(item, 0.05))


class FakeTown:
	extends RefCounted
	var items := FakeItems.new()
	var cfg: Dictionary = {"store_master": {"cart_load": 60, "wagon_load": 400, "by_kg": {"on": true, "hand_kg": 42.0, "cart_kg": 120.0, "sites_most": 20}},
		"works": {"wagon": {"load_kg": 300.0}}}
	var staff: Dictionary = {"a": {"id": "a"}, "b": {"id": "b"}, "c": {"id": "c", "lie_down": true}}
	var away: Dictionary = {}   # worker id -> true: not at the work spot
	var now_s: float = 1000.0

	func _at_work(rec: Dictionary, _job: Dictionary) -> bool:
		return not away.has(str(rec["id"]))

	func _now() -> float:
		return now_s


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var town := FakeTown.new()
	var one: Dictionary = {"workers": ["a"]}
	var two: Dictionary = {"workers": ["a", "b"]}
	check(Haul.fetch_n(town, one, "carry", "lumber", 20, 100, 20) == 14, "by hand, one builder: 14 lumber (42 kg), not 20 (60 kg)")
	check(Haul.fetch_n(town, two, "carry", "lumber", 20, 100, 20) == 14, "by hand, two builders: still one builder's load, 14 lumber (review #3143: the one who takes it carries it)")
	check(Haul.fetch_n(town, two, "carry", "copper_nails", 70, 100, 20) == 1400, "by hand: nails for 20 walls (14 kg) in one trip, not 20 nails")
	check(Haul.fetch_n(town, two, "carry", "copper_nails", 70, 3, 20) == 210, "nails for the sites left only")
	check(Haul.fetch_n(town, one, "carry", "stone", 12, 36, 20) == 84, "by hand: 84 stones (42 kg)")
	check(Haul.fetch_n(town, two, "cart", "lumber", 20, 100, 20) == 40, "by cart: 40 lumber (the Handcart holds 120 kg)")
	check(Haul.fetch_n(town, two, "wagon", "lumber", 20, 100, 20) == 100, "by wagon: 100 lumber (300 kg)")
	check(Haul.fetch_n(town, {}, "carry", "lumber", 20, 1, 20) == 14, "no workers listed: one builder's load")
	check(Haul.fetch_n(town, two, "carry", "log_scots_pine", 4, 10, 20) == StoreMaster.fetch_size(town, "carry", 4, 10, 20), "logs: the old count")
	# Each builder carries his own load (Lane A 37bcd57a pace; review #3143: never one builder with the crew's load).
	var crew: Dictionary = {"workers": ["a", "b", "c"]}
	var g: Dictionary = Haul.go(town, crew, "carry", "lumber", 20, 100, 20, Vector3(1.0, 2.0, 3.0))
	check(int(g["n"]) == 28 and int(g["per"]) == 14 and int(g["hands"]) == 2 and g["at"] == [1.0, 2.0, 3.0], "two builders at the site (one lies down): two loads, 28 lumber")
	town.away["b"] = true
	check(Haul.take_n(town, crew, g) == -1, "only one at the pile: he waits for the other")
	town.now_s += 0.6 * 3600.0
	check(Haul.take_n(town, crew, g) == 14, "past wait_h: the one there takes his own load only")
	town.away.erase("b")
	check(Haul.take_n(town, crew, g) == 28, "both at the pile: both loads")
	check(int(Haul.go(town, crew, "carry", "lumber", 20, 1, 20, Vector3.ZERO)["n"]) == 20, "never more than the sites need")
	check(not Haul.go(town, crew, "cart", "lumber", 20, 100, 20, Vector3.ZERO).has("hands") and Haul.take_n(town, crew, {"n": 60}) == 60, "by cart, or a walk from before: one load, as before")
	town.cfg["store_master"]["by_kg"]["on"] = false
	check(Haul.fetch_n(town, two, "carry", "copper_nails", 70, 100, 20) == 20 and Haul.fetch_n(town, two, "cart", "copper_nails", 70, 100, 20) == 60, "switched off: 20 by hand, cart_load by cart, as before")
	print("test_town_haul_kg: %d failures" % failures)
	quit(1 if failures > 0 else 0)
