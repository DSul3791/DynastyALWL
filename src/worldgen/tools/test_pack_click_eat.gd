extends SceneTree

# QA #43 (tester TINY, build 12155): in the pack, E ate the food under the mouse, but not after a left click had selected it. This drives the real
# window through the viewport, as the game does: the pointer onto the food, a left click, then E, routed by _unhandled_input to quick_key as
# terrain_client does. E must eat the hovered food, the clicked (selected) food under the pointer, and the selected food with the pointer away;
# with a chest or station open too, and food on a hotbar box (Dave 5 Dec 2026, R-INV-E-EATS-ANYWHERE).
#   godot --headless --path . --script res://src/worldgen/tools/test_pack_click_eat.gd

const InventoryViewScript := preload("res://src/client/inventory_view.gd")
const InventoryScript := preload("res://src/shared/inventory.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const RecipeTableScript := preload("res://src/shared/recipe_table.gd")
const CarryRules := preload("res://src/shared/carry_rules.gd")
const VitalsRules := preload("res://src/shared/vitals_rules.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const Bindings := preload("res://src/client/key_bindings.gd")

var failures: int = 0


class Rec:
	extends RefCounted
	var calls: Array = []

	func rpc_id(_peer, kind, a, b, _count, _at) -> void:
		calls.append([kind, a, b])


class NetStub:
	extends RefCounted
	var inventory_action: Rec = Rec.new()


# Stands for terrain_client._unhandled_input with the inventory up: every key press the GUI left goes to quick_key.
class KeyRouter:
	extends Node
	var view
	var seen: Array = []

	func _unhandled_input(event: InputEvent) -> void:
		if view != null and view.open and event is InputEventKey and event.pressed and not event.echo:
			seen.append(event.keycode)
			view.quick_key(event)


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _initialize() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_pack_click_eat_keys.json"))
	Bindings.use_path("user://test_pack_click_eat_keys.json")   # no saved file here: the default keys (E is Use), whatever this PC rebound
	var layer: CanvasLayer = CanvasLayer.new()
	root.add_child(layer)
	var world_root: Node3D = Node3D.new()
	root.add_child(world_root)
	await process_frame
	var view = InventoryViewScript.new()   # not in the tree (as test_inventory_open_cost): the window it builds is, under the layer
	var net = NetStub.new()
	view.net = net
	view.table = ItemTableScript.load_default()
	view.inventory = InventoryScript.pack(view.table)
	view.recipes = RecipeTableScript.load_default(view.table)
	view._layer = layer
	view._root = world_root
	view._player_position = func() -> Vector3: return Vector3.ZERO
	view._ground_below = func(_at: Vector3) -> float: return 0.0
	view._carry_cfg = CarryRules.load_config()
	view._vitals_cfg = VitalsRules.load_config()
	var food: int = view.table.number_of("raspberries")
	var inv = view.inventory
	var slot: int = inv.slot_count - 1   # a backpack slot, not a hotbar key
	inv.numbers[slot] = food
	inv.counts[slot] = 5
	var router: KeyRouter = KeyRouter.new()
	router.view = view
	root.add_child(router)
	view._build_panel()
	view.toggle()
	view._recipe_part.finish_now()
	await _frames(3)
	root.notification(Viewport.NOTIFICATION_VP_MOUSE_ENTER)   # headless has no real pointer: without this the viewport never tracks what is under it
	check(view.open and slot < view._buttons.size(), "the window is open with the food's slot (%d of %d)" % [slot, view._buttons.size()])
	var box: Control = view._buttons[slot]
	var at: Vector2 = box.get_global_transform_with_canvas() * (box.size * 0.5)
	if failures > 0:
		quit(1)   # no window or no slot: nothing below can run
		return

	print("food slot %d at %s, size %s, visible %s, viewport %s" % [slot, str(at), str(box.size), str(box.is_visible_in_tree()), str(root.get_visible_rect())])

	# 1. Hover and E: one bite (this always worked).
	await _move(at)
	var over: Control = root.gui_get_hovered_control()
	print("under the pointer: %s" % (over.get_class() + " " + str(over.get_path()) if over != null else "nothing"))
	check(view._hover == slot, "the pointer on the food hovers its slot (hover %d)" % view._hover)
	await _key(KEY_E)
	check(_ate(net, slot), "hover + E eats it (%s; keys seen %s)" % [str(net.inventory_action.calls), str(router.seen)])
	_reset(view, net, router)

	# 2. Left click on it (selects it), the pointer stays: E eats it.
	await _click(at)
	_say(view, "after the click")
	check(view._selected == slot and view._hover == slot, "a left click selects the food and the pointer still hovers it (selected %d, hover %d)" % [view._selected, view._hover])
	await _key(KEY_E)
	check(_ate(net, slot), "click + E eats it (%s; keys seen %s)" % [str(net.inventory_action.calls), str(router.seen)])
	_reset(view, net, router)

	# 3. Still selected, the pointer moved off the slots: E eats the selected food.
	view._selected = slot
	await _move(Vector2(2.0, 2.0))
	_say(view, "pointer away")
	check(view._hover == -1 and view.hotbar_hover == -1, "the pointer is off every slot, so E has only the selection to go on")
	await _key(KEY_E)
	check(_ate(net, slot), "selected + E with the pointer away eats it (%s; keys seen %s)" % [str(net.inventory_action.calls), str(router.seen)])

	_reset(view, net, router)

	# 4. Dave 5 Dec 2026 (R-INV-E-EATS-ANYWHERE): "E wont eat if you are in an inventory. it should work anywhere." A chest or station screen
	# open (chest_mode, the same flag for both): E on the pack food under the pointer, or selected, still eats it.
	view.chest_mode = true
	view._selected = -1
	await _move(at)
	view._chest_hover = [false, slot]
	await _key(KEY_E)
	check(_ate(net, slot), "with a chest or station open, hover + E eats the pack food (%s)" % str(net.inventory_action.calls))
	_reset(view, net, router)
	await _move(Vector2(2.0, 2.0))
	view._chest_hover = []
	view._selected = slot
	await _key(KEY_E)
	check(_ate(net, slot), "with a chest or station open, selected + E eats it (%s)" % str(net.inventory_action.calls))
	_reset(view, net, router)

	# The pointer on a container's own slot: E eats the selected pack food, and with nothing selected sends nothing (never eats out of the container).
	view._chest_hover = [true, 0]
	await _key(KEY_E)
	check(_ate(net, slot), "with the pointer on a container slot, E still eats the selected pack food (%s)" % str(net.inventory_action.calls))
	_reset(view, net, router)
	view._selected = -1
	await _key(KEY_E)
	check(net.inventory_action.calls.is_empty(), "nothing selected, the pointer on a container slot: E sends nothing (%s)" % str(net.inventory_action.calls))
	_reset(view, net, router)

	# Dave 10 Dec 2026: with a container open the pack's own keys still work: S on the pack slot under the pointer splits it.
	await _move(at)
	view._chest_hover = [false, slot]
	await _key(KEY_S)
	check(net.inventory_action.calls.has([Net.ACT_SPLIT, slot, 0]), "with a container open, hover + S splits the pack stack (%s)" % str(net.inventory_action.calls))
	_reset(view, net, router)
	await _move(Vector2(2.0, 2.0))   # the pointer off the pack again: the hotbar checks below hover a box alone
	view._selected = -1
	view._chest_hover = []
	view.chest_mode = false
	_reset(view, net, router)

	# 5. A hotbar box: food on it is eaten by E (it used to go to the pack); anything else still goes to the pack.
	inv.numbers[2] = food
	inv.counts[2] = 3
	inv.numbers[3] = view.table.number_of("stone")
	inv.counts[3] = 2
	view.hotbar_hover = 2
	await _key(KEY_E)
	check(_ate(net, 2), "E on a hotbar box of food eats it (%s)" % str(net.inventory_action.calls))
	_reset(view, net, router)
	view.hotbar_hover = 3
	await _key(KEY_E)
	check(not net.inventory_action.calls.is_empty() and net.inventory_action.calls[0][0] == Net.ACT_MOVE and net.inventory_action.calls[0][1] == 3, "E on a hotbar box of stones moves them to the pack (%s)" % str(net.inventory_action.calls))
	view.hotbar_hover = -1
	_reset(view, net, router)

	# 6. E over a recipe in the crafting list crafts it while the window is open (client audit finding 2, BUG-025).
	view.admin_craft = true   # free craft: the recipe can be made whatever the pack holds
	view._selected = -1
	view._hover = -1
	view._hover_recipe = int(view.recipes.numbers()[0])
	await _key(KEY_E)
	check(not net.inventory_action.calls.is_empty() and net.inventory_action.calls[0][0] == Net.ACT_CRAFT_QUEUE and net.inventory_action.calls[0][1] == view._hover_recipe, "E over a recipe crafts it (%s)" % str(net.inventory_action.calls))
	view._hover_recipe = 0
	view.admin_craft = false
	_reset(view, net, router)

	# 7. Death moves the body: the open window closes (client audit, death).
	if view._prompt == null:
		view._prompt = Label.new()   # the HUD line the death message goes to (not built in this test)
		layer.add_child(view._prompt)

	view._on_died("fell", Vector3.ZERO)
	check(not view.screen_open(), "after death no screen is left open")

	if view.open:
		view.toggle()

	# 8. QA #187: a water container in the pack with room shows the fill prompt at open water once thirst is full (terrain_client "drink").
	var jug_inv = InventoryScript.pack(view.table)
	view.inventory = jug_inv
	check(not view.pack_container_has_room(), "no water container in the pack: nothing to fill")
	jug_inv.numbers[5] = view.table.number_of("clay_jug")
	jug_inv.counts[5] = 1
	check(view.pack_container_has_room(), "an empty Clay jug in the pack has room")
	jug_inv.wear[5] = int(view.table.entry("clay_jug").get("capacity_ml", 0))
	check(not view.pack_container_has_room(), "a full Clay jug has no room")

	view.free()
	print("pack click eat: %d failures" % failures)
	quit(1 if failures > 0 else 0)


func _say(view, when: String) -> void:
	var focus: Control = root.gui_get_focus_owner()
	var over: Control = root.gui_get_hovered_control()
	print("%s: hover %d, selected %d, hotbar hover %d, focus %s, under the pointer %s" % [when, view._hover, view._selected, view.hotbar_hover, focus.get_class() + " " + str(focus.name) if focus != null else "none", over.get_class() + " " + str(over.get_path()) if over != null else "nothing"])


func _ate(net, slot: int) -> bool:
	return net.inventory_action.calls.has([Net.ACT_EAT, slot, 0])


func _reset(view, net, router) -> void:
	net.inventory_action.calls.clear()
	router.seen.clear()
	view._eat_hold_slot = -1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _move(at: Vector2) -> void:
	var motion: InputEventMouseMotion = InputEventMouseMotion.new()
	motion.position = at
	motion.global_position = at
	root.push_input(motion, true)
	await _frames(2)


func _click(at: Vector2) -> void:
	for down in [true, false]:
		var press: InputEventMouseButton = InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.position = at
		press.global_position = at
		press.pressed = down
		press.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		root.push_input(press, true)
		await _frames(2)


func _key(code: Key) -> void:
	for down in [true, false]:
		var key: InputEventKey = InputEventKey.new()
		key.keycode = code
		key.physical_keycode = code
		key.pressed = down
		root.push_input(key)
		await _frames(1)
