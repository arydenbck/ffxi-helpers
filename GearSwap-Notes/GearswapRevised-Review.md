# GearswapRevised review and patches (2026-12-02)

Package reviewed: `GearswapRevised-main.zip` (v0.960, built on GearSwap 0.940 plus upstream dev fixes to 2026-10-20).
Zip SHA-256: `b3bc0c95d3bd0d87ecdc4614bb3ecae29c08b95cdb9dec3f306505b4fdf45846`

## Security verdict
No malicious behavior found.
- No network code, `os.execute`/`io.popen`, DLLs/EXEs, base64 or obfuscated blobs, or path-traversal entries in the zip.
- `index.html` is static: one inline script, no external requests.
- `Variables.xlsx` has no macros or external links.
- Only 7 core files differ from stock 0.940: GearswapRevised.lua, flow, equip_processing, refresh, helper_functions, packet_parsing, triggers. All Mote/organizer/closetCleaner libs are byte-identical apart from whitespace.
- Bundled Rahvin GS suite (optional, in data/): uses `windower.send_ipc_message` (local, between your own clients only), `socket` only for a clock, and per-character settings.xml.
- Caveat: GearSwap already hands job files `io`, `dofile` and `loadstring`, so any fork runs with full client access. The risk is future updates. Pin the zip hash above.

## Performance (synthetic benchmark of the real code from both packages, stubbed 720-row bags; NOT a Windower measurement)
- Equip walk per event: 1,263 us -> 11 us (no gear asked), 1,575 -> 31 us (6-slot swap), 2,290 -> 73 us (16-slot swap).
- Bag rebuild per refresh: 2.5 ms -> 2.4 us (nothing changed), 195 us (one row renamed). Allocation per refresh about 436 KB -> 0.
- Identical gear choices on 300 random events.
- The author's whole-refresh figures (2.4-4.3 ms -> 0.74-0.80 ms) are the realistic in-game ones; not measured in game here.

## Install: it is NOT a drop-in for the GearSwap folder
- Windower loads `addons/<Name>/<Name>.lua`. Revised's main file is `GearswapRevised.lua` and `_addon.name` is `GearswapRevised`, which its delayed-cast callbacks use in `lua i GearswapRevised ...`.
- Extract it as its own folder `addons/GearswapRevised/`. Do not copy files over `addons/GearSwap/` (that mixes old and new modules).
- Never run both. `//lua unload gearswap`, then `//lua load gearswapRevised`; turn off GearSwap's autoload and put `lua load GearswapRevised` in init.txt.
- It reads job files from `addons/GearswapRevised/data` and `%APPDATA%/Windower/GearSwap`. Copy your job files and includes (Mirdain-Include etc.) into one of those.
- Anything that calls `lua i gearswap` will break.
- Behavior notes: the pretarget rewrite is upstream's (a command with no buildable packet is passed back to the game); the speed-up depends on every item-row writer calling `note_item_row`, so a job file or addon that edits `player.inventory` directly is the weak spot.

## Patches (marked "AB patch" in source; diff: `patches/GearswapRevised-AB-patches.diff`)
| ID | File | Change | Test result |
|---|---|---|---|
| B2 | flow.lua | send_action / pretarget_delayed_cast guard a vanished registry entry and print "Action expired before it could be sent" | stock raised an error; patched returns cleanly |
| B3 | helper_functions.lua | sub-second `created` stamp via registry_clock; ages measured from it | 4,000 trials: stock expired early in 2,030, patched 0 early / 0 late |
| B7 | triggers.lua | nil guard on the pet mob in 0x029 | stock errored on a despawned pet; patched ok |
| B8 | packet_parsing.lua | unknown buff ids skipped in 0x063 and 0x076 | stock errored; patched keeps known buffs |
| P5 | triggers.lua | death-id set built once; get_player only for unable_to_use messages | get_player calls on irrelevant packets: 1 -> 0 |
| P7 | targets.lua | 0.5 s party-membership cache; cheap-first name lookup, nil-name safe | 300 random worlds identical; get_party calls 7,200 -> 300 |

Not applied (still open): Mirdain-Include B1 (is_busy typo), B5 (AutoItem chain), B6 (dead chat handler), P3/P6 (wrapped events), P8-P10; P12 in Mote-TreasureHunter; B9.
Not tested in game. The test scripts ran on stubbed Lua 5.3 data, not Windower's Lua 5.1.
