-- P7: targets.lua party cache + name lookup, Revised vs patched. Random parties, compares flags and counts API calls.
local function setup(path, world)
  local calls = {get_party=0, get_mob_array=0}
  local clock = {t=500.0}
  local env = setmetatable({}, {__index=_G})
  env.windower = {ffxi={
    get_party=function() calls.get_party=calls.get_party+1; return world.party end,
    get_mob_array=function() calls.get_mob_array=calls.get_mob_array+1; return world.mobs end,
    get_mob_by_target=function() return nil end,
    get_mob_by_id=function(id) return world.byid[id] end}}
  env.pass_through_targs = {}
  env.player = {id=1}
  env.res = {races={[1]={english='Hume'}}, statuses={[0]={english='Idle'}}}
  env.language = 'english'
  env.socket = {gettime=function() return clock.t end}
  assert(loadfile(path,'t',env))()
  return env, calls, clock
end
local P = {Revised='/home/claude/out/orig_snapshot/targets.lua', patched='/home/claude/out/GearswapRevised-main/GearswapRevised/targets.lua'}
math.randomseed(99)
local mismatches, total = 0, 0
local callsum = {Revised=0, patched=0}
for trial=1,300 do
  -- world: 40 mobs, party p0..p5 + a10..a12 drawn from them (some duplicated across keys)
  local mobs, byid = {}, {}
  for i=1,40 do local m={id=1000+i,name=(i<=20 and 'Player'..i or 'Mob'..i),is_npc=(i>20),spawn_type=(i>20 and 16 or 1),status=0,race=1,distance=25,index=i}
     mobs[i]=m; byid[m.id]=m end
  mobs[21].is_npc=true; mobs[21].spawn_type=14; mobs[21].name='Trusty'
  local party = {party1_count=3}
  local keys = {'p0','p1','p2','p3','p4','p5','a10','a11','a12','a20'}
  for _,k in ipairs(keys) do if math.random()<0.7 then party[k]={mob=mobs[math.random(1,22)], name='x'} end end
  if math.random()<0.2 then party.p1=nil; party.a10={mob=mobs[5]}; party.p2={mob=mobs[5]} end  -- same mob under p and a keys
  party.a11 = party.a11 or {}                        -- member without .mob (out of range)
  local world = {party=party, mobs=mobs, byid=byid}
  local res = {}
  for name,path in pairs(P) do
    local env, calls = setup(path, world)
    local out = {}
    for id=1001,1022 do
      local copy = {}; for k,v in pairs(byid[id]) do copy[k]=v end
      local t = env.target_complete(copy)
      out[#out+1] = tostring(t.isallymember)..'/'..tostring(t.ispartymember)..'/'..t.type
    end
    for _,nm in ipairs{'player3','TRUSTY','nobody','mob30'} do
      local ok,t = pcall(env.valid_target, nm)
      out[#out+1] = (ok and t and t.id) and tostring(t.id) or tostring(ok and t)
    end
    res[name] = table.concat(out,'|'); callsum[name]=callsum[name]+calls.get_party
  end
  total=total+1; if res.Revised ~= res.patched then mismatches=mismatches+1 end
end
print(('worlds=%d  result mismatches=%d'):format(total, mismatches))
print(('get_party() calls over all worlds: Revised=%d  patched=%d'):format(callsum.Revised, callsum.patched))
-- nil-name mob in the array: original raises, patched does not
local world = {party={}, mobs={ {id=5,spawn_type=1,is_npc=false} , {id=6,name='Bob',spawn_type=1,is_npc=false,status=0,race=1,distance=1} }, byid={}}
for name,path in pairs(P) do local env=setup(path,world); local ok,err=pcall(env.valid_target,'bob'); print(('nil-name mob in array -> %s: %s'):format(name, ok and 'ok' or 'ERROR '..tostring(err):sub(1,60))) end
-- cache expiry: membership change after TTL is seen
local world2 = {party={p0={mob={id=2}}}, mobs={}, byid={}}
local env,calls,clock = setup(P.patched, world2)
local a = env.target_complete({id=3}); world2.party.p1={mob={id=3}}
local b = env.target_complete({id=3}); clock.t = clock.t+0.6; local c = env.target_complete({id=3})
print(('cache: before join=%s, inside TTL=%s, after TTL=%s'):format(tostring(a.ispartymember),tostring(b.ispartymember),tostring(c.ispartymember)))
