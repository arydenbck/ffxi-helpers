package.path = '/home/claude/bm/tests/?.lua;'..package.path
local H = require('harness'); local G = require('gen')
local O = H.boot('/home/claude/bm/orig'); local P = H.boot('/home/claude/bm/patched')
local function eq(a,b)
    for _,k in ipairs{'name','id','index','is_npc','type','damage','filter','owner','owner_name','race'} do
        if a[k] ~= b[k] then return false, k..': '..tostring(a[k])..' vs '..tostring(b[k]) end
    end
    return true
end
local worlds, compared, bad = 400, 0, {}
local calls_o, calls_p = 0, 0
local kinds = {}
for seed=1,worlds do
    local w = G.make_world(seed)
    local own = seed % 2 == 0
    for _,e in ipairs{O,P} do G.apply(e, w); e.showownernames = own end
    O.__stats.get_party = 0; P.__stats.get_party = 0
    if P.player_info_flush then P.player_info_flush() end
    for _,id in ipairs(w.ids) do
        local a = O.player_info(id); local b = P.player_info(id)
        compared = compared + 1
        kinds[a.filter or 'nil'] = (kinds[a.filter or 'nil'] or 0) + 1
        local ok, why = eq(a,b)
        if not ok then bad[#bad+1] = ('seed %d id %d %s'):format(seed, id, why) end
    end
    calls_o = calls_o + O.__stats.get_party; calls_p = calls_p + P.__stats.get_party
end
print(('player_info: %d entities over %d random worlds, %d differences'):format(compared, worlds, #bad))
for i=1,math.min(#bad,8) do print('  ', bad[i]) end
local ks = {} for k,v in pairs(kinds) do ks[#ks+1] = k..'='..v end table.sort(ks)
print('  filter classes exercised:', table.concat(ks,' '))
print(('  get_party() calls: stock %d, patched %d  (%.1fx fewer)'):format(calls_o, calls_p, calls_o/calls_p))

-- stale Self.buffs: Domain/Reive buff gained after the addon loaded
local seed, claimed, w = 1
repeat
    seed = seed + 1; w = G.make_world(seed, {fill=60}); w.player.buffs = {}
    for _,id in ipairs(w.ids) do if id>=3000 and id<4000 and w.mobs[id].claim_id==0 then claimed = id break end end
until claimed
for _,e in ipairs{O,P} do G.apply(e, w) end   -- stock captures Self now: no buffs
for _,e in ipairs{O,P} do e.world.player.buffs = {511} end  -- ...then the player enters a Reive
P.player_info_flush()
local a, b = O.player_info(claimed), P.player_info(claimed)
print(('stale-buff test: unclaimed mob while in a Reive -> stock filter=%s, patched filter=%s (expected enemies)'):format(a.filter, b.filter))
