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
- Code: `src/shared/skill_web.gd` (`cap_of`, `floor_of`, `train_problem`, `train`); the server's `train_skill` and `npc_train` in `src/stream/server_items.gd`.
- Kept from before: a 3 game day cooldown per skill between trainings, and a teacher at least 10 over the target and trained to that level. Two trainer NPCs exist (level 1 only): Hob teaches Trades for 3 stones (data/npcs/dialogue/hob.json), Edda teaches Swordplay (edda.json). Each offers its lesson only at 24 (both teach level 1 only); before that it says the player is not ready yet.
- Tests: `src/worldgen/tools/test_skills.gd`.
