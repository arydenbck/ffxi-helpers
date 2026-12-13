-- Phase 4: MB/SC max and average, damage share columns. Run: texlua t/phase4.lua
package.path = './?.lua;' .. package.path
windower = { ffxi = { get_party = function() return {} end, get_mob_by_id = function() return { id = 100, is_npc = true, spawn_type = 16 } end, get_mob_by_index = function() end } }
local box = {}
package.loaded.texts = { new = function() function box:show() end function box:hide() end function box:destroy() end
  function box:update(t) self.text = t.text end return box end }
package.loaded.resources = {}
local metrics, store, snap = require('metrics'), require('store'), require('snapshot')
local fails = 0
local function eq(a, b, m) if a ~= b then fails = fails + 1; print('FAIL', m, tostring(a), tostring(b)) end end
local col = {}; for _, c in ipairs(metrics.columns) do col[c[1]] = c end
local function cell(k, r) return col[k][4](r) end

store.reset()
local a = store.player(1, { name = 'A', kind = 'pc', owner = 1 })
local pet = store.player(5, { name = 'Pet', kind = 'pet', owner = 1 })
local b = store.player(2, { name = 'B', kind = 'pc', owner = 2 })
-- A: melee 1000 (main), WS 2000, spell 500 (non-burst), MB 3000 + 1000, SC 4000 + 2000 + 6000
store.swing(a, 'main', 'hit', 1000)
store.ws(a, 1, 'Savage', 2, 2000)
store.other(a, 'spell', 'Fire', 500)
store.other(a, 'mb', 'Fire', 3000); store.other(a, 'mb', 'Blizzard', 1000)
store.other(a, 'sc', 'Fus', 4000); store.other(a, 'sc', 'Fus', 2000); store.other(a, 'sc', 'Dis', 6000)
store.other(pet, 'mb', 'Shock', 5000)
store.swing(b, 'ranged', 'hit', 100)

local rows = metrics.damage_rows(store.players(), false, 100)
local R = {}; for _, r in ipairs(rows) do R[r.name] = r end
eq(R.A.total, 19500, 'A total')
eq(cell('mbmax', R.A), '3,000', 'A mb max'); eq(cell('mbavg', R.A), '2,000', 'A mb avg (4000/2)')
eq(cell('scmax', R.A), '6,000', 'A sc max'); eq(cell('scavg', R.A), '4,000', 'A sc avg (12000/3)')
eq(cell('pmelee', R.A), '5.1%', 'melee share 1000/19500')
eq(cell('pws', R.A), '10.3%', 'ws share'); eq(cell('psc', R.A), '61.5%', 'sc share 12000/19500')
eq(cell('pspell', R.A), '2.6%', 'non-burst share 500/19500'); eq(cell('pmagic', R.A), '23.1%', 'magic share (500+4000)/19500')
eq(cell('mbmax', R.B), '-', 'no burst'); eq(cell('mbavg', R.B), '-', 'no burst avg'); eq(cell('pmelee', R.B), '-', 'ranged only: no melee share')
eq(cell('pws', R.B), '-', 'no ws share')
-- merge: pet burst of 5000 joins A
rows = metrics.damage_rows(store.players(), true, 100, function() end)
R = {}; for _, r in ipairs(rows) do R[r.name] = r end
eq(cell('mbmax', R.A), '5,000', 'merged max is the larger'); eq(cell('mbavg', R.A), '3,000', 'merged avg 9000/3')
eq(cell('pmagic', R.A), '38.8%', 'merged magic share (500+4000+5000)/24500')
-- round trip keeps maxes
local path = os.tmpname()
snap.write(path, store.players(), 100, 'test')
local back = snap.read(path); os.remove(path)
eq(back[1].maxes.mb, 3000, 'mb max survives export'); eq(back[1].maxes.sc, 6000, 'sc max survives export')
rows = metrics.damage_rows(back, false, 100); R = {}; for _, r in ipairs(rows) do R[r.name] = r end
eq(cell('scavg', R.A), '4,000', 'avg after import')
-- groups exist and default hidden
for _, g in ipairs({ 'mbsc', 'share' }) do
  eq(type(metrics.groups[g]), 'table', g .. ' group')
  for _, k in ipairs(metrics.groups[g]) do eq(metrics.col_on({}, col[k]), false, k .. ' hidden by default') end
end
-- header names do not collide with other columns after normalisation ('ae' for AE and 'ae%' for AE% is allowed: //tt cols takes an exact name first)
local seen = {}
local function norm(x) return (tostring(x):lower():gsub('[%s%%#/]', '')) end
local mine = {}
for _, g in ipairs({ 'mbsc', 'share' }) do for _, k in ipairs(metrics.groups[g]) do mine[k] = true end end
for _, c in ipairs(metrics.columns) do   -- (older columns share a few names already; only the new ones are checked)
  for _, n in ipairs({ norm(c[1]), norm(c[2]) }) do
    if seen[n] and seen[n] ~= c[1] and (mine[c[1]] or mine[seen[n]]) and n ~= 'ae' then fails = fails + 1; print('FAIL name clash', n, seen[n], c[1]) end
    seen[n] = c[1]
  end
end

-- time to weaponskill: WS at t=100, swings every 3 s, a 20 s break (> gap 5), WS at t=140 -> 40 - 20 = 20 s; next WS at 160 -> 20 s
store.reset(); store.gap = 5
local c = store.player(7, { name = 'C', kind = 'pc', owner = 7 })
local function at(t, what) store.act(c, t); if what == 'ws' then store.ws(c, 1, 'Savage', 2, 1000, t) else store.swing(c, 'main', 'hit', 10) end end
at(100, 'ws'); at(103); at(106); at(109)
at(129); at(132); at(135); at(138); at(140, 'ws')      -- break 109 -> 129 = 20 s
at(143); at(148); at(153); at(158); at(160, 'ws')
at(160.2, 'ws')                                         -- same use, second target: ignored
rows = metrics.damage_rows(store.players(), false, 100)
eq(rows[1].wsgap_n, 2, 'two intervals'); eq(cell('ttws', rows[1]), '20.0s', 'avg of 20 and 20')
eq(cell('ttws', R.A), '-', 'no data shows a dash')
eq(metrics.col_on({}, col.ttws), false, 'ttws hidden by default')
-- no break: plain interval
store.reset(); local d = store.player(8, { name = 'D', kind = 'pc', owner = 8 })
store.act(d, 10); store.ws(d, 1, 'X', 1, 5, 10); store.act(d, 14); store.act(d, 18); store.act(d, 22); store.ws(d, 1, 'X', 1, 5, 22)
rows = metrics.damage_rows(store.players(), false, 100); eq(cell('ttws', rows[1]), '12.0s', 'plain 12 s')
-- survives export/import
local path2 = os.tmpname(); snap.write(path2, store.players(), 1, 't'); local b2 = snap.read(path2); os.remove(path2)
rows = metrics.damage_rows(b2, false, 100); eq(cell('ttws', rows[1]), '12.0s', 'ttws after import')
-- AE% : additional effect damage as a share of the player's own total (AE itself is in the total)
store.reset()
local ca = store.player(11, { name = 'C', kind = 'pc', owner = 11 })
store.swing(ca, 'main', 'hit', 1000); store.other(ca, 'add', 'Additional effect', 250)
local cd = store.player(12, { name = 'D', kind = 'pc', owner = 12 }); store.swing(cd, 'main', 'hit', 500)
local rc = {}; for _, r in ipairs(metrics.damage_rows(store.players(), false, 100)) do rc[r.name] = r end
eq(cell('add', rc.C), '250', 'AE total'); eq(cell('padd', rc.C), '20.0%', 'AE% = 250 / 1250')
eq(cell('padd', rc.D), '-', 'no added effect: no AE%')
print(fails == 0 and 'phase4 ok' or (fails .. ' failures'))
