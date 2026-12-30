extends SceneTree

# The town market (food plan F4; F4a: the stalls). town.json works market_stall_N: the Sales stall blueprint (514), laid beside the warehouse
# (the trade quarter) after the inn and the warehouse stand, spots outside the warehouse plan's box, each row a different first spot, 4 stalls
# and 2 more a growth stage (min_stage), not counted as buildings. ServerTown lays them as trade stations (_trade_stations, _place_beside);
# a placement picture is a Lane A job.
#   godot --headless --path . --script res://src/worldgen/tools/test_market_food.gd

const TownScript := preload("res://src/stream/server_town.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town.json"))
	var bps: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json"))
	var works: Dictionary = cfg["works"]
	var plan: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(str(cfg["works"]["warehouse"]["plan"])))
	var box: Array = [1000.0, 1000.0, -1000.0, -1000.0]   # [x0, z0, x1, z1] of the warehouse plan's pieces

	for pc in plan["pieces"]:
		box = [minf(box[0], float(pc["dx"])), minf(box[1], float(pc["dz"])), maxf(box[2], float(pc["dx"])), maxf(box[3], float(pc["dz"]))]

	var rows: Array = works.keys().filter(func(w): return str(w).begins_with("market_stall_"))
	var stages: Dictionary = {}
	var firsts: Array = []
	var bp_ok: bool = false

	var row: Dictionary = bps["blueprints"].get("sales_stall", {})
	bp_ok = int(row.get("number", 0)) == 514 and str(row.get("structure", "")) == "sales_stall"

	check(bp_ok, "blueprint 514 is the Sales stall")
	var shops: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/shops.json"))
	var hob: Dictionary = shops.get("shops", shops).get("hob", {})
	check((hob.get("stock", []) as Array).has("fibre_cloth") and (hob.get("stock_rules", {}) as Dictionary).has("fibre_cloth"), "Hob sells fibre cloth: the stall's cloth has a seller (no town loom yet)")
	check((cfg["make_parts"] as Array).has("copper_nails"), "the town makes the stall's copper nails")
	check(rows.size() == 8, "8 market stall rows (%d)" % rows.size())

	for w in rows:
		var wc: Dictionary = works[w]
		var k: int = int(wc.get("min_stage", 0))
		stages[k] = int(stages.get(k, 0)) + 1
		firsts.append(str(wc["spots"][0]))
		var outside: bool = true

		for s in wc["spots"]:
			var x: float = float(s[0])
			var z: float = float(s[2])
			outside = outside and (x < float(box[0]) - 1.0 or x > float(box[2]) + 1.0 or z < float(box[1]) - 1.0 or z > float(box[3]) + 1.0)

		check(int(wc["bp_n"]) == 514 and str(wc["near"]) == "warehouse" and (wc["after_works"] as Array) == ["inn", "warehouse"] and wc.has("station") and bool(wc.get("on_ground", false)), "%s: a stall beside the warehouse, after the inn and the warehouse" % w)
		check(outside, "%s: every spot is outside the warehouse's box (1 m clear)" % w)
		check((cfg["expand"]["not_buildings"] as Array).has(w), "%s: not a building for the growth stages" % w)

	check(int(stages.get(0, 0)) == 4 and int(stages.get(1, 0)) == 2 and int(stages.get(2, 0)) == 2, "4 stalls, 2 more at stage 1, 2 more at stage 2 (%s)" % str(stages))
	var unique: Dictionary = {}

	for f in firsts:
		unique[f] = true

	check(unique.size() == firsts.size(), "each row tries a different spot first")
	var town = TownScript.new()
	town.cfg = cfg
	var st: Array = town._trade_stations()
	check(rows.all(func(w): return st.has(w)), "ServerTown lays them as stations")
	print("test_market_food: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
