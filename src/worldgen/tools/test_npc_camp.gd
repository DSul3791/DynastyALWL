extends SceneTree

# Edda and Hob's camp under its tree (Dave 17 Nov 2026, moved to the starter town 20 Nov 2026; data/npcs/camp.json, src/shared/npc_camp.gd). Checks, on the real code and data:
# - the flora placer still stands a sheltering tree at the camp tree's foot, the fire spot is under its rain shelter (Cover index, as the server
#   fills it) and the two NPC spots are clear of trees and shrubs (the camp markers clear no wood);
# - Hob takes his own post and Edda her own chair there, facing the fire, and the town's middle does not move; then they keep busy round the camp;
# - the server lays the large camp fire, keeps it lit in rain, never saves it, lays it again when it goes, and refuses every use of it;
# - a world saved before the camp (admin markers and NPC homes at the old town, a saved fire) loads with Hob and Edda at the camp tree and the camp fire laid;
# - nothing is put down within keep_m of the tree (the ghost and the server), and the server's tree hit refuses the camp tree;
# - camp.json "area" holds every camp spot (keep-world risk R1: the deploy check reads it to keep the camp off a player's build);
# - the camp's ground is trodden: no plant or shrub over knee height within camp.json trodden.radius_m of the fire, trees kept.
#   godot --headless --path . --script res://src/worldgen/tools/test_npc_camp.gd

const NpcCamp := preload("res://src/shared/npc_camp.gd")
const HeldTool := preload("res://src/worldgen/tools/held_tool.gd")
const NpcsScript := preload("res://src/stream/server_npcs.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const PlacementRules := preload("res://src/shared/placement_rules.gd")
const CoverScript := preload("res://src/shared/cover.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const GeneratorScript := preload("res://src/worldgen/runtime/terrain_generator.gd")
const WorldSettingsScript := preload("res://src/worldgen/settings/world_settings.gd")
const TileHeightScript := preload("res://src/worldgen/tile/tile_height.gd")
const TableSetScript := preload("res://src/worldgen/tables/table_set.gd")
const PlacerScript := preload("res://src/worldgen/runtime/flora_placer.gd")
const SpawnPoint := preload("res://src/shared/spawn_point.gd")
const BodyModels := preload("res://src/client/character/body_models.gd")
const NpcViewScript := preload("res://src/client/npc_view.gd")

const PEN_REACH_M := 40.0   # a trader's pen animals graze at most this far from the camp fire (Dave 25 Dec 2026: "stay close to the camp")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var tree: Vector2 = NpcCamp.tree_spot()
	var fire: Vector2 = NpcCamp.fire_spot()
	var markers: Array = (JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/markers.json")) as Dictionary)["markers"]
	var own: Dictionary = {}   # npc id -> marker row (the last one; Hob and Edda have one each)
	var owned: Array = []   # every row with an owner (a trainer has a post and a bed)

	for m in markers:
		if m.has("npc"):
			own[str(m["npc"])] = m
			owned.append(m)

	check(tree.x != INF and fire.x != INF, "camp.json gives the tree and the fire")
	check(own.has("hob") and own.has("edda"), "Hob and Edda each have their own camp marker")
	_flora(tree, fire, owned)
	_npcs(fire, own)
	_server(tree, fire)
	_old_world(fire, own)
	_area(fire, markers)
	print("npc camp: %d failures" % failures)
	quit(1 if failures > 0 else 0)


# camp.json "area" (keep-world risk R1, 22 Dec 2026): tools/deploy_release.ps1 -World Keep stops when a player piece stands inside these circles, so
# they must hold the whole camp: the fire's keep_m, Hob's wagon with its clear_m, each caravan wagon with its half length and keep_m, every marker.
func _area(fire: Vector2, markers: Array) -> void:
	check(NpcCamp.area_circles().size() >= 1, "camp.json has the camp's area circles")
	var cfg: Dictionary = NpcCamp.cfg()
	var spots: Array = [[fire, float(cfg.get("keep_m", 0.0)), "the camp fire"]]
	var hob: Dictionary = cfg.get("wagon", {})

	if hob.has("x"):
		spots.append([Vector2(float(hob["x"]), float(hob["z"])), float(hob.get("clear_m", 0.0)), "Hob's wagon"])

	for w in NpcCamp.caravan_wagons():
		spots.append([Vector2(float(w["x"]), float(w["z"])), float((w.get("size", [0.0]) as Array)[0]) * 0.5 + float(cfg.get("caravan", {}).get("keep_m", 0.0)), str(w["id"])])

	for w in NpcCamp.port_carts():   # G12 slice 2: a far vendor's cart and fire keep their ground like a caravan wagon's
		spots.append([Vector2(float(w["x"]), float(w["z"])), float((w.get("size", [0.0]) as Array)[0]) * 0.5 + float(cfg.get("caravan", {}).get("keep_m", 0.0)), str(w["id"])])
		spots.append([Vector2(float(w["fire"]["x"]), float(w["fire"]["z"])), float(cfg.get("caravan", {}).get("keep_m", 0.0)), str(w["id"]) + "'s fire"])

	for m in markers:
		spots.append([Vector2(float(m["x"]), float(m["z"])), 2.0, str(m.get("id", "marker"))])

	for s in spots:
		var inside: bool = false

		for c in NpcCamp.area_circles():
			inside = inside or (s[0] as Vector2).distance_to(Vector2(c.x, c.y)) + float(s[1]) <= c.z + 0.01

		check(inside, "the camp area holds %s with %.1f m round it (%s)" % [s[2], float(s[1]), str(s[0])])

	check(NpcCamp.within_area(fire) and not NpcCamp.within_area(fire + Vector2(200.0, 0.0)), "within_area: the fire is in, 200 m east is out")
	# A trader's pen (server_beasts.gd) moves with the camp (Dave 25 Dec 2026: Wren's tame animals stood on Sea Rd; her pen stayed at her old cart
	# spot when the camp moved on 21 Dec): its whole grazing circle stays within PEN_REACH_M of the camp fire.
	var shops: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/shops.json"))
	var pens: int = 0

	for npc_id in shops:
		var pen: Variant = shops[npc_id].get("pen", {}) if shops[npc_id] is Dictionary else {}

		if pen is Dictionary and (pen as Dictionary).has("x"):
			pens += 1
			var reach: float = Vector2(float(pen["x"]), float(pen["z"])).distance_to(fire) + float(pen.get("keep_m", 14.0))
			check(reach <= PEN_REACH_M, "%s's pen grazes within %.0f m of the camp fire (%.1f m)" % [npc_id, PEN_REACH_M, reach])
			var held: bool = false

			for c in NpcCamp.area_circles():   # the keep-world deploy check keeps player builds out of the pen too
				held = held or Vector2(float(pen["x"]), float(pen["z"])).distance_to(Vector2(c.x, c.y)) + float(pen.get("keep_m", 14.0)) <= c.z + 0.01

			check(held, "the camp area holds %s's pen" % npc_id)

	check(pens >= 1, "shops.json has a trader's pen (Wren's)")
	# G12 slice 2 (R-WORLD-VENDOR-SHELTER at the port): Corwin has his cart and his own lit fire, apart from the caravan's ring.
	var corwin_rows: Array = NpcCamp.port_carts().filter(func(w): return str(w.get("keeper", "")) == "corwin")
	var corwin: Dictionary = {"x": float(corwin_rows[0]["x"]), "z": float(corwin_rows[0]["z"])} if not corwin_rows.is_empty() else {}
	var owners: Array = NpcCamp.fires().map(func(f): return str(f["owner"]))
	check(not corwin.is_empty() and NpcCamp.wagon_of("corwin").is_empty() and not NpcCamp.caravan_wagons().any(func(w): return "corwin" in (w.get("owners", []) as Array)), "Corwin has his own cart, not one of the caravan's wagons; it holds no bed, so he sleeps in bed_corwin")
	check(owners.has("Corwin's") and NpcCamp.town_fires() == NpcCamp.fires().size() - NpcCamp.tribe_camps().size(), "Corwin's fire is laid as a camp fire, before the goblin fires (%s)" % str(owners))
	check(not corwin.is_empty() and NpcCamp.keep_reason(Vector3(float(corwin["x"]), 0.0, float(corwin["z"]))) == "camp", "nothing is put down on Corwin's cart")


# The real placer: the camp tree stands where camp.json says, shelters the fire, and the camp spots stand clear.
func _flora(tree: Vector2, fire: Vector2, owned: Array) -> void:
	var world: String = "res://worlds/base_world"
	var errors: Array = []
	var settings = WorldSettingsScript.load_from_file(world + "/world.json", errors)
	var rules: Dictionary = TileHeightScript.load_rules(world + "/plan/tile_rules.json", errors)
	var tables = TableSetScript.new()
	errors.append_array(tables.load_directory())
	var generator = GeneratorScript.new()
	generator.setup(settings, rules, tables, world + "/tiles")
	var placer = PlacerScript.new()
	placer.setup(generator, tables, rules)
	var index = CoverScript.Index.new()
	var blockers: Array = []   # [Vector2 foot, name]
	var camp_tree: Array = []
	var households: Array = []   # [foot, height, ground y] of every tree is_camp_tree keeps: the camp's and each caravan household's
	var lo: Vector2i = placer.chunk_of(tree.x - 55.0, tree.y - 55.0)   # out past the caravan households' trees and wagons
	var hi: Vector2i = placer.chunk_of(tree.x + 55.0, tree.y + 55.0)

	for ci in range(lo.x, hi.x + 1):
		for cj in range(lo.y, hi.y + 1):
			var made: Dictionary = placer.chunk_items(Vector2i(ci, cj))
			CoverScript.add_chunk(index, Vector2i(ci, cj), made, func(species_id: int) -> Array:   # as server_flora._fill_cover
				var item: Dictionary = placer.species_by_id(species_id)
				return [] if item.is_empty() else [int(item["kind"]), float(item["crown"]), float(item["height_ref"]), CoverScript.is_deciduous(str(item.get("name", "")))])

			for n in range(made["ids"].size()):
				var row: Dictionary = placer.species_of(made["ids"][n])
				var p: Vector3 = made["positions"][n]

				if row.is_empty() or int(row["kind"]) > PlacerScript.KIND_SHRUB:
					continue

				blockers.append([Vector2(p.x, p.z), str(row["name"])])

				if int(row["kind"]) == PlacerScript.KIND_TREE and Vector2(p.x, p.z).distance_to(tree) <= NpcCamp.TREE_MATCH_M:
					camp_tree = [str(row["name"]), p, float(made["heights"][n])]

				if int(row["kind"]) == PlacerScript.KIND_TREE and NpcCamp.is_camp_tree(p):
					households.append([Vector2(p.x, p.z), float(made["heights"][n]), p.y])

	var circle: bool = not NpcCamp.cfg().has("tree")   # the wagon circle round one large fire on open grass (Dave 21 Dec 2026): no camp tree

	if circle:
		for b in blockers:
			check((b[0] as Vector2).distance_to(fire) >= 3.0, "the fire is clear of the %s at %s" % [b[1], str(b[0])])
	else:
		check(not camp_tree.is_empty(), "a placer tree stands at the camp tree's foot %s" % str(tree))

		if camp_tree.is_empty():
			return

		check(float(camp_tree[2]) >= CoverScript.SHELTER_MIN_HEIGHT_M, "the camp tree (%s, %.1f m) is tall enough to shelter" % [camp_tree[0], float(camp_tree[2])])
		check(index.covers(Vector3(fire.x, float(camp_tree[1].y) + 0.3, fire.y)), "the fire spot is inside the camp tree's rain shelter")
		var inside: float = float(NpcCamp.cfg()["fire"].get("inside_m", 1.0))
		var shelter_m: float = float(NpcCamp.cfg()["tree"].get("shelter_m", 0.0))
		check(absf(fire.distance_to(tree) - (shelter_m - inside)) < 0.1, "the fire is %.1f m inside the shelter line (%.2f m from the trunk)" % [inside, fire.distance_to(tree)])

	for m in owned:
		var at: Vector2 = Vector2(float(m["x"]), float(m["z"]))

		for b in blockers:
			check((b[0] as Vector2).distance_to(at) >= 1.5, "%s's %s is 1.5 m clear of the %s at %s" % [m["npc"], m.get("id", "spot"), b[1], str(b[0])])

	# The trainers' caravan (Dave 5 Dec 2026, camp.json caravan): no tree or shrub stands under a wagon, and each is clear of the camp tree and the others.
	var wagons: Array = NpcCamp.caravan_wagons()
	check(wagons.size() >= 5, "the caravan has its wagons (%d)" % wagons.size())

	for w in wagons:
		var at: Vector2 = Vector2(float(w["x"]), float(w["z"]))
		var reach: float = float(w["size"][0]) * 0.5 + 0.5

		for b in blockers:
			check((b[0] as Vector2).distance_to(at) >= reach, "%s stands clear of the %s at %s" % [w["id"], b[1], str(b[0])])

		check(at.distance_to(tree) > float(NpcCamp.cfg().get("tree", {}).get("shelter_m", 3.0)) + 6.0 and at.distance_to(SpawnPoint.OVERRIDE) > 8.0, "%s is off the camp centre and the spawn" % w["id"])

		for o in wagons:
			check(o == w or at.distance_to(Vector2(float(o["x"]), float(o["z"]))) > 8.0, "%s is apart from %s" % [w["id"], o["id"]])

		if circle:
			check(at.distance_to(fire) > 9.0 and at.distance_to(fire) < 15.0, "%s is on the ring round the fire (%.1f m)" % [w["id"], at.distance_to(fire)])
			continue

		# Its household under its own tree (R-WORLD-VENDOR-SHELTER): the tree stands, shelters the owners' posts, and their fire faces the camp tree.
		var own: Vector2 = Vector2(float(w["tree"]["x"]), float(w["tree"]["z"]))
		var found: Array = households.filter(func(h): return (h[0] as Vector2).distance_to(own) <= NpcCamp.TREE_MATCH_M)
		check(found.size() == 1 and float(found[0][1]) >= CoverScript.SHELTER_MIN_HEIGHT_M, "%s's tree stands at %s" % [w["id"], str(own)])
		check(at.distance_to(own) <= 8.0, "%s is parked near its tree (%.1f m)" % [w["id"], at.distance_to(own)])
		var hearth: Vector2 = Vector2(float(w["fire"]["x"]), float(w["fire"]["z"]))
		check(hearth.distance_to(tree) < own.distance_to(tree), "%s's fire is on the camp tree's side of its tree" % w["id"])

		for m in owned:
			if str(m.get("id", "")).begins_with("post_") and (w["owners"] as Array).has(str(m["npc"])) and not found.is_empty():
				check(index.covers(Vector3(float(m["x"]), float(found[0][2]) + 0.3, float(m["z"]))), "%s's post is under the %s tree's shelter" % [m["npc"], w["id"]])

	if not circle:
		print("camp tree: %s at %.2f, %.2f, %.1f m tall" % [camp_tree[0], camp_tree[1].x, camp_tree[1].z, float(camp_tree[2])])

	_trodden(placer, fire)


# The camp's trodden ground (camp.json "trodden", coordinator 22 Nov 2026): no plant or shrub over max_height_m within radius_m of the fire; trees
# beyond the fire's clear_m stay. Keyed on the camp, not the spawn (Dave 9 Nov 2026); the spawn (8 m off the fire) is checked only to show what a new player now sees.
# With the rule off, what stood there is printed (Lane A's spawn pictures: tall grass and reeds).
func _trodden(placer, fire: Vector2) -> void:
	var rule: Dictionary = NpcCamp.cfg().get("trodden", {})
	check(not rule.is_empty(), "camp.json has the trodden ground rule")
	var radius: float = float(rule.get("radius_m", 12.0))
	var tallest: float = float(rule.get("max_height_m", 0.5))
	var spawn: Vector2 = SpawnPoint.OVERRIDE
	var reach: float = radius + float(rule.get("soft_m", 2.0))
	var saved: Array = placer._trodden

	for rule_on in [false, true]:
		placer._trodden = saved if rule_on else []
		var inside: Dictionary = {}     # species name -> plants or shrubs over the height within radius of the fire
		var by_spawn: Dictionary = {}   # the same within 3 m of the spawn
		var trees: int = 0
		var near_trees: int = 0   # trees within camp.json fire clear_m: the placer stands none there (25 Dec 2026)
		var lo: Vector2i = placer.chunk_of(fire.x - reach, fire.y - reach)
		var hi: Vector2i = placer.chunk_of(fire.x + reach, fire.y + reach)

		for ci in range(lo.x, hi.x + 1):
			for cj in range(lo.y, hi.y + 1):
				var made: Dictionary = placer.chunk_items(Vector2i(ci, cj))

				for n in range(made["ids"].size()):
					var row: Dictionary = placer.species_of(made["ids"][n])
					var p: Vector3 = made["positions"][n]
					var at: Vector2 = Vector2(p.x, p.z)

					if row.is_empty() or at.distance_to(fire) > reach:
						continue

					if int(row["kind"]) == PlacerScript.KIND_TREE:
						trees += 1
						near_trees += 1 if at.distance_to(fire) <= float(NpcCamp.cfg().get("fire", {}).get("clear_m", 0.0)) else 0
						continue

					if float(made["heights"][n]) <= tallest:
						continue

					var name: String = str(row["name"])

					if at.distance_to(fire) <= radius:
						inside[name] = int(inside.get(name, 0)) + 1

					if at.distance_to(spawn) <= 3.0:
						by_spawn[name] = int(by_spawn.get(name, 0)) + 1

		print("trodden %s: over %.1f m within %.0f m of the fire %s; within 3 m of the spawn %s; trees within %.0f m %d" % ["on" if rule_on else "off", tallest, radius, str(inside), str(by_spawn), reach, trees])

		if rule_on:
			check(inside.is_empty(), "no plant or shrub over %.1f m within %.0f m of the camp fire (%s)" % [tallest, radius, str(inside)])
			check(by_spawn.is_empty(), "so none within 3 m of the spawn either (%s)" % str(by_spawn))
			check(near_trees == 0, "no tree stands within the fire's clear_m in the camp ring (%d; trees within %.0f m %d)" % [near_trees, reach, trees])

	placer._trodden = saved


# Hob takes his post and Edda her chair at the camp, turned to the fire; the town's middle is the old markers' middle.
func _npcs(fire: Vector2, own: Dictionary) -> void:
	var npcs = NpcsScript.new()
	NpcsScript.test_hold_off = false   # the shipped hold: Hob trades and Edda keeps watch, busy round the camp (camp life, 6 Dec 2026)
	npcs.hour_now = func(): return 10.0
	npcs.ground_height = func(_x, _z): return 10.0
	npcs.rain_now = func(): return 1.0   # rain does not send them off: they are under the camp tree
	npcs.player_positions = func(): return [Vector3(fire.x, 10.0, fire.y)]
	npcs.setup("")
	npcs.tick(0.2)

	for id in ["hob", "edda"]:
		var npc: Dictionary = npcs.npcs[id]
		var spot: Vector2 = Vector2(float(own[id]["x"]), float(own[id]["z"]))
		check(Vector2(npc["pos"].x, npc["pos"].z).distance_to(spot) < 0.01, "%s stands at the camp (%s)" % [id, str(npc["pos"])])
		var facing: Vector2 = Vector2(cos(float(npc["heading"])), sin(float(npc["heading"])))
		check(facing.dot((fire - spot).normalized()) > 0.99, "%s faces the fire" % id)

	check(int(npcs.npcs["hob"]["state"]) == npcs.STAND and int(npcs.npcs["edda"]["state"]) == npcs.SIT, "Hob stands, Edda sits")

	# The caravan's trainers each stand at their own post by their wagon at noon (markers.json post_<id>).
	for w in NpcCamp.caravan_wagons():
		for id in w["owners"]:
			if str(id) == "edda":
				continue

			var post: Vector2 = Vector2.INF

			for m in (JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/markers.json")) as Dictionary)["markers"]:
				if str(m["id"]) == "post_" + str(id):
					post = Vector2(float(m["x"]), float(m["z"]))

			check(npcs.npcs.has(id) and Vector2(npcs.npcs[id]["pos"].x, npcs.npcs[id]["pos"].z).distance_to(post) < 0.01, "%s stands at their post by %s" % [id, w["id"]])
			var body: String = str(NpcViewScript.look_of(str(id)).get("body", ""))
			check(BodyModels.has(body) and not BodyModels.pickable(body) and not BodyModels.ids().has(body) and BodyModels.has(BodyModels.stand_in(body)) and BodyModels.own_clothes(body), "%s wears their own body (%s), kept out of the creator, with a stand-in until it is imported" % [id, body])

		# Its model and its draught animals: the game's own animal models.
		var draught: Dictionary = NpcCamp.cfg()["caravan"].get("draught", {}).get(str(w.get("draft", "")), {})
		var species: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/animals/models.json")) as Dictionary)["species"]
		check(str(w.get("model", "")).begins_with("res://assets/props/caravan/") and species.has(str(draught.get("kind", ""))) and int(w.get("draft_n", 0)) >= 1, "%s has its model and %d %s of the game's own animals" % [w["id"], int(w.get("draft_n", 0)), str(draught.get("kind", "?"))])

	# Camp life (R-NPC-CAMP-LIFE): with busy picks quickly made, Hob works round his post and sits by the fire now and then.
	check((npcs.cfg["test_hold"] as Dictionary).values().all(func(pkg): return float(npcs.cfg["packages"][str(pkg)].get("roam_m", 0.0)) > 0.0), "the hold keeps Hob and Edda busy, not still")
	var life: Dictionary = npcs.cfg["camp_life"]
	life["busy_s"] = [3.0, 3.0]
	life["post_share"] = 0.0
	npcs.npcs["hob"].erase("task")   # its first pick (the post) is made again with these spans
	var seen: Dictionary = {}
	var hob_post: Vector2 = Vector2(float(own["hob"]["x"]), float(own["hob"]["z"]))
	var kept: bool = true

	for i in 1500:
		npcs.tick(0.1)
		seen[int(npcs.npcs["hob"]["state"])] = true
		kept = kept and Vector2(npcs.npcs["hob"]["pos"].x, npcs.npcs["hob"]["pos"].z).distance_to(hob_post) <= float(npcs.cfg["packages"]["trade"]["roam_m"]) + fire.distance_to(hob_post) + float(life["seat_m"]) + 0.5

	check(seen.has(npcs.WORK) and seen.has(npcs.SIT) and seen.has(npcs.WALK), "Hob walks, works and sits by the fire (%s)" % str(seen.keys()))
	check(kept, "and stays round his camp")
	life["seat_share"] = 1.0
	var seat: Dictionary = npcs._pick_task(npcs.npcs["tobin"], "post_tobin", 3.0, false)
	var tobin_fire: Vector2 = NpcCamp.wagon_of("tobin")["fire"]
	check(str(seat["kind"]) == "seat" and Vector2(seat["pos"].x, seat["pos"].z).distance_to(tobin_fire) < maxf(float(life["seat_m"]), float(NpcCamp.cfg()["fire"].get("ring_m", 0.0))) + 0.1, "Tobin sits by his household's fire")
	var seat_again: Dictionary = npcs._pick_task(npcs.npcs["tobin"], "post_tobin", 3.0, false)
	check(seat_again["pos"] == seat["pos"] and not NpcCamp.seat_of("tobin").is_empty() and NpcCamp.seat_of("tobin")["npc"] == "tobin", "his chair stays where it is: the same seat every time (R-NPC-CAMP-WAGONS)")
	var seat_spots: Array = NpcCamp.seats().map(func(st): return Vector2(float(st["x"]), float(st["z"])))
	var apart: bool = true

	for a in seat_spots.size():
		for b in range(a + 1, seat_spots.size()):
			apart = apart and (seat_spots[a] as Vector2).distance_to(seat_spots[b]) > 0.9

	for m in (JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/markers.json")) as Dictionary)["markers"]:
		if str(m["kind"]) in ["chair", "table", "post"]:
			for spot in seat_spots:
				apart = apart and (spot as Vector2).distance_to(Vector2(float(m["x"]), float(m["z"]))) > 0.9

	check(seat_spots.size() >= 8 and apart, "one fixed chair for each sitter, none on another, on a chair or table marker or on a post (%d)" % seat_spots.size())
	life["seat_share"] = 0.0
	var wagon: Dictionary = NpcCamp.wagon_of("tobin")
	var mimed: bool = false

	for i in 60:   # every pick of WORK is at its wagon or its oxen: no work mimed at empty ground
		var job: Dictionary = npcs._pick_task(npcs.npcs["tobin"], "post_tobin", 3.0, false)
		var near_thing: bool = Vector2(job["pos"].x, job["pos"].z).distance_to(NpcCamp.wagon_door(wagon)) < 0.6 or (wagon["draft"] as Array).any(func(f): return Vector2(job["pos"].x, job["pos"].z).distance_to(f) < 0.1)
		mimed = mimed or (str(job["kind"]) == "task" and not near_thing)

	check(not mimed and not wagon.is_empty() and (wagon["draft"] as Array).size() == 2, "Tobin works only at his wagon or by his two oxen")
	check((NpcViewScript.look_of("hob").get("busy", []) as Array).size() >= 2 and (NpcViewScript.look_of("ithren").get("busy", []) as Array).has("chop"), "each has their own work clips (Ithren chops)")

	# Another NPC never takes a camp spot.
	npcs._add_npc({"id": "stranger", "name": "S", "schedule": []}, Vector3(fire.x, 0.0, fire.y))
	check(not str(npcs._claim(npcs.npcs["stranger"], "post")).begins_with("camp_"), "a stranger never takes Hob's post")
	var mid: Vector2 = Vector2.ZERO
	var n: int = 0

	for m in (JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/markers.json")) as Dictionary)["markers"]:
		if not m.has("npc"):
			mid += Vector2(float(m["x"]), float(m["z"]))
			n += 1

	check(npcs.town_point().distance_to(mid / float(n)) < 0.01, "the town's middle leaves the camp spots out")
	NpcsScript.test_hold_off = false


# The server's camp fire and the ground kept clear round the tree.
func _server(tree: Vector2, fire: Vector2) -> void:
	var dir: String = "user://test_npc_camp"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var said: Array = []
	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, text): said.append(str(text))
	items.ground_height = func(_x, _z): return 10.0
	items.rain_now = func(): return 1.0
	items.respawn_point = Vector3(fire.x + 30.0, 10.0, fire.y)
	items.setup(ItemTableScript.load_default(), dir)
	items._goals_loaded = true
	items.peer_connected_hello(1, "camp-test-key01")
	items._camp_fire_tick()
	check(not items._items.has(int(items._camp_fire_ids.get(0, 0))) or int(items._camp_fire_ids.get(0, 0)) == 0, "no camp fire unless the server scene asks for it")
	items.camp_fire_on = true
	items._camp_fire_tick()
	var id: int = int(items._camp_fire_ids.get(0, 0))
	check(items._items.has(id), "the camp fire is laid")

	if not items._items.has(id):
		return

	var it: Dictionary = items._items[id]
	check(int(it["fire"]["state"]) == items.FIRE_STATE_BONFIRE and ItemsScript.fire_is_lit(int(it["fire"]["state"])), "it is a large fire, burning")
	check(items._fire_extra(it) == {"camp": 1}, "its row tells clients it is the camp fire, with no burn time")
	items._fires(600.0)
	check(int(it["fire"]["state"]) == items.FIRE_STATE_BONFIRE, "heavy rain and ten minutes leave it burning")
	check(items.lit_fire_near(Vector3(fire.x, 10.0, fire.y), 1.0), "it warms and keeps wolves off like any lit fire")

	# Every use is refused, beside it.
	items.report_position(1, Vector3(fire.x + 1.5, 10.0, fire.y))
	var inv = items.inventory_of(1)
	inv.add(items.table.number_of("stick"), 5)

	for act in [Net.ACT_USE_STRUCT, Net.ACT_PICKUP, Net.ACT_FUEL, Net.ACT_LIGHT, Net.ACT_COOK, Net.ACT_CHEST_OPEN]:
		said.clear()
		items.action(1, act, id, 0, 0, Vector3.ZERO)
		check(items._items.has(id) and int(items._items[id]["fire"]["state"]) == items.FIRE_STATE_BONFIRE, "action %d leaves the camp fire as it was" % act)
		check(said.any(func(t): return str(t).contains("Edda and Hob")), "action %d says whose fire it is (%s)" % [act, str(said)])

	check(inv.count_of(items.table.number_of("stick")) == 5, "no stick went into it")
	check(items.serving_station(1, "campfire") < 0, "nobody cooks at it")

	# Never saved; laid again when cleared.
	items._dirty = true
	items.save()
	items._finish_writer()
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir + "/world_items.json"))
	check(typeof(saved) == TYPE_DICTIONARY, "the world items were saved")
	var in_save: bool = false

	for row in ItemsScript.saved_world_rows(dir):
		in_save = in_save or Vector2(float(row[2]), float(row[4])).distance_to(fire) < 0.5

	check(not in_save, "the camp fire is not in the save")
	items._items.erase(id)
	items._camp_fire_tick()
	check(items._items.has(int(items._camp_fire_ids.get(0, 0))) and int(items._camp_fire_ids.get(0, 0)) != id, "a cleared camp fire is laid again")

	# Nothing is put down near the tree: the ghost's rule and the server's.
	var cfg: Dictionary = PlacementRules.load_config()
	check(PlacementRules.blocked(cfg, "campfire_kit", Vector3(fire.x + 1.0, 10.0, fire.y + 1.0), []) == "camp", "the ghost is red by the camp")
	check(PlacementRules.blocked(cfg, "campfire_kit", Vector3(tree.x + 20.0, 10.0, tree.y), []) == "", "and free 20 m off")
	check(NpcCamp.within_keep(Vector3(tree.x, 0.0, tree.y - float(NpcCamp.cfg()["keep_m"]) + 0.1)) and not NpcCamp.within_keep(Vector3(tree.x, 0.0, tree.y - float(NpcCamp.cfg()["keep_m"]) - 0.1)), "keep_m is the edge (south, away from the caravan households' own keeps)")
	var keep_w: float = float(NpcCamp.cfg()["caravan"].get("keep_m", 0.0))

	for w in NpcCamp.caravan_wagons():
		var at: Vector2 = Vector2(float(w["x"]), float(w["z"]))
		var out: Vector2 = at + (at - tree).normalized() * (keep_w + 0.1)   # just past the edge, on the side away from the tree
		check(NpcCamp.within_keep(Vector3(at.x, 0.0, at.y)) and not NpcCamp.within_keep(Vector3(out.x, 0.0, out.y)), "nothing is put down on the %s; its keep ends %.1f m out" % [w["id"], keep_w])
	inv.add(items.table.number_of("campfire_kit"), 1)
	var fires_before: int = items._items.size()
	said.clear()
	items.report_position(1, Vector3(tree.x + 3.0, 10.0, tree.y + 3.0))
	items.action(1, Net.ACT_PLACE, inv.numbers.find(items.table.number_of("campfire_kit")), 0, 0, Vector3(tree.x + 3.5, 10.0, tree.y + 3.5))
	check(items._items.size() == fires_before and said.any(func(t): return str(t).contains("Edda and Hob's camp")), "the server refuses a fire by the camp (%s)" % str(said))

	# The tree: a blow on it is refused before any work is done.
	items.tree_info = func(_c, _i): return {"name": "oak", "position": Vector3(tree.x, 10.0, tree.y), "height": 12.7, "trunk": 0.6, "ref_height": 20.0, "broadleaf": true, "id": 1}
	items.cut_tree = func(_c, _i): return true
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("stone_axe"), 0, 1, Vector3.ZERO)   # as a player holding it (HeldTool, protocol 115)
	check(HeldTool.slot_of(items, "axe") >= 0, "the axe is in hand")
	said.clear()
	items._last_hit.clear()
	items.report_position(1, Vector3(tree.x + 1.0, 10.0, tree.y))
	items.action(1, Net.ACT_HIT, 1, 0, 0, HeldTool.at_axe(items))
	check(items._chops.is_empty() and said.any(func(t): return str(t).contains("shelters Edda and Hob's camp")), "an axe on the camp tree does nothing (%s)" % str(said))
	var cuts: Array = []
	items.cut_tree = func(c, i) -> bool:
		cuts.append([c, i])
		return true
	check(items._fell(Vector2i.ZERO, 1, {"name": "oak", "position": Vector3(tree.x, 10.0, tree.y), "height": 12.7, "trunk": 0.6}, Vector2.RIGHT) == -1 and cuts.is_empty(), "undermining or a road never fells the camp tree (_fell)")


# A world saved before the camp (Dave 17 Nov 2026: "I just pulled dev and restarted my game but edda and hob are in the same place"): its NPC admin file
# (extra posts and chairs, Hob and Edda given homes at the old town) and its world items (a fire of its own) load, and Hob and Edda still go to the camp tree
# and the camp fire is laid beside the saved one. NPC spots are never saved: each start puts them where markers.json says.
func _old_world(fire: Vector2, own: Dictionary) -> void:
	var dir: String = "user://test_npc_camp_old"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var admin: FileAccess = FileAccess.open(dir + "/npc_admin.json", FileAccess.WRITE)
	admin.store_string(JSON.stringify({"version": 1, "markers": [{"id": "post_a1", "kind": "post", "x": 53273.0, "z": 68080.0, "slots": 1, "yaw": 0.0}, {"id": "chair_a1", "kind": "chair", "x": 53267.0, "z": 68073.0, "slots": 1, "yaw": 0.0}],
		"npc_homes": [{"id": "hob", "x": 53273.0, "z": 68080.0}, {"id": "edda", "x": 53267.0, "z": 68073.0}]}))
	admin.close()
	var npcs = NpcsScript.new()
	NpcsScript.test_hold_off = false
	npcs.hour_now = func(): return 10.0
	npcs.ground_height = func(_x, _z): return 10.0
	npcs.player_positions = func(): return [Vector3(fire.x, 10.0, fire.y)]
	npcs.setup(dir)
	npcs.tick(0.2)

	for id in ["hob", "edda"]:
		var spot: Vector2 = Vector2(float(own[id]["x"]), float(own[id]["z"]))
		check(Vector2(npcs.npcs[id]["pos"].x, npcs.npcs[id]["pos"].z).distance_to(spot) < 0.01, "an old world: %s is at the camp tree, not the old town (%s)" % [id, str(npcs.npcs[id]["pos"])])

	# The world items of an old save: a server with no camp saves a fire of its own; a new server loads it and lays the camp fire too.
	var before = _items_in(dir)
	var old_fire: int = before.dev_place("campfire@53300,68100,0,lit,firewood")
	check(old_fire != 0, "the old world has a fire of its own")
	before._dirty = true
	before.save()
	before._finish_writer()
	var after = _items_in(dir)
	var kept: bool = false   # ids are given again at load: find it by its spot

	for id in after._items:
		var it: Dictionary = after._items[id]
		kept = kept or (it.has("fire") and not it["fire"].has("camp") and Vector2(it["pos"].x, it["pos"].z).distance_to(Vector2(53300.0, 68100.0)) < 0.1)

	check(kept, "the old world's own fire loads as it was")
	after.camp_fire_on = true
	after._camp_fire_tick()
	var camp: Dictionary = after._items.get(int(after._camp_fire_ids.get(0, 0)), {})
	check(camp.get("fire", {}).has("camp") and Vector2(camp["pos"].x, camp["pos"].z).distance_to(fire) < 0.01, "the camp fire is laid in the old world")


func _items_in(dir: String):
	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	return items
