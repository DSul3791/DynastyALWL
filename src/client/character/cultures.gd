extends RefCounted

# The player cultures (Dave 6 Dec 2026, R-CHAR-STYLES: "We don't call them races we call them Cultures"): Humans, Elves, Dwarves, Half-Orcs and Goblins.
# A body model (body_models.gd "culture") belongs to one culture; the creator's Pick your Archetype page shows the bodies grouped under their culture, and the
# skin colour offers that culture's presets ("preset some simple colours that look right"). Looks only: no culture changes any game number (traits are an open
# question for Dave, docs/design/categories/PLAYER_CHARACTERS.md). Names: Dave 6 Dec 2026, "Make up Names that start with the same letter", then "sounds good for now";
# each was web-checked against other games (Dave: "we do not want to plegerize"). The ids stay plain words: they are saved nowhere yet, but keep them as they are.
# A culture with no player body yet is not shown.

const DEFAULT := "humans"

# id -> label and skin presets (the creator's colour dice draw from these; the colour picker still takes any colour). Order is the order on the page.
const CULTURES := {
	"humans": {"label": "Hollvar", "skins": [Color(0.93, 0.78, 0.66), Color(0.85, 0.66, 0.52), Color(0.72, 0.52, 0.38), Color(0.55, 0.38, 0.27), Color(0.42, 0.28, 0.2), Color(0.32, 0.21, 0.15)]},
	"elves": {"label": "Eluvane", "skins": [Color(0.95, 0.87, 0.8), Color(0.88, 0.78, 0.7), Color(0.86, 0.84, 0.8), Color(0.74, 0.6, 0.5), Color(0.58, 0.45, 0.36), Color(0.44, 0.35, 0.31)]},
	"dwarves": {"label": "Durhalm", "skins": [Color(0.91, 0.72, 0.6), Color(0.84, 0.6, 0.47), Color(0.72, 0.5, 0.38), Color(0.58, 0.4, 0.3), Color(0.42, 0.29, 0.21)]},
	"half_orcs": {"label": "Ombrakk", "skins": [Color(0.56, 0.62, 0.46), Color(0.46, 0.54, 0.36), Color(0.62, 0.6, 0.55), Color(0.52, 0.46, 0.36), Color(0.7, 0.6, 0.48), Color(0.38, 0.44, 0.32)]},
	"goblins": {"label": "Grisklings", "skins": [Color(0.46, 0.58, 0.31), Color(0.56, 0.6, 0.33), Color(0.38, 0.48, 0.28), Color(0.62, 0.55, 0.36), Color(0.5, 0.53, 0.45), Color(0.34, 0.4, 0.3)]},
}


static func ids() -> Array:
	return CULTURES.keys()


static func has(id: String) -> bool:
	return CULTURES.has(id)


static func label(id: String) -> String:
	return str(CULTURES.get(id, CULTURES[DEFAULT])["label"])


static func skins(id: String) -> Array:
	return CULTURES.get(id, CULTURES[DEFAULT])["skins"]


# True when a colour is one of this culture's presets (to within a byte, as a share code carries it).
static func is_preset(id: String, colour: Color) -> bool:
	for c in skins(id):
		if absf(c.r - colour.r) < 0.004 and absf(c.g - colour.g) < 0.004 and absf(c.b - colour.b) < 0.004:
			return true

	return false
