# BattleMod (patched)

Bug-fix and performance patches for **BattleMod 3.34** by Byrthnoth, SnickySnacks and Kenshi (the chat-log customisation addon that ships with Windower 4). Credit for the addon belongs to them; the original BSD licence headers are kept in the source files. This folder only holds the changed files plus upgraded job filter examples, so it overlays the stock addon.

## Install
1. Back up your `Windower/addons/battlemod` folder.
2. Download [BattleMod-patched.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/battlemod-latest/BattleMod-patched.zip) and extract it over `addons/battlemod` (it contains `battlemod/...`, so extract into `addons/`).
3. Your own `settings.xml` and `colors.xml` are not touched. The zip includes example `filters-DNC/WAR/WHM.xml` in the current schema; they replace same-named files in `data/filters/`, so skip them if you use your own.
4. `//lua r battlemod`.

To revert, restore your backup.

## What it fixes
See [CHANGES.md](CHANGES.md): crashes on unknown buff/item/message ids, a crash when condensed targets carry an add-effect, stale Domain/Reive detection, a dropped `message_map` entry, the dead ranged branch, spike condensing and filter typos, resource-table pollution, `colortest` range, and a set of performance fixes (one party snapshot per packet, no per-line table construction, O(1) lookups).

## Tested how
Only on a stub Windower environment (synthetic resources, random parties). See [tests/](tests/) and `tests/results.txt`. It has not been played in game yet, so treat it as a release candidate and keep your backup.

[BattleMod-AB.diff](BattleMod-AB.diff) is the full diff against stock 3.34.
