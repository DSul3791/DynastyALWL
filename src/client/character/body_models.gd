extends RefCounted

# The body models a player picks from in the character creator (Dave 17 Nov 2026: "remove the gender selection in the character creation and remove gender from character.
# we will simply provide various model meshes people can choose from"). A character stores only the id of its model. To offer another mesh, add a row here.
# Labels are plain letters with a short look note, never a gender (BM-1 in docs/CHARACTER_SYSTEM.md; D-TODO-3, 21 Nov 2026: "Body A" and "Body B" instead of "Body 2").

const DEFAULT := "body_1"
const DEFAULT_GLB := "res://assets/character/Humanoid/Dynasty_Base_Male.glb"
const DEFAULT_PARTS_GLB := "res://assets/character/Humanoid/Dynasty_Base_Male_Parts_Split.glb"

# id -> label (shown under a saved character's name; the creator's Archetype cards show no name, R-CHAR-CREATOR-PAGES), a short look note ("note", not shown), the body glb and the first-person arm parts glb. Each model's file holds every clip CLIP_MAP plays (dynasty_body.gd), on the same 24 Mixamo bones.
# body_2: Dave's female player character (Playercharacter_Female_01.glb, 20 Nov 2026: "she should be the female selection now and be fully adjustable"). Her file
# (Dave's Dynasty_Female_Complete_Rigged_99_Actions_v2, 20 Nov 2026) holds 99 clips: her own 4 and body_1's set retargeted to her rig. Her first-person arms are still body_1's parts (no parts file for her yet).
# "hair_fit": how this body wears the hair styles (hair_models.gd), which are fitted to body_1's head: a hair point here = body_1 point * scale + offset, model space,
# metres, the skull above the ears box-fitted by tools/hair/body_fit.py. A body without one wears the hair as body_1 does.
const MODELS := {
	"body_1": {"label": "Body A", "note": "sturdy build", "glb": DEFAULT_GLB, "parts_glb": DEFAULT_PARTS_GLB},
	"body_2": {"label": "Body B", "note": "slender build", "glb": "res://assets/character/Humanoid/Playercharacter_Female_01.glb", "parts_glb": DEFAULT_PARTS_GLB,
		"hair_fit": {"scale": Vector3(0.9541, 0.9872, 1.0203), "offset": Vector3(-0.0002, 0.0217, -0.0303)},
		# Her spine sits 5 to 6 cm further back in her body than body_1's (her glb: Spine1 z -0.046 m, chest and waist depth centred near +0.01 m; body_1's
		# bones are at its middle), so a tunic hung on her bones stood inside her front and bared her midriff (Edda, 1 Dec 2026). Torso garments move forward this much.
		"worn_torso_forward": 0.055},
	# body_3: Dave's Slayer Steve (Mesh_PlayerCharacter_SlayerSteve_01.glb, 28 Nov 2026: "add this to our models"), 1.45 m, the same 24 bones. His file holds 18 clips:
	# "he has his own custom picked moves" and "or you can try to transplant the moves into him. they should be the same hooks". So he plays his own clips where the game
	# has a use for one ("clips": game name -> his clip, besides the ones named as in CLIP_MAP) and every other game clip is body_1's, carried onto his rig ("borrow",
	# dynasty_body.gd _transplant). Not yet played.
	"body_3": {"label": "Body C", "note": "short build", "glb": "res://assets/character/Humanoid/Mesh_PlayerCharacter_SlayerSteve_01.glb", "parts_glb": DEFAULT_PARTS_GLB,
		# His own moves, cut where his file shows them (read offline from his glb, 29 Nov 2026): Regular_Jump's feet leave the ground at 0.45 to 0.55 s
		# (hips still near standing, so the game's own rise is not doubled) and come back down into the squat and up at 1.05 to 1.65 s; Fall2 is his air pose;
		# Crawl_Backward_inplace is his own backward crawl (not reversed); Right_Hand_Sword_Slash's blade is fastest at 0.55 s (the impact).
		"clips": {"idle": "Idle_9", "carry_idle": "Idle_9",
			"jump": ["Regular_Jump", 0.45, 0.55, false, 1.0], "fall": ["Fall2", 0.0, -1.0, true, 1.0], "land": ["Regular_Jump", 1.05, 1.65, false, 1.0],
			"crawl_back": ["Crawl_Backward_inplace", 0.0, -1.0, true, 1.0],
			"swing": ["Right_Hand_Sword_Slash", 0.0, 1.4, false, 1.0, [0.55, 0.7, 0.37]], "swing_fp": ["Right_Hand_Sword_Slash", 0.0, 1.4, false, 1.0, [0.55, 0.95, 0.5]]},
		"borrow": "body_1",
		# Dave 29 Nov 2026: "recolor him anything else. like as brown and black as possible": his painted colours (tools/character/recolor_brown.py), skin and face kept.
		"albedo": "res://assets/character/Humanoid/Mesh_PlayerCharacter_SlayerSteve_01_brown.png",
		# His spiky hair is sculpted into his own mesh, so a worn style perched on it or ballooned over it (laptop pictures of #2111, 1 Dec 2026): he keeps his own
		# hair and wears no style (coordinator's call). A saved style on him still loads and is kept in the code; it just does not show on him.
		"own_hair": true,
		"hair_fit": {"scale": Vector3(1.1498, 1.1539, 1.1580), "offset": Vector3(0.0008, -0.5117, -0.0338)}},
}


static func ids() -> Array:
	return MODELS.keys()


static func has(id: String) -> bool:
	return MODELS.has(id)


static func label(id: String) -> String:
	return str(MODELS.get(id, MODELS[DEFAULT])["label"])


# The game clip -> this model's own clip, where it differs from CLIP_MAP's (dynasty_body.gd): a clip name (CLIP_MAP's cut and timing kept) or a whole CLIP_MAP row.
static func clips(id: String) -> Dictionary:
	return MODELS.get(id, MODELS[DEFAULT]).get("clips", {})


# The model whose clips fill in the game clips this model's file lacks ("" = none: a missing one is left out).
static func borrow(id: String) -> String:
	return str(MODELS.get(id, MODELS[DEFAULT]).get("borrow", ""))


# A base-colour texture worn instead of the one painted in the glb ("" = as painted).
static func albedo(id: String) -> String:
	return str(MODELS.get(id, MODELS[DEFAULT]).get("albedo", ""))


static func glb(id: String) -> String:
	return str(MODELS.get(id, MODELS[DEFAULT])["glb"])


# True for a body whose hair is part of its own mesh: it wears no hair style (hair_models.gd).
static func own_hair(id: String) -> bool:
	return bool(MODELS.get(id, MODELS[DEFAULT]).get("own_hair", false))


# How far forward (metres) the torso garments (worn "chest" and "hips" frames, dynasty_body.gd _worn_frames) hang from this body's spine; 0 for body_1.
static func worn_torso_forward(id: String) -> float:
	return float(MODELS.get(id, MODELS[DEFAULT]).get("worn_torso_forward", 0.0))


# This body's hair fit as a model-space transform (the identity for body_1).
static func hair_fit(id: String) -> Transform3D:
	var fit: Dictionary = MODELS.get(id, MODELS[DEFAULT]).get("hair_fit", {})
	return Transform3D(Basis.from_scale(fit.get("scale", Vector3.ONE)), fit.get("offset", Vector3.ZERO))
