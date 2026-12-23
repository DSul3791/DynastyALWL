extends RefCounted
# What each world-item state looks, sounds and clears like (Sal_Crafts, 2026-10-22), read from data/items/structures.json so a new piece is data plus
# its model function, not edits in four files. States 1, 8 and 9 are the campfire (lit, cold, loaded), 40 and 41 its other lit sizes, 76 and 77 its coals and warm ash; 12 is old remains. States are never renumbered.

const PATH := "res://data/items/structures.json"
const FIRE_COALS := 76      # a burnt-out fire's coals glowing, then...
const FIRE_ASH := 77        # ...its warm ash (docs/design/fire_coals_design.md; the first free states after the building pieces, 42 to 75)
const CAMPFIRE_STATES := [1, 8, 9, 40, 41, FIRE_COALS, FIRE_ASH]
const UNLIT_FIRE_STATES := [8, 9, FIRE_COALS, FIRE_ASH]   # the campfire model with no flames: cold ash, laid, coals, warm ash

static var _table: Dictionary = {}


static func table() -> Dictionary:
	if not _table.is_empty():
		return _table

	for state in CAMPFIRE_STATES:
		_table[state] = {"look": "campfire", "sound": "thump", "clears_grass": true}

	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))

	if typeof(parsed) == TYPE_DICTIONARY:
		var defs: Dictionary = parsed.get("structures", {})

		for kind in defs:
			var def: Dictionary = defs[kind]
			var state: int = int(def.get("state", -1))

			if state >= 0 and not _table.has(state) and def.has("look"):
				_table[state] = {"look": str(def["look"]), "sound": str(def.get("sound", "thump")), "clears_grass": bool(def.get("clears_grass", true)), "material": str(def.get("material", "")),
					"piece_kind": str(def.get("piece_kind", "")), "kind": str(kind), "walkover": bool(def.get("walkover", false)),
					"foot": Vector2(float(def.get("footprint_x", 1.0)), float(def.get("footprint_z", 1.0))),
					"tile": Vector2(float(def.get("footprint_x", 0.0)), float(def.get("footprint_z", 0.0))) if bool(def.get("clear_tile", false)) else Vector2.ZERO}

	_table[12] = _table.get(11, {"look": "remains", "sound": "thump", "clears_grass": true})
	return _table


static func look_of(state: int) -> String:
	return str(table().get(state, {}).get("look", "chopping_block"))


# The placed-sound kind of a state, "" when it makes none.
static func sound_of(state: int) -> String:
	return str(table().get(state, {}).get("sound", ""))


# The material the piece is made of (structures.json "material": wood, iron, steel ...), "" when it has none. Never inferred from a name.
static func material_of(state: int) -> String:
	return str(table().get(state, {}).get("material", ""))


# True when a placed thing of this state clears grass around it.
static func clears_grass(state: int) -> bool:
	return bool(table().get(state, {}).get("clears_grass", false))


# The footprint (x, z) in metres of a piece whose grass clearing is just its own tile (structures.json "clear_tile"), Vector2.ZERO for the round
# clearing every other piece gets. A 2 m floor tile cleared a 5 m circle; a house floor is dozens of tiles.
static func tile_of(state: int) -> Vector2:
	return table().get(state, {}).get("tile", Vector2.ZERO)


# The footprint (x, z) in metres of a placed piece (structures.json footprint_x/z, 1 m when unlisted).
static func foot_of(state: int) -> Vector2:
	return table().get(state, {}).get("foot", Vector2(1.0, 1.0))


# The bare grass patches over a footprint (x, z) at pos turned by yaw degrees: 0.8 m apart, kept 0.2 m in from the edges (terrain_client _sync_cleared).
static func foot_patches(pos: Vector3, yaw: float, tile: Vector2) -> Array:
	var out: Array = []
	var turn: Basis = Basis(Vector3.UP, deg_to_rad(yaw))
	var nx: int = maxi(int(ceil(tile.x / 0.8)) - 1, 0)
	var nz: int = maxi(int(ceil(tile.y / 0.8)) - 1, 0)

	for iz in range(nz + 1):
		for ix in range(nx + 1):
			var local: Vector3 = Vector3((float(ix) / maxf(float(nx), 1.0) - 0.5) * (tile.x - 0.4) if nx > 0 else 0.0, 0.0, (float(iz) / maxf(float(nz), 1.0) - 0.5) * (tile.y - 0.4) if nz > 0 else 0.0)
			var at_tile: Vector3 = pos + turn * local
			out.append(Vector3(snappedf(at_tile.x, 0.01), pos.y, snappedf(at_tile.z, 0.01)))

	return out


static func piece_kind_of(state: int) -> String:
	return str(table().get(state, {}).get("piece_kind", ""))


# The survey line's question for a placed piece of this state (SurveyLine.is_building): its footprint (x, z) when it is a building in a road's way,
# Vector2.ZERO when it is not (a path, a tilled bed, remains, a carcass, a state structures.json does not list). A campfire is one, SurveyLine.FIRE_FOOT_M across.
static func survey_foot(state: int) -> Vector2:
	if state in CAMPFIRE_STATES:
		return Vector2(1.2, 1.2)

	var row: Dictionary = table().get(state, {})

	if not row.has("kind") or bool(row.get("walkover", false)) or str(row["kind"]) in ["remains", "carcass", "old_chest", "old_remains"]:
		return Vector2.ZERO

	return row["foot"]


# The footstep surface of standing on a placed piece of this state (sound_stage FLOOR_SURFACES): "plank", "slab", "thatch" or "path",
# "" when it is not a walking surface (walls, roofs, tilled beds, the packed-earth foundation sounds as the ground does).
const FLOOR_BY_MATERIAL := {"wood": "plank", "log": "plank", "timber": "plank", "stone": "slab", "brick": "slab", "thatch": "thatch"}


static func step_surface(state: int) -> String:
	var row: Dictionary = table().get(state, {})

	if str(row.get("kind", "")) == "path_patch":
		return "path"

	if str(row.get("piece_kind", "")) == "floor" or str(row.get("look", "")).ends_with("_floor"):
		return str(FLOOR_BY_MATERIAL.get(str(row.get("material", "")), ""))

	return ""


# A fire that is not burning: cold ash (8), laid (9), coals (76) or warm ash (77).
static func is_unlit_fire(state: int) -> bool:
	return UNLIT_FIRE_STATES.has(state)
