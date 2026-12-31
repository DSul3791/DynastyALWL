extends SceneTree

# The placement ghost's rules (src/shared/placement_rules.gd) against the server's real placement (job 69 and 76):
# for every kit and a spread of spots, the ghost says "free" exactly when the server accepts the placement.
#   godot --headless --path . --script res://src/worldgen/tools/test_placement_rules.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Rules := preload("res://src/shared/placement_rules.gd")
const Net := preload("res://src/stream/terrain_net.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var cfg: Dictionary = Rules.load_config()
	check(Rules.footprint(cfg, "lean_to_kit") == Vector2(4.16, 5.44) and Rules.footprint(cfg, "campfire_kit") == Vector2.ZERO, "footprints come from structures.json (lean-to 4.16 x 5.44, fire none)")
	check(Rules.blocked(cfg, "chest_kit", Vector3(0, 10, 0), []) == "", "an empty world blocks nothing")
	var rows: Array = [{"pos": Vector3(0, 10, 0), "state": 1}]
	check(Rules.blocked(cfg, "chest_kit", Vector3(0.8, 10, 0), rows) == "close", "a chest too near a fire is blocked (the 1 m gap, R-BUILD-NO-STATION-GAP)")
	check(Rules.blocked(cfg, "bench_kit", Vector3(1.0, 10, 0), rows) == "", "furniture may stand beside a fire")
	check(Rules.blocked(cfg, "campfire_kit", Vector3(1.5, 10, 0), rows) == "close" and Rules.blocked(cfg, "campfire_kit", Vector3(2.5, 10, 0), rows) == "", "a fire needs 2 m from another fire")
	check(Rules.blocked(cfg, "campfire_kit", Vector3(0.8, 10, 0), [{"pos": Vector3(0, 10, 0), "state": 6}]) == "close", "a fire too near a structure is blocked (the 1 m gap)")
	# A fire on a foundation (Dave 10 Nov 2026): the foundation does not block it, a wall does, as on the server; the fire sits on its top.
	var fire_base_state: int = int(cfg["structures"]["foundation_section"]["state"])
	var fire_base_rows: Array = [{"pos": Vector3(0, 10, 0), "state": fire_base_state, "yaw": 0.0}]
	check(Rules.blocked(cfg, "campfire_kit", Vector3(0.5, 10.3, 0.5), fire_base_rows) == "", "a fire on a foundation is free")
	check(is_equal_approx(Rules.foundation_top(cfg, Vector3(0.5, 10.3, 0.5), fire_base_rows), 10.0 + float(cfg["structures"]["foundation_section"].get("top_m", 0.3))), "its top is the foundation's top")
	check(is_nan(Rules.foundation_top(cfg, Vector3(3.0, 10.0, 0.0), fire_base_rows)), "off the 4 m footprint there is no top")
	var wall_kind: String = ""

	for kind in cfg["structures"]:
		if str(cfg["structures"][kind].get("piece_kind", "")) == "wall" and not bool(cfg["structures"][kind].get("walkover", false)) and not bool(cfg["structures"][kind].get("gap_exempt", false)):
			wall_kind = kind
			break

	check(wall_kind != "" and Rules.blocked(cfg, "campfire_kit", Vector3(0.5, 10.3, 0.5), fire_base_rows + [{"pos": Vector3(0, 10.3, 1.2), "state": int(cfg["structures"][wall_kind]["state"])}]) == "close", "a wall 0.9 m away still blocks the fire, as the server says (%s)" % wall_kind)

	# A rough bed inside a lean-to is free (the server allows it); outside the box it is free too (the 1 m gap is inside the box, R-BUILD-NO-STATION-GAP).
	var lean_row: Array = [{"pos": Vector3(0, 10, 0), "state": 5, "yaw": 0.0}]
	check(Rules.blocked(cfg, "rough_bed_kit", Vector3(0.3, 10, 0.2), lean_row) == "", "the ghost of a rough bed inside a lean-to is free")
	check(Rules.blocked(cfg, "rough_bed_kit", Vector3(2.3, 10, 0.0), lean_row) == "", "and free 2.3 m to the side, beyond the lean-to's box (half 2.08): no 2.5 m gap since 9 Dec 2026")
	check(Rules.blocked(cfg, "chest_kit", Vector3(0.3, 10, 0.2), lean_row) == "overlap", "a chest through the lean-to's box is still refused")
	# Storage furniture goes right up to a wall and beside a workbench or another chest (Dave 5 Dec 2026, R-BUILD-FURNITURE-FLUSH): boxes, not the 2.5 m gap.
	var wall_state: int = int(cfg["structures"]["log_wall"]["state"])
	var against: Array = [{"pos": Vector3(0, 10, 0), "state": wall_state, "yaw": 0.0}]   # a 2 m x 0.25 m wall along x: its face 0.125 m out
	check(Rules.blocked(cfg, "chest_kit", Vector3(0.5, 10, 0.125 + 0.25), against, 0.0) == "", "a chest flush against a wall's face stands")
	check(Rules.blocked(cfg, "chest_kit", Vector3(0.5, 10, 0.3), against, 0.0) == "overlap", "a chest pushed into the wall is refused")
	var bench_row: Array = [{"pos": Vector3(0, 10, 0), "state": int(cfg["structures"]["workbench"]["state"]), "yaw": 0.0}]   # 1.5 x 1.0 m
	check(Rules.blocked(cfg, "chest_kit", Vector3(0.75 + 0.38, 10, 0), bench_row, 0.0) == "" and Rules.blocked(cfg, "chest_kit", Vector3(0.9, 10, 0), bench_row, 0.0) == "overlap", "a chest beside a workbench stands, not in it")
	var chest_row: Array = [{"pos": Vector3(0, 10, 0), "state": int(cfg["structures"]["chest"]["state"]), "yaw": 0.0}]   # 0.76 x 0.5 m
	check(Rules.blocked(cfg, "plank_chest_kit", Vector3(0.38 + 0.45, 10, 0), chest_row, 0.0) == "" and Rules.blocked(cfg, "wooden_cupboard_kit", Vector3(0, 10, 0.25 + 0.25), chest_row, 0.0) == "", "chests and cupboards stand side by side")
	check(Rules.blocked(cfg, "plank_chest_kit", Vector3(0.5, 10, 0), chest_row, 0.0) == "overlap", "but not one inside another")
	check(Rules.blocked(cfg, "chest_kit", Vector3(0, 12.0, 0), chest_row, 0.0) == "", "a chest on the floor above another stands (boxes, not distance)")
	check(Rules.blocked(cfg, "workbench_kit", Vector3(2.0, 10, 0), [{"pos": Vector3(0, 10, 0), "state": int(cfg["structures"]["stone_forge"]["state"]), "yaw": 0.0}], 0.0) == "" and Rules.blocked(cfg, "workbench_kit", Vector3(0.8, 10, 0), [{"pos": Vector3(0, 10, 0), "state": int(cfg["structures"]["stone_forge"]["state"]), "yaw": 0.0}], 0.0) == "close", "two workstations stand 2 m apart, not 0.8 m (gap 1 m, R-BUILD-NO-STATION-GAP)")
	var pushed: Vector3 = Rules.off_wall(cfg, "chest_kit", Vector3(0.5, 10.8, 0.125), Vector3(0, 0, 1))
	check(is_equal_approx(pushed.z, 0.125 + 0.25 + Rules.FLUSH_GAP_M) and Rules.blocked(cfg, "chest_kit", Vector3(pushed.x, 10, pushed.z), against, 0.0) == "", "a chest aimed at a wall's face is set out flush against it, not red inside it")
	check(Rules.off_wall(cfg, "chest_kit", Vector3(0.5, 10, 1.0), Vector3.UP) == Vector3(0.5, 10, 1.0) and Rules.off_wall(cfg, "workbench_kit", Vector3(0.5, 10.8, 0.125), Vector3(0, 0, 1)) == Vector3(0.5, 10.8, 0.125), "a floor aim, or a piece that is not snug, keeps its spot")
	for kind in ["chest", "plank_chest", "small_chest", "crude_chest", "fine_chest", "large_wooden_chest", "iron_chest", "wooden_cupboard", "wardrobe", "wooden_shelf", "storage_barrel", "wooden_crate"]:
		check(bool(cfg["structures"][kind].get("snug", false)), "%s is snug (goes against walls)" % kind)

	# Slope (design 10.1): the ghost is red until the ground is a reasonable shape.
	var flat: Callable = func(_x, _z): return 10.0
	var ramp: Callable = func(x, _z): return 10.0 + 0.5 * x   # rises 0.5 m per metre along x
	var hole: Callable = func(_x, _z): return NAN
	check(Rules.steep(cfg, "lean_to_kit", Vector3(0, 10, 0), 0.0, flat) == "", "flat ground takes a lean-to")
	check(Rules.steep(cfg, "lean_to_kit", Vector3(0, 10, 0), 0.0, ramp) == "steep", "a lean-to on a 50 percent slope is red (rise 2.7 m over 5.4 m)")
	check(Rules.steep(cfg, "campfire_kit", Vector3(0, 10, 0), 0.0, ramp) == "steep", "a campfire on the same slope is red (rise 0.8 m over 1.6 m, limit 0.6)")
	check(Rules.steep(cfg, "chest_kit", Vector3(0, 10, 0), 0.0, func(x, _z): return 10.0 + 0.2 * x) == "", "a gentle slope is fine")
	check(Rules.steep(cfg, "lean_to_kit", Vector3(0, 10, 0), PI * 0.5, func(_x, z): return 10.0 + 0.5 * z) == "steep", "turning the lean-to turns its footprint (the slope runs along z)")
	check(Rules.steep(cfg, "lean_to_kit", Vector3(0, 10, 0), 0.0, hole) == "", "unknown ground never blocks by itself")
	check(Rules.reason_text("steep") != "" and Rules.reason_text("open") == "" and Rules.reason_text("far") != "", "red states have a reason in words")
	# Ground under WET_GROUND_M (shore mud): the server refuses it, so the ghost is red there too (hands-on screens check, 23 Nov 2026). On a
	# foundation, floor or raft deck the ground under it does not count, on both sides alike (Log raft step 2, LOG_RAFT.md 5.7).
	var held_src: String = FileAccess.get_file_as_string("res://src/client/held_item.gd")
	var server_src: String = FileAccess.get_file_as_string("res://src/stream/server_items.gd")
	check(Rules.reason_text("wet") != "" and held_src.contains("not on_base and PlacementRules.wet_ground(_placement, kit, terrain)") and server_src.contains("if not on_base and PlacementRules.wet_ground(_structures_cfg, kit_id, ground):"), "low wet ground is red on the ghost by the server's own limit, and neither side asks it of a piece on a floor")
	# A fish trap is set in water on purpose: low wet ground never refuses it, only too little water does (Dave 2 Dec 2026, R-BUILD-FISH-TRAP-WATER).
	check(Rules.wet_ground(cfg, "lean_to_kit", 0.5) and not Rules.wet_ground(cfg, "lean_to_kit", 1.5) and not Rules.wet_ground(cfg, "fish_trap", -3.0), "shore mud refuses a lean-to, never a fish trap")
	check(Rules.water_short(cfg, "fish_trap", Vector3.ZERO, func(_x, _z): return 0.0) and not Rules.water_short(cfg, "fish_trap", Vector3.ZERO, func(_x, _z): return 0.3) and not Rules.water_short(cfg, "fish_trap", Vector3.ZERO, func(_x, _z): return 4.0), "a fish trap needs 0.3 m of water, deep or shallow")
	# A water piece's ghost asks the server (its own _water_refusal) and shows the words; percent -1 marks the answer as a water piece's.
	check(held_src.contains("blueprint_state = _water_piece_state(kit)") and held_src.contains("int(_wheel_answer[2]) != -1") and server_src.contains("send_wheel_share.call(peer, at, yaw_deg, -1, _water_refusal(def, judged[0], int(judged[1])))") and held_src.contains("if kit != _wheel_asked_kit:"), "a barrel or tank ghost is red with the server's refusal where placing would refuse it")

	var crowded: Array = []

	for n in range(8):
		crowded.append({"pos": Vector3(float(n) * 10.0, 10, 100), "state": 6})

	check(Rules.blocked(cfg, "chest_kit", Vector3(100.0, 10, 100), crowded) == "", "no count cap: a ninth chest in the chunk places (Dave 10 Dec 2026, R-BUILD-NO-COUNT-CAPS)")

	# Same answer as the server, kit by kit and spot by spot.
	var dir: String = "user://test_placement_rules"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "placekey00001")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	var kits: Array = ["campfire_kit", "chest_kit", "lean_to_kit", "chopping_block"]
	var agree: int = 0
	var total: int = 0
	var spots: Array = []

	for n in range(60):
		@warning_ignore("integer_division")
		spots.append(Vector3(float(n % 6) * 1.7 - 4.0, 10.0, float(n / 6) * 1.7 - 5.0))

	for n in range(spots.size()):
		if spots[n].distance_to(Vector3(0.0, 10.0, 0.0)) > ItemsScript.PLACE_REACH_M:
			continue

		var kit: String = kits[n % kits.size()]
		var kit_number: int = items.table.number_of(kit)
		items.action(1, Net.ACT_ADMIN_GIVE, kit_number, 0, 1, Vector3.ZERO)
		var rows_now: Array = []

		for id in items._items:
			var it: Dictionary = items._items[id]

			if it.has("fire"):
				rows_now.append({"pos": it["pos"], "state": int(it["fire"]["state"])})
			elif it.has("struct"):
				rows_now.append({"pos": it["pos"], "state": int(items._structures[str(it["struct"]["kind"])]["state"])})

		var says: String = Rules.blocked(cfg, kit, spots[n], rows_now)
		var before: int = items.world_item_count()
		items.place_item(1, kit_number, spots[n], 0)
		var placed: bool = items.world_item_count() > before
		total += 1
		agree += 1 if placed == (says == "") else 0

		if placed != (says == ""):
			print("DISAGREE ", kit, " at ", spots[n], " ghost says '", says, "' server placed ", placed)

	check(agree == total, "the ghost agrees with the server on %d of %d placements" % [agree, total])
	# Building pieces: they click to a 1 m grid and quarter turns and sit edge to edge, though other structures keep their gap.
	var on_grid: Array = Rules.snap(cfg, "wall_section_kit", Vector3(10.4, 10.0, 7.6), 133)
	check(on_grid[0] == Vector3(10.0, 10.0, 8.0) and int(on_grid[1]) == 90, "a wall snaps to the 1 m grid and a quarter turn (%s)" % str(on_grid))
	# A foundation: walls and floors near it click to its anchors and stand on its top; far from it they use the grid.
	var base_rows: Array = [{"pos": Vector3(50.0, 10.0, 50.0), "state": 25}]
	var on_base: Array = Rules.snap(cfg, "wall_section_kit", Vector3(48.9, 10.0, 47.6), 0, base_rows)
	check(bool(on_base[2]) and is_equal_approx(on_base[0].y, 10.3) and on_base[0].x == 49.0 and on_base[0].z == 48.0, "a wall near the foundation edge snaps to its anchor, on top (%s)" % str(on_base))
	var on_side: Array = Rules.snap(cfg, "wall_section_kit", Vector3(47.9, 10.0, 49.4), 0, base_rows)
	check(bool(on_side[2]) and int(on_side[1]) == 90, "a wall at the side anchor turns to run along that side (%s)" % str(on_side))
	check(bool(Rules.snap(cfg, "floor_section_kit", Vector3(50.9, 10.0, 49.2), 0, base_rows)[2]), "a floor snaps onto the foundation")
	var rack_rows: Array = base_rows + [{"pos": Vector3(50.0, 10.3, 50.0), "state": 573}]   # a 2 m pillar on the foundation's middle (Dave 19 Dec 2026: a barrel rack)
	var on_pillar: Array = Rules.snap(cfg, "floor_section_kit", Vector3(51.0, 12.2, 51.0), 0, rack_rows)
	check(bool(on_pillar[2]) and is_equal_approx(on_pillar[0].y, 12.3), "a ceiling cell lies on a 2 m pillar at its corner (%s)" % str(on_pillar))
	check(is_equal_approx(Rules.snap(cfg, "floor_section_kit", Vector3(51.0, 10.2, 51.0), 0, rack_rows)[0].y, 10.3), "aimed low, the same cell still lies on the foundation")
	var ground_pillar: Array = [{"pos": Vector3(70.0, 10.0, 70.0), "state": 573}]   # a 2 m pillar on bare ground is a foundation for a ceiling (Dave 19 Dec 2026: "pillars dont need foundations")
	var on_ground_pillar: Array = Rules.snap(cfg, "floor_section_kit", Vector3(69.2, 11.8, 69.1), 0, ground_pillar)
	check(bool(on_ground_pillar[2]) and on_ground_pillar[0] == Vector3(69.0, 12.0, 69.0), "a ceiling cell lies on a ground pillar's top with no foundation (%s)" % str(on_ground_pillar))
	var rack_built: Array = ground_pillar + [{"pos": Vector3(69.0, 12.0, 69.0), "state": 51}]
	check(Rules.snap(cfg, "floor_section_kit", Vector3(69.2, 11.8, 69.1), 0, rack_built)[0] != Vector3(69.0, 12.0, 69.0), "a cell already laid there is not offered again")
	check(not bool(Rules.snap(cfg, "wall_section_kit", Vector3(60.0, 10.0, 60.0), 0, base_rows)[2]), "far from the foundation a wall uses the plain grid")
	var beside_rows: Array = [{"pos": Vector3(50.0, 11.0, 50.0), "state": 25, "yaw": 0.0}]
	var next_to: Array = Rules.snap(cfg, "foundation_section_kit", Vector3(53.1, 10.0, 50.3), 0, beside_rows)
	check(bool(next_to[2]) and next_to[0] == Vector3(54.0, 11.0, 50.0), "a foundation near another goes edge to edge at its height (%s)" % str(next_to))
	var diagonal: Array = Rules.snap(cfg, "foundation_section_kit", Vector3(53.0, 10.0, 53.0), 0, beside_rows)
	check(bool(diagonal[2]) and diagonal[0] == Vector3(54.0, 11.0, 54.0), "or corner to corner (%s)" % str(diagonal))
	beside_rows.append({"pos": Vector3(54.0, 11.0, 50.0), "state": 25, "yaw": 0.0})
	var taken: Array = Rules.snap(cfg, "foundation_section_kit", Vector3(53.1, 10.0, 50.3), 0, beside_rows)
	check(taken[0] != Vector3(54.0, 11.0, 50.0), "a neighbour spot already taken is not offered again (%s)" % str(taken))
	check(not bool(Rules.snap(cfg, "foundation_section_kit", Vector3(70.0, 10.0, 70.0), 0, beside_rows)[2]), "a foundation far from any other is placed on the ground, the wheel may lift it")
	_first_foundation_checks(cfg, items)

	var onto: Array = Rules.snap(cfg, "foundation_section_kit", Vector3(50.0, 10.3, 50.0), 0, base_rows)
	check(bool(onto[2]) and onto[0].x == 50.0 and onto[0].z == 50.0 and onto[0].y > base_rows[0]["pos"].y + 1.9, "aiming at a foundation's middle stacks one on it (BUG-026)")
	var thatch_base: Array = [{"pos": Vector3(50.0, 10.0, 50.0), "state": int(cfg["structures"]["thatch_floor"]["state"])}]
	var on_thatch: Array = Rules.snap(cfg, "thatch_wall_kit", Vector3(48.9, 10.0, 47.6), 0, thatch_base)
	check(bool(on_thatch[2]) and is_equal_approx(on_thatch[0].y, 10.3), "a thatch wall snaps onto the thatch floor top, 0.3 m up like the stone foundation (%s)" % str(on_thatch))
	check(bool(Rules.snap(cfg, "thatch_doorway_kit", Vector3(48.9, 10.0, 47.6), 0, thatch_base)[2]), "a thatch doorway snaps onto it too")
	check(not bool(Rules.snap(cfg, "thatch_roof_kit", Vector3(50.0, 10.0, 50.0), 0, thatch_base)[2]), "a Crude roof panel does not stand on a foundation: it rests on a wall top (test_roof_panels.gd)")
	check(Rules.snap(cfg, "chest_kit", Vector3(10.4, 10.0, 7.6), 133)[0] == Vector3(10.4, 10.0, 7.6), "a chest keeps its own spot")

	# Joins: a wall continues a wall, turns the corner at its end, stands on a floor edge; floors meet edge to edge.
	var wall_rows: Array = [{"pos": Vector3(20.0, 10.0, 20.0), "state": 22, "yaw": 0.0}]
	var straight: Array = Rules.snap(cfg, "wall_section_kit", Vector3(22.3, 10.0, 20.2), 0, wall_rows)
	check(is_equal_approx(straight[0].x, 22.0) and is_equal_approx(straight[0].z, 20.0) and int(straight[1]) == 0, "a wall continues a wall end to end (%s)" % str(straight))
	var corner: Array = Rules.snap(cfg, "wall_section_kit", Vector3(21.2, 10.0, 21.6), 0, wall_rows)
	check(is_equal_approx(corner[0].x, 21.0) and is_equal_approx(corner[0].z, 21.0) and int(corner[1]) == 90, "a wall turns the corner at the end of a wall (%s)" % str(corner))
	var floor_rows: Array = [{"pos": Vector3(30.0, 10.0, 30.0), "state": 23, "yaw": 0.0}]
	var beside: Array = Rules.snap(cfg, "floor_section_kit", Vector3(32.4, 10.0, 30.3), 90, floor_rows)
	check(is_equal_approx(beside[0].x, 32.0) and is_equal_approx(beside[0].z, 30.0) and int(beside[1]) == 0, "a floor meets a floor edge to edge (%s)" % str(beside))
	var on_edge: Array = Rules.snap(cfg, "wall_section_kit", Vector3(31.2, 10.0, 30.1), 0, floor_rows)
	check(is_equal_approx(on_edge[0].x, 31.0) and int(on_edge[1]) == 90, "a wall stands on a floor edge (%s)" % str(on_edge))
	# A ceiling hangs beside a ceiling, at its height, while a foundation is within 3 cells (Dave 9 Dec 2026, R-BUILD-CEILING-REACH).
	var hall: Array = [{"pos": Vector3(50.0, 10.0, 50.0), "state": 25, "yaw": 0.0}, {"pos": Vector3(51.0, 12.7, 49.0), "state": 23, "yaw": 0.0}, {"pos": Vector3(57.0, 12.7, 49.0), "state": 23, "yaw": 0.0}]
	var hung: Array = Rules.snap(cfg, "floor_section_kit", Vector3(53.2, 12.0, 49.3), 0, hall)
	check(bool(hung[2]) and hung[0].is_equal_approx(Vector3(53.0, 12.7, 49.0)), "a ceiling snaps beside a ceiling near a foundation, at its height (%s)" % str(hung))
	var from_top: Array = Rules.snap(cfg, "floor_section_kit", Vector3(51.9, 12.82, 49.0), 0, hall)
	check(bool(from_top[2]) and from_top[0].is_equal_approx(Vector3(53.0, 12.7, 49.0)), "aimed at a ceiling's top near its edge, the cell beside wins over the foundation under it (QA #130, %s)" % str(from_top))
	# A ceiling snaps to a roof panel's high edge, on its far side, as to a wall top (QA #227, 30 Dec 2026), and over the slope too (R-BUILD-SNAP-ALL).
	var roofed: Array = [{"pos": Vector3(50.0, 10.0, 50.0), "state": 25, "yaw": 0.0}, {"pos": Vector3(49.0, 15.0, 51.0), "state": int(cfg["structures"]["thatch_roof"]["state"]), "yaw": 0.0}]
	var on_roof: Array = Rules.snap(cfg, "floor_section_kit", Vector3(49.1, 15.9, 48.9), 0, roofed)
	check(bool(on_roof[2]) and on_roof[0].is_equal_approx(Vector3(49.0, 16.0, 49.0)), "a ceiling snaps beside a roof panel's high edge, at its top (QA #227, %s)" % str(on_roof))
	var under_roof: Array = Rules.snap(cfg, "floor_section_kit", Vector3(49.1, 15.9, 51.1), 0, roofed)
	check(bool(under_roof[2]) and under_roof[0].is_equal_approx(Vector3(49.0, 16.0, 51.0)), "and over the slope, its foot on the panel's high edge (R-BUILD-SNAP-ALL, coordinator 30 Dec 2026; %s)" % str(under_roof))
	var porch: Array = [{"pos": Vector3(50.0, 10.0, 50.0), "state": 25, "yaw": 0.0}, {"pos": Vector3(49.0, 12.7, 49.0), "state": 23, "yaw": 0.0}, {"pos": Vector3(49.0, 11.82, 47.0), "state": int(cfg["structures"]["thatch_roof"]["state"]), "yaw": 180.0}]
	var on_porch: Array = Rules.snap(cfg, "floor_section_kit", Vector3(49.1, 12.82, 48.9), 0, porch)
	check(not (bool(on_porch[2]) and is_equal_approx(on_porch[0].y, 12.82) and is_equal_approx(on_porch[0].x, 49.0) and is_equal_approx(on_porch[0].z, 49.0)), "a panel hung from a ceiling's edge offers no second ceiling on that ceiling (%s)" % str(on_porch))
	var far_on: Array = Rules.snap(cfg, "floor_section_kit", Vector3(59.2, 12.0, 49.3), 0, hall)
	check(not (bool(far_on[2]) and far_on[0].is_equal_approx(Vector3(59.0, 12.7, 49.0))), "beside a ceiling that nothing holds within 3 cells, no cell (TODO B6 part B; %s)" % str(far_on))
	# Stairs on a foundation turn square with it and sit on its half-metre grid, inside its edge (QA #129).
	var stair: Array = Rules.snap(cfg, "stairs_wood_kit", Vector3(51.83, 10.3, 51.6), 97, [{"pos": Vector3(50.0, 10.0, 50.0), "state": 25, "yaw": 0.0}])
	check(bool(stair[2]) and int(stair[1]) == 90 and stair[0].is_equal_approx(Vector3(50.0, 10.3, 51.5)), "stairs on a foundation snap square and flush inside its edge (%s)" % str(stair))
	items.report_position(1, Vector3(200.0, 10.0, 200.0))
	var walls_before: int = items.world_item_count()

	for spot in [Vector3(198.0, 10.0, 202.0), Vector3(200.0, 10.0, 202.0), Vector3(202.0, 10.0, 202.0), Vector3(200.0, 10.0, 204.0)]:   # (200, 203) snapped onto the middle wall: a second wall in its place, refused since 23 Nov 2026
		items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("wall_section_kit"), 0, 1, Vector3.ZERO)
		items.place_item(1, items.table.number_of("wall_section_kit"), spot, 0)
	check(items.world_item_count() == walls_before + 4, "four wall sections stand edge to edge, and 2 m apart (%d placed)" % (items.world_item_count() - walls_before))
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("chest_kit"), 0, 1, Vector3.ZERO)
	items.place_item(1, items.table.number_of("chest_kit"), Vector3(200.0, 10.0, 202.0), 0)
	check(items.world_item_count() == walls_before + 4 and Rules.blocked(cfg, "chest_kit", Vector3(200.0, 10.0, 202.0), [{"pos": Vector3(200.0, 10.0, 202.0), "state": 22, "yaw": 0.0}]) == "overlap", "a chest through a wall is refused, and its ghost is red")
	items.place_item(1, items.table.number_of("chest_kit"), Vector3(200.0, 10.0, 203.0), 0)
	check(items.world_item_count() == walls_before + 5, "a chest between two walls 2 m apart, touching neither, stands (Dave 17 Nov 2026: stations go inside buildings)")
	# 23 Nov 2026 (screens robot): a scarecrow or trellis put down in a doorway, and a gate over a fence section, were all accepted.
	var doorway: Array = [{"pos": Vector3(400.0, 10.0, 400.0), "state": 44, "yaw": 0.0}]
	var fence: Array = [{"pos": Vector3(400.0, 10.0, 410.0), "state": 92, "yaw": 0.0}]
	check(Rules.blocked(cfg, "thatch_scarecrow_kit", Vector3(400.0, 10.0, 400.0), doorway, 0.0) == "overlap", "a scarecrow in a doorway is refused")
	check(Rules.blocked(cfg, "wooden_trellis_kit", Vector3(400.0, 10.0, 400.0), doorway, 0.0) == "overlap", "a trellis in a doorway is refused")
	check(Rules.blocked(cfg, "wooden_trellis_kit", Vector3(400.0, 10.0, 400.2), doorway, 0.0) == "", "a trellis against the doorway's wall stands")
	check(Rules.blocked(cfg, "thatch_scarecrow_kit", Vector3(400.0, 10.0, 400.6), doorway, 0.0) == "", "a scarecrow beside the doorway stands")
	check(Rules.blocked(cfg, "thatch_doorway_kit", Vector3(400.0, 10.0, 400.0), [{"pos": Vector3(400.0, 10.0, 400.0), "state": 164, "yaw": 0.0}], 0.0) == "overlap", "a doorway put up through a scarecrow is refused")
	check(Rules.blocked(cfg, "antler_mount_kit", Vector3(400.0, 10.0, 400.1), doorway, 0.0) == "", "an antler mount set into the wall's face stands")
	check(Rules.blocked(cfg, "thatch_gate_kit", Vector3(400.0, 10.0, 410.0), fence, 0.0) == "overlap", "a gate over a fence section is refused")
	check(Rules.blocked(cfg, "thatch_gate_kit", Vector3(401.0, 10.0, 410.0), fence, 0.0) == "overlap", "a gate half over a fence section is refused")
	check(Rules.blocked(cfg, "thatch_gate_kit", Vector3(400.0, 10.0, 410.0), fence, 180.0) == "overlap" and Rules.blocked(cfg, "thatch_gate_kit", Vector3(400.0, 10.0, 410.0), [{"pos": Vector3(400.0, 10.0, 410.0), "state": 92, "yaw": 360.0}], 0.0) == "overlap", "a gate turned round over a fence section is refused too")
	check(Rules.blocked(cfg, "thatch_scarecrow_kit", Vector3(400.0, 9.8, 400.0), doorway, 0.0) == "overlap", "a scarecrow in a doorway on a slope (its foot 0.2 m under the doorway's spot) is refused")
	check(Rules.blocked(cfg, "hide_rug_kit", Vector3(400.0, 10.0, 400.0), doorway, 0.0) == "", "a rug in a doorway lies there (a mat)")
	check(Rules.blocked(cfg, "thatch_wall_kit", Vector3(403.0, 10.0, 400.0), doorway, 0.0) == "" and Rules.blocked(cfg, "double_doorway_kit", Vector3(403.0, 10.0, 400.0), doorway, 0.0) == "", "a wall, or a 4 m double doorway, beside the doorway's end stands")
	check(Rules.blocked(cfg, "thatch_gate_kit", Vector3(402.0, 10.0, 410.0), fence, 0.0) == "", "a gate at the end of a fence section stands (a gate in the gap)")
	check(Rules.blocked(cfg, "thatch_fence_kit", Vector3(401.0, 10.0, 411.0), fence, 90.0) == "", "a fence turning the corner at a section's end stands")
	check(Rules.blocked(cfg, "thatch_doorway_kit", Vector3(400.0, 10.0, 400.0), [{"pos": Vector3(400.0, 10.0, 400.0), "state": 37, "yaw": 0.0}], 0.0) == "overlap", "a doorway over a wall is refused")
	check(Rules.blocked(cfg, "thatch_wall_kit", Vector3(401.0, 10.0, 401.0), doorway, 90.0) == "", "a wall meets the doorway's end at a corner")
	# A building piece may stand in water (R-BUILD-IN-WATER, Dave 15 Dec 2026); a fire, station or furniture may not, on the server too.
	var pond: Callable = func(x: float, _z: float) -> float: return 1.0 if x > 300.0 else 0.0
	check(not Rules.over_water(cfg, "floor_section_kit", Vector3(301.0, 10.0, 0.0), 0.0, pond) and not Rules.over_water(cfg, "foundation_section_kit", Vector3(305.0, 10.0, 0.0), 0.0, pond), "a floor or foundation in a pond stands")
	check(Rules.over_water(cfg, "chest_kit", Vector3(305.0, 10.0, 0.0), 0.0, pond) and not Rules.wet_ground(cfg, "foundation_section_kit", 0.5), "a chest in a pond is refused; a foundation on shore mud stands")
	var puddle := func(_x, _z): return 0.06
	check(Rules.over_water(cfg, "campfire_kit", Vector3(0.0, 10.0, 0.0), 0.0, puddle) and not Rules.over_water(cfg, "floor_section_kit", Vector3(0.0, 10.0, 0.0), 0.0, puddle), "a fire is blocked by 6 cm of water, a floor is not")
	check(Rules.over_water(cfg, "campfire_kit", Vector3(300.5, 10.0, 0.0), 0.0, pond) and Rules.reason_text("water") != "", "a campfire ring in water is blocked, with a reason in words")
	items.water_depth_at = func(pos: Vector3) -> float: return 1.0 if pos.x > 300.0 else 0.0
	items.report_position(1, Vector3(302.0, 10.0, 200.0))
	var wet_before: int = items.world_item_count()
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("floor_section_kit"), 0, 1, Vector3.ZERO)
	items.place_item(1, items.table.number_of("floor_section_kit"), Vector3(302.0, 10.0, 202.0), 0)
	check(items.world_item_count() == wet_before + 1, "the server places a floor section in water (R-BUILD-IN-WATER)")
	# Server: a foundation stands, then a wall near its edge sits on top of it at the anchor.
	items.peer_connected_hello(2, "foundkey0002")
	items.water_depth_at = func(_pos: Vector3) -> float: return 0.0
	items.report_position(2, Vector3(400.0, 10.0, 400.0))
	var base_before: int = items.world_item_count()
	items.action(2, Net.ACT_ADMIN_GIVE, items.table.number_of("foundation_section_kit"), 0, 1, Vector3.ZERO)
	items.place_item(2, items.table.number_of("foundation_section_kit"), Vector3(400.0, 10.0, 402.0), 0)
	check(items.world_item_count() == base_before + 1, "a foundation is placed")
	items.action(2, Net.ACT_ADMIN_GIVE, items.table.number_of("wall_section_kit"), 0, 1, Vector3.ZERO)
	items.place_item(2, items.table.number_of("wall_section_kit"), Vector3(399.2, 10.0, 399.7), 0)
	var wall_y: float = -1.0

	for id in items._items:
		if items._items[id].has("struct") and items._items[id]["struct"]["kind"] == "wall_section":
			wall_y = maxf(wall_y, items._items[id]["pos"].y)

	check(items.world_item_count() == base_before + 2 and is_equal_approx(wall_y, 10.3), "a wall beside it stands on the foundation top (y %.2f)" % wall_y)
	# The mouse wheel lifts a foundation off the ground in 0.1 m steps (b = steps, at = the lifted spot); more than 10 steps counts as 10.
	items.report_position(2, Vector3(300.0, 10.0, 300.0))
	items.action(2, Net.ACT_ADMIN_GIVE, items.table.number_of("foundation_section_kit"), 0, 1, Vector3.ZERO)
	items.place_item(2, items.table.number_of("foundation_section_kit"), Vector3(300.0, 10.3, 302.0), 3)
	var lifted_y: float = -1.0

	for id in items._items:
		if items._items[id].has("struct") and items._items[id]["struct"]["kind"] == "foundation_section" and items._items[id]["pos"].distance_to(Vector3(300.0, 10.3, 302.0)) < 1.0:
			lifted_y = items._items[id]["pos"].y

	check(is_equal_approx(lifted_y, 10.3), "a foundation lifted 3 steps stands 0.3 m above the ground (y %.2f)" % lifted_y)
	# A foundation beside another takes its height and its edge, and the wheel's lift is ignored (Dave 4 Nov 2026).
	items.action(2, Net.ACT_ADMIN_GIVE, items.table.number_of("foundation_section_kit"), 0, 1, Vector3.ZERO)
	items.place_item(2, items.table.number_of("foundation_section_kit"), Vector3(304.4, 10.3, 302.6), 7)
	var next_y: float = -1.0
	var next_x: float = -1.0

	for id in items._items:
		if items._items[id].has("struct") and items._items[id]["struct"]["kind"] == "foundation_section" and items._items[id]["pos"].distance_to(Vector3(304.0, 10.3, 302.0)) < 1.0:
			next_y = items._items[id]["pos"].y
			next_x = items._items[id]["pos"].x

	check(is_equal_approx(next_y, 10.3) and is_equal_approx(next_x, 304.0), "a second foundation sits edge to edge at the first one's height, whatever the wheel said (x %.2f y %.2f)" % [next_x, next_y])
	# Stacking (BUG-026): aiming at the middle of a foundation's top puts the next one a body (2 m) higher; the edge ring still goes beside it.
	var fdef: Dictionary = Rules.structure_of_kit(cfg, "foundation_section_kit")
	var column: Array = [{"pos": Vector3(10.0, 10.0, 10.0), "state": int(fdef["state"]), "yaw": 0.0}]
	var up: Array = Rules.foundation_stack(fdef, Vector3(10.4, 10.3, 9.8), column)
	check(not up.is_empty() and is_equal_approx(up[0].y, 12.0) and is_equal_approx(up[0].x, 10.0) and is_equal_approx(up[0].z, 10.0), "aiming at a foundation's middle stacks one 2 m higher on the same spot")
	column.append({"pos": Vector3(10.0, 12.0, 10.0), "state": int(fdef["state"]), "yaw": 0.0})
	var up2: Array = Rules.foundation_stack(fdef, Vector3(10.0, 12.3, 10.0), column)
	check(not up2.is_empty() and is_equal_approx(up2[0].y, 14.0), "a third layer goes on the second")
	check(Rules.foundation_stack(fdef, Vector3(13.5, 10.3, 10.0), column).is_empty(), "the edge ring does not stack (it goes beside)")
	column.append({"pos": Vector3(10.0, 14.0, 10.0), "state": int(fdef["state"]), "yaw": 0.0})
	column.append({"pos": Vector3(10.0, 16.0, 10.0), "state": int(fdef["state"]), "yaw": 0.0})
	check(Rules.foundation_stack(fdef, Vector3(10.0, 16.3, 10.0), column).is_empty(), "a column stops at %d layers" % Rules.STACK_MAX_LAYERS)
	# The wood chain stations: the Carpenter's bench (log workbench) and the sawmill place like other stations (the Woodworking table retired, Mission 001).
	var before_stations: Vector3 = items._peer_pos[2]
	items.report_position(2, Vector3(800.0, 10.0, 800.0))

	for station_kit in [["log_workbench_kit", "log_workbench", 802.0]]:
		items.action(2, Net.ACT_ADMIN_GIVE, items.table.number_of(str(station_kit[0])), 0, 1, Vector3.ZERO)
		items.place_item(2, items.table.number_of(str(station_kit[0])), Vector3(800.0, 10.0, float(station_kit[2])), 0)
		var station_found: bool = false

		for id in items._items:
			if items._items[id].has("struct") and items._items[id]["struct"]["kind"] == str(station_kit[1]):
				station_found = true

		check(station_found, "a %s is placed" % str(station_kit[1]))

	items.report_position(2, before_stations)
	# The sawmill brings its own foundation (R-BUILD-SAWMILL-BASE, Dave 15 Dec 2026): one blueprint on bare ground, its floor needs_base_lift_m over
	# the highest ground under it, and running water at its wheel.
	items.ground_height = func(_x, _z): return 10.0
	var flows: Array = [true]
	var watts: Array = [600.0]
	items.water_wheel = func(_a: Vector3, _b: Vector3) -> Dictionary: return {"w": watts[0], "why": ""} if flows[0] else {"w": 0.0, "why": "still"}
	items.report_position(2, Vector3(900.0, 10.0, 900.0))
	var saw_kit: int = items.table.number_of("saw_mill_kit")
	var saw_count = func() -> int:
		var n: int = 0

		for it in items._items.values():
			if it.has("struct") and it["struct"]["kind"] == "saw_mill":
				n += 1

		return n
	items.action(2, Net.ACT_ADMIN_GIVE, saw_kit, 0, 4, Vector3.ZERO)
	items.action(2, Net.ACT_ADMIN_GIVE, items.table.number_of("foundation_section_kit"), 0, 1, Vector3.ZERO)   # one: a spare kit filled the last pack slot and the stick below fell to the ground (Lane B b0f81e72)
	items.place_item(2, items.table.number_of("foundation_section_kit"), Vector3(900.0, 10.6, 902.0), 6)   # a plain foundation, for the wheel-share check below
	items.report_position(2, Vector3(900.0, 10.0, 910.0))
	flows[0] = false
	items.place_item(2, saw_kit, Vector3(900.0, 10.0, 910.0), 0)
	check(int(saw_count.call()) == 0, "a sawmill without running water at its wheel is refused")
	flows[0] = true
	watts[0] = 100.0
	items.place_item(2, saw_kit, Vector3(900.0, 10.0, 910.0), 0)
	check(int(saw_count.call()) == 0, "a wheel giving under 150 W stalls the saw: refused")
	watts[0] = 600.0
	items.place_item(2, saw_kit, Vector3(900.0, 10.0, 910.0), 0)
	check(int(saw_count.call()) == 1, "a sawmill on bare ground with a 600 W wheel is placed as one blueprint")
	var saw_y: float = NAN

	for it in items._items.values():
		if it.has("struct") and it["struct"]["kind"] == "saw_mill":
			saw_y = float((it["pos"] as Vector3).y)

	check(is_equal_approx(saw_y, 10.5), "its own foundation lifts its floor 0.5 m over the ground (%s)" % str(saw_y))
	var hill := func(x: float, _z: float) -> float: return 10.0 + (x - 900.0) * 0.2
	check(is_equal_approx(Rules.own_base_y(cfg, "saw_mill_kit", Vector3(900.0, 10.0, 910.0), 0.0, hill), 11.0), "on a slope it stands over the highest corner")
	check(Rules.building_piece(Rules.structure_of_kit(cfg, "saw_mill_kit")), "its base may stand in water like a foundation")
	# The wheel's power sets the saw's speed: 600 W of the full 1000 W makes a sawmill recipe take 1/0.6 as long; other stations are untouched.
	items.report_position(2, Vector3(900.0, 10.0, 910.0))
	check(absf(items._wheel_slow(2, {"station": "saw_mill", "station_level": 1}) - 1.0 / 0.6) < 0.01, "at 600 W a sawmill recipe takes 1/0.6 as long")
	check(is_equal_approx(items._wheel_slow(2, {"station": "workbench"}), 1.0) and is_equal_approx(items._wheel_slow(2, {}), 1.0), "other stations and hand crafts keep their time")
	# Looking at the placed sawmill shows its wheel's share: the server puts "wheel" on the piece's world row; other pieces carry none.
	var saw_id: int = -1
	var plain_id: int = -1

	for id in items._items:
		var piece: Dictionary = items._items[id]

		if not piece.has("struct") or piece["struct"].has("site"):
			continue

		if str(piece["struct"]["kind"]) == "saw_mill":
			saw_id = int(id)
		elif str(piece["struct"]["kind"]).contains("foundation"):
			plain_id = int(id)

	check(saw_id >= 0 and items.wheel_percent(items._items[saw_id]) == 60, "the placed sawmill's wheel gives 60 %% at 600 W")
	check(plain_id >= 0 and items.wheel_percent(items._items[plain_id]) == -1, "a foundation has no wheel share (-1)")
	# A mill whose water is not answered yet (a saved mill sent at the join before its tile's water is read: "dry", 0 W) is not kept at that.
	if saw_id >= 0:
		var kept_w: float = float(items._items[saw_id]["struct"]["wheel_w"])
		items._items[saw_id]["struct"].erase("wheel_w")
		flows[0] = false
		check(items.wheel_percent(items._items[saw_id]) == 15 and not items._items[saw_id]["struct"].has("wheel_w"), "a mill whose water does not answer shows the floor share and keeps nothing")
		flows[0] = true
		check(items.wheel_percent(items._items[saw_id]) == 60 and is_equal_approx(float(items._items[saw_id]["struct"].get("wheel_w", 0.0)), kept_w), "once the water answers it gives 60 %% and keeps its watts")

	# A craft worked at the sawmill sets its saw and log moving (the row's "saw", MillMotion, Dave 11 Dec 2026).
	if saw_id >= 0:
		check(items._smithy_burn(saw_id, 1.0) and items._busy_ms.has(saw_id), "a craft worked at the sawmill shows it sawing")

	var sent_rows: Array = []
	items.send_world_items = func(_p, added, _r): sent_rows.append_array(added)
	items._known[2] = {}
	items._sync_world_items()
	var saw_row_wheel: int = -2
	var other_rows_wheel: int = 0

	for row in sent_rows:
		if typeof(row[5]) != TYPE_DICTIONARY or not (row[5] as Dictionary).has("wheel"):
			continue

		if int(row[0]) == saw_id:
			saw_row_wheel = int(row[5]["wheel"]) if bool(row[5].get("saw", false)) else -3   # sawing: the row says so
		else:
			other_rows_wheel += 1

	check(saw_row_wheel == 60 and other_rows_wheel == 0, "only the sawmill's world row carries the wheel share (%d, %d others)" % [saw_row_wheel, other_rows_wheel])
	items.send_world_items = func(_p, _a, _r): pass
	# The ghost asks before placing (protocol 105): the same rule answers with the share, or why not.
	var shares: Array = []
	items.send_wheel_share = func(_p: int, _at: Vector3, _yaw: int, percent: int, why: String) -> void: shares.append([percent, why])
	items.action(2, Net.ACT_WHEEL_ASK, 90, saw_kit, 0, Vector3(900.0, 10.6, 920.0))
	check(shares.size() == 1 and int(shares[0][0]) == 60 and str(shares[0][1]) == "", "the ghost hears 60 %% at 600 W (%s)" % str(shares))
	watts[0] = 100.0
	items.action(2, Net.ACT_WHEEL_ASK, 90, saw_kit, 0, Vector3(900.0, 10.6, 920.0))
	check(shares.size() == 2 and int(shares[1][0]) == 0 and str(shares[1][1]) == "weak", "and too slow at 100 W")
	flows[0] = false
	items.action(2, Net.ACT_WHEEL_ASK, 90, saw_kit, 0, Vector3(900.0, 10.6, 920.0))
	check(shares.size() == 3 and str(shares[2][1]) == "still", "and why when the water does not run")
	items.action(2, Net.ACT_WHEEL_ASK, 90, items.table.number_of("foundation_section_kit"), 0, Vector3(900.0, 10.6, 920.0))
	check(shares.size() == 3, "a kit with no wheel gets no answer")
	check(Rules.reason_text("wheel_along") != "" and Rules.reason_text("wheel_weak") != "", "the ghost has words for every wheel refusal")
	flows[0] = true
	watts[0] = 600.0
	items.send_wheel_share = Callable()
	items.ground_height = Callable()
	items.water_wheel = Callable()
	items.report_position(2, before_stations)

	check(str(Rules.structure_of_kit(cfg, "wall_section_kit").get("variant_group", "x")) == "wall" and str(Rules.structure_of_kit(cfg, "doorway_section_kit").get("variant_group", "y")) == "wall" and str(Rules.structure_of_kit(cfg, "window_section_kit").get("variant_group", "z")) == "wall", "wall, doorway and window share a wheel group")
	# A doorway and a window wall snap onto the foundation like a wall; the foundation stays while they stand on it.
	check(bool(Rules.snap(cfg, "doorway_section_kit", Vector3(48.9, 10.0, 47.6), 0, base_rows)[2]) and bool(Rules.snap(cfg, "window_section_kit", Vector3(48.9, 10.0, 47.6), 0, base_rows)[2]), "doorway and window walls snap to the foundation anchors")
	var base_id: int = 0

	for id in items._items:
		if items._items[id].has("struct") and items._items[id]["struct"]["kind"] == "foundation_section" and items._items[id]["pos"].distance_to(Vector3(400.0, 10.0, 402.0)) < 2.0:
			base_id = id

	var found_before: int = items.world_item_count()
	items.action(2, Net.ACT_PICKUP, base_id, 0, 0, Vector3.ZERO)
	check(items.world_item_count() == found_before, "a foundation with a wall on it cannot be taken down")
	# A campfire's store: wood goes in and feeds the fire, an axe is refused.
	items.report_position(2, Vector3(450.0, 10.0, 450.0))
	items.action(2, Net.ACT_ADMIN_GIVE, items.table.number_of("campfire_kit"), 0, 1, Vector3.ZERO)
	items.place_item(2, items.table.number_of("campfire_kit"), Vector3(450.0, 10.0, 452.0), 0)
	var fire_id: int = 0

	for id in items._items:
		if items._items[id].has("fire") and items._items[id]["pos"].distance_to(Vector3(450.0, 10.0, 452.0)) < 1.0:
			fire_id = id

	check(fire_id != 0, "a campfire is placed for the store test")
	items.action(2, Net.ACT_ADMIN_GIVE, items.table.number_of("stick"), 0, 3, Vector3.ZERO)
	items.action(2, Net.ACT_ADMIN_GIVE, items.table.number_of("stone_axe"), 0, 1, Vector3.ZERO)
	items.action(2, Net.ACT_CHEST_OPEN, fire_id, 0, 0, Vector3.ZERO)
	var stick_n: int = items.table.number_of("stick")
	items.action(2, Net.ACT_CHEST_PUT, items.inventory_of(2).numbers.find(items.table.number_of("stone_axe")), fire_id, 1, Vector3.ZERO)
	items.action(2, Net.ACT_CHEST_PUT, items.inventory_of(2).numbers.find(items.table.number_of("stick")), fire_id, 3, Vector3.ZERO)
	var box = items._chests.get(int(items._items[fire_id]["fire"].get("uid", 0)))
	var sticks_in: int = box.count_of(stick_n) if box != null else -1
	check(box != null and sticks_in >= 3 and box.count_of(items.table.number_of("stone_axe")) == 0, "a fire's store takes wood and refuses an axe")
	# The store is the fuel (Dave 2 Nov 2026): closing it recounts the wood and sets the burn time; nothing is fed in behind the player's back.
	items._items[fire_id]["fire"]["burn_left"] = 0.0
	items._items[fire_id]["fire"]["wood"] = {"log": 0.0, "firewood": 0.0, "weak": 0.0}
	items.action(2, Net.ACT_CHEST_CLOSE, 0, 0, 0, Vector3.ZERO)
	check(float(items._items[fire_id]["fire"]["burn_left"]) > 0.0, "closing the store recounts the wood into burn time")
	var left_before: float = float(items._items[fire_id]["fire"]["burn_left"])
	items._fires(0.1)
	check(box.count_of(stick_n) == sticks_in and float(items._items[fire_id]["fire"]["burn_left"]) <= left_before, "the store is not emptied into the fire by itself")
	# Rest points: a lean-to you built and a fire you slept by are places to come back to, the nearest one wins; none left means the old rule.
	items.report_position(2, Vector3(500.0, 10.0, 500.0))
	items.action(2, Net.ACT_ADMIN_GIVE, items.table.number_of("lean_to_kit"), 0, 1, Vector3.ZERO)
	items.place_item(2, items.table.number_of("lean_to_kit"), Vector3(500.0, 10.0, 503.0), 0)
	var rest_key: String = str(items._peer_key[2])
	check(items._characters[rest_key].get("rests", []).size() == 1, "building a lean-to records a rest point")
	var near_lean: Vector3 = items.rest_point_for(2, Vector3(500.0, 10.0, 520.0))
	check(near_lean.distance_to(Vector3(500.0, 10.0, 503.0)) < 5.0, "a dropped player comes back beside the lean-to (%s)" % str(near_lean))
	items._record_rest(rest_key, items._items[fire_id]["pos"], "fire")
	var fire_back: Vector3 = items.rest_point_for(2, Vector3(450.0, 10.0, 470.0))
	check(fire_back.distance_to(items._items[fire_id]["pos"]) < 3.0, "from beside the campfire the campfire is the nearest rest point (%s)" % str(fire_back))
	items.report_position(2, Vector3(450.0, 10.0, 450.0))
	# A doorway frame has no door of its own (BUGLIST-002): E on it does nothing, and taking it down gives the doorway kit back. The doors are test_doors.gd.
	items.report_position(2, Vector3(600.0, 10.0, 600.0))
	items.action(2, Net.ACT_ADMIN_GIVE, items.table.number_of("doorway_section_kit"), 0, 1, Vector3.ZERO)
	items.place_item(2, items.table.number_of("doorway_section_kit"), Vector3(600.0, 10.0, 602.0), 0)
	var door_id: int = 0

	for id in items._items:
		if items._items[id].has("struct") and items._items[id]["struct"]["kind"] == "doorway_section" and items._items[id]["pos"].distance_to(Vector3(600.0, 10.0, 602.0)) < 1.0:
			door_id = id

	check(door_id != 0, "a doorway frame is placed")
	items.action(2, Net.ACT_USE_STRUCT, door_id, 0, 0, Vector3.ZERO)
	check(items._items[door_id]["struct"]["kind"] == "doorway_section" and items._struct_state(items._items[door_id]) == 26, "E on an empty doorway frame does nothing")
	# A rock pile: placed from the item, E gives back all 90 stones (0.5 kg each, Dave 19 Nov 2026).
	items.action(2, Net.ACT_ADMIN_GIVE, items.table.number_of("rock_pile"), 0, 1, Vector3.ZERO)
	items.place_item(2, items.table.number_of("rock_pile"), Vector3(600.0, 10.0, 606.0), 0)
	var pile_id: int = 0

	for id in items._items:
		if items._items[id].has("struct") and items._items[id]["struct"]["kind"] == "rock_pile":
			pile_id = id

	check(pile_id != 0, "a rock pile is placed")
	items.report_position(2, Vector3(600.0, 10.0, 604.5))
	var stone_n: int = items.table.number_of("stone")
	var on_ground = func() -> int:
		var pile_total: int = 0

		for it in items._items.values():
			if int(it["number"]) == stone_n and not it.has("struct") and it["pos"].distance_to(Vector3(600.0, 10.0, 606.0)) < 10.0:
				pile_total += int(it["count"])

		return pile_total
	var stones_before: int = items.inventory_of(2).count_of(stone_n) + int(on_ground.call())
	items.action(2, Net.ACT_USE_STRUCT, pile_id, 0, 0, Vector3.ZERO)
	var stones_after: int = items.inventory_of(2).count_of(stone_n) + int(on_ground.call())
	check(not items._items.has(pile_id) and stones_after == stones_before + 90, "E on a rock pile gives all 90 stones back, to the pack or the ground (%d to %d)" % [stones_before, stones_after])
	items.report_position(2, Vector3(450.0, 10.0, 450.0))
	# Bracing supports are spheres of influence (Dave 2026-10-22): a prop holds everything within 5 m, the radius shrinks with its condition, spheres overlap.
	items.report_position(2, Vector3(700.0, 10.0, 700.0))
	var told: Array = []
	items.support_changed = func(at: Vector3) -> void: told.append(at)
	items.game_seconds = func() -> float: return 1000.0
	items.action(2, Net.ACT_ADMIN_GIVE, items.table.number_of("timber_prop_kit"), 0, 2, Vector3.ZERO)
	items.place_item(2, items.table.number_of("timber_prop_kit"), Vector3(700.0, 10.0, 702.0), 0)
	check(told.size() == 1 and items.support_strength_at(Vector3(700.0, 10.0, 702.0)) == 1.0, "a new prop holds its own spot and tells the tunnel watch")
	check(items.support_strength_at(Vector3(704.9, 10.0, 702.0)) == 1.0 and items.support_strength_at(Vector3(705.1, 10.0, 702.0)) == 0.0, "it holds everything inside its 5 m sphere and nothing outside")
	check(items.support_strength_at(Vector3(700.0, 10.0, 707.5)) == 0.0, "a spot 5.5 m away is not held by one prop")
	items.place_item(2, items.table.number_of("timber_prop_kit"), Vector3(700.0, 10.0, 705.0), 0)
	check(items.support_strength_at(Vector3(700.0, 10.0, 707.5)) == 1.0, "a second prop beside it extends the held area (overlapping spheres)")
	var half_s: float = 1000.0 + 30.0 * 86400.0
	check(items.support_strength_at(Vector3(702.0, 10.0, 702.0), half_s) == 1.0 and items.support_strength_at(Vector3(704.0, 10.0, 702.0), half_s) == 0.0, "at about half health the sphere is about half as wide")
	items._rebuild_supports(true)
	check(items._support_ids.size() >= 2 and items.support_strength_at(Vector3(700.0, 10.0, 707.5)) == 1.0 and items.support_strength_at(Vector3(704.9, 10.0, 702.0)) == 1.0, "filed by square (finding 10): a full scan, as at load, finds the props again, across a square's edge too")
	items.report_position(2, Vector3(450.0, 10.0, 450.0))
	# A dead branch on the forest floor gives one stick, only within reach.
	for kit_left in ["saw_mill_kit", "foundation_section_kit", "timber_prop_kit"]:   # the 120 kg sawmill kits left from above fill the carry limit: the stick would fall to the ground
		var kit_n: int = items.table.number_of(kit_left)
		items.inventory_of(2).remove(kit_n, items.inventory_of(2).count_of(kit_n))

	var sticks_had: int = items.inventory_of(2).count_of(items.table.number_of("stick"))
	items.action(2, Net.ACT_LITTER, 0, 0, 0, Vector3(451.0, 10.0, 450.0))
	check(items.inventory_of(2).count_of(items.table.number_of("stick")) == sticks_had + 1, "picking a branch from the forest floor gives a stick (carrying %.1f kg)" % items.carried_kg_of(2))
	OS.delay_msec(100)
	items.action(2, Net.ACT_LITTER, 0, 0, 0, Vector3(490.0, 10.0, 450.0))
	check(items.inventory_of(2).count_of(items.table.number_of("stick")) == sticks_had + 1, "a branch far away gives nothing")
	_pillar_checks(cfg)
	_pillar_hang_checks(cfg)
	_stair_cell_checks(cfg)
	_stair_top_checks(cfg)
	_stair_top_more_checks(cfg)
	_snap_off_checks(cfg)
	_fence_checks(cfg)
	_barn_checks(cfg)
	_beam_checks(cfg)
	_triangle_checks(cfg)
	_tri_roof_checks(cfg)
	_railing_checks(cfg)
	_wall_top_checks(cfg)
	_hung_wall_checks(cfg)
	_snap_all_checks(cfg)
	_snap_all_2_checks(cfg)
	_snap_all_3_checks(cfg)
	print("placement rules: %d failures" % failures)
	quit(1 if failures > 0 else 0)


# Railings and the double doorway (the buildables plan, batch B1b, Morgan 10 Nov 2026): a railing stands on a foundation's edge anchors or the middle
# of a ceiling cell's edge, on its top, the ceiling winning where one lies on the foundation; a 4 m wall piece spans two wall anchors of one run.
# No railing or double doorway rows exist yet (Jamie's B1b batch), so test rows stand in.
func _railing_checks(cfg: Dictionary) -> void:
	var with: Dictionary = cfg.duplicate(true)
	with["structures"]["test_railing"] = {"kit": "test_railing_kit", "item": "test_railing", "state": 9905, "piece": true, "piece_kind": "railing", "footprint_x": 2.0, "footprint_z": 0.1}
	with["structures"]["test_double_door"] = {"kit": "test_double_door_kit", "item": "test_double_door", "state": 9906, "piece": true, "piece_kind": "wall", "footprint_x": 4.0, "footprint_z": 0.25}
	var found: int = int(cfg["structures"]["foundation_section"]["state"])
	var ceiling: int = int(cfg["structures"]["floor_section"]["state"])
	var top: float = float(cfg["structures"]["foundation_section"].get("top_m", 0.3))
	var base: Array = [{"pos": Vector3(100.0, 10.0, 100.0), "state": found, "yaw": 0.0}]
	var edge: Array = Rules.snap(with, "test_railing_kit", Vector3(99.1, 10.3, 98.2), 0, base)
	check(bool(edge[2]) and edge[0].is_equal_approx(Vector3(99.0, 10.0 + top, 98.0)) and int(edge[1]) == 0, "a railing stands on a foundation's edge (%s)" % str(edge))
	var ceiling_rows: Array = [{"pos": Vector3(200.0, 12.6, 200.0), "state": ceiling, "yaw": 0.0}]
	var ceiling_top: float = 12.6 + Rules.CEILING_TOP_M
	var front: Array = Rules.snap(with, "test_railing_kit", Vector3(200.1, 12.7, 199.1), 0, ceiling_rows)
	check(bool(front[2]) and front[0].is_equal_approx(Vector3(200.0, ceiling_top, 199.0)) and int(front[1]) == 0, "a railing stands on a ceiling's edge, on its top (%s)" % str(front))
	var side: Array = Rules.snap(with, "test_railing_kit", Vector3(201.0, 12.7, 200.2), 0, ceiling_rows)
	check(bool(side[2]) and side[0].is_equal_approx(Vector3(201.0, ceiling_top, 200.0)) and int(side[1]) == 90, "and turns along the side edge (%s)" % str(side))
	var both: Array = base + [{"pos": Vector3(99.0, 10.0 + top, 99.0), "state": ceiling, "yaw": 0.0}]
	var upper: Array = Rules.snap(with, "test_railing_kit", Vector3(99.0, 10.0 + top + Rules.CEILING_TOP_M, 98.1), 0, both)
	check(bool(upper[2]) and is_equal_approx(upper[0].y, 10.0 + top + Rules.CEILING_TOP_M), "on a ceiling laid on a foundation the railing stands on the ceiling (%s)" % str(upper))
	var wall_edge: Array = Rules.snap(cfg, "wall_section_kit", Vector3(200.1, 12.7, 199.1), 0, ceiling_rows)
	check(bool(wall_edge[2]) and wall_edge[0].is_equal_approx(Vector3(200.0, ceiling_top, 199.0)) and int(wall_edge[1]) == 0, "a wall stands on a lone ceiling's edge too (R-BUILD-SNAP-ALL; %s)" % str(wall_edge))
	check(Rules.span_anchors(cfg["structures"]["foundation_section"]["anchors"]["wall"], 4.0).size() == 4, "a 4 m piece has one spot on each side of a foundation")
	var door: Array = Rules.snap(with, "test_double_door_kit", Vector3(100.3, 10.3, 97.9), 0, base)
	check(bool(door[2]) and door[0].is_equal_approx(Vector3(100.0, 10.0 + top, 98.0)) and int(door[1]) == 0, "a double doorway spans the two wall cells of a side (%s)" % str(door))
	var door_side: Array = Rules.snap(with, "test_double_door_kit", Vector3(97.9, 10.3, 100.4), 0, base)
	check(bool(door_side[2]) and door_side[0].is_equal_approx(Vector3(98.0, 10.0 + top, 100.0)) and int(door_side[1]) == 90, "and the cells of a turned side (%s)" % str(door_side))
	var narrow: Array = Rules.snap(cfg, "wall_section_kit", Vector3(100.3, 10.3, 97.9), 0, base)
	check(bool(narrow[2]) and narrow[0].is_equal_approx(Vector3(101.0, 10.0 + top, 98.0)), "a 2 m wall at the same spot keeps its own cell (%s)" % str(narrow))


# Fences (the buildables plan, batch B2, Morgan 10 Nov 2026): 2 m sections that turn in 45 degree steps, leave a standing section's end straight on
# or turned 45 or 90 degrees (sharing its post), never double a section, follow the ground within 1 m of rise; walls never join them. No fence
# rows exist yet (Jamie's B2 batch), so a test row stands in.
func _fence_checks(cfg: Dictionary) -> void:
	var with: Dictionary = cfg.duplicate(true)
	with["structures"]["test_fence"] = {"kit": "test_fence_kit", "item": "test_fence", "state": 9902, "piece": true, "piece_kind": "fence", "footprint_x": 2.0, "footprint_z": 0.2, "max_rise_m": 1.0, "cap_per_chunk": 200}
	var alone: Array = Rules.snap(with, "test_fence_kit", Vector3(300.2, 10.0, 290.0), 30)
	check(int(alone[1]) == 45 and not bool(alone[2]), "a lone fence turns to the nearest 45 degrees (%s)" % str(alone))
	check(int(Rules.snap(with, "test_fence_kit", Vector3(300.2, 10.0, 290.0), 20)[1]) == 0, "20 degrees rounds to 0")
	var rows: Array = [{"pos": Vector3(300.0, 10.0, 300.0), "state": 9902, "yaw": 0.0}]
	var ends: Array = Rules.fence_ends(Vector3(300.0, 10.0, 300.0), 0.0, 2.0)
	check((ends[0] as Vector3).is_equal_approx(Vector3(299.0, 10.0, 300.0)) and (ends[1] as Vector3).is_equal_approx(Vector3(301.0, 10.0, 300.0)), "a 2 m section has a post 1 m each side of its middle (%s)" % str(ends))
	var straight: Array = Rules.snap(with, "test_fence_kit", Vector3(303.0, 10.0, 300.1), 0, rows)
	check(straight[0].is_equal_approx(Vector3(302.0, 10.0, 300.0)) and int(straight[1]) == 0, "the next section goes straight on from the end post (%s)" % str(straight))
	var bent: Array = Rules.snap(with, "test_fence_kit", Vector3(301.7, 10.0, 299.2), 0, rows)
	check(bent[0].is_equal_approx(Vector3(301.0 + cos(PI / 4.0), 10.0, 300.0 - sin(PI / 4.0))) and int(bent[1]) == 45, "or turned 45 degrees about the same post (%s)" % str(bent))
	var corner: Array = Rules.snap(with, "test_fence_kit", Vector3(301.1, 10.0, 301.2), 0, rows)
	check(corner[0].is_equal_approx(Vector3(301.0, 10.0, 301.0)) and int(corner[1]) == 270, "or turned 90 degrees to make a corner (%s)" % str(corner))
	var back: Array = Rules.snap(with, "test_fence_kit", Vector3(297.1, 10.0, 300.0), 0, rows)
	check(back[0].is_equal_approx(Vector3(298.0, 10.0, 300.0)), "the other end takes a section too (%s)" % str(back))
	var doubled: Array = rows + [{"pos": Vector3(302.0, 10.0, 300.0), "state": 9902, "yaw": 0.0}]
	check(not Rules.snap(with, "test_fence_kit", Vector3(302.2, 10.0, 300.0), 0, doubled)[0].is_equal_approx(Vector3(302.0, 10.0, 300.0)), "a section already standing is not offered again")
	var wall: Array = Rules.snap(with, "wall_section_kit", Vector3(302.6, 10.0, 300.2), 0, rows)
	check(wall[0] == Vector3(303.0, 10.0, 300.0) and not bool(wall[2]), "a wall does not join a fence; it keeps the grid (%s)" % str(wall))
	check(Rules.steep(with, "test_fence_kit", Vector3(300.0, 10.0, 300.0), 0.0, func(x, _z): return 10.0 + 0.45 * x) == "", "a section follows a slope rising 0.9 m along it")
	check(Rules.steep(with, "test_fence_kit", Vector3(300.0, 10.0, 300.0), 0.0, func(x, _z): return 10.0 + 0.6 * x) == "steep", "and is red on one rising 1.2 m")


# Pillar anchors (the buildables plan, batch B1c, Morgan 10 Nov 2026): the middle and four corners of a foundation (4 x 4 m) or a ceiling cell (2 x 2 m), on its
# top; where a ceiling lies on a foundation, the ceiling's point wins when the cursor is on the ceiling; a pillar already standing takes its point.
# No pillar rows exist yet (Jamie's B1c batch), so a test row stands in.
func _pillar_checks(cfg: Dictionary) -> void:
	var with: Dictionary = cfg.duplicate(true)
	with["structures"]["test_pillar"] = {"kit": "test_pillar_kit", "item": "test_pillar", "state": 9901, "piece": true, "piece_kind": "pillar", "footprint_x": 0.4, "footprint_z": 0.4}
	var found: int = int(cfg["structures"]["foundation_section"]["state"])
	var ceiling: int = int(cfg["structures"]["floor_section"]["state"])
	var top: float = float(cfg["structures"]["foundation_section"].get("top_m", 0.3))
	var base: Array = [{"pos": Vector3(100.0, 10.0, 100.0), "state": found, "yaw": 0.0}]
	check(Rules.pillar_anchors(cfg["structures"]["foundation_section"]).size() == 5 and Rules.pillar_anchors(cfg["structures"]["wall_section"]).is_empty(), "a foundation has 5 pillar points, a wall none")
	var mid: Array = Rules.snap(with, "test_pillar_kit", Vector3(100.4, 10.3, 99.7), 0, base)
	check(bool(mid[2]) and mid[0].is_equal_approx(Vector3(100.0, 10.0 + top, 100.0)), "a pillar near a foundation's middle stands on its middle, on top (%s)" % str(mid))
	var corner: Array = Rules.snap(with, "test_pillar_kit", Vector3(101.6, 10.3, 98.3), 0, base)
	check(bool(corner[2]) and corner[0].is_equal_approx(Vector3(102.0, 10.0 + top, 98.0)), "near a corner it stands on the corner (%s)" % str(corner))

	for kind in cfg["structures"]:
		if bool(cfg["structures"][kind].get("foundation", false)):
			var tier_row: Array = [{"pos": Vector3(100.0, 10.0, 100.0), "state": int(cfg["structures"][kind]["state"]), "yaw": 0.0}]
			check(bool(Rules.snap(with, "test_pillar_kit", Vector3(98.3, 10.3, 101.8), 0, tier_row)[2]), "every foundation takes a pillar at its corners (%s)" % kind)

	var ceiling_rows: Array = [{"pos": Vector3(200.0, 12.6, 200.0), "state": ceiling, "yaw": 90.0}]
	var on_ceiling: Array = Rules.snap(with, "test_pillar_kit", Vector3(200.8, 12.7, 200.9), 0, ceiling_rows)
	check(bool(on_ceiling[2]) and on_ceiling[0].is_equal_approx(Vector3(201.0, 12.6 + Rules.CEILING_TOP_M, 201.0)), "a pillar on a ceiling stands on its corner, on its top (%s)" % str(on_ceiling))
	var both: Array = base + [{"pos": Vector3(101.0, 10.0 + top, 101.0), "state": ceiling, "yaw": 0.0}]
	var on_top: Array = Rules.snap(with, "test_pillar_kit", Vector3(100.1, 10.0 + top + Rules.CEILING_TOP_M, 100.1), 0, both)
	check(bool(on_top[2]) and is_equal_approx(on_top[0].y, 10.0 + top + Rules.CEILING_TOP_M), "on a ceiling laid on a foundation the pillar stands on the ceiling (%s)" % str(on_top))
	var taken: Array = Rules.snap(with, "test_pillar_kit", Vector3(100.3, 10.3, 100.2), 0, base + [{"pos": Vector3(100.0, 10.0 + top, 100.0), "state": 9901, "yaw": 0.0}])
	var held_rows: Array = base + [{"pos": Vector3(100.0, 10.0 + top, 100.0), "state": 9901, "yaw": 0.0}]
	var ceiling_held: Array = ceiling_rows + [{"pos": Vector3(200.0, 12.6 + Rules.CEILING_TOP_M, 200.0), "state": 9901, "yaw": 0.0}]
	var next_free: Array = Rules.snap(with, "test_pillar_kit", Vector3(200.3, 12.7, 200.3), 0, ceiling_held)
	check(bool(next_free[2]) and next_free[0].is_equal_approx(Vector3(201.0, 12.6 + Rules.CEILING_TOP_M, 201.0)), "a point that holds a pillar is passed over for the next free one in reach (%s)" % str(next_free))
	check(bool(taken[2]) and Rules.blocked(with, "test_pillar_kit", taken[0], held_rows) == "close", "with no free point near, the ghost sits on the held one and is red (%s)" % str(taken))
	check(Rules.blocked(with, "test_pillar_kit", next_free[0], ceiling_held) == "", "a free point is not blocked by the pillar beside it")
	var wall: Array = Rules.snap(cfg, "wall_section_kit", Vector3(100.0, 10.0 + top + Rules.CEILING_TOP_M, 97.8), 0, both)
	check(bool(wall[2]) and wall[0].is_equal_approx(Vector3(99.0, 10.0 + top, 98.0)) or bool(wall[2]) and wall[0].is_equal_approx(Vector3(101.0, 10.0 + top, 98.0)), "a wall still snaps to the foundation's edge anchor, never to a ceiling (%s)" % str(wall))


# Pillars hang (newWallPlan.md D12, Dave 13 Dec 2026: "if you place one on the ground and there is a snap point above it it should find the snap point and snap
# under it"): a Pillar 2 m or 1 m aimed on the ground under a ceiling cell snaps up under its corner, one aimed under a wall's end hangs from it unless
# something already fills the underside, a pillar stacks up on another pillar's top and down under its foot, and a pillar with more than half its length
# in the ground is refused (the same pillar_buried the server asks).
func _pillar_hang_checks(cfg: Dictionary) -> void:
	var ceiling: int = int(cfg["structures"]["floor_section"]["state"])
	var wall: int = int(cfg["structures"]["wall_section"]["state"])
	var pillar_2m: int = int(cfg["structures"]["wooden_pillar_2m"]["state"])
	var roof: Array = [{"pos": Vector3(200.0, 14.3, 200.0), "state": ceiling, "yaw": 0.0}]
	var under: Array = Rules.snap(cfg, "wooden_pillar_2m", Vector3(200.8, 10.1, 200.9), 0, roof)
	check(bool(under[2]) and (under[0] as Vector3).is_equal_approx(Vector3(201.0, 12.3, 201.0)), "a Pillar 2 m aimed on the ground under a ceiling snaps up under its corner (%s)" % str(under))
	var short: Array = Rules.snap(cfg, "wooden_pillar_1m", Vector3(200.8, 10.1, 200.9), 0, roof)
	check(bool(short[2]) and (short[0] as Vector3).is_equal_approx(Vector3(201.0, 13.3, 201.0)), "a Pillar 1 m aimed the same way hangs 1 m under it (%s)" % str(short))
	var far: Array = Rules.snap(cfg, "wooden_pillar_2m", Vector3(204.5, 10.1, 204.5), 0, roof)
	check(not bool(far[2]), "a ground aim across the ground from the ceiling's corner finds no point (%s)" % str(far))
	var hung_wall: Array = [{"pos": Vector3(300.0, 12.3, 300.0), "state": wall, "yaw": 0.0}]
	var by_wall: Array = Rules.snap(cfg, "wooden_pillar_1m", Vector3(301.1, 11.0, 300.1), 0, hung_wall)
	check(bool(by_wall[2]) and (by_wall[0] as Vector3).is_equal_approx(Vector3(301.0, 11.3, 300.0)), "a Pillar 1 m hangs from the end of a wall's underside (%s)" % str(by_wall))
	var lower: Array = [{"pos": Vector3(400.0, 10.3, 400.0), "state": wall, "yaw": 0.0}, {"pos": Vector3(400.0, 14.3, 400.0), "state": wall, "yaw": 0.0}]
	var def_1m: Dictionary = Rules.structure_of_kit(cfg, "wooden_pillar_1m")
	check(Rules.pillar_hangs(cfg, def_1m, Vector3(401.1, 13.5, 400.1), lower).is_empty(), "no pillar hangs under a wall that stands on another wall: the underside is filled")
	var stack: Array = [{"pos": Vector3(500.0, 10.3, 500.0), "state": pillar_2m, "yaw": 0.0}]
	var up: Array = Rules.snap(cfg, "wooden_pillar_1m", Vector3(500.1, 12.4, 500.1), 0, stack)
	check(bool(up[2]) and (up[0] as Vector3).is_equal_approx(Vector3(500.0, 12.3, 500.0)), "a pillar stacks up on another pillar's top (%s)" % str(up))
	var low_aim: Array = Rules.snap(cfg, "wooden_pillar_1m", Vector3(500.1, 10.9, 500.1), 0, stack)
	check(not bool(low_aim[2]), "a cursor in the lower half of a standing pillar does not stack one on its top (%s)" % str(low_aim))
	var top_aim: Array = Rules.snap(cfg, "wooden_pillar_2m", Vector3(200.1, 14.3 + Rules.CEILING_TOP_M, 200.1), 0, roof)
	check(bool(top_aim[2]) and (top_aim[0] as Vector3).is_equal_approx(Vector3(200.0, 14.3 + Rules.CEILING_TOP_M, 200.0)) and Rules.pillar_hangs(cfg, Rules.structure_of_kit(cfg, "wooden_pillar_2m"), Vector3(200.1, 14.3 + Rules.CEILING_TOP_M, 200.1), roof).is_empty(), "a cursor on a ceiling's top stands the pillar on it and hangs none under it (%s)" % str(top_aim))

	for under_y in [14.3, 14.25]:   # the underside itself, and a cursor a little under it as it is seen from below
		var from_below: Array = Rules.snap(cfg, "wooden_pillar_2m", Vector3(200.1, under_y, 200.1), 0, roof)
		check(bool(from_below[2]) and (from_below[0] as Vector3).is_equal_approx(Vector3(200.0, 12.3, 200.0)), "a cursor at %.2f m, the ceiling's underside, hangs the pillar under it (%s)" % [under_y, str(from_below)])

	# Review of 0fde6c1f: a hung pillar re-snapped where it hangs (a take-down or lift check snaps it at its own foot) keeps its hang, even over a foundation
	# point whose top is as far under its foot as its holder is over it.
	var over_slab: Array = [{"pos": Vector3(700.0, 10.0, 700.0), "state": int(cfg["structures"]["foundation_section"]["state"]), "yaw": 0.0}, {"pos": Vector3(701.0, 14.3, 701.0), "state": ceiling, "yaw": 0.0}]
	var again: Array = Rules.snap(cfg, "wooden_pillar_2m", Vector3(700.0, 12.3, 700.0), 0, over_slab)
	check(bool(again[2]) and (again[0] as Vector3).is_equal_approx(Vector3(700.0, 12.3, 700.0)), "a hung pillar snapped at its own foot over a foundation point stays where it hangs (%s)" % str(again))
	var down_rows: Array = [{"pos": Vector3(600.0, 14.3, 600.0), "state": pillar_2m, "yaw": 0.0}]
	var down: Array = Rules.snap(cfg, "wooden_pillar_2m", Vector3(600.1, 10.1, 600.1), 0, down_rows)
	check(bool(down[2]) and (down[0] as Vector3).is_equal_approx(Vector3(600.0, 12.3, 600.0)), "a pillar hangs down under another pillar's foot, a stack down to the ground (%s)" % str(down))
	check(Rules.blocked(cfg, "wooden_pillar_2m", down[0], down_rows) == "", "and its ghost is free there")
	check(not Rules.pillar_buried(cfg, "wooden_pillar_2m", Vector3(0.0, 9.1, 0.0), 10.0) and Rules.pillar_buried(cfg, "wooden_pillar_2m", Vector3(0.0, 8.5, 0.0), 10.0), "a Pillar 2 m may stand 0.9 m in the ground, not 1.5 m")
	check(not Rules.pillar_buried(cfg, "wooden_pillar_1m", Vector3(0.0, 9.6, 0.0), 10.0) and Rules.pillar_buried(cfg, "wooden_pillar_1m", Vector3(0.0, 9.3, 0.0), 10.0), "a Pillar 1 m may stand 0.4 m in the ground, not 0.7 m (half its length)")
	check(not Rules.pillar_buried(cfg, "wall_section_kit", Vector3(0.0, 5.0, 0.0), 10.0) and Rules.reason_text("pillar_buried") != "", "only a pillar can be buried, and the ghost says why in words")


# Stairs 4 m long (newWallPlan.md section 10 item 5): on a 4 x 4 m foundation the flight lies along the cell, on a 2 m ceiling cell its middle goes on the
# cell edge nearer the cursor along its run, so it covers two whole cells and its foot is on the next one; across the run it keeps the half-metre grid.
func _stair_cell_checks(cfg: Dictionary) -> void:
	var slab: Array = [{"pos": Vector3(50.0, 10.0, 50.0), "state": int(cfg["structures"]["foundation_section"]["state"]), "yaw": 0.0}]
	var on_slab: Array = Rules.snap(cfg, "stairs_wood_kit", Vector3(51.2, 10.3, 51.6), 0, slab)
	check(bool(on_slab[2]) and int(on_slab[1]) == 0 and (on_slab[0] as Vector3).is_equal_approx(Vector3(51.0, 10.3, 50.0)), "a 4 m flight on a 4 m foundation lies along it, on its middle line (%s)" % str(on_slab))
	var cell: Array = [{"pos": Vector3(200.0, 14.3, 200.0), "state": int(cfg["structures"]["floor_section"]["state"]), "yaw": 0.0}]
	var south: Array = Rules.snap(cfg, "stairs_wood_kit", Vector3(200.2, 14.42, 200.7), 0, cell)
	check(bool(south[2]) and int(south[1]) == 0 and (south[0] as Vector3).is_equal_approx(Vector3(200.0, 14.42, 201.0)), "on a 2 m ceiling cell the 4 m flight's middle goes on the cell edge the cursor is nearer (%s)" % str(south))
	var north: Array = Rules.snap(cfg, "stairs_wood_kit", Vector3(200.2, 14.42, 199.3), 0, cell)
	check(bool(north[2]) and (north[0] as Vector3).is_equal_approx(Vector3(200.0, 14.42, 199.0)), "and on the other edge when the cursor is nearer that one (%s)" % str(north))
	var along_x: Array = Rules.snap(cfg, "stairs_wood_kit", Vector3(200.7, 14.42, 200.2), 90, cell)
	check(bool(along_x[2]) and int(along_x[1]) == 90 and (along_x[0] as Vector3).is_equal_approx(Vector3(201.0, 14.42, 200.0)), "turned a quarter, the run is along x and the edge is on x (%s)" % str(along_x))


# The top of a flight snaps to the landing one storey up (Dave 16 Dec 2026, R-BUILD-STAIR-TOP): the edge of a ceiling, or the face of the wall under it.
func _stair_top_checks(cfg: Dictionary) -> void:
	var slab: int = int(cfg["structures"]["foundation_section"]["state"])
	var ceiling: int = int(cfg["structures"]["floor_section"]["state"])
	var wall: int = int(cfg["structures"]["wall_section"]["state"])
	var room: Array = [{"pos": Vector3(300.0, 10.0, 300.0), "state": slab, "yaw": 0.0}, {"pos": Vector3(300.0, 14.3, 297.0), "state": ceiling, "yaw": 0.0}]
	var up: Array = Rules.snap(cfg, "stairs_wood_kit", Vector3(300.2, 10.3, 300.6), 0, room)
	var crane: Array = Rules.snap(cfg, "fireplace_cooking_crane", Vector3(300.2, 14.5, 297.2), 0, room)
	check(absf((crane[0] as Vector3).y - 14.42) < 0.01 and bool(crane[2]), "a fireplace cooking crane stands on an upper floor (town hall plan): %s" % str(crane))
	check(bool(up[2]) and int(up[1]) == 0 and (up[0] as Vector3).is_equal_approx(Vector3(300.0, 10.3, 300.0)), "a flight on a foundation puts its top end on the ceiling edge above (%s)" % str(up))
	var again: Array = Rules.snap(cfg, "stairs_wood_kit", up[0], int(up[1]), room)
	check((again[0] as Vector3).is_equal_approx(up[0]) and int(again[1]) == int(up[1]), "snapped again where it stands, it stays (the server snaps the ghost's spot again) (%s)" % str(again))
	var loose: Array = Rules.snap(cfg, "stairs_wood_kit", Vector3(300.2, 10.3, 300.6), 0, room, 0, true)
	check(bool(loose[2]) and (loose[0] as Vector3).is_equal_approx(Vector3(300.2, 10.3, 300.6)), "snap off: the flight stays where it is aimed, on the foundation (%s)" % str(loose))

	var deck: Array = [{"pos": Vector3(400.0, 14.3, 397.0), "state": ceiling, "yaw": 0.0}]
	var ground: Array = Rules.snap(cfg, "stairs_wood_kit", Vector3(400.3, 10.0, 400.4), 4, deck)
	check(not bool(ground[2]) and int(ground[1]) == 0 and (ground[0] as Vector3).is_equal_approx(Vector3(400.5, 10.0, 400.0)), "from the ground the top end meets the ceiling edge; the foot is on the ground, so the server checks the ground (%s)" % str(ground))
	var ground_again: Array = Rules.snap(cfg, "stairs_wood_kit", ground[0], int(ground[1]), deck)
	check((ground_again[0] as Vector3).is_equal_approx(ground[0]) and int(ground_again[1]) == 0, "and it stays when snapped again (%s)" % str(ground_again))
	check(Rules.snap(cfg, "stairs_wood_kit", Vector3(400.3, 11.5, 400.4), 0, deck)[0].is_equal_approx(Vector3(400.3, 11.5, 400.4)), "more than 0.6 m off the landing's height, the flight does not snap to it")
	var side: Array = Rules.snap(cfg, "stairs_wood_kit", Vector3(403.3, 10.0, 397.2), 90, deck)
	check(int(side[1]) == 90 and (side[0] as Vector3).is_equal_approx(Vector3(403.0, 10.0, 397.0)), "turned a quarter, it climbs to the ceiling's side edge (%s)" % str(side))
	# Rustic - Steps (Dave 19 Dec 2026, town hall: "the stairs arent even"): the top is flush with the landing whatever the ground under the foot.
	var porch: Array = [{"pos": Vector3(800.0, 10.3, 800.0), "state": int(cfg["structures"]["log_foundation"]["state"]), "yaw": 0.0}]
	var steps: Array = Rules.snap(cfg, "log_steps", Vector3(800.9, 10.1, 802.6), 0, porch)
	check(bool(steps[2]) and int(steps[1]) == 0 and (steps[0] as Vector3).is_equal_approx(Vector3(801.0, 10.0, 802.6)), "steps from the ground: the top end on the lifted foundation's edge, flush with its top (%s)" % str(steps))
	var low: Array = Rules.snap(cfg, "log_steps", Vector3(800.9, 9.7, 802.6), 0, porch)
	check((low[0] as Vector3).is_equal_approx(steps[0]), "on lower ground the steps stand at the same height (%s)" % str(low))
	check((Rules.snap(cfg, "log_steps", steps[0], int(steps[1]), porch)[0] as Vector3).is_equal_approx(steps[0]), "and the server's snap of that spot keeps it")

	var walled: Array = [{"pos": Vector3(500.0, 14.3, 497.0), "state": ceiling, "yaw": 0.0}, {"pos": Vector3(500.0, 10.3, 498.0), "state": wall, "yaw": 0.0}]
	var outside: Array = Rules.snap(cfg, "stairs_wood_kit", Vector3(500.1, 10.3, 500.5), 0, walled)
	check((outside[0] as Vector3).is_equal_approx(Vector3(500.0, 10.3, 500.125)), "a ceiling edge over a wall: the top end meets the wall's face (%s)" % str(outside))
	check(Rules.blocked(cfg, "stairs_wood_kit", outside[0], walled, float(outside[1])) == "", "and the flight is free there, clear of the wall and the ceiling")
	var bare_wall: Array = [{"pos": Vector3(600.0, 10.3, 598.0), "state": wall, "yaw": 0.0}]
	check(Rules.snap(cfg, "stairs_wood_kit", Vector3(601.5, 10.3, 598.2), 90, bare_wall)[0].is_equal_approx(Vector3(601.5, 10.3, 598.2)), "a flight turned along a wall does not snap to it")


# Dave 18 Dec 2026 (R-BUILD-STAIR-TOP): the top goes to the ceiling edge nearest it, aimed from below too; an inner edge between two ceiling cells is
# no landing; walls never block a flight run up along them.
func _stair_top_more_checks(cfg: Dictionary) -> void:
	var slab: int = int(cfg["structures"]["foundation_section"]["state"])
	var ceiling: int = int(cfg["structures"]["floor_section"]["state"])
	var wall: int = int(cfg["structures"]["wall_section"]["state"])
	var room: Array = [{"pos": Vector3(700.0, 10.0, 700.0), "state": slab, "yaw": 0.0}, {"pos": Vector3(701.0, 14.3, 697.0), "state": ceiling, "yaw": 0.0}]
	var hung: Array = Rules.snap(cfg, "stairs_wood_kit", Vector3(701.2, 14.3, 697.7), 0, room)
	check(bool(hung[2]) and int(hung[1]) == 0 and (hung[0] as Vector3).is_equal_approx(Vector3(701.0, 10.3, 700.0)), "aimed from below at a ceiling's underside near its edge, the flight comes up to that edge from the floor (%s)" % str(hung))
	var hung_again: Array = Rules.snap(cfg, "stairs_wood_kit", hung[0], int(hung[1]), room)
	check((hung_again[0] as Vector3).is_equal_approx(hung[0]) and int(hung_again[1]) == int(hung[1]), "and the server's snap of that spot keeps it (%s)" % str(hung_again))
	var on_top: Array = Rules.snap(cfg, "stairs_wood_kit", Vector3(701.2, 14.42, 697.7), 0, room)
	check(is_equal_approx((on_top[0] as Vector3).y, 14.42), "aimed at the ceiling's top, the flight stands on the ceiling (%s)" % str(on_top))
	var far: Array = Rules.snap(cfg, "stairs_wood_kit", Vector3(701.0, 10.3, 702.4), 0, room)
	check((far[0] as Vector3).is_equal_approx(Vector3(701.0, 10.3, 700.0)), "the top end 2.4 m past the edge still snaps to it (%s)" % str(far))

	var two: Array = [{"pos": Vector3(700.0, 10.0, 700.0), "state": slab, "yaw": 0.0}, {"pos": Vector3(701.0, 14.3, 697.0), "state": ceiling, "yaw": 0.0}, {"pos": Vector3(701.0, 14.3, 699.0), "state": ceiling, "yaw": 0.0}]
	var outer: Array = Rules.snap(cfg, "stairs_wood_kit", Vector3(701.0, 10.3, 700.2), 0, two)
	check((outer[0] as Vector3).is_equal_approx(Vector3(701.0, 10.3, 702.0)), "the edge between two ceiling cells is no landing; the open edge is (%s)" % str(outer))

	var walled: Array = [{"pos": Vector3(800.0, 10.0, 800.0), "state": slab, "yaw": 0.0}, {"pos": Vector3(801.0, 10.3, 798.0), "state": wall, "yaw": 0.0}]
	check(Rules.blocked(cfg, "stairs_wood_kit", Vector3(800.0, 10.3, 798.5), walled, 90.0) == "", "a flight flush along a wall is not blocked by it")
	check(Rules.blocked(cfg, "wall_section_kit", Vector3(801.0, 10.3, 798.0), [{"pos": Vector3(800.0, 10.3, 798.5), "state": int(cfg["structures"]["stairs_wood"]["state"]), "yaw": 90.0}], 0.0) == "", "nor is a wall set beside a flight")
	check(Rules.blocked(cfg, "stairs_wood_kit", Vector3(801.0, 10.3, 799.0), walled, 0.0) == "overlap", "a flight run across a wall still meets it")

	var deck: Array = [{"pos": Vector3(400.0, 14.3, 397.0), "state": ceiling, "yaw": 0.0}]
	var bare: Array = Rules.snap(cfg, "stairs_wood_kit", Vector3(400.2, 14.3, 397.7), 0, deck)
	check(not bool(bare[2]) and int(bare[1]) == 0 and (bare[0] as Vector3).is_equal_approx(Vector3(400.0, 10.42, 400.0)), "hung from a ceiling with no floor below: the foot one rise down, on the ground for the server to seat (%s)" % str(bare))
	var bare_again: Array = Rules.snap(cfg, "stairs_wood_kit", bare[0], int(bare[1]), deck)
	check((bare_again[0] as Vector3).is_equal_approx(bare[0]) and int(bare_again[1]) == 0 and not bool(bare_again[2]), "and the server's snap keeps it (%s)" % str(bare_again))


# Snap off (Dave 16 Dec 2026, R-BUILD-SNAP-TOGGLE): a piece keeps the aimed spot and the exact turn, on the foundation under it; a roof panel still snaps.
func _snap_off_checks(cfg: Dictionary) -> void:
	var slab: Array = [{"pos": Vector3(50.0, 10.0, 50.0), "state": 25, "yaw": 0.0}]
	var wall: Array = Rules.snap(cfg, "wall_section_kit", Vector3(50.7, 10.3, 49.4), 37, slab, 0, true)
	check(bool(wall[2]) and int(wall[1]) == 37 and (wall[0] as Vector3).is_equal_approx(Vector3(50.7, 10.3, 49.4)), "snap off: a wall stands where it is aimed, at the player's turn, on the foundation (%s)" % str(wall))
	var bare: Array = Rules.snap(cfg, "wall_section_kit", Vector3(80.3, 9.0, 80.6), 37, slab, 0, true)
	check(not bool(bare[2]) and int(bare[1]) == 37 and (bare[0] as Vector3).is_equal_approx(Vector3(80.3, 9.0, 80.6)), "snap off on the ground: no grid, no quarter turns (%s)" % str(bare))
	var slab_free: Array = Rules.snap(cfg, "foundation_section_kit", Vector3(53.1, 10.0, 50.2), 10, slab, 0, true)
	check(not bool(slab_free[2]) and (slab_free[0] as Vector3).is_equal_approx(Vector3(53.1, 10.0, 50.2)), "snap off: a foundation beside another stays where it is aimed (%s)" % str(slab_free))
	var panel_rows: Array = [{"pos": Vector3(60.0, 10.3, 60.0), "state": 22, "yaw": 0.0}]
	var on: Array = Rules.snap(cfg, "roof_section_kit", Vector3(60.2, 14.3, 60.4), 0, panel_rows)
	var off: Array = Rules.snap(cfg, "roof_section_kit", Vector3(60.2, 14.3, 60.4), 0, panel_rows, 0, true)
	check(str(on) == str(off), "a roof panel snaps the same with snap off (%s)" % str(off))
	check(Rules.FREE_PLACE_FLAG > Rules.LIFT_MAX_STEPS, "the snap-off flag on a place click never reads as lift steps")


# A wall top (Dave 10 Nov 2026: the Fortified battlement sits on top of a wall): it goes on the top of the nearest wall of any tier, turned as the
# wall; one to a wall; with no wall near it is an ordinary piece on the grid. A test row stands in until Jamie's fortified_wall_top row is on main.
func _wall_top_checks(cfg: Dictionary) -> void:
	var with: Dictionary = cfg.duplicate(true)
	with["structures"]["test_wall_top"] = {"kit": "test_wall_top_kit", "item": "test_wall_top", "state": 9902, "piece": true, "piece_kind": "wall_top", "footprint_x": 2.0, "footprint_z": 0.4}
	var walls: Array = []

	for kind in cfg["structures"]:
		if str(cfg["structures"][kind].get("piece_kind", "")) == "wall" and float(cfg["structures"][kind].get("footprint_x", 2.0)) == 2.0:
			walls.append(kind)

	for kind in walls:
		var row: Array = [{"pos": Vector3(300.0, 10.3, 300.0), "state": int(cfg["structures"][kind]["state"]), "yaw": 90.0}]
		var high: float = float(cfg["structures"][kind].get("height_m", Rules.WALL_HEIGHT_M))
		var crown: Array = Rules.snap(with, "test_wall_top_kit", Vector3(300.5, 10.2 + high, 300.1), 0, row)
		check(bool(crown[2]) and crown[0].is_equal_approx(Vector3(300.0, 10.3 + high, 300.0)) and int(crown[1]) == 90, "a wall top sits on a %s's top, turned as the wall (%s)" % [kind, str(crown)])

	var wall_row: Dictionary = {"pos": Vector3(300.0, 10.3, 300.0), "state": int(cfg["structures"]["stone_wall"]["state"]), "yaw": 0.0}
	var on_wall: Array = Rules.snap(with, "test_wall_top_kit", Vector3(300.2, 14.3, 300.0), 0, [wall_row])
	check(Rules.blocked(with, "test_wall_top_kit", on_wall[0], [wall_row]) == "", "a bare wall takes a wall top")
	check(Rules.blocked(with, "test_wall_top_kit", on_wall[0], [wall_row, {"pos": on_wall[0], "state": 9902, "yaw": 0.0}]) == "close", "one wall top to a wall")
	var away: Array = Rules.snap(with, "test_wall_top_kit", Vector3(310.3, 10.0, 310.2), 0, [wall_row])
	check(not bool(away[2]), "with no wall near it is placed like any piece (%s)" % str(away))


# newWallPlan.md section 4 items 10 and 11 (Dave 13 Dec 2026, D11: "you can attach a gable to a roof without a wall under the gable, so then you can put the
# wall under the gable to fill the gap"): a wall on a foundation point goes under a gable standing above it, its top on the gable's foot, and a wall that hangs
# gives no top. A ground wall is never hung.
func _hung_wall_checks(cfg: Dictionary) -> void:
	var slab: Dictionary = {"pos": Vector3(300.0, 10.0, 300.0), "state": int(cfg["structures"]["foundation_section"]["state"]), "yaw": 0.0}
	var gable: Dictionary = {"pos": Vector3(301.0, 14.7, 298.0), "state": int(cfg["structures"]["wooden_gable"]["state"]), "yaw": 180.0}   # over the north cell at x 301 (anchor [1, -2]), no wall under it
	var rows: Array = [slab, gable]
	var big: Array = Rules.snap(cfg, "wooden_wall_2x2", Vector3(301.1, 12.8, 298.1), 0, rows)
	check(bool(big[2]) and (big[0] as Vector3).distance_to(Vector3(301.0, 12.7, 298.0)) < 0.01 and int(big[1]) == 0, "a Wall 2x2 aimed under a gable hangs from it: its top on the gable's foot (%s)" % str(big))
	var low: Array = Rules.snap(cfg, "wooden_wall_2x2", Vector3(301.1, 10.4, 298.1), 0, rows)
	check((low[0] as Vector3).distance_to(Vector3(301.0, 10.3, 298.0)) < 0.01, "aimed low it stands on the foundation as before (%s)" % str(low))
	var small: Array = Rules.snap(cfg, "wooden_wall_2x1", Vector3(301.1, 13.8, 298.1), 0, rows)
	check((small[0] as Vector3).distance_to(Vector3(301.0, 13.7, 298.0)) < 0.01, "a Wall 2x1 hangs 1 m under the same gable (%s)" % str(small))
	check(Rules.blocked(cfg, "wooden_wall_2x2", big[0], rows, 0.0) == "" and Rules.blocked(cfg, "wooden_wall_2x1", small[0], rows, 0.0) == "", "a hung wall is not refused")
	var hung_row: Dictionary = {"pos": big[0], "state": int(cfg["structures"]["wooden_wall_2x2"]["state"]), "yaw": 0.0}
	var with_wall: Array = rows + [hung_row]
	check(Rules.wall_hangs(cfg, hung_row, Rules.gables_within(cfg, with_wall, hung_row["pos"], 5.0), with_wall), "a wall with a gable foot on its top, over a foundation, its own foot on no top, hangs")
	check(not Rules.wall_hangs(cfg, hung_row, [], with_wall), "with no gable over it it does not")
	var ground_row: Dictionary = {"pos": Vector3(400.0, 10.0, 400.0), "state": int(cfg["structures"]["wooden_wall_2x2"]["state"]), "yaw": 0.0}
	var ground_gable: Dictionary = {"pos": Vector3(400.0, 12.0, 400.0), "state": int(cfg["structures"]["wooden_gable"]["state"]), "yaw": 0.0}
	check(not Rules.wall_hangs(cfg, ground_row, [ground_gable], [ground_row, ground_gable]), "a wall on the ground with a gable on it is no hung wall: nothing is under it")
	var high: Vector3 = Vector3(301.0, 14.7, 298.0)
	var tops: Array = Rules.roof_connections(cfg, with_wall, high).filter(func(e): return absf(e["p"].y - 14.7) < 0.05 and Vector2(e["p"].x - 301.0, e["p"].z - 298.0).length() < 0.1)
	check(tops.is_empty(), "a hung wall gives no top: no roof edge on it (%d)" % tops.size())
	var plain: Array = Rules.roof_connections(cfg, [slab, hung_row], high).filter(func(e): return absf(e["p"].y - 14.7) < 0.05 and Vector2(e["p"].x - 301.0, e["p"].z - 298.0).length() < 0.1)
	check(plain.size() == 1, "the same wall with no gable on it gives its top (%d)" % plain.size())
	var edge: Array = Rules.roof_gable_pick(cfg, Rules.structure_of_kit(cfg, "wooden_gable"), Vector3(301.1, 14.8, 298.1), with_wall, 0)
	check(edge.is_empty(), "no gable stands on the top of a hung wall: with no other wall or roof panel near there is no pick (%s)" % str(edge))
	# Take-down re-snaps a gable with the rows that leave it out (server _holds_up): the wall hung under it must still not hold it up, or the two hold
	# each other and the panel over them comes down with both left in the air (review of #2590).
	var alone: Array = Rules.roof_gable_pick(cfg, Rules.structure_of_kit(cfg, "wooden_gable"), Vector3(301.1, 14.8, 298.1), [slab, hung_row], 0)
	check(alone.is_empty(), "with the gable left out of the rows, the wall that hung under it offers no cell at its top (%s)" % str(alone))
	var under_ground: Array = Rules.roof_gable_pick(cfg, Rules.structure_of_kit(cfg, "wooden_gable"), Vector3(301.1, 10.4 + 2.0, 298.1), [slab, {"pos": Vector3(301.0, 10.3, 298.0), "state": int(cfg["structures"]["wooden_wall_2x2"]["state"]), "yaw": 0.0}], 0)
	check(under_ground.size() == 3, "a wall standing on the foundation still offers its top to a gable (%s)" % str(under_ground))


# Dave 19 Nov 2026 play test: "the first foundation should be able to be placed anywhere facing any direction according to which way I am facing". A
# foundation with nothing to go beside or on keeps the aimed spot and the player's turn (no world grid, no quarter turns); everything that snaps to it then
# follows its turn: its wall and floor anchors, the next foundation along its sides, one stacked on it, a pillar, a roof panel on a wall top.
func _first_foundation_checks(cfg: Dictionary, items) -> void:
	for kit in ["foundation_section_kit", "thatch_floor_kit", "wood_foundation_kit"]:
		var alone: Array = Rules.snap(cfg, kit, Vector3(70.3, 10.0, 70.7), 37, [])
		check(alone[0] == Vector3(70.3, 10.0, 70.7) and int(alone[1]) == 37 and not bool(alone[2]), "%s alone: where aimed and turned as the player faces (%s)" % [kit, str(alone)])

	check(int(Rules.snap(cfg, "foundation_section_kit", Vector3(70.0, 10.0, 70.0), -20, [])[1]) == 340, "a turn below zero comes back in 0 to 359")
	var yaw: float = 30.0
	var turn: float = deg_to_rad(yaw)
	var at: Vector3 = Vector3(1200.0, 10.0, 1200.0)   # away from every other piece in this test
	var base: Array = [{"pos": at, "state": 25, "yaw": yaw}]
	var corner: Vector3 = at + Vector3(-1.0, 0.0, -2.0).rotated(Vector3.UP, turn)   # the wall anchor [-1, -2, 0] where the turned slab's look draws it
	var wall: Array = Rules.snap(cfg, "wall_section_kit", corner + Vector3(0.2, 0.0, -0.1), 0, base)
	check(bool(wall[2]) and Vector2(wall[0].x, wall[0].z).distance_to(Vector2(corner.x, corner.z)) < 0.01 and is_equal_approx(wall[0].y, 10.3) and int(wall[1]) == 30, "a wall on a foundation turned 30 degrees takes the turned anchor and its turn (%s)" % str(wall))
	var side: Vector3 = at + Vector3(-2.0, 0.0, 1.0).rotated(Vector3.UP, turn)
	check(int(Rules.snap(cfg, "wall_section_kit", side, 0, base)[1]) == 120, "the side anchor runs along that side: 90 plus the slab's 30")
	var next_spot: Vector3 = at + Vector3(4.0, 0.0, 0.0).rotated(Vector3.UP, turn)
	var next_to: Array = Rules.snap(cfg, "foundation_section_kit", next_spot + Vector3(-0.6, 0.0, 0.5), 0, base)
	check(bool(next_to[2]) and Vector2(next_to[0].x, next_to[0].z).distance_to(Vector2(next_spot.x, next_spot.z)) < 0.01 and int(next_to[1]) == 30, "the next foundation goes edge to edge along the turned side, at its turn (%s)" % str(next_to))
	var stacked: Array = Rules.snap(cfg, "foundation_section_kit", at + Vector3(0.9, 0.3, 0.9), 0, base)
	check(bool(stacked[2]) and stacked[0].x == at.x and stacked[0].z == at.z and int(stacked[1]) == 30, "aimed at the turned slab's middle a foundation stacks on it at its turn (%s)" % str(stacked))
	var out_corner: Vector3 = at + Vector3(1.9, 0.0, 1.9).rotated(Vector3.UP, turn)   # inside the turned square, outside an unturned one's middle band
	check(not is_nan(Rules.support_top(cfg, out_corner + Vector3(0.0, 0.3, 0.0), base, true)), "a station aimed near a turned slab's corner stands on it")
	var pillar_at: Vector3 = at + Vector3(2.0, 0.0, 2.0).rotated(Vector3.UP, turn)
	var pillar: Array = Rules.snap(cfg, "thatch_pillar_kit", pillar_at + Vector3(0.2, 0.3, 0.1), 10, base)
	check((bool(pillar[2]) and Vector2(pillar[0].x, pillar[0].z).distance_to(Vector2(pillar_at.x, pillar_at.z)) < 0.01 and int(pillar[1]) == 30), "a pillar takes the turned slab's corner (%s)" % str(pillar))
	# A roof panel on that building's wall top rises across the wall, at the wall's turn (not the camera's quarter turns).
	var walls: Array = base + [{"pos": wall[0], "state": 22, "yaw": float(wall[1])}]
	var across: Vector2 = Vector2(sin(turn), cos(turn))   # the wall's across, as roof_connections reads it
	var top: Vector3 = Vector3(wall[0].x, wall[0].y + float(cfg["structures"]["wall_section"]["height_m"]), wall[0].z)
	var aim: Vector3 = top + Vector3(across.x, 0.5, across.y) * 1.0
	var panel: Array = Rules.snap(cfg, "thatch_roof_kit", aim, 200, walls)
	check(bool(panel[2]) and int(panel[1]) == 210, "facing within 45 degrees of the wall's across, a panel rests on it at the wall's turn (%s)" % str(panel))
	check(not bool(Rules.snap(cfg, "thatch_roof_kit", aim, 120, walls)[2]), "facing along the wall, no panel")
	# A roof corner on that building: the same two walls and corner as an unturned one, turned 30 degrees about the first wall, gives the same answer turned.
	var wall_state: int = int(cfg["structures"]["wall_section"]["state"])
	var hip_def: Dictionary = Rules.structure_of_kit(cfg, "thatch_roof_corner_kit")
	var pivot: Vector3 = Vector3(300.0, 10.3, 300.0)
	var square_rows: Array = [{"pos": pivot, "state": wall_state, "yaw": 0.0}, {"pos": pivot + Vector3(-1.0, 0.0, 1.0), "state": wall_state, "yaw": 90.0}]
	var turned_rows: Array = square_rows.map(func(r): return {"pos": pivot + ((r["pos"] as Vector3) - pivot).rotated(Vector3.UP, turn), "state": wall_state, "yaw": float(r["yaw"]) + yaw})
	var cursor: Vector3 = Vector3(300.2, 14.6, 300.8)
	var square_hip: Array = Rules.roof_hip_pick(cfg, hip_def, cursor, 0, square_rows)
	var turned_hip: Array = Rules.roof_hip_pick(cfg, hip_def, pivot + (cursor - pivot).rotated(Vector3.UP, turn), 0, turned_rows)
	var want_mid: Vector3 = Vector3.ZERO if square_hip.is_empty() else pivot + ((square_hip[0] as Vector3) - pivot).rotated(Vector3.UP, turn)
	check(not square_hip.is_empty() and not turned_hip.is_empty() and (turned_hip[0] as Vector3).distance_to(want_mid) < 0.01 and int(turned_hip[1]) == posmod(int(square_hip[1]) + 30, 360) and str(turned_hip[2]) == str(square_hip[2]), "a roof corner on a building turned 30 degrees sits on its turned corner, turned 30 more (%s against %s)" % [str(turned_hip), str(square_hip)])
	# The server: a piece standing on the turned slab's corner holds the slab up (it cannot be taken out from under it); one beside it does not.
	var slab_def: Dictionary = cfg["structures"]["foundation_section"]
	var slab: Dictionary = {"pos": at, "struct": {"kind": "foundation_section", "yaw": yaw}}
	var post_at: Vector3 = at + Vector3(1.9, 0.3, 1.9).rotated(Vector3.UP, turn)   # inside the turned square; across the ground 2.6 m east of the middle, outside an unturned one
	items._items[990001] = {"number": items.table.number_of("thatch_pillar"), "count": 1, "pos": post_at, "left": 1.0e9, "struct": {"kind": "thatch_pillar", "yaw": yaw}}
	check(items._stands_on(slab, slab_def), "a pillar on the turned slab's corner stands on it (the server's own check)")
	items._items[990001]["pos"] = at + Vector3(2.6, 0.3, -1.5).rotated(Vector3.UP, turn)
	check(not items._stands_on(slab, slab_def), "a pillar just off the turned slab's side does not")
	items._items.erase(990001)


# The barn (Dave 19 Dec 2026): a fence or gate on a foundation stands on its edge like a wall; a hanging lantern hangs on a post at the aimed height.
func _barn_checks(cfg: Dictionary) -> void:
	var found: Array = [{"pos": Vector3(300.0, 10.0, 300.0), "state": int(cfg["structures"]["log_foundation"]["state"]), "yaw": 0.0}]
	var gate: Array = Rules.snap(cfg, "log_gate_kit", Vector3(300.9, 10.3, 302.1), 0, found)
	check((gate[0] as Vector3).is_equal_approx(Vector3(301.0, 10.3, 302.0)) and int(gate[1]) == 0 and bool(gate[2]), "a gate aimed at a foundation's edge stands on it like a wall (%s)" % str(gate))
	var side: Array = Rules.snap(cfg, "log_fence_kit", Vector3(302.1, 10.3, 300.8), 90, found)
	check((side[0] as Vector3).is_equal_approx(Vector3(302.0, 10.3, 301.0)) and int(side[1]) == 90 and bool(side[2]), "a fence on the side edge turns with it (%s)" % str(side))
	var post: Array = [{"pos": Vector3(300.0, 10.3, 300.0), "state": int(cfg["structures"]["log_pillar"]["state"]), "yaw": 0.0}]
	var hung: Array = Rules.snap(cfg, "wooden_hanging_lantern_kit", Vector3(300.3, 12.5, 300.0), 0, post)
	check((hung[0] as Vector3).is_equal_approx(Vector3(300.4, 12.5, 300.0)) and bool(hung[2]), "a hanging lantern aimed beside a post hangs on it at the aimed height (%s)" % str(hung))
	check(Rules.blocked(cfg, "wooden_hanging_lantern_kit", hung[0], post) == "", "the post does not keep it off")
	check(not bool(Rules.snap(cfg, "wooden_hanging_lantern_kit", Vector3(300.3, 14.1, 300.0), 0, post)[2]), "not above the post's top")
	check(not bool(Rules.snap(cfg, "wooden_hanging_lantern_kit", Vector3(301.0, 12.5, 300.0), 0, post)[2]), "not a metre off the post")


# Square timber beams (Dave 19 Dec 2026): a flat beam lies with one end on a post's top, toward the cursor's side, and keeps its spot on a re-snap;
# an upright beam is a pillar; a pillar hangs under a flat beam's end; with nothing to rest on, a flat beam lies on the ground.
func _beam_checks(cfg: Dictionary) -> void:
	var post: Dictionary = {"pos": Vector3(300.0, 10.3, 300.0), "state": int(cfg["structures"]["log_pillar"]["state"]), "yaw": 0.0}
	var laid: Array = Rules.snap(cfg, "log_beam_4m", Vector3(301.0, 14.2, 300.1), 0, [post])
	check((laid[0] as Vector3).is_equal_approx(Vector3(302.0, 14.3, 300.0)) and int(laid[1]) == 0 and bool(laid[2]), "a 4 m beam aimed past a post's top lies on it toward the cursor (%s)" % str(laid))
	var again: Array = Rules.snap(cfg, "log_beam_4m", laid[0], 0, [post])
	check((again[0] as Vector3).is_equal_approx(laid[0]) and bool(again[2]), "a re-snap at the beam's own middle keeps it (%s)" % str(again))
	var turned: Array = Rules.snap(cfg, "log_beam_4m", Vector3(300.0, 14.2, 299.0), 90, [post])
	check((turned[0] as Vector3).is_equal_approx(Vector3(300.0, 14.3, 298.0)) and int(turned[1]) == 90 and bool(turned[2]), "turned a quarter, it runs the other way (%s)" % str(turned))
	var beam: Dictionary = {"pos": laid[0], "state": int(cfg["structures"]["log_beam_4m"]["state"]), "yaw": 0.0}
	check(not bool(Rules.snap(cfg, "log_beam_4m", Vector3(301.0, 14.2, 300.1), 0, [post, beam])[2]) or not (Rules.snap(cfg, "log_beam_4m", Vector3(301.0, 14.2, 300.1), 0, [post, beam])[0] as Vector3).is_equal_approx(laid[0]), "a second beam never lies in the same spot")
	var hung: Array = Rules.snap(cfg, "log_pillar_2m", Vector3(304.0, 13.0, 300.0), 0, [post, beam])
	check((hung[0] as Vector3).is_equal_approx(Vector3(304.0, 12.3, 300.0)) and bool(hung[2]), "a pillar hangs under the beam's free end (%s)" % str(hung))
	var found: Dictionary = {"pos": Vector3(300.0, 10.0, 300.0), "state": int(cfg["structures"]["log_foundation"]["state"]), "yaw": 0.0}
	var upright: Array = Rules.snap(cfg, "log_upright_beam_8m", Vector3(300.2, 10.3, 300.1), 0, [found])
	check(Vector2(upright[0].x, upright[0].z).is_equal_approx(Vector2(300.0, 300.0)) and bool(upright[2]), "an upright beam stands on a foundation point like a pillar (%s)" % str(upright))
	check(not bool(Rules.snap(cfg, "log_beam_12m", Vector3(320.0, 10.0, 320.0), 0, [post])[2]), "with nothing near, a flat beam lies on the ground")


# Triangle foundations and ceilings (Dave 19 Dec 2026, R-BUILD-TRIANGLES): equilateral, the square's side (4 m, ceilings 2 m). A triangle meets a square
# foundation's side and another triangle's side; a square meets a triangle's side; walls stand on its sides, pillars on its corners, a triangle ceiling
# on its four cells and beside a square ceiling; only the ground under the triangle itself holds a station.
func _triangle_checks(cfg: Dictionary) -> void:
	var r: float = 4.0 / (2.0 * sqrt(3.0))
	var square: Dictionary = {"pos": Vector3(300.0, 10.0, 300.0), "state": int(cfg["structures"]["log_foundation"]["state"]), "yaw": 0.0}
	var t1: Array = Rules.snap(cfg, "log_triangle_foundation", Vector3(300.0, 10.0, 303.2), 0, [square])
	check((t1[0] as Vector3).is_equal_approx(Vector3(300.0, 10.0, 302.0 + r)) and int(t1[1]) == 180 and bool(t1[2]), "a triangle meets a square foundation's side, its point away (%s)" % str(t1))
	var tri: Dictionary = {"pos": t1[0], "state": int(cfg["structures"]["log_triangle_foundation"]["state"]), "yaw": 180.0}
	var side: Vector2 = Vector2(cos(deg_to_rad(30.0)), 0.5)
	var t2: Array = Rules.snap(cfg, "stone_triangle_foundation", Vector3(302.0, 10.0, 304.3), 0, [square, tri])
	var t2_at: Vector3 = tri["pos"] + Vector3(side.x, 0.0, side.y) * 2.0 * r
	check((t2[0] as Vector3).is_equal_approx(t2_at) and int(t2[1]) == 240 and bool(t2[2]), "a triangle of another tier meets a triangle's side (%s, want %s)" % [str(t2), str(t2_at)])
	var sq2: Array = Rules.snap(cfg, "log_foundation_kit", tri["pos"] + Vector3(side.x, 0.0, side.y) * (r + 2.0), 0, [tri])
	check((sq2[0] as Vector3).is_equal_approx(tri["pos"] + Vector3(side.x, 0.0, side.y) * (r + 2.0)) and int(sq2[1]) == 60 and bool(sq2[2]), "a square meets a triangle's side, turned with it (%s)" % str(sq2))
	var wall: Array = Rules.snap(cfg, "log_wall_kit", Vector3(298.5, 10.3, 302.9), 0, [square, tri])
	check((wall[0] as Vector3).distance_to(Vector3(298.5, 10.3, tri["pos"].z - 0.2887)) < 0.01 and int(wall[1]) == 300 and bool(wall[2]), "a wall stands on a triangle's slanted side, along it (%s)" % str(wall))
	var corner: Array = Rules.snap(cfg, "log_pillar_2m", Vector3(300.0, 10.3, tri["pos"].z + 2.25), 0, [square, tri])
	check((corner[0] as Vector3).distance_to(Vector3(300.0, 10.3, tri["pos"].z + 2.0 * r)) < 0.01 and bool(corner[2]), "a pillar stands on the triangle's point (%s)" % str(corner))
	var inside: Array = Rules.snap(cfg, "log_triangle_foundation", Vector3(300.0, 10.0, 300.9), 0, [square, tri])
	check(not (bool(inside[2]) and Vector2(inside[0].x - 300.0, inside[0].z - 300.0).length() < 1.9), "a triangle is never offered inside the square beside it (%s)" % str(inside))
	var cell: Array = Rules.snap(cfg, "log_triangle_ceiling", tri["pos"] + Vector3(0.0, 0.3, 0.0), 0, [square, tri])
	check((cell[0] as Vector3).is_equal_approx(tri["pos"] + Vector3(0.0, 0.3, 0.0)) and int(cell[1]) == 0 and bool(cell[2]), "a triangle ceiling takes the middle cell, turned point to point (%s)" % str(cell))
	check(not bool(Rules.snap(cfg, "log_floor_kit", tri["pos"] + Vector3(0.0, 0.3, 0.0), 0, [tri])[2]), "a square ceiling has no cell on a triangle foundation")
	check(absf(Rules.foundation_top(cfg, tri["pos"], [tri]) - 10.3) < 0.001, "the triangle's middle is on its top")
	check(is_nan(Rules.foundation_top(cfg, Vector3(301.5, 10.3, tri["pos"].z + 1.35), [tri])), "a spot in its box but off the triangle is not on it")
	var low: Dictionary = {"pos": Vector3(310.0, 10.0, 300.0), "state": int(cfg["structures"]["log_foundation"]["state"]), "yaw": 0.0}
	var deck: Dictionary = {"pos": Vector3(310.0, 14.0, 300.0), "state": int(cfg["structures"]["log_floor"]["state"]), "yaw": 0.0}
	var beside: Array = Rules.snap(cfg, "log_triangle_ceiling", Vector3(310.0, 14.0, 301.6), 0, [low, deck])
	check((beside[0] as Vector3).is_equal_approx(Vector3(310.0, 14.0, 301.0 + 1.0 / sqrt(3.0))) and int(beside[1]) == 180 and bool(beside[2]), "a triangle ceiling lies beside a square ceiling's side (%s)" % str(beside))


# Triangle roofs (Dave 20 Dec 2026, R-BUILD-TRIANGLES): over a 4 m triangle foundation, the eave on pillar or wall tops along one side.
func _tri_roof_checks(cfg: Dictionary) -> void:
	var r: float = 4.0 / (2.0 * sqrt(3.0))
	var base: Dictionary = {"pos": Vector3(400.0, 10.0, 400.0), "state": int(cfg["structures"]["stone_triangle_foundation"]["state"]), "yaw": 0.0}
	var post_l: Dictionary = {"pos": Vector3(398.0, 10.3, 400.0 + r), "state": int(cfg["structures"]["stone_pillar"]["state"]), "yaw": 0.0}
	var post_r: Dictionary = {"pos": Vector3(402.0, 10.3, 400.0 + r), "state": int(cfg["structures"]["stone_pillar"]["state"]), "yaw": 0.0}
	var roof: Array = Rules.snap(cfg, "stone_triangle_roof", Vector3(400.3, 11.0, 399.6), 20, [base, post_l, post_r])
	check((roof[0] as Vector3).is_equal_approx(Vector3(400.0, 14.3, 400.0)) and int(roof[1]) == 0 and bool(roof[2]), "a triangle roof lies over the triangle, its eave on the two post tops (%s)" % str(roof))
	var again: Array = Rules.snap(cfg, "stone_triangle_roof", roof[0], int(roof[1]), [base, post_l, post_r])
	check((again[0] as Vector3).is_equal_approx(roof[0]) and int(again[1]) == int(roof[1]), "a triangle roof snaps to itself where it stands (%s)" % str(again))
	check(not bool(Rules.snap(cfg, "stone_triangle_roof", roof[0], 0, [base, post_l])[2]), "one post holds no triangle roof")
	check(not bool(Rules.snap(cfg, "stone_triangle_roof", Vector3(400.0, 11.0, 400.0), 0, [base])[2]), "a triangle roof never lies on the deck")
	var wall: Dictionary = {"pos": Vector3(399.0, 10.3, 400.0 + r), "state": int(cfg["structures"]["log_wall"]["state"]), "yaw": 0.0}
	var on_wall: Array = Rules.snap(cfg, "log_triangle_roof_65", Vector3(400.0, 13.0, 400.0), 0, [base, wall])
	check(bool(on_wall[2]) and absf((on_wall[0] as Vector3).y - (10.3 + float(cfg["structures"]["log_wall"].get("height_m", Rules.WALL_HEIGHT_M)))) < 0.001, "a triangle roof lies on a wall top along a side (%s)" % str(on_wall))
	check(Rules.blocked(cfg, "stone_triangle_roof", roof[0], [base, post_l, post_r, {"pos": roof[0], "state": int(cfg["structures"]["stone_triangle_roof"]["state"]), "yaw": 0.0}], 0.0) == "close", "one triangle roof to a triangle")
	# A pavilion (Dave 20 Dec 2026): six triangles round a middle, posts on the six outer corners; each roof rises from its outer side to the middle.
	var mid: Vector3 = Vector3(420.0, 10.0, 420.0)
	var hex: Array = []

	for k in 6:
		var th: float = deg_to_rad(60.0 * k)
		hex.append({"pos": mid + Vector3(sin(th), 0.0, cos(th)) * 2.0 * r, "state": int(cfg["structures"]["stone_triangle_foundation"]["state"]), "yaw": fposmod(60.0 * k + 120.0, 360.0)})   # a base turned a third: the posts pick the side
		var ph: float = deg_to_rad(60.0 * k + 30.0)
		hex.append({"pos": mid + Vector3(sin(ph) * 4.0, 0.3, cos(ph) * 4.0), "state": int(cfg["structures"]["stone_pillar"]["state"]), "yaw": 0.0})

	for k in 6:
		var th: float = deg_to_rad(60.0 * k)
		var want: Vector3 = mid + Vector3(sin(th) * 2.0 * r, 4.3, cos(th) * 2.0 * r)
		var got: Array = Rules.snap(cfg, "stone_triangle_roof", want, 60 * k, hex)
		check(bool(got[2]) and (got[0] as Vector3).distance_to(want) < 0.01 and int(got[1]) == 60 * k, "pavilion roof %d lies on its outer posts, rising to the middle (%s)" % [k, str(got)])


# Every building piece snaps to every other (Dave 30 Dec 2026, R-BUILD-SNAP-ALL): ceilings and walls on, beside or along a wall, a ceiling, a beam,
# a roof panel's high edge or a pillar, with no foundation under them.
func _snap_all_checks(cfg: Dictionary) -> void:
	var st: Dictionary = cfg["structures"]
	var wall: int = int(st["wall_section"]["state"])
	var ceiling: int = int(st["floor_section"]["state"])
	var top: float = float(st["wall_section"].get("height_m", Rules.WALL_HEIGHT_M))
	var lone_wall: Array = [{"pos": Vector3(100.0, 10.0, 100.0), "state": wall, "yaw": 0.0}]
	var by_wall: Array = Rules.snap(cfg, "floor_section_kit", Vector3(100.1, 10.0 + top, 101.0), 0, lone_wall)
	check(bool(by_wall[2]) and by_wall[0].is_equal_approx(Vector3(100.0, 10.0 + top, 101.0)), "a ceiling snaps beside a lone wall's top, no foundation (%s)" % str(by_wall))
	var other_side: Array = Rules.snap(cfg, "floor_section_kit", Vector3(100.1, 10.0 + top, 98.9), 0, lone_wall)
	check(bool(other_side[2]) and other_side[0].is_equal_approx(Vector3(100.0, 10.0 + top, 99.0)), "and on its other side (%s)" % str(other_side))
	var beam: Array = [{"pos": Vector3(110.0, 12.0, 110.0), "state": int(st["log_beam_4m"]["state"]), "yaw": 0.0}]
	var on_beam: Array = Rules.snap(cfg, "floor_section_kit", Vector3(111.1, 12.3, 111.1), 0, beam)
	check(bool(on_beam[2]) and on_beam[0].is_equal_approx(Vector3(111.0, 12.0 + Rules.BEAM_TOP_M, 111.0)), "a ceiling snaps beside a flat beam's top (%s)" % str(on_beam))
	var roof: Array = [{"pos": Vector3(120.0, 15.0, 121.0), "state": int(st["thatch_roof"]["state"]), "yaw": 0.0}]
	var high: float = 15.0 + Rules.roof_panel_rise(st["thatch_roof"]) * 0.5
	var on_slope: Array = Rules.snap(cfg, "floor_section_kit", Vector3(120.1, high, 118.9), 0, roof)
	check(bool(on_slope[2]) and on_slope[0].is_equal_approx(Vector3(120.0, high, 119.0)), "a ceiling snaps to a roof slope's top edge with no foundation near (Dave's player, 30 Dec 2026; %s)" % str(on_slope))
	var lone_ceiling: Array = [{"pos": Vector3(130.0, 12.0, 130.0), "state": ceiling, "yaw": 0.0}]
	var held_ceiling: Array = lone_wall + [{"pos": Vector3(100.0, 10.0 + top, 101.0), "state": ceiling, "yaw": 0.0}]
	var beside: Array = Rules.snap(cfg, "floor_section_kit", Vector3(100.2, 10.0 + top, 103.2), 0, held_ceiling)
	check(bool(beside[2]) and beside[0].is_equal_approx(Vector3(100.0, 10.0 + top, 103.0)), "a ceiling snaps beside a ceiling a wall holds (%s)" % str(beside))
	var floating: Array = Rules.snap(cfg, "floor_section_kit", Vector3(132.2, 12.0, 130.2), 0, lone_ceiling)
	check(not (bool(floating[2]) and floating[0].is_equal_approx(Vector3(132.0, 12.0, 130.0))), "never beside a ceiling that nothing holds (TODO B6 part B; %s)" % str(floating))
	var span: Array = held_ceiling + [{"pos": Vector3(100.0, 10.0 + top, 103.0), "state": ceiling, "yaw": 0.0}, {"pos": Vector3(100.0, 10.0 + top, 105.0), "state": ceiling, "yaw": 0.0}]
	var third: Array = Rules.snap(cfg, "floor_section_kit", Vector3(100.2, 10.0 + top, 107.2), 0, span)
	check(bool(third[2]) and third[0].is_equal_approx(Vector3(100.0, 10.0 + top, 107.0)), "the third cell out from the held ceiling snaps (%s)" % str(third))
	var fourth: Array = Rules.snap(cfg, "floor_section_kit", Vector3(100.2, 10.0 + top, 109.2), 0, span + [{"pos": Vector3(100.0, 10.0 + top, 107.0), "state": ceiling, "yaw": 0.0}])
	check(not (bool(fourth[2]) and fourth[0].is_equal_approx(Vector3(100.0, 10.0 + top, 109.0))), "a fourth cell out does not (CEILING_SPAN_CELLS 3; %s)" % str(fourth))
	var on_edge: Array = Rules.snap(cfg, "wall_section_kit", Vector3(130.1, 12.1, 131.1), 0, lone_ceiling)
	check(bool(on_edge[2]) and on_edge[0].is_equal_approx(Vector3(130.0, 12.0 + Rules.CEILING_TOP_M, 131.0)) and int(on_edge[1]) == 0, "a wall snaps on a lone ceiling's edge, on its top (%s)" % str(on_edge))
	var stacked: Array = Rules.snap(cfg, "wall_section_kit", Vector3(100.2, 10.0 + top + 0.1, 100.1), 0, lone_wall)
	check(bool(stacked[2]) and stacked[0].is_equal_approx(Vector3(100.0, 10.0 + top, 100.0)) and int(stacked[1]) == 0, "a wall snaps on a lone wall's top (%s)" % str(stacked))
	var on_end: Array = Rules.snap(cfg, "wall_section_kit", Vector3(102.1, 10.0, 100.1), 0, lone_wall)
	check(is_equal_approx(on_end[0].x, 102.0) and is_equal_approx(on_end[0].z, 100.0) and int(on_end[1]) == 0, "a wall lines up beside a lone wall's end, on what is under it (%s)" % str(on_end))
	var pillar: Array = [{"pos": Vector3(160.0, 10.0, 160.0), "state": int(st["wooden_pillar"]["state"]), "yaw": 0.0}]
	var at_post: Array = Rules.snap(cfg, "wall_section_kit", Vector3(161.1, 10.0, 160.1), 0, pillar)
	check(is_equal_approx(at_post[0].x, 161.0) and is_equal_approx(at_post[0].z, 160.0) and int(at_post[1]) == 0, "a wall lines up with an end at a pillar (%s)" % str(at_post))
	var post_side: Array = Rules.snap(cfg, "wall_section_kit", Vector3(160.1, 10.0, 161.1), 0, pillar)
	check(is_equal_approx(post_side[0].x, 160.0) and is_equal_approx(post_side[0].z, 161.0) and int(post_side[1]) == 270, "and on the pillar's other sides, turned along them (%s)" % str(post_side))
	var on_wall_beam: Array = Rules.snap(cfg, "wall_section_kit", Vector3(111.1, 12.3, 110.1), 0, beam)
	check(bool(on_wall_beam[2]) and on_wall_beam[0].is_equal_approx(Vector3(111.0, 12.0 + Rules.BEAM_TOP_M, 110.0)), "a wall snaps on a flat beam's top (%s)" % str(on_wall_beam))
	var corner: Array = Rules.snap(cfg, "wall_section_kit", Vector3(100.9, 10.0, 100.9), 0, lone_wall)
	check(is_equal_approx(corner[0].y, 10.0), "aimed at the ground for a corner, a wall stays on the ground, never stacked on the wall (%s)" % str(corner))
	var low_ceiling: Array = Rules.snap(cfg, "floor_section_kit", Vector3(100.1, 10.0, 101.0), 0, lone_wall)
	check(is_equal_approx(low_ceiling[0].y, 10.0), "aimed at the ground beside a wall, a floor stays on the ground (%s)" % str(low_ceiling))
	var turned_post: Array = [{"pos": Vector3(170.0, 10.0, 170.0), "state": int(st["wooden_pillar"]["state"]), "yaw": 30.0}]
	var turned_end: Array = Rules.snap(cfg, "wall_section_kit", Vector3(170.0 + cos(deg_to_rad(30.0)), 10.0, 170.0 - sin(deg_to_rad(30.0))), 0, turned_post)
	check(int(turned_end[1]) == 30, "a wall at a turned pillar turns with it (%s)" % str(turned_end))
	var found: Dictionary = st["foundation_section"]
	var found_top: float = 10.0 + Rules.anchor_top(found)
	var laid: Array = [{"pos": Vector3(100.0, 10.0, 100.0), "state": int(found["state"]), "yaw": 0.0}, {"pos": Vector3(99.0, found_top, 99.0), "state": ceiling, "yaw": 0.0}]
	var ground_wall: Array = Rules.snap(cfg, "wall_section_kit", Vector3(99.0, found_top + Rules.CEILING_TOP_M, 98.1), 0, laid)
	check(bool(ground_wall[2]) and is_equal_approx(ground_wall[0].y, found_top), "a wall beside a ceiling laid on a foundation stands on the foundation, not 12 cm up on the ceiling (%s)" % str(ground_wall))


# R-BUILD-SNAP-ALL slice 2 (Dave 30 Dec 2026): a foundation snaps under a piece that stands free; a ladder sets flat against a wall, a ceiling edge or a beam.
func _snap_all_2_checks(cfg: Dictionary) -> void:
	var st: Dictionary = cfg["structures"]
	var wall: int = int(st["wall_section"]["state"])
	var found: Dictionary = st["foundation_section"]
	var top_m: float = Rules.anchor_top(found)
	var lone_wall: Array = [{"pos": Vector3(100.0, 10.0, 100.0), "state": wall, "yaw": 0.0}]
	var under: Array = Rules.snap(cfg, "foundation_section_kit", Vector3(100.9, 10.0, 102.1), 0, lone_wall)
	check(bool(under[2]) and under[0].is_equal_approx(Vector3(101.0, 10.0 - top_m, 102.0)) and int(under[1]) == 0, "a foundation snaps under a lone wall, the wall on its edge (%s)" % str(under))
	var pillar: Array = [{"pos": Vector3(120.0, 11.0, 120.0), "state": int(st["wooden_pillar"]["state"]), "yaw": 0.0}]
	var under_post: Array = Rules.snap(cfg, "foundation_section_kit", Vector3(120.2, 10.0, 119.9), 0, pillar)
	check(bool(under_post[2]) and under_post[0].is_equal_approx(Vector3(120.0, 11.0 - top_m, 120.0)), "a foundation snaps under a pillar's foot, the pillar at its middle (%s)" % str(under_post))
	var on_slab: Array = [{"pos": Vector3(50.0, 10.0, 50.0), "state": int(found["state"]), "yaw": 0.0}, {"pos": Vector3(49.0, 10.0 + top_m, 48.0), "state": wall, "yaw": 0.0}]
	check(Rules.foundation_under(cfg, found, Vector3(49.0, 10.0, 46.5), on_slab).is_empty(), "never under a wall that already stands on a foundation")
	var stacked: Array = [{"pos": Vector3(100.0, 14.0, 100.0), "state": wall, "yaw": 0.0}] + lone_wall
	var over_two: Array = Rules.foundation_under(cfg, found, Vector3(100.9, 14.0, 102.1), stacked)   # the upper wall first: it would win the tie
	check(over_two.is_empty() or (over_two[0] as Vector3).y < 12.0, "never under a wall stacked on a wall's top, in the air (%s)" % str(over_two))
	var lean: Array = Rules.snap(cfg, "ladder_kit", Vector3(100.3, 10.0, 100.6), 0, lone_wall)
	check(lean[0].is_equal_approx(Vector3(100.3, 10.0, 100.225)) and int(lean[1]) == 0, "a ladder sets flat against a wall's face (%s)" % str(lean))
	var high_ceiling: Array = [{"pos": Vector3(130.0, 14.0, 130.0), "state": int(st["floor_section"]["state"]), "yaw": 0.0}]
	var to_edge: Array = Rules.snap(cfg, "ladder_kit", Vector3(130.2, 10.0, 131.4), 0, high_ceiling)
	check(to_edge[0].is_equal_approx(Vector3(130.2, 10.0, 131.1)) and int(to_edge[1]) == 0, "a ladder's top meets a ceiling's edge one storey up (%s)" % str(to_edge))
	var too_high: Array = Rules.snap(cfg, "ladder_kit", Vector3(130.2, 5.0, 131.4), 0, high_ceiling)
	check(too_high[0].is_equal_approx(Vector3(130.2, 5.0, 131.4)), "a ceiling out of the ladder's reach does not take it (%s)" % str(too_high))
	var house: Array = [{"pos": Vector3(0.0, 10.0, 0.0), "state": int(found["state"]), "yaw": 0.0}, {"pos": Vector3(1.0, 14.3, 1.0), "state": int(st["floor_section"]["state"]), "yaw": 0.0}]
	var extend: Array = Rules.snap(cfg, "foundation_section_kit", Vector3(2.9, 10.1, 0.1), 0, house)
	check(extend[0].is_equal_approx(Vector3(4.0, 10.0, 0.0)), "an upper ceiling never takes a ground aim: the foundation goes beside the house (%s)" % str(extend))
	var near_slab: Array = [{"pos": Vector3(60.0, 10.0, 60.0), "state": int(found["state"]), "yaw": 0.0}, {"pos": Vector3(60.0, 10.0, 64.5), "state": wall, "yaw": 0.0}]
	var overlap: Array = Rules.foundation_under(cfg, found, Vector3(60.0, 10.0, 63.5), near_slab)
	check(overlap.is_empty() or not Rules._slab_overlaps(cfg, found, overlap[0], float(overlap[1]), near_slab), "a foundation under a piece never overlaps a standing foundation (%s)" % str(overlap))
	var high_aim: Array = Rules.snap(cfg, "ladder_kit", Vector3(100.3, 12.5, 100.6), 0, lone_wall)
	check(is_equal_approx(high_aim[0].y, 10.0), "aimed high on a wall's face, the ladder's foot is at the wall's foot (%s)" % str(high_aim))
	var turned_slab: Array = [{"pos": Vector3(0.0, 10.0, 0.0), "state": int(found["state"]), "yaw": 45.0}]
	check(Rules._slab_overlaps(cfg, found, Vector3(3.9, 10.0, 0.0), 0.0, turned_slab), "a slab overlapping a turned slab's corner is seen (box test)")
	check(not Rules._slab_overlaps(cfg, found, Vector3(4.0, 10.0, 0.0), 0.0, [{"pos": Vector3(0.0, 10.0, 0.0), "state": int(found["state"]), "yaw": 0.0}]), "two slabs side to side do not overlap")
	var fence_state: int = -1

	for key in st:
		if str(st[key].get("piece_kind", "")) == Rules.FENCE_KIND and float(st[key].get("footprint_x", 0.0)) <= 2.05:
			fence_state = int(st[key]["state"])
			break

	var lone_fence: Array = [{"pos": Vector3(140.0, 10.0, 140.0), "state": fence_state, "yaw": 0.0}]
	var under_fence: Array = Rules.snap(cfg, "foundation_section_kit", Vector3(140.9, 10.0, 142.1), 0, lone_fence)
	check(fence_state >= 0 and bool(under_fence[2]) and under_fence[0].is_equal_approx(Vector3(141.0, 10.0 - top_m, 142.0)), "a foundation snaps under a lone fence, the fence on its edge (%s)" % str(under_fence))
	var tri_point: Array = [{"pos": Vector3(2.3, 10.0, 0.0), "state": int(st["thatch_triangle_foundation"]["state"]), "yaw": 90.0}]   # a corner pointing -x, 2 m into the square
	check(Rules._slab_overlaps(cfg, found, Vector3(0.0, 10.0, 0.0), 0.0, tri_point), "a triangle's corner reaching into the new slab is seen")


# R-BUILD-SNAP-ALL slice 3 (Dave 30 Dec 2026): pillars on wall tops and beam ends, fences on ceiling edges and at posts and wall ends, roofs on beams.
func _snap_all_3_checks(cfg: Dictionary) -> void:
	var st: Dictionary = cfg["structures"]
	var wall: int = int(st["wall_section"]["state"])
	var lone_wall: Array = [{"pos": Vector3(100.0, 10.0, 100.0), "state": wall, "yaw": 0.0}]
	var pillar_kit: String = str(st["wooden_pillar"]["kit"])
	var on_wall: Array = Rules.snap(cfg, pillar_kit, Vector3(101.1, 14.1, 100.1), 0, lone_wall)
	check(bool(on_wall[2]) and on_wall[0].is_equal_approx(Vector3(101.0, 14.0, 100.0)), "a pillar stands on a wall top's end (%s)" % str(on_wall))
	var beam: Array = [{"pos": Vector3(110.0, 12.0, 110.0), "state": int(st["log_beam_4m"]["state"]), "yaw": 0.0}]
	var on_beam: Array = Rules.snap(cfg, pillar_kit, Vector3(112.1, 12.3, 110.1), 0, beam)
	check(bool(on_beam[2]) and on_beam[0].is_equal_approx(Vector3(112.0, 12.0 + Rules.BEAM_TOP_M, 110.0)), "a pillar stands on a flat beam's end (%s)" % str(on_beam))
	var ground_aim: Array = Rules.snap(cfg, pillar_kit, Vector3(101.1, 10.0, 100.6), 0, lone_wall)
	check(not is_equal_approx(ground_aim[0].y, 14.0), "aimed at the ground, a pillar is never lifted onto the wall's top (%s)" % str(ground_aim))
	var ceiling: Array = [{"pos": Vector3(130.0, 12.0, 130.0), "state": int(st["floor_section"]["state"]), "yaw": 0.0}]
	var fence_edge: Array = Rules.snap(cfg, "thatch_fence_kit", Vector3(130.1, 12.1, 131.1), 0, ceiling)
	check(bool(fence_edge[2]) and fence_edge[0].is_equal_approx(Vector3(130.0, 12.0 + Rules.CEILING_TOP_M, 131.0)) and int(fence_edge[1]) == 0, "a fence stands on a ceiling's edge (%s)" % str(fence_edge))
	var post: Array = [{"pos": Vector3(160.0, 10.0, 160.0), "state": int(st["wooden_pillar"]["state"]), "yaw": 0.0}]
	var at_post: Array = Rules.snap(cfg, "thatch_fence_kit", Vector3(161.1, 10.0, 160.1), 0, post)
	check(is_equal_approx(at_post[0].x, 161.0) and is_equal_approx(at_post[0].z, 160.0) and int(at_post[1]) == 0, "a fence's end lines up at a post (%s)" % str(at_post))
	var on_end: Array = Rules.snap(cfg, "thatch_fence_kit", Vector3(102.1, 10.0, 100.1), 0, lone_wall)
	check(is_equal_approx(on_end[0].x, 102.0) and is_equal_approx(on_end[0].z, 100.0) and int(on_end[1]) == 0, "a fence goes on from a wall's end (%s)" % str(on_end))
	check(Rules.roof_connections(cfg, beam, Vector3(110.0, 12.0, 110.0)).size() == 2, "a flat beam's top gives a roof panel two cells to rest on")
	var long_beam: Array = [{"pos": Vector3(150.0, 12.0, 150.0), "state": int(st["log_beam_12m"]["state"]), "yaw": 0.0}]
	var far_end: Array = Rules.snap(cfg, pillar_kit, Vector3(156.1, 12.3, 150.1), 0, long_beam)
	check(bool(far_end[2]) and far_end[0].is_equal_approx(Vector3(156.0, 12.0 + Rules.BEAM_TOP_M, 150.0)), "a pillar stands on a 12 m beam's end, 6 m from its middle (%s)" % str(far_end))
	var under_deck: Array = Rules.snap(cfg, "thatch_fence_kit", Vector3(130.1, 10.0, 131.1), 0, ceiling)
	check(not is_equal_approx(under_deck[0].y, 12.0 + Rules.CEILING_TOP_M), "aimed at the ground under a ceiling's edge, a fence stays on the ground (%s)" % str(under_deck))
	var fenced: Array = lone_wall + [{"pos": Vector3(102.0, 10.0, 100.0), "state": int(st["thatch_fence"]["state"]), "yaw": 0.0}]
	var next_free: Array = Rules.snap(cfg, "thatch_fence_kit", Vector3(102.9, 10.0, 100.1), 0, fenced)
	check(not (is_equal_approx(next_free[0].x, 102.0) and is_equal_approx(next_free[0].z, 100.0)), "a wall end's taken fence spot is passed over (%s)" % str(next_free))
	var end_cell: Array = Rules.snap(cfg, "floor_section_kit", Vector3(155.0, 12.3, 151.0), 0, long_beam)
	check(bool(end_cell[2]) and end_cell[0].is_equal_approx(Vector3(155.0, 12.0 + Rules.BEAM_TOP_M, 151.0)), "a ceiling snaps beside a 12 m beam's end cell, and re-snaps there (%s)" % str(end_cell))
	var hung_post: Array = span + [{"pos": Vector3(100.0, 10.0 + top, 107.0), "state": ceiling, "yaw": 0.0}, {"pos": Vector3(101.0, 10.0 + top - 4.0, 108.0), "state": int(st["wooden_pillar"]["state"]), "yaw": 0.0}]
	var past_post: Array = Rules.snap(cfg, "floor_section_kit", Vector3(100.2, 10.0 + top, 109.2), 0, hung_post)
	check(not (bool(past_post[2]) and past_post[0].is_equal_approx(Vector3(100.0, 10.0 + top, 109.0))), "a pillar hung under the last cell does not open more cells (%s)" % str(past_post))
