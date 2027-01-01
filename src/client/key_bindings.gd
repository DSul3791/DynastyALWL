extends RefCounted

# Rebindable keys (Dave 4 Nov 2026): one list of every keyboard action in the game, its default key, and the player's own choices,
# saved per user in user://key_bindings.json (only the changed ones). Esc > Settings > Controls lists them and changes them.
# Code asks `KeyBindings.matches(event, "interact")` for a key press, or `KeyBindings.held("move_forward")` for a held key,
# never a KEY_ constant. Mouse buttons, Esc and the hotbar number keys are fixed and shown in the list as such.
#
# A binding is a key plus optional Ctrl / Shift. The held (polled) actions take a plain key only.
# Every action in the "Admin and debug" group always needs BOTH Ctrl and Shift (Creator, 13 Nov 2026, docs/design/ADMIN_KEYBINDINGS_POLICY.md): the
# group rule is applied in one place (_forced), so defaults, the saved file, rebinding, reset and swap all keep it. The modifiers are no authorization;
# the server still checks who is an admin.
# Two actions in the same context (world or inventory screen) must not share a binding; the Controls page warns and offers a swap.

const PATH := "user://key_bindings.json"

const CONTEXT_WORLD := "world"
const CONTEXT_PACK := "inventory screen"
const ADMIN_GROUP := "Admin and debug"
const GARDEN_GROUP := "Hoe grid"   # every action in it needs Alt with its key (never saved: the group rule, like the admin group's Ctrl+Shift)

# id, label, group, context, default key, ctrl, shift, polled (held keys and inventory-screen keys take a plain key only: Shift changes what some of them do)
const ACTIONS := [
	["move_forward", "Walk forward (with Run: run)", "Movement", CONTEXT_WORLD, KEY_W, false, false, true],
	["move_back", "Walk back", "Movement", CONTEXT_WORLD, KEY_S, false, false, true],
	["move_left", "Step left", "Movement", CONTEXT_WORLD, KEY_A, false, false, true],
	["move_right", "Step right", "Movement", CONTEXT_WORLD, KEY_D, false, false, true],
	["run", "Run (with forward) / fly faster", "Movement", CONTEXT_WORLD, KEY_SHIFT, false, false, true],
	["jump", "Jump / swim up / fly up", "Movement", CONTEXT_WORLD, KEY_SPACE, false, false, true],
	["down", "Dodge (with a direction, on land) / dive / fly down", "Movement", CONTEXT_WORLD, KEY_CTRL, false, false, true],
	["crouch", "Crouch (toggle)", "Stances", CONTEXT_WORLD, KEY_C, false, false, false],
	["sit", "Sit (toggle)", "Stances", CONTEXT_WORLD, KEY_X, false, false, false],
	["lie", "Lie down (toggle; hold to sleep)", "Stances", CONTEXT_WORLD, KEY_Z, false, false, true],
	["interact", "Interact: gather, drink, talk, open (hold for the long action)", "Actions", CONTEXT_WORLD, KEY_E, false, false, true],
	["open", "Open a chest, fire store or station", "Actions", CONTEXT_WORLD, KEY_F, false, false, false],
	["name_store", "Name a container you or your clan own (look at it, or with it open)", "Actions", CONTEXT_WORLD, KEY_N, false, false, false],   # Dave 22 Dec 2026, QA #146
	["put_down_log", "Put down a log from your shoulder", "Actions", CONTEXT_WORLD, KEY_Q, false, false, false],
	["turn_piece", "Building: turn the piece you are placing", "Actions", CONTEXT_WORLD, KEY_R, false, false, false],
	["snap_toggle", "Building: snap on / off (free placement)", "Actions", CONTEXT_WORLD, KEY_V, false, false, false],
	["delete_plan", "Hammer build screen: remove the saved plan under the mouse", "Actions", CONTEXT_WORLD, KEY_DELETE, false, false, false],
	["auto_pickup", "Auto pickup on / off", "Actions", CONTEXT_WORLD, KEY_P, false, false, false],
	# Dave 13 Dec 2026 (QA #138, R-HUD-RETICLE-KEY): "/ for reticle and ? for inspect since a question mark is for question".
	["inspect", "Inspection mode on / off (the ? key)", "Actions", CONTEXT_WORLD, KEY_SLASH, false, true, false],
	["reticle", "Aim + at the middle of the screen on / off", "Actions", CONTEXT_WORLD, KEY_SLASH, false, false, false],
	["block", "Shield in the left hand: hold to raise it (with a sword, right click also raises it)", "Actions", CONTEXT_WORLD, KEY_B, false, false, true],
	# The hoe's garden grid (Dave 14 Nov 2026: "you can size it using the arrow keys plus the alt button"): the group always needs Alt (GARDEN_GROUP, _garden_alt).
	["garden_wider", "Hoe grid: wider", GARDEN_GROUP, CONTEXT_WORLD, KEY_RIGHT, false, false, false],
	["garden_narrower", "Hoe grid: narrower", GARDEN_GROUP, CONTEXT_WORLD, KEY_LEFT, false, false, false],
	["garden_longer", "Hoe grid: longer", GARDEN_GROUP, CONTEXT_WORLD, KEY_UP, false, false, false],
	["garden_shorter", "Hoe grid: shorter", GARDEN_GROUP, CONTEXT_WORLD, KEY_DOWN, false, false, false],
	["inventory", "Crafting and inventory screen", "Screens", CONTEXT_WORLD, KEY_I, false, false, false],
	["character", "Character screen", "Screens", CONTEXT_WORLD, KEY_TAB, false, false, false],
	["journal", "Journal: the index (again: close)", "Screens", CONTEXT_WORLD, KEY_J, false, false, false],
	["goals", "Journal: goals", "Screens", CONTEXT_WORLD, KEY_G, false, false, false],
	["skills", "Journal: skills", "Screens", CONTEXT_WORLD, KEY_O, false, false, false],
	["map", "Journal: map", "Screens", CONTEXT_WORLD, KEY_M, false, false, false],
	["clan", "Journal: clan", "Screens", CONTEXT_WORLD, KEY_L, false, false, false],
	["chat", "Chat window (T for talk)", "Screens", CONTEXT_WORLD, KEY_T, false, false, false],
	["photo", "Photo camera (toggle)", "Screens", CONTEXT_WORLD, KEY_K, false, false, false],
	["screenshot", "Three screenshots to your Pictures folder", "Screens", CONTEXT_WORLD, KEY_F12, false, false, false],
	["screenshot_diag", "One screenshot with diagnostic details, to Pictures and the clipboard", "Screens", CONTEXT_WORLD, KEY_F12, false, true, false],
	["photo_up", "Photo camera: raise", "Screens", CONTEXT_WORLD, KEY_PAGEUP, false, false, true],
	["photo_down", "Photo camera: lower", "Screens", CONTEXT_WORLD, KEY_PAGEDOWN, false, false, true],
	["use_item", "Use / eat / hold the slot", "Inventory screen", CONTEXT_PACK, KEY_E, false, false, true],
	["drop_item", "Drop the stack (with Shift: one)", "Inventory screen", CONTEXT_PACK, KEY_D, false, false, true],
	["split_item", "Split the stack", "Inventory screen", CONTEXT_PACK, KEY_S, false, false, true],
	["repair_item", "Repair a worn tool", "Inventory screen", CONTEXT_PACK, KEY_R, false, false, true],
	["transfer_item", "Move the stack to or from a container", "Inventory screen", CONTEXT_PACK, KEY_T, false, false, true],
	# A container open (redesign 4.4, 9 Nov 2026): its four bulk actions. Take all is A, not the T first proposed: T is transfer_item.
	["take_all", "Container open: take all into the pack", "Inventory screen", CONTEXT_PACK, KEY_A, false, false, true],
	["store_all", "Container open: store all it takes", "Inventory screen", CONTEXT_PACK, KEY_G, false, false, true],
	["sort_both", "Container open: sort the pack and the container", "Inventory screen", CONTEXT_PACK, KEY_F, false, false, true],
	["stack_nearby", "Container open: stack into my chests nearby", "Inventory screen", CONTEXT_PACK, KEY_Q, false, false, true],
	["fly", "Admin: walk or fly", "Admin and debug", CONTEXT_WORLD, KEY_G, true, true, false],
	["quality", "Quality: Low, Medium, High, Ultra", "Admin and debug", CONTEXT_WORLD, KEY_F2, true, true, false],
	["debug_details", "Debug details on / off", "Admin and debug", CONTEXT_WORLD, KEY_F3, true, true, false],
	["sound_panel", "Sound panel", "Admin and debug", CONTEXT_WORLD, KEY_F5, true, true, false],
	["hud_text", "All screen text on / off", "Admin and debug", CONTEXT_WORLD, KEY_F4, true, true, false],
	["spring_up", "Spring flow up (tuning)", "Admin and debug", CONTEXT_WORLD, KEY_EQUAL, true, true, false],
	["spring_down", "Spring flow down (tuning)", "Admin and debug", CONTEXT_WORLD, KEY_MINUS, true, true, false],
	["starter_items", "Admin: starter items", "Admin and debug", CONTEXT_WORLD, KEY_BRACKETRIGHT, true, true, false],
	["admin_npc", "Admin: stand by the nearest NPC", "Admin and debug", CONTEXT_WORLD, KEY_N, true, true, false],
	["admin_rabbit", "Admin: put a rabbit where you aim", "Admin and debug", CONTEXT_WORLD, KEY_R, true, true, false],
	["admin_dig", "Admin: dig a hole where you aim", "Admin and debug", CONTEXT_WORLD, KEY_X, true, true, false],
	["admin_spyglass", "Admin: spyglass (toggle; wheel zooms)", "Admin and debug", CONTEXT_WORLD, KEY_L, true, true, false],
	["admin_town", "Admin: plant a town flag, or set the town hall, where you aim", "Admin and debug", CONTEXT_WORLD, KEY_T, true, true, false],
	["jitter_test", "Float jitter test", "Admin and debug", CONTEXT_WORLD, KEY_J, true, true, false],
	["gpu_probe", "GPU probe", "Admin and debug", CONTEXT_WORLD, KEY_P, true, true, false],
	# Dave 5 Nov 2026 (every river and lake vanished while flying): fly down (Ctrl) + fly faster (Shift) + forward (W) is Ctrl+Shift+W, which hid all the
	# water. The two water debug keys moved off the movement keys to F7 and F8.
	["water_hide", "Hide or show every river and lake", "Admin and debug", CONTEXT_WORLD, KEY_F7, true, true, false],
	["water_debug", "Colour the water by what the shader sees", "Admin and debug", CONTEXT_WORLD, KEY_F8, true, true, false],
]

# Shown in the list but not rebindable.
const FIXED := [
	["Esc", "Menu / close the open screen"],
	["1 to 9, 0", "Hotbar slots (same key again puts the item away)"],
	["1 to 5", "Pick an answer when talking"],
	["Left click / Right click", "Use the held item / aim or eat"],
	["Mouse wheel", "Camera distance; hotbar scroll with some tools"],
]

const MODIFIER_KEYS := [KEY_CTRL, KEY_SHIFT, KEY_ALT, KEY_META]

static var _changed: Dictionary = {}        # id -> {"key": int, "ctrl": bool, "shift": bool}
static var _loaded: bool = false
static var _chord_lock: bool = false        # an admin chord fired: Ctrl (down) and Shift (run) are ignored by held() until both are let go
static var version: int = 0                 # goes up on every change, so a button built once can see that its key label is old and relabel
static var path: String = PATH              # tests point this at their own file with use_path() (use_path keeps the file, loaded choices and statics together)


static func use_path(new_path: String) -> void:
	path = new_path
	_loaded = false
	_changed = {}


static func _known(id: String) -> bool:
	for row in ACTIONS:
		if row[0] == id:
			return true

	return false


static func _row(id: String) -> Array:
	for row in ACTIONS:
		if row[0] == id:
			return row

	push_error("KeyBindings: unknown action '%s'" % id)
	return []


static func ensure_loaded() -> void:
	if _loaded:
		return

	_loaded = true
	_changed = {}

	if not FileAccess.file_exists(path):
		return

	var json: JSON = JSON.new()

	if json.parse(FileAccess.get_file_as_string(path)) != OK:   # a damaged file: the defaults, with no engine error printed
		return

	var parsed: Variant = json.data

	if typeof(parsed) != TYPE_DICTIONARY:
		return

	for id in parsed:
		var entry: Variant = parsed[id]

		if not _known(str(id)) or typeof(entry) != TYPE_DICTIONARY:
			continue   # an action that no longer exists, or a damaged entry: ignored without an error

		var row: Array = _row(str(id))

		var raw_key: Variant = entry.get("key", KEY_NONE)

		if typeof(raw_key) != TYPE_INT and typeof(raw_key) != TYPE_FLOAT:
			continue   # a key that is not a number (a hand edit): the default, where int() of a list would stop the start
		if not is_finite(float(raw_key)):
			continue

		var key: int = int(raw_key)
		if row[2] == ADMIN_GROUP and key != KEY_NONE and _plain_refusal(str(id), key) != "":
			continue   # Esc, a hotbar digit or a lone modifier cannot be an admin key: the default

		var mods: Array = _forced(row, _true(entry.get("ctrl", false)), _true(entry.get("shift", false)))   # an old bare-G fly keeps G and gains Ctrl+Shift
		var bind: Dictionary = {"key": key, "ctrl": mods[0], "shift": mods[1]}

		if bind != default_binding(str(id)):
			_changed[str(id)] = bind

	_resolve_admin_clashes()


static func _true(value: Variant) -> bool:
	return typeof(value) == TYPE_BOOL and bool(value)


# The group rule: held actions take no modifiers, Admin and debug actions always both, the rest as asked. Returns [ctrl, shift].
static func _forced(row: Array, ctrl: bool, shift: bool) -> Array:
	if bool(row[7]):
		return [false, false]

	return [true, true] if row[2] == ADMIN_GROUP else [ctrl, shift]


# The binding this action really gets for the key and modifiers the player pressed.
static func forced_binding(id: String, key: int, ctrl: bool, shift: bool) -> Dictionary:
	var mods: Array = _forced(_row(id), ctrl, shift)
	return {"key": key, "ctrl": mods[0], "shift": mods[1]}


static func is_admin(id: String) -> bool:
	var row: Array = _row(id)
	return not row.is_empty() and row[2] == ADMIN_GROUP


# After loading a file (an old one, or one edited by hand): a saved change that clashes with another action, where either is an admin/debug
# one, goes back to its default (in ACTIONS order, until nothing clashes; each pass drops at least one change, so it ends). The default
# chords are clash-free, so this always ends with every admin chord unique.
static func _resolve_admin_clashes() -> void:
	var again: bool = true

	while again:
		again = false

		for row in ACTIONS:
			var id: String = row[0]

			if not _changed.has(id):
				continue

			var bind: Dictionary = _changed[id]
			var key: int = int(bind["key"])

			if key == KEY_NONE:
				continue

			var other: String = conflict(id, key, bind["ctrl"], bind["shift"])

			if other == "":
				other = _held_admin_clash(id, key)

			if other != "" and (row[2] == ADMIN_GROUP or is_admin(other)):
				_changed.erase(id)
				again = true
				break


static func save() -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)

	version += 1

	if file != null:
		file.store_string(JSON.stringify(_changed, "\t"))


# For tests: forget everything loaded and read the file again next time. (Not called reload: Script.reload() is an engine method that would run instead and reset the statics.)
static func forget_loaded() -> void:
	_loaded = false
	_changed = {}


static func binding(id: String) -> Dictionary:
	ensure_loaded()

	if _changed.has(id):
		return _changed[id]

	var row: Array = _row(id)
	return {"key": row[4], "ctrl": row[5], "shift": row[6]} if not row.is_empty() else {"key": KEY_NONE, "ctrl": false, "shift": false}


static func default_binding(id: String) -> Dictionary:
	var row: Array = _row(id)
	return {"key": row[4], "ctrl": row[5], "shift": row[6]} if not row.is_empty() else {"key": KEY_NONE, "ctrl": false, "shift": false}


static func is_default(id: String) -> bool:
	return not _changed.has(id)


# `id` names the action when known, so a Hoe grid key shows its Alt.
static func key_label(bind: Dictionary, id: String = "") -> String:
	if int(bind["key"]) == KEY_NONE:
		return "(none)"

	var text: String = OS.get_keycode_string(int(bind["key"]))
	return ("Ctrl+" if bind["ctrl"] else "") + ("Shift+" if bind["shift"] else "") + ("Alt+" if id != "" and _garden_alt(id) else "") + text


static func label(id: String) -> String:
	return key_label(binding(id), id)


# A key as the player sees it on the keyboard: "/" rather than Slash for a printable key, the binding's label (E, Ctrl+Shift+G) otherwise.
# The slash key carries ? with Shift: plain / is "/ (the key with ? on it)", Shift+/ is "? (Shift+/)".
static func shown_key(id: String) -> String:
	var bind: Dictionary = binding(id)
	var key: int = int(bind.get("key", KEY_NONE))

	if key > 32 and key < 127 and not (key >= KEY_A and key <= KEY_Z) and not (key >= KEY_0 and key <= KEY_9):
		var ctrl: bool = bool(bind.get("ctrl", false))
		var shift: bool = bool(bind.get("shift", false))
		var shown: String = ("Ctrl+" if ctrl else "") + ("Shift+" if shift else "") + String.chr(key)

		if key == KEY_SLASH and not ctrl:
			return "? (Shift+/)" if shift else "/ (the key with ? on it)"

		return shown

	return label(id)


static func _garden_alt(id: String) -> bool:
	var row: Array = _row(id)
	return not row.is_empty() and row[2] == GARDEN_GROUP


# True when this key-down event is the action's key (with the same Ctrl and Shift held). Extra Ctrl or Shift never match
# a plain binding, so Ctrl+R (rabbit) does not also fire R (turn piece).
static func matches(event: InputEventKey, id: String) -> bool:
	var bind: Dictionary = binding(id)

	if int(bind["key"]) == KEY_NONE:
		return false

	if event.keycode != int(bind["key"]):
		return typed_slash(event, bind)

	var row: Array = _row(id)

	if not row.is_empty() and bool(row[7]):
		return not (event.ctrl_pressed and event.shift_pressed and _admin_key(event.keycode))   # held-type actions ignore modifiers (Shift+W is run), but never fire on an admin chord (Ctrl+Shift+G is not Store all)

	if row[2] == ADMIN_GROUP and (event.alt_pressed or event.meta_pressed):
		return false   # AltGr (Ctrl+Alt on Windows) types characters on some layouts: never an admin chord

	if (row[2] == GARDEN_GROUP) != event.alt_pressed and (row[2] == GARDEN_GROUP or _garden_key(event.keycode)):
		return false   # a Hoe grid key needs Alt, and Alt with a Hoe grid key is that and nothing else (Alt+Right is not the hammer's next group)

	var hit: bool = event.ctrl_pressed == bool(bind["ctrl"]) and event.shift_pressed == bool(bind["shift"])

	if hit and row[2] == ADMIN_GROUP:
		_chord_lock = true

	return hit


# The / and ? keys by the character typed (QA #240, 1 Jan 2027: "/" did nothing for a tester). On many keyboards / and ? are not the US key
# (German and Nordic: Shift+7 and Shift+ß or Shift++; Canadian French: Shift+3 and Shift+6), so the key code is another key's. A binding
# on the / key (reticle: /, inspect: Shift+/ = ?) also takes the typed character / or ?, with no Ctrl. Other keys are matched by key code only.
static func typed_slash(event: InputEventKey, bind: Dictionary) -> bool:
	if int(bind["key"]) != KEY_SLASH or bool(bind["ctrl"]) or event.ctrl_pressed or event.unicode == 0:
		return false

	return String.chr(event.unicode) == ("?" if bool(bind["shift"]) else "/")


static func _garden_key(key: int) -> bool:
	for row in ACTIONS:
		if row[2] == GARDEN_GROUP and int(binding(row[0])["key"]) == key:
			return true

	return false


static func _admin_key(key: int) -> bool:
	for row in ACTIONS:
		if row[2] == ADMIN_GROUP and int(binding(row[0])["key"]) == key:
			return true

	return false


# A held key (movement, interact hold, photo camera raise and lower).
static func held(id: String) -> bool:
	var key: int = int(binding(id)["key"])

	if key == KEY_NONE:
		return false

	if _chord_lock and (key == KEY_CTRL or key == KEY_SHIFT):   # Ctrl is "down" and Shift is "run": an admin chord must not also dive, fly down or run
		_chord_lock = Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_SHIFT)

		if _chord_lock:
			return false

	return Input.is_key_pressed(key)


static func released(event: InputEventKey, id: String) -> bool:
	return not event.pressed and int(binding(id)["key"]) != KEY_NONE and event.keycode == int(binding(id)["key"])


# Another action in the same context that already has this binding, or "" when it is free.
static func conflict(id: String, key: int, ctrl: bool, shift: bool) -> String:
	var mine: Array = _row(id)

	if mine.is_empty():
		return ""

	var forced: Array = _forced(mine, ctrl, shift)
	ctrl = forced[0]
	shift = forced[1]

	for row in ACTIONS:
		if row[0] == id or row[3] != mine[3]:
			continue

		var other: Dictionary = binding(row[0])

		if int(other["key"]) != key or ((row[2] == GARDEN_GROUP) != (mine[2] == GARDEN_GROUP) and not (bool(row[7]) or bool(mine[7]))):
			continue   # another key, or one of them needs Alt and the other does not (a held key ignores modifiers, so it still clashes)

		var same_mods: bool = bool(other["ctrl"]) == ctrl and bool(other["shift"]) == shift

		# A held action ignores modifiers, so it clashes with any plain use of its key (a Ctrl or Shift combination is a different binding).
		var plain: bool = not (ctrl or shift or bool(other["ctrl"]) or bool(other["shift"]))

		if same_mods or ((bool(row[7]) or bool(mine[7])) and plain):
			return str(row[0])

	return ""


static func label_of_action(id: String) -> String:
	var row: Array = _row(id)
	return str(row[1]) if not row.is_empty() else id


# Why a key cannot be bound to this action, or "" when it can.
static func refusal(id: String, key: int) -> String:
	var why: String = _plain_refusal(id, key)

	if why != "":
		return why

	var other: String = _held_admin_clash(id, key)

	if other != "":
		return "%s is kept for a developer shortcut. Pick another key." % OS.get_keycode_string(key)

	return ""


# The refusals that depend on the key alone (the held-key clash needs the other bindings, which are not all loaded yet when a file is read).
static func _plain_refusal(id: String, key: int) -> String:
	if key == KEY_ESCAPE or (key >= KEY_0 and key <= KEY_9):   # the menu and the hotbar
		return "%s is kept for the menu and the hotbar." % OS.get_keycode_string(key)

	if key in MODIFIER_KEYS and not bool(_row(id)[7]):
		return "Shift, Ctrl, Alt are only used as part of a combination here. Press the key you want with them held."

	return ""


# The world action that would fire together with this one when `key` is bound to it: a held (polled) action ignores Ctrl and Shift, so it
# also fires on an admin chord that uses its key (Ctrl+Shift+W would walk, and a held action cannot be moved onto an admin key either).
static func _held_admin_clash(id: String, key: int) -> String:
	var mine: Array = _row(id)

	if mine.is_empty() or mine[3] != CONTEXT_WORLD or not (bool(mine[7]) or mine[2] == ADMIN_GROUP):
		return ""

	for row in ACTIONS:
		if row[0] == id or row[3] != CONTEXT_WORLD or int(binding(row[0])["key"]) != key:
			continue

		if (bool(mine[7]) and row[2] == ADMIN_GROUP) or (mine[2] == ADMIN_GROUP and bool(row[7])):
			return str(row[0])

	return ""


# Sets a binding. Returns "" when done, else the refusal text. Held actions ignore Ctrl and Shift; admin/debug actions always get both.
static func set_binding(id: String, key: int, ctrl: bool, shift: bool) -> String:
	ensure_loaded()
	var row: Array = _row(id)

	if row.is_empty():
		return "Unknown action."

	var why: String = refusal(id, key)

	if why != "":
		return why

	var bind: Dictionary = forced_binding(id, key, ctrl, shift)

	if bind == default_binding(id):
		_changed.erase(id)
	else:
		_changed[id] = bind

	save()
	return ""


# Gives this action the key and the other one this action's old key (or none when that would be a second clash).
static func swap(id: String, other: String, key: int, ctrl: bool, shift: bool) -> void:
	var old: Dictionary = binding(id)
	set_binding(id, key, ctrl, shift)

	if set_binding(other, int(old["key"]), bool(old["ctrl"]), bool(old["shift"])) != "":
		clear(other)   # the old key cannot go to the other action (an admin key beside a held one): it is left without a key, not clashing


static func clear(id: String) -> void:
	ensure_loaded()
	_changed[id] = {"key": KEY_NONE, "ctrl": false, "shift": false}
	save()


static func reset(id: String) -> void:
	ensure_loaded()
	_changed.erase(id)
	save()


static func reset_all() -> void:
	ensure_loaded()
	_changed = {}
	save()


# Every action that clashes with another in the same context right now (after a hand edit of the file, say).
static func conflicts() -> Array:
	ensure_loaded()
	var found: Array = []

	for row in ACTIONS:
		var bind: Dictionary = binding(row[0])

		if int(bind["key"]) == KEY_NONE:
			continue

		var other: String = conflict(row[0], int(bind["key"]), bool(bind["ctrl"]), bool(bind["shift"]))

		if other != "":
			found.append([row[0], other])

	return found


# One line naming the actions that share a key, for a notice at the start and on Esc > Controls; "" when none do. A file from an older
# build can hold a key that a newer action now takes by default (the shield's B, 23 Nov 2026), and both would fire on it without a word.
static func shared_note() -> String:
	var pairs: Array = []
	var seen: Dictionary = {}

	for pair in conflicts():
		var both: Array = [str(pair[0]), str(pair[1])]
		both.sort()

		if seen.has(both):
			continue

		seen[both] = true
		pairs.append("%s does both \"%s\" and \"%s\"" % [label(both[0]), label_of_action(both[0]), label_of_action(both[1])])

	if pairs.is_empty():
		return ""

	return "Two actions share a key: " + "; ".join(pairs) + ". Change one in Esc > Controls."


# Which action each key letter in the game's built-in prompt texts stands for ("Press E to gather", "hold E", "F for wood"). The server's
# notices and hints (hints.json: "press E on nettles", "Press F at the fire") come through localize on the client too.
# I for the goal hints ("Open the inventory (I)"; first-hour fixes 22 Nov 2026); R for the building lines ("R turns it"; the build screen is right click only, Dave 5 Dec 2026).
# Tab and Shift for the first hints ("Press Tab to see Health ...", "Hold Shift to run"; client bug hunt 23 Nov 2026). A Shift that is part of
# a fixed mouse combination ("Shift + right click") has no "Hold"/"Press" before it and is left alone.
# Q and Space for the log and sleep lines ("Put them down first (Q).", "hold Space to wake early"; screens and keys check 23 Nov 2026).
const PROMPT_LETTERS := {"E": "interact", "F": "open", "Z": "lie", "I": "inventory", "R": "turn_piece", "Tab": "character", "Shift": "run", "M": "map", "Q": "put_down_log", "Space": "jump"}
const MOVE_KEYS_TEXT := "W A S D"   # the first hint's movement keys, rewritten whole to the four bound keys
static var _prompt_regex: RegEx = null


# Rewrites the default key letters in a prompt or notice to the keys the player has bound: "Press E to gather" becomes
# "Press Q to gather" when interact is Q. Text without these patterns, and unchanged keys, come back as they were.
static func localize(text: String) -> String:
	ensure_loaded()

	if _changed.is_empty() or text == "":
		return text

	if _prompt_regex == null:
		_prompt_regex = RegEx.create_from_string("\\b(?:(?:[Pp]ress|[Hh]old|[Tt]ap|with) |(?<=, )|(?<=\\())(Tab|Shift|Space|[EFZHIRMQ])\\b(?= to |,|;|\\)| twice| for | on | at | near | again| and |\\.|$)")

	if text.contains(MOVE_KEYS_TEXT):
		text = text.replace(MOVE_KEYS_TEXT, " ".join([label("move_forward"), label("move_left"), label("move_back"), label("move_right")]))

	var found: Array[RegExMatch] = _prompt_regex.search_all(text)
	found.reverse()

	for hit in found:
		var letter: String = hit.get_string(1)
		text = text.substr(0, hit.get_start(1)) + label(PROMPT_LETTERS[letter]) + text.substr(hit.get_end(1))

	return text
