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
const HarvestScript := preload("res://src/client/harvest.gd")
const Net := preload("res://src/stream/terrain_net.gd")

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
	check(items.hand_reach_ok(feet, Vector3(3.4, 8.0, 0.0)), "a plant 3.4 m away and 2 m down a slope counts (the old 3D rule refused it: %.2f m)" % feet.distance_to(Vector3(3.4, 8.0, 0.0)))
	check(items.hand_reach_ok(feet, Vector3(1.0, 8.0, 0.0)), "a plant 1 m away and 2 m below (off a boulder or bank) counts, as before")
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

	# The same through terrain_server _pick_flora (E on one plant): one answer a press, never two rejects or a second text.
	var host = load("res://scenes/terrain_server/terrain_server.gd").new()
	var fake: FakeFlora = FakeFlora.new()
	var herb_id: int = (int(items._flora_by_name[herb]["id"]) << 16) | 5
	fake.placer._by_id[herb_id >> 16] = {"kind": 2, "name": herb}
	fake.plant_id = herb_id
	fake.plant_at = Vector3(51.0, 10.0, 50.0)
	host.flora = fake
	host.items = items
	host.net = FakeNet.new()
	items.report_position(1, Vector3(50.0, 10.0, 50.0))
	clear_heard()
	check(not host._pick_flora(1, Vector2i(0, 0), herb_id), "E on %s out of season gives nothing" % herb)
	check(said == ["Out of season."] and rejects.size() == 1, "one press: one text, one reject (%s, %d)" % [str(said), rejects.size()])
	items._last_gather.clear()
	host._pick_flora(1, Vector2i(0, 0), herb_id)
	check(said.size() == 1 and rejects.size() == 2, "a second press within 3 s: no new text and one more reject, not 'Nothing to pick there.' (%s, %d)" % [str(said), rejects.size()])
	clear_heard()
	check(not host._pick_flora(1, Vector2i(0, 0), herb_id + 1), "an id the server does not hold gives nothing")
	check(said == ["Someone took it."] and rejects.size() == 1, "a plant gone from the server's lists: 'Someone took it.' (%s)" % str(said))
	host.free()
	items.season_now = func(): return "summer"
	items.report_position(1, feet)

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
	var taken: Array = []
	items.send_taken = func(_p, kind, points, _days): taken.append([kind, points])
	var sticks: int = inv.count_of(items.table.number_of("stick"))
	items._pick_litter(1, inv, Vector3(-1.0, 10.0, -1.0))
	check(inv.count_of(items.table.number_of("stick")) == sticks + 1 and rejects.is_empty(), "a branch in reach gives a stick")
	items._last_gather.clear()
	items._pick_litter(1, inv, Vector3(-1.0, 10.0, -1.0))
	check(said == ["Someone took it."] and rejects.size() == 1, "the same branch again: 'Someone took it.' (%s)" % str(said))
	check(taken.size() == 1 and int(taken[0][0]) == items.TAKEN_BRANCH, "and it is told taken again, so the branch the reject drew is hidden again (%s)" % str(taken))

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

	# 7. Row 2: the prompt and E mean the same plant. Row 1 and 6: a refusal shows the plant's prompt, or the hidden branch, again.
	var v2 = ViewScript.new()
	v2._player_position = func(): return Vector3.ZERO
	v2._prompt = Label.new()
	var look: Array = [Vector3(0.0, 0.0, 1.0)]
	v2.view_direction = func(): return look[0]
	var h: TestHarvest = TestHarvest.new()
	var client: FakeClient = FakeClient.new()
	var hnet: HarvestNet = HarvestNet.new()
	h._client = client
	h._items = v2
	h._net = hnet
	var bare: Dictionary = {"d": 2.0, "pos": Vector3(0.0, 0.0, 2.0), "chunk": Vector2i(0, 0), "id": 101, "key": "0,0,101", "name": "Sorrel", "ok": false, "reason": "nothing left to pick this season", "berry": false, "left": -1, "tall": 0.0, "item": ""}
	var ripe: Dictionary = {"d": 1.8, "pos": Vector3(1.5, 0.0, 1.0), "chunk": Vector2i(0, 0), "id": 102, "key": "0,0,102", "name": "Thatch grass", "ok": true, "reason": "", "berry": false, "left": -1, "tall": 0.0, "item": ""}
	h.plants = [ripe, bare]
	look[0] = (bare["pos"] + HarvestScript.AIM_UP - Vector3(0.0, 1.6, 0.0)).normalized()
	check(h._hint() == "", "the reticle on a bare plant with a ripe one beside: no prompt (it offered the ripe one) (%s)" % h._hint())
	h.tap()
	check(hnet.cut_flora.calls.is_empty(), "and E picks nothing beside it (%s)" % str(hnet.cut_flora.calls))
	look[0] = (ripe["pos"] + HarvestScript.AIM_UP - Vector3(0.0, 1.6, 0.0)).normalized()
	check(h._hint() == "Press E to gather", "the reticle on the ripe plant: its prompt")
	h.tap()
	check(hnet.cut_flora.calls == [[Vector2i(0, 0), 102]] and client.sent == 1, "E picks that plant, after sending where the player stands (%s, %d)" % [str(hnet.cut_flora.calls), client.sent])
	h.tap()
	check(hnet.cut_flora.calls.size() == 1, "a second E within %d ms sends nothing (the server would refuse it)" % HarvestScript.PICK_GAP_MS)
	check(h._picked_until.has("0,0,102"), "the picked plant waits for the server's answer (no prompt)")
	h._on_reject(3)
	check(not h._picked_until.has("0,0,102"), "a refusal offers it again at once")
	h.plants = []
	h.branch_row = {"pos": Vector3(0.0, 0.0, 1.5), "d": 1.5, "cell": Vector2i(0, 0), "at": 3}
	look[0] = (Vector3(0.0, 0.0, 1.5) - Vector3(0.0, 1.6, 0.0)).normalized()
	h._pick_ms = -100000
	check(h._hint() == "Press E to gather", "the reticle on a fallen branch: its prompt")
	h.tap()
	check(hnet.inventory_action.calls.size() == 1 and int(hnet.inventory_action.calls[0][0]) == Net.ACT_LITTER and client.grass.took == 1, "E asks for the branch and hides it at once")
	h._on_reject(3)
	check(client.grass.shown.size() == 1 and (client.grass.shown[0][3] as PackedFloat32Array).size() == 9, "a refusal draws that branch again (%s)" % str(client.grass.shown))
	h._pick_ms = -100000
	h.tap()
	h._waiting["msec"] = Time.get_ticks_msec() - HarvestScript.RESTORE_MS - 100
	h._on_reject(3)
	check(client.grass.shown.size() == 1, "a refusal long after the pick is not that pick's: the branch stays hidden")
	v2.free()

	print("%d failures" % failures)
	quit(1 if failures > 0 else 0)


class TestHarvest:
	extends "res://src/client/harvest.gd"
	var plants: Array = []
	var branch_row: Dictionary = {}

	func _candidates(_radius: float, _view_only: bool = false) -> Array:
		return plants.duplicate()

	func _branch(_radius: float, _view_only: bool) -> Dictionary:
		return branch_row


class FakeBody:
	var global_position: Vector3 = Vector3.ZERO


class FakeClock:
	var seconds: float = 1000.0


class FakePickSound:
	func pick(_row, _at) -> void:
		pass


class FakeSound:
	var harvestfx: FakePickSound = FakePickSound.new()


class FakeGrass:
	var took: int = 0
	var shown: Array = []

	func branch_basis(_cell: Vector2i, _at: int) -> PackedFloat32Array:
		return PackedFloat32Array([1, 0, 0, 0, 1, 0, 0, 0, 1])

	func take_branch(_at: Vector3, _day: int = -1, _drawn: Array = []) -> void:
		took += 1

	func show_branch(at_point: Vector3, cell: Vector2i, at: int, saved: PackedFloat32Array) -> void:
		shown.append([at_point, cell, at, saved])


class FakeClient:
	var body: FakeBody = FakeBody.new()
	var game_clock: FakeClock = FakeClock.new()
	var sound: FakeSound = FakeSound.new()
	var grass: FakeGrass = FakeGrass.new()
	var sent: int = 0

	func send_position_now() -> void:
		sent += 1


class Calls:
	var calls: Array = []

	func rpc_id(_peer, a = null, b = null, _c = null, _d = null, _e = null) -> void:
		calls.append([a, b])


class HarvestNet:
	var cut_flora: Calls = Calls.new()
	var inventory_action: Calls = Calls.new()


class FakePlacer:
	var chunk_m: float = 256.0
	var _by_id: Dictionary = {}

	func normalize(chunk: Vector2i) -> Vector2i:
		return chunk


class FakeFlora:
	var placer: FakePlacer = FakePlacer.new()
	var plant_id: int = 0
	var plant_at: Vector3 = Vector3.ZERO

	func items_of(_chunk: Vector2i) -> Dictionary:
		return {"ids": PackedInt32Array([plant_id]), "positions": PackedVector3Array([plant_at]), "heights": PackedFloat32Array([0.5])}

	func cut(_chunk: Vector2i, _id: int) -> bool:
		return false


class FakeRpc:
	func rpc(_a = null, _b = null, _c = null) -> void:
		pass


class FakeNet:
	var flora_cut: FakeRpc = FakeRpc.new()
	var flora_stripped: FakeRpc = FakeRpc.new()
	var flora_fruit: FakeRpc = FakeRpc.new()
