# Skill training and caps

Source: Dave, 23 Nov 2026 (about weapons, "and that works for all levels once we have trainers"):

> weapons training is slow naturally and you get a jump and a boost when you go to a trainer. a player can level from 1 to 24 without training but needs a trainer to get to 25-49. if they go to the trainer pre 25 they immediately jump to 25 after training.

This replaces the older tuning in the skills web design (items/SKILLS_WEB_DESIGN.md, Tyler's numbers), where training needed the skill within 5 of its cap and set the floor 5 over the old cap.

## The four classes

Dave, 23 Nov 2026: "All skills have a range from 1-100 so Basic 1-24, Advanced 25-49, Expert 50-74, Master 75-100." The 1-24 / trainer / 25 rule below is the pattern for every class.

| Class | Levels | How you get there |
|---|---|---|
| Basic | 1 to 24 | everyone starts at 1; rises by use |
| Advanced | 25 to 49 | first training (jumps to 25) |
| Expert | 50 to 74 | second training (jumps to 50) |
| Master | 75 to 100 | third training (jumps to 75); use goes on to 100 |

- Data: `data/items/skills.json` system `classes` (name and `from`); `SkillWeb.validate` fails if they stop lining up with `step` and `max_value`. Code: `src/shared/skill_classes.gd` (`class_of`, `class_rank`; no other dependency, so the client carries it). The class reads the whole level as shown (24.9 is Basic).
- Shown in the Journal's Skills page (Name, Skill level, Class; sortable; `src/client/ui/goals/skill_table.gd`, `journal_view.gd`).
- The old draft names (Novice, Apprentice, Journeyman, Expert in the retired docs/mirror/items/SKILLS_WEB_DESIGN.md) are replaced by these.

## The rule

- Every skill starts at 1 and rises slowly by use (the skills web cost curve, `data/items/skills.json` system `base_cost`, `growth`).
- **Untrained, a skill goes from 1 to 24.** Gains slow to nothing just under 25, and the skill screen shows "needs training to go further".
- **Each band past that needs a trainer:** 25 to 49 needs one training, 50 to 74 two, 75 to 100 three (`step` 25, caps 25, 50, 75, 100); there is no fourth. In the last class use slows to 100 itself, so Master reaches 100 (before 23 Nov 2026 it stopped under 100 like the other caps).
- **Training needs the top of the class.** Dave, 3 Dec 2026 (replaces the 23 Nov "pre 25 they immediately jump to 25"): "you must reach 24. if you go to a trainer early he will tell you you are not ready yet. come back when you have some experience". A trainer opens the next class only at 24, 49 or 74; before that every trainer gives the same refusal ("You are not ready yet. Come back when you have some experience.", the dialogue condition `not_ready`). The training moves the skill to the next class's start (25, 50, 75), opens it, and makes later gains faster (`train_speed` x1.2 per level). A trained skill that decayed reads its floor (the class start) and must be worked back up to the top before the next training.
- The floor covers the skill's family (it and its descendants read at least the floor), and decay never takes a skill under it.
- No skill is locked except magic skills, which need training before they can be tried (Dave 1 Dec 2026, R-SKILLS-OPEN). Weapon skills and Hand to hand start at 1 and rise by use like every skill.
- Training a skill lifts its whole family: one Athletics training would put Fighting, Jumping and the weapon skills at 25 too (the family floor).

## Where it lives

- Numbers: `data/items/skills.json` system: `step` 25, `floor_over_cap` 0, `train_near_cap` 1 (training only at cap minus 1: 24, 49, 74), `train_cooldown_days` 3, `teacher_margin` 10, `train_speed` 1.2.
- Code: `src/shared/skill_web.gd` (`cap_of`, `floor_of`, `train_problem`, `train`); the server's `train_skill` and `npc_train` in `src/stream/server_items.gd`; trainer lessons in `src/stream/server_dialogue.gd` (`trainer_state`) and `static_provider.gd`.
- Kept from before: a 3 game day cooldown per skill between trainings, and a teacher at least 10 over the target and trained to that level.

## Trainer types (Dave 5 Dec 2026, R-SKILLS-TRAINERS)

Every skill falls under a trainer type, each with three ranks: a **Trainer** opens Advanced (at 24, to 25), an **Expert** opens Expert (at 49, to 50), a **Master** opens Master (at 74, to 75). A trainer teaches every skill of its type up to its rank.

| Type | Trainer / Expert / Master | Skills |
|---|---|---|
| weapons | Weapons Trainer / Expert at Arms / Weapons Master | Hand to hand, Spear, Swordplay, Knives, Daggers, Rapier, Broadswords, Archery (Fighting left the list when Archery joined, 5 Dec 2026: it is the weapons' general skill and the lesson list holds 9 answers) |
| hunter | Hunter Trainer / Expert Hunter / Master Hunter | Hunting, Tracking, Stealth, Mapping |
| fishing | Fishing Trainer / Expert Fisherman / Master Fisherman | Fishing |
| chef | Chef Trainer / Expert Chef / Master Chef | Cooking |
| miner | Miner / Expert Miner / Master Miner | Mining, Digging (Dave: "wouldnt digger fall under mining") |
| forager | Forager / Expert Forager / Master Forager | Foraging |
| woodsman | Woodsman / Expert Woodsman / Master Woodsman | Woodcutting |
| athletics | Athletics Trainer / Expert Athlete / Master Athlete | Jumping, Swimming |
| craftsman | Craftsman / Expert Craftsman / Master Craftsman | Crafting |

- **Who trains today:** Edda is the Weapons Trainer (free), Hob the Craftsman (3 stones a lesson). Both are Trainer rank, so both open Advanced only. Asked ("Teach me to fight." / "Teach me a craft.") before any of their skills reaches 24 they say "You are not ready yet. Come back when you have some experience."; at 24 they ask "What shall I teach you?" and list only the skills ready now.
- **General skills** (Gathering, Woodwork, Stonework, Earthwork, Athleticism, Trades, and Fighting over the weapon skills) have no trainer and rise by use: a lesson in one would lift its whole family and skip the other types' trainers. A general skill's cap opens with the furthest trained skill under it (`skill_web.gd` `cap_of`), so Athleticism can rise past 24 once Jumping is trained, and Fighting (marked `general` in `skills.json`) once a weapon skill is. Thread's pick, open to Dave.
- **Data:** `data/npcs/trainers.json` (ranks, types with names, skills and lesson line, and which NPC is which trainer with its price). Adding a trainer is a row there plus two choices in the NPC's dialogue file (condition `trainer` "ready" to `lessons`, "not_ready" to a `not_ready` node); `static_provider.gd` makes the `lessons` and `teach_<skill>` nodes. `src/shared/trainers.gd` reads and checks the file (each taught skill in one type, no general skill taught, no lesson lifting another type's skill); the Journal and character screen name the trainers from it.
- **Not built:** Expert and Master trainers and any new trainer NPC (who and where are Dave's choice; the town proposal has a hunter, Tam, and a fisher, Bran). Hob also teaching Tracking (Dave 23 Nov 2026) is not built: Tracking now sits with the Hunter.
- Tests: `src/worldgen/tools/test_skills.gd`.

## Mentors (built 22 Dec 2026, not yet played; picks open to Dave)
- Coordinator for Dave, 22 Dec 2026. Plan: /mnt/project-files/design/MENTOR_PLAN.md (Plan Method v1.1, 18 passes).
- A player who practises a skill within 8 m of another online character learns faster when that character practised the same skill in the last 60 s and reads at least the apprentice's class cap + `teacher_margin` (10). Example: a Basic apprentice (cap 25) needs a mentor at 35 or more.
- Effect: x1.5 practice, and the gain counts 2/3 toward the day cap. Only the best mentor counts. Parent skills get the x1.5 too, at the full day-cap count.
- The mentor gets a fifth of what the same work would teach them, in the same skill, by their own food, rest, day cap and slow-down.
- No boost close to the gate (from cap - `slow_last`), and none for the body skills (the Athleticism family with Fighting).
- A mentor never trains. Trainers keep the gates at 24, 49 and 74 (R-SKILLS). A Master-class apprentice (cap 100) can never have a mentor (110 needed).
- One notice each, "You learn from watching Kel work." and "Ben learns from your work.", at most once per 10 real minutes per pair.
- No button, no saved data, no protocol change. Code: `src/stream/server_mentors.gd`, hook in `server_items.practice()`, `SkillWeb.gain` `cap_share`. Test: `test_mentors.gd`.
- Open: an alt account can be the apprentice of its owner's main character (the mentor's own day cap bounds the share).
