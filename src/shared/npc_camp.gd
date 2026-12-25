extends RefCounted

# Edda and Hob's camp (Dave 17 Nov 2026: "move EDDA and Hob under the nearest big tree and give them a large campfire that players cannot access and
# its just inside the shelter line of the tree so the rain doesnt effect it"; he picked the tree and the layout). data/npcs/camp.json holds the
# tree, the fire and how far round the tree nothing may be put down; data/npcs/markers.json holds the two NPC spots (rows with "npc").
# Client and server read the same file, so the ghost is red exactly where the server refuses. tools/npc_camp_spot.gd measures the tree.

const PATH := "res://data/npcs/camp.json"
const TRIBES_PATH := "res://data/creatures/goblin_tribes.json"   # the goblin tribes' camps: their fires are camp fires too (Dave 19 Nov 2026)
const FACE_FIRE_M := 400.0   # a character set down this near the camp fire faces it (face_fire_yaw); the spawn is about 280 m off since the camp moved to the palm beach (19 Dec 2026; was 60 m with the spawn 8 m off). Judged.
const TREE_MATCH_M := 0.5   # a standing tree whose foot is this near the camp tree's is the camp tree

static var _cfg: Dictionary = {}


static func cfg() -> Dictionary:
	if _cfg.is_empty() and FileAccess.file_exists(PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_cfg = parsed if typeof(parsed) == TYPE_DICTIONARY else {"tree": {}}

	return _cfg


# The camp's centre: its tree, or with no tree (Dave 21 Dec 2026: the vendors circle their wagons round one large campfire on open grass) the fire.
static func tree_spot() -> Vector2:
	var tree: Dictionary = cfg().get("tree", {})
	return Vector2(float(tree["x"]), float(tree["z"])) if tree.has("x") else fire_spot()


# Where the camp fire burns (x, z; the ground gives y), Vector2(INF, INF) with no camp.
static func fire_spot() -> Vector2:
	var fire: Dictionary = cfg().get("fire", {})
	return Vector2(float(fire["x"]), float(fire["z"])) if fire.has("x") else Vector2(INF, INF)


# Which way a character set down here faces (body yaw, radians; 0 looks north, -z): toward the camp fire when it is within FACE_FIRE_M, else 0.
# The client turns a character set down at the starter spawn this way (Dave 20 Nov 2026: new characters loaded "looking away from edda and
# hob"; he asked that they face the campfire). A look only: nothing is placed from it and the server does not track facing.
static func face_fire_yaw(at: Vector2) -> float:
	var fire: Vector2 = fire_spot()

	if not fire.is_finite() or at.distance_to(fire) > FACE_FIRE_M or at.distance_to(fire) < 0.01:
		return 0.0

	var to_fire: Vector2 = fire - at
	return atan2(-to_fire.x, -to_fire.y)


# The trainers' caravan wagons parked round the camp (camp.json caravan, Dave 5 Dec 2026): [{id, name, owners, x, z, yaw, size, ...}].
static func caravan_wagons() -> Array:
	return cfg().get("caravan", {}).get("wagons", [])


# The far vendors' carts (G12 slice 2: Corwin at the port; R-WORLD-VENDOR-SHELTER "their wagon parked near", "their own campfire"): rows as a
# caravan wagon's, each with its own fire; camp.json "ports". Not in the caravan's ring checks or its chairs.
static func port_carts() -> Array:
	return cfg().get("ports", [])


# Every wagon drawn and lived in: the caravan's, then the far vendors' carts.
static func all_wagons() -> Array:
	return caravan_wagons() + port_carts()


# --- Camp life round the wagons (Dave 11 Dec 2026, R-NPC-CAMP-WAGONS: "they should be sleeping inside their wagons and their chairs should be
# permanently set by the fires under their tree"; no fake pushing: they walk to their wagons, adjust things, take something from a barrel or the
# storage, brush the horses or tend the oxen, stretch, look at the birds, warm their hands or backs at the fire) ---
const SEAT_M := 2.6           # a chair stands this far from its fire (the old seat ring)
const SEAT_SIDE_DEG := 60.0    # two chairs stand this far round either side of the line to the fire's tree: under the canopy, clear of the trunk
const SEAT_LONE_DEG := -30.0   # a lone chair: nearer that line, so it is under even a small tree (Ithren's fir) and clear of Edda's chair at the town fire
const DOOR_OUT_M := 0.9        # the wagon's door spot: this far out from its side, on the side toward its fire

# The wagon an NPC lives in: {x, z, yaw (radians, its +x = its length), length, width, fire (Vector2), draft: [Vector2 spots beside its draught
# animals]}; {} when it has none. Hob's is the camp's own wagon (camp.json wagon "owners").
static func wagon_of(npc_id: String) -> Dictionary:
	for w in all_wagons():
		if npc_id in (w.get("owners", []) as Array):
			var size: Array = w.get("size", [4.0, 1.8, 2.2])
			var out: Dictionary = {"x": float(w["x"]), "z": float(w["z"]), "yaw": deg_to_rad(float(w.get("yaw", 0.0))), "length": float(size[0]), "width": float(size[1]), "fire": Vector2(float(w["fire"]["x"]), float(w["fire"]["z"])) if (w.get("fire", {}) as Dictionary).has("x") else fire_spot(), "draft": []}
			var row: Dictionary = cfg().get("caravan", {}).get("draught", {}).get(str(w.get("draft", "")), {})
			var n: int = int(w.get("draft_n", 0))

			for k in n:   # caravan_wagons.gd _stand_animals: past the tongue, side by side; the spot is at the animal's flank
				var local: Vector3 = Vector3(float(size[0]) * 0.5 + float(row.get("length_m", 2.4)) * 0.5 + 0.3, 0.0, (0.0 if n == 1 else (float(k) - 0.5 * float(n - 1)) * 1.5) + (0.9 if k == n - 1 else -0.9))
				var at: Vector3 = Basis(Vector3.UP, float(out["yaw"])) * local
				out["draft"].append(Vector2(out["x"] + at.x, out["z"] + at.z))

			return out

	var own: Dictionary = cfg().get("wagon", {})

	if own.has("x") and npc_id in (own.get("owners", []) as Array):
		var solid: Array = own.get("solid", [[-1.0, -0.5, -0.5], [1.0, 0.5, 0.5]])
		var scale: float = float(own.get("scale", 1.0))
		return {"x": float(own["x"]), "z": float(own["z"]), "yaw": deg_to_rad(float(own.get("yaw", 0.0))), "length": (float(solid[1][0]) - float(solid[0][0])) * scale, "width": (float(solid[1][2]) - float(solid[0][2])) * scale, "fire": fire_spot(), "draft": []}

	return {}


# Where an NPC steps into its wagon and out again: beside it, on the side toward its fire.
static func wagon_door(w: Dictionary) -> Vector2:
	var at: Vector2 = Vector2(float(w["x"]), float(w["z"]))
	var to_fire: Vector2 = (w["fire"] as Vector2) - at
	return at + (to_fire.normalized() if to_fire.length() > 0.1 else Vector2.RIGHT) * (maxf(float(w["width"]), float(w["length"]) * 0.5) * 0.5 + DOOR_OUT_M)


# The fixed chairs by the town's camp fires: [{x, z, heading (radians, toward the fire, as server_npcs _facing), npc, fire}]. One per sitter:
# Edda and Hob's fire seats camp.json fire "sitters", each caravan fire its wagon's owners but those (and "own_chair": Edda has her own chair
# marker). They stand SEAT_M out, SEAT_SIDE_DEG round either side of the line to the fire's tree (a third and more between; a lone one
# SEAT_LONE_DEG). Server (who sits where) and client (the chairs it draws) read the same list.
static var _seats: Array = []


static func seats() -> Array:
	if not _seats.is_empty():
		return _seats

	var town: Array = cfg().get("fire", {}).get("sitters", [])
	var own_chair: Array = cfg().get("fire", {}).get("own_chair", [])
	var rows: Array = []

	if fire_spot().x != INF:
		rows.append([fire_spot(), tree_spot(), town])

	for w in caravan_wagons():
		if (w.get("fire", {}) as Dictionary).has("x") and (w.get("tree", {}) as Dictionary).has("x"):
			rows.append([Vector2(float(w["fire"]["x"]), float(w["fire"]["z"])), Vector2(float(w["tree"]["x"]), float(w["tree"]["z"])), (w.get("owners", []) as Array).filter(func(o): return o not in town and o not in own_chair)])

	var ring_m: float = float(cfg().get("fire", {}).get("ring_m", 0.0))

	for row in rows:
		var fire: Vector2 = row[0]
		var toward: float = (row[1] - fire).angle() if (row[1] as Vector2).is_finite() and (row[1] - fire).length() > 0.1 else 0.0
		var who: Array = row[2]

		for k in who.size():
			var a: float = toward + (deg_to_rad(SEAT_LONE_DEG) if who.size() == 1 else deg_to_rad(SEAT_SIDE_DEG) * lerpf(-1.0, 1.0, float(k) / float(who.size() - 1)))
			var at: Vector2 = fire + Vector2.from_angle(a) * SEAT_M

			if ring_m > 0.0 and fire == fire_spot():   # the wagon circle's one large fire (camp.json fire ring_m): each sitter ring_m out toward its own wagon, a household side by side
				at = fire + Vector2.from_angle(_ring_angle(fire, str(who[k]), who)) * ring_m
			_seats.append({"x": at.x, "z": at.y, "heading": (fire - at).angle(), "npc": str(who[k]), "fire": fire})

	return _seats


# A sitter's seat angle round the wagon circle's fire: toward its wagon; the sitters of one wagon RING_SPREAD apart, side by side.
const RING_SPREAD := 0.5   # radians: 2.2 m apart at a 4.5 m ring


static func _ring_angle(fire: Vector2, npc_id: String, who: Array) -> float:
	var w: Dictionary = wagon_of(npc_id)

	if w.is_empty():
		return 0.0

	var mates: Array = who.filter(func(o): return wagon_of(str(o)).get("x") == w["x"] and wagon_of(str(o)).get("z") == w["z"])
	return (Vector2(float(w["x"]), float(w["z"])) - fire).angle() + RING_SPREAD * (float(mates.find(npc_id)) - float(mates.size() - 1) * 0.5)


static func seat_of(npc_id: String) -> Dictionary:
	for seat in seats():
		if str(seat["npc"]) == npc_id:
			return seat

	return {}


# The wood class the camp fire burns as (cooking.json fire_tiers: "log" is the large fire).
static func fire_wood() -> String:
	return str(cfg().get("fire", {}).get("wood", "log"))


# True for the camp tree: no axe, dig or road may bring it down.
static func is_camp_tree(foot: Vector3) -> bool:
	if Vector2(foot.x, foot.z).distance_to(tree_spot()) <= TREE_MATCH_M:
		return true

	for w in caravan_wagons():   # a caravan household's shelter tree too (R-WORLD-VENDOR-SHELTER)
		var tree: Dictionary = w.get("tree", {})

		if tree.has("x") and Vector2(foot.x, foot.z).distance_to(Vector2(float(tree["x"]), float(tree["z"]))) <= TREE_MATCH_M:
			return true

	return false


# The ground the whole camp takes (camp.json "area", keep-world risk R1, 22 Dec 2026): [Vector3(x, z, radius m), ...]. tools/deploy_release.ps1
# reads the same circles to refuse a kept-world deploy that would stand the camp on a player's build; test_npc_camp checks every camp spot is inside.
static func area_circles() -> Array:
	var out: Array = []

	for c in cfg().get("area", {}).get("circles", []):
		out.append(Vector3(float(c[0]), float(c[1]), float(c[2])))

	return out


# True when (x, z) lies within the camp's ground (area_circles), with `margin` metres more round each circle.
static func within_area(at: Vector2, margin: float = 0.0) -> bool:
	for c in area_circles():
		if at.distance_to(Vector2(c.x, c.y)) <= c.z + margin:
			return true

	return false


# True when nothing is put down here (a building piece, station, fire or torch): within keep_m of the camp tree, or of a goblin tribe's camp fire.
static func within_keep(spot: Vector3) -> bool:
	return keep_reason(spot) != ""


# Why nothing is put down here (PlacementRules.reason_text): "camp" round Edda and Hob's camp tree, "tribe_camp" round a goblin tribe's camp fire, "" when free.
static func keep_reason(spot: Vector3) -> String:
	if Vector2(spot.x, spot.z).distance_to(tree_spot()) <= float(cfg().get("keep_m", 0.0)):
		return "camp"

	var wagon_keep: float = float(cfg().get("caravan", {}).get("keep_m", 0.0))

	for w in all_wagons():   # the trainers' caravan wagons round the camp keep their ground too, and so do their households' trees and fires (and a far vendor's cart and fire)
		for at in [w, w.get("tree", {}), w.get("fire", {})]:
			if (at as Dictionary).has("x") and Vector2(spot.x, spot.z).distance_to(Vector2(float(at["x"]), float(at["z"]))) <= wagon_keep:
				return "camp"

	for camp in tribe_camps():
		var fire: Dictionary = camp["fire"]

		if Vector2(spot.x, spot.z).distance_to(Vector2(float(fire["x"]), float(fire["z"]))) <= float(camp.get("keep_m", 0.0)):
			return "tribe_camp"

		for prop in camp.get("props", []):   # the camp's chest, racks and benches keep their own ground clear too (camp life stage A, Dave 20 Nov 2026)
			if Vector2(spot.x, spot.z).distance_to(Vector2(float(prop["x"]), float(prop["z"]))) <= float(camp.get("prop_keep_m", 0.0)):
				return "tribe_camp"

	return ""


# The goblin tribes' camps that have a fire (data/creatures/goblin_tribes.json "camp" rows, Dave 19 Nov 2026), read once.
static var _tribe_camps: Array = []
static var _tribe_read: bool = false


static func tribe_camps() -> Array:
	if not _tribe_read:
		_tribe_read = true
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TRIBES_PATH)) if FileAccess.file_exists(TRIBES_PATH) else null
		var rows: Dictionary = parsed.get("tribes", {}) if typeof(parsed) == TYPE_DICTIONARY else {}

		for tribe in rows:
			var camp: Dictionary = (rows[tribe] as Dictionary).get("camp", {})

			if (camp.get("fire", {}) as Dictionary).has("x"):
				var row: Dictionary = camp.duplicate()
				row["tribe"] = str(tribe)
				_tribe_camps.append(row)

	return _tribe_camps


# How many of fires() are the town's (Edda and Hob's and the caravan households'); the goblin tribes' come after them.
static func town_fires() -> int:
	return fires().size() - tribe_camps().size()


# Every camp fire the server keeps lit, in a steady order (Edda and Hob's first, then each caravan household's, then the goblin tribes'): [{"x", "z", "wood", "owner"}], owner as in "<owner> fire".
static func fires() -> Array:
	var out: Array = []

	if fire_spot().x != INF:
		out.append({"x": fire_spot().x, "z": fire_spot().y, "wood": fire_wood(), "owner": "Edda and Hob's"})

	for w in all_wagons():   # each caravan household's own fire by its tree, facing the camp tree (R-WORLD-VENDOR-SHELTER); then each far vendor's (G12)
		if (w.get("fire", {}) as Dictionary).has("x"):
			out.append({"x": float(w["fire"]["x"]), "z": float(w["fire"]["z"]), "wood": fire_wood(), "owner": str(w.get("fire_owner", "the caravan's"))})

	for camp in tribe_camps():
		var fire: Dictionary = camp["fire"]
		out.append({"x": float(fire["x"]), "z": float(fire["z"]), "wood": str(fire.get("wood", "log")), "owner": str(camp.get("fire_owner", "the goblins'"))})

	return out


# Whose camp fire stands nearest a point ("Edda and Hob's", "the Ragtooth goblins'"): for the line that refuses it and the name the client shows.
static func owner_near(at: Vector3) -> String:
	var best: String = "Edda and Hob's"
	var best_d: float = INF

	for fire in fires():
		var d: float = Vector2(at.x, at.z).distance_to(Vector2(float(fire["x"]), float(fire["z"])))

		if d < best_d:
			best_d = d
			best = str(fire["owner"])

	return best


# Every piece a goblin tribe's camp has round its fire (goblin_tribes.json camp "props": Dave 20 Nov 2026, "a small chest of some sort, probably a
# few drying racks or tanning racks ... maybe some wooden benches around the fire"), in a steady order: [{"tribe", "kind", "x", "z", "yaw"}].
# The server lays them as transient pieces of that tribe (server_items.gd _tribe_props_tick); nobody takes, opens, uses or repairs them.
static func props() -> Array:
	var out: Array = []

	for camp in tribe_camps():
		for prop in camp.get("props", []):
			out.append({"tribe": str(camp["tribe"]), "kind": str(prop["kind"]), "x": float(prop["x"]), "z": float(prop["z"]), "yaw": float(prop.get("yaw", 0.0))})

	return out


# A tribe's camp by name ("the Ragtooth camp"), for the line that turns a player away from its pieces.
static func camp_name_of(tribe: String) -> String:
	for camp in tribe_camps():
		if str(camp["tribe"]) == tribe:
			return str(camp.get("name", "the goblins' camp"))

	return "the goblins' camp"
