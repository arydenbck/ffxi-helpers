# GearSwap notes, patches and tests

A performance and bug audit of the non-job parts of Windower's **GearSwap** (core, Mote libraries, Mirdain-Include, organizer-lib, closetCleaner), a review of the **GearswapRevised** fork, and small patches that came out of it.

> The code being patched belongs to its authors (GearSwap: Byrthnoth, BSD; GearswapRevised: Rahvin; Mote libraries: Motenten). The patches are plain `diff -u` files you can apply to your own copy. The fully patched GearswapRevised is also hosted in [GearswapRevised-patched](../GearswapRevised-patched/), with credit and a licence note.

| File | What it is |
|---|---|
| [Audit-Findings.md](Audit-Findings.md) | 12 performance costs and 10 bugs found in stock GearSwap 0.940 and its libraries, with line references and fixes |
| [GearswapRevised-Review.md](GearswapRevised-Review.md) | Security review and synthetic benchmark of the GearswapRevised fork, install notes, and the patch table |
| [patches/GearswapRevised-AB-patches.diff](patches/GearswapRevised-AB-patches.diff) | Fixes for B2, B3, B7, B8, P5, P7 on top of GearswapRevised 0.960 |
| [patches/GearswapRevised-AB-PATCHES.txt](patches/GearswapRevised-AB-PATCHES.txt) | Plain-language list of those patches |
| [patches/Mote-Utility-cancel-fix.diff](patches/Mote-Utility-cancel-fix.diff) | Fix for `cancel_conflicting_buffs` cancelling a buff you just gained (see below) |
| [tests/](tests/) | The stub-data test and benchmark scripts used to check the patches |

## Applying the patches

GearswapRevised (from the zip with SHA-256 `b3bc0c95d3bd0d87ecdc4614bb3ecae29c08b95cdb9dec3f306505b4fdf45846`), run inside the `GearswapRevised` folder:

    patch -p1 < GearswapRevised-AB-patches.diff

Mote-Utility, run in the folder that contains `libs/`:

    patch -p1 < Mote-Utility-cancel-fix.diff

Both diffs were checked to apply cleanly to unmodified copies. Windower updates can overwrite edits to core addon files, so re-check after an update.

## Mote-Utility: Monomi / Stoneskin / Utsusemi cancelled right after casting

`cancel_conflicting_buffs` ran `@wait 1.7;cancel sneak` (and similar for Stoneskin and Utsusemi: Ichi) on **every** cast, whether or not the buff was already up. The wait was meant to land mid-cast on a slow spell. With Fast Cast the spell completes first, so the cancel removes the buff you just gained (for example `Monomi: Ichi -> Sneak`, then "sneak wears off" a second later). The patch cancels only a buff that is actually active, and does it before the cast with `cast_delay(0.2)`, the same way the file's Spectral Jig branch already does.

## Status

Everything here was tested on stub data in plain Lua 5.3, **not** in the game (Windower uses Lua 5.1). The benchmark numbers are synthetic. Treat the patches as a starting point and test on a character you can afford to mess up.
