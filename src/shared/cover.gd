extends RefCounted

# The shared cover query (Technical direction spec COVER_QUERY.md, owner rules 2026-10-20):
# a spot is covered when it lies under any tree's canopy, a yes/no with one fixed mild value
# whatever the tree or the season. Rain soaks the ground everywhere except under canopies;
# cover is only mild shelter from sun and rain (not heat or cold). Roofs can add to `at` later.
#
# `Cover.at(pos, index)` returns 0.0 (open) or 1.0 (covered). Horizontal test only: (x, z)
# inside a crown circle (the table's crown_m / 2, grown with the tree's size) and pos.y no
# higher than the treetop. The index is a 16 m hash grid of crown circles that both the
# client (flora_view, from its chunk plans) and the server (server_flora, from the same
# placer list) fill from the flora they hold, so they agree. Felled trees leave the index.
# No save, no network traffic. Not thread safe by itself: the server wraps calls in a mutex.

const CELL_M := 16.0
const KIND_TREE := 0
const SIZE_MIN := 0.3                     # tree size scale limits, as the placer's spacing (young trees small)
const SIZE_MAX := 1.2
# Dave 2026-10-30: only a tree big enough to stand under gives shelter. Big enough is the tree's own height, not its share of its species' average
# (Dave 10 Nov 2026: a 13 m oak gave none while a 6 m apple tree beside it did, since 0.8 of an oak's average is 15.6 m and of an apple's 5.6 m).
# A tree this tall or taller carries its crown above head height; saplings and stunted ledge trees below it give none.
const SHELTER_MIN_HEIGHT_M := 4.0
# Dave 2026-10-21 (build 467, measured at a beech by the spawn: the rain edge sat 1.41 m inside the leaf edge): the sheltered
# disc has radius crown_m (the table's spacing radius), twice the old crown_m / 2, which is about where the drawn leaves end.
const SHELTER_RADIUS := 2.0
const RADIUS_CAP := 16.0                  # a crown must reach at most one cell beyond its own (the query looks one cell around)
# Bare broadleaves in winter (docs/design/cover_by_season_design.md; Jamie #675, Kathleen #687): in the game season
# "winter" these give no rain cover (their crowns are drawn bare; always, since Dave's 8 Nov ruling). The list matches flora_view's
# DECIDUOUS (#687). Conifers and the evergreen broadleaves cover all year.
const DECIDUOUS := ["oak", "beech", "birch", "alder", "willow", "maple", "sweet_chestnut", "walnut", "witness_tree"]


static func is_deciduous(species_name: String) -> bool:
	return DECIDUOUS.has(species_name)


# Whether the deciduous crowns are bare in this game season. Set an index's `leafless` from this.
static func leafless_for(season: String) -> bool:
	return season == "winter"


# Roof shapes (lean-tos and the like), added by the same code on client and server. A roof
# covers every spot under it: y from `floor_y` up to `top_y` (standing on the roof is not
# covered). Shapes are a yawed box (centre x, z, half extents, yaw radians) or a disc.
#   var key = index.add_roof(Cover.box_roof(centre, half_x, half_z, yaw, floor_y, top_y))
#   index.remove_roof(key)
static func box_roof(centre: Vector2, half_x: float, half_z: float, yaw: float, floor_y: float, top_y: float) -> Array:
	return [0, centre.x, centre.y, half_x, half_z, yaw, floor_y, top_y]


# A roof covers every spot straight under it, however far down (Dave 12 Dec 2026, R-BUILD-ROOF-COVER-DOWN: "the height of the roof panels should never
# matter. I should be able to build a 30 storey building with one roof and still be dry all the way down").
const ROOF_FLOOR_Y := -1.0e6
const ROOF_EDGE_M := 0.01      # a box reaches this far past its half sizes: a spot on the seam of two panels is under both, whatever float rounding does


# The roof of a placed structure: the box from its structures.json "half_x", "half_z" and "height" (a lean-to, every tier's roof piece), turned
# with it, from ROOF_FLOOR_Y (all the way down) up to its `base` plus its height. [] for a structure that is no roof. Client and server both add exactly this,
# so the cover a player sees (rain stops, the torch burns) and the cover the server rules on cannot drift (Dave 10 Nov 2026: in a lean-to the
# client's old hard-coded box was 1.3 x 1.7 m and 1.5 m tall, the server's 2.08 x 2.72 m and 2.4 m, so the eye was "out in the rain").
static func structure_roof(def: Dictionary, base: Vector3, yaw: float) -> Array:
	if not def.has("height") or not def.has("half_x") or not def.has("half_z"):
		return []

	return box_roof(Vector2(base.x, base.z), float(def["half_x"]), float(def["half_z"]), yaw, ROOF_FLOOR_Y, base.y + float(def["height"]))


static func disc_roof(centre: Vector2, radius: float, floor_y: float, top_y: float) -> Array:
	return [1, centre.x, centre.y, radius, radius, 0.0, floor_y, top_y]


static func at(pos: Vector3, index) -> float:
	return 1.0 if index != null and index.covers(pos) else 0.0


# Fills an index chunk from an item list (FloraPlacer.chunk_items form: ids, positions,
# heights). `info` is a Callable(species_id) -> Array [kind, crown_m, reference_height_m, deciduous (optional bool)]
# (empty for unknown species).
# The radius of a tree's crown circle (its drip line): the table's crown_m, grown with the tree's size. A felled tree's crown flattens and
# litters a circle this size where it lands (server_items._fell_record).
static func crown_radius(crown_m: float, reference_height_m: float, height_m: float) -> float:
	var scale: float = clampf(height_m / maxf(reference_height_m, 0.1), SIZE_MIN, SIZE_MAX)
	return minf(crown_m * 0.5 * scale * SHELTER_RADIUS, RADIUS_CAP)


static func add_chunk(index, chunk: Vector2i, items: Dictionary, info: Callable) -> void:
	index.set_chunk(chunk, tree_rows(items, info))


# The rows add_chunk puts in an index, worked out from the item list alone (no index touched): the server builds them on its worker before
# it takes the flora lock, so the lock is held only for set_chunk (lag while running, 21 Nov 2026: a 256 m chunk's tens of thousands of items
# were walked under the lock and the server's main thread waited for it in every shelter check, up to 0.5 s a tick).
static func tree_rows(items: Dictionary, info: Callable) -> Array:
	var ids: PackedInt32Array = items["ids"]
	var heights = items["heights"]
	var positions = items["positions"]
	var trees: Array = []
	var rows: Dictionary = {}     # species id -> info row, asked once per species

	for n in range(ids.size()):
		var species: int = ids[n] >> 16
		var row: Array = rows.get(species, [])

		if not rows.has(species):
			row = info.call(species)
			rows[species] = row

		if row.is_empty() or int(row[0]) != KIND_TREE:
			continue

		var height: float = float(heights[n])
		var p: Vector3 = positions[n]

		if height < SHELTER_MIN_HEIGHT_M:
			continue

		trees.append([ids[n], p.x, p.z, crown_radius(float(row[1]), float(row[2]), height), p.y + height, row.size() > 3 and bool(row[3])])

	return trees


class Index:
	extends RefCounted

	# cell -> {"f": PackedFloat32Array of x, z, radius, top per tree, "k": PackedInt64Array of keys, "b": PackedByteArray, 1 for a tree bare in winter}
	var _cells: Dictionary = {}
	var _chunk_cells: Dictionary = {}     # chunk -> Array of cells it put trees in
	var trees: int = 0
	var _roofs: Dictionary = {}           # key -> [kind, x, z, a, b, yaw, floor_y, top_y]
	var _roof_cells: Dictionary = {}      # cell -> Array of roof keys overlapping it
	var _next_roof: int = 1


	static func _chunk_key(chunk: Vector2i) -> int:
		return ((chunk.x & 0xFFFFF) << 20) | (chunk.y & 0xFFFFF)


	var leafless: bool = false            # the deciduous crowns are bare now (Cover.leafless_for(season)): covers and discs_near skip them

	# Replaces a chunk's trees. `list` rows: [id, x, z, crown_radius, top_y, bare in winter (optional bool)].
	func set_chunk(chunk: Vector2i, list: Array) -> void:
		set_packed(chunk, pack(chunk, list))


	# A chunk's rows grouped into this index's cells, ready for set_packed. Touches no index, so the server makes it on its worker before the
	# flora lock (lag while running, 21 Nov 2026); under the lock set_packed only appends whole arrays.
	static func pack(chunk: Vector2i, list: Array) -> Dictionary:
		var base: int = _chunk_key(chunk) << 24
		var cells: Dictionary = {}
		var count: int = 0

		for row in list:
			var radius: float = float(row[3])

			if radius <= 0.0:
				continue

			var x: float = float(row[1])
			var z: float = float(row[2])
			var cell: Vector2i = Vector2i(int(floor(x / CELL_M)), int(floor(z / CELL_M)))

			if not cells.has(cell):
				cells[cell] = {"f": PackedFloat32Array(), "k": PackedInt64Array(), "b": PackedByteArray()}

			var entry: Dictionary = cells[cell]
			var f: PackedFloat32Array = entry["f"]
			f.append(x)
			f.append(z)
			f.append(radius)
			f.append(float(row[4]))
			entry["f"] = f
			entry["k"].append(base | (int(row[0]) & 0xFFFFFF))
			entry["b"].append(1 if row.size() > 5 and bool(row[5]) else 0)
			count += 1

		return {"cells": cells, "trees": count}


	# Replaces a chunk's trees with what pack made for it (the packed arrays are taken over, not copied).
	func set_packed(chunk: Vector2i, packed: Dictionary) -> void:
		remove_chunk(chunk)
		var cells: Dictionary = packed.get("cells", {})

		if cells.is_empty():
			return

		for cell in cells:
			var add: Dictionary = cells[cell]

			if not _cells.has(cell):
				_cells[cell] = add
				continue

			var entry: Dictionary = _cells[cell]
			var f: PackedFloat32Array = entry["f"]
			var k: PackedInt64Array = entry["k"]
			var b: PackedByteArray = entry["b"]
			f.append_array(add["f"])
			k.append_array(add["k"])
			b.append_array(add["b"])
			entry["f"] = f
			entry["k"] = k
			entry["b"] = b

		trees += int(packed["trees"])
		_chunk_cells[chunk] = cells.keys()


	func remove_chunk(chunk: Vector2i) -> void:
		var cells: Array = _chunk_cells.get(chunk, [])
		var base: int = _chunk_key(chunk)

		for cell in cells:
			_drop_chunk(cell, base)

		_chunk_cells.erase(chunk)


	# remove_chunk for one cell without a Callable per tree (the server runs it under its flora lock for every chunk the index lets go): a
	# cell holding only this chunk's trees, the usual case, goes whole.
	func _drop_chunk(cell: Vector2i, base: int) -> void:
		var entry: Dictionary = _cells.get(cell, {})

		if entry.is_empty():
			return

		var keys: PackedInt64Array = entry["k"]
		var others: int = 0

		for key: int in keys:
			if (key >> 24) != base:
				others += 1

		if others == 0:
			trees -= keys.size()
			_cells.erase(cell)
			return

		var old_f: PackedFloat32Array = entry["f"]
		var old_b: PackedByteArray = entry["b"]
		var f: PackedFloat32Array = PackedFloat32Array()
		var k: PackedInt64Array = PackedInt64Array()
		var b: PackedByteArray = PackedByteArray()

		for n in range(keys.size()):
			if (keys[n] >> 24) == base:
				trees -= 1
				continue

			f.append_array(old_f.slice(n * 4, n * 4 + 4))
			k.append(keys[n])
			b.append(old_b[n])

		entry["f"] = f
		entry["k"] = k
		entry["b"] = b


	# Felling: the tree with this item id leaves the index, so the ground opens up.
	func remove_item(chunk: Vector2i, id: int) -> void:
		var want: int = (_chunk_key(chunk) << 24) | (id & 0xFFFFFF)

		for cell in _chunk_cells.get(chunk, []):
			_filter(cell, func(key: int) -> bool: return key == want)


	func _filter(cell: Vector2i, drop: Callable) -> void:
		var entry: Dictionary = _cells.get(cell, {})

		if entry.is_empty():
			return

		var f: PackedFloat32Array = PackedFloat32Array()
		var k: PackedInt64Array = PackedInt64Array()
		var b: PackedByteArray = PackedByteArray()

		for n in range(entry["k"].size()):
			if drop.call(entry["k"][n]):
				trees -= 1
				continue

			f.append_array(entry["f"].slice(n * 4, n * 4 + 4))
			k.append(entry["k"][n])
			b.append(entry["b"][n])

		if k.is_empty():
			_cells.erase(cell)
		else:
			entry["f"] = f
			entry["k"] = k
			entry["b"] = b


	# The crown circles within `range_m` of (x, z), as [x, z, radius, top_y] rows, for drawing
	# maps (the ground wetness and rain streak mask) from the same index the query uses.
	func discs_near(x: float, z: float, range_m: float) -> Array:
		var found: Array = []
		var reach: int = int(ceil(range_m / CELL_M)) + 1
		var cx: int = int(floor(x / CELL_M))
		var cz: int = int(floor(z / CELL_M))

		for dz in range(-reach, reach + 1):
			for dx in range(-reach, reach + 1):
				var entry: Dictionary = _cells.get(Vector2i(cx + dx, cz + dz), {})

				if entry.is_empty():
					continue

				var f: PackedFloat32Array = entry["f"]
				var bare: PackedByteArray = entry["b"]

				for n in range(0, f.size(), 4):
					if leafless and bare[floori(n / 4.0)] == 1:
						continue   # a bare broadleaf in winter keeps no rain off the ground (cover_by_season_design.md)

					if absf(f[n] - x) <= range_m + f[n + 2] and absf(f[n + 1] - z) <= range_m + f[n + 2]:
						found.append([f[n], f[n + 1], f[n + 2], f[n + 3]])

		return found


	# Adds a roof (see Cover.box_roof / Cover.disc_roof) and returns its key for remove_roof.
	func add_roof(roof: Array) -> int:
		var key: int = _next_roof
		_next_roof += 1
		_roofs[key] = roof

		for cell in _roof_span(roof):
			if not _roof_cells.has(cell):
				_roof_cells[cell] = []

			_roof_cells[cell].append(key)

		return key


	func remove_roof(key: int) -> void:
		if not _roofs.has(key):
			return

		for cell in _roof_span(_roofs[key]):
			var list: Array = _roof_cells.get(cell, [])
			list.erase(key)

			if list.is_empty():
				_roof_cells.erase(cell)

		_roofs.erase(key)


	func roof_count() -> int:
		return _roofs.size()


	# The roofs near (x, z) within range_m, as roof rows, for drawing the rain mask.
	func roofs_near(x: float, z: float, range_m: float) -> Array:
		var found: Array = []

		for key in _roofs:
			var r: Array = _roofs[key]
			var reach: float = range_m + maxf(float(r[3]), float(r[4])) * 1.5

			if absf(float(r[1]) - x) <= reach and absf(float(r[2]) - z) <= reach:
				found.append(r)

		return found


	func _roof_span(roof: Array) -> Array:
		var reach: float = (float(roof[3]) if int(roof[0]) == 1 else Vector2(float(roof[3]), float(roof[4])).length())
		var x0: int = int(floor((float(roof[1]) - reach) / CELL_M))
		var x1: int = int(floor((float(roof[1]) + reach) / CELL_M))
		var z0: int = int(floor((float(roof[2]) - reach) / CELL_M))
		var z1: int = int(floor((float(roof[2]) + reach) / CELL_M))
		var cells: Array = []

		for cz in range(z0, z1 + 1):
			for cx in range(x0, x1 + 1):
				cells.append(Vector2i(cx, cz))

		return cells


	func _roof_covers(roof: Array, pos: Vector3) -> bool:
		if pos.y < float(roof[6]) or pos.y > float(roof[7]):
			return false

		var ox: float = pos.x - float(roof[1])
		var oz: float = pos.z - float(roof[2])

		if int(roof[0]) == 1:
			return ox * ox + oz * oz <= float(roof[3]) * float(roof[3])

		# Into the box's own axes, turned as Godot turns the piece (rotation.y = yaw: its +X is (cos, -sin), its +Z (sin, cos)). The old inverse turn
		# (lx = ox c + oz s) agreed only at quarter turns, so a house set at any other angle had open gaps where four roof boxes meet (Dave 16 Dec 2026:
		# a campfire under the ridge of a closed log house went out in the rain).
		var c: float = cos(float(roof[5]))
		var s: float = sin(float(roof[5]))
		var lx: float = ox * c - oz * s
		var lz: float = ox * s + oz * c
		return absf(lx) <= float(roof[3]) + ROOF_EDGE_M and absf(lz) <= float(roof[4]) + ROOF_EDGE_M


	func chunk_count() -> int:
		return _chunk_cells.size()


	# How far under a tree crown a spot is: 0 at or outside the drip line (or higher than the treetop),
	# 1 at the trunk. The deepest of the crowns over the spot. Trees only (roofs have no depth).
	func crown_depth(pos: Vector3) -> float:
		var cx: int = int(floor(pos.x / CELL_M))
		var cz: int = int(floor(pos.z / CELL_M))
		var best: float = 0.0

		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var entry: Dictionary = _cells.get(Vector2i(cx + dx, cz + dz), {})

				if entry.is_empty():
					continue

				var f: PackedFloat32Array = entry["f"]

				for n in range(0, f.size(), 4):
					var ox: float = pos.x - f[n]
					var oz: float = pos.z - f[n + 1]
					var r2: float = f[n + 2] * f[n + 2]   # the whole crown (Dave 2026-10-21: litter and bare ground reach the canopy distance)

					if ox * ox + oz * oz < r2 and pos.y <= f[n + 3]:
						best = maxf(best, 1.0 - sqrt((ox * ox + oz * oz) / r2))

		return best


	# The crowns (x, z, radius, top_y rows, as in a cell's "f") whose circle reaches the rectangle x0..x1, z0..z1. For a caller that asks
	# covers/crown_depth at many spots in one small area (grass_view builds a 6 m cell from one list instead of scanning 3 x 3 index cells
	# per spot; Jason, lag 5 Nov 2026).
	func crowns_in(x0: float, z0: float, x1: float, z1: float) -> PackedFloat32Array:
		var found: PackedFloat32Array = PackedFloat32Array()

		# A crown reaches at most one cell beyond its own (see covers).
		for cz in range(int(floor(z0 / CELL_M)) - 1, int(floor(z1 / CELL_M)) + 2):
			for cx in range(int(floor(x0 / CELL_M)) - 1, int(floor(x1 / CELL_M)) + 2):
				var entry: Dictionary = _cells.get(Vector2i(cx, cz), {})

				if entry.is_empty():
					continue

				var f: PackedFloat32Array = entry["f"]

				for n in range(0, f.size(), 4):
					var ox: float = f[n] - clampf(f[n], x0, x1)
					var oz: float = f[n + 1] - clampf(f[n + 1], z0, z1)

					if ox * ox + oz * oz <= f[n + 2] * f[n + 2]:
						found.append_array(PackedFloat32Array([f[n], f[n + 1], f[n + 2], f[n + 3]]))

		return found


	# Under a built roof only (a crown is rain and sun cover, not wind shelter: Dave 24 Oct, Tyler's ruling).
	func roofed(pos: Vector3) -> bool:
		for key in _roof_cells.get(Vector2i(int(floor(pos.x / CELL_M)), int(floor(pos.z / CELL_M))), []):
			if _roof_covers(_roofs[key], pos):
				return true

		return false


	# The highest cover-box top of the built roofs and ceilings over (x, z) that reach above `above_y` (-INF when none): a fireplace's chimney
	# rises clear of them (PieceLook.fireplace_chimney_top).
	func highest_roof_over(x: float, z: float, above_y: float) -> float:
		var best: float = -INF
		var at: Vector3 = Vector3(x, above_y, z)

		for key in _roof_cells.get(Vector2i(int(floor(x / CELL_M)), int(floor(z / CELL_M))), []):
			if _roof_covers(_roofs[key], at):
				best = maxf(best, float(_roofs[key][7]))

		return best


	func covers(pos: Vector3) -> bool:
		var cx: int = int(floor(pos.x / CELL_M))
		var cz: int = int(floor(pos.z / CELL_M))

		for key in _roof_cells.get(Vector2i(cx, cz), []):
			if _roof_covers(_roofs[key], pos):
				return true

		# A crown (a few metres of radius) reaches at most one cell beyond its own.
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var entry: Dictionary = _cells.get(Vector2i(cx + dx, cz + dz), {})

				if entry.is_empty():
					continue

				var f: PackedFloat32Array = entry["f"]
				var bare: PackedByteArray = entry["b"]

				for n in range(0, f.size(), 4):
					if leafless and bare[floori(n / 4.0)] == 1:
						continue   # a bare broadleaf in winter shelters nothing (cover_by_season_design.md)

					var ox: float = pos.x - f[n]
					var oz: float = pos.z - f[n + 1]

					if ox * ox + oz * oz <= f[n + 2] * f[n + 2] and pos.y <= f[n + 3]:
						return true

		return false
