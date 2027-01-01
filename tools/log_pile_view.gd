extends Node3D

# A log pile as the game draws it (src/client/inventory_view.gd _dress_log_pile: the loose log's mesh in each LogPile slot, every other one end
# for end) for tools/shot_node.gd. Its yaw 90 view looks straight at the cut ends (Dave's log pile pictures, 1 Jan 2027).
#   godot --path . --script res://tools/shot_node.gd -- --script=res://tools/log_pile_view.gd --out=C:/temp/pile.png --height=2.2 --pitch=-10

const InventoryView := preload("res://src/client/inventory_view.gd")
const LogPile := preload("res://src/shared/log_pile.gd")
const LyingLogs := preload("res://src/shared/lying_logs.gd")
const COUNT := 15


func _init() -> void:
	var iv: Node = InventoryView.new()
	add_child(iv)
	var mesh: Mesh = iv.call("_log_mesh", "log_oak")
	var r: float = LyingLogs.LOG_R

	for i in range(COUNT):
		var piece: MeshInstance3D = MeshInstance3D.new()
		piece.mesh = mesh
		piece.position = LogPile.slot(i, r) + Vector3(float((i * 7) % 5 - 2) * 0.04, 0.0, 0.0)
		piece.rotation = Vector3(float((i * 3) % 7) * 0.9, PI if i % 2 == 1 else 0.0, 0.0)
		add_child(piece)
