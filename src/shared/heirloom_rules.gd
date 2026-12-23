# Heirloom finds (docs/TODO.md G5 slice 3; plan /mnt/project-files/fun-stuff/G5_SLICE3_PLAN.md): an existing tool, weapon or armour piece of
# a master's quality, found in a bear cave's old remains or now and then in an abandoned mine's old chest. No new item (R-ITEM-CATALOG).
# Its tier follows the place, by distance from the start camp (NpcCamp.tree_spot: the tree, else the fire, the only spot camp.json has since
# the 21 Dec vendor circle): copper near the town, bronze half way, iron far out.
# The piece and its quality come from the find's key, so every player sees the same find.
extends RefCounted

const NpcCamp := preload("res://src/shared/npc_camp.gd")

const TIER_M := [2500.0, 5500.0]   # copper inside the first, bronze inside the second, iron beyond (about the island levels' town, middle and far)
const KINDS := [
	["copper_axe", "copper_pickaxe", "copper_knife"],
	["bronze_axe", "bronze_pickaxe", "bronze_knife", "bronze_spear", "bronze_sword", "bronze_helm"],
	["iron_axe", "iron_pickaxe", "iron_knife", "iron_spear", "iron_sword", "iron_helm", "iron_mail_coif"],
]
const QUAL := Vector2i(60, 100)   # percent (R-ITEM-CRAFT-QUALITY); from 75 the name shows "Superb"


# The tier (0 copper, 1 bronze, 2 iron) of a find at x, z.
static func tier_at(x: float, z: float) -> int:
	var start: Vector2 = NpcCamp.tree_spot()
	var d: float = Vector2(x, z).distance_to(start) if start.is_finite() else 0.0   # no camp (tests): the town's tier
	return 0 if d < float(TIER_M[0]) else (1 if d < float(TIER_M[1]) else 2)


# The heirloom of find `key` in `tier`: [item id, quality percent].
static func pick(key: String, tier: int) -> Array:
	var kinds: Array = KINDS[clampi(tier, 0, KINDS.size() - 1)]
	var item: String = str(kinds[posmod(hash(key + "/heirloom"), kinds.size())])
	return [item, QUAL.x + posmod(hash(key + "/qual"), QUAL.y - QUAL.x + 1)]
