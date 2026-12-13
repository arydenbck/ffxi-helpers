# Itemizer (patched)

One-file fix for **Itemizer 3.3.2.1** by Ihina (original plugin by Aureus). Credit for the addon belongs to them; the original BSD licence header is kept at the bottom of `itemizer.lua`. This folder only holds the changed file, so it overlays the stock addon.

## Install
1. Back up `Windower/addons/itemizer/itemizer.lua`.
2. Download [Itemizer-patched.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/itemizer-latest/Itemizer-patched.zip) and extract it into `addons/` (it contains `itemizer/itemizer.lua`), replacing the stock file.
3. In game: `//lua r itemizer`.
4. For ninjutsu, make sure `AutoNinjaTools` is on (`//itemizer ant`). Your `settings.xml` is not touched.

To revert, restore your backup.

## What it fixes
When casting ninjutsu as NIN, Itemizer tries the specific tool first (e.g. Shihei for Utsusemi), then the universal tool (e.g. Shikanofuda). If the specific tool was **already in your inventory**, the old code treated that as "nothing to fetch" and fell through to the universal tool, which either pulled the universal tool you did not want or raised `Item "Shikanofuda" not found in any accessible bags`, even though you had the specific tool on you.

Now `collect_item` returns `'have'` in that case and `reschedule` sends the original command straight away. Two small edits, both marked `-- PATCH` in the file.

## Tested how
Only with a standalone logic simulation (original vs patched behaviour for specific tool in inventory, in a bag, or missing). It has not been played in game yet, so keep your backup.
