extends RefCounted

# Tool care and smithing variants (catalog Phase 2c: master s2.2, s2.7 items 5-6, s2.9, s4 items 1, 2, 15, 16). Pure static rules shared by the
# server (server_items.gd, server_trade.gd) and the client (tooltips, the recipe card); every number is in data/items/smithing.json (s5 tuning).
# An instance is Inventory's per-slot Dictionary (sharp, max_d, temper, craft, magic; T04). A variant code is what a craft request carries:
# bit 0 Tempered, bits 1-2 the craftsmanship level (0, 1 or 2), so 0 is the plain item.

const InventoryScript := preload("res://src/shared/inventory.gd")
const PATH := "res://data/items/smithing.json"
const TEMPERED := 1

static var _cfg: Dictionary = {}


static func cfg() -> Dictionary:
	if _cfg.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_cfg = parsed if typeof(parsed) == TYPE_DICTIONARY else {"none": true}

	return _cfg


static func code(tempered: bool, craft: int) -> int:
	return (TEMPERED if tempered else 0) | (clampi(craft, 0, 2) << 1)


static func tempered_in(variant: int) -> bool:
	return (variant & TEMPERED) != 0


static func craft_in(variant: int) -> int:
	return mini((variant >> 1) & 3, 2)


# A code a client may send: 0 to 5, craftsmanship at most 2.
static func valid(variant: int) -> bool:
	return variant >= 0 and variant <= 5


# "Plain", "Tempered", "+1", "Tempered +2".
static func label(variant: int) -> String:
	var parts: PackedStringArray = PackedStringArray()

	if tempered_in(variant):
		parts.append("Tempered")

	if craft_in(variant) > 0:
		parts.append("+%d" % craft_in(variant))

	return "Plain" if parts.is_empty() else " ".join(parts)


# The item's current maximum durability: the instance's max_d, else the row's durability (0 for an item that does not wear).
static func max_of(entry: Dictionary, item_inst: Dictionary) -> int:
	return int(item_inst["max_d"]) if item_inst.has("max_d") else int(entry.get("durability", 0))


# A row that wears and has no repair materials is disposable (s2.2 rules 1-3): gone when it breaks.
static func disposable(entry: Dictionary) -> bool:
	return int(entry.get("durability", 0)) > 0 and (entry.get("repair", []) as Array).is_empty()


# Sharpness used at which an edge tool is fully dull (0 for a row without an edge). Tempered and craftsmanship dull more slowly.
static func dull_at(entry: Dictionary, item_inst: Dictionary) -> int:
	if not bool(entry.get("edge", false)) or int(entry.get("durability", 0)) <= 0:
		return 0

	var c: Dictionary = cfg()
	var slower: float = 1.0 + float(c.get("craft", {}).get("dull_slower", 0.0)) * float(item_inst.get("craft", 0))

	if int(item_inst.get("temper", 0)) == 1:
		slower += float(c.get("temper", {}).get("dull_slower", 0.0))

	return maxi(int(round(float(entry["durability"]) * float(c.get("dull_share", 0.1)) * slower * qual_mult(item_inst))), 1)


# 1.0 sharp down to 0.0 fully dull; 1.0 for a row without an edge.
static func sharpness(entry: Dictionary, item_inst: Dictionary) -> float:
	var at: int = dull_at(entry, item_inst)
	return 1.0 if at <= 0 else clampf(1.0 - float(item_inst.get("sharp", 0)) / float(at), 0.0, 1.0)


static func is_dull(entry: Dictionary, item_inst: Dictionary) -> bool:
	var at: int = dull_at(entry, item_inst)
	return at > 0 and int(item_inst.get("sharp", 0)) >= at


# Seconds to sharpen this tool fully on a whetstone ("whetstone") or the grindstone ("grindstone"): full_s for a fully dull one, less in proportion.
static func sharpen_s(entry: Dictionary, item_inst: Dictionary, how: String) -> float:
	var at: int = dull_at(entry, item_inst)
	return 0.0 if at <= 0 else float(cfg().get(how, {}).get("full_s", 300.0)) * minf(float(item_inst.get("sharp", 0)) / float(at), 1.0)


# The maximum durability a sharpening that restored `restored` sharpness units costs: sharpen_cost of the row's durability for a full one.
static func sharpen_loss(entry: Dictionary, item_inst: Dictionary, restored: int) -> int:
	var at: int = dull_at(entry, item_inst)

	if at <= 0 or restored <= 0:
		return 0

	return int(ceil(float(entry["durability"]) * float(cfg().get("sharpen_cost", 0.02)) * minf(float(restored) / float(at), 1.0) - 0.0001))


# Craftsmanship eligibility (s2.9 item 7): one unstackable item of the eligible kinds per craft.
static func craft_ok(entry: Dictionary, gives_count: int) -> bool:
	return gives_count == 1 and bool(entry.get("unstackable", false)) and cfg().get("eligible_kinds", []).has(str(entry.get("kind", "")))


# Tempered eligibility (s4 item 15): a steel tool (its material) or a steel weapon or armour row listed in temper.include (those rows carry no
# material), not the excluded ones (the Steel - Striker); ammunition stacks and is out already.
static func temper_ok(item_id: String, entry: Dictionary, gives_count: int) -> bool:
	var t: Dictionary = cfg().get("temper", {})
	var steel: bool = str(entry.get("material", "")) == str(t.get("material", "steel")) or t.get("include", []).has(item_id)
	return steel and craft_ok(entry, gives_count) and not t.get("exclude", []).has(item_id)


# The variant codes a recipe's output may be made as here: 0 always; Tempered at a temper.station that serves the recipe (`temper_here`: the
# Master smithy, its quenching trough built in); +1 and +2 at a craft.station that serves it (`master_here`); both together where both apply.
static func variants(item_id: String, entry: Dictionary, gives_count: int, master_here: bool, temper_here: bool) -> Array:
	var temper: bool = temper_here and temper_ok(item_id, entry, gives_count)
	var crafts: int = 2 if master_here and craft_ok(entry, gives_count) else 0
	var out: Array = []

	for t in ([false, true] if temper else [false]):
		for c in range(crafts + 1):
			out.append(code(t, c))

	return out


# The instance a craft makes: craftsmanship and Tempered fixed now, with the higher maximum durability set once (the bonuses add, never multiply).
static func made_inst(entry: Dictionary, variant: int) -> Dictionary:
	if variant == 0:
		return {}

	var c: Dictionary = cfg()
	var made: Dictionary = InventoryScript.make_inst(craft_in(variant), tempered_in(variant))
	var durability: int = int(entry.get("durability", 0))

	if durability > 0:
		var share: float = float(c.get("craft", {}).get("durability", 0.0)) * float(craft_in(variant))

		if tempered_in(variant):
			share += float(c.get("temper", {}).get("durability", 0.0))

		made["max_d"] = int(round(float(durability) * (1.0 + share)))

	return made


# A variant's needs: each count times the craftsmanship materials factor, rounded up. Kept tools are not scaled.
static func scaled_needs(needs: Array, variant: int) -> Array:
	var factor: float = float(cfg().get("craft", {}).get("materials", [1.0, 1.0, 1.0])[craft_in(variant)])
	var out: Array = []

	for need in needs:
		out.append([int(need[0]), int(ceil(float(need[1]) * factor - 0.0001))])

	return out


# A variant's craft time factor: craftsmanship's times Tempered's.
static func time_mult(variant: int) -> float:
	var c: Dictionary = cfg()
	var mult: float = float(c.get("craft", {}).get("time", [1.0, 1.0, 1.0])[craft_in(variant)])
	return mult * (float(c.get("temper", {}).get("time", 1.0)) if tempered_in(variant) else 1.0)


# What a craftsmanship level adds to a sale value (x1.5 at +1, x2 at +2 with value 0.5), times the rolled quality's share (Dave 22 Dec 2026,
# R-ITEM-CRAFT-QUALITY: "people should pay whatever the bonus % is time 0.75"; craft qual_value 0.75, so +40 % sells x1.3, +100 % x1.75, -50 % x0.625).
static func value_mult(item_inst: Dictionary) -> float:
	var c: Dictionary = cfg().get("craft", {})
	return (1.0 + float(c.get("value", 0.0)) * float(item_inst.get("craft", 0))) * (1.0 + float(c.get("qual_value", 0.0)) * float(item_inst.get("qual", 0)) / 100.0)


# True for a Superb piece (not the Master smithy's masterwork +1/+2): a rolled quality of craft superb_qual (+75 %) or more (G8 Master crafting).
static func is_superb(item_inst: Dictionary) -> bool:
	return int(item_inst.get("qual", 0)) >= int(cfg().get("craft", {}).get("superb_qual", 75))


# True for a row a craft rolls a quality bonus for and Deconstruct takes apart: one unstackable tool, weapon or armour piece with durability.
static func rolls(entry: Dictionary, gives_count: int = 1) -> bool:
	var armour: bool = not (entry.get("protect", {}) as Dictionary).is_empty()
	return gives_count == 1 and int(entry.get("durability", 0)) > 0 and bool(entry.get("unstackable", false)) and (armour or cfg().get("craft", {}).get("roll_kinds", []).has(str(entry.get("kind", ""))))


# The lowest and highest quality bonus in percent at a Crafting `skill` (0 to 100): straight between smithing.json craft roll_points
# (R-ITEM-CRAFT-QUALITY, Dave 11 Dec 2026: skill 0 -50 %, skill 24 -10 to +10 %, skill 100 +50 to +100 %).
static func roll_range(skill: float) -> Vector2i:
	var points: Array = cfg().get("craft", {}).get("roll_points", [[0, -50, -50], [24, -10, 10], [100, 50, 100]])
	var s: float = clampf(skill, float(points[0][0]), float(points[-1][0]))

	for i in range(1, points.size()):
		if s <= float(points[i][0]) or i == points.size() - 1:
			var a: Array = points[i - 1]
			var b: Array = points[i]
			var t: float = (s - float(a[0])) / maxf(float(b[0]) - float(a[0]), 1.0)
			return Vector2i(roundi(lerpf(float(a[1]), float(b[1]), t)), roundi(lerpf(float(a[2]), float(b[2]), t)))

	return Vector2i.ZERO


# The quality bonus in percent a finished craft of `entry` rolls, in roll_range(skill); `pick` is (lo, hi) -> int, the server's roll. 0 for a
# row that does not roll.
static func quality_roll(entry: Dictionary, gives_count: int, skill: float, pick: Callable) -> int:
	if not rolls(entry, gives_count):
		return 0

	var span: Vector2i = roll_range(skill)
	return int(pick.call(span.x, span.y))


# What Deconstruct gives back for `recipe` (R-ITEM-DECONSTRUCT, Dave 11 Dec 2026: "you get back 100% of the materials that are in the actual
# item"): each input at its full count, but the ones used up in the making (smithing.json craft keep_back) and less the
# recipe's shaping waste (recipes.json waste, Dave 1 Jan 2027: the stone knapped off a stone tool is gone). A recipe's needs hold item numbers
# (recipe_table.gd); `id_of` is (number) -> id. [[number, count], ...]
static func take_apart(recipe: Dictionary, id_of: Callable) -> Array:
	var kept: Array = cfg().get("craft", {}).get("keep_back", [])
	var waste: Dictionary = {}
	var out: Array = []

	for part in recipe.get("waste", []):   # knapped or pecked away in the shaping (recipes.json waste; a stone knife's blade is a flake, not a stone)
		waste[int(part[0])] = int(waste.get(int(part[0]), 0)) + int(part[1])

	for need in recipe.get("needs", []):
		var count: int = int(need[1]) - int(waste.get(int(need[0]), 0))

		if not kept.has(str(id_of.call(int(need[0])))) and count > 0:
			out.append([int(need[0]), count])

	return out


# What a piece's quality bonus multiplies (damage, armour, durability, how slowly it dulls): 1.0 for a plain piece, 1.2 at +20 %.
static func qual_mult(item_inst: Dictionary) -> float:
	return 1.0 + float(item_inst.get("qual", 0)) / 100.0


# The instance a craft roll leaves: the bonus, with the maximum durability raised by it.
static func with_quality(entry: Dictionary, item_inst: Dictionary, percent: int) -> Dictionary:
	var out: Dictionary = item_inst.duplicate()
	out["qual"] = percent

	if int(entry.get("durability", 0)) > 0:
		out["max_d"] = int(round(float(item_inst.get("max_d", entry["durability"])) * qual_mult(out)))

	return out


# Extra weapon damage per craftsmanship level (s2.9 item 4: "+2" is two more damage).
static func damage_bonus(item_inst: Dictionary) -> float:
	return float(cfg().get("craft", {}).get("damage", 0)) * float(item_inst.get("craft", 0))
