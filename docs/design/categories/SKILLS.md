# Skills designs

Skills, training, attributes and fitness.

Category design document (Dave, 5 Dec 2026; R-TEAM-CATEGORY-DOCS). Add each new thought of Dave's in his words with its date, and each decision with its date; newer lines win. A ruling also goes to `docs/RULINGS.md` by its procedure. Index: [Category design documents](INDEX.md).

## Dave's thoughts
- 5 Dec 2026, 2:08 PM Halifax: "trainers all skills will fall under certain trainer types like a weapons trainer or weapons master etc. all weapons could fall under that . Hunting training might be a thing from a Hunter Trainer or Master Hunter. a Chef Trainer, Master chef, fishing Trainer, Master Fisherman and every level in between also."
- 5 Dec 2026, 2:12 PM: "wouldnt digger fall under mining"
- 5 Dec 2026, 2:12 PM: "Yes we need cooking skills and Archery skills will fall under weapons"
- 5 Dec 2026, 2:17 PM Halifax, answering four questions: "1 yes" (the trainer plan)

## Decisions
- 5 Dec 2026 (Dave): every skill falls under a trainer type (weapons, hunting, chef, fishing and so on), with ranks from trainer to master and every level between.
- 5 Dec 2026 (Dave, R-SKILLS): a Cooking skill and an Archery skill are added; Archery falls under weapons (Fighting family, weapons trainers). Built 5 Dec 2026 (section below): Archery in the Weapons row, Cooking in the Chef row.
- 5 Dec 2026 (Dave): digging falls under mining: one Mining trainer covers digging and mining.
- 5 Dec 2026 (Dave, R-SKILLS-TRAINERS): the types and ranks below; Edda is the first Weapons Trainer and Hob the first Craftsman. Built: [Skill training](../SKILL_TRAINING.md), "Trainer types".
- 5 Dec 2026 (Dave, R-SKILLS-TRAINERS): "Create a new character background with a name and stats/attributes for each Trainer. For now lets pretend they are all in the same Caravan with Hobb and Edda." Every type now has a Trainer-rank trainer in the caravan: Cadoc (Hunter), Tobin (Fishing), Marga (Chef), Durgrim (Miner), Kesska (Forager), Ithren (Woodsman), Wren (Athletics), with Edda (Weapons) and Hob (Craftsman). Who they are: [Characters](CHARACTERS.md).
- 5 Dec 2026 (Dave, R-SKILLS-ATHLETICS): Athleticism gains from anything physical. Built: effort seconds of walking, running, swimming, crawling, tool work, carrying and pulling, plus picking, crafting by hand, dressing a carcass, each finished building piece and each jump (`skills.json` system `athletics`); a jump also practises Jumping. Rates are the thread's picks, open to his change.
- 6 Dec 2026 (Dave, R-PLAYER-SWIM-REST): a Swimming skill under Athleticism, raised by time in deep water (swimming, floating and treading all count, `skills.json` system `swimming`); it sets the swim pace (`movement.json` swim). Wren's Athletics row teaches it. Rates and paces are the thread's picks, open to his change.

## Standing rulings
Each line is in [RULINGS.md](../../RULINGS.md); search it for the key.
- R-SKILLS
- R-SKILLS-OPEN
- R-SKILL-STEALTH
- R-SKILLS-TRAINERS
- R-SKILLS-ATHLETICS
- R-FITNESS
- R-HUD-SKILL-UP

## Open questions
1. General skills (Gathering, Woodwork, Stonework, Earthwork, Athleticism, Trades) have no trainer and rise by use, opening as the skills under them are trained (thread's pick, 5 Dec 2026): training a skill lifts its whole family, so one Gathering lesson would otherwise skip the Fishing and Hunter trainers.
2. Who the Expert and Master trainers are, and where they live (the caravan's trainers could rise to them, or new masters come with the town).

## Trainer types (Dave yes 5 Dec 2026; first step built)
How it fits the standing rules (R-SKILLS, [Skill training](../SKILL_TRAINING.md)): skills run 1 to 100 in four classes, Basic 1-24, Advanced 25-49, Expert 50-74, Master 75-100. Use alone reaches 24; you must reach 24, 49 or 74 before a trainer will train you, and a training sets you at 25, 50 or 75. A teacher must be at least 10 over the level they teach (`teacher_margin`), a skill trains at most every 3 game days, and training a skill lifts its family. No skill is locked except magic (R-SKILLS-OPEN). Built so far: Edda the Weapons Trainer and Hob the Craftsman, both Trainer rank (`data/npcs/trainers.json`).

**Ranks** (one NPC per rank per type): a **Trainer** opens Advanced (at 24, to 25), an **Expert** opens Expert (at 49, to 50), a **Master** opens Master (at 74, to 75). Each teaches every skill of its type. Names: "Weapons Trainer", "Expert at Arms", "Weapons Master"; "Hunter Trainer", "Expert Hunter", "Master Hunter"; and so on.

| Trainer type (proposed name) | Skills it teaches |
|---|---|
| Weapons Trainer to Weapons Master (Dave) | Hand to hand, Spear, Swordplay, Knives, Daggers, Rapier, Broadswords, Archery (Fighting, the general skill, rises by use) |
| Hunter Trainer to Master Hunter (Dave) | Hunting, Tracking, Stealth, Mapping |
| Fishing Trainer to Master Fisherman (Dave) | Fishing |
| Chef Trainer to Master Chef (Dave) | Cooking |
| Miner to Master Miner (Dave: "wouldnt digger fall under mining") | Mining, Digging |
| Forager to Master Forager | Foraging |
| Woodsman to Master Woodsman | Woodcutting |
| Athletics Trainer to Master Athlete | Jumping, Swimming |
| Craftsman to Master Craftsman | Crafting |

No Mason: Stonework is only the general rock skill that Mining raises, with no stone-building skill of its own, so the Miner covers rock work. The general skills (Gathering, Woodwork, Stonework, Earthwork, Athleticism, Trades) rise by use (question 1).

**First step (built):** Edda is the first **Weapons Trainer**, teaching every weapon skill above at the Trainer rank, and Hob the first **Craftsman** (Crafting, 3 stones). Expert and Master ranks come with the town's NPCs.

## To pull in
Material for this category that still lives elsewhere (Dave 5 Dec 2026: "anything spread out in other documents should eventually be pulled into the proper documents"). Move it here in later docs PRs and leave a pointer in the old place.
- Skill training: [SKILL_TRAINING.md](../SKILL_TRAINING.md)
- Attributes: [ATTRIBUTES.md](../ATTRIBUTES.md)
- Stealth: [STEALTH.md](../STEALTH.md)

## Cooking and Archery skills (Dave yes 5 Dec 2026; built, thread's picks open to his change)
- **Archery** (under Fighting, beside the weapon skills; `skills.json` action `shoot`): rises when an arrow, bolt or sling stone the player shot hits an animal (`server_items._arrow_fly`). Archery is now the bow skill: the bow's steadiness at full draw, the pull to a vital spot, the shot's spread and its damage curve (`bow.json` aim) read Archery, which before read Hunting. The hit still practises Hunting too (action `bow`), so Hunting keeps rising from hunting with a bow.
- **Cooking** (under Trades, beside Crafting; action `cook`): rises on each roast at a fire (`server_items._cook`) and each dish made at a heat station (food that spoils, at a `cooking.json` fresh_stations station; the dish still practises Crafting too). It makes roasting and dishes quicker: exactly as before at 1, up to about half again as fast at 100 (`max_factor` 1.5). Food keeping fresh longer was the first idea, but a food's age lives in the slot's wear (a u16 on the wire, never below 0), so it would need a save and protocol change; left for Dave if he wants it.
- Both start at 1 for everyone, unlocked (R-SKILLS-OPEN), and show in the Journal's Skills page with the others. No new items. Checked by `tools/check_dave_rules.py` (R-SKILLS). New skill rows sit at the end of `skills.json`, so the skill row indexes sent to clients keep their meaning; no protocol or save change.
