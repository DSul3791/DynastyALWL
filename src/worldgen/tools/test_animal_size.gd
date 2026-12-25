extends SceneTree

# Every big animal has its own size (TODO G10 slice 5; plan fun-stuff/G10_S5_ANIMAL_SIZE_PLAN.md; trophies.json "size"): the size factor
# stays in 0.85..1.15 with most animals near 1; a wild adult of a size species gets one at spawn (health x factor), young and other kinds
# never; the animal row carries it as one int; a carcass's parts, head weight and words follow it, and it survives a restart; a player's
# own kill of a new biggest of its kind is told to all once and goes on the board's records; a spiked pit's kill counts for nothing.
#   godot --headless --path . --script res://src/worldgen/tools/test_animal_size.gd

const CarryRules := preload("res://src/shared/carry_rules.gd")
const AnimalsScript := preload("res://src/stream/server_animals.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Inventory := preload("res://src/shared/inventory.gd")
const AnimalView := preload("res://src/client/animal_view.gd")

const HERE := Vector3(0.0, 10.0, 0.0)

var failures: int = 0
var items
var said: Array = []


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func num(id: String) -> int:
	return items.table.number_of(id)


func make_server(dir: String):
	var it = ItemsScript.new()
	it.send_full = func(_p, _b): pass
	it.send_slots = func(_p, _b): pass
	it.send_world_items = func(_p, _a, _r): pass
	it.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	it.send_reject = func(_p, _r): pass
	it.send_notice = func(p, text): said.append([p, str(text)])
	it.game_seconds = func(): return 12.5 * 86400.0
	it.ground_height = func(_x, _z): return 10.0
	it.maker_name = func(p): return "Ann" if p == 1 else ("Bo" if p == 2 else "")
	it.setup(ItemTableScript.load_default(), dir)
	it.admin_mode_on = func(_p): return false
	it.peer_connected_hello(1, "animal-size-key-01")
	it.peer_connected_hello(2, "animal-size-key-02")
	it.report_position(1, HERE + Vector3(0.0, 0.0, 1.0))
	it.report_position(2, HERE + Vector3(0.8, 0.0, 1.0))
	it.vitals_of(1)["weight"] = 5000.0
	it.vitals_of(2)["weight"] = 5000.0
	return it


func cut(peer: int, id: int) -> void:
	var inv = items.inventory_of(peer)

	if inv.numbers.find(num("stone_knife")) < 0:
		items.give(peer, num("stone_knife"), 1)

	items.report_position(peer, items._items[id]["pos"] + Vector3(0.5, 0.0, 0.0))

	for n in 40:
		if not items._items.has(id):
			break

		items._last_process.clear()
		items._process_carcass(peer, inv, id, inv.numbers.find(num("stone_knife")))


func head_of(peer: int) -> Dictionary:
	var inv = items.inventory_of(peer)

	for slot in range(inv.slot_count - 1, -1, -1):   # the newest head is the last one added
		if inv.numbers[slot] == num("trophy_head"):
			return inv.inst_of(slot)

	return {}


func heard(text: String) -> int:
	return said.filter(func(s): return str(s[1]).contains(text)).size()


func _init() -> void:
	# 1. The size factor: always 0.85..1.15, mean near 1, a few big; the byte round trip.
	var rng := RandomNumberGenerator.new()
	rng.seed = 51
	var total: float = 0.0
	var low: float = 9.0
	var high: float = 0.0
	var bigs: int = 0

	for n in 2000:
		var f: float = CarryRules.size_factor(rng.randf(), rng.randf())
		total += f
		low = minf(low, f)
		high = maxf(high, f)
		bigs += 1 if f >= 1.10 else 0

	check(low >= 0.85 and high <= 1.15, "1a. the factor stays in 0.85..1.15 (%.3f..%.3f)" % [low, high])
	check(absf(total / 2000.0 - 1.0) <= 0.01, "1b. its mean is near 1 (%.4f)" % (total / 2000.0))
	check(bigs >= 80 and bigs <= 160, "1c. about 1 in 18 is big, 1.10 or more (%d of 2000)" % bigs)
	var worst: float = 0.0

	for b in 256:
		worst = maxf(worst, absf(CarryRules.size_of_byte(CarryRules.size_byte(CarryRules.size_of_byte(b))) - CarryRules.size_of_byte(b)))

	check(worst < 0.002 and absf(CarryRules.size_of_byte(CarryRules.size_byte(1.07)) - 1.07) < 0.002, "1d. the byte round trip is within 0.002")
	check(CarryRules.size_part_range(8, 12, 1.15) == Vector2i(9, 14) and CarryRules.size_part_range(1, 1, 0.85) == Vector2i(1, 1) and CarryRules.size_part_range(8, 12, 1.0) == Vector2i(8, 12), "1e. part ranges follow the size; a part is never scaled to none")

	# 2. Spawn: a wild adult deer gets a size and its health follows; young, other kinds and companions-made-by-spawn keep none.
	var a = AnimalsScript.new()
	a.ground_height = func(_x, _z): return 10.0
	a.setup()
	a.traits = false
	var deer: int = a.spawn("deer", 10.0, 10.0)
	var hp_before: float = float(a.animals[deer]["hp"])
	a.apply_size(deer)
	var f_deer: float = float(a.animals[deer].get("size", 0.0))
	check(f_deer >= 0.85 and f_deer <= 1.15 and is_equal_approx(float(a.animals[deer]["hp"]), hp_before * f_deer), "2a. a wild deer gets its size (%.3f) and its health x size" % f_deer)
	var fawn: int = a.spawn("deer", 12.0, 10.0)
	a.animals[fawn]["num"] = int(a.animals[fawn]["num"]) + AnimalsScript.YOUNG_NUM
	a.apply_size(fawn)
	var hare: int = a.spawn("rabbit", 14.0, 10.0)
	a.apply_size(hare)
	var stray: int = a.spawn("wolf", 16.0, 10.0)
	check(hare > 0 and not a.animals[fawn].has("size") and not a.animals[hare].has("size") and not a.animals[stray].has("size"), "2b. a young one, a small kind, and a spawn not made wild (a stray, a pup) keep no size")

	# 3. The row: one int after the fixed six, read back by the client; none for an animal with no size.
	var rows: Array = a.rows_near(Vector3(10.0, 10.0, 10.0), 50.0)
	var deer_row: Array = []
	var stray_row: Array = []

	for r in rows:
		if int(r[0]) == deer:
			deer_row = r
		elif int(r[0]) == stray:
			stray_row = r

	check(not deer_row.is_empty() and absf(AnimalView.size_of_row(deer_row) - f_deer) < 0.002, "3a. the deer's row carries its size (%.3f)" % (AnimalView.size_of_row(deer_row) if not deer_row.is_empty() else -1.0))
	check(not stray_row.is_empty() and AnimalView.size_of_row(stray_row) == 1.0, "3b. a row with no size reads 1")
	check(AnimalsScript.dead_body_of(a.animals[deer]).get("size", 0.0) == f_deer, "3c. the dead body keeps its size")

	# 4. Carcass: a big deer's parts and head follow its size; the head's words say big and its weight.
	var dir: String = "user://test_animal_size"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	items = make_server(dir)
	var big_c: int = items.make_carcass("deer", HERE + Vector3(3.0, 0.0, 0.0), 1, {"look": 5, "num": 2, "heading": 0.0, "size": 1.15})
	var small_c: int = items.make_carcass("deer", HERE + Vector3(-3.0, 0.0, 0.0), 2, {"look": 6, "num": 2, "heading": 0.0, "size": 0.85})
	check(is_equal_approx(float(items._items[big_c]["struct"].get("size", 0.0)), 1.15) and is_equal_approx(float(items._struct_extra(items._items[big_c]).get("size", 0.0)), 1.15), "4a. the carcass keeps the size and sends it to the client")
	var saved: Dictionary = items._save_copy(big_c)
	var kept: Variant = JSON.parse_string(str(saved.get("struct", {}).get("state_json", "{}")))
	check(typeof(kept) == TYPE_DICTIONARY and is_equal_approx(float(kept.get("size", 0.0)), 1.15), "4b. its size is in the saved row (restart)")
	cut(1, big_c)
	var head: Dictionary = head_of(1)
	check(int(head.get("g", 0)) == 6900 and int(head.get("kg", 0)) == 92 and int(head.get("big", 0)) == 1, "4c. the big deer's head weighs 6.9 kg and says 92 kg, big (%s)" % str(head))
	check(Inventory.trophy_words(head).begins_with("A big deer (92 kg)"), "4d. its words: %s" % Inventory.trophy_words(head))
	cut(2, small_c)
	var small_head: Dictionary = head_of(2)
	check(int(small_head.get("big", 0)) == 0 and int(small_head.get("kg", 0)) == 68 and Inventory.trophy_words(small_head).begins_with("A deer (68 kg)"), "4e. a small deer's head: no big, 68 kg (%s)" % Inventory.trophy_words(small_head))
	check(Inventory.trophy_words(Inventory.clean_inst(head)) == Inventory.trophy_words(head), "4f. the head's size words survive a clean (save and load)")

	# 5. Records: a player's own kill of the biggest deer is told once; a smaller one is not; a trap kill counts for nothing.
	said.clear()
	items.trophy_kill(1, "deer", {"size": 1.10})
	var told_to: Array = said.filter(func(s): return str(s[1]).contains("the biggest on the island")).map(func(s): return int(s[0]))
	told_to.sort()
	check(told_to == [1, 2] and int(items.trophies.big.get("deer", [0])[0]) == 88, "5a. the first sized deer kill (88 kg) is the biggest, told once to each player (told to %s)" % str(told_to))
	said.clear()
	items.trophy_kill(2, "deer", {"size": 0.9})
	check(heard("the biggest on the island") == 0 and int(items.trophies.big["deer"][0]) == 88, "5b. a smaller deer: no new record")
	var kills_before: int = int(items.trophies.kills.get("deer", {}).get("animal-size-key-02", 0))
	items.trophy_kill(2, "deer", {"size": 1.15, "trap": true})
	check(int(items.trophies.big["deer"][0]) == 88 and int(items.trophies.kills.get("deer", {}).get("animal-size-key-02", 0)) == kills_before, "5c. a spiked pit's kill sets no record and no kill count")
	items.trophy_kill(2, "rabbit", {"size": 1.15})
	check(not items.trophies.big.has("rabbit"), "5d. a kind that is no size species sets no size record")
	check(items.trophy_page().contains("The biggest game:") and items.trophy_page().contains(": 88 kg, Ann"), "5e. the board's records page has the biggest game")
	check(items.trophy_lines("hunt").contains(": 88 kg, Ann"), "5f. Cadoc's records line tells the biggest game too")
	var state: Dictionary = items.trophies.save_state()
	var again = preload("res://src/stream/server_trophies.gd").new()
	again.load_state(state)
	check(int(again.big.get("deer", [0])[0]) == 88 and int(state.get("version", 0)) == 1, "5g. the big list survives the save, still version 1")
	again.load_state({"version": 1, "fish": {}})
	check(again.big.is_empty(), "5h. an older save loads with no big list")

	print("test_animal_size: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
