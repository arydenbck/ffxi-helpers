-- B3: command_registry expiry, original Revised vs patched. Fake clock; extracts the real Command_Registry code.
local function extract(path, first, last)
  local lines, out = {}, {}
  for l in io.lines(path) do lines[#lines+1]=l end
  local a,b
  for i,l in ipairs(lines) do if not a and l:find(first,1,true) then a=i end
     if a and l:find(last,1,true) then b=i-1 break end end
  assert(a and b, 'markers')
  return table.concat(lines,'\n',a,b)
end
local function build(path)
  local T = {now=1000.0}
  local env = setmetatable({
    os = setmetatable({time=function() return math.floor(T.now) end, clock=function() return T.now end}, {__index=os}),
    socket = {gettime=function() return T.now end},
    debugging = {}, msg = {debugging=function() end}, windower={to_shift_jis=function(s) return s end},
    delay_map_to_action_type = {['Ability']=3,['Magic']=20,['Ranged Attack']=10,['Item']=10,['Monster Move']=10,['Interruption']=3},
    registry_clock = nil,
  }, {__index=_G})
  local src = extract(path, 'local cmd_reg = {}', 'function cmd_reg:find_by_spell')
  assert(load(src,'reg','t',env))()
  return env, T
end
local function run(path, label)
  local early, late, n = 0, 0, 0
  math.randomseed(7)
  for trial=1,4000 do
    local env,T = build(path)
    T.now = 1000 + math.random()          -- random fractional start
    local reg = env.Command_Registry.new()
    local ability = {action_type='Ability', prefix='/ja'}
    local spell = {action_type='Magic', cast_time=2.0, prefix='/ma'}
    local sp = (trial%2==0) and ability or spell
    local lim = (sp.cast_time and sp.cast_time*1.1+2) or 3
    local ts = reg:new_entry(sp)
    local t0 = T.now
    -- probe at 0.1s steps; record when it disappears
    local gone
    for step=1,100 do
      T.now = t0 + step*0.1
      local _ = reg.__probe            -- missing key -> triggers the sweep
      if not rawget(reg, ts) then gone = step*0.1 break end
    end
    n = n + 1
    if gone and gone < lim - 0.0001 then early = early + 1 end
    if not gone or gone > lim + 0.15 then late = late + 1 end
  end
  print(('%-9s trials=%d  expired EARLY=%d  expired late=%d'):format(label,n,early,late))
end
run('/home/claude/out/orig_snapshot/helper_functions.lua','Revised')
run('/home/claude/out/GearswapRevised-main/GearswapRevised/helper_functions.lua','patched')
