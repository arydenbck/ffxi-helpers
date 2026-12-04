# BuffList

Shows your current status effects **by name** in an on-screen box, including buffs and debuffs cast on you by other players (the game reports every effect on you, whoever cast it).

Green = beneficial, red = harmful. Harmful means a known debuff (Sleep, Poison, Paralysis, Slow, Doom, Bio, Dia and so on), anything whose name ends in " Down", or anything you add with `//bl bad add`. Duplicate effects show as `Haste x2`.

## Install
Copy the `BuffList` folder into `Windower/addons/`, then `//lua load bufflist` (add it to your init script to load it at login).

## Commands (`//bufflist` or `//bl`)
| Command | Does |
|---|---|
| `//bl` or `//bl toggle` | Show or hide the box |
| `//bl show` / `//bl hide` | Show or hide |
| `//bl pos <x> <y>` | Move the box (you can also drag it) |
| `//bl size <6-40>` | Font size |
| `//bl sort bad\|name\|id` | Order: debuffs first then A-Z (default), A-Z, or by buff id |
| `//bl ids on\|off` | Add the buff id after each name |
| `//bl title on\|off` | Header line with the effect count |
| `//bl list` | Print your effects in the chat log |
| `//bl bad add\|remove\|list <name>` | Extra names to colour red |
| `//bl hide add\|remove\|list <name>` | Names that are never shown |

Settings are saved in `data/settings.xml`.

## Not included
- **Remaining time.** The box shows what is on you, not how long it lasts.
- **Other players' buffs.** Only your own character is shown.

## Status
Tested against a stubbed Windower environment only (listing, sorting, duplicates, bad/hide lists, show/hide, logged-out and missing-player cases). Not yet run in the game.
