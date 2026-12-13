# GearswapRevised (patched)

> ## ⬇️ Download
> **[Download GearswapRevised-patched.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/gearswaprevised-latest/GearswapRevised-patched.zip)**. Extract it so you get `addons/GearswapRevised/`, unload GearSwap, then `//lua load GearswapRevised`. **Never run it together with GearSwap.**

This is **GearswapRevised 0.960 by Rahvin** ([RahvinCode/Gearswap](https://github.com/RahvinCode/Gearswap), build comparison at <https://rahvincode.github.io/GearswapRevised/>), itself a fork of **GearSwap 0.940 by Byrthnoth**, with six small fixes applied on top. All credit for the fork goes to its author and for GearSwap to Byrthnoth; the original README is kept as [README_original.md](README_original.md) and the source files keep their original copyright headers.

> **Licence note:** the fork's author has not published a licence file. GearSwap itself is BSD-licensed and its headers are retained in the source. If the author or Windower would rather this copy not be hosted here, it will be removed on request.

## What the patches change

| ID | File | Change |
|---|---|---|
| B2 | flow.lua | `send_action` / `pretarget_delayed_cast` no longer raise an error when the command registry entry expired during a `cast_delay` wait; they print "Action expired before it could be sent" and return |
| B3 | helper_functions.lua | registry entries are aged from a sub-second clock instead of whole-second keys (stock expired some entries up to a second early or late) |
| B7 | triggers.lua | a despawned pet no longer raises an error in the 0x029 handler |
| B8 | packet_parsing.lua | a buff id missing from the resources is skipped instead of raising an error |
| P5 | triggers.lua | the 0x029 handler returns before `get_player()` for messages it does not act on |
| P7 | targets.lua | party membership is cached for 0.5 s and the name lookup tests cheap fields first |

Every change is marked `AB patch` in the source. The same changes as a plain diff against the original 0.960 zip (SHA-256 `b3bc0c95d3bd0d87ecdc4614bb3ecae29c08b95cdb9dec3f306505b4fdf45846`) are in [GearSwap-Notes/patches](../GearSwap-Notes/patches/GearswapRevised-AB-patches.diff). Background, the security review of the fork and the test results are in [GearSwap-Notes](../GearSwap-Notes/).

## Installing

- It is its own addon, not a drop-in for the `GearSwap` folder: extract to `addons/GearswapRevised/`.
- Unload GearSwap, turn off its autoload, and add `lua load GearswapRevised` to `init.txt`.
- Copy your job files and includes (for example Mirdain-Include) into `addons/GearswapRevised/data`, or leave them in `%APPDATA%/Windower/GearSwap`.
- Anything that calls `lua i gearswap` will not work, because the addon name differs.

Tested on stub data only, not in game.
