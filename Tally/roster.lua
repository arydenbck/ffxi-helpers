-- roster.lua: cached set of ally ids (you, party, alliance, their pets and trusts)
-- and a cached "is this an enemy" check. No Windower call is made per packet for
-- ids already known; refresh runs at most every 0.5 s or on demand.

local roster = {}

local members = {}      -- id -> { name=, kind='pc'|'pet'|'trust', owner=id }
local enemy_cache = {}  -- id -> { v=bool, t=clock }
local last_refresh = -1
local seen_types = {}   -- spawn types already reported to the debug hook
local REFRESH_EVERY = 0.5
local ENEMY_TTL = 5

local KEYS = {
    'p0','p1','p2','p3','p4','p5',
    'a10','a11','a12','a13','a14','a15',
    'a20','a21','a22','a23','a24','a25',
}

roster.on_spawn_type = nil -- optional hook(spawn_type, name) for the debug log

function roster.refresh(now)
    last_refresh = now or os.clock()
    local ok, party = pcall(windower.ffxi.get_party)
    if not ok or type(party) ~= 'table' then return end

    local new = {}
    local first_pc = {}   -- group -> first pc id
    local pending = {}    -- trusts that still need an owner
    for _, key in ipairs(KEYS) do
        local m = party[key]
        local mob = m and m.mob
        if mob and mob.id then
            local group = key:sub(1, 1) == 'p' and 'p' or key:sub(1, 2)
            local kind = mob.is_npc and 'trust' or 'pc'
            local name = m.name or mob.name or '?'
            new[mob.id] = { name = name, kind = kind, owner = mob.id }
            if kind == 'pc' then
                if not first_pc[group] then first_pc[group] = mob.id end
                if mob.pet_index and mob.pet_index > 0 then
                    local pet = windower.ffxi.get_mob_by_index(mob.pet_index)
                    if pet and pet.id then
                        new[pet.id] = { name = pet.name or 'Pet', kind = 'pet', owner = mob.id }
                    end
                end
            else
                pending[#pending + 1] = { id = mob.id, group = group }
            end
        end
    end
    -- A trust belongs to the first player in its own party.
    for _, t in ipairs(pending) do
        local owner = first_pc[t.group]
        if owner then new[t.id].owner = owner end
    end
    members = new
end

function roster.update(now)
    if now - last_refresh >= REFRESH_EVERY then roster.refresh(now) end
end

function roster.is_ally(id)
    return members[id] ~= nil
end

function roster.info(id)
    return members[id]
end

function roster.is_enemy(id, now)
    if members[id] then return false end
    local c = enemy_cache[id]
    if c and now - c.t < ENEMY_TTL then return c.v end
    local mob = windower.ffxi.get_mob_by_id(id)
    local v = false
    if mob then
        v = (mob.is_npc and mob.spawn_type == 16) and true or false
        if roster.on_spawn_type and not seen_types[mob.spawn_type or -1] then
            seen_types[mob.spawn_type or -1] = true
            roster.on_spawn_type(mob.spawn_type, mob.name)
        end
    end
    enemy_cache[id] = { v = v, t = now }
    return v
end

function roster.clear_enemy_cache()
    enemy_cache = {}
end

return roster
