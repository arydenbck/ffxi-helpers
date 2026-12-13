# Pathos

> ## ⬇️ Download
> **[Download Pathos.zip](https://github.com/arydenbck/ffxi-helpers/releases/download/pathos-latest/Pathos.zip)**. Extract it into your Windower `addons/` folder, then load it in game with `//lua load pathos`.

Shows on screen which **Salvage / Salvage II** pathos you still have and, for Salvage, the cell that removes each one. Version 0.1.0.

- Optional **auto-drop** toggle: when on, cells for pathos you have already removed are passed in the treasure pool and discarded from your inventory. The state shows in bright green (on) / red (off) at the top of the box.
- Salvage II lists pathos remaining only (no cell column).
- 100-minute zone timer that starts when you zone into Salvage and survives a reload.

Commands (`//pathos` or `//pth`): `help`, `mode salvage|salvage2`, `drop [on|off]`, `timer start|stop|set <min>`, `usecells`, `remove <name>`, `add <name>`, `reset`, `hide|show`, `pos <x> <y>`, `debug`.

**Status:** the chat text used to detect a pathos removal in Salvage comes from the old Salvage2 addon and is untested here, and Salvage II's text is unknown. With `//pathos debug` on, relevant lines are written to `pathos_debug.log` in the addon folder so the matching can be corrected from real lines.
