-- abilities.lua: lowest / highest / average damage per use, by weapon skill and by spell, grouped by player.
-- Pure data (no windows): the Abilities window (abilities_ui.lua) lays these lines out.
-- A weapon skill use is one weapon skill (all its hits added up); a spell use is one cast; a magic burst is its own row.
-- Damage per use, not DPS. Low / high are only known for uses seen since the data was last cleared (an imported file has none).
local abilities = {}

local function avg(dmg, n) if not n or n <= 0 then return nil end return math.floor(dmg / n + 0.5) end

-- players: store.players(). Returns a flat list:
--   { kind = 'player', name = s }                                           one per player with data, biggest total first
--   { kind = 'row', name = s, uses = n, low = n|nil, high = n|nil, avg = n, tag = 'ws'|'spell'|'mb' }
function abilities.lines(players)
    local list = {}
    for _, p in pairs(players) do list[#list + 1] = p end
    table.sort(list, function(a, b)
        if (a.total or 0) ~= (b.total or 0) then return (a.total or 0) > (b.total or 0) end
        return tostring(a.name) < tostring(b.name)
    end)
    local out = {}
    for _, p in ipairs(list) do
        local rows = {}
        local ws = {}
        for _, w in pairs(p.ws or {}) do ws[#ws + 1] = w end
        table.sort(ws, function(a, b) if a.dmg ~= b.dmg then return a.dmg > b.dmg end return tostring(a.name) < tostring(b.name) end)
        for _, w in ipairs(ws) do
            rows[#rows + 1] = { kind = 'row', name = w.name or '?', uses = w.uses, low = w.min, high = w.max, avg = avg(w.dmg, w.uses), tag = 'ws' }
        end
        for _, tag in ipairs({ 'spell', 'mb' }) do
            local sp = {}
            for _, o in pairs(p.other or {}) do if o.line == tag then sp[#sp + 1] = o end end
            table.sort(sp, function(a, b) if a.dmg ~= b.dmg then return a.dmg > b.dmg end return tostring(a.key) < tostring(b.key) end)
            for _, o in ipairs(sp) do
                rows[#rows + 1] = { kind = 'row', name = tostring(o.key) .. (tag == 'mb' and ' (MB)' or ''), uses = o.n, low = o.min, high = o.max, avg = avg(o.dmg, o.n), tag = tag }
            end
        end
        if #rows > 0 then
            out[#out + 1] = { kind = 'player', name = p.name or '?' }
            for _, r in ipairs(rows) do out[#out + 1] = r end
        end
    end
    return out
end

-- Splits the flat list into pages of about `per` lines; a page that starts in the middle of a player's rows repeats the name.
function abilities.pages(flat, per)
    local pages, cur, who = {}, {}, nil
    for _, l in ipairs(flat) do
        if l.kind == 'player' then who = l.name end
        if #cur >= per or (l.kind == 'player' and #cur >= per - 1) then pages[#pages + 1] = cur; cur = {} end
        if #cur == 0 and l.kind == 'row' and who then cur[1] = { kind = 'player', name = who .. ' (cont.)' } end
        cur[#cur + 1] = l
    end
    if #cur > 0 then pages[#pages + 1] = cur end
    return pages
end

return abilities
