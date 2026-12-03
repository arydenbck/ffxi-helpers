# GearSwap non-job audit: findings (2026-12-02)

Scope: GearSwap core 0.940, Mirdain-Include, Mote libraries, Arislan-Globals, organizer-lib, closetCleaner (job luas excluded).
Status: B2, B3, B7, B8, P5 and P7 are patched for GearswapRevised (see `patches/`); B4, P1, P2 and P4 are already fixed in GearswapRevised. The rest are open.
Coverage: core files and Mirdain-Include were read in full or in the relevant sections. Mote-Include, Mote-Utility, Mote-SelfCommands, organizer-lib and closetCleaner were only skimmed. validate.lua was not read line by line. The 0x028 actor-id offset used for the P4 pre-filter is consistent with Windower's packet layout but was not run in game.

## Performance (ranked by impact)

| # | Where | Problem | Fix |
|---|---|---|---|
| P1 | refresh.lua 337-341 | Every refresh_player rebuilds per-bag item lists for all bags, outside the dt>0.5 gate | Mark bags dirty on item packets (0x01D/0x020/0x01F); rebuild only dirty bags |
| P2 | equip_processing.lua 136-214 | unpack_equip_list always scans all equippable bags, even when equip_list is already empty | Early return when nothing is left to find |
| P3 | Mirdain-Include 3014 | 'action' handler registered through the wrapper: every action pays refresh_globals + equip_sets (worst in busy zones) | Use windower.raw_register_event and filter to the player's own actor id first |
| P4 | triggers.lua 176-193 | parse_action runs before the actor filter | Pre-filter by actor id (player, pet, party) before parsing |
| P5 | triggers.lua 288-324 | get_player() called for every 0x029 packet | Check the message first, then call get_player() |
| P6 | Mirdain-Include (chat message handler) | Same wrapper cost as P3 on every chat line; the handler is dead code because of B6 | Fix B6 or remove the handler |
| P7 | targets.lua | target_complete calls get_party() on each target resolution; the name path loops all of get_mob_array() | Cache party membership; test cheap fields first |
| P8 | Mirdain-Include 553, 564 | get_ability_recasts and get_spell_recasts on every precast check | Fetch once per precast and reuse |
| P9 | Mirdain-Include 1966-1974, 2071-2076 | Ammo count and cloak lookups walk 9 bags by hand per call | One lookup helper, or cache counts and rebuild on item change |
| P10 | Mirdain-Include 2330, 2345, 2423, 2523 | res.items:with / res.spells:with scan whole resource tables; two_hand_check repeats it | Build a name-to-id table once |
| P11 | helper_functions.lua 771-798 | remove_old_entries runs every cast with integer-second keys | Clock-based expiry (also fixes B3) |
| P12 | Mote-TreasureHunter | cleanup_tagged_mobs loops the table on every action | Throttle to once every few seconds |

Startup only: statics.lua 73-100 loops all of res.items once at load.

## Bugs (ranked by severity)

- **B1 (Mirdain 2870, 2880):** the busy check is typed `is_busy` but the variable is `is_Busy`. Require_Update and Cycle_Timer ignore the busy guard and can swap gear mid-cast. A plausible cause of "start but fail to finish" casts in busy content.
- **B2 (flow.lua 428-431):** send_action sets command_registry[ts].midaction with no nil guard. If cast_delay plus lag lets the registry entry expire first, it throws before the packet is sent and the cast never goes out.
- **B3 (helper_functions.lua 771-798):** registry expiry uses integer-second keys, so entries can expire early (or late). Feeds B2.
- **B4 (flow.lua 248-253):** sets storedcommand = nil and then concatenates it (nil concat error), which hides the real cause behind the debug message.
- **B5 (Mirdain 521):** the `elseif AutoItem and not buffactive['Muddle']` branch swallows the WS/JA/RecastTimers checks whenever AutoItem=true.
- **B6 (Mirdain 2998-3011):** `if mode ~= 3 or mode ~= 4 then return end` is always true, so the chat handler never runs. Should be `and`.
- **B7 (triggers.lua 288-324):** get_mob_by_index(pet_index).id is unguarded; it errors if the pet despawns mid-packet.
- **B8 (packet_parsing.lua 442-476, 586-606):** res.buffs[buff_id].name is unguarded; a buff id missing from the resources throws in packet parsing.
- **B9 (Mirdain 1740-1758):** the is_Busy timeout and cancel logic can silently drop a queued action.
- **B10 (targets.lua):** ispartymember is never reset to false on a reused table. Minor.

Line numbers refer to GearSwap 0.940 and the Mirdain-Include version audited; they will drift in other versions.
