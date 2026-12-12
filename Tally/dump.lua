-- dump.lua: writes everything Tally knows about the party and alliance to a text file, for //tt dump.
-- Plain "key = value" lines, tables nested by indentation, so it can be read as it is.
local dump = {}

local function fmt(v)
    local t = type(v)
    if t == 'string' then return string.format('%q', v) end
    return tostring(v)
end

local function sorted_keys(t)
    local ks = {}
    for k in pairs(t) do ks[#ks + 1] = k end
    table.sort(ks, function(a, b)
        local ta, tb = type(a), type(b)
        if ta ~= tb then return ta < tb end
        if ta == 'number' or ta == 'string' then return a < b end
        return tostring(a) < tostring(b)
    end)
    return ks
end

-- Append the table t to out, one line per field, to the given depth.
function dump.table(out, t, indent, depth)
    if type(t) ~= 'table' then out[#out + 1] = indent .. fmt(t); return end
    for _, k in ipairs(sorted_keys(t)) do
        local v = t[k]
        if type(v) == 'function' or type(v) == 'userdata' then
            -- skipped
        elseif type(v) == 'table' then
            if depth > 0 then
                out[#out + 1] = indent .. tostring(k) .. ':'
                dump.table(out, v, indent .. '  ', depth - 1)
            else
                out[#out + 1] = indent .. tostring(k) .. ' = {...}'
            end
        else
            out[#out + 1] = indent .. tostring(k) .. ' = ' .. fmt(v)
        end
    end
end

local function section(out, title) out[#out + 1] = ''; out[#out + 1] = '=== ' .. title .. ' ===' end

local function try(fn, ...)
    local ok, v = pcall(fn, ...)
    if ok then return v end
    return nil, tostring(v)
end

-- ctx: { version, roster, store, hud, settings, recent = { {time=, id=, fields=} ... } }
function dump.build(ctx)
    local out = {}
    out[#out + 1] = string.format('Tally %s party dump, %s', ctx.version or '?', os.date('%Y-%m-%d %H:%M:%S'))
    local info = windower.ffxi.get_info and try(windower.ffxi.get_info)
    if info then
        section(out, 'game info (zone, logged in)')
        dump.table(out, info, '  ', 1)
    end

    section(out, 'your player (windower.ffxi.get_player)')
    local me = try(windower.ffxi.get_player)
    if me then dump.table(out, me, '  ', 1) else out[#out + 1] = '  (none)' end

    section(out, 'party list (windower.ffxi.get_party), every field')
    local party, err = try(windower.ffxi.get_party)
    if type(party) == 'table' then
        for _, k in ipairs(sorted_keys(party)) do
            local m = party[k]
            if type(m) == 'table' then
                out[#out + 1] = '  ' .. tostring(k) .. ':'
                dump.table(out, m, '    ', 2)
            else
                out[#out + 1] = '  ' .. tostring(k) .. ' = ' .. fmt(m)
            end
        end
    else
        out[#out + 1] = '  (unavailable) ' .. tostring(err)
    end

    if windower.ffxi.get_party_info then
        section(out, 'party info (windower.ffxi.get_party_info)')
        local pi, perr = try(windower.ffxi.get_party_info)
        if type(pi) == 'table' then dump.table(out, pi, '  ', 1) else out[#out + 1] = '  (unavailable) ' .. tostring(perr) end
    end

    local roster = ctx.roster
    section(out, "Tally's roster (who it counts as an ally)")
    local members = roster and roster.members_table and roster.members_table() or {}
    local ids = sorted_keys(members)
    for _, id in ipairs(ids) do
        local m = members[id]
        local job = roster.job_of and roster.job_of(id)
        out[#out + 1] = string.format('  id=%s name=%s kind=%s owner=%s party=%s job=%s/%s', tostring(id), tostring(m.name), tostring(m.kind),
            tostring(m.owner), tostring(m.party), job and job.main or '-', job and job.sub or '-')
    end
    if #ids == 0 then out[#out + 1] = '  (empty)' end

    section(out, 'jobs seen from packets (by id) and remembered by name')
    local jt = roster and roster.jobs_table and roster.jobs_table() or {}
    for _, id in ipairs(sorted_keys(jt)) do out[#out + 1] = string.format('  id=%s %s/%s', tostring(id), jt[id].main, jt[id].sub or '-') end
    out[#out + 1] = '  remembered: ' .. (roster and roster.jobs_string and roster.jobs_string() or '')

    section(out, 'each ally as the game reports it (windower.ffxi.get_mob_by_id)')
    for _, id in ipairs(ids) do
        local mob = try(windower.ffxi.get_mob_by_id, id)
        out[#out + 1] = '  id=' .. tostring(id) .. ':'
        if type(mob) == 'table' then dump.table(out, mob, '    ', 1) else out[#out + 1] = '    (not found)' end
    end

    section(out, 'recent party packets (0x0DD member update, 0x0DF char update, 0x0C8 alliance update), newest last')
    for _, r in ipairs(ctx.recent or {}) do
        out[#out + 1] = string.format('  [%s] packet 0x%03X', r.time, r.id)
        dump.table(out, r.fields or {}, '    ', 1)
    end
    if not ctx.recent or #ctx.recent == 0 then out[#out + 1] = '  (none received since Tally loaded)' end

    if ctx.store then
        section(out, 'players Tally has data for')
        local pl = ctx.store.players()
        for _, id in ipairs(sorted_keys(pl)) do
            local p = pl[id]
            out[#out + 1] = string.format('  id=%s name=%s kind=%s owner=%s total=%s', tostring(id), tostring(p.name), tostring(p.kind), tostring(p.owner), tostring(p.total))
        end
    end

    if ctx.hud and ctx.hud.color_report then
        section(out, 'bar colours')
        for _, l in ipairs(ctx.hud.color_report(roster and roster.job_of, roster and roster.party_of)) do out[#out + 1] = '  ' .. l end
    end
    return out
end

-- Write the dump to path. Returns the number of lines, or nil and a reason.
function dump.write(path, ctx)
    local out = dump.build(ctx)
    local f, err = io.open(path, 'w')
    if not f then return nil, err end
    f:write(table.concat(out, '\n'), '\n')
    f:close()
    return #out
end

return dump
