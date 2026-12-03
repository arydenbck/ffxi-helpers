-- B7 + P5: parse.i[0x029], Revised vs patched, on synthetic packets.
local function pack_u32(n) return string.char(n%256, math.floor(n/256)%256, math.floor(n/65536)%256, math.floor(n/16777216)%256) end
local function pack_u16(n) return string.char(n%256, math.floor(n/256)%256) end
local function make_packet(actor, target, msgid)
  local d = string.rep('\0',0x1C)
  local function put(s,pos) d = d:sub(1,pos-1)..s..d:sub(pos+#s) end
  put(pack_u32(actor),0x05); put(pack_u32(target),0x09); put(pack_u16(msgid),0x19)
  return d
end
local function setup(path)
  local calls = {get_player=0,get_mob_by_index=0,delete_by_id=0,equip_sets={}, find_by_time=0}
  local pet_alive = true
  local env = setmetatable({}, {__index=_G})
  -- string:unpack(fmt,pos) with 1-based positions, as GearSwap's helper provides
  getmetatable('').__index.unpack = function(s, fmt, pos)
    if fmt=='I' then local a,b,c,d = s:byte(pos,pos+3); return a+b*256+c*65536+d*16777216
    elseif fmt=='H' then local a,b = s:byte(pos,pos+1); return a+b*256 end
  end
  env.parse = {i={},o={}}
  env.gearswap_disabled = false
  env.windower = {debug=function() end, register_event=function() end, raw_register_event=function() end, ffxi={
     get_player=function() calls.get_player=calls.get_player+1; return {id=100, pet_index=(pet_alive and 7 or 7)} end,
     get_mob_by_index=function(i) calls.get_mob_by_index=calls.get_mob_by_index+1; if pet_alive then return {id=200} end return nil end}}
  env.S = function(t) local s={} for _,v in ipairs(t) do s[v]=true end return setmetatable(s,{__index={contains=function(self,v) return rawget(self,v)==true end}}) end
  env.T = function(t) return setmetatable(t,{__index={contains=function(self,v) for _,x in ipairs(self) do if x==v then return true end end return false end}}) end
  env.unable_to_use = env.S{17,18,34,35,48,55,56,76,78,84,87,88,89,90,91,92,94,95,96,97,98,99,100,101,102,103,104,105,106,107}
  env.command_registry = setmetatable({}, {__index=function(t,k)
      if k=='delete_by_id' then return function() calls.delete_by_id=calls.delete_by_id+1 return nil end
      elseif k=='find_by_time' then return function() calls.find_by_time=calls.find_by_time+1 return 1, {spell={english='X'}} end end end})
  rawset(env.command_registry,1,{midaction=true})
  env.equip_sets = function(name,...) calls.equip_sets[#calls.equip_sets+1]=name end
  env.refresh_globals = function() end
  env.logit = function() end
  env.msg = {debugging=function() end}
  env.tostring=tostring
  local f = assert(loadfile(path,'t',env))
  f()
  return env, calls, function(v) pet_alive=v end
end
local paths = {Revised='/home/claude/out/orig_snapshot/triggers.lua', patched='/home/claude/out/GearswapRevised-main/GearswapRevised/triggers.lua'}
local scenarios = {
  {'self interrupt (msg 18)',   make_packet(100,100,18)},
  {'pet interrupt (msg 18)',    make_packet(200,100,18)},
  {'other player interrupt',    make_packet(300,100,18)},
  {'other player, irrelevant msg 1', make_packet(300,300,1)},
  {'self, irrelevant msg 1',    make_packet(100,100,1)},
  {'death message 6',           make_packet(300,400,6)},
}
for _,scn in ipairs(scenarios) do
  local row = {}
  for _,name in ipairs{'Revised','patched'} do
    local env,calls = setup(paths[name])
    local ok,err = pcall(env.parse.i[0x029], scn[2])
    row[#row+1] = ('%s: %s eq=%s get_player=%d mobidx=%d'):format(name, ok and 'ok' or 'ERR', table.concat(calls.equip_sets,','), calls.get_player, calls.get_mob_by_index)
  end
  print(scn[1]); print('   '..row[1]); print('   '..row[2])
end
-- B7: pet despawned (get_mob_by_index -> nil), actor is somebody else, unable_to_use message
for _,name in ipairs{'Revised','patched'} do
  local env,calls,set_pet = setup(paths[name]); set_pet(false)
  local ok,err = pcall(env.parse.i[0x029], make_packet(300,100,18))
  print(('B7 pet gone, other actor, msg 18 -> %s: %s'):format(name, ok and 'ok (no error)' or ('ERROR: '..tostring(err):sub(1,70))))
end
