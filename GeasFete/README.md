# GeasFete

A Windower 4 addon that tracks the Geas Fete NMs (Escha - Zi'Tah, Escha - Ru'Aun, Reisenjima), adds up the pop items the
unfinished ones still need, and compares that with what you actually hold, on this character and on your mules.

Version 0.3.4. Please report anything odd (and see `//gf diag` below).

## Install

Copy the `GeasFete` folder into `Windower4/addons/`, then `//lua load geasfete`. `//gf` shows / hides the window.

## The window

Styled like the Tally settings window; every click on it is taken by the addon, none reach the game. Drag it by any blank part.
`[-]` shrinks it to its title bar (`[+]` brings it back), `[X]` hides it.

![Zone tab](screenshots/Main.png)

| Tab | What it shows |
| --- | --- |
| Zi'Tah, Ru'Aun, Reisenjima | The NMs of the zone, grouped by tier and level. Tick `[ ]` when an NM is done. Each line shows the pop item and how many of it you hold (red = none, yellow = some, green = enough for everything that still needs it). |
| Rollup | What the unfinished NMs still need, by zone / tier / level, with Need / Have / Short. |
| Shop | The same, one line per item across all zones, biggest shortfall first. |
| Mules | The characters being counted. Click one to leave it out. |

![Shop tab](screenshots/Shop.png)

Each group title shows its own count (`v T1  Lv119  12/12 done`). Click the title to fold the group; `[Complete]` ticks off every NM in
the group, `[Clear]` reopens them (it asks `[Sure?]` first). `Clear all` (zone tabs) reopens every NM in every zone, also after a second click.
Other buttons: `Hide done`, `Fold all` / `Open all` (zone tabs), `Short only` (Rollup, Shop).

The mouse wheel scrolls any tab while the pointer is over the window (`//gf wheel` flips the direction if it feels backwards);
`<` `>` jump a screenful.

### Tier I NMs (any one item)

A Tier I NM accepts any one item from its zone's list of nine. The addon picks for you: an item you already hold enough of,
otherwise the first one in the zone's list (the same default the tracker sheet uses). Items it chose are marked `*`.
Click a Tier I item to choose a different one yourself (or "Auto" to go back). A choice you made is counted first.

### Shared pops

Alpluachra / Bucca / Puca are one entry: one pop spawns all three, so it is one checkbox and counted once.

## What counts as "have"

* **Items**: the sum over this character (all bags, read live) and every other character listed on the Mules tab.
* **Key items** (the Warder of Courage's nazar): only the character playing, because key items cannot be traded.
* Mules are read from, in this order of preference: the character's own GeasFete snapshot (`data/inv_<name>.lua`, written by
  any character that runs GeasFete), then the findall addon's file for that character (`findall/data/<name>.lua`).
  A mule that never runs GeasFete is therefore only as current as its last `//findall`.

## Progress

Ticks and Tier I choices are saved per character in `data/progress_<name>.lua`.

## Commands

```
//gf                       show / hide the window
//gf done <nm>             tick an NM off              //gf undo <nm>   reopen it
//gf pick <nm>: <item>     choose a Tier I item, e.g.  //gf pick Wepwawet: Silk Cloth      (<nm>: auto goes back to automatic)
//gf need                  print what you are still short of
//gf have <item>           who holds an item (part of the name is enough)
//gf mules                 list the characters counted      //gf exclude <name>  /  //gf include <name>
//gf scan                  look at the bags and the mules' files now
//gf reset <zone|all>      clear ticks (asks you to repeat the command within 15 seconds)
//gf wheel                 flip the mouse wheel's scroll direction
//gf diag                  write data/geasfete_debug.log
//gf min | max | show | hide | pos x y | size n | rows n
```

`<nm>` can be part of a name (`bucca` finds Alpluachra / Bucca / Puca); if it matches several NMs the addon lists them.

## If the counts look wrong

Run `//gf diag` and send `data/geasfete_debug.log`. It lists the pop item names the game does not recognise, which characters were
counted and from where, and, if a findall file is in a layout the addon does not understand, the shape of that file.

## Data

`nms.lua` is the NM list (zone, tier, level, items, quantities), generated from the Geas Fete tracker sheet. Item names must
match the game's names; to change an entry, edit that file (or tell Claude what changed). Unlock rules for tiers II and III are
not modelled yet.
