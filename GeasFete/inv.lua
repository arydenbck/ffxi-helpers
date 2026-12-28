-- inv.lua (GeasFete): what the characters are holding. Reads the game (this character, live), this addon's own snapshots (every
-- character that runs GeasFete leaves one in data/), and the findall addon's per-character files (for mules that never run
-- GeasFete). Item names are matched through the game's resource tables, so spelling in nms.lua is the only thing that matters.

local core = require('core')
local inv = {}

local function lower(s) return core.norm(s) end

-- ---------------------------------------------------------------- name -> id
-- wanted: { [name] = { ki = bool } } from core.wanted. Returns { items = { [id] = name }, kis = { [id] = name }, missing = { name, ... } }
function inv.index(wanted, res)
    res = res or require('resources')
    local want_i, want_k = {}, {}
    for name, w in pairs(wanted) do
        if w.ki then want_k[lower(name)] = name else want_i[lower(name)] = name end
    end
    local out = { items = {}, kis = {}, missing = {} }
    local found = {}
    for id, it in pairs(res.items or {}) do
        local n = (it.en and want_i[lower(it.en)]) or (it.enl and want_i[lower(it.enl)])
        if n then out.items[id] = n; found[n] = true end
    end
    for id, it in pairs(res.key_items or {}) do
        local n = (it.en and want_k[lower(it.en)]) or (it.enl and want_k[lower(it.enl)])
        if n then out.kis[id] = n; found[n] = true end
    end
    -- The game abbreviates some names ("Mahogany Lbr."). For names still not found, accept an item whose words are each an
    -- abbreviation (same first letter, letters in order) of ours, and only when exactly one item fits.
    out.fuzzy = {}
    local function words(str) local w = {} for x in lower(str):gsub('[%.%-\']', ''):gmatch('%S+') do w[#w + 1] = x end return w end
    local function abbrev(short, long)
        if short:sub(1, 1) ~= long:sub(1, 1) then return false end
        local pos = 1
        for i = 1, #short do
            pos = long:find(short:sub(i, i), pos, true)
            if not pos then return false end
            pos = pos + 1
        end
        return true
    end
    for name, w in pairs(wanted) do
        if not found[name] and not w.ki then
            local ww, hits = words(name), {}
            for id, it in pairs(res.items or {}) do
                local cand = it.en and words(it.en)
                if cand and #cand == #ww then
                    local ok = true
                    for i = 1, #ww do if not (cand[i] == ww[i] or (#cand[i] < #ww[i] and abbrev(cand[i], ww[i]))) then ok = false; break end end
                    if ok then hits[#hits + 1] = id end
                end
            end
            if #hits == 1 then
                out.items[hits[1]] = name; found[name] = true
                out.fuzzy[#out.fuzzy + 1] = name .. ' = ' .. res.items[hits[1]].en
            end
        end
    end
    table.sort(out.fuzzy)
    for name in pairs(wanted) do if not found[name] then out.missing[#out.missing + 1] = name end end
    table.sort(out.missing)
    return out
end

-- ---------------------------------------------------------------- this character, live
-- Every bag the character has (inventory, safe, storage, locker, satchel, sack, case, wardrobes), not the equipment list or the
-- temporary bag. Returns nil when the game has nothing to say yet (zoning).
function inv.scan_items(index)
    local bags = windower.ffxi.get_items()
    if type(bags) ~= 'table' then return nil end
    local ib = bags.inventory
    if type(ib) ~= 'table' or not (tonumber(ib.max) and tonumber(ib.max) > 0) then return nil end     -- not loaded yet (zoning): say nothing rather than "empty"
    local counts = {}
    for bag, t in pairs(bags) do
        if type(t) == 'table' and bag ~= 'equipment' and bag ~= 'temporary' then
            for slot, it in pairs(t) do
                if type(slot) == 'number' and type(it) == 'table' and type(it.id) == 'number' then
                    local name = index.items[it.id]
                    if name then counts[name] = (counts[name] or 0) + (tonumber(it.count) or 1) end
                end
            end
        end
    end
    return counts
end

function inv.scan_kis(index)
    local ids = windower.ffxi.get_key_items()
    local out = {}
    if type(ids) ~= 'table' then return out end
    for _, id in ipairs(ids) do
        local n = index.kis[id]
        if n then out[n] = true end
    end
    return out
end

-- ---------------------------------------------------------------- snapshots (this addon's own)
function inv.counts_text(counts)
    local names = {}
    for n in pairs(counts) do names[#names + 1] = n end
    table.sort(names)
    local out = {}
    for _, n in ipairs(names) do out[#out + 1] = string.format('[%q] = %d', n, counts[n]) end
    return table.concat(out, ', ')
end

function inv.snapshot_text(name, counts, time)
    return string.format('return { name = %q, time = %d, counts = { %s } }\n', name, time or 0, inv.counts_text(counts))
end

local function read_file(path)
    local f = io.open(path, 'r')
    if not f then return nil end
    local s = f:read('*a'); f:close()
    return s
end

local function dir_files(dir)
    local ok, list = pcall(windower.get_dir, dir)
    if ok and type(list) == 'table' then return list end
    return {}
end

-- every inv_<name>.lua in dir -> { [name] = { src = 'snapshot', counts, time } }
function inv.read_snapshots(dir)
    local out = {}
    for _, fname in ipairs(dir_files(dir)) do
        if type(fname) == 'string' and fname:match('^inv_.+%.lua$') then
            local s = read_file(dir .. fname)
            local t = s and core.sandbox_load(s)
            if t and type(t.name) == 'string' and type(t.counts) == 'table' then
                local counts = {}
                for k, v in pairs(t.counts) do if type(k) == 'string' and type(v) == 'number' then counts[k] = v end end
                out[t.name] = { src = 'snapshot', counts = counts, time = t.time }
            end
        end
    end
    return out
end

-- ---------------------------------------------------------------- findall
-- findall keeps one file per character, <findall folder>/data/<Name>.lua, laid out as
--   return { ["inventory"] = { ["4100"] = 12, ... }, ["safe"] = { ... }, ["slip 03"] = { ... }, ["key items"] = { ["1741"] = 1 }, ["gil"] = n }
-- i.e. per bag, the item id (as text) -> how many. Slips list what is stored on a slip (not usable as is) and "key items" are not
-- items, so neither is counted. A file in some other layout falls back to counting any table with a numeric id and count.
local FINDALL_ENV = { T = function(t) return t end, S = function(t) return t end, L = function(t) return t end }
local SKIP_BAGS = { ['key items'] = true, gil = true, temporary = true, recycle = true }

local function walk(t, ids, depth, seen)
    if depth > 8 or seen[t] then return 0 end
    seen[t] = true
    local stacks = 0
    if type(t.id) == 'number' and type(t.count) == 'number' then
        ids[t.id] = (ids[t.id] or 0) + t.count; stacks = 1
    end
    for _, v in pairs(t) do
        if type(v) == 'table' then stacks = stacks + walk(v, ids, depth + 1, seen) end
    end
    return stacks
end

-- Parsed findall table -> ids[item id] = count, number of stacks seen
function inv.findall_ids(t)
    local ids, stacks = {}, 0
    for bag, items in pairs(t) do
        if type(bag) == 'string' and type(items) == 'table' and not SKIP_BAGS[bag] and not bag:match('^slip') then
            for k, n in pairs(items) do
                local id = tonumber(k)
                if id and type(n) == 'number' then ids[id] = (ids[id] or 0) + n; stacks = stacks + 1 end
            end
        end
    end
    if stacks == 0 then stacks = walk(t, ids, 0, {}) end       -- not the layout we know: look for { id = , count = } tables
    return ids, stacks
end

-- Key items a findall file lists: { [key item name] = true } (names we asked for only)
function inv.findall_kis(t, index)
    local out = {}
    for k in pairs(type(t['key items']) == 'table' and t['key items'] or {}) do
        local name = index.kis[tonumber(k)]
        if name then out[name] = true end
    end
    return out
end

-- returns counts-by-name, number of stacks seen (0 = the file is not in a layout we understand), key items by name
function inv.read_findall_file(path, index)
    local s = read_file(path)
    if not s then return nil, 0 end
    local t = core.sandbox_load(s, FINDALL_ENV)
    if not t then return nil, 0 end
    local ids, stacks = inv.findall_ids(t)
    local counts = {}
    for id, n in pairs(ids) do
        local name = index.items[id]
        if name then counts[name] = (counts[name] or 0) + n end
    end
    return counts, stacks, inv.findall_kis(t, index)
end

function inv.read_findall(dir, index)
    local out = {}
    for _, fname in ipairs(dir_files(dir)) do
        local cname = type(fname) == 'string' and fname:match('^([%w_]+)%.lua$')
        if cname then
            local counts, stacks, kis = inv.read_findall_file(dir .. fname, index)
            if counts and stacks > 0 then out[cname] = { src = 'findall', counts = counts, ki = kis } end
        end
    end
    return out
end

-- ---------------------------------------------------------------- all characters together
-- me: this character's name (live counts win over any file); live: its counts.
function inv.collect(me, live, snap, fa)
    local chars = {}
    for name, c in pairs(fa or {}) do chars[name] = c end
    for name, c in pairs(snap or {}) do chars[name] = c end       -- our own snapshot beats findall (findall is only as old as its last //findall)
    if me and live then chars[me] = { src = 'live', counts = live, time = os.time() } end
    return chars
end

-- A short outline of a table's shape, for the debug log: keys, value types, first few children of each table.
function inv.describe(t, depth, out, indent)
    depth, out, indent = depth or 0, out or {}, indent or ''
    if depth > 3 or #out > 120 then return out end
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local shown = 0
    for _, k in ipairs(keys) do
        local v = t[k]
        if shown >= 4 and type(k) == 'number' then break end
        shown = shown + 1
        if type(v) == 'table' then
            out[#out + 1] = string.format('%s%s = table', indent, tostring(k))
            inv.describe(v, depth + 1, out, indent .. '  ')
        else
            out[#out + 1] = string.format('%s%s = %s (%s)', indent, tostring(k), tostring(v), type(v))
        end
    end
    if #keys > shown then out[#out + 1] = string.format('%s... %d more keys', indent, #keys - shown) end
    return out
end

return inv
