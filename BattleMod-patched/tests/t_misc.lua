package.path = '/home/claude/bm/tests/?.lua;'..package.path
local H = require('harness'); local G = require('gen')
local F = dofile('/home/claude/bm/tests/filters_data.lua')
local O = H.boot('/home/claude/bm/orig'); local P = H.boot('/home/claude/bm/patched')
local w = G.make_world(5, {fill=70})
local function fresh() for _,e in ipairs{O,P} do e.simplify=true e.condensedamage=true e.condensetargets=true e.filter=H.merge(e.default_filter_table,{}); G.apply(e,w); e.res=H.make_res() end end
local function short(err) return (tostring(err):gsub('^.*/',''):gsub("%(.-%)","")) end
local function row(name, a, b, note) print(('%-46s stock: %-30s patched: %-26s %s'):format(name, a, b, note or '')) end

-- ===== ranged branch (category 2/12) in get_spell
fresh()
local actor_mob = w.ids[1]
local function rng_act(cat, msg) return {actor_id=1, category=cat, param=0, targets={{id=w.ids[2], actions={G.new_action(G.RNG(1), msg, 5, cat)}}}} end
for _,c in ipairs{{2,352},{2,157},{12,77},{12,43}} do
    local ao = rng_act(c[1], c[2]); ao.actor = O.player_info(1); local ap = rng_act(c[1], c[2]); ap.actor = P.player_info(1)
    local so, sp = O.get_spell(ao), P.get_spell(ap)
    row(('get_spell cat %d msg %d  .name'):format(c[1], c[2]), tostring(so and so.name), tostring(sp and sp.name))
end

-- ===== unknown ids inside parse (add-effect / spike messages, unknown items)
local function unk(name, mutate, cat)
    fresh()
    local a = {actor_id=1, category=cat or 1, param=0, targets={{id=w.ids[2], actions={G.new_action(G.RNG(2), 1, 60, cat or 1)}}}}
    mutate(a.targets[1].actions[1])
    local ok1,e1 = G.run_listener(O, G.copy(a)); fresh(); local ok2,e2 = G.run_listener(P, G.copy(a))
    row(name, ok1 and 'ok' or short(e1), ok2 and 'ok' or short(e2))
end
unk('unknown add-effect message id (cat 1)', function(ac) ac.has_add_effect=true ac.add_effect_message=9999 ac.add_effect_param=5 end)
unk('unknown spike message id (cat 1)', function(ac) ac.has_spike_effect=true ac.spike_effect_message=9999 ac.spike_effect_param=5 end)

-- ===== 0x029 handler with unknown ids
local function pkt(size, fields)
    local t = {} for i=1,size do t[i]=0 end
    for _,f in ipairs(fields) do local pos,len,val = f[1],f[2],f[3]
        for b=0,len-1 do t[pos+b] = (val >> (8*b)) & 255 end end
    local s = {} for i=1,size do s[i] = string.char(t[i]) end return table.concat(s)
end
local function p029(actor,target,p1,p2,msg)
    return pkt(0x20, {{0x05,4,actor},{0x09,4,target},{0x0D,4,p1},{0x11,4,p2},{0x15,2,0},{0x17,2,0},{0x19,2,msg}})
end
local function chunk(env, id, data) env.out = {}; return pcall(env.events['incoming chunk'], id, data, data, false, false) end
local function hcase(name, data)
    fresh(); local ok1,e1 = chunk(O, 0x29, data); fresh(); local ok2,e2 = chunk(P, 0x29, data)
    row(name, ok1 and 'ok' or short(e1), ok2 and 'ok' or short(e2))
end
hcase('0x029 wears-off (206), unknown buff id',   p029(1,1,9999,0,206))
hcase('0x029 no-longer (204), unknown buff id',   p029(1,1,9999,0,204))
hcase('0x029 spirit bond (800), unknown buff id', p029(1,1,9999,0,800))
-- passed message that uses a log-form status
local lf
for id in pairs({[64]=1,[73]=1,[82]=1,[127]=1,[128]=1,[130]=1,[141]=1,[203]=1,[204]=1}) do
    local tpl = O.res.action_messages[id] and O.res.action_messages[id].english
    if tpl and tpl:find('${status}',1,true) and O.passed_messages:contains(id) and not lf then lf = id end
end
if lf then hcase('0x029 log-form status msg '..lf..', unknown buff', p029(1,1,9999,0,lf)) end
hcase('0x029 "to be level" (172) with bad rating', p029(1,1,10,0,172))
-- antideduplication path: message 206 not injected, condensetargets off
for _,e in ipairs{O,P} do e.condensetargets = false end
fresh(); for _,e in ipairs{O,P} do e.condensetargets = false end
local ok1,e1 = chunk(O,0x29,p029(1,1,9999,0,206)); local ok2,e2 = chunk(P,0x29,p029(1,1,9999,0,206))
row('0x029 206 with condensetargets off, unknown buff', ok1 and 'ok' or short(e1), ok2 and 'ok' or short(e2))

-- ===== Greek-letter mob ability: colour re-applied on every use?
fresh()
for _,e in ipairs{O,P} do e.color_arr.mobwscol = string.char(0x1F, 50) end
local function ws_act(env) local a = {actor_id=3001, category=11, param=3123, targets={{id=1, actions={G.new_action(G.RNG(3), 35, 100, 11)}}}}
    a.actor = env.player_info(1); a.actor.type = 'mob'; return a end
local function name_after(env, n) local s for i=1,n do s = env.get_spell(ws_act(env)).name end return s end
local so1, so3, sp1, sp3 = name_after(O,1), name_after(O,3), name_after(P,1), name_after(P,3)
local function count_codes(s) return select(2, s:gsub('\31','')) end
row('Greek mob move: colour codes after 1st / 3rd use', count_codes(so1)..' / '..count_codes(so3), count_codes(sp1)..' / '..count_codes(sp3))

-- ===== check_filter with an unknown filter name
fresh()
local fa = {filter='bogus', type='x'}; local ft = {filter='me'}
local ok1,r1 = pcall(O.check_filter, fa, ft, 1, 1); local ok2,r2 = pcall(P.check_filter, fa, ft, 1, 1)
row('check_filter with unknown filter name', ok1 and tostring(r1) or short(r1), ok2 and tostring(r2) or short(r2))

-- ===== battlemod 0x00E noun tracking: equivalence + timing
local function p00E(id, mask, chat) return pkt(0x40, {{0x05,4,id},{0x0B,1,mask},{0x28,1,chat}}) end
fresh()
local r = G.RNG(99); local pk = {}
for i=1,20000 do local id = 1 + r(3000); local chat = ({0,32,64,96,0,32})[r(6)]; pk[i] = p00E(id, r(4)==1 and 0 or 4, chat) end
local function drive(env) env.out = {}; local t = os.clock(); for i=1,#pk do env.events['incoming chunk'](0x0E, pk[i], pk[i], false, false) end return os.clock()-t end
local to, tp = drive(O), drive(P)
local mism = 0
for id=0,3100 do if (O.common_nouns:contains(id) and true or false) ~= (P.common_nouns:contains(id) and true or false) then mism = mism + 1 end
                 if (O.plural_entities:contains(id) and true or false) ~= (P.plural_entities:contains(id) and true or false) then mism = mism + 1 end end
print(('0x00E: 20000 entity packets over 3000 ids -> membership mismatches %d;  stock %.3fs  patched %.3fs  (%.1fx)'):format(mism, to, tp, to/tp))
