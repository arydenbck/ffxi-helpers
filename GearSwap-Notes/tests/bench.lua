-- Synthetic benchmark: runs the REAL unpack_equip_list / bag-list code from each package
-- against stubbed game data (720 equippable rows, 9 bags). Not a Windower measurement.
local ORIG = '/mnt/user-data/uploads/becb783c-equip_processing.lua'
local REV  = '/home/claude/gsrev/GearswapRevised-main/GearswapRevised/equip_processing.lua'
local ROLD = '/mnt/user-data/uploads/6016529a-refresh.lua'
local RREV = '/home/claude/gsrev/GearswapRevised-main/GearswapRevised/refresh.lua'

math.randomseed(12345)
local unpack = table.unpack
-- ---- stub game data
local res = {items={}, bags={}, jobs={[1]={ens='WAR'}}}
local NITEMS, EQUIPPABLE = 6000, 1800
local function setof(...) local t={...}; local s={}; for _,v in ipairs(t) do s[v]=true end
  return setmetatable(s,{__index={it=function(self) local ks={} for k in pairs(self) do ks[#ks+1]=k end table.sort(ks)
    local i=0 return function() i=i+1 return ks[i] end end}}) end
for id=1,NITEMS do
  local it={id=id,en='Item '..id,english='Item '..id,en_log='Item '..id..' of the long name',english_log='Item '..id..' of the long name',
    name='Item '..id, flags={}}
  if id<=EQUIPPABLE then
    it.slots=setof(math.random(0,15)); it.jobs={[1]=true}; it.level=1; it.races={[1]=true}
  end
  res.items[id]=it
end
local bagdefs={{id=0,en='Inventory'},{id=8,en='Wardrobe'},{id=10,en='Wardrobe 2'},{id=11,en='Wardrobe 3'},{id=12,en='Wardrobe 4'},
  {id=13,en='Wardrobe 5'},{id=14,en='Wardrobe 6'},{id=15,en='Wardrobe 7'},{id=16,en='Wardrobe 8'}}
for _,b in ipairs(bagdefs) do res.bags[b.id]=b; b.english=b.en end
local function api(s) return (s:gsub(' ',''):lower()) end
local items={}
for _,b in ipairs(bagdefs) do
  local bag={}
  for slot=1,80 do
    if math.random()<0.9 then
      local id=math.random(1,EQUIPPABLE)
      bag[slot]={id=id,slot=slot,count=1,status=0,extdata=string.char(0):rep(24),bazaar=0,assignable=0}
    else bag[slot]={id=0,slot=slot,count=0,status=0} end
  end
  bag.max=80; bag.count=72; bag.enabled=true
  items[api(b.en)]=bag
end
local slotnames={[0]='main','sub','range','ammo','head','neck','left_ear','right_ear','left_ring','right_ring','back','body','hands','waist','legs','feet'}
local default_slot_map={}
for i=0,15 do default_slot_map[i]=slotnames[i] end
-- note: pairs() over default_slot_map is what the real code does
local function make_env()
  local env=setmetatable({},{__index=_G})
  env.res=res; env.items=items; env.language='english'; env.default_slot_map=default_slot_map
  env.empty='empty'; env.unpack=unpack; env.extdata={decode=function() return {augments={}} end,compare_augments=function() return true end}
  env.player={main_job_id=1,jobs={WAR=99},race_id=1,superior_level=0}
  env._settings={}; env.msg={debugging=function() end}
  env.equippable_item_bags={}
  for _,b in ipairs(bagdefs) do env.equippable_item_bags[#env.equippable_item_bags+1]=b end
  env.to_windower_bag_api=api
  env.Priorities={new=function() return {} end}
  env.print_set=function() end
  env.table.length=nil
  env.table=setmetatable({length=function(t) local n=0 for _ in pairs(t) do n=n+1 end return n end,
    copy=function(t) local c={} for k,v in pairs(t) do c[k]=type(v)=='table' and env.table.copy(v) or v end return c end},{__index=table})
  env.note_item_row=function() end
  return env
end
local function loadin(path,env)
  local f=assert(loadfile(path,'t',env)); f(); return env
end
local E1=loadin(ORIG,make_env()); local E2=loadin(REV,make_env())

-- test event sets drawn from items actually owned
local owned={}
for _,b in ipairs(bagdefs) do for _,row in ipairs(items[api(b.en)]) do if row.id~=0 then owned[#owned+1]=row.id end end end
local function make_equip_list(n)
  local el={}
  for s=0,15 do if s<n then el[slotnames[s]]=res.items[owned[math.random(#owned)]].en end end
  return el
end
local function copy(t) local c={} for k,v in pairs(t) do c[k]=v end return c end
local function cur_equip_empty() local c={} for s=0,15 do c[slotnames[s]]={slot='empty',bag_id=0} end return c end
-- unpack_equip_list reads cur_equip[slot].slot ~= empty ; empty='empty'
-- ---- correctness: same result on 300 random events
local function same(a,b) for k,v in pairs(a) do if not b[k] or b[k].bag_id~=v.bag_id or b[k].slot~=v.slot then return false end end
  for k in pairs(b) do if not a[k] then return false end end return true end
local mismatches=0
for i=1,300 do
  local el=make_equip_list(math.random(0,16))
  local r1=E1.unpack_equip_list(copy(el),cur_equip_empty())
  local r2=E2.unpack_equip_list(copy(el),cur_equip_empty())
  if not same(r1,r2) then mismatches=mismatches+1 end
end
print(('unpack_equip_list result mismatches over 300 random events: %d'):format(mismatches))

local function bench(label,fn,n)
  collectgarbage(); collectgarbage()
  local m0=collectgarbage('count'); local t0=os.clock()
  for i=1,n do fn() end
  local dt=os.clock()-t0
  print(('%-46s %9.1f us/call'):format(label,dt/n*1e6))
  return dt/n
end
local N=2000
local empty_el={}
local full_el=make_equip_list(16); local half_el=make_equip_list(6)
local a=bench('ORIG  unpack_equip_list (no gear asked)',function() E1.unpack_equip_list(copy(empty_el),cur_equip_empty()) end,N)
local b=bench('REV   unpack_equip_list (no gear asked)',function() E2.unpack_equip_list(copy(empty_el),cur_equip_empty()) end,N)
print(('   -> %.1fx faster'):format(a/b))
a=bench('ORIG  unpack_equip_list (6-slot swap)',function() E1.unpack_equip_list(copy(half_el),cur_equip_empty()) end,N)
b=bench('REV   unpack_equip_list (6-slot swap)',function() E2.unpack_equip_list(copy(half_el),cur_equip_empty()) end,N)
print(('   -> %.1fx faster'):format(a/b))
a=bench('ORIG  unpack_equip_list (16-slot swap)',function() E1.unpack_equip_list(copy(full_el),cur_equip_empty()) end,N)
b=bench('REV   unpack_equip_list (16-slot swap)',function() E2.unpack_equip_list(copy(full_el),cur_equip_empty()) end,N)
print(('   -> %.1fx faster'):format(a/b))

-- ---- refresh: bag lists
local function slice(path,from,to_)
  local f=assert(io.open(path)); local s=f:read('a'); f:close()
  local i=assert(s:find(from,1,true)); local j=assert(s:find(to_,i,true)); return s:sub(i,j-1)
end
local function make_renv()
  local env=make_env()
  env.user_key_filter=function(v) if type(v)=='string' then return v:lower() end return v end
  env.user_data_table={__index=function(t,k) return rawget(t,env.user_key_filter(k)) end,
    __newindex=function(t,k,v) rawset(t,env.user_key_filter(k),v) end}
  env.make_user_table=function() return setmetatable({},env.user_data_table) end
  env.event_index={}
  env.player=setmetatable({},{})
  return env
end
local o_src=slice(ROLD,'function refresh_item_list(itemlist)','function refresh_user_env(job_id)')
local n_src=slice(RREV,'function refresh_item_list(itemlist)','function refresh_user_env(job_id)')
local RE1=make_renv(); assert(load(o_src,'orig_refresh','t',RE1))()
local RE2=make_renv(); assert(load(n_src,'rev_refresh','t',RE2))()
RE2.items=items
local names={} for _,b in ipairs(bagdefs) do names[#names+1]=api(b.en) end
local function orig_refresh() for _,n in ipairs(names) do RE1.player[n]=RE1.refresh_item_list(items[n]) end end
a=bench('ORIG  per-refresh bag rebuild (9 bags)',orig_refresh,500)
RE2.refresh_bag_lists()   -- prime
b=bench('REV   per-refresh bag lists, nothing changed',function() RE2.refresh_bag_lists() end,500)
print(('   -> %.1fx faster'):format(a/b))
-- one row changes (count) between refreshes: patch path
local row=items.wardrobe[3]
local c=bench('REV   per-refresh, one row count changed',function() row.count=row.count+1; RE2.note_item_row('wardrobe',3); RE2.refresh_bag_lists() end,500)
print(('   -> %.1fx faster than ORIG'):format(a/c))
-- one row renamed -> that bag rebuilds
local d=bench('REV   per-refresh, one row renamed (1 bag rebuild)',function() items.wardrobe[3].id=math.random(1,EQUIPPABLE); RE2.note_item_row('wardrobe',3,true); RE2.refresh_bag_lists() end,500)
print(('   -> %.1fx faster than ORIG'):format(a/d))
-- allocations per call
local function alloc(fn,n) collectgarbage('stop'); local m0=collectgarbage('count'); for i=1,n do fn() end local m1=collectgarbage('count'); collectgarbage('restart'); return (m1-m0)/n end
print(('alloc/refresh ORIG: %.1f KB   REV (unchanged): %.2f KB'):format(alloc(orig_refresh,100),alloc(function() RE2.refresh_bag_lists() end,100)))
