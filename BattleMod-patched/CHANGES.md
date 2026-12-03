# BattleMod 3.34-ab1 — what changed

Install: back up `addons/battlemod`, copy `battlemod.lua`, `parse_action_packet.lua`, `generic_helpers.lua`, `statics.lua` over the originals, copy the three `filters-*.xml` into `addons/battlemod/data/filters/`, then `//lua r battlemod`. Your `settings.xml` and `colors.xml` are not touched. To revert, put your backup back.

## Bugs fixed
| # | Where | Fix |
|---|---|---|
| 1 | parse 146-158, 166, 339 | Target condensing crashed when a folded target still had an add-effect or a second action. Now only single-action targets fold, and only when their add-effect/spike parts are absent or identical; condensed targets are skipped by the print loop. |
| 2 | bm 339/385/387/430/473/559, parse 223/338/389/849/853/864 | Unknown buff / item / message / ability ids no longer throw. |
| 3 | parse player_info | `Self.buffs` was stale (captured once at load), so Domain/Reive/Besieged never promoted mobs to `enemies` after load. The party snapshot now also carries the live buff state, and `Self` refreshes with it. |
| 4 | statics | `message_map[420]` was assigned twice (the second wiped 424). Merged. |
| 5 | parse get_spell | `category == 2 and category == 12` (never true) fixed to `or`. Ranged / Sange / Barrage names now resolve. |
| 6 | parse ~100 | Spike-effect condensing compared a value with itself; now compares m with r. |
| 7 | parse ~48/125 | Spike filter was asked about the main message (often just zeroed) instead of the spike message. |
| 8 | parse get_spell | Resource rows were mutated (`name`, `number`, `item2`, ...). Stale `number` leaked into later messages and Greek-letter mob moves re-coloured on every use. Writes now go to a view over the row. |
| 9 | bm colortest | Loop stopped at 262 of 508 colours. |
| 10 | generic check_filter | Unknown filter name errored; now treated as "don't filter". |
| 11 | bm | Leaked globals (`a`, `z`, `b`, `c`, `loc_col`); `options_load` nil-mob guard; `0x01B` unknown job guard; help text `showonernames`; `_addon.version` 3.34-ab1. |
| 12 | statics | `<? xml` typo in the default colors template. |

## Performance
- `player_info` takes one party snapshot per action packet / 0x029 message instead of calling `get_party()` 1-4 times per entity (and one claim-lookup loop per mob).
- Constant tables hoisted out of per-line code (`T{}`/`S{}` built on every displayed line, in `simplify_message`, `get_prefix`, `get_spell`, condensation).
- `T{}` lists with linear `:contains` replaced by `FS{}` sets (`non_block_messages`, `passed_messages`, `block_modes`, `message_map`, `common_nouns`, `plural_entities`, ...).
- 0x00E handler reads the mask first and bails out; noun tracking is O(1).
- `fieldsearch` memoized.
- Dead code removed (`condense_actions`, `condense_targets`, unreachable branches).

## Filters
`filters-DNC/WAR/WHM.xml` upgraded to the current schema. Every value you set is preserved. Your old `monsters` section is copied to both `monsters` and `enemies` (party-claimed mobs), which were bypassing it. `my_fellow` keeps stock defaults.

## Known limits
- Tested on a stub environment (synthetic resources, random worlds), not in game.
- Left as is: `<target>` filter option and `tpstatuses` setting are not read anywhere in this code; `default_color_table` disagrees with the XML defaults (only matters for missing keys).
