# Skills designs

Skills, training, attributes and fitness.

Category design document (Dave, 5 Dec 2026; R-TEAM-CATEGORY-DOCS). Add each new thought of Dave's in his words with its date, and each decision with its date; newer lines win. A ruling also goes to `docs/RULINGS.md` by its procedure. Index: [Category design documents](INDEX.md).

## Dave's thoughts
- 5 Dec 2026, 2:08 PM Halifax: "trainers all skills will fall under certain trainer types like a weapons trainer or weapons master etc. all weapons could fall under that . Hunting training might be a thing from a Hunter Trainer or Master Hunter. a Chef Trainer, Master chef, fishing Trainer, Master Fisherman and every level in between also."

## Decisions
- 5 Dec 2026 (Dave): every skill falls under a trainer type (weapons, hunting, chef, fishing and so on), with ranks from trainer to master and every level between. Proposal below; new NPC roles wait on his yes.

## Standing rulings
Each line is in [RULINGS.md](../../RULINGS.md); search it for the key.
- R-SKILLS
- R-SKILLS-OPEN
- R-SKILL-STEALTH
- R-FITNESS
- R-HUD-SKILL-UP

## Open questions
1. Say yes or change the trainer types and which skills each covers (table below), and their names.
2. Ranks: three teaching ranks matching the classes (Trainer opens Advanced, Expert opens Expert, Master opens Master)?
3. Chef Trainer needs a Cooking skill, which does not exist; archery has no skill yet either (R-SKILLS: "archery should have its own skill"; no skill is added until Dave picks the list). Add Cooking and Archery?
4. Where trainers live: the town proposal (`data/npcs/town_proposal.json`) already has a hunter (Tam) and a fisher (Bran); make them the first Hunter and Fishing trainers when the town is built?
5. Who trains Stealth and Mapping (proposed: the Hunter Trainer)?

## Trainer types (proposal, 5 Dec 2026, nothing built)
How it fits the standing rules (R-SKILLS, [Skill training](../SKILL_TRAINING.md)): skills run 1 to 100 in four classes, Basic 1-24, Advanced 25-49, Expert 50-74, Master 75-100. Use alone reaches 24; you must reach 24, 49 or 74 before a trainer will train you, and a training sets you at 25, 50 or 75. A teacher must be at least 10 over the level they teach (`teacher_margin`), a skill trains at most every 3 game days, and training a skill lifts its family. No skill is locked except magic (R-SKILLS-OPEN). Today only Hob (Trades, first class) and Edda (Swordplay, first class) train.

**Ranks** (one NPC per rank per type): a **Trainer** opens Advanced (at 24, to 25), an **Expert** opens Expert (at 49, to 50), a **Master** opens Master (at 74, to 75). Each teaches every skill of its type. Names: "Weapons Trainer", "Expert at Arms", "Weapons Master"; "Hunter Trainer", "Expert Hunter", "Master Hunter"; and so on.

| Trainer type (proposed name) | Skills it teaches (skills.json today) |
|---|---|
| Weapons Trainer to Weapons Master (Dave) | Fighting, Hand to hand, Spear, Swordplay, Knives, Daggers, Rapier, Broadswords (and Archery when it exists) |
| Hunter Trainer to Master Hunter (Dave) | Hunting, Tracking, Stealth, Mapping |
| Fishing Trainer to Master Fisherman (Dave) | Fishing |
| Chef Trainer to Master Chef (Dave) | none yet: needs a Cooking skill (question 3) |
| Forager to Master Forager | Gathering, Foraging |
| Woodsman to Master Woodsman | Woodwork, Woodcutting |
| Mason to Master Mason | Stonework, Mining |
| Digger to Master Digger | Earthwork, Digging |
| Athletics Trainer to Master Athlete | Athleticism, Jumping |
| Craftsman to Master Craftsman | Trades, Crafting |

**Smallest playable first step:** Edda becomes the first **Weapons Trainer**, teaching every weapon skill above (not only Swordplay) at the Trainer rank, and Hob becomes the first **Craftsman** (Trades and Crafting). Both are data changes in their dialogue files; no new NPC, model or code. Expert and Master ranks come with the town's NPCs.

## To pull in
Material for this category that still lives elsewhere (Dave 5 Dec 2026: "anything spread out in other documents should eventually be pulled into the proper documents"). Move it here in later docs PRs and leave a pointer in the old place.
- Skill training: [SKILL_TRAINING.md](../SKILL_TRAINING.md)
- Attributes: [ATTRIBUTES.md](../ATTRIBUTES.md)
- Stealth: [STEALTH.md](../STEALTH.md)
