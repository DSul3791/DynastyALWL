extends Node

# The terrain messages between server and client (plan step 16). The same
# node sits at the same path in both scenes ("Main/TerrainNet"), which is
# what Godot's RPCs need. Each side connects to the signals it uses.
#
#   server -> client  welcome          world identity, tile revisions, spawn point
#   client -> server  request_blocks   block keys wanted; the first `urgent`
#                                      ones are needed now, the rest are
#                                      prefetch (neighbors likely needed soon)
#   server -> client  deliver_blocks   block keys and their compressed bytes
#   server -> client  tile_changed     a tile's new revision after an edit
#   client -> server  dig              ask the server to remove a sphere of ground (test edit)
#   server -> client  dug              a sphere of ground was removed: apply it to loaded terrain
#   client -> server  request_flora    flora chunks wanted (chunk x, z, 1 full or 0 trees only)
#   server -> client  deliver_flora    one chunk's flora (FloraPlacer.encode, removals applied), and whether full
#                                      and its rivers and lakes (WaterGrid.encode, empty if dry)
#   client -> server  report_position  where the player is and how fast it moves (a few times a second),
#                                      so the server makes the ground ahead of and under them first
#   client -> server  cut_flora        remove one flora item (test harvest)
#   client -> server  cut_swath        one sickle or scythe swing: the held slot and the plants in its circle (131)
#   client -> server  pipe_lay         lay a pipe run between two points, or fit a tap or drip head on a pipe end or joint (138)
#   server -> client  flora_cut        a flora item was removed
#   server -> client  vent             the nearest volcanic vent within 1500 m (x, y, z), or INF when none: the volcano rumble bed sits there
#   server -> client  zone             the biome id under the player (ambience slots): at login, after a teleport or respawn, and when it changes
#   server -> client  flora_fruit      fruit trees of a chunk: pieces taken from each this season (the prompt shows what is left)
#   server -> client  flora_stripped   plants of a chunk that are bare this season (berries picked): sent with a flora chunk and when one is picked
#   server -> client  drink_points     the record's drink points in a flora chunk (DrinkRules.chunk_points: brook cells, spring heads), sent with
#                                      the chunk when it has any, for the E-to-drink prompt where the settled water shows nothing
#   server -> client  cave_streams     a tile's spring cave streams and pools (TileTerrainData.cave_streams), once per tile with the first water asked there
#   server -> client  cave_dens        a tile's cave dens (floor points), with its cave streams
#   server -> client  cave_dressing    a tile's cave bone piles, den signs and stalagmites/stalactites, with its cave dens (protocol 93; den signs 141)
#   client -> server  hello             the player's key and stamped build number, once after the welcome (inventory belongs to the key)
#   server -> client  join_refused      a stamped server runs another build: why, then the server drops the client (protocol 133)
#   client -> server  inventory_action  move, drop, pick up or (admin) give: the server checks everything
#   server -> client  inventory_full    the whole inventory: at hello, and whenever the pack grows or shrinks (protocol 116)
#   server -> client  inventory_slots   the slots that changed (count, then slot, item number, count, wear each, then their instance data)
#   server -> client  world_items       items lying near the player: added ones and removed ids
#
# A block key is four ints: block x, y, z (in 16-voxel blocks at its LOD)
# and the LOD.

const PROTOCOL_VERSION := 210  # 210 (1 Jan 2027, real rock shapes, ROCK_SHAPES_PLAN.md; after 209): a shaped rock row's extra carries sh (shape 0-7), tp (tip [x, z] degrees), v (stretch), ts and fs (top and underside over and under its spot, shares of its radius now), hk (squeeze across), sk (sink share) and st (stone colour 0-4), all from src/shared/rock_shape.gd on the server; the client draws, colours and touches the shape from them. Client and server must be updated together. 209 (1 Jan 2027, QA #214): an NPC row's state carries 32 while it sleeps in the open on a bedroll and 64 while it sleeps in a real bed (server_npcs.gd BEDROLL_BIT, IN_BED_BIT); npc_view.gd draws the open bedroll only for 32. Client and server must be updated together. 208 (24 Dec 2026, TODO G10 slice 5; reserved as 204): an animal row may carry one int 0..255 after the fixed six fields, its size (carry_rules.gd size_byte; animal_view size_of_row). Client and server must be updated together. 207 (24 Dec 2026, Tom's ledger book, TOWN_PLAN_REVIEW.md slice 4): town_book(pages), server to client, ServerTown.ledger_pages of the town for an admin who asks Tom for the town ledger (town_admin_talk.gd); the client shows it as a book (town_book.gd). Client and server must be updated together. 206 (24 Dec 2026, #3054 review): the sea species hammerhead_shark, ocean_sunfish, minke_whale and humpback_whale are numbered 242 to 245 (were 100 to 103, which read as a young deer to 103); a row number is young only from 100 to 239 (server_animals.gd HIGH_NUM). 204 and 205 are reserved by other PRs. Client and server must be updated together. 203 (24 Dec 2026, G13 clan land slices 2-3): clan_act kinds CLAN_HALL (12, an elder makes the hall under a roof) and CLAN_PAY (13, a member pays the land upkeep, text = the days); the Clan page land row carries the hall, upkeep and roof fields. Client and server must be updated together. 202 (24 Dec 2026, R-MAP-CLAN-WALL slice 2, QA #211): map_wall(id, pins), server to client, the marks of the clan wall map on frame `id` (world item id) for a player near it; its blocks come by map_page_block with map id "wall:<id>"; map_wall_open(id, title), server to client, the Map opens on that wall map (Look closely). Client and server must be updated together. 201 (23 Dec 2026, G1 riding 2 S3): container id SADDLEBAG_ID (-1000, RideRules) opens the saddlebags of the animal named by animal_act ANIMAL_RIDE "open_bags"; ANIMAL_RIDE texts hang_bags, take_bags, open_bags. 200 (23 Dec 2026, G1 riding 2; first 197): ride_wind(ok), server to client: false when the animal this player rides is blown (it only walks), true when it has its wind back; also sent on every mount. 199 (23 Dec 2026, G1 riding slice 2; first 195, renumbered after clan land; 196 to 198 held by other PRs): animal_act ANIMAL_RIDE text mount or dismount; riding(id), server to client, the animal this player rides (0 none); a ridden animal's row carries Vector2i(rider peer, 0) (after its plan, before the saddle flag). Client and server must be updated together. 195 (22 Dec 2026, G13 clan land slice 1): clan_act kinds CLAN_CLAIM (10) and CLAN_UNCLAIM (11); the Clan page carries "land". Client and server must be updated together. 194 (22 Dec 2026, G1 riding slice 1): animal_act kind ANIMAL_RIDE (7), text saddle or unsaddle; an animal row carries a bool true (after its plan, before its health share) while a tame horse or donkey wears a riding saddle. Client and server must be updated together. 193 (21 Dec 2026, R-TRADE-SALES-STALL, Dave: a vendor's display table): inventory_action kinds ACT_STALL_PRICE (101) and ACT_STALL_BUY (102); stall_list(id, mine, numbers, counts, prices, lots, till), server to client, a sales stall's goods with their price a sale lot (sent to a customer on ACT_CHEST_OPEN in place of the store, to the owner after the store opens); a stall row's struct carries stall {prices, till}, world_items column 27. Client and server must be updated together. 192 (18 Dec 2026, tester idea QA #146): store_name(id, text), client to server, the owner names a container within reach (empty text clears it); a storage row's extra carries label. Client and server must be updated together. 191 (17 Dec 2026, R-MAP-BARK-SHARE, Dave: share maps only on bark): map_pin_act kinds MAP_DRAW (your map drawn on a Bark, giving a Bark map), MAP_READ (id = the pack slot of a Bark map: it becomes a page of your Map), MAP_MERGE and MAP_DROP (id = a page number from 1); map_pages(rows), server to client, [[map id, by, pins], ...] the pages after your own; map_page_block(map id, block_x, block_z, bytes, marks, paths), one block of a page as map_blocks sends one. Client and server must be updated together. 190 (17 Dec 2026, Dave: Drop all): ACT_BULK a = 4 drops every stack of the open container that autoloads onto the ground at `at`, behind the player; answered with bulk_done kind 4. Client and server must be updated together. 189 (17 Dec 2026, Dave: a Repair hammer shows the condition of the piece it aims at, without a hit): inventory_action kind ACT_PIECE_LOOK (98), a = the piece world id; piece_look(id, text), server to client, the answer (text empty: no condition to show). Client and server must be updated together. 188 (17 Dec 2026, R-BUILD-SAVED-PLANS): ACT_PLACE_BLUEPRINT b carries PlacementRules.PLAN_PLACE_FLAG (131072) added for a piece of a saved building plan; the server allows it PLAN_REACH_M (40 m) from the player. Client and server must be updated together. 187 (16 Dec 2026, R-BUILD-SNAP-TOGGLE): ACT_PLACE and ACT_PLACE_BLUEPRINT b carries PlacementRules.FREE_PLACE_FLAG (65536) added to the lift steps when the player places with snap off. Client and server must be updated together. 186 (14 Dec 2026, Dave play-test: sharpening gave no sign it was working): sharpening(how, slot), server to client, the player's own sharpening job (how 0 none, 1 whetstone, 2 grindstone; slot = the pack slot being sharpened, -1 none), sent when a job starts, moves to the next tool or stops. Client and server must be updated together. 185 (13 Dec 2026, R-WORLD-CLIMATE-LATITUDE local rain): wet_here(share), server to client, the rain share of the ground the player stands on (Weather.wet_scale_of the baked moisture, 0.6..1.4), sent when it changes; the client passes it to Weather.state with its weather_spot. Client and server must be updated together. 184 (13 Dec 2026, the Log raft, docs/design/LOG_RAFT.md): inventory_action kind ACT_RAFT (95: the tiller, sail, steering and anchor); raft_captain(id), server to client, the raft whose tiller the player holds (0 none); a raft row's extra carries raft [sail step, anchor 1/0]. Client and server must be updated together. 183 183 (11 Dec 2026, R-ITEM-DECONSTRUCT): inventory_action kind ACT_DECONSTRUCT (92), a = the pack slot; an item's qual can be below zero (-50 to 100). Client and server must be updated together. 182 182 (11 Dec 2026, QA #106 slice 2): ACT_PICKUP on a Felled trunk carries count 8 or 12, the length of log a saw cuts off it; loose rows of a Felled trunk carry trunk_m and of. Client and server must be updated together. 181 181 (11 Dec 2026, QA #106 log skidding): animal_act kind ANIMAL_SKID (6), text bridle, attach, drop or unbridle. Client and server must be updated together. 180 (10 Dec 2026, QA #108 animal calls): inventory_action kind ACT_ANIMAL_CALL (91), a = the held call's pack slot. Client and server must be updated together. 179 (10 Dec 2026, Dave: gardens to 100 by 100): hoe grid codes send each side as its place in FarmRules.GRID_SIDES counted from 1 (20 to 100 as 11 to 19); a Till Garden Grid over 10 m a side is tilled in 10 m tilled_block plots. Client and server must be updated together. 178 (10 Dec 2026, R-ANIMAL-TAME-BAIT): animal_act kinds ANIMAL_ATTACK (your tame animal goes for the animal you last struck) and ANIMAL_HITCH (it is put to the sleigh or wagon you hold). Client and server must be updated together. 177 (10 Dec 2026, Dave: tame animal commands, R-ANIMAL-TAME-BAIT): animal_tags rows gain order and posture ([..., mine, order, posture]); animal_act kinds ANIMAL_ORDER (text follow, stay, come, home), ANIMAL_POSTURE (passive, defensive, aggressive) and ANIMAL_FEED (the food in hand). Client and server must be updated together. 176 (10 Dec 2026, Dave: bait taming, R-ANIMAL-TAME-BAIT): animal_tags(rows), server to client, the animals near being won at a Food bowl or tame from one, [[id, share, name, kind name, sex, level, mine], ...] (server_taming.gd tags_for; share 1..99 a coloured number over it, 100 tame and coming to greet, -1 tame), sent when they change; animal_act(kind, id, text), client to server, ANIMAL_NAME names a tame animal of yours. Client and server must be updated together. 175 (6 Dec 2026, R-NPC-CAMP-LIFE): an NPC row's state carries 16 while it is hurt (server_npcs.gd HURT_BIT; npc_view.gd limps it and shows blood), and a camp human in GUARD (5) is standing off a raid. 174 174 (5 Dec 2026, Dave: each player their own password, R-JOIN-PLAYER-PASSWORDS): a server with players (server_settings.gd "players") sends "named": true in its join challenge with the players salt, and the proof carries "name"; the key is SHA256(salt + name + "\n" + password) (src/shared/server_auth.gd). A character key belongs to the first player name it joins under. Client and server must be updated together.
# 173 (5 Dec 2026, tester idea QA #36: hand-placed map marks): map_pin_act(kind, id, x, z, text) from the Map page (PIN_ADD, PIN_RENAME, PIN_REMOVE; server_map.gd pin_act checks each) and map_pins(rows), this character's marks [[id, x, z, name], ...], sent when they change. Marks are on the map only: no HUD pointer (Dave 5 Dec 2026, R-MAP-NO-GPS). Client and server must be updated together.
# 172 (2 Dec 2026, Dave: public, clan and 50 m chat, and clans with members and elders; R-SOCIAL-CHAT, R-SOCIAL-CLANS, src/stream/server_clans.gd): chat_say(channel, text) and chat(channel, from, text), channel 0 Public, 1 Clan, 2 Near (data/chat.json near_m), from "" for the clan's own notices; clan_act(kind, who, text) and clan_page(page) for the Journal's Clan page (server_clans.gd ASK..VOTE_NO; characters are named by a tag, never their key). Client and server must be updated together.
# 171 (26 Nov 2026, the lane servers' "above the MTU" warnings): animals(rows, server_ms, part, parts): a batch over one packet is sent in parts that each fit (src/shared/row_parts.gd), so a lost fragment no longer loses the whole batch; the client takes a body away only once every part of its batch came. Client and server must be updated together.
# 170 (24 Nov 2026, Dave: skip the night when everyone sleeps): game_time(game_seconds) tells every client the clock after a night skip, and their copy jumps to it (sky, sun, weather). Client and server must be updated together.
# 169 (24 Nov 2026, Dave: "are fish pools actually a thing in the rivers yet because I have never seen any"): fish_jump(at, kind, seed), server to client, unreliable: a fish of a school jumped there (kind = size class * 4 + group); fish_shadows(rows), server to client, reliable: the schools within 40 m in shallow water, [x, y, z, radius, size class] per school (src/server/server_fish_signs.gd). Client and server must be updated together.
# 168 (24 Nov 2026, Dave: "give as much control to the client as it takes to make them feel natural"): a moving animal's row carries its plan, a Vector2 (x, z) of where it is walking to, after the six fixed fields and a dog foe, before the health share (server_animals plan, rows_near); the client draws every animal on the ground at the present, carried on along its way but never past its plan, and the server judges blows on all of them at present_ms (docs/design/ANIMAL_NETCODE.md "Plans"). Client and server must be updated together.
# 167 (23 Nov 2026, Dave: "not all animals charge they actually have actions built in to them"): animal rows may carry states 25 (STRIKE, a blow up close) and 26 (KICK, a kick behind) from server_big_game, each wound up where it stands; the client plays the model's own attack clip timed to land with the server's blow. Client and server must be updated together.
# 166 (23 Nov 2026, Dave's play test of the Map: "it needs to show the important stuff"): map_blocks(block_x, block_z, bytes, marks, paths): a block's landmarks seen by this character ([kind, x, z, label] rows, server_map.gd look_round) and its path cells (index * 4 + 1 path or 2 road); a cell's water may be 3 river or 4 marsh. Client and server must be updated together.
# 165 (23 Nov 2026, the status strip beside the hotbar: a player slowed or chilled saw nothing saying why): soak(percent, windy), how rain-soaked the clothes are in percent (steps of 10 until 30 Nov 2026, whole percent since; same wire) and whether the wind cuts through them, at hello and when either changes. Client and server must be updated together.
# 164 (23 Nov 2026, Dave: the comfort meter): comfort(tenths, target, trend, tip) replaces comfort(level, rested level, rested minutes, tip): the always-on meter 0..10 in tenths, the level it heads for, rising or falling, and the tooltip ("" = unchanged). Client and server must be updated together.
# 162 (23 Nov 2026, what players see of each other: an angler and an archer looked idle to the others): players rows gain `cast` (PlayersScript.cast_code: the rod float's spot from the body in decimetres, 0 none), so the others draw the line and the float; the client now sends the bow raised and drawn hand flags, drawn on the body. Client and server must be updated together. 161 (23 Nov 2026, a build 9257 client on a newer server had every call land on the wrong method and was never told why): the join handshake opens with the client's hi and its protocol (server_auth.gd); a server of another protocol answers old with the reason and drops it, and its ok and challenge carry its protocol, so a client on an older server says so. A client from before 161 hears nothing and says, after 15 s, that the server runs another build. Client and server must be updated together.
# 160 (23 Nov 2026, two players see the same world): ground_taken(kind, points, days): a dead branch picked, a tide-line node used or a bird nest robbed shows gone to the others too, and to a player walking in later; a pick at a branch taken today gives no stick; branches grow back the next game day. Client and server must be updated together.
# 159 (23 Nov 2026, what players see of each other): held_item gains the left-hand item and hand flags (bow raised, drawn, shield up, on a ladder); players rows gain left and more (a burning torch, those flags, eats and drinks); flight_seen (an arrow or thrown weapon leaving another player's hand, flown by the receiver). Client and server must be updated together. 155 (23 Nov 2026, Dave on the real server: "battle was almost impossible"): ACT_STRIKE b and count = the server ms the striker's screen showed the animals at (the row clock's draw time, and the present a committed charge is drawn at); the server judges the blow there, at most data/animals/animals.json rewind_max_ms back (server_animals pos_at). Client and server must be updated together.
# 158 (23 Nov 2026, the stutter hunt: a standing player's client logged "grass runs: block X came with N routes" again and again): trails() carries a block's routes once and again only when they change; when only the worn cells changed it carries trail_codec.gd ROUTES_SAME and the client keeps its routes (server_trails.gd updates_for). Client and server must be updated together.
# 157 (23 Nov 2026): ACT_SEEN before ACT_SHOOT and ACT_THROW: arrows and thrown spears are judged where the shooter saw the animals (server_items.shot_lag, server_animals target_on_segment).
# 156 (23 Nov 2026, Dave: sound "very broad and hard to pinpoint"; the coordinator: other players' blows, gathering and crafting heard nearby): action_cue (server to client, unreliable: another player's blow, pick or craft and where; src/stream/server_action_cues.gd). Client and server must be updated together.
# 155 (23 Nov 2026, Dave on the real server: "battle was almost impossible"): ACT_STRIKE b and count = the server ms the striker's screen showed the animals at (the row clock's draw time, and the present a committed charge is drawn at); the server judges the blow there, at most data/animals/animals.json rewind_max_ms back (server_animals pos_at). Client and server must be updated together.
# 154 (23 Nov 2026, Dave on the real server: animals "teleporting and jumping right through us"): a standing animal's row carries the send time; ENet never drops unreliable packets on purpose (data/network.json packet_throttle_*); see PROTOCOL.md. Client and server must be updated together.
# 153 (23 Nov 2026, Dave: "spotting animal markings should highlight the markings, make a slight sound and give xp for finding them"): sign_spotted(x, z), client to server, a trail sign this player has just spotted; the server checks it and trains Tracking (server_traps sign_found). Client and server must be updated together.
# 152 (23 Nov 2026, Dave: game trails "auto added to the map once you get to a certain skill level"): map_trails(block_x, block_z, routes), the game trails of a 256 m trail block this character has been near, kept in its map record (server_map.gd note_trails) and sent on joining and when new; the Map page draws them inside the surveyed cells at Tracking data/map.json trails_tracking and up. Client and server must be updated together.
# 151 (22 Nov 2026, the friends' play test: players could not see each other): report_position gains yaw (the body's facing); new my_look (client to server: the character's name, body model and body code), player_look (server to client: another player's look and worn pieces) and players (server to client, unreliable, about 8 a second: the other players within 150 m), src/stream/server_players.gd and src/client/player_view.gd. Client and server must be updated together.
# 150 (22 Nov 2026, Dave: "if you place a snare it will mark on your map"): trap_marks(rows), the snares and Bird traps this character has set, [[x, z, kind], ...] oldest first (server_traps.gd marks_of), sent when they change; the Journal Map page marks them. Client and server must be updated together.
# 149 (22 Nov 2026, Dave: game trails "where animals might travel occassionally and we could set traps or snares"): trails(block_x, block_z, bytes, routes), routes the block's trails between animal places (src/shared/trail_codec.gd decode_routes: [kind, world points]), drawn as matted grass. Client and server must be updated together.
# 148 (21 Nov 2026, Dave: animals "relaxing"): a grazer bedded down (resting, or its share by its active chance) is sent as state 19 (LIE, the companions' lying state) and drawn lying. Client and server must be updated together.
# 147 (21 Nov 2026, Dave's play test: "animals are still teleporting and not actually running"): animals(rows, server_ms), each row's field 5 the server ms its animal reached that position; the client draws animals on the server's timeline. Client and server must be updated together.
# 146 (20 Nov 2026, goblin camp life, Dave: the Ragtooth goblins "keep themselves busy", "if the player has a weapon they will take up defensive positions with thier spears"): held_item(number), the item in the player's hand, sent when it changes; npc rows state 4 (WORK: a goblin tribe member at a chore) and 5 (GUARD: standing its ground, spear forward). Client and server must be updated together.
# 144 (20 Nov 2026, bandit camps stage 3, the warnings, Dave 19 Nov: a woken site shows signs first): a bandit camp's cold fire pit (state 8) and a mark at the road whose world row extra, {"camp": 2, "marks": true, "tracks": [[dx, dy, dz, yaw], ...]} (at most 32), the client draws as boot prints with no pit; the lookout is a camp bandit (species 52) on the existing states. Client and server must be updated together.
# 143 (20 Nov 2026, bandit camps stage 2, Dave 19 Nov: "a campfire, a couple of tamed horses with saddles and a tent or two and from 1 to 5 bandits"): a woken camp is laid on the ground (a fire, 1-2 Lean-tos, horses tethered with state 22), bandits are animal species 52 drawn as the human ragdoll with states 22 tethered, 23 sit, 24 lie; the bandits' fire and Lean-tos refuse a player's use (docs/design/BANDIT_CAMPS.md). Client and server must be updated together.
# 142 (19 Nov 2026, abandoned mines, Dave: "abandoned mines that already have bracing"): cave_dressing bone kinds 6 (mine timber set), 7 (mine prop) and 8 (fallen set); a mine's leftover tools and ore lie as ordinary world items. Client and server must be updated together. 141 (19 Nov 2026, cave den signs, Dave: "natural caves will become dens for animals or creatures"): cave_dressing bone kinds 4 (den droppings) and 5 (den bedding) at the caves bears, wolves and foxes den in (TileTerrainData.animal_den_species). Client and server must be updated together. 139 (19 Nov 2026, Autoload, Dave: "an autoload button on carts and wagons or barrels and such", "a check box beside it to make it continuously autoload every 10 minutes"): ACT_AUTOLOAD 84 (a = the container, b = the item, 0 stops its standing autoload, count = 1 keeps loading it every 10 minutes): the container takes that item from the ground within 30 m, nearest first, as much as it holds; autoload_info(id, number) is the open container's standing autoload. Client and server must be updated together. 138 (19 Nov 2026, pipes laid from the hand, Dave: click a connection point, then the next; docs/design/PLUMBING_DESIGN.md s9): pipe_lay(slot, from, to): the held pipe lays one straight run from the connection point at `from` to `to` (another point, or the open air), or a held tap or drip head is fitted on the open pipe end at `to`; a pipe run row's extra gains pitch and len, a barrel's water_l; world_items structure row index 21 (a run's pitch, len and paid). Client and server must be updated together. 135 (19 Nov 2026, garden moisture stage 2, Dave: pipes run "into an irrigation trench"): ACT_DIG_TRENCH 83 (a = the held hoe slot, b = the way the player faces in whole degrees, at = the ground point): the hoe digs one 2 m irrigation trench piece, structure state 457. Client and server must be updated together. 134 (18 Nov 2026, server/client split A5): admin_status(on), the server tells a client after its hello whether its player key is an admin there; the client hides its Admin menu and admin keys when not. Client and server must be updated together. 133 (18 Nov 2026, server/client split step A1, Dave: the server refuses a client whose build number differs): hello(player_key, build) carries the client's stamped build number (src/shared/build_stamp.gd, 0 for an editor run), and a stamped server answers a different one with join_refused(text) and drops it. Client and server must be updated together. 132 (18 Nov 2026, server/client split A3, Dave: separate the parts): the client reads no world tiles; ask_summits / summits (the summits round a tile, for cap clouds and summit snow) and ask_fog_cells / fog_cells (a valley-fog window's cells, fog_ground.gd pack_cells) come from the server. Client and server must be updated together. 131 (18 Nov 2026, BugsList_Current.md entry 7, Dave: a sickle gathers everything in a 1.5 m radius and a scythe in 3 m in one swing): cut_swath (the held pack slot and the plants in the circle as chunk x, chunk z, flora id triples): one sickle or scythe swing. Client and server must be updated together. 130 130 (18 Nov 2026, audit finding 7, Dave approved 18 Nov): water_changed_in names a list of areas (Array of Rect2: the live water window, where it was, each dig window now and where they were), not one rectangle round them all. Client and server must be updated together. 129 (18 Nov 2026, BugsList_Current.md entries 5 and 6): ACT_TILL_GARDEN count = check * 10000000 + mode * 10000 + width * 100 + length (mode 0 Till Garden Grid with a 20 m blend, 1 Till Soil 2m; check asks only); ACT_PLANT_GRID (a = the held hoe slot, b = the item, count = check * 10000000 + yaw * 10000 + width * 100 + length, at = the grid centre): one click plants the grid from the crafting stock; hoe_verdict (kind, code, at, state 0 red / 1 green / 2 done, why, cells) answers both. Client and server must be updated together. 128 (18 Nov 2026, Dave: the ground took minutes to load): ask_edits_since and edits_since: at the join a client whose saved copy of a tile is at an older revision asks for the ground edits since, and forgets only the blocks round them instead of the whole tile. Client and server must be updated together. 127 (17 Nov 2026, Dave: survey a path at any distance; the survey line): ACT_HOE_GRADE_POINT b = 1 is the next marker of the same survey at any distance, up to 160 m from the player; a marker whose line crosses a building is refused; a path_patch row's extra gains road (a surveyed road: grass kept off 2 m either side); world_items structure row index 20. Client and server must be updated together. 126 (17 Nov 2026, Dave: "we should have to equip the saw then we can do it"; "if you are making something that requires a tool that tool must be in your hand"): ACT_CRAFT_QUEUE and ACT_CRAFT at.x = the held pack slot + 1; a recipe that keeps a tool (CraftStock.hand_tools) is refused without it in hand. Client and server must be updated together. 125 (16 Nov 2026, Dave: "I just want normal physics to work for logs"): loose logs are rigid bodies on the server; ACT_PUSH_LOG (a walker pushing a log) and logs_moved (a moving log's spot and full pose: rot_y, pitch, spin); a log row's extra gains pitch and spin. Client and server must be updated together. 124 (14 Nov 2026, hoe grid; Dave: till a garden with a sized and turned grid, level it, feather its edges): ACT_TILL_GARDEN (a = the held pack slot, b = the grid's turn in degrees, c = width * 100 + length, at = its centre); ACT_TILL b = the grid's turn in degrees (0 snaps to the metre cell as before); crops.json keys a bed by its position ("b" + 5 cm steps; old "x,z" keys move over at load). Client and server must be updated together. 123 (14 Nov 2026, Dave): the purse holds coins as received, purse(counts) in coins.json ladder order; only a trader redenominates (PROTOCOL.md). 122 (14 Nov 2026, Dave: "Gather plant fiber 0/50"): goals rows gain the amount needed and the count so far (fields 8 and 9), and goal_progress sends the counts of unfinished goals with an amount as they move. Client and server must be updated together. 121 (14 Nov 2026, GOALS-REPAIR WP-METAL R4): ACT_CHEST_PUT at.x is the store slot the stack was dragged onto + 1 (0 none); Coal or Charcoal dragged onto the Advanced smelter's input goes in as steel carbon. Client and server must be updated together. 120 (14 Nov 2026, GOALS-REPAIR WP-MAP): map_blocks (the charcoal Map: one block of the character's own surveyed cells, src/shared/map_codec.gd; server_map.gd); skills.json gains the mapping skill (its row index shifts nothing before it). 119 (14 Nov 2026, GOALS-REPAIR WP-GUIDE-UI): goals (the whole goal list in its authored order with each goal's how-to, reward and done flag, at the join; silent) and goal_done (a goal just completed and the copper it paid, for the Goal Achieved placard); `after` is no longer a lock. Client and server must be updated together. 118 (13 Nov 2026, BUGLIST-001 BUG-001; coordinator ruled yes, not Dave): ACT_MINE b = 1 means the swing struck nothing (the client's ray hit nothing; at is a point 2.5 m ahead of the eye): the server holds the tool's effort and gives nothing else (no stone, no wear, no practice), whatever lies under the point; b = 0 is a blow on the ground as before. Client and server must be updated together. 117 (13 Nov 2026): every swing names the tool in hand (Dave 13 Nov 2026): ACT_MINE a, ACT_HIT_SHRUB at.x, a carcass ACT_PROCESS at.x, ACT_REPAIR_STRUCT b and a chopping block ACT_USE_STRUCT count carry the held pack slot + 1; ACT_DIG, ACT_FILL, ACT_TILL and the ACT_HOE_* strokes use their a, the held pack slot. 116 (13 Nov 2026): the pack grows past 30 slots when full and gives empty end slots back, down to 30 (Dave 12 Nov 23:06Z; weight is its limit): Inventory.FORMAT 4 carries the slot count; a pack that changes size is sent as inventory_full. 115 (13 Nov 2026, TEST-013; 113 was set aside for it, 114 landed first): the tool in hand does the work, not the best one on the hotbar: a boulder ACT_HIT carries the held pack slot + 1 in count, a tree ACT_HIT and a wood ACT_PROCESS (trunk, stump, loose log) in at.x. 114 (13 Nov 2026): far_fires (lit campfires 100 m to 2 km off, nearest 32, for their smoke only; TEST-011, Dave approved far smoke 13 Nov 2026; 113 was left for the combat branch, which landed as 115). 112 (12 Nov 2026): the hotbar is the pack's slots 0 to 9, real slots (Dave, playtest TEST-008/006): ACT_HOTBAR_SET and the hotbar rpc are gone; characters.json "hotbar" is no longer read or written. 111 (12 Nov 2026): the Handcart and loaded crates (catalog Phase 10, M001-T17): ACT_CART (grab, let go, load a crate, set it down), cart_pull, items_moved; world_items.json version 3 (a crate's cart and bed spot); a structure row's extra gains "on" for a crate riding on a cart. 110 (12 Nov 2026): temporary food effects (catalog Phase 7): food_effects, food_ask, ACT_EAT b (the answer); serving platters (Phase 8): state 280, row extra board and portions, ACT_USE_STRUCT b. 109 (12 Nov 2026): carrying (catalog Phase 5, M001-T15): a bag's contents ride in its instance data (`bag` rows), so inventory bytes, inventory_slots, chest_contents and worn carry them; ACT_CHEST_OPEN / PUT / TAKE name a worn bag as container -1 - its worn position; clothing.json worn gains seven positions (27: back roll, four belt points, shoulder, chest strap). 108 (12 Nov 2026): storage locks and views (catalog Phase 9): ACT_CHEST_LOCK, ACT_VIEW_OPEN, ACT_VIEW_TAKE, ACT_VIEW_PUT, chest_lock, storage_view; world_items.json version 2. 107 (12 Nov 2026): clothing layers (catalog Phase 4a, M001-T11): worn carries one entry per worn position (clothing.json worn, "slot:layer", 20 today; the first eight are the old eight slots), and ACT_UNWEAR a is a worn position. 106 (12 Nov 2026): item instances (catalog Phase 1b): Inventory.FORMAT 3 and inventory_slots carry per-slot instance data after the slots, worn gains its pieces' instance data. 105 (10 Nov 2026): wheel_share (the sawmill ghost asks the server what its water wheel would give: ACT_WHEEL_ASK; water rules section 10). 104 (10 Nov 2026): worn carries eight slots (clothing.json outer and waist added at the end). 103 (10 Nov 2026): step_to (crafting at a station within the crafting reach moves you to it; data/items/station_step.json). 102 (9 Nov 2026): the admin spyglass (docs/design/spyglass_design.md): ACT_SPYGLASS, animal_info. 101 (9 Nov 2026): drink_points (the record's brook cells and spring heads in a flora chunk, for the E-to-drink prompt; docs/design/drink_prompt_design.md). 100 (8 Nov 2026): the pointer hotbar (docs/design/INVENTORY_CRAFTING_REPORT.md step 4): keys hold item numbers, not pack slots; ACT_HOTBAR_SET, hotbar. 99 (8 Nov 2026): bulk buttons and favourites (docs/design/INVENTORY_CRAFTING_REPORT.md step 3): ACT_BULK, ACT_FAVOURITE, favourites, bulk_done. 98 (8 Nov 2026): crafting stock (docs/design/INVENTORY_CRAFTING_REPORT.md step 2): ACT_CHEST_KEEP_OUT, ACT_CRAFT_STOCK, chest_info, craft_stock. 97 (8 Nov 2026): ice_holes (live ice fishing holes within 120 m and when each closes, for the ice look; #729). 96 (8 Nov 2026): animal_hit (the animal and body zone of a hit, to every player within 60 m) and a hurt animal's health share on its row (docs/design/hunt_feedback_server.md). 95 (8 Nov 2026): fire coals (76) and warm ash (77) world-item states, a fire row's glow. 94 (7 Nov 2026): deliver_fine_water (the dig regions' 2 m water, Sullivan water). 93 (5 Nov 2026): cave_dressing (a tile's cave bone piles and stalagmites/stalactites). 92 (4 Nov 2026): training (today's fitness training for the Tab screen). 91 (4 Nov 2026): nests (inland bird nest spots). 90 (4 Nov 2026): ACT_REPAIR_STRUCT (hammer repair of a worn building piece). 89 (3 Nov 2026): road_marker_done (88: water_changed_in, 87: cave_streams, #183)
# 137 (19 Nov 2026, server pick page, Dave: servers may have a password, 3 tries): every join passes the join handshake first (src/shared/server_auth.gd, Godot's SceneMultiplayer auth: ok / challenge / proof / wrong / busy) before the welcome; the block line answers a STATUS frame (block_link_server.gd KIND_STATUS) with the server's name, message, build, players and padlock. Client and server must be updated together. 135 (19 Nov 2026, garden moisture stage 2, Dave: pipes run "into an irrigation trench"): ACT_DIG_TRENCH 83 (a = the held hoe slot, b = the way the player faces in whole degrees, at = the ground point): the hoe digs one 2 m irrigation trench piece, structure state 457. Client and server must be updated together. 134 (18 Nov 2026, server/client split A5): admin_status(on), the server tells a client after its hello whether its player key is an admin there; the client hides its Admin menu and admin keys when not. Client and server must be updated together. 133 (18 Nov 2026, server/client split step A1, Dave: the server refuses a client whose build number differs): hello(player_key, build) carries the client's stamped build number (src/shared/build_stamp.gd, 0 for an editor run), and a stamped server answers a different one with join_refused(text) and drops it. Client and server must be updated together. 132 (18 Nov 2026, server/client split A3, Dave: separate the parts): the client reads no world tiles; ask_summits / summits (the summits round a tile, for cap clouds and summit snow) and ask_fog_cells / fog_cells (a valley-fog window's cells, fog_ground.gd pack_cells) come from the server. Client and server must be updated together. 131 (18 Nov 2026, BugsList_Current.md entry 7, Dave: a sickle gathers everything in a 1.5 m radius and a scythe in 3 m in one swing): cut_swath (the held pack slot and the plants in the circle as chunk x, chunk z, flora id triples): one sickle or scythe swing. Client and server must be updated together. 130 130 (18 Nov 2026, audit finding 7, Dave approved 18 Nov): water_changed_in names a list of areas (Array of Rect2: the live water window, where it was, each dig window now and where they were), not one rectangle round them all. Client and server must be updated together. 129 (18 Nov 2026, BugsList_Current.md entries 5 and 6): ACT_TILL_GARDEN count = check * 10000000 + mode * 10000 + width * 100 + length (mode 0 Till Garden Grid with a 20 m blend, 1 Till Soil 2m; check asks only); ACT_PLANT_GRID (a = the held hoe slot, b = the item, count = check * 10000000 + yaw * 10000 + width * 100 + length, at = the grid centre): one click plants the grid from the crafting stock; hoe_verdict (kind, code, at, state 0 red / 1 green / 2 done, why, cells) answers both. Client and server must be updated together. 128 (18 Nov 2026, Dave: the ground took minutes to load): ask_edits_since and edits_since: at the join a client whose saved copy of a tile is at an older revision asks for the ground edits since, and forgets only the blocks round them instead of the whole tile. Client and server must be updated together. 127 (17 Nov 2026, Dave: survey a path at any distance; the survey line): ACT_HOE_GRADE_POINT b = 1 is the next marker of the same survey at any distance, up to 160 m from the player; a marker whose line crosses a building is refused; a path_patch row's extra gains road (a surveyed road: grass kept off 2 m either side); world_items structure row index 20. Client and server must be updated together. 126 (17 Nov 2026, Dave: "we should have to equip the saw then we can do it"; "if you are making something that requires a tool that tool must be in your hand"): ACT_CRAFT_QUEUE and ACT_CRAFT at.x = the held pack slot + 1; a recipe that keeps a tool (CraftStock.hand_tools) is refused without it in hand. Client and server must be updated together. 125 (16 Nov 2026, Dave: "I just want normal physics to work for logs"): loose logs are rigid bodies on the server; ACT_PUSH_LOG (a walker pushing a log) and logs_moved (a moving log's spot and full pose: rot_y, pitch, spin); a log row's extra gains pitch and spin. Client and server must be updated together. 124 (14 Nov 2026, hoe grid; Dave: till a garden with a sized and turned grid, level it, feather its edges): ACT_TILL_GARDEN (a = the held pack slot, b = the grid's turn in degrees, c = width * 100 + length, at = its centre); ACT_TILL b = the grid's turn in degrees (0 snaps to the metre cell as before); crops.json keys a bed by its position ("b" + 5 cm steps; old "x,z" keys move over at load). Client and server must be updated together. 123 (14 Nov 2026, Dave): the purse holds coins as received, purse(counts) in coins.json ladder order; only a trader redenominates (PROTOCOL.md). 122 (14 Nov 2026, Dave: "Gather plant fiber 0/50"): goals rows gain the amount needed and the count so far (fields 8 and 9), and goal_progress sends the counts of unfinished goals with an amount as they move. Client and server must be updated together. 121 (14 Nov 2026, GOALS-REPAIR WP-METAL R4): ACT_CHEST_PUT at.x is the store slot the stack was dragged onto + 1 (0 none); Coal or Charcoal dragged onto the Advanced smelter's input goes in as steel carbon. Client and server must be updated together. 120 (14 Nov 2026, GOALS-REPAIR WP-MAP): map_blocks (the charcoal Map: one block of the character's own surveyed cells, src/shared/map_codec.gd; server_map.gd); skills.json gains the mapping skill (its row index shifts nothing before it). 119 (14 Nov 2026, GOALS-REPAIR WP-GUIDE-UI): goals (the whole goal list in its authored order with each goal's how-to, reward and done flag, at the join; silent) and goal_done (a goal just completed and the copper it paid, for the Goal Achieved placard); `after` is no longer a lock. Client and server must be updated together. 118 (13 Nov 2026, BUGLIST-001 BUG-001; coordinator ruled yes, not Dave): ACT_MINE b = 1 means the swing struck nothing (the client's ray hit nothing; at is a point 2.5 m ahead of the eye): the server holds the tool's effort and gives nothing else (no stone, no wear, no practice), whatever lies under the point; b = 0 is a blow on the ground as before. Client and server must be updated together. 117 (13 Nov 2026): every swing names the tool in hand (Dave 13 Nov 2026): ACT_MINE a, ACT_HIT_SHRUB at.x, a carcass ACT_PROCESS at.x, ACT_REPAIR_STRUCT b and a chopping block ACT_USE_STRUCT count carry the held pack slot + 1; ACT_DIG, ACT_FILL, ACT_TILL and the ACT_HOE_* strokes use their a, the held pack slot. 116 (13 Nov 2026): the pack grows past 30 slots when full and gives empty end slots back, down to 30 (Dave 12 Nov 23:06Z; weight is its limit): Inventory.FORMAT 4 carries the slot count; a pack that changes size is sent as inventory_full. 115 (13 Nov 2026, TEST-013; 113 was set aside for it, 114 landed first): the tool in hand does the work, not the best one on the hotbar: a boulder ACT_HIT carries the held pack slot + 1 in count, a tree ACT_HIT and a wood ACT_PROCESS (trunk, stump, loose log) in at.x. 114 (13 Nov 2026): far_fires (lit campfires 100 m to 2 km off, nearest 32, for their smoke only; TEST-011, Dave approved far smoke 13 Nov 2026; 113 was left for the combat branch, which landed as 115). 112 (12 Nov 2026): the hotbar is the pack's slots 0 to 9, real slots (Dave, playtest TEST-008/006): ACT_HOTBAR_SET and the hotbar rpc are gone; characters.json "hotbar" is no longer read or written. 111 (12 Nov 2026): the Handcart and loaded crates (catalog Phase 10, M001-T17): ACT_CART (grab, let go, load a crate, set it down), cart_pull, items_moved; world_items.json version 3 (a crate's cart and bed spot); a structure row's extra gains "on" for a crate riding on a cart. 110 (12 Nov 2026): temporary food effects (catalog Phase 7): food_effects, food_ask, ACT_EAT b (the answer); serving platters (Phase 8): state 280, row extra board and portions, ACT_USE_STRUCT b. 109 (12 Nov 2026): carrying (catalog Phase 5, M001-T15): a bag's contents ride in its instance data (`bag` rows), so inventory bytes, inventory_slots, chest_contents and worn carry them; ACT_CHEST_OPEN / PUT / TAKE name a worn bag as container -1 - its worn position; clothing.json worn gains seven positions (27: back roll, four belt points, shoulder, chest strap). 108 (12 Nov 2026): storage locks and views (catalog Phase 9): ACT_CHEST_LOCK, ACT_VIEW_OPEN, ACT_VIEW_TAKE, ACT_VIEW_PUT, chest_lock, storage_view; world_items.json version 2. 107 (12 Nov 2026): clothing layers (catalog Phase 4a, M001-T11): worn carries one entry per worn position (clothing.json worn, "slot:layer", 20 today; the first eight are the old eight slots), and ACT_UNWEAR a is a worn position. 106 (12 Nov 2026): item instances (catalog Phase 1b): Inventory.FORMAT 3 and inventory_slots carry per-slot instance data after the slots, worn gains its pieces' instance data. 105 (10 Nov 2026): wheel_share (the sawmill ghost asks the server what its water wheel would give: ACT_WHEEL_ASK; water rules section 10). 104 (10 Nov 2026): worn carries eight slots (clothing.json outer and waist added at the end). 103 (10 Nov 2026): step_to (crafting at a station within the crafting reach moves you to it; data/items/station_step.json). 102 (9 Nov 2026): the admin spyglass (docs/design/spyglass_design.md): ACT_SPYGLASS, animal_info. 101 (9 Nov 2026): drink_points (the record's brook cells and spring heads in a flora chunk, for the E-to-drink prompt; docs/design/drink_prompt_design.md). 100 (8 Nov 2026): the pointer hotbar (docs/design/INVENTORY_CRAFTING_REPORT.md step 4): keys hold item numbers, not pack slots; ACT_HOTBAR_SET, hotbar. 99 (8 Nov 2026): bulk buttons and favourites (docs/design/INVENTORY_CRAFTING_REPORT.md step 3): ACT_BULK, ACT_FAVOURITE, favourites, bulk_done. 98 (8 Nov 2026): crafting stock (docs/design/INVENTORY_CRAFTING_REPORT.md step 2): ACT_CHEST_KEEP_OUT, ACT_CRAFT_STOCK, chest_info, craft_stock. 97 (8 Nov 2026): ice_holes (live ice fishing holes within 120 m and when each closes, for the ice look; #729). 96 (8 Nov 2026): animal_hit (the animal and body zone of a hit, to every player within 60 m) and a hurt animal's health share on its row (docs/design/hunt_feedback_server.md). 95 (8 Nov 2026): fire coals (76) and warm ash (77) world-item states, a fire row's glow. 94 (7 Nov 2026): deliver_fine_water (the dig regions' 2 m water, Sullivan water). 93 (5 Nov 2026): cave_dressing (a tile's cave bone piles and stalagmites/stalactites). 92 (4 Nov 2026): training (today's fitness training for the Tab screen). 91 (4 Nov 2026): nests (inland bird nest spots). 90 (4 Nov 2026): ACT_REPAIR_STRUCT (hammer repair of a worn building piece). 89 (3 Nov 2026): road_marker_done (88: water_changed_in, 87: cave_streams, #183)

signal sign_spotted_requested(peer_id, x, z)
signal welcome_received(info: Dictionary)
signal blocks_requested(peer_id: int, keys: PackedInt32Array, urgent: int)
signal blocks_received(keys: PackedInt32Array, payloads: Array)
signal tile_changed_received(tile: Vector2i, revision: int)
signal dig_requested(peer_id: int, center: Vector3, radius: float)
signal dug_received(center: Vector3, radius: float)
signal filled_received(center: Vector3, radius: float, material: int)
signal flora_requested(peer_id: int, chunks: PackedInt32Array)
signal flora_received(chunk: Vector2i, bytes: PackedByteArray, water: PackedByteArray, full: bool)
signal position_reported(peer_id: int, position: Vector3, velocity: Vector3)
signal facing_reported(peer_id: int, yaw: float)
signal look_reported(peer_id: int, char_name: String, body: String, code: String)
signal cut_flora_requested(peer_id: int, chunk: Vector2i, id: int)
signal cut_swath_requested(peer_id: int, held_slot: int, plants: PackedInt32Array)
signal pipe_lay_requested(peer_id: int, slot: int, from: Vector3, to: Vector3)
signal flora_cut_received(chunk: Vector2i, id: int)
signal flora_stripped_received(chunk: Vector2i, ids: PackedInt32Array)
signal drink_points_received(chunk: Vector2i, cell_m: float, cells: PackedInt32Array, springs: PackedFloat32Array)
signal flora_fruit_received(chunk: Vector2i, ids: PackedInt32Array, taken: PackedInt32Array)
signal zone_received(biome_id: int)
signal vent_received(at: Vector3)
signal water_rate_requested(peer_id: int, direction: int)
signal water_rate_received(rate: float, busy: bool, spring_m3_s: float)
signal water_changed_received()
signal water_changed_in_received(areas: Array)
signal pulse_received()
signal quake_received(stage: int, strength: float, point: Vector3)
signal leak_received(points: PackedVector3Array, closeness: PackedByteArray)
signal ground_reset_received(tiles_stamp: String, starter_stamp: String)
signal water_flow_received(origin: Vector2, w: int, h: int, cell_m: float, raw_size: int, bytes: PackedByteArray)
signal fine_water_received(keys: PackedStringArray, packets: Array)
signal water_requested(peer_id: int, chunks: PackedInt32Array)
signal surface_requested(peer_id: int, x: float, z: float)
signal surface_received(x: float, z: float, y: float)
signal dump_requested(peer_id: int, x: float, y: float, z: float)
signal dump_received(text: String)
signal water_received(chunk: Vector2i, water: PackedByteArray)
signal cave_streams_received(tile: Vector2i, streams: PackedFloat32Array)
signal cave_dens_received(tile: Vector2i, dens: PackedVector3Array)
signal cave_dressing_received(tile: Vector2i, bones: PackedFloat32Array, formations: PackedFloat32Array)
signal shop_received(npc_id: String, title: String, ids: PackedStringArray, pay_milli: int, get_milli: int, buys: PackedStringArray, tired_ids: PackedStringArray, tired_milli: PackedInt32Array, stock: PackedInt32Array, supply_milli: PackedInt32Array, trader_purse: int)
signal trade_requested(peer_id: int, npc_id: String, kind: int, a: int, count: int)
signal held_reported(peer_id: int, number: int, left: int, flags: int)
signal purse_received(counts: PackedInt32Array)
signal carry_received(item_id: String)
signal trails_received(block_x: int, block_z: int, bytes: PackedByteArray, routes: PackedByteArray)
signal map_block_received(block_x: int, block_z: int, bytes: PackedByteArray, marks: Array, paths: PackedInt32Array)
signal chat_said(peer_id: int, channel: int, text: String)
signal chat_received(channel: int, from_name: String, text: String)
signal clan_acted(peer_id: int, kind: int, who: String, text: String)
signal clan_page_received(page: Dictionary)
signal town_book_received(pages: Dictionary)
signal reputation_received(ids: PackedStringArray, names: PackedStringArray, points: PackedInt32Array)
signal item_received(item_id: String, count: int, source: String)
signal notice_received(text: String)
signal goals_received(rows: Array)
signal goal_done_received(id: String, copper: int)
signal goal_progress_received(changes: Dictionary)   # protocol 122: goal id -> count so far
signal edits_since_requested(peer_id: int, tile: Vector2i, since: int)   # protocol 128
signal edits_since_received(tile: Vector2i, since: int, revision: int, spheres: PackedFloat32Array, whole: bool)   # protocol 128
signal summits_requested(peer_id: int, tile: Vector2i)   # protocol 132
signal summits_received(tile: Vector2i, tops: PackedVector3Array)   # protocol 132
signal fog_cells_requested(peer_id: int, origin: Vector2)   # protocol 132
signal fog_cells_received(origin: Vector2, bytes: PackedByteArray)   # protocol 132
signal road_marker_reached(at: Vector3)
signal survey_refused_at(last: Vector3)
signal hoe_verdict_got(kind: int, code: int, at: Vector3, state: int, why: String, cells: PackedByteArray)
signal chest_received(id: int, bytes: PackedByteArray)
signal chest_info_received(id: int, keep_out: bool, may_set: bool)
signal autoload_info_received(id: int, number: int)   # protocol 139
signal chest_lock_received(id: int, locked: bool, mine: bool, may_open: bool, wait_s: int, allowed: int)
signal storage_view_received(id: int, numbers: PackedInt32Array, counts: PackedInt32Array, containers: int)
signal stall_list_received(id: int, mine: bool, numbers: PackedInt32Array, counts: PackedInt32Array, prices: PackedInt32Array, lots: PackedInt32Array, till: int)
signal craft_stock_received(numbers: PackedInt32Array, counts: PackedInt32Array)
signal cart_pull_received(id: int, pace_dms: int)
signal raft_captain_received(id: int)
signal riding_received(id: int)   # protocol 199: the animal this player rides, 0 none
signal ride_wind_received(ok: bool)   # protocol 200: false while the ridden animal is blown (walk only)
signal sharpening_received(how: int, slot: int)
signal piece_look_received(id: int, text: String)
signal items_moved_received(ids: PackedInt32Array, positions: PackedVector3Array, yaws: PackedFloat32Array)
signal logs_moved_received(ids: PackedInt32Array, positions: PackedVector3Array, poses: PackedVector3Array)
signal step_to_received(position: Vector3, yaw: float)
signal wheel_share_received(at: Vector3, yaw_deg: int, percent: int, why: String)
signal favourites_received(flags: PackedByteArray)
signal bulk_done_received(kind: int, stacks: int, containers: int, ids: PackedInt32Array)
signal breath_received(deciseconds: int)
signal energy_received(percent: int)
signal sick_received(hours: int)
signal limp_received(percent: int)
signal soak_received(percent: int, windy: bool)
signal body_received(bpm: int, eta_s: int, phase: int)
signal remains_received(rows: Array)
signal worn_received(numbers: PackedInt32Array, insts: PackedByteArray)
signal npc_roster_received(rows: Array)
signal npcs_received(rows: Array)
signal player_look_received(peer_id: int, char_name: String, body: String, code: String, worn: PackedInt32Array)
signal action_cue_received(peer_id: int, cue: int, detail: int, at: Vector3)
signal fish_jump_received(at: Vector3, kind: int, seed_value: int)
signal fish_shadows_received(rows: PackedFloat32Array)
signal players_received(ids: PackedInt32Array, positions: PackedVector3Array, yaws: PackedFloat32Array, states: PackedByteArray, held: PackedInt32Array, times: PackedInt32Array, left: PackedInt32Array, more: PackedByteArray, cast: PackedInt32Array)
signal flight_seen_received(number: int, from: Vector3, velocity: Vector3, fire: bool)
signal ground_taken_received(kind: int, points: PackedVector3Array, days: PackedInt32Array)
signal animals_received(rows: Array, server_ms: int, part: int, parts: int)
signal animal_info_received(id: int, info: Dictionary)
signal blood_received(points: PackedVector3Array)
signal burrows_received(points: PackedVector3Array)
signal trap_marks_received(rows: Array)
signal map_pins_received(rows: Array)
signal map_pages_received(rows: Array)
signal map_page_block_received(map_id: String, block_x: int, block_z: int, bytes: PackedByteArray, marks: Array, paths: PackedInt32Array)
signal map_wall_received(wall_id: int, pins: Array)
signal map_wall_open_received(wall_id: int, title: String)
signal map_pin_acted(peer_id: int, kind: int, id: int, x: float, z: float, text: String)
signal animal_tags_received(rows: Array)
signal animal_acted(peer_id: int, kind: int, id: int, text: String)
signal store_named(peer_id: int, id: int, text: String)
signal map_trails_received(block_x: int, block_z: int, routes: PackedByteArray)
signal nests_received(points: PackedVector3Array, kinds: PackedByteArray)
signal ice_holes_received(points: PackedVector3Array, untils: PackedFloat32Array)
signal far_fires_received(points: PackedVector3Array, tiers: PackedByteArray)
signal npc_talk_requested(peer_id: int, npc_id: String, choice: int)
signal npc_say_received(npc_id: String, npc_name: String, text: String, voice_id: String, choices: PackedStringArray, ends: bool)
signal admin_place_requested(peer_id: int, kind: String, pos: Vector3, arg: String)
signal thought_received(line_id: String, text: String, kind: String)
signal skills_received(attributes: PackedInt32Array, rows: Array)
signal warmth_received(percent: int)
signal comfort_received(tenths: int, target: int, trend: int, tip: String)
signal died_received(cause: String, spawn: Vector3)
signal final_death_received(cause: String)
signal hit_number_received(at: Vector3, amount: int)
signal animal_hit_received(id: int, zone: int)   # MikeW's hunt_feedback connects (id, zone)
signal animal_hit_point_received(id: int, zone: int, at: Vector3)   # the same hit with its point, for later blood marks
signal vitals_received(hunger: int, health: int, weight_dkg: int, thirst: int, luck: int, fitness: int)
signal training_received(percent: int)
signal food_effects_received(rows: Array)
signal food_ask_received(slot: int, number: int, groups: PackedInt32Array)
signal reject_received(reason: int)
signal craft_queue_received(entries: Array, left_ms: int)
signal strain_received(strain_pm: int, state: int, fade_pm: int, stance: int)
signal hello_requested(peer_id: int, player_key: String, build: int)
signal join_refused_received(text: String)
signal forget_requested(peer_id: int, player_key: String)
signal logout_requested(peer_id: int)
signal tunnel_setting_requested(peer_id: int, on: bool, cave_in_s: int)
signal tunnel_settings_received(on: bool, cave_in_s: int)
signal start_at_received(position: Vector3)
signal wet_here_received(share: float)
signal admin_status_received(on: bool)
signal inventory_action_requested(peer_id: int, kind: int, a: int, b: int, count: int, at: Vector3)
signal game_time_received(game_seconds: float)
signal inventory_full_received(bytes: PackedByteArray)
signal inventory_slots_received(bytes: PackedByteArray)
signal world_items_received(added: Array, removed: PackedInt32Array)

# inventory_action kinds
const ACT_MOVE := 0       # a = from slot, b = to slot
const ACT_DROP := 1       # a = slot, count = how many, at = where it lands
const ACT_PICKUP := 2     # a = world item id (count on a Felled trunk: 8 or 12, the feet of log a saw cuts off it, protocol 182)
const ACT_ADMIN_GIVE := 3 # a = item number, count (admin tool; tests only)
const ACT_CRAFT := 4      # a = recipe number (data/items/recipes.json), at.x = the held pack slot + 1 (126): a kept tool must be in hand
const ACT_PLACE := 6      # a = slot of a placeable item, at = where (a campfire kit becomes a fire); b = lift steps, plus PlacementRules.FREE_PLACE_FLAG with snap off (R-BUILD-SNAP-TOGGLE, also on ACT_PLACE_BLUEPRINT)
const ACT_MINE := 8       # a = the held pack slot + 1 (from 117), b = 1 (from 118): the swing struck nothing, at is a point in the air and the swing only tires; b = 0: at = the point struck, the swing tires whatever it meets and on bare rock the pick or axe in hand gives stone
const ACT_HIT := 7        # a = tree id, b = flora chunk x, count = flora chunk z, at.x = the held pack slot + 1: one blow on a standing tree with the axe in hand; with b = HIT_BOULDER, a = a boulder's world id, count = the held pack slot + 1: one blow on a boulder with the pick or axe in hand
const HIT_BOULDER := -1000000   # the b of an ACT_HIT that strikes a boulder, not a tree
const ACT_PROCESS := 9    # a = world item id of a felled trunk, stump, loose log or carcass, at.x = the held pack slot + 1 (wood work; a carcass from 117): one blow with the axe in hand gives branches, leaves, bark, logs
const ACT_SPLIT := 10     # a = slot, count = how many go to the first empty slot
const ACT_DRINK := 24         # a = pack slot of a water container in hand, or -1: with a container that has room, fill it from the water at the player's feet; otherwise drink a mouthful (the server checks water within reach)
const ACT_FALL := 23          # a = the drop in centimetres the client landed from (only sent from the sound threshold, 6 m); the server decides the damage
const ACT_CRAFT_CANCEL := 22 # a = queue entry index (as last sent): cancel it and get its ingredients back
const ACT_CRAFT_QUEUE := 21  # a = recipe number, b = variant (0 plain; SmithingRules: Tempered, +1, +2), count = how many (1 to 20): queue crafts; ingredients are taken now; at.x = the held pack slot + 1 (126; 0 empty hands): a recipe that keeps a tool needs it there (CraftStock.in_hand)
const ACT_SLEEP := 26      # a = 1 fall asleep (lying, held Z for 3 s), 0 wake; the sleeping flag comes back as bit 4 of the strain() stance
const ACT_FILL := 27       # a = the held pack slot (-1: nothing; the shovel in hand from 117), at = the ground point under the crosshair: one shovel fill (spends a shovelful of soil, sand, gravel, clay or stone from the pack)
const ACT_DIG := 25        # a = the held pack slot (-1: nothing; the shovel in hand from 117), at = the ground point under the crosshair: one shovel dig (server checks shovel, reach, pace; DIGGING_DESIGN.md)
const ACT_STANCE := 20     # a = wanted stance: 0 stand, 1 crouch, 2 sit, 3 lie; the server answers in strain()
const ACT_LIGHT := 19      # a = fire world id: light a loaded fire (uses tinder from the pack, see cooking.json)
const ACT_EAT := 18        # a = pack slot: eat the food or apply the medicine in it (data/items/vitals.json); b = the answer to food_ask (protocol 110), 0 none
const ACT_USE_STRUCT := 17  # a = structure world id: use it (a chopping block splits one log into firewood with the axe in hand: count = the held pack slot + 1, from 117)
const ACT_CHEST_OPEN := 14 # a = chest world id: the server answers with chest_contents; a = -1 - worn position opens the bag worn there (protocol 109)
const ACT_CHEST_PUT := 15  # a = pack slot, b = chest world id (or -1 - worn position: a worn bag), count = how many to put in; at.x = the store slot it was dragged onto + 1, 0 none (protocol 121)
const ACT_CHEST_TAKE := 16 # a = chest slot, b = chest world id (or -1 - worn position: a worn bag), count = how many to take out
const ACT_ICEHOLE := 31   # a = slot of an axe or pick: one blow at the ice under you; the sixth opens a fishing hole
const ACT_FISH := 30      # a = slot of a fishing rod, at = where the cast lands (water): cast the line, and click again when it bites
const ACT_WEAR := 28      # a = pack slot: put on the clothing or gear in it, at its slot and wear_layer (the pieces it displaces go to the pack, which grows for them)
const ACT_UNWEAR := 29    # a = worn position index (data/items/clothing.json worn): take that piece off into the pack
const ACT_REPAIR := 13    # a = slot of a worn, broken or dull tool: sharpen a dull edge, else repair at its repair_station to its current maximum
const ACT_FUEL := 11      # a = fire world id: burn one stick (or a log) in the fire
const ACT_COOK := 12      # a = fire world id: roast one raw forage item at the fire
const ACT_GATHER_EDGE := 54  # at = the player's spot: take sea water into a container, or the tide-line node of the cell (data/items/shore_nodes.json)
const ACT_SET_SPAWN := 55   # a = a placed bed's world id: the bed becomes this character's spawn point (Dave 31 Oct 2026); the old one is unset
const ACT_TILL := 50       # a = the held pack slot (the hoe in hand from 117), at = the ground point: one hoe stroke tills a metre into a tilled bed (FARMING_SPEC.md step 2), b = the turn in degrees of the hoe grid it belongs to (124; 0: the bed snaps to the metre cell)
const ACT_PUSH_LOG := 81   # a = the log's world id, b = 1000 when sprinting + how square the walker meets it in hundredths (0 to 100), count = the level heading into it in degrees (atan2 of z over x), at = the touching point: a walker pushes a loose log (125)
const ACT_TILL_GARDEN := 80   # a = the held pack slot, b = the grid's turn in degrees, c = check * 10000000 + mode * 10000 + side_code(width) * 100 + side_code(length) (FarmRules: sides 1 to 10 as themselves, 20 to 100 as 11 to 19) (mode 0 the garden grid, 1 the 2 m soil patch; check: only answer), at = the grid's centre: level and till a garden (124, 129)
const ACT_PLANT_GRID := 82   # a = the held pack slot (the hoe), b = the item to plant, c = check * 10000000 + yaw * 10000 + side_code(width) * 100 + side_code(length), at = the grid's centre: plant every usable point from the crafting stock (129)
const ACT_DIG_TRENCH := 83   # a = the held pack slot (the hoe), b = the way the player faces in whole degrees, at = the ground point: dig one 2 m irrigation trench piece there, turned that way (135)
const ACT_ADMIN_SKILL := 85   # admin only, tests and the look rig (--shot-skill): a = the skill's place in skills.json "skills", count = the value it is set to (no protocol change)
const ACT_STUCK := 87   # at = where the body was stuck inside rock (feet, middle and eyes in solid ground) when the client stood it on a cave's or tunnel's floor near by (rescue.gd): the server, finding that point inside rock under the ground, carries the player to the nearest campfire out of the rock (Dave 23 Nov 2026); no protocol change: an older server ignores it and the client's own rescue stands
const ACT_STARS := 88   # the player looked at the Southern Cross on a clear night (star_reading.gd): the server counts it for the goal stars_south when it is night, the sky over them is clear and they are out under it (docs/design/STARS.md); no protocol change: an older server ignores it
const ACT_ANIMAL_CALL := 91   # a = the held pack slot (an animal call, tool_class "call"): blown once; calm animals of its kinds within reach come to see (QA #108, protocol 180)
const ACT_DECONSTRUCT := 92   # a = a pack slot holding a tool, weapon or armour piece: taken apart, its recipe's lasting materials back (R-ITEM-DECONSTRUCT, protocol 183)
const ACT_RAKE := 93   # a = the held pack slot (a Wooden - Rake, tool_class "rake"), at = the ground point aimed at: a stroke adds Leaves to the heap there near a hardwood tree (R-RES-LEAF-LITTER, no version change: a new kind)
const ACT_SWEEP := 94   # a = the held pack slot (a sword), b and count as ACT_STRIKE (protocol 155), at = the look: a wide sweep at every animal in the front arc within reach (TODO item 5, no version change: a new kind)
const ACT_RAFT := 95   # b = 0 take the tiller of raft a, 1 let go, 2 sail up a step, 3 sail down a step, 4 steer (a = -1, 0, 1), 5 drop or lift the anchor; answered with raft_captain (0 and 1) (LOG_RAFT.md, protocol 184)
const ACT_INSPECT := 96   # the player turned Inspect mode on (the ? key): the server counts it for the first goal, inspect (R-GOALS-ORDER, Dave 14 Dec 2026); no protocol change: an older server ignores it
const ACT_CHEST_MOVE := 97   # a = from store slot, b = container world id, count = to store slot: moves (merges or swaps) a stack inside an open container (QA #171); no protocol change: an older server ignores it
const ACT_PLAN_PIPE := 100   # a saved plan's pipe run or tap as a blueprint site (Dave 19 Dec 2026: "Pipes are blueprints also or they should be so you should be able to put them in the plans"): a = blueprint number, b = run length in mm + 100000 x (pitch in hundredths of a degree + 9000) (0 length for a tap), count = yaw in hundredths of a degree, at = the run's middle or the tap's spot; PLAN_REACH_M from the player. No protocol change, just a new kind
const ACT_STALL_PRICE := 101   # a = a sales stall's world id, b = an item number in it, count = its price a sale lot in copper (1 to 1,000,000): the owner only; answered with stall_list (R-TRADE-SALES-STALL, protocol 193)
const ACT_ADMIN_RIDE := 103   # admin only, the look rig (--shot-ride): a = 0 horse, 1 donkey: one spawned at `at`, tamed to the player at a new Food bowl, saddled and mounted by the real taming code (server_taming admin_ride; no protocol change)
const ACT_TOWN_RESET := 105      # admin only (design/TOWN_RESET_PLAN.md 4.6): the first press names the town whose land holds the admin and what a reset takes; the same press within 60 s resets it (its ground edits, pieces, roads and piles; player things stay). 104 is held by the compost bed branch. A new kind, no protocol change (as ACT_RESET_WORLD)
const ACT_STALL_BUY := 102     # a = a sales stall's world id, b = an item number, count = how many sale lots to buy, at.x = the price a lot the buyer saw (0: no check; a changed price refuses the buy); the coin goes into the stall's till; answered with stall_list (protocol 193)
const ACT_CLEAR_SITES := 99   # a = a blueprint site world id: the hammer's "Remove blueprints" takes it down and every blueprint of the player's own joined to it (within BuildingPlans.LINK_M, the plan reach); each gives back what was put in (Dave 18 Dec 2026; no protocol change, just a new kind)
const ACT_PIECE_LOOK := 98   # a = the piece world id the hammer in Repair mode aims at; answered with piece_look (protocol 189)
const ACT_ADMIN_MINE := 90   # admin only, the look rig (--shot-mine): at = a Mine shaft section's back-floor point, count = its yaw in degrees, b = 1 dug out and timbered at once, 0 an open guide (server_mines.admin_lay; no protocol change)
const ACT_DODGE := 89   # at = the flat way of the step (R-COMBAT-DODGE): the client has started a dodge; the server holds the body at the dodge's effort (exertion.json dodge) and keeps its cool-down; no protocol change: an older server ignores it
const ACT_SEEN := 86   # b = the server ms this screen showed the animals at, count = the same for a committed charge (the row clock, as ACT_STRIKE's b and count), sent just before ACT_SHOOT or ACT_THROW: the arrow or spear is judged against the animals where this player saw them, at most rewind_max_ms back (protocol 157)
const ACT_AUTOLOAD := 84   # a = a storage container's world id, b = the item number (0: stop its standing autoload), count = 1: keep loading it every 10 minutes: the container takes that item from the ground within 30 m of it, nearest first, as much as it holds (139); answered with autoload_info and a notice
# 51 was ACT_SOW (E on a bed sowed a seed from the pack), retired 19 Nov 2026 (Dave play test: seeds went in without the hoe in hand); sowing is ACT_PLANT_GRID only. A server ignores an unknown kind, so no protocol bump.
const ACT_HARVEST := 52    # a = the bed's world id: E on a ripe crop (step 5)
const ACT_WATER_BED := 53  # a = the bed's world id, b = the pack slot of the filled water container in hand (-1 none; refused if it holds no water): pours up to 8000 mL from the pack's containers on it, that container first (GOALS-REPAIR GA-04, A-3)
const ACT_HOE_PATH := 36     # a = the held pack slot (the hoe in hand from 117), at = the ground point under the crosshair: one hoe stroke treads a metre of path (clears grass, no height change)
const ACT_HOE_SMOOTH := 37   # a = the held pack slot (the hoe in hand from 117), at = the ground point under the crosshair: one hoe stroke levels the ground within 3 m toward the height the player stands at (a little under the feet on a built piece; 14 Nov 2026, no version change)
const ACT_HOE_GRADE_POINT := 42   # a = held slot (the hoe in hand from 117), b = 0 sets point A, 1 sets point B (the hoe grade line), at = the ground point: the server remembers the point for this player
const ACT_HOE_GRADE := 43    # a = the held pack slot (the hoe in hand from 117), at = the ground point under the crosshair: one hoe stroke brings the ground within 1.5 m toward the straight ramp from A to B (0.25 m at most, no items)
const ACT_SHOOT := 49          # a = pack slot of the bow, b = draw time in ms (clamped by the server), at = aim direction: one arrow from the first arrow item in the pack (data/items/bow.json; protocol 79, taken at merge)
const ACT_REPAIR_STRUCT := 59   # a = the placed piece's world item id, b = the held pack slot + 1 (from 117): with the hammer in hand, repair it from materials on the ground nearby, in containers within reach or in the pack (building_wear.json)
const ACT_DOUSE := 60          # a = hotbar slot of a burning torch in hand, b = 0 under water, 1 rain: a torch is marked out, a lantern becomes its dark item (flame_rules.gd; Dave 4 and 16 Nov 2026)
const ACT_RELIGHT := 61        # a = world id of a burning fire in reach: the first torch that went out (or dark lantern) in the pack is lit again from it
const ACT_TORCH_BURN := 63     # a = hotbar slot of a burning torch in hand, sent about once a second while it burns: the torch wears down (items.json burn_s) and scares animals (Dave 6 Nov 2026; no protocol change)
const ACT_PLACE_TORCH := 62    # a = hotbar slot of a torch in hand, b = 0 the ground, 1 a wall, count = yaw in degrees, at = the aimed point: stuck in the ground or on the wall (Dave 4 Nov 2026)
const ACT_PLACE_BLUEPRINT := 48   # a = blueprint number (data/items/blueprints.json), b = lift steps (plus FREE_PLACE_FLAG with snap off, PLAN_PLACE_FLAG for a saved plan piece: 40 m reach, R-BUILD-SAVED-PLANS), count = yaw degrees, at = the spot: placed from the hammer, the materials taken from the pack (no kit item); for a Mine shaft (structures.json "mine", 4 Dec 2026) b = its tilt in whole signed degrees (0 level) and count its section yaw (server_mines.gd)
const ACT_NET := 47          # a = pack slot of the shore net, b = 0 start (left button down), 1 cancel (let go), at = the water point in front: hold about 20 s at the water's edge, then 1 to 3 small fish (fishing.json "net"; no protocol change)
const ACT_ADMIN_ENERGY := 56   # admin only, tests: count = the energy (0 to 100) this character is set to (no protocol change)
const ACT_HIT_SHRUB := 57     # a = flora id, b = chunk x, count = chunk z, at.x = the held pack slot + 1 (from 117): a pickaxe in hand digs it up whole, an axe chops it into leaves and sticks; Dave 2 Nov 2026
const ACT_PLANT_BUSH := 58    # a = pack slot of a dug-up <species>_bush or a tree seed (drops.json trunk.felled_seeds), at = the ground under the crosshair: it is planted there (a tree seed as a sapling)
const ACT_NEW_PLAYER := 45   # admin only: this character starts over as a brand new player (empty pack, nothing worn, fresh vitals, Admin mode off) (no protocol change)
const ACT_SHOWROOM := 44     # a = 0 fill the showroom, 1 clear it and fill again (admin only), at = the spawn point the rows in data/items/showroom.json are laid out from: real world items
const ACT_CHEST_CLOSE := 34  # the player closed the container window: the server stops pushing its contents
const ACT_LITTER := 33     # at = a dead branch lying on the forest floor within reach: one stick into the pack (the client hides that branch)
const ACT_STRIKE := 32     # b, count = server ms the striker saw the animals at, and the present (protocol 155; 0 = judged now); a = the held slot (any item: Dave 19 Nov 2026, anything in hand is a weapon), at = aim direction: one blow at an animal in front (the server checks reach, pace and the item)
const ACT_CLEAR_DROPS := 38  # a = radius in metres (admin only): removes the loose dropped items within it of the player; no protocol change, just a new kind
const ACT_ADMIN_MODE := 39   # a = 1 on, 0 off (admin only): the Admin mode switch, off at every login (Dave 11 Nov 2026); while on, an admin crafts anything free (no protocol change)
const ACT_RESET_EDITS := 40  # admin only: delete every saved dig and fill (collapse rubble too) and reload the baked terrain for everyone
const ACT_DUMP_WATER := 41   # at = the point (admin only): the server writes the live water cells in a 40 m box there to a text file in its store
const ACT_LAND_TYPES := 46   # at = the point (admin only): the server classifies the land round it from the live water (lake, river, marsh, swamp, bog, floodplain), checks the springs near it and writes land_types_X_Z.txt (water land types, R1)
const ACT_THROW := 5      # a = slot, at = aim direction (the server starts the throw from the player)
const ACT_CHEST_KEEP_OUT := 64   # a = container world id, b = 1 keep it out of crafting and blueprint sites, 0 let them use it (the owner only, within chest reach; protocol 98)
const ACT_CRAFT_STOCK := 65      # ask for craft_stock: what a craft may use besides the pack (sent when the crafting window opens and when the pack changes while it is open; protocol 98). a = 1 the hammer list's poll, a = 2 the open window's poll (once a second)
const ACT_BULK := 66             # a = 0 Take all, 1 Store all (the open container), 2 Stack to nearby (own chests within 12 m holding the item), 3 Sort (the pack and an open chest; b = the sort key, sort_rules.gd: 1 name, 2/3 weight, 4/5 value, 6 spoils first, 0 name), 4 Drop all (the open container's stacks onto the ground at `at`, protocol 190); favourites and pack slots 1 to 10 never move; answered with bulk_done (protocol 99)
const ACT_FAVOURITE := 67        # a = pack slot, b = 1 favourite, 0 not: bulk buttons and Sort leave a favourite where it is; answered with favourites (protocol 99)
const ACT_SPYGLASS := 69         # a = 1 looking through the admin spyglass, 0 not; b = the watched animal id (0 none). Admin only: the server sends animals out to the spyglass radius and animal_info for the watched one; a non-admin gets animal_info(-1, {}). a = 2 (10 Nov 2026): looking through the spyglass item in pack slot `count` (no admin; the tier's radius, data/items/spyglass.json; refused without one)
const ACT_WHEEL_ASK := 70        # at = the sawmill ghost's spot, a = its turn in degrees, b = the kit's item number: what would its water wheel give there? Answered with wheel_share (protocol 105); a water piece's ghost (a structure with a water block) asks the same and gets percent -1 with placing's refusal words, or "" (23 Nov 2026, no protocol change: an older server does not answer, and the ghost keeps its colour)
const ACT_CHEST_LOCK := 71       # a = container world id, b = 0 set the code, 1 take the lock off, 2 enter a code, 3 let the player beside it in, 4 withdraw every grant; count = the code 0 to 9999 (four digits, leading zeros: 42 is "0042") for 0 and 2. Owner only but 2; answered with chest_lock (protocol 108)
const ACT_VIEW_OPEN := 72        # a = world id of a Storage sign or Warehouse desk within reach: answered with storage_view, the totals of the nearby containers this player may open (protocol 108)
const ACT_VIEW_TAKE := 73        # a = view world id, b = item number, count = how many: taken from those containers into the pack, nearest first; answered with storage_view (protocol 108)
const ACT_VIEW_PUT := 74         # a = view world id, b = pack slot (-1: every stack an open container there already holds), count = how many: into those containers; answered with storage_view (protocol 108)
const ACT_CART := 78             # b = 0 take the handle of cart a, 1 let go, 2 lift crate a onto the nearest free cart, 3 set crate a down off its cart; answered with cart_pull (0 and 1) (protocol 111)
const ACT_RESET_WORLD := 79      # admin only (BLOCKER-001, Dave 12 Nov 2026): the whole world loses every loose item, placed structure (with its contents) and campfire, then every dig and fill as ACT_RESET_EDITS; characters are kept (no protocol change, just a new kind)


@rpc("authority", "call_remote", "reliable")
func welcome(info: Dictionary) -> void:
	welcome_received.emit(info)


# An animal sign this player has just spotted (153, Dave 23 Nov 2026): the sign's spot on the ground. The server checks the spot, the
# player's Tracking and its own record of signs this character already found, and trains Tracking (server_traps sign_found).
@rpc("any_peer", "call_remote", "reliable")
func sign_spotted(x: float, z: float) -> void:
	if multiplayer.is_server():
		sign_spotted_requested.emit(multiplayer.get_remote_sender_id(), x, z)


@rpc("any_peer", "call_remote", "reliable")
func request_blocks(keys: PackedInt32Array, urgent: int) -> void:
	if multiplayer.is_server() and keys.size() % 4 == 0:
		@warning_ignore("integer_division")
		blocks_requested.emit(multiplayer.get_remote_sender_id(), keys, clampi(urgent, 0, keys.size() / 4))


@rpc("authority", "call_remote", "reliable")
func deliver_blocks(keys: PackedInt32Array, payloads: Array) -> void:
	blocks_received.emit(keys, payloads)


@rpc("authority", "call_remote", "reliable")
func tile_changed(tile: Vector2i, revision: int) -> void:
	tile_changed_received.emit(tile, revision)


@rpc("any_peer", "call_remote", "reliable")
func dig(center: Vector3, radius: float) -> void:
	if multiplayer.is_server():
		dig_requested.emit(multiplayer.get_remote_sender_id(), center, clampf(radius, 0.5, 8.0))


@rpc("authority", "call_remote", "reliable")
func dug(center: Vector3, radius: float) -> void:
	dug_received.emit(center, radius)


@rpc("authority", "call_remote", "reliable")
func filled(center: Vector3, radius: float, material: int) -> void:
	filled_received.emit(center, radius, material)


@rpc("any_peer", "call_remote", "reliable")
func request_flora(chunks: PackedInt32Array) -> void:
	if multiplayer.is_server() and chunks.size() % 3 == 0:
		flora_requested.emit(multiplayer.get_remote_sender_id(), chunks)


@rpc("authority", "call_remote", "reliable")
func deliver_flora(chunk: Vector2i, bytes: PackedByteArray, water: PackedByteArray, full: bool) -> void:
	flora_received.emit(chunk, bytes, water, full)


@rpc("any_peer", "call_remote", "reliable")
func cut_flora(chunk: Vector2i, id: int) -> void:
	if multiplayer.is_server():
		cut_flora_requested.emit(multiplayer.get_remote_sender_id(), chunk, id)


# One sickle or scythe swing (131): `held_slot` is the pack slot in hand; `plants` the grasses and bushes the client sees within the tool's radius, as
# chunk x, chunk z, flora id triples. The server checks the tool, the pace and each plant's distance, and harvests the ripe grain round the player itself.
@rpc("any_peer", "call_remote", "reliable")
func cut_swath(held_slot: int, plants: PackedInt32Array) -> void:
	if multiplayer.is_server():
		cut_swath_requested.emit(multiplayer.get_remote_sender_id(), held_slot, plants)


# Pipes laid from the hand (138, PLUMBING_DESIGN s9): `slot` is the held pack slot. A pipe lays one straight run from the connection point at `from` to
# `to`; a tap or drip head is fitted on the open pipe end at `to` (`from` unused). The server checks the points, the reach and the pack.
@rpc("any_peer", "call_remote", "reliable")
func pipe_lay(slot: int, from: Vector3, to: Vector3) -> void:
	if multiplayer.is_server():
		pipe_lay_requested.emit(multiplayer.get_remote_sender_id(), slot, from, to)


@rpc("authority", "call_remote", "reliable")
func flora_cut(chunk: Vector2i, id: int) -> void:
	flora_cut_received.emit(chunk, id)


@rpc("authority", "call_remote", "reliable")
func flora_stripped(chunk: Vector2i, ids: PackedInt32Array) -> void:
	flora_stripped_received.emit(chunk, ids)


@rpc("authority", "call_remote", "reliable")
func drink_points(chunk: Vector2i, cell_m: float, cells: PackedInt32Array, springs: PackedFloat32Array) -> void:
	drink_points_received.emit(chunk, cell_m, cells, springs)


# Fruit trees: how many pieces were taken from each of these trees this season (sent with a flora chunk and after every pick).
@rpc("authority", "call_remote", "reliable")
func flora_fruit(chunk: Vector2i, ids: PackedInt32Array, taken: PackedInt32Array) -> void:
	flora_fruit_received.emit(chunk, ids, taken)


@rpc("authority", "call_remote", "reliable")
func zone(biome_id: int) -> void:
	zone_received.emit(biome_id)


@rpc("authority", "call_remote", "reliable")
func vent(at: Vector3) -> void:
	vent_received.emit(at)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func report_position(position: Vector3, velocity: Vector3, yaw: float) -> void:
	if multiplayer.is_server():
		position_reported.emit(multiplayer.get_remote_sender_id(), position, velocity.limit_length(2000.0))
		facing_reported.emit(multiplayer.get_remote_sender_id(), yaw)   # protocol 151: the body's facing, for the other players' view of it


# Protocol 151: the character this client plays, as the others see it (character_store.gd: name, body model id, body code). Sent after hello.
@rpc("any_peer", "call_remote", "reliable")
func my_look(char_name: String, body_model: String, code: String) -> void:
	if multiplayer.is_server():
		look_reported.emit(multiplayer.get_remote_sender_id(), char_name, body_model, code)


# Protocol 151 (server_players.gd): another player's look and the item numbers it wears (one per worn position, as worn), sent when it changes
# and, for every player already here, to a player who just sent its own look.
@rpc("authority", "call_remote", "reliable")
func player_look(peer_id: int, char_name: String, body_model: String, code: String, worn_numbers: PackedInt32Array) -> void:
	player_look_received.emit(peer_id, char_name, body_model, code, worn_numbers)


# Protocol 151 (server_players.gd): the other players within 150 m, nearest first: peer ids, positions (the body's middle), facings (rotation.y),
# states (stance 0 stand / 1 crouch / 2 sit / 3 lie, +4 swimming, +8 a log on the shoulder), the item number in the hand (0 none) and the server
# ms each position came in; from 159 the left-hand item (torch, lantern, shield; 0 none) and `more` (PlayersScript MORE_*: a burning torch or
# lantern, bow raised, bow drawn, shield up, on a ladder, and bits 5..7 a count of eats and drinks); from 162 `cast`, the rod's float (PlayersScript.cast_code, 0 none). About eight times a second while one of them moved (they report five times a second, so in practice every send); again every second unchanged; empty once nobody is near.
@rpc("authority", "call_remote", "unreliable")
func players(ids: PackedInt32Array, positions: PackedVector3Array, yaws: PackedFloat32Array, states: PackedByteArray, held: PackedInt32Array, times: PackedInt32Array, left: PackedInt32Array, more: PackedByteArray, cast: PackedInt32Array) -> void:
	players_received.emit(ids, positions, yaws, states, held, times, left, more, cast)


# Another player's arrow or thrown weapon leaving the hand (159): item number, where it left (the eye), its velocity, burning or not. The
# receiving client flies it with the server's gravity (server_items.gd THROW_GRAVITY), look only. To players within 150 m but the thrower.
@rpc("authority", "call_remote", "unreliable")   # look only: a lost one is a missed arrow, and it never holds up the reliable channel
func flight_seen(number: int, from: Vector3, velocity: Vector3, fire: bool) -> void:
	flight_seen_received.emit(number, from, velocity, fire)


# Protocol 160: forest-floor pickups seen alike. kind 0 dead branches picked (the litter's branch middles), 1 tide-line nodes used (their
# shore cell's middle, y 0), 2 bird nests robbed (the nest's spot); days = the game day each was taken. Sent when one is taken to the players
# within 150 m, and every one round a player as it walks into a new 32 m square (server_items.gd _tell_taken_near).
@rpc("authority", "call_remote", "reliable")
func ground_taken(kind: int, points: PackedVector3Array, days: PackedInt32Array) -> void:
	ground_taken_received.emit(kind, points, days)


# Protocol 156 (server_action_cues.gd): another player's blow, pick or craft, heard where it happened: cue 1 a blow (detail = tool * 8 + material; material 5 a knife cut on a carcass),
# 2 a plant gathered (detail = the flora species id), 3 a craft being worked, again every 4.5 s while it goes on (detail = the recipe number), 4 a container
# opened, shut, filled or emptied (detail = op 0 to 3 + 4 for a chest's lid), 5 the player hurt by an attack (detail = health lost), 6 a mouthful of water,
# 7 a thing picked up off the ground (detail = its item number); 4 to 7 added 23 Nov 2026 without a new number: an older client plays nothing for a cue it does not know. Sent only to players within its earshot.
@rpc("authority", "call_remote", "unreliable")
func action_cue(peer_id: int, cue: int, detail: int, at: Vector3) -> void:
	action_cue_received.emit(peer_id, cue, detail, at)


# Protocol 169 (server_fish_signs.gd): a fish of a school jumped at `at` (on the water surface); kind = size class (0 small, 1 mid, 2 big) * 4 + group
# (0 small fish, 1 big: salmon, pike, carp, cod); seed_value varies the look. Sent only to players within 100 m, at most one per 3 s each.
@rpc("authority", "call_remote", "unreliable")
func fish_jump(at: Vector3, kind: int, seed_value: int) -> void:
	fish_jump_received.emit(at, kind, seed_value)


# Protocol 169 (server_fish_signs.gd): the schools within 40 m of this player in shallow water, [x, y, z, radius, size class] per school, nearest
# first (y the water surface); empty when none. Sent when the list changed.
@rpc("authority", "call_remote", "reliable")
func fish_shadows(rows: PackedFloat32Array) -> void:
	fish_shadows_received.emit(rows)


# A player pressed + (1) or - (-1): step the flow rate of all water.
@rpc("any_peer", "call_remote", "reliable")
func step_water_rate(direction: int) -> void:
	if multiplayer.is_server():
		water_rate_requested.emit(multiplayer.get_remote_sender_id(), clampi(direction, -1, 1))


@rpc("authority", "call_remote", "reliable")
func water_rate(rate: float, busy: bool, spring_m3_s: float) -> void:
	water_rate_received.emit(rate, busy, spring_m3_s)


# The server's heartbeat, four times a second (the client's connection indicator counts the silence between them).
@rpc("authority", "call_remote", "unreliable")
func pulse() -> void:
	pulse_received.emit()


# Earth shaking in an excavation that needs bracing (tech/EXCAVATION_BRACING_GROUND_DESIGN.md section 3): stage 2 creak, 3 shake,
# 4 throes (the collapse follows), strength 0..1000 per mille, point = the working cluster. The server sends it twice a second to
# players within 40 m of a cluster in stage 2 or later; nothing sends it yet (the tunnel timers are switched off until the bracing items exist).
# Dripping ceilings (protocol 73, Dave 2026-10-23): the ceiling points near the player with water within 4 m above them, nearest first
# (at most 24), and how close the water is (0..255). Twice a second, only while there are any. Drawn and heard on the client; no water is simulated.
@rpc("authority", "call_remote", "unreliable")
func leak(points: PackedVector3Array, closeness: PackedByteArray) -> void:
	leak_received.emit(points, closeness)


@rpc("authority", "call_remote", "unreliable")
func quake(stage: int, strength_pm: int, point: Vector3) -> void:
	quake_received.emit(stage, float(strength_pm) * 0.001, point)


# The server's water has new levels: clients ask again for the chunks they hold.
@rpc("authority", "call_remote", "reliable")
func water_changed() -> void:
	water_changed_received.emit()


# Protocol 88 (lag review, Steve 3 Nov 2026), a list since 130: the water moved only inside `areas` (Rect2s, world x, z metres: the live water
# window now and where it was, each dig window now and where they were): clients ask again only for the chunks they hold that touch one.
@rpc("authority", "call_remote", "reliable")
func water_changed_in(areas: Array) -> void:
	water_changed_in_received.emit(areas)


# The tile files changed (a bake finished): the server threw its generated ground
# away; clients drop their saved copy and load the ground again.
@rpc("authority", "call_remote", "reliable")
func ground_reset(tiles_stamp: String, starter_stamp: String) -> void:
	ground_reset_received.emit(tiles_stamp, starter_stamp)


@rpc("any_peer", "call_remote", "reliable")
func request_water(chunks: PackedInt32Array) -> void:
	if multiplayer.is_server() and chunks.size() % 2 == 0 and chunks.size() <= 4000:
		water_requested.emit(multiplayer.get_remote_sender_id(), chunks)


# Protocol 45: where the ground is under a point, so a player who stopped high in the air has the ground
# column below them loaded first (the client puts its streaming viewer there).
@rpc("any_peer", "call_remote", "reliable")
func request_surface(x: float, z: float) -> void:
	if multiplayer.is_server() and is_finite(x) and is_finite(z):
		surface_requested.emit(multiplayer.get_remote_sender_id(), x, z)


# Protocol 56: what the server's stores hold for one voxel (debug button "Dump ground here").
@rpc("any_peer", "call_remote", "reliable")
func request_dump(x: float, y: float, z: float) -> void:
	if multiplayer.is_server() and is_finite(x) and is_finite(y) and is_finite(z):
		dump_requested.emit(multiplayer.get_remote_sender_id(), x, y, z)


@rpc("authority", "call_remote", "reliable")
func dump_result(text: String) -> void:
	dump_received.emit(text)


@rpc("authority", "call_remote", "reliable")
func surface(x: float, z: float, y: float) -> void:
	surface_received.emit(x, z, y)


# Protocol 84 (85: float, R surface and A depth): the simulated water window as a render texture per 8 m cell, see src/water2/water_flow_texture.gd.
@rpc("authority", "call_remote", "reliable")
func deliver_water_flow(origin: Vector2, w: int, h: int, cell_m: float, raw_size: int, bytes: PackedByteArray) -> void:
	water_flow_received.emit(origin, w, h, cell_m, raw_size, bytes)


# Protocol 94: the dig regions' 2 m water (Sullivan water, docs/water/fine_drawing_2m.md). `keys` names every region drawn (drop the rest);
# each packet is [key, origin of cell (0, 0), w, h, cell_m, raw size, zstd bytes] in the form of deliver_water_flow.
@rpc("authority", "call_remote", "reliable")
func deliver_fine_water(keys: PackedStringArray, packets: Array) -> void:
	fine_water_received.emit(keys, packets)


@rpc("authority", "call_remote", "reliable")
func deliver_water(chunk: Vector2i, water: PackedByteArray) -> void:
	water_received.emit(chunk, water)


# Protocol 87: the streams running down a tile's spring caves and the pools at their springs (Dave 3 Nov 2026), as TileTerrainData.cave_streams.
@rpc("authority", "call_remote", "reliable")
func cave_streams(tile: Vector2i, streams: PackedFloat32Array) -> void:
	cave_streams_received.emit(tile, streams)


# Protocol 87: every cave den of a tile (floor points), sent with its cave streams: the den sounds play near them (Sound thread #211).
@rpc("authority", "call_remote", "reliable")
func cave_dens(tile: Vector2i, dens: PackedVector3Array) -> void:
	cave_dens_received.emit(tile, dens)


# Protocol 93: a tile's cave dressing (Dave 4 Nov 2026), as TileTerrainData.cave_bones (x, y, z, kind 0 animal / 1 human, yaw) and cave_formations
# (x, y, z, kind 0 stalagmite / 1 stalactite, height m, radius m); drawn by src/client/cave_dressing.gd.
@rpc("authority", "call_remote", "reliable")
func cave_dressing(tile: Vector2i, bones: PackedFloat32Array, formations: PackedFloat32Array) -> void:
	cave_dressing_received.emit(tile, bones, formations)



# A deliberate quit (Quit game, window close): sent before the connection ends. No such message = a disconnect (protocol 69).
@rpc("any_peer", "call_remote", "reliable")
func logout() -> void:
	if multiplayer.is_server():
		logout_requested.emit(multiplayer.get_remote_sender_id())


# Tunnel collapse switch (protocol 72, Dave 2026-10-23): an admin asks to turn it on or off and sets the cave-in duration (seconds, the
# server clamps to 120..1200); the server answers everyone with the settings now in force (also sent after hello).
@rpc("any_peer", "call_remote", "reliable")
func tunnel_setting(on: bool, cave_in_s: int) -> void:
	if multiplayer.is_server():
		tunnel_setting_requested.emit(multiplayer.get_remote_sender_id(), on, cave_in_s)


@rpc("authority", "call_remote", "reliable")
func tunnel_settings(on: bool, cave_in_s: int) -> void:
	tunnel_settings_received.emit(on, cave_in_s)


# Where this character resumes (protocol 69): sent after hello when the player has a saved spot (where they left, however they left,
# made safe by the server: server_items.start_position_for). Without it (a new character) the player stays at the world spawn.
@rpc("authority", "call_remote", "reliable")
func start_at(position: Vector3) -> void:
	start_at_received.emit(position)


# Protocol 185 (R-WORLD-CLIMATE-LATITUDE local rain): the rain share of the ground under the player (Weather.wet_scale_of), when it changes.
@rpc("authority", "call_remote", "reliable")
func wet_here(share: float) -> void:
	wet_here_received.emit(share)


# Protocol 134 (server/client split A5): after the hello, whether this player key is an admin on this server (always true with the admin
# check off). Only the client's menus follow it; the server checks every admin request itself.
@rpc("authority", "call_remote", "reliable")
func admin_status(on: bool) -> void:
	admin_status_received.emit(on)


@rpc("any_peer", "call_remote", "reliable")
func hello(player_key: String, build: int) -> void:
	if multiplayer.is_server() and player_key.length() <= 64:
		hello_requested.emit(multiplayer.get_remote_sender_id(), player_key, build)


# Protocol 133: the server runs another build than the hello named (BuildStamp.refusal says why, for the join window); the server
# drops the client a moment later.
@rpc("authority", "call_remote", "reliable")
func join_refused(text: String) -> void:
	join_refused_received.emit(text.left(400))


# Protocol 82: the client deleted a character; the server drops that character's record (inventory, vitals, learned recipes, goals). After hello only.
@rpc("any_peer", "call_remote", "reliable")
func forget_character(player_key: String) -> void:
	if multiplayer.is_server() and player_key.length() <= 64:
		forget_requested.emit(multiplayer.get_remote_sender_id(), player_key)


@rpc("any_peer", "call_remote", "reliable")
func inventory_action(kind: int, a: int, b: int, count: int, at: Vector3) -> void:
	if multiplayer.is_server():
		inventory_action_requested.emit(multiplayer.get_remote_sender_id(), kind, a, b, count, at)


@rpc("authority", "call_remote", "reliable")
func inventory_full(bytes: PackedByteArray) -> void:
	inventory_full_received.emit(bytes)


@rpc("authority", "call_remote", "reliable")
func inventory_slots(bytes: PackedByteArray) -> void:
	inventory_slots_received.emit(bytes)


# added: [[id, item number, count, position, state, extra], ...] (state 0 item, 1 lit fire, 2 burnt-out fire,
# 3 felled trunk, 4 stump; extra: Dictionary with species, yaw, length, radius for states 3 and 4); removed: ids
@rpc("authority", "call_remote", "reliable")
func world_items(added: Array, removed: PackedInt32Array) -> void:
	world_items_received.emit(added, removed)


# An action the server refused, so the client can play a cue: 0 too far, 1 no tool, 2 pack full (too heavy), 3 other.
@rpc("authority", "call_remote", "reliable")
func reject(reason: int) -> void:
	reject_received.emit(reason)


# The player's crafting queue (server side, keeps running with the screen closed): entries [[recipe number, crafts
# left], ...] head first, and the milliseconds left on the head craft. Sent on every change and at hello.
@rpc("authority", "call_remote", "reliable")
func craft_queue(entries: Array, left_ms: int) -> void:
	craft_queue_received.emit(entries, left_ms)


# Over-exertion (data/items/exertion.json): strain in thousandths (1000 = over-exerted), state 0 normal,
# 1 over-exerted, 2 fainted, 3 waking, fade in thousandths of the faint or wake time gone (state 2: 0 to 1000
# as vision then heartbeat fade out; state 3: 1000 down to 0 as they return). stance is the server's answer: 0 stand,
# 1 crouch, 2 sit, 3 lie (fainting forces 3; it also stands a sitting or lying player who walks off). Bit 4 (+4) = asleep (job 86).
@rpc("authority", "call_remote", "reliable")
func strain(strain_pm: int, state: int, fade_pm: int, stance: int) -> void:
	strain_received.emit(strain_pm, state, fade_pm, stance)


# The player's hunger (stomach percent), thirst (percent of a full body), luck (-10 to 10, fixed), health (points 0 to 100) and body weight (tenths of a kg) (at hello, after eating, and when a point changes).
@rpc("authority", "call_remote", "reliable")
func vitals(hunger: int, health: int, weight_dkg: int, thirst: int, luck: int, fitness: int) -> void:
	vitals_received.emit(hunger, health, weight_dkg, thirst, luck, fitness)


# Today's training (protocol 93): the hard work gathered today, in percent of a fitness point; at game midnight it turns into fitness.
@rpc("authority", "call_remote", "reliable")
func training(percent: int) -> void:
	training_received.emit(percent)


# Temporary food effects (protocol 110, data/items/food_effects.json, master s3.16): [[group index, item number, tier, real minutes left], ...]
# in food_effects.json order; at hello, after eating, and when a whole minute or the set changes.
@rpc("authority", "call_remote", "reliable")
func food_effects(rows: Array) -> void:
	food_effects_received.emit(rows)


# The question before eating (protocol 110): the food in pack `slot` (item `number`) would replace one of `groups` (group indexes).
# The client answers with ACT_EAT a = slot, b = the group to replace, or FoodEffects.DECLINE (9) to eat for calories only.
@rpc("authority", "call_remote", "reliable")
func food_ask(slot: int, number: int, groups: PackedInt32Array) -> void:
	food_ask_received.emit(slot, number, groups)


# The character died (protocol 34): what killed them, and where they come back. The server has already moved the pack onto
# remains, reset the vitals and put the player at the spawn point; the client fades out and in and moves the body there.
@rpc("authority", "call_remote", "reliable")
func died(cause: String, spawn: Vector3) -> void:
	died_received.emit(cause, spawn)


# A death with no return (protocol 83, data/items/death.json real_death): the server does not bring the character back; the client shows the death screen. Also sent at hello
# to a character that is already dead.
@rpc("authority", "call_remote", "reliable")
func final_death(cause: String) -> void:
	final_death_received.emit(cause)


# Floating damage text where the player's hit landed (protocol 86, Dave 2 Nov 2026). The client shows it unless the Gameplay toggle is off.
@rpc("authority", "call_remote", "reliable")
func hit_number(at: Vector3, amount: int) -> void:
	hit_number_received.emit(at, amount)


# A hit on an animal, for every player within 60 m of it (protocol 96, docs/design/hunt_feedback_server.md): which animal, the body zone
# (0 body, 1 head, 2 chest, 3 hip, 4 leg; MikeW's animal_view HIT_ZONES order) and the point. The client's hunt_feedback plays the
# reaction from animal_hit_received(id, zone); animal_hit_point_received also carries the point.
@rpc("authority", "call_remote", "reliable")
func animal_hit(id: int, body_zone: int, at: Vector3) -> void:
	animal_hit_received.emit(id, body_zone)
	animal_hit_point_received.emit(id, body_zone, at)


# The character's skills (protocol 37, data/items/skills.json): attributes [strength, memory] (-10..10) and one row
# [skill index in the file's "skills" order, working level 0..100, rusty 0/1, cap, training level, practised today 0/1, effective value, percent of the way to the next level 0..99, percent of today's gain left 0..100] for every skill the character has practised or reads above 1 through training.
# Sent at hello and when a level, attribute or rusty flag changes (at most every 5 s).
@rpc("authority", "call_remote", "reliable")
func skills(attributes: PackedInt32Array, rows: Array) -> void:
	skills_received.emit(attributes, rows)


# What the character wears (protocol 40, data/items/clothing.json): one item number per worn position in the file's `worn` order (protocol 107:
# "slot:layer", head:base, body:base, legs:base, feet:footwear, hands:base, back:base, body:outer, waist:base, then neck and the other layers),
# 0 = nothing, and the pieces' instance data (protocol 106: Inventory.inst_bytes, keyed by worn position index). Sent at hello and when it changes.
@rpc("authority", "call_remote", "reliable")
func worn(numbers: PackedInt32Array, insts: PackedByteArray) -> void:
	worn_received.emit(numbers, insts)


# Classic NPCs (protocol 45, data/npcs): the roster [[id, name, role, outfit, hold, hold class, body, hair], ...] at hello, then the NPCs within 120 m as
# [[id, position, heading radians, state], ...] (state 0 stand, 1 walk, 2 sit, 3 sleep) about four times a second when something changed.
@rpc("authority", "call_remote", "reliable")
func npc_roster(rows: Array) -> void:
	npc_roster_received.emit(rows)


@rpc("authority", "call_remote", "unreliable")
func npcs(rows: Array) -> void:
	npcs_received.emit(rows)


# Animals (protocol 48, data/animals/animals.json): the animals within 120 m as [[id, species number, position, heading radians,
# state 0 graze / 1 hop / 2 flee / 3 alert, server ms it reached that position (protocol 147)], ...], nearest 30, about four times a second
# when something near changed; server_ms is the server's clock as it sends them. A batch over one packet comes in parts (protocol 171,
# src/shared/row_parts.gd): part 0 to parts - 1, each with the same server_ms.
@rpc("authority", "call_remote", "unreliable")
func animals(rows: Array, server_ms: int, part: int, parts: int) -> void:
	animals_received.emit(rows, server_ms, part, parts)


# The admin spyglass (protocol 102, docs/design/spyglass_design.md): the watched animal's {name, young, level, hp, hp_max, state, temper, group,
# pack} about four times a second while an admin looks at it; {} when it is gone; id -1 when the player is not an admin (the view closes).
@rpc("authority", "call_remote", "unreliable")
func animal_info(id: int, info: Dictionary) -> void:
	animal_info_received.emit(id, info)


# The blood trail of wounded animals (protocol 55): positions of drops within 120 m, nearest 80, sent when the set changes.
@rpc("authority", "call_remote", "reliable")
func blood(points: PackedVector3Array) -> void:
	blood_received.emit(points)


# The charcoal Map's trap marks (protocol 150, server_traps.gd marks_of): [[x, z, kind], ...], the snares and Bird traps this
# character has set, oldest first, sent to its own connection when they change; map_knowledge.gd keeps them for the Map page.
@rpc("authority", "call_remote", "reliable")
func trap_marks(rows: Array) -> void:
	trap_marks_received.emit(rows)


# map_pin_act kinds (protocol 173, server_map.gd pin_act): the player's own marks on the Map page (tester idea QA #36).
const PIN_ADD := 0      # a new mark at x, z named text
const PIN_RENAME := 1   # mark id gets the name text
const PIN_REMOVE := 2   # mark id goes
const MAP_DRAW := 3     # protocol 191: your whole map is drawn on one Bark from the pack, giving a Bark map (server_map.gd draw)
const MAP_READ := 4     # id = the pack slot of a Bark map: its map becomes a page of your Map (server_map.gd read)
const MAP_MERGE := 5    # id = a page number (1 = the first page after your own): that page joins your own map and leaves the book
const MAP_DROP := 6     # id = a page number: that page leaves the book (the Bark map is kept)

@rpc("any_peer", "call_remote", "reliable")
func map_pin_act(kind: int, id: int, x: float, z: float, text: String) -> void:
	if multiplayer.is_server():
		map_pin_acted.emit(multiplayer.get_remote_sender_id(), kind, id, x, z, text)


# Bait taming (protocol 176, server_taming.gd): the tags of animals near this player, [[id, share, name, kind name, sex, level, mine], ...],
# sent when they change.
@rpc("authority", "call_remote", "reliable")
func animal_tags(rows: Array) -> void:
	animal_tags_received.emit(rows)


const ANIMAL_NAME := 0   # animal_act: tame animal `id` of yours gets the name `text`
const ANIMAL_ORDER := 1  # text: follow, stay, come or home (back to its bowl) (protocol 177)
const ANIMAL_POSTURE := 2  # text: passive, defensive or aggressive (protocol 177)
const ANIMAL_FEED := 3   # it eats a piece of the food in your hand (protocol 177); a Feedbag in hand: food from the pack (178)
const ANIMAL_ATTACK := 4  # it goes for the animal you last struck (protocol 178)
const ANIMAL_HITCH := 5   # it is put to the sleigh or wagon you hold (protocol 178)
const ANIMAL_SKID := 6    # log skidding, text bridle, attach, drop or unbridle (QA #106, protocol 181)
const ANIMAL_RIDE := 7    # riding tack, text saddle or unsaddle (G1 riding, protocol 194)

@rpc("any_peer", "call_remote", "reliable")
func animal_act(kind: int, id: int, text: String) -> void:
	if multiplayer.is_server():
		animal_acted.emit(multiplayer.get_remote_sender_id(), kind, id, text)


# QA #146 (protocol 192): the owner names container `id` (empty text clears the name).
@rpc("any_peer", "call_remote", "reliable")
func store_name(id: int, text: String) -> void:
	if multiplayer.is_server():
		store_named.emit(multiplayer.get_remote_sender_id(), id, text)


# This character's own map marks (protocol 173): [[id, x, z, name], ...], sent when they change.
@rpc("authority", "call_remote", "reliable")
func map_pins(rows: Array) -> void:
	map_pins_received.emit(rows)


# The Map's other pages (protocol 191, R-MAP-BARK-SHARE): the Bark maps this character has read, in page order, [[map id, who drew it,
# their marks [[id, x, z, name], ...]], ...]; sent when they change. A page's blocks come by map_page_block.
@rpc("authority", "call_remote", "reliable")
func map_pages(rows: Array) -> void:
	map_pages_received.emit(rows)


# One block of a page (protocol 191), as map_blocks carries one of your own map.
@rpc("authority", "call_remote", "reliable")
func map_page_block(map_id: String, block_x: int, block_z: int, bytes: PackedByteArray, marks: Array, paths: PackedInt32Array) -> void:
	map_page_block_received.emit(map_id, block_x, block_z, bytes, marks, paths)


# The marks of a clan wall map (protocol 202, R-MAP-CLAN-WALL): [[id, x, z, name], ...], sent to a player near frame `wall_id` when they
# change. Its blocks come by map_page_block with map id "wall:<wall_id>".
@rpc("authority", "call_remote", "reliable")
func map_wall(wall_id: int, pins: Array) -> void:
	map_wall_received.emit(wall_id, pins)


# Look closely (protocol 202): the Map opens on clan wall map `wall_id`, read only, under `title` ("The Oakhands clan map").
@rpc("authority", "call_remote", "reliable")
func map_wall_open(wall_id: int, title: String) -> void:
	map_wall_open_received.emit(wall_id, title)


# The Map's game trails (protocol 152, server_map.gd note_trails): one 256 m trail block's routes (trail_codec.gd decode_routes) this
# character has been near; map_knowledge.gd keeps them for the Map page.
@rpc("authority", "call_remote", "reliable")
func map_trails(block_x: int, block_z: int, routes: PackedByteArray) -> void:
	map_trails_received.emit(block_x, block_z, routes)


# Animal burrows (protocol 87, MikeW 3 Nov): ground positions of the burrows of living animals within 120 m, nearest 40, sent
# when the set changes. The client draws a mound at each (looks: Kathleen); with nothing connected the signal is ignored.
@rpc("authority", "call_remote", "reliable")
func burrows(points: PackedVector3Array) -> void:
	burrows_received.emit(points)


# Inland bird nests (protocol 91, MikeW 4 Nov): spots of the grouse (kind 0) and songbird (kind 1) nests within 120 m, sent when
# the set changes. For a nest look (Kathleen) and calls near a nest (Jason); with nothing connected the signal is ignored.
@rpc("authority", "call_remote", "reliable")
func nests(points: PackedVector3Array, kinds: PackedByteArray) -> void:
	nests_received.emit(points, kinds)


# Ice fishing holes (protocol 97, Kathleen frozen_water_look.md 5, Steve 8 Nov): up to 8 live holes within 120 m, nearest first, and the
# game seconds each stays open until (the client's age is from fishing.json ice.hole_game_h), sent when the set changes. For the ice look.
@rpc("authority", "call_remote", "reliable")
func ice_holes(points: PackedVector3Array, untils: PackedFloat32Array) -> void:
	ice_holes_received.emit(points, untils)


# Far campfire smoke (protocol 114, TEST-011, Dave approved 13 Nov 2026): the lit campfires farther than world_items' 100 m and within 2 km,
# nearest first, at most 32, and each one's tier (1 survival, 2 campfire, 3 bonfire), sent when the set changes. The client draws only their
# tall smoke column (src/client/far_smoke.gd).
@rpc("authority", "call_remote", "reliable")
func far_fires(points: PackedVector3Array, tiers: PackedByteArray) -> void:
	far_fires_received.emit(points, tiers)


# Talking (protocol 45): the player asks to talk to an NPC (choice -1) or picks a choice by index; the server answers with the NPC's
# line, the choices on offer and whether the talk ends. voice_id names the voice for text to voice (Mandy). Range, pace and every
# effect are checked on the server.
@rpc("any_peer", "call_remote", "reliable")
func npc_talk(npc_id: String, choice: int) -> void:
	if multiplayer.is_server():
		npc_talk_requested.emit(multiplayer.get_remote_sender_id(), npc_id, choice)


@rpc("authority", "call_remote", "reliable")
func npc_say(npc_id: String, npc_name: String, text: String, voice_id: String, choices: PackedStringArray, ends: bool) -> void:
	npc_say_received.emit(npc_id, npc_name, text, voice_id, choices, ends)


# Admin placement (protocol 45): kind "marker" with arg "bed", "chair" or "post" adds a world marker at pos; kind "npc" with an
# NPC id as arg moves that NPC's home to pos. The server refuses anyone whose player key is not in data/admin.json.
@rpc("any_peer", "call_remote", "reliable")
func admin_place(kind: String, pos: Vector3, arg: String) -> void:
	if multiplayer.is_server():
		admin_place_requested.emit(multiplayer.get_remote_sender_id(), kind, pos, arg)


# The owner's death markers (protocol 39): [[position Vector3, seconds until the remains are cleaned up], ...] for their remains
# that still hold gear. Sent at hello, when one appears and when one is emptied or cleaned up; the client counts the time down.
@rpc("authority", "call_remote", "reliable")
func remains_marks(rows: Array) -> void:
	remains_received.emit(rows)


# The inner voice (protocol 38, data/items/inner_voice.json): one remark of the character's own thoughts. `line_id` is stable
# for the line's text (the audio file inner_voice/<line_id>.ogg Sounds records for it), `kind` the group (vomit, diarrhea, ...).
# The client plays the audio if it exists and always shows the text as a subtitle.
@rpc("authority", "call_remote", "reliable")
func thought(line_id: String, text: String, kind: String) -> void:
	thought_received.emit(line_id, text, kind)


# Sickness from rotten food (protocol 38, data/items/sickness.json): game hours left, rounded up; 0 = well. At hello and on change.
@rpc("authority", "call_remote", "reliable")
func sick(hours: int) -> void:
	sick_received.emit(hours)


# A crippling injury (protocol 58, wolves): the share of normal speed the player may move at, 100 = no limp. At hello and on change.
@rpc("authority", "call_remote", "reliable")
func limp(percent: int) -> void:
	limp_received.emit(percent)


# Rain-soaked clothes (protocol 165, warmth.json soak_*, for the status strip): the soak in whole percent and whether the wind
# cuts through it (body_703 wet_wind_say_*). At hello and on change, from the server's full vitals look.
@rpc("authority", "call_remote", "reliable")
func soak(percent: int, windy: bool) -> void:
	soak_received.emit(percent, windy)


# The heart in the ears and the wake timer (protocol 59, sleep.json and exertion.json): beats per minute (0 when awake), real
# seconds until the sleeper or fainted player is awake again (steps of 5), and the phase: 0 awake, 1 falling asleep, 2 out
# (asleep or fainted), 3 waking. Sent whenever one of them changes.
@rpc("authority", "call_remote", "reliable")
func body(bpm: int, eta_s: int, phase: int) -> void:
	body_received.emit(bpm, eta_s, phase)


# The comfort meter (protocol 164, docs/COMFORT_DESIGN.md s11): the meter in tenths (0..100), the level it heads for (0..10), the trend (-1 falling,
# 0 steady, 1 rising) and the tooltip ("" = unchanged since the last one). At hello and whenever the tenths, the target or the trend change.
@rpc("authority", "call_remote", "reliable")
func comfort(tenths: int, target: int, trend: int, tip: String) -> void:
	comfort_received.emit(tenths, target, trend, tip)


# Body warmth, 0 to 100 percent (protocol 36, data/items/warmth.json): at hello and whenever the whole percent changes.
@rpc("authority", "call_remote", "reliable")
func warmth(percent: int) -> void:
	warmth_received.emit(percent)


# The energy pool, 0 to 100 percent (job 95): at hello and whenever the whole percent changes.
@rpc("authority", "call_remote", "reliable")
func energy(percent: int) -> void:
	energy_received.emit(percent)


# The game clock jumped (protocol 170, the night skip: everyone slept, the night passed to dawn): the client's copy takes the server's value again.
@rpc("authority", "call_remote", "reliable")
func game_time(game_seconds: float) -> void:
	game_time_received.emit(game_seconds)


# Air left under water in tenths of a second, or -1 when the head is above the surface (the oxygen symbol hides).
@rpc("authority", "call_remote", "reliable")
func breath(deciseconds: int) -> void:
	breath_received.emit(deciseconds)


# The contents of a chest the player opened (its slots in the inventory byte format: a body's remains may hold more than 30, protocol 116).
@rpc("authority", "call_remote", "reliable")
func chest_contents(id: int, bytes: PackedByteArray) -> void:
	chest_received.emit(id, bytes)


# The open container's "keep out" tick (protocol 98): true when its owner keeps it out of crafting and blueprint sites, and whether this player may
# change it (their own storage chest). Sent after chest_contents on opening and after ACT_CHEST_KEEP_OUT.
@rpc("authority", "call_remote", "reliable")
func chest_info(id: int, keep_out: bool, may_set: bool) -> void:
	chest_info_received.emit(id, keep_out, may_set)


# The open container's standing autoload (protocol 139): the item it takes from the ground every 10 minutes, 0 none. Sent after chest_info on
# opening and after every ACT_AUTOLOAD.
@rpc("authority", "call_remote", "reliable")
func autoload_info(id: int, number: int) -> void:
	autoload_info_received.emit(id, number)


# A lockable container's code lock as this player sees it (protocol 108): it has a code, this player owns it, may open it, must wait wait_s seconds
# before the next code, and (to the owner only) how many other players have access. Never the code. Sent on opening, when access is refused and after ACT_CHEST_LOCK.
@rpc("authority", "call_remote", "reliable")
func chest_lock(id: int, locked: bool, mine: bool, may_open: bool, wait_s: int, allowed: int) -> void:
	chest_lock_received.emit(id, locked, mine, may_open, wait_s, allowed)


# What a Storage sign or Warehouse desk shows this player (protocol 108): item numbers and totals over the containers it covers that this
# player may open, and how many such containers. Sent on ACT_VIEW_OPEN and after every ACT_VIEW_TAKE and ACT_VIEW_PUT.
@rpc("authority", "call_remote", "reliable")
func storage_view(id: int, numbers: PackedInt32Array, counts: PackedInt32Array, containers: int) -> void:
	storage_view_received.emit(id, numbers, counts, containers)


# A sales stall's goods (R-TRADE-SALES-STALL, protocol 193): each item number once, with how many it holds, its price a sale lot in copper and the
# lot; mine: this player owns it (the price window), else the customer's sale list; till: the coin in its till (owner only, else 0).
@rpc("authority", "call_remote", "reliable")
func stall_list(id: int, mine: bool, numbers: PackedInt32Array, counts: PackedInt32Array, prices: PackedInt32Array, lots: PackedInt32Array, till: int) -> void:
	stall_list_received.emit(id, mine, numbers, counts, prices, lots, till)


# What a craft may use besides the pack (protocol 98, docs/design/INVENTORY_CRAFTING_REPORT.md step 2): item numbers and counts lying within 3 m and
# in the player's own containers within 12 m that are not kept out. Sent on ACT_CRAFT_STOCK, after each craft request and after a keep-out change.
@rpc("authority", "call_remote", "reliable")
func craft_stock(numbers: PackedInt32Array, counts: PackedInt32Array) -> void:
	craft_stock_received.emit(numbers, counts)


# The cart this player holds the handle of (protocol 111): its world id (0: none) and its pace in tenths of m/s (the client walks no faster).
# Sent on taking the handle, when the pace changes by a tenth (load, grade, rough ground) and on letting go (by choice, a slip, a disconnect).
@rpc("authority", "call_remote", "reliable")
func cart_pull(id: int, pace_dms: int) -> void:
	cart_pull_received.emit(id, pace_dms)


# The animal this player rides (protocol 199, G1 riding): its id, 0 none. Sent on mounting and on getting off.
@rpc("authority", "call_remote", "reliable")
func riding(id: int) -> void:
	riding_received.emit(id)


# The ridden animal's wind (protocol 200, G1 riding 2): false when it is blown (it only walks), true when it has its wind back. Sent on every
# mount and when that changes.
@rpc("authority", "call_remote", "reliable")
func ride_wind(ok: bool) -> void:
	ride_wind_received.emit(ok)


# The Log raft whose tiller this player holds (protocol 184): its world id, 0 none. Sent on taking the tiller and on letting it go.
@rpc("authority", "call_remote", "reliable")
func raft_captain(id: int) -> void:
	raft_captain_received.emit(id)


# The player's own sharpening job (protocol 186), for the status strip and the sharpening sound: how 0 none, 1 whetstone, 2 grindstone;
# slot = the pack slot being sharpened (-1 none). Sent when a job starts, moves to the next tool or stops.
@rpc("authority", "call_remote", "reliable")
func sharpening(how: int, slot: int) -> void:
	sharpening_received.emit(how, slot)


# The condition of the piece a hammer in Repair mode aims at (protocol 189), the answer to ACT_PIECE_LOOK: "Rustic wall: 73 percent, 1168 of
# 1600 hit points", or empty text when the piece does not wear. Shown on the hammer's caption line.
@rpc("authority", "call_remote", "reliable")
func piece_look(id: int, text: String) -> void:
	piece_look_received.emit(id, text)


# Placed things that moved (protocol 111): a pulled cart and the crates riding on it, to the players who see them, each time the cart moves
# (about five times a second while pulled). Lost ones do not matter: the world sync sends the place again within a second.
@rpc("authority", "call_remote", "unreliable_ordered")
func items_moved(ids: PackedInt32Array, positions: PackedVector3Array, yaws: PackedFloat32Array) -> void:
	items_moved_received.emit(ids, positions, yaws)


# Loose logs that moved (protocol 125, server_items._roll_send): each one's point under its middle and its pose [rot_y, pitch, spin] in radians
# (lying_logs.gd), to the players who see it, every rolling.send_s while it moves. Lost ones do not matter: the last is sent when it settles and the
# world sync sends the place again.
@rpc("authority", "call_remote", "unreliable_ordered")
func logs_moved(ids: PackedInt32Array, positions: PackedVector3Array, poses: PackedVector3Array) -> void:
	logs_moved_received.emit(ids, positions, poses)


# What a water wheel would give at a sawmill ghost's spot (protocol 105, server_items._wheel_ask; water rules section 10): the share of full speed
# in percent (0: it would be refused) and why not ("" when it turns; dry, river, still, shallow, along, weak).
@rpc("authority", "call_remote", "reliable")
func wheel_share(at: Vector3, yaw_deg: int, percent: int, why: String) -> void:
	wheel_share_received.emit(at, yaw_deg, percent, why)


# The server moved this player to a station to craft there (Dave 10 Nov 2026, protocol 103; server_items._step_to_station): stand at `position`
# (on the ground) facing the station (`yaw`: the body's rotation.y).
@rpc("authority", "call_remote", "reliable")
func step_to(position: Vector3, yaw: float) -> void:
	step_to_received.emit(position, yaw)


# The pack's favourites (protocol 99): one byte per pack slot, 1 for a favourite. Sent at the join and whenever a flag changes or a favourite moves.
@rpc("authority", "call_remote", "reliable")
func favourites(flags: PackedByteArray) -> void:
	favourites_received.emit(flags)


# A bulk button's result (protocol 99), for the toast ("12 stacks into 3 chests") and the glow on each container that took or gave something:
# kind as ACT_BULK's a, how many stacks moved, how many containers and their world ids.
@rpc("authority", "call_remote", "reliable")
func bulk_done(kind: int, stacks: int, containers: int, ids: PackedInt32Array) -> void:
	bulk_done_received.emit(kind, stacks, containers, ids)


# One item gain for the pickup feed (protocol 60): sent to the player who gained it. source: pickup, harvest, craft, quest, trade, goal (the feed marks goal coins).
@rpc("authority", "call_remote", "reliable")
func item_gain(item_id: String, count: int, source: String) -> void:
	item_received.emit(item_id, count, source)


# A trader's window (protocol 62): what they sell (item ids), the multiples of an item's value you pay and they pay (thousandths),
# and the kinds of item they buy.
@rpc("authority", "call_remote", "reliable")
func shop(npc_id: String, title: String, ids: PackedStringArray, pay_milli: int, get_milli: int, buys: PackedStringArray, tired_ids: PackedStringArray, tired_milli: PackedInt32Array, stock: PackedInt32Array, supply_milli: PackedInt32Array, trader_purse: int) -> void:
	shop_received.emit(npc_id, title, ids, pay_milli, get_milli, buys, tired_ids, tired_milli, stock, supply_milli, trader_purse)


# Buy (kind 0, a = index in the shop's list) or sell (kind 1, a = pack slot). The server prices and checks everything.
@rpc("any_peer", "call_remote", "reliable")
func trade(npc_id: String, kind: int, a: int, count: int) -> void:
	if multiplayer.is_server():
		trade_requested.emit(multiplayer.get_remote_sender_id(), npc_id, kind, a, count)


# What the player holds now (146, Dave 20 Nov 2026: goblins at a camp react to "a weapon in hand"): the item number in the hand (0 empty), sent
# by the client when it changes, at most twice a second. The server keeps it only while that item is in the pack (server_items.gd held_number).
# From 159 also the left-hand item (0 none, kept only while in the pack) and flags (held_item.gd HAND_*: bow raised 1, bow drawn 2,
# shield up 4, on a ladder 8), shown to the other players (server_players.gd); a flag change is sent at once, at most ten a second.
@rpc("any_peer", "call_remote", "reliable")
func held_item(number: int, left: int, flags: int) -> void:
	if multiplayer.is_server():
		held_reported.emit(multiplayer.get_remote_sender_id(), number, left, flags)


# Game trails (protocol 65): one block of worn grass, compressed (src/shared/trail_codec.gd decode() gives {cell index: strength 0..1};
# index = local_x + local_z * 64 from the block's south-west corner; block = 256 m, cell = 4 m, see data/animals/trails.json).
# Sent for the 3 x 3 blocks around the player when they enter a block and when a block changes (at most every 30 s a block).
# routes (protocol 149): the block's trails between animal places, trail_codec.gd decode_routes (empty while not worked out).
# routes is trail_codec.gd ROUTES_SAME (protocol 158) when this peer already has the block's routes and only the cells changed.
@rpc("authority", "call_remote", "reliable")
func trails(block_x: int, block_z: int, bytes: PackedByteArray, routes: PackedByteArray) -> void:
	trails_received.emit(block_x, block_z, bytes, routes)


# The large log on the shoulder (protocol 64): its item id, "" when nothing is carried. The client counts its weight in the load
# and Mandy's character reads InventoryView.shoulder_id to show the carry pose.
@rpc("authority", "call_remote", "reliable")
func carry(item_id: String) -> void:
	carry_received.emit(item_id)


# The purse (protocol 123): how many of each coin the player holds, in data/items/coins.json ladder order (gold, silver, bronze, copper).
# Coins keep the denomination they came in until a trader changes them (Dave, 14 Nov 2026).
@rpc("authority", "call_remote", "reliable")
func purse(counts: PackedInt32Array) -> void:
	purse_received.emit(counts)


# Each NPC this player has a reputation with: ids, display names and points (protocol 61).
@rpc("authority", "call_remote", "reliable")
func reputation(ids: PackedStringArray, names: PackedStringArray, points: PackedInt32Array) -> void:
	reputation_received.emit(ids, names, points)


# Chat (protocol 172, server_clans.gd): a line the player typed on a channel (0 Public, 1 Clan, 2 Near); the server cleans, paces and sends it on.
@rpc("any_peer", "call_remote", "reliable")
func chat_say(channel: int, text: String) -> void:
	if multiplayer.is_server():
		chat_said.emit(multiplayer.get_remote_sender_id(), channel, text)


# A chat line for this player: its channel, the speaker's name ("" for a clan notice from the server) and the text.
@rpc("authority", "call_remote", "reliable")
func chat(channel: int, from_name: String, text: String) -> void:
	chat_received.emit(channel, from_name, text)


# clan_act kinds (protocol 172, land 195; server_clans.gd checks each): who is a character's tag, or a clan id for ACCEPT and DECLINE; text a new clan's name.
const CLAN_ASK := 0          # send me the Clan page
const CLAN_FOUND := 1        # text = the clan's name
const CLAN_INVITE := 2
const CLAN_ACCEPT := 3
const CLAN_DECLINE := 4
const CLAN_LEAVE := 5
const CLAN_MAKE_ELDER := 6
const CLAN_VOTE_KICK := 7    # start the vote (the starter's vote is yes)
const CLAN_VOTE_YES := 8
const CLAN_VOTE_NO := 9
const CLAN_CLAIM := 10       # an elder claims the land round where they stand (protocol 195, G13 clan land)
const CLAN_UNCLAIM := 11     # an elder gives the clan's land up
const CLAN_HALL := 12        # an elder makes the hall under a roof on the clan's land: the land grows to land_hall_r_m (G13 slice 2)
const CLAN_PAY := 13         # any member pays the land's upkeep from their purse: text = the days (G13 slice 3)

# A clan action from the Journal's Clan page (protocol 172, CLAN_* above): who is a character's tag or a clan id, text a new clan's name.
@rpc("any_peer", "call_remote", "reliable")
func clan_act(kind: int, who: String, text: String) -> void:
	if multiplayer.is_server():
		clan_acted.emit(multiplayer.get_remote_sender_id(), kind, who, text)


# The Clan page as this player sees it (server_clans.gd page_of): clan, elder, members, votes, invites, free.
@rpc("authority", "call_remote", "reliable")
func clan_page(page: Dictionary) -> void:
	clan_page_received.emit(page)


# Tom's ledger for an admin (protocol 207; town_admin_talk.gd sends it, town_book.gd shows it): ServerTown.ledger_pages plus "town" and "day".
@rpc("authority", "call_remote", "reliable")
func town_book(pages: Dictionary) -> void:
	town_book_received.emit(pages)


# The road builder has reached (or dropped) the marker at this point: the client takes the red flag down (protocol 89, Dave 3 Nov 2026).
@rpc("authority", "call_remote", "reliable")
func road_marker_done(at: Vector3) -> void:
	road_marker_reached.emit(at)


# The server refused a survey marker (a building in the way, too many waiting): the surveyor's line goes on from `last`, the survey's last marker it kept (protocol 127).
@rpc("authority", "call_remote", "reliable")
func survey_refused(last: Vector3) -> void:
	survey_refused_at.emit(last)


# The server's answer to a hoe grid (protocol 129): kind ACT_TILL_GARDEN or ACT_PLANT_GRID, the request's code and centre, state 0 red (why says why), 1 green,
# 2 done (a garden's countdown starts); cells, for a planting grid, one byte a point in FarmRules.grid_points order: 1 takes a plant, 2 would but the supplies run out, 0 not.
@rpc("authority", "call_remote", "reliable")
func hoe_verdict(kind: int, code: int, at: Vector3, state: int, why: String, cells: PackedByteArray) -> void:
	hoe_verdict_got.emit(kind, code, at, state, why, cells)


# The whole goal list for this character, in the authored order (protocol 119): rows as ServerItems.goals_rows. Sent at the join; the client shows no placard for it.
@rpc("authority", "call_remote", "reliable")
func goals(rows: Array) -> void:
	goals_received.emit(rows)


# A goal this character has just completed and the copper it paid (protocol 119): the client marks it done and shows the Goal Achieved placard once.
@rpc("authority", "call_remote", "reliable")
func goal_done(id: String, copper: int) -> void:
	goal_done_received.emit(id, copper)


# How far this character's unfinished goals with an amount have got (protocol 122): goal id -> count so far, only the ones that moved. The goal list carries them all.
@rpc("authority", "call_remote", "reliable")
func goal_progress(changes: Dictionary) -> void:
	goal_progress_received.emit(changes)


# A server asked to stop (stop.now: a restart or an update) tells every player this as a notice before it saves and closes their
# connections; the client shows it on its "connection lost" window (terrain_client.gd _on_server_lost). Any build of either side: a notice.
const SERVER_CLOSING := "The server is restarting. Everything is being saved: your character, your pack and the world. Join again in a minute or two."

# A short message for the player ("too many trunks lie here", and so on).
@rpc("authority", "call_remote", "reliable")
func notice(text: String) -> void:
	notice_received.emit(text)


# The charcoal Map (protocol 120, docs/design/PLAYER_CARTOGRAPHY_MAP_DESIGN.md): one 512 m block of the cells THIS character has surveyed,
# compressed (src/shared/map_codec.gd decode() gives {cell index: [q, height m, water, trees]}; index = local_x + local_z * 32, cells
# 16 m, data/map.json). Heights come rounded to the step of each cell's own Mapping skill q. Sent to the character's own connection
# only: every block on joining (a few a pass), then each block a survey changes. Nothing is ever sent for ground it has not surveyed.
# marks: the landmarks this character has seen in the block, [kind, x, z, label] (protocol 166); paths: its path cells, index * 4 + 1 path / 2 road.
@rpc("authority", "call_remote", "reliable")
func map_blocks(block_x: int, block_z: int, bytes: PackedByteArray, marks: Array, paths: PackedInt32Array) -> void:
	map_block_received.emit(block_x, block_z, bytes, marks, paths)


# Protocol 128 (Dave 18 Nov 2026, ground missing for minutes after a join): the client's saved copy of `tile` is at revision `since`; the
# server answers with edits_since.
@rpc("any_peer", "call_remote", "reliable")
func ask_edits_since(tile: Vector2i, since: int) -> void:
	if multiplayer.is_server():
		edits_since_requested.emit(multiplayer.get_remote_sender_id(), tile, since)


# The ground edits on `tile` after revision `since`, up to `revision` (x, y, z, radius each, oldest first; may hold a few more than
# that, which is harmless), or whole = true: the saved copy cannot be brought up to date and is dropped.
@rpc("authority", "call_remote", "reliable")
func edits_since(tile: Vector2i, since: int, revision: int, spheres: PackedFloat32Array, whole: bool) -> void:
	edits_since_received.emit(tile, since, revision, spheres, whole)


# Protocol 132 (server/client split A3): the client has no world tiles. It asks for the summits round the tile it is on (cap clouds,
# summit snow; summits.gd) and the server answers with the highest, highest first (server_coarse_ground.gd).
@rpc("any_peer", "call_remote", "reliable")
func ask_summits(tile: Vector2i) -> void:
	if multiplayer.is_server():
		summits_requested.emit(multiplayer.get_remote_sender_id(), tile)


@rpc("authority", "call_remote", "reliable")
func summits(tile: Vector2i, tops: PackedVector3Array) -> void:
	summits_received.emit(tile, tops)


# Protocol 132: the cells of the valley-fog window at `origin` (fog_ground.gd); the server answers with fog_cells (pack_cells; empty:
# no tile there), which the client builds into the cold-air floor.
@rpc("any_peer", "call_remote", "reliable")
func ask_fog_cells(origin: Vector2) -> void:
	if multiplayer.is_server():
		fog_cells_requested.emit(multiplayer.get_remote_sender_id(), origin)


@rpc("authority", "call_remote", "reliable")
func fog_cells(origin: Vector2, bytes: PackedByteArray) -> void:
	fog_cells_received.emit(origin, bytes)
