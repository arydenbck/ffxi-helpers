-- B2: send_action / pretarget_delayed_cast with a vanished registry entry.
local function load_fns(path)
  local f = io.open(path); local s = f:read('a'); f:close()
  local env = setmetatable({}, {__index=_G})
  local log = {}
  env.command_registry = {}; env.msg = {addon_msg=function(_,m) log[#log+1]='CHAT: '..m end, debugging=function() end}
  env.equip_sets = function(kind) log[#log+1]='equip_sets:'..kind end
  local function grab(name)
    local a = s:find('\nfunction '..name..'%(')
    local b = s:find('\nend', a)
    assert(load(s:sub(a, b+3), name, 't', env))()
  end
  grab('send_action'); grab('pretarget_delayed_cast')
  return env, log
end
for _,p in ipairs{{'Revised','/home/claude/out/orig_snapshot/flow.lua'},{'patched','/home/claude/out/GearswapRevised-main/GearswapRevised/flow.lua'}} do
  local env, log = load_fns(p[2])
  local ok1,e1 = pcall(env.send_action, 123.5)
  local ok2,e2 = pcall(env.pretarget_delayed_cast, '123.5')
  env.command_registry[5] = {spell={english='Cure'}}
  local ok3 = pcall(env.send_action, 5)
  print(('%-8s vanished entry: send_action=%s  pretarget_delayed_cast=%s | live entry ok=%s midaction=%s | log=%s'):format(p[1], ok1 and 'ok' or 'ERROR', ok2 and 'ok' or 'ERROR', tostring(ok3), tostring(env.command_registry[5].midaction), table.concat(log,' ; ')))
end
