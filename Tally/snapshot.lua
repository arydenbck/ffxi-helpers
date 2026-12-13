-- snapshot.lua: lossless CSV export and import of the whole store, so a long session can be
-- saved once and loaded into any later build for testing. One fact per row ("long" format),
-- which also opens fine in Excel:
--   section,player_id,name,kind,owner,key,subkey,value
-- Totals are written exactly; the compact 1.23M display is for the panel only.

local snapshot = {}

local HAND_FIELDS = { 'swings', 'hits', 'crits', 'misses', 'dmg', 'min', 'max', 'last_round', 'cut' }
local SCALARS = { 'melee_dmg', 'ranged_dmg', 'ws_dmg', 'ws_max', 'total', 'dot_apps',
                  'taken', 'tk_n', 'tk_avoid', 'tk_max', 'heal', 'heal_n', 'heal_max', 'ws_gap_sum', 'ws_gap_n' }
local HANDS = { 'main', 'off', 'ranged' }

local function q(v)
    v = tostring(v == nil and '' or v)
    if v:find('[,"\n]') then v = '"' .. v:gsub('"', '""') .. '"' end
    return v
end

local function row(f, section, id, name, kind, owner, key, sub, value)
    f:write(table.concat({ q(section), q(id), q(name), q(kind), q(owner), q(key), q(sub), q(value) }, ','), '\n')
end

-- sorted keys so two exports of the same data are identical
local function sorted_keys(t)
    local ks = {}
    for k in pairs(t) do ks[#ks + 1] = k end
    table.sort(ks, function(a, b)
        if type(a) == type(b) then return a < b end
        return tostring(a) < tostring(b)
    end)
    return ks
end

function snapshot.write(path, players, elapsed, version)
    local f, err = io.open(path, 'w')
    if not f then return nil, err end
    f:write('section,player_id,name,kind,owner,key,subkey,value\n')
    row(f, 'meta', '', '', '', '', 'format', '', 1)
    row(f, 'meta', '', '', '', '', 'tally_version', '', version or '')
    row(f, 'meta', '', '', '', '', 'elapsed_seconds', '', string.format('%.3f', elapsed or 0))
    local n = 0
    for _, id in ipairs(sorted_keys(players)) do
        local p = players[id]
        n = n + 1
        row(f, 'player', id, p.name, p.kind, p.owner, '', '', '')
        for _, k in ipairs(SCALARS) do row(f, 'stat', id, '', '', '', k, '', p[k] or 0) end
        for _, hand in ipairs(HANDS) do
            local h = p[hand]
            for _, fld in ipairs(HAND_FIELDS) do
                if h[fld] ~= nil then row(f, 'hand', id, '', '', '', hand, fld, h[fld]) end
            end
            for _, size in ipairs(sorted_keys(h.rounds)) do
                row(f, 'round', id, '', '', '', hand, size, h.rounds[size])
            end
        end
        for _, line in ipairs(sorted_keys(p.lines)) do row(f, 'line', id, '', '', '', line, '', p.lines[line]) end
        for _, line in ipairs(sorted_keys(p.maxes)) do row(f, 'linemax', id, '', '', '', line, '', p.maxes[line]) end
        for _, k in ipairs(sorted_keys(p.other)) do
            local o = p.other[k]
            row(f, 'other', id, '', '', '', o.line, o.key, o.dmg)
            row(f, 'othern', id, '', '', '', o.line, o.key, o.n)
            if o.min then row(f, 'othermin', id, '', '', '', o.line, o.key, o.min) end
            if o.max then row(f, 'othermax', id, '', '', '', o.line, o.key, o.max) end
        end
        for _, wid in ipairs(sorted_keys(p.ws)) do
            local w = p.ws[wid]
            row(f, 'ws', id, w.name, '', '', wid, 'uses', w.uses)
            row(f, 'ws', id, w.name, '', '', wid, 'dmg', w.dmg)
            if w.min then row(f, 'ws', id, w.name, '', '', wid, 'min', w.min) end
            if w.max then row(f, 'ws', id, w.name, '', '', wid, 'max', w.max) end
            for _, hits in ipairs(sorted_keys(w.hits_hist)) do
                row(f, 'wshist', id, '', '', '', wid, hits, w.hits_hist[hits])
            end
        end
        for _, spell in ipairs(sorted_keys(p.dot_by)) do row(f, 'dotby', id, '', '', '', spell, '', p.dot_by[spell]) end
    end
    f:close()
    return n
end

-- one CSV line -> list of fields (handles quotes and doubled quotes)
local function split(line)
    local out, i, n = {}, 1, #line
    while i <= n + 1 do
        if line:sub(i, i) == '"' then
            local j, buf = i + 1, {}
            while j <= n do
                local c = line:sub(j, j)
                if c == '"' then
                    if line:sub(j + 1, j + 1) == '"' then buf[#buf + 1] = '"'; j = j + 2
                    else j = j + 1; break end
                else buf[#buf + 1] = c; j = j + 1 end
            end
            out[#out + 1] = table.concat(buf)
            i = j + 1
        else
            local j = line:find(',', i, true) or (n + 1)
            out[#out + 1] = line:sub(i, j - 1)
            i = j + 1
        end
    end
    return out
end

local function new_hand()
    return { swings = 0, hits = 0, crits = 0, misses = 0, dmg = 0, min = nil, max = 0, rounds = {}, last_round = nil }
end

local function new_player(id, name, kind, owner)
    return {
        id = id, name = name, kind = kind, owner = owner or id,
        main = new_hand(), off = new_hand(), ranged = new_hand(),
        ws = {}, lines = { ja = 0, spell = 0, mb = 0, sc = 0, add = 0, spike = 0, counter = 0, kick = 0 },
        other = {}, maxes = {}, dot_apps = 0, dot_by = {},
        melee_dmg = 0, ranged_dmg = 0, ws_dmg = 0, ws_max = 0, total = 0,
        taken = 0, tk_n = 0, tk_avoid = 0, tk_max = 0, heal = 0, heal_n = 0, heal_max = 0,
        ws_gap_sum = 0, ws_gap_n = 0,
    }
end

-- Returns players, elapsed  |  nil, error message
function snapshot.read(path)
    local f, err = io.open(path, 'r')
    if not f then return nil, err or 'cannot open file' end
    local players, elapsed, lineno = {}, 0, 0
    local function P(id) return players[tonumber(id)] end
    for line in f:lines() do
        lineno = lineno + 1
        line = line:gsub('\r$', '')
        if lineno > 1 and line ~= '' then
            local c = split(line)
            local section, id = c[1], tonumber(c[2])
            local key, sub, value = c[6], c[7], c[8]
            local num = tonumber(value)
            if section == 'meta' then
                if key == 'elapsed_seconds' then elapsed = num or 0 end
            elseif section == 'player' then
                if not id then f:close(); return nil, 'line ' .. lineno .. ': bad player id' end
                players[id] = new_player(id, c[3], c[4], tonumber(c[5]))
            else
                local p = P(c[2])
                if not p then f:close(); return nil, 'line ' .. lineno .. ': row before its player' end
                if section == 'stat' then p[key] = num or 0
                elseif section == 'hand' then
                    if p[key] then p[key][sub] = num end
                elseif section == 'round' then
                    if p[key] then p[key].rounds[tonumber(sub)] = num end
                elseif section == 'line' then p.lines[key] = num or 0
                elseif section == 'linemax' then p.maxes[key] = num or 0
                elseif section == 'other' then
                    local k = key .. ':' .. sub
                    p.other[k] = p.other[k] or { line = key, key = sub, dmg = 0, n = 0 }
                    p.other[k].dmg = num or 0
                elseif section == 'othern' then
                    local k = key .. ':' .. sub
                    p.other[k] = p.other[k] or { line = key, key = sub, dmg = 0, n = 0 }
                    p.other[k].n = num or 0
                elseif section == 'othermin' or section == 'othermax' then
                    local k = key .. ':' .. sub
                    p.other[k] = p.other[k] or { line = key, key = sub, dmg = 0, n = 0 }
                    p.other[k][section == 'othermin' and 'min' or 'max'] = num
                elseif section == 'ws' then
                    local wid = tonumber(key)
                    p.ws[wid] = p.ws[wid] or { name = c[3], uses = 0, hits_hist = {}, dmg = 0 }
                    p.ws[wid][sub] = num or 0
                    if c[3] ~= '' then p.ws[wid].name = c[3] end
                elseif section == 'wshist' then
                    local wid = tonumber(key)
                    p.ws[wid] = p.ws[wid] or { name = '?', uses = 0, hits_hist = {}, dmg = 0 }
                    p.ws[wid].hits_hist[tonumber(sub)] = num
                elseif section == 'dotby' then p.dot_by[key] = num or 0
                end
            end
        end
    end
    f:close()
    if lineno < 2 then return nil, 'file is empty' end
    -- Derived fields are recomputed, so a hand-written file only needs the basic rows and can never be
    -- inconsistent (swings = hits + crits + misses, damage totals = the sum of their parts).
    for _, p in pairs(players) do
        for _, hand in ipairs(HANDS) do
            local h = p[hand]
            h.swings = h.hits + h.crits + h.misses
        end
        p.melee_dmg = p.main.dmg + p.off.dmg
        p.ranged_dmg = p.ranged.dmg
        p.ws_dmg = 0
        for _, w in pairs(p.ws) do p.ws_dmg = p.ws_dmg + w.dmg end
        local other = 0
        for _, v in pairs(p.lines) do other = other + v end
        p.total = p.melee_dmg + p.ranged_dmg + p.ws_dmg + other
        if next(p.dot_by) then
            local n = 0
            for _, v in pairs(p.dot_by) do n = n + v end
            p.dot_apps = n
        end
    end
    return players, elapsed
end

-- Re-key imported players whose name and kind match someone in the current party, so live combat adds to the
-- imported row instead of starting a second one. find(name, kind) -> live id | nil.
-- Returns the new table and how many rows were attached to a live player.
function snapshot.remap(players, find)
    local map = {}
    for id, p in pairs(players) do
        local live = find(p.name, p.kind)
        if live and live ~= id then map[id] = live end
    end
    local out, moved = {}, 0
    for id, p in pairs(players) do
        local nid = map[id] or id
        if out[nid] then   -- two rows landed on one id: keep the first, never overwrite
            nid = id
        else
            if map[id] then moved = moved + 1 end
        end
        p.id = nid
        if map[p.owner] then p.owner = map[p.owner] end
        out[nid] = p
    end
    return out, moved
end

return snapshot
