extends SceneTree

# The recipe card's two Craft buttons (recipe_list.gd; coordinator 1 Jan 2027, the stone knife card pictures of #3222):
#   - with 1 in the Make box the second button has no words (it would be a second "Craft 1"); at 2 or more it says "Craft N (time)";
#   - at every text size (display TEXT_SCALES, the largest 1.2) both buttons side by side in the card's width at 1920 x 1080 show all
#     their words: nothing is trimmed, a long count and time go onto a second line.
#   godot --headless --path . --script res://src/worldgen/tools/test_craft_buttons_fit.gd      Prints "Test done: N pass, N fail".

const RecipeList := preload("res://src/client/ui/inventory/recipe_list.gd")
const ArtKit := preload("res://src/client/ui/art_kit.gd")

const TEXT_SCALES := [0.7, 0.85, 1.0, 1.2]   # display_settings.gd TEXT_SCALES
const CARD_W := 330.0                          # the card's inner width at 1920 x 1080 (Lane A picture c3222_after_knife_card.png: 1530 to 1864 px, less its margins)

var passes: int = 0
var failures: int = 0


# Just enough of an InventoryView for _craft_button: the text size.
class FakeView:
	const BODY_PX := 30
	var text_scale: float = 1.0

	func _px(size: int) -> int:
		return int(round(float(size) * text_scale))


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func _initialize() -> void:
	check(RecipeList.many_words(1, 8.0) == "", "with 1 in the Make box the second button has no words")
	check(RecipeList.many_words(3, 8.0) == "Craft 3  (24\u00a0s)", "with 3 it says Craft 3 (24 s) (%s)" % RecipeList.many_words(3, 8.0))
	check(RecipeList.many_words(12, 8.0) == "Craft 12  (1:36)", "with 12 it says Craft 12 (1:36) (%s)" % RecipeList.many_words(12, 8.0))
	var font: Font = ArtKit.font("cinzel_bold")
	var view: FakeView = FakeView.new()
	var list = RecipeList.new(view)
	var held: Button = Button.new()
	RecipeList.show_many(held, RecipeList.many_words(1, 8.0), true)
	check(held.disabled and held.modulate.a == 0.0 and held.mouse_filter == Control.MOUSE_FILTER_IGNORE and held.focus_mode == Control.FOCUS_NONE, "at 1 the second button is held clear: no click, no focus, not seen")
	RecipeList.show_many(held, RecipeList.many_words(3, 8.0), true)
	check(not held.disabled and held.modulate.a == 1.0 and held.mouse_filter == Control.MOUSE_FILTER_STOP and held.focus_mode == Control.FOCUS_ALL and held.text.begins_with("Craft 3"), "at 3 it is shown and can be pressed")
	RecipeList.show_many(held, RecipeList.many_words(3, 8.0), false)
	check(held.disabled and held.modulate.a == 1.0, "at 3 with too little to hand it is shown dim")
	held.free()

	for scale in TEXT_SCALES:
		view.text_scale = scale
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.size = Vector2(CARD_W, 0.0)
		get_root().add_child(row)
		var words: Array = ["Craft 1  (%s)" % RecipeList.time_words(8.0), RecipeList.many_words(12, 8.0)]

		for w in words:
			row.add_child(list._craft_button(w, false))

		await process_frame
		await process_frame
		row.size = Vector2(CARD_W, row.get_combined_minimum_size().y)
		await process_frame
		check(row.get_combined_minimum_size().x <= CARD_W + 0.5, "text %.2f: the two buttons fit the card's width (they need %.0f of %.0f px)" % [scale, row.get_combined_minimum_size().x, CARD_W])

		for child in row.get_children():
			var b: Button = child
			var size_px: int = b.get_theme_font_size("font_size")
			var box: StyleBox = b.get_theme_stylebox("normal")
			var room: float = b.size.x - box.get_content_margin(SIDE_LEFT) - box.get_content_margin(SIDE_RIGHT)
			var widest_word: float = 0.0

			for word in b.text.to_upper().split(" ", false):   # Cinzel draws capitals; a word is never broken
				widest_word = maxf(widest_word, font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x)

			check(not b.clip_text and b.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING, "text %.2f: \"%s\" is never trimmed" % [scale, b.text])
			check(widest_word <= room + 0.5, "text %.2f: every word of \"%s\" fits its button (%.0f of %.0f px)" % [scale, b.text, widest_word, room])
			var lines_h: float = font.get_multiline_string_size(b.text.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, room, size_px).y + box.get_content_margin(SIDE_TOP) + box.get_content_margin(SIDE_BOTTOM)
			check(lines_h <= b.size.y + 0.5, "text %.2f: \"%s\" is as tall as its lines (%.0f, needs %.0f)" % [scale, b.text, b.size.y, lines_h])

		row.queue_free()

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)
