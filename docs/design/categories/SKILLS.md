# Skills designs

Skills, training, attributes and fitness.

Category design document (Dave, 5 Dec 2026; R-TEAM-CATEGORY-DOCS). Add each new thought of Dave's in his words with its date, and each decision with its date; newer lines win. A ruling also goes to `docs/RULINGS.md` by its procedure. Index: [Category design documents](INDEX.md).

## Dave's thoughts
- 5 Dec 2026, 2:08 PM Halifax: "trainers all skills will fall under certain trainer types like a weapons trainer or weapons master etc. all weapons could fall under that . Hunting training might be a thing from a Hunter Trainer or Master Hunter. a Chef Trainer, Master chef, fishing Trainer, Master Fisherman and every level in between also."
- 5 Dec 2026, 2:12 PM: "wouldnt digger fall under mining"
- 5 Dec 2026, 2:12 PM: "Yes we need cooking skills and Archery skills will fall under weapons"

## Decisions
- 5 Dec 2026 (Dave): every skill falls under a trainer type (weapons, hunting, chef, fishing and so on), with ranks from trainer to master and every level between. Proposal below; new NPC roles wait on his yes.
- 5 Dec 2026 (Dave, R-SKILLS): a Cooking skill and an Archery skill are added; Archery falls under weapons (Fighting family, weapons trainers). Not built yet.
- 5 Dec 2026 (Dave): digging falls under mining: one Mining trainer covers digging and mining.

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
3. Where trainers live: the town proposal (`data/npcs/town_proposal.json`) already has a hunter (Tam) and a fisher (Bran); make them the first Hunter and Fishing trainers when the town is built?
4. Who trains Stealth and Mapping (proposed: the Hunter Trainer)?
5. The general skills (Gathering, Woodwork, Stonework, Earthwork, Athleticism, Trades) rise by use only and no trainer teaches them, because training a skill lifts its whole family: one Gathering lesson would otherwise put Fishing, Hunting and Tracking at 25 and skip their trainers (thread's pick).

## Trainer types (proposal, 5 Dec 2026, nothing built)
How it fits the standing rules (R-SKILLS, [Skill training](../SKILL_TRAINING.md)): skills run 1 to 100 in four classes, Basic 1-24, Advanced 25-49, Expert 50-74, Master 75-100. Use alone reaches 24; you must reach 24, 49 or 74 before a trainer will train you, and a training sets you at 25, 50 or 75. A teacher must be at least 10 over the level they teach (`teacher_margin`), a skill trains at most every 3 game days, and training a skill lifts its family. No skill is locked except magic (R-SKILLS-OPEN). Today only Hob (Trades, first class) and Edda (Swordplay, first class) train.

**Ranks** (one NPC per rank per type): a **Trainer** opens Advanced (at 24, to 25), an **Expert** opens Expert (at 49, to 50), a **Master** opens Master (at 74, to 75). Each teaches every skill of its type. Names: "Weapons Trainer", "Expert at Arms", "Weapons Master"; "Hunter Trainer", "Expert Hunter", "Master Hunter"; and so on.

| Trainer type (proposed name) | Skills it teaches |
|---|---|
| Weapons Trainer to Weapons Master (Dave) | Fighting, Hand to hand, Spear, Swordplay, Knives, Daggers, Rapier, Broadswords, Archery (new, Dave 5 Dec) |
| Hunter Trainer to Master Hunter (Dave) | Hunting, Tracking, Stealth, Mapping |
| Fishing Trainer to Master Fisherman (Dave) | Fishing |
| Chef Trainer to Master Chef (Dave) | Cooking (new, Dave 5 Dec) |
| Miner to Master Miner (Dave: "wouldnt digger fall under mining") | Mining, Digging |
| Forager to Master Forager | Foraging |
| Woodsman to Master Woodsman | Woodcutting |
| Athletics Trainer to Master Athlete | Jumping |
| Craftsman to Master Craftsman | Crafting |

No Mason: Stonework is only the general rock skill that Mining raises, with no stone-building skill of its own, so the Miner covers rock work. The general skills (Gathering, Woodwork, Stonework, Earthwork, Athleticism, Trades) rise by use (question 5).

**Smallest playable first step:** Edda becomes the first **Weapons Trainer**, teaching every weapon skill above (not only Swordplay) at the Trainer rank, and Hob becomes the first **Craftsman** (Crafting). Both are data changes in their dialogue files, no new NPC, model or code, provided each NPC's own skill is at least 10 over what it teaches (`teacher_margin`); check that when built. Expert and Master ranks come with the town's NPCs.

## To pull in
Material for this category that still lives elsewhere (Dave 5 Dec 2026: "anything spread out in other documents should eventually be pulled into the proper documents"). Move it here in later docs PRs and leave a pointer in the old place.
- Skill training: [SKILL_TRAINING.md](../SKILL_TRAINING.md)
- Attributes: [ATTRIBUTES.md](../ATTRIBUTES.md)
- Stealth: [STEALTH.md](../STEALTH.md)

## Cooking and Archery skills (Dave yes 5 Dec 2026; smallest build, thread's picks)
- **Archery** (under Fighting, beside the weapon skills): raised when an arrow or sling stone the player shot hits an animal or a target, as the weapon skills are raised by landed blows. It makes bow and sling shots hit harder (as Spear makes spear blows hit harder). Today a hit arrow raises Hunting (`skills.json` action `bow`); that stays for kills, and the hit itself raises Archery.
- **Cooking** (under Trades, beside Crafting): raised each time the player cooks on a fire (`server_items._cook`) or makes a dish at a heat station. It makes the food they cook keep fresh longer, up to half again at 100 (no food made better or worse otherwise, until Dave says).
- Both start at 1 for everyone, unlocked (R-SKILLS-OPEN); each needs a skills.json row and an action, its check in `tools/check_dave_rules.py`, and the Journal shows it.
