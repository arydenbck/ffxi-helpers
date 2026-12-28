# Tally (version 0.9.6)

> ## ⬇️ Download
> **[Download Tally.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/tally-latest/Tally.zip)**. Extract it into your Windower `addons/` folder, then load it in game with `//lua load tally`.

> **BETA:** Tally is in beta and testing is ongoing. Values (especially Rewards: XP, CP, JP, MP, EP, Gil and currencies) may not be 100% accurate yet. Please report anything that looks wrong.

Live combat parser for Windower 4 (FFXI). It tracks you, your party and alliance (pets and trusts included) automatically from load: damage dealt, damage taken, healing, accuracy, multi-attack rates, weapon skills, magic bursts and skillchains, shown on a compact bar panel with a hover tooltip, a settings window, and reports you can post to chat or save to a file.

Install: copy the `Tally` folder into `Windower4/addons/`, then `//lua l tally`. Commands are `//tally` or `//tt`. Tally 0.6.0 replaces the older 0.5.0 layout; remove the old Tally folder first, or keep its `data` folder. Settings are kept in `data/settings.xml`. Do not run another parser's panel on top of it unless you want both.

Status: the parser maths and every screen are checked against a stub test harness; the display, chat posting and job detection have not yet been verified in game. Send `data/tally_debug.log` (`//tt debug on`) if anything looks wrong.

## Screenshots

**Panel with extra columns** (MB/SC, Share and TTWS groups on):

![Panel](screenshots/UI_Data_Display.png)

**Report posted to chat** (Party report, ranked by DPS):

![Report](screenshots/Report_Party.png)

**Rewards window** (pinned items with Gained, Spent and per hour):

![Rewards window](screenshots/Rewards_Display.png)

**Settings window**: Columns, Report and Rewards tabs:

| Columns | Report | Rewards |
|---|---|---|
| ![Columns](screenshots/Settings_Data.png) | ![Report](screenshots/Settings_Reports.png) | ![Rewards](screenshots/Settings_Rewards.png) |

## The panel
- **Header line:** gear, the title `Tally`, fight clock, party DPS (right-aligned, yellow) and a red **[X]** at the far right that hides the panel (`//tt show`, or the **Panel** block on the settings Columns tab, brings it back). The settings and rewards windows have the same gear and are titled `Tally - Settings` and `Tally - Rewards`.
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
- The window (`Tally - Settings`) is its own box. Drag it by any part that is not a button; it remembers where you left it. First time it opens to the left of the panel.
- **Column groups:** coloured blocks, two per line: Accuracy, Multi, Taken, Healing, MB/SC, Share, TTWS, Sources. Green = the whole group is on the row, grey = off. Click a block to switch the group.
- **Panel rows:** `[-] n [+]` on the Columns tab (same as `//tt top <n>`, 1 to 24, default 8) is how many players the panel lists. Ungrouped it limits the whole list; with **Group by party** it limits each party. The Report tab's **Report rows** is separate: it only sets how many players a chat report or saved report lists.
- **AE and AE%:** `AE` (Sources group) is a player's additional-effect damage (enspells, weapon procs); `AE%` (Share group) is that damage as a percentage of their own total damage, which includes it. `//tt cols on ae` turns on AE and `//tt cols on ae%` turns on AE%.
- **Reset parse data:** the block under Timers on the Columns tab clears the combat data only (rewards stay). It asks you to click again before it wipes anything; any other click cancels. The Rewards window's own [Reset] clears only the rewards.
- **Columns:** 10 per page (`[<]` `[>]` beside the heading). Each line has `[^]` `[v]` to reorder and a `[x]`/`[ ]` box on the right; click the name or the box to toggle. Lines for columns that are off are dimmed, and every other line has a faint stripe.
- **`[Save]`** (green) writes the settings now; **`[Reset]`** (red) takes every extra column off the row and restores the default order. `[X]` (red) closes.
- When any extra column is on, a grey label line appears under the header naming DPS, % and the extras.
- Columns are all OFF by default. (Tally 0.5.0 had some on by default.)

## Commands
`//tt accuracy|multi|taken|healing|mbsc|share|ttws [on|off]` | `//tt cols on|off <names|groups|all>` | `//tt cols default` | `//tt mark color|none` | `//tt config` (open/close settings) | `//tt icon image|text` | `//tt report ...` | `//tt group [on|off]` | `//tt size <6-32> [all]` (text size, default 12, was 10 in 0.5.0; `all` also rewrites the global default in settings.xml, clearing per-character differences) | `//tt alpha <0-255>` (background opacity, default 225; the tooltip is always at least 235) | `//tt top <n>` | `//tt gap <s>` | `//tt merge pets on|off` | `//tt pos <x> <y>` | `//tt show` | `//tt hide` | `//tt export [name] csv` | `//tt import <name>` | `//tt reset [parse|rewards|all]` (combat data only, rewards only, or both; plain `//tt reset` is both) | `//tt pause` | `//tt dump` (writes everything known about the party and alliance to `data/tally_party_dump.log`, for testing) | `//tt job <name> <MAIN>[/<SUB>]` | `//tt colors` (lists each row's name, job and bar colour in chat and in `data/tally_colors.log`) | `//tt debug on|off` | `//tt help`

## Jobs
Jobs are remembered by player name in the settings, so colours and the tooltip are right again after a reload without waiting for the game to resend them. If a player's job is still unknown, set it by hand: `//tt job <name> <MAIN>[/<SUB>]` (for example `//tt job Bolvanger WHM/SCH`), `//tt job <name> clear`, `//tt job list`. A job the game sends later replaces the hand-set one.

Your own job is read from the game. Other players' jobs come from the party-member update packet (0x0DD) and the character update packet (0x0DF), which the game sends when someone joins, zones or changes job, and the second also when their HP or MP changes (so a member whose job is unknown usually shows up quickly in combat). A party that was already formed before you loaded the addon may show no job (and a name-based bar colour) until its members next zone or change job. Every player on the list gets a bar colour of their own, whatever their job, so the rows are easy to tell apart. A known job asks for its job colour, anyone else for a colour taken from the name; if that colour is already worn by someone on the list, the free colour farthest from all the colours in use is taken instead (two players on the same job always differ). A player keeps their colour while they stay on the list. Pets are green-grey. There are 34 colours, picked to be as different from each other as possible, which covers a full 18-player alliance.

## Rewards (`//tt rewards`)

What your character gained since Tally loaded: **XP**, **LP** (limit points), **MP** (merit points), **CP** (capacity points), **JP** (job points) and **EP** (exemplar points), plus **Gil** and the game's currencies (Domain Points, Moogle Segments, Conquest Points for each nation, Valor, Assault Points (each area on its own, or "All assault areas"), Chocobucks (each nation on its own, or "All chocobucks"), Legion Points, Nyzul Tokens, Op Credits, Zeni, Scyld, Ballista, Sparks of Eminence, Imperial Standing and its accolades, Therion Ichor, Allied Notes, Cruor, Unity Accolades, Bayld, Obsidian Fragments, Mweya Plasm Corpuscles, Escha Silt and Beads, Potpourri, Gallimaufry, Hallmarks, Badges of Gallantry, Temenos and Apollyon Units). A separate window shows the **pinned** items (default XP, LP, MP, CP, JP, EP) with **Gained**, **Spent**, **Rolling** and **/hour**; pin or unpin items in the settings window, Rewards tab, or with `//tt rewards pin <item>`.

- **On load:** the Rewards window opens by itself whenever Tally is loaded or reloaded (switch it off with **Open window on load** on the settings Rewards tab; `//tt rewards close` closes it for now).
- **Window header:** gear icon, then `Tally - Rewards`. Click the gear to open the settings window on its Rewards tab. The panel header reads `Tally` and the settings window `Tally - Settings`, each with the gear on the left (`//tt icon text` swaps the picture for a `*`).
- **Rolling:** the rate over your last 10 minutes of gains, worked out the way PointWatch does it: the gains of the last 10 minutes added up, divided by the age of the oldest of them (never less than 29 seconds; it reads 0 while the oldest gain is under 29 seconds old), times 3600, rounded down. It follows your current pace, so time spent idle drops out after 10 minutes. **/hour** is the whole-session average (total gained over the active time), so the two differ. Merit and job points use the limit and capacity point rates, divided by 10,000 and 30,000.
- **Stop / start:** `//tt stop` and `//tt start` (`//tt pause` toggles), the **[Stop]**/**[Start]** button in the Rewards window title bar (between the title and the X), or the **Timers** block on the settings Columns tab. While stopped, both timers (the fight clock and the rewards clock) stand still and nothing is recorded or counted, for combat or rewards; nothing is cleared, and what happened while stopped never shows up as a gain later. **Changing zone stops them automatically**, and they start again by themselves at the first sign of combat (you act against an enemy, or an enemy acts on you). A stop you made yourself with `//tt stop` or the button stays until you start it. Nothing is ever cleared by zoning, stopping or starting: the data goes only when you reload the addon or reset it (`//tt reset`, `//tt rewards reset`). The panel header shows `(stopped)` and the Rewards window shows `STOPPED`. A reset leaves them stopped.
- **Session:** starts when Tally loads. `//tt rewards reset` (or `//tt reset rewards`) clears only the rewards; `//tt reset parse` clears only the combat data; `//tt reset` clears both.
- **Gained and spent are kept apart.** Every time a currency (or Gil) is read, a rise counts as gained and a fall as spent, so buying something with silt does not hide what you earned. The window, the report and the csv show gained, spent and net. If you gain and spend between two reads, only the difference is seen.
- **XP, LP, CP, EP** are counted from the game's own action messages (packets 0x029 and 0x02D, the way the PointWatch addon reads them), for your character only.
- **MP and JP are whole numbers.** 10,000 limit points make one merit point and 30,000 capacity points make one job point, so MP and JP count only completed points (rounded down). Tally uses the larger of the real increase in the game's merit and job point numbers (packet 0x063) and the points implied by the LP and CP gained, counting from where you started when that is known.
- **At the caps** (75 merit points, 500 job points per job) the limit and capacity points still roll over but no point is gained, so MP and JP stay at what the game really gave you.
- **Conquest points** show only your own nation (you can only earn them for that one).
- **Currency chat lines** that carry the new balance ("gains potpourri for a total of 93,839!", "you receive 100 sparks of eminence, and now possess a total of ...") are used as an exact read, so those currencies update without asking the game.
- **Rates:** per hour for everything, EP included, from the time Tally has been loaded (use `//tt rewards reset` to start the clock again).
- **Gil** is read from your inventory every couple of seconds. **Sparks** (0x110) and **Unity accolades** (0x061) arrive on their own.
- **Other currencies** come from the game's two currency lists, the same ones the Currencies menus use. Tally asks the game for them with the **[Refresh]** button or `//tt rewards refresh`; the first read sets the starting point, so press it once before you start. `//tt rewards auto on` also asks after reward lines and when you zone (at most once every 10 seconds, however many lines arrive). It is **off** by default while this is tested.
- **Report / export:** `//tt rewards report [party|ls|ls2|say|alliance|me]` posts the pinned items to chat; `//tt rewards save [name]` writes every tracked item to `data/export/rewards_<name>.csv`. The window has [Report] and [Save file] buttons too (the report goes to the channel chosen on the Report tab).
- **Panel columns:** XP, LP, MP, CP, JP and EP can also be switched on as columns (`//tt cols on rewards`, or the Rewards chip); only your own row has numbers.
- **Probe log:** `//tt rewards probe on` writes `data/tally_rewards_probe.log`: every message and packet that changed a number, every currency read with what changed, requests sent, reward-looking chat lines, and any currency label Tally did not recognise. Send that file if a number looks wrong or a currency is missing.

Commands: `//tt rewards [open|close|reset|refresh|report [channel]|save [name]|auto on|off|probe on|off|labels|pin <item>|unpin <item>|list]` (`labels` writes every name in the game's currency lists, tracked or not, to `data/tally_currencies.log`)

## When a report comes up empty

If a report has nothing to post, Tally now says why in chat. After a zone change Tally is stopped and ignores everything until it sees combat (or you type `//tt start`); the message tells you when that is the reason and how many action packets were ignored. `//tt version` prints the installed version, and the Settings window title shows it too. `//tt status` prints the same state any time: recording or stopped, the clock, how many players are recorded, action packets seen and ignored, and whether the panel is expanded, minimized or hidden. With `//tt debug on`, the log also records the zone stop, each ignored packet right after zoning (the first 25: category, actor, why it did not count as combat) and the moment recording starts again.

## Minimize the panel

The `[-]` in the panel's header (just left of `[X]`) shrinks the panel to its title bar: the name, timer and party DPS stay, the rows and column labels are hidden, and the panel keeps its width. The button becomes `[+]`; click it to expand again. `//tt min` and `//tt max` do the same from the console. The state is saved, so the panel comes back minimized or expanded the way you left it. Nothing stops while it is minimized: the parse keeps running and the data is untouched.

The Rewards and Abilities windows have the same `[-]` / `[+]` in their headers (left of `[X]`). Minimized, they show only their title bar (the Rewards window keeps its Start/Stop button). `//tt rewards min` / `max` and `//tt abilities min` / `max` do the same from the console, and each window remembers its state. Minimized or expanded is the same on every character: it is kept in `data/ui_state.txt` (not in the per-character settings), so switching characters does not bring a minimized window back.

## Abilities window (`//tt abilities`)

Lowest, highest and average damage **per use** (not DPS) for every weapon skill and spell, one section per player so the same weapon skill never overlaps between people. A weapon skill use is the whole skill (all its hits added up); a spell use is one cast. Magic bursts are their own rows, e.g. `Fire IV` and `Fire IV (MB)`. Open it with `//tt abilities` (or `open` / `close`) or the Abilities block on the settings Columns tab. It pages with `[<]` `[>]`, drags, remembers its position and has the gear and `[X]` like the other windows. Default closed.

Low and high are recorded from the moment you load this version: damage already in the data (or in an older exported file) shows `-` until a new use is seen. Exports and `//tt import` now carry low and high.

## Raw hit log (`//tt hits`)
For checking exactly what the game sent, for example whether an added effect was counted. `//tt hits on` writes every action involving you, your party, alliance, pets or trusts to `data/tally_hits.log`: one line per hit with the game's message ids and numbers (and the message text), the added effect (`ADD`) and spike (`SPIKE`) fields, and then a `=> counted:` line saying what Tally recorded from that packet. `//tt hits mark <note>` writes a marker line, so after you see an added effect in game, mark it and its place in the file is easy to find. `//tt hits off` stops, `//tt hits clear` empties the file. The log stops itself at 30,000 lines. It is off until you turn it on and is not kept between sessions.

## Not done yet
- Drag-to-reorder in the settings window: this build uses the `[^]` `[v]` arrows.

- Weapon skill accuracy (hits landed vs tried, per player and per skill).
- Job or role filtering for report templates.
- Party totals in posted reports, a party-chat trigger phrase, an automatic report when the clock pauses.

## Tests
`texlua t/compact.lua` (panel, bars, tooltip, chips, Report tab), `t/report.lua` (ranking, chat lines, queue pacing, files), `t/smoke.lua` (whole addon on stubs, including mouse input), `t/t.lua`, `t/phase4.lua`, `t/roundtrip.lua`. They use stand-ins for Windower's text and image objects, so they show the logic is sound, not how it looks in game.
