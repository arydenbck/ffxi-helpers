-- B8: parse.i[0x063] with a buff id that is not in res.buffs.
getmetatable('').__index.unpack = function(s, fmt, pos)
  if fmt=='I' then local a,b,c,d = s:byte(pos,pos+3); return a+b*256+c*65536+d*16777216
  elseif fmt=='H' then local a,b = s:byte(pos,pos+1); return a+b*256 end end
local function run(path)
  local env = setmetatable({}, {__index=_G})
  env.windower = setmetatable({register_event=function() end, raw_register_event=function() end, debug=function() end,
     packets={}, ffxi={}}, {__index=function() return function() end end})
  env.T = function(t) return setmetatable(t,{__index={contains=function(self,v) for _,x in ipairs(self) do if x==v then return true end end return false end}}) end
  env.L = function(t) return t end
  env.S = env.T
  env.res = {buffs={[1]={name='KO',en='KO'}, [2]={name='Haste',en='Haste'}}}
  env.copy_entry = function(t) local c={} for k,v in pairs(t) do c[k]=v end return c end
  env._ExtraData = {player={buff_details={}}}
  env.player = {buffs={}}
  env.seen_0x063_type9 = false
  env.vana_offset = 0
  env.parse = {i={},o={}}
  env.table = setmetatable({reassign=function(a,b) for k in pairs(a) do a[k]=nil end for k,v in pairs(b) do a[k]=v end end},{__index=table})
  env.initialize_packet_parsing = nil
  local f,err = loadfile(path,'t',env)
  if not f then return nil, err end
  local ok,e = pcall(f)
  if not ok then return nil, 'load: '..tostring(e) end
  local d = string.rep('\0',0xC8)
  local function put(pos, bytes) d = d:sub(1,pos-1)..bytes..d:sub(pos+#bytes) end
  d = d:sub(1,4)..string.char(0x09)..d:sub(6)
  -- slot 1: buff id 1 (known); slot 2: id 9999 -> unknown; slot 3: id 2 (known)
  local function setbuff(i,id) put(i*2+7, string.char(id%256, math.floor(id/256))) put(i*4+0x45, string.char(120,0,0,0)) end
  setbuff(1,1); setbuff(2,9999); setbuff(3,2)
  local ok2,err2 = pcall(env.parse.i[0x063], d)
  local known = {}
  for i=1,32 do if env.player.buffs[i] then known[#known+1]=i..'='..env.player.buffs[i] end end
  return ok2, ok2 and ('player.buffs: '..table.concat(known,' ')) or tostring(err2):sub(1,80)
end
for _,p in ipairs{{'Revised','/home/claude/out/orig_snapshot/packet_parsing.lua'},{'patched','/home/claude/out/GearswapRevised-main/GearswapRevised/packet_parsing.lua'}} do
  local ok,msg = run(p[2]); print(p[1], ok and 'ok' or 'ERROR', msg)
end
