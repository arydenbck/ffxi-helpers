-- Export then import must give back identical data. Run: texlua t/roundtrip.lua
package.path = './?.lua;' .. package.path
local store, snapshot = require('store'), require('snapshot')

local function deep_eq(a, b, path, bad)
  if type(a) ~= type(b) then bad[#bad + 1] = path .. ' type ' .. type(a) .. '/' .. type(b); return end
  if type(a) ~= 'table' then if a ~= b then bad[#bad + 1] = path .. ' ' .. tostring(a) .. ' vs ' .. tostring(b) end return end
  for k, v in pairs(a) do deep_eq(v, b[k], path .. '.' .. tostring(k), bad) end
  for k in pairs(b) do if a[k] == nil then bad[#bad + 1] = path .. '.' .. tostring(k) .. ' extra' end end
end

store.reset()
local a = store.player(1, { name = 'Aryden', kind = 'pc', owner = 1 })
local w = store.player(50, { name = 'Wyvern, "Big"', kind = 'pet', owner = 1 })
for i = 1, 40 do store.swing(a, 'main', i % 5 == 0 and 'crit' or (i % 7 == 0 and 'miss' or 'hit'), 100 + i) end
for i = 1, 10 do store.swing(a, 'off', 'hit', 50 + i) end
store.swing(a, 'ranged', 'miss', 0); store.swing(a, 'ranged', 'crit', 303)
store.round(a, 'main', 3); store.round(a, 'main', 5); store.round(a, 'main', 1); store.round(a, 'off', 2); store.round(a, 'ranged', 1)
store.ws(a, 30, 'Blade: Shun', 5, 123456789); store.ws(a, 30, 'Blade: Shun', 3, 80000000); store.ws(a, 31, 'Blade: Ku', 1, 5)
store.other(a, 'sc', 'Skillchain', 987654321); store.other(a, 'spell', 'Dia IV', 60); store.other(a, 'spell', 'Dia IV', 55)
store.other(a, 'ja', 'Provoke, "Test"', 7); store.other(a, 'counter', 'Counter', 449); store.other(a, 'add', 'Additional effect', 12)
store.dot_app(a, 'Dia IV'); store.dot_app(a, 'Bio III'); store.dot_app(a, 'Dia IV')
store.swing(w, 'main', 'hit', 70)

local before = store.players()
assert(snapshot.write('./data/export/rt.csv', before, 1234.5, 'test') == 2, 'two players written')
local after, elapsed = snapshot.read('./data/export/rt.csv')
assert(after, 'read failed: ' .. tostring(elapsed))
local bad = {}; deep_eq(before, after, 'players', bad)
assert(#bad == 0, 'round trip differs: ' .. table.concat(bad, '; '))
assert(math.abs(elapsed - 1234.5) < 0.001, 'elapsed kept')
assert(after[1].total == before[1].total and after[1].total > 1000000000, 'exact big totals')

-- load into the store: clock paused at the elapsed time, data usable, new events add on top
store.load(after, elapsed)
assert(store.started() and not store.running(1e9) and math.abs(store.elapsed(1e9) - 1234.5) < 0.001, 'paused clock')
store.swing(store.player(1, { name = 'Aryden', kind = 'pc', owner = 1 }), 'main', 'hit', 5)
assert(store.players()[1].main.swings == before[1].main.swings + 1, 'new events add on top of imported data')
-- remap: imported placeholder ids attach to the live player with the same name; pets follow their owner
local imp = { [1] = { id = 1, name = 'Aryden', kind = 'pc', owner = 1 }, [50] = { id = 50, name = 'Wyvern', kind = 'pet', owner = 1 },
              [2] = { id = 2, name = 'Away', kind = 'pc', owner = 2 } }
local live = { Aryden = 17000001 }
local moved_tbl, moved = snapshot.remap(imp, function(n, k) return k == 'pc' and live[n] or nil end)
assert(moved == 1 and moved_tbl[17000001] and moved_tbl[17000001].id == 17000001, 'Aryden attached to live id')
assert(moved_tbl[50].owner == 17000001, 'pet owner follows the remap'); assert(moved_tbl[2] and moved_tbl[1] == nil, 'unmatched player kept, old id gone')
-- bad input
assert(select(2, snapshot.read('./data/export/does_not_exist.csv')), 'missing file reports an error')
local f = io.open('./data/export/bad.csv', 'w'); f:write('section,player_id,name,kind,owner,key,subkey,value\nstat,9,,,,,total,5\n'); f:close()
assert(select(2, snapshot.read('./data/export/bad.csv')):find('before its player'), 'orphan row rejected')
os.remove('./data/export/rt.csv'); os.remove('./data/export/bad.csv')
print('ROUNDTRIP OK')
