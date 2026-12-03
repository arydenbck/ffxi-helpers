package.path = '/home/claude/bm/tests/?.lua;'..package.path
local H = require('harness'); local G = require('gen')
local F = dofile('/home/claude/bm/tests/filters_data.lua')
local O = H.boot('/home/claude/bm/orig'); local P = H.boot('/home/claude/bm/patched')
local function set_all(k, v) O[k] = v; P[k] = v end

-- ================= G1: regression equivalence on single-action / no add-effect packets
local filters = {{'default', H.merge(O.default_filter_table, F.default)}}
for _,j in ipairs{'DNC','WAR','WHM'} do filters[#filters+1] = {'old '..j, H.merge(O.default_filter_table, F['old_'..j])} end
local toggles = {
  {simplify=true, condensedamage=true, condensetargets=true, sumdamage=true,  condensecrits=false, showownernames=false},
  {simplify=false,condensedamage=true, condensetargets=true, sumdamage=false, condensecrits=true,  showownernames=true},
  {simplify=true, condensedamage=false,condensetargets=false,sumdamage=true,  condensecrits=false, showownernames=false},
  {simplify=false,condensedamage=false,condensetargets=true, sumdamage=true,  condensecrits=false, showownernames=false},
}
local total, same, oerr, perr, lines_total, diffs = 0, 0, 0, 0, 0, {}
local fresh_same, fresh_diff = 0, 0
local packets = 0
for seed=1,600 do
    local w = G.make_world(seed)
    for ti,tg in ipairs(toggles) do
        local fi = filters[(seed + ti) % #filters + 1]
        for k,v in pairs(tg) do set_all(k, v) end
        O.filter = G.copy(fi[2]); P.filter = G.copy(fi[2])
        G.apply(O, w); G.apply(P, w)
        local r = G.RNG(seed*10+ti)
        for n=1,3 do
            local act = G.make_action(r, w, 'plain')
            local a, b = G.copy(act), G.copy(act)
            O.res = H.make_res()   -- stock gets pristine resources every packet (no leftovers from earlier packets)
            local ok1, e1, out1 = G.run_listener(O, a)
            local ok2, e2, out2 = G.run_listener(P, b)
            total = total + 1
            if not ok1 then oerr = oerr + 1 end
            if not ok2 then perr = perr + 1 end
            lines_total = lines_total + select(2, out2:gsub('\n','\n')) + (out2 ~= '' and 1 or 0)
            if ok1 == ok2 and out1 == out2 and G.snapshot(a) == G.snapshot(b) then same = same + 1
            else diffs[#diffs+1] = {seed=seed, ti=ti, fi=fi[1], ok1=ok1, ok2=ok2, e1=e1, e2=e2, o1=out1, o2=out2, act=act} end
        end
    end
end
local cls = {both_ok_diff={}, stock_err_patched_ok={}, patched_err={}}
for _,d in ipairs(diffs) do
    if d.ok1 and d.ok2 then cls.both_ok_diff[#cls.both_ok_diff+1] = d
    elseif (not d.ok1) and d.ok2 then cls.stock_err_patched_ok[#cls.stock_err_patched_ok+1] = d
    else cls.patched_err[#cls.patched_err+1] = d end
end
print('(stock run with pristine resources per packet, patched with persistent resources)')
print(('G1: %d random action packets (4 toggle sets x 4 filter sets), %d chat lines produced'):format(total, lines_total))
print(('  identical output and identical blocked-message state: %d'):format(same))
print(('  stock errors / patched fine (unknown ability or item id): %d'):format(#cls.stock_err_patched_ok))
print(('  both succeed but output differs: %d'):format(#cls.both_ok_diff))
print(('  patched errors: %d'):format(#cls.patched_err))
local why = {}
for _,d in ipairs(cls.stock_err_patched_ok) do local k=tostring(d.e1):gsub('^.*/',''):gsub("%(.-%)",'') ; why[k]=(why[k] or 0)+1 end
for k,v in pairs(why) do print('    stock error site:',k,v) end
local pw = {}
for _,d in ipairs(cls.patched_err) do local k=tostring(d.e2):gsub('^.*/',''); pw[k]=(pw[k] or 0)+1 end
for k,v in pairs(pw) do print('    patched error site:',k,v) end
for i=1,math.min(#cls.both_ok_diff,3) do local d=cls.both_ok_diff[i]
    print(('  DIFF seed %d toggles %d filters %s'):format(d.seed,d.ti,d.fi))
    print('   stock  :', (d.o1:gsub('\n',' // ')):sub(1,200))
    print('   patched:', (d.o2:gsub('\n',' // ')):sub(1,200))
end

-- did the patched code leave anything on the shared resource rows?
local polluted = 0
for _,tbl in ipairs{P.res.spells, P.res.job_abilities, P.res.weapon_skills, P.res.monster_abilities, P.res.items} do
    for id,row in pairs(tbl) do
        for _,k in ipairs{'name','spell','ability','item','item2','number','weapon_skill','item_id','item2_id'} do
            if rawget(row,k) ~= nil then polluted = polluted + 1 end
        end
    end
end
print('resource rows carrying added fields after the patched run:', polluted)
