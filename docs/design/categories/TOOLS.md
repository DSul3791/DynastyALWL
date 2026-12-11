# Tools designs

Hand tools: axes, picks, shovels, hoes, saws, knives, hammers, whetstones; tiers, durability, repair and sharpening.

Category design document (Dave, 5 Dec 2026; R-TEAM-CATEGORY-DOCS). Add each new thought of Dave's in his words with its date, and each decision with its date; newer lines win. A ruling also goes to `docs/RULINGS.md` by its procedure. Index: [Category design documents](INDEX.md).

## Dave's thoughts
- 11 Dec 2026: "when you right click a tool or weapon you should have the option to deconstruct. you get back 100% of the materials that are in the actual item ... with a 0 skill you make tools with a minus 50% ... 24 ... between -10% and +10% ... 100% where you get a 50% to 100% bonus." Full words in R-ITEM-DECONSTRUCT.
- 5 Dec 2026: "copper tools hit the same as stone tools but they have much better durability and are fixable. stone tools should not be fixable they just need to break and you make new tools. copper can be fixed in the smithy." Full words in R-ITEM-COPPER-TOOLS and R-GOALS-TOOL-CARE.

## Decisions
- 11 Dec 2026 (R-ITEM-DECONSTRUCT, R-ITEM-CRAFT-QUALITY): right-click a tool, weapon or armour piece > Deconstruct gives back each recipe input at full count (Copper - Axe: 2 Copper ingots and a Stick); binding, glue, dye, rivets and nails are used up. Each crafted piece rolls a bonus by Crafting skill: -50 % at 0, -10 to +10 % at 24, +50 to +100 % at 100, on damage or armour, durability and dulling.
- 5 Dec 2026 (R-ITEM-COPPER-TOOLS, rule): copper hits the same as stone, lasts much longer and is fixed at the smithy. Stone tools are held together with twine: durability only, no repair, no sharpening; they break and you make new ones.
- 5 Dec 2026 (R-ITEM-COPPER-TOOLS, R-GOALS-TOOL-CARE): metal edged tools have sharpness and durability; a whetstone sharpens at a small cost in durability; an axe's sharpness scales its damage and a dull axe hits like a hammer. The goals teach sharpness at the first axe and why copper beats stone (PRs #2267, #2268).
- 3 Dec 2026 (R-ITEM-SAW-METAL, rule): no stone saw; the first saw is copper.
- 24 Nov 2026 (R-CRAFT-KEPT-TOOL): a kept tool counts anywhere in the pack or on the hotbar.

## Standing rulings
Each line is in [RULINGS.md](../../RULINGS.md); search it for the key.
- R-ITEM-DECONSTRUCT
- R-ITEM-COPPER-TOOLS
- R-GOALS-TOOL-CARE
- R-ITEM-SAW-METAL
- R-CRAFT-KEPT-TOOL

## Open questions
None open.

## Detail (moved from the master items catalog, 5 Dec 2026)
The sections below were moved here word for word from `DYNASTY_MASTER_ITEMS.md`, keeping their numbers so older references still find them; the newer lines in Decisions above win where they differ.

### 2.1 Tool ladders and roles [R][B][D1]

| Family | Ladder | Role |
|---|---|---|
| Axe | Stone, Copper, Bronze, Iron, Steel | **First tool.** Fells trees (a large tree breaks into logs by itself, a small one into Firewood) and splits Wooden Blocks into Firewood anywhere. It never cuts a log into blocks (saws do). [WOOD] |
| Pickaxe | Copper, Bronze, Iron, Steel (the Stone Pickaxe is no longer a step; its disposition is [WOOD] W-12) | Metal mining: faster than a hammer on rock; a Bronze or better pick mines Iron. Early stone, Copper, Tin and Coal come from the Stone Hammer. [WOOD] |
| Shovel | Wooden, Iron, Steel (Stone retired [B]; no Bronze) | Digs, including bog iron. Renamed from "Spade" (Dave, 16 Nov 2026), ids and the tool class included. |
| Hammer | Stone (**second tool**), Wooden, Bronze, Iron, Steel | **"Hammer/Repair Tool" (top of the hammer menu): repair structures, place blueprints, or harvest stone and ore.** Hitting a structure repairs it (a failed or unneeded repair never damages it); hitting a rock or ore outcrop harvests it within the tool's capability (Copper, Tin, Coal, stone; not Iron ore) [WOOD]. Repair with any ordinary hammer, NOT War Hammers. Appropriate materials may come from carried items, nearby storage or nearby ground. Any metal hammer builds any tier. Smithy crafting uses built-in tools. |
| Hoe | Wooden, Stone, Iron, Steel (no Bronze) | Six modes: Flatten, Smooth (slope-preserving averaging), Pathen, Survey a Road (two stakes, pathfinding), Create Garden Plot, Plant. **14 Nov 2026 (Dave: "There doesn't actually need to be garden plots. It should just till the soil"): the hoe tills; gardening plots are built with the hammer.** |
| Knife | Stone, Bronze, Iron, Steel | **Completes the starter toolkit.** A weapon too; harvests carcasses progressively by repeated attacks. **Right click opens the knife blueprint menu** (simple wood or wood-and-twine furnishings and stations, incl. the Wood Carving Station); carving recipes keep a knife from the pack [WOOD]. Sharpened (metal). |
| Hand saw | **Copper (first, Primitive Smithy)**, Bronze, Iron, Steel | Cuts logs on the ground into Wooden Blocks, Planks or Hardwood Boards; same yields as the sawmill, slower; better saws are faster, never higher-yield [D1][WOOD]. |
| Sickle | Bronze, Iron, Steel (Stone retired) | Portable, precise harvesting. |
| Scythe | Bronze, Iron, Steel | Large-area harvesting. |
| Chisel | Bronze, Iron, Steel | Break, repair and sharpening follow the metal-tool rules. |
| Sewing needle | One reusable needle, no tiers | Sewing with consumed Thread; portable simple repairs. |

### 2.2 Durability, repair and sharpening [D1][R][C]

1. Stone tools are disposable and disappear at zero durability; no repair [D1].
2. **Primitive gear is disposable too [C]:** wooden tools (shovel, hoe, hammer), stone and flint weapons (Stone - Spear, Stone - Mace, Javelin) and the flint Scraper disappear on breakage. A thrown Javelin that survives the impact can be picked up again; a broken one is gone. Bows, shields and other wooden weapons keep their own durability values.
3. **The Bone - Needle [C]** is reusable across many sewing jobs (the Thread is consumed, not the needle). When it finally breaks it is replaced by crafting a new one by hand from bone, not repaired.
4. Metal tools break at zero durability and stay in the inventory, unusable [D1].
5. A broken metal tool is repaired at the same type of workstation where it was crafted, with appropriate materials, and only up to its remaining maximum durability [D1].
6. Sharpening restores sharpness to 100 % and permanently lowers maximum durability, in proportion to the sharpening [D1].
7. Portable whetstone sharpening and the stationary grindstone are separate mechanics. Whetstone: with accessible water, the player's eligible tools are sharpened automatically one after another, up to five real minutes for a fully dull tool, using nearby seating where there is some. Grindstone: faster, and an NPC can operate it [D1].
8. Sharpening applies to metal axes, pickaxes and knives, and to other metal edged tools where it fits (saws, sickles, scythes, chisels). It is not applied to hammers, hoes and shovels; those follow rules 4 and 5.
9. **Smithy workstation breakage:** each placed smithy has persistent durability, increased wear when higher-tier metal is forged on a lower-tier anvil, remains in place when it reaches zero and becomes unusable for normal crafting. Attempting normal access shows **"Needs repair"**. Equipped ordinary tool hammer **right-click → Repair** restores the smithy only if the required materials are carried, nearby in eligible storage, or lying on nearby ground per existing sourcing. War Hammers cannot repair. No material consumption on failed repair. Exact restoration and materials remain for balancing.

### 3.1 Tools

| # | id | Name | Status | Change |
|---|---|---|---|---|
| 6, 11, 222, 244, 297 | stone_axe, stone_knife, stone_hoe, stone_hammer, stone_pickaxe | Stone tools | UPDATE (APPROVED) | Disposable: remove `repair` and `edge`; disappear at zero. |
| 19, 221, 247 | wooden_shovel, wooden_hoe, wooden_hammer | Wooden tools | UPDATE (DECIDED) | Disposable: remove `repair`. |
| 293, 7, 313, 295 | hide_scraper, spear, stone_mace, javelin | Scraper, Stone - Spear, Stone - Mace, Javelin | UPDATE (DECIDED) | Disposable: remove `repair`; an unbroken thrown Javelin is picked up again. |
| 49 | sewing_needle | Bone - Needle | UPDATE (DECIDED) | The one reusable needle (27 live recipes keep it). Remove `repair` (1 Bone); a broken needle is replaced by recipe 29. |
| 45 | stone_shovel | Stone - Shovel | RETIRE (APPROVED) | Recipe 26 retires. |
| 298 | sickle | Stone - Sickle | RETIRE (APPROVED) | Recipe 187 retires; new sickles take new ids. |
| 459, 461 | bronze_axe, bronze_knife | Bronze - Axe, Knife | UPDATE (APPROVED) | Break, repair at a bronze-working station, sharpening. |
| 458, 33 / 34 | bronze_pickaxe, iron_pickaxe / steel_pickaxe | Pickaxes | UPDATE / FUTURE | As above; pickaxes gain sharpening. |
| 46 / 47 | iron_shovel / steel_shovel | Shovels | UPDATE / FUTURE | Break and repair; no sharpening. |
| 460, 560 / 561 | bronze_hammer, iron_hammer / steel_hammer | Hammers | UPDATE / FUTURE | Break and repair; role per 2.1. |
| 223 / 224 | iron_hoe / steel_hoe | Hoes | UPDATE / FUTURE | Break and repair; six modes (code). |
| 245 | hand_saw | Iron - Saw | UPDATE (APPROVED) | Crafted at the Improved Smithy from iron and wood (recipe 157); sawmill yields, slower; sharpening. Not the first saw [WOOD]. |
| new | | Copper - Saw, Bronze - Saw | ADD [WOOD] | Copper saw: the first saw, Primitive Smithy, smelted copper and a wooden handle, no sawn input. Rows and recipes: TREE_WOOD_TOOLS_DESIGN s6 W-1, W-2 (adopted, provisional; Dave adjusts after play). |
| 297 | stone_pickaxe | Stone - Pickaxe | UPDATE [WOOD] | No longer a required step: the Stone Hammer harvests stone and ore. Disposition W-12 (adopted, provisional; Dave adjusts after play). |
| 299 | scythe | Iron - Scythe | UPDATE (APPROVED) | Break, repair, sharpening. |
| 798, 799 / 800 | bronze/iron_chisel / steel_chisel | Chisels | UPDATE / FUTURE | Break, repair, sharpening. |
| 815 | whetstone | Whetstone | UPDATE (APPROVED) | Portable sharpening (2.2). |
| new | | Iron/Steel Axe and Knife, Steel Saw, Bronze/Iron/Steel Sickle and Scythe, and approved purposeful Copper tools | ADD / REVIEW | Keep useful original tool families; Copper items require tested ore/tool relevance and recipes. Bronze work at Primitive/Improved Smithy, Iron work at Improved/Advanced, Steel at Advanced/Master. No separate Stone Forge. |
| new | | **Copper tool item(s)** | ADD — CREATOR-APPROVED CAPABILITY | Primitive Smithy shapes functional Copper tools before Bronze and Iron. Decide exact useful roster, properties, input counts and stable numbers in the new catalog ledger; do not revive the old 'Copper tools are only future' instruction. |
| new | | Grindstone | ADD (APPROVED) | Stationary sharpening; NPC-operable. |
| 296 | obsidian_knife | Obsidian - Knife | FUTURE | Not in the ladder; stays parked (its material Obsidian 281 is future too). |
| 807, 344, 75, 260, 557, 12/542, 311, 668/669/892/893, 294 | | Mortar and pestle, Hand mill, Fishing rod, Fishing net, Wooden - Spyglass, Torch, Candle, lanterns, Steel - Striker (future) | KEEP | Unaffected. |

## To pull in
Material for this category that still lives elsewhere (Dave 5 Dec 2026: "anything spread out in other documents should eventually be pulled into the proper documents"). Move it here in later docs PRs and leave a pointer in the old place.
- Master items Appendix A.tool (generated row list): [DYNASTY_MASTER_ITEMS.md](../DYNASTY_MASTER_ITEMS.md)
- Wood system (axes, saws): [TREE_WOOD_TOOLS_DESIGN.md](../TREE_WOOD_TOOLS_DESIGN.md)
- Tier note: [wood_tier_note.md](../wood_tier_note.md)
