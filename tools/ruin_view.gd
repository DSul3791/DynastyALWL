extends Node3D

# A whole ruin (src/stream/server_ruins.gd pieces_of, docs/design/RUIN_GHOSTS.md) for tools/shot_node.gd: its stone pieces laid as the game lays
# them, on flat ground, offline with the real looks (look_table.gd). --cell=x,z picks which ruin (the seed chooses its standing walls), --seed= the world seed.
#   godot --path . --script res://tools/shot_node.gd -- --script=res://tools/ruin_view.gd --out=/tmp/ruin.png --height=4 --pitch=-35 --cell=3,5

const RuinsScript := preload("res://src/stream/server_ruins.gd")
const LookTable := preload("res://src/client/look_table.gd")


func _init() -> void:
	var cell: Vector2i = Vector2i(3, 5)
	var ruins: RefCounted = RuinsScript.new()
	ruins.setup("")

	for a in OS.get_cmdline_user_args():
		if a.begins_with("--cell="):
			var xz: PackedStringArray = a.trim_prefix("--cell=").split(",")
			cell = Vector2i(int(xz[0]), int(xz[1])) if xz.size() == 2 else cell
		elif a.begins_with("--seed="):
			ruins.world_seed = int(a.trim_prefix("--seed="))

	for piece in ruins.pieces_of(cell, Vector2.ZERO, 0.0):
		var node: Node3D = LookTable.build(str(piece[0]))
		node.position = Vector3((piece[1] as Vector2).x, -0.15, (piece[1] as Vector2).y)   # set into the ground as the game lays it
		node.rotation.y = deg_to_rad(float(piece[2]))   # as the world items are turned (inventory_view.gd)
		add_child(node)
