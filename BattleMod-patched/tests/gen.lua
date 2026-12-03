local G = {}
function G.RNG(seed) local s = seed*7919+13; return function(n) s = (s*1103515245 + 12345) % 2147483648; return s % n + 1 end end

local function copy(t) if type(t)~='table' then return t end local c={} for k,v in pairs(t) do c[k]=copy(v) end return c end
G.copy = copy

-- pure-data world: party slots, mobs by id
function G.make_world(seed, opts)
    opts = opts or {}
    local r = G.RNG(seed)
    local w = {player={id=1,name='Tester',buffs={},main_job='WAR'}, party={}, mobs={}, ids={}, members={}}
    local nextpet, nextid = 1792, 100
    local function add_mob(m) w.mobs[m.id] = m; w.ids[#w.ids+1] = m.id end
    local slots = {'p0','p1','p2','p3','p4','p5','a10','a11','a12','a13','a14','a15','a20','a21','a22','a23','a24','a25'}
    for i,slot in ipairs(slots) do
        if slot=='p0' or r(100) <= (opts.fill or 55) then
            local id = (slot=='p0') and 1 or nextid; nextid = nextid + 1
            local m = {id=id, name=(slot=='p0') and 'Tester' or ('Mem'..i..(r(4)==1 and ' Ark-GK' or '')), index=1024+i,
                       is_npc=(r(8)==1 and slot~='p0'), race=r(8), claim_id=0}
            if m.is_npc then m.index = 1800+i end
            if r(3) == 1 then m.pet_index = nextpet; nextpet = nextpet + 1 end
            if not m.pet_index and r(6) == 1 then m.fellow_index = nextpet; nextpet = nextpet + 1 end
            w.party[slot] = m; w.members[#w.members+1] = m
            add_mob(m)
            if m.pet_index then add_mob({id=5000+m.pet_index, name='Pet'..i, index=m.pet_index, is_npc=true, race=0, claim_id=0}) end
            if m.fellow_index then add_mob({id=5000+m.fellow_index, name='Fellow'..i, index=m.fellow_index, is_npc=true, race=0, claim_id=0}) end
            if r(10)==1 then -- charmed mob (low index) owned by member
                local idx = 300+i; m.pet_index = m.pet_index or idx
                if m.pet_index == idx then add_mob({id=6000+idx, name='Charmed'..i, index=idx, is_npc=true, charmed=true, race=0, claim_id=0}) end
            end
        end
    end
    for i=1,r(4) do add_mob({id=200+i, name='Stranger'..i, index=1100+i, is_npc=false, race=r(8), claim_id=0}) end
    for i=1,r(3) do add_mob({id=7000+i, name='AlienPet'..i, index=nextpet+i, is_npc=true, race=0, claim_id=0}) end
    for i=1,r(6)+2 do
        local claimer = w.members[r(#w.members)]
        local claimed = r(3) ~= 1
        add_mob({id=3000+i, name=(r(2)==1 and 'Goblin Pickpocket' or 'Orc-Warrior'), index=100+i, is_npc=true, race=0,
                 claim_id=claimed and claimer.id or 0, monstrosity_name=nil})
    end
    if opts.domain or r(5)==1 then w.player.buffs = {r(5)==1 and 250 or 603, 33, 40} end
    if r(4)==1 then w.player.buffs = {33, 40} end
    return w
end

function G.apply(env, world)
    local w = env.world
    w.player = copy(world.player); w.party = copy(world.party); w.mobs = copy(world.mobs)
    -- make the original's load-time Self reflect the same player (orig reads Self.buffs)
    env.Self = env.windower.ffxi.get_player()
end

-- ---------------------------------------------------------------- actions
local function new_action(r, msg, param, cat)
    return {reaction=r(3)==1 and 8 or 0, animation=0, effect=r(4)-1, stagger=0, knockback=0, param=param, message=msg,
            unknown=0, has_add_effect=false, add_effect_animation=0, add_effect_effect=0, add_effect_param=0,
            add_effect_message=0, has_spike_effect=false, spike_effect_animation=0, spike_effect_effect=0,
            spike_effect_param=0, spike_effect_message=0}
end
G.new_action = new_action

local CATS = {1,3,4,5,6,7,8,9,11,13,14,15}
local MSGS = {1,15,67,2,3,6,7,8,9,14,31,33,70,75,82,85,93,100,106,116,125,139,153,157,158,185,188,203,229,244,252,264,282,
              284,303,311,317,352,353,354,373,377,426,435,520,522,536,563,576,592,593,605,653,655,674,762,779,780,800}
G.MSGS = MSGS
function G.make_action(r, world, kind)
    kind = kind or 'plain'
    local cat = CATS[r(#CATS)]
    local actor = world.ids[r(#world.ids)]
    local act = {actor_id=actor, category=cat, param=(cat==4 and r(300)) or (cat==5 and r(400)) or (cat==3 and r(250)) or (cat==11 and 256+r(600)) or r(250), targets={}}
    local ntargets = (cat==1 and 1) or r(6)
    local msg = MSGS[r(#MSGS)]
    local param = r(480)
    for t=1,ntargets do
        local tid = world.ids[r(#world.ids)]
        local actions = {}
        local nact = (cat==1) and r(8) or 1
        for a=1,nact do
            local m = (cat==1) and ({1,1,67,15,1})[r(5)] or msg
            local p = (cat==1) and (50+r(40)) or param
            if kind=='plain' and r(3)==1 then p = param end -- some identical params so target condensation triggers
            actions[#actions+1] = new_action(r, m, p, cat)
        end
        act.targets[t] = {id=tid, actions=actions}
        if kind=='plain' and t>1 and r(2)==1 then act.targets[t].actions[1].message = act.targets[1].actions[1].message; act.targets[t].actions[1].param = act.targets[1].actions[1].param end
    end
    return act
end

function G.snapshot(act)
    local parts = {}
    for i,t in ipairs(act.targets) do
        for j,a in ipairs(t.actions) do
            parts[#parts+1] = ('%d.%d:%s/%s/%s'):format(i,j,tostring(a.message),tostring(a.add_effect_message),tostring(a.spike_effect_message))
        end
    end
    return table.concat(parts,' ')
end

function G.run_listener(env, act)
    env.out = {}
    local ok, err = pcall(env.action_listener, act)
    local lines = {}
    for _,o in ipairs(env.out) do lines[#lines+1] = tostring(o[1])..'|'..tostring(o[2]) end
    return ok, err, table.concat(lines, '\n')
end
return G
