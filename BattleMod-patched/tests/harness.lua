-- Stub Windower environment for BattleMod. Runs on texlua (Lua 5.3): the stubs below use 5.3 only
-- where they must; the code under test is loaded unchanged.
local H = {}

-- Windower's pack library: str:unpack(fmt, pos) with a 1-based position
string.native_unpack = string.native_unpack or string.unpack
string.unpack = function(s, fmt, pos)
    pos = pos or 1
    if fmt == 'I' then local a,b,c,d = s:byte(pos,pos+3); return a + b*256 + c*65536 + d*16777216
    elseif fmt == 'H' then local a,b = s:byte(pos,pos+1); return a + b*256
    elseif fmt == 'C' then return s:byte(pos) end
    error('stub unpack: '..tostring(fmt))
end
function string.endswith(s, suffix) return suffix == '' or s:sub(-#suffix) == suffix end
function string.startswith(s, prefix) return s:sub(1,#prefix) == prefix end
function string.split(s, sep)
    local out, pos = {}, 1
    while true do
        local a,b = s:find(sep, pos, true)
        if not a then out[#out+1] = s:sub(pos); break end
        out[#out+1] = s:sub(pos, a-1); pos = b+1
    end
    out.n = #out
    return out
end
function table.length(t) local n=0 for _ in pairs(t) do n=n+1 end return n end
debug.setmetatable(function() end, {__index = {schedule = function(f, delay, ...)
    local q = H.current_env and H.current_env.scheduled
    if q then q[#q+1] = {f=f, delay=delay, args=table.pack(...)} end
end}})

-- ---------------------------------------------------------------- synthetic resources
local TPL = {
 "${actor} hits ${target} for ${number} points of damage.",
 "${actor} misses ${target}.",
 "${target} takes ${number} points of damage.",
 "${actor} casts ${spell}. ${target} recovers ${number} HP.",
 "${actor} uses ${ability}. ${target} receives the effect of ${status}.",
 "${actor} uses ${weapon_skill}. ${target} takes ${number} points of damage.",
 "${target} is no longer ${status}.",
 "${actor} uses ${item}.",
 "${target}'s ${status} effect wears off.",
 "${actor} starts casting ${spell} on ${target}.",
 "${actor} readies ${weapon_skill}.",
 "${actor} uses ${ability}.${lb}Additional effect: ${number} points of damage.",
 "${target} resists the effect of ${spell}.",
 "${actor} uses ${ability}. ${actor} finds ${number} ${item2}.",
 "${actor}'s ${ability} has no effect on ${target}.",
 "${actor} uses ${ability} on ${target}. ${target} gains ${number} ${status}.",
 "${target} regains ${number} MP.",
 "${actor} uses ${ability}. ${target} loses ${number} ${status}.",
 "${actor} casts ${spell}. ${target} is ${status}.",
 "${actor} uses ${ability}. ${target} takes ${number} points of damage.",
}
local COLORS = {'D','M','H','B','DB','R',36,'D','H','M','B'}
local SPECIAL = {
 [1]   = {"${actor} hits ${target} for ${number} points of damage.", 'D'},
 [15]  = {"${actor} misses ${target}.", 'M'},
 [67]  = {"${actor} scores a critical hit! ${target} takes ${number} points of damage.", 'D'},
 [377] = {"${actor} uses ${ability}. ${actor} finds ${number} ${item2}.", 'B'},
 [674] = {"${actor} uses ${ability} and finds ${number} ${item2}.", 'B'},
 [125] = {"${actor} uses ${ability}. ${target} steals ${item}.", 'B'},
 [593] = {"${actor} uses ${ability}. ${target}'s ${item} is stolen.", 'B'},
 [800] = {"${target}'s ${status} effect is drained for ${number}.", 'B'},
 [206] = {"${target}'s ${status} effect wears off.", 191},
 [204] = {"${target} is no longer ${status}.", 191},
 [33]  = {"${target}'s spikes deal ${number} points of damage to ${actor}.", 'D'},
 [14]  = {"${actor}'s attack is countered by ${target}. ${actor} takes ${number} points of damage.", 'D'},
 [606] = {"${target}'s counter hits ${actor} for ${number} points of damage.", 'D'},
 [288] = {"${actor} ${ability} ${target}. Light: ${number}.", 'D'},
 [139] = {"${actor} uses ${ability}, but finds nothing.", 'B'},
}
local function aliased(row) -- like the resources library: 'english'/'name' are served by a metatable, not stored
    return setmetatable(row, {__index = function(t,k) if k=='english' or k=='name' then return rawget(t,'en') end end})
end
function H.make_res()
    local res = {action_messages={}, buffs={}, spells={}, job_abilities={}, weapon_skills={}, monster_abilities={},
                 items={}, items_grammar={}, jobs={}, skills={}}
    for id=1,1100 do
        local sp = SPECIAL[id]
        local text, color
        if sp then text, color = sp[1], sp[2]
        else text = TPL[(id*7) % #TPL + 1]; color = COLORS[(id*3) % #COLORS + 1] end
        local row = {id=id, color=color}
        row.english = text; row.en = text
        if id % 50 == 0 then row.suffix = 'shadow' end
        if id % 77 == 0 then row.prefix = 'Pre' end
        res.action_messages[id] = row
    end
    for id=0,700 do
        res.buffs[id] = {id=id, en='Buff'..id, enl='buff'..id, english='Buff'..id, english_log='buff '..id}
    end
    res.buffs[1]={id=1,en='weakness',enl='weakness',english='weakness',english_log='weakness'}
    res.buffs[3]={id=3,en='poison',enl='poison',english='poison',english_log='poison'}
    res.buffs[2]={id=2,en='sleep',enl='sleep',english='sleep',english_log='sleep'}
    for id=1,400 do res.spells[id]       = aliased({id=id, en='Spell '..id}) end
    for id=1,300 do res.job_abilities[id]= aliased({id=id, en='Ability '..id}) end
    for id=1,256 do res.weapon_skills[id]= aliased({id=id, en='WS '..id}) end
    for id=257,900 do res.monster_abilities[id] = aliased({id=id, en='Mob move '..id}) end
    for id=3123,3126 do res.monster_abilities[id] = aliased({id=id, en='Greek α'..id}) end
    for id=1,500 do res.items[id] = {id=id, english='Item'..id, english_log='item '..id, en='Item'..id}
        res.items_grammar[id] = {article = (id%5==0) and 1 or 0, plural='items '..id} end
    for id=1,22 do res.jobs[id] = {english_short='J'..id} end
    res.jobs[1].english_short='WAR'
    return res
end

-- ---------------------------------------------------------------- environment
local function merge(defaults, over)
    local out = {}
    for k,v in pairs(defaults or {}) do out[k] = type(v)=='table' and merge(v, nil) or v end
    for k,v in pairs(over or {}) do
        if type(v)=='table' then out[k] = merge(type(out[k])=='table' and out[k] or {}, v) else out[k] = v end
    end
    return out
end
H.merge = merge

function H.new_world(opts)
    return {player = {id=1, name='Tester', buffs={}, main_job='WAR'}, party={}, mobs={}, info={zone=1}}
end

function H.new_env(dir, opts)
    opts = opts or {}
    local env = setmetatable({}, {__index = _G})
    env._G = env
    local stats = {get_party=0, T_new=0, S_new=0, lin=0}
    env.__stats = stats; env.out = {}; env.events = {}; env.scheduled = {}; env.overrides = opts.overrides or {}
    env.world = H.new_world()
    env.res = H.make_res()
    env._addon = {}
    local Tmt = {__index = {
        contains = function(t,v) stats.lin = stats.lin + 1; for _,x in ipairs(t) do if x==v then return true end end return false end,
        length = function(t) return #t end }}
    env.T = function(list) stats.T_new = stats.T_new + 1; local t = setmetatable({}, Tmt); for i,v in ipairs(list or {}) do t[i]=v end return t end
    local Smt = {__index = {contains = function(t,v) return rawget(t,v) == true end}}
    env.S = function(list) stats.S_new = stats.S_new + 1; local t = setmetatable({}, Smt); for _,v in ipairs(list or {}) do t[v]=true end return t end
    env.bit = {band = function(a,b) return (math.floor(a) & math.floor(b)) end}
    env.windower = {
        addon_path = '/tmp/',
        add_to_chat = function(c,m) env.out[#env.out+1] = {c, m} end,
        register_event = function(name, fn) env.events[name] = fn end,
        dir_exists = function() return true end, create_dir = function() end,
        send_command = function(c) env.sent = (env.sent or {}); env.sent[#env.sent+1]=c end,
        debug = function() end,
        ffxi = {
            get_player = function()
                local p = env.world.player
                local b = {}; for i,v in ipairs(p.buffs) do b[i]=v end
                return {id=p.id, name=p.name, buffs=b, main_job=p.main_job}
            end,
            get_party = function()
                stats.get_party = stats.get_party + 1
                local out = {}
                for k,v in pairs(env.world.party) do
                    local m = {}; for kk,vv in pairs(v) do m[kk]=vv end
                    out[k] = {mob = m, name = m.name}
                end
                out.party1_count = 1; out.alliance_count = 1; out.party1_leader = 1
                return out
            end,
            get_mob_by_id = function(id) return env.world.mobs[id] end,
            get_mob_by_target = function() return nil end,
            get_info = function() return env.world.info end,
        },
    }
    env.windower.ffxi.get_mob_by_id = function(id) local m = env.world.mobs[id]; if m then local c={} for k,v in pairs(m) do c[k]=v end return c end end
    env.file = {new = function() return {write=function() end} end, exists = function() return false end}
    local fileload = {config = {
        load = function(path, defaults) return merge(defaults, env.overrides[path]) end,
        save = function() end}}
    env.ActionPacket = {open_listener = function(fn) env.action_listener = fn end}
    env.packets = {parse = function(_, raw) return {Message=1, raw=raw} end, build = function(p) return 'REBUILT' end,
                   inject = function(p) env.injected = (env.injected or 0) + 1 end,
                   new = function(_,id,t) return t end}
    local loaded = {}
    local own = {generic_helpers=true, parse_action_packet=true, statics=true}
    env.require = function(name)
        if own[name] then
            if not loaded[name] then
                loaded[name] = true
                local chunk, err = loadfile(dir..'/'..name..'.lua', 't', env)
                assert(chunk, err); chunk()
            end
            return true
        end
        if name == 'files' then return env.file elseif name == 'config' then return fileload.config
        elseif name == 'resources' then return env.res elseif name == 'bit' then return env.bit
        elseif name == 'packets' then return env.packets end
        return true -- tables, sets, strings, actions, pack
    end
    H.current_env = env
    local chunk, err = loadfile(dir..'/battlemod.lua', 't', env)
    assert(chunk, err); chunk()
    return env
end

function H.flush_scheduled(env)
    local q = env.scheduled; env.scheduled = {}
    for _,j in ipairs(q) do j.f(table.unpack(j.args, 1, j.args.n)) end
end

function H.boot(dir, opts)
    local env = H.new_env(dir, opts)
    env.events.load()
    return env
end

return H
