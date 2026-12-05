# Armor designs

Worn protection: leather, padded, mail, scale, plate, helms, shields worn as armour.

Category design document (Dave, 5 Dec 2026; R-TEAM-CATEGORY-DOCS). Add each new thought of Dave's in his words with its date, and each decision with its date; newer lines win. A ruling also goes to `docs/RULINGS.md` by its procedure. Index: [Category design documents](INDEX.md).

## Dave's thoughts
- 25 Nov 2026 (QA #11, "a concept not a full idea"): "they should be able to buy gear that is blacked out designed to hide shiny bits etc."
- 5 Dec 2026, 1:25 PM Halifax: "a leather armour is a pretty traditional thing but a rogue might want an all black or dark flat gray leather outfit with no shiny buckles. this will make them harder to see in the dark but really obvious in the daytime." "so anything labeled as stealth should be plain and quiet."
- 5 Dec 2026, 1:27 PM: "a leather armor would be robust and flexible with good protection but a stealth armor is probably the same but with muted tones, colours and quieter. as a trade of for all the benefits it might not have quite as good a protection base."
- 5 Dec 2026, 1:28 PM: "Stealthy Leather Armor vs Leather Armor vs Studded Leather Armor", then "all options".
- 5 Dec 2026, 1:29 PM: "Start a document on just Armor Designs and track our thoughts and decisions there."

## Decisions
- 5 Dec 2026 (Dave): Stealthy leather, Leather and Studded leather are all options. Stealthy is muted and quieter and trades a little protection for it. Thread's reading of "all options": all three are sets a player can make and choose between; Studded the most protective and the noisiest.
- 5 Dec 2026 (Dave): anything labelled stealth is plain and quiet.
- Standing: the category and roles in Master items s3.7 (approved category, not approval to implement).

## Standing rulings
Each line is in [RULINGS.md](../../RULINGS.md); search it for the key.
- R-PLAYER-CRAWL
- R-SKILL-STEALTH
- R-HUD-INVENTORY-WORN

## Open questions
1. Approve the stealth gear approach and its step 1 ([Stealth gear proposal](../STEALTH_GEAR.md)).
2. How Stealthy leather is darkened: charcoal and fat at the workbench (charcoal exists), or a dye (no dyes yet).
3. Names: "Stealthy leather - Jerkin", "Studded leather - Jerkin" and so on, following the game's "Material - Piece" names.

## Worked example: Stealthy leather vs Leather vs Studded leather (proposal, thread's picks)
Leather armour exists today (Leather - Jerkin, Cap, Trousers, Boots, Gloves; 4.1 kg for the set). Stealthy and Studded leather do not exist yet; Dave named them. Studs would use the Rivets or Copper nails already in the game. Noise and look: 1.0 = plain clothes today; lower is heard or seen closer.

| | Stealthy leather | Leather (today) | Studded leather |
|---|---|---|---|
| Look | dark flat grey or black, no shiny buckles | brown, plain | brown with metal studs |
| Protection (jerkin vs a slash) | 80% of leather: 20% | 25% | 130% of leather: about 33% |
| Weight of the set (weight is what tires you, protection.json effort) | 4.1 kg | 4.1 kg | about 5.5 kg, a little stiffer |
| Noise upright / crouched / crawling | 0.8 / 0.8 / 0.8 | 1.1 / 1.05 / 1.0 | 1.25 / 1.2 / 1.15 (studs click) |
| Look to animals | 0.9 | 1.0 | 1.1 |
| Look to people by day | 1.3 (dark shows in daylight) | 1.0 | 1.3 (studs shine) |
| Look to people at night | 0.6 | 0.9 | 1.0 |
| Warmth | as leather | as now | as leather |

Every piece of a set follows the same rule: Stealthy = leather x0.8 protection, Studded = leather x1.3 plus the studs' weight.

## To pull in
Material for this category that still lives elsewhere (Dave 5 Dec 2026: "anything spread out in other documents should eventually be pulled into the proper documents"). Move it here in later docs PRs and leave a pointer in the old place.
- Master items s3.7 Armour, Appendix A.clothing (armour rows): [DYNASTY_MASTER_ITEMS.md](../DYNASTY_MASTER_ITEMS.md)
- Protection numbers: data/items/protection.json and items.json protect/cover
- Worn looks: data/items/worn.json
- Stealth gear proposal: [STEALTH_GEAR.md](../STEALTH_GEAR.md)
