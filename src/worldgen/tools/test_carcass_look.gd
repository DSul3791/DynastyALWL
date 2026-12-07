extends SceneTree

# The carcass parts keep their shape when turned (carcass_look.gd _part): a deer's legs lie out sideways as thin sticks and its neck reaches forward, instead of
# standing up as flat planks (Basis.scaled() scaled along the parent's axes after the turn, until 4 Nov 2026).
#   godot --headless --path . --script res://src/worldgen/tools/test_carcass_look.gd

const CarcassLook := preload("res://src/client/carcass_look.gd")
const AnimalView := preload("res://src/client/animal_view.gd")

var _fails: int = 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		print("FAIL ", what)


func _box(node: MeshInstance3D) -> AABB:
	return node.transform * node.mesh.get_aabb()


func _init() -> void:
	var deer: Node3D = CarcassLook.build("deer")
	var d: Dictionary = CarcassLook.row("deer")
	var parts: Array = deer.get_children()
	# children: body, belly, four legs, neck, head, then antlers and tail
	for i in range(2, 6):
		var leg: AABB = _box(parts[i])
		_check(leg.size.x > float(d["legs"]) * 0.8, "leg %d lies out sideways, about a leg long (%.2f)" % [i - 1, leg.size.x])
		_check(leg.size.y < float(d["legs"]) * 0.3, "leg %d is a stick, not standing up (%.2f tall)" % [i - 1, leg.size.y])
		_check(leg.size.z < float(d["legs"]) * 0.2, "leg %d is thin (%.2f deep)" % [i - 1, leg.size.z])

	var neck: AABB = _box(parts[6])
	_check(neck.size.z > float(d["neck"]) * 0.8, "neck reaches forward (%.2f)" % neck.size.z)
	_check(neck.size.y < float(d["width"]) * 0.7, "neck lies low (%.2f tall)" % neck.size.y)
	deer.free()

	# Every animal's body is named for it, never a bare "Carcass" (Dave 25 Nov 2026, R-HUNT-DEAD-NAME: "it should say Dead WhateverAnimalItwas").
	var animals: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/animals/animals.json"))
	var named: int = 0

	for sp in animals["species"]:
		var called: String = CarcassLook.dead_name(sp)
		_check(called.begins_with("Dead ") and called != "Dead animal" and called.to_lower().find("carcass") < 0, "%s's body is named for it (%s)" % [sp, called])
		named += 1

	_check(named >= 40, "every species was named (%d)" % named)
	_check(CarcassLook.dead_name("deer") == "Dead deer", "a deer's body is Dead deer (%s)" % CarcassLook.dead_name("deer"))
	_check(CarcassLook.dead_name("black_bear") == "Dead black bear", "a black bear's is Dead black bear (%s)" % CarcassLook.dead_name("black_bear"))
	_check(CarcassLook.dead_name("duck") == "Dead duck", "one duck, not Dead ducks (%s)" % CarcassLook.dead_name("duck"))
	_check(CarcassLook.dead_name("red_squirrel") == "Dead red squirrel", "a kind only carcass.json has reads its id (%s)" % CarcassLook.dead_name("red_squirrel"))
	_check(CarcassLook.dead_name("") == "Dead animal", "no kind at all is a Dead animal, not a Carcass (%s)" % CarcassLook.dead_name(""))

	# Every dead animal is drawn as its own kind, never another's (Dave 3 Dec 2026: "I caught a dead grouse in a trap, and when I threw it on the
	# ground to cut it up, it was a deer"; a species with no row here fell back to the deer). Each kind the server makes a carcass of, and each
	# animal kind the client draws, has its own row, and its body is drawn at that row's length.
	var _loaded: Dictionary = CarcassLook.row("deer")   # loads the rows
	var server: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/carcass.json"))
	var kinds: Array = (server["species"] as Dictionary).keys()

	for kind in AnimalView.KIND_OF_SPECIES.values():
		if not (str(kind) in ["goblin", "goblin_raider", "bandit"]) and not kinds.has(kind):   # people leave remains, not a carcass
			kinds.append(kind)

	for kind in kinds:
		var own: bool = CarcassLook._rows.has(str(kind))
		_check(own, "a dead %s has its own look (carcass.json row), not the deer's" % kind)

		if own:
			var body: Node3D = CarcassLook.build(str(kind))
			var drawn: AABB = _box(body.get_child(0))
			var want: float = float(CarcassLook.row(str(kind))["len"])
			_check(absf(drawn.size.z - want) < want * 0.2, "a dead %s is drawn %.2f m long (its row: %.2f m)" % [kind, drawn.size.z, want])
			body.free()

	print("carcass look tests: %d failures" % _fails)
	quit(1 if _fails > 0 else 0)
