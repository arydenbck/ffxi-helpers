package.path = '/home/claude/bm/tests/?.lua;'..package.path
local H = require('harness'); local G = require('gen')
local O = H.boot('/home/claude/bm/orig'); local P = H.boot('/home/claude/bm/patched')
local worlds = {}
for s=1,6 do worlds[s] = G.make_world(100+s, {fill=95}) end
local packets = {}
local r = G.RNG(4242)
for i=1,3000 do
    local wi = (i-1) // 500 + 1
    local w = worlds[wi]
    local act = G.make_action(r, w, 'plain')
    -- busy-fight shape: melee rounds of 6-8 hits, AoE spells/TP moves on 4-6 targets
    packets[i] = {w=wi, act=act}
end
local function run(env, label)
    for _,e in ipairs{env} do e.simplify=true e.condensedamage=true e.condensetargets=true e.filter=H.merge(e.default_filter_table,{}) end
    local st = env.__stats; st.get_party=0; st.T_new=0; st.S_new=0; st.lin=0
    local lines = 0
    local copies = {} for i=1,#packets do copies[i] = G.copy(packets[i].act) end
    local t = os.clock()
    for i=1,#packets do
        local p = packets[i]
        if env.world ~= nil and (i == 1 or packets[i-1].w ~= p.w) then G.apply(env, worlds[p.w]) end
        env.out = {}
        env.res = env.res -- keep resources persistent
        local ok = pcall(env.action_listener, copies[i])
        lines = lines + #env.out
    end
    local dt = os.clock() - t
    return dt, lines, st.get_party, st.T_new + st.S_new, st.lin
end
O.res = H.make_res(); P.res = H.make_res()
local to, lo, go, co, lino = run(O)
local tp, lp, gp, cp, linp = run(P)
print(('3000 action packets, 95%% full alliance, simplify+condense on'))
print(('  %-8s %7s %8s %12s %14s %18s'):format('', 'secs', 'lines', 'get_party()', 'T{}/S{} built', 'linear :contains'))
print(('  %-8s %7.3f %8d %12d %14d %18d'):format('stock', to, lo, go, co, lino))
print(('  %-8s %7.3f %8d %12d %14d %18d'):format('patched', tp, lp, gp, cp, linp))
print(('  speed-up %.1fx on the Lua side (stub get_party/get_mob are cheap; the real get_party marshals every member, so the real gain should be larger)'):format(to/tp))
