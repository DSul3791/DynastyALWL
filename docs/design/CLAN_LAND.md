# Clan land and keeps (TODO G13)

Status: slice 1 built (PR to NPCs_Useful_Branch), slices 2 and 3 planned. 22 Dec 2026. One independent review of this plan; its fixes are in. The coordinator gave the job and answers design questions for Dave (Dave, 22 Dec 2026: "I also told you to pick or answer for me last night"). Every number and pick below is Claude's pick, open to Dave's change.

TODO G13: "A clan claims land, builds a hall and pays upkeep. Exists: clans and chat (R-SOCIAL-CLANS)."

## What exists

- Clans (R-SOCIAL-CLANS): `src/stream/server_clans.gd`, saved in `clans.json`. Members and elders. Only elders invite. The Clan page is in the Journal (L).
- Building near others (R-BUILD-PLACE-FREE, rule): a permanent thing (building piece, foundation, station, smelter or forge, mine shaft, bridge) is refused within 10 m of another player's permanent things, unless both players are in one clan (`server_items.gd` `_others_near`). Fires, furniture and chests are always free.
- Towns (`server_town.gd`): a town flag reserves its land; the built circle is `radius_m` (200 m).
- The starter camp: Edda and Hob's camp (`ServerNpcs.town_point()`).

## The design

### Slice 1: claim land (built in the first PR)

1. A clan elder stands on the land and presses **Claim land here** on the Clan page. The claim is a circle round the elder: 30 m radius (`chat.json` `land_r_m`). The land is kept in the clan's record in `clans.json` (`clans[id]["land"]`).
2. A clan holds one claim. An elder can press **Give up the land**. After a claim or a give-up, the clan waits 5 real minutes (`land_gap_s`) before its next claim.
3. A clan with no members left loses its land. Land of a clan with no member in the game for 30 real days (`land_lapse_days`) lapses.
4. The server refuses a claim when:
   - the circle overlaps another clan's land;
   - the circle comes within a town's built circle (`radius_m`);
   - the centre is within 200 m of the traders' camp tree (`land_camp_m`) or in a camp keep (caravan wagons too), so new players always have land to build on;
   - something owned by a player outside the clan stands in the circle: any owned structure (a tent, a bed, a chest, a building piece). A laid fire has no owner, so it does not refuse a claim.
5. On clan land, only clan members place a permanent thing (the R-BUILD-PLACE-FREE list: building pieces, foundations, stations, smelters and forges, mine shafts, bridges). A player outside the clan is told "This is the land of the clan <name>. Only its members build here." An admin in admin mode may. A town crew may.
6. A town's built circle that grows over clan land ends the protection there. The town's own rules hold.
7. Fires, furniture, chests and other free things stay free everywhere (R-BUILD-PLACE-FREE).
8. Things of a removed member stay where they are. Clan mates own each other's things already (R-BUILD-CLAN-OWN).
9. The Clan page shows the land to every member: its size, who claimed it, and if the player stands on it now. It gives no place or direction (R-MAP-NO-GPS). Slice 2 puts the land on the map.
10. One check serves every path: `server_items._others_near` asks `server_clans.land_why`. So placing (`_place`), mine shafts (mouth and middle) and bridges (every 5 m from ramp end to ramp end) all refuse the same way, and the ghost of a piece that asks the server (`_wheel_ask`) shows red. Mine shaft and bridge ghosts do not ask the server yet: they show the refusal on the click.

### Slice 2: the clan hall (second PR)

1. An elder stands under a built roof on the clan's land and presses **Make this our hall** on the Clan page. The server asks the cover (`cover_at` 1.5 or more: a built roof, or a cave). A later press moves the hall.
2. A hall makes the land bigger: 30 m to 60 m radius (`land_hall_r_m`), round the same centre, if the bigger circle passes the claim checks. If not, the hall is made and the clan is told why the land cannot grow. A later press tries again.
3. The map shows the clan's land to its members: a dashed circle with "Land of <clan>", on their own map page only. The Clan page sends the centre for this; no HUD pointer (R-MAP-NO-GPS).
4. Shortcut: a hall is not checked again when its roof comes down. Slice 3 upkeep can ask the roof each game day.

### Slice 3: upkeep (third PR)

1. Land costs copper each real day (a game day is one real hour, too short for a bill): 2 copper a day for 30 m (`land_upkeep`), 6 a day with a hall's 60 m (`land_hall_upkeep`). Two town meals cost 16 copper, for scale.
2. Any member pays at the Clan page from their purse (**Pay 1 day**, **Pay 7 days**): at most 30 days ahead (`land_most_days`).
3. When the paid days run out, the land is "unkept": the protection stops, and every member is told once. The buildings stay. Paying again keeps the land again. Unkept land still holds its place: another clan cannot claim over it, so the old clan can always pay again. Land with no member in the game for 30 days lapses (slice 1).
4. A new claim comes with 7 paid days (`land_paid_days`). Land claimed before upkeep gets the same 7 days when the world loads.
5. Where the copper goes: nowhere yet (it leaves the game). A later step can pay it to a town.

## Not in this plan

- Clan land in PvP zones (no PvP zones exist yet).
- Taking down or opening another player's things: owner rules exist already (clan mates count as one person).
- A new item (a banner or marker): no invented items. The claim is made from the Clan page.
- A new RPC: the Clan page already sends a kind and a text (`clan_act`), and the page is a Dictionary. Two new kinds, `CLAN_CLAIM` (10) and `CLAN_UNCLAIM` (11), so `PROTOCOL_VERSION` goes to 195. Client and server ship in one build.
- A new ruling line: clan land is a G13 design pick, not a Dave ruling. It adds to R-BUILD-PLACE-FREE and does not change it.
