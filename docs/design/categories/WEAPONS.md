# Weapons designs

Melee weapons, bows, slings, crossbows, shields, ammunition and how fights feel.

Category design document (Dave, 5 Dec 2026; R-TEAM-CATEGORY-DOCS). Add each new thought of Dave's in his words with its date, and each decision with its date; newer lines win. A ruling also goes to `docs/RULINGS.md` by its procedure. Index: [Category design documents](INDEX.md).

## Dave's thoughts
None recorded here yet; his words so far are in the rulings below.

## Decisions
- 3 Dec 2026 (R-COMBAT-HIT-FELT): hits must be felt: knock back, sound, red at the screen edges.
- 3 Dec 2026 (R-COMBAT-DODGE): Control plus a direction dodges; no duck.
- 22 Nov 2026 (R-CORE-NO-DEATH, rule): at 1 HP you take no more damage.
- Standing: weapon roles and ladder in s3.6 below (category approved 12 Nov 2026).

## Standing rulings
Each line is in [RULINGS.md](../../RULINGS.md); search it for the key.
- R-COMBAT-HIT-FELT
- R-COMBAT-DODGE
- R-CORE-NO-DEATH
- R-PLAYER-HELD-HAND

## Open questions
None open.

## Detail (moved from the master items catalog, 5 Dec 2026)
The sections below were moved here word for word from `DYNASTY_MASTER_ITEMS.md`, keeping their numbers so older references still find them; the newer lines in Decisions above win where they differ.

### 3.6 Weapons and ammunition [D6] (category approved by Dave, 12 Nov 2026)

Dave approved ChatGPT's Weapons Proposal 2 in full, plus his own Poison Arrow request (PR #1035 comment of 12 Nov 01:49Z). This is approval of the category only, not of the whole catalog. All metal weapon rows stay FUTURE until their metal is live in game. Balance numbers (damage, reach, speed, stamina, armour penetration, reload) are not set here (s5).

**Roles every weapon row carries:** one or two hands, and whether a torch or shield can be held with it; reach; recovery and stamina; armour penetration; for ranged weapons, reload time and the space they need. Durability, repair, sharpening, Tempered, craftsmanship and enchantments follow s2.2, 2.7 and 2.9 unchanged. Bronze weapons are made at Primitive/Improved Smithy, Iron weapons at Improved/Advanced Smithy, and Steel weapons at Advanced/Master Smithy; wooden weapons at hand or at the workbench like today's bows.

**Existing weapon rows (21 KEEP or UPDATE; ids unchanged):**

| # | id | Name | Status | Change |
|---|---|---|---|---|
| 10, 7 | wooden_spear, spear | Wooden - Spear, Stone - Spear | KEEP / UPDATE | Stone - Spear: disposable (s2.2); recipe 3 should **consume** its Stone head, not keep it (defect). |
| 300, 761, 313 | wooden_club, bone_club, stone_mace | Wooden - Club, Bone - Club, Stone - Mace | KEEP / KEEP / UPDATE | Stone - Mace disposable (s2.2). |
| 295 | javelin | Javelin | UPDATE | Disposable, recoverable when unbroken (s2.2). Fix the defect of `stack: 5` alongside `unstackable: true`; one javelin per slot. |
| 816 | fishing_spear | Fishing spear | KEEP | |
| 813 | sling | Sling | KEEP | Throws ordinary Stones; no sling ammunition item. |
| 269 | wooden_bow | Wooden - Bow → **Shortbow** | UPDATE | Rename only. |
| 763 | wooden_longbow | Wooden - Longbow → **Longbow** | UPDATE | Rename only. |
| 315, 318, 321 | bronze/iron/steel_sword | Swords | FUTURE | The versatile one-handed sword. Steel - Sword's description ("A tempered steel blade") is a defect: Tempered is optional (2.7 item 5). |
| 316, 319, 322 | bronze/iron/steel_mace | Maces | FUTURE | |
| 312, 314 | wicker_shield, plank_shield | Wicker - Shield, Wooden - Shield | KEEP | |
| 317, 320, 323 | bronze/iron/steel_shield | Metal shields | FUTURE | Bronze - Shield (recipe 206) needs Planks, which do not exist before the first saw (the Copper saw): defect. Rework it as a bronze-reinforced shield on a pre-saw base (Wicker or hide). |

**Dual-use tools (cross-listed, not duplicated):** Stone, Bronze, Iron and Steel Axes and Knives are also the hand-axe and dagger weapons. Iron and Steel Axe and Knife are already among the 18 tool and station ADD rows (s3.1 to s3.4), so they are not counted again. No separate Handaxe or Dagger rows.

**New weapon rows (24 ADD):**

| Group | New rows |
|---|---|
| Swords | Iron - Shortsword, Steel - Shortsword, Iron - Greatsword, Steel - Greatsword, Steel - Rapier, Steel - Scimitar |
| Axes and heavy | Iron - Battleaxe, Steel - Battleaxe, Iron - Greataxe, Steel - Greataxe, Iron - Warhammer, Steel - Warhammer, Steel - Maul |
| Spears, staves and polearms | Quarterstaff, Bronze - Spear, Iron - Spear, Steel - Spear, Iron - Pike, Iron - Halberd, Steel - Halberd, Iron - Trident |
| Ranged and defence | Light crossbow, Heavy crossbow, Iron - Buckler |

**Ammunition:**

| Rows | Status | Note |
|---|---|---|
| Wooden - Arrow 270, Stone - Arrow 271, Bone - Arrow 352, Fire arrow 817 | KEEP | |
| Bronze - Arrow, Iron - Arrow, Steel - Arrow | ADD ×3 | Arrowheads at the bronze or iron smithies. |
| Wooden bolt, Iron bolt | ADD ×2 | For the crossbows. |
| Steel bolt | FUTURE (new row) | |

**Other future rows:** Iron - Lance, with horses and mounted combat (FUTURE, new row).

**Poison arrows [D6].** A poison preparation is applied to an existing Wooden, Bone, Bronze, Iron or Steel Arrow. The arrow keeps its physical properties and adds poison over time, set by the poison's strength and the target's resistance. The coating is used up on impact; a recovered arrow comes back unpoisoned. **No poisoned-arrow item rows.** The coating is not an enchantment. It is a stack-level state: poisoned arrows of one base and one poison stack only with each other. The poison itself is designed in the later medicine and alchemy review.

**Left out on purpose:** Greatclub, Light hammer, Sickle as a weapon, Flail, Morningstar, Glaive, War pick, Dart, Hand crossbow, Blowgun, Whip, Net as a weapon, firearms, Recurve bow, Iron-shod staff, material-tiered Javelins, Throwing knives. Sickles stay harvesting tools and nets fishing gear.

**Counts for this category:** 21 existing weapons (2 renamed); 4 existing arrows kept; 29 ADD rows (24 weapons, 3 arrows, 2 bolts); 2 new FUTURE rows (Steel bolt, Iron - Lance); 0 retired. With the 8 cross-listed tools and the poison-arrow rule, this is the 65-entry roster Dave approved.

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

Preserved foods keep today's rows; [D17] adds Smoked Meat and Dried Mushrooms (s3.14). Food recipes change under [D12], [D15] and [D16] (s7 items 18 and 20); medicine and coins are untouched (Appendix A).

## To pull in
Material for this category that still lives elsewhere (Dave 5 Dec 2026: "anything spread out in other documents should eventually be pulled into the proper documents"). Move it here in later docs PRs and leave a pointer in the old place.
- Master items Appendix A.weapon (generated row list): [DYNASTY_MASTER_ITEMS.md](../DYNASTY_MASTER_ITEMS.md)
- Bow aiming: [bow_aim_design.md](../bow_aim_design.md)
- Melee numbers: data/items/melee.json; bow: data/items/bow.json
