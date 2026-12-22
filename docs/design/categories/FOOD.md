# Food designs

Wild food, cooking, preserving, serving and food effects.

Category design document (Dave, 5 Dec 2026; R-TEAM-CATEGORY-DOCS). Add each new thought of Dave's in his words with its date, and each decision with its date; newer lines win. A ruling also goes to `docs/RULINGS.md` by its procedure. Index: [Category design documents](INDEX.md).

## Dave's thoughts
None recorded here yet; his words so far are in the rulings below.

## Decisions
- 1 Dec 2026 (R-FOOD-COOKED-FRESH): cooked food starts 100% fresh if cooked before it rots.
- 3 Dec 2026 (R-FOOD-FIRE-OR-POT): few things cook straight on a fire (meat, fish, roots, nuts); most go in a pot or pan.
- Standing: cooking stations, preservation, serving platters and food effects as s3.12 and s3.14 to s3.16 below; stations as [COOKING_STATIONS.md](../COOKING_STATIONS.md), which replaces s3.12's cookware part.
- 5 Dec 2026 (Dave): keep every plant; review any unused plant for a purpose. Plant fibre comes several ways; some plants are medicinal, some herbs, some edible. (See [Materials](MATERIALS.md).)
- 5 Dec 2026 (R-ITEM-PURPOSE, PROVISIONAL PURPOSE-1): more wild plants are food, eaten raw like dandelion leaves (vitals.json food): lettuce 15 kcal (the garden crop could not be eaten), dandelion flowers 40, hawthorn blossom 20, rose petals 10, brinebells 20, tideglass fronds 30. Quenchbell heads (50 mL) and pilgrim's cup water (250 mL) are drinks. Elderflowers, mugwort and truthsage brew into Herbal tea. Roots, caps, bulbs and berries were already eaten by their name.

## Standing rulings
Each line is in [RULINGS.md](../../RULINGS.md); search it for the key.
- R-FOOD-COOKED-FRESH
- R-FOOD-FIRE-OR-POT
- R-SURV-DRYING
- R-FARM-WILD-CARROT

## Open questions
- Cactus pads (prickly pear, proposal from the plant purpose review (R-ITEM-PURPOSE)): real nopales are a good food once the spines are scraped off and they are cooked. Needs a prepared or roasted pad item: Dave's call.
- Honey flowers (heather): bees and honey need a hive, which the game does not have yet. Proposal: keep for a future beehive.

## Detail (moved from the master items catalog, 5 Dec 2026)
The sections below were moved here word for word from `DYNASTY_MASTER_ITEMS.md`, keeping their numbers so older references still find them; the newer lines in Decisions above win where they differ.

### 3.12 Cooking and food preparation [D12] — OWNER APPROVED CATEGORY

> **SUPERSEDED IN PART, 17 Nov 2026 (Dave, Game Director):** "We dont use things like pots pans and griddles we use cooking stations", and "if you have documents that suggest or say cookware thay were mistakes made by the ai." Everything below that calls for hand cookware (Clay Griddle, Campfire Roasting Spit, Iron Grill Grate, Iron Frying Pan, Iron Cauldron, the Copper Pot as a cooking vessel, "attachable cookware", kept equipment) was an AI drafting mistake and is void. Dave named the stations instead: a brick **Grill**, a **Cooking pot** (a cauldron hanging on a chain from an iron frame), the **Food preparation table** (already built) and a **Griddle** station (a flat iron griddle on iron legs over an open fire). The six cookware items are retired and their cooking moved to those stations; the Hand mill became a placed station the same day. The live design is docs/design/COOKING_STATIONS.md. The Food Preparation Table, the prepare-then-cook rule, the Fireplace Cooking Crane and the 16 prepared foods below still stand.

**Owner authority:** Dave accepted ChatGPT's complete Cooking & Food Preparation Proposal 2 (“sounds good”), after directing the Food Preparation Table and a two-stage cooking workflow. This is **category design approval ONLY**. The full Master Items Catalog is not approved, and no recipes, gameplay files, merge or Godot implementation is authorized. New item IDs and structure states are assigned only at later authorized implementation. Keep existing finished-food item IDs stable.

**Existing cook stations retained (NOT ADD):** Campfire (existing placeable kit #8); Campfire Pot (existing structure #255); Clay Hearth (existing structure #257, already has roasting spit); Oven (existing structure #267). Existing Fireplace #514 stays primarily light/warmth, becomes cook-capable only with the approved Cooking Crane. Existing utensil items retained: Clay Pot #40, Copper Pot #835 (future), Wooden Bowl #39, Hand Mill #344, Mortar & Pestle #807, and existing knives as cross-listed **non-kitchen** tools. Exact cross-category totals must not count these twice.

**Seven new cooking equipment definitions (ADD):**

| Approved new item | Design role and station relationships |
|---|---|
| **Food Preparation Table** | **Required station** to assemble/mix/knead/shape food into actual uncooked/prepared item outputs; visually wooden table with built-in cutting board, kitchen knives and rolling pin; recipe UI and station-local sourcing; these kitchen implements are NOT individual tool or ingredient items |
| Clay Griddle | Suitable cooking surface for hearth/fire flatbreads, cakes and light frying |
| Campfire Roasting Spit | Basic Campfire attachment for larger meat roasting; distinct from the existing built-in Clay Hearth spit |
| Iron Grill Grate | Campfire/hearth grill attachment for multiple fish/meat/vegetables |
| Iron Frying Pan | Reusable cooking vessel for eggs, fritters, fish and similar fried meals |
| Iron Cauldron | Reusable large-batch vessel for stews and communal meals |
| Fireplace Cooking Crane | Smithy-made **add-on** to existing Fireplace #514, enabling suitable hanging-pot cooking, not a new standalone fireplace or station |

The griddle, spit, grate, pan and cauldron should be **equipment or compatible attachments**, not five gratuitous standalone cooking stations; only the Food Preparation Table is a new independently placeable food-preparation station. Attachment/vessel compatibility with Campfire, Campfire Pot, Clay Hearth and Oven must be explicitly modeled. Preserve original structure IDs/states and workstation-level inheritance. The Cooking Crane attaches to Fireplace #514.

**Sixteen new tangible prepared/uncooked food items (ADD):**

| New item | Final cooking destination; existing cooked output ID stays unchanged |
|---|---|
| Unbaked Flatbread | Clay Hearth or Clay Griddle → Flatbread #273 |
| Unbaked Rye Flatbread | Clay Hearth or Clay Griddle → Rye Flatbread #388 |
| Unbaked Garlic Flatbread | Clay Hearth or Clay Griddle → Garlic Bread #404 |
| Unbaked Honey Loaf | Oven → Honey Loaf #274 |
| Unbaked Trail Bread | Clay Hearth or Oven → Trail Bread #189 |
| Unbaked Oatcakes | Clay Griddle or Clay Hearth → Oat Cakes #405 |
| Unbaked Chestnut Cakes | Clay Griddle or Clay Hearth → Chestnut Cakes #183 |
| Unbaked Apple Pie | Oven → Apple Pie #452 |
| Unbaked Fish Pie | Oven → Fish Pie #402 |
| Unbaked Venison Pie | Oven → Venison Pie #401 |
| Uncooked Meatballs | Campfire Pot or Iron Frying Pan → Meatballs #837 (future) |
| Uncooked Sausages | Campfire Pot or Iron Grill Grate → Sausage #804 |
| Uncooked Meat Skewers | Campfire or Iron Grill Grate → Meat Skewer #803 |
| Uncooked Mushroom Skewers | Campfire or Iron Grill Grate → Mushroom Skewer #180 |
| Uncooked Crab Cakes | Clay Griddle or Iron Frying Pan → Crab Cakes #397 |
| Banana Fritter Batter | Clay Griddle or Iron Frying Pan → Banana Fritter #411 |

**MANDATORY owner rule (overrides previous recipes):**
1. **Prepare → Cook** only when food needs assembly, dough forming/kneading, shaping, stuffing or comparable processing. Food Preparation Table outputs inventory items, with identity/condition/spoilage, that can be stored/transported; proper cooking station consumes the **prepared output**, not all original ingredients a second time. Existing finished recipe IDs and final food IDs are preserved, recipes revised only at implementation.
2. **NO personal carried knives or separate chopping board/rolling-pin items for cooking**, and **NO inventory-only hand food preparation**. The Table visibly incorporates knives, cutting board and rolling pin and supplies their functionality. User explicitly says knives are used to skin animals, not to prepare food; keep existing tools' other approved non-cooking roles.
3. Simple food that needs no advance assembly can be cooked **directly at an appropriate food station**, such as fish over a campfire, water boiling in a pot, or simple soups in a pot. Avoid forced prep for each basic food and avoid meaningless duplicate intermediate items. Existing cook recipes are audited to route assembled foods via the Table and to correct unsuitable cooking destinations, e.g. Omelette currently at Campfire Pot → proper pan when supported.
4. Station prerequisites: real heat/fuel, attachable cookware, appropriate batch volumes, safe input sourcing from approved station storage. Prepared food may spoil, burn, undercook or overcook as applicable to the approved future systems. Include realistic cooking safety without simulating knife cuts or detailed food-chopping animations.
5. Cooking progression: basic Campfire + Campfire Pot, Clay Hearth, Oven; upgraded Fireplace + Cooking Crane; equipment allows grilling/frying/communal batches. No arbitrary mandatory iron gate for basic cooked survival meals. Table recipe UI, ingredient groups and local storage obey general workstation rules in s2.5.

**Exclusions:** No duplicate Cooking Kettle (pots suffice), Cooking Tripod (Campfire Pot built-in), Bread Oven (existing Oven), separate Baking Table/Kitchen Workbench (Food Preparation Table covers), dozens of per-metal pan tiers, separate ladle/spoon kitchen-tool requirements, or Cast-Iron Stove (already covered by existing cooking stations). Griddle/spit/grate/pan and Cauldron must offer **distinct methods**, not cosmetic duplicates.

**Approved counts:** **7 new equipment/add-on item definitions + 16 prepared-food item definitions = 23 ADD**. Existing cooking stations and vessels are cross-listed, **not** new ADD. Food items database currently includes 116 total items (not 116 prepared dishes); do not conflate ingredient and cooked meal counts. Audit recipes and station compatibility but DO NOT implement them until full catalog approval and a separate explicit implementation authorization.

**3.12 reconciliation against the data (Claude, 12 Nov; desk review of `items.json`, `recipes.json`, `blueprints.json` and `structures.json` on dev `7f8aabf4`):**

| Check | Finding | Result / resolution |
|---|---|---|
| Ids and names | Every retained station and utensil and all 16 target foods exist under the numbers given: 8, 255, 257, 267, 514, 40, 835 (FUTURE), 39, 344, 807, and foods 273 to 411 (Meatballs 837 is FUTURE). `items.json` has 116 `food` rows: 108 live, 7 FUTURE and 1 retired (56). None of the 23 ADD names clashes with an existing row. | PASS. The item rows stay KEEP. Only their recipes change (s7 item 18). |
| Recipe routes | The live recipes for the 16 targets make each food in one step at `clay_hearth`, `oven`, `campfire` or `campfire_pot` (Meatballs at `campfire_pot` is FUTURE). Some destinations change, all as approved: Crab cakes (now `campfire`) and Banana fritter (now `clay_hearth`) move to the Griddle or Pan; Mushroom skewer (now `clay_hearth`) moves to the Campfire or Grill. Herb omelette and Egg-nettle fry move from `campfire_pot` to the Clay Griddle or the Iron Frying Pan (rule 3 "proper pan"; the Griddle keeps them pre-iron under rule 5). | PASS. Recorded for the recipe rewrite. |
| **Hand-made foods** | Three live or FUTURE recipes make food by hand from the pack: Nut cake (`energy_bar` 51; nuts and nectar), Fruit juice (fruit and water) and Butter (milk; FUTURE). Rule 2 forbids food preparation from the pack alone. | **CONFLICT.** RECOMMEND: Nut cake and Fruit juice move to the Food Preparation Table, with no intermediate because neither is cooked. Butter stays FUTURE with dairy. DELEGATED default. |
| **Pre-iron progression** | Today Flatbread, skewers, oat cakes and the other breads need only a clay hearth or campfire, and no metal. If the Food Preparation Table were a board table like the Fine furniture (Hardwood Boards need a saw, s3.5), every prepared food would move behind the first saw. That breaks rule 5. | **RECOMMEND:** the Table is a Hammer blueprint of logs and twine, like the Log - Table 631 (3 logs, 2 twine), with no Planks or boards. Its knives and board are visual only. Basic bread then stays pre-metal. |
| Pre-iron destinations | Each of the 16 prepared foods has at least one non-iron finish: Clay hearth, Clay griddle, Oven, Campfire or Campfire pot. The Oven costs brick, clay and stone. | PASS. The iron Pan, Grate, Cauldron and Crane only add methods. |
| **Uncooked Meatballs** | Counted ADD, but its only finish, Meatballs #837, is FUTURE (recipe 396 is locked, and the #837 tooltip still names the FUTURE Copper pot). Ploughman's Board is held FUTURE for the same kind of reason. | RECOMMEND: Uncooked Meatballs and Meatballs #837 go live together, with #837 finished at the Campfire Pot or Iron Frying Pan as [D12] routes it, so the count is unchanged. DELEGATED default. |
| Where food data lives | `tools/gen_dishes.py` rewrites the 57 dish rows in `items.json` (and their recipes, vitals and spoilage) from `dishes.json` on every run. | Recipe rewrites for generated dishes, and any new per-food field, go through `dishes.json` and the generator, or a separate data file keyed by item id, never hand edits to generated rows. |
| Attachments | Ordinary workstation add-ons such as Workbench Vice/Tool Rack remain separate where approved. **Smithy bellows/quencher are integrated tier features** (Master's quencher, Improved's forge/bellows) rather than standalone crafting-level add-ons. Existing code's `addon_of` support does not authorize reintroducing retired smithy add-on pieces. | Cooking attachments keep their own separately approved workflows. |
| Preservation recipes | The live smoker, drying rack, preserving jar, salted fish, sauerkraut and jam recipes. | Changed under [D14, D17] (s3.14, s7 item 21). |
| Name style | The names use title case ("Unbaked Flatbread", "Iron Frying Pan"). | Implementation applies sentence case and the material prefix: "Unbaked flatbread", "Iron - Frying pan", "Clay - Griddle", "Food preparation table". Nothing is renamed here. |

**Food preservation:** workflow [D14] and roster [D17] approved (s3.14).

### 3.14 Simplified food preservation [D14 workflow; D17 roster] — OWNER APPROVED (DESIGN ONLY)

**Owner process decision, binding [D14]:** Dave approved a simplified, single Food Preparation Table → finish workflow, with **two** possible finishes and no busywork. For cooked, smoked and dried foods, prepare only when needed and then finish at an appropriate existing Campfire/Oven/Smoker #777/Drying Rack #775/Cooking Pot. For sealed pickled and fermented foods, players can prepare **large batches** and **they passively mature into Ready after enough in-game time**, without re-opening, shuffling between stations or clicking each one. Owner's example expressly permits **hundreds of jars** when materials and storage actually exist.

**Owner roster decision, binding [D17]:** keep the existing placed **Preserving Jar #830**; do **not** add a Sealable Preserve Jar. **ADD Smoked Meat and Dried Mushrooms.** Do not add Dried Herbs or Cured Olives. Bulk preservation and passive maturation use existing item definitions, with no duplicate jar or food rows.

**Minimal rules [D14]:** Maturing → Ready → Spoiled, real ingredient consumption, per-batch ready time and shelf life, save/replication/warehouse-mobility persistence; no per-frame fermentation simulation; no resetting age on stacking, moving or splitting. Real prep happens at the Food Preparation Table [D12], not with carried knives. Direct Drying Rack use for plain fruit stays. Jam and other heat-processed preserves still require cooking; sealed raw sugared fruit is never treated as stable.

**Existing equipment and foods, KEEP:** Drying Rack #775; Smoker #777; Preserving Jar #830; Root Cellar #832; Storage Jar #781; Barrel #649; Cheese Press #844 (FUTURE). Jerky #406, Salted Fish #407, Smoked Fish #185, Dried Berries #408, Dried Apples #450, Dried Figs #456, Fruit Leather #184, Sauerkraut #409, Pickled Vegetables #834 (FUTURE), Plum Jam #453, Preserved Damsons #455, Berry compote, Apple sauce; dairy rows stay FUTURE.

| Status | New row [D17] | Process and role |
|---|---|---|
| ADD | **Smoked Meat** | Raw meat and salt at Smoker #777, one step. A heavier Main Meal joint (more kcal and weight per item) that keeps well and feeds the Roast, Mixed Grill and Charcuterie boards. Jerky #406 stays the light travel snack from the Drying Rack, with less kcal per item; the data records the difference. |
| ADD | **Dried Mushrooms** | One drying recipe per fresh mushroom (Mushrooms 551, porcini, chanterelles, morels, puffball) at Drying Rack #775. A light, long-keeping Fruit & Vegetables food and ingredient. It stays **out** of the `mushrooms` group (the group key 551 is itself a mushroom, so joining it would let it dry itself). Its uses are named directly: an extra Uncooked Mushroom Skewers recipe and the Harvest Platter. Mushrooms 551 and Puffball gain a shelf life so drying has a purpose. |

**Count: 2 ADD, 0 new stations.** Omitted by decision: Sealable Preserve Jar, Dried Herbs, Cured Olives; earlier omissions stay (Curing Tub, Butter Churn, Granary as an item, Prepared Meat Strips, Salted Meat, Smoked Sausage, Dried Fish, Salted Butter, Hard Cheese). The Granary is a storage layout [D13].

**Representation (delegated technical detail, Claude's design; no new IDs):**
- **Where sealing happens.** [D14] puts preparation at the Food Preparation Table; where a food needs cutting or mixing first, that is done there. Sealing is the one finishing step at #830. Sauerkraut and pickles need no prep (whole cabbage or vegetables, salt, water), so they go straight to #830 under [D14]'s own rule that direct station use is fine where no prep is needed.
- **The Preserving Jar #830 stays the sealing station.** It is a placed station with no inventory. Its passive recipes (Sauerkraut, recipe 271; Pickled Vegetables, recipe 393, FUTURE) take the real ingredients and give the finished food's own stack (Sauerkraut #409). The jar vessel is part of the food, as today: "a jar of sauerkraut" is one Sauerkraut. No vessel item is made, consumed or returned, so nothing can be duplicated.
- **Maturing.** Each passive recipe has a `ready_age`, read against the stack's existing spoilage age (`wear`). Below it the stack shows *Maturing* and cannot be eaten; at it the stack shows *Ready*; it spoils later at its normal shelf life, which must exceed `ready_age`. The age is never reset. The live clock is scaled by place and season, so a root cellar or winter slows ripening as well as spoiling; this is the simplest sound reading of Dave's "enough in-game time" and needs no new field.
- **Merging.** Stacks never merge across `ready_age`, so a Maturing stack cannot join a Ready one (today's rule merges within 10% of shelf life).
- **No shortcuts.** A passive recipe's output always starts at age 0, and sealing refuses inputs below half freshness, so old produce is not turned into instant Ready food. A Maturing stack cannot be eaten, used as an ingredient, drawn by stations or sold.
- **Long shelf lives.** Shelf life × `gentle_mult` must stay under the `wear` cap (6553.5 game hours); validation checks it (Pickled vegetables and Keeping apple exceed it today).
- **Bulk.** One craft at #830 makes a batch: a batch-size choice (for example ×1, ×10, ×50) multiplies the real inputs and outputs. #830 has no inventory, so output goes to the pack and then nearby containers, and the batch is capped by the free space there. 200 portions of Sauerkraut is 20 stacks of 10, with one timer per stack, not per portion. Any station inventory built later (s2.5) is a container kind with its own `place_mult` row, so food ages there too. Batch size limits are tuning (s5).
- **Heat rule.** Berry compote (102), Apple sauce (283), Plum jam (285) and Preserved damsons (287) are cooked preserves: their recipes move from the unheated #830 to the Campfire Pot or a cooking pot, and they are Ready when cooked. Only fermented and brined foods mature at #830.
- **Where stacks age:** wherever they are stored. New containers and vehicle or ship cargo need `place_mult` rows and must join the ageing loop (s3.13).

**Detailed process and test plan:** [FOOD_PREPARATION_PRESERVATION_SERVING.md](../FOOD_PREPARATION_PRESERVATION_SERVING.md) §§2,4–5. Workflow [D14] and roster [D17] are decided; batch limits, `ready_age` values and capacities are tuning (s5).

### 3.15 Functional Serving Platters and prepared food boards [D15] — NINE OWNER-APPROVED RECIPES

**Owner decisions, now final for this category:** Dave wanted **one reusable Serving Platter** that can display a named, actual prepared food platter from inventory on a dining table, where servings can be eaten and visible contents diminish. He specifically told ChatGPT to merge repetitive boards; the final 9-item list was shown and he said "**sounds good**." The earlier proposed 20 and 15 names are SUPERSEDED by exactly **nine** named food-board recipes below. No separate platter object per food variant.

| Status | Owner-approved final prepared food item | Role / ingredient compatibility |
|---|---|---|
| ADD | **Seafood Platter** | Cooked fish, shellfish and crab; includes former Fisherman's Board / Smoked Fish Board / Coastal Feast concepts |
| ADD | **Roast Platter** | Distinct roast meat with roots and vegetables; absorbs Roast Dinner, Hunter's Feast, Grand Banquet and former separate Roast Beef Platter. Use existing generic Roast Meat #69 / Rosemary Joint #275 / Roast Beast #191; a *beef variant* is possible only when a real beef source is approved |
| ADD | **Mixed Grill Platter** | Cooked sausage, meat skewers, mixed grilled meats; absorbs Sausage Supper |
| ADD | **Charcuterie Board** | Cured meats, jerky, sausage and appropriate preserved sides; absorbs Traveller's Board |
| FUTURE (new) | **Ploughman's Board** | Bread, cheese and pickles; existing Cheese #418 and Pickled Vegetables #834 are FUTURE and must be genuinely available before recipe use; absorbs Bread & Cheese Board |
| ADD | **Harvest Platter** | Roasted vegetables, roots and mushrooms (seasonal vegetable display) |
| ADD | **Tavern Supper Board** | Prepared savoury pies, bread and vegetable sides |
| ADD | **Breakfast Platter** | Eggs, oatcakes and sausage |
| ADD | **Dessert Platter** | Apple pie, sweet breads/cakes and fruit; absorbs Orchard Fruit Platter, Sweet Treats Board |

**One additional ADD: Serving Platter** (generic reusable physical carrier to place and remove a prepared board on any compatible existing dining table). The prepared food board is crafted at the **Food Preparation Table [D12]** from real prepared ingredients and becomes a tangible inventory item. Placing consumes no extra food; eating removes real portions, visual mesh/fullness changes, leftovers and carrier can be recovered, and spoilage/ownership/save/network continuity persist. Food cannot be duplicated by moving, loading, consuming or picking up. Actual ingredient availability and nutrition effects are checked by later implementation; do not invent missing livestock or skip future flags.

**Final [D15] roster count:** **8 ADD food board rows + 1 FUTURE food board row + 1 ADD reusable Serving Platter = 9 new ADD and 1 new FUTURE.** Nine distinct edible boards, not 9 carrier objects. Earlier 20/15 recipe rosters were drafts and MUST NOT be counted in totals or carried into recipe generation. These rows are owner-approved **design**, not permission to edit JSON, code, recipes or merge.

**Board representation (DELEGATED default):** a board stack's count is its remaining portions. Placing moves the stack into the placed platter's inventory, and picking up returns it. A board's shelf life is set at assembly from its shortest-lived ingredient. Each portion eaten counts as one food of the board's group (s3.16), so it refreshes that group's effect but never stacks it. Boards can be eaten from the pack; the Serving Platter only displays them. Display on a table needs a table-surface attach point and a placed-platter structure with its own inventory (new code). NPC diners need an NPC hunger system, which does not exist, so NPC eating is FUTURE. The Serving Platter still needs a material and station; RECOMMEND a wooden recipe like Wooden bowl #39. Before the first saw no dining table can be built, so the Food Preparation Table also serves as a display surface.

**Reference:** [FOOD_PREPARATION_PRESERVATION_SERVING.md](../FOOD_PREPARATION_PRESERVATION_SERVING.md) §3. The future systemic effects are in §3.16 [D16].

### 3.16 Temporary food effects and training XP [D16, D17] — OWNER APPROVED; INITIAL PLAYTEST VALUES SET

Dave directed that meals have meaningful, temporary effects related to their ingredients and tier, and *specifically* that food can improve XP earned during training and skill use, while ordinary grains/bread provide energy but no XP boost; sweets grant fast energy and may carry an XP-gain penalty. This is game design, not a medical or real-life nutrition claim.

**Keep a small number of effects, reuse existing character systems, no new permanent skill/attribute bars:**

| Food profile | Owner-directed temporary effect (initial values in the [D17] table below) | XP treatment |
|---|---|---|
| **Protein-rich** (meat, fish, eggs) | Physical work/endurance and reduced strain/exertion as appropriate | **More FITNESS XP from actual physical activity**; Dave's **+20% Fitness XP** example is the tier 3 initial value [D17] |
| **Red-meat / hearty roast** | Temporary health regeneration / recovery where appropriate, along with protein benefit | Fitness-training XP may apply as the meal's chosen XP profile; avoid automatically stacking separate XP bonuses |
| **Bread / grain / potatoes** | Useful short-term energy and stamina; baked meals may support movement or exertion recovery | **No training XP bonus simply for carbohydrates** |
| **Fruit / vegetables** | Sustained recovery, hydration/comfort or mild endurance consistent with existing vitals | No automatic XP multiplier unless part of a genuinely higher-tier balanced meal |
| **Sweets / desserts** | **Fast, short-lived energy boost** and/or rest comfort | **Possible temporary XP-gain reduction**, a deliberately game-like tradeoff; value/duration to tune |
| **Balanced higher-tier prepared meal / banquet** | Better, longer-lasting combined usefulness grounded in ingredients | **Optional bonus to ALL actively earned skill XP**, including Fitness only once (no double multiplication); this is owner-suggested and requires balancing |

**Progression:** simple low-tier foods grant small or short effects; quality/complex recipes offer larger or longer effects within caps. Recipe tier, not arbitrary mystical labels, decides the strength/duration. Do **not** permanently increase Fitness stat, skill ranks or XP when food is consumed. Existing Fitness + training XP is a separate established system. For Fitness's delayed daily XP payout, multiply **at each qualifying effort XP earning tick**, not at the midnight payout: eating immediately before midnight must not multiply an entire day's XP. Likewise, skill XP boosts apply only at the moment an actual skill earns XP.

**Three simultaneous food effects, DIFFERENT food groups, per Dave's follow-up:** allow **up to three active benefits from three different groups**, not three roasts/dinners or three desserts. Proposed practical grouping: **Main Meal** (roasts/stews/fish), **Bread & Grains** (bread/potatoes/porridge), **Fruit & Vegetables**, **Dessert**, **Beverage** (initially the existing teas and Fruit juice [D17]; coffee and other drinks may be added later). Any combination of up to 3 different groups is valid; Dave's examples include **Roast + Coffee + Dessert** and mixed meal/snack/drink configurations. An item has ONE primary group for slot compatibility (DELEGATED default: a board's group follows its main content, so the Dessert Platter is Dessert, the Harvest Platter is Fruit & Vegetables and the other seven are Main Meals). A new item in an already active group **replaces that group's prior effect**; a food from a fourth group while three are active prompts a simple replace-one choice. Each active food has its own timer. Normal hunger/calories still work independently from effect slots; eating does not arbitrarily stop hunger relief.

**Decided [D17]:**
- **Every food effect, benefit or penalty, is temporary** and lasts only its stated duration. The permanent Fitness training cost of the energy aids (`vitals.json energy_aids` and `_fitness_cost`, Dave's 21 Oct rule) is removed. DELEGATED defaults derived from [D17]: Nut cake (`energy_bar`) becomes a Dessert, with quick energy and the temporary dessert XP penalty; Herbal tea, Nettle tea and Magic tonic (FUTURE) become Beverages that keep their energy lift. Instant energy (energy aids and Desserts) is given only when that group's slot is newly filled or its timer has run out, so it cannot replace sleep; the amount comes from the Dessert table below for every dessert, so Nut cake (3 ingredient kinds, tier 2) gives +12 and its `energy_aids` energy changes from 25 to 12 to match Dave's accepted values.
- **Beverages are the existing teas and Fruit juice 806.** No coffee exists yet. DELEGATED defaults: Stomach, Chamomile and Willow bark teas keep their cure when the player is sick and give the Beverage effect at any time, so they are no longer refused when healthy. Energy-aid teas are no longer refused when the player is rested; they then give only the Beverage effect.
- **Initial playtest values** are the table below (accepted by Dave as starting values, not permanent balance).

**Delegated technical facts:** Rested's `skill_gain_mult` (1.00 to 1.10 by tier) applies only to skill practice, never to Fitness XP. Three slots, their timers and the HUD are new character, save and protocol state; the Rested record holds only one level and one end time. A food multiplier in the Fitness tick and instant energy from ordinary food are new code.

**Initial playtest values [D17]** (game hours; 1 game hour = 2.5 real minutes). Tier counts ingredient kinds over the whole chain (preparation plus finish, so a pie keeps its tier after [D12]) and is stored as a data field: T1 1–2 kinds, T2 3 kinds, T3 4+ kinds and boards. Foods outside `dishes.json` (jerky, teas, juice, Smoked Meat) get their tier in the same field. Board tier 3 is an initial value to retune in playtest.

| Group | T1 | T2 | T3 | Hook |
|---|---|---|---|---|
| Main Meal | Fitness XP +10 %, 2 h | +15 %, 6 h | +20 %, 12 h; a balanced T3 board may give all-skill XP +10 % instead | Fitness tick and skill `practice`. Red-meat and hearty mains also get `regen_mult` ×1.05 / ×1.10 / ×1.10. |
| Bread & Grains | energy drain −10 %, 4 h | −15 %, 8 h | −20 %, 12 h | `exhaustion_mult`. No XP. |
| Fruit & Vegetables | health regen ×1.05, 4 h | ×1.10, 8 h | ×1.15, 12 h | `regen_mult`. No XP. |
| Dessert | +8 energy at once | +12 | +15 | XP −5 % for 1 h, on its own timer. |
| Beverage | hunger and thirst drain −5 %, 2 h | −10 %, 4 h | — | `hunger_thirst_mult`. No XP. Medicinal teas also cure. |

**Hot dishes (G2, 22 Dec 2026; Dave: "Better meals give warmth, stamina or speed"):** a food marked `hot` (17 stews, soups, porridges, the feast roast, venison pie, pea soup and turnip mash: `cooking.json warms` 18 or more) also cuts the cold stress while its slot runs, by its tier: x0.85 / x0.80 / x0.75 (`hot_cold` in the Main meal, Bread and Fruit and vegetables rows). The strongest hot dish counts; the cut is the larger of it and the bed x Rested cut, never the product. Stamina is Bread's energy drain. No speed effect (coordinator 22 Dec 2026: leave movement alone). Values are thread picks, open to Dave's change.

**Better cooks (G2, 22 Dec 2026):** a dish with a profile made at a heat station (`cooking.json fresh_stations`) carries a cook bonus (slot instance `cook`) of 10 % per 20 Cooking skill, up to +50 % at 100, no roll. Its effect lasts that much longer; the strength stays by tier. Not for Desserts (a longer Dessert is only a longer XP penalty). Dishes with the same bonus stack. Roasts on a fire and NPC-made food stay plain. `food_effects.json quality`; thread picks, open to Dave's change.

**Combination rules (DELEGATED defaults with the [D17] values):**
- XP: the single best food XP bonus, minus any dessert penalty. Skill XP adds Rested (`skill_gain_mult − 1`), capped at +25 %. Fitness XP is food only, capped at +20 %. Both stay under the existing caps (Fitness `max_gain`, skill `day_cap_units`).
- Other multipliers: the larger of the food effect and the Rested or bed effect, never multiplied.
- The player is asked before a weaker food replaces a stronger effect in the same group. A declined fourth-group prompt gives calories only. Food with no effect profile (raw ingredients, salt) never touches a slot. Eating can still be refused at the stomach cap.
- Timers are saved with the character, kept through logout, and cleared on death.

**Anti-exploit minimal rules:** benefits from three different groups coexist; overlapping XP boosts do not multiply together. Use the **single strongest applicable XP-gain bonus** across active foods (and resolve any dessert penalty with one transparent rule at balancing time), without double applying “all skills” + “Fitness XP”. Don't permit eating 200 sweets to refresh stacked XP benefits. Durations, tiers and percentages start at the initial playtest values above and are retuned in playtest. Skill-specific XP schemas are not all present yet; apply the same shared earned-XP hook when they exist rather than hand-coding a rule per food or skill.

**In-world nutritional guides [D17: approved; NPC dialogue and readable books; implemented when the supporting systems exist]:** NPCs (innkeepers, cooks, hunters, trainers, healers, sages, merchants) and readable books can **teach suitable THREE-GROUP meal combinations** for different professions/playstyles. E.g. fighter/warrior: roast + bread + tea for Fitness training and energy; scholar/wizard: fish + fruit + tea for long study or future caster-focused skills; builder/miner: stew + grains + beverage for work/recovery. These examples are illustrative: final guide text must describe only effects in the approved tuning at that time, and no study, magic or caster skill exists in `skills.json` today. **Do not invent mana, magic XP or coffee availability** if those systems/items are not defined. Guides explain *existing actual effects* and suggested combinations, not hard class restrictions or secret new buffs; any player can experiment and receive the same results whether or not they read a guide. Learned tips may be remembered in the character's personal recipe/knowledge journal (future capability; `field_journal_design.md` currently concerns animals and is not permission to add another journal implementation). Readable guide books are a future content set: their item rows, recipes and where they are found are added in that later phase, held by the Bookcase [D13]; no book is mandatory, and there is no perk, hidden combo-bonus table or extra crafting step. Books/NPC dialogue are discovery and immersion, **not gameplay access gates**.

**Status:** design and initial values decided [D16, D17]; not implemented. No new food IDs represent buff levels; each food gets a `food_group` and effect tier as data (s7 item 20).

Preserved foods keep today's rows; [D17] adds Smoked Meat and Dried Mushrooms (s3.14). Food recipes change under [D12], [D15] and [D16] (s7 items 18 and 20); medicine and coins are untouched (Appendix A).

## To pull in
Material for this category that still lives elsewhere (Dave 5 Dec 2026: "anything spread out in other documents should eventually be pulled into the proper documents"). Move it here in later docs PRs and leave a pointer in the old place.
- Master items Appendix A.food (generated row list): [DYNASTY_MASTER_ITEMS.md](../DYNASTY_MASTER_ITEMS.md)
- Cooking stations: [COOKING_STATIONS.md](../COOKING_STATIONS.md)
- Food preparation, preservation and serving: [FOOD_PREPARATION_PRESERVATION_SERVING.md](../FOOD_PREPARATION_PRESERVATION_SERVING.md)
- Food storage audit: [FOOD_STORAGE_AUDIT_2026-11-12.md](../FOOD_STORAGE_AUDIT_2026-11-12.md)
- Food storage handoff: [CLAUDE_FOOD_STORAGE_HANDOFF.md](../CLAUDE_FOOD_STORAGE_HANDOFF.md)
