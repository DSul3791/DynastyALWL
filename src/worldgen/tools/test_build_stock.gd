extends SceneTree

# Building stock (Dave 2 Nov 2026: heavy stock stacked beside the site; Dave 10 Nov 2026: the hammer pulls from all around; Dave 18 Nov 2026: "blue
# prints should not autocomplete on placement. they should only get supplies added to them when they are hit with a hammer"): placing a blueprint
# always sets down a site and takes nothing; a hammer hit on the site takes what it still needs from the pack first, then loose stacks and the
# builder's own containers within site_gather_m (12 m) times the hammer's reach, so a stone wall (12 blocks of 25 kg) can be carried over in trips
# and stacked beside the site.
#   godot --headless --path . --script res://src/worldgen/tools/test_build_stock.gd

const HeldTool := preload("res://src/worldgen/tools/held_tool.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Net := preload("res://src/stream/terrain_net.gd")

var failures: int = 0
var items
var said: Array = []


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _give(id: String, count: int) -> void:
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of(id), 0, count, Vector3.ZERO)


func _have(id: String) -> int:
	return items.inventory_of(1).count_of(items.table.number_of(id))


func _on_ground(id: String) -> int:
	var n: int = 0

	for k in items._items:
		var it: Dictionary = items._items[k]

		if not it.has("struct") and not it.has("tree") and int(it.get("number", 0)) == items.table.number_of(id):
			n += int(it["count"])

	return n


func _last_clay(clay_n: int) -> int:
	var last: int = 0

	for k in items._items:
		if int(items._items[k].get("number", 0)) == clay_n and not items._items[k].has("struct"):
			last = maxi(last, int(k))

	return last


func _walls() -> int:
	var n: int = 0

	for k in items._items:
		if items._items[k].has("struct") and str(items._items[k]["struct"]["kind"]) == "stone_wall" and not items._items[k]["struct"].has("site"):   # a blueprint site is not a wall yet
			n += 1

	return n


func _init() -> void:
	var dir: String = "user://test_build_stock"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.ground_height = func(_x, _z): return 10.0
	items.send_notice = func(_p, text): said.append(text)
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "buildstockkey1")
	var here: Vector3 = Vector3(300.0, 10.0, 300.0)
	items.report_position(1, here)
	var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json"))
	var wall: Dictionary = parsed["blueprints"]["stone_wall"]
	# B4 (15 Dec 2026): the Sturdy wall also takes Planks and Copper nails. This test is about where blocks and mortar come from, so its wall takes only those two.
	wall["cost"] = (wall["cost"] as Array).filter(func(c): return str(c[0]) in ["cut_stone_block", "mortar"])
	items._blueprints[int(wall["number"])]["cost"] = wall["cost"]
	var blocks: int = 0
	var mortar: int = 0

	for need in wall["cost"]:
		if str(need[0]) == "cut_stone_block":
			blocks = int(need[1])
		elif str(need[0]) == "mortar":
			mortar = int(need[1])

	check(blocks > 0 and mortar > 0, "the stone wall blueprint costs blocks and mortar")
	_give("stone_hammer", 1)
	_give("mortar", mortar)

	# Blocks stacked 2 m away, none in the pack: placing sets down a site and takes nothing; a hammer hit puts the wall up and uses the stack.
	check(items.drop_in_world(items.table.number_of("cut_stone_block"), blocks, here + Vector3(2.0, 0.0, 0.0)), "blocks laid on the ground")
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(wall["number"]), 0, 0, here + Vector3(0.0, 0.0, 3.0))
	var first: int = _site_at(here + Vector3(0.0, 0.0, 3.0))
	check(first != 0 and _walls() == 0 and _on_ground("cut_stone_block") == blocks and _have("mortar") == mortar, "placing with every material to hand sets down a site and takes nothing (Dave 18 Nov 2026)")
	HeldTool.hit_site(items, first)
	check(_walls() == 1, "a hammer hit builds the wall from the ground stack")
	check(_on_ground("cut_stone_block") == 0, "the ground blocks were used")
	check(_have("mortar") == 0, "the mortar came out of the pack")

	# Half in the pack, half on the ground: both are used, the pack first (_gather_site). The builder walks to a new site (placing has a 6 m reach).
	var site2: Vector3 = here + Vector3(16.0, 0.0, 0.0)
	items.report_position(1, site2)
	_give("mortar", mortar)
	_give("cut_stone_block", blocks / 2)
	items.drop_in_world(items.table.number_of("cut_stone_block"), blocks - blocks / 2 + 2, site2 + Vector3(-2.0, 0.0, 0.0))
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(wall["number"]), 0, 0, site2 + Vector3(0.0, 0.0, 3.0))
	HeldTool.hit_site(items, _site_at(site2 + Vector3(0.0, 0.0, 3.0)))
	check(_walls() == 2, "a wall from pack and ground")
	check(_have("cut_stone_block") == 0 and _on_ground("cut_stone_block") == 2, "the pack's blocks went first, then only what was missing off the stack (%d left on the ground)" % _on_ground("cut_stone_block"))
	items._ground_take(items.table.number_of("cut_stone_block"), 2, site2, 4.0)   # cleared away: the checks below count every block on the ground

	# Stock too far away: placing sets down a site and takes nothing (the hammer gather on it is _check_site_gather).
	items.inventory_of(1).remove(items.table.number_of("cut_stone_block"), _have("cut_stone_block"))
	_give("mortar", mortar)
	var site3: Vector3 = here + Vector3(-16.0, 0.0, 0.0)
	items.report_position(1, site3)
	items.drop_in_world(items.table.number_of("cut_stone_block"), blocks, site3 + Vector3(-20.0, 0.0, 0.0))
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(wall["number"]), 0, 0, site3 + Vector3(0.0, 0.0, 3.0))
	check(_walls() == 2 and _site_at(site3 + Vector3(0.0, 0.0, 3.0)) != 0, "blocks 20 m away: the wall is only a site")
	check(_on_ground("cut_stone_block") == blocks and _have("mortar") == mortar, "setting down the site takes nothing")

	# A friend lands the last hammer blow: the one who laid the blueprint gets the "placed" goal count too (friends building together, 22 Nov 2026).
	var credit_site: int = _site_at(site3 + Vector3(0.0, 0.0, 3.0))
	items.peer_connected_hello(2, "buildstockkey2")
	items.report_position(2, site3)
	var placed_key: String = items._goal_count_key("placed", "stone_wall")
	var before_owner: int = int(items._goal_state_of(1)["goal_counts"].get(placed_key, 0))
	var site_copy: Dictionary = items._items[credit_site].duplicate(true)
	items._finish_site(2, credit_site)
	check(int(items._goal_state_of(1)["goal_counts"].get(placed_key, 0)) == before_owner + 1 and int(items._goal_state_of(2)["goal_counts"].get(placed_key, 0)) == 1, "a friend finishing the site: the owner counts it as placed, and so does the friend")
	items._items[credit_site] = site_copy   # back to a site for the gather checks below
	items.peer_left(2)

	_check_site_gather(blocks, mortar, site3)
	_check_group_stock(blocks, mortar, int(wall["number"]), here + Vector3(0.0, 0.0, 40.0))
	_check_spend_lowest(here + Vector3(0.0, 0.0, 120.0))   # before the refund check, which swaps the real nails group for a stand-in and erases it
	_check_group_refund()
	_check_chest_build(blocks, mortar, int(wall["number"]), here + Vector3(0.0, 0.0, -60.0))

	print("test_build_stock: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)



func _site_at(at: Vector3) -> int:
	for k in items._items:
		var it: Dictionary = items._items[k]

		if it.has("struct") and it["struct"].has("site") and (it["pos"] as Vector3).distance_to(at) < 1.0:
			return int(k)

	return 0


# The hammer in Repair mode on a blueprint site (Dave 10 Nov 2026, craft from containers built in): it pulls what the site still needs from within
# building_wear.json site_gather_m (12 m) times the swing hammer's reach (building_wear.json hammer_reach_x) of the builder, the pack first, then the ground and the builder's own containers nearest first; never more than
# it needs, never from a stranger's chest; one line says what came and what is missing.
func _check_site_gather(blocks: int, mortar: int, site3: Vector3) -> void:
	var half: int = floori(float(blocks) / 2.0)
	var site: int = _site_at(site3 + Vector3(0.0, 0.0, 3.0))
	check(site != 0, "the wall placed with its blocks 20 m away is a blue site")

	if site == 0:
		return

	check(float(items._wear_cfg.get("site_gather_m", 0.0)) == 12.0, "the gather reach is 12 m, from the json")
	# Hit from beyond reach: the line names the blueprint, not a repair (lane A robot run 25 Nov 2026), and nothing goes in.
	var stood: Vector3 = items._peer_pos[1]
	items.report_position(1, items._items[site]["pos"] + Vector3(9.0, 0.0, 0.0))   # past site_hit_m + 1 m + half the piece (R-BUILD-BLUEPRINT-AIM)
	said.clear()
	items.action(1, Net.ACT_REPAIR_STRUCT, site, HeldTool.slot_of(items, "hammer") + 1, 0, Vector3.ZERO)
	check(said == ["Too far to build that. Walk up to the blueprint."] and (items._site_of(items._items[site])["have"] as Dictionary).is_empty(), "a blueprint hit from 9 m away says to walk up to it (%s)" % str(said))
	items.report_position(1, stood)
	var block_n: int = items.table.number_of("cut_stone_block")
	# The 20 m stack is out of reach: nothing comes, and the line says what is missing.
	items.inventory_of(1).remove(items.table.number_of("mortar"), _have("mortar"))
	said.clear()
	items.action(1, Net.ACT_REPAIR_STRUCT, site, HeldTool.slot_of(items, "hammer") + 1, 0, Vector3.ZERO)
	var reach_m: int = int(round(12.0 * items._hammer_x(1, HeldTool.slot_of(items, "hammer"))))   # 12 m times the swing hammer's reach (stone, tier 2: x1.25, 15 m)
	check(reach_m < 20 and _on_ground("cut_stone_block") == blocks and said.size() == 1 and str(said[0]).begins_with("Nothing within %d m" % reach_m), "stock 20 m away is not taken (%s)" % str(said))
	# Half the blocks 8 m away on the ground, a few in the pack, the mortar in the builder's own chest 6 m away, more mortar in a stranger's chest.
	items.drop_in_world(block_n, half, site3 + Vector3(8.0, 0.0, 0.0))
	_give("cut_stone_block", 2)
	var own: int = items.dev_place("chest@%s,%s,0" % [str(site3.x - 6.0), str(site3.z)])
	items._items[own]["struct"]["owner"] = str(items._peer_key[1])
	var stranger: int = items.dev_place("chest@%s,%s,0" % [str(site3.x), str(site3.z - 5.0)])
	items._items[stranger]["struct"]["owner"] = "someoneelse99"
	var own_box = items._chests[int(items._items[own]["struct"]["uid"])]
	var stranger_box = items._chests[int(items._items[stranger]["struct"]["uid"])]
	own_box.add(items.table.number_of("mortar"), mortar + 3)
	stranger_box.add(items.table.number_of("mortar"), mortar)
	said.clear()
	items.action(1, Net.ACT_REPAIR_STRUCT, site, HeldTool.slot_of(items, "hammer") + 1, 0, Vector3.ZERO)
	var have: Dictionary = items._site_of(items._items[site])["have"]
	check(int(have.get("cut_stone_block", 0)) == 2 + half, "the pack's 2 blocks and the 8 m stack went in (%s)" % str(have))
	check(_have("cut_stone_block") == 0 and _on_ground("cut_stone_block") == blocks, "the pack first, then the near stack; the 20 m stack untouched")
	check(int(have.get("mortar", 0)) == mortar and own_box.count_of(items.table.number_of("mortar")) == 3, "only the mortar it needs, from the builder's own chest")
	check(stranger_box.count_of(items.table.number_of("mortar")) == mortar, "a stranger's chest is never used")
	check(said.size() == 1 and str(said[0]).begins_with("Pulled ") and not str(said[0]).contains("Still needed"), "one line: what came; what is still missing shows on the blueprint's list, not in a sentence (R-BUILD-BLUEPRINT-AIM) (%s)" % str(said))
	# The rest carried to within reach: the next hit finishes it.
	items.drop_in_world(block_n, blocks, site3 + Vector3(-3.0, 0.0, 2.0))
	said.clear()
	items.action(1, Net.ACT_REPAIR_STRUCT, site, HeldTool.slot_of(items, "hammer") + 1, 0, Vector3.ZERO)
	check(items._items.has(site) and not items._items[site]["struct"].has("site"), "with nothing missing the wall is built")
	check(said.size() == 1 and str(said[0]).ends_with("Built."), "and the line says so (%s)" % str(said))
	check(_on_ground("cut_stone_block") == blocks + blocks - (blocks - 2 - half), "only what was missing came off the new stack (%d on the ground)" % _on_ground("cut_stone_block"))


# A group cost (Jamie 10 Nov 2026: Bronze nails and Bronze hinges fill any blueprint asking for nails or hinges, through wood_species.json
# ingredient_groups) is filled by any member: from the ground stock beside the builder and on a blueprint site's deposit, as from the pack. A stand-in
# group here: clay fills mortar.
func _check_group_stock(blocks: int, mortar: int, wall_number: int, spot: Vector3) -> void:
	var mortar_n: int = items.table.number_of("mortar")
	var clay_n: int = items.table.number_of("clay")
	items.table._groups[mortar_n] = PackedInt32Array([mortar_n, clay_n])
	var block_n: int = items.table.number_of("cut_stone_block")
	var inv = items.inventory_of(1)
	inv.remove(block_n, inv.count_of(block_n))
	inv.remove(mortar_n, inv.count_of(mortar_n))
	inv.remove(clay_n, inv.count_of(clay_n))
	var walls_before: int = _walls()
	items.report_position(1, spot)
	_give("cut_stone_block", blocks)
	items.drop_in_world(clay_n, mortar, spot + Vector3(2.0, 0.0, 0.0))
	items.action(1, Net.ACT_PLACE_BLUEPRINT, wall_number, 0, 0, spot + Vector3(0.0, 0.0, 3.0))
	HeldTool.hit_site(items, _site_at(spot + Vector3(0.0, 0.0, 3.0)))
	check(_walls() == walls_before + 1 and _on_ground("clay") == 0, "clay on the ground fills the wall's mortar on a hammer hit (a group member on the ground)")
	# A site that needs mortar takes clay from the pack and from the ground on a hammer hit.
	var site_spot: Vector3 = spot + Vector3(12.0, 0.0, 0.0)
	items.report_position(1, site_spot)
	_give("cut_stone_block", blocks)
	said.clear()
	items.action(1, Net.ACT_PLACE_BLUEPRINT, wall_number, 0, 0, site_spot + Vector3(0.0, 0.0, 3.0))
	var site: int = _site_at(site_spot + Vector3(0.0, 0.0, 3.0))
	check(site != 0, "the wall is set down as a site (%s)" % str(said))

	if site == 0:
		return

	var view: Array = items._site_view(1, items._items[site])
	# A world sync works out each player's on-hand counts once for all the sites near them (server load test 23 Nov 2026): the same list, and
	# nothing kept after the sync, so a later change is counted.
	items._site_memo = {}
	var memo_first: Array = items._site_view(1, items._items[site])
	var memo_again: Array = items._site_view(1, items._items[site])
	items._site_memo = null
	check(memo_first == view and memo_again == view, "during a sync the site's list is the same as outside it (%s, %s)" % [str(memo_first), str(view)])
	items.drop_in_world(clay_n, 2, site_spot + Vector3(1.0, 0.0, 1.0))   # loose stock beside the builder, found through the sync's cells
	var walked: Array = items._site_view(1, items._items[site])
	items._site_memo = {}
	items._file_site_cells(false)
	var celled: Array = items._site_view(1, items._items[site])
	items._site_memo = null
	items._site_cells = {}
	check(celled.any(func(row): return str(row[0]) == "mortar" and int(row[2]) >= 2), "the clay beside the builder counts as mortar on hand through the cells (%s)" % str(celled))
	check(not walked.is_empty() and celled == walked, "the sync's cells find the same stock as a walk over every record (%s, %s)" % [str(celled), str(walked)])
	items._take_from(_last_clay(clay_n), 2)
	items._sync_world_items()
	check(items._site_memo == null, "the sync drops its on-hand counts when it ends")
	_give("clay", 1)
	items.drop_in_world(clay_n, mortar - 1, site_spot + Vector3(-2.0, 0.0, 0.0))
	var view_after: Array = items._site_view(1, items._items[site])
	var on_hand: int = 0

	for row in view_after:
		on_hand += int(row[2]) if str(row[0]) == "mortar" else 0

	check(not view.is_empty() and on_hand == mortar, "the site's list counts clay in the pack and on the ground as mortar on hand (%d)" % on_hand)
	HeldTool.hit_site(items, site)
	check(items._items.has(site) and not items._items[site]["struct"].has("site"), "the hammer hit takes the clay and the wall is built")
	check(inv.count_of(clay_n) == 0 and _on_ground("clay") == 0, "all the clay went in")
	items.table._groups.erase(mortar_n)


# A group cost gives back its lowest member (coordinator 10 Nov 2026: a wall built with Bronze nails must not give back iron Nails), since which member
# was paid in is not recorded: the lowest tier, then material, then value; a full tie keeps the group's own id (plain logs for any log).
func _check_group_refund() -> void:
	var t = items.table
	check(items._refund_number(t.number_of("knife")) == t.number_of("stone_knife"), "a knife cost gives back the stone knife (tier 1)")
	check(items._refund_number(t.number_of("wooden_block")) == t.number_of("wooden_block"), "a wooden block cost gives back a wooden block (no longer a group, 15 Nov 2026)")
	check(items._refund_number(t.number_of("log")) == t.number_of("log"), "a log cost still gives back plain logs")
	check(items._refund_number(t.number_of("mortar")) == t.number_of("mortar"), "a cost that is no group gives back itself")
	# A stand-in pair like Nails and Bronze nails: the bronze member ranks below one with no material.
	var nails_n: int = t.number_of("nails")
	var bronze_n: int = t.number_of("bronze_ingot")
	t._groups[nails_n] = PackedInt32Array([nails_n, bronze_n])
	var bronze_entry: Dictionary = t.entry("bronze_ingot")
	var had_material: bool = bronze_entry.has("material")
	bronze_entry["material"] = "bronze"   # stands in for Bronze nails' material (the stand-in has none of its own)
	check(items._refund_number(nails_n) == bronze_n, "a bronze member is given back before a member with no material")
	var inv = items.inventory_of(1)
	inv.remove(bronze_n, inv.count_of(bronze_n))
	inv.remove(nails_n, inv.count_of(nails_n))
	check(items._refund_blueprint(1, inv, {"cost": [["nails", 4]]}, true) and inv.count_of(bronze_n) == 4 and inv.count_of(nails_n) == 0, "a taken-down piece gives back the lowest member")
	inv.remove(bronze_n, 4)
	items._refund_entry(1, [0, 2, [[nails_n, 3]]])
	check(inv.count_of(bronze_n) == 6 and inv.count_of(nails_n) == 0, "a cancelled craft gives back the lowest member too")
	inv.remove(bronze_n, 6)
	t._groups.erase(nails_n)

	if not had_material:
		bronze_entry.erase("material")


# A group cost spends its lowest member first, by the ranking the refund gives back (DEVTEST-01: iron Nails were spent before Bronze nails, then a taken-down
# piece gave Bronze nails back). Real bronze_nails group (bronze or better): Bronze nails (material bronze) rank below Iron nails. Within each source a site gather draws on (the
# pack: Inventory.remove_fill; the ground: _ground_take and _spend_sorted; a chest: its remove_fill) the lowest goes first; the gather order of the sources
# is the pack, then the ground and the builder's containers nearest first (_gather_site).
func _check_spend_lowest(spot: Vector3) -> void:
	var t = items.table
	var nails_n: int = t.number_of("nails")   # Iron nails
	var bronze_n: int = t.number_of("bronze_nails")   # the group key every building's nails cost names: bronze or better (Dave 21 Nov 2026)
	var inv = items.inventory_of(1)
	check(t.group_members(bronze_n).has(nails_n) and t.spend_order(bronze_n)[0] == bronze_n and items._refund_number(bronze_n) == bronze_n, "the real bronze-or-better nails group ranks Bronze nails lowest, and the refund agrees")
	check(not t.group_members(nails_n).has(bronze_n) and t.group_members(nails_n).has(t.number_of("steel_nails")), "an iron nails need takes iron or steel, never bronze")
	items.report_position(1, spot)
	inv.remove(nails_n, inv.count_of(nails_n))
	inv.remove(bronze_n, inv.count_of(bronze_n))

	# Pack only (plain units, as a site gather takes them): 3 iron and 2 bronze, a take of 4 takes the 2 bronze first, then 2 iron.
	inv.add(nails_n, 3)
	inv.add(bronze_n, 2)
	inv.remove_fill(bronze_n, 4, [], true)
	check(inv.count_of(bronze_n) == 0 and inv.count_of(nails_n) == 1, "pack: 4 nails take both Bronze nails first, then 2 iron (%d bronze, %d iron left)" % [inv.count_of(bronze_n), inv.count_of(nails_n)])
	inv.add(bronze_n, 3)
	inv.remove_fill(bronze_n, 2, [], true)
	check(inv.count_of(bronze_n) == 1 and inv.count_of(nails_n) == 1, "pack: the lowest alone covers a take of 2 (%d bronze, %d iron left)" % [inv.count_of(bronze_n), inv.count_of(nails_n)])
	inv.remove_fill(nails_n, 1, [], true)
	check(inv.count_of(bronze_n) == 1 and inv.count_of(nails_n) == 0, "an iron nails take (nails) spends iron and leaves the bronze")
	inv.remove_fill(bronze_n, 1, [], true)
	check(inv.count_of(bronze_n) == 0, "the last bronze nail is spent when it is all there is")
	check(not inv.remove_fill(bronze_n, 1), "nothing left: a group take is refused with no change")
	inv.add(bronze_n, 1)
	inv.add(nails_n, 1)
	check(not inv.remove_fill(bronze_n, 3) and inv.count_of(bronze_n) == 1 and inv.count_of(nails_n) == 1, "a total that is too small refuses and changes nothing")
	inv.remove(bronze_n, 1)
	inv.remove(nails_n, 1)

	# A ground stack nearer than the lowest one: the lowest still goes first (iron 1 m away, bronze 3 m away, a take of 3 takes both bronze and 1 iron).
	items.drop_in_world(nails_n, 5, spot + Vector3(1.0, 0.0, 0.0))
	items.drop_in_world(bronze_n, 2, spot + Vector3(3.0, 0.0, 0.0))
	items._ground_take(bronze_n, 3, spot, items.BUILD_STOCK_M)
	check(_on_ground("bronze_nails") == 0 and _on_ground("nails") == 4, "on the ground the lowest member goes first, not the nearest (%d iron, %d bronze left)" % [_on_ground("nails"), _on_ground("bronze_nails")])
	check(items._ground_take(bronze_n, 9, spot, items.BUILD_STOCK_M) == 4 and _on_ground("nails") == 0, "a take of more than lies there takes what is there")
	items.drop_in_world(nails_n, 3, spot + Vector3(1.0, 0.0, 0.0))
	items.drop_in_world(bronze_n, 2, spot + Vector3(3.0, 0.0, 0.0))
	items._ground_take(bronze_n, 3, spot, items.BUILD_STOCK_M)
	check(_on_ground("bronze_nails") == 0 and _on_ground("nails") == 2, "a repair take (_ground_take) spends the lowest first too (%d iron, %d bronze left)" % [_on_ground("nails"), _on_ground("bronze_nails")])
	items._ground_take(bronze_n, 9, spot, items.BUILD_STOCK_M)

	# A chest: 3 iron and 2 bronze, a take of 3 (as a site gather takes from a container).
	var chest: int = items.dev_place("chest@%s,%s,0" % [str(spot.x + 9.0), str(spot.z)])
	items._items[chest]["struct"]["owner"] = str(items._peer_key[1])
	var box = items._chests[int(items._items[chest]["struct"]["uid"])]
	box.add(nails_n, 3)
	box.add(bronze_n, 2)
	box.remove_fill(bronze_n, 3, [], true)
	check(box.count_of(bronze_n) == 0 and box.count_of(nails_n) == 2, "a chest: the bronze first, then iron (%d bronze, %d iron left)" % [box.count_of(bronze_n), box.count_of(nails_n)])
	box.remove(nails_n, box.count_of(nails_n))

	# A blueprint site's gather (hammer repair mode): iron 2 m away, bronze 8 m away, the barrel needs 8 nails: all 6 bronze first, then 2 iron.
	var barrel: int = int(JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json"))["blueprints"]["wooden_barrel"]["number"])
	var site_spot: Vector3 = spot + Vector3(0.0, 0.0, -40.0)
	items.report_position(1, site_spot)
	_give("steel_chisel", 1)   # the Barrel needs a Bronze chisel or better on the hand bar (Dave 18 Nov 2026)
	items.action(1, Net.ACT_PLACE_BLUEPRINT, barrel, 0, 0, site_spot + Vector3(0.0, 0.0, 3.0))
	var site: int = _site_at(site_spot + Vector3(0.0, 0.0, 3.0))
	check(site != 0, "a barrel with nothing to hand is set down as a site")

	if site != 0:
		items.drop_in_world(nails_n, 6, site_spot + Vector3(2.0, 0.0, 0.0))
		items.drop_in_world(bronze_n, 6, site_spot + Vector3(8.0, 0.0, 0.0))
		items.action(1, Net.ACT_REPAIR_STRUCT, site, HeldTool.slot_of(items, "hammer") + 1, 0, Vector3.ZERO)
		var have: Dictionary = items._site_of(items._items[site])["have"]
		check(int(have.get("bronze_nails", 0)) == 8 and _on_ground("bronze_nails") == 0 and _on_ground("nails") == 4, "a site gather takes the lowest first from the ground (%d iron, %d bronze left; site %s)" % [_on_ground("nails"), _on_ground("bronze_nails"), str(have)])


# A site gather draws on the pack, loose stacks and the builder's own containers within site_gather_m (12 m) that are not kept out (CraftStock.owner_ok),
# never a stranger's chest; placing takes nothing from any of them (Dave 18 Nov 2026).
func _check_chest_build(blocks: int, mortar: int, wall_number: int, spot: Vector3) -> void:
	var inv = items.inventory_of(1)
	var block_n: int = items.table.number_of("cut_stone_block")
	var mortar_n: int = items.table.number_of("mortar")
	inv.remove(block_n, inv.count_of(block_n))
	inv.remove(mortar_n, inv.count_of(mortar_n))
	items.report_position(1, spot)
	var own: int = items.dev_place("chest@%s,%s,0" % [str(spot.x + 7.0), str(spot.z)])
	items._items[own]["struct"]["owner"] = str(items._peer_key[1])
	var own_box = items._chests[int(items._items[own]["struct"]["uid"])]
	own_box.add(mortar_n, mortar)
	var stranger: int = items.dev_place("chest@%s,%s,0" % [str(spot.x - 7.0), str(spot.z)])
	items._items[stranger]["struct"]["owner"] = "someoneelse99"
	var stranger_box = items._chests[int(items._items[stranger]["struct"]["uid"])]
	stranger_box.add(block_n, blocks)
	var walls_before: int = _walls()
	items.action(1, Net.ACT_PLACE_BLUEPRINT, wall_number, 0, 0, spot + Vector3(0.0, 0.0, 3.0))
	check(_walls() == walls_before and _site_at(spot + Vector3(0.0, 0.0, 3.0)) != 0, "the wall is set down as a site")
	check(stranger_box.count_of(block_n) == blocks and own_box.count_of(mortar_n) == mortar, "setting down a site takes nothing from either chest")
	# Blocks lying 9 m away and the mortar in the builder's own chest (10.6 m): one hammer hit builds the wall; the stranger's blocks (10.6 m) are never used.
	var spot2: Vector3 = spot + Vector3(0.0, 0.0, -8.0)
	items.report_position(1, spot2)
	items.drop_in_world(block_n, blocks, spot2 + Vector3(0.0, 0.0, -9.0))
	items.action(1, Net.ACT_PLACE_BLUEPRINT, wall_number, 0, 0, spot2 + Vector3(0.0, 0.0, -3.0))
	check(_walls() == walls_before and own_box.count_of(mortar_n) == mortar, "placed, the second wall is a site too, and nothing is taken")
	HeldTool.hit_site(items, _site_at(spot2 + Vector3(0.0, 0.0, -3.0)))
	check(_walls() == walls_before + 1, "a hammer hit builds it from blocks 9 m away and mortar in the builder's own chest")
	check(own_box.count_of(mortar_n) == 0 and stranger_box.count_of(block_n) == blocks, "the mortar came out of the builder's chest; the stranger's blocks are untouched")
	var far_blocks: int = 0

	for k in items._items:
		var it: Dictionary = items._items[k]
		far_blocks += int(it["count"]) if not it.has("struct") and int(it.get("number", 0)) == block_n and (it["pos"] as Vector3).distance_to(spot2) < 10.0 else 0

	check(far_blocks == 0, "the blocks 9 m away were used")
