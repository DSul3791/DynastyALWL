# Weapons designs

Melee weapons, bows, slings, crossbows, shields, ammunition and how fights feel.

Category design document (Dave, 5 Dec 2026; R-TEAM-CATEGORY-DOCS). Add each new thought of Dave's in his words with its date, and each decision with its date; newer lines win. A ruling also goes to `docs/RULINGS.md` by its procedure. Index: [Category design documents](INDEX.md).

## Dave's thoughts
- 11 Dec 2026: "when you right click a tool or weapon you should have the option to deconstruct. you get back 100% of the materials that are in the actual item ... with a 0 skill you make tools with a minus 50% ... 24 ... between -10% and +10% ... 100% where you get a 50% to 100% bonus." Full words in R-ITEM-DECONSTRUCT.
None recorded here yet; his words so far are in the rulings below.

## Decisions
- 11 Dec 2026 (R-ITEM-DECONSTRUCT, R-ITEM-CRAFT-QUALITY): right-click a tool, weapon or armour piece > Deconstruct gives back each recipe input at full count (Copper - Axe: 2 Copper ingots and a Stick); binding, glue, dye, rivets and nails are used up. Each crafted piece rolls a bonus by Crafting skill: -50 % at 0, -10 to +10 % at 24, +50 to +100 % at 100, on damage or armour, durability and dulling.
- 3 Dec 2026 (R-COMBAT-HIT-FELT): hits must be felt: knock back, sound, red at the screen edges.
- 3 Dec 2026 (R-COMBAT-DODGE): Control plus a direction dodges; no duck.
- 22 Nov 2026 (R-CORE-NO-DEATH, rule): at 1 HP you take no more damage.
- Standing: weapon roles and ladder in s3.6 below (category approved 12 Nov 2026).

## Standing rulings
Each line is in [RULINGS.md](../../RULINGS.md); search it for the key.
- R-ITEM-DECONSTRUCT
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

## To pull in
Material for this category that still lives elsewhere (Dave 5 Dec 2026: "anything spread out in other documents should eventually be pulled into the proper documents"). Move it here in later docs PRs and leave a pointer in the old place.
- Master items Appendix A.weapon (generated row list): [DYNASTY_MASTER_ITEMS.md](../DYNASTY_MASTER_ITEMS.md)
- Bow aiming: [bow_aim_design.md](../bow_aim_design.md)
- Melee numbers: data/items/melee.json; bow: data/items/bow.json
