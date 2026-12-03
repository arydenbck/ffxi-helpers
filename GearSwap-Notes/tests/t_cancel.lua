getmetatable('').__index.startswith=function(s,p) return s:sub(1,#p)==p end
local function run(path, spellname, buffs)
  local calls={}
  local env=setmetatable({},{__index=_G})
  env.S=function(t) local s={} for _,v in ipairs(t) do s[v]=true end return setmetatable(s,{__index={contains=function(self,v) return rawget(self,v)==true end}}) end
  env.windower={ffxi={get_spell_recasts=function() return setmetatable({},{__index=function() return 0 end}) end,get_ability_recasts=function() return setmetatable({},{__index=function() return 0 end}) end}}
  env.buffactive=buffs; env.cast_delay=function(d) calls[#calls+1]='cast_delay('..d..')' end
  env.send_command=function(c) calls[#calls+1]='send:'..c end; env.add_to_chat=function() end
  env.info={}; env.data={weaponskills={}}
  assert(loadfile(path,'t',env))()
  env.cancel_conflicting_buffs({english=spellname,type='Ninjutsu',action_type='Magic',recast_id=1,target={type='SELF'}},nil,nil,{})
  return table.concat(calls,' ; ')
end
local cases={{'Monomi: Ichi',{}},{'Monomi: Ichi',{sneak=1}},{'Stoneskin',{}},{'Stoneskin',{stoneskin=1}},{'Utsusemi: Ichi',{}},{'Utsusemi: Ichi',{['copy image']=1}},{'Utsusemi: Ni',{}}}
for _,p in ipairs{{'stock ','/mnt/user-data/uploads/b52cb669-Mote-Utility.lua'},{'patched','/home/claude/out2/Mote-Utility.lua'},{'rev1 patched','/home/claude/out2/Mote-Utility-rev1.lua'}} do
  print('== '..p[1])
  for _,c in ipairs(cases) do print(('  %-15s buffs=%-18s -> %s'):format(c[1], next(c[2]) and next(c[2]) or 'none', run(p[2],c[1],c[2]))) end
end
