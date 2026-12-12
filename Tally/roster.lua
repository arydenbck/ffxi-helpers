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

local PARTY_OF = { p = 1, a1 = 2, a2 = 3 }   -- p0-p5 are your party, a10-a15 the second party, a20-a25 the third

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
            new[mob.id] = { name = name, kind = kind, owner = mob.id, party = PARTY_OF[group] }
            if kind == 'pc' then
                if not first_pc[group] then first_pc[group] = mob.id end
                if mob.pet_index and mob.pet_index > 0 then
                    local pet = windower.ffxi.get_mob_by_index(mob.pet_index)
                    if pet and pet.id then
                        new[pet.id] = { name = pet.name or 'Pet', kind = 'pet', owner = mob.id, party = PARTY_OF[group] }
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

-- id of the current ally with this name and kind, or nil (used to attach imported rows to live players)
function roster.find_by_name(name, kind)
    for id, m in pairs(members) do
        if m.name == name and m.kind == kind then return id end
    end
    return nil
end

-- Which party (1, 2 or 3) is this id in? Pets and trusts count with their party. nil = not in the roster.
function roster.party_of(id)
    local m = members[id]
    return m and m.party or nil
end

function roster.info(id)
    return members[id]
end

-- Jobs: the game's party list does not carry them, so they come from the party member packet (0x0DD) and, for
-- you, from your own player data. Kept apart from `members`, which is rebuilt on every refresh.
local jobs = {}   -- id -> { main = 'DRK', sub = 'NIN' }
-- The game's packet parser gives full job names ("Warrior"); the panel uses the three-letter ones.
local ABBR = { Warrior = 'WAR', Monk = 'MNK', ['White Mage'] = 'WHM', ['Black Mage'] = 'BLM', ['Red Mage'] = 'RDM', Thief = 'THF',
    Paladin = 'PLD', ['Dark Knight'] = 'DRK', Beastmaster = 'BST', Bard = 'BRD', Ranger = 'RNG', Samurai = 'SAM', Ninja = 'NIN',
    Dragoon = 'DRG', Summoner = 'SMN', ['Blue Mage'] = 'BLU', Corsair = 'COR', Puppetmaster = 'PUP', Dancer = 'DNC',
    Scholar = 'SCH', Geomancer = 'GEO', ['Rune Fighter'] = 'RUN' }
roster.job_abbr = function(v) return v and (ABBR[v] or v) or nil end

-- Jobs seen before, by lower-case player name, so they are known again after a reload (the packet only comes when a member
-- joins, zones or changes job). Saved with the settings as 'name:MAIN/SUB|name:MAIN/SUB'. Players only, not trusts.
local cache, cache_n = {}, 0
local CACHE_MAX = 60
local KNOWN = {}
for _, a in pairs(ABBR) do KNOWN[a] = true end
roster.is_job = function(a) return a ~= nil and KNOWN[a] == true end
function roster.load_jobs(str)
    cache, cache_n = {}, 0
    for name, main, sub in tostring(str or ''):gmatch('([^:|]+):(%u%u%u)/?(%u?%u?%u?)') do
        if KNOWN[main] and cache_n < CACHE_MAX then
            cache[name:lower()] = { main = main, sub = KNOWN[sub] and sub or nil }; cache_n = cache_n + 1
        end
    end
end
function roster.jobs_string()
    local names = {}
    for n in pairs(cache) do names[#names + 1] = n end
    table.sort(names)
    local out = {}
    for _, n in ipairs(names) do out[#out + 1] = n .. ':' .. cache[n].main .. '/' .. (cache[n].sub or '') end
    return table.concat(out, '|')
end
local function remember(name, main, sub)
    if not name then return false end
    local k = name:lower()
    local cur = cache[k]
    if cur and cur.main == main and cur.sub == sub then return false end
    if not cur then
        if cache_n >= CACHE_MAX then return false end
        cache_n = cache_n + 1
    end
    cache[k] = { main = main, sub = sub }
    return true
end
roster.cached_jobs = function() return cache end

-- Name given by hand (//tt job <name> WHM/SCH). main = nil removes the entry.
function roster.set_job_by_name(name, main, sub)
    local k = name:lower()
    if not main then
        if cache[k] then cache[k] = nil; cache_n = cache_n - 1 end
    else
        remember(name, main, sub)
    end
    for id, m in pairs(members) do
        if m.name and m.name:lower() == k then jobs[id] = main and { main = main, sub = sub } or nil end
    end
end

function roster.set_job(id, main, sub)
    main, sub = roster.job_abbr(main), roster.job_abbr(sub)
    if not id or not main or main == '' or main == 'NON' then return end
    local sub2 = (sub and sub ~= '' and sub ~= 'NON') and sub or nil
    local cur = jobs[id]
    if cur and cur.main == main and cur.sub == sub2 then return false end
    jobs[id] = { main = main, sub = sub2 }
    local m = members[id]
    if m and m.kind == 'pc' then roster.jobs_dirty = remember(m.name, main, sub2) or roster.jobs_dirty end
    return true     -- changed
end
function roster.members_table() return members end
function roster.jobs_table() return jobs end
function roster.job_of(id)
    local j = jobs[id]
    if j then return j end
    local m = members[id]
    if m and m.kind == 'pc' and m.name then return cache[m.name:lower()] end
    return nil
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
