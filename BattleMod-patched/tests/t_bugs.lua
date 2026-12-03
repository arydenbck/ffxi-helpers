package.path = '/home/claude/bm/tests/?.lua;'..package.path
local H = require('harness'); local G = require('gen')
local O = H.boot('/home/claude/bm/orig'); local P = H.boot('/home/claude/bm/patched')
local results = {}
local function report(name, so, sp, extra) print(('%-52s stock: %-34s patched: %s %s'):format(name, so, sp, extra or '')) end
local function fresh(w) for _,e in ipairs{O,P} do e.simplify=true e.condensedamage=true e.condensetargets=true e.sumdamage=true e.condensecrits=false e.showownernames=false
    e.filter = H.merge(e.default_filter_table, {}); G.apply(e, w); e.res = H.make_res() end end
local function lines(out) local n=0 for _ in out:gmatch('[^\n]+') do n=n+1 end return n end
local function status(ok, err, out) if ok then return ('ok, %d line(s)'):format(lines(out)) end
    return 'ERROR '..tostring(err):gsub('^.*/',''):gsub("%(.-%)","") end

local w = G.make_world(5, {fill=70})
local members, claimed = {}, nil
for _,m in ipairs(w.members) do members[#members+1] = m.id end
for _,id in ipairs(w.ids) do if id>=3000 and id<4000 then claimed = id break end end
local function act11(ids, mut) local a = {actor_id=claimed, category=11, param=300, targets={}}
    for i,id in ipairs(ids) do local ac = G.new_action(G.RNG(i), 7, 50, 11); ac.effect=0; ac.reaction=0
        if mut then mut(i, ac) end a.targets[i] = {id=id, actions={ac}} end return a end
local function run(act) fresh(w); local ok1,e1,o1 = G.run_listener(O, G.copy(act)); fresh(w); local ok2,e2,o2 = G.run_listener(P, G.copy(act)); return {ok1,e1,o1},{ok2,e2,o2} end

-- 1. condensed target that still carries an add effect
local a = act11({members[1], members[2], members[3]}, function(i,ac) ac.has_add_effect=true ac.add_effect_message=288 ac.add_effect_param=100 end)
local s,p = run(a)
report('1 condensed targets with identical add effect', status(table.unpack(s)), status(table.unpack(p)))
-- 2. target 2 has a 2nd action (first action matches target 1)
local a2 = act11({members[1], members[2]}); local extra = G.new_action(G.RNG(9), 1, 20, 11); a2.targets[2].actions[2] = extra
s,p = run(a2)
report('2 second target with two actions', status(table.unpack(s)), status(table.unpack(p)))
-- 3. add effect only on the LATER target (stock crash; patched keeps them separate)
local a3 = act11({members[1], members[2]}, function(i,ac) if i==2 then ac.has_add_effect=true ac.add_effect_message=288 ac.add_effect_param=100 end end)
s,p = run(a3)
report('3 add effect only on second target', status(table.unpack(s)), status(table.unpack(p)))
-- 4. add effect only on the FIRST target: both merge main lines (same as stock)
local a4 = act11({members[1], members[2]}, function(i,ac) if i==1 then ac.has_add_effect=true ac.add_effect_message=288 ac.add_effect_param=100 end end)
s,p = run(a4)
report('4 add effect only on first target', status(table.unpack(s)), status(table.unpack(p)), (s[3]==p[3]) and '(identical output)' or '(OUTPUT DIFFERS)')

-- 5. spike typo: two hits with the same spike message but different spike effect types
local function melee_spikes(e1, e2)
    local act = {actor_id=1, category=1, param=0, targets={{id=claimed, actions={}}}}
    for i,eff in ipairs{e1,e2} do local ac = G.new_action(G.RNG(i), 1, 40, 1); ac.effect=0; ac.reaction=0
        ac.has_spike_effect=true ac.spike_effect_message=33 ac.spike_effect_param=15 ac.spike_effect_effect=eff
        act.targets[1].actions[i] = ac end
    return act
end
s,p = run(melee_spikes(1,2))
report('5 spikes with different spike_effect_effect', ('%d counter line(s)'):format(select(2, s[3]:gsub('counter','counter'))), ('%d counter line(s)'):format(select(2, p[3]:gsub('counter','counter'))), '(expected: stock folds them together by mistake)')
-- also show output text
print('     stock  :', (s[3]:gsub('\n',' // '):gsub('[\128-\255]','?')))
print('     patched:', (p[3]:gsub('\n',' // '):gsub('[\128-\255]','?')))

-- 6. spike filter is asked about the spike message, not the (possibly zeroed) main message
local function spy(env) local log = {}; local real = env.check_filter
    env.check_filter = function(a,t,c,m) log[#log+1] = {a=a.filter,t=t.filter,m=m}; return real(a,t,c,m) end; return log, real end
local spike_act = melee_spikes(1,1); spike_act.targets[1].actions = {spike_act.targets[1].actions[1]}
fresh(w); local lo = spy(O); G.run_listener(O, G.copy(spike_act))
fresh(w); local lp = spy(P); G.run_listener(P, G.copy(spike_act))
local function spikeargs(log) local out = {} for _,e in ipairs(log) do if e.a=='monsters' or e.a=='enemies' or e.a=='others' then out[#out+1] = e.m end end return table.concat(out,',') end
-- the call with target-as-actor: the second entry in the log for the single-action path
report('6 spike filter message id argument', 'msgs: '..table.concat((function() local t={} for _,e in ipairs(lo) do t[#t+1]=e.m end return t end)(),','),
       'msgs: '..table.concat((function() local t={} for _,e in ipairs(lp) do t[#t+1]=e.m end return t end)(),','), '(main=1, spike=33)')
O.check_filter = nil; P.check_filter = nil
