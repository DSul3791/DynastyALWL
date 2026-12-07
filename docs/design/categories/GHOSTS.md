# Ghosts designs

Ghosts: how they look, when they are seen, and the mysteries they lead players to solve.

Category design document (Dave, 6 Dec 2026: "put this in our ghosts document"; R-TEAM-CATEGORY-DOCS). Add each new thought of Dave's in his words with its date, and each decision with its date; newer lines win. A ruling also goes to `docs/RULINGS.md` by its procedure. Index: [Category design documents](INDEX.md).

## Dave's thoughts
- 30 Nov 2026: "what about watching for ghosts or exploring ruins only at night to meet the ghostly inhabitants" (built as ghosts in ruins, [RUIN_GHOSTS.md](../RUIN_GHOSTS.md)).
- 6 Dec 2026, earlier in the day (relayed by the coordinator): at least 2 female and 2 male ghost models, with height and proportions adjustable in code so they look like different ghosts; cold, ghostly blue and see-through like a movie ghost; skeletal hands that can point: "its always spooky but effective when a ghost just points at something it wants you to investigate".
- 6 Dec 2026, 12:54 PM Halifax: "I imagine in the future, put this in our ghosts document, Ghosts will often not talk but they will walk old paths towards something they need you to solve or they might point towards where there body is buried or hidden because they were murdered and there might be proof. Maybe an undelivered message or something still is writen on parchment in the corpses belongings or something. Maybe they want you to find the dungeon hidden behind a wall of bushes that has them trapped by an evil artifact or a book."

## Decisions
- 6 Dec 2026 (coordinator picks, open to Dave's change): ghosts are seen only at night and are harmless; their cloth and hair ripple by a cheap shader, not by simulated cloth.
- The ghost look (models, blue see-through, pointing hands) is built by the thread "Put fantasy creatures in the world", which follows this document.
- 6 Dec 2026, built (not yet played): four ghost bodies (two female, two male) chosen by the ruin story, each its own height and width; cold blue, see-through, fading toward the feet, the hem rippling; a ruin ghost leading you stops 3 m from its cache, points at it for 6 s, then fades. The pointing arm is posed in code (any rig with the game's arm bones); a pointing finger comes from the model. R-WORLD-GHOSTS.

## What ghosts do (as designed)
- **Often silent.** Many ghosts do not talk. They show you instead.
- **Walk old paths.** A ghost walks an old path toward the thing it needs you to solve; follow it.
- **Point.** It stops and points with a skeletal hand at what it wants you to look into.
- **Murder mysteries.** It points to where its body is buried or hidden, because it was murdered, and there may be proof with it: an undelivered message, or writing on parchment among the corpse's belongings.
- **Trapped ghosts.** It wants you to find a dungeon hidden behind a wall of bushes, where an evil artifact or a book holds it trapped.
- **Today in the game** (in dev, not yet played): ruin ghosts at night who tell their story and lead you to buried copper ([RUIN_GHOSTS.md](../RUIN_GHOSTS.md)).

## Standing rulings
Each line is in [RULINGS.md](../../RULINGS.md); search it for the key.
- R-WORLD-GHOSTS
- R-CORE-NIGHT
- R-CORE-NO-DEATH

## Open questions
1. Which mystery comes first after the ruin ghosts: the murdered ghost and its hidden body, or the trapped ghost and the hidden dungeon?
2. Is the proof (a parchment, a message) a readable item a player keeps, and can it be taken to someone (a guard, a trader) for a reward?

## To pull in
- Ghosts in ruins: [RUIN_GHOSTS.md](../RUIN_GHOSTS.md)
