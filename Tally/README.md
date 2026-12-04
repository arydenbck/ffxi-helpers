# Tally 0.1.0 (phase 1)

Combat parser for you, your party, alliance, pets and trusts. Parsing starts when the addon loads.
**Untested in game.** Only stub tests have been run.

Install: copy the `Tally` folder to `Windower4/addons/`, then `//lua load tally`.

## What phase 1 does
- Damage view: total, share and DPS per player, sorted by total.
- Clock starts on the first action by our side against an enemy and pauses after 5 s idle (`//tally gap <s>`). Idle time is not counted.
- Counts melee (each hand), ranged, weapon skills, job abilities, spells, magic bursts, skillchains, additional effects, spikes, counters and damage-over-time ticks.
- DoT ticks are credited to the one player who has a live DoT on that enemy. If two or more players do, the tick goes to an "Unattributed DoT" row.
- Pets and trusts have their own rows. `//tally merge pets on` adds them to their owner. A trust counts under the first player in its party.
- Swing, round and weapon skill hit data are already recorded for the Accuracy and Multi-attack views (phase 2).

## Commands
`//tally view damage` | `merge pets on|off` | `gap <s>` | `top <n>` | `pos <x> <y>` | `show` | `hide` | `reset` | `pause` | `debug on|off`

Not built yet: Taken, Healing, Accuracy and Multi views, and export.

## Please test with the debug log
1. `//tally debug on`
2. Fight a few mobs. Use melee, a weapon skill, a Dia or Bio, a pet if you have one, and have a trust or party member fight too.
3. `//tally debug off`, then send me `addons/Tally/data/tally_debug.log`.

The log lists message ids the parser did not recognise (3 samples each), the damage action messages from enemies (to confirm the DoT tick id), and the spawn types of targets.

## Known assumptions to check in the log
- DoT tick message id is assumed to be 264.
- Enemy = a non-ally NPC with spawn type 16.
- Melee hand is read from the action's `animation` field (0 main, 1 off). Kicks are counted as damage only.
- The window position is saved when the addon unloads.
