extends RefCounted

# One sort rule for the pack and every store (QA #190 "could we sort by spoil timer?", QA #191 "could we sort inventories of workbenches by
# weight?"): the pack's sort menu (pack_grid.gd) orders the pack grid with key(), and Sort both (server_items.gd _sort_slots) orders the pack
# and the open chest or station store with the same key() (a fire's store is not sorted). A bag counts as one stack that never spoils. The modes are the menu's rows, in order; the client sends the index.

const CarryRules := preload("res://src/shared/carry_rules.gd")
const MODES := ["Unsorted (picked up order)", "Name", "Weight (ascending)", "Weight (descending)", "Value (ascending)", "Value (descending)", "Spoils first"]
const UNSORTED := 0
const SPOILS_FIRST := 6


# The order key of a stack (smaller first) in sort `mode`. `wear` is the slot's wear, which is a food stack's age (item_table freshness).
# Spoils first: the fewest age units left first; a stack that never spoils goes after all food. Unsorted (the picked-up order, which only the
# client knows) and an unknown mode sort by name.
static func key(mode: int, table, number: int, count: int, wear: int, carry_cfg: Dictionary) -> Variant:
	match mode:
		2:
			return CarryRules.weight_of(table.id_of(number), carry_cfg) * float(count)
		3:
			return -CarryRules.weight_of(table.id_of(number), carry_cfg) * float(count)
		4:
			return float(table.value_of(number) * count)
		5:
			return -float(table.value_of(number) * count)
		SPOILS_FIRST:
			var life: int = table.shelf_units(number)
			return float(life - wear) if life > 0 else INF

	return table.name_of(number).to_lower()
