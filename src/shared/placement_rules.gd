extends RefCounted

# Where a kit may be set down (data/items/structures.json), shared by the client's ghost and the server's check so
# both say the same thing. The server still decides; the ghost only shows it early: red when blocked.
# rows: world items as {"pos": Vector3, "state": int} (fires are states 1, 8, 9; structures 5, 6, 7).

const PATH := "res://data/items/structures.json"
const CHUNK_M := 256.0
const FarmRules := preload("res://src/shared/farm_rules.gd")   # a plot's square metres (bed_side, grid_points)
const StructureLookScript := preload("res://src/shared/structure_look.gd")
const NpcCamp := preload("res://src/shared/npc_camp.gd")   # nothing is put down round Edda and Hob's camp (data/npcs/camp.json keep_m)
const RockSkirt := preload("res://src/shared/rock_skirt.gd")   # the broken rock round a mountain rock: each piece of it blocks a blueprint
const BoulderWear := preload("res://src/shared/boulder_wear.gd")   # how big a worked piece of rock still is
const FIRE_STATES := StructureLookScript.CAMPFIRE_STATES   # every campfire row, lit or not: the server keeps every fire its gap away (was 1, 8 and 9 only)
const POT_FIRE_STATES := [1, 8, 9, 40]   # the small fires a campfire pot goes on (not the bonfire, 41)
const POT_ATTACH_M := 2.0
const STATION_HEIGHT_M := 1.6       # PROVISIONAL (PL-3): how tall a station or piece of furniture counts when checked against the walls round it (data height_m wins)
const SUPPORT_REACH_M := 0.6        # a station aimed this near a floor's top (above or below) stands on that floor
const LINE_FREE := ["wall_torch", "torch_sconce", "improved_torch_sconce", "iron_wall_lantern", "antler_mount", "tusk_mount", "fish_mount", "head_mount", "clan_map", "sign", "storage_sign", "wooden_hanging_lantern", "iron_hanging_lantern", "chandelier", "hide_rug", "wool_rug"]   # hung on or set into a wall, hung from above, or flat on the floor (a mat in a doorway): free of _stands_in
const LINE_KINDS := ["wall", "fence", "railing"]   # piece_kinds that stand along a line (_in_line)
const OVERLAP_SLACK_M := 0.05       # boxes that only touch (a chest on a floor, a bench against a wall) do not clash
const BED_GAP_M := 0.9              # PROVISIONAL: a bed's or plot's square metre stays this far from another's (1 m beds; a turned one may overlap its neighbour's corner a little)
const FLOOR_SKIP := ["attach_to", "needs_base_lift_m", "needs_running_water", "min_water_m", "walkover", "support", "shelter", "water"]   # PROVISIONAL (PL-1): what never stands on a building floor: what hangs on something, the sawmill and water wheel (their own rules), a fish trap, a path or bed in the soil, a mine prop, a lean-to, a well or pump
const WATER_BLOCK_M := 0.15          # water at least this deep under a kit blocks it
const FIRE_WATER_BLOCK_M := 0.05     # a fire cannot go on any visible water (Dave 2 Nov 2026)
const PILLAR_KIND := "pillar"        # structures.json piece_kind of a pillar (the buildables plan, batch B1c, Morgan 10 Nov 2026)
const BEAM_KIND := "beam"            # structures.json piece_kind of a flat timber beam (Dave 19 Dec 2026): it lies on pillar, wall and floor points (beam_spot)
const CEILING_TOP_M := 0.12          # a ceiling's top above its spot (piece_look floor_piece is 0.12 m thick), unless its row has top_m
const ANCHOR_REACH_M := 1.4          # the cursor's reach to an anchor
const ANCHOR_TIE_M := 0.05           # anchors this close across the ground are one point; the one at the cursor's height wins
const ANCHOR_TAKEN_M := 0.2          # a pillar already this close to a pillar anchor takes it
const RAILING_KIND := "railing"      # structures.json piece_kind of a railing: on the edge of a foundation or a ceiling (buildables plan, batch B1b)
const WALL_CELL_M := 2.0             # a wall anchor holds a 2 m wall; a wider wall piece (the 4 m double doorway) spans two of them
const FENCE_KIND := "fence"          # structures.json piece_kind of a fence section or a gate (buildables plan, batch B2)
const FENCE_TURN_DEG := 45           # a fence turns in eighths of a circle; every other piece in quarters
const FENCE_TURNS := [0, 45, -45, 90, -90]   # how a new section may leave a standing section's end: straight on, or turned 45 or 90 degrees
const FENCE_TAKEN_M := 0.3           # a section already this close to a candidate's middle takes it
const WALL_TOP_KIND := "wall_top"    # structures.json piece_kind of a wall top (the Fortified battlement, Dave 10 Nov 2026): it sits on a wall's top
const WALL_HEIGHT_M := 2.4           # a wall's top above its spot unless its row has height_m (piece_look walls are 2.4 m)
const ROOF_PANEL_KIND := "roof_panel"   # structures.json piece_kind of a sloped roof panel (Crude - Roof 45 and 65, BUG-011): it rests by either end on a wall top, a ceiling edge or another panel's end
const ROOF_HIP_KIND := "roof_hip"     # structures.json piece_kind of a roof corner (GOALS-REPAIR A-37): a hip over a building's corner, two sloped faces meeting the panels on both sides
const ROOF_GABLE_KIND := "roof_gable"  # structures.json piece_kind of a gable end (5 Dec 2026): the upright fill on a wall top under a roof's open end (roof_gable_pick)
const ROOF_TRI_KIND := "roof_tri"     # structures.json piece_kind of a triangle roof (Dave 20 Dec 2026, R-BUILD-TRIANGLES): over a triangle foundation, its low side on pillar or wall tops (tri_roof_spot)
# A roof_hip row with "valley": true is an inside corner (Dave 5 Dec 2026): the same square and faces as a hip, meeting in a valley instead (roof_hip_pick).
const ROOF_PANEL_WIDTH_M := 2.0      # a panel is as wide as a wall (and a ceiling cell), so a row of them roofs a wall's length
const ROOF_ROW_REACH_M := 6.0        # roof edges are looked for only on pieces this near the cursor (an edge within ANCHOR_REACH_M, or a panel middle with its run and a wall cell)
const FACING_COS := 0.7071          # a roof panel rises across an edge the player faces within 45 degrees of (cos 45)
const ROOF_BURY_M := 0.1             # a panel's low edge may sink this far into the ground before it is "buried"
const DOOR_ATTACH := "doorway"       # structures.json attach_to of a door (BUGLIST-002): it hangs in the opening of a doorway frame, whose row has "opening"
const DOORWAY_HEIGHT_M := 2.0        # a doorway's clear height: the cursor is "in" the opening from the frame's foot up to here
const DOORWAY_ROW_REACH_M := 4.0     # frames are looked for only this near the cursor across the ground (half a 4 m double frame and the reach to its edge)
const DOOR_TAKEN_M := 0.3            # a door this close to a frame's spot already hangs in it
const WINDOW_ATTACH := "window"       # structures.json attach_to of a Metal window (Dave 18 Dec 2026): it sits in the opening of a window wall, whose row has "glazing" ("2x4" or "2x2")
const SHUTTERS_ATTACH := "shutters"   # structures.json attach_to of Window shutters (QA #173, Dave 22 Dec 2026 "working shutters"): on a window wall of their "glazing", on the face the player aims at
const SHUTTERS_TAKEN_M := 0.4   # one set of shutters a window: the two faces of the thickest window wall (0.3 m) are within it
const GLAZING_NAMES := {"2x4": "a Metal window 2x4", "2x2": "a Metal window 2x2"}
const SHUTTER_NAMES := {"2x4": "Window shutters 2x4", "2x2": "Window shutters 2x2"}
const OPENING_DOORS := {"single": "a door", "double": "a double door", "single_arched": "an arched door", "double_arched": "a double arched door", "barn": "barn doors"}   # Dave 13 Nov 2026: "single" is never said, it is implied


static func load_config() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


# The structure a kit places (its row with "kind" added), {} for the campfire kit and for anything else.
static func structure_of_kit(cfg: Dictionary, kit_id: String) -> Dictionary:
	for kind in cfg.get("structures", {}):
		var def: Dictionary = cfg["structures"][kind]

		if str(def.get("kit", "")) == kit_id:
			var out: Dictionary = def.duplicate()
			out["kind"] = kind
			return out

	return {}


# A station, furniture or a fire aimed at a foundation's or a ceiling's top stands on it (support_top); anything else not a building piece keeps its spot.
# A foundation with nothing of its kind to go beside or on stays where it is aimed, turned as the player faces (Dave 19 Nov 2026: "the first foundation
# should be able to be placed anywhere facing any direction"). Other building pieces (structures.json "piece": true) with nothing to snap to click to a
# grid: x and z to the piece's snap_m (else piece_snap_m) metres, the turn to a quarter circle (PROVISIONAL FF-1). A wall or floor near a foundation
# (rows: {"pos", "state", "yaw"}) snaps to the nearest of the foundation's anchors instead, turned with it (local_of, world_of), and stands on its top; a pillar snaps to the middle or a corner of a foundation or a ceiling
# (pillar_anchors). Where two bases offer the same point (a ceiling laid on a foundation), the one whose top is nearest the cursor's height
# wins. Anything else keeps its spot and turn. `mode` is a roof panel's rise or fall from where it rests (0 rises, 1 falls: roof_panel_spot), or a
# roof corner's shape where no panel beside it decides (0: 45, 1: 65: roof_hip_pick).
# `free` is free placement (Dave 16 Dec 2026, R-BUILD-SNAP-TOGGLE: "we need to be able to toggle snapping. allowing a free placement mode"): a piece
# keeps the aimed spot and the player's exact turn. It still stands on the foundation or floor under the aim (support_top), else on the ground. Doors,
# pots, platters, roof panels, roof corners, gables and wall tops always snap: they cannot stand free. The checks after snap (blocked, ground) are the same.
# Returns [spot, yaw in degrees, on_foundation].
static func snap(cfg: Dictionary, kit_id: String, spot: Vector3, yaw_deg: int, rows: Array = [], mode: int = 0, free: bool = false) -> Array:
	var def: Dictionary = structure_of_kit(cfg, kit_id)

	if str(def.get("attach_to", "")) == "fire":
		return [pot_spot(spot, rows), yaw_deg, false]

	if str(def.get("attach_to", "")) == "table":   # a Serving Platter: onto the table top under it (rows with yaw: the tables near)
		var top: Vector3 = table_spot(cfg, def, spot, rows)
		return [spot if is_nan(top.y) else top, yaw_deg, not is_nan(top.y)]

	if in_frame(def):   # a door or a Metal window: into the nearest doorway or window frame, at its spot and turn (blocked() says why when it does not fit)
		var fit: Dictionary = doorway_fit(cfg, def, spot, rows)
		return [spot, yaw_deg, false] if is_nan((fit["spot"] as Vector3).y) else [fit["spot"], int(fit["yaw"]), true]

	if bool(def.get("post_hang", false)):
		var on_post: Array = post_hang_spot(cfg, spot, yaw_deg, rows)

		if not on_post.is_empty():
			return on_post

	if def.is_empty() or not bool(def.get("piece", false)):   # a fire on a foundation (Dave 10 Nov 2026); a station or furniture on a foundation or an upper floor (Dave 17 Nov 2026)
		var top: float = support_top(cfg, spot, rows, not def.is_empty()) if def.is_empty() or stands_on_floor(def) else NAN

		if bool(def.get("floor_grid", false)) and not free:   # stairs: the top end first (R-BUILD-STAIR-TOP), then the floor under the foot
			var hung: Array = stair_top_spot(cfg, def, Vector3(spot.x, top, spot.z), yaw_deg, rows, false, true) if not is_nan(top) and spot.y < top - 0.05 else []

			if not hung.is_empty():
				return hung   # aimed from below at a ceiling's underside near its edge: the flight comes up to that edge

			var climbed: Array = stair_top_spot(cfg, def, Vector3(spot.x, spot.y if is_nan(top) else top, spot.z), yaw_deg, rows, not is_nan(top))

			if not climbed.is_empty():
				return climbed

		if not is_nan(top) and bool(def.get("floor_grid", false)) and not free:
			var gridded: Array = floor_grid_spot(cfg, def, spot, yaw_deg, rows, top)

			if not gridded.is_empty():
				return gridded

		if str(def.get("look", "")) == "ladder" and not free:   # a ladder: flat against a wall's face, a ceiling's edge or a beam (R-BUILD-SNAP-ALL)
			var leaned: Array = ladder_spot(cfg, spot, rows)

			if not leaned.is_empty():
				var under_it: float = support_top(cfg, leaned[0], rows, true)
				return [leaned[0], int(leaned[1]), false] if is_nan(under_it) else [Vector3((leaned[0] as Vector3).x, under_it, (leaned[0] as Vector3).z), int(leaned[1]), true]

		return [spot, yaw_deg, false] if is_nan(top) else [Vector3(spot.x, top, spot.z), yaw_deg, true]

	if free and bool(def.get("foundation", false)):
		return [spot, posmod(yaw_deg, 360), false]   # placed like the first foundation

	if free and not (str(def.get("piece_kind", "")) in FREE_NEVER):
		var under: float = support_top(cfg, spot, rows, true)
		return [spot, posmod(yaw_deg, 360), false] if is_nan(under) else [Vector3(spot.x, under, spot.z), posmod(yaw_deg, 360), true]

	if bool(def.get("foundation", false)):   # a foundation beside another of its kind takes its height and its edge (Dave 4 Nov 2026)
		var stacked: Array = foundation_stack(def, spot, rows)

		if not stacked.is_empty():
			return stacked

		var beside: Array = foundation_neighbor(def, spot, rows, cfg)
		var under: Array = foundation_under(cfg, def, spot, rows)

		if not under.is_empty() and (beside.is_empty() or Vector2(spot.x - (under[0] as Vector3).x, spot.z - (under[0] as Vector3).z).length() < Vector2(spot.x - (beside[0] as Vector3).x, spot.z - (beside[0] as Vector3).z).length()):
			return under

		if not beside.is_empty():
			return beside

		return [spot, posmod(yaw_deg, 360), false]   # the first foundation: anywhere, facing the player's way

	var piece_kind: String = str(def.get("piece_kind", ""))

	if piece_kind == WALL_TOP_KIND:
		var crown: Array = wall_top_spot(cfg, spot, rows)

		if not crown.is_empty():
			return crown

	if piece_kind == ROOF_PANEL_KIND:
		var rested: Array = roof_panel_spot(cfg, def, spot, yaw_deg, mode, rows)

		if not rested.is_empty():
			return rested

	if piece_kind == ROOF_TRI_KIND:
		var tri: Array = tri_roof_spot(cfg, def, spot, yaw_deg, rows)
		return [spot, posmod(yaw_deg, 360), false] if tri.is_empty() else tri   # never free on the ground: the server refuses it

	if piece_kind == ROOF_HIP_KIND or piece_kind == ROOF_GABLE_KIND:
		var hip: Array = roof_hip_pick(cfg, def, spot, mode, rows, yaw_deg)

		if not hip.is_empty():
			return [hip[0], hip[1], true]

	var step: int = FENCE_TURN_DEG if piece_kind == FENCE_KIND else 90
	var turned: int = posmod(int(round(float(yaw_deg) / float(step))) * step, 360)

	if piece_kind == BEAM_KIND:
		var laid: Array = beam_spot(cfg, def, spot, turned, rows)

		if not laid.is_empty():
			return laid

	if piece_kind != "":
		var best: Array = []   # [spot, yaw, ground distance]
		var held: Array = []   # the same for a pillar point that already holds a pillar: used only when no free point is near (blocked says "close")
		var gables: Array = gables_within(cfg, rows, spot, HANG_NEAR_M) if piece_kind == "wall" or piece_kind == "floor" else []   # a wall may hang under one, and never rests on a wall that does (wall_hangs)

		for row in rows:
			var base: Dictionary = structure_of_state(cfg, int(row["state"]))
			var anchors: Array = []

			if piece_kind == PILLAR_KIND:
				anchors = pillar_anchors(base)
			elif piece_kind == RAILING_KIND:
				anchors = edge_anchors(base)
			elif piece_kind == FENCE_KIND and str(base.get("piece_kind", "")) == "floor" and not bool(base.get("foundation", false)) and spot.y >= float(row["pos"].y) - SNAP_ALL_BELOW_M:   # a fence on a ceiling's edge, as a railing (R-BUILD-SNAP-ALL); a ground aim under it stays on the ground
				anchors = edge_anchors(base)
			elif bool(base.get("foundation", false)):
				anchors = base.get("anchors", {}).get("wall" if piece_kind == FENCE_KIND else (TRI_FLOOR_KEY if piece_kind == "floor" and is_triangle(def) else piece_kind), [])   # a fence or gate stands on a foundation's edge like a wall (Dave 19 Dec 2026, the barn's stall gates)

				if piece_kind == "wall":
					anchors = span_anchors(anchors, float(def.get("footprint_x", WALL_CELL_M)))

			if anchors.is_empty() or (piece_kind == PILLAR_KIND and str(base.get("piece_kind", "")) == PILLAR_KIND and spot.y < float(row["pos"].y) + anchor_top(base) * PILLAR_STACK_FROM):
				continue

			var local: Vector2 = local_of(row, spot)
			var base_yaw: float = float(row.get("yaw", 0.0))
			var own_turn: int = posmod(int(round(base_yaw)) + int(round((float(yaw_deg) - base_yaw) / float(step))) * step, 360)   # an anchor with no turn of its own: the player's, in quarter turns of the base

			if absf(local.x) > float(base.get("footprint_x", 4.0)) * 0.5 + 1.0 or absf(local.y) > float(base.get("footprint_z", 4.0)) * 0.5 + 1.0:
				continue

			for anchor in anchors:
				var d: float = local.distance_to(Vector2(float(anchor[0]), float(anchor[1])))

				if d >= ANCHOR_REACH_M:
					continue

				var flat: Vector2 = world_of(row, Vector2(float(anchor[0]), float(anchor[1])))
				var at: Vector3 = Vector3(flat.x, row["pos"].y + anchor_top(base), flat.y)
				var anchor_turn: int = posmod(int(round(float(anchor[2]) + base_yaw)), 360) if anchor.size() > 2 else own_turn

				if piece_kind == PILLAR_KIND and _pillar_at(cfg, at, rows):
					if held.is_empty() or d < float(held[2]):
						held = [at, anchor_turn, d]

					continue

				var heights: Array = [at.y]

				if piece_kind == "floor" and bool(base.get("foundation", false)):
					heights.append_array(wall_tops_by(cfg, at, rows, gables))
				elif piece_kind == "wall" and bool(base.get("foundation", false)):
					heights.append_array(storey_tops_at(cfg, at, rows, gables))   # a wall over a wall: on the lower wall's top or the ceiling on it
					heights.append_array(gable_hangs_at(cfg, at, gables, float(def.get("height_m", WALL_HEIGHT_M))))   # or hung under a gable: its top on the gable's foot (newWallPlan.md 4 item 10)

				for h in heights:
					var here: Vector3 = Vector3(at.x, float(h), at.z)

					if piece_kind == "floor" and _floor_at(cfg, here, rows):
						continue   # a ceiling already lies there: never offered again, so the free cell beside it can win (QA #130)

					if best.is_empty() or d < float(best[2]) - ANCHOR_TIE_M or (d <= float(best[2]) + ANCHOR_TIE_M and absf(here.y - spot.y) < absf((best[0] as Vector3).y - spot.y)):
						best = [here, anchor_turn, d]

		if piece_kind == PILLAR_KIND:   # a pillar on a wall's top (its ends and its cells' middles) or a flat beam's ends (R-BUILD-SNAP-ALL)
			for on_top in pillar_on_tops(cfg, spot, rows):
				if best.is_empty() or float(on_top[2]) < float(best[2]) - ANCHOR_TIE_M or (float(on_top[2]) <= float(best[2]) + ANCHOR_TIE_M and absf((on_top[0] as Vector3).y - spot.y) < absf((best[0] as Vector3).y - spot.y)):
					best = on_top

		if piece_kind == PILLAR_KIND:   # a pillar also hangs under a ceiling, a wall or a pillar, and a ground aim looks up for one (newWallPlan.md, D12)
			for hang in pillar_hangs(cfg, def, spot, rows):
				if best.is_empty() or float(hang[2]) < float(best[2]) - ANCHOR_TIE_M or (float(hang[2]) <= float(best[2]) + ANCHOR_TIE_M and float(hang[3]) < (float(best[3]) if best.size() > 3 else absf((best[0] as Vector3).y - spot.y))):   # a hang's height gap is to its point (the underside, an aim) or its foot (a re-snap where it stands), whichever is nearer; a stand's is to its foot
					best = hang

		if piece_kind == "floor":   # a ceiling on a pillar's top, foundation or not (Dave 19 Dec 2026): when nearer, or at a height nearer the cursor's
			var held_up: Array = ceiling_on_pillars(cfg, spot, rows)

			if not held_up.is_empty() and (best.is_empty() or float(held_up[2]) < float(best[2]) - ANCHOR_TIE_M or (float(held_up[2]) <= float(best[2]) + ANCHOR_TIE_M and absf((held_up[0] as Vector3).y - spot.y) < absf((best[0] as Vector3).y - spot.y))):
				best = held_up

		if piece_kind == "floor":   # a ceiling beside a standing ceiling, near a foundation (R-BUILD-CEILING-REACH): when nearer than any foundation cell
			var hung: Array = ceiling_beside(cfg, spot, rows, def)

			if not hung.is_empty() and (best.is_empty() or float(hung[2]) < float(best[2]) - ANCHOR_TIE_M or absf((hung[0] as Vector3).y - spot.y) < absf((best[0] as Vector3).y - spot.y) - CEILING_STOREY_M):   # or a storey nearer the cursor's height (QA #130: aimed at a ceiling's top near its edge, the floor under it won)
				best = hung

		if piece_kind == "floor" or piece_kind == "wall":   # every building piece snaps to every other (Dave 30 Dec 2026, R-BUILD-SNAP-ALL): on, beside or along any piece, foundation or not
			for joined in (ceiling_on_pieces(cfg, def, spot, rows, gables) if piece_kind == "floor" else wall_on_pieces(cfg, def, spot, rows, gables)):
				if best.is_empty() or float(joined[2]) < float(best[2]) - ANCHOR_TIE_M or (float(joined[2]) <= float(best[2]) + ANCHOR_TIE_M and absf((joined[0] as Vector3).y - spot.y) < absf((best[0] as Vector3).y - spot.y)):
					best = joined

		if best.is_empty():
			best = held

		if not best.is_empty():
			return [best[0], best[1], true]

	var joined: Array = _join(cfg, piece_kind, spot, rows)

	if not joined.is_empty():
		return [Vector3(joined[0].x, spot.y, joined[0].z), int(joined[1]), false]

	var grid: float = maxf(float(def.get("snap_m", cfg.get("piece_snap_m", 1.0))), 0.1)
	return [Vector3(round(spot.x / grid) * grid, spot.y, round(spot.z / grid) * grid), turned, false]


# Every building piece snaps to every other building piece (Dave 30 Dec 2026, R-BUILD-SNAP-ALL: "all building peices should be able to snap to other
# building peices"; "ladders and ceilings should also be able to attach their bottoms or tops or sides to other pieces"). These two give the snap points
# of a square ceiling and of a wall on, beside or along the pieces near the cursor, with or without a foundation under them; the foundation anchors
# above (snap) give the same points where a foundation is, and the nearer point wins. Each returns [[spot, yaw, ground distance], ...] within
# ANCHOR_REACH_M of the cursor across the ground, at most one a point, never where its kind already lies. `gables`: gables_within near the cursor.
# Support (TODO B6): take-down (server _holds_up, _supported_ids) also traces every piece above down to the ground, and a ceiling held only by
# ceilings goes at most CEILING_SPAN_CELLS out from a held one (_span_ok), so a row never floats, and reaches out without end only by hung pillars (_pillar_stands).
const SNAP_ALL_BELOW_M := 1.0   # a point on a ceiling (its edge, the cell beside it) is offered only to a cursor at most this far below the ceiling
const SNAP_ALL_LOOK_M := 5.0   # rows this near the cursor across the ground are read (a 4 m piece's far cell and the reach to it)


# A square ceiling cell (2 m): beside the top line of a wall or a flat beam, on either side (its foot on the top); beside a roof panel's high edge on
# either side, past it or over the slope (QA #227 and Dave's player, 30 Dec 2026: "ceilings would not attach to the top of roof slopes"); beside a standing ceiling at its height, at
# most CEILING_SPAN_CELLS out from a ceiling something else holds (_span_ok, TODO B6 part B). Triangle ceilings keep beside_spots (ceiling_beside).
static func ceiling_on_pieces(cfg: Dictionary, def: Dictionary, spot: Vector3, rows: Array, gables: Array = []) -> Array:
	if is_triangle(def):
		return []

	var out: Array = []
	var seen: Dictionary = {}

	for row in rows:
		var pos: Vector3 = row["pos"]

		if Vector2(spot.x - pos.x, spot.z - pos.z).length() > SNAP_ALL_LOOK_M + 4.0:   # a 12 m beam's end cell lies 5 m from its middle
			continue   # the cheap test first: the ghost asks this every frame

		var base: Dictionary = structure_of_state(cfg, int(row["state"]))
		var kind: String = str(base.get("piece_kind", ""))
		var turn: float = deg_to_rad(float(row.get("yaw", 0.0)))
		var along: Vector2 = Vector2(cos(turn), -sin(turn))   # the piece's own x (a wall's run)
		var across: Vector2 = Vector2(sin(turn), cos(turn))   # its own z
		var yaw: int = posmod(int(round(float(row.get("yaw", 0.0)))), 360)
		var cells: Array = []   # [middle (Vector2), foot height]
		var low: float = pos.y - SNAP_ALL_BELOW_M   # the cursor's least height for these points (a ground aim never lifts a piece onto a top)

		if (kind == "wall" and not wall_hangs(cfg, row, gables, rows)) or kind == BEAM_KIND:   # a hung wall gives no top (wall_hangs)
			var top: float = pos.y + (BEAM_TOP_M if kind == BEAM_KIND else float(base.get("height_m", WALL_HEIGHT_M)))
			low = pos.y + (top - pos.y) * PILLAR_STACK_FROM   # aimed at least half way up it, as a pillar stacks

			for off in _cell_offsets(float(base.get("footprint_x", WALL_CELL_M))):
				for side in [-1.0, 1.0]:
					cells.append([Vector2(pos.x, pos.z) + along * off + across * (side * CEILING_HALF_M), top])
		elif kind == ROOF_PANEL_KIND:
			var rising: Vector2 = -across   # the panel's -Z, the way it rises (roof_connections)
			var edge: Vector2 = Vector2(pos.x, pos.z) + rising * float(base.get("run_m", ROOF_PANEL_WIDTH_M)) * 0.5
			var high: float = snappedf(pos.y + roof_panel_rise(base) * 0.5, 0.001)
			low = pos.y   # half way up the slope

			if spot.y >= low and Vector2(spot.x - edge.x, spot.z - edge.y).length() < ANCHOR_REACH_M + float(base.get("footprint_x", ROOF_PANEL_WIDTH_M)) * 0.5 + CEILING_HALF_M and not _floor_at(cfg, Vector3(edge.x + rising.x * CEILING_HALF_M, high - CEILING_TOP_M, edge.y + rising.y * CEILING_HALF_M), rows):   # a panel hung from a ceiling's edge: that ceiling is its top
				for off in _cell_offsets(float(base.get("footprint_x", ROOF_PANEL_WIDTH_M))):
					for side in [1.0, -1.0]:   # past the edge, and over the slope's top (its foot on the edge, the slope falling away under it)
						cells.append([edge + along * off + rising * (CEILING_HALF_M * side), high])
		elif kind == "floor" and not is_triangle(base) and not bool(base.get("foundation", false)):
			var wanted: bool = false

			for step in [Vector2(CEILING_CELL_M, 0.0), Vector2(-CEILING_CELL_M, 0.0), Vector2(0.0, CEILING_CELL_M), Vector2(0.0, -CEILING_CELL_M)]:
				var cell: Vector2 = world_of(row, step)
				cells.append([cell, pos.y])
				wanted = wanted or Vector2(spot.x - cell.x, spot.z - cell.y).length() < ANCHOR_REACH_M

			if wanted and not _span_ok(cfg, row, rows):   # at most CEILING_SPAN_CELLS out from a support (TODO B6 part B); asked only for a cell in reach (cost)
				cells.clear()

		if spot.y < low:
			continue

		for c in cells:
			var at: Vector3 = Vector3((c[0] as Vector2).x, snappedf(float(c[1]), 0.001), (c[0] as Vector2).y)
			var d: float = Vector2(spot.x - at.x, spot.z - at.z).length()
			var key: Vector3i = Vector3i(roundi(at.x * 10.0), roundi(at.y * 10.0), roundi(at.z * 10.0))

			if d >= ANCHOR_REACH_M or seen.has(key) or _floor_at(cfg, at, rows):
				continue

			seen[key] = true
			out.append([at, yaw, d])

	return out


# A wall: on the edge of a ceiling (any side, on its top), on a wall's top (stacked) or a flat beam's top line. A wall wider than a cell (the 4 m double
# doorway) takes only a line as long as itself (a wall top or a beam), centred on it. At a piece's foot (beside a wall's end, an end at a pillar) a wall
# lines up but stands on what is under it (_join): the ground's checks still apply to a wall on the ground.
static func wall_on_pieces(cfg: Dictionary, def: Dictionary, spot: Vector3, rows: Array, gables: Array = []) -> Array:
	var width: float = float(def.get("footprint_x", WALL_CELL_M))
	var wide: bool = width > WALL_CELL_M + 0.05
	var out: Array = []
	var seen: Dictionary = {}

	for row in rows:
		var pos: Vector3 = row["pos"]

		if Vector2(spot.x - pos.x, spot.z - pos.z).length() > SNAP_ALL_LOOK_M + 4.0:
			continue

		var base: Dictionary = structure_of_state(cfg, int(row["state"]))
		var kind: String = str(base.get("piece_kind", ""))
		var turn: float = deg_to_rad(float(row.get("yaw", 0.0)))
		var along: Vector2 = Vector2(cos(turn), -sin(turn))
		var across: Vector2 = Vector2(sin(turn), cos(turn))
		var yaw: int = posmod(int(round(float(row.get("yaw", 0.0)))), 360)
		var flat: Vector2 = Vector2(pos.x, pos.z)
		var length: float = float(base.get("footprint_x", WALL_CELL_M))
		var spots: Array = []   # [middle (Vector2), foot height, yaw]
		var low: float = pos.y - SNAP_ALL_BELOW_M

		if kind == "floor" and not is_triangle(base) and not bool(base.get("foundation", false)) and not wide and spot.y >= low and not _on_foundation(cfg, row, rows):   # a ceiling laid on a foundation: the ground floor's walls stand on the foundation (as storey_tops_at); the gate first (cost)
			var top: float = pos.y + anchor_top(base)
			var hx: float = float(base.get("footprint_x", CEILING_CELL_M)) * 0.5
			var hz: float = float(base.get("footprint_z", CEILING_CELL_M)) * 0.5
			spots = [[flat + across * hz, top, yaw], [flat - across * hz, top, yaw], [flat + along * hx, top, posmod(yaw + 90, 360)], [flat - along * hx, top, posmod(yaw + 90, 360)]]
		elif (kind == "wall" and not wall_hangs(cfg, row, gables, rows)) or kind == BEAM_KIND:   # a hung wall gives no top (wall_hangs)
			var top: float = pos.y + (BEAM_TOP_M if kind == BEAM_KIND else float(base.get("height_m", WALL_HEIGHT_M)))
			low = pos.y + (top - pos.y) * PILLAR_STACK_FROM

			if not wide or length >= width - 0.05:
				for off in (_cell_offsets(length) if not wide else [0.0]):
					spots.append([flat + along * off, top, yaw])

		if spot.y < low:
			continue

		for s in spots:
			var at: Vector3 = Vector3((s[0] as Vector2).x, snappedf(float(s[1]), 0.001), (s[0] as Vector2).y)
			var d: float = Vector2(spot.x - at.x, spot.z - at.z).length()
			var key: Vector3i = Vector3i(roundi(at.x * 10.0), roundi(at.y * 10.0), roundi(at.z * 10.0))

			if d >= ANCHOR_REACH_M or seen.has(key) or _wall_at(cfg, at, int(s[2]), rows):
				continue

			seen[key] = true
			out.append([at, int(s[2]), d])

	return out


# A foundation under the foot of a piece that stands free (R-BUILD-SNAP-ALL, Dave 30 Dec 2026: "foundations can only attach to the bottom of pieces as
# long as the foundation also connects properly to the ground"): a wall, railing, pillar or ground ceiling not on a foundation or a ceiling gets a
# foundation under it, its top at the piece's foot and the piece on one of the foundation's own anchors (wall/railing/fence: an edge; pillar: the middle or a
# corner; ceiling: a quarter), turned with the piece. Returns [spot, yaw, true] like foundation_neighbor (the height comes from the piece), so the
# server's ground reach for a foundation beside a foundation (off_ground BASE_REACH_M) holds it to the ground; [] when no such piece is near.
static func foundation_under(cfg: Dictionary, def: Dictionary, spot: Vector3, rows: Array) -> Array:
	if is_triangle(def) or not def.has("anchors"):
		return []

	var top_m: float = anchor_top(def)
	var best: Array = []
	var best_d: float = NEIGHBOR_REACH_M
	var near: Array = rows.filter(func(r): return Vector2(spot.x - float(r["pos"].x), spot.z - float(r["pos"].z)).length() < SNAP_ALL_LOOK_M + 4.0)   # read once (the ghost asks every frame)

	for row in near:
		var pos: Vector3 = row["pos"]

		if Vector2(spot.x - pos.x, spot.z - pos.z).length() > SNAP_ALL_LOOK_M or absf(pos.y - top_m - spot.y) > BASE_REACH_M:
			continue   # far, or its foot far above or below the aimed ground (an upper storey's ceiling never takes a ground aim)

		var base: Dictionary = structure_of_state(cfg, int(row["state"]))
		var kind: String = str(base.get("piece_kind", ""))
		var yaw: int = posmod(int(round(float(row.get("yaw", 0.0)))), 360)
		var picks: Array = []   # [local x, local z, foundation yaw]

		if (kind == "wall" or kind == RAILING_KIND or kind == FENCE_KIND) and float(base.get("footprint_x", WALL_CELL_M)) <= WALL_CELL_M + 0.05:   # a fence stands on a foundation's edge too (snap, Dave 19 Dec 2026)
			for a in def["anchors"].get("wall", []):
				picks.append([float(a[0]), float(a[1]), posmod(yaw - int(a[2]), 360)])
		elif kind == PILLAR_KIND:
			for a in pillar_anchors(def):
				picks.append([float(a[0]), float(a[1]), yaw])
		elif kind == "floor" and not bool(base.get("foundation", false)) and not is_triangle(base):
			for a in def["anchors"].get("floor", []):
				picks.append([float(a[0]), float(a[1]), yaw])

		if picks.is_empty() or _stands_on_base(cfg, row, near):
			continue

		for pk in picks:
			var f: float = deg_to_rad(float(pk[2]))
			var off: Vector2 = Vector2(cos(f), -sin(f)) * float(pk[0]) + Vector2(sin(f), cos(f)) * float(pk[1])   # world_of at the foundation's turn
			var at: Vector3 = Vector3(pos.x - off.x, snappedf(pos.y - top_m, 0.001), pos.z - off.y)
			var d: float = Vector2(spot.x - at.x, spot.z - at.z).length()

			if d < best_d and not _slab_overlaps(cfg, def, at, float(pk[2]), near):
				best_d = d
				best = [at, int(pk[2]), true]

	return best


# Whether a foundation `def` at `at`, turned `yaw` degrees, would overlap a standing foundation (sides and corners touching are fine).
static func _slab_overlaps(cfg: Dictionary, def: Dictionary, at: Vector3, yaw: float, rows: Array) -> bool:
	var probe: Dictionary = {"pos": at, "yaw": yaw}
	var points: Array = [Vector2.ZERO]

	for c in corners_of(def):
		points.append((c as Vector2) * 0.95)
		points.append((c as Vector2) * 0.5)

	for other in rows:
		var odef: Dictionary = structure_of_state(cfg, int(other["state"]))

		if not bool(odef.get("foundation", false)):
			continue

		if not is_triangle(def) and not is_triangle(odef):   # two squares: their boxes, at any turn
			if _boxes_meet(_box(def, Vector3(at.x, float(other["pos"].y), at.z), yaw), _box(odef, other["pos"], float(other.get("yaw", 0.0)))):
				return true

			continue

		for p in points:   # a triangle: sample points
			var w: Vector2 = world_of(probe, p)

			if covers(odef, local_of(other, Vector3(w.x, at.y, w.y)), -SIDE_MATCH_M):
				return true

		if covers(def, local_of(probe, other["pos"]), -SIDE_MATCH_M):
			return true

		for c in corners_of(odef):   # a standing triangle's corner pointing into the new slab
			var w: Vector2 = world_of(other, (c as Vector2) * 0.9)

			if covers(def, local_of(probe, Vector3(w.x, at.y, w.y)), -SIDE_MATCH_M):
				return true

	return false


# Whether a piece's foot rests on a foundation's or a ceiling's top (on its footprint or edge), or on a wall's, beam's or pillar's top.
static func _stands_on_base(cfg: Dictionary, row: Dictionary, rows: Array) -> bool:
	for other in rows:
		if other == row:
			continue

		var def: Dictionary = structure_of_state(cfg, int(other["state"]))

		if (bool(def.get("foundation", false)) or str(def.get("piece_kind", "")) == "floor") and absf(float(other["pos"].y) + anchor_top(def) - float(row["pos"].y)) < 0.05 and covers(def, local_of(other, row["pos"]), 0.05):
			return true

		var kind: String = str(def.get("piece_kind", ""))

		if kind in ["wall", BEAM_KIND, PILLAR_KIND]:   # stacked on a wall's, a beam's or a pillar's top: no ground under it to reach
			var top: float = float(other["pos"].y) + (BEAM_TOP_M if kind == BEAM_KIND else float(def.get("height_m", WALL_HEIGHT_M)))
			var local: Vector2 = local_of(other, row["pos"])

			if absf(top - float(row["pos"].y)) < 0.05 and absf(local.x) <= float(def.get("footprint_x", WALL_CELL_M)) * 0.5 + 0.05 and absf(local.y) <= 0.5:
				return true

	return false


# A ladder (4 m, rails along its own x) set flat against a piece near the cursor (R-BUILD-SNAP-ALL, Dave 30 Dec 2026: "ladders ... should also be able
# to attach their bottoms or tops or sides to other pieces"): against either face of a wall, along a ceiling's edge or a beam's side, so its top meets
# that edge. Only a piece the ladder can reach from the cursor's height: a wall face from its foot to its top, an edge whose top is within LADDER_REACH_M
# of the ladder's top. Its foot stands on what is under it (snap: support_top, else the ground). Returns [spot, yaw] or [].
const LADDER_HEIGHT_M := 4.0   # ladder_climb.gd HEIGHT_M
const LADDER_GAP_M := 0.1      # the rails' middle this far out from a face or an edge
const LADDER_REACH_M := 1.0    # how near the cursor (across the ground), and how near an edge's top to the ladder's top

static func ladder_spot(cfg: Dictionary, spot: Vector3, rows: Array) -> Array:
	var best: Array = []
	var best_d: float = LADDER_REACH_M

	for row in rows:
		var pos: Vector3 = row["pos"]

		if Vector2(spot.x - pos.x, spot.z - pos.z).length() > SNAP_ALL_LOOK_M + 4.0:
			continue

		var base: Dictionary = structure_of_state(cfg, int(row["state"]))
		var kind: String = str(base.get("piece_kind", ""))
		var turn: float = deg_to_rad(float(row.get("yaw", 0.0)))
		var along: Vector2 = Vector2(cos(turn), -sin(turn))
		var across: Vector2 = Vector2(sin(turn), cos(turn))
		var yaw: int = posmod(int(round(float(row.get("yaw", 0.0)))), 360)
		var lines: Array = []   # [middle, run (unit), half length, out (unit, away from the piece), yaw]

		if kind == "wall" or kind == BEAM_KIND:
			var top: float = pos.y + (BEAM_TOP_M if kind == BEAM_KIND else float(base.get("height_m", WALL_HEIGHT_M)))
			var reach_ok: bool = (spot.y >= pos.y - 0.5 and spot.y <= top) if kind == "wall" else absf(spot.y + LADDER_HEIGHT_M - top) <= LADDER_REACH_M

			if reach_ok:
				var half_z: float = float(base.get("footprint_z", 0.25)) * 0.5

				for side in [-1.0, 1.0]:
					lines.append([Vector2(pos.x, pos.z) + across * (side * half_z), along, float(base.get("footprint_x", WALL_CELL_M)) * 0.5, across * side, yaw])
		elif kind == "floor" and not is_triangle(base) and absf(spot.y + LADDER_HEIGHT_M - (pos.y + anchor_top(base))) <= LADDER_REACH_M:
			var hx: float = float(base.get("footprint_x", CEILING_CELL_M)) * 0.5
			var hz: float = float(base.get("footprint_z", CEILING_CELL_M)) * 0.5
			lines = [[Vector2(pos.x, pos.z) + across * hz, along, hx, across, yaw], [Vector2(pos.x, pos.z) - across * hz, along, hx, -across, yaw],
					[Vector2(pos.x, pos.z) + along * hx, across, hz, along, posmod(yaw + 90, 360)], [Vector2(pos.x, pos.z) - along * hx, across, hz, -along, posmod(yaw + 90, 360)]]

		for ln in lines:
			var run: Vector2 = ln[1]
			var t: float = clampf((Vector2(spot.x, spot.z) - (ln[0] as Vector2)).dot(run), -float(ln[2]), float(ln[2]))
			var flat: Vector2 = (ln[0] as Vector2) + run * t + (ln[3] as Vector2) * LADDER_GAP_M
			var d: float = Vector2(spot.x - flat.x, spot.z - flat.y).length()

			if d < best_d and (Vector2(spot.x, spot.z) - (ln[0] as Vector2)).dot(ln[3]) > -0.05:   # the cursor on this side of the face or past the edge
				best_d = d
				best = [Vector3(flat.x, pos.y if kind == "wall" else spot.y, flat.y), int(ln[4])]   # against a wall: its foot at the wall's foot

	return best


# A pillar on a wall's top (each end and each 2 m cell's middle) or on either end of a flat beam's top, only to a cursor at least half way up the
# piece (PILLAR_STACK_FROM, as a pillar on a pillar); never where a pillar stands. Returns [[spot, yaw, ground distance], ...] within ANCHOR_REACH_M.
static func pillar_on_tops(cfg: Dictionary, spot: Vector3, rows: Array) -> Array:
	var out: Array = []
	var gables: Array = []
	var gables_read: bool = false

	for row in rows:
		var pos: Vector3 = row["pos"]
		var far: float = Vector2(spot.x - pos.x, spot.z - pos.z).length()

		if far > SNAP_ALL_LOOK_M + 6.0:
			continue   # the cheap test first (a 12 m beam's end lies 6 m from its middle)

		var base: Dictionary = structure_of_state(cfg, int(row["state"]))
		var kind: String = str(base.get("piece_kind", ""))

		if (kind != "wall" and kind != BEAM_KIND) or far > float(base.get("footprint_x", WALL_CELL_M)) * 0.5 + ANCHOR_REACH_M:
			continue

		if kind == "wall" and not gables_read:
			gables = gables_within(cfg, rows, spot, HANG_NEAR_M)
			gables_read = true

		var top: float = pos.y + (BEAM_TOP_M if kind == BEAM_KIND else float(base.get("height_m", WALL_HEIGHT_M)))

		if spot.y < pos.y + (top - pos.y) * PILLAR_STACK_FROM or (kind == "wall" and wall_hangs(cfg, row, gables, rows)):
			continue

		var length: float = float(base.get("footprint_x", WALL_CELL_M))
		var offs: Array = [-length * 0.5, length * 0.5]

		if kind == "wall":
			offs.append_array(_cell_offsets(length))

		var turn: float = deg_to_rad(float(row.get("yaw", 0.0)))
		var along: Vector2 = Vector2(cos(turn), -sin(turn))

		for off in offs:
			var flat: Vector2 = Vector2(pos.x, pos.z) + along * float(off)
			var at: Vector3 = Vector3(flat.x, snappedf(top, 0.001), flat.y)
			var d: float = Vector2(spot.x - at.x, spot.z - at.z).length()

			if d < ANCHOR_REACH_M and not _pillar_at(cfg, at, rows):
				out.append([at, posmod(int(round(float(row.get("yaw", 0.0)))), 360), d])

	return out


# TODO B6 part B (coordinator pick B1, 31 Dec 2026; the number is Dave's R-BUILD-CEILING-REACH, 9 Dec 2026): a ceiling held only by other ceilings goes
# at most CEILING_SPAN_CELLS cells out from a ceiling that a wall, a beam, a roof top, a pillar or a foundation holds (except by hung pillars: _pillar_stands). `_span_ok`: whether a new cell beside
# ceiling `row` stays within that, i.e. a held ceiling lies within CEILING_SPAN_CELLS - 1 steps of `row` along ceilings at its height.
const CEILING_SPAN_CELLS := 3

static func _span_ok(cfg: Dictionary, row: Dictionary, rows: Array) -> bool:
	var y: float = float(row["pos"].y)
	var level: Array = rows.filter(func(r): return absf(float(r["pos"].y) - y) < 0.05 and str(structure_of_state(cfg, int(r["state"])).get("piece_kind", "")) == "floor" and not bool(structure_of_state(cfg, int(r["state"])).get("foundation", false)) and Vector2(float(r["pos"].x) - float(row["pos"].x), float(r["pos"].z) - float(row["pos"].z)).length() < CEILING_CELL_M * float(CEILING_SPAN_CELLS) + 0.1)
	var frontier: Array = [row]
	var seen: Dictionary = {(row["pos"] as Vector3): true}

	for depth in CEILING_SPAN_CELLS:
		var next: Array = []

		for c in frontier:
			if _ceiling_held(cfg, c, rows):
				return true

			for other in level:
				if not seen.has(other["pos"]) and absf((other["pos"] as Vector3).distance_to(c["pos"]) - CEILING_CELL_M) < 0.1:
					seen[other["pos"]] = true
					next.append(other)

		frontier = next

	return false


# Whether ceiling row `c` is held by something other than a ceiling: on a wall's or a flat beam's top along its side, beside a roof panel's high edge,
# on a pillar's top under it, or laid on a foundation.
static func _ceiling_held(cfg: Dictionary, c: Dictionary, rows: Array) -> bool:
	var cpos: Vector3 = c["pos"]
	var cdef: Dictionary = structure_of_state(cfg, int(c["state"]))

	for r in rows:
		var pos: Vector3 = r["pos"]

		if Vector2(pos.x - cpos.x, pos.z - cpos.z).length() > 7.0:
			continue

		var def: Dictionary = structure_of_state(cfg, int(r["state"]))
		var kind: String = str(def.get("piece_kind", ""))

		if kind == "wall" or kind == BEAM_KIND:
			var local: Vector2 = local_of(r, cpos)

			if absf(pos.y + (BEAM_TOP_M if kind == BEAM_KIND else float(def.get("height_m", WALL_HEIGHT_M))) - cpos.y) < 0.05 and absf(local.x) <= float(def.get("footprint_x", WALL_CELL_M)) * 0.5 + 0.05 and absf(absf(local.y) - CEILING_HALF_M) < 0.1:
				return true
		elif kind == PILLAR_KIND:   # a pillar whose foot stands on something (a pillar hung under the ceiling holds nothing up)
			if absf(pos.y + anchor_top(def) - cpos.y) < 0.05 and covers(cdef, local_of(c, pos), 0.05) and _pillar_stands(cfg, r, rows, 4):
				return true
		elif bool(def.get("foundation", false)):
			if absf(pos.y + anchor_top(def) - cpos.y) < 0.05 and covers(def, local_of(r, cpos), 0.05):
				return true
		elif kind == ROOF_PANEL_KIND:
			var turn: float = deg_to_rad(float(r.get("yaw", 0.0)))
			var rising: Vector2 = -Vector2(sin(turn), cos(turn))
			var edge: Vector2 = Vector2(pos.x, pos.z) + rising * float(def.get("run_m", ROOF_PANEL_WIDTH_M)) * 0.5
			var off: float = (Vector2(cpos.x, cpos.z) - edge).dot(rising)
			var side: float = absf((Vector2(cpos.x, cpos.z) - edge).dot(Vector2(cos(turn), -sin(turn))))

			if side <= float(def.get("footprint_x", ROOF_PANEL_WIDTH_M)) * 0.5 + 0.05 and absf(snappedf(pos.y + roof_panel_rise(def) * 0.5, 0.001) - cpos.y) < 0.05 and absf(absf(off) - CEILING_HALF_M) < 0.1:
				return true

	return false


# Whether pillar row `p` stands on a foundation's or a floor's top, a wall's or a beam's top, or (up to `depth` pillars down) on a pillar that does.
# shortcut: placement rules cannot read the ground, so a pillar on bare ground does not hold a cell for the span limit; a deck on ground pillars grows
# by the cells round each pillar's top (ceiling_on_pillars, Dave 19 Dec 2026: "pillars dont need foundations"). For the same reason a pillar hung under
# the last cell of a row still offers the free cells round its top (up to three), and another pillar hung under one of those offers more, so a row
# can reach out without limit, one hung pillar at a time: a known hole (bugs thread, 31 Dec 2026; reported to the coordinator, not Dave's ruling).
static func _pillar_stands(cfg: Dictionary, p: Dictionary, rows: Array, depth: int) -> bool:
	var foot: Vector3 = p["pos"]

	for r in rows:
		if r == p or Vector2(float(r["pos"].x) - foot.x, float(r["pos"].z) - foot.z).length() > 7.0:
			continue

		var def: Dictionary = structure_of_state(cfg, int(r["state"]))
		var kind: String = str(def.get("piece_kind", ""))
		var top: float = float(r["pos"].y) + (BEAM_TOP_M if kind == BEAM_KIND else (float(def.get("height_m", WALL_HEIGHT_M)) if kind == "wall" else anchor_top(def)))

		if absf(top - foot.y) > 0.05:
			continue

		if bool(def.get("foundation", false)) or kind == "floor":
			if covers(def, local_of(r, foot), 0.05):
				return true
		elif kind == "wall" or kind == BEAM_KIND:
			var local: Vector2 = local_of(r, foot)

			if absf(local.x) <= float(def.get("footprint_x", WALL_CELL_M)) * 0.5 + 0.05 and absf(local.y) <= 0.3:
				return true
		elif kind == PILLAR_KIND and depth > 0 and Vector2(float(r["pos"].x) - foot.x, float(r["pos"].z) - foot.z).length() < 0.1 and _pillar_stands(cfg, r, rows, depth - 1):
			return true

	return false


# Whether a floor row lies on a foundation's top (its foot at that top, over the foundation).
static func _on_foundation(cfg: Dictionary, row: Dictionary, rows: Array) -> bool:
	for other in rows:
		var def: Dictionary = structure_of_state(cfg, int(other["state"]))

		if bool(def.get("foundation", false)) and absf(float(other["pos"].y) + anchor_top(def) - float(row["pos"].y)) < 0.05 and covers(def, local_of(other, row["pos"]), 0.0):
			return true

	return false


# The middles of the 2 m cells along a line `length` metres long, from its middle (one cell: 0; a 4 m line: -1 and 1).
static func _cell_offsets(length: float) -> Array:
	var n: int = maxi(int(round(length / WALL_CELL_M)), 1)
	var out: Array = []

	for i in n:
		out.append((float(i) - float(n - 1) * 0.5) * WALL_CELL_M)

	return out


# Whether a wall already stands with its middle at `at` on the same line (`yaw` or the half turn).
static func _wall_at(cfg: Dictionary, at: Vector3, yaw: int, rows: Array) -> bool:
	for row in rows:
		if str(structure_of_state(cfg, int(row["state"])).get("piece_kind", "")) == "wall" and (row["pos"] as Vector3).distance_to(at) < ANCHOR_TAKEN_M and posmod(int(round(float(row.get("yaw", 0.0)))) - yaw, 180) == 0:
			return true

	return false


# A ceiling laid edge to edge beside a standing ceiling, at its height and turn, with no wall under it (Dave 9 Dec 2026, R-BUILD-CEILING-REACH:
# "ceilings need to be able to snap to other ceilings as long as there is a foundation withing 3 ceilings of space from it"): the free cell
# (2 m) beside a ceiling row nearest the cursor within JOIN_REACH_M, whose middle lies within CEILING_REACH_CELLS cells of a foundation's edge.
# [spot, yaw, ground distance], or [] when none is near. It stands on the building (on_base), so the ground's reach does not refuse it.
const CEILING_REACH_CELLS := 3
const CEILING_CELL_M := 2.0
const CEILING_STOREY_M := 1.0   # a ceiling cell beside wins over a nearer foundation point whose height is this much further from the cursor's

static func ceiling_beside(cfg: Dictionary, spot: Vector3, rows: Array, def: Dictionary = {}) -> Array:
	var best: Array = []

	for row in rows:
		var base: Dictionary = structure_of_state(cfg, int(row["state"]))

		if str(base.get("piece_kind", "")) != "floor" or bool(base.get("foundation", false)) or Vector2(spot.x - row["pos"].x, spot.z - row["pos"].z).length() > CEILING_CELL_M + JOIN_REACH_M:
			continue

		var spots: Array = []   # [middle, yaw]

		if is_triangle(def) or is_triangle(base):   # a triangle beside a ceiling, or a square beside a triangle: side to side (R-BUILD-TRIANGLES)
			spots = beside_spots(base, row, def)
		else:
			for step in [Vector2(CEILING_CELL_M, 0.0), Vector2(-CEILING_CELL_M, 0.0), Vector2(0.0, CEILING_CELL_M), Vector2(0.0, -CEILING_CELL_M)]:
				var flat: Vector2 = world_of(row, step)
				spots.append([Vector3(flat.x, float(row["pos"].y), flat.y), posmod(int(round(float(row.get("yaw", 0.0)))), 360)])

		for s in spots:
			var at: Vector3 = s[0]
			var d: float = Vector2(spot.x - at.x, spot.z - at.z).length()

			if d >= JOIN_REACH_M or (not best.is_empty() and d >= float(best[2])) or _floor_at(cfg, at, rows) or ((is_triangle(def) or is_triangle(base)) and _covered_at(cfg, at, rows, false)) or not _foundation_within(cfg, at, rows, CEILING_REACH_CELLS * CEILING_CELL_M):
				continue

			best = [at, int(s[1]), d]

	return best


# Triangle foundations and ceilings (Dave 19 Dec 2026, R-BUILD-TRIANGLES: "triangle foundations and ceilings ... one for every tier of each", sized
# from ARK Survival, whose triangle has the square's side). A structures.json row with "triangle": true is an equilateral triangle whose side is its
# footprint_x; its spot is its middle (the centroid) and one side faces its own +z, the other two that side turned 120 and 240 degrees
# (footprint_z covers it from the apex to that side, so box tests over-cover it). Its wall points are in its "anchors", its ceiling cells (four
# triangles of half the side, the middle one turned 180 degrees) under TRI_FLOOR_KEY.
const TRI_FLOOR_KEY := "tri_floor"
const TRI_SIDE_TURNS := [0.0, 120.0, 240.0]
const SIDE_MATCH_M := 0.05   # two sides this near in length meet side to side


static func is_triangle(def: Dictionary) -> bool:
	return bool(def.get("triangle", false))


# A triangle roof (Dave 20 Dec 2026, "We also have to have triangle roof pieces", R-BUILD-TRIANGLES): the plan of a triangle foundation of the same side,
# sloped up from its low side (its own +z side, the eave) to its apex (-z), at its row's slope_deg. Its spot is the triangle's middle at the eave's height.
# It lies over a triangle foundation of its side under the cursor (any storey up), its eave on one of that triangle's sides, at a height where a pillar
# or wall top stands at both ends of that side or a wall stands on it. Several fit: the one whose height is nearest the cursor's, then whose turn is
# nearest `yaw_deg` (a pavilion's roofs rise from the outer sides, where the posts stand, to the middle). [spot, yaw, true], or [] with none near.
const TRI_ROOF_AIM_M := 0.5     # the cursor may be this far outside the foundation's triangle
const TRI_ROOF_END_M := 0.35    # a pillar this near a side's end (across the ground) holds that end
const TRI_ROOF_TURN_M := 0.02   # a degree of turn away from `yaw_deg` weighs like this many metres of height away from the cursor

static func tri_roof_spot(cfg: Dictionary, def: Dictionary, spot: Vector3, yaw_deg: int, rows: Array) -> Array:
	var best: Array = []   # [spot, yaw, score]
	var side: float = float(def.get("footprint_x", 4.0))

	for row in rows:
		var base: Dictionary = structure_of_state(cfg, int(row["state"]))

		if not is_triangle(base) or not bool(base.get("foundation", false)) or absf(float(base.get("footprint_x", 0.0)) - side) > SIDE_MATCH_M or not covers(base, local_of(row, spot), TRI_ROOF_AIM_M):
			continue

		for turn in TRI_SIDE_TURNS:
			var yaw: int = posmod(int(round(float(row.get("yaw", 0.0)) + float(turn))), 360)

			for h in tri_eave_tops(cfg, Vector3(row["pos"].x, 0.0, row["pos"].z), yaw, side, rows):
				if float(h) < float(row["pos"].y) + anchor_top(base) + 1.0:
					continue   # a post's top, not the deck

				var score: float = absf(float(h) - spot.y) + absf(wrapf(float(yaw - yaw_deg), -180.0, 180.0)) * TRI_ROOF_TURN_M

				if best.is_empty() or score < float(best[2]):
					best = [Vector3(row["pos"].x, float(h), row["pos"].z), yaw, score]

	return [] if best.is_empty() else [best[0], best[1], true]


# The heights a triangle roof's eave can rest at, for a triangle of side `side` with its middle at `mid` turned `yaw` degrees (eave on its +z side):
# each height where a pillar's top stands at both ends of the eave, and each top of a wall standing along it.
static func tri_eave_tops(cfg: Dictionary, mid: Vector3, yaw: int, side: float, rows: Array) -> Array:
	var frame: Dictionary = {"pos": mid, "yaw": float(yaw)}
	var r: float = side / (2.0 * sqrt(3.0))
	var ends: Array = [world_of(frame, Vector2(-side * 0.5, r)), world_of(frame, Vector2(side * 0.5, r))]
	var tops: Array = [[], []]
	var out: Array = []

	for row in rows:
		var other: Dictionary = structure_of_state(cfg, int(row["state"]))
		var kind: String = str(other.get("piece_kind", ""))
		var flat: Vector2 = Vector2(row["pos"].x, row["pos"].z)

		if kind == PILLAR_KIND:
			for i in 2:
				if flat.distance_to(ends[i]) <= TRI_ROOF_END_M:
					tops[i].append(float(row["pos"].y) + float(other.get("height_m", WALL_HEIGHT_M)))
		elif kind == "wall":
			var local: Vector2 = local_of(frame, Vector3(flat.x, 0.0, flat.y))

			if absf(local.y - r) <= 0.2 and absf(local.x) <= side * 0.5 and _parallel(float(row.get("yaw", 0.0)), float(yaw)):
				out.append(float(row["pos"].y) + float(other.get("height_m", WALL_HEIGHT_M)))

	for a in tops[0]:
		for b in tops[1]:
			if absf(float(a) - float(b)) <= 0.05:
				out.append(float(a))

	return out


# The distance from a triangle's middle to each side (the inradius); a square's half side.
static func inradius(def: Dictionary) -> float:
	return float(def.get("footprint_x", 4.0)) / (2.0 * sqrt(3.0)) if is_triangle(def) else float(def.get("footprint_x", 4.0)) * 0.5


# The sides of a foundation or ceiling, in its own frame: [[middle, outward direction], ...]: a triangle's three, a square's four.
static func sides_of(def: Dictionary) -> Array:
	var out: Array = []
	var r: float = inradius(def)

	for turn in (TRI_SIDE_TURNS if is_triangle(def) else [0.0, 90.0, 180.0, 270.0]):
		var n: Vector2 = Vector2(0.0, 1.0).rotated(-deg_to_rad(turn))   # as an anchor turned `turn` (world_of)
		out.append([n * r, n])

	return out


# The corners of a triangle in its own frame (apex at -z), or a square's.
static func corners_of(def: Dictionary) -> Array:
	if not is_triangle(def):
		var hx: float = float(def.get("footprint_x", 2.0)) * 0.5
		var hz: float = float(def.get("footprint_z", 2.0)) * 0.5
		return [Vector2(-hx, -hz), Vector2(hx, -hz), Vector2(-hx, hz), Vector2(hx, hz)]

	var out: Array = []

	for turn in TRI_SIDE_TURNS:
		out.append(Vector2(0.0, -2.0 * inradius(def)).rotated(-deg_to_rad(turn)))

	return out


# Whether `local` (in the piece's own frame) lies over its footprint, grown by `margin` on every side.
static func covers(def: Dictionary, local: Vector2, margin: float = 0.0) -> bool:
	if not is_triangle(def):
		return absf(local.x) <= float(def.get("footprint_x", 4.0)) * 0.5 + margin and absf(local.y) <= float(def.get("footprint_z", 4.0)) * 0.5 + margin

	for s in sides_of(def):
		if local.dot(s[1]) > inradius(def) + margin:
			return false

	return true


# Where a piece `def` lies side to side with `base` standing as `row`, on each side of base of the same length: [[middle, yaw], ...] at base's height.
# A new triangle turns its +z side to face base; a new square takes the side's own turn.
static func beside_spots(base: Dictionary, row: Dictionary, def: Dictionary) -> Array:
	var out: Array = []
	var base_yaw: float = float(row.get("yaw", 0.0))

	if absf(float(base.get("footprint_x", 4.0)) - float(def.get("footprint_x", 4.0))) > SIDE_MATCH_M:
		return out

	for s in sides_of(base):
		var flat: Vector2 = world_of(row, (s[0] as Vector2) + (s[1] as Vector2) * inradius(def))
		var out_dir: Vector2 = (s[1] as Vector2).rotated(-deg_to_rad(base_yaw))   # the side's outward direction across the ground
		var face: Vector2 = -out_dir if is_triangle(def) else out_dir
		out.append([Vector3(flat.x, float(row["pos"].y), flat.y), posmod(int(round(rad_to_deg(atan2(face.x, face.y)))), 360)])

	return out


# Whether a ceiling cell already lies at `at` (its middle within a few cm, at its height).
static func _floor_at(cfg: Dictionary, at: Vector3, rows: Array) -> bool:
	for row in rows:
		if str(structure_of_state(cfg, int(row["state"])).get("piece_kind", "")) == "floor" and (row["pos"] as Vector3).distance_to(at) < 0.1:
			return true

	return false


# Whether a foundation's footprint lies within `reach` metres of `at` across the ground (by its own sides).
static func _foundation_within(cfg: Dictionary, at: Vector3, rows: Array, reach: float) -> bool:
	for row in rows:
		var base: Dictionary = structure_of_state(cfg, int(row["state"]))

		if bool(base.get("foundation", false)):
			var local: Vector2 = local_of(row, at)

			if absf(local.x) <= float(base.get("footprint_x", 4.0)) * 0.5 + reach and absf(local.y) <= float(base.get("footprint_z", 4.0)) * 0.5 + reach:
				return true

	return false


# The tops of the walls standing round a ceiling cell whose middle is `cell` (a foundation's floor anchor), and of a roof panel's high edge beside it
# (_roof_high_edge_top, QA #227): each wall (piece_kind "wall", any opening or tier)
# whose middle is a cell's half width from it across the ground, at or above the cell's foot. A ceiling is "the ceiling of the room below, set on walls"
# (DYNASTY_MASTER_ITEMS 195; physical world audit round 5, 23 Nov 2026: aimed at a wall top it fell to the foundation floor, as snap knew only the
# foundation's own anchors). Two storeys of walls give two tops; the cursor's height picks one (ANCHOR_TIE_M).
const CEILING_WALL_REACH_M := 1.1   # a wall on a cell's edge stands 1 m from its middle (cells are 2 m)
const DOUBLE_WALL_HALF_M := 2.0     # half the widest wall's run (a 4 m double doorway)


static func wall_tops_by(cfg: Dictionary, cell: Vector3, rows: Array, gables: Array = []) -> Array:
	var out: Array = []

	for row in rows:
		var apart: Vector2 = Vector2(cell.x - float(row["pos"].x), cell.z - float(row["pos"].z))

		if apart.length() > CEILING_WALL_REACH_M + DOUBLE_WALL_HALF_M or float(row["pos"].y) < cell.y - 0.05:
			continue   # far off across the ground (the cheap test first: the ghost asks this every frame), or below the cell

		var def: Dictionary = structure_of_state(cfg, int(row["state"]))
		var turn: float = deg_to_rad(float(row.get("yaw", 0.0)))

		if str(def.get("piece_kind", "")) == ROOF_PANEL_KIND:   # QA #227: a roof panel's high edge holds a ceiling on its far side, as a wall top does
			var high: float = _roof_high_edge_top(def, row, cell)

			if high > -INF and _floor_at(cfg, Vector3(cell.x, high - CEILING_TOP_M, cell.z), rows):
				continue   # a panel hung from a ceiling's edge: its top is that ceiling's top, never a second ceiling on it

			if high > -INF and not out.has(high):
				out.append(high)

			continue

		if str(def.get("piece_kind", "")) != "wall" or wall_hangs(cfg, row, gables, rows):
			continue

		var along: Vector2 = Vector2(cos(turn), -sin(turn))   # the wall's run, as roof_connections reads it
		var half: float = float(def.get("footprint_x", WALL_CELL_M)) * 0.5

		if (apart - along * clampf(apart.dot(along), -half, half)).length() > CEILING_WALL_REACH_M:
			continue   # measured to the nearest point of its run: a 4 m double doorway's middle is 1.4 m from either cell it closes

		var top: float = snappedf(float(row["pos"].y) + float(def.get("height_m", WALL_HEIGHT_M)), 0.001)

		if not out.has(top):
			out.append(top)

	return out


# The height of a roof panel's high edge (its row `row`) when a ceiling cell whose middle is `cell` lies beside that edge on the far side, the way the
# panel rises (QA #227, tester: "ceiling tiles don't snap to the top of roof tiles. they do snap to the top of wall tiles"; Dave's yes to fix, 30 Dec 2026): the
# edge's middle is half a run up the slope from the panel's middle (roof_connections), and the cell's middle is a cell's half width past it. -INF if not.
static func _roof_high_edge_top(def: Dictionary, row: Dictionary, cell: Vector3) -> float:
	var turn: float = deg_to_rad(float(row.get("yaw", 0.0)))
	var rising: Vector2 = Vector2(-sin(turn), -cos(turn))   # the panel's -Z, the way it rises (roof_connections)
	var pos: Vector3 = row["pos"]
	var edge: Vector2 = Vector2(pos.x, pos.z) + rising * float(def.get("run_m", ROOF_PANEL_WIDTH_M)) * 0.5
	var apart: Vector2 = Vector2(cell.x, cell.z) - edge
	var past: float = apart.dot(rising)   # how far past the edge the cell's middle lies, up the slope's way
	var across: float = absf(apart.dot(Vector2(-rising.y, rising.x)))

	if past <= 0.0 or past > CEILING_WALL_REACH_M or across > float(def.get("half_x", 1.0)) * 0.5:
		return -INF   # under the panel, too far past its edge, or beside it: a cell in line with the panel has its middle within a quarter of the edge's width

	var top: float = snappedf(pos.y + roof_panel_rise(def) * 0.5, 0.001)
	return top if top >= cell.y - 0.05 else -INF


# A ceiling cell lying on the top of a pillar at one of its corners, with or without a foundation under it (Dave 19 Dec 2026: "use a couple of pillars
# under some ceilings to make a barrel rack ... make them 2m tall"; "pillars dont need foundations"): the free cell (2 m) whose corner is a standing
# pillar's top, nearest the cursor across the ground within ANCHOR_REACH_M (ties: the nearer height). [spot, yaw, ground distance], or [] when none.
const CEILING_HALF_M := 1.0


static func ceiling_on_pillars(cfg: Dictionary, spot: Vector3, rows: Array) -> Array:
	var best: Array = []

	for row in rows:
		if Vector2(spot.x - row["pos"].x, spot.z - row["pos"].z).length() > ANCHOR_REACH_M + CEILING_HALF_M * 1.5:
			continue   # the cheap test first: the ghost asks this every frame

		var def: Dictionary = structure_of_state(cfg, int(row["state"]))

		if str(def.get("piece_kind", "")) != PILLAR_KIND:
			continue

		var top: float = snappedf(float(row["pos"].y) + float(def.get("height_m", WALL_HEIGHT_M)), 0.001)

		for corner in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
			var flat: Vector2 = world_of(row, (corner as Vector2) * CEILING_HALF_M)   # turned with the pillar, so with the building it stands on (QA #156)
			var at: Vector3 = Vector3(flat.x, top, flat.y)
			var d: float = Vector2(spot.x - at.x, spot.z - at.z).length()

			if d >= ANCHOR_REACH_M or _floor_at(cfg, at, rows):
				continue

			if best.is_empty() or d < float(best[2]) - ANCHOR_TIE_M or (d <= float(best[2]) + ANCHOR_TIE_M and absf(at.y - spot.y) < absf((best[0] as Vector3).y - spot.y)):
				best = [at, posmod(int(round(float(row.get("yaw", 0.0)))), 90), d]   # a square cell: the pillar's turn within a quarter

	return best


# Where a wall on a foundation's edge point `at` may stand above the foundation: on the top of each wall whose run holds it and on each ceiling whose edge
# runs through it (its top). A second storey of walls was refused: snap offered only the foundation's own height, inside the lower wall (shelter walk,
# 23 Nov 2026; Dave 17 Nov 2026 puts stations "on top of ceilings like on the second floor"). The cursor's height picks one (ANCHOR_TIE_M).
const CEILING_EDGE_REACH_M := 0.3   # an edge point on a ceiling's rim, the 2 m cells snapped to the foundation's own points


static func storey_tops_at(cfg: Dictionary, at: Vector3, rows: Array, gables: Array = []) -> Array:
	var out: Array = []

	for row in rows:
		if float(row["pos"].y) < at.y - 0.05 or Vector2(at.x - float(row["pos"].x), at.z - float(row["pos"].z)).length() > DOUBLE_WALL_HALF_M + CEILING_EDGE_REACH_M:
			continue   # below the point, or too far across the ground (the cheap test first: the ghost asks this every frame)

		var def: Dictionary = structure_of_state(cfg, int(row["state"]))
		var kind: String = str(def.get("piece_kind", ""))

		if kind != "wall" and kind != "floor":
			continue

		var local: Vector2 = local_of(row, at)
		var hx: float = float(def.get("footprint_x", 2.0)) * 0.5
		var top: float

		if kind == "wall":
			if absf(local.x) > hx + CEILING_EDGE_REACH_M or absf(local.y) > CEILING_EDGE_REACH_M or wall_hangs(cfg, row, gables, rows):
				continue   # the point on this wall's own run (a wall round the corner does not hold one up: take-down asks this too); a hung wall gives no top

			top = snappedf(float(row["pos"].y) + float(def.get("height_m", WALL_HEIGHT_M)), 0.001)
		else:
			if float(row["pos"].y) < at.y + 0.05 or not covers(def, local, CEILING_EDGE_REACH_M):
				continue   # a floor laid on the foundation itself is not a storey: the ground floor's walls stand on the foundation (test_placement_rules)

			top = snappedf(float(row["pos"].y) + anchor_top(def), 0.001)

		if not out.has(top):
			out.append(top)

	return out


# A wall hangs under a gable (Dave 13 Dec 2026, D11 in docs/design/newWallPlan.md: "you can attach a gable to a roof without a wall under the gable, so then
# you can put the wall under the gable to fill the gap"). Where a wall may stand on the wall point `at` of a foundation under the gables of `gables` (rows,
# from gables_within): its top on the gable's foot, so its own foot is that foot less `own`, its height. Only heights at or above `at`. A gable stands on
# the same line, its own run holding the point.
static func gable_hangs_at(cfg: Dictionary, at: Vector3, gables: Array, own: float) -> Array:
	var out: Array = []

	for g in gables:
		var local: Vector2 = local_of(g, at)

		if absf(local.x) > float(structure_of_state(cfg, int(g["state"])).get("footprint_x", 2.0)) * 0.5 + CEILING_EDGE_REACH_M or absf(local.y) > CEILING_EDGE_REACH_M:
			continue   # the point is not on this gable's run

		var foot: float = snappedf(float(g["pos"].y) - own, 0.001)

		if foot >= at.y - 0.001 and not out.has(foot):
			out.append(foot)

	return out


# The gable rows of `rows` within `reach` of `near` across the ground: a few, so the hung walls are tested against these only (the ghost asks every frame).
const HANG_NEAR_M := 5.0   # a wall point's gables, and the walls those gables hang from, lie this near the cursor


static func gables_within(cfg: Dictionary, rows: Array, near: Vector3, reach: float) -> Array:
	var out: Array = []

	for row in rows:
		if Vector2(row["pos"].x - near.x, row["pos"].z - near.z).length() <= reach and str(structure_of_state(cfg, int(row["state"])).get("piece_kind", "")) == ROOF_GABLE_KIND:
			out.append(row)

	return out


# Whether wall `row` hangs under a gable (newWallPlan.md 4 item 11): a gable's foot is on its top, it is over a foundation, and its foot is on no foundation
# top, ceiling top or wall top. A hung wall gives no top: no roof panel, ceiling, gable or wall rests on it, so every support chain ends on a foundation
# (without it a panel could rest on a wall that hangs from a gable that hangs from the same panel). One level only: the wall tops asked here are
# all walls' (storey_tops_at without `gables`). A wall on the ground has no foundation under it and is never hung. `gables` from gables_within.
static func wall_hangs(cfg: Dictionary, row: Dictionary, gables: Array, rows: Array) -> bool:
	if gables.is_empty():
		return false

	var base: Dictionary = structure_of_state(cfg, int(row["state"]))

	if str(base.get("piece_kind", "")) != "wall":
		return false

	var foot: float = float(row["pos"].y)
	var top: float = foot + float(base.get("height_m", WALL_HEIGHT_M))
	var under: bool = false

	for g in gables:
		var apart: Vector2 = local_of(row, g["pos"])
		under = under or (absf(float(g["pos"].y) - top) < 0.05 and absf(apart.x) <= float(base.get("footprint_x", 2.0)) * 0.5 + CEILING_EDGE_REACH_M and absf(apart.y) <= CEILING_EDGE_REACH_M)

	if not under:
		return false

	var over: bool = false

	for other in rows:
		var slab: Dictionary = structure_of_state(cfg, int(other["state"]))

		if not bool(slab.get("foundation", false)):
			continue

		var local: Vector2 = local_of(other, row["pos"])

		if absf(local.x) > float(slab.get("footprint_x", 4.0)) * 0.5 + CEILING_EDGE_REACH_M or absf(local.y) > float(slab.get("footprint_z", 4.0)) * 0.5 + CEILING_EDGE_REACH_M:
			continue

		var slab_top: float = float(other["pos"].y) + anchor_top(slab)

		if absf(slab_top - foot) < 0.05:
			return false

		over = over or slab_top < foot

	if not over:
		return false

	return not storey_tops_at(cfg, Vector3(row["pos"].x, -1.0e6, row["pos"].z), rows).any(func(t): return absf(float(t) - foot) < 0.05)


# `spot` across the ground in the frame of `row` ({pos, yaw degrees}): metres along the piece's own x and z from its middle. world_of goes back.
# A foundation may stand at any turn (the first one faces the player's way), so every anchor, edge and neighbour of one is read through these.
static func local_of(row: Dictionary, spot: Vector3) -> Vector2:
	return Vector2(spot.x - row["pos"].x, spot.z - row["pos"].z).rotated(deg_to_rad(float(row.get("yaw", 0.0))))


static func world_of(row: Dictionary, local: Vector2) -> Vector2:
	return local.rotated(-deg_to_rad(float(row.get("yaw", 0.0)))) + Vector2(row["pos"].x, row["pos"].z)


# Where a pillar may stand on `base` (a structures.json row): the middle and the four corners of a foundation (4 x 4 m) or of a ceiling cell
# (piece_kind "floor", 2 x 2 m), from the footprint, as offsets [x, z] from the base's middle (art/BUILDING_TIERS_LOOKS.md: 5 snap points;
# the buildables plan, batch B1c, Morgan 10 Nov 2026). [] for anything else. Every foundation and ceiling kind gets them, whatever its tier.
static func pillar_anchors(base: Dictionary) -> Array:
	if str(base.get("piece_kind", "")) == PILLAR_KIND:
		return [[0.0, 0.0]]   # another pillar's top (a pillar stacks up on a pillar)

	if base.is_empty() or not (bool(base.get("foundation", false)) or str(base.get("piece_kind", "")) == "floor"):
		return []

	var out: Array = [[0.0, 0.0]]

	for c in corners_of(base):   # a triangle's three corners (R-BUILD-TRIANGLES)
		out.append([c.x, c.y])

	return out


# Where a railing may stand on `base`, as [x, z, yaw] from its middle: a foundation's wall anchors (its edges) or the middle of each edge of a
# ceiling cell (piece_kind "floor"), on its top; [] for anything else. Where a ceiling lies on a foundation the two give the same points and the
# one at the cursor's height wins (snap), so a railing on an upper ceiling stands on that ceiling.
static func edge_anchors(base: Dictionary) -> Array:
	if bool(base.get("foundation", false)):
		return base.get("anchors", {}).get("wall", [])

	if str(base.get("piece_kind", "")) != "floor":
		return []

	if is_triangle(base):   # the middle of each side of a triangle ceiling, turned along it
		var out: Array = []

		for i in TRI_SIDE_TURNS.size():
			var mid: Vector2 = sides_of(base)[i][0]
			out.append([mid.x, mid.y, int(TRI_SIDE_TURNS[i])])

		return out

	var hx: float = float(base.get("footprint_x", 2.0)) * 0.5
	var hz: float = float(base.get("footprint_z", 2.0)) * 0.5
	return [[0.0, -hz, 0], [0.0, hz, 0], [-hx, 0.0, 90], [hx, 0.0, 90]]


# The wall anchors a wall piece `width` metres wide snaps to: the 2 m anchors themselves, or for a wider piece (the 4 m double doorway, two wall
# cells) the middle of every pair of anchors on the same run (same yaw) whose ends meet, so it fills both cells and never hangs past the corner.
static func span_anchors(anchors: Array, width: float) -> Array:
	if width <= WALL_CELL_M + 0.05:
		return anchors

	var out: Array = []

	for i in anchors.size():
		for j in range(i + 1, anchors.size()):
			var a: Array = anchors[i]
			var b: Array = anchors[j]

			if a.size() > 2 and b.size() > 2 and int(a[2]) == int(b[2]) and absf(Vector2(float(a[0]) - float(b[0]), float(a[1]) - float(b[1])).length() - (width - WALL_CELL_M)) < 0.05:
				out.append([(float(a[0]) + float(b[0])) * 0.5, (float(a[1]) + float(b[1])) * 0.5, int(a[2])])

	return out


# How far above its spot a piece stands on `base`: its top_m, else 0.3 for a foundation and CEILING_TOP_M for a ceiling.
static func anchor_top(base: Dictionary) -> float:
	if str(base.get("piece_kind", "")) == PILLAR_KIND:
		return float(base.get("height_m", WALL_HEIGHT_M))   # a pillar stands on the top of another pillar (D12: stacked up)

	return float(base.get("top_m", 0.3 if bool(base.get("foundation", false)) else CEILING_TOP_M))


static func _pillar_at(cfg: Dictionary, at: Vector3, rows: Array) -> bool:
	return _kind_at(cfg, at, rows, PILLAR_KIND)


# Where a pillar of row `def` may hang (Dave 13 Dec 2026, D12: "pillars ... should be able to attach under things like ceilings and walls so you can build
# them down to the ground. if you place one on the ground and there is a snap point above it it should find the snap point and snap under it"): its top
# on a pillar point at the underside of a ceiling cell, at the bottom of a wall (its two ends; the underside must be free: nothing under it) or at the
# bottom of another pillar (stacked down). Only points within ANCHOR_REACH_M of `spot` across the ground, from PILLAR_BELOW_M under the cursor's height
# to PILLAR_LOOK_UP_M over it (a ground aim finds the first floor above, never the one over it). A point that holds a pillar is left out.
# Returns [[foot, turn, ground distance, height gap], ...]: the gap is from the cursor to the point (an aim at the underside) or to the foot (a re-snap where it hangs), whichever is less; the nearest across the ground wins and, within ANCHOR_TIE_M, the smallest gap (snap).
const PILLAR_LOOK_UP_M := 6.0   # how far over the cursor a ground pillar looks for a point to hang under
const PILLAR_BELOW_M := 0.08    # and how far under it (a pillar aimed at a ceiling's underside): less than a ceiling's 0.12 m, so a cursor on a ceiling's top never hangs one under it
const PILLAR_STACK_FROM := 0.5  # a pillar stacks on a standing pillar's top only when the cursor is at least this share of its length up it (aimed at its foot, the point at the foot is the one)


static func pillar_hangs(cfg: Dictionary, def: Dictionary, spot: Vector3, rows: Array) -> Array:
	var out: Array = []
	var tall: float = float(def.get("height_m", WALL_HEIGHT_M))

	for row in rows:
		var base: Dictionary = structure_of_state(cfg, int(row["state"]))
		var kind: String = str(base.get("piece_kind", ""))
		var points: Array = []

		if kind == "floor" and not bool(base.get("foundation", false)):
			points = pillar_anchors(base)
		elif kind == "wall":
			points = [[-float(base.get("footprint_x", 2.0)) * 0.5, 0.0], [float(base.get("footprint_x", 2.0)) * 0.5, 0.0]]
		elif kind == PILLAR_KIND:
			points = [[0.0, 0.0]]
		elif kind == BEAM_KIND:   # a post under either end of a flat beam (Dave 19 Dec 2026)
			points = [[-float(base.get("footprint_x", 2.0)) * 0.5, 0.0], [float(base.get("footprint_x", 2.0)) * 0.5, 0.0]]

		var hold_y: float = float(row["pos"].y)

		if points.is_empty() or hold_y < spot.y - PILLAR_BELOW_M or hold_y > spot.y + PILLAR_LOOK_UP_M or Vector2(row["pos"].x - spot.x, row["pos"].z - spot.z).length() > HANG_NEAR_M:
			continue

		var local: Vector2 = local_of(row, spot)

		for point in points:
			var d: float = local.distance_to(Vector2(float(point[0]), float(point[1])))

			if d >= ANCHOR_REACH_M:
				continue

			var flat: Vector2 = world_of(row, Vector2(float(point[0]), float(point[1])))
			var top: Vector3 = Vector3(flat.x, hold_y, flat.y)
			var foot: Vector3 = Vector3(flat.x, hold_y - tall, flat.y)
			var probe: Vector2 = flat.move_toward(Vector2(row["pos"].x, row["pos"].z), 0.1) if kind == "wall" else flat   # a wall's end lies on the edge of the wall under it: look just inside it

			if _pillar_hangs_at(cfg, top, rows) or _pillar_at(cfg, foot, rows) or _filled_at(cfg, Vector3(probe.x, hold_y - 0.1, probe.y), rows):
				continue

			out.append([foot, posmod(int(round(float(row.get("yaw", 0.0)))), 360), d, minf(absf(hold_y - spot.y), absf(foot.y - spot.y))])

	return out


# Whether a pillar already hangs its top at `top` (a pillar row whose top is there across the ground and in height).
static func _pillar_hangs_at(cfg: Dictionary, top: Vector3, rows: Array) -> bool:
	for row in rows:
		var other: Dictionary = structure_of_state(cfg, int(row["state"]))

		if str(other.get("piece_kind", "")) == PILLAR_KIND and Vector2(row["pos"].x - top.x, row["pos"].z - top.z).length() < ANCHOR_TAKEN_M and absf(float(row["pos"].y) + float(other.get("height_m", WALL_HEIGHT_M)) - top.y) < 0.05:
			return true

	return false


# Whether a standing building piece (a foundation or a piece that is not a roof) fills the point `p`: inside its box across the ground and between its foot and top.
static func _filled_at(cfg: Dictionary, p: Vector3, rows: Array) -> bool:
	for row in rows:
		var base: Dictionary = structure_of_state(cfg, int(row["state"]))

		if not (bool(base.get("foundation", false)) or bool(base.get("piece", false))) or _is_roof(base) or str(base.get("piece_kind", "")) in [ROOF_GABLE_KIND, ROOF_TRI_KIND]:
			continue

		var box: Array = _box(base, row["pos"], float(row.get("yaw", 0.0)))

		if p.y <= float(box[3]) + 0.001 or p.y >= float(box[4]) - 0.001:
			continue

		var apart: Vector2 = Vector2(p.x, p.z) - (box[0] as Vector2)
		var half: Vector2 = box[1]

		if absf(apart.dot(_side(box, 0))) < half.x - 0.01 and absf(apart.dot(_side(box, 1))) < half.y - 0.01:
			return true

	return false


# True when more than half of pillar `kit_id` standing with its foot at `spot` would be under the ground whose height there is `ground` (newWallPlan.md,
# Pillars item 5: the last pillar of a stack down may go into the ground as far as half its length, as a fence post: the player uses a shorter pillar).
static func pillar_buried(cfg: Dictionary, kit_id: String, spot: Vector3, ground: float) -> bool:
	var def: Dictionary = structure_of_kit(cfg, kit_id)
	return str(def.get("piece_kind", "")) == PILLAR_KIND and not is_nan(ground) and ground - spot.y > float(def.get("height_m", WALL_HEIGHT_M)) * 0.5 + OVERLAP_SLACK_M


# Whether a piece of `piece_kind` (row `def`, standing at `at`) already stands on that point (point_of within ANCHOR_TAKEN_M): one pillar to a point,
# one wall top to a wall, one roof panel or corner to a square at either slope.
static func _kind_at(cfg: Dictionary, at: Vector3, rows: Array, piece_kind: String, def: Dictionary = {}) -> bool:
	for row in rows:
		var other: Dictionary = structure_of_state(cfg, int(row["state"]))

		if point_family(str(other.get("piece_kind", ""))) == point_family(piece_kind) and point_of(other, row["pos"]).distance_to(point_of(def, at)) < ANCHOR_TAKEN_M:
			return true

	return false


# Which pieces share a point: a roof panel and a roof corner over the same square are the same piece of roof (A-37), anything else only its own kind.
static func point_family(piece_kind: String) -> String:
	return ROOF_PANEL_KIND if piece_kind == ROOF_HIP_KIND else piece_kind


# The point a piece of row `def` at `pos` takes to itself: its spot, but for a roof panel or corner (whose spot is its middle, half its rise above or below
# where it rests) the spot half a rise lower, so its 45 and 65 shapes on the same edges take the same point.
static func point_of(def: Dictionary, pos: Vector3) -> Vector3:
	if str(def.get("piece_kind", "")) in [ROOF_PANEL_KIND, ROOF_HIP_KIND]:
		return pos - Vector3(0.0, roof_panel_rise(def) * 0.5, 0.0)

	return pos


# Pieces that take a point to themselves: a second one on the same point is refused ("close"), by the ghost and the server alike.
static func one_to_a_point(piece_kind: String) -> bool:
	return piece_kind == PILLAR_KIND or piece_kind == WALL_TOP_KIND or piece_kind == ROOF_PANEL_KIND or piece_kind == ROOF_HIP_KIND or piece_kind == ROOF_GABLE_KIND or piece_kind == ROOF_TRI_KIND


# A wall top (Dave 10 Nov 2026: the battlement sits on top of a wall) goes on the top of the nearest wall (piece_kind "wall", any tier) whose middle is
# within ANCHOR_REACH_M of the cursor across the ground, turned as that wall: [spot, yaw, true], or [] with no wall near.
static func wall_top_spot(cfg: Dictionary, spot: Vector3, rows: Array) -> Array:
	var best: Array = []
	var best_d: float = ANCHOR_REACH_M

	for row in rows:
		var base: Dictionary = structure_of_state(cfg, int(row["state"]))

		if str(base.get("piece_kind", "")) != "wall":
			continue

		var d: float = Vector2(spot.x - row["pos"].x, spot.z - row["pos"].z).length()

		if d < best_d:
			best_d = d
			best = [Vector3(row["pos"].x, row["pos"].y + float(base.get("height_m", WALL_HEIGHT_M)), row["pos"].z), posmod(int(round(float(row.get("yaw", 0.0)))), 360), true]

	return best


# The rise of a roof panel `def` (structures.json "run_m" and "slope_deg"): the height it gains over its horizontal run.
static func roof_panel_rise(def: Dictionary) -> float:
	return float(def.get("run_m", ROOF_PANEL_WIDTH_M)) * tan(deg_to_rad(float(def.get("slope_deg", 45.0))))


# The point of a roof panel `def` (middle `mid`, turned `yaw_deg`) nearest `from`: take-down, repair and E reach a panel at its nearest part, not its
# middle, so the upper panels of a wide roof are reached from the floor under them (TODO 9; a 45 panel's second row has its middle 5.4 m up).
static func roof_panel_closest(def: Dictionary, mid: Vector3, yaw_deg: float, from: Vector3) -> Vector3:
	if str(def.get("piece_kind", "")) == ROOF_TRI_KIND:   # a triangle roof: from its eave's middle up to its apex, narrowing as it rises
		var side_m: float = float(def.get("footprint_x", 4.0))
		var r: float = side_m / (2.0 * sqrt(3.0))
		var frame: Dictionary = {"pos": mid, "yaw": yaw_deg}
		var eave: Vector2 = world_of(frame, Vector2(0.0, r))
		var apex: Vector2 = world_of(frame, Vector2(0.0, -2.0 * r))
		var low: Vector3 = Vector3(eave.x, mid.y, eave.y)
		var rise_v: Vector3 = Vector3(apex.x, mid.y + float(def.get("height", 0.0)), apex.y) - low
		var along: Vector3 = Vector3(world_of(frame, Vector2(1.0, r)).x - eave.x, 0.0, world_of(frame, Vector2(1.0, r)).y - eave.y)
		var t: float = clampf((from - low).dot(rise_v) / rise_v.length_squared(), 0.0, 1.0)
		var half: float = side_m * 0.5 * (1.0 - t)
		return low + rise_v * t + along * clampf((from - low).dot(along), -half, half)

	var rising: Vector2 = Vector2(-sin(deg_to_rad(yaw_deg)), -cos(deg_to_rad(yaw_deg)))   # as roof_panel_spot: the turn's -Z is the way up the slope
	var half_run: float = float(def.get("run_m", ROOF_PANEL_WIDTH_M)) * 0.5
	var up: Vector3 = Vector3(rising.x * half_run, roof_panel_rise(def) * 0.5, rising.y * half_run)   # the middle to the high edge
	var side: Vector3 = Vector3(-rising.y, 0.0, rising.x) * float(def.get("half_x", 1.0))
	var d: Vector3 = from - mid
	return mid + up * clampf(d.dot(up) / up.length_squared(), -1.0, 1.0) + side * clampf(d.dot(side) / side.length_squared(), -1.0, 1.0)


# The horizontal edges a roof panel may rest on, as {"p": the edge's middle, "n": the ground direction across it (a unit Vector2; a panel may leave either
# way)}: a wall's top (each 2 m cell of it, whatever its tier or opening), a ceiling's four edges (piece_kind "floor", on its top) and both ends of a standing
# roof panel, of the pieces within ROOF_ROW_REACH_M of `near` across the ground. rows: {"pos", "state", "yaw" degrees}. A foundation's edge is not one: a wall
# stands there and the roof meets that wall's top.
static func roof_connections(cfg: Dictionary, rows: Array, near: Vector3) -> Array:
	var out: Array = []
	var gables: Array = gables_within(cfg, rows, near, ROOF_ROW_REACH_M)   # a wall hung under one gives no edge (wall_hangs)

	for row in rows:
		if Vector2(row["pos"].x - near.x, row["pos"].z - near.z).length() > ROOF_ROW_REACH_M:
			continue   # a piece this far off has no edge within reach (a wall cell, a panel and its half run are all inside it)

		var base: Dictionary = structure_of_state(cfg, int(row["state"]))
		var kind: String = str(base.get("piece_kind", ""))
		var pos: Vector3 = row["pos"]
		var turn: float = deg_to_rad(float(row.get("yaw", 0.0)))
		var along: Vector2 = Vector2(cos(turn), -sin(turn))
		var across: Vector2 = Vector2(sin(turn), cos(turn))

		if kind == "wall" or kind == BEAM_KIND:   # a flat beam's top too, cell by cell (R-BUILD-SNAP-ALL; its height_m is its thickness)
			if kind == BEAM_KIND or not wall_hangs(cfg, row, gables, rows):
				out.append_array(_wall_cells(base, pos, along, across))
		elif kind == "floor":
			for edge in edge_anchors(base):
				var flat: Vector2 = world_of(row, Vector2(float(edge[0]), float(edge[1])))
				out.append({"p": Vector3(flat.x, pos.y + anchor_top(base), flat.y), "n": Vector2(float(edge[0]), float(edge[1])).normalized().rotated(-turn)})
		elif kind == ROOF_PANEL_KIND:
			var half_run: float = float(base.get("run_m", ROOF_PANEL_WIDTH_M)) * 0.5
			var half_rise: float = roof_panel_rise(base) * 0.5
			var rising: Vector2 = Vector2(-sin(turn), -cos(turn))   # the way the panel rises: its -Z, the way the player faced when it was set down
			out.append({"p": Vector3(pos.x + rising.x * half_run, pos.y + half_rise, pos.z + rising.y * half_run), "n": rising})   # its high end
			out.append({"p": Vector3(pos.x - rising.x * half_run, pos.y - half_rise, pos.z - rising.y * half_run), "n": rising})   # its low end
		elif kind == ROOF_HIP_KIND and bool(base.get("valley", false)):
			var v_half: float = float(base.get("run_m", ROOF_PANEL_WIDTH_M)) * 0.5
			var v_rise: float = roof_panel_rise(base) * 0.5
			var up_z: Vector2 = Vector2(-sin(turn), -cos(turn))   # its -Z face rises this way
			var up_x: Vector2 = Vector2(-cos(turn), sin(turn))    # its -X face this way
			for up in [up_z, up_x]:   # an inside corner's two high edges, level at the top: the next row's panels go on up from them
				out.append({"p": Vector3(pos.x + (up as Vector2).x * v_half, pos.y + v_rise, pos.z + (up as Vector2).y * v_half), "n": up})

	return out


# The top of each 2 m cell of a wall `base` standing at `pos` along `along`: {"p": the cell's top middle, "n": `across`, "along": `along`}.
static func _wall_cells(base: Dictionary, pos: Vector3, along: Vector2, across: Vector2) -> Array:
	var out: Array = []
	var cells: int = maxi(int(round(float(base.get("footprint_x", WALL_CELL_M)) / WALL_CELL_M)), 1)

	for k in cells:
		var shift: Vector2 = along * ((float(k) - float(cells - 1) * 0.5) * WALL_CELL_M)
		out.append({"p": Vector3(pos.x + shift.x, pos.y + float(base.get("height_m", WALL_HEIGHT_M)), pos.z + shift.y), "n": across, "along": along})

	return out


# A gable end (the gable ends, 5 Dec 2026) is one triangle, 2 m wide, upright in the plane of a roof panel's side: in its own space it is the wall's width
# (x -1 to +1), its spot the middle of its foot, and its top runs from the foot at x = +1 up one rise of its slope to x = -1 (Dave 13 Dec 2026, D3-D5, D11:
# one gable for each slope, and "you can attach a gable to a roof without a wall under the gable"). It rises toward -X. It goes in one of two places:
# on one 2 m cell of a wall top (its rising way is the panel over that cell, the first or second row, with its side over the wall's line, either side; with
# none there the player's left, -X of `yaw_deg`, so a re-pick at its own turn gives the same answer), or under the side of a roof panel of its own slope,
# with no wall under it (its spot is the panel's middle moved half_x across to that side, at the panel's low edge; it rises the panel's way). Under the first
# row the two are the same point. The cell or side nearest the cursor across the ground wins; within ANCHOR_TIE_M the one nearest its height.
# Returns [spot, yaw in degrees, the structure kind] or [] with no wall cell and no panel side within ANCHOR_REACH_M of `spot` across the ground.
static func roof_gable_pick(cfg: Dictionary, def: Dictionary, spot: Vector3, rows: Array, yaw_deg: int) -> Array:
	var best: Dictionary = {}
	var best_d: float = ANCHOR_REACH_M
	var gables: Array = gables_within(cfg, rows, spot, ROOF_ROW_REACH_M)   # a wall hung under one is no wall cell (wall_hangs)

	for row in rows:
		var base: Dictionary = structure_of_state(cfg, int(row["state"]))
		var kind: String = str(base.get("piece_kind", ""))

		if (kind != "wall" and kind != ROOF_PANEL_KIND) or Vector2(row["pos"].x - spot.x, row["pos"].z - spot.z).length() > ROOF_ROW_REACH_M:
			continue

		var turn: float = deg_to_rad(float(row.get("yaw", 0.0)))
		var cells: Array = []

		if kind == "wall":
			if not wall_hangs(cfg, row, gables, rows):
				# A cell whose wall would hang under a gable at that cell is no wall cell either: the gable being re-snapped is not in `rows` (take-down's
				# _holds_up), so without this a wall hung under it would hold it up and it would hold the wall: a loop of support (newWallPlan.md 4 item 11).
				for cell in _wall_cells(base, row["pos"], Vector2(cos(turn), -sin(turn)), Vector2(sin(turn), cos(turn))):
					if not wall_hangs(cfg, row, [{"pos": cell["p"]}], rows):
						cells.append(cell)
		elif absf(float(base.get("slope_deg", 45.0)) - float(def.get("slope_deg", 45.0))) <= 0.5:
			var up: Vector2 = Vector2(-sin(turn), -cos(turn))   # the panel's rising way, its -Z
			var side: Vector2 = Vector2(-up.y, up.x) * float(base.get("half_x", 1.0))

			for s in [1.0, -1.0]:
				cells.append({"p": Vector3(row["pos"].x + side.x * s, row["pos"].y - roof_panel_rise(base) * 0.5, row["pos"].z + side.y * s), "up": up})

		for cell in cells:
			var at: Vector3 = cell["p"]
			var d: float = Vector2(at.x - spot.x, at.z - spot.z).length()

			if d < best_d - ANCHOR_TIE_M or (not best.is_empty() and d <= best_d + ANCHOR_TIE_M and absf(at.y - spot.y) < absf((best["p"] as Vector3).y - spot.y)):
				best = cell
				best_d = d

	if best.is_empty():
		return []

	var top: Vector3 = best["p"]
	var rising: Vector2

	if best.has("up"):
		rising = best["up"]
	else:   # a wall cell: the first or second panel row over it rises its way, else the player's left along the wall
		var along: Vector2 = best["along"]
		var t: float = deg_to_rad(float(yaw_deg))
		rising = Vector2(-cos(t), sin(t))   # the given turn's -X
		rising = along * (1.0 if rising.dot(along) >= 0.0 else -1.0)
		var rise: float = roof_panel_rise(def)

		for row in rows:
			var panel: Dictionary = structure_of_state(cfg, int(row["state"]))

			if str(panel.get("piece_kind", "")) != ROOF_PANEL_KIND or absf(float(panel.get("slope_deg", 45.0)) - float(def.get("slope_deg", 45.0))) > 0.5:
				continue

			var pt: float = deg_to_rad(float(row.get("yaw", 0.0)))
			var up: Vector2 = Vector2(-sin(pt), -cos(pt))
			var mid: Vector2 = Vector2(row["pos"].x, row["pos"].z)
			var n: Vector2 = best["n"]

			if absf(up.dot(along)) < 0.99 or minf(mid.distance_to(Vector2(top.x, top.z) + n * ROOF_PANEL_WIDTH_M * 0.5), mid.distance_to(Vector2(top.x, top.z) - n * ROOF_PANEL_WIDTH_M * 0.5)) > 0.05:
				continue

			var k: int = int(round((row["pos"].y - rise * 0.5 - top.y) / rise)) + 1

			if k < 1 or k > 2:
				continue

			rising = up
			break

	return [top, posmod(int(round(rad_to_deg(atan2(rising.y, -rising.x)))), 360), str(def.get("kind", ""))]


# A roof panel rests by one end on a horizontal edge (roof_connections) and runs across it, so either end can be the anchored one. Its spot is its middle and
# it rises across the edge, the one of its two ways within 45 degrees of the way the player faces (its -Z; `yaw_deg`): so the edge must lie across the
# facing. The turn that comes back is the edge's (a building on a foundation turned any way, local_of), not the camera's.
# `mode` 0: the anchored end is the low one, the panel goes on past the edge and rises (a roof leaving a wall top); `mode` 1: the anchored end is the high one,
# the panel comes back the other way and falls from the edge. The wheel is only the default (Dave 19 Dec 2026: panels "should also be able to hang down and
# connect on the top side"): where the other way's middle is ROOF_OTHER_WAY_M nearer the cursor than the wheel's, the other way is taken, so aimed under a
# wall top on its outside a panel hangs from it, aimed over it one rises. Returns [spot, yaw in degrees, true], or [] when no edge across the facing is near.
# `spot` is the cursor, or an earlier answer (the client sends the ghost's middle, and the server snaps again): the edge counts by the nearer of its own
# distance to `spot` and its panel's middle's, across the ground, so an answer snaps to itself. Of tied edges the one nearest the cursor's height wins.
# A `spot` that is the middle of the panel the OTHER mode would put on an edge (within 0.05 m across the ground, PLAN_PANEL_RISE_M in height) is that panel: a saved building plan replays pieces by
# position and turn only, so a falling panel comes back falling whatever mode the replay sends.
const PLAN_PANEL_RISE_M := 0.5   # a replayed panel this near the other mode's middle in height is that panel
const ROOF_OTHER_WAY_M := 0.75   # the other way on an edge wins when its middle is this much nearer the cursor than the wheel's

static func roof_panel_spot(cfg: Dictionary, def: Dictionary, spot: Vector3, yaw_deg: int, mode: int, rows: Array) -> Array:
	var facing: Vector2 = Vector2(-sin(deg_to_rad(float(yaw_deg))), -cos(deg_to_rad(float(yaw_deg))))
	var half_run: float = float(def.get("run_m", ROOF_PANEL_WIDTH_M)) * 0.5
	var half_rise: float = roof_panel_rise(def) * 0.5
	var best: Vector3 = Vector3(NAN, NAN, NAN)
	var best_yaw: int = 0
	var best_d: float = ANCHOR_REACH_M

	for edge in roof_connections(cfg, rows, spot):
		var across: float = facing.dot(edge["n"])

		if absf(across) < FACING_COS - 0.001:
			continue

		var rising: Vector2 = (edge["n"] as Vector2) * signf(across)
		var yaw: int = posmod(int(round(rad_to_deg(atan2(-rising.x, -rising.y)))), 360)   # the turn whose -Z is `rising`
		var leave: Vector2 = -rising if mode > 0 else rising   # the way the panel goes on from the edge
		var at: Vector3 = edge["p"]
		var other: Vector3 = Vector3(at.x - leave.x * half_run, at.y + (half_rise if mode > 0 else -half_rise), at.z - leave.y * half_run)   # the middle the other mode puts on this edge

		if Vector2(spot.x - other.x, spot.z - other.z).length() < 0.05 and absf(spot.y - other.y) < PLAN_PANEL_RISE_M:
			return [other, yaw, true]   # across the ground exact, in height near: a plan set down on uneven ground stands a little higher or lower than it was drawn (Dave 19 Dec 2026, town hall porch roof)

		var middle: Vector3 = Vector3(at.x + leave.x * half_run, at.y + (-half_rise if mode > 0 else half_rise), at.z + leave.y * half_run)

		if spot.distance_to(other) < spot.distance_to(middle) - ROOF_OTHER_WAY_M:
			middle = other   # aimed clearly at the other way on this edge: hanging down from it or rising from it, whatever the wheel (Dave 19 Dec 2026)
		var d: float = minf(Vector2(spot.x - at.x, spot.z - at.z).length(), Vector2(spot.x - middle.x, spot.z - middle.z).length())

		if d >= ANCHOR_REACH_M:
			continue

		if is_nan(best.x) or d < best_d - ANCHOR_TIE_M or (d <= best_d + ANCHOR_TIE_M and absf(middle.y - spot.y) < absf(best.y - spot.y)):
			best = middle
			best_yaw = yaw
			best_d = d

	return [] if is_nan(best.x) else [best, best_yaw, true]


# Which way a roof panel should first be offered from where the player faces (Dave 5 Dec 2026: inside a building, aiming at a wall top, it "only wants
# to clip on facing outside not leaning over the inside"): 180 when the panel rested at `yaw_deg` would hang outside the building while the one
# turned half round, on the same edge and with the same `mode`, lies over a foundation or a ceiling (rows: {"pos", "state", "yaw"}); else 0. So from
# inside a room the first offer covers the room, as it does from outside. A choice of the ghost only: the client sends the turn it shows and the
# server's snap (roof_panel_spot, the same rule on both sides) takes any turn that rests on an edge; R turns it half round again.
static func roof_panel_room_turn(cfg: Dictionary, def: Dictionary, spot: Vector3, yaw_deg: int, mode: int, rows: Array) -> int:
	var ahead: Array = roof_panel_spot(cfg, def, spot, yaw_deg, mode, rows)
	var behind: Array = roof_panel_spot(cfg, def, spot, posmod(yaw_deg + 180, 360), mode, rows)

	if ahead.is_empty() or behind.is_empty():
		return 0

	return 180 if not over_building(cfg, ahead[0], rows) and over_building(cfg, behind[0], rows) else 0


# Whether `spot` lies over a foundation or a ceiling (piece_kind "floor") of rows ({"pos", "state", "yaw"}), across the ground: under a roof's cover.
static func over_building(cfg: Dictionary, spot: Vector3, rows: Array) -> bool:
	for row in rows:
		var base: Dictionary = structure_of_state(cfg, int(row["state"]))

		if (bool(base.get("foundation", false)) or str(base.get("piece_kind", "")) == "floor") and holds(base, row, spot):
			return true

	return false


# The points and ways out of roof_connections edges, as packed arrays for the corner pair loops.
static func _edge_points(edges: Array) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	out.resize(edges.size())

	for k in edges.size():
		out[k] = edges[k]["p"]

	return out


# The edges whose point is within reach of spot across the ground, in their order: no corner farther off can come within ANCHOR_REACH_M.
static func _edges_near(ps: PackedVector3Array, spot: Vector3, reach: float) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()

	for k in ps.size():
		if Vector2(ps[k].x - spot.x, ps[k].z - spot.z).length() <= reach:
			out.append(k)

	return out


static func _edge_normals(edges: Array) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	out.resize(edges.size())

	for k in edges.size():
		out[k] = edges[k]["n"]

	return out


# A roof corner under the eaves (Dave 19 Dec 2026, the barn's hip roof with a Roof 45 overhang): the square outside a building's corner where two panels
# falling outward from the wall tops (roof_panel_spot mode 1) meet. Its faces rise back toward the building, its high inner corner on the building's
# corner at the wall tops and its middle half its rise below them; both panels must stand, and their slope is its shape. `edges` as roof_connections.
# Returns [middle, yaw in degrees, the structure kind, ground distance to `spot`] or [].
static func _eave_corner(cfg: Dictionary, def: Dictionary, spot: Vector3, edges: Array, rows: Array) -> Array:
	var half_run: float = float(def.get("run_m", ROOF_PANEL_WIDTH_M)) * 0.5
	var best: Array = []
	var best_d: float = ANCHOR_REACH_M

	var ps: PackedVector3Array = _edge_points(edges)
	var ns: PackedVector2Array = _edge_normals(edges)
	var near: PackedInt32Array = _edges_near(ps, spot, ANCHOR_REACH_M + half_run * 3.0 + 0.1)   # the eave corner's middle is 3 half runs from its edges

	for i in near:
		for j in near:
			if i == j or absf(ps[i].y - ps[j].y) > 0.05 or absf(ns[i].dot(ns[j])) > 0.01:
				continue

			var a: Vector3 = ps[i]
			var b: Vector3 = ps[j]

			for si in [1.0, -1.0]:
				for sj in [1.0, -1.0]:
					var ra: Vector2 = ns[i] * si   # the ways out of the building across each edge
					var rb: Vector2 = ns[j] * sj

					if (Vector2(a.x, a.z) + rb * half_run).distance_to(Vector2(b.x, b.z) + ra * half_run) > 0.05:
						continue   # the two wall cells do not end at one corner

					var mid: Vector2 = Vector2(a.x, a.z) + ra * half_run + rb * half_run * 2.0
					var d: float = mid.distance_to(Vector2(spot.x, spot.z))

					if d >= best_d:
						continue

					var slope: String = _falling_panel_slope(cfg, Vector2(a.x, a.z) + ra * half_run, a.y, -ra, rows)

					if slope != "" and slope == _falling_panel_slope(cfg, Vector2(b.x, b.z) + rb * half_run, a.y, -rb, rows):
						best = [mid, a.y, -ra, -rb, slope]
						best_d = d

	if best.is_empty():
		return []

	var yaw: int = 0

	for pair in [[best[2], best[3]], [best[3], best[2]]]:   # the turn whose -Z and -X are the two rising ways, as roof_hip_pick
		var t: float = atan2(-(pair[0] as Vector2).x, -(pair[0] as Vector2).y)

		if Vector2(-cos(t), sin(t)).dot(pair[1]) > 0.99:
			yaw = posmod(int(round(rad_to_deg(t))), 360)
			break

	var kind: String = str(def.get("kind", ""))
	var shape: String = kind if absf(float(best[4]) - float(def.get("slope_deg", 45.0))) < 0.5 else str(def.get("slope_twin", ""))

	if not cfg["structures"].has(shape):
		return []

	var m: Vector2 = best[0]
	return [Vector3(m.x, float(best[1]) - roof_panel_rise(cfg["structures"][shape]) * 0.5, m.y), yaw, shape, best_d]


# The slope (as a String, "" for none) of a roof panel whose middle stands at `mid` across the ground, half its rise below `top`, rising `rising`.
static func _falling_panel_slope(cfg: Dictionary, mid: Vector2, top: float, rising: Vector2, rows: Array) -> String:
	for row in rows:
		var base: Dictionary = structure_of_state(cfg, int(row["state"]))
		var pos: Vector3 = row["pos"]

		if str(base.get("piece_kind", "")) != ROOF_PANEL_KIND or Vector2(pos.x, pos.z).distance_to(mid) > 0.05 or absf(pos.y + roof_panel_rise(base) * 0.5 - top) > 0.05:
			continue

		var turn: float = deg_to_rad(float(row.get("yaw", 0.0)))

		if Vector2(-sin(turn), -cos(turn)).dot(rising) > 0.99:
			return str(base.get("slope_deg", 45.0))

	return ""


# A hanging lantern on a post (structures.json "post_hang"; Dave 19 Dec 2026, the barn: "put lanterns on the stable posts"): aimed within
# POST_HANG_REACH_M of a pillar across the ground, between its foot and its top, it hangs at the aimed height on the pillar's side nearest the aim.
# Returns [spot, yaw in degrees, true] or [] when no pillar is near.
const POST_HANG_REACH_M := 0.8
const POST_HANG_OUT_M := 0.4    # its middle this far from the pillar's middle: clear of a 0.4 m post
const POST_HANG_RING_M := 0.4   # its ring (the top of its look) above its spot: under the pillar's top

static func post_hang_spot(cfg: Dictionary, spot: Vector3, yaw_deg: int, rows: Array) -> Array:
	var best: Array = []
	var best_d: float = POST_HANG_REACH_M

	for row in rows:
		var base: Dictionary = structure_of_state(cfg, int(row["state"]))

		if str(base.get("piece_kind", "")) != PILLAR_KIND:
			continue

		var pos: Vector3 = row["pos"]
		var out: Vector2 = Vector2(spot.x - pos.x, spot.z - pos.z)
		var d: float = out.length()

		if d >= best_d or spot.y < pos.y or spot.y + POST_HANG_RING_M > pos.y + float(base.get("height_m", WALL_HEIGHT_M)):
			continue

		out = (out / d if d > 0.01 else Vector2(0.0, 1.0)) * POST_HANG_OUT_M
		best = [Vector3(pos.x + out.x, spot.y, pos.z + out.y), yaw_deg, true]
		best_d = d

	return best


# A roof corner (GOALS-REPAIR A-37, piece_kind ROOF_HIP_KIND) covers the 2 m square at a building's corner where two roof runs meet: two sloped faces, each
# the continuation of the panels rising from one of the two edges, meeting along a hip from the low outer corner up to the high inner one. In its own space
# its spot is the square's middle, its faces rise toward -Z and toward -X: the outer corner is (+1, -rise / 2, +1), the inner (-1, +rise / 2, -1).
# It rests on two horizontal edges at right angles (roof_connections: wall tops, ceiling edges, panel ends) whose rising panels would have the same middle:
# the two wall tops meeting at a corner. One item and blueprint per tier, two placed shapes: the row's own slope (45) and its "slope_twin" row (65). The
# shape follows the panel already standing beside it on either side (the same edge height, rising the same way); with none there, `mode` picks it
# (0: the row's own, 1: the twin; the wheel), unless `spot` is exactly one shape's middle (a saved plan replayed, an answer re-picked): that shape.
# Returns [middle, yaw in degrees, the structure kind] or [] when no corner is near `spot`. Edges count by their corner's middle across the ground, and
# between storeys by the edge whose corner (at either shape) stands nearest the cursor's height, so an answer snaps to itself.
# An inside corner (row "valley": true, Dave 5 Dec 2026) covers the square inside an L where two runs meet: its faces rise the same ways and its low corner
# (+1, -rise / 2, +1) is where the two wall tops meet, but the faces meet in a valley up to (-1, +rise / 2, -1) and its other two corners are high. Its
# square is one run on from each edge's panel, along the other edge's rising way: the panels beside it rise from those edges. It has no twin.
static func roof_hip_pick(cfg: Dictionary, def: Dictionary, spot: Vector3, mode: int, rows: Array, yaw_deg: int = 0) -> Array:
	if str(def.get("piece_kind", "")) == ROOF_GABLE_KIND:
		return roof_gable_pick(cfg, def, spot, rows, yaw_deg)   # a gable end is shaped the same way: the roof over it picks its row

	var half_run: float = float(def.get("run_m", ROOF_PANEL_WIDTH_M)) * 0.5
	var valley: bool = bool(def.get("valley", false))
	var edges: Array = roof_connections(cfg, rows, spot)
	var best: Array = []
	var best_d: float = ANCHOR_REACH_M
	var twin_def: Dictionary = cfg["structures"].get(str(def.get("slope_twin", "")), def)
	var lifts: Array = [0.0, roof_panel_rise(def) * 0.5, roof_panel_rise(twin_def) * 0.5]   # the cursor may be at the edges' height or at either shape's middle
	var gap_of: Callable = func(y: float) -> float: return lifts.map(func(l): return absf(y + float(l) - spot.y)).min()

	var ps: PackedVector3Array = _edge_points(edges)   # read once: the pair loop below is edges x edges (Lane A #2724: a roof corner took about 125 ms)
	var ns: PackedVector2Array = _edge_normals(edges)
	var near: PackedInt32Array = _edges_near(ps, spot, ANCHOR_REACH_M + ANCHOR_TIE_M + half_run * 3.0 + 0.1)   # a corner's middle is at most 3 half runs from its edges

	for i in near:
		for j in near:
			if i == j or absf(ps[i].y - ps[j].y) > 0.05 or absf(ns[i].dot(ns[j])) > 0.01:
				continue

			for si in [1.0, -1.0]:
				for sj in [1.0, -1.0]:
					var a: Vector3 = ps[i]
					var b: Vector3 = ps[j]
					var ra: Vector2 = ns[i] * si
					var rb: Vector2 = ns[j] * sj
					var mid: Vector2 = Vector2(a.x, a.z) + ra * half_run
					var meet: Vector2 = Vector2(b.x, b.z) + rb * half_run

					if valley:   # one run on from each edge's panel, along the other edge's rising way
						mid += rb * half_run * 2.0
						meet += ra * half_run * 2.0

					if mid.distance_to(meet) > 0.05:
						continue

					var d: float = mid.distance_to(Vector2(spot.x, spot.z))

					if d < best_d - ANCHOR_TIE_M or (best.size() > 0 and d <= best_d + ANCHOR_TIE_M and float(gap_of.call(a.y)) < float(gap_of.call(float(best[1])))):   # stacked storeys: the corner nearest the cursor's height
						best = [mid, a.y, ra, rb]
						best_d = d

	var eave: Array = [] if valley else _eave_corner(cfg, def, spot, edges, rows)

	if not eave.is_empty() and (best.is_empty() or float(eave[3]) < best_d):
		return eave.slice(0, 3)

	if best.is_empty():
		return []

	var m: Vector2 = best[0]
	var base_y: float = best[1]
	var yaw: int = -1

	for pair in [[best[2], best[3]], [best[3], best[2]]]:   # the turn whose -Z and -X are the two rising ways (a building may stand at any turn)
		var t: float = atan2(-(pair[0] as Vector2).x, -(pair[0] as Vector2).y)
		var minus_x: Vector2 = Vector2(-cos(t), sin(t))

		if minus_x.dot(pair[1]) > 0.99:
			yaw = posmod(int(round(rad_to_deg(t))), 360)
			break

	var kind: String = str(def.get("kind", ""))
	var twin: String = str(def.get("slope_twin", ""))
	var shape: String = twin if mode > 0 and twin != "" else kind
	var beside: String = _hip_neighbor_slope(cfg, m, base_y, best[2], best[3], rows)

	if twin != "" and absf(spot.y - (base_y + roof_panel_rise(twin_def) * 0.5)) < 0.05:
		shape = twin   # the cursor is exactly the 65 shape's middle (a saved plan replayed, or the answer re-picked): that shape
	elif twin != "" and absf(spot.y - (base_y + roof_panel_rise(def) * 0.5)) < 0.05:
		shape = kind

	if beside != "" and twin != "":
		shape = kind if absf(float(beside) - float(def.get("slope_deg", 45.0))) < 0.5 else twin

	var shaped: Dictionary = cfg["structures"].get(shape, def)
	return [Vector3(m.x, base_y + roof_panel_rise(shaped) * 0.5, m.y), yaw, shape]


# The slope (as a String, "" for none) of a roof panel standing beside a corner square: on the edge height `base_y`, its middle one run along the edges
# from the square's middle `m` and rising the way of the face it continues (ra or rb).
static func _hip_neighbor_slope(cfg: Dictionary, m: Vector2, base_y: float, ra: Vector2, rb: Vector2, rows: Array) -> String:
	for row in rows:
		var base: Dictionary = structure_of_state(cfg, int(row["state"]))

		if str(base.get("piece_kind", "")) != ROOF_PANEL_KIND:
			continue

		var turn: float = deg_to_rad(float(row.get("yaw", 0.0)))
		var rising: Vector2 = Vector2(-sin(turn), -cos(turn))
		var pos: Vector3 = row["pos"]
		var run: float = float(base.get("run_m", ROOF_PANEL_WIDTH_M))

		if absf(pos.y - roof_panel_rise(base) * 0.5 - base_y) > 0.05:
			continue

		for pair in [[ra, rb], [rb, ra]]:   # the panel continuing face ra stands one run along rb, rising ra
			if rising.dot(pair[0]) > 0.99 and Vector2(pos.x, pos.z).distance_to(m + (pair[1] as Vector2) * run) < 0.1:
				return str(float(base.get("slope_deg", 45.0)))

	return ""


# True when the low edge of a roof panel of `kit_id` at `spot` (its middle), turned `yaw_deg`, would sink into the ground: `height` is Callable(x, z) -> ground
# height (NAN where unknown). The low edge's middle and both its ends are sampled; a panel falling away from a wall top can run into the ground.
static func roof_panel_buried(cfg: Dictionary, kit_id: String, spot: Vector3, yaw_deg: int, height: Callable) -> bool:
	var def: Dictionary = structure_of_kit(cfg, kit_id)

	if str(def.get("piece_kind", "")) != ROOF_PANEL_KIND:
		return false

	var turn: float = deg_to_rad(float(yaw_deg))
	var rising: Vector2 = Vector2(-sin(turn), -cos(turn))
	var along: Vector2 = Vector2(cos(turn), -sin(turn))
	var low_mid: Vector2 = Vector2(spot.x, spot.z) - rising * (float(def.get("run_m", ROOF_PANEL_WIDTH_M)) * 0.5)
	var low_y: float = spot.y - roof_panel_rise(def) * 0.5

	for s in [-1.0, 0.0, 1.0]:
		var at: Vector2 = low_mid + along * (s * ROOF_PANEL_WIDTH_M * 0.5)
		var ground: float = float(height.call(at.x, at.y))

		if not is_nan(ground) and ground > low_y + ROOF_BURY_M:
			return true

	return false


# A copy of `cfg` in which every Roof 65 panel, corner and inside corner row has "slope_was_deg" `was`: reshaped_roof_shifts then moves a piece saved at
# `was` degrees (25 for a world or plan saved before ROOF_65_DEG, newWallPlan.md section 7 items 4 and 10).
const ROOF_65_DEG := 26.565


static func roof_65_was(cfg: Dictionary, was: float) -> Dictionary:
	var out: Dictionary = cfg.duplicate(true)
	out.erase("_kind_of_state")   # the cached rows are the old ones

	for kind in out.get("structures", {}):
		var def: Dictionary = out["structures"][kind]

		if _is_roof(def) and absf(float(def.get("slope_deg", 45.0)) - ROOF_65_DEG) < 0.01:
			def["slope_was_deg"] = was

	return out


# The 4 m wall update (newWallPlan.md section 7, Dave 13 Dec 2026, D1 and D2). A saved world or plan made before it has its walls, doorways, windows, pillars and
# stairs 2.4 m high (the stairs' box 1.6 m, 2.4 m long). `walls_were` is a copy of `cfg` with those rows as they were: each row that has "height_m_was" gets it
# back as "height_m", and "footprint_z_was" (the stairs) as "footprint_z", so snap finds what every piece rests on with the old heights, before any piece grows.
# The row keeps its "height_m_was": it is what marks a growing piece.
const HOLDS_UP_SNAP_M := 12.0   # the rows one piece's snap reads round it (a foundation's anchors, a panel's edges, ROOF_ROW_REACH_M; a ceiling hung 3 cells off a foundation reads it: R-BUILD-CEILING-REACH)
const HOLDS_UP_NEAR_M := 4.5    # a piece resting on a base stands this close to it across the ground (a 65 panel's middle is a run off its wall top)
const WALLS_OLD_M := 2.4        # a growing piece's old top above its spot
const WALLS_LIFT_M := 1.6       # what a piece resting on top of a growing piece rises: the 4.0 m storey over the 2.4 m one
const WALLS_STAIR_SHIFT_M := 0.8   # an old stair, now 1.6 m longer at each end, moves this far toward its top so its foot stays (section 7 item 6)
const LIFT_UNDER_M := 3.0       # a player, a drop or a fire is lifted by a building piece whose old top lies at most this far under it
const LIFT_CELL_M := 4.0        # the cells of the rows' index (a piece is at most 4 m across)


static func walls_were(cfg: Dictionary) -> Dictionary:
	var out: Dictionary = cfg.duplicate(true)
	out.erase("_kind_of_state")   # the cached rows are the new ones

	for kind in out.get("structures", {}):
		var def: Dictionary = out["structures"][kind]

		if def.has("height_m_was"):
			def["height_m"] = def["height_m_was"]

		if def.has("footprint_z_was"):
			def["footprint_z"] = def["footprint_z_was"]

	return out


# How far each row of `rows` ({"pos", "state", "yaw" degrees}: every built piece and blueprint site of a world or plan, built or not) rises in the 4 m wall update,
# worked out with `cfg` as walls_were gives it (newWallPlan.md section 7 items 2, 3 and 7). A piece's lift is the lift of what it rests on, plus WALLS_LIFT_M
# when that base is a growing piece and the piece's spot is at or above the base's old top (a door in its doorway, or a lantern on a wall face, is below it).
# What a piece rests on is found as the server does (server_items.gd _rests_on): the rows round it are snapped again where it stands, and each one without
# which it no longer snaps there is a base. A site counts as a base. A piece on a foundation's top, or that snaps to nothing, takes the lift of the highest
# building piece under it (lift_under). A piece is done after all its bases; a loop of support (an old save) then takes the highest result of the bases that
# are done, so the pass always ends. Returns {"lifts": [one float a row], "notes": [[row, why], ...], "grid" and "defs": what lift_under reads}: why is "gable" (a
# gable lifted higher than a roof panel within 2 m of it), "gap" (a piece on bases that lift differently: it stays on the one that gave its lift) or "loop".
# shortcut: each piece with a base candidate near it is snapped about twice for each such candidate; a live world of some thousand pieces takes minutes
# at the one load. A piece on a foundation's top skips it (most walls).
static func wall_lifts(cfg: Dictionary, rows: Array) -> Dictionary:
	var n: int = rows.size()
	var lifts: Array = []
	lifts.resize(n)
	lifts.fill(0.0)
	var defs: Array = []
	var grid: Dictionary = {}

	for i in n:
		var def: Dictionary = structure_of_state(cfg, int(rows[i]["state"]))
		defs.append(def)

		if def.is_empty():
			continue

		var cell: Vector2i = _lift_cell(rows[i]["pos"])

		if not grid.has(cell):
			grid[cell] = []

		(grid[cell] as Array).append(i)

	var bases: Array = []
	var notes: Array = []

	for i in n:
		bases.append(_lift_bases(cfg, rows, defs, grid, i))

	var done: Array = []
	done.resize(n)
	done.fill(false)

	for i in n:
		done[i] = (bases[i] as Array).is_empty()

	var progress: bool = true

	while progress:
		progress = false

		for i in n:
			if done[i] or not (bases[i] as Array).all(func(b): return done[int(b)]):
				continue

			_lift_settle(rows, defs, lifts, bases, i, notes)
			done[i] = true
			progress = true

	for i in n:
		if not done[i]:   # a loop of support: the highest result of the bases that are done, else 0
			_lift_settle(rows, defs, lifts, bases, i, notes, done)
			done[i] = true
			notes.append([i, "loop"])

	for i in n:   # a gable higher than a panel beside it: a wall stacked under it to fill a gable end grew (item 7)
		if str(defs[i].get("piece_kind", "")) != ROOF_GABLE_KIND:
			continue

		for j in _lift_near(grid, rows[i]["pos"], 2.0):
			var other: Dictionary = defs[int(j)]

			if str(other.get("piece_kind", "")) == ROOF_PANEL_KIND and Vector2(rows[int(j)]["pos"].x - rows[i]["pos"].x, rows[int(j)]["pos"].z - rows[i]["pos"].z).length() <= 2.0 and float(lifts[i]) > float(lifts[int(j)]) + 0.05:
				notes.append([i, "gable"])
				break

	return {"lifts": lifts, "notes": notes, "grid": grid, "defs": defs}


static func _lift_cell(pos: Vector3) -> Vector2i:
	return Vector2i(floori(pos.x / LIFT_CELL_M), floori(pos.z / LIFT_CELL_M))


# The row indexes of the index `grid` whose cell lies within `reach` of `pos` across the ground (the rows are then filtered by the caller).
static func _lift_near(grid: Dictionary, pos: Vector3, reach: float) -> Array:
	var out: Array = []
	var span: int = ceili(reach / LIFT_CELL_M)
	var c: Vector2i = _lift_cell(pos)

	for dx in range(-span, span + 1):
		for dz in range(-span, span + 1):
			out.append_array(grid.get(c + Vector2i(dx, dz), []))

	return out


# The most `base` row gives a piece standing at `spot`: its own lift, and WALLS_LIFT_M more when it is a growing piece and `spot` is at or above its old top.
static func _lift_from(rows: Array, defs: Array, lifts: Array, base: int, spot: Vector3) -> float:
	var extra: float = WALLS_LIFT_M if defs[base].has("height_m_was") and spot.y >= float(rows[base]["pos"].y) + WALLS_OLD_M - 0.05 else 0.0
	return float(lifts[base]) + extra


static func _lift_settle(rows: Array, defs: Array, lifts: Array, bases: Array, i: int, notes: Array, done: Array = []) -> void:
	var best: float = -1.0
	var worst: float = INF
	var counted: int = 0

	for b in bases[i]:
		if not done.is_empty() and not bool(done[int(b)]):
			continue

		var got: float = _lift_from(rows, defs, lifts, int(b), rows[i]["pos"])
		best = maxf(best, got)
		worst = minf(worst, got)
		counted += 1

	lifts[i] = maxf(best, 0.0)

	if counted > 1 and best - worst > 0.05:
		notes.append([i, "gap"])   # it stays on the base that gave its lift and leaves a gap at the lower one


# The rows piece `i` rests on, or the highest building piece under it when it snaps to nothing, or none (lift 0).
static func _lift_bases(cfg: Dictionary, rows: Array, defs: Array, grid: Dictionary, i: int) -> Array:
	var def: Dictionary = defs[i]
	var pos: Vector3 = rows[i]["pos"]

	if def.is_empty() or bool(def.get("foundation", false)):
		return []

	var near: Array = []
	var candidates: Array = []

	for j in _lift_near(grid, pos, HOLDS_UP_SNAP_M):
		if int(j) == i:
			continue

		var flat: float = Vector2(rows[int(j)]["pos"].x - pos.x, rows[int(j)]["pos"].z - pos.z).length()

		if flat > HOLDS_UP_SNAP_M:
			continue

		var other: Dictionary = defs[int(j)]

		if not (bool(other.get("foundation", false)) or bool(other.get("piece", false))):
			continue   # the rows a snap reads (server_items.gd _rests_on)

		var on_slab: bool = bool(other.get("foundation", false)) and absf(float(rows[int(j)]["pos"].y) + anchor_top(other) - pos.y) <= 0.06 and holds(other, rows[int(j)], pos)

		if on_slab:
			return []   # it stands on a foundation's top: nothing above the ground floor moves it

		near.append({"pos": rows[int(j)]["pos"], "state": int(rows[int(j)]["state"]), "yaw": float(rows[int(j)].get("yaw", 0.0)), "i": int(j)})

		if flat <= HOLDS_UP_NEAR_M and not bool(other.get("foundation", false)):
			candidates.append(near.size() - 1)

	var kit: String = str(def.get("kit", ""))
	var out: Array = []

	if kit != "" and not candidates.is_empty():
		var yaw: int = int(round(float(rows[i].get("yaw", 0.0))))
		var hung: bool = str(def.get("piece_kind", "")) in ["wall", ROOF_GABLE_KIND, PILLAR_KIND]   # a gable, wall or pillar hangs under what is above it

		for mode in [0, 1]:
			var with_all: Array = snap(cfg, kit, pos, yaw, near, mode)

			if not bool(with_all[2]) or (with_all[0] as Vector3).distance_to(pos) > 0.05:
				continue

			for k in candidates:
				var row: Dictionary = near[int(k)]

				if float(row["pos"].y) > pos.y + 0.05 and not hung:
					continue   # nothing above it holds it up

				var without: Array = snap(cfg, kit, pos, yaw, near.filter(func(r): return r != row), mode)
				var only: Array = snap(cfg, kit, pos, yaw, [row], mode)
				var roof_row: bool = _is_roof(defs[int(row["i"])])

				if not bool(without[2]) or (without[0] as Vector3).distance_to(pos) > 0.05 or (not roof_row and bool(only[2]) and (only[0] as Vector3).distance_to(pos) <= 0.05):
					out.append(int(row["i"]))

			break

	if out.is_empty() and str(def.get("piece_kind", "")) in ["floor", "wall", PILLAR_KIND]:
		out = _lift_seats(rows, defs, grid, pos, i)   # a ceiling on two or more walls snaps without any one of them, so snap named none

	if out.is_empty():
		var under: int = _lift_under_row(rows, defs, grid, pos, i)

		if under < 0 and not bool(defs[i].get("piece", false)) and not bool(defs[i].get("foundation", false)):
			under = _lift_wall_face(rows, defs, grid, pos)   # a wall torch or lantern row hung on a wall face takes its wall's lift (gate review of #2592)

		if under >= 0:
			out.append(under)

	return out


# The building pieces (not a foundation, a roof or a gable) whose old top is at the foot of piece `i` (at `pos`) and whose footprint across the ground touches its
# own: what a ceiling cell rests on when two or more walls hold it, or a wall on a ceiling's rim or on a wall below. Only for a piece that snap found no single
# base for (_lift_bases): a ceiling at the tops of two walls still snaps with either one gone, so no wall is "needed".
static func _lift_seats(rows: Array, defs: Array, grid: Dictionary, pos: Vector3, i: int) -> Array:
	var out: Array = []
	var mine: Array = _box(defs[i], pos, float(rows[i].get("yaw", 0.0)))
	mine[3] = 0.0   # across the ground only: the heights were asked above
	mine[4] = 1.0

	for j in _lift_near(grid, pos, LIFT_CELL_M):
		var other: Dictionary = defs[int(j)]

		if int(j) == i or other.is_empty() or not bool(other.get("piece", false)) or bool(other.get("foundation", false)) or _is_roof(other) or str(other.get("piece_kind", "")) == ROOF_GABLE_KIND:
			continue

		var box: Array = _box(other, rows[int(j)]["pos"], float(rows[int(j)].get("yaw", 0.0)))

		if absf(float(box[4]) - pos.y) > 0.06:
			continue

		box[3] = 0.0
		box[4] = 1.0

		if _boxes_meet(mine, box):
			out.append(int(j))

	return out


# The highest building piece (not a roof or a gable) under `pos`: its old box holds the spot across the ground and its old top is at most LIFT_UNDER_M under the spot
# and not over it by more than 0.05 m. -1 for none. `skip` is a row left out (the piece itself).
static func _lift_under_row(rows: Array, defs: Array, grid: Dictionary, pos: Vector3, skip: int = -1) -> int:
	var best: int = -1
	var best_top: float = -INF

	for j in _lift_near(grid, pos, LIFT_CELL_M):
		var other: Dictionary = defs[int(j)]

		if int(j) == skip or other.is_empty() or not (bool(other.get("foundation", false)) or bool(other.get("piece", false))) or _is_roof(other) or str(other.get("piece_kind", "")) == ROOF_GABLE_KIND:
			continue

		var box: Array = _box(other, rows[int(j)]["pos"], float(rows[int(j)].get("yaw", 0.0)))
		var apart: Vector2 = Vector2(pos.x, pos.z) - (box[0] as Vector2)
		var half: Vector2 = box[1]

		if absf(apart.dot(_side(box, 0))) > half.x or absf(apart.dot(_side(box, 1))) > half.y:
			continue

		var top: float = float(box[4])

		if top > pos.y + 0.05 or top < pos.y - LIFT_UNDER_M or top <= best_top:
			continue

		best = int(j)
		best_top = top

	return best


# How far a thing that is not a row (a player, a dropped item, a fire, a rest point) at `spot` rises: the lift of the highest building piece under it (item 8).
# `built` is wall_lifts' result for the same `rows`.
static func lift_under(rows: Array, built: Dictionary, spot: Vector3) -> float:
	var under: int = _lift_under_row(rows, built["defs"], built["grid"], spot)

	if under < 0:
		under = _lift_wall_face(rows, built["defs"], built["grid"], spot)   # gate review of #2592: a thing hung on a wall face takes its wall's lift (item 2)

	return 0.0 if under < 0 else _lift_from(rows, built["defs"], built["lifts"], under, spot)


# The wall (or doorway, window, pillar) whose old box, grown LIFT_FACE_M across its thickness, holds `pos` across the ground and in height: what a lantern
# or a shelf hung on its face rests on. -1 when none.
const LIFT_FACE_M := 0.4

static func _lift_wall_face(rows: Array, defs: Array, grid: Dictionary, pos: Vector3) -> int:
	var best: int = -1
	var best_foot: float = -INF

	for j in _lift_near(grid, pos, LIFT_CELL_M):
		var other: Dictionary = defs[int(j)]

		if other.is_empty() or not str(other.get("piece_kind", "")) in ["wall", PILLAR_KIND]:
			continue

		var box: Array = _box(other, rows[int(j)]["pos"], float(rows[int(j)].get("yaw", 0.0)))
		var apart: Vector2 = Vector2(pos.x, pos.z) - (box[0] as Vector2)
		var half: Vector2 = box[1]

		if absf(apart.dot(_side(box, 0))) <= half.x + 0.05 and absf(apart.dot(_side(box, 1))) <= half.y + LIFT_FACE_M and pos.y >= float(box[3]) - 0.05 and pos.y <= float(box[4]) + 0.05 and float(box[3]) > best_foot:
			best = int(j)   # the upper wall where two meet at a storey line
			best_foot = float(box[3])

	return best


# Whether stairs row `i` of `rows` (after the update: `cfg` is the live config and the rows are the moved ones) meets another standing piece: a wall, a doorway, a
# pillar, another stair, a fence, a foundation or a ceiling cell it was not standing on (newWallPlan.md section 7 item 7). Touching only does not meet.
static func stair_meets(cfg: Dictionary, rows: Array, i: int) -> bool:
	var mine: Array = _box(structure_of_state(cfg, int(rows[i]["state"])), rows[i]["pos"], float(rows[i].get("yaw", 0.0)))

	for j in rows.size():
		if j == i:
			continue

		var other: Dictionary = structure_of_state(cfg, int(rows[j]["state"]))

		if other.is_empty() or not (bool(other.get("foundation", false)) or bool(other.get("piece", false))) or _is_roof(other) or str(other.get("piece_kind", "")) == ROOF_GABLE_KIND:
			continue

		if Vector2(rows[j]["pos"].x - rows[i]["pos"].x, rows[j]["pos"].z - rows[i]["pos"].z).length() > 6.0:
			continue

		if _boxes_meet(mine, _box(other, rows[j]["pos"], float(rows[j].get("yaw", 0.0)))):
			return true

	return false


# Roof 65 was 65 degrees up from flat until Dave's 5 Dec 2026 ruling (R-BUILD-ROOF-65: it is the lower slope, 65 from upright), and 25 degrees until
# his 13 Dec 2026 ruling ("then make it 26.6deg", newWallPlan.md D5): ROOF_65_DEG, the angle whose rise is exactly 1.0 m over the 2 m run. A saved
# world keeps each piece's middle, so its Roof 65 panels and corners (rows with "slope_was_deg") would hang where the steep shape had them. This gives the
# height each row of `rows` ({"pos", "state", "yaw" degrees}) moves by so every roof piece keeps the end it rests on: a panel or corner on a wall top or
# ceiling edge first, then those resting on a settled panel's end or an inside corner's high edge, in turn, so a whole roof comes down together. A panel
# resting on nothing keeps its low end. 0.0 for every other row; all 0.0 when no row has the old shape.
static func reshaped_roof_shifts(cfg: Dictionary, rows: Array) -> Array:
	var shifts: Array = []
	shifts.resize(rows.size())
	shifts.fill(0.0)
	var roofs: Array = []
	var fixed: Array = []
	var any_old: bool = false

	for i in rows.size():
		var def: Dictionary = structure_of_state(cfg, int(rows[i]["state"]))

		if _is_roof(def):
			roofs.append(i)
			any_old = any_old or def.has("slope_was_deg")
		elif str(def.get("piece_kind", "")) in ["wall", "floor"]:
			fixed.append(rows[i])   # what a roof rests on that never moves: wall tops and ceiling edges (roof_connections)

	if not any_old:
		return shifts

	var held: Dictionary = {}   # Vector2i cell -> [[point at its old height, how far it moves], ...]: where settled pieces hold a roof up

	var by_cell: Dictionary = {}   # the walls and ceilings by ROOF_ROW_REACH_M cell, so each roof reads only those round it

	for row in fixed:
		var c: Vector2i = Vector2i(floori(row["pos"].x / ROOF_ROW_REACH_M), floori(row["pos"].z / ROOF_ROW_REACH_M))

		if not by_cell.has(c):
			by_cell[c] = []

		by_cell[c].append(row)

	for i in roofs:
		var c: Vector2i = Vector2i(floori(rows[i]["pos"].x / ROOF_ROW_REACH_M), floori(rows[i]["pos"].z / ROOF_ROW_REACH_M))
		var near: Array = []

		for dx in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				near.append_array(by_cell.get(c + Vector2i(dx, dz), []))

		for edge in roof_connections(cfg, near, rows[i]["pos"]):
			_hold(held, edge["p"], 0.0)

	var settled: Dictionary = {}
	var added: bool = true

	while added:
		added = false
		var now: Array = []   # [row index, its shift]: what this pass settles, held up only by what earlier passes settled

		for i in roofs:
			if settled.has(i):
				continue

			for end in _old_roof_ends(cfg, rows[i]):
				var moved: Variant = _held_at(held, end[0])

				if moved != null:
					now.append([i, float(moved) + float(end[1])])
					break

		for pair in now:
			settled[int(pair[0])] = true
			shifts[int(pair[0])] = float(pair[1])
			_offer_ends(cfg, rows[int(pair[0])], float(pair[1]), held)
			added = true

	for i in roofs:
		if not settled.has(i):
			shifts[i] = _old_half_drop(structure_of_state(cfg, int(rows[i]["state"])))   # resting on nothing: its low end stays

	return shifts


# How far the middle of a piece of row `def` comes down when its low end stays: its old half rise less its new one (0.0 for an unchanged row).
static func _old_half_drop(def: Dictionary) -> float:
	if not def.has("slope_was_deg"):
		return 0.0

	var run: float = float(def.get("run_m", ROOF_PANEL_WIDTH_M))
	return -(run * tan(deg_to_rad(float(def["slope_was_deg"]))) - roof_panel_rise(def)) * 0.5


# The points a roof row rested on in the old shape, each with what its own shift is less the shift of the point under it: a panel's low end (its middle
# drops by the change in half rise) and high end (it rises by it); a corner's two low edges.
static func _old_roof_ends(cfg: Dictionary, row: Dictionary) -> Array:
	var def: Dictionary = structure_of_state(cfg, int(row["state"]))
	var drop: float = _old_half_drop(def)
	var old_half: float = roof_panel_rise(def) * 0.5 - drop
	var half_run: float = float(def.get("run_m", ROOF_PANEL_WIDTH_M)) * 0.5
	var pos: Vector3 = row["pos"]

	if str(def.get("piece_kind", "")) == ROOF_PANEL_KIND:
		var low: Vector2 = world_of(row, Vector2(0.0, half_run))
		var high: Vector2 = world_of(row, Vector2(0.0, -half_run))
		return [[Vector3(low.x, pos.y - old_half, low.y), drop], [Vector3(high.x, pos.y + old_half, high.y), -drop]]

	var out: Array = []

	for local in [Vector2(0.0, half_run), Vector2(half_run, 0.0)]:   # a corner's low edges, at +Z and +X
		var at: Vector2 = world_of(row, local)
		out.append([Vector3(at.x, pos.y - old_half, at.y), drop])

	return out


# What a settled roof row holds up, at its old height, with how far each point moves: a panel's two ends, an inside corner's two high edges.
static func _offer_ends(cfg: Dictionary, row: Dictionary, shift: float, held: Dictionary) -> void:
	var def: Dictionary = structure_of_state(cfg, int(row["state"]))
	var half_run: float = float(def.get("run_m", ROOF_PANEL_WIDTH_M)) * 0.5
	var drop: float = _old_half_drop(def)
	var old_half: float = roof_panel_rise(def) * 0.5 - drop
	var pos: Vector3 = row["pos"]

	if str(def.get("piece_kind", "")) == ROOF_PANEL_KIND:
		var low: Vector2 = world_of(row, Vector2(0.0, half_run))
		var high: Vector2 = world_of(row, Vector2(0.0, -half_run))
		_hold(held, Vector3(low.x, pos.y - old_half, low.y), shift - drop)
		_hold(held, Vector3(high.x, pos.y + old_half, high.y), shift + drop)
	elif bool(def.get("valley", false)):
		for local in [Vector2(0.0, -half_run), Vector2(-half_run, 0.0)]:
			var at: Vector2 = world_of(row, local)
			_hold(held, Vector3(at.x, pos.y + old_half, at.y), shift + drop)


static func _hold(held: Dictionary, p: Vector3, shift: float) -> void:
	var cell: Vector2i = Vector2i(floori(p.x), floori(p.z))

	if not held.has(cell):
		held[cell] = []

	held[cell].append([p, shift])


# The shift of a held point within 0.05 m of `p`, or null.
static func _held_at(held: Dictionary, p: Vector3) -> Variant:
	var cell: Vector2i = Vector2i(floori(p.x), floori(p.z))

	for dx in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			for pair in held.get(cell + Vector2i(dx, dz), []):
				if (pair[0] as Vector3).distance_to(p) < 0.05:
					return float(pair[1])

	return null


# Aiming at the middle of a foundation's top puts a new one on it: the same spot, one body (def "stack_m", 2 m) higher, up to STACK_MAX_LAYERS
# in a column (Dave bug list 3 Nov, BUG-026: foundations stack vertically). Returns [spot, yaw, true, layers] or [] when the cursor is not over a foundation's middle.
const STACK_MAX_LAYERS := 4
const STACK_MIDDLE_M := 1.5

static func stack_rise(cfg: Dictionary, kit_id: String) -> float:
	return float(structure_of_kit(cfg, kit_id).get("stack_m", 0.0))


static func foundation_stack(def: Dictionary, spot: Vector3, rows: Array) -> Array:
	var rise: float = float(def.get("stack_m", 0.0))

	if rise <= 0.0:
		return []

	var half_x: float = minf(float(def.get("footprint_x", 4.0)) * 0.5, STACK_MIDDLE_M)
	var half_z: float = minf(float(def.get("footprint_z", 4.0)) * 0.5, STACK_MIDDLE_M)
	var top: Dictionary = {}
	var layers: int = 0

	for row in rows:
		if int(row["state"]) != int(def.get("state", -1)):
			continue

		var local: Vector2 = local_of(row, spot)

		if absf(local.x) > half_x or absf(local.y) > half_z:
			continue

		layers += 1

		if top.is_empty() or row["pos"].y > top["pos"].y:
			top = row

	if top.is_empty() or layers >= STACK_MAX_LAYERS or spot.y < top["pos"].y + float(def.get("top_m", 0.3)) - 0.6:
		return []

	return [Vector3(top["pos"].x, top["pos"].y + rise, top["pos"].z), posmod(int(round(float(top.get("yaw", 0.0)))), 360), true, layers]


# A foundation near another of its own kind (rows: {"pos", "state", "yaw"}) goes edge to edge with it at the SAME height (or corner to corner), so a run
# of foundations is one level slab; the mouse wheel then does nothing (it only lifts a foundation that has no neighbour). Returns [spot, yaw, true]
# (the "on a base" flag: the height comes from the neighbour, not the ground), or [] when no such foundation is within NEIGHBOR_REACH_M of the cursor.
const NEIGHBOR_REACH_M := 2.5

static func foundation_neighbor(def: Dictionary, spot: Vector3, rows: Array, cfg: Dictionary = {}) -> Array:
	var width: float = float(def.get("footprint_x", 4.0))
	var depth: float = float(def.get("footprint_z", 4.0))
	var best: Array = []
	var best_d: float = NEIGHBOR_REACH_M

	for row in rows:
		var base: Dictionary = {} if cfg.is_empty() else structure_of_state(cfg, int(row["state"]))

		if bool(base.get("foundation", false)) and (is_triangle(def) or is_triangle(base)):   # a triangle meets any foundation side to side, any tier (R-BUILD-TRIANGLES)
			for s in beside_spots(base, row, def):
				var at: Vector3 = s[0]
				var gap: float = Vector2(spot.x - at.x, spot.z - at.z).length()

				if gap < best_d and not _covered_at(cfg, at, rows, true):
					best_d = gap
					best = [at, int(s[1]), true]

			continue

		if int(row["state"]) != int(def.get("state", -1)):
			continue

		for ox in [-1, 0, 1]:
			for oz in [-1, 0, 1]:
				if ox == 0 and oz == 0:
					continue

				var flat: Vector2 = world_of(row, Vector2(float(ox) * width, float(oz) * depth))   # edge to edge along the neighbour's own sides, at its turn
				var cand: Vector3 = Vector3(flat.x, row["pos"].y, flat.y)
				var d: float = Vector2(spot.x - cand.x, spot.z - cand.z).length()

				if d >= best_d:
					continue

				var taken: bool = false

				for other in rows:
					if int(other["state"]) == int(def.get("state", -1)) and Vector2(other["pos"].x - cand.x, other["pos"].z - cand.z).length() < 0.5:
						taken = true

				if not taken:
					best_d = d
					best = [cand, posmod(int(round(float(row.get("yaw", 0.0)))), 360), true]

	return best


# Whether `at` lies inside a standing foundation (`foundations`) or a ceiling at its height, by its real shape: a side-to-side spot reflected back
# into a neighbour of another shape is taken (a triangle's middle sits only 0.58 m in from its side, so a middle-to-middle gap misses it).
static func _covered_at(cfg: Dictionary, at: Vector3, rows: Array, foundations: bool) -> bool:
	for other in rows:
		var odef: Dictionary = structure_of_state(cfg, int(other["state"]))
		var kind_ok: bool = bool(odef.get("foundation", false)) if foundations else (str(odef.get("piece_kind", "")) == "floor" and not bool(odef.get("foundation", false)) and absf(float(other["pos"].y) - at.y) < 0.1)

		if kind_ok and covers(odef, local_of(other, at), -SIDE_MATCH_M):
			return true

	return false


# Joins a piece to the pieces already standing (rows with "yaw", in degrees): a wall continues a wall end to end or turns the corner
# at its end, and also stands on the edge of a floor; a floor sits edge to edge against its own kind; a fence section or gate
# leaves either end of a standing section straight on or turned 45 or 90 degrees, sharing that end's post (buildables plan, batch B2). A
# fence here stands on the ground (its height is the cursor's, the server's ground; on a foundation's edge, snap() places it), and never doubles a section. Returns [spot, yaw] of the
# candidate within JOIN_REACH_M of the cursor, or [] when none is near.
const JOIN_REACH_M := 1.5

# A foundation set on the ground can be lifted by the mouse wheel in LIFT_STEP_M steps, up to LIFT_MAX_STEPS of them.
const LIFT_STEP_M := 0.1
const LIFT_MAX_STEPS := 10

static func _join(cfg: Dictionary, piece_kind: String, spot: Vector3, rows: Array) -> Array:
	if piece_kind == "":
		return []

	var best: Array = []
	var best_d: float = JOIN_REACH_M

	for row in rows:
		var base: Dictionary = structure_of_state(cfg, int(row["state"]))

		if base.is_empty() or bool(base.get("foundation", false)) or not bool(base.get("piece", false)) or not row.has("yaw"):
			continue

		var turn: float = deg_to_rad(float(row["yaw"]))
		var along: Vector3 = Vector3(cos(turn), 0.0, -sin(turn))
		var across: Vector3 = Vector3(sin(turn), 0.0, cos(turn))
		var other: String = str(base.get("piece_kind", ""))
		var yaw_row: int = posmod(int(round(float(row["yaw"]))), 360)
		var yaw_turned: int = posmod(yaw_row + 90, 360)
		var candidates: Array = []

		if piece_kind == "wall" and other == "wall":
			for s in [-1.0, 1.0]:
				candidates.append([row["pos"] + along * (2.0 * s), yaw_row])

				for t in [-1.0, 1.0]:
					candidates.append([row["pos"] + along * s + across * t, yaw_turned])
		elif piece_kind == "wall" and other == PILLAR_KIND:   # an end at a pillar, any of the four ways (R-BUILD-SNAP-ALL, Dave 30 Dec 2026)
			for k in 4:
				var turn_k: int = posmod(yaw_row + 90 * k, 360)   # square to the pillar
				var way: Vector3 = Vector3(cos(deg_to_rad(float(turn_k))), 0.0, -sin(deg_to_rad(float(turn_k))))   # a wall's run is its own x: (cos, 0, -sin) of its yaw
				candidates.append([row["pos"] + way * (WALL_CELL_M * 0.5), turn_k])
		elif piece_kind == FENCE_KIND and other == PILLAR_KIND:   # a fence's end at a post, any eighth of a turn (R-BUILD-SNAP-ALL)
			for k in 8:
				var turn_f: int = posmod(yaw_row + FENCE_TURN_DEG * k, 360)
				var way_f: Vector3 = Vector3(cos(deg_to_rad(float(turn_f))), 0.0, -sin(deg_to_rad(float(turn_f))))
				var mid_f: Vector3 = row["pos"] + way_f * 1.0   # fence sections are all 2 m (FENCE_KIND rows)

				if not _fence_at(cfg, mid_f, rows):
					candidates.append([mid_f, turn_f])
		elif piece_kind == FENCE_KIND and other == "wall":   # a fence on from a wall's end (any width), straight on or round the corner
			var wall_half: float = float(base.get("footprint_x", WALL_CELL_M)) * 0.5

			for s in [-1.0, 1.0]:
				for c in [[row["pos"] + along * ((wall_half + 1.0) * s), yaw_row], [row["pos"] + along * (wall_half * s) + across, yaw_turned], [row["pos"] + along * (wall_half * s) - across, yaw_turned]]:
					if not _fence_at(cfg, c[0], rows):
						candidates.append(c)
		elif piece_kind == "wall" and other == "floor":
			for s in [-1.0, 1.0]:
				candidates.append([row["pos"] + along * s, yaw_turned])
				candidates.append([row["pos"] + across * s, yaw_row])
		elif piece_kind == other and piece_kind == "floor":
			for s in [-2.0, 2.0]:
				candidates.append([row["pos"] + along * s, yaw_row])
				candidates.append([row["pos"] + across * s, yaw_row])
		elif piece_kind == FENCE_KIND and other == FENCE_KIND:
			var half: float = float(base.get("footprint_x", 2.0)) * 0.5   # sections are all one length (2 m)
			var ends: Array = fence_ends(row["pos"], float(row["yaw"]), half * 2.0)

			for s in [-1.0, 1.0]:
				var post: Vector3 = ends[0] if s < 0.0 else ends[1]

				for t in FENCE_TURNS:
					var yaw_new: int = posmod(yaw_row + int(t), 360)
					var turn_new: float = deg_to_rad(float(yaw_new))
					var middle: Vector3 = post + Vector3(cos(turn_new), 0.0, -sin(turn_new)) * (half * s)

					if not _fence_at(cfg, middle, rows):
						candidates.append([middle, yaw_new])

		for c in candidates:
			var d: float = Vector2(spot.x - c[0].x, spot.z - c[0].z).length()

			if d < best_d:
				best_d = d
				best = c

	return best


# A flat timber beam (Dave 19 Dec 2026: "beams horizontal and vertical you can use to decorate buildings or build them with ... 2m, 4m, 8m and 12m"):
# one end lies on a rest point, the beam runs along its own x at the player's quarter turn `turned`, to the side of the point the cursor is on.
# Rest points: a pillar point of a foundation, ceiling or pillar (pillar_anchors at anchor_top; an upright beam is a pillar), either end of a wall's
# top, and either end of another flat beam's top. Points within BEAM_REST_UP_M of the cursor's height only. A candidate counts when the cursor is
# within ANCHOR_REACH_M of its rest point or its middle; the nearest wins, then the middle nearest the cursor (so a re-snap at a beam's own middle
# keeps it). A flat beam already lying there (same middle, same line) takes the spot. [middle, turn, true], or [] when none is near.
const BEAM_REST_UP_M := 2.0
const BEAM_TOP_M := 0.25   # a flat beam's thickness (structures.json height_m of the flat beams)


static func beam_spot(cfg: Dictionary, def: Dictionary, spot: Vector3, turned: int, rows: Array) -> Array:
	var half: float = float(def.get("footprint_x", 2.0)) * 0.5
	var turn: float = deg_to_rad(float(turned))
	var along: Vector2 = Vector2(cos(turn), -sin(turn))
	var best: Array = []   # [middle, ground distance, middle distance]
	var cursor: Vector2 = Vector2(spot.x, spot.z)

	for p in beam_rests(cfg, rows):
		var rest: Vector3 = p
		var flat: Vector2 = Vector2(rest.x, rest.z)

		if absf(rest.y - spot.y) > BEAM_REST_UP_M or flat.distance_to(cursor) > half + ANCHOR_REACH_M:
			continue

		for s in [-1.0, 1.0]:
			var mid: Vector2 = flat + along * (half * s)
			var d: float = minf(flat.distance_to(cursor), mid.distance_to(cursor))
			var dm: float = mid.distance_to(cursor)

			if d >= ANCHOR_REACH_M or _beam_at(cfg, Vector3(mid.x, rest.y, mid.y), turned, rows):
				continue

			if best.is_empty() or d < float(best[1]) - ANCHOR_TIE_M or (d <= float(best[1]) + ANCHOR_TIE_M and dm < float(best[2])):
				best = [Vector3(mid.x, rest.y, mid.y), d, dm]

	return [] if best.is_empty() else [best[0], turned, true]


# Every point a flat beam's end may lie on (beam_spot), from rows ({pos, state, yaw}).
static func beam_rests(cfg: Dictionary, rows: Array) -> Array:
	var out: Array = []

	for row in rows:
		var base: Dictionary = structure_of_state(cfg, int(row["state"]))
		var kind: String = str(base.get("piece_kind", ""))
		var points: Array = []
		var top: float = float(row["pos"].y)

		if kind == "wall" or kind == BEAM_KIND:
			var hx: float = float(base.get("footprint_x", 2.0)) * 0.5
			points = [[-hx, 0.0], [hx, 0.0]]
			top += BEAM_TOP_M if kind == BEAM_KIND else float(base.get("height_m", WALL_HEIGHT_M))
		else:
			points = pillar_anchors(base)
			top += anchor_top(base)

		for point in points:
			var at: Vector2 = world_of(row, Vector2(float(point[0]), float(point[1])))
			out.append(Vector3(at.x, top, at.y))

	return out


# Whether a flat beam already lies with its middle at `mid` along the same line (`turned`, or the half turn).
static func _beam_at(cfg: Dictionary, mid: Vector3, turned: int, rows: Array) -> bool:
	for row in rows:
		if str(structure_of_state(cfg, int(row["state"])).get("piece_kind", "")) == BEAM_KIND and (row["pos"] as Vector3).distance_to(mid) < ANCHOR_TAKEN_M and posmod(int(round(float(row.get("yaw", 0.0)))) - turned, 180) == 0:
			return true

	return false


# The two end posts of a fence section standing at `middle`, turned `yaw_deg`, `length` long: [the -x end, the +x end] across the ground.
# Neighbours share a post, so a look that draws a post at each end draws one post where they meet.
static func fence_ends(middle: Vector3, yaw_deg: float, length: float) -> Array:
	var turn: float = deg_to_rad(yaw_deg)
	var along: Vector3 = Vector3(cos(turn), 0.0, -sin(turn)) * (length * 0.5)
	return [middle - along, middle + along]


static func _fence_at(cfg: Dictionary, middle: Vector3, rows: Array) -> bool:
	for row in rows:
		if Vector2(row["pos"].x - middle.x, row["pos"].z - middle.z).length() < FENCE_TAKEN_M and str(structure_of_state(cfg, int(row["state"])).get("piece_kind", "")) == FENCE_KIND:
			return true

	return false


# The structure definition drawn as world-item state `state` (its row with "kind" added), {} when none.
# A campfire pot snaps to the nearest small fire in `rows` ({"pos","state"}) within POT_ATTACH_M; with none it stays where it is
# (and blocked() says "nofire").
static func pot_spot(spot: Vector3, rows: Array) -> Vector3:
	var best: Vector3 = spot
	var best_d: float = POT_ATTACH_M

	for row in rows:
		if POT_FIRE_STATES.has(int(row["state"])) and (row["pos"] as Vector3).distance_to(spot) <= best_d:
			best = row["pos"]
			best_d = (row["pos"] as Vector3).distance_to(spot)

	return best


# A piece that sits on a table top (structures.json attach_to "table", attach_kinds {table kind: top height in m}; the Serving Platter,
# master s3.15): the spot moves onto the nearest such table whose top (its footprint, TABLE_MARGIN_M wider) lies under it, kept inside the
# top's edge. rows: [{pos, state, yaw degrees}]. NAN y when no table is there. The server (server_items _place_structure) and the ghost share it.
const TABLE_MARGIN_M := 0.3


static func table_spot(cfg: Dictionary, def: Dictionary, spot: Vector3, rows: Array) -> Vector3:
	var kinds: Dictionary = def.get("attach_kinds", {})
	var best: Vector3 = Vector3(spot.x, NAN, spot.z)
	var best_d: float = INF

	for row in rows:
		var table_def: Dictionary = structure_of_state(cfg, int(row["state"]))
		var kind: String = str(table_def.get("kind", ""))

		if not kinds.has(kind):
			continue

		var at: Vector3 = row["pos"]
		var yaw: float = deg_to_rad(float(row.get("yaw", 0.0)))
		var local: Vector2 = Vector2(spot.x - at.x, spot.z - at.z).rotated(yaw)
		var half: Vector2 = Vector2(float(table_def.get("footprint_x", 1.0)), float(table_def.get("footprint_z", 1.0))) * 0.5

		if not over_table(table_def, at, float(row.get("yaw", 0.0)), spot) or local.length() >= best_d:
			continue

		var inner: Vector2 = Vector2(maxf(half.x - float(def.get("footprint_x", 0.5)) * 0.5, 0.0), maxf(half.y - float(def.get("footprint_z", 0.35)) * 0.5, 0.0))
		var on_top: Vector2 = Vector2(clampf(local.x, -inner.x, inner.x), clampf(local.y, -inner.y, inner.y)).rotated(-yaw)
		best = Vector3(at.x + on_top.x, at.y + float(kinds[kind]), at.z + on_top.y)
		best_d = local.length()

	return best


# Whether `spot` lies over a table's top: inside its turned footprint, `margin` wider (table_spot aims with TABLE_MARGIN_M; a table with a
# platter on it stays up, checked with no margin).
static func over_table(table_def: Dictionary, at: Vector3, yaw_deg: float, spot: Vector3, margin: float = TABLE_MARGIN_M) -> bool:
	var local: Vector2 = Vector2(spot.x - at.x, spot.z - at.z).rotated(deg_to_rad(yaw_deg))
	return absf(local.x) <= float(table_def.get("footprint_x", 1.0)) * 0.5 + margin and absf(local.y) <= float(table_def.get("footprint_z", 1.0)) * 0.5 + margin


# A door (structures.json attach_to "doorway", BUGLIST-002) hangs in a doorway frame: a row whose structure has an "opening" ("single", "double",
# "single_arched", "double_arched") and is not itself a door. Door and frame must have the same opening; tier and material never matter. The nearest frame
# the cursor is at (within ANCHOR_REACH_M of its footprint across the ground and of its DOORWAY_HEIGHT_M span upwards) takes it, at its spot and turn.
# A Metal window (attach_to "window", Dave 18 Dec 2026) goes the same way into a window wall: a row with "glazing" of its own size, over the wall's height.
# Returns {"spot" (NAN y when no frame is near), "yaw" degrees, "opening" of that frame (its glazing for a window), "why": "" or "nodoorway" ("nowindow"),
# "mismatch" (that frame is another shape) or "taken" (a door, shut or open, or a window is in it already)}. rows: [{pos, state, yaw degrees}]. The ghost and the server (_place) share it.
static func doorway_fit(cfg: Dictionary, def: Dictionary, spot: Vector3, rows: Array) -> Dictionary:
	var attach: String = str(def.get("attach_to", DOOR_ATTACH))
	var key: String = "glazing" if attach in [WINDOW_ATTACH, SHUTTERS_ATTACH] else "opening"
	var out: Dictionary = {"spot": Vector3(spot.x, NAN, spot.z), "yaw": 0, "opening": "", "why": "nowindow" if key == "glazing" else "nodoorway"}
	var best_d: float = ANCHOR_REACH_M
	var best_up: float = INF   # a tie (a spot on the face at a window's foot, the same distance from the window below) goes to the frame nearest in height
	var face: float = 0.0   # shutters: the wall's half thickness, + or - by the side the spot is on

	for row in rows:
		var at: Vector3 = row["pos"]

		if absf(at.x - spot.x) > DOORWAY_ROW_REACH_M or absf(at.z - spot.z) > DOORWAY_ROW_REACH_M:
			continue

		var frame: Dictionary = structure_of_state(cfg, int(row["state"]))

		if str(frame.get(key, "")) == "" or in_frame(frame):
			continue

		var local: Vector2 = Vector2(spot.x - at.x, spot.z - at.z).rotated(deg_to_rad(float(row.get("yaw", 0.0))))
		var along: float = maxf(absf(local.x) - float(frame.get("footprint_x", 2.0)) * 0.5, 0.0)
		var span: float = float(frame.get("height_m", WALL_HEIGHT_M)) if key == "glazing" else DOORWAY_HEIGHT_M   # a window's opening is up the wall
		var up: float = maxf(maxf(at.y - spot.y, spot.y - at.y - span), 0.0)
		var d: float = Vector3(along, local.y, up).length()

		var tie_up: float = absf(at.y - spot.y)

		if d > best_d + 0.001 or (d > best_d - 0.001 and tie_up >= best_up):
			continue

		best_d = d
		best_up = tie_up
		out["spot"] = at
		out["yaw"] = posmod(int(round(float(row.get("yaw", 0.0)))), 360)
		out["opening"] = str(frame[key])
		face = float(frame.get("footprint_z", 0.25)) * 0.5 * (1.0 if local.y >= 0.0 else -1.0)

	if attach == SHUTTERS_ATTACH:   # shutters hang on the wall's face on the side aimed at, turned to face out from it (their look's origin is on that face)
		if face != 0.0:
			var w: Vector2 = Vector2(0.0, face).rotated(-deg_to_rad(float(out["yaw"])))
			out["spot"] = (out["spot"] as Vector3) + Vector3(w.x, 0.0, w.y)
			out["yaw"] = posmod(int(out["yaw"]) + (0 if face > 0.0 else 180), 360)

	if str(out["opening"]) != "":
		out["why"] = "mismatch" if str(out["opening"]) != str(def.get(key, "")) else ("taken" if door_at(cfg, out["spot"], rows, attach) else "")

	if attach == SHUTTERS_ATTACH:
		out["why"] = {"nowindow": "noshutters", "mismatch": "shutmismatch", "taken": "shuttaken"}.get(str(out["why"]), str(out["why"]))

	return out


# Whether a door (any kind, shut or open, built or a blueprint) already hangs at a frame's spot; the server also refuses to take down a frame that holds one.
# attach: WINDOW_ATTACH asks the same of a Metal window in a window frame.
static func door_at(cfg: Dictionary, at: Vector3, rows: Array, attach: String = DOOR_ATTACH) -> bool:
	for row in rows:
		if (row["pos"] as Vector3).distance_to(at) < (SHUTTERS_TAKEN_M if attach == SHUTTERS_ATTACH else DOOR_TAKEN_M) and str(structure_of_state(cfg, int(row["state"])).get("attach_to", "")) == attach:
			return true

	return false


# A piece that goes into a frame's opening: a door (into a doorway) or a Metal window (into a window wall).
static func in_frame(def: Dictionary) -> bool:
	return str(def.get("attach_to", "")) in [DOOR_ATTACH, WINDOW_ATTACH, SHUTTERS_ATTACH]


# Whether a frame (a doorway or a window wall, built or a blueprint) holds a door or a Metal window: it may not come down or wear away before that is out.
# Returns "door", "window" or "".
static func frame_holds(cfg: Dictionary, def: Dictionary, at: Vector3, rows: Array) -> String:
	if in_frame(def):
		return ""

	if str(def.get("opening", "")) != "" and door_at(cfg, at, rows):
		return "door"

	if str(def.get("glazing", "")) != "" and door_at(cfg, at, rows, WINDOW_ATTACH):
		return "window"

	return "shutters" if str(def.get("glazing", "")) != "" and door_at(cfg, at, rows, SHUTTERS_ATTACH) else ""


# The structure states a table-top piece of `kit_id` may sit on (its attach_kinds), for the ghost's rows.
static func attach_states(cfg: Dictionary, kit_id: String) -> Dictionary:
	var out: Dictionary = {}

	for kind in structure_of_kit(cfg, kit_id).get("attach_kinds", {}):
		out[int(cfg.get("structures", {}).get(kind, {}).get("state", -1))] = true

	return out


# The structures row drawn as `state`, with "kind" added; {} for none. The first kind with a state wins. The rows by state are made once and kept in
# cfg["_kind_of_state"] as [how many rows they were made from, rows]: the ghost asks this for every fire and structure near it ten times a second. A copy
# of the file with rows added (the tests' made-up pieces) counts again. The row is shared: read it, never change it.
static func structure_of_state(cfg: Dictionary, state: int) -> Dictionary:
	var structures: Dictionary = cfg.get("structures", {})
	var cached: Array = cfg.get("_kind_of_state", [])

	if cached.is_empty() or int(cached[0]) != structures.size():
		var by_state: Dictionary = {}

		for kind in structures:
			var at: int = int(structures[kind].get("state", -1))

			if not by_state.has(at):
				var row: Dictionary = structures[kind].duplicate()
				row["kind"] = kind
				by_state[at] = row

		cached = [structures.size(), by_state]
		cfg["_kind_of_state"] = cached

	return (cached[1] as Dictionary).get(state, {})


# Where a snug piece (a chest, cupboard or rack) aimed at a wall's face stands: pushed out from the face by half its depth, so it sits flush against the
# wall instead of red half inside it (Dave 5 Dec 2026, R-BUILD-FURNITURE-FLUSH). `normal` is the face's; anything else, or a floor or roof aim, keeps `at`.
const FLUSH_GAP_M := 0.02   # a hair off the face, so the boxes only touch
static func off_wall(cfg: Dictionary, kit_id: String, at: Vector3, normal: Vector3) -> Vector3:
	var def: Dictionary = structure_of_kit(cfg, kit_id)

	if not bool(def.get("snug", false)) or absf(normal.y) >= 0.5:
		return at

	var out: Vector3 = Vector3(normal.x, 0.0, normal.z).normalized()
	return at + out * (float(def.get("footprint_z", 0.5)) * 0.5 + FLUSH_GAP_M)


# The ghost's footprint in metres: zero for a campfire (drawn as a ring).
static func footprint(cfg: Dictionary, kit_id: String) -> Vector2:
	var def: Dictionary = structure_of_kit(cfg, kit_id)
	return Vector2(float(def.get("footprint_x", 0.0)), float(def.get("footprint_z", 0.0))) if not def.is_empty() else Vector2.ZERO


static func fire_gap_m(cfg: Dictionary) -> float:
	return float(cfg.get("campfire", {}).get("gap_m", 2.0))


# "" when the spot is free, else why not: "close" (too near a fire or a structure), "overlap" (through a wall or another piece), "bed" (on another bed's or
# plot's square metre), "camp" (by Edda and Hob's camp), "tribe_camp" (by a goblin tribe's camp fire), or a door's, pot's or point piece's own reason.
# A rough bed may lie inside a lean-to (any shelter structure): its middle within the shelter's half_x by half_z box, turned by the shelter's yaw (server_items.gd _inside_shelter
# uses the same box). The row's yaw is in degrees when the client's world rows carry one.
static func bed_in_shelter(cfg: Dictionary, def: Dictionary, row: Dictionary, spot: Vector3) -> bool:
	if str(def.get("use", "")) != "set_spawn":   # a bed: the rough, straw, feather and canopy beds carry use set_spawn
		return false

	var shelter: Dictionary = structure_of_state(cfg, int(row["state"]))

	if shelter.is_empty() or not bool(shelter.get("shelter", false)):
		return false

	var local: Vector2 = Vector2(spot.x - row["pos"].x, spot.z - row["pos"].z).rotated(deg_to_rad(float(row.get("yaw", 0.0))))
	return absf(local.x) <= float(shelter.get("half_x", 0.0)) and absf(local.y) <= float(shelter.get("half_z", 0.0)) and absf(spot.y - float(row["pos"].y)) < 1.5


# The top of the highest foundation whose footprint (turned by its yaw) holds `spot` across the ground, or NAN. A fire is laid on it (Dave 10 Nov 2026:
# "I should be able to place a fire ontop of a foundation"). `rows` are {pos, state, yaw degrees}.
static func foundation_top(cfg: Dictionary, spot: Vector3, rows: Array) -> float:
	var top: float = NAN

	for row in rows:
		var base: Dictionary = structure_of_state(cfg, int(row["state"]))

		if base.is_empty() or not bool(base.get("foundation", false)) or not holds(base, row, spot):
			continue

		var y: float = float(row["pos"].y) + float(base.get("top_m", 0.3))

		if is_nan(top) or y > top:
			top = y

	return top


# Whether `spot` lies over the footprint of `base` (a structures row) standing as `row` ({pos, yaw degrees}), across the ground.
static func holds(base: Dictionary, row: Dictionary, spot: Vector3) -> bool:
	return covers(base, local_of(row, spot))


# True when a standing tree's trunk comes up through the piece placed at `spot` (yaw in radians): `trunks` are [root position, trunk radius m,
# height m] (server_items trunks_near). A trunk counts while the piece is below its top half (a floor high over a short tree is clear of it).
# Physical world audit round 4 (coordinator 23 Nov 2026: "yes to refusing placement over a standing tree"): nothing stopped a foundation, wall or
# station being placed over a tree, and its trunk stood through the floor. Saplings have no trunk and are not listed.
static func over_trunk(cfg: Dictionary, kit_id: String, spot: Vector3, yaw: float, trunks: Array) -> bool:
	var def: Dictionary = structure_of_kit(cfg, kit_id)
	var half: Vector2 = Vector2(float(def.get("footprint_x", 1.0)), float(def.get("footprint_z", 1.0))) * 0.5

	for trunk in trunks:
		var root: Vector3 = trunk[0]
		var r: float = float(trunk[1])

		if spot.y > root.y + maxf(TRUNK_CLEAR_M, 0.5 * float(trunk[2])):
			continue

		var local: Vector2 = Vector2(root.x - spot.x, root.z - spot.z).rotated(yaw)
		var nearest: Vector2 = Vector2(clampf(local.x, -half.x, half.x), clampf(local.y, -half.y, half.y))

		if local.distance_to(nearest) < r - TRUNK_TOUCH_M:
			return true

	return false


# How far round a piece's middle to look for trunks (over_trunk): its half diagonal and the widest trunk the server's trunk search margin covers
# (tree_trunks.gd SEARCH_TRUNK_M; wider trunks terrain_server finds by their own radius).
static func footprint_reach(cfg: Dictionary, kit_id: String) -> float:
	var def: Dictionary = structure_of_kit(cfg, kit_id)
	return 0.5 * Vector2(float(def.get("footprint_x", 1.0)), float(def.get("footprint_z", 1.0))).length() + 2.0


const TRUNK_CLEAR_M := 3.0     # over_trunk: a piece this far over a tree's root (or half its height, if more) is above its trunk
const TRUNK_TOUCH_M := 0.05    # and a footprint may graze the bark this much (the trunk's measured radius is a quartile, not the widest bark)


# --- What a blueprint's footprint takes in (R-BUILD-BLUEPRINT-BLOCKERS, QA #243, coordinator 1 Jan 2027) ---
# Only these refuse a piece: a rock (a boulder, or a piece of the broken rock round a mountain rock), a tree an axe can fell (over_trunk, and a
# planted one past a sapling), a stump, another building or a garden bed. Everything else under a piece that stands on the ground breaks (what
# it gives waits for the first material, server_items _clear_under). The server and the ghost share these tests.
# A "thing" is [x, z, radius, bottom y, top y, why it refuses].
const BLOCK_TOUCH_M := 0.1     # a footprint may graze a rock's edge this much
const BLOCK_UNDER_M := 1.0     # a piece on the ground takes in what has its top less than this far under its base (a slope)
const BLOCK_OVER_M := 3.0      # ... and what starts less than this far over it (ground the levelling cuts); higher is the hill over a cave
const STUMP_PLANT := "old_stump"   # data/tables/flora.json: a stump of the wild, a stump as a felled tree's is
const STUMP_PLANT_R := 0.4
const BED_ITEMS := ["tilled_bed", "tilled_block", "fallow_soil", "fallow_block", "irrigation_trench"]   # walked-over garden ground (and every "plot" row)
const BED_EDGE_M := 0.2        # a fence or wall may stand on a bed's edge


# The room a kit takes in at `spot`: [middle, half size, turn in radians, low y, high y]. `on_ground`: it stands on the ground (a foundation
# always does, unless it is stacked); else on a foundation or floor, and what lies under that floor is not its concern.
static func clear_box(cfg: Dictionary, kit_id: String, spot: Vector3, yaw_deg: float, on_ground: bool) -> Array:
	return clear_box_of(structure_of_kit(cfg, kit_id), spot, yaw_deg, on_ground)


static func clear_box_of(def: Dictionary, spot: Vector3, yaw_deg: float, on_ground: bool) -> Array:
	var box: Array = _box(def, spot, yaw_deg)
	box[3] = spot.y - BLOCK_UNDER_M if on_ground else spot.y + OVERLAP_SLACK_M
	box[4] = maxf(float(box[4]), spot.y + BLOCK_OVER_M) if on_ground else float(box[4])
	return box


static func box_takes(box: Array, thing: Array) -> bool:
	if float(thing[4]) <= float(box[3]) or float(thing[3]) >= float(box[4]):
		return false

	var half: Vector2 = box[1]
	var apart: Vector2 = Vector2(float(thing[0]), float(thing[1])) - (box[0] as Vector2)
	var reach: float = maxf(float(thing[2]) - BLOCK_TOUCH_M, 0.0)

	if apart.length_squared() > pow(half.x + half.y + reach, 2.0):
		return false   # the quick no: a plan tests many things a piece

	var local: Vector2 = apart.rotated(float(box[2]))
	return local.distance_to(local.clamp(-half, half)) <= reach


# The spots `gap` past each of a footprint's four edges, level with `at` (which lies in it), the nearest first.
static func beside_box(box: Array, at: Vector3, gap: float) -> Array:
	var half: Vector2 = box[1]
	var local: Vector2 = (Vector2(at.x, at.z) - (box[0] as Vector2)).rotated(float(box[2]))
	var exits: Array = [Vector2(half.x + gap, local.y), Vector2(-half.x - gap, local.y), Vector2(local.x, half.y + gap), Vector2(local.x, -half.y - gap)]
	exits.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.distance_squared_to(local) < b.distance_squared_to(local))
	return exits.map(func(exit: Vector2) -> Vector3:
		var flat: Vector2 = (box[0] as Vector2) + exit.rotated(-float(box[2]))
		return Vector3(flat.x, at.y, flat.y))


# Why the first thing in the box refuses the piece, "" when none does.
static func blocker(box: Array, things: Array) -> String:
	for thing in things:
		if box_takes(box, thing):
			return str(thing[5])

	return ""


static func boulder_thing(x: float, z: float, r: float, top: float) -> Array:
	return [x, z, r, top - 2.0 * r, top, "boulder"]


# The pieces of broken rock round a mountain rock (RockSkirt), each a rock to break. `info`: the rock's row ("radius", "skirt", "sv", "chunks",
# "drops"); `pos`: its spot. Its small stones are look only and stop nothing.
static func chunk_things(pos: Vector3, info: Dictionary) -> Array:
	var v: int = RockSkirt.variant_of(info)
	var out: Array = []

	for n in RockSkirt.chunk_count(v):
		var worked: Array = RockSkirt.worked(info, n)

		if not worked.is_empty() and int(worked[0]) <= 0:
			continue

		var r: float = RockSkirt.chunk_radius(v, float(info["radius"]), n)

		if not worked.is_empty():
			r = BoulderWear.radius_now(r, int(worked[0]), int(worked[1]))

		var at: Vector3 = RockSkirt.chunk_spot(pos, info, n)
		out.append([at.x, at.z, r, at.y - r, at.y + r, "boulder"])

	return out


static func is_bed(def: Dictionary) -> bool:
	return bool(def.get("plot", false)) or BED_ITEMS.has(str(def.get("item", "")))


# Whether a new piece (its clear_box) would lie over this garden bed or plot: never a player's crops under a building. Garden things
# ("gap_exempt": a scarecrow, a trellis), other beds (plots_clash) and walked-over pieces go on a bed as before.
static func over_bed(box: Array, def: Dictionary, bed_def: Dictionary, bed_pos: Vector3, bed_yaw: float) -> bool:
	if bool(def.get("gap_exempt", false)) or bool(def.get("walkover", false)) or bool(def.get("plot", false)) or not is_bed(bed_def):
		return false

	var bed: Array = _box(bed_def, bed_pos, bed_yaw)
	bed[1] = (bed[1] as Vector2) - Vector2(BED_EDGE_M, BED_EDGE_M)
	return _boxes_meet(box, bed)


# The top of the building floor a station, furniture or a fire is aimed at, or NAN: a foundation, or with `floors` a ceiling too (piece_kind "floor", the
# floor of the storey above: Dave 17 Nov 2026 "on foundations and on top of ceilings like on the second floor"), whose footprint holds `spot` across the
# ground and whose top lies within SUPPORT_REACH_M of the aim's height; the nearest such top wins, so a ground-floor aim is not lifted to the floor above.
# Roofs, walls and the rest are never a floor (PROVISIONAL PL-1). Only the middle need be over it (PROVISIONAL PL-2).
static func support_top(cfg: Dictionary, spot: Vector3, rows: Array, floors: bool) -> float:
	var top: float = NAN

	for row in rows:
		var base: Dictionary = structure_of_state(cfg, int(row["state"]))

		if not (bool(base.get("foundation", false)) or base.has("raft") or (floors and str(base.get("piece_kind", "")) == "floor")) or not holds(base, row, spot):
			continue   # a raft's deck holds a campfire too (LOG_RAFT.md 5.7)

		var y: float = float(row["pos"].y) + anchor_top(base)

		if absf(y - spot.y) <= SUPPORT_REACH_M and (is_nan(top) or absf(y - spot.y) < absf(top - spot.y)):
			top = y

	return top


# Stairs on a foundation or a ceiling (structures.json "floor_grid", QA #129: stairs did not snap): turned square with the floor under them (the
# player's turn to the nearest quarter of the floor's), their middle on the floor's FLOOR_GRID_M grid and kept inside its edge, so a flight lines
# up with the walls and sits flush against a side. A flight longer than the floor (the 4 m stair on a 2 m ceiling cell) puts its middle on the edge of
# the cell nearer the cursor along its length, never sideways. [spot, yaw, true], or [] when no floor at height `top` holds the spot.
const FLOOR_GRID_M := 0.5
const FREE_NEVER := [WALL_TOP_KIND, ROOF_PANEL_KIND, ROOF_HIP_KIND, ROOF_GABLE_KIND, ROOF_TRI_KIND]   # piece_kinds that always snap in free placement (snap)
const FREE_PLACE_FLAG := 65536   # added to an ACT_PLACE / ACT_PLACE_BLUEPRINT b (lift steps) when the client places with snap off (R-BUILD-SNAP-TOGGLE)
const PLAN_FIRST_FLAG := 262144  # added with PLAN_PLACE_FLAG on the first piece of a plan the client sets down: the server starts a new plan batch (server_items._plan_batch_of; "Remove blueprints" takes one plan only, Dave 31 Dec 2026)
const PLAN_PLACE_FLAG := 131072  # added to an ACT_PLACE_BLUEPRINT b for a piece of a saved building plan: the piece may be PLAN_PIECE_REACH_M from the player (R-BUILD-SAVED-PLANS)
const PLAN_REACH_M := 40.0       # a saved plan's far pieces: a whole building is set down from where the player stands (Dave 17 Dec 2026)
const BLUEPRINT_REACH_M := 40.0  # a blueprint site (hammer or knife: nothing taken) is set down this far from the player; the hammer filling it keeps its hand reach
                                 # (Dave 31 Dec 2026: "it shouldn't check range when placing a blueprint. it should check range for putting materials into a blueprint").
                                 # The cap only keeps the spot inside the drawn, loaded world: the ghost's aim ray is this long.
const PLAN_PIECE_REACH_M := 80.0 # a saved plan's piece (and its pipe runs): its anchor up to BLUEPRINT_REACH_M away and 40 m more of building


# How far from the player's feet a placement may be (server_items._place): a saved plan's piece PLAN_PIECE_REACH_M, a blueprint site
# BLUEPRINT_REACH_M (Dave 31 Dec 2026: no hand reach when placing a blueprint; filling it keeps the hammer's reach), an item from the pack
# `hand_m`, its own hand reach (Interact.place_reach_m).
static func place_reach_of(is_blueprint: bool, from_plan: bool, hand_m: float) -> float:
	if from_plan and is_blueprint:
		return PLAN_PIECE_REACH_M

	return maxf(BLUEPRINT_REACH_M, hand_m) if is_blueprint else hand_m

static func floor_grid_spot(cfg: Dictionary, def: Dictionary, spot: Vector3, yaw_deg: int, rows: Array, top: float) -> Array:
	for row in rows:
		var base: Dictionary = structure_of_state(cfg, int(row["state"]))

		if not (bool(base.get("foundation", false)) or str(base.get("piece_kind", "")) == "floor") or not holds(base, row, spot) or absf(float(row["pos"].y) + anchor_top(base) - top) > 0.01:
			continue

		var base_yaw: float = float(row.get("yaw", 0.0))
		var quarter: int = posmod(int(round((float(yaw_deg) - base_yaw) / 90.0)), 4)
		var half: Vector2 = Vector2(float(def.get("footprint_x", 1.0)), float(def.get("footprint_z", 1.0))) * 0.5

		if quarter % 2 == 1:
			half = Vector2(half.y, half.x)

		var room: Vector2 = Vector2(maxf(float(base.get("footprint_x", 4.0)) * 0.5 - half.x, 0.0), maxf(float(base.get("footprint_z", 4.0)) * 0.5 - half.y, 0.0))
		var local: Vector2 = local_of(row, spot)
		var cursor: Vector2 = local
		local = Vector2(clampf(round(local.x / FLOOR_GRID_M) * FLOOR_GRID_M, -room.x, room.x), clampf(round(local.y / FLOOR_GRID_M) * FLOOR_GRID_M, -room.y, room.y))
		var run_x: bool = quarter % 2 == 1   # the flight's length runs along the floor's own x
		var run_half: float = half.x if run_x else half.y
		var cell_half: float = float(base.get("footprint_x" if run_x else "footprint_z", 4.0)) * 0.5

		if run_half > cell_half + 0.001:   # longer than the cell (a 4 m stair on a 2 m ceiling cell, newWallPlan.md 10 item 5): its middle on the cell edge nearer the cursor, so it covers two whole cells
			var edge: float = cell_half if (cursor.x if run_x else cursor.y) >= 0.0 else -cell_half

			if run_x:
				local.x = edge
			else:
				local.y = edge

		var flat: Vector2 = world_of(row, local)
		return [Vector3(flat.x, top, flat.y), posmod(int(round(base_yaw)) + quarter * 90, 360), true]

	return []


# Stairs whose top end meets a landing one storey up (Dave 16 Dec 2026, R-BUILD-STAIR-TOP: "the top of the stair need to snap to the floor or wall or
# item above"; 18 Dec 2026: "I expect stairs to snap the top of the stairs to the edge of the ceiling that is closest to the top of the stairs"). A landing
# is the edge of a foundation or a ceiling, or the face of a wall, whose top is the flight's rise (height_m) above its foot. An edge with a floor at its
# height on the stair's side (two ceiling cells side by side) is no landing: the flight would come up through that floor. The flight turns square with
# the landing and slides along its edge on the FLOOR_GRID_M grid, kept inside it. Of landings this near each other at one turn (a ceiling edge over its
# wall), the outermost wins, so the flight stays clear of the wall.
# Two ways to aim: `foot` is the foot's spot (a floor's top when `on_floor`, else the ground); the flight runs the player's turn (to the
# nearest quarter of the landing) and the landing nearest its top end within STAIR_TOP_REACH_M wins. Or `hang` (snap: aimed from below at a
# ceiling's underside): `foot` is that ceiling's top under the aim, within STAIR_HANG_REACH_M of an edge; the flight hangs from that edge, any turn,
# its foot one rise down.
# [spot, yaw, on a floor], or [] when no landing is near: a flight on the ground is not on a base, so the server seats it and checks the ground.
const STAIR_TOP_REACH_M := 3.0   # the flight's top end this near a landing's edge
const STAIR_HANG_REACH_M := 1.2  # an aim on a ceiling this near its edge hangs a flight from that edge
const STAIR_TOP_RISE_M := 0.6    # a landing's top this near the flight's top, above or below
const STAIR_OUTER_M := 0.4       # landings at one turn this near each other: the outermost wins

static func stair_top_spot(cfg: Dictionary, def: Dictionary, foot: Vector3, yaw_deg: int, rows: Array, on_floor: bool, hang: bool = false) -> Array:
	var run: float = float(def.get("footprint_z", 4.0))
	var width: float = float(def.get("footprint_x", 1.0))
	var rise: float = float(def.get("height_m", 4.0))
	var found: Array = []   # [middle, yaw, distance, edge point across the ground, climb direction across the ground, landing top]

	for row in rows:
		var base: Dictionary = structure_of_state(cfg, int(row["state"]))
		var is_floor: bool = bool(base.get("foundation", false)) or str(base.get("piece_kind", "")) == "floor"

		if not is_floor and str(base.get("piece_kind", "")) != "wall":
			continue

		var land_y: float = float(row["pos"].y) + (anchor_top(base) if is_floor else float(base.get("height_m", WALL_HEIGHT_M)))
		var gap: float = land_y - (foot.y if hang else foot.y + rise)

		if absf(gap) > STAIR_TOP_RISE_M or Vector2(foot.x - row["pos"].x, foot.z - row["pos"].z).length() > run + STAIR_TOP_REACH_M + maxf(float(base.get("footprint_x", 4.0)), float(base.get("footprint_z", 4.0))):
			continue

		var base_yaw: float = float(row.get("yaw", 0.0))
		var player_quarter: int = posmod(int(round((float(yaw_deg) - base_yaw) / 90.0)), 4)

		for quarter in ([0, 1, 2, 3] if hang else [player_quarter]):
			if not is_floor and quarter % 2 == 1:
				continue   # a flight climbs across a wall, never along it

			var up: Vector2 = Vector2(0.0, -1.0).rotated(-float(quarter) * PI * 0.5)   # the climb in the base's own frame (local_of): the flight's top end is its local -z
			var side: Vector2 = Vector2(-up.y, up.x)
			var half: Vector2 = Vector2(float(base.get("footprint_x", 4.0)), float(base.get("footprint_z", 4.0))) * 0.5
			var deep: float = absf(up.x) * half.x + absf(up.y) * half.y        # from the base's middle to the edge the flight meets
			var long: float = absf(side.x) * half.x + absf(side.y) * half.y    # half the edge's length
			var top_end: Vector2 = local_of(row, foot) + (Vector2.ZERO if hang else up * run * 0.5)
			var along: float = clampf(round(top_end.dot(side) / FLOOR_GRID_M) * FLOOR_GRID_M, -maxf(long - width * 0.5, 0.0), maxf(long - width * 0.5, 0.0))
			var meet: Vector2 = -up * deep + side * along
			var d: float = top_end.distance_to(meet)

			if d >= (STAIR_HANG_REACH_M if hang else STAIR_TOP_REACH_M):
				continue

			if is_floor:
				var beyond: Vector2 = world_of(row, -up * deep * 2.0)
				if _floor_at(cfg, Vector3(beyond.x, float(row["pos"].y), beyond.y), rows):
					continue   # an inner edge: the next cell's floor lies where the flight would come up

			var middle: Vector2 = world_of(row, meet - up * run * 0.5)
			var meet_world: Vector2 = world_of(row, meet)
			found.append([middle, posmod(int(round(base_yaw)) + quarter * 90, 360), d, meet_world, meet_world - middle, land_y])

	if found.is_empty():
		return []

	var best: Array = found[0]

	for f in found:
		if float(f[2]) < float(best[2]):
			best = f

	var pick: Array = best

	for f in found:   # the outermost of the landings at the best one's turn and edge
		if int(f[1]) == int(best[1]) and (f[3] as Vector2).distance_to(best[3]) < STAIR_OUTER_M and ((f[3] as Vector2) - (pick[3] as Vector2)).dot(best[4]) < -0.001:
			pick = f

	if not hang and bool(def.get("flush_top", false)):
		return [Vector3((pick[0] as Vector2).x, float(pick[5]) - rise, (pick[0] as Vector2).y), pick[1], true]   # short steps (Dave 19 Dec 2026: "the stairs arent even"): every flight's top flush with the landing, whatever the ground under it

	if not hang:
		return [Vector3((pick[0] as Vector2).x, foot.y, (pick[0] as Vector2).y), pick[1], on_floor]

	var at: Vector3 = Vector3((pick[0] as Vector2).x, float(pick[5]) - rise, (pick[0] as Vector2).y)   # hung: the foot one rise under the landing, on the floor there if one is near
	var under: float = support_top(cfg, at, rows, true)
	return [Vector3(at.x, at.y if is_nan(under) else under, at.z), pick[1], not is_nan(under)]

# Whether a structures row stands on a building floor it is aimed at (snap): any station or furniture that is not a building piece, but not FLOOR_SKIP's.
static func stands_on_floor(def: Dictionary) -> bool:
	if def.is_empty() or bool(def.get("piece", false)):
		return false

	for key in FLOOR_SKIP:
		if key == "attach_to" and str(def.get(key, "")) == "fireplace":
			continue   # a cooking crane stands on the floor beside its fireplace, upstairs too (town hall plan, 19 Dec 2026: refused 4 m over the ground)

		if def.has(key) and not (key == "water" and str((def["water"] as Dictionary).get("role", "")) == "tank" and def.has("slots")):
			return false   # a barrel (a store that is also a water tank, PLUMBING_DESIGN s9) still stands on a floor indoors

	return true


# Why `row` (a fire or structure standing, {pos, state, yaw degrees}) keeps a new `def` (a structures row with "kind"; not the campfire) at `spot` turned
# `yaw_deg` from going there, else "": the server's check (server_items._place_structure) and the ghost's colour, so green always places.
# - a walkover patch or bed, a pot over a fire and a bed inside a lean-to never clash; furniture (gap_exempt) clashes only when its middle stands in a
#   wall, doorway or fence line ("overlap", _stands_in);
# - two building pieces clash here only when both stand along a line (wall, doorway, fence, gate, railing), run the same way and their boxes meet
#   ("overlap"); otherwise their own points and anchors decide;
# - a building piece and a station or furniture clash only where their boxes meet ("overlap"): a station stands on a floor, beside a wall, under a
#   ceiling, but never through a wall, a pillar, a fence or a doorway (Dave 17 Nov 2026). Roofs never meet a station (PROVISIONAL PL-4);
# - storage furniture ("snug": chests, cupboards, shelves, racks, cages) and any other station or store clash only where their boxes meet ("overlap");
# - anything else (two workstations, a fire and anything but a floor it stands on) keeps the gap_m between middles ("close").
static func keeps_off(cfg: Dictionary, def: Dictionary, spot: Vector3, yaw_deg: float, row: Dictionary) -> String:
	var state: int = int(row["state"])
	var fire: bool = FIRE_STATES.has(state)
	var other: Dictionary = {} if fire else structure_of_state(cfg, state)

	if not fire and other.is_empty():
		return ""

	if fire and bool(row.get("hearth", false)):
		return ""   # a Fireplace's own hearth fire (Dave 1 Jan 2027) keeps nothing off: its Fireplace is the piece in the way

	if bool(other.get("walkover", false)) or (fire and str(def.get("attach_to", "")) == "fire") or bed_in_shelter(cfg, def, row, spot):
		return ""

	var other_yaw: float = float(row.get("yaw", 0.0))

	if def.has("bridge") or other.has("bridge"):
		# A bridge (R-BUILD-BRIDGES): nothing is built or lit on its deck, but anything may stand right beside it or under it (its box: the deck's
		# top up). A new bridge's own room check, ramps included, is server_bridges._in_the_way.
		return "overlap" if _boxes_meet(_box(def, spot, yaw_deg), _box(other, row["pos"], other_yaw)) else ""

	if bool(def.get("gap_exempt", false)) or bool(other.get("gap_exempt", false)):
		# Furniture and garden things stand close to anything, but never in a wall, doorway or fence line (23 Nov 2026: a scarecrow or trellis in a doorway).
		if not fire and (_stands_in(def, spot, other, row["pos"], other_yaw) or _stands_in(other, row["pos"], def, spot, yaw_deg)):
			return "overlap"

		return ""

	var piece: bool = bool(def.get("piece", false))

	if not fire and not piece and not bool(other.get("piece", false)) and (bool(def.get("snug", false)) or bool(other.get("snug", false))):
		# A chest, cupboard, shelf, rack or cage (structures.json "snug") goes right up to a wall and beside a workbench or another chest: only boxes
		# that meet keep it off, not the 2.5 m gap (Dave 5 Dec 2026, R-BUILD-FURNITURE-FLUSH). A fire still keeps its gap from it.
		return "overlap" if _boxes_meet(_box(def, spot, yaw_deg), _box(other, row["pos"], other_yaw)) else ""

	if piece and bool(other.get("piece", false)):
		# Pieces meet at their anchors and corners; two wall, doorway, fence, gate or railing pieces along the same line on the same stretch are one
		# too many (23 Nov 2026: a gate put down over a fence section, a doorway over a wall).
		if _in_line(def) and _in_line(other) and _parallel(yaw_deg, other_yaw) and _boxes_meet(_box(def, spot, yaw_deg), _box(other, row["pos"], other_yaw)):
			return "overlap"

		return ""

	if not fire and piece != bool(other.get("piece", false)):
		if _is_roof(def) or _is_roof(other) or str(def.get("piece_kind", "")) == ROOF_TRI_KIND or str(other.get("piece_kind", "")) == ROOF_TRI_KIND:
			return ""   # a lantern or a station under a roof (a triangle roof too) keeps no room from it

		if ((bool(def.get("floor_grid", false)) and str(other.get("piece_kind", "")) == "wall") or (bool(other.get("floor_grid", false)) and str(def.get("piece_kind", "")) == "wall")) and _parallel(yaw_deg + 90.0, other_yaw):
			return ""   # a flight run along a wall, flush against it (Dave 18 Dec 2026, R-BUILD-STAIR-TOP: "walls should not block stairs"); one across a wall still meets it (a flight's run is its local z, a wall's its local x)

		if bool(def.get("floor_grid", false)) and str(other.get("piece_kind", "")) == PILLAR_KIND:
			return "overlap" if _boxes_meet(_box(def, spot, yaw_deg), _point_box(other, row["pos"])) else ""   # any flight (stairs, steps; first for the Stairs 2x2 up to a landing on Pillar 2 m, Dave 31 Dec 2026): a pillar at its corner or side, up to half the pillar into it, is no clash; one whose middle stands in the flight is

		if bool(other.get("floor_grid", false)) and str(def.get("piece_kind", "")) == PILLAR_KIND:
			return "overlap" if _boxes_meet(_box(other, row["pos"], other_yaw), _point_box(def, spot)) else ""

		return "overlap" if _boxes_meet(_box(def, spot, yaw_deg), _box(other, row["pos"], other_yaw)) else ""

	var gap: float = float(cfg.get("gap_m", 2.5))

	if def.has("gap_m") or other.has("gap_m"):
		# A small thing with its own gap (a snare: Dave 23 Nov 2026, "no limit" on snares): the smaller gap decides, and it says so plainly.
		gap = minf(float(def.get("gap_m", gap)), float(other.get("gap_m", gap)))
		return "spaced" if (row["pos"] as Vector3).distance_to(spot) < gap else ""

	return "close" if (row["pos"] as Vector3).distance_to(spot) < gap else ""


# A wall, doorway, window, fence, gate or railing: a piece that stands along a line.
static func _in_line(def: Dictionary) -> bool:
	return str(def.get("piece_kind", "")) in LINE_KINDS


# Two yaws (degrees) that run the same way, either direction.
static func _parallel(a_deg: float, b_deg: float) -> bool:
	return absf(wrapf(a_deg - b_deg, -90.0, 90.0)) < 1.0


# Whether a thing standing on the ground (`free`: not a piece, not hung on or laid into something) has its middle inside line piece `line`'s room:
# in the wall's thickness, the doorway's opening or the fence's run, from its foot to its top. Things set against a wall keep their middle outside.
static func _stands_in(free: Dictionary, free_pos: Vector3, line: Dictionary, line_pos: Vector3, line_yaw: float) -> bool:
	if not _in_line(line):
		return false

	if bool(free.get("piece", false)) or free.has("attach_to") or free.has("hand_laid") or str(free.get("kind", free.get("item", ""))) in LINE_FREE:
		return false

	var box: Array = _box(line, line_pos, line_yaw)

	# The foot can be lower than the piece's own spot on a slope (a wall stands where its ends rise up to max_rise_m): only its top bounds it from above.
	# A station sits at its lowest corner (seated_ground), up to its own rise under the ground at its middle: that counts too.
	var low: float = maxf(float(line.get("max_rise_m", 0.0)), OVERLAP_SLACK_M)

	if _seats_low_def(free):
		low = maxf(low, _station_rise(free))

	if free_pos.y < float(box[3]) - low or free_pos.y > float(box[4]) - OVERLAP_SLACK_M:
		return false

	var apart: Vector2 = Vector2(free_pos.x, free_pos.z) - (box[0] as Vector2)
	var half: Vector2 = box[1]
	return absf(apart.dot(_side(box, 0))) < half.x - OVERLAP_SLACK_M and absf(apart.dot(_side(box, 1))) < half.y + OVERLAP_SLACK_M


static func _is_roof(def: Dictionary) -> bool:
	return str(def.get("piece_kind", "")) in [ROOF_PANEL_KIND, ROOF_HIP_KIND]


# The room a placed thing takes: [middle across the ground, half its footprint, its turn in radians, its foot, its top]. A foundation is its slab (top_m), a
# ceiling its CEILING_TOP_M, any other piece its height_m else a wall's WALL_HEIGHT_M, a station or furniture its height_m else STATION_HEIGHT_M.
static func _box(def: Dictionary, pos: Vector3, yaw_deg: float) -> Array:
	var tall: float = float(def.get("height_m", STATION_HEIGHT_M))

	if bool(def.get("foundation", false)) or str(def.get("piece_kind", "")) == "floor":
		tall = anchor_top(def)
	elif bool(def.get("piece", false)):
		tall = float(def.get("height_m", WALL_HEIGHT_M))

	return [Vector2(pos.x, pos.z), Vector2(float(def.get("footprint_x", 1.0)), float(def.get("footprint_z", 1.0))) * 0.5, deg_to_rad(yaw_deg), pos.y, pos.y + tall]


# A pillar's _box shrunk to its middle line (no width): a flight meets it only where that middle stands inside the flight.
static func _point_box(def: Dictionary, pos: Vector3) -> Array:
	var box: Array = _box(def, pos, 0.0)
	box[1] = Vector2.ZERO
	return box


# Whether two _box rooms overlap by more than OVERLAP_SLACK_M: up and down, then across the ground on the four sides of the two turned rectangles.
static func _boxes_meet(a: Array, b: Array) -> bool:
	if float(a[4]) <= float(b[3]) + OVERLAP_SLACK_M or float(b[4]) <= float(a[3]) + OVERLAP_SLACK_M:
		return false

	var apart: Vector2 = (b[0] as Vector2) - (a[0] as Vector2)

	for axis in [_side(a, 0), _side(a, 1), _side(b, 0), _side(b, 1)]:
		if absf(apart.dot(axis)) >= _reach(a, axis) + _reach(b, axis) - OVERLAP_SLACK_M:
			return false

	return true


# A box's own x (0) or z (1) direction across the ground, turned as a structure's yaw turns it (local x runs to (cos, -sin), local z to (sin, cos)).
static func _side(box: Array, which: int) -> Vector2:
	var turn: float = float(box[2])
	return Vector2(cos(turn), -sin(turn)) if which == 0 else Vector2(sin(turn), cos(turn))


static func _reach(box: Array, axis: Vector2) -> float:
	var half: Vector2 = box[1]
	return half.x * absf(axis.dot(_side(box, 0))) + half.y * absf(axis.dot(_side(box, 1)))


# Whether a bed, planter or plot `def` at `spot` turned `yaw_deg` would share a square metre with plot `row` (two on one spot would share a crop record).
static func plots_clash(cfg: Dictionary, def: Dictionary, spot: Vector3, yaw_deg: float, row: Dictionary) -> bool:
	var other: Dictionary = structure_of_state(cfg, int(row["state"]))

	if not is_plot(def) or not is_plot(other):
		return false

	for mine in plot_cells(def, spot, yaw_deg):
		for theirs in plot_cells(other, row["pos"], float(row.get("yaw", 0.0))):
			if Vector2(theirs.x - mine.x, theirs.z - mine.z).length() < BED_GAP_M:
				return true

	return false


static func is_plot(def: Dictionary) -> bool:
	return str(def.get("kind", "")) == "tilled_bed" or bool(def.get("plot", false))


# The square metres of a bed or plot, each holding one crop (Dave 14 Nov 2026: a Medium gardening plot holds 4 crops and a Large 9): a 1 m bed, a pot or a
# planter is one, at its own position; an n m plot is n by n, turned with it (FarmRules.bed_side, grid_points).
static func plot_cells(def: Dictionary, pos: Vector3, yaw_deg: float) -> Array:
	var n: int = FarmRules.bed_side(def)

	if n <= 1:
		return [pos]

	return FarmRules.grid_points(n, n, 1.0, Vector2(pos.x, pos.z), int(round(yaw_deg))).map(func(p): return Vector3(p.x, pos.y, p.y))


# Whether a structure of `state` keeps a new fire its gap away, as the server does (server_items._place): every structure except a foundation (the
# fire may be laid on one), a walkover piece, furniture (gap_exempt) and a campfire pot (it hangs over a fire).
static func blocks_fire(cfg: Dictionary, state: int) -> bool:
	var def: Dictionary = structure_of_state(cfg, state)
	return not def.is_empty() and not bool(def.get("foundation", false)) and not bool(def.get("walkover", false)) and not bool(def.get("gap_exempt", false)) and str(def.get("attach_to", "")) != "fire"


# `rows`: every fire and structure standing ({pos, state, yaw degrees}), as the server checks them all; `yaw_deg` the turn the piece goes down at.
static func blocked(cfg: Dictionary, kit_id: String, spot: Vector3, rows: Array, yaw_deg: float = 0.0) -> String:
	var gap: float = float(cfg.get("gap_m", 2.5))
	var def: Dictionary = structure_of_kit(cfg, kit_id)

	var camp_why: String = NpcCamp.keep_reason(spot)

	if camp_why != "":
		return camp_why   # "camp" or "tribe_camp": the server says the same (server_items._place)

	if str(def.get("piece_kind", "")) in [ROOF_HIP_KIND, ROOF_GABLE_KIND]:   # a roof corner's point is the shape at `spot` (the ghost's own, by the exact-middle rule)
		var hip: Array = roof_hip_pick(cfg, def, spot, 0, rows, int(yaw_deg))

		if not hip.is_empty():
			def = cfg["structures"].get(str(hip[2]), def)

	if one_to_a_point(str(def.get("piece_kind", ""))) and _kind_at(cfg, spot, rows, str(def.get("piece_kind", "")), def):
		return "close"   # one pillar to a point, one wall top to a wall (the server says the same)

	if in_frame(def):   # a door or a Metal window: the frame under it decides (no gap, no cap: it stands inside the frame)
		return str(doorway_fit(cfg, def, spot, rows)["why"])

	if str(def.get("attach_to", "")) == "fire":
		var over_fire: bool = false

		for row in rows:
			if POT_FIRE_STATES.has(int(row["state"])) and (row["pos"] as Vector3).distance_to(spot) < 0.3:
				over_fire = true
			elif int(row["state"]) == int(def.get("state", -1)) and (row["pos"] as Vector3).distance_to(spot) < 0.3:
				return "taken"

		if not over_fire:
			return "nofire"

		return ""

	for row in rows:
		var state: int = int(row["state"])

		if def.is_empty():
			# A campfire: not within its own gap of another fire, nor within a structure's gap.
			if FIRE_STATES.has(state):
				if row["pos"].distance_to(spot) < fire_gap_m(cfg):
					return "close"
			elif row["pos"].distance_to(spot) < gap and blocks_fire(cfg, state):
				return "close"
		else:
			var why: String = keeps_off(cfg, def, spot, yaw_deg, row)

			if why != "":
				return why

			if plots_clash(cfg, def, spot, yaw_deg, row):
				return "bed"

	return ""   # no count cap in an area (Dave 10 Dec 2026, R-BUILD-NO-COUNT-CAPS)


# True when the kit's spot is over standing water: `depth` is Callable(x, z) -> water depth in metres (0 or NAN where dry). The middle
# and the corners of the footprint (turned by `yaw` in radians; a ring of 0.8 m for a campfire) are checked. A fire, a station or
# furniture is refused in water; a building piece or foundation is not (R-BUILD-IN-WATER: posts, piers and a sawmill's own foundation).
static func over_water(cfg: Dictionary, kit_id: String, spot: Vector3, yaw: float, depth: Callable) -> bool:
	var def: Dictionary = structure_of_kit(cfg, kit_id)
	var offsets: Array = [Vector2.ZERO]

	if building_piece(def):
		return false   # Dave 15 Dec 2026: "thats not a real rule. get rid of that."

	if def.has("min_water_m"):
		return false   # it is set down in the water on purpose (a fish trap): water_short says when there is too little
	var block_m: float = FIRE_WATER_BLOCK_M if kit_id == "campfire_kit" else WATER_BLOCK_M

	if def.has("wade_m"):
		block_m = maxf(block_m, float(def["wade_m"]) + 0.001)   # it may stand in water up to this deep (a barrel in a river, Dave 20 Nov 2026)

	if def.is_empty():
		for corner in [Vector2(0.8, 0.0), Vector2(-0.8, 0.0), Vector2(0.0, 0.8), Vector2(0.0, -0.8)]:
			offsets.append(corner)
	else:
		var hx: float = float(def.get("footprint_x", 1.0)) * 0.5
		var hz: float = float(def.get("footprint_z", 1.0)) * 0.5

		for corner in (corners_of(def) if is_triangle(def) else [Vector2(hx, hz), Vector2(-hx, hz), Vector2(hx, -hz), Vector2(-hx, -hz)]):
			offsets.append(Vector2(corner.x * cos(yaw) + corner.y * sin(yaw), -corner.x * sin(yaw) + corner.y * cos(yaw)))

	for offset in offsets:
		var wet: float = float(depth.call(spot.x + offset.x, spot.z + offset.y))

		if not is_nan(wet) and wet >= block_m:
			return true

	return false


# A boat (structures.json "raft": the Log raft, the Outrigged Canoe) goes down on water: some water under its middle and its four corners, at any
# depth (Dave 15 Dec 2026: "it should just need to be in water"). `depth` is (x, z) -> metres of water. Server (server_rafts.place) and ghost.
static func boat_on_water(def: Dictionary, spot: Vector3, yaw: float, depth: Callable) -> bool:
	var basis: Basis = Basis(Vector3.UP, yaw)
	var half: Vector2 = Vector2(float(def.get("footprint_x", 4.2)), float(def.get("footprint_z", 5.8))) * 0.5

	for corner in [Vector3.ZERO, Vector3(half.x, 0, half.y), Vector3(-half.x, 0, half.y), Vector3(half.x, 0, -half.y), Vector3(-half.x, 0, -half.y)]:
		var p: Vector3 = spot + basis * corner
		var wet: float = float(depth.call(p.x, p.z))

		if is_nan(wet) or wet <= 0.0:
			return false

	return true


# True when a piece that stands in water (structures.json "min_water_m", the fish trap: item_system "only in water at least 0.3 m deep")
# has less than that under its middle. `depth` is Callable(x, z) -> metres (NAN where unknown, which counts as dry).
static func water_short(cfg: Dictionary, kit_id: String, spot: Vector3, depth: Callable) -> bool:
	var def: Dictionary = structure_of_kit(cfg, kit_id)

	if not def.has("min_water_m"):
		return false

	var wet: float = float(depth.call(spot.x, spot.z))
	return is_nan(wet) or wet < float(def["min_water_m"])


# Why a spot is red in words (the ghost's caption; the server says it too when it refuses).
const WET_GROUND_M := 1.0   # ground lower than this (shore mud, at the sea) takes no placed thing (server_items _place, the ghost in held_item)


# True when `ground` is too low and wet for `kit_id` (WET_GROUND_M). A piece set in water on purpose (min_water_m: a fish trap) is never
# refused for it: it only needs its water (water_short) (Dave 2 Dec 2026: "all it needs is to be in water. it can be deep or shallow water").
static func wet_ground(cfg: Dictionary, kit_id: String, ground: float) -> bool:
	var def: Dictionary = structure_of_kit(cfg, kit_id)
	return ground < WET_GROUND_M and not def.has("min_water_m") and not building_piece(def)   # a foundation or post at the shore stands in the water (R-BUILD-IN-WATER)


# True for a building piece or foundation (structures.json "piece" or "foundation"), or a station on its own foundation (needs_base_lift_m, the
# sawmill): it may stand in water (R-BUILD-IN-WATER).
static func building_piece(def: Dictionary) -> bool:
	return bool(def.get("piece", false)) or bool(def.get("foundation", false)) or def.has("needs_base_lift_m")


# The floor height of a station that brings its own foundation (structures.json needs_base_lift_m, the sawmill: R-BUILD-SAWMILL-BASE): that far over
# the highest ground under its middle and corners, so the base reaches the ground everywhere. NAN where no ground is known. Server and ghost.
static func own_base_y(cfg: Dictionary, kit_id: String, spot: Vector3, yaw: float, height: Callable) -> float:
	var high: float = -INF

	for h in ground_samples(cfg, kit_id, spot, yaw, height):
		high = maxf(high, h)

	return NAN if is_inf(high) else high + float(structure_of_kit(cfg, kit_id).get("needs_base_lift_m", 0.0))


# R-BUILD-FOUNDATION-LEVEL (Dave 19 Dec 2026): a foundation set on the ground stands at the dead middle between the highest and the lowest ground
# under its footprint (sampled every FOUNDATION_LEVEL_GRID_M, edges included); the server then levels the ground there to it. NAN where no ground
# is known. Server and ghost. `yaw` in radians, as steep.
const FOUNDATION_LEVEL_GRID_M := 1.0

static func foundation_ground_y(cfg: Dictionary, kit_id: String, spot: Vector3, yaw: float, height: Callable) -> float:
	var def: Dictionary = structure_of_kit(cfg, kit_id)
	var half: Vector2 = Vector2(float(def.get("footprint_x", 1.0)), float(def.get("footprint_z", 1.0))) * 0.5
	var nx: int = maxi(1, ceili(2.0 * half.x / FOUNDATION_LEVEL_GRID_M))
	var nz: int = maxi(1, ceili(2.0 * half.y / FOUNDATION_LEVEL_GRID_M))
	var low: float = INF
	var high: float = -INF

	for i in nx + 1:
		for j in nz + 1:
			var local: Vector2 = Vector2(-half.x + 2.0 * half.x * float(i) / float(nx), -half.y + 2.0 * half.y * float(j) / float(nz))

			if is_triangle(def) and not covers(def, local, 0.01):
				continue   # the box round a triangle: only the ground under it counts

			var flat: Vector2 = local.rotated(-yaw)
			var h: float = float(height.call(spot.x + flat.x, spot.z + flat.y))

			if not is_nan(h):
				low = minf(low, h)
				high = maxf(high, h)

	return NAN if is_inf(high) else 0.5 * (low + high)


static func reason_text(state: String, opening: String = "") -> String:   # opening: given for a door's refusal ("nodoorway", "mismatch", "taken"): the doorway's shape, doorway_fit's "opening"
	match state:
		"nodoorway":
			return "a door goes in a doorway: aim at the empty opening of one"
		"nowindow":
			return "a metal window goes in a window: aim at the empty opening of one"
		"noshutters":
			return "shutters hang on a window: aim at the window"
		"shutmismatch":
			return "this window takes %s" % str(SHUTTER_NAMES.get(opening, opening))
		"shuttaken":
			return "that window has shutters already"
		"mismatch":
			if GLAZING_NAMES.has(opening):
				return "this window takes %s" % str(GLAZING_NAMES[opening])

			return "this doorway takes %s" % str(OPENING_DOORS.get(opening, opening))
		"close":
			return "too close to another fire or building"
		"tree":
			return "a tree is in the way: fell it first"
		"overlap":
			return "something is in the way: a wall, a post or another piece stands there"
		"spaced":
			return "too close: leave about 60 cm between a trap and the next thing set there"   # structures.json snare_trap and bird_trap_set gap_m
		"bed":
			return "a bed or planter is already in that spot"
		"camp":
			return "that is Edda and Hob's camp: build away from their tree"
		"tribe_camp":
			return "that is a goblin camp: build away from their fire"
		"steep":
			return "the ground is too steep here: dig or fill it level first"
		"boulder":
			return "a boulder is in the way: break it first"
		"stump":
			return "a stump is in the way: dig it out first"
		"garden":
			return "something is in the way: a garden bed or plot"
		"float":
			return "it is too far above or below the ground"
		"water":
			return "that cannot stand in water"
		"wet":
			return "the ground is too wet here"
		"shallow":
			return "it needs deeper water"
		"onwater":
			return "it must float on water"
		"nofire":
			return "the pot goes on a small fire: lay one first"
		"notable":
			return "set it on a table"
		"taken":
			if GLAZING_NAMES.has(opening):
				return "that window has glass in it already"

			return "that doorway has a door already" if opening != "" else "that fire already has a pot"
		"far":
			return "too far away: step closer"
		"bridge_ends":
			return "a bridge needs ground under both ends of its deck: aim at the near bank and look across"
		"bridge_bank":
			return "the ground rises into the deck: lift it with the wheel or aim across lower ground"
		"bridge_drop":
			return "a ramp would fall more than 5 m before it meets the ground"
		"bridge_low":
			return "the deck must stand 1.5 m over the water (the flood height and room under it): raise it with the wheel"
		"bridge_current":
			return "a support would stand in water running too fast for this bridge"
		"bridge_deep":
			return "a support would reach more than 5 m down: a shorter bridge, or across shallower ground"
		"nopanel":
			return "a roof panel rests on a wall top, a ceiling edge or another panel's end: aim at one and face across it"
		"notri":
			return "a triangle roof goes over a triangle foundation, on pillar tops at both ends of a side or a wall along it: aim over that triangle"
		"nocorner":
			return "a roof corner goes where two wall tops (or ceiling edges, or panel ends) meet at a corner: aim at that corner"
		"buried":
			return "that end would sink into the ground"
		"pillar_buried":
			return "more than half of that pillar would sink into the ground: use a shorter one"
		"wheel_dry":
			return "the wheel needs running water under all of it"
		"wheel_river":
			return "the wheel must stand over a river"
		"wheel_still":
			return "the water does not run here"
		"wheel_shallow":
			return "the water is too shallow for the wheel"
		"wheel_along":
			return "turn the wheel across the current"
		"wheel_weak":
			return "too slow: the wheel gives under 150 W here"

	return ""


# "steep" when the ground under the kit is not level enough to stand it on, else "" (design 10.1: the outline is red until the
# terrain is a reasonable shape; leveling comes with blueprints later). The ground is sampled at the middle and the corners of the
# footprint turned by `yaw` (radians, the camera's), or on a ring of 0.8 m for a campfire; `height` is Callable(x, z) -> float
# (NAN where unknown). The allowed rise from lowest to highest sample is rise_limit: a structure's own max_rise_m, else the file's, else for a
# station or furniture (seats_low) one that grows with its size (23 Nov 2026).
static func steep(cfg: Dictionary, kit_id: String, spot: Vector3, yaw: float, height: Callable) -> String:
	var samples: PackedFloat32Array = ground_samples(cfg, kit_id, spot, yaw, height)

	if samples.is_empty():
		return ""

	var low: float = INF
	var high: float = -INF

	for h in samples:
		low = minf(low, h)
		high = maxf(high, h)

	return "steep" if high - low > rise_limit(cfg, kit_id) else ""


# The ground heights `steep` samples (the middle and the footprint's corners, or the campfire's ring), the unknown ones left out.
static func ground_samples(cfg: Dictionary, kit_id: String, spot: Vector3, yaw: float, height: Callable) -> PackedFloat32Array:
	var def: Dictionary = structure_of_kit(cfg, kit_id)
	var offsets: Array = [Vector2.ZERO]

	if def.is_empty():
		var r: float = 0.8

		for corner in [Vector2(r, 0.0), Vector2(-r, 0.0), Vector2(0.0, r), Vector2(0.0, -r)]:
			offsets.append(corner)
	else:
		var hx: float = float(def.get("footprint_x", 1.0)) * 0.5
		var hz: float = float(def.get("footprint_z", 1.0)) * 0.5

		for corner in (corners_of(def) if is_triangle(def) else [Vector2(hx, hz), Vector2(-hx, hz), Vector2(hx, -hz), Vector2(-hx, -hz)]):
			offsets.append(Vector2(corner.x * cos(yaw) + corner.y * sin(yaw), -corner.x * sin(yaw) + corner.y * cos(yaw)))

	var out: PackedFloat32Array = PackedFloat32Array()

	for o in offsets:
		var h: float = float(height.call(spot.x + o.x, spot.z + o.y))

		if not is_nan(h):
			out.append(h)

	return out


# Stations and furniture on the ground (physical world audit, coordinator 23 Nov 2026): one stood at the ground under its middle, and the rise rule
# let any of them stand across 1.0 m whatever its size (a 0.8 m crate on a 51 degree slope), so a corner hung up to 0.5 m in the air on an even
# slope and 1.0 m on a crest. Now one sits at the lowest ground under its footprint (seated_ground: it never floats, the uphill side is in the
# ground) and its rise limit grows with its size: STATION_RISE_PER_M of its longer side, at least STATION_RISE_MIN_M, never over the file's
# max_rise_m. A foundation, a building piece, a structure with its own max_rise_m and the campfire keep their limits.
const STATION_RISE_PER_M := 0.35
const STATION_RISE_MIN_M := 0.15


# Whether a kit is set down by the station rule: a structure that is neither a foundation nor a building piece, is not set on something else
# (attach_to: a pot on its fire, a door in its doorway) and has no max_rise_m of its own.
static func seats_low(cfg: Dictionary, kit_id: String) -> bool:
	return _seats_low_def(structure_of_kit(cfg, kit_id))


static func _seats_low_def(def: Dictionary) -> bool:
	return not def.is_empty() and not bool(def.get("foundation", false)) and not bool(def.get("piece", false)) and not def.has("attach_to") and not def.has("max_rise_m")


# A station's own rise limit (before the file's max_rise_m caps it): STATION_RISE_PER_M of its longer side, at least STATION_RISE_MIN_M.
static func _station_rise(def: Dictionary) -> float:
	return maxf(STATION_RISE_MIN_M, STATION_RISE_PER_M * maxf(float(def.get("footprint_x", 1.0)), float(def.get("footprint_z", 1.0))))


# How much higher the highest ground sample may be than the lowest (steep).
static func rise_limit(cfg: Dictionary, kit_id: String) -> float:
	var def: Dictionary = structure_of_kit(cfg, kit_id)

	if def.is_empty():
		return float(cfg.get("campfire", {}).get("max_rise_m", 0.6))

	var limit: float = float(def.get("max_rise_m", cfg.get("max_rise_m", 1.0)))

	if _seats_low_def(def):
		limit = minf(limit, _station_rise(def))

	return limit


# The ground height a kit set on the ground stands at: for a station (seats_low) the lowest of the ground samples, so no corner hangs in the air;
# else (and where nothing is known) `middle`, the ground under its middle.
static func seated_ground(cfg: Dictionary, kit_id: String, spot: Vector3, yaw: float, height: Callable, middle: float) -> float:
	if not seats_low(cfg, kit_id):
		return middle

	var low: float = middle

	for h in ground_samples(cfg, kit_id, spot, yaw, height):
		low = minf(low, h)

	return low


# "float" when a spot is too far above or below the terrain under it, else "" (the server's "You cannot place that there"; the ghost asks the same, wherever it can read the
# terrain, so it goes red for it too). `y` is the spot's height with a wheel lift taken off, `ground` the terrain height at its x and z, `on_base` what snap
# returned (the spot's height comes from a foundation, not the ground), `stacked` that snap stacked a foundation on a foundation (the reach grows by a
# body per layer). A piece that stands ON a foundation (wall, floor, pillar, railing, wall top, a fire) rests on what the foundation's own check passed: the
# ground under the edge of a lifted or stacked foundation may lie further below than any reach, and refusing it left a green ghost that never placed (BUG-009).
const GROUND_REACH_M := 1.0   # a piece set on the ground
const BASE_REACH_M := 1.5     # a foundation set beside or on another one

static func off_ground(cfg: Dictionary, kit_id: String, y: float, ground: float, on_base: bool, stacked: bool) -> String:
	var def: Dictionary = structure_of_kit(cfg, kit_id)

	if on_base and not bool(def.get("foundation", false)):
		return ""

	var reach: float = GROUND_REACH_M

	if on_base:
		reach = BASE_REACH_M + (stack_rise(cfg, kit_id) * float(STACK_MAX_LAYERS) if stacked else 0.0)

	return "float" if absf(ground - y) > reach else ""
