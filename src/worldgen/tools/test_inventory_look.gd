extends SceneTree

# The inventory window's shared helpers (inventory_look.gd; the frame, plates and cards are art_kit.gd's, tested in test_art_kit and
# test_item_slot): item icons, the carry bar's colours, slots with no icon yet show the item's name, recipe rows and craft feedback.
#   godot --headless --path . --script res://src/worldgen/tools/test_inventory_look.gd

const DynastyTheme := preload("res://src/client/ui/dynasty_theme.gd")
const InventoryLook := preload("res://src/client/ui/inventory/inventory_look.gd")
const ItemSlot := preload("res://src/client/ui/inventory/item_slot.gd")
const CarryRules := preload("res://src/shared/carry_rules.gd")
const PinnedRecipe := preload("res://src/client/ui/inventory/pinned_recipe.gd")
const RecipeList := preload("res://src/client/ui/inventory/recipe_list.gd")


# Just enough of an InventoryView for the step C parts: a two-ingredient recipe, names, and the stock in reach.
class FakeTable:
	func name_of(number: int) -> String:
		return {1: "Twine", 2: "Stick", 9: "Snare"}.get(number, "?")

	func sentence_name(number: int) -> String:
		return in_sentence(name_of(number))

	func cost_name(number: int) -> String:   # no labelled groups here (ItemTable.cost_name)
		return name_of(number)

	func cost_sentence(number: int) -> String:
		return in_sentence(cost_name(number))

	func has_group_label(_number: int) -> bool:
		return false

	func in_sentence(text: String) -> String:
		return text.replace(" - ", " ").to_lower()


class FakeRecipes:
	func recipe(number: int) -> Dictionary:
		return {"number": 9, "name": "Snare", "needs": [[1, 5], [2, 2]], "keeps": [], "craft_s": 4.0, "gives": [9, 1]} if number == 9 else {}


class FakeView:
	var table: FakeTable = FakeTable.new()
	var recipes: FakeRecipes = FakeRecipes.new()
	var stock: Dictionary = {1: 2, 2: 3}
	var craft_entries: Array = []
	var _craft_head_end_msec: int = 0
	@warning_ignore("unused_private_class_variable")
	var _craft_wait: int = 0

	func stock_fill(number: int) -> int:
		return int(stock.get(number, 0))

	func hand_tool_short(_number: int) -> String:   # no sawing recipe here (InventoryView.hand_tool_short)
		return ""

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _initialize() -> void:
	_check_icons()
	_check_carry()
	_check_slot_extras()
	_check_step_c()
	print("inventory look: %d failures" % failures)
	quit(1 if failures > 0 else 0)


func _check_icons() -> void:
	check(InventoryLook.icon_for("") == null, "no item: no picture")
	check(InventoryLook.icon_for("no_such_item_here") == null, "an item without a baked icon has none (the slot shows its name)")
	# QA #31 (2 Dec 2026): seeds and variants without their own icon borrow one.
	check(InventoryLook.icon_ids("birch_seeds").has("seeds") and InventoryLook.icon_ids("pine_cones").has("seeds"), "a tree seed or cone borrows the seed pile")
	check(InventoryLook.icon_ids("workbench_kit")[1] == "workbench" and InventoryLook.icon_ids("iron_shovel_large")[1] == "iron_shovel", "a kit or a sized shovel looks like the thing")
	check(InventoryLook.icon_ids("wild_pears_roasted")[1] == "wild_pears" and InventoryLook.icon_ids("chestnuts_roasted")[1] == "chestnuts", "a roasted food borrows its raw food's icon (QA #35)")
	check(InventoryLook.icon_ids("log_alder").has("log") and InventoryLook.icon_ids("log_workbench_kit")[1] == "log_workbench", "a wood with no icon borrows the plain log; a log workbench kit its workbench")
	check(InventoryLook.icon_for("rowan_seed") != null and InventoryLook.icon_for("wooden_shovel_medium") != null, "so a rowan seed and a medium shovel show a picture")


func _check_carry() -> void:
	check(InventoryLook.carry_color(0.3) == DynastyTheme.GOLD, "the carry bar is gold while there is room")
	check(InventoryLook.carry_color(0.9) == DynastyTheme.BAD, "and red at the limit")
	var mid: Color = InventoryLook.carry_color(0.75)
	check(mid != DynastyTheme.GOLD and mid != DynastyTheme.BAD, "amber between")
	# The steps match the game's own (CarryRules.bar_color turns at 0.7 and 0.8).
	check(CarryRules.bar_color(InventoryLook.CARRY_WARN - 0.01) != CarryRules.bar_color(InventoryLook.CARRY_WARN), "it turns where the old bar turned amber")
	check(CarryRules.bar_color(InventoryLook.CARRY_BAD - 0.01) != CarryRules.bar_color(InventoryLook.CARRY_BAD), "and where it turned red")
	var bar: ProgressBar = ProgressBar.new()
	InventoryLook.style_carry_bar(bar, 1.0)
	check((bar.get_theme_stylebox("background") as StyleBoxFlat).bg_color == DynastyTheme.SLOT_BG, "its track is the slot colour")
	bar.free()


func _check_slot_extras() -> void:
	var slot = ItemSlot.new()
	slot.set_item(null, 3)
	slot.set_caption("Oak log")
	check(not slot.is_empty() and slot.caption == "Oak log", "a stack with no icon yet shows its name")
	slot.set_marked(ItemSlot.MARK_GOLD)
	check(slot.marked == ItemSlot.MARK_GOLD, "the held or selected slot is marked")
	slot.set_key_number(9)
	check(slot.key_number == 9 and ItemSlot.key_text(slot.key_number) == "0", "a hotbar slot carries its key")
	slot.free()


func _check_step_c() -> void:
	var view: FakeView = FakeView.new()
	var pinned = PinnedRecipe.new(view)
	pinned.number = 9
	var lines: Array = pinned.lines()
	check(lines.size() == 2 and str(lines[0]["text"]) == "Twine  need 5, have 2" and not bool(lines[0]["done"]), "the pinned card lists what is short, with the count")
	check(bool(lines[1]["done"]) and str(lines[1]["text"]) == "Stick  need 2, have 3", "and ticks what is met")
	view.stock[1] = 5
	check(bool(pinned.lines()[0]["done"]), "it ticks once you have gathered enough")
	view.stock[1] = 2
	var list = RecipeList.new(view)
	check(list.missing_text(view.recipes.recipe(9)) == "needs 5 twine (have 2)", "a dim recipe row says what it needs, with the count")
	view.stock[2] = 0
	check(list.missing_text(view.recipes.recipe(9)) == "needs 5 twine (have 2) and 1 more", "and how many more are short")
	check(InventoryLook.bulk_text(2, 12, 3) == "12 stacks into 3 chests" and InventoryLook.bulk_text(1, 1, 1) == "Stored 1 stack", "the bulk toast's words")
	check(InventoryLook.bulk_text(0, 0, 1) == "Nothing to take", "an empty take says so")
	check(InventoryLook.bulk_text(4, 3, 1) == "Dropped 3 stacks" and InventoryLook.bulk_text(4, 0, 1) == "Nothing to drop", "Drop all's toast")
	var row: StyleBoxFlat = InventoryLook.recipe_row_style(true, false, 1.0)
	var dim: StyleBoxFlat = InventoryLook.recipe_row_style(false, false, 1.0)
	check(row.border_width_left == 4 and row.border_color == DynastyTheme.GOLD and dim.border_width_left == 1, "a makeable row has the gold bar on its left, the others none")
	check(InventoryLook.craft_fraction(view) == 0.0, "no craft queued: the ring is empty")
	view.craft_entries = [[9, 1]]
	view._craft_head_end_msec = Time.get_ticks_msec() + 2000
	var half: float = InventoryLook.craft_fraction(view)
	check(half > 0.4 and half < 0.6, "halfway through a 4 s craft the ring is half full (%.2f)" % half)
