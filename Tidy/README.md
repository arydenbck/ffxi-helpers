# Tidy

> ## ⬇️ Download
> **[Download Tidy.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/tidy-latest/Tidy.zip)** is all you need. Extract it into your Windower `addons/` folder, then load it in game with `//lua load tidy`.

Inventory housekeeping for Windower 4.

**Consolidate split stacks** - moves partial stacks from your other bags into Inventory so the game merges them, with space protection so Inventory never fills up.

**Find duplicates across all your characters** - reads the saved data of the stock `findAll` addon, so `findAll` must be installed and have run on each character at least once.

## Commands (`//tidy`)

| Command | What it does |
|---|---|
| `//tidy [bag,bag]` | Consolidate duplicate stacks into Inventory (default: all bags except Inventory) |
| `//tidy dry [bags]` | Preview only, moves nothing |
| `//tidy stop` | Abort a run in progress |
| `//tidy dupes [gear\|stackable] [name]` | Items held by 2+ characters |
| `//tidy gearcheck [here] [name]` | Armor/weapons on 2+ characters, or in several copies on one (`here` = only gear the current character carries) |
| `//tidy home [on\|off]` | Home-bag mode for `//tidy` (off by default). Instead of pulling split stacks into Inventory, Tidy sorts each bag first, then moves the unfull stacks of an item into the bag that holds the most of it, then sorts those bags again. Inventory is never touched, so a full Inventory can't stop it. Bags on the `xbag` list are left out. `//tidy dry` shows the plan |
| `//tidy diag` | Writes what Tidy can see (API availability, Mog House flag, every bag's fill and split stacks) to `tidy_debug.log` for troubleshooting `sort` / `auto` |
| `//tidy sort [dry] [bags]` | Sends the game's own Sort command (packet 0x3A, same as the Sort button) for each bag, so items stack and move to the top. Default: every bag that isn't excluded, Inventory included. Mog House bags only inside the Mog House. Reports slots freed per bag |
| `//tidy auto [off\|mog\|all]` | Re-sorts a bag about 1 s after items stop moving in it. `mog` = the storage bags (safe, safe2, storage, locker, satchel, sack, case), `all` = any bag, wardrobes and Inventory included. Off by default; excluded bags are never touched. Saved for all characters |
| `//tidy sortkey <key\|off>` | Binds a key to `//tidy sort` (Windower key syntax: `^` Ctrl, `!` Alt, `@` Win, `~` Shift; e.g. `//tidy sortkey !s`) |
| `//tidy xbag [remove\|clear] <bags>` | Never touch these bags (comma separated; no argument lists them). Skipped by `//tidy`, `all` and `wardrobes`; naming a bag outright still works. Saved for all characters |
| `//tidy exclude <item name>` | Hide an item from the reports and box (`remove <name>`, `clear`, or no argument to list) |
| `//tidy box [on\|off\|gear\|dupes\|here\|refresh\|page <n>\|lines <n>\|pos <x> <y>]` | Persistent on-screen report box |

## On-screen box

Shows the gearcheck (or dupes) report, paginated. Position, on/off state and mode are saved for all characters.

- Left-click: next page. Right-click: previous page. Mouse wheel: change page. Left-drag: move.
- Click the `(exc)` in front of an item to add it to the exclusion list.

## Notes

- The character you are logged in as is read live; other characters are only as current as their last `findAll` update.
- `findAll` does not record augments, so several copies of one piece on a single character may be intentional.
- Settings and the exclusion list are stored in `data/settings.xml`.
