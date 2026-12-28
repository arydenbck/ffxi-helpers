# Treasury

Based on [Ihina's Treasury](https://github.com/Windower/Lua) for Windower 4, extended with profiles, a window and drop safeguards (the original Windower license is kept at the end of `Treasury.lua`).

![Treasury window: main panel, profile dialog and inventory window](screenshots/treasury.png)

**Install:** download [Treasury.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/treasury-latest/Treasury.zip), extract it into your Windower `addons/` folder (it replaces the stock Treasury; your `profiles.lua`, `protected.lua` and settings are not in the zip, so updating never overwrites them), then `//lua r treasury`. `//tr ui` opens the window. Click **[+ New profile]** in the window, type a name (letters, numbers, `-`, `_`), and press Enter.

An addon that manages the treasure pool for you and keeps your inventory clean of unwanted items. It does three things:
1. It lots/passes on items in the treasure pool based on per-character rules as defined in the settings file
2. It automatically stacks items in your inventory after it changes, if enabled
3. If automatically drops unwanted items from your inventory, if enabled

### Profiles

Profiles live in `profiles.lua` in the addon folder (created on first load). Each profile has a `lot`, `pass` and `drop` list of item names, wildcards or the keywords below.

* The **global** profile is always applied, for every character.
* `//treasury load <profile>` applies one more profile on top of the global one (e.g. `//treasury load dynamis`). `//treasury unload` removes it again.
* A loaded profile stays loaded through zoning and job changes; the addon prints `Profile: <name>` in the chat log after each. It is not kept after a reload or relog, so you always start with just the global profile.
* Profile lists are added to the character's own lists in settings.xml. If an item is in a lot list and a pass/drop list, lot wins.
* Dropping from the inventory still needs `autodrop` to be on.

`//treasury profile list [name]` shows all profiles (or one profile's lists), `//treasury profile new <name>` creates an empty profile, `//treasury profile delete <name>` removes one (the global profile cannot be deleted).

Edit them in game with `//treasury lot|pass|drop add|remove global <name>` or `... profile <profile> <name>`, or edit `profiles.lua` by hand (`//treasury load` / `//treasury profile list` re-read the file). In-game edits rewrite the file without comments; the previous version is kept as `profiles.lua.bak`. A profiles.lua that has a syntax error is never overwritten.

### Window

`//treasury ui` opens or closes the window (hidden by default).

* **Main panel**: the title shows the addon name, its version and the loaded profile, e.g. `Treasury v1.6.0.0 [dynamis]`. Every profile in `profiles.lua` is a button; the loaded one is green, the one you are viewing is lighter grey. Global is always on and appears as a button too. `[Unload]` unloads the loaded profile, `[Reload file]` re-reads `profiles.lua`.
* **Profile dialog**: clicking a profile button opens a dialog beside the panel that lists everything in that profile, grouped as LOT, PASS and DROP. Scroll with the mouse wheel over the dialog or with `[^]` `[v]`. The dialog has a `[Load]` button (or `[Unload]` for the loaded profile); clicking a profile only views it, it does not load it.
* **Inventory**: `[Inventory]` on the main panel opens a separate Inventory window (item and quantity, scrollable; it can stay open next to the profile dialog) with its own scroll position and position. Each row has `[L][P][D]` buttons: one click adds that item to the lot, pass or drop group of the profile you are viewing (or of the global profile when none is selected; the window title shows the target, and it follows whichever profile you click). A lit button means the item is already in that group; clicking it again removes it. `[D]` has a failsafe: the first click turns the `[D]` and the item name yellow, a second click on the same `[D]` confirms and adds it to the drop group; clicking anything else cancels. `[!]` protects an item: a protected item (shown in blue, saved in `protected.lua`, shared by all profiles and characters) cannot be added to a drop list until it is unprotected. **Linkpearl** and **Pearlsack** are always protected and cannot be unlocked. Treasury also never drops a protected item, even if a drop list, a wildcard or auto-drop matches it.
* **Editing a profile**: in a profile's list each entry has `[L][P][D]` to move it to that group (the entry's own group is shown in colour and is not clickable) and `[x]` to remove it. Moving to drop needs the same two clicks (yellow first) and is blocked for protected items. Adding an item to one group moves it out of the profile's other groups. `[Refresh]` re-reads the inventory; `[Inventory]` again or `[X]` closes the window.
* Drag either window by any empty spot; positions are saved per character. `[X]` closes.

### Commands

Note:
All commands can be shortened to `//tr`. `lot` and `pass` can be shortened to `l` and `p` respectively. `add` and `remove` can be shortened to `a` or `+` and `r` or `-` respectively.

`//treasury lot|pass|drop add|remove [global|profile <profile>] <name>`

This will add to or remove from the lot list, pass list or drop list all items matching `name`. `name` can contain standard Windower wildcards (`*`, `?`, `|`). It will add those for the current character only (settings.xml), unless `global` is specified, in which case it edits the **global profile** (applies to every character), or `profile <profile>`, in which case it edits that profile. See Profiles below.

There are a few special key words for `name`:
* `crystals` matches all crystal items (excluding HQ synthing crystals)
* `geodes` matches all geode items (NQ)
* `avatarites` matches all geode items (HQ)
* `currency` matches all Dynamis currency (all three tiers of all three kinds)
* `seals` matches the standard seals found in the field (BS, KS, KC, HKC, SKC)
* `detritus` matches Swart Astral Detritus and Murky Astral Detritus
* `heroism` matches Heroism Crystal and Heroism Aggregate
* `moldy` matches all Moldy weapons and neck items from Dynamis Divergence
* `dynad` matches all three card types, all three medal types, and the crafting materials from Dynamis Divergence
* `papers` matches all shards and all void items from Dynamis Divergence
* `pool` matches your current treasure pool

`//treasury lot|pass|drop clear|list`

This will either clear the specified list (for the current character only) or list all items on the specified list.

`//treasury lotall|passall`

Lots/passes on all items currently in the pool

`//treasury done`

Passes on all items currently in the pool that have not been lotted or passed yet. Equivalent to the in-game 'Done' menu command.

`//treasury clearall`

Clears all character-specific settings (it will keep global settings)

`//treasury delay <value>`

Sets (and saves) the delay that should pass before lotting/passing/dropping items, in seconds. It will lot/pass/drop items in a random time interval between half the value specified and the full value. I.e. if you specify 5 seconds it will lot/pass/drop between 2.5 seconds and 5 seconds randomly.

`//treasury <autodrop|autostack|verbose> [on|off]`

Sets the provided setting to true or false. If neither is provided, it toggles the current setting.

`//treasury load <profile>` / `//treasury unload` / `//treasury profile list|new|delete`

See Profiles above.

`//treasury save`

Saves the current character's settings for all characters.
