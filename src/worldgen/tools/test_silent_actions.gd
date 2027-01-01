extends SceneTree

# "I press the key and nothing happens" (audit/SILENT_ACTIONS_1JAN.md rows 1-6; Dave 1 Jan 2027: "I expect to always be able to pick grass if
# its there and visible and it should just disappear if I pick it"). Every refused hand pick answers once with a short reason and a reject (the
# client then shows the plant or branch again); the server stays the judge of reach: the slack covers lag only, never far away or through a
# wall. E on a piece has 0.5 m slack. With nothing aimed, a waterskin in hand drinks before an unaimed wall, and E never works an unaimed fire.
#   godot --headless --path . --script res://src/worldgen/tools/test_silent_actions.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const ViewScript := preload("res://src/client/inventory_view.gd")
const Interact := preload("res://src/shared/interact_rules.gd")
const GatherRules := preload("res://src/shared/gather_rules.gd")

var failures: int = 0
var items
var said: Array = []
var rejects: Array = []


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func add_struct(kind: String, at: Vector3, yaw: float = 0.0) -> int:
	var id: int = items._next_id
	items._items[id] = {"number": 0, "count": 1, "pos": at, "left": 1.0e9, "struct": {"kind": kind, "yaw": yaw}}
	items._next_id += 1
	items._grid_add(id, items._items[id])
	return id


func clear_heard() -> void:
	said.clear()
	rejects.clear()
	items._refusal_said.clear()
	items._last_gather.clear()


func _init() -> void:
	var dir: String = "user://test_silent_actions"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, text): said.append(text)
	items.send_reject = func(_p, reason): rejects.append(reason)
	items.ground_height = func(_x, _z): return 10.0
	items.game_seconds = func(): return 5000000.0
	items.season_now = func(): return "summer"
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "silent-actions-key-01")
	var feet: Vector3 = Vector3(0.0, 10.0, 0.0)
	items.report_position(1, feet)
	items.gather_pace_ms = 0

	# 1. Reach for a hand pick: the client's reach plus HAND_SLACK_M, on the flat and on a slope; never farther.
	var edge: float = Interact.reach_m() + items.HAND_SLACK_M
	check(items.hand_reach_ok(feet, Vector3(edge - 0.1, 10.0, 0.0)), "a plant just inside the reach and its lag slack counts (%.1f m)" % (edge - 0.1))
	check(not items.hand_reach_ok(feet, Vector3(edge + 0.1, 10.0, 0.0)), "a plant past the slack is far (%.1f m)" % (edge + 0.1))
	check(items.hand_reach_ok(feet, Vector3(2.5, 8.0, 0.0)), "a plant 2.5 m away and 2 m down a slope counts (the old 3D rule refused it: %.2f m)" % feet.distance_to(Vector3(2.5, 8.0, 0.0)))
	check(not items.hand_reach_ok(feet, Vector3(1.0, 6.0, 0.0)), "a plant 4 m below the feet is not in reach")
	check(not items.hand_reach_ok(feet, Vector3(1.0, 14.0, 0.0)), "a plant 4 m above the feet is not in reach")

	# 2. Through a wall: refused, with its own words; a fence between is reached over.
	var wall: int = add_struct("stone_wall", Vector3(1.5, 10.0, 0.0), 90.0)   # turned across the line from the player to +x
	check(items.structure_blocks_step(0.0, 0.0, 3.0, 0.0), "the wall stands across the line (the grid knows it)")
	check(items.wall_between(feet, Vector3(3.0, 10.0, 0.0)), "the wall is between the player and a plant behind it")
	check(not items.hand_reach_ok(feet, Vector3(3.0, 10.0, 0.0)), "a plant behind the wall is not in reach")
	check(items.hand_reach_ok(feet, Vector3(-2.0, 10.0, 0.0)), "a plant on the player's side is in reach")
	items._items.erase(wall)
	add_struct("wood_fence", Vector3(1.5, 10.0, 5.0), 90.0)
	check(not items.wall_between(Vector3(0.0, 10.0, 5.0), Vector3(3.0, 10.0, 5.0)), "a fence between does not stop a hand")
	add_struct("stone_wall", Vector3(1.5, 10.0, 0.0), 90.0)

	# 3. gather(): every refusal answers: words once, a reject every time.
	clear_heard()
	check(not items.gather(1, "flax", "plant", "0,0,77", 77, Vector3(edge + 1.0, 10.0, 0.0)), "a far plant gives nothing")
	check(said == ["Too far away: step closer."] and rejects.size() == 1, "a far pick says so once and rejects (%s, %d)" % [str(said), rejects.size()])
	check(not items.gather(1, "flax", "plant", "0,0,77", 77, Vector3(edge + 1.0, 10.0, 0.0)), "a second far pick gives nothing")
	check(said.size() == 1 and rejects.size() == 2, "the second far pick within 3 s adds no words, but rejects again (%s, %d)" % [str(said), rejects.size()])
	clear_heard()
	check(not items.gather(1, "flax", "plant", "0,0,78", 78, Vector3(3.0, 10.0, 0.0)), "a plant behind the wall gives nothing")
	check(said == ["Something is in the way."] and rejects.size() == 1, "through a wall: 'Something is in the way.' (%s)" % str(said))
	clear_heard()
	check(items.gather(1, "flax", "plant", "0,0,79", 79, Vector3(-2.0, 10.0, 0.0)), "flax in reach is picked")
	check(not items.gather(1, "flax", "plant", "0,0,79", 79, Vector3(-2.0, 10.0, 0.0)), "the same plant again gives nothing")
	check(said.has("Nothing left on it.") and rejects.size() >= 1, "a picked plant says 'Nothing left on it.' (%s)" % str(said))
	clear_heard()
	items.season_now = func(): return "winter"
	var herb: String = ""

	for sp in items._flora_by_name:   # one that takes the plain path (not a berry or harvest plant, not a fruit tree) and does not pick in winter
		var row: Dictionary = items._flora_by_name[sp]
		var seasons: Array = row.get("season", ["all"])

		if not GatherRules.harvest_row(items._drops, str(sp)).is_empty() or (items._drops.get("fruit_tree", {}) as Dictionary).has(sp) or seasons.has("all") or seasons.has("winter") \
				or (row.get("yields", []) as Array).is_empty() or GatherRules.picks_all_year(row, items._drops.get("by_species", {}).get(sp, items._drops.get("by_kind", {}).get("plant", []))):
			continue

		herb = str(sp)
		break

	check(herb != "", "a herb that does not pick in winter is found")
	check(not items.gather(1, herb, "plant", "0,0,80", 80, Vector3(-2.0, 10.0, 1.0)), "%s out of season gives nothing" % herb)
	check(said.has("Out of season.") and rejects.size() >= 1, "out of season says so (%s)" % str(said))
	items.season_now = func(): return "summer"

	# A swath swing answers nothing per plant (swath_swing speaks for the swing).
	clear_heard()
	items.swath_mult = 1.0
	items.gather(1, "flax", "plant", "0,0,81", 81, Vector3(edge + 1.0, 10.0, 0.0))
	check(said.is_empty() and rejects.is_empty(), "a swath's far plant: no words, no reject (%s, %d)" % [str(said), rejects.size()])
	items.swath_mult = 0.0

	# 4. A fallen branch (_pick_litter): far, through a wall, taken: each answers.
	var inv = items.inventory_of(1)
	clear_heard()
	items._pick_litter(1, inv, Vector3(edge + 1.0, 10.0, -3.0))
	check(said == ["Too far away: step closer."] and rejects.size() == 1, "a far branch says so and rejects (%s)" % str(said))
	clear_heard()
	items._pick_litter(1, inv, Vector3(3.0, 10.0, 0.0))
	check(said == ["Something is in the way."] and rejects.size() == 1, "a branch behind the wall says so (%s)" % str(said))
	clear_heard()
	var sticks: int = inv.count_of(items.table.number_of("stick"))
	items._pick_litter(1, inv, Vector3(-1.0, 10.0, -1.0))
	check(inv.count_of(items.table.number_of("stick")) == sticks + 1 and rejects.is_empty(), "a branch in reach gives a stick")
	items._last_gather.clear()
	items._pick_litter(1, inv, Vector3(-1.0, 10.0, -1.0))
	check(said == ["Someone took it."] and rejects.size() == 1, "the same branch again: 'Someone took it.' (%s)" % str(said))

	# 5. E on a piece: 0.5 m slack over use_reach_m for lag; past it, "Too far away".
	var lamp: int = add_struct("wall_torch", Vector3(-3.3, 10.0, 6.0))
	items.report_position(1, Vector3(0.0, 10.0, 6.0))
	clear_heard()
	items._use_struct(1, inv, lamp)
	check(not said.has("Too far away: step closer."), "a wall torch 3.3 m away (a lagged position) is in reach (%s)" % str(said))
	items.report_position(1, Vector3(0.5, 10.0, 6.0))
	clear_heard()
	items._use_struct(1, inv, lamp)
	check(said == ["Too far away: step closer."] and rejects.size() == 1, "at 3.8 m: 'Too far away' (%s)" % str(said))

	# 6. The order of choice for E on the client (current_interaction).
	var view = ViewScript.new()
	view._player_position = func(): return Vector3.ZERO
	var facing: Array = [Vector3(0.0, 0.0, 1.0)]
	view.view_direction = func(): return facing[0]
	var fire_at: Vector3 = Vector3(2.5, 0.3, 0.0)
	var wall_at: Vector3 = Vector3(-2.0, 1.0, 0.0)
	var skin: Array = [true]
	view.register_interactable("fire", 20, func(): return {"kind": "fire", "point": fire_at, "prompt": "Press E to put the fire out", "tap": func(): pass})
	view.register_interactable("structure", 30, func(): return {"kind": "structure", "point": wall_at, "prompt": "Hold E to take it down", "tap": func(): pass})
	view.register_interactable("drink_held", 36, func(): return {"prompt": "Press E to drink", "tap": func(): pass, "held": true} if skin[0] else {})
	facing[0] = Vector3(0.0, 0.0, 1.0)   # at nothing
	check(str(view.current_interaction().get("prompt", "")) == "Press E to drink", "a waterskin in hand, nothing aimed: E drinks (%s)" % str(view.current_interaction().get("prompt", "")))
	facing[0] = (wall_at - Vector3(0.0, 1.6, 0.0)).normalized()
	check(str(view.current_interaction().get("kind", "")) == "structure", "aimed at the wall: the wall, though a waterskin is in hand")
	facing[0] = (fire_at - Vector3(0.0, 1.6, 0.0)).normalized()
	check(str(view.current_interaction().get("kind", "")) == "fire", "aimed at the fire: the fire")
	skin[0] = false
	facing[0] = Vector3(0.0, 0.0, 1.0)
	check(str(view.current_interaction().get("kind", "")) == "structure", "no waterskin, nothing aimed: the nearest piece as before, never the fire")
	view._interactables = view._interactables.filter(func(e): return str(e["name"]) != "structure")
	check(view.current_interaction().is_empty(), "only an unaimed fire near: E does nothing (it never puts a campfire out by accident)")
	view.free()

	print("%d failures" % failures)
	quit(1 if failures > 0 else 0)
