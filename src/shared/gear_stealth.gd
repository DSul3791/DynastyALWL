extends RefCounted

# Clothing noise and stealth (Dave 5 Dec 2026, R-CLOTH-STEALTH-GEAR; docs/design/STEALTH_GEAR.md). Every worn piece has a stealth row
# (data/items/clothing.json `stealth`): how loud it is upright, crouched and crawling, and how easy it is to see for animals and for people by
# day and by night (1.0 = plain clothes, as before). The loudest piece is heard; the outermost layer on body, legs and head is seen. Standing
# still, clothes make no noise. Shared: the server senses players with it (server_animals._sense_factor), the item tooltip names it.

const NOISE_UP := 0
const NOISE_CROUCH := 1
const NOISE_CRAWL := 2
const LOOK_ANIMALS := 3
const LOOK_DAY := 4
const LOOK_NIGHT := 5
const PLAIN: Array = [1.0, 1.0, 1.0, 1.0, 1.0, 1.0]


# The stealth row of one item ([] when it has none, such as a bag or a belt): by its id, else "fabric:wear_layer" (metal:mail), else its fabric.
static func row_of(id: String, entry: Dictionary, cfg: Dictionary) -> Array:
	var items: Dictionary = cfg.get("items", {})

	if items.has(id):
		return items[id]

	var fabric: String = str(entry.get("fabric", ""))

	if fabric == "":
		return []

	var fabrics: Dictionary = cfg.get("fabrics", {})
	var exact: String = "%s:%s" % [fabric, str(entry.get("wear_layer", ""))]
	return fabrics.get(exact, fabrics.get(fabric, []))


# What a character's worn pieces add up to, as one row: the loudest piece for each way of moving; for each look, the outermost piece on
# body, legs and head (by the slot's layers, inside to outside; spans and the row's own `covers` count too), weighted by look_parts, a bare
# part plain. `pieces`: [id, entry] per worn piece (repeats are harmless). `layers`: clothing.json layers.
static func of(pieces: Array, cfg: Dictionary, layers: Dictionary) -> Array:
	var out: Array = PLAIN.duplicate()
	var loud: Array = [0.0, 0.0, 0.0]
	var heard: bool = false
	var outer: Dictionary = {}   # part -> [layer index, row]
	var covers: Dictionary = cfg.get("covers", {})

	for piece in pieces:
		var id: String = str(piece[0])
		var entry: Dictionary = piece[1]
		var row: Array = row_of(id, entry, cfg)

		if row.size() < 6:
			continue

		heard = true

		for g in 3:
			loud[g] = maxf(loud[g], float(row[g]))

		var slot: String = str(entry.get("slot", ""))
		var parts: Array = [slot] + Array(entry.get("spans", [])) + Array(covers.get(id, []))

		for part in parts:
			var order: Array = layers.get(str(part), [])
			var at: int = order.find(str(entry.get("wear_layer", order[0] if not order.is_empty() else "")))
			at = order.size() if at < 0 else at   # a layer the part does not have (a ghillie's outer over the legs): outside all of them

			if not outer.has(part) or at > int(outer[part][0]):
				outer[part] = [at, row]

	if heard:
		for g in 3:
			out[g] = loud[g]

	var weights: Dictionary = cfg.get("look_parts", {"body": 1.0})
	var total: float = 0.0

	for part in weights:
		total += float(weights[part])

	if total > 0.0:
		for which in [LOOK_ANIMALS, LOOK_DAY, LOOK_NIGHT]:
			var sum: float = 0.0

			for part in weights:
				sum += float(weights[part]) * (float(outer[part][1][which]) if outer.has(part) else 1.0)

			out[which] = sum / total

	return out


# How loud the gear is for this stance (0 stand, 1 crouch, 2 sit, 3 lie or crawl; a bed's 4 and 5 lie): standing still, clothes make no
# noise, so only a quiet outfit still counts (never above 1).
static func noise(gear: Array, stance: int, moving: bool) -> float:
	if gear.size() < 6:
		return 1.0

	var n: float = float(gear[NOISE_CRAWL]) if stance >= 3 else (float(gear[NOISE_CROUCH]) if stance == 1 or stance == 2 else float(gear[NOISE_UP]))
	return n if moving else minf(n, 1.0)


# How easy the gear is to see: animals read the animals' value; people read colour against the light, by day or by night (dusk halfway).
static func look(gear: Array, people: bool, period: String) -> float:
	if gear.size() < 6:
		return 1.0

	if not people:
		return float(gear[LOOK_ANIMALS])

	if period == "night":
		return float(gear[LOOK_NIGHT])

	return lerpf(float(gear[LOOK_DAY]), float(gear[LOOK_NIGHT]), 0.5) if period == "dusk" else float(gear[LOOK_DAY])


# The gear's share of how far off a watcher senses the player: hidden (sight 0) only the noise counts; seen (sight 1) eyes or ears,
# whichever reaches farther, and standing still only the look (still clothes are silent); capped to cfg.cap so stance, cover and the
# Stealth skill stay the main thing.
static func factor(gear: Array, stance: int, moving: bool, people: bool, period: String, sight: float, cfg: Dictionary) -> float:
	var n: float = noise(gear, stance, moving)
	var seen: float = look(gear, people, period)
	var g: float = lerpf(n, maxf(seen, n) if moving else seen, clampf(sight, 0.0, 1.0))
	var cap: Array = cfg.get("cap", [0.6, 1.6])
	return clampf(g, float(cap[0]), float(cap[1]))


# One short tooltip sentence for a worn piece ("" when plain): so players learn which clothes are quiet, noisy or easy to see.
static func hint(id: String, entry: Dictionary, cfg: Dictionary) -> String:
	var row: Array = row_of(id, entry, cfg)

	if row.size() < 6:
		return ""

	var bits: PackedStringArray = PackedStringArray()

	if float(row[NOISE_UP]) >= 1.2 and float(row[NOISE_CRAWL]) < 1.0:
		bits.append("noisy when you walk, quiet when you crawl")
	elif float(row[NOISE_UP]) >= 1.2:
		bits.append("noisy when you move")
	elif float(row[NOISE_UP]) <= 0.9:
		bits.append("quiet")

	if float(row[LOOK_ANIMALS]) <= 0.7:
		bits.append("hard for animals to see")

	if float(row[LOOK_DAY]) >= 1.3:
		bits.append("easy to see by day")

	if float(row[LOOK_NIGHT]) <= 0.7:
		bits.append("hard to see at night")

	if bits.is_empty():
		return ""

	var text: String = ", ".join(bits)
	return text.substr(0, 1).to_upper() + text.substr(1) + "."
