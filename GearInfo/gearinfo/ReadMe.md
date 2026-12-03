![Gi logo](https://i.imgur.com/g0iJMJk.jpg# )

This is a multi-purpose addon that tracks your currently equipped gear and buffs to display valuable information.

![Imgur](https://i.imgur.com/L27g5JD.png)  
The addon can be used in conjunction with Gearswap to facilitate gear swapping.

Please check out the [the wiki](https://github.com/sebyg666/GearInfo/wiki) for all the information you'll need to get you started. 
## Changes in this version

**Trusts (Indi spells)**
- No trust values are hard-coded in the code any more. Fallback values live in `res/Trust_Indi.lua` and are only used when nothing better is known.
- Priority per effect: your `//gi trust` override, then a value measured from the game, then the fallback table.
- Measured values: when a trust's Indi buff appears and exactly one stat (STR..CHR) rises at that moment, that rise is stored. Effects the game does not report (haste, accuracy, regen...) cannot be measured, so upgraded trusts need an override for those.
- `//gi trust` lists every value and its source (yours / game / default).
- `//gi trust <name> <effect> <number|default>` sets or clears a value, e.g. `//gi trust cornelia haste 230`.
- `//gi trust <name> reset` removes your overrides and learned values for that trust.

**UI**
- Optional boxes (r.acc, r.att, r.tp/h, r.to ws) are no longer removed and re-created when you swap between ranged and non-ranged weapons; they are kept for a short grace period, so the UI no longer redraws.
- Fixed `image_processing.lua: attempt to index field 'background' (a nil value)`. Element names came from math.random(), which only has 32768 values on Windows, so two elements could get the same name and deleting one removed the background. Names are now unique and deletes are exact.

**Calculations and performance**
- Many calculation fixes (H2H skill double count, SAM store TP tiers, sub-job DW level, gear haste cap, Indi-Fury name, skill subtraction for all equipped items, PUP evasion check) and a lot of per-frame work removed (equipped-item lookup cache, early exit for irrelevant actions, throttled GearSwap messages and text centering).
