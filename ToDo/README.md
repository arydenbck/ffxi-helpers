# ToDo (version 0.7.0)

> ## ⬇️ Download
> **[Download ToDo.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/todo-latest/ToDo.zip)**. Extract it into your Windower `addons/` folder, then load it in game with `//lua load todo`.

A simple to-do list window with tabs. Tick items off, delete them, nest sub-items under them and reorder everything. Each tab has its own list. Text size is 12.

## Screenshots

**Main window** (tabs, priority letters, sub-item, buttons):

![Main window](screenshots/Main.png)

**Adding an item** (the text box opens at the bottom):

![Adding an item](screenshots/Item_Entry.png)

## Using the window

- **Add item** (under the tab row's separator line, above the list; the Clear done and This character / All characters buttons are beside it) opens a text box: type, **Enter** saves, **Esc** cancels. Keys typed into the box never reach the game.
- **`[ ]` / `[x]`** ticks an item. Ticking an item ticks its sub-items too; unticking reopens them.
- **Click an item's text** to edit it.
- **Priority:** the letter at the far left of each row shows it: red `H` High, yellow `M` Medium (the default), blue `L` Low. Click it to cycle M, H, L, or use `//todo pri <n> high|medium|low`. Priority applies to top-level entries only (sub-items have none for now). A faint line separates the entries, with 3 px of extra air between them (`row_gap` in the addon's settings file) and 5 px between the entry text and the buttons (`right_gap`).
- **Sort priority** (button beside Clear done, or `//todo sort [on|off]`) shows the open tab High, Medium, Low. It is a view, not a rewrite: every entry keeps its real number (so `3` is still `3` on screen and in the commands), equal priorities keep their order, and sub-items stay in order under their entry. Click the button again to get the original order back. While it is on, top-level entries cannot be moved with `^` `v` `>` (turn it off first). It is saved per tab.
- **Fold:** on an item that has sub-items, the hyphen between the `[ ]` and the number folds them away: it turns into `+` and the sub-items are hidden. Click it again to show them. Hidden items still count in the `done` total and are saved (the folded state is kept too). Adding a sub-item to a folded item, or nesting one under it, unfolds it. An item without sub-items keeps a plain `-`.
- Buttons on each row: `^` `v` move it up / down among its siblings (its sub-items travel with it), `<` `>` move it out of / into the item above it (nest it), `+` adds a sub-item, `x` deletes it.
- **Clear done** removes ticked items. **`[X]`** hides the window (`//todo` brings it back). Drag the window anywhere; the position is saved.
- Items nest three levels deep (item, sub-item, sub-sub-item). Long text wraps. More than 15 items page with `[<]` `[>]` (`//todo rows n`).

## Tabs

The row under the title shows your tabs as blocks, styled like Tally's settings tabs: the open one is green, the others grey, with a thin line between the tabs and the items. The title bar shows `Updated: <date> <time>`, set whenever an edit is recorded (saved with the list, so it survives reloads). Click a tab to open it, the `+` block to add one (type a name, Enter). The `Tab:` line at the bottom works on the open tab: Rename, `<-` / `->` to reorder tabs, and Delete (click twice; it removes the tab and its items). Tab names are up to 14 characters, up to 12 tabs, and the last tab cannot be deleted. The tab you had open is remembered. Everything per character or shared (below) applies to the whole set of tabs.

## Per character or shared

Each character has their own list by default. **This character / All characters** at the bottom of the window (or `//todo share [on|off]`) switches to one list shared by every character. Switching never deletes a list: the one you leave stays in its file, and if the list you switch to does not exist yet it starts as a copy of the one you were looking at. Lists are plain text in `data/<character>.txt` and `data/shared.txt`.

## Minimize

The `[-]` in the title bar (left of `[X]`) shrinks the window to its title bar: name, updated time and the done count stay, everything else is hidden. It turns into `[+]`; click it to expand again. `//todo min` and `//todo max` do the same from the console. Minimizing cancels an open text box. Minimized or expanded is the same for every character (it is kept in `data/ui_state.txt`, not in the per-character settings), so switching characters does not bring the full window back.

## Commands (`//todo` or `//td`)

Items are addressed by the number shown in the window: `2` is the second item, `2.1` its first sub-item.

| Command | |
|---|---|
| `//todo` | show / hide the window |
| `//todo add <text>` | add an item |
| `//todo sub <n> <text>` | add a sub-item to item `n` |
| `//todo done <n>` | tick / untick |
| `//todo pri <n> high\|medium\|low` | set priority |
| `//todo del <n>` | delete |
| `//todo up <n>` / `down <n>` | reorder |
| `//todo in <n>` / `out <n>` | nest under the item above / move back out |
| `//todo edit <n> <text>` | change the text |
| `//todo clear` | remove done items |
| `//todo sort [on\|off]` | show the open tab in priority order (numbers unchanged) |
| `//todo tab` | list tabs; `//todo tab <n or name>` opens one |
| `//todo tab add <name>`, `rename <name>`, `del`, `left`, `right` | manage tabs (the open tab) |
| `//todo list` | print the open tab in chat |
| `//todo share [on|off]` | one list for all characters / per character |
| `//todo min`, `max` | minimize to the title bar / expand |
| `//todo show`, `hide`, `pos x y`, `size n`, `rows n` | window |
| `//todo chip <shrink %> [nudge px]` | tune the tab / button blocks: how much shorter than the text line they are (default 10) and a vertical nudge in pixels (default 0) |

**Status:** tested on stubs only; not yet tried in game.
