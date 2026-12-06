# Clothing designs

Everyday worn clothes, layers, warmth, wet clothes, and how clothes sound and look to others.

Category design document (Dave, 5 Dec 2026; R-TEAM-CATEGORY-DOCS). Add each new thought of Dave's in his words with its date, and each decision with its date; newer lines win. A ruling also goes to `docs/RULINGS.md` by its procedure. Index: [Category design documents](INDEX.md).

## Dave's thoughts
- 25 Nov 2026 (QA #11): "characters need to be able to craft or buy clothing geared towards stealth ... they should be able to crouch quietly wearing special boots and other clothing designed for silence."
- 5 Dec 2026, 1:25 PM Halifax: "different material is noisier or quieter than others. like a ghillie Suit probably makes a lot of noise moving normally but its really quiet when crawling and its really hard to see so it reduces your chances of being seen." "for crowd stealth you want an outfit that is nodescript, doesn't stand out and is very quiet as to not draw attention. so anything labeled as stealth should be plain and quiet. so we can see there are different types of stealth like stealth from animals while hunting or stealth from people when doing roguish stuff."
- 5 Dec 2026, on the tester idea "Clothes warmth: hide set reaches the same cap as wool and fur; soaked in wind everyone collapses": "clothes yes aggreed. wool is better at retaining heat when wet. we should have outerwear specificly for shedding the rain like an oiled cloak or hide cloaks. these will reduce the comfort penalties and possibly limit, reduce or stop you from getting wet from rain. walking in the water is still going to soak you."
- 5 Dec 2026, 2:04 PM Halifax, answering five questions: "1 lets figure out how clothing noise and stealth works first." "2. i would assume we use black die and use bronze buckles instead of shiny steel." "3. Yes" (a ghillie suit and soft quiet boots) "4. Yes. using a torch makes you very visible." "5. yes crouching or crawling makes your name tag invisible"
- 5 Dec 2026, 2:17 PM Halifax: "2 yes make clothing. clothing needs to be the first thing people make in the goals system."

## Decisions
- 5 Dec 2026 (Dave): each material has its own noise and visibility, and these can change with how you move and with the light.
- 5 Dec 2026 (Dave): kinds of stealth: from animals while hunting, from people when doing roguish things, and blending into a crowd.
- 5 Dec 2026 (Dave): anything labelled stealth is plain and quiet.
- 5 Dec 2026 (Dave, R-CLOTH-WET-WARMTH): warmth differs by material: each fabric has its own ceiling (hide 0.6, leather 0.7, wool 0.78, fur 0.85), wool keeps the most warmth when wet, and soaked in wind each piece loses warmth by its fabric (wool keeps over half, hide under a fifth). Outer cloaks shed rain (Oilcloth - Cloak, his "oiled cloak", 0.8; Hide - Cloak 0.6; Fur - Cloak 0.5; Fibre - Cloak 0.3; wool cloak and coat 0.2): slower and less soaking, so comfort falls slower. Water soaks you whatever you wear: wading by how deep the water is over the feet (none to 0.2 m, soaked through at 0.9 m), swimming at once. Numbers are the thread's picks, open to his change (`warmth.json` fabrics warmth_cap and wet_keep; `items.json` rain_shed).
- Standing: worn pieces stay on through death; layers and slots as s3.8 below; drying near heat is locked (R-SURV-DRYING).
- 5 Dec 2026 (Dave): yes to a ghillie suit and soft quiet boots; at 2:17 PM Halifax yes to their recipes and names in [Stealth gear](../STEALTH_GEAR.md). Built (see below).
- 5 Dec 2026 (Dave): work out how clothing noise and stealth work before anything is built.
- 5 Dec 2026 (Dave, "2 yes make clothing"): the clothing noise and stealth write-up is approved (R-CLOTH-STEALTH-GEAR). Built: noise and look by material for every worn piece (`data/items/clothing.json` stealth), the Ghillie suit (covers the legs too) and Leather - Soft boots. Recipes as he approved them at 2:17 PM; the stealth numbers are the thread's picks, open to his change. Clothing is the first thing a player makes in the goals.

## Standing rulings
Each line is in [RULINGS.md](../../RULINGS.md); search it for the key.
- R-HUD-INVENTORY-WORN
- R-GOALS-CLOTHING-FIRST
- R-SURV-DRYING
- R-SLEEP-WET
- R-CLOTH-WET-WARMTH
- R-COMFORT
- R-PLAYER-CRAWL
- R-SKILL-STEALTH
- R-CLOTH-STEALTH-GEAR

## Open questions
1. Models for the Ghillie suit and Leather - Soft boots (now recoloured looks and icons).
2. Crowd stealth waits for towns with crowds; plain undyed wool and linen are ready for it.
3. Dye (from the plant purpose review (R-ITEM-PURPOSE)): Plant dye and the dye plants (sunsilver leaves, and dye uses on St John's wort, elder, blackthorn and others) have no use. Proposal: dyed cloth and clothing colours (Black dye for stealth gear is made from iron and tannin, not from plant dye). Needs a dye step at the loom or tailor's table: Dave's call.

## Material values (built 5 Dec 2026)
Every fabric gets a noise value per way of moving and a look value for animals and for people by day and night; the loudest piece is what is heard, the outer layer is what is seen; capped so stance, cover and the Stealth skill still matter most. Full table and steps: [Stealth gear proposal](../STEALTH_GEAR.md). In short: grass and fibre are loud walking, quiet crawling and hard for animals to see; fur and wool are quiet; linen and undyed wool are plain but pale at night; oilcloth rustles; metal jingles and shines by day.

## Detail (moved from the master items catalog, 5 Dec 2026)
The sections below were moved here word for word from `DYNASTY_MASTER_ITEMS.md`, keeping their numbers so older references still find them; the newer lines in Decisions above win where they differ.

### 3.8 Clothing [D8] — OWNER APPROVED (NOT APPROVAL TO IMPLEMENT)

**Authority:** Dave explicitly approved ChatGPT's complete Clothing Proposal 1 together with prior category decisions. This is clothing-category approval only, not approval of the full Master Items Catalog or gameplay implementation. Separate from Armour [D7], with eight dedicated armour items cross-listed but not duplicated.

**Keep existing 24 non-armour clothing items with stable IDs:**

| Purpose | Existing item # and name |
|---|---|
| Primitive fibre | #60 Fibre - Skirt; #61 Fibre - Cloak; #62 Fibre - Sandals |
| Primitive hide | #63 Hide - Cloak; #64 Hide - Boots; #65 Hide - Hood; #66 Hide - Mittens; #305 Hide - Tunic; #306 Hide - Trousers; #307 Hide - Gloves |
| Everyday leather | #324 Leather - Cap; #764 Leather - Trousers; #765 Leather - Boots; #766 Leather - Gloves |
| Wool | #366 Wool - Tunic; #367 Wool - Trousers; #368 Wool - Cap; #369 Wool - Mittens |
| Linen | #370 Linen - Shirt |
| Fur | #371 Fur - Cloak; #372 Fur - Hat; #373 Fur - Boots |
| Climate/terrain | #768 Straw - Hat; #820 Snowshoes |

Retired Hide - Leggings #67 remains retired, redundant with Hide - Trousers. **Armour** #325 Leather - Jerkin; #327 Fibre - Gambeson; #326 Bronze - Helm; #328 Iron - Helm; #329 Iron - Mail shirt; #330 Steel - Helm; #331 Steel - Cuirass; #838 Bronze - Scale shirt are covered by [D7], not part of the 24 ordinary-clothing rows.

**Add these 17 ordinary clothing items (new distinct item definitions, numbers assigned at authorized implementation only):**

| Group | ADD item | Material and distinct use |
|---|---|---|
| Everyday | Linen - Trousers | Linen; breathable warm-weather legs |
| Everyday | Linen - Skirt | Linen; lightweight warm-weather garment |
| Everyday | Linen - Dress | Linen; one-piece body/leg coverage |
| Everyday | Wool - Dress | Wool cloth; warm one-piece body/leg coverage |
| Outer | Wool - Cloak | Wool cloth; everyday outer warmth |
| Outer | Wool - Coat | Wool cloth and Thread; fitted heavy cold-weather outerwear |
| Outer | Wool - Robe | Wool cloth; ordinary robe for civilians, scholars, clergy and mages (NOT automatically magic) |
| Outer/work | Oilcloth - Cloak | Linen plus suitable drying oil and finishing; rain-repellent, maintainable, not magic waterproof |
| Work | Linen - Apron | Linen; cooking, tailoring and household work |
| Work | Leather - Apron | Leather; sparks/abrasion protection for smithing/woodworking, not fireproof |
| Social | Tabard | Linen or Wool; faction heraldry and uniform colours as customizable appearance, no duplicate item row per emblem |
| Head | Linen - Headwrap | Linen; sun/dust/heat protection |
| Head | Leather - Broad-brim hat | Leather; more durable sun/rain protection |
| Hands | Fur - Mittens | Fur and Thread; extreme warmth with dexterity cost |
| Feet | Leather - Shoes | Leather; light/quiet everyday footwear |
| Inner feet | Wool - Socks | Wool; insulation under footwear, requires compatible liner slot |
| Neck | Wool - Scarf | Wool; small warmth layer at neck/face, compatible with reasonable equipment |

**Future, not in 17 immediate ADD:** Riding - Boots (FUTURE) belong with mounted gear and saddles; don't duplicate them in both category totals.

**Design, stations and mechanics [D8]:**
1. Clothing is mainly for temperature, wind, rain, wetness, mobility, comfort, appearance and social identity. Plant fibre cheap/fragile; hide warm but wet-stiff; leather abrasion-resistant but warm; linen cool; wool warm when somewhat damp but weighty soaked; fur extremely warm but hot; oilcloth rain-resistant but poorly breathable and needing maintenance.
2. Preserve existing `slot` fields and add targeted **compatible layers**: base torso; armour torso; overgarment; headwear/helm; hands/gloves/gauntlets; leg base/greaves; footwear/sabatons; inner socks; neck scarf. Dresses provide one-piece body and leg coverage without forcing two independent garment slots. Do not permit unlimited clothing to stack full thermal/armour bonuses. A cloak over armour and clothing under mail are intended.
3. Clothing is wearable by any player character independent of character creator's Male/Female/Other selection. Optional colours, patterns, faction heraldry, dirt, wear, tears, repairs, fit and shape are appearance/per-instance variables rather than hundreds of master item definitions.
4. Primitive Fibre/Hide by hand (Bone Needle reusable, Thread consumed where sewing needed). Linen/Wool/Fur tailoring at Tailor's Table; woven textiles from Loom. Leather pieces and work apron at Leatherworking Table. Oilcloth finishing at the Tailor's Table using a suitable existing oil/material route: verify appropriate hardening/curing material before adding another resource. No Iron Saw or smithy gate for sewn basics.
5. Fabric repairs portable needle+Thread where appropriate, or Tailor's Table; leather repairs at Leatherworking Table. Appropriate physical craftsmanship and two **permanent** magical enchantment slots apply when eligible. Never classify a mundane coloured robe as magically enchanted.
6. **Deliberately excluded:** Cotton and Silk materials until those ecosystems exist; hooded/unhooded duplicates for each cloak; identical garment colour variants as IDs; separate generic magical robe in ordinary clothing; dedicated Leather Vest (overlaps Leather Jerkin [D7]); duplicates of Leather Trousers.

**Counts for [D8]:** 24 existing ordinary clothing (keep or update as required by layering), **17 ADD ordinary clothing**, 1 FUTURE Riding - Boots to be owned by mounted equipment category, 8 armour pieces cross-listed (NO duplicate IDs). 50 clothing-related concepts by the proposal's counting method; only 17 immediate new item rows added to prior categories. Proposed numbers and stations should be audited for material accessibility and implementation consistency.

**3.8 reconciliation against the data (Claude, 12 Nov; desk review of `items.json`, `recipes.json`, `clothing.json`, `warmth.json` on dev `7f8aabf4`):**

| Check | Finding | Result / resolution |
|---|---|---|
| Ids and names | All 24 kept rows exist with the names and numbers above. With the 8 armour rows of [D7] and retired #67, they are every `clothing` row in `items.json` (33). Backpacks, quivers and the belt are `gear` and belong to the carrying category. None of the 17 ADD names clashes with a live or retired row. | PASS. All 24 stay KEEP in Appendix A. |
| Recipes and stations | Fibre and hide pieces are made by hand (Hide pieces keep the Bone - Needle). Leather pieces move from workbench L2 to the Leatherworking Table, and wool, linen and fur pieces from workbench L3 to the Tailor's Table. Both moves are already in s3.4. Straw - Hat is made by hand. Snowshoes are made at the workbench. | PASS. Matches rule 4. The station moves change recipes, not the item rows. |
| Materials for the 17 new rows | Linen 365, Wool cloth 548, Wool 364, Leather, Fur 549 and Thread (s3.4 [C]) all exist or are approved. Cloth comes from the Loom (s3.4). | PASS. |
| Oilcloth oil | No separate drying oil exists. Lamp oil 667 comes from linseed or walnuts at the Oil press (recipes 365, 366), and also from herring at the campfire pot (349). | **RECOMMEND:** Oilcloth - Cloak takes Lamp oil, with no new resource. Real oilcloth needs linseed oil and fish oil would not cure, but one oil item keeps the game simple. Splitting the oils is ChatGPT's call. |
| Tabard material | "Linen or Wool" for one row. | **RECOMMEND:** one Tabard row taking either cloth through an ingredient group (`item_table.gd load_groups`), keyed by Linen. The cheapest member is spent first. No second row. |
| Thread vs today's sewing | Today's recipes sew with Twine, Sinew or Leather strap. | NOTE. Moving existing sewing recipes to Thread is part of s3.4 [C], not a new clothing change. |
| Weather and wetness | `warmth.json` already has soak, wind chill and the body-in-weather wet strip, with one insulation value per worn item (`warmth`). It has no per-material wet behaviour, no breathability and no heat penalty. | **NEEDS CODE.** Rule 1 needs per-item fields such as wet insulation, rain shedding, breathability and overheating. Values are set in s5. |
| Slots | `clothing.json` has no neck slot and no sock liner, and it puts one item on each of its 8 slots. A Dress needs body and legs at once. | **NEEDS CODE.** Covered by the merged layer model below. |
| Hide - Trousers 306 | My [D7] question is resolved by [D8]. It is ordinary clothing in the 24 kept rows, not armour. | CLOSED. |
| Riding - Boots | Owned by the mounted-gear category. | Not counted here. |

**Merged layer model ([D7] + [D8]; engineering recommendation for the implementation PR).** This replaces the [D7] sketch in s3.7. Each item gets a `wear_layer` field beside its existing `slot` (`layer` is taken by the visual layer in `worn.json`), and each slot-and-layer pair holds one item:

| Slot | Layers, inside to outside | Examples |
|---|---|---|
| head | base · mail · rigid | Hood, caps, Headwrap · Mail coif · helms. Hats (Straw, Fur, Broad-brim) use the rigid layer, so no hat goes over a helm. |
| neck (new) | single | Wool - Scarf |
| body | base · padding · mail · rigid · over · outer (see the Mission 001 decision below) | tunics, shirts, Dress · Gambeson, Jerkin, mail, scale · Brigandine, Breastplate, Cuirass, plate · Tabard, aprons · cloaks, Coat, Robe, Oilcloth - Cloak |
| legs | base · mail · rigid | trousers, skirts · Mail chausses · greaves |
| hands | base · rigid | gloves, mittens · gauntlets |
| feet | socks · footwear · over | Wool - Socks · boots, shoes, sandals · sabatons or Snowshoes |
| back, waist | single (unchanged) | carrying gear |

Rules of the model:
- A Dress fills body base and legs base together.
- `outer` becomes the body's outer layer, so a coat and a cloak are not worn at once.
- Warmth and protection combine with diminishing returns, never full stacking.
- Old saves map each worn item to its slot's base layer, and `outer` to body outer.
- Per-instance looks (colour, pattern, heraldry, dirt, wear) need the per-instance data in s8. They are not new rows.

**Mission 001 coordinator decisions (12 Nov 2026, implemented in M001-T11, protocol 107; Dave may overrule):**
- **Padding and mail are separate body layers, padding inside mail.** Rule 1 of s3.7 puts a gambeson beneath other armour, so the table's "padding or mail" names what the layer holds, not a ban on wearing both. Body padding: Gambeson, Leather - Jerkin. Body mail: Mail shirt, Bronze - Scale shirt, Iron - Mail hauberk.
- **A misplaced piece in an old save goes to its own layer.** The old eight worn columns load into the first eight worn positions (each slot's base layer, the old outer column into body outer), as above. A piece whose own layer is another (a helm saved in the head column) moves to its own layer when that is free, instead of sitting in the base layer where a hood belongs. A piece that fits nowhere is left off with a warning (new game: no old-save migration).

*(Historical; these categories were since decided in [D9]–[D16].)* **Next category awaiting Dave's review:** Backpacks, pouches and carrying gear. Do NOT append new gear items as owner-approved until ChatGPT presents the entire category and Dave approves it. After that: saddles/saddlebags, carts/wagons/carriages, cooking, food preservation, other categories, and final whole-system re-audit.

## To pull in
Material for this category that still lives elsewhere (Dave 5 Dec 2026: "anything spread out in other documents should eventually be pulled into the proper documents"). Move it here in later docs PRs and leave a pointer in the old place.
- Master items s2.8 Leather and textiles, Appendix A.clothing (generated row list): [DYNASTY_MASTER_ITEMS.md](../DYNASTY_MASTER_ITEMS.md)
- Layers and slots: data/items/clothing.json; warmth and fabrics: data/items/warmth.json
- Gear sounds: src/client/gear_sounds.gd
- Stealth gear proposal: [STEALTH_GEAR.md](../STEALTH_GEAR.md)
