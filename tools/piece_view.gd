extends Node3D

# A placed piece from src/client/piece_look.gd for tools/shot_node.gd (Kathleen): four views of one piece, offline with the real meshes and textures.
#   godot --path . --script res://tools/shot_node.gd -- --script=res://tools/piece_view.gd --piece=rough_bed   (add --building for a function of building_look.gd, e.g. --piece=leanto --building) --out=C:/temp/bed.png --height=1.6 --pitch=-30
#   --look=sturdy_double_door_open draws a structures.json look exactly as the game does (src/client/look_table.gd: its builder and typed arguments).
#   --args=brick,45.0 or --args=sturdy,double,true or --args="Vector3(0.9, 0.64, 0.5)": each value is read as GDScript (true, 4, 1.5, Vector3(...)); a bare word stays text.

const PieceLook := preload("res://src/client/piece_look.gd")
const BuildingLook := preload("res://src/client/building_look.gd")
const LookTable := preload("res://src/client/look_table.gd")


func _init() -> void:
	var piece: String = "rough_bed"
	var look: String = ""
	var from_building: bool = false
	var args: Array = []

	for a in OS.get_cmdline_user_args():
		if a.begins_with("--piece="):
			piece = a.trim_prefix("--piece=")
		elif a.begins_with("--look="):
			look = a.trim_prefix("--look=")
		elif a.begins_with("--args="):
			args = _typed(a.trim_prefix("--args="))      # arguments for the builder, e.g. --piece=tier_panel --args=brick
		elif a == "--building":
			from_building = true      # the function is in building_look.gd (lean-to, forges, chest, bed...) and not in piece_look.gd

	if look != "":
		if not LookTable.has_look(look):
			push_error("piece_view: look_table.gd has no look " + look)
			return

		add_child(LookTable.build(look))
		return

	var looks: Object = BuildingLook if from_building else PieceLook   # static builders are called by name

	if not looks.has_method(piece):
		push_error("piece_view: PieceLook has no function " + piece)
		return

	add_child(looks.callv(piece, args))


# The --args values split at the commas outside brackets, each read as GDScript, a bare word (brick, double) kept as text.
static func _typed(text: String) -> Array:
	var out: Array = []
	var depth: int = 0
	var from: int = 0

	for i in text.length() + 1:
		var c: String = text[i] if i < text.length() else ","

		if c == "(":
			depth += 1
		elif c == ")":
			depth -= 1
		elif c == "," and depth == 0:
			var word: String = text.substr(from, i - from).strip_edges()
			from = i + 1

			if word.is_valid_identifier() and not (word in ["true", "false"]):
				out.append(word)
			elif word != "":
				out.append(str_to_var(word))

	return out
