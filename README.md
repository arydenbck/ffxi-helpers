# ffxi-helpers

Windower 4 addons for Final Fantasy XI.

> ## ⬇️ Download
> Each addon is available as a single zip, so you never need the whole repository. Click the link in the table, extract it into your Windower `addons/` folder, and load it in game. No other files are needed. Every zip is rebuilt automatically from this repository (see [Releases](https://github.com/arydenbck/ffxi-helpers/releases)).

| Addon | Description | Download |
|---|---|---|
| [SkillUp](SkillUp/) | Automates magic skill-up rotations with an in-game settings UI | [SkillUp.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/skillup-latest/SkillUp.zip) |
| [Trusts](Trusts/) | Trust sets and trust management | [Trusts.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/trusts-latest/Trusts.zip) |
| [QuickTrade](QuickTrade/) | Quickly trade items to NPCs, with loop support | [QuickTrade.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/quicktrade-latest/QuickTrade.zip) |
| [Tidy](Tidy/) | Consolidate split stacks and find duplicate items and gear across all your characters | [Tidy.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/tidy-latest/Tidy.zip) |
| [BuffList](BuffList/) | On-screen list of your current status effects by name, including buffs and debuffs from other players | [BuffList.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/bufflist-latest/BuffList.zip) |
| [Tally](Tally/) | Live combat parser for you, your party and alliance: damage, damage taken, healing, accuracy, multi-attack and weapon skills on a compact bar panel with hover details and column help, group by party, and reports to chat or file | [Tally.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/tally-latest/Tally.zip) |
| [Craft](Craft/) | Crafting queue with a synth list and a remaining-synths countdown | [Craft.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/craft-latest/Craft.zip) |
| [GearInfo (fixed)](GearInfo/) | Fixes and performance work for Sebyg666's GearInfo: trust values from the game, no UI redraw, no `background` nil error, calculation fixes (overlay for the original addon) | [GearInfo.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/gearinfo-latest/GearInfo.zip) |
| [GearswapRevised (patched)](GearswapRevised-patched/) | Rahvin's faster GearSwap fork with six bug/performance fixes applied (replaces GearSwap; do not run both) | [GearswapRevised-patched.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/gearswaprevised-latest/GearswapRevised-patched.zip) |
| [Pathos](Pathos/) | On-screen list of the Salvage / Salvage II pathos you still have, with optional auto-drop of cells you no longer need | [Pathos.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/pathos-latest/Pathos.zip) |
| [ToDo](ToDo/) | To-do list window with tabs: tick off, delete, nest sub-items and reorder; add from the console or a text box; per character or shared list | [ToDo.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/todo-latest/ToDo.zip) |
| [BattleMod (patched)](BattleMod-patched/) | Bug fixes and performance work for the stock BattleMod 3.34 (overlay for the original addon, plus upgraded job filter examples) | [BattleMod-patched.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/battlemod-latest/BattleMod-patched.zip) |
| [Itemizer (patched)](Itemizer-patched/) | Ihina's Itemizer with a fix for ninjutsu: uses the specific tool already in your inventory instead of falling through to the universal tool (overlay for the original addon) | [Itemizer-patched.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/itemizer-latest/Itemizer-patched.zip) |
| [Treasury](Treasury/) | Ihina's Treasury with lot/pass/drop profiles (`//tr load dynamis`), a window to browse and edit profiles and add items from your inventory, and drop safeguards (two-click drop, protected items, Linkpearls and Pearlsacks never dropped) | [Treasury.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/treasury-latest/Treasury.zip) |
| [GeasFete](GeasFete/) | Geas Fete NM tracker: tick off NMs per character, see the pop items still needed (Rollup and Shop tabs), and count items on your other characters through findall | [GeasFete.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/geasfete-latest/GeasFete.zip) |

## Installing

1. Download the addon's zip from the table above.
2. Extract it so the addon folder sits inside Windower's `addons/` directory (for example `addons/SkillUp/skillup.lua`).
3. In game, run `//lua load skillup` (or `trusts` / `quicktrade` / `tidy` / `craft` / `pathos` / `tally` / `geasfete`; GearswapRevised loads as `GearswapRevised` after you unload GearSwap).

**GearInfo (fixed)**, **BattleMod (patched)** and **Itemizer (patched)** are different: they only contain the changed files, so keep the original addon installed and extract the zip over it (see their READMEs).

## GearSwap notes and patches

[GearSwap-Notes](GearSwap-Notes/) holds a performance and bug audit of GearSwap's non-job code, a review of the GearswapRevised fork, and small patch files (diffs only, no re-hosted code) with the test scripts used to check them.
