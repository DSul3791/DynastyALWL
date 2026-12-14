extends SceneTree

# Fishing from boats (docs/TODO.md F1): a fishing rod, a shore net and a fish trap from the Log raft and the Outrigged Canoe deck.
# A rod line cast from the deck goes with the boat (an angler on a sailing deck trolls); a thrown net lies where it landed, so it works from an
# anchored boat and a boat that sails off pulls it loose; a fish trap goes down into the water beside the boat (never on the deck), stays when
# the boat sails off, and is worked by its rope from a deck over it (InteractRules.trap_reach_point).
#   godot --headless --path . --script res://src/worldgen/tools/test_boat_fishing.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const Interact := preload("res://src/shared/interact_rules.gd")
const DIR := "user://test_boat_fishing"
const OP_TAKE := 0
const OP_SAIL_UP := 2
const OP_ANCHOR := 5

var passes: int = 0
var failures: int = 0
var said: Array = []
var weather: Dictionary = {"wind": pow(6.0 / 20.0, 1.0 / 1.3), "wind_dir": PI * 0.5}   # 6 m/s toward +Z (Weather.wind_mps: 20 x wind^1.3)


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	_server()
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)


# Deep sea west of x 50, a 0.9 m shelf from 50 to 100 (the shore net's depth), deep again to the beach at x 150.
static func _depth(x: float) -> float:
	if x >= 150.0:
		return 0.0

	return 0.9 if x >= 50.0 and x < 100.0 else 3.0


func _server() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, text): said.append(str(text))
	items.send_raft_captain = func(_p, _id): pass
	items.ground_height = func(x, _z): return -_depth(x)
	items.ground_now = func(x, _z): return -_depth(x)
	items.ground_material = func(_x, _z): return "sand"
	items.game_seconds = func(): return 12.0 * 3600.0
	items.rain_now = func(): return 0.0
	items.edits_near = func(_point, _radius): return []
	items.water_depth_at = func(pos: Vector3) -> float: return _depth(pos.x)
	items.water_level_at = func(_pos: Vector3) -> float: return 0.0
	items.water_near = func(_p, _r): return true
	items.weather_now = func() -> Dictionary: return weather
	items.setup(ItemTableScript.load_default(), DIR)
	items.free_build = true
	items.peer_connected_hello(1, "boatfish-key-001")   # the angler
	items.peer_connected_hello(2, "boatfish-key-002")   # the captain
	items.set_fitness(1, 50)

	for key in ["fishing_rod", "shore_net", "fish_trap"]:
		items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of(key), 0, 1, Vector3.ZERO)

	var raft: int = _place(items, "log_raft", Vector3(0.0, 0.0, 4.0))
	check(raft != 0, "a Log raft on the deep sea")

	if raft != 0:
		_rod(items, raft, "raft")
		_trap(items, raft)
		_net(items, raft)

	var canoe: int = _place(items, "outrigged_canoe", Vector3(135.0, 0.0, 4.0))
	check(canoe != 0, "an Outrigged Canoe near the beach (%s)" % str(said))

	if canoe != 0:
		_rod(items, canoe, "canoe")


func _place(items, kind: String, at: Vector3) -> int:
	var bp: Dictionary = {}

	for number in items._blueprints:
		if str(items._blueprints[number].get("structure", "")) == kind:
			bp = items._blueprints[number]

	if bp.is_empty():
		return 0

	items.report_position(2, at + Vector3(0.0, 0.5, -4.0))
	var before: int = items._next_id
	said.clear()
	items.action(2, Net.ACT_PLACE_BLUEPRINT, int(bp["number"]), 0, 0, at)

	for id in range(before, items._next_id):
		if items._items.has(id) and items._rafts.is_raft(items._items[id]):
			return id

	return 0


# The deck point `local` (in the boat's frame, from its middle at the water) in the world.
static func _at(it: Dictionary, local: Vector3) -> Vector3:
	return (it["pos"] as Vector3) + Basis(Vector3.UP, deg_to_rad(float(it["struct"]["yaw"]))) * local


static func _local(it: Dictionary, p: Vector3) -> Vector3:
	return Basis(Vector3.UP, deg_to_rad(float(it["struct"]["yaw"]))).inverse() * (p - (it["pos"] as Vector3))


# Runs the boats `seconds`: the angler stands at `angler_local` on the deck (the client carries a rider's body with the deck), the captain at
# the tiller, and the fishing clock ticks.
func _run(items, id: int, seconds: float, angler_local: Vector3) -> void:
	var t: float = 0.0

	while t < seconds:
		items._rafts.tick(0.2)
		var it: Dictionary = items._items[id]
		items.report_position(1, _at(it, angler_local))

		if items._rafts.captain_of.has(id):
			items.report_position(2, items._rafts.tiller_pos(it) + Vector3(0.0, 0.9, 0.0))

		items._fish_tick()
		t += 0.2


func _set_sail(items, id: int) -> void:
	items.report_position(2, items._rafts.tiller_pos(items._items[id]) + Vector3(0.0, 0.9, 0.0))
	items.action(2, Net.ACT_RAFT, id, OP_TAKE, 0, Vector3.ZERO)

	if bool(items._items[id]["struct"]["raft"]["anchor"]):
		items.action(2, Net.ACT_RAFT, id, OP_ANCHOR, 0, Vector3.ZERO)

	for k in 4:
		items.action(2, Net.ACT_RAFT, 0, OP_SAIL_UP, 0, Vector3.ZERO)


func _drop_anchor(items, id: int) -> void:
	items.report_position(2, items._rafts.tiller_pos(items._items[id]) + Vector3(0.0, 0.9, 0.0))

	if not bool(items._items[id]["struct"]["raft"]["anchor"]):
		items.action(2, Net.ACT_RAFT, id, OP_ANCHOR, 0, Vector3.ZERO)   # a = the raft: the captain's or, from the deck, anyone's X


# Casts the rod from the deck point `local`; true when the line is in.
func _cast(items, it: Dictionary, local: Vector3) -> bool:
	var inv = items.inventory_of(1)
	var slot: int = inv.numbers.find(items.table.number_of("fishing_rod"))
	items.report_position(1, _at(it, local))
	items._last_fish.clear()
	items._fishing.erase(1)
	items.action(1, Net.ACT_FISH, slot, 0, 0, _at(it, local + Vector3(3.0, -1.0, 0.0)))
	return items._fishing.has(1) and str(items._fishing[1]["phase"]) == "wait"


# A bite now, and the click: true when a fish came into the pack.
func _land(items) -> bool:
	if not items._fishing.has(1):
		return false

	var inv = items.inventory_of(1)
	var cell: Vector2i = items._fishing[1]["cell"]
	items.fish_stock(cell)   # the cell's stock is made at its first read
	items._fish_stock["%d,%d" % [cell.x, cell.y]][0] = 8
	items._fishing[1]["bites"] = true
	items._fishing[1]["species"] = "trout"   # a small fish: the Primitive rod never loses it to its size
	items._fishing[1]["at"] = Time.get_ticks_msec() - 1
	items._fish_tick()

	if not items._fishing.has(1) or str(items._fishing[1]["phase"]) != "bite":
		return false

	var trout: int = items.table.number_of("trout")
	var before: int = inv.count_of(trout)
	items.action(1, Net.ACT_FISH, inv.numbers.find(items.table.number_of("fishing_rod")), 0, 0, Vector3.ZERO)
	return inv.count_of(trout) == before + 1


func _rod(items, id: int, what: String) -> void:
	var it: Dictionary = items._items[id]
	var stand: Vector3 = Vector3(-1.0, 0.36 + 0.9, 0.5)

	# At anchor: cast, a bite, the click lands a fish.
	_drop_anchor(items, id)
	check(_cast(items, it, stand), "%s at anchor: the rod casts from the deck (%s)" % [what, str(said.slice(-2))])
	check(_land(items), "%s at anchor: a bite and the click land a fish (%s)" % [what, str(said.slice(-2))])

	# Sailing: the line goes with the boat (trolling), so it is not lost when the boat has gone past the 6 m the angler may walk.
	check(_cast(items, it, stand), "%s: cast again before sailing" % what)
	items._fishing[1]["at"] = Time.get_ticks_msec() + 600000   # no bite yet: the wait outlasts the sail
	var spot_local: Vector3 = _local(it, items._fishing[1]["spot"])
	var float_local: Vector3 = _local(it, items._fishing[1]["float"])
	var start: Vector3 = it["pos"]
	_set_sail(items, id)
	_run(items, id, 20.0, stand)
	var moved: float = ((it["pos"] as Vector3) - start).length()
	check(moved > 15.0, "%s sails (%s m)" % [what, moved])
	check(items._fishing.has(1) and str(items._fishing[1]["phase"]) == "wait", "%s sailing %d m: the line is still in (%s)" % [what, int(moved), str(said.slice(-2))])

	if items._fishing.has(1):
		check(_local(it, items._fishing[1]["spot"]).distance_to(spot_local) < 0.01, "%s: the angler's spot moved with the deck" % what)
		check(_local(it, items._fishing[1]["float"]).distance_to(float_local) < 0.01 and items.fishing_float(1).is_finite(), "%s: the float trails the boat for the others to see" % what)

	check(_land(items), "%s sailing: a bite and the click land a fish (%s)" % [what, str(said.slice(-2))])
	_drop_anchor(items, id)
	items.action(2, Net.ACT_RAFT, 0, 1, 0, Vector3.ZERO)   # the captain lets go of the tiller


func _trap(items, id: int) -> void:
	var it: Dictionary = items._items[id]
	var inv = items.inventory_of(1)
	var kit: int = items.table.number_of("fish_trap")
	var stand: Vector3 = Vector3(1.8, 0.36 + 0.9, 0.0)   # at the deck's side
	_drop_anchor(items, id)
	items.report_position(1, _at(it, stand))

	# Aimed at the deck: refused. FLOOR_SKIP min_water_m keeps it off the deck, so it would float 3 m over the bed.
	said.clear()
	var before: int = items._next_id
	items.action(1, Net.ACT_PLACE, inv.numbers.find(kit), 0, 0, _at(it, Vector3(1.0, 0.36, 0.0)))
	check(not _made(items, before, "fish_trap_set") and inv.count_of(kit) == 1, "a fish trap aimed at the deck is refused (%s)" % str(said))

	# Over the side, on the sea bed 3 m down: it goes in.
	said.clear()
	before = items._next_id
	var bed: Vector3 = _at(it, Vector3(3.5, 0.0, 0.0))
	bed.y = -3.0
	items.action(1, Net.ACT_PLACE, inv.numbers.find(kit), 0, 0, bed)
	var trap: int = _made(items, before, "fish_trap_set")
	check(trap != 0 and inv.count_of(kit) == 0, "from the deck a fish trap goes down beside the raft, into water 3 m deep (%s)" % str(said))

	if trap == 0:
		return

	check(absf(float(items._items[trap]["pos"].y) + 3.0) < 0.05, "it sits on the bed (%s)" % str(items._items[trap]["pos"]))
	check(items._chest_of(1, trap) != null, "from the deck over it the trap is opened by its rope, 4 m above it")
	check(not items._rafts.riders_of(id, it).has(trap), "it does not ride with the raft")
	check(Interact.body_distance(items._peer_pos[1], items._reach_point(items._items[trap], items._peer_pos[1])) <= Interact.server_reach_m(), "and it is in take-down reach from the deck, as the E prompt offers")

	# The raft sails off and comes back over it.
	var trap_at: Vector3 = items._items[trap]["pos"]
	var home: Vector3 = it["pos"]
	_set_sail(items, id)
	_run(items, id, 10.0, stand)
	_drop_anchor(items, id)
	check((items._items[trap]["pos"] as Vector3).is_equal_approx(trap_at), "the raft sailed off: the trap stays where it was set")
	check(items._chest_of(1, trap) == null, "sailed away, the trap is out of reach")
	it["pos"] = home
	items._refile(id)
	items.report_position(1, _at(it, stand))
	check(items._chest_of(1, trap) != null, "back over it, it opens again")
	items.action(2, Net.ACT_RAFT, 0, 1, 0, Vector3.ZERO)


func _made(items, first: int, kind: String) -> int:
	for id in range(first, items._next_id):
		if items._items.has(id) and str(items._items[id].get("struct", {}).get("kind", "")) == kind:
			return id

	return 0


func _net(items, id: int) -> void:
	var it: Dictionary = items._items[id]
	var inv = items.inventory_of(1)
	var slot: int = inv.numbers.find(items.table.number_of("shore_net"))
	var cfg: Dictionary = items._fishing_data().get("net", {})
	var stand: Vector3 = Vector3(1.5, 0.36 + 0.9, 0.0)
	_drop_anchor(items, id)
	it["pos"] = Vector3(70.0, 0.0, 4.0)   # anchored over the 0.9 m shelf
	it["struct"]["yaw"] = 0.0
	items._refile(id)

	# Anchored: the net is thrown from the deck, sinks, and is hauled in.
	items.report_position(1, _at(it, stand))
	items._last_fish.clear()
	items._fishing.erase(1)
	said.clear()
	items.action(1, Net.ACT_NET, slot, 0, 0, _at(it, Vector3(4.0, 0.0, 0.0)))
	check(items._fishing.has(1) and str(items._fishing[1]["phase"]) == "net", "anchored on the shelf: the net is thrown from the deck (%s)" % str(said))

	if items._fishing.has(1):
		items._fishing[1]["at"] = Time.get_ticks_msec() - 1
		said.clear()
		_run(items, id, 0.2, stand)
		check(not items._fishing.has(1) and not said.has(str(cfg.get("say_cancel", ""))) and said.size() > 0, "and hauled in, not cancelled (%s)" % str(said))

	# Sailing: the net lies where it landed; the boat pulls the player off it and it is lost, in words.
	items._last_fish.clear()
	items.action(1, Net.ACT_NET, slot, 0, 0, _at(it, Vector3(4.0, 0.0, 0.0)))
	check(items._fishing.has(1), "thrown again")
	said.clear()
	_set_sail(items, id)
	_run(items, id, 5.0, stand)
	check(not items._fishing.has(1) and said.has(str(cfg.get("say_cancel", ""))), "a boat that sails off pulls the net loose, and the player is told (%s)" % str(said))
	_drop_anchor(items, id)
	items.action(2, Net.ACT_RAFT, 0, 1, 0, Vector3.ZERO)
