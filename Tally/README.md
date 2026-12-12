# Tally (version 0.6.10)

Live combat parser for Windower 4 (FFXI). It tracks you, your party and alliance (pets and trusts included) automatically from load: damage dealt, damage taken, healing, accuracy, multi-attack rates, weapon skills, magic bursts and skillchains, shown on a compact bar panel with a hover tooltip, a settings window, and reports you can post to chat or save to a file.

Install: copy the `Tally` folder into `Windower4/addons/`, then `//lua l tally`. Commands are `//tally` or `//tt`. Tally 0.6.0 replaces the older 0.5.0 layout; remove the old Tally folder first, or keep its `data` folder. Settings are kept in `data/settings.xml`. Do not run another parser's panel on top of it unless you want both.

Status: the parser maths and every screen are checked against a stub test harness; the display, chat posting and job detection have not yet been verified in game. Send `data/tally_debug.log` (`//tt debug on`) if anything looks wrong.

## The panel
- **Header line:** gear, title, fight clock, and party DPS (right-aligned, yellow).
- **One line per player:** rank, name, DPS and % of the total. Behind each line is a translucent bar. Its width is that player's share of the top player's damage, and its colour is the player's job colour, or a name-based colour when the job is not known (trusts; pets are green-grey). Your own name is yellow (`//tt mark none` turns that off).
- Nothing else is on the row until you ask for it (see Settings).

## Group by party
Off by default: one list ranked by damage. Turn it on with the **Group by party** block in the settings window or `//tt group` (`on`/`off` or no argument to toggle). Players are then listed under **Party 1** (your party), **Party 2** and **Party 3** (the other alliance parties), and **Other** for anyone not in the current roster (for example rows imported from a file). Each party line shows the party's DPS and its share of everyone's damage, with its player count; its bar is that party's total against the biggest party. Rank restarts at 1 inside each party, bars still compare players against the top player overall, and `//tt top` limits the rows shown per party. Pets and trusts are listed with their owner's (or their own) party. Hovering a player still gives the full tooltip; party lines have none.

## Reports (post to chat, save to a file)
A report is a ranked list. You choose **where** it goes, **how many** players, and **which values**; the first value is the one players are ranked by (players with nothing in that value are left out).

- **Where:** Party, LS 1, LS 2, Say, Alliance, a tell to a named character, or **Me only** (your own chat log; the default, so nothing is posted by accident).
- **Values:** Total, DPS, %, and every column (WSMax, MBmax, SCmax, Healed, Taken, Hit%, Rngd%, TTWS, and so on). `//tt report values` lists the names.
- **Chat format:** a heading (`Tally Damage 12:11 - top 5 by DPS (DPS, %)`) and then players packed into lines of at most 100 characters, like `1.Aryden 5,425 38.1% | 2.Bolvanger 3,921 27.5%`. Lines go out one at a time, 1.4 seconds apart, so the game does not drop them; `//tt report cancel` empties the queue.
- **Files:** `//tt report file [name] [csv]` writes EVERY player (not just the top N) to `data/reports/<name>.txt` (or `.csv`) with the same values; if Group by party is on, a Party column is added. The default name is a timestamp.

**Settings window, Report tab:** click the **Report** block next to Columns. Pick the channel (one at a time), set Rows with `[-]` `[+]` (1 to 24), switch value blocks on and off (they are ranked in the order you switched them on; the "Ranked by" line shows the first), then press **[Send]** (green) or **[Save file]** (blue). The line under the buttons says what happened. The channel, rows and values are saved with your settings.

**Templates:** set the panel up the way you want it (the columns switched on), then `//tt report save <name> [limit]`. That stores the columns the panel shows now (DPS, %, then the extra columns in panel order) and a row limit from 1 to 18 (default 6). Run it any time with `//tt report <name>`, which shows the report in your own chat log; add a destination to send it somewhere: `//tt report Top5DD party`, `//tt report Top5DD ls2`, `//tt report Top5DD tell Bob`, `//tt report Top5DD file` or `csv`. A number after the destination overrides the limit once (`//tt report Top5DD party 3`). Templates rank by the first column, which is DPS. They list the top players by that column; they do not filter by job.
- Names: letters, numbers and `_`, starting with a letter, up to 16, not a channel or command word (so not `party`, `file`, `me`, and so on). Saving an existing name updates it.
- `//tt report templates` lists them, `//tt report delete <name>` removes one.
- **In the Report tab**, the Templates section lists each one with its limit, **[Run]** (sends it to the channel selected above) and **[Del]**. [Del] asks first: it turns into **[Sure?]**, and a second click deletes; clicking anything else cancels. Clicking a template's name loads its values and limit into the report settings above. The list shows six; the rest are counted (`//tt report templates` has them all).

**Commands:**
- `//tt report` posts using the saved channel, rows and values.
- `//tt report [channel] [n] [values...]` for one send, for example `//tt report party 5 dps wsmax` or `//tt report ls 3 heal`. Channel names: party (p), ls (l), ls2 (l2), say (s), alliance (a), me. `//tt report tell <name> [n] [values]` sends a tell.
- `//tt report save <name> [limit]`, `//tt report <name> [where] [n]`, `//tt report templates`, `//tt report delete <name>` (templates, above).
- `//tt report set channel <name>` / `set top <n>` / `set values <names>` change the saved choices.
- `//tt report file [name] [csv]` writes the file of everyone (this was `save` before; `save` now makes a template). Also `//tt report values`, `//tt report cancel`, `//tt report help`.

## Column help
Hover a column title on the panel (the grey label line that appears when an extra column is on, including DPS and %) and a box under the panel explains it. In the settings window, hover any line of the column list and a box appears beside the window, level with that line. Each explanation gives the full name and what is counted, for example `Hit%  Hit rate` / `Swings that hit (crits included), melee and ranged together, out of all swings.` The text lives in `help.lua`, one entry per column.

## Hover tooltip
Move the mouse over a row and a small box appears under the panel (above it when there is no room) with the player's name and job (for example `Aryden  DRK/NIN`) and every number we have for them: Total, DPS, %, then every column that has data (WSMax, WSavg, MBmax, SCmax, Hit%, Crit%, TTWS, Mel/WSk/Mag shares, Taken, Healed, and so on). It refreshes with the panel while you hover and disappears when the mouse leaves the row or you drag the panel. Nothing needs to be switched on for the tooltip.

## Settings (click the gear)
- The window is its own box. Drag it by any part that is not a button; it remembers where you left it. First time it opens to the left of the panel.
- **Column groups:** coloured blocks, two per line: Accuracy, Multi, Taken, Healing, MB/SC, Share, TTWS, Sources. Green = the whole group is on the row, grey = off. Click a block to switch the group.
- **Columns:** 10 per page (`[<]` `[>]` beside the heading). Each line has `[^]` `[v]` to reorder and a `[x]`/`[ ]` box on the right; click the name or the box to toggle. Lines for columns that are off are dimmed, and every other line has a faint stripe.
- **`[Save]`** (green) writes the settings now; **`[Reset]`** (red) takes every extra column off the row and restores the default order. `[X]` (red) closes.
- When any extra column is on, a grey label line appears under the header naming DPS, % and the extras.
- Columns are all OFF by default. (Tally 0.5.0 had some on by default.)

## Commands
`//tt accuracy|multi|taken|healing|mbsc|share|ttws [on|off]` | `//tt cols on|off <names|groups|all>` | `//tt cols default` | `//tt mark color|none` | `//tt config` (open/close settings) | `//tt icon image|text` | `//tt report ...` | `//tt group [on|off]` | `//tt size <6-32> [all]` (text size, default 12, was 10 in 0.5.0; `all` also rewrites the global default in settings.xml, clearing per-character differences) | `//tt alpha <0-255>` (background opacity, default 225; the tooltip is always at least 235) | `//tt top <n>` | `//tt gap <s>` | `//tt merge pets on|off` | `//tt pos <x> <y>` | `//tt show` | `//tt hide` | `//tt export [name] csv` | `//tt import <name>` | `//tt reset` | `//tt pause` | `//tt dump` (writes everything known about the party and alliance to `data/tally_party_dump.log`, for testing) | `//tt job <name> <MAIN>[/<SUB>]` | `//tt colors` (lists each row's name, job and bar colour in chat and in `data/tally_colors.log`) | `//tt debug on|off` | `//tt help`

## Jobs
Jobs are remembered by player name in the settings, so colours and the tooltip are right again after a reload without waiting for the game to resend them. If a player's job is still unknown, set it by hand: `//tt job <name> <MAIN>[/<SUB>]` (for example `//tt job Bolvanger WHM/SCH`), `//tt job <name> clear`, `//tt job list`. A job the game sends later replaces the hand-set one.

Your own job is read from the game. Other players' jobs come from the party-member update packet (0x0DD) and the character update packet (0x0DF), which the game sends when someone joins, zones or changes job, and the second also when their HP or MP changes (so a member whose job is unknown usually shows up quickly in combat). A party that was already formed before you loaded the addon may show no job (and a name-based bar colour) until its members next zone or change job. Every player on the list gets a bar colour of their own, whatever their job, so the rows are easy to tell apart. A known job asks for its job colour, anyone else for a colour taken from the name; if that colour is already worn by someone on the list, the free colour farthest from all the colours in use is taken instead (two players on the same job always differ). A player keeps their colour while they stay on the list. Pets are green-grey. There are 34 colours, picked to be as different from each other as possible, which covers a full 18-player alliance.

## Not done yet
- Drag-to-reorder in the settings window: this build uses the `[^]` `[v]` arrows.

- Weapon skill accuracy (hits landed vs tried, per player and per skill).
- Job or role filtering for report templates.
- Party totals in posted reports, a party-chat trigger phrase, an automatic report when the clock pauses.

## Tests
`texlua t/compact.lua` (panel, bars, tooltip, chips, Report tab), `t/report.lua` (ranking, chat lines, queue pacing, files), `t/smoke.lua` (whole addon on stubs, including mouse input), `t/t.lua`, `t/phase4.lua`, `t/roundtrip.lua`. They use stand-ins for Windower's text and image objects, so they show the logic is sound, not how it looks in game.
