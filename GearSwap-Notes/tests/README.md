# Test scripts

Stub-data harnesses for the patches. Run with any standalone Lua (they were written for Lua 5.3). The paths at the top of each script (original and patched file locations) are hard-coded for the author's machine; edit them to point at your unpatched and patched copies.

| Script | Checks |
|---|---|
| `t_registry.lua` | B3: command registry expiry, fake clock, 4,000 trials |
| `t_flow.lua` | B2: `send_action` / `pretarget_delayed_cast` with a vanished entry |
| `t_triggers.lua` | B7 + P5: the 0x029 handler on synthetic packets |
| `t_buffs.lua` | B8: 0x063 with an unknown buff id |
| `t_targets.lua` | P7: party cache and name lookup, 300 random worlds |
| `t_cancel.lua` | Mote-Utility cancel fix, before and after |
| `bench.lua` | GearswapRevised vs stock: equip-walk and bag-list benchmark |
