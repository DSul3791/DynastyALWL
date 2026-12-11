# Armor designs

Worn protection: leather, padded, mail, scale, plate, helms, shields worn as armour.

Category design document (Dave, 5 Dec 2026; R-TEAM-CATEGORY-DOCS). Add each new thought of Dave's in his words with its date, and each decision with its date; newer lines win. A ruling also goes to `docs/RULINGS.md` by its procedure. Index: [Category design documents](INDEX.md).

## Dave's thoughts
- 11 Dec 2026: "when you right click a tool or weapon you should have the option to deconstruct. you get back 100% of the materials that are in the actual item ... with a 0 skill you make tools with a minus 50% ... 24 ... between -10% and +10% ... 100% where you get a 50% to 100% bonus." Full words in R-ITEM-DECONSTRUCT.
- 25 Nov 2026 (QA #11, "a concept not a full idea"): "they should be able to buy gear that is blacked out designed to hide shiny bits etc."
- 5 Dec 2026, 1:25 PM Halifax: "a leather armour is a pretty traditional thing but a rogue might want an all black or dark flat gray leather outfit with no shiny buckles. this will make them harder to see in the dark but really obvious in the daytime." "so anything labeled as stealth should be plain and quiet."
- 5 Dec 2026, 1:27 PM: "a leather armor would be robust and flexible with good protection but a stealth armor is probably the same but with muted tones, colours and quieter. as a trade of for all the benefits it might not have quite as good a protection base."
- 5 Dec 2026, 1:28 PM: "Stealthy Leather Armor vs Leather Armor vs Studded Leather Armor", then "all options".
- 5 Dec 2026, 1:29 PM: "Start a document on just Armor Designs and track our thoughts and decisions there."
- 5 Dec 2026, 2:04 PM Halifax, answering five questions: "1 lets figure out how clothing noise and stealth works first." "2. i would assume we use black die and use bronze buckles instead of shiny steel." "3. Yes" (a ghillie suit and soft quiet boots) "4. Yes. using a torch makes you very visible." "5. yes crouching or crawling makes your name tag invisible"

## Decisions
- 11 Dec 2026 (R-ITEM-DECONSTRUCT, R-ITEM-CRAFT-QUALITY): right-click a tool, weapon or armour piece > Deconstruct gives back each recipe input at full count (Copper - Axe: 2 Copper ingots and a Stick); binding, glue, dye, rivets and nails are used up. Each crafted piece rolls a bonus by Crafting skill: -50 % at 0, -10 to +10 % at 24, +50 to +100 % at 100, on damage or armour, durability and dulling.
- 5 Dec 2026 (Dave): Stealthy leather, Leather and Studded leather are all options. Stealthy is muted and quieter and trades a little protection for it. Thread's reading of "all options": all three are sets a player can make and choose between; Studded the most protective and the noisiest.
- 5 Dec 2026 (Dave): anything labelled stealth is plain and quiet.
- Standing: the category and roles in s3.7 below (approved category, not approval to implement).
- 5 Dec 2026 (Dave): Stealthy leather is dyed black and uses bronze buckles instead of shiny steel. Black dye and bronze buckles are built from the recipes in [Stealth gear](../STEALTH_GEAR.md).
- 5 Dec 2026 (Dave, "2 yes make clothing"): the clothing noise and stealth write-up is approved (R-CLOTH-STEALTH-GEAR). Built: noise and look by material for every worn piece; Stealthy leather and Studded leather sets (Jerkin, Cap, Trousers, Boots, Gloves) as in the worked example below, with Black dye and Bronze buckles. Studded leather is back (thread's reading of "all options" over s3.7 rule 7). Recipes as he approved them at 2:17 PM; the stealth numbers are the thread's picks, open to his change.
- 5 Dec 2026 (Dave): a torch makes you very visible (being built by the thread "Give animals day and night eyesight"); crouching or crawling hides your name tag (R-PLAYER-NAME-HIDE, PR #2280, not merged yet).

## Standing rulings
Each line is in [RULINGS.md](../../RULINGS.md); search it for the key.
- R-ITEM-DECONSTRUCT
- R-PLAYER-CRAWL
- R-SKILL-STEALTH
- R-CLOTH-STEALTH-GEAR
- R-HUD-INVENTORY-WORN

## Open questions
Answered 5 Dec 2026, 2:17 PM Halifax: Dave said yes to the proposed Black dye, Bronze buckles, Stealthy leather and Studded leather recipes and names (so Studded leather is back, despite rule 7 below). Built (see Decisions).
1. Models for the Stealthy and Studded leather sets (now recoloured leather looks and icons).

## Worked example: Stealthy leather vs Leather vs Studded leather (built 5 Dec 2026, thread's picks)
Leather armour exists today (Leather - Jerkin, Cap, Trousers, Boots, Gloves; 4.1 kg for the set). Stealthy and Studded leather (Dave named them) are built from it: Stealthy adds Black dye 1 and Bronze buckles 2, Studded adds Rivets (made at the iron-tier brick forge). Noise and look: 1.0 = plain clothes today; lower is heard or seen closer.

| | Stealthy leather | Leather (today) | Studded leather |
|---|---|---|---|
| Look | dyed black, bronze buckles (Dave 5 Dec) | brown, plain | brown with metal studs |
| Protection (jerkin vs a slash) | 80% of leather: 20% | 25% | 130% of leather: about 33% |
| Weight of the set (weight is what tires you, protection.json effort) | 4.1 kg | 4.1 kg | about 5.5 kg, a little stiffer |
| Noise upright / crouched / crawling | 0.8 / 0.8 / 0.8 | 1.1 / 1.05 / 1.0 | 1.25 / 1.2 / 1.15 (studs click) |
| Look to animals | 0.9 | 1.0 | 1.1 |
| Look to people by day | 1.3 (dark shows in daylight) | 1.0 | 1.3 (studs shine) |
| Look to people at night | 0.6 | 0.9 | 1.0 |
| Warmth | as leather | as now | as leather |

Every piece of a set follows the same rule: Stealthy = leather x0.8 protection, Studded = leather x1.3 plus the studs' weight.

## Detail (moved from the master items catalog, 5 Dec 2026)
The sections below were moved here word for word from `DYNASTY_MASTER_ITEMS.md`, keeping their numbers so older references still find them; the newer lines in Decisions above win where they differ.

### 3.7 Armour [D7] — APPROVED CATEGORY (NOT APPROVAL TO IMPLEMENT)

**Authority:** Dave explicitly accepted ChatGPT's complete Armour Proposal 1 immediately after approving the Weapons Proposal 2. This is CATEGORY design approval; the full Master Items Catalog and game implementation remain unapproved. Armour draws on the recognizable D&D 5e light/medium/heavy archetypes but uses Dynasty's own damage, coverage, fatigue, weather and crafting systems. Preserve all existing numeric item IDs. The armour category is not the clothing category: the shared clothing rows listed below are cross-references, not duplicated.

**Existing dedicated armour — 8 KEEP/UPDATE rows with stable IDs:**

| # | ID | Item | Gameplay role / catalog direction |
|---|---|---|---|
| 325 | `leather_jerkin` | Leather - Jerkin | Light flexible torso defence, separate from temperature clothing |
| 327 | `gambeson` | Fibre - Gambeson | Padded impact-reducing armour, allows under-armour layering |
| 838 | `bronze_scale_shirt` | Bronze - Scale shirt | Early flexible metal torso armour |
| 329 | `mail_shirt` | Iron - Mail shirt | Cut-resistant, flexible, heavy torso armour |
| 331 | `plate_cuirass` | Steel - Cuirass | Rigid advanced chest/back protection; still useful alongside full plate |
| 326 | `bronze_helm` | Bronze - Helm | First metal helmet, Primitive Smithy |
| 328 | `iron_helm` | Iron - Helm | Riveted general-purpose helmet, Smithy |
| 330 | `steel_helm` | Steel - Helm | Advanced steel helmet with fitting/possible visor, Smithy |

**NEW armour — 14 ADD concepts (all distinct master item rows, IDs/numbers assigned only when approved implementation occurs):**

| Group | Proposed item | Craft station | Distinct purpose |
|---|---|---|---|
| Torso | Iron - Brigandine | Smithy plus leather/cloth components | Concealed small plates fastened to a protective flexible shell |
| Torso | Iron - Breastplate | Smithy | Focused rigid front torso protection, lighter than full plate |
| Torso | Iron - Mail hauberk | Smithy | Longer mail with sleeves and thigh coverage; heavier than shirt |
| Torso | Steel - Half plate | Smithy | Substantial torso/shoulder protection with mobility trade-offs |
| Torso | Steel - Plate harness | Smithy | Articulated premium upper-body protection; not a one-item full-body magical suit |
| Head | Iron - Mail coif | Smithy | Flexible head/neck mail, different blunt defence from rigid helms |
| Hands | Iron - Gauntlets | Smithy | Metal hand/finger armour with dexterity trade-offs |
| Hands | Steel - Gauntlets | Smithy | Advanced articulated gauntlets |
| Legs | Bronze - Greaves | Primitive Smithy | Early metal lower-leg defence |
| Legs | Iron - Mail chausses | Smithy | Flexible extended chainmail leg coverage |
| Legs | Iron - Greaves | Smithy | Rigid lower-leg protection |
| Legs | Steel - Greaves | Smithy | Advanced articulated lower-leg protection |
| Feet | Iron - Sabatons | Smithy | Armour worn over suitable boots; protection/weight trade-off |
| Feet | Steel - Sabatons | Smithy | Advanced articulated foot plates |

**Existing protective clothing — 8 cross-listed KEEP rows (not eight additional armour items):** Hide - Tunic #305; Hide - Hood #65; Hide - Boots #64; Hide - Gloves #307; Leather - Cap #324; Leather - Trousers #764; Leather - Boots #765; Leather - Gloves #766. Ordinary clothing and survival utility remain their primary role, with modest realistic protection.

**Shield cross-list — 6, already in approved Weapons [D6]:** Wicker #312; Wooden #314; Bronze #317; Iron #320; Steel #323; proposed ADD Iron Buckler. DO NOT add or count a second shield catalogue definition.

**Protection & equipment rules:**
1. Armor is modular by body region: head, torso, hands, legs and feet. Ordinary shirts may go under mail and cloaks over armour. Padded liners may be part of metal armour. Head mail coif beneath helm, sabatons over boots, gambeson beneath other armour require explicit compatible layering rules in the equipment system; do not allow unlimited stacking of protection or duplicated full bonuses. Preserve existing `slot` metadata and plan a compatible sublayer schema, not a destructive replacement.
2. Protection depends on material, coverage, damage mode and penetration. Distinguish slashing, piercing, blunt force, and projectile impact. Fatigue, weight, temperature, wetness, noise, dexterity and movement are trade-offs; avoid fantasy blanket immunity.
3. Leather is lighter/quiet; padded gambeson helps impacts; bronze scales flexible; mail strong against cuts but less resistant to concentrated blunt force; breastplate/cuirass protect vitals; half plate/full harness increase covered area and require maintenance. Distinct armour types must have different useful roles, not mere progressively bigger defence scores.
4. Crafting: Primitive hide pieces by hand with Bone Needle + Thread; Leather at Leatherworking Table and Gambeson at Tailor's Table. Bronze at Primitive/Improved Smithy; Iron at Improved/Advanced; Steel at Advanced/Master. Portable sewing and workstation repairs remain. Ordinary steel armour never requires the Master quencher.
5. Optional `Tempered` property for eligible individual steel items produced at the **Master Smithy with its integrated Quenching Trough**. Increase appropriate maximum durability and slow sharpening loss only on actual edged items; never on armour without an edge. No duplicate Tempered row or magical slot. Enhancement permanence remains.
6. Armour model visuals should show plate/rivet/strap construction, worn condition and actual equipped components. Description for Steel - Cuirass #331 must not say it is universally the best armour after adding Half plate and Plate harness.
7. Exclude stand-alone Studded Leather, Ring Mail and Splint Armour as redundant/confusing. Brigandine supplies the realistic plated-fabric archetype.
   *5 Dec 2026: Dave asked for Studded leather as one of "all options" (Decisions above); he confirmed it at 2:17 PM, so Studded leather is no longer excluded.*
8. Keep **horse barding** for saddles/animal equipment review; **monster-hide armour** for creature material design; **magical robes** for magic/clothing design; **legendary/ceremonial armour** for future quest or prestige design. Do not silently add them now.

**Counts:** 8 existing dedicated armour entries; 14 ADD; 8 existing protective clothing cross-listed; 6 shields cross-listed with approved Weapons = **36 armour-related entries, but only 14 new item rows**. No item IDs reused; deduplicate all cross-listed items when combining catalog totals.

**Cross-document reconciliation required before final catalog approval:** Inspect equipment slots `head/body/hands/legs/feet/outer`, durability, recipe/blueprint materials, smelting gates and skill stations, armour/body coverage, damage resistance and UI. Repair and layering tests are not established by this desk-approved design. (Historical: full-catalog readiness is now in s8.)

**3.7 armour data evidence:** the following table records source-data observations and pending gameplay work, updated for the 13 Nov station tiers. A row reporting that an item exists is **static evidence only**, not a pass of the new full production route or real in-game equipment testing.

| Check | Finding | Result / resolution |
|---|---|---|
| Ids and names | The 12 Nov data contained 8 core armour rows and 8 cross-listed clothing rows; the 6 metal core rows (326, 328, 329, 330, 331, 838) were FUTURE in that snapshot. | **STATIC SNAPSHOT**, not proof they are craftable today or that the newest station requirements are implemented. |
| Recipes and stations | Primitive hide pieces by hand with Bone Needle and Thread; leather gear at Leatherworking Table, cloth at Tailor's Table. Bronze Helm/Scale at **Primitive Smithy**, Iron armour at **Improved/Advanced Smithy**, Steel armour at **Advanced/Master Smithy**. No standalone Stone Forge, Bronze Smithy detour or steel smelting at a forge. | Use actual item recipe tiers and test each crafted armour family. |
| Materials for the 14 new rows | Everything they plausibly need already exists: Iron and Steel ingots, Rivets 184 (Smithy), Leather, Heavy leather 235 (Tanning rack), Fibre and Wool cloth (Loom). | PASS. Exact costs in s5. |
| Locked recipes | The six metal armour recipes (215, 217–220, 397) carry `locked`, like the metal weapons. | NOTE. Unlocking follows the same rule as metal weapons; no armour-only rule. |
| Iron and steel path | Bronze gear is shaped at Primitive/Improved Smithy. Iron requires manually staffed Improved Smelter and can be worked at Improved Smithy (bronze anvil suffers faster wear). Steel is produced at Advanced Smelter and shaped at Advanced/Master Smithy. Master-integrated quencher is required only for eligible Tempered master outputs, not ordinary steel armour. | INTEGRATED TARGET; F6 tests required. |
| Equipment slots | `clothing.json` has 8 slots (head, body, legs, feet, hands, back, outer, waist) and **one item per slot**. Rule 1 needs layering (coif under helm, gambeson or shirt under mail or plate, sabatons over boots, gauntlets over gloves). | **NEEDS CODE.** Recommended model below. |
| Protection | No item has a protection value, and weapons carry one `damage` number with no damage mode. Rule 2 (slashing, piercing, blunt, projectile; coverage; penetration) is a new combat system. | **NEEDS CODE**, and later balancing. |
| Tempered scope | s4 item 15 listed only the Steel - Helm and Cuirass among armour. | FIXED in s4 item 15: all steel armour rows in 3.7 are eligible, with durability only, never sharpness. |
| Steel - Cuirass 331 description | "The best body armour" is wrong once Half plate and Plate harness exist. | Defect recorded for the data change (rule 6). |
| Hide - Trousers 306 | It is protective hide clothing like the cross-listed Hide - Tunic 305, but it is not in the cross-list. | CLOSED by [D8]: ordinary clothing (s3.8). |

**Recommended layering model (engineering; superseded by the merged model in s3.8).** Each of head, body, hands, legs and feet takes up to three layers:
- **Clothing:** today's warmth pieces.
- **Padding or mail:** Gambeson, Leather - Jerkin, Bronze - Scale shirt, Iron - Mail shirt, Mail hauberk, Mail coif, Mail chausses.
- **Rigid:** helms, Brigandine, Breastplate, Cuirass, Half plate, Plate harness, Gauntlets, Greaves, Sabatons.

`outer`, `back` and `waist` stay single. An item names its layer with a new `layer` field beside its existing `slot`, so the current slot data stays valid. Protection combines across layers per damage mode with diminishing returns (the layers never simply add), and weight and fatigue add up. Old saves load with every worn item on its own slot's clothing layer.

## To pull in
Material for this category that still lives elsewhere (Dave 5 Dec 2026: "anything spread out in other documents should eventually be pulled into the proper documents"). Move it here in later docs PRs and leave a pointer in the old place.
- Master items Appendix A.clothing (armour rows; generated row list): [DYNASTY_MASTER_ITEMS.md](../DYNASTY_MASTER_ITEMS.md)
- Protection numbers: data/items/protection.json and items.json protect/cover
- Worn looks: data/items/worn.json
- Stealth gear proposal: [STEALTH_GEAR.md](../STEALTH_GEAR.md)
