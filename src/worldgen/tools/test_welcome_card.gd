extends SceneTree

# The welcome card (Dave 25 Nov 2026): once per character on this computer, the player's own keys in its words, Enter or Esc closes it;
# and once per new release build, a returning character is told the world is new (QA #13).
#   godot --headless --path . --script res://src/worldgen/tools/test_welcome_card.gd      Prints "Test done: N pass, N fail".

const Card := preload("res://src/client/welcome_card.gd")
const Bindings := preload("res://src/client/key_bindings.gd")
const KEYS := "user://test_welcome_keys.json"
const SEEN := "user://test_welcome_seen.cfg"

var passes: int = 0
var failures: int = 0


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func _key(code: Key) -> InputEventKey:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = code
	event.pressed = true
	return event


func _initialize() -> void:
	DirAccess.remove_absolute(KEYS)
	DirAccess.remove_absolute(SEEN)
	Bindings.use_path(KEYS)

	var text: String = "\n".join(Card.lines())
	check(text.begins_with("Welcome to Dynasty."), "it welcomes the player")
	check(text.contains("Press E to use what you look at") and text.contains("Press F to open a chest"), "E and F by their default keys")
	check(text.contains("Press ? (Shift+/) to turn inspection mode on or off"), "inspection mode by its key, ? (Shift+/, R-HUD-RETICLE-KEY): %s" % text)
	check(text.contains("Leave it off for a cleaner screen") and text.contains("Esc > Settings > Controls"), "a cleaner screen with it off, and where the other keys are")
	check(text.contains("your inner voice") and text.contains("what to do next") and text.contains("volume and switches are in Esc > Settings"), "it explains the inner voice (R-HUD-INNER-VOICE-GUIDE)")

	check(Bindings.set_binding("interact", KEY_Y, false, false) == "", "Y is free for E")
	check(Bindings.set_binding("inspect", KEY_PERIOD, false, false) == "", ". is free for inspection")
	text = "\n".join(Card.lines())
	check(text.contains("Press Y to use what you look at") and text.contains("Press . to turn inspection mode"), "a rebound key is named as bound: %s" % text)
	Bindings.reset_all()

	var card = Card.new()
	card.seen_path = SEEN
	root.add_child(card)
	check(card.offer("character_a") and card.showing, "a new character sees it")
	check(not card.take_key(_key(KEY_W)) and card.showing, "walking does not close it")
	card.set_covered(true)   # QA #252: a screen opened over it
	check(card.showing and not card.visible and not card.take_key(_key(KEY_ESCAPE)) and card.showing, "a screen up: the card steps aside and Esc is the screen's")
	card.set_covered(false)
	check(card.showing and card.visible, "the screen closed: the card is back")
	check(card.take_key(_key(KEY_ENTER)) and not card.showing, "Enter closes it")
	check(not card.offer("character_a") and not card.showing, "the same character never sees it again")
	check(card.offer("character_b"), "another new character sees it")
	check(card.take_key(_key(KEY_ESCAPE)) and not card.showing, "Esc closes it too")
	check(not card.take_key(_key(KEY_ESCAPE)), "with it closed Esc is the menu's again")
	check(not card.offer(""), "no character: no card")

	# QA #13: a new release build is a new world; a returning character is told so once per build, never on a test server (build 0).
	var world: String = "Hannibal's House"
	check(card.offer("character_c", world, 10587) and card.showing and card._text.text.begins_with("Welcome to Dynasty."), "a new character on a release server gets the welcome, not the new-world card")
	card.close()
	check(not card.offer("character_c", world, 10587), "the same build again: nothing")
	check(card.offer("character_c", world, 10700) and card._text.text.begins_with("Build 10700 is a new world.") and card._text.text.contains("what you carried, built and stored before is gone"), "the next build: told the world is new and the pack is gone")
	check(card.take_key(_key(KEY_ENTER)) and not card.showing, "Enter closes the new-world card")
	check(not card.offer("character_c", world, 10700), "and only once for that build")
	check(card.offer("character_a", world, 10700) and card._text.text.begins_with("Build 10700"), "a character that played before this card existed is told on its first release join")
	card.close()
	check(not card.offer("character_a", world, 0) and not card.offer("character_a", "", 0), "a test server (no stamped build) never shows it")
	check(not card.offer("character_a", world, 10700), "and it leaves the record alone")
	check(card.offer("character_a", "Another Server", 10700), "another server's world is its own: a first release join there tells the player too")
	card.close()
	var again = Card.new()
	again.seen_path = SEEN
	root.add_child(again)
	check(not again.offer("character_c", world, 10700), "the record lives in the file: a new game start does not show it again")
	again.free()

	# R-HUD-INNER-VOICE-GUIDE: every card names the inner voice; a character that saw the welcome card before that line existed is told once.
	check(Card.new_world_lines(10800).has(Card.VOICE_LINE), "the new-world card names the inner voice")
	var old: ConfigFile = ConfigFile.new()
	old.load(SEEN)
	old.set_value("seen", "character_old", true)   # a record from before the line: seen, never told
	old.save(SEEN)
	check(card.offer("character_old") and card._text.text.contains(Card.VOICE_LINE) and card._text.text.begins_with("New: your inner voice."), "a character that saw the old card is told about the inner voice once")
	card.close()
	check(not card.offer("character_old") and not card.offer("character_a"), "only once, and never for a character whose card already said it")

	# The text size (Esc > Settings): the card's text and width follow it; unset, the medium size.
	card.show_card()
	var medium_w: float = card._panel.custom_minimum_size.x
	check(card._text.get_theme_font_size("font_size") == 18, "no text size given: 18 px, as before")
	card.close()
	card.text_px = func(want: int) -> int: return int(round(float(want) * 1.2))   # extra large at the 1080 canvas
	card.show_card()
	check(card._text.get_theme_font_size("font_size") == 25 and card._panel.custom_minimum_size.x > medium_w * 1.5, "extra large: bigger text and a wider card (%d px, %d wide)" % [card._text.get_theme_font_size("font_size"), int(card._panel.custom_minimum_size.x)])
	card.text_px = func(want: int) -> int: return maxi(int(round(float(want) * 0.7)), 16)   # small, at the 16 px floor
	card.show_card()
	check(card._text.get_theme_font_size("font_size") == 16 and card._panel.custom_minimum_size.x < medium_w, "small: smaller text, a narrower card")
	card.close()

	card.free()
	DirAccess.remove_absolute(KEYS)
	DirAccess.remove_absolute(SEEN)
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)
