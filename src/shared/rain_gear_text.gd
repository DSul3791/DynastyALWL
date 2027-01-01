extends RefCounted

# Rain gear text (QA #196, plan /mnt/project-files/design/RAIN_OUTFIT_PLAN.md): the cloaks and the coat shed rain (items.json rain_shed, the
# share the best body piece keeps off; server_items.gd rain_shed and _update_soak), but no text told the player. The item tooltip and the
# craft card both show it from here, so the two never differ.


# The share of rain a piece keeps off, in whole percent; 0 when it sheds none.
static func shed_percent(entry: Dictionary) -> int:
	return int(round(clampf(float(entry.get("rain_shed", 0.0)), 0.0, 1.0) * 100.0))


# The tooltip sentence, with a leading space to follow the warmth sentence; "" when the piece sheds no rain.
static func shed_line(entry: Dictionary) -> String:
	var pct: int = shed_percent(entry)
	return " Sheds %d%% of the rain." % pct if pct > 0 else ""
