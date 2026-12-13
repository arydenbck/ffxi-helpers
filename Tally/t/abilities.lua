-- abilities: min / max tracking, grouping by player, paging
package.path = './?.lua;' .. package.path
local store = require('store')
local abilities = require('abilities')
local fails = 0
local function eq(a, b, m) if a ~= b then fails = fails + 1; print('FAIL', m, tostring(a), tostring(b)) end end
store.reset()
local A = { id = 1, name = 'Aryden' }
local B = { id = 2, name = 'Bolvanger' }
local function plr(x) return store.player(x.id, { name = x.name, kind = 'pc' }) end
local pa = plr(A); local pb = plr(B)
assert(pa and pb, 'store.player missing')
store.ws(pa, 30, 'Savage Blade', 2, 1000, 1)
store.ws(pa, 30, 'Savage Blade', 3, 3000, 2)
store.ws(pb, 30, 'Savage Blade', 1, 500, 3)
store.other(pa, 'spell', 'Fire IV', 800)
store.other(pa, 'spell', 'Fire IV', 1200)
store.other(pa, 'mb', 'Fire IV', 2500)
local l = abilities.lines(store.players())
local names = {}
for _, r in ipairs(l) do names[#names + 1] = r.kind == 'player' and ('#' .. r.name) or r.name end
eq(table.concat(names, '|'), '#Aryden|Savage Blade|Fire IV|Fire IV (MB)|#Bolvanger|Savage Blade', 'grouped by player; ws, spells, then MB rows')
eq(l[2].low, 1000, 'ws low'); eq(l[2].high, 3000, 'ws high'); eq(l[2].avg, 2000, 'ws avg')
eq(l[3].low, 800, 'spell low'); eq(l[3].high, 1200, 'spell high'); eq(l[3].avg, 1000, 'spell avg')
eq(l[4].avg, 2500, 'mb separate')
eq(#abilities.pages(l, 3) >= 2, true, 'pages')
eq(abilities.pages(l, 3)[2][1].kind, 'player', 'continued page starts with a player line')
print(fails == 0 and 'ABILITIES OK' or ('FAILS: ' .. fails))
