# Life stages plan: aging, children, succession, death and rescue

**Status: PARKED by Dave 13 Dec 2026 ("The whole family stuff can be left to the very end"; R-CORE-ROADMAP). PLAN for his review (TODO item 13).** Piece 1 is draft PR #2535. Nothing here is built by this document. It splits the approved designs into thread-sized pieces. The approved rules are in [Design_Ideas_Approved.md](../../Design_Ideas_Approved.md): "Aging and lifespan", "Children and family growth", "Succession order and final-child fallback", "Successor's first responsibility — estate debts", "Death and rescue". This plan does not change those rules.

## 1. What is built now (dev, 13 Dec 2026)

| Area | Built | Not built |
|---|---|---|
| Aging | Server game clock (1 game day = 1 real hour). | Birth date, age, drawn lifespan, life stage, death by age, retirement. |
| Children and family | Nothing. | Spouses, wooing, pregnancy, children, child markers, teaching, adoption, temple. |
| Succession | Nothing. | Offer chain, final-child fallback, heir takeover, estate debts. |
| Death | Health stops at 1 (`death.json` `stop_at_1`). Remains are a server record: owner only for 1 real day, anyone from day 2, cleaned up after 7 days (`owner_only_s`, `gone_s`). Remains settle back onto the ground and sink by a visual offset (`sink_m`). The owner sees their remains on the map. Novice grace: respawn at the bed until best skill 10. A real-death switch exists (`real_death`) and is OFF. | Real death in play. Weathering on rock. Intelligent creatures taking gear from remains. Wizard retrieval. Heir retrieval quest. |
| Rescue | Pass-out from cold, with a wake at a camp (`rescue_spots`). Cave rescue to the nearest fire outside. 20 s safe time after a respawn or rescue. | ARK-style downed state. Revive, carry or drag by friends. Downed timer while offline. Good NPCs rescue a downed player. |

## 2. Decisions for Dave (before the pieces that need them)

- **D1. Real death.** `real_death` waits for Dave on three cards: death-before-heirs, death-new-start and death-downed-state. Pieces 4 and 9 need his answers.
- **D2. Wizard and temple.** Retrieval needs a wizard tower or town mage. Adoption needs a temple. Neither exists. Options: (a) a new camp NPC near Hob and Edda, or (b) wait for towns.
- **D3. Spouse candidates.** Where does a single player find a partner? Options: (a) another player, (b) camp NPCs, (c) temple introductions. The approved text does not say.
- **D4. Retirement.** The approved text says retirement is voluntary, at no fixed age. When can a player retire, and what happens to the old character?
- **D5. Elder effects.** Should an elder lose strength or fitness before death by age? The approved text says nothing.

## 3. Pieces, in order

Each piece is one thread. A piece starts only after the pieces it depends on have merged.

1. **Age record.** Each character gets a birth game-day and a lifespan drawn at birth: bell curve around 62, spread 8, kept between 45 and 85. New characters start at 20. Show age and life stage (young adult, adult, elder) on the character screen. Save the fields, and give old saves an age of 20 at the update. No effects yet. Depends on: nothing. Size: small.
2. **Death by age.** At the drawn lifespan the character dies. Any elder effect before that (for example lost strength) is not in the approved text: Dave decides (D5). Until D1 is answered, the character only gets the death notice and the novice-grace respawn. Depends on: 1, D1 for the final step. Size: small.
3. **Remains: creatures and rock.** From day 2, intelligent creatures (goblins, bandits, trolls, dragons; the game has goblins and bandits now) may take gear from remains into their hoard (the goblins' existing `stealable` path). On rock, remains shrink and fade instead of sinking. Depends on: nothing. Size: small.
4. **Downed state and rescue by friends.** A player who would die is downed instead (the trigger is part of D1). A friend can revive, carry or drag them. The downed timer runs while the player is offline. A good NPC nearby can rescue them. Depends on: D1 (death-downed-state card). Size: medium.
5. **Wizard retrieval.** A wizard NPC fetches every unretrieved set of the player's remains for a fee. For a party leader, the wizard also retrieves the gear of the party's NPC members. The map mark is then cleared. Depends on: D2. Size: medium.
6. **Spouses and wooing.** A player and a partner become spouses. Same-gender couples, and couples who cannot have children, are fully supported. The spouse stays in the world while the player is away. Depends on: D3. Size: large.
7. **Pregnancy and children.** A joint decision starts a pregnancy of about 9 game months. Fertility follows the approved rules: 18 at the earliest, a falling chance from 35, menopause between 45 and 55. A child ages on the one clock and costs food and care. Depends on: 1, 6. Size: large.
8. **Child markers and teaching.** At 10 to 12 the player sets markers (farming, mining, a trade, adventure, schooling, heir). With no markers the child stays idle. Depends on: 7. Size: medium.
9. **Succession.** On death or retirement, offer the dynasty in the approved order, with the final-child fallback. The heir becomes the player's character and inherits what remains. The heir's first task is the estate debts; record it only, as the approved text defers the mechanics. Turn `real_death` on. Depends on: 7, D1, D4. Size: medium.
10. **Heir retrieval quest.** The heir's first goal is to find the fallen parent's remains, marked on the map to within about 20 m, or to hire the wizard. Depends on: 5, 9. Size: small.
11. **Adoption.** A temple offers displaced NPC children, pre-generated orphans (a random number each week) and, by chance, a spouse with children. The approved text leaves adopted children out of the succession order. Depends on: 6, D2. Size: medium.

## 4. Suggested start

Pieces 1 and 3 need no decision and change no rule. They can start now. Piece 2 can follow piece 1. Everything else waits for D1 to D5.
