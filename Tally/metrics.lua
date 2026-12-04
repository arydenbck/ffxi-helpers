-- metrics.lua: derived numbers. Phase 1 has the damage rows only.

local metrics = {}

function metrics.fmt_num(n)
    n = math.floor(n + 0.5)
    local s = tostring(n)
    local out = s:reverse():gsub('(%d%d%d)', '%1,'):reverse()
    if out:sub(1, 1) == ',' then out = out:sub(2) end
    return out
end

function metrics.fmt_time(sec)
    sec = math.floor(sec)
    local h = math.floor(sec / 3600)
    local m = math.floor((sec % 3600) / 60)
    local s = sec % 60
    if h > 0 then return string.format('%d:%02d:%02d', h, m, s) end
    return string.format('%d:%02d', m, s)
end

-- Damage rows sorted by total. With merge on, pets and trusts are added to their owner.
-- info_of(id) -> roster info (used for the owner's name when the owner has no row of its own)
function metrics.damage_rows(players, merge, elapsed, info_of)
    local rows, by_key = {}, {}
    for id, p in pairs(players) do
        local key, name = id, p.name
        if merge and (p.kind == 'pet' or p.kind == 'trust') and p.owner ~= id then
            key = p.owner
            local op = players[p.owner]
            local oi = info_of and info_of(p.owner)
            name = (op and op.name) or (oi and oi.name) or p.name
        end
        local r = by_key[key]
        if not r then
            r = { key = key, name = name, total = 0, kind = (key == id) and p.kind or 'pc' }
            by_key[key] = r
            rows[#rows + 1] = r
        end
        r.total = r.total + p.total
    end
    local sum = 0
    for _, r in ipairs(rows) do sum = sum + r.total end
    local secs = elapsed > 1 and elapsed or 1
    for _, r in ipairs(rows) do
        r.pct = sum > 0 and (r.total / sum * 100) or 0
        r.dps = r.total / secs
    end
    table.sort(rows, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return tostring(a.name) < tostring(b.name)
    end)
    return rows, sum
end

return metrics
