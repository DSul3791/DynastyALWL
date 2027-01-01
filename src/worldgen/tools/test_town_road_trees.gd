extends SceneTree

# Trees that grew on a built road (town_road_trees.gd): each morning a done main road piece with a grown planted tree in its clear strip
# gets one clearing order for the loggers; a young sapling, a tree off the strip and a piece not yet built get none; a done order is dropped.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_road_trees.gd

const RoadTrees := preload("res://src/stream/town_road_trees.gd")
const ServerItems := preload("res://src/stream/server_items.gd")

var failures: int = 0


class FakeItems:
	extends RefCounted
	var _saplings: Array = []
	func dynamic_tree_info(chunk: Vector2i, id: int) -> Dictionary:   # as ServerItems: species 1 spruce, 2 a berry bush ({}: not a tree), 3 an apple tree
		for s in _saplings:
			if Vector2i(int(s["chunk"][0]), int(s["chunk"][1])) == chunk and ((int(s["species"]) << 16) | (0xFFFF - int(s["slot"]))) == id:
				return {} if int(s["species"]) == 2 else {"name": ["", "spruce", "", "apple"][int(s["species"])], "position": s["pos"]}

		return {}


class FakeTown:
	extends RefCounted
	var cfg: Dictionary = {"logging": {"prio": 500}}
	var items := FakeItems.new()
	var logs: Array = []
	var carts: int = 0
	var _flora: Dictionary = {"spruce": {"kind": "tree"}, "apple": {"kind": "tree", "uses": ["food"]}}
	var _segs: Dictionary = {}
	var _dirty: bool   # read from outside, as ServerTown._dirty: set in _init, or Godot warns UNUSED_PRIVATE_CLASS_VARIABLE

	func _init() -> void:
		_dirty = false

	func _now() -> float:
		return 100.0 * 86400.0

	func _piece_key(t: Dictionary, job: Dictionary) -> String:
		var key: String = str(job.get("id", "")).trim_prefix(str(t["id"]) + "_").get_slice("_", 0)
		return key if job.has("lanes") and key in ["fresh", "mountain", "quarry", "sea"] else ""

	static func _order_ready(job: Dictionary) -> void:
		job["state"] = "open"
		job["workers"] = []

	func _may_cut(info: Dictionary) -> bool:
		return not (_flora.get(str(info["name"]), {}).get("uses", []) as Array).has("food")

	func _add_carts(t: Dictionary, logs_in: Array) -> void:   # as ServerTown._add_carts: the haul order's id is the log order's with "_log" -> "_cart"
		for job in logs_in:
			carts += 1
			(t["jobs"] as Array).append({"id": str(job["id"]).replace("_log", "_cart"), "kind": "cart", "src": str(job["id"]), "state": "open"})

	func _log(_t: Dictionary, text: String) -> void:
		logs.append(text)


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


var slot: int = 0


func _tree(at: Vector3, planted: float, species: int = 1) -> Dictionary:
	slot += 1
	return {"pos": at, "planted_at": planted, "chunk": [0, 0], "species": species, "slot": slot}


func _init() -> void:
	var town := FakeTown.new()
	var grown_at: float = town._now() - ServerItems.SAPLING_GROWN_S - 10.0
	var piece: Dictionary = {"id": "rt_sea_5", "kind": "road", "name": "Sea Lane section 5", "state": "done", "a": [0.0, 0.0], "b": [50.0, 0.0], "lanes": [-1.0, 1.0]}
	var open_piece: Dictionary = {"id": "rt_sea_6", "kind": "road", "name": "Sea Lane section 6", "state": "open", "a": [50.0, 0.0], "b": [100.0, 0.0], "lanes": [-1.0, 1.0]}
	var street: Dictionary = {"id": "rt_street_1", "kind": "road", "name": "a street", "state": "done", "a": [0.0, 20.0], "b": [50.0, 20.0]}
	var t: Dictionary = {"id": "rt", "jobs": [piece, open_piece, street], "carting": true}
	town.items._saplings = [_tree(Vector3(60.0, 0.0, 1.0), grown_at), _tree(Vector3(25.0, 0.0, 6.0), grown_at), _tree(Vector3(10.0, 0.0, 0.5), town._now() - 86400.0),
		_tree(Vector3(25.0, 0.0, 20.0), grown_at), _tree(Vector3(20.0, 0.0, 1.0), grown_at, 2), _tree(Vector3(22.0, 0.0, -1.0), grown_at, 3)]
	RoadTrees.day(town, t)
	check((t["jobs"] as Array).size() == 3, "a young sapling, a tree off the strip, one on a piece not built yet, one on a street, a bush and an apple tree the loggers may not cut: no clearing order")
	town.items._saplings.append(_tree(Vector3(30.0, 0.0, -2.0), grown_at))
	RoadTrees.day(town, t)
	var clear: Dictionary = (t["jobs"] as Array)[3]
	var cart: Dictionary = (t["jobs"] as Array).back()
	check((t["jobs"] as Array).size() == 5 and str(clear.get("kind", "")) == "log" and bool(clear.get("road_clear", false)) and str(clear.get("clear_of", "")) == "rt_sea_5"
		and absf(float(clear.get("strip_m", 0.0)) - 2.5) < 0.01 and clear["a"] == piece["a"] and clear["b"] == piece["b"] and str(clear.get("state", "")) == "open" and town.carts == 1,
		"a grown tree 2 m off Sea Lane 5's line: one log order along the piece for the loggers, strip 2.5 m, its logs hauled (%s)" % str(clear))
	check(str(cart["id"]) != str(clear["id"]) and str(cart["src"]) == str(clear["id"]), "its haul order has its own id (%s, %s)" % [cart["id"], clear["id"]])
	check(str(town.logs.back()).contains("1 grown trees stand on Sea Lane section 5"), "Pax says so in the town log (%s)" % str(town.logs.back()))
	RoadTrees.day(town, t)
	check((t["jobs"] as Array).size() == 5, "one clearing order a piece while it is open")
	clear["state"] = "done"
	town._segs[str(clear["id"])] = {"grown": true}
	town.items._saplings.pop_back()
	RoadTrees.day(town, t)
	check((t["jobs"] as Array).size() == 5, "a done clearing order stays while its haul order is open (the haul finds its logs)")
	cart["state"] = "done"
	RoadTrees.day(town, t)
	check((t["jobs"] as Array).size() == 3 and not (t["jobs"] as Array).has(clear) and not (t["jobs"] as Array).has(cart) and not town._segs.has(str(clear["id"])),
		"once the haul is done both orders go the next morning, with the tree list (it does not rest and regrow)")
	print("test_town_road_trees: %d failures" % failures)
	quit(1 if failures > 0 else 0)
