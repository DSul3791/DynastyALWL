# Clothing designs

Everyday worn clothes, layers, warmth, wet clothes, and how clothes sound and look to others.

Category design document (Dave, 5 Dec 2026; R-TEAM-CATEGORY-DOCS). Add each new thought of Dave's in his words with its date, and each decision with its date; newer lines win. A ruling also goes to `docs/RULINGS.md` by its procedure. Index: [Category design documents](INDEX.md).

## Dave's thoughts
- 25 Nov 2026 (QA #11): "characters need to be able to craft or buy clothing geared towards stealth ... they should be able to crouch quietly wearing special boots and other clothing designed for silence."
- 5 Dec 2026, 1:25 PM Halifax: "different material is noisier or quieter than others. like a ghillie Suit probably makes a lot of noise moving normally but its really quiet when crawling and its really hard to see so it reduces your chances of being seen." "for crowd stealth you want an outfit that is nodescript, doesn't stand out and is very quiet as to not draw attention. so anything labeled as stealth should be plain and quiet. so we can see there are different types of stealth like stealth from animals while hunting or stealth from people when doing roguish stuff."
- 5 Dec 2026, on the tester idea "Clothes warmth: hide set reaches the same cap as wool and fur; soaked in wind everyone collapses": "clothes yes aggreed. wool is better at retaining heat when wet. we should have outerwear specificly for shedding the rain like an oiled cloak or hide cloaks. these will reduce the comfort penalties and possibly limit, reduce or stop you from getting wet from rain. walking in the water is still going to soak you."

## Decisions
- 5 Dec 2026 (Dave): each material has its own noise and visibility, and these can change with how you move and with the light.
- 5 Dec 2026 (Dave): kinds of stealth: from animals while hunting, from people when doing roguish things, and blending into a crowd.
- 5 Dec 2026 (Dave): anything labelled stealth is plain and quiet.
- 5 Dec 2026 (Dave, R-CLOTH-WET-WARMTH): warmth differs by material: each fabric has its own ceiling (hide 0.6, leather 0.7, wool 0.78, fur 0.85), wool keeps the most warmth when wet, and soaked in wind each piece loses warmth by its fabric (wool keeps over half, hide under a fifth). Outer cloaks shed rain (Oilcloth - Cloak, his "oiled cloak", 0.8; Hide - Cloak 0.6; Fur - Cloak 0.5; Fibre - Cloak 0.3; wool cloak and coat 0.2): slower and less soaking, so comfort falls slower. Swimming soaks you whatever you wear. Numbers are the thread's picks, open to his change (`warmth.json` fabrics warmth_cap and wet_keep; `items.json` rain_shed).
- Standing: worn pieces stay on through death; layers and slots as Master items s3.8; drying near heat is locked (R-SURV-DRYING).

## Standing rulings
Each line is in [RULINGS.md](../../RULINGS.md); search it for the key.
- R-HUD-INVENTORY-WORN
- R-SURV-DRYING
- R-SLEEP-WET
- R-COMFORT
- R-PLAYER-CRAWL
- R-SKILL-STEALTH

## Open questions
0. Wading (walking in shallow water) does not wet you today; only swimming does. Should wading soak you up to the depth you walk in?
1. Approve the stealth gear approach and its step 1 ([Stealth gear proposal](../STEALTH_GEAR.md)).
2. New items not yet named by Dave: a ghillie suit or cloak; soft-soled quiet boots.
3. Crowd stealth waits for towns with crowds; plain undyed wool and linen are ready for it.

## Material values (proposal summary)
Every fabric gets a noise value per way of moving and a look value for animals and for people by day and night; the loudest piece is what is heard, the outer layer is what is seen; capped so stance, cover and the Stealth skill still matter most. Full table and steps: [Stealth gear proposal](../STEALTH_GEAR.md). In short: grass and fibre are loud walking, quiet crawling and hard for animals to see; fur and wool are quiet; linen and undyed wool are plain but pale at night; oilcloth rustles; metal jingles and shines by day.
## To pull in
Material for this category that still lives elsewhere (Dave 5 Dec 2026: "anything spread out in other documents should eventually be pulled into the proper documents"). Move it here in later docs PRs and leave a pointer in the old place.
- Master items s3.8 Clothing, s2.8 Leather and textiles, Appendix A.clothing: [DYNASTY_MASTER_ITEMS.md](../DYNASTY_MASTER_ITEMS.md)
- Layers and slots: data/items/clothing.json; warmth and fabrics: data/items/warmth.json
- Gear sounds: src/client/gear_sounds.gd
- Stealth gear proposal: [STEALTH_GEAR.md](../STEALTH_GEAR.md)
