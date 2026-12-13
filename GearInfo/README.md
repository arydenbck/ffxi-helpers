# GearInfo (fixed)

> ## ⬇️ Download
> **[Download GearInfo.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/gearinfo-latest/GearInfo.zip)**, then extract it **over** your existing `addons/gearinfo/` folder (overwrite when asked) and run `//lua r gearinfo`.

This is a set of fixes on top of **GearInfo by Sebyg666** (version 1.7.2.9), the stock Windower addon. All credit for the addon goes to its author; the original lives at <https://github.com/sebyg666/GearInfo>. This is **not a standalone copy**: it contains only the files that were changed, so you need the original addon installed first (the `res/` data files that are not listed here come from it).

## What changed

**Trusts (Indi spells)**
- No trust values are hard-coded any more. Fallback values live in `res/Trust_Indi.lua` and are used only when nothing better is known.
- Priority per effect: your `//gi trust` override, then a value measured from the game, then the fallback table.
- Measured values: when a trust's Indi buff appears and exactly one stat (STR..CHR) rises at that moment, that rise is stored. Effects the game does not report (haste, accuracy, regen...) cannot be measured, so upgraded trusts need an override for those.
- `//gi trust` lists every value and where it came from (yours / game / default). `//gi trust <name> <effect> <number|default>` sets or clears a value; `//gi trust <name> reset` removes your overrides and learned values.

**UI**
- The optional boxes (r.acc, r.att, r.tp/h, r.to ws) are no longer deleted and re-created when you swap between ranged and non-ranged weapons, so the UI stops redrawing.
- Fixed `image_processing.lua: attempt to index field 'background' (a nil value)`. Element names came from `math.random()`, which only has 32,768 values on Windows, so two elements could share a name and deleting one removed the background. Names are now unique and deletes are exact.
- Text is re-centred whenever it changes (not on every frame).

**Calculations and performance**
- Calculation fixes: H2H skill double count, SAM store TP tiers, sub-job DW level, gear haste cap, Indi-Fury name, skill subtraction for all equipped items, PUP evasion check.
- Less per-frame work: equipped-item lookup cache, early exit for irrelevant actions, throttled GearSwap messages and text centering.

Not tested against every job and trust combination; please open an issue if something looks off.
