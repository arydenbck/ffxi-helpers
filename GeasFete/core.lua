-- core.lua (GeasFete): the pure logic -- no game calls in here, so it can be tested outside the game (t/geasfete.lua).
--   build   data file -> flat list of NM entries
--   plan    what is still needed (every NM not ticked off), with the Tier I "any one item" choice resolved
--   shop    the plan as a shopping list: need / have / short per item
--   state   per-character progress: done[key] = true, pick[key] = chosen Tier I item

local core = {}

local unpack = table.unpack or unpack

function core.norm(s) return (tostring(s or ''):lower():gsub('%s+', ' ')) end
local norm = core.norm

-- Run a saved table (a string that starts with "return {") without letting it touch anything.
function core.sandbox_load(s, env)
    env = env or {}
    local f
    if setfenv then                                  -- Lua 5.1 (the game)
        f = loadstring(s)
        if f then setfenv(f, env) end
    else
        f = load(s, '=data', 't', env)
    end
    if not f then return nil end
    local ok, t = pcall(f)
    if ok and type(t) == 'table' then return t end
    return nil
end

-- ---------------------------------------------------------------- data
function core.build(data)
    local list = {}
    for i, e in ipairs(data.nms) do
        local items, pool
        if e.items then
            items = {}
            for k, it in ipairs(e.items) do items[k] = { name = it[1], qty = it[2] } end
        end
        if e.pool then
            pool = {}
            for k, it in ipairs(data.pools[e.zone] or {}) do pool[k] = { name = it[1], qty = it[2] } end
        end
        list[i] = { idx = i, key = e.zone .. '|' .. e.name, zone = e.zone, tier = e.tier, level = e.level, name = e.name,
                    items = items, pool = pool, ki = e.ki and true or false, note = e.note }
    end
    return list
end

-- Every item name the list can ask for, and which of them are key items: wanted[name] = { ki = bool }
function core.wanted(list)
    local w = {}
    local function mark(name, ki) if not w[name] then w[name] = { ki = ki } end end
    for _, e in ipairs(list) do
        for _, it in ipairs(e.items or {}) do mark(it.name, e.ki) end
        for _, it in ipairs(e.pool or {}) do mark(it.name, false) end
    end
    return w
end

-- ---------------------------------------------------------------- progress
function core.new_state() return { done = {}, pick = {} } end

function core.toggle(state, key)
    if state.done[key] then state.done[key] = nil; return false end
    state.done[key] = true
    return true
end

-- name = nil / 'auto' puts a Tier I NM back on the automatic choice
function core.set_pick(state, e, name)
    if not e.pool then return false, e.name .. ' has no choice to make (only Tier I NMs take any one item)' end
    if not name or norm(name) == 'auto' then state.pick[e.key] = nil; return true, 'auto' end
    local want = norm(name)
    local found
    for _, it in ipairs(e.pool) do if norm(it.name) == want then found = it; break end end
    if not found then
        for _, it in ipairs(e.pool) do if norm(it.name):find(want, 1, true) then found = it; break end end
    end
    if not found then return false, name .. ' is not one of the Tier I items for ' .. e.zone end
    state.pick[e.key] = found.name
    return true, found.name
end

function core.serialize_state(state)
    local function sorted(t) local k = {}; for key in pairs(t) do k[#k + 1] = key end; table.sort(k); return k end
    local out = { 'return {', '  done = {' }
    for _, k in ipairs(sorted(state.done)) do out[#out + 1] = string.format('    [%q] = true,', k) end
    out[#out + 1] = '  },'
    out[#out + 1] = '  pick = {'
    for _, k in ipairs(sorted(state.pick)) do out[#out + 1] = string.format('    [%q] = %q,', k, state.pick[k]) end
    out[#out + 1] = '  },'
    out[#out + 1] = '}'
    return table.concat(out, '\n') .. '\n'
end

function core.deserialize_state(s)
    local st = core.new_state()
    local t = s and core.sandbox_load(s)
    if not t then return st end
    for k, v in pairs(type(t.done) == 'table' and t.done or {}) do if v == true and type(k) == 'string' then st.done[k] = true end end
    for k, v in pairs(type(t.pick) == 'table' and t.pick or {}) do if type(k) == 'string' and type(v) == 'string' then st.pick[k] = v end end
    return st
end

-- Drop progress for NMs that are no longer in the list (renamed or removed in a newer data file).
function core.prune(state, list)
    local keys = {}
    for _, e in ipairs(list) do keys[e.key] = true end
    for k in pairs(state.done) do if not keys[k] then state.done[k] = nil end end
    for k in pairs(state.pick) do if not keys[k] then state.pick[k] = nil end end
end

-- ---------------------------------------------------------------- the plan
-- have(name) -> how many of that item the party can put towards it (items: every included character; key items: this one).
-- Returns plan = {
--   need[name]      total still needed
--   rows[key]       the items an NM needs (a Tier I NM: the one item chosen; nil when it has no choice yet because it is done)
--   auto[key]       true when a Tier I NM's item was chosen automatically
--   groups          { { zone, tier, level, total, pending, items = { {name, need}, ... } }, ... } in list order
--   pending         NMs not ticked off }
function core.plan(list, state, have)
    local plan = { need = {}, rows = {}, auto = {}, groups = {}, pending = 0 }
    local need = plan.need
    local function add(name, q) need[name] = (need[name] or 0) + q end
    local function manual(e)
        local p = state.pick[e.key]
        if not (p and e.pool) then return nil end
        for _, it in ipairs(e.pool) do if it.name == p then return it end end
        return nil
    end
    -- pass 1: everything that is not a free choice (fixed items, chosen Tier I items)
    for _, e in ipairs(list) do
        local m = manual(e)
        if state.done[e.key] then
            plan.rows[e.key] = e.items or (m and { m }) or nil
        else
            plan.pending = plan.pending + 1
            if e.items then
                plan.rows[e.key] = e.items
                for _, it in ipairs(e.items) do add(it.name, it.qty) end
            elseif m then
                plan.rows[e.key] = { m }
                add(m.name, m.qty)
            end
        end
    end
    -- pass 2: Tier I NMs left on auto. Prefer an item that is in stock and leaves the smallest shortfall; with nothing in stock,
    -- the first item in the zone's list (the same default the tracker sheet uses).
    for _, e in ipairs(list) do
        if e.pool and not state.done[e.key] and not plan.rows[e.key] then
            local best, best_short, best_qty
            for _, it in ipairs(e.pool) do
                local h = have(it.name)
                if h - (need[it.name] or 0) > 0 then
                    local short = math.max(0, (need[it.name] or 0) + it.qty - h)
                    if not best or short < best_short or (short == best_short and it.qty < best_qty) then best, best_short, best_qty = it, short, it.qty end
                end
            end
            best = best or e.pool[1]
            plan.rows[e.key] = { best }
            plan.auto[e.key] = true
            add(best.name, best.qty)
        end
    end
    -- groups (zone / tier / level, in list order), with what each still needs
    local cur, curkey
    for _, e in ipairs(list) do
        local gk = e.zone .. '|' .. e.tier .. '|' .. e.level
        if gk ~= curkey then
            cur = { zone = e.zone, tier = e.tier, level = e.level, total = 0, pending = 0, items = {}, at = {} }
            plan.groups[#plan.groups + 1] = cur; curkey = gk
        end
        cur.total = cur.total + 1
        if not state.done[e.key] then
            cur.pending = cur.pending + 1
            for _, it in ipairs(plan.rows[e.key] or {}) do
                local at = cur.at[it.name]
                if not at then at = { name = it.name, need = 0 }; cur.at[it.name] = at; cur.items[#cur.items + 1] = at end
                at.need = at.need + it.qty
            end
        end
    end
    return plan
end

-- The plan as a shopping list, biggest shortfall first.
function core.shop(plan, have)
    local out = {}
    for name, n in pairs(plan.need) do
        local h = have(name)
        out[#out + 1] = { name = name, need = n, have = h, short = math.max(0, n - h) }
    end
    table.sort(out, function(a, b)
        if a.short ~= b.short then return a.short > b.short end
        if a.need ~= b.need then return a.need > b.need end
        return a.name < b.name
    end)
    return out
end

-- 'ok' (enough), 'part' (some, not enough), 'none'
function core.cover(need, have)
    if have >= need then return 'ok' end
    if have > 0 then return 'part' end
    return 'none'
end

-- ---------------------------------------------------------------- lookup by name
-- Exact (case-insensitive) match wins; otherwise every NM whose name contains the text.
function core.find(list, text)
    local want = norm(text)
    if want == '' then return {} end
    local exact, part = {}, {}
    for _, e in ipairs(list) do
        local n = norm(e.name)
        if n == want then exact[#exact + 1] = e
        elseif n:find(want, 1, true) then part[#part + 1] = e end
    end
    if #exact > 0 then return exact end
    return part
end

-- ---------------------------------------------------------------- who has what
-- chars[name] = { src = 'live' | 'snapshot' | 'findall', counts = { [item name] = n }, time = os.time or nil }
-- kimap[name] = true for the names that are key items; ki = { [key item name] = true } for the character playing now.
-- exclude[name] = true for characters left out. Returns have(name), who(name) -> { { char, n }, ... }
function core.make_have(chars, kimap, ki, exclude)
    local function have(name)
        if kimap[name] then return ki[name] and 1 or 0 end
        local n = 0
        for cname, c in pairs(chars) do
            if not exclude[cname] then n = n + (c.counts[name] or 0) end
        end
        return n
    end
    local function who(name)
        local out = {}
        if kimap[name] then return out end
        for cname, c in pairs(chars) do
            local n = c.counts[name] or 0
            if n > 0 then out[#out + 1] = { char = cname, n = n, src = c.src, excluded = exclude[cname] and true or false } end
        end
        table.sort(out, function(a, b) return a.char < b.char end)
        return out
    end
    return have, who
end

return core
