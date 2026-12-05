# Tools designs

Hand tools: axes, picks, shovels, hoes, saws, knives, hammers, whetstones; tiers, durability, repair and sharpening.

Category design document (Dave, 5 Dec 2026; R-TEAM-CATEGORY-DOCS). Add each new thought of Dave's in his words with its date, and each decision with its date; newer lines win. A ruling also goes to `docs/RULINGS.md` by its procedure. Index: [Category design documents](INDEX.md).

## Dave's thoughts
- 5 Dec 2026: "copper tools hit the same as stone tools but they have much better durability and are fixable. stone tools should not be fixable they just need to break and you make new tools. copper can be fixed in the smithy." Full words in R-ITEM-COPPER-TOOLS and R-GOALS-TOOL-CARE.

## Decisions
- 5 Dec 2026 (R-ITEM-COPPER-TOOLS, rule): copper hits the same as stone, lasts much longer and is fixed at the smithy. Stone tools are held together with twine: durability only, no repair, no sharpening; they break and you make new ones.
- 5 Dec 2026 (R-ITEM-COPPER-TOOLS, R-GOALS-TOOL-CARE): metal edged tools have sharpness and durability; a whetstone sharpens at a small cost in durability; an axe's sharpness scales its damage and a dull axe hits like a hammer. The goals teach sharpness at the first axe and why copper beats stone (PRs #2267, #2268).
- 3 Dec 2026 (R-ITEM-SAW-METAL, rule): no stone saw; the first saw is copper.
- 24 Nov 2026 (R-CRAFT-KEPT-TOOL): a kept tool counts anywhere in the pack or on the hotbar.

## Standing rulings
Each line is in [RULINGS.md](../../RULINGS.md); search it for the key.
- R-ITEM-COPPER-TOOLS
- R-GOALS-TOOL-CARE
- R-ITEM-SAW-METAL
- R-CRAFT-KEPT-TOOL

## Open questions
None open.

## To pull in
Material for this category that still lives elsewhere (Dave 5 Dec 2026: "anything spread out in other documents should eventually be pulled into the proper documents"). Move it here in later docs PRs and leave a pointer in the old place.
- Master items s2.1 Tool ladders, s2.2 Durability, repair and sharpening, s3.1 Tools, Appendix A.tool: [DYNASTY_MASTER_ITEMS.md](../DYNASTY_MASTER_ITEMS.md)
- Wood system (axes, saws): [TREE_WOOD_TOOLS_DESIGN.md](../TREE_WOOD_TOOLS_DESIGN.md)
- Tier note: [wood_tier_note.md](../wood_tier_note.md)
