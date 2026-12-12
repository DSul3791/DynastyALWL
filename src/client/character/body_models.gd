extends RefCounted

# The body models a player picks from in the character creator (Dave 17 Nov 2026: "remove the gender selection in the character creation and remove gender from character.
# we will simply provide various model meshes people can choose from"). A character stores only the id of its model. To offer another mesh, add a row here.
# Labels are plain letters with a short look note, never a gender (BM-1 in docs/CHARACTER_SYSTEM.md; D-TODO-3, 21 Nov 2026: "Body A" and "Body B" instead of "Body 2").

const DEFAULT := "body_1"
const DEFAULT_GLB := "res://assets/character/Humanoid/Dynasty_Base_Male.glb"
const DEFAULT_PARTS_GLB := "res://assets/character/Humanoid/Dynasty_Base_Male_Parts_Split.glb"
const TRAINERS := "res://assets/character/Trainers/"
const GHOSTS := "res://assets/character/Ghosts/"
const PLAYERS := "res://assets/character/Players/"

# id -> label (shown under a saved character's name; the creator's Archetype cards show no name, R-CHAR-CREATOR-PAGES), a short look note ("note", not shown), the body glb and the first-person arm parts glb. Each model's file holds every clip CLIP_MAP plays (or borrows them: "borrow", "borrow_all") (dynasty_body.gd), on the same 24 Mixamo bones.
# body_2: Dave's female player character (Playercharacter_Female_01.glb, 20 Nov 2026: "she should be the female selection now and be fully adjustable"). Her file
# (Dave's Dynasty_Female_Complete_Rigged_99_Actions_v2, 20 Nov 2026) holds 99 clips: her own 4 and body_1's set retargeted to her rig. Her first-person arms are still body_1's parts (no parts file for her yet).
# "hair_fit": how this body wears the hair styles (hair_models.gd), which are fitted to body_1's head: a hair point here = body_1 point * scale + offset, model space,
# metres, the skull above the ears box-fitted by tools/hair/body_fit.py. A body without one wears the hair as body_1 does.
# Player cultures (Dave 6 Dec 2026, R-CHAR-STYLES; cultures.gd): every player body names its "culture" (Humans when it names none). A body drawn from grey for the game
# to tint (Dave: "make them all gray so we can set their colors") names the grey its skin is painted in ("painted_skin"); the creator's skin colour then tints it by
# colour / that grey (dynasty_body.gd skin_tint). A body without one is painted in PAINTED_SKIN, Dave's warm skin, as Bodies A, B and C are.
const PAINTED_SKIN := Color(0.82, 0.62, 0.48)      # body_generator.gd make_genome's default skin = Dave's painted skin

const MODELS := {
	"body_1": {"label": "Body A", "note": "sturdy build", "glb": DEFAULT_GLB, "parts_glb": DEFAULT_PARTS_GLB, "culture": "humans"},
	"body_2": {"label": "Body B", "note": "slender build", "glb": "res://assets/character/Humanoid/Playercharacter_Female_01.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "humans",
		"hair_fit": {"scale": Vector3(0.9541, 0.9872, 1.0203), "offset": Vector3(-0.0002, 0.0217, -0.0303)},
		# Her spine sits 5 to 6 cm further back in her body than body_1's (her glb: Spine1 z -0.046 m, chest and waist depth centred near +0.01 m; body_1's
		# bones are at its middle), so a tunic hung on her bones stood inside her front and bared her midriff (Edda, 1 Dec 2026). Torso garments move forward this much.
		"worn_torso_forward": 0.055},
	# body_3: Dave's Slayer Steve (Mesh_PlayerCharacter_SlayerSteve_01.glb, 28 Nov 2026: "add this to our models"), 1.45 m, the same 24 bones. His file holds 18 clips:
	# "he has his own custom picked moves" and "or you can try to transplant the moves into him. they should be the same hooks". So he plays his own clips where the game
	# has a use for one ("clips": game name -> his clip, besides the ones named as in CLIP_MAP) and every other game clip is body_1's, carried onto his rig ("borrow",
	# dynasty_body.gd _transplant). Not yet played.
	"body_3": {"label": "Body C", "note": "short build", "retired": true, "glb": "res://assets/character/Humanoid/Mesh_PlayerCharacter_SlayerSteve_01.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "humans",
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
	# The culture bodies (Meshy, Dave 6 Dec 2026, R-CHAR-STYLES; /mnt/project-files/characters/MODEL_BRIEF.md): drawn from grey for the game to tint ("painted_skin",
	# tools/character/untint_mask.py), their undergarments and eyes left untinted ("untinted_mask"). Each was re-rested onto Body A's skeleton, so Body A's clips play on it:
	# it plays every clip from body_1 ("borrow", "borrow_all": the Idle and Walking in its file were only a rig check, their hips at Body A's height). The goblins'
	# hair fit is measured above their tall ears (tools/hair/body_fit.py --ears). Not yet played.
	"hum_m_broad": {"label": "Body D", "note": "broad, muscular man, 1.81 m", "glb": PLAYERS + "hum_m_broad.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "humans", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.588, 0.596, 0.592), "untinted_mask": PLAYERS + "masks/hum_m_broad_untinted.png",
		"hair_fit": {"scale": Vector3(1.1479, 1.1322, 1.1165), "offset": Vector3(-0.0044, -0.1216, 0.0497)}},
	"hum_m_lean": {"label": "Body E", "note": "tall, lean man, 1.88 m", "glb": PLAYERS + "hum_m_lean.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "humans", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.631, 0.631, 0.620), "untinted_mask": PLAYERS + "masks/hum_m_lean_untinted.png",
		"hair_fit": {"scale": Vector3(1.0489, 1.0177, 0.9864), "offset": Vector3(0.0020, 0.1387, 0.0225)}},
	"hum_f_strong": {"label": "Body F", "note": "strong, athletic woman, 1.69 m", "glb": PLAYERS + "hum_f_strong.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "humans", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.588, 0.596, 0.592), "untinted_mask": PLAYERS + "masks/hum_f_strong_untinted.png",
		"hair_fit": {"scale": Vector3(1.0518, 1.0405, 1.0292), "offset": Vector3(-0.0040, -0.0650, 0.0368)}},
	"hum_f_slender": {"label": "Body G", "note": "tall, slender woman, 1.75 m", "glb": PLAYERS + "hum_f_slender.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "humans", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.678, 0.678, 0.678), "untinted_mask": PLAYERS + "masks/hum_f_slender_untinted.png",
		"hair_fit": {"scale": Vector3(1.0587, 1.0624, 1.0661), "offset": Vector3(-0.0023, -0.0444, 0.0432)}},
	"gob_m_wiry": {"label": "Body H", "note": "wiry goblin man, 1.10 m", "glb": PLAYERS + "gob_m_wiry.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "goblins", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.580, 0.588, 0.588), "untinted_mask": PLAYERS + "masks/gob_m_wiry_untinted.png",
		"hair_fit": {"scale": Vector3(0.8390, 0.8226, 0.8062), "offset": Vector3(-0.0007, -0.2921, 0.0384)}},
	"gob_m_stocky": {"label": "Body I", "note": "stocky goblin man, 1.05 m", "glb": PLAYERS + "gob_m_stocky.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "goblins", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.541, 0.545, 0.541), "untinted_mask": PLAYERS + "masks/gob_m_stocky_untinted.png",
		"hair_fit": {"scale": Vector3(1.0664, 1.0059, 0.9455), "offset": Vector3(0.0001, -0.6506, 0.0151)}},
	"gob_f_slight": {"label": "Body J", "note": "slight goblin woman, 1.05 m", "glb": PLAYERS + "gob_f_slight.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "goblins", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.569, 0.573, 0.580), "untinted_mask": PLAYERS + "masks/gob_f_slight_untinted.png",
		"hair_fit": {"scale": Vector3(0.7772, 0.7860, 0.7947), "offset": Vector3(-0.0034, -0.2861, 0.0252)}},
	"gob_f_sturdy": {"label": "Body K", "note": "sturdy goblin woman, 1.08 m", "glb": PLAYERS + "gob_f_sturdy.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "goblins", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.533, 0.541, 0.537), "untinted_mask": PLAYERS + "masks/gob_f_sturdy_untinted.png",
		"hair_fit": {"scale": Vector3(0.8421, 0.8492, 0.8563), "offset": Vector3(-0.0031, -0.3438, 0.0288)}},
	# Stage 2 culture bodies (Dave 8 Dec 2026: "dwarfs elves and half orcs... put into the player selection screen"; /mnt/project-files/characters/stage2/), made
	# and re-rested as the stage 1 bodies above; hair fit measured with --ears for the elves and half-orcs. Not yet played.
	"elf_m_lithe": {"label": "Body L", "note": "lithe elf man, 1.84 m", "glb": PLAYERS + "elf_m_lithe.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "elves", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.635, 0.639, 0.635), "untinted_mask": PLAYERS + "masks/elf_m_lithe_untinted.png",
		"hair_fit": {"scale": Vector3(1.0757, 1.0958, 1.1159), "offset": Vector3(-0.0031, -0.0178, 0.0409)}},
	"elf_f_lithe": {"label": "Body M", "note": "lithe elf woman, 1.76 m", "glb": PLAYERS + "elf_f_lithe.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "elves", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.620, 0.620, 0.608), "untinted_mask": PLAYERS + "masks/elf_f_lithe_untinted.png",
		"hair_fit": {"scale": Vector3(1.0144, 1.0005, 0.9867), "offset": Vector3(-0.0020, 0.0768, 0.0211)}},
	"dwa_m_stout": {"label": "Body N", "note": "stout dwarf man, 1.37 m", "glb": PLAYERS + "dwa_m_stout.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "dwarves", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.561, 0.557, 0.541), "untinted_mask": PLAYERS + "masks/dwa_m_stout_untinted.png",
		"hair_fit": {"scale": Vector3(1.0875, 1.0937, 1.1000), "offset": Vector3(0.0000, -0.4977, 0.0557)}},
	"dwa_f_stout": {"label": "Body O", "note": "stout dwarf woman, 1.32 m", "glb": PLAYERS + "dwa_f_stout.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "dwarves", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.596, 0.596, 0.580), "untinted_mask": PLAYERS + "masks/dwa_f_stout_untinted.png",
		"hair_fit": {"scale": Vector3(1.0767, 1.0150, 0.9534), "offset": Vector3(-0.0021, -0.4124, 0.0335)}},
	"orc_m_brute": {"label": "Body P", "note": "big half-orc man, 1.97 m", "glb": PLAYERS + "orc_m_brute.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "half_orcs", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.557, 0.565, 0.561), "untinted_mask": PLAYERS + "masks/orc_m_brute_untinted.png",
		"hair_fit": {"scale": Vector3(1.1854, 1.1753, 1.1651), "offset": Vector3(-0.0054, -0.0379, 0.0354)}},
	"orc_f_strong": {"label": "Body Q", "note": "strong half-orc woman, 1.82 m", "glb": PLAYERS + "orc_f_strong.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "half_orcs", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.561, 0.565, 0.573), "untinted_mask": PLAYERS + "masks/orc_f_strong_untinted.png",
		"hair_fit": {"scale": Vector3(1.1240, 1.1267, 1.1293), "offset": Vector3(-0.0051, -0.0845, 0.0512)}},
	# Stage 3 culture bodies (Dave 11 Dec 2026: "2 male, 2 female, 2 neutral" for every culture, "much more realistic"; /mnt/project-files/characters/stage3/):
	# about 30k triangles and 2k textures, made and re-rested as the bodies above. Not yet played.
	"elf_f_athletic": {"label": "Body R", "note": "athletic elf woman, 1.71 m", "glb": PLAYERS + "elf_f_athletic.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "elves", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.635, 0.631, 0.624), "untinted_mask": PLAYERS + "masks/elf_f_athletic_untinted.png",
		"hair_fit": {"scale": Vector3(1.0427, 1.0420, 1.0414), "offset": Vector3(0.0013, -0.0546, 0.0208)}},
	"elf_m_tall": {"label": "Body S", "note": "tall elf man, 1.88 m", "glb": PLAYERS + "elf_m_tall.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "elves", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.620, 0.600, 0.580), "untinted_mask": PLAYERS + "masks/elf_m_tall_untinted.png",
		"hair_fit": {"scale": Vector3(1.0310, 1.0096, 0.9883), "offset": Vector3(-0.0053, 0.1581, 0.0250)}},
	"elf_n_slender": {"label": "Body T", "note": "slender elf neutral, 1.80 m", "glb": PLAYERS + "elf_n_slender.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "elves", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.675, 0.675, 0.663), "untinted_mask": PLAYERS + "masks/elf_n_slender_untinted.png",
		"hair_fit": {"scale": Vector3(1.0253, 1.0255, 1.0257), "offset": Vector3(-0.0025, 0.0579, 0.0190)}},
	"elf_n_wiry": {"label": "Body U", "note": "wiry elf neutral, 1.76 m", "glb": PLAYERS + "elf_n_wiry.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "elves", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.635, 0.635, 0.631), "untinted_mask": PLAYERS + "masks/elf_n_wiry_untinted.png",
		"hair_fit": {"scale": Vector3(1.0625, 1.0752, 1.0880), "offset": Vector3(-0.0039, -0.0707, 0.0486)}},
	"dwa_f_sturdy": {"label": "Body V", "note": "sturdy dwarf woman, 1.34 m", "glb": PLAYERS + "dwa_f_sturdy.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "dwarves", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.627, 0.631, 0.616), "untinted_mask": PLAYERS + "masks/dwa_f_sturdy_untinted.png",
		"hair_fit": {"scale": Vector3(1.0115, 1.0064, 1.0013), "offset": Vector3(-0.0018, -0.3683, 0.0312)}},
	"dwa_m_broad": {"label": "Body W", "note": "broad dwarf man, 1.42 m", "glb": PLAYERS + "dwa_m_broad.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "dwarves", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.663, 0.651, 0.624), "untinted_mask": PLAYERS + "masks/dwa_m_broad_untinted.png",
		"hair_fit": {"scale": Vector3(1.1391, 1.1351, 1.1311), "offset": Vector3(-0.0001, -0.5129, 0.0643)}},
	"dwa_n_compact": {"label": "Body X", "note": "compact dwarf neutral, 1.33 m", "glb": PLAYERS + "dwa_n_compact.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "dwarves", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.651, 0.639, 0.620), "untinted_mask": PLAYERS + "masks/dwa_n_compact_untinted.png",
		"hair_fit": {"scale": Vector3(1.1997, 1.1613, 1.1230), "offset": Vector3(0.0008, -0.6463, 0.0338)}},
	"dwa_n_stocky": {"label": "Body Y", "note": "stocky dwarf neutral, 1.38 m", "glb": PLAYERS + "dwa_n_stocky.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "dwarves", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.655, 0.639, 0.624), "untinted_mask": PLAYERS + "masks/dwa_n_stocky_untinted.png",
		"hair_fit": {"scale": Vector3(1.0666, 1.0209, 0.9751), "offset": Vector3(0.0012, -0.3606, 0.0228)}},
	"orc_f_broad": {"label": "Body Z", "note": "broad half-orc woman, 1.80 m", "glb": PLAYERS + "orc_f_broad.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "half_orcs", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.647, 0.643, 0.635), "untinted_mask": PLAYERS + "masks/orc_f_broad_untinted.png",
		"hair_fit": {"scale": Vector3(1.0300, 1.0237, 1.0175), "offset": Vector3(-0.0046, 0.0600, 0.0551)}},
	"orc_m_lean": {"label": "Body AA", "note": "lean half-orc man, 1.90 m", "glb": PLAYERS + "orc_m_lean.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "half_orcs", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.612, 0.612, 0.596), "untinted_mask": PLAYERS + "masks/orc_m_lean_untinted.png",
		"hair_fit": {"scale": Vector3(1.0573, 1.0291, 1.0010), "offset": Vector3(0.0146, 0.1524, 0.0755)}},
	"orc_n_lean": {"label": "Body AB", "note": "lean half-orc neutral, 1.84 m", "glb": PLAYERS + "orc_n_lean.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "half_orcs", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.541, 0.541, 0.545), "untinted_mask": PLAYERS + "masks/orc_n_lean_untinted.png",
		"hair_fit": {"scale": Vector3(1.1054, 1.1092, 1.1130), "offset": Vector3(-0.0062, -0.0510, 0.0587)}},
	"orc_n_strong": {"label": "Body AC", "note": "strong half-orc neutral, 1.85 m", "glb": PLAYERS + "orc_n_strong.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "half_orcs", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.635, 0.635, 0.624), "untinted_mask": PLAYERS + "masks/orc_n_strong_untinted.png",
		"hair_fit": {"scale": Vector3(1.0949, 1.0713, 1.0478), "offset": Vector3(0.0006, 0.0318, 0.0381)}},
	"gob_n_lithe": {"label": "Body AD", "note": "lithe goblin neutral, 1.09 m", "glb": PLAYERS + "gob_n_lithe.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "goblins", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.604, 0.604, 0.592), "untinted_mask": PLAYERS + "masks/gob_n_lithe_untinted.png",
		"hair_fit": {"scale": Vector3(0.9472, 0.9217, 0.8962), "offset": Vector3(-0.0019, -0.4742, 0.0050)}},
	"gob_n_stout": {"label": "Body AE", "note": "stout goblin neutral, 1.06 m", "glb": PLAYERS + "gob_n_stout.glb", "parts_glb": DEFAULT_PARTS_GLB, "culture": "goblins", "borrow": "body_1", "borrow_all": true,
		"painted_skin": Color(0.580, 0.580, 0.576), "untinted_mask": PLAYERS + "masks/gob_n_stout_untinted.png",
		"hair_fit": {"scale": Vector3(1.0585, 1.0383, 1.0181), "offset": Vector3(0.0011, -0.7063, 0.0118)}},
	# The trainers' own bodies (Dave 5 Dec 2026: "use Meshy to create models for Their bodies as well"; /mnt/project-files/trainers/CAST.md), worn only by
	# that NPC (npcs.json "body"), never offered in the creator ("npc"). Each is clothed and haired in its own mesh ("own_clothes", "own_hair": no outfit,
	# no hair style, no body sliders) and plays body_1's clips ("borrow"). Until its file is imported it wears its "stand_in" body, dressed as before.
	"trainer_cadoc": {"label": "Cadoc", "glb": TRAINERS + "cadoc.glb", "stand_in": "body_1", "npc": true, "borrow": "body_1", "own_hair": true, "own_clothes": true},
	"trainer_tobin": {"label": "Tobin", "glb": TRAINERS + "tobin.glb", "stand_in": "body_1", "npc": true, "borrow": "body_1", "own_hair": true, "own_clothes": true},
	"trainer_marga": {"label": "Marga", "glb": TRAINERS + "marga.glb", "stand_in": "body_1", "npc": true, "borrow": "body_1", "own_hair": true, "own_clothes": true},
	"trainer_durgrim": {"label": "Durgrim", "glb": TRAINERS + "durgrim.glb", "stand_in": "body_3", "npc": true, "borrow": "body_1", "own_hair": true, "own_clothes": true},
	"trainer_kesska": {"label": "Kesska", "glb": TRAINERS + "kesska.glb", "stand_in": "body_2", "npc": true, "borrow": "body_1", "own_hair": true, "own_clothes": true},
	"trainer_ithren": {"label": "Ithren", "glb": TRAINERS + "ithren.glb", "stand_in": "body_1", "npc": true, "borrow": "body_1", "own_hair": true, "own_clothes": true},
	"trainer_wren": {"label": "Wren", "glb": TRAINERS + "wren.glb", "stand_in": "body_2", "npc": true, "borrow": "body_1", "own_hair": true, "own_clothes": true},
	# The ruin ghosts' own bodies (Dave 6 Dec 2026: "Make at least two female and two male ghosts models"), worn by a ghost by its story
	# (data/npcs/ruins.json "body", sized there by "height" and "width"), drawn cold blue and see-through (npc_view.gd ghost_look). Until a file is imported
	# the ghost wears its stand-in body in the ghost outfit, as before.
	"ghost_f_young": {"label": "Ghost", "glb": GHOSTS + "ghost_f_young.glb", "stand_in": "body_2", "npc": true, "borrow": "body_1", "own_hair": true, "own_clothes": true},
	"ghost_f_noble": {"label": "Ghost", "glb": GHOSTS + "ghost_f_noble.glb", "stand_in": "body_2", "npc": true, "borrow": "body_1", "own_hair": true, "own_clothes": true},
	"ghost_m_monk": {"label": "Ghost", "glb": GHOSTS + "ghost_m_monk.glb", "stand_in": "body_1", "npc": true, "borrow": "body_1", "own_hair": true, "own_clothes": true},
	"ghost_m_gaunt": {"label": "Ghost", "glb": GHOSTS + "ghost_m_gaunt.glb", "stand_in": "body_1", "npc": true, "borrow": "body_1", "own_hair": true, "own_clothes": true},
}


# The culture this body belongs to (cultures.gd id).
static func culture(id: String) -> String:
	return str(MODELS.get(id, MODELS[DEFAULT]).get("culture", "humans"))


# The colour this body's skin is painted in: the creator's skin colour tints the texture by colour / this.
static func painted_skin(id: String) -> Color:
	return MODELS.get(id, MODELS[DEFAULT]).get("painted_skin", PAINTED_SKIN)


# True for a body drawn from grey for the game to tint (it names its "painted_skin").
static func grey_skin(id: String) -> bool:
	return MODELS.get(id, MODELS[DEFAULT]).has("painted_skin")


# The bodies a player can pick (the creator's cards): not the NPCs' own.
# A "retired" body (Slayer Steve, Dave 7 Dec 2026: "We should also remove SlayerSteve") is no longer offered, but a saved character still wears it (pickable).
static func ids() -> Array:
	return MODELS.keys().filter(func(id: Variant) -> bool: return not bool(MODELS[id].get("npc", false)) and not bool(MODELS[id].get("retired", false)))


static func has(id: String) -> bool:
	return MODELS.has(id)


# A body a player may wear (a saved character's): known and not an NPC's own.
static func pickable(id: String) -> bool:
	return MODELS.has(id) and not bool(MODELS[id].get("npc", false))


# The body worn while this one's file is not imported (an NPC's own body: its look before its model came), "" = the default.
static func stand_in(id: String) -> String:
	return str(MODELS.get(id, {}).get("stand_in", ""))


# True for a body clothed in its own mesh: no outfit is hung on it and no body sliders reshape it (the trainers' own bodies).
static func own_clothes(id: String) -> bool:
	return bool(MODELS.get(id, {}).get("own_clothes", false))


static func label(id: String) -> String:
	return str(MODELS.get(id, MODELS[DEFAULT])["label"])


# The game clip -> this model's own clip, where it differs from CLIP_MAP's (dynasty_body.gd): a clip name (CLIP_MAP's cut and timing kept) or a whole CLIP_MAP row.
static func clips(id: String) -> Dictionary:
	return MODELS.get(id, MODELS[DEFAULT]).get("clips", {})


# True for a body that plays only the borrowed model's clips, never its file's own (body_models row "borrow_all").
static func borrow_all(id: String) -> bool:
	return bool(MODELS.get(id, MODELS[DEFAULT]).get("borrow_all", false))


# The mask of what the skin colour leaves untinted on a grey body (white = as painted), "" = none.
static func untinted_mask(id: String) -> String:
	return str(MODELS.get(id, MODELS[DEFAULT]).get("untinted_mask", ""))


# The loincloth's own mask (QA #55): the untinted mask's cloth only, without the eyes (tools/character/untint_mask.py writes both). "" for a body without one.
static func cloth_mask(id: String) -> String:
	var path: String = untinted_mask(id)
	return path.replace("_untinted.png", "_cloth.png") if path != "" else ""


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
