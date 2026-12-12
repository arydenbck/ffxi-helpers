-- report.lua: turn the current numbers into a report, and either post it to a chat channel or save it to a file.
--
-- A report is: which players (everyone, ranked, the top N), which values (any of Total, DPS, %, or any column), and
-- where it goes. The first value chosen is the one players are ranked by. Nothing here draws anything; the settings
-- window and the //tt report command both call in.
--
-- Chat output is queued and sent one line at a time with a pause between lines, so the game never drops lines or
-- flags the character for flooding. report.pump(now) must be called regularly (every frame is fine).

local metrics = require('metrics')

local report = {}

-- channel key -> { chat command prefix, label shown to the player }. 'me' is your own chat log only.
report.CHANNELS = {
    me       = { nil,   'Me only' },
    party    = { '/p',  'Party' },
    ls       = { '/l',  'LS 1' },
    ls2      = { '/l2', 'LS 2' },
    say      = { '/s',  'Say' },
    alliance = { '/a',  'Alliance' },
}
report.CHANNEL_ORDER = { 'party', 'ls', 'ls2', 'say', 'alliance', 'me' }
local ALIAS = { p = 'party', l = 'ls', ls1 = 'ls', l1 = 'ls', l2 = 'ls2', s = 'say', a = 'alliance', all = 'alliance', self = 'me' }

-- Values offered as buttons in the settings window; any other column can be named in the command.
report.CHIP_VALUES = { 'total', 'dps', 'pct', 'max', 'mbmax', 'scmax', 'heal', 'taken' }
report.DEFAULT_VALUES = 'dps,pct'
report.MAX_LINE = 100        -- characters of text per chat line (the game cuts longer ones)
report.LINE_GAP = 1.4        -- seconds between chat lines

local function norm(x) return (tostring(x):lower():gsub('[%s%%#/]', '')) end

-- ---- values ----
-- Core values first; everything else is a column from metrics.columns.
local CORE = {
    total = { 'Total', function(r) return metrics.fmt_num(r.total) end, function(r) return r.total end },
    dps   = { 'DPS',   function(r) return metrics.fmt_num(r.dps) end,   function(r) return r.dps end },
    pct   = { '%',     function(r) return string.format('%.1f%%', r.pct or 0) end, function(r) return r.pct or 0 end },
}
-- Columns whose number is already a field of the row, so ranking never has to read it back out of text.
local RAW = { melee = 'melee', ranged = 'ranged', ws = 'ws', spell = 'spell', mb = 'mb', ja = 'ja', sc = 'sc',
              add = 'add', spike = 'spike', counter = 'counter', kick = 'kick', max = 'max', mbmax = 'mb_max',
              scmax = 'sc_max', taken = 'taken', heal = 'heal', tkmax = 'tk_max', healmax = 'heal_max' }

-- Resolve a name the way //tt cols does: a key or a header, any case, ignoring spaces, % and #. Returns the key.
function report.find(name)
    local a = norm(name)
    if a == 'total' or a == 'dps' then return a end
    if a == '' or a == 'pct' or a == 'percent' or tostring(name) == '%' then return 'pct' end
    for _, c in ipairs(metrics.columns) do
        if norm(c[1]) == a or norm(c[2]) == a then return c[1] end
    end
    return nil
end

local function column(key)
    for _, c in ipairs(metrics.columns) do if c[1] == key then return c end end
end

function report.label(key)
    if CORE[key] then return CORE[key][1] end
    local c = column(key)
    return c and c[2] or key
end

-- Turn "1.23M", "45.6%", "3.2s", "1,234" back into a number (only for columns without a raw field).
local function parse_number(text)
    if not text or text == '-' then return nil end
    local t = text:gsub(',', '')
    local n, suffix = t:match('^(-?[%d%.]+)([%a%%]*)')
    n = tonumber(n)
    if not n then return nil end
    if suffix == 'M' then n = n * 1e6 elseif suffix == 'B' then n = n * 1e9 end
    return n
end

-- text, number for one value of one row (number is nil when the row has nothing there)
function report.value(rec, key)
    if CORE[key] then return CORE[key][2](rec), CORE[key][3](rec) end
    local c = column(key)
    if not c then return '-', nil end
    local ok, text = pcall(c[4], rec)
    if not ok or text == nil or text == '' then text = '-' end
    local num
    if RAW[key] and type(rec[RAW[key]]) == 'number' then num = rec[RAW[key]] else num = parse_number(text) end
    if text == '-' then num = nil end
    return text, num
end

-- "dps, WSMax %" / "dps,wsmax,pct" -> { 'dps', 'max', 'pct' } plus the names that did not match
function report.parse_values(str)
    local keys, bad, seen = {}, {}, {}
    for word in tostring(str or ''):gmatch('[^,%s]+') do
        local k = report.find(word)
        if k then if not seen[k] then seen[k] = true; keys[#keys + 1] = k end else bad[#bad + 1] = word end
    end
    return keys, bad
end

function report.values_string(keys) return table.concat(keys, ',') end

function report.channel(name)
    local n = tostring(name or ''):lower()
    n = ALIAS[n] or n
    if report.CHANNELS[n] then return n end
    return nil
end

-- ---- rows ----
-- All players with every column's source numbers, same as the panel's Damage view.
function report.rows(store, roster, now, merge)
    local rows = metrics.damage_rows(store.players(), merge, store.elapsed(now), roster.info)
    local hmap = {}
    for _, hr in ipairs(metrics.hand_rows(store.players(), merge, roster.info)) do hmap[hr.key] = hr end
    for _, r in ipairs(rows) do r.h = hmap[r.key] end
    return rows
end

-- Rank rows by the first value (highest first; ties by total), dropping players with nothing in that value.
-- Returns a new list of { rec = row, cells = { text per value }, rank = n }.
function report.rank(rows, keys)
    local first = keys[1] or 'dps'
    local out = {}
    for _, r in ipairs(rows) do
        local _, n = report.value(r, first)
        if n and n > 0 then out[#out + 1] = { rec = r, sort = n } end
    end
    table.sort(out, function(a, b)
        if a.sort ~= b.sort then return a.sort > b.sort end
        return (a.rec.total or 0) > (b.rec.total or 0)
    end)
    for i, e in ipairs(out) do
        e.rank = i
        e.cells = {}
        for j, k in ipairs(keys) do e.cells[j] = (report.value(e.rec, k)) end
    end
    return out
end

-- ---- chat ----
local function clean(s) return (tostring(s):gsub('[;\r\n%c]', ' ')) end

-- Lines ready to post: a heading, then players packed into lines of at most MAX_LINE characters.
function report.chat_lines(rows, keys, top, title)
    keys = (#keys > 0) and keys or { 'dps', 'pct' }
    local ranked = report.rank(rows, keys)
    local labels = {}
    for j, k in ipairs(keys) do labels[j] = report.label(k) end
    local n = math.min(top, #ranked)
    local lines = {}
    if n == 0 then
        lines[1] = clean(string.format('%s: nothing recorded for %s', title, labels[1]))
        return lines
    end
    lines[1] = clean(string.format('%s - top %d by %s (%s)', title, n, labels[1], table.concat(labels, ', ')))
    local cur = ''
    for i = 1, n do
        local e = ranked[i]
        local name = e.rec.name or '?'
        local item = string.format('%d.%s %s', i, name, table.concat(e.cells, ' '))
        if cur == '' then cur = item
        elseif #cur + 3 + #item <= report.MAX_LINE then cur = cur .. ' | ' .. item
        else lines[#lines + 1] = clean(cur); cur = item end
    end
    if cur ~= '' then lines[#lines + 1] = clean(cur) end
    return lines
end

local queue, last_sent = {}, -1000

-- Post lines to a channel key. 'me' prints to your own chat log at once. Returns how many lines were queued/printed.
-- `tell` is a character name when sending a tell instead.
function report.post(channel, lines, tell)
    if tell and tell ~= '' then
        for _, l in ipairs(lines) do queue[#queue + 1] = 'input /t ' .. tell .. ' ' .. l end
        return #lines
    end
    local ch = report.CHANNELS[channel or 'me'] or report.CHANNELS.me
    if not ch[1] then
        for _, l in ipairs(lines) do windower.add_to_chat(207, '[Tally] ' .. l) end
        return #lines
    end
    for _, l in ipairs(lines) do queue[#queue + 1] = 'input ' .. ch[1] .. ' ' .. l end
    return #lines
end

-- Call often; sends at most one queued line per LINE_GAP seconds.
function report.pump(now)
    if #queue == 0 then return false end
    if now - last_sent < report.LINE_GAP then return false end
    last_sent = now
    windower.send_command(table.remove(queue, 1))
    return true
end

function report.pending() return #queue end
function report.cancel() local n = #queue; queue = {}; return n end

-- ---- files ----
local function safe_name(name)
    name = tostring(name or ''):gsub('[^%w_%-]', '')
    if name == '' then name = os.date('report_%Y%m%d_%H%M%S') end
    return name
end

local function csv_field(s)
    s = tostring(s)
    if s:find('[,"\n]') then s = '"' .. s:gsub('"', '""') .. '"' end
    return s
end

-- Write every player (not just the top N) to data/reports/<name>.txt (or .csv). When party_of is given, players are
-- grouped under their party. Returns the path written, or nil and a reason.
function report.save(rows, keys, title, name, fmt, party_of)
    keys = (#keys > 0) and keys or { 'dps', 'pct' }
    local dir = windower.addon_path .. 'data/reports/'
    pcall(windower.create_dir, windower.addon_path .. 'data')
    pcall(windower.create_dir, dir)
    name = safe_name(name)
    local ext = (fmt == 'csv') and '.csv' or '.txt'
    local path = dir .. name .. ext
    local f = io.open(path, 'w')
    if not f then return nil, 'could not write ' .. path end
    local ranked = report.rank(rows, keys)
    local labels = {}
    for j, k in ipairs(keys) do labels[j] = report.label(k) end
    local function party_label(r)
        local p = party_of and party_of(r.key)
        return p and ('Party ' .. p) or (party_of and 'Other' or '')
    end
    if fmt == 'csv' then
        f:write(csv_field('rank'), ',', csv_field('name'))
        if party_of then f:write(',', csv_field('party')) end
        for _, l in ipairs(labels) do f:write(',', csv_field(l)) end
        f:write('\n')
        for _, e in ipairs(ranked) do
            f:write(e.rank, ',', csv_field(e.rec.name or '?'))
            if party_of then f:write(',', csv_field(party_label(e.rec))) end
            for _, c in ipairs(e.cells) do f:write(',', csv_field(c)) end
            f:write('\n')
        end
    else
        f:write(title, '\n', os.date('%Y-%m-%d %H:%M:%S'), '   ranked by ', labels[1], '\n\n')
        local widths, namew = {}, 4
        for j, l in ipairs(labels) do widths[j] = #l end
        for _, e in ipairs(ranked) do
            if #(e.rec.name or '?') > namew then namew = #(e.rec.name or '?') end
            for j, c in ipairs(e.cells) do if #c > widths[j] then widths[j] = #c end end
        end
        local function row(rank, name, cells, party)
            local parts = { string.format('%3s  %-' .. namew .. 's', rank, name) }
            if party_of then parts[#parts + 1] = string.format('%-8s', party or '') end
            for j, c in ipairs(cells) do parts[#parts + 1] = string.rep(' ', widths[j] - #c) .. c end
            return table.concat(parts, '  ')
        end
        f:write(row('#', 'Name', labels, party_of and 'Party' or nil), '\n')
        f:write(string.rep('-', #row('#', 'Name', labels, party_of and 'Party' or nil)), '\n')
        for _, e in ipairs(ranked) do f:write(row(e.rank, e.rec.name or '?', e.cells, party_label(e.rec)), '\n') end
        if #ranked == 0 then f:write('(nothing recorded for ', labels[1], ')\n') end
    end
    f:close()
    return path
end

-- ---- templates: a saved list of values, run later with //tt report <name> <where> ----
-- Stored as one string, "name:dps,pct,max|other:dps,heal", so the settings file never needs odd key names.
local RESERVED = { save = true, set = true, values = true, cancel = true, help = true, file = true, list = true, templates = true,
                   delete = true, tell = true, t = true, csv = true, me = true, all = true }

function report.valid_name(name)
    local n = tostring(name or ''):lower()
    if not n:match('^[a-z][a-z0-9_]*$') or #n > 16 then return nil end
    if RESERVED[n] or report.channel(n) then return nil end
    return n
end

report.TEMPLATE_DEFAULT_LIMIT, report.TEMPLATE_MAX_LIMIT = 6, 18

-- string -> ordered list of { name =, values = 'dps,pct', limit = 6 }   (stored as name:values@limit)
function report.templates(str)
    local out = {}
    for item in tostring(str or ''):gmatch('[^|]+') do
        local name, values = item:match('^([a-z][a-z0-9_]*):(.+)$')
        if name then
            local v, lim = values:match('^(.-)@(%d+)$')
            if not v then v, lim = values, nil end
            lim = tonumber(lim) or report.TEMPLATE_DEFAULT_LIMIT
            lim = math.max(1, math.min(report.TEMPLATE_MAX_LIMIT, lim))
            out[#out + 1] = { name = name, values = v, limit = lim }
        end
    end
    return out
end

function report.templates_string(list)
    local parts = {}
    for _, t in ipairs(list) do parts[#parts + 1] = t.name .. ':' .. t.values .. '@' .. (t.limit or report.TEMPLATE_DEFAULT_LIMIT) end
    return table.concat(parts, '|')
end

-- Parse a limit argument: nil -> the default, 1..18 -> that number, anything else -> nil, 'bad'
function report.parse_limit(text)
    if text == nil then return report.TEMPLATE_DEFAULT_LIMIT end
    local n = tonumber(text)
    if n and n == math.floor(n) and n >= 1 and n <= report.TEMPLATE_MAX_LIMIT then return n end
    return nil, 'bad'
end

-- Add or replace a template. Returns the new string and whether it replaced an existing one.
function report.template_set(str, name, keys, limit)
    local list, replaced = report.templates(str), false
    limit = limit or report.TEMPLATE_DEFAULT_LIMIT
    for _, t in ipairs(list) do
        if t.name == name then t.values = report.values_string(keys); t.limit = limit; replaced = true end
    end
    if not replaced then list[#list + 1] = { name = name, values = report.values_string(keys), limit = limit } end
    return report.templates_string(list), replaced
end

function report.template_delete(str, name)
    local list, out, found = report.templates(str), {}, false
    for _, t in ipairs(list) do if t.name == name then found = true else out[#out + 1] = t end end
    return report.templates_string(out), found
end

-- keys and limit of the named template, or nil
function report.template_keys(str, name)
    local n = tostring(name or ''):lower()
    for _, t in ipairs(report.templates(str)) do
        if t.name == n then
            local keys = report.parse_values(t.values)
            if #keys == 0 then return nil end
            return keys, t.limit
        end
    end
    return nil
end

return report
