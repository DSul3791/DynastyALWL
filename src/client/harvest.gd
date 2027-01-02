extends RefCounted

# Picking plants by hand on the client (Dave 2026-10-20): the "Press E to harvest" prompt, tapping E
# to pick the plant under the reticle, and holding E to repeat on what the reticle is on (R-CTRL-PICKUP-RETICLE, 12 Dec 2026). The server
# decides what a pick gives (data/items/drops.json); GatherRules says the same thing here so the
# prompt only offers what will work. Plants the server has picked bare are remembered locally for
# the same game time (REGROW_GAME_S).

const GatherRules := preload("res://src/shared/gather_rules.gd")

const Net := preload("res://src/stream/terrain_net.gd")
const Interact := preload("res://src/shared/interact_rules.gd")
const SWEEP_AFTER_S := 0.35         # E held this long starts repeating
const SWEEP_EVERY_S := 0.2          # then one step every 0.2 s (hold_e_step keeps the server's pace)
const REGROW_GAME_S := 3.0 * 86400.0
const RETRY_GAME_S := 72.0              # about 3 real seconds: a pick the server refused can be tried again
const CHUNK_M := 256.0
const PICK_GAP_MS := 150            # E picks by hand at most this often: the server's pace (80-100 ms) would refuse a faster one
const RESTORE_MS := 2000            # a refusal this soon after a pick answers that pick: its plant's prompt, or the branch hidden at once, comes back
var _pick_ms: int = -100000         # when the last hand pick went to the server
var _waiting: Dictionary = {}       # the last pick not yet answered: {"msec", "key"} for a plant, {"msec", "branch", "basis"} for a branch
var _swath_ms: int = -100000         # the last sickle or scythe swing sent (swath)

var _client
var _items
var _net
var _flora_by_id: Dictionary = {}
var _drops: Dictionary = {}
var _picked_until: Dictionary = {}   # "x,z,id" -> game seconds it is ready again
var _held_s: float = 0.0
var _sweep_left: float = 0.0
var _hint_left: float = 0.0


func setup(client, items, net) -> void:
	_client = client
	_items = items
	_net = net
	var flora_table: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/flora.json"))

	if typeof(flora_table) == TYPE_DICTIONARY:
		for entry in flora_table["entries"]:
			_flora_by_id[int(entry["id"])] = entry

	var drops: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/drops.json"))
	_drops = drops if typeof(drops) == TYPE_DICTIONARY else {}

	if _net is Object and (_net as Object).has_signal("reject_received"):
		_net.reject_received.connect(_on_reject)

	if _client.flora != null:
		_client.flora.fruit_cfg = _drops.get("fruit_tree", {})      # the trees whose drawn fruit follows the store
		_client.flora.set_fruiting((_drops.get("berry_yield", {}) as Dictionary).keys())      # the bushes drawn per season and bare once picked


# Called every frame. `e_down` is whether E is held now.
func update(delta: float, e_down: bool) -> void:
	if _items == null or _client.body == null:
		return

	_hint_left -= delta

	if _hint_left <= 0.0:
		_hint_left = 0.2
		_items.plant_hint = _hint()

	if not e_down:
		_held_s = 0.0
		_sweep_left = 0.0
		_items.sweep_reset()
		return

	_held_s += delta

	if _held_s < SWEEP_AFTER_S:
		return

	_sweep_left -= delta

	if _sweep_left <= 0.0:
		_sweep_left = SWEEP_EVERY_S

		if _items.hold_e_step():
			return   # held E repeats on what the reticle is on (R-CTRL-PICKUP-RETICLE)

		var id: int = _items.gather_target()   # else out from where the view meets the ground, or the feet, to 2 m (R-CTRL-GATHER-FROM-VIEW)

		if id != 0:
			_items.gather_pick(id)


# The nearest dead branch lying on the forest floor in reach (Dave 2026-10-22: loose sticks you can see are pickable); `view_only` keeps to those in view.
func _branch(radius: float, view_only: bool) -> Dictionary:
	if _client.grass == null:
		return {}

	var branch: Dictionary = _client.grass.branch_near(_client.body.global_position, radius)

	if branch.is_empty() or (view_only and not _items.in_view(branch["pos"])):
		return {}

	return branch


func _pick_branch(branch: Dictionary) -> void:
	if not _pick_due():
		return

	_items.note_hold_took()
	_net.inventory_action.rpc_id(1, Net.ACT_LITTER, 0, 0, 0, branch["pos"])
	_waiting = {"msec": _pick_ms, "branch": branch, "basis": _client.grass.branch_basis(branch["cell"], int(branch["at"])) if _client.grass.has_method("branch_basis") else PackedFloat32Array()}
	_client.grass.take_branch(branch["pos"], -1, [branch["cell"], branch["at"]])   # hidden now and when its cell is built again (protocol 160; the others are told by the server); a refusal puts it back (_on_reject)
	_items.clear_prompt()
	_hint_left = 0.0


# A hand pick may go now (PICK_GAP_MS since the last); the server then judges it from where the player stands this moment (send_position_now).
func _pick_due() -> bool:
	var now: int = Time.get_ticks_msec()

	if now - _pick_ms < PICK_GAP_MS:
		return false

	_pick_ms = now

	if _client.has_method("send_position_now"):
		_client.send_position_now()

	return true


# The server refused an action (net reject) within RESTORE_MS of a hand pick (silent-actions rows 1 and 6): it said why once (a notice); the plant
# offers its prompt again at once, and the branch hidden at the press is drawn again. A lost answer still frees the plant after RETRY_GAME_S.
func _on_reject(_reason: int) -> void:
	if _waiting.is_empty() or Time.get_ticks_msec() - int(_waiting["msec"]) > RESTORE_MS:
		_waiting = {}
		return

	if _waiting.has("key"):
		_picked_until.erase(_waiting["key"])
	elif _client.grass != null and _client.grass.has_method("show_branch"):
		var b: Dictionary = _waiting["branch"]
		_client.grass.show_branch(b["pos"], b["cell"], int(b["at"]), _waiting["basis"])

	_waiting = {}
	_hint_left = 0.0


# What E does now, so what the prompt offers (silent-actions row 2: the prompt offered the next plant while E acted on the one under the
# reticle): the plant the reticle is on, when it can be picked or needs a tool; else the fallen branch the reticle is on; else nothing.
# Never one beside it (R-CTRL-PICKUP-RETICLE).
func _target() -> Dictionary:
	var found: Array = _reticle_first(_candidates(Interact.reach_m(), true))

	if not found.is_empty() and _items.reticle_index([_aim_of(found[0])]) == 0 and not _is_nothing(found[0]):
		return {"plant": found[0]}

	var branch: Dictionary = _branch(Interact.reach_m(), true)

	if not branch.is_empty() and _items.reticle_index([branch["pos"]]) == 0:
		return {"branch": branch}

	return {}


# E tapped with no loose item under the reticle: the target _hint offered (_target), or say why not.
func tap() -> void:
	var target: Dictionary = _target()

	if target.has("plant"):
		var c: Dictionary = target["plant"]

		if c["ok"]:
			_pick(c)
		else:
			_items.show_notice("%s: %s" % [c["name"], c["reason"]])
			_items.refuse_cue("no_tool")
	elif target.has("branch"):
		_pick_branch(target["branch"])


func _pick(c: Dictionary) -> void:
	if not _pick_due():
		return

	_items.note_hold_took()
	_net.cut_flora.rpc_id(1, c["chunk"], c["id"])
	_waiting = {"msec": _pick_ms, "key": c["key"]}
	_client.sound.harvestfx.pick(_flora_by_id.get(int(c["id"]) >> 16, {}), c["pos"])
	if int(c.get("left", -1)) < 0:   # a fruit tree stays and is picked again and again: the count the server sends is what hides it
		_picked_until[c["key"]] = _client.game_clock.seconds + RETRY_GAME_S   # until the server's answer removes the plant
	_items.clear_prompt()
	_hint_left = 0.0


# One sickle or scythe swing (BugsList_Current.md entry 7; drops.json "swath"): every grass (swath grasses) and bush within the tool's radius of the player
# goes to the server in one cut_swath (protocol 131), which gathers the grasses, cuts the bushes down and reaps the ripe grain round the player itself;
# the ground grass in the circle lies down like trodden grass. Answers the radius (0 for a tool with no swath).
func swath(held_slot: int, tool_class: String) -> float:
	var cfg: Dictionary = _drops.get("swath", {})
	var radius: float = float((cfg.get("tool_" + tool_class, {}) as Dictionary).get("radius_m", 0.0))

	if radius <= 0.0 or _client.body == null:
		return 0.0

	var now: int = Time.get_ticks_msec()

	if now - _swath_ms < int((cfg.get("tool_" + tool_class, {}) as Dictionary).get("swing_ms", 0)):
		return 0.0   # the server takes one swing a swing_ms: a faster click would lay the grass down for nothing

	_swath_ms = now

	var grasses: Array = cfg.get("grasses", [])
	var plants: PackedInt32Array = PackedInt32Array()
	var first: Dictionary = {}

	for c in _candidates(radius, false):
		var row: Dictionary = _flora_by_id.get(int(c["id"]) >> 16, {})
		var kind: int = int((_client.flora._species.get(int(c["id"]) >> 16, {}) as Dictionary).get("kind", 0))

		if kind == 0 or not (kind == 1 or grasses.has(str(row.get("name", "")))):
			continue   # trees, berries' fruit trees, herbs and flowers are left alone

		plants.append_array(PackedInt32Array([c["chunk"].x, c["chunk"].y, int(c["id"])]))

		if first.is_empty():
			first = c

		if kind != 1:
			_picked_until[c["key"]] = _client.game_clock.seconds + RETRY_GAME_S   # until the server's answer removes it

	_net.cut_swath.rpc_id(1, held_slot, plants)

	if _client.grass != null:
		_client.grass.flatten(_client.body.global_position, radius)

	if not first.is_empty() and _client.sound != null:
		_client.sound.harvestfx.pick(_flora_by_id.get(int(first["id"]) >> 16, {}), first["pos"])

	_items.clear_prompt()
	_hint_left = 0.0
	return radius


# "Nothing to pick" (out of season, no yield) is not worth a prompt: only say why when a tool is missing.
func _is_nothing(c: Dictionary) -> bool:
	var why: String = str(c["reason"])   # Dave 2026-10-31: nothing to pick, out of season or picked bare means no prompt at all
	return why.begins_with("nothing to pick") or why == "not in season" or why == "nothing left to pick this season"


func _hint() -> String:
	var target: Dictionary = _target()   # the same plant or branch E acts on (tap)

	if target.has("branch"):
		_items.plant_point = target["branch"]["pos"] + Vector3(0.0, 0.2, 0.0)
		_items.plant_aimed = _items.aimed_at(_items.plant_point)
		return "Press E to gather"

	if not target.has("plant"):
		return ""

	# Dave 2026-10-21: only "Press E to gather", no name and no "hold E". A missing tool is told after the press (message and cue).
	# Dave 2026-10-22: the text shows only while looking straight at it within the prompt reach (plant_aimed); E still works without it.
	var c: Dictionary = target["plant"]
	_items.plant_point = _aim_of(c)
	_items.plant_aimed = _items.aimed_at(_items.plant_point)
	return _prompt_for(c)


# Whether the look-at line names a plant for what it gives ("Raspberries"): bushes and herbs yes; a tree is named for itself, never for its
# harvest (Dave 10 Nov 2026: an oak read "Tannin-rich bark"; an apple tree is not "Apple").
static func named_for_product(flora_row: Dictionary) -> bool:
	return str(flora_row.get("kind", "")) != "tree"


# What the look-at line says for a berry bush (Dave 2026-10-23): the product it gives ("Blackberries"); "" when it has been picked bare, and the
# caller shows the plant's own name. Whether it can be picked now is Inspect's second line (harvest_state_at).
func product_name_at(point: Vector3) -> String:
	var found: Array = _client.flora.instance_near(point, 1.3)

	if found.is_empty():
		return ""

	var id: int = int(found[1])
	var row: Dictionary = _flora_by_id.get(id >> 16, {})

	if not named_for_product(row):
		return ""

	var season: String = _season()
	var berry: Dictionary = GatherRules.harvest_row(_drops, str(row.get("name", "")))

	if berry.is_empty() or _client.flora.is_stripped(found[0], id):
		return ""

	var now_row: Dictionary = GatherRules.harvest_row(_drops, str(row.get("name", "")), season)   # a by-season bush (wild rose) names this season's product
	return _items.table.name_of(_items.table.number_of(str((berry if now_row.is_empty() else now_row)["item"])))


# Inspect's second line for a plant that gives a harvest (Dave 14 Dec 2026: "inspect is suppose to tell you if you can harvest a plant or not"):
# a berry bush, ground berry or fruit tree. "" for a plant with nothing to pick (an oak, a fern). Dave 19 Dec 2026: "should just say Ripe Cherries or
# Ripe Pears or Ripe apples. or unrippened if its too early": `product` is the fruit's item name; `unripe_now` a fruit tree in its unripe season.
const RIPE_LINE := "Ripe %s"
const UNRIPE_LINE := "Unripened %s"
const OUT_OF_SEASON_LINE := "Out of season"
const PICKED_LINE := "Picked: nothing left this season"
const OFF_SEASON_PICK_LINE := "Out of season: picks for %s"   # samphire, plantain (drops.json off_season): E still picks their plain rows


# `off_season_product`: the plain row's item name for a plant that picks out of season too ("" for the rest).
static func harvest_state(in_season_now: bool, left: int, product: String, unripe_now: bool = false, off_season_product: String = "") -> String:
	if not in_season_now and not unripe_now:
		if off_season_product == "":
			return OUT_OF_SEASON_LINE

		return PICKED_LINE if left == 0 else OFF_SEASON_PICK_LINE % off_season_product

	if left == 0:
		return PICKED_LINE

	return (UNRIPE_LINE if unripe_now else RIPE_LINE) % product


# `species`: the species Inspect named (the trunk's own when a trunk was hit); a different plant found near the point says nothing.
func harvest_state_at(point: Vector3, species: int = -1) -> String:
	var found: Array = _client.flora.instance_near(point, 1.3)

	if found.is_empty() or (species >= 0 and int(found[1]) >> 16 != species):
		return ""

	var chunk: Vector2i = found[0]
	var id: int = int(found[1])
	var row: Dictionary = _flora_by_id.get(id >> 16, {})
	var name: String = str(row.get("name", ""))
	var tree_cfg: Dictionary = (_drops.get("fruit_tree", {}) as Dictionary).get(name, {})
	var berry: Dictionary = GatherRules.harvest_row(_drops, name)

	if row.is_empty() or (berry.is_empty() and tree_cfg.is_empty()):
		return ""

	var season: String = _season()
	var now_row: Dictionary = GatherRules.harvest_row(_drops, name, season)
	var ripe: bool = GatherRules.in_season(row, season) and (berry.is_empty() or not now_row.is_empty())
	var unripe_now: bool = not ripe and str(tree_cfg.get("unripe", "")) != "" and GatherRules.unripe(row, season)
	var product_id: String = str((berry if now_row.is_empty() else now_row).get("item", ""))
	var product: String = _items.table.name_of(_items.table.number_of(product_id)) if _items != null and _items.table != null else product_id
	var left: int = -1   # -1: some left (a bush not picked bare)

	if not tree_cfg.is_empty():
		var held: Dictionary = _client.flora._chunks[chunk]["items"]
		var n: int = (held["ids"] as PackedInt32Array).find(id)
		var height: float = float(held["heights"][n]) if n >= 0 else 0.0
		left = maxi(GatherRules.fruit_max(tree_cfg, row, id, height) - int((_client.flora.fruit_taken.get(chunk, {}) as Dictionary).get(id, 0)), 0)
	elif _client.flora.is_stripped(chunk, id):
		left = 0

	var plain: Array = GatherRules.off_season_rows(row, _drops)
	var plain_id: String = str((plain[0] as Array)[0]) if not plain.is_empty() else ""
	var plain_name: String = _items.table.name_of(_items.table.number_of(plain_id)) if plain_id != "" and _items != null and _items.table != null else plain_id
	return harvest_state(ripe, left, product, unripe_now, plain_name)


func _season() -> String:
	return _client.season_here() if _client.has_method("season_here") else _client.game_clock.season()   # where the player stands (as the server reads it); starter-calendar: a test's stand-in client


# Berry bushes say what they are: ripe "Press E to pick", bare "Nothing left to pick this season", out of season "Not in season".
func _prompt_for(c: Dictionary) -> String:
	if not bool(c.get("berry", false)):
		return "Press E to gather"

	if c["ok"]:
		if int(c.get("left", -1)) > 0:
			return "Press E to pick %s (%d left)" % [_items.table.sentence_name(_items.table.number_of(str(c.get("item", "")))), int(c["left"])]

		return "Press E to pick"

	return "Not in season" if str(c["reason"]) == "not in season" else "Nothing left to pick this season"


# Plants and shrubs within `radius` of the player, nearest first, each with what picking it would do.
# The plants in reach with the one nearest the reticle (InventoryView.reticle_index on the spot the prompt is judged at, 0.6 m up) moved to the front;
# the rest stay nearest first. The prompt (_hint) and the tap read the same order, so E picks the plant the reticle is on, not the nearest beside it
# (Dave 21 Nov 2026).
const AIM_UP := Vector3(0.0, 0.6, 0.0)   # a plant is aimed at this far above its root, the spot _hint offers the E contest (plant_point)


# The spot a plant is aimed at. A fruit tree (Dave 21 Dec 2026: "I have to look at the bottom of the tree to get the press e to pick prompt")
# is aimed anywhere up its height: the point on its trunk line level with where the view crosses it, from AIM_UP up to its top.
func _aim_of(c: Dictionary) -> Vector3:
	if not _items.view_direction.is_valid():
		return c["pos"] + AIM_UP

	return aim_point(c["pos"], float(c.get("tall", 0.0)), _client.body.global_position + Vector3(0.0, 1.6, 0.0), _items.view_direction.call())


static func aim_point(root: Vector3, tall: float, eye: Vector3, forward: Vector3) -> Vector3:
	if tall <= AIM_UP.y:
		return root + AIM_UP

	var flat: float = Vector2(forward.x, forward.z).length()
	var y: float = eye.y if flat < 0.01 else eye.y + forward.y * Vector2(root.x - eye.x, root.z - eye.z).length() / flat
	return Vector3(root.x, clampf(y, root.y + AIM_UP.y, root.y + tall), root.z)


func _reticle_first(found: Array) -> Array:
	var points: Array = []

	for c in found:
		points.append(_aim_of(c))

	var aimed: int = _items.reticle_index(points)

	if aimed > 0:
		var looked_at: Dictionary = found[aimed]
		found.remove_at(aimed)
		found.push_front(looked_at)

	return found


func _candidates(radius: float, view_only: bool = false) -> Array:
	var here: Vector3 = _client.body.global_position
	var out: Array = []
	var chunks: Dictionary = {}

	for dx in [-radius, 0.0, radius]:
		for dz in [-radius, 0.0, radius]:
			chunks[Vector2i(int(floor((here.x + dx) / CHUNK_M)), int(floor((here.z + dz) / CHUNK_M)))] = true

	var season: String = _client.season_here() if _client.has_method("season_here") else _client.game_clock.season()   # where the player stands (as the server reads it); starter-calendar: a test's stand-in client
	var now_s: float = _client.game_clock.seconds
	var has_tool: Callable = func(tool_class: String) -> bool: return _items.has_tool_class(tool_class)
	var exists: Callable = func(item_id: String) -> bool: return _items.table.has_id(item_id)

	for chunk in chunks:
		if not _client.flora._chunks.has(chunk):
			continue

		var held: Dictionary = _client.flora._chunks[chunk]["items"]

		for n in range(held["ids"].size()):
			var p: Vector3 = held["positions"][n]
			var d: float = Vector2(p.x - here.x, p.z - here.z).length()

			if d > radius:
				continue

			var id: int = held["ids"][n]
			var species: Dictionary = _client.flora._species.get(id >> 16, {})
			var kind: int = int(species.get("kind", 0))

			if view_only and not _items.in_view(_aim_of({"pos": p, "tall": float(held["heights"][n]) if kind == 0 else 0.0})):   # a tree is in view where its aim spot is (looking up into it)
				continue

			var row: Dictionary = _flora_by_id.get(id >> 16, {})

			if kind == 0 and not (_drops.get("fruit_tree", {}) as Dictionary).has(str(row.get("name", ""))):
				continue   # only fruit trees (drops.json "fruit_tree") can be picked from the tree

			if row.is_empty():
				continue

			var key: String = "%d,%d,%d" % [chunk.x, chunk.y, id]
			var verdict: Dictionary
			var name: String = str(row.get("display", row.get("name", "plant")))

			# Picked plants say nothing at all until they bear again. A picked small plant is not drawn, so it is not there to pick or cut (Dave 1 Jan 2027).
			if float(_picked_until.get(key, -1.0)) > now_s or _client.flora.picked_gone(chunk, id):
				continue

			verdict = GatherRules.check(row, "shrub" if kind == 1 else "plant", _drops, season, has_tool, exists)
			var berry: bool = not GatherRules.harvest_row(_drops, str(row.get("name", ""))).is_empty()
			var left: int = -1
			var unripe_item: String = ""

			if kind == 0:
				# A fruit tree: what is left is the species store (the shared formula) less what the server says was taken; nothing left means no prompt.
				var cfg: Dictionary = (_drops.get("fruit_tree", {}) as Dictionary).get(str(row.get("name", "")), {})
				left = GatherRules.fruit_max(cfg, row, id, float(held["heights"][n])) - int((_client.flora.fruit_taken.get(chunk, {}) as Dictionary).get(id, 0))

				if GatherRules.unripe(row, season):
					unripe_item = str(cfg.get("unripe", ""))   # too early: the unripe fruit can be picked (server_items._gather_fruit_tree)

				if left <= 0 or not (GatherRules.in_season(row, season) or unripe_item != ""):
					continue

				if unripe_item != "":
					verdict = {"ok": true, "reason": ""}

			# A berry bush already picked this season stays standing, bare: it says so instead of offering a pick.
			if berry and verdict["ok"] and _client.flora.is_stripped(chunk, id):
				verdict = {"ok": false, "reason": "nothing left to pick this season"}

			out.append({"d": d, "pos": p, "chunk": chunk, "id": id, "key": key, "name": name, "ok": verdict["ok"], "reason": verdict["reason"], "berry": berry, "left": left, "tall": float(held["heights"][n]) if kind == 0 else 0.0, "item": unripe_item if unripe_item != "" else str(GatherRules.harvest_row(_drops, str(row.get("name", "")), season).get("item", ""))})

	out.sort_custom(func(a, b): return a["d"] < b["d"])
	return out
