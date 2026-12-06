# Player characters designs

The bodies players pick and shape in the character creator: cultures, base bodies, heads, hair, colours.

Category design document (Dave, 5 Dec 2026; R-TEAM-CATEGORY-DOCS). Add each new thought of Dave's in his words with its date, and each decision with its date; newer lines win. A ruling also goes to `docs/RULINGS.md` by its procedure. Index: [Category design documents](INDEX.md). How the bodies are built today: [CHARACTER_SYSTEM.md](../../CHARACTER_SYSTEM.md), [DYNASTY_BODY.md](../../DYNASTY_BODY.md).

## Dave's thoughts
- 4 Dec 2026: "Right now, our player character models are just placeholders. We need to come up with a plan for how we're going to offer different character styles to the players. Clearly, we need to offer a male and a female, but I think we should offer variations as base models. So we could have [a] muscular looking guy, short, skinny guy, tall, skinny guy, all with different features, interchangeable faces, or heads, interchangeable body parts, like a build your own. And then we can have the same for the females. I don't know if we should offer different fantasy races like you could play a goblin or you could play an orc or an elf or a dwarf. I think we should do that. We could do the old-fashioned DND half elf, or half orc. Half dragon. Etc have a look at what all our other video games do and let's discuss it." (Voice-typed; "child muscular" read as "muscular".)
- 6 Dec 2026, on the three options in the plan: "1 and 2 yes. 3 drop the dragon people"
- 6 Dec 2026, 3:34 PM Halifax: "We don't call them races we call them Cultures. We need names for cultures of the Humands, The Elves, The Dwarves, The Half/Orcs and the Goblins. We should have playable Male and female Goblin options too. probably a few of each. make them all gray so we can set their colors however that works best. preset some simple colours that look right and allow people to be able to modify arms, legs, torso, builds by about 20% just to allow variance. Feel free to invent a few hair does. I would love to see a short and long Mohawk and a few other hairstyles people love. Make Mens, Womens and unisex. anyone can use any hairstyle. No limits."

## Decisions
- 6 Dec 2026 (R-CHAR-STYLES): they are **cultures**, never races: Humans, Elves, Dwarves, Half-Orcs, Goblins. Each has several male and female base bodies, goblins too. Skin drawn from grey and tinted by the game, with a few preset colours per culture. Arms, legs, torso and build reach about 20 percent either way (thread's reading).
- 6 Dec 2026 (R-CHAR-HAIR-STYLES): new hair styles, men's, women's and unisex, a short and a long mohawk among them; any style on any body.
- 6 Dec 2026: option 1 (more human base bodies for men and women on the one 24-bone skeleton, today's sliders, hair and colours) and option 2 (people-shaped cultures) are approved. No dragon people (half-dragon, dragonborn). Option 3's other part, swappable arms, legs and torsos, was not approved; swappable heads stay a later stage.
- Stages (thread's plan, the coordinator's to change): 1. four new Meshy human bodies (two men, two women: muscular, tall and lean), each borrowing Body A's clips (`body_models.gd` "borrow"); 2. one culture at human height (Elves or Half-Orcs); 3. Dwarves, which makes short bodies right in play (server capsule and eye height, stride, worn gear, held items), Goblins after; hair styles alongside; 4. swappable heads once stage 2 shows how Meshy heads match.
- Built (code, not yet played): `src/client/character/cultures.gd` lists the cultures with skin presets (named as below); each player body names its culture in `body_models.gd`; the Archetype page groups the cards under culture headings; the skin dice draws the culture's presets and picking a card of another culture starts on its first preset; a grey body names its `painted_skin` and is tinted by colour / grey; arms, legs and torso run 0.8 to 1.2 and build its full shape (`creator_logic.gd` WIDE), older share codes carried over (body_generator.gd RESCALED_V6, code version 6).
- Stage 1 models (6 Dec 2026, Meshy, 314 credits): 8 bodies made, 7 in play (hum_m_broad left out until its shaped mesh loads every time) (`assets/character/Players/`: hum_m_broad, hum_m_lean, hum_f_strong, hum_f_slender, gob_m_wiry, gob_m_stocky, gob_f_slight, gob_f_sturdy) and 6 hair styles (short and long mohawk, long loose, single braid, top knot, undercut). Each body is a `body_models.gd` row with its culture, painted grey, untinted mask (undergarments and eyes, `tools/character/untint_mask.py`) and hair fit (goblins measured above their ears, `body_fit.py --ears`); all play Body A's clips. Known gaps: goblins see from the same eye height and have the same 1.8 m body on the server as everyone else (later stage); clothes on goblins, long hair over their ears, and goblins sitting, crawling or lying down (hip drops are fixed centimetres) are unchecked until play.
- Each new body is a row in `src/client/character/body_models.gd` with its `hair_fit`, a worn-frame check and pictures on Lane A; models under the triangle cap with 1k or 2k textures so Low still runs on a GTX 1050.

## Standing rulings
Each line is in [RULINGS.md](../../RULINGS.md); search it for the key.
- R-CHAR-STYLES
- R-CHAR-HAIR-STYLES
- R-CHAR-CREATOR-PAGES
- R-CHAR-HAIR-FIT
- R-CHAR-UPGRADE-OLD

## Open questions
- Cultures as looks only, or with small traits (none may lock a skill, R-SKILLS-OPEN)? Until Dave says, looks only.
- How many base bodies per sex (plan: two new each, three per sex with today's).
- Male or female labels on the Archetype cards (R-CHAR-CREATOR-PAGES: no names on the cards; 17 Nov 2026: no gender selection, only bodies to pick). The culture headings over the groups are the coordinator's call (6 Dec 2026).
- Does a short or tall culture play differently (smaller target, reach, carry), or looks only?
- Meshy credits for the new bodies (spending stopped 4 Dec; one rigged character each).

### Culture names
Dave 6 Dec 2026: "Make sure none of these match or are too similar to any other games out there. we do not want to plegerize." then "Make up Names that start with the same letter Like Humans start with an H for half orcs use O Goblins G etc", and on the list below "sounds good for now". Each was searched on the web (6 Dec 2026) and found in no game or setting; it was not a trademark search.
| Culture | Name | Spare |
|---|---|---|
| Humans | Hollvar | |
| Elves | Eluvane | Esmerin |
| Dwarves | Durhalm | Delkarr (Durhalm is a little like the small indie game "Dornhald") |
| Half-Orcs | Ombrakk | Ondrakar |
| Goblins | Grisklings | |
Dropped earlier as used or too close: Hearthfolk, Sylvaren (Guild Wars 2 Sylvari), Tuskborn, Skrattlings, Quellari (Warcraft Quel'dorei), Velunari, Gharrun, Gnarrets (Warhammer Gnoblars), Skivvin (RuneScape Skoblins), Hethrin. Ragtooth stays a goblin clan name (the NPC camp), not the culture.

## To pull in
- Survey of other games and the cost table: `/mnt/project-files/characters/CHARACTER_STYLES_PLAN.md` (project files).
- Body notes still in `docs/CHARACTER_SYSTEM.md`, `docs/DYNASTY_BODY.md` and `CHARACTER_DESIGN_VISION.md`.
