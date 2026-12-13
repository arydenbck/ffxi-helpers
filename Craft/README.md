# Craft

> ## ⬇️ Download
> **[Download Craft.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/craft-latest/Craft.zip)** is all you need. Extract it into your Windower `addons/` folder, then load it in game with `//lua load craft`.

Crafting automation for Windower 4, based on the stock Craft addon by Mojo (recipes from BG-Wiki.com), extended with a synth list and a queue countdown. The original BSD license and copyright notice are kept at the top of `craft.lua`. The recipe list (`recipes.lua`, 4,200+ recipes from BG-Wiki.com) is included in the zip.

## Commands (`//craft`)

| Command | What it does |
|---|---|
| `make "<recipe>" [n]` | Queue n synths of a recipe (pulls ingredients and crystal from your other bags) |
| `repeat [n]` | Repeat the last synth n times using `/lastsynth` |
| `put "<item>" [bag]` | Move all copies of an item out of Inventory |
| `delay <seconds>` | Delay between synths (default 24, minimum 11) |
| `food ["<item>"]` | Auto-consume a food item while crafting (no argument disables) |
| `pause` / `resume` / `clear` | Control the queue |
| `jiggle [key]` | Press a key between queue items |
| `support` | Toggle auto support/ionis |
| `status` | Show the addon's state, including synths remaining |
| `find "<text>" [details]` | Search the recipe list |
| `hqcrystal` / `display` | Toggle HQ crystal use / packet display |
| `add "<recipe>" [n]`, `list`, `remove <n>`, `clearlist`, `run [clear]` | Plan several recipes as a synth list, then queue them in order |
| `save <name>`, `load <name>`, `lists` | Keep named synth lists between sessions |

Ingredient and food names are case sensitive and use the short English name. `//craft help` in game shows the full text.

## Synth countdown (v1.3.0)

At the start of every synth the addon prints how many are left, for example:

```
Synth 3 of 12 starting - 9 remaining
```

Only `make` and `repeat` entries are counted (not `put`). The counters reset when the queue empties or on `//craft clear`.

## Updating recipes

`tools/create_recipes.py` (with its helper `tools/slpp.py`) rebuilds `recipes.lua` from BG-Wiki. It needs Python 3 with `beautifulsoup4` and `lxml`, and reads your Windower `res/items.lua`. These tools are not needed to use the addon. `README_original.md` is the upstream Craft readme (v1.1.3).
