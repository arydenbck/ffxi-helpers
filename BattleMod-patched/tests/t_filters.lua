package.path = '/home/claude/bm/tests/?.lua;'..package.path
local H = require('harness')
local F = dofile('/home/claude/bm/tests/filters_data.lua')
local P = H.boot('/home/claude/bm/patched')
local ACTORS = {'me','party','alliance','others','my_pet','my_fellow','other_pets','enemies','monsters'}
local TARGETS = ACTORS
-- (category, message id) probes: damage, miss, heal, readies, casting, melee, ranged, items, uses
local function find_color(c) for id=1,1100 do if P.res.action_messages[id].color == c then return id end end end
local probes = {{1,find_color('D')},{1,find_color('M')},{4,find_color('H')},{7,43},{8,3},{1,1},{2,1},{5,1},{9,1}}
local function shown(fil, a, t, probe)
    P.filter = fil
    return P.check_filter({filter=a}, {filter=t}, probe[1], probe[2])
end
for _,job in ipairs{'DNC','WAR','WHM'} do
    local old = H.merge(P.default_filter_table, F['old_'..job])
    local new = H.merge(P.default_filter_table, F['new_'..job])
    local diff = {monsters=0, enemies=0, other=0}; local tot = 0; local hiddenold, hiddennew = 0, 0
    for _,a in ipairs(ACTORS) do for _,t in ipairs(TARGETS) do for _,pr in ipairs(probes) do
        local so, sn = shown(old,a,t,pr), shown(new,a,t,pr)
        if a=='enemies' or a=='monsters' then tot = tot + 1; if not so then hiddenold = hiddenold + 1 end; if not sn then hiddennew = hiddennew + 1 end end
        if so ~= sn then diff[(a=='monsters' or a=='enemies') and a or 'other'] = diff[(a=='monsters' or a=='enemies') and a or 'other'] + 1 end
    end end end
    print(('%s: monster-actor combos %d. Hidden with OLD file: %d, with NEW file: %d.  Differing results -> unclaimed mobs: %d, party-claimed mobs: %d, player/pet actors: %d'):format(
        job, tot, hiddenold, hiddennew, diff.monsters, diff.enemies, diff.other))
end
-- Unchanged-by-design check: for actor sections that existed before, results must be identical
