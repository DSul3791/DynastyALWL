extends SceneTree

# The Ragtooth goblin camp (Dave 19 Nov 2026: a goblin camp in a cave near a river, goblins "apprehensive but willing to communicate and trade/buy
# and sell", later tribes friendly, unfriendly, indifferent; data/creatures/goblin_tribes.json, src/stream/server_tribes.gd). Checks, on the real
# code and data:
# - every member has a dialogue file and a voice, the trader a shop of real items, and no member takes a townsperson's id;
# - the camp brings its own dry cave (CampCaves, its dig row), under the hill all the way in with no goblin band or animal den, a river runs near it, and every spot is dry, on ground of at
#   most 20 degrees and clear of the cave's opening (the baked tile, as island_checks.gd reads it);
# - the members stand at their spots; one backs off from a stranger who comes too close (never past its leash), holds still just outside, watches
#   a player inside watch_m, keeps further from a weapon carrier and lets a friend of the tribe closer;
# - standing is the tribe's: earned with one member it counts with every member, a deal earns it at most once a game day;
# - a blow at a member hurts nobody: the tribe refuses that character talk and trade, the members go into the cave mouth out of sight while that
#   character is near and come out when they go;
# - the server lays the tribe's camp fire beside Edda and Hob's, refuses every use of it in the tribe's name, and nothing is put down near it.
#   godot --headless --path . --script res://src/worldgen/tools/test_goblin_camp.gd

const NpcCamp := preload("res://src/shared/npc_camp.gd")
const NpcsScript := preload("res://src/stream/server_npcs.gd")
const TribesScript := preload("res://src/stream/server_tribes.gd")
const TradeScript := preload("res://src/stream/server_trade.gd")
const DialogueScript := preload("res://src/stream/server_dialogue.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const PlacementRules := preload("res://src/shared/placement_rules.gd")
const TileFileScript := preload("res://src/worldgen/tile/tile_file.gd")
const TileTerrainData := preload("res://src/worldgen/runtime/tile_terrain_data.gd")
const CampCaves := preload("res://src/worldgen/runtime/camp_caves.gd")
const Net := preload("res://src/stream/terrain_net.gd")

const TILE_M := 15360.0          # worlds/base_world/world.json tile_size_m
const MAX_SLOPE_DEG := 20.0      # island_checks.gd marker_max_slope_deg
const RIVER_M := 120.0           # "placed anywhere near a river" (Dave 21 Nov 2026)
const OPENING_M := 5.0           # a spot stands at least this far from the cave mouth (the mouth's radius is about 4 m)

var failures: int = 0
var tribe: Dictionary = {}
var camp: Dictionary = {}


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TribesScript.PATH))
	check(data.get("tribes", {}).has("ragtooth"), "goblin_tribes.json has the Ragtooth tribe")
	tribe = data["tribes"]["ragtooth"]
	camp = tribe["camp"]
	check(data.get("attitudes", {}).has(str(tribe["attitude"])), "the tribe's attitude has a row")

	for att in ["friendly", "wary", "indifferent", "unfriendly", "hostile"]:
		check(data["attitudes"].has(att), "the %s attitude is ready for a later tribe" % att)

	_data()
	_tile()
	_npcs()
	_chores()
	_stock_restart()
	_server()
	print("goblin camp: %d failures" % failures)
	quit(1 if failures > 0 else 0)


func _data() -> void:
	var town: Dictionary = {}

	for row in (JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/npcs.json")) as Dictionary)["npcs"]:
		town[str(row["id"])] = true

	var voices: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/voices.json")) as Dictionary)["voices"]
	var shops: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/shops.json"))
	var table = ItemTableScript.load_default()
	var traders: int = 0

	for m in tribe["members"]:
		var id: String = str(m["id"])
		check(not town.has(id), "%s is not a townsperson's id" % id)
		check(FileAccess.file_exists("res://data/npcs/dialogue/%s.json" % id), "%s has a dialogue file" % id)
		check(voices.has(str(m["voice"])), "%s's voice is in voices.json" % id)

		if bool(m.get("trader", false)):
			traders += 1
			check(shops.has(id), "the trader %s has a shop" % id)

			for item in shops.get(id, {}).get("stock", []):
				check(table.number_of(str(item)) > 0, "%s sells a real item (%s)" % [id, item])

	check(traders == 1, "the camp has one trader")


# The baked tile: the cave, the river, the ground under every spot.
func _tile() -> void:
	var mouth: Vector2 = Vector2(float(camp["mouth"]["x"]), float(camp["mouth"]["z"]))
	var tile: Vector2i = Vector2i(int(floor(mouth.x / TILE_M)), int(floor(mouth.y / TILE_M)))
	var path: String = "res://worlds/base_world/tiles/tile_%d_%d.tile" % [tile.x, tile.y]

	if not FileAccess.file_exists(path):
		print("goblin camp: %s is not baked here, the ground checks are skipped" % path)
		return

	var head: Dictionary = TileFileScript.read_header(path)
	var n: int = int(head["header"]["samples"])
	var spacing: float = float(head["header"]["map_spacing_m"])
	var heights: PackedFloat32Array = TileFileScript.decode_height(TileFileScript.read_section(path, head["table"], "height")["raw"], TileFileScript.height_step_of(head["header"]))
	var water: PackedByteArray = TileFileScript.read_section(path, head["table"], "water_class")["raw"]
	var land = TileTerrainData.new()   # the game's own height_at (Catmull-Rom, river cells straight), as the tile load hands CampCaves
	land.tile = tile
	land.x0 = float(tile.x) * TILE_M
	land.z0 = float(tile.y) * TILE_M
	land.samples = n
	land.spacing_m = spacing
	land.heights = heights
	land.water_class = water
	var ground: Callable = land.height_at
	var dry = func(spot: Vector2) -> bool:
		var sample: Vector2i = Vector2i(int(round((spot.x - float(tile.x) * TILE_M) / spacing)), int(round((spot.y - float(tile.y) * TILE_M) / spacing)))
		return water[sample.y * n + sample.x] == 0

	# The camp's own cave (CampCaves): carved from the camp's dig row, a dry camp cave with no goblin band or animal den, under the hill all the way in.
	var planned: Array = CampCaves.plan(tile, float(tile.x) * TILE_M, float(tile.y) * TILE_M, TILE_M, ground)
	var cave: Dictionary = {}

	for planned_cave in planned:
		if str(planned_cave["id"]) == str(camp["cave"]):
			cave = planned_cave

	check(camp.has("dig") and not cave.is_empty(), "the camp brings its cave %s (%d planned on the tile)" % [camp["cave"], planned.size()])

	if cave.is_empty():
		return

	var cave_nodes: Array = cave["nodes"]
	var entrance: Array = cave_nodes[int(cave["entrances"][0])]
	check(Vector2(float(entrance[0]), float(entrance[2])).distance_to(mouth) < 3.5 and str(cave["cave_kind"]) == "camp_cave", "the cave opens at the camp's mouth (%s), a dry camp cave" % str(entrance))
	check(TileTerrainData.goblin_den_node(cave) < 0 and TileTerrainData.animal_den_species(cave) == "", "no wild goblin band or animal den in it")
	check(float(cave["cut_m"]) < float(camp["dig"]["depth_m"]), "the hill closes over it before its end (open cut %.0f m)" % float(cave["cut_m"]))
	var under: bool = true

	for k in range(1, cave_nodes.size()):   # every node past the open cut, the room's middle and its edge: rock over the roof and no water on it
		var row: Array = cave_nodes[k]
		var node_at: Vector2 = Vector2(float(row[0]), float(row[2]))

		if node_at.distance_to(mouth) < float(cave["cut_m"]) - 0.1:
			continue

		for edge in [Vector2.ZERO, Vector2(0.5 * float(row[3]), 0.0), Vector2(-0.5 * float(row[3]), 0.0), Vector2(0.0, 0.5 * float(row[3])), Vector2(0.0, -0.5 * float(row[3]))]:
			var probe: Vector2 = node_at + edge
			var over: float = float(ground.call(probe.x, probe.y)) - (float(row[1]) + 0.5 * float(row[4]))

			if not (over >= 1.5 and dry.call(probe)):
				under = false
				print("goblin camp: cave node %d at %s has %.1f m over its roof" % [k, str(probe), over])

	check(under, "the hill stands over the passage and the room, dry, all the way in")
	var cell = func(at: Vector2) -> Vector2i: return Vector2i(int(round((at.x - float(tile.x) * TILE_M) / spacing)), int(round((at.y - float(tile.y) * TILE_M) / spacing)))
	var river: float = INF
	var c0: Vector2i = cell.call(mouth)
	var reach: int = int(ceil(RIVER_M / spacing))

	for j in range(c0.y - reach, c0.y + reach + 1):
		for i in range(c0.x - reach, c0.x + reach + 1):
			if water[j * n + i] == 3:   # water_classes.json: river
				river = minf(river, Vector2(float(tile.x) * TILE_M + i * spacing, float(tile.y) * TILE_M + j * spacing).distance_to(mouth))

	check(river <= RIVER_M, "a river runs %.0f m from the mouth" % river)
	var spots: Array = [["the fire", Vector2(float(camp["fire"]["x"]), float(camp["fire"]["z"]))]]

	for m in tribe["members"]:
		spots.append([str(m["id"]), Vector2(float(m["spot"]["x"]), float(m["spot"]["z"]))])

	for prop in camp.get("props", []):
		spots.append(["the %s" % str(prop["kind"]), Vector2(float(prop["x"]), float(prop["z"]))])

	var points: Dictionary = (camp.get("chores", {}) as Dictionary).get("points", {})

	for kind in points:
		if not str(kind).ends_with("_face"):   # a _face point is only looked at
			for row in points[kind]:
				spots.append(["the %s chore point %s" % [kind, str(row)], Vector2(float(row[0]), float(row[1]))])

	for s in spots:
		var c: Vector2i = cell.call(s[1])
		var dx: float = (heights[c.y * n + c.x + 1] - heights[c.y * n + c.x - 1]) / (2.0 * spacing)
		var dz: float = (heights[(c.y + 1) * n + c.x] - heights[(c.y - 1) * n + c.x]) / (2.0 * spacing)
		var slope: float = rad_to_deg(atan(Vector2(dx, dz).length()))
		var wet: bool = false

		for b in range(-1, 2):
			for a in range(-1, 2):
				wet = wet or water[(c.y + b) * n + c.x + a] != 0

		check(not wet and slope <= MAX_SLOPE_DEG, "%s stands dry on ground of %.1f degrees" % [s[0], slope])
		check((s[1] as Vector2).distance_to(mouth) >= OPENING_M, "%s is clear of the cave's opening (%.1f m)" % [s[0], (s[1] as Vector2).distance_to(mouth)])


func _items(dir: String, said: Array):
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, text): said.append(str(text))
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items._goals_loaded = true
	return items


# The members at their spots, keeping off, watching, standing per tribe and anger.
func _npcs() -> void:
	var said: Array = []
	var items = _items("user://test_goblin_camp", said)
	items.peer_connected_hello(1, "goblin-test-key1")
	var skritch: Dictionary = {}

	for m in tribe["members"]:
		if str(m["id"]) == "skritch":
			skritch = m

	var spot: Vector3 = Vector3(float(skritch["spot"]["x"]), 10.0, float(skritch["spot"]["z"]))
	var player: Array = [spot + Vector3(-30.0, 0.0, 0.0)]
	var npcs = NpcsScript.new()
	npcs.hour_now = func(): return 3.0   # the middle of the night: the town sleeps, the goblins keep their spots
	npcs.ground_height = func(_x, _z): return 10.0
	npcs.player_positions = func(): return player
	npcs.setup("")
	var clock: Array = [0.0]
	var tribes = TribesScript.new()
	tribes.items = items
	tribes.npcs = npcs
	tribes.game_seconds = func(): return clock[0]
	tribes.players = func() -> Array: return [{"peer": 1, "key": "goblin-test-key1", "pos": player[0]}]
	tribes.setup("")
	npcs.wary = tribes.avoid
	items.rep_key = tribes.rep_id
	items.report_position(1, player[0])
	var run = func(seconds: float) -> void:
		for k in int(seconds * 10.0):
			tribes.tick(0.1)
			npcs.tick(0.1)

	run.call(1.0)

	for m in tribe["members"]:
		var npc: Dictionary = npcs.npcs[str(m["id"])]
		check(Vector2(npc["pos"].x, npc["pos"].z).distance_to(Vector2(float(m["spot"]["x"]), float(m["spot"]["z"]))) < 0.5, "%s stands at its spot by night" % m["id"])
		check(str(npc["tribe"]) == "ragtooth" and str(npc["outfit"]) == "goblin:%d" % int(m["body"]), "%s is a Ragtooth goblin with its look" % m["id"])

	# A stranger walks up slowly: the trader lets them to its trader keep distance (inside talking range), and backs off from closer.
	var att: Dictionary = data_att()
	var keep: float = float(att["trader_keep_m"]["Stranger"])
	check(keep < 3.0, "a stranger can come within the client's talk reach of the trader (dialogue_view.gd 3 m; keeps %.1f m)" % keep)
	var npc_s: Dictionary = npcs.npcs["skritch"]
	player[0] = spot + Vector3(-(keep - 1.5), 0.0, 0.0)
	items.report_position(1, player[0])
	run.call(6.0)   # the jump there reads as a rush at first (it backs off further), then it settles at the calm distance
	var d: float = Vector2(npc_s["pos"].x - player[0].x, npc_s["pos"].z - player[0].z).length()
	check(d >= keep - 0.3, "the trader backs off from a stranger too near (%.2f m, keeps %.1f)" % [d, keep])
	check(Vector2(npc_s["pos"].x - spot.x, npc_s["pos"].z - spot.z).length() <= float(tribes.cfg["leash_m"]) + 0.01, "never past its leash")
	var facing: Vector2 = Vector2(cos(float(npc_s["heading"])), sin(float(npc_s["heading"])))
	check(facing.dot(Vector2(player[0].x - npc_s["pos"].x, player[0].z - npc_s["pos"].z).normalized()) > 0.9, "and keeps its eyes on them")
	var held: Vector3 = npc_s["pos"]
	run.call(3.0)
	check(npc_s["pos"].distance_to(held) < 0.05, "it holds still with the player just outside its keep distance")
	check(tribes.refuse(1, "skritch") == "", "a calm stranger may talk to the trader")

	# Pressing it all the way: it stops at the end of its leash, cornered, and still faces the player.
	for k in 20:
		player[0] = npc_s["pos"] + Vector3(-1.0, 0.0, 0.0)
		run.call(0.5)

	check(Vector2(npc_s["pos"].x - spot.x, npc_s["pos"].z - spot.z).length() <= float(tribes.cfg["leash_m"]) + 0.01, "pushed, it stops at its leash (%.2f m from its spot)" % Vector2(npc_s["pos"].x - spot.x, npc_s["pos"].z - spot.z).length())

	# A weapon in hand (protocol 146 held_item): it keeps further off, stands guard, and will not talk. One only carried in the pack is nothing.
	player[0] = spot + Vector3(-30.0, 0.0, 0.0)
	run.call(20.0)
	var inv = items.inventory_of(1)
	var spear_n: int = items.table.number_of("spear")
	items.report_held(1, spear_n)
	check(not tribes.armed(1), "a spear the player does not have is not in hand")
	inv.add(spear_n, 1)
	check(tribes.armed(1) and items.held_number(1) == spear_n, "once the pack holds it, the spear in hand counts")
	items.report_held(1, 0)
	check(not tribes.armed(1), "a spear only carried in the pack is not a weapon in hand")
	items.report_held(1, spear_n)
	check(tribes.armed(1), "a spear in hand is a weapon in hand")
	check(not tribes.avoid(npc_s).has("guard"), "at 30 m nobody stands guard yet (%s)" % str(tribes.avoid(npc_s)))
	player[0] = npc_s["pos"] + Vector3(-float(att["spook_m"]) + 1.0, 0.0, 0.0)
	items.report_position(1, player[0])
	run.call(4.0)
	check(int(npc_s["state"]) == NpcsScript.GUARD and bool(tribes.avoid(npc_s).get("guard", false)), "a weapon in hand within spook_m: it stands guard (state %d, %s)" % [int(npc_s["state"]), str(tribes.avoid(npc_s))])
	var face: Vector2 = Vector2(cos(float(npc_s["heading"])), sin(float(npc_s["heading"])))
	check(face.dot(Vector2(player[0].x - npc_s["pos"].x, player[0].z - npc_s["pos"].z).normalized()) > 0.8, "facing the armed player")
	player[0] = spot + Vector3(-30.0, 0.0, 0.0)
	items.report_position(1, player[0])
	run.call(10.0)
	var near_p: Dictionary = {"peer": 1, "key": "goblin-test-key1", "pos": spot + Vector3(-5.0, 0.0, 0.0)}
	check(tribes.keep_from("skritch", near_p) >= keep + float(att["armed_keep_m"]) - 0.01, "a weapon carrier is kept further off")
	check(tribes.refuse(1, "skritch") != "", "and is refused talk (%s)" % tribes.refuse(1, "skritch"))
	check(tribes.refuse(1, "skritch", false) == "", "a deal already open goes on")
	inv.remove(spear_n, 1)
	check(not tribes.armed(1), "the spear is gone")
	items.report_held(1, 0)

	# Standing is the tribe's.
	check(tribes.rep_id("skritch") == tribes.rep_id("rukz") and tribes.rep_id("hob") == "hob", "one standing for the tribe, Hob keeps his own")
	items._rep_cfg["w_max"] = 1.0   # this test counts whole standing points; the level weight (G20) is tested in test_reputation_town
	items.add_rep(1, "skritch", 5)
	check(items.rep_points(1, "rukz") == 5 and items.rank_of(items.rep_points(1, "snag")) == "Friend" and items.rep_points(1, "vrixa") == 5 and items.rep_points(1, "grikka") == 5, "standing earned with Skritch counts with Rukz, Snag, Vrixa and Grikka")
	check(tribes.keep_from("skritch", near_p) <= float(att["trader_keep_m"]["Friend"]) + 0.01, "a friend of the tribe may come closer")
	check(tribes.name_of_rep(tribes.rep_id("skritch")) == str(tribe["name"]), "the standing is named for the tribe")
	items._goals = [{"id": "goblin_trade", "title": "Trade with the Ragtooth goblins", "hint": "", "after": [], "check": {"event": "goblin_trade", "count": 1}, "stage": "start"}]   # _items() leaves the goals out; this one is the goal under test
	tribes.note_deal(1, "skritch")
	tribes.note_deal(1, "rukz")
	check(items.rep_points(1, "skritch") == 6, "a deal earns standing once a game day (%d)" % items.rep_points(1, "skritch"))
	clock[0] += TribesScript.DAY_S
	tribes.note_deal(1, "skritch")
	check(items.rep_points(1, "skritch") == 7, "and again the next day")
	check(int(items._goal_state_of(1)["goal_counts"].get("event:goblin_trade", 0)) == 3, "each deal with a member counts for the goal Trade with the Ragtooth goblins (%s)" % str(items._goal_state_of(1)["goal_counts"]))
	items._goals = []

	# Edda's "What about goblins?" (where_line): the camp's way from her post, and the nearest wild goblin cave within hint_far_m.
	var camp_mouth: Vector2 = Vector2(float(tribe["camp"]["mouth"]["x"]), float(tribe["camp"]["mouth"]["z"]))
	var post: Vector3 = Vector3(camp_mouth.x, 0.0, camp_mouth.y - 1000.0)   # 1 km to -z (north) of the mouth: the camp lies south
	var line: String = tribes.where_line(post, PackedVector2Array([Vector2(post.x + 9000.0, post.z), Vector2(post.x + 3000.0, post.z), Vector2(post.x - 20000.0, post.z)]))
	check(line == "The Ragtooth goblins camp in a cave about 1 km south of here. Wild goblins den in a cave about 3 km east.", "Edda names the camp and the nearest wild cave (%s)" % line)
	line = tribes.where_line(post, PackedVector2Array([Vector2(post.x + 9000.0, post.z)]))
	check(line.ends_with("I know of no wild goblin cave within a day's walk."), "a wild cave past hint_far_m is not named (%s)" % line)

	# A blow at a member: nobody is hurt, the tribe turns on that character, the members hide while they are near.
	var origin: Vector3 = npc_s["pos"] + Vector3(-1.5, 1.0, 0.0)
	check(tribes.member_along(origin, Vector3(1.0, 0.0, 0.0), 3.0) == "skritch", "a blow at Skritch finds Skritch")
	check(tribes.member_on_segment(origin, origin + Vector3(5.0, -0.4, 0.0)) == "skritch", "so does an arrow through it")
	said.clear()
	var standing: int = items.rep_points(1, "skritch")
	tribes.harm(1, "skritch")
	check(tribes.angry("ragtooth", "goblin-test-key1") and said.size() >= 1 and str(said[0]).contains("runs"), "the tribe turns on the striker, and says so (%s)" % str(said))
	check(items.rep_points(1, "rukz") == maxi(standing - int(att["attack_rep"]), 0), "the strike costs attack_rep standing with the clan (%d to %d)" % [standing, items.rep_points(1, "rukz")])
	tribes.harm(1, "snag")
	check(items.rep_points(1, "rukz") == maxi(standing - int(att["attack_rep"]), 0), "more blows while angry cost nothing more")
	check(tribes.refuse(1, "rukz") != "" and tribes.refuse(1, "vrixa") != "" and tribes.refuse(1, "grikka") != "" and tribes.refuse(1, "skritch", false) != "", "every member refuses them talk and trade")
	player[0] = npc_s["pos"] + Vector3(-6.0, 0.0, 0.0)
	run.call(30.0)
	var mouth: Vector3 = Vector3(float(camp["mouth"]["x"]), 10.0, float(camp["mouth"]["z"]))
	check(bool(npc_s.get("hidden", false)) and npc_s["pos"].distance_to(mouth) <= 1.5, "Skritch goes into the cave mouth (%s)" % str(npc_s["pos"]))
	check(npcs.rows_near(player[0]).all(func(row): return str(row[0]) != "skritch"), "and is not seen")
	check(tribes.member_along(player[0], (mouth - player[0]).normalized(), 10.0) == "", "nobody in the cave can be struck")
	var skritch_spot: Vector3 = tribes._member["skritch"]["spot"]
	player[0] = Vector3(skritch_spot.x, 10.0, skritch_spot.z) + Vector3(0.0, 0.0, -22.0)   # near its spot, but past angry_keep_m plus 5 m from the mouth
	check(Vector2(player[0].x - mouth.x, player[0].z - mouth.z).length() > float(att["angry_keep_m"]) + TribesScript.HIDE_EXTRA_M, "the striker stands out of the mouth's reach")
	run.call(float(tribes.cfg.get("calm_s", 30.0)) + 10.0)
	check(bool(npc_s.get("hidden", false)), "it stays in while the striker waits at the camp, far from the mouth")
	player[0] = mouth + Vector3(-80.0, 0.0, 0.0)
	run.call(float(tribes.cfg.get("calm_s", 30.0)) * 0.5)
	check(bool(npc_s.get("hidden", false)), "it waits in the cave a while after they go")
	run.call(float(tribes.cfg.get("calm_s", 30.0)) + 5.0)
	check(not bool(npc_s.get("hidden", false)), "then comes out")
	clock[0] += float(att["anger_game_days"]) * TribesScript.DAY_S + 1.0
	check(not tribes.angry("ragtooth", "goblin-test-key1") and tribes.refuse(1, "skritch") == "", "after anger_game_days they deal again")

	# The trade window and the talk go through the refusal.
	var trade = TradeScript.new()
	trade.items = items
	trade.npcs = npcs
	trade.setup("")
	var opened: Array = []
	trade.send_shop = func(_peer, npc, _t, _ids, _p, _g, _b, _ti, _tr, _st, _su, _pu): opened.append(npc)
	trade.refuse = tribes.refuse
	player[0] = npc_s["pos"] + Vector3(-float(att["trader_keep_m"]["Trusted"]) - 1.0, 0.0, 0.0)
	items.report_position(1, player[0])
	run.call(3.0)
	check(trade.open(1, "skritch") and opened == ["skritch"], "Skritch's trade pile opens for a calm player")
	tribes.harm(1, "skritch")
	check(not trade.open(1, "skritch") and opened.size() == 1, "and not for one the tribe is angry with")
	check(trade.deal(1, "skritch", 0, 0, 1) != "" and not str(trade.deal(1, "skritch", 0, 0, 1)).begins_with("Bought"), "a deal in an open window is refused too")
	var talk = DialogueScript.new()
	talk.items = items
	talk.npcs = npcs
	talk.trade = trade
	var lines: Array = []
	talk.send_say = func(_peer, _id, _n, text, _v, _c, ends): lines.append([text, ends])
	talk.setup("")
	talk.refuse = tribes.refuse
	talk.talk(1, "skritch", -1)
	check(lines.size() == 1 and bool(lines[0][1]) and str(lines[0][0]).contains("No talk"), "the talk ends at once with why (%s)" % str(lines))


# Camp life (Dave 20 Nov 2026): every member keeps busy on its round of chores between the camp's fixed points, one hunts at a time through
# the cave mouth, the trader stays by the fire, and every move is eased (speed and turn rate bounded).
func _chores() -> void:
	var said: Array = []
	var items = _items("user://test_goblin_camp_chores", said)
	items.peer_connected_hello(1, "goblin-test-key3")
	var fire: Vector3 = Vector3(float(camp["fire"]["x"]), 10.0, float(camp["fire"]["z"]))
	var player: Array = [fire + Vector3(-12.4, 0.0, -26.5)]   # out on the flat toward the spawn, past watch_m from the camp and clear of the gathering points, but the mouth and every chore point inside near_m (npcs.json 60 m), so all step at 10 Hz
	var npcs = NpcsScript.new()
	npcs.hour_now = func(): return 12.0
	npcs.ground_height = func(_x, _z): return 10.0
	npcs.player_positions = func(): return player
	npcs.setup("")
	var tribes = TribesScript.new()
	tribes.items = items
	tribes.npcs = npcs
	tribes.game_seconds = func(): return 0.0
	tribes.players = func() -> Array: return [{"peer": 1, "key": "goblin-test-key3", "pos": player[0]}]
	tribes.setup("")
	npcs.wary = tribes.avoid
	npcs.chores = tribes.chore_plan
	items.report_position(1, player[0])
	var chores: Dictionary = camp.get("chores", {})
	var points: Array = []

	for kind in ["wood", "fibre"]:
		for row in (chores.get("points", {}) as Dictionary).get(kind, []):
			points.append(Vector3(float(row[0]), 10.0, float(row[1])))

	check(not points.is_empty(), "the camp has wood and fiber points")
	var ids: Array = []

	for m in tribe["members"]:
		ids.append(str(m["id"]))
		check(not (m.get("chores", []) as Array).is_empty(), "%s has chores" % m["id"])

	var worked: Dictionary = {}
	var went_out: Dictionary = {}
	var away_seen: Dictionary = {}
	var most_away: int = 0
	var trader_far: float = 0.0
	var fastest: float = 0.0
	var sharpest: float = 0.0
	var last: Dictionary = {}
	var top: float = maxf(float(chores.get("walk_mps", 1.1)), maxf(float(tribes.cfg.get("back_off_mps", 2.4)), float(tribes.cfg.get("flee_mps", 4.0))))

	for step in 9000:   # 15 minutes at 10 Hz
		tribes.tick(0.1)
		npcs.tick(0.1)
		var away_now: int = 0

		for id in ids:
			var npc: Dictionary = npcs.npcs[id]

			if last.has(id) and not bool(npc.get("away", false)) and not bool(last[id][2]):
				fastest = maxf(fastest, Vector2(npc["pos"].x - last[id][0].x, npc["pos"].z - last[id][0].z).length() / 0.1)
				sharpest = maxf(sharpest, absf(angle_difference(float(last[id][1]), float(npc["heading"]))) / 0.1)

			last[id] = [npc["pos"], npc["heading"], bool(npc.get("away", false))]

			if int(npc["state"]) == NpcsScript.WORK:
				worked[id] = true

			for q in points:
				if Vector2(npc["pos"].x - q.x, npc["pos"].z - q.z).length() < 1.0:
					went_out[id] = true

			if bool(npc.get("away", false)):
				away_now += 1
				away_seen[id] = true
				check(npcs.rows_near(player[0]).all(func(row): return str(row[0]) != id), "%s is not seen while away hunting" % id)

			if id == "skritch":
				trader_far = maxf(trader_far, Vector2(npc["pos"].x - fire.x, npc["pos"].z - fire.z).length())

		most_away = maxi(most_away, away_now)

	for id in ids:
		check(worked.has(id), "%s does a chore (WORK) in 15 minutes" % id)

	check(went_out.has("rukz") and went_out.has("snag"), "the gatherers walk out to the wood and fiber points (%s)" % str(went_out.keys()))
	check(away_seen.has("rukz"), "a hunter goes out through the cave (%s)" % str(away_seen.keys()))
	check(most_away <= 1, "one hunts at a time (%d)" % most_away)
	check(trader_far <= float(tribes.cfg.get("leash_m", 8.0)) + 1.0, "the trader stays by the fire (%.1f m at most)" % trader_far)
	check(fastest <= top + 0.05, "nobody moves faster than its pace allows (%.2f m/s)" % fastest)
	check(sharpest <= deg_to_rad(float(tribes.cfg.get("turn_dps", 160.0))) + 0.01, "nobody spins: turns at most turn_dps (%.0f deg/s)" % rad_to_deg(sharpest))
	var defaults: Array = chores.get("default_jobs", [])
	check(not defaults.is_empty() and defaults.all(func(j): return (chores.get("jobs", {}) as Dictionary).has(j) and str(j) != "hunt"), "a member with no chores list of its own takes the camp's default round (%s)" % str(defaults))
	var snag_jobs: Array = tribes._member["snag"]["chores"]
	tribes._member["snag"]["chores"] = []
	var fresh: Dictionary = {"id": "snag", "pos": tribes._member["snag"]["spot"], "heading": 0.0}
	tribes.chore_plan(fresh, 0.0)
	tribes.chore_plan(fresh, 1000.0)
	tribes._member["snag"]["chores"] = snag_jobs
	check(str(fresh.get("chore", {}).get("job", "")) in defaults, "and starts on it (%s)" % str(fresh.get("chore", {})))

	# Boxed in (nothing it may step on): it gives up the walk after twice the walk time plus 10 s and does the chore where it stands, no freeze.
	npcs.blocked = func(_x, _z): return true
	var stuck: Dictionary = npcs.npcs["snag"]
	stuck.erase("chore")
	var stuck_at: Vector3 = stuck["pos"]
	var gave_up: bool = false

	for k in 4000:
		tribes.tick(0.1)
		npcs.tick(0.1)

		if int(stuck["state"]) == NpcsScript.WORK:
			gave_up = true
			break

	npcs.blocked = Callable()
	check(gave_up and stuck["pos"].distance_to(stuck_at) < 0.5, "a boxed-in member still gets to its chore, where it stands (state %d)" % int(stuck["state"]))

	# Nervous at work: someone inside watch_m (past its keep distance) is watched, chore or not.
	player[0] = stuck["pos"] + Vector3(0.0, 0.0, 12.0)
	run_for(tribes, npcs, 1.5)
	var eyes: Vector2 = Vector2(cos(float(stuck["heading"])), sin(float(stuck["heading"])))
	check(int(stuck["state"]) == NpcsScript.WALK or eyes.dot(Vector2(player[0].x - stuck["pos"].x, player[0].z - stuck["pos"].z).normalized()) > 0.9, "a member at its chore turns to watch a character 12 m off")
	player[0] = fire + Vector3(-12.4, 0.0, -26.5)

	# What the camp costs a tick, for the NPC budget (test_npcs: 60 townsfolk under 1 ms): chores alone, then with a weapon carrier in sight.
	var t0: int = Time.get_ticks_usec()

	for k in 600:
		tribes.tick(0.1)
		npcs.tick(0.1)

	var calm_ms: float = float(Time.get_ticks_usec() - t0) / 600.0 / 1000.0
	var spear_n: int = items.table.number_of("spear")
	items.inventory_of(1).add(spear_n, 1)
	items.report_held(1, spear_n)
	player[0] = fire + Vector3(-6.0, 0.0, 0.0)
	items.report_position(1, player[0])
	t0 = Time.get_ticks_usec()

	for k in 600:
		tribes.tick(0.1)
		npcs.tick(0.1)

	var armed_ms: float = float(Time.get_ticks_usec() - t0) / 600.0 / 1000.0
	print("goblin camp cost: %d members, %.3f ms per 10 Hz tick at their chores, %.3f ms with a weapon carrier by the fire (whole ServerNpcs tick, townsfolk included)" % [ids.size(), calm_ms, armed_ms])
	check(ids.any(func(id): return int(npcs.npcs[id]["state"]) == NpcsScript.GUARD), "with a spear in hand by the fire, the members stand guard")


# The camp stock across a server restart (gate review of #1369): the fill start saved in tribes_state.json is read back, so after a stop and a
# start the stock is what the game clock says (no reset to empty, no second fill), the first tick after the start does not move it, and an
# older state file without stock_from still loads (its stock starts on that run).
func _stock_restart() -> void:
	var dir: String = "user://test_goblin_camp_stock"
	var said: Array = []
	var items = _items(dir, said)
	var data: Dictionary = camp.get("stock", {})
	var fire_day: int = int(data["per_game_day"]["firewood"])
	var fire_cap: int = int(data["cap"]["firewood"])
	var clock: Array = [7200.0]
	var first = TribesScript.new()
	first.items = items
	first.game_seconds = func(): return clock[0]
	first.players = func() -> Array: return []
	first.setup(dir)
	first.tick(0.1)   # the server's first tick starts the fill and saves it
	check(FileAccess.file_exists(dir.path_join(TribesScript.FILE)), "the fill start is written to the tribes state file")
	clock[0] += 1.5 * TribesScript.DAY_S
	var before: int = int(first.stock("ragtooth").get("firewood", -1))
	check(before == int(floor(fire_day * 1.5)), "a game day and a half in, the chest holds %d firewood (%d)" % [int(floor(fire_day * 1.5)), before])

	# Stop and start: a new ServerTribes over the same store and the same game clock.
	var second = TribesScript.new()
	second.items = items
	second.game_seconds = func(): return clock[0]
	second.players = func() -> Array: return []
	second.setup(dir)
	second.tick(0.1)
	check(int(second.stock("ragtooth").get("firewood", -1)) == before, "after a restart the stock is the same (%d, was %d): no reset, no second fill" % [int(second.stock("ragtooth").get("firewood", -1)), before])
	clock[0] += TribesScript.DAY_S
	check(int(second.stock("ragtooth").get("firewood", -1)) == mini(fire_cap, int(floor(fire_day * 2.5))), "and it goes on filling from the first start (%d)" % int(second.stock("ragtooth").get("firewood", -1)))

	# An older state file (camp life, before the light version) has no stock_from: it loads, keeps its anger rows, and the fill starts now.
	var old: FileAccess = FileAccess.open(dir.path_join(TribesScript.FILE), FileAccess.WRITE)
	old.store_string(JSON.stringify({"version": 1, "tribes": {"ragtooth": {"goblin-test-key9": {"angry_until": clock[0] + 1000.0}}}}))
	old.close()
	var third = TribesScript.new()
	third.items = items
	third.game_seconds = func(): return clock[0]
	third.players = func() -> Array: return []
	third.setup(dir)
	check(third.angry("ragtooth", "goblin-test-key9"), "an older state file still loads its anger")
	third.tick(0.1)
	check(third.stock("ragtooth").values().all(func(n): return int(n) == 0), "and its stock starts empty on that run (%s)" % str(third.stock("ragtooth")))
	check(FileAccess.get_file_as_string(dir.path_join(TribesScript.FILE)).contains("stock_from"), "and the fill start is saved into it")


func run_for(tribes, npcs, seconds: float) -> void:
	for k in int(seconds * 10.0):
		tribes.tick(0.1)
		npcs.tick(0.1)


func data_att() -> Dictionary:
	return (JSON.parse_string(FileAccess.get_file_as_string(TribesScript.PATH)) as Dictionary)["attitudes"][str(tribe["attitude"])]


# The camp fire beside Edda and Hob's, and the ground kept clear round it.
func _server() -> void:
	var said: Array = []
	var items = _items("user://test_goblin_camp_fire", said)
	items.peer_connected_hello(1, "goblin-test-key2")
	items.camp_fire_on = true
	items._camp_fire_tick()
	var fires: Array = NpcCamp.fires()
	check(fires.size() >= 2 and str(fires[0]["owner"]) == "Edda and Hob's", "Edda and Hob's fire comes first, the tribe's after")
	var at: Vector2 = Vector2(float(camp["fire"]["x"]), float(camp["fire"]["z"]))
	var id: int = 0

	for k in fires.size():
		if Vector2(float(fires[k]["x"]), float(fires[k]["z"])).distance_to(at) < 0.01:
			id = int(items._camp_fire_ids.get(k, 0))

	check(items._items.has(id) and ItemsScript.fire_is_lit(int(items._items[id]["fire"]["state"])), "the Ragtooth fire is laid and burning")
	check(items._items.has(int(items._camp_fire_ids.get(0, 0))), "Edda and Hob's fire is laid as before")

	if not items._items.has(id):
		return

	check(items._fire_extra(items._items[id]) == {"camp": 1}, "clients see it as a camp fire")
	items.report_position(1, Vector3(at.x + 1.5, 10.0, at.y))
	said.clear()
	items.action(1, Net.ACT_FUEL, id, 0, 0, Vector3.ZERO)
	check(said.any(func(t): return str(t).contains("Ragtooth")), "a use is refused in the tribe's name (%s)" % str(said))
	check(NpcCamp.owner_near(Vector3(at.x, 0.0, at.y)) == str(camp["fire_owner"]), "the client names it for the tribe")
	var cfg: Dictionary = PlacementRules.load_config()
	check(PlacementRules.blocked(cfg, "campfire_kit", Vector3(at.x + 2.0, 10.0, at.y), []) == "tribe_camp", "the ghost is red by the goblin camp")
	check(PlacementRules.reason_text("tribe_camp").contains("goblin camp"), "and says why")
	check(PlacementRules.blocked(cfg, "campfire_kit", Vector3(at.x - float(camp["keep_m"]) - 5.0, 10.0, at.y), []) == "", "and is free past keep_m, clear of the props")
	_props(items, said, cfg)


# The camp's chest, racks and benches (camp life stage A, Dave 20 Nov 2026): laid once, never saved, and nobody takes, opens, loots, uses,
# sits on, locks, repairs or crafts at them.
func _props(items, said: Array, cfg: Dictionary) -> void:
	var rows: Array = camp.get("props", [])
	var kinds: Dictionary = {}

	for prop in rows:
		kinds[str(prop["kind"])] = true
		check(items._structures.has(str(prop["kind"])), "the %s is an existing structure kind" % str(prop["kind"]))

	check(kinds.has("small_chest") and kinds.has("log_bench") and (kinds.has("drying_rack") or kinds.has("tanning_rack")), "a chest, benches and a rack (%s)" % str(kinds.keys()))
	items._tribe_props_tick()
	var laid: Array = []

	for prop in NpcCamp.props():
		if str(prop["tribe"]) != "ragtooth":
			continue

		var k: int = NpcCamp.props().find(prop)
		laid.append(int(items._tribe_prop_ids.get(k, 0)))

	check(laid.size() == rows.size() and laid.all(func(i): return items._items.has(i)), "every prop is laid (%s)" % str(laid))
	var count: int = items._items.size()
	items._tribe_props_tick()
	check(items._items.size() == count, "a second tick lays nothing more")

	for i in laid:
		var it: Dictionary = items._items.get(i, {})
		check(bool(it.get("struct", {}).get("transient", false)) and ItemsScript._not_in_area(it), "the %s is transient, never saved" % str(it.get("struct", {}).get("kind", "?")))
		items.report_position(1, it.get("pos", Vector3.ZERO) + Vector3(1.0, 0.0, 0.0))

		for act in [Net.ACT_USE_STRUCT, Net.ACT_CHEST_OPEN, Net.ACT_CHEST_LOCK, Net.ACT_REPAIR_STRUCT]:
			said.clear()
			items.action(1, act, i, 0, 1, Vector3.ZERO)
			check(said.any(func(t): return str(t).contains("Ragtooth camp")), "action %d on the %s is refused (%s)" % [act, str(it["struct"]["kind"]), str(said)])

		said.clear()
		items._take_down(1, items._inventories[items._peer_key[1]], i)
		check(items._items.has(i) and said.any(func(t): return str(t).contains("Ragtooth camp")), "the %s cannot be taken down" % str(it["struct"]["kind"]))
		check(items._chest_of(1, i) == null, "the %s has no store to open or loot" % str(it["struct"]["kind"]))
		check(PlacementRules.blocked(cfg, "campfire_kit", it["pos"] + Vector3(1.0, 0.0, 0.0), []) == "tribe_camp", "nothing is put down by the %s" % str(it["struct"]["kind"]))

		if str(it["struct"]["kind"]).ends_with("_rack"):
			check(items.serving_station(1, str(it["struct"]["kind"]), 1) < 0, "nobody crafts at the camp's %s" % str(it["struct"]["kind"]))

	# The light version (Dave 20 Nov 2026): the chest and racks fill on the game clock to a capped stock of catalog items, and say so when used.
	var stock: Dictionary = camp.get("stock", {})

	for id in (stock.get("per_game_day", {}) as Dictionary):
		check(items.table.number_of(str(id)) != 0 and int((stock.get("cap", {}) as Dictionary).get(id, 0)) > 0, "the camp stock's %s is a catalog item with a cap" % id)

	var clock: Array = [5000.0]
	var tribes = TribesScript.new()
	tribes.items = items
	tribes.game_seconds = func(): return clock[0]
	tribes.setup("")
	items.tribe_stock_line = tribes.stock_line
	check(tribes.stock("ragtooth").values().all(func(n): return int(n) == 0), "the stock starts empty (%s)" % str(tribes.stock("ragtooth")))
	check(tribes.stock_line("ragtooth", "small_chest") == "It is empty for now.", "an empty chest says so (%s)" % tribes.stock_line("ragtooth", "small_chest"))
	clock[0] += TribesScript.DAY_S
	var day: Dictionary = tribes.stock("ragtooth")
	check(int(day.get("firewood", 0)) == int(stock["per_game_day"]["firewood"]) and int(day.get("raw_meat", 0)) == int(stock["per_game_day"]["raw_meat"]), "a game day brings per_game_day of each (%s)" % str(day))
	clock[0] += 100.0 * TribesScript.DAY_S
	var full: Dictionary = tribes.stock("ragtooth")
	check((stock.get("cap", {}) as Dictionary).keys().all(func(id): return int(full.get(id, -1)) == int(stock["cap"][id])), "and it stops at its cap (%s)" % str(full))
	var chest_line: String = tribes.stock_line("ragtooth", "small_chest")
	check(chest_line.begins_with("In it: ") and chest_line.contains("%d firewood" % int(stock["cap"]["firewood"])) and chest_line.contains(" and "), "the chest names what it holds (%s)" % chest_line)
	check(tribes.stock_line("ragtooth", "log_bench") == "", "a bench holds nothing")

	for i in laid:
		if str(items._items[i]["struct"]["kind"]) == "small_chest":
			said.clear()
			items.action(1, Net.ACT_CHEST_OPEN, i, 0, 1, Vector3.ZERO)
			check(said.size() == 1 and str(said[0]).contains("Ragtooth camp") and str(said[0]).contains(chest_line), "opening the camp chest is refused, with what is in it (%s)" % str(said))
			check(items._chest_of(1, i) == null, "and still nothing can be taken out")
		elif str(items._items[i]["struct"]["kind"]) == "tanning_rack":
			said.clear()
			items.action(1, Net.ACT_USE_STRUCT, i, 0, 1, Vector3.ZERO)
			check(said.size() == 1 and str(said[0]).contains("hide"), "the tanning rack says what is stretched on it (%s)" % str(said))

	items.tribe_stock_line = Callable()

